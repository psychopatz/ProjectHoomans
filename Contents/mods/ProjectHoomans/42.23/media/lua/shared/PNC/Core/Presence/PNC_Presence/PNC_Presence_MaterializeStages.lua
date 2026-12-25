-- Materialization stage helpers: retry scheduling, spawn resolution, body spawn/config, and completion.

local Presence = PNC.Presence
local Internal = Presence.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Health = PNC.Health
local Animation = PNC.Animation
local Visuals = PNC.Visuals
local Equipment = PNC.Equipment
local LiveBodyControl = PNC.LiveBodyControl
local MaterializationSafety = PNC.MaterializationSafety
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorOwnership = PNC.Compatibility
    and PNC.Compatibility.ActorOwnership or nil

local Stages = {}
Internal.MaterializeStages = Stages

local function isFollower(record)
    return record
        and record.orderSpec
        and tostring(record.orderSpec.kind or "") == tostring(
            Const.ORDER_FOLLOW or "follow"
        )
end

local function prepareMaterializedFollower(record)
    local companion = PNC.BehaviorCompanion
    record.runtime = record.runtime or {}
    record.runtime.followReconcilePending = true
    -- A bodyless follower cannot complete a native attack action. Drop any
    -- stale action lease before the recreated body reaches live behavior.
    record.runtime.attackAction = nil
    record.runtime.inCombatUntil = 0
    if companion and companion.ResetFollowMoveIssue then
        -- Abstraction clears the native path state, while the follow issue
        -- cache survives. Reset it so the first live tick always republishes
        -- a movement target after the body is recreated.
        companion.ResetFollowMoveIssue(record)
    end
end

local function logFollowerTransition(record, fromState, toState, reason, zombie)
    local orderKind
    if not Diagnostics
        or not Diagnostics.IsFollowerPresenceAuditEnabled
        or Diagnostics.IsFollowerPresenceAuditEnabled() ~= true
        or not Diagnostics.LogFollowerPresence
    then
        return
    end
    orderKind = record.orderSpec and record.orderSpec.kind or nil
    if tostring(orderKind or "") ~= tostring(Const.ORDER_FOLLOW or "follow") then
        return
    end
    Diagnostics.LogFollowerPresence("presence_transition", {
        "npc=" .. tostring(record.id),
        "name=" .. tostring(record.name or "nil"),
        "authority=server",
        "from=" .. tostring(fromState),
        "to=" .. tostring(toState),
        "reason=" .. tostring(reason or "unknown"),
        "order=" .. tostring(orderKind),
        "owner=" .. tostring(record.ownerUsername or "nil"),
        "ownerOnlineID=" .. tostring(record.ownerOnlineID or "nil"),
        "position=" .. tostring(record.x) .. "," .. tostring(record.y)
            .. "," .. tostring(record.z),
        "nearestDistSq=" .. tostring(record.runtime
            and record.runtime.nearestPlayerDistSq or "nil"),
        "bodyPresent=" .. tostring(zombie ~= nil),
        "bodyLease=" .. tostring(record.runtime
            and record.runtime.bodyLease or "nil"),
        "presenceRevision=" .. tostring(record.presenceRevision or "nil"),
    })
end

function Stages.StartupReady()
    return not PNC.BodyLifecycle
        or not PNC.BodyLifecycle.IsStartupBodyCleanupComplete
        or PNC.BodyLifecycle.IsStartupBodyCleanupComplete()
end

function Stages.MarkLifecycleFailure(record, reason, detail)
    record.runtime.lifecycle = record.runtime.lifecycle or {}
    record.runtime.lifecycle.phase = Const.PRESENCE_ABSTRACT
    record.runtime.lifecycle.bodyState = "missing"
    record.runtime.lifecycle.lastReason = reason
    record.runtime.lifecycle.lastError = detail
    record.runtime.lifecycle.lastTransitionAt = Core.Now()
end

function Stages.ScheduleMaterializationRetry(record, dueAt)
    if not record then return end
    record.runtime = record.runtime or {}
    record.runtime.materializeRetryAt = tonumber(dueAt) or Core.Now()
    record.runtime.forcePresenceCheck = true
    if PNC.SimulationClock and PNC.SimulationClock.Wake then
        PNC.SimulationClock.Wake(
            record,
            "presence",
            record.runtime.materializeRetryAt
        )
    end
    if PNC.Scheduler and PNC.Scheduler.Schedule then
        PNC.Scheduler.Schedule(record, record.runtime.materializeRetryAt)
    end
