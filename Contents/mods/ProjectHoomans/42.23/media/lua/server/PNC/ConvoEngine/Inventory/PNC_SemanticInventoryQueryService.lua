-- Server-authoritative, read-only inventory answers for semantic dialogue.
--
-- The facade preserves PNC.ConvoEngine.InventoryQueryService while loading the
-- item query, bounded result, and request admission responsibilities in order.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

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

return Service
