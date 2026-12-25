-- Compact server-authoritative repeat/cooldown history.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local History = PNC.Conversation.History or {}
PNC.Conversation.History = History
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"
local MAX_HISTORY_ENTRIES = 2048
History.MODDATA_KEY = "PNC_ConversationHistory"
History.VERSION = 1
History.Registry = History.Registry or { version = History.VERSION, entries = {} }
History.Loaded = History.Loaded == true
History.Dirty = History.Dirty == true

local function copy(value)
    if type(value) ~= "table" then return value end
    local output = {}
    for key, child in pairs(value) do output[key] = copy(child) end
    return output
end

local function safe(value)
    value = tostring(value or "")
    value = string.gsub(value, "[^%w_.:@/-]", "_")
    return value
end

function History.BuildKey(scope, characterUUID, npcID, subjectID)
    scope = scope or "pair"
    if scope == "character" then
        return table.concat({ "character", safe(characterUUID), safe(subjectID) }, "|")
    end
    if scope == "npc" then
        return table.concat({ "npc", safe(npcID), safe(subjectID) }, "|")
    end
    if scope == "world" then
        return table.concat({ "world", safe(subjectID) }, "|")
    end
    return table.concat({
        "pair", safe(characterUUID), safe(npcID), safe(subjectID),
    }, "|")
end

function History.Load()
    local raw = Reset.Read(History.MODDATA_KEY)
    local reason = Reset.Check(raw, History.VERSION, "version",
        function(value) return type(value.entries) == "table" end)
    History.Registry = {
        version = History.VERSION,
        entries = reason == nil and copy(raw.entries) or {},
    }
    History.Loaded = true
    History.Dirty = reason ~= nil and reason ~= "empty_state"
    if History.Dirty then
        Reset.Mark(History, raw, History.VERSION, reason,
            "conversation_history", "version")
    end
    return true
end

function History.EnsureLoaded()
    if not History.Loaded then History.Load() end
    return true
end

local function compareStringAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.key) < tostring(b.key)
end

local function capHistoryEntries(entries)
    local out = copy(entries or {})
    local rows = {}
    for k, entry in pairs(out) do
        local ts = type(entry) == "table" and (tonumber(entry.lastUsedWorldHour) or 0) or 0
        rows[#rows + 1] = { key = k, at = ts }
    end
    if #rows > MAX_HISTORY_ENTRIES then
        PC_Util.sort(rows, compareStringAsc)
        for i = 1, #rows - MAX_HISTORY_ENTRIES do
            out[rows[i].key] = nil
        end
    end
    return out
end

function History.Save(_flush)
    History.EnsureLoaded()
    if not History.Dirty then return false, "not_dirty" end
    local written = Reset.Write(History.MODDATA_KEY, {
        version = History.VERSION,
        entries = capHistoryEntries(History.Registry.entries),
    })
    if not written then return false, "storage_unavailable" end
    History.Dirty = false
    return true
end

function History.Get(subjectID, policy, context)
    History.EnsureLoaded()
    context = type(context) == "table" and context or {}
    local key = History.BuildKey(
        policy and policy.scope,
        context.characterUUID,
        context.npcID,
        subjectID
    )
    local entry = History.Registry.entries[key]
    return entry and copy(entry) or nil, key
end

function History.Check(subjectID, policy, context)
    local entry = History.Get(subjectID, policy, context)
    return PNC.Conversation.Rules.CheckRepeat(
        policy,
        entry,
        context and context.worldAgeHours
    )
end

function History.Commit(subjectID, policy, context, outcomeID)
    History.EnsureLoaded()
    context = type(context) == "table" and context or {}
    local _, key = History.Get(subjectID, policy, context)
    local entry = History.Registry.entries[key] or { useCount = 0 }
    entry.useCount = math.max(0, tonumber(entry.useCount) or 0) + 1
    entry.lastUsedWorldHour = math.max(0, tonumber(context.worldAgeHours) or 0)
    entry.lastOutcomeID = outcomeID and tostring(outcomeID) or nil
    History.Registry.entries[key] = entry
    History.Dirty = true
    return copy(entry)
end

function History.Clone()
    History.EnsureLoaded()
    return copy(History.Registry)
end

if Events and Events.OnInitGlobalModData and not History.InitHookRegistered then
    Events.OnInitGlobalModData.Add(function() History.Load() end)
    History.InitHookRegistered = true
end
return History
