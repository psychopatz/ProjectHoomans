-- Dedicated non-collapsible modal for RimWorld-style sleepable object
-- assignment inside a Base Zone: displays vanilla BedType tier, active
-- occupant(s), Bedroom/Hospital toggle buttons, and a styled scrollable list
-- of owned colonists (locked when Hospital mode is active).
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.BedAssignmentModal = PNC.BedAssignmentModal or {}

local Modal = PNC.BedAssignmentModal
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Theme = UI.Theme

local BED_TIER_FALLBACK = {
    goodBedPillow    = "Good (with Pillow)",
    goodBed          = "Good",
    averageBedPillow = "Average (with Pillow)",
    averageBed       = "Average",
    badBedPillow     = "Poor (with Pillow)",
    badBed           = "Poor",
    floor            = "Floor (Worst)",
}

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    if value and value ~= "" and value ~= key then return value end
    if getText and key then
        local v2 = getText(key)
        if v2 and v2 ~= "" and v2 ~= key then return v2 end
    end
    return fallback
end

function Modal.FormatBedTier(bedType)
    local key = tostring(bedType or "averageBed")
    if key == "" then key = "averageBed" end
    local vanillaKey = "Tooltip_BedType_" .. key
    local fallback = BED_TIER_FALLBACK[key] or key
    return tr(vanillaKey, fallback)
end

local function setButtonEnabled(button, enabled)
    if not button then return end
    if button.setEnable then
        button:setEnable(enabled == true)
    else
        button.enable = enabled == true
    end
end

local function setButtonTitle(button, title)
    if not button then return end
    if button.setTitle then
        button:setTitle(title)
    else
        button.title = title
    end
end

local function currentSettlement()
    local mgmt = PNC.ColonyManagementContext
    if mgmt and type(mgmt.GetOwnedSettlement) == "function" then
        return mgmt.GetOwnedSettlement()
    end
    local state = PNC.Network and PNC.Network.ClientState or nil
    return state and ((state.colonyBase and state.colonyBase.settlement)
        or (state.colonyManagement and state.colonyManagement.settlement)) or nil
end

local function _compareSort1(a, b) return a.name < b.name end

local function collectOwnedColonists(settlement)
    local state = PNC.Network and PNC.Network.ClientState or nil
    local mgmt = state and state.colonyManagement or nil
    local factionId = tostring(settlement and settlement.factionId or "")
    local colonyId = tostring(settlement and settlement.colonyId or "")
    local output = {}
    local seen = {}

    local function tryAdd(entry, fallbackId)
        if type(entry) ~= "table" then return end
        local id = tostring(entry.id or fallbackId or "")
        if id == "" or seen[id] or entry.alive == false then return end
        seen[id] = true
        output[#output + 1] = {
            id = id,
            name = tostring(entry.name or entry.displayName or entry.fullName or id),
        }
    end

    for _, p in ipairs(mgmt and (mgmt.people or mgmt.colonists) or {}) do
        tryAdd(p)
    end
    if type(state and state.snapshots) == "table" then
        for id, snap in pairs(state.snapshots) do
            if type(snap) == "table" and snap.alive ~= false then
                local aff = type(snap.affiliation) == "table" and snap.affiliation or {}
                local sCol = tostring(aff.communityID or snap.colonyId or "")
                local sFac = tostring(aff.factionID or snap.factionId or snap.factionID or "")
                local isComp = snap.recruited == true or snap.colonyOwned == true
                    or (colonyId ~= "" and sCol == colonyId)
                    or (factionId ~= "" and sFac == factionId)
                if isComp then tryAdd(snap, id) end
            end
        end
    end
    PC_Util.sort(output, _compareSort1)
    return output
end

