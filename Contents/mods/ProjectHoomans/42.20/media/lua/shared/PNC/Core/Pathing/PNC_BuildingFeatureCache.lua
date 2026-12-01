-- Shared per-building static topology and lazy amenity cache (SP/MP identical).
-- Submodules own ground-floor openings/reachability and lazy amenity extraction.

PNC = PNC or {}
PNC.BuildingFeatureCache = PNC.BuildingFeatureCache or {}
PNC.BuildingFeatureCache.Internal = PNC.BuildingFeatureCache.Internal or {}

local Cache = PNC.BuildingFeatureCache
local Internal = Cache.Internal

Internal.CACHE_TTL_MS = 90000
Internal.MAX_BUILDINGS = 64
Internal.MAX_COLD_SCANS_PER_TICK = 2
Internal.MAX_SCAN_HALF_SPAN = 18
Internal.MAX_SCAN_TILES = 1600
Internal.CARDINAL_DX = { 1, -1, 0, 0 }
Internal.CARDINAL_DY = { 0, 0, 1, -1 }
Internal.BuildingsByKey = {}

local buildingCount = 0
local lastScanTickNow = nil
local coldScansThisTick = 0

function Internal.NowMs()
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function evictOldest()
    local oldestKey, oldestAt = nil, math.huge
    for k, entry in pairs(Internal.BuildingsByKey) do
        local at = tonumber(entry and entry.lastAccess) or 0
        if at < oldestAt then
            oldestAt = at
            oldestKey = k
        end
    end
    if oldestKey ~= nil then
        Internal.BuildingsByKey[oldestKey] = nil
        buildingCount = math.max(0, buildingCount - 1)
    end
end

function Internal.RoomIdFor(sq)
    if not sq then return nil end
    local room = sq.getRoom and sq:getRoom() or nil
    if not room then return nil end
    if room.getID then return tostring(room:getID()) end
    local def = room.getRoomDef and room:getRoomDef() or nil
    if def and def.getID then return tostring(def:getID()) end
    return tostring(room)
end

function Internal.IsStandableSquare(sq)
    if not sq then return false end
    if sq.isSolid and sq:isSolid() == true then return false end
    if sq.isSolidTrans and sq:isSolidTrans() == true then return false end
    if sq.hasFloor and sq:hasFloor() == false then return false end
    if sq.isFree and sq:isFree(false) == false then return false end
    return true
end

function Internal.BuildScanRects(bodySq, bx, by)
    local rects = {}
    local building = bodySq and bodySq.getBuilding and bodySq:getBuilding() or nil
    local def = building and building.getDef and building:getDef() or nil
    if def and def.getRooms then
        local rooms = def:getRooms()
        if rooms and rooms.size and rooms.get then
            for i = 0, rooms:size() - 1 do
                local rdef = rooms:get(i)
                local rRects = rdef and rdef.getRects and rdef:getRects() or nil
                if rRects and rRects.size and rRects.get then
                    for ri = 0, rRects:size() - 1 do
                        local r = rRects:get(ri)
                        if r and r.getX and r.getY and r.getW and r.getH then
                            local x1 = math.floor(tonumber(r:getX()) or bx)
                            local y1 = math.floor(tonumber(r:getY()) or by)
                            local w = math.max(1, math.floor(tonumber(r:getW()) or 1))
                            local h = math.max(1, math.floor(tonumber(r:getH()) or 1))
                            rects[#rects + 1] = {
                                minX = math.max(bx - 24, x1),
                                maxX = math.min(bx + 24, x1 + w - 1),
                                minY = math.max(by - 24, y1),
                                maxY = math.min(by + 24, y1 + h - 1),
                            }
                        end
                    end
                end
            end
        end
    end
    if #rects > 0 then
        return rects
    end
    if def and def.getX and def.getX2 and def.getY and def.getY2 then
        rects[1] = {
            minX = math.max(bx - 20, math.floor(tonumber(def:getX()) or bx)),
            maxX = math.min(bx + 20, math.floor(tonumber(def:getX2()) or bx)),
            minY = math.max(by - 20, math.floor(tonumber(def:getY()) or by)),
            maxY = math.min(by + 20, math.floor(tonumber(def:getY2()) or by)),
        }
        return rects
    end
    local span = Internal.MAX_SCAN_HALF_SPAN
    rects[1] = { minX = bx - span, maxX = bx + span, minY = by - span, maxY = by + span }
    return rects
end

function Internal.EnsureEntry(cacheKey, bodySq, bx, by, now)
    local entry = Internal.BuildingsByKey[cacheKey]
    if not entry then
        if buildingCount >= Internal.MAX_BUILDINGS then
            evictOldest()
        end
        entry = {
            key = cacheKey,
            openings = {},
            roomAdjacency = {},
            roomByTile = {},
            roomsSeen = {},
            roomCount = 0,
            rects = Internal.BuildScanRects(bodySq, bx, by),
            lastAccess = now,
        }
        Internal.BuildingsByKey[cacheKey] = entry
        buildingCount = buildingCount + 1
    else
        entry.lastAccess = now
        if not entry.rects then
            entry.rects = Internal.BuildScanRects(bodySq, bx, by)
        end
    end
    return entry
end

function Internal.ConsumeColdScan(now)
    if lastScanTickNow ~= now then
        lastScanTickNow = now
        coldScansThisTick = 0
    end
    if coldScansThisTick >= Internal.MAX_COLD_SCANS_PER_TICK then
        return false
    end
    coldScansThisTick = coldScansThisTick + 1
    return true
end

function Cache.Invalidate(cacheKey)
    if cacheKey ~= nil and Internal.BuildingsByKey[cacheKey] ~= nil then
        Internal.BuildingsByKey[cacheKey] = nil
        buildingCount = math.max(0, buildingCount - 1)
    end
end

function Cache.InvalidateAt(x, y, z, cell)
    local ix = math.floor(tonumber(x) or 0)
    local iy = math.floor(tonumber(y) or 0)
    local iz = math.floor(tonumber(z) or 0)
    if cell and cell.getGridSquare then
        local sq = cell:getGridSquare(ix, iy, iz)
        local egressInt = PNC.IndoorEgressResolver and PNC.IndoorEgressResolver.Internal
        local key = sq and egressInt and egressInt.EnclosureKeyFor and egressInt.EnclosureKeyFor(sq)
        if key then Cache.Invalidate(key) end
    end
    for key, entry in pairs(Internal.BuildingsByKey) do
        for i = 1, #(entry.rects or {}) do
            local r = entry.rects[i]
            if ix >= r.minX and ix <= r.maxX and iy >= r.minY and iy <= r.maxY then
                Cache.Invalidate(key)
                break
            end
        end
    end
end

function Cache.ResetCache()
    Internal.BuildingsByKey = {}
    buildingCount = 0
    lastScanTickNow = nil
    coldScansThisTick = 0
end

require "PNC/Core/Pathing/PNC_BuildingFeatureCache/PNC_BuildingFeatureCache_Openings"
require "PNC/Core/Pathing/PNC_BuildingFeatureCache/PNC_BuildingFeatureCache_Amenities"
