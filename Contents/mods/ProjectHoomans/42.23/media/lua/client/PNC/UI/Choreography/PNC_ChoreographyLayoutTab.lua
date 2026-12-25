-- Compatibility and load-order hub for the Puppet Opera layout editor.
--
-- Keep this public module path and class name stable.  The implementation is
-- split into cohesive UI spokes so callers do not need to know the internal
-- migration and Project Zomboid's Lua load order remains explicit.

require "ISUI/ISPanel"
require "PsychopatzCore/UI/PsychopatzUI"
require "PNC/UI/Choreography/PNC_ChoreographyAnchorGrid"
require "PNC/UI/Choreography/PNC_ChoreographyTimelinePanel"

PNC = PNC or {}

local UI = PsychopatzCore.UI
local Internal = PNC.ChoreographyLayoutTabInternal
if not Internal then
    Internal = {}
    PNC.ChoreographyLayoutTabInternal = Internal
end
Internal.UI = UI
Internal.Layout = UI.Layout
Internal.addDetail = UI.AddKeyValue

ISPNCChoreographyLayoutTab = ISPanel:derive("ISPNCChoreographyLayoutTab")

require "PNC/UI/Choreography/PNC_ChoreographyLayoutTab_Presentation"
require "PNC/UI/Choreography/PNC_ChoreographyLayoutTab_LiveDrag"
do -- [folded from PNC_ChoreographyLayoutTab_Lifecycle]
-- Lifecycle, widget construction, and actions for the Puppet Opera layout tab.

PNC = PNC or {}

local Internal = PNC.ChoreographyLayoutTabInternal
local UI = Internal.UI
local tr = Internal.tr
local Class = ISPNCChoreographyLayoutTab

function Class:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function Class:createChildren()
    ISPanel.createChildren(self)
    self.actorList = UI.CreateList(self, {
        itemHeight = 50,
        doDrawItem = Internal.drawActorRow,
    })
    self.actorList.onMouseDown = function(list, x, y)
        ISScrollingListBox.onMouseDown(list, x, y)
        local selected = list:getItem()
        if selected and selected.item and self.model then
            local pendingLive = self.model.GetPendingLiveActorID
                and self.model.GetPendingLiveActorID() or nil
            if pendingLive and self.model.BindLiveActor then
                if selected.item.liveID
                    and tostring(selected.item.liveID) ~= tostring(pendingLive)
                    and self.model.UnbindLiveActor
                then
                    self.model.UnbindLiveActor(selected.item.id)
                end
                local ok, reason = self.model.BindLiveActor(
                    selected.item.id,
                    pendingLive
                )
                if self.ownerWindow and self.ownerWindow.setEditorStatus then
                    self.ownerWindow:setEditorStatus(
                        ok and "live_actor_added_to_scene" or reason,
                        not ok
                    )
                end
            else
                self.model.SelectActor(selected.item.id)
            end
            self:refresh()
            if self.ownerWindow then self.ownerWindow:refreshViews() end
        end
    end

    self.liveList = UI.CreateList(self, {
        itemHeight = 50,
        doDrawItem = Internal.drawLiveRow,
    })
    self.liveList.onMouseDown = function(list, x, y)
        ISScrollingListBox.onMouseDown(list, x, y)
        local selected = list:getItem()
        if selected and selected.item and self.model then
            local accepted, reason = self.model.SelectLiveActor(
                selected.item.id
            )
            self.liveDragPending = true
            self.liveDragActorID = selected.item.id
            self.liveDragX = 0
            self.liveDragY = 0
            self.liveDragging = false
            self:setLivePointerFromEvent(list, x, y)
            list:setCapture(true)
            -- Do not clear/rebuild the captured list during mouse-down.  The
            -- native list can drop capture when its items are cleared; status
            -- and marker selection are rendered from the model on the next
            -- frame, while the full refresh happens after the drop.
            if self.ownerWindow then
                self.ownerWindow:setEditorStatus(
                    accepted and "live_actor_selected_drag_to_grid" or reason,
                    not accepted
                )
            end
        end
        return true
    end
    self.liveList.onMouseMove = function(list, dx, dy)
        if self:updateLiveDrag(dx, dy) then return true end
        return ISScrollingListBox.onMouseMove(list, dx, dy)
    end
    self.liveList.onMouseMoveOutside = function(list, dx, dy)
        if self:updateLiveDrag(dx, dy) then return true end
        return ISScrollingListBox.onMouseMoveOutside(list, dx, dy)
    end
    self.liveList.onMouseUp = function(list, x, y)
        if self:finishLiveDrag(list, x, y) then return true end
        return ISScrollingListBox.onMouseUp(list, x, y)
    end
    self.liveList.onMouseUpOutside = function(list, x, y)
        if self:finishLiveDrag(list, x, y) then return true end
        return ISScrollingListBox.onMouseUpOutside(list, x, y)
    end

    self.grid = ISPNCChoreographyAnchorGrid:new(0, 0, 1, 1)
    self.grid:initialise()
    self.grid:instantiate()
    self:addChild(self.grid)

    self.timeline = ISPNCChoreographyTimelinePanel:new(0, 0, 1, 1)
    self.timeline:initialise()
    self.timeline:instantiate()
    self:addChild(self.timeline)
    -- Compatibility alias for layout extensions; this is now a flow panel,
    -- not the old key/value metadata dump.
    self.details = self.timeline
    self.removeButton = UI.CreateButton(self, {
        id = "remove_actor",
        title = tr("UI_PNC_Choreography_RemoveActor", "Remove selected actor"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return self:onAction(button)
        end),
        variant = "danger",
    })
    self.addButton = UI.CreateButton(self, {
        id = "add_actor",
        title = tr("UI_PNC_Choreography_AddActor", "Add actor slot"),
        target = self,
        onclick = UI.ButtonCallback(function(button)
            return self:onAction(button)
        end),
        variant = "quiet",
    })
