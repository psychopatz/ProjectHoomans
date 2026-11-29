-- Modular room-zone service for Base Zones (living_room, dining_room, and
-- any future variant registered in PNC.RoomZoneDefinitions).
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.RoomZoneService = PNC.RoomZoneService or {}

local Service = PNC.RoomZoneService
local Repository = PNC.SettlementRepository
local Validation = PNC.BaseValidationService
local RoomZones = PNC.RoomZoneDefinitions
    or require "PNC/Core/Settlement/PNC_RoomZoneDefinitions"
local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local EventsBus = PsychopatzCore and PsychopatzCore.Events

local function emit(eventType, payload)
    if EventsBus and EventsBus.emit then EventsBus.emit(eventType, payload) end
end

local function touch(base)
    base.revision = (tonumber(base.revision) or 0) + 1
    if Repository and Repository.MarkDirty then Repository.MarkDirty() end
end

local function invalidateCaches(base, roomType)
    if PNC.FacilityResources and PNC.FacilityResources.InvalidateRegion then
        PNC.FacilityResources.InvalidateRegion("base_zone:" .. tostring(base.id))
        if roomType then
            PNC.FacilityResources.InvalidateRegion(
                "room:" .. tostring(base.id) .. ":" .. tostring(roomType))
        end
    end
    if PNC.InteriorSlotAnalyzer and PNC.InteriorSlotAnalyzer.Invalidate then
        PNC.InteriorSlotAnalyzer.Invalidate("base_zone:" .. tostring(base.id))
        if roomType then
            PNC.InteriorSlotAnalyzer.Invalidate(
                "room:" .. tostring(base.id) .. ":" .. tostring(roomType))
        end
    end
end

local function resolveBase(player, args)
    if args and args.baseId and tostring(args.baseId) ~= "" then
        return PNC.BaseService and PNC.BaseService.Get(args.baseId) or nil
    end
    if args and args.colonyId and tostring(args.colonyId) ~= "" then
        return PNC.BaseService and PNC.BaseService.GetForColony(args.colonyId) or nil
    end
    if player and PNC.FactionService and PNC.FactionService.GetPlayerFaction then
        local faction = PNC.FactionService.GetPlayerFaction(player)
        if faction and faction.id and PNC.BaseService then
            return PNC.BaseService.GetForFaction(faction.id)
        end
    end
    return nil
end

local function zoneIdFor(base, roomType)
    return "room_zone:" .. tostring(base.id) .. ":" .. tostring(roomType)
end

function Service.GetZone(base, roomType)
    if not base or not roomType then return nil end
    local ids = base.roomZoneIds
    local id = type(ids) == "table" and ids[tostring(roomType)] or nil
    if not id then return nil end
    return Zones.get(id)
end

function Service.GetRegion(base, roomType)
    local zone = Service.GetZone(base, roomType)
    return zone and zone.geometry or nil
end

function Service.ListForBase(base)
    local output = {}
    if not base then return output end
    for _, def in ipairs(RoomZones.All()) do
        local zone = Service.GetZone(base, def.id)
        if zone and zone.geometry and GridRegion.countTiles(zone.geometry) > 0 then
            output[#output + 1] = {
                roomType = def.id,
                definition = def,
                zone = zone,
                region = zone.geometry,
                tileCount = zone.cachedTileCount or GridRegion.countTiles(zone.geometry),
                revision = zone.revision or 0,
            }
        end
    end
    return output
end

function Service.ListByCapability(base, capability)
    local output = {}
    if not base then return output end
    local defs = RoomZones.ListByCapability(capability)
    for i = 1, #defs do
        local def = defs[i]
        local zone = Service.GetZone(base, def.id)
        if zone and zone.geometry and GridRegion.countTiles(zone.geometry) > 0 then
            output[#output + 1] = {
                roomType = def.id,
                definition = def,
                zone = zone,
                region = zone.geometry,
                tileCount = zone.cachedTileCount or GridRegion.countTiles(zone.geometry),
                revision = zone.revision or 0,
            }
        end
    end
    return output
end

