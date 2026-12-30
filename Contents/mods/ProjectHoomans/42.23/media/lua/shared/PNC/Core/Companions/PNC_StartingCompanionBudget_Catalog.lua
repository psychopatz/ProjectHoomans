-- Catalog, configuration, trait specs, skill curves, and MarketSense readiness
-- for Starting Companion budget evaluation.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.StartingCompanionBudget = PNC.StartingCompanionBudget or {}

local Budget = PNC.StartingCompanionBudget
Budget.Internal = Budget.Internal or {}
local Internal = Budget.Internal

-- Vanilla-style archetype baselines (civilian Fitness 4 / Strength 4 floor
-- plus occupation-appropriate starting skills). Protected base levels render
-- in cyan and cannot be refunded below base; modded archetypes derive cleanly
-- from their registered skillBias with the same Fitness 4 / Strength 4 floor.
Budget.ARCHETYPE_BASELINES = {
    general = { cost = 0, skills = { Fitness = 4, Strength = 4 } },
    drifter = { cost = 2, skills = { Fitness = 4, Strength = 4, Sneaking = 2, Nimble = 1 } },
    provisioner = { cost = 3, skills = { Fitness = 4, Strength = 4, Agriculture = 3, AnimalCare = 1 } },
    outfitter = { cost = 3, skills = { Fitness = 4, Strength = 4, Tailoring = 3, Maintenance = 1 } },
    scavenger = { cost = 3, skills = { Fitness = 4, Strength = 4, Sneaking = 2, Nimble = 2, ShortBlade = 1 } },
    medic = { cost = 4, skills = { Fitness = 4, Strength = 4, FirstAid = 3, Nimble = 1 } },
    mechanic = { cost = 4, skills = { Fitness = 4, Strength = 4, Mechanics = 3, Electrical = 1, Maintenance = 1 } },
    builder = { cost = 4, skills = { Fitness = 4, Strength = 5, Carpentry = 3, Masonry = 1 } },
    tech = { cost = 4, skills = { Fitness = 4, Strength = 4, Electrical = 3, Maintenance = 1 } },
    quartermaster = { cost = 4, skills = { Fitness = 4, Strength = 5, Maintenance = 2, Carpentry = 1 } },
    arms = { cost = 5, skills = { Fitness = 4, Strength = 4, Aiming = 3, Reloading = 2, Maintenance = 1 } },
    ["guard.sidearm"] = { cost = 5, skills = { Fitness = 5, Strength = 5, Aiming = 3, Reloading = 2 } },
    ["guard.shotgun"] = { cost = 5, skills = { Fitness = 5, Strength = 5, Aiming = 3, Reloading = 2 } },
}

