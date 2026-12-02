-- Server-authoritative event-driven WorkBlackboard:
-- tracks per-base dirty work domains, bounded <= 64 tile/slice cursor scans,
-- and a bounded 128-entry Known-Corpse ledger per base so idle bases do O(1) work.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorkBlackboard = PNC.WorkBlackboard or {}

local Blackboard = PNC.WorkBlackboard
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

Blackboard.MAX_SCAN_TILES_PER_SLICE = 64
Blackboard.MAX_KNOWN_CORPSES_PER_BASE = 128
Blackboard.BASE_THREAT_TTL_MS = 2500
-- Opt-in perimeter early-warning hook (disabled by default to preserve realistic
-- line-of-sight stealth; enable for instant base-wide perimeter scramble).
Blackboard.PERIMETER_EARLY_WARNING_ENABLED = false
Blackboard.DOMAINS = { "CORPSE_HAUL", "FARMING", "LUMBER", "FISHING" }

Blackboard.Boards = Blackboard.Boards or {}
Blackboard.Revision = tonumber(Blackboard.Revision) or 0
Blackboard.DirtyCount = tonumber(Blackboard.DirtyCount) or 0

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function worldAgeHours()
    if PNC.WorldEffectService
        and type(PNC.WorldEffectService.NowWorldAgeHours) == "function"
    then
        return PNC.WorldEffectService.NowWorldAgeHours()
    end
    if PNC.WorldClock and type(PNC.WorldClock.GetWorldAgeHours) == "function" then
        local hours, avail = PNC.WorldClock.GetWorldAgeHours(nowMs(), true)
        if avail then return hours end
    end
    return nil
end

local function compareStringsAsc(a, b)
    return tostring(a) < tostring(b)
end

local function compareCorpseEntries(a, b)
    local ta = tonumber(a and a.observedAt) or 0
    local tb = tonumber(b and b.observedAt) or 0
    if ta ~= tb then return ta < tb end
    return tostring(a and a.key or "") < tostring(b and b.key or "")
end

local function normalizeDomain(domain)
    if domain == nil then return nil end
    local key = string.upper(tostring(domain))
    if key == "CORPSEHAUL" then return "CORPSE_HAUL" end
    if key == "FARMER" then return "FARMING" end
    return key
end

local function makeDomainState()
    return {
        dirty = false,
        dirtyReason = nil,
        approxCount = 0,
        targets = {},
        targetOrder = {},
        cursor = 1,
        scannedInPass = 0,
        scanComplete = true,
        lastScanAt = 0,
        lastScanTiles = 0,
        revision = 0,
    }
end

local function recomputeDirtyCount()
    local count = 0
    for _, board in pairs(Blackboard.Boards) do
        for _, entry in pairs(board.domains or {}) do
            if entry.dirty == true then
                count = count + 1
            end
        end
    end
    Blackboard.DirtyCount = count
    return count
end

function Blackboard.Reset()
    Blackboard.Boards = {}
    Blackboard.Revision = 0
    Blackboard.DirtyCount = 0
end

function Blackboard.GetOrCreate(baseId)
    local key = tostring(baseId or "default")
    if key == "" then key = "default" end
    local board = Blackboard.Boards[key]
    if not board then
        board = {
            baseId = key,
            revision = 0,
            domains = {
                CORPSE_HAUL = makeDomainState(),
                FARMING = makeDomainState(),
                LUMBER = makeDomainState(),
                FISHING = makeDomainState(),
            },
            knownCorpses = {},
            knownCorpseOrder = {},
            stats = {
                totalTilesScanned = 0,
                totalSlices = 0,
                idleSkips = 0,
                dirtyMarks = 0,
            },
        }
        Blackboard.Boards[key] = board
    end
    return board
end

function Blackboard.Get(baseId)
    local key = tostring(baseId or "")
    if key == "" then return nil end
    return Blackboard.Boards[key]
end

function Blackboard.HasAnyDirty()
    return (tonumber(Blackboard.DirtyCount) or 0) > 0
end

function Blackboard.IsDirty(baseId, domain)
    local board = Blackboard.Get(baseId)
    if not board then return false end
    local dom = normalizeDomain(domain)
    if dom then
        local entry = board.domains[dom]
        return entry ~= nil and entry.dirty == true
    end
    for _, entry in pairs(board.domains) do
        if entry.dirty == true then return true end
    end
    return false
end

function Blackboard.MarkDirty(baseId, domain, reason)
    local board = Blackboard.GetOrCreate(baseId)
    local dom = normalizeDomain(domain)
    local targets = dom and { dom } or Blackboard.DOMAINS
    local changed = 0
    for i = 1, #targets do
        local d = targets[i]
        local entry = board.domains[d]
        if not entry then
            entry = makeDomainState()
            board.domains[d] = entry
        end
        if entry.dirty ~= true then
            entry.dirty = true
            Blackboard.DirtyCount = (tonumber(Blackboard.DirtyCount) or 0) + 1
        end
        entry.dirtyReason = tostring(reason or "dirty")
        entry.scanComplete = false
        entry.scannedInPass = 0
        entry.revision = (tonumber(entry.revision) or 0) + 1
        changed = changed + 1
    end
    if changed > 0 then
        board.revision = (tonumber(board.revision) or 0) + 1
        board.stats.dirtyMarks = (tonumber(board.stats.dirtyMarks) or 0) + changed
        Blackboard.Revision = (tonumber(Blackboard.Revision) or 0) + 1
    end
    return changed
end

function Blackboard.ClearDirty(baseId, domain)
    local board = Blackboard.Get(baseId)
    if not board then return false end
    local dom = normalizeDomain(domain)
    local entry = dom and board.domains[dom] or nil
    if not entry then return false end
    if entry.dirty == true then
        entry.dirty = false
        entry.scanComplete = true
        Blackboard.DirtyCount = math.max(0,
            (tonumber(Blackboard.DirtyCount) or 0) - 1)
    end
    return true
