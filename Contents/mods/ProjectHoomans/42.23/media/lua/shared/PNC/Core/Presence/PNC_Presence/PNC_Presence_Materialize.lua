local Presence = PNC.Presence
Presence.Metrics = Presence.Metrics or {
    materializeAttempts = 0,
    materializeSuccesses = 0,
}
local Internal = Presence.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local PresenceDiagnostics = Internal.PresenceDiagnostics

require "PNC/Core/Presence/PNC_Presence/PNC_Presence_MaterializeStages"
local Stages = Internal.MaterializeStages
local startupReady = Stages.StartupReady
local markLifecycleFailure = Stages.MarkLifecycleFailure
local scheduleMaterializationRetry = Stages.ScheduleMaterializationRetry
local allowStartupMaterialization = Stages.AllowStartupMaterialization
local prepareRecord = Stages.PrepareRecord
local resolveSpawnPosition = Stages.ResolveSpawnPosition
local beginMaterialization = Stages.BeginMaterialization
local spawnBody = Stages.SpawnBody
local configureBody = Stages.ConfigureBody
local abortMaterialization = Stages.AbortMaterialization
local finishMaterialization = Stages.FinishMaterialization

function Presence.RebindRestoredBody(record, zombie, reason)
    local position
    local configured
    local configureError
    local result
    if not Core.IsAuthority() or not record or not zombie then
        return false
    end
    record.runtime = record.runtime or {}
    if record.runtime.vehiclePassenger
        and record.runtime.vehiclePassenger.active == true
    then
        -- A persisted vehicle passenger is intentionally bodyless. Startup
        -- sweep owns the identity-safe removal of the restored shell.
        return false
    end
    if record.runtime.bodyLease == nil
        and record.runtime.startupBodyHint
        and record.runtime.startupBodyHint.lease ~= nil
    then
        record.runtime.bodyLease = record.runtime.startupBodyHint.lease
    end
    position = {
        x = tonumber(zombie:getX()) or tonumber(record.x) or 0,
        y = tonumber(zombie:getY()) or tonumber(record.y) or 0,
        z = tonumber(zombie:getZ()) or tonumber(record.z) or 0,
    }
    configured, configureError = pcall(configureBody, record, zombie)
    if not configured then
        Core.LogWarn("PNC restored body configure failed npc="
            .. tostring(record.id) .. " reason=" .. tostring(configureError))
        return false
    end
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.ClearEngineInvulnerability
        and not PNC.BodyLifecycle.ClearEngineInvulnerability(zombie)
    then
        Core.LogWarn("PNC restored body rejected as invulnerable npc="
            .. tostring(record.id))
        return false
    end
    record.runtime.restoredBodyRebindPending = true
    result = finishMaterialization(
        record,
        zombie,
        position,
        position,
        Internal.ResolveNetwork(),
        reason or "startup_population_rebind"
    )
    record.runtime.restoredBodyRebindPending = nil
    if Core.LogInfo then
        Core.LogInfo("PNC restored body rebound npc=" .. tostring(record.id)
            .. " populationId="
            .. tostring(PNC.BodyLifecycle.GetBodyPopulationID
                and PNC.BodyLifecycle.GetBodyPopulationID(zombie) or "nil"))
    end
    return result ~= nil
end

