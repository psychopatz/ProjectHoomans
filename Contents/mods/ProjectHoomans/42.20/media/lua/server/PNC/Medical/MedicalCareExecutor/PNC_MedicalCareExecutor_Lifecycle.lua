if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Executor = PNC and PNC.MedicalCareExecutor
if not Executor then return end
local Internal = Executor.Internal
local Service = Internal.Service
local Status = Internal.Status
local Registry = Internal.Registry
local WorkPolicy = Internal.WorkPolicy
local Recovery = Internal.Recovery
local preflightMissingSupply = Internal.preflightMissingSupply
local hasTaskBandage = Internal.hasTaskBandage
local Treatment = Internal.Treatment
local Common = Internal.Common

local lastCandidateSupportAt = {}
local CANDIDATE_SUPPORT_COOLDOWN_MS = 8000
local lastGlobalSupportAt = -2000
local GLOBAL_SUPPORT_COOLDOWN_MS = 1500
local lastPreflightSweepAt = -1
local lastNoActionableRev = nil
local cachedListAt = -1
local cachedListRev = nil
local cachedListTasks = nil
local emptyCandByNpc = {}
local EMPTY_CAND_CACHE_MS = 1000

function Executor.OnWorkPolicyChanged(event)
    local job = event and (event.entityId
        or (event.payload and event.payload.job)) or nil
    if job ~= nil and tostring(job) ~= "MedicalCare" then return end
    lastNoActionableRev = nil
    local npcId = event and event.npcId and tostring(event.npcId) or nil
    if npcId and npcId ~= "" then
        emptyCandByNpc[npcId] = nil
    else
        emptyCandByNpc = {}
    end
end

if PNC.Tasking and PNC.Tasking.Events
    and type(PNC.Tasking.Events.Subscribe) == "function"
    and not Executor._policySubscribed
then
    PNC.Tasking.Events.Subscribe("WORK_POLICY_CHANGED",
        Executor.OnWorkPolicyChanged, "medical_care_policy")
    Executor._policySubscribed = true
end

local function runBandageSupportSweep(tasks, at)
    local globalReady = (at - lastGlobalSupportAt >= GLOBAL_SUPPORT_COOLDOWN_MS)
        or (at < lastGlobalSupportAt)
    if not globalReady then return 0 end
    local dispatched = 0
    for i = 1, #tasks do
        local task = tasks[i]
        local supplyTask = (task.status == Status.QUEUED or task.status == Status.WAITING_FOR_DOCTOR)
            and preflightMissingSupply(task, at) or nil
        local supportTaskId = supplyTask and supplyTask.id
            or (task.status == Status.WAITING_FOR_SUPPLY and task.id or nil)
        if supportTaskId then
            local lastAt = tonumber(lastCandidateSupportAt[supportTaskId]) or -CANDIDATE_SUPPORT_COOLDOWN_MS
            if at - lastAt >= CANDIDATE_SUPPORT_COOLDOWN_MS or at < lastAt then
                lastCandidateSupportAt[supportTaskId] = at
                lastGlobalSupportAt = at
                Executor.RequestBandageSupport(supportTaskId)
                dispatched = dispatched + 1
                break
            end
        end
    end
    return dispatched
end

function Executor.PumpSupplySupport(now)
    local svcRev = Service.Revision
    if svcRev ~= nil and lastNoActionableRev == svcRev then
        return 0
    end
    local at = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local tasks = Service.List(false)
    if type(tasks) ~= "table" or #tasks == 0 then
        if svcRev ~= nil then lastNoActionableRev = svcRev end
        return 0
    end
    return runBandageSupportSweep(tasks, at)
end

if not Executor._supplyPumpRegistered then
    local TickRegistry = PNC.Server and PNC.Server.TickRegistry or nil
    if TickRegistry and type(TickRegistry.Register) == "function" then
        Executor._supplyPumpRegistered = true
        TickRegistry.Register("medical_supply_support", {
            phase = "finish",
            priority = 85,
            intervalMs = 2500,
            deferrable = true,
            isIdle = function()
                local svcRev = Service and Service.Revision or nil
                return svcRev ~= nil and lastNoActionableRev == svcRev
            end,
            pump = function(at)
                Executor.PumpSupplySupport(at)
            end,
        })
    end
