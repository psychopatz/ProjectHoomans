-- Bounded world-effect retry, reconciliation, and server pump.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Service = PNC.WorldEffectService
local Internal = Service.Internal
local Repository = Internal.Repository or PNC.WorkRepository
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local now = Internal.Now
local worldAgeHours = Internal.WorldAgeHours
local copy = Internal.Copy
local markDirty = Internal.MarkDirty
local pending = Internal.Pending
local effectsFor = Internal.EffectsFor
local indexOwner = Internal.IndexOwner
local removeEntry = Internal.RemoveEntry
local listProviderOwners = Internal.ListProviderOwners
local squareAt = Internal.SquareAt

local function compareKeysAsc(left, right)
    return tostring(left) < tostring(right)
end

local function recordRecentTerminal(entry, state, reason, at, currentHours)
    Service.Runtime.recentHistory = Service.Runtime.recentHistory or {}
    local history = Service.Runtime.recentHistory
    local effect = entry and entry.effect or {}
    local owner = entry and entry.owner or {}
    local endpoints = {}
    for _, point in ipairs(entry and entry.points or {}) do
        endpoints[#endpoints + 1] = {
            role = point.role, x = point.x, y = point.y, z = point.z,
            chunkKey = point.chunkKey,
        }
    end
    history[#history + 1] = {
        effectId = tostring(effect.id or effect.effectId or entry.key or ""),
        providerID = tostring(entry and entry.providerID or ""),
        ownerID = tostring(entry and entry.ownerID or ""),
        operation = owner.operation or effect.operation,
        kind = effect.kind,
        state = tostring(state or effect.state or "APPLIED"),
        orderStatus = owner.status,
        workerID = effect.workerID or owner.workerId or owner.npcId,
        priority = owner.priority,
        createdAt = effect.createdAt,
        createdWorldHours = effect.createdWorldHours,
        updatedAt = at,
        appliedAt = state == "APPLIED" and at or effect.appliedAt,
        worldAgeHours = currentHours,
        attempts = tonumber(effect.attempts) or 0,
        lastReason = tostring(reason or effect.lastReason or state or ""),
        endpoints = endpoints,
        chunkKeys = copy(entry and entry.chunkKeys or {}),
    }
    local limit = math.max(1, math.floor(
        tonumber(Service.RECENT_HISTORY_LIMIT) or 20))
    while #history > limit do
        table.remove(history, 1)
    end
end

local function pruneTerminalEffect(entry)
    if not entry then return false end
    local provider = Service.Providers[entry.providerID]
    local pruned = false
    if provider and type(provider.PruneEffect) == "function" then
        pruned = provider.PruneEffect(entry.owner, entry.effect) == true
    end
    removeEntry(entry.key)
    return pruned
end

local function repairLegacyZombifiedEffects(providerID, provider, owner, at)
    if tostring(providerID or "") ~= "WORK_ORDER"
        or type(owner) ~= "table"
        or tostring(owner.status or "") ~= "WORLD_EFFECT_PENDING"
    then
        return 0
    end
    local repaired = 0
    for _, effect in ipairs(effectsFor(provider, owner)) do
        if type(effect) == "table"
            and tostring(effect.state or "") == "APPLIED"
        then
            effect.state = "PENDING"
            effect.nextRetryAt = 0
            effect.nextRetryHours = 0
            effect.waitReason = "LEGACY_ZOMBIE_EFFECT_REPAIRED"
            effect.lastReason = "LEGACY_ZOMBIE_EFFECT_REPAIRED"
            effect.updatedAt = at
            repaired = repaired + 1
        end
    end
    if repaired > 0 then
        markDirty(provider, owner)
    end
    return repaired
end

