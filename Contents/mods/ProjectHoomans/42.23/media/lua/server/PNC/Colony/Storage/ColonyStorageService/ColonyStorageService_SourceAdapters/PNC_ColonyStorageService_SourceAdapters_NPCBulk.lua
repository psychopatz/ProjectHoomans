if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local InvUtil = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"

local function compareNPCBulkEntries(first, second)
    local firstBag = first.bagContainer ~= nil
    local secondBag = second.bagContainer ~= nil
    if firstBag ~= secondBag then
        return not firstBag
    end
    return tostring(first.id or "") < tostring(second.id or "")
end

PNC = PNC or {}
PNC.ColonyStorageService = PNC.ColonyStorageService or {}
PNC.ColonyStorageService.Internal =
    PNC.ColonyStorageService.Internal or {}

local Internal = PNC.ColonyStorageService.Internal
Internal.SourceAdaptersInternal =
    Internal.SourceAdaptersInternal or {}
local H = Internal.SourceAdaptersInternal
local CoreInventory = Internal.CoreInventory
local C = Internal.Constants
local ItemRecord =
    require "PsychopatzCore/Inventory/PsychopatzItemRecord"

local function isWaterReserveCandidate(item)
    if type(item) ~= "table" then return false end
    if PNC.Inventory and type(PNC.Inventory.IsWaterContainer) == "function" then
        local ok, res = pcall(PNC.Inventory.IsWaterContainer, item)
        if ok and res == true then return true end
    end
    local fullType = string.lower(tostring(item.type or ""))
    return string.find(fullType, "waterbottle", 1, true) ~= nil
        or string.find(fullType, "canteen", 1, true) ~= nil
end

local function isBandageReserveCandidate(item)
    if type(item) ~= "table" then return false end
    local fullType = string.lower(tostring(item.type or ""))
    if string.find(fullType, "dirty", 1, true) ~= nil then return false end
    return string.find(fullType, "bandage", 1, true) ~= nil
        or string.find(fullType, "rippedsheets", 1, true) ~= nil
        or string.find(fullType, "alcoholrippedsheets", 1, true) ~= nil
        or string.find(fullType, "adhesivebandage", 1, true) ~= nil
end

local function compareStringAsc(a, b)
    return tostring(a.id or "") < tostring(b.id or "")
end

