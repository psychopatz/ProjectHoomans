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
Budget.Internal = Budget.Internal or {}
local Internal = Budget.Internal

Budget.VERSION = 2

require "PNC/Core/Companions/PNC_StartingCompanionBudget_Catalog"
require "PNC/Core/Companions/PNC_StartingCompanionBudget_Pricing"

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
Internal.extractList = extractList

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
Internal.extractFields = extractFields

local function checkVanillaConflicts(vanillaTraits)
    local normalizeVanillaID = Internal.normalizeVanillaID
    local vanillaByNorm = Internal.vanillaByNorm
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
Internal.checkVanillaConflicts = checkVanillaConflicts

local function checkNPCConflicts(npcTraits)
    if not PNC.NPCTraits or type(PNC.NPCTraits.ResolveSet) ~= "function" then
        return {}
    end
    local _, conflicts = PNC.NPCTraits.ResolveSet(npcTraits)
    return conflicts or {}
end
Internal.checkNPCConflicts = checkNPCConflicts

function Budget.EvaluateBlueprint(source, options)
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    local playerMods = Budget.ResolvePlayerModifiers(options.playerModifiers or options.playerContext or options.player)
    local extracted = extractFields(source)
    local baseline = Budget.GetArchetypeBaseline(extracted.archetypeID)
    local normalizeSkillID = Internal.normalizeSkillID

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
    PC_Util.sort(skillRows, Internal.compareSkillCostDesc)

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
    PC_Util.sort(gearItems, Internal.comparePriceDesc)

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

require "PNC/Core/Companions/PNC_StartingCompanionBudget_AutoFit"

return Budget
