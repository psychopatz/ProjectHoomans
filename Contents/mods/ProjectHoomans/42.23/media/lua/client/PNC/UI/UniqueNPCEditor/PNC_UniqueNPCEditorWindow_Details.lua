local Window = ISPNCNPCAuthoringEditor
local Internal = Window.Internal or {}
local Model = Internal.Model
local tr = Internal.tr
local text = Internal.text
local comboData = Internal.comboData
local collectionIDs = Internal.collectionIDs
local removeCollection = Internal.removeCollection
local Profile = Internal.Presentation

local function inspectorRows(self)
    local adapter = self.presentationAdapter
    if not adapter or not adapter.InspectorRows then return {} end
    return adapter:InspectorRows(64)
end

local function humanize(value)
    local output = tostring(value or "")
    output = string.gsub(output, "[%._:%-]+", " ")
    output = string.gsub(output, "([a-z])([A-Z])", "%1 %2")
    output = string.gsub(output, "^%s+", "")
    output = string.gsub(output, "%s+$", "")
    output = string.gsub(output, "^UI PNC Trait%s+", "")
    output = string.gsub(output, "^PNC%s+", "")
    if output == "" then return "Configured value" end
    return string.upper(string.sub(output, 1, 1)) .. string.sub(output, 2)
end

local function skillLabel(id)
    for _, group in ipairs(PNC.SkillCatalog and PNC.SkillCatalog.GetGroups
        and PNC.SkillCatalog.GetGroups() or {}) do
        for _, skill in ipairs(group.skills or {}) do
            if tostring(skill.id) == tostring(id) then
                return tostring(skill.display or skill.id)
            end
        end
    end
    return humanize(id)
end

local function npcTraitLabel(id)
    for _, definition in ipairs(PNC.NPCTraits
        and PNC.NPCTraits.GetDefinitions
        and PNC.NPCTraits.GetDefinitions() or {}) do
        if tostring(definition.id) == tostring(id) then
            return tr(definition.labelKey,
                definition.label or humanize(definition.id))
        end
    end
    return humanize(id)
end

local function vanillaTraitLabel(id)
    if CharacterTraitDefinition and CharacterTraitDefinition.getTraits then
        local list = CharacterTraitDefinition.getTraits()
        if list and list.size and list.get then
            for index = 0, list:size() - 1 do
                local trait = list:get(index)
                local traitType = trait and trait.getType and trait:getType()
                local traitID = traitType and traitType.getName
                    and traitType:getName() or nil
                if traitID and tostring(traitID) == tostring(id) then
                    return tostring(trait:getLabel() or humanize(id))
                end
            end
        end
    end
    return humanize(id)
end

local function resolvePreviewRecord(self)
    local draft = self and self.draft or nil
    if not draft then return nil end
    if draft.runtimeRecord then return draft.runtimeRecord end
    if Model and Model.EnsureRuntimeRecord then
        return Model.EnsureRuntimeRecord(draft, false)
    end
    return nil
end

local function seedSkillMap(self)
    local record = resolvePreviewRecord(self)
    if not record or not PNC.Skills or not PNC.Skills.GetBaseLevel then
        return {}
    end
    local catalog = PNC.SkillCatalog
    local ids = catalog and catalog.GetAllSkillIDs and catalog.GetAllSkillIDs() or {}
    local output = {}
    for i = 1, #ids do
        local skillID = ids[i]
        local level = tonumber(PNC.Skills.GetBaseLevel(record, skillID)) or 0
        if level > 0 then output[skillID] = level end
    end
    return output
end

local function seedTraitList(self, kind)
    local record = resolvePreviewRecord(self)
    if not record then return {} end
    if kind == "dynamicTrait" then
        if PNC.ConditionStats and PNC.ConditionStats.GetActiveTraitIDs then
            return PNC.ConditionStats.GetActiveTraitIDs(record) or {}
        end
        return collectionIDs(record.dynamicTraits)
    elseif kind == "vanillaTrait" then
        if PNC.PlayerNeedsModel and PNC.PlayerNeedsModel.GetActiveTraitIDs then
            return PNC.PlayerNeedsModel.GetActiveTraitIDs(record) or {}
        end
        if PNC.PlayerNeedsModel and PNC.PlayerNeedsModel.GetTraits then
            return collectionIDs(PNC.PlayerNeedsModel.GetTraits(record))
        end
        return collectionIDs(record.vanillaTraits)
    elseif kind == "npcTrait" then
        return collectionIDs(record.npcTraits or record.traits)
    end
    return {}
