require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.WorldEffectDebugUI = PNC.WorldEffectDebugUI or {}

local WorldEffectUI = PNC.WorldEffectDebugUI
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout
local ClientState = PNC.Network.ClientState

local function selected(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function text(value)
    return tostring(value == nil and "" or value)
end

local function endpointText(row)
    local output = {}
    for _, endpoint in ipairs(row.endpoints or {}) do
        output[#output + 1] = text(endpoint.role) .. " "
            .. string.format("%d,%d,%d", tonumber(endpoint.x) or 0,
                tonumber(endpoint.y) or 0, tonumber(endpoint.z) or 0)
            .. " " .. (endpoint.loaded and "loaded" or "unloaded")
    end
    return table.concat(output, " | ")
end

local function outfitSummary(rows)
    local output = {}
    for _, row in ipairs(rows or {}) do
        output[#output + 1] = text(row.key) .. "x" .. text(row.count)
            .. (row.shell and "*" or "")
    end
    return #output > 0 and table.concat(output, " ") or "none"
end

local function huskEntryText(entry)
    return string.format("npc=%s pos=%d,%d,%s outfit=%s age=%sh try=%s%s",
        text(entry.npcId), tonumber(entry.x) or 0, tonumber(entry.y) or 0,
        text(entry.z), text(entry.outfitId), text(entry.ageHours),
        text(entry.attempts), entry.abandoned and " ABANDONED" or "")
end

local function itemText(row)
    local output = {}
    for _, item in ipairs(row.items or {}) do
        if type(item) == "table" then
            local fullType = item.type or item.fullType or "?"
            local quantity = item.stack or item.quantity or "?"
            output[#output + 1] = text(fullType) .. " x" .. text(quantity)
        end
    end
    return #output > 0 and table.concat(output, " | ") or "unknown / vanilla"
end

local function drawEffect(list, y, entry, alternate)
    local row = entry.item
    UI.DrawListSelection(list, y, list.itemheight,
        list.selected == entry.index, alternate)
    list:drawText(Layout.Ellipsize(text(row.kind) .. " / "
        .. text(row.state), UIFont.Small, list:getWidth() - 14),
        7, y + 4, Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small)
    list:drawText(Layout.Ellipsize(text(row.operation) .. " | "
        .. text(row.ownerID) .. " | " .. text(row.waitReason
            or row.lastReason or "ready"), UIFont.Small, list:getWidth() - 14),
        7, y + 22, Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small)
    return y + list.itemheight
end

ISPNCWorldEffectDebugWindow = PsychopatzWindow:derive(
    "ISPNCWorldEffectDebugWindow")

function ISPNCWorldEffectDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCWorldEffectDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.effects = UI.CreateList(self, {
        itemHeight = 42, doDrawItem = drawEffect,
    })
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 25, labelX = 8, labelY = 5, valueY = 5,
        valueX = 150, valueRightPadding = 8,
    })
    self.controls = {}
    for _, definition in ipairs({
        { "refresh", "REFRESH", "quiet" },
        { "force_reconcile", "FORCE RECONCILE", "accent" },
        { "pending", "PENDING", "success" },
        { "all", "ALL", "quiet" },
        { "conflict", "CONFLICT", "danger" },
        { "corpse", "CORPSE", "quiet" },
        { "tree", "TREE", "quiet" },
        { "lumber", "LUMBER", "quiet" },
    }) do
        self.controls[#self.controls + 1] = UI.CreateButton(self, {
            id = definition[1], title = definition[2], target = self,
            onclick = ISPNCWorldEffectDebugWindow.onAction,
            variant = definition[3],
        })
    end
    self.filterState = "PENDING"
    self.filterKind = nil
    self:requestResponsiveLayout(true)
    self:requestSnapshot()
end

function ISPNCWorldEffectDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 28, bottom = 12 })
    local flow = Layout.Flow(self.controls,
        { x = rect.x, y = rect.y, width = rect.width },
        { scale = self.uiScale, minWidth = 78 })
    local top, gap = flow.bottom + 24, 8
    local listWidth = math.max(260, math.floor(rect.width * 0.42))
    local height = rect.height - (top - rect.y)
    self.layout = {
        effects = { x = rect.x, y = top, width = listWidth, height = height },
        details = { x = rect.x + listWidth + gap, y = top,
            width = rect.width - listWidth - gap, height = height },
    }
    Layout.SetBounds(self.effects, self.layout.effects.x,
        self.layout.effects.y, self.layout.effects.width,
        self.layout.effects.height)
    Layout.SetBounds(self.details, self.layout.details.x,
        self.layout.details.y, self.layout.details.width,
        self.layout.details.height)
