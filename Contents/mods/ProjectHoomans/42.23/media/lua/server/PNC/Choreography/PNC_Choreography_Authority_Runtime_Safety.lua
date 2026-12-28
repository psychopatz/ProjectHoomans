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

local HARD_INTERRUPT_NPC_STATES = {
    staggerback = true,
    ["staggerback-knockeddown"] = true,
    falldown = true,
    onground = true,
    ["onground-ragdoll"] = true,
    hitreaction = true,
    attack = true,
    lunge = true,
}

local SOCIAL_THREAT_RADIUS = 4.5

local function isSocialAffectionSession(session)
    local bpID = session and tostring(session.blueprintId or "") or ""
    return bpID:sub(1, 7) == "social."
end

local function isCarrySession(session)
    local bpID = session and tostring(session.blueprintId or "") or ""
    return string.find(string.lower(bpID), "carry", 1, true) ~= nil
end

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
        if not isCarrySession(session) and type(session.origin) == "table" then
            local oz = tonumber(session.origin.z) or 0
            local ox = tonumber(session.origin.x)
            local oy = tonumber(session.origin.y)
            local pz = session.playerBody.getZ and tonumber(session.playerBody:getZ()) or oz
            if math.abs(pz - oz) >= 1 then
                return false, "actor_floor_changed:player"
            end
            if ox and oy and session.playerBody.getX and session.playerBody.getY then
                local dx = (tonumber(session.playerBody:getX()) or ox) - ox
                local dy = (tonumber(session.playerBody:getY()) or oy) - oy
                if (dx * dx + dy * dy) > 36.0 then
                    return false, "actor_teleported:player"
                end
            end
        end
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
            local actionState = Internal.npcActionState(actor.body)
            local allowedDowned = actor.allowIncapacitated == true
                and DOWNED_ACTION_STATES[actionState] == true
            local benignSocialLunge = actionState == "lunge"
                and isSocialAffectionSession(session)
                and (session.phase == Opera.Phases.ACQUIRING
                    or session.phase == Opera.Phases.MOVING
                    or session.phase == Opera.Phases.FACING)
                and actor.record and actor.record.alive ~= false
                and (not actor.record.health or actor.record.health.state == nil or actor.record.health.state == "normal")
            if benignSocialLunge and actor.body and actor.body.setTarget then
                actor.body:setTarget(nil)
            end
            local isHardInterrupt = HARD_INTERRUPT_NPC_STATES[actionState] == true
            if isHardInterrupt and not allowedDowned and not benignSocialLunge then
                -- Never let npcAnimation.IsOwned mask injury/stagger/fall/knockdown/combat states.
                return false, actorFailureReason(
                    "npc_action_state_interrupted",
                    actorID,
                    actor.body
                )
            end
            local ownedBumpOnly = (actionState == "bumped")
                and npcAnimation.IsOwned(actor.body, session.sessionId)
            if unsafeNPCActionState(actor.body)
                and not allowedDowned
                and not benignSocialLunge
                and not ownedBumpOnly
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
            local health = actor.record and actor.record.health or nil
            if health and tostring(health.state or "normal") == "incapacitated"
                and actor.allowIncapacitated ~= true
            then
                return false, "npc_incapacitated:" .. tostring(actorID)
            end
            if traversalActive and not traversalOwned then
                return false, "npc_traversal_started:" .. tostring(actorID)
            end
            local runtime = actor.record and actor.record.runtime or nil
            if not isCarrySession(session) then
                if health and timestamp < (tonumber(health.recentDamageUntil) or 0) then
                    return false, "npc_recent_damage:" .. tostring(actorID)
                end
                if runtime and timestamp < (tonumber(runtime.inCombatUntil) or 0) then
                    return false, "npc_in_combat:" .. tostring(actorID)
                end
                if runtime and runtime.fleeState and runtime.fleeState.active == true then
                    return false, "npc_fleeing:" .. tostring(actorID)
                end
                if runtime and type(runtime.target) == "table" and runtime.target.kind ~= nil then
                    return false, "npc_combat_target:" .. tostring(actorID)
                end
                local percCache = PsychopatzCore and PsychopatzCore.PerceptionCache or nil
                if percCache and type(percCache.GetThreatSnapshot) == "function" then
                    local snap = percCache.GetThreatSnapshot(actor.body, {
                        dangerRadius = SOCIAL_THREAT_RADIUS,
                        panicRadius = SOCIAL_THREAT_RADIUS,
                        wallBypassRadius = 0,
                        nowMs = timestamp,
                    })
                    if snap and (snap.panic == true
                        or (snap.hasThreat == true
                            and (tonumber(snap.nearestThreatDist) or 999) <= SOCIAL_THREAT_RADIUS))
                    then
                        return false, "threat_proximity:" .. tostring(actorID)
                    end
                end
            end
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
