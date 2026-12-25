if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Blackboard = PNC.WorkBlackboard
local I = Blackboard.Internal
local PCUtil = I.PCUtil
local nowMs, worldAgeHours, compareStringsAsc, normalizeDomain, pointInBounds, makeDomainState, recomputeDirtyCount =
    I.nowMs, I.worldAgeHours, I.compareStringsAsc, I.normalizeDomain, I.pointInBounds, I.makeDomainState, I.recomputeDirtyCount

function Blackboard.OnZoneChanged(baseId, domain, reason)
    return Blackboard.MarkDirty(baseId, domain, reason or "zone_changed")
end

function Blackboard.OnStorageDelta(baseId, reason)
    return Blackboard.MarkDirty(baseId, nil, reason or "storage_delta")
end

function Blackboard.OnClaimReleased(baseId, domain, reason)
    return Blackboard.MarkDirty(baseId, domain, reason or "claim_released")
end

function Blackboard.MarkChunkLoaded(x, y, z)
    local wz = PNC.WorkZoneService
    if not wz or type(wz.ListZones) ~= "function" then return 0 end
    local zones = wz.ListZones({ enabled = true })
    local marked = 0
    local cx = math.floor((tonumber(x) or 0) / 8)
    local cy = math.floor((tonumber(y) or 0) / 8)
    local chunkMinX, chunkMaxX = cx * 8, cx * 8 + 7
    local chunkMinY, chunkMaxY = cy * 8, cy * 8 + 7
    for i = 1, #zones do
        local zone = zones[i]
        local b = zone and zone.bounds or nil
        if b and chunkMaxX >= (tonumber(b.minX) or 0)
            and chunkMinX <= (tonumber(b.maxX) or 0)
            and chunkMaxY >= (tonumber(b.minY) or 0)
            and chunkMinY <= (tonumber(b.maxY) or 0)
        then
            local baseKey = zone.baseId ~= "" and zone.baseId
                or (zone.colonyId ~= "" and zone.colonyId)
                or (zone.ownerId ~= "" and zone.ownerId)
                or "default"
            marked = marked + Blackboard.MarkDirty(baseKey, zone.operation,
                "chunk_loaded")
        end
    end
    return marked
end

function Blackboard.OnZombieDeath(x, y, z, info)
    local wz = PNC.WorkZoneService
    local marked = 0
    local markedBases = {}
    if wz and type(wz.ListZones) == "function" then
        local zones = wz.ListZones({ operation = "CORPSE_HAUL", enabled = true })
        for i = 1, #zones do
            local zone = zones[i]
            if zone and pointInBounds(zone.bounds, x, y, z) then
                local baseKey = zone.baseId ~= "" and zone.baseId
                    or (zone.colonyId ~= "" and zone.colonyId)
                    or (zone.ownerId ~= "" and zone.ownerId)
                    or "default"
                local corpseInfo = type(info) == "table" and info or {}
                corpseInfo.x = x
                corpseInfo.y = y
                corpseInfo.z = z or 0
                Blackboard.RecordCorpseObserved(baseKey, corpseInfo)
                markedBases[tostring(baseKey)] = true
                marked = marked + 1
            end
        end
    end
    local settlements = PNC.SettlementRepository
    local bases = settlements and type(settlements.State) == "table"
        and settlements.State.bases or nil
    if type(bases) == "table" then
        for _, base in pairs(bases) do
            local baseKey = base and base.id and tostring(base.id) or nil
            local cfg = base and type(base.corpseHaul) == "table"
                and base.corpseHaul or nil
            local region = cfg and cfg.sourceRegion or nil
            if baseKey and not markedBases[baseKey] and type(region) == "table" then
                local bounds = region.bounds or region
                if pointInBounds(bounds, x, y, z) then
                    local corpseInfo = type(info) == "table" and info or {}
                    corpseInfo.x = x
                    corpseInfo.y = y
                    corpseInfo.z = z or 0
                    Blackboard.RecordCorpseObserved(baseKey, corpseInfo)
                    markedBases[baseKey] = true
                    marked = marked + 1
                end
            end
        end
    end
    return marked
end

