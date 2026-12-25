-- Server-authoritative sparse semantic interaction lifecycle persistence.
--
-- The shared lifecycle owns meaning, bounds and compaction.  This spoke owns
-- only the server store and its ModData boundary; clients and the worker do
-- not write this state.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Lifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle
    or require "PNC/ConvoEngine/Interaction/Lifecycle"
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"
local MAX_PERSISTED_PAIRS = 2048

local Persistence = PNC.Conversation.InteractionLifecyclePersistence
    or {}
PNC.Conversation.InteractionLifecyclePersistence = Persistence

Persistence.MODDATA_KEY = "PNC_InteractionLifecycle_V1"
Persistence.VERSION = Lifecycle.VERSION
Persistence.Store = Persistence.Store
    or Lifecycle.New({ authoritative = true })
Persistence.Loaded = Persistence.Loaded == true
Persistence.Dirty = Persistence.Dirty == true

local function copy(value)
    if PNC.Core and type(PNC.Core.DeepCopy) == "function" then
        return PNC.Core.DeepCopy(value)
    end
    return value
end

local function validSnapshot(value)
    return type(value) == "table"
        and value.schema == Lifecycle.SCHEMA
        and type(value.pairs) == "table"
        and type(value.sharedEvents) == "table"
end

function Persistence.Load(force)
    if Persistence.Loaded and force ~= true then
        return Persistence.Store
    end
    local raw = Reset.Read(Persistence.MODDATA_KEY)
    local reason = Reset.Check(raw, Persistence.VERSION, "schemaVersion",
        validSnapshot)
    Persistence.Store = Lifecycle.New({ authoritative = true })
    if reason == nil then
        local imported, importReason = Lifecycle.Import(
            Persistence.Store, raw
        )
        if imported ~= true then reason = importReason or "invalid_state" end
    end
    Persistence.Loaded = true
    Persistence.Dirty = reason ~= nil and reason ~= "empty_state"
    if reason ~= nil and reason ~= "empty_state" then
        Reset.Mark(
            Persistence,
            raw,
            Persistence.VERSION,
            reason,
            "interaction_lifecycle",
            "schemaVersion"
        )
    end
    return Persistence.Store
end

function Persistence.EnsureLoaded()
    if not Persistence.Loaded then Persistence.Load() end
    return Persistence.Store
end

function Persistence.MarkDirty()
    Persistence.Dirty = true
end

function Persistence.RegisterSharedEvent(event)
    local store = Persistence.EnsureLoaded()
    local eventID = event and (event.eventRef or event.eventID or event.id)
    local already = eventID and store.sharedEvents[tostring(eventID)]
    local value, reason = Lifecycle.RegisterSharedEvent(store, event)
    if value and not already then Persistence.MarkDirty() end
    return value, reason
end

function Persistence.Apply(envelope, options)
    local store = Persistence.EnsureLoaded()
    local result, reason = Lifecycle.Apply(store, envelope, options)
    if result and (result.persisted or result.reason == "trivial_resolved") then
        Persistence.MarkDirty()
    end
    return result, reason
end

function Persistence.RecordNPCSpeech(spec)
    local store = Persistence.EnsureLoaded()
    local result, reason = Lifecycle.RecordNPCSpeech(store, spec)
    if result and result.persisted then Persistence.MarkDirty() end
    return result, reason
end

function Persistence.Close(playerUUID, npcID, options)
    local store = Persistence.EnsureLoaded()
    local result, reason = Lifecycle.Close(store, playerUUID, npcID, options)
    if result and result.reason ~= "no_thread" then
        Persistence.MarkDirty()
    end
    return result, reason
end

function Persistence.Resume(playerUUID, npcID, options)
    local store = Persistence.EnsureLoaded()
    local result, reason = Lifecycle.Resume(
        store, playerUUID, npcID, options
    )
    if result and result.persisted then Persistence.MarkDirty() end
    return result, reason
end

function Persistence.Compact(playerUUID, npcID, options)
    local store = Persistence.EnsureLoaded()
    local result, reason = Lifecycle.Compact(store, playerUUID, npcID, options)
    if result and result.reason ~= "no_thread" then
        Persistence.MarkDirty()
    end
    return result, reason
end

function Persistence.Project(playerUUID, npcID)
    return Lifecycle.Project(
        Persistence.EnsureLoaded(), playerUUID, npcID
    )
end

function Persistence.Metrics()
    return Lifecycle.Metrics(Persistence.EnsureLoaded())
end

local function compareStringAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.key) < tostring(b.key)
end

local function compactLifecyclePayload(exported)
    if type(exported) ~= "table" or type(exported.pairs) ~= "table" then return exported end
    local reg = PNC.Registry
    local cp = PNC.Persistence and PNC.Persistence.CoreProvider
    local rows = {}
    for pairKey, pair in pairs(exported.pairs) do
        local npcID = type(pair) == "table" and tostring(pair.npcID or "") or ""
        local dead = npcID ~= "" and (
            (reg and reg.Data and reg.Data[npcID] and reg.Data[npcID].alive == false)
            or (reg and reg.DeathMarkers and reg.DeathMarkers[npcID] ~= nil)
            or (cp and type(cp.IsRetiredCoreActor) == "function"
                and cp.IsRetiredCoreActor(npcID, PsychopatzCore))
        )
        if dead then
            exported.pairs[pairKey] = nil
        else
            local ts = type(pair) == "table"
                and (tonumber(pair.updatedAt) or tonumber(pair.lastInteractionAt) or 0) or 0
            rows[#rows + 1] = { key = pairKey, at = ts }
        end
    end
    if #rows > MAX_PERSISTED_PAIRS then
        PC_Util.sort(rows, compareStringAsc)
        for i = 1, #rows - MAX_PERSISTED_PAIRS do
            exported.pairs[rows[i].key] = nil
        end
    end
    return exported
end

function Persistence.Save(_flush)
    Persistence.EnsureLoaded()
    if not Persistence.Dirty then return false, "not_dirty" end
    local written = Reset.Write(
        Persistence.MODDATA_KEY,
        compactLifecyclePayload(copy(Lifecycle.Export(Persistence.Store)))
    )
    if not written then return false, "storage_unavailable" end
    Persistence.Dirty = false
    return true, "saved"
end

if Events and Events.OnInitGlobalModData
    and not Persistence.InitHookRegistered
then
    Events.OnInitGlobalModData.Add(function() Persistence.Load(true) end)
    Persistence.InitHookRegistered = true
end

return Persistence
