-- Real-engine-first abstract farming progression:
-- Mutates vanilla SFarmingSystem (SPlantGlobalObject) directly for unloaded
-- SEED / WATER / CURE / HARVEST / DEAD-PLOT CLEANUP (vanilla ticks growth
-- natively in gos_farming.bin). Emits a durable FARM_PLOW WorldEffect ONLY for
-- unloaded grass/dirt tiles (with bundled seed/water catch-up on chunk load).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.FarmingService = PNC.FarmingService or {}
local Service = PNC.FarmingService
local Internal = Service.Internal
local Farming = PNC.Farming
local Catalog = PNC.FarmingCatalog
local Adapter = PNC.PZFarmingAdapter
local WorldEffects = PNC.WorldEffectService
local facilityFor = Internal.FacilityFor
local plotFor = Internal.PlotFor

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function currentWorldAgeHours()
    if WorldEffects and type(WorldEffects.NowWorldAgeHours) == "function" then
        return WorldEffects.NowWorldAgeHours()
    end
    if PNC.WorldClock and type(PNC.WorldClock.GetWorldAgeHours) == "function" then
        local h, avail = PNC.WorldClock.GetWorldAgeHours(nowMs(), true)
        if avail then return h end
    end
    return nil
end

local function farmingSystem()
    return SFarmingSystem and SFarmingSystem.instance or nil
end

local function squareAt(x, y, z)
    local cell = type(_G and _G.getCell) == "function" and _G.getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    return cell:getGridSquare(math.floor(tonumber(x) or 0),
        math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0))
end

local function farmingSkillLevel(record)
    if PNC.Skills and type(PNC.Skills.GetLevel) == "function" then
        return math.max(0, math.floor(tonumber(
            PNC.Skills.GetLevel(record, "Farming")) or 0))
    end
    return 0
end

local function facilityRef(target)
    return (target.facilityId and facilityFor and facilityFor(target.facilityId))
        or { id = target.id, baseId = target.baseId, colonyId = target.colonyId,
             factionId = target.factionId }
end

local function resolveAbstractTarget(record, lease, explicitTarget)
    if type(explicitTarget) == "table" then return explicitTarget end
    local payload = lease and lease.payload or nil
    if payload and payload.zoneId and Service.GetZone then
        return Service.GetZone(payload.zoneId)
    end
    local runtime = record and record.runtime and record.runtime.facilityActivity or nil
    local fid = (payload and payload.facilityId) or (lease and lease.facilityId)
        or (runtime and runtime.facilityId)
    local pid = (payload and payload.plotId) or (lease and lease.componentId)
        or (runtime and runtime.componentId)
    local facility = fid and facilityFor and facilityFor(fid) or nil
    return facility and plotFor and plotFor(facility, pid) or nil
end

local function consumeAbstractSeed(record, target, entry, runtime)
    local supply = PNC.SupplyInventory
    if Adapter and Adapter.FindSeed and supply and supply.RemoveCoreItemIds then
        local itemId = Adapter.FindSeed(record, nil, entry)
        if itemId and supply.RemoveCoreItemIds(record, { itemId }, "farming_seed") then
            return true
        end
    end
    if not Internal.RetrieveMaterial then return false, "SEED_MATERIAL_MISSING" end
    local ok, reason = Internal.RetrieveMaterial(
        record, facilityRef(target), entry.seedTypes, runtime or {})
    if ok and Adapter and Adapter.FindSeed and supply and supply.RemoveCoreItemIds then
        local itemId = Adapter.FindSeed(record, nil, entry)
        if itemId then supply.RemoveCoreItemIds(record, { itemId }, "farming_seed") end
    end
    return ok, reason
end

local function consumeAbstractWater(record, target, runtime)
    if Adapter and Adapter.FindWater and Adapter.FindWater(record, nil) then
        return true
    end
    local ref = facilityRef(target)
    local storage = Internal.StorageFor and Internal.StorageFor(ref) or nil
    if storage and Internal.StorageWaterTypes and Internal.RetrieveMaterial then
        local types = Internal.StorageWaterTypes(storage)
        if #types > 0 then
            return Internal.RetrieveMaterial(record, ref, types, runtime or {})
        end
    end
    return false, "WATER_MATERIAL_MISSING"
end

