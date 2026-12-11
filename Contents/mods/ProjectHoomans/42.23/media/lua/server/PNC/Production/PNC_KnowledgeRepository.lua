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
Repository.SCHEMA_VERSION = Registry.SCHEMA_VERSION
Repository.Loaded = Repository.Loaded == true
Repository.Dirty = Repository.Dirty == true

local DOMAIN = WorldCatalog.DOMAINS.RECIPES

local function resetOnUnmount()
    Repository.Loaded = false
    Repository.Dirty = false
    Registry.Commands.Import(nil)
end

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
    else
        Registry.Commands.Import(nil)
    end
    Repository.Loaded = true
    Repository.Dirty = false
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
    StoreManager.pump(0)
    Repository.Dirty = false
    return true, "saved"
end

if StoreManager and type(StoreManager.registerUnmountCallback) == "function" then
    StoreManager.registerUnmountCallback("hoomans.recipe_knowledge", resetOnUnmount)
end

if Events and Events.OnInitGlobalModData and not Repository.LoadHookRegistered then
    Events.OnInitGlobalModData.Add(function() Repository.Load(true) end)
    Repository.LoadHookRegistered = true
end

return Repository
