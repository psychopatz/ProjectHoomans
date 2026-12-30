--[[
    PNC Client
    Loads focused command modules and owns top-level client event wiring.
]]

PNC = PNC or {}
PNC.Client = PNC.Client or {}

local Client = PNC.Client
local Const = PNC.Const
local ClientState = PNC.Network.ClientState

local function isWorldReady()
    return (not isIngameState) or isIngameState()
end

Client.IsWorldReady = isWorldReady

require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter"
require "PNC/Networking/PNC_ClientCombatCommands"
require "PNC/Networking/PNC_ClientRequests"
require "PNC/Networking/PNC_ClientRosterCommands"
require "PNC/Networking/PNC_ClientInventoryCommands"
require "PNC/Networking/PNC_ClientActions"
require "PNC/Networking/PNC_ClientZombieAggroCommands"
require "PNC/Networking/PNC_ClientStealthDiscovery"

local function onFillWorldObjectContextMenu(playerNum, context, worldobjects, test)
    local square
    if not isWorldReady() then
        return
    end
    if test then
        return
    end

    square = PNC.NPCSelection and PNC.NPCSelection.GetWorldSquare and PNC.NPCSelection.GetWorldSquare(worldobjects) or nil
    if square and Client.CanUseDebug and Client.CanUseDebug() == true then
        if PNC.DebugSpawnMenu and PNC.DebugSpawnMenu.Add then
            PNC.DebugSpawnMenu.Add(context, square)
        end
    end
    if PNC.ContextHub and PNC.ContextHub.BuildWorldContext then
        PNC.ContextHub.BuildWorldContext(playerNum, context, worldobjects, test)
    end
    if PNC.SinkCompanionContext
        and PNC.SinkCompanionContext.BuildWorldContext
    then
        PNC.SinkCompanionContext.BuildWorldContext(
            playerNum, context, worldobjects, test)
    end
end

local function onServerCommand(module, command, args)
    if module ~= Const.MODULE then return end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.safeBoundary) == "function" then
        util.safeBoundary(
            "PNC.Client.OnServerCommand:" .. tostring(command or ""),
            Client.HandleServerCommand,
            command,
            args or {}
        )
    else
        Client.HandleServerCommand(command, args or {})
    end
end

