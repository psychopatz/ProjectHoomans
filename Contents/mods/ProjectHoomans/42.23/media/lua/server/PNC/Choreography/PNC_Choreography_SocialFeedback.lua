-- Server-side Puppet Opera social affection feedback, contextual cancel lines,
-- autonomous NPC<->NPC story actions, and witness banter bridge.
-- Subscribes once to Authority.CloseListeners["social_interaction_feedback"].
-- Kahlua2-safe Lua 5.1 (zero OnTick loops, RAM-only player relief cooldowns).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local SocialInteractions = require "PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry"
local SocialCadence = require "PsychopatzCore/ConvoEngine/Social/SocialCadence"
require "PNC/Definitions/Social/SocialAffectionInteractions"
local Witness = require "PNC/Choreography/PNC_SocialWitnessService"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority

local Feedback = Opera.SocialFeedback or {}
Opera.SocialFeedback = Feedback

Feedback.VERSION = 1
Feedback.AUTONOMOUS_MAX_RANGE = 5.0
Feedback._playerReliefUntilHours = Feedback._playerReliefUntilHours or {}
Feedback._autonomousPairCooldownUntil = Feedback._autonomousPairCooldownUntil or {}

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

-- Classifies raw Puppet Opera abort reasons into 5 canonical dialogue buckets.
function Feedback.ClassifyAbortReason(rawReason)
    local r = string.lower(tostring(rawReason or ""))
    if r == "" then return "voluntary_cancel" end
    if r == "player_voluntary_cancel" or r == "user_stop"
        or string.find(r, "voluntary", 1, true) ~= nil
    then
        return "voluntary_cancel"
    end
    if r == "player_attacking" or r == "player_aiming"
        or string.find(r, "aim", 1, true) ~= nil
        or string.find(r, "attack", 1, true) ~= nil
        or string.find(r, "weapon", 1, true) ~= nil
    then
        return "weapon_drawn"
    end
    if string.find(r, "combat", 1, true) ~= nil
        or string.find(r, "danger", 1, true) ~= nil
        or string.find(r, "threat", 1, true) ~= nil
        or string.find(r, "hit_reaction", 1, true) ~= nil
        or string.find(r, "damage", 1, true) ~= nil
        or string.find(r, "bite", 1, true) ~= nil
    then
        return "danger_combat"
    end
    if string.find(r, "blocked", 1, true) ~= nil
        or string.find(r, "anchor", 1, true) ~= nil
        or string.find(r, "out_of_range", 1, true) ~= nil
        or string.find(r, "timeout", 1, true) ~= nil
        or string.find(r, "movement_failed", 1, true) ~= nil
        or string.find(r, "space", 1, true) ~= nil
    then
        return "cramped_blocked"
    end
    if string.find(r, "vehicle", 1, true) ~= nil
        or string.find(r, "seated", 1, true) ~= nil
        or string.find(r, "sleep", 1, true) ~= nil
        or string.find(r, "replaced", 1, true) ~= nil
        or string.find(r, "watchguard", 1, true) ~= nil
        or string.find(r, "busy", 1, true) ~= nil
    then
        return "distracted_busy"
    end
    return "distracted_busy"
end

local function resolveInteractionForBlueprint(bpID)
    local id = string.lower(tostring(bpID or ""))
    if id == "" then return nil end
    if string.find(id, "kiss_forehead", 1, true) ~= nil then
        return SocialInteractions.Get("social.kiss_forehead")
    end
    if string.find(id, "social.kiss", 1, true) ~= nil then
        return SocialInteractions.Get("social.kiss")
    end
    if string.find(id, "social.hug", 1, true) ~= nil then
        return SocialInteractions.Get("social.hug")
    end
    return nil
end

