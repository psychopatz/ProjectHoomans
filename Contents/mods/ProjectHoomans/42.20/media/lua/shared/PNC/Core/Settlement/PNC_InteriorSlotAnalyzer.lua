-- Shared 2-pass BFS interior slot ranker for PC_GridRegion zones (Base Zones
-- and Room Zones). Ranks walkable tiles by openness (distance from walls,
-- furniture, and zone perimeter edges) so colonists spread naturally inside
-- rooms instead of clustering robotically along the zone boundary or doorway.

PNC = PNC or {}
PNC.InteriorSlotAnalyzer = PNC.InteriorSlotAnalyzer or {}

local Analyzer = PNC.InteriorSlotAnalyzer
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

Analyzer.MAX_SLOTS = 24
Analyzer.MAX_SCAN_TILES = 600
Analyzer.CACHE_TTL_MS = 60000
Analyzer.MAX_CACHE_ENTRIES = 32
Analyzer.MIN_SLOT_SPACING_SQ = 2.25 -- ~1.5 tiles between preferred slots

local cache = {}
local cacheCount = 0

local NEIGHBORS = {
    { 0, -1 }, { 0, 1 }, { 1, 0 }, { -1, 0 },
}

local function nowMs()
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function tileKey(x, y, z)
    return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
end

local function isSquareIndoor(square)
    if not square then return nil end
    if square.getRoom and square:getRoom() ~= nil then return true end
    if square.isOutside then return square:isOutside() == false end
    return nil
end

local function isSquareWalkable(cell, x, y, z)
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, nil -- unloaded / headless test
    end
    local square = cell:getGridSquare(x, y, z)
    if not square then return nil, nil end
    local indoor = isSquareIndoor(square)
    local pathService = PNC.PathService
    if pathService and type(pathService.IsSquareWalkable) == "function" then
        return pathService.IsSquareWalkable(x, y, z) == true, indoor
    end
    if square.hasFloor and square:hasFloor() ~= true then return false, indoor end
    if square.isSolid and square:isSolid() == true then return false, indoor end
    if square.isSolidTrans and square:isSolidTrans() == true then return false, indoor end
    if square.isFree and square:isFree(false) ~= true then return false, indoor end
    return true, indoor
end

