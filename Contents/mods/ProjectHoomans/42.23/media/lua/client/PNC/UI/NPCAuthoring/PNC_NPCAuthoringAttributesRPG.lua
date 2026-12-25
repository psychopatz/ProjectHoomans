-- Interactive 2-column RPG sheet for Starting Companion attributes:
--   Left:  Categorized inline skill pip bars with direct [-] / [+] controls
--   Right: Live selected traits (1-click remove) + searchable/filterable trait catalog (1-click add)
-- Kahlua2-safe Lua 5.1 (uses PC_Util.sort with static comparators).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Window = ISPNCNPCAuthoringEditor
local I, UI = Window.Internal, PsychopatzCore.UI
local L, tr = UI.Layout, I.tr
local Theme = UI.Theme

local SKILL_TABS = {
    { id = "all", labelKey = "UI_PNC_RPG_CatAll", fallback = "All" },
    { id = "body", labelKey = "UI_PNC_RPG_CatBody", fallback = "Body" },
    { id = "combat", labelKey = "UI_PNC_RPG_CatCombat", fallback = "Combat" },
    { id = "craft", labelKey = "UI_PNC_RPG_CatCraft", fallback = "Craft" },
    { id = "survival", labelKey = "UI_PNC_RPG_CatSurvival", fallback = "Survival" },
}

local TRAIT_FILTERS = {
    { id = "all", labelKey = "UI_PNC_RPG_TraitAll", fallback = "All" },
    { id = "neg", labelKey = "UI_PNC_RPG_TraitNeg", fallback = "Neg (+pts)" },
    { id = "pos", labelKey = "UI_PNC_RPG_TraitPos", fallback = "Pos (-pts)" },
    { id = "survival", labelKey = "UI_PNC_RPG_TraitSurvival", fallback = "Survival" },
}

local GROUP_TO_TAB = {
    Passive = "body",
    CombatFirearms = "combat",
    CombatMelee = "combat",
    Crafting = "craft",
    Farming = "survival",
    Fishing = "survival",
    Medical = "survival",
}

local function formatPoints(cost)
    cost = math.floor(tonumber(cost) or 0)
    if cost > 0 then return "-" .. tostring(cost) .. " pts" end
    if cost < 0 then return "+" .. tostring(math.abs(cost)) .. " pts" end
    return "0 pts"
end

local function compareSkillRows(left, right)
    if left.currentLevel ~= right.currentLevel then
        return left.currentLevel > right.currentLevel
    end
    if left.baseLevel ~= right.baseLevel then
        return left.baseLevel > right.baseLevel
    end
    return string.lower(left.label) < string.lower(right.label)
end

local function compareAvailableTraits(left, right)
    if left.conflict ~= right.conflict then
        return not left.conflict
    end
    if left.cost ~= right.cost then
        return left.cost < right.cost
    end
    return string.lower(left.label) < string.lower(right.label)
end

local function compareSelectedTraits(left, right)
    if left.cost ~= right.cost then
        return left.cost > right.cost
    end
    return string.lower(left.label) < string.lower(right.label)
end

local function makeList(parent, itemHeight, drawFn)
    local list = UI.CreateList(parent, { itemHeight = itemHeight, doDrawItem = drawFn })
    list.pncSmallFont = true
    if list.setFont then list:setFont(UIFont.Small, 4) end
    return list
end

local function setListHoverTooltip(list, tooltipFn)
    local origMove = list.onMouseMove
    list.onMouseMove = function(control, x, y)
        if origMove then origMove(control, x, y) end
        local idx = control.rowAt and control:rowAt(x, y)
        local entry = idx and control.items and control.items[idx]
        control.tooltip = entry and entry.item and tooltipFn(entry.item) or nil
    end
end

local function setTabButtonStyle(button, active)
    PNC.NPCAuthoringFields.SelectButton(button, active == true, true)
end

local function normalizeVanilla(id)
    local s = string.lower(tostring(id or ""))
    s = string.gsub(s, "^base[%.:]", "")
    s = string.gsub(s, "[^%w]", "")
    return s
end

