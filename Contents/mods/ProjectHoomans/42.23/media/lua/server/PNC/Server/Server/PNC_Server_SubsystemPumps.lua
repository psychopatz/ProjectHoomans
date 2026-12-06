if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local H = PNC.Server.Internal
local Const = PNC.Const
local Registry = PNC.Registry
local Spatial = PNC.SpatialIndex
local Presence = PNC.Presence
local BodyLifecycle = PNC.BodyLifecycle
local PlayerCharacterLifecycle = PNC.PlayerCharacterLifecycle
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics
local Network = PNC.Network
local ZombieAggro = PNC.ZombieAggro
local CampMovement = PNC.CampMovementCoordinator
local NecroaExposure = PNC.Compatibility
    and PNC.Compatibility.Necroa
    and PNC.Compatibility.Necroa.Exposure

H.LastLivePositionSafetyRefreshAt =
    tonumber(H.LastLivePositionSafetyRefreshAt) or 0
H.NextThreatPruneAt = tonumber(H.NextThreatPruneAt) or 0
H.DeferredStageCounts = H.DeferredStageCounts or {}

local BACKGROUND_TICK_BUDGET_MS = 8
local MAX_CONSECUTIVE_DEFERRALS = 4

local function tickBudgetExceeded(budgetMs)
    if H.InTick ~= true or H.TickStartedAt == nil then return false end
    local core = PNC.Core
    if not core or type(core.Now) ~= "function" then return false end
    local elapsed = (tonumber(core.Now()) or H.TickStartedAt) - H.TickStartedAt
    return elapsed >= (tonumber(budgetMs) or BACKGROUND_TICK_BUDGET_MS)
end

local function canRunBackgroundStage(stage, budgetMs)
    local deferred = tonumber(H.DeferredStageCounts[stage]) or 0
    if deferred < MAX_CONSECUTIVE_DEFERRALS and tickBudgetExceeded(budgetMs) then
        H.DeferredStageCounts[stage] = deferred + 1
        return false
    end
    H.DeferredStageCounts[stage] = 0
    return true
end

local function pumpSocialEncounters()
    local worldAge = PNC.SocialEventHooks.WorldAgeHours()
    local now = tonumber(H.TimingNow) or 0
    if PNC.SocialEventHooks.PruneThreatAttributions
        and (PNC.SocialEventHooks.ThreatAttributionCount == nil
            or (tonumber(PNC.SocialEventHooks.ThreatAttributionCount) or 0) > 0)
        and now >= (tonumber(H.NextThreatPruneAt) or 0)
    then
        H.NextThreatPruneAt = now + 1000
        PNC.SocialEventHooks.PruneThreatAttributions(worldAge)
    end
    PNC.SocialEncounterTracker.Pump(worldAge)
end

local function pumpSocialGreeting()
    local worldAge = PNC.SocialEventHooks
        and PNC.SocialEventHooks.WorldAgeHours
        and PNC.SocialEventHooks.WorldAgeHours() or nil
    PNC.SocialGreeting.Pump(worldAge)
end

local function safeOptional(stage, owner, method, context, ...)
    local callback = owner and owner[method]
    if type(callback) ~= "function" then return true, nil end
    -- Server.OnTick already contains PrepareTick and FinishTick in an outer
    -- SafePhase boundary. Keep these normal-path calls direct; wrapping every
    -- subsystem in pcall on every frame adds avoidable Kahlua overhead. The
    -- outer boundary still contains failures and the per-record boundary keeps
    -- one broken NPC from aborting the rest of the due queue.
    local timerName
    local timerStart
    if H.TimingSample == true and ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            stage, H.TimingNow)
    end
    local result = callback(...)
    if timerName then
        ScalingDiagnostics.EndTiming(timerName, timerStart)
    end
    return true, result
end