local function collectRegionTiles(region, cell, targetZ)
    local normalized = GridRegion.normalize(region)
    local tiles = {}
    local tileMap = {}
    local regionMap = {}
    local scanned = 0
    local zKeys = {}
    for z, _ in pairs(normalized.levels or {}) do
        zKeys[#zKeys + 1] = tonumber(z) or 0
    end
    PCUtil.sort(zKeys)
    for zi = 1, #zKeys do
        local z = zKeys[zi]
        if targetZ == nil or z == targetZ then
            local level = normalized.levels[z] or normalized.levels[tostring(z)]
            local yKeys = {}
            for y, _ in pairs(level and level.rows or {}) do
                yKeys[#yKeys + 1] = tonumber(y) or 0
            end
            PCUtil.sort(yKeys)
            for yi = 1, #yKeys do
                local y = yKeys[yi]
                local spans = level.rows[y] or level.rows[tostring(y)] or {}
                for si = 1, #spans, 2 do
                    local first = tonumber(spans[si]) or 0
                    local last = tonumber(spans[si + 1]) or first
                    for x = first, last do
                        scanned = scanned + 1
                        if scanned > Analyzer.MAX_SCAN_TILES then break end
                        local key = tileKey(x, y, z)
                        regionMap[key] = true
                        local walkable, indoor = isSquareWalkable(cell, x, y, z)
                        if walkable ~= false then
                            local idx = #tiles + 1
                            tiles[idx] = {
                                x = x, y = y, z = z,
                                knownWalkable = walkable == true,
                                isIndoor = indoor == true,
                                indoorKnown = indoor ~= nil,
                                openness = 0,
                                key = key,
                            }
                            tileMap[key] = idx
                        end
                    end
                    if scanned > Analyzer.MAX_SCAN_TILES then break end
                end
                if scanned > Analyzer.MAX_SCAN_TILES then break end
            end
        end
        if scanned > Analyzer.MAX_SCAN_TILES then break end
    end
    return tiles, tileMap, regionMap
end

-- Compute BFS distance from any non-walkable / outside-region boundary tile.
-- Higher openness means deeper inside the walkable floor away from walls,
-- shelves, and zone perimeter edges.
local function computeOpenness(tiles, tileMap)
    local queue = {}
    local qHead = 1
    local qTail = 0
    for i = 1, #tiles do
        local t = tiles[i]
        local isBoundary = false
        for n = 1, 4 do
            local nk = tileKey(t.x + NEIGHBORS[n][1], t.y + NEIGHBORS[n][2], t.z)
            if not tileMap[nk] then
                isBoundary = true
                break
            end
        end
        if isBoundary then
            t.openness = 1
            qTail = qTail + 1
            queue[qTail] = i
        else
            t.openness = 0
        end
    end
    while qHead <= qTail do
        local idx = queue[qHead]
        qHead = qHead + 1
        local t = tiles[idx]
        local nextDepth = t.openness + 1
        for n = 1, 4 do
            local nk = tileKey(t.x + NEIGHBORS[n][1], t.y + NEIGHBORS[n][2], t.z)
            local nIdx = tileMap[nk]
            if nIdx and tiles[nIdx].openness == 0 then
                tiles[nIdx].openness = nextDepth
                qTail = qTail + 1
                queue[qTail] = nIdx
            end
        end
    end
end

local sortCenterX, sortCenterY = 0, 0
local function compareSlotTiles(a, b)
    if a.knownWalkable ~= b.knownWalkable then
        return a.knownWalkable == true
    end
    if a.isIndoor ~= b.isIndoor then
        return a.isIndoor == true
    end
    if a.openness ~= b.openness then
        return a.openness > b.openness
    end
    local da = (a.x - sortCenterX) * (a.x - sortCenterX) + (a.y - sortCenterY) * (a.y - sortCenterY)
    local db = (b.x - sortCenterX) * (b.x - sortCenterX) + (b.y - sortCenterY) * (b.y - sortCenterY)
    if da ~= db then return da < db end
    if a.z ~= b.z then return a.z < b.z end
    if a.y ~= b.y then return a.y < b.y end
    return a.x < b.x
end

local function selectSpacedSlots(tiles, maxSlots)
    if #tiles == 0 then return {} end
    local sumX, sumY = 0, 0
    for i = 1, #tiles do
        sumX = sumX + tiles[i].x
        sumY = sumY + tiles[i].y
    end
    sortCenterX = sumX / #tiles
    sortCenterY = sumY / #tiles

    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(tiles, compareSlotTiles)
    else
        table.sort(tiles, compareSlotTiles)
    end

    local selected = {}
    local pickedIdx = {}
    local minSq = Analyzer.MIN_SLOT_SPACING_SQ
    for i = 1, #tiles do
        if #selected >= maxSlots then break end
        local t = tiles[i]
        local tooClose = false
        for s = 1, #selected do
            local dx = t.x - selected[s].tileX
            local dy = t.y - selected[s].tileY
            if t.z == selected[s].z and (dx * dx + dy * dy) < minSq then
                tooClose = true
                break
            end
        end
        if not tooClose then
            pickedIdx[i] = true
            selected[#selected + 1] = {
                x = t.x + 0.5,
                y = t.y + 0.5,
                z = t.z,
                tileX = t.x,
                tileY = t.y,
                openness = t.openness,
            }
        end
    end
    -- Fill remaining capacity if the room is small and tight.
    if #selected < maxSlots then
        for i = 1, #tiles do
            if #selected >= maxSlots then break end
            if not pickedIdx[i] then
                local t = tiles[i]
                selected[#selected + 1] = {
                    x = t.x + 0.5,
                    y = t.y + 0.5,
                    z = t.z,
                    tileX = t.x,
                    tileY = t.y,
                    openness = t.openness,
                }
            end
        end
    end
    return selected
end

function Analyzer.AnalyzeRegion(region, options)
    if not region or GridRegion.countTiles(region) <= 0 then return {} end
    options = type(options) == "table" and options or {}
    local cacheKey = options.cacheKey and tostring(options.cacheKey) or nil
    local revision = tonumber(options.revision) or 0
    local at = nowMs()
    if cacheKey and options.force ~= true then
        local entry = cache[cacheKey]
        if entry and entry.revision == revision
            and (at - entry.at) < Analyzer.CACHE_TTL_MS
        then
            return entry.slots
        end
    end
    local cell = options.cell or (type(getCell) == "function" and getCell() or nil)
    local tiles, tileMap = collectRegionTiles(region, cell, options.z)
    computeOpenness(tiles, tileMap)
    local maxSlots = math.max(1, tonumber(options.maxSlots) or Analyzer.MAX_SLOTS)
    local slots = selectSpacedSlots(tiles, maxSlots)
    if cacheKey then
        if cacheCount >= Analyzer.MAX_CACHE_ENTRIES then
            cache = {}
            cacheCount = 0
        end
        if not cache[cacheKey] then cacheCount = cacheCount + 1 end
        cache[cacheKey] = { revision = revision, at = at, slots = slots }
    end
    return slots
end

local function hashNpcId(npcId)
    local text = tostring(npcId or "npc")
    local h = 0
    for i = 1, #text do
        h = (h * 31 + (string.byte(text, i) or 0)) % 2147483647
    end
    return h
end

function Analyzer.PickSlotForNPC(region, npcId, options)
    local slots = Analyzer.AnalyzeRegion(region, options)
    if #slots == 0 then return nil end
    local idx = (hashNpcId(npcId) % #slots) + 1
    return slots[idx], slots
end

-- Classifies whether a Base Zone is open_air, partial_shelter, or enclosed_indoor.
-- Accounts for imperfect rectangles that catch porch/yard tiles alongside indoor rooms.
function Analyzer.AnalyzeShelter(region, options)
    options = type(options) == "table" and options or {}
    if not region or GridRegion.countTiles(region) <= 0 then
        return { state = "unknown", indoorTiles = 0, outdoorTiles = 0, totalWalkable = 0, indoorRatio = 0 }
    end
    local cell = options.cell or (type(getCell) == "function" and getCell() or nil)
    if not cell or type(cell.getGridSquare) ~= "function" then
        return { state = "unknown", indoorTiles = 0, outdoorTiles = 0, totalWalkable = 0, indoorRatio = 0 }
    end
    local normalized = GridRegion.normalize(region)
    local indoor, outdoor, scanned = 0, 0, 0
    for z, level in pairs(normalized.levels or {}) do
        local zn = tonumber(z) or 0
        if options.z == nil or zn == options.z then
            for y, spans in pairs(level.rows or {}) do
                local yn = tonumber(y) or 0
                for si = 1, #(spans or {}), 2 do
                    local first = tonumber(spans[si]) or 0
                    local last = tonumber(spans[si + 1]) or first
                    for x = first, last do
                        scanned = scanned + 1
                        if scanned > Analyzer.MAX_SCAN_TILES then break end
                        local sq = cell:getGridSquare(x, yn, zn)
                        if sq then
                            local ind = isSquareIndoor(sq)
                            if ind == true then
                                indoor = indoor + 1
                            elseif ind == false then
                                outdoor = outdoor + 1
                            end
                        end
                    end
                    if scanned > Analyzer.MAX_SCAN_TILES then break end
                end
                if scanned > Analyzer.MAX_SCAN_TILES then break end
            end
        end
        if scanned > Analyzer.MAX_SCAN_TILES then break end
    end
    local total = indoor + outdoor
    if total == 0 then
        return { state = "unknown", indoorTiles = 0, outdoorTiles = 0, totalWalkable = 0, indoorRatio = 0 }
    end
    local ratio = indoor / total
    local state
    if indoor == 0 or ratio < 0.10 then
        state = "open_air"
    elseif ratio < 0.60 then
        state = "partial_shelter"
    else
        state = "enclosed_indoor"
    end
    return {
        state = state,
        indoorTiles = indoor,
        outdoorTiles = outdoor,
        totalWalkable = total,
        indoorRatio = ratio,
    }
end

function Analyzer.Invalidate(cacheKey)
    if cacheKey == nil then
        cache = {}
        cacheCount = 0
        return
    end
    if cache[tostring(cacheKey)] then
        cache[tostring(cacheKey)] = nil
        cacheCount = math.max(0, cacheCount - 1)
    end
end

return Analyzer
