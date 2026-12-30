local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const

local function finalizeRehydrationMisses(now)
    local reg = Internal.registry and Internal.registry() or nil
    if not reg or not reg.ForEach then return 0, 0 end
    local missed = 0
    local lateStream = 0
    local legacyStrong = 0
    local serverRuntime = PC_RuntimeRole.IsServer()

    reg.ForEach(function(record)
        if record and record.alive ~= false
            and record.runtime
            and record.presenceState ~= Const.PRESENCE_LIVE
        then
            if record.runtime.startupRehydrateExpected == true then
                if serverRuntime
                    and Lifecycle.ArmLateStreamRehydrate
                    and Lifecycle.ArmLateStreamRehydrate(record, now)
                then
                    record.runtime.lifecycle =
                        record.runtime.lifecycle or {}
                    record.runtime.lifecycle.lastReason =
                        "startup_rehydrate_late_stream"
                    record.runtime.lifecycle.lastTransitionAt = now
                    lateStream = lateStream + 1
                else
                    record.runtime.startupRehydrateExpected = nil
                    record.runtime.startupRehydrateMissed = true
                    record.runtime.lifecycle =
                        record.runtime.lifecycle or {}
                    record.runtime.lifecycle.lastReason =
                        "startup_rehydrate_missed"
                    record.runtime.lifecycle.lastTransitionAt = now
                    missed = missed + 1
                end
            elseif serverRuntime
                and Internal.IsStrongRestartCarrierHint
                and Internal.IsStrongRestartCarrierHint(record)
                and Lifecycle.ArmLateStreamRehydrate
                and Lifecycle.ArmLateStreamRehydrate(record, now)
            then
                -- M11-era clean host shutdowns could serialize a detached live
                -- carrier with wasLive=false even though its exact engine id,
                -- lease and position survived. Migrate only that strong shape;
                -- anonymous position-only bodies remain ineligible.
                record.runtime.lifecycle =
                    record.runtime.lifecycle or {}
                record.runtime.lifecycle.lastReason =
                    "startup_restart_carrier_late_stream"
                record.runtime.lifecycle.lastTransitionAt = now
                lateStream = lateStream + 1
                legacyStrong = legacyStrong + 1
            end
        end
    end)

    if lateStream > 0 and Core.LogInfo then
        Core.LogInfo(
            "PNC startup late-stream rehydration armed count="
                .. tostring(lateStream)
                .. " legacyStrong=" .. tostring(legacyStrong)
        )
    end
    if missed > 0 and Core.LogInfo then
        Core.LogInfo("PNC startup rehydration fallback count="
            .. tostring(missed))
    end
    return missed, lateStream
end

function Lifecycle.BeginStartupBodyCleanup(now, forceReset)
    local state = Lifecycle.StartupCleanup
    if state.begun == true and forceReset ~= true then
        return state
    end
    state.begun = true
    if Internal.InvalidateEarlyZombieCache then
        Internal.InvalidateEarlyZombieCache()
    end
    state.active = true
    state.complete = false
    state.passes = 0
    state.quietPasses = 0
    state.startedAt = tonumber(now) or Core.Now()
    state.removed = 0
    state.lastStats = nil
    state.lastBatch = nil
    state.settleUntil = 0
    state.nextMaterializeAt = 0
    state.nextReconcileAt = state.startedAt
    return state
end

function Lifecycle.RunStartupBodyCleanupNow(now, source, forceReset)
    local state = Lifecycle.BeginStartupBodyCleanup(now, forceReset == true)
    local passCount = (tonumber(Const.BODY_SHELL_STARTUP_PASSES) or 3) + 2
    local i
    -- Seed persisted husk proofs before the first body snapshot. The server
    -- lifecycle and the single-player OnGameStart path both enter here; doing
    -- it at this shared boundary prevents startup cleanup from classifying a
    -- proven restored shell as an ordinary anonymous zombie.
    if Lifecycle.SeedHuskLedgerFromRecords then
        Lifecycle.SeedHuskLedgerFromRecords(now)
    end
    for i = 1, passCount do
        Lifecycle.PumpStartupBodyCleanup(now, true)
        if state.complete == true then
            break
        end
    end
    if state.complete == true and source and Core.LogDebug then
        Core.LogDebug("startup_body_cleanup source=" .. tostring(source)
            .. " passes=" .. tostring(state.passes)
            .. " removed=" .. tostring(state.removed))
    end
    return state
end

