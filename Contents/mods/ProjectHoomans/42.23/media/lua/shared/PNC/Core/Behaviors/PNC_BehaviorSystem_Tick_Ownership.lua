-- Ordered live-behavior ownership gates used before ordinary dispatch.

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.BehaviorSystem = PNC.BehaviorSystem or {}

local Behavior = PNC.BehaviorSystem
local H = Behavior.Internal and Behavior.Internal.TickOwnership
if type(H) ~= "table" then
    return Behavior
end

local LiveBodyControl = H.LiveBodyControl
local FireSafety = H.FireSafety
local Suicide = H.Suicide
local Combat = H.Combat
local ThreatGuard = H.ThreatGuard
local AnimationScenes = H.AnimationScenes
local Treatment = H.Treatment
local choreographyOwnsBehavior = H.choreographyOwnsBehavior

local function holdForIncomingMedicalCare(record, zombie, now)
    local runtime = record and record.runtime or nil
    local medicId = runtime and runtime.receivingMedicalCareBy or nil
    if medicId == nil then return false end
    local untilAt = tonumber(runtime.receivingMedicalCareUntil) or 0
    local active = false
    if untilAt == 0 or now <= untilAt then
        local registry = PNC.Registry
        local medic = registry and registry.Get and registry.Get(medicId) or nil
        local mState = medic and medic.alive ~= false
            and medic.runtime and medic.runtime.medicalCare or nil
        if mState and mState.phase == "treating"
            and tostring(mState.patientId or "") == tostring(record.id or "")
        then
            -- Mutual deadlock breaker: if both NPCs somehow entered treating on
            -- each other on the same tick, the lower ID keeps treating and the
            -- other releases its incoming hold.
            local selfMed = runtime.medicalCare
            if type(selfMed) == "table" and selfMed.phase == "treating"
                and tostring(selfMed.patientId or "") == tostring(medicId)
                and tostring(record.id or "") < tostring(medicId)
            then
                active = false
            else
                active = true
            end
        end
    end
    if not active then
        runtime.receivingMedicalCareBy = nil
        runtime.receivingMedicalCareTaskId = nil
        runtime.receivingMedicalCareUntil = nil
        return false
    end
    return true
end

local function notifyGroupPreemption(record, priority, reason, now)
    local groupNav = PNC.GroupNavigationService
    if groupNav and groupNav.NotifyPreemption then
        groupNav.NotifyPreemption(record, priority, reason, now)
    end
end

local function ownClockMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
    if not prof or not record or not record.runtime then return end
    local total = ownClockMs() - tStart
    if total >= 40 then
        local cbtDetail = record.runtime._cbtSub
            and ("[" .. tostring(record.runtime._cbtSub) .. "]") or ""
        record.runtime._cbtSub = nil
        local tgDetail = record.runtime._tgSub
            and ("[" .. tostring(record.runtime._tgSub) .. "]") or ""
        record.runtime._ownSub = "fire=" .. tostring(tFire)
            .. ",cbt=" .. tostring(tCbt or 0) .. cbtDetail
            .. ",tg=" .. tostring(tTg) .. tgDetail
            .. ",trt=" .. tostring(tTrt)
            .. ",loot=" .. tostring(tLoot)
            .. ",rest=" .. tostring(tRest)
    end
end

