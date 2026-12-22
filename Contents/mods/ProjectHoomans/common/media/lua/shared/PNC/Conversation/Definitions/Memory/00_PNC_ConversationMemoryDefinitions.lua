-- Event types register their shared descriptors once; backstories, topics,
-- and gossip templates auto-load via PZ's shared/ loader.
require "PNC/Conversation/Definitions/Memory/EventTypes/00_PNC_ConversationMemoryEventTypes"

PNC.Conversation.Memory.ValidateTextSources()
return true