local function hasPendingMaintenanceWork(now)
    local reg = Internal.registry and Internal.registry() or nil
    local function hasRehydrateClaim(tbl)
        if type(tbl) ~= "table" then return false end
        for _, record in pairs(tbl) do
            local rt = type(record) == "table" and record.runtime or nil
            if rt and (rt.startupRehydrateExpected == true
                or rt.lateStreamRehydrateExpected == true)
            then
                return true
            end
        end
        return false
    end
    if reg and (hasRehydrateClaim(reg.Data) or hasRehydrateClaim(reg.RuntimeViews)) then
        return true
    end
    if Lifecycle.HuskLedgerCount and (tonumber(Lifecycle.HuskLedgerCount()) or 0) > 0 then
        return true
    end
    local census = PNC.WorldCensus
    if not census or type(census.GetLifecycleCandidates) ~= "function" then
        return true
    end
    local candidates = census.GetLifecycleCandidates(now, false)
    if type(candidates) ~= "table" or #candidates == 0 then
        return false
    end
    -- Skip full startup maintenance sweeps when every loaded lifecycle
    -- candidate is already bound as the canonical live body for its record.
    if reg and type(reg.Get) == "function"
        and type(Internal.IsCanonicalStartupBody) == "function"
    then
        for i = 1, #candidates do
            local body = candidates[i]
            local md = body and body.getModData and body:getModData() or nil
            local npcId = md and md.PNC_UUID or nil
            local rec = npcId and reg.Get(npcId) or nil
            if not rec or not Internal.IsCanonicalStartupBody(rec, body) then
                return true
            end
        end
        return false
    end
    return true
end

function Lifecycle.PumpStartupBodyCleanup(now, force)
    local state = Lifecycle.StartupCleanup
    local stats
    now = tonumber(now) or Core.Now()
    if not state.active then
        if not force and now < (tonumber(state.nextMaintenanceAt) or 0) then
            return state.lastStats
        end
        if not force and not hasPendingMaintenanceWork(now) then
            local baseMs = tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000
            state.nextMaintenanceAt = now + math.max(3000, baseMs * 3)
            stats = {
                available = true,
                scanned = 0,
                removed = 0,
                matched = 0,
                skipped = true,
            }
            state.lastStats = stats
            return stats
        end
        local baseMs = tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000
        local sweepStats = Lifecycle.SweepPersistedLiveShells(now, force == true)
        local quietSweep = type(sweepStats) == "table"
            and (tonumber(sweepStats.removed) or 0) <= 0
            and (tonumber(sweepStats.pendingRehydrate) or 0) <= 0
        state.nextMaintenanceAt = now + (quietSweep and math.max(5000, baseMs * 5) or baseMs)
        return sweepStats
    end
    stats = Lifecycle.SweepPersistedLiveShells(now, true)
    state.lastStats = stats
    if stats.available ~= true then
        return stats
    end
    state.passes = (tonumber(state.passes) or 0) + 1
    state.removed = (tonumber(state.removed) or 0) + (tonumber(stats.removed) or 0)
    if (tonumber(stats.removed) or 0) <= 0 then
        state.quietPasses = (tonumber(state.quietPasses) or 0) + 1
    else
        state.quietPasses = 0
    end
    if state.passes >= (tonumber(Const.BODY_SHELL_STARTUP_PASSES) or 3)
        and state.quietPasses >= 2
        and (tonumber(stats.pendingRehydrate) or 0) <= 0
        and (tonumber(stats.unresolvedRehydrate) or 0) <= 0
    then
        finalizeRehydrationMisses(now)
        state.active = false
        state.complete = true
        state.completedAt = now
        state.settleUntil = now
            + (tonumber(Const.BODY_SHELL_STARTUP_SETTLE_MS) or 1500)
        state.nextMaterializeAt = state.settleUntil
        state.nextMaintenanceAt = now
            + (tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000)
        Core.LogInfo("PNC startup body cleanup complete passes="
            .. tostring(state.passes) .. " removed=" .. tostring(state.removed)
            .. " ambiguous=" .. tostring(stats.ambiguous or 0)
            .. " ordinaryUnknown=" .. tostring(stats.ordinaryUnknown or 0)
            .. " blockedRecords=" .. tostring(stats.blockedRecords or 0))
    end
    return stats
end

