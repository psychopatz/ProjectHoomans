-- Tier 2 Loaded-Bubble Portal Projector: blacklist, failure tracking, and fallback guard.

PNC = PNC or {}
PNC.LoadedPortalProjector = PNC.LoadedPortalProjector or {}
PNC.LoadedPortalProjector.Internal = PNC.LoadedPortalProjector.Internal or {}

local Projector = PNC.LoadedPortalProjector
local Internal = Projector.Internal

local PORTAL_BLACKLIST_MS = 20000
local BLACKLIST_CAP = 12

Internal.PROBE_RADIANS = {
    0,
    math.rad(30),
    math.rad(-30),
    math.rad(60),
    math.rad(-60),
    math.rad(90),
    math.rad(-90),
}

function Projector.IsPortalBlacklisted(record, x, y, z, now)
    local list = record and record.runtime and record.runtime.portalBlacklist or nil
    if type(list) ~= "table" or #list == 0 then return false end
    now = tonumber(now) or 0
    local ix, iy, iz = math.floor(x), math.floor(y), math.floor(tonumber(z) or 0)
    for i = 1, #list do
        local item = list[i]
        if item and now < (tonumber(item.untilAt) or 0)
            and item.x == ix and item.y == iy and item.z == iz
        then
            return true
        end
    end
    return false
end

function Projector.MarkPortalFailed(record, x, y, z, now)
    if not record then return false end
    record.runtime = record.runtime or {}
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    if x ~= nil and y ~= nil then
        local list = record.runtime.portalBlacklist or {}
        local ix, iy, iz = math.floor(x), math.floor(y), math.floor(tonumber(z) or 0)
        local write = 0
        for i = 1, #list do
            local item = list[i]
            if item and now < (tonumber(item.untilAt) or 0)
                and not (item.x == ix and item.y == iy and item.z == iz)
            then
                write = write + 1
                list[write] = item
            end
        end
        for i = #list, write + 1, -1 do list[i] = nil end
        if #list >= BLACKLIST_CAP then table.remove(list, 1) end
        list[#list + 1] = {
            x = ix,
            y = iy,
            z = iz,
            untilAt = now + PORTAL_BLACKLIST_MS,
        }
        record.runtime.portalBlacklist = list
    end
    local cache = record.runtime.loadedPortal
    local nextProbe = 1
    if type(cache) == "table" then
        nextProbe = ((tonumber(cache.probeIndex) or 0) + 1) % #Internal.PROBE_RADIANS
    end
    if nextProbe == 0 and x ~= nil and y ~= nil then
        local cg = PsychopatzCore and PsychopatzCore.SurvivorWorld
            and PsychopatzCore.SurvivorWorld.CorridorGraph or nil
        if cg and type(cg.StampBlockedArea) == "function" then
            cg.StampBlockedArea(x, y, 20, 45000, 4.0, now)
        end
    end
    record.runtime.loadedPortal = {
        failed = true,
        probeIndex = nextProbe,
        routeRevision = cache and cache.routeRevision or 0,
    }
    return true
end

function Projector.Clear(record)
    if record and record.runtime then
        record.runtime.loadedPortal = nil
    end
end

function Projector.ShouldBlockWallGrindFallback(record, lane, navigation, body)
    local subKind = navigation and navigation.activeSubGoalKind or nil
    if subKind == "indoor_egress_door"
        or subKind == "indoor_egress_window"
        or subKind == "indoor_egress_stairs"
        or subKind == "indoor_entry_door"
        or subKind == "indoor_entry_window"
        or subKind == "loaded_portal"
    then
        return true, subKind
    end
    local reason = navigation and navigation.lastPlanReason or nil
    if reason == "trapped_indoor" or reason == "trapped_upper_floor"
        or reason == "at_loaded_boundary" or reason == "target_chunk_unloaded"
    then
        return true, reason
    end
    local cell = type(getCell) == "function" and getCell() or nil
    local goal = lane and lane.goal or nil
    if cell and type(cell.getGridSquare) == "function" and goal and goal.x and goal.y then
        local gz = math.floor(tonumber(goal.z) or (body and body:getZ()) or 0)
        if cell:getGridSquare(math.floor(goal.x), math.floor(goal.y), gz) == nil then
            return true, "unloaded_goal"
        end
    end
    return false, nil
end
