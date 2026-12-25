-- Player character-creation traits that trade player build points for starting
-- party gear funds (and day-1 cash) or companion training build points.

if not PsychopatzCore or not PsychopatzCore.Traits then
    require "PsychopatzCore/Traits/PsychopatzTraitRegistry"
end

PNC = PNC or {}
PNC.StartingCompanionFundingTraits = PNC.StartingCompanionFundingTraits or {}

local Funding = PNC.StartingCompanionFundingTraits

Funding.OWNER = "ProjectHoomans.StartingCompanionFunding"
Funding.IDS = {
    EMERGENCY_STASH = "PNC_EmergencyStash",
    WELL_FUNDED = "PNC_WellFunded",
    PREWAR_SAVINGS = "PNC_PreWarSavings",
    DEAD_BROKE = "PNC_DeadBroke",
    CAPABLE_CREW = "PNC_CapableCrew",
    SEASONED_CREW = "PNC_SeasonedCrew",
    GREEN_CREW = "PNC_GreenCrew",
}

local T = Funding.IDS

-- Build 42 CharacterTraitDefinition sign convention:
--   cost > 0 => points SPENT by player
--   cost < 0 => points GRANTED to player (negative trait)
Funding.DEFINITIONS = {
    {
        id = T.EMERGENCY_STASH,
        resource = "pnc:pnc_emergencystash",
        cost = 2,
        group = "funds",
        gearBonus = 300,
        gearMult = 1.0,
        pointsBonus = 0,
        uiName = "UI_PNC_Trait_EmergencyStash",
        uiDescription = "UI_PNC_Trait_EmergencyStash_Description",
    },
    {
        id = T.WELL_FUNDED,
        resource = "pnc:pnc_wellfunded",
        cost = 4,
        group = "funds",
        gearBonus = 700,
        gearMult = 1.0,
        pointsBonus = 0,
        uiName = "UI_PNC_Trait_WellFunded",
        uiDescription = "UI_PNC_Trait_WellFunded_Description",
    },
    {
        id = T.PREWAR_SAVINGS,
        resource = "pnc:pnc_prewarsavings",
        cost = 6,
        group = "funds",
        gearBonus = 1250,
        gearMult = 1.0,
        pointsBonus = 0,
        uiName = "UI_PNC_Trait_PreWarSavings",
        uiDescription = "UI_PNC_Trait_PreWarSavings_Description",
    },
    {
        id = T.DEAD_BROKE,
        resource = "pnc:pnc_deadbroke",
        cost = -3,
        group = "funds",
        gearBonus = 0,
        gearMult = 0.5,
        pointsBonus = 0,
        uiName = "UI_PNC_Trait_DeadBroke",
        uiDescription = "UI_PNC_Trait_DeadBroke_Description",
    },
    {
        id = T.CAPABLE_CREW,
        resource = "pnc:pnc_capablecrew",
        cost = 4,
        group = "crew",
        gearBonus = 0,
        gearMult = 1.0,
        pointsBonus = 3,
        uiName = "UI_PNC_Trait_CapableCrew",
        uiDescription = "UI_PNC_Trait_CapableCrew_Description",
    },
    {
        id = T.SEASONED_CREW,
        resource = "pnc:pnc_seasonedcrew",
        cost = 8,
        group = "crew",
        gearBonus = 0,
        gearMult = 1.0,
        pointsBonus = 6,
        uiName = "UI_PNC_Trait_SeasonedCrew",
        uiDescription = "UI_PNC_Trait_SeasonedCrew_Description",
    },
    {
        id = T.GREEN_CREW,
        resource = "pnc:pnc_greencrew",
        cost = -3,
        group = "crew",
        gearBonus = 0,
        gearMult = 1.0,
        pointsBonus = -3,
        uiName = "UI_PNC_Trait_GreenCrew",
        uiDescription = "UI_PNC_Trait_GreenCrew_Description",
    },
}

