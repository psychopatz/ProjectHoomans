-- Server-authoritative orchestration only; domain work remains in focused modules.

if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorldDirector = PNC.WorldDirector or {}

local Director = PNC.WorldDirector
local Store = PNC.HoomansWorldView
local Groups = PNC.AbstractGroups
local Locations = PNC.AbstractLocations
local Traversal = PNC.AbstractTraversal
local Actions = PNC.AbstractActions
local EncounterResolver = PNC.AbstractEncounterResolver
local CombatResolver = PNC.AbstractCombatResolver
local MobileAccidents = PNC.AbstractMobileAccidents
local MobileGroupDirector = PNC.MobileGroupDirector
local MobileGroupDirectorInternal = PNC.MobileGroupDirectorInternal
local MobileSettlementVisitService = PNC.MobileSettlementVisitService
local CommunityExcursionService = PNC.CommunityExcursionService
local AmbientVisitService = PNC.AmbientVisitService
local Scheduler = PNC.Scheduler
local Config = PNC.DirectorConfig

Director.Initialized = Director.Initialized or false
Director.Paused = Director.Paused or false

local function syncCommunities()
    local registered = 0
    if not PNC.Communities or not PNC.Communities.ListSites then return 0 end
    for _, site in ipairs(PNC.Communities.ListSites()) do
        if site.occupantCommunityID then
            local location, reason = Locations.RegisterSite(site, {
                type = "SETTLEMENT",
                tags = { SETTLEMENT = true, FRIENDLY = true,
                    SAFE = true, FOOD = true, WATER = true },
                resourcePotential = { food = 45, water = 55,
                    medical = 20, materials = 25 },
            })
            if location and reason == "registered" then registered = registered + 1 end
        end
    end
    return registered
end

local function syncMobileGroups()
    local imported = 0
    if not PNC.Factions then return 0 end
    if type(PNC.Factions.ForEachActiveMobileGroup) == "function" then
        PNC.Factions.ForEachActiveMobileGroup(function(faction)
            local group, reason = Groups.ImportMobileFaction(faction)
            if group and reason == "created" then imported = imported + 1 end
        end)
        return imported
    end
    if not PNC.Factions.List then return 0 end
    for _, faction in ipairs(PNC.Factions.List()) do
        if PNC.Factions.IsMobileGroup(faction) then
            local group, reason = Groups.ImportMobileFaction(faction)
            if group and reason == "created" then imported = imported + 1 end
        end
    end
    return imported
end

local function reconcile(_, budget)
    syncCommunities()
    local groups = Groups.List()
    budget = math.max(1, math.floor(tonumber(budget)
        or Config.DIRECTOR_JOB_BUDGET))
    local checked = 0
    for _, group in ipairs(groups) do
        if checked >= budget then break end
        Groups.ReconcileMembers(group)
        checked = checked + 1
    end
    syncMobileGroups()
    return checked
end

