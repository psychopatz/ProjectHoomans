-- Server provider for semantic movement.  Target discovery and locomotion
-- remain separate so world adapters never perform gameplay actions.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlanPathProvider =
    PNC.ConvoEngine.ActionPlanPathProvider or {}

local Provider = PNC.ConvoEngine.ActionPlanPathProvider
Provider.Service = PNC.ConvoEngine.ActionPlanService
Provider.Registry = PNC.Registry
Provider.PathService = PNC.PathService
Provider.Common = PNC.BehaviorCommon
Provider.MoveIntent = PNC.BehaviorMoveIntent
Provider.WorldTargets = PNC.ConvoEngine.WorldTargetResolver

require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPathProvider_Target"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPathProvider_Execution"

if Provider.Service and type(Provider.Service.RegisterProvider) == "function" then
    Provider.Service.RegisterProvider("MOVE_TO", Provider)
end

return Provider
