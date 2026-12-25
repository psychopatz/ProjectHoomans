PNC = PNC or {}
PNC.InventoryTransferEndpoint = PNC.InventoryTransferEndpoint or {}

require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Common"
do -- [folded from _LocalDraft]
local Endpoint = PNC.InventoryTransferEndpoint
local Helpers = require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Common"
local Model = Helpers.Model
local Inventory = Helpers.Inventory
local findNativeItem = Helpers.findNativeItem
local localPlayer = Helpers.localPlayer
local EditorModel


local function ensureEditorModel()
    if not EditorModel then
        EditorModel = require "PNC/Identity/PNC_UniqueNPCDraft"
    end
    return EditorModel
end

local function recordDraft(draft)
    return ensureEditorModel().EnsureRuntimeRecord(draft)
end

local function sendLocalDraft(self, draft, direction, selection, destination)
        local current = recordDraft(draft)
        local player = localPlayer()
        local specs = {}
        local skipped = {}
        local skippedReasons = {}
        local item
        local spec
        local blockReason
        local ok
        local reason
        local addedIDs
        if not current or not selection then return false, "draft_unavailable" end
        if direction == "to_target" then
            for _, itemID in ipairs(selection.itemIDs or {}) do
                blockReason = nil
                item = findNativeItem(
                    player and player.getInventory and player:getInventory() or nil,
                    itemID
                )
                if not item then
                    blockReason = "player_item_missing"
                elseif Model.GetPlayerItemTransferBlockReason then
                    blockReason = Model.GetPlayerItemTransferBlockReason(
                        item, player)
                end
                if blockReason then
                    skipped[#skipped + 1] = tostring(itemID)
                    skippedReasons[blockReason] =
                        (skippedReasons[blockReason] or 0) + 1
                    blockReason = nil
                else
                    spec, reason = Inventory.CaptureNativeItem(item)
                    if spec then
                        spec.templateKey = "editor:" .. tostring(self.id) .. ":"
                            .. tostring(#specs + 1) .. ":" .. tostring(itemID)
                        specs[#specs + 1] = spec
                    else
                        skipped[#skipped + 1] = tostring(itemID)
                        skippedReasons[reason or "capture_failed"] =
                            (skippedReasons[reason or "capture_failed"] or 0) + 1
                    end
                end
            end
            if #specs < 1 then
                return false, "no_transferable_items", {
                    added = 0,
                    skipped = skipped,
                    skippedReasons = skippedReasons,
                }
            end
            ok, reason, addedIDs = Inventory.AddItems(
                current, specs, destination or self.selectedContainer,
                "editor_player_copy"
            )
        else
            ok, reason = Inventory.RemoveItems(
                current, selection.itemIDs or {}, "editor_remove"
            )
        end
        if ok and EditorModel then
            EditorModel.SyncFromRuntime(draft)
            draft._dirty = true
        end
        if direction == "to_target" then
            return ok, reason, {
                added = ok and #specs or 0,
                addedIDs = addedIDs,
                skipped = skipped,
                skippedReasons = skippedReasons,
            }
        end
        return ok, reason
end

local function runLocalDraftAction(draft, actionID, itemID)
        local current = recordDraft(draft)
        local Actions = PNC.InventoryActions
        local ok
        local reason
        if not current or not Actions or not Actions.Execute then
            return false, "actions_unavailable"
        end
        ok, reason = Actions.Execute(actionID, nil, current, itemID, {})
        if ok and EditorModel then
            EditorModel.SyncFromRuntime(draft)
            draft._dirty = true
        end
        return ok, reason
end

function Endpoint.LocalDraft(draft)
    local endpoint = {
        kind = "local_draft",
        role = "counterparty",
        id = "editor-draft",
        displayName = draft and draft.displayName or "Unique NPC Draft",
        draft = draft,
        selectedContainer = "root",
        expandedGroups = {},
    }
    function endpoint:payload()
        self.displayName = draft and draft.displayName or self.displayName
        local current = recordDraft(draft)
        return current and {
            inventory = current.inventory,
            snapshot = { id = self.id, name = self.displayName },
        } or nil
    end
    function endpoint:inventory()
        local current = recordDraft(draft)
        return current and current.inventory or nil
    end
    function endpoint:revision()
        local inventory = self:inventory()
        return inventory and tonumber(inventory.revision) or -1
    end
    function endpoint:containers()
        return Model.BuildNPCContainers(self:inventory())
    end
    function endpoint:rows()
        return Model.BuildNPCRows(
            self:inventory(),
            self.selectedContainer,
            self.expandedGroups,
            { id = self.id, displayName = self.displayName }
        )
    end
    function endpoint:weight()
        return Model.GetNPCContainerWeight(
            self:inventory(), self.selectedContainer
        )
    end
    function endpoint:requestSnapshot() end
    function endpoint:send(direction, selection, destination)
        return sendLocalDraft(self, draft, direction, selection, destination)
    end
    function endpoint:action(actionID, itemID)
        return runLocalDraftAction(draft, actionID, itemID)
    end
    return endpoint
end
end
require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_NPC"
do -- [folded from _Trade]
local CoreTradeEndpoint = require "PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint"
local Endpoint = PNC.InventoryTransferEndpoint

function Endpoint.Trade(traderID, options)
    return CoreTradeEndpoint.New(traderID, options)
end
end
do -- [folded from _Storage]
local Endpoint = PNC.InventoryTransferEndpoint
local Helpers = require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Common"
local StorageModel = Helpers.StorageModel
local ROOT_TEXTURE = Helpers.rootTexture
local clientState = Helpers.clientState
local title = Helpers.title

function Endpoint.Storage(storageID)
    local endpoint = {
        kind = "storage",
        role = "counterparty",
        id = storageID and tostring(storageID) or nil,
        selectedContainer = "root",
        expandedGroups = {},
    }
    function endpoint:snapshot()
        local snapshot = clientState().colonyManagement
        local storage = snapshot and snapshot.storage or nil
        if storage and (not self.id or tostring(storage.storageId) == self.id) then
            self.id = tostring(storage.storageId)
            return storage
        end
        return nil
    end
    function endpoint:revision()
        local storage = self:snapshot()
        return storage and tonumber(storage.inventoryRevision) or -1
    end
    function endpoint:containers()
        return {{
            id = "root",
            label = title(self.displayName, "Stockpile"),
            texture = ROOT_TEXTURE,
        }}
    end
    function endpoint:rows()
        return StorageModel.BuildInventoryRows(
            self:snapshot(), "", "name", self.expandedGroups
        )
    end
    function endpoint:weight()
        local storage = self:snapshot()
        return StorageModel.GetTotalWeight(storage),
            StorageModel.GetCapacity(storage)
    end
    function endpoint:requestSnapshot()
        if PNC.Client and PNC.Client.RequestColonyManagement then
            PNC.Client.RequestColonyManagement()
        end
    end
    function endpoint:send(direction, selection, destination, options)
        if self.readOnly == true then return false, "read_only" end
        if not PNC.Client or not PNC.Client.TransferPlayerStorage then
            return false
        end
        local args = {
            direction = direction == "to_target" and "player_to_storage"
                or "storage_to_player",
            storageId = self.id,
            inventoryRevision = self:revision(),
            playerContainer = destination or "root",
            bulk = options and options.bulk == true,
        }
        if direction == "to_target" then
            args.itemIDs = selection.itemIDs
        else
            args.records = selection.records or {{
                recordIndex = tonumber(selection.recordIndex),
                quantity = selection.quantity,
            }}
        end
        return PNC.Client.TransferPlayerStorage(args)
    end
    return endpoint
end
end
do -- [folded from _Selection]
local Endpoint = PNC.InventoryTransferEndpoint
local Helpers = require "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Common"
local Model = Helpers.Model

function Endpoint.SelectionForRow(endpoint, row, requestedQuantity)
    local selection, reason = Model.BuildTransferSelection(row, requestedQuantity)
    if not selection then return nil, reason end
    if endpoint and endpoint.kind == "storage" then
        selection.recordIndex = tonumber(row.recordIndex or row.id)
        selection.records = {{
            recordIndex = selection.recordIndex,
            quantity = selection.quantity,
        }}
        if not selection.recordIndex then return nil, "record_unavailable" end
    end
    return selection
end

function Endpoint.BulkSelection(endpoint, list)
    local selection = {
        itemIDs = {}, records = {}, quantity = 0,
        itemQuantity = 0, currencyAmount = 0,
        currencyContainers = {}, currencyFullType = nil,
    }
    local seen = {}
    for _, entry in ipairs(list and list.items or {}) do
        local row = entry and entry.item or nil
        if row and row.groupHeader ~= true and row.favorite ~= true
            and row.equipped ~= true and row.restricted ~= true
        then
            local quantity = Model.GetRowQuantity(row)
            if endpoint and endpoint.kind == "storage" then
                local recordIndex = tonumber(row.recordIndex or row.id)
                if recordIndex and not seen[recordIndex] then
                    seen[recordIndex] = true
                    selection.records[#selection.records + 1] = {
                        recordIndex = recordIndex,
                        quantity = quantity,
                    }
                    selection.quantity = selection.quantity + quantity
                end
            else
            if row.currency == true then
                -- Currency rows are already expressed in value units. Do not
                -- preserve a physical Money/MoneyBundle type here: the
                -- authoritative Core service normalizes the destination.
                selection.currencyAmount = selection.currencyAmount
                    + quantity
                selection.currencyContainers[#selection.currencyContainers + 1] =
                    row.container
                selection.quantity = selection.quantity + quantity
            else
                local rowIDs = row.itemIDs or { row.id }
                for index = 1, #rowIDs do
                    local itemID = rowIDs[index]
                    if itemID and not seen[itemID] then
                        seen[itemID] = true
                        selection.itemIDs[#selection.itemIDs + 1] = itemID
                    end
                end
                selection.itemQuantity = selection.itemQuantity + quantity
                selection.quantity = selection.quantity + quantity
            end
        end
        end
    end
    -- Keep the existing normal-item transfer transaction unchanged. A mixed
    -- bulk request would otherwise combine physical IDs and currency value
    -- semantics without an atomic cross-domain rollback.
    if #selection.itemIDs > 0 then
        selection.currencyAmount = 0
        selection.currencyContainers = {}
        selection.currencyFullType = nil
    elseif selection.currencyFullType == false then
        selection.currencyFullType = nil
    end
    return selection
end
end
return PNC.InventoryTransferEndpoint
