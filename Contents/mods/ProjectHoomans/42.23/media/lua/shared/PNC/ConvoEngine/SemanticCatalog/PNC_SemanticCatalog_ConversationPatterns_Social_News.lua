-- News and gossip conversation-pattern registration hub.
--
-- Keep this public path stable; spokes own event and news families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog social module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog social module requires RegisterPattern")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News_Core"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News_Event"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News_Generic"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News_Targeted"

function Internal.RegisterNewsSignals()
    Internal.RegisterGossipEventSignal()
    Internal.RegisterGenericNewsSignals()
    Internal.RegisterTargetedNewsSignals()
end

return Internal
