-- Inbound command router hub. Providers load before domain registrations.
PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Registry"
do -- [folded from PNC_ClientCommandRouter_Diagnostics]
local Internal = PNC.Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

Internal.RegisterServerCommand(Const.CMD_DEBUG_ROSTER, function(args)
    ClientState.debugAuthorized = args.authorized == true
    ClientState.debugRoster = args.diagnostics or {}
    ClientState.debugAudit = args.audit or {}
    ClientState.lastDebugRosterReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_UNIQUE_NPC_DEBUG, function(args)
    ClientState.uniqueNPCDebugAuthorized = args.authorized == true
    ClientState.uniqueNPCDebug = args.snapshot
    ClientState.uniqueNPCDebugReason = args.reason
    ClientState.lastUniqueNPCDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_UNIQUE_NPC_TEST_SPAWN, function(args)
    ClientState.uniqueNPCTestSpawn = {
        success = args.success == true,
        runtime = args.runtime,
        reason = args.reason,
        at = Core.Now(),
    }
end)

Internal.RegisterServerCommand(Const.CMD_RELATIONSHIP_DEBUG, function(args)
    ClientState.relationshipDebugAuthorized = args.authorized == true
    ClientState.relationshipDebug = args.snapshot
    ClientState.relationshipDebugReason = args.reason
    ClientState.lastRelationshipDebugReceiveAt = Core.Now()
    local relationship = PNC.Conversation and PNC.Conversation.Relationship
    if relationship and relationship.ReceiveDebugSnapshot then
        relationship.ReceiveDebugSnapshot(args.snapshot)
    end
end)

Internal.RegisterServerCommand(Const.CMD_FACTION_DEBUG, function(args)
    ClientState.factionDebugAuthorized = args.authorized == true
    ClientState.factionDebug = args.snapshot
    ClientState.factionDebugReason = args.reason
    ClientState.lastFactionDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_FACTION_MEMBERS, function(args)
    ClientState.factionMembers = args.snapshot
    ClientState.factionMembersReason = args.reason
    ClientState.lastFactionMembersReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_COMMUNITY_DEBUG, function(args)
    ClientState.communityDebugAuthorized = args.authorized == true
    ClientState.communityDebug = args.snapshot
    ClientState.communityDebugReason = args.reason
    ClientState.lastCommunityDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_NEEDS_DEBUG, function(args)
    ClientState.needsDebugAuthorized = args.authorized == true
    ClientState.needsDebug = args.snapshot
    ClientState.needsDebugReason = args.reason
    ClientState.lastNeedsDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_DIRECTOR_DEBUG, function(args)
    ClientState.directorDebugAuthorized = args.authorized == true
    ClientState.directorDebug = args.snapshot
    ClientState.directorDebugReason = args.reason
    ClientState.lastDirectorDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_SEMANTIC_SOCIAL_DEBUG, function(args)
    ClientState.semanticSocialDebugAuthorized = args.authorized == true
    ClientState.semanticSocialDebug = args.snapshot
    ClientState.semanticSocialDebugReason = args.reason
    ClientState.lastSemanticSocialDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_UNIFIED_AI_DEBUG, function(args)
    ClientState.unifiedAIDebugAuthorized = args.authorized == true
    ClientState.unifiedAIDebug = args.snapshot
    ClientState.unifiedAIDebugReason = args.reason
    ClientState.lastUnifiedAIDebugReceiveAt = Core.Now()
    if PNC.UnifiedAIDebugUI and type(PNC.UnifiedAIDebugUI.ReceiveSnapshot) == "function" then
        PNC.UnifiedAIDebugUI.ReceiveSnapshot(args.snapshot)
    end
end)

Internal.RegisterServerCommand(Const.CMD_WORLD_EFFECT_DEBUG, function(args)
    ClientState.worldEffectDebugAuthorized = args.authorized == true
    ClientState.worldEffectDebug = args.snapshot
    ClientState.worldEffectDebugReason = args.reason
    ClientState.lastWorldEffectDebugReceiveAt = Core.Now()
end)

