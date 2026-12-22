-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_bravo", function()
    T.test("colonist_selector_roster", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            NeedsDefinitions = {
                GetLevel = function(_, value)
                    value = tonumber(value) or 0
                    if value >= 0.84 then return "CRITICAL" end
                    if value >= 0.45 then return "MODERATE" end
                    if value >= 0.15 then return "MINOR" end
                    return "NORMAL"
                end,
            },
        }

        package.preload["PNC/UI/Shared/PNC_ColonyUIComponents"] = function()
            return {}
        end

        local Selector = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistSelector.lua")

        local rows = Selector.BuildRows({ people = {
            {
                id = "healthy", name = "Healthy", role = "resident",
                needs = { hunger = 0, thirst = 0, fatigue = 0 },
                medicalStatus = {
                    bleeding = false, openWoundCount = 0, bandagedWoundCount = 0,
                },
                actionInformation = { kind = "at_home" },
            },
            {
                id = "bandaged", name = "Bandaged", role = "resident",
                needs = { hunger = 0.20, thirst = 0.95, fatigue = 0.75 },
                medicalStatus = {
                    bleeding = false, openWoundCount = 0, bandagedWoundCount = 1,
                },
                actionInformation = { kind = "activity", activityId = "job:GuardAnchor",
                    fallback = "Guard Anchor" },
            },
            {
                id = "bleeding", name = "Bleeding", role = "resident",
                needs = { hunger = 0, thirst = 0, fatigue = 0 },
                medicalStatus = {
                    bleeding = true, openWoundCount = 1, bandagedWoundCount = 0,
                },
                activity = "working",
            },
        } })

        T.equal(#rows, 3, "roster row count")
        T.equal(rows[1].detail, "Idle", "healthy row keeps activity only")
        T.equal(#rows[1].indicators, 0, "healthy row has no problem icons")
        T.falsy(rows[1].detail:find("resident", 1, true),
            "roster does not repeat the role")

        T.equal(rows[2].detail, "Idle (Guard Anchor)",
            "roster retains canonical activity text")
        T.equal(rows[2].indicators[1].id, "hunger",
            "roster shows hunger icon")
        T.equal(rows[2].indicators[2].id, "thirst",
            "roster shows thirst icon")
        T.equal(rows[2].indicators[3].id, "fatigue",
            "roster shows exhausted icon")
        T.equal(rows[2].indicators[4].id, "pained",
            "bandaged wound uses pained icon")
        T.equal(rows[2].indicators[5].id, "critical",
            "critical need uses angry icon")
        T.equal(rows[2].indicators[4].texturePath,
            "media/ui/Moodles/32/Mood_Pained.png",
            "bandaged wound uses the vanilla pained texture")
        T.equal(rows[2].indicators[4].tooltip,
            "This colonist has a bandaged wound and is still recovering.",
            "bandaged wound exposes an explanatory tooltip")
        T.equal(rows[2].indicators[1].tooltip,
            "This colonist is hungry and needs food.",
            "hunger exposes an explanatory tooltip")
        T.equal(rows[2].indicators[2].tooltip,
            "This colonist is thirsty and needs water.",
            "thirst exposes an explanatory tooltip")
        T.equal(rows[2].indicators[3].tooltip,
            "This colonist is tired and needs rest.",
            "fatigue exposes an explanatory tooltip")
        T.equal(rows[2].indicators[5].tooltip,
            "This colonist has a critical need that requires immediate attention.",
            "critical need exposes an explanatory tooltip")

        T.equal(#rows[3].indicators, 1,
            "bleeding row has one medical icon when needs are normal")
        T.equal(rows[3].indicators[1].id, "bleeding",
            "open wound uses bleeding icon")
        T.equal(rows[3].indicators[1].tooltip,
            "This colonist has an untreated wound and is bleeding.",
            "bleeding exposes an explanatory tooltip")
    end)

    T.test("commercial_mobility", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local at = 48
        local registry = {}
        local locations = {}
        local traversalStarts = 0
        local scorerCalls = 0

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return at end }
        end

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Director/PNC_DirectorConfig.lua")

        local function copy(value)
            return PNC.Core.DeepCopy(value)
        end

        local function addLocation(id, site)
            local location = {
                id = id,
                type = "SETTLEMENT",
                x = site.home.x,
                y = site.home.y,
                z = site.home.z,
                tags = site.tags,
                sourceSite = site,
            }
            locations[id] = location
            return location
        end

        PNC.Communities = {
            ListSites = function()
                return {
                    {
                        id = "site_ai",
                        home = { x = 400, y = 400, z = 0, radius = 12 },
                        occupantCommunityID = "community_ai",
                    },
                    {
                        id = "site_player",
                        home = { x = 220, y = 220, z = 0, radius = 12 },
                        occupantCommunityID = "community_player",
                    },
                    {
                        id = "site_hostile",
                        home = { x = 120, y = 120, z = 0, radius = 12 },
                        occupantCommunityID = "community_hostile",
                    },
                }
            end,
            Get = function(id)
                if id == "community_ai" then
                    return { id = id, factionID = "faction_ai", status = "active" }
                end
                if id == "community_player" then
                    return { id = id, factionID = "faction_player", status = "active" }
                end
                if id == "community_hostile" then
                    return { id = id, factionID = "faction_hostile", status = "active" }
                end
                return nil
            end,
        }

        PNC.AbstractLocations = {
            RegisterSite = function(site)
                return addLocation("aloc_" .. site.id, site), "registered"
            end,
            Get = function(id) return locations[id] end,
        }
        PNC.SettlementRepository = { State = { bases = {} } }
        PNC.BaseService = { BuildSnapshot = function(base)
            return { geometry = base.geometry }
        end }

        PNC.AbstractGroups = {
            FindByFactionID = function(id)
                return {
                    id = "group_" .. id,
                    location = { id = "aloc_origin", x = 100, y = 100, z = 0 },
                    state = "ARRIVED",
                    memberIds = {},
                }
            end,
            HasLiveMembers = function() return false end,
            SetState = function(group, state) group.state = state end,
        }
        PNC.AbstractGroupManagerInternal = { Touch = function() end }
        PNC.AbstractTraversal = {
            Begin = function()
                traversalStarts = traversalStarts + 1
                return true, "travel_started"
            end,
        }

        local function updateMobile(id, patch)
            local faction = registry[id]
            for key, value in pairs(patch or {}) do
                faction.mobile[key] = copy(value)
            end
            return true, "updated", copy(faction.mobile)
        end

        PNC.Factions = {
            Registry = { byID = registry },
            Get = function(id) return registry[id] end,
            IsMobileGroup = function(faction)
                return faction and faction.mobile and faction.mobile.active == true
            end,
            UpdateMobileGroup = updateMobile,
        }

        PNC.MobileSettlementVisitService = {
            IsSettlementVisitEligible = function(faction, target)
                if target.communityID == "community_hostile" then
                    return false, "hostile_settlement_relationship"
                end
                return true, "eligible"
            end,
        }

        registry.faction_caravan = {
            id = "faction_caravan",
            status = "active",
            archetypeID = "trader",
            playerMemberKeys = {},
            mobile = {
                active = true,
                pathMode = PNC.FactionConstants.MOBILE_PATH_RANDOM,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_STRATEGIC,
                mobilityIntent = PNC.FactionConstants.MOBILE_MOBILITY_INTENT_COMMERCIAL,
                activity = PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
                site = { id = "site_origin", home = { x = 100, y = 100, z = 0 } },
                settlementHistory = {},
            },
        }
        registry.faction_ai = { id = "faction_ai", status = "active" }
        registry.faction_player = {
            id = "faction_player",
            status = "active",
            playerMemberKeys = { player_one = true },
        }
        registry.faction_hostile = { id = "faction_hostile", status = "active" }

        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Core.lua")
        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_DepartureTargets.lua")
        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Departures.lua")
        T.load(SERVER .. "Director/PNC_CommercialMobilityService.lua")

        local Service = PNC.CommercialMobilityService
        local Constants = PNC.FactionConstants

        T.truthy(Service.RegisterOpportunityScorer("test_opportunity", function(
            faction, target
        )
            scorerCalls = scorerCalls + 1
            return target.communityID == "community_player" and 20 or 0
        end), "bounded scorer registration succeeds")

        local targets = PNC.MobileGroupDirectorInternal.ResolveSettlementDepartureTargets(
            registry.faction_caravan,
            { commercial = true }
        )
        local sawPlayer = false
        for _, target in ipairs(targets) do
            if target.communityID == "community_player" then sawPlayer = true end
        end
        T.truthy(sawPlayer,
            "commercial candidates include an unbased player settlement")

        local selected, selectedReason, candidates = Service.SelectDestination(
            registry.faction_caravan,
            at
        )
        T.truthy(selected, selectedReason)
        T.equal(selected.communityID, "community_player",
            "Hoomans final choice includes bounded economic opportunity")
        T.truthy(#candidates <= Constants.COMMERCIAL_DESTINATION_CANDIDATE_LIMIT,
            "commercial candidate list is bounded")
        T.truthy(scorerCalls > 0, "external scorer receives bounded candidates")

        local started, startReason = Service.StartCommercialTravel(
            registry.faction_caravan,
            selected,
            at
        )
        T.truthy(started, startReason)
        T.equal(registry.faction_caravan.mobile.travel.purpose,
            Constants.MOBILE_TRAVEL_PURPOSE_SETTLEMENT_VISIT,
            "commercial mobility uses the generic temporary-visit purpose")
        T.equal(registry.faction_caravan.mobile.travel.intent,
            Constants.MOBILE_SETTLEMENT_VISIT_INTENT_COMMERCIAL,
            "commercial mobility persists an extensible visit intent")
        T.equal(traversalStarts, 1,
            "commercial mobility reuses abstract Hoomans traversal")

        local posStarted, posReason = Service.StartPositionTravel(
            registry.faction_caravan,
            { x = 10420, y = 9810, z = 0 },
            at + 0.25,
            { kind = "RENDEZVOUS", journeyID = "rendezvous:test:1" }
        )
        T.truthy(posStarted, posReason)
        T.equal(traversalStarts, 2,
            "StartPositionTravel reuses abstract Hoomans traversal")
        T.equal(registry.faction_caravan.mobile.destinationKind, "RENDEZVOUS",
            "StartPositionTravel persists rendezvous destinationKind")
        T.equal(registry.faction_caravan.mobile.destination.x, 10420,
            "StartPositionTravel persists rendezvous X")
        T.equal(registry.faction_caravan.mobile.destination.y, 9810,
            "StartPositionTravel persists rendezvous Y")

        registry.faction_caravan.mobile.travel = nil
        registry.faction_caravan.mobile.activity =
            Constants.MOBILE_ACTIVITY_STREET_ROAMING
        registry.faction_caravan.mobile.settlementHistory = {
            {
                communityID = "community_player",
                locationID = "aloc_site_player",
                visitedAt = at,
                cooldownUntil = at + 24,
            },
        }
        local afterCooldown = Service.SelectDestination(
            registry.faction_caravan,
            at + 1
        )
        T.truthy(afterCooldown, "cooldown leaves another safe destination")
        T.falsy(afterCooldown.communityID == "community_player",
            "recent settlement cooldown prevents immediate ping-pong")

        registry.faction_caravan.mobile.settlementHistory = {}
        registry.faction_caravan.mobile.travel = nil
        registry.faction_caravan.mobile.activity =
            Constants.MOBILE_ACTIVITY_STREET_ROAMING
        T.equal(Service.Pump(at + 2, 1), 1,
            "production pump respects its movement budget")
    end)

    T.test("composition_bootstrap", function()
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

        local function capture(path, setup)
            local calls = {}
            local originalRequire = require
            require = function(name)
                local segment = SHARED_SEGMENTS[name]
                if not segment then
                    -- Expand only policy-free domain registrations. Keep existing
                    -- assertions about real providers and executable hooks unchanged.
                    local layer = path:match('/(client)/') or path:match('/(server)/') or 'shared'
                    segment = registrationPath(ROOT, layer, name)
                end
                if segment then
                    T.load(ROOT .. segment)
                else
                    calls[#calls + 1] = name
                end
                return true
            end
            if setup then setup(calls) end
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

        local anchorCases = {
            {
                path = ROOT .. "shared/PNC/00_PNC_Init.lua",
                composition = "PNC/Composition/PNC_SharedComposition",
                compositionIndex = 2,
                expectedCalls = 2,
            },
            {
                path = ROOT .. "server/PNC/00_PNC_Server_Init.lua",
                composition = "PNC/Composition/PNC_ServerComposition",
            },
            {
                path = ROOT .. "client/PNC/00_PNC_Client_Init.lua",
                composition = "PNC/Composition/PNC_ClientComposition",
            },
            {
                path = ROOT .. "shared/PNC/00_PNC_Conversation_Init.lua",
                composition =
                    "PNC/Conversation/Composition/PNC_ConversationSharedComposition",
            },
            {
                path = ROOT .. "client/PNC/00_PNC_Conversation_Init.lua",
                composition = "PNC/Composition/PNC_ConversationRuntimeComposition",
            },
        }

        for _, case in ipairs(anchorCases) do
            local calls = capture(case.path)
            T.equal(#calls, case.expectedCalls or 1,
                case.path .. " must remain thin")
            T.equal(calls[case.compositionIndex or 1], case.composition,
                case.path .. " composition delegation")
        end

        PNC = {}
        local sharedCalls = capture(
            ROOT .. "shared/PNC/Composition/PNC_SharedComposition.lua"
        )
        T.equal(sharedCalls[1], "PNC/Core/Base/PNC_Core",
            "shared composition first dependency")
        T.equal(sharedCalls[#sharedCalls], "PNC/ConvoEngine/PNC_CoreSemanticPack",
            "shared composition final dependency")
        local travelIndex = indexOf(sharedCalls, "PNC/Core/Travel/PNC_Travel")
        T.equal(sharedCalls[travelIndex - 1], "PNC/Core/Pathing/PNC_PathService",
            "shared Travel initialization predecessor")
        T.equal(sharedCalls[travelIndex + 1],
            "PNC/Core/MapCommands/PNC_MapCommandService",
            "shared Travel initialization successor")
        local sharedWorkDefinitionsIndex = indexOf(
            sharedCalls,
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        )
        local sharedFacilityDefinitionsIndex = indexOf(
            sharedCalls,
            "PNC/Core/Settlement/PNC_FacilityDefinitions"
        )
        T.truthy(sharedWorkDefinitionsIndex < sharedFacilityDefinitionsIndex,
            "shared facility definitions load after work definitions")

        PNC = {}
        local serverCalls = capture(
            ROOT .. "server/PNC/Composition/PNC_ServerComposition.lua",
            function(calls)
                PNC.ProfilerIntegration = {
                    InstallServer = function()
                        calls[#calls + 1] = "<install-server-profiler>"
                    end,
                }
            end
        )
        T.equal(serverCalls[1], "PNC/00_PNC_Init",
            "server composition begins with shared anchor")
        local factionCoreIndex = indexOf(
            serverCalls,
            "PNC/Factions/PNC_FactionCore"
        )
        T.equal(serverCalls[factionCoreIndex - 1], "PNC/Social/PNC_ConductDebug",
            "server Faction core initialization predecessor")
        T.equal(serverCalls[factionCoreIndex + 1], "PNC/Communities/PNC_CommunityService",
            "server Faction core initialization successor")
        local settlementIndex = indexOf(serverCalls, "PNC/Settlement/PNC_Settlement")
        T.equal(serverCalls[settlementIndex - 1], "PNC/Communities/PNC_CommunityExcursionService",
            "server Settlement initialization predecessor")
        local facilityJobsIndex = indexOf(serverCalls,
            "PNC/Settlement/FacilityJobs/PNC_FacilityJobs_Service")
        local nearbyResourceIndex = indexOf(serverCalls,
            "PNC/World/PNC_NearbyResourceLocator")
        local nearbyWaterIndex = indexOf(serverCalls,
            "PNC/World/PNC_NearbyWaterService")
        local campResourceIndex = indexOf(serverCalls,
            "PNC/World/PNC_CampResourceService")
        local taskingIndex = indexOf(serverCalls, "PNC/Tasking/PNC_Tasking")
        local workFatigueGateIndex = indexOf(
            serverCalls,
            "PNC/Core/Needs/PNC_WorkFatigueGate"
        )
        local productionIndex = indexOf(serverCalls, "PNC/Production/PNC_Production")
        T.truthy(workFatigueGateIndex < productionIndex,
            "server production loads after the shared fatigue gate")
        T.truthy(nearbyResourceIndex > facilityJobsIndex,
            "nearby resource services load after facility jobs")
        T.truthy(nearbyResourceIndex < nearbyWaterIndex,
            "nearby water loads after nearby resources")
        T.truthy(nearbyWaterIndex < campResourceIndex,
            "camp resources load after nearby water")
        T.truthy(campResourceIndex < taskingIndex,
            "Tasking loads after nearby resource services")
        T.equal(serverCalls[settlementIndex + 1], "PNC/Journals/PNC_JournalRoutes",
            "server Settlement initialization successor")
        local directorIndex = indexOf(serverCalls, "PNC/Director/PNC_Director")
        T.equal(serverCalls[directorIndex - 1], "PNC/Needs/PNC_NeedSupplyBridge",
            "server Director initialization predecessor")
        T.equal(serverCalls[directorIndex + 1],
            "PNC/Director/PNC_MobileSettlementVisitService",
            "server Director initialization successor")
        T.equal(serverCalls[directorIndex + 2],
            "PNC/Director/PNC_CommercialMobilityService",
            "generic commercial mobility initializes after settlement visits")
        T.equal(serverCalls[directorIndex + 3],
            "PNC/Needs/PNC_NeedsScheduler",
            "server settlement visit service initializes before need scheduling")
        T.equal(serverCalls[#serverCalls - 2], "<install-server-profiler>",
            "server profiler installation timing")
        T.equal(serverCalls[#serverCalls - 1], "PNC/Server/PNC_Server",
            "server runtime starts after dependencies")
        T.equal(serverCalls[#serverCalls],
            "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_EventObservers",
            "server observers load after runtime")
        local conversationServerIndex = indexOf(
            serverCalls,
            "PNC/Conversation/PNC_ConversationServer"
        )
        T.equal(serverCalls[conversationServerIndex - 1],
            "PNC/Social/PNC_SocialEventHooks",
            "server Conversation initialization predecessor")
        T.equal(serverCalls[conversationServerIndex + 1],
            "PNC/Compatibility/Mods/Necroa/PNC_Necroa_ExposureServer",
            "server Conversation initialization successor")
        local conversationMemoryIndex = indexOf(
            serverCalls,
            "PNC/Conversation/Memory/PNC_ConversationMemory"
        )
        local persistenceResetIndex = indexOf(
            serverCalls,
            "PNC/Core/Persistence/PNC_Storage"
        )
        local relationshipServiceIndex = indexOf(
            serverCalls,
            "PNC/Social/PNC_RelationshipService"
        )
        T.truthy(persistenceResetIndex < conversationMemoryIndex,
            "server Persistence Reset loads before Conversation Memory")
        T.truthy(conversationMemoryIndex < relationshipServiceIndex,
            "server Conversation Memory loads before relationship mutation")

        local eventMarkers = {}
        PNC = {}
        PsychopatzCore = { EventMarkers = eventMarkers }
        local clientCalls = capture(
            ROOT .. "client/PNC/Composition/PNC_ClientComposition.lua"
        )
        T.equal(clientCalls[1], "PNC/00_PNC_Init",
            "client composition begins with shared anchor")
        T.equal(clientCalls[#clientCalls], "PNC/Integrations/PNC_PsychopatzCoreDebug",
            "client composition final dependency")
        T.equal(PNC.EventMarkers, eventMarkers,
            "client EventMarkers assignment timing")
        local clientMonitorIndex = indexOf(clientCalls, "PNC/UI/PNC_NPCMonitor")
        T.equal(clientCalls[clientMonitorIndex + 1],
            "PNC/UI/UniqueNPC/PNC_UniqueNPCDebugWindow",
            "unique NPC debug window loads after NPC monitor tracking")
        local targetResolverIndex = indexOf(
            clientCalls,
            "PNC/Commands/PNC_CompanionTargetResolver"
        )
        local projectALifeClientIndex = indexOf(
            clientCalls,
            "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_EventClient"
        )
        T.truthy(targetResolverIndex < projectALifeClientIndex,
            "client composition loads target resolution before Project A-Life events")
        local colonyManagementClientIndex = indexOf(
            clientCalls,
            "PNC/Networking/PNC_ColonyManagementClient"
        )
        local inventoryWindowIndex = indexOf(
            clientCalls,
            "PNC/UI/Inventory/PNC_InventoryWindow"
        )
        T.truthy(colonyManagementClientIndex < inventoryWindowIndex,
            "client composition loads colony state before UI windows")

        PNC = { Conversation = {} }
        local conversationSharedCalls = capture(
            ROOT
                .. "shared/PNC/Conversation/Composition/"
                .. "PNC_ConversationSharedComposition.lua"
        )
        local expectedConversationShared = {
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry",
            "PNC/Conversation/Blocks/PNC_ConversationRules",
            "PNC/Conversation/Blocks/PNC_ConversationSelector",
            "PNC/Conversation/PNC_ConversationScene",
            "PNC/Conversation/PNC_ConversationLLMTools",
            "PNC/Conversation/Memory/PNC_ConversationMemory",
            "PNC/Conversation/Composition/PNC_ConversationAdopterDefinitions",
        }
        for index = 1, #expectedConversationShared do
            T.equal(
                conversationSharedCalls[index],
                expectedConversationShared[index],
                "shared Conversation dependency " .. tostring(index)
            )
        end
        T.equal(#conversationSharedCalls, #expectedConversationShared,
            "shared Conversation dependency count")

        local pumpRegistrations = 0
        PNC = {
            Conversation = {
                Composer = {
                    PumpLocalRequests = function() end,
                    PumpSettlementVisitExpiry = function() end,
                    LocalPumpRegistered = false,
                },
            },
        }
        Events = {
            OnTick = {
                Add = function(callback)
                    local expected = pumpRegistrations == 0
                        and PNC.Conversation.Composer.PumpLocalRequests
                        or PNC.Conversation.Composer.PumpSettlementVisitExpiry
                    T.equal(callback, expected, "client Conversation pump callback")
                    pumpRegistrations = pumpRegistrations + 1
                end,
            },
        }
        local conversationClientCalls = capture(
            ROOT
                .. "client/PNC/Conversation/Composition/"
                .. "PNC_ConversationClientComposition.lua"
        )
        T.equal(conversationClientCalls[1], "PNC/Conversation/PNC_Conversation",
            "client Conversation first dependency")
        T.equal(#conversationClientCalls, 1,
            "client Conversation dependency count")
        T.equal(pumpRegistrations, 2,
            "client Conversation pump registration timing")
        T.equal(PNC.Conversation.Composer.LocalPumpRegistered, true,
            "client Conversation pump registration guard")

        PNC = {}
        local conversationRuntimeCalls = capture(
            ROOT .. "client/PNC/Conversation/PNC_Conversation.lua"
        )
        local semanticRuntimeIndex = indexOf(
            conversationRuntimeCalls,
            "PNC/ConvoEngine/RuntimeFacade"
        )
        T.falsy(semanticRuntimeIndex,
            "conversation runtime leaves semantic runtime wiring to composition")
        for _, dependency in ipairs(conversationRuntimeCalls) do
            T.falsy(string.sub(dependency, 1, 7) == "PNC/UI/",
                "Conversation runtime does not load PNC UI modules")
        end
        local inlineChatIndex = indexOf(
            conversationRuntimeCalls,
            "PNC/Conversation/InlineChat/PNC_InlineChat"
        )
        T.falsy(inlineChatIndex,
            "Conversation runtime does not load inline chat directly")

        local conversationCompositionCalls = capture(
            ROOT
                .. "client/PNC/Composition/PNC_ConversationRuntimeComposition.lua"
        )
        local expectedConversationComposition = {
            "PNC/Integrations/PNC_VoiceGateway",
            "PNC/Presentation/PNC_NPCTypePalette",
            "PNC/Conversation/PNC_ConversationTalkParity",
            "PNC/UI/Factions/PNC_FactionPresentation",
            "PNC/UI/Relationships/PNC_RelationshipGraphPanel",
            "PNC/UI/Context/PNC_ContextHub",
            "PNC/Knowledge/PNC_NPCIdentityPresentation",
            "PNC/ConvoEngine/PNC_SemanticGiftLifecycle",
            "PNC/ConvoEngine/PNC_SemanticGiftContext",
            "PNC/Conversation/Composition/PNC_ConversationClientComposition",
            "PNC/ConvoEngine/RuntimeFacade",
            "PNC/ConvoEngine/CombatResponseSurface",
            "PNC/UI/Conversation/PNC_CombatResponseStrip",
            "PNC/UI/Context/Providers/PNC_ContextProvider_Conversation",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_Bridge",
            "PNC/Conversation/InlineChat/PNC_InlineChat",
        }
        for index = 1, #expectedConversationComposition do
            T.equal(conversationCompositionCalls[index],
                expectedConversationComposition[index],
                "client Conversation runtime dependency " .. tostring(index))
        end
        T.equal(#conversationCompositionCalls, #expectedConversationComposition,
            "client Conversation runtime dependency count")

        capture(
            ROOT
                .. "client/PNC/Conversation/Composition/"
                .. "PNC_ConversationClientComposition.lua"
        )
        T.equal(pumpRegistrations, 2,
            "client Conversation pump registers once")

        PNC = { Conversation = {} }
        local conversationServerCalls = capture(
            ROOT .. "server/PNC/Conversation/PNC_ConversationServer.lua"
        )
        T.equal(conversationServerCalls[1],
            "PNC/Conversation/PNC_ConversationHistory",
            "server Conversation history dependency")
        T.equal(conversationServerCalls[2],
            "PNC/Conversation/PNC_ConversationAuthority",
            "server Conversation authority dependency")
        T.equal(#conversationServerCalls, 2,
            "server Conversation dependency count")

        PNC = { Factions = {} }
        local factionCoreCalls = capture(
            ROOT .. "server/PNC/Factions/PNC_FactionCore.lua"
        )
        local expectedFactionCore = {
            "PNC/Factions/PNC_FactionTelemetry",
            "PNC/Factions/PNC_FactionService",
            "PNC/Factions/PNC_FactionLeadership",
            "PNC/Factions/PNC_FactionMembershipService",
        }
        for index = 1, #expectedFactionCore do
            T.equal(factionCoreCalls[index], expectedFactionCore[index],
                "server Faction core dependency " .. tostring(index))
        end
        T.equal(#factionCoreCalls, #expectedFactionCore,
            "server Faction core dependency count")

        PNC = {}
        local settlementCalls = capture(
            ROOT .. "server/PNC/Settlement/PNC_Settlement.lua"
        )
        local expectedSettlement = {
            "PNC/Settlement/PNC_SettlementRepository",
            "PNC/Settlement/PNC_BaseValidationService",
            "PNC/Settlement/PNC_BaseService",
            "PNC/Settlement/PNC_FacilityWorldValidation",
            "PNC/Settlement/PNC_FacilityValidationService",
            "PNC/Settlement/PNC_FacilityCostService",
            "PNC/Settlement/PNC_FacilityResources",
            "PNC/Settlement/PNC_FacilityService",
            "PNC/Settlement/PNC_StockpileVisualService",
            "PNC/Settlement/PNC_InteractionTargetResolver",
            "PNC/Settlement/PNC_FacilityReservations",
            "PNC/Settlement/PNC_StockpileAccessService",
            "PNC/Settlement/PNC_RoomZoneService",
            "PNC/Settlement/PNC_ObjectDesignationService",
            "PNC/Settlement/PNC_BaseZoneActivityService",
            "PNC/Settlement/PNC_SettlementDebug",
        }
        for index = 1, #expectedSettlement do
            T.equal(settlementCalls[index], expectedSettlement[index],
                "server Settlement dependency " .. tostring(index))
        end
        T.equal(#settlementCalls, #expectedSettlement,
            "server Settlement dependency count")

        PNC = {}
        local directorCalls = capture(
            ROOT .. "server/PNC/Director/PNC_Director.lua"
        )
        local expectedDirector = {
            "PNC/Director/PNC_HoomansWorldView",
            "PNC/Director/PNC_UniqueNPCRegistry",
            "PNC/Director/PNC_AbstractLocationManager",
            "PNC/Director/PNC_AbstractGroupManager",
            "PNC/WorldDiscovery/PNC_WorldDiscovery",
            "PNC/Director/PNC_AbstractCombatProfile",
            "PNC/Director/PNC_AbstractResourceNeeds",
            "PNC/Director/PNC_AbstractBehaviorProfile",
            "PNC/Director/PNC_AbstractScavengeResolver",
            "PNC/Director/PNC_AbstractActionResolver",
            "PNC/Director/PNC_AbstractEncounterEvaluator",
            "PNC/Director/PNC_AbstractCasualtyResolver",
            "PNC/Director/PNC_AbstractMobileAccidents",
            "PNC/Director/PNC_AbstractRetreatResolver",
            "PNC/Director/PNC_AbstractCombatResolver",
            "PNC/Director/PNC_AbstractEncounterResolver",
            "PNC/Director/PNC_AbstractAftermathService",
            "PNC/Director/PNC_AbstractAftermathMaterializer",
            "PNC/Director/PNC_AbstractHazardResolver",
            "PNC/Director/PNC_AbstractCombatContinuity",
            "PNC/Director/PNC_AbstractEncounterDetector",
            "PNC/Director/PNC_AbstractTraversal",
            "PNC/Director/Population/PNC_PopulationSandbox",
            "PNC/Director/Population/PNC_PopulationLog",
            "PNC/Director/Population/PNC_PopulationHoomansPolicy",
            "PNC/Director/Population/PNC_PopulationSectorManager",
            "PNC/Director/Population/PNC_PopulationBudget",
            "PNC/Director/Population/PNC_CommunitySustainabilityService",
            "PNC/Director/Population/PNC_SettlementInteractionService",
            "PNC/Director/Population/PNC_GenerationQueue",
            "PNC/Director/Population/PNC_SettlementCandidateManager",
            "PNC/Director/Population/PNC_StarterPopulation",
            "PNC/Director/Population/PNC_GroupGenerator",
            "PNC/Director/Population/PNC_SettlementGenerator",
            "PNC/Director/Population/PNC_CommunityGroupFormation",
            "PNC/Director/Population/PNC_PopulationReconciler",
            "PNC/Director/Population/PNC_PopulationDirector",
            "PNC/Director/PNC_WorldDirector",
            "PNC/Director/PNC_AbstractDirectorDebug",
        }
        for index = 1, #expectedDirector do
            T.equal(directorCalls[index], expectedDirector[index],
                "server Director dependency " .. tostring(index))
        end
        T.equal(#directorCalls, #expectedDirector,
            "server Director dependency count")

        PNC = { Travel = {} }
        local travelCalls = capture(
            ROOT .. "shared/PNC/Core/Travel/PNC_Travel.lua"
        )
        local expectedTravel = {
            "PNC/Core/Travel/PNC_Travel_Route",
            "PNC/Core/Travel/PNC_Travel_Providers",
            "PNC/Core/Travel/PNC_Travel_Arrivals",
            "PNC/Core/Travel/PNC_Travel_Model",
            "PNC/Core/Travel/PNC_Travel_Projection",
            "PNC/Core/Travel/PNC_Travel_Convoys",
            "PNC/Core/Travel/PNC_Travel_Service",
        }
        for index = 1, #expectedTravel do
            T.equal(travelCalls[index], expectedTravel[index],
                "shared Travel dependency " .. tostring(index))
        end
        T.equal(#travelCalls, #expectedTravel,
            "shared Travel dependency count")
    end)

    T.test("compositional_nlg", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Formatter = require "PNC/ConvoEngine/TokenFormatter"
        local Lexicon = require "PNC/ConvoEngine/Lexicon"
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require("tests.dialogue_test_loader").loadAll()

        -- 1. Grammar filters: |a, |s, |plural:count, |cap, |verb, {?optional}
        T.equal(Formatter.Format("{adj|a} fight", { adj = "ugly" }), "an ugly fight", "an before vowel")
        T.equal(Formatter.Format("{adj|a} fight", { adj = "rough" }), "a rough fight", "a before consonant")
        T.equal(Formatter.Format("{t|a} ago", { t = "hour" }), "an hour ago", "an before silent h")
        T.equal(Formatter.Format("{n|plural}", { n = "walker" }), "walkers", "regular plural")
        T.equal(Formatter.Format("{n|plural}", { n = "body" }), "bodies", "y->ies plural")
        T.equal(Formatter.Format("{n|plural}", { n = "dead" }), "dead", "invariant plural")
        T.equal(Formatter.Format("{n|plural}", { n = "hunting knife" }), "hunting knives", "irregular compound plural")
        T.equal(Formatter.Format("{n|plural}", { n = "man" }), "men", "irregular man->men")
        T.equal(Formatter.Format("{c} {n|plural:c}", { c = 1, n = "walker" }), "1 walker", "count=1 singular")
        T.equal(Formatter.Format("{c} {n|plural:c}", { c = 5, n = "walker" }), "5 walkers", "count=5 plural")
        T.equal(Formatter.Format("{n|count:c}", { c = 0, n = "walker" }), "no walkers", "count=0 smart phrase")
        T.equal(Formatter.Format("{n|count:c}", { c = 1, n = "walker" }), "a walker", "count=1 smart phrase")
        T.equal(Formatter.Format("{n|count:c}", { c = 1250, n = "walker" }), "1,250 walkers", "count=1250 smart phrase with commas")
        T.equal(Formatter.Format("{c|approx}", { c = 3 }), "a couple", "approx 3 -> a couple")
        T.equal(Formatter.Format("{c|approx}", { c = 12 }), "about a dozen", "approx 12 -> about a dozen")
        T.equal(Formatter.Format("{amt|money}", { amt = 1250 }), "$1,250", "money filter formats with commas")
        T.equal(Formatter.Format("{c} {n|plural:c} {v|verb:c} coming.", { c = 1, n = "walker", v = "be" }), "1 walker is coming.", "verb agrees with count=1")
        T.equal(Formatter.Format("{c} {n|plural:c} {v|verb:c} coming.", { c = 4, n = "walker", v = "be" }), "4 walkers are coming.", "verb agrees with count=4")
        T.equal(Formatter.Format("{w|cap}!", { w = "whew" }), "Whew!", "capitalize filter")
        T.equal(Formatter.Format("Clear. {?extra}", {}), "Clear.", "optional missing collapses cleanly")

        -- 2. Pronoun bundles + 3rd-person verb agreement
        local tokF = Formatter.AttachPronouns({ act = "bleed" }, "subject", { female = true })
        T.equal(Formatter.Format("{subject.he_she|cap} {act|verb:subject} from {subject.his_her} arm.", tokF),
            "She bleeds from her arm.", "female pronoun + 3sg verb")
        local tokM = Formatter.AttachPronouns({ act = "be" }, "subject", { female = false })
        T.equal(Formatter.Format("{subject.he_she|cap} {act|verb:subject} hurt.", tokM),
            "He is hurt.", "male pronoun + irregular be")
        local tokP = Formatter.AttachPronouns({ act = "bleed" }, "subject", {}, { plural = true })
        T.equal(Formatter.Format("{subject.he_she|cap} {act|verb:subject} together.", tokP),
            "They bleed together.", "plural pronoun + base verb")

        -- 3. Contextual Lexicon expansion: personality style + optional night/rain clauses + variety
        Lexicon.ResetHistory()
        local hordeTpl = "{opener.relief|cap}, that was {adj.fight|a} {noun.pack} of {noun.zombie|plural}. {clause.thanks_backup} {?clause.night_warning}"
        local seen = {}
        local uniqueCount = 0
        local t0 = os.clock()
        for i = 1, 1000 do
            local line = Lexicon.Expand(hordeTpl, {
                npcID = "npc_1",
                speakerStyle = (i % 2 == 0) and "tactical" or "shaken",
                isNightOrDusk = (i % 3 == 0),
            }, { ["listener.name"] = "Pat" }, { salt = "ev:" .. tostring(i) })
            T.truthy(not string.find(line, "{", 1, true), "no raw braces left in: " .. line)
            if not seen[line] then
                seen[line] = true
                uniqueCount = uniqueCount + 1
            end
        end
        local elapsed = os.clock() - t0
        T.truthy(uniqueCount >= 50, "high compositional variety from 1 template (got " .. tostring(uniqueCount) .. ")")

        -- Verify optional night clause vanishes during day and appears at night
        local dayLine = Lexicon.Expand("Clear. {?clause.night_warning}", { npcID = "n1", isNightOrDusk = false }, {}, { salt = "d1" })
        local nightLine = Lexicon.Expand("Clear. {?clause.night_warning}", { npcID = "n1", isNightOrDusk = true }, {}, { salt = "n1" })
        T.equal(dayLine, "Clear.", "night clause omitted in daytime")
        T.truthy(#nightLine > #dayLine, "night clause included at night: " .. nightLine)

        -- Verify actor-agnostic generated offers loaded from social_identity_exchange.convo
        local offers = PNC.ConvoEngine.GeneratedOffers["semantic.question.identity"]
        T.truthy(type(offers) == "table" and #offers == 3, "3 actor-agnostic identity offers generated")
        T.equal(offers[1].utility, "openness", "real_name utility set")
        T.equal(offers[2].utility, "caution", "refuse_name utility set")
        T.equal(offers[3].utility, "deception", "lie_name utility set")

        print(string.format("pnc_compositional_nlg_smoke: ok (1000 expansions in %.3fs, %d unique lines)", elapsed, uniqueCount))
    end)

    T.test("core_actor_adoption", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local registry = Actors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Actors.DefaultRegistry = registry

        PNC = PNC or {}
        PNC.Registry = {
            MarkDirty = function() end,
        }
        PNC.Persistence = PNC.Persistence or {}

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        local Adapter = PNC.Persistence.CoreProvider
        local record = {
            id = "npc:adoption:test",
            name = "Adoption Test",
            identitySeed = "adoption-test-seed",
            archetypeID = "core.survivor",
            x = 101,
            y = 202,
            z = 0,
            runtime = {},
        }

        local actor, reason = Adapter.EnsureActor(record, PsychopatzCore)
        T.truthy(actor, reason)
        T.equal(record.coreActorID, "npc:adoption:test",
            "adopter record receives canonical actor ID")
        T.equal(record.runtime.coreActorID, "npc:adoption:test",
            "runtime record receives canonical actor ID")
        local canonical = registry:Get("npc:adoption:test")
        T.equal(canonical.providerLease.provider, "ProjectHoomans",
            "released adopter is claimed by the shared abstract provider")
        T.equal(canonical.providerLease.state, "abstract",
            "adopter never leaves a released map actor")
        T.equal(record.presenceState, PNC.Const.PRESENCE_ABSTRACT,
            "adopter record mirrors Core abstract presence")
        T.equal(registry:Count(), 1, "adoption creates one canonical actor")

        local second, secondReason = Adapter.EnsureActor(record, PsychopatzCore)
        T.truthy(second, secondReason)
        T.equal(registry:Count(), 1,
            "repeated adoption does not duplicate the canonical actor")
    end)

    T.test("core_actor_hydration", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local actorRegistry = Actors.NewRegistry()
        local previousDefaultRegistry = Actors.DefaultRegistry
        Actors.DefaultRegistry = actorRegistry
        PsychopatzCore.Actors = Actors

        local actor, actorReason = actorRegistry:Create({
            actorId = "core:survivor:hydration",
            identitySeed = "core-survivor-hydration",
            archetypeID = "core.survivor",
            world = { position = { x = 101, y = 202, z = 0 } },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = {
                    factionID = "faction:hydration",
                    communityID = "community:hydration",
                    groupID = "group:hydration",
                    role = "member",
                },
            },
        })
        T.truthy(actor, actorReason)

        local records = {}
        local dirty = 0
        local previousRegistry = PNC.Registry
        PNC.Registry = {
            Data = records,
            Get = function(id) return records[tostring(id)] end,
            AddRecord = function(record)
                records[tostring(record.id)] = record
                return true
            end,
            MarkDirty = function() dirty = dirty + 1 end,
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_CoreActorExtension.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        local Adapter = PNC.Persistence.CoreProvider
        T.equal(Adapter.HydrateCoreActors, nil,
            "bulk HydrateCoreActors must be removed")

        local record, status = Adapter.PromoteCoreActor(
            actor,
            PsychopatzCore,
            { reason = "smoke_test" }
        )
        T.truthy(record, status)
        T.equal(status, "created", "Core actor promotion status")
        T.equal(record.coreBacked, true, "promoted record must be coreBacked")
        T.equal(record.id, actor.actorId, "promoted record ID")
        T.equal(record.coreActorID, actor.actorId, "promoted Core actor ID")
        T.equal(record.x, 101, "promoted x position")
        T.equal(record.y, 202, "promoted y position")
        T.equal(record.factionID, "faction:hydration",
            "promoted faction affiliation")
        T.equal(record.communityID, "community:hydration",
            "promoted community affiliation")
        T.equal(record.groupID, "group:hydration",
            "promoted group affiliation")
        T.equal(record.presenceState, PNC.Const.PRESENCE_ABSTRACT,
            "Core-only actor enters Hoomans as abstract")
        T.equal(dirty, 0, "clean lazy promotion must not falsely mark record dirty")

        local second, secondStatus = Adapter.HydrateCoreActor(
            actor,
            PsychopatzCore
        )
        T.truthy(second, secondStatus)
        T.equal(secondStatus, "existing", "repeated promotion must be idempotent")
        T.equal(records[actor.actorId], second,
            "repeated promotion must preserve record identity")

        PNC.Registry = previousRegistry
        Actors.DefaultRegistry = previousDefaultRegistry
    end)

    T.test("core_actor_lifecycle_gc", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 1000
        local worldHours = 100
        local modDataStore = {}
        local emittedEvents = {}
        local removedRecordIDs = {}
        local networkRemovals = {}

        ModData = {
            get = function(key) return modDataStore[key] end,
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            remove = function(key) modDataStore[key] = nil end,
            transmit = function() end,
        }

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
            OnServerStarted = { Add = function() end },
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end

        local directory = { records = {}, deathMarkers = {} }
        local liveRecords = {}

        PNC = {
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix) return tostring(prefix) .. "_tok_1" end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do
                        out[k] = PNC.Core.DeepCopy(val)
                    end
                    return out
                end,
                Log = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogRecordDebug = function() end,
            },
            Const = {
                PRESENCE_CORPSE = "corpse",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_LIVE = "live",
                RECENT_DAMAGE_SHOW_MS = 4000,
            },
            Presence = {
                Abstract = function(record) record.presenceState = "abstract" end,
            },
            Network = {
                BroadcastRemoval = function(id, reason)
                    networkRemovals[#networkRemovals + 1] = { id = tostring(id), reason = tostring(reason) }
                end,
                BroadcastRecord = function() end,
            },
            Types = {},
            Registry = {
                Data = liveRecords,
                Get = function(id) return liveRecords[tostring(id or "")] end,
                GetStorageDirectory = function() return directory end,
                IsColonyOwnedNPC = function(record) return record and record.colonyOwned == true end,
                RemoveRecord = function(id)
                    id = tostring(id)
                    removedRecordIDs[#removedRecordIDs + 1] = id
                    liveRecords[id] = nil
                end,
                MarkDirty = function() end,
                GetLiveZombie = function() return nil end,
            },
            BodyLifecycle = {
                CreateVanillaCorpse = function(record)
                    record.corpse = {
                        token = record.corpseToken,
                        x = record.x or 10,
                        y = record.y or 20,
                        z = 0,
                        createdWorldHour = worldHours,
                    }
                    return true, record.corpse
                end,
            },
            Tasking = {
                Events = {
                    Subscribe = function() end,
                    Emit = function(eventType, payload)
                        emittedEvents[#emittedEvents + 1] = { type = eventType, payload = payload }
                        return true
                    end,
                },
            },
        }

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local GC = CoreActors.GC
        local Lifecycle = CoreActors.Lifecycle
        local reg = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = reg
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        require "PNC/Core/Health/PNC_Health"
        require "PNC/Core/Health/PNC_Health/PNC_Health_Death"
        require "PNC/Core/Registry/PNC_DeathMarkers"
        require "PNC/Core/Persistence/PNC_Persistence_CoreProvider"
        require "PNC/Core/Persistence/PNC_Persistence_CoreLifecycle"
        require "PNC/Core/API/PNC_API/Lifecycle"
        require "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Reanimation"

        -- Quest definitions + service
        local testQuestDefs = {
            ["q:mortal"] = {
                id = "q:mortal",
                version = 1,
                keepAliveOnGiverDeath = false,
                objective = { id = "obj1", quantity = 1, itemFullType = "Base.Bandage", direction = "player_to_npc" },
            },
            ["q:sticky"] = {
                id = "q:sticky",
                version = 1,
                keepAliveOnGiverDeath = true,
                objective = { id = "obj2", quantity = 1, itemFullType = "Base.Bandage", direction = "player_to_npc" },
            },
        }
        PNC.QuestDefinitions = {
            Get = function(id) return testQuestDefs[id] end,
            List = function() return { testQuestDefs["q:mortal"], testQuestDefs["q:sticky"] } end,
        }
        PNC.ModDataStore = {
            Read = function(k) return ModData.get(k) end,
            Write = function(k, v) ModData.getOrCreate(k); modDataStore[k] = v end,
            Mark = function() end,
            Check = function(raw, schemaV, _, fn)
                if type(raw) ~= "table" or tonumber(raw.schemaVersion) ~= schemaV then return "missing" end
                if fn and not fn(raw) then return "invalid" end
                return nil
            end,
        }
        require "PNC/Quests/PNC_QuestRepository"
        require "PNC/Quests/PNC_QuestService"
        PNC.QuestRepository.Import({ schemaVersion = 1, nextId = 1, byKey = {} })

        -- Medical care service
        require "PNC/Medical/PNC_MedicalCareRepository"
        require "PNC/Medical/PNC_MedicalCareService"
        PNC.MedicalCareRepository.Import({ schemaVersion = 1, nextId = 1, byId = {} })

        -- Player characters + NPC knowledge snapshots
        local playerUUID = "char_l5player_001"
        local playerObj = { characterUUID = playerUUID, accountKey = "acc_l5" }
        PNC.PlayerContext = {
            Resolve = function(player)
                return { characterUUID = player and player.characterUUID or playerUUID }
            end,
        }
        PNC.PlayerCharacters = {
            EnsureLoaded = function() end,
            Get = function(uuid) return PNC.PlayerCharacters.Registry.byUUID[uuid] end,
            Registry = {
                byUUID = {
                    [playerUUID] = { uuid = playerUUID, accountKey = "acc_l5", status = "active" },
                },
            },
        }
        PNC.KnowledgeDescriptors = {
            Get = function(id) return { id = id, category = "identity", valueType = "string" } end,
        }
        PNC.KnowledgeRegistry = {
            EnsureLoaded = function() return { records = {} } end,
            Get = function() return nil end,
            GetState = function() return { schemaVersion = 1, byPlayer = {} } end,
        }
        PNC.KnowledgeProviders = {}
        PNC.KnowledgeResolvers = {}
        PNC.KnowledgeEvidenceSources = {}
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Core"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Normalization"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Persistence"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_Resolution"
        require "PNC/Knowledge/NPCKnowledgeService/PNC_NPCKnowledgeService_PlayerSnapshots"

        -- Unique NPC Registry mock backed by PNC.UniqueNPCRegistry contract
        local uniqueWorldStates = {}
        PNC.UniqueNPCs = { List = function() return {} end }
        PNC.UniqueNPCRegistry = {
            Internal = { Ensure = function() return uniqueWorldStates end },
            MarkDead = function(record, reason)
                local defId = record and record.uniqueDefinitionId
                if not defId then return false end
                uniqueWorldStates[defId] = {
                    definitionId = defId,
                    status = "dead",
                    runtimeNpcId = tostring(record.id),
                    deathReason = tostring(reason or "death"),
                }
                return true, "dead"
            end,
        }

        -- Faction registry state
        local testFactions = {
            ["fac:colony"] = {
                id = "fac:colony",
                status = "active",
                leaderNPCID = "npc:l5:leader",
                memberIDs = {
                    ["npc:l5:leader"] = true,
                    ["npc:l5:colonist"] = true,
                    ["npc:l5:survivor"] = true,
                },
            },
        }
        PNC.Factions = {
            Registry = { byID = testFactions },
            Internal = { touchFaction = function() end, touchRegistry = function() end },
            OnNPCDeath = function(npcID)
                local f = testFactions["fac:colony"]
                if f.leaderNPCID == npcID then f.leaderNPCID = "npc:l5:survivor" end
                return true, "death_reconciled"
            end,
        }

        assert(PNC.Persistence.CoreLifecycle.EnsureGCProvider({ Actors = CoreActors }))

        local function registerCoreAndHoomans(id, opts)
            opts = opts or {}
            local actor = assert(reg:Create({
                actorId = id,
                ownerMod = "ProjectHoomans",
                identitySeed = "seed_" .. id,
                identity = { displayName = opts.displayName or id },
                providerLease = {
                    leaseID = "lease:" .. id,
                    provider = "ProjectHoomans",
                    owner = "ProjectHoomans",
                    state = "materialized",
                    bodyID = "body:" .. id,
                },
            }))
            liveRecords[id] = {
                id = id,
                displayName = opts.displayName or id,
                coreActorID = actor.actorId,
                alive = true,
                colonyOwned = opts.colonyOwned == true,
                uniqueDefinitionId = opts.uniqueDefinitionId,
                deathReason = nil,
                x = 10,
                y = 20,
                z = 0,
                health = {
                    current = 100,
                    state = "healthy",
                    body = {
                        infection = opts.infected == true and { fatal = true } or nil,
                    },
                },
                social = opts.social,
                runtime = {},
            }
            return liveRecords[id]
        end

        -- Helper to seed a player note for historical snapshot test
        local function seedNote(npcID, name)
            local note = PNC.NPCKnowledge.Internal.mutableNote(playerUUID, npcID, true)
            note.firstMetAt = 25
            note.lastInteractionAt = 90
            note.discovered["identity.name"] = {
                status = "confirmed",
                value = name,
                confidence = 1,
                primarySource = "told",
                evidenceCount = 1,
            }
        end

        -- 1. Colonist dies -> Health.Kill cleans up quest/medical/RemoveRecord/Core Retire/faction memberIDs,
        --    and active colony DeathMarker strongly pins Core tombstone until DeathMarker is removed.
        local col = registerCoreAndHoomans("npc:l5:colonist", {
            displayName = "Colonist Mara",
            colonyOwned = true,
        })
        seedNote(col.id, "Colonist Mara")

        local acceptedMortal = assert(PNC.QuestService.AcceptQuest(playerObj, "q:mortal", col.id, {}))
        local medTask = assert(PNC.MedicalCareService.CreateRequest({
            patientKind = "npc",
            patientId = col.id,
            woundParts = { "Torso" },
            severity = 80,
        }))

        local okKill, deathMarker = PNC.Health.Kill(col, { setHealth = function() end }, "combat")
        T.truthy(okKill, "Health.Kill succeeds")
        T.truthy(deathMarker, "Colony death creates active DeathMarker")
        T.equal(liveRecords[col.id], nil, "Live PNC record removed after Health.Kill")
        T.equal(reg:Get(col.id), nil, "Live Core actor removed after Health.Kill")
        T.truthy(reg:GetTombstone(col.id), "Core tombstone created")
        T.equal(col.runtime.coreLifecycleRetired, true, "Core retirement flag set")
        T.equal(testFactions["fac:colony"].memberIDs[col.id], nil,
            "Dead non-leader removed from faction.memberIDs after RemoveRecord")

        -- Double Kill must be idempotent
        local okDoubleKill = PNC.Health.Kill(col, nil, "combat")
        T.equal(okDoubleKill, false, "Double Health.Kill is idempotent no-op")

        local qAfterDeath = assert(PNC.QuestService.GetInstance(playerObj, "q:mortal", col.id))
        T.equal(qAfterDeath.status, PNC.QuestRepository.STATUS.FAILED, "Non-sticky quest failed on giver death")
        T.equal(qAfterDeath.failureReason, "giver_died")
        local medAfterDeath = assert(PNC.MedicalCareRepository.Get(medTask.id))
        T.equal(medAfterDeath.status, PNC.MedicalCareService.STATUS.CANCELLED, "Medical task cancelled on patient death")

        -- BuildPlayerSnapshotForPlayer gracefully returns historical snapshot after death!
        local histSnap, histErr = PNC.NPCKnowledge.BuildPlayerSnapshotForPlayer(playerObj, col.id)
        T.truthy(histSnap, "Historical player snapshot succeeds: " .. tostring(histErr))
        T.equal(histSnap.historical, true, "Snapshot marked historical")
        T.equal(histSnap.lifecycleStatus, "RETIRED", "Snapshot reflects RETIRED status")
        T.equal(histSnap.identity.displayName, "Colonist Mara", "Snapshot preserves known displayName")

        local unknownSnap, unknownErr = PNC.NPCKnowledge.BuildPlayerSnapshotForPlayer(playerObj, "npc:never_existed")
        T.equal(unknownSnap, nil)
        T.equal(unknownErr, "npc_not_found", "Unknown NPC with no tombstone/marker/note still returns npc_not_found")

        -- GC explain retention shows DeathMarker pinning colonist tombstone
        local expMarker = assert(GC.ExplainRetention(reg, col.id, { now = 500 }))
        T.equal(expMarker.retained, true, "DeathMarker strongly retains tombstone past grace")
        T.equal(expMarker.strongRoots[1].providerID, PNC.Persistence.CoreLifecycle.PROVIDER_ID)
        T.equal(expMarker.strongRoots[1].reason, "active_colony_corpse_marker")

        -- 2. Infected unowned NPC -> infected DeathMarker pins until ReleaseReanimatedNPC removes marker -> GC purges
        local infected = registerCoreAndHoomans("npc:l5:infected", {
            displayName = "Infected Zed",
            colonyOwned = false,
            infected = true,
        })
        local okInfKill, infMarker = PNC.Health.Kill(infected, { setHealth = function() end }, "infection")
        T.truthy(okInfKill and infMarker and infMarker.lifecycleOnly == true,
            "Infected unowned NPC receives lifecycleOnly DeathMarker")
        local gcDuringInf = assert(GC.RunFull(reg, { authority = "server", now = 500 }))
        T.truthy(reg:GetTombstone(infected.id), "Infected corpse marker pins tombstone before reanimation")
        T.truthy(reg:GetTombstone(col.id), "Colony DeathMarker pins colonist tombstone before burial/removal")

        local zombieMock = { getModData = function() return { PNC_UUID = infected.id } end }
        T.truthy(PNC.BodyLifecycle.ReleaseReanimatedNPC(infected, zombieMock), "ReleaseReanimatedNPC succeeds")
        T.equal(PNC.Registry.GetDeathMarker(infected.id), nil, "Reanimation removes infected DeathMarker")

        -- Also remove colonist DeathMarker (corpse decayed/buried)
        T.truthy(PNC.Registry.RemoveDeathMarker(col.id, "corpse_buried"))

        local gcPostCorpse = assert(GC.RunFull(reg, { authority = "server", now = 500 }))
        T.equal(gcPostCorpse.purgedCount, 2, "Both tombstones purge cleanly once DeathMarkers are removed")
        T.equal(reg:GetTombstone(infected.id), nil)
        T.equal(reg:GetTombstone(col.id), nil)

        -- 3. Sticky quest (keepAliveOnGiverDeath) + UniqueNPCRegistry + Durable bond
        local uniqueNpc = registerCoreAndHoomans("npc:l5:unique_quest", {
            displayName = "Unique Elder",
            uniqueDefinitionId = "unique:elder",
        })
        local survivorNpc = registerCoreAndHoomans("npc:l5:survivor", {
            displayName = "Survivor Ally",
            social = {
                relationships = {
                    ["npc:l5:unique_quest"] = {
                        approval = 10,
                        respect = 10,
                        familiarity = 20,
                        bond = { schemaVersion = 1, class = "close_friend" },
                    },
                },
            },
        })
        assert(PNC.QuestService.AcceptQuest(playerObj, "q:sticky", uniqueNpc.id, {}))
        T.truthy(PNC.Health.Kill(uniqueNpc, { setHealth = function() end }, "combat"))
        T.equal(uniqueWorldStates["unique:elder"].status, "dead", "UniqueNPCRegistry marked dead")

        local expSticky = assert(GC.ExplainRetention(reg, uniqueNpc.id, { now = 500 }))
        T.equal(expSticky.retained, true, "Sticky quest + bond retain dead uniqueNpc")

        -- Clear sticky quest and break durable bond -> UniqueNPCRegistry alone stays WEAK and must allow purge!
        local stickyKey = playerUUID .. "\31q:sticky\31" .. uniqueNpc.id
        PNC.QuestRepository.State.byKey[stickyKey].status = PNC.QuestRepository.STATUS.REWARDED
        survivorNpc.social.relationships["npc:l5:unique_quest"].bond = { class = "none" }

        local gcUniquePurge = assert(GC.RunFull(reg, { authority = "server", now = 500 }))
        T.equal(gcUniquePurge.purgedCount, 1, "UniqueNPC dead flag alone is WEAK and allows GC purge")
        T.equal(reg:GetTombstone(uniqueNpc.id), nil, "uniqueNpc tombstone purged")
        T.equal(uniqueWorldStates["unique:elder"].status, "dead", "UniqueNPC stays non-respawnable dead")
        T.equal(uniqueWorldStates["unique:elder"].runtimeNpcId, nil, "OnBeforePurge cleared dangling runtimeNpcId")
        T.equal(uniqueWorldStates["unique:elder"].tombstonePurged, true)

        -- 4. API.Despawn: rollback HardDelete vs departed Retire vs dtProviderProjection skip
        local rollbackNpc = registerCoreAndHoomans("npc:l5:rollback", { displayName = "Rollback" })
        T.truthy(PNC.API.Despawn(rollbackNpc.id, { reason = "rollback" }))
        T.equal(reg:Get(rollbackNpc.id), nil, "Rollback despawn removed live Core actor")
        T.equal(reg:GetTombstone(rollbackNpc.id), nil, "Rollback despawn created ZERO fake tombstones")

        local departedNpc = registerCoreAndHoomans("npc:l5:departed", { displayName = "Departed" })
        T.truthy(PNC.API.Despawn(departedNpc.id, { retire = true, reason = "departed" }))
        T.equal(reg:Get(departedNpc.id), nil)
        T.truthy(reg:GetTombstone(departedNpc.id), "Permanent departure created Core tombstone")
        T.equal(reg:GetTombstone(departedNpc.id).reason, "departed")

        local dtProjNpc = registerCoreAndHoomans("npc:l5:dt_proj", { displayName = "DT Caravan" })
        dtProjNpc.runtime.dtProviderProjection = true
        T.truthy(PNC.API.Despawn(dtProjNpc.id))
        T.truthy(reg:Get(dtProjNpc.id), "Despawn of dtProviderProjection leaves DT's canonical Core actor LIVE")

        print("pnc_core_actor_lifecycle_gc_smoke: PASS")
    end)

    T.test("core_actor_runtime_view", function()
        -- uses shared kernel T
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 100 end,
            },
            Const = {
                PRESENCE_ABSTRACT = "abstract",
            },
            Persistence = {
                Reset = {
                    Check = function() return nil end,
                    Read = function() return nil end,
                    Write = function() return true end,
                },
                CoreSocial = {
                    FromCoreSocial = function(coreSocial)
                        return {
                            morale = coreSocial.morale or 0,
                            relationships = {
                                ["player:test"] = {
                                    approval = 7,
                                    respect = 3,
                                    familiarity = 2,
                                },
                            },
                            personality = {
                                boldness = 0.75,
                            },
                        }
                    end,
                },
            },
            Registry = {
                Internal = {},
            },
        }
        Events = {
            OnInitGlobalModData = {
                Add = function() end,
            },
        }
        ModData = {
            getOrCreate = function()
                return {
                    records = {},
                    deathMarkers = {},
                }
            end,
            remove = function() end,
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry/PNC_Registry_StorageCore.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry/PNC_Registry_LoadDirty.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_Registry/PNC_Registry_Records.lua"
        )
        PNC.Registry.Loaded = true

        local actor = {
            actorId = "actor:abstract:one",
            revision = 5,
            ownerMod = "DynamicTrading",
            identity = {
                identitySeed = 42,
                archetypeID = "core.survivor",
                displayName = "Mara Velez",
                gender = "female",
                survivor = {
                    forename = "Mara",
                    surname = "Velez",
                    voiceProfile = { id = "voice:mara" },
                },
            },
            appearance = {
                resolved = {
                    hairModel = "Long",
                    beardModel = "",
                    outfit = "Survivor",
                },
            },
            persona = {
                traits = { patient = true },
            },
            knowledge = {
                facts = { roads = true },
            },
            social = {
                morale = 0.25,
            },
            world = {
                position = { x = 120, y = 240, z = 0 },
            },
            providerLease = {
                provider = "DTAbstract",
                state = "abstract",
            },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = {
                    factionID = "faction:traders",
                    communityID = "community:market",
                    groupID = "group:caravan",
                    role = "trader",
                },
            },
        }

        PsychopatzCore = {
            Actors = {
                Get = function(id)
                    return id == actor.actorId and actor or nil
                end,
                Presentation = {
                    BuildPortrait = function(value)
                        T.equal(value, actor, "portrait source actor")
                        return {
                            actorID = actor.actorId,
                            appearance = {
                                hairModel = "Long",
                            },
                            equipment = {
                                worn = {
                                    Torso_Upper = "Base.Tshirt",
                                    Legs = "Base.Trousers",
                                },
                            },
                        }
                    end,
                },
            },
        }

        local View = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Registry/PNC_CoreActorRuntimeView.lua"
        )
        local record, reason = View.Ensure(actor.actorId, {
            provider = "DTAbstract",
            providerState = "abstract",
            trader = true,
        })
        T.truthy(record, reason)
        T.equal(record.id, actor.actorId, "runtime view ID")
        T.equal(record.coreActorID, actor.actorId, "canonical Core actor binding")
        T.equal(record.persist, false, "runtime view must never persist")
        T.truthy(record.runtimeView, "runtime view marker")
        T.truthy(record.abstractOnly, "runtime view is permanently abstract")
        T.equal(record.presenceState, "abstract", "abstract presence")
        T.equal(record.name, "Mara Velez", "Core identity projected")
        T.equal(record.factionID, "faction:traders", "Core faction projected")
        T.equal(record.communityID, "community:market", "Core community projected")
        T.equal(record.groupID, "group:caravan", "Core group projected")
        T.equal(record.role, "trader", "Core role projected")
        T.truthy(record.roles and record.roles.trader,
            "DT trader role projected")
        T.equal(record.appearance.hairModel, "Long",
            "Core appearance projected")
        T.equal(record.equipment.worn.Torso_Upper, "Base.Tshirt",
            "Core clothing projected")
        T.equal(record.social.relationships["player:test"].approval, 7,
            "Core social state projected")

        local accessPlayer = {
            getUsername = function() return "RuntimeViewTester" end,
        }
        local granted, grantKey = View.GrantConversationAccess(
            record,
            accessPlayer,
            "debug",
            5000
        )
        T.truthy(granted, grantKey)
        T.truthy(record.runtime.abstractConversationAccess[grantKey],
            "conversation access grant stored only on runtime view")
        local consumed, accessSource = View.ConsumeConversationAccess(
            record,
            accessPlayer,
            100
        )
        T.truthy(consumed, accessSource)
        T.equal(accessSource, "debug",
            "conversation access source preserved")
        local consumedAgain, consumeReason =
            View.ConsumeConversationAccess(
                record,
                accessPlayer,
                100
            )
        T.falsy(consumedAgain,
            "conversation access grant must be single-use")
        T.equal(consumeReason, "abstract_access_denied",
            "consumed authorization denial reason")

        T.equal(PNC.Registry.Get(actor.actorId), record,
            "Registry.Get resolves runtime view")
        T.equal(PNC.Registry.GetRuntimeView(actor.actorId), record,
            "runtime view lookup")
        T.equal(PNC.Registry.Data[actor.actorId], nil,
            "runtime view must not enter persistent registry")

        local iterated = 0
        PNC.Registry.ForEach(function()
            iterated = iterated + 1
        end)
        T.equal(iterated, 0,
            "runtime view must not enter persistent/scheduled enumeration")

        T.truthy(PNC.Registry.MarkDirty(record, "social"),
            "runtime view accepts logical dirty notification")
        T.equal(PNC.Registry.DirtyByID[actor.actorId], nil,
            "runtime view dirty notification must not create ModData work")

        T.truthy(View.Remove(actor.actorId), "runtime view removal")
        T.equal(PNC.Registry.Get(actor.actorId), nil,
            "removed runtime view no longer resolves")
    end)

    T.test("core_authored_archetype_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors

        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        PNC = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Archetypes/Registry/PNC_Archetypes.lua")
        T.autoLoadDir("ProjectHoomans", "common_shared", "PNC/ArchetypeExtensions")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Archetypes/Registry/PNC_ArchetypeLoader.lua")

        for _, id in ipairs({ "general", "provisioner", "mechanic", "medic", "builder", "scavenger" }) do
            T.truthy(Actors.Archetypes:Get(id),
                "default authored archetype loaded: " .. id)
        end

        local definition = Actors.Archetypes:Get("medic")
        T.truthy(definition, "Core archetype lookup")
        T.equal(definition.id, "medic",
            "Core canonical archetype ID")
        local bandage
        for _, item in ipairs(definition.inventory.items) do
            if item.fullType == "Base.Bandage" then bandage = item end
        end
        T.truthy(bandage, "Core item contract full type")
        T.equal(bandage.quantity, 4, "Core item contract quantity")
        T.equal(definition.extensions["pnc.role"].allowedJobs.MedicalCare,
            true, "Hoomans pnc.role extension preserved")

        local plan, planReason = Actors.Archetypes:ResolvePlan("medic", {
            seed = "doctor-core-plan",
        })
        T.truthy(plan, planReason)
        T.equal(plan.archetypeID, "medic",
            "Core plan uses the canonical archetype ID")
        T.truthy(plan.bagType, "Core plan selects the authored bag choices")
        T.equal(plan.appearanceItems[1].type, plan.appearanceItems[1].fullType,
            "Core plan exposes canonical appearance item specs")
        T.equal(plan.inventory.items[2].fullType, "Base.Bandage",
            "Core plan exposes canonical supply items")

        local actorRegistry = Actors.NewRegistry()
        local actor, actorReason = actorRegistry:Create({
            actorId = "pnc:doctor:portrait",
            archetypeID = "medic",
            identitySeed = "doctor-portrait",
        })
        T.truthy(actor, actorReason)
        local portrait, portraitReason = Actors.Presentation.BuildPortrait(actor)
        T.truthy(portrait, portraitReason)
        T.equal(portrait.actorID, actor.actorId,
            "Hoomans authored actor uses the Core portrait contract")
        T.equal(
            portrait.appearance.outfitItemSpecs[1].type,
            actor.appearance.resolved.outfitItemSpecs[1].type,
            "Hoomans portrait uses the same authored clothing projection"
        )
    end)

    T.test("core_image_resolver", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "PsychopatzCore", "client" } })

        PsychopatzCore = { UI = {} }
        local nativeTexture = { id = "native" }
        local nativeInfo = {
            getIconTexture = function() return nativeTexture end,
        }
        tryGetTexture = function(path)
            return path == "media/ui/test.png" and { id = "png" } or nil
        end
        getTexture = function(path) return { id = "fallback:" .. tostring(path) } end

        local Resolver = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/Components/PsychopatzImageResolver.lua")
        T.equal(Resolver.Resolve({ nativeObjectInfo = nativeInfo }), nativeTexture,
            "native object texture resolves")
        T.equal(Resolver.Resolve({ iconPath = "media/ui/test.png" }).id, "png",
            "png texture resolves through tryGetTexture")
        T.equal(Resolver.Resolve("media/ui/fallback.png").id,
            "fallback:media/ui/fallback.png", "path fallback resolves")

        local drawn
        local element = {
            drawTextureScaledAspect = function(_, texture, x, y, width, height, alpha)
                drawn = { texture, x, y, width, height, alpha }
            end,
        }
        Resolver.Draw(element, { iconTexture = nativeInfo }, 1, 2, 3, 4, 0.5)
        T.equal(drawn[1], nativeTexture, "draw uses resolved texture")
        T.equal(drawn[4], 3, "draw preserves caller dimensions")
        T.equal(drawn[6], 0.5, "draw preserves caller alpha")
    end)

    T.test("core_player_identity_adoption", function()
        -- uses shared kernel T
        -- Load PsychopatzCore PlayerIdentity
        package.path = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path
        local CoreIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"

        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "PNC/")

        local globalData = {}
        local worldHour = 100
        local randomCounter = 0

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        function getGameTime()
            return {
                getYear = function() return 1993 end,
                getMonth = function() return 8 end,
                getDay = function() return 1 end,
                getWorldAgeHours = function() return worldHour end,
            }
        end

        function getTimeInMillis()
            return math.floor(worldHour * 3600000)
        end

        function ZombRand(x)
            randomCounter = randomCounter + 1
            return randomCounter % (x or 1000)
        end

        -- Load Hoomans Identity & Services
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterDebug.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterService.lua")

        local function resetHoomansRegistry()
            globalData = {}
            PNC.PlayerCharacters.Registry = PNC.PlayerCharacterTypes.NewRegistry()
            PNC.PlayerCharacters.RuntimeByPlayer = setmetatable({}, { __mode = "k" })
            PNC.PlayerCharacters.RuntimeByUUID = {}
            PNC.PlayerCharacters.RuntimeContexts = setmetatable({}, { __mode = "k" })
            PNC.PlayerCharacters.Loaded = true
        end

        local function makePlayer(accountIdentity, modData, options)
            options = options or {}
            modData = modData or {}
            local player = {}
            player.getUsername = function() return accountIdentity end
            player.getOnlineID = function() return options.onlineID or -1 end
            player.getPlayerNum = function() return options.playerNum end
            player.getPlayerIndex = function() return options.playerNum end
            player.getModData = function() return modData end
            player.getDisplayName = function() return options.displayName or accountIdentity end
            player.getDescriptor = function()
                return {
                    getForename = function() return options.forename or "Test" end,
                    getSurname = function() return options.surname or "Survivor" end,
                }
            end
            player.getX = function() return 10 end
            player.getY = function() return 10 end
            player.getZ = function() return 0 end
            player.isDead = function() return false end
            return player, modData
        end

        print("=== Test 1: DT-First SP Player Identity Adoption ===")
        do
            resetHoomansRegistry()
            -- Step 1: Player starts in Single Player with Core + DT only
            local isServerOrig = isServer
            local isClientOrig = isClient
            isServer = function() return false end
            isClient = function() return false end

            local spPlayer, modData = makePlayer("Survivor", nil, { playerNum = 7 })
            local dtUUID = CoreIdentity.GetCharacterUUID(spPlayer)
            local dtKey = CoreIdentity.GetTargetKey(spPlayer)

            T.truthy(dtUUID and string.match(dtUUID, "^char_"), "Core generated valid UUID")
            T.equal(dtKey, "player:sp_slot_7:" .. dtUUID, "Core canonical key is player:sp_slot_7:<uuid>")

            -- Step 2: Later Project Hoomans is enabled and loaded
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(spPlayer)
            local hKey = PNC.PlayerCharacters.GetEntityKey(spPlayer)

            T.equal(hUUID, dtUUID, "Hoomans adopted exact same UUID")
            T.equal(reason, "core_adopted", "EnsureIdentity returned core_adopted")
            T.equal(hKey, dtKey, "Hoomans GetEntityKey matches exact Core key")

            -- Check Hoomans registry record
            local record = PNC.PlayerCharacters.Registry.byUUID[hUUID]
            T.truthy(record, "Hoomans registry record created for adopted UUID")
            T.equal(record.accountKey, "sp_slot_7", "Record accountKey matches slot")
            T.equal(record.uuid, dtUUID, "Record UUID matches Core UUID")

            isServer = isServerOrig
            isClient = isClientOrig
        end

        print("=== Test 2: DT-First MP Player Identity Adoption ===")
        do
            resetHoomansRegistry()
            -- Step 1: Player starts in MP (server authority)
            local isServerOrig = isServer
            local isClientOrig = isClient
            isServer = function() return true end
            isClient = function() return false end

            local mpPlayer, modData = makePlayer("Survivor_Alice", nil, { onlineID = 3 })
            local dtUUID = CoreIdentity.GetCharacterUUID(mpPlayer)
            local dtKey = CoreIdentity.GetTargetKey(mpPlayer)

            T.truthy(dtUUID and string.match(dtUUID, "^char_"), "Core generated valid MP UUID")
            T.equal(dtKey, "player:Survivor_Alice:" .. dtUUID, "Core canonical MP key is player:account:<uuid>")

            -- Step 2: Project Hoomans runs EnsureIdentity
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(mpPlayer)
            local hKey = PNC.PlayerCharacters.GetEntityKey(mpPlayer)

            T.equal(hUUID, dtUUID, "Hoomans adopted exact same MP UUID")
            T.equal(reason, "core_adopted", "EnsureIdentity returned core_adopted")
            T.equal(hKey, dtKey, "Hoomans GetEntityKey matches exact Core MP key")

            isServer = isServerOrig
            isClient = isClientOrig
        end

        print("=== Test 3: Reconnect Online ID Change Stability ===")
        do
            local isServerOrig = isServer
            local isClientOrig = isClient
            isServer = function() return true end
            isClient = function() return false end

            -- Simulate player reconnecting: onlineID changes from 3 to 99
            local reconnectedPlayer, modData = makePlayer("Survivor_Alice", nil, { onlineID = 99 })
            -- Put persisted modData back
            local origUUID = CoreIdentity.GetCharacterUUID(reconnectedPlayer)
            local origKey = CoreIdentity.GetTargetKey(reconnectedPlayer)

            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(reconnectedPlayer)
            local hKey = PNC.PlayerCharacters.GetEntityKey(reconnectedPlayer)

            T.equal(hUUID, origUUID, "Reconnected player retains same UUID")
            T.equal(hKey, origKey, "Reconnected player retains same canonical target key")

            isServer = isServerOrig
            isClient = isClientOrig
        end

        print("=== Test 4: Security — Arbitrary Untrusted Claim Rejected ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return true end

            -- Player with arbitrary untrusted modData claim (no Core provenance signature)
            local untrustedPlayer, modData = makePlayer("Eve", nil, { onlineID = 10 })
            modData.PNC_CharacterUUID = "char_arbitrary_untrusted_123"

            local claimValid, claimReason = PNC.PlayerCharacters.ValidateClaim(untrustedPlayer, "char_arbitrary_untrusted_123")
            T.falsy(claimValid, "ValidateClaim rejected untrusted claim")
            T.equal(claimReason, "unknown_uuid", "ValidateClaim reported unknown_uuid")

            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(untrustedPlayer)
            T.falsy(hUUID == "char_arbitrary_untrusted_123", "Untrusted claim was NOT adopted")
            T.equal(reason, "new_identity", "Untrusted claim resulted in fresh new identity generation")
            T.truthy(PNC.PlayerCharacters.Registry.byUUID[hUUID], "New valid identity registered")

            isServer = isServerOrig
        end

        print("=== Test 4B: Security — Forged Well-Formed Claim with Valid Hash Rejected ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return true end

            -- Adversary constructs well-formed forged modData with validly computed SignProvenance hash
            local forgedPlayer, modData = makePlayer("Attacker_Mallory", nil, { onlineID = 15 })
            local forgedUUID = "char_forged_unknown_999"
            local account = "Attacker_Mallory"
            modData.Core_CharacterUUID = forgedUUID
            modData.PNC_CharacterUUID = forgedUUID
            modData.Core_CharacterAccountKey = account
            modData.Core_CharacterSignature = CoreIdentity.SignProvenance(forgedUUID, account)

            -- Real Hoomans EnsureIdentity must reject adoption because Core authoritative issuance does not contain it!
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(forgedPlayer)
            T.falsy(reason == "core_adopted", "Forged UUID must NOT be adopted as core_adopted")
            T.falsy(hUUID == forgedUUID, "Forged UUID must NOT become canonical identity")
            T.equal(reason, "new_identity", "Forged claim resulted in new identity generation")

            isServer = isServerOrig
        end

        print("=== Test 4C: Security — Core Resolution First Cannot Bootstrap Authority ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return true end

            -- Adversary puts only an unknown PNC mirror in player modData
            local bootstrapPlayer, modData = makePlayer("Attacker_Sybil", nil, { onlineID = 18 })
            local forgedUUID = "char_forged_bootstrap_777"
            local account = "Attacker_Sybil"
            modData.PNC_CharacterUUID = forgedUUID

            -- Step 1: Core resolves player FIRST
            local coreTargetKey = CoreIdentity.GetTargetKey(bootstrapPlayer)
            T.truthy(coreTargetKey, "Core generates valid target key")

            -- Step 2: Assert forged UUID is STILL not issued in Core
            local isIssued, issueReason = CoreIdentity.IsIssuedIdentity(forgedUUID, account)
            T.falsy(isIssued, "Forged UUID is STILL not issued in Core after Core lookup")
            T.equal(issueReason, "not_issued", "Reason is not_issued")

            -- Step 3: Real Hoomans EnsureIdentity runs SECOND
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(bootstrapPlayer)
            T.falsy(hUUID == forgedUUID, "Forged UUID must NOT be adopted")
            T.falsy(reason == "core_adopted" and hUUID == forgedUUID, "Forged UUID must NOT become core_adopted")

            isServer = isServerOrig
        end

        print("=== Test 5: Security — Cross-Account Spoofed Claim Rejected ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return true end

            -- Alice has a legitimate Core identity
            local alicePlayer, aliceData = makePlayer("Alice", nil, { onlineID = 11 })
            local aliceUUID = CoreIdentity.GetCharacterUUID(alicePlayer)

            -- Eve steals Alice's modData and attempts to use it under account 'Eve'
            local evePlayer, eveData = makePlayer("Eve", nil, { onlineID = 12 })
            eveData.Core_CharacterUUID = aliceData.Core_CharacterUUID
            eveData.PNC_CharacterUUID = aliceData.PNC_CharacterUUID
            eveData.Core_CharacterAccountKey = aliceData.Core_CharacterAccountKey
            eveData.Core_CharacterSignature = aliceData.Core_CharacterSignature

            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(evePlayer)
            T.falsy(hUUID == aliceUUID, "Cross-account stolen UUID was NOT adopted by Eve")
            T.equal(reason, "new_identity", "Cross-account claim rejected, fresh identity created")

            isServer = isServerOrig
        end

        print("=== Test 6: Repeated Enable / Idempotent Adoption ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return false end
            isClient = function() return false end

            local player, modData = makePlayer("Survivor", nil, { playerNum = 0 })
            local dtUUID = CoreIdentity.GetCharacterUUID(player)
            local dtKey = CoreIdentity.GetTargetKey(player)

            -- First load/adoption
            local hUUID1, reason1 = PNC.PlayerCharacters.EnsureIdentity(player)
            T.equal(hUUID1, dtUUID, "First adoption matches Core UUID")
            T.equal(reason1, "core_adopted", "First adoption is core_adopted")

            -- Second load (simulate immediate second call on live instance)
            local hUUID2, reason2 = PNC.PlayerCharacters.EnsureIdentity(player)
            T.equal(hUUID2, dtUUID, "Second call retains same UUID")
            T.equal(reason2, "reused", "Second call reuses runtime binding")

            -- Clear runtime binding to simulate fresh server restart reading registry
            PNC.PlayerCharacters.RuntimeByPlayer = setmetatable({}, { __mode = "k" })
            PNC.PlayerCharacters.RuntimeByUUID = {}

            local hUUID3, reason3 = PNC.PlayerCharacters.EnsureIdentity(player)
            local hKey3 = PNC.PlayerCharacters.GetEntityKey(player)
            T.equal(hUUID3, dtUUID, "Post-restart call retains same UUID")
            T.equal(reason3, "reused", "Post-restart call validates registered claim and reuses")
            T.equal(hKey3, dtKey, "Key remains strictly identical")

            isServer = isServerOrig
            isClient = isClientOrig
        end

        print("=== Test 7: Persistence — Save and Reload of Authoritative Issuance ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return false end
            isClient = function() return false end

            -- Core generates identity in DT-first SP
            local player, modData = makePlayer("Survivor_Persist", nil, { playerNum = 3 })
            local dtUUID = CoreIdentity.GetCharacterUUID(player)
            local dtKey = CoreIdentity.GetTargetKey(player)

            -- Save Core issuance state to simulated disk
            local savedCoreState = CoreIdentity.Save()
            T.truthy(savedCoreState[dtUUID], "Issued UUID present in Core save")

            -- Simulate clean reboot: reset Core and Hoomans registries
            CoreIdentity.Reset()
            resetHoomansRegistry()
            T.falsy(CoreIdentity.IsIssuedIdentity(dtUUID, "sp_slot_3"), "Core state cleared on reboot")

            -- Reload Core issuance state from disk
            CoreIdentity.Load(savedCoreState)
            T.truthy(CoreIdentity.IsIssuedIdentity(dtUUID, "sp_slot_3"), "Core issuance restored from disk")

            -- Hoomans enables and adopts the persisted legitimate identity
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(player)
            local hKey = PNC.PlayerCharacters.GetEntityKey(player)
            T.equal(hUUID, dtUUID, "Hoomans adopts persisted Core UUID")
            T.equal(reason, "core_adopted", "Reason is core_adopted after reload")
            T.equal(hKey, dtKey, "Canonical key matches Core key after reload")

            isServer = isServerOrig
            isClient = isClientOrig
        end

        print("=== Test 8: Hoomans-First Identity Registration into Core Authority ===")
        do
            resetHoomansRegistry()
            local isServerOrig = isServer
            isServer = function() return true end

            -- Player starts with Hoomans first
            local hPlayer, modData = makePlayer("Claire", nil, { onlineID = 20 })
            local hUUID, reason = PNC.PlayerCharacters.EnsureIdentity(hPlayer)
            T.equal(reason, "new_identity", "Hoomans creates genuine new identity")
            local hKey = PNC.PlayerCharacters.GetEntityKey(hPlayer)

            -- Core later encounters this player (e.g. DT enabled)
            local coreUUID = CoreIdentity.GetCharacterUUID(hPlayer)
            local coreKey = CoreIdentity.GetTargetKey(hPlayer)

            T.equal(coreUUID, hUUID, "Core adopts exact Hoomans UUID without fork")
            T.equal(coreKey, hKey, "Core canonical key matches Hoomans entity key")
            T.truthy(CoreIdentity.IsIssuedIdentity(hUUID, "Claire"), "Core records Hoomans identity into authoritative issuance")

            isServer = isServerOrig
        end

        print("pnc_core_player_identity_adoption_smoke: PASS")
    end)

    T.test("core_survivor_world_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return false end

        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
        local registry = assert(World.NewRegistry({ worldSeed = 7007 }))

        local dirtyReasons = {}
        local fakeWorld = {
            RuntimeStore = {
                MarkDirty = function(reason)
                    dirtyReasons[#dirtyReasons + 1] = tostring(reason)
                    return true
                end,
            },
        }

        PNC = PNC or {}
        PNC.CoreSurvivorWorldAuthority = {
            Registry = registry,
            World = fakeWorld,
            Activate = function()
                return registry
            end,
            RefreshStatus = function()
                return {
                    active = true,
                    coreEmpty = false,
                }
            end,
        }

        local Adapter = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/PNC_CoreSurvivorWorldAdapter.lua"
        )

        local faction = assert(Adapter.CommitFaction({
            id = "faction_new",
            name = "New Faction",
            archetypeID = "trader",
            status = "active",
            leaderNPCID = "actor_leader",
            memberIDs = {
                actor_leader = true,
                actor_guard = true,
            },
        }, "test_faction"))

        T.equal(faction.leaderActorID, "actor_leader",
            "PNC leader alias must normalize into Core")
        T.equal(#faction.memberActorIDs, 2,
            "PNC member set must normalize into Core")

        local memberAdded = assert(Adapter.AddFactionMember(
            "faction_new", "actor_extra", "test_member_add"))
        T.equal(#memberAdded.memberActorIDs, 3,
            "adapter delegates member add to Core")
        local leaderChanged = assert(Adapter.SetFactionLeader(
            "faction_new", "actor_extra", "test_leader"))
        T.equal(leaderChanged.leaderActorID, "actor_extra",
            "adapter delegates leader change to Core")
        local memberRemoved = assert(Adapter.RemoveFactionMember(
            "faction_new", "actor_extra", "test_member_remove"))
        T.equal(#memberRemoved.memberActorIDs, 2,
            "adapter delegates member removal to Core")
        T.equal(memberRemoved.leaderActorID, nil,
            "Core clears the removed leader through the adapter")

        local community = assert(Adapter.CommitCommunity({
            id = "community_new",
            factionID = "faction_new",
            name = "New Camp",
            mode = "settled",
            status = "active",
            home = { x = 100, y = 200, z = 0, radius = 20 },
            memberIDs = {
                actor_leader = true,
                actor_guard = true,
            },
            capacity = { population = 50 },
            supplies = { food = 12, water = 8 },
        }, "test_community"))
        T.equal(community.population, 2,
            "Core population must be member count, not Hoomans capacity")
        T.equal(community.resources.food, 12,
            "generic resource summary must normalize from supplies")

        local location = assert(Adapter.CommitLocation({
            id = "aloc_new",
            type = "SETTLEMENT",
            x = 100, y = 200, z = 0,
            resourcePotential = { food = 5 },
            danger = 3,
        }, "test_location"))
        T.equal(location.kind, "SETTLEMENT",
            "PNC location type must normalize into Core kind")

        local group = assert(Adapter.CommitGroup({
            id = "agroup_new",
            factionId = "faction_new",
            homeCommunityId = "community_new",
            groupType = "TRADER",
            memberIds = { "actor_leader", "actor_guard" },
            leaderId = "actor_leader",
            mission = "TRADE",
            state = "IDLE",
            location = {
                id = "aloc_new",
                type = "SETTLEMENT",
                x = 100, y = 200, z = 0,
            },
        }, "test_group"))
        T.equal(group.factionID, "faction_new", "group faction alias")
        T.equal(group.homeCommunityID, "community_new",
            "group community alias")
        T.equal(#group.memberActorIDs, 2, "group members")

        T.truthy(#dirtyReasons >= 4,
            "every canonical mutation must dirty Core persistence")

        T.truthy(Adapter.RemoveGroup("agroup_new", "test_remove"))
        T.equal(registry:GetGroup("agroup_new"), nil,
            "group removal must remove Core canonical record")

        T.equal(Adapter.GetFaction("faction_new").name, "New Faction",
            "adapter faction query")
        T.equal(Adapter.GetCommunity("community_new").name, "New Camp",
            "adapter community query")
        T.equal(Adapter.GetLocation("aloc_new").id, "aloc_new",
            "adapter location query")

        PNC.Factions = {
            List = function()
                return {
                    {
                        id = "faction_repaired",
                        name = "Repaired Faction",
                        archetypeID = "trader",
                        memberIDs = { actor_leader = true },
                    },
                }
            end,
        }
        PNC.AbstractLocations = {
            List = function()
                return {
                    {
                        id = "aloc_repaired",
                        type = "SETTLEMENT",
                        x = 300, y = 400, z = 0,
                    },
                }
            end,
        }
        PNC.Communities = {
            List = function()
                return {
                    {
                        id = "community_repaired",
                        factionID = "faction_repaired",
                        name = "Repaired Camp",
                        home = { x = 300, y = 400, z = 0, radius = 12 },
                        memberIDs = { actor_leader = true },
                    },
                }
            end,
        }
        PNC.AbstractGroups = {
            List = function()
                return {
                    {
                        id = "agroup_repaired",
                        factionId = "faction_repaired",
                        homeCommunityId = "community_repaired",
                        groupType = "TRADER",
                        memberIds = { "actor_leader" },
                        location = {
                            id = "aloc_repaired",
                            type = "SETTLEMENT",
                            x = 300, y = 400, z = 0,
                        },
                    },
                }
            end,
        }

        local repair, repairReason = Adapter.ReconcileExistingWorld()
        T.truthy(repair, repairReason)
        T.equal(repair.added, 4,
            "repair imports missing provider world records")
        T.equal(repair.factions, 1, "repair imports the missing faction")
        T.equal(repair.locations, 1, "repair imports the missing location")
        T.equal(repair.communities, 1, "repair imports the missing community")
        T.equal(repair.groups, 1, "repair imports the missing group")
        T.truthy(registry:GetGroup("agroup_repaired"),
            "repaired group is available in Core")

        local repeatRepair, repeatReason = Adapter.ReconcileExistingWorld()
        T.truthy(repeatRepair, repeatReason)
        T.equal(repeatRepair.added, 0,
            "world repair is idempotent for already-canonical records")
    end)

    T.test("core_survivor_world_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key)
                return roots[key]
            end,
        }

        local initCallbacks = {}
        local saveCallbacks = {}
        Events = {
            OnInitGlobalModData = {
                Add = function(callback)
                    initCallbacks[#initCallbacks + 1] = callback
                end,
            },
            OnSave = {
                Add = function(callback)
                    saveCallbacks[#saveCallbacks + 1] = callback
                end,
            },
        }

        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, child in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(child, seen)
            end
            return output
        end

        PNC = {
            Core = { DeepCopy = deepCopy },
        }

        local Authority = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/PNC_CoreSurvivorWorldAuthority.lua"
        )

        T.truthy(Authority.Registry,
            "Hoomans must activate Core SurvivorWorld runtime")
        T.equal(roots["PsychopatzCore.SurvivorWorld"], nil,
            "activation must not allocate Core ModData before init")

        local status = Authority.RefreshStatus()
        T.truthy(status.active, "Core SurvivorWorld status active")
        T.truthy(status.coreEmpty, "Core begins empty")
        T.equal(status.needsImport, nil, "pre-SurvivorWorld import state omitted")

        for _, callback in ipairs(initCallbacks) do callback() end
        status = Authority.RefreshStatus()
        T.truthy(status.active, "init keeps Core SurvivorWorld active")
        T.truthy(status.coreEmpty, "init alone keeps empty Core state")

        assert(Authority.Registry:UpsertFaction({
            id = "faction_canon",
            name = "Canonical Faction",
            archetypeID = "survivor",
            memberActorIDs = { "actor_canon" },
        }))
        assert(Authority.Registry:UpsertCommunity({
            id = "community_canon",
            factionID = "faction_canon",
            name = "Canonical Camp",
            mode = "settled",
            status = "active",
            home = { x = 100, y = 200, z = 0, radius = 20 },
            memberActorIDs = { "actor_canon" },
        }))
        assert(Authority.Registry:UpsertLocation({
            id = "aloc_canon",
            kind = "SETTLEMENT",
            x = 100, y = 200, z = 0,
        }))
        assert(Authority.Registry:UpsertGroup({
            id = "agroup_canon",
            factionID = "faction_canon",
            homeCommunityID = "community_canon",
            groupType = "CARAVAN",
            memberActorIDs = { "actor_canon" },
            leaderActorID = "actor_canon",
            location = {
                id = "aloc_canon",
                kind = "SETTLEMENT",
                x = 100, y = 200, z = 0,
            },
        }))

        status = Authority.RefreshStatus()
        T.truthy(status.active, "populated Core stays active")
        T.falsy(status.coreEmpty, "populated Core is no longer empty")
        T.equal(status.core.factions, 1, "Core faction count reported")
        T.equal(status.core.communities, 1, "Core community count reported")
        T.equal(status.core.locations, 1, "Core location count reported")
        T.equal(status.core.groups, 1, "Core group count reported")
        T.equal(status.core.discoveryPlayers, 0, "Core discovery count reported")
    end)

    T.test("core_survivor_world_mutation_hooks", function()
        -- uses shared kernel T
        PsychopatzCore = nil
        local calls = {}

        local function adapter()
            return {
                CommitFaction = function(value, reason)
                    calls[#calls + 1] = { "faction", value.id, reason }
                    return { id = value.id }
                end,
                CommitCommunity = function(value, reason)
                    calls[#calls + 1] = { "community", value.id, reason }
                    return { id = value.id }
                end,
                CommitGroup = function(value, reason)
                    calls[#calls + 1] = { "group", value.id, reason }
                    return { id = value.id }
                end,
                CommitLocation = function(value, reason)
                    calls[#calls + 1] = { "location", value.id, reason }
                    return { id = value.id }
                end,
            }
        end

        -- Faction shared mutation choke point.
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                DeepCopy = function(value) return value end,
                GenerateID = function(kind) return kind .. "_generated" end,
                LogWarn = function() end,
            },
            Factions = { Internal = {} },
            FactionConstants = {},
            FactionTypes = {
                NewFactionRegistry = function()
                    return { revision = 0, byID = {} }
                end,
            },
            FactionArchetypes = {},
            EntityRef = {},
            CoreSurvivorWorldAdapter = adapter(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Factions/FactionService/PNC_FactionService_State.lua")
        local faction = { id = "faction_hook", revision = 3 }
        PNC.Factions.Internal.touchFaction(faction)
        T.equal(faction.revision, 4, "faction revision")
        T.equal(calls[#calls][1], "faction", "faction hook domain")
        T.equal(calls[#calls][2], "faction_hook", "faction hook id")

        -- Community shared mutation choke point.
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                DeepCopy = function(value) return value end,
                GenerateID = function(kind) return kind .. "_generated" end,
                LogWarn = function() end,
            },
            Communities = { Internal = {} },
            CommunityConstants = {},
            CommunityTypes = {
                NewRegistry = function()
                    return {
                        revision = 0,
                        byID = {},
                        byFaction = {},
                        sitesByID = {},
                    }
                end,
            },
            CommunityMath = {
                Clamp = function(value, _, _, fallback)
                    return tonumber(value) or tonumber(fallback) or 0
                end,
            },
            FactionTypes = {},
            CoreSurvivorWorldAdapter = adapter(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Communities/CommunityService/PNC_CommunityService_Core.lua")
        local community = { id = "community_hook", revision = 8 }
        PNC.Communities.Internal.touchCommunity(community)
        T.equal(community.revision, 9, "community revision")
        T.equal(calls[#calls][1], "community", "community hook domain")
        T.equal(calls[#calls][2], "community_hook", "community hook id")

        -- Abstract group shared mutation choke point.
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                LogWarn = function() end,
            },
            Const = {},
            AbstractGroups = {},
            AbstractGroupManagerInternal = {},
            HoomansWorldView = {
                Touch = function(reason)
                    calls[#calls + 1] = { "legacy_group_touch", reason }
                end,
            },
            AbstractWorldTypes = {},
            DirectorConfig = {},
            AbstractLocations = {},
            CoreSurvivorWorldAdapter = adapter(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_Core.lua")
        local group = { id = "agroup_hook", revision = 2 }
        PNC.AbstractGroupManagerInternal.Touch(group, "group_test")
        T.equal(group.revision, 3, "group revision")
        T.equal(calls[#calls - 1][1], "group", "group hook domain")
        T.equal(calls[#calls - 1][2], "agroup_hook", "group hook id")
        T.equal(calls[#calls][1], "legacy_group_touch",
            "legacy extension view still receives temporary dirty marker")

        -- Location registration commits Core before inserting the PNC compatibility
        -- view, so a Core rejection cannot leave a new PNC-only generic location.
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                DeepCopy = function(value) return value end,
            },
            AbstractLocations = {},
            AbstractLocationManagerInternal = {
                Authority = function() return true end,
                Index = function() end,
                SiteLocationID = function() return nil end,
            },
            HoomansWorldView = {
                Registry = { locationsByID = {} },
                EnsureLoaded = function() return true end,
                Touch = function() end,
                Emit = function() end,
            },
            AbstractWorldTypes = {
                NormalizeLocation = function(spec)
                    return {
                        id = spec.id,
                        type = spec.type,
                        x = spec.x, y = spec.y, z = spec.z,
                    }
                end,
            },
            DirectorConfig = {},
            CoreSurvivorWorldAdapter = adapter(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_Registration.lua")
        local location, reason = PNC.AbstractLocations.Register({
            id = "aloc_hook",
            type = "BUILDING",
            x = 10, y = 20, z = 0,
        })
        T.truthy(location, reason)
        T.equal(calls[#calls][1], "location", "location hook domain")
        T.equal(calls[#calls][2], "aloc_hook", "location hook id")
        T.truthy(PNC.HoomansWorldView.Registry.locationsByID.aloc_hook,
            "PNC compatibility view receives accepted Core location")
    end)

    T.test("core_survivor_world_presentation_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"

        local world = assert(World.NewRegistry({ worldSeed = 8181 }))
        local actorRegistry = Actors.NewRegistry()

        local faction = assert(world:UpsertFaction({
            id = "faction:adapter",
            name = "Adapter Faction",
            archetypeID = "neutral",
        }))
        local community = assert(world:UpsertCommunity({
            id = "community:adapter",
            factionID = faction.id,
            name = "Adapter Camp",
            status = "active",
            home = { x = 100, y = 200, z = 0 },
        }))
        local actor = assert(actorRegistry:Create({
            actorId = "actor:adapter",
            identitySeed = "adapter",
            world = { position = { x = 100, y = 200, z = 0 } },
            providerLease = {
                provider = "PsychopatzCore",
                owner = "fixture:adapter",
                state = "abstract",
                acquiredAt = 0,
            },
            extensions = {
                ["PsychopatzCore.SurvivorWorld"] = {
                    factionID = faction.id,
                    groupID = "group:adapter",
                    role = "leader",
                },
            },
        }))
        local group = assert(world:UpsertGroup({
            id = "group:adapter",
            factionID = faction.id,
            homeCommunityID = community.id,
            groupType = "CARAVAN",
            leaderActorID = actor.actorId,
            memberActorIDs = { actor.actorId },
            location = { x = 100, y = 200, z = 0 },
        }))

        local body = {
            getX = function() return 321 end,
            getY = function() return 654 end,
            getZ = function() return 1 end,
        }

        PNC = {
            Registry = {
                GetLiveZombie = function(id)
                    if id == actor.actorId then return body end
                end,
            },
        }

        local Adapter = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/PNC_CoreSurvivorWorldPresentationAdapter.lua"
        )
        T.truthy(Adapter.Registered,
            Adapter.LastRegistrationReason or "position provider not registered")

        local entry = assert(World.Presentation.BuildActorEntry(
            world,
            actorRegistry:Get(actor.actorId),
            group,
            5
        ))
        T.equal(entry.position.x, 321,
            "Core projection ignored live Hoomans body X")
        T.equal(entry.position.y, 654,
            "Core projection ignored live Hoomans body Y")
        T.equal(entry.position.z, 1,
            "Core projection ignored live Hoomans body Z")
        T.equal(entry.positionSource, Adapter.PROVIDER_ID,
            "Core projection did not report Hoomans position provider")

        PNC.Registry.GetLiveZombie = function() return nil end
        local abstractEntry = assert(World.Presentation.BuildActorEntry(
            world,
            actorRegistry:Get(actor.actorId),
            group,
            5
        ))
        T.equal(abstractEntry.position.x, 100,
            "missing live body did not fall back to canonical group position")
        T.equal(abstractEntry.positionSource, "group",
            "abstract fallback source changed")
    end)

    T.test("definition_database", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local mem, StoreManager = T.installMemoryStorage()

        local indexContent = [[
        {"schemaVersion":2,"kind":"ProjectHoomans.DefinitionIndex","entries":[
        {"definitionType":"npc","fileName":"Example.txt","displayName":"Example"},
        {"definitionType":"starter","fileName":"Family.txt","displayName":"Family"}
        ]}
        ]]

        PNC = {}
        local Database = require "PNC/Core/Definitions/PNC_DefinitionDatabase"
        assert(StoreManager.saveLocalText("hoomans", Database.INDEX_PATH, indexContent))

        local npcEntries = Database.List("npc")
        local starterEntries = Database.List("starter")
        local index = Database.ReadIndex()

        T.equal(#npcEntries, 1,
            "definition index lists NPC entries without crashing")
        T.equal(npcEntries[1].fileName, "Example.txt",
            "definition index preserves the NPC filename")
        T.equal(#starterEntries, 1,
            "definition index lists starter entries independently")
        T.equal(#index.files, 1,
            "definition index exposes its derived NPC file list")
        T.equal(index.files[1], "Example.txt",
            "derived NPC file list contains the expected filename")

        T.truthy(Database.Delete('starter', 'Family.txt'), 'indexed preset can be deleted')
        T.equal(#Database.List('starter'), 0, 'deleted preset is absent from subsequent index reads')
        T.equal(#Database.List('npc'), 1, 'deleting a starter preset preserves other namespaces')
        local deletedPayload = StoreManager.loadLocalText("hoomans", Database.GetPath('starter', 'Family.txt'))
        T.truthy(deletedPayload and string.find(deletedPayload, 'DeletedDefinition', 1, true),
            'old payload is replaced by a non-loadable deletion marker')
        local before = StoreManager.loadLocalText("hoomans", Database.INDEX_PATH)
        T.falsy(Database.Delete('npc', '../outside.txt'), 'deletion rejects path traversal')
        T.falsy(Database.Delete('npc', 'Unindexed.txt'), 'deletion cannot target an unindexed file')
        T.equal(StoreManager.loadLocalText("hoomans", Database.INDEX_PATH), before,
            'rejected deletion cannot change index state')
    end)

    T.test("domain_repository_bootstrap", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do result[key] = copy(item) end
            return result
        end

        PNC = { Core = { DeepCopy = copy }, Const = { PERSISTENCE_VERSION = 6 } }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        local Store = require "PNC/Core/Persistence/PNC_Storage"
        T.equal(Store, PNC.Persistence.Storage, "persistence namespace shares the canonical storage object")
        T.equal(Store, PNC.Storage, "public storage mechanism is canonical")
        T.falsy(PNC.Persistence.SerializeRecord, "storage cannot load record policy")
        T.falsy(PNC.Conversation, "storage cannot load conversation")

        local Repository = require "PNC/Core/Inventory/PNC_InventoryRepository"
        local snapshot = { 2, "BASELINE_DELTA", 17, { seed = 123 }, {} }
        local record = { persistenceSourceVersion = 6, persistedInventory = snapshot }
        local hydrated = 0
        PNC.Inventory.EnsureRecordInventory = function(value)
            hydrated = hydrated + 1
            value.inventory = { revision = 17 }
        end
        PNC.Inventory.Serialize = function(value)
            return { "promoted", value.inventory.revision }
        end
        local payload = Repository.SerializeRecord(record)
        T.equal(payload[3], 17, "current deferred payload preserves inventory revision")
        T.equal(hydrated, 0, "saving current deferred payload avoids hydration")
        T.truthy(payload ~= snapshot, "deferred payload is copied at the save boundary")
        record.persistenceSourceVersion = 5
        payload = Repository.SerializeRecord(record)
        T.equal(hydrated, 1, "older envelope promotes through owning inventory codec")
        T.equal(payload[1], "promoted", "promotion uses the canonical codec")
        Repository.RestoreRecord(record, snapshot)
        T.falsy(record.inventory, "load leaves the inventory deferred")
        T.truthy(record.persistedInventory ~= snapshot, "restored snapshot owns its copy")
        T.equal(record.persistedInventory[3], 17, "restore preserves compact revision")
        T.equal(hydrated, 1, "restore does not hydrate the saved inventory")

        local MemoryRepository = require "PNC/Conversation/Memory/PNC_ConversationMemoryRepository"
        local Memory = PNC.Conversation.Memory
        local raw = { m = { d = 5, s = { 101, 2, 1 }, l = { 101, 2, 5, 2 } } }
        MemoryRepository.RestoreRecord(record, raw)
        T.equal(record.memory.s[1], 101, "repository restores short event codes")
        T.equal(record.memory.l[4], 2, "repository preserves durable event flags")
        local memoryPayload = MemoryRepository.SerializeRecord(record)
        T.equal(memoryPayload.v, 2, "repository retains the established memory schema")
        T.truthy(memoryPayload ~= record.memory, "event serializer returns an owned payload")
        T.falsy(package.loaded["PNC/Conversation/Memory/PNC_ConversationMemory_BackstoryContext"],
            "repository does not load contextual realization")
        T.falsy(package.loaded["PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Recorder"],
            "repository does not load interaction recording")
        T.falsy(package.loaded["PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Targets"],
            "repository does not load speaker/target resolution")
        T.falsy(package.loaded["PNC/Conversation/Memory/PNC_ConversationMemory_Gossip"],
            "repository does not load gossip selection/rendering")
        T.truthy(type(Memory.RegisterGossipTemplate) == "function",
            "partial definition loading keeps its declarative gossip registration seam")

        local full = require "PNC/Conversation/Memory/PNC_ConversationMemory"
        T.equal(full, Memory, "full facade extends the same memory owner")
        T.equal(full.Repository, MemoryRepository, "full facade retains the repository")
        T.truthy(type(full.RenderGossipPacket) == "function", "full gossip behavior is available")
        T.equal(PNC.ConvoEngine.ConversationMemoryProvider.Implementation, Memory,
            "semantic adapter binds the canonical memory table")
    end)

    T.test("door_interaction", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")

        local opened = false
        local synced = 0

        local function newList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local fromSquare
        local toSquare
        local doorLocked = false
        local doorBlockedByEngine = false
        local doorToggleRefuses = false
        local doorToggleCalls = 0
        local silentToggleCalls = 0
        local zombieOutside = false
        local doorRoom = { __class = "IsoRoom" }
        local door = {
            __class = "IsoDoor",
            IsOpen = function() return opened end,
            isOpen = function() return opened end,
            isLocked = function() return doorLocked end,
            isLockedByKey = function() return doorLocked end,
            isBarricaded = function() return doorBlockedByEngine end,
            getKeyId = function() return -1 end,
            setLocked = function(_, value) doorLocked = value end,
            setLockedByKey = function(_, value) doorLocked = value end,
            getOppositeSquare = function() return toSquare end,
            -- Engine predicate (IsoDoor.couldBeOpen): barricades and obstruction.
            couldBeOpen = function() return not doorBlockedByEngine end,
            -- The character-aware engine toggle is unusable for zombie bodies (it
            -- dereferences a null IsoPlayer), so the adapter must never call it.
            ToggleDoor = function()
                doorToggleCalls = doorToggleCalls + 1
                error("IsoDoor.ToggleDoor must not be used for an NPC body")
            end,
            getSquare = function() return fromSquare end,
            DirtySlice = function() end,
            -- Engine silent toggle: character independent, refuses a barricaded door.
            ToggleDoorSilent = function()
                silentToggleCalls = silentToggleCalls + 1
                if doorToggleRefuses then return end
                opened = not opened
            end,
            syncIsoObject = function() synced = synced + 1 end,
            getProperties = function()
                return {
                    has = function() return false end,
                    get = function() return nil end,
                }
            end,
        }

        fromSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getRoom = function() return doorRoom end,
            getDoorTo = function() return nil end,
            getObjects = function() return newList({ door }) end,
            InvalidateSpecialObjectPaths = function() end,
            RecalcProperties = function() end,
        }
        toSquare = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getRoom = function() return nil end,
            getDoorTo = function(_, other)
                if other == fromSquare then return door end
                return nil
            end,
            getObjects = function() return newList({}) end,
            InvalidateSpecialObjectPaths = function() end,
            RecalcProperties = function() end,
        }

        local cell = {
            getGridSquare = function(_, x)
                if x == 0 then return fromSquare end
                if x == 1 then return toSquare end
                return nil
            end,
        }

        instanceof = function(object, className)
            return object and object.__class == className
        end
        getCell = function() return cell end

        PNC = {
            Core = {
                Now = function() return 1000 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            PathService = {
                Internal = {
                    Core = {
                        Now = function() return 1000 end,
                        Distance = function(x1, y1, x2, y2)
                            local dx = x2 - x1
                            local dy = y2 - y1
                            return math.sqrt(dx * dx + dy * dy)
                        end,
                    },
                    SPECIAL_ACTION_COOLDOWN_MS = 500,
                    roundHalf = function(value)
                        if value > 0.25 then return 1 end
                        if value < -0.25 then return -1 end
                        return 0
                    end,
                    describeSquare = function(square)
                        return tostring(square:getX()) .. "," .. tostring(square:getY()) .. "," .. tostring(square:getZ())
                    end,
                    describePoint = function(x, y, z)
                        return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
                    end,
                    logMoveDebug = function() end,
                    logMoveWarning = function() end,
                },
            },
        }

        T.load(ROOT .. "PNC_TraversalQuery.lua")
        T.equal(PNC.TraversalQuery.GetPassageBetween(fromSquare, toSquare), door, "reverse-owned door lookup")

        T.load(ROOT .. "PNC_PathService/PNC_PathService_Interactions.lua")

        local zombie = {
            getX = function() return 0.75 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            getForwardDirection = function()
                return { getX = function() return 1 end, getY = function() return 0 end }
            end,
            isFacingObject = function() return true end,
            isCollidedWithDoor = function() return false end,
            playSound = function() end,
            -- Inside-side data used for the lock rule (IsoDoor.canBeOpenFromInside).
            isOutside = function() return zombieOutside end,
            getCurrentSquare = function() return fromSquare end,
            getInventory = function()
                return { haveThisKeyId = function() return nil end }
            end,
        }
        local lane = {
            blockedStepFromX = 0.75,
            blockedStepFromY = 0.5,
            blockedStepFromZ = 0,
            blockedStepToX = 1.05,
            blockedStepToY = 0.5,
            blockedStepToZ = 0,
        }

        local interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "door_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "blocked passage opens")
        T.equal(interaction, "door_open", "blocked passage interaction")
        T.equal(opened, true, "blocked door state")
        T.equal(synced, 1, "blocked door synchronized")

        opened = false
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "proactive_door_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "goal-directed passage probe opens nearby door")
        T.equal(interaction, "door_open", "proactive door interaction")
        T.equal(opened, true, "proactive door state")

        opened = false
        zombie.isCollidedWithDoor = function() return true end
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "collision_door_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "collision opens current-square door")
        T.equal(interaction, "door_open", "collision interaction")
        T.equal(opened, true, "collision door state")

        -- The live-body safety guard cancels vanilla movement with no lane object.
        -- The interaction resolver must recover the exact door from the same feeler,
        -- otherwise a corner-aligned door can be missed by directional probing.
        PNC.LiveBodyControl = {
            GetVanillaPassageAhead = function() return door, "door" end,
        }
        opened = false
        zombie.isCollidedWithDoor = function() return false end
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "feeler_door_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "feeler passage opens without blocked-lane metadata")
        T.equal(interaction, "door_open", "feeler passage interaction")
        T.equal(opened, true, "feeler-resolved door state")
        PNC.LiveBodyControl = nil

        -- The engine decides whether a character may open a door (IsoDoor.couldBeOpen /
        -- IsoDoor.ToggleDoor): barricades, the open-from-inside lock rule, obstruction
        -- and keys, plus the lock rule for a key holder or a character on the inside.
        opened = false
        doorBlockedByEngine = true
        silentToggleCalls = 0
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), false,
            "engine-refused door stays closed")
        T.equal(opened, false, "engine-refused door state")
        T.equal(silentToggleCalls, 0, "engine-refused door is not toggled")
        doorBlockedByEngine = false

        -- A locked door is refused for a body outside without a key, and the refusal
        -- backs off instead of hammering the door every tick.
        PNC.PathService.Internal.Core.Now = function() return 10000 end
        opened = false
        doorLocked = true
        zombieOutside = true
        silentToggleCalls = 0
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), false,
            "locked door is refused for a body outside")
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), false,
            "locked door keeps failing inside the backoff window")
        T.equal(silentToggleCalls, 0, "refused door is not toggled")

        -- The same locked door opens for the NPC standing inside, exactly like the
        -- player's first open used to, and that open clears the lock for good.
        PNC.PathService.Internal.Core.Now = function() return 20000 end
        opened = false
        zombieOutside = false
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), true,
            "NPC inside opens the locked door without the player")
        T.equal(opened, true, "locked door state after the NPC opened it")
        T.equal(doorLocked, false, "NPC open clears the lock like a player open")
        zombie.isCollidedWithDoor = function() return false end
        local windowOpened = false
        local window = {
            __class = "IsoWindow",
            getSquare = function() return fromSquare end,
            IsOpen = function() return windowOpened end,
            isSmashed = function() return false end,
            isPermaLocked = function() return false end,
            ToggleWindow = function() windowOpened = true end,
            syncIsoObject = function() synced = synced + 1 end,
            canClimbThrough = function() return windowOpened end,
            getOppositeSquare = function() return toSquare end,
        }
        fromSquare.getObjects = function() return newList({ window }) end
        toSquare.getDoorTo = function() return nil end
        toSquare.getWindowTo = function(_, other)
            if other == fromSquare then return window end
            return nil
        end
        PNC.PathService.Internal.isSquareWalkable = function() return true end
        PNC.PathService.Internal.beginTraversalAction = function(
            _,
            _,
            activeLane,
            spec
        )
            activeLane.testTraversalSpec = spec
            return true
        end
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "proactive_window_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "goal-directed passage probe opens nearby window")
        T.equal(interaction, "window_climb", "opened window transfers directly to traversal")
        T.equal(windowOpened, true, "proactive window state")
        T.equal(lane.testTraversalSpec.kind, "window_climb",
            "opened window did not acquire scripted traversal")

        -- IsoWindow:getOppositeSquare() is fixed to the object's storage side, not
        -- relative to the actor. Approaching the same window from its opposite side
        -- must therefore land on object:getSquare(), never back on the actor's tile.
        windowOpened = true
        zombie.getX = function() return 1.25 end
        zombie.getForwardDirection = function()
            return { getX = function() return -1 end, getY = function() return 0 end }
        end
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "reverse_window_test" }, lane, -1.5, 0.5, 0
        )
        T.equal(interacted, true, "reverse-side window traversal starts")
        T.equal(interaction, "window_climb", "reverse-side window action")
        T.equal(lane.testTraversalSpec.toX, 0.5,
            "reverse-side window selected the actor's own square")
        zombie.getX = function() return 0.75 end
        zombie.getForwardDirection = function()
            return { getX = function() return 1 end, getY = function() return 0 end }
        end

        local windowSmashed = false
        windowOpened = false
        window.isPermaLocked = function() return true end
        window.isSmashed = function() return windowSmashed end
        window.smashWindow = function() windowSmashed = true end
        lane = {}
        interacted, interaction = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "window_break_test" }, lane, 2.5, 0.5, 0
        )
        T.equal(interacted, true, "locked window begins breach")
        T.equal(interaction, "window_smash", "locked window breach mode")
        T.equal(lane.testTraversalSpec.anim, "PNC_WindowSmash",
            "window breach animation")
        T.equal(lane.testTraversalSpec.obstacle, window,
            "window breach retains obstacle")
        T.equal(
            PNC.PathService.Internal.smashWindowForNPC(zombie, window),
            true,
            "window breach applies breakage"
        )
        T.equal(windowSmashed, true, "window glass was broken")

        -- A merely adjacent window must not steal a failed native route by rotating
        -- the NPC toward itself. Bandits only acts on the collision-facing object.
        windowOpened = true
        window.isPermaLocked = function() return false end
        window.isSmashed = function() return false end
        fromSquare.getWindowTo = function() return nil end
        toSquare.getWindowTo = function() return nil end
        zombie.isFacingObject = function() return false end
        zombie.faceThisObject = function()
            error("unrelated window should not take facing ownership")
        end
        lane = {}
        interacted = PNC.PathService.Internal.tryDoorOrWindowInteraction(
            zombie, { id = "side_window_reject_test" }, lane, 0.75, 2.5, 0
        )
        T.equal(interacted, false, "non-facing adjacent window was selected")
        -- The Lua layer defers to the engine predicate (IsoDoor.couldBeOpen) instead of
        -- re-deriving obstruction rules, so a door the predicate allows still opens even
        -- when its square reports isObstructed().
        opened = false
        door.isObstructed = function() return true end
        doorBlockedByEngine = false
        PNC.PathService.Internal.Core.Now = function() return 40000 end
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), true,
            "door whose square reports isObstructed still opens when the engine allows it")
        T.equal(opened, true, "obstructed-square door state")
        door.isObstructed = nil

        -- Indexing a member the engine does not expose may raise instead of returning
        -- nil. The passage compatibility probe must treat that as "method unavailable"
        -- rather than breaking door opening.
        opened = false
        local raisingDoor = setmetatable({}, {
            __index = function(_, key)
                if key == "__class" then return "IsoDoor" end
                if key == "IsOpen" or key == "isOpen" then
                    return function() return opened end
                end
                if key == "isLocked" then return function() return false end end
                if key == "getSquare" then return function() return fromSquare end end
                if key == "DirtySlice" or key == "syncIsoObject" then
                    return function() end
                end
                if key == "ToggleDoorSilent" then
                    return function() opened = not opened end
                end
                if key == "getProperties" then
                    return function()
                        return {
                            has = function() return false end,
                            get = function() return nil end,
                        }
                    end
                end
                error("attempt to index unknown member " .. tostring(key))
            end,
        })
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, raisingDoor), true,
            "unexposed member lookup does not break door opening")
        T.equal(opened, true, "raising-member door state")

        -- Every door goes through the character-independent silent toggle: the
        -- character-aware IsoDoor.ToggleDoor raises for a zombie body (null IsoPlayer),
        -- so the adapter must never call it, multi-tile door or not.
        opened = false
        doorToggleCalls = 0
        PNC.PathService.Internal.Core.Now = function() return 50000 end
        IsoDoor = {
            getDoubleDoorIndex = function() return 0 end,
            getGarageDoorIndex = function() return -1 end,
        }
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, door), true,
            "double door opens for an NPC")
        T.equal(opened, true, "double door state")
        T.equal(doorToggleCalls, 0, "character toggle is never used for an NPC body")
        IsoDoor = nil

        -- A raising engine toggle must be contained: the pass continues, the failure is
        -- reported once, and the door backs off instead of dumping a stack trace every
        -- tick.
        opened = false
        doorToggleRefuses = false
        local raisingToggleDoor = {
            __class = "IsoDoor",
            IsOpen = function() return opened end,
            isOpen = function() return opened end,
            isLocked = function() return false end,
            couldBeOpen = function() return true end,
            getSquare = function() return fromSquare end,
            ToggleDoor = function()
                doorToggleCalls = doorToggleCalls + 1
                error("character toggle must not be used")
            end,
            ToggleDoorSilent = function()
                error("engine door toggle failure")
            end,
        }
        doorToggleCalls = 0
        PNC.PathService.Internal.Core.Now = function() return 60000 end
        T.equal(PNC.PathService.Internal.openDoorForNPC(zombie, raisingToggleDoor), false,
            "raising engine toggle reports failure")
        T.equal(opened, false, "raising engine toggle leaves the door closed")
        T.equal(doorToggleCalls, 0, "raising case still avoids the character toggle")
    end)
end)

return T.finish("presence_body.presence_body_bravo")
