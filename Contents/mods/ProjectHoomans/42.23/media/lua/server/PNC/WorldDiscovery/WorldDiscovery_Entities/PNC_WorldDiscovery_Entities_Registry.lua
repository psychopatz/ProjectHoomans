if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Discovery = PNC.WorldDiscovery
local H = Discovery.Internal
local Types = PNC.WorldDiscoveryTypes
local Core = PNC.Core
local okZones, ZonesModule = pcall(require, "PsychopatzCore/World/PC_ZoneRegistry")
local okGrid, GridRegionModule = pcall(require, "PsychopatzCore/World/PC_GridRegion")
local Zones = (okZones and type(ZonesModule) == "table" and ZonesModule)
    or (PsychopatzCore and PsychopatzCore.ZoneRegistry) or nil
local GridRegion = (okGrid and type(GridRegionModule) == "table" and GridRegionModule)
    or (PsychopatzCore and PsychopatzCore.GridRegion) or nil

function H.FactionName(factionID, fallback)
    local faction = factionID and PNC.Factions and PNC.Factions.Get
        and PNC.Factions.Get(factionID) or nil
    return tostring(faction and faction.name
        or fallback or "Unknown signal")
end

function H.FactionArchetype(factionID)
    local faction = factionID and PNC.Factions and PNC.Factions.Get
        and PNC.Factions.Get(factionID) or nil
    return faction and faction.archetypeID or nil
end

local function resolveBaseBoundsFast(base)
    if type(base) ~= "table" then return nil end
    if type(base.geometry) == "table" and type(base.geometry.bounds) == "table" then
        return base.geometry.bounds
    end
    local zones = Zones or (PsychopatzCore and PsychopatzCore.ZoneRegistry) or nil
    if base.baseZoneId and zones and type(zones.get) == "function" then
        local zone = zones.get(base.baseZoneId)
        if type(zone) == "table" then
            if type(zone.cachedBounds) == "table" then
                return zone.cachedBounds
            end
            if type(zone.geometry) == "table" then
                if type(zone.geometry.bounds) == "table" then
                    return zone.geometry.bounds
                end
                local grid = GridRegion or (PsychopatzCore and PsychopatzCore.GridRegion) or nil
                if grid and type(grid.bounds) == "function" then
                    local b = grid.bounds(zone.geometry)
                    if type(b) == "table" then
                        zone.cachedBounds = b
                        return b
                    end
                end
            end
        end
    end
    local baseSnapshot = PNC.BaseService and PNC.BaseService.BuildSnapshot
        and PNC.BaseService.BuildSnapshot(base) or nil
    return baseSnapshot and baseSnapshot.geometry
        and baseSnapshot.geometry.bounds or nil
end

function H.SettlementEntity(community)
    local base = community and PNC.BaseService
        and PNC.BaseService.GetForColony
        and PNC.BaseService.GetForColony(community.id) or nil
    local bounds = resolveBaseBoundsFast(base)
    local site = community and community.site
    local home = site and site.home or community and community.home
    if not community or community.status ~= "active" or not base or not bounds
    then
        return nil
    end
    local x = (tonumber(bounds.minX) + tonumber(bounds.maxX)) / 2
    local y = (tonumber(bounds.minY) + tonumber(bounds.maxY)) / 2
    return {
        entityID = tostring(community.id),
        kind = Types.KIND_SETTLEMENT,
        name = tostring(community.name or "Survivor settlement"),
        factionID = community.factionID,
        archetypeID = H.FactionArchetype(community.factionID),
        x = x,
        y = y,
        z = tonumber(bounds.minZ) or home and tonumber(home.z) or 0,
        population = tonumber(community.currentPopulation) or 0,
    }
end

local function liveGroupPosition(group)
    local registry = PNC.Registry
    local total = 0
    local sumX = 0
    local sumY = 0
    local sumZ = 0
    if not registry or not registry.Get then return nil end
    for _, npcID in ipairs(group and group.memberIds or {}) do
        local record = registry.Get(npcID)
        local body = registry.GetLiveZombie
            and registry.GetLiveZombie(npcID) or nil
        local live = body or record and PNC.Const
            and record.presenceState == PNC.Const.PRESENCE_LIVE
        if live and record and record.alive ~= false
            and tonumber(record.x) and tonumber(record.y)
        then
            total = total + 1
            sumX = sumX + tonumber(record.x)
            sumY = sumY + tonumber(record.y)
            sumZ = sumZ + (tonumber(record.z) or 0)
        end
    end
    if total <= 0 then return nil end
    return sumX / total, sumY / total, sumZ / total
end

function H.MobileGroupEntity(group)
    local location = group and group.location
    local liveX, liveY, liveZ
    if not group or not location
        or not tonumber(location.x) or not tonumber(location.y)
    then
        return nil
    end
    liveX, liveY, liveZ = liveGroupPosition(group)
    return {
        entityID = tostring(group.id),
        kind = Types.KIND_MOBILE_GROUP,
        name = H.FactionName(group.factionId,
            group.groupType or "Mobile group"),
        factionID = group.factionId,
        archetypeID = H.FactionArchetype(group.factionId),
        groupType = group.groupType,
        -- Abstract groups use their strategic site.  Once members are live,
        -- the marker follows their authoritative body centroid instead of a
        -- stale abstract anchor.
        x = liveX or tonumber(location.x),
        y = liveY or tonumber(location.y),
        z = liveZ or tonumber(location.z) or 0,
        population = #(group.memberIds or {}),
    }
end

local function compareSortEntry1(left, right)
    if left.kind ~= right.kind then return left.kind < right.kind end
    return left.entityID < right.entityID
end

function Discovery.ListWorldEntities()
    local output = {}
    local communities = PNC.Communities and PNC.Communities.List
        and PNC.Communities.List() or {}
    for _, community in ipairs(communities) do
        local entity = H.SettlementEntity(community)
        if entity then output[#output + 1] = entity end
    end
    local groups = PNC.AbstractGroups and PNC.AbstractGroups.List
        and PNC.AbstractGroups.List() or {}
    for _, group in ipairs(groups) do
        local entity = H.MobileGroupEntity(group)
        if entity then output[#output + 1] = entity end
    end
    PC_Util.sort(output, compareSortEntry1)
    return output
end

function Discovery.InvalidateWorldEntityCache()
    Discovery.WorldEntityCache.list = nil
    Discovery.WorldEntityCache.builtAt = 0
end

function Discovery.GetCachedWorldEntities(now)
    local cache = Discovery.WorldEntityCache
    now = tonumber(now) or Core.Now()
    if cache.list and now - (tonumber(cache.builtAt) or 0)
        < Discovery.WORLD_ENTITY_CACHE_MS
    then
        return cache.list
    end
    cache.list = Discovery.ListWorldEntities()
    cache.builtAt = now
    return cache.list
end

function Discovery.ResolveEntity(kind, entityID)
    kind = tostring(kind or "")
    entityID = tostring(entityID or "")
    if not Types.IsKind(kind) then return nil end
    for _, candidate in ipairs(Discovery.ListWorldEntities()) do
        if candidate.kind == kind and candidate.entityID == entityID then
            return candidate
        end
    end
    return nil
end

return Discovery