function H.PrepareTick(now)
    H.TimingNow = tonumber(now) or 0
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "Server.Prepare", H.TimingNow)
    end
    H.TimingSample = timerName ~= nil
    safeOptional("server_prepare.scaling_begin", ScalingDiagnostics,
        "BeginFrame")
    safeOptional("server_prepare.presence_begin", Presence,
        "BeginServerTick", nil, now)
    safeOptional("server_prepare.registry_load", Registry, "EnsureLoaded")

    local shouldPumpLifecycle = true
    if PlayerCharacterLifecycle
        and type(PlayerCharacterLifecycle.IsDue) == "function"
    then
        local ok, isDue = H.SafePhase("server_prepare.lifecycle_due",
            PlayerCharacterLifecycle.IsDue, nil, now, false)
        shouldPumpLifecycle = ok and isDue ~= false
    end
    if shouldPumpLifecycle then
        safeOptional("server_prepare.lifecycle_pump", PlayerCharacterLifecycle,
            "Pump", nil, now, false)
    end
    safeOptional("server_prepare.faction_reconciliation",
        PNC.FactionBehavior, "PumpReconciliation")
    if PNC.ColonistDeparture and PNC.ColonistDeparture.Pump then
        local gameTime = getGameTime and getGameTime() or nil
        local worldAge = gameTime and gameTime.getWorldAgeHours
            and gameTime:getWorldAgeHours() or 0
        safeOptional("server_prepare.colonist_departure",
            PNC.ColonistDeparture, "Pump", nil, worldAge)
    end
    if PNC.NightCampService and PNC.NightCampService.Prune then
        safeOptional("server_prepare.night_camp_prune",
            PNC.NightCampService, "Prune", nil, now)
    end
    if PNC.WeatherDressingService and PNC.WeatherDressingService.Pump then
        safeOptional("server_prepare.weather_dressing",
            PNC.WeatherDressingService, "Pump", nil, now)
    end
    if PNC.FactionIncidentService
        and type(PNC.FactionIncidentService.PumpRuntime) == "function"
    then
        local gameTime = getGameTime and getGameTime() or nil
        local worldAge = gameTime and gameTime.getWorldAgeHours
            and gameTime:getWorldAgeHours() or 0
        PNC.FactionIncidentService.PumpRuntime(worldAge)
    end
    safeOptional("server_prepare.faction_tolls", PNC.FactionTolls, "Pump",
        nil, now)
    safeOptional("server_prepare.needs", PNC.NeedsScheduler, "Pump", nil,
        now)
    safeOptional("server_prepare.provision", PNC.ProvisionScheduler, "Pump",
        nil, now)
    safeOptional("server_prepare.camp_resources",
        PNC.CampResourceService, "Pump", nil, now)
    if PNC.Server and PNC.Server.TickRegistry then
        PNC.Server.TickRegistry.PumpPhase("prepare", now, function(stage, fn, at)
            local tName, tStart
            if H.TimingSample == true and ScalingDiagnostics then
                tName, tStart = ScalingDiagnostics.BeginTiming(stage, H.TimingNow)
            end
            fn(at)
            if tName then ScalingDiagnostics.EndTiming(tName, tStart) end
        end)
    end
    if CampMovement and (tonumber(CampMovement.PendingCount) or 0) > 0 then
        safeOptional("server_prepare.camp_movement",
            CampMovement, "Pump", nil, now)
    end
    safeOptional("server_prepare.lumber", PNC.LumberService, "Pump", nil,
        now)
    -- Native engine-path routes are pumped by PathService.Pump from
    -- ProcessRecord. Keeping a second planner pump here races the per-record
    -- pump at the same timestamp: the duplicate guard then suppresses the
    -- progress/watchdog handoff, leaving a client-owned route active after it
    -- has stopped. The per-record path pump is the single authority for this
    -- bookkeeping.
    if PNC.Travel and PNC.Travel.Service then
        safeOptional("server_prepare.abstract_travel",
            PNC.Travel.Service, "RefreshAbstractPositions", nil, now, false)
        -- Bounded watchdog for live journeys that lost their movement owner or
        -- stopped making progress. Without it a journey whose travel order was
        -- replaced stays active with nothing able to advance or end it.
        safeOptional("server_prepare.live_travel_watchdog",
            PNC.Travel.Service, "AuditActiveLiveJourneys", nil, now, false)
    end
    -- Vehicle reservation markers are durable and must be rehydrated before
    -- startup body reconciliation. Otherwise the first tick can rebind a
    -- passenger shell before the vehicle audit restores its bodyless state.
    safeOptional("server_prepare.vehicle_reservations", PNC.CompanionVehicle,
        "AuditLoadedReservations", nil, now, false)
    local startupCleanupActive = BodyLifecycle
        and BodyLifecycle.StartupCleanup
        and BodyLifecycle.StartupCleanup.active == true
    if startupCleanupActive or canRunBackgroundStage("server_prepare.body_startup_cleanup") then
        safeOptional("server_prepare.body_startup_cleanup", BodyLifecycle,
            "PumpStartupBodyCleanup", nil, now, false)
    end
    safeOptional("server_prepare.body_audit", BodyLifecycle,
        "AuditLoadedBodies", nil, now, false)
    -- Hard carrier fence runs independently from per-record AI/presence cadence.
    -- It only walks the capped live-body registry and retires bodies that have
    -- left every player's safe loaded envelope before PZ chunk virtualization
    -- can turn them into anonymous population zombies.
    safeOptional("server_prepare.live_body_safety", Presence,
        "RetireUnsafeLiveBodies", nil, now, false)
    -- Deletes husks the engine virtualized out of the loaded world and handed
    -- back as anonymous population bodies. Must run after the body audit so a
    -- lease that just went missing is already in the ledger.
    local huskPending = BodyLifecycle
        and BodyLifecycle.HuskReaper
        and type(BodyLifecycle.HuskReaper.pending) == "table"
        and #BodyLifecycle.HuskReaper.pending > 0
    if huskPending or canRunBackgroundStage("server_prepare.husk_reaper") then
        safeOptional("server_prepare.husk_reaper", BodyLifecycle,
            "PumpHuskReaper", nil, now, false)
    end
    if now - H.LastLivePositionSafetyRefreshAt
        >= (tonumber(Const.LIVE_POSITION_SAFETY_REFRESH_MS) or 1000)
    then
        local ok = safeOptional("server_prepare.live_positions", Registry,
            "RefreshLivePositions", nil, false)
        if ok then H.LastLivePositionSafetyRefreshAt = now end
    end
    safeOptional("server_prepare.spatial_rebuild", Spatial, "Rebuild", nil,
        now, false)
    -- Initialize before the interest pass. PopDue used to initialize after
    -- nearby wakes were scheduled, which reset the buckets and discarded the
    -- very materialization requests created during the relog tick.
    safeOptional("server_prepare.scheduler_initialize", PNC.Scheduler,
        "EnsureInitialized", nil, Registry.Data, now)
    -- Compatibility adapters share the same scheduler as core systems. This
    -- keeps their work visible to the profiler and prevents a second OnTick
    -- callback from competing with the server tick's phase ordering.
    safeOptional("server_prepare.necroa_exposure", NecroaExposure, "Pump",
        nil, now)
    -- Player buckets must be current before the Director evaluates abstract
    -- arrivals or encounter observation safety.
    if canRunBackgroundStage("server_prepare.world_director") then
        if PNC.WorldDirector and type(PNC.WorldDirector.Pump) == "function" then
            safeOptional("server_prepare.world_director", PNC.WorldDirector,
                "Pump")
        elseif PNC.MobileGroupDirector
            and type(PNC.MobileGroupDirector.Pump) == "function"
        then
            safeOptional("server_prepare.mobile_group_director",
                PNC.MobileGroupDirector, "Pump", nil, now)
        end
    end
    safeOptional("server_prepare.presence_candidates", Presence,
        "RefreshMaterializationCandidates", nil, now, false)
    safeOptional("server_prepare.network_interest", Network,
        "RefreshInterestSets", nil, now)

    local ok, due = H.SafePhase("server_prepare.scheduler_pop_due",
        PNC.Scheduler and PNC.Scheduler.PopDue, nil, Registry.Data, now)
    if not ok or type(due) ~= "table" then
        if timerName then
            ScalingDiagnostics.EndTiming(timerName, timerStart)
        end
        H.TimingSample = false
        H.TimingNow = nil
        return {}
    end
    if timerName then
        ScalingDiagnostics.EndTiming(timerName, timerStart)
    end
    H.TimingSample = false
    H.TimingNow = nil
    return due
