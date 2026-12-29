-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_ConversationPatterns_Social.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_Extra"

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_Social]
-- Social conversation-pattern registration hub.
--
-- Keep the public registration path stable; spokes own social families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog social module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog pattern module requires RegisterPattern")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News"

function Internal.RegisterSocialSignals()
    Internal.RegisterRecruitmentRequestPatterns()
    Internal.RegisterWhatsUpConceptPattern()
    Internal.RegisterNewsSignals()
    Internal.RegisterContinuationSignals()
    Internal.RegisterSocialSpeechActs()
end
end



return Internal
