if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.ColonyStorageService
local Internal = Service.Internal
local Definitions = Internal.Definitions
local Repository = Internal.Repository
local CoreInventory = Internal.CoreInventory
local C = Internal.Constants

Service.OutputCapacityReservations = Service.OutputCapacityReservations or {}

local function storageKey(storage)
    return tostring(storage and storage.id or storage or "")
end

local function recordWeight(records)
    local required = 0
    for index = 1, #(records or {}) do
        required = required + (tonumber(records[index][C.UNIT_WEIGHT]) or 0)
            * (tonumber(records[index][C.QUANTITY]) or 0)
    end
    return required
end

local function reservedWeight(storage, exceptOwner)
    local key = storageKey(storage)
    local total = 0
    for owner, reservation in pairs(Service.OutputCapacityReservations) do
        if tostring(owner) ~= tostring(exceptOwner or "")
            and reservation.storageKey == key
        then
            total = total + (tonumber(reservation.weight) or 0)
        end
    end
    return total
end

-- Storage revisions are the shared, item-agnostic invalidation signal for
-- every job system. Consumers compare this scalar instead of rescanning
-- inventory rows or checking a particular item type.
function Internal.GetStorageRevision(storage)
    return math.max(0, math.floor(tonumber(storage and storage.revision) or 0))
end

function Internal.HasStorageChanged(storageID, observedRevision)
    local storage = Repository.Get(storageID)
    if not storage then return false, nil end
    return Internal.GetStorageRevision(storage)
        ~= tonumber(observedRevision), storage
end

function Internal.Preflight(storage, records, reservationOwner)
    local required = recordWeight(records)
    local capacity = Definitions.GetCapacity(storage.tier)
    local used = storage.inventory:getWeight()
    local reserved = reservedWeight(storage, reservationOwner)
    local details = {
        requiredWeight = required,
        availableWeight = math.max(0, capacity - used - reserved),
        usedWeight = used,
        capacity = capacity,
        reservedWeight = reserved,
    }
    if used + reserved + required > capacity + 0.000001 then
        Service.Metrics.capacityRejects = Service.Metrics.capacityRejects + 1
        return false, "storage_full", details
    end
    return true, nil, details
end

function Internal.ReserveOutputCapacity(storage, records, owner)
    if not storage or not owner then
        return false, "storage_reservation_invalid"
    end
    local ok, reason, details = Internal.Preflight(storage, records, owner)
    if not ok then return false, reason, details end
    local key = tostring(owner)
    Service.OutputCapacityReservations[key] = {
        storageKey = storageKey(storage),
        weight = details.requiredWeight,
    }
    details.reservationOwner = key
    return true, "reserved", details
end

function Internal.ReleaseOutputCapacity(owner)
    if not owner then return false end
    local key = tostring(owner)
    if not Service.OutputCapacityReservations[key] then return false end
    Service.OutputCapacityReservations[key] = nil
    return true
end

function Internal.CommitStorage(storage)
    storage.revision = Internal.GetStorageRevision(storage) + 1
    storage.inventory.maxWeight = Definitions.GetCapacity(storage.tier)
    Repository.MarkDirty()
    if PNC.SupplyIndex and PNC.SupplyIndex.Invalidate then
        PNC.SupplyIndex.Invalidate(storage)
    end
    if PNC.ProvisionScheduler and PNC.ProvisionScheduler.MarkFactionDirty
        and storage.ownerFactionId
    then
        PNC.ProvisionScheduler.MarkFactionDirty(storage.ownerFactionId)
    end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.OnStorageDelta) == "function"
    then
        local baseKey = (storage.baseId and tostring(storage.baseId) ~= ""
            and storage.baseId)
            or (storage.colonyId and tostring(storage.colonyId) ~= ""
                and storage.colonyId)
            or (storage.ownerFactionId and tostring(storage.ownerFactionId) ~= ""
                and storage.ownerFactionId)
            or "default"
        PNC.WorkBlackboard.OnStorageDelta(baseKey, "storage_commit")
    end
end

