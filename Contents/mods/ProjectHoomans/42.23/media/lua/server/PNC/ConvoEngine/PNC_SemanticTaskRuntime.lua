-- Domain registration: Semantics. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
require "PNC/ConvoEngine/PNC_SemanticWaterTargetResolver"
require "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector"
require "PNC/ConvoEngine/Inventory/PNC_SemanticInventoryQueryService"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPathProvider"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanWaitProvider"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanCampProvider"
require "PNC/ConvoEngine/PNC_SemanticTaskRequestService"
require "PNC/ConvoEngine/PNC_SemanticActionPlanTaskHandler"
require "PNC/ConvoEngine/PNC_SemanticCampTaskHandler"
