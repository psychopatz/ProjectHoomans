-- Short-lived per-NPC perception frames. A frame performs one spatial query
-- and reuses its distance/visibility work across targeting and combat tactics.

PNC = PNC or {}
PNC.Perception = PNC.Perception or {}

local Perception = PNC.Perception
local Core = PNC.Core
local Const = PNC.Const
local CoreUtil = PsychopatzCore and PsychopatzCore.Util or nil
local BUDGETED_LOS_OPTS = { budgeted = true }

local function compareEntriesByDistSq(left, right)
    return left.distSq < right.distSq
end

local sortScratch = {}

local function sortEntriesByDistSq(entries)
    local util = CoreUtil or (PsychopatzCore and PsychopatzCore.Util) or nil
    if util and type(util.sort) == "function" then
        CoreUtil = util
        return util.sort(entries, compareEntriesByDistSq)
    end
    local n = #entries
    if n <= 1 then return entries end
    -- Small arrays: insertion sort; larger arrays (e.g. 170 indoor zombies):
    -- iterative bottom-up merge sort (O(n log n), Kahlua2-safe, zero allocs).
    if n <= 16 then
        for i = 2, n do
            local current = entries[i]
            local j = i - 1
            while j >= 1 and current.distSq < entries[j].distSq do
                entries[j + 1] = entries[j]
                j = j - 1
            end
            entries[j + 1] = current
        end
        return entries
    end
    local width = 1
    while width < n do
        local left = 1
        while left <= n do
            local mid = math.min(left + width - 1, n)
            local right = math.min(left + (width * 2) - 1, n)
            local i = left
            local j = mid + 1
            local k = left
            while i <= mid and j <= right do
                if entries[i].distSq <= entries[j].distSq then
                    sortScratch[k] = entries[i]
                    i = i + 1
                else
                    sortScratch[k] = entries[j]
                    j = j + 1
                end
                k = k + 1
            end
            while i <= mid do
                sortScratch[k] = entries[i]
                i = i + 1
                k = k + 1
            end
            while j <= right do
                sortScratch[k] = entries[j]
                j = j + 1
                k = k + 1
            end
            for idx = left, right do
                entries[idx] = sortScratch[idx]
            end
            left = left + (width * 2)
        end
        width = width * 2
    end
    for idx = n + 1, #sortScratch do
        sortScratch[idx] = nil
    end
    return entries
end

local function ensureScratch(record)
    local rt = record.runtime
    if not rt then
        rt = {}
        record.runtime = rt
    end
    local scratch = rt._perceptionScratch
    if not scratch then
        scratch = {
            entries = {},
            entryPool = {},
            visibleEntries = {},
            visiblePool = {},
            filtered = {},
            frame = {},
        }
        rt._perceptionScratch = scratch
    end
    return scratch
end

local function isActualZombieBody(zombie)
    if type(Perception.IsActualZombieBody) == "function" then
        return Perception.IsActualZombieBody(zombie) == true
    end
    -- Keep this module safe when a focused harness loads it without the
    -- ordered PNC_Perception composition. The production path always uses
    -- the registry-aware classifier above.
    return not Core.IsManagedNPCBody(zombie)
end

local function frameRadius(requested)
    return math.max(
        tonumber(requested) or 0,
        tonumber(Const.ZOMBIE_TARGET_RADIUS) or 12,
        tonumber(Const.ROAM_TARGET_RADIUS) or 12,
        tonumber(Const.COMBAT_HORDE_RADIUS) or 5.5
    )
end

local function frameIsReusable(frame, record, radius, now)
    local tolerance = tonumber(Const.PERCEPTION_FRAME_MOVE_TOLERANCE) or 1.5
    if not frame or now >= (tonumber(frame.expiresAt) or 0)
        or (tonumber(frame.radius) or 0) < radius
        or tonumber(frame.z) ~= tonumber(record.z)
    then
        return false
    end
    return Core.DistanceSq(frame.x, frame.y, record.x, record.y)
        <= tolerance * tolerance
end

