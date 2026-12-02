if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.BuildingService = PNC.BuildingService or {}
PNC.BuildingServiceInternal = PNC.BuildingServiceInternal or {}

local Service = PNC.BuildingService
local H = PNC.BuildingServiceInternal
local Catalog = PNC.BuildRecipeCatalog
local Repository = PNC.WorkRepository
local Definitions = PNC.WorkDefinitions

function H.AwardBuildXP(order, descriptor)
    local payload = order.payload or {}
    local awards = descriptor and descriptor.xpAwards or {}
    local awarded = payload.xpAwarded or {}
    local record

    if payload.xpGranted == true then return true end
    if #awards == 0 then
        payload.xpAwarded = awarded
        payload.xpGranted = true
        Repository.MarkDirty()
        return true
    end

    record = order.workerId and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(order.workerId) or nil
    if not record or not PNC.Skills
        or type(PNC.Skills.AddXP) ~= "function"
    then
        return false, "BUILD_XP_WORKER_UNAVAILABLE"
    end
    if PNC.Skills.CanLearn and not PNC.Skills.CanLearn(record) then
        payload.xpAwarded = awarded
        payload.xpGranted = true
        Repository.MarkDirty()
        return true
    end

    for index, award in ipairs(awards) do
        local key = tostring(index)
        if awarded[key] ~= true then
            local ok = PNC.Skills.AddXP(record, award.skillId,
                tonumber(award.amount) or 0)
            if ok ~= true then
                return false, "BUILD_XP_NOT_APPLIED"
            end
            -- Persist each entry separately so a retry after a partial
            -- failure cannot award an earlier recipe entry twice.
            awarded[key] = true
            payload.xpAwarded = awarded
            Repository.MarkDirty()
        end
    end

    payload.xpGranted = true
    Repository.MarkDirty()
    return true
end

function H.RefundCommittedMaterials(order, reason)
    local payload = order and order.payload or {}
    local input = payload.input or {}
    local products = {}
    for _, requirement in ipairs(payload.materialRequirements or {}) do
        if requirement.consumed ~= false then
            local fullType = requirement.fullType
                or (requirement.itemTypes and requirement.itemTypes[1])
            local quantity = math.floor(tonumber(requirement.amount) or 0)
            if fullType and quantity > 0 then
                products[#products + 1] = {
                    fullType = fullType,
                    quantity = quantity,
                }
            end
        end
    end
    if #products == 0 then return true end
    local storageId = payload.storageId or input.storageId
    if PNC.ColonyStorageService
        and type(PNC.ColonyStorageService.DepositProductionItems) == "function"
    then
        return PNC.ColonyStorageService.DepositProductionItems(
            storageId, products, nil, order.id,
            reason or "building_conflict_refund")
    end
    return true
end

local function finalizeBuiltFacility(order, blueprint)
    local payload = order and order.payload or {}
    if payload.facilityId and PNC.FacilityService
        and PNC.FacilityService.FinalizeNativeWorkstationBuild
    then
        return PNC.FacilityService.FinalizeNativeWorkstationBuild(
            payload.facilityId, order.id, blueprint)
    end
    return true
end

function H.EnqueueBuildSpawnEffect(order, blueprint)
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local worldEffects = PNC.WorldEffectService
    local createdHours = worldEffects
        and type(worldEffects.NowWorldAgeHours) == "function"
        and worldEffects.NowWorldAgeHours() or nil
    local effId = PNC.Core and PNC.Core.GenerateID
        and PNC.Core.GenerateID("build_spawn")
        or ("build_spawn:" .. tostring(order.id))
    order.worldEffect = {
        id = tostring(effId),
        kind = "BUILD_OBJECT_SPAWN",
        state = "PENDING",
        x = blueprint.x,
        y = blueprint.y,
        z = blueprint.z or 0,
        objectInfoName = blueprint.objectInfoName,
        sprite = blueprint.sprite,
        north = blueprint.north == true,
        createdWorldHours = createdHours,
        createdAt = now,
        updatedAt = now,
        nextRetryAt = 0,
    }
    order.status = "WORLD_EFFECT_PENDING"
    order.phase = "WORLD_EFFECT_PENDING"
    order.blockedReason = "BUILD_CHUNK_LOADING"
    order.updatedAt = now
    order.revision = (tonumber(order.revision) or 0) + 1
    Repository.MarkDirty()
    if worldEffects and type(worldEffects.MarkPending) == "function" then
        worldEffects.MarkPending("WORK_ORDER", order, order.worldEffect,
            "BUILD_CHUNK_LOADING")
    end
    return order.worldEffect
end

