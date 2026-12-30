--[[
    PNC Networking
    Public facade and shared networking state.

    Feature modules register their existing public functions on PNC.Network so
    callers keep a stable API while networking responsibilities remain isolated.
]]

PNC = PNC or {}
PNC.Network = PNC.Network or {}
PNC.Network.ClientState = PNC.Network.ClientState or {
    snapshots = {},
    managedBodyOnlineIDs = {},
    managedBodyOnlineIDsReady = false,
    characterPayloads = {},
    debugRoster = {},
    debugAuthorized = false,
    uniqueNPCDebug = nil,
    uniqueNPCDebugAuthorized = false,
    uniqueNPCDebugReason = nil,
    lastUniqueNPCDebugRequestAt = 0,
    lastUniqueNPCDebugReceiveAt = 0,
    uniqueNPCTestSpawn = nil,
    relationshipDebug = nil,
    relationshipDebugAuthorized = false,
    npcKnowledge = {},
    npcPresentations = {},
    semanticCognition = {},
    pendingSemanticCognition = {},
    lastSemanticCognitionRequestAt = {},
    lastSemanticCognitionReceiveAt = 0,
    lastSemanticCognitionFailure = nil,
    conversationRelationshipDiagnostics = {},
    conversationDiary = {},
    conversationDiaryRevisions = {},
    conversationDiaryRevision = 0,
    lastConversationDeltas = {},
    llmToolResults = {},
    llmToolResultOrder = {},
    playerEmoteInteractionResults = {},
    playerEmoteInteractionResultOrder = {},
    -- Per command+scope record of the last payload-budget refusal, so a UI can
    -- report a sync failure instead of rendering empty data.
    payloadSync = {},
    playerContext = nil,
    rosterRevision = 0,
    rosterEntryRevisions = {},
    domainRevisions = {},
    lastRepairRequestAt = {},
    repairRequestsSent = 0,
    revisionGapsDetected = 0,
    unsupportedDeltas = 0,
    bootstrapState = "idle",
    knowledgeDebug = nil,
    knowledgeDebugAuthorized = false,
    worldKnowledgeDebug = nil,
    worldKnowledgeDebugAuthorized = false,
    worldKnowledgeDebugReason = nil,
    lastWorldKnowledgeDebugRequestAt = 0,
    lastWorldKnowledgeDebugReceiveAt = 0,
    factionDebug = nil,
    factionDebugAuthorized = false,
    factionMembers = nil,
    factionMembersReason = nil,
    communityDebug = nil,
    communityDebugAuthorized = false,
    needsDebug = nil,
    needsDebugAuthorized = false,
    directorDebug = nil,
    directorDebugAuthorized = false,
    colonyManagement = nil,
    colonyManagementRevision = 0,
    colonyJournal = {
        rows = {}, cursor = 0, latestSequence = 0, rowSequences = {},
    },
    colonyJournalRevision = 0,
    worldDiscovery = nil,
    zombiePursuitDirectives = {},
    stealthDiscovery = nil,
}
if PNC.Network.ClientState.managedBodyOnlineIDs == nil then
    PNC.Network.ClientState.managedBodyOnlineIDs = {}
end
if PNC.Network.ClientState.managedBodyOnlineIDsReady == nil then
    PNC.Network.ClientState.managedBodyOnlineIDsReady = false
end
PNC.Network.ServerState = PNC.Network.ServerState or {
    interests = {},
    rosterDeltas = {},
    staminaDeltas = {},
    hasStaminaDeltas = false,
    rosterRevision = 0,
    fullSyncSerial = 0,
    lastInterestRefreshAt = 0,
    lastRosterFlushAt = 0,
}
if PNC.Network.ClientState.communityDebugAuthorized == nil then
    PNC.Network.ClientState.communityDebugAuthorized = false
end
if PNC.Network.ClientState.colonyManagementRevision == nil then
    PNC.Network.ClientState.colonyManagementRevision = 0
end
if PNC.Network.ClientState.directorDebugAuthorized == nil then
    PNC.Network.ClientState.directorDebugAuthorized = false
end
if PNC.Network.ClientState.zombiePursuitDirectives == nil then
    PNC.Network.ClientState.zombiePursuitDirectives = {}
end
if PNC.Network.ClientState.domainRevisions == nil then
    PNC.Network.ClientState.domainRevisions = {}
end
if PNC.Network.ClientState.lastRepairRequestAt == nil then
    PNC.Network.ClientState.lastRepairRequestAt = {}
end
if PNC.Network.ClientState.repairRequestsSent == nil then
    PNC.Network.ClientState.repairRequestsSent = 0
end
if PNC.Network.ClientState.revisionGapsDetected == nil then
    PNC.Network.ClientState.revisionGapsDetected = 0
end
if PNC.Network.ClientState.unsupportedDeltas == nil then
    PNC.Network.ClientState.unsupportedDeltas = 0
end
PNC.Network.Internal = PNC.Network.Internal or {}

local Network = PNC.Network
local ServerState = Network.ServerState

local function resolveTransport()
    if PsychopatzCore and PsychopatzCore.Transport then
        return PsychopatzCore.Transport
    end
    local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
    if ok and type(mod) == "table" then return mod end
    return nil
end

function Network.CanSendToAuthority(command, moduleId)
    local transport = resolveTransport()
    if not transport or type(transport.CanSendToAuthority) ~= "function" then
        return false
    end
    local modId = tostring(moduleId or (PNC.Const and PNC.Const.MODULE) or "ProjectHoomans")
    return transport.CanSendToAuthority(modId, command) == true
end

function Network.SendToAuthority(command, payload, player, opts)
    local transport = resolveTransport()
    if not transport or type(transport.SendToAuthority) ~= "function" then
        return false, "client_transport_unavailable"
    end
    local modId = tostring((type(opts) == "table" and opts.moduleId)
        or (PNC.Const and PNC.Const.MODULE) or "ProjectHoomans")
    return transport.SendToAuthority(modId, command, payload or {}, player, opts)
end

-- Deprecated compatibility hook. Roster online IDs are hints, never client
-- body identity. Canonical MultiplayerBodyBinding owns managed admission.
function Network.RefreshClientBodyIdentityIndex()
    Network.ClientState.managedBodyOnlineIDs = {}
    Network.ClientState.managedBodyOnlineIDsReady = true
    return Network.ClientState.managedBodyOnlineIDs
end

function Network.ResetServerState()
    if Network.ResetPortraitReplication then Network.ResetPortraitReplication() end
    ServerState.interests = {}
    ServerState.rosterDeltas = {}
    ServerState.hasRosterDeltas = false
    ServerState.staminaDeltas = {}
    ServerState.hasStaminaDeltas = false
    ServerState.rosterRevision = 0
    ServerState.lastInterestRefreshAt = 0
    ServerState.lastRosterFlushAt = 0
end

require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots"
require "PNC/Core/Networking/PNC_Network_Server"
require "PNC/Core/Networking/PNC_Network_CombatEvents"