local function formatActiveUsers(users)
    if type(users) ~= "table" or #users == 0 then
        return tr("UI_PNC_BedAssign_Vacant", "Vacant")
    end
    local names = {}
    for i = 1, #users do
        local u = users[i]
        names[#names + 1] = type(u) == "table" and tostring(u.name or u.id or "?") or tostring(u)
    end
    return tr("UI_PNC_BedAssign_InUseBy", "In use by: ") .. table.concat(names, ", ")
end

local function drawColonistRow(listSelf, y, item, alt)
    local h = listSelf.itemheight or 28
    local w = listSelf:getWidth()
    local locked = listSelf.hospitalLocked == true
    local selected = (not locked) and (listSelf.selected == item.index)
    local hovered = (not locked) and (listSelf.mouseoverselected == item.index)
    local data = type(item.item) == "table" and item.item or {}

    local bg = Theme.colors.surface or { r = 0.06, g = 0.08, b = 0.10, a = 0.92 }
    local raised = Theme.colors.surfaceRaised or { r = 0.10, g = 0.13, b = 0.16, a = 0.95 }
    local accent = Theme.colors.accent or { r = 0.24, g = 0.72, b = 0.95, a = 1.0 }
    local border = Theme.colors.border or { r = 0.25, g = 0.30, b = 0.35, a = 0.7 }
    local textCol = Theme.colors.text or { r = 0.95, g = 0.97, b = 1.0, a = 1.0 }
    local mutedCol = Theme.colors.muted or { r = 0.65, g = 0.72, b = 0.78, a = 1.0 }

    if selected then
        listSelf:drawRect(0, y, w, h, 0.28, accent.r, accent.g, accent.b)
        listSelf:drawRect(0, y, 3, h, 0.95, accent.r, accent.g, accent.b)
    elseif hovered then
        listSelf:drawRect(0, y, w, h, 0.45, raised.r, raised.g, raised.b)
    elseif alt then
        listSelf:drawRect(0, y, w, h, 0.35, raised.r, raised.g, raised.b)
    else
        listSelf:drawRect(0, y, w, h, 0.20, bg.r, bg.g, bg.b)
    end
    listSelf:drawRect(0, y + h - 1, w, 1, 0.35, border.r, border.g, border.b)

    local font = listSelf.font or UIFont.Small
    local textY = y + math.floor((h - 14) / 2)
    local alpha = locked and 0.42 or 1.0
    local primaryText = tostring(data.displayLabel or item.text or "")
    local col = (data.isCommunal and not locked) and accent or textCol
    listSelf:drawText(primaryText, 12, textY, col.r, col.g, col.b, alpha, font)

    local badge = data.badge
    if badge and badge ~= "" then
        local scrollW = (listSelf.vscroll and listSelf.vscroll:getIsVisible()) and 18 or 8
        local tm = getTextManager and getTextManager() or nil
        local bw = tm and tm.MeasureStringX and tm:MeasureStringX(font, badge) or (#badge * 7)
        local bx = math.max(140, w - bw - scrollW - 10)
        local badgeCol = data.isCurrentOwner and accent or mutedCol
        listSelf:drawText(badge, bx, textY, badgeCol.r, badgeCol.g, badgeCol.b, alpha, font)
    end

    return y + h
end

ISPNCBedAssignmentWindow = PsychopatzWindow:derive("ISPNCBedAssignmentWindow")

function ISPNCBedAssignmentWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCBedAssignmentWindow:getLiveBedInfo()
    local settlement = currentSettlement() or self.bedContext.settlement
    local key = tostring(self.bedContext.resourceKey or "")
    local desigs = settlement and settlement.objectDesignations or {}
    local desig = desigs[key]
    local usable
    for _, u in ipairs(settlement and settlement.usableObjects or {}) do
        if tostring(u.resourceKey or "") == key then
            usable = u
            break
        end
    end
    local role = (desig and desig.role) or (usable and usable.role) or "bedroom"
    local ownerNpcId = (desig and desig.ownerNpcId) or (usable and usable.ownerNpcId) or nil
    local ownerName = (desig and desig.ownerName) or (usable and usable.ownerName) or nil
    local activeUsers = (desig and desig.activeUsers) or (usable and usable.activeUsers) or {}
    local bedType = self.bedContext.bedType or (usable and usable.bedType) or "averageBed"
    return settlement, role, ownerNpcId, ownerName, activeUsers, bedType
end

function ISPNCBedAssignmentWindow:populateColonists()
    if not self.colonistList then return end
    local settlement, role, ownerNpcId = self:getLiveBedInfo()
    local isHospital = tostring(role or "") == "hospital"
    self.colonistList.hospitalLocked = isHospital

    local desigs = settlement and settlement.objectDesignations or {}
    local ownedOtherByNpc = {}
    for k, entry in pairs(desigs) do
        if k ~= tostring(self.bedContext.resourceKey or "")
            and type(entry) == "table" and entry.ownerNpcId
        then
            ownedOtherByNpc[tostring(entry.ownerNpcId)] = true
        end
    end

    local prevSelected = self.selectedOwnerId
    local prevScrollY = self.colonistList.getYScroll and self.colonistList:getYScroll() or 0
    self.colonistList:clear()

    self.colonistList:addItem(
        tr("UI_PNC_BedAssign_CommunalRow", "Communal (Any Colonist)"),
        {
            id = nil,
            name = tr("UI_PNC_BedAssign_Communal", "Communal"),
            displayLabel = tr("UI_PNC_BedAssign_CommunalRow", "Communal (Any Colonist)"),
            isCommunal = true,
            badge = (not isHospital and not ownerNpcId)
                and tr("UI_PNC_BedAssign_BadgeActive", "Active") or nil,
            isCurrentOwner = (not isHospital and not ownerNpcId),
        }
    )

    local selectedIndex = 1
    local colonists = collectOwnedColonists(settlement)
    for i = 1, #colonists do
        local col = colonists[i]
        local isCurrent = (not isHospital) and tostring(ownerNpcId or "") == col.id
        local badge = nil
        if isCurrent then
            badge = tr("UI_PNC_BedAssign_BadgeOwner", "Current Owner")
        elseif ownedOtherByNpc[col.id] then
            badge = tr("UI_PNC_BedAssign_BadgeOtherBed", "Owns Other Bed")
        end
        self.colonistList:addItem(col.name, {
            id = col.id,
            name = col.name,
            displayLabel = col.name,
            badge = badge,
            isCurrentOwner = isCurrent,
        })
        local rowIdx = #self.colonistList.items
        if not isHospital then
            if prevSelected ~= nil and tostring(prevSelected) == col.id then
                selectedIndex = rowIdx
            elseif prevSelected == nil and isCurrent then
                selectedIndex = rowIdx
            end
        end
    end

    if isHospital then
        self.colonistList.selected = 0
        self.selectedOwnerId = nil
        self.selectedOwnerName = tr("UI_PNC_BedAssign_Communal", "Communal")
    else
        self.colonistList.selected = selectedIndex
        local item = self.colonistList.items[selectedIndex]
        self.selectedOwnerId = item and item.item and item.item.id or nil
        self.selectedOwnerName = item and item.item and item.item.name
            or tr("UI_PNC_BedAssign_Communal", "Communal")
    end

    if self.colonistList.setScrollHeight then
        self.colonistList:setScrollHeight(#self.colonistList.items * (self.colonistList.itemheight or 28))
    end
    if self.colonistList.setYScroll then
        self.colonistList:setYScroll(prevScrollY)
    end
    self:syncButtonLabels(isHospital)
end

function ISPNCBedAssignmentWindow:syncButtonLabels(isHospital)
    if isHospital == nil then
        local _, role = self:getLiveBedInfo()
        isHospital = tostring(role or "") == "hospital"
    end
    if isHospital then
        setButtonTitle(self.setOwnerButton,
            tr("UI_PNC_BedAssign_SwitchToBedroom", "Switch to Bedroom (Communal)"))
        setButtonEnabled(self.setOwnerButton, true)
        setButtonTitle(self.setHospitalButton,
            tr("UI_PNC_BedAssign_HospitalActive", "Hospital Bed (Active)"))
        setButtonEnabled(self.setHospitalButton, false)
    else
        if self.selectedOwnerId then
            setButtonTitle(self.setOwnerButton,
                tr("UI_PNC_BedAssign_SetOwnerPrefix", "Set Bed Owner: ")
                    .. tostring(self.selectedOwnerName or self.selectedOwnerId))
        else
            setButtonTitle(self.setOwnerButton,
                tr("UI_PNC_BedAssign_SetOwnerCommunal", "Set Bed Owner (Communal)"))
        end
        setButtonEnabled(self.setOwnerButton, true)
        setButtonTitle(self.setHospitalButton,
            tr("UI_PNC_BedAssign_SetHospital", "Set as Hospital Bed"))
        setButtonEnabled(self.setHospitalButton, true)
    end
end

function ISPNCBedAssignmentWindow:createChildren()
    PsychopatzWindow.createChildren(self)

    self.setOwnerButton = UI.CreateButton(self, {
        id = "set-bed-owner",
        title = tr("UI_PNC_BedAssign_SetOwnerCommunal", "Set Bed Owner (Communal)"),
        target = self,
        onclick = ISPNCBedAssignmentWindow.onSetOwner,
        variant = "primary",
    })
    self.setHospitalButton = UI.CreateButton(self, {
        id = "set-hospital-bed",
        title = tr("UI_PNC_BedAssign_SetHospital", "Set as Hospital Bed"),
        target = self,
        onclick = ISPNCBedAssignmentWindow.onSetHospital,
        variant = "warning",
    })

    self.colonistList = UI.CreateList(self, {
        itemHeight = Layout.Pixels(28, self.uiScale),
        doDrawItem = drawColonistRow,
        drawBorder = true,
    })
    self.colonistList.font = UIFont.Small
    if self.colonistList.addScrollBars then
        self.colonistList:addScrollBars()
    end
    if self.colonistList.setScrollChildren then
        self.colonistList:setScrollChildren(true)
    end
    local modal = self
    local baseMouseDown = self.colonistList.onMouseDown
    self.colonistList.onMouseDown = function(listSelf, x, y)
        if listSelf.hospitalLocked == true then
            return false
        end
        if type(baseMouseDown) == "function" then
            baseMouseDown(listSelf, x, y)
        elseif ISScrollingListBox and ISScrollingListBox.onMouseDown then
            ISScrollingListBox.onMouseDown(listSelf, x, y)
        end
        local row = listSelf.items and listSelf.items[listSelf.selected] or nil
        modal.selectedOwnerId = row and row.item and row.item.id or nil
        modal.selectedOwnerName = row and row.item and row.item.name
            or tr("UI_PNC_BedAssign_Communal", "Communal")
        modal:syncButtonLabels(false)
    end

    self.closeButton = UI.CreateButton(self, {
        id = "close-bed-modal",
        title = tr("UI_Close", "CLOSE"),
        target = self,
        onclick = ISPNCBedAssignmentWindow.onClose,
        variant = "quiet",
    })

    self.lastMgmtRev = -1
    self.lastBaseRev = -1
    self:populateColonists()
    self:requestResponsiveLayout(true)

    if PNC.Client and PNC.Client.RequestColonyManagement then
        PNC.Client.RequestColonyManagement()
    end
end

function ISPNCBedAssignmentWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 30, bottom = 12 })
    local headerH = Layout.Pixels(60, self.uiScale)
    local btnY = rect.y + headerH
    local btnH = Layout.Pixels(28, self.uiScale)
    local gap = Layout.Pixels(8, self.uiScale)
    local halfW = math.floor((rect.width - gap) / 2)

    Layout.SetBounds(self.setOwnerButton, rect.x, btnY, halfW, btnH)
    Layout.SetBounds(self.setHospitalButton, rect.x + halfW + gap, btnY,
        rect.width - halfW - gap, btnH)

    local listY = btnY + btnH + Layout.Pixels(26, self.uiScale)
    local closeH = Layout.Pixels(26, self.uiScale)
    local rectBottom = tonumber(rect.bottom) or ((tonumber(rect.y) or 0) + (tonumber(rect.height) or 280))
    local listH = math.max(104, rectBottom - listY - closeH - gap)
    Layout.SetBounds(self.colonistList, rect.x, listY, rect.width, listH)
    if self.colonistList and self.colonistList.vscroll then
        local sb = self.colonistList.vscroll
        if sb.setX then sb:setX(rect.width - sb:getWidth()) end
        if sb.setHeight then sb:setHeight(listH) end
    end
    Layout.SetBounds(self.closeButton, rect.x + rect.width - Layout.Pixels(90, self.uiScale),
        listY + listH + gap, Layout.Pixels(90, self.uiScale), closeH)
    self.listHeaderY = btnY + btnH + Layout.Pixels(8, self.uiScale)
end

function ISPNCBedAssignmentWindow:submitDesignation(role, ownerNpcId)
    local settlement = currentSettlement() or self.bedContext.settlement
    if not settlement or not PNC.Client or not PNC.Client.RequestColonyAction then
        return false
    end
    PNC.Client.RequestColonyAction("object_designation_set", {
        baseId = settlement.id,
        resourceKey = self.bedContext.resourceKey,
        role = role,
        ownerNpcId = ownerNpcId,
        x = self.bedContext.x,
        y = self.bedContext.y,
        z = self.bedContext.z,
        footprintTiles = self.bedContext.footprintTiles,
    })
    return true
end

function ISPNCBedAssignmentWindow:onSetOwner()
    local _, role = self:getLiveBedInfo()
    if tostring(role or "") == "hospital" then
        self.selectedOwnerId = nil
        self:submitDesignation("bedroom", nil)
        return
    end
    self:submitDesignation("bedroom", self.selectedOwnerId)
end

function ISPNCBedAssignmentWindow:onSetHospital()
    self.selectedOwnerId = nil
    self:submitDesignation("hospital", nil)
end

function ISPNCBedAssignmentWindow:onClose()
    self:close()
end

function ISPNCBedAssignmentWindow:prerender()
    PsychopatzWindow.prerender(self)
    local state = PNC.Network and PNC.Network.ClientState or nil
    local mRev = tonumber(state and state.colonyManagementRevision) or 0
    local bRev = tonumber(state and state.colonyBaseRevision) or 0
    if mRev ~= self.lastMgmtRev or bRev ~= self.lastBaseRev then
        self.lastMgmtRev = mRev
        self.lastBaseRev = bRev
        self:populateColonists()
    end
end

function ISPNCBedAssignmentWindow:render()
    PsychopatzWindow.render(self)
    local rect = self:getContentRect({ top = 30, bottom = 12 })
    local _, role, ownerNpcId, ownerName, activeUsers, bedType = self:getLiveBedInfo()
    local isHospital = tostring(role or "") == "hospital"

    local tierText = tr("UI_PNC_BedAssign_TierLabel", "Bed Tier: ")
        .. Modal.FormatBedTier(bedType)
    local assignText
    if isHospital then
        assignText = tr("UI_PNC_BedAssign_CurrentHospital", "Assignment: Hospital Bed (Communal)")
    elseif ownerNpcId then
        assignText = tr("UI_PNC_BedAssign_CurrentOwner", "Assignment: Bedroom - ")
            .. tostring(ownerName or ownerNpcId)
    else
        assignText = tr("UI_PNC_BedAssign_CurrentCommunal", "Assignment: Bedroom (Communal)")
    end
    local occText = formatActiveUsers(activeUsers)

    local c = Theme.colors.text
    local muted = Theme.colors.muted or c
    self:drawText(tierText, rect.x, rect.y + 4, c.r, c.g, c.b, c.a, UIFont.Small)
    self:drawText(assignText, rect.x, rect.y + 22, c.r, c.g, c.b, c.a, UIFont.Small)
    self:drawText(occText, rect.x, rect.y + 40, muted.r, muted.g, muted.b, muted.a, UIFont.Small)

    if self.listHeaderY then
        local listHeader = isHospital
            and tr("UI_PNC_BedAssign_HospitalLocked",
                "Hospital beds are communal - switch back to Bedroom to assign an owner.")
            or tr("UI_PNC_BedAssign_ColonistList",
                "Owned Colonists (select owner, then click Set Bed Owner):")
        self:drawText(listHeader, rect.x, self.listHeaderY,
            muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    end
end

function ISPNCBedAssignmentWindow:close()
    PsychopatzWindow.close(self)
    if Modal.instance == self then Modal.instance = nil end
end

function ISPNCBedAssignmentWindow:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    object.collapsible = false
    object.pin = true
    object.bedContext = (type(options) == "table" and options.bedContext) or {}
    return object
end

function Modal.Open(bedContext)
    if Modal.instance and Modal.instance.close then
        Modal.instance:close()
    end
    local win = UI.NewWindow(ISPNCBedAssignmentWindow, {
        title = tr("UI_PNC_BedAssign_ModalTitle", "Bed Assignment"),
        bedContext = bedContext or {},
        collapsible = false,
        resizable = false,
        persistGeometry = false,
        responsiveSpec = {
            width = 450,
            height = 370,
            minWidth = 430,
            minHeight = 330,
            maxWidth = 520,
            maxHeight = 460,
            anchor = "center",
        },
    })
    win:initialise()
    win:instantiate()
    win:addToUIManager()
    if win.setVisible then win:setVisible(true) end
    if win.bringToTop then win:bringToTop() end
    Modal.instance = win
    return win
end

return Modal
