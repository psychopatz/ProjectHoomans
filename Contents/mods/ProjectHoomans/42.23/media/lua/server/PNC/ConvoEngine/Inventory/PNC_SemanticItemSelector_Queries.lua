if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Selector = PNC.ConvoEngine.ItemSelector
local Internal = Selector.Internal

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

local function sortedItemIDs(items)
    local ids = {}
    for id in pairs(items or {}) do ids[#ids + 1] = tostring(id) end
    PC_Util.sort(ids, compareStringAsc)
    return ids
end

local function compareSortEntry2(left, right)
    if left.score ~= right.score then return left.score > right.score end
    local leftType = Internal.ItemType(left.item)
    local rightType = Internal.ItemType(right.item)
    if leftType ~= rightType then return leftType < rightType end
    return tostring(left.itemID) < tostring(right.itemID)
end

function Selector.Find(record, request, options)
    request = type(request) == "table" and request or {}
    options = type(options) == "table" and options or {}
    local inventory = options.inventory
    if not inventory and record and record.inventory then
        inventory = record.inventory
    end
    if not inventory and PNC.Inventory
        and type(PNC.Inventory.EnsureRecordInventory) == "function"
    then
        inventory = PNC.Inventory.EnsureRecordInventory(record, {
            reconcileWaterContainer = false,
        })
    end
    local items = inventory and inventory.items or nil
    if type(items) ~= "table" then return nil, "inventory_unavailable" end
    local ids = sortedItemIDs(items)
    local limit = math.max(1, math.floor(tonumber(options.maxItems)
        or Selector.MAX_ITEMS))
    local candidates = {}
    local classificationReason
    for index = 1, math.min(#ids, limit) do
        local itemID = ids[index]
        local item = items[itemID]
        if item and (options.includeLocked == true
            or item.interactionLocked ~= true)
        then
            -- Compact inventories use the map key as the canonical identity;
            -- `item.id` is an optional denormalized field. Keep selection
            -- read-only while passing the key through the matcher.
            local matched, reason, details = Selector.Matches(
                item, request, itemID
            )
            if matched then
                candidates[#candidates + 1] = {
                    item = item,
                    itemID = itemID,
                    details = details,
                    score = Internal.Score(
                        item, request, details, itemID
                    ),
                }
            elseif reason == "classification_unavailable"
                or reason == "classification_failed"
            then
                classificationReason = reason
            end
        end
    end
    if #candidates < 1 then
        return nil, classificationReason or "item_not_found"
    end
    PC_Util.sort(candidates, compareSortEntry2)
    local selected = candidates[1].item
    local available = math.max(1, math.floor(tonumber(selected.stack) or 1))
    local quantity = math.max(1, math.floor(tonumber(
        request.quantity or options.quantity) or 1))
    return {
        itemID = tostring(candidates[1].itemID),
        fullType = Internal.ItemType(selected),
        available = available,
        quantity = math.min(quantity, available),
        score = candidates[1].score,
        classification = candidates[1].details,
    }, "matched"
end

return Selector
