-- End-to-end smoke test for Project Hoomans unified ModStorage persistence:
-- 1) 16-bucket hot/cold NPC shard save/reload + deathMarkers cap (128)
-- 2) PNC_QuestRepository coordinated save/reload via PersistenceCoordinator
-- 3) PNC_HuskLedger dirty-only save (zero churn on idle 1s pump) + reload
-- 4) PNC_KnowledgeRepository delegation to Core WorldCatalog.DOMAINS.RECIPES
-- 5) PNC_PBrainZ_Outbox client-local binary shard persistence
-- 6) PNC_SemanticTelemetryStorage 256-file cap pruning
-- 7) Zero ModData keys created by any Hoomans store

local Test = dofile("tests/support/test.lua")
Test.addPackagePaths()

local modDataTouches = {}
ModData = {
    getOrCreate = function(k)
        modDataTouches[k] = (modDataTouches[k] or 0) + 1
        return {}
    end,
    get = function(k)
        modDataTouches[k] = (modDataTouches[k] or 0) + 1
        return nil
    end,
    exists = function() return false end,
    remove = function(k) modDataTouches[k] = (modDataTouches[k] or 0) + 1 end,
    getTableNames = function() return {} end,
}

local nowClock = 1000
function getTimeInMillis() return nowClock end
function getGameTime() return { getWorldAgeHours = function() return 48.5 end } end
function isClient() return false end
function isServer() return false end

local mem, StoreManager = Test.installMemoryStorage({ worldUuid = "22222222-2222-4222-8222-222222222222" })

-- Minimal Core/Const/PNC scaffolding
PNC = PNC or {}
PNC.Core = PNC.Core or {
    Now = function() return nowClock end,
    IsAuthority = function() return true end,
    LogInfo = function() end,
    LogWarn = function() end,
    LogDebug = function() end,
    TableSize = function(t)
        local n = 0
        for _ in pairs(t or {}) do n = n + 1 end
        return n
    end,
    DeepCopy = function(v)
        local function cp(x)
            if type(x) ~= "table" then return x end
            local out = {}
            for k, val in pairs(x) do out[k] = cp(val) end
            return out
        end
        return cp(v)
    end,
}
PNC.Const = PNC.Const or {
    MODDATA_KEY = "PNC_Core_Global",
    MODDATA_NPC_PREFIX = "PNC_npc",
    PERSISTENCE_VERSION = 1,
    STORAGE_LAYOUT_VERSION = 1,
    HUSK_LEDGER_MODDATA_KEY = "PNC_HuskLedger",
    HUSK_LEDGER_LAYOUT_VERSION = 2,
    HUSK_LEDGER_CARRIER_POLICY_VERSION = 1,
    HUSK_LEDGER_MAX_ENTRIES = 256,
    HUSK_LEDGER_TTL_HOURS = 168,
    HUSK_LEDGER_EXPIRY_INTERVAL_MS = 1000,
}

local Storage = require "PNC/Core/Persistence/PNC_Storage"
local NPCShards = require "PNC/Core/Persistence/PNC_NPCShardStore"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"

-- 1) 16-bucket hot/cold NPC shard save/reload + deathMarkers cap 128
do
    local dir = {
        layoutVersion = 1,
        schemaVersion = 1,
        directoryRevision = 1,
        records = {},
        deathMarkers = {},
        repairVersions = {},
    }
    for i = 1, 24 do
        local id = "npc_shard_test_" .. tostring(i)
        NPCShards.PutRecord(id, {
            id = id,
            schemaVersion = 1,
            displayName = "Survivor " .. tostring(i),
            isFemale = (i % 2 == 0),
            x = 1000 + i,
            y = 2000 + i,
            z = 0,
            alive = true,
        })
        dir.records[id] = { storageKey = "hoomans.npc_ext:" .. id, schemaVersion = 1, recordRevision = 1 }
    end
    for i = 1, 140 do
        local id = "dead_" .. tostring(i)
        dir.deathMarkers[id] = {
            id = id,
            name = "Fallen " .. tostring(i),
            createdWorldHour = i,
            colonyOwned = (i > 20),
        }
    end
    local okFlush, why = NPCShards.Flush(dir)
    Test.truthy(okFlush, "NPCShards.Flush failed: " .. tostring(why))

    local markerCount = 0
    for _ in pairs(dir.deathMarkers) do markerCount = markerCount + 1 end
    Test.equal(markerCount, 128, "deathMarkers capped to 128")
    Test.equal(dir.deathMarkers["dead_1"], nil, "oldest non-colony death marker evicted first")
    Test.truthy(dir.deathMarkers["dead_140"], "newest colony death marker retained")

    NPCShards.ResetCache()
    local loadedMeta = NPCShards.LoadMeta()
    Test.truthy(loadedMeta and loadedMeta.activeMask > 0, "npc_meta reloaded with activeMask")
    local loadedRecords = NPCShards.LoadAllRecords(loadedMeta)
    local recCount = 0
    for _ in pairs(loadedRecords) do recCount = recCount + 1 end
    Test.equal(recCount, 24, "all 24 sharded NPC records reloaded")
    Test.equal(loadedRecords["npc_shard_test_7"].displayName, "Survivor 7", "cold field preserved")
    Test.equal(loadedRecords["npc_shard_test_7"].x, 1007, "hot field preserved")
