-- Server-authoritative task request composition root.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.TaskRequestService = PNC.TaskRequestService or {}

local Service = PNC.TaskRequestService
Service.Commands = Service.Commands or {}
Service.Queries = Service.Queries or {}

require "PNC/Tasking/PNC_TaskRequestService_Commands"
-- [inlined from PNC_TaskRequestService_Snapshots.lua]
-- Unified task request snapshot read model.

local Definitions = PNC.TaskRequestDefinitions

local function activityFacilityDefinitionId(activity)
    local repository = PNC.SettlementRepository
    local facility = activity and activity.facilityId and repository
        and repository.GetFacility and repository.GetFacility(activity.facilityId)
        or nil
    return facility and facility.definitionId or nil
end

local MEDICAL_LIFECYCLE = {
    QUEUED = "QUEUED",
    WAITING_FOR_DOCTOR = "WAITING_WORKER",
    WAITING_FOR_SUPPLY = "WAITING_RESOURCE",
    CLAIMED = "CLAIMED",
    TRAVELING = "TRAVEL",
    AT_PATIENT = "WORKING",
    TREATING = "WORKING",
    COMPLETED = "COMPLETED",
    CANCELLED = "CANCELLED",
    FAILED = "FAILED",
    QUARANTINED = "FAILED",
}

local function taskGroup(sourceDomain, operation)
    sourceDomain = tostring(sourceDomain or "")
    operation = tostring(operation or "")
    if sourceDomain == "medical" then return "medical" end
    if sourceDomain == "NeedFacility" then return "needs" end
    if operation == "CORPSE_HAUL" then return "cleanup" end
    if operation == "PROVISION_PICKUP" then return "provision" end
    if sourceDomain == "fishing" or sourceDomain == "lumber"
        or sourceDomain == "farming" or sourceDomain == "scavenge"
    then
        return "zone"
    end
    return "production"
end

local function medicalLifecycleState(status)
    return MEDICAL_LIFECYCLE[tostring(status or "")] or "BLOCKED"
end

local function medicalWorker(task)
    local actorId = task and task.actorId
    return actorId and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(actorId) or nil
end

local function medicalTaskSnapshot(task, at)
    local patient = task.patientKind == "npc" and PNC.Registry
        and PNC.Registry.Get and PNC.Registry.Get(task.patientId) or nil
    local worker = medicalWorker(task)
    local woundParts = task.woundParts or {}
    local woundCount = #woundParts
    local woundIndex = math.max(1, tonumber(task.currentWoundIndex) or 1)
    local completedWounds = math.max(0, math.min(woundCount, woundIndex - 1))
    local state = medicalLifecycleState(task.status)
    local lastProgressAt = tonumber(task.lastProgressAt)
    return {
        id = task.id,
        requestId = task.id,
        sourceDomain = "medical",
        taskGroup = "medical",
        operation = task.operation,
        status = task.status,
        lifecycleState = state,
        currentPhase = task.phase or task.status,
        workerId = task.actorId,
        actorId = task.actorId,
        workerName = worker and tostring(worker.name or worker.id) or nil,
        patientKind = task.patientKind,
        patientId = task.patientId,
        patientName = patient and tostring(patient.name or patient.id)
            or tostring(task.patientId or task.patientKind or "patient"),
        woundPart = woundParts[woundIndex],
        woundCount = woundCount,
        completedWounds = completedWounds,
        severity = task.severity,
        priority = task.priority,
        source = task.source,
        sourceRef = task.sourceRef,
        communityId = task.communityId,
        factionId = task.factionId,
        blockedReason = task.blockedReason,
        blocker = task.blockedReason,
        failureReason = task.failureReason,
        createdAt = task.createdAt,
        updatedAt = task.updatedAt,
        lastProgressAt = lastProgressAt,
        retryAt = task.retryAt,
        retryCount = task.retryCount,
        revision = task.revision,
        ageMs = math.max(0, at - (tonumber(task.createdAt) or at)),
        percent = woundCount > 0
            and math.floor((completedWounds / woundCount) * 100 + 0.5)
            or 0,
        progress = completedWounds,
        requiredWork = math.max(1, woundCount),
        stalled = lastProgressAt ~= nil
            and not Definitions.IsTerminal(state)
            and state ~= Definitions.STATE.QUEUED
            and state ~= Definitions.STATE.WAITING_WORKER
            and state ~= Definitions.STATE.WAITING_RESOURCE
            and state ~= Definitions.STATE.BLOCKED
            and state ~= Definitions.STATE.CANCELLING
            and at - lastProgressAt >= 60000,
        durable = true,
        cancellable = (PNC.MedicalCareService.TERMINAL or {})
            [task.status] ~= true,
        cancelAction = "cancel_medical",
        cancelRequestId = task.id,
    }