local function extractSessionParticipants(session)
    local npcs = {}
    local player = session and session.ownerPlayer or nil
    for _, actor in pairs(type(session) == "table" and session.actors or {}) do
        if type(actor) == "table" and actor.kind == "nearby_live_npc" then
            local rec = actor.record or (actor.npcID and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(actor.npcID)) or nil
            if rec then npcs[#npcs + 1] = rec end
        end
    end
    return npcs, player
end

local function resolvePlayerKey(player)
    if player and PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
        local key = PNC.PlayerCharacters.GetEntityKey(player)
        if type(key) == "string" and key ~= "" then return key end
    end
    if player and PNC.EntityRef and type(PNC.EntityRef.ForPlayerIdentity) == "function" then
        local acc = (player.getUsername and player:getUsername()) or "local"
        local uid = (player.getOnlineID and tostring(player:getOnlineID())) or "0"
        local key = PNC.EntityRef.ForPlayerIdentity(acc, uid)
        if type(key) == "string" and key ~= "" then return key end
    end
    return "player:local"
end

local function applyPlayerRelief(player, playerKey, reliefSpec, nowHours)
    if not player or type(reliefSpec) ~= "table" then return false end
    local untilH = tonumber(Feedback._playerReliefUntilHours[playerKey]) or 0
    if nowHours < untilH then return false end
    local applied = false
    local stats = player.getStats and player:getStats() or nil
    if stats then
        if tonumber(reliefSpec.stress) and stats.getStress and stats.setStress then
            local cur = tonumber(stats:getStress()) or 0
            stats:setStress(math.max(0, cur + tonumber(reliefSpec.stress)))
            applied = true
        end
        if tonumber(reliefSpec.panic) and stats.getPanic and stats.setPanic then
            local cur = tonumber(stats:getPanic()) or 0
            stats:setPanic(math.max(0, cur + tonumber(reliefSpec.panic)))
            applied = true
        end
    end
    local bd = player.getBodyDamage and player:getBodyDamage() or nil
    if bd and tonumber(reliefSpec.unhappiness) and bd.getUnhappynessLevel and bd.setUnhappynessLevel then
        local cur = tonumber(bd:getUnhappynessLevel()) or 0
        bd:setUnhappynessLevel(math.max(0, cur + tonumber(reliefSpec.unhappiness)))
        applied = true
    end
    if applied then
        local cd = tonumber(reliefSpec.cooldownHours) or 3.0
        Feedback._playerReliefUntilHours[playerKey] = nowHours + cd
    end
    return applied
end

local function speakLine(speakerRec, poolID, ctx, opts)
    if type(speakerRec) ~= "table" or speakerRec.alive == false then return nil end
    local line = Dialogue.Select(poolID, ctx, nil, tostring(poolID) .. ":" .. tostring(speakerRec.id) .. ":" .. tostring(opts.now or 0))
    if type(line) ~= "string" or line == "" then return nil end
    local transport = opts.transport or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport) or nil
    if transport and type(transport.Deliver) == "function" then
        transport.Deliver(speakerRec, opts.now or nowMs(), {
            eventType = opts.eventType or "social_affection_feedback",
            eventRef = tostring(opts.eventRef or ("aff_fb:" .. tostring(speakerRec.id))),
            act = "REACT",
            topic = tostring(opts.topic or "affection"),
            text = line,
            poolID = poolID,
            lane = "beat",
            priority = 38,
            witnessRadius = 18,
            ttlMs = 4500,
        })
    end
    return line
end