end

local function companionBudgetActive(self)
    if self.presentationMode ~= "companion" then return false end
    local Budget = PNC.StartingCompanionBudget
    return Budget ~= nil and type(Budget.GetConfig) == "function" and Budget.GetConfig().enabled == true
end

local function formatTraitCost(cost)
    cost = math.floor(tonumber(cost) or 0)
    if cost > 0 then return "-" .. tostring(cost) .. " pts" end
    if cost < 0 then return "+" .. tostring(math.abs(cost)) .. " pts" end
    return "0 pts"
end

local function effectiveSkillMap(self)
    local draft = self.draft or {}
    local authored = type(draft.skillLevels) == "table" and draft.skillLevels or {}
    local merged = {}
    local generated = {}
    local baselines = {}
    if companionBudgetActive(self) and PNC.StartingCompanionBudget then
        local base = PNC.StartingCompanionBudget.GetArchetypeBaseline(draft.archetypeID)
        for skillID, level in pairs(base and base.skills or {}) do
            merged[skillID] = level
            baselines[skillID] = level
            generated[skillID] = true
        end
        for skillID, level in pairs(authored) do
            local lv = tonumber(level) or 0
            local floor = baselines[skillID] or 0
            if lv > floor or lv > 0 then
                merged[skillID] = math.max(floor, lv)
                generated[skillID] = false
            end
        end
        return merged, generated, baselines
    end
    local isAuthored = draft.authoredFields and draft.authoredFields.skillLevels == true
    if not isAuthored then
        for skillID, level in pairs(seedSkillMap(self)) do
            merged[skillID] = level
            generated[skillID] = true
        end
    end
    for skillID, level in pairs(authored) do
        merged[skillID] = tonumber(level) or 0
        generated[skillID] = false
    end
    return merged, generated, baselines
end

local function effectiveTraitList(self, kind, field)
    local draft = self.draft or {}
    local isAuthored = draft.authoredFields and draft.authoredFields[field] == true
    local authored = collectionIDs(draft[field])
    if companionBudgetActive(self) then
        return authored, false
    end
    if isAuthored or #authored > 0 then
        return authored, false
    end
    return seedTraitList(self, kind), true
end

