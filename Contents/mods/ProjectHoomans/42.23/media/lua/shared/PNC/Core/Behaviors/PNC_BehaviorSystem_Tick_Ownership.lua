-- Ordered live-behavior ownership gates used before ordinary dispatch.
-- Unified ActionPlanService gate (retired separate runtime.behaviorScript tick split).
-- Kahlua2-safe Lua 5.1; <= 275 LOC.

PNC = PNC or {}
PNC.BehaviorSystem = PNC.BehaviorSystem or {}

local Behavior = PNC.BehaviorSystem
local H = Behavior.Internal and Behavior.Internal.TickOwnership
if type(H) ~= "table" then return Behavior end

local Support = require "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership_Support"
local holdForIncomingMedicalCare = Support.HoldForIncomingMedicalCare
local notifyGroupPreemption = Support.NotifyGroupPreemption
local ownClockMs = Support.OwnClockMs
local stampOwnSub = Support.StampOwnSub
local tickBehaviorLoot = Support.TickBehaviorLoot

local LiveBodyControl = H.LiveBodyControl
local FireSafety = H.FireSafety
local Suicide = H.Suicide
local Combat = H.Combat
local ThreatGuard = H.ThreatGuard
local AnimationScenes = H.AnimationScenes
local Treatment = H.Treatment
local choreographyOwnsBehavior = H.choreographyOwnsBehavior

local function stopIdleRoamLeasesFor(record, zombie, stopReason)
    local runtime = record and record.runtime or nil
    if not runtime then return end
    local executors = PNC.AutonomyExecutors or {}
    if runtime.roamAmbient then
        if executors.RoamAmbient and executors.RoamAmbient.Stop then
            executors.RoamAmbient.Stop(record, zombie, stopReason, "movement")
        else
            runtime.roamAmbient = nil
        end
    end
    if runtime.roamingSeat then
        if executors.RoamingSeat and executors.RoamingSeat.Stop then
            executors.RoamingSeat.Stop(record, zombie, stopReason)
        else
            runtime.roamingSeat = nil
        end
    end
end

