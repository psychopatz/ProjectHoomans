-- Draft auto-fitting and deterministic budget-aware attribute generation
-- for Starting Companion creation.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.StartingCompanionBudget = PNC.StartingCompanionBudget or {}

local Budget = PNC.StartingCompanionBudget
Budget.Internal = Budget.Internal or {}
local Internal = Budget.Internal

-- Auto-fit an editor draft to satisfy build points, skill caps, vanilla trait
-- whitelist, MarketSense blacklist, and available gear $. Mutates and returns
-- the draft plus a summary of changes made.
function Budget.AutoFitDraft(draft, availableGearBudget, options)
    if type(draft) ~= "table" then return draft, { changed = false } end
    options = type(options) == "table" and options or {}
    local cfg = options.config or Budget.GetConfig(options.configOverrides)
    if not cfg.enabled then return draft, { changed = false } end

    local extractList = Internal.extractList
    local normalizeVanillaID = Internal.normalizeVanillaID
    local normalizeSkillID = Internal.normalizeSkillID
    local vanillaByNorm = Internal.vanillaByNorm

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
    local checkVanillaConflicts = Internal.checkVanillaConflicts
    local singleLevelCost = Internal.singleLevelCost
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