local function scheduleRetry(entry, reason, at, currentHours)
    local effect = entry.effect
    local attempts = (tonumber(effect.attempts) or 0) + 1
    local backoffFactor = 2 ^ math.min(attempts - 1, 4)
    local delay = Service.RETRY_BASE_MS * backoffFactor
    effect.attempts = attempts
    effect.nextRetryAt = at + math.min(Service.RETRY_MAX_MS, delay)
    effect.lastAttemptAt = at
    if currentHours ~= nil then
        local baseHours = tonumber(Service.RETRY_BASE_HOURS) or (1 / 60)
        local maxHours = tonumber(Service.RETRY_MAX_HOURS) or (15 / 60)
        effect.nextRetryHours = currentHours
            + math.min(maxHours, baseHours * backoffFactor)
        effect.lastAttemptHours = currentHours
        effect.updatedHours = currentHours
    end
    effect.lastReason = tostring(reason or "WORLD_EFFECT_RETRY")
    effect.waitReason = effect.lastReason
    effect.updatedAt = at
    markDirty(Service.Providers[entry.providerID], entry.owner)
end

local function applyEntry(entry, at)
    local effect = entry.effect
    local currentHours = worldAgeHours()
    local handler = Service.Handlers[tostring(effect.kind or "")]
    if not handler then
        effect.state = "FAILED"
        effect.lastReason = "WORLD_EFFECT_HANDLER_MISSING"
        effect.updatedAt = at
        if currentHours ~= nil then effect.updatedHours = currentHours end
        markDirty(Service.Providers[entry.providerID], entry.owner)
        recordRecentTerminal(entry, "FAILED", effect.lastReason, at, currentHours)
        pruneTerminalEffect(entry)
        return false
    end
    effect.lastAttemptAt = at
    if currentHours ~= nil then effect.lastAttemptHours = currentHours end
    local first, second, third = handler.Apply(entry.owner, effect, {
        providerID = entry.providerID, ownerID = entry.ownerID,
        service = Service, worldAgeHours = currentHours,
    })
    local resultTable = type(first) == "table" and first
        or (type(second) == "table" and second or nil)
    local detail = type(second) == "string" and second
        or (type(third) == "string" and third or nil)
    local status
    if resultTable then
        detail = resultTable.reason or resultTable.detail or detail
        status = tostring(resultTable.status or "")
        if status == "" then
            if resultTable.ok == true then
                status = "APPLIED"
            elseif resultTable.state == "CONFLICT"
                or resultTable.state == "FAILED"
                or resultTable.state == "CANCELLED"
                or resultTable.state == "TERMINAL_DROP"
            then
                status = "TERMINAL_DROP"
            else
                status = "RETRY_WAIT"
            end
        end
        if status == "APPLIED" then
            if tostring(effect.state or "") ~= "APPLIED" then
                effect.state = "APPLIED"
                effect.appliedAt = at
                if currentHours ~= nil then
                    effect.appliedHours = currentHours
                end
            end
            effect.waitReason = nil
            effect.lastReason = tostring(detail or "APPLIED")
            effect.updatedAt = at
            if currentHours ~= nil then effect.updatedHours = currentHours end
            markDirty(Service.Providers[entry.providerID], entry.owner)
            recordRecentTerminal(entry, "APPLIED", effect.lastReason, at,
                currentHours)
            pruneTerminalEffect(entry)
            return true
        end
        if status == "TERMINAL_DROP" then
            local terminalState = tostring(resultTable.state or "TERMINAL_DROP")
            effect.state = terminalState
            effect.waitReason = nil
            effect.lastReason = tostring(detail or terminalState)
            effect.updatedAt = at
            if currentHours ~= nil then effect.updatedHours = currentHours end
            markDirty(Service.Providers[entry.providerID], entry.owner)
            recordRecentTerminal(entry, terminalState, effect.lastReason, at,
                currentHours)
            pruneTerminalEffect(entry)
            return false
        end
        -- Strict RETRY_WAIT: never overwrite effect.state to APPLIED.
        effect.state = "PENDING"
        scheduleRetry(entry, detail or "WORLD_EFFECT_RETRY", at, currentHours)
        return false
    end
    -- Backward-safe handling for earlier (ok, detail) handlers.
    if first == true then
        if tostring(detail or "") == "WORLD_EFFECT_PENDING" then
            effect.state = "PENDING"
            scheduleRetry(entry, detail, at, currentHours)
            return false
        end
        if tostring(effect.state or "") ~= "APPLIED" then
            effect.state = "APPLIED"
            effect.appliedAt = at
            if currentHours ~= nil then effect.appliedHours = currentHours end
        end
        effect.waitReason = nil
        effect.lastReason = tostring(detail or "APPLIED")
        effect.updatedAt = at
        if currentHours ~= nil then effect.updatedHours = currentHours end
        markDirty(Service.Providers[entry.providerID], entry.owner)
        recordRecentTerminal(entry, "APPLIED", effect.lastReason, at,
            currentHours)
        pruneTerminalEffect(entry)
        return true
    end
    local state = tostring(effect.state or "PENDING")
    if state == "CONFLICT" or state == "FAILED"
        or state == "CANCELLED" or state == "TERMINAL_DROP"
    then
        effect.lastReason = tostring(detail or state)
        effect.updatedAt = at
        if currentHours ~= nil then effect.updatedHours = currentHours end
        markDirty(Service.Providers[entry.providerID], entry.owner)
        recordRecentTerminal(entry, state, effect.lastReason, at, currentHours)
        pruneTerminalEffect(entry)
        return false
    end
    effect.state = "PENDING"
    scheduleRetry(entry, detail or "WORLD_EFFECT_RETRY", at, currentHours)
    return false
