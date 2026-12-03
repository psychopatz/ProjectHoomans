-- Dual-topology SP + Delayed-Connect Dedicated MP World Generation Parity smoke.
-- Proves that both SP (immediate local player) and Dedicated MP (OnServerStarted
-- with 0 players -> 50 idle ticks -> delayed remote player connect) bootstrap
-- PsychopatzCore SurvivorWorld, commit AI factions/settlements/groups/actors
-- with ZERO CORE_GENERATION_REQUIRED failures, and emit replayable
-- PNC.WorldPopulation.Events.WorldSeedCommitted exactly once.

local T = require "tests/support/test"

local function runTopologyScenario(mode)
    -- Fresh module cache per scenario so SP and Dedicated MP run completely independently.
    for k in pairs(package.loaded) do
        if string.find(k, "^PsychopatzCore/") or string.find(k, "^PNC/") then
            package.loaded[k] = nil
        end
    end

    local CORE_COMMON = T.path("PsychopatzCore", "common", "")
    local CORE_SHARED = T.path("PsychopatzCore", "shared", "")
    local CORE_SERVER = T.path("PsychopatzCore", "server", "")
    local PNC_SHARED = T.path("ProjectHoomans", "shared", "")
    local PNC_SERVER = T.path("ProjectHoomans", "server", "")
    package.path = table.concat({
        CORE_COMMON .. "?.lua",
        CORE_SHARED .. "?.lua",
        CORE_SERVER .. "?.lua",
        PNC_SHARED .. "?.lua",
        PNC_SERVER .. "?.lua",
        package.path,
    }, ";")

    local eventCallbacks = {}
    local function makeEvent(name)
        eventCallbacks[name] = {}
        return {
            Add = function(fn) eventCallbacks[name][#eventCallbacks[name] + 1] = fn end,
            Remove = function(fn)
                local list = eventCallbacks[name]
                for i = #list, 1, -1 do
                    if list[i] == fn then table.remove(list, i) end
                end
            end,
            Fire = function(...)
                local copy = {}
                for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
                for i = 1, #copy do copy[i](...) end
            end,
        }
    end

    Events = {
        OnInitGlobalModData = makeEvent("OnInitGlobalModData"),
        OnServerStarted = makeEvent("OnServerStarted"),
        OnGameStart = makeEvent("OnGameStart"),
        OnCreatePlayer = makeEvent("OnCreatePlayer"),
        OnClientCommand = makeEvent("OnClientCommand"),
        OnServerCommand = makeEvent("OnServerCommand"),
        OnResetLua = makeEvent("OnResetLua"),
        OnSave = makeEvent("OnSave"),
        OnTick = makeEvent("OnTick"),
        OnPreUIDraw = makeEvent("OnPreUIDraw"),
    }

    local modData = {}
    ModData = {
        getOrCreate = function(key)
            modData[key] = modData[key] or {}
            return modData[key]
        end,
        get = function(key) return modData[key] end,
    }

    local worldHour = 10
    getGameTime = function()
        return { getWorldAgeHours = function() return worldHour end }
    end
    getCell = function() return nil end
    WorldGenParams = { INSTANCE = { getSeedString = function() return "UNIFIED-PARITY-SEED" end } }
    SandboxVars = { ProjectHoomans = {
        NPCPopulation = 4, SettlementDensity = 4, RoamingGroupDensity = 4,
        PopulationRegeneration = 4, SettlementRegeneration = 4,
        MultiplayerPopulationScaling = 4, PopulationGenerationDistance = 4,
    } }

    local isDedicated = (mode == "DEDICATED_MP")
    isClient = function() return false end
    isServer = function() return isDedicated end

    local hero = {
        id = mode .. "_player",
        getX = function() return 10500 end,
        getY = function() return 9800 end,
        getZ = function() return 0 end,
    }
    local localPlayers = isDedicated and {} or { [0] = hero }
    local onlinePlayers = {}
    getNumActivePlayers = function() return isDedicated and 0 or 1 end
    getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
    getOnlinePlayers = function()
        return {
            size = function() return #onlinePlayers end,
            get = function(_, i) return onlinePlayers[i + 1] end,
        }
    end

    -- Minimal in-memory Core storage backend
    PsychopatzCore = nil
    require "PsychopatzCore/00_PsychopatzCore_Init"
    local WorldReadiness = PsychopatzCore.WorldReadiness
    local TickBus = PsychopatzCore.TickBus
    local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
    PsychopatzCore.Actors = CoreActors
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    PsychopatzCore.SurvivorWorld = SurvivorWorld
    local BootstrapServer = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"

    -- Wire clean in-memory Core commit stubs matching CoreSurvivorWorldAdapter contract
    local committedCommunities = {}
    local committedGroups = {}
    local committedFactions = {}
    local committedActors = {}

    local logs = {}
    PNC = {
        Const = { MODULE = "PNC", PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
        Core = {
            Now = function() return worldHour * 3600000 end,
            IsAuthority = function() return true end,
            DeepCopy = function(v)
                if type(v) ~= "table" then return v end
                local out = {}
                for k, x in pairs(v) do out[k] = PNC.Core.DeepCopy(x) end
                return out
            end,
            Distance = function(x1, y1, x2, y2)
                local dx, dy = x2 - x1, y2 - y1
                return math.sqrt(dx * dx + dy * dy)
            end,
            ForEachPlayer = function(cb)
                PsychopatzCore.Players.ForEachAuthorityPlayer(cb)
            end,
            LogInfo = function(msg) logs[#logs + 1] = tostring(msg) end,
            LogWarn = function(msg) logs[#logs + 1] = tostring(msg) end,
        },
        Registry = { Data = {}, Load = function() end, Get = function(id) return committedActors[id] end, MarkDirty = function() end },
        SpatialIndex = { UpdateNPC = function() end },
        GroupNeeds = { Ensure = function() return { hunger = 80, hydration = 80, fatigue = 80 } end },
        FactionArchetypes = {
            Get = function(id) return ({ settler = true, trader = true, refugee = true, looter = true })[id] and { id = id } or nil end,
            GetDefaultRole = function() return "resident" end,
        },
        Factions = {
            Load = function() end,
            EnsureLoaded = function() return true end,
            Create = function(spec)
                local id = spec.id or ("POP_FACTION_" .. tostring(#committedFactions + 1))
                local f = { id = id, name = spec.name or id, archetypeID = spec.archetypeID or "settler", status = "active", memberIDs = {} }
                committedFactions[id] = f
                return true, "created", f
            end,
            Get = function(id) return committedFactions[id] end,
            List = function()
                local out = {}
                for _, v in pairs(committedFactions) do out[#out + 1] = v end
                return out
            end,
            IsMobileGroup = function() return false end,
            GetByArchetype = function() return {} end,
        },
        Communities = {
            Load = function() end,
            EnsureLoaded = function() return true end,
            Get = function(id) return committedCommunities[id] end,
            List = function()
                local out = {}
                for _, v in pairs(committedCommunities) do out[#out + 1] = v end
                return out
            end,
            GetForFaction = function() return {} end,
        },
        AbstractGroups = {
            Get = function(id) return committedGroups[id] end,
            List = function()
                local out = {}
                for _, v in pairs(committedGroups) do out[#out + 1] = v end
                return out
            end,
        },
        AbstractLocations = {
            _locs = {
                loc_starter_1 = {
                    id = "loc_starter_1", type = "BUILDING", status = "discovered",
                    x = 10540, y = 9840, z = 0, capacity = 6,
                    tags = { BUILDING = true },
                },
            },
            Get = function(id) return PNC.AbstractLocations._locs[id] end,
            List = function()
                local out = {}
                for _, v in pairs(PNC.AbstractLocations._locs) do out[#out + 1] = v end
                return out
            end,
            DiscoverLoadedNear = function() return 0 end,
        },
        HoomansWorldView = {
            Registry = { population = { sectors = {}, provenance = {}, siteHistory = {}, history = {} } },
            Load = function() end,
            EnsureLoaded = function() return true end,
            Touch = function() end,
            Emit = function() end,
            RegisterListener = function() end,
            WorldAgeHours = function() return worldHour end,
        },
        DirectorConfig = {
            Population = {
                SECTOR_SIZE = 300,
                ACTIVE_NEIGHBOR_RADIUS = 1,
                STARTUP_GRACE_HOURS = 1,
                BOOTSTRAP_RECONCILE_DELAY_HOURS = 0.25,
                ACTIVE_SECTOR_REFRESH_HOURS = 0.25,
                GROUP_RECONCILE_HOURS = 0.5,
                SETTLEMENT_RECONCILE_HOURS = 1.0,
                GENERATION_QUEUE_HOURS = 0.1,
                STARTER_RETRY_HOURS = 0.25,
                INDEX_REPAIR_HOURS = 2.0,
                COMMUNITY_GROUP_RECONCILE_HOURS = 1.0,
                RECONCILE_SECTOR_BUDGET = 4,
                INDEX_REPAIR_BUDGET = 8,
                CANDIDATE_EVALUATION_BUDGET = 8,
                HARD_MAX_GENERATION_QUEUE = 32,
                QUEUE_EXPIRY_HOURS = 12,
                QUEUE_MAX_ATTEMPTS = 5,
                QUEUE_RETRY_DELAY_HOURS = 0.25,
                HARD_MAX_NPC_RECORDS_PER_PUMP = 24,
                HARD_MAX_SETTLEMENT_CREATIONS_PER_PUMP = 2,
                HARD_MAX_GROUP_CREATIONS_PER_PUMP = 2,
                HARD_MAX_SETTLEMENT_CREATIONS_PER_DAY = 8,
                HARD_MAX_GROUP_CREATIONS_PER_HOUR = 8,
                STARTER_NPC_RECORD_BUDGET = 16,
                STARTER_RUNTIME_RETRY_MS = 0,
                SETTLEMENT_INITIAL_COOLDOWN_HOURS = 4,
                GROUP_INITIAL_COOLDOWN_HOURS = 2,
            },
        },
        Scheduler = {
            RegisterJob = function() end,
            SetJobEnabled = function() end,
        },
        PopulationSandbox = {
            Resolve = function()
                return {
                    enabled = true,
                    populationOption = 4, settlementOption = 4, roamingGroupOption = 4,
                    regenerationOption = 4, settlementRegenerationOption = 4,
                    multiplayerOption = 4, generationDistanceOption = 4,
                    minPlayerGenerationDistance = 10,
                    settlementRegenerationMultiplier = 1,
                    groupRegenerationMultiplier = 1,
                }
            end,
        },
        PopulationSectors = {
            Runtime = {},
            PlayerPositions = {},
            Metrics = { mismatches = 0 },
            RebuildIndexes = function() end,
            RefreshPlayers = function()
                PNC.PopulationSectors.PlayerPositions = {}
                PNC.Core.ForEachPlayer(function(p)
                    PNC.PopulationSectors.PlayerPositions[#PNC.PopulationSectors.PlayerPositions + 1] = {
                        x = p:getX(), y = p:getY(), z = p:getZ(),
                    }
                end)
                return #PNC.PopulationSectors.PlayerPositions
            end,
            Ensure = function(id)
                local r = PNC.PopulationSectors.Runtime[id]
                if not r then
                    r = { id = id, active = true, relevant = true, groupCount = 0, settlementCount = 0 }
                    PNC.PopulationSectors.Runtime[id] = r
                end
                return r, r
            end,
            ListRelevant = function()
                local out = {}
                for _, v in pairs(PNC.PopulationSectors.Runtime) do out[#out + 1] = v end
                return out
            end,
            SetSuppression = function() end,
            ClearSuppression = function() end,
            RegisterCommunity = function() end,
            RegisterGroup = function() end,
            SetProvenance = function() end,
            MarkCommitted = function() end,
            AddHistory = function() end,
            WorldSeed = function() return 12345, "UNIFIED-PARITY-SEED" end,
        },
        SettlementCandidates = {
            Metrics = { evaluated = 0 },
            Rebuild = function() end,
            Expire = function() end,
            Release = function() end,
        },
        StarterPopulation = {
            _pending = true,
            Initialize = function() end,
            IsPending = function() return PNC.StarterPopulation._pending end,
            MarkCommitted = function() PNC.StarterPopulation._pending = false end,
            Run = function(now)
                PNC.GenerationQueue.Enqueue("SETTLEMENT", {
                    sectorId = "psector_35_32",
                    priority = 100,
                    qualifier = "STARTER",
                }, now)
                PNC.GenerationQueue.Enqueue("GROUP", {
                    sectorId = "psector_35_32",
                    priority = 90,
                    qualifier = "STARTER_GRP",
                }, now)
                return true, "starter_queued"
            end,
        },
        PopulationLog = {
            Info = function(evt, fields)
                logs[#logs + 1] = tostring(evt) .. ":" .. tostring(fields and fields.reason or "")
            end,
            Warn = function(evt, fields)
                logs[#logs + 1] = "WARN:" .. tostring(evt) .. ":" .. tostring(fields and fields.reason or "")
            end,
        },
        PopulationReconciler = {
            Cursors = { GROUP = 1, SETTLEMENT = 1 },
            Reconcile = function() return 0 end,
        },
        SurvivorWorldExtensions = {
            Active = false,
            ActivateCutover = function()
                if not BootstrapServer.Completed then
                    return false, "core_survivor_world_not_bootstrapped"
                end
                PNC.SurvivorWorldExtensions.Active = true
                return true, "cutover_active"
            end,
            RefreshFromCore = function() return true end,
        },
        CoreSurvivorWorldAdapter = {
            ReconcileExistingWorld = function() return { failures = {} } end,
            CanCommitGeneratedPlans = function()
                if not BootstrapServer.Completed then
                    return false, "core_survivor_world_not_bootstrapped"
                end
                if not PNC.SurvivorWorldExtensions.Active then
                    local ok, reason = PNC.SurvivorWorldExtensions.ActivateCutover()
                    if not ok then return false, reason end
                end
                CoreActors.DefaultRegistry = CoreActors.DefaultRegistry or CoreActors.NewRegistry()
                return true, "ready"
            end,
            CommitGeneratedCommunityPlan = function(plan)
                local comm = { id = plan.communityID, factionID = plan.factionID, locationID = plan.locationID }
                committedCommunities[comm.id] = comm
                committedFactions[plan.factionID] = committedFactions[plan.factionID] or { id = plan.factionID, status = "active" }
                for _, aid in ipairs(plan.memberActorIDs or {}) do
                    committedActors[aid] = { id = aid, factionID = plan.factionID }
                end
                return comm
            end,
            CommitGeneratedGroupPlan = function(plan)
                local grp = { id = plan.groupID, factionID = plan.factionID }
                committedGroups[grp.id] = grp
                committedFactions[plan.factionID] = committedFactions[plan.factionID] or { id = plan.factionID, status = "active" }
                for _, aid in ipairs(plan.memberActorIDs or {}) do
                    committedActors[aid] = { id = aid, factionID = plan.factionID }
                end
                return grp
            end,
        },
        SettlementGenerator = {
            Metrics = { attempts = 0, successes = 0, failures = 0, npcRecordsCreated = 0 },
            Validate = function() return true end,
            BuildPlan = function(req)
                return {
                    generationID = "POP_COMMUNITY_0000001",
                    communityID = "POP_COMMUNITY_0000001",
                    factionID = "POP_FACTION_0000001",
                    locationID = "loc_starter_1",
                    sectorID = req.sectorId,
                    initialPopulation = 3,
                    memberActorIDs = { "actor_s1", "actor_s2", "actor_s3" },
                    seed = 101,
                    source = "WORLD_POPULATION",
                }
            end,
        },
        GroupGenerator = {
            Metrics = { attempts = 0, successes = 0, failures = 0, npcRecordsCreated = 0 },
            Validate = function() return true end,
            BuildPlan = function(req)
                return {
                    generationID = "POP_GROUP_0000001",
                    groupID = "POP_GROUP_0000001",
                    factionID = "POP_FACTION_0000002",
                    sectorID = req.sectorId,
                    groupType = "scavenger",
                    memberCount = 2,
                    memberActorIDs = { "actor_g1", "actor_g2" },
                    seed = 202,
                    source = "WORLD_POPULATION",
                }
            end,
        },
        Server = { Internal = {}, OnTick = function() end },
        WorldDirector = {
            Initialize = function(force)
                return PNC.PopulationDirector.Initialize(force)
            end,
        },
    }

    require "PNC/Director/Population/PNC_GenerationQueue"
    require "PNC/Director/Population/SettlementGenerator/PNC_SettlementGenerator_Commit"
    require "PNC/Director/Population/GroupGenerator/PNC_GroupGenerator_Commit"
    require "PNC/Director/Population/PNC_PopulationDirector"
    require "PNC/Server/Server/PNC_Server_Lifecycle"

    local seedEvents = {}
    PNC.WorldPopulation.Events.WorldSeedCommitted.Subscribe("test.observer", function(summary)
        seedEvents[#seedEvents + 1] = summary
    end, 10)

    -- Boot server!
    Events.OnServerStarted.Fire()

    if isDedicated then
        -- Must hold cleanly at PERSISTENCE_LOADED with 0 failures during 50 idle ticks!
        T.equal(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
            "Dedicated MP with 0 players stays at PERSISTENCE_LOADED")
        T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0,
            "Dedicated MP 0-player startup has 0 queue failures")

        -- Even if a request is explicitly queued before anchor, ReadinessGate holds it cleanly
        PNC.GenerationQueue.Enqueue("GROUP", { sectorId = "psector_35_32", priority = 50, qualifier = "EARLY" }, worldHour)
        PNC.PopulationDirector.ProcessQueues(worldHour)
        T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0,
            "Pre-anchor queue processing holds request without failing")
        T.equal(PNC.PopulationDirector.Internal.ReadinessGate.HeldCount, 1,
            "Pre-anchor request held cleanly in WAITING_WORLD_ANCHOR")

        for _ = 1, 50 do
            TickBus.Pump()
        end
        T.equal(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
            "50 idle MP ticks remain cleanly in PERSISTENCE_LOADED")

        -- Remote player joins -> anchor probe fires WORLD_ANCHORED -> SIMULATION_ACTIVE
        onlinePlayers = { hero }
        for _ = 1, 20 do
            TickBus.Pump()
        end
    end

    T.equal(WorldReadiness.GetStage(), "SIMULATION_ACTIVE", mode .. ": reaches SIMULATION_ACTIVE")
    T.equal(BootstrapServer.Completed, true, mode .. ": Core SurvivorWorld bootstrapped")
    T.equal(PNC.SurvivorWorldExtensions.Active, true, mode .. ": SurvivorWorldExtensions cutover active")

    -- Pump population queues after startup grace
    worldHour = worldHour + 2
    PNC.PopulationDirector.ProcessQueues(worldHour)

    local commCount, grpCount, facCount, actCount = 0, 0, 0, 0
    for _ in pairs(committedCommunities) do commCount = commCount + 1 end
    for _ in pairs(committedGroups) do grpCount = grpCount + 1 end
    for _ in pairs(committedFactions) do facCount = facCount + 1 end
    for _ in pairs(committedActors) do actCount = actCount + 1 end

    T.equal(commCount, 1, mode .. ": starter AI settlement committed")
    T.equal(grpCount, 1, mode .. ": starter AI group committed")
    T.equal(facCount, 2, mode .. ": AI factions committed")
    T.equal(actCount, 5, mode .. ": Core actor records committed")
    T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0, mode .. ": 0 generation failures")
    for i = 1, #logs do
        T.truthy(not string.find(logs[i], "CORE_GENERATION_REQUIRED", 1, true),
            mode .. ": zero CORE_GENERATION_REQUIRED errors")
    end

    -- Verify WorldSeedCommitted fired exactly once and replays to late subscribers
    T.equal(#seedEvents, 1, mode .. ": WorldSeedCommitted fired exactly once")
    local lateReplay = nil
    PNC.WorldPopulation.Events.WorldSeedCommitted.Subscribe("test.late_dthoomans", function(summary)
        lateReplay = summary
    end, 50)
    T.truthy(lateReplay ~= nil and lateReplay.communityCount == 1,
        mode .. ": WorldSeedCommitted replays immediately to late subscribers")

    return {
        commCount = commCount,
        grpCount = grpCount,
        facCount = facCount,
        actCount = actCount,
        seedCount = #seedEvents,
    }
end

local sp = runTopologyScenario("SINGLEPLAYER")
local mp = runTopologyScenario("DEDICATED_MP")

T.equal(sp.commCount, mp.commCount, "SP vs MP settlement count parity")
T.equal(sp.grpCount, mp.grpCount, "SP vs MP group count parity")
T.equal(sp.facCount, mp.facCount, "SP vs MP faction count parity")
T.equal(sp.actCount, mp.actCount, "SP vs MP actor count parity")
T.equal(sp.seedCount, mp.seedCount, "SP vs MP WorldSeedCommitted parity")

T.finish("pnc_world_generation_sp_mp_parity_smoke")
