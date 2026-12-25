-- Starting-companion workflow host.
--
-- This window owns slot selection, presets, and relationship workflow. All
-- primitive NPC editing is delegated to the same NPCAuthoringEditor used by
-- the debug Unique NPC creator.

require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/PsychopatzFixedWindow"
require "ISUI/ISComboBox"
require "ISUI/ISLabel"
require "PNC/Core/Traits/PNC_StartingCompanionTraits"
require "PNC/CharacterCreation/PNC_StartingCompanionPresets"
require "PNC/CharacterCreation/PNC_StartingCompanionPresetStore"
require "PNC/CharacterCreation/PNC_StartingCompanionAuthoringAdapter"
require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor"
local Budget = require "PNC/Core/Companions/PNC_StartingCompanionBudget"

PNC = PNC or {}
PNC.StartingCompanionComposerUI = PNC.StartingCompanionComposerUI or {}

local UIState = PNC.StartingCompanionComposerUI
local StartingTraits = PNC.StartingCompanionTraits
local Presets = PNC.StartingCompanionPresets
local Store = PNC.StartingCompanionPresetStore
local Adapter = PNC.StartingCompanionAuthoringAdapter
local UI = PsychopatzCore.UI
local Layout = UI.Layout

local function tr(key, fallback)
    if PNC.Translation and PNC.Translation.GetKey then
        return PNC.Translation.GetKey(key, fallback)
    end
    return fallback or key
end

local function addCombo(parent, target, callback)
    local combo = ISComboBox:new(0, 0, 1, 24)
    combo:initialise()
    combo:instantiate()
    combo.target = target
    combo.onChange = callback
    parent:addChild(combo)
    return combo
end

local function addListItem(list, label, value, warning)
    UI.AddKeyValue(list, label, value, { warning = warning == true })
end

local function relationshipLabel(kind)
    local keys = {
        brother = { "UI_PNC_Relationship_Brother", "Brother" },
        sister = { "UI_PNC_Relationship_Sister", "Sister" },
        mother = { "UI_PNC_Relationship_Mother", "Mother" },
        father = { "UI_PNC_Relationship_Father", "Father" },
        lover = { "UI_PNC_Relationship_Lover", "Lover" },
        friend = { "UI_PNC_Relationship_Friend", "Friend" },
    }
    local entry = keys[string.lower(tostring(kind or ""))]
    return entry and tr(entry[1], entry[2]) or tostring(kind or "Companion")
end

ISPNCStartingCompanionComposerWindow = PsychopatzFixedWindow:derive(
    "ISPNCStartingCompanionComposerWindow")

function ISPNCStartingCompanionComposerWindow:initialise()
    PsychopatzFixedWindow.initialise(self)
end