end

local function due(entry, at, currentHours)
    if currentHours ~= nil and entry.effect.nextRetryHours ~= nil then
        return (tonumber(entry.effect.nextRetryHours) or 0) <= currentHours
    end
    return (tonumber(entry.effect.nextRetryAt) or 0) <= at
end

local function candidateKeys(point, at, currentHours)
    local keys = {}
    if point then
        for key in pairs(Service.Runtime.byPoint[point] or {}) do
            keys[#keys + 1] = key
        end
    else
        for key, entry in pairs(Service.Runtime.entries) do
            if due(entry, at, currentHours) then keys[#keys + 1] = key end
        end
    end
    PCUtil.sort(keys, compareKeysAsc)
    return keys
end

function Service.RebuildIndex()
    Service.Runtime.entries = {}
    Service.Runtime.byPoint = {}
    Service.Runtime.byChunk = {}
    Service.Runtime.byOwner = {}
    if Repository and type(Repository.Load) == "function" then
        Repository.Load()
    end
    local at = now()
    for providerID, provider in pairs(Service.Providers) do
        for _, owner in ipairs(listProviderOwners(provider)) do
            repairLegacyZombifiedEffects(providerID, provider, owner, at)
            indexOwner(providerID, owner, false)
        end
    end
    Service.Runtime.indexed = true
    return true
end

function Service.DrainDirtyChunks(at, limit)
    at = tonumber(at) or now()
    limit = math.max(1, math.floor(tonumber(limit)
        or tonumber(Service.MAX_EFFECTS_PER_TICK) or 4))
    local dirtyChunks = Service.Runtime.dirtyChunks
    if type(dirtyChunks) ~= "table" then return 0, 0 end
    local chunkKeys = {}
    for cKey, dirty in pairs(dirtyChunks) do
        if dirty == true then chunkKeys[#chunkKeys + 1] = cKey end
    end
    if #chunkKeys == 0 then
        Service.Runtime.dirtyChunkCount = 0
        return 0, 0
    end
    if not Service.Runtime.indexed then Service.RebuildIndex() end
    PCUtil.sort(chunkKeys, compareKeysAsc)
    local applied, visited = 0, 0
    local visitedKeys = {}
    for chunkIdx = 1, #chunkKeys do
        if visited >= limit then break end
        local cKey = chunkKeys[chunkIdx]
        local bucket = Service.Runtime.byChunk and Service.Runtime.byChunk[cKey]
        if not bucket then
            dirtyChunks[cKey] = nil
        else
            local keys = {}
            for key in pairs(bucket) do
                if not visitedKeys[key] then keys[#keys + 1] = key end
            end
            PCUtil.sort(keys, compareKeysAsc)
            local completedChunk = true
            for keyIdx = 1, #keys do
                if visited >= limit then
                    completedChunk = false
                    break
                end
                local key = keys[keyIdx]
                visitedKeys[key] = true
                local entry = Service.Runtime.entries[key]
                if entry and pending(entry.effect,
                    Service.Providers[entry.providerID], entry.owner)
                then
                    visited = visited + 1
                    if applyEntry(entry, at) then applied = applied + 1 end
                    indexOwner(entry.providerID, entry.owner, false)
                end
            end
            if completedChunk then
                dirtyChunks[cKey] = nil
            end
        end
    end
    local remaining = 0
    for _, dirty in pairs(dirtyChunks) do
        if dirty == true then remaining = remaining + 1 end
    end
    Service.Runtime.dirtyChunkCount = remaining
    return applied, visited
end

function Service.Reconcile(at, point, limit, bypassRetry)
    at = tonumber(at) or now()
    local currentHours = worldAgeHours()
    limit = math.max(1, math.floor(tonumber(limit)
        or (point and Service.MAX_APPLIES_PER_LOAD
            or Service.MAX_APPLIES_PER_PUMP)))
    if not Service.Runtime.indexed then Service.RebuildIndex() end
    local applied, visited = 0, 0
    for _, key in ipairs(candidateKeys(point, at, currentHours)) do
        if visited >= limit then break end
        local entry = Service.Runtime.entries[key]
        if entry and pending(entry.effect, Service.Providers[entry.providerID],
            entry.owner) and (bypassRetry == true or due(entry, at, currentHours))
        then
            visited = visited + 1
            if applyEntry(entry, at) then applied = applied + 1 end
            indexOwner(entry.providerID, entry.owner, false)
        end
    end
    return applied, visited
end

function Service.Pump(at)
    at = tonumber(at) or now()
    local budget = math.max(1, math.floor(
        tonumber(Service.MAX_EFFECTS_PER_TICK) or 4))
    local applied, visited = 0, 0
    if (tonumber(Service.Runtime.dirtyChunkCount) or 0) > 0 then
        applied, visited = Service.DrainDirtyChunks(at, budget)
    end
    local remaining = budget - visited
    if remaining <= 0 then return applied end
    if at < (tonumber(Service.Runtime.nextPumpAt) or 0) then return applied end
    Service.Runtime.nextPumpAt = at + Service.PUMP_INTERVAL_MS
    local retryApplied = Service.Reconcile(at, nil, remaining)
    return applied + (tonumber(retryApplied) or 0)
end

function Service.GetRecentHistory()
    return Service.Runtime.recentHistory or {}
end

---Debug action: immediately reconciles all currently loaded pending effects,
---bypassing retry backoff. Only invoked on explicit debug action.
function Service.ForceReconcileLoaded(at, limit)
    at = tonumber(at) or now()
    limit = math.max(1, math.min(64, math.floor(tonumber(limit) or 32)))
    if not Service.Runtime.indexed then Service.RebuildIndex() end
    local keys = {}
    for key, entry in pairs(Service.Runtime.entries or {}) do
        if entry and pending(entry.effect, Service.Providers[entry.providerID],
            entry.owner)
        then
            local anyLoaded = false
            for _, point in ipairs(entry.points or {}) do
                local loaded = Service.IsPointLoaded(point.x, point.y, point.z)
                if loaded then anyLoaded = true; break end
            end
            if anyLoaded then
                keys[#keys + 1] = key
            end
        end
    end
    PCUtil.sort(keys, compareKeysAsc)
    local applied, visited = 0, 0
    for i = 1, math.min(#keys, limit) do
        local entry = Service.Runtime.entries[keys[i]]
        if entry and pending(entry.effect, Service.Providers[entry.providerID],
            entry.owner)
        then
            visited = visited + 1
            if applyEntry(entry, at) then applied = applied + 1 end
            indexOwner(entry.providerID, entry.owner, false)
        end
    end
    local remaining = 0
    for _ in pairs(Service.Runtime.entries or {}) do
        remaining = remaining + 1
    end
    return {
        applied = applied,
        visited = visited,
        remainingPending = remaining,
    }
end

function Service.IsPointLoaded(x, y, z)
    local square, reason = squareAt(x, y, z)
    return square ~= nil, reason
end
