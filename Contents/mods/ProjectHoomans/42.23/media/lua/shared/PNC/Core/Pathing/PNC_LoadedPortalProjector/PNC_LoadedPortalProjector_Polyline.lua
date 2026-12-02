-- Tier 2 Loaded-Bubble Portal Projector: macro polyline sampling in 8-tile steps.

PNC = PNC or {}
PNC.LoadedPortalProjector = PNC.LoadedPortalProjector or {}
PNC.LoadedPortalProjector.Internal = PNC.LoadedPortalProjector.Internal or {}

local Internal = PNC.LoadedPortalProjector.Internal

local STEP_TILES = 8
local MAX_RAY_TILES = 80
local MAX_LOOKAHEAD_SEGMENTS = 16

local function firstForwardPointIndex(bx, by, points)
    for i = 1, #points do
        local pt = points[i]
        if type(pt) == "table" and pt.x ~= nil and pt.y ~= nil then
            local dx, dy = pt.x - bx, pt.y - by
            if (dx * dx + dy * dy) > 36 then
                return i
            end
        end
    end
    return #points
end

function Internal.SampleAlongPolyline(bx, by, bz, tx, ty, travel, cell, spBounds)
    local prevX, prevY = bx, by
    local traversed = 0
    local lastLoadedDist = 0
    local hitUnloaded = false
    local route = travel and travel.route or nil
    local segments = route and route.segments or nil
    local points = (not segments or #segments == 0) and route and route.points or nil
    local segIdx = travel and tonumber(travel.segmentIndex) or 1
    local segCount = 0

    local function marchSegment(sx, sy, ex, ey)
        local dx, dy = ex - sx, ey - sy
        local segLen = math.sqrt((dx * dx) + (dy * dy))
        if segLen < 0.01 then return false end
        local ux, uy = dx / segLen, dy / segLen
        local offset = STEP_TILES
        while offset <= segLen and (traversed + offset) <= MAX_RAY_TILES do
            local px, py = sx + ux * offset, sy + uy * offset
            local ix, iy = math.floor(px), math.floor(py)
            if not Internal.IsInsideBounds(ix, iy, spBounds)
                or cell:getGridSquare(ix, iy, bz) == nil
            then
                hitUnloaded = true
                return true
            end
            lastLoadedDist = traversed + offset
            offset = offset + STEP_TILES
        end
        if not hitUnloaded and (traversed + segLen) <= MAX_RAY_TILES then
            local ix, iy = math.floor(ex), math.floor(ey)
            if not Internal.IsInsideBounds(ix, iy, spBounds)
                or cell:getGridSquare(ix, iy, bz) == nil
            then
                hitUnloaded = true
                return true
            end
            lastLoadedDist = traversed + segLen
        end
        traversed = traversed + segLen
        return traversed >= MAX_RAY_TILES
    end

    if type(segments) == "table" and #segments > 0 and segIdx <= #segments then
        for i = segIdx, math.min(#segments, segIdx + MAX_LOOKAHEAD_SEGMENTS - 1) do
            segCount = segCount + 1
            local seg = segments[i]
            local ex = tonumber(seg and seg.toX) or tx
            local ey = tonumber(seg and seg.toY) or ty
            local stop = marchSegment(prevX, prevY, ex, ey)
            prevX, prevY = ex, ey
            if stop then break end
        end
    elseif type(points) == "table" and #points >= 2 then
        local startPt = firstForwardPointIndex(bx, by, points)
        for i = startPt, math.min(#points, startPt + MAX_LOOKAHEAD_SEGMENTS - 1) do
            segCount = segCount + 1
            local pt = points[i]
            local ex = tonumber(pt and pt.x) or tx
            local ey = tonumber(pt and pt.y) or ty
            local stop = marchSegment(prevX, prevY, ex, ey)
            prevX, prevY = ex, ey
            if stop then break end
        end
    end
    if segCount == 0 then
        marchSegment(bx, by, tx, ty)
    end
    return lastLoadedDist, hitUnloaded
end

function Internal.PointAtPolylineDist(bx, by, tx, ty, travel, targetDist)
    local route = travel and travel.route or nil
    local segments = route and route.segments or nil
    local points = (not segments or #segments == 0) and route and route.points or nil
    local segIdx = travel and tonumber(travel.segmentIndex) or 1
    if type(segments) == "table" and #segments > 0 and segIdx <= #segments then
        local prevX, prevY = bx, by
        local remaining = targetDist
        for i = segIdx, math.min(#segments, segIdx + MAX_LOOKAHEAD_SEGMENTS - 1) do
            local seg = segments[i]
            local ex = tonumber(seg and seg.toX) or tx
            local ey = tonumber(seg and seg.toY) or ty
            local dx, dy = ex - prevX, ey - prevY
            local len = math.sqrt((dx * dx) + (dy * dy))
            if len >= 0.01 then
                if remaining <= len then
                    local f = remaining / len
                    return prevX + dx * f, prevY + dy * f
                end
                remaining = remaining - len
            end
            prevX, prevY = ex, ey
        end
    elseif type(points) == "table" and #points >= 2 then
        local prevX, prevY = bx, by
        local remaining = targetDist
        local startPt = firstForwardPointIndex(bx, by, points)
        for i = startPt, math.min(#points, startPt + MAX_LOOKAHEAD_SEGMENTS - 1) do
            local pt = points[i]
            local ex = tonumber(pt and pt.x) or tx
            local ey = tonumber(pt and pt.y) or ty
            local dx, dy = ex - prevX, ey - prevY
            local len = math.sqrt((dx * dx) + (dy * dy))
            if len >= 0.01 then
                if remaining <= len then
                    local f = remaining / len
                    return prevX + dx * f, prevY + dy * f
                end
                remaining = remaining - len
            end
            prevX, prevY = ex, ey
        end
    end
    local dx, dy = tx - bx, ty - by
    local len = math.sqrt((dx * dx) + (dy * dy))
    if len < 0.01 then return bx, by end
    local f = math.min(1, targetDist / len)
    return bx + dx * f, by + dy * f
end