Internal.RegisterServerCommand(Const.CMD_WORLD_KNOWLEDGE_DEBUG, function(args)
    ClientState.worldKnowledgeDebugAuthorized = args.authorized == true
    ClientState.worldKnowledgeDebug = args.snapshot
    ClientState.worldKnowledgeDebugReason = args.reason
    ClientState.lastWorldKnowledgeDebugReceiveAt = Core.Now()
    if PNC.WorldKnowledgeDebugUI
        and PNC.WorldKnowledgeDebugUI.ReceiveSnapshot
    then
        PNC.WorldKnowledgeDebugUI.ReceiveSnapshot(args.snapshot)
    end
end)
end
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Knowledge"
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_SemanticIdentity"
do -- [folded from PNC_ClientCommandRouter_Semantics]
-- Client receivers for shared semantic projections.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Internal = PNC.Client.Internal
local Const = PNC.Const
local Cognition = PNC.ConvoEngine and PNC.ConvoEngine.CognitionClient
    or require "PNC/ConvoEngine/PNC_SemanticCognitionClient"

local function recordCampResult(args)
    local perceptionDebug
    local diagnostics
    args = type(args) == "table" and args or {}
    if string.upper(tostring(args.action or "")) ~= "CAMP" then return end
    perceptionDebug = PNC.PerceptionDebug
    diagnostics = perceptionDebug and perceptionDebug.CampDiagnostics or nil
    if not diagnostics or type(diagnostics.RecordServer) ~= "function" then
        pcall(require,
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_CampDiagnostics")
        perceptionDebug = PNC.PerceptionDebug
        diagnostics = perceptionDebug
            and perceptionDebug.CampDiagnostics or nil
    end
    if diagnostics and type(diagnostics.RecordServer) == "function" then
        diagnostics.RecordServer(args)
    end
end

Internal.RegisterServerCommand(Const.CMD_SEMANTIC_COGNITION, function(args)
    Cognition.ApplyPayload(args or {})
end)

if Const.CMD_SEMANTIC_SCENE_SPEECH then
    Internal.RegisterServerCommand(
        Const.CMD_SEMANTIC_SCENE_SPEECH,
        function(args)
            local presentation = PNC.ConvoEngine
                and PNC.ConvoEngine.InteractionScenePresentation or nil
            if type(presentation) ~= "table"
                or type(presentation.Receive) ~= "function"
            then
                presentation = require
                    "PNC/Conversation/PNC_SemanticInteractionScenePresentation"
            end
            if presentation and type(presentation.Receive) == "function" then
                presentation.Receive(args or {})
            end
        end
    )
end

if Const.CMD_COMBAT_ENCOUNTER_INTENT_STATE then
    Internal.RegisterServerCommand(
        Const.CMD_COMBAT_ENCOUNTER_INTENT_STATE,
        function(args)
            local surface = PNC.ConvoEngine and PNC.ConvoEngine.CombatResponseSurface or nil
            if type(surface) ~= "table" then
                local ok, loaded = pcall(
                    require,
                    "PNC/ConvoEngine/CombatResponseSurface"
                )
                surface = ok and loaded or nil
            end
            if surface and type(surface.ApplyAuthorityState) == "function" then
                surface.ApplyAuthorityState(args or {})
            end
        end
    )
end

if Const.CMD_SEMANTIC_TASK_RESULT then
    Internal.RegisterServerCommand(Const.CMD_SEMANTIC_TASK_RESULT,
        function(args)
            recordCampResult(args)
            local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput
            if input and type(input.ReceiveSemanticTaskResult)
                == "function"
            then
                input.ReceiveSemanticTaskResult(args or {})
            end
        end)
end

if Const.CMD_SEMANTIC_QUEST_RESULT then
    Internal.RegisterServerCommand(Const.CMD_SEMANTIC_QUEST_RESULT,
        function(args)
            local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput
            if input and type(input.ReceiveSemanticQuestResult)
                == "function"
            then
                input.ReceiveSemanticQuestResult(args or {})
            end
        end)
end

Internal.RegisterServerCommand(
    Const.CMD_SEMANTIC_INVENTORY_QUERY_RESULT,
    function(args)
        local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput
        if input and type(input.ReceiveInventoryQueryResult) == "function" then
            input.ReceiveInventoryQueryResult(args or {})
        end
    end
)
end
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Exploration"
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Colony"
require "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_InteractionResults"

return PNC.Client
