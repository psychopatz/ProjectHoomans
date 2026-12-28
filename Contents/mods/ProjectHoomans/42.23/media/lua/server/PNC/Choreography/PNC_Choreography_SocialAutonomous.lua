-- Server-side autonomous NPC<->NPC social choreography launcher & unified SP/MP
-- DialogueStories action router ("social_hug", "social_kiss", "social_kiss_forehead").
-- Ensures SP load order never clobbers player vs. autonomous story handlers.
-- Kahlua2-safe Lua 5.1 (<= 190 LOC).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local SocialInteractions = require "PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry"
local SocialCadence = require "PsychopatzCore/ConvoEngine/Social/SocialCadence"
require "PNC/Definitions/Social/SocialAffectionInteractions"
local Feedback = require "PNC/Choreography/PNC_Choreography_SocialFeedback"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority

local Autonomous = Opera.SocialAutonomous or {}
Opera.SocialAutonomous = Autonomous

Autonomous.VERSION = 1
Autonomous.AUTONOMOUS_MAX_RANGE = 5.0
Autonomous._autonomousPairCooldownUntil = Autonomous._autonomousPairCooldownUntil or {}

local function nowMs(explicit)
    if tonumber(explicit) ~= nil then return tonumber(explicit) end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimeInMillis) == "function" then
        return tonumber(getTimeInMillis()) or 0
    end
    return 0
end

local function worldAgeHours(explicit)
    if tonumber(explicit) ~= nil then return tonumber(explicit) end
    if PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" then
        return tonumber(PNC.Core.NowWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

function Autonomous.StartAutonomousSocialAct(eventName, actorAID, actorBID, opts)
    opts = type(opts) == "table" and opts or {}
    local def = SocialInteractions.GetByChoreographyEvent(eventName)
    if not def then return false, "unknown_social_event" end
    local reg = PNC.Registry
    local recA = opts.recA or (reg and type(reg.Get) == "function" and reg.Get(actorAID)) or nil
    local recB = opts.recB or (reg and type(reg.Get) == "function" and reg.Get(actorBID)) or nil
    if not recA or not recB or recA.alive == false or recB.alive == false then
        return false, "actor_missing"
    end
    local current = nowMs(opts.now)
    local pKey = SocialCadence.PairKey(tostring(recA.id), tostring(recB.id)) .. ":" .. tostring(def.category)
    if opts.bypassCooldown ~= true and current < (tonumber(Autonomous._autonomousPairCooldownUntil[pKey]) or 0) then
        return false, "pair_cooldown"
    end

    if recA.x and recA.y and recB.x and recB.y then
        local dx = (tonumber(recA.x) or 0) - (tonumber(recB.x) or 0)
        local dy = (tonumber(recA.y) or 0) - (tonumber(recB.y) or 0)
        if (dx * dx + dy * dy) > (Autonomous.AUTONOMOUS_MAX_RANGE * Autonomous.AUTONOMOUS_MAX_RANGE) then
            return false, "out_of_range"
        end
    end

    local keyB = "npc:" .. tostring(recB.id)
    local rel = nil
    if PNC.Relationships and PNC.RelationshipTypes ~= nil and type(PNC.Relationships.Get) == "function" then
        rel = PNC.Relationships.Get(recA.id, keyB)
    end
    if type(rel) ~= "table" and recA.social and recA.social.relationships then
        rel = recA.social.relationships[keyB] or recA.social.relationships[tostring(recB.id)]
    end
    local eval = SocialInteractions.Evaluate(def, rel or {}, { medium = "in_person" })
    if not eval.allowed and eval.redirectTo then
        local redir = SocialInteractions.Get(eval.redirectTo)
        if redir then
            local redirEval = SocialInteractions.Evaluate(redir, rel or {}, { medium = "in_person" })
            if redirEval.allowed then
                def = redir
                eval = redirEval
            end
        end
    end
    if not eval.allowed then
        return false, eval.reason or "not_allowed"
    end

    local wh = worldAgeHours(opts.worldAgeHours)
    local cad = SocialCadence.Evaluate(tostring(recA.id), tostring(recB.id), def.category, {
        worldAgeHours = wh,
        bondClass = eval.bondClass,
        bondKind = eval.bondKind,
    })
    if cad.allowPhysical == false then
        return false, "cadence_" .. tostring(cad.stage)
    end

    local bpId = SocialInteractions.PickVariant(def, {
        approval = eval.approval,
        allowLongVariant = cad.allowLongVariant,
        indoors = opts.indoors == true,
        outdoors = opts.outdoors == true,
        inDanger = opts.inDanger == true,
    }) or def.defaultVariant or def.id

    local startFn = opts.startAutonomous or (Authority and Authority.StartAutonomousSession) or nil
    if type(startFn) ~= "function" then
        return false, "autonomous_authority_unavailable"
    end
    local ok, res = startFn({
        blueprintId = bpId,
        actors = {
            actor_1 = tostring(recA.id),
            actor_2 = tostring(recB.id),
        },
        ownerPrefix = "system:social_affection:",
    })
    if ok then
        local cdMins = (def.aiDirector and tonumber(def.aiDirector.pairCooldownMinutes)) or 10
        Autonomous._autonomousPairCooldownUntil[pKey] = current + (cdMins * 60000)
    end
    return ok, res, bpId
end

-- Unified SP/MP story action router:
--   * Autonomous or npc:* target -> server StartAutonomousSocialAct
--   * Player target -> client ConversationBridge.Perform
function Autonomous.RouteStorySocialAction(evName, actorID, targetKey, ctx, opts)
    local isAutonomous = (type(opts) == "table" and opts.autonomous == true)
        or (type(targetKey) == "string" and string.sub(targetKey, 1, 4) == "npc:")
    if isAutonomous then
        local partnerID = (type(ctx) == "table" and ctx.partnerID) or nil
        if not partnerID and type(targetKey) == "string" and string.sub(targetKey, 1, 4) == "npc:" then
            partnerID = string.sub(targetKey, 5)
        end
        if not partnerID or partnerID == "" then
            return false, "missing_npc_partner"
        end
        return Autonomous.StartAutonomousSocialAct(evName, actorID, partnerID, {
            now = opts and opts.now,
            worldAgeHours = (opts and opts.worldAgeHours) or (ctx and ctx.worldAgeHours),
            startAutonomous = opts and opts.startAutonomous,
            bypassCooldown = opts and opts.bypassCooldown,
        })
    end
    local bridge = Opera.ConversationBridge
    if bridge and type(bridge.ExecuteStoryAction) == "function" then
        return bridge.ExecuteStoryAction(evName, actorID, targetKey, ctx, opts)
    end
    return false, "conversation_bridge_unavailable"
end

function Autonomous.RegisterServerStoryActions()
    local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    if not Stories or type(Stories.RegisterActionHandler) ~= "function" then
        local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
        if okS and type(modS) == "table" then Stories = modS end
    end
    if not Stories or type(Stories.RegisterActionHandler) ~= "function" then return false end

    for _, evName in ipairs({ "social_hug", "social_kiss", "social_kiss_forehead" }) do
        Stories.RegisterActionHandler(evName, function(actorID, targetKey, ctx, opts)
            return Autonomous.RouteStorySocialAction(evName, actorID, targetKey, ctx, opts)
        end)
    end
    return true
end

function Autonomous.Reset()
    Autonomous._autonomousPairCooldownUntil = {}
end

Feedback.StartAutonomousSocialAct = Autonomous.StartAutonomousSocialAct
Feedback.RegisterServerStoryActions = Autonomous.RegisterServerStoryActions

Autonomous.RegisterServerStoryActions()

return Autonomous
