-- Tier 0 Indoor Egress Resolver: cached perimeter scan and exit selection.

PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal

local CACHE_TTL_MS = 15000
local MAX_COLD_SCANS_PER_TICK = 2
local MAX_SCAN_HALF_SPAN = 18
local MAX_EXITS_PER_CACHE = 24
local CARDINAL_DX = { 1, -1, 0, 0 }
local CARDINAL_DY = { 0, 0, 1, -1 }

local perimeterCache = {}
local lastScanTickNow = nil
local coldScansThisTick = 0

local function scanBounds(bodySq, bx, by)
    local building = type(bodySq.getBuilding) == "function" and bodySq:getBuilding() or nil
    local def = building and type(building.getDef) == "function" and building:getDef() or nil
    if def and type(def.getX) == "function" and type(def.getX2) == "function"
        and type(def.getY) == "function" and type(def.getY2) == "function"
    then
        local minX = math.max(bx - 20, math.floor(tonumber(def:getX()) or bx))
        local maxX = math.min(bx + 20, math.floor(tonumber(def:getX2()) or bx))
        local minY = math.max(by - 20, math.floor(tonumber(def:getY()) or by))
        local maxY = math.min(by + 20, math.floor(tonumber(def:getY2()) or by))
        return minX, maxX, minY, maxY
    end
    return bx - MAX_SCAN_HALF_SPAN, bx + MAX_SCAN_HALF_SPAN,
        by - MAX_SCAN_HALF_SPAN, by + MAX_SCAN_HALF_SPAN
end

function Internal.GetOrScanExits(cell, bodySq, bx, by, cacheKey, now)
    local cached = perimeterCache[cacheKey]
    if cached and (now - (tonumber(cached.scannedAt) or 0)) < CACHE_TTL_MS then
        return cached.exits, nil
    end
    if lastScanTickNow ~= now then
        lastScanTickNow = now
        coldScansThisTick = 0
    end
    if coldScansThisTick >= MAX_COLD_SCANS_PER_TICK then
        return nil, "egress_scan_deferred"
    end
    coldScansThisTick = coldScansThisTick + 1

    local entry = cached
    if entry then
        Internal.ClearArray(entry.exits)
        entry.scannedAt = now
    else
        entry = { exits = {}, scannedAt = now }
        perimeterCache[cacheKey] = entry
    end

    local minX, maxX, minY, maxY = scanBounds(bodySq, bx, by)
    local exits = entry.exits
    for x = minX, maxX do
        for y = minY, maxY do
            if #exits >= MAX_EXITS_PER_CACHE then break end
            local sq = cell:getGridSquare(x, y, 0)
            if sq and Resolver.IsIndoorSquare(sq)
                and Internal.SameBuildingOrRegion(bodySq, sq)
            then
                for d = 1, 4 do
                    local nx = x + CARDINAL_DX[d]
                    local ny = y + CARDINAL_DY[d]
                    local nSq = cell:getGridSquare(nx, ny, 0)
                    if nSq and not Resolver.IsIndoorSquare(nSq)
                        and Internal.IsExteriorStandable(nSq)
                    then
                        local obj, kind = Internal.QueryPassageBetween(sq, nSq)
                        if obj then
                            exits[#exits + 1] = {
                                kind = kind,
                                inX = x,
                                inY = y,
                                outX = nx,
                                outY = ny,
                                z = 0,
                                object = obj,
                            }
                            if #exits >= MAX_EXITS_PER_CACHE then break end
                        end
                    end
                end
            end
        end
        if #exits >= MAX_EXITS_PER_CACHE then break end
    end
    return exits, nil
end

function Internal.SelectBestExit(record, exits, bx, by, tx, ty, now)
    local dx = tx - bx
    local dy = ty - by
    local len = math.sqrt((dx * dx) + (dy * dy))
    local dirX = len > 0.001 and (dx / len) or 0
    local dirY = len > 0.001 and (dy / len) or 0

    local bestDoor, bestDoorScore = nil, math.huge
    local bestWin, bestWinScore = nil, math.huge
    for i = 1, #exits do
        local ex = exits[i]
        local exDx = (ex.outX + 0.5) - bx
        local exDy = (ex.outY + 0.5) - by
        local exDist = math.sqrt((exDx * exDx) + (exDy * exDy))
        local dot = 0
        if len > 0.001 and exDist > 0.001 then
            dot = (exDx / exDist) * dirX + (exDy / exDist) * dirY
        end
        local score = exDist + (1 - dot) * 8
        if ex.kind == "door" then
            if score < bestDoorScore and Internal.IsDoorUsable(record, ex, now) then
                bestDoor = ex
                bestDoorScore = score
            end
        elseif bestDoor == nil and ex.kind == "window" then
            if score < bestWinScore and Internal.IsWindowUsable(record, ex, now) then
                bestWin = ex
                bestWinScore = score
            end
        end
    end
    return bestDoor or bestWin
end

function Resolver.ResetCache()
    perimeterCache = {}
    lastScanTickNow = nil
    coldScansThisTick = 0
end