end

function Blackboard.SetTargets(baseId, domain, targets)
    local board = Blackboard.GetOrCreate(baseId)
    local dom = normalizeDomain(domain)
    if not dom then return false end
    local entry = board.domains[dom]
    if not entry then
        entry = makeDomainState()
        board.domains[dom] = entry
    end
    entry.targets = {}
    entry.targetOrder = {}
    for _, target in ipairs(type(targets) == "table" and targets or {}) do
        if type(target) == "table" then
            local tKey = tostring(target.key or target.targetKey
                or (tostring(target.x or 0) .. ":" .. tostring(target.y or 0)
                    .. ":" .. tostring(target.z or 0)))
            if not entry.targets[tKey] then
                target.key = tKey
                entry.targets[tKey] = target
                entry.targetOrder[#entry.targetOrder + 1] = tKey
            end
        end
    end
    PCUtil.sort(entry.targetOrder, compareStringsAsc)
    entry.approxCount = #entry.targetOrder
    entry.revision = (tonumber(entry.revision) or 0) + 1
    board.revision = (tonumber(board.revision) or 0) + 1
    Blackboard.Revision = (tonumber(Blackboard.Revision) or 0) + 1
    return true
end

function Blackboard.GetTargets(baseId, domain)
    local board = Blackboard.Get(baseId)
    local dom = normalizeDomain(domain)
    local entry = board and dom and board.domains[dom] or nil
    if not entry then return {} end
    local out = {}
    for i = 1, #(entry.targetOrder or {}) do
        local item = entry.targets[entry.targetOrder[i]]
        if item then out[#out + 1] = item end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Bounded Known-Corpse Ledger (cap 128 per base; never calls IsoDeadBody:getItem)
-- ---------------------------------------------------------------------------
local function corpsePointKey(info)
    if info and info.key and tostring(info.key) ~= "" then
        return tostring(info.key)
    end
    if info and info.haulToken and tostring(info.haulToken) ~= "" then
        return "tok:" .. tostring(info.haulToken)
    end
    return tostring(math.floor(tonumber(info and info.x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(info and info.y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(info and info.z) or 0))
end

function Blackboard.RecordCorpseObserved(baseId, info)
    if type(info) ~= "table" then return nil, "INVALID_CORPSE_INFO" end
    local board = Blackboard.GetOrCreate(baseId)
    local key = corpsePointKey(info)
    local existing = board.knownCorpses[key]
    local at = nowMs()
    local hours = tonumber(info.observedWorldHours) or worldAgeHours()
    local record = {
        key = key,
        x = math.floor(tonumber(info.x) or 0),
        y = math.floor(tonumber(info.y) or 0),
        z = math.floor(tonumber(info.z) or 0),
        haulToken = info.haulToken,
        deathMarkerId = info.deathMarkerId,
        isPlayer = info.isPlayer == true,
        observedAt = existing and existing.observedAt or at,
        observedWorldHours = existing and existing.observedWorldHours or hours,
        updatedAt = at,
    }
    board.knownCorpses[key] = record
    if not existing then
        board.knownCorpseOrder[#board.knownCorpseOrder + 1] = key
        local cap = math.max(1, math.floor(
            tonumber(Blackboard.MAX_KNOWN_CORPSES_PER_BASE) or 128))
        while #board.knownCorpseOrder > cap do
            local evictedKey = table.remove(board.knownCorpseOrder, 1)
            if evictedKey then
                board.knownCorpses[evictedKey] = nil
            end
        end
    end
    local entry = board.domains.CORPSE_HAUL
    entry.approxCount = #board.knownCorpseOrder
    Blackboard.MarkDirty(baseId, "CORPSE_HAUL", "corpse_observed")
    return record
end

function Blackboard.RemoveKnownCorpse(baseId, key)
    local board = Blackboard.Get(baseId)
    key = tostring(key or "")
    if not board or key == "" or not board.knownCorpses[key] then
        return false
    end
    board.knownCorpses[key] = nil
    for i = #board.knownCorpseOrder, 1, -1 do
        if board.knownCorpseOrder[i] == key then
            table.remove(board.knownCorpseOrder, i)
            break
        end
    end
    board.domains.CORPSE_HAUL.approxCount = #board.knownCorpseOrder
    board.revision = (tonumber(board.revision) or 0) + 1
    Blackboard.Revision = (tonumber(Blackboard.Revision) or 0) + 1
    return true
end

function Blackboard.GetKnownCorpses(baseId)
    local board = Blackboard.Get(baseId)
    if not board then return {} end
    local out = {}
    for i = 1, #board.knownCorpseOrder do
        local item = board.knownCorpses[board.knownCorpseOrder[i]]
        if item then out[#out + 1] = item end
    end
    PCUtil.sort(out, compareCorpseEntries)
    return out
end

-- ---------------------------------------------------------------------------
-- Event-Driven Dirty Triggers
-- ---------------------------------------------------------------------------
local function pointInBounds(bounds, x, y, z)
    if type(bounds) ~= "table" then return false end
    local bx = tonumber(x) or 0
    local by = tonumber(y) or 0
    local bz = tonumber(z) or 0
    local minZ = tonumber(bounds.minZ or bounds.z or 0) or 0
    local maxZ = tonumber(bounds.maxZ or minZ) or minZ
    return bx >= (tonumber(bounds.minX) or 0)
        and bx <= (tonumber(bounds.maxX) or 0)
        and by >= (tonumber(bounds.minY) or 0)
        and by <= (tonumber(bounds.maxY) or 0)
        and bz >= minZ and bz <= maxZ
end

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

return Blackboard
