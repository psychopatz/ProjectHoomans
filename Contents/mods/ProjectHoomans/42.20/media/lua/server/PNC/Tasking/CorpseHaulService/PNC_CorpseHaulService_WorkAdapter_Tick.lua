-- Corpse haul live and abstract execution progression.
--
-- This provider owns phase advancement and delegates durable effects and
-- cleanup through the work adapter's explicit internal boundaries.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.CorpseHaulService
local Internal = Service.Internal
local Core = PNC.Core
local Registry = PNC.Registry
local Work = PNC.WorkService
local WorkRepository = PNC.WorkRepository
local Status = PNC.WorkDefinitions and PNC.WorkDefinitions.STATUS or {}
local Definitions = PNC.WorkDefinitions
local WorldClock = PNC.WorldClock
    or require "PNC/Core/Base/PNC_WorldClock"

local function currentWorldAgeHours(at)
    if WorldClock and type(WorldClock.GetWorldAgeHours) == "function" then
        local hours, available = WorldClock.GetWorldAgeHours(at, true)
        if available == true and tonumber(hours) ~= nil then
            return tonumber(hours)
        end
    end
    if type(_G and _G.getGameTime) == "function" then
        local gt = _G.getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            local val = tonumber(gt:getWorldAgeHours())
            if val ~= nil then return val end
        end
    end
    return nil
end

local operationFailure = Internal.operationFailure
local assignmentForWorkOrder = Internal.assignmentForWorkOrder
local workTaskFor = Internal.workTaskFor
local setWorkPhase = Internal.setWorkPhase
local waitForWorld = Internal.waitForWorld
local isDropPointAllowed = Internal.isDropPointAllowed
local actionStatus = Internal.actionStatus
local transferCorpse = Internal.transferCorpse
local deferredEffectFor = Internal.deferredEffectFor
local deferredWait = Internal.deferredWait
local applyDeferredTransfer = Internal.applyDeferredTransfer

local function releaseAbstractWorker(order)
    if not order or not order.workerId or not Work
        or not Work.Commands or not Work.Commands.ReleaseWorker
    then return true end
    local released, reason = Work.Commands.ReleaseWorker(order.workerId,
        "world_effect_pending")
    return released == true, reason or "WORLD_EFFECT_WORKER_RELEASE_FAILED"
end

---Observes CorpseHaul live travel through WorkToilRunner when available.
local function observeCorpseApproach(order, task, record, body, targetKey, targetPos, now)
    local runner = PNC and PNC.WorkToilRunner
    if not runner or type(runner.ObserveLiveApproach) ~= "function" then
        return true
    end
    local status = runner.ObserveLiveApproach(record, body, targetKey, targetPos, now, {
        watchSlot = "corpse_haul",
        issueMove = false,
        haltOnArrival = false,
        isArrived = function() return false end,
    })
    if record.runtime and record.runtime.workApproachDiagnostic ~= nil then
        record.runtime.corpseHaulTravelDiagnostic = record.runtime.workApproachDiagnostic
    end
    if status == "stalled" then
        return operationFailure(order, task, record, "TRAVEL", "TRAVEL_STALLED")
    end
    return true
end

