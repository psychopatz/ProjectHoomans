-- Ground-floor perimeter openings and same-building room-graph reachability.

PNC = PNC or {}
PNC.BuildingFeatureCache = PNC.BuildingFeatureCache or {}

local Cache = PNC.BuildingFeatureCache
local Internal = Cache.Internal

local MAX_DOORS_PER_CACHE = 16
local MAX_WINDOWS_PER_CACHE = 12
local CARDINAL_DX = Internal.CARDINAL_DX
local CARDINAL_DY = Internal.CARDINAL_DY

local function egressRefs()
    local r = PNC.IndoorEgressResolver
    return r, r and r.Internal or nil
end

local function queryPassage(sqA, sqB)
    local _, ei = egressRefs()
    if ei and ei.QueryPassageBetween then return ei.QueryPassageBetween(sqA, sqB) end
    local dq = PNC.TraversalQuery
    return dq and dq.GetPassageBetween and dq.GetPassageBetween(sqA, sqB) or nil, nil
end

local function isIndoor(sq)
    local r = egressRefs()
    if r and r.IsIndoorSquare then return r.IsIndoorSquare(sq) end
    return sq ~= nil and sq.getRoom ~= nil and sq:getRoom() ~= nil
end

local function sameBuilding(sqA, sqB)
    local _, ei = egressRefs()
    if ei and ei.SameBuildingOrRegion then return ei.SameBuildingOrRegion(sqA, sqB) end
    return sqA ~= nil and sqB ~= nil
        and sqA.getBuilding and sqB.getBuilding
        and sqA:getBuilding() ~= nil and sqA:getBuilding() == sqB:getBuilding()
end

local function isExtStandable(sq, forDoor)
    local _, ei = egressRefs()
    if forDoor == true and ei and ei.IsDoorExteriorStandable then
        return ei.IsDoorExteriorStandable(sq)
    end
    if ei and ei.IsExteriorStandable then return ei.IsExteriorStandable(sq) end
    if forDoor == true then
        if not sq then return false end
        if sq.isSolid and sq:isSolid() == true then return false end
        if sq.hasFloor and sq:hasFloor() == false then return false end
        return true
    end
    return Internal.IsStandableSquare(sq)
end

local function addRoomEdge(entry, roomA, roomB)
    if not roomA or not roomB or roomA == roomB then return end
    local adj = entry.roomAdjacency
    adj[roomA] = adj[roomA] or {}
    adj[roomB] = adj[roomB] or {}
    adj[roomA][roomB] = true
    adj[roomB][roomA] = true
end

local function canTraverseInteriorEdge(sqA, sqB)
    local obj, kind = queryPassage(sqA, sqB)
    if kind == "door" and obj then
        if obj.isBarricaded and obj:isBarricaded() == true then return false end
        if obj.isLocked and obj:isLocked() == true then return false end
        return true
    end
    if sqA.isBlockedTo and sqA:isBlockedTo(sqB) == true then return false end
    local dy = math.abs((sqB:getY() or 0) - (sqA:getY() or 0))
    local dx = math.abs((sqB:getX() or 0) - (sqA:getX() or 0))
    local north = dy >= dx
    local wallSq = north and ((sqB:getY() > sqA:getY()) and sqB or sqA)
        or ((sqB:getX() > sqA:getX()) and sqB or sqA)
    return not (wallSq.getWall and wallSq:getWall(north) ~= nil)
end

