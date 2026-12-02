if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorkService = PNC.WorkService or {}
PNC.WorkService.Internal = PNC.WorkService.Internal or {}

local Service = PNC.WorkService
local Internal = Service.Internal
local Repository = PNC.WorkRepository
local Definitions = PNC.WorkDefinitions
local Status = Definitions.STATUS
local EventsBus = PsychopatzCore and PsychopatzCore.Events
local EventTypes = PNC.EventTypes or {}
local emit = Internal.emit
local now = Internal.now
local terminal = Internal.terminal
local copy = Internal.copy
local markAssignmentDirty = Internal.markAssignmentDirty

local function isProductionScene(scene)
    if type(scene) ~= "table" then return false end
    local id = tostring(scene.id or "")
    if string.sub(id, 1, 11) == "production." then return true end
    local scenes = PNC.AnimationScenes
    local def = scenes and type(scenes.Get) == "function"
        and scenes.Get(id) or nil
    return def ~= nil and tostring(def.category or "") == "production"
end

local function stopProductionAnimation(record, reason)
    if type(record) ~= "table" then return false end
    local runtime = record.runtime
    local zombie = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local stopped = false
    if runtime and isProductionScene(runtime.animationScene)
        and not runtime.animationSceneDebug
    then
        if PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
            stopped = PNC.AnimationScenes.Stop(record, zombie,
                reason or "work_released") == true
        else
            runtime.animationScene = nil
            stopped = true
        end
    end
    if zombie and zombie.setVariable then
        zombie:setVariable("PNCWorkOperation", "")
    end
    return stopped
end

local function releaseClaim(order, reason, cancelInputs, cleanupOperation)
    if not order then return end
    local worldEffectPending = order.status == Status.WORLD_EFFECT_PENDING
        and type(order.worldEffect) == "table"
        and tostring(order.worldEffect.state or "PENDING") ~= "APPLIED"
    local carryHandoff = order.operation == "CORPSE_HAUL"
        and tostring(order.phase or "") == "CARRYING"
        and order.completionStarted ~= true
        and order.status ~= Status.CANCELLING
        and order.status ~= Status.CANCELLED
        and order.status ~= Status.COMPLETED
        and order.status ~= Status.FAILED
    if cleanupOperation == true and not worldEffectPending
        and not order.completionCommitted
        and (order.operation == "PROVISION_PICKUP"
            or order.operation == "CORPSE_HAUL"
            or order.operation == "LUMBER")
    then
        local cancellation = Service.CancellationHandlers
            and Service.CancellationHandlers[order.operation]
        if cancellation then
            local cleaned, cleanupReason = cancellation(order)
            if cleaned == false then
                return false, cleanupReason or "WORK_RELEASE_CLEANUP_FAILED"
            end
        end
    end
    local input = order.payload and order.payload.input
    if PNC.WorkInputService and input
        and (cancelInputs == true or input.staged == true)
    then
        -- Collected inputs physically live on the current NPC and must return
        -- to the stockpile before a replacement can collect them. An input
        -- that is only reserved can remain attached to the durable order.
        PNC.WorkInputService.Cancel(order)
    end
    if order.stationId and Service.ClaimsByStation[order.stationId] == order.id then
        Service.ClaimsByStation[order.stationId] = nil
    end
    if order.workerId and Service.ClaimsByWorker[order.workerId] == order.id then
        Service.ClaimsByWorker[order.workerId] = nil
    end
    local claims = PNC.Tasking and PNC.Tasking.Claims or nil
    if claims and type(claims.ReleaseByOwner) == "function" and order.id ~= nil then
        claims.ReleaseByOwner("order:" .. tostring(order.id),
            reason or "work_released")
    end
    if order.facilityReservationId and PNC.FacilityReservations then
        PNC.FacilityReservations.Release(order.facilityReservationId,
            reason or "work_released")
    end
    local record = order.workerId and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(order.workerId) or nil
    if record and record.runtime then
        if record.runtime.workOrderId == order.id then
            record.runtime.workOrderId = nil
            record.runtime.lastProductionWorkAt = nil
            stopProductionAnimation(record, reason or "work_released")
            if Internal.clearWorkLocation then
                Internal.clearWorkLocation(record, order.id)
            end
            if PNC.OrderSystem and PNC.OrderSystem.SetOrder then
                PNC.OrderSystem.SetOrder(record, order.previousOrder)
            end
        elseif record.runtime.workOrderId == nil then
            stopProductionAnimation(record, reason or "work_released")
        end
    end
    if order.autoAssignedWorker == true then
        order.requiredWorkerId = nil
        order.autoAssignedWorker = nil
    end
    order.workerId, order.stationId, order.facilityId = nil, nil, nil
    order.facilityReservationId, order.previousOrder = nil, nil
    order.stationTarget, order.collectionTarget = nil, nil
    order.targetKind = nil
    if not carryHandoff then
        order.phase, order.livePhase = nil, nil
    else
        -- A worker release during visible carry drops the corpse in place but
        -- keeps the durable phase/coordinate projection so another worker
        -- can resume from that world square instead of searching the source.
        order.phase, order.livePhase = "CARRYING", "CARRYING"
    end
    order.executionMode, order.lastAbstractAt = nil, nil
    return true
end

local function assignedOrderForRecord(record)
    local runtime = record and record.runtime or nil
    local orderId = runtime and runtime.workOrderId or nil
    local order = orderId and Repository.Get(orderId) or nil
    if order and not terminal(order)
        and tostring(order.workerId or "") == tostring(record.id or "")
    then
        return order
    end
    return nil
end

local function restoreOrderIsSafe(record, previous)
    if type(previous) ~= "table" then return false end
    if tostring(previous.kind or "") ~= "production_work" then return true end
    local orderId = previous.workOrderId
    local order = orderId and Repository.Get(orderId) or nil
    return order ~= nil and not terminal(order)
        and tostring(order.workerId or "") == tostring(record.id or "")
end


Internal.releaseClaim = releaseClaim
Internal.assignedOrderForRecord = assignedOrderForRecord
Internal.restoreOrderIsSafe = restoreOrderIsSafe

return Service
