-- Client-side ProjectHoomans transfer-guard & MarketSense enrichment hooks for
-- Core PsychopatzInventoryItemMatcher (zero duplicate player inventory scanning).
-- Kahlua2-safe Lua 5.1; <= 90 LOC.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Selection = PNC.ConvoEngine.GiftSelection or {}
PNC.ConvoEngine.GiftSelection = Selection
local Internal = Selection.Internal or {}
Selection.Internal = Internal

local function safeCall(object, method, fallback, ...)
    if not object or type(object[method]) ~= "function" then return fallback end
    local ok, value = pcall(object[method], object, ...)
    if not ok or value == nil then return fallback end
    return value
end

local function normalize(value)
    value = string.lower(tostring(value or ""))
    value = string.gsub(value, "[%p]+", " ")
    value = string.gsub(value, "%s+", " ")
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function factsFor(fullType, item)
    local foundation = PNC.Gifts and PNC.Gifts.Foundation
    local adapter = foundation and foundation.MarketSenseAdapter
    if not adapter or type(adapter.BuildFacts) ~= "function" then return nil end
    local ok, facts = pcall(adapter.BuildFacts, fullType, item)
    return ok and type(facts) == "table" and facts or nil
end

local function pushField(list, val, weight)
    local n = normalize(val)
    if n ~= "" then list[#list + 1] = { text = n, weight = weight } end
end

function Internal.IsTransferAllowed(player, item, entry)
    local model = PNC.InventoryUIModel
    if model and type(model.GetPlayerItemTransferBlockReason) == "function" then
        local ok, reason = pcall(model.GetPlayerItemTransferBlockReason, item, player)
        if ok and reason ~= nil then return false end
    end
    if safeCall(item, "isFavorite", false) == true or safeCall(item, "isEquipped", false) == true then
        return false
    end
    local gifts = PNC.Gifts
    if gifts and type(gifts.IsValidItemType) == "function" then
        return gifts.IsValidItemType(entry.fullType, item) == true
    end
    return true
end

function Internal.EnrichGroupWithFacts(group, item)
    local facts = factsFor(group.fullType, item)
    if type(facts) ~= "table" then return end
    group.facts = facts
    group.extraNormFields = group.extraNormFields or {}
    pushField(group.extraNormFields, facts.leaf, 0.90)
    pushField(group.extraNormFields, facts.subcategory, 0.88)
    pushField(group.extraNormFields, facts.category, 0.82)
    pushField(group.extraNormFields, facts.primary, 0.78)
    for i = 1, #(facts.preferenceCandidates or {}) do
        local c = facts.preferenceCandidates[i]
        if type(c) == "table" then pushField(group.extraNormFields, c.value, 0.84) end
    end
    for i = 1, #(facts.marketSenseTags or {}) do
        pushField(group.extraNormFields, facts.marketSenseTags[i], 0.80)
    end
end

return Selection
