if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Coordinator = PNC.PersistenceCoordinator
local I = Coordinator.Internal
local RuntimeRole, StoreManager, Core, DOMAINS = I.RuntimeRole, I.StoreManager, I.Core, I.DOMAINS
local copy, hasEntries, nowMs, isSurvivorWorldDirty, getRegistryDirtyFlag =
    I.copy, I.hasEntries, I.nowMs, I.isSurvivorWorldDirty, I.getRegistryDirtyFlag
local validate, isDomainDirty, collectDirtyDomainList, snapshotInitialDirty, restoreInitialDirty, saveOneService, runDirtyDomainSaves =
    I.validate, I.isDomainDirty, I.collectDirtyDomainList, I.snapshotInitialDirty, I.restoreInitialDirty, I.saveOneService, I.runDirtyDomainSaves

function Coordinator.MarkDomainDirty(domainName, _reason)
    if domainName == nil or tostring(domainName) == "" then
        return false
    end
    local key = tostring(domainName)
    Coordinator.PendingDomains[key] = true
    Coordinator.Metrics.dirtyDomainMarks =
        (tonumber(Coordinator.Metrics.dirtyDomainMarks) or 0) + 1
    return true
end

function Coordinator.HasPendingWork()
    if (tonumber(Coordinator.PendingCommits) or 0) > 0 then
        return true
    end
    if hasEntries(Coordinator.PendingDomains) then
        return true
    end
    if getRegistryDirtyFlag() then
        return true
    end
    for i = 1, #DOMAINS do
        if isDomainDirty(DOMAINS[i]) then
            return true
        end
    end
    return false
end

function Coordinator.FlushNow(reason, options)
    options = type(options) == "table" and options or {}
    local valid, validationReason = validate()
    if not valid then return false, validationReason end

    local results = {}
    local initialDirty = snapshotInitialDirty()
    local function failure(why)
        restoreInitialDirty(initialDirty)
        Coordinator.LastFailure = {
            reason = tostring(why or "commit_failed"),
            operation = reason or "unspecified",
            at = nowMs(),
        }
        return false, Coordinator.LastFailure.reason
    end

    Coordinator.Metrics.immediateFlushes =
        (tonumber(Coordinator.Metrics.immediateFlushes) or 0) + 1

    local ok, why = runDirtyDomainSaves(results, reason or "immediate", false)
    if not ok then return failure(why) end

    if PNC.Registry and PNC.Registry.FlushDirty then
        -- Fault-containment boundary for full registry drain at save/shutdown.
        local flushed, flushCount = pcall(PNC.Registry.FlushDirty, {
            mode = "drain",
            now = nowMs(),
            includeSnapshotScan = true,
            flushCoreStore = true,
        })
        if not flushed then return failure(tostring(flushCount)) end
        results.npcs = { changed = (tonumber(flushCount) or 0) > 0 }
    end

    if PNC.Registry
        and PNC.Registry.CoreStoreDirty == true
        and PsychopatzCore
        and PsychopatzCore.Actors
        and PsychopatzCore.Actors.RuntimeStore
        and PsychopatzCore.Actors.RuntimeStore.Registry
        and type(PsychopatzCore.Actors.RuntimeStore.Save) == "function"
    then
        local storeSaved = PsychopatzCore.Actors.RuntimeStore.Save()
        if storeSaved then
            PNC.Registry.CoreStoreDirty = false
        end
    end

    if options.flushGlobal ~= false and PNC.Storage and PNC.Storage.FlushAll then
        local flushed, flushError = pcall(PNC.Storage.FlushAll)
        if not flushed then return failure(tostring(flushError)) end
        Coordinator.Metrics.globalSaveCalls =
            (tonumber(Coordinator.Metrics.globalSaveCalls) or 0) + 1
    end

    local coalesced = tonumber(Coordinator.PendingCommits) or 0
    if coalesced > 0 then
        Coordinator.Metrics.coalescedCommits =
            (tonumber(Coordinator.Metrics.coalescedCommits) or 0) + coalesced
    end
    Coordinator.PendingDomains = {}
    Coordinator.PendingCommits = 0
    Coordinator.LastCommit = {
        reason = reason or "unspecified",
        at = nowMs(),
        queued = false,
        immediate = true,
        results = copy(results),
    }
    return true, "committed", copy(Coordinator.LastCommit)
end

local COMBAT_PERSISTENCE_DEFER_MAX_MS = 15000