end

function ISPNCWorldEffectDebugWindow:requestSnapshot()
    PNC.Client.RequestWorldEffectDebug(self.filterState, self.filterKind, 100)
    self.lastRequestAt = PNC.Core.Now()
end

local function restore(list, id)
    for index, entry in ipairs(list.items or {}) do
        if entry.item and entry.item.effectId == id then
            list.selected = index
            return
        end
    end
    if #list.items > 0 then list.selected = 1 end
end

function ISPNCWorldEffectDebugWindow:refreshSnapshot()
    local snapshot = ClientState.worldEffectDebug or {}
    local previous = selected(self.effects)
    self.effects:clear()
    for _, row in ipairs(snapshot.rows or {}) do
        self.effects:addItem(text(row.effectId), row)
    end
    restore(self.effects, previous and previous.effectId)
    self.details:clear()
    local summary = snapshot.summary or {}
    for _, key in ipairs({ "total", "pending", "applied", "conflict",
        "failed", "cancelled", "terminal_drop", "dirtyChunks" }) do
        self.details:addItem("summary_" .. key, {
            label = key:upper(), value = text(summary[key] or 0),
        })
    end
    local chunks = snapshot.chunkGroups
    if type(chunks) == "table" and #chunks > 0 then
        self.details:addItem("chunks_header", {
            label = "CHUNKS (8x8)", value = tostring(#chunks) .. " active",
        })
        for index = 1, math.min(#chunks, 12) do
            local cg = chunks[index]
            local kinds = type(cg.kinds) == "table"
                and table.concat(cg.kinds, ",") or ""
            self.details:addItem("chunk_" .. tostring(index), {
                label = "Chunk " .. text(cg.chunkKey),
                value = string.format("pending=%s%s [%s]",
                    text(cg.pendingCount),
                    cg.dirty and " DIRTY" or "",
                    kinds),
            })
        end
    end
    if type(snapshot.reconcileResult) == "table" then
        local r = snapshot.reconcileResult
        self.details:addItem("reconcile_result", {
            label = "Last Force Reconcile",
            value = string.format("applied=%s visited=%s remaining=%s",
                text(r.applied), text(r.visited), text(r.remainingPending)),
        })
    end
    local husks = snapshot.husks
    if type(husks) == "table" and husks.available ~= false then
        local ledger = husks.ledger or {}
        local reaper = husks.reaper or {}
        local bodies = husks.bodies or {}
        self.details:addItem("husks_header", { label = "HUSKS", value = "" })
        self.details:addItem("husks_ledger", {
            label = "Ledger",
            value = string.format("%s/%s  %sB~  reaped %s",
                text(ledger.entries), text(ledger.maxEntries),
                text(ledger.estimatedBytes), text(ledger.reaped)),
        })
        self.details:addItem("husks_reaper", {
            label = "Reaper",
            value = string.format(
                "%s  pending %s  failed %s  aband %s  orphan %s",
                reaper.active and "active" or "idle", text(reaper.pending),
                text(reaper.failed), text(reaper.abandoned),
                text(reaper.orphanReaps)),
        })
        self.details:addItem("husks_bodies", {
            label = "Bodies",
            value = string.format(
                "marked %s  unmarked %s  orphans %s  outfitMatch %s  nospawn=%s",
                text(bodies.marked), text(bodies.unmarked),
                text(bodies.orphans), text(bodies.fingerprint),
                tostring(bodies.disabled == true)),
        })
        self.details:addItem("husks_outfits", {
            label = "Outfits",
            value = outfitSummary(bodies.outfits) .. "   (*=shell)",
        })
        self.details:addItem("husks_shellids", {
            label = "Shell IDs",
            value = text(husks.shellOutfits and husks.shellOutfits.ids),
        })
        for index, entry in ipairs(husks.entries or {}) do
            self.details:addItem("husk_" .. tostring(index), {
                label = "Husk " .. tostring(index),
                value = huskEntryText(entry),
            })
        end
        if husks.truncated then
            self.details:addItem("husks_truncated", {
                label = "Husks",
                value = "more recorded losses not shown",
            })
        end
    end
    local row = selected(self.effects)
    if row then
        local rows = {
            { "Effect ID", row.effectId },
            { "Provider", row.providerID },
            { "Owner", row.ownerID },
            { "Operation", row.operation },
            { "Kind", row.kind },
            { "State", row.state },
            { "Phase", row.phase },
            { "Order status", row.orderStatus },
            { "Worker", row.workerName or row.workerID },
            { "Progress", string.format("%d%% (%s/%s)",
                tonumber(row.percent) or 0, text(row.progress),
                text(row.requiredWork)) },
            { "Priority", row.priority },
            { "Attempts", row.attempts },
            { "Next retry", row.nextRetryAt },
            { "Wait reason", row.waitReason },
            { "Last reason", row.lastReason },
            { "Endpoints", endpointText(row) },
        }
        if tostring(row.providerID or "") == "LUMBER" then
            rows[#rows + 1] = { "Tree", row.treeKey }
            rows[#rows + 1] = { "Source", row.sourceMode }
            rows[#rows + 1] = { "Tool", row.activityItemFullType }
            rows[#rows + 1] = { "Tree remaining", row.remainingWork }
            rows[#rows + 1] = { "Tree maximum", row.maxWork }
            rows[#rows + 1] = { "Delivery", row.deliveryMode }
            rows[#rows + 1] = { "Loot", row.lootSource }
            if tostring(row.kind or "") == "LUMBER_OUTPUT" then
                rows[#rows + 1] = { "Stockpile node", row.destinationNodeId }
                rows[#rows + 1] = { "Storage", row.destinationStorageId }
                rows[#rows + 1] = { "Expected logs", row.expectedLogYield }
                rows[#rows + 1] = { "Actual items", row.actualQuantity or row.quantity }
                rows[#rows + 1] = { "Items", itemText(row) }
            end
        end
        for index, item in ipairs(rows) do
            self.details:addItem("row_" .. tostring(index), {
                label = item[1], value = text(item[2]),
            })
        end
    end
    self.lastReceiveAt = ClientState.lastWorldEffectDebugReceiveAt
        or PNC.Core.Now()
end

function ISPNCWorldEffectDebugWindow:onAction(button)
    local id = button.internal
    if id == "refresh" then
        self:requestSnapshot()
        return
    end
    if id == "force_reconcile" then
        if PNC.Client and type(PNC.Client.ForceReconcileLoadedWorldEffects) == "function" then
            PNC.Client.ForceReconcileLoadedWorldEffects(
                self.filterState, self.filterKind, 100)
            self.lastRequestAt = PNC.Core.Now()
            self:refreshSnapshot()
        end
        return
    end
    if id == "pending" then
        self.filterState, self.filterKind = "PENDING", nil
    elseif id == "all" then
        self.filterState, self.filterKind = "ALL", nil
    elseif id == "conflict" then
        self.filterState, self.filterKind = "CONFLICT", nil
    elseif id == "corpse" then
        self.filterState, self.filterKind = "ALL", "CORPSE_TRANSFER"
    elseif id == "tree" then
        self.filterState, self.filterKind = "ALL", "TREE_REMOVE"
    elseif id == "lumber" then
        self.filterState, self.filterKind = "ALL", "LUMBER"
    end
    self:requestSnapshot()
end

function ISPNCWorldEffectDebugWindow:prerender()
    local received = ClientState.lastWorldEffectDebugReceiveAt or 0
    if received > (self.lastReceiveAt or 0) then self:refreshSnapshot() end
    if PNC.Core.Now() - (self.lastRequestAt or 0) > 3000 then
        self:requestSnapshot()
    end
    PsychopatzWindow.prerender(self)
end

function ISPNCWorldEffectDebugWindow:render()
    PsychopatzWindow.render(self)
    if self.layout then
        UI.DrawSectionTitle(self, "WORLD EFFECTS", self.layout.effects.x,
            self.layout.effects.y - 20, self.layout.effects.width)
        UI.DrawSectionTitle(self, "EFFECT DETAILS", self.layout.details.x,
            self.layout.details.y - 20, self.layout.details.width)
    end
end

function ISPNCWorldEffectDebugWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    WorldEffectUI.instance = nil
end

function ISPNCWorldEffectDebugWindow:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function WorldEffectUI.Open()
    if not PNC.Client.CanUseDebug() then return nil end
    local window = WorldEffectUI.instance
    if not window then
        window = UI.NewWindow(ISPNCWorldEffectDebugWindow, {
            title = "PNC WORLD EFFECTS", resizable = true,
            responsiveSpec = { width = 980, height = 640,
                minWidth = 720, minHeight = 420,
                maxWidth = 1600, maxHeight = 1000 },
        })
        window:initialise()
        window:instantiate()
        WorldEffectUI.instance = window
    end
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    window:requestSnapshot()
    return window
end

function WorldEffectUI.Toggle()
    if WorldEffectUI.instance and WorldEffectUI.instance:getIsVisible() then
        WorldEffectUI.instance:close()
        return false
    end
    return WorldEffectUI.Open() ~= nil
end