-- Curated vanilla traits that ProjectHoomans actually simulates on NPCs.
-- Sign convention matches vanilla PZ CharacterTraitDefinition:getCost():
--   cost > 0 => positive trait (spends build points)
--   cost < 0 => negative trait (refunds build points)
Budget.SUPPORTED_VANILLA_TRAITS = {
    { id = "HighThirst", norm = "highthirst", cost = -6, labelKey = "UI_trait_HighThirst",
        descKey = "UI_trait_HighThirstDesc", fallback = "High Thirst",
        excludes = { "lowthirst" } },
    { id = "LowThirst", norm = "lowthirst", cost = 6, labelKey = "UI_trait_LowThirst",
        descKey = "UI_trait_LowThirstDesc", fallback = "Low Thirst",
        excludes = { "highthirst" } },
    { id = "HeartyAppetite", norm = "heartyappetite", cost = -4, labelKey = "UI_trait_heartyappetite",
        descKey = "UI_trait_heartyappetitedesc", fallback = "Hearty Appetite",
        excludes = { "lighteater", "veryunderweight", "emaciated" } },
    { id = "LightEater", norm = "lighteater", cost = 4, labelKey = "UI_trait_lighteater",
        descKey = "UI_trait_lighteaterdesc", fallback = "Light Eater",
        excludes = { "heartyappetite", "obese" } },
    { id = "NeedsMoreSleep", norm = "needsmoresleep", cost = -4, labelKey = "UI_trait_MoreSleep",
        descKey = "UI_trait_MoreSleepDesc", fallback = "Sleepyhead",
        excludes = { "needslesssleep" } },
    { id = "NeedsLessSleep", norm = "needslesssleep", cost = 4, labelKey = "UI_trait_LessSleep",
        descKey = "UI_trait_LessSleepDesc", fallback = "Wakeful",
        excludes = { "needsmoresleep" } },
    { id = "Insomniac", norm = "insomniac", cost = -6, labelKey = "UI_trait_Insomniac",
        descKey = "UI_trait_InsomniacDesc", fallback = "Restless Sleeper",
        excludes = { "nightowl" } },
    { id = "NightOwl", norm = "nightowl", cost = 2, labelKey = "UI_trait_nightowl",
        descKey = "UI_trait_nightowldesc", fallback = "Night Owl",
        excludes = { "insomniac" } },
    { id = "Overweight", norm = "overweight", cost = -6, labelKey = "UI_trait_overweight",
        descKey = "UI_trait_overweightdesc", fallback = "Overweight",
        excludes = { "obese", "underweight", "veryunderweight", "emaciated" } },
    { id = "Obese", norm = "obese", cost = -10, labelKey = "UI_trait_obese",
        descKey = "UI_trait_obesedesc", fallback = "Obese",
        excludes = { "overweight", "underweight", "veryunderweight", "emaciated", "lighteater" } },
    { id = "Underweight", norm = "underweight", cost = -6, labelKey = "UI_trait_underweight",
        descKey = "UI_trait_underweightdesc", fallback = "Underweight",
        excludes = { "overweight", "obese", "veryunderweight", "emaciated" } },
    { id = "VeryUnderweight", norm = "veryunderweight", cost = -10, labelKey = "UI_trait_veryunderweight",
        descKey = "UI_trait_veryunderweightdesc", fallback = "Very Underweight",
        excludes = { "overweight", "obese", "underweight", "emaciated", "heartyappetite" } },
    { id = "Emaciated", norm = "emaciated", cost = -10, labelKey = "UI_trait_emaciated",
        descKey = "UI_trait_emaciateddesc", fallback = "Emaciated",
        excludes = { "overweight", "obese", "underweight", "veryunderweight", "heartyappetite" } },
    { id = "ProneToIllness", norm = "pronetoillness", cost = -4, labelKey = "UI_trait_pronetoillness",
        descKey = "UI_trait_pronetoillnessdesc", fallback = "Prone to Illness",
        excludes = { "resilient" } },
    { id = "Resilient", norm = "resilient", cost = 4, labelKey = "UI_trait_resilient",
        descKey = "UI_trait_resilientdesc", fallback = "Resilient",
        excludes = { "pronetoillness" } },
    { id = "Outdoorsman", norm = "outdoorsman", cost = 2, labelKey = "UI_trait_outdoorsman",
        descKey = "UI_trait_outdoorsmandesc", fallback = "Outdoorsy",
        excludes = {} },
    { id = "Asthmatic", norm = "asthmatic", cost = -5, labelKey = "UI_trait_Asthmatic",
        descKey = "UI_trait_AsthmaticDesc", fallback = "Asthmatic",
        excludes = {} },
    { id = "FastLearner", norm = "fastlearner", cost = 6, labelKey = "UI_trait_FastLearner",
        descKey = "UI_trait_FastLearnerDesc", fallback = "Fast Learner",
        excludes = { "slowlearner" } },
    { id = "SlowLearner", norm = "slowlearner", cost = -6, labelKey = "UI_trait_SlowLearner",
        descKey = "UI_trait_SlowLearnerDesc", fallback = "Slow Learner",
        excludes = { "fastlearner" } },
    { id = "Pacifist", norm = "pacifist", cost = -4, labelKey = "UI_trait_Pacifist",
        descKey = "UI_trait_PacifistDesc", fallback = "Pacifist",
        excludes = {} },
    { id = "Crafty", norm = "crafty", cost = 3, labelKey = "UI_trait_crafty",
        descKey = "UI_trait_craftydesc", fallback = "Crafty",
        excludes = {} },
}

local vanillaByNorm = {}
for i = 1, #Budget.SUPPORTED_VANILLA_TRAITS do
    local entry = Budget.SUPPORTED_VANILLA_TRAITS[i]
    vanillaByNorm[entry.norm] = entry
end
Internal.vanillaByNorm = vanillaByNorm

local priceCache = Internal.priceCache or {
    revision = -1,
    entries = {},
    marketSenseHydrated = false,
}
Internal.priceCache = priceCache

local function normalizeVanillaID(value)
    local text = string.lower(tostring(value or ""))
    text = string.gsub(text, "^base[%.:]", "")
    text = string.gsub(text, "[^%w]", "")
    return text
end
Internal.normalizeVanillaID = normalizeVanillaID

local function normalizeSkillID(value)
    if PNC.Skills and PNC.Skills.Curves and PNC.Skills.Curves.NormalizeSkillID then
        return PNC.Skills.Curves.NormalizeSkillID(value) or tostring(value or "")
    end
    return tostring(value or "")
