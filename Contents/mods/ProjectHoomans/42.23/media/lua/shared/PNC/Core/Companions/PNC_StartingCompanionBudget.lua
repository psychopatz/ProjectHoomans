-- Single shared authority for Starting Companion build points and MarketSense
-- gear budgets. Consumed by both client character-creation UI and authoritative
-- server customization validation (SP and MP parity).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

require "PNC/Core/Base/PNC_Sandbox"
require "PNC/Core/Skills/PNC_SkillCatalog"
require "PNC/Core/Traits/PNC_NPCTraitRegistry"
require "PNC/Core/Traits/PNC_StartingCompanionFundingTraits"

PNC = PNC or {}
PNC.StartingCompanionBudget = PNC.StartingCompanionBudget or {}

local Budget = PNC.StartingCompanionBudget
local FundingTraits = PNC.StartingCompanionFundingTraits

Budget.VERSION = 2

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

local priceCache = {
    revision = -1,
    entries = {},
    marketSenseHydrated = false,
}

local function normalizeVanillaID(value)
    local text = string.lower(tostring(value or ""))
    text = string.gsub(text, "^base[%.:]", "")
    text = string.gsub(text, "[^%w]", "")
    return text
end

local function normalizeSkillID(value)
    if PNC.Skills and PNC.Skills.Curves and PNC.Skills.Curves.NormalizeSkillID then
        return PNC.Skills.Curves.NormalizeSkillID(value) or tostring(value or "")
    end
    return tostring(value or "")
end

local function safeMethod(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj)
    if not ok then return nil end
    return result
end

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

local function comparePriceDesc(left, right)
    if left.totalCost ~= right.totalCost then
        return left.totalCost > right.totalCost
    end
    return tostring(left.fullType or "") < tostring(right.fullType or "")
end

local function compareSkillCostDesc(left, right)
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
    if FundingTraits then
        if type(source) == "table" then
            if type(source.socialTraitIDs) == "table" then
                return FundingTraits.ResolveFromTraitIDs(source.socialTraitIDs)
            end
            if type(source.selectedTraitIDs) == "table" then
                return FundingTraits.ResolveFromTraitIDs(source.selectedTraitIDs)
            end
            if source.player ~= nil then
                local resolved = FundingTraits.ResolveFromPlayer(source.player)
                return resolved
            end
            return FundingTraits.ResolveFromTraitIDs(source)
        end
        local resolved = FundingTraits.ResolveFromPlayer(source)
        return resolved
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