end

function Executor.GetCandidates(npcId)
    local actor = Registry and Registry.Get and Registry.Get(npcId) or nil
    local candidates = {}
    if not actor or not WorkPolicy.IsEnabled(actor, "MedicalCare") then return candidates end
    local svcRev = Service.Revision
    if svcRev ~= nil and lastNoActionableRev == svcRev then
        return candidates
    end
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local npcKey = tostring(npcId)
    local emptyEntry = emptyCandByNpc[npcKey]
    if svcRev ~= nil and emptyEntry
        and emptyEntry.rev == svcRev
        and emptyEntry.invRev == (tonumber(actor.inventory and actor.inventory.revision) or 0)
        and now >= emptyEntry.at and (now - emptyEntry.at) < EMPTY_CAND_CACHE_MS
    then
        return candidates
    end
    local tasks
    local cacheFresh = cachedListTasks ~= nil
        and ((svcRev ~= nil and cachedListRev == svcRev and now >= cachedListAt and (now - cachedListAt) < 500)
            or (svcRev == nil and cachedListAt == now))
    if cacheFresh then
        tasks = cachedListTasks
    else
        tasks = Service.List(false)
        cachedListAt = now
        cachedListRev = svcRev
        cachedListTasks = tasks
    end
    if #tasks == 0 then
        if svcRev ~= nil then lastNoActionableRev = svcRev end
        return candidates
    end
    local anyActionable = false
    for i = 1, #tasks do
        local t = tasks[i]
        if t and (t.actorId == nil or tostring(t.actorId) == ""
            or tostring(t.actorId) == npcKey
            or t.status == Status.QUEUED
            or t.status == Status.WAITING_FOR_DOCTOR
            or t.status == Status.WAITING_FOR_SUPPLY)
        then
            anyActionable = true
            break
        end
    end
    if not anyActionable then
        if svcRev ~= nil then lastNoActionableRev = svcRev end
        return candidates
    end
    lastNoActionableRev = nil
    local at = PNC.Core.Now()
    -- In live server runs, bandage support preflight runs in the throttled
    -- finish-phase TickRegistry pump so GetCandidates stays pure/read-only.
    -- Keep a throttled fallback only when TickRegistry is absent (unit tests).
    if not Executor._supplyPumpRegistered then
        local actorInCombat = actor.runtime
            and (actor.runtime.target ~= nil or actor.runtime.attackAction ~= nil)
        if not actorInCombat and (at ~= lastPreflightSweepAt) then
            lastPreflightSweepAt = at
            runBandageSupportSweep(tasks, at)
        end
    end
    for i = 1, #tasks do
        local task = tasks[i]
        if #candidates == 0 then
            local ready = (tonumber(task.retryAt) or 0) <= at
            local supplyReady = task.status == Status.WAITING_FOR_SUPPLY
                and hasTaskBandage(actor, task)
            if (ready and task.status ~= Status.WAITING_FOR_SUPPLY)
                or supplyReady
            then
                local valid = Internal.CanTreat(actor, task, tasks)
                if valid then
                    candidates[1] = {
                        taskId = "medical_care:" .. tostring(task.id)
                            .. ":" .. tostring(npcId),
                        npcId = tostring(npcId),
                        kind = "MEDICAL_CARE",
                        sourceDomain = "medical",
                        sourceRef = task.id,
                        precedence = (tonumber(task.priority) or 0) >= 100
                            and "CRITICAL_NEED"
                            or ((tonumber(task.priority) or 0) >= 60
                                and "HIGH_WORK" or "NORMAL_NEED"),
                        urgency = math.max(0, math.min(1,
                            (tonumber(task.priority) or 0) / 100)),
                        workPriority = WorkPolicy.GetPriority(actor, "MedicalCare"),
                        capability = "MEDICAL_CARE",
                        interruptPolicy = "NORMAL",
                        revision = task.revision,
                        createdAt = task.createdAt,
                    }
                end
            end
        end
    end
    if #candidates == 0 and svcRev ~= nil then
        emptyCandByNpc[npcKey] = {
            rev = svcRev,
            invRev = tonumber(actor.inventory and actor.inventory.revision) or 0,
            at = at,
        }
    else
        emptyCandByNpc[npcKey] = nil
    end
    return candidates
