require "ISUI/ISButton"
require "PsychopatzCore/UI/PsychopatzUI"
require "PNC/UI/Inventory/PNC_InventoryUI_Model"
require "PsychopatzCore/UI/Inventory/PsychopatzInventoryList"
require "PNC/UI/Inventory/PNC_InventoryUI_ContainerList"
require "PNC/UI/Inventory/PNC_InventoryQuantityModal"
require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint"

PNC = PNC or {}

require "PNC/Knowledge/PNC_NPCIdentityPresentation"
PNC.InventoryWindow = PNC.InventoryWindow or {}

local UI = PsychopatzCore.UI
ISPNCInventoryWindow = UI.Window:derive("ISPNCInventoryWindow")

require "PNC/UI/Inventory/InventoryWindow/_Helpers"
require "PNC/UI/Inventory/InventoryWindow/_Layout"
require "PNC/UI/Inventory/InventoryWindow/_CatalogHeaders"
require "PNC/UI/Inventory/InventoryWindow/_Endpoint"
do -- [folded from _RefreshControls]
local InventoryWindow = PNC.InventoryWindow
local Helpers = require "PNC/UI/Inventory/InventoryWindow/_Helpers"
local INVENTORY_REFRESH_TIMEOUT_MS = Helpers.INVENTORY_REFRESH_TIMEOUT_MS
local inventoryNow = Helpers.inventoryNow
local tr = Helpers.tr
local INVENTORY_REFRESH_COOLDOWN_MS = Helpers.INVENTORY_REFRESH_COOLDOWN_MS

function ISPNCInventoryWindow:onRefreshNPCInventory()
    if self.tradeMode then return false end
    local endpoint = self.transferEndpoint
    local now = inventoryNow()
    local last = tonumber(self.lastInventoryRefreshAt)
    if not endpoint or endpoint.kind ~= "npc" or not self.npcId then
        return false
    end
    if self.inventoryRefreshPending == true
        or (last ~= nil and now - last < INVENTORY_REFRESH_COOLDOWN_MS)
    then
        return false
    end
    self.lastInventoryRefreshAt = now
    self.inventoryRefreshPending = true
    self.inventoryRefreshStartedAt = now
    self.inventoryRefreshFeedback = nil
    self.inventoryRefreshFeedbackUntil = nil
    self.contextSignature = nil
    self:updateInventoryRefreshButton(now)
    self:refreshInventory(true)
    local requested = endpoint.requestSnapshot
        and endpoint:requestSnapshot(true) or false
    if requested ~= true then
        self:finishInventoryRefresh(false, inventoryNow())
        return false
    end
    return true
end

function InventoryWindow.OnInventoryPayloadApplied(npcID, revision, source)
    local window = InventoryWindow.instance
    if not window or not window.transferEndpoint
        or window.transferEndpoint.kind ~= "npc"
        or tostring(window.transferEndpoint.id or "") ~= tostring(npcID or "")
    then
        return false
    end
    window.inventoryPayloadApplyGeneration =
        (tonumber(window.inventoryPayloadApplyGeneration) or 0) + 1
    window.contextSignature = nil
    window.inventoryPayloadSource = source
    window.inventoryPayloadRevision = tonumber(revision)
    if window.inventoryRefreshPending == true
        and (source == "character_payload" or source == "local_api"
            or source == "inventory_payload")
    then
        window:finishInventoryRefresh(true, inventoryNow())
    end
    window:refreshInventory(true)
    window:updateInventoryTooltip()
    return true
end
end
require "PNC/UI/Inventory/InventoryWindow/_Refresh"
require "PNC/UI/Inventory/InventoryWindow/_BulkTransfers"
require "PNC/UI/Inventory/InventoryWindow/_DragDrop"
require "PNC/UI/Inventory/InventoryWindow/_ItemActions"
do -- [folded from _ContainerNavigation]
local Helpers = require "PNC/UI/Inventory/InventoryWindow/_Helpers"
local tr = Helpers.tr
local getTooltipHost = Helpers.getTooltipHost

function ISPNCInventoryWindow:toggleInventoryGroup(role, groupKey)
    if not groupKey then return false end
    local groups = role == "player"
        and self.expandedPlayerGroups or self.expandedNPCGroups
    groups[groupKey] = groups[groupKey] ~= true
    self.contextSignature = nil
    self:refreshInventory(true)
    return true
