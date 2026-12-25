if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local H = PNC.Server.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Spatial = PNC.SpatialIndex
local Presence = PNC.Presence
local Health = PNC.Health
local Behavior = PNC.BehaviorSystem
local PathService = PNC.PathService
local Scheduler = PNC.Scheduler
local SimulationClock = PNC.SimulationClock
local SimulationLOD = PNC.SimulationLOD
local Network = PNC.Network
local Stamina = PNC.Stamina
local Animation = PNC.Animation
local ConversationScene = PNC.ConversationScene
local ZombieObservation = PNC.ZombieObservation
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl

function H.GetSyncInterval(record)
    local runtime = record and record.runtime or nil
    if record and record.presenceState ~= Const.PRESENCE_LIVE then
        return 500
    end
    -- In singleplayer there are no remote clients; ClientPresenceTick already
    -- refreshes local snapshots and forced events sync immediately. Avoid
    -- rebuilding PresenceDelta 35 times/sec on routine combat/pathing ticks.
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    local isSingleplayer = role and type(role.IsSinglePlayer) == "function"
        and role.IsSinglePlayer()
        or PC_RuntimeRole.IsSinglePlayer()
    if isSingleplayer then
        if runtime and (runtime.attackAction or runtime.target
            or (runtime.pathing and (runtime.pathing.phase == "requested"
                or runtime.pathing.phase == "active")))
        then
            return 500
        end
        return 1000
    end
    if runtime and runtime.attackAction then
        return 75
    end
    if runtime and runtime.target then
        return 100
    end
    if runtime and runtime.pathing and (runtime.pathing.phase == "requested" or runtime.pathing.phase == "active") then
        return 150
    end
    if runtime and runtime.pathing and Core.Now() < ((tonumber(runtime.pathing.visualMovingUntil) or 0) + 250) then
        return 150
    end
    return 500
end

local function shouldReconcileAbstractFollowHandoff(record)
    local runtime = record and record.runtime or nil
    if not record
        or record.presenceState ~= Const.PRESENCE_ABSTRACT
        or not runtime
        or runtime.abstractFollowMaterializeRequested ~= true
    then
        return false
    end
    -- Vehicle passengers are intentionally bodyless. The behavior lane may
    -- set a generic wake flag while a vehicle order is being reconciled, but
    -- that must never turn a reserved passenger into a free zombie body.
    if runtime.vehiclePassenger
        and runtime.vehiclePassenger.active == true
    then
        return false
    end
    return Presence and type(Presence.Reconcile) == "function"
end

local function nextRecordDueAt(record, now, preResolvedTier)
    if ActorControl and ActorControl.IsAutonomySuspended
        and ActorControl.IsAutonomySuspended(record) == true
    then
        return (tonumber(now) or 0) + 500
    end
    local runtime = record and record.runtime or nil
    local retryAt = runtime and tonumber(runtime.materializeRetryAt) or nil
    if retryAt and retryAt > (tonumber(now) or 0) then
        return retryAt
    end
    if shouldReconcileAbstractFollowHandoff(record) then
        -- A follower requested a live body during this behavior tick. If the
        -- immediate attempt was blocked before a subsystem installed its own
        -- retry deadline, use the bounded materialization retry interval; a
        -- raw scheduler slot here would create a hot loop for every follower
        -- while startup/chunk admission is unavailable.
        return (tonumber(now) or 0)
            + math.max(
                tonumber(Scheduler.SLOT_MS) or 50,
                tonumber(Const.MATERIALIZE_CHUNK_RETRY_MS) or 250
            )
    end
    if preResolvedTier ~= nil and SimulationLOD
        and SimulationLOD.GetCadenceForTier
    then
        return (tonumber(now) or 0)
            + SimulationLOD.GetCadenceForTier(preResolvedTier)
    end
    return (tonumber(now) or 0) + Scheduler.GetCadence(record)
end

