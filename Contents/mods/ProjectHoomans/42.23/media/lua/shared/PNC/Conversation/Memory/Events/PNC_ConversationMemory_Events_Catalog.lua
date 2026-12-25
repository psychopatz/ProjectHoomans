-- Definitions provide stable event metadata; unregistered social event types
-- receive bounded deterministic fallback codes.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Memory = PNC.Conversation.Memory
local Events = Memory.Events
local Data = Memory._registry
local Internal = Events.Internal
local normalizeEventID = Internal.NormalizeEventID
local stableCode = Internal.StableCode
local positiveInteger = Internal.PositiveInteger
local MAX_DYNAMIC_TYPES = 128

local function normalizedSources(definition, id)
    local input = definition.sourceTypes or definition.sourceType
    local output = {}
    local seen = {}
    local index
    if type(input) == "string" then
        input = { input }
    elseif type(input) ~= "table" then
        input = { id }
    end
    for index = 1, math.min(#input, 16) do
        local source = normalizeEventID(tostring(input[index] or ""))
        if source and not seen[source] then
            seen[source] = true
            output[#output + 1] = source
        end
    end
    return #output > 0 and output or nil
end

function Events.RegisterType(definition)
    local id
    local code
    local sources
    local salience
    local gossipEvent
    local old
    local collision
    local index
    local entry
    if type(definition) ~= "table" then
        return false, "event_definition_required"
    end
    id = normalizeEventID(definition.id)
    if not id then return false, "invalid_event_id" end
    if definition.code ~= nil then
        code = positiveInteger(definition.code, Events.MAX_EVENT_CODE)
        if not code then return false, "invalid_event_code" end
    else
        code = stableCode(id)
    end
    if not code then return false, "invalid_event_code" end
    sources = normalizedSources(definition, id)
    if not sources then return false, "event_source_required" end
    old = Data.eventByID[id]
    if old then
        if old.code == code then return true, old end
        return false, "duplicate_event_id"
    end
    collision = Data.eventByCode[code]
    if collision and collision.id ~= id then
        return false, "duplicate_event_code"
    end
    for index = 1, #sources do
        old = Data.eventBySource[sources[index]]
        if old and old.id ~= id and old.dynamic ~= true then
            return false, "duplicate_event_source"
        end
    end
    salience = math.max(
        0,
        math.min(255, math.floor(tonumber(definition.salience) or 0))
    )
    gossipEvent = normalizeEventID(definition.gossipEvent)
    entry = {
        id = id,
        code = code,
        sourceTypes = sources,
        salience = salience,
        longTerm = definition.longTerm == true,
        gossipEvent = gossipEvent,
        semantic = type(definition.semantic) == "table" and definition.semantic or nil,
    }
    Data.eventByID[id] = entry
    Data.eventByCode[code] = entry
    Data.eventSourceByCode[code] = id
    for index = 1, #sources do
        local source = sources[index]
        local alias = stableCode(source)
        Data.eventBySource[source] = entry
        if alias then
            old = Data.eventByCode[alias]
            collision = Data.eventSourceByCode[alias]
            if (not old or old.id == id)
                and (not collision or collision == source or collision == id)
            then
                Data.eventByCode[alias] = entry
                Data.eventSourceByCode[alias] = source
            end
        end
    end
    return true, entry
end

local function resolveEventType(sourceType)
    local id = normalizeEventID(sourceType)
    local entry
    local code
    local owner
    if not id then return nil, "invalid_event_source" end
    entry = Data.eventBySource[id]
    if entry then return entry end
    entry = Data.dynamicEventBySource[id]
    if entry then return entry end
    if Data.dynamicEventCount >= MAX_DYNAMIC_TYPES then
        return nil, "event_type_limit"
    end
    code = stableCode(id)
    if not code then return nil, "event_code_unavailable" end
    owner = Data.eventSourceByCode[code]
    if owner and owner ~= id then
        return nil, "event_code_collision"
    end
    entry = {
        id = id,
        code = code,
        sourceTypes = { id },
        salience = 0,
        longTerm = false,
        dynamic = true,
    }
    Data.dynamicEventBySource[id] = entry
    Data.eventSourceByCode[code] = id
    Data.dynamicEventCount = Data.dynamicEventCount + 1
    return entry
end

function Events.GetType(idOrCode)
    local code
    local id
    if type(idOrCode) == "number" then
        code = positiveInteger(idOrCode, Events.MAX_EVENT_CODE)
        return code and Data.eventByCode[code] or nil
    end
    id = normalizeEventID(tostring(idOrCode or ""))
    return id and Data.eventByID[id] or nil
end

Internal.ResolveEventType = resolveEventType

function Events.RegisterSocialType(eventID)
    local definitions = require "PNC/Core/Relationships/PNC_SocialEventDefinitions"
    local definition = definitions[eventID]
    local metadata = definition and definition.semantic
    if type(metadata) ~= "table" or metadata.retain == nil then
        return false, "social_semantic_policy_missing"
    end
    if metadata.retain == false then return true, "retention_disabled" end
    local source = definition.targetMemory.type
    local ok, entry = Events.RegisterType({
        id = source, code = metadata.code, sourceTypes = { source },
        salience = metadata.retentionSalience, longTerm = metadata.longTerm,
        gossipEvent = metadata.gossipEvent,
    })
    if ok and type(entry) == "table" then entry.semantic = metadata end
    return ok, entry
end

-- Stable sorted registration also preserves deterministic hash collision
-- handling. Explicit codes 1101..1104 and existing hashed aliases are retained.
local socialDefinitions = require "PNC/Core/Relationships/PNC_SocialEventDefinitions"
local socialIDs = {}
for id in pairs(socialDefinitions) do socialIDs[#socialIDs + 1] = id end
local function _sortCmp1(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

PC_Util.sort(socialIDs, _sortCmp1)
for _, id in ipairs(socialIDs) do
    Events.RegisterSocialType(id)
    local memory = socialDefinitions[id].actorMemory
    if memory and memory.semantic and memory.semantic.retain then
        Events.RegisterType({ id = memory.type, salience = memory.semantic.retentionSalience,
            semantic = memory.semantic, longTerm = memory.semantic.longTerm })
    end
end
local Relations = require "PNC/ConvoEngine/Interaction/Relations"
for _, spec in ipairs(Relations.CompactTypes()) do Events.RegisterType(spec) end

return true