local function buildSelectedSets(draft)
    local npcSet, vanSet = {}, {}
    if type(draft) ~= "table" then return npcSet, vanSet end
    for _, id in ipairs(I.collectionIDs(draft.npcTraits)) do
        local norm = PNC.NPCTraits and PNC.NPCTraits.NormalizeID and PNC.NPCTraits.NormalizeID(id) or id
        npcSet[norm] = true
    end
    for _, id in ipairs(I.collectionIDs(draft.vanillaTraits)) do
        vanSet[normalizeVanilla(id)] = true
    end
    return npcSet, vanSet
end

local function hasNPCConflict(npcSet, candidateID)
    if not PNC.NPCTraits or not PNC.NPCTraits.GetDefinition then return false end
    local def = PNC.NPCTraits.GetDefinition(candidateID)
    if not def then return false end
    for _, ex in ipairs(def.excludes or {}) do
        if npcSet[ex] then return true end
    end
    for activeID in pairs(npcSet) do
        local activeDef = PNC.NPCTraits.GetDefinition(activeID)
        if activeDef then
            for _, ex in ipairs(activeDef.excludes or {}) do
                if ex == def.id then return true end
            end
        end
    end
    return false
end

local function hasVanillaConflict(vanSet, candidateID)
    local Budget = PNC.StartingCompanionBudget
    if not Budget or not Budget.GetVanillaTraitSpec then return false end
    local spec = Budget.GetVanillaTraitSpec(candidateID)
    if not spec then return false end
    for _, ex in ipairs(spec.excludes or {}) do
        if vanSet[ex] then return true end
    end
    return false
end

function Window:rpgSetSkillLevel(skillID, targetLevel)
    if not self.draft or self:fieldCapability("skills.baseLevels").editable == false then return end
    local Budget = PNC.StartingCompanionBudget
    local budgetOn = Budget and Budget.GetConfig().enabled == true
    local base = Budget and Budget.GetArchetypeBaseline(self.draft.archetypeID) or { skills = {} }
    local floor = base.skills[skillID] or 0
    local maxLv = budgetOn and math.max(floor, Budget.GetConfig().maxSkillLevel) or 10
    targetLevel = math.max(floor, math.min(maxLv, math.floor(tonumber(targetLevel) or floor)))

    self.draft.skillLevels = type(self.draft.skillLevels) == "table" and self.draft.skillLevels or {}
    if targetLevel <= floor then
        self.draft.skillLevels[skillID] = nil
    else
        self.draft.skillLevels[skillID] = targetLevel
    end
    self.draft.authoredFields = self.draft.authoredFields or {}
    self.draft.authoredFields.skillLevels = true
    self.draft._dirty = true
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
end

function Window:rpgAddTrait(kind, id)
    if not self.draft then return end
    local fieldID = kind == "vanilla" and "traits.physiological" or "traits.npc"
    if self:fieldCapability(fieldID).editable == false then return end
    local field = kind == "vanilla" and "vanillaTraits" or "npcTraits"
    local list = I.collectionIDs(self.draft[field])
    for i = 1, #list do
        if list[i] == id then return end
    end
    local ok, reason = I.Model.TryAddTrait(self.draft, kind, id)
    if not ok then
        self:setStatus(tostring(reason or "trait rejected"):gsub("_", " "))
        return
    end
    self.draft.authoredFields = self.draft.authoredFields or {}
    self.draft.authoredFields[field] = true
    self.draft._dirty = true
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
end

function Window:rpgRemoveTrait(kind, id)
    if not self.draft then return end
    local fieldID = kind == "vanilla" and "traits.physiological" or "traits.npc"
    if self:fieldCapability(fieldID).editable == false then return end
    local field = kind == "vanilla" and "vanillaTraits" or "npcTraits"
    self.draft[field] = I.removeCollection(self.draft[field], id)
    self.draft.authoredFields = self.draft.authoredFields or {}
    self.draft.authoredFields[field] = true
    self.draft._dirty = true
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
end