function Internal.TransferIntoStorage(storage, source, quantity, reservationOwner)
    local preview, reason = source:preview()
    if not preview then return false, reason end
    local ok, _, details = Internal.Preflight(storage, preview, reservationOwner)
    if not ok then return false, "storage_full", details end
    ok, reason = CoreInventory.transfer(
        source, storage.inventory, nil, quantity or #preview)
    if not ok then return false, reason, details end
    if source.mirrorShortfall then
        details.liveMirrorShortfall = source.mirrorShortfall
    end
    Internal.CommitStorage(storage)
    Service.Metrics.deposits = Service.Metrics.deposits + 1
    return true, "deposited", details
end

function Internal.BorrowItemForNPC(storageOrID, record, fullTypeOrTypeId, reason)
    local storage = type(storageOrID) == "table" and storageOrID
        or Repository.Get(storageOrID)
    if not storage or not storage.inventory then
        return false, "storage_not_found"
    end
    if not record then return false, "npc_not_found" end
    local fullType = type(fullTypeOrTypeId) == "string" and fullTypeOrTypeId
        or CoreInventory.getItemFullType(fullTypeOrTypeId)
    if not fullType then return false, "unknown_item_type" end
    local query = type(fullTypeOrTypeId) == "number"
        and { typeId = fullTypeOrTypeId } or { fullType = fullType }
    local owner = "npc_borrow:" .. tostring(record.id or "")
    local token, reserveReason = storage.inventory:reserve(query, 1, owner)
    if not token then return false, reserveReason or "item_unavailable" end
    local removedOk, removedRecords = storage.inventory:commitReservation(token)
    if not removedOk or not removedRecords or #removedRecords < 1 then
        storage.inventory:releaseReservation(token)
        return false, removedRecords or "commit_failed"
    end
    local addedOk, addReason, addedIds
    local invSvc = PNC.Inventory
    local supplyCmds = PNC.SupplyInventory and PNC.SupplyInventory.Commands
    if supplyCmds and type(supplyCmds.AddCoreRecords) == "function" then
        local details
        addedOk, addReason, details = supplyCmds.AddCoreRecords(
            record, removedRecords, reason or "storage_borrow")
        addedIds = details and details.itemIDs or nil
    elseif invSvc and type(invSvc.AddItemsAndSync) == "function" then
        addedOk, addReason, addedIds = invSvc.AddItemsAndSync(record, nil, {
            { type = fullType, stack = 1 },
        }, "root", reason or "storage_borrow")
    elseif invSvc and type(invSvc.AddItems) == "function" then
        addedOk, addReason, addedIds = invSvc.AddItems(record, {
            { type = fullType, stack = 1 },
        }, "root", reason or "storage_borrow")
    else
        addedOk, addReason = false, "npc_inventory_unavailable"
    end
    if not addedOk then
        for index = 1, #removedRecords do
            storage.inventory:add(removedRecords[index])
        end
        return false, addReason or "npc_add_failed"
    end
    Internal.CommitStorage(storage)
    Internal.RecordActivity(storage, "TAKE",
        tostring(record.name or record.id), {{
            fullType = fullType,
            quantity = 1,
        }}, reason or "storage_borrow")
    Service.Metrics.withdrawals = Service.Metrics.withdrawals + 1
    local first = type(addedIds) == "table" and addedIds[1] or nil
    local itemId = type(first) == "table" and first.id or first
    return true, "borrowed", { itemId = itemId, storageId = storage.id }
end

function Internal.ReturnItemFromNPC(storageOrID, record, itemID, reason)
    local storage = type(storageOrID) == "table" and storageOrID
        or Repository.Get(storageOrID)
    if not storage or not storage.inventory then
        return false, "storage_not_found"
    end
    if not record then return false, "npc_not_found" end
    local inv = PNC.Inventory and PNC.Inventory.EnsureRecordInventory
        and PNC.Inventory.EnsureRecordInventory(record) or record.inventory
    local item = inv and inv.items and inv.items[tostring(itemID or "")] or nil
    if not item then return false, "item_not_found" end
    local body = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local source, sourceReason
    if body then
        source, sourceReason = Internal.LiveNPCSource(record, item, 1, body)
    else
        source = Internal.AbstractNPCSource(record, item, 1)
    end
    if not source then return false, sourceReason or "source_unavailable" end
    local ok, why, details = Internal.TransferIntoStorage(storage, source, 1)
    if not ok then
        Service.Metrics.transferFailures = Service.Metrics.transferFailures + 1
        return false, why, details
    end
    Internal.RecordActivity(storage, "STORE",
        tostring(record.name or record.id), {{
            fullType = item.type,
            quantity = 1,
        }}, reason or "storage_return")
    return true, why, details
end

return Internal