function Feedback.HandleSessionClosed(session, finalPhase, reason, _errorText, opts)
    opts = type(opts) == "table" and opts or {}
    if type(session) ~= "table" then return false, "invalid_session" end
    local def = resolveInteractionForBlueprint(session.blueprintId)
    if not def then return false, "not_social_affection" end

    local npcs, player = extractSessionParticipants(session)
    local primaryNPC = npcs[1]
    if not primaryNPC then return false, "no_npc_participant" end
    local partnerNPC = npcs[2]
    local targetKey = player and resolvePlayerKey(player)
        or (partnerNPC and ("npc:" .. tostring(partnerNPC.id)) or "player:local")

    local now = nowMs(opts.now)
    local wh = worldAgeHours(opts.worldAgeHours)
    local phaseLower = string.lower(tostring(finalPhase or ""))

    local bond = nil
    local rels = PNC.Relationships
    if rels and PNC.RelationshipTypes ~= nil and type(rels.GetDurableBond) == "function" then
        bond = rels.GetDurableBond(primaryNPC.id, targetKey)
    end
    if type(bond) ~= "table" and primaryNPC.social and primaryNPC.social.relationships then
        local st = primaryNPC.social.relationships[targetKey]
        bond = type(st) == "table" and st.bond or nil
    end
    local bondClass = (type(bond) == "table" and bond.class) or "none"
    local bondKind = (type(bond) == "table" and bond.kind) or nil

    if phaseLower == "completed" then
        local cad = SocialCadence.Evaluate(targetKey, tostring(primaryNPC.id), def.category or "affection", {
            worldAgeHours = wh,
            bondClass = bondClass,
            bondKind = bondKind,
        })
        if cad.stage == "genuine" then
            if type(def.memory) == "table" and rels and type(rels.ApplyEventMutation) == "function" then
                rels.ApplyEventMutation(primaryNPC.id, targetKey, {
                    eventID = "aff:" .. tostring(session.sessionId or now),
                    eventType = def.memory.type or "affection_hug",
                    worldAgeHours = wh,
                    approvalDelta = def.memory.approval or 3,
                    respectDelta = def.memory.respect or 1,
                    familiarityDelta = def.memory.familiarity or 2,
                    moraleDelta = def.memory.morale or 3,
                    saturationMax = def.memory.saturationMax or 25,
                    decayPerDay = def.memory.decayPerDay or 0.12,
                })
                if partnerNPC then
                    rels.ApplyEventMutation(partnerNPC.id, "npc:" .. tostring(primaryNPC.id), {
                        eventID = "aff_rec:" .. tostring(session.sessionId or now),
                        eventType = def.memory.type or "affection_hug",
                        worldAgeHours = wh,
                        approvalDelta = def.memory.approval or 3,
                        respectDelta = def.memory.respect or 1,
                        familiarityDelta = def.memory.familiarity or 2,
                        moraleDelta = def.memory.morale or 3,
                        saturationMax = def.memory.saturationMax or 25,
                        decayPerDay = def.memory.decayPerDay or 0.12,
                    })
                end
            end
            if player and type(def.playerRelief) == "table" then
                applyPlayerRelief(player, targetKey, def.playerRelief, wh)
            end
        end
        SocialCadence.Record(targetKey, tostring(primaryNPC.id), def.category or "affection", wh, 2.0)

        local isKiss = def.id == "social.kiss"
        Feeling.RecordStimulus(primaryNPC, targetKey, {
            feeling = isKiss and "flirty" or "happy",
            intensity = "moderate",
            secondaryFeeling = isKiss and "happy" or "grateful",
            reason = "choreography_completed:" .. tostring(def.id),
            worldAgeHours = wh,
        })

        local afterLine = speakLine(primaryNPC, (def.pools and def.pools.afterglow) or "social.affection.afterglow", {
            actorID = tostring(primaryNPC.id),
            bondClass = bondClass,
            bondKind = bondKind,
            feeling = isKiss and "flirty" or "happy",
        }, {
            now = now,
            transport = opts.transport,
            eventType = "social_affection_afterglow",
            eventRef = "aff_after:" .. tostring(session.sessionId or now),
            topic = def.id,
        })

        local witOk, witId, witLine = Witness.NotifyAffectionCompleted(
            tostring(primaryNPC.id),
            partnerNPC and tostring(partnerNPC.id) or targetKey,
            def.id,
            {
                now = now,
                candidates = opts.witnessCandidates,
                force = opts.forceWitness == true,
                roll = opts.witnessRoll,
                transport = opts.transport,
                x = primaryNPC.x,
                y = primaryNPC.y,
            }
        )
        return true, "completed", {
            afterglowLine = afterLine,
            cadenceStage = cad.stage,
            witnessTriggered = witOk == true,
            witnessId = witId,
            witnessLine = witLine,
        }
    end

    if phaseLower == "aborted" then
        local bucket = Feedback.ClassifyAbortReason(reason)
        local cancelLine = speakLine(primaryNPC, (def.pools and def.pools.cancelled) or "social.affection.cancelled", {
            actorID = tostring(primaryNPC.id),
            bondClass = bondClass,
            bondKind = bondKind,
            cancelReason = bucket,
        }, {
            now = now,
            transport = opts.transport,
            eventType = "social_affection_cancelled",
            eventRef = "aff_cancel:" .. tostring(session.sessionId or now),
            topic = bucket,
        })
        return true, "aborted", {
            cancelBucket = bucket,
            cancelLine = cancelLine,
        }
    end

    return false, "ignored_phase"
