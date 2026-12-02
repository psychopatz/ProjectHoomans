-- Work task lease lifecycle and recovery provider.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
local Provider = PNC.WorkTaskProvider or {}
local Internal = Provider.Internal or {}
local Work = PNC.WorkService
local Status = PNC.WorkDefinitions.STATUS
local Recovery = PNC.Tasking and PNC.Tasking.Internal
local FatigueGate = PNC.WorkFatigueGate
    or require "PNC/Core/Needs/PNC_WorkFatigueGate"
local needsFatigueGate = Internal.NeedsFatigueGate
local sendHomeForRest = Internal.SendHomeForRest
local phaseFor = Internal.PhaseFor

function Provider.CanContinue(lease)
    local order = Work and Work.Queries.Get(lease.sourceRef)
    if order and needsFatigueGate(order.operation) then
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(lease.npcId) or nil
        local fatigueOK, fatigueReason = FatigueGate.Check(record)
        if not fatigueOK then return false, fatigueReason end
    end
    return order ~= nil and tostring(order.workerId or "") == lease.npcId
        and order.status ~= Status.CANCELLED
        and order.status ~= Status.COMPLETED
        and order.status ~= Status.FAILED
        and order.status ~= Status.BLOCKED
end

local function releasePullTicketIfNeeded(lease, order, reason)
    if type(lease) ~= "table" then return end
    local isTicket = lease.pullTicket == true
        or (type(order) == "table" and order.transientPullTicket == true)
    if not isTicket then return end
    if PNC.WorkGivers and type(PNC.WorkGivers.ReleaseTicket) == "function" then
        PNC.WorkGivers.ReleaseTicket(lease, reason or "pull_ticket_released")
    end
end

function Provider.Cancel(lease, reason)
    local order = Work and Work.Queries.Get(lease.sourceRef)
    if not order or tostring(order.workerId or "") ~= lease.npcId then
        releasePullTicketIfNeeded(lease, order, reason or "task_lease_released")
        lease.reservationId = nil
        return true
    end
    local recovery = reason == "task_progress_timeout"
        or reason == "task_executor_failed"
    local recoveryState
    if recovery and Work.Commands.RecordRecovery then
        local recorded, recordedState = Work.Commands.RecordRecovery(
            order.id, reason, PNC.Tasking
                and PNC.Tasking.MAX_STALL_RECOVERY_ATTEMPTS)
        if recorded ~= true then
            lease.reservationId = nil
            return false, recordedState or "WORK_RECOVERY_RECORD_FAILED"
        end
        recoveryState = recordedState
    end
    if PNC.WorkToilRunner and type(PNC.WorkToilRunner.AbortOrder) == "function" then
        PNC.WorkToilRunner.AbortOrder(order, lease,
            reason or "task_lease_released")
    end
    local ok, result = Work.Commands.ReleaseWorker(lease.npcId,
        reason or "task_lease_released")
    local record = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(lease.npcId) or nil
    if ok then sendHomeForRest(record, order, reason) end
    lease.reservationId = nil
    if lease.pullTicket == true or order.transientPullTicket == true then
        releasePullTicketIfNeeded(lease, order, reason or "task_lease_released")
        return ok, result
    end
    if recovery and recoveryState == "QUARANTINE" then
        if ok == true and Work.Commands.Quarantine then
            local quarantined, quarantineResult = Work.Commands.Quarantine(
                order.id, "TASK_RECOVERY_EXHAUSTED")
            if quarantined == true then return true, quarantineResult end
            result = quarantineResult
        end
        if Work.Commands.Cancel then
            local cancelled, cancelledResult = Work.Commands.Cancel(order.id,
                "TASK_RECOVERY_EXHAUSTED")
            if cancelled == true then return true, cancelledResult end
            result = cancelledResult or result
        end
    end
    return ok, result
end

function Provider.Complete(lease)
    if type(lease) == "table" and lease.npcId then
        local order = Work and Work.Queries and Work.Queries.Get
            and Work.Queries.Get(lease.sourceRef) or nil
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(lease.npcId) or nil
        local runtime = record and record.runtime or nil
        if record and runtime
            and (runtime.workOrderId == nil
                or tostring(runtime.workOrderId) == tostring(lease.sourceRef or ""))
        then
            if PNC.WorkAnimation
                and type(PNC.WorkAnimation.StopForWorker) == "function"
            then
                PNC.WorkAnimation.StopForWorker(record, nil,
                    "work_lease_complete")
            elseif runtime.animationScene and not runtime.animationSceneDebug
                and PNC.AnimationScenes
                and type(PNC.AnimationScenes.Stop) == "function"
            then
                local zombie = PNC.Registry.GetLiveZombie
                    and PNC.Registry.GetLiveZombie(lease.npcId) or nil
                PNC.AnimationScenes.Stop(record, zombie, "work_lease_complete")
                if zombie and zombie.setVariable then
                    zombie:setVariable("PNCWorkOperation", "")
                end
            end
        end
        releasePullTicketIfNeeded(lease, order, "work_lease_complete")
    end
    return true
end

function Provider.GetRecoveryState(lease)
    local order = Work and Work.Queries.Get(lease.sourceRef)
    if not order then return { terminal = true } end
    if order.status == Status.CANCELLED
        or order.status == Status.COMPLETED or order.status == Status.FAILED
    then
        return { terminal = true }
    end
    local snapshot = {
        lastProgressAt = order.lastProgressAt,
        phase = phaseFor(order),
    }
    if snapshot.phase == "TRAVEL"
        and Recovery and Recovery.ApplyMovementRecovery
    then
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(lease.npcId) or nil
        snapshot = Recovery.ApplyMovementRecovery(snapshot, lease, record)
        if order.operation == "LUMBER" then
            -- PathService owns live movement recovery. A Lumber travel lane
            -- may be repathed, switched from native to scripted movement, or
            -- briefly have no lane while the same target is reissued. Do not
            -- release the durable Lumber claim and restore the NPC's home
            -- order during that bounded handoff.
            snapshot.watchable = false
        end
    end
    return snapshot
end
