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


local I = Blackboard.Internal or {}
Blackboard.Internal = I
I.PCUtil = PCUtil
I.nowMs = nowMs
I.worldAgeHours = worldAgeHours
I.compareStringsAsc = compareStringsAsc
I.normalizeDomain = normalizeDomain
I.pointInBounds = pointInBounds
I.makeDomainState = makeDomainState
I.recomputeDirtyCount = recomputeDirtyCount

require "PNC/Production/PNC_WorkBlackboard_Scans"

return Blackboard