local function drawSkillRow(list, y, entry, alternate)
    local row = entry.item
    if not row then return y + list.itemheight end
    local h = list.itemheight
    local w = list:getWidth()
    local selected = list.selected == entry.index
    UI.DrawListSelection(list, y, h, selected, alternate)

    local btnSize = math.min(22, h - 6)
    local padR = 14
    local costW = 34
    local plusX = w - padR - btnSize
    local minusX = plusX - btnSize - 4
    local costX = minusX - costW - 4
    local lvlW = 34
    local lvlX = costX - lvlW - 2
    local nameW = math.max(70, math.min(118, w * 0.30))
    local barX = nameW + 6
    local barW = math.max(36, lvlX - barX - 6)

    -- Cache hit-test rects on row for crisp click handling
    row._minusX, row._minusW = minusX, btnSize
    row._plusX, row._plusW = plusX, btnSize

    local textY = y + math.floor((h - 15) / 2)
    local nameCol = row.currentLevel > 0 and Theme.colors.text or Theme.colors.textMuted
    list:drawText(L.Ellipsize(row.label, UIFont.Small, nameW - 6), 8, textY,
        nameCol.r, nameCol.g, nameCol.b, 1, UIFont.Small)

    -- Segmented pip bar (Cyan = Archetype Base, Green = Bought, Dark = Open)
    local pips = math.max(1, row.maxLevel or 6)
    local pipGap = 2
    local pipW = math.max(4, math.floor((barW - pipGap * (pips - 1)) / pips))
    local pipH = math.max(8, h - 14)
    local pipY = y + math.floor((h - pipH) / 2)
    for p = 1, pips do
        local px = barX + (p - 1) * (pipW + pipGap)
        if p <= row.baseLevel then
            list:drawRect(px, pipY, pipW, pipH, 0.95, 0.24, 0.68, 0.86)
        elseif p <= row.currentLevel then
            list:drawRect(px, pipY, pipW, pipH, 0.95, 0.34, 0.86, 0.54)
        else
            list:drawRect(px, pipY, pipW, pipH, 0.75, 0.14, 0.18, 0.21)
        end
        list:drawRectBorder(px, pipY, pipW, pipH, 0.55, 0.25, 0.32, 0.36)
    end

    -- Level readout
    list:drawText("Lv " .. tostring(row.currentLevel), lvlX, textY,
        0.86, 0.92, 0.94, 1, UIFont.Small)

    -- Next-level point cost hint
    if row.budgetOn and row.canAdd and row.nextCost > 0 then
        local cr, cg, cb = 0.62, 0.82, 0.72
        if not row.affordable then cr, cg, cb = 0.95, 0.45, 0.45 end
        list:drawTextRight(tostring(row.nextCost) .. "pt", costX + costW, textY, cr, cg, cb, 1, UIFont.Small)
    elseif row.baseLevel > 0 and row.currentLevel <= row.baseLevel then
        list:drawTextRight(tr("UI_PNC_Authoring_BaseSkill", "Base"), costX + costW, textY, 0.42, 0.78, 0.92, 0.9, UIFont.Small)
    end

    -- [-] button
    local btnY = y + math.floor((h - btnSize) / 2)
    local mAlpha = row.canSub and 0.95 or 0.30
    list:drawRect(minusX, btnY, btnSize, btnSize, mAlpha, 0.14, 0.18, 0.22)
    list:drawRectBorder(minusX, btnY, btnSize, btnSize, mAlpha, 0.36, 0.45, 0.50)
    list:drawTextCentre("-", minusX + btnSize / 2, btnY + math.floor((btnSize - 15) / 2),
        0.92, 0.95, 0.95, mAlpha, UIFont.Small)

    -- [+] button
    local pAlpha = row.canAdd and 0.95 or 0.30
    local pr, pg, pb = 0.14, 0.30, 0.24
    if row.canAdd and row.budgetOn and not row.affordable then
        pr, pg, pb = 0.32, 0.14, 0.14
    end
    list:drawRect(plusX, btnY, btnSize, btnSize, pAlpha, pr, pg, pb)
    list:drawRectBorder(plusX, btnY, btnSize, btnSize, pAlpha, 0.36, 0.56, 0.48)
    list:drawTextCentre("+", plusX + btnSize / 2, btnY + math.floor((btnSize - 15) / 2),
        0.94, 0.98, 0.95, pAlpha, UIFont.Small)

    return y + h
end

