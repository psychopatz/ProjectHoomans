-- Gossip catalog registering Project Hoomans templates into PsychopatzCore.Gossip (E7A).
-- Core owns the single authoritative gossip registry; PH validates codes/args and
-- forwards all 18 GossipTemplates/** directly into PsychopatzCore.Gossip.
-- Kahlua2-safe Lua 5.1; <= 135 LOC.
local CoreGossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Memory = PNC.Conversation.Memory
local Data = Memory._registry
local SENTIMENTS = { positive = true, negative = true, neutral = true, mixed = true }
local CLASSES = { colonist = true, neutral = true, hostile = true }

local function normalizeStringList(raw, allowed, limit)
    if raw == nil then return nil end
    if type(raw) ~= "table" then return nil, "string_list_required" end
    local values, seen = {}, {}
    for i = 1, math.min(#raw, limit) do
        local value = string.lower(tostring(raw[i] or ""))
        if value == "any" then return nil end
        if value ~= "" and allowed and not allowed[value] then
            return nil, "invalid_list_value:" .. value
        end
        if value ~= "" and not seen[value] then
            seen[value] = true
            values[#values + 1] = value
        end
    end
    return #values > 0 and values or nil
end

function Memory.RegisterGossipTemplate(definition)
    if type(definition) ~= "table" then return false, "gossip_definition_required" end
    local id = tostring(definition.id or "")
    local numericCode = tonumber(definition.code)
    local code = math.floor(numericCode or 0)
    local event = string.lower(tostring(definition.event or ""))
    local sentiment = string.lower(tostring(definition.sentiment or ""))
    local tone = string.lower(tostring(definition.tone or ""))
    local textKey = type(definition.textKey) == "string" and definition.textKey or ""
    if id == "" or not numericCode or code ~= numericCode
        or code < 1 or code > 65535 or event == ""
        or tone == "" or not SENTIMENTS[sentiment] or textKey == ""
    then
        return false, "invalid_gossip_identity"
    end
    if Data.gossipByID[id] or Data.gossipByCode[code] then
        return false, "duplicate_gossip_id_or_code"
    end
    local speakerClasses, reason = normalizeStringList(definition.speakerClasses, CLASSES, 3)
    if reason then return false, reason end
    local arguments
    arguments, reason = normalizeStringList(definition.arguments or {}, nil, 8)
    if reason then return false, "invalid_gossip_arguments" end
    arguments = arguments or {}
    local textSource
    textSource, reason = Memory.NormalizeTextSource(definition.textSource, Memory.GOSSIP_SOURCE)
    if not textSource then return false, reason end

    local weight = math.max(1, math.min(10000, math.floor(tonumber(definition.weight) or 1)))
    local okCore, entryOrErr = CoreGossip.RegisterTemplate({
        id = id, code = code, event = event, topic = event,
        mod = "ProjectHoomans", sentiment = sentiment, tone = tone,
        speakerClasses = speakerClasses, arguments = arguments,
        textSource = textSource, textKey = textKey, weight = weight,
    }, { override = true })
    if not okCore then return false, entryOrErr end

    Data.gossipByID[id] = entryOrErr
    Data.gossipByCode[code] = entryOrErr
    Data.gossipList[#Data.gossipList + 1] = entryOrErr
    local eventEntries = Data.gossipByEvent[event]
    if not eventEntries then eventEntries = {}; Data.gossipByEvent[event] = eventEntries end
    eventEntries[#eventEntries + 1] = entryOrErr
    Memory.RegisterTextKey(textSource, textKey)
    return true, entryOrErr
end

function Memory.GetGossipTemplate(idOrCode)
    if type(idOrCode) == "number" then
        local c = math.floor(idOrCode)
        return Data.gossipByCode[c] or CoreGossip.GetTemplate(c)
    end
    local key = tostring(idOrCode or "")
    return Data.gossipByID[key] or CoreGossip.GetTemplate(key)
end

function Memory.GetGossipTemplateByCode(code)
    local c = math.floor(tonumber(code) or 0)
    return Data.gossipByCode[c] or CoreGossip.GetTemplate(c)
end

return Memory
