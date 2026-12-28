-- Puppet Opera NPC ownership acquire and release lifecycle.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}
PNC.Choreography.Override = PNC.Choreography.Override or {}

local Override = PNC.Choreography.Override
local Internal = Override.Internal or {}
local OVERRIDE_KEY = Internal.OverrideKey

local function continuationOf(record, context)
    local runtime = record and record.runtime or {}
    local scene = runtime.animationScene
    return {
        ownerKind = context and context.ownerKind or "idle",
        ownerToken = context and context.token or nil,
        orderKind = record and record.orderSpec
            and record.orderSpec.kind or nil,
        activeJob = record and record.activeJob or nil,
        activeBehavior = record and record.activeBehavior or nil,
        sceneID = scene and scene.id or nil,
        sceneRevision = scene and scene.revision or nil,
    }
end

function Override.Acquire(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then
        return false, "npc_override_arguments_invalid"
    end
    local record = actor.record
    local body = actor.body
    local runtime = Internal.RuntimeOf(record)
    local accepted
    local info
    local currentScene
    local continuation
    local modData
    local halted
    local haltReason
    local acquiredAt
    if not runtime or not body then
        return false, "npc_override_actor_unavailable"
    end
    accepted, info = Override.CanAcquire(record, body, {
        sessionId = session.sessionId,
        allowIncapacitated = actor.allowIncapacitated == true,
    })
    if accepted ~= true then return false, info end
    continuation = continuationOf(record, info.context)
    -- Cleanly stand up casually seated NPCs before claiming the choreography lease
    -- so standing social scenes (kiss/hug) do not abort on tick 1 with npc_became_seated.
    local activeJobStr = tostring(record.activeJob or "")
    local isFacilitySit = (runtime.facilityActivity and runtime.facilityActivity.seating == true)
        or (runtime.facilityActivity and tostring(runtime.facilityActivity.jobID or "") == "facility.living.sit")
        or activeJobStr == "facility.living.sit"
    if isFacilitySit and PNC.FacilityJobs and type(PNC.FacilityJobs.Stop) == "function" then
        PNC.FacilityJobs.Stop(record, "choreography_override")
    end
    if runtime.roamingSeat and PNC.AutonomyExecutors
        and PNC.AutonomyExecutors.RoamingSeat
        and type(PNC.AutonomyExecutors.RoamingSeat.Stop) == "function"
    then
        PNC.AutonomyExecutors.RoamingSeat.Stop(record, body, "choreography_override")
    end
    if runtime.companionMirrorSit and runtime.companionMirrorSit.active == true
        and PNC.BehaviorCompanion and PNC.BehaviorCompanion.Internal
        and PNC.BehaviorCompanion.Internal.MirrorSit
        and type(PNC.BehaviorCompanion.Internal.MirrorSit.Stop) == "function"
    then
        PNC.BehaviorCompanion.Internal.MirrorSit.Stop(record, body, "choreography_override")
    end
    if body.isSitOnGround and body:isSitOnGround() == true and body.setSitOnGround then
        body:setSitOnGround(false)
    end
    if PNC.LiveBodyControl and type(PNC.LiveBodyControl.StandUp) == "function" then
        local isSeated = (type(PNC.LiveBodyControl.IsSeated) == "function" and PNC.LiveBodyControl.IsSeated(record, body))
            or isFacilitySit
        if isSeated then
            PNC.LiveBodyControl.StandUp(record, body, "choreography_override")
        end
    end
    currentScene = runtime.animationScene
    if currentScene then
        local scenes = Internal.Scenes
        if not scenes or not scenes.Suspend then
            return false, "npc_scene_suspend_unavailable"
        end
        local suspended, suspendReason = scenes.Suspend(
            record,
            body,
            "choreography_override"
        )
        if suspended ~= true or runtime.animationScene then
            return false, suspendReason or "npc_scene_would_not_release"
        end
    end
    modData = body.getModData and body:getModData() or nil
    if modData
        and Internal.ReplaceableBump(body)
        and PNC.Animation
        and PNC.Animation.FinishBump
    then
        PNC.Animation.FinishBump(body, true)
    end
    if Internal.PathIsActive(runtime) then
        local common = Internal.Common
        local pathService = Internal.PathService
        if common and common.HaltMovement then
            halted, haltReason = common.HaltMovement(
                record,
                body,
                "choreography_override"
            )
            if halted == false then
                return false, haltReason or "npc_movement_pause_rejected"
            end
        elseif pathService and pathService.Commands
            and pathService.Commands.Reset
        then
            halted, haltReason = pathService.Commands.Reset(
                record,
                body,
                "choreography_override"
            )
            if halted == false then
                return false, haltReason or "npc_movement_pause_rejected"
            end
        else
            return false, "npc_movement_pause_unavailable"
        end
    end
    acquiredAt = Internal.Now()
    runtime[OVERRIDE_KEY] = {
        sessionId = tostring(session.sessionId),
        ownerId = tostring(session.ownerId or ""),
        ownerKind = tostring(info.ownerKind or "idle"),
        ownerToken = info.ownerToken,
        acquiredAt = acquiredAt,
        nextReservationRenewAt = acquiredAt,
        continuation = continuation,
    }
    record.activeJob = "Choreography"
    record.activeBehavior = "Choreography:" .. tostring(session.sessionId)
    actor.overrideOwned = true
    actor.overrideOwnerKind = info.ownerKind
    actor.lastReason = info.suspendable
        and "npc_owner_suspended" or "npc_owner_claimed"
    return true, actor.lastReason
end

function Override.Release(session, actor)
    if type(session) ~= "table" or type(actor) ~= "table" then
        return false, "npc_override_arguments_invalid"
    end
    local record = actor.record
    local runtime = record and record.runtime or nil
    local state = runtime and runtime[OVERRIDE_KEY] or nil
    local continuation = state and state.continuation or nil
    if not state
        or tostring(state.sessionId or "")
            ~= tostring(session.sessionId or "")
    then
        return false, "npc_override_not_owned"
    end
    local intent = runtime.moveIntent
    local moveIntent = Internal.MoveIntent
    if intent
        and tostring(intent.choreographySessionId or "")
            == tostring(session.sessionId or "")
        and moveIntent and moveIntent.Hold
    then
        moveIntent.Hold(
            record,
            "choreography_restore",
            Internal.ActorControl.MakeOwner(session.sessionId)
        )
    end
    runtime[OVERRIDE_KEY] = nil
    Internal.MarkTaskLeaseResumed(record, Internal.Now())
    if record.activeJob == "Choreography"
        and continuation
        and tostring(record.orderSpec and record.orderSpec.kind or "")
            == tostring(continuation.orderKind or "")
    then
        record.activeJob = continuation.activeJob
        record.activeBehavior = continuation.activeBehavior
    elseif record.activeJob == "Choreography" then
        record.activeJob = nil
        record.activeBehavior = nil
    end
    local scheduler = Internal.Scheduler
    if scheduler and scheduler.Schedule and record.id then
        scheduler.Schedule(record, Internal.Now() + 50)
    end
    actor.overrideOwned = false
    actor.lastReason = "npc_owner_restored"
    return true, "npc_owner_restored"
end

return Override
