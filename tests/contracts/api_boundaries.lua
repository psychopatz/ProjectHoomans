-- Tier 0 Consolidated API & Presence Boundary Contract Suite (107 boundaries)
-- Replaces 107 standalone *_presence_boundary_smoke.lua files in a single isolated Lua 5.1 pass.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("hoomans.api_boundaries", function()
    T.test("abstract_combat_resolver", function()
        -- uses shared kernel T
        local path = "PNC/Director/PNC_AbstractCombatResolver.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/AbstractCombatResolver/"
        local providers = {
            "PNC_AbstractCombatResolver_Math",
            "PNC_AbstractCombatResolver_Resources",
            "PNC_AbstractCombatResolver_Outcomes",
            "PNC_AbstractCombatResolver_Resolution",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Combat%.([%w_]+)%s*%("
            ) do publicFunctions[name] = true end
        end

        PNC = {
            DirectorConfig = {}, HoomansWorldView = {},
            AbstractCombatProfile = {}, AbstractBehaviorProfile = {},
            AbstractCasualtyResolver = {}, AbstractRetreatResolver = {},
            AbstractGroups = {},
        }
        local Combat = T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(Combat[name]), "function",
                "entry point preserves AbstractCombatResolver." .. name)
        end
        T.equal(publicCount, 1, "abstract-combat public function count")
        T.equal(type(Combat.Metrics), "table", "combat metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("abstract_director_debug", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Director/"
        local entry = T.read(ROOT .. "PNC_AbstractDirectorDebug.lua")
        local providers = ROOT .. "AbstractDirectorDebug/"
        local summaries = T.read(
            providers .. "PNC_AbstractDirectorDebug_Summaries.lua"
        )
        local snapshot = T.read(
            providers .. "PNC_AbstractDirectorDebug_Snapshot.lua"
        )
        local actions = T.read(
            providers .. "PNC_AbstractDirectorDebug_Actions.lua"
        )

        T.contains(entry, "PNC.AbstractDirectorDebug.Internal",
            "entry owns the internal namespace")
        T.contains(summaries, "function H.GroupSummary",
            "group summary stays behind the internal boundary")
        T.contains(snapshot, "function Debug.BuildSnapshot",
            "public snapshot API remains available")
        T.contains(actions, "function Debug.PerformAction",
            "public action API remains available")
        T.falsy(string.find(entry, "function Debug.PerformAction", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("abstract_encounter_resolver", function()
        -- uses shared kernel T
        local path = "PNC/Director/PNC_AbstractEncounterResolver.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/AbstractEncounterResolver/"
        local providers = {
            "PNC_AbstractEncounterResolver_Core",
            "PNC_AbstractEncounterResolver_State",
            "PNC_AbstractEncounterResolver_Hostile",
            "PNC_AbstractEncounterResolver_Displacement",
            "PNC_AbstractEncounterResolver_Resolution",
            "PNC_AbstractEncounterResolver_QueueProcessing",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local expectedFunctions = {
            "Enqueue",
            "EvaluateHostileResponse",
            "Resolve",
            "ProcessBatch",
        }
        for i = 1, #expectedFunctions do
            local name = expectedFunctions[i]
            T.equal(type(PNC.AbstractEncounterResolver[name]), "function",
                "entry point preserves AbstractEncounterResolver." .. name)
        end
        T.equal(type(PNC.AbstractEncounterResolver.Queue), "table",
            "encounter queue remains initialized")
        T.equal(type(PNC.AbstractEncounterResolver.QueuedIDs), "table",
            "queued encounter IDs remain initialized")
        T.equal(type(PNC.AbstractEncounterResolver.Metrics), "table",
            "encounter metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("abstract_group_manager", function()
        -- uses shared kernel T
        local path = "PNC/Director/PNC_AbstractGroupManager.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/AbstractGroupManager/"
        local providers = {
            "PNC_AbstractGroupManager_Core",
            "PNC_AbstractGroupManager_MobileImport",
            "PNC_AbstractGroupManager_Membership",
            "PNC_AbstractGroupManager_ThreatAndLOD",
            "PNC_AbstractGroupManager_State",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Groups%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.AbstractGroups[name]), "function",
                "entry point preserves AbstractGroups." .. name)
        end
        T.equal(publicCount, 19, "abstract-group-manager public function count")
        T.equal(type(PNC.AbstractGroups.Metrics), "table",
            "group metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("abstract_location_manager", function()
        -- uses shared kernel T
        local path = "PNC/Director/PNC_AbstractLocationManager.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/AbstractLocationManager/"
        local providers = {
            "PNC_AbstractLocationManager_Core",
            "PNC_AbstractLocationManager_Occupancy",
            "PNC_AbstractLocationManager_Queries",
            "PNC_AbstractLocationManager_Registration",
            "PNC_AbstractLocationManager_LoadedDiscovery",
            "PNC_AbstractLocationManager_MetaDiscovery",
            "PNC_AbstractLocationManager_Nearby",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Locations%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.AbstractLocations[name]), "function",
                "entry point preserves AbstractLocations." .. name)
        end
        T.equal(publicCount, 12, "abstract-location public function count")
        T.equal(type(PNC.AbstractLocations.Ref), "function",
            "location reference adapter remains public")
        T.equal(type(PNC.AbstractLocations.Cells), "table",
            "location spatial cells remain initialized")
        T.equal(type(PNC.AbstractLocations.Membership), "table",
            "location memberships remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("abstract_traversal", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Director/"
        local entry = T.read(ROOT .. "PNC_AbstractTraversal.lua")
        local providers = ROOT .. "AbstractTraversal/"
        local destinations = T.read(
            providers .. "PNC_AbstractTraversal_Destinations.lua"
        )
        local travel = T.read(providers .. "PNC_AbstractTraversal_Travel.lua")
        local batches = T.read(providers .. "PNC_AbstractTraversal_Batches.lua")

        T.contains(entry, "PNC.AbstractTraversal.Internal",
            "entry owns the internal namespace")
        T.contains(destinations, "function Traversal.ScoreDestination",
            "public destination scoring remains available")
        T.contains(travel, "function Traversal.Begin",
            "public travel start remains available")
        T.contains(travel, "function Traversal.Arrive",
            "public arrival remains available")
        T.contains(batches, "function Traversal.AdvanceBatch",
            "public bounded batch API remains available")
        T.falsy(string.find(entry, "function Traversal.Begin", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("abstract_world_types", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Director/PNC_AbstractWorldTypes.lua"
        )
        local prefix =
            "PNC/Core/Director/PNC_AbstractWorldTypes/"
        local providers = {
            "PNC_AbstractWorldTypes_Core",
            "PNC_AbstractWorldTypes_Profiles",
            "PNC_AbstractWorldTypes_Group",
            "PNC_AbstractWorldTypes_Location",
            "PNC_AbstractWorldTypes_Population",
            "PNC_AbstractWorldTypes_Registry",
        }
        local publicFunctions = {
            "SafeID",
            "IDArray",
            "Resources",
            "NormalizeLocationRef",
            "NormalizeCombatProfile",
            "NormalizeBehaviorProfile",
            "NormalizeAction",
            "NormalizeGroup",
            "NormalizeLocation",
            "NormalizePopulation",
            "NewRegistry",
            "NormalizeRegistry",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            DirectorConfig = {
                LOCATION_TYPES = { TEMPORARY = true },
                MISSIONS = { IDLE = true },
                GROUP_TYPES = { WANDERER = true },
                STATES = { IDLE = true },
                Population = { COMMITTED_GENERATION_HISTORY_LIMIT = 128 },
                SCHEMA_VERSION = 1,
                RECENT_THREAT_HISTORY_LIMIT = 24,
                ENCOUNTER_HISTORY_LIMIT = 100,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Director/PNC_AbstractWorldTypes.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.AbstractWorldTypes[functionName]),
                "function",
                "entry point should preserve AbstractWorldTypes." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("animation", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_Animation.lua"
        )
        local providers = {
            "PNC_Animation_BumpState",
            "PNC_Animation_LocomotionVariables",
            "PNC_Animation_NativeLocomotion",
            "PNC_Animation_LiveSetup",
            "PNC_Animation_Downed",
            "PNC_Animation_BumpPlayback",
            "PNC_Animation_BumpLifecycle",
            "PNC_Animation_LocomotionSync",
        }

        local previous = 0
        for index = 1, #providers do
            local needle = "require \"PNC/Core/Visuals/PNC_Animation/"
                .. providers[index] .. "\""
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, providers[index] .. " load order")
            previous = position
        end
    end)

    T.test("animation_scenes", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes.lua"
        )
        local providers = {
            "PNC_AnimationScenes_Normalization",
            "PNC_AnimationScenes_Registry",
            "PNC_AnimationScenes_Playback",
            "PNC_AnimationScenes_Lifecycle",
            "PNC_AnimationScenes_Safety",
            "PNC_AnimationScenes_Idle",
            "PNC_AnimationScenes_Tick",
        }
        local publicFunctions = {
            "Register",
            "Unregister",
            "Get",
            "List",
            "ListPools",
            "ChoosePoolScene",
            "Request",
            "Stop",
            "RequestFromPool",
            "Interrupt",
            "InterruptForSafety",
            "OnExternalBump",
            "TryIdle",
            "Tick",
            "StartSurrender",
            "StopSurrender",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Visuals/PNC_AnimationScenes/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.AnimationScenes[functionName]),
                "function",
                "entry point should preserve AnimationScenes." .. functionName
            )
        end
    end)

    T.test("animation_trace", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_AnimationTrace.lua"
        )
        local prefix = "PNC/Core/Visuals/PNC_AnimationTrace/"
        local providers = {
            "PNC_AnimationTrace_Core",
            "PNC_AnimationTrace_Capture",
            "PNC_AnimationTrace_Diagnostics",
            "PNC_AnimationTrace_Lifecycle",
            "PNC_AnimationTrace_Queries",
        }
        local publicFunctions = {
            "Begin", "Ensure", "Sample", "MarkFinishing", "End", "Get",
            "GetOverlayLine", "DumpBody", "DumpNPC", "DumpAll", "Reset",
            "SetEnabled",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = { Core = { Now = function() return 0 end } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationTrace.lua")
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.AnimationTrace[functionName]), "function",
                "entry point should preserve AnimationTrace." .. functionName)
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("api", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "shared", "PNC/Core/API/PNC_API.lua")
        local providers = {
            "Lifecycle", "HealthSnapshots", "MapPresentation", "DebugCommands",
            "Travel", "Conversations", "AnimationScenes", "MapCommands", "Identity",
        }
        local publicFunctions = {
            "Spawn", "Despawn", "SetOrder", "SetHostility", "SetLoadout",
            "SetEquipmentSlot",
            "ApplyDamage", "ApplyDebugWound", "ApplyDebugInfection",
            "ClearKnoxInfection", "DebugBandageAlmostDirty", "GetSnapshot",
            "GetCharacterPayload", "DebugCommand",
        }

        local previous = 0
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "PNC/Core/API/PNC_API/' .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/API/PNC_API.lua")
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.API[functionName]), "function",
                "entry point should preserve API." .. functionName)
        end
        for _, namespace in ipairs({
            "MapPresentation", "Travel", "Conversations", "AnimationScenes", "MapCommands", "Identity",
        }) do
            T.truthy(type(PNC.API[namespace]) == "table", namespace .. " namespace")
        end
        T.equal(type(PNC.API.Travel.Start), "function", "Travel.Start")
        T.equal(type(PNC.API.Conversations.RegisterBlock), "function", "Conversations.RegisterBlock")
        T.equal(type(PNC.API.AnimationScenes.Play), "function", "AnimationScenes.Play")
        T.equal(type(PNC.API.MapCommands.RegisterHandler), "function", "MapCommands.RegisterHandler")
        T.equal(type(PNC.API.Identity.Get), "function", "Identity.Get")
        T.equal(type(PNC.API.Identity.VerifyPayload), "function", "Identity.VerifyPayload")
        T.equal(type(PNC.API.Identity.ResolveOwnership), "function", "Identity.ResolveOwnership")
    end)

    T.test("base_validation_service", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Settlement/"
        local entry = T.read(ROOT .. "PNC_BaseValidationService.lua")
        local providers = ROOT .. "BaseValidationService/"
        local core = T.read(providers .. "PNC_BaseValidationService_Core.lua")
        local conflicts = T.read(
            providers .. "PNC_BaseValidationService_Conflicts.lua"
        )
        local territory = T.read(
            providers .. "PNC_BaseValidationService_Territory.lua"
        )
        local upgrades = T.read(
            providers .. "PNC_BaseValidationService_Upgrades.lua"
        )

        T.contains(entry, "PNC.BaseValidationService.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function Validation.ProjectFootprint",
            "public footprint projection remains available")
        T.contains(conflicts, "function Validation.CanCreate",
            "public creation validation remains available")
        T.contains(territory, "function Validation.CanChange",
            "public territory validation remains available")
        T.contains(upgrades, "function Validation.CanUpgradeHQ",
            "public HQ validation remains available")
        T.falsy(string.find(entry, "function Validation.CanCreate", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("body_lifecycle_startup", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup.lua"
        )
        local providers = {
            "PNC_BodyLifecycle_Startup_Identity",
            "PNC_BodyLifecycle_Startup_Removal",
            "PNC_BodyLifecycle_Startup_RecordCleanup",
            "PNC_BodyLifecycle_Startup_Sweep",
            "PNC_BodyLifecycle_Startup_Coordinator",
        }
        local publicFunctions = {
            "CleanupRecordShells",
            "SweepPersistedLiveShells",
            "InterceptLoadedShell",
            "BeginStartupBodyCleanup",
            "RunStartupBodyCleanupNow",
            "PumpStartupBodyCleanup",
            "IsStartupBodyCleanupComplete",
            "OnEarlyZombieUpdate",
            "OnEarlyLivingCharacter",
            "OnEarlyWorldReady",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Presence/PNC_BodyLifecycle/'
                    .. "PNC_BodyLifecycle_Startup/" .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            BodyLifecycle = { Internal = {} },
            Core = {},
            Const = {},
        }
        Events = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.BodyLifecycle[functionName]),
                "function",
                "entry point should preserve BodyLifecycle." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Presence/PNC_BodyLifecycle/"
                    .. "PNC_BodyLifecycle_Startup/" .. providers[i]
            ] = nil
        end
    end)

    T.test("building_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Production/PNC_BuildingService.lua")
        local prefix = "PNC/Production/BuildingService/"
        local providers = {
            "PNC_BuildingService_Context",
            "PNC_BuildingService_Snapshot",
            "PNC_BuildingService_Commands",
            "PNC_BuildingService_Preparation",
            "PNC_BuildingService_Placement",
            "PNC_BuildingService_Lifecycle",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] =
            function() return {} end
        package.preload["PsychopatzCore/World/PC_GridRegion"] =
            function() return {} end
        PNC = {
            BuildRecipeCatalog = {}, WorkRepository = {}, WorkDefinitions = {},
            WorkService = {
                CancellationHandlers = {},
                RegisterTargetProvider = function() end,
                RegisterPreparation = function() end,
                RegisterCompletion = function() end,
            },
        }
        T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_BuildingService.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.BuildingService[name]), "function",
                "entry point preserves BuildingService." .. name)
        end
        T.equal(publicCount, 4, "building-service public function count")
        -- The base projection ships only the blueprint queue; the recipe catalog is
        -- rebuilt client-side from SpriteConfigManager, so this entry point is public.
        T.truthy(publicFunctions.BuildQueueProjection,
            "building-service exposes the queue-only projection")
        T.equal(type(PNC.BuildingService.BuildQueueProjection), "function",
            "queue-only projection is callable")
        T.equal(type(PNC.WorkService.CancellationHandlers.BUILD_OBJECT), "function",
            "building cancellation handler remains registered")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = nil
        package.preload["PsychopatzCore/World/PC_GridRegion"] = nil
    end)

    T.test("colony_management", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Colony/PNC_ColonyManagement.lua")
        local prefix = "PNC/Colony/ColonyManagement/"
        local providers = {
            "PNC_ColonyManagement_Core",
            "PNC_ColonyManagement_DebugAccess",
            "PNC_ColonyManagement_ColonistActions",
            "PNC_ColonyManagement_FacilityDebug",
            "PNC_ColonyManagement_NearbyWater",
            "PNC_ColonyManagement_DebugNeeds",
            "PNC_ColonyManagement_Snapshots",
            "PNC_ColonyManagement_FactionCommands",
            "PNC_ColonyManagement_ActionSettlement",
            "PNC_ColonyManagement_ActionStorageColonists",
            "PNC_ColonyManagement_ActionProduction",
            "PNC_ColonyManagement_ActionWorkDebug",
            "PNC_ColonyManagement_Router",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Management%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { NeedsDefinitions = {} }
        T.load("ProjectHoomans", "server", "PNC/Colony/PNC_ColonyManagement.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.ColonyManagement[name]), "function",
                "entry point should preserve ColonyManagement." .. name)
        end
        T.equal(publicCount, 6, "public function declaration count")
        T.equal(type(PNC.ColonyManagement.CanUseDebug), "function",
            "debug authorization entry")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("colony_storage_deposits", function()
        -- uses shared kernel T
        local path =
            "PNC/Colony/Storage/ColonyStorageService/" ..
            "PNC_ColonyStorageService_Deposits.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix =
            "PNC/Colony/Storage/ColonyStorageService/" ..
            "ColonyStorageService_Deposits/"
        local providers = {
            "PNC_ColonyStorageService_Deposits_Player",
            "PNC_ColonyStorageService_Deposits_NPC",
            "PNC_ColonyStorageService_Deposits_Courier",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { ColonyStorageService = { Internal = {} } }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.ColonyStorageService[name]), "function",
                "entry point preserves ColonyStorageService." .. name)
        end
        T.equal(publicCount, 5, "deposits public function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("colony_storage_internal", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Colony/Storage/ColonyStorageService/"
        local entry = T.read(ROOT .. "PNC_ColonyStorageService_Internal.lua")
        local providers = ROOT .. "ColonyStorageService_Internal/"
        local core = T.read(
            providers .. "PNC_ColonyStorageService_Internal_Core.lua")
        local access = T.read(
            providers .. "PNC_ColonyStorageService_Internal_Access.lua")
        local transfers = T.read(
            providers .. "PNC_ColonyStorageService_Internal_Transfers.lua")

        T.contains(entry, "Internal.Definitions",
            "entry owns shared storage dependencies")
        T.contains(core, "function Internal.RecordActivity",
            "storage activity utilities remain available")
        T.contains(access, "function Service.ResolveForPlayer",
            "player storage resolution remains available")
        T.contains(transfers, "function Internal.TransferIntoStorage",
            "storage transfer mechanics remain available")
        T.falsy(string.find(entry, "function Internal.RecordActivity", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("colony_storage_production", function()
        -- uses shared kernel T
        local path =
            "PNC/Colony/Storage/ColonyStorageService/" ..
            "PNC_ColonyStorageService_Production.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix =
            "PNC/Colony/Storage/ColonyStorageService/" ..
            "ColonyStorageService_Production/"
        local providers = {
            "PNC_ColonyStorageService_Production_Core",
            "PNC_ColonyStorageService_Production_Reservations",
            "PNC_ColonyStorageService_Production_Transactions",
            "PNC_ColonyStorageService_Production_Transfers",
            "PNC_ColonyStorageService_Production_Queries",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        ] = function() return {} end
        PNC = {
            ColonyStorageService = { Internal = {} },
            ColonyStorageRepository = {},
        }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.ColonyStorageService[name]), "function",
                "entry point preserves ColonyStorageService." .. name)
        end
        T.equal(publicCount, 15, "storage-production public function count")
        T.equal(type(PNC.ColonyStorageService.SetTierForSettlement), "function",
            "storage tier transition belongs to the production service")
        T.equal(type(PNC.ColonyStorageService.ProductionReservations), "table",
            "production reservation state remains initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = nil
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        ] = nil
    end)

    T.test("colony_storage_source_adapters", function()
        -- uses shared kernel T
        local path = "PNC/Colony/Storage/ColonyStorageService/" ..
            "PNC_ColonyStorageService_SourceAdapters.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Colony/Storage/ColonyStorageService/" ..
            "ColonyStorageService_SourceAdapters/"
        local providers = {
            "PNC_ColonyStorageService_SourceAdapters_Player",
            "PNC_ColonyStorageService_SourceAdapters_Storage",
            "PNC_ColonyStorageService_SourceAdapters_Physical",
            "PNC_ColonyStorageService_SourceAdapters_AbstractNPC",
            "PNC_ColonyStorageService_SourceAdapters_LiveNPC",
            "PNC_ColonyStorageService_SourceAdapters_NPCBulk",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Internal%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        local itemRecordPath =
            "PsychopatzCore/Inventory/PsychopatzItemRecord"
        local stateCodecPath = "PNC/Core/Inventory/PNC_Inventory/" ..
            "Persistence/PNC_Inventory_CoreStateCodec"
        package.preload[itemRecordPath] = function() return {} end
        package.preload[stateCodecPath] = function()
            return { pseudoItem = function(item) return item end }
        end
        PNC = {
            ColonyStorageService = {
                Internal = { CoreInventory = {} },
            },
        }
        T.load("ProjectHoomans", "server", path)

        local internal = PNC.ColonyStorageService.Internal
        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(internal[name]), "function",
                "entry point preserves storage adapter " .. name)
        end
        T.equal(publicCount, 8, "storage source-adapter function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.loaded[itemRecordPath] = nil
        package.loaded[stateCodecPath] = nil
        package.preload[itemRecordPath] = nil
        package.preload[stateCodecPath] = nil
    end)

    T.test("combat_defense", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_Defense.lua"
        )
        local providers = {
            "PNC_Combat_Defense_State",
            "PNC_Combat_Defense_DamageChance",
            "PNC_Combat_Defense_NearMiss",
            "PNC_Combat_Defense_DamageModel",
            "PNC_Combat_Defense_Avoidance",
            "PNC_Combat_Defense_Resolve",
        }
        local publicFunctions = {
            "CountNearbyZombies",
            "Refresh",
            "CalculateDamageChance",
            "CalculateAvoidChance",
            "ResolveZombieAttack",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Combat/PNC_Combat_Defense/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_Defense.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.CombatDefense[functionName]),
                "function",
                "entry point should preserve CombatDefense." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Combat/PNC_Combat_Defense/" .. providers[i]
            ] = nil
        end
    end)

    T.test("combat_firearms", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_Firearms.lua"
        )
        local providers = {
            "PNC_Combat_Firearms_Descriptors",
            "PNC_Combat_Firearms_Magazine",
            "PNC_Combat_Firearms_ReloadOps",
            "PNC_Combat_Firearms_State",
            "PNC_Combat_Firearms_Actions",
            "PNC_Combat_Firearms_Debug",
        }
        local publicFunctions = {
            "IsPlayerOwned",
            "UsesInventoryAmmo",
            "HasUnlimitedReserve",
            "Describe",
            "GetMagazineState",
            "PrepareShot",
            "StartReload",
            "CompleteReload",
            "BuildDebugState",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Combat/PNC_Combat_Firearms/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Combat = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_Firearms.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Firearms[functionName]),
                "function",
                "entry point should preserve Firearms." .. functionName
            )
        end
    end)

    T.test("combat_zombie_reaction", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua"
        )
        local prefix = "PNC/Core/Combat/PNC_Combat_ZombieReaction/"
        local providers = {
            "PNC_Combat_ZombieReaction_Core",
            "PNC_Combat_ZombieReaction_Profile",
            "PNC_Combat_ZombieReaction_Shove",
            "PNC_Combat_ZombieReaction_Hits",
            "PNC_Combat_ZombieReaction_Runtime",
        }
        local publicFunctions = {
            "Start",
            "ResolveReactionProfile",
            "NormalizeHitReaction",
            "IsDamageReactionStateName",
            "IsDamageReactionState",
            "ApplyWeaponHit",
            "ApplyReplicatedHit",
            "IsEngineHitSettling",
            "Clear",
            "Pump",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = { Core = { Now = function() return 0 end } }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.CombatZombieReaction[functionName]),
                "function",
                "entry point should preserve CombatZombieReaction." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("community_debug", function()
        -- uses shared kernel T
        local path = "PNC/Communities/PNC_CommunityDebug.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Communities/CommunityDebug/"
        local providers = {
            "PNC_CommunityDebug_Core",
            "PNC_CommunityDebug_Summaries",
            "PNC_CommunityDebug_Snapshot",
            "PNC_CommunityDebug_Actions",
            "PNC_CommunityDebug_Format",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Debug%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.CommunityDebug[name]), "function",
                "entry point preserves CommunityDebug." .. name)
        end
        T.equal(publicCount, 3, "community-debug public function count")
        T.equal(type(PNC.CommunityDebugInternal), "table",
            "community-debug internals remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("community_director", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Communities/PNC_CommunityDirector.lua")
        local core = T.read(
            SERVER .. "Communities/CommunityDirector/PNC_CommunityDirector_Core.lua"
        )
        local generation = T.read(
            SERVER .. "Communities/CommunityDirector/PNC_CommunityDirector_Generation.lua"
        )
        local sites = T.read(
            SERVER .. "Communities/CommunityDirector/PNC_CommunityDirector_SiteSelection.lua"
        )
        local spawner = T.read(
            SERVER .. "Communities/CommunityDirector/PNC_CommunityDirector_NPCSpawner.lua"
        )

        T.contains(entry, "PNC.CommunityDirector.Internal",
            "entry owns the internal namespace")
        T.contains(entry, "PNC_CommunityDirector_Core",
            "entry loads core helpers")
        T.contains(entry, "PNC_CommunityDirector_Generation",
            "entry loads generation orchestration")
        T.contains(core, "function H.ResolveCommunity",
            "community lifecycle stays behind the internal boundary")
        T.contains(sites, "function H.ResolveSite",
            "site selection stays behind the internal boundary")
        T.contains(spawner, "function H.SpawnCommunityMembers",
            "NPC batch creation stays behind the internal boundary")
        T.contains(generation, "function Director.GenerateForFaction",
            "public generation API remains available")
        T.falsy(string.find(entry, "function Director.GenerateForFaction", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("community_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Communities/PNC_CommunityService.lua")
        local prefix = "PNC/Communities/CommunityService/"
        local providers = {
            "PNC_CommunityService_Core",
            "PNC_CommunityService_Indexes",
            "PNC_CommunityService_WorldView",
            "PNC_CommunityService_Queries",
            "PNC_CommunityService_Sites",
            "PNC_CommunityService_Affiliations",
            "PNC_CommunityService_Membership",
            "PNC_CommunityService_Leadership",
            "PNC_CommunityService_Attributes",
            "PNC_CommunityService_Supplies",
            "PNC_CommunityService_Lifecycle",
            "PNC_CommunityService_Validation",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Communities%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {
            Core = { GenerateID = function() return "community:1" end },
            CommunityConstants = {},
            CommunityTypes = {
                NewRegistry = function()
                    return { byID = {}, byFaction = {}, sitesByID = {}, revision = 0 }
                end,
                NormalizeRegistry = function(value) return value end,
                NormalizeCommunity = function(value) return value end,
            },
            CommunityMath = {
                IsInsideHomeArea = function() return false end,
                GetDistanceFromHome = function() return 0 end,
            },
            FactionTypes = {},
        }
        T.load("ProjectHoomans", "server", "PNC/Communities/PNC_CommunityService.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.Communities[name]), "function",
                "entry point should preserve Communities." .. name)
        end
        T.equal(publicCount, 42, "public function declaration count")
        T.equal(type(PNC.Communities.IsInsideHomeArea), "function",
            "inside-home alias")
        T.equal(type(PNC.Communities.GetDistanceFromHome), "function",
            "home-distance alias")
        T.equal(type(PNC.Communities.NormalizeRegistry), "function",
            "registry normalization alias")
        T.equal(type(PNC.Communities.NormalizeCommunity), "function",
            "community normalization alias")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("community_site_resolver", function()
        -- uses shared kernel T
        local path = "PNC/Communities/PNC_CommunitySiteResolver.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Communities/CommunitySiteResolver/"
        local providers = {
            "PNC_CommunitySiteResolver_Core",
            "PNC_CommunitySiteResolver_Description",
            "PNC_CommunitySiteResolver_Candidates",
            "PNC_CommunitySiteResolver_Finders",
            "PNC_CommunitySiteResolver_SpawnPoints",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Resolver%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.CommunitySiteResolver[name]), "function",
                "entry point preserves CommunitySiteResolver." .. name)
        end
        T.equal(publicCount, 7, "community-site-resolver public function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("community_validation", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(ROOT .. "Communities/PNC_CommunityValidation.lua")
        local providers = ROOT .. "Communities/CommunityValidation/"
        local core = T.read(providers .. "PNC_CommunityValidation_Core.lua")
        local registry = T.read(
            providers .. "PNC_CommunityValidation_Registry.lua")

        T.contains(entry, "PNC.CommunityValidation.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.SafePersistent",
            "persistence checks stay behind the internal boundary")
        T.contains(registry, "function Validation.ValidateRegistry",
            "community registry validation remains available")
        T.contains(registry, "function Validation.RepairIndexes",
            "explicit index repair remains available")
        T.falsy(string.find(entry, "function Validation.ValidateRegistry", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("companion_vehicle", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Vehicles/PNC_CompanionVehicle.lua"
        )
        local providers = {
            "PNC_CompanionVehicle_Utilities",
            "PNC_CompanionVehicle_ReservationData",
            "PNC_CompanionVehicle_SeatSelection",
            "PNC_CompanionVehicle_ReservationMarker",
            "PNC_CompanionVehicle_Boarding",
            "PNC_CompanionVehicle_Tick",
            "PNC_CompanionVehicle_Audit",
        }
        local publicFunctions = {
            "IsReservationItem",
            "GetSeatReservation",
            "IsPassenger",
            "Tick",
            "Release",
            "AuditLoadedReservations",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Vehicles/PNC_CompanionVehicle/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
            Registry = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Vehicles/PNC_CompanionVehicle.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.CompanionVehicle[functionName]),
                "function",
                "entry point should preserve CompanionVehicle." .. functionName
            )
        end
    end)

    T.test("conduct_service", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Social/PNC_ConductService.lua")
        local root = SERVER .. "Social/ConductService/"
        local core = T.read(root .. "PNC_ConductService_Core.lua")
        local internals = T.read(root .. "PNC_ConductService_EvidenceInternals.lua")
        local queries = T.read(root .. "PNC_ConductService_Queries.lua")
        local social = T.read(root .. "PNC_ConductService_SocialEvents.lua")
        local actions = T.read(root .. "PNC_ConductService_EvidenceActions.lua")

        T.contains(entry, "PNC.Conduct.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.Resolve",
            "owner resolution stays behind the internal boundary")
        T.contains(internals, "function H.PrepareEvidence",
            "evidence preparation stays behind the internal boundary")
        T.contains(queries, "function Conduct.GetForEntity",
            "public queries remain available")
        T.contains(social, "function Conduct.PrepareSocialEvent",
            "public social-event preparation remains available")
        T.contains(actions, "function Conduct.AddEvidence",
            "public evidence actions remain available")
        T.falsy(string.find(entry, "function Conduct.AddEvidence", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("constants", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Base/PNC_Constants.lua"
        )
        local providers = {
            "Identity", "NetworkCommands", "Orders", "SchedulingPresence",
            "TravelPathing", "BehaviorInventory", "HealthThreats",
            "ReplicationBodies", "CombatTactics",
        }

        local previous = 0
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "PNC/Core/Base/PNC_Constants/'
                .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")

        local count = 0
        for _ in pairs(PNC.Const) do count = count + 1 end
        -- Change detector: update this when a constant is intentionally added or
        -- removed so the growth is reviewed instead of silent.
        T.equal(count, 707, "constant key count")
        T.equal(PNC.Const.CMD_CARRY_REQUEST, "CarryRequest",
            "carry request transport contract")
        T.equal(PNC.Const.CMD_STAMINA_BATCH, "StaminaBatch",
            "batched stamina transport contract")
        T.equal(PNC.Const.PERSISTENCE_VERSION, 16, "persistence contract")
        T.equal(PNC.Const.NETWORK_PAYLOAD_BUDGET_BYTES, 786432,
            "server payload budget contract")
        T.equal(PNC.Const.NETWORK_PAYLOAD_ENVELOPE, "pncOversize",
            "payload refusal envelope contract")
        T.equal(PNC.Const.NETWORK_PAYLOAD_CHUNK, "pncChunk",
            "payload chunk envelope contract")
        T.equal(PNC.Const.CMD_FULL_SYNC_REQUEST, "RequestFullSync", "network contract")
        T.equal(PNC.Const.CMD_STARTING_COMPANION_CUSTOMIZATION,
            "StartingCompanionCustomization",
            "starting-companion customization transport contract")
        T.equal(PNC.Const.CMD_BANDITS_INCOMING_DAMAGE, "BanditsIncomingDamage",
            "Bandits damage request contract")
        T.equal(PNC.Const.CMD_LLM_REQUEST_RESERVE, "LLMRequestReserve",
            "llm request reservation contract")
        T.equal(PNC.Const.CMD_LLM_REQUEST_RELEASE, "LLMRequestRelease",
            "llm request release contract")
        T.truthy(PNC.Const.CMD_SEMANTIC_INTERACTION_LIFECYCLE,
            "semantic interaction lifecycle command contract")
        T.equal(PNC.Const.CMD_SEMANTIC_SCENE_SPEECH, "SemanticSceneSpeech",
            "semantic scene speech transport contract")
        T.equal(PNC.Const.CMD_SEMANTIC_SCENE_RESPONSE, "SemanticSceneResponse",
            "semantic scene response transport contract")
        T.equal(PNC.Const.CMD_SEMANTIC_SOCIAL_DEBUG_REQUEST,
            "RequestSemanticSocialDebug",
            "semantic social audit request transport contract")
        T.equal(PNC.Const.CMD_SEMANTIC_SOCIAL_DEBUG, "SemanticSocialDebug",
            "semantic social audit response transport contract")
        T.equal(PNC.Const.CMD_COMBAT_ENCOUNTER_INTENT_STATE,
            "CombatEncounterIntentState",
            "runtime combat encounter intent state command contract")
        T.equal(PNC.Const.CMD_CHOREOGRAPHY_REQUEST, "ChoreographyRequest",
            "Puppet Opera request contract")
        T.equal(PNC.Const.CMD_CHOREOGRAPHY_STATE, "ChoreographyState",
            "Puppet Opera state contract")
        T.equal(PNC.Const.CMD_CHOREOGRAPHY_TRACE, "ChoreographyTrace",
            "Puppet Opera trace contract")
        T.equal(PNC.Const.CMD_UNIFIED_AI_DEBUG_REQUEST, "RequestUnifiedAIDebug",
            "unified AI debug request contract")
        T.equal(PNC.Const.CMD_UNIFIED_AI_DEBUG, "UnifiedAIDebug",
            "unified AI debug snapshot contract")
        T.equal(PNC.Const.TRAVEL_SCHEMA_VERSION, 2, "travel contract")
        T.equal(PNC.Const.TRAVEL_LIVE_PROGRESS_TIMEOUT_MS, 12000,
            "live travel watchdog contract")
        T.equal(PNC.Const.FOLLOW_RETREAT_MAX_DISTANCE,
            PNC.Const.FOLLOW_COMBAT_LEASH_DISTANCE, "derived follow constant")
        T.equal(PNC.Const.COMBAT_DEBUG_VISIBLE_ZOMBIE_LIMIT, 6, "final provider loaded")
        T.truthy((tonumber(PNC.Const.COMBAT_STANCE_HOLD_MS) or 0) > 0,
            "weapon-drawn fighting-mode hold contract")
    end)

    T.test("construction_lifecycle", function()
        -- uses shared kernel T
        local path = "PNC/Production/ConstructionService/" ..
            "PNC_ConstructionService_Lifecycle.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Production/ConstructionService/" ..
            "ConstructionService_Lifecycle/"
        local providers = {
            "PNC_ConstructionService_Lifecycle_Targets",
            "PNC_ConstructionService_Lifecycle_Preparation",
            "PNC_ConstructionService_Lifecycle_Requirements",
            "PNC_ConstructionService_Lifecycle_Refunds",
            "PNC_ConstructionService_Lifecycle_Completions",
            "PNC_ConstructionService_Lifecycle_Cancellation",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        local targets = {}
        local preparations = {}
        local completions = {}
        PNC = {
            ConstructionService = { Internal = {} },
            WorkService = {
                CancellationHandlers = {},
                RegisterTargetProvider = function(operation, handler)
                    targets[operation] = handler
                end,
                RegisterPreparation = function(operation, handler)
                    preparations[operation] = handler
                end,
                RegisterCompletion = function(operation, handler)
                    completions[operation] = handler
                end,
            },
        }
        T.load("ProjectHoomans", "server", path)

        local internal = PNC.ConstructionService.Internal
        for _, name in ipairs({
            "ResolveTarget",
            "Prepare",
            "ConstructionRequirements",
            "CancellationRefund",
        }) do
            T.equal(type(internal[name]), "function",
                "lifecycle preserves internal " .. name)
        end
        T.equal(type(PNC.ConstructionService.Queries.GetCancellationRefund),
            "function", "cancellation-refund query remains public")
        for _, operation in ipairs({
            "CONSTRUCT",
            "RECONSTRUCT",
            "DECONSTRUCT",
        }) do
            T.equal(type(targets[operation]), "function",
                operation .. " target provider remains registered")
            T.equal(type(completions[operation]), "function",
                operation .. " completion remains registered")
            T.equal(type(PNC.WorkService.CancellationHandlers[operation]),
                "function", operation .. " cancellation remains registered")
        end
        T.equal(type(preparations.CONSTRUCT), "function",
            "construct preparation remains registered")
        T.equal(type(preparations.RECONSTRUCT), "function",
            "reconstruct preparation remains registered")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("construction_queueing", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Production/ConstructionService/"
        local entry = T.read(ROOT .. "PNC_ConstructionService_Queueing.lua")
        local providers = ROOT .. "ConstructionService_Queueing/"
        local build = T.read(providers .. "PNC_ConstructionService_Queueing_Build.lua")
        local deconstruct = T.read(providers .. "PNC_ConstructionService_Queueing_Deconstruct.lua")
        local reconstruct = T.read(providers .. "PNC_ConstructionService_Queueing_Reconstruct.lua")
        T.contains(build, "function Service.QueueBuild", "build queue remains available")
        T.contains(deconstruct, "function Service.QueueDeconstruct", "deconstruct queue remains available")
        T.contains(reconstruct, "function Service.QueueReconstruct", "reconstruct queue remains available")
        T.falsy(string.find(entry, "function Service.QueueBuild", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("conversation_authority", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "server",
            "PNC/Conversation/PNC_ConversationAuthority.lua")
        local recruitSource = T.read("ProjectHoomans", "server",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Recruit.lua")
        local choiceSource = T.read("ProjectHoomans", "server",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Choice.lua")
        local prefix = "PNC/Conversation/ConversationAuthority/"
        local providers = {
            "PNC_ConversationAuthority_Context",
            "PNC_ConversationAuthority_BuildContext",
            "PNC_ConversationAuthority_Validation",
            "PNC_ConversationAuthority_Category",
            "PNC_ConversationAuthority_Recruit",
            "PNC_ConversationAuthority_AmbientVisit",
            "PNC_ConversationAuthority_Choice",
            "PNC_ConversationAuthority_Choice_Handle_Context",
            "PNC_ConversationAuthority_Choice_Handle_Effects",
            "PNC_ConversationAuthority_Choice_Handle_Response",
            "PNC_ConversationAuthority_Choice_Handle",
            "PNC_ConversationAuthority_Recruit_Handle_Context",
            "PNC_ConversationAuthority_Recruit_Handle_Effects",
            "PNC_ConversationAuthority_Recruit_Handle_Response",
            "PNC_ConversationAuthority_Recruit_Handle",
        }

        local previousByRoot = {}
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local providerRoot = source
            if provider:find("Recruit_Handle", 1, true) then
                providerRoot = recruitSource
            elseif provider:find("Choice_Handle", 1, true) then
                providerRoot = choiceSource
            end
            local position = assert(providerRoot:find(needle, 1, true), needle)
            local previous = previousByRoot[providerRoot] or 0
            T.truthy(position > previous, provider .. " load order")
            previousByRoot[providerRoot] = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Authority%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { Conversation = {} }
        PsychopatzCore = { Conversation = {} }
        package.preload["PNC/Conversation/PNC_ConversationHistory"] = function()
            PNC.Conversation.History = {}
            return PNC.Conversation.History
        end
        package.preload[
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
        ] = function()
            PsychopatzCore.Conversation.TextCatalog = {}
            return PsychopatzCore.Conversation.TextCatalog
        end
        T.load("ProjectHoomans", "server",
            "PNC/Conversation/PNC_ConversationAuthority.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.Conversation.Authority[name]), "function",
                "entry point preserves Conversation.Authority." .. name)
        end
        T.equal(publicCount, 5, "conversation-authority function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PNC/Conversation/PNC_ConversationHistory"] = nil
        package.preload[
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
        ] = nil
    end)

    T.test("conversation_registry", function()
        -- uses shared kernel T
        local source = T.read(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry.lua"
        )
        local providers = {
            "Utilities",
            "NodeValidation",
            "Validation",
            "Mutations",
            "Queries",
            "Handlers",
            "Fingerprint",
        }
        local publicFunctions = {
            "ValidateCategory",
            "ValidateBlock",
            "RegisterCategory",
            "UnregisterCategory",
            "RegisterBlock",
            "UnregisterBlock",
            "GetCategory",
            "GetBlock",
            "ListCategories",
            "ListBlocks",
            "RegisterConditionHandler",
            "UnregisterConditionHandler",
            "RegisterCategoryEligibilityProvider",
            "UnregisterCategoryEligibilityProvider",
            "EvaluateCategoryEligibility",
            "RegisterEffectHandler",
            "UnregisterEffectHandler",
            "GetFingerprint",
            "CollectTextKeys",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load(
            "PsychopatzCore",
            "common",
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PsychopatzCore.Conversation.Registry[functionName]),
                "function",
                "entry point should preserve Registry." .. functionName
            )
        end
    end)

    T.test("conversation_rules", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Blocks/PNC_ConversationRules.lua"
        )
        local prefix =
            "PNC/Conversation/Blocks/PNC_ConversationRules/"
        local providers = {
            "PNC_ConversationRules_Conditions",
            "PNC_ConversationRules_RelationshipEffects",
            "PNC_ConversationRules_WorldEffects",
            "PNC_ConversationRules_Evaluation",
            "PNC_ConversationRules_Effects",
        }
        local publicFunctions = {
            "EvaluateGate",
            "EvaluateAll",
            "MatchesAudience",
            "CheckRepeat",
            "ValidateEffects",
            "ApplyEffects",
            "SimulateEffects",
        }

        local registryNeedle =
            'require "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry"'
        local previous = assert(source:find(registryNeedle, 1, true))
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Blocks/PNC_ConversationRules.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Conversation.Rules[functionName]),
                "function",
                "entry point should preserve Rules." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("conversation_scene", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/PNC_ConversationScene.lua"
        )
        local prefix = "PNC/Conversation/PNC_ConversationScene/"
        local providers = {
            "PNC_ConversationScene_Core",
            "PNC_ConversationScene_Registration",
            "PNC_ConversationScene_Threat",
            "PNC_ConversationScene_Lease",
            "PNC_ConversationScene_Ceasefire",
            "PNC_ConversationScene_Commands",
        }
        local publicFunctions = {
            "EnsureRegistered",
            "HasThreat",
            "Begin",
            "End",
            "ReserveLLMRequest",
            "ClearLLMRequest",
            "ReleaseLLMRequest",
            "ValidateLLMRequest",
            "Pump",
            "HandleClientCommand",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/PNC_ConversationScene.lua"
        )
        T.equal(PNC.ConversationScene.ID, "social.conversation", "scene ID")
        T.equal(
            PNC.ConversationScene.CMD_CEASEFIRE,
            "conversationCeasefire",
            "ceasefire command"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.ConversationScene[functionName]),
                "function",
                "entry point should preserve ConversationScene." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("crafting_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Production/PNC_CraftingService.lua")
        local prefix = "PNC/Production/CraftingService/"
        local providers = {
            "PNC_CraftingService_Core",
            "PNC_CraftingService_Commands",
            "PNC_CraftingService_Completions",
            "PNC_CraftingService_Lifecycle",
            "PNC_CraftingService_Queries",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for namespace, name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)%.([%w_]+)"
            ) do
                publicFunctions[namespace .. "." .. name] = true
            end
        end

        package.preload["PNC/Production/PNC_WorkInputService"] =
            function() return {} end
        PNC = {
            WorkService = {
                CancellationHandlers = {},
                RegisterPreparation = function() end,
                RegisterCollection = function() end,
                RegisterCompletion = function() end,
            },
        }
        T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_CraftingService.lua")

        local publicCount = 0
        for qualifiedName in pairs(publicFunctions) do
            publicCount = publicCount + 1
            local namespace, name = qualifiedName:match("^([^.]+)%.(.+)$")
            T.equal(type(PNC.CraftingService[namespace][name]), "function",
                "entry point preserves CraftingService." .. qualifiedName)
        end
        T.equal(publicCount, 5, "crafting-service public function count")
        T.equal(type(PNC.WorkService.CancellationHandlers.CRAFT), "function",
            "craft cancellation handler remains registered")
        T.equal(type(PNC.WorkService.CancellationHandlers.DISASSEMBLE), "function",
            "disassembly cancellation handler remains registered")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PNC/Production/PNC_WorkInputService"] = nil
    end)

    T.test("debug_companion_recruit", function()
        -- uses shared kernel T
        local path = "PNC/Companions/PNC_DebugCompanionRecruit.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Companions/DebugCompanionRecruit/"
        local providers = {
            "PNC_DebugCompanionRecruit_Core",
            "PNC_DebugCompanionRecruit_Community",
            "PNC_DebugCompanionRecruit_Ownership",
            "PNC_DebugCompanionRecruit_Persistence",
            "PNC_DebugCompanionRecruit_Assignment",
            "PNC_DebugCompanionRecruit_Reconciliation",
            "PNC_DebugCompanionRecruit_Commands",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Recruit%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.DebugCompanionRecruit[name]), "function",
                "entry point preserves DebugCompanionRecruit." .. name)
        end
        T.equal(publicCount, 8, "debug companion recruit public function count")
        T.equal(PNC.Recruitment, PNC.DebugCompanionRecruit,
            "legacy Recruitment alias remains stable")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("director_config", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Director/PNC_DirectorConfig.lua"
        )
        local providers = {
            "PNC_DirectorConfig_Core",
            "PNC_DirectorConfig_Behavior",
            "PNC_DirectorConfig_Combat",
            "PNC_DirectorConfig_Archetypes",
            "PNC_DirectorConfig_Population",
        }
        local expectedTables = {
            "GROUP_TYPES",
            "MISSIONS",
            "STATES",
            "Scavenging",
            "ResourceNeeds",
            "Behavior",
            "Intent",
            "CombatResolution",
            "Casualties",
            "Retreat",
            "EncounterQueue",
            "ARCHETYPES",
            "COMBAT",
            "Population",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Director/PNC_DirectorConfig/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Director/PNC_DirectorConfig.lua"
        )
        for i = 1, #expectedTables do
            local tableName = expectedTables[i]
            T.equal(
                type(PNC.DirectorConfig[tableName]),
                "table",
                "entry point should preserve DirectorConfig." .. tableName
            )
        end
        T.equal(
            type(PNC.DirectorConfig.GetArchetype),
            "function",
            "entry point should preserve DirectorConfig.GetArchetype"
        )
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Director/PNC_DirectorConfig/" .. providers[i]
            ] = nil
        end
    end)

    T.test("equipment", function()
        -- uses shared kernel T
        local source = assert(io.open(
            T.path("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment.lua"),
            "r"
        )):read("*a")

        local providers = {
            "PNC_Equipment_Descriptors",
            "PNC_Equipment_VisualState",
            "PNC_Equipment_Worn",
            "PNC_Equipment_Attached",
            "PNC_Equipment_Hands",
            "PNC_Equipment_Apply",
            "PNC_Equipment_Replica",
            "PNC_Equipment_CombatState",
            "PNC_Equipment_Describe",
        }

        local previous = 0
        for i = 1, #providers do
            local needle = "require \"PNC/Core/Equipment/PNC_Equipment/"
                .. providers[i] .. "\""
            local position = assert(source:find(needle, 1, true), needle)
            assert(position > previous, providers[i] .. " load order")
            previous = position
        end

        print("PASS pnc_equipment_presence_boundary_smoke")
    end)

    T.test("equipment_slots", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Equipment/PNC_Equipment_Slots.lua"
        )
        local providers = {
            "Locations", "VisualNormalization", "SlotMetadata", "LoadoutState",
            "AttachmentResolution", "Ordering", "VisualCapture",
            "VisualSummaries", "CharacterCapture",
        }
        local publicFunctions = {
            "VisualStateFromItemState", "StoreVisualStateInItemState",
            "NormalizeLoadoutSpec", "EnsureRecordEquipment", "SetLoadout",
            "SetPrimary", "SetSecondary", "SetAttached", "SetWorn",
            "ResolveAttachedSlotType", "ResolveAttachedLocation", "SetAttachedByItem",
            "GetOrderedWornEntries", "GetOrderedAttachedEntries",
            "CaptureItemVisualState", "BuildPrimaryVisualSummary",
            "BuildWornVisualSummary", "CaptureCharacterLoadout",
            "CopyCharacterLoadout",
        }

        local previous = 0
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "PNC/Core/Equipment/PNC_Equipment_Slots/'
                .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment_Slots.lua")

        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.Equipment[functionName]), "function",
                "entry point should preserve Equipment." .. functionName)
        end
        T.truthy(type(PNC.Equipment.Internal) == "table",
            "providers should share an internal contract")
    end)

    T.test("facility_definitions", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Settlement/PNC_FacilityDefinitions.lua"
        )
        local prefix = "PNC/Core/Settlement/PNC_FacilityDefinitions/"
        local providers = {
            "PNC_FacilityDefinitions_Core",
            "PNC_FacilityDefinitions_Stockpile",
            "PNC_FacilityDefinitions_Farm",
            "PNC_FacilityDefinitions_Workstations",
        }
        local publicFunctions = {
            "GetComponentIconPath",
            "Register",
            "Get",
            "GetLevel",
            "GetComponentCosts",
            "GetComponentBuildWork",
            "RequiresComponentConstruction",
            "GetComponentLimit",
            "RequiresWorkZone",
        }
        local facilityIDs = {
            "stockpile",
            "farm",
            "research_facility",
            "workshop",
        }
        local retiredIDs = {
            "water_collector",
            "bedroom",
            "barracks",
            "living_room",
            "dining_room",
            "hospital",
        }

        local previous = 0
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Settlement/PNC_FacilityDefinitions.lua"
        )
        for i = 1, #retiredIDs do
            T.equal(PNC.FacilityDefinitions.Get(retiredIDs[i]), nil,
                retiredIDs[i] .. " is retired from settlement facilities")
        end
        T.equal(PNC.FacilityDefinitions.SCHEMA_VERSION, 1, "schema version")
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.FacilityDefinitions[functionName]),
                "function",
                "entry point should preserve FacilityDefinitions." .. functionName
            )
        end
        for i = 1, #facilityIDs do
            local facilityID = facilityIDs[i]
            T.truthy(
                PNC.FacilityDefinitions.Get(facilityID),
                "entry point should register " .. facilityID
            )
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        T.equal(PNC.FacilityDefinitions.RequiresWorkZone("farm", 1), true,
            "farm explicitly opts into a labor standing area")
        T.equal(PNC.FacilityDefinitions.RequiresWorkZone("workshop", 1), false,
            "workshop does not invent a labor standing area")
    end)

    T.test("facility_jobs_service", function()
        -- uses shared kernel T
        local path = "PNC/Settlement/FacilityJobs/PNC_FacilityJobs_Service.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix =
            "PNC/Settlement/FacilityJobs/FacilityJobs_Service/"
        local providers = {
            "PNC_FacilityJobs_Service_Core",
            "PNC_FacilityJobs_Service_ManualTargets",
            "PNC_FacilityJobs_Service_ManualWater",
            "PNC_FacilityJobs_Service_ManualSleep",
            "PNC_FacilityJobs_Service_ManualStart",
            "PNC_FacilityJobs_Service_Toggle",
            "PNC_FacilityJobs_Service_Resolution",
            "PNC_FacilityJobs_Service_Start_Targeting",
            "PNC_FacilityJobs_Service_StartState",
            "PNC_FacilityJobs_Service_Start",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Jobs%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FacilityJobs[name]), "function",
                "entry point preserves FacilityJobs." .. name)
        end
        T.equal(publicCount, 4, "facility-jobs public function count")
        T.equal(type(PNC.FacilityJobsServiceInternal.BaseForRecord), "function",
            "forward base resolver remains available to manual targets")

        local startStateSource = T.read(
            "ProjectHoomans", "server", prefix
                .. "PNC_FacilityJobs_Service_StartState.lua")
        local startStateProviders = {
            "PNC_FacilityJobs_Service_StartState_Activity",
            "PNC_FacilityJobs_Service_StartState_Order",
        }
        previous = 0
        for i = 1, #startStateProviders do
            local provider = startStateProviders[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(startStateSource:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " start-state load order")
            previous = position
        end

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("facility_reservations", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Settlement/"
        local entry = T.read(ROOT .. "PNC_FacilityReservations.lua")
        local providers = ROOT .. "FacilityReservations/"
        local core = T.read(providers .. "PNC_FacilityReservations_Core.lua")
        local capabilities = T.read(
            providers .. "PNC_FacilityReservations_Capabilities.lua"
        )
        local acquisition = T.read(
            providers .. "PNC_FacilityReservations_Acquisition.lua"
        )

        T.contains(entry, "PNC.FacilityReservations.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function Reservations.Reserve",
            "reservation lifecycle remains available")
        T.contains(capabilities, "function Reservations.HasCapacity",
            "capability capacity remains available")
        T.contains(acquisition, "function PNC.FacilityService.AcquireActivity",
            "activity acquisition remains available")
        T.falsy(string.find(entry, "function Reservations.Reserve", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("facility_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Settlement/PNC_FacilityService.lua")
        local prefix = "PNC/Settlement/FacilityService/"
        local providers = {
            "PNC_FacilityService_Core",
            "PNC_FacilityService_Creation",
            "PNC_FacilityService_Targets",
            "PNC_FacilityService_Upgrades",
            "PNC_FacilityService_Settings",
            "PNC_FacilityService_ComponentInternals",
            "PNC_FacilityService_ComponentCommands",
            "PNC_FacilityService_AnchorFinalization",
            "PNC_FacilityService_Removal",
            "PNC_FacilityService_Queries",
            "PNC_FacilityService_Snapshots",
            "PNC_FacilityService_Bootstrap",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        package.loaded["PsychopatzCore/World/PC_GridRegion"] = {
            intersects = function() return false end,
        }
        PNC = {
            SettlementRepository = {
                State = { facilities = {}, components = {} },
                Load = function() end,
                MarkDirty = function() end,
                GetFacility = function() return nil end,
                GetComponent = function() return nil end,
            },
            FacilityValidationService = {
                CalculateOperationalState = function() return "OPERATIONAL" end,
            },
            FacilityDefinitions = {},
            BaseService = { Get = function() return nil end },
        }
        T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_FacilityService.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FacilityService[name]), "function",
                "entry point should preserve FacilityService." .. name)
        end
        T.equal(publicCount, 22, "public function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.loaded["PsychopatzCore/World/PC_GridRegion"] = nil
    end)

    T.test("facility_validation", function()
        -- uses shared kernel T
        local path = "PNC/Settlement/PNC_FacilityValidationService.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Settlement/FacilityValidationService/"
        local providers = {
            "PNC_FacilityValidationService_Core",
            "PNC_FacilityValidationService_Footprint",
            "PNC_FacilityValidationService_Components",
            "PNC_FacilityValidationService_Operational",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Validation%.([%w_]+)%s*%("
            ) do publicFunctions[name] = true end
        end

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] =
            function() return {} end
        package.preload["PsychopatzCore/World/PC_GridRegion"] =
            function() return {} end
        PNC = {
            SettlementRepository = {}, FacilityDefinitions = {}, Farming = {},
        }
        local Validation = T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(Validation[name]), "function",
                "entry point preserves FacilityValidationService." .. name)
        end
        T.equal(publicCount, 7, "facility-validation public function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = nil
        package.preload["PsychopatzCore/World/PC_GridRegion"] = nil
    end)

    T.test("faction_behavior", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Factions/PNC_FactionBehavior.lua")
        local prefix = "PNC/Factions/FactionBehavior/"
        local providers = {
            "PNC_FactionBehavior_Context",
            "PNC_FactionBehavior_Intent",
            "PNC_FactionBehavior_OrderPlanning",
            "PNC_FactionBehavior_Application",
            "PNC_FactionBehavior_ReconciliationQueue",
            "PNC_FactionBehavior_ReconciliationPump",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Behavior%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionBehavior.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FactionBehavior[name]), "function",
                "entry point should preserve FactionBehavior." .. name)
        end
        T.equal(publicCount, 10, "faction-behavior function declaration count")
        T.equal(type(PNC.FactionBehavior.ReconciliationQueue), "table",
            "entry point should preserve reconciliation queue state")
        T.equal(type(PNC.FactionBehavior.ReconciliationKeys), "table",
            "entry point should preserve reconciliation key state")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("faction_debug", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Factions/PNC_FactionDebug.lua")
        local prefix = "PNC/Factions/FactionDebug/"
        local providers = {
            "PNC_FactionDebug_Core",
            "PNC_FactionDebug_Summaries",
            "PNC_FactionDebug_NPCDiagnostics",
            "PNC_FactionDebug_Snapshots",
            "PNC_FactionDebug_ActionCreation",
            "PNC_FactionDebug_ActionMobileGroups",
            "PNC_FactionDebug_ActionMembership",
            "PNC_FactionDebug_ActionDiplomacy",
            "PNC_FactionDebug_ActionDiagnostics",
            "PNC_FactionDebug_ActionIncidents",
            "PNC_FactionDebug_Router",
            "PNC_FactionDebug_Formatting",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Debug%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionDebug.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FactionDebug[name]), "function",
                "entry point should preserve FactionDebug." .. name)
        end
        T.equal(publicCount, 5, "public function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("faction_incident_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Factions/PNC_FactionIncidentService.lua")
        local prefix = "PNC/Factions/FactionIncidentService/"
        local providers = {
            "PNC_FactionIncidentService_Context",
            "PNC_FactionIncidentService_Escalation",
            "PNC_FactionIncidentService_IncidentMutation",
            "PNC_FactionIncidentService_AttackPreflight",
            "PNC_FactionIncidentService_AttackAggregation",
            "PNC_FactionIncidentService_Runtime",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionIncidentService.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FactionIncidentService[name]), "function",
                "entry point should preserve FactionIncidentService." .. name)
        end
        T.equal(publicCount, 6, "faction-incident function declaration count")
        T.equal(type(PNC.FactionIncidentService.RuntimeEpisodes), "table",
            "entry point should preserve runtime episodes")
        T.equal(type(PNC.FactionIncidentService.RuntimeCallbackIDs), "table",
            "entry point should preserve callback dedupe state")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("faction_service", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "server", "PNC/Factions/PNC_FactionService.lua")
        local prefix = "PNC/Factions/FactionService/"
        local providers = {
            "PNC_FactionService_State",
            "PNC_FactionService_RegistryIndexes",
            "PNC_FactionService_WorldView",
            "PNC_FactionService_Queries",
            "PNC_FactionService_Creation",
            "PNC_FactionService_NPCTransfers",
            "PNC_FactionService_NPCRoles",
            "PNC_FactionService_PlayerLookup",
            "PNC_FactionService_MobileGroups",
            "PNC_FactionService_PlayerMembershipCommands",
            "PNC_FactionService_RefugeeTreaties",
            "PNC_FactionService_PlayerSuccession",
            "PNC_FactionService_Pacification",
            "PNC_FactionService_PlayerFactionLifecycle",
            "PNC_FactionService_PlayerFactionPresentation",
            "PNC_FactionService_Relations",
            "PNC_FactionService_TreatyMutation",
            "PNC_FactionService_TreatyCommands",
            "PNC_FactionService_PlayerAggression",
            "PNC_FactionService_NPCAggression",
            "PNC_FactionService_Lifecycle",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for functionName in providerSource:gmatch(
                "function%s+Factions%.([%w_]+)"
            ) do
                publicFunctions[functionName] = true
            end
        end

        PNC = {
            Core = { GenerateID = function() return "faction:1" end },
            FactionConstants = {},
            FactionArchetypes = {},
            EntityRef = {},
            FactionTypes = {
                NewFactionRegistry = function()
                    return { byID = {}, revision = 0 }
                end,
                NormalizeFactionRegistry = function(value) return value end,
                NormalizeFaction = function(value) return value end,
                NormalizeAffiliation = function(value) return value end,
            },
        }
        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionService.lua")

        local publicCount = 0
        for functionName, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.Factions[functionName]), "function",
                "entry point should preserve Factions." .. functionName)
        end
        T.equal(publicCount, 93, "public function declaration count")
        T.equal(type(PNC.Factions.Peek), "function", "FactionService Peek helper preserved")
        T.equal(type(PNC.Factions.ForEachActiveMobileGroup), "function", "FactionService ForEachActiveMobileGroup helper preserved")
        T.equal(type(PNC.Factions.TouchMobileAmbientCheck), "function", "FactionService TouchMobileAmbientCheck helper preserved")
        T.equal(type(PNC.Factions.NormalizeFactionRegistry), "function",
            "registry normalization alias")
        T.equal(type(PNC.Factions.NormalizeFaction), "function",
            "faction normalization alias")
        T.equal(type(PNC.Factions.NormalizeAffiliation), "function",
            "affiliation normalization alias")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("faction_toll_service", function()
        -- uses shared kernel T
        local path = "PNC/Factions/PNC_FactionTollService.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Factions/FactionTollService/"
        local providers = {
            "PNC_FactionTollService_Core",
            "PNC_FactionTollService_Money",
            "PNC_FactionTollService_Relationships",
            "PNC_FactionTollService_Responses",
            "PNC_FactionTollService_Pump",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Tolls%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FactionTolls[name]), "function",
                "entry point preserves FactionTolls." .. name)
        end
        T.equal(publicCount, 2, "faction-toll public function count")
        T.equal(type(PNC.FactionTolls.PendingByPlayerKey), "table",
            "pending demands remain initialized")
        T.equal(type(PNC.FactionTolls.InsideByPlayerKey), "table",
            "inside-state map remains initialized")
        T.equal(type(PNC.FactionTolls.DepartureByPlayerKey), "table",
            "departure-state map remains initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("faction_types", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Factions/PNC_FactionTypes.lua"
        )
        local providers = {
            "Base", "Policy", "Diplomacy", "Incidents", "Relations",
            "Affiliations", "Factions", "Registry", "Equality",
        }
        local publicFunctions = {
            "IsValidFactionID", "IsValidNPCID", "IsValidFactionArchetype",
            "IsValidMembershipStatus", "IsValidFactionRole", "IsValidFactionRank",
            "NormalizeMobileGroup", "NormalizePlayerPacification",
            "NormalizePlayerPacifications", "NormalizePolicy", "NewPolicy",
            "MakeDiplomacyKey", "NormalizeDiplomacy", "NormalizeIncident",
            "NormalizeRelation", "NewRelation", "NormalizeAffiliation",
            "NewAffiliation", "AppendFormerFaction", "NormalizeFaction",
            "NewFaction", "NormalizeFactionRegistry", "NewFactionRegistry",
            "NormalizeTags", "AreEqual",
        }

        local previous = 0
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "PNC/Core/Factions/PNC_FactionTypes/'
                .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            FactionConstants = {}, FactionArchetypes = {}, EntityRef = {},
            FactionDiplomacyMath = {}, FactionIncidentDefinitions = {},
            FactionBalance = {}, FactionEmblems = {},
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Factions/PNC_FactionTypes.lua")

        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.FactionTypes[functionName]), "function",
                "entry point should preserve FactionTypes." .. functionName)
        end

        T.truthy(type(PNC.FactionTypes.Internal) == "table",
            "providers should share an internal contract")
    end)

    T.test("faction_validation", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Factions/PNC_FactionValidation.lua")
        local prefix = "PNC/Factions/FactionValidation/"
        local providers = {
            "PNC_FactionValidation_Context",
            "PNC_FactionValidation_Relations",
            "PNC_FactionValidation_Factions",
            "PNC_FactionValidation_Registry",
            "PNC_FactionValidation_Repair",
            "PNC_FactionValidation_Scenarios",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Validation%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionValidation.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FactionValidation[name]), "function",
                "entry point preserves FactionValidation." .. name)
        end
        T.equal(publicCount, 5, "faction-validation function declaration count")
        T.equal(#PNC.FactionValidation.Scenarios, 14,
            "faction-validation scenario catalog preserved")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("farming_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Farming/PNC_FarmingService.lua")
        local providerSource = T.read("ProjectHoomans", "server",
            "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
        T.contains(providerSource, "function Provider.GetRecoveryState",
            "farming provider exposes recovery state")
        local prefix = "PNC/Farming/FarmingService/"
        local providers = {
            "PNC_FarmingService_Context",
            "PNC_FarmingService_Commands",
            "PNC_FarmingService_Materials",
            "PNC_FarmingService_Snapshots",
            "PNC_FarmingService_Zones",
            "PNC_FarmingService_Ticks",
            "PNC_FarmingService_AbstractTicks",
            "PNC_FarmingService_Provider",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingService.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.FarmingService[name]), "function",
                "entry point preserves FarmingService." .. name)
        end
        T.equal(publicCount, 17, "farming-service function declaration count")
        T.equal(type(PNC.FarmingService.CreateZone), "function",
            "entry point exposes FarmingService.CreateZone")
        T.equal(type(PNC.FarmingService.ApplyDeferredFarmPlow), "function",
            "entry point exposes FarmingService.ApplyDeferredFarmPlow")
        T.equal(type(PNC.FarmingService.HasActionableWork), "function",
            "entry point exposes FarmingService.HasActionableWork")
        T.equal(type(PNC.FarmingService.Internal.Provider), "table",
            "farming task provider preserved")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("group_generator", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Director/Population/"
        local entry = T.read(ROOT .. "PNC_GroupGenerator.lua")
        local selection = T.read(
            ROOT .. "GroupGenerator/PNC_GroupGenerator_Selection.lua"
        )
        local planning = T.read(
            ROOT .. "GroupGenerator/PNC_GroupGenerator_Planning.lua"
        )
        local rollback = T.read(
            ROOT .. "GroupGenerator/PNC_GroupGenerator_Rollback.lua"
        )
        local commit = T.read(
            ROOT .. "GroupGenerator/PNC_GroupGenerator_Commit.lua"
        )

        T.contains(entry, "PNC.GroupGenerator.Internal",
            "entry owns the internal namespace")
        T.contains(selection, "function Generator.ChooseArchetype",
            "public archetype selection remains available")
        T.contains(planning, "function Generator.BuildPlan",
            "public planning API remains available")
        T.contains(planning, "function Generator.Validate",
            "public validation API remains available")
        T.contains(rollback, "function H.RollbackFaction",
            "rollback stays behind the internal boundary")
        T.contains(commit, "function Generator.Commit",
            "public commit API remains available")
        T.falsy(string.find(entry, "function Generator.Commit", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("group_needs", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(ROOT .. "Needs/PNC_GroupNeeds.lua")
        local providers = ROOT .. "Needs/GroupNeeds/"
        local listeners = T.read(providers .. "PNC_GroupNeeds_Listeners.lua")
        local state = T.read(providers .. "PNC_GroupNeeds_State.lua")
        local update = T.read(providers .. "PNC_GroupNeeds_Update.lua")
        local debugApi = T.read(providers .. "PNC_GroupNeeds_Debug.lua")

        T.contains(entry, "PNC.GroupNeeds.Internal",
            "entry owns the internal namespace")
        T.contains(listeners, "function Needs.RegisterListener",
            "local listener API remains available")
        T.contains(state, "function Needs.Set",
            "need state mutation remains available")
        T.contains(update, "function Needs.Update",
            "rate-based updates remain available")
        T.contains(debugApi, "function Needs.DebugAbstractScavenge",
            "debug simulation remains available")
        T.falsy(string.find(entry, "function Needs.Update", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("health", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health.lua"
        )
        local providers = {
            "PNC_Health_LiveState",
            "PNC_Health_Incapacitation",
            "PNC_Health_Death",
            "PNC_Health_Damage",
            "PNC_Health_Update",
        }
        local publicFunctions = {
            "Ensure",
            "MarkRecentDamage",
            "EnterIncapacitated",
            "ResumeFromIncapacitated",
            "Revive",
            "Recover",
            "CanRevive",
            "ApplyDamageToPlayer",
            "IsDead",
            "Kill",
            "ApplyDamage",
            "ApplyStrainDamage",
            "Update",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Health/PNC_Health/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Health[functionName]),
                "function",
                "entry point should preserve Health." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Health/PNC_Health/" .. providers[i]
            ] = nil
        end
    end)

    T.test("home_duty", function()
        -- uses shared kernel T
        local path = "PNC/Production/PNC_HomeDutyService.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Production/HomeDutyService/"
        local providers = {
            "PNC_HomeDutyService_Core",
            "PNC_HomeDutyService_Queries",
            "PNC_HomeDutyService_Commands",
            "PNC_HomeDutyService_Arrivals",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] =
            function() return { get = function() return nil end } end
        package.preload["PsychopatzCore/World/PC_GridRegion"] =
            function() return { containsXY = function() return false end } end
        PNC = { HomeDutyService = {} }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.HomeDutyService[name]), "function",
                "entry point preserves HomeDutyService." .. name)
        end
        T.equal(publicCount, 16, "home-duty public function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = nil
        package.preload["PsychopatzCore/World/PC_GridRegion"] = nil
    end)

    T.test("individual_needs", function()
        -- uses shared kernel T
        local path = "PNC/Needs/PNC_IndividualNeeds.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Needs/IndividualNeeds/"
        local providers = {
            "PNC_IndividualNeeds_Core",
            "PNC_IndividualNeeds_Actions",
            "PNC_IndividualNeeds_Nutrition",
            "PNC_IndividualNeeds_Evolution",
            "PNC_IndividualNeeds_Lifecycle",
        }

        local previous = 0
        local directFunctions = {}
        local commandFunctions = {}
        local queryFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Needs%.([%w_]+)%s*%("
            ) do directFunctions[name] = true end
            for name in providerSource:gmatch(
                "function%s+Needs%.Commands%.([%w_]+)"
            ) do commandFunctions[name] = true end
            for name in providerSource:gmatch(
                "function%s+Needs%.Queries%.([%w_]+)"
            ) do queryFunctions[name] = true end
        end

        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return { emit = function() end }
        end
        PNC = {
            NeedsDefinitions = {}, NeedsUtils = {}, PlayerNeedsModel = {},
            EventTypes = {},
        }
        local Needs = T.load("ProjectHoomans", "server", path)

        local directCount = 0
        for name in pairs(directFunctions) do
            directCount = directCount + 1
            T.equal(type(Needs[name]), "function",
                "entry point preserves IndividualNeeds." .. name)
        end
        T.equal(directCount, 28, "individual-needs direct function count")
        local commandCount = 0
        for name in pairs(commandFunctions) do
            commandCount = commandCount + 1
            T.equal(type(Needs.Commands[name]), "function",
                "entry point preserves IndividualNeeds.Commands." .. name)
        end
        T.equal(commandCount, 3, "individual-needs command function count")
        local queryCount = 0
        for name in pairs(queryFunctions) do
            queryCount = queryCount + 1
            T.equal(type(Needs.Queries[name]), "function",
                "entry point preserves IndividualNeeds.Queries." .. name)
        end
        T.equal(queryCount, 1, "individual-needs query function count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PsychopatzCore/Events/PC_EventBus"] = nil
    end)

    T.test("inventory_items", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_Items.lua"
        )
        local prefix =
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_Items/"
        local providers = {
            "PNC_Inventory_Items_State",
            "PNC_Inventory_Items_Metadata",
            "PNC_Inventory_Items_FoodProfiles",
            "PNC_Inventory_Items_DefinitionState",
            "PNC_Inventory_Items_Payloads",
            "PNC_Inventory_Items_Construction",
            "PNC_Inventory_Items_Weights",
        }
        local publicFunctions = {
            "SanitizeItemState",
            "GetContainerProfile",
            "GetFoodProfile",
            "RegisterFoodProfileProvider",
            "GetItemDefinitionState",
            "NormalizeItemState",
            "ResolveItemState",
            "GetEncumbranceState",
            "RebuildCaches",
        }
        local internalFunctions = {
            "sanitizeItemState",
            "getContainerProfile",
            "getFoodProfile",
            "getItemWeight",
            "getItemCapacity",
            "itemToPayload",
            "itemToPersistencePayload",
            "createItem",
            "normalizeLegacyBagSlot",
            "ensureIdentityCard",
            "calculateWeights",
            "getContainerRawWeight",
            "findItemByTemplateKey",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = { Inventory = { Internal = {} } }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_Items.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Inventory[functionName]),
                "function",
                "entry point should preserve Inventory." .. functionName
            )
        end
        for i = 1, #internalFunctions do
            local functionName = internalFunctions[i]
            T.equal(
                type(PNC.Inventory.Internal[functionName]),
                "function",
                "entry point should preserve Internal." .. functionName
            )
        end
        PNC.Inventory.RegisterFoodProfileProvider(function()
            return { offAge = 2 }
        end)
        T.equal(PNC.Inventory.GetFoodProfile("Base.ProfileProviderFood"), nil,
            "food profile lookup tolerates an unavailable string normalizer")
        PNC.Inventory.Internal.normalizeString = function(value)
            value = tostring(value or "")
            return value ~= "" and value or nil
        end
        T.equal(PNC.Inventory.GetFoodProfile("Base.ProfileProviderFood").offAge, 2,
            "food profile provider supplies deterministic lifecycle metadata")
        PNC.Inventory.RegisterFoodProfileProvider(function()
            return { offAge = 4 }
        end)
        T.equal(PNC.Inventory.GetFoodProfile("Base.ProfileProviderFood").offAge, 4,
            "provider replacement clears the cached food profile")
        PNC.Inventory.RegisterFoodProfileProvider(nil)
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("inventory_mutations", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations.lua"
        )
        local prefix = "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations/"
        local providers = {
            "PNC_Inventory_Mutations_Delta",
            "PNC_Inventory_Mutations_Items",
            "PNC_Inventory_Mutations_Flags",
            "PNC_Inventory_Mutations_Equipment",
        }
        local providerFunctions = {
            Delta = { "ApplyDelta" },
            Items = { "CanAccept", "AddItems", "RemoveItems" },
            Flags = { "SetFavorite", "SetInteractionLocked" },
            Equipment = {
                "SetEquipped", "EquipPrimary", "SetWaterContainer",
                "ClearWaterContainer", "SetWorn", "ClearWorn",
            },
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        for provider, functions in pairs(providerFunctions) do
            local providerSource = T.read(
                "ProjectHoomans",
                "shared",
                prefix .. "PNC_Inventory_Mutations_" .. provider .. ".lua"
            )
            for i = 1, #functions do
                T.contains(
                    providerSource,
                    "function Inventory." .. functions[i],
                    provider .. " should own Inventory." .. functions[i]
                )
            end
        end
    end)

    T.test("item_utility", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/") .. "Supply/"
        local entry = T.read(ROOT .. "PNC_ItemUtility.lua")
        local providers = ROOT .. "ItemUtility/"
        local core = T.read(providers .. "PNC_ItemUtility_Core.lua")
        local profiles = T.read(providers .. "PNC_ItemUtility_StaticProfiles.lua")
        local descriptors = T.read(providers .. "PNC_ItemUtility_Descriptors.lua")

        T.contains(entry, "PNC.ItemUtility.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.ProbeFor",
            "safe item probing stays behind the internal boundary")
        T.contains(profiles, "function Utility.GetStatic",
            "static item profiles remain available")
        T.contains(descriptors, "function Utility.DescribeCoreRecord",
            "runtime item descriptors remain available")
        T.falsy(string.find(entry, "function Utility.GetStatic", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("mobile_group_director", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Director/PNC_MobileGroupDirector.lua")
        local prefix = "PNC/Director/MobileGroupDirector/"
        local providers = {
            "PNC_MobileGroupDirector_Core",
            "PNC_MobileGroupDirector_Sites",
            "PNC_MobileGroupDirector_Members",
            "PNC_MobileGroupDirector_Ambient",
            "PNC_MobileGroupDirector_DepartureTargets",
            "PNC_MobileGroupDirector_Departures",
            "PNC_MobileGroupDirector_Debug",
            "PNC_MobileGroupDirector_Generation",
            "PNC_MobileGroupDirector_Relocation",
            "PNC_MobileGroupDirector_Pump",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Director%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_MobileGroupDirector.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.MobileGroupDirector[name]), "function",
                "entry point preserves MobileGroupDirector." .. name)
        end
        T.equal(publicCount, 12, "mobile-group-director public function count")
        T.equal(PNC.MobileGroupDirectorInternal.PumpIntervalMs, 5000,
            "pump interval remains initialized before pump provider")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("nearby_resource_locator", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "World/"
        local entry = T.read(ROOT .. "PNC_NearbyResourceLocator.lua")
        local providers = ROOT .. "NearbyResourceLocator/"
        local core = T.read(providers .. "PNC_NearbyResourceLocator_Core.lua")
        local items = T.read(providers .. "PNC_NearbyResourceLocator_Items.lua")
        local objects = T.read(providers .. "PNC_NearbyResourceLocator_Objects.lua")

        T.contains(entry, "PNC.NearbyResourceLocator.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.Call",
            "safe engine interop stays behind the internal boundary")
        T.contains(items, "function Locator.Find",
            "public nearby-item query remains available")
        T.contains(objects, "function Locator.FindObject",
            "public nearby-object query remains available")
        T.contains(core, "function Locator.Invalidate",
            "public cache invalidation remains available")
        T.falsy(string.find(entry, "function Locator.Find(", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("nearby_water_service", function()
        -- uses shared kernel T
        local path = "PNC/World/PNC_NearbyWaterService.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/World/NearbyWaterService/"
        local providers = {
            "PNC_NearbyWaterService_Core",
            "PNC_NearbyWaterService_Origin",
            "PNC_NearbyWaterService_Approach",
            "PNC_NearbyWaterService_Discovery",
            "PNC_NearbyWaterService_Consumption",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.NearbyWaterService[name]), "function",
                "entry point preserves NearbyWaterService." .. name)
        end
        T.equal(publicCount, 16, "nearby-water public function count")
        T.equal(PNC.NearbyWaterService.DISCOVERY_RADIUS, 24,
            "nearby-water discovery radius is widened")
        T.equal(PNC.NearbyWaterService.COMMIT_RADIUS, 3,
            "nearby-water interaction radius remains strict")
        T.equal(PNC.NearbyWaterService.RADIUS, 24,
            "nearby-water public search radius follows discovery")
        T.equal(PNC.NearbyWaterService.MAX_DRINK_LITERS, 1,
            "nearby-water drink cap remains stable")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("needs_debug", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Needs/PNC_NeedsDebug.lua")
        local summaries = T.read(
            SERVER .. "Needs/NeedsDebug/PNC_NeedsDebug_Summaries.lua"
        )
        local snapshot = T.read(
            SERVER .. "Needs/NeedsDebug/PNC_NeedsDebug_Snapshot.lua"
        )
        local actions = T.read(
            SERVER .. "Needs/NeedsDebug/PNC_NeedsDebug_Actions.lua"
        )

        T.contains(entry, "PNC.NeedsDebug.Internal",
            "entry owns the internal namespace")
        T.contains(summaries, "function H.IndividualSummary",
            "summary construction stays behind the internal boundary")
        T.contains(snapshot, "function Debug.BuildSnapshot",
            "public snapshot API remains available")
        T.contains(actions, "function Debug.PerformAction",
            "public action API remains available")
        T.contains(actions, "function Debug.CleanupIndividual",
            "public cleanup API remains available")
        T.falsy(string.find(entry, "function Debug.PerformAction", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("network_server", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/PNC_Network_Server.lua"
        )
        local providers = {
            "PNC_Network_Server_Transport",
            "PNC_Network_Server_RosterInterest",
            "PNC_Network_Server_Broadcasts",
            "PNC_Network_Server_Character",
            "PNC_Network_Server_DebugPayloads",
            "PNC_Network_Server_Colony",
            "PNC_Network_Server_Social",
        }
        local publicFunctions = {
            "QueueRosterDelta",
            "QueueRosterSnapshot",
            "QueuePeriodicRoster",
            "RefreshInterestSets",
            "FlushRosterDeltas",
            "BroadcastRecord",
            "BroadcastRemoval",
            "BroadcastDeathMarkerRemoval",
            "BroadcastBodyRemoval",
            "BroadcastFullSync",
            "SendCharacterPayload",
            "CanViewCharacter",
            "SendInventoryDelta",
            "TrackInventoryRecipient",
            "PushInventoryDelta",
            "SendDebugRoster",
            "SendRelationshipDebug",
            "SendConversationRelationship",
            "SendConversationRelationshipForNPC",
            "SendNPCKnowledge",
            "SendPlayerBootstrap",
            "SendNPCPresentation",
            "SendKnowledgeDisclosure",
            "SendKnowledgeDebug",
            "SendFactionDebug",
            "SendFactionMembers",
            "SendCommunityDebug",
            "SendNeedsDebug",
            "SendDirectorDebug",
            "SendColonyManagement",
            "SendSettlementDelta",
            "SendColonyKnowledgeDelta",
            "SendWorldDiscovery",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Networking/PNC_Network_Server/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {
                Now = function() return 12 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = {
                MODULE = "PNC",
                CMD_CHARACTER_PAYLOAD = "CharacterPayload",
                CMD_INVENTORY_DELTA = "InventoryDelta",
                CHARACTER_DETAIL_DISTANCE = 20,
            },
            Inventory = {
                BuildDeltaPayload = function(record, sinceRevision)
                    return {
                        npcId = record.id,
                        fromRevision = sinceRevision,
                        inventoryRevision = record.inventory.revision,
                        ops = { { op = "update", itemID = "water" } },
                    }
                end,
            },
            RelationshipPresentation = {
                BuildForConversation = function(_, npcID)
                    return {
                        npcID = tostring(npcID),
                        exists = true,
                        approval = 4,
                        respect = 2,
                        familiarity = 1,
                        state = "indifferent",
                        revision = 3,
                    }
                end,
            },
            Network = {
                ServerState = {
                    interests = {},
                    rosterDeltas = {},
                },
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/PNC_Network_Server.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Network[functionName]),
                "function",
                "entry point should preserve Network." .. functionName
            )
        end

        local sent
        isServer = function() return true end
        sendServerCommand = function(_, module, command, payload)
            sent = { module = module, command = command, payload = payload }
        end
        T.truthy(PNC.Network.SendConversationRelationshipForNPC(
            {},
            "npc-central",
            "gift",
            {
                source = "gift",
                eventID = "event-central",
                relationshipDelta = { approval = 2, respect = 1 },
                relationshipBefore = { approval = 2, respect = 1 },
            }
        ), "central relationship sender")
        T.equal(sent.payload.summary.npcID, "npc-central",
            "central sender includes NPC summary")
        T.equal(sent.payload.source, "gift",
            "central sender preserves source")
        T.equal(sent.payload.relationshipDelta.approval, 2,
            "central sender preserves relationship delta")
        T.equal(sent.payload.eventID, "event-central",
            "central sender preserves event id")

        local player = {
            getUsername = function() return "owner" end,
            getAccessLevel = function() return "admin" end,
        }
        local inventoryRecord = {
            id = "npc-inventory",
            inventory = { revision = 1 },
        }
        PNC.Network.BuildCharacterPayload = function(record)
            return {
                npcId = record.id,
                inventory = { revision = record.inventory.revision },
            }
        end
        T.truthy(PNC.Network.SendCharacterPayload(player, inventoryRecord),
            "detail payload registers an inventory recipient")
        T.equal(PNC.Network.ServerState.inventoryRecipients.owner.revisions[
            "npc-inventory"], 1, "recipient remembers the detail revision")
        inventoryRecord.inventory.revision = 2
        T.equal(PNC.Network.PushInventoryDelta(inventoryRecord), 1,
            "changed inventory pushes one delta to the open detail recipient")
        T.equal(sent.command, "InventoryDelta", "push uses the inventory delta command")
        T.equal(sent.payload.fromRevision, 1, "delta starts at the cached revision")
        T.equal(PNC.Network.ServerState.inventoryRecipients.owner.revisions[
            "npc-inventory"], 2, "recipient revision advances after the delta")

        local localPlayer = {}
        local localSent
        isServer = function() return false end
        isClient = function() return false end
        sendServerCommand = nil
        getSpecificPlayer = function() return localPlayer end
        triggerEvent = function(_, _, command, payload)
            localSent = { command = command, payload = payload }
        end
        T.truthy(PNC.Network.SendInventoryDelta(localPlayer, {
            id = "npc-local",
            inventory = { revision = 3 },
        }, 2), "single-player detail delta uses the local command fallback")
        T.equal(localSent.command, "InventoryDelta",
            "single-player fallback reaches the client command channel")
    end)

    T.test("npc_knowledge_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Knowledge/PNC_NPCKnowledgeService.lua")
        local prefix = "PNC/Knowledge/NPCKnowledgeService/"
        local providers = {
            "PNC_NPCKnowledgeService_Core",
            "PNC_NPCKnowledgeService_Normalization",
            "PNC_NPCKnowledgeService_Persistence",
            "PNC_NPCKnowledgeService_Resolution",
            "PNC_NPCKnowledgeService_Evidence",
            "PNC_NPCKnowledgeService_JournalsAndDisclosure",
            "PNC_NPCKnowledgeService_PlayerSnapshots",
            "PNC_NPCKnowledgeService_DebugSnapshots",
            "PNC_NPCKnowledgeService_Discovery",
            "PNC_NPCKnowledgeService_DebugCommands",
            "PNC_NPCKnowledgeService_Hooks",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Knowledge%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Knowledge/PNC_NPCKnowledgeService.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.NPCKnowledge[name]), "function",
                "entry point should preserve NPCKnowledge." .. name)
        end
        -- Re-baselined for the gift-preference knowledge entry points
        -- (`GetGiftPreference`, `RecordGiftPreferences`). The guard still asserts every
        -- declared entry point is reachable through the composition root, so a new
        -- provider function must be added to this count deliberately.
        T.equal(publicCount, 30, "public function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("npc_supply_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Supply/PNC_NPCSupplyService.lua")
        local prefix = "PNC/Supply/NPCSupplyService/"
        local providers = {
            "PNC_NPCSupplyService_Context",
            "PNC_NPCSupplyService_Acquisition",
            "PNC_NPCSupplyService_Personal",
            "PNC_NPCSupplyService_Process",
            "PNC_NPCSupplyService_Queries",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { SupplyInventory = { Commands = {}, Queries = {} } }
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzInventory"
        ] = function() return {} end
        package.preload[
            "PNC/Colony/Storage/PNC_ColonyStorageRepository"
        ] = function() return {} end
        package.preload["PsychopatzCore/Events/PC_EventBus"] =
            function() return {} end
        package.preload["PNC/Core/Events/PNC_EventDefinitions"] =
            function() return {} end
        T.load("ProjectHoomans", "server", "PNC/Supply/PNC_NPCSupplyService.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.NPCSupplyService[name]), "function",
                "entry point preserves NPCSupplyService." .. name)
        end
        T.equal(publicCount, 6, "NPC-supply-service function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzInventory"
        ] = nil
        package.preload[
            "PNC/Colony/Storage/PNC_ColonyStorageRepository"
        ] = nil
        package.preload["PsychopatzCore/Events/PC_EventBus"] = nil
        package.preload["PNC/Core/Events/PNC_EventDefinitions"] = nil
    end)

    T.test("npc_wounds", function()
        -- uses shared kernel T
        local entry = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds.lua"
        )
        local calls = {}
        require = function(name)
            calls[#calls + 1] = name
            return {}
        end
        PNC = {}

        T.load(entry)

        local expected = {
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Diagnostics",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_ClothingCoverage",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Clothing",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_WholeBody",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Infection",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_ZombieAttack",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Debug",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Treatment",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BloodDrops",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Update",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Snapshot",
        }

        for index = 1, #expected do
            T.equal(
                calls[index],
                expected[index],
                "NPCWounds dependency " .. tostring(index)
            )
        end
        T.equal(#calls, #expected, "NPCWounds dependency count")
    end)

    T.test("pathing", function()
        -- uses shared kernel T
        local registrationPath = require "tests/support/domain_bootstrap"

        local ROOT = T.path("ProjectHoomans", "root", "")

        local SHARED_SEGMENTS = {
            ["PNC/Composition/PNC_SharedComposition_Foundation"] =
                "shared/PNC/Composition/PNC_SharedComposition_Foundation.lua",
            ["PNC/Composition/PNC_SharedComposition_IdentitySocial"] =
                "shared/PNC/Composition/PNC_SharedComposition_IdentitySocial.lua",
            ["PNC/Composition/PNC_SharedComposition_InventoryWorld"] =
                "shared/PNC/Composition/PNC_SharedComposition_InventoryWorld.lua",
            ["PNC/Composition/PNC_SharedComposition_CombatRuntime"] =
                "shared/PNC/Composition/PNC_SharedComposition_CombatRuntime.lua",
            ["PNC/Composition/PNC_SharedComposition_Final"] =
                "shared/PNC/Composition/PNC_SharedComposition_Final.lua",
        }

        local function capture(path)
            local calls = {}
            local originalRequire = require
            require = function(name)
                local segment = SHARED_SEGMENTS[name] or registrationPath(ROOT, 'shared', name)
                if segment then
                    T.load(ROOT .. segment)
                else
                    calls[#calls + 1] = name
                end
                return true
            end
            T.load(path)
            require = originalRequire
            return calls
        end

        local function indexOf(values, expected)
            for index = 1, #values do
                if values[index] == expected then return index end
            end
            return nil
        end

        local resetBody
        local resetRecord
        local resetReason
        local traversalQuery = function() return true, "test" end
        PNC = {
            PathService = {
                Reset = function(body, record, reason)
                    resetBody = body
                    resetRecord = record
                    resetReason = reason
                    return true, "reset"
                end,
                IsTraversalActive = traversalQuery,
            },
        }

        local pathServiceCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_PathService.lua"
        )
        local expectedPathServiceCalls = {
            "PNC/Core/Pathing/PNC_TraversalAction",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Context",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Facing",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_AmbientFacing",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Interactions",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_TraversalRuntime",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Lane",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Motion",
        }
        for index = 1, #expectedPathServiceCalls do
            T.equal(pathServiceCalls[index], expectedPathServiceCalls[index],
                "PathService dependency " .. tostring(index))
        end
        T.equal(#pathServiceCalls, #expectedPathServiceCalls,
            "PathService dependency count")

        local pathContextCalls = capture(
            ROOT
                .. "shared/PNC/Core/Pathing/PNC_PathService/"
                .. "PNC_PathService_Context.lua"
        )
        local expectedPathContextCalls = {
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_Config",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_WorldState",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_PositionRecovery",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_TraversalMemory",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_BodyOwnership",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_Goals",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_Animation",
        }
        for index = 1, #expectedPathContextCalls do
            T.equal(
                pathContextCalls[index],
                expectedPathContextCalls[index],
                "PathService Context dependency " .. tostring(index)
            )
        end
        T.equal(
            #pathContextCalls,
            #expectedPathContextCalls,
            "PathService Context dependency count"
        )

        local pathLaneCalls = capture(
            ROOT
                .. "shared/PNC/Core/Pathing/PNC_PathService/"
                .. "PNC_PathService_Lane.lua"
        )
        local expectedPathLaneCalls = {
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_TraversalStatus",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_StateDefaults",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_StateOwnership",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_State",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_NativeGoalBlock",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_GoalState",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_Intent",
        }
        for index = 1, #expectedPathLaneCalls do
            T.equal(
                pathLaneCalls[index],
                expectedPathLaneCalls[index],
                "PathService Lane dependency " .. tostring(index)
            )
        end
        T.equal(
            #pathLaneCalls,
            #expectedPathLaneCalls,
            "PathService Lane dependency count"
        )

        local traversalRuntimeCalls = capture(
            ROOT
                .. "shared/PNC/Core/Pathing/PNC_PathService/"
                .. "PNC_PathService_TraversalRuntime.lua"
        )
        local expectedTraversalRuntimeCalls = {
            "PNC/Core/Pathing/PNC_PathService/TraversalRuntime/PNC_PathService_TraversalRuntime_Signals",
            "PNC/Core/Pathing/PNC_PathService/TraversalRuntime/PNC_PathService_TraversalRuntime_Lifecycle",
            "PNC/Core/Pathing/PNC_PathService/TraversalRuntime/PNC_PathService_TraversalRuntime_Progress",
        }
        for index = 1, #expectedTraversalRuntimeCalls do
            T.equal(
                traversalRuntimeCalls[index],
                expectedTraversalRuntimeCalls[index],
                "TraversalRuntime dependency " .. tostring(index)
            )
        end
        T.equal(
            #traversalRuntimeCalls,
            #expectedTraversalRuntimeCalls,
            "TraversalRuntime dependency count"
        )

        local liveBodyControlCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_LiveBodyControl.lua"
        )
        local expectedLiveBodyControlCalls = {
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_NativeMovementLease",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_GroundedLease",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_GroundedCounter",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_DamageReaction",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_GroundedRecovery",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Presentation",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Audio",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Maintenance",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Safety",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Events",
        }
        for index = 1, #expectedLiveBodyControlCalls do
            T.equal(
                liveBodyControlCalls[index],
                expectedLiveBodyControlCalls[index],
                "LiveBodyControl dependency " .. tostring(index)
            )
        end
        T.equal(
            #liveBodyControlCalls,
            #expectedLiveBodyControlCalls,
            "LiveBodyControl dependency count"
        )

        local enginePlannerCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_EnginePathPlanner.lua"
        )
        local expectedEnginePlannerCalls = {
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Passage",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_FloorAssist",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Request",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Steering",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_PumpTraversal",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_PumpProgress",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Pump",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Frames",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/PNC_EnginePathPlanner_Lifecycle",
        }
        for index = 1, #expectedEnginePlannerCalls do
            T.equal(
                enginePlannerCalls[index],
                expectedEnginePlannerCalls[index],
                "EnginePathPlanner dependency " .. tostring(index)
            )
        end
        T.equal(
            #enginePlannerCalls,
            #expectedEnginePlannerCalls,
            "EnginePathPlanner dependency count"
        )

        local enginePlannerContextCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua"
        )
        local expectedEnginePlannerContextCalls = {
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_State",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_Passage",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_NativeState",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_AuthorityLease",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_RequestCleanup",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_RoutePolicy",
        }
        for index = 1, #expectedEnginePlannerContextCalls do
            T.equal(
                enginePlannerContextCalls[index],
                expectedEnginePlannerContextCalls[index],
                "EnginePathPlanner Context dependency " .. tostring(index)
            )
        end
        T.equal(
            #enginePlannerContextCalls,
            #expectedEnginePlannerContextCalls,
            "EnginePathPlanner Context dependency count"
        )

        local fakeLocomotionCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_FakeLocomotion.lua"
        )
        local expectedFakeLocomotionCalls = {
            "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Profiles",
            "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Steering",
            "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Body",
            "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Candidate",
            "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Step",
        }
        for index = 1, #expectedFakeLocomotionCalls do
            T.equal(
                fakeLocomotionCalls[index],
                expectedFakeLocomotionCalls[index],
                "FakeLocomotion dependency " .. tostring(index)
            )
        end
        T.equal(
            #fakeLocomotionCalls,
            #expectedFakeLocomotionCalls,
            "FakeLocomotion dependency count"
        )

        local traversalQueryCalls = capture(
            ROOT .. "shared/PNC/Core/Pathing/PNC_TraversalQuery.lua"
        )
        local expectedTraversalQueryCalls = {
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Squares",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Interior",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Objects",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Passages",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Planning",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_FenceSearch",
        }
        for index = 1, #expectedTraversalQueryCalls do
            T.equal(
                traversalQueryCalls[index],
                expectedTraversalQueryCalls[index],
                "TraversalQuery dependency " .. tostring(index)
            )
        end
        T.equal(
            #traversalQueryCalls,
            #expectedTraversalQueryCalls,
            "TraversalQuery dependency count"
        )

        local record = { id = "npc_boundary" }
        local body = { id = "body_boundary" }
        local ok, reason = PNC.PathService.Commands.Reset(
            record,
            body,
            "boundary_test"
        )
        T.equal(ok, true, "record-first reset result")
        T.equal(reason, "reset", "record-first reset reason")
        T.equal(resetRecord, record, "record-first reset record")
        T.equal(resetBody, body, "record-first reset body")
        T.equal(resetReason, "boundary_test", "record-first reset context")
        T.equal(PNC.PathService.Reset ~= nil, true,
            "legacy reset remains available")
        T.equal(PNC.PathService.Queries.IsTraversalActive, traversalQuery,
            "PathService traversal query compatibility")

        local combatResetRecord
        local combatResetBody
        local combatResetReason
        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            PathService = {
                Commands = {
                    Reset = function(targetRecord, targetBody, targetReason)
                        combatResetRecord = targetRecord
                        combatResetBody = targetBody
                        combatResetReason = targetReason
                    end,
                },
                Reset = function()
                    error("combat fallback bypassed the canonical reset command")
                end,
            },
        }
        T.load(
            ROOT
                .. "shared/PNC/Core/Combat/CombatTactics/"
                .. "PNC_CombatTactics_Movement.lua"
        )
        local combatRecord = { id = "npc_combat", presenceState = "abstract" }
        local combatBody = { id = "body_combat" }
        T.equal(PNC.CombatTactics.Internal.RequestHold(
            combatRecord,
            combatBody,
            "combat_hold"
        ), true, "combat reset boundary result")
        T.equal(combatResetRecord, combatRecord,
            "combat reset boundary record")
        T.equal(combatResetBody, combatBody,
            "combat reset boundary body")
        T.equal(combatResetReason, "combat_hold",
            "combat reset boundary reason")

        PNC = { Presence = {} }
        local presenceCalls = capture(
            ROOT .. "shared/PNC/Core/Presence/PNC_PresenceRuntime.lua"
        )
        T.equal(presenceCalls[1],
            "PNC/Core/Presence/PNC_PresenceAdmission",
            "Presence runtime admission dependency")
        T.equal(presenceCalls[2],
            "PNC/Core/Presence/PNC_MaterializationSafety",
            "Presence runtime safety dependency")
        T.equal(presenceCalls[3], "PNC/Core/Presence/PNC_Presence",
            "Presence runtime coordinator dependency")
        T.equal(#presenceCalls, 3, "Presence runtime dependency count")

        PNC = {}
        local sharedCalls = capture(
            ROOT .. "shared/PNC/Composition/PNC_SharedComposition.lua"
        )
        local presenceIndex = indexOf(
            sharedCalls,
            "PNC/Core/Presence/PNC_PresenceRuntime"
        )
        T.equal(sharedCalls[presenceIndex - 1],
            "PNC/Core/Production/PNC_WorkBehavior",
            "Presence runtime initialization predecessor")
        T.equal(sharedCalls[presenceIndex - 2],
            "PNC/Core/Scavenge/PNC_ScavengeAnimationScenes",
            "Scavenge animation scene dependency")
        T.equal(sharedCalls[presenceIndex - 3],
            "PNC/Core/Production/PNC_WorkAnimationScenes",
            "Production animation scene dependency")
        T.equal(sharedCalls[presenceIndex - 4],
            "PNC/Core/Production/PNC_WorkSequence",
            "Work sequence dependency precedes production scenes")
        T.equal(sharedCalls[presenceIndex - 5],
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior",
            "Production work follows facility job behavior")
        T.equal(sharedCalls[presenceIndex + 1],
            "PNC/Core/Scheduling/PNC_SimulationClock",
            "Presence runtime initialization successor")
    end)

    T.test("perception", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception.lua"
        )

        local providers = {
            "ThreatHistory", "Visibility", "ActorSearch", "ZombieSearch",
            "ImmediateEnemy", "ImmediateThreat", "ZombieRanking", "OwnerDefense",
            "Resolvers",
        }

        local publicFunctions = {
            "RememberAttacker", "ResolveRecentAttacker", "IsTargetThreatening",
            "SelectPreferredTarget", "CanSeeWorldObject", "FindNearestEnemyPlayer",
            "FindNearestEnemyNPC", "FindNearestEnemyZombie",
            "FindImmediateEnemyZombie", "FindImmediateZombieThreat",
            "FindBestEnemyZombie", "CountEnemyZombies", "FindZombieByID",
            "GetZombieCandidatesAt",
            "FindOwnerThreateningZombie", "ResolveCompanionTarget",
            "ResolveCompanionProtectionTarget", "ResolveHostileTarget",
            "ResolveRoamingTarget",
        }

        for i = 1, #providers do
            local provider = providers[i]
            T.truthy(source:find(
                'require "PNC/Core/Perception/PNC_Perception/' .. provider .. '"',
                1,
                true
            ), "entry point should load " .. provider)
        end

        PNC = {
            Core = {}, Const = {}, SpatialIndex = {}, Registry = {},
            Relationships = {}, Stealth = {},
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception.lua"
        )

        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.Perception[functionName]), "function",
                "entry point should preserve Perception." .. functionName)
        end

        T.truthy(type(PNC.Perception.Internal) == "table",
            "providers should share an internal contract")
    end)

    T.test("persistence", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Persistence/PNC_Persistence.lua"
        )
        local providers = {
            "PNC/Core/Health/PNC_HealthRepository",
            "PNC/Core/Identity/PNC_IdentityRepository",
            "PNC/Core/Relationships/PNC_RelationshipRepository",
            "PNC/Core/Skills/PNC_SkillsRepository",
            "PNC/Core/Commands/PNC_CompanionRecordRepository",
            "PNC/Core/Combat/PNC_CombatRecordRepository",
            "PNC/Core/Presence/PNC_BodyRepository",
            "PNC/Core/Travel/PNC_TravelRepository",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Runtime",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Repairs",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Serialize",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_DeserializeFinalization",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Deserialize",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_Collections",
        }

        local previous = 0
        for index = 1, #providers do
            local needle = "require \"" .. providers[index] .. "\""
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, providers[index] .. " load order")
            previous = position
        end
    end)

    T.test("player_character_lifecycle", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(ROOT .. "Player/PNC_PlayerCharacterLifecycle.lua")
        local providers = ROOT .. "Player/PlayerCharacterLifecycle/"
        local core = T.read(providers .. "PNC_PlayerCharacterLifecycle_Core.lua")
        local callbacks = T.read(
            providers .. "PNC_PlayerCharacterLifecycle_Callbacks.lua")
        local pump = T.read(providers .. "PNC_PlayerCharacterLifecycle_Pump.lua")
        local startup = T.read(
            providers .. "PNC_PlayerCharacterLifecycle_Startup.lua")

        T.contains(entry, "PNC.PlayerCharacterLifecycle.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.EnsureIdentityAndProfile",
            "identity binding stays behind the internal boundary")
        T.contains(callbacks, "function Lifecycle.OnPlayerDeath",
            "death callback remains available")
        T.contains(pump, "function Lifecycle.Pump",
            "periodic lifecycle validation remains available")
        T.contains(startup, "function Lifecycle.OnServerStarted",
            "server startup integration remains available")
        T.falsy(string.find(entry, "function Lifecycle.Pump", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("player_character_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Player/PNC_PlayerCharacterService.lua")
        local prefix = "PNC/Player/PlayerCharacterService/"
        local providers = {
            "PNC_PlayerCharacterService_Core",
            "PNC_PlayerCharacterService_MirrorsAndIndexes",
            "PNC_PlayerCharacterService_RecoveryBindings",
            "PNC_PlayerCharacterService_Persistence",
            "PNC_PlayerCharacterService_SocialProfiles",
            "PNC_PlayerCharacterService_StatusValidation",
            "PNC_PlayerCharacterService_IdentityCreation",
            "PNC_PlayerCharacterService_EnsureIdentity",
            "PNC_PlayerCharacterService_Resolution",
            "PNC_PlayerCharacterService_Lifecycle",
            "PNC_PlayerCharacterService_PlayerContext",
        }

        local previous = 0
        local publicFunctions = {}
        local contextFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+PlayerCharacters%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
            for name in providerSource:gmatch(
                "function%s+PNC%.PlayerContext%.([%w_]+)"
            ) do
                contextFunctions[name] = true
            end
        end

        PNC = {
            PlayerCharacterConstants = { UUID_PREFIX = "character" },
            PlayerCharacterTypes = {
                NewRegistry = function()
                    return {
                        byUUID = {}, byAccount = {}, byAccountKey = {},
                        revision = 0,
                    }
                end,
            },
            Core = { GenerateID = function() return "character:1" end },
        }
        T.load("ProjectHoomans", "server", "PNC/Player/PNC_PlayerCharacterService.lua")

        local publicCount, contextCount = 0, 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.PlayerCharacters[name]), "function",
                "entry point should preserve PlayerCharacters." .. name)
        end
        for name, _ in pairs(contextFunctions) do
            contextCount = contextCount + 1
            T.equal(type(PNC.PlayerContext[name]), "function",
                "entry point should preserve PlayerContext." .. name)
        end
        T.equal(publicCount, 21, "player-character function declaration count")
        T.equal(contextCount, 2, "player-context function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("player_identity_migration", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Composition/PNC_ServerComposition.lua")
        T.equal(string.find(source, "PNC/Player/PNC_PlayerIdentityMigration", 1, true),
            nil, "server composition does not load removed identity migration")
        T.equal(T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_PlayerCharacterConstants.lua"
        ):find("MIGRATION_BACKUP_MODDATA_KEY", 1, true), nil,
            "identity constants do not expose a migration backup key")
    end)

    T.test("player_knowledge_commands", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Knowledge/PNC_PlayerKnowledgeCommands.lua")
        local root = SERVER .. "Knowledge/PlayerKnowledgeCommands/"
        local core = T.read(root .. "PNC_PlayerKnowledgeCommands_Core.lua")
        local presentation = T.read(
            root .. "PNC_PlayerKnowledgeCommands_Presentation.lua"
        )
        local bootstrap = T.read(root .. "PNC_PlayerKnowledgeCommands_Bootstrap.lua")
        local disclosure = T.read(
            root .. "PNC_PlayerKnowledgeCommands_Disclosure.lua"
        )

        T.contains(entry, "PNC.PlayerKnowledgeCommands.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.SanitizeSnapshot",
            "snapshot sanitation stays behind the internal boundary")
        T.contains(presentation, "function Commands.HandlePresentation",
            "public presentation command remains available")
        T.contains(bootstrap, "function Commands.HandleBootstrap",
            "public bootstrap command remains available")
        T.contains(disclosure, "function Commands.HandleDisclosure",
            "public disclosure command remains available")
        T.falsy(string.find(entry, "function Commands.HandleDisclosure", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("player_needs_model", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Needs/PNC_PlayerNeedsModel.lua"
        )
        local prefix = "PNC/Core/Needs/PNC_PlayerNeedsModel/"
        local providers = {
            "PNC_PlayerNeedsModel_Constants",
            "PNC_PlayerNeedsModel_Generation",
            "PNC_PlayerNeedsModel_Traits",
            "PNC_PlayerNeedsModel_Rates",
        }
        local publicFunctions = {
            "NormalizeTraits", "GenerateTraits", "ResolveInitialTraits",
            "GetTraitDefinitions", "GetActiveTraitIDs", "GetTraitLabelKey",
            "GetTraits", "SetTraits", "EnsureTraits", "HasTrait",
            "AppetiteMultiplier", "GetRateModifiers", "GetInitialWeight",
            "ThirstMultiplier", "FatigueGainMultiplier",
            "SleepRecoveryMultiplier", "GetRates",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = { NeedsDefinitions = {
            NUTRITION = { defaultWeight = 80, calorieBurnPerHour = 100 },
            VANILLA_RATES_PER_HOUR = {
                hunger = 1, hungerSleeping = 1, hungerRunning = 1,
                hungerFighting = 1, thirst = 1, fatigue = 1,
            },
            INDIVIDUAL_RATE_SCALE = { hunger = 1, thirst = 1, fatigue = 1 },
        } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.equal(PNC.PlayerNeedsModel.GENERATION_VERSION, 1, "generation version")
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.PlayerNeedsModel[functionName]), "function",
                "entry point should preserve PlayerNeedsModel." .. functionName)
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("population_director", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server",
            "PNC/Director/Population/PNC_PopulationDirector.lua")
        local prefix = "PNC/Director/Population/PopulationDirector/"
        local providers = {
            "PNC_WorldPopulationEvents",
            "PNC_PopulationDirector_ReadinessGate",
            "PNC_PopulationDirector_Context",
            "PNC_PopulationDirector_Reconciliation",
            "PNC_PopulationDirector_QueueProcessing",
            "PNC_PopulationDirector_Bootstrap",
            "PNC_PopulationDirector_Initialization",
            "PNC_PopulationDirector_API",
            "PNC_PopulationDirector_Diagnostics",
            "PNC_PopulationDirector_Lifecycle",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Director%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { DirectorConfig = { Population = {} } }
        T.load("ProjectHoomans", "server",
            "PNC/Director/Population/PNC_PopulationDirector.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.PopulationDirector[name]), "function",
                "entry point should preserve PopulationDirector." .. name)
        end
        T.equal(publicCount, 11, "population-director function declaration count")
        T.equal(type(PNC.PopulationDirector.Metrics), "table",
            "entry point should preserve metrics state")
        T.equal(type(PNC.PopulationDirector.RateHistory), "table",
            "entry point should preserve rate history")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("population_sector_manager", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "server",
            "PNC/Director/Population/PNC_PopulationSectorManager.lua")
        local prefix =
            "PNC/Director/Population/PopulationSectorManager/"
        local providers = {
            "PNC_PopulationSectorManager_Core",
            "PNC_PopulationSectorManager_Registry",
            "PNC_PopulationSectorManager_Queries",
            "PNC_PopulationSectorManager_Players",
            "PNC_PopulationSectorManager_Repair",
            "PNC_PopulationSectorManager_Generation",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Sectors%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {
            DirectorConfig = { Population = {} },
            HoomansWorldView = {},
            Core = {},
        }
        T.load("ProjectHoomans", "server",
            "PNC/Director/Population/PNC_PopulationSectorManager.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.PopulationSectors[name]), "function",
                "entry point preserves PopulationSectors." .. name)
        end
        T.equal(publicCount, 30, "population-sector public function count")
        T.equal(type(PNC.PopulationSectors.Runtime), "table",
            "runtime sector index remains initialized")
        T.equal(type(PNC.PopulationSectors.Metrics), "table",
            "population-sector metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("presence", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence.lua"
        )
        local providers = {
            "PNC_Presence_Budget",
            "PNC_Presence_Position",
            "PNC_Presence_Decisions",
            "PNC_Presence_Materialize",
            "PNC_Presence_Abstract",
            "PNC_Presence_Reconcile",
        }
        local publicFunctions = {
            "BeginServerTick",
            "ShouldMaterialize",
            "ShouldAbstract",
            "Materialize",
            "Abstract",
            "Reconcile",
            "RefreshMaterializationCandidates",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Presence/PNC_Presence/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
            Registry = {},
            Health = {},
            Animation = {},
            Visuals = {},
            Equipment = {},
            PathService = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Presence[functionName]),
                "function",
                "entry point should preserve Presence." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Presence/PNC_Presence/" .. providers[i]
            ] = nil
        end
    end)

    T.test("provision_evaluator", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Provision/"
        local entry = T.read(ROOT .. "PNC_ProvisionEvaluator.lua")
        local core = T.read(
            ROOT .. "ProvisionEvaluator/PNC_ProvisionEvaluator_Core.lua"
        )
        local evaluation = T.read(
            ROOT .. "ProvisionEvaluator/PNC_ProvisionEvaluator_Evaluation.lua"
        )
        local storage = T.read(
            ROOT .. "ProvisionEvaluator/PNC_ProvisionEvaluator_Storage.lua"
        )
        local inspection = T.read(
            ROOT .. "ProvisionEvaluator/PNC_ProvisionEvaluator_Inspection.lua"
        )

        T.contains(entry, "PNC.ProvisionEvaluator.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.ProvisionRuntime",
            "runtime state stays behind the internal boundary")
        T.contains(evaluation, "function Evaluator.Evaluate",
            "public evaluation API remains available")
        T.contains(storage, "function Evaluator.MeasureStorage",
            "public storage measurement remains available")
        T.contains(inspection, "function Evaluator.Inspect",
            "public diagnostics API remains available")
        T.falsy(string.find(entry, "function Evaluator.Evaluate", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("provision_scheduler", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "Provision/"
        local entry = T.read(ROOT .. "PNC_ProvisionScheduler.lua")
        local providers = ROOT .. "ProvisionScheduler/"
        local queue = T.read(providers .. "PNC_ProvisionScheduler_Queue.lua")
        local audit = T.read(providers .. "PNC_ProvisionScheduler_Audit.lua")
        local processing = T.read(
            providers .. "PNC_ProvisionScheduler_Processing.lua"
        )
        local pump = T.read(providers .. "PNC_ProvisionScheduler_Pump.lua")

        T.contains(entry, "PNC.ProvisionScheduler.Internal",
            "entry owns the internal namespace")
        T.contains(queue, "function Scheduler.MarkDirty",
            "public queue mutation remains available")
        T.contains(audit, "function Scheduler.Audit",
            "public audit remains available")
        T.contains(processing, "function Scheduler.ReconcileRecord",
            "public forced reconciliation remains available")
        T.contains(pump, "function Scheduler.Pump",
            "public bounded pump remains available")
        T.falsy(string.find(entry, "function Scheduler.Pump", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("psychopatz_profiler", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Integrations/PNC_PsychopatzProfiler.lua"
        )
        local prefix = "PNC/Integrations/PNC_PsychopatzProfiler/"
        local providers = {
            "PNC_PsychopatzProfiler_Wrapping",
            "PNC_PsychopatzProfiler_Shared",
            "PNC_PsychopatzProfiler_Server",
            "PNC_PsychopatzProfiler_Config",
        }
        local ownedFunctions = {
            Wrapping = { "Integration.Restore" },
            Shared = { "Internal.InstallSharedPerformance" },
            Server = { "Integration.InstallServer", "Integration.WrapServerTick" },
            Config = { "Integration.ApplyCaptureConfig" },
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        for role, functions in pairs(ownedFunctions) do
            local providerSource = T.read(
                "ProjectHoomans",
                "shared",
                prefix .. "PNC_PsychopatzProfiler_" .. role .. ".lua"
            )
            for i = 1, #functions do
                T.contains(providerSource, "function " .. functions[i],
                    role .. " should own " .. functions[i])
            end
        end

        -- PZ also auto-executes nested files under media/lua. Providers must be
        -- harmless when that loader reaches them outside the aggregator's require
        -- window.
        for i = 1, #providers do
            local provider = providers[i]
            PNC = { ProfilerIntegration = {} }
            local loaded = T.load(
                "ProjectHoomans",
                "shared",
                prefix .. provider .. ".lua"
            )
            T.equal(loaded, PNC.ProfilerIntegration,
                provider .. " direct auto-load boundary")
        end
    end)

    T.test("pz_farming_adapter", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Farming/PNC_PZFarmingAdapter.lua")
        local prefix = "PNC/Farming/PZFarmingAdapter/"
        local providers = {
            "PNC_PZFarmingAdapter_Context",
            "PNC_PZFarmingAdapter_Inspection",
            "PNC_PZFarmingAdapter_PlotActions",
            "PNC_PZFarmingAdapter_Inventory",
            "PNC_PZFarmingAdapter_Cultivation",
            "PNC_PZFarmingAdapter_Research",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Adapter%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_PZFarmingAdapter.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.PZFarmingAdapter[name]), "function",
                "entry point preserves PZFarmingAdapter." .. name)
        end
        T.equal(publicCount, 16, "PZ-farming-adapter function declaration count")
        T.equal(type(PNC.PZFarmingAdapter.CanPlowSquare), "function",
            "entry point exposes PZFarmingAdapter.CanPlowSquare")
        T.equal(type(PNC.PZFarmingAdapter.Plow), "function",
            "entry point exposes PZFarmingAdapter.Plow")
        T.equal(type(PNC.PZFarmingAdapter.InspectZone), "function",
            "entry point exposes PZFarmingAdapter.InspectZone")
        T.equal(type(PNC.PZFarmingAdapter.IsWaterItem), "function",
            "entry point preserves PZFarmingAdapter.IsWaterItem")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("registry", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry.lua"
        )
        local providers = {
            "PNC_Registry_StorageCore",
            "PNC_Registry_StorageMaintenance",
            "PNC_Registry_LoadDirty",
            "PNC_Registry_Records",
            "PNC_Registry_LivePositions",
        }
        local publicFunctions = {
            "MarkDirty",
            "Load",
            "EnsureLoaded",
            "FlushDirty",
            "Save",
            "ForEach",
            "ForEachLive",
            "AddRecord",
            "RemoveRecord",
            "SetRuntimeView",
            "RemoveRuntimeView",
            "GetRuntimeView",
            "Get",
            "GetLiveZombie",
            "RegisterLiveZombie",
            "UnregisterLiveZombie",
            "FindRecordByZombie",
            "RefreshLivePositions",
            "RefreshLivePosition",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Registry/PNC_Registry/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        local added
        PNC = {
            Core = {},
            Const = {},
        }
        Events = {
            OnInitGlobalModData = {
                Add = function(callback) added = callback end,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Registry[functionName]),
                "function",
                "entry point should preserve Registry." .. functionName
            )
        end
        T.equal(type(added), "function", "global ModData hook")

        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Registry/PNC_Registry/" .. providers[i]
            ] = nil
        end
    end)

    T.test("relationship_debug", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Social/PNC_RelationshipDebug.lua")
        local prefix = "PNC/Social/RelationshipDebug/"
        local providers = {
            "PNC_RelationshipDebug_Context",
            "PNC_RelationshipDebug_SnapshotParts",
            "PNC_RelationshipDebug_SnapshotBuilder",
            "PNC_RelationshipDebug_Pacification",
            "PNC_RelationshipDebug_Requests",
            "PNC_RelationshipDebug_SocialEvents",
            "PNC_RelationshipDebug_Formatting",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Debug%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Social/PNC_RelationshipDebug.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.RelationshipDebug[name]), "function",
                "entry point should preserve RelationshipDebug." .. name)
        end
        T.equal(publicCount, 8, "relationship-debug function declaration count")
        T.equal(PNC.RelationshipDebug.SetConversationStanding,
            PNC.RelationshipDebug.SetDebugBaseline,
            "conversation-standing compatibility alias")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("relationship_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Social/PNC_RelationshipService.lua")
        local prefix = "PNC/Social/RelationshipService/"
        local providers = {
            "PNC_RelationshipService_Context",
            "PNC_RelationshipService_Commit",
            "PNC_RelationshipService_Queries",
            "PNC_RelationshipService_MemoryCommands",
            "PNC_RelationshipService_EventMutation",
            "PNC_RelationshipService_Maintenance",
            "PNC_RelationshipService_PersonalBoundary",
        }

        local nestedProviders = {
            "PNC_RelationshipService_EventMutation_Apply",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Relationships%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        local eventMutationSource = T.read(
            "ProjectHoomans",
            "server",
            "PNC/Social/RelationshipService/PNC_RelationshipService_EventMutation.lua"
        )
        T.falsy(
            string.find(
                eventMutationSource,
                'require "PNC/Conversation/Memory/PNC_ConversationMemory"',
                1,
                true
            ),
            "relationship mutation does not hard-load Conversation Memory"
        )
        local nestedPrevious = 0
        for i = 1, #nestedProviders do
            local provider = nestedProviders[i]
            local needle = 'require "PNC/Social/RelationshipService/' .. provider .. '"'
            local position = assert(eventMutationSource:find(needle, 1, true), needle)
            T.truthy(position > nestedPrevious, provider .. " nested load order")
            nestedPrevious = position
            local providerSource = T.read(
                "ProjectHoomans",
                "server",
                "PNC/Social/RelationshipService/" .. provider .. ".lua"
            )
            for name in providerSource:gmatch(
                "function%s+Relationships%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Social/PNC_RelationshipService.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.Relationships[name]), "function",
                "entry point should preserve Relationships." .. name)
        end
        T.equal(publicCount, 15, "relationship function declaration count")
        T.equal(PNC.Relationships.Personal.Queries.Get,
            PNC.Relationships.Get, "personal Get compatibility")
        T.equal(PNC.Relationships.Personal.Commands.AddMemory,
            PNC.Relationships.AddMemory, "personal AddMemory compatibility")
        T.equal(PNC.Relationships.Personal.Commands.ApplyEventMutation,
            PNC.Relationships.ApplyEventMutation,
            "personal ApplyEventMutation compatibility")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("research_service", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "server",
            "PNC/Production/PNC_ResearchService.lua")
        local prefix = "PNC/Production/ResearchService/"
        local providers = {
            "PNC_ResearchService_Context",
            "PNC_ResearchService_Knowledge",
            "PNC_ResearchService_Queueing",
            "PNC_ResearchService_Artifacts",
            "PNC_ResearchService_Lifecycle",
            "PNC_ResearchService_Snapshot",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            local scopes = { "Commands", "Queries" }
            local scopeIndex
            for scopeIndex = 1, #scopes do
                local scope = scopes[scopeIndex]
                for name in providerSource:gmatch(
                    "function%s+Service%." .. scope .. "%.([%w_]+)"
                ) do
                    publicFunctions[scope .. "." .. name] = true
                end
            end
        end

        PNC = { WorkService = {
            CancellationHandlers = {},
            RegisterPreparation = function() end,
            RegisterCompletion = function() end,
            RegisterTargetProvider = function() end,
            RegisterReconciler = function() end,
        } }
        package.preload["PNC/Production/PNC_WorkInputService"] = function()
            PNC.WorkInputService = {}
            return PNC.WorkInputService
        end
        T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_ResearchService.lua")

        local publicCount = 0
        for qualifiedName in pairs(publicFunctions) do
            publicCount = publicCount + 1
            local scope, name = qualifiedName:match("^([^.]+)%.(.+)$")
            T.equal(type(PNC.ResearchService[scope][name]), "function",
                "entry point preserves ResearchService." .. qualifiedName)
        end
        T.equal(publicCount, 11, "research-service function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PNC/Production/PNC_WorkInputService"] = nil
    end)

    T.test("server_debug_command_handler", function()
        -- uses shared kernel T
        local path = "PNC/Networking/Handlers/PNC_ServerDebugCommandHandler.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Networking/Handlers/ServerDebugCommandHandler/"
        local providers = {
            "PNC_ServerDebugCommandHandler_Core",
            "PNC_ServerDebugCommandHandler_Relationships",
            "PNC_ServerDebugCommandHandler_KnowledgeRecruitment",
            "PNC_ServerDebugCommandHandler_Diagnostics",
            "PNC_ServerDebugCommandHandler_ApiActions",
            "PNC_ServerDebugCommandHandler_BodyAudit",
            "PNC_ServerDebugCommandHandler_Routing",
        }
        local previous = 0
        local i
        for i = 1, #providers do
            local needle = 'require "' .. prefix .. providers[i] .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, providers[i] .. " load order")
            previous = position
            T.read("ProjectHoomans", "server", prefix .. providers[i] .. ".lua")
        end
        local registered
        PNC = {
            ServerCommandRouter = {
                Register = function(_, callback) registered = callback end,
            },
            Const = { CMD_DEBUG = "DebugCommand" },
        }
        local Handler = T.load("ProjectHoomans", "server", path)
        T.equal(type(Handler.ConfigureTeleport), "function",
            "ConfigureTeleport remains public")
        T.equal(type(registered), "function", "debug route remains registered")
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("server_inventory", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Server/PNC_ServerInventory.lua")
        T.falsy(source:find('require "PNC/00_PNC_Init"', 1, true),
            "server inventory must use composition-owned shared initialization")
        local prefix = "PNC/Server/ServerInventory/"
        local providers = {
            "PNC_ServerInventory_Context",
            "PNC_ServerInventory_NativeItems",
            "PNC_ServerInventory_CompactItems",
            "PNC_ServerInventory_PlayerToNPC",
            "PNC_ServerInventory_NPCToPlayer",
            "PNC_ServerInventory_GiftEffects",
            "PNC_ServerInventory_Transfer",
            "PNC_ServerInventory_Actions",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzItemTransfer"
        ] = function()
            return {}
        end
        T.load("ProjectHoomans", "server", "PNC/Server/PNC_ServerInventory.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.ServerInventory[name]), "function",
                "entry point should preserve ServerInventory." .. name)
        end
        T.equal(publicCount, 2, "server-inventory function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        package.preload["PNC/00_PNC_Init"] = nil
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzItemTransfer"
        ] = nil
    end)

    T.test("server", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Server/PNC_Server.lua")
        local records = T.read(
            SERVER .. "Server/Server/PNC_Server_RecordProcessing.lua"
        )
        local pumps = T.read(
            SERVER .. "Server/Server/PNC_Server_SubsystemPumps.lua"
        )
        local tick = T.read(SERVER .. "Server/Server/PNC_Server_Tick.lua")
        local lifecycle = T.read(
            SERVER .. "Server/Server/PNC_Server_Lifecycle.lua"
        )

        T.contains(entry, "PNC.Server.Internal",
            "entry owns the internal namespace")
        T.contains(entry, "PNC_Server_RecordProcessing",
            "entry loads record processing")
        T.contains(entry, "PNC_Server_SubsystemPumps",
            "entry loads subsystem pumps")
        T.contains(entry, "PNC_Server_Tick",
            "entry loads tick orchestration")
        T.contains(entry, "PNC_Server_Lifecycle",
            "entry loads lifecycle wiring")
        T.contains(records, "function H.ProcessRecord",
            "record processing stays behind the internal boundary")
        T.contains(pumps, "function H.PrepareTick",
            "frame preparation stays behind the internal boundary")
        T.contains(tick, "function Server.OnTick",
            "public tick API remains available")
        T.contains(lifecycle, "Events.OnTick.Add(serverTick)",
            "event registration remains in lifecycle wiring")
        T.falsy(string.find(entry, "function Server.OnTick", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("settlement_candidate_manager", function()
        -- uses shared kernel T
        local path = "PNC/Director/Population/PNC_SettlementCandidateManager.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/Population/SettlementCandidateManager/"
        local providers = {
            "PNC_SettlementCandidateManager_Core",
            "PNC_SettlementCandidateManager_Discovery",
            "PNC_SettlementCandidateManager_MetaDiscovery",
            "PNC_SettlementCandidateManager_Evaluation",
            "PNC_SettlementCandidateManager_Selection",
            "PNC_SettlementCandidateManager_Reservations",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Candidates%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = { DirectorConfig = { Population = {} } }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.SettlementCandidates[name]), "function",
                "entry point preserves SettlementCandidates." .. name)
        end
        T.equal(publicCount, 14, "settlement-candidate public function count")
        T.equal(type(PNC.SettlementCandidates.Pools), "table",
            "candidate pools remain initialized")
        T.equal(type(PNC.SettlementCandidates.Reservations), "table",
            "candidate reservations remain initialized")
        T.equal(type(PNC.SettlementCandidates.Metrics), "table",
            "candidate metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("settlement_generator", function()
        -- uses shared kernel T
        local path = "PNC/Director/Population/PNC_SettlementGenerator.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Director/Population/SettlementGenerator/"
        local providers = {
            "PNC_SettlementGenerator_Factions",
            "PNC_SettlementGenerator_Planning",
            "PNC_SettlementGenerator_Validation",
            "PNC_SettlementGenerator_Commit",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Generator%.([%w_]+)%s*%("
            ) do publicFunctions[name] = true end
        end

        PNC = {
            DirectorConfig = { Population = {} }, PopulationSectors = {},
            SettlementCandidates = {}, AbstractLocations = {},
            HoomansWorldView = {}, PopulationHoomansPolicy = {},
        }
        local Generator = T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(Generator[name]), "function",
                "entry point preserves SettlementGenerator." .. name)
        end
        T.equal(publicCount, 4, "settlement-generator public function count")
        T.equal(type(Generator.Metrics), "table", "generator metrics remain initialized")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("social_encounter_tracker", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Social/PNC_SocialEncounterTracker.lua")
        local prefix = "PNC/Social/SocialEncounterTracker/"
        local providers = {
            "PNC_SocialEncounterTracker_Context",
            "PNC_SocialEncounterTracker_Activity",
            "PNC_SocialEncounterTracker_Abandonment",
            "PNC_SocialEncounterTracker_Completion",
            "PNC_SocialEncounterTracker_Pump",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Tracker%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Social/PNC_SocialEncounterTracker.lua")

        local publicCount = 0
        for name, _ in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.SocialEncounterTracker[name]), "function",
                "entry point should preserve SocialEncounterTracker." .. name)
        end
        T.equal(publicCount, 13, "social-encounter function declaration count")
        T.equal(type(PNC.SocialEncounterTracker.Encounters), "table",
            "entry point should preserve encounter state")
        T.equal(PNC.SocialEncounterTracker.ABANDON_DISTANCE, 20,
            "entry point should preserve public tuning constants")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("social_event_hooks", function()
        -- uses shared kernel T
        local path = "PNC/Social/PNC_SocialEventHooks.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Social/SocialEventHooks/"
        local providers = {
            "PNC_SocialEventHooks_Core",
            "PNC_SocialEventHooks_RescueContributions",
            "PNC_SocialEventHooks_Treatment",
            "PNC_SocialEventHooks_Encounter",
            "PNC_SocialEventHooks_ThreatAttribution",
            "PNC_SocialEventHooks_CombatAdapter",
            "PNC_SocialEventHooks_DamageAdapter",
            "PNC_SocialEventHooks_DownedDistress",
            "PNC_SocialEventHooks_LeaderLoss",
            "PNC_SocialEventHooks_ClientKill",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Hooks%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        local weaponHandlers = {}
        local zombieHandlers = {}
        Events = {
            OnWeaponHitCharacter = {
                Add = function(handler)
                    weaponHandlers[#weaponHandlers + 1] = handler
                end,
            },
            OnZombieDead = {
                Add = function(handler)
                    zombieHandlers[#zombieHandlers + 1] = handler
                end,
            },
        }
        PNC = {
            EntityRef = {
                ForNPC = function(id)
                    return id and ("npc:" .. tostring(id)) or nil
                end,
            },
        }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.SocialEventHooks[name]), "function",
                "entry point preserves SocialEventHooks." .. name)
        end
        T.equal(publicCount, 15, "social-event-hooks public function count")
        T.equal(type(PNC.SocialEventHooks.RescueContributions), "table",
            "rescue contributions remain initialized")
        T.equal(type(PNC.SocialEventHooks.ThreatAttributions), "table",
            "threat attributions remain initialized")
        T.equal(type(PNC.SocialEventHooks.HandleClientZombieKill), "function",
            "client zombie-kill bridge remains available")
        T.equal(#weaponHandlers, 1, "weapon-hit engine hook registered once")
        T.equal(#zombieHandlers, 1, "zombie-dead engine hook registered once")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        Events = nil
    end)

    T.test("social_event_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Social/PNC_SocialEventService.lua")
        local prefix = "PNC/Social/SocialEventService/"
        local providers = {
            "PNC_SocialEventService_Context",
            "PNC_SocialEventService_Validation",
            "PNC_SocialEventService_Observers",
            "PNC_SocialEventService_Process",
            "PNC_SocialEventService_Process_Bridges",
            "PNC_SocialEventService_Process_Transaction",
            "PNC_SocialEventService_Emit",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+SocialEvents%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", "PNC/Social/PNC_SocialEventService.lua")

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.SocialEvents[name]), "function",
                "entry point preserves SocialEvents." .. name)
        end
        T.equal(publicCount, 4, "social-event-service function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("social_profile_service", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(ROOT .. "Social/PNC_SocialProfileService.lua")
        local providers = ROOT .. "Social/SocialProfileService/"
        local core = T.read(providers .. "PNC_SocialProfileService_Core.lua")
        local players = T.read(providers .. "PNC_SocialProfileService_Players.lua")
        local npcs = T.read(providers .. "PNC_SocialProfileService_NPCs.lua")
        local mathApi = T.read(providers .. "PNC_SocialProfileService_Math.lua")

        T.contains(entry, "PNC.SocialProfiles.Internal",
            "entry owns the internal namespace")
        T.contains(core, "function H.ExtractTraitSet",
            "trait extraction stays behind the internal boundary")
        T.contains(players, "function SocialProfiles.ResolvePlayerProfile",
            "player resolution remains available")
        T.contains(npcs, "function SocialProfiles.EnsureNPCProfile",
            "NPC normalization remains available")
        T.contains(mathApi, "function SocialProfiles.ModifySocialEvent",
            "social math facade remains available")
        T.falsy(string.find(entry, "function SocialProfiles.ResolvePlayerProfile",
            1, true), "entry contains wiring rather than implementation")
    end)

    T.test("starting_companion_service", function()
        -- uses shared kernel T
        local path = "PNC/Companions/PNC_StartingCompanionService.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Companions/StartingCompanionService/"
        local providers = {
            "PNC_StartingCompanionService_Core",
            "PNC_StartingCompanionService_Identity",
            "PNC_StartingCompanionService_Assignment",
            "PNC_StartingCompanionService_Grant",
            "PNC_StartingCompanionService_Ensure",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Starting%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        PNC = {}
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.StartingCompanions[name]), "function",
                "entry point preserves StartingCompanions." .. name)
        end
        T.equal(publicCount, 1, "starting-companion public function count")
        T.equal(type(PNC.StartingCompanions.NextRetryAt), "table",
            "starting-companion retry state remains initialized")
        T.equal(PNC.StartingCompanions.RETRY_DELAY_MS, 5000,
            "retry delay remains stable")
        T.equal(PNC.StartingCompanions.ENRICHMENT_VERSION, 5,
            "enrichment version remains stable")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("supply_inventory", function()
        -- uses shared kernel T
        local path = "PNC/Supply/PNC_SupplyInventory.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Supply/SupplyInventory/"
        local providers = {
            "PNC_SupplyInventory_CoreRecords",
            "PNC_SupplyInventory_NativeMatching",
            "PNC_SupplyInventory_Consumption",
            "PNC_SupplyInventory_Removal",
            "PNC_SupplyInventory_PersonalQueries",
        }

        local previous = 0
        local publicFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+SupplyInventory%.([%w_]+)"
            ) do
                publicFunctions[name] = true
            end
        end

        local dependencies = {
            "PsychopatzCore/Inventory/PsychopatzInventory",
            "PsychopatzCore/Inventory/PsychopatzItemRecord",
            "PNC/Core/Inventory/PNC_Inventory/Persistence/" ..
                "PNC_Inventory_CoreStateCodec",
            "PsychopatzCore/Inventory/PsychopatzInventoryConstants",
            "PsychopatzCore/Inventory/PsychopatzInventoryUtil",
            "PsychopatzCore/Events/PC_EventBus",
            "PNC/Core/Events/PNC_EventDefinitions",
        }
        for i = 1, #dependencies do
            package.preload[dependencies[i]] = function() return {} end
        end
        PNC = { Inventory = { Commands = {} } }
        T.load("ProjectHoomans", "server", path)

        local publicCount = 0
        for name in pairs(publicFunctions) do
            publicCount = publicCount + 1
            T.equal(type(PNC.SupplyInventory[name]), "function",
                "entry point preserves SupplyInventory." .. name)
        end
        T.equal(publicCount, 6, "supply-inventory public function count")
        T.equal(type(PNC.SupplyInventory.Commands), "table",
            "supply command facade remains initialized")
        T.equal(type(PNC.SupplyInventory.Queries), "table",
            "supply query facade remains initialized")
        T.equal(PNC.SupplyInventory.Commands.Consume,
            PNC.SupplyInventory.Consume, "consume command remains wired")
        T.equal(PNC.SupplyInventory.Queries.FindPersonal,
            PNC.SupplyInventory.QueryPersonal, "personal query remains wired")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
        for i = 1, #dependencies do
            package.loaded[dependencies[i]] = nil
            package.preload[dependencies[i]] = nil
        end
    end)

    T.test("tasking", function()
        -- uses shared kernel T
        local path = "PNC/Tasking/PNC_Tasking.lua"
        local source = T.read("ProjectHoomans", "server", path)
        local prefix = "PNC/Tasking/Tasking/"
        local providers = {
            "PNC_Tasking_Core",
            "PNC_Tasking_Evaluation",
            "PNC_Tasking_Lifecycle",
            "PNC_Tasking_Pump",
            "PNC_Tasking_Queries",
        }

        local previous = 0
        local commandFunctions = {}
        local queryFunctions = {}
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Tasking%.Commands%.([%w_]+)"
            ) do commandFunctions[name] = true end
            for name in providerSource:gmatch(
                "function%s+Tasking%.Queries%.([%w_]+)"
            ) do queryFunctions[name] = true end
        end

        package.preload["PNC/Tasking/PNC_TaskPriority"] = function()
            PNC.TaskPriority = {}; return PNC.TaskPriority
        end
        package.preload["PNC/Tasking/PNC_TaskIntent"] = function()
            PNC.TaskIntent = {}; return PNC.TaskIntent
        end
        package.preload["PNC/Tasking/PNC_TaskLeaseService"] = function()
            PNC.TaskLeaseService = { Active = {} }; return PNC.TaskLeaseService
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] =
            function() return {} end
        PNC = { Core = {} }
        local Tasking = T.load("ProjectHoomans", "server", path)
        T.equal(Tasking.Commands.ApplyMovementRecovery, Tasking.Internal.ApplyMovementRecovery,
            "public recovery command must retain the owner function")
        T.equal(Tasking.Commands.MarkChoreographyResumed, Tasking.Internal.MarkChoreographyResumed,
            "optional resume hook availability must stay unchanged")

        local commandCount = 0
        for name in pairs(commandFunctions) do
            commandCount = commandCount + 1
            T.equal(type(Tasking.Commands[name]), "function",
                "entry point preserves Tasking.Commands." .. name)
        end
        T.equal(commandCount, 10, "tasking command function count")
        local queryCount = 0
        for name in pairs(queryFunctions) do
            queryCount = queryCount + 1
            T.equal(type(Tasking.Queries[name]), "function",
                "entry point preserves Tasking.Queries." .. name)
        end
        T.equal(queryCount, 3, "tasking query function count")

        local accepted, reason = Tasking.Commands.RegisterProvider("farming", {
            GetCandidates = function() return {} end,
            Validate = function() return true end,
            Assign = function() return {} end,
        })
        T.falsy(accepted, "watchdog provider without recovery must be rejected")
        T.equal(reason, "TASK_PROVIDER_RECOVERY_UNSUPPORTED",
            "watchdog provider rejection reason")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("travel_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Travel/PNC_Travel_Service.lua"
        )
        local providers = {
            "PNC_Travel_Service_Core",
            "PNC_Travel_Service_Control",
            "PNC_Travel_Service_Progression",
            "PNC_Travel_Service_Live",
            "PNC_Travel_Service_Projection",
        }
        local publicFunctions = {
            "WorldHour",
            "RegisterListener",
            "UnregisterListener",
            "Emit",
            "EnsureArrivalHandled",
            "Get",
            "Start",
            "SetState",
            "Pause",
            "Resume",
            "Cancel",
            "Retarget",
            "Advance",
            "SyncLivePosition",
            "ReachCurrentWaypoint",
            "TickLive",
            "GetCurrentTarget",
            "OnMaterialized",
            "OnAbstracted",
            "RefreshAbstractPositions",
            "GetProgress",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Travel/PNC_Travel_Service/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
            Travel = {},
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Travel/PNC_Travel_Service.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.Travel.Service[functionName]),
                "function",
                "entry point should preserve Travel.Service." .. functionName
            )
        end
    end)

    T.test("types", function()
        -- uses shared kernel T
        local source = T.read("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Types.lua")
        local prefix = "PNC/Core/Base/PNC_Types/"
        local providers = {
            "PNC_Types_Normalization",
            "PNC_Types_TacticalClasses",
            "PNC_Types_Definition",
            "PNC_Types_Record",
        }
        local publicFunctions = {
            "NormalizeAttackType", "NormalizeTacticalClass",
            "ResolveTacticalClass", "IsColonist",
            "DefaultHostility", "NormalizeHostility", "NormalizeDefinition",
            "NewRecord",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = { DeepCopy = function(value) return value end,
                Now = function() return 0 end, GenerateID = function() return "npc:1" end },
            Const = { DEFAULT_HP_MAX = 100, PRESENCE_ABSTRACT = "abstract" },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Types.lua")
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(type(PNC.Types[functionName]), "function",
                "entry point should preserve Types." .. functionName)
        end
        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("work_service", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local prefix = "PNC/Production/WorkService/"
        local coreSource = T.read(
            "ProjectHoomans", "server", prefix .. "PNC_WorkService_Core.lua")
        T.falsy(coreSource:find(
            'require "PNC/Core/Needs/PNC_WorkFatigueGate"', 1, true),
            "WorkService core must use the composition-owned fatigue gate")
        T.falsy(coreSource:find(
            'require "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy"', 1, true),
            "WorkService core must use the composition-owned work policy")
        local providers = {
            "PNC_WorkService_WorkLocation",
            "PNC_WorkService_Core",
            "PNC_WorkService_OperationRegistry",
            "PNC_WorkService_QueueAndClaims",
            "PNC_WorkService_WorkerReconciliation",
            "PNC_WorkService_WorkerReconciliation_Claims",
            "PNC_WorkService_WorkerReconciliation_State",
            "PNC_WorkService_Targets",
            "PNC_WorkService_Targets_Providers",
            "PNC_WorkService_Targets_Claim",
            "PNC_WorkService_Progress",
            "PNC_WorkService_Commands",
            "PNC_WorkService_Queries",
            "PNC_WorkService_Snapshots",
            "PNC_WorkService_Scheduler",
        }

        local previous = 0
        local public = { service = {}, commands = {}, queries = {} }
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle = 'require "' .. prefix .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
            local providerSource = T.read(
                "ProjectHoomans", "server", prefix .. provider .. ".lua")
            for name in providerSource:gmatch(
                "function%s+Service%.Commands%.([%w_]+)"
            ) do
                public.commands[name] = true
            end
            for name in providerSource:gmatch(
                "function%s+Service%.Queries%.([%w_]+)"
            ) do
                public.queries[name] = true
            end
            for name in providerSource:gmatch(
                "function%s+Service%.([%w_]+)"
            ) do
                if name ~= "Commands" and name ~= "Queries" then
                    public.service[name] = true
                end
            end
        end

        PNC = {
            WorkRepository = {},
            WorkDefinitions = {
                STATUS = {},
                BALANCE = {},
                CAPABILITY_BY_OPERATION = {},
                JOB_BY_OPERATION = {},
            },
            EventTypes = {},
        }
        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        T.equal(PNC.WorkService.Commands.ReleaseClaim, PNC.WorkService.Internal.releaseClaim,
            "public work ReleaseClaim must retain the exact owner function")
        T.equal(PNC.WorkService.Commands.MarkAssignmentDirty, PNC.WorkService.Internal.markAssignmentDirty,
            "public work MarkAssignmentDirty must retain the exact owner function")
        T.equal(PNC.WorkService.Commands.SetLiveOrder, PNC.WorkService.Internal.setLiveOrder,
            "public work SetLiveOrder must retain the exact owner function")


        local serviceCount, commandCount, queryCount = 0, 0, 0
        for name, _ in pairs(public.service) do
            serviceCount = serviceCount + 1
            T.equal(type(PNC.WorkService[name]), "function",
                "entry point should preserve WorkService." .. name)
        end
        for name, _ in pairs(public.commands) do
            commandCount = commandCount + 1
            T.equal(type(PNC.WorkService.Commands[name]), "function",
                "entry point should preserve Commands." .. name)
        end
        for name, _ in pairs(public.queries) do
            queryCount = queryCount + 1
            T.equal(type(PNC.WorkService.Queries[name]), "function",
                "entry point should preserve Queries." .. name)
        end
        T.equal(type(PNC.WorkService.RegisterOperation), "function",
            "WorkService preserves RegisterOperation")
        T.equal(serviceCount, 12, "service function declaration count")
        T.equal(commandCount, 18, "command function declaration count")
        T.equal(queryCount, 7, "query function declaration count")

        for i = 1, #providers do
            package.loaded[prefix .. providers[i]] = nil
        end
    end)

    T.test("world_discovery_entities", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")
            .. "WorldDiscovery/"
        local entry = T.read(ROOT .. "PNC_WorldDiscovery_Entities.lua")
        local providers = ROOT .. "WorldDiscovery_Entities/"
        local registry = T.read(
            providers .. "PNC_WorldDiscovery_Entities_Registry.lua")
        local phases = T.read(
            providers .. "PNC_WorldDiscovery_Entities_Phases.lua")
        local snapshots = T.read(
            providers .. "PNC_WorldDiscovery_Entities_Snapshots.lua")

        T.contains(entry, "Discovery.WorldEntityCache",
            "entry owns entity cache initialization")
        T.contains(registry, "function Discovery.ListWorldEntities",
            "world entity projection remains available")
        T.contains(phases, "function Discovery.SetResolvedPhase",
            "discovery phase mutation remains available")
        T.contains(snapshots, "function Discovery.BuildSnapshot",
            "client projection remains available")
        T.falsy(string.find(entry, "function Discovery.BuildSnapshot", 1, true),
            "entry contains wiring rather than implementation")
    end)

    T.test("zombie_aggro_bite", function()
        -- uses shared kernel T
        local source = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_Bite.lua"
        )
        local providers = {
            "PNC_ZombieAggro_Bite_Lane",
            "PNC_ZombieAggro_Bite_Diagnostics",
            "PNC_ZombieAggro_Bite_Release",
            "PNC_ZombieAggro_Bite_Start",
            "PNC_ZombieAggro_Bite_Damage",
            "PNC_ZombieAggro_Bite_Update",
        }
        local publicFunctions = {
            "HasBiteLane",
            "ClearBiteEntryForZombie",
            "ClearBiteEntriesForNPCBody",
            "TryStartBite",
            "UpdateBiteState",
            "PumpBiteRecovery",
        }

        local previous = 0
        local i
        for i = 1, #providers do
            local provider = providers[i]
            local needle =
                'require "PNC/Core/Zombies/PNC_ZombieAggro_Bite/'
                    .. provider .. '"'
            local position = assert(source:find(needle, 1, true), needle)
            T.truthy(position > previous, provider .. " load order")
            previous = position
        end

        PNC = {
            Core = {},
            Const = {},
            Registry = {},
            Sandbox = {},
            Health = {},
            ZombieAggro = {
                State = { bites = {} },
                Internal = {},
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_Bite.lua"
        )
        for i = 1, #publicFunctions do
            local functionName = publicFunctions[i]
            T.equal(
                type(PNC.ZombieAggro[functionName]),
                "function",
                "entry point should preserve ZombieAggro." .. functionName
            )
        end
        for i = 1, #providers do
            package.loaded[
                "PNC/Core/Zombies/PNC_ZombieAggro_Bite/" .. providers[i]
            ] = nil
        end
    end)

    T.test("zombie_kill_audit", function()
        -- uses shared kernel T
        local composition = T.read("ProjectHoomans", "client",
            "PNC/Composition/PNC_ClientComposition.lua")
        local serverHooks = T.read("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter.lua")
        local killBridge = T.read("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_KillBridge.lua")
        local reactionService = T.read("ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticCombatReactionService.lua")
        local clientKill = T.read("ProjectHoomans", "server",
            "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_ClientKill.lua")
        local socialTransport = T.read("ProjectHoomans", "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social.lua")

        T.falsy(string.find(composition, "PNC_ClientZombieKillAudit", 1, true),
            "retired Hoomans client kill audit is absent from composition")
        T.contains(serverHooks, "PNC_SocialEventHooks_CombatAdapter_KillBridge",
            "server combat adapter loads the lightweight kill bridge")
        T.falsy(string.find(serverHooks, "CombatAdapter_Witnesses", 1, true),
            "legacy witness-event adapter is retired")
        T.contains(killBridge, "SemanticCombatReactionService",
            "kill bridge delegates routine speech to semantic reaction service")
        T.falsy(string.find(killBridge, "SocialEvents.Emit", 1, true),
            "routine kill bridge cannot mutate SocialEvents")
        T.contains(reactionService, "MAX_PLAYER_KILL_SPEAKERS = 2",
            "routine kill fanout is explicitly bounded")
        T.contains(reactionService, "PLAYER_REACTION_COOLDOWN_MS = 5000",
            "routine player-kill reactions are globally coalesced")
        T.contains(reactionService, "memoryEligible = false",
            "routine kill presentation is not memory eligible")
        T.contains(clientKill, "Detector.RegisterConsumer",
            "server still consumes PsychopatzCore kill authority")
        T.contains(clientKill, "onServerKill = H.OnZombieDead",
            "server kill bridge remains the authoritative detector consumer")
        T.contains(socialTransport, "transient = context.transientInteraction == true",
            "semantic speech transport forwards live-only lifecycle intent")
        T.contains(socialTransport, "meaningful = context.meaningful ~= false",
            "semantic speech transport no longer hardcodes persistence")
    end)
end)

return T.finish("hoomans.api_boundaries")
