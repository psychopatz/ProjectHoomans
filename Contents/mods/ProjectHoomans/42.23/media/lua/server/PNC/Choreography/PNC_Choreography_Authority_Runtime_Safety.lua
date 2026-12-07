-- Server-authoritative Puppet Opera safety and lease checks.
--
-- This provider owns per-tick actor admission checks while a session is
-- active.  It keeps movement, action-state, ownership, and lease failures
-- behind the runtime's bounded Internal handoff.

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
local NPCMovement = Internal.NPCMovement or Opera.NPCMovement
local NPCAnimation = Internal.NPCAnimation or Opera.NPCAnimation
local NPCOverride = Internal.NPCOverride or Opera.Override
local Registry = Internal.Registry or PNC.Registry
local Tether = Opera.Tether
    or require "PNC/Core/Choreography/PNC_Choreography_Tether"

local DOWNED_ACTION_STATES = {
    onground = true,
    ["onground-ragdoll"] = true,
    falldown = true,
}

local function hasAbstractCoMoveCoupling(session)
    local bpActors = session and session.blueprint
        and session.blueprint.actors or nil
    if type(bpActors) ~= "table" then return false end
    for _, def in pairs(bpActors) do
        if type(def) == "table" and type(def.coupling) == "table"
            and def.coupling.attachTo ~= nil
            and def.coupling.abstractCoMove ~= false
        then
            return true
        end
    end
    return false
end

local function syncAbstractCoupledActors(session)
    local bpActors = session and session.blueprint
        and session.blueprint.actors or {}
    for actorID, actor in pairs(session.actors or {}) do
        local def = bpActors[actorID]
        local coupling = def and def.coupling or nil
        if coupling and coupling.attachTo and coupling.abstractCoMove ~= false then
            local leader = session.actors[coupling.attachTo]
            if leader and leader.record and actor.record then
                Tether.SyncAbstractPair(leader.record, actor.record)
            end
        end
    end
end

local function refreshLease(session, timestamp)
    for _, actor in pairs(session.actors or {}) do
        if actor.kind == "nearby_live_npc" then
            local record = actor.record
            local runtime = record and record.runtime or nil
            local lease = runtime and runtime.choreographyLease or nil
            if not lease or tostring(lease.sessionId or "")
                ~= tostring(session.sessionId or "")
            then
                return false
            end
            lease.expiresAt = timestamp + Opera.Config.leaseDurationMs
        end
    end
    return true
end

