-- Client-side inventory traversal for semantic gifts.
-- Delegates recursive bag scanning and B42 FluidContainer indexing to
-- PsychopatzCore.Inventory.ItemMatcher while retaining PH transfer guards
-- and MarketSenseAdapter facts enrichment.
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Selection = PNC.ConvoEngine.GiftSelection or {}
PNC.ConvoEngine.GiftSelection = Selection
local Internal = Selection.Internal or {}
Selection.Internal = Internal
Selection.MAX_ITEMS = Selection.MAX_ITEMS or 256
Selection.MAX_DEPTH = Selection.MAX_DEPTH or 4

local function safeCall(object, method, fallback, ...)
    if not object or type(object[method]) ~= "function" then
        return fallback
    end
    local ok, value = pcall(object[method], object, ...)
    if not ok or value == nil then return fallback end
    return value
end

local function addField(fields, value, kind, priority)
    value = tostring(value or "")
    if value == "" then return end
    fields[#fields + 1] = { value = value, kind = kind,
        priority = tonumber(priority) or 0 }
end

local function factsFor(fullType, item)
    local foundation = PNC.Gifts and PNC.Gifts.Foundation
    local adapter = foundation and foundation.MarketSenseAdapter
    if not adapter or type(adapter.BuildFacts) ~= "function" then return nil end
    local ok, facts = pcall(adapter.BuildFacts, fullType, item)
    return ok and type(facts) == "table" and facts or nil
end

local function fieldsFor(item, fullType, facts, fluidName)
    local fields = {}
    if type(fluidName) == "string" and fluidName ~= "" then
        addField(fields, fluidName, "fluid_name", 6)
    end
    addField(fields, safeCall(item, "getDisplayName", nil), "display_name", 3)
    addField(fields, safeCall(item, "getName", nil), "custom_name", 4)
    addField(fields, fullType, "full_type", 1)
    if type(facts) == "table" then
        addField(fields, facts.leaf, "leaf", 8)
        addField(fields, facts.subcategory, "subcategory", 7)
        addField(fields, facts.category, "category", 5)
        addField(fields, facts.primary, "primary", 4)
        for index = 1, #(facts.preferenceCandidates or {}) do
            local entry = facts.preferenceCandidates[index]
            addField(fields, entry and entry.value, entry and entry.type,
                entry and entry.priority or 0)
        end
        for index = 1, #(facts.marketSenseTags or {}) do
            addField(fields, facts.marketSenseTags[index], "tag", 3)
        end
    end
    return fields
end

local function blocked(item, player)
    local model = PNC.InventoryUIModel
    if model and type(model.GetPlayerItemTransferBlockReason) == "function" then
        local ok, reason = pcall(
            model.GetPlayerItemTransferBlockReason,
            item,
            player
        )
        if ok and reason ~= nil then return true end
    end
    return safeCall(item, "isFavorite", false) == true
        or safeCall(item, "isEquipped", false) == true
end

function Internal.ScanPlayer(player)
    if not player then return {} end
    local gifts = PNC.Gifts
    local groups = ItemMatcher.ListEligible(player, {
        bypassCache = true,
        filter = function(item, entry)
            if blocked(item, player) then return false end
            if gifts and type(gifts.IsValidItemType) == "function" then
                return gifts.IsValidItemType(entry.fullType, item) == true
            end
            return true
        end,
    })

    local output = {}
    local seen = {}
    for gIdx = 1, #groups do
        local g = groups[gIdx]
        local items = type(g.items) == "table" and g.items or {}
        for i = 1, #items do
            if #output >= Selection.MAX_ITEMS then break end
            local item = items[i]
            local id = tostring(safeCall(item, "getID", ""))
            if id ~= "" and not seen[id] then
                seen[id] = true
                local facts = factsFor(g.fullType, item)
                output[#output + 1] = {
                    item = item,
                    itemID = id,
                    fullType = g.fullType,
                    displayName = g.displayName,
                    fluidName = g.fluidName,
                    facts = facts,
                    fields = fieldsFor(item, g.fullType, facts, g.fluidName),
                    path = "core_matcher/" .. tostring(gIdx) .. "/" .. tostring(i),
                }
            end
        end
    end
    return output
end

return Selection
