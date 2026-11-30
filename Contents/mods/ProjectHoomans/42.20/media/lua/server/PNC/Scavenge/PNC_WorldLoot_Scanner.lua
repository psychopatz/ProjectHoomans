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
local DEFAULT_SCAN_COOLDOWN_MS = 4500
local DEFAULT_CLAIM_TTL_MS = 12000
local EMPTY_CONTAINER_TTL_MS = 60000
local MAX_SCANS_PER_TICK = 2
local DEFAULT_ROOT_CAPACITY = 10.0
local MAX_AI_LOOT_ITEMS = 12

-- Transient runtime state (never persisted to ModData)
local claimedTargets = {}
local emptyContainers = {}
local lastScanByNpc = {}
local tickScanState = { stamp = -1, count = 0 }

function WorldLoot.ResetScannerRuntime()
    claimedTargets = {}
    emptyContainers = {}
    lastScanByNpc = {}
    tickScanState = { stamp = -1, count = 0 }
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
function WorldLoot.GetRemainingCapacity(record)
    if type(record) ~= "table" then return 0, 0 end
    local inv = type(record.inventory) == "table" and record.inventory or nil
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

    -- Soft ModData descriptor cap for non-colonists
    local isColonist = record.recruited == true or record.ownerId ~= nil or record.ownerKey ~= nil
    if not isColonist and itemCount >= MAX_AI_LOOT_ITEMS then
        return 0, itemCount
    end
    return math.max(0, maxWeight - usedWeight), itemCount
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

local function ensureContainerExplored(cont, ownerPlayer)
    if not cont then return end
    if readMethod(cont, "isExplored") == false
        and ItemPicker and type(ItemPicker.fillContainer) == "function"
    then
        pcall(ItemPicker.fillContainer, cont, ownerPlayer)
        if type(cont.setExplored) == "function" then
            pcall(cont.setExplored, cont, true)
        end
    end
end

-- Unified multi-container object iterator shared by BOTH opportunistic
-- ScanNearbyTarget and directed ScanContainerTarget (fridge + freezer, etc.).
local function forEachObjectContainer(obj, sx, sy, sz, oIdx, ownerPlayer, fn)
    local count = tonumber(readMethod(obj, "getContainerCount")) or 0
    if count > 0 and type(obj.getContainerByIndex) == "function" then
        for ci = 0, count - 1 do
            local okC, c = pcall(obj.getContainerByIndex, obj, ci)
            if okC and c then
                ensureContainerExplored(c, ownerPlayer)
                if fn(c, string.format("cont:%d:%d:%d:%d:%d", sx, sy, sz, oIdx, ci)) == true then
                    return true
                end
            end
        end
        return false
    end
    local cont = readMethod(obj, "getContainer") or (type(obj) == "table" and obj.container)
    if cont then
        ensureContainerExplored(cont, ownerPlayer)
        return fn(cont, string.format("cont:%d:%d:%d:%d", sx, sy, sz, oIdx)) == true
    end
    return false
end

