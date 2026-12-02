-- Zone-based farming designation and zone configuration commands.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.FarmingService = PNC.FarmingService or {}
local Service = PNC.FarmingService
local Internal = Service.Internal
local Farming = PNC.Farming
local Catalog = PNC.FarmingCatalog

Service.Data = Service.Data or { zones = {}, zoneOrder = {} }
-- Build 42.22 gos_farming.bin 10 MiB SliceBuffer safety ceilings.
Service.MAX_TILES_PER_ZONE = tonumber(Service.MAX_TILES_PER_ZONE) or 144
Service.MAX_TILES_PER_BASE = tonumber(Service.MAX_TILES_PER_BASE) or 512

local function countZoneTiles(info)
    if type(info) ~= "table" then return 0 end
    local w = math.max(0, (tonumber(info.maxX) or 0) - (tonumber(info.minX) or 0) + 1)
    local h = math.max(0, (tonumber(info.maxY) or 0) - (tonumber(info.minY) or 0) + 1)
    return w * h
end

local function baseTileTotal(baseId)
    local total = 0
    local targetBase = tostring(baseId or "")
    for _, zone in pairs(Service.Data and Service.Data.zones or {}) do
        if type(zone) == "table" and zone.enabled ~= false
            and tostring(zone.baseId or "") == targetBase
        then
            local b = zone.bounds
            if b then total = total + countZoneTiles(b) end
        end
    end
    return total
end

local function makeId(prefix)
    if PNC.Core and type(PNC.Core.GenerateID) == "function" then
        return PNC.Core.GenerateID(prefix)
    end
    local n = #(Service.Data.zoneOrder or {}) + 1
    return tostring(prefix or "farm_zone") .. ":" .. tostring(n)
end

