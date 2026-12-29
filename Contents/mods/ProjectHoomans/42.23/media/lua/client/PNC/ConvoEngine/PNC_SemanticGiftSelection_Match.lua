-- Client-side query parsing delegate for ProjectHoomans semantic gifts.
-- Delegates quantity/unit/singularization parsing to PsychopatzSemanticQuantity.
-- Kahlua2-safe Lua 5.1; <= 65 LOC.
local Quantity = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Selection = PNC.ConvoEngine.GiftSelection or {}
PNC.ConvoEngine.GiftSelection = Selection
local Internal = Selection.Internal or {}
Selection.Internal = Internal

local function normalize(value)
    value = string.lower(tostring(value or ""))
    value = string.gsub(value, "[^%w]+", " ")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

function Internal.RequestFor(offer)
    local object = offer and offer.object or nil
    local rawQuery = offer and offer.query or nil
    if rawQuery == nil and type(object) == "table" then
        rawQuery = object.rawText or object.text or object.value or object.category or object.concept
    end
    rawQuery = tostring(rawQuery or "")
    local parsed = Quantity.Parse(rawQuery)
    local quantity = tonumber(offer and (offer.requestedQty or offer.quantity))
        or tonumber(type(object) == "table" and object.quantity)
        or parsed.numeric
        or 1
    quantity = math.max(1, math.min(999, math.floor(quantity)))
    local queryText = (parsed.singular ~= "" and parsed.singular)
        or (parsed.item ~= "" and parsed.item)
        or rawQuery
    return normalize(queryText), quantity, parsed
end

return Selection
