-- Server persistence wrapper delegating repeat/cooldown history to the single
-- PsychopatzCore.Conversation.RepeatHistory authority (preserving existing
-- `PNC_ConversationHistory` ModStorage compatibility with zero split systems).
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RepeatHistory = require "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local History = PNC.Conversation.History or {}
PNC.Conversation.History = History
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"
History.MODDATA_KEY = "PNC_ConversationHistory"
History.VERSION = 1
History.Registry = History.Registry or { version = History.VERSION, entries = {} }
History.Loaded = History.Loaded == true
History.Dirty = History.Dirty == true

function History.BuildKey(scope, characterUUID, npcID, subjectID)
    return RepeatHistory.BuildKey(scope, characterUUID, npcID, subjectID)
end

function History.Load()
    local raw = Reset.Read(History.MODDATA_KEY)
    local reason = Reset.Check(raw, History.VERSION, "version",
        function(value) return type(value.entries) == "table" end)
    local loadedEntries = (reason == nil and type(raw.entries) == "table") and raw.entries or {}
    RepeatHistory.SeedEntries(loadedEntries, false)
    History.Registry = {
        version = History.VERSION,
        entries = RepeatHistory.ExportPrunedEntries(),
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

function History.Save(_flush)
    History.EnsureLoaded()
    if not History.Dirty and not RepeatHistory.IsDirty() then return false, "not_dirty" end
    local pruned = RepeatHistory.ExportPrunedEntries()
    History.Registry = {
        version = History.VERSION,
        entries = pruned,
    }
    local written = Reset.Write(History.MODDATA_KEY, History.Registry)
    if not written then return false, "storage_unavailable" end
    History.Dirty = false
    RepeatHistory.ClearDirty()
    return true
end

function History.Get(subjectID, policy, context)
    History.EnsureLoaded()
    return RepeatHistory.Get(subjectID, policy, context)
end

function History.Check(subjectID, policy, context)
    History.EnsureLoaded()
    local ok, reason = RepeatHistory.Check(subjectID, policy, context)
    return ok, reason
end

function History.Commit(subjectID, policy, context, outcomeID)
    History.EnsureLoaded()
    local entry = RepeatHistory.Commit(subjectID, policy, context, outcomeID)
    History.Dirty = true
    return entry
end

function History.Clone()
    History.EnsureLoaded()
    return {
        version = History.VERSION,
        entries = RepeatHistory.ExportPrunedEntries(),
    }
end

if Events and Events.OnInitGlobalModData and not History.InitHookRegistered then
    Events.OnInitGlobalModData.Add(function() History.Load() end)
    History.InitHookRegistered = true
end
return History