end

-- Server-side autonomous NPC<->NPC social choreography launcher (e.g. Mom & Dad
-- kissing/hugging during calm camp moments via core.social.affection_moment).
function Feedback.StartAutonomousSocialAct(eventName, actorAID, actorBID, opts)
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
    if opts.bypassCooldown ~= true and current < (tonumber(Feedback._autonomousPairCooldownUntil[pKey]) or 0) then
        return false, "pair_cooldown"
    end

    -- Range check
    if recA.x and recA.y and recB.x and recB.y then
        local dx = (tonumber(recA.x) or 0) - (tonumber(recB.x) or 0)
        local dy = (tonumber(recA.y) or 0) - (tonumber(recB.y) or 0)
        if (dx * dx + dy * dy) > (Feedback.AUTONOMOUS_MAX_RANGE * Feedback.AUTONOMOUS_MAX_RANGE) then
            return false, "out_of_range"
        end
    end

    -- Relationship + registry + cadence check
    local keyB = "npc:" .. tostring(recB.id)
    local rel = nil
    if PNC.Relationships and PNC.RelationshipTypes ~= nil and type(PNC.Relationships.Get) == "function" then
        rel = PNC.Relationships.Get(recA.id, keyB)
    end
    if type(rel) ~= "table" and recA.social and recA.social.relationships then
        rel = recA.social.relationships[keyB] or recA.social.relationships[tostring(recB.id)]
    end
    local eval = SocialInteractions.Evaluate(def, rel or {}, { medium = "in_person" })
    if not eval.allowed then
        if eval.redirectTo then
            local redir = SocialInteractions.Get(eval.redirectTo)
            if redir then
                local redirEval = SocialInteractions.Evaluate(redir, rel or {}, { medium = "in_person" })
                if redirEval.allowed then
                    def = redir
                    eval = redirEval
                end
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
        Feedback._autonomousPairCooldownUntil[pKey] = current + (cdMins * 60000)
    end
    return ok, res, bpId
end

function Feedback.RegisterServerStoryActions()
    local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    if not Stories or type(Stories.RegisterActionHandler) ~= "function" then
        local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
        if okS and type(modS) == "table" then Stories = modS end
    end
    if not Stories or type(Stories.RegisterActionHandler) ~= "function" then return false end

    local function makeServerHandler(evName)
        return function(actorID, targetKey, ctx, opts)
            local partnerID = (type(ctx) == "table" and ctx.partnerID) or nil
            if not partnerID and type(targetKey) == "string" and string.sub(targetKey, 1, 4) == "npc:" then
                partnerID = string.sub(targetKey, 5)
            end
            if not partnerID or partnerID == "" then
                return false, "missing_npc_partner"
            end
            return Feedback.StartAutonomousSocialAct(evName, actorID, partnerID, {
                now = opts and opts.now,
                worldAgeHours = ctx and ctx.worldAgeHours,
            })
        end
    end

    Stories.RegisterActionHandler("social_hug", makeServerHandler("social_hug"))
    Stories.RegisterActionHandler("social_kiss", makeServerHandler("social_kiss"))
    Stories.RegisterActionHandler("social_kiss_forehead", makeServerHandler("social_kiss_forehead"))
    return true
end

function Feedback.Reset()
    Feedback._playerReliefUntilHours = {}
    Feedback._autonomousPairCooldownUntil = {}
    Witness.Reset()
end

if type(Authority.RegisterCloseListener) == "function" then
    Authority.RegisterCloseListener("social_interaction_feedback", Feedback.HandleSessionClosed)
else
    Authority.CloseListeners = Authority.CloseListeners or {}
    Authority.CloseListeners["social_interaction_feedback"] = Feedback.HandleSessionClosed
end

Feedback.RegisterServerStoryActions()

return Feedback
