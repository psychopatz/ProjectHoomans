-- Staggered, CPU-budgeted, zero-ModData spatial scanner for opportunistic looting.
-- Prevents NPCs from fighting over the same target (transient claim table) and
-- skips already-empty containers (transient cache).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Scavenge/PNC_WorldLoot_Policy"

PNC = PNC or {}
PNC.WorldLoot = PNC.WorldLoot or {}

local WorldLoot = PNC.WorldLoot

local DEFAULT_SCAN_RADIUS = 5
local DEFAULT_SCAN_COOLDOWN_MS = 15000
local DEFAULT_CLAIM_TTL_MS = 12000
local EMPTY_CONTAINER_TTL_MS = 60000
local MAX_SCANS_PER_TICK = 1
local MAX_CONTAINER_FILLS_PER_SCAN = 0
local MAX_TILES_PER_SCAN = 16
local MAX_SCAN_TIME_MS = 2

local function wallClockMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end
local DEFAULT_ROOT_CAPACITY = 10.0
local MAX_AI_LOOT_ITEMS = 12

-- Transient runtime state (never persisted to ModData)
local claimedTargets = {}
local emptyContainers = {}
local lastScanByNpc = {}
local tickScanState = { stamp = -1, count = 0 }

local function clearTable(t)
    for k in pairs(t) do t[k] = nil end
end

function WorldLoot.ResetScannerRuntime()
    clearTable(claimedTargets)
    clearTable(emptyContainers)
    clearTable(lastScanByNpc)
    tickScanState.stamp = -1
    tickScanState.count = 0
end

local function readMethod(obj, method)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj)
    if not ok then return nil end
    return val
end

local function itemWeight(item)
    local w = tonumber(readMethod(item, "getActualWeight")
        or readMethod(item, "getWeight")
        or (type(item) == "table" and (item.actualWeight or item.weight)))
    return math.max(0.05, w or 0.5)
end

local function itemFullType(item)
    return tostring(readMethod(item, "getFullType")
        or (type(item) == "table" and item.fullType) or "")
end

-- Computes remaining carry weight & slot headroom from unified PNC.Inventory + backpack.
-- Uses O(1) cached weights maintained by PNC.Inventory.RebuildCaches when present
-- (accounts for worn encumbrance and backpack weight reduction), falling back to a
-- direct item sum only for lightweight test mocks without cached fields.
function WorldLoot.GetRemainingCapacity(record)
    if type(record) ~= "table" then return 0, 0 end
    local inv = type(record.inventory) == "table" and record.inventory or nil
    local isColonist = record.recruited == true or record.ownerId ~= nil or record.ownerKey ~= nil

    if inv and inv.remainingWeight ~= nil then
        local itemCount = tonumber(inv.itemCount) or 0
        if not isColonist and itemCount >= MAX_AI_LOOT_ITEMS then
            return 0, itemCount
        end
        local rootRem = math.max(0, tonumber(inv.remainingWeight) or 0)
        local bagCap = math.max(0, tonumber(inv.equippedBagCapacity) or 0)
        local bagUsed = math.max(0, tonumber(inv.equippedBagUsedWeight) or 0)
        local bagRem = math.max(0, bagCap - bagUsed)
        return rootRem + bagRem, itemCount
    end

    local maxWeight = DEFAULT_ROOT_CAPACITY
    local usedWeight = 0
    local itemCount = 0

    if inv then
        if tonumber(inv.rootMaxWeight) and tonumber(inv.rootMaxWeight) > 0 then
            maxWeight = tonumber(inv.rootMaxWeight)
        end
        if type(inv.containers) == "table" then
            local totalCap = 0
            for _, c in pairs(inv.containers) do
                if type(c) == "table" and tonumber(c.maxWeight) and tonumber(c.maxWeight) > 0 then
                    totalCap = totalCap + tonumber(c.maxWeight)
                end
            end
            if totalCap > 0 then maxWeight = totalCap end
        end
        if type(inv.items) == "table" then
            for _, it in pairs(inv.items) do
                if type(it) == "table" then
                    itemCount = itemCount + 1
                    usedWeight = usedWeight + math.max(0.05, tonumber(it.weight) or 0.5)
                end
            end
        end
    end

    -- Include equipped backpack capacity if not already accounted for in inv.containers
    local back = record.equipment and record.equipment.back or nil
    if type(back) == "table" and tonumber(back.capacity) and tonumber(back.capacity) > 0 then
        if not (inv and inv.containers and inv.containers.back) then
            maxWeight = maxWeight + tonumber(back.capacity)
        end
    end

    if not isColonist and itemCount >= MAX_AI_LOOT_ITEMS then
        return 0, itemCount
    end
    return math.max(0, maxWeight - usedWeight), itemCount
