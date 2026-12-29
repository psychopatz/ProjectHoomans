-- Client-only semantic gift candidate selection.
-- Thin compatibility delegate over Core PsychopatzInventoryItemMatcher.Match
-- (zero duplicate player-inventory scanning or scoring; server remains authoritative).
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Selection = PNC.ConvoEngine.GiftSelection or {}
PNC.ConvoEngine.GiftSelection = Selection
Selection.VERSION = 2
Selection.MAX_ITEMS = Selection.MAX_ITEMS or 256
Selection.MAX_DEPTH = Selection.MAX_DEPTH or 4
Selection.MAX_TRANSFER_ITEMS = 32
Selection.Internal = Selection.Internal or {}

require "PNC/ConvoEngine/PNC_SemanticGiftSelection_Match"
require "PNC/ConvoEngine/PNC_SemanticGiftSelection_Scan"

local Internal = Selection.Internal

local function toMatcherScore(rawMin)
    local n = tonumber(rawMin)
    if not n then return 0.58 end
    return (n > 1.0) and (n / 100.0) or n
end

local function toMatcherMargin(rawMargin)
    local n = tonumber(rawMargin)
    if not n then return 0.08 end
    if n < 0 then return -1 end
    return (n > 1.0) and (n / 100.0) or n
end

function Selection.Find(player, offer, options)
    options = type(options) == "table" and options or {}
    if not player then return nil, "player_unavailable" end
    local query, quantity = Internal.RequestFor(offer)
    if query == "" then return nil, "gift_query_empty" end

    local isPeace = type(offer) == "table" and offer.isPeaceOffering == true
    local apologyTopic = type(offer) == "table" and offer.apologyTopic or nil
    local match = ItemMatcher.Match(player, query, {
        requestedQty = quantity,
        isPeaceOffering = isPeace,
        apologyTopic = apologyTopic,
        bypassCache = options.bypassCache ~= false,
        minScore = toMatcherScore(options.minimumScore),
        margin = toMatcherMargin(options.margin),
        filter = function(item, entry) return Internal.IsTransferAllowed(player, item, entry) end,
        enrich = Internal.EnrichGroupWithFacts,
    })

    if match.status == "not_found" then
        return nil, "gift_item_not_found", { query = query, requestedQuantity = quantity, availableQuantity = 0 }
    end
    if match.status == "ambiguous" then
        local c1 = match.candidates and match.candidates[1] or nil
        local c2 = match.candidates and match.candidates[2] or nil
        return nil, "gift_item_ambiguous", {
            query = query, requestedQuantity = quantity,
            isPeaceOffering = isPeace, apologyTopic = apologyTopic,
            chips = match.chips, candidates = match.candidates,
            bestType = c1 and c1.fullType or nil, secondType = c2 and c2.fullType or nil,
            bestScore = c1 and math.floor((c1.score or 0) * 100) or nil,
            secondScore = c2 and math.floor((c2.score or 0) * 100) or nil,
        }
    end

    local rawIDs = match.itemIDs or {}
    local limit = math.min(quantity, Selection.MAX_TRANSFER_ITEMS, #rawIDs)
    local itemIDs = {}
    for i = 1, limit do itemIDs[i] = tostring(rawIDs[i]) end
    if #itemIDs == 0 then return nil, "gift_item_not_found" end

    local topCand = match.candidates and match.candidates[1] or nil
    local secondCand = match.candidates and match.candidates[2] or nil
    return {
        status = "matched",
        stockStatus = match.stockStatus,
        query = query,
        requestedQuantity = quantity,
        quantity = #itemIDs,
        availableQuantity = match.availableQuantity or #rawIDs,
        shortfall = math.max(0, quantity - #itemIDs),
        itemIDs = itemIDs,
        fullType = match.fullType,
        displayName = match.displayName,
        fluidName = match.fluidName,
        facts = topCand and topCand.facts or nil,
        isRotten = match.isRotten == true,
        isTainted = match.isTainted == true,
        isPoison = match.isPoison == true,
        isBackfire = match.isBackfire == true,
        isPeaceOffering = isPeace,
        apologyTopic = apologyTopic,
        score = math.floor((match.score or 0) * 100),
        diagnostics = {
            groupCount = #(match.candidates or {}),
            secondScore = secondCand and math.floor((secondCand.score or 0) * 100) or nil,
        },
    }
end

return Selection