end

function Stages.AllowStartupMaterialization(record, now)
    local lifecycle = PNC.BodyLifecycle
    local state = lifecycle and lifecycle.StartupCleanup or nil
    local nextAt
    local burstUntil
    local spacing
    local retryAt
    if not state or state.complete ~= true then
        return true
    end
    burstUntil = (tonumber(state.completedAt) or 0)
        + (tonumber(Const.BODY_SHELL_STARTUP_BURST_MS) or 5000)
    if (tonumber(now) or 0) > burstUntil then
        return true
    end
    nextAt = tonumber(state.nextMaterializeAt) or 0
    spacing = tonumber(Const.BODY_SHELL_STARTUP_MATERIALIZE_SPACING_MS) or 250
    if nextAt > (tonumber(now) or 0) then
        local cursor = tonumber(state.deferredRetryCursorAt) or 0
        if cursor < nextAt then
            retryAt = nextAt
        else
            retryAt = cursor + spacing
        end
        if retryAt > nextAt + (spacing * 8) then
            retryAt = nextAt
        end
        state.deferredRetryCursorAt = retryAt
        record.runtime = record.runtime or {}
        Stages.ScheduleMaterializationRetry(record, retryAt)
        Stages.MarkLifecycleFailure(record, "materialize_deferred",
            "startup_population_settle")
        return false
    end
    state.nextMaterializeAt = (tonumber(now) or 0) + spacing
    state.deferredRetryCursorAt = state.nextMaterializeAt
    return true
end

function Stages.PrepareRecord(record)
    record.runtime = record.runtime or {}
    if PNC.Inventory and PNC.Inventory.EnsureRecordInventory then
        PNC.Inventory.EnsureRecordInventory(record)
    end
    if PNC.Travel and PNC.Travel.Service
        and PNC.Travel.Service.Get(record)
    then
        PNC.Travel.Service.Advance(
            record,
            PNC.Travel.Service.WorldHour()
        )
    end
end

function Stages.ResolveSpawnPosition(record, reason, now)
    local x
    local y
    local z
    local recoveryReason
    local deferredReason
    local resourceTarget
    x, y, z, recoveryReason, deferredReason, resourceTarget =
        Internal.FindMaterializeSquare(record, now, reason)
    if deferredReason and deferredReason ~= "no_safe_square" then
        if Presence.LogTraversal then
            Presence.LogTraversal(record, "materialize_deferred", nil, {
                "reason=" .. tostring(deferredReason),
                "chunkReady=false",
            })
        end
        if MaterializationSafety and MaterializationSafety.Defer then
            MaterializationSafety.Defer(record, deferredReason, now)
        else
            Stages.ScheduleMaterializationRetry(
                record,
                now + (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250)
            )
        end
        Stages.MarkLifecycleFailure(
            record,
            "materialize_deferred",
            tostring(deferredReason)
        )
        return nil
    end
    if x == nil or y == nil or z == nil then
        Stages.MarkLifecycleFailure(
            record,
            "materialize_position_blocked",
            "no_safe_square:" .. tostring(recoveryReason or "unknown")
        )
        Stages.ScheduleMaterializationRetry(record, Core.Now() + 5000)
        Core.LogWarn(
            "NPC position recovery deferred npc=" .. tostring(record.id)
                .. " name=" .. tostring(record.name or "Unknown NPC")
                .. " event=materialize_no_safe_square"
                .. " reason=" .. tostring(recoveryReason or "unknown")
                .. " at=" .. tostring(record.x) .. ","
                .. tostring(record.y) .. "," .. tostring(record.z)
        )
        return nil
    end
    return {
        x = x,
        y = y,
        z = z,
        recoveryReason = recoveryReason,
        activityTarget = resourceTarget,
    }
end

function Stages.BeginMaterialization(record, reason, now)
    if Presence.ClearTraversalHandoff then
        Presence.ClearTraversalHandoff(record, "materialize_begin")
    end
    record.runtime.bodyLease = nil
    record.runtime.lifecycle = record.runtime.lifecycle or {}
    record.runtime.lifecycle.phase = "materializing"
    record.runtime.lifecycle.lastReason = reason or "materialize"
    record.runtime.lifecycle.lastError = nil
    record.runtime.lifecycle.lastTransitionAt = now
    if MaterializationSafety and MaterializationSafety.Reset then
        MaterializationSafety.Reset(record)
    end
    record.runtime.materializeRetryAt = nil