end

local function compareStringAsc(a, b)
    local first = tonumber(a.createdAt) or math.huge
    local second = tonumber(b.createdAt) or math.huge
    if first ~= second then return first < second end
    return tostring(a.requestId) < tostring(b.requestId)
end

function Service.Queries.BuildSnapshot(colonyId, at)
    at = tonumber(at) or (PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0)
    local output = {}
    for _, task in ipairs(PNC.WorkService.Queries.BuildTaskSnapshot(colonyId)) do
        task.requestId = task.id
        task.sourceDomain = "production"
        task.lifecycleState = Definitions.FromWorkStatus(task.status)
        task.currentPhase = task.phase or task.lifecycleState
        task.taskGroup = taskGroup("production", task.operation)
        task.cancelAction = "cancel_work"
        task.cancelRequestId = task.requestId
        task.blocker = task.blockedReason
        task.ageMs = math.max(0, at - (tonumber(task.createdAt) or at))
        task.lastProgressAt = tonumber(task.lastProgressAt)
        task.stalled = task.lastProgressAt ~= nil
            and not Definitions.IsTerminal(task.lifecycleState)
            and task.lifecycleState ~= Definitions.STATE.QUEUED
            and task.lifecycleState ~= Definitions.STATE.WAITING_WORKER
            and task.lifecycleState ~= Definitions.STATE.BLOCKED
            and task.lifecycleState ~= Definitions.STATE.WAITING_RESOURCE
            and task.lifecycleState ~= Definitions.STATE.PAUSED
            and task.lifecycleState ~= Definitions.STATE.CANCELLING
            and at - task.lastProgressAt >= 60000
        task.durable = true
        task.cancellable = task.lifecycleState ~= Definitions.STATE.CANCELLING
        output[#output + 1] = task
    end
    local medicalById = {}
    local medical = PNC.MedicalCareService
    if medical and medical.List then
        for _, task in ipairs(medical.List(false)) do
            if (not colonyId or not task.communityId
                or tostring(task.communityId) == tostring(colonyId))
            then
                local row = medicalTaskSnapshot(task, at)
                medicalById[tostring(task.id)] = row
                output[#output + 1] = row
            end
        end
    end
    local seenActivities = {}
    for _, lease in pairs(PNC.TaskLeaseService and PNC.TaskLeaseService.ByID or {}) do
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(lease.npcId) or nil
        local activity = record and record.runtime
            and record.runtime.facilityActivity or nil
        if activity and tostring(activity.taskLeaseId or "")
            == tostring(lease.leaseId or "")
        then
            seenActivities[tostring(record.id)] = true
        end
        if lease.sourceDomain ~= "work" then
            local affiliation = record and record.affiliation or {}
            local recordColony = tostring(affiliation.communityID or "")
            if not colonyId or recordColony == tostring(colonyId) then
                local state = lease.phase == "TRAVEL" and Definitions.STATE.TRAVEL
                    or lease.phase == "WORKING" and Definitions.STATE.WORKING
                    or lease.phase == "CANCELLING"
                        and Definitions.STATE.CANCELLING
                    or Definitions.STATE.CLAIMED
                local medicalRow = lease.sourceDomain == "medical"
                    and medicalById[tostring(lease.sourceRef or "")] or nil
                if medicalRow then
                    medicalRow.status = state
                    medicalRow.lifecycleState = state
                    medicalRow.currentPhase = record and record.runtime
                        and record.runtime.medicalCare
                        and record.runtime.medicalCare.phase or lease.phase
                    medicalRow.workerId = lease.npcId
                    medicalRow.actorId = lease.npcId
                    medicalRow.workerName = record
                        and tostring(record.name or record.id) or nil
                    medicalRow.taskLeaseId = lease.leaseId
                    medicalRow.leaseTaskId = lease.taskId
                    medicalRow.executionMode = lease.executionMode
                    medicalRow.lastProgressAt = lease.lastProgressAt
                        or medicalRow.lastProgressAt
                    medicalRow.cancellable = lease.phase ~= "CANCELLING"
                    medicalRow.cancelAction = "cancel_task"
                    medicalRow.cancelRequestId = lease.taskId
                else
                    output[#output + 1] = {
                        id = lease.taskId, requestId = lease.taskId,
                        sourceDomain = lease.sourceDomain,
                        taskGroup = taskGroup(lease.sourceDomain,
                            activity and activity.capability or lease.kind),
                        operation = activity and activity.capability
                            or lease.kind,
                        status = state, lifecycleState = state,
                        currentPhase = activity and activity.phase
                            or lease.phase,
                        workerId = lease.npcId, npcId = lease.npcId,
                        workerName = record
                            and tostring(record.name or record.id),
                        createdAt = lease.startedAt,
                        lastProgressAt = lease.lastProgressAt,
                        ageMs = math.max(0, at
                            - (tonumber(lease.startedAt) or at)),
                        facilityId = activity and activity.facilityId
                            or lease.facilityId,
                        facilityDefinitionId =
                            activityFacilityDefinitionId(activity),
                        stationId = lease.facilitySlotId,
                        activityItemFullType = activity
                            and activity.activityItemFullType or nil,
                        taskLeaseId = lease.leaseId,
                        progress = 0, requiredWork = 1, percent = 0,
                        durable = false, cancellable = true,
                        cancelAction = "cancel_task",
                        cancelRequestId = lease.taskId,
                        sourceRef = lease.sourceRef,
                        executionMode = lease.executionMode,
                    }
                end
            end
        end
    end
    if PNC.Registry and PNC.Registry.ForEach then
        PNC.Registry.ForEach(function(record)
            local activity = record and record.runtime
                and record.runtime.facilityActivity or nil
            if not activity or seenActivities[tostring(record.id)] then return end
            local affiliation = record.affiliation or {}
            local recordColony = tostring(affiliation.communityID or "")
            if colonyId and recordColony ~= tostring(colonyId) then return end
            local activityId = "activity:" .. tostring(record.id)
            local facility = activity.facilityId and PNC.SettlementRepository
                and PNC.SettlementRepository.GetFacility(activity.facilityId)
                or nil
            local state = activity.phase == "TRAVEL" and Definitions.STATE.TRAVEL
                or activity.phase == "WORKING" and Definitions.STATE.WORKING
                or Definitions.STATE.CLAIMED
            output[#output + 1] = {
                id = activityId, requestId = activityId,
                sourceDomain = "facility_activity",
                taskGroup = "needs",
                operation = activity.capability or "facility_activity",
                status = state, lifecycleState = state,
                currentPhase = activity.phase, workerId = record.id,
                npcId = record.id,
                workerName = tostring(record.name or record.id),
                createdAt = activity.startedAt,
                lastProgressAt = activity.lastProgressAt,
                ageMs = math.max(0, at - (tonumber(activity.startedAt) or at)),
                facilityId = activity.facilityId,
                facilityDefinitionId = facility and facility.definitionId or nil,
                activityItemFullType = activity.activityItemFullType,
                taskLeaseId = activity.taskLeaseId,
                progress = 0, requiredWork = 1, percent = 0,
                durable = false, cancellable = true,
                cancelAction = "cancel_task",
                cancelRequestId = activityId,
                manual = activity.manual == true,
            }
        end)
    end
    PC_Util.sort(output, compareStringAsc)
    return output
end

return Service
