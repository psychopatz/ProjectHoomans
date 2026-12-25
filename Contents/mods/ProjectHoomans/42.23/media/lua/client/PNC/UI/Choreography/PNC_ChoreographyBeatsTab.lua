-- Compatibility and load-order hub for the Puppet Opera beat editor tab.
--
-- Keep this public module path and class name stable. The implementation is
-- split into cohesive UI spokes so callers do not need to know how the tab is
-- assembled.

require "ISUI/ISPanel"
require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}

local UI = PsychopatzCore.UI
local Internal = PNC.ChoreographyBeatsTabInternal
if not Internal then
    Internal = {}
    PNC.ChoreographyBeatsTabInternal = Internal
end
Internal.UI = UI
Internal.Layout = UI.Layout
Internal.addDetail = UI.AddKeyValue

ISPNCChoreographyBeatsTab = ISPanel:derive("ISPNCChoreographyBeatsTab")
do -- [folded from PNC_ChoreographyBeatsTab_Presentation]
-- Translation and row rendering helpers for the Puppet Opera beat tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyBeatsTabInternal
local Layout = Internal.Layout

local function tr(key, fallback)
    local translation = PNC.Translation
    local getter = translation and translation.GetKey
    local value = type(getter) == "function"
        and getter(key, fallback) or fallback
    if not value or value == "" or value == key then return fallback end
    return value
end

local function drawBeatItem(list, y, row, alternate)
    if type(row) ~= "table" then return y + list.itemheight end
    local beat = type(row.item) == "table" and row.item or {}
    local selected = list.selected == row.index
    if selected then
        list:drawRect(0, y, list:getWidth(), list.itemheight,
            0.35, 0.20, 0.48, 0.82)
    elseif alternate then
        list:drawRect(0, y, list:getWidth(), list.itemheight,
            0.12, 0.16, 0.18, 0.20)
    end
    local modeTag = beat.mode and beat.mode ~= "timed"
        and (" [" .. tostring(beat.mode) .. "]") or ""
    list:drawText(
        tostring(row.index) .. ".  " .. tostring(beat.id) .. modeTag,
        8, y + 5,
        0.92, 0.94, 1.00, 1, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(
            tostring(beat.summary or row.summary or "No tracks assigned"),
            UIFont.Small,
            math.max(32, list:getWidth() - 28)
        ),
        8, y + 24,
        0.62, 0.82, 0.95, 1, UIFont.Small
    )
    list:drawTextRight(
        tostring(beat.durationMs or "-") .. " ms",
        list:getWidth() - 20,
        y + 5,
        0.72, 0.78, 0.84, 1, UIFont.Small
    )
    return y + list.itemheight
end

Internal.tr = tr
Internal.drawBeatItem = drawBeatItem
end
do -- [folded from PNC_ChoreographyBeatsTab_Interaction]
-- Input routing for the Puppet Opera beat list.

PNC = PNC or {}

local Class = ISPNCChoreographyBeatsTab

function Class:onBeatListMouseDown(list, x, y)
    if ISScrollingListBox
        and type(ISScrollingListBox.onMouseDown) == "function"
    then
        ISScrollingListBox.onMouseDown(list, x, y)
    end
    local selected = list and type(list.getItem) == "function"
        and list:getItem() or nil
    local model = self.model
    if not selected or not selected.index or not model
        or type(model.SelectBeat) ~= "function"
    then
        return false
    end
    model.SelectBeat(selected.index)
    self:refresh()
    local owner = self.ownerWindow
    if owner and type(owner.refreshViews) == "function" then
        owner:refreshViews()
    end
    return true
end
end
do -- [folded from PNC_ChoreographyBeatsTab_Lifecycle]
-- Widget construction and context lifecycle for the Puppet Opera beat tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyBeatsTabInternal
local UI = Internal.UI
local tr = Internal.tr
local drawBeatItem = Internal.drawBeatItem
local Class = ISPNCChoreographyBeatsTab

