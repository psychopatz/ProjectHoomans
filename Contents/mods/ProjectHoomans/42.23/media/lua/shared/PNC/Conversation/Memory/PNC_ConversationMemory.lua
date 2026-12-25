-- Full memory facade: storage plus contextual realization, recording and gossip.
require "PNC/Conversation/Memory/PNC_ConversationMemoryRepository"
local Memory = PNC.Conversation.Memory
require "PNC/Conversation/Memory/PNC_ConversationMemory_BackstoryContext"
require "PNC/Conversation/Memory/PNC_ConversationMemory_Gossip"
-- [folded from PNC_ConversationMemory_Events.lua]
do
-- Event-memory facade. Storage, identity resolution, and gossip projection
-- live in separate modules so each part stays bounded and easy to extend.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Memory = PNC.Conversation.Memory
local Events = Memory.Events or {}
Memory.Events = Events
Events.Internal = Events.Internal or {}

require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Registry"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Catalog"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_TopicRegistry"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Topics"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Targets"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Storage"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_TopicMemory"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Recorder"
require "PNC/Conversation/Memory/Events/PNC_ConversationMemory_Events_Gossip"

-- Calendar identity is queried by remote semantic evidence readers.
function Events.CurrentWorldDay()
    return Events.Internal.CurrentWorldDay()
end
end

local MemoryProvider = require
    "PNC/ConvoEngine/MemoryProvider"
MemoryProvider.Bind(Memory)

return Memory
