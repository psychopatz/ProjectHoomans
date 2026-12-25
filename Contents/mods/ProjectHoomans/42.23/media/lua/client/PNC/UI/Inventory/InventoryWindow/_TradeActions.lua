-- _TradeActions.lua
-- Trade totals, quantity controls, submission, reset, and result application.

local Helpers = require "PNC/UI/Inventory/InventoryWindow/_Helpers"
local tr = Helpers.tr

local TRADE_PLAYER_ROWS_RECONCILE_RETRIES = 3
local TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS = 100

local function number(value, fallback)
    value = tonumber(value)
    return value or fallback or 0
end

local function rowQuantity(row)
    return math.max(0, math.floor(number(row and row.availableQuantity, 0)))
end

local function selectedItemIDs(row, requestedQuantity)
    local ids = row and row.itemIDs or { row and row.id }
    local quantities = row and row.itemIDQuantities or nil
    local outputIDs = {}
    local outputQuantities = {}
    local selected = 0
    requestedQuantity = math.max(0, math.floor(number(requestedQuantity, 0)))
    for index = 1, #(ids or {}) do
        if selected >= requestedQuantity then break end
        local itemID = ids[index]
        local available = math.max(1, math.floor(number(
            quantities and quantities[index], 1)))
        local take = math.min(available, requestedQuantity - selected)
        if itemID and take > 0 then
            outputIDs[#outputIDs + 1] = itemID
            outputQuantities[#outputQuantities + 1] = take
            selected = selected + take
        end
    end
    return outputIDs, outputQuantities
end

local function markTradeRefresh(window)
    if type(window.markTradeInventoryDirty) == "function" then
        return window:markTradeInventoryDirty()
    end
    window.tradeInventoryDirty = true
    window.contextSignature = nil
    return true
end

function ISPNCInventoryWindow:getTradeTotals()
    local output = {
        buyQuantity = 0, sellQuantity = 0,
        buyTotal = 0, sellTotal = 0,
    }
    for _, row in ipairs(self.tradePlayerRows or {}) do
        local quantity = math.max(0, math.floor(number(
            row.selectedQuantity, 0
        )))
        output.sellQuantity = output.sellQuantity + quantity
        output.sellTotal = output.sellTotal
            + quantity * math.max(0, math.floor(number(row.unitPrice, 0)))
    end
    for _, row in ipairs(self.tradeStockRows or {}) do
        local quantity = math.max(0, math.floor(number(
            row.selectedQuantity, 0
        )))
        output.buyQuantity = output.buyQuantity + quantity
        output.buyTotal = output.buyTotal
            + quantity * math.max(0, math.floor(number(row.unitPrice, 0)))
    end
    output.netTotal = output.buyTotal - output.sellTotal
    return output
end

function ISPNCInventoryWindow:changeTradeQuantity(row, delta)
    if not self.tradeMode or type(row) ~= "table" then return false end
    local side = row.tradeSide == "sell" and "sell" or "buy"
    local key = tostring(row.tradeKey or row.fullType or row.id or "")
    if key == "" then return false end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    local current = math.floor(number(self.tradeDraft[side][key], 0))
    local nextQuantity = math.max(0, math.min(
        rowQuantity(row), current + math.floor(number(delta, 0))
    ))
    self.tradeDraft[side][key] = nextQuantity
    markTradeRefresh(self)
    self:refreshTradeInventory(true)
    return true
end

function ISPNCInventoryWindow:onTradeCatalogControl(row, key, control)
    if not row or row.catalogHeader == true then return false end
    if key ~= "action" then return false end
    local command = control and control.command
    if command == "decrement" then
        return self:changeTradeQuantity(row, -1)
    elseif command == "increment" then
        return self:changeTradeQuantity(row, 1)
    end
    return false
end

function ISPNCInventoryWindow:onTradeCatalogCell()
    -- Whole-cell trade actions are retired. Quantity changes come from the
    -- reusable native catalog buttons above.
    return false
end

function ISPNCInventoryWindow:onInventoryRowClick(role, row)
    if self.tradeMode then return self:changeTradeQuantity(row, 1) end
    if row and row.groupHeader then
        return self:toggleInventoryGroup(role, row.groupKey)
    end
    return self:requestTransfer(
        role == "player" and "player_to_npc" or "npc_to_player", row
    )
end

function ISPNCInventoryWindow:tradeRequestRows()
    local buyRows = {}
    local sellRows = {}
    for _, row in ipairs(self.tradeStockRows or {}) do
        if row.selectedQuantity and row.selectedQuantity > 0 then
            buyRows[#buyRows + 1] = {
                fullType = row.fullType,
                quantity = row.selectedQuantity,
            }
        end
    end
    for _, row in ipairs(self.tradePlayerRows or {}) do
        if row.selectedQuantity and row.selectedQuantity > 0 then
            local itemIDs, itemIDQuantities = selectedItemIDs(
                row, row.selectedQuantity)
            sellRows[#sellRows + 1] = {
                fullType = row.fullType,
                quantity = row.selectedQuantity,
                itemIDs = itemIDs,
                itemIDQuantities = itemIDQuantities,
            }
        end
    end
    return buyRows, sellRows
end

function ISPNCInventoryWindow:onTradeAccept()
    if not self.tradeMode or self.tradePending then return false end
    if self.tradeQuotesStale then
        self.statusText = tr(
            "UI_PNC_Trading_RefreshingQuotes",
            "Refreshing trader quotes..."
        )
        self.tradeStatusKind = "refresh"
        return false, "trade_snapshot_stale"
    end
    local buyRows, sellRows = self:tradeRequestRows()
    if #buyRows < 1 and #sellRows < 1 then return false end
    self.tradePending = true
    self.statusText = tr("UI_PNC_Trading_Submitting", "Submitting trade...")
    self.tradeStatusKind = "pending"
    self.tradeAcceptButton:setEnable(false)
    local ok, reason = self.transferEndpoint:commit(buyRows, sellRows)
    if ok ~= true then
        self.tradePending = false
        self.tradeStatusKind = "failure"
        self.statusText = tr("UI_PNC_Trading_Failed", "Trade failed") .. ": "
            .. tostring(reason or "unavailable"):gsub("_", " ")
        self:refreshTradeInventory(true)
        return false, reason
    end
    return true
end

function ISPNCInventoryWindow:onTradeReset()
    if not self.tradeMode then return false end
    self.tradeDraft = { buy = {}, sell = {} }
    self.tradePending = false
    self.tradeStatusKind = nil
    self.statusText = nil
    markTradeRefresh(self)
    self.tradePlayerRowsReconcileRetries = 0
    self.tradePlayerRowsReconcileNextAt = nil
    self:refreshTradeInventory(true)
    return true
end

function ISPNCInventoryWindow:onTradeCancel()
    if not self.tradeMode then return false end
    self:close()
    return true
end

function ISPNCInventoryWindow:applyTradeResult(result)
    if not self.tradeMode then return false end
    result = type(result) == "table" and result or {}
    self.tradePending = false
    if result.snapshot and self.transferEndpoint
        and self.transferEndpoint.setSnapshot
    then
        self.transferEndpoint:setSnapshot(result.snapshot)
    end
    if result.accepted == true then
        self.tradeDraft = { buy = {}, sell = {} }
        self.tradeStatusKind = "success"
        self.statusText = tr("UI_PNC_Trading_Complete", "Trade complete")
    else
        self.tradeStatusKind = "failure"
        self.statusText = tr("UI_PNC_Trading_Failed", "Trade failed") .. ": "
            .. tostring(result.reason or "rejected"):gsub("_", " ")
    end
    markTradeRefresh(self)
    if result.accepted == true then
        self.tradePlayerRowsReconcileRetries =
            TRADE_PLAYER_ROWS_RECONCILE_RETRIES
        local now = Helpers.inventoryNow and Helpers.inventoryNow() or 0
        self.tradePlayerRowsReconcileNextAt = now
            + TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS
    else
        self.tradePlayerRowsReconcileRetries = 0
        self.tradePlayerRowsReconcileNextAt = nil
    end
    self:refreshTradeInventory(true)
    return result.accepted == true
end

function ISPNCInventoryWindow:showTradeContext()
    return false
end
