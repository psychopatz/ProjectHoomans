PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Composer = Conversation.Composer or {}
Conversation.Composer = Composer
Composer.Internal = Composer.Internal or {}
local Internal = Composer.Internal

local TopicCatalog = PNC.ConvoEngine and PNC.ConvoEngine.TopicCatalog
if type(TopicCatalog) ~= "table" then
    pcall(require, "PNC/ConvoEngine/PNC_SemanticTopicCatalog")
    TopicCatalog = PNC.ConvoEngine and PNC.ConvoEngine.TopicCatalog
end
Internal.TopicCatalog = TopicCatalog

local CategoryOwnership = PNC.ConvoEngine and PNC.ConvoEngine.ConversationCategoryOwnership
if type(CategoryOwnership) ~= "table" then
    pcall(require,
        "PNC/ConvoEngine/CategoryOwnership")
    CategoryOwnership = PNC.ConvoEngine and PNC.ConvoEngine.ConversationCategoryOwnership
end
Internal.CategoryOwnership = CategoryOwnership

-- Keep this path as the public composer entry point.  The spokes below are
-- ordered because semantic projections depend on BuildBlockNode, while the
-- graph projection depends on both the block and semantic projections.
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Blocks_Core"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Blocks_Semantic"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Blocks_Graph"

return Composer
