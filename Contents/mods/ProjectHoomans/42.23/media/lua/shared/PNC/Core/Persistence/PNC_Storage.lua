-- Unified ModStorage binary shard facade for Project Hoomans.
-- Routes all persistence through PsychopatzCore's StoreManager under
-- worlds/<worldUuid>/hoomans/ (world) or local/hoomans/ (client-local).

PNC = PNC or {}
PNC.Persistence = PNC.Persistence or {}

local Storage = PNC.Storage or {}
PNC.Storage = Storage
PNC.Persistence.Storage = Storage

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

-- { storeId, baseName, scope, priority }
local STORE_MAP = {
    PNC_Settlements_V1 = { "hoomans.settlements", "settlements", "world", 50 },
    PNC_ColonyStorage_v1 = { "hoomans.colony_storage", "colony_storage", "world", 51 },
    PNC_WorkOrders_V1 = { "hoomans.work_orders", "work_orders", "world", 52 },
    PNC_MedicalCare_V1 = { "hoomans.medical_care", "medical_care", "world", 53 },
    PNC_FishingWorld_V1 = { "hoomans.fishing", "fishing", "world", 54 },
    PNC_LumberWorld_V1 = { "hoomans.lumber", "lumber", "world", 55 },
    PNC_Research_V1 = { "hoomans.research", "research", "world", 56 },
    PNC_QuestInstances_V1 = { "hoomans.quests", "quests", "world", 57 },
    PNC_ScavengePolicy = { "hoomans.scavenge_policy", "scavenge_policy", "world", 58 },
    PNC_PlayerOwnedNeeds_V1 = { "hoomans.needs", "needs", "world", 59 },
    PNC_NPCKnowledge = { "hoomans.npc_knowledge", "npc_knowledge", "world", 60 },
    PNC_PlayerCharacters = { "hoomans.player_characters", "player_characters", "world", 61 },
    PNC_SurvivorWorldExtensions_v1 = { "hoomans.survivor_world_ext", "survivor_world_ext", "world", 62 },
    PNC_InteractionLifecycle_V1 = { "hoomans.interaction_lifecycle", "interaction_lifecycle", "world", 63 },
    PNC_ConversationHistory = { "hoomans.conversation_history", "conversation_history", "world", 64 },
    PNC_ProjectALifeRelations = { "hoomans.project_alife_relations", "project_alife_relations", "world", 65 },
    PNC_HuskLedger = { "hoomans.husk_ledger", "husk_ledger", "world", 66 },
    PNC_RecipeKnowledge_V1 = { "hoomans.recipe_knowledge", "recipe_knowledge", "world", 67 },
    PNC_ConversationMemorySync = { "hoomans.pbrainz_convo_outbox", "pbrainz/convo_outbox", "local", 80 },
    PNC_PBrainZMemory = { "hoomans.pbrainz_memory_outbox", "pbrainz/memory_outbox", "local", 81 },
}

local function sanitizeSlug(key)
    local slug = string.gsub(string.lower(tostring(key or "custom")), "[^%w_%-]", "_")
    return slug ~= "" and slug or "custom"
end

local function ensureStore(key, opts)
    opts = type(opts) == "table" and opts or {}
    local spec = STORE_MAP[tostring(key or "")]
    local storeId, baseName, scope, priority
    if spec then
        storeId, baseName, scope, priority = spec[1], spec[2], opts.scope or spec[3], spec[4]
    else
        local slug = sanitizeSlug(key)
        storeId, baseName, scope, priority = "hoomans.custom_" .. slug, opts.baseName or slug, opts.scope or "world", 90
    end
    local desc = StoreManager.getStore(storeId)
    if not desc then
        StoreManager.registerStore({
            storeId = storeId,
            namespace = "hoomans",
            scope = scope,
            baseName = baseName,
            schemaVersion = 1,
            clientLocal = opts.clientLocal == true or scope == "local",
            priority = priority,
        })
        desc = StoreManager.getStore(storeId)
    end
    return desc
