-- Client coordinator and compatibility API for Puppet Opera.

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
require "PNC/Debug/PNC_AnimationDebugPlayer"
local Anchors = Opera.Anchors
    or require "PNC/Core/Choreography/PNC_Choreography_Anchors"
local Movement = Opera.PlayerMovement
    or require "PNC/Choreography/PNC_Choreography_PlayerMovementAdapter"
local Animation = Opera.PlayerAnimation
    or require "PNC/Choreography/PNC_Choreography_PlayerAnimationAdapter"
local Blueprints = Opera.Blueprints
    or require "PNC/Core/Choreography/PNC_Choreography_Blueprints"

local Client = Opera.Client or {}
Opera.Client = Client
Client.State = Client.State or {
    snapshot = nil,
    trace = {},
    status = "idle",
    error = nil,
    preflight = nil,
    preflightKey = nil,
    preflightRequestedAt = 0,
    placementPreviewKey = nil,
    placementPreviewRefreshAt = 0,
    movementSessionId = nil,
    movementRevision = nil,
    movementAckRevision = nil,
    facingSessionId = nil,
    facingRevision = nil,
    beatSessionId = nil,
    beatRevision = nil,
    beatIndex = nil,
    beatStartedAck = false,
    beatFinishedAck = false,
    timelineNodeID = nil,
    timelineNodeType = nil,
    timelineNodeFinished = false,
    timelineElapsedMs = 0,
    pendingMovementRelease = nil,
    pendingAnimationRelease = nil,
    previewPlayerOwner = nil,
    previewNPCID = nil,
    previewNPCBody = nil,
    previewLoop = false,
    previewNPCEntry = nil,
    previewNPCRecord = nil,
    previewNPCNextAt = 0,
}

local State = Client.State
local Core = PNC.Core
local Const = PNC.Const or {}
local stopOwnedLocals

local function timestamp()
    return Core and Core.Now and Core.Now() or 0
end

local function localPlayer()
    return Movement.GetPlayer and Movement.GetPlayer() or nil
end

local function isClientOnly()
    return Core and Core.IsClientOnly and Core.IsClientOnly() == true
end

local function setError(reason)
    State.error = tostring(reason or "choreography_error")
    State.status = "error"
end

local function resetTransient()
    State.movementSessionId = nil
    State.movementRevision = nil
    State.movementAckRevision = nil
    State.facingSessionId = nil
    State.facingRevision = nil
    State.beatSessionId = nil
    State.beatRevision = nil
    State.beatIndex = nil
    State.beatStartedAck = false
    State.beatFinishedAck = false
    State.timelineNodeID = nil
    State.timelineNodeType = nil
    State.timelineNodeFinished = false
    State.timelineElapsedMs = 0
end

-- Keep the coordinator call sites stable while transport owns the request
-- implementation. The target is resolved when a public operation is called,
-- after the transport spoke has been composed below.
local function request(action, payload)
    return Client.Request(action, payload)
end

function Client.Start(blueprintID, npcID, loopEnabled, definition,
    actorBindings, gameplayOwned)
    State.error = nil
    State.status = "requesting"
    if State.snapshot and State.snapshot.preview
        and State.snapshot.sessionId
    then
        stopOwnedLocals(State.snapshot.sessionId)
    end
    -- A preview is owned by this builder, so it is safe to release before a
    -- server session claims the same actor.  This also prevents the Core
    -- player controller's preview lease from blocking the first beat.
    Client.StopPreview()
    return request("start", {
        blueprintId = tostring(blueprintID or "social.kiss"),
        npcID = npcID and tostring(npcID) or nil,
        actors = type(actorBindings) == "table" and actorBindings or nil,
        loop = loopEnabled == true,
        definition = type(definition) == "table" and definition or nil,
        gameplayOwned = gameplayOwned == true,
    })
end

function Client.Replay(blueprintID, npcID, loopEnabled, definition,
    actorBindings)
    State.error = nil
    State.status = "requesting"
    if State.snapshot and State.snapshot.preview
        and State.snapshot.sessionId
    then
        stopOwnedLocals(State.snapshot.sessionId)
    end
    Client.StopPreview()
    return request("replay", {
        blueprintId = tostring(blueprintID or "social.kiss"),
        npcID = npcID and tostring(npcID) or nil,
        actors = type(actorBindings) == "table" and actorBindings or nil,
        loop = loopEnabled == true,
        definition = type(definition) == "table" and definition or nil,
    })
end

