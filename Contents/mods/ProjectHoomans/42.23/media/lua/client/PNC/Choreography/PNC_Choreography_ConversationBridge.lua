-- Single-authority client bridge connecting live in-person conversations
-- (PsychopatzCore.Performance.Pipeline & Dialogue social choices) to
-- ProjectHoomans Puppet Opera paired choreography sessions.
--
-- Radio / remote channels are strictly rejected via Channel "physicalContact".
-- When a paired session starts from an open in-person conversation window,
-- the window is temporarily hidden so the player can watch the 2-actor act
-- unobstructed, then cleanly restored when the session finishes or aborts.

require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
require "PNC/Core/Choreography/PNC_Choreography_TriggerRegistry"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Bridge = Opera.ConversationBridge or {}
Opera.ConversationBridge = Bridge

local Channel = PsychopatzCore and PsychopatzCore.Conversation
    and PsychopatzCore.Conversation.Channel or nil
local TriggerRegistry = Opera.TriggerRegistry

Bridge.MAX_INTERACTION_TILES = 4.5
Bridge.ActiveHandoff = Bridge.ActiveHandoff or nil

local function resolveChannel(ctx)
    if not Channel or type(Channel.Resolve) ~= "function" then
        return nil
    end
    if type(ctx) == "table" then
        if ctx.channel then return Channel.Resolve(ctx.channel) end
        if ctx.channelMedium then return Channel.Resolve(ctx.channelMedium) end
        local view = ctx.view
        local spec = view and view.spec or nil
        if spec and (spec.channel or spec.medium or spec.mode) then
            return Channel.Resolve(spec)
        end
    end
    return Channel.Resolve("in_person")
end

local function hasPhysicalContact(ctx)
    if Channel and type(Channel.HasCapability) == "function" then
        return Channel.HasCapability(resolveChannel(ctx), "physicalContact") == true
    end
    local medium = type(ctx) == "table" and string.lower(tostring(ctx.channelMedium or "in_person")) or "in_person"
    return medium ~= "radio" and medium ~= "walkie"
end

local function resolveLocalPlayer(ctx)
    if type(ctx) == "table" and ctx.player then return ctx.player end
    local client = Opera.Client
    if client and type(client.GetLocalPlayer) == "function" then
        local p = client.GetLocalPlayer()
        if p then return p end
    end
    local players = PsychopatzCore and PsychopatzCore.Players or nil
    if players and type(players.GetLocal) == "function" then
        local p = players.GetLocal()
        if p then return p end
    end
    if getSpecificPlayer then return getSpecificPlayer(0) end
    return nil
end

local function resolveAffinity(actorID, cue, ctx)
    local cueCtx = type(cue) == "table" and type(cue.choreographyContext) == "table"
        and cue.choreographyContext or nil
    if cueCtx and tonumber(cueCtx.affinity) ~= nil then
        return tonumber(cueCtx.affinity)
    end
    if type(ctx) == "table" and tonumber(ctx.affinity) ~= nil then
        return tonumber(ctx.affinity)
    end
    local rel = PNC and PNC.Relationships or nil
    if rel and type(rel.GetAffinity) == "function" then
        local val = rel.GetAffinity(actorID)
        if tonumber(val) ~= nil then return tonumber(val) end
    end
    local reg = PNC and PNC.Registry or nil
    local rec = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
    local scores = rec and rec.relationships and rec.relationships.player or nil
    if type(scores) == "table" and tonumber(scores.approval) ~= nil then
        return tonumber(scores.approval)
    end
    return nil
end

local function isWithinDistance(player, body)
    if not player or not body then return true end
    if not player.getX or not player.getY or not body.getX or not body.getY then
        return true
    end
    local dx = (tonumber(player:getX()) or 0) - (tonumber(body:getX()) or 0)
    local dy = (tonumber(player:getY()) or 0) - (tonumber(body:getY()) or 0)
    local maxD = Bridge.MAX_INTERACTION_TILES
    return (dx * dx + dy * dy) <= (maxD * maxD)
end

