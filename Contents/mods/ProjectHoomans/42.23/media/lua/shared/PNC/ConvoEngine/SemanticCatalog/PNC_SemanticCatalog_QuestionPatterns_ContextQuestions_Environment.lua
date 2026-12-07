-- Environment context-question registration hub.
--
-- Keep this public path stable; spokes own ordered world-fact families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog context-question spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog context-question spoke requires RegisterPattern")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment_Time"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment_Weather"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment_Identity"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment_Activity"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment_Wellbeing"

function Internal.RegisterWorldFactQuestions_Environment()
    Internal.RegisterEnvironmentTimeQuestions()
    Internal.RegisterEnvironmentWeatherQuestions()
    Internal.RegisterEnvironmentIdentityQuestions()
    Internal.RegisterEnvironmentActivityQuestions()
    Internal.RegisterEnvironmentWellbeingQuestions()
end

return Internal
