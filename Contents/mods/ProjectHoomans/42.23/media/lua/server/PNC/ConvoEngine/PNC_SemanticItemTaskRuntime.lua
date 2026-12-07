-- Domain registration: Semantics. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider"
require "PNC/ConvoEngine/PNC_SemanticGiveItemTaskHandler"
require "PNC/ConvoEngine/SemanticConsumptionTaskHandler/PNC_SemanticConsumptionTaskHandler"