local function isActorSafeForContact(actorID, body, player)
    if not player then return false, "player_missing" end
    if player.isDead and player:isDead() == true then
        return false, "player_dead"
    end
    if player.getVehicle and player:getVehicle() ~= nil then
        return false, "player_in_vehicle"
    end
    if player.isAttacking and player:isAttacking() == true then
        return false, "player_in_combat"
    end
    if body then
        if body.isDead and body:isDead() == true then
            return false, "npc_dead"
        end
        if not isWithinDistance(player, body) then
            return false, "out_of_range"
        end
    end
    local reg = PNC and PNC.Registry or nil
    local rec = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
    if rec then
        if rec.alive == false then return false, "npc_dead" end
        local lbc = PNC and PNC.LiveBodyControl or nil
        if lbc then
            if type(lbc.IsPresentationCombatActive) == "function"
                and lbc.IsPresentationCombatActive(rec)
            then
                return false, "npc_in_combat"
            end
            if type(lbc.IsSeated) == "function" and lbc.IsSeated(rec) then
                return false, "npc_seated"
            end
            if type(lbc.IsSleeping) == "function" and lbc.IsSleeping(rec) then
                return false, "npc_sleeping"
            end
        end
    end
    return true, nil
end

local function hideConversationView(actorID, ctx)
    local view = (type(ctx) == "table" and ctx.view)
        or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.instance)
        or nil
    if not view or type(view.setVisible) ~= "function" then
        return nil
    end
    local visible = type(view.isVisible) ~= "function" or view:isVisible() == true
    if not visible then return nil end
    view:setVisible(false)
    return view
end

local function restoreConversationView(handoff)
    if type(handoff) ~= "table" then return false end
    local view = handoff.view
    if view and type(view.setVisible) == "function" then
        view:setVisible(true)
        return true
    end
    return false
end

function Bridge.Perform(actorID, body, cue, ctx)
    actorID = tostring(actorID or "")
    if actorID == "" or type(cue) ~= "table" then
        return false, "invalid_args"
    end
    local eventName = tostring(cue.choreographyEvent or "")
    if eventName == "" then
        return false, "choreography_event_missing"
    end
    if not hasPhysicalContact(ctx) then
        return false, "no_physical_contact"
    end
    if not TriggerRegistry or type(TriggerRegistry.PickBest) ~= "function" then
        return false, "trigger_registry_unavailable"
    end
    local client = Opera.Client
    local startFn = (type(ctx) == "table" and type(ctx.startChoreography) == "function")
        and ctx.startChoreography
        or (client and type(client.Start) == "function" and client.Start or nil)
    if not startFn then
        return false, "choreography_client_unavailable"
    end

    local cueCtx = type(cue.choreographyContext) == "table" and cue.choreographyContext or {}
    local hasPlayer = cueCtx.hasPlayer ~= false
    local player = hasPlayer and resolveLocalPlayer(ctx) or nil
    if hasPlayer then
        local safe, reason = isActorSafeForContact(actorID, body, player)
        if not safe then
            return false, reason
        end
    end

    local affinity = resolveAffinity(actorID, cue, ctx)
    local triggerContext = {
        hasPlayer = hasPlayer,
        affinity = affinity,
        sameFaction = cueCtx.sameFaction,
        actorKinds = hasPlayer and "local_player+nearby_live_npc" or "nearby_live_npc+nearby_live_npc",
    }
    local picked = TriggerRegistry.PickBest(eventName, triggerContext)
    if not picked or not picked.blueprintId then
        return false, "no_matching_blueprint"
    end

    local hiddenView = hideConversationView(actorID, ctx)
    Bridge.ActiveHandoff = {
        view = hiddenView,
        actorID = actorID,
        eventName = eventName,
        blueprintId = picked.blueprintId,
    }

    local accepted, startResult = startFn(picked.blueprintId, actorID, false)
    if accepted ~= true then
        restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
        return false, startResult or "choreography_start_rejected"
    end
    return true, picked.blueprintId
end

function Bridge.OnSessionFinished(snapshot)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    Bridge.ActiveHandoff = nil
    restoreConversationView(handoff)
    return true
end

function Bridge.Reset()
    if Bridge.ActiveHandoff then
        restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
    end
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Bridge.Reset)
end

return Bridge