function ISPNCStartingCompanionComposerWindow:createChildren()
    PsychopatzFixedWindow.createChildren(self)
    if self.closeButton then self.closeButton:setVisible(false) end
    -- ISComboBox invokes onChange as (target, combo, arg1, arg2).  Keep the
    -- callback boundary faithful to the vanilla widget and route all state
    -- changes through the bounded selection transactions below.
    self.presetCombo = addCombo(self, self, function(target, combo)
        local option = combo.options and combo.options[combo.selected]
        target:SelectPreset(option and option.data or nil)
    end)

    self.loadButton = UI.CreateButton(self, {
        id = "load", title = tr("UI_PNC_Authoring_Presets", "Presets..."),
        target = self, onclick = ISPNCStartingCompanionComposerWindow.onAction,
        variant = "quiet",
    })
    self.saveButton = UI.CreateButton(self, {
        id = "save", title = tr("UI_PNC_StartingCompanion_Save", "Save NPC preset..."),
        target = self, onclick = ISPNCStartingCompanionComposerWindow.onAction,
        variant = "quiet",
    })
    self.previewButton = UI.CreateButton(self, {
        id = "preview", title = tr("UI_PNC_Authoring_Preview", "Preview"),
        target = self, onclick = ISPNCStartingCompanionComposerWindow.onAction,
        variant = "quiet",
    })
    self.resetButton = UI.CreateButton(self, {
        id = "reset",
        title = tr("UI_PNC_StartingCompanion_Reset", "Reset"),
        target = self, onclick = ISPNCStartingCompanionComposerWindow.onAction,
        variant = "quiet",
    })
    self.doneButton = UI.CreateButton(self, {
        id = "done",
        title = tr("UI_PNC_StartingCompanion_Done", "Done"),
        target = self, onclick = ISPNCStartingCompanionComposerWindow.onAction,
        variant = "primary",
    })
    if ISPanel then
        self.budgetPanel = ISPanel:new(0, 0, 1, 28)
        self.budgetPanel.backgroundColor = { r = 0.08, g = 0.11, b = 0.13, a = 0.95 }
        self.budgetPanel.borderColor = { r = 0.22, g = 0.30, b = 0.34, a = 1 }
        self.budgetPanel:initialise()
        self.budgetPanel:instantiate()
        self:addChild(self.budgetPanel)
        self.pointsBudgetLabel = ISLabel:new(0, 0, 24, "", 0.85, 0.95, 0.88, 1, UIFont.Small, true)
        self.pointsBudgetLabel:initialise()
        self.budgetPanel:addChild(self.pointsBudgetLabel)
        self.gearBudgetLabel = ISLabel:new(0, 0, 24, "", 0.85, 0.95, 0.88, 1, UIFont.Small, true)
        self.gearBudgetLabel:initialise()
        self.budgetPanel:addChild(self.gearBudgetLabel)
        self.autoFitButton = UI.CreateButton(self.budgetPanel, {
            id = "auto_fit",
            title = tr("UI_PNC_Budget_AutoFit", "Auto-Fit"),
            target = self,
            onclick = ISPNCStartingCompanionComposerWindow.onAction,
            variant = "quiet",
        })
        self.autoFitButton.tooltip = tr("UI_PNC_Budget_AutoFitHelp",
            "Trim excess skills, traits, or gear on this companion to fit the current sandbox budget.")
        self.autoFitButton:setVisible(false)
    end
    self.saveButton.tooltip = tr("UI_PNC_Authoring_SaveNPCHelp", "Save the selected NPC, including every tab and its loadout, as a reusable preset.")
    self.resetButton.tooltip = tr("UI_PNC_StartingCompanion_ResetDefaultHelp", "Discard edits for this companion and let the game generate them at spawn.")
    self.doneButton.tooltip = tr("UI_PNC_StartingCompanion_DoneHelp", "Keep your companion changes and return to character creation. Saving a reusable preset is optional.")
    self.statusLabel = ISLabel:new(0, 0, 24, "", 0.75, 0.8, 0.85, 1,
        UIFont.Small, true)
    self.statusLabel:initialise()
    self:addChild(self.statusLabel)
    self.editor = ISPNCNPCAuthoringEditor:new(0, 0, 1, 1, {
        mode = "companion",
        parent = self,
    })
    self.editor.uiScale = self.uiScale
    self.editor:initialise()
    self.editor:instantiate()
    self:addChild(self.editor)
    self.editor.refreshRosterSummary = function() self:refreshSummary() end
    self.editor.onBudgetInvalidated = function() self:refreshBudgetBar() end
end

function ISPNCStartingCompanionComposerWindow:setStatus(value)
    self.statusText = tostring(value or "")
    if UI.SetLabelText then
        UI.SetLabelText(self.statusLabel, self.statusText)
    elseif self.statusLabel then
        self.statusLabel:setName(self.statusText)
    end
end

local function activeSlot(session, traitID)
    if not session or type(session.GetSlot) ~= "function" then return nil end
    return session:GetSlot(traitID, false)
end

