-- Server-authoritative Puppet Opera runtime state machine.
--
-- This spoke owns phase progression and per-tick adapter coordination.  It
-- receives validation, ownership, and lifecycle operations from the authority
-- entry module through the bounded Internal handoff table.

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

require "PNC/Choreography/PNC_Choreography_Authority_Runtime_Timeline"
require "PNC/Choreography/PNC_Choreography_Authority_Runtime_Phases"
require "PNC/Choreography/PNC_Choreography_Authority_Runtime_Safety"
-- [folded from PNC_Choreography_Authority_Runtime_Dispatch.lua]
do
-- Server-authoritative Puppet Opera runtime dispatch.
--
-- This provider owns override maintenance, phase dispatch, timeout handling,
-- and the public runtime pump entry points.  The runtime entry module remains
-- a dependency-ordered composition root.
PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority
local Internal = Authority.Internal or {}
Authority.Internal = Internal
local NPCOverride = Internal.NPCOverride or Opera.Override
local activeSafety = Internal.activeSafety
local pumpMoving = Internal.pumpMoving
local pumpFacing = Internal.pumpFacing
local pumpReady = Internal.pumpReady
local pumpPlaying = Internal.pumpPlaying

local function maintainOverrides(session, timestamp)
    local actorFailureReason = Internal.actorFailureReason
    local actorID
    local actor
    local maintained
    local reason
    if not NPCOverride or not NPCOverride.Maintain then return true end
    for actorID, actor in pairs(session.actors or {}) do
        if actor.record then
            maintained, reason = NPCOverride.Maintain(
                session,
                actor,
                timestamp
            )
            if maintained ~= true then
                return false, actorFailureReason(reason, actorID, actor.body)
            end
        end
    end
    return true
end

local function isDedicatedOwnerDisconnected(session)
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if not role or type(role.IsServer) ~= "function" or role.IsServer() ~= true then return false end
    local owner = session and session.ownerPlayer or nil
    if not owner then return false end
    if type(getOnlinePlayers) ~= "function" then return false end
    local online = getOnlinePlayers()
    if not online or type(online.size) ~= "function" then return false end
    local count = tonumber(online:size()) or 0
    for i = 0, count - 1 do
        if online:get(i) == owner then
            return false
        end
    end
    return true
end

function Authority.PumpSession(session, timestamp)
    if not session or session.closed then return false end
    if isDedicatedOwnerDisconnected(session) then
        Internal.abortSession(session, "player_disconnected")
        return false
    end
    local safe
    local reason
    safe, reason = activeSafety(session, timestamp)
    if not safe then
        Internal.abortSession(session, reason)
        return false
    end
    safe, reason = maintainOverrides(session, timestamp)
    if not safe then
        Internal.abortSession(session, reason)
        return false
    end
    if session.phase == Opera.Phases.MOVING then
        safe, reason = pumpMoving(session, timestamp)
    elseif session.phase == Opera.Phases.FACING then
        safe, reason = pumpFacing(session, timestamp)
    elseif session.phase == Opera.Phases.READY then
        if session.previewOnly then
            session.phaseDeadline = timestamp + (
                tonumber(Opera.Config.placementPreviewLeaseMs) or 30000
            )
            safe = true
        else
            safe, reason = pumpReady(session, timestamp)
        end
    elseif session.phase == Opera.Phases.PLAYING then
        safe, reason = pumpPlaying(session, timestamp)
    else
        safe = true
    end
    if not safe then
        Internal.abortSession(session, reason or "choreography_phase_failed")
        return false
    end
    if session.phaseDeadline and timestamp > session.phaseDeadline
        and session.phase ~= Opera.Phases.PLAYING
    then
        Internal.abortSession(
            session,
            "phase_timeout:" .. tostring(session.phase)
        )
        return false
    end
    return true
end

function Authority.Pump()
    local timestamp = Internal.now()
    local sessions = {}
    local sessionID
    local session
    for sessionID, session in pairs(Authority.Sessions) do
        sessions[#sessions + 1] = session
    end
    for _, session in ipairs(sessions) do
        Authority.PumpSession(session, timestamp)
    end
end

Internal.maintainOverrides = maintainOverrides
end

return Authority
