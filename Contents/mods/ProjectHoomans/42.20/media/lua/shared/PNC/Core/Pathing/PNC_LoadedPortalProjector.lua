-- Tier 2 Loaded-Bubble Portal Projector (SP/MP identical).
-- Projects distant or unloaded macro waypoints onto a verified loaded,
-- standable exterior tile at least 2 chunks (16 tiles) inside the unloaded
-- edge so native PathFindBehavior2 never receives an unloaded goal.

PNC = PNC or {}
PNC.LoadedPortalProjector = PNC.LoadedPortalProjector or {}
PNC.LoadedPortalProjector.Internal = PNC.LoadedPortalProjector.Internal or {}

require "PNC/Core/Pathing/PNC_LoadedPortalProjector/PNC_LoadedPortalProjector_State"
require "PNC/Core/Pathing/PNC_LoadedPortalProjector/PNC_LoadedPortalProjector_Validation"
require "PNC/Core/Pathing/PNC_LoadedPortalProjector/PNC_LoadedPortalProjector_Polyline"

local Projector = PNC.LoadedPortalProjector
local Internal = Projector.Internal

local MAX_LOCAL_DIST = 48
local EDGE_MARGIN_TILES = 16
local RECOMPUTE_ARRIVAL_DIST = 6
local BUBBLE_SHIFT_DIST = 16

local function buildPortalTarget(x, y, z, tx, ty, tz, mode, atLoadedEdge)
    return {
        x = x,
        y = y,
        z = z,
        stopDistance = 2.0,
        mode = mode,
        steeringKind = "loaded_portal",
        atLoadedEdge = atLoadedEdge == true,
        finalX = tx,
        finalY = ty,
        finalZ = tz,
    }, atLoadedEdge and "loaded_edge_portal" or "loaded_portal"
end

function Projector.Resolve(record, body, finalTarget, now)
    if not record or not body or type(finalTarget) ~= "table" then
        return nil, "invalid_args"
    end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, "no_cell"
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local bx = tonumber(body:getX()) or 0
    local by = tonumber(body:getY()) or 0
    local bz = math.floor(tonumber(body:getZ()) or 0)
    local tx = tonumber(finalTarget.x) or bx
    local ty = tonumber(finalTarget.y) or by
    local tz = math.floor(tonumber(finalTarget.z) or bz)
    local dx, dy = tx - bx, ty - by
    local distSq = (dx * dx) + (dy * dy)

    local spBounds = Internal.GetSpChunkBounds(cell)
    local tix, tiy = math.floor(tx), math.floor(ty)
    local targetSq = Internal.IsInsideBounds(tix, tiy, spBounds)
        and cell:getGridSquare(tix, tiy, tz) or nil
    if targetSq ~= nil and distSq <= (MAX_LOCAL_DIST * MAX_LOCAL_DIST) then
        Projector.Clear(record)
        if record.runtime then
            record.runtime.groupRejoinRoute = nil
        end
        return nil, "local_target_loaded"
    end

    local travel = record.travel
    if not travel and targetSq == nil and distSq <= (RECOMPUTE_ARRIVAL_DIST * RECOMPUTE_ARRIVAL_DIST) then
        return nil, "local_target_short"
    end
    record.runtime = record.runtime or {}
    local rejoinRoute = type(record.runtime.groupRejoinRoute) == "table"
        and type(record.runtime.groupRejoinRoute.points) == "table"
        and #record.runtime.groupRejoinRoute.points >= 2
        and record.runtime.groupRejoinRoute or nil
    local usingRejoin = rejoinRoute ~= nil
    local polylineSource = rejoinRoute and { route = rejoinRoute } or travel
    local routeRevision = travel and tonumber(travel.revision) or 0
    local anchorX = spBounds and spBounds.anchorX or bx
    local anchorY = spBounds and spBounds.anchorY or by

    local cache = record.runtime.loadedPortal
    if type(cache) == "table" and not cache.failed
        and cache.x ~= nil and cache.y ~= nil
        and cache.routeRevision == routeRevision
        and (cache.usingRejoin == true) == usingRejoin
    then
        local cix, ciy, ciz = math.floor(cache.x), math.floor(cache.y), math.floor(cache.z or bz)
        local cSq = Internal.IsInsideBounds(cix, ciy, spBounds)
            and cell:getGridSquare(cix, ciy, ciz) or nil
        local pdx, pdy = cache.x - bx, cache.y - by
        local adx = anchorX - (tonumber(cache.anchorX) or anchorX)
        local ady = anchorY - (tonumber(cache.anchorY) or anchorY)
        if cSq ~= nil
            and not Projector.IsPortalBlacklisted(record, cix, ciy, ciz, now)
            and ((pdx * pdx) + (pdy * pdy)) > (RECOMPUTE_ARRIVAL_DIST * RECOMPUTE_ARRIVAL_DIST)
            and ((adx * adx) + (ady * ady)) < (BUBBLE_SHIFT_DIST * BUBBLE_SHIFT_DIST)
        then
            return buildPortalTarget(
                cache.x, cache.y, ciz, tx, ty, tz,
                finalTarget.mode, cache.atLoadedEdge == true
            )
        end
    end

    local lastLoadedDist, hitUnloaded = Internal.SampleAlongPolyline(
        bx, by, bz, tx, ty, polylineSource, cell, spBounds
    )
    local safeDist = hitUnloaded
        and (lastLoadedDist - EDGE_MARGIN_TILES)
        or math.min(lastLoadedDist, MAX_LOCAL_DIST)
    if hitUnloaded and safeDist < RECOMPUTE_ARRIVAL_DIST then
        return nil, "at_loaded_boundary"
    end
    safeDist = math.max(RECOMPUTE_ARRIVAL_DIST, math.min(MAX_LOCAL_DIST, safeDist))

    local startProbe = type(cache) == "table" and (tonumber(cache.probeIndex) or 0) or 0
    local baseAngle = math.atan2(dy, dx)
    local px, py = nil, nil
    local chosenProbe = 0
    for offset = 0, #Internal.PROBE_RADIANS - 1 do
        local idx = ((startProbe + offset) % #Internal.PROBE_RADIANS) + 1
        local cx, cy
        if idx == 1 then
            cx, cy = Internal.PointAtPolylineDist(bx, by, tx, ty, polylineSource, safeDist)
        else
            local ang = baseAngle + Internal.PROBE_RADIANS[idx]
            cx = bx + math.cos(ang) * safeDist
            cy = by + math.sin(ang) * safeDist
        end
        px, py = Internal.SnapToValidPortal(cx, cy, bz, cell, record, now, spBounds)
        if px and py then
            chosenProbe = idx - 1
            break
        end
    end

    if not px or not py then
        return nil, hitUnloaded and "at_loaded_boundary" or "portal_blocked"
    end

    record.runtime.loadedPortal = {
        x = px,
        y = py,
        z = bz,
        routeRevision = routeRevision,
        usingRejoin = usingRejoin,
        anchorX = anchorX,
        anchorY = anchorY,
        atLoadedEdge = hitUnloaded == true,
        probeIndex = chosenProbe,
        failed = false,
    }
    return buildPortalTarget(
        px, py, bz, tx, ty, tz, finalTarget.mode, hitUnloaded == true
    )
end

return Projector