function Presence.Materialize(record, reason, nearest)
    local now
    local position
    local zombie
    local original
    local pendingHusk
    local pendingHuskReason
    local cleanedShells
    local shellCleanupBlocked
    local shellCleanupReason
    local startupBodyBlocked
    local startupBodyBlockReason
    local lateStreamStatus
    local lateStreamBody
    local net = Internal.ResolveNetwork()
    if Presence.Metrics then
        Presence.Metrics.materializeAttempts =
            (tonumber(Presence.Metrics.materializeAttempts) or 0) + 1
    end
    if not Core.IsAuthority() or record.alive == false
        or record.presenceState == Const.PRESENCE_LIVE
    then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "precondition",
                "authority_or_dead_or_already_live")
        end
        return Registry.GetLiveZombie(record.id)
    end
    if record.runtime and record.runtime.lifecycle
        and record.runtime.lifecycle.phase == "materializing"
    then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "lifecycle_phase",
                "already_materializing")
        end
        return nil
    end
    now = Core.Now()
    if not startupReady() then
        local startupState = PNC.BodyLifecycle
            and PNC.BodyLifecycle.StartupCleanup or nil
        local settleUntil = startupState and startupState.complete == true
            and tonumber(startupState.settleUntil) or 0
        local retryAt = (settleUntil > now)
            and settleUntil
            or (now + (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250))
        scheduleMaterializationRetry(record, retryAt)
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "startup_cleanup",
                "startup_not_ready")
        end
        return nil, "startup_not_ready"
    end
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.ReconcileLateStreamRehydrate
    then
        lateStreamStatus, lateStreamBody =
            PNC.BodyLifecycle.ReconcileLateStreamRehydrate(
                record,
                now
            )
        if lateStreamStatus == "rebound" then
            return Registry.GetLiveZombie(record.id)
                or lateStreamBody
        elseif lateStreamStatus == "pending"
            or lateStreamStatus == "ambiguous"
        then
            scheduleMaterializationRetry(
                record,
                now + (
                    lateStreamStatus == "ambiguous"
                        and (tonumber(Const.BODY_SHELL_MAINTENANCE_MS)
                            or 1000)
                        or (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS)
                            or 250)
                )
            )
            markLifecycleFailure(
                record,
                "materialize_deferred",
                "late_stream_rehydration_" .. lateStreamStatus
            )
            if PresenceDiagnostics
                and PresenceDiagnostics.LogMaterializeGate
            then
                PresenceDiagnostics.LogMaterializeGate(
                    record,
                    "late_stream_rehydration",
                    lateStreamStatus
                )
            end
            return nil, "late_stream_rehydration_" .. lateStreamStatus
        end
    end

    if record.runtime
        and record.runtime.startupRehydrateExpected == true
    then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(
                record,
                "startup_rehydration",
                "startup_rehydration_pending"
            )
        end
        return nil, "startup_rehydration_pending"
    end
    if not allowStartupMaterialization(record, now) then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "startup_spacing",
                record.runtime.lifecycle.lastError or "deferred")
        end
        return nil
    end
    prepareRecord(record)
    if PNC.BodyLifecycle and PNC.BodyLifecycle.IsStartupRecordBlocked then
        startupBodyBlocked, startupBodyBlockReason =
            PNC.BodyLifecycle.IsStartupRecordBlocked(record, now)
        if startupBodyBlocked then
            scheduleMaterializationRetry(
                record,
                now + (tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000)
            )
            markLifecycleFailure(record, "materialize_deferred",
                startupBodyBlockReason or "startup_body_reconciliation")
            if PresenceDiagnostics
                and PresenceDiagnostics.LogMaterializeGate
            then
                PresenceDiagnostics.LogMaterializeGate(
                    record,
                    "startup_body_reconciliation",
                    startupBodyBlockReason or "ambiguous_or_unmarked_body"
                )
            end
            return nil
        end
    end
    if PNC.BodyLifecycle and PNC.BodyLifecycle.HasPendingHuskForRecord then
        pendingHusk, pendingHuskReason =
            PNC.BodyLifecycle.HasPendingHuskForRecord(record.id)
    end
    if pendingHusk
    then
        scheduleMaterializationRetry(
            record,
            Core.Now() + (tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000)
        )
        markLifecycleFailure(record, "materialize_deferred",
            "husk_reclamation_pending")
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "husk_reclamation",
                pendingHuskReason or "pending_husk")
        end
        return nil
    end
    original = { x = record.x, y = record.y, z = record.z }
    position = resolveSpawnPosition(record, reason, now)
    if not position then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "spawn_position",
                record.runtime.lifecycle.lastError or "position_unavailable")
        end
        return nil
    end
    if not Internal.ConsumeMaterializationBudget(record, reason, nearest) then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "admission_budget",
                record.runtime.materializeAdmissionReason
                    or "tick_budget")
        end
        return nil
    end
    if PNC.BodyLifecycle and PNC.BodyLifecycle.CleanupRecordShells then
        cleanedShells, shellCleanupBlocked, shellCleanupReason =
            PNC.BodyLifecycle.CleanupRecordShells(record, now)
        if shellCleanupBlocked then
            markLifecycleFailure(record, "materialize_deferred",
                shellCleanupReason or "recognized_shell_removal_failed")
            scheduleMaterializationRetry(
                record,
                now + (tonumber(Const.BODY_SHELL_MAINTENANCE_MS) or 1000)
            )
            if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
                PresenceDiagnostics.LogMaterializeGate(record,
                    "record_shell_cleanup",
                    shellCleanupReason or "recognized_shell_removal_failed")
            end
            return nil
        end
        if (tonumber(cleanedShells) or 0) > 0 then
            if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
                PresenceDiagnostics.LogMaterializeGate(record,
                    "record_shell_cleanup", "shell_removed_before_spawn")
            end
            return nil
        end
    end
    beginMaterialization(record, reason, now)
    local spawnOk, spawnResult = pcall(spawnBody, record, position, reason)
    if not spawnOk then
        markLifecycleFailure(
            record,
            "materialize_failed",
            "spawn_exception:" .. tostring(spawnResult)
        )
        scheduleMaterializationRetry(
            record,
            now + (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250)
        )
        Core.LogWarn("PNC materialization spawn exception npc="
            .. tostring(record.id) .. " reason=" .. tostring(spawnResult))
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "spawn_exception",
                tostring(spawnResult))
        end
        return nil
    end
    zombie = spawnResult
    if not zombie then
        scheduleMaterializationRetry(
            record,
            now + (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250)
        )
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "spawn_body",
                "spawn_returned_no_body")
        end
        return nil
    end
    local configured, configureError = pcall(configureBody, record, zombie)
    if not configured then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "configure_body",
                "configure_failed:" .. tostring(configureError))
        end
        return abortMaterialization(record, zombie,
            "configure_failed:" .. tostring(configureError))
    end
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.ClearEngineInvulnerability
        and not PNC.BodyLifecycle.ClearEngineInvulnerability(zombie)
    then
        if PresenceDiagnostics and PresenceDiagnostics.LogMaterializeGate then
            PresenceDiagnostics.LogMaterializeGate(record, "body_safety",
                "invulnerable_body_rejected")
        end
        return abortMaterialization(record, zombie,
            "invulnerable_body_rejected")
    end
    return finishMaterialization(
        record,
        zombie,
        position,
        original,
        net,
        reason
    )
end
