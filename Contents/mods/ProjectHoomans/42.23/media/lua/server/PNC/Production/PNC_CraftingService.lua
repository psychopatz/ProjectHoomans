-- Stable crafting service entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CraftingService = PNC.CraftingService or {}

require "PNC/Production/PNC_WorkInputService"
-- [folded from PNC_CraftingService_Core.lua]
PNC = PNC or {}
PNC.CraftingService = PNC.CraftingService or {}
PNC.CraftingServiceInternal = PNC.CraftingServiceInternal or {}

local Service = PNC.CraftingService
local H = PNC.CraftingServiceInternal
local Registry = PNC.RecipeKnowledgeRegistry

Service.Commands = Service.Commands or {}
Service.Queries = Service.Queries or {}

function H.Context(player)
    return PNC.ProductionContext.ForPlayer(player)
end
require "PNC/Production/CraftingService/PNC_CraftingService_Commands"
require "PNC/Production/CraftingService/PNC_CraftingService_Completions"
require "PNC/Production/CraftingService/PNC_CraftingService_Lifecycle"
require "PNC/Production/CraftingService/PNC_CraftingService_Queries"

return PNC.CraftingService
