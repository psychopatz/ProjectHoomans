-- Ordered semantic action-plan entry point.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlan = PNC.ConvoEngine.ActionPlan or {}

require "PNC/ConvoEngine/SemanticActionPlan/PNC_SemanticActionPlan_Schema"
require "PNC/ConvoEngine/SemanticActionPlan/PNC_SemanticActionPlan_Codec"
require "PNC/ConvoEngine/SemanticActionPlan/PNC_SemanticActionPlan_Lifecycle"

return PNC.ConvoEngine.ActionPlan