---Creates a designated farming zone compatible with ZoneService and WorkService.
function Service.CreateZone(args)
    args = type(args) == "table" and args or {}
    if not Farming or type(Farming.ZoneInfo) ~= "function" then
        return nil, "FARMING_CORE_UNAVAILABLE"
    end
    local ok, reason, info = Farming.ZoneInfo(args)
    if not ok or not info then return nil, reason or "FARM_ZONE_INVALID" end
    local tileCount = countZoneTiles(info)
    local maxPerZone = tonumber(Service.MAX_TILES_PER_ZONE) or 144
    if tileCount > maxPerZone then
        return nil, "FARM_ZONE_TILE_CAP_EXCEEDED"
    end
    local baseKey = tostring(args.baseId or "")
    local maxPerBase = tonumber(Service.MAX_TILES_PER_BASE) or 512
    if baseKey ~= "" and (baseTileTotal(baseKey) + tileCount) > maxPerBase then
        return nil, "FARM_BASE_TILE_CAP_EXCEEDED"
    end
    local id = tostring(args.id or makeId("farm_zone"))
    if Service.Data.zones[id] then return nil, "FARM_ZONE_EXISTS" end
    local zone = {
        schemaVersion = Farming.SCHEMA_VERSION,
        id = id,
        ownerType = tostring(args.ownerType or "colony"),
        ownerId = tostring(args.ownerId or args.colonyId or ""),
        colonyId = tostring(args.colonyId or args.ownerId or ""),
        factionId = tostring(args.factionId or ""),
        baseId = baseKey,
        geometry = info.region or args.geometry or args.region,
        bounds = {
            minX = info.minX, maxX = info.maxX,
            minY = info.minY, maxY = info.maxY,
            minZ = info.z, maxZ = info.z,
        },
        tileCount = tileCount,
        desiredCrop = Farming.NormalizeCrop(args.desiredCrop or args.crop),
        policy = Farming.NormalizePolicy(args.policy),
        enabled = args.enabled ~= false,
        revision = 1,
        workers = {},
        worldEffects = {},
        createdAt = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    }
    if PNC.WorkZoneService and type(PNC.WorkZoneService.CreateZone) == "function" then
        PNC.WorkZoneService.CreateZone({
            id = zone.id, operation = "FARMING", zoneType = "FARMING",
            ownerType = zone.ownerType, ownerId = zone.ownerId,
            colonyId = zone.colonyId, factionId = zone.factionId,
            baseId = zone.baseId, geometry = zone.geometry,
            bounds = zone.bounds, enabled = zone.enabled,
        })
    elseif PNC.ZoneService and type(PNC.ZoneService.Register) == "function" then
        PNC.ZoneService.Register({
            id = zone.id, type = "FARMING",
            ownerType = zone.ownerType, ownerId = zone.ownerId,
            geometry = zone.geometry, bounds = zone.bounds, enabled = zone.enabled,
        })
    end
    Service.Data.zones[id] = zone
    Service.Data.zoneOrder[#Service.Data.zoneOrder + 1] = id
    for _, npcId in ipairs(type(args.npcIds) == "table" and args.npcIds or {}) do
        Service.AssignWorker(id, npcId)
    end
    if PNC.FarmingWorkAdapter and PNC.FarmingWorkAdapter.EnsureZoneOrder then
        PNC.FarmingWorkAdapter.EnsureZoneOrder(zone)
    end
    return zone
end

---Looks up a designated farming zone by id.
function Service.GetZone(zoneId)
    return zoneId and Service.Data.zones[tostring(zoneId)] or nil
end

---Lists farming zones, optionally filtered by ownerId/colonyId.
function Service.ListZones(ownerId)
    local out = {}
    for _, id in ipairs(Service.Data.zoneOrder or {}) do
        local z = Service.Data.zones[id]
        if z and (not ownerId or z.ownerId == ownerId or z.colonyId == ownerId) then
            out[#out + 1] = z
        end
    end
    return out
end

---Updates a farming zone's desiredCrop and reconciles WorkService orders.
function Service.SetZoneDesiredCrop(zoneId, desiredCrop)
    local zone = Service.GetZone(zoneId)
    if not zone then return false, "FARM_ZONE_NOT_FOUND" end
    local crop = Farming.NormalizeCrop(desiredCrop)
    if not crop or not Catalog or not Catalog.Get or not Catalog.Get(crop) then
        return false, "UNKNOWN_CROP"
    end
    zone.desiredCrop = crop
    zone.revision = (tonumber(zone.revision) or 1) + 1
    if PNC.WorkBlackboard and type(PNC.WorkBlackboard.MarkDirty) == "function" then
        local bk = (zone.baseId ~= "" and zone.baseId)
            or (zone.colonyId ~= "" and zone.colonyId) or "default"
        PNC.WorkBlackboard.MarkDirty(bk, "FARMING", "farming_crop_changed")
    end
    if PNC.FarmingWorkAdapter and PNC.FarmingWorkAdapter.EnsureZoneOrder then
        PNC.FarmingWorkAdapter.EnsureZoneOrder(zone)
    end
    return true, zone
end

---Updates a farming zone's policy and reconciles WorkService orders.
function Service.SetZonePolicy(zoneId, policy)
    local zone = Service.GetZone(zoneId)
    if not zone then return false, "FARM_ZONE_NOT_FOUND" end
    zone.policy = Farming.NormalizePolicy(policy)
    zone.revision = (tonumber(zone.revision) or 1) + 1
    if PNC.WorkBlackboard and type(PNC.WorkBlackboard.MarkDirty) == "function" then
        local bk = (zone.baseId ~= "" and zone.baseId)
            or (zone.colonyId ~= "" and zone.colonyId) or "default"
        PNC.WorkBlackboard.MarkDirty(bk, "FARMING", "farming_policy_changed")
    end
    if PNC.FarmingWorkAdapter and PNC.FarmingWorkAdapter.EnsureZoneOrder then
        PNC.FarmingWorkAdapter.EnsureZoneOrder(zone)
    end
    return true, zone
end

---Assigns a colonist manually to a farming zone (queues FORCED_ORDER when WorkAdapter is loaded).
function Service.AssignWorker(zoneId, npcId)
    local zone = Service.GetZone(zoneId)
    npcId = tostring(npcId or "")
    if not zone then return false, "FARM_ZONE_NOT_FOUND" end
    if npcId == "" then return false, "NPC_REQUIRED" end
    zone.workers = zone.workers or {}
    zone.workers[npcId] = true
    if PNC.WorkZoneService and type(PNC.WorkZoneService.AssignWorker) == "function" then
        PNC.WorkZoneService.AssignWorker(zoneId, npcId)
    end
    if PNC.FarmingWorkAdapter and PNC.FarmingWorkAdapter.EnsureManualOrder then
        return PNC.FarmingWorkAdapter.EnsureManualOrder(zone, npcId)
    end
    return true, zone
end

return Service