function Lifecycle.IsStartupBodyCleanupComplete()
    local state = Lifecycle.StartupCleanup
    local now = Core.Now()
    if state.complete ~= true then
        if state.begun == true
            and (tonumber(state.startedAt) or 0) > 0
            and now - (tonumber(state.startedAt) or now)
                >= (tonumber(Const.BODY_SHELL_STARTUP_MAX_WAIT_MS) or 10000)
        then
            -- Do not deadlock presence when the early sweep could not inspect
            -- the cell. Materialize still performs its per-record shell
            -- cleanup immediately before spawning, while the maintenance
            -- sweep continues after this bounded fail-open.
            state.active = false
            state.complete = true
            state.failedOpen = true
            state.completedAt = now
            state.settleUntil = now
            state.nextMaterializeAt = now
            state.nextMaintenanceAt = now
                + (tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000)
            finalizeRehydrationMisses(now)
            if Core.LogWarn then
                Core.LogWarn("PNC startup body cleanup fail-open"
                    .. " reason=deadline"
                    .. " passes=" .. tostring(state.passes)
                    .. " removed=" .. tostring(state.removed))
            end
            return true
        end
        return false
    end
    return now >= (tonumber(state.settleUntil) or 0)
end

function Lifecycle.OnEarlyZombieUpdate(zombie)
    Lifecycle.InterceptLoadedShell(zombie, "early_zombie_update")
end

function Lifecycle.OnStartupReconcileTick()
    local state = Lifecycle.StartupCleanup
    local now
    if not Core.IsAuthority()
        or not state
        or state.active ~= true
    then
        return
    end
    now = Core.Now()
    if now < (tonumber(state.nextReconcileAt) or 0) then
        return
    end
    state.nextReconcileAt = now
        + (tonumber(Const.BODY_SHELL_REHYDRATE_PUMP_MS) or 100)
    Lifecycle.PumpStartupBodyCleanup(now, false)
end

function Lifecycle.OnEarlyLivingCharacter(character)
    if instanceof and instanceof(character, "IsoZombie") then
        Lifecycle.InterceptLoadedShell(character, "early_character_create")
    end
end

function Lifecycle.OnEarlyWorldReady()
    local reg
    if Core.IsAuthority() then
        reg = Internal.registry()
        -- OnCreateLivingCharacter can expose a husk while the world is still
        -- streaming. Refresh once at the definitive world-ready event if that
        -- early lane had to bootstrap the registry before all ModData was
        -- guaranteed to be available.
        if Lifecycle.StartupCleanup.earlyRegistryLoad == true
            and reg and reg.Load
        then
            reg.Load()
            Lifecycle.StartupCleanup.earlyRegistryLoad = false
            -- Early callbacks may have seeded from a provisional registry.
            -- Rerun the bounded seed after the definitive ModData reload; the
            -- ledger deduplicates matching rows, so this is idempotent.
            Lifecycle.HuskLedgerSeeded = false
        end
        Lifecycle.RunStartupBodyCleanupNow(Core.Now(), "world_ready", true)
    end
end

local _tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
if not _tickBus then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
    _tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
        or (ok and type(mod) == "table" and mod.TickBus) or nil
end
if _tickBus and type(_tickBus.Subscribe) == "function" then
    _tickBus.Subscribe("pnc.startup_reconcile", Lifecycle.OnStartupReconcileTick, {
        priority = 15,
        isActive = function()
            local s = Lifecycle.StartupCleanup
            return s ~= nil and s.active == true
        end,
    })
end

if PNC.ZombieUpdateDispatcher and PNC.ZombieUpdateDispatcher.Subscribe then
    PNC.ZombieUpdateDispatcher.Subscribe("body_lifecycle.early_startup", Lifecycle.OnEarlyZombieUpdate, {
        scope = "all",
        priority = 10,
        isActive = function()
            local s = Lifecycle.StartupCleanup
            return s ~= nil and s.active == true
        end,
    })
elseif Events and Events.OnZombieUpdate then
    if Events.OnZombieUpdate.Remove then
        Events.OnZombieUpdate.Remove(Lifecycle.OnEarlyZombieUpdate)
    end
    Events.OnZombieUpdate.Add(Lifecycle.OnEarlyZombieUpdate)
end

if Events and Events.OnCreateLivingCharacter then
    if Events.OnCreateLivingCharacter.Remove then
        Events.OnCreateLivingCharacter.Remove(Lifecycle.OnEarlyLivingCharacter)
    end
    Events.OnCreateLivingCharacter.Add(Lifecycle.OnEarlyLivingCharacter)
end

local _bodyStartupReadiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
if _bodyStartupReadiness and type(_bodyStartupReadiness.OnPersistenceLoaded) == "function" then
    _bodyStartupReadiness.OnPersistenceLoaded("pnc.body_lifecycle.early_world_ready", function()
        Lifecycle.OnEarlyWorldReady()
    end, 25)
elseif Events and Events.OnGameStart then
    if Events.OnGameStart.Remove then
        Events.OnGameStart.Remove(Lifecycle.OnEarlyWorldReady)
    end
    Events.OnGameStart.Add(Lifecycle.OnEarlyWorldReady)
end