end

function Executor.Validate(intent)
    local actor = Registry and Registry.Get and Registry.Get(intent and intent.npcId) or nil
    local task = Service.Get(intent and intent.sourceRef)
    if not task or Service.TERMINAL[task.status] then return false end
    return Internal.CanTreat(actor, task) == true
end

function Executor.Assign(intent)
    local task = Service.Get(intent and intent.sourceRef)
    local actorId = intent and tostring(intent.npcId or "") or ""
    local actor = Registry and Registry.Get and Registry.Get(actorId) or nil
    local valid = task and actor and Internal.CanTreat(actor, task)
    local changed
    if not valid then return nil, "medical_task_invalid" end
    if task.actorId and tostring(task.actorId) ~= actorId then
        return nil, "medical_task_claimed"
    end
    changed = Service.SetPhase(task.id, Status.CLAIMED, {
        actorId = actorId,
        clearReservation = true,
        clearBlockedReason = true,
    })
    if not changed then return nil, "medical_task_claim_failed" end
    return {
        executionMode = "LIVE",
        resourceKey = task.id,
        resourceKind = "MEDICAL_CARE",
    }
end

function Executor.Start(lease)
    local task = Service.Get(lease and lease.sourceRef)
    local record = Registry and Registry.Get and Registry.Get(lease.npcId) or nil
    local now = PNC.Core.Now()
    if not task or not record then return false, "medical_actor_unavailable" end
    record.runtime = record.runtime or {}
    record.runtime.medicalCare = {
        phase = "traveling",
        taskId = task.id,
        patientId = task.patientId,
        startedAt = now,
        lastObservedAt = now,
    }
    record.runtime.forceSyncEvent = "medical_care_started"
    record.activeBehavior = "MedicalCare"
    record.runtime.tacticalState = "medical_care"
    if PNC.TaskLeaseService and PNC.TaskLeaseService.SetPhase then
        PNC.TaskLeaseService.SetPhase(lease.leaseId, "TRAVEL")
    end
    Service.SetPhase(task.id, Status.TRAVELING, {
        actorId = lease.npcId,
        clearBlockedReason = true,
    })
    return true
end

function Executor.CanContinue(lease)
    local task = Service.Get(lease and lease.sourceRef)
    local record = Registry and Registry.Get and Registry.Get(lease and lease.npcId) or nil
    if not task or Service.TERMINAL[task.status] then return false end
    if not record or record.alive == false then return false end
    return tostring(task.actorId or "") == tostring(lease and lease.npcId or "")
end

function Executor.GetRecoveryState(lease)
    local task = Service.Get(lease and lease.sourceRef)
    local record = Registry and Registry.Get and Registry.Get(lease and lease.npcId) or nil
    local snapshot
    if not task or Service.TERMINAL[task.status] then return { terminal = true } end
    snapshot = {
        phase = "WAITING",
        lastProgressAt = task.lastProgressAt or lease and lease.lastProgressAt,
        watchable = false,
    }
    if task.status == Status.TRAVELING then
        snapshot.phase = "TRAVEL"
        snapshot.watchable = true
        if Recovery and Recovery.ApplyMovementRecovery then
            snapshot = Recovery.ApplyMovementRecovery(snapshot, lease, record)
        end
    elseif task.status == Status.AT_PATIENT
        or task.status == Status.TREATING
    then
        snapshot.phase = "WORKING"
        snapshot.watchable = true
        snapshot.timeoutMs = 15000
        snapshot.recoveryReason = "medical_treatment_timeout"
    end
    return snapshot
end


return Executor