-- ---------------------------------------------------------------------------
-- Bounded <= 64 Tile/Slice Incremental Scanning
-- ---------------------------------------------------------------------------
function Blackboard.ScanDirtySlice(baseId, domain, scannerFn, maxTiles)
    local board = Blackboard.GetOrCreate(baseId)
    local dom = normalizeDomain(domain)
    if not dom then return 0, true end
    local entry = board.domains[dom]
    if not entry then
        entry = makeDomainState()
        board.domains[dom] = entry
    end
    if entry.dirty ~= true then
        board.stats.idleSkips = (tonumber(board.stats.idleSkips) or 0) + 1
        return 0, true
    end
    local budget = math.max(1, math.min(
        tonumber(Blackboard.MAX_SCAN_TILES_PER_SLICE) or 64,
        math.floor(tonumber(maxTiles) or 64)))
    local scanned = 0
    local complete = true
    if type(scannerFn) == "function" then
        local s, done, foundTargets = scannerFn(entry, budget)
        scanned = math.max(0, math.min(budget, math.floor(tonumber(s) or 0)))
        complete = done ~= false
        if type(foundTargets) == "table" then
            Blackboard.SetTargets(baseId, dom, foundTargets)
        end
    else
        complete = true
    end
    entry.lastScanAt = nowMs()
    entry.lastScanTiles = scanned
    board.stats.totalTilesScanned =
        (tonumber(board.stats.totalTilesScanned) or 0) + scanned
    board.stats.totalSlices = (tonumber(board.stats.totalSlices) or 0) + 1
    if complete then
        Blackboard.ClearDirty(baseId, dom)
    end
    return scanned, complete
end