local function anyLiveNPCInCombatForPersistence()
    local reg = PNC.Registry
    local live = reg and reg.LiveByID or nil
    if type(live) ~= "table" or type(reg.Get) ~= "function" then
        return false
    end
    for npcId in pairs(live) do
        local rec = reg.Get(npcId)
        local rt = rec and rec.runtime or nil
        if rt and (
            rt.target ~= nil
            or rt.attackAction ~= nil
            or (rt.combatRetreat and rt.combatRetreat.phase ~= nil)
        ) then
            return true
        end
    end
    return false
end

function Coordinator.Pump(now, options)
    options = type(options) == "table" and options or {}
    now = tonumber(now) or nowMs()

    local inCombat = options.force ~= true
        and options.flushCoreStore ~= true
        and anyLiveNPCInCombatForPersistence()
    if inCombat
        and (now - (tonumber(Coordinator.LastPumpAt) or 0)) < COMBAT_PERSISTENCE_DEFER_MAX_MS
    then
        return false, "combat_deferred"
    end

    if PNC.Registry and type(PNC.Registry.PumpPhysicalCheckpoints) == "function" then
        PNC.Registry.PumpPhysicalCheckpoints(now)
    end

    if not Coordinator.HasPendingWork() then
        return false, "clean"
    end

    local intervalMs = math.max(1, tonumber(
        options.intervalMs
            or (PNC.Const and PNC.Const.PERSISTENCE_PUMP_INTERVAL_MS)
            or 3000
    ))
    if options.force ~= true
        and (now - (tonumber(Coordinator.LastPumpAt) or 0)) < intervalMs
    then
        return false, "throttled"
    end

    local valid, validationReason = validate(options.force == true)
    if not valid then
        Coordinator.LastFailure = {
            reason = tostring(validationReason or "validation_failed"),
            operation = "persistence_pump",
            at = now,
        }
        return false, Coordinator.LastFailure.reason
    end

    local pumpStartMs = nowMs()
    local results = {}
    local maxDomains = options.force == true and nil or (tonumber(options.maxDomains) or 1)
    local ok, why = runDirtyDomainSaves(results, "persistence_pump", true, maxDomains)
    if not ok then
        Coordinator.LastFailure = {
            reason = tostring(why or "pump_domain_save_failed"),
            operation = "persistence_pump",
            at = now,
        }
        return false, Coordinator.LastFailure.reason
    end

    local domainBudgetSpent = options.force ~= true
        and hasEntries(results)
        and (nowMs() - pumpStartMs) >= (tonumber(options.budgetMs) or 4)
    if not domainBudgetSpent
        and PNC.Registry
        and PNC.Registry.FlushDirty
        and (hasEntries(PNC.Registry.DirtyByID)
            or PNC.Registry.DirectoryDirty == true)
    then
        local maxRecords = tonumber(options.maxRecords)
            or (PNC.Const and PNC.Const.PERSISTENCE_PUMP_MAX_RECORDS)
            or 2
        local flushed, flushCount = pcall(PNC.Registry.FlushDirty, {
            mode = "pump",
            now = now,
            maxRecords = maxRecords,
            budgetMs = tonumber(options.budgetMs) or 5,
            includeSnapshotScan = false,
            flushCoreStore = false,
        })
        if not flushed then
            Coordinator.LastFailure = {
                reason = tostring(flushCount),
                operation = "persistence_pump",
                at = now,
            }
            return false, Coordinator.LastFailure.reason
        end
        results.npcs = { changed = (tonumber(flushCount) or 0) > 0 }
    end

    -- Dedicated / coop servers do not fire Events.OnSave; when an explicit
    -- durable order transition (such as Go Home / Follow) marks "coreActors",
    -- flush the dirty Core actor bucket on this bounded pump pass instead of
    -- waiting up to 60s for the next periodic checkpoint. Routine background
    -- pumps without an explicit coreActors mark never rewrite RuntimeStore.
    local isDedicated = RuntimeRole.IsServer()
    local explicitCoreFlush = Coordinator.PendingDomains.coreActors == true
        or options.flushCoreStore == true
    if isDedicated
        and explicitCoreFlush
        and PNC.Registry
        and PNC.Registry.CoreStoreDirty == true
        and PsychopatzCore
        and PsychopatzCore.Actors
        and PsychopatzCore.Actors.RuntimeStore
        and PsychopatzCore.Actors.RuntimeStore.Registry
        and type(PsychopatzCore.Actors.RuntimeStore.Save) == "function"
    then
        local saveOK, storeSaved = pcall(PsychopatzCore.Actors.RuntimeStore.Save)
        if saveOK and storeSaved then
            PNC.Registry.CoreStoreDirty = false
            Coordinator.LastCoreStoreFlushAt = now
            results.coreActors = { changed = true }
        end
    end

    Coordinator.LastPumpAt = now
    Coordinator.Metrics.pumpRuns =
        (tonumber(Coordinator.Metrics.pumpRuns) or 0) + 1
    local coalesced = tonumber(Coordinator.PendingCommits) or 0
    if coalesced > 0 then
        Coordinator.Metrics.coalescedCommits =
            (tonumber(Coordinator.Metrics.coalescedCommits) or 0) + coalesced
    end
    Coordinator.PendingCommits = 0

    local remainingPending = {}
    for i = 1, #DOMAINS do
        local spec = DOMAINS[i]
        if results[spec.name] == nil and isDomainDirty(spec) then
            remainingPending[spec.name] = true
        end
    end
    if PNC.Registry
        and (hasEntries(PNC.Registry.DirtyByID)
            or PNC.Registry.DirectoryDirty == true
            or PNC.Registry.CoreStoreDirty == true)
    then
        remainingPending.npcs = true
        if isDedicated and explicitCoreFlush and results.coreActors == nil
            and (hasEntries(PNC.Registry.DirtyByID)
                or PNC.Registry.CoreStoreDirty == true)
        then
            remainingPending.coreActors = true
        end
    end
    Coordinator.PendingDomains = remainingPending

    local summary = {
        at = now,
        pumped = true,
        coalesced = coalesced,
        results = results,
    }
    Coordinator.LastPumpSummary = summary
    return true, "pumped", copy(summary)
