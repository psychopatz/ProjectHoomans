-- Composition entry for the authoritative consumption providers.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

-- Ensure a partial server composition still installs the world-target spoke
-- before a refill plan is submitted.
pcall(require, "PNC/ConvoEngine/PNC_SemanticWaterTargetResolver")
PNC.ConvoEngine.ActionPlanItemProvider.Consume =
    PNC.ConvoEngine.ActionPlanItemProvider.Consume or {}
PNC.ConvoEngine.ActionPlanItemProvider.Refill =
    PNC.ConvoEngine.ActionPlanItemProvider.Refill or {}

require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider_ConsumptionSupport"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider_ConsumptionExecution"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider_RefillExecution"

return PNC.ConvoEngine.ActionPlanItemProvider