end

function Class:setContext(window)
    self.ownerWindow = window
    self.model = window and window.model or nil
    self.grid:setModel(self.model)
    self.grid.ownerWindow = window
    self.timeline.ownerWindow = window
    self.timeline:setModel(self.model)
    self:refresh()
end

function Class:onAction(button)
    local id = button and button.internal or ""
    if not self.model then return false end
    local accepted
    local reason
    if id == "add_actor" then
        accepted, reason = self.model.AddActorContainer()
    elseif id == "remove_actor" then
        accepted, reason = self.model.RemoveActor(
            self.model.GetSelectedActorID()
        )
    else
        return false
    end
    if self.ownerWindow then
        self.ownerWindow:setEditorStatus(reason or "actor_removed", not accepted)
        self.ownerWindow:refreshViews()
    end
    return accepted == true
end
end
do -- [folded from PNC_ChoreographyLayoutTab_Refresh]
-- Model-to-widget projection for the Puppet Opera layout editor.

PNC = PNC or {}

local Internal = PNC.ChoreographyLayoutTabInternal
local Class = ISPNCChoreographyLayoutTab

function Class:refresh()
    if not self.model or not self.actorList then return end
    local selectedID = self.model.GetSelectedActorID()
    local snapshot = self.model.GetSnapshot()
    local actorRows = self.model.GetActorRows(snapshot)
    self.actorList:clear()
    local selectedIndex = nil
    for index, row in ipairs(actorRows) do
        self.actorList:addItem(row.id, row)
        if tostring(row.id) == tostring(selectedID) then
            selectedIndex = index
        end
    end
    self.actorList.selected = selectedIndex or 0

    if not self.liveDragPending then
        self.liveList:clear()
        local selectedLiveIndex = nil
        for index, row in ipairs(self.model.GetLiveActorRows(
            self.model.GetActorDiscoveryRadius()
        )) do
            self.liveList:addItem(row.id, row)
            if tostring(row.id) == tostring(
                self.model.GetPendingLiveActorID()
                    or self.model.GetSelectedNPCID()
                    or ""
            ) then
                selectedLiveIndex = index
            end
        end
        self.liveList.selected = selectedLiveIndex or 0
    end

    if self.timeline then self.timeline:refresh() end
end
end
require "PNC/UI/Choreography/PNC_ChoreographyLayoutTab_Responsive"

return ISPNCChoreographyLayoutTab
