-- Lazy per-building, per-floor amenity index (seats, beds, water) stored as plain structs only.

PNC = PNC or {}
PNC.BuildingFeatureCache = PNC.BuildingFeatureCache or {}

local Cache = PNC.BuildingFeatureCache
local Internal = Cache.Internal

local MAX_AMENITIES_PER_KIND = 24
local CARDINAL_DX = Internal.CARDINAL_DX
local CARDINAL_DY = Internal.CARDINAL_DY
local FACING_DELTA = {
    N = { 0, -1 },
    S = { 0, 1 },
    E = { 1, 0 },
    W = { -1, 0 },
}

local function readProp(props, key)
    if not props then return nil end
    if props.Val then
        local v = props:Val(key)
        if v ~= nil and v ~= "" then return v end
    end
    if props.get then
        local v = props:get(key)
        if v ~= nil and v ~= "" then return v end
    end
    if props.Is and props:Is(key) == true then return true end
    if props.has and props:has(key) == true then return true end
    return nil
end

local function isSeatingManagerSeat(obj)
    if not SeatingManager or type(SeatingManager.getInstance) ~= "function" then
        return false
    end
    local mgr = SeatingManager.getInstance()
    if not mgr or type(mgr.getTilePositionCount) ~= "function" then
        return false
    end
    return (tonumber(mgr:getTilePositionCount(obj)) or 0) > 0
end

local function classifyObject(obj, props)
    local squareRules = PsychopatzCore and PsychopatzCore.World and PsychopatzCore.World.SquareRules
    if squareRules and squareRules.ClassifySleepSurface then
        local surface = squareRules.ClassifySleepSurface(obj)
        if surface == "bed" then return "bed", tostring(readProp(props, "BedType") or "averageBed") end
        if surface == "sofa" then return "seat", nil end
    end
    local bedType = readProp(props, "BedType")
    if (obj.isBed and obj:isBed() == true) or bedType ~= nil then
        return "bed", tostring(bedType or "averageBed")
    end
    if (obj.isWaterSource and obj:isWaterSource() == true)
        or (obj.getUsesExternalWaterSource and obj:getUsesExternalWaterSource() == true)
        or readProp(props, "waterPiped") ~= nil
        or readProp(props, "waterAmount") ~= nil
        or readProp(props, "water") ~= nil
    then
        return "water", nil
    end
    if readProp(props, "CanSit") ~= nil or isSeatingManagerSeat(obj) then
        return "seat", nil
    end
    return nil, nil
end

local function resolveApproach(cell, x, y, z, facing)
    local delta = facing and FACING_DELTA[facing] or nil
    if delta then
        local sq = cell:getGridSquare(x + delta[1], y + delta[2], z)
        if Internal.IsStandableSquare(sq) then
            return x + delta[1] + 0.5, y + delta[2] + 0.5
        end
    end
    for d = 1, 4 do
        local nx, ny = x + CARDINAL_DX[d], y + CARDINAL_DY[d]
        local sq = cell:getGridSquare(nx, ny, z)
        if Internal.IsStandableSquare(sq) then
            return nx + 0.5, ny + 0.5
        end
    end
    return x + 0.5, y + 0.5
end

function Cache.GetAmenities(cell, sq, cacheKey, now, floorZ)
    if not cell or not sq or cacheKey == nil then return nil end
    now = tonumber(now) or Internal.NowMs()
    local bx = sq.getX and math.floor(sq:getX()) or 0
    local by = sq.getY and math.floor(sq:getY()) or 0
    local z = math.floor(tonumber(floorZ) or (sq.getZ and sq:getZ()) or 0)
    local entry = Internal.EnsureEntry(cacheKey, sq, bx, by, now)
    entry.amenitiesByZ = entry.amenitiesByZ or {}
    local floorBucket = entry.amenitiesByZ[z]
    if floorBucket and floorBucket.scannedAt ~= nil
        and (now - floorBucket.scannedAt) < Internal.CACHE_TTL_MS
    then
        return floorBucket
    end
    local amenities = { seats = {}, beds = {}, water = {}, scannedAt = now }
    local seenTiles, visited = {}, 0
    for ri = 1, #entry.rects do
        local r = entry.rects[ri]
        for x = r.minX, r.maxX do
            for y = r.minY, r.maxY do
                if visited >= Internal.MAX_SCAN_TILES then break end
                local tKey = tostring(x) .. ":" .. tostring(y)
                if not seenTiles[tKey] then
                    seenTiles[tKey] = true
                    visited = visited + 1
                    local gsq = cell:getGridSquare(x, y, z)
                    local objs = gsq and gsq.getObjects and gsq:getObjects() or nil
                    if objs then
                        local count = objs.size and objs:size() or #objs
                        local offset = objs.size and 0 or 1
                        for oi = 0, count - 1 do
                            local obj = objs.get and objs:get(oi) or objs[oi + offset]
                            local props = obj and obj.getProperties and obj:getProperties() or nil
                            local kind, bedType
                            if obj then kind, bedType = classifyObject(obj, props) end
                            if kind then
                                local bucket = kind == "seat" and amenities.seats
                                    or (kind == "bed" and amenities.beds or amenities.water)
                                if #bucket < MAX_AMENITIES_PER_KIND then
                                    local facing = readProp(props, "Facing")
                                    facing = type(facing) == "string" and string.upper(facing) or nil
                                    local ax, ay = resolveApproach(cell, x, y, z, facing)
                                    bucket[#bucket + 1] = {
                                        kind = kind,
                                        x = x + 0.5, y = y + 0.5, z = z,
                                        approachX = ax, approachY = ay,
                                        facing = facing, bedType = bedType,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    entry.amenitiesByZ[z] = amenities
    return amenities
end

function Cache.FindNearestAmenity(cell, sq, kind, fromX, fromY, now, floorZ)
    local egressInt = PNC.IndoorEgressResolver and PNC.IndoorEgressResolver.Internal
    local cacheKey = egressInt and egressInt.EnclosureKeyFor and egressInt.EnclosureKeyFor(sq)
        or (sq and ("xy:" .. tostring(math.floor(sq:getX())) .. ":" .. tostring(math.floor(sq:getY()))))
    local amenities = Cache.GetAmenities(cell, sq, cacheKey, now, floorZ)
    if not amenities then return nil end
    local list = kind == "seat" and amenities.seats
        or (kind == "bed" and amenities.beds or (kind == "water" and amenities.water or nil))
    if not list then return nil end
    local best, bestDistSq = nil, math.huge
    for i = 1, #list do
        local item = list[i]
        local dx, dy = item.approachX - fromX, item.approachY - fromY
        local dSq = (dx * dx) + (dy * dy)
        if dSq < bestDistSq then
            bestDistSq = dSq
            best = item
        end
    end
    return best
end