function Blackboard.ScanZoneSlice(baseId, domain, zoneId, visitor, maxTiles)
    local wz = PNC.WorkZoneService
    local zone = wz and wz.GetZone and wz.GetZone(zoneId) or nil
    if not zone or not zone.bounds then
        Blackboard.ClearDirty(baseId, domain)
        return 0, true, {}
    end
    local board = Blackboard.GetOrCreate(baseId)
    local dom = normalizeDomain(domain)
    local entry = board.domains[dom]
    if not entry or entry.dirty ~= true then
        board.stats.idleSkips = (tonumber(board.stats.idleSkips) or 0) + 1
        return 0, true, {}
    end
    local b = zone.bounds
    local totalTiles = math.max(1,
        (b.maxX - b.minX + 1) * (b.maxY - b.minY + 1))
    local remainingTiles = math.max(1,
        totalTiles - (tonumber(entry.scannedInPass) or 0))
    local budget = math.max(1, math.min(
        remainingTiles,
        math.min(tonumber(Blackboard.MAX_SCAN_TILES_PER_SLICE) or 64,
            math.floor(tonumber(maxTiles) or 64))))
    local matches = {}
    local ok, scanned, stepMatches = wz.ScanStep(zoneId, function(x, y, z, zObj)
        if type(visitor) == "function" then
            return visitor(x, y, z, zObj)
        end
        return nil
    end, { budget = budget })
    if not ok then
        return 0, false, {}
    end
    scanned = tonumber(scanned) or 0
    for i = 1, #(stepMatches or {}) do
        matches[#matches + 1] = stepMatches[i]
    end
    entry.scannedInPass = (tonumber(entry.scannedInPass) or 0) + scanned
    entry.lastScanAt = nowMs()
    entry.lastScanTiles = scanned
    board.stats.totalTilesScanned =
        (tonumber(board.stats.totalTilesScanned) or 0) + scanned
    board.stats.totalSlices = (tonumber(board.stats.totalSlices) or 0) + 1
    local complete = entry.scannedInPass >= totalTiles
    if complete then
        entry.scannedInPass = 0
        Blackboard.ClearDirty(baseId, dom)
    end
    return scanned, complete, matches
end

function Blackboard.PumpDirtySlices(maxSlices)
    if not Blackboard.HasAnyDirty() then return 0, 0 end
    local sliceLimit = math.max(1, math.floor(tonumber(maxSlices) or 1))
    local slicesRun, tilesScanned = 0, 0
    local baseIds = {}
    for baseId in pairs(Blackboard.Boards) do
        baseIds[#baseIds + 1] = baseId
    end
    PCUtil.sort(baseIds, compareStringsAsc)
    for bIdx = 1, #baseIds do
        if slicesRun >= sliceLimit then break end
        local baseId = baseIds[bIdx]
        local board = Blackboard.Boards[baseId]
        for dIdx = 1, #Blackboard.DOMAINS do
            if slicesRun >= sliceLimit then break end
            local dom = Blackboard.DOMAINS[dIdx]
            local entry = board.domains[dom]
            if entry and entry.dirty == true then
                local scanner = Blackboard.DomainScanners
                    and Blackboard.DomainScanners[dom]
                if type(scanner) == "function" then
                    local scanned = Blackboard.ScanDirtySlice(baseId, dom,
                        scanner, Blackboard.MAX_SCAN_TILES_PER_SLICE)
                    tilesScanned = tilesScanned + scanned
                else
                    -- No registered tile scanner: clear dirty cleanly so
                    -- idle bases stay O(1) without rescanning.
                    Blackboard.ClearDirty(baseId, dom)
                end
                slicesRun = slicesRun + 1
            end
        end
    end
    recomputeDirtyCount()
    return slicesRun, tilesScanned
end

function Blackboard.RegisterScanner(domain, scannerFn)
    local dom = normalizeDomain(domain)
    if not dom or type(scannerFn) ~= "function" then return false end
    Blackboard.DomainScanners = Blackboard.DomainScanners or {}
    Blackboard.DomainScanners[dom] = scannerFn
    return true
end

function Blackboard.GetSnapshot(baseId)
    local board = Blackboard.Get(baseId)
    if not board then return nil end
    local domains = {}
    for dom, entry in pairs(board.domains) do
        domains[dom] = {
            dirty = entry.dirty == true,
            dirtyReason = entry.dirtyReason,
            approxCount = tonumber(entry.approxCount) or 0,
            scanComplete = entry.scanComplete == true,
            lastScanTiles = tonumber(entry.lastScanTiles) or 0,
            revision = tonumber(entry.revision) or 0,
        }
    end
    return {
        baseId = board.baseId,
        revision = board.revision,
        knownCorpseCount = #board.knownCorpseOrder,
        domains = domains,
        stats = {
            totalTilesScanned = board.stats.totalTilesScanned,
            totalSlices = board.stats.totalSlices,
            idleSkips = board.stats.idleSkips,
            dirtyMarks = board.stats.dirtyMarks,
        },
    }
end

---Publishes an ephemeral base-wide threat alert so nearby defenders share one
---spatial discovery in O(1) instead of running N duplicate perception scans.
function Blackboard.PublishBaseThreat(baseId, threat, at)
    if not baseId or type(threat) ~= "table" then return nil end
    local board = Blackboard.GetOrCreate(baseId)
    if not board then return nil end
    local now = tonumber(at) or nowMs()
    local ttl = tonumber(threat.ttlMs) or Blackboard.BASE_THREAT_TTL_MS
    board.activeThreat = {
        kind = threat.kind,
        zombieId = threat.zombieId,
        id = threat.id,
        npcId = threat.npcId,
        onlineID = threat.onlineID,
        target = threat.target,
        body = threat.body,
        x = tonumber(threat.x) or 0,
        y = tonumber(threat.y) or 0,
        z = tonumber(threat.z) or 0,
        visible = threat.visible ~= false,
        threatening = threat.threatening == true or threat.kind == "zombie",
        groupAlert = true,
        alertRadius = tonumber(threat.alertRadius),
        observedAt = now,
        expiresAt = now + math.max(250, ttl),
    }
    return board.activeThreat
end

---Returns the active non-expired ephemeral threat alert for a base (O(1)).
function Blackboard.GetBaseThreat(baseId, at)
    if not baseId then return nil end
    local board = Blackboard.Boards[tostring(baseId)]
    local alert = board and board.activeThreat or nil
    if type(alert) ~= "table" then return nil end
    local now = tonumber(at) or nowMs()
    if now >= (tonumber(alert.expiresAt) or 0) then
        board.activeThreat = nil
        return nil
    end
    return alert
end

function Blackboard.ClearBaseThreat(baseId)
    if not baseId then return end
    local board = Blackboard.Boards[tostring(baseId)]
    if board then board.activeThreat = nil end
end

---Opt-in O(1) base perimeter early-warning hook for WorldCensus / external
---base watchers. No-op unless Blackboard.PERIMETER_EARLY_WARNING_ENABLED == true.
function Blackboard.ObserveBasePerimeterThreat(baseId, zombie, x, y, z, at)
    if Blackboard.PERIMETER_EARLY_WARNING_ENABLED ~= true then return nil end
    if not baseId or not zombie then return nil end
    local px = tonumber(x) or (type(zombie.getX) == "function" and tonumber(zombie:getX())) or 0
    local py = tonumber(y) or (type(zombie.getY) == "function" and tonumber(zombie:getY())) or 0
    local pz = tonumber(z) or (type(zombie.getZ) == "function" and tonumber(zombie:getZ())) or 0
    local zid = type(zombie.getOnlineID) == "function" and zombie:getOnlineID()
        or (type(zombie.getID) == "function" and zombie:getID()) or nil
    return Blackboard.PublishBaseThreat(baseId, {
        kind = "zombie",
        zombieId = zid,
        target = zombie,
        body = zombie,
        x = px,
        y = py,
        z = pz,
        visible = true,
        threatening = true,
    }, at)
end

