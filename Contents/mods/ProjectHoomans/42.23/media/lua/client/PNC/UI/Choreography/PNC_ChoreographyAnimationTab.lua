-- Compatibility and load-order hub for the Puppet Opera animation catalog tab.
--
-- Keep this public module path and class name stable.  The implementation is
-- split into cohesive UI spokes so the debug window can continue constructing
-- both catalog variants through the existing global class contract.

require "ISUI/ISPanel"
require "ISUI/ISComboBox"
require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}

local UI = PsychopatzCore.UI
local Internal = PNC.ChoreographyAnimationTabInternal
if not Internal then
    Internal = {}
    PNC.ChoreographyAnimationTabInternal = Internal
end
Internal.UI = UI
Internal.Layout = UI.Layout
Internal.addDetail = UI.AddKeyValue

ISPNCChoreographyAnimationTab = ISPanel:derive(
    "ISPNCChoreographyAnimationTab")
do -- [folded from PNC_ChoreographyAnimationTab_Presentation]
-- Presentation helpers for the Puppet Opera animation catalog tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyAnimationTabInternal
local Layout = Internal.Layout

local function resizeRows(list, itemHeight)
    if not list then return end
    itemHeight = math.max(1, math.floor(itemHeight))
    list.itemheight = itemHeight
    for _, item in ipairs(list.items or {}) do
        item.height = itemHeight
    end
    if list.setScrollHeight then
        list:setScrollHeight(#(list.items or {}) * itemHeight)
    end
end

local function tr(key, fallback)
    local translation = PNC.Translation
    local value = translation and translation.GetKey
        and translation.GetKey(key, fallback) or fallback
    if not value or value == "" or value == key then return fallback end
    return value
end

local function conditionText(condition)
    return tostring(condition.name or "?") .. "="
        .. tostring(condition.value or "?")
end

local function selectorText(entry)
    local values = {}
    for _, condition in ipairs(entry.conditions or {}) do
        if condition.name ~= "PNCActor" and condition.name ~= "BumpType"
        then
            values[#values + 1] = conditionText(condition)
        end
    end
    return table.concat(values, ", ")
end

local function drawCatalogItem(list, y, row, alternate)
    local entry = row.item
    local selected = list.selected == row.index
    if selected then
        list:drawRect(0, y, list:getWidth(), list.itemheight,
            0.38, 0.20, 0.48, 0.82)
    elseif alternate then
        list:drawRect(0, y, list:getWidth(), list.itemheight,
            0.12, 0.16, 0.18, 0.20)
    end
    local width = math.max(32, list:getWidth() - 16)
    local title = Layout.Ellipsize(
        tostring(entry.node or entry.file or "?"),
        UIFont.Small,
        width
    )
    local clip = Layout.Ellipsize(
        tostring(entry.anim or "(no direct clip)"),
        UIFont.Small,
        width
    )
    local selector = selectorText(entry)
    list:drawText(title, 8, y + 4,
        entry.playable and 0.92 or 0.62,
        entry.playable and 0.94 or 0.62,
        entry.playable and 1.00 or 0.62, 1, UIFont.Small)
    list:drawText(clip, 8, y + 21,
        0.62, 0.82, 0.95, 1, UIFont.Small)
    list:drawText(
        Layout.Ellipsize(
            selector ~= "" and selector or tostring(entry.path or "-"),
            UIFont.Small,
            math.max(32, list:getWidth() - 16)
        ),
        8, y + 38,
        0.66, 0.70, 0.74, 1, UIFont.Small
    )
    local approved = entry.choreographyApproved == true
    list:drawTextRight(
        approved and "SERVER OK" or "catalog",
        list:getWidth() - 8,
        y + 4,
        approved and 0.42 or 0.70,
        approved and 0.92 or 0.72,
        approved and 0.58 or 0.72,
        1,
        UIFont.Small
    )
    return y + list.itemheight
end

Internal.resizeRows = resizeRows
Internal.tr = tr
Internal.selectorText = selectorText
Internal.drawCatalogItem = drawCatalogItem
end
do -- [folded from PNC_ChoreographyAnimationTab_Lifecycle]
-- Widget construction and context lifecycle for the animation catalog tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyAnimationTabInternal
local UI = Internal.UI
local tr = Internal.tr
local drawCatalogItem = Internal.drawCatalogItem
local Class = ISPNCChoreographyAnimationTab

function Class:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function Class:createChildren()
    ISPanel.createChildren(self)
    self.search = UI.CreateSearchEntry(self, {
        clearButton = true,
        width = 100,
        height = 26,
        onTextChange = function()
            self:updateQuery()
            self:refreshCatalog()
        end,
    })
    self.filter = ISComboBox:new(0, 0, 190, 26, self,
        ISPNCChoreographyAnimationTab.onFilterChanged)
    self.filter:initialise()
    self.filter:instantiate()
    self:addChild(self.filter)

    self.list = UI.CreateList(self, {
        itemHeight = 56,
        doDrawItem = drawCatalogItem,
    })
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 25,
        valueXRatio = 0.34,
        valueXMax = 108,
        ellipsize = true,
        labelX = 8,
        labelY = 6,
        valueY = 6,
        drawSelection = false,
    })
    self.assignButton = UI.CreateButton(self, {
        id = "assign",
        title = tr("UI_PNC_Choreography_AssignSelectedBeat",
            "Assign to selected beat"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return ISPNCChoreographyAnimationTab.onAction(self, button)
        end),
        variant = "selected",
    })
    self.previewButton = UI.CreateButton(self, {
        id = "preview",
        title = tr("UI_PNC_Choreography_Preview", "Preview selected"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return ISPNCChoreographyAnimationTab.onAction(self, button)
        end),
        variant = "quiet",
    })
    self.stopPreviewButton = UI.CreateButton(self, {
        id = "stop_preview",
        title = tr("UI_PNC_Choreography_StopPreview", "Stop preview"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return ISPNCChoreographyAnimationTab.onAction(self, button)
        end),
        variant = "danger",
    })
    self.loopPreviewButton = UI.CreateButton(self, {
        id = "loop_preview",
        title = tr("UI_PNC_Choreography_LoopPreview", "Loop preview: OFF"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return ISPNCChoreographyAnimationTab.onAction(self, button)
        end),
        variant = "quiet",
    })
    self.catalogName = "player"
    self.targets = {}
    self.ownerWindow = nil
    self:rebuildFilter()
