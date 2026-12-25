PNC = PNC or {}
PNC.ColonyStorageViewModel = PNC.ColonyStorageViewModel or {}

local ViewModel = PNC.ColonyStorageViewModel
local InventoryModel = PNC.InventoryUIModel
    or require "PNC/UI/Inventory/PNC_InventoryUI_Model"
local SearchIndex = require "PsychopatzCore/UI/PsychopatzSearchIndex"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local SEARCH_INDEXES = setmetatable({}, { __mode = "k" })
local _visibleRowSortCtx = nil

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function compareVisibleRows(left, right)
    if _visibleRowSortCtx == "quantity" and left.quantity ~= right.quantity then
        return left.quantity > right.quantity
    end
    if _visibleRowSortCtx == "weight" and left.totalWeight ~= right.totalWeight then
        return left.totalWeight > right.totalWeight
    end
    local leftName = lower(left.name)
    local rightName = lower(right.name)
    if leftName ~= rightName then return leftName < rightName end
    return tostring(left.recordIndex or "") < tostring(right.recordIndex or "")
end

local function compareCategoryBuckets(a, b)
    return lower(a.name) < lower(b.name)
end

function ViewModel.GetVisibleRows(storage, search, sort, revision)
    sort = tostring(sort or "name")
    if not storage then return {} end
    local index = SEARCH_INDEXES[storage]
    if not index then
        index = SearchIndex.New({
            key = function(row) return row and row.recordIndex end,
            fields = function(row)
                return { row and row.name, row and row.fullType }
            end,
        })
        SEARCH_INDEXES[storage] = index
    end
    index:SetSource(storage.rows or {}, revision or storage.inventoryRevision
        or storage.revision)
    local rows = index:Query(search)
    _visibleRowSortCtx = sort
    PC_Util.sort(rows, compareVisibleRows)
    _visibleRowSortCtx = nil
    return rows
end

function ViewModel.BuildInventoryRows(storage, search, sort, collapsedGroups,
    revision)
    local categories = {}
    local order = {}
    collapsedGroups = type(collapsedGroups) == "table" and collapsedGroups or {}
    for _, row in ipairs(ViewModel.GetVisibleRows(storage, search, sort,
        revision)) do
        local metadata = InventoryModel.Probe(row.fullType)
        local category = tostring(metadata.category or "Item")
        local bucket = categories[category]
        if not bucket then
            bucket = { name = category, rows = {}, quantity = 0, weight = 0 }
            categories[category] = bucket
            order[#order + 1] = bucket
        end
        local quantity = math.max(1, math.floor(tonumber(row.quantity) or 1))
        bucket.quantity = bucket.quantity + quantity
        bucket.weight = bucket.weight + (tonumber(row.totalWeight) or 0)
        bucket.rows[#bucket.rows + 1] = {
            source = "storage",
            id = tostring(row.recordIndex or ""),
            fullType = row.fullType,
            name = tostring(metadata.name or row.name or row.fullType),
            category = category,
            texture = metadata.texture,
            conditionMax = metadata.conditionMax,
            weight = tonumber(row.totalWeight) or 0,
            unitWeight = tonumber(row.unitWeight),
            stack = quantity,
            recordIndex = row.recordIndex,
            storageRecord = row,
            tooltipState = row.tooltipState,
            stateful = row.stateful == true,
            stateKnown = row.tooltipState ~= nil,
            restricted = false,
            groupChild = true,
        }
    end
    PC_Util.sort(order, compareCategoryBuckets)
    local output = {}
    for _, bucket in ipairs(order) do
        local key = "storage-category:" .. lower(bucket.name)
        output[#output + 1] = {
            source = "storage",
            name = bucket.name,
            category = tostring(#bucket.rows) .. " types",
            texture = bucket.rows[1] and bucket.rows[1].texture or nil,
            stack = bucket.quantity,
            weight = bucket.weight,
            groupHeader = true,
            groupKey = key,
            expanded = collapsedGroups[key] ~= true,
            restricted = true,
        }
        if collapsedGroups[key] ~= true then
            for _, child in ipairs(bucket.rows) do
                child.groupKey = key
                output[#output + 1] = child
            end
        end
    end
    return output
end

function ViewModel.GetCapacity(storage)
    return storage and tonumber(storage.capacity) or 0
end

function ViewModel.GetTotalWeight(storage)
    return storage and tonumber(storage.usedWeight) or 0
end

function ViewModel.GetTier(storage)
    return storage and tonumber(storage.tier) or 0
end

function ViewModel.GetLogicalItemCount(storage)
    return storage and tonumber(storage.logicalItemCount) or 0
end

return ViewModel