local function tickAbstractWorkOrder(order)
    order = WorkRepository and WorkRepository.Get(order and order.id) or order
    if not order then return false, "WORK_ORDER_UNAVAILABLE" end
    if order.status == Status.WORLD_EFFECT_PENDING then
        local result = applyDeferredTransfer(order)
        if type(result) == "table" then
            if result.status == "TERMINAL_DROP" then
                return false, result.reason or "WORLD_EFFECT_PAYLOAD_INVALID"
            end
            return true, result.reason
        end
        return result
    end
    local assignment = assignmentForWorkOrder(order)
    local record = order.workerId and Registry and Registry.Get
        and Registry.Get(order.workerId) or nil
    if not assignment then
        return operationFailure(order, nil, record, "ABSTRACT",
            "CORPSE_PAYLOAD_INVALID")
    end
    if not record or record.alive == false then
        return operationFailure(order, nil, record, "ABSTRACT",
            "ABSTRACT_WORKER_UNAVAILABLE")
    end
    local current = Core.Now()
    local currentHours = currentWorldAgeHours(current)
    local previous = tonumber(order.lastAbstractAt)
        or tonumber(order.lastProgressAt) or current
    local elapsed, newHours
    if WorldClock and type(WorldClock.ElapsedWorkSeconds) == "function" then
        elapsed, newHours = WorldClock.ElapsedWorkSeconds(
            order.lastAbstractHours, currentHours, previous, current,
            tonumber(Definitions.BALANCE.maxElapsedSeconds) or 10)
    else
        elapsed = math.max(0, math.min(
            tonumber(Definitions.BALANCE.maxElapsedSeconds) or 10,
            (current - previous) / 1000))
    end
    local rate, rateReason = Definitions.WorkRate(record,
        order.requiredSkills, 1, 1)
    order.lastAbstractAt = current
    if newHours ~= nil then order.lastAbstractHours = newHours end
    if rate <= 0 then
        return operationFailure(order, nil, record, "ABSTRACT",
            rateReason or "ABSTRACT_WORK_RATE_UNAVAILABLE")
    end
    if elapsed <= 0 then return true end
    order.status = Status.WORKING
    order.progress = math.min(order.requiredWork,
        (tonumber(order.progress) or 0) + rate * elapsed)
    order.lastProgressAt, order.updatedAt = current, current
    order.revision = (tonumber(order.revision) or 0) + 1
    if order.progress < order.requiredWork then
        if WorkRepository then WorkRepository.MarkDirty() end
        return true
    end
    order.progress = order.requiredWork
    order.worldEffect = order.worldEffect or deferredEffectFor(order, assignment)
    order.worldEffect.kind = "CORPSE_TRANSFER"
    local waitResult = deferredWait(order, order.worldEffect,
        "WORLD_EFFECT_READY")
    local waited = waitResult == true
        or (type(waitResult) == "table" and waitResult.status == "RETRY_WAIT")
    if not waited then
        return false, type(waitResult) == "table" and waitResult.reason
            or "WORLD_EFFECT_WAIT_FAILED"
    end
    local applyResult = applyDeferredTransfer(order)
    local applied = applyResult == true
        or (type(applyResult) == "table" and applyResult.status == "APPLIED")
    local applyReason = type(applyResult) == "table" and applyResult.reason
        or nil
    if applied and order.status == Status.COMPLETED then return true end
    local released, releaseReason = releaseAbstractWorker(order)
    if released ~= true then
        return operationFailure(order, nil, record, "ABSTRACT",
            releaseReason)
    end
    return true, applyReason
end