end

-- Finds the best nearby live following squadmate with free carry space (>= minWeight)
-- to take over looting when `sourceRecord` runs out of inventory space.
-- Single O(N) pass over registry using O(1) GetRemainingCapacity.
function WorldLoot.FindBestSquadDelegate(sourceRecord, targetX, targetY, targetZ, minWeight, opts)
    if type(sourceRecord) ~= "table" then return nil, 0 end
    local registry = PNC.Registry
    if not registry or type(registry.ForEach) ~= "function" then return nil, 0 end
    opts = type(opts) == "table" and opts or {}
    local srcId = tostring(sourceRecord.id or "")
    local srcOrder = type(sourceRecord.orderSpec) == "table" and sourceRecord.orderSpec or nil
    local srcOwnerUser = tostring(sourceRecord.ownerUsername or (srcOrder and srcOrder.ownerUsername) or "")
    local srcOwnerOnline = tonumber(sourceRecord.ownerOnlineID or (srcOrder and srcOrder.ownerOnlineID))
    local followKind = tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
    local tx = tonumber(targetX) or tonumber(sourceRecord.x) or 0
    local ty = tonumber(targetY) or tonumber(sourceRecord.y) or 0
    local maxDistSq = (tonumber(opts.maxDist) or 24) ^ 2
    local requiredCap = math.max(0.15, tonumber(minWeight) or 0.15)
    local orderId = opts.orderId

    local bestRec = nil
    local bestCap = 0

    registry.ForEach(function(rec)
        if type(rec) ~= "table" or rec.alive == false then return end
        local id = tostring(rec.id or "")
        if id == "" or id == srcId then return end
        if rec.presenceState ~= nil and rec.presenceState ~= liveState then return end

        local order = type(rec.orderSpec) == "table" and rec.orderSpec or nil
        if not order or tostring(order.kind or "") ~= followKind then return end

        local sameOwner = false
        local candOnline = tonumber(rec.ownerOnlineID or order.ownerOnlineID)
        local candUser = tostring(rec.ownerUsername or order.ownerUsername or "")
        if srcOwnerOnline ~= nil and candOnline ~= nil then
            sameOwner = (candOnline == srcOwnerOnline)
        elseif srcOwnerUser ~= "" and candUser ~= "" then
            sameOwner = (candUser == srcOwnerUser)
        elseif sourceRecord.recruited == true and rec.recruited == true then
            sameOwner = true
        end
        if not sameOwner then return end

        local rt = type(rec.runtime) == "table" and rec.runtime or nil
        if rt then
            if rt.inCombat == true or rt.suicideState ~= nil or rt.incapacitated == true or rt.medicalCare ~= nil then
                return
            end
            if rt.lootTarget ~= nil then return end
            if orderId and type(rt.lootContainerOrder) == "table" and rt.lootContainerOrder.orderId == orderId then
                return
            end
        end

        local dx = (tonumber(rec.x) or 0) - tx
        local dy = (tonumber(rec.y) or 0) - ty
        if (dx * dx + dy * dy) > maxDistSq then return end

        local cap = WorldLoot.GetRemainingCapacity(rec)
        if cap >= requiredCap and cap > bestCap then
            bestCap = cap
            bestRec = rec
        end
    end)

    return bestRec, bestCap
end

function WorldLoot.IsTargetClaimedByOther(targetKey, npcId, nowMs)
    local entry = claimedTargets[targetKey]
    if not entry then return false end
    if (tonumber(nowMs) or 0) >= (tonumber(entry.expiresAt) or 0) then
        claimedTargets[targetKey] = nil
        return false
    end
    return tostring(entry.npcId) ~= tostring(npcId)
end

function WorldLoot.ClaimTarget(targetKey, npcId, nowMs, ttlMs)
    if not targetKey or not npcId then return false end
    if WorldLoot.IsTargetClaimedByOther(targetKey, npcId, nowMs) then
        return false
    end
    claimedTargets[targetKey] = {
        npcId = tostring(npcId),
        expiresAt = (tonumber(nowMs) or 0) + (tonumber(ttlMs) or DEFAULT_CLAIM_TTL_MS),
    }
    return true