end

function ISPNCInventoryWindow:onInventoryHover(list)
    getTooltipHost().OnHover(self, list)
end

function ISPNCInventoryWindow:onInventoryHoverOutside(list)
    if self.psychopatzInventoryTooltipList == list then
        self.psychopatzInventoryTooltipList = nil
    end
    getTooltipHost().Update(self)
end

function ISPNCInventoryWindow:updateInventoryTooltip()
    getTooltipHost().Update(self)
end

function ISPNCInventoryWindow:getSelectedContainer(role)
    if role == "player" then return self.selectedPlayerContainer end
    return self.selectedNPCContainer
end

function ISPNCInventoryWindow:selectContainer(role, containerID)
    if not containerID then return false end
    if role == "player" then
        self.selectedPlayerContainer = containerID
    else
        self.selectedNPCContainer = containerID
    end
    self:refreshInventory(true)
    return true
end

function ISPNCInventoryWindow:cycleContainer(role, delta)
    local containers = role == "player" and self.playerContainers or self.npcContainers
    local current = role == "player" and self.selectedPlayerContainer or self.selectedNPCContainer
    if not containers or #containers < 2 then return end
    local nextID = delta and delta < 0
        and containers[#containers].id
        or containers[1].id
    for index = 1, #containers do
        if tostring(containers[index].id) == tostring(current) then
            if delta and delta < 0 then
                nextID = containers[((index - 2) % #containers) + 1].id
            else
                nextID = containers[(index % #containers) + 1].id
            end
            break
        end
    end
    self:selectContainer(role, nextID)
end
end
require "PNC/UI/Inventory/InventoryWindow/_Trade"
require "PNC/UI/Inventory/InventoryWindow/_TradePresentation"
do -- [folded from _Presentation]
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Model = PNC.InventoryUIModel
local Helpers = require "PNC/UI/Inventory/InventoryWindow/_Helpers"
local INVENTORY_REFRESH_TIMEOUT_MS = Helpers.INVENTORY_REFRESH_TIMEOUT_MS
local inventoryNow = Helpers.inventoryNow
local tr = Helpers.tr
local getTooltipHost = Helpers.getTooltipHost

local function selectedContainerLabel(containers, selected)
    local entry = Model.FindContainer(containers, selected)
    return entry and entry.label or "Inventory"
end

local function drawInventoryPanes(self)
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer and getPlayer() or nil
    local headingY = self.headingY or self:titleBarHeight() + 8
    local containerY = self.containerLabelY or headingY + 21
    local playerX = self.playerPaneX or 8
    local npcX = self.npcPaneX or math.floor(self.width / 2)
    local paneWidth = self.paneWidth or math.floor((self.width - 24) / 2)
    local surfaceOpacity = self.contentSurfaceOpacity or 1
    self:drawRect(playerX, headingY - 3, paneWidth, 19,
        0.50 * surfaceOpacity, 0.10, 0.12, 0.14)
    self:drawRect(npcX, headingY - 3, paneWidth, 19,
        0.50 * surfaceOpacity, 0.14, 0.11, 0.08)
    self:drawText(
        tr("UI_PNC_Inventory_PlayerHeading", "YOUR INVENTORY"),
        playerX + 4, headingY, 0.72, 0.86, 1.00, 1, UIFont.Small
    )
    self:drawText(
        Layout.Ellipsize(
            self.transferEndpoint and self.transferEndpoint.kind == "storage"
                and string.upper(tostring(self.npcDisplayName or "Storage"))
                or string.upper(tostring(self.npcDisplayName or "Companion"))
                    .. "'S INVENTORY",
            UIFont.Small,
            paneWidth - 8
        ),
        npcX + 4, headingY, 1.00, 0.82, 0.62, 1, UIFont.Small
    )
    local playerUsed, playerMax = Model.GetPlayerContainerWeight(
        Model.FindContainer(self.playerContainers, self.selectedPlayerContainer),
        player
    )
    local npcUsed, npcMax = 0, 0
    if self.transferEndpoint then
        npcUsed, npcMax = self.transferEndpoint:weight()
    end
    local playerContainerText = tr("UI_PNC_Inventory_Container", "Container") .. ": "
        .. selectedContainerLabel(self.playerContainers, self.selectedPlayerContainer)
    local npcContainerText = tr("UI_PNC_Inventory_Container", "Container") .. ": "
        .. selectedContainerLabel(self.npcContainers, self.selectedNPCContainer)
    self:drawText(
        Layout.Ellipsize(playerContainerText, UIFont.Small, paneWidth - 100),
        playerX + 4, containerY, 0.90, 0.90, 0.90, 1, UIFont.Small
    )
    self:drawTextRight(
        string.format("%.1f / %.1f", playerUsed, playerMax),
        playerX + paneWidth - 4, containerY,
        0.90, 0.90, 0.90, 1, UIFont.Small
    )
    self:drawText(
        Layout.Ellipsize(npcContainerText, UIFont.Small, paneWidth - 100),
        npcX + 4, containerY, 0.90, 0.90, 0.90, 1, UIFont.Small
    )
    self:drawTextRight(
        string.format("%.1f / %.1f", npcUsed, npcMax),
        npcX + paneWidth - 4, containerY,
        0.90, 0.90, 0.90, 1, UIFont.Small
    )
    return containerY, playerX, npcX, paneWidth
end

local function drawInventoryStatus(self, now)
    local refreshFeedback = self.inventoryRefreshFeedback
        and self.inventoryRefreshFeedbackUntil
        and now < self.inventoryRefreshFeedbackUntil
        and self.inventoryRefreshFeedback or nil
    if refreshFeedback then
        self:drawTextCentre(refreshFeedback, self.width / 2,
            self.statusY or self.height - 42,
            0.75, 0.82, 0.90, 1, UIFont.Small)
    elseif self.statusText then
        self:drawTextCentre(self.statusText, self.width / 2, self.statusY or self.height - 42,
            0.75, 0.82, 0.90, 1, UIFont.Small)
    else
        self:drawTextCentre(
            tr("UI_PNC_Inventory_DragHint",
                "Bag icons select containers. Drag between sides; right-click NPC items."),
            self.width / 2, self.statusY or self.height - 42,
            0.64, 0.64, 0.64, 1, UIFont.Small
        )
    end
end

local function drawInventoryContainerHeaders(self)
    if self.tradeMode then return end
    local listY = self.playerList and self.playerList:getY() or 0
    local label = tr("UI_PNC_Inventory_Bags", "Bags")
    for _, list in ipairs({
        self.playerContainerList, self.npcContainerList,
    }) do
        if list then
            self:drawTextCentre(label,
                list:getX() + math.floor(list.width / 2), listY - 19,
                0.85, 0.85, 0.85, 1, UIFont.Small)
        end
    end
end

local function drawInventoryDragFeedback(self)
    if self.dragState and self.dragState.row then
        self:drawText(
            tostring(self.dragState.row.name),
            (getMouseX() or 0) - self:getAbsoluteX() + 12,
            (getMouseY() or 0) - self:getAbsoluteY() + 12,
            1, 1, 1, 0.85, UIFont.Small
        )
    end
end

function ISPNCInventoryWindow:prerender()
    if self.tradeMode and self.prerenderTrade then
        return self:prerenderTrade()
    end
    local now = inventoryNow()
    if self.inventoryRefreshPending == true
        and now - (tonumber(self.inventoryRefreshStartedAt) or now)
            >= INVENTORY_REFRESH_TIMEOUT_MS
    then
        self:finishInventoryRefresh(false, now)
    end
    self:applyOpacityStyle()
    self:refreshInventory(false)
    self:updateInventoryTooltip()
    UI.Window.prerender(self)
    local containerY, playerX, npcX, paneWidth = drawInventoryPanes(self)
    drawInventoryContainerHeaders(self)
    drawInventoryStatus(self, now)
    drawInventoryDragFeedback(self)
end


function ISPNCInventoryWindow:onMouseDown(x, y)
    if UI.Window.onMouseDown then
        return UI.Window.onMouseDown(self, x, y)
    end
    return false
end
end
require "PNC/UI/Inventory/InventoryWindow/_Lifecycle"

return PNC.InventoryWindow