local function tickWorkOrder(order, lease)
    order = WorkRepository and WorkRepository.Get(order and order.id) or order
    local assignment = assignmentForWorkOrder(order)
    local record = order and Registry and Registry.Get
        and Registry.Get(order.workerId) or nil
    local body = record and Registry.GetLiveZombie
        and Registry.GetLiveZombie(record.id) or nil
    local task
    local now = Core.Now()
    local distance
    if not assignment or not record or not body then
        return operationFailure(order, nil, record, "EXECUTE",
            "LIVE_WORKER_REQUIRED")
    end
    task = workTaskFor(order, lease, assignment)
    task.phase = tostring(order.phase or task.phase or "SOURCE_APPROACH")
    if task.phase ~= "GRAB_PENDING" and task.phase ~= "DROP_PENDING" then
        task.worldWaitReason = nil
    end
    if task.phase == "SOURCE_APPROACH" then
        distance = Core.Distance(body:getX(), body:getY(),
            assignment.interactionX, assignment.interactionY)
        if distance <= 1.5 then
            setWorkPhase(order, lease, "GRAB_PENDING", Status.WORKING, {
                x = assignment.interactionX, y = assignment.interactionY,
                z = assignment.interactionZ,
            })
            return true
        end
        return observeCorpseApproach(order, task, record, body,
            "corpse_source:" .. tostring(order and order.id or ""), {
                x = assignment.interactionX, y = assignment.interactionY,
                z = assignment.interactionZ,
            }, now)
    end
    if task.phase == "GRAB_PENDING" then
        local sequenceState, sequenceReason = actionStatus(record, order)
        if sequenceState == "failed" then
            return operationFailure(order, task, record, "GRAB",
                sequenceReason or "WORK_SEQUENCE_FAILED")
        end
        if sequenceState == "completed" then
            if not Internal.squareAt(assignment.sourceX, assignment.sourceY,
                assignment.sourceZ)
            then
                return waitForWorld(order, task, "SOURCE_CHUNK_LOADING")
            end
            if not Service.GetCorpseAt(assignment.sourceX,
                assignment.sourceY, assignment.sourceZ, assignment.haulToken,
                assignment.deathMarkerId)
            then
                return operationFailure(order, task, record, "GRAB",
                    "CORPSE_NOT_FOUND_AFTER_GRAB")
            end
            if Service.CORPSE_CARRY_ENABLED and Internal.beginCorpseCarry then
                local carrying, carryReason = Internal.beginCorpseCarry(
                    order, task, body, assignment)
                if not carrying then
                    return operationFailure(order, task, record, "GRAB",
                        carryReason or "CORPSE_CARRY_FAILED")
                end
                setWorkPhase(order, lease, "CARRYING",
                    Status.TRAVEL_TO_STATION, {
                        x = assignment.dropX, y = assignment.dropY,
                        z = assignment.dropZ,
                        stopDistance = tonumber(
                            Service.CORPSE_CARRY_DROP_DISTANCE) or 1.75,
                    })
            else
                setWorkPhase(order, lease, "DESTINATION_APPROACH",
                    Status.TRAVEL_TO_STATION, {
                        x = assignment.dropX, y = assignment.dropY,
                        z = assignment.dropZ,
                    })
            end
        elseif now - (tonumber(task.phaseStartedAt) or now)
            > Service.INTERACTION_TIMEOUT_MS
        then
            return operationFailure(order, task, record, "GRAB",
                "GRAB_TIMEOUT")
        end
        return true
    end
    if task.phase == "CARRYING" then
        if not isDropPointAllowed(assignment) then
            return operationFailure(order, task, record, "CARRY",
                "DROP_REGION_INVALID")
        end
        local carried
        local carryReason
        if Internal.tickCorpseCarry then
            carried, carryReason = Internal.tickCorpseCarry(order, task,
                record, body, assignment, now)
        else
            carried, carryReason = false, "CORPSE_CARRY_UNAVAILABLE"
        end
        if not carried then
            if carryReason == "CORPSE_FOLLOW_DESTINATION_UNAVAILABLE"
                or carryReason == "CORPSE_FOLLOW_SOURCE_UNAVAILABLE"
                or carryReason == "CORPSE_NOT_FOUND_WHILE_CARRYING"
            then
                task.carryMissingSince = task.carryMissingSince or now
                if now - task.carryMissingSince
                    <= (tonumber(Service.CORPSE_CARRY_RECOVERY_TIMEOUT_MS)
                        or 15000)
                then
                    return waitForWorld(order, task, "CARRY_CORPSE_LOADING")
                end
                return operationFailure(order, task, record, "CARRY",
                    "CORPSE_CARRY_LOST")
            end
            return operationFailure(order, task, record, "CARRY",
                carryReason or "CORPSE_CARRY_FAILED")
        end
        task.carryMissingSince = nil
        distance = Core.Distance(body:getX(), body:getY(),
            assignment.dropX, assignment.dropY)
        local dropDist = tonumber(Service.CORPSE_CARRY_DROP_DISTANCE) or 1.75
        if distance <= dropDist + 0.35 then
            if Internal.stopCorpseDragAnim then
                Internal.stopCorpseDragAnim(body, record)
            end
            setWorkPhase(order, lease, "DROP_PENDING", Status.WORKING, {
                x = assignment.dropX, y = assignment.dropY,
                z = assignment.dropZ,
                stopDistance = dropDist,
            })
        end
        return true
    end
    if task.phase == "DESTINATION_APPROACH" then
        if not isDropPointAllowed(assignment) then
            return operationFailure(order, task, record, "DESTINATION",
                "DROP_REGION_INVALID")
        end
        distance = Core.Distance(body:getX(), body:getY(),
            assignment.dropX, assignment.dropY)
        if distance <= 0.8 then
            setWorkPhase(order, lease, "DROP_PENDING", Status.WORKING, {
                x = assignment.dropX, y = assignment.dropY,
                z = assignment.dropZ,
            })
            return true
        end
        return observeCorpseApproach(order, task, record, body,
            "corpse_drop:" .. tostring(order and order.id or ""), {
                x = assignment.dropX, y = assignment.dropY,
                z = assignment.dropZ,
            }, now)
    end
    if task.phase == "DROP_PENDING" then
        local sequenceState, sequenceReason = actionStatus(record, order)
        if sequenceState == "failed" then
            return operationFailure(order, task, record, "DROP",
                sequenceReason or "WORK_SEQUENCE_FAILED")
        end
        if sequenceState == "completed" then
            return transferCorpse(order, assignment, task)
        elseif now - (tonumber(task.phaseStartedAt) or now)
            > Service.INTERACTION_TIMEOUT_MS
        then
            return operationFailure(order, task, record, "DROP",
                "DROP_TIMEOUT")
        end
        return true
    end
    return operationFailure(order, task, record, "EXECUTE",
        "UNKNOWN_HAUL_PHASE")