end

function H.FinishTick(now)
    H.TimingNow = tonumber(now) or 0
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "Server.Finish", H.TimingNow)
    end
    H.TimingSample = timerName ~= nil
    safeOptional("server_finish.player_damage_sync",
        PNC.CombatResolution, "FlushPendingPlayerSync")
    safeOptional("server_finish.network_flush", Network, "FlushRosterDeltas",
        nil, now, false)
    if canRunBackgroundStage("server_finish.core_demotions") then
        safeOptional("server_finish.core_demotions",
            PNC.Persistence and PNC.Persistence.CoreProvider,
            "PumpDemotions", nil, now, PsychopatzCore)
    end
    if canRunBackgroundStage("server_finish.persistence_pump") then
        safeOptional("server_finish.persistence_pump",
            PNC.PersistenceCoordinator, "Pump", nil, now)
    end
    safeOptional("server_finish.zombie_aggro", ZombieAggro, "Pump", nil, now)
    if PNC.PerceptionService
        and type(PNC.PerceptionService.HasPendingLOS) == "function"
        and PNC.PerceptionService.HasPendingLOS()
    then
        safeOptional("server_finish.perception_los", PNC.PerceptionService,
            "PumpLOSQueue", nil, now)
    end
    local callouts = PNC.Semantics and PNC.Semantics.CombatTargetCallouts or nil
    if callouts and (tonumber(callouts.PendingReplyCount) or 0) > 0
        and (callouts.NextReplyDueAt == nil or now >= (tonumber(callouts.NextReplyDueAt) or 0))
        and type(callouts.PumpPendingReplies) == "function"
    then
        safeOptional("server_finish.ally_warn_replies", callouts,
            "PumpPendingReplies", nil, now)
    end
    local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    local sceneAdopters = PNC.ConvoEngine and PNC.ConvoEngine.InteractionSceneAdopters or nil
    local sceneStepsPending = sceneAdopters
        and type(sceneAdopters.PendingStepCount) == "function"
        and (tonumber(sceneAdopters.PendingStepCount()) or 0) > 0
    local beatsDue = beats and (
        ((tonumber(beats.PendingCount) or 0) > 0
            and (beats.NextDueAt == nil or now >= (tonumber(beats.NextDueAt) or 0)))
        or sceneStepsPending
        or now >= (tonumber(beats.NextEnvCheckAt) or 0)
    ) and type(beats.Pump) == "function"
    if beatsDue then
        -- Dedicated bounded fairness ceiling: in SP, client rendering and
        -- server ticks share the same frame budget. Never starve due beats
        -- for more than 3 consecutive deferrals or 500ms.
        local deferredStreak = tonumber(H._beatsDeferredStreak) or 0
        local lastBeatsAt = tonumber(H._lastBeatsPumpAt) or 0
        local fairnessForce = deferredStreak >= 3
            or (now > 0 and (now - lastBeatsAt) >= 500)
        if fairnessForce or canRunBackgroundStage("server_finish.dialogue_beats") then
            H._beatsDeferredStreak = 0
            H._lastBeatsPumpAt = now
            safeOptional("server_finish.dialogue_beats", beats, "Pump", nil, now)
        else
            H._beatsDeferredStreak = deferredStreak + 1
            if ScalingDiagnostics and ScalingDiagnostics.BeatsAuditEnabled == true
                and type(ScalingDiagnostics.LogBeatsAudit) == "function"
            then
                ScalingDiagnostics.LogBeatsAudit("pump_deferred", {
                    "reason=BUDGET_DEFERRED",
                    "streak=" .. tostring(H._beatsDeferredStreak),
                })
            end
        end
    end
    safeOptional("server_finish.dialogue_timeouts", PNC.DialogueMicroBeatDirector,
        "SweepTimeouts", nil, now)
    safeOptional("server_finish.joint_scene_leases", PNC.JointSceneLease,
        "SweepExpired", nil, now)
    safeOptional(
        "server_finish.stealth_discovery",
        PNC.ServerStealthDiscovery,
        "Pump",
        nil,
        now
    )
    if PNC.SocialEncounterTracker
        and PNC.SocialEncounterTracker.Pump
        and PNC.SocialEventHooks
        and canRunBackgroundStage("server_finish.social_encounters")
    then
        local tName, tStart
        if H.TimingSample == true and ScalingDiagnostics then
            tName, tStart = ScalingDiagnostics.BeginTiming(
                "server_finish.social_encounters", H.TimingNow)
        end
        H.SafePhase("server_finish.social_encounters", pumpSocialEncounters)
        if tName then ScalingDiagnostics.EndTiming(tName, tStart) end
    end
    if PNC.SocialGreeting and PNC.SocialGreeting.Pump
        and canRunBackgroundStage("server_finish.social_greeting")
    then
        local tName, tStart
        if H.TimingSample == true and ScalingDiagnostics then
            tName, tStart = ScalingDiagnostics.BeginTiming(
                "server_finish.social_greeting", H.TimingNow)
        end
        H.SafePhase("server_finish.social_greeting", pumpSocialGreeting)
        if tName then ScalingDiagnostics.EndTiming(tName, tStart) end
    end
    if PNC.Server and PNC.Server.TickRegistry then
        PNC.Server.TickRegistry.PumpPhase("finish", now, function(stage, fn, at)
            local tName, tStart
            if H.TimingSample == true and ScalingDiagnostics then
                tName, tStart = ScalingDiagnostics.BeginTiming(stage, H.TimingNow)
            end
            fn(at)
            if tName then ScalingDiagnostics.EndTiming(tName, tStart) end
        end, tickBudgetExceeded)
    end
    if timerName then
        ScalingDiagnostics.EndTiming(timerName, timerStart)
    end
    H.TimingSample = false
    H.TimingNow = nil
end