function ISPNCStartingCompanionComposerWindow:SelectCompanion(traitID)
    local slot = activeSlot(self.session, traitID)
    local selectedID = slot and slot.traitID or nil

    if not selectedID then
        self.selectedTraitID = nil
        self.currentSelection = nil
        self.adapter = nil
        if self.editor then self.editor:setAdapter(nil) end
        self:refreshSummary()
        self:setStatus(tr("UI_PNC_StartingCompanion_NoSelection",
            "No starting companion trait selected"))
        return false, "slot_not_active"
    end

    self.selectedTraitID = selectedID
    self.adapter = Adapter.New(self.session, selectedID)
    self.currentSelection = {
        traitID = selectedID,
        relationshipKind = slot.spec and slot.spec.relationshipKind,
    }
    self.editor:setAdapter(self.adapter)
    self:refreshSummary()
    self:refreshBudgetBar()
    if not self.budgetWarningText then
        self:setStatus("")
    end
    return true
end

function ISPNCStartingCompanionComposerWindow:SelectPreset(fileName)
    self.selectedPresetFile = fileName
    self.currentPresetFile = fileName
    if not self.presetCombo then return fileName end
    if fileName and self.presetCombo.selectData then
        self.presetCombo:selectData(fileName)
    elseif not fileName then
        self.presetCombo.selected = 1
    end
    return fileName
end

function ISPNCStartingCompanionComposerWindow:refreshSlots()
    local active = self.session and self.session.GetActiveSlots
        and self.session:GetActiveSlots() or {}
    local selected = self.selectedTraitID
    local selectedIsActive = false

    for _, slot in ipairs(active) do
        local spec = slot.spec or StartingTraits.GetDefinition(slot.traitID)
        local label = spec and tr(spec.uiName, spec.relationshipKind)
            or tr("UI_PNC_StartingCompanion_Companion", "Companion")

        if selected == slot.traitID then selectedIsActive = true end
        if not selected then selected = slot.traitID end
    end
    if #active == 0 then
        selected = nil
    elseif selected and not selectedIsActive then
        selected = active[1].traitID
    end
    self.selectedTraitID = selected

end

function ISPNCStartingCompanionComposerWindow:refreshPresets()
    local selected = self.selectedPresetFile
    local selectedIsAvailable = false
    self.presetCombo:clear()
    self.presetCombo:addOptionWithData(
        tr("UI_PNC_StartingCompanion_NoPreset", "No saved preset"), nil)
    for _, entry in ipairs(Store.List()) do
        if selected == entry.fileName then selectedIsAvailable = true end
        self.presetCombo:addOptionWithData(
            tostring(entry.label or entry.fileName), entry.fileName)
    end
    if not selectedIsAvailable then selected = nil end
    self:SelectPreset(selected)
end

function ISPNCStartingCompanionComposerWindow:refreshSelected()
    return self:SelectCompanion(self.selectedTraitID)
end

local function setLabelColor(label, r, g, b)
    if not label then return end
    label.r, label.g, label.b, label.a = r, g, b, 1
end

