local Model = PNC.InventoryUIModel
local TransferEndpoint = PNC.InventoryTransferEndpoint
local Helpers = require "PNC/UI/Inventory/InventoryWindow/_Helpers"
local tr = Helpers.tr
local Layout = PsychopatzCore.UI.Layout

local TRADE_COLUMNS = {
    { key = "category", x = 0.44 },
    { key = "availability", x = 0.61 },
    { key = "unitPrice", x = 0.72 },
    { key = "action", x = 0.84 },
}

-- Reserve a complete footer row for the two-line totals plus the asynchronous
-- server result. The old 56px reservation left the result text on the resize
-- edge, so a rejected trade looked like a no-op even when the server replied.
local TRADE_FOOTER_HEIGHT = 78
local TRADE_STATUS_OFFSET = 38
local TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS = 100
local TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS = 750
local TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS = 4000

local function number(value, fallback)
    value = tonumber(value)
    return value or fallback or 0
end

local function rowQuantity(row)
    return math.max(0, math.floor(number(row and row.availableQuantity, 0)))
end

local function setListMode(list, window)
    if not list then return end
    list.selectOnly = true
    list.catalogColumns = window.tradeColumnState
        and window.tradeColumnState.columns or TRADE_COLUMNS
    -- The reusable list normally passes ownerWindow as the first callback
    -- argument. Keep the feature window in the closure as well: a native
    -- button can outlive a list rebuild and must never turn a visible trade
    -- control into a silent no-op because that transient target is stale.
    list.onCatalogControl = function(_, row, key, control, button)
        if window and window.onTradeCatalogControl then
            return window:onTradeCatalogControl(row, key, control, button)
        end
        return false
    end
    list.ownerWindow = window
end

local function configureButton(button, visible, enabled)
    if not button then return end
    button:setVisible(visible == true)
    button:setEnable(enabled ~= false)
end

function ISPNCInventoryWindow:onTradeResponsiveLayout()
    if not self.playerList or not self.npcList then return end
    local titleHeight = self:titleBarHeight()
    local top = titleHeight + 74
    local bottom = TRADE_FOOTER_HEIGHT + self:resizeWidgetHeight()
    local gap = 8
    local paneWidth = math.max(180, math.floor((self.width - gap * 3) / 2))
    local listHeight = math.max(120, self.height - top - bottom)
    local buttonY = top + listHeight + 4
    local traderX = gap * 2 + paneWidth
    Layout.SetBounds(self.playerList, gap, top, paneWidth, listHeight)
    Layout.SetBounds(self.npcList, traderX, top, paneWidth, listHeight)
    self:layoutCatalogHeaders(top, paneWidth, listHeight, paneWidth, traderX)
    Layout.SetBounds(self.tradeResetButton, gap, buttonY, 92, 22)
    Layout.SetBounds(self.tradeAcceptButton, gap + 100, buttonY,
        math.max(80, paneWidth - 100), 22)
    Layout.SetBounds(self.tradeCancelButton, traderX, buttonY,
        paneWidth, 22)
    self.playerPaneX = gap
    self.npcPaneX = traderX
    self.paneWidth = paneWidth
    self.headingY = titleHeight + 8
    self.containerLabelY = titleHeight + 31
    self.footerY = buttonY + 27
    self.statusY = self.footerY + TRADE_STATUS_OFFSET
end

