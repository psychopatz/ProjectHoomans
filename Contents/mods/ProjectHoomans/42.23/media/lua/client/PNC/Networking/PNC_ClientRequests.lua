-- Client request composition hub.
--
-- Public PNC.Client request methods live in role-based spokes. This file is
-- intentionally limited to namespace setup and explicit load order so the
-- earlier entry path remains stable for Project Zomboid and existing callers.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

require "PNC/Networking/ClientRequests/PNC_ClientRequests_Internal"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_Bootstrap"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_World"
do -- [folded from PNC_ClientRequests_Knowledge]
-- NPC presentation and player-knowledge request transport.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Internal = Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

function Client.RequestNPCKnowledge(npcID)
    npcID = tostring(npcID or "")
    if npcID == "" then return false, "invalid_npc_id" end
    local player = Internal.GetPlayer()
    ClientState.lastNPCKnowledgeRequestAt = Core.Now()
    ClientState.npcPresentations = ClientState.npcPresentations or {}
    local existing = ClientState.npcPresentations[npcID]
    local args = type(existing) == "table"
        and Core.DeepCopy(existing) or {
            npcID = npcID,
            state = "unknown",
            canAskName = true,
        }
    args.npcID = npcID
    args.requestID = Internal.RequestID("presentation")
    if args.state ~= "known" then
        args.state = "unknown"
        if args.canAskName == nil then args.canAskName = true end
    end
    args.requestState = "loading"
    args.knowledgePending = true
    ClientState.npcPresentations[npcID] = args
    return Internal.DispatchIdentity(player,
        Const.CMD_NPC_PRESENTATION_REQUEST,
        { npcID = npcID, requestID = args.requestID },
        "HandlePresentation")
end

-- Requests only the fact needed for a current conversation turn. This keeps
-- private NPC memory out of broad client snapshots and lets the local parser
-- remain responsive while a projection arrives for the next turn.
function Client.RequestKnownNPCKnowledge()
    return Client.RequestPlayerBootstrap()
end

function Client.RequestNPCKnowledgeTopic(npcID, topicID, options)
    npcID = tostring(npcID or "")
    topicID = tostring(topicID or "")
    if npcID == "" or topicID == "" then
        return false, "invalid_knowledge_topic"
    end
    local player = Internal.GetPlayer()
    options = type(options) == "table" and options or {}
    local args = {
        requestID = Internal.RequestID("disclosure"),
        npcID = npcID,
        topicID = topicID,
        conversationToken = options.conversationToken or options.token,
        origin = options.origin,
        preferenceItemType = options.preferenceItemType,
        responsePoolID = options.responsePoolID,
    }
    ClientState.pendingDisclosure = ClientState.pendingDisclosure or {}
    ClientState.pendingDisclosure[npcID] = args.requestID
    local accepted, reason = Internal.DispatchIdentity(player,
        Const.CMD_KNOWLEDGE_DISCLOSURE_REQUEST, args, "HandleDisclosure")
    if accepted ~= true then ClientState.pendingDisclosure[npcID] = nil end
    return accepted, reason, args.requestID
end
end
require "PNC/Networking/ClientRequests/PNC_ClientRequests_Identity"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_SemanticCognition"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_Semantic"
do -- [folded from PNC_ClientRequests_Debug]
-- Debug authorization, roster, and unique-NPC request transport.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

function Client.CanUseDebug()
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local coreDebug = PsychopatzCore and PsychopatzCore.Debug
    if not coreDebug or type(coreDebug.CanUse) ~= "function" then
        local ok, loaded = pcall(require, "PsychopatzCore/Debug/PsychopatzDebug")
        if ok then coreDebug = loaded end
    end
    return coreDebug and coreDebug.CanUse
        and coreDebug.CanUse(player) == true or false
end

function Client.RequestDebugRoster(forceAudit)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local diagnostics = {}
    if not Client.CanUseDebug() then
        ClientState.debugAuthorized = false
        ClientState.debugRoster = {}
        return false
    end
    ClientState.lastDebugRosterRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_DEBUG_ROSTER_REQUEST) then
            transport.SendToAuthority(Const.MODULE,
                Const.CMD_DEBUG_ROSTER_REQUEST,
                { audit = forceAudit == true }, player)
            return true
        end
        return false
    end
    if PNC.BodyLifecycle and PNC.BodyLifecycle.AuditLoadedBodies then
        -- The monitor is also available in single-player, where there may be
        -- no remote server request to drive corpse cleanup. The audit owns its
        -- own throttling, so ordinary refreshes safely keep markers current.
        PNC.BodyLifecycle.AuditLoadedBodies(Core.Now(), forceAudit == true)
    end
    if PNC.BodyLifecycle and PNC.BodyLifecycle.BuildDebugRoster then
        diagnostics = PNC.BodyLifecycle.BuildDebugRoster()
    end
    ClientState.debugRoster = diagnostics
    ClientState.debugAuthorized = true
    ClientState.debugAudit = PNC.BodyLifecycle and PNC.BodyLifecycle.LastAudit or {}
    ClientState.lastDebugRosterReceiveAt = Core.Now()
    return true