end

function WorldLoot.ReleaseClaim(targetKey, npcId)
    local entry = claimedTargets[targetKey]
    if entry and (npcId == nil or tostring(entry.npcId) == tostring(npcId)) then
        claimedTargets[targetKey] = nil
    end
end

local function iterateJavaList(list, fn)
    if not list then return end
    if type(list) == "table" then
        for i = 1, #list do
            if fn(list[i], i) == true then return end
        end
        return
    end
    local size = readMethod(list, "size")
    if type(size) == "number" and size > 0 then
        for i = 0, size - 1 do
            local ok, elem = pcall(list.get, list, i)
            if ok and elem and fn(elem, i + 1) == true then return end
        end
    end
end

local function ensureContainerExplored(cont, ownerPlayer, fillBudget)
    if not cont then return true end
    if readMethod(cont, "isExplored") == false
        and ItemPicker and type(ItemPicker.fillContainer) == "function"
    then
        if type(fillBudget) == "table" then
            if fillBudget.count >= fillBudget.max then
                return false
            end
            fillBudget.count = fillBudget.count + 1
        end
        pcall(ItemPicker.fillContainer, cont, ownerPlayer)
        if type(cont.setExplored) == "function" then
            pcall(cont.setExplored, cont, true)
        end
    end
    return true
end

-- Unified multi-container object iterator shared by BOTH opportunistic
-- ScanNearbyTarget and directed ScanContainerTarget (fridge + freezer, etc.).
local function forEachObjectContainer(obj, sx, sy, sz, oIdx, ownerPlayer, fn, fillBudget)
    local count = tonumber(readMethod(obj, "getContainerCount")) or 0
    if count > 0 and type(obj.getContainerByIndex) == "function" then
        for ci = 0, count - 1 do
            local okC, c = pcall(obj.getContainerByIndex, obj, ci)
            if okC and c then
                local filled = ensureContainerExplored(c, ownerPlayer, fillBudget)
                if filled and fn(c, string.format("cont:%d:%d:%d:%d:%d", sx, sy, sz, oIdx, ci)) == true then
                    return true
                end
            end
        end
        return false
    end
    local cont = readMethod(obj, "getContainer") or (type(obj) == "table" and obj.container)
    if cont then
        local filled = ensureContainerExplored(cont, ownerPlayer, fillBudget)
        if filled then
            return fn(cont, string.format("cont:%d:%d:%d:%d", sx, sy, sz, oIdx)) == true
        end
    end
    return false
end

-- Scans nearby loaded tiles within opportunistic radius for the closest valid item.

local I = WorldLoot.ScannerInternal or {}
WorldLoot.ScannerInternal = I
I.wallClockMs = wallClockMs
I.readMethod = readMethod
I.itemWeight = itemWeight
I.itemFullType = itemFullType
I.iterateJavaList = iterateJavaList
I.ensureContainerExplored = ensureContainerExplored
I.forEachObjectContainer = forEachObjectContainer
I.claimedTargets = claimedTargets
I.emptyContainers = emptyContainers
I.lastScanByNpc = lastScanByNpc
I.tickScanState = tickScanState

require "PNC/Scavenge/PNC_WorldLoot_Scanner_Scan"

local APPROACH_OFFSETS = {
    { x = 0, y = 1 }, { x = 0, y = -1 },
    { x = 1, y = 0 }, { x = -1, y = 0 },
    { x = 1, y = 1 }, { x = -1, y = 1 },
    { x = 1, y = -1 }, { x = -1, y = -1 },
}

local function isWallClearBetween(targetSq, candSq)
    if not targetSq or not candSq or targetSq == candSq then return true end
    if type(targetSq.isOutside) == "function" and type(candSq.isOutside) == "function" then
        local ok1, out1 = pcall(targetSq.isOutside, targetSq)
        local ok2, out2 = pcall(candSq.isOutside, candSq)
        if ok1 and ok2 and out1 ~= out2 then return false end
    end
    if type(targetSq.getRoom) == "function" and type(candSq.getRoom) == "function" then
        local ok1, r1 = pcall(targetSq.getRoom, targetSq)
        local ok2, r2 = pcall(candSq.getRoom, candSq)
        if ok1 and ok2 and r1 ~= r2 then return false end
    end
    if AdjacentFreeTileFinder and type(AdjacentFreeTileFinder.isTileOrAdjacent) == "function" then
        local okAdj, adj = pcall(AdjacentFreeTileFinder.isTileOrAdjacent, targetSq, candSq)
        if okAdj and adj ~= true then return false end
    end
    if type(targetSq.isBlockedTo) == "function" then
        local okB, blocked = pcall(targetSq.isBlockedTo, targetSq, candSq)
        if okB and blocked == true then return false end
    end
    if type(candSq.isBlockedTo) == "function" then
        local okB, blocked = pcall(candSq.isBlockedTo, candSq, targetSq)
        if okB and blocked == true then return false end
    end
    return true