function Director.Initialize(force)
    if Director.Initialized and force ~= true then return true, "initialized" end
    Store.EnsureLoaded()
    if PNC.Factions and PNC.Factions.EnsureLoaded then PNC.Factions.EnsureLoaded() end
    if PNC.Communities and PNC.Communities.EnsureLoaded then
        PNC.Communities.EnsureLoaded()
    end
    Locations.RebuildIndex()
    syncCommunities()
    syncMobileGroups()
    local now = Store.WorldAgeHours()
    for _, group in ipairs(Groups.List()) do
        local _, reconcileReason = Groups.ReconcileMembers(group)
        if reconcileReason ~= "dissolved_empty" then
            group.activeEncounterId = nil
            PNC.AbstractBehaviorProfile.Get(group, false)
            Groups.RefreshLOD(group, now)
        end
    end
    Locations.ReconcileOccupancy()
    if PNC.AbstractAftermathService
        and type(PNC.AbstractAftermathService.RestoreFromStore) == "function"
    then
        PNC.AbstractAftermathService.RestoreFromStore(now)
    end
    if CommunityExcursionService
        and CommunityExcursionService.RegisterTravelHandlers
    then
        CommunityExcursionService.RegisterTravelHandlers()
    end
    if PNC.PopulationDirector and PNC.PopulationDirector.Initialize then
        PNC.PopulationDirector.Initialize(force)
    end
    for _, report in ipairs(Store.Registry.encounters) do
        if report.outcome == "QUEUED" then EncounterResolver.Enqueue(report) end
    end
    Scheduler.RegisterJob("MobileAmbient", Config.MOBILE_AMBIENT_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused or not MobileGroupDirector
                or not MobileGroupDirector.PumpAmbient
            then
                return 0
            end
            return MobileGroupDirector.PumpAmbient(at, budget)
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + Config.MOBILE_AMBIENT_INTERVAL_HOURS })
    Scheduler.RegisterJob("AmbientVisits",
        AmbientVisitService and AmbientVisitService.PUMP_INTERVAL_HOURS
            or (2 / 60),
        function(at, budget)
            if Director.Paused or not AmbientVisitService
                or not AmbientVisitService.Pump
            then
                return 0
            end
            return AmbientVisitService.Pump(at, budget)
        end,
        { budget = AmbientVisitService
                and AmbientVisitService.PUMP_BUDGET or 4,
            startAt = now + (AmbientVisitService
                and AmbientVisitService.PUMP_INTERVAL_HOURS or (2 / 60)) })
    Scheduler.RegisterJob("MobileDepartures",
        Config.MOBILE_DEPARTURE_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused or not MobileGroupDirector
                or not MobileGroupDirector.PumpDepartures
            then
                return 0
            end
            return MobileGroupDirector.PumpDepartures(at, budget)
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = MobileGroupDirectorInternal
                and MobileGroupDirectorInternal.NextDailyDepartureAt
                and MobileGroupDirectorInternal.NextDailyDepartureAt(now)
                or now + Config.MOBILE_DEPARTURE_INTERVAL_HOURS })
    Scheduler.RegisterJob("MobileSettlementVisits",
        Config.MOBILE_SETTLEMENT_VISIT_INTERVAL_HOURS or 1,
        function(at, budget)
            local visitService = PNC.MobileSettlementVisitService
                or MobileSettlementVisitService
            if Director.Paused or not visitService
                or not visitService.ExpireVisits
            then
                return 0
            end
            local processed = visitService.ExpireVisits(at, budget)
            if visitService.PumpPendingArrivals then
                processed = processed + visitService.PumpPendingArrivals(
                    at,
                    math.max(0, (tonumber(budget)
                        or Config.DIRECTOR_JOB_BUDGET) - processed)
                )
            end
            return processed
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + (Config.MOBILE_SETTLEMENT_VISIT_INTERVAL_HOURS
                or 1) })
    -- The service is loaded after this director module in the composition
    -- root, so resolve it at execution time. Hoomans remains functional when
    -- no external commercial scorer or consumer is installed.
    Scheduler.RegisterJob("CommercialMobility",
        Config.COMMERCIAL_MOBILITY_INTERVAL_HOURS or 6,
        function(at, budget)
            local commercial = PNC.CommercialMobilityService
            if Director.Paused or not commercial
                or not commercial.Pump
            then
                return 0
            end
            return commercial.Pump(
                at,
                math.min(
                    tonumber(budget) or Config.DIRECTOR_JOB_BUDGET,
                    Config.COMMERCIAL_MOBILITY_BUDGET or 4
                )
            )
        end,
        { budget = Config.COMMERCIAL_MOBILITY_BUDGET or 4,
            startAt = now + (Config.COMMERCIAL_MOBILITY_INTERVAL_HOURS
                or 6) })
    Scheduler.RegisterJob("CommunityExcursionPolicies",
        Config.COMMUNITY_EXCURSION_POLICY_INTERVAL_HOURS or 6,
        function(at, budget)
            if Director.Paused or not CommunityExcursionService
                or not CommunityExcursionService.PumpPolicies
            then
                return 0
            end
            return CommunityExcursionService.PumpPolicies(
                at,
                math.min(
                    tonumber(budget) or Config.DIRECTOR_JOB_BUDGET,
                    Config.COMMUNITY_EXCURSION_POLICY_BUDGET or 4
                )
            )
        end,
        { budget = Config.COMMUNITY_EXCURSION_POLICY_BUDGET or 4,
            startAt = now + (Config.COMMUNITY_EXCURSION_POLICY_INTERVAL_HOURS
                or 6) })
    Scheduler.RegisterJob("CommunityExcursions",
        Config.COMMUNITY_EXCURSION_INTERVAL_HOURS or 1,
        function(at, budget)
            if Director.Paused or not CommunityExcursionService
                or not CommunityExcursionService.ReconcileAll
            then
                return 0
            end
            return CommunityExcursionService.ReconcileAll(
                at,
                math.min(
                    tonumber(budget) or Config.DIRECTOR_JOB_BUDGET,
                    Config.COMMUNITY_EXCURSION_BUDGET or 8
                )
            )
        end,
        { budget = Config.COMMUNITY_EXCURSION_BUDGET or 8,
            startAt = now + (Config.COMMUNITY_EXCURSION_INTERVAL_HOURS or 1) })
    Scheduler.RegisterJob("AbstractTraversal", Config.TRAVERSAL_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused then return 0 end
            local advanced = Traversal.AdvanceTravelBatch(at, budget)
            if PNC.AbstractEncounters and PNC.AbstractEncounters.ScanTravelingCollisions then
                PNC.AbstractEncounters.ScanTravelingCollisions(at, 4)
            end
            if PNC.AbstractHazardResolver and PNC.AbstractHazardResolver.Tick then
                PNC.AbstractHazardResolver.Tick(at, math.min(8, tonumber(budget) or 8))
            end
            if PNC.AbstractAftermathService and PNC.AbstractAftermathService.PruneExpired then
                PNC.AbstractAftermathService.PruneExpired(at)
            end
            if PNC.AbstractAftermathMaterializer and PNC.AbstractAftermathMaterializer.Pump then
                PNC.AbstractAftermathMaterializer.Pump(at, 2)
            end
            return advanced
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + Config.TRAVERSAL_INTERVAL_HOURS })
    Scheduler.RegisterJob("AbstractGroupDecision", Config.DECISION_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused then return 0 end
            return Traversal.DecideBatch(at, budget)
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + Config.DECISION_INTERVAL_HOURS })
    Scheduler.RegisterJob("AbstractActions", Config.ACTION_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused then return 0 end
            return Actions.AdvanceBatch(at, budget)
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + Config.ACTION_INTERVAL_HOURS })
    Scheduler.RegisterJob("AbstractEncounterQueue", Config.ENCOUNTER_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused then return 0 end
            return EncounterResolver.ProcessBatch(at, budget)
        end,
        { budget = Config.EncounterQueue.WORK_BUDGET,
            startAt = now + Config.ENCOUNTER_INTERVAL_HOURS })
    Scheduler.RegisterJob("AbstractMobileAccidents",
        Config.MOBILE_ACCIDENT_INTERVAL_HOURS,
        function(at)
            if Director.Paused then return 0 end
            return MobileAccidents.Process(at)
        end,
        { budget = 1,
            startAt = now + Config.MOBILE_ACCIDENT_INTERVAL_HOURS })
    Scheduler.RegisterJob("AbstractReconciliation", Config.RECONCILE_INTERVAL_HOURS,
        function(at, budget)
            if Director.Paused then return 0 end
            return reconcile(at, budget)
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET,
            startAt = now + Config.RECONCILE_INTERVAL_HOURS })
    Scheduler.RegisterJob("ScopedWorldEvents",
        Config.WORLD_EVENT_INTERVAL_HOURS or 6,
        function(at, budget)
            local eventDirector = PNC.ScopedWorldEventDirector
            if Director.Paused or not eventDirector
                or not eventDirector.Pump
            then
                return 0
            end
            return eventDirector.Pump(at, budget)
        end,
        { budget = 1,
            startAt = now + (Config.WORLD_EVENT_INTERVAL_HOURS or 6) })
    Scheduler.RegisterJob("ChronologyMilestones",
        Config.CHRONOLOGY_INTERVAL_HOURS or 6,
        function(at, budget)
            local milestones = PNC.ConvoEngine
                and PNC.ConvoEngine.ChronologyMilestones
            if Director.Paused or not milestones
                or not milestones.PumpBatch
            then
                return 0
            end
            return milestones.PumpBatch(at, budget)
        end,
        { budget = Config.CHRONOLOGY_PUMP_BUDGET or 8,
            startAt = now + (Config.CHRONOLOGY_INTERVAL_HOURS or 6) })
    Scheduler.RegisterJob("MobileGroupSurvival",
        Config.MOBILE_SURVIVAL_INTERVAL_HOURS or 6,
        function(at, budget)
            if Director.Paused then return 0 end
            local wn = PNC.WorldHourNeeds
            if not wn or type(wn.EvaluateSurvival) ~= "function" then return 0 end
            local groups = Groups.List()
            local limit = math.max(1, math.floor(tonumber(budget)
                or Config.DIRECTOR_JOB_BUDGET or 8))
            local processed = 0
            local worldLoot = PNC.WorldLoot
            local compactFn = worldLoot and type(worldLoot.CompactGroupLootOnAbstract) == "function"
                and worldLoot.CompactGroupLootOnAbstract or nil
            local registry = PNC.Registry
            for _, group in ipairs(groups) do
                if processed >= limit then break end
                local isAbstract = group.simulation and group.simulation.lod == "ABSTRACT"
                for _, npcID in ipairs(group.memberIds or {}) do
                    local rec = registry and registry.Get and registry.Get(npcID) or nil
                    if rec and rec.alive ~= false then
                        if isAbstract and compactFn then
                            compactFn(rec, group)
                        end
                        wn.EvaluateSurvival(rec, at, { group = group, applyDeath = true })
                    end
                end
                processed = processed + 1
            end
            return processed
        end,
        { budget = Config.DIRECTOR_JOB_BUDGET or 8,
            startAt = now + (Config.MOBILE_SURVIVAL_INTERVAL_HOURS or 6) })
    Director.Initialized = true
    return true, "initialized"
