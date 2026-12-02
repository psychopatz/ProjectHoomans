-- Farming plot inspection and facility snapshots.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.FarmingService = PNC.FarmingService or {}
local Service = PNC.FarmingService
local Internal = Service.Internal
local Farming = PNC.Farming
local Catalog = PNC.FarmingCatalog
local Adapter = PNC.PZFarmingAdapter
local copy = Internal.Copy
local facilityFor = Internal.FacilityFor
local plotsFor = Internal.PlotsFor

function Service.InspectPlot(plot)
    if not plot then return nil, "GROWING_PLOT_NOT_FOUND" end
    return Adapter.InspectPlot(plot)
end

function Service.BuildFacilitySnapshot(facility)
    facility = facilityFor(facility)
    if not facility or facility.definitionId ~= Farming.FACILITY_ID then return nil end
    local plots = plotsFor(facility)
    local output = {
        schemaVersion = Farming.SCHEMA_VERSION,
        logicalType = Farming.FACILITY_TYPE,
        plotSlots = (PNC.FacilityDefinitions.GetLevel(
            facility.definitionId, facility.level).componentLimits[Farming.PLOT_ROLE]
            or {}).maxCount or 0,
        plots = {},
    }
    for _, plot in ipairs(plots) do
        local info = Farming.RectangleInfo(plot.region)
        local inspection = Adapter.InspectPlot(plot)
        local row = {
            id = plot.id, schemaVersion = Farming.SCHEMA_VERSION,
            logicalType = Farming.PLOT_TYPE,
            desiredCrop = plot.desiredCrop,
            policy = copy(Farming.NormalizePolicy(plot.policy)),
            width = info and info.width or plot.width,
            height = info and info.height or plot.height,
            tileCount = plot.tileCount,
            status = inspection and inspection.status or "WAITING_FOR_WORLD",
            diagnostics = inspection and copy(inspection) or nil,
        }
        output.plots[#output.plots + 1] = row
    end
    return output
end

function Service.HasConfiguredWork(facility)
    for _, plot in ipairs(plotsFor(facility)) do
        if plot.desiredCrop and Catalog.Get(plot.desiredCrop) then return true end
    end
    return false
end

local function getFarmingSystem()
    if SFarmingSystem and SFarmingSystem.instance then
        return SFarmingSystem.instance
    end
    return nil
end

local function targetTileCoords(target)
    local coords = {}
    if type(target) ~= "table" then return coords end
    local ok, _, info = false, nil, nil
    if Farming and type(Farming.ZoneInfo) == "function" then
        ok, _, info = Farming.ZoneInfo(target)
    elseif Farming and type(Farming.RectangleInfo) == "function" and target.region then
        ok, _, info = Farming.RectangleInfo(target.region)
    elseif type(target.bounds) == "table" then
        ok, info = true, {
            minX = tonumber(target.bounds.minX) or 0,
            maxX = tonumber(target.bounds.maxX) or 0,
            minY = tonumber(target.bounds.minY) or 0,
            maxY = tonumber(target.bounds.maxY) or 0,
            z = tonumber(target.bounds.minZ or target.bounds.z) or 0,
        }
    end
    if ok and info then
        local cap = tonumber(Service.MAX_TILES_PER_ZONE) or 144
        for y = info.minY, info.maxY do
            for x = info.minX, info.maxX do
                if #coords >= cap then return coords end
                coords[#coords + 1] = { x = x, y = y, z = info.z or 0 }
            end
        end
    end
    return coords
end

local function isPlantDead(plant)
    if not plant then return false end
    local st = tostring(plant.state or "")
    if st == "destroy" or st == "destroyed" or st == "rotten" or st == "dead" then
        return true
    end
    if plant.health ~= nil and tonumber(plant.health) ~= nil
        and tonumber(plant.health) <= 0
    then
        return true
    end
    return false
end

local function isPlantDiseased(plant)
    if not plant then return false end
    return (tonumber(plant.mildewLvl) or 0) > 0
        or (tonumber(plant.aphidLvl) or 0) > 0
        or (tonumber(plant.fliesLvl) or 0) > 0
end

local function plantCanHarvest(plant)
    if not plant then return false end
    if type(plant.canHarvest) == "function" then
        return plant:canHarvest() == true
    end
    return plant.canHarvest == true
end

local function hasPendingPlowEffect(target, x, y, z)
    for _, effect in ipairs(type(target and target.worldEffects) == "table"
        and target.worldEffects or {}) do
        if type(effect) == "table"
            and effect.kind == "FARM_PLOW"
            and tostring(effect.state or "PENDING") == "PENDING"
            and tonumber(effect.x) == x
            and tonumber(effect.y) == y
            and (tonumber(effect.z) or 0) == (tonumber(z) or 0)
        then
            return true
        end
    end
    return false
end

---Inspects real SFarmingSystem SPlantGlobalObjects across zone coordinates
---(works identically for loaded and unloaded chunks; zero shadow tile array).
local function inspectRealFarmingSystem(target)
    local system = getFarmingSystem()
    local policy = Farming and Farming.NormalizePolicy
        and Farming.NormalizePolicy(target and target.policy)
        or { autoPlow = true, autoPlant = true, autoWater = true, autoHarvest = true }
    local coords = targetTileCoords(target)
    local result = {
        available = system ~= nil,
        abstract = true,
        status = "WAITING_FOR_CROP_STATE",
        tileCount = #coords,
        furrows = 0, empty = 0, needsSeed = 0, needsPlow = 0,
        planted = 0, harvestable = 0, needsWater = 0, needsCure = 0,
        deadPlots = 0, blocked = 0, tiles = {},
        hasActionable = false,
    }
    for i = 1, #coords do
        local c = coords[i]
        local plant = system and type(system.getLuaObjectAt) == "function"
            and system:getLuaObjectAt(c.x, c.y, c.z) or nil
        if plant then
            local dead = isPlantDead(plant)
            local st = tostring(plant.state or "plow")
            local canHarv = not dead and plantCanHarvest(plant)
            local diseased = not dead and isPlantDiseased(plant)
            local water = tonumber(plant.waterLvl) or 0
            local tile = {
                x = c.x, y = c.y, z = c.z,
                state = dead and "dead" or st,
                typeOfSeed = plant.typeOfSeed,
                waterLvl = water,
                nbOfGrow = tonumber(plant.nbOfGrow) or 0,
                canHarvest = canHarv,
                diseased = diseased,
                dead = dead,
                plant = plant,
            }
            if dead then
                result.deadPlots = result.deadPlots + 1
                result.hasActionable = true
            elseif st == "plow" then
                result.furrows = result.furrows + 1
                result.empty = result.empty + 1
                result.needsSeed = result.needsSeed + 1
                if policy.autoPlant then result.hasActionable = true end
            elseif st == "seeded" then
                result.planted = result.planted + 1
                if canHarv then
                    result.harvestable = result.harvestable + 1
                    if policy.autoHarvest then result.hasActionable = true end
                end
                if diseased then
                    result.needsCure = result.needsCure + 1
                    result.hasActionable = true
                end
                if water < 100 then
                    result.needsWater = result.needsWater + 1
                    if policy.autoWater then result.hasActionable = true end
                end
            end
            result.tiles[#result.tiles + 1] = tile
        else
            local pendingPlow = hasPendingPlowEffect(target, c.x, c.y, c.z)
            local tile = {
                x = c.x, y = c.y, z = c.z,
                state = pendingPlow and "plow_pending" or "unplowed",
                waterLvl = 0,
                nbOfGrow = 0,
                canHarvest = false,
                pendingPlow = pendingPlow,
            }
            if not pendingPlow then
                result.needsPlow = result.needsPlow + 1
                if policy.autoPlow then result.hasActionable = true end
            end
            result.tiles[#result.tiles + 1] = tile
        end
    end
    return result
end

Internal.TargetTileCoords = targetTileCoords
Internal.IsPlantDead = isPlantDead
Internal.IsPlantDiseased = isPlantDiseased
Internal.PlantCanHarvest = plantCanHarvest
Internal.HasPendingPlowEffect = hasPendingPlowEffect
Internal.InspectRealFarmingSystem = inspectRealFarmingSystem

---Inspects a farming zone via live adapter when loaded or direct SFarmingSystem otherwise.
function Service.InspectZone(zone)
    zone = type(zone) == "table" and zone or (Service.GetZone and Service.GetZone(zone))
    if not zone then return nil, "FARM_ZONE_NOT_FOUND" end
    if Adapter and Adapter.InspectZone then
        local live = Adapter.InspectZone(zone, { policy = zone.policy })
        if live and live.available == true then return live end
    end
    local entry = zone.desiredCrop and Catalog and Catalog.Get and Catalog.Get(zone.desiredCrop)
    local result = inspectRealFarmingSystem(zone)
    result.hasActionable = entry ~= nil and result.hasActionable == true
    return result
end

local function farmingBaseKey(target)
    if type(target) ~= "table" then return "default" end
    if target.baseId and tostring(target.baseId) ~= "" then
        return tostring(target.baseId)
    end
    if target.colonyId and tostring(target.colonyId) ~= "" then
        return tostring(target.colonyId)
    end
    if target.ownerId and tostring(target.ownerId) ~= "" then
        return tostring(target.ownerId)
    end
    return "default"
end

local function markFarmingBoardDirty(target, reason)
    local board = PNC.WorkBlackboard
    if not board or type(board.MarkDirty) ~= "function" then return end
    local baseKey = farmingBaseKey(target)
    if type(board.IsDirty) == "function" and board.IsDirty(baseKey, "FARMING") then
        return
    end
    board.MarkDirty(baseKey, "FARMING", reason or "farming_actionable_work")
end

---Returns true when a zone or plot has configured crop and actionable tiles.
function Service.HasActionableWork(target)
    if not target or target.enabled == false then return false, nil end
    if not target.desiredCrop or not Catalog or not Catalog.Get
        or not Catalog.Get(target.desiredCrop)
    then
        return false, nil
    end
    local inspection = Adapter and Adapter.InspectPlot
        and Adapter.InspectPlot(target, { policy = target.policy }) or nil
    if inspection and inspection.available == true then
        local actionable = inspection.hasActionable == true
        if actionable then
            markFarmingBoardDirty(target, "farming_live_actionable")
        end
        return actionable, inspection
    end
    local realInspection = inspectRealFarmingSystem(target)
    local actionable = realInspection.hasActionable == true
    if actionable then
        markFarmingBoardDirty(target, "farming_abstract_actionable")
    end
    return actionable, realInspection
end

return Service
