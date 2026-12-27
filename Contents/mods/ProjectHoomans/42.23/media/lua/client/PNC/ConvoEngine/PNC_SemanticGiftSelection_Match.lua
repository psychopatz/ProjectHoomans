-- Client-side bounded query parsing and candidate scoring for gifts.
-- Delegates Levenshtein distance to PsychopatzCore.Inventory.ItemMatcher.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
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

local function tokens(value)
    local output = {}
    for token in string.gmatch(normalize(value), "%w+") do
        output[#output + 1] = token
    end
    return output
end

local function editDistance(first, second)
    return ItemMatcher.EditDistance(first, second, 3)
end

local function fieldScore(query, field)
    query = normalize(query)
    field = normalize(field)
    if query == "" or field == "" then return 0 end
    if query == field then return 110 end
    if string.find(" " .. field .. " ", " " .. query .. " ", 1, true) then
        return 94
    end
    if string.find(field, query, 1, true) then return 78 end
    local wanted = tokens(query)
    local available = tokens(field)
    local matched = 0
    local bestDistance = 99
    local wantedIndex
    local availableIndex
    for wantedIndex = 1, #wanted do
        for availableIndex = 1, #available do
            if wanted[wantedIndex] == available[availableIndex] then
                matched = matched + 1
                bestDistance = 0
                break
            end
            if #wanted[wantedIndex] >= 4 and #available[availableIndex] >= 4 then
                bestDistance = math.min(bestDistance, editDistance(
                    wanted[wantedIndex], available[availableIndex]))
            end
        end
    end
    if matched == #wanted and matched > 0 then return 84 end
    if matched > 0 then return 52 + matched * 8 end
    if bestDistance <= 2 then return 66 - bestDistance * 10 end
    return 0
end

local function requestFor(offer)
    local object = offer and offer.object or nil
    local query = offer and offer.query or nil
    if query == nil and type(object) == "table" then
        query = object.text or object.value or object.category
            or object.concept
    end
    query = tostring(query or "")
    local quantity = tonumber(offer and offer.quantity)
    local countText, remainder = string.match(query, "^%s*(%d+)%s+(.+)$")
    if countText then
        quantity = tonumber(countText)
        query = remainder
    end
    quantity = math.max(1, math.min(999, math.floor(quantity or 1)))
    return normalize(query), quantity
end

local function scoreCandidate(candidate, query)
    local best = 0
    local bestField
    for index = 1, #(candidate.fields or {}) do
        local field = candidate.fields[index]
        local score = fieldScore(query, field.value)
            + (tonumber(field.priority) or 0)
        if score > best then
            best = score
            bestField = field
        end
    end
    candidate.score = best
    candidate.matchField = bestField and bestField.kind or nil
    return best
end

local function _compareSort1(first, second)
    if first.score == second.score then
        return tostring(first.fullType) < tostring(second.fullType)
    end
    return first.score > second.score
end

local function grouped(candidates)
    local groups = {}
    local order = {}
    for index = 1, #candidates do
        local candidate = candidates[index]
        local key = candidate.fullType
        local group = groups[key]
        if not group then
            group = { fullType = key, itemIDs = {}, score = candidate.score,
                matchField = candidate.matchField,
                displayName = candidate.displayName,
                facts = candidate.facts }
            groups[key] = group
            order[#order + 1] = group
        end
        group.itemIDs[#group.itemIDs + 1] = candidate.itemID
        if candidate.score > group.score then
            group.score = candidate.score
            group.matchField = candidate.matchField
            group.displayName = candidate.displayName
            group.facts = candidate.facts
        end
    end
    PC_Util.sort(order, _compareSort1)
    return order
end

Internal.RequestFor = requestFor
Internal.ScoreCandidate = scoreCandidate
Internal.Grouped = grouped
return Selection