function Client.Preflight(blueprintID, definition, actorBindings, requestKey,
    force)
    local current = timestamp()
    local key = tostring(requestKey or blueprintID or "")
    local refreshMs = Opera.Config and tonumber(
        Opera.Config.preflightRefreshMs
    ) or 1000
    if not force
        and State.preflightKey == key
        and current - (tonumber(State.preflightRequestedAt) or 0)
            < refreshMs
    then
        return true, "preflight_cached"
    end
    State.preflightKey = key
    State.preflightRequestedAt = current
    if not State.snapshot or not State.snapshot.sessionId then
        State.status = "preflight"
        State.error = nil
    end
    return request("preflight", {
        blueprintId = tostring(blueprintID or "social.kiss"),
        actors = type(actorBindings) == "table" and actorBindings or {},
        definition = type(definition) == "table" and definition or nil,
    })
end

function Client.StartPlacementPreview(blueprintID, definition, actorBindings,
    requestKey, force)
    local key = tostring(requestKey or blueprintID or "")
    local snapshot = State.snapshot
    if not force
        and State.placementPreviewKey == key
        and snapshot and snapshot.preview == true
        and snapshot.sessionId
    then
        return true, "placement_preview_cached"
    end
    if snapshot and snapshot.preview == true and snapshot.sessionId then
        stopOwnedLocals(snapshot.sessionId)
    end
    -- The builder's individual player/NPC previews use the same native
    -- animation lanes as the placement preview. Release only those previews
    -- owned by this builder before the server evaluates the live actor; an
    -- old local Shove preview must not present itself as an NPC action-state
    -- conflict during placement.
    Client.StopPreview()
    State.placementPreviewKey = key
    State.placementPreviewRefreshAt = timestamp()
    State.error = nil
    State.status = "preview_requesting"
    return request("preview_start", {
        blueprintId = tostring(blueprintID or "social.kiss"),
        actors = type(actorBindings) == "table" and actorBindings or {},
        definition = type(definition) == "table" and definition or nil,
    })
end

function Client.StopPlacementPreview()
    local snapshot = State.snapshot
    if not snapshot or snapshot.preview ~= true or not snapshot.sessionId then
        if State.placementPreviewKey then
            local accepted, result = request("preview_stop", {})
            State.placementPreviewKey = nil
            State.placementPreviewRefreshAt = 0
            if accepted then
                State.status = "idle"
                State.error = nil
            end
            return accepted, result
        end
        State.placementPreviewKey = nil
        return false, "placement_preview_missing"
    end
    stopOwnedLocals(snapshot.sessionId)
    local accepted, result = request("preview_stop", {
        sessionId = snapshot.sessionId,
    })
    if accepted and result == "preview_stopped" then
        State.snapshot = nil
        State.status = "idle"
        State.error = nil
        State.placementPreviewKey = nil
    end
    return accepted, result
end

function Client.RefreshPlacementPreview(force)
    local snapshot = State.snapshot
    if not snapshot or snapshot.preview ~= true or not snapshot.sessionId then
        return false, "placement_preview_missing"
    end
    local current = timestamp()
    if not force and current - (tonumber(State.placementPreviewRefreshAt)
        or 0) < 5000
    then
        return true, "placement_preview_cached"
    end
    State.placementPreviewRefreshAt = current
    return request("preview_refresh", { sessionId = snapshot.sessionId })
end

function Client.Stop()
    local snapshot = State.snapshot
    if snapshot and snapshot.preview == true then
        return Client.StopPlacementPreview()
    end
    local sessionID = snapshot and snapshot.sessionId or nil
    local accepted, result = request("stop", { sessionId = sessionID })
    if sessionID then
        stopOwnedLocals(sessionID)
    else
        if Animation and Animation.Active and Animation.Active.sessionId then
            Animation.Stop(Animation.Active.sessionId)
            Animation.Clear(Animation.Active.sessionId)
        end
        if Movement and Movement.Active and Movement.Active.sessionId then
            Movement.Stop(Movement.Active.sessionId)
            Movement.Clear(Movement.Active.sessionId)
        end
        local body = localPlayer()
        local animDriver = PNC.AnimationDriver
        if body and animDriver and animDriver.ClearAnimVars then
            animDriver.ClearAnimVars(body)
        end
    end
    Client.StopPreview()
    local bridge = Opera.ConversationBridge
    if bridge and type(bridge.OnSessionFinished) == "function" then
        bridge.OnSessionFinished(snapshot)
    end
    if accepted then
        return accepted, result
    end
    local pendingPreviewAccepted, pendingPreviewResult =
        Client.StopPlacementPreview()
    if pendingPreviewAccepted
        or pendingPreviewResult ~= "placement_preview_missing"
    then
        return pendingPreviewAccepted, pendingPreviewResult
    end
    return accepted, result