end

function Director.Pump()
    if not Director.Initialized then Director.Initialize() end
    if PNC.PopulationDirector and PNC.PopulationDirector.Pump then
        PNC.PopulationDirector.Pump(Store.WorldAgeHours())
    end
    return Scheduler.PumpJobs(Store.WorldAgeHours())
end

function Director.ForceUpdate(groupID)
    Director.Initialize()
    local at = Store.WorldAgeHours()
    if groupID then
        local group = Groups.Get(groupID)
        if not group then return false, "group_not_found" end
        Traversal.Advance(group, at)
        if group.action and at >= (tonumber(group.action.endsAt) or 0) then
            Actions.Complete(group, at, false)
        end
        EncounterResolver.ProcessBatch(at, 1)
        return true, "group_updated"
    end
    reconcile(at, Config.DIRECTOR_JOB_BUDGET)
    Traversal.AdvanceTravelBatch(at, Config.DIRECTOR_JOB_BUDGET)
    Traversal.DecideBatch(at, Config.DIRECTOR_JOB_BUDGET)
    Actions.AdvanceBatch(at, Config.DIRECTOR_JOB_BUDGET)
    EncounterResolver.ProcessBatch(at, Config.EncounterQueue.WORK_BUDGET)
    return true, "director_updated"
end