local function scanSquareNeighbors(cell, bodySq, sq, x, y, rKey, entry, counts)
    local _, ei = egressRefs()
    local inStandable = not (ei and ei.IsInteriorStandable) or ei.IsInteriorStandable(sq) == true
    local openings = entry.openings
    for d = 1, 4 do
        local nx, ny = x + CARDINAL_DX[d], y + CARDINAL_DY[d]
        local nSq = cell:getGridSquare(nx, ny, 0)
        if nSq then
            if not isIndoor(nSq) then
                local obj, kind = queryPassage(sq, nSq)
                if obj and ((kind == "door" and counts.doors < MAX_DOORS_PER_CACHE
                        and isExtStandable(nSq, true))
                    or (kind == "window" and counts.wins < MAX_WINDOWS_PER_CACHE
                        and isExtStandable(nSq, false)))
                then
                    if kind == "door" then counts.doors = counts.doors + 1
                    else counts.wins = counts.wins + 1 end
                    openings[#openings + 1] = {
                        kind = kind, inX = x, inY = y, outX = nx, outY = ny, z = 0,
                        object = obj, inStandable = inStandable, roomKey = rKey,
                    }
                end
            elseif rKey and isIndoor(nSq) and sameBuilding(bodySq, nSq) then
                local nKey = Internal.RoomIdFor(nSq)
                if nKey and nKey ~= rKey and canTraverseInteriorEdge(sq, nSq) then
                    addRoomEdge(entry, rKey, nKey)
                end
            end
        end
    end
end

function Cache.GetOpenings(cell, bodySq, bx, by, cacheKey, now)
    if not cell or not bodySq or cacheKey == nil then return nil, "invalid_args" end
    now = tonumber(now) or Internal.NowMs()
    local existing = Internal.BuildingsByKey[cacheKey]
    if existing and existing.openingsScannedAt ~= nil
        and (now - existing.openingsScannedAt) < Internal.CACHE_TTL_MS
    then
        existing.lastAccess = now
        return existing.openings, nil
    end
    if not Internal.ConsumeColdScan(now) then return nil, "egress_scan_deferred" end

    local entry = Internal.EnsureEntry(cacheKey, bodySq, bx, by, now)
    entry.openings, entry.roomAdjacency = {}, {}
    entry.roomByTile, entry.roomsSeen, entry.roomCount = {}, {}, 0
    entry.openingsScannedAt = now
    entry.rects = Internal.BuildScanRects(bodySq, bx, by)

    local counts = { doors = 0, wins = 0, tiles = 0 }
    local seenTiles = {}
    for ri = 1, #entry.rects do
        local r = entry.rects[ri]
        for x = r.minX, r.maxX do
            for y = r.minY, r.maxY do
                if counts.tiles >= Internal.MAX_SCAN_TILES
                    or (counts.doors >= MAX_DOORS_PER_CACHE and counts.wins >= MAX_WINDOWS_PER_CACHE)
                then
                    break
                end
                local tKey = tostring(x) .. ":" .. tostring(y)
                if not seenTiles[tKey] then
                    seenTiles[tKey] = true
                    counts.tiles = counts.tiles + 1
                    local sq = cell:getGridSquare(x, y, 0)
                    if sq and isIndoor(sq) and sameBuilding(bodySq, sq) then
                        local rKey = Internal.RoomIdFor(sq)
                        if rKey then
                            entry.roomByTile[tKey] = rKey
                            if not entry.roomsSeen[rKey] then
                                entry.roomsSeen[rKey] = true
                                entry.roomCount = entry.roomCount + 1
                            end
                        end
                        scanSquareNeighbors(cell, bodySq, sq, x, y, rKey, entry, counts)
                    end
                end
            end
        end
    end
    return entry.openings, nil
end

function Cache.IsRoomReachable(cacheKey, fromSq, targetX, targetY)
    local entry = cacheKey ~= nil and Internal.BuildingsByKey[cacheKey] or nil
    if not entry or (entry.roomCount or 0) <= 1 or not fromSq then return true end
    local startRoom = Internal.RoomIdFor(fromSq)
    local targetRoom = entry.roomByTile[tostring(math.floor(targetX)) .. ":" .. tostring(math.floor(targetY))]
    if not startRoom or not targetRoom or startRoom == targetRoom then return true end
    local adj = entry.roomAdjacency
    if not adj[startRoom] then return false end
    local queue, visited, head = { startRoom }, { [startRoom] = true }, 1
    while head <= #queue and head <= 64 do
        local curr = queue[head]
        head = head + 1
        local nbrs = adj[curr]
        if nbrs then
            if nbrs[targetRoom] then return true end
            for nRoom, _ in pairs(nbrs) do
                if not visited[nRoom] then
                    visited[nRoom] = true
                    queue[#queue + 1] = nRoom
                end
            end
        end
    end
    return false
end
