if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ColonyStorageRepository = PNC.ColonyStorageRepository or {}

local Repository = PNC.ColonyStorageRepository
local Definitions = require "PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"
local Journal = require "PNC/Core/Colony/Storage/PNC_ColonyStorageJournal"
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"

local MAX_PRODUCTION_TRANSACTIONS = 128

Repository.ByID = Repository.ByID or {}
Repository.PrimaryByFaction = Repository.PrimaryByFaction or {}
Repository.Loaded = Repository.Loaded == true
Repository.Dirty = Repository.Dirty == true

local function copy(value)
    return PNC.Core and PNC.Core.DeepCopy and PNC.Core.DeepCopy(value) or value
end

local function compareStringAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.key) < tostring(b.key)
end

local function capProductionTransactions(source)
    local out = copy(source or {})
    if type(out) ~= "table" then return {} end
    local entries = {}
    for k, v in pairs(out) do
        local ts = type(v) == "table" and (tonumber(v.at) or tonumber(v.timestamp) or tonumber(v.createdAt) or 0) or 0
        entries[#entries + 1] = { key = k, at = ts }
    end
    if #entries <= MAX_PRODUCTION_TRANSACTIONS then return out end
    PC_Util.sort(entries, compareStringAsc)
    local drop = #entries - MAX_PRODUCTION_TRANSACTIONS
    for i = 1, drop do out[entries[i].key] = nil end
    return out
end

local function assign(target, source)
    for key, _ in pairs(target) do target[key] = nil end
    for key, value in pairs(source or {}) do target[key] = value end
end

local function serializedStorage(storage)
    local snapshot = Inventory.Serializer.serialize(storage.inventory)
    if not snapshot then return nil end
    snapshot[4] = false -- Capacity is derived exclusively from tier.
    return {
        schemaVersion = Definitions.SCHEMA_VERSION,
        storageId = storage.id,
        ownerFactionId = storage.ownerFactionId,
        settlementId = storage.settlementId,
        storageType = storage.storageType,
        tier = storage.tier,
        revision = storage.revision,
        inventorySnapshot = snapshot,
        activityJournal = Journal.Serialize(storage),
        productionTransactions = capProductionTransactions(storage.productionTransactions),
    }
end

local function hydrate(raw)
    if type(raw) ~= "table"
        or tonumber(raw.schemaVersion) ~= Definitions.SCHEMA_VERSION
        or tostring(raw.storageId or "") == ""
        or tostring(raw.ownerFactionId or "") == ""
    then return nil, "storage_schema_invalid" end
    local store, reason = Inventory.Serializer.deserialize(raw.inventorySnapshot)
    if not store then return nil, reason end
    local tier = Definitions.NormalizeTier(raw.tier)
    store.maxWeight = Definitions.GetCapacity(tier)
    local storage = {
        id = tostring(raw.storageId),
        ownerFactionId = tostring(raw.ownerFactionId),
        settlementId = raw.settlementId and tostring(raw.settlementId) or nil,
        storageType = tostring(raw.storageType or Definitions.PRIMARY_TYPE),
        tier = tier,
        revision = math.max(0, math.floor(tonumber(raw.revision) or 0)),
        inventory = store,
        productionTransactions = copy(raw.productionTransactions or {}),
    }
    return storage, Journal.Deserialize(raw.activityJournal, storage.id)
end

function Repository.Load()
    if Repository.Loaded then return true end
    local raw = Reset.Read(Definitions.MODDATA_KEY)
    local reason = Reset.Check(raw, Definitions.SCHEMA_VERSION, nil,
        function(value) return type(value.byID) == "table" end)
    for storageID, _ in pairs(Repository.ByID) do
        Journal.Remove(storageID)
    end
    Repository.ByID = {}
    Repository.PrimaryByFaction = {}
    local rejected = false
    if reason == nil then
        for storageID, payload in pairs(raw.byID or {}) do
            local storage, nestedValid = hydrate(payload)
            if storage then
                Repository.ByID[storage.id] = storage
                if storage.storageType == Definitions.PRIMARY_TYPE then
                    Repository.PrimaryByFaction[storage.ownerFactionId] = storage.id
                end
                if nestedValid == false then rejected = true end
            else
                rejected = true
                if PNC.Core and PNC.Core.LogWarn then
                    PNC.Core.LogWarn("Rejected colony storage payload id="
                        .. tostring(storageID))
                end
            end
        end
    end
    Repository.Loaded = true
    Repository.Dirty = (reason ~= nil and reason ~= "empty_state") or rejected
    if reason ~= nil and reason ~= "empty_state" then
        Reset.Mark(Repository, raw, Definitions.SCHEMA_VERSION, reason,
            "colony_storage")
    elseif rejected then
        Reset.Mark(Repository, raw, Definitions.SCHEMA_VERSION,
            "invalid_state", "colony_storage")
    end
    return true
end

function Repository.EnsureLoaded()
    if not Repository.Loaded then return Repository.Load() end
    return true
end

function Repository.MarkDirty()
    Repository.Dirty = true
end

function Repository.Save()
    Repository.EnsureLoaded()
    if not Repository.Dirty then return false, "not_dirty" end
    local output = { schemaVersion = Definitions.SCHEMA_VERSION, byID = {} }
    for storageID, storage in pairs(Repository.ByID) do
        output.byID[storageID] = serializedStorage(storage)
    end
    local written = Reset.Write(Definitions.MODDATA_KEY, output)
    if not written then return false, "moddata_unavailable" end
    Repository.Dirty = false
    return true, "saved"
end

function Repository.Get(storageID)
    Repository.EnsureLoaded()
    return Repository.ByID[tostring(storageID or "")]
end

function Repository.GetForSettlement(settlementID)
    Repository.EnsureLoaded()
    settlementID = tostring(settlementID or "")
    for _, storage in pairs(Repository.ByID) do
        if tostring(storage.settlementId or "") == settlementID then
            return storage
        end
    end
    return nil, "storage_not_found"
end

function Repository.GetPrimary(factionID, settlementID)
    Repository.EnsureLoaded()
    factionID = tostring(factionID or "")
    if factionID == "" then return nil, "faction_required" end
    local storageID = Repository.PrimaryByFaction[factionID]
        or Definitions.PrimaryStorageID(factionID)
    local storage = Repository.ByID[storageID]
    if not storage then
        local tier = Definitions.PRIMARY.initialTier
        storage = {
            id = storageID,
            ownerFactionId = factionID,
            settlementId = settlementID and tostring(settlementID) or nil,
            storageType = Definitions.PRIMARY_TYPE,
            tier = tier,
            revision = 0,
            inventory = Inventory.createVirtualInventory({
                maxWeight = Definitions.GetCapacity(tier),
                authority = "server",
            }),
            productionTransactions = {},
        }
        Repository.ByID[storageID] = storage
        Repository.PrimaryByFaction[factionID] = storageID
        Repository.Dirty = true
    elseif settlementID and storage.settlementId ~= tostring(settlementID) then
        storage.settlementId = tostring(settlementID)
        Repository.Dirty = true
    end
    return storage
end

function Repository.SerializeStorage(storage)
    return copy(serializedStorage(storage))
end

if Events and Events.OnInitGlobalModData and not Repository.LoadHookRegistered then
    Events.OnInitGlobalModData.Add(Repository.Load)
    Repository.LoadHookRegistered = true
end

return Repository