local function drawSelectedTraitRow(list, y, entry, alternate)
    local row = entry.item
    if not row then return y + list.itemheight end
    local h = list.itemheight
    local w = list:getWidth()
    UI.DrawListSelection(list, y, h, list.selected == entry.index, alternate)
    local textY = y + math.floor((h - 15) / 2)
    local xBtn = w - 28
    list:drawText(L.Ellipsize(row.label, UIFont.Small, math.max(60, w - 104)), 8, textY,
        0.92, 0.95, 0.96, 1, UIFont.Small)
    if row.costLabel then
        local r, g, b = 0.72, 0.78, 0.82
        if row.cost > 0 then r, g, b = 0.96, 0.48, 0.46
        elseif row.cost < 0 then r, g, b = 0.46, 0.92, 0.62 end
        list:drawTextRight(row.costLabel, xBtn - 8, textY, r, g, b, 1, UIFont.Small)
    end
    local btnSize = math.min(20, h - 6)
    local btnY = y + math.floor((h - btnSize) / 2)
    list:drawRect(xBtn, btnY, btnSize, btnSize, 0.85, 0.26, 0.14, 0.14)
    list:drawRectBorder(xBtn, btnY, btnSize, btnSize, 0.9, 0.58, 0.30, 0.30)
    list:drawTextCentre("x", xBtn + btnSize / 2, btnY + math.floor((btnSize - 15) / 2),
        0.98, 0.85, 0.85, 1, UIFont.Small)
    return y + h
end

local function drawAvailableTraitRow(list, y, entry, alternate)
    local row = entry.item
    if not row then return y + list.itemheight end
    local h = list.itemheight
    local w = list:getWidth()
    UI.DrawListSelection(list, y, h, list.selected == entry.index, alternate)
    local textY = y + math.floor((h - 15) / 2)
    local alpha = row.conflict and 0.42 or 1.0
    local prefix = row.conflict and "  " or "+ "
    list:drawText(L.Ellipsize(prefix .. row.label, UIFont.Small, math.max(60, w - 92)), 6, textY,
        0.90, 0.94, 0.95, alpha, UIFont.Small)
    if row.conflict then
        list:drawTextRight(tr("UI_PNC_RPG_Conflict", "Conflict"), w - 14, textY, 0.85, 0.48, 0.42, 0.75, UIFont.Small)
    elseif row.costLabel then
        local r, g, b = 0.72, 0.78, 0.82
        if row.cost > 0 then r, g, b = 0.96, 0.48, 0.46
        elseif row.cost < 0 then r, g, b = 0.46, 0.92, 0.62 end
        list:drawTextRight(row.costLabel, w - 14, textY, r, g, b, 1, UIFont.Small)
    end
    return y + h
end