end

function Stages.SpawnBody(record, position, reason)
    local lifecycle = PNC.BodyLifecycle
    local zombie
    local factoryReason
    if lifecycle and lifecycle.SpawnLiveBody then
        zombie, factoryReason = lifecycle.SpawnLiveBody(
            record, position, reason)
        if zombie then
            return zombie
        end
        Stages.MarkLifecycleFailure(
            record,
            "materialize_failed",
            tostring(factoryReason or "spawn_returned_no_body")
        )
        Core.LogWarn(
            "Failed to materialize NPC " .. tostring(record.id)
                .. " reason=" .. tostring(reason)
                .. " factory=" .. tostring(factoryReason or "unknown")
        )
        return nil
    end
    -- Load-order fallback: BodyLifecycle is composed before Presence, so this
    -- lane is only reachable if that ordering is ever broken.
    local zombieList = addZombiesInOutfit(
        position.x, position.y, position.z, 1,
        Const.BODY_SHELL_OUTFIT or "PNCShellCarrier",
        record.isFemale and 100 or 0,
        false, false, false, false, false, false, 1
    )
    if not zombieList or zombieList:size() <= 0 then
        Stages.MarkLifecycleFailure(
            record,
            "materialize_failed",
            "spawn_returned_no_body"
        )
        Core.LogWarn(
            "Failed to materialize NPC " .. tostring(record.id)
                .. " reason=" .. tostring(reason)
        )
        return nil
    end
    zombie = zombieList:get(0)
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.SuppressInitialBodyRender
    then
        PNC.BodyLifecycle.SuppressInitialBodyRender(zombie)
    end
    -- Claim the IsoZombie before visual/equipment setup and before the next
    -- engine/mod update can observe a partially configured body.
    if ActorOwnership and ActorOwnership.MarkHoomansOwned then
        ActorOwnership.MarkHoomansOwned(zombie)
    end
    return zombie
end

function Stages.ConfigureBody(record, zombie)
    local inventoryOk
    local inventoryReason
    if zombie.DoZombieStats then zombie:DoZombieStats() end
    record.runtime.target = nil
    Animation.ApplyLiveSetup(zombie, record)
    Visuals.ApplyHumanVisuals(zombie, record)
    if PNC.Inventory and PNC.Inventory.MaterializeLooseInventory then
        inventoryOk, inventoryReason =
            PNC.Inventory.MaterializeLooseInventory(record, zombie)
        if not inventoryOk then
            Core.LogWarn(
                "PNC inventory materialization failed npc="
                    .. tostring(record.id)
                    .. " reason=" .. tostring(inventoryReason)
            )
        end
    end
    Equipment.Apply(zombie, record)
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.EnsureLiveShellIdentityToken
    then
        local _, _, tokenReason =
            PNC.BodyLifecycle.EnsureLiveShellIdentityToken(record, zombie)
        if tokenReason ~= "created" and tokenReason ~= "existing"
            and Core and Core.LogWarn
        then
            Core.LogWarn("PNC live shell token unavailable npc="
                .. tostring(record.id)
                .. " reason=" .. tostring(tokenReason))
        end
    end
    if LiveBodyControl and LiveBodyControl.SetManagedBodyUseless then
        LiveBodyControl.SetManagedBodyUseless(zombie, true)
    end
    if PNC.BodyLifecycle
        and PNC.BodyLifecycle.ReleaseInitialBodyRender
    then
        PNC.BodyLifecycle.ReleaseInitialBodyRender(zombie)
    end
end

