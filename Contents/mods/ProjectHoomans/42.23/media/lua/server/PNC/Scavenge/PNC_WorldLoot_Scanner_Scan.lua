if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local WorldLoot = PNC.WorldLoot
local I = WorldLoot.ScannerInternal
local DEFAULT_SCAN_RADIUS, DEFAULT_SCAN_COOLDOWN_MS, EMPTY_CONTAINER_TTL_MS = 5, 15000, 60000
local MAX_SCANS_PER_TICK, MAX_CONTAINER_FILLS_PER_SCAN, MAX_TILES_PER_SCAN, MAX_SCAN_TIME_MS = 1, 0, 16, 2
local wallClockMs, readMethod, itemWeight, itemFullType, iterateJavaList, ensureContainerExplored, forEachObjectContainer =
    I.wallClockMs, I.readMethod, I.itemWeight, I.itemFullType, I.iterateJavaList, I.ensureContainerExplored, I.forEachObjectContainer
local claimedTargets, emptyContainers, lastScanByNpc, tickScanState =
    I.claimedTargets, I.emptyContainers, I.lastScanByNpc, I.tickScanState

function WorldLoot.ScanNearbyTarget(record, nowMs, opts)
    if type(record) ~= "table" or record.alive == false then return nil end
    opts = type(opts) == "table" and opts or {}
    nowMs = tonumber(nowMs) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    local npcId = tostring(record.id or "")
    -- Player-bounded world-object gate (MP-safe via PsychopatzCore.PlayerProximity):
    -- skip passive container/floor scans when no online player is within bubble range.
    if opts.bypassPlayerBubble ~= true then
        local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
        if prox and type(prox.IsWithinPlayerBubble) == "function" then
            local bubbleR = tonumber(opts.playerBubbleRadius) or prox.DEFAULT_BUBBLE_RADIUS or 22
            local inside = prox.IsWithinPlayerBubble(record, bubbleR, { allowUnknown = true })
            if not inside then
                return nil, "outside_player_bubble"
            end
        end
    end

    -- Check per-NPC cooldown & global per-tick budget FIRST to avoid wasted
    -- policy, capacity, and settlement checks on throttled ticks.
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

    local policy = opts.policy or WorldLoot.ResolvePolicy(record, opts.ownerPlayer)
    if not policy or policy.enabled ~= true then return nil, "policy_disabled" end

    local remCap = WorldLoot.GetRemainingCapacity(record)
    if remCap <= 0.1 then return nil, "inventory_full" end

    local cell = opts.cell or (getCell and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil, "no_cell" end

    local liveBody = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local rx = math.floor(tonumber(readMethod(liveBody, "getX") or record.x) or 0)
    local ry = math.floor(tonumber(readMethod(liveBody, "getY") or record.y) or 0)
    local rz = math.floor(tonumber(readMethod(liveBody, "getZ") or record.z) or 0)

    -- Stamp cooldown before any spatial work so blocked/base NPCs don't re-run every tick
    tickScanState.count = tickScanState.count + 1
    lastScanByNpc[npcId] = nowMs

    -- O(1) early-exit if NPC is standing inside any protected zone it cannot loot
    local okOrigin, originReason = WorldLoot.CanLootAt(record, rx, ry, rz, policy)
    if not okOrigin then
        return nil, originReason or "protected_zone"
    end

    local radius = math.max(1, math.min(10, math.floor(tonumber(opts.radius) or DEFAULT_SCAN_RADIUS)))
    local prefs = policy.preferences or {}
    local maxFills = opts.allowContainerFill == true and 1
        or (opts.bypassBudget and 1 or MAX_CONTAINER_FILLS_PER_SCAN)
    local fillBudget = { count = 0, max = maxFills }
    local scanStartMs = (not opts.bypassBudget) and wallClockMs() or 0
    local timeExceeded = false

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

    local tilesChecked = 0
    local function scanSquare(sx, sy)
        if timeExceeded then return end
        tilesChecked = tilesChecked + 1
        if scanStartMs > 0 and (tilesChecked % 4 == 0) then
            if (wallClockMs() - scanStartMs) >= MAX_SCAN_TIME_MS then
                timeExceeded = true
                return
            end
        end
        local sq = cell:getGridSquare(sx, sy, rz)
        if not sq then return end

        local tileLootAllowed = nil
        local function isTileAllowed()
            if tileLootAllowed == nil then
                tileLootAllowed = WorldLoot.CanLootAt(record, sx, sy, rz, policy) == true
            end
            return tileLootAllowed
        end

        -- 1. Floor items
        if prefs.floorItems ~= false then
            iterateJavaList(readMethod(sq, "getWorldObjects"), function(wObj, idx)
                local item = readMethod(wObj, "getItem") or (type(wObj) == "table" and wObj.item)
                if item then
                    local okM, cat = WorldLoot.MatchesPolicy(item, policy)
                    local w = itemWeight(item)
                    local key = string.format("floor:%d:%d:%d:%d", sx, sy, rz, idx)
                    if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs)
                        and isTileAllowed()
                    then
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
                        if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs)
                            and isTileAllowed()
                        then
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
                end, fillBudget)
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
                        if okM and w <= remCap and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs)
                            and isTileAllowed()
                        then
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

    -- Concentric ring scan: stops as soon as the closest ring finds a valid item,
    -- and enforces MAX_TILES_PER_SCAN so AI scavengers never spike a frame.
    local tileLimit = opts.bypassBudget and 400 or MAX_TILES_PER_SCAN
    scanSquare(rx, ry)
    if not best then
        for r = 1, radius do
            if tilesChecked >= tileLimit or timeExceeded then break end
            for dx = -r, r do
                if tilesChecked >= tileLimit or timeExceeded then break end
                scanSquare(rx + dx, ry - r)
                if tilesChecked < tileLimit and not timeExceeded then
                    scanSquare(rx + dx, ry + r)
                end
            end
            for dy = -r + 1, r - 1 do
                if tilesChecked >= tileLimit or timeExceeded then break end
                scanSquare(rx - r, ry + dy)
                if tilesChecked < tileLimit and not timeExceeded then
                    scanSquare(rx + r, ry + dy)
                end
            end
            if best then break end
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
    local matchedTooHeavyCount = 0
    local lightestTooHeavyWeight = nil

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
            if okM and not WorldLoot.IsTargetClaimedByOther(key, npcId, nowMs) then
                if w > remCap then
                    matchedTooHeavyCount = matchedTooHeavyCount + 1
                    if not lightestTooHeavyWeight or w < lightestTooHeavyWeight then
                        lightestTooHeavyWeight = w
                    end
                else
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
    if matchedTooHeavyCount > 0 then
        return nil, "inventory_full", lightestTooHeavyWeight
    end
    if totalItemsSeen == 0 then
        return nil, "container_empty"
    end
    return nil, "no_usable_items"
end


