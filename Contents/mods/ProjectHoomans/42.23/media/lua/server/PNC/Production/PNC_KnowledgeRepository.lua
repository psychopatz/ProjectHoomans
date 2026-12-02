if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.KnowledgeRepository = PNC.KnowledgeRepository or {}

local Repository = PNC.KnowledgeRepository
local Registry = PNC.RecipeKnowledgeRegistry
local Storage = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
Repository.MODDATA_KEY = "PNC_RecipeKnowledge_V1"
Repository.SCHEMA_VERSION = Registry.SCHEMA_VERSION
Repository.Loaded = Repository.Loaded == true
Repository.Dirty = Repository.Dirty == true

local DOMAIN = WorldCatalog.DOMAINS.RECIPES

function Repository.Load(force)
    if Repository.Loaded and force ~= true then return Registry.State end
    if Storage.IsAvailable() then
        StoreManager.ensureWorldMounted()
    end
    local snap = WorldCatalog.exportDomainSnapshot(DOMAIN)
    local hasCatalogEntries = false
    if type(snap) == "table" and type(snap.types) == "table" then
        for _ in pairs(snap.types) do hasCatalogEntries = true; break end
    end
    if hasCatalogEntries then
        Registry.Commands.Import({
            schemaVersion = Repository.SCHEMA_VERSION,
            revision = snap.revision,
            nextId = snap.nextId,
            idToKey = snap.types,
        })
        Repository.Loaded = true
        Repository.Dirty = false
        return Registry.State
    end
    local raw = Storage.Read(Repository.MODDATA_KEY)
    local reason = Storage.Check(raw, Repository.SCHEMA_VERSION)
    Registry.Commands.Import(reason == nil and raw or nil)
    if reason == nil then
        WorldCatalog.loadDomainSnapshot(DOMAIN, {
            revision = Registry.State.revision,
            nextId = Registry.State.nextId,
            types = Registry.State.idToKey,
        })
    end
    Repository.Loaded = true
    Repository.Dirty = reason ~= nil and reason ~= "empty_state"
    if Repository.Dirty then
        Storage.Mark(Repository, raw, Repository.SCHEMA_VERSION, reason,
            "recipe_knowledge")
    end
    return Registry.State
end

function Repository.GetOrCreateId(key)
    Repository.Load()
    local existing = Registry.Queries.GetId(key)
    if existing then return existing, false end
    local id = WorldCatalog.getId(DOMAIN, tostring(key or ""), true)
    if not id then return nil, "RECIPE_KEY_REQUIRED" end
    Registry.State.idToKey[id] = tostring(key)
    Registry.KeyToId[tostring(key)] = id
    if id >= Registry.State.nextId then Registry.State.nextId = id + 1 end
    Registry.State.revision = Registry.State.revision + 1
    Repository.Dirty = true
    return id, true
end

function Repository.Save()
    Repository.Load()
    if not Repository.Dirty then return false, "not_dirty" end
    if not Storage.IsAvailable() then return false, "storage_unavailable" end
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr or "storage_unavailable" end
    local payload = Registry.Queries.Export()
    WorldCatalog.loadDomainSnapshot(DOMAIN, {
        revision = payload.revision,
        nextId = payload.nextId,
        types = payload.idToKey,
    })
    local written = Storage.Write(Repository.MODDATA_KEY, payload)
    if not written then return false, "storage_unavailable" end
    Storage.FlushAll()
    Repository.Dirty = false
    return true, "saved"
end

if Events and Events.OnInitGlobalModData and not Repository.LoadHookRegistered then
    Events.OnInitGlobalModData.Add(function() Repository.Load(true) end)
    Repository.LoadHookRegistered = true
end

return Repository