local function buildSurvivalReserveSet(inventory)
    local reserved = {}
    if type(inventory) ~= "table" or type(inventory.items) ~= "table" then
        return reserved
    end
    local neededAmmo = {}
    local ordered = {}
    for _, item in pairs(inventory.items) do
        if type(item) == "table" then
            ordered[#ordered + 1] = item
            if (item.equipSlot ~= nil or item.attachedSlot ~= nil)
                and type(item.ammoType) == "string" and item.ammoType ~= ""
            then
                neededAmmo[item.ammoType] = true
            end
        end
    end
    PC_Util.sort(ordered, compareStringAsc)
    local keptWater = false
    local keptBandage = false
    for i = 1, #ordered do
        local item = ordered[i]
        local id = item.id
        if id ~= nil then
            if not keptWater and isWaterReserveCandidate(item) then
                reserved[id] = true
                keptWater = true
            elseif not keptBandage and isBandageReserveCandidate(item) then
                reserved[id] = true
                keptBandage = true
            elseif type(item.type) == "string" and neededAmmo[item.type] then
                reserved[id] = true
            end
        end
    end
    return reserved
end

local function isItemDirectlyDepositable(item, reserved)
    return type(item) == "table"
        and not Internal.IsNPCDepositForbiddenItem(item)
        and item.fav ~= true
        and not (reserved and item.id ~= nil and reserved[item.id] == true)
        and item.equipSlot == nil
        and item.wornSlot == nil
        and item.attachedSlot == nil
end

local function bagContentsAllDepositable(inventory, bagContainerID, reserved, visiting)
    if not bagContainerID or not inventory or not inventory.containers then
        return true
    end
    visiting = visiting or {}
    if visiting[bagContainerID] then return true end
    visiting[bagContainerID] = true
    local container = inventory.containers[bagContainerID]
    if not container then return true end
    for _, childID in ipairs(container.items or {}) do
        local child = inventory.items and inventory.items[childID] or nil
        if child then
            if not isItemDirectlyDepositable(child, reserved) then
                return false
            end
            if child.bagContainer
                and not bagContentsAllDepositable(
                    inventory, child.bagContainer, reserved, visiting)
            then
                return false
            end
        end
    end
    return true
end

local function previewWeight(records)
    local total = 0
    for index = 1, #(records or {}) do
        local rec = records[index]
        total = total + (tonumber(rec and rec[C.UNIT_WEIGHT]) or 0)
            * (tonumber(rec and rec[C.QUANTITY]) or 1)
    end
    return total
end

function Internal.NPCBulkSource(record, options)
    options = type(options) == "table" and options or {}
    local maxWeight = tonumber(options.maxWeight)
    local inventory = PNC.Inventory.EnsureRecordInventory(record)
    local body = PNC.Registry.GetLiveZombie(record.id)
    local useReserve = options.keepSurvivalReserve == true
        or record.keepSurvivalReserve == true
        or (record.runtime and record.runtime.keepSurvivalReserve == true)
    local reserved = useReserve
        and buildSurvivalReserveSet(inventory) or {}
    local entries = {}
    for _, item in pairs(inventory.items or {}) do
        if isItemDirectlyDepositable(item, reserved) then
            local canInclude = true
            if item.bagContainer then
                canInclude = bagContentsAllDepositable(
                    inventory, item.bagContainer, reserved)
            end
            if canInclude then
                entries[#entries + 1] = item
            end
        end
    end
    -- Always remove child items before unequipped container items so bags are
    -- emptied cleanly prior to being removed.
    InvUtil.sort(entries, compareNPCBulkEntries)
    if #entries < 1 then return nil, "no_depositable_items", {}, 0, 0 end

    local children = {}
    local selectedEntries = {}
    local selectedByID = {}
    local total = 0
    local accumulatedWeight = 0
    local skippedCount = 0

    for index = 1, #entries do
        local item = entries[index]
        local quantity = math.max(1, math.floor(tonumber(item.stack) or 1))
        local child, reason
        if body then
            child, reason = Internal.LiveNPCSource(
                record, item, quantity, body)
        else
            child = Internal.AbstractNPCSource(record, item, quantity)
        end
        if not child then return nil, reason end

        local include = true
        if maxWeight ~= nil then
            -- Never remove an unequipped bag if any of its contents failed to fit.
            if item.bagContainer and inventory.containers
                and inventory.containers[item.bagContainer]
            then
                for _, childID in ipairs(
                    inventory.containers[item.bagContainer].items or {})
                do
                    if not selectedByID[childID] then
                        include = false
                        break
                    end
                end
            end
            if include then
                local preview, previewReason = child:preview()
                if not preview then return nil, previewReason end
                local itemWeight = previewWeight(preview)
                if accumulatedWeight + itemWeight > maxWeight + 0.000001 then
                    include = false
                else
                    accumulatedWeight = accumulatedWeight + itemWeight
                end
            end
        end

        if include then
            children[#children + 1] = {
                source = child,
                quantity = quantity,
                item = item,
            }
            selectedEntries[#selectedEntries + 1] = item
            if item.id ~= nil then selectedByID[item.id] = true end
            total = total + quantity
        else
            skippedCount = skippedCount + 1
        end
    end

    if #children < 1 then
        return nil, "storage_full", {}, 0, skippedCount
    end

    local source = { children = children, quantity = total }
    function source:preview()
        local output = {}
        for index = 1, #self.children do
            local records, reason = self.children[index].source:preview()
            if not records then return nil, reason end
            for recordIndex = 1, #records do
                output[#output + 1] = records[recordIndex]
            end
        end
        return output
    end
    function source:remove(_, quantity)
        if quantity ~= self.quantity then return false, "quantity_mismatch" end
        local removed = { batches = {} }
        for index = 1, #self.children do
            local child = self.children[index]
            local ok, records = child.source:remove(nil, child.quantity)
            if not ok then
                self:restoreRemoved(removed)
                return false, records
            end
            removed.batches[#removed.batches + 1] = {
                source = child.source,
                records = records,
            }
            for recordIndex = 1, #records do
                removed[#removed + 1] = records[recordIndex]
            end
        end
        return true, removed
    end
    function source:restoreRemoved(removed)
        local ok = true
        for index = #(removed and removed.batches or {}), 1, -1 do
            local batch = removed.batches[index]
            if batch.source:restoreRemoved(batch.records) ~= true then
                ok = false
            end
        end
        return ok
    end
    return source, nil, selectedEntries, total, skippedCount
end

return Internal
