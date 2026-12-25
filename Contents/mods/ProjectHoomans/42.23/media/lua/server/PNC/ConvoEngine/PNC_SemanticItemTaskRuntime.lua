-- Domain registration: Semantics. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
-- [inlined from PNC_SemanticActionPlanItemProvider.lua]
-- Semantic inventory providers.
-- Selection is read-only; the give provider delegates the final mutation to
-- ServerInventory after reselecting and revalidating the item.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlanItemProvider =
    PNC.ConvoEngine.ActionPlanItemProvider or {}

local Provider = PNC.ConvoEngine.ActionPlanItemProvider
Provider.Service = PNC.ConvoEngine.ActionPlanService
Provider.ItemSelector = PNC.ConvoEngine.ItemSelector
Provider.Inventory = PNC.Inventory
Provider.ServerInventory = PNC.ServerInventory
Provider.Selection = Provider.Selection or {}
Provider.Give = Provider.Give or {}
Provider.Consume = Provider.Consume or {}
Provider.Refill = Provider.Refill or {}

require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider_Selection"
require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanItemProvider_Give"
-- [inlined from PNC_SemanticActionPlanItemProvider_Consumption.lua]
-- Composition entry for the authoritative consumption providers.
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

if Provider.Service and type(Provider.Service.RegisterProvider) == "function" then
    Provider.Service.RegisterProvider("SELECT_ITEM", Provider.Selection)
    Provider.Service.RegisterProvider("GIVE_ITEM", Provider.Give)
    Provider.Service.RegisterProvider("CONSUME_ITEM", Provider.Consume)
    Provider.Service.RegisterProvider("REFILL_ITEM", Provider.Refill)
end
require "PNC/ConvoEngine/PNC_SemanticGiveItemTaskHandler"
-- [inlined from PNC_SemanticConsumptionTaskHandler.lua]
-- Server entry point for semantic consumption task admission.
-- Contract/validation and plan composition live in ordered spokes so this
-- file remains a small load-order hub.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ConsumptionTaskHandler =
    PNC.ConvoEngine.ConsumptionTaskHandler or {}

local Handler = PNC.ConvoEngine.ConsumptionTaskHandler
local Requests = PNC.ConvoEngine.TaskRequestService

require "PNC/ConvoEngine/SemanticConsumptionTaskHandler/PNC_SemanticConsumptionTaskHandler_Contract"
require "PNC/ConvoEngine/SemanticConsumptionTaskHandler/PNC_SemanticConsumptionTaskHandler_Plan"

if Requests and type(Requests.RegisterHandler) == "function" then
    Requests.RegisterHandler("EAT", Handler)
    Requests.RegisterHandler("DRINK", Handler)
    Requests.RegisterHandler("REFILL", Handler)
    Requests.RegisterHandler("CONSUME", Handler)
end