end

-- 2) PNC_QuestRepository + PersistenceCoordinator wiring
do
    PNC.QuestDefinitions = {
        Get = function(id)
            if id == "q_supply_run" then
                return { id = id, version = 1, objective = { id = "obj1", quantity = 3, itemFullType = "Base.Bandage" } }
            end
            return nil
        end,
    }
    local QuestRepo = require "PNC/Quests/PNC_QuestRepository"
    QuestRepo.Load(true)
    local qid = QuestRepo.NextId()
    local put = QuestRepo.Put({
        id = qid,
        questID = "q_supply_run",
        ownerCharacterUUID = "char_alice_1",
        giverNPCID = "npc_giver_1",
        status = QuestRepo.STATUS.ACTIVE,
        objective = { id = "obj1", required = 3, delivered = 1, itemFullType = "Base.Bandage" },
    })
    Test.truthy(put, "quest put succeeded")
    Test.truthy(QuestRepo.Dirty, "quest repo marked dirty")

    -- Setup minimal valid identity & survivorWorld stubs so PersistenceCoordinator.FlushNow validates cleanly
    PNC.PlayerCharacterTypes = { NormalizeRegistry = function(r) return r end }
    PNC.PlayerCharacters = {
        Registry = { revision = 1, byUUID = {}, uuidAliases = {} },
        Dirty = false,
        Save = function() return false, "not_dirty" end,
    }
    PNC.SurvivorWorldExtensions = {
        Dirty = false,
        Save = function() return false, "not_dirty" end,
    }
    local Coordinator = require "PNC/Server/PNC_PersistenceCoordinator"
    Test.truthy(Coordinator.ServerCheckpointRegistered, "PersistenceCoordinator registered dedicated server checkpoint callback")
    local okCommit, reason, summary = Coordinator.FlushNow("world_save")
    Test.truthy(okCommit, "PersistenceCoordinator.FlushNow failed: " .. tostring(reason))
    Test.truthy(summary and summary.results and summary.results.quests and summary.results.quests.changed == true,
        "quests saved via PersistenceCoordinator")
    Test.falsy(QuestRepo.Dirty, "quest repo dirty cleared")

    -- Dedicated Server checkpoint drains pending dirty domain without OnSave
    local qid2 = QuestRepo.NextId()
    local put2 = QuestRepo.Put({
        id = qid2,
        questID = "q_ds_checkpoint",
        ownerCharacterUUID = "char_alice_1",
        giverNPCID = "npc_giver_1",
        status = QuestRepo.STATUS.ACTIVE,
        objective = { id = "obj2", required = 2, delivered = 2, itemFullType = "Base.Bandage" },
    })
    Test.truthy(put2, "second quest put succeeded")
    Test.truthy(QuestRepo.Dirty, "quest dirty before dedicated server checkpoint")
    StoreManager.checkpoint("server_every_ten_minutes")
    Test.falsy(QuestRepo.Dirty, "dedicated server checkpoint drained dirty Hoomans quests without OnSave")

    -- Reload from fresh memory state
    QuestRepo.Loaded = false
    QuestRepo.State = nil
    QuestRepo.Load(true)
    local reloaded = QuestRepo.Get(put.scopeKey)
    Test.truthy(reloaded, "quest reloaded from ModStorage")
    Test.equal(reloaded.objective.delivered, 1, "quest objective progress persisted")
end

-- 3) HuskLedger dirty-only save (zero churn on idle 1s pump) + reload
do
    local Lifecycle = require "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskLedger"
    Lifecycle.HuskLedger.loaded = false
    Lifecycle.HuskLedger.entries = {}
    Lifecycle.HuskLedger.dirty = false

    local added = Lifecycle.NoteLostBody({ id = "npc_husk_1", x = 50, y = 60, z = 0, liveBodyInstanceID = 9001 }, nil, "test_loss")
    Test.truthy(added, "husk entry added")
    Test.truthy(Lifecycle.HuskLedger.dirty, "husk ledger marked dirty after add")

    local commitsBefore = StoreManager.getDiagnostics().commits
    local saved, why = Lifecycle.SaveHuskLedger(false)
    Test.truthy(saved, "husk ledger saved: " .. tostring(why))
    Test.falsy(Lifecycle.HuskLedger.dirty, "husk ledger dirty cleared after save")
    local commitsAfterSave = StoreManager.getDiagnostics().commits
    Test.equal(commitsAfterSave, commitsBefore + 1, "exactly one shard commit on save")

    -- Idle 1s pump must NOT dirty or rewrite shard
    nowClock = nowClock + 5000
    Lifecycle.PumpHuskLedger(nowClock)
    Test.falsy(Lifecycle.HuskLedger.dirty, "idle PumpHuskLedger does not dirty ledger")
    local savedAgain, whyAgain = Lifecycle.SaveHuskLedger(false)
    Test.falsy(savedAgain, "idle save skipped")
    Test.equal(whyAgain, "not_dirty", "idle save reports not_dirty")
    Test.equal(StoreManager.getDiagnostics().commits, commitsAfterSave, "zero extra commits on idle pump")

    -- Reload husk ledger
    Lifecycle.HuskLedger.loaded = false
    Lifecycle.HuskLedger.entries = {}
    Test.equal(Lifecycle.HuskLedgerCount(), 1, "husk ledger reloaded 1 entry")