local function computeVanillaHarvestYield(plant, entry, target, record)
    local vegType = tostring(entry.vegetableName or entry.typeOfSeed or "Cabbages")
    if not string.find(vegType, "%.") then vegType = "Base." .. vegType end
    local props = farming_vegetableconf and farming_vegetableconf.props
        and farming_vegetableconf.props[tostring(entry.typeOfSeed or "")] or nil
    local minVeg = tonumber(props and props.minVeg or entry.minVeg) or 2
    local maxVeg = tonumber(props and props.maxVeg or entry.maxVeg) or 4
    local minVegAuth = tonumber(props and props.minVegAutorized
        or entry.minVegAutorized) or minVeg
    local maxVegAuth = tonumber(props and props.maxVegAutorized
        or entry.maxVegAutorized) or maxVeg
    local skill = farmingSkillLevel(record)
    local globalGetVeg = type(getVegetablesNumber) == "function"
        and getVegetablesNumber
        or (_G and type(_G.getVegetablesNumber) == "function"
            and _G.getVegetablesNumber or nil)
    local vegQty
    if type(globalGetVeg) == "function" then
        vegQty = tonumber(globalGetVeg(
            minVeg, maxVeg, minVegAuth, maxVegAuth, plant, skill))
    elseif farming_vegetableconf
        and type(farming_vegetableconf.getVegetablesNumber) == "function"
    then
        vegQty = tonumber(farming_vegetableconf.getVegetablesNumber(
            minVeg, maxVeg, maxVegAuth, plant))
    elseif plant and type(plant.getVegetablesNumber) == "function" then
        vegQty = tonumber(plant:getVegetablesNumber())
    end
    vegQty = math.max(1, math.floor(vegQty
        or tonumber(props and props.minVeg)
        or tonumber(entry.minVeg)
        or tonumber(target and target.abstractHarvestYield)
        or 2))
    local items = { { fullType = vegType, quantity = vegQty } }

    -- Vanilla seed yield when crop has seeds (seedPerVeg)
    local seedPerVeg = tonumber(props and props.seedPerVeg or entry.seedPerVeg) or 0
    local hasSeed = plant and (plant.hasSeed == true or plant.nbOfGrow == 6)
    local seedType = props and props.seedName
        or (type(entry.seedTypes) == "table" and entry.seedTypes[1])
    if seedPerVeg > 0 and hasSeed and seedType then
        local fullSeed = tostring(seedType)
        if not string.find(fullSeed, "%.") then fullSeed = "Base." .. fullSeed end
        items[#items + 1] = {
            fullType = fullSeed,
            quantity = math.max(1, math.floor(vegQty * seedPerVeg)),
        }
    end
    return items
end

local function depositAbstractHarvest(record, target, plant, entry)
    local items = computeVanillaHarvestYield(plant, entry, target, record)
    if PNC.WorkOutputService and PNC.WorkOutputService.FlushAbstractDelivery then
        local effect = PNC.WorkOutputService.EnsureOutputEffect(target, "FARMING", {})
        effect.state = "PENDING"
        return PNC.WorkOutputService.FlushAbstractDelivery(target, record, effect, items, {
            deliveryTarget = "AUTO", fallbackToInventory = true,
            activityTag = "farming", reason = "farming_harvest",
        })
    end
    return true, "ABSTRACT_HARVESTED"
end

local function setRuntimeOp(runtime, op)
    if runtime then runtime.phase, runtime.lastFarmingOperation = "WORKING", op end
end