function Stages.AbortMaterialization(record, zombie, reason)
    local lifecycle = PNC.BodyLifecycle
    local removed = false
    if lifecycle and lifecycle.AbortSpawnedBody then
        removed = lifecycle.AbortSpawnedBody(zombie) == true
    elseif lifecycle and lifecycle.Internal
        and lifecycle.Internal.removeZombie
    then
        removed = lifecycle.Internal.removeZombie(zombie) == true
    elseif zombie then
        if zombie.removeFromWorld then zombie:removeFromWorld() end
        if zombie.removeFromSquare then zombie:removeFromSquare() end
        removed = not zombie.getCurrentSquare
            or zombie:getCurrentSquare() == nil
        if removed and lifecycle and lifecycle.SanitizeZombieForReuse then
            lifecycle.SanitizeZombieForReuse(zombie)
        end
    end
    Stages.MarkLifecycleFailure(record, "materialize_failed", reason)
    Stages.ScheduleMaterializationRetry(
        record,
        Core.Now() + (tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250)
    )
    if not removed then
        Core.LogWarn("PNC materialization rollback unverified npc="
            .. tostring(record and record.id or "unknown")
            .. " reason=" .. tostring(reason or "unknown"))
    end
    return nil
end

function Stages.FinishMaterialization(
    record, zombie, position, original, net, reason
)
    local fromState = record.presenceState
    record.x = position.x
    record.y = position.y
    record.z = position.z
    if position.recoveryReason and Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "position_recovery")
    end
    if position.recoveryReason then
        Internal.LogPositionRecovery(
            record,
            "materialize_relocate",
            position.recoveryReason,
            original.x,
            original.y,
            original.z,
            position.x,
            position.y,
            position.z
        )
    end
    if position.activityTarget and PNC.FacilityResources
        and PNC.FacilityResources.ApplyMaterializationTarget
    then
        local applied = false
        if position.activityTarget.campResource
            and PNC.CampResourceService
            and PNC.CampResourceService.ApplyMaterializationTarget
        then
            applied = PNC.CampResourceService.ApplyMaterializationTarget(
                record, zombie, position.activityTarget)
        end
        if not applied then
            PNC.FacilityResources.ApplyMaterializationTarget(
                record, zombie, position.activityTarget)
        end
    end
    record.presenceState = Const.PRESENCE_LIVE
    record.runtime = record.runtime or {}
    record.runtime.lifecycle = record.runtime.lifecycle or {}
    record.runtime.lifecycle.phase = "live"
    record.runtime.lifecycle.bodyState = "present"
    record.runtime.lifecycle.lastReason = reason or "materialize"
    record.runtime.lifecycle.lastError = nil
    record.runtime.lifecycle.lastTransitionAt = Core.Now()
    if record.runtime
        and record.runtime.abstractFollowMaterializeRequested == true
    then
        -- This force-live flag is a one-shot wake from the abstract follow
        -- lane. Do not leave it attached to the live record or it will defeat
        -- the normal live-to-abstract distance policy on the next pass.
        if record.runtime.abstractFollowOwnsForceLive == true then
            record.runtime.forceLive = nil
        end
        record.runtime.abstractFollowOwnsForceLive = nil
        record.runtime.abstractFollowMaterializeRequested = nil
    end
    Registry.RegisterLiveZombie(record, zombie)
    if PNC.Persistence and PNC.Persistence.CoreProvider
        and type(PNC.Persistence.CoreProvider.SyncPresenceLease) == "function"
    then
        PNC.Persistence.CoreProvider.SyncPresenceLease(
            record,
            zombie,
            PsychopatzCore
        )
    end
    if Presence.LogTraversal then
        Presence.LogTraversal(record, "presence_transition", zombie, {
            "from=" .. tostring(fromState or Const.PRESENCE_ABSTRACT),
            "to=live",
            "reason=" .. tostring(reason or "materialize"),
        })
    end
    if PNC.Travel and PNC.Travel.Service then
        PNC.Travel.Service.OnMaterialized(record)
    end
    Health.Update(record, zombie, Core.Now())
    if record.alive == false then return nil end
    if isFollower(record) then
        prepareMaterializedFollower(record)
        logFollowerTransition(
            record,
            fromState or Const.PRESENCE_ABSTRACT,
            Const.PRESENCE_LIVE,
            reason or "materialize",
            zombie
        )
    end
    Animation.Apply(zombie, record, "Idle")
    if Presence.Metrics then
        Presence.Metrics.materializeSuccesses =
            (tonumber(Presence.Metrics.materializeSuccesses) or 0) + 1
    end
    if PNC.WorldCensus and PNC.WorldCensus.MarkUrgent then
        PNC.WorldCensus.MarkUrgent(Core and Core.Now and Core.Now() or nil, 1500)
    end
    if net and net.BroadcastRecord then
        net.BroadcastRecord(record, "materialize")
    end
    return zombie
end
