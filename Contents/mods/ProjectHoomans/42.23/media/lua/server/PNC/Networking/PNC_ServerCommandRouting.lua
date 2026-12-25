-- Canonical entry point for authoritative client-command routing.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

require "PNC/Networking/PNC_ServerCommandRouter"
-- [inlined from PNC_ServerStartingCompanionCustomizationCommandHandler.lua]
-- Production starter-customization request.  This is not a debug route.
local Router = PNC.ServerCommandRouter
local Const = PNC.Const
local Service = PNC.StartingCompanionCustomizationService

Router.Register(Const.CMD_STARTING_COMPANION_CUSTOMIZATION,
    function(player, args)
        if Service and Service.Receive then
            Service.Receive(player, args)
        end
    end)
require "PNC/Choreography/PNC_Choreography_Authority"
require "PNC/Carry/PNC_CarryService"
require "PNC/Combat/PNC_CombatMoraleService"
require "PNC/Networking/Handlers/PNC_ServerInventoryCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerKnowledgeCommandHandler"
-- [inlined from PNC_ServerSemanticCognitionCommandHandler.lua]
-- Server-authoritative read-only cognition projection requests.

Router.Register(Const.CMD_SEMANTIC_COGNITION_REQUEST, function(player, args)
    local service = PNC.ConvoEngine and PNC.ConvoEngine.CognitionService
    if service and service.HandleRequest then
        service.HandleRequest(player, args)
    elseif PNC.Network and PNC.Network.SendSemanticCognition then
        PNC.Network.SendSemanticCognition(
            player,
            nil,
            "cognition_service_unavailable",
            args and args.requestID,
            args and args.npcID,
            args and args.targetID
        )
    end
end)
require "PNC/Networking/Handlers/PNC_ServerSemanticTaskCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerSemanticQuestCommandHandler"
-- [inlined from PNC_ServerSemanticInventoryQueryCommandHandler.lua]
-- Authoritative ingress for read-only semantic inventory queries.

Router.Register(Const.CMD_SEMANTIC_INVENTORY_QUERY_REQUEST, function(
    player, args
)
    local service = PNC.ConvoEngine
        and PNC.ConvoEngine.InventoryQueryService
    if service and type(service.HandleRequest) == "function" then
        service.HandleRequest(args or {}, {
            player = player,
            npcID = args and args.npcID,
            conversationID = args and args.conversationID,
            requestID = args and args.requestID,
            conversationToken = args and (args.conversationToken
                or args.token),
            network = true,
        })
    end
end)
require "PNC/Networking/Handlers/PNC_ServerSemanticSocialInteractionCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerSemanticInteractionLifecycleCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerSemanticSceneResponseCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerConversationCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerPresentationAnimationCommandHandler"
require "PNC/Conversation/PNC_LLMSocialReactionPolicy"
require "PNC/Conversation/PNC_LLMSocialReactionService"
require "PNC/Networking/Handlers/PNC_ServerPlayerEmoteInteractionCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerCharacterReplicationCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerHealthCombatCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerNecroaDamageCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerBanditsDamageCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerGameplayRequestCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerDiagnosticQueryCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerAuthorityDiagnosticCommandHandler"
require "PNC/Networking/Handlers/PNC_ServerColonyManagementCommandHandler"
-- [inlined from PNC_ServerColonyJournalCommandHandler.lua]
-- Colony journal requests are cursor-based and never rebuild the management
-- snapshot. The feed itself enforces the bounded query and ownership filter.
local Network = PNC.Network

Router.Register(Const.CMD_COLONY_JOURNAL_REQUEST, function(player, args)
    local feed = PNC.ColonyJournalFeed
    local delta = feed and feed.GetDelta
        and feed.GetDelta(player, args) or {
            v = PNC.ColonyJournalProtocol.VERSION,
            error = "journal_unavailable",
        }
    Network.SendColonyJournal(player, delta)
end)
require "PNC/Networking/Handlers/PNC_ServerDebugCommandHandler"

return PNC.ServerCommandRouter
