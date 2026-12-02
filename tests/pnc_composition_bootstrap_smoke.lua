local T = require "tests/support/test"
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
T.equal(sharedCalls[#sharedCalls], "PNC/Semantics/PNC_CoreSemanticPack",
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
    "PNC/Core/Persistence/PNC_ModDataStore"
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
    "PNC/Semantics/PNC_SemanticGiftLifecycle",
    "PNC/Semantics/PNC_SemanticGiftContext",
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
T.finish("pnc_composition_bootstrap_smoke")

T.finish("pnc_composition_bootstrap_smoke")