-- Scans nearby loaded tiles within opportunistic radius for the closest valid item.
function WorldLoot.ScanNearbyTarget(record, nowMs, opts)
    if type(record) ~= "table" or record.alive == false then return nil end
    opts = type(opts) == "table" and opts or {}
    nowMs = tonumber(nowMs) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    local npcId = tostring(record.id or "")
    local policy = opts.policy or WorldLoot.ResolvePolicy(record, opts.ownerPlayer)
    if not policy or policy.enabled ~= true then return nil, "policy_disabled" end

    local remCap = WorldLoot.GetRemainingCapacity(record)
    if remCap <= 0.1 then return nil, "inventory_full" end

    -- Per-NPC scan cooldown & global per-tick budget
    local cooldown = tonumber(opts.cooldownMs) or DEFAULT_SCAN_COOLDOWN_MS
    if not opts.bypassCooldown and lastScanByNpc[npcId]
        and (nowMs - lastScanByNpc[npcId]) < cooldown
    then
        return nil, "cooldown"
    end
    local tickStamp = math.floor(nowMs / 50)
    if tickScanState.stamp ~= tickStamp then
        tickScanState.stamp = tickStamp
        tickScanState.count = 0
    end
    if not opts.bypassBudget and tickScanState.count >= MAX_SCANS_PER_TICK then
        return nil, "tick_budget"
    end
    tickScanState.count = tickScanState.count + 1
    lastScanByNpc[npcId] = nowMs

    local cell = opts.cell or (getCell and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil, "no_cell" end

    local liveBody = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local rx = math.floor(tonumber(readMethod(liveBody, "getX") or record.x) or 0)
    local ry = math.floor(tonumber(readMethod(liveBody, "getY") or record.y) or 0)
    local rz = math.floor(tonumber(readMethod(liveBody, "getZ") or record.z) or 0)
    local radius = math.max(1, math.min(18, math.floor(tonumber(opts.radius) or DEFAULT_SCAN_RADIUS)))
    local prefs = policy.preferences or {}

    local best = nil
    local bestDistSq = math.huge

    local function consider(candidate)
        local dx = candidate.x - rx
        local dy = candidate.y - ry
        local dSq = dx * dx + dy * dy
        if dSq < bestDistSq then
            bestDistSq = dSq
            best = candidate
        end
    end

    for dx = -radius, radius do
        for dy = -radius, radius do
            if (dx * dx + dy * dy) <= (radius * radius) then
                local sx, sy = rx + dx, ry + dy
                local sq = cell:getGridSquare(sx, sy, rz)
                if sq and WorldLoot.CanLootAt(record, sx, sy, rz, policy) then
                    -- 1. Floor items
                    if prefs.floorItems ~= false then
                        iterateJavaList(readMethod(sq, "getWorldObjects"), function(wObj, idx)
                            local item = readMethod(wObj, "getItem") or (type(wObj) == "table" and wObj.item)
                            if item then
                                local okM, cat = WorldLoot.MatchesPolicy(item, policy)
                                local w = itemWeight(item)
                                local key = string.format("floor:%d:%d:%d:%d", sx, sy, rz, idx)
                                if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs) then
                                    consider({
                                        kind = "floor",
                                        x = sx, y = sy, z = rz,
                                        item = item,
                                        worldObject = wObj,
                                        square = sq,
                                        fullType = itemFullType(item),
                                        category = cat,
                                        weight = w,
                                        targetKey = key,
                                    })
                                    return true
                                end
                            end
                        end)
                    end

                    -- 2. Containers (shelves, fridges, freezers, crates, counters)
                    if prefs.containers ~= false then
                        iterateJavaList(readMethod(sq, "getObjects"), function(obj, oIdx)
                            forEachObjectContainer(obj, sx, sy, rz, oIdx, opts.ownerPlayer, function(cont, cKey)
                                local emptyAt = emptyContainers[cKey]
                                if emptyAt and (nowMs - emptyAt) < EMPTY_CONTAINER_TTL_MS then
                                    return false
                                end
                                emptyContainers[cKey] = nil
                                local foundAny = false
                                local matchedOne = false
                                iterateJavaList(readMethod(cont, "getItems"), function(item, iIdx)
                                    foundAny = true
                                    local okM, cat = WorldLoot.MatchesPolicy(item, policy)
                                    local w = itemWeight(item)
                                    local key = cKey .. ":" .. tostring(iIdx)
                                    if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs) then
                                        consider({
                                            kind = "container",
                                            x = sx, y = sy, z = rz,
                                            item = item,
                                            container = cont,
                                            containerType = readMethod(cont, "getType") or (type(cont) == "table" and cont.type) or nil,
                                            square = sq,
                                            fullType = itemFullType(item),
                                            category = cat,
                                            weight = w,
                                            targetKey = key,
                                            containerKey = cKey,
                                        })
                                        matchedOne = true
                                        return true
                                    end
                                end)
                                if not foundAny then
                                    emptyContainers[cKey] = nowMs
                                end
                                return matchedOne
                            end)
                        end)
                    end

                    -- 3. Corpses
                    if prefs.corpses ~= false then
                        iterateJavaList(readMethod(sq, "getDeadBodys"), function(corpse, cIdx)
                            local cont = readMethod(corpse, "getContainer") or (type(corpse) == "table" and corpse.container)
                            if cont then
                                local cKey = string.format("corpse:%d:%d:%d:%d", sx, sy, rz, cIdx)
                                iterateJavaList(readMethod(cont, "getItems"), function(item, iIdx)
                                    local okM, cat = WorldLoot.MatchesPolicy(item, policy)
                                    local w = itemWeight(item)
                                    local key = cKey .. ":" .. tostring(iIdx)
                                    if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs) then
                                        consider({
                                            kind = "corpse",
                                            x = sx, y = sy, z = rz,
                                            item = item,
                                            container = cont,
                                            square = sq,
                                            fullType = itemFullType(item),
                                            category = cat,
                                            weight = w,
                                            targetKey = key,
                                        })
                                        return true
                                    end
                                end)
                            end
                        end)
                    end
                end
            end
        end
    end

    if best then
        WorldLoot.ClaimTarget(best.targetKey, npcId, nowMs)
        if WorldLoot.IsAuditEnabled() then
            WorldLoot.Audit("target_claimed", {
                "npc=" .. npcId,
                "kind=" .. tostring(best.kind),
                "item=" .. tostring(best.fullType),
                "cat=" .. tostring(best.category),
                string.format("pos=%d,%d,%d", best.x, best.y, best.z),
                string.format("remCap=%.1f", remCap),
            })
        end
        return best
    end
    return nil, "no_target"