local function configuredRows(self)
    local rows = {}
    local budgetOn = companionBudgetActive(self)
    local Budget = PNC.StartingCompanionBudget
    local function add(label, value, kind, key, level, isGenerated, extra)
        local displayValue = value == nil and "" or tostring(value)
        local row = {
            label = label,
            value = displayValue,
            kind = kind,
            key = key,
            level = level,
            generated = isGenerated == true,
            removable = true,
        }
        if type(extra) == "table" then
            for k, v in pairs(extra) do row[k] = v end
        end
        rows[#rows + 1] = row
    end
    local skills, generatedSkills, baselines = effectiveSkillMap(self)
    for _, skillID in ipairs(collectionIDs(skills, true)) do
        local level = tonumber(skills[skillID]) or 0
        local baseLv = baselines[skillID] or 0
        if level > 0 or (not budgetOn and generatedSkills[skillID] == false) then
            local valueText = "Lv " .. tostring(level)
            local removable = true
            if budgetOn and Budget then
                local cost = Budget.GetSkillCost(skillID, level, baseLv)
                if baseLv > 0 and level <= baseLv then
                    valueText = valueText .. "  (" .. tr("UI_PNC_Authoring_BaseSkill", "Base") .. ")"
                    removable = false
                elseif cost > 0 then
                    valueText = valueText .. "  (-" .. tostring(cost) .. " pts)"
                end
            end
            add(skillLabel(skillID), valueText, "skill", skillID,
                level, generatedSkills[skillID] == true, { baseLevel = baseLv, removable = removable })
        end
    end
    local npcList, npcGen = effectiveTraitList(self, "npcTrait", "npcTraits")
    for _, traitID in ipairs(npcList) do
        local val = budgetOn and Budget and formatTraitCost(Budget.GetNPCTraitCost(traitID)) or ""
        add(npcTraitLabel(traitID), val, "npcTrait", traitID, nil, npcGen)
    end
    local vanillaList, vanillaGen = effectiveTraitList(self, "vanillaTrait", "vanillaTraits")
    for _, traitID in ipairs(vanillaList) do
        local val = budgetOn and Budget and formatTraitCost(Budget.GetVanillaTraitCost(traitID)) or ""
        add(vanillaTraitLabel(traitID), val, "vanillaTrait", traitID, nil, vanillaGen)
    end
    if self.presentationMode ~= "companion" then
        local dynamicList, dynamicGen = effectiveTraitList(self, "dynamicTrait", "dynamicTraits")
        for _, traitID in ipairs(dynamicList) do
            add(npcTraitLabel(traitID), "", "dynamicTrait", traitID, nil, dynamicGen)
        end
    end
    return rows
end

function Window:buildDetails()
    if not self.draft then return {} end
    if self.presentationAdapter then
        local rows = {}
        for _, row in ipairs(inspectorRows(self)) do
            local label = Profile and Profile.Label(row.fieldID)
                or tostring(row.fieldID)
            local value = row.resolvedValue
            if value == nil then value = row.authoredValue end
            if type(value) == "table" then
                value = "<table>"
            elseif value == nil then
                value = "[absent]"
            end
            rows[#rows + 1] = {
                label = label .. " | " .. tostring(row.fieldID),
                value = tostring(value) .. " ("
                    .. tostring(row.sourceLabel or "Generated") .. ")",
                kind = "field",
                key = row.fieldID,
                removable = false,
            }
        end
        return rows
    end
    local draft = self.draft
    local preview = self:effectiveDraft()
    local record = preview and preview.runtimeRecord or nil
    local survivor = record and record.identity and record.identity.survivor
        or draft.identity and draft.identity.survivor or {}
    local rows = {}
    local first, last = Model.NameParts(draft)
    local randomLabel = tr("UI_PNC_UniqueNPCEditor_Random", "Random")
    local noneLabel = tr("UI_PNC_UniqueNPCEditor_None", "None")
    local function selectedValue(value)
        if value == nil then return randomLabel end
        if value == "" then return noneLabel end
        return value
    end
    local skinValue
    local skinTone = survivor.skinTexture
        and string.match(tostring(survivor.skinTexture), "Body0(%d+)$")
    if survivor.skinColor then
        skinValue = tr("UI_PNC_UniqueNPCEditor_LegacySkin",
            "Legacy custom tone")
    elseif skinTone then
        skinValue = tr("UI_PNC_UniqueNPCEditor_SkinTone_" .. skinTone,
            "Tone " .. skinTone)
    else
        skinValue = randomLabel
    end
    local function add(label, value, kind, key, removable)
        rows[#rows + 1] = {
            label = label, value = value == nil and "-" or text(value),
            kind = kind or "field", key = key or label,
            removable = removable == true,
        }
    end
    add(tr("UI_PNC_UniqueNPCEditor_Forename", "First name"), first)
    add(tr("UI_PNC_NPCAuthoring_Nickname", "Nickname"),
        draft.identity and draft.identity.nickname)
    add(tr("UI_PNC_UniqueNPCEditor_Surname", "Surname"), last)
    add(tr("UI_PNC_UniqueNPCEditor_Gender", "Gender"),
        draft.isFemale and tr("UI_PNC_UniqueNPCEditor_Female", "Female")
            or tr("UI_PNC_UniqueNPCEditor_Male", "Male"))
    add(tr("UI_PNC_UniqueNPCEditor_Archetype", "Archetype"), draft.archetypeID)
    add(tr("UI_PNC_UniqueNPCEditor_Faction", "Faction ID"), draft.factionID)
    add(tr("UI_PNC_UniqueNPCEditor_Hair", "Hair"),
        selectedValue(survivor.hairModel))
    add(tr("UI_PNC_UniqueNPCEditor_Beard", "Beard"),
        selectedValue(survivor.beardModel))
    add(tr("UI_PNC_UniqueNPCEditor_SkinColor", "Skin color"), skinValue)
    add(tr("UI_PNC_UniqueNPCEditor_EquipmentMode", "Equipment"),
        draft.equipmentSpawnMode)
    for _, skillID in ipairs(collectionIDs(draft.skillLevels, true)) do
        add("Skill / " .. skillID, draft.skillLevels[skillID],
            "skill", skillID, true)
    end
    for _, traitID in ipairs(collectionIDs(draft.npcTraits)) do
        add("NPC trait / " .. traitID, "Enabled", "npcTrait", traitID, true)
    end
    for _, traitID in ipairs(collectionIDs(draft.vanillaTraits)) do
        add("Vanilla trait / " .. traitID, "Enabled", "vanillaTrait", traitID, true)
    end
    for _, traitID in ipairs(collectionIDs(draft.dynamicTraits)) do
        add("Dynamic trait / " .. traitID, "Enabled", "dynamicTrait", traitID, true)
    end
    for _, item in ipairs(Model.ListAuthoredItems(preview)) do
        add("Item / " .. text(item.type),
            "x" .. text(item.stack or 1), "item", item.runtimeID, true)
    end
    return rows
end

function Window:refreshDetails()
    if not self.details then return end
    if self.relationshipDetails then
        self.relationshipDetails:clear()
        self.relationshipDetails:setVisible(self.presentationMode == "companion" and not self.inspectorVisible)
        if self.presentationAdapter then
            for _, row in ipairs(PNC.NPCAuthoringRelationshipPresentation.Rows(self.presentationAdapter, self.draft)) do
                self.relationshipDetails:addItem(row.label, row)
            end
        end
    end
    if self.presentationMode == "companion" and not self.inspectorVisible then
        self.details:clear()
        self.detailRows = {}
        self.details:setVisible(false)
        if self.removeButton then self.removeButton:setVisible(false) end
        if self.resetDetailsButton then
            self.resetDetailsButton:setVisible(false)
        end
        self:refreshConfiguredDetails()
        return
    end
    if self.presentationAdapter and not self.inspectorVisible then
        self.details:clear()
        self.detailRows = {}
        self.details:setVisible(false)
        if self.removeButton then self.removeButton:setVisible(false) end
        if self.resetDetailsButton then
            self.resetDetailsButton:setVisible(false)
        end
        return
    end
    if self.presentationAdapter then
        self.details:setVisible(true)
        if self.removeButton then self.removeButton:setVisible(false) end
        if self.resetDetailsButton then
            self.resetDetailsButton:setVisible(false)
        end
    end
    local previous = self.details:getItem()
    local previousKey = previous and previous.item
        and previous.item.kind .. ":" .. text(previous.item.key) or nil
    self.details:clear()
    self.detailRows = self:buildDetails()
    for _, row in ipairs(self.detailRows) do
        self.details:addItem(row.label, row)
    end
    self.details.selected = 0
    for index, row in ipairs(self.detailRows) do
        local desired = self.pendingDetailKey
        if (desired and desired == row.kind .. ":" .. text(row.key))
            or (not desired and previousKey
                and previousKey == row.kind .. ":" .. text(row.key))
        then
            self.details.selected = index
            break
        end
    end
    if self.details.selected == 0 and #self.detailRows > 0 then
        self.details.selected = 1
    end
    if self.pendingDetailKey and self.details.ensureVisible then
        self.details:ensureVisible(self.details.selected)
    end
    self.pendingDetailKey = nil
    local selected = self.details:getItem()
    local enabled = selected and selected.item and selected.item.removable == true
    if self.removeButton then self.removeButton:setEnable(enabled == true) end
end

function Window:refreshConfiguredDetails()
    local list = self.configuredDetails
    if not list then return end
    list:clear()
    self.configuredRows = configuredRows(self)
    for _, row in ipairs(self.configuredRows) do
        list:addItem(row.label, row)
    end
    list.selected = #self.configuredRows > 0 and 1 or 0
    if self.refreshAttributeGroups then self:refreshAttributeGroups() end
    local selected = list.getItem and list:getItem() or nil
    if self.removeConfiguredButton then
        if self.removeConfiguredButton.setEnable then
            self.removeConfiguredButton:setEnable(selected ~= nil)
        elseif self.removeConfiguredButton.setEnabled then
            self.removeConfiguredButton:setEnabled(selected ~= nil)
        end
        self.removeConfiguredButton:setVisible(self.draft ~= nil)
    end
    list:setVisible(self.draft ~= nil)
end

local function materializeSeedSkills(self)
    local draft = self and self.draft or nil
    if not draft then return end
    draft.authoredFields = draft.authoredFields or {}
    if draft.authoredFields.skillLevels == true then return end
    draft.skillLevels = type(draft.skillLevels) == "table" and draft.skillLevels or {}
    if not companionBudgetActive(self) then
        local seeded = seedSkillMap(self)
        for skillID, level in pairs(seeded) do
            if draft.skillLevels[skillID] == nil then
                draft.skillLevels[skillID] = level
            end
        end
    end
    draft.authoredFields.skillLevels = true
end

local function materializeSeedTraits(self, kind, field)
    local draft = self and self.draft or nil
    if not draft then return end
    draft.authoredFields = draft.authoredFields or {}
    if draft.authoredFields[field] == true then return end
    if not companionBudgetActive(self) and #collectionIDs(draft[field]) == 0 then
        local seeded = seedTraitList(self, kind)
        if #seeded > 0 then
            draft[field] = {}
            for i = 1, #seeded do draft[field][i] = seeded[i] end
        end
    end
    draft.authoredFields[field] = true
end

function Window:addSkill()
    local skill = comboData(self.skillCombo)
    local level = comboData(self.skillLevelCombo)
    if not skill or level == nil then
        self:setStatus(tr("UI_PNC_UniqueNPCEditor_SelectSkill",
            "Choose a skill and level"))
        return
    end
    level = tonumber(level) or 0
    if companionBudgetActive(self) and PNC.StartingCompanionBudget then
        local cfg = PNC.StartingCompanionBudget.GetConfig()
        local base = PNC.StartingCompanionBudget.GetArchetypeBaseline(self.draft and self.draft.archetypeID)
        local floor = base and base.skills and base.skills[skill] or 0
        if level > cfg.maxSkillLevel and level > floor then
            self:setStatus(string.format(
                tr("UI_PNC_Budget_SkillCap", "Maximum starting skill level is %d"),
                cfg.maxSkillLevel
            ))
            return
        end
        if level <= floor then
            materializeSeedSkills(self)
            if self.draft.skillLevels then self.draft.skillLevels[skill] = nil end
            self.draft.authoredFields = self.draft.authoredFields or {}
            self.draft.authoredFields.skillLevels = true
            self.draft._dirty = true
            self:refreshPreview(false)
            self:refreshConfiguredDetails()
            return
        end
    end
    materializeSeedSkills(self)
    if self.draft.skillLevels and self.draft.skillLevels[skill] ~= nil then
        self.draft.skillLevels[skill] = level
        self.draft.authoredFields = self.draft.authoredFields or {}
        self.draft.authoredFields.skillLevels = true
        self.draft._dirty = true
        self:refreshPreview(false)
        self:refreshConfiguredDetails()
        return
    end
    local ok, reason, id = Model.TryAddSkill(
        self.draft, skill, level)
    if not ok then
        self:setStatus(tostring(reason or "skill rejected"):gsub("_", " "))
        return
    end
    self.pendingDetailKey = "skill:" .. tostring(id)
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
    self:setStatus(tr("UI_PNC_NPCAuthoring_SkillAdded", "Skill updated"))
end

function Window:addTrait(kind, combo)
    local id = comboData(combo)
    if not id then
        self:setStatus(tr("UI_PNC_UniqueNPCEditor_SelectTrait",
            "Choose a trait first"))
        return
    end
    local field = kind == "npcTrait" and "npcTraits"
        or kind == "vanillaTrait" and "vanillaTraits" or "dynamicTraits"
    materializeSeedTraits(self, kind, field)
    local ok, reason, normalized = Model.TryAddTrait(
        self.draft,
        kind == "npcTrait" and "npc"
            or kind == "vanillaTrait" and "vanilla" or "dynamic",
        id)
    if not ok then
        self:setStatus(tostring(reason or "trait rejected"):gsub("_", " "))
        return
    end
    self.pendingDetailKey = kind .. ":" .. tostring(normalized or id)
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
    self:setStatus(tr("UI_PNC_NPCAuthoring_TraitAdded", "Trait added"))
end

function Window:removeSelectedConfigured()
    local selected = self.configuredDetails and self.configuredDetails:getItem()
    local row = selected and selected.item or nil
    return self:removeConfiguredRow(row)
end

function Window:removeConfiguredRow(row)
    if not row or not row.removable or not self.draft then return end
    local fieldID = row.kind == "skill" and "skills.baseLevels" or row.kind == "npcTrait" and "traits.npc"
        or row.kind == "vanillaTrait" and "traits.physiological" or "traits.dynamic"
    if self:fieldCapability(fieldID).editable == false then return end
    if row.kind == "skill" then
        materializeSeedSkills(self)
        if self.draft.skillLevels then
            if companionBudgetActive(self) then
                self.draft.skillLevels[row.key] = nil
            elseif row.generated == true then
                self.draft.skillLevels[row.key] = 0
            else
                self.draft.skillLevels[row.key] = nil
            end
        end
        self.draft.authoredFields = self.draft.authoredFields or {}
        self.draft.authoredFields.skillLevels = true
    else
        local field = row.kind == "npcTrait" and "npcTraits"
            or row.kind == "vanillaTrait" and "vanillaTraits"
            or "dynamicTraits"
        materializeSeedTraits(self, row.kind, field)
        self.draft[field] = removeCollection(self.draft[field], row.key)
        self.draft.authoredFields = self.draft.authoredFields or {}
        self.draft.authoredFields[field] = true
    end
    self.draft._dirty = true
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
end

function Window:removeSelectedDetail()
    local selected = self.details and self.details:getItem()
    local row = selected and selected.item or nil
    if not row or not row.removable then return end
    if row.kind == "skill" then
        if self.draft.skillLevels then self.draft.skillLevels[row.key] = nil end
        self.draft.authoredFields = self.draft.authoredFields or {}
        self.draft.authoredFields.skillLevels = true
    elseif row.kind == "item" then
        if Model.RemoveInventoryItem(self:effectiveDraft(), row.key) then
            self:adoptPreview()
            Model.SyncFromRuntime(self.draft)
        end
    else
        local field = row.kind == "npcTrait" and "npcTraits"
            or row.kind == "vanillaTrait" and "vanillaTraits"
            or "dynamicTraits"
        self.draft[field] = removeCollection(self.draft[field], row.key)
        self.draft.authoredFields = self.draft.authoredFields or {}
        self.draft.authoredFields[field] = true
    end
    self.draft._dirty = true
    self:refreshPreview(false)
    self:refreshConfiguredDetails()
end

function Window:resetDetails()
    self.draft.skillLevels = nil
    self.draft.npcTraits = nil
    self.draft.vanillaTraits = nil
    self.draft.dynamicTraits = nil
    self.draft.authoredFields = self.draft.authoredFields or {}
    self.draft.authoredFields.skillLevels = true
    self.draft.authoredFields.npcTraits = true
    self.draft.authoredFields.vanillaTraits = true
    self.draft.authoredFields.dynamicTraits = true
    self.draft._dirty = true
    self:refreshPreview(false)
end

