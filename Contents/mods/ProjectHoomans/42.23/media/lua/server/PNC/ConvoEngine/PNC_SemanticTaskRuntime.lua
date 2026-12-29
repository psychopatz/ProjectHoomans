-- Domain registration: Semantics. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
require "PNC/ConvoEngine/PNC_SemanticWaterTargetResolver"
require "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector"
-- [inlined from PNC_SemanticInventoryQueryService.lua]
-- Server-authoritative, read-only inventory answers for semantic dialogue.
--
-- The facade preserves PNC.ConvoEngine.InventoryQueryService while loading the
-- item query, bounded result, and request admission responsibilities in order.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticDiagnostics"

local Contract = PNC.ConvoEngine.InventoryQuery
    or require "PNC/ConvoEngine/PNC_SemanticInventoryQuery"
local Selector = PNC.ConvoEngine.ItemSelector
    or require "PNC/ConvoEngine/Inventory/PNC_SemanticItemSelector"
local Service = PNC.ConvoEngine.InventoryQueryService or {}
PNC.ConvoEngine.InventoryQueryService = Service
Service.VERSION = 1
Service.MAX_ITEMS = 256
Service.MAX_RESULTS = 12
Service.Internal = Service.Internal or {}
Service.Internal.Contract = Contract
Service.Internal.Selector = Selector
Service.Internal.Diagnostics = PNC.ConvoEngine.SemanticDiagnostics

require "PNC/ConvoEngine/Inventory/PNC_SemanticInventoryQueryService_QueryCandidates"
require "PNC/ConvoEngine/Inventory/PNC_SemanticInventoryQueryService_Query"
require "PNC/ConvoEngine/Inventory/PNC_SemanticInventoryQueryService_Request"
-- [inlined from PNC_SemanticActionPlanPathProvider.lua]
-- Server provider for semantic movement.  Target discovery and locomotion
-- remain separate so world adapters never perform gameplay actions.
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
    Provider.Service.RegisterProvider("MOVE", Provider)
end
local WaitProvider = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanWaitProvider"
if Provider.Service and type(Provider.Service.RegisterProvider) == "function" and type(WaitProvider) == "table" then
    Provider.Service.RegisterProvider("HOLD", WaitProvider)
end
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanCampProvider"
require "PNC/ConvoEngine/PNC_SemanticTaskRequestService"
require "PNC/ConvoEngine/PNC_SemanticActionPlanTaskHandler"
require "PNC/ConvoEngine/PNC_SemanticCampTaskHandler"