local function buildFrame(record, radius, now)
    local tolerance = tonumber(Const.PERCEPTION_FRAME_MOVE_TOLERANCE) or 1.5
    local frameMs = tonumber(Const.PERCEPTION_FRAME_MS) or 400
    local cellX = math.floor((tonumber(record.x) or 0) / 4)
    local cellY = math.floor((tonumber(record.y) or 0) / 4)
    local cellZ = math.floor(tonumber(record.z) or 0)
    local cacheKey = "cell:" .. tostring(cellX) .. ":" .. tostring(cellY) .. ":" .. tostring(cellZ)
    local candidates = Perception.GetZombieCandidatesAt
        and Perception.GetZombieCandidatesAt(
            (cellX + 0.5) * 4,
            (cellY + 0.5) * 4,
            cellZ,
            radius + 3,
            cacheKey,
            frameMs,
            math.max(tolerance, 3),
            now
        ) or {}
    local scratch = ensureScratch(record)
    local entries = scratch.entries
    local entryPool = scratch.entryPool
    local count = 0
    local radiusSq = radius * radius
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local rz = tonumber(record.z) or 0
    local actualCheck = type(Perception.IsActualZombieBody) == "function"
        and Perception.IsActualZombieBody or nil
    local i
    local zombie
    local dx
    local dy
    local distSq
    local entry
    for i = 1, #candidates do
        zombie = candidates[i]
        if zombie
            and not zombie:isDead()
            and (actualCheck and actualCheck(zombie) == true
                or (not actualCheck and not Core.IsManagedNPCBody(zombie)))
        then
            local zz = zombie:getZ()
            if zz - rz < 1 and rz - zz < 1 then
                dx = zombie:getX() - rx
                dy = zombie:getY() - ry
                distSq = (dx * dx) + (dy * dy)
                if distSq <= radiusSq then
                    count = count + 1
                    entry = entryPool[count]
                    if not entry then
                        entry = {}
                        entryPool[count] = entry
                    end
                    entry.zombie = zombie
                    entry.distSq = distSq
                    entries[count] = entry
                end
            end
        end
    end
    for idx = #entries, count + 1, -1 do
        entries[idx] = nil
    end
    if count > 1 then
        sortEntriesByDistSq(entries)
    end
    local frame = scratch.frame
    frame.x = record.x
    frame.y = record.y
    frame.z = record.z
    frame.radius = radius
    frame.entries = entries
    frame.visibleEntries = nil
    frame.coneRejectedCount = 0
    frame.createdAt = now
    frame.expiresAt = now + frameMs
    return frame
end

function Perception.InvalidateFrame(record)
    if record and record.runtime then
        record.runtime.perceptionFrame = nil
    end
end

function Perception.GetZombieFrame(record, requestedRadius)
    local now
    local radius
    local frame
    if not record then return nil end
    record.runtime = record.runtime or {}
    now = Core.Now()
    radius = frameRadius(requestedRadius)
    frame = record.runtime.perceptionFrame
    if frameIsReusable(frame, record, radius, now) then
        return frame
    end
    frame = buildFrame(record, radius, now)
    record.runtime.perceptionFrame = frame
    return frame
end

local function zombieEntryId(zombie)
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    if modData and modData.PNC_ZombieID ~= nil then
        return tostring(modData.PNC_ZombieID)
    end
    if PNC.SpatialIndex and type(PNC.SpatialIndex.GetZombieID) == "function" and zombie then
        local zId = PNC.SpatialIndex.GetZombieID(zombie)
        if zId ~= nil then return tostring(zId) end
    end
    return nil
end