function H.Run(record, zombie, now)
    local diag = PNC.PerformanceScalingDiagnostics
    local prof = diag and diag.Enabled == true
    local tStart = prof and ownClockMs() or 0
    local tFire, tCbt, tTg, tTrt, tLoot, tRest = 0, 0, 0, 0, 0, 0

    -- If an NPC is in the fatal suicide ragdoll-settle phase, let BehaviorSuicide
    -- own the body until ragdoll physics finishes instead of letting grounded
    -- recovery stand them back up.
    if record and record.runtime and record.runtime.suicideState
        and record.runtime.suicideState.phase == "ragdoll_settle"
        and Suicide and Suicide.Tick
        and Suicide.Tick(record, zombie, now)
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
    local fireHandled = FireSafety and FireSafety.Tick
        and FireSafety.Tick(record, zombie, now) or false
    if prof then tFire = ownClockMs() - s0 end
    if fireHandled then
        notifyGroupPreemption(record, 0, "fire_safety", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local cbtHandled = Combat and Combat.TickCommittedAction
        and Combat.TickCommittedAction(record, zombie) or false
    if prof then tCbt = ownClockMs() - s0 end
    if cbtHandled then
        notifyGroupPreemption(record, 1, "combat_committed", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    s0 = prof and ownClockMs() or 0
    local tgHandled = ThreatGuard and ThreatGuard.Tick
        and ThreatGuard.Tick(record, zombie, now) or false
    if prof then tTg = ownClockMs() - s0 end
    if tgHandled then
        notifyGroupPreemption(record, 1, "threat_guard", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if AnimationScenes and AnimationScenes.InterruptForSafety then
        AnimationScenes.InterruptForSafety(
            record,
            zombie,
            now
        )
    end

    if choreographyOwnsBehavior(record) then
        notifyGroupPreemption(record, 0, "choreography_lease", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if record and type(record.fleeState) == "table"
        and record.fleeState.active == true
        and PNC.BehaviorFlee
        and type(PNC.BehaviorFlee.Step) == "function"
    then
        local fled = PNC.BehaviorFlee.Step(record, now, zombie)
        if fled then
            notifyGroupPreemption(record, 1, "behavior_flee", now)
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end

    if holdForIncomingMedicalCare(record, zombie, now) then
        notifyGroupPreemption(record, 2, "incoming_medical_care", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    if Suicide and Suicide.Tick
        and Suicide.Tick(record, zombie, now)
    then
        notifyGroupPreemption(record, 0, "suicide", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    local scriptRunner = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptRunner or nil
    if scriptRunner then
        local tickFn = scriptRunner.Tick or scriptRunner.Reconcile
        if type(tickFn) == "function" and tickFn(record, zombie, now) then
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end

    local leases = PNC.TaskLeaseService
    local runtime = record and record.runtime or nil
    local executors = PNC.AutonomyExecutors or {}
    local roamingAmbient = executors.RoamAmbient
    local roamingSeat = executors.RoamingSeat

    local function stopIdleRoamLeases(stopReason)
        if not runtime then return end
        if runtime.roamAmbient then
            if roamingAmbient and roamingAmbient.Stop then
                roamingAmbient.Stop(record, zombie, stopReason, "movement")
            else
                runtime.roamAmbient = nil
            end
        end
        if runtime.roamingSeat then
            if roamingSeat and roamingSeat.Stop then
                roamingSeat.Stop(record, zombie, stopReason)
            else
                runtime.roamingSeat = nil
            end
        end
    end

    if AnimationScenes and AnimationScenes.Tick
        and AnimationScenes.Tick(record, zombie, now)
    then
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
    local trtHandled = Treatment and Treatment.Tick
        and Treatment.Tick(record, zombie, now) or false
    if prof then tTrt = ownClockMs() - s0 end
    if trtHandled then
        notifyGroupPreemption(record, 2, "treatment", now)
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    -- World-item actions (corpse-cloth ripping, urgent bandage/food grabs) are
    -- driven by Tasking -> WorldItemExecutor. Yield behavior dispatch while a
    -- world_item lease/intent owns the actor so AtHome / FollowOwner / Travel
    -- cannot overwrite MoveIntent, HaltMovement, or activeBehavior on the same tick.
    local worldItemState = runtime and runtime.worldItem or nil
    if type(worldItemState) == "table" then
        local wiLease = leases and leases.ForNPC and leases.ForNPC(record.id) or nil
        local wiService = PNC.WorldItemService
        local wiIntent = wiService and wiService.GetActiveIntent
            and wiService.GetActiveIntent(record.id) or nil
        if (wiLease and wiLease.sourceDomain == "world_item") or wiIntent ~= nil then
            record.activeBehavior = worldItemState.action == "rip_bandage"
                and "RipClothing" or "ScavengeItem"
            notifyGroupPreemption(record, 2, "world_item", now)
            return true
        end
        runtime.worldItem = nil
    end

    -- Unified player-bounded opportunistic & directed looting runs BEFORE idle
    -- ambient roam/seat. Passive world-object looting only runs inside the
    -- PsychopatzCore.PlayerProximity active player bubble (MP-safe across all
    -- online players); explicit player orders always execute.
    local behaviorLoot = PNC.BehaviorLoot
    if behaviorLoot and type(behaviorLoot.Tick) == "function" then
        local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
        local hasExplicitLootOrder = type(runtime) == "table" and type(runtime.lootContainerOrder) == "table"
        local hasActiveLootTarget = type(runtime) == "table" and type(runtime.lootTarget) == "table"
        -- O(1) idle loot gate: when no loot target or container order is active,
        -- avoid repeating policy/proximity/SafeHouse lookups on every behavior tick.
        local lootDue = hasExplicitLootOrder
            or hasActiveLootTarget
            or not runtime
            or now >= (tonumber(runtime._nextIdleLootTickAt) or 0)
            or now < ((tonumber(runtime._nextIdleLootTickAt) or 0) - 60000)
        if lootDue then
            s0 = prof and ownClockMs() or 0
            local isFollowing = type(record.orderSpec) == "table"
                and tostring(record.orderSpec.kind or "") == "follow"
            local allowLootTick = true

            if not hasExplicitLootOrder and prox and type(prox.IsWithinPlayerBubble) == "function" then
                if hasActiveLootTarget then
                    local insideHyst = prox.IsWithinPlayerBubble(record, prox.DEFAULT_HYSTERESIS_RADIUS or 28, {
                        allowUnknown = true,
                    })
                    if not insideHyst then
                        if type(behaviorLoot.Cancel) == "function" then
                            behaviorLoot.Cancel(record)
                        end
                        allowLootTick = false
                    end
                else
                    local insideBubble = prox.IsWithinPlayerBubble(record, prox.DEFAULT_BUBBLE_RADIUS or 22, {
                        allowUnknown = true,
                    })
                    if not insideBubble then
                        allowLootTick = false
                    end
                end
            end

            if allowLootTick then
                local leader = nil
                local ownerPlayer = nil
                if (isFollowing or record.recruited == true) and prox and type(prox.ResolveOwnerPlayer) == "function" then
                    ownerPlayer = prox.ResolveOwnerPlayer(record)
                    if isFollowing and ownerPlayer
                        and type(ownerPlayer.getX) == "function"
                        and type(ownerPlayer.getY) == "function"
                    then
                        leader = { x = ownerPlayer:getX(), y = ownerPlayer:getY() }
                    end
                elseif (isFollowing or record.recruited == true)
                    and not PC_RuntimeRole.IsServer()
                    and type(getSpecificPlayer) == "function"
                then
                    local okP, p = pcall(getSpecificPlayer, 0)
                    if okP and p then
                        ownerPlayer = p
                        if isFollowing and type(p.getX) == "function" and type(p.getY) == "function" then
                            leader = { x = p:getX(), y = p:getY() }
                        end
                    end
                end
                local lootRadius = isFollowing and 6 or 5
                if record.recruited ~= true and PNC.AbstractGroups
                    and type(PNC.AbstractGroups.FindByMember) == "function"
                then
                    local grp = PNC.AbstractGroups.FindByMember(record.id)
                    if type(grp) == "table" and (grp.mission == "SCAVENGE"
                        or grp.groupType == "SCAVENGER"
                        or grp.groupType == "LOOTER")
                    then
                        lootRadius = 10
                    end
                end
                local activeLoot = behaviorLoot.Tick(record, now, {
                    leader = leader,
                    ownerPlayer = ownerPlayer,
                    maxLeashDist = 8,
                    radius = lootRadius,
                })
                if prof then tLoot = ownClockMs() - s0 end
                if activeLoot then
                    stopIdleRoamLeases(hasExplicitLootOrder and "explicit_loot_order" or "opportunistic_loot")
                    stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
                    return true
                end
                if runtime and not hasExplicitLootOrder and not runtime.lootTarget then
                    runtime._nextIdleLootTickAt = now + 2000
                end
            else
                if prof then tLoot = ownClockMs() - s0 end
                if runtime then
                    runtime._nextIdleLootTickAt = now + 2000
                end
            end
        end
    end

    s0 = prof and ownClockMs() or 0
    local ambientState = runtime and runtime.roamAmbient or nil
    if ambientState and ambientState.taskLeaseId ~= nil then
        local activeLease = leases and leases.Get
            and leases.Get(ambientState.taskLeaseId) or nil
        if not activeLease then
            if roamingAmbient and roamingAmbient.Stop then
                roamingAmbient.Stop(
                    record, zombie, "task_lease_released", "movement")
            else
                runtime.roamAmbient = nil
            end
        else
            if prof then tRest = ownClockMs() - s0 end
            stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
            return true
        end
    end

    if roamingAmbient and roamingAmbient.Tick
        and roamingAmbient.Tick(record, zombie, now)
    then
        if prof then tRest = ownClockMs() - s0 end
        stampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
        return true
    end

    local seatState = runtime and runtime.roamingSeat or nil
    if seatState and seatState.taskLeaseId ~= nil then
        local activeLease = leases and leases.Get
            and leases.Get(seatState.taskLeaseId) or nil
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

    if roamingSeat and roamingSeat.Tick
        and roamingSeat.Tick(record, zombie, now)
    then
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