function H.Run(record, zombie, now)
    local diag = PNC.PerformanceScalingDiagnostics
    local prof = diag and diag.Enabled == true
    local tStart = prof and ownClockMs() or 0
    local tFire, tCbt, tTg, tTrt, tLoot, tRest = 0, 0, 0, 0, 0, 0

    if record and record.runtime and record.runtime.suicideState
        and record.runtime.suicideState.phase == "ragdoll_settle"
        and Suicide and Suicide.Tick and Suicide.Tick(record, zombie, now)
    then
        notifyGroupPreemption(record, 0, "ragdoll_settle", now)
        return true
    end

    if LiveBodyControl and LiveBodyControl.TickGroundedRecovery
        and LiveBodyControl.TickGroundedRecovery(record, zombie, now)
    then
        notifyGroupPreemption(record, 0, "grounded_recovery", now)
        return true
    end

    local s0 = prof and ownClockMs() or 0
    local fireHandled = FireSafety and FireSafety.Tick and FireSafety.Tick(record, zombie, now) or false
    if prof then tFire = ownClockMs() - s0 end
    if fireHandled then
        notifyGroupPreemption(record, 0, "fire_safety", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local cbtHandled = Combat and Combat.TickCommittedAction and Combat.TickCommittedAction(record, zombie) or false
    if prof then tCbt = ownClockMs() - s0 end
    if cbtHandled then
        notifyGroupPreemption(record, 1, "combat_committed", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local tgHandled = ThreatGuard and ThreatGuard.Tick and ThreatGuard.Tick(record, zombie, now) or false
    if prof then tTg = ownClockMs() - s0 end
    if tgHandled then
        notifyGroupPreemption(record, 1, "threat_guard", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if AnimationScenes and AnimationScenes.InterruptForSafety then
        AnimationScenes.InterruptForSafety(record, zombie, now)
    end

    if choreographyOwnsBehavior(record) then
        notifyGroupPreemption(record, 0, "choreography_lease", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if record and type(record.fleeState) == "table" and record.fleeState.active == true
        and PNC.BehaviorFlee and type(PNC.BehaviorFlee.Step) == "function"
    then
        if PNC.BehaviorFlee.Step(record, now, zombie) then
            notifyGroupPreemption(record, 1, "behavior_flee", now)
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end

    if holdForIncomingMedicalCare(record, now) then
        notifyGroupPreemption(record, 2, "incoming_medical_care", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if Suicide and Suicide.Tick and Suicide.Tick(record, zombie, now) then
        notifyGroupPreemption(record, 0, "suicide", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    -- Unified ActionPlanService ownership gate (retired separate runtime.behaviorScript tick split).
    local actionPlanSvc = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
    if actionPlanSvc and type(actionPlanSvc.TickActor) == "function" then
        if actionPlanSvc.TickActor(record, zombie, now) == true then
            stopIdleRoamLeasesFor(record, zombie, "semantic_action_plan")
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    elseif PNC.BehaviorActionPlanOwnership and type(PNC.BehaviorActionPlanOwnership.Get) == "function"
        and PNC.BehaviorActionPlanOwnership.Get(record) ~= nil
    then
        stopIdleRoamLeasesFor(record, zombie, "semantic_action_plan")
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    local leases = PNC.TaskLeaseService
    local runtime = record and record.runtime or nil
    local executors = PNC.AutonomyExecutors or {}
    local roamingAmbient = executors.RoamAmbient
    local roamingSeat = executors.RoamingSeat

    if AnimationScenes and AnimationScenes.Tick and AnimationScenes.Tick(record, zombie, now) then
        notifyGroupPreemption(record, 2, "animation_scene", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if runtime and runtime.medicalCare then
        notifyGroupPreemption(record, 2, "medical_care", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local trtHandled = Treatment and Treatment.Tick and Treatment.Tick(record, zombie, now) or false
    if prof then tTrt = ownClockMs() - s0 end
    if trtHandled then
        notifyGroupPreemption(record, 2, "treatment", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    local worldItemState = runtime and runtime.worldItem or nil
    if type(worldItemState) == "table" then
        local wiLease = leases and leases.ForNPC and leases.ForNPC(record.id) or nil
        local wiService = PNC.WorldItemService
        local wiIntent = wiService and wiService.GetActiveIntent and wiService.GetActiveIntent(record.id) or nil
        if (wiLease and wiLease.sourceDomain == "world_item") or wiIntent ~= nil then
            record.activeBehavior = worldItemState.action == "rip_bandage" and "RipClothing" or "ScavengeItem"
            notifyGroupPreemption(record, 2, "world_item", now)
            return true
        end
        runtime.worldItem = nil
    end

    local lootHandled, lootMs = tickBehaviorLoot(record, zombie, now, prof, stopIdleRoamLeasesFor)
    if prof then tLoot = lootMs end
    if lootHandled then
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local ambientState = runtime and runtime.roamAmbient or nil
    if ambientState and ambientState.taskLeaseId ~= nil then
        local activeLease = leases and leases.Get and leases.Get(ambientState.taskLeaseId) or nil
        if not activeLease then
            if roamingAmbient and roamingAmbient.Stop then
                roamingAmbient.Stop(record, zombie, "task_lease_released", "movement")
            else
                runtime.roamAmbient = nil
            end
        else
            if prof then tRest = ownClockMs() - s0 end
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end
    if roamingAmbient and roamingAmbient.Tick and roamingAmbient.Tick(record, zombie, now) then
        if prof then tRest = ownClockMs() - s0 end
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    local seatState = runtime and runtime.roamingSeat or nil
    if seatState and seatState.taskLeaseId ~= nil then
        local activeLease = leases and leases.Get and leases.Get(seatState.taskLeaseId) or nil
        if not activeLease then
            if roamingSeat and roamingSeat.Stop then
                roamingSeat.Stop(record, zombie, "task_lease_released")
            else
                runtime.roamingSeat = nil
            end
        else
            if prof then tRest = ownClockMs() - s0 end
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end
    if roamingSeat and roamingSeat.Tick and roamingSeat.Tick(record, zombie, now) then
        if prof then tRest = ownClockMs() - s0 end
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if runtime and runtime.groupPreemption ~= nil then
        notifyGroupPreemption(record, 4, "preemption_cleared", now)
    end
    if prof then tRest = ownClockMs() - s0 end
    stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
    return false
end

return Behavior