end

local function isSquareWalkableForLoot(sq, wx, wy, wz)
    local pathService = PNC.PathService
    if pathService and type(pathService.IsSquareWalkable) == "function" then
        if pathService.IsSquareWalkable(wx, wy, wz) == true then
            return true
        end
        return false
    end
    if not sq then return false end
    if readMethod(sq, "isSolid") == true or readMethod(sq, "isSolidTrans") == true then
        return false
    end
    local free = readMethod(sq, "isFree")
    if free ~= nil then return free == true end
    return true
end

-- Resolves a walkable approach coordinate for a loot target (solid containers
-- like fridges/counters cannot be pathed onto directly in PZ's native engine).
-- Reuses PNC.WorldItemContext.BuildApproachTiles when available and enforces
-- wall/room-clear adjacency so NPCs never walk to the outside of a wall.
function WorldLoot.ResolveApproachPosition(target, npcX, npcY, opts)
    if type(target) ~= "table" then return nil, nil, 0 end
    opts = type(opts) == "table" and opts or {}
    local tx = math.floor(tonumber(target.x) or 0)
    local ty = math.floor(tonumber(target.y) or 0)
    local tz = math.floor(tonumber(target.z) or 0)
    local kind = tostring(target.kind or target.sourceKind or "container")
    local allowCenter = (kind == "floor" or kind == "ground" or kind == "corpse")

    local cell = opts.cell or (getCell and getCell()) or nil
    local targetSq = target.square or (cell and type(cell.getGridSquare) == "function" and cell:getGridSquare(tx, ty, tz)) or nil
    local ox = tonumber(npcX) or (tx + 0.5)
    local oy = tonumber(npcY) or (ty + 0.5)

    -- Floor/corpse targets on a walkable tile can be approached directly.
    if allowCenter and (not targetSq or isSquareWalkableForLoot(targetSq, tx + 0.5, ty + 0.5, tz)) then
        return tx + 0.5, ty + 0.5, tz
    end

    local ctx = PNC.WorldItemContext
    if ctx and type(ctx.BuildApproachTiles) == "function" and cell then
        local tiles = ctx.BuildApproachTiles(cell, tx, ty, tz, ox, oy, {
            includeTarget = allowCenter,
            isWalkable = function(sq, wx, wy, wz)
                if not isSquareWalkableForLoot(sq, wx, wy, wz) then return false end
                if targetSq and sq and not isWallClearBetween(targetSq, sq) then return false end
                return true
            end,
        })
        if type(tiles) == "table" and tiles[1] then
            return tiles[1].x, tiles[1].y, tiles[1].z or tz
        end
    end

    -- Fallback when WorldItemContext is not loaded (e.g. minimal headless test)
    if cell and type(cell.getGridSquare) == "function" then
        local bestX, bestY, bestDistSq = nil, nil, math.huge
        for i = 1, #APPROACH_OFFSETS do
            local cx = tx + APPROACH_OFFSETS[i].x
            local cy = ty + APPROACH_OFFSETS[i].y
            local candSq = cell:getGridSquare(cx, cy, tz)
            local wx, wy = cx + 0.5, cy + 0.5
            if candSq and isSquareWalkableForLoot(candSq, wx, wy, tz)
                and (not targetSq or isWallClearBetween(targetSq, candSq))
            then
                local ddx, ddy = wx - ox, wy - oy
                local dSq = ddx * ddx + ddy * ddy
                if dSq < bestDistSq then
                    bestDistSq = dSq
                    bestX, bestY = wx, wy
                end
            end
        end
        if bestX and bestY then
            return bestX, bestY, tz
        end
    end

    return tx + 0.5, ty + 0.5, tz
end

return WorldLoot