end

function Class:setContext(window, catalogName)
    self.ownerWindow = window
    self.catalogName = catalogName or self.catalogName
    self:rebuildFilter()
    self:refreshCatalog()
end
end
require "PNC/UI/Choreography/PNC_ChoreographyAnimationTab_Catalog"
do -- [folded from PNC_ChoreographyAnimationTab_Details]
-- Selected-entry detail projection for the animation catalog tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyAnimationTabInternal
local addDetail = Internal.addDetail
local selectorText = Internal.selectorText
local Class = ISPNCChoreographyAnimationTab

function Class:refreshDetails()
    if not self.details then return end
    self.details:clear()
    local entry = self:getSelectedEntry()
    if not entry then
        addDetail(self.details, "Selection", "No matching catalog entry", true)
        return
    end
    local owner = self.ownerWindow
    local model = owner and owner.model
    if not model then
        addDetail(self.details, "Selection", "Model unavailable", true)
        return
    end
    local approved = self.catalogName == "player"
        and model.IsPlayerEntryServerApproved(entry)
        or model.IsNPCEntryServerApproved(entry)
    local actorID = model.GetActorForCatalog(self.catalogName)
    local selectedActor
    for _, row in ipairs(model.GetActorRows(model.GetSnapshot()) or {}) do
        if actorID and tostring(row.id) == tostring(actorID) then
            selectedActor = row
            break
        end
    end
    addDetail(self.details, "Actor slot",
        selectedActor and selectedActor.label or "No actor slot selected",
        selectedActor == nil)
    addDetail(self.details, "Scene slot", actorID or "-", actorID == nil)
    addDetail(self.details, "Kind",
        selectedActor and selectedActor.kind or "unbound",
        selectedActor == nil or selectedActor.kind == "unbound")
    addDetail(self.details, "Binding",
        selectedActor and (selectedActor.liveName or selectedActor.bindingID)
            or "-",
        selectedActor == nil or not selectedActor.bindingID)
    addDetail(self.details, "Live ID",
        selectedActor and selectedActor.liveID or "-",
        selectedActor == nil or not selectedActor.liveID)
    if actorID then
        addDetail(self.details, "Assignment", model.GetSelectionSummary(actorID))
    end
    addDetail(self.details, "Catalog", self.catalogName)
    local capability = entry.choreographyCapability
    addDetail(self.details, "Capability",
        capability and capability.id or "unregistered",
        not capability or capability.scenePolicy ~= "scene_approved")
    addDetail(self.details, "Scene policy",
        capability and capability.scenePolicy or "preview_only",
        not capability or capability.scenePolicy ~= "scene_approved")
    if capability and capability.warning then
        addDetail(self.details, "Safety note", capability.warning, true)
    end
    addDetail(self.details, "State", entry.state)
    addDetail(self.details, "Source", entry.source or entry.folder)
    local route = entry.route
    if self.catalogName == "npc" then
        route = model.EntryBumpType(entry)
            and "zombie_bump -> XML" or "native clip preview only"
    end
    addDetail(self.details, "Route", route or "player_action")
    if self.catalogName == "player" and entry.bridgePath then
        addDetail(self.details, "Bridge", entry.bridgePath)
    end
    addDetail(self.details, "Node", entry.node)
    addDetail(self.details, "Clip", entry.anim or "(none)", not entry.anim)
    addDetail(self.details, "File", entry.path or entry.file)
    if self.catalogName == "player" then
        addDetail(self.details, "Action", entry.action or entry.emote or "-")
        addDetail(self.details, "Mode", entry.mode)
        addDetail(self.details, "Entry ID", model.PlayerEntryID(entry))
        addDetail(self.details, "MP policy",
            approved
                and "server-approved" or "local preview only",
            not approved)
    else
        local bump = model.EntryBumpType(entry)
        local selectors = selectorText(entry)
        addDetail(self.details, "BumpType", bump or "-", not bump)
        addDetail(self.details, "Selectors",
            selectors ~= "" and selectors or "none",
            selectors ~= "")
        addDetail(self.details, "Direct route",
            bump and (entry.choreographyDirect and "yes"
                or "requires selectors") or "preview only",
            not (bump and entry.choreographyDirect))
        addDetail(self.details, "Entry ID", model.NPCEntryID(entry))
        addDetail(self.details, "MP policy",
            approved
                and "server-approved" or "local preview only",
            not approved)
    end
    addDetail(self.details, "Playback",
        (entry.looped and "looped" or "one-shot") .. " @ "
            .. tostring(entry.speed or 1.0))
    addDetail(self.details, "Events", tostring(#(entry.events or {})))
end
end
require "PNC/UI/Choreography/PNC_ChoreographyAnimationTab_Actions"
require "PNC/UI/Choreography/PNC_ChoreographyAnimationTab_Responsive"

return ISPNCChoreographyAnimationTab