end

function Client.DumpTrace()
    local snapshot = State.snapshot
    return request("dump_trace", {
        sessionId = snapshot and snapshot.sessionId or nil,
    })
end

function Client.Refresh()
    return request("snapshot")
end

function Client.ClearStatus()
    State.error = nil
    if State.snapshot and State.snapshot.phase then
        State.status = State.snapshot.phase
    elseif State.preflight then
        State.status = State.preflight.ready == true and "ready" or "blocked"
    else
        State.status = "idle"
    end
end

stopOwnedLocals = function(sessionID)
    if not sessionID then return end
    local movementStopped = Movement.Stop(sessionID)
    local animationStopped = Animation.Stop(sessionID)
    if movementStopped == true or not Movement.IsOwned(sessionID) then
        Movement.Clear(sessionID)
        State.pendingMovementRelease = nil
    else
        State.pendingMovementRelease = tostring(sessionID)
    end
    if animationStopped == true or not Animation.IsOwned(sessionID) then
        Animation.Clear(sessionID)
        State.pendingAnimationRelease = nil
    else
        State.pendingAnimationRelease = tostring(sessionID)
    end
    resetTransient()
end

local function finalPhase(phase)
    return phase == Opera.Phases.STOPPING
        or phase == Opera.Phases.RESTORED
        or phase == Opera.Phases.COMPLETED
        or phase == Opera.Phases.ABORTED
end

local function blueprintBeat(snapshot)
    local blueprint = snapshot
        and Blueprints.Get(snapshot.blueprintId) or nil
    local index = snapshot and tonumber(snapshot.beatIndex) or nil
    return blueprint and index and blueprint.beats[index] or nil
end

local function localActor(snapshot)
    for actorID, actor in pairs(snapshot and snapshot.actors or {}) do
        if actor and actor.kind == "local_player" then
            return tostring(actorID), actor
        end
    end
    -- Older snapshots predate generic actor metadata.
    if snapshot and snapshot.actors and snapshot.actors.player then
        return "player", snapshot.actors.player
    end
    return nil, nil
end

local function actorTarget(snapshot, actor)
    local targetID = actor and actor.target and actor.target.faceTarget
        or nil
    if not targetID and snapshot and snapshot.actors
        and snapshot.actors.npc
    then
        return snapshot.actors.npc.target
    end
    local targetActor = targetID and snapshot and snapshot.actors
        and snapshot.actors[tostring(targetID)] or nil
    return targetActor and targetActor.target or nil
end

-- Explicit handoff keeps the transport spoke dependent on stable contracts,
-- not on the coordinator's lexical locals. It also makes authority and local
-- side effects visible at the composition boundary.
local Internal = Client.Internal or {}
Client.Internal = Internal
Internal.State = State
Internal.Opera = Opera
Internal.Const = Const
Internal.Movement = Movement
Internal.Animation = Animation
Internal.Anchors = Anchors
Internal.Blueprints = Blueprints
Internal.timestamp = timestamp
Internal.localPlayer = localPlayer
Internal.isClientOnly = isClientOnly
Internal.request = request
Internal.setError = setError
Internal.resetTransient = resetTransient
Internal.stopOwnedLocals = stopOwnedLocals
Internal.finalPhase = finalPhase
Internal.blueprintBeat = blueprintBeat
Internal.localActor = localActor
Internal.actorTarget = actorTarget

require "PNC/Choreography/PNC_Choreography_Client_Discovery"
require "PNC/Choreography/PNC_Choreography_Client_Preview"
require "PNC/Choreography/PNC_Choreography_Client_Runtime"
require "PNC/Choreography/PNC_Choreography_Client_Transport"
require "PNC/Choreography/PNC_Choreography_Client_VisualSync"

function Client.GetStatus()
    return State.status, State.error
end

function Client.GetPreflight()
    return State.preflight
end

function Client.GetLocalPlayer()
    return localPlayer()
end

function Client.GetSnapshot()
    return State.snapshot
end

function Client.GetTrace()
    return State.trace or {}
end

function Client.GetGridPreview()
    local snapshot = State.snapshot
    local blueprint = snapshot
        and Blueprints.Get(snapshot.blueprintId) or Blueprints.Get("social.kiss")
    return Anchors.GetGridPreview(blueprint)