Funding.EXCLUSIONS = {
    { T.EMERGENCY_STASH, T.WELL_FUNDED },
    { T.EMERGENCY_STASH, T.PREWAR_SAVINGS },
    { T.EMERGENCY_STASH, T.DEAD_BROKE },
    { T.WELL_FUNDED, T.PREWAR_SAVINGS },
    { T.WELL_FUNDED, T.DEAD_BROKE },
    { T.PREWAR_SAVINGS, T.DEAD_BROKE },
    { T.CAPABLE_CREW, T.SEASONED_CREW },
    { T.CAPABLE_CREW, T.GREEN_CREW },
    { T.SEASONED_CREW, T.GREEN_CREW },
}

local byID = {}
local byAlias = {}
for i = 1, #Funding.DEFINITIONS do
    local spec = Funding.DEFINITIONS[i]
    byID[spec.id] = spec
    byAlias[string.lower(spec.id)] = spec.id
    byAlias[string.lower(spec.resource)] = spec.id
    local short = string.match(spec.resource, ":(.+)$")
    if short then byAlias[string.lower(short)] = spec.id end
end

function Funding.NormalizeID(value)
    if type(value) ~= "string" or value == "" then return nil end
    local core = PsychopatzCore and PsychopatzCore.Traits
    if core and type(core.NormalizeID) == "function" then
        local canonical = core.NormalizeID(value, Funding.OWNER)
        if canonical and byID[canonical] then return canonical end
    end
    return byAlias[string.lower(value)]
end

function Funding.GetDefinition(id)
    local canonical = Funding.NormalizeID(id) or id
    return byID[canonical]
end

local function resolveFromTraitSet(set)
    local output = {
        pointsBonus = 0,
        gearBonus = 0,
        gearMult = 1.0,
        activeFundingTrait = nil,
        activeCrewTrait = nil,
        selectedIDs = {},
    }
    if type(set) ~= "table" then return output end
    for i = 1, #Funding.DEFINITIONS do
        local spec = Funding.DEFINITIONS[i]
        if set[spec.id] then
            output.selectedIDs[#output.selectedIDs + 1] = spec.id
            if spec.group == "funds" and not output.activeFundingTrait then
                output.activeFundingTrait = spec.id
                output.gearBonus = spec.gearBonus or 0
                output.gearMult = spec.gearMult or 1.0
            elseif spec.group == "crew" and not output.activeCrewTrait then
                output.activeCrewTrait = spec.id
                output.pointsBonus = spec.pointsBonus or 0
            end
        end
    end
    return output
end

function Funding.ResolveFromTraitIDs(traitIDs)
    local set = {}
    if type(traitIDs) == "table" then
        if #traitIDs > 0 then
            for i = 1, #traitIDs do
                local id = Funding.NormalizeID(traitIDs[i])
                if id then set[id] = true end
            end
        else
            for k, v in pairs(traitIDs) do
                if v == true then
                    local id = Funding.NormalizeID(k)
                    if id then set[id] = true end
                end
            end
        end
    end
    return resolveFromTraitSet(set)
end

function Funding.ResolveFromPlayer(player)
    if not player then
        return resolveFromTraitSet(nil), "player_missing"
    end
    local core = PsychopatzCore and PsychopatzCore.Traits
    if not core or type(core.ReadPlayer) ~= "function" then
        return resolveFromTraitSet(nil), "traits_unavailable"
    end
    local selected, reason = core.ReadPlayer(player, Funding.OWNER)
    if not selected then
        return resolveFromTraitSet(nil), reason or "traits_not_ready"
    end
    return resolveFromTraitSet(selected), "ready"
end

if PsychopatzCore and PsychopatzCore.Traits
    and type(PsychopatzCore.Traits.RegisterCatalog) == "function"
then
    PsychopatzCore.Traits.RegisterCatalog(
        Funding.OWNER,
        Funding.DEFINITIONS,
        Funding.EXCLUSIONS
    )
end

return Funding