local function enqueueFarmPlowEffect(target, tile, entry, record, policy)
    target.worldEffects = target.worldEffects or {}
    local effId = PNC.Core and PNC.Core.GenerateID
        and PNC.Core.GenerateID("farm_plow")
        or ("farm_plow:" .. tostring(tile.x) .. ":" .. tostring(tile.y)
            .. ":" .. tostring(tile.z or 0))
    local seedConsumed = false
    local waterUses = 0
    if policy.autoPlant and entry then
        local seeded = consumeAbstractSeed(record, target, entry, nil)
        if seeded then
            seedConsumed = true
            if policy.autoWater and consumeAbstractWater(record, target, nil) then
                waterUses = 1
            end
        end
    end
    local effect = {
        id = tostring(effId),
        kind = "FARM_PLOW",
        state = "PENDING",
        x = tile.x,
        y = tile.y,
        z = tile.z or 0,
        zoneId = target.id,
        baseId = target.baseId,
        workerID = record and record.id or nil,
        desiredCrop = entry and entry.typeOfSeed or target.desiredCrop,
        seedTypes = entry and entry.seedTypes or nil,
        seedConsumed = seedConsumed,
        waterUses = waterUses,
        skill = farmingSkillLevel(record),
        createdWorldHours = currentWorldAgeHours(),
        createdAt = nowMs(),
        updatedAt = nowMs(),
        nextRetryAt = 0,
    }
    target.worldEffects[#target.worldEffects + 1] = effect
    if WorldEffects and type(WorldEffects.MarkPending) == "function" then
        WorldEffects.MarkPending("FARMING", target, effect, "FARM_CHUNK_LOADING")
    end
    return effect
end

---Applies a deferred FARM_PLOW WorldEffect when the tile's chunk loads.
---Strict 3-state return contract: APPLIED | RETRY_WAIT | TERMINAL_DROP.
function Service.ApplyDeferredFarmPlow(target, effect)
    if type(effect) ~= "table" then
        return {
            status = "TERMINAL_DROP",
            state = "FAILED",
            reason = "FARM_PLOW_INVALID",
        }
    end
    local x = math.floor(tonumber(effect.x) or 0)
    local y = math.floor(tonumber(effect.y) or 0)
    local z = math.floor(tonumber(effect.z) or 0)
    local square = squareAt(x, y, z)
    if not square then
        return {
            status = "RETRY_WAIT",
            reason = "FARM_CHUNK_LOADING",
        }
    end
    local system = farmingSystem()
    if not system or type(system.plow) ~= "function" then
        return {
            status = "RETRY_WAIT",
            reason = "FARMING_SYSTEM_UNAVAILABLE",
        }
    end
    local existing = type(system.getLuaObjectAt) == "function"
        and system:getLuaObjectAt(x, y, z) or nil
    local alreadyPlowed = existing ~= nil
    if not existing then
        local canPlow = true
        if Adapter and type(Adapter.CanPlowSquare) == "function" then
            canPlow = Adapter.CanPlowSquare(square) == true
        elseif square.isSolid and square:isSolid() == true then
            canPlow = false
        end
        if not canPlow then
            -- Live-world-wins conflict: player built over tile. Refund bundled seed!
            if effect.seedConsumed == true and type(effect.seedTypes) == "table"
                and effect.seedTypes[1]
                and PNC.ColonyStorageService
                and type(PNC.ColonyStorageService.DepositProductionItems) == "function"
            then
                local storage = Internal.StorageFor
                    and target and Internal.StorageFor(facilityRef(target)) or nil
                local storageId = storage and storage.id or effect.baseId
                if storageId then
                    PNC.ColonyStorageService.DepositProductionItems(
                        storageId,
                        { { fullType = tostring(effect.seedTypes[1]), quantity = 1 } },
                        nil, tostring(effect.id), "farm_plow_conflict_refund")
                end
            end
            return {
                status = "TERMINAL_DROP",
                state = "CONFLICT",
                reason = "FARM_TILE_BLOCKED",
            }
        end
        system:plow(square)
        existing = type(system.getLuaObjectAt) == "function"
            and system:getLuaObjectAt(x, y, z) or nil
    end

    -- Apply bundled seed + water + elapsed WorldAgeHours catch-up if plot is an empty furrow.
    if existing and tostring(existing.state or "") == "plow"
        and effect.seedConsumed == true
        and tostring(effect.desiredCrop or "") ~= ""
        and type(existing.seed) == "function"
    then
        existing:seed(tostring(effect.desiredCrop), tonumber(effect.skill) or 0)
        if (tonumber(effect.waterUses) or 0) > 0
            and type(existing.water) == "function"
        then
            existing:water(nil, tonumber(effect.waterUses))
        end
        local nowHours = currentWorldAgeHours()
        local createdHours = tonumber(effect.createdWorldHours)
        if nowHours and createdHours and nowHours > createdHours then
            local elapsedHours = nowHours - createdHours
            if type(existing.nextGrowing) == "number" then
                existing.nextGrowing = math.max(0, existing.nextGrowing - elapsedHours)
            end
            if type(existing.saveData) == "function" then
                existing:saveData()
            end
        end
    end

    return {
        status = "APPLIED",
        reason = alreadyPlowed and "FARM_PLOW_ALREADY_PLOWED"
            or "FARM_PLOW_APPLIED",
    }
end

---Advances farming directly on vanilla SFarmingSystem SPlantGlobalObjects
---(no shadow tile array / no fake growth clock).
function Service.TickAbstract(record, lease, explicitTarget)
    local runtime = record and record.runtime and record.runtime.facilityActivity or nil
    local target = resolveAbstractTarget(record, lease, explicitTarget)
    if not target then
        if runtime then runtime.phase, runtime.lastFarmingReason = "WAITING_FOR_WORLD", "FARM_TARGET_MISSING" end
        return false, false, "FARM_TARGET_MISSING"
    end
    local entry = target.desiredCrop and Catalog and Catalog.Get
        and Catalog.Get(target.desiredCrop) or nil
    if not entry then return false, false, "NO_CROP_ASSIGNED" end

    local system = farmingSystem()
    local policy = Farming.NormalizePolicy(target.policy)
    local coords = Internal.TargetTileCoords and Internal.TargetTileCoords(target) or {}
    local isDead = Internal.IsPlantDead
    local isDiseased = Internal.IsPlantDiseased
    local canHarvest = Internal.PlantCanHarvest
    local hasPendingPlow = Internal.HasPendingPlowEffect

    -- Pass 0: Dead/abandoned plot cleanup first (gos_farming.bin 10 MiB safety)
    -- so dead SPlantGlobalObjects are reclaimed before plowing new tiles.
    if system and isDead then
        for i = 1, #coords do
            local tile = coords[i]
            local plant = type(system.getLuaObjectAt) == "function"
                and system:getLuaObjectAt(tile.x, tile.y, tile.z) or nil
            if plant and isDead(plant) then
                if type(system.removePlant) == "function" then
                    system:removePlant(plant)
                end
                setRuntimeOp(runtime, "CLEANED_DEAD_PLOT")
                return true, not Service.HasActionableWork(target), "CLEANED_DEAD_PLOT"
            end
        end
    end

    for i = 1, #coords do
        local tile = coords[i]
        local plant = system and type(system.getLuaObjectAt) == "function"
            and system:getLuaObjectAt(tile.x, tile.y, tile.z) or nil

        -- 1. Unloaded HARVEST directly on SPlantGlobalObject
        if plant and policy.autoHarvest
            and tostring(plant.state or "") == "seeded"
            and canHarvest and canHarvest(plant)
        then
            local ok, rsn = depositAbstractHarvest(record, target, plant, entry)
            if not ok then return false, false, rsn or "HARVEST_STORAGE_FAILED" end
            if entry.growBack then
                plant.nbOfGrow = math.max(1, (tonumber(plant.nbOfGrow) or 2) - 2)
                plant.hasVegetable = false
                plant.hasSeed = false
                if type(plant.canHarvest) ~= "function" then
                    plant.canHarvest = false
                end
                if type(plant.saveData) == "function" then plant:saveData() end
            elseif system and type(system.removePlant) == "function" then
                system:removePlant(plant)
            else
                plant.state = "plow"
                plant.typeOfSeed = nil
                plant.nbOfGrow = 0
                plant.hasVegetable = false
                plant.hasSeed = false
                if type(plant.saveData) == "function" then plant:saveData() end
            end
            setRuntimeOp(runtime, "HARVESTED")
            return true, not Service.HasActionableWork(target), "HARVESTED"
        end

        -- 3. Unloaded CURE directly on diseased SPlantGlobalObject
        if plant and tostring(plant.state or "") == "seeded"
            and isDiseased and isDiseased(plant)
        then
            if (tonumber(plant.mildewLvl) or 0) > 0 then
                if type(plant.cureMildew) == "function" then
                    plant:cureMildew(nil, 1, farmingSkillLevel(record))
                else
                    plant.mildewLvl = 0
                end
            end
            if (tonumber(plant.aphidLvl) or 0) > 0 then
                if type(plant.cureAphids) == "function" then
                    plant:cureAphids(nil, 1, farmingSkillLevel(record))
                else
                    plant.aphidLvl = 0
                end
            end
            if (tonumber(plant.fliesLvl) or 0) > 0 then
                if type(plant.cureFlies) == "function" then
                    plant:cureFlies(nil, 1, farmingSkillLevel(record))
                else
                    plant.fliesLvl = 0
                end
            end
            if type(plant.saveData) == "function" then plant:saveData() end
            setRuntimeOp(runtime, "CURED")
            return true, not Service.HasActionableWork(target), "CURED"
        end

        -- 4. Unloaded SEED directly on plowed SPlantGlobalObject
        if plant and policy.autoPlant
            and tostring(plant.state or "") == "plow"
        then
            local ok, rsn = consumeAbstractSeed(record, target, entry, runtime)
            if not ok then return false, false, rsn or "SEED_MATERIAL_MISSING" end
            if type(plant.seed) == "function" then
                plant:seed(tostring(entry.typeOfSeed), farmingSkillLevel(record))
            else
                plant.state = "seeded"
                plant.typeOfSeed = tostring(entry.typeOfSeed)
                plant.nbOfGrow = 0
            end
            if type(plant.saveData) == "function" then plant:saveData() end
            setRuntimeOp(runtime, "PLANTED")
            return true, not Service.HasActionableWork(target), "PLANTED"
        end

        -- 5. Unloaded WATER directly on seeded SPlantGlobalObject
        if plant and policy.autoWater
            and tostring(plant.state or "") == "seeded"
            and (tonumber(plant.waterLvl) or 0) < 100
        then
            local ok, rsn = consumeAbstractWater(record, target, runtime)
            if not ok then return false, false, rsn or "WATER_MATERIAL_MISSING" end
            if type(plant.water) == "function" then
                plant:water(nil, 1)
            else
                plant.waterLvl = 100
            end
            if type(plant.saveData) == "function" then plant:saveData() end
            setRuntimeOp(runtime, "WATERED")
            return true, not Service.HasActionableWork(target), "WATERED"
        end

        -- 6. PLOW: direct if square loaded, or emit durable FARM_PLOW WorldEffect if unloaded
        if not plant and policy.autoPlow
            and not (hasPendingPlow and hasPendingPlow(target, tile.x, tile.y, tile.z))
        then
            local sq = squareAt(tile.x, tile.y, tile.z)
            if sq and system and type(system.plow) == "function" then
                system:plow(sq)
                setRuntimeOp(runtime, "PLOWED")
                return true, not Service.HasActionableWork(target), "PLOWED"
            end
            enqueueFarmPlowEffect(target, tile, entry, record, policy)
            setRuntimeOp(runtime, "PLOW_QUEUED")
            return true, not Service.HasActionableWork(target), "FARM_PLOW_QUEUED"
        end
    end

    if runtime then runtime.phase, runtime.lastFarmingReason = "WAITING_FOR_CROP_STATE", "NO_ACTION" end
    return true, true, "FARMING_NO_ACTIONABLE_WORK"
end

-- Register FARMING WorldEffect provider + FARM_PLOW 3-state handler
if WorldEffects and type(WorldEffects.RegisterProvider) == "function"
    and type(WorldEffects.Register) == "function"
then
    WorldEffects.RegisterProvider("FARMING", {
        List = function()
            local output = {}
            for _, zone in pairs(Service.Data and Service.Data.zones or {}) do
                if type(zone) == "table" and type(zone.worldEffects) == "table"
                    and #zone.worldEffects > 0
                then
                    output[#output + 1] = zone
                end
            end
            return output
        end,
        GetOwnerID = function(zone) return zone and zone.id end,
        GetEffects = function(zone)
            return type(zone and zone.worldEffects) == "table"
                and zone.worldEffects or {}
        end,
        IsPending = function(_, effect)
            if tostring(effect and effect.kind or "") ~= "FARM_PLOW" then
                return false
            end
            local state = tostring(effect and effect.state or "PENDING")
            return state ~= "APPLIED" and state ~= "CANCELLED"
                and state ~= "CONFLICT" and state ~= "FAILED"
                and state ~= "TERMINAL_DROP"
        end,
        PruneEffect = function(zone, effect)
            if type(zone) ~= "table" or type(zone.worldEffects) ~= "table" then
                return false
            end
            for i = #zone.worldEffects, 1, -1 do
                if zone.worldEffects[i] == effect then
                    table.remove(zone.worldEffects, i)
                    return true
                end
            end
            return false
        end,
    })
    WorldEffects.Register("FARM_PLOW", {
        Apply = function(zone, effect)
            return Service.ApplyDeferredFarmPlow(zone, effect)
        end,
        GetPoints = function(_, effect)
            return { {
                role = "target",
                x = effect.x, y = effect.y, z = effect.z or 0,
            } }
        end,
    })
end

return Service