local function wallClockMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function H.ProcessRecord(record, now)
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "Server.ProcessRecord", now)
    end
    local profEnabled = ScalingDiagnostics and ScalingDiagnostics.Enabled == true
    local t0 = profEnabled and wallClockMs() or 0
    local tPresMs, tVitMs, tBehMs, tWiMs, tObsMs, tPathMs, tSyncMs = 0, 0, 0, 0, 0, 0, 0
    local zombie = Registry.GetLiveZombie(record.id)
    local forceSyncEvent
    local decisionInterval
    local pathDue = false
    local forcePresence = record.runtime
        and record.runtime.forcePresenceCheck == true
    if ScalingDiagnostics
        and zombie
        and record.presenceState == Const.PRESENCE_ABSTRACT
    then
        ScalingDiagnostics.Increment(
            "LiveAbstract.AbstractBodyUpdates"
        )
    end
    if zombie and Registry.RefreshLivePosition then
        Registry.RefreshLivePosition(record, zombie, false)
    end
    if Presence and Presence.EnforceLiveBodyEnvelope then
        zombie = Presence.EnforceLiveBodyEnvelope(record, zombie)
    end
    if ConversationScene and ConversationScene.Pump then
        ConversationScene.Pump(record, zombie, now)
    end
    if not SimulationClock
        or SimulationClock.IsDue(
            record,
            "presence",
            now,
            SimulationLOD and SimulationLOD.GetPresenceInterval(record) or 500,
            forcePresence
        )
    then
        local s0 = profEnabled and wallClockMs() or 0
        Presence.Reconcile(record)
        if profEnabled then tPresMs = wallClockMs() - s0 end
    end
    zombie = Registry.GetLiveZombie(record.id)
    local lodTier = SimulationLOD and SimulationLOD.Resolve
        and SimulationLOD.Resolve(record) or nil
    local vitalsInterval = (lodTier and SimulationLOD.GetVitalsIntervalForTier)
        and SimulationLOD.GetVitalsIntervalForTier(lodTier)
        or (SimulationLOD and SimulationLOD.GetVitalsInterval(record) or 250)
    if not SimulationClock
        or SimulationClock.IsDue(
            record,
            "vitals",
            now,
            vitalsInterval,
            false
        )
    then
        local s0 = profEnabled and wallClockMs() or 0
        Health.Update(record, zombie, now)
        if Stamina and Stamina.Update then
            Stamina.Update(record, zombie, now)
        end
        if profEnabled then tVitMs = wallClockMs() - s0 end
    end

    if record.alive == false then
        if not (record.runtime and record.runtime.deathRetired)
            and record.lastSyncAt ~= record.presenceRevision
        then
            Network.BroadcastRemoval(record.id, "death")
            record.lastSyncAt = record.presenceRevision
        end
        if Spatial and Spatial.RemoveNPC then
            Spatial.RemoveNPC(record.id)
        end
        if timerName then
            ScalingDiagnostics.EndTiming(timerName, timerStart, record.id)
        end
        return
    end

    local autonomySuspended = ActorControl
        and ActorControl.IsAutonomySuspended
        and ActorControl.IsAutonomySuspended(record) == true

    if not autonomySuspended and now >= (tonumber(record.nextThinkAt) or 0) then
        record.runtime = record.runtime or {}
        record.runtime.abstractStepElapsedMs = math.max(
            0,
            now - (tonumber(record.lastThinkAt) or now)
        )
        local b0 = profEnabled and wallClockMs() or 0
        Behavior.Tick(record, zombie, now)
        if profEnabled then tBehMs = wallClockMs() - b0 end
        local subSlot = ((tonumber(record.runtime._thinkSubSlot) or 0) + 1) % 2
        record.runtime._thinkSubSlot = subSlot
        if zombie and subSlot == 0 and PNC.WorldItemService
            and type(PNC.WorldItemService.TickAutonomous) == "function"
        then
            local lastWorldItemAt = tonumber(record.runtime._lastWorldItemTickAt) or 0
            if (now - lastWorldItemAt) >= 400 or now < lastWorldItemAt then
                record.runtime._lastWorldItemTickAt = now
                local w0 = profEnabled and wallClockMs() or 0
                PNC.WorldItemService.TickAutonomous(record, now)
                if profEnabled then tWiMs = wallClockMs() - w0 end
            end
        elseif zombie and subSlot == 1 and ZombieObservation
            and type(ZombieObservation.ObserveRecord) == "function"
        then
            local lastObserveAt = tonumber(record.runtime._lastZombieObserveAt) or 0
            local obsInterval = tonumber(Const and Const.ZOMBIE_OBSERVATION_CACHE_MS) or 750
            if (now - lastObserveAt) >= obsInterval or now < lastObserveAt then
                record.runtime._lastZombieObserveAt = now
                local o0 = profEnabled and wallClockMs() or 0
                ZombieObservation.ObserveRecord(record, now)
                if profEnabled then tObsMs = wallClockMs() - o0 end
            end
        end
        -- A behavior may abstract a boarding companion or materialize a
        -- disembarking one. Refresh the lease-bound body before any pathing or
        -- animation work so this tick never pumps a removed IsoZombie (and a
        -- newly materialized passenger is immediately eligible for setup).
        -- Abstract follow has the inverse ordering problem: its bodyless
        -- movement lane requests the live handoff inside Behavior.Tick, after
        -- the normal presence pass has already run. Reconcile that explicit
        -- request immediately instead of waiting for the cold abstract
        -- cadence or relying on a later spatial-interest scan.
        if shouldReconcileAbstractFollowHandoff(record) then
            Presence.Reconcile(record)
        end
        zombie = Registry.GetLiveZombie(record.id)
        if SimulationLOD and SimulationLOD.Resolve then
            lodTier = SimulationLOD.Resolve(record)
        end
        record.lastThinkAt = now
        decisionInterval = (lodTier and SimulationLOD.GetDecisionIntervalForTier)
            and SimulationLOD.GetDecisionIntervalForTier(lodTier)
            or (SimulationLOD and SimulationLOD.GetDecisionInterval(record)
                or Scheduler.GetCadence(record))
        record.nextThinkAt = now + decisionInterval
    end

    local pathInterval = (lodTier and SimulationLOD.GetPathIntervalForTier)
        and SimulationLOD.GetPathIntervalForTier(lodTier)
        or (SimulationLOD and SimulationLOD.GetPathInterval(record) or 100)
    pathDue = not autonomySuspended and zombie and record.alive ~= false and (
        not SimulationClock
        or SimulationClock.IsDue(
            record,
            "path",
            now,
            pathInterval,
            false
        )
    )
    if pathDue then
        local p0 = profEnabled and wallClockMs() or 0
        PathService.Pump(record, zombie, "server_path_service")
        if Registry.RefreshLivePosition then
            Registry.RefreshLivePosition(record, zombie, false)
        end
        if profEnabled then tPathMs = wallClockMs() - p0 end
    end

    forceSyncEvent = record.runtime and record.runtime.forceSyncEvent or nil
    if forceSyncEvent then
        if ScalingDiagnostics and ScalingDiagnostics.Increment then
            local eventKey = tostring(forceSyncEvent)
            if eventKey == "" then eventKey = "unknown" end
            ScalingDiagnostics.Increment("Combat.ForcedSyncEvents.Total")
            ScalingDiagnostics.Increment(
                "Combat.ForcedSyncEvents." .. eventKey
            )
        end
        record.runtime.forceSyncEvent = nil
        local s0 = profEnabled and wallClockMs() or 0
        Network.BroadcastRecord(record, forceSyncEvent)
        if profEnabled then tSyncMs = wallClockMs() - s0 end
        record.lastSyncAt = now
    elseif (now - (tonumber(record.lastSyncAt) or 0)) >= H.GetSyncInterval(record) then
        local s0 = profEnabled and wallClockMs() or 0
        Network.BroadcastRecord(record, "tick")
        if profEnabled then tSyncMs = wallClockMs() - s0 end
        record.lastSyncAt = now
    end

    if zombie and pathDue and Animation and Animation.SyncLocomotion then
        Animation.SyncLocomotion(zombie, record)
    end
    if Spatial and Spatial.UpdateNPC then
        local crossedCell = Spatial.UpdateNPC(record)
        if crossedCell and zombie then
            local rt = record.runtime
            if not rt then rt = {}; record.runtime = rt end
            if now >= (tonumber(rt.nextInjuryEncounterCheckAt) or 0) then
                local combat = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts
                if combat and combat.OnInjuryEncounterCellChanged then
                    rt.nextInjuryEncounterCheckAt = now + 3000
                    combat.OnInjuryEncounterCellChanged(record, now, { fromEncounter = true })
                end
            end
        end
    end
    if Network and Network.QueuePeriodicRoster then
        Network.QueuePeriodicRoster(record, now)
    end
    if Scheduler and Scheduler.Schedule then
        Scheduler.Schedule(record, nextRecordDueAt(record, now, lodTier))
    end
    local totalRecMs = profEnabled and (wallClockMs() - t0) or nil
    if profEnabled then
        if totalRecMs >= 50 and Core and Core.LogWarn then
            Core.LogWarn("process_record_slow npc=" .. tostring(record.id)
                .. " total=" .. tostring(totalRecMs) .. "ms"
                .. " pres=" .. tostring(tPresMs) .. "ms"
                .. " vit=" .. tostring(tVitMs) .. "ms"
                .. " beh=" .. tostring(tBehMs) .. "ms"
                .. " wi=" .. tostring(tWiMs) .. "ms"
                .. " obs=" .. tostring(tObsMs) .. "ms"
                .. " path=" .. tostring(tPathMs) .. "ms"
                .. " sync=" .. tostring(tSyncMs) .. "ms"
                .. " job=" .. tostring(record.activeJob or "")
                .. " act=" .. tostring(record.activeBehavior or "")
                .. (record.runtime and record.runtime._behSub
                    and (" sub=" .. tostring(record.runtime._behSub)) or ""))
        end
    end
    if timerName then
        ScalingDiagnostics.EndTiming(timerName, timerStart, record.id)
    elseif totalRecMs ~= nil
        and ScalingDiagnostics
        and type(ScalingDiagnostics.RecordProcessRecordSample) == "function"
    then
        ScalingDiagnostics.RecordProcessRecordSample(record.id, totalRecMs)
    end
end

function PNC.Server.InstallProfilerWrappers(wrap)
    if type(wrap) ~= "function" then return end
    wrap(H, "ProcessRecord", "Server.Update.NPC.ProcessRecord")
end