function Director.SetPaused(paused)
    Director.Paused = paused == true
    if PNC.PopulationDirector and PNC.PopulationDirector.SetPaused then
        PNC.PopulationDirector.SetPaused(Director.Paused)
    end
    return Director.Paused
end

function Director.GetMetrics()
    Director.Initialize()
    local groups = Groups.List()
    local locations = Locations.List()
    local traveling, materialized, activeActions, engaged = 0, 0, 0, 0
    for _, group in ipairs(groups) do
        if group.state == "TRAVELING" then traveling = traveling + 1 end
        if group.state == "ACTIVE" then materialized = materialized + 1 end
        if group.action then activeActions = activeActions + 1 end
        if group.activeEncounterId then engaged = engaged + 1 end
    end
    local population = PNC.PopulationDirector
        and PNC.PopulationDirector.GetMetrics
        and PNC.PopulationDirector.GetMetrics() or nil
    return {
        groups = #groups, locations = #locations,
        traveling = traveling, materialized = materialized,
        encounters = #Store.Registry.encounters,
        activeActions = activeActions, engaged = engaged,
        actionsStarted = Actions.Metrics.started,
        actionsCompleted = Actions.Metrics.completed,
        encountersQueued = #EncounterResolver.Queue,
        encountersResolved = EncounterResolver.Metrics.resolved,
        abstractCombats = CombatResolver.Metrics.combats,
        abstractRetreats = CombatResolver.Metrics.retreats,
        casualties = CombatResolver.Metrics.casualties,
        profileInvalidations = Groups.Metrics.profileInvalidations,
        averageEncounterProcessingMS = EncounterResolver.Metrics.processingRuns > 0
            and EncounterResolver.Metrics.totalProcessingMS
                / EncounterResolver.Metrics.processingRuns or 0,
        scheduledJobs = #Scheduler.GetJobs(), paused = Director.Paused,
        registryRevision = Store.Registry.revision,
        dirty = Store.Dirty == true,
        population = population,
    }
end

Director.SyncMobileGroups = syncMobileGroups
Director.SyncCommunities = syncCommunities

return Director