end
local CORPSE_HAUL_PHASES = {
    SOURCE_APPROACH = true,
    GRAB_PENDING = true,
    CARRYING = true,
    DESTINATION_APPROACH = true,
    DROP_PENDING = true,
}

local function runCorpseLiveOrAbstract(order, lease, fn)
    if PNC.WorkToilRunner and type(PNC.WorkToilRunner.RunToilStep) == "function" then
        -- Preserve CorpseHaul's domain phase string across WorkToilRunner VM step.
        -- delegateDeliveryToWorkTarget=true ensures WorkToilRunner routes all
        -- CorpseHaul phases (SOURCE_APPROACH, GRAB_PENDING, CARRYING,
        -- DESTINATION_APPROACH, DROP_PENDING) into workTarget instead of
        -- falling through or hijacking GRAB_PENDING into WorkOutputService.
        local savedPhase = CORPSE_HAUL_PHASES[tostring(order.phase or "")]
            and tostring(order.phase) or nil
        local ok, reason = PNC.WorkToilRunner.RunToilStep(order, lease, {
            ensureTools = function() return true end,
            approachTarget = function() return "arrived" end,
            workTarget = function(ord, _, _, lse)
                if savedPhase then
                    ord.phase = savedPhase
                elseif not CORPSE_HAUL_PHASES[tostring(ord.phase or "")] then
                    ord.phase = "SOURCE_APPROACH"
                end
                local res, resReason = fn(ord, lse)
                if res == false then return false, resReason end
                if ord.status == Status.COMPLETED then return "completed", resReason end
                return true, resReason
            end,
        }, {
            skipFatigueGate = true,
            delegateDeliveryToWorkTarget = true,
        })
        return ok ~= false, reason
    end
    return fn(order, lease)
end

Internal.releaseAbstractWorker = releaseAbstractWorker
Internal.tickAbstractWorkOrder = function(order, lease)
    order = WorkRepository and WorkRepository.Get(order and order.id) or order
    if not order then return false, "WORK_ORDER_UNAVAILABLE" end
    if order.status == Status.WORLD_EFFECT_PENDING then
        return tickAbstractWorkOrder(order, lease)
    end
    return runCorpseLiveOrAbstract(order, lease, tickAbstractWorkOrder)
end
Internal.tickWorkOrder = function(order, lease)
    order = WorkRepository and WorkRepository.Get(order and order.id) or order
    if not order then return false, "WORK_ORDER_UNAVAILABLE" end
    return runCorpseLiveOrAbstract(order, lease, tickWorkOrder)
end

return Service

