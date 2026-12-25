-- Stable individual-needs service entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.IndividualNeeds = PNC.IndividualNeeds or {}
PNC.IndividualNeeds.Commands = PNC.IndividualNeeds.Commands or {}
PNC.IndividualNeeds.Queries = PNC.IndividualNeeds.Queries or {}
PNC.IndividualNeeds.Internal = PNC.IndividualNeeds.Internal or {}

require "PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Core"
require "PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Actions"
require "PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Nutrition"
require "PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Evolution"
-- [folded from PNC_IndividualNeeds_Lifecycle.lua]
local Needs = PNC.IndividualNeeds
local Definitions = PNC.NeedsDefinitions
local Utils = PNC.NeedsUtils
local PlayerModel = PNC.PlayerNeedsModel
local EventBus = require "PsychopatzCore/Events/PC_EventBus"
local EventTypes = PNC.EventTypes
local H = Needs.Internal

function Needs.Reset(record)
    local state = Needs.Ensure(record)
    if not state then return false end
    for _, needType in ipairs(Definitions.TYPES) do Needs.Set(record, needType, Definitions.Get(needType).default, "debug_reset") end
    local nutrition = Needs.GetNutrition(record)
    if nutrition then
        nutrition.calories = Definitions.NUTRITION.defaultCalories
        nutrition.calorieOverflow = 0
        nutrition.carbohydrates = Definitions.NUTRITION.defaultCarbohydrates
        nutrition.proteins = Definitions.NUTRITION.defaultProteins
        nutrition.lipids = Definitions.NUTRITION.defaultLipids
        nutrition.weight = PlayerModel.GetInitialWeight(record)
    end
    PNC.NeedsRepository.SetEvaluatedAt(record, Utils.WorldAgeHours())
    PNC.NeedsRepository.MarkDirty()
    return true
end

function Needs.InitializeFromGroup(record, groupNeeds)
    return Needs.Ensure(record, groupNeeds)
end

return PNC.IndividualNeeds