end
Internal.normalizeSkillID = normalizeSkillID

local function safeMethod(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj)
    if not ok then return nil end
    return result
end
Internal.safeMethod = safeMethod

local function tr(key, fallback)
    if PNC.Translation and type(PNC.Translation.GetKey) == "function" then
        local value = PNC.Translation.GetKey(key)
        if type(value) == "string" and value ~= "" and value ~= key then
            return value
        end
    end
    if type(getText) == "function" and key then
        local value = getText(key)
        if type(value) == "string" and value ~= "" and value ~= key then
            return value
        end
    end
    return fallback or key or ""
end
Internal.tr = tr

function Internal.comparePriceDesc(left, right)
    if left.totalCost ~= right.totalCost then
        return left.totalCost > right.totalCost
    end
    return tostring(left.fullType or "") < tostring(right.fullType or "")
end

function Internal.compareSkillCostDesc(left, right)
    if left.cost ~= right.cost then
        return left.cost > right.cost
    end
    if left.level ~= right.level then
        return left.level > right.level
    end
    return tostring(left.skillID) < tostring(right.skillID)
end

local function compareBaselineCandidates(left, right)
    if left.level ~= right.level then
        return left.level > right.level
    end
    return tostring(left.skillID) < tostring(right.skillID)
end
Internal.compareBaselineCandidates = compareBaselineCandidates

function Budget.GetConfig(overrides)
    local sandbox = PNC.Sandbox
    local enabled = true
    if sandbox and type(sandbox.StartingCompanionBudgetEnabled) == "function" then
        enabled = sandbox.StartingCompanionBudgetEnabled() == true
    end
    local cfg = {
        enabled = enabled,
        mode = enabled and "balanced" or "unlimited",
        basePoints = sandbox and sandbox.StartingCompanionPoints
            and sandbox.StartingCompanionPoints() or 8,
        maxNegTraitPoints = sandbox and sandbox.StartingCompanionMaxNegTraitPoints
            and sandbox.StartingCompanionMaxNegTraitPoints() or 8,
        maxSkillLevel = sandbox and sandbox.StartingCompanionMaxSkillLevel
            and sandbox.StartingCompanionMaxSkillLevel() or 6,
        gearBudgetPerCompanion = sandbox and sandbox.StartingCompanionGearBudget
            and sandbox.StartingCompanionGearBudget() or 250,
        sharedGearBudget = sandbox and sandbox.StartingCompanionSharedGearBudget
            and sandbox.StartingCompanionSharedGearBudget(),
        keepUnspentCash = sandbox and sandbox.StartingCompanionKeepUnspentCash
            and sandbox.StartingCompanionKeepUnspentCash(),
    }
    if cfg.sharedGearBudget == nil then cfg.sharedGearBudget = true end
    if cfg.keepUnspentCash == nil then cfg.keepUnspentCash = true end
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do cfg[k] = v end
        if overrides.mode ~= nil then
            cfg.enabled = overrides.mode ~= "unlimited"
        elseif overrides.enabled ~= nil then
            cfg.mode = overrides.enabled and "balanced" or "unlimited"
        end
    end
    return cfg
end

function Budget.ResolvePlayerModifiers(source)
    local mods = {
        pointsBonus = 0,
        gearBonus = 0,
        gearMult = 1.0,
        activeFundingTrait = nil,
        activeCrewTrait = nil,
        selectedIDs = {},
    }
    if not source then return mods end
    if type(source) == "table" and source.pointsBonus ~= nil and source.gearBonus ~= nil then
        mods.pointsBonus = math.floor(tonumber(source.pointsBonus) or 0)
        mods.gearBonus = math.floor(tonumber(source.gearBonus) or 0)
        mods.gearMult = tonumber(source.gearMult) or 1.0
        mods.activeFundingTrait = source.activeFundingTrait
        mods.activeCrewTrait = source.activeCrewTrait
        return mods
    end
    local FundingTraits = PNC.StartingCompanionFundingTraits
    if FundingTraits then
        if type(source) == "table" then
            if type(source.socialTraitIDs) == "table" then
                return FundingTraits.ResolveFromTraitIDs(source.socialTraitIDs)
            end
            if type(source.selectedTraitIDs) == "table" then
                return FundingTraits.ResolveFromTraitIDs(source.selectedTraitIDs)
            end
            if source.player ~= nil then
                return FundingTraits.ResolveFromPlayer(source.player)
            end
            return FundingTraits.ResolveFromTraitIDs(source)
        end
        return FundingTraits.ResolveFromPlayer(source)
    end
    return mods
end

