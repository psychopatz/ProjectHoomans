-- Client adapter from semantic action intents to authoritative command routes.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_Registry"
require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_CompanionActions"
require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_QuestOperations"
require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_ContextualResponses"
require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_Dispatch"

return PNC.ConvoEngine.CommandAdapter
