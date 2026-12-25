PNC = PNC or {}
PNC.ColonyStorageQuery = PNC.ColonyStorageQuery or {}

local Query = PNC.ColonyStorageQuery
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Definitions = require "PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"
local Journal = require "PNC/Core/Colony/Storage/PNC_ColonyStorageJournal"
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
local ItemRecord = require "PsychopatzCore/Inventory/PsychopatzItemRecord"

local function displayStateFor(record)
    local projected, known = ItemRecord.projectDisplayState(record, {
        network = true,
    })
    if not known then return nil end
    return projected
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function rowFor(record, index)
    local fullType = Inventory.getItemFullType(record[C.TYPE_ID])
        or ("type:" .. tostring(record[C.TYPE_ID]))
    local shortName = string.match(fullType, "%.(.+)$") or fullType
    return {
        recordIndex = index,
        fullType = fullType,
        name = shortName,
        quantity = math.max(1, math.floor(tonumber(record[C.QUANTITY]) or 1)),
        unitWeight = tonumber(record[C.UNIT_WEIGHT]) or 0,
        totalWeight = (tonumber(record[C.UNIT_WEIGHT]) or 0)
            * math.max(1, math.floor(tonumber(record[C.QUANTITY]) or 1)),
        stateful = not ItemRecord.isBatchable(record),
        tooltipState = displayStateFor(record),
    }
end

local _sortMode = nil

local function compareVisibleRows(left, right)
    if _sortMode == "weight" then
        if left.totalWeight ~= right.totalWeight then
            return left.totalWeight > right.totalWeight
        end
    elseif _sortMode == "quantity" then
        if left.quantity ~= right.quantity then
            return left.quantity > right.quantity
        end
    end
    return lower(left.name) < lower(right.name)
end

function Query.GetVisibleRows(storage, options)
    options = type(options) == "table" and options or {}
    local search = lower(options.search)
    local rows = {}
    for index = 1, #(storage and storage.inventory
        and storage.inventory.records or {}) do
        local row = rowFor(storage.inventory.records[index], index)
        if search == "" or string.find(lower(row.name), search, 1, true)
            or string.find(lower(row.fullType), search, 1, true)
        then
            rows[#rows + 1] = row
        end
    end
    _sortMode = options.sort
    PC_Util.sort(rows, compareVisibleRows)
    _sortMode = nil
    return rows
end

--[[
    Builds the stockpile projection.

    `options.includeRows == false` skips the per-stack row scan and omits the
    fields derived from it. Consumers that only need access/authorization state
    (for example the research and workshop windows) use that to avoid walking a
    large stockpile on every poll, and to avoid carrying the rows themselves.
]]
function Query.BuildSnapshot(storage, options)
    if not storage or not storage.inventory then return nil end
    options = type(options) == "table" and options or {}
    local includeRows = options.includeRows ~= false
    local capacity = Definitions.GetCapacity(storage.tier)
    local used = storage.inventory:getWeight()
    local allRows
    local rows
    local batchCount = 0
    local uniqueRecordCount = 0
    if includeRows then
        allRows = Query.GetVisibleRows(storage, {})
        rows = options.search or options.sort
            and Query.GetVisibleRows(storage, options) or allRows
        for index = 1, #allRows do
            if allRows[index].quantity > 1 then batchCount = batchCount + 1 end
        end
        uniqueRecordCount = #allRows - batchCount
    end
    local snapshot = {
        schemaVersion = Definitions.SCHEMA_VERSION,
        storageId = storage.id,
        ownerFactionId = storage.ownerFactionId,
        settlementId = storage.settlementId,
        storageType = storage.storageType,
        tier = storage.tier,
        capacity = capacity,
        usedWeight = used,
        freeWeight = math.max(0, capacity - used),
        overCapacity = used > capacity,
        revision = storage.revision,
        inventoryRevision = storage.inventory.revision,
        logicalItemCount = storage.inventory:getLogicalItemCount(),
        serializedRecordCount = storage.inventory:getRecordCount(),
        activity = Journal.Snapshot(storage),
    }
    if includeRows then
        snapshot.batchCount = batchCount
        snapshot.uniqueRecordCount = uniqueRecordCount
        snapshot.rows = rows
    end
    return snapshot
end

return Query