function Budget.ResetPriceCache()
    priceCache.revision = -1
    priceCache.entries = {}
    priceCache.marketSenseHydrated = false
end

local function currentMarketSenseRevision()
    if type(MarketSense) ~= "table" then return 0 end
    if type(MarketSense.GetPricingRevision) == "function" then
        local ok, rev = pcall(MarketSense.GetPricingRevision)
        if ok and tonumber(rev) then return tonumber(rev) end
    end
    local cfg = MarketSense.ItemRuntimeConfig
    return tonumber(cfg and cfg.pricingRevision) or 0
end

function Budget.EnsureMarketSenseReady()
    if type(MarketSense) ~= "table" then return false end
    if not priceCache.marketSenseHydrated then
        priceCache.marketSenseHydrated = true
        if type(MarketSense.EnsureRuntimeRegistryLoaded) == "function" then
            pcall(MarketSense.EnsureRuntimeRegistryLoaded, false)
        end
        -- Pre-game Character Creation runs before WorldReadiness fires; hydrate
        -- any staged Economy Studio pending policy so displayed prices match
        -- Day-1 world prices.
        local isLiveWorld = getWorld and getWorld() and getPlayer and getPlayer() ~= nil
        if not isLiveWorld then
            local okStore, PolicyStore = pcall(require, "MarketSense/Policy/MS_PolicyStore")
            local okEngine, PolicyEngine = pcall(require, "MarketSense/Policy/MS_PolicyEngine")
            if okStore and okEngine and type(PolicyStore) == "table"
                and type(PolicyEngine) == "table"
                and type(PolicyStore.LoadPending) == "function"
                and type(PolicyEngine.ApplyPolicy) == "function"
            then
                local pending = PolicyStore.LoadPending()
                if type(pending) == "table" then
                    pcall(PolicyEngine.ApplyPolicy, pending)
                elseif type(MarketSense.RefreshSandboxPolicy) == "function" then
                    pcall(MarketSense.RefreshSandboxPolicy)
                end
            elseif type(MarketSense.RefreshSandboxPolicy) == "function" then
                pcall(MarketSense.RefreshSandboxPolicy)
            end
        end
    end
    local rev = currentMarketSenseRevision()
    if priceCache.revision ~= rev then
        priceCache.revision = rev
        priceCache.entries = {}
    end
    return true
end

function Budget.IsSupportedVanillaTrait(id)
    local norm = normalizeVanillaID(id)
    return norm ~= "" and vanillaByNorm[norm] ~= nil
end

function Budget.GetVanillaTraitSpec(id)
    local norm = normalizeVanillaID(id)
    return norm ~= "" and vanillaByNorm[norm] or nil
end

function Budget.ListSupportedVanillaTraits()
    local output = {}
    local nativeMap = {}
    if CharacterTraitDefinition and CharacterTraitDefinition.getTraits then
        local list = CharacterTraitDefinition.getTraits()
        if list and list.size and list.get then
            for index = 0, list:size() - 1 do
                local trait = list:get(index)
                local traitType = trait and safeMethod(trait, "getType")
                local traitID = traitType and safeMethod(traitType, "getName")
                if traitID then
                    nativeMap[normalizeVanillaID(traitID)] = {
                        id = tostring(traitID),
                        label = tostring(safeMethod(trait, "getLabel") or traitID),
                        description = tostring(safeMethod(trait, "getDescription") or ""),
                        cost = tonumber(safeMethod(trait, "getCost")),
                    }
                end
            end
        end
    end
    for i = 1, #Budget.SUPPORTED_VANILLA_TRAITS do
        local spec = Budget.SUPPORTED_VANILLA_TRAITS[i]
        local native = nativeMap[spec.norm]
        local label = native and native.label or tr(spec.labelKey, spec.fallback)
        local desc = native and native.description ~= "" and native.description
            or tr(spec.descKey, "")
        local cost = native and native.cost ~= nil and math.floor(native.cost) or spec.cost
        output[#output + 1] = {
            id = native and native.id or spec.id,
            norm = spec.norm,
            label = label,
            description = desc,
            cost = cost,
            excludes = spec.excludes,
        }
    end
    return output
end

function Budget.GetVanillaTraitCost(id)
    local norm = normalizeVanillaID(id)
    local spec = vanillaByNorm[norm]
    if not spec then return 0, false end
    if CharacterTraitDefinition and CharacterTraitDefinition.getTraits then
        local list = CharacterTraitDefinition.getTraits()
        if list and list.size and list.get then
            for index = 0, list:size() - 1 do
                local trait = list:get(index)
                local traitType = trait and safeMethod(trait, "getType")
                local traitID = traitType and safeMethod(traitType, "getName")
                if traitID and normalizeVanillaID(traitID) == norm then
                    local nativeCost = tonumber(safeMethod(trait, "getCost"))
                    if nativeCost ~= nil then
                        return math.floor(nativeCost), true
                    end
                    break
                end
            end
        end
    end
    return spec.cost, true