end

function Client.Reset()
    Client.StopPreview()
    local snapshot = State.snapshot
    if snapshot and snapshot.sessionId then
        stopOwnedLocals(snapshot.sessionId)
    else
        resetTransient()
    end
    State.snapshot = nil
    State.trace = {}
    State.status = "idle"
    State.error = nil
    State.preflight = nil
    State.preflightKey = nil
    State.preflightRequestedAt = 0
    State.placementPreviewKey = nil
    State.placementPreviewRefreshAt = 0
    State.previewLoop = false
end

local _choreoTickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
if not _choreoTickBus then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
    _choreoTickBus = (PsychopatzCore and PsychopatzCore.TickBus)
        or (ok and type(mod) == "table" and mod.TickBus) or nil
end
if _choreoTickBus and type(_choreoTickBus.Subscribe) == "function" then
    _choreoTickBus.Subscribe("pnc.choreography_client", Client.Pump, { priority = 60 })
end
if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Client.Reset)
end

local function isCarryBlueprint(blueprintID)
    return string.find(string.lower(tostring(blueprintID or "")), "carry", 1, true) ~= nil
end

local function isChoreographyDangerGuarded()
    local snapshot = State.snapshot
    if not snapshot or not snapshot.sessionId then return false end
    if snapshot.preview == true then return false end
    if finalPhase(snapshot.phase) then return false end
    if isCarryBlueprint(snapshot.blueprintId) then return false end
    return true
end

local function closeChoreographyOnDanger(reason, opts)
    local dangerReason = (type(opts) == "table" and opts.dangerReason) or reason or "threat"
    local fullReason = "danger_interrupt:" .. tostring(dangerReason)
    local snapshot = State.snapshot
    local sessionID = snapshot and snapshot.sessionId or nil
    -- Frame-0 local AnimVars release BEFORE notifying server.
    if sessionID then
        stopOwnedLocals(sessionID)
    end
    local body = localPlayer()
    local animDriver = PNC.AnimationDriver
    if body and animDriver and animDriver.ClearAnimVars then
        animDriver.ClearAnimVars(body)
    end
    -- Close/destroy any hidden conversation view (never restore during danger).
    local bridge = Opera.ConversationBridge
    if bridge and type(bridge.CloseOnDanger) == "function" then
        bridge.CloseOnDanger(fullReason)
    end
    if sessionID then
        setError(fullReason)
        request("player_cancelled", {
            sessionId = sessionID,
            reason = fullReason,
        })
        if State.snapshot and State.snapshot.sessionId == sessionID
            and not finalPhase(State.snapshot.phase)
        then
            State.snapshot.phase = Opera.Phases.ABORTED
            State.snapshot.stopReason = fullReason
            State.snapshot.lastError = fullReason
            State.status = Opera.Phases.ABORTED
        end
    end
end

local function registerDangerGuardSurface()
    local dangerGuard = PsychopatzCore and PsychopatzCore.UI
        and PsychopatzCore.UI.DangerGuard or nil
    if not dangerGuard then
        local ok, loaded = pcall(
            require,
            "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard"
        )
        if ok and type(loaded) == "table" then
            dangerGuard = loaded
        end
    end
    if not dangerGuard or type(dangerGuard.RegisterGuardedSurface) ~= "function" then
        return false
    end
    return dangerGuard.RegisterGuardedSurface("projecthoomans:choreography_session", {
        priority = 90,
        isOpen = isChoreographyDangerGuarded,
        isActive = isChoreographyDangerGuarded,
        getPanicRadius = function() return 4.5 end,
        wallBypassRadius = 0,
        getContext = function()
            return {
                player = localPlayer(),
                isRadio = false,
                guardThreats = true,
            }
        end,
        close = closeChoreographyOnDanger,
        closeImmediate = closeChoreographyOnDanger,
    })
end

Client.RegisterDangerGuardSurface = registerDangerGuardSurface
registerDangerGuardSurface()

local function registerPlayerAnimVarOwner()
    local corePlayer = PsychopatzCore and PsychopatzCore.Animation
        and PsychopatzCore.Animation.Player or nil
    if corePlayer and type(corePlayer.RegisterAnimVarOwner) == "function" then
        corePlayer.RegisterAnimVarOwner("projecthoomans:choreography", function()
            local snap = State.snapshot
            if not snap or not snap.sessionId then return false end
            if finalPhase(snap.phase) then return false end
            return true
        end)
    end
end

registerPlayerAnimVarOwner()

return Client
