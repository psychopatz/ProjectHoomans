PNC = PNC or {}

local KIND = "production_work"
local JOB = "ProductionWork"
local WorkSequence = PNC.WorkSequence
local WorkDefinitions = PNC.WorkDefinitions
local FALLBACK_SCENE_BY_OPERATION = {
    RESEARCH = "production.research",
    CRAFT = "production.craft",
    DISASSEMBLE = "production.disassemble",
    CONSTRUCT = "production.construct",
    RECONSTRUCT = "production.construct",
    DECONSTRUCT = "production.construct",
    BUILD_OBJECT = "production.construct",
}

local function sceneForOperation(operation)
    local defs = PNC.WorkDefinitions or WorkDefinitions
    if defs and type(defs.SceneForOperation) == "function" then
        return defs.SceneForOperation(operation)
    end
    return FALLBACK_SCENE_BY_OPERATION[tostring(operation or "")]
end

local function normalize(_, spec)
    return { kind = KIND, workOrderId = tostring(spec.workOrderId or ""),
        operation = tostring(spec.operation or ""),
        phase = tostring(spec.phase or "WORK_AT_STATION"),
        haulToken = tostring(spec.haulToken or ""),
        sourceX = tonumber(spec.sourceX) or 0,
        sourceY = tonumber(spec.sourceY) or 0,
        sourceZ = tonumber(spec.sourceZ) or 0,
        interactionX = tonumber(spec.interactionX) or 0,
        interactionY = tonumber(spec.interactionY) or 0,
        interactionZ = tonumber(spec.interactionZ) or 0,
        interactionFacing = spec.interactionFacing,
        interactionTarget = spec.interactionTarget == true,
        dropX = tonumber(spec.dropX) or 0,
        dropY = tonumber(spec.dropY) or 0,
        dropZ = tonumber(spec.dropZ) or 0,
        stopDistance = tonumber(spec.stopDistance) or 0.7,
        facilityId = tostring(spec.facilityId or ""),
        stationId = tostring(spec.stationId or ""),
        stockpileNodeId = tostring(spec.stockpileNodeId or ""),
        x = tonumber(spec.x) or 0, y = tonumber(spec.y) or 0,
        z = tonumber(spec.z) or 0 }
end

local function stopStaleWorkScene(record, zombie, reason)
    if PNC.WorkAnimation and type(PNC.WorkAnimation.StopForWorker) == "function" then
        PNC.WorkAnimation.StopForWorker(record, zombie,
            reason or "production_order_inactive")
        return
    end
    local runtime = record and record.runtime or nil
    local scene = runtime and runtime.animationScene or nil
    if type(scene) == "table" and not (runtime and runtime.animationSceneDebug) then
        if PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
            PNC.AnimationScenes.Stop(record, zombie,
                reason or "production_order_inactive")
        else
            runtime.animationScene = nil
        end
    end
    if zombie and zombie.setVariable then
        zombie:setVariable("PNCWorkOperation", "")
    end
end

local function isOrderActiveForWorker(workOrderId, workerId)
    local queries = PNC.WorkService and PNC.WorkService.Queries
    if not queries or type(queries.Get) ~= "function" then return true end
    local durable = queries.Get(workOrderId)
    if type(durable) ~= "table" then return false end
    local st = tostring(durable.status or "")
    if st == "COMPLETED" or st == "CANCELLED" or st == "FAILED"
        or st == "WORLD_EFFECT_PENDING"
    then
        return false
    end
    if durable.workerId ~= nil
        and tostring(durable.workerId) ~= tostring(workerId or "")
    then
        return false
    end
    return true
end

local function tick(record, zombie)
    local order = record.orderSpec or {}
    if order.kind ~= KIND or not PNC.WorkService then return false end
    if not isOrderActiveForWorker(order.workOrderId, record.id) then
        stopStaleWorkScene(record, zombie, "production_order_inactive")
        return false
    end
    if order.operation == "LUMBER"
        and PNC.BehaviorLumber
        and PNC.BehaviorLumber.TickWork
    then
        return PNC.BehaviorLumber.TickWork(record, zombie, order) == true
    end
    record.activeJob = PNC.WorkDefinitions.JOB_BY_OPERATION[order.operation]
        or JOB
    record.activeBehavior = "Work:" .. tostring(order.operation)
    if WorkSequence and WorkSequence.Tick
        and WorkSequence.Tick(record, zombie, order)
    then
        return true
    end
    local distance = PNC.Core.Distance(record.x, record.y, order.x, order.y)
    local stopDistance = math.max(0.1, tonumber(order.stopDistance) or 0.7)
    if distance > stopDistance
        or math.abs((tonumber(record.z) or 0) - order.z) >= 0.5
    then
        PNC.BehaviorCommon.ClearCombatTarget(record, "production_travel", zombie)
        PNC.BehaviorCommon.MoveRecord(record, zombie, order.x, order.y, order.z,
            "walk", stopDistance, "production_work")
        return true
    end
    PNC.BehaviorCommon.ClearCombatTarget(record, "production_work", zombie)
    PNC.BehaviorCommon.HaltMovement(record, zombie, "production_work")
    if order.phase == "COLLECT_INPUTS" then
        record.activeBehavior = "Work:CollectInputs"
        local ok = PNC.WorkService.Commands.CollectInputs(
            order.workOrderId, record.id)
        if not ok then record.activeBehavior = "Work:CollectionBlocked" end
        return true
    end
    if zombie and zombie.faceLocationF then
        if order.interactionTarget == true then
            zombie:faceLocationF(order.interactionX, order.interactionY)
        else
            zombie:faceLocationF(order.x, order.y - 1)
        end
    end
    record.runtime = record.runtime or {}
    local sceneId = sceneForOperation(order.operation)
    local scene = record.runtime.animationScene
    if sceneId and PNC.AnimationScenes and PNC.AnimationScenes.Request
        and (not scene or scene.id ~= sceneId)
    then
        PNC.AnimationScenes.Request(record, zombie, sceneId, {
            reason = "production_" .. string.lower(order.operation),
            repeatMode = "loop",
            ownerLeaseId = record.runtime.taskLeaseId,
        })
    end
    local at = PNC.Core.Now()
    local previous = tonumber(record.runtime.lastProductionWorkAt) or at
    record.runtime.lastProductionWorkAt = at
    if zombie and zombie.setVariable then
        zombie:setVariable("PNCWorkOperation", tostring(order.operation))
    end
    -- Manual-progress operations own their progress inside the operation
    -- adapter. Corpse hauling must reach its physical drop/commit phase before
    -- WorkService is allowed to complete it; generic elapsed progress would
    -- otherwise finish a requiredWork=1 order during SOURCE_APPROACH.
    if WorkDefinitions and WorkDefinitions.MANUAL_PROGRESS
        and WorkDefinitions.MANUAL_PROGRESS[order.operation]
    then
        return true
    end
    PNC.WorkService.Commands.AddElapsed(order.workOrderId, record.id,
        math.max(0, (at - previous) / 1000))
    return true
end

PNC.OrderSystem.RegisterNormalizer(KIND, normalize)
PNC.JobSystem.RegisterOrder(KIND, JOB)
PNC.BehaviorRegistry.Register(JOB, tick)

return true