function ISPNCInventoryWindow:onTradeModeChanged(active)
    self.tradeMode = active == true
    if not self.tradeMode then
        self.tradeDraft = nil
        self.tradePending = false
        self.tradeInventoryDirty = false
        self.tradeSnapshotRevision = nil
        self.tradeSnapshotGeneration = nil
        self.tradeStateSignatureCache = nil
        self.tradeQuotesStale = false
        self.tradeQuoteRefreshActive = false
        self.tradeSnapshotRequestAt = nil
        self.tradeSnapshotRequestDeadlineAt = nil
        self.tradeSnapshotRequestNextAt = nil
        self.tradePlayerContainerID = nil
        self.tradePlayerRowsReconcileRetries = 0
        self.tradePlayerRowsReconcileNextAt = nil
        for _, list in ipairs({ self.playerList, self.npcList }) do
            if list then
                list.selectOnly = false
                list.catalogColumns = self.inventoryColumnState
                    and self.inventoryColumnState.columns or nil
                list.onCatalogCell = nil
                list.onCatalogControl = nil
            end
        end
        if self.playerContainerList then self.playerContainerList:setVisible(true) end
        if self.npcContainerList then self.npcContainerList:setVisible(true) end
        if self.giveAllButton then self.giveAllButton:setVisible(true) end
        if self.takeAllButton then self.takeAllButton:setVisible(true) end
        if self.depositStorageButton then
            self.depositStorageButton:setVisible(
                self.transferEndpoint and self.transferEndpoint.kind == "npc"
            )
        end
        configureButton(self.tradeResetButton, false, false)
        configureButton(self.tradeAcceptButton, false, false)
        configureButton(self.tradeCancelButton, false, false)
        self:refreshCatalogHeaders()
        self:setCatalogHeaderVisibility()
        return
    end
    self:refreshCatalogHeaders()
    self:setCatalogHeaderVisibility()
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    self.tradeStateSignatureCache = {}
    self.tradeQuotesStale = false
    self.tradeQuoteRefreshActive = false
    self.tradeSnapshotRequestAt = nil
    self.tradeSnapshotRequestDeadlineAt = nil
    self.tradeSnapshotRequestNextAt = nil
    local endpoint = self.transferEndpoint
    self.tradeSnapshotGeneration = endpoint
        and endpoint.snapshotGeneration
        and endpoint:snapshotGeneration() or nil
    self.tradeInventoryDirty = true
    setListMode(self.playerList, self)
    setListMode(self.npcList, self)
    if self.playerContainerList then self.playerContainerList:setVisible(false) end
    if self.npcContainerList then self.npcContainerList:setVisible(false) end
    if self.giveAllButton then self.giveAllButton:setVisible(false) end
    if self.refreshNPCButton then self.refreshNPCButton:setVisible(false) end
    if self.takeAllButton then self.takeAllButton:setVisible(false) end
    if self.depositStorageButton then self.depositStorageButton:setVisible(false) end
    configureButton(self.tradeResetButton, true, true)
    configureButton(self.tradeAcceptButton, true, false)
    configureButton(self.tradeCancelButton, true, true)
    if self.onResponsiveLayout then self:onResponsiveLayout() end
end

local function applyDraft(row, draft)
    local key = tostring(row and row.tradeKey or "")
    local quantity = math.max(0, math.floor(number(draft and draft[key], 0)))
    local maximum = rowQuantity(row)
    row.selectedQuantity = math.min(maximum, quantity)
    row.catalogCells = row.catalogCells or {}
    row.catalogCells.action = tostring(row.selectedQuantity)
    row.catalogControls = {
        action = {
            { id = "trade_minus", title = "-", command = "decrement",
                enabled = row.selectedQuantity > 0, variant = "quiet" },
            { id = "trade_value", title = tostring(row.selectedQuantity),
                enabled = false, variant = "quiet" },
            { id = "trade_plus", title = "+", command = "increment",
                enabled = row.selectedQuantity < maximum, variant = "primary" },
        },
    }
end

local function quoteKey(fullType, itemID)
    return tostring(fullType or "") .. "\031" .. tostring(itemID or "")
end

local function buildSellQuoteIndex(endpoint)
    local index = {}
    local snapshot = endpoint and endpoint.snapshot or {}
    for _, sellRow in ipairs(snapshot.sellRows or {}) do
        local fullType = tostring(sellRow.fullType or "")
        local unitPrice = math.max(0, math.floor(number(
            sellRow.unitPrice, 0)))
        if fullType ~= "" and type(sellRow.itemIDs) == "table" then
            for _, itemID in ipairs(sellRow.itemIDs) do
                local key = quoteKey(fullType, itemID)
                if tostring(itemID or "") ~= "" then
                    index[key] = unitPrice
                end
            end
        end
    end
    return index