function Service.SetZone(player, args)
    args = type(args) == "table" and args or {}
    local roomType = tostring(args.roomType or "")
    local def = RoomZones.Get(roomType)
    if not def then return { ok = false, reason = "ROOM_ZONE_TYPE_UNKNOWN" } end
    local base = resolveBase(player, args)
    if not base then return { ok = false, reason = "BASE_NOT_FOUND" } end
    if Validation and Validation.CanUse and not Validation.CanUse(player, base) then
        return { ok = false, reason = "NO_PERMISSION" }
    end
    local rawRegion = args.region or args.geometry
    local okVal, valReason, normalized = GridRegion.validate(rawRegion)
    if not okVal or not normalized then
        return { ok = false, reason = valReason or "INVALID_ROOM_REGION" }
    end
    local count = GridRegion.countTiles(normalized)
    if count <= 0 then return { ok = false, reason = "ROOM_REGION_EMPTY" } end
    if count > (tonumber(def.maxTiles) or 2500) then
        return { ok = false, reason = "ROOM_REGION_TOO_LARGE" }
    end
    if def.mustBeInsideBase then
        local baseZone = Zones.get(base.baseZoneId)
        local baseRegion = baseZone and baseZone.geometry or nil
        if not baseRegion then return { ok = false, reason = "BASE_ZONE_MISSING" } end
        if type(GridRegion.isSubset) == "function" then
            if not GridRegion.isSubset(normalized, baseRegion) then
                return { ok = false, reason = "ROOM_OUTSIDE_BASE" }
            end
        elseif type(GridRegion.subtract) == "function" then
            local outside = GridRegion.subtract(normalized, baseRegion)
            if GridRegion.countTiles(outside) > 0 then
                return { ok = false, reason = "ROOM_OUTSIDE_BASE" }
            end
        end
    end

    base.roomZoneIds = type(base.roomZoneIds) == "table" and base.roomZoneIds or {}
    local id = base.roomZoneIds[roomType] or zoneIdFor(base, roomType)
    local existing = Zones.get(id)
    local okZone, zoneOrReason
    if existing then
        okZone, zoneOrReason = Zones.updateGeometry(id, normalized, existing.revision)
    else
        okZone, zoneOrReason = Zones.register({
            schemaVersion = 1,
            id = id,
            ownerType = "projecthoomans.room_zone",
            ownerId = base.id,
            type = "room_zone",
            subtype = roomType,
            geometry = normalized,
        })
    end
    if not okZone then
        return { ok = false, reason = tostring(zoneOrReason or "ROOM_ZONE_REGISTER_FAILED") }
    end
    base.roomZoneIds[roomType] = id
    touch(base)
    invalidateCaches(base, roomType)
    emit(PNC.EventTypes and PNC.EventTypes.BASE_ZONE_CHANGED or "PNC_BASE_ZONE_CHANGED", {
        baseId = base.id, roomType = roomType, revision = base.revision,
    })
    return {
        ok = true, base = base,
        details = { baseId = base.id, roomType = roomType, zoneId = id, tileCount = count },
    }
end

function Service.ClearZone(player, args)
    args = type(args) == "table" and args or {}
    local roomType = tostring(args.roomType or "")
    local def = RoomZones.Get(roomType)
    if not def then return { ok = false, reason = "ROOM_ZONE_TYPE_UNKNOWN" } end
    local base = resolveBase(player, args)
    if not base then return { ok = false, reason = "BASE_NOT_FOUND" } end
    if Validation and Validation.CanUse and not Validation.CanUse(player, base) then
        return { ok = false, reason = "NO_PERMISSION" }
    end
    base.roomZoneIds = type(base.roomZoneIds) == "table" and base.roomZoneIds or {}
    local id = base.roomZoneIds[roomType]
    if id and Zones.remove then Zones.remove(id) end
    base.roomZoneIds[roomType] = nil
    touch(base)
    invalidateCaches(base, roomType)
    return {
        ok = true, base = base,
        details = { baseId = base.id, roomType = roomType, cleared = true },
    }
end

function Service.ClipToBase(base)
    if not base or type(base.roomZoneIds) ~= "table" then return end
    local baseZone = Zones.get(base.baseZoneId)
    local baseRegion = baseZone and baseZone.geometry or nil
    if not baseRegion then return end
    for roomType, id in pairs(base.roomZoneIds) do
        local def = RoomZones.Get(roomType)
        if not def or def.mustBeInsideBase then
            local zone = Zones.get(id)
            if zone and zone.geometry and type(GridRegion.intersection) == "function" then
                local clipped = GridRegion.intersection(zone.geometry, baseRegion)
                if GridRegion.countTiles(clipped) <= 0 then
                    if Zones.remove then Zones.remove(id) end
                    base.roomZoneIds[roomType] = nil
                else
                    Zones.updateGeometry(id, clipped, zone.revision)
                end
                invalidateCaches(base, roomType)
            end
        end
    end
end

function Service.BuildSnapshot(base)
    local output = {}
    if not base then return output end
    for _, def in ipairs(RoomZones.All()) do
        local zone = Service.GetZone(base, def.id)
        if zone and zone.geometry and GridRegion.countTiles(zone.geometry) > 0 then
            output[def.id] = {
                id = zone.id,
                roomType = def.id,
                tileCount = zone.cachedTileCount or GridRegion.countTiles(zone.geometry),
                bounds = zone.cachedBounds,
                revision = zone.revision or 0,
                geometry = PNC.Core and PNC.Core.DeepCopy
                    and PNC.Core.DeepCopy(zone.geometry) or zone.geometry,
            }
        end
    end
    return output
end

return Service