local function activeSafety(session, timestamp)
    local invalidPlayer = Internal.invalidPlayer
    local invalidNPC = Internal.invalidNPC
    local puppetMovementIsSafe = Internal.puppetMovementIsSafe
    local actorFailureReason = Internal.actorFailureReason
    local unsafeNPCActionState = Internal.unsafeNPCActionState
    local managedBumpCanBeReleased = Internal.managedBumpCanBeReleased
        or Internal.nonCombatBumpCanBeReleased
    local hasValue = Internal.hasValue
    local inRange = Internal.inRange
    local npcAnimation = NPCAnimation
    local npcOverride = NPCOverride

    if session.playerBody ~= nil then
        local playerReason = invalidPlayer(session.playerBody)
        if playerReason then return false, playerReason end
    end
    if session.playerBody == nil and hasAbstractCoMoveCoupling(session) then
        local allAbstract = true
        local anyAbstract = false
        for actorID, actor in pairs(session.actors or {}) do
            if actor.kind == "nearby_live_npc" then
                if not actor.record or actor.record.alive == false then
                    return false, "npc_dead:" .. tostring(actorID)
                end
                local live = Registry and Registry.GetLiveZombie
                    and Registry.GetLiveZombie(actor.npcID) or nil
                if live == nil then
                    anyAbstract = true
                else
                    allAbstract = false
                end
            end
        end
        if allAbstract and anyAbstract then
            session.abstractMode = true
            for _, actor in pairs(session.actors or {}) do
                if actor.kind == "nearby_live_npc" then
                    actor.body = nil
                end
            end
            syncAbstractCoupledActors(session)
            if not refreshLease(session, timestamp) then
                return false, "npc_session_lease_lost"
            end
            return true
        elseif session.abstractMode == true and not anyAbstract then
            session.abstractMode = false
            for _, actor in pairs(session.actors or {}) do
                if actor.kind == "nearby_live_npc" then
                    actor.body = Registry and Registry.GetLiveZombie
                        and Registry.GetLiveZombie(actor.npcID) or nil
                end
            end
        elseif anyAbstract and not allAbstract then
            -- Asymmetric chunk unload transition: keep pair synced until both
            -- settle abstract or live rather than dropping mid-migration.
            syncAbstractCoupledActors(session)
            if not refreshLease(session, timestamp) then
                return false, "npc_session_lease_lost"
            end
            return true
        end
    end
    for actorID, actor in pairs(session.actors or {}) do
        if actor.kind == "nearby_live_npc" then
            local live = Registry and Registry.GetLiveZombie
                and Registry.GetLiveZombie(actor.npcID) or nil
            if live ~= actor.body then
                return false, "npc_body_changed:" .. tostring(actorID)
            end
            local reason = invalidNPC(actor.record, actor.body, session)
            if reason then
                return false, actorFailureReason(reason, actorID, actor.body)
            end
            if PNC.LiveBodyControl
                and PNC.LiveBodyControl.IsSeated
                and PNC.LiveBodyControl.IsSeated(actor.record)
            then
                return false, "npc_became_seated:" .. tostring(actorID)
            end
            local movementSafe
            movementSafe, reason = puppetMovementIsSafe(session, actor)
            if not movementSafe then return false, reason end
            local traversalActive = PNC.PathService
                and PNC.PathService.IsTraversalActive
                and PNC.PathService.IsTraversalActive(
                    actor.record,
                    actor.body
                )
                or false
            local traversalOwned = traversalActive
                and NPCMovement
                and NPCMovement.IsOwned
                and NPCMovement.IsOwned(actor.record, session.sessionId)
                or false
            local movingBumped = session.phase == Opera.Phases.MOVING
                and NPCMovement
                and NPCMovement.IsOwned
                and NPCMovement.IsOwned(actor.record, session.sessionId)
                and actor.body
                and actor.body.getActionStateName
                and tostring(actor.body:getActionStateName() or "") == "bumped"
            local allowedDowned = actor.allowIncapacitated == true
                and DOWNED_ACTION_STATES[Internal.npcActionState(actor.body)] == true
            if unsafeNPCActionState(actor.body)
                and not allowedDowned
                and not npcAnimation.IsOwned(actor.body, session.sessionId)
                and not managedBumpCanBeReleased(actor.body)
                and not traversalOwned
                and not movingBumped
            then
                return false, actorFailureReason(
                    "npc_action_state_interrupted",
                    actorID,
                    actor.body
                )
            end
            if traversalActive and not traversalOwned then
                return false, "npc_traversal_started:" .. tostring(actorID)
            end
            local runtime = actor.record and actor.record.runtime or nil
            local overrideOwned = npcOverride.IsOwned(
                actor.record,
                session.sessionId
            )
            if runtime and (
                hasValue(runtime.animationScene)
                    or hasValue(runtime.conversationLease)
                    or hasValue(runtime.taskLeaseId)
                    or hasValue(runtime.orderLeaseId)
                    or hasValue(runtime.facilityActivity)
                    or hasValue(runtime.workOrderId)
                    or hasValue(runtime.medicalCare)
                    or hasValue(runtime.treatment)
                    or hasValue(runtime.roamAmbient)
            ) then
                if not overrideOwned then
                    return false, "npc_behavior_ownership_lost:"
                        .. tostring(actorID)
                end
            end
            if runtime and runtime.followState
                and runtime.followState.ownerMoving == true
            then
                if not overrideOwned then
                    return false, "npc_movement_ownership_lost:"
                        .. tostring(actorID)
                end
            end
            if session.playerBody ~= nil
                and not inRange(session.playerBody, actor.body, 20)
            then
                return false, "actors_out_of_range:" .. tostring(actorID)
            end
        end
    end
    if not refreshLease(session, timestamp) then
        return false, "npc_session_lease_lost"
    end
    return true
end

Internal.activeSafety = activeSafety

return Authority