local function ensureVisibleEntries(record, frame)
    local output
    local limit
    local startIndex
    local lastChecked
    local i
    local entry
    local visible
    local visibilityKind
    local recent
    local recentID
    local attackerID
    local activeTargetID
    local zId
    local svc
    local observer
    local profile
    local coneRejected = 0
    local checked = 0
    local losCount = 0
    if not frame then return nil end
    if not frame.visibleEntries then
        local scratch = ensureScratch(record)
        output = scratch.visibleEntries
        local now = Core and Core.Now and Core.Now() or 0
        -- Same-tick deferral guard: if an earlier call on this exact tick
        -- already hit the per-tick LOS budget with 0 visible entries, avoid
        -- re-looping all candidates again until the next tick.
        if frame.visibleDeferredAt == now then
            return output
        end
        local visiblePool = scratch.visiblePool
        local outCount = 0
        limit = math.max(1, math.floor(
            tonumber(Const.PERCEPTION_LOS_MAX_CANDIDATES) or 6
        ))
        startIndex = math.max(
            1,
            math.floor(
                tonumber(record.runtime.perceptionLosCursor) or 1
            )
        )
        if startIndex > #frame.entries then startIndex = 1 end
        recent = record.runtime and record.runtime.recentThreat or nil
        recentID = recent and recent.kind == "zombie"
            and tostring(recent.id or "") or nil
        attackerID = record.runtime and record.runtime.zombieAttacker
            and tostring(record.runtime.zombieAttacker.zombieId or "") or nil
        activeTargetID = record.runtime and record.runtime.target
            and record.runtime.target.kind == "zombie"
            and tostring(record.runtime.target.zombieId or "") or nil
        svc = PNC.PerceptionService
        observer = PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id) or nil
        profile = svc and type(svc.GetProfile) == "function"
            and svc.GetProfile(record) or nil
        local useConeFilter = svc
            and type(svc.PassesBodyVisionCone) == "function"
        local totalEntries = #frame.entries
        local budgetDeferred = false
        lastChecked = startIndex - 1
        while checked < totalEntries and losCount < limit do
            i = ((startIndex + checked - 1) % totalEntries) + 1
            checked = checked + 1
            lastChecked = i
            entry = frame.entries[i]
            zId = zombieEntryId(entry.zombie)
            local isEngaged = zId ~= nil and (
                zId == recentID or zId == attackerID or zId == activeTargetID
                or (Perception.IsWarnedThreat ~= nil
                    and Perception.IsWarnedThreat(record, "zombie", zId) == true)
            )
            local inCone = true
            if useConeFilter then
                inCone = svc.PassesBodyVisionCone(
                    record,
                    entry.zombie,
                    profile,
                    observer,
                    { radius = frame.radius, bypassCone = isEngaged }
                )
            end
            if not inCone then
                coneRejected = coneRejected + 1
            else
                losCount = losCount + 1
                visible, visibilityKind = Perception.CanSeeWorldObject(
                    record,
                    entry.zombie,
                    BUDGETED_LOS_OPTS
                )
                if visibilityKind == "los_budget_deferred" then
                    budgetDeferred = true
                    lastChecked = i - 1
                    break
                end
                if visible then
                    outCount = outCount + 1
                    local visEntry = visiblePool[outCount]
                    if not visEntry then
                        visEntry = {}
                        visiblePool[outCount] = visEntry
                    end
                    visEntry.zombie = entry.zombie
                    visEntry.distSq = entry.distSq
                    visEntry.visibilityKind = visibilityKind
                    output[outCount] = visEntry
                end
            end
        end
        frame.coneRejectedCount = coneRejected
        if outCount <= 0 and totalEntries > 0 and lastChecked < totalEntries then
            record.runtime.perceptionLosCursor = math.max(1, lastChecked + 1)
        else
            record.runtime.perceptionLosCursor = 1
        end
        if recentID and recentID ~= "" then
            local alreadyIncluded = false
            for j = 1, outCount do
                if zombieEntryId(output[j].zombie) == recentID then
                    alreadyIncluded = true
                    break
                end
            end
            if not alreadyIncluded then
                for k = 1, totalEntries do
                    entry = frame.entries[k]
                    if zombieEntryId(entry.zombie) == recentID then
                        visible, visibilityKind = Perception.CanSeeWorldObject(
                            record,
                            entry.zombie
                        )
                        if visible then
                            outCount = outCount + 1
                            local visEntry = visiblePool[outCount]
                            if not visEntry then
                                visEntry = {}
                                visiblePool[outCount] = visEntry
                            end
                            visEntry.zombie = entry.zombie
                            visEntry.distSq = entry.distSq
                            visEntry.visibilityKind = visibilityKind
                            output[outCount] = visEntry
                        end
                        break
                    end
                end
            end
        end
        for idx = #output, outCount + 1, -1 do
            output[idx] = nil
        end
        -- Do not seal an empty visibleEntries result for 400ms when the scan
        -- was cut short by the per-tick LOS budget; stamp same-tick deferral
        -- so this tick doesn't re-loop, while letting the next tick retry.
        if budgetDeferred and outCount == 0 then
            frame.visibleDeferredAt = now
            return output
        end
        frame.visibleDeferredAt = nil
        frame.visibleEntries = output
    end
    return frame.visibleEntries
end

function Perception.GetVisibleZombieEntries(record, requestedRadius)
    local frame = Perception.GetZombieFrame(record, requestedRadius)
    local visibleEntries = ensureVisibleEntries(record, frame)
    if not visibleEntries then return {} end
    local reqRad = tonumber(requestedRadius)
        or tonumber(Const.ZOMBIE_TARGET_RADIUS)
        or 12
    local requestedRadiusSq = reqRad * reqRad
    local scratch = ensureScratch(record)
    local filtered = scratch.filtered
    local count = 0
    local i
    local entry
    for i = 1, #visibleEntries do
        entry = visibleEntries[i]
        if entry.distSq <= requestedRadiusSq then
            count = count + 1
            filtered[count] = entry
        end
    end
    for idx = #filtered, count + 1, -1 do
        filtered[idx] = nil
    end
    return filtered
end

function Perception.CountVisibleZombiesInFrame(record, requestedRadius)
    local frame = Perception.GetZombieFrame(record, requestedRadius)
    local visibleEntries = ensureVisibleEntries(record, frame)
    if not visibleEntries then return 0 end
    local requestedRadiusSq = (tonumber(requestedRadius)
        or tonumber(Const.ZOMBIE_TARGET_RADIUS)
        or 12) ^ 2
    local count = 0
    local i
    for i = 1, #visibleEntries do
        if visibleEntries[i].distSq <= requestedRadiusSq then
            count = count + 1
        end
    end
    return count
end

function Perception.CountZombiesInFrame(record, radius)
    local frame = Perception.GetZombieFrame(record, radius)
    local radiusSq = (tonumber(radius) or 0) ^ 2
    local count = 0
    local i
    if not frame then return 0 end
    for i = 1, #frame.entries do
        if frame.entries[i].distSq <= radiusSq then
            count = count + 1
        else
            break
        end
    end
    return count
end
