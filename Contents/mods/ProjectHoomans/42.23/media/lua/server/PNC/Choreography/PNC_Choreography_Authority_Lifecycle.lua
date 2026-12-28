-- Puppet Opera authority session lifecycle.
-- Owns delivery, phase transitions, session indexes, actor release, and close
-- behavior while preserving the Authority.Internal contract.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority
local Internal = Authority.Internal or {}
Authority.Internal = Internal

local Const = PNC.Const or {}
local NPCMovement = Opera.NPCMovement
    or require "PNC/Choreography/PNC_Choreography_NPCMovementAdapter"
local NPCAnimation = Opera.NPCAnimation
    or require "PNC/Choreography/PNC_Choreography_NPCAnimationAdapter"
local Tether = Opera.Tether
    or require "PNC/Core/Choreography/PNC_Choreography_Tether"
local AnimDriver = PNC.AnimationDriver
    or require "PNC/Core/Visuals/PNC_AnimationDriver"
local Telemetry = Opera.Telemetry
    or require "PNC/Core/Choreography/PNC_Choreography_Telemetry"
local NPCOverride = Opera.Override
    or require "PNC/Choreography/PNC_Choreography_OverrideAdapter"

if PNC.LiveBodyControl and PNC.LiveBodyControl.RegisterPostureProvider then
    PNC.LiveBodyControl.RegisterPostureProvider("choreography", function(record)
        local runtime = type(record) == "table" and record.runtime or nil
        local lease = runtime and runtime.choreographyLease or nil
        if type(lease) ~= "table" or not lease.sessionId then return nil end
        if lease.tethered == true then
            return PNC.LiveBodyControl.POSTURE_OPERA_CARRIED
        end
        if lease.carrying == true then
            return PNC.LiveBodyControl.POSTURE_OPERA_CARRYING
        end
        return PNC.LiveBodyControl.POSTURE_OPERA_STATIONARY
    end)
end
local now = Internal.now
local trace = Internal.trace

require "PNC/Choreography/PNC_Choreography_Authority_Lifecycle_Response"
local sendToClient = Internal.sendToClient
local sendState = Internal.sendState
local sendError = Internal.sendError

local function setPhase(session, phase, deadline, reason, notify)
    session.phase = phase
    session.phaseDeadline = deadline
    session.updatedAt = now()
    session.revision = (tonumber(session.revision) or 0) + 1
    if reason then session.lastReason = tostring(reason) end
    trace(session, "phase", {
        phase = phase,
        reason = reason,
        revision = session.revision,
    })
    if Telemetry and Telemetry.LogPhase then
        Telemetry.LogPhase(session, phase, reason)
    end
    if notify ~= false then sendState(session, false) end
end

local function rememberSnapshot(session, includeTrace)
    Authority.LastSnapshots[session.ownerId] = Opera.BuildSnapshot(
        session,
        includeTrace == true
    )
end

Authority.CloseListeners = Authority.CloseListeners or {}

