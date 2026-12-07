-- Build 42.20 compatibility entry for conversation definitions.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

require "PNC/ConvoEngine/PNC_SemanticAddressResolver"
if not PNC.Conversation.Audience then
    require "PNC/Conversation/PNC_ConversationAudience"
end

require "PNC/Conversation/Definition/PNC_ConversationDefinition_Context"
require "PNC/Conversation/Definition/PNC_ConversationDefinition_Builder"
require "PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle"

return PNC.Conversation
