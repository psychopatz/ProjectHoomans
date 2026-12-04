-- Tier 0 Indoor Egress Resolver: cached perimeter scan and exit selection.

PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal

local CACHE_TTL_MS = 15000
local MAX_COLD_SCANS_PER_TICK = 2
local MAX_SCAN_HALF_SPAN = 18
local MAX_DOORS_PER_CACHE = 16
local MAX_WINDOWS_PER_CACHE = 12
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
    local featureCache = PNC.BuildingFeatureCache
    if featureCache and type(featureCache.GetOpenings) == "function" then
        return featureCache.GetOpenings(cell, bodySq, bx, by, cacheKey, now)
    end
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
    local doorCount = 0
    local winCount = 0
    for x = minX, maxX do
        for y = minY, maxY do
            if doorCount >= MAX_DOORS_PER_CACHE and winCount >= MAX_WINDOWS_PER_CACHE then
                break
            end
            local sq = cell:getGridSquare(x, y, 0)
            if sq and Resolver.IsIndoorSquare(sq)
                and Internal.SameBuildingOrRegion(bodySq, sq)
            then
                local inStandable = Internal.IsInteriorStandable == nil
                    or Internal.IsInteriorStandable(sq) == true
                for d = 1, 4 do
                    local nx = x + CARDINAL_DX[d]
                    local ny = y + CARDINAL_DY[d]
                    local nSq = cell:getGridSquare(nx, ny, 0)
                    if nSq and not Resolver.IsIndoorSquare(nSq) then
                        local obj, kind = Internal.QueryPassageBetween(sq, nSq)
                        local extOk = kind == "door"
                            and (Internal.IsDoorExteriorStandable
                                and Internal.IsDoorExteriorStandable(nSq)
                                or Internal.IsExteriorStandable(nSq))
                            or (kind == "window" and Internal.IsExteriorStandable(nSq))
                        if obj and extOk and ((kind == "door" and doorCount < MAX_DOORS_PER_CACHE)
                            or (kind == "window" and winCount < MAX_WINDOWS_PER_CACHE))
                        then
                            if kind == "door" then
                                doorCount = doorCount + 1
                            else
                                winCount = winCount + 1
                            end
                            exits[#exits + 1] = {
                                kind = kind,
                                inX = x,
                                inY = y,
                                outX = nx,
                                outY = ny,
                                z = 0,
                                object = obj,
                                inStandable = inStandable,
                            }
                            if doorCount >= MAX_DOORS_PER_CACHE
                                and winCount >= MAX_WINDOWS_PER_CACHE
                            then
                                break
                            end
                        end
                    end
                end
            end
        end
        if doorCount >= MAX_DOORS_PER_CACHE and winCount >= MAX_WINDOWS_PER_CACHE then
            break
        end
    end
    return exits, nil
end

local function isOpeningReachable(cacheKey, fromSq, ex)
    local featureCache = PNC.BuildingFeatureCache
    if featureCache and type(featureCache.IsRoomReachable) == "function"
        and cacheKey ~= nil and fromSq ~= nil
    then
        return featureCache.IsRoomReachable(cacheKey, fromSq, ex.inX, ex.inY)
    end
    return true
end

local function considerOpening(best, fallback, bestScore, fallbackScore, ex, score, reachable)
    if reachable then
        if score < bestScore then return ex, fallback, score, fallbackScore end
    elseif score < fallbackScore then
        return best, ex, bestScore, score
    end
    return best, fallback, bestScore, fallbackScore
end

local BROKEN_OR_OPEN_WINDOW_PENALTY = 18.0

function Internal.SelectBestEntry(record, body, exits, bx, by, tx, ty, now, targetSq, cacheKey)
    local bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = nil, nil, math.huge, math.huge
    local bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore = nil, nil, math.huge, math.huge
    for i = 1, #exits do
        local ex = exits[i]
        local reachable = isOpeningReachable(cacheKey, targetSq, ex)
        local score = math.sqrt(((ex.outX + 0.5) - bx) ^ 2 + ((ex.outY + 0.5) - by) ^ 2)
            + math.sqrt((tx - (ex.inX + 0.5)) ^ 2 + (ty - (ex.inY + 0.5)) ^ 2)
        if ex.kind == "door" and Internal.IsDoorUsable(record, ex, now, body, true) then
            bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = considerOpening(
                bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore, ex, score, reachable)
        elseif ex.kind == "window" and ex.inStandable ~= false
            and Internal.IsWindowUsable(record, ex, now)
        then
            if Resolver.IsWindowPassableBrokenOrOpen
                and Resolver.IsWindowPassableBrokenOrOpen(ex.object)
            then
                bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = considerOpening(
                    bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore,
                    ex, score + BROKEN_OR_OPEN_WINDOW_PENALTY, reachable)
            elseif bestPreferred == nil then
                bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore = considerOpening(
                    bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore, ex, score, reachable)
            end
        end
    end
    return bestPreferred or bestIntactWin or fallbackPreferred or fallbackIntactWin
end

function Internal.SelectBestExit(record, exits, bx, by, tx, ty, now, bodySq, cacheKey)
    local dx, dy = tx - bx, ty - by
    local len = math.sqrt((dx * dx) + (dy * dy))
    local dirX, dirY = len > 0.001 and (dx / len) or 0, len > 0.001 and (dy / len) or 0
    local bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = nil, nil, math.huge, math.huge
    local bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore = nil, nil, math.huge, math.huge
    for i = 1, #exits do
        local ex = exits[i]
        local reachable = isOpeningReachable(cacheKey, bodySq, ex)
        local exDx, exDy = (ex.outX + 0.5) - bx, (ex.outY + 0.5) - by
        local exDist = math.sqrt((exDx * exDx) + (exDy * exDy))
        local dot = (len > 0.001 and exDist > 0.001) and ((exDx / exDist) * dirX + (exDy / exDist) * dirY) or 0
        -- Cap direction bias on doors so a usable door in the same room/building
        -- reliably beats a broken/open window facing the goal unless the door is
        -- genuinely far away (> 18 tiles) or blocked.
        local angleWeight = ex.kind == "door" and 3.0 or 8.0
        local score = exDist + (1 - dot) * angleWeight
        if ex.kind == "door" and Internal.IsDoorUsable(record, ex, now) then
            bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = considerOpening(
                bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore, ex, score, reachable)
        elseif ex.kind == "window" and Internal.IsWindowUsable(record, ex, now) then
            if Resolver.IsWindowPassableBrokenOrOpen
                and Resolver.IsWindowPassableBrokenOrOpen(ex.object)
            then
                bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore = considerOpening(
                    bestPreferred, fallbackPreferred, bestPrefScore, fallbackPrefScore,
                    ex, score + BROKEN_OR_OPEN_WINDOW_PENALTY, reachable)
            elseif bestPreferred == nil then
                bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore = considerOpening(
                    bestIntactWin, fallbackIntactWin, bestIntactScore, fallbackIntactScore, ex, score, reachable)
            end
        end
    end
    return bestPreferred or bestIntactWin or fallbackPreferred or fallbackIntactWin
end

function Resolver.ResetCache()
    perimeterCache = {}
    lastScanTickNow = nil
    coldScansThisTick = 0
    if PNC.BuildingFeatureCache and PNC.BuildingFeatureCache.ResetCache then
        PNC.BuildingFeatureCache.ResetCache()
    end
end