end

-- 4) PNC_KnowledgeRepository delegates to WorldCatalog.DOMAINS.RECIPES
do
    require "PNC/Core/Production/PNC_RecipeKnowledgeRegistry"
    local KnowledgeRepo = require "PNC/Production/PNC_KnowledgeRepository"
    KnowledgeRepo.Loaded = false
    KnowledgeRepo.Load(true)
    local r1, created1 = KnowledgeRepo.GetOrCreateId("Base.MakeBandage")
    local r2, created2 = KnowledgeRepo.GetOrCreateId("Base.MakeSplint")
    Test.truthy(created1 and created2 and r1 ~= r2, "recipe IDs allocated")
    Test.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.RECIPES, "Base.MakeBandage", false), r1,
        "recipe interned in Core WorldCatalog.DOMAINS.RECIPES")
    local saved = KnowledgeRepo.Save()
    Test.truthy(saved, "KnowledgeRepository saved")

    -- Reload after clearing registry
    PNC.RecipeKnowledgeRegistry.Commands.Import(nil)
    KnowledgeRepo.Loaded = false
    KnowledgeRepo.Load(true)
    Test.equal(PNC.RecipeKnowledgeRegistry.Queries.GetId("Base.MakeBandage"), r1, "recipe ID restored from WorldCatalog")
    Test.equal(PNC.RecipeKnowledgeRegistry.Queries.GetId("Base.MakeSplint"), r2, "second recipe ID restored")
end

-- 5) PBrainZ Outbox client-local binary shard persistence
do
    local Outbox = require "PNC/Integrations/PBrainZ/PNC_PBrainZ_Outbox"
    local ob = Outbox.New({
        owner = {},
        storageKey = "PNC_PBrainZMemory",
        version = 1,
        idField = "event_id",
        resetOwner = "llm_memory",
    })
    local okAdd, st = ob.Append({ event_id = "evt_1", kind = "met_npc" }, "evt_1", 16)
    Test.truthy(okAdd and st == "queued", "outbox appended")
    ob.ResetCache()
    Test.equal(ob.PendingCount(), 1, "outbox reloaded from local binary shard")
    Test.truthy(ob.Contains("evt_1"), "outbox index rebuilt on reload")
    local acked = ob.Acknowledge({ "evt_1" }, 16)
    Test.equal(acked, 1, "outbox acknowledged")
    ob.ResetCache()
    Test.equal(ob.PendingCount(), 0, "acknowledged item removed from disk")
end

-- 6) SemanticTelemetryStorage 256-file cap pruning
do
    local TeleStorage = require "PNC/Semantics/PNC_SemanticTelemetryStorage"
    local firstName, lastName
    for i = 1, 260 do
        local ok, fname = TeleStorage.Save({
            rawText = "hello survivor " .. tostring(i),
            selectedSemantic = "greeting",
        })
        Test.truthy(ok, "telemetry save #" .. tostring(i))
        if i == 1 then firstName = fname end
        if i == 260 then lastName = fname end
    end
    local listed = StoreManager.listLocal("hoomans", TeleStorage.ROOT)
    Test.equal(#listed, 256, "telemetry files capped at 256")
    Test.falsy(StoreManager.existsLocal("hoomans", TeleStorage.ROOT .. "/" .. firstName),
        "oldest telemetry file pruned")
    Test.truthy(StoreManager.existsLocal("hoomans", TeleStorage.ROOT .. "/" .. lastName),
        "newest telemetry file retained")
end

-- 7) Verify ZERO ModData keys were touched by any Hoomans store
local touchedCount = 0
for k, _ in pairs(modDataTouches) do
    if k ~= "PsychopatzCore.WorldAnchor" then
        touchedCount = touchedCount + 1
    end
end
Test.equal(touchedCount, 0, "zero ModData keys touched by ProjectHoomans persistence")

Test.finish("pnc_modstorage_unified_persistence_smoke")