end

local function empty(value)
    if type(value) ~= "table" then return true end
    for _, _ in pairs(value) do return false end
    return true
end

local function versionOf(raw, field)
    return type(raw) == "table" and tonumber(raw[field or "schemaVersion"]) or nil
end

function Storage.IsAvailable() return Backend.isAvailable() end
function Storage.IsEmpty(value) return empty(value) end
function Storage.ResolveDescriptor(key, opts) return ensureStore(key, opts) end

local function _sortByStoreId(a, b) return a.storeId < b.storeId end
local SKIP_UNCHANGED_OPTS = { skipIfUnchanged = true }

function Storage.ListKnownStores()
    local list = {}
    for key, spec in pairs(STORE_MAP) do
        list[#list + 1] = { key = key, storeId = spec[1], baseName = spec[2], scope = spec[3] }
    end
    table.sort(list, _sortByStoreId)
    return list
end

function Storage.Read(key, opts)
    if not Backend.isAvailable() then return nil, "storage_unavailable" end
    local desc = ensureStore(key, opts)
    if not desc then return nil, "invalid_store" end
    if desc.scope == "world" then
        local uuid, mErr = StoreManager.ensureWorldMounted()
        if not uuid then return nil, mErr end
    end
    local data, status = StoreManager.loadShard(desc.storeId, nil, nil, function(r)
        return r:readValue()
    end)
    if status == "missing" then return nil, "missing" end
    if data == nil then
        return { __storageCorrupt = true, __status = tostring(status or "corrupt_reset") }, status
    end
    return data, status
end

function Storage.Write(key, payload, opts)
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    local desc = ensureStore(key, opts)
    if not desc then return false, "invalid_store" end
    if desc.scope == "world" then
        local uuid, mErr = StoreManager.ensureWorldMounted()
        if not uuid then return false, mErr end
    end
    local ok, err = StoreManager.commitShard(desc.storeId, nil, nil, function(w)
        local sec = w:beginSection(1, 0)
        sec:writeValue(payload or {})
    end, SKIP_UNCHANGED_OPTS)
    if not ok then return false, tostring(err or "write_failed") end
    return true, "written"
end

function Storage.FlushAll()
    if not Backend.isAvailable() then return 0 end
    return StoreManager.flushAll()
end

function Storage.Check(raw, expectedVersion, field, validator)
    if raw == nil then return "empty_state" end
    if type(raw) == "table" and raw.__storageCorrupt == true then
        return raw.__status == "schema_version_mismatch" and "version_mismatch" or "invalid_state"
    end
    if type(raw) == "table" and empty(raw) then return "empty_state" end
    if type(raw) ~= "table" then return "invalid_state" end
    if versionOf(raw, field) ~= tonumber(expectedVersion) then return "version_mismatch" end
    if validator and validator(raw) ~= true then return "invalid_state" end
    return nil
end

function Storage.Info(raw, expectedVersion, reason, owner, field)
    local core = PNC.Core
    return {
        owner = tostring(owner or "unknown"),
        reason = tostring(reason or "invalid_state"),
        fromVersion = versionOf(raw, field),
        toVersion = tonumber(expectedVersion),
        at = core and type(core.Now) == "function" and core.Now() or 0,
    }
end

function Storage.Mark(store, raw, expectedVersion, reason, owner, field)
    if not store then return end
    store.LastReset = Storage.Info(raw, expectedVersion, reason, owner, field)
    store.Dirty = true
    local core = PNC.Core
    if core and type(core.LogWarn) == "function" then
        core.LogWarn("PNC persistence reset owner=" .. tostring(store.LastReset.owner)
            .. " reason=" .. tostring(store.LastReset.reason)
            .. " from=" .. tostring(store.LastReset.fromVersion)
            .. " to=" .. tostring(store.LastReset.toVersion))
    end
end

return Storage