end

-- Scans a specific player-selected container (e.g. from the 'Tell squad to loot'
-- button) using the exact same policy/filter, safe-zone, capacity, and per-item
-- claim rules as opportunistic scavenging.
function WorldLoot.ScanContainerTarget(record, containerSpec, nowMs, opts)
    if type(record) ~= "table" or record.alive == false then return nil, "dead" end
    if type(containerSpec) ~= "table" then return nil, "invalid_container" end
    opts = type(opts) == "table" and opts or {}
    nowMs = tonumber(nowMs) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    local npcId = tostring(record.id or "")
    local policy = opts.policy or WorldLoot.ResolvePolicy(record, opts.ownerPlayer)
    local filter = opts.filter or containerSpec.filter
    local remCap = WorldLoot.GetRemainingCapacity(record)
    if remCap <= 0.1 then return nil, "inventory_full" end

    local sx = math.floor(tonumber(containerSpec.x) or 0)
    local sy = math.floor(tonumber(containerSpec.y) or 0)
    local sz = math.floor(tonumber(containerSpec.z) or 0)

    local cell = opts.cell or (getCell and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil, "no_cell" end
    local sq = cell:getGridSquare(sx, sy, sz)
    if not sq then return nil, "square_unloaded" end

    local wantedType = containerSpec.containerType and string.lower(tostring(containerSpec.containerType)) or nil
    local wantedObjIdx = tonumber(containerSpec.objectIndex)
    local found = nil

    local ownerPlayer = opts.ownerPlayer
    local totalItemsSeen = 0
    local matchedContainers = 0

    local function inspectContainer(cont, cKey, enforceType)
        if not cont or found then return false end
        ensureContainerExplored(cont, ownerPlayer)
        local cType = readMethod(cont, "getType") or (type(cont) == "table" and cont.type) or wantedType
        if enforceType and wantedType and cType and string.lower(tostring(cType)) ~= wantedType then
            return false
        end
        matchedContainers = matchedContainers + 1
        iterateJavaList(readMethod(cont, "getItems"), function(item, iIdx)
            totalItemsSeen = totalItemsSeen + 1
            local okM, cat = WorldLoot.MatchesFilterOrPolicy(item, filter, policy)
            local w = itemWeight(item)
            local key = cKey .. ":" .. tostring(iIdx)
            if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs) then
                found = {
                    kind = "container",
                    x = sx, y = sy, z = sz,
                    item = item,
                    container = cont,
                    containerType = cType and tostring(cType) or wantedType,
                    square = sq,
                    fullType = itemFullType(item),
                    category = cat,
                    weight = w,
                    targetKey = key,
                    containerKey = cKey,
                }
                return true
            end
        end)
        return found ~= nil
    end

    local function scanObjects(enforceIdx, enforceType)
        iterateJavaList(readMethod(sq, "getObjects"), function(obj, oIdx)
            if found then return true end
            if not enforceIdx or not wantedObjIdx or oIdx == wantedObjIdx then
                if forEachObjectContainer(obj, sx, sy, sz, oIdx, ownerPlayer, function(c, cKey)
                    return inspectContainer(c, cKey, enforceType)
                end) then
                    return true
                end
            end
        end)
    end

    -- Pass 1: exact objectIndex + containerType match
    scanObjects(true, true)
    -- Pass 2: fallback if objectIndex shifted between client & server
    if not found and wantedObjIdx and matchedContainers == 0 then
        scanObjects(false, true)
    end

    if not found and matchedContainers == 0 then
        iterateJavaList(readMethod(sq, "getDeadBodys"), function(corpse, cIdx)
            if found then return true end
            local cont = readMethod(corpse, "getContainer") or (type(corpse) == "table" and corpse.container)
            if cont then
                inspectContainer(cont, string.format("corpse:%d:%d:%d:%d", sx, sy, sz, cIdx), false)
                if found then
                    found.kind = "corpse"
                    return true
                end
            end
        end)
    end

    if found then
        WorldLoot.ClaimTarget(found.targetKey, npcId, nowMs)
        return found
    end
    if totalItemsSeen == 0 then
        return nil, "container_empty"
    end
    return nil, "no_usable_items"
end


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
