if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ColonyStorageService = PNC.ColonyStorageService or {}
PNC.ColonyStorageProductionInternal =
    PNC.ColonyStorageProductionInternal or {}

local Service = PNC.ColonyStorageService
local H = PNC.ColonyStorageProductionInternal
local Repository = PNC.ColonyStorageRepository
local Internal = Service.Internal
local Definitions = Internal.Definitions
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
local PRODUCTION_METADATA_VERSION =
    tonumber(H.PRODUCTION_METADATA_VERSION) or 1

local function validProductionTag(value)
    local recipeId = type(value) == "table"
        and math.floor(tonumber(value.rid) or 0) or 0
    return type(value) == "table"
        and tonumber(value.v) == PRODUCTION_METADATA_VERSION
        and recipeId > 0
end

function H.ValidProductionTag(value)
    return validProductionTag(value)
end

function H.ResetUnsupportedProductionMetadata(item)
    local data = item and item.getModData and item:getModData() or nil
    local changed = false
    if type(data) ~= "table" or type(data.PNC) ~= "table" then
        return data, false
    end
    for _, key in ipairs({ "blueprint", "production" }) do
        if data.PNC[key] ~= nil and not validProductionTag(data.PNC[key]) then
            data.PNC[key] = nil
            changed = true
        end
    end
    return data, changed
end

local function resetRecordMetadata(storage, recordIndex, item)
    local data, changed = H.ResetUnsupportedProductionMetadata(item)
    if not changed then return data end
    local record = storage and storage.inventory
        and storage.inventory.records[recordIndex] or nil
    local replacement = record and Inventory.encodeItem(item,
        math.max(1, math.floor(tonumber(record[C.QUANTITY]) or 1))) or nil
    if replacement then
        storage.inventory.records[recordIndex] = replacement
        Repository.MarkDirty()
    end
    return data
end

H.ResetProductionRecordMetadata = resetRecordMetadata

function Service.SetTierForSettlement(colonyId, targetTier)
    local storage = Repository.GetForSettlement(colonyId)
    if not storage then return false, "storage_not_found" end
    targetTier = Definitions.NormalizeTier(targetTier)
    local current = Definitions.NormalizeTier(storage.tier)
    if current == targetTier then return true, "already_upgraded", storage end
    if Definitions.GetNextTier(current) ~= targetTier then
        return false, "invalid_storage_tier_transition", storage
    end
    storage.tier = targetTier
    Internal.CommitStorage(storage)
    return true, "upgraded", storage
end

function Service.HasProductionTransactionStage(storageId, transactionId, stage)
    return H.TransactionStage(H.StorageFor(storageId), transactionId, stage)
end

function Service.ForgetProductionTransaction(storageId, transactionId)
    local storage = H.StorageFor(storageId)
    local id = tostring(transactionId or "")
    if not storage or id == "" or not storage.productionTransactions
        or not storage.productionTransactions[id]
    then return false end
    storage.productionTransactions[id] = nil
    Repository.MarkDirty()
    return true
end

function Service.ReadProductionRecord(storageId, recordIndex)
    local storage = H.StorageFor(storageId)
    local record = storage and storage.inventory.records[
        math.floor(tonumber(recordIndex) or 0)] or nil
    if not record then return nil, "record_not_found" end
    local item, reason = Inventory.decodeItem(record)
    local metadata
    if item and item.getModData then
        metadata = resetRecordMetadata(storage, recordIndex, item)
    end
    return { record = record,
        fullType = Inventory.getItemFullType(record[C.TYPE_ID]),
        quantity = record[C.QUANTITY], metadata = metadata }, reason
end

function Service.GetProductionReservation(id)
    return Service.ProductionReservations[tostring(id or "")]
end

local function compareByIdAsc(a, b) return a.id < b.id end

function Service.GetProductionDiagnostics(storageId)
    local output = { total = 0, material = 0, blueprint = 0, specimen = 0,
        reservations = {} }
    for id, reservation in pairs(Service.ProductionReservations) do
        if not storageId or tostring(reservation.storageId) == tostring(storageId) then
            local owner = tostring(reservation.owner or "")
            local kind = string.find(owner, "blueprint", 1, true) and "blueprint"
                or string.find(owner, "specimen", 1, true) and "specimen"
                or "material"
            output.total, output[kind] = output.total + 1, output[kind] + 1
            output.reservations[#output.reservations + 1] = {
                id = id, owner = owner, kind = kind,
            }
        end
    end
    PC_Util.sort(output.reservations, compareByIdAsc)
    return output
end

function Service.CountProductionAvailable(storageId, itemTypes)
    local storage = H.StorageFor(storageId)
    if not storage then return 0 end
    local total = 0
    for index = 1, #(itemTypes or {}) do
        total = total + storage.inventory:count({ fullType = itemTypes[index] })
    end
    return total
end

return Service