function Authority.RegisterCloseListener(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false
    end
    Authority.CloseListeners[id] = fn
    return true
end

function Authority.UnregisterCloseListener(id)
    if type(id) ~= "string" or id == "" then return false end
    Authority.CloseListeners[id] = nil
    return true
end

local function indexSession(session)
    Authority.Sessions[session.sessionId] = session
    Authority.ByOwner[session.ownerId] = session
    if session.ownerPlayer ~= nil then
        Authority.ByActor["player:" .. session.ownerId] = session
    end
    for actorID, actor in pairs(session.actors or {}) do
        if actor.kind == "nearby_live_npc" and actor.npcID then
            Authority.ByActor[tostring(actor.npcID)] = session
        elseif actor.kind == "local_player" and session.ownerPlayer ~= nil then
            Authority.ByActor["player:" .. session.ownerId] = session
        end
    end
end

local function unindexSession(session)
    if Authority.Sessions[session.sessionId] == session then
        Authority.Sessions[session.sessionId] = nil
    end
    if Authority.ByOwner[session.ownerId] == session then
        Authority.ByOwner[session.ownerId] = nil
    end
    if session.ownerPlayer ~= nil
        and Authority.ByActor["player:" .. session.ownerId] == session
    then
        Authority.ByActor["player:" .. session.ownerId] = nil
    end
    for _, actor in pairs(session.actors or {}) do
        if actor.kind == "nearby_live_npc" and actor.npcID
            and Authority.ByActor[tostring(actor.npcID)] == session
        then
            Authority.ByActor[tostring(actor.npcID)] = nil
        end
    end
end

local function clearNPCLease(session, actor)
    actor = actor or session and session.actors and session.actors.npc
    local record = actor and actor.record or nil
    local runtime = record and record.runtime or nil
    local lease = runtime and runtime.choreographyLease or nil
    if lease and tostring(lease.sessionId or "")
        == tostring(session.sessionId or "")
    then
        runtime.choreographyLease = nil
    end
end

local function releaseActors(session)
    for _, actor in pairs(session.actors or {}) do
        if (actor.tethered or actor.collisionDisabled) and actor.body then
            local leader = actor.tetherLeaderID
                and session.actors
                and session.actors[actor.tetherLeaderID] or nil
            local dropSq = actor.tethered and leader and leader.body
                and Tether.FindSafeDropSquare(leader.body) or nil
            Tether.RestoreBody(actor.body, dropSq)
            actor.tethered = false
            actor.collisionDisabled = false
            actor.tetherLeaderID = nil
            actor._tetherNavCleared = nil
        end
        if actor.body and AnimDriver and AnimDriver.ClearAnimVars then
            AnimDriver.ClearAnimVars(actor.body, actor.animationTrack)
        end
        if actor.kind == "nearby_live_npc" then
            if actor.animationOwned
                or NPCAnimation.IsOwned(actor.body, session.sessionId)
            then
                NPCAnimation.Release(session, actor)
            end
            if actor.movementOwned
                or NPCMovement.IsOwned(actor.record, session.sessionId)
            then
                NPCMovement.Release(session, actor)
            end
            if actor.overrideOwned
                or NPCOverride.IsOwned(actor.record, session.sessionId)
            then
                NPCOverride.Release(session, actor)
            end
            if actor.body then
                if actor.body.setCollidable then
                    actor.body:setCollidable(true)
                end
                if actor.body.setSolid then
                    actor.body:setSolid(true)
                end
                local incapped = actor.record and actor.record.health
                    and tostring(actor.record.health.state or "") == "incapacitated"
                if not incapped and actor.body.setUseless then
                    actor.body:setUseless(false)
                end
            end
            clearNPCLease(session, actor)
        end
    end
end

local function closeSession(session, finalPhase, reason, errorText)
    if not session or session.closed then return false end
    session.closed = true
    session.stopReason = reason and tostring(reason) or nil
    session.lastError = errorText and tostring(errorText) or session.lastError
    setPhase(session, Opera.Phases.STOPPING, now() + 1000, reason, true)
    trace(session, "release_begin", { reason = reason, error = errorText })
    releaseActors(session)
    session.restored = true
    session.updatedAt = now()
    session.phase = finalPhase
    session.phaseDeadline = nil
    session.revision = (tonumber(session.revision) or 0) + 1
    trace(session, "session_closed", {
        phase = finalPhase,
        reason = reason,
        error = errorText,
    })
    rememberSnapshot(session, true)
    unindexSession(session)
    if Internal.VisualSync and Internal.VisualSync.ClearSession then
        Internal.VisualSync.ClearSession(session)
    end
    sendState(session, true)
    for _, listener in pairs(Authority.CloseListeners or {}) do
        if type(listener) == "function" then
            listener(session, finalPhase, reason, errorText)
        end
    end
    return true
end

local function abortSession(session, reason)
    trace(session, "abort", { reason = reason })
    return closeSession(session, Opera.Phases.ABORTED, reason, reason)
end

function Authority.CloseSession(session, finalPhase, reason, errorText)
    return closeSession(
        session,
        finalPhase or Opera.Phases.RESTORED,
        reason,
        errorText
    )
end

function Authority.AbortSession(session, reason)
    return abortSession(session, reason)
end

-- O(1) immediate actor interrupt hook (zero cost when npcID has no active session).
function Authority.InterruptActor(npcID, reason)
    if npcID == nil then return false end
    local session = Authority.ByActor[tostring(npcID)]
    if not session or session.closed then return false end
    local interruptReason = tostring(reason or "actor_interrupted")
    local bpID = string.lower(tostring(session.blueprintId or ""))
    if string.find(bpID, "carry", 1, true) ~= nil
        and PNC.CarryService and type(PNC.CarryService.RequestDrop) == "function"
    then
        PNC.CarryService.RequestDrop(npcID, "emergency", interruptReason)
        return true
    end
    return abortSession(session, interruptReason)
end


-- Instant release on Dedicated MP client disconnect so NPC partners are freed on frame 0.
function Authority.AbortForDisconnectedPlayer(player)
    if not player then return false end
    local ownerID = Internal.ownerIdOf and Internal.ownerIdOf(player) or nil
    local abortedAny = false
    if ownerID and Authority.ByOwner[ownerID] then
        local session = Authority.ByOwner[ownerID]
        if session and not session.closed then
            abortSession(session, "player_disconnected")
            abortedAny = true
        end
    end
    for _, session in pairs(Authority.Sessions or {}) do
        if type(session) == "table" and not session.closed then
            if session.ownerPlayer == player
                or (ownerID and tostring(session.ownerId or "") == tostring(ownerID))
            then
                abortSession(session, "player_disconnected")
                abortedAny = true
            end
        end
    end
    return abortedAny
end

Internal.setPhase = setPhase
Internal.indexSession = indexSession
Internal.releaseActors = releaseActors
Internal.unindexSession = unindexSession
Internal.closeSession = closeSession
Internal.abortSession = abortSession

return true
