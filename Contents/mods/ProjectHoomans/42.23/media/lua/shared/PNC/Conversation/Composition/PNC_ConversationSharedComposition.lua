-- Deterministic shared Conversation composition root.
require "PNC/Conversation/PNC_ConversationScene"
require "PNC/Conversation/PNC_ConversationLLMTools"
require "PNC/Conversation/Memory/PNC_ConversationMemory"
require "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions"
require "PNC/ConvoEngine/Social/PNC_SocialInquiryAdapter"
require "PNC/ConvoEngine/Topics/RootChoices"

return PNC and PNC.Conversation