function ISPNCStartingCompanionComposerWindow:refreshBudgetBar()
    if not self.budgetPanel then return end
    local cfg = Budget.GetConfig()
    local show = cfg.enabled == true and self.session ~= nil
        and type(self.session.EvaluateBudget) == "function"
    self.budgetPanel:setVisible(show)
    self.budgetWarningText = nil
    if not show then
        self.lastBudgetEval = nil
        return
    end
    local eval = self.session:EvaluateBudget({ config = cfg })
    self.lastBudgetEval = eval
    local slotEval = self.selectedTraitID and eval.slots and eval.slots[self.selectedTraitID] or nil
    local pMods = eval.playerModifiers or {}
    if slotEval then
        local ptsText = string.format(
            tr("UI_PNC_Budget_PointsBar", "Build Points: %d / %d left"),
            slotEval.pointsRemaining,
            slotEval.pointsBudget
        )
        if UI.SetLabelText then UI.SetLabelText(self.pointsBudgetLabel, ptsText)
        else self.pointsBudgetLabel:setName(ptsText) end
        if slotEval.pointsRemaining < 0 then
            setLabelColor(self.pointsBudgetLabel, 0.98, 0.42, 0.42)
        elseif slotEval.pointsRemaining == 0 then
            setLabelColor(self.pointsBudgetLabel, 0.90, 0.92, 0.78)
        else
            setLabelColor(self.pointsBudgetLabel, 0.56, 0.92, 0.68)
        end
        local negNote = slotEval.negativeRefundCapped
            and string.format(" (capped at +%d)", cfg.maxNegTraitPoints) or ""
        local crewBonus = tonumber(pMods.pointsBonus) or 0
        local crewNote = crewBonus ~= 0
            and string.format("  |  Crew Trait %s%d", crewBonus > 0 and "+" or "", crewBonus) or ""
        self.pointsBudgetLabel.tooltip = string.format(
            "Base +%d%s  |  Neg Traits +%d%s\nArchetype -%d  |  Skills -%d  |  Pos Traits -%d\nMax starting skill level: %d",
            cfg.basePoints,
            crewNote,
            slotEval.cappedNegativeRefund,
            negNote,
            slotEval.archetypeCost,
            slotEval.skillCost,
            slotEval.positiveTraitCost,
            cfg.maxSkillLevel
        )
    else
        self.pointsBudgetLabel:setName("")
        self.pointsBudgetLabel.tooltip = nil
    end

    local gearLeft, gearCap, gearLabelKey, gearFallback
    if cfg.sharedGearBudget then
        gearLeft = eval.partyGearRemaining
        gearCap = eval.partyGearBudget
        gearLabelKey = "UI_PNC_Budget_PartyGearBar"
        gearFallback = "Party Fund: $%d / $%d left"
    else
        gearCap = tonumber(eval.perSlotGearCap) or cfg.gearBudgetPerCompanion
        gearLeft = gearCap - (slotEval and slotEval.gearCost or 0)
        gearLabelKey = "UI_PNC_Budget_SlotGearBar"
        gearFallback = "Gear Budget: $%d / $%d left"
    end
    local gearText = string.format(tr(gearLabelKey, gearFallback), gearLeft, gearCap)
    if cfg.keepUnspentCash and gearLeft > 0 then
        gearText = gearText .. "  (" .. tr("UI_PNC_Budget_LeftoverToPlayer", "Leftover -> Player") .. ")"
    end
    if UI.SetLabelText then UI.SetLabelText(self.gearBudgetLabel, gearText)
    else self.gearBudgetLabel:setName(gearText) end
    if gearLeft < 0 then
        setLabelColor(self.gearBudgetLabel, 0.98, 0.42, 0.42)
    else
        setLabelColor(self.gearBudgetLabel, 0.56, 0.92, 0.68)
    end
    local fundBonusNote = ""
    if (tonumber(pMods.gearBonus) or 0) > 0 then
        fundBonusNote = "\nFunding Trait bonus: +$" .. tostring(pMods.gearBonus)
    elseif (tonumber(pMods.gearMult) or 1.0) < 0.99 then
        fundBonusNote = string.format("\nFunding Trait modifier: %d%%", math.floor((tonumber(pMods.gearMult) or 1) * 100 + 0.5))
    end
    local gearTip = string.format(
        "Spent by this companion: $%d\nTotal party gear spent: $%d / $%d%s\nCosmetic clothing is free ($0). Weapons, armor, bags & supplies use MarketSense prices.",
        slotEval and slotEval.gearCost or 0,
        eval.partyGearSpent,
        eval.partyGearBudget,
        fundBonusNote
    )
    if cfg.keepUnspentCash then
        gearTip = gearTip .. "\nAny leftover unspent cash is automatically added to your player's inventory on start."
    end
    self.gearBudgetLabel.tooltip = gearTip

    local overBudget = not eval.valid
    local slotOver = slotEval and not slotEval.valid or (cfg.sharedGearBudget and eval.partyGearRemaining < 0)
    self._budgetOver = slotOver == true
    if self.autoFitButton then self.autoFitButton:setVisible(self._budgetOver) end
    self.budgetPanel.borderColor = overBudget
        and { r = 0.85, g = 0.28, b = 0.28, a = 1 }
        or { r = 0.22, g = 0.30, b = 0.34, a = 1 }
    if overBudget and eval.errors and eval.errors[1] then
        self.budgetWarningText = eval.errors[1].message
        self:setStatus(self.budgetWarningText)
    end