---Strict 3-state WorldEffect handler for deferred BUILD_OBJECT_SPAWN.
function H.ApplyDeferredBuildSpawn(order, effect)
    if not order or type(effect) ~= "table" then
        return {
            status = "TERMINAL_DROP",
            state = "FAILED",
            reason = "BUILD_SPAWN_INVALID",
        }
    end
    local blueprint = H.BlueprintFor(order)
    if not blueprint then
        return {
            status = "TERMINAL_DROP",
            state = "FAILED",
            reason = "BUILD_BLUEPRINT_MISSING",
        }
    end
    local placed, reason = H.Place(order)
    if not placed then
        if reason == "BUILD_CHUNK_LOADING" then
            return {
                status = "RETRY_WAIT",
                reason = "BUILD_CHUNK_LOADING",
            }
        end
        if reason == "BUILD_TILE_CONFLICT"
            or reason == "BUILD_TARGET_OUTSIDE_BASE"
        then
            H.RefundCommittedMaterials(order, "building_tile_conflict_refund")
            if PNC.WorkService and PNC.WorkService.Commands
                and PNC.WorkService.Commands.Cancel
            then
                PNC.WorkService.Commands.Cancel(order.id, reason)
            else
                order.status = "CANCELLED"
                order.cancellationReason = reason
                Repository.MarkDirty()
            end
            return {
                status = "TERMINAL_DROP",
                state = "CONFLICT",
                reason = reason,
            }
        end
        return {
            status = "RETRY_WAIT",
            reason = reason or "BUILD_SPAWN_RETRY",
        }
    end
    local finalized, finalizeReason = finalizeBuiltFacility(order, blueprint)
    if not finalized then
        return {
            status = "RETRY_WAIT",
            reason = finalizeReason or "BUILD_FINALIZE_RETRY",
        }
    end
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    if tostring(effect.state or "") ~= "APPLIED" then
        effect.state = "APPLIED"
        effect.appliedAt = now
        effect.updatedAt = now
    end
    if PNC.WorkService and PNC.WorkService.Commands
        and PNC.WorkService.Commands.CompleteDeferred
    then
        local completed, completionErr = PNC.WorkService.Commands.CompleteDeferred(
            order.id, "build_object_spawned")
        if completed ~= true then
            effect.state = "PENDING"
            effect.waitReason = "BUILD_COMPLETION_RETRY"
            effect.updatedAt = now
            Repository.MarkDirty()
            return {
                status = "RETRY_WAIT",
                reason = tostring(completionErr or "BUILD_COMPLETION_RETRY"),
            }
        end
    else
        order.status = "COMPLETED"
        Repository.MarkDirty()
    end
    return {
        status = "APPLIED",
        reason = "BUILD_OBJECT_SPAWNED",
    }
end

function H.Complete(order)
    local blueprint = H.BlueprintFor(order)
    local descriptor = Catalog and Catalog.Get
        and Catalog.Get(blueprint and blueprint.objectInfoName) or nil
    -- Commit materials and award XP immediately at work completion so abstract
    -- workers can release immediately even when the target chunk is unloaded.
    local committed, commitReason = PNC.WorkInputService.Commit(order,
        "building_material_consumption")
    if not committed then return false, commitReason end
    local xpOk, xpReason = H.AwardBuildXP(order, descriptor)
    if not xpOk then return false, xpReason end

    local placed, reason = H.Place(order)
    if not placed then
        if reason == "BUILD_CHUNK_LOADING" and blueprint then
            H.EnqueueBuildSpawnEffect(order, blueprint)
            return true, "WORLD_EFFECT_PENDING"
        end
        if reason == "BUILD_TILE_CONFLICT" then
            H.RefundCommittedMaterials(order, "building_tile_conflict_refund")
        end
        return false, reason
    end
    local finalized, finalizeReason = finalizeBuiltFacility(order, blueprint)
    if not finalized then return false, finalizeReason end
    return true
end

function H.Refund(order)
    local payload = order.payload or {}
    local input = payload.input or {}
    if input.consume == true and input.committed ~= true then
        return true
    end
    local required = math.max(1, tonumber(order.requiredWork) or 1)
    local remaining = math.max(0, (required - math.min(required,
        tonumber(order.progress) or 0)) / required)
    local products = {}
    for _, requirement in ipairs(payload.materialRequirements or {}) do
        if requirement.consumed ~= false then
            local fullType = requirement.fullType
                or requirement.itemTypes and requirement.itemTypes[1]
            local quantity = math.floor((tonumber(requirement.amount) or 0)
                * remaining + 0.000001)
            if fullType and quantity > 0 then
                products[#products + 1] = { fullType = fullType,
                    quantity = quantity }
            end
        end
    end
    if #products == 0 then return true end
    local storageId = payload.storageId or input.storageId
    local ok, reason = PNC.ColonyStorageService.DepositProductionItems(
        storageId, products, nil, order.id, "building_cancellation_refund")
    return ok, reason
end

function H.Cancel(order)
    local ok, reason = H.Refund(order)
    if not ok then return false, reason end
    local payload = order.payload or {}
    if payload.facilityId and PNC.FacilityService
        and PNC.FacilityService.RemoveNativeWorkstation
    then
        local removed, removeReason =
            PNC.FacilityService.RemoveNativeWorkstation(
                payload.facilityId, order.id)
        if not removed then return false, removeReason end
    end
    return PNC.WorkInputService.Cancel(order)
end

PNC.WorkService.CancellationHandlers = PNC.WorkService.CancellationHandlers or {}
PNC.WorkService.CancellationHandlers.BUILD_OBJECT = H.Cancel
PNC.WorkService.RegisterTargetProvider("BUILD_OBJECT", H.ResolveTarget)
PNC.WorkService.RegisterPreparation("BUILD_OBJECT", H.Prepare)
PNC.WorkService.RegisterCompletion("BUILD_OBJECT", H.Complete)

if PNC.WorldEffectService and type(PNC.WorldEffectService.Register) == "function" then
    PNC.WorldEffectService.Register("BUILD_OBJECT_SPAWN", {
        Apply = function(order, effect)
            return H.ApplyDeferredBuildSpawn(order, effect)
        end,
        GetPoints = function(order, effect)
            local bp = H.BlueprintFor(order)
            return { {
                role = "target",
                x = effect.x or (bp and bp.x),
                y = effect.y or (bp and bp.y),
                z = effect.z or (bp and bp.z) or 0,
            } }
        end,
    })
end

return Service