local function findScriptItem(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    if ScriptManager and ScriptManager.instance and ScriptManager.instance.FindItem then
        local ok, item = pcall(ScriptManager.instance.FindItem, ScriptManager.instance, fullType)
        if ok and item then return item end
    end
    if getScriptManager then
        local sm = getScriptManager()
        if sm and sm.FindItem then
            local ok, item = pcall(sm.FindItem, sm, fullType)
            if ok and item then return item end
        elseif sm and sm.getItem then
            local ok, item = pcall(sm.getItem, sm, fullType)
            if ok and item then return item end
        end
    end
    return nil
end

local function isFunctionalClothingOrContainer(fullType, scriptItem, details)
    local lowerType = string.lower(tostring(fullType or ""))
    if string.find(lowerType, "bag", 1, true)
        or string.find(lowerType, "backpack", 1, true)
        or string.find(lowerType, "duffel", 1, true)
        or string.find(lowerType, "fannypack", 1, true)
        or string.find(lowerType, "satchel", 1, true)
        or string.find(lowerType, "holster", 1, true)
        or string.find(lowerType, "sheath", 1, true)
        or string.find(lowerType, "bulletproof", 1, true)
        or string.find(lowerType, "vest_bullet", 1, true)
        or string.find(lowerType, "armor", 1, true)
        or string.find(lowerType, "armour", 1, true)
        or string.find(lowerType, "helmet", 1, true)
        or string.find(lowerType, "gasmask", 1, true)
        or string.find(lowerType, "hazmat", 1, true)
        or string.find(lowerType, "firefighter", 1, true)
    then
        return true
    end
    if details and type(details) == "table" then
        local cat = tostring(details.category or "")
        if cat == "Container" or cat == "Weapon" or cat == "Tool" or cat == "Medical"
            or cat == "Food" or cat == "Beverage" or cat == "Liquid" or cat == "Electronics"
        then
            return true
        end
    end
    if not scriptItem then
        return false
    end
    local itemType = safeMethod(scriptItem, "getItemType")
    local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
    if typeStr == "Container" or typeStr == "Weapon" or typeStr == "WeaponPart"
        or (ItemType and (itemType == ItemType.CONTAINER or itemType == ItemType.WEAPON
            or itemType == ItemType.WEAPON_PART))
    then
        return true
    end
    local maxCap = tonumber(safeMethod(scriptItem, "getCapacity")) or 0
    if maxCap > 0 then return true end
    local biteDef = tonumber(safeMethod(scriptItem, "getBiteDefense")) or 0
    local scratchDef = tonumber(safeMethod(scriptItem, "getScratchDefense")) or 0
    local bulletDef = tonumber(safeMethod(scriptItem, "getBulletDefense")) or 0
    local insulation = tonumber(safeMethod(scriptItem, "getInsulation")) or 0
    if biteDef > 0 or scratchDef > 10 or bulletDef > 0 or insulation >= 0.75 then
        return true
    end
    local bodyLoc = string.lower(tostring(safeMethod(scriptItem, "getBodyLocation") or ""))
    if string.find(bodyLoc, "back", 1, true)
        or string.find(bodyLoc, "holster", 1, true)
        or string.find(bodyLoc, "fanny", 1, true)
        or string.find(bodyLoc, "belt", 1, true)
        or string.find(bodyLoc, "armor", 1, true)
        or string.find(bodyLoc, "ammo", 1, true)
        or string.find(bodyLoc, "webbing", 1, true)
    then
        return true
    end
    return false
end

local function isCosmeticClothingItem(fullType, scriptItem, details)
    if isFunctionalClothingOrContainer(fullType, scriptItem, details) then
        return false
    end
    if details and type(details) == "table" and tostring(details.category or "") == "Clothing" then
        return true
    end
    if scriptItem then
        local itemType = safeMethod(scriptItem, "getItemType")
        local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
        local bodyLoc = tostring(safeMethod(scriptItem, "getBodyLocation") or "")
        if typeStr == "Clothing"
            or (ItemType and itemType == ItemType.CLOTHING)
            or bodyLoc ~= ""
        then
            return true
        end
    end
    local lowerType = string.lower(tostring(fullType or ""))
    if string.find(lowerType, "tshirt", 1, true)
        or string.find(lowerType, "shirt", 1, true)
        or string.find(lowerType, "trousers", 1, true)
        or string.find(lowerType, "jeans", 1, true)
        or string.find(lowerType, "shoes", 1, true)
        or string.find(lowerType, "sneakers", 1, true)
        or string.find(lowerType, "socks", 1, true)
        or string.find(lowerType, "hat_", 1, true)
        or string.find(lowerType, "glasses", 1, true)
        or string.find(lowerType, "makeup", 1, true)
    then
        return true
    end
    return false
end

local function fallbackItemPrice(fullType, scriptItem)
    local lower = string.lower(tostring(fullType or ""))
    if string.find(lower, "shotgun", 1, true) or string.find(lower, "rifle", 1, true)
        or string.find(lower, "assault", 1, true) or string.find(lower, "katana", 1, true)
    then
        return 180
    end
    if string.find(lower, "pistol", 1, true) or string.find(lower, "revolver", 1, true)
        or string.find(lower, "machete", 1, true) or string.find(lower, "axe", 1, true)
    then
        return 110
    end
    if string.find(lower, "alice", 1, true) or string.find(lower, "big_hiking", 1, true)
        or string.find(lower, "military", 1, true) or string.find(lower, "bulletproof", 1, true)
    then
        return 140
    end
    if string.find(lower, "bag", 1, true) or string.find(lower, "backpack", 1, true)
        or string.find(lower, "duffel", 1, true)
    then
        return 65
    end
    if string.find(lower, "crowbar", 1, true) or string.find(lower, "baseballbat", 1, true)
        or string.find(lower, "sledgehammer", 1, true)
    then
        return 75
    end
    if scriptItem then
        local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
        if typeStr == "Weapon" then
            local maxDmg = tonumber(safeMethod(scriptItem, "getMaxDamage")) or 1
            return math.max(25, math.floor(maxDmg * 45 + 0.5))
        elseif typeStr == "Container" then
            local cap = tonumber(safeMethod(scriptItem, "getCapacity")) or 10
            return math.max(25, math.floor(cap * 4 + 0.5))
        elseif typeStr == "Food" then
            return 10
        elseif typeStr == "Clothing" then
            return 35
        end
    end
    return 15
end

function Budget.IsItemBlacklisted(fullType)
    if type(fullType) ~= "string" or fullType == "" then return false end
    Budget.EnsureMarketSenseReady()
    if type(MarketSense) == "table" then
        if type(MarketSense.IsItemBlacklisted) == "function" then
            local ok, blocked = pcall(MarketSense.IsItemBlacklisted, fullType)
            if ok and blocked == true then return true end
        end
        if MarketSense.RuntimeRules and type(MarketSense.RuntimeRules.shouldSkip) == "function" then
            local ok, skipped = pcall(MarketSense.RuntimeRules.shouldSkip, fullType)
            if ok and skipped == true then return true end
        end
    end
    return false
end

function Budget.GetItemPricing(fullType, options)
    if type(fullType) ~= "string" or fullType == "" then
        return {
            fullType = "",
            price = 0,
            marketPrice = 0,
            cosmeticFree = true,
            blacklisted = false,
            category = "Misc",
            source = "empty",
        }
    end
    options = type(options) == "table" and options or {}
    Budget.EnsureMarketSenseReady()
    local cached = priceCache.entries[fullType]
    if cached and options.ignoreCache ~= true then
        return cached
    end

    local scriptItem = findScriptItem(fullType)
    local blacklisted = Budget.IsItemBlacklisted(fullType)
    local details = nil
    local marketPrice = nil
    local source = "fallback"

    if type(MarketSense) == "table" then
        if type(MarketSense.GetPriceDetails) == "function" then
            local ok, d = pcall(MarketSense.GetPriceDetails, fullType, false)
            if ok and type(d) == "table" then
                details = d
                if tonumber(d.price) ~= nil then
                    marketPrice = math.max(0, math.floor(tonumber(d.price) + 0.5))
                    source = "marketsense"
                end
            end
        end
        if marketPrice == nil and type(MarketSense.GetPrice) == "function" then
            local ok, p = pcall(MarketSense.GetPrice, fullType)
            if ok and tonumber(p) ~= nil then
                marketPrice = math.max(0, math.floor(tonumber(p) + 0.5))
                source = "marketsense"
            end
        end
    end

    if not blacklisted and type(details) == "table" then
        local tagLists = { details.tags, details.expandedTags }
        for l = 1, 2 do
            local arr = tagLists[l]
            if type(arr) == "table" then
                for i = 1, #arr do
                    if arr[i] == "Trade.Unsellable" then
                        blacklisted = true
                        break
                    end
                end
            end
            if blacklisted then break end
        end
    end

    local cosmeticFree = isCosmeticClothingItem(fullType, scriptItem, details)
    if marketPrice == nil then
        marketPrice = cosmeticFree and 0 or fallbackItemPrice(fullType, scriptItem)
    end
    local finalPrice = cosmeticFree and 0 or math.max(0, marketPrice)

    local entry = {
        fullType = fullType,
        price = finalPrice,
        marketPrice = marketPrice,
        cosmeticFree = cosmeticFree,
        blacklisted = blacklisted,
        category = details and details.category or (scriptItem and tostring(safeMethod(scriptItem, "getDisplayCategory") or "Misc")) or "Misc",
        source = source,
    }
    priceCache.entries[fullType] = entry
    return entry
end

function Budget.GetItemPrice(fullType)
    return Budget.GetItemPricing(fullType).price
end

local function extractList(source)
    local output = {}
    local seen = {}
    if type(source) ~= "table" then return output end
    if #source > 0 then
        for i = 1, #source do
            local id = tostring(source[i] or "")
            if id ~= "" and not seen[id] then
                seen[id] = true
                output[#output + 1] = id
            end
        end
    else
        for key, enabled in pairs(source) do
            if enabled == true then
                local id = tostring(key or "")
                if id ~= "" and not seen[id] then
                    seen[id] = true
                    output[#output + 1] = id
                end
            end
        end
    end
    PC_Util.sort(output, PC_Util.compareStringAsc)
    return output
end

local function extractFields(source)
    if type(source) ~= "table" then
        return {
            archetypeID = "general",
            skills = {},
            npcTraits = {},
            vanillaTraits = {},
            startingItems = {},
            wornSlots = {},
        }
    end
    -- Canonical Blueprint shape: source.fields[...]
    if type(source.fields) == "table" then
        local f = source.fields
        local appearance = type(f.appearance) == "table" and f.appearance or {}
        local combinedNpc = {}
        local seenNpc = {}
        for _, id in ipairs(extractList(f["traits.npc"])) do
            if not seenNpc[id] then seenNpc[id] = true; combinedNpc[#combinedNpc + 1] = id end
        end
        for _, id in ipairs(extractList(f["traits.dynamic"])) do
            if not seenNpc[id] then seenNpc[id] = true; combinedNpc[#combinedNpc + 1] = id end
        end
        return {
            archetypeID = tostring(f.archetypeID or "general"),
            skills = type(f["skills.baseLevels"]) == "table" and f["skills.baseLevels"] or {},
            npcTraits = combinedNpc,
            vanillaTraits = extractList(f["traits.physiological"]),
            startingItems = type(f.startingItems) == "table" and f.startingItems or {},
            wornSlots = type(appearance.slots) == "table" and appearance.slots or {},
        }
    end
    -- Editor Draft shape
    local appearance = type(source.appearance) == "table" and source.appearance or {}
    local combinedNpc = {}
    local seenNpc = {}
    for _, id in ipairs(extractList(source.npcTraits)) do
        if not seenNpc[id] then seenNpc[id] = true; combinedNpc[#combinedNpc + 1] = id end
    end
    for _, id in ipairs(extractList(source.dynamicTraits)) do
        if not seenNpc[id] then seenNpc[id] = true; combinedNpc[#combinedNpc + 1] = id end
    end
    return {
        archetypeID = tostring(source.archetypeID or "general"),
        skills = type(source.skillLevels) == "table" and source.skillLevels or {},
        npcTraits = combinedNpc,
        vanillaTraits = extractList(source.vanillaTraits),
        startingItems = type(source.startingItems) == "table" and source.startingItems or {},
        wornSlots = type(appearance.slots) == "table" and appearance.slots or {},
    }
end

local function checkVanillaConflicts(vanillaTraits)
    local present = {}
    for i = 1, #vanillaTraits do
        present[normalizeVanillaID(vanillaTraits[i])] = vanillaTraits[i]
    end
    local conflicts = {}
    local seenPairs = {}
    for i = 1, #vanillaTraits do
        local norm = normalizeVanillaID(vanillaTraits[i])
        local spec = vanillaByNorm[norm]
        if spec and type(spec.excludes) == "table" then
            for j = 1, #spec.excludes do
                local otherNorm = spec.excludes[j]
                if present[otherNorm] then
                    local pairKey = norm < otherNorm and (norm .. "|" .. otherNorm) or (otherNorm .. "|" .. norm)
                    if not seenPairs[pairKey] then
                        seenPairs[pairKey] = true
                        conflicts[#conflicts + 1] = { left = vanillaTraits[i], right = present[otherNorm] }
                    end
                end
            end
        end
    end
    return conflicts
end

local function checkNPCConflicts(npcTraits)
    if not PNC.NPCTraits or type(PNC.NPCTraits.ResolveSet) ~= "function" then
        return {}
    end
    local _, conflicts = PNC.NPCTraits.ResolveSet(npcTraits)
    return conflicts or {}
end

function Budget.EvaluateBlueprint(source, options)
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    local playerMods = Budget.ResolvePlayerModifiers(options.playerModifiers or options.playerContext or options.player)
    local extracted = extractFields(source)
    local baseline = Budget.GetArchetypeBaseline(extracted.archetypeID)

    local skillCost = 0
    local skillRows = {}
    local skillViolations = {}
    for rawSkill, rawLevel in pairs(extracted.skills or {}) do
        local skillID = normalizeSkillID(rawSkill)
        local level = math.max(0, math.min(10, math.floor(tonumber(rawLevel) or 0)))
        local baseLv = baseline.skills[skillID] or 0
        if level > 0 or baseLv > 0 then
            local cost = Budget.GetSkillCost(skillID, level, baseLv)
            skillCost = skillCost + cost
            skillRows[#skillRows + 1] = {
                skillID = skillID,
                level = level,
                baseLevel = baseLv,
                cost = cost,
            }
            if cfg.enabled and level > cfg.maxSkillLevel and level > baseLv then
                skillViolations[#skillViolations + 1] = {
                    skillID = skillID,
                    level = level,
                    maxLevel = cfg.maxSkillLevel,
                }
            end
        end
    end
    PC_Util.sort(skillRows, compareSkillCostDesc)

    local positiveTraitCost = 0
    local rawNegativeRefund = 0
    local npcTraitRows = {}
    for i = 1, #extracted.npcTraits do
        local id = extracted.npcTraits[i]
        local cost = Budget.GetNPCTraitCost(id)
        if cost > 0 then
            positiveTraitCost = positiveTraitCost + cost
        elseif cost < 0 then
            rawNegativeRefund = rawNegativeRefund + math.abs(cost)
        end
        npcTraitRows[#npcTraitRows + 1] = { id = id, cost = cost }
    end

    local vanillaTraitRows = {}
    local unsupportedVanilla = {}
    for i = 1, #extracted.vanillaTraits do
        local id = extracted.vanillaTraits[i]
        local cost, supported = Budget.GetVanillaTraitCost(id)
        if not supported then
            unsupportedVanilla[#unsupportedVanilla + 1] = id
        else
            if cost > 0 then
                positiveTraitCost = positiveTraitCost + cost
            elseif cost < 0 then
                rawNegativeRefund = rawNegativeRefund + math.abs(cost)
            end
        end
        vanillaTraitRows[#vanillaTraitRows + 1] = {
            id = id,
            cost = cost,
            supported = supported,
        }
    end

    local npcConflicts = checkNPCConflicts(extracted.npcTraits)
    local vanillaConflicts = checkVanillaConflicts(extracted.vanillaTraits)

    local cappedNegRefund = math.min(rawNegativeRefund, math.max(0, cfg.maxNegTraitPoints))
    local effectiveBasePoints = math.max(0, cfg.basePoints + (tonumber(playerMods.pointsBonus) or 0))
    local pointsBudget = effectiveBasePoints + cappedNegRefund
    local pointsSpent = baseline.cost + skillCost + positiveTraitCost
    local pointsRemaining = pointsBudget - pointsSpent

    local gearCost = 0
    local gearItems = {}
    local blacklistedItems = {}

    for i = 1, #(extracted.startingItems or {}) do
        local item = extracted.startingItems[i]
        if type(item) == "table" and type(item.type) == "string" and item.type ~= "" then
            local stack = math.max(1, math.floor(tonumber(item.stack) or 1))
            local pricing = Budget.GetItemPricing(item.type)
            local total = pricing.price * stack
            gearCost = gearCost + total
            gearItems[#gearItems + 1] = {
                fullType = item.type,
                stack = stack,
                unitPrice = pricing.price,
                totalCost = total,
                cosmeticFree = pricing.cosmeticFree,
                sourceKind = "startingItems",
                index = i,
            }
            if cfg.enabled and pricing.blacklisted then
                blacklistedItems[#blacklistedItems + 1] = item.type
            end
        end
    end

    local wornKeys = {}
    for slotID in pairs(extracted.wornSlots or {}) do
        wornKeys[#wornKeys + 1] = tostring(slotID)
    end
    PC_Util.sort(wornKeys, PC_Util.compareStringAsc)
    for i = 1, #wornKeys do
        local slotID = wornKeys[i]
        local policy = extracted.wornSlots[slotID]
        if type(policy) == "table" and policy.mode == "item"
            and type(policy.type) == "string" and policy.type ~= ""
        then
            local pricing = Budget.GetItemPricing(policy.type)
            if pricing.price > 0 then
                gearCost = gearCost + pricing.price
                gearItems[#gearItems + 1] = {
                    fullType = policy.type,
                    stack = 1,
                    unitPrice = pricing.price,
                    totalCost = pricing.price,
                    cosmeticFree = false,
                    sourceKind = "worn",
                    slotID = slotID,
                }
            end
            if cfg.enabled and pricing.blacklisted then
                blacklistedItems[#blacklistedItems + 1] = policy.type
            end
        end
    end
    PC_Util.sort(gearItems, comparePriceDesc)

    local errors = {}
    if cfg.enabled then
        if pointsRemaining < 0 then
            errors[#errors + 1] = {
                code = "points_over_budget",
                overBy = -pointsRemaining,
                message = string.format("Over build point budget by %d pts", -pointsRemaining),
            }
        end
        if #skillViolations > 0 then
            errors[#errors + 1] = {
                code = "skill_cap_exceeded",
                skillID = skillViolations[1].skillID,
                level = skillViolations[1].level,
                maxLevel = cfg.maxSkillLevel,
                message = string.format("Skill %s exceeds max level %d",
                    tostring(skillViolations[1].skillID), cfg.maxSkillLevel),
            }
        end
        if #unsupportedVanilla > 0 then
            errors[#errors + 1] = {
                code = "unsupported_vanilla_trait",
                traitID = unsupportedVanilla[1],
                message = string.format("Unsupported companion trait: %s",
                    tostring(unsupportedVanilla[1])),
            }
        end
        if #npcConflicts > 0 or #vanillaConflicts > 0 then
            errors[#errors + 1] = {
                code = "trait_conflict",
                message = "Mutually exclusive traits selected",
            }
        end
        if #blacklistedItems > 0 then
            errors[#errors + 1] = {
                code = "blacklisted_item",
                item = blacklistedItems[1],
                message = string.format("Restricted item: %s", tostring(blacklistedItems[1])),
            }
        end
        if not cfg.sharedGearBudget then
            local slotGearCap = math.max(0, math.floor(cfg.gearBudgetPerCompanion * (tonumber(playerMods.gearMult) or 1.0) + 0.5)
                + (tonumber(options.slotGearBonus) or 0))
            if gearCost > slotGearCap then
                errors[#errors + 1] = {
                    code = "gear_over_budget",
                    overBy = gearCost - slotGearCap,
                    message = string.format("Over gear budget by $%d",
                        gearCost - slotGearCap),
                }
            end
        end
    end

    return {
        enabled = cfg.enabled,
        config = cfg,
        playerModifiers = playerMods,
        effectiveBasePoints = effectiveBasePoints,
        archetypeID = baseline.archetypeID,
        archetypeBaseline = baseline,
        archetypeCost = baseline.cost,
        skillCost = skillCost,
        skillRows = skillRows,
        skillViolations = skillViolations,
        positiveTraitCost = positiveTraitCost,
        rawNegativeRefund = rawNegativeRefund,
        cappedNegativeRefund = cappedNegRefund,
        negativeRefundCapped = rawNegativeRefund > cappedNegRefund,
        npcTraitRows = npcTraitRows,
        vanillaTraitRows = vanillaTraitRows,
        unsupportedVanilla = unsupportedVanilla,
        npcConflicts = npcConflicts,
        vanillaConflicts = vanillaConflicts,
        pointsBudget = pointsBudget,
        pointsSpent = pointsSpent,
        pointsRemaining = pointsRemaining,
        gearCost = gearCost,
        gearItems = gearItems,
        blacklistedItems = blacklistedItems,
        valid = #errors == 0,
        errors = errors,
    }
end

function Budget.EvaluateRoster(blueprintsByTraitID, activeTraitIDs, options)
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    local playerMods = Budget.ResolvePlayerModifiers(options.playerModifiers or options.playerContext or options.player)
    local order = {}
    if type(activeTraitIDs) == "table" and #activeTraitIDs > 0 then
        for i = 1, #activeTraitIDs do
            order[i] = activeTraitIDs[i]
        end
    else
        for traitID in pairs(blueprintsByTraitID or {}) do
            order[#order + 1] = tostring(traitID)
        end
        PC_Util.sort(order, PC_Util.compareStringAsc)
    end

    local slotCount = #order
    local slots = {}
    local totalGearSpent = 0
    local errors = {}
    local gearMult = tonumber(playerMods.gearMult) or 1.0
    local gearBonus = math.max(0, math.floor(tonumber(playerMods.gearBonus) or 0))
    local perSlotBonus = (not cfg.sharedGearBudget and slotCount > 0) and math.floor(gearBonus / slotCount) or 0
    local perSlotGearCap = math.max(0, math.floor(cfg.gearBudgetPerCompanion * gearMult + 0.5) + perSlotBonus)

    for i = 1, slotCount do
        local traitID = order[i]
        local bp = blueprintsByTraitID and blueprintsByTraitID[traitID] or nil
        local eval = Budget.EvaluateBlueprint(bp, {
            config = cfg,
            playerModifiers = playerMods,
            slotGearBonus = perSlotBonus,
        })
        slots[traitID] = eval
        totalGearSpent = totalGearSpent + eval.gearCost
        if cfg.enabled and not eval.valid then
            for j = 1, #eval.errors do
                local err = eval.errors[j]
                errors[#errors + 1] = {
                    traitID = traitID,
                    code = err.code,
                    message = err.message,
                }
            end
        end
    end

    local basePartyGear = math.floor((cfg.gearBudgetPerCompanion * slotCount) * gearMult + 0.5)
    local partyGearBudget = math.max(0, basePartyGear + gearBonus)
    local partyGearRemaining = partyGearBudget - totalGearSpent
    if cfg.enabled and cfg.sharedGearBudget and partyGearRemaining < 0 then
        errors[#errors + 1] = {
            code = "party_gear_over_budget",
            overBy = -partyGearRemaining,
            message = string.format("Party gear exceeds budget by $%d", -partyGearRemaining),
        }
    end

    -- Leftover unspent funds are awarded directly to the player on world start.
    -- Solo players with 0 companions who picked a Funding trait still receive
    -- their full trait cash injection (`gearBonus`).
    local unspentPlayerCash = 0
    if cfg.enabled and cfg.keepUnspentCash then
        if slotCount > 0 then
            unspentPlayerCash = math.max(0, partyGearRemaining)
        elseif gearBonus > 0 then
            unspentPlayerCash = gearBonus
        end
    elseif not cfg.enabled and gearBonus > 0 then
        unspentPlayerCash = gearBonus
    end

    return {
        enabled = cfg.enabled,
        config = cfg,
        playerModifiers = playerMods,
        slotCount = slotCount,
        order = order,
        slots = slots,
        perSlotGearCap = perSlotGearCap,
        partyGearBudget = partyGearBudget,
        partyGearSpent = totalGearSpent,
        partyGearRemaining = partyGearRemaining,
        unspentPlayerCash = unspentPlayerCash,
        valid = #errors == 0,
        errors = errors,
    }
end

function Budget.AvailableGearBudgetForSlot(rosterEval, traitID)
    if type(rosterEval) ~= "table" then
        return Budget.GetConfig().gearBudgetPerCompanion
    end
    local cfg = rosterEval.config or Budget.GetConfig()
    if not cfg.enabled then return math.huge end
    local slotEval = traitID and rosterEval.slots and rosterEval.slots[traitID] or nil
    local ownSpend = slotEval and slotEval.gearCost or 0
    if cfg.sharedGearBudget then
        return math.max(0, (tonumber(rosterEval.partyGearRemaining) or 0) + ownSpend)
    end
    return math.max(0, tonumber(rosterEval.perSlotGearCap) or tonumber(cfg.gearBudgetPerCompanion) or 0)
end

-- Auto-fit an editor draft to satisfy build points, skill caps, vanilla trait
-- whitelist, MarketSense blacklist, and available gear $. Mutates and returns
-- the draft plus a summary of changes made.
function Budget.AutoFitDraft(draft, availableGearBudget, options)
    if type(draft) ~= "table" then return draft, { changed = false } end
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    if not cfg.enabled then return draft, { changed = false } end

    local changed = false
    local baseline = Budget.GetArchetypeBaseline(draft.archetypeID)
    local gearLimit = tonumber(availableGearBudget)
    if gearLimit == nil then gearLimit = cfg.gearBudgetPerCompanion end

    -- 1. Strip unsupported vanilla traits and duplicate dynamicTraits
    if type(draft.dynamicTraits) == "table" then
        draft.npcTraits = type(draft.npcTraits) == "table" and draft.npcTraits or {}
        local seen = {}
        for _, id in ipairs(extractList(draft.npcTraits)) do seen[id] = true end
        for _, id in ipairs(extractList(draft.dynamicTraits)) do
            if not seen[id] then
                seen[id] = true
                draft.npcTraits[#draft.npcTraits + 1] = id
            end
        end
        draft.dynamicTraits = {}
        changed = true
    end

    if type(draft.vanillaTraits) == "table" then
        local cleanVanilla = {}
        local seenNorm = {}
        for _, id in ipairs(extractList(draft.vanillaTraits)) do
            local norm = normalizeVanillaID(id)
            local spec = vanillaByNorm[norm]
            if spec and not seenNorm[norm] then
                local conflict = false
                for _, ex in ipairs(spec.excludes or {}) do
                    if seenNorm[ex] then conflict = true; break end
                end
                if not conflict then
                    seenNorm[norm] = true
                    cleanVanilla[#cleanVanilla + 1] = id
                else
                    changed = true
                end
            else
                changed = true
            end
        end
        draft.vanillaTraits = cleanVanilla
    end

    if type(draft.npcTraits) == "table" and PNC.NPCTraits and PNC.NPCTraits.ResolveSet then
        local resolved = PNC.NPCTraits.ResolveSet(draft.npcTraits)
        local cleanNpc = extractList(resolved)
        if #cleanNpc ~= #extractList(draft.npcTraits) then changed = true end
        draft.npcTraits = cleanNpc
    end

    -- 2. Clamp skills to maxSkillLevel (keeping archetype floor)
    if type(draft.skillLevels) == "table" then
        for skillID, level in pairs(draft.skillLevels) do
            local norm = normalizeSkillID(skillID)
            local baseLv = baseline.skills[norm] or 0
            local maxAllowed = math.max(baseLv, cfg.maxSkillLevel)
            local num = math.floor(tonumber(level) or 0)
            if num > maxAllowed then
                draft.skillLevels[skillID] = maxAllowed
                changed = true
            end
        end
    end

    -- 3. Trim excess skills then excess positive traits until pointsRemaining >= 0
    local playerMods = Budget.ResolvePlayerModifiers(options.playerModifiers or options.playerContext or options.player)
    local eval = Budget.EvaluateBlueprint(draft, { config = cfg, playerModifiers = playerMods })
    local guard = 0
    while eval.pointsRemaining < 0 and guard < 128 do
        guard = guard + 1
        local trimmed = false
        -- First trim highest-level non-baseline skill by 1 level
        local bestSkill, bestLv = nil, 0
        for skillID, level in pairs(draft.skillLevels or {}) do
            local baseLv = baseline.skills[normalizeSkillID(skillID)] or 0
            local num = math.floor(tonumber(level) or 0)
            if num > baseLv and num > bestLv then
                bestSkill, bestLv = skillID, num
            end
        end
        if bestSkill then
            local nextLv = bestLv - 1
            local baseLv = baseline.skills[normalizeSkillID(bestSkill)] or 0
            draft.skillLevels[bestSkill] = nextLv > baseLv and nextLv or nil
            trimmed = true
            changed = true
        else
            -- Otherwise remove the most expensive positive trait
            local bestKind, bestId, bestCost = nil, nil, 0
            for _, id in ipairs(extractList(draft.npcTraits)) do
                local cost = Budget.GetNPCTraitCost(id)
                if cost > bestCost then bestKind, bestId, bestCost = "npc", id, cost end
            end
            for _, id in ipairs(extractList(draft.vanillaTraits)) do
                local cost = Budget.GetVanillaTraitCost(id)
                if cost > bestCost then bestKind, bestId, bestCost = "vanilla", id, cost end
            end
            if bestKind == "npc" and bestId then
                local nextList = {}
                for _, id in ipairs(extractList(draft.npcTraits)) do
                    if id ~= bestId then nextList[#nextList + 1] = id end
                end
                draft.npcTraits = nextList
                trimmed = true
                changed = true
            elseif bestKind == "vanilla" and bestId then
                local nextList = {}
                for _, id in ipairs(extractList(draft.vanillaTraits)) do
                    if id ~= bestId then nextList[#nextList + 1] = id end
                end
                draft.vanillaTraits = nextList
                trimmed = true
                changed = true
            elseif tostring(draft.archetypeID or "general") ~= "general" then
                draft.archetypeID = "general"
                baseline = Budget.GetArchetypeBaseline("general")
                trimmed = true
                changed = true
            end
        end
        if not trimmed then break end
        eval = Budget.EvaluateBlueprint(draft, { config = cfg, playerModifiers = playerMods })
    end

    -- 4. Remove blacklisted items and trim most expensive gear until gearCost <= gearLimit
    if type(draft.startingItems) == "table" then
        local kept = {}
        for i = 1, #draft.startingItems do
            local item = draft.startingItems[i]
            if type(item) == "table" and not Budget.IsItemBlacklisted(item.type) then
                kept[#kept + 1] = item
            else
                changed = true
            end
        end
        draft.startingItems = kept
    end
    if type(draft.appearance) == "table" and type(draft.appearance.slots) == "table" then
        for slotID, policy in pairs(draft.appearance.slots) do
            if type(policy) == "table" and policy.mode == "item"
                and Budget.IsItemBlacklisted(policy.type)
            then
                draft.appearance.slots[slotID] = { mode = "none" }
                changed = true
            end
        end
    end

    eval = Budget.EvaluateBlueprint(draft, { config = cfg, playerModifiers = playerMods })
    guard = 0
    while eval.gearCost > gearLimit and guard < 128 do
        guard = guard + 1
        local top = eval.gearItems[1]
        if not top or top.totalCost <= 0 then break end
        if top.sourceKind == "startingItems" and type(draft.startingItems) == "table"
            and draft.startingItems[top.index]
        then
            local item = draft.startingItems[top.index]
            local stack = math.max(1, math.floor(tonumber(item.stack) or 1))
            if stack > 1 then
                item.stack = stack - 1
            else
                table.remove(draft.startingItems, top.index)
            end
            changed = true
        elseif top.sourceKind == "worn" and draft.appearance and draft.appearance.slots then
            draft.appearance.slots[top.slotID] = { mode = "none" }
            changed = true
        else
            break
        end
        eval = Budget.EvaluateBlueprint(draft, { config = cfg, playerModifiers = playerMods })
    end

    if changed then
        draft.authoredFields = draft.authoredFields or {}
        draft.authoredFields.skillLevels = true
        draft.authoredFields.npcTraits = true
        draft.authoredFields.vanillaTraits = true
        draft.authoredFields.dynamicTraits = true
        draft.authoredFields.startingItems = true
        draft.runtimeRecord = nil
        draft._dirty = true
    end
    return draft, { changed = changed, evaluation = eval }
end

-- Deterministic budget-aware attribute generator for companion mode dice rolls.
function Budget.GenerateAttributes(draft, seed, options)
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    local playerMods = Budget.ResolvePlayerModifiers(options.playerModifiers or options.playerContext or options.player)
    local Identity = PNC.Identity
    local function pickIdx(salt, n)
        if n <= 0 then return 1 end
        if Identity and Identity.Index then
            return Identity.Index(seed, salt, n)
        end
        return (math.abs(math.floor(tonumber(seed) or 1)) % n) + 1
    end
    local function rotated(list, salt)
        local out = {}
        local n = #list
        if n == 0 then return out end
        local offset = pickIdx(salt, n) - 1
        for i = 1, n do out[i] = list[(offset + i - 1) % n + 1] end
        return out
    end

    local baseline = Budget.GetArchetypeBaseline(draft.archetypeID)
    draft.skillLevels = {}
    draft.npcTraits = {}
    draft.vanillaTraits = {}
    draft.dynamicTraits = {}

    local npcNeg, npcPos, npcNeutral = {}, {}, {}
    for _, def in ipairs(PNC.NPCTraits and PNC.NPCTraits.GetDefinitions and PNC.NPCTraits.GetDefinitions() or {}) do
        local cost = math.floor(tonumber(def.cost) or 0)
        if cost < 0 then npcNeg[#npcNeg + 1] = def
        elseif cost > 0 then npcPos[#npcPos + 1] = def
        else npcNeutral[#npcNeutral + 1] = def end
    end
    local vanNeg, vanPos = {}, {}
    for _, spec in ipairs(Budget.ListSupportedVanillaTraits()) do
        if spec.cost < 0 then vanNeg[#vanNeg + 1] = spec
        elseif spec.cost > 0 then vanPos[#vanPos + 1] = spec end
    end

    local negTarget = cfg.enabled and math.min(cfg.maxNegTraitPoints, pickIdx("neg_target", 6) + 1) or 4
    local negEarned = 0
    local npcSelected = {}
    local vanSelected = {}

    local function canAddNPC(id)
        local test = {}
        for i = 1, #npcSelected do test[i] = npcSelected[i] end
        test[#test + 1] = id
        local resolved, conflicts = PNC.NPCTraits.ResolveSet(test)
        return resolved[id] == true and #(conflicts or {}) == 0
    end
    local function canAddVanilla(id)
        local test = {}
        for i = 1, #vanSelected do test[i] = vanSelected[i] end
        test[#test + 1] = id
        return #checkVanillaConflicts(test) == 0
    end

    -- 1. Pick 1-2 negative traits (mix of NPC & simulated vanilla)
    for _, def in ipairs(rotated(npcNeg, "roll_npc_neg")) do
        if #npcSelected >= 1 or negEarned >= negTarget then break end
        if canAddNPC(def.id) then
            npcSelected[#npcSelected + 1] = def.id
            negEarned = negEarned + math.abs(def.cost)
        end
    end
    if negEarned < negTarget then
        for _, spec in ipairs(rotated(vanNeg, "roll_van_neg")) do
            if #vanSelected >= 1 then break end
            if math.abs(spec.cost) <= math.max(4, cfg.maxNegTraitPoints) and canAddVanilla(spec.id) then
                vanSelected[#vanSelected + 1] = spec.id
                negEarned = negEarned + math.abs(spec.cost)
            end
        end
    end

    local cappedNeg = cfg.enabled and math.min(negEarned, cfg.maxNegTraitPoints) or negEarned
    local effectiveBase = math.max(0, cfg.basePoints + (tonumber(playerMods.pointsBonus) or 0))
    local remainingPts = (effectiveBase + cappedNeg) - baseline.cost

    -- 2. Spend part of points on 1 positive NPC trait + optionally 1 positive vanilla or flavor trait
    for _, def in ipairs(rotated(npcPos, "roll_npc_pos")) do
        if def.cost <= remainingPts and canAddNPC(def.id) then
            npcSelected[#npcSelected + 1] = def.id
            remainingPts = remainingPts - def.cost
            break
        end
    end
    if remainingPts >= 4 and pickIdx("roll_want_van_pos", 2) == 1 then
        for _, spec in ipairs(rotated(vanPos, "roll_van_pos")) do
            if spec.cost <= remainingPts and canAddVanilla(spec.id) then
                vanSelected[#vanSelected + 1] = spec.id
                remainingPts = remainingPts - spec.cost
                break
            end
        end
    elseif #npcNeutral > 0 and pickIdx("roll_want_flavor", 2) == 1 then
        for _, def in ipairs(rotated(npcNeutral, "roll_npc_neutral")) do
            if canAddNPC(def.id) then
                npcSelected[#npcSelected + 1] = def.id
                break
            end
        end
    end

    -- 3. Spend remaining points on skills up to maxSkillLevel
    local allSkills = {}
    for _, group in ipairs(PNC.SkillCatalog and PNC.SkillCatalog.GetGroups and PNC.SkillCatalog.GetGroups() or {}) do
        for _, s in ipairs(group.skills or {}) do allSkills[#allSkills + 1] = s.id end
    end
    PC_Util.sort(allSkills, PC_Util.compareStringAsc)
    local chosenSkills = {}
    for _, id in ipairs(rotated(allSkills, "roll_skills")) do
        if #chosenSkills >= 4 then break end
        chosenSkills[#chosenSkills + 1] = id
    end

    local maxLv = cfg.enabled and cfg.maxSkillLevel or 6
    local guard = 0
    while remainingPts > 0 and #chosenSkills > 0 and guard < 40 do
        guard = guard + 1
        local progressed = false
        for i = 1, #chosenSkills do
            local skillID = chosenSkills[i]
            local baseLv = baseline.skills[skillID] or 0
            local curLv = math.max(baseLv, draft.skillLevels[skillID] or 0)
            if curLv < maxLv then
                local stepCost = singleLevelCost(curLv + 1)
                if stepCost <= remainingPts then
                    draft.skillLevels[skillID] = curLv + 1
                    remainingPts = remainingPts - stepCost
                    progressed = true
                end
            end
        end
        if not progressed then break end
    end

    draft.npcTraits = npcSelected
    draft.vanillaTraits = vanSelected
    draft.dynamicTraits = {}
    draft.authoredFields = draft.authoredFields or {}
    draft.authoredFields.skillLevels = true
    draft.authoredFields.npcTraits = true
    draft.authoredFields.vanillaTraits = true
    draft.authoredFields.dynamicTraits = true
    return draft
end

return Budget