end

function Client.RequestUniqueNPCDebug()
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not Client.CanUseDebug() then
        ClientState.uniqueNPCDebugAuthorized = false
        ClientState.uniqueNPCDebug = nil
        ClientState.uniqueNPCDebugReason = "not_authorized"
        return false
    end
    ClientState.lastUniqueNPCDebugRequestAt = Core.Now()
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if player and transport and transport.CanSendToAuthority(Const.MODULE, Const.CMD_UNIQUE_NPC_DEBUG_REQUEST) then
            transport.SendToAuthority(
                Const.MODULE,
                Const.CMD_UNIQUE_NPC_DEBUG_REQUEST,
                {},
                player
            )
            return true
        end
        return false
    end
    if PNC.UniqueNPCRegistry
        and PNC.UniqueNPCRegistry.BuildDebugSnapshot
    then
        local snapshot, reason = PNC.UniqueNPCRegistry.BuildDebugSnapshot()
        ClientState.uniqueNPCDebugAuthorized = snapshot ~= nil
        ClientState.uniqueNPCDebug = snapshot
        ClientState.uniqueNPCDebugReason = reason
        ClientState.lastUniqueNPCDebugReceiveAt = Core.Now()
        return snapshot ~= nil
    end
    ClientState.uniqueNPCDebugAuthorized = false
    ClientState.uniqueNPCDebug = nil
    ClientState.uniqueNPCDebugReason = "unique_registry_unavailable"
    return false
end
end
require "PNC/Networking/ClientRequests/PNC_ClientRequests_DebugSocial"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_DebugServices"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_Colony"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_ColonyActions"
do -- [folded from PNC_ClientRequests_ColonyStorage]
-- Colony storage transfer, rename, and faction request transport.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Internal = Client.Internal
local Core = PNC.Core
local Const = PNC.Const
local ClientState = PNC.Network.ClientState

function Client.DepositPlayerItemsToColony(itemIDs, storageId)
    return Client.RequestColonyAction("storage_player_deposit", {
        itemIDs = itemIDs,
        storageId = storageId,
    })
end

function Client.TransferPlayerStorage(options)
    options = type(options) == "table" and options or {}
    if options.direction == "player_to_storage" then
        return Client.RequestColonyAction("storage_player_deposit", options)
    end
    if options.direction == "storage_to_player" then
        return Client.RequestColonyAction("storage_player_withdraw", options)
    end
    return false, "invalid_direction"
end

function Client.DepositNPCItemToColony(npcId, itemID, quantity, revision, storageId)
    return Client.RequestColonyAction("storage_npc_deposit", {
        npcId = npcId,
        itemID = itemID,
        quantity = quantity,
        inventoryRevision = revision,
        storageId = storageId,
    })
end

function Client.DepositAllNPCItemsToColony(npcId, storageId)
    return Client.RequestColonyAction("storage_npc_deposit_all", {
        npcId = npcId,
        storageId = storageId,
    })
end

function Client.RenameColony(communityID, name)
    local player = Internal.GetPlayer()
    local args = {
        action = "rename",
        communityID = tostring(communityID or ""),
        name = tostring(name or ""),
    }
    if args.communityID == "" then return false, "invalid_community" end
    if Core.IsClientOnly and Core.IsClientOnly() then
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        if not player or not transport or not transport.CanSendToAuthority(Const.MODULE, Const.CMD_COLONY_MANAGEMENT_ACTION) then
            return false, "player_unavailable"
        end
        transport.SendToAuthority(
            Const.MODULE,
            Const.CMD_COLONY_MANAGEMENT_ACTION,
            args,
            player
        )
        return true
    end
    if not PNC.ColonyManagement
        or not PNC.ColonyManagement.RenameForPlayer
    then
        return false, "colony_management_unavailable"
    end
    local snapshot, result = PNC.ColonyManagement.RenameForPlayer(
        player,
        args
    )
    snapshot.actionResult = result
    ClientState.colonyManagement = snapshot
    ClientState.colonyManagementRevision =
        (tonumber(ClientState.colonyManagementRevision) or 0) + 1
    ClientState.lastColonyManagementReceiveAt = Core.Now()
    return result and result.ok == true, result and result.reason
end

function Client.RenameFaction(name)
    return Client.RequestColonyAction("faction_rename", {
        name = tostring(name or ""),
    })
end

function Client.DismissFactionNamePrompt()
    return Client.RequestColonyAction("faction_name_dismiss", {})
end

function Client.SetFactionBanner(banner)
    return Client.RequestColonyAction("faction_banner", {
        banner = type(banner) == "table" and Core.DeepCopy(banner) or banner,
    })
end
end
require "PNC/Networking/ClientRequests/PNC_ClientRequests_Character"
require "PNC/Networking/ClientRequests/PNC_ClientRequests_InitialStateTick"

return PNC.Client