local function onResetLua()
    ClientState.snapshots = {}
    ClientState.managedBodyOnlineIDs = {}
    ClientState.managedBodyOnlineIDsReady = false
    ClientState.npcKnowledge = {}
    ClientState.npcPresentations = {}
    if PNC.ConvoEngine
        and PNC.ConvoEngine.CognitionClient
        and PNC.ConvoEngine.CognitionClient.Reset
    then
        PNC.ConvoEngine.CognitionClient.Reset()
    else
        ClientState.semanticCognition = {}
        ClientState.pendingSemanticCognition = {}
        ClientState.lastSemanticCognitionRequestAt = {}
        ClientState.lastSemanticCognitionReceiveAt = 0
        ClientState.lastSemanticCognitionFailure = nil
    end
    ClientState.playerContext = nil
    ClientState.bootstrapState = "idle"
    ClientState.rosterRevision = 0
    ClientState.pendingRosterRevision = nil
    ClientState.pendingRosterExpectedChunks = nil
    ClientState.pendingRosterExpectedTotal = nil
    ClientState.pendingRosterSyncID = nil
    ClientState.pendingRosterPortraitProtocol = nil
    ClientState.latestRosterRequestID = nil
    if Client.ResetRosterPortraits then Client.ResetRosterPortraits() end
    ClientState.pendingRosterChunks = nil
    ClientState.pendingRosterChunkRecords = nil
    ClientState.pendingRosterReceivedTotal = nil
    ClientState.activeBootstrapRequestID = nil
    ClientState.completedBootstrapRequestID = nil
    ClientState.pendingBootstrap = nil
    if Client.ResetZombiePursuitDirectives then
        Client.ResetZombiePursuitDirectives()
    else
        ClientState.zombiePursuitDirectives = {}
    end
    if Client.ResetStealthDiscovery then
        Client.ResetStealthDiscovery()
    else
        ClientState.stealthDiscovery = nil
    end
    ClientState.rosterEntryRevisions = {}
    ClientState.bootstrapKnowledgeRevision = nil
    ClientState.lastBootstrapRequestAt = nil
    ClientState.bootstrapRetryAttempt = nil
    ClientState.bootstrapReason = nil
    if PNC.KnowledgeInterest and PNC.KnowledgeInterest.Reset then
        PNC.KnowledgeInterest.Reset()
    end
    ClientState.pendingDisclosure = {}
    ClientState.characterPayloads = {}
    ClientState.pendingCharacterInventoryRequest = nil
    ClientState.debugRoster = {}
    ClientState.debugAuthorized = false
    ClientState.uniqueNPCDebug = nil
    ClientState.uniqueNPCDebugAuthorized = false
    ClientState.uniqueNPCDebugReason = nil
    ClientState.lastUniqueNPCDebugRequestAt = 0
    ClientState.lastUniqueNPCDebugReceiveAt = 0
    ClientState.uniqueNPCTestSpawn = nil
    ClientState.relationshipDebug = nil
    ClientState.relationshipDebugAuthorized = false
    ClientState.relationshipDebugReason = nil
    ClientState.conversationRelationships = {}
    ClientState.conversationRelationshipDiagnostics = {}
    ClientState.conversationHistory = {}
    ClientState.conversationDiary = {}
    ClientState.conversationDiaryRevisions = {}
    ClientState.conversationDiaryRevision = 0
    ClientState.lastConversationDelta = nil
    ClientState.lastConversationDeltas = {}
    if PNC.NameplateRelationshipFeedback
        and PNC.NameplateRelationshipFeedback.Reset
    then
        PNC.NameplateRelationshipFeedback.Reset()
    end
    if PNC.NameplateToolFeedback
        and PNC.NameplateToolFeedback.Reset
    then
        PNC.NameplateToolFeedback.Reset()
    end
    if PNC.Conversation
        and PNC.Conversation.Relationship
        and PNC.Conversation.Relationship.ResetPresentationCache
    then
        PNC.Conversation.Relationship.ResetPresentationCache()
    end
    ClientState.llmToolResults = {}
    ClientState.llmToolResultOrder = {}
    ClientState.llmReactionCapabilities = {}
    ClientState.playerEmoteInteractionResults = {}
    ClientState.playerEmoteInteractionResultOrder = {}
    ClientState.socialGreetingResults = {}
    ClientState.socialGreetingResultOrder = {}
    local context = PNC.PBrainZ and PNC.PBrainZ.Context
    if context and context.ResetTransientState then
        context.ResetTransientState()
    end
    ClientState.factionDebug = nil
    ClientState.factionDebugAuthorized = false
    ClientState.factionDebugReason = nil
    ClientState.inventoryResult = nil
    ClientState.inventoryRequestSerial = 0
    ClientState.semanticInventoryQueryResults = {}
    ClientState.semanticInventoryQueryResultOrder = {}
    ClientState.semanticTaskResults = {}
    ClientState.semanticTaskResultOrder = {}
    ClientState.semanticTaskOutcomes = {}
    ClientState.needsDebug = nil
    ClientState.needsDebugAuthorized = false
    ClientState.needsDebugReason = nil
    ClientState.directorDebug = nil
    ClientState.directorDebugAuthorized = false
    ClientState.directorDebugReason = nil
    ClientState.semanticSocialDebug = nil
    ClientState.semanticSocialDebugAuthorized = false
    ClientState.semanticSocialDebugReason = nil
    ClientState.lastSemanticSocialDebugRequestAt = 0
    ClientState.lastSemanticSocialDebugReceiveAt = 0
    ClientState.colonyManagement = nil
    ClientState.colonyManagementRevision = 0
    ClientState.colonyBase = nil
    ClientState.colonyBaseRevision = 0
    ClientState.lastColonyBaseReceiveAt = nil
    ClientState.payloadSync = {}
    ClientState.payloadSyncCount = 0
    ClientState.pendingChunks = {}
    ClientState.colonyJournal = {
        rows = {}, cursor = 0, latestSequence = 0, rowSequences = {},
    }
    ClientState.colonyJournalRevision = 0
    ClientState.worldDiscovery = nil
    ClientState.scavengeSessions = {}
    ClientState.activeScavengeSessionId = nil
    ClientState.lastScavengeFailure = nil
    if PNC.ScavengeController and PNC.ScavengeController.Reset then
        PNC.ScavengeController.Reset()
    end
    if PNC.ScavengeNotifications and PNC.ScavengeNotifications.Reset then
        PNC.ScavengeNotifications.Reset()
    end
    ClientState.lastWorldDiscoveryRequestAt = nil
    Client.BiteReplicas = {}
    Client.ZombieReactionReplicas = {}
    if PNC.PlayerReaction and PNC.PlayerReaction.Reset then
        PNC.PlayerReaction.Reset()
    end
    if PNC.ClientFirearmEffects and PNC.ClientFirearmEffects.Reset then
        PNC.ClientFirearmEffects.Reset()
    end
end

if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(onServerCommand)
end
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(Client.RequestFullSync)
end
if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(Client.RequestFullSync)
end
if Events and Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
end
if Events and Events.OnResetLua then
    Events.OnResetLua.Add(onResetLua)
end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(onResetLua)
end
local _clientTickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
if not _clientTickBus then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
    _clientTickBus = (PsychopatzCore and PsychopatzCore.TickBus)
        or (ok and type(mod) == "table" and mod.TickBus) or nil
end
if _clientTickBus and type(_clientTickBus.Subscribe) == "function" then
    _clientTickBus.Subscribe("pnc.client_combat_replicas", Client.PumpCombatReplicas, { priority = 40 })
end