end

function Budget.GetNPCTraitCost(id)
    if PNC.NPCTraits and type(PNC.NPCTraits.GetCost) == "function" then
        return PNC.NPCTraits.GetCost(id)
    end
    local def = PNC.NPCTraits and PNC.NPCTraits.GetDefinition
        and PNC.NPCTraits.GetDefinition(id) or nil
    return def and math.floor(tonumber(def.cost) or 0) or 0
end

function Budget.GetTraitCost(kind, id)
    if kind == "vanillaTrait" or kind == "vanilla" then
        local cost = Budget.GetVanillaTraitCost(id)
        return cost
    end
    return Budget.GetNPCTraitCost(id)
end

-- Progressive skill point cost per level above baseline:
--   Lv 1-2: 1 pt/level
--   Lv 3-4: 2 pts/level
--   Lv 5-6: 3 pts/level
--   Lv 7+:  4 pts/level
local function singleLevelCost(level)
    if level <= 0 then return 0 end
    if level <= 2 then return 1 end
    if level <= 4 then return 2 end
    if level <= 6 then return 3 end
    return 4
end
Internal.singleLevelCost = singleLevelCost

function Budget.GetSkillCost(skillID, targetLevel, baseLevel)
    local target = math.max(0, math.min(10, math.floor(tonumber(targetLevel) or 0)))
    local floor = math.max(0, math.min(10, math.floor(tonumber(baseLevel) or 0)))
    if target <= floor then return 0 end
    local total = 0
    for level = floor + 1, target do
        total = total + singleLevelCost(level)
    end
    return total
end

function Budget.GetSkillLevelDeltaCost(skillID, currentLevel, nextLevel, baseLevel)
    return Budget.GetSkillCost(skillID, nextLevel, baseLevel)
        - Budget.GetSkillCost(skillID, currentLevel, baseLevel)
end

function Budget.GetArchetypeBaseline(archetypeID)
    local id = string.lower(tostring(archetypeID or "general"))
    if id == "" then id = "general" end
    local preset = Budget.ARCHETYPE_BASELINES[id]
    if preset then
        local skills = {}
        for k, v in pairs(preset.skills or {}) do skills[k] = v end
        return { archetypeID = id, cost = preset.cost, skills = skills }
    end
    local skills = { Fitness = 4, Strength = 4 }
    local def = PNC.Archetypes and type(PNC.Archetypes.Get) == "function"
        and PNC.Archetypes.Get(id) or nil
    local bias = def and type(def.skillBias) == "table" and def.skillBias or nil
    if bias then
        local candidates = {}
        for rawSkill, spec in pairs(bias) do
            local skillID = normalizeSkillID(rawSkill)
            local minLevel = type(spec) == "table" and math.floor(tonumber(spec.min) or 0) or 0
            if skillID ~= "" and minLevel > 0 then
                candidates[#candidates + 1] = {
                    skillID = skillID,
                    level = math.min(3, minLevel),
                }
            end
        end
        PC_Util.sort(candidates, compareBaselineCandidates)
        local cost = 0
        for i = 1, math.min(2, #candidates) do
            local item = candidates[i]
            local prev = skills[item.skillID] or 0
            if item.level > prev then
                skills[item.skillID] = item.level
                cost = cost + (item.level - prev)
            elseif prev > 0 and item.level >= 3 then
                skills[item.skillID] = math.min(5, prev + 1)
                cost = cost + 1
            end
        end
        return {
            archetypeID = id,
            cost = math.min(5, cost),
            skills = skills,
        }
    end
    return { archetypeID = id, cost = 0, skills = skills }
end

function Budget.ApplyArchetypeBaselineToSkills(skillMap, archetypeID)
    local baseline = Budget.GetArchetypeBaseline(archetypeID)
    local merged = {}
    for skillID, lv in pairs(baseline.skills or {}) do
        merged[skillID] = lv
    end
    for rawSkill, rawLv in pairs(type(skillMap) == "table" and skillMap or {}) do
        local skillID = normalizeSkillID(rawSkill)
        local lv = math.max(0, math.min(10, math.floor(tonumber(rawLv) or 0)))
        if skillID ~= "" then
            local floor = merged[skillID] or 0
            if lv > floor then
                merged[skillID] = lv
            end
        end
    end
    return merged
end

return Budget
