-- ProjectHoomans conversation adapter delegating to Core's unified
-- PsychopatzConversationRelationshipPanel (zero duplicated panel/graph code).
local CorePanel = require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationRelationshipPanel"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Presentation = PNC.RelationshipPresentation

ISPNCConversationRelationshipPanel = CorePanel:derive("ISPNCConversationRelationshipPanel")

local function normalizeSummary(summary)
    return Presentation.Summarize(
        summary,
        type(summary) == "table" and summary.exists == true
    )
end

local function buildEvaluation(summary, requirement, context)
    return Presentation.BuildEvaluation(summary, requirement, context)
end

function ISPNCConversationRelationshipPanel:new(x, y, width, height, options)
    options = options or {}
    options.summaryNormalizer = options.summaryNormalizer or normalizeSummary
    options.evaluationBuilder = options.evaluationBuilder or buildEvaluation
    options.graphClass = options.graphClass or PsychopatzRelationshipGraphPanel
    return CorePanel.new(self, x, y, width, height, options)
end

function Conversation.CreateRelationshipPanel(bounds, options)
    options = options or {}
    local definition = options.definition or {}
    return ISPNCConversationRelationshipPanel:new(
        bounds.x,
        bounds.y,
        bounds.width,
        bounds.height,
        {
            owner = options.owner,
            relationship = definition.relationship,
            title = definition.title,
            editLabel = definition.editLabel,
        }
    )
end

return ISPNCConversationRelationshipPanel