function Window:buildCompanionRPGSheet()
    if self.presentationMode ~= "companion" then return end
    local page = self.pages.attributes
    self.rpgSkillTab = "all"
    self.rpgTraitFilter = "all"
    self.rpgTraitQuery = ""

    self.rpgArchetypeHeader = I.addLabel(page, "")
    self.rpgSkillHeader = I.addLabel(page, tr("UI_PNC_UniqueNPCEditor_Skills", "Skills"))
    self.rpgSkillLegend = I.addLabel(page, tr("UI_PNC_RPG_SkillLegend", "Cyan: Base  |  Green: Bought"))

    self.rpgSkillTabButtons = {}
    for i = 1, #SKILL_TABS do
        local spec = SKILL_TABS[i]
        local btn = UI.CreateButton(page, {
            title = tr(spec.labelKey, spec.fallback),
            target = self,
            variant = "quiet",
            onclick = function(target)
                target.rpgSkillTab = spec.id
                target:refreshCompanionRPGSheet()
            end,
        })
        btn.rpgTabID = spec.id
        self.rpgSkillTabButtons[i] = btn
    end

    self.rpgSkillList = makeList(page, 28, drawSkillRow)
    local origSkillDown = self.rpgSkillList.onMouseDown
    self.rpgSkillList.onMouseDown = function(control, x, y)
        if origSkillDown then origSkillDown(control, x, y) end
        local idx = control.rowAt and control:rowAt(x, y)
        local entry = idx and control.items and control.items[idx]
        local row = entry and entry.item
        if not row then return end
        if row._minusX and x >= row._minusX - 2 and x <= row._minusX + row._minusW + 2 then
            if row.canSub then self:rpgSetSkillLevel(row.skillID, row.currentLevel - 1) end
        elseif row._plusX and x >= row._plusX - 2 and x <= row._plusX + row._plusW + 2 then
            if row.canAdd then self:rpgSetSkillLevel(row.skillID, row.currentLevel + 1) end
        end
    end
    setListHoverTooltip(self.rpgSkillList, function(row)
        local lines = {
            row.label .. "  (Lv " .. tostring(row.currentLevel) .. " / " .. tostring(row.maxLevel) .. ")",
        }
        if row.baseLevel > 0 then
            lines[#lines + 1] = "Archetype base: Lv " .. tostring(row.baseLevel) .. " (protected)"
        end
        if row.spentCost > 0 then
            lines[#lines + 1] = "Points spent: -" .. tostring(row.spentCost) .. " pts"
        end
        if row.canAdd and row.budgetOn then
            lines[#lines + 1] = "Next level cost: -" .. tostring(row.nextCost) .. " pts"
        end
        lines[#lines + 1] = "Click [-] or [+] to adjust."
        return table.concat(lines, "\n")
    end)

    self.rpgSelectedHeader = I.addLabel(page, tr("UI_PNC_RPG_SelectedTraits", "Selected Traits"))
    self.rpgSelectedEmpty = I.addLabel(page, tr("UI_PNC_RPG_NoTraits", "No traits selected - pick below"))
    self.rpgSelectedList = makeList(page, 26, drawSelectedTraitRow)
    self.rpgSelectedList:setOnMouseDownFunction(self, function(target, row)
        if row then target:rpgRemoveTrait(row.kind, row.id) end
    end)
    setListHoverTooltip(self.rpgSelectedList, function(row)
        local desc = row.description and row.description ~= "" and ("\n" .. row.description) or ""
        return row.label .. (row.costLabel and ("  (" .. row.costLabel .. ")") or "") .. desc .. "\nClick to remove."
    end)

    self.rpgAvailableHeader = I.addLabel(page, tr("UI_PNC_RPG_AvailableTraits", "Add Traits (click to add)"))
    self.rpgTraitSearch = UI.CreateTextEntry(page, {
        maxTextLength = 64,
        onTextChange = function()
            self.rpgTraitQuery = string.lower(self.rpgTraitSearch:getText() or "")
            self:refreshCompanionRPGSheet()
        end,
    })
    self.rpgTraitSearch.tooltip = tr("UI_PNC_RPG_SearchTraits", "Filter traits by name or effect")

    self.rpgTraitFilterButtons = {}
    for i = 1, #TRAIT_FILTERS do
        local spec = TRAIT_FILTERS[i]
        local btn = UI.CreateButton(page, {
            title = tr(spec.labelKey, spec.fallback),
            target = self,
            variant = "quiet",
            onclick = function(target)
                target.rpgTraitFilter = spec.id
                target:refreshCompanionRPGSheet()
            end,
        })
        btn.rpgFilterID = spec.id
        self.rpgTraitFilterButtons[i] = btn
    end

    self.rpgAvailableList = makeList(page, 26, drawAvailableTraitRow)
    self.rpgAvailableList:setOnMouseDownFunction(self, function(target, row)
        if row and not row.conflict then
            target:rpgAddTrait(row.kind, row.id)
        end
    end)
    setListHoverTooltip(self.rpgAvailableList, function(row)
        local desc = row.description and row.description ~= "" and ("\n" .. row.description) or ""
        local note = row.conflict and "\nConflicts with an active trait." or "\nClick to add."
        return row.label .. (row.costLabel and ("  (" .. row.costLabel .. ")") or "") .. desc .. note
    end)

    self.rpgControls = {
        self.rpgArchetypeHeader,
        self.rpgSkillHeader,
        self.rpgSkillLegend,
        self.rpgSkillList,
        self.rpgSelectedHeader,
        self.rpgSelectedEmpty,
        self.rpgSelectedList,
        self.rpgAvailableHeader,
        self.rpgTraitSearch,
        self.rpgAvailableList,
    }
end

function Window:refreshCompanionRPGSheet()
    if self.presentationMode ~= "companion" or not self.rpgSkillList then return end
    local draft = self.draft
    if not draft then return end
    local Budget = PNC.StartingCompanionBudget
    local cfg = Budget and Budget.GetConfig() or { enabled = false, maxSkillLevel = 10 }
    local budgetOn = cfg.enabled == true
    local baseline = Budget and Budget.GetArchetypeBaseline(draft.archetypeID) or { archetypeID = "general", cost = 0, skills = {} }

    local session = self.presentationAdapter and self.presentationAdapter.session or nil
    local traitID = self.presentationAdapter and self.presentationAdapter.traitID or nil
    local rosterEval = session and session.EvaluateBudget and session:EvaluateBudget({ config = cfg }) or nil
    local slotEval = traitID and rosterEval and rosterEval.slots and rosterEval.slots[traitID]
        or (Budget and Budget.EvaluateBlueprint(draft, { config = cfg })) or nil
    local pointsRemaining = slotEval and tonumber(slotEval.pointsRemaining) or 99

    -- Archetype header summary
    local archDef = PNC.Archetypes and PNC.Archetypes.Get and PNC.Archetypes.Get(draft.archetypeID or "general") or nil
    local archLabel = archDef and archDef.label or tostring(draft.archetypeID or "General")
    local archText = tr("UI_PNC_UniqueNPCEditor_Archetype", "Archetype") .. ": " .. archLabel
    if budgetOn and baseline.cost > 0 then
        archText = archText .. "  (-" .. tostring(baseline.cost) .. " pts)"
    end
    self.rpgArchetypeHeader:setName(archText)

    -- Refresh skill tab active highlights
    for i = 1, #(self.rpgSkillTabButtons or {}) do
        local btn = self.rpgSkillTabButtons[i]
        setTabButtonStyle(btn, btn.rpgTabID == self.rpgSkillTab)
    end

    -- Build skill rows
    local authoredSkills = type(draft.skillLevels) == "table" and draft.skillLevels or {}
    local rows = {}
    local editableSkills = self:fieldCapability("skills.baseLevels").editable ~= false
    for _, group in ipairs(PNC.SkillCatalog and PNC.SkillCatalog.GetGroups and PNC.SkillCatalog.GetGroups() or {}) do
        local tabID = GROUP_TO_TAB[group.id] or "survival"
        if self.rpgSkillTab == "all" or self.rpgSkillTab == tabID then
            for _, skill in ipairs(group.skills or {}) do
                local id = tostring(skill.id)
                local baseLv = baseline.skills[id] or 0
                local authoredLv = tonumber(authoredSkills[id]) or 0
                local curLv = math.max(baseLv, authoredLv)
                local maxLv = budgetOn and math.max(baseLv, cfg.maxSkillLevel) or 10
                local spentCost = Budget and Budget.GetSkillCost(id, curLv, baseLv) or 0
                local nextCost = (Budget and curLv < maxLv) and Budget.GetSkillLevelDeltaCost(id, curLv, curLv + 1, baseLv) or 0
                rows[#rows + 1] = {
                    skillID = id,
                    label = tostring(skill.display or id),
                    baseLevel = baseLv,
                    currentLevel = curLv,
                    maxLevel = maxLv,
                    spentCost = spentCost,
                    nextCost = nextCost,
                    budgetOn = budgetOn,
                    canSub = editableSkills and curLv > baseLv,
                    canAdd = editableSkills and curLv < maxLv,
                    affordable = (not budgetOn) or (nextCost <= pointsRemaining),
                }
            end
        end
    end
    PC_Util.sort(rows, compareSkillRows)
    local prevSkillScroll = self.rpgSkillList.getYScroll and self.rpgSkillList:getYScroll() or 0
    self.rpgSkillList:clear()
    for i = 1, #rows do
        self.rpgSkillList:addItem(rows[i].label, rows[i])
    end
    if self.rpgSkillList.setYScroll then self.rpgSkillList:setYScroll(prevSkillScroll) end

    -- Refresh trait filter buttons
    for i = 1, #(self.rpgTraitFilterButtons or {}) do
        local btn = self.rpgTraitFilterButtons[i]
        setTabButtonStyle(btn, btn.rpgFilterID == self.rpgTraitFilter)
    end

    -- Build selected & available traits lists
    local npcSet, vanSet = buildSelectedSets(draft)
    local selectedRows, availRows = {}, {}
    local query = tostring(self.rpgTraitQuery or "")

    local function matchesFilter(kind, cost)
        if self.rpgTraitFilter == "neg" then return cost < 0 end
        if self.rpgTraitFilter == "pos" then return cost > 0 end
        if self.rpgTraitFilter == "survival" then return kind == "vanilla" end
        return true
    end

    for _, opt in ipairs(I.npcTraitOptions("companion")) do
        local norm = PNC.NPCTraits and PNC.NPCTraits.NormalizeID and PNC.NPCTraits.NormalizeID(opt.id) or opt.id
        local cost = math.floor(tonumber(opt.cost) or 0)
        local row = {
            kind = "npc",
            id = opt.id,
            label = opt.label,
            description = opt.description,
            cost = cost,
            costLabel = budgetOn and formatPoints(cost) or nil,
        }
        if npcSet[norm] then
            selectedRows[#selectedRows + 1] = row
        elseif matchesFilter("npc", cost) then
            local haystack = string.lower(opt.label .. " " .. tostring(opt.description or ""))
            if query == "" or string.find(haystack, query, 1, true) then
                row.conflict = hasNPCConflict(npcSet, opt.id)
                availRows[#availRows + 1] = row
            end
        end
    end

    for _, opt in ipairs(I.vanillaTraitOptions("companion")) do
        local norm = normalizeVanilla(opt.id)
        local cost = math.floor(tonumber(opt.cost) or 0)
        local row = {
            kind = "vanilla",
            id = opt.id,
            label = opt.label,
            description = opt.description,
            cost = cost,
            costLabel = budgetOn and formatPoints(cost) or nil,
        }
        if vanSet[norm] then
            selectedRows[#selectedRows + 1] = row
        elseif matchesFilter("vanilla", cost) then
            local haystack = string.lower(opt.label .. " " .. tostring(opt.description or ""))
            if query == "" or string.find(haystack, query, 1, true) then
                row.conflict = hasVanillaConflict(vanSet, opt.id)
                availRows[#availRows + 1] = row
            end
        end
    end

    PC_Util.sort(selectedRows, compareSelectedTraits)
    PC_Util.sort(availRows, compareAvailableTraits)

    self.rpgSelectedHeader:setName(tr("UI_PNC_RPG_SelectedTraits", "Selected Traits") .. " (" .. tostring(#selectedRows) .. ")")
    self.rpgSelectedEmpty:setVisible(#selectedRows == 0)
    self.rpgSelectedList:clear()
    for i = 1, #selectedRows do
        self.rpgSelectedList:addItem(selectedRows[i].label, selectedRows[i])
    end

    local prevAvailScroll = self.rpgAvailableList.getYScroll and self.rpgAvailableList:getYScroll() or 0
    self.rpgAvailableList:clear()
    for i = 1, #availRows do
        self.rpgAvailableList:addItem(availRows[i].label, availRows[i])
    end
    if self.rpgAvailableList.setYScroll then self.rpgAvailableList:setYScroll(prevAvailScroll) end
end

function Window:layoutCompanionRPGSheet(width, rowHeight, gap)
    if self.presentationMode ~= "companion" or not self.rpgSkillList then return false end
    -- Hide legacy repeater/dropdown widgets in companion mode
    for _, row in ipairs(self.attributeGroups or {}) do
        for _, c in ipairs({ row.labelControl, row.browse, row.configured, row.remove, row.button, row.empty }) do
            if c then c:setVisible(false) end
        end
        for _, entry in ipairs(row.entries or {}) do
            if entry then entry:setVisible(false) end
        end
    end
    if self.configuredDetails then self.configuredDetails:setVisible(false) end
    if self.removeConfiguredButton then self.removeConfiguredButton:setVisible(false) end

    local page = self.pages.attributes
    local hasDraft = self.draft ~= nil
    for _, c in ipairs(self.rpgControls or {}) do if c then c:setVisible(hasDraft) end end
    for _, b in ipairs(self.rpgSkillTabButtons or {}) do b:setVisible(hasDraft) end
    for _, b in ipairs(self.rpgTraitFilterButtons or {}) do b:setVisible(hasDraft) end
    if not hasDraft then return true end
    self.rpgSelectedEmpty:setVisible(#(self.rpgSelectedList.items or {}) == 0)

    local w = math.max(1, width - gap * 2 - 14)
    local h = math.max(240, page.height - gap * 2)
    local topY = gap
    -- Top row leaves right room for tab Dice button
    L.SetBounds(self.rpgArchetypeHeader, gap, topY + 2, math.max(120, w - rowHeight - gap), rowHeight)

    local bodyY = topY + rowHeight + gap
    local bodyH = math.max(200, h - rowHeight - gap)
    local twoCol = w >= L.Pixels(520, self.uiScale)
    local leftW = twoCol and math.floor((w - gap) * 0.54) or w
    local rightW = twoCol and (w - gap - leftW) or w
    local rightX = twoCol and (gap + leftW + gap) or gap
    local rightY = twoCol and bodyY or (bodyY + bodyH + gap)

    -- Left Column: Skills header + category pills + scrollable pip-bar list
    local sy = bodyY
    local skillHdrW = math.floor(leftW * 0.40)
    L.SetBounds(self.rpgSkillHeader, gap, sy, skillHdrW, rowHeight)
    L.SetBounds(self.rpgSkillLegend, gap + skillHdrW, sy, leftW - skillHdrW, rowHeight)
    sy = sy + rowHeight + 4

    local tabCount = #self.rpgSkillTabButtons
    local tabGap = 4
    local tabW = math.max(36, math.floor((leftW - tabGap * (tabCount - 1)) / tabCount))
    local tabH = math.max(22, rowHeight - 4)
    for i = 1, tabCount do
        local bx = gap + (i - 1) * (tabW + tabGap)
        local bw = i == tabCount and (leftW - (tabW + tabGap) * (tabCount - 1)) or tabW
        L.SetBounds(self.rpgSkillTabButtons[i], bx, sy, math.max(24, bw), tabH)
    end
    sy = sy + tabH + 6

    local skillListH = math.max(160, bodyY + bodyH - sy)
    L.SetBounds(self.rpgSkillList, gap, sy, leftW, skillListH)
    self.rpgSkillList.itemheight = math.max(26, rowHeight)

    -- Right Column: Selected Traits (top ~34%) + Search/Filter + Available Traits (bottom ~66%)
    local ty = rightY
    L.SetBounds(self.rpgSelectedHeader, rightX, ty, rightW, rowHeight)
    ty = ty + rowHeight + 2
    local selH = math.max(rowHeight * 3, math.floor(bodyH * 0.30))
    L.SetBounds(self.rpgSelectedList, rightX, ty, rightW, selH)
    self.rpgSelectedList.itemheight = math.max(24, rowHeight - 2)
    L.SetBounds(self.rpgSelectedEmpty, rightX + 8, ty + math.floor(selH / 2) - 10, math.max(40, rightW - 16), rowHeight)
    ty = ty + selH + gap

    L.SetBounds(self.rpgAvailableHeader, rightX, ty, rightW, rowHeight)
    ty = ty + rowHeight + 2
    L.SetBounds(self.rpgTraitSearch, rightX, ty, rightW, rowHeight)
    ty = ty + rowHeight + 4

    local fCount = #self.rpgTraitFilterButtons
    local fW = math.max(36, math.floor((rightW - tabGap * (fCount - 1)) / fCount))
    for i = 1, fCount do
        local bx = rightX + (i - 1) * (fW + tabGap)
        local bw = i == fCount and (rightW - (fW + tabGap) * (fCount - 1)) or fW
        L.SetBounds(self.rpgTraitFilterButtons[i], bx, ty, math.max(24, bw), tabH)
    end
    ty = ty + tabH + 6

    local availH = math.max(120, rightY + bodyH - ty)
    L.SetBounds(self.rpgAvailableList, rightX, ty, rightW, availH)
    self.rpgAvailableList.itemheight = math.max(24, rowHeight - 2)

    local totalH = twoCol and page.height or (ty + availH + gap)
    page.contentHeight = math.max(page.height, totalH)
    page.maxScroll = math.max(0, page.contentHeight - page.height)
    page:setScrollHeight(page.contentHeight)
    page:setYScroll(math.max(-page.maxScroll, math.min(0, page:getYScroll())))
    if page.onResize then page:onResize() end
    return true
end

return Window