end

local function playerSellPrice(endpoint, row)
    if row and row.tradeQuote ~= nil then
        return math.max(0, math.floor(number(row.tradeQuote, 0)))
    end
    if endpoint and endpoint.priceFor then
        return endpoint:priceFor(row.fullType, "SELL", row.itemIDs or { row.id })
    end
    return number(row.unitPrice, 0)
end

local function buildPlayerRows(window, player, container)
    local endpoint = window.transferEndpoint
    local quoteIndex = buildSellQuoteIndex(endpoint)
    local rows = Model.BuildTradePlayerRows(
        container,
        player,
        nil,
        nil,
        {
            stateSignatureCache = window.tradeStateSignatureCache,
            quoteForItem = function(item)
                return quoteIndex[quoteKey(
                    item and item.fullType,
                    item and item.id
                )] or 0
            end,
        }
    )
    for index = 1, #rows do
        local row = rows[index]
        row.unitPrice = math.max(0, math.floor(number(
            playerSellPrice(endpoint, row), 0
        )))
        row.catalogCells = row.catalogCells or {}
        row.catalogCells.unitPrice = "$" .. tostring(row.unitPrice)
        row.catalogColors = row.catalogColors or {}
        row.catalogColors.unitPrice = "success"
        applyDraft(row, window.tradeDraft and window.tradeDraft.sell)
    end
    local pricedRows = {}
    for index = 1, #rows do
        if rows[index].unitPrice > 0 then
            pricedRows[#pricedRows + 1] = rows[index]
        end
    end
    return pricedRows
end

local function refreshList(list, rows)
    list:clear()
    for index = 1, #(rows or {}) do
        local row = rows[index]
        list:addItem(row.name, row)
    end
end

function ISPNCInventoryWindow:markTradeInventoryDirty()
    if not self.tradeMode then return false end
    self.tradeInventoryDirty = true
    self.contextSignature = nil
    return true
end

local function requestTradeSnapshot(window, now)
    if not window.tradeQuotesStale then return false end
    local nextAt = tonumber(window.tradeSnapshotRequestNextAt)
    if nextAt and now < nextAt then return false end
    local requestedAt = tonumber(window.tradeSnapshotRequestAt)
    local deadlineAt = tonumber(window.tradeSnapshotRequestDeadlineAt)
    if requestedAt and deadlineAt and now < deadlineAt then
        return false
    end
    local endpoint = window.transferEndpoint
    if not endpoint or type(endpoint.requestSnapshot) ~= "function" then
        return false
    end
    local ok = endpoint:requestSnapshot()
    window.tradeSnapshotRequestNextAt = now
        + TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS
    if ok == true then
        window.tradeSnapshotRequestAt = now
        window.tradeSnapshotRequestDeadlineAt = now
            + TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS
    else
        window.tradeSnapshotRequestAt = nil
        window.tradeSnapshotRequestDeadlineAt = nil
    end
    return ok == true
end

function ISPNCInventoryWindow:invalidateTradeInventoryState()
    if not self.tradeMode then return false end
    self.tradeStateSignatureCache = {}
    self.tradeInventoryDirty = true
    self.contextSignature = nil
    self.tradeQuotesStale = true
    self.tradeQuoteRefreshActive = true
    self.statusText = tr(
        "UI_PNC_Trading_RefreshingQuotes",
        "Refreshing trader quotes..."
    )
    self.tradeStatusKind = "refresh"
    local now = Helpers.inventoryNow and Helpers.inventoryNow() or 0
    requestTradeSnapshot(self, now)
    return true
end

function ISPNCInventoryWindow:refreshTradeInventory(force)
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    local endpoint = self.transferEndpoint
    if not endpoint or endpoint.kind ~= "trade" then return end
    local now = Helpers.inventoryNow and Helpers.inventoryNow() or 0
    local endpointGeneration = endpoint.snapshotGeneration
        and endpoint:snapshotGeneration() or nil
    if endpointGeneration ~= nil
        and tostring(self.tradeSnapshotGeneration or "")
            ~= tostring(endpointGeneration)
    then
        self.tradeSnapshotGeneration = endpointGeneration
        self.tradeStateSignatureCache = {}
        self.tradeQuotesStale = false
        self.tradeQuoteRefreshActive = false
        self.tradeSnapshotRequestAt = nil
        self.tradeSnapshotRequestDeadlineAt = nil
        self.tradeSnapshotRequestNextAt = nil
        if self.tradeStatusKind == "refresh" then
            self.tradeStatusKind = nil
            self.statusText = nil
        end
        self.tradeInventoryDirty = true
        self.contextSignature = nil
    end
    requestTradeSnapshot(self, now)
    local reconcileRetries = tonumber(self.tradePlayerRowsReconcileRetries) or 0
    if force ~= true and reconcileRetries > 0
        and now >= (tonumber(self.tradePlayerRowsReconcileNextAt) or now)
    then
        self.tradeInventoryDirty = true
        self.tradePlayerRowsReconcileRetries = reconcileRetries - 1
        self.tradePlayerRowsReconcileNextAt = now
            + TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS
    end
    if force == true then self.tradeInventoryDirty = true end
    local endpointRevision = endpoint.revision and endpoint:revision() or 0
    if not self.tradeInventoryDirty
        and self.tradePlayerRows
        and self.tradeStockRows
        and tostring(self.tradeSnapshotRevision or "")
            == tostring(endpointRevision)
        and tostring(self.tradePlayerContainerID or "root")
            == tostring(self.selectedPlayerContainer or "root")
    then
        return
    end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    self.playerContainers = Model.BuildPlayerContainers(player)
    self.selectedPlayerContainer = self.selectedPlayerContainer or "root"
    local playerContainer = Model.FindContainer(
        self.playerContainers, self.selectedPlayerContainer
    )
    if not playerContainer then
        self.selectedPlayerContainer = "root"
        playerContainer = Model.FindContainer(self.playerContainers, "root")
    end
    local playerRows = buildPlayerRows(self, player, playerContainer)
    local stockRows = endpoint:rows()
    for index = 1, #stockRows do
        applyDraft(stockRows[index], self.tradeDraft.buy)
    end
    self.tradePlayerRows = playerRows
    self.tradeStockRows = stockRows
    self.playerRowsCache = playerRows
    self.npcContainers = endpoint:containers()
    refreshList(self.playerList, playerRows)
    refreshList(self.npcList, stockRows)
    self.npcDisplayName = tostring(endpoint.snapshot
        and (endpoint.snapshot.displayName or endpoint.snapshot.traderName)
        or "Caravan Trader")
    if self.setTitle then
        self:setTitle(tr("UI_PNC_Trading_Title", "Trading") .. " - "
            .. self.npcDisplayName)
    end
    self.tradeTotals = self:getTradeTotals()
    if self.tradeAcceptButton then
        local hasRows = self.tradeTotals.buyQuantity > 0
            or self.tradeTotals.sellQuantity > 0
        self.tradeAcceptButton:setEnable(
            not self.tradePending and not self.tradeQuotesStale and hasRows
        )
    end
    self.contextSignature = tostring(endpoint:revision()) .. "|"
        .. tostring(#playerRows) .. "|" .. tostring(#stockRows) .. "|"
        .. tostring(self.tradeTotals.buyTotal) .. "|"
        .. tostring(self.tradeTotals.sellTotal)
    self.tradeInventoryDirty = false
    self.tradeSnapshotRevision = endpointRevision
    self.tradePlayerContainerID = tostring(
        self.selectedPlayerContainer or "root")
end

require "PNC/UI/Inventory/InventoryWindow/_TradeActions"

return ISPNCInventoryWindow
