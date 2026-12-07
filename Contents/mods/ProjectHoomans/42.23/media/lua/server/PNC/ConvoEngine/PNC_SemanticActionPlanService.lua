-- Stable server entry point for semantic action-plan orchestration.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
require "PNC/ConvoEngine/PNC_SemanticActionPlan"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Registry"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Commands"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Ownership"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Pump"

return PNC.ConvoEngine.ActionPlanService