function Class:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function Class:createChildren()
    ISPanel.createChildren(self)
    self.beatList = UI.CreateList(self, {
        itemHeight = 50,
        doDrawItem = drawBeatItem,
    })
    self.beatList.onMouseDown = function(list, x, y)
        return self:onBeatListMouseDown(list, x, y)
    end
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 25,
        valueXRatio = 0.34,
        valueXMax = 112,
        ellipsize = true,
        labelX = 8,
        labelY = 6,
        valueY = 6,
        drawSelection = false,
    })
    self.durationEntry = UI.CreateTextEntry(self, {
        clearButton = false,
        width = 100,
        height = 26,
    })
    self.applyDurationButton = UI.CreateButton(self, {
        id = "apply_duration",
        title = tr("UI_PNC_Choreography_ApplyDuration", "Apply duration"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return self:onAction(button)
        end),
        variant = "selected",
    })
    self.buttons = {}
    for _, definition in ipairs({
        { "add", "ADD BEAT", "selected" },
        { "duplicate", "DUPLICATE", "quiet" },
        { "remove", "REMOVE", "danger" },
        { "up", "MOVE UP", "quiet" },
        { "down", "MOVE DOWN", "quiet" },
    }) do
        local button = UI.CreateButton(self, {
            id = definition[1],
            title = definition[2],
            target = self,
            onclick = UI.ButtonCallback(function(clicked)
                return self:onAction(clicked)
            end),
            variant = definition[3],
        })
        self.buttons[#self.buttons + 1] = button
        self[definition[1] .. "Button"] = button
    end
end

function Class:setContext(window)
    self.ownerWindow = window
    self.model = window and window.model or nil
    self:refresh()
end
end
do -- [folded from PNC_ChoreographyBeatsTab_Refresh]
-- Model-to-widget projection for the Puppet Opera beat tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyBeatsTabInternal
local addDetail = Internal.addDetail
local Class = ISPNCChoreographyBeatsTab

local function hasMethod(target, name)
    return target and type(target[name]) == "function"
end

function Class:refresh()
    local model = self.model
    if not model or not self.beatList
        or not hasMethod(model, "GetSelectedBeatIndex")
        or not hasMethod(model, "GetBeatRows")
        or not hasMethod(model, "GetSelectedBeat")
    then
        return
    end
    local selectedIndex = model.GetSelectedBeatIndex()
    self.beatList:clear()
    local rows = model.GetBeatRows()
    if type(rows) ~= "table" then rows = {} end
    for index, row in ipairs(rows) do
        if type(row) == "table" then
            self.beatList:addItem(row.id, row)
            if index == selectedIndex then self.beatList.selected = index end
        end
    end
    if #self.beatList.items > 0
        and (tonumber(self.beatList.selected) or 0) < 1
    then
        self.beatList.selected = 1
    end
    local beat = model.GetSelectedBeat()
    if self.durationEntry and type(self.durationEntry.setText) == "function" then
        self.durationEntry:setText(tostring(beat and beat.durationMs or ""))
    end
    if not self.details or type(self.details.clear) ~= "function" then
        return
    end
    self.details:clear()
    if type(beat) ~= "table" then
        addDetail(self.details, "Selection", "No beat selected", true)
        return
    end
    addDetail(self.details, "Beat", beat.id)
    addDetail(self.details, "Mode", tostring(beat.mode or "timed"))
    addDetail(self.details, "Duration", tostring(beat.durationMs) .. " ms")
    addDetail(self.details, "Phase lock", tostring(beat.phaseLock or "none"))
    addDetail(self.details, "Synchronization",
        beat.synchronization or "arrival_and_start_barrier")
    if hasMethod(model, "GetActorRows") then
        local actors = model.GetActorRows(nil)
        if type(actors) == "table" then
            for _, actor in ipairs(actors) do
                if type(actor) == "table" then
                    local actorDisplay = actor.liveName
                        and (tostring(actor.liveName) .. " (" .. tostring(actor.label) .. ")")
                        or tostring(actor.label)
                    local summary = "-"
                    if hasMethod(model, "GetSelectionSummary") then
                        summary = model.GetSelectionSummary(actor.id)
                    end
                    addDetail(
                        self.details,
                        "Track " .. tostring(actor.id),
                        actorDisplay .. " -> " .. tostring(summary),
                        actor.supported ~= true
                    )
                end
            end
        end
    end
    if not hasMethod(model, "GetValidation") then
        addDetail(self.details, "MP policy", "validation unavailable", true)
        return
    end
    local schemaOK, runtimeReason = model.GetValidation()
    addDetail(self.details, "MP policy",
        not schemaOK and "invalid draft"
            or (runtimeReason and "local preview; server will reject"
                or "server-approved"),
        not schemaOK or runtimeReason ~= nil)
end
end
do -- [folded from PNC_ChoreographyBeatsTab_Actions]
-- Mutation routing for the Puppet Opera beat tab.

PNC = PNC or {}

local Class = ISPNCChoreographyBeatsTab

local function hasMethod(target, name)
    return target and type(target[name]) == "function"
end

local function reportUnavailable(self, reason)
    local owner = self.ownerWindow
    if owner and type(owner.setEditorStatus) == "function" then
        owner:setEditorStatus(reason, true)
    end
    return false
end

function Class:onAction(button)
    local model = self.model
    if not model then return reportUnavailable(self, "beat_model_unavailable") end
    local id = button and button.internal or ""
    local method
    local argument
    if id == "add" or id == "duplicate" then
        method = "AddBeat"
    elseif id == "remove" then
        method = "RemoveBeat"
    elseif id == "up" then
        method = "MoveBeat"
        argument = -1
    elseif id == "down" then
        method = "MoveBeat"
        argument = 1
    elseif id == "apply_duration" then
        method = "SetBeatDuration"
        if not self.durationEntry
            or type(self.durationEntry.getText) ~= "function"
        then
            return reportUnavailable(self, "duration_input_unavailable")
        end
        argument = self.durationEntry:getText()
    else
        local owner = self.ownerWindow
        if owner and type(owner.setEditorStatus) == "function" then
            owner:setEditorStatus("unknown_beat_action", true)
        end
        return false
    end
    if not hasMethod(model, method) then
        return reportUnavailable(self, "beat_model_unavailable")
    end
    local accepted
    local reason
    if argument == nil then
        accepted, reason = model[method]()
    else
        accepted, reason = model[method](argument)
    end
    if not accepted then
        local owner = self.ownerWindow
        if owner and type(owner.setEditorStatus) == "function" then
            owner:setEditorStatus(reason)
        end
        return false
    end
    local owner = self.ownerWindow
    if owner then
        if type(owner.setEditorStatus) == "function" then
            owner:setEditorStatus("beat_updated")
        end
        if type(owner.refreshViews) == "function" then
            owner:refreshViews()
        end
    end
    return true
end
end
do -- [folded from PNC_ChoreographyBeatsTab_Responsive]
-- Responsive geometry for the Puppet Opera beat tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyBeatsTabInternal
local Layout = Internal.Layout
local Class = ISPNCChoreographyBeatsTab

function Class:onResponsiveLayout()
    if not Layout or type(Layout.SetBounds) ~= "function" then return end
    local scale = self.ownerWindow and self.ownerWindow.uiScale
    local pad = Layout.Pixels(8, scale)
    local top = Layout.Pixels(4, scale)
    local leftWidth = math.max(Layout.Pixels(200, scale),
        math.floor(self:getWidth() * 0.36))
    leftWidth = math.min(leftWidth,
        math.max(Layout.Pixels(1, scale), self:getWidth() - pad * 3
            - Layout.Pixels(190, scale)))
    local bottom = Layout.Pixels(132, scale)
    Layout.SetBounds(self.beatList, pad, top, leftWidth,
        self:getHeight() - top - Layout.Pixels(44, scale))
    Layout.SetBounds(self.durationEntry, pad,
        self:getHeight() - Layout.Pixels(34, scale),
        Layout.Pixels(120, scale), Layout.Pixels(26, scale))
    Layout.SetBounds(self.applyDurationButton,
        pad + Layout.Pixels(128, scale),
        self:getHeight() - Layout.Pixels(34, scale),
        Layout.Pixels(140, scale), Layout.Pixels(26, scale))
    local rightX = leftWidth + pad * 2
    Layout.SetBounds(self.details, rightX, top,
        math.max(1, self:getWidth() - rightX - pad),
        math.max(1, self:getHeight() - top - bottom))
    local buttonAreaWidth = math.max(1, self:getWidth() - rightX - pad)
    local columns = buttonAreaWidth >= Layout.Pixels(500, scale) and 5 or 3
    local buttonWidth = math.max(Layout.Pixels(64, scale),
        math.floor((buttonAreaWidth - pad * (columns - 1)) / columns))
    local buttonTop = self:getHeight() - Layout.Pixels(98, scale)
    for index, button in ipairs(self.buttons or {}) do
        local row = math.floor((index - 1) / columns)
        local column = (index - 1) % columns
        Layout.SetBounds(button,
            rightX + column * (buttonWidth + pad),
            buttonTop + row * Layout.Pixels(31, scale),
            buttonWidth, Layout.Pixels(26, scale))
    end
end
end
return ISPNCChoreographyBeatsTab
