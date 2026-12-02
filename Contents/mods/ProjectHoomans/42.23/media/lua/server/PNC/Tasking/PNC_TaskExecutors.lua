if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Live = {}
local Abstract = {}
local TaskEvents = PNC.Tasking.Events

local function isReservationlessActivity(runtime)
    local resourceKind = tostring(runtime and runtime.resourceKind or "")
    return resourceKind == "personal_food"
        or resourceKind == "personal_drink"
        or resourceKind == "world_water"
        or resourceKind == "water_refill"
        or resourceKind == "floor_sleep"
end

function Live.Tick(lease)
    local record = PNC.Registry.Get(lease.npcId)
    local runtime = record and record.runtime and record.runtime.facilityActivity
    local reservation = lease.reservationId
        and PNC.FacilityReservations.ByID[lease.reservationId] or nil
    if not runtime or (not reservation
        and not isReservationlessActivity(runtime))
    then
        TaskEvents.Emit("TASK_EXECUTOR_INVALID", {
            npcId = lease.npcId, source = "Tasking.LiveExecutor",
            entityId = lease.leaseId,
        })
        return false
    end
    -- Travel can take longer than the initial reservation window. Keep the
    -- bed/workstation owned by this task until the scene is actually running;
    -- OnSceneTick continues the same renewal once the NPC is settled.
    local now = PNC.Core.Now()
    if reservation and now >= (tonumber(lease.nextReservationRenewAt) or 0) then
        local renewed = PNC.FacilityReservations.Start(
            lease.reservationId, 30000)
        if not renewed then
            TaskEvents.Emit("TASK_EXECUTOR_INVALID", {
                npcId = lease.npcId, source = "Tasking.LiveExecutor",
                entityId = lease.leaseId,
                cause = "LIVE_RESERVATION_RENEW_FAILED",
            })
            return false
        end
        lease.nextReservationRenewAt = now + 10000
    end
    local phase = runtime.phase == "TRAVELLING" and "TRAVEL"
        or runtime.phase ~= "QUEUED" and runtime.phase ~= "STARTING"
            and "WORKING" or "WAITING"
    PNC.TaskLeaseService.SetPhase(lease.leaseId, phase)
    return true
end

function Abstract.Tick(lease)
    local record = PNC.Registry.Get(lease.npcId)
    local runtime = record and record.runtime
        and record.runtime.facilityActivity or nil
    local reservation = lease.reservationId
        and PNC.FacilityReservations.ByID[lease.reservationId] or nil
    if not record or (not reservation
        and not isReservationlessActivity(runtime))
    then
        TaskEvents.Emit("TASK_EXECUTOR_INVALID", {
            npcId = lease.npcId, source = "Tasking.AbstractExecutor",
            entityId = lease.leaseId,
        })
        return false
    end
    local now = PNC.NeedsUtils.WorldAgeHours()
    local previous = tonumber(lease.lastEffectWorldHour) or now
    local elapsed = math.max(0, math.min(0.25, now - previous))
    lease.lastEffectWorldHour = now
    if reservation then PNC.FacilityReservations.Start(
        lease.reservationId, 30000) end
    PNC.TaskLeaseService.SetPhase(lease.leaseId, "WORKING")
    local definition = PNC.FacilityJobDefinitions.Get(lease.capability)
    local ok, complete, reason = PNC.NeedFacilityEffects.Tick(
        record, lease, definition, elapsed, PNC.Core.Now())
    if not ok then
        PNC.Tasking.Commands.CancelForNPC(lease.npcId,
            reason or "ABSTRACT_NEED_EFFECT_FAILED")
        return false
    end
    if reason and PNC.FacilityJobs and PNC.FacilityJobs.RecordProgress then
        PNC.FacilityJobs.RecordProgress(record, PNC.Core.Now(), reason)
    end
    if complete then
        PNC.Tasking.Commands.Complete(lease.leaseId,
            reason or "NEED_COMPLETE")
    end
    return true
end

PNC.Tasking.Commands.RegisterExecutor("LIVE", Live)
PNC.Tasking.Commands.RegisterExecutor("ABSTRACT", Abstract)

return { Live = Live, Abstract = Abstract }