end

function Coordinator.Commit(reason, options)
    options = type(options) == "table" and options or {}
    local immediate = reason == "world_save"
        or reason == "server_checkpoint"
        or reason == "server_shutdown"
        or options.immediate == true
        or options.flushGlobal == true
    if immediate then
        Coordinator.Metrics.logicalCommits =
            (tonumber(Coordinator.Metrics.logicalCommits) or 0) + 1
        return Coordinator.FlushNow(reason, options)
    end

    local valid, validationReason = validate()
    if not valid then return false, validationReason end

    Coordinator.Metrics.logicalCommits =
        (tonumber(Coordinator.Metrics.logicalCommits) or 0) + 1

    local dirtyDomains = collectDirtyDomainList()
    for i = 1, #dirtyDomains do
        Coordinator.MarkDomainDirty(dirtyDomains[i], reason)
    end
    Coordinator.PendingCommits = (tonumber(Coordinator.PendingCommits) or 0) + 1
    Coordinator.LastCommit = {
        reason = reason or "unspecified",
        at = nowMs(),
        queued = true,
        immediate = false,
        dirtyDomains = dirtyDomains,
    }
    return true, "queued", copy(Coordinator.LastCommit)
end

local function onSave()
    local retired = 0
    local deferred = 0
    local retireReason = "unavailable"
    local presence = PNC.Presence

    -- GameWindow fires OnSave before cell/PopMan persistence. Remove the
    -- physical PNC carriers first so the durable registry is what survives
    -- restart, not a second native zombie-population copy.
    if presence and presence.RetireLiveBodiesForWorldSave then
        local callOK
        callOK, retired, deferred, retireReason = pcall(
            presence.RetireLiveBodiesForWorldSave,
            "world_save_retire"
        )
        if not callOK then
            retireReason = tostring(retired)
            retired = 0
            deferred = 0
            if Core and Core.LogWarn then
                Core.LogWarn("PNC pre-save body retirement failed reason="
                    .. tostring(retireReason))
            end
        elseif (tonumber(deferred) or 0) > 0
            and Core and Core.LogWarn
        then
            Core.LogWarn("PNC pre-save body retirement deferred="
                .. tostring(deferred)
                .. " retired=" .. tostring(retired)
                .. " reason=" .. tostring(retireReason))
        end
    end

    Coordinator.LastPreSaveRetirement = {
        retired = tonumber(retired) or 0,
        deferred = tonumber(deferred) or 0,
        reason = tostring(retireReason or "unknown"),
        at = nowMs(),
    }

    local ok, reason = Coordinator.Commit("world_save")
    if not ok and Core and Core.LogWarn then
        Core.LogWarn("PNC world-save commit failed reason="
            .. tostring(reason or "unknown"))
    end
end

local function onUnifiedSave(reason)
    if reason == "on_save" then
        onSave()
        return
    end
    if not Coordinator.HasPendingWork() then return end
    local ok, commitReason = Coordinator.Commit("server_checkpoint", { immediate = true, flushGlobal = false })
    if not ok and Core and Core.LogWarn then
        Core.LogWarn("PNC server checkpoint commit failed reason="
            .. tostring(commitReason or "unknown"))
    end
end


I.onSave = onSave
I.onUnifiedSave = onUnifiedSave