end

function ISPNCStartingCompanionComposerWindow:refreshSummary()
    local rows = {}
    for _, item in ipairs(self.session and self.session:FinalSummary() or {}) do
        rows[#rows + 1] = { id = item.traitID,
            label = item.displayName or relationshipLabel(item.relationshipKind),
            subtitle = relationshipLabel(item.relationshipKind), error = item.error }
    end
    self.editor:setRoster(rows, self.selectedTraitID, function(id)
        self:SelectCompanion(id)
    end)
    self:refreshBudgetBar()
end

function ISPNCStartingCompanionComposerWindow:refresh()
    self:refreshSlots()
    self:refreshSelected()
    self:onResponsiveLayout()
end

function ISPNCStartingCompanionComposerWindow:onResponsiveLayout()
    local rect = self:getContentRect({ bottom = 10 })
    local gap = Layout.Pixels(8, self.uiScale)
    local rowHeight = Layout.Pixels(28, self.uiScale)
    self.presetCombo:setVisible(false)
    local toolbarButtons = { self.loadButton, self.saveButton }
    if self.previewButton then toolbarButtons[#toolbarButtons + 1] = self.previewButton end
    local toolbar = Layout.Flow(toolbarButtons, { x = rect.x, y = rect.y, width = rect.width },
        { scale = self.uiScale, minWidth = 78, gap = 6 })
    local exploring = self.editor and self.editor.itemExplorer and self.editor.itemExplorer:getIsVisible()
    for _, control in ipairs({ self.loadButton, self.saveButton, self.previewButton, self.resetButton, self.doneButton }) do
        if control then PNC.NPCAuthoringFields.EnableButton(control, not exploring) end
    end
    local y = toolbar.bottom + gap
    local cfg = Budget.GetConfig()
    local showBudget = self.budgetPanel ~= nil
        and cfg.enabled == true
        and self.session ~= nil
        and type(self.session.EvaluateBudget) == "function"
        and not exploring
    if self.budgetPanel then
        if self.budgetPanel.setVisible then self.budgetPanel:setVisible(showBudget) end
        if showBudget then
            local barH = math.max(rowHeight, Layout.Pixels(32, self.uiScale))
            Layout.SetBounds(self.budgetPanel, rect.x, y, rect.width, barH)
            local fitVisible = self._budgetOver == true and self.autoFitButton ~= nil
            if self.autoFitButton and self.autoFitButton.setVisible then
                self.autoFitButton:setVisible(fitVisible)
            end
            local fitW = fitVisible and Layout.Pixels(92, self.uiScale) or 0
            local innerW = math.max(1, rect.width - gap * 3 - (fitW > 0 and (fitW + gap) or 0))
            local leftW = math.floor(innerW * 0.44)
            local labelY = math.max(2, math.floor((barH - 18) / 2))
            Layout.SetBounds(self.pointsBudgetLabel, gap, labelY, leftW, barH - labelY)
            Layout.SetBounds(self.gearBudgetLabel, gap * 2 + leftW, labelY, innerW - leftW, barH - labelY)
            if fitW > 0 then
                Layout.SetBounds(self.autoFitButton, rect.width - fitW - gap, 3, fitW, barH - 6)
            end
            y = y + barH + gap
        end
    end
    local statusHeight = Layout.Pixels(22, self.uiScale)
    local footerY = rect.y + rect.height - statusHeight - gap - rowHeight
    local buttonWidth = math.min(Layout.Pixels(132, self.uiScale), (rect.width - gap) / 2)
    local footerX = rect.x + (rect.width - buttonWidth * 2 - gap) / 2
    Layout.SetBounds(self.resetButton, footerX, footerY, buttonWidth, rowHeight)
    Layout.SetBounds(self.doneButton, footerX + buttonWidth + gap, footerY, buttonWidth, rowHeight)
    Layout.SetBounds(self.editor, rect.x, y, rect.width,
        math.max(1, footerY - y - gap))
    self.editor.uiScale = self.uiScale
    self.editor:requestResponsiveLayout()
    PNC.NPCAuthoringFields.NativeMetrics(self)
    Layout.SetBounds(self.statusLabel, rect.x,
        rect.y + rect.height - statusHeight, rect.width, statusHeight)
end

function ISPNCStartingCompanionComposerWindow:currentLabel()
    if self.editor and self.editor.draft and tostring(self.editor.draft.displayName or "") ~= "" then return self.editor.draft.displayName end
    local slot = self.session and self.session:GetSlot(self.selectedTraitID, true)
    local spec = slot and slot.spec or nil
    return spec and tr(spec.uiName, spec.relationshipKind)
        or tr("UI_PNC_StartingCompanion_Companion", "Companion")
end

function ISPNCStartingCompanionComposerWindow:saveTemplate(label, fileName, library, prepared)
    local payload, reason
    if prepared then payload = prepared.preset; payload.label = label
    else payload, reason = Presets.TemplateFromSession(self.session, self.selectedTraitID, label or self:currentLabel()) end
    if not payload then return false, reason end
    local ok, saved = Store.Save(payload, payload.label or self:currentLabel(), fileName)
    if not ok then return false, saved end
    if library then
        local storage = require "PNC/Identity/PNC_UniqueNPCDefinitionStore"
        local exported, reason = storage.SaveCharacter(prepared and prepared.draft or self.editor:effectiveDraft(), fileName or Store.FileName(payload.label))
        if not exported then return false, tr("UI_PNC_Authoring_PresetOnlySaved", "Preset saved; encounter character could not be saved: ") .. tostring(reason) end
    end
    return true, saved
end

function ISPNCStartingCompanionComposerWindow:saveSet(label, fileName, prepared)
    local payload, reason
    if prepared then payload = prepared; payload.label = label
    else payload, reason = Presets.FromSession(self.session, label or tr("UI_PNC_StartingCompanion_Title", "Starting companions")) end
    if not payload then return false, reason end
    return Store.Save(payload, payload.label, fileName)
end

function ISPNCStartingCompanionComposerWindow:promptSaveSet()
    if not self.session then return false end
    if self.editor.draft and self.editor:pullForm() == false then return false end
    local preset, reason = Presets.FromSession(self.session)
    if not preset then self:setStatus(tostring(reason)); return false end
    local dialog = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringSaveDialog"
    dialog.Open(self, tr("UI_PNC_StartingCompanion_Title", "Starting companions"), nil, function(label, fileName)
        local saved, why = self:saveSet(label, fileName, preset)
        self:setStatus(saved and tr("UI_PNC_StartingCompanion_SetSaved", "Roster preset saved") or tostring(why))
        self:refreshPresets()
        local explorer = self.editor.itemExplorer
        if saved and explorer:getIsVisible() and explorer.options.mode == "preset" then self:browsePresets() end
    end, { title = tr("UI_PNC_StartingCompanion_SaveSet", "Save roster preset..."),
        help = tr("UI_PNC_Authoring_SaveRosterHelp", "Save all companions together as one reusable roster preset.") })
    return true
end

function ISPNCStartingCompanionComposerWindow:loadSelected()
    if not self.selectedPresetFile then
        return false, "preset_not_selected"
    end
    local payload, reason = Store.Load(self.selectedPresetFile)
    if not payload then return false, reason end
    local result
    result, reason = Presets.ApplyToSession(self.session, payload, {
        targetTraitID = self.selectedTraitID, activeOnly = true,
    })
    if not result then return false, reason end
    local nextTraitID = self.selectedTraitID
    local selectedWasApplied = false
    for _, id in ipairs(result.applied) do
        if id == nextTraitID then selectedWasApplied = true; break end
    end
    self:SelectCompanion(selectedWasApplied and nextTraitID or result.applied[1])
    self:setStatus(tr("UI_PNC_StartingCompanion_PresetLoaded", "Preset loaded"))
    return true
end

function ISPNCStartingCompanionComposerWindow:browsePresets()
    local portraitProviders = {}
    local function entries()
    local items = {}
    for _, entry in ipairs(Store.List()) do
        local label = tostring(entry.label or entry.fileName)
        items[#items + 1] = { id = entry.fileName, label = label, search = string.lower(label .. " " .. entry.fileName) }
    end
    return items
    end
    local items = entries()
    self.editor.itemExplorer:Show({ mode = "preset", items = items,
        title = tr("UI_PNC_Authoring_Presets", "Presets..."),
        applyLabel = tr("UI_PNC_StartingCompanion_Load", "Load"),
        contextAction = {
            title = tr("UI_PNC_StartingCompanion_SaveSet", "Save roster preset..."),
            tooltip = tr("UI_PNC_Authoring_SaveRosterHelp", "Save all companions together as one reusable roster preset."),
            onClick = function() self:promptSaveSet() end,
        },
        reloadItems = entries,
        initialID = self.selectedPresetFile,
        previewRequired = false,
        preview = function(item, index)
            if not portraitProviders[item.id] then
                local payload = Store.Load(item.id)
                if not payload then return nil end
                local previews = require 'PNC/UI/StartingCompanions/PNC_StartingCompanionPresetPreview'
                portraitProviders[item.id] = previews.BuildProvider(payload, self.session:GetContext(), self.session, self.selectedTraitID)
            end
            return portraitProviders[item.id](index)
        end,
        onDelete = function(item)
            local ok, reason = Store.Delete(item.id)
            if ok then
                if self.selectedPresetFile == item.id then self:SelectPreset(nil) end
                self:refreshPresets()
            end
            return ok, reason
        end,
        describe = function(item)
            local payload = Store.Load(item.id)
            return { { label = tr("UI_PNC_Authoring_PresetScope", "Preset scope"),
                value = payload and tr(payload.kind == "template" and "UI_PNC_Authoring_PresetSingle" or "UI_PNC_Authoring_PresetWhole",
                    payload.kind == "template" and "One companion" or "Whole companion set") or tr("UI_PNC_Authoring_UnavailableItem", "This item is unavailable") } }
        end,
        onChoose = function(item)
            self:SelectPreset(item.id)
            local ok, reason = self:loadSelected()
            if reason == "preset_no_matching_companions" then
                reason = tr("UI_PNC_StartingCompanion_PresetNoMatch", "This preset has no matching active companions")
            end
            return ok, reason
        end })
    self.editor.itemExplorer.onDismiss = function() self.editor:requestResponsiveLayout(); self:onResponsiveLayout() end
    self:onResponsiveLayout()
end

function ISPNCStartingCompanionComposerWindow:onAction(button)
    local id = button and button.internal
    if id == "randomize" then return false end
    if self.editor.itemExplorer and self.editor.itemExplorer:getIsVisible() then return false end
    if self.editor.draft and id ~= "reset" and id ~= "load" and id ~= "done" then
        if self.editor:pullForm() == false then return end
    end
    if id == "done" then
        self:finish()
        return
    end
    if id == "preview" then
        if self.editor then
            self.editor.previewExpanded = not self.editor.previewExpanded
            self.editor:requestResponsiveLayout()
        end
        return
    end
    if not self.session then
        self:setStatus(tr("UI_PNC_StartingCompanion_NoSession",
            "Starting companion session unavailable"))
        return
    end
    if not self.selectedTraitID or not activeSlot(self.session, self.selectedTraitID) then
        self:SelectCompanion(nil)
        return
    end
    if id == "save" then
        local dialog = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringSaveDialog"
        local preset, why = Presets.TemplateFromSession(self.session, self.selectedTraitID, self:currentLabel())
        if not preset then self:setStatus(tostring(why)); return end
        local prepared = { preset = preset, draft = PNC.NPCAuthoring.Registry.Copy(self.editor:effectiveDraft()) }
        dialog.Open(self, self:currentLabel(), true, function(label, fileName, library)
            local saved, why = self:saveTemplate(label, fileName, library, prepared)
            self:setStatus(saved and tr("UI_PNC_StartingCompanion_Saved", "Companion saved") or tostring(why))
            self:refreshPresets()
        end, { title = tr("UI_PNC_StartingCompanion_Save", "Save NPC preset..."), help = self.saveButton.tooltip })
    elseif id == "save_set" then
        self:promptSaveSet()
    elseif id == "load" then
        self:browsePresets()
    elseif id == "auto_fit" then
        if self.adapter and self.adapter.AutoFit then
            local ok, reason = self.adapter:AutoFit()
            self.editor:refreshFromAdapter(true)
            self:refreshSummary()
            self:onResponsiveLayout()
            self:setStatus(ok
                and tr("UI_PNC_Budget_AutoFitDone", "Companion adjusted to fit budget")
                or tostring(reason))
        end
    elseif id == "reset" then
        self.editor:invokeWorkflow(id)
        self:refreshSummary()
        self:onResponsiveLayout()
        self:setStatus(tr("UI_PNC_StartingCompanion_ResetDone", "Companion reset to default"))
    end
end

function ISPNCStartingCompanionComposerWindow:close()
    return false
end

function ISPNCStartingCompanionComposerWindow:finish()
    if self.editor then
        if self.editor:pullForm() == false then return false end
        if self.editor.appearanceTab then self.editor.appearanceTab:onStopVoice() end
    end
    self:setVisible(false)
    if self.modalRoot then
        if self.saveGeometry then self:saveGeometry(true) end
        self.modalRoot:setVisible(false)
        self.modalRoot:removeChild(self)
        self.modalRoot:removeFromUIManager()
        self.modalRoot = nil
    else
        self:removeFromUIManager()
    end
    UIState.instance = nil
end

function ISPNCStartingCompanionComposerWindow:new(x, y, width, height, options)
    local object = PsychopatzFixedWindow.new(self, x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    object.session = options and options.session
    return object
end

local function mountComposer(window)
    if not ISPanel or not getCore then
        window:addToUIManager()
        return
    end

    -- One root makes native input dispatch visit the composer before the
    -- background. Independent top-level windows can change stacking order.
    local root = ISPanel:new(0, 0, 1, 1)
    root.background = false
    local function consume() return true end
    root.onMouseDown, root.onMouseUp = consume, consume
    root.onRightMouseDown, root.onRightMouseUp = consume, consume
    root.onMouseWheel = consume
    function root:update()
        local core = getCore()
        local width, height = core:getScreenWidth(), core:getScreenHeight()
        if self.width ~= width then self:setWidth(width) end
        if self.height ~= height then self:setHeight(height) end
    end
    root:initialise()
    root:instantiate()
    root:update()
    root:addChild(window)
    root:addToUIManager()
    root:bringToTop()
    window.modalRoot = root
end

function UIState.IsOpen()
    return UIState.instance ~= nil
end

function UIState.Open(session)
    if not session then return nil, "session_missing" end
    local window = UIState.instance
    if not window then
        window = UI.NewWindow(ISPNCStartingCompanionComposerWindow, {
            title = tr("UI_PNC_StartingCompanion_Title",
                "Starting Companions"),
            session = session,
            resizable = true,
            responsiveSpec = {
                width = 1060, height = 800, minWidth = 820, minHeight = 620,
                maxWidth = 1600, maxHeight = 1100,
            },
        })
        window:initialise()
        window:instantiate()
        mountComposer(window)
        UIState.instance = window
    else
        window.session = session
        window:setVisible(true)
        local root = window.modalRoot or window
        root:bringToTop()
    end
    window:refresh()
    return window
end

function UIState.Close()
    if UIState.instance then UIState.instance:finish() end
end

return UIState
