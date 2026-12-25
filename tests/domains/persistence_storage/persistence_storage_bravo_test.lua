-- Consolidated ProjectHoomans domain test suite: persistence_storage/persistence_storage_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("persistence_storage.persistence_storage_bravo", function()
    T.test("modstorage_unified_persistence", function()
        -- End-to-end smoke test for Project Hoomans unified ModStorage persistence:
        -- 1) 16-bucket hot/cold NPC shard save/reload + deathMarkers cap (128)
        -- 2) PNC_QuestRepository coordinated save/reload via PersistenceCoordinator
        -- 3) PNC_HuskLedger dirty-only save (zero churn on idle 1s pump) + reload
        -- 4) PNC_KnowledgeRepository delegation to Core WorldCatalog.DOMAINS.RECIPES
        -- 5) PNC_PBrainZ_Outbox client-local binary shard persistence
        -- 6) PNC_SemanticTelemetryStorage 256-file cap pruning
        -- 7) Zero ModData keys created by any Hoomans store
        local Test = T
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
            local TeleStorage = require "PNC/ConvoEngine/PNC_SemanticTelemetryStorage"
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
    end)

    T.test("native_bump_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local idleState = { name = "idle" }
        ZombieIdleState = {
            instance = function() return idleState end,
        }

        PNC = {
            Core = { Now = function() return now end },
            Const = {
                NATIVE_BUMP_STALE_GRACE_MS = 750,
                NATIVE_STALL_BACKOFF_MS = 5000,
            },
            Animation = {
                IsBumpActionActive = function(body)
                    return body.ownedBump == true
                end,
                IsCombatBumpActionActive = function(body)
                    return body.ownedBump == true
                end,
            },
            EnginePathPlanner = { Internal = {} },
        }

        local body = {
            actionState = "bumped",
            bumpType = "",
            path2 = nil,
            modData = {},
            variables = {},
            getActionStateName = function(self) return self.actionState end,
            getPath2 = function(self) return self.path2 end,
            getModData = function(self) return self.modData end,
            setBumpDone = function(self, value) self.bumpDone = value end,
            setVariable = function(self, name, value)
                self.variables[name] = value
            end,
            reportEvent = function(self, event) self.reportedEvent = event end,
            setBumpType = function(self, value) self.bumpType = value end,
            changeState = function(self, state)
                self.actionState = state and state.name or "idle"
            end,
        }
        local lane = { nativeStallRecoveryCount = 0 }
        local navigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        local record = { id = "darin", runtime = {
            pathing = lane,
            localNavigation = navigation,
        } }

        local invalidations = 0
        PNC.EnginePathPlanner.Invalidate = function(_, reason)
            invalidations = invalidations + 1
            navigation.nativeActive = false
            navigation.lastPlanReason = reason
            return true
        end

        local Internal = T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/"
            .. "PNC_EnginePathPlanner_Context_NativeState.lua")

        local recovered, state = Internal.RecoverStaleNativeBump(
            record, body, navigation, now
        )
        T.falsy(recovered, "first bumped observation receives a grace period")
        now = 1800
        recovered, state = Internal.RecoverStaleNativeBump(
            record, body, navigation, now
        )
        T.truthy(recovered, "stale native bump is recovered")
        T.equal(state, "native_stale_bump_released", "first recovery state")
        T.equal(body.actionState, "idle", "stale bumped state returns to idle")
        T.equal(body.bumpType, "", "stale bump selector is cleared")
        T.truthy(body.bumpDone, "stale bump completion is published")
        T.truthy(body.variables.BumpAnimFinished,
            "stale bump animation completion is published")
        T.equal(body.reportedEvent, "ActiveAnimFinishing",
            "stale bump completion event is published")
        T.equal(lane.nativeStallRecoveryCount, 1,
            "first stale bump increments recovery count")
        T.truthy(Internal.InvalidateRecoveredNativeBump(
            record, body, navigation, state
        ), "stale bump invalidates its native request")
        T.equal(invalidations, 1, "stale bump invalidates once")
        T.falsy(navigation.nativeActive, "stale bump releases native ownership")

        body.actionState = "bumped"
        navigation.nativeActive = true
        now = 3000
        recovered = Internal.RecoverStaleNativeBump(record, body, navigation, now)
        T.falsy(recovered, "second bump observation receives a grace period")
        now = 3800
        recovered, state = Internal.RecoverStaleNativeBump(
            record, body, navigation, now
        )
        T.truthy(recovered, "repeated native bump enters backoff")
        T.equal(state, "native_stall_backoff", "persistent bump backoff state")
        T.equal(lane.ownerMode, "native_backoff", "lane records native backoff")
        T.equal(lane.nativeBackoffUntil, 8800, "backoff has a bounded expiry")

        PNC.PathService = {}
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/Lane/"
            .. "PNC_PathService_Lane_TraversalStatus.lua")
        lane.phase = "active"
        local movement = PNC.PathService.GetMovementRecoveryState(
            record, body, now
        )
        T.falsy(movement.watchable,
            "task recovery does not cancel a bounded native backoff")
        T.truthy(movement.nativeBackoff,
            "movement status exposes the native backoff")

        body.actionState = "bumped"
        body.ownedBump = true
        navigation.nativeActive = true
        now = 5000
        recovered = Internal.RecoverStaleNativeBump(record, body, navigation, now)
        T.falsy(recovered, "owned bump is not repaired by native recovery")
        T.equal(body.actionState, "bumped", "owned bump remains action-owned")

        PNC.Animation.Internal = {
            getActionStateName = function(value)
                return value.actionState
            end,
            setPNCStateVars = function() end,
            applyWalkType = function() end,
            setManagedUseless = function() end,
        }
        body.isMoving = function() return false end
        PNC.Animation.IsBumpActionActive = function() return false end
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_Animation/PNC_Animation_NativeLocomotion.lua")
        body.actionState = "pathfind"
        body.path2 = {}
        navigation.lastPhysicalProgressAt = 1000
        now = 3000
        PNC.Animation.SyncNativeLocomotionStyle(body, record)
        T.falsy(body.variables.PNCMoving,
            "stale native goal does not loop a movement animation")
        navigation.lastPhysicalProgressAt = now
        PNC.Animation.SyncNativeLocomotionStyle(body, record)
        T.truthy(body.variables.PNCMoving,
            "fresh native physical progress selects movement animation")
    end)

    T.test("npc_authoring_save_dialog", function()
        local F = require('tests/support/pnc_authoring_ui')()
        -- uses shared kernel T
        local D = require 'PNC/Core/Definitions/PNC_DefinitionDatabase'
        local administrator = false
        PNC.LocalNPCCollection = { CanPublish = function() return not isClient or not isClient() or administrator end }
        package.loaded['PNC/Core/Definitions/PNC_LocalNPCCollection'] = PNC.LocalNPCCollection
        local function control(y)
            return { y = y, width = 60, setY = function(self, value) self.y = value end,
                setX = function(self, value) self.x = value end,
                setWidth = function(self, value) self.width = value end,
                setTitle = function(self, value) self.title = value end }
        end
        getTextManager = function() return { getFontHeight = function() return 18 end,
            MeasureStringX = function(_, _, text) return #text * 8 end } end
        ISTextBox = { new = function(_, _, _, width, height, title, name, target, onclick)
            local popup = { width = width, height = height, title = title, target = target, onclick = onclick, yes = control(80), no = control(80) }
            popup.entry = { text = name, getText = function(self) return self.text end, focus = function() end }
            function popup:initialise() end
            function popup:addChild(child) self.child = child end
            function popup:setHeight(value) self.height = value end
            function popup:addToUIManager() end
            function popup:bringToTop() end
            function popup:setValidateFunction(target, method) self.validateTarget, self.validate = target, method end
            function popup:setValidateTooltipText(text) self.validateTooltip = text end
            function popup:showErrorMessage(value, message) self.showError, self.errorMsg = value, message end
            return popup
        end }
        ISTickBox = { new = function()
            -- Native ISTickBox has disableOption(name, disabled), not setEnable.
            return { disabledOptions = {}, initialise = function() end, instantiate = function() end,
                addOption = function(self, name) self.option = name end,
                setSelected = function(self, _, value) self.selected = value end,
                isSelected = function(self) return self.selected end,
                disableOption = function(self, name, value) self.disabledOptions[name] = value end }
        end }
        package.loaded['ISUI/ISTextBox'], package.loaded['ISUI/ISTickBox'] = ISTextBox, ISTickBox
        local Dialog = require 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringSaveDialog'
        local owner = { setStatus = function(self, value) self.status = value end }
        local saved = 0
        local popup = Dialog.Open(owner, 'Bertram Henry', true, function(label, filename, library)
            saved = saved + 1; T.equal(label, 'My Custom NPC'); T.equal(filename, 'My_Custom_NPC.txt'); T.truthy(library)
        end)
        T.equal(popup.entry.text, 'Bertram Henry', 'NPC name is the editable default')
        T.truthy(popup.library.selected, 'singleplayer encounter export is offered by default')
        T.falsy(popup.library.disabledOptions[popup.library.option], 'SP encounter checkbox remains usable')
        T.equal(popup.yes.title, 'Save preset', 'confirmation states what is being saved')
        T.truthy(popup.yes.width >= #popup.yes.title * 8 + 24, 'save label fits its native button')
        T.falsy(popup.validate(owner, '!!!'), 'invalid filename cannot enable confirmation')
        popup.entry.text = '!!!'; popup.onclick(owner, { internal = 'OK' })
        T.truthy(popup.showError, 'invalid name keeps native dialog open for correction')
        T.equal(saved, 0, 'invalid filename never writes a preset')
        popup.onclick(owner, { internal = 'CANCEL' })
        T.equal(saved, 0, 'Cancel does not save anything')
        T.falsy(popup.showError, 'Cancel can dismiss even after a validation error')
        popup.entry.text = 'My Custom NPC'; popup.onclick(owner, { internal = 'OK' })
        T.equal(saved, 1, 'chosen name and encounter scope reach the actual save callback')
        T.falsy(popup.showError, 'corrected filename clears the dialog error')
        isClient = function() return true end
        local remote = Dialog.Open(owner, 'Friend', true, function() error('not saving') end)
        T.truthy(remote.library.disabledOptions[remote.library.option], 'native option disabled for non-admin MP')
        T.falsy(remote.library.selected, 'MP publication is never silently enabled')
        local submitted
        local gated = Dialog.Open(owner, 'Friend', true, function(_, _, library) submitted = library end)
        gated.library.selected = true; gated.onclick(owner, { internal = 'OK' })
        T.equal(submitted, false, 'submission rechecks publication authority even for a stale selection')
        administrator = true
        local admin = Dialog.Open(owner, 'Friend', true, function(_, _, library) submitted = library end)
        T.falsy(admin.library.disabledOptions[admin.library.option], 'MP administrator may choose encounter publication')
        admin.onclick(owner, { internal = 'OK' })
        T.truthy(submitted, 'MP administrator can submit encounter publication')
        administrator = false
        admin.onclick(owner, { internal = 'OK' })
        T.equal(submitted, false, 'revoked administrator rights cannot submit a stale checked option')
        isClient = function() return false end
        local roster = Dialog.Open(owner, 'Starting companions', nil, function(_, _, library)
            T.equal(library, false, 'roster save has no encounter-publication scope')
        end, { title = 'Save roster preset...', help = 'All companions together' })
        T.equal(roster.title, 'Save roster preset...', 'roster dialog names its scope')
        T.equal(roster.entry.tooltip, 'All companions together', 'scope explanation reaches the filename field')
        T.falsy(roster.library, 'roster does not offer an NPC-only encounter checkbox')
        roster.onclick(owner, { internal = 'OK' })
    end)

    T.test("npc_foundation_normal_persistence", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")

        local function copy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, item in pairs(value) do
                output[copy(key, seen)] = copy(item, seen)
            end
            return output
        end

        local function equalValue(left, right, seen)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            seen = seen or {}
            seen[left] = seen[left] or {}
            if seen[left][right] then return true end
            seen[left][right] = true
            for key, item in pairs(left) do
                if not equalValue(item, right[key], seen) then return false end
            end
            for key in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local function newRecord(id)
            return PNC.Types.NewRecord({
                id = id,
                displayName = "Normal Persistence NPC",
                identitySeed = 731,
                archetypeID = "parity_merchant",
                uniqueDefinitionId = "p0b-normal",
                uniqueDefinitionVersion = 1,
                tacticalClass = "neutral",
                x = 104.5,
                y = 208.25,
                z = 0,
                anchorX = 100,
                anchorY = 200,
                anchorZ = 0,
                equipment = { worn = {}, attached = {} },
            })
        end

        local authoredPolicy = PNC.Identity.Appearance.Normalize({
            schemaVersion = 2,
            outfit = { mode = "none" },
            slots = {
                Torso_Upper = {
                    mode = "item",
                    type = "Base.Jacket",
                    wornSlot = "Torso_Upper",
                    itemState = { modData = { source = "normal-persistence" } },
                },
            },
        })
        local authored = newRecord("npc:p0b:normal:authored")
        authored.appearance = copy(authoredPolicy)
        authored.appearanceAuthored = true
        local authoredPayload = PNC.Persistence.SerializeRecord(authored)
        T.truthy(authoredPayload, "authored normal payload")
        T.truthy(authoredPayload.appearance, "authored policy missing")
        T.equal(authoredPayload.appearance.schemaVersion, 2,
            "authored policy schema changed")
        T.equal(authoredPayload.appearanceContract.schemaVersion, 1,
            "appearance contract schema")
        T.equal(authoredPayload.appearanceContract.mode, "AUTHORED_POLICY",
            "authored appearance mode")
        T.truthy(equalValue(authoredPayload.appearance, authoredPolicy),
            "authored policy changed during serialization")

        local restoredAuthored = PNC.Persistence.DeserializeRecord(
            authoredPayload, authored.id)
        T.truthy(restoredAuthored, "authored normal payload rejected")
        T.truthy(restoredAuthored.appearanceAuthored,
            "authored state was not restored")
        T.truthy(equalValue(restoredAuthored.appearance, authoredPolicy),
            "authored policy changed during normal round-trip")
        T.equal(restoredAuthored.identity.survivor.voice,
            authored.identity.survivor.voice, "legacy voice changed")
        T.equal(restoredAuthored.identity.survivor.voiceProfile.voice,
            authored.identity.survivor.voice, "voice profile voice changed")
        T.equal(restoredAuthored.identity.survivor.voiceProfile.voicePrefix,
            authored.identity.survivor.voicePrefix, "voice prefix changed")
        T.equal(restoredAuthored.identity.survivor.voiceProfile.voiceType,
            authored.identity.survivor.voiceType, "voice type changed")
        T.near(restoredAuthored.identity.survivor.voiceProfile.voicePitch,
            authored.identity.survivor.voicePitch, 0.000001, "voice pitch changed")
        T.equal(restoredAuthored.identity.survivor.voicePrefix,
            authored.identity.survivor.voicePrefix, "record voice prefix changed")
        T.equal(restoredAuthored.identity.survivor.voiceType,
            authored.identity.survivor.voiceType, "record voice type changed")
        T.near(restoredAuthored.identity.survivor.voicePitch,
            authored.identity.survivor.voicePitch, 0.000001,
            "record voice pitch changed")
        T.truthy(restoredAuthored.identity.survivor.voiceProfile.complete,
            "complete voice marker changed")

        local generated = newRecord("npc:p0b:normal:generated")
        local generatedPayload = PNC.Persistence.SerializeRecord(generated)
        T.truthy(generatedPayload, "generated normal payload")
        T.equal(generatedPayload.appearance, nil,
            "generated NPC unexpectedly gained authored policy")
        T.equal(generatedPayload.appearanceContract.mode, "GENERATED_DEFAULT",
            "generated appearance mode")
        T.equal(generatedPayload.appearanceContract.authored, false,
            "generated appearance authored marker")
        local restoredGenerated = PNC.Persistence.DeserializeRecord(
            generatedPayload, generated.id)
        T.truthy(restoredGenerated, "generated normal payload rejected")
        T.falsy(restoredGenerated.appearance,
            "generated NPC acquired authored policy")
        T.falsy(restoredGenerated.appearanceAuthored,
            "generated NPC was treated as authored")
        T.equal(restoredGenerated.identity.survivor.voiceProfile.voicePrefix,
            generated.identity.survivor.voicePrefix, "generated voice prefix changed")

        -- An older payload with only the legacy voice field remains incomplete.  The
        -- loader must preserve what exists and must not invoke SurvivorFactory to
        -- invent the missing profile values.
        local incomplete = copy(authoredPayload)
        incomplete.identity.survivor.voiceProfile = nil
        incomplete.appearanceContract = nil
        local restoredIncomplete = PNC.Persistence.DeserializeRecord(
            incomplete, authored.id)
        T.truthy(restoredIncomplete, "legacy incomplete payload was rejected")
        T.equal(restoredIncomplete.identity.survivor.voice,
            authored.identity.survivor.voice, "legacy voice changed")
        T.equal(restoredIncomplete.identity.survivor.voicePrefix, nil,
            "missing voice prefix was invented")
        T.equal(restoredIncomplete.identity.survivor.voiceType, nil,
            "missing voice type was invented")
        T.equal(restoredIncomplete.identity.survivor.voicePitch, nil,
            "missing voice pitch was invented")

        local unsupported = copy(authoredPayload)
        unsupported.appearance.schemaVersion = 1
        T.equal(PNC.Persistence.DeserializeRecord(unsupported, authored.id), nil,
            "unsupported appearance policy was accepted")
    end)

    T.test("order_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local resetCalls = 0
        local attackCancels = 0
        local movement = {
            active = true, phase = "active", watchable = true,
            lastProgressAt = 1000,
        }

        local function copy(value)
            local output
            if type(value) ~= "table" then return value end
            output = {}
            for key, child in pairs(value) do output[key] = copy(child) end
            return output
        end

        local body = {
            getX = function() return 5 end,
            getY = function() return 5 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow", ORDER_CAMP = "camp",
                ORDER_GUARD = "guard", ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam", ORDER_HOSTILE_ROAM = "hostile_roam",
                ORDER_HOSTILE_HUNT = "hostile_hunt", ORDER_TRAVEL = "travel",
            },
            Core = {
                Now = function() return now end,
                DeepCopy = copy,
            },
            PathService = {
                GetMovementRecoveryState = function() return movement end,
                Commands = {
                    Reset = function(record)
                        resetCalls = resetCalls + 1
                        record.runtime.pathing = nil
                        record.runtime.moveIntent = nil
                    end,
                },
            },
            Registry = {
                GetLiveZombie = function() return body end,
                MarkDirty = function() end,
            },
            Combat = {
                CancelAttackAction = function(record)
                    attackCancels = attackCancels + 1
                    record.runtime.attackAction = nil
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Orders/PNC_OrderSystem.lua")
        local OrderSystem = PNC.OrderSystem
        local record = {
            id = "direct-order-npc", alive = true, x = 5, y = 5, z = 0,
            anchorX = 5, anchorY = 5, anchorZ = 0,
            orderSpec = { kind = "follow", ownerUsername = "PlayerOne" },
            runtime = {
                moveIntent = {
                    kind = "move", x = 50, y = 50, z = 0,
                    stopDistance = 0.7, requestedOrder = "follow",
                },
            },
        }

        now = 70001
        T.truthy(OrderSystem.RecoverStalled(record, body, now),
            "stale direct order should be reissued")
        T.equal(resetCalls, 1, "direct order recovery resets the movement owner")
        T.equal(record.orderSpec.kind, "follow",
            "first direct order recovery preserves the requested order")

        record.runtime.moveIntent = {
            kind = "move", x = 50, y = 50, z = 0,
            stopDistance = 0.7, requestedOrder = "follow",
        }
        now = 130002
        T.truthy(OrderSystem.RecoverStalled(record, body, now),
            "repeated stale follow order should be retried")
        T.equal(resetCalls, 2, "follow retry resets the old movement owner")
        T.equal(record.orderSpec.kind, "follow",
            "repeated follow stalls preserve the player order")
        T.equal(record.ownerUsername, "PlayerOne",
            "follow recovery preserves the player owner")
        T.equal(record.runtime.orderRecovery.attempts, 0,
            "preserved follow order gets a fresh recovery budget")

        local guardRecord = {
            id = "direct-order-guard-npc", alive = true, x = 5, y = 5, z = 0,
            anchorX = 5, anchorY = 5, anchorZ = 0,
            orderSpec = { kind = "guard", x = 50, y = 50, z = 0 },
            runtime = {
                moveIntent = {
                    kind = "move", x = 50, y = 50, z = 0,
                    stopDistance = 0.7, requestedOrder = "guard",
                },
            },
        }
        now = 200000
        T.truthy(OrderSystem.RecoverStalled(guardRecord, body, now),
            "stale autonomous order should still be reissued")
        guardRecord.runtime.moveIntent = {
            kind = "move", x = 50, y = 50, z = 0,
            stopDistance = 0.7, requestedOrder = "guard",
        }
        now = 260001
        T.truthy(OrderSystem.RecoverStalled(guardRecord, body, now),
            "repeated stale autonomous order should use its safe fallback")
        T.equal(guardRecord.orderSpec.kind, "guard",
            "repeated autonomous order stalls fall back to a local guard")
        T.equal(guardRecord.orderSpec.x, guardRecord.x,
            "safe guard fallback is anchored at the current body position")

        movement = {
            active = true, phase = "active", watchable = false, traversal = true,
            lastProgressAt = 1000,
        }
        record.orderSpec = { kind = "guard", x = 50, y = 50, z = 0 }
        record.runtime.orderRecovery = nil
        record.runtime.moveIntent = {
            kind = "move", x = 50, y = 50, z = 0,
            stopDistance = 0.7, requestedOrder = "guard",
        }
        T.falsy(OrderSystem.RecoverStalled(record, body, now + 100000),
            "active traversal remains owned by PathService")

        movement = { active = false, phase = "idle", watchable = false }
        record.runtime.orderRecovery = nil
        record.runtime.moveIntent = { kind = "hold", requestedOrder = "guard" }
        T.falsy(OrderSystem.RecoverStalled(record, body, now + 200000),
            "a valid hold must not be treated as a direct order stall")

        record.runtime.moveIntent = {
            kind = "move", x = 50, y = 50, z = 0,
            stopDistance = 0.7, requestedOrder = "guard",
        }
        now = 2000
        T.falsy(OrderSystem.RecoverStalled(record, body, now),
            "a newly missing path lane gets a coordination grace period")
        now = 17001
        T.truthy(OrderSystem.RecoverStalled(record, body, now),
            "a path lane missing beyond the grace period is recoverable")

        record.runtime.attackAction = { startedAt = 1000, finishAt = 1500 }
        now = 30000
        T.truthy(OrderSystem.RecoverStalled(record, body, now),
            "an expired committed attack action is recoverable")
        T.equal(attackCancels, 1, "expired attack action is cancelled once")
    end)

    T.test("owned_needs_nutrition_persistence", function()
        -- uses shared kernel T
        PNC = {
            Core = { Now = function() return 0 end },
            Registry = { Data = {}, MarkDirty = function() end },
            Identity = { MixSeed = function() return 1 end },
        }
        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return { emit = function() end }
        end
        local age = 20
        getGameTime = function()
            return { getWorldAgeHours = function() return age end }
        end
        ModData = { values = {}, getOrCreate = function(key)
            ModData.values[key] = ModData.values[key] or {}
            return ModData.values[key]
        end }
        SandboxVars = { ProjectHoomans = { PlayerOwnedNPCNutritionMode = 2 } }

        local root = T.path("ProjectHoomans", "root", "")
        T.load(root .. "shared/PNC/Core/Events/PNC_EventDefinitions.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsStateCodec.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsUtils.lua")
        T.load(root .. "shared/PNC/Core/Base/PNC_Sandbox.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedsRepository.lua")
        T.load(root .. "server/PNC/Needs/PNC_IndividualNeeds.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedHealthConsequences.lua")

        local outsider = { id = "outsider", alive = true }
        T.equal(PNC.IndividualNeeds.Ensure(outsider), nil,
            "non-owned NPC has no detailed needs")

        local npc = { id = "owned", recruited = true, alive = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true,
            health = { current = 100, max = 100, state = "normal" } }
        PNC.Registry.Data[npc.id] = npc
        local state = PNC.IndividualNeeds.Ensure(npc)
        local modelNutrition = {
            calories = 800, carbohydrates = 0, proteins = 0, lipids = 0, weight = 80,
        }
        local modelOldCategory, modelNewCategory = PNC.NPCNutrition.Update(
            modelNutrition, 3600, "idle", false, false, 1, 1)
        T.equal(modelOldCategory, "NORMAL", "realism starts at the normal weight band")
        T.equal(modelNewCategory, "NORMAL", "one hour of idle metabolism keeps weight band")
        T.near(modelNutrition.calories, 742, 2,
            "world-hour realism burns idle fuel at ~57.6 kcal/h")
        T.truthy(type(modelNutrition.fuelHours) == "number" and modelNutrition.fuelHours < 9.6,
            "world-hour realism tracks fuelHours directly")
        T.equal(modelNutrition.carbohydrates, 0,
            "V3 world-hour nutrition eliminates per-second carbohydrate tracking")
        T.equal(modelNutrition.proteins, 0,
            "V3 world-hour nutrition eliminates per-second protein tracking")
        T.equal(modelNutrition.lipids, 0,
            "V3 world-hour nutrition eliminates per-second lipid tracking")
        T.equal(PNC.NPCNutrition.WeightCategory(50), "EMACIATED",
            "realism mirrors the player emaciated threshold")
        T.equal(PNC.NPCNutrition.WeightCategory(85), "OVERWEIGHT",
            "realism mirrors the player overweight threshold")
        PNC.IndividualNeeds.Set(npc, "hunger", 1, "test")
        PNC.IndividualNeeds.Commands.ApplyFood(npc,
            { hunger = 0, calories = 600, carbohydrates = 120,
                proteins = 40, lipids = 20 }, "test_food")
        T.equal(PNC.IndividualNeeds.Get(npc, "hunger"), 1,
            "nutrition is independent from fullness")
        T.equal(PNC.IndividualNeeds.GetNutrition(npc).calories, 1400,
            "food calories are recorded")
        T.equal(PNC.IndividualNeeds.GetNutrition(npc).carbohydrates, 120,
            "food carbohydrates are recorded")
        T.equal(PNC.IndividualNeeds.GetNutrition(npc).proteins, 40,
            "food proteins are recorded")
        T.equal(PNC.IndividualNeeds.GetNutrition(npc).lipids, 20,
            "food lipids are recorded")
        local overflowNpc = { id = "overflow", recruited = true, alive = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true,
            health = { current = 100, max = 100, state = "normal" } }
        PNC.Registry.Data[overflowNpc.id] = overflowNpc
        local overflowNutrition = PNC.IndividualNeeds.GetNutrition(overflowNpc)
        overflowNutrition.calories = PNC.NeedsDefinitions.NUTRITION.maximumCalories
        PNC.IndividualNeeds.Commands.ApplyFood(overflowNpc,
            { hunger = 0, calories = 500 }, "overflow_food")
        T.equal(overflowNutrition.calories,
            PNC.NeedsDefinitions.NUTRITION.maximumCalories,
            "visible calories remain at the configured display cap")
        T.equal(overflowNutrition.calorieOverflow, 0,
            "realism uses the player calorie cap without overflow")
        local overflowPackedBeforeBurn = PNC.NeedsStateCodec.Encode(
            PNC.NeedsRepository.Records, age)
        T.equal(overflowPackedBeforeBurn.n.overflow[8], 1,
            "realism nutrition presence is persisted in V3 slot 8")
        local overflowDecoded = PNC.NeedsStateCodec.Decode(overflowPackedBeforeBurn)
        T.equal(overflowDecoded.overflow.nutrition.calorieOverflow, 0,
            "legacy overflow is not retained outside player calorie bounds")
        PNC.IndividualNeeds.ModifyNutrition(overflowNpc, -200, "burn_overflow")
        T.equal(overflowNutrition.calories,
            PNC.NeedsDefinitions.NUTRITION.maximumCalories - 200,
            "calorie burn starts at the visible player cap")
        PNC.IndividualNeeds.ModifyNutrition(overflowNpc, -400, "burn_balance")
        T.equal(overflowNutrition.calorieOverflow, 0,
            "realism never creates calorie overflow")
        T.equal(overflowNutrition.calories,
            PNC.NeedsDefinitions.NUTRITION.maximumCalories - 600,
            "calorie burn continues below the visible cap")
        T.equal(npc.needs, nil, "needs are not stored in the NPC registry record")

        local packed = PNC.NeedsStateCodec.Encode(PNC.NeedsRepository.Records, age)
        T.equal(packed.v, 3, "compact V3 codec version")
        T.equal(packed.at, age, "one shared timestamp")
        T.truthy(#packed.n.owned >= 5, "compact NPC tuple")
        T.equal(packed.n.owned[1], 1000, "pressure stored as permille")
        T.equal(packed.n.owned[4], 168, "fuelHours stored as tenths of world-hours (1400 kcal = 16.8h)")
        local decoded, decodedAt = PNC.NeedsStateCodec.Decode(packed)
        T.equal(decodedAt, age, "shared timestamp round trip")
        T.equal(decoded.owned.needs.hunger, 1, "need round trip")
        local overflowPacked = PNC.NeedsStateCodec.Encode(
            PNC.NeedsRepository.Records, age)
        T.equal(overflowPacked.n.overflow[8], 1,
            "V3 nutrition presence flag is stored in slot 8")
        local unsupportedDecoded, unsupportedAt, unsupportedReason = PNC.NeedsStateCodec.Decode({
            v = 1, at = age, n = { legacy = { 0, 0, 0, 3700, 800, nil, nil, 500 } },
        })
        T.equal(unsupportedAt, 0, "unsupported payload is not partially restored")
        T.equal(unsupportedReason, "version_mismatch",
            "unsupported payload requests a reset")
        local unsupportedCount = 0
        for _, _ in pairs(unsupportedDecoded) do unsupportedCount = unsupportedCount + 1 end
        T.equal(unsupportedCount, 0, "unsupported payload is discarded")

        for _, population in ipairs({ 100, 500, 1000 }) do
            local many = {}
            for index = 1, population do
                many[tostring(index)] = {
                    needs = { hunger = index % 10 / 10, thirst = 0.5,
                        fatigue = 0.25 },
                    nutrition = { calories = index, weight = 80 + index % 5 },
                }
            end
            local scalePacked = PNC.NeedsStateCodec.Encode(many, age)
            local scaleDecoded = PNC.NeedsStateCodec.Decode(scalePacked)
            local count = 0
            for _, _ in pairs(scaleDecoded) do count = count + 1 end
            T.equal(count, population,
                tostring(population) .. " owned-need records round trip")
        end

        T.equal(PNC.NeedsRepository.Save(), true, "dirty compact state saves")
        local persisted = PNC.Storage.Read(PNC.NeedsRepository.MODDATA_KEY)
        T.equal(persisted.v, 3, "repository writes v3")
        T.equal(persisted.at, age, "repository writes one timestamp")
        T.equal(persisted.n.owned[4], 168, "repository persists V3 fuelHours")

        SandboxVars.ProjectHoomans.PlayerOwnedNPCNutritionMode = 1
        local simpleNPC = { id = "simple", recruited = true, alive = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true }
        PNC.Registry.Data[simpleNPC.id] = simpleNPC
        T.truthy(PNC.IndividualNeeds.Ensure(simpleNPC),
            "simple mode still initializes primitive needs")
        T.equal(PNC.IndividualNeeds.GetNutrition(simpleNPC), nil,
            "simple mode does not allocate detailed nutrition")
        PNC.IndividualNeeds.Commands.ApplyFood(simpleNPC,
            { hunger = 0.25, calories = 900, carbohydrates = 50 }, "simple_food")
        T.equal(PNC.IndividualNeeds.GetNutrition(simpleNPC), nil,
            "simple food does not create detailed nutrition")
        SandboxVars.ProjectHoomans.PlayerOwnedNPCNutritionMode = 2

        PNC.Health = { ApplyDamage = function(record, _, event)
            record.health.current = record.health.current - event.amount
            return true
        end }
        state.hunger, state.thirst = 1, 1
        local beforeZeroElapsed = npc.health.current
        PNC.IndividualNeeds.Update(npc, 0, "maximum_pressure_no_elapsed")
        T.equal(npc.health.current, beforeZeroElapsed,
            "maximum pressure is not instant death")
        T.truthy(PNC.Sandbox.PlayerOwnedNPCNeedMortalityEnabled(),
            "need mortality is enabled by default")
        SandboxVars.ProjectHoomans.PlayerOwnedNPCNeedMortality = false
        PNC.IndividualNeeds.Update(npc, 168, "nonlethal_catchup")
        T.truthy(npc.health.current >= PNC.NeedsDefinitions.CONSEQUENCES.nonlethalHealthFloor,
            "disabled mortality preserves safe floor")
        SandboxVars.ProjectHoomans.PlayerOwnedNPCNeedMortality = true
        PNC.IndividualNeeds.Update(npc, 168, "lethal_catchup")
        T.truthy(npc.health.current < PNC.NeedsDefinitions.CONSEQUENCES.nonlethalHealthFloor,
            "mortality ON permits eventual lethal damage")

        local persistedBeforeReset = PNC.Storage.Read(PNC.NeedsRepository.MODDATA_KEY)
        for _, unsupportedVersion in ipairs({ 1, PNC.NeedsStateCodec.VERSION + 1 }) do
            persistedBeforeReset.v = unsupportedVersion
            PNC.Storage.Write(PNC.NeedsRepository.MODDATA_KEY, persistedBeforeReset)
            PNC.NeedsRepository.Loaded = false
            PNC.NeedsRepository.Load(true)
            local resetCount = 0
            for _, _ in pairs(PNC.NeedsRepository.Records) do resetCount = resetCount + 1 end
            T.equal(resetCount, 0, "repository discards unsupported state")
            T.equal(PNC.NeedsRepository.LastReset.reason, "version_mismatch",
                "repository records the reset reason")
            T.equal(PNC.NeedsRepository.LastReset.fromVersion, unsupportedVersion,
                "repository records the unsupported version")
            T.equal(PNC.NeedsRepository.Dirty, true,
                "repository schedules the reset payload for save")
            T.equal(PNC.NeedsRepository.Save(), true,
                "repository saves a clean payload after reset")
            local afterReset = PNC.Storage.Read(PNC.NeedsRepository.MODDATA_KEY)
            T.equal(afterReset.v,
                PNC.NeedsStateCodec.VERSION,
                "repository rewrites the current version after reset")
            local resetPayloadCount = 0
            for _, _ in pairs(afterReset.n) do
                resetPayloadCount = resetPayloadCount + 1
            end
            T.equal(resetPayloadCount, 0, "reset payload contains no stale records")
        end

        PNC.NeedsRepository.Remove(npc.id)
        T.equal(PNC.NeedsRepository.Records[npc.id], nil,
            "permanent deletion removes compact need state")
    end)

    T.test("path_service_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1500
        PNC = {
            Core = { Now = function() return now end },
            PathService = { Internal = {} },
        }

        local PathService = T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/Lane/PNC_PathService_Lane_TraversalStatus.lua")
        PathService = PNC.PathService

        local lane = {
            phase = "active",
            navigationProvider = "engine_path",
            ownerMode = "engine_path",
            startedAt = 900,
            lastProgressAt = 1000,
            lastGoalProgressAt = 1100,
            lastPhysicalMoveAt = 1200,
            goalDistance = 8,
        }
        local record = { runtime = { pathing = lane,
            localNavigation = { provider = "engine_path", nativeActive = true } } }

        local snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.truthy(snapshot.active, "active movement lane was not reported")
        T.truthy(snapshot.watchable, "ordinary movement should be watchable")
        T.equal(snapshot.lastProgressAt, 1200,
            "movement snapshot did not use the latest physical progress")
        T.equal(snapshot.provider, "engine_path", "movement provider was not exposed")

        PNC.NavigationRouter = {
            IsFallbackActive = function() return true end,
        }
        record.runtime.navigationRouter = {
            fallbackUntil = 6500,
            fallbackReason = "native_stall_backoff",
        }
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.watchable,
            "task recovery must not interrupt a native-to-scripted handoff")
        T.truthy(snapshot.nativeFallback,
            "native fallback was not exposed to movement recovery")
        T.equal(snapshot.fallbackReason, "native_stall_backoff",
            "native fallback reason was not exposed")
        PNC.NavigationRouter = nil
        record.runtime.navigationRouter = nil

        lane.traversalAction = { kind = "fence_climb", hardFinishAt = 1700 }
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.watchable,
            "task recovery must not interrupt an in-flight passage owner")
        T.equal(snapshot.traversalKind, "fence_climb",
            "passage owner was not exposed")

        lane.traversalAction = nil
        record.runtime.localNavigation.nativeTraversalState = "climb"
        record.runtime.localNavigation.nativeTraversalStartedAt = 1000
        now = 1500
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.watchable,
            "native engine traversal was exposed to task cancellation")
        T.equal(snapshot.traversalKind, "native_climb",
            "native traversal owner was not exposed")

        record.runtime.localNavigation.nativeTraversalState = nil
        record.runtime.localNavigation.nativeTraversalStartedAt = 0
        lane.traversalAction = { kind = "fence_climb", hardFinishAt = 1700 }
        now = 1800
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.watchable,
            "passage inside post-deadline watchdog grace remained protected")
        now = 3300
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.truthy(snapshot.forceRecovery,
            "an expired passage deadline did not expose forced recovery")
        T.truthy(snapshot.watchable,
            "an expired passage deadline remained hidden from recovery")

        lane.phase = "idle"
        lane.traversalAction = nil
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.active, "idle movement lane was reported as active")
        T.falsy(snapshot.watchable, "idle movement lane was made watchable")

        record.runtime.pathing = nil
        snapshot = PathService.GetMovementRecoveryState(record, nil, now)
        T.falsy(snapshot.active, "missing movement lane was reported as active")
        T.falsy(snapshot.watchable, "missing movement lane was made watchable")
        T.equal(snapshot.lastProgressAt, nil,
            "missing movement lane fabricated a fresh progress timestamp")
    end)

    T.test("persisted_shell_cleanup", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local now = 1000
        local removals = {}
        local warnings = {}
        local records = {}
        local bodies = {}
        local directSafetyApplications = 0
        local reboundBodies = 0

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_RESPAWN_DELAY_MS = 350,
                BODY_SHELL_MAINTENANCE_MS = 1000,
                BODY_SHELL_STARTUP_PASSES = 3,
                BODY_SHELL_STARTUP_SETTLE_MS = 1500,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix) return prefix .. "_test" end,
                LogWarn = function(message) warnings[#warnings + 1] = message end,
                LogInfo = function() end,
            },
            LiveBodyControl = {
                EnforceManagedSafety = function() return true end,
                ApplyHumanizedBodyFlags = function()
                    directSafetyApplications = directSafetyApplications + 1
                end,
                SuppressZombieSounds = function() return true end,
            },
            Network = {
                BroadcastBodyRemoval = function(id, instanceID, onlineID, reason)
                    removals[#removals + 1] = {
                        id = id,
                        instanceID = instanceID,
                        onlineID = onlineID,
                        reason = reason,
                    }
                end,
            },
            Presence = {
                RebindRestoredBody = function(record)
                    reboundBodies = reboundBodies + 1
                    return record and record.id == "population"
                end,
            },
        }

        local function makeBody(spec)
            local modData = spec.modData or {}
            local removed = false
            local worn = spec.naked and {} or { "shirt" }
            local visuals = spec.naked and {} or { "shirt_visual" }
            local body = {
                getModData = function() return modData end,
                getPersistentOutfitID = function() return spec.instanceID end,
                populationID = spec.populationID,
                getOnlineID = function() return spec.onlineID or -1 end,
                getX = function() return spec.x end,
                getY = function() return spec.y end,
                getZ = function() return spec.z or 0 end,
                getWornItems = function() return makeList(worn) end,
                getItemVisuals = function() return makeList(visuals) end,
                getVariableBoolean = function(_, name)
                    return spec.variables and spec.variables[name] == true or false
                end,
                isUseless = function() return spec.useless == true end,
                isDead = function() return removed end,
                removeFromWorld = function() removed = true end,
                removeFromSquare = function() removed = true end,
            }
            body.wasRemoved = function() return removed end
            bodies[#bodies + 1] = body
            return body
        end

        PNC.Registry = {
            LiveByID = {},
            EnsureLoaded = function() end,
            Get = function(id) return records[tostring(id)] end,
            ForEach = function(callback)
                local _, record
                for _, record in pairs(records) do
                    callback(record)
                end
            end,
        }

        getCell = function()
            return {
                getZombieList = function() return makeList(bodies) end,
            }
        end

        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_LiveBodies.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup.lua")
        PNC.BodyLifecycle.GetBodyPopulationID = function(body)
            return body and body.populationID
        end

        records.marked = {
            id = "marked",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
        }
        records.legacy = {
            id = "legacy",
            alive = true,
            presenceState = "abstract",
            x = 20,
            y = 20,
            z = 0,
            runtime = {
                startupBodyHint = { instanceID = "202" },
            },
        }
        records.canonical = {
            id = "canonical",
            alive = true,
            presenceState = "live",
            x = 30,
            y = 30,
            z = 0,
            runtime = { bodyLease = "lease-current" },
        }
        records.population = {
            id = "population",
            alive = true,
            presenceState = "live",
            x = 70,
            y = 70,
            z = 0,
            runtime = {
                startupBodyHint = { instanceID = "707", populationId = "7319" },
            },
        }

        local marked = makeBody({
            instanceID = 101,
            onlineID = 11,
            x = 10,
            y = 10,
            naked = false,
            modData = {
                PNC_NPC = true,
                PNC_UUID = "marked",
                PNC_BodyKind = "live",
                PNC_BodyLease = "lease-old",
            },
        })
        local legacyNaked = makeBody({
            instanceID = 202,
            onlineID = 22,
            x = 20.4,
            y = 20,
            naked = true,
        })
        local unrelatedNaked = makeBody({
            instanceID = 303,
            onlineID = 33,
            x = 50,
            y = 50,
            naked = true,
        })
        local canonical = makeBody({
            instanceID = 404,
            onlineID = 44,
            x = 30,
            y = 30,
            naked = true,
            modData = {
                PNC_NPC = true,
                PNC_UUID = "canonical",
                PNC_BodyKind = "live",
                PNC_BodyLease = "lease-current",
            },
        })
        PNC.Registry.LiveByID.canonical = canonical
        local population = makeBody({
            instanceID = 707,
            populationID = "7319",
            onlineID = 77,
            x = 70,
            y = 70,
            naked = true,
        })

        PNC.BodyLifecycle.BeginStartupBodyCleanup(now)
        local first = PNC.BodyLifecycle.PumpStartupBodyCleanup(now, true)
        T.equal(first.removed, 1, "stale startup shells removed")
        T.equal(marked.wasRemoved(), true, "marked persisted shell removed")
        T.equal(legacyNaked.wasRemoved(), false, "outfit plus position cannot authorize deletion")
        T.equal(unrelatedNaked.wasRemoved(), false, "unrelated naked zombie preserved")
        T.equal(canonical.wasRemoved(), false, "canonical body preserved")
        T.equal(population.wasRemoved(), false, "population body was rebound")
        T.equal(reboundBodies, 1, "population body rebind was attempted once")
        T.equal(#removals, 1, "instance removal packets sent")
        T.equal(#warnings, 1, "repair logs emitted")

        now = now + 16
        PNC.BodyLifecycle.PumpStartupBodyCleanup(now, false)
        now = now + 16
        PNC.BodyLifecycle.PumpStartupBodyCleanup(now, false)
        T.equal(
            PNC.BodyLifecycle.IsStartupBodyCleanupComplete(),
            false,
            "startup gate remains closed during population settle"
        )
        now = now + 1500
        T.equal(
            PNC.BodyLifecycle.IsStartupBodyCleanupComplete(),
            true,
            "startup gate released after population settle"
        )

        records.priority = {
            id = "priority",
            alive = true,
            presenceState = "abstract",
            x = 60,
            y = 60,
            z = 0,
            runtime = {},
        }
        local earlyNaked = makeBody({
            instanceID = 505,
            onlineID = 55,
            x = 60.2,
            y = 60,
            naked = true,
        })
        PNC.BodyLifecycle.BeginStartupBodyCleanup(now, true)
        T.equal(
            PNC.BodyLifecycle.InterceptLoadedShell(
                earlyNaked,
                "test_early_zombie_update"
            ),
            false,
            "early zombie lane preserves an anonymous naked zombie"
        )
        T.equal(earlyNaked.wasRemoved(), false,
            "anonymous naked zombie was preserved")
        T.equal(directSafetyApplications, 1,
            "only identified shells made harmless before removal")
        local synchronous = PNC.BodyLifecycle.RunStartupBodyCleanupNow(
            now,
            "test_world_ready",
            true
        )
        T.equal(synchronous.complete, true,
            "world-ready cleanup completed synchronously")
    end)

    T.test("persistence_follow_travel", function()
        -- uses shared kernel T
        local dirtyReason

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do
                result[key] = copy(item)
            end
            return result
        end

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_TRAVEL = "travel",
            },
            Core = {
                Now = function() return 10 end,
                DeepCopy = copy,
            },
            Identity = {
                ApplyRecordIdentity = function() end,
            },
            Registry = {
                MarkDirty = function(_, reason)
                    dirtyReason = reason
                end,
            },
            Journals = {
                RemoveNPC = function() end,
            },
            Persistence = {
                Internal = {
                    sanitizeCorpse = function() return nil end,
                    sanitizeSocial = function() return {} end,
                    sanitizeStamina = function() end,
                },
                RebuildRuntime = function(record)
                    record.runtime = {}
                    return record
                end,
                Repairs = {
                    Apply = function() end,
                },
            },
            Travel = {
                Model = {
                    Normalize = function(raw)
                        return copy(raw)
                    end,
                    IsActive = function(journey)
                        return journey and journey.state == "en_route"
                    end,
                },
                Service = {
                    WorldHour = function() return 10 end,
                },
            },
        }

        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Persistence/PNC_Persistence_DeserializeFinalization.lua"))

        local follower = {
            id = "follower",
            alive = true,
            x = 7400,
            y = 6100,
            z = 0,
            orderSpec = { kind = "follow", ownerUsername = "owner" },
        }
        local followerRaw = {
            travel = {
                state = "en_route",
                journeyId = "journey:stale-home",
                destination = { x = 7000, y = 5000, z = 0 },
            },
        }
        local restoredFollower = PNC.Persistence.Internal.FinalizeDeserializedRecord(
            follower,
            followerRaw,
            {},
            { skillLevelDeltas = {}, skillXP = {} }
        )
        T.falsy(restoredFollower.travel,
            "load must retire travel attached to a persisted Follow order")
        T.equal(restoredFollower.orderSpec.kind, "follow",
            "load must preserve the persisted Follow order")
        T.equal(restoredFollower.x, 7400,
            "load must preserve the persisted abstract x position")
        T.equal(restoredFollower.y, 6100,
            "load must preserve the persisted abstract y position")
        T.equal(dirtyReason, "follow_travel_reconciled",
            "load repair must mark the stale route for persistence cleanup")

        local traveler = {
            id = "traveler",
            alive = true,
            x = 10,
            y = 20,
            z = 0,
            orderSpec = { kind = "guard" },
        }
        local travelerRaw = {
            travel = {
                state = "en_route",
                journeyId = "journey:valid-travel",
                destination = { x = 100, y = 200, z = 0 },
            },
        }
        local restoredTraveler = PNC.Persistence.Internal.FinalizeDeserializedRecord(
            traveler,
            travelerRaw,
            {},
            { skillLevelDeltas = {}, skillXP = {} }
        )
        T.truthy(restoredTraveler.travel,
            "load must retain active travel for non-follow orders")
        T.equal(restoredTraveler.orderSpec.kind, "travel",
            "active travel remains the movement owner for non-follow orders")
        T.equal(restoredTraveler.orderSpec.journeyId, "journey:valid-travel",
            "active travel order points at the restored journey")
    end)

    T.test("persistence_repairs", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local warnings = {}

        PNC = {
            Core = {
                LogWarn = function(message) warnings[#warnings + 1] = message end,
            },
            Persistence = { Internal = {} },
        }

        local Repairs = T.load(ROOT ..
            "Persistence/PNC_Persistence/PNC_Persistence_Repairs.lua")

        local calls = 0
        local changed, applied, failures
        Repairs.Register("test_scope", "normalize", 1, function(object)
            calls = calls + 1
            if object.value == 1 then return false, "already_normal" end
            object.value = 1
            return true, "normalized"
        end)

        local object = { value = 0, persistenceRepairVersions = {} }
        changed, applied, failures = Repairs.Apply("test_scope", object,
            { objectId = "object:1" })
        T.truthy(changed, "repair reports a state change")
        T.equal(applied, 1, "repair revision is applied")
        T.equal(failures, 0, "successful repair has no failures")
        T.equal(object.value, 1, "repair normalizes state")
        T.equal(calls, 1, "repair runs once")
        T.equal(object.persistenceRepairVersions.normalize, 1,
            "repair revision is recorded")

        Repairs.Register("test_scope", "normalize", 2, function(object, _, version)
            T.equal(version, 1, "next repair revision receives the prior version")
            object.value = 2
            return true, "normalized_again"
        end)
        changed, applied, failures = Repairs.Apply("test_scope", object,
            { objectId = "object:1" })
        T.truthy(changed, "new repair revision changes the state")
        T.equal(applied, 1, "new repair revision is applied")
        T.equal(failures, 0, "new repair revision has no failures")
        T.equal(object.value, 2, "new repair revision runs after the old revision")
        T.equal(object.persistenceRepairVersions.normalize, 2,
            "latest repair revision is recorded")

        changed, applied, failures = Repairs.Apply("test_scope", object,
            { objectId = "object:1" })
        T.falsy(changed, "applied repair is not rerun")
        T.equal(applied, 0, "no duplicate repair application")
        T.equal(failures, 0, "repeat apply has no failures")
        T.equal(calls, 1, "revision ledger prevents duplicate work")

        local failed = true
        Repairs.Register("test_scope", "retryable", 1, function()
            if failed then error("temporary repair failure") end
            return true, "retried"
        end)
        changed, applied, failures = Repairs.Apply("test_scope", object,
            { objectId = "object:1" })
        T.falsy(changed, "failed repair does not claim a change")
        T.equal(applied, 0, "failed repair does not advance revision")
        T.equal(failures, 1, "failed repair is reported")
        T.equal(object.persistenceRepairVersions.retryable, nil,
            "failed repair remains pending")
        T.equal(#warnings, 1, "failed repair is logged")

        failed = false
        changed, applied, failures = Repairs.Apply("test_scope", object,
            { objectId = "object:1" })
        T.truthy(changed, "retry succeeds")
        T.equal(applied, 1, "retry advances revision")
        T.equal(failures, 0, "successful retry has no failures")
        T.equal(object.persistenceRepairVersions.retryable, 1,
            "retried revision is recorded")

        local activity = {
            orderSpec = { kind = "facility_activity", taskLeaseId = "stale" },
            runtime = {
                facilityActivity = { taskLeaseId = "stale" },
                facilityDebugWork = { taskLeaseId = "stale" },
            },
            persistenceRepairVersions = {},
        }
        changed, applied, failures = Repairs.Apply("npc_record", activity,
            { objectId = "npc:activity" })
        T.truthy(changed, "facility activity repair changes stale state")
        T.equal(applied, 1, "facility repair revision is applied")
        T.equal(failures, 0, "facility repair has no failures")
        T.equal(activity.orderSpec, nil, "stale facility order is cleared")
        T.equal(activity.runtime.facilityActivity, nil,
            "stale facility runtime is cleared")
        T.equal(activity.runtime.facilityDebugWork, nil,
            "stale facility debug runtime is cleared")
        T.equal(activity.persistenceRepairVersions.facility_activity_runtime, 2,
            "facility repair revision is recorded")

        local normal = {
            orderSpec = { kind = "colony_home" },
            runtime = {}, persistenceRepairVersions = {},
        }
        changed, applied, failures = Repairs.Apply("npc_record", normal,
            { objectId = "npc:normal" })
        T.falsy(changed, "normal order does not change")
        T.equal(applied, 1, "normal record still records the repair revision")
        T.equal(normal.orderSpec.kind, "colony_home", "normal order is preserved")
    end)

    T.test("persistence_reset", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local warnings = 0
        PNC = {
            Core = {
                Now = function() return 42 end,
                LogWarn = function() warnings = warnings + 1 end,
            },
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
        }

        local Reset = T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Storage.lua")

        T.equal(Reset.Check(nil, 2), "empty_state", "missing root is first-run state")
        T.equal(Reset.Check({}, 2), "empty_state", "empty root is first-run state")
        T.equal(Reset.Check({ schemaVersion = 2, rows = {} }, 2, nil,
            function(value) return type(value.rows) == "table" end), nil,
            "current root is accepted")
        T.equal(Reset.Check({ schemaVersion = 1, rows = {} }, 2),
            "version_mismatch", "older root is rejected")
        T.equal(Reset.Check({ schemaVersion = 3, rows = {} }, 2),
            "version_mismatch", "future root is rejected")
        T.equal(Reset.Check({ schemaVersion = 2 }, 2, nil,
            function(value) return type(value.rows) == "table" end),
            "invalid_state", "malformed current root is rejected")

        local store = {}
        Reset.Mark(store, { schemaVersion = 1 }, 2, "version_mismatch", "smoke")
        T.equal(store.Dirty, true, "reset marks the owner dirty")
        T.equal(store.LastReset.fromVersion, 1, "reset keeps source version in runtime")
        T.equal(store.LastReset.toVersion, 2, "reset keeps target version in runtime")
        T.equal(warnings, 1, "reset emits one owner warning")

        Reset.Write("example", { schemaVersion = 1, stale = true })
        local written = Reset.Write("example", { schemaVersion = 2, rows = {} })
        T.equal(written, true, "reset rewrite succeeds")
        local rewritten = Reset.Read("example")
        T.equal(rewritten.stale, nil, "rewrite removes stale fields")
        T.equal(rewritten.schemaVersion, 2, "rewrite writes current version")

        PNC.Conversation = {}
        local History = T.load("ProjectHoomans", "server",
            "PNC/Conversation/PNC_ConversationHistory.lua")
        Reset.Write(History.MODDATA_KEY, { version = 0, entries = { stale = true } })
        History.Loaded = false
        History.Load()
        T.equal(History.Dirty, true, "history schedules a version reset")
        T.equal(History.LastReset.reason, "version_mismatch",
            "history records the reset reason")
        T.equal(History.Registry.entries.stale, nil,
            "history discards unsupported entries")
        History.Save(false)
        local savedHist = Reset.Read(History.MODDATA_KEY)
        T.equal(savedHist.version, History.VERSION,
            "history rewrites its current version")
        T.equal(savedHist.entries.stale, nil,
            "history rewrite contains no stale entries")
    end)

    T.test("persistence_scale", function()
        -- uses shared kernel T
        -- Reuse the real deterministic inventory bootstrap and its Kahlua checks.
        T.load("tests/support/seed_delta_fixture.lua")

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function approximateBytes(value, seen)
            local kind = type(value)
            local total = 0
            if kind == "nil" then return 0 end
            if kind == "boolean" then return 1 end
            if kind == "number" then return #tostring(value) end
            if kind == "string" then return #value end
            if kind ~= "table" then return 0 end
            seen = seen or {}
            if seen[value] then error("persistence payload contains a cycle") end
            seen[value] = true
            for key, item in pairs(value) do
                total = total + approximateBytes(key, seen)
                    + approximateBytes(item, seen) + 2
            end
            seen[value] = nil
            return total
        end

        PNC.Const.PERSISTENCE_VERSION = 10
        PNC.Const.DEFAULT_HP_MAX = 100
        PNC.Const.ROAM_DEFAULT_RADIUS = 6
        PNC.Const.ROAM_TARGET_RADIUS = 12
        PNC.Const.ROAM_REACHED_DISTANCE = 1
        PNC.Const.ROAM_PAUSE_MIN_MS = 2500
        PNC.Const.ROAM_PAUSE_MAX_MS = 7000
        PNC.Const.PRESENCE_ABSTRACT = "abstract"
        PNC.Const.PRESENCE_CORPSE = "corpse"
        PNC.Const.ORDER_PATROL = "patrol"
        PNC.Const.ORDER_TRAVEL = "travel"
        PNC.Const.TRAVEL_SCHEMA_VERSION = 1
        PNC.Const.TRAVEL_ROUTE_MAX_POINTS = 128
        PNC.Const.TRAVEL_METADATA_MAX_DEPTH = 3
        PNC.Const.TRAVEL_METADATA_MAX_ENTRIES = 64
        PNC.Const.TRAVEL_SPEED_WALK_TILES_PER_HOUR = 300
        PNC.Const.TRAVEL_SPEED_RUN_TILES_PER_HOUR = 480
        PNC.Const.TRAVEL_SPEED_VEHICLE_TILES_PER_HOUR = 1500
        PNC.Const.TRAVEL_ARRIVAL_RADIUS = 1
        PNC.Const.MAP_PRESENTATION_MAX_KNOWN_PLAYERS = 64
        PNC.Const.MAP_PRESENTATION_ROLE_MAX_LENGTH = 32
        PNC.Const.MAP_PRESENTATION_ICON_MAX_LENGTH = 64

        PNC.Core.Clamp = function(value, minimum, maximum)
            return math.max(minimum, math.min(maximum, value))
        end
        PNC.Core.Now = function() return 1000 end
        PNC.Identity.ApplyRecordIdentity = function(record, definition)
            record.identity = PNC.Core.DeepCopy(definition.identity or record.identity or {})
            record.identitySeed = definition.identitySeed or record.identitySeed
            record.archetypeID = definition.archetypeID or record.archetypeID
            record.name = definition.displayName or definition.name or record.name
        end
        T.load(ROOT .. "Needs/PNC_NeedsDefinitions.lua")
        T.load(ROOT .. "Needs/PNC_ConditionStats.lua")
        T.load(ROOT .. "Needs/PNC_PlayerNeedsModel.lua")
        PNC.Types = {
            NewRecord = function(definition)
                local record = {
                    id = tostring(definition.id),
                    name = definition.displayName or definition.name,
                    tacticalClass = definition.tacticalClass or "neutral",
                    x = definition.x or 0,
                    y = definition.y or 0,
                    z = definition.z or 0,
                    anchorX = definition.anchorX or definition.x or 0,
                    anchorY = definition.anchorY or definition.y or 0,
                    anchorZ = definition.anchorZ or definition.z or 0,
                    ownerUsername = definition.ownerUsername,
                    identitySeed = definition.identitySeed,
                    archetypeID = definition.archetypeID,
                    weaponMode = definition.weaponMode or "melee",
                    attackType = definition.attackType or "auto",
                    equipmentPoolID = definition.equipmentPoolID or "Default",
                    equipment = definition.equipment or {
                        worn = {},
                        attached = {},
                    },
                    patrolPoints = {},
                    health = {
                        current = 100,
                        max = 100,
                        state = "normal",
                        body = { wounds = {}, parts = {} },
                    },
                    persist = definition.persist ~= false,
                    alive = true,
                    runtime = {},
                    mapPresentation = PNC.MapPresentation
                        and PNC.MapPresentation.Normalize(definition.mapPresentation)
                        or nil,
                }
                record.vanillaTraits,
                    record.vanillaTraitsAuthored,
                    record.vanillaTraitsGenerationVersion =
                    PNC.PlayerNeedsModel.ResolveInitialTraits(
                        definition.vanillaTraits,
                        record.identitySeed,
                        record.archetypeID,
                        definition.vanillaTraitsAuthored
                    )
                return record
            end,
        }

        T.load(ROOT .. "Map/PNC_MapPresentation.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Route.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Providers.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Model.lua")

        T.load(ROOT .. "Persistence/PNC_Persistence.lua")

        local records = {}
        local payloads = {}
        local totalBytes = 0
        local partIDs = {
            "Head", "Neck", "Torso_Upper", "Torso_Lower", "Groin",
            "UpperArm_L", "UpperArm_R", "ForeArm_L", "ForeArm_R",
            "Hand_L", "Hand_R", "UpperLeg_L", "UpperLeg_R",
            "LowerLeg_L", "LowerLeg_R", "Foot_L", "Foot_R",
        }

        for npcIndex = 1, 100 do
            local id = "scale_npc_" .. tostring(npcIndex)
            local record = {
                id = id,
                name = "Scale NPC " .. tostring(npcIndex),
                identitySeed = 1000 + npcIndex,
                identity = {
                    seed = 1000 + npcIndex,
                    displayName = "Scale NPC " .. tostring(npcIndex),
                    survivor = {},
                },
                archetypeID = "Test",
                tacticalClass = "neutral",
                x = npcIndex,
                y = npcIndex * 2,
                z = 0,
                anchorX = npcIndex,
                anchorY = npcIndex * 2,
                anchorZ = 0,
                weaponMode = "melee",
                attackType = "auto",
                equipmentPoolID = "Default",
                equipment = { worn = {}, attached = {} },
                progression = {
                    skillLevelDeltas = {},
                    skillXP = {},
                },
                health = {
                    current = 90,
                    max = 100,
                    state = "normal",
                    body = {
                        wounds = {
                            Head = {
                                partId = "Head",
                                type = "scratch",
                                severity = 4,
                                damage = 4,
                                bleedingRate = 0.018,
                            },
                        },
                        wholeBodyAilments = {
                            starvation = { severity = 0.42 },
                            flu = { severity = 0.13 },
                        },
                        parts = {},
                    },
                },
                persist = true,
                alive = true,
                recruited = false,
                runtime = {
                    workSequence = {
                        phase = "GRAB_PENDING",
                        startedAt = 1234,
                    },
                },
                mapPresentation = {
                    visibility = "known",
                    knownBy = { scale_player = true },
                    roleTag = "trader",
                    iconID = "trader",
                },
            }
            PNC.PlayerNeedsModel.EnsureTraits(record)
            PNC.ConditionStats.EnsureTraits(record)
            record.generatedVanillaTraitIDs =
                PNC.PlayerNeedsModel.GetActiveTraitIDs(record)
            record.generatedDynamicTraitIDs =
                PNC.ConditionStats.GetActiveTraitIDs(record)
            for partIndex = 1, #partIDs do
                record.health.body.parts[partIDs[partIndex]] = {
                    current = partIDs[partIndex] == "Head" and 70 or 92,
                    max = 100,
                }
            end
            PNC.Inventory.CreateFromTemplate(record)
            record.travel = PNC.Travel.Model.New(record, {
                journeyId = "journey:scale:" .. tostring(npcIndex),
                ownerMod = "ScaleFixture",
                ownerRef = "mission:" .. tostring(npcIndex),
                destination = {
                    x = npcIndex + 300,
                    y = npcIndex * 2,
                    z = 0,
                },
                durationWorldHours = 1,
                metadata = { purpose = "scale_test" },
            }, 10)
            local acquired = {}
            for itemIndex = 1, 40 do
                acquired[itemIndex] = {
                    type = itemIndex % 2 == 0
                        and "Base.Bandage" or "Base.CustomLoot",
                    stack = 1,
                    itemState = {
                        quality = itemIndex % 5,
                        modData = {
                            source = "scale",
                            serial = itemIndex,
                        },
                    },
                }
            end
            T.truthy(PNC.Inventory.AddItems(
                record,
                acquired,
                "root",
                "scale_fixture"
            ))
            records[id] = record
            payloads[id] = PNC.Persistence.SerializeRecord(record)
            totalBytes = totalBytes + approximateBytes(payloads[id])
        end

        T.equal(PNC.Core.TableSize and PNC.Core.TableSize(payloads) or 100, 100,
            "scale payload count")
        local sample = payloads.scale_npc_1
        T.equal(sample.schemaVersion, 10, "scale schema version")
        T.equal(sample.vanillaTraits, nil,
            "generated vanilla traits are derived instead of persisted")
        T.equal(sample.vanillaTraitsAuthored, nil,
            "generated vanilla trait marker is omitted")
        T.equal(sample.dynamicTraits, nil,
            "generated custom traits are derived instead of persisted")
        T.equal(sample.dynamicTraitsAuthored, nil,
            "generated custom trait marker is omitted")
        T.equal(sample.identity.archetypeLabel, nil,
            "archetype label is derived from archetype id")
        T.equal(sample.persist, nil,
            "constant persisted flag is omitted")
        T.equal(sample.presenceState, nil,
            "presence is rebuilt from health and runtime state")
        T.equal(sample.jobPriorities, nil,
            "empty job priority overrides are omitted")
        T.equal(sample.inventory[1], 2, "NPC inventory schema")
        T.equal(sample.inventory[2], "BASELINE_DELTA", "NPC inventory mode")
        T.equal(sample.inventory[5][1], 1, "core delta schema")
        T.equal(sample.inventory.cachedWeight, nil, "derived used weight persisted")
        local logicalItems = 0
        for _, upsert in ipairs(sample.inventory[5][3] or {}) do
            local coreRecord = upsert[2]
            logicalItems = logicalItems + (tonumber(coreRecord[2]) or 0)
        end
        T.truthy(logicalItems >= 40, "acquired logical item count")
        T.equal(sample.health.body.partBase, 92, "body-part baseline")
        T.equal(sample.health.body.parts.Head, 70, "body-part override")
        T.equal(sample.health.body.wholeBodyAilments.starvation, 420,
            "whole-body starvation severity is compacted")
        T.equal(sample.health.body.wholeBodyAilments.flu, 130,
            "future whole-body ailment is preserved")
        T.equal(sample.runtime, nil, "runtime state leaked into save")
        T.equal(sample.travel.ownerMod, "ScaleFixture", "travel owner persisted")
        T.equal(sample.travel.route.points[2].x, 301, "travel route persisted")
        T.truthy(totalBytes < 5 * 1024 * 1024,
            "100-NPC fixture exceeded the 5 MiB compact-save budget: "
                .. tostring(totalBytes))

        local restored = PNC.Persistence.DeserializeRecord(sample, "scale_npc_1")
        T.equal(restored.runtime.workSequence, nil,
            "work sequence runtime state is rebuilt instead of persisted")
        T.equal(restored.health.body.parts.Head.current, 70,
            "compact health override round trip")
        T.equal(restored.health.body.parts.Neck.current, 92,
            "compact health baseline round trip")
        T.near(restored.health.body.wholeBodyAilments.starvation.severity,
            0.42, 0.000001, "whole-body starvation round trip")
        T.near(restored.health.body.wholeBodyAilments.flu.severity,
            0.13, 0.000001, "future whole-body ailment round trip")
        T.equal(restored.travel.journeyId, "journey:scale:1",
            "journey id round trip")
        T.equal(restored.orderSpec.kind, "travel",
            "active journey order round trip")
        T.equal(restored.mapPresentation.roleTag, "trader",
            "map role round trip")
        T.equal(restored.mapPresentation.knownBy.scale_player, true,
            "map knowledge round trip")
        T.equal(restored.presenceState, PNC.Const.PRESENCE_ABSTRACT,
            "abstract presence is rebuilt after load")
        T.equal(restored.persist, true,
            "persist defaults to true after load")
        T.equal(table.concat(PNC.PlayerNeedsModel.GetActiveTraitIDs(restored), "|"),
            table.concat(records.scale_npc_1.generatedVanillaTraitIDs, "|"),
            "generated vanilla traits round trip")
        T.equal(table.concat(PNC.ConditionStats.GetActiveTraitIDs(restored), "|"),
            table.concat(records.scale_npc_1.generatedDynamicTraitIDs, "|"),
            "generated custom traits round trip")

        local legacyPayload = PNC.Core.DeepCopy(sample)
        legacyPayload.schemaVersion = 9
        legacyPayload.inventory.maxWeight = 999
        legacyPayload.inventory.cachedWeight = 888
        legacyPayload.vanillaTraits = {}
        legacyPayload.vanillaTraitsAuthored = nil
        legacyPayload.vanillaTraitsGenerationVersion = nil
        local legacyRecord = PNC.Persistence.DeserializeRecord(
            legacyPayload,
            "scale_npc_1"
        )
        T.equal(legacyRecord, nil, "unsupported NPC schema resets instead of migrating")
    end)

    T.test("persistence_v5", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local tables = {}
        ModData = {
            getOrCreate = function(key)
                tables[key] = tables[key] or {}
                return tables[key]
            end,
            get = function(key) return tables[key] end,
            add = function() error("Registry must update ModData tables in place") end,
            remove = function(key)
                local old = tables[key]
                tables[key] = nil
                return old
            end,
            getTableNames = function()
                local names = {}
                for key, _ in pairs(tables) do names[#names + 1] = key end
                return names
            end,
        }

        -- Project Zomboid's Kahlua environment does not expose Lua's global next().
        -- Keep it absent for the complete persistence/registry smoke path.
        next = nil

        GlobalModData = { save = function() end }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PNC = {
            Const = {
                MODDATA_KEY = "PNC_Core_Global",
                MODDATA_NPC_PREFIX = "PNC_npc",
                PERSISTENCE_VERSION = 5,
                STORAGE_LAYOUT_VERSION = 2,
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
                TableSize = function(value)
                    local count = 0
                    for _, _ in pairs(value or {}) do count = count + 1 end
                    return count
                end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            Persistence = {
                SerializeRecord = function(record)
                    return {
                        schemaVersion = 5,
                        recordRevision = record.recordRevision,
                        id = record.id,
                        persistedInventory = record.persistedInventory,
                    }
                end,
                DeserializeRecord = function(raw, fallbackID)
                    if raw.invalid then return nil end
                    return {
                        id = tostring(raw.id or fallbackID),
                        recordRevision = tonumber(raw.recordRevision) or 0,
                        persist = raw.persist ~= false,
                        persistedInventory = raw.persistedInventory,
                        runtime = {},
                    }
                end,
            },
        }

        T.load(ROOT .. "Registry/PNC_Registry.lua")

        PNC.Registry.Load()
        for i = 1, 500 do
            PNC.Registry.AddRecord({
                id = "npc_" .. tostring(i),
                recordRevision = 0,
                persist = true,
                x = 0,
                y = 0,
                z = 0,
                stamina = { current = 100 },
                persistedInventory = { revision = 0, summary = { revision = 0 } },
                runtime = {},
            })
        end

        local NPCShards = require "PNC/Core/Persistence/PNC_NPCShardStore"
        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"

        T.equal(PNC.Registry.FlushDirty(), 500, "initial dirty flush")
        local dir = PNC.Registry.GetStorageDirectory()
        T.equal(PNC.Core.TableSize(dir.records), 500, "directory pointer count")
        T.equal(dir.NPCs, nil, "directory contains no record bodies")
        T.truthy(NPCShards.GetCachedRecord("npc_1") and NPCShards.GetCachedRecord("npc_500"), "sharded NPC records missing")

        PNC.Registry.LiveByID.npc_1 = {
            isDead = function() return false end,
            getX = function() return 4 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
        }
        PNC.Registry.RefreshLivePositions(false)
        T.equal(PNC.Registry.DirtyByID.npc_1, nil,
            "continuous movement dirtied the record")
        T.equal(PNC.Registry.FlushDirty(), 1,
            "save-time position snapshot was not persisted")
        T.equal(PNC.Registry.DirtyByID.npc_1, nil,
            "position snapshot remained dirty after save")
        PNC.Registry.LiveByID.npc_1 = nil

        local badNpc2 = NPCShards.GetCachedRecord("npc_2")
        badNpc2.schemaVersion = 4
        NPCShards.PutRecord("npc_2", badNpc2)
        NPCShards.Flush(dir)
        PNC.Registry.Loaded = false
        PNC.Registry.Load()
        dir = PNC.Registry.GetStorageDirectory()
        T.equal(PNC.Registry.Data.npc_2, nil,
            "older per-NPC schema was not reset")
        T.equal(NPCShards.GetCachedRecord("npc_2"), nil,
            "reset per-NPC shard entry was retained")
        T.equal(dir.records.npc_2, nil,
            "reset per-NPC pointer was retained")
        T.equal(PNC.Registry.FlushDirty(), 0,
            "per-NPC reset did not serialize a replacement record")

        PNC.Registry.MarkDirty("npc_10", "health")
        PNC.Registry.MarkDirty("npc_20", "inventory")
        PNC.Registry.MarkDirty("npc_30", "position")
        T.equal(PNC.Registry.FlushDirty(), 3, "incremental dirty flush")
        T.equal(PNC.Registry.Get("npc_10").inventory, nil, "inventory hydrated unexpectedly")

        PNC.Registry.RemoveRecord("npc_20")
        dir = PNC.Registry.GetStorageDirectory()
        T.equal(dir.records.npc_20, nil, "pointer not removed")
        T.equal(NPCShards.GetCachedRecord("npc_20"), nil, "per-NPC shard record not removed")

        StoreManager.commitShard(NPCShards.STORE_META, nil, nil, function(w)
            w:beginSection(1, 0):writeValue({
                Version = 4,
                NPCs = {
                    old_a = { id = "old_a", recordRevision = 2 },
                    old_b = { id = "old_b", recordRevision = 3 },
                },
            })
        end)
        PNC.Registry.Loaded = false
        PNC.Registry.Load()
        dir = PNC.Registry.GetStorageDirectory()
        T.equal(PNC.Core.TableSize(PNC.Registry.Data), 0, "unsupported registry reset count")
        T.equal(dir.NPCs, nil, "unsupported legacy bodies retained")
        T.equal(PNC.Registry.FlushDirty(), 0, "unsupported registry reset flush count")
        T.equal(NPCShards.GetCachedRecord("old_a"), nil, "unsupported NPC record retained")
        T.equal(NPCShards.GetCachedRecord("old_b"), nil, "unsupported NPC record retained")

        StoreManager.commitShard(NPCShards.STORE_META, nil, nil, function(w)
            w:beginSection(1, 0):writeValue({
                Version = 4,
                layoutVersion = 2,
                NPCs = {
                    retry_a = { id = "retry_a", recordRevision = 1 },
                    retry_b = { id = "retry_b", recordRevision = 1, invalid = true },
                },
            })
        end)
        PNC.Registry.Loaded = false
        PNC.Registry.Load()
        dir = PNC.Registry.GetStorageDirectory()
        T.equal(PNC.Core.TableSize(PNC.Registry.Data), 0, "malformed registry reset count")
        T.equal(PNC.Registry.FlushDirty(), 0, "malformed registry reset flush count")
        T.equal(dir.NPCs, nil, "malformed legacy bodies retained")

        local retryRecord = {
            id = "retry_a", recordRevision = 0, persist = true,
            x = 0, y = 0, z = 0, runtime = {},
        }
        T.truthy(PNC.Registry.AddRecord(retryRecord), "failure fixture record added")
        T.equal(PNC.Registry.FlushDirty(), 1, "failure fixture record flushed")
        local originalSerialize = PNC.Persistence.SerializeRecord
        PNC.Persistence.SerializeRecord = function(record)
            if record.id == "retry_a" then error("intentional serialization failure") end
            return originalSerialize(record)
        end
        PNC.Registry.MarkDirty(retryRecord, "failure_test")
        T.equal(PNC.Registry.FlushDirty(), 0, "failed serialization counted as flushed")
        T.truthy(PNC.Registry.DirtyByID.retry_a, "failed serialization was removed from dirty set")
        PNC.Persistence.SerializeRecord = originalSerialize
        T.equal(PNC.Registry.FlushDirty(), 1, "retained dirty record did not retry")

        dir = PNC.Registry.GetStorageDirectory()
        NPCShards.PutRecord("orphan", { id = "orphan", schemaVersion = PNC.Const.PERSISTENCE_VERSION, recordRevision = 7 })
        NPCShards.Flush(dir)
        PNC.Registry.Loaded = false
        PNC.Registry.Load()
        dir = PNC.Registry.GetStorageDirectory()
        T.equal(PNC.Registry.Get("orphan"), nil, "unreferenced record was recovered")
        T.equal(dir.records.orphan, nil, "orphan pointer")
        T.equal(NPCShards.GetCachedRecord("orphan"), nil, "unreferenced NPC record was retained")
    end)

    T.test("presence_position_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local warnings = {}
        local registeredBody
        local dirtyDomain
        local spawn
        local spawnCount = 0
        local now = 1000
        local presenceWakeAt
        local scheduledAt
        local body = {
            DoZombieStats = function() end,
            setUseless = function() end,
        }
        local zombieList = {
            size = function() return 1 end,
            get = function() return body end,
        }
        local chunk = { loaded = true }
        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end
        local function makeSquare(vehicleIntersecting, objects, hasFloor)
            return {
                isFree = function() return true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isVehicleIntersecting = function() return vehicleIntersecting == true end,
                hasFloor = function() return hasFloor ~= false end,
                getObjects = function() return makeList(objects or {}) end,
                -- Return a fresh wrapper-shaped value on every call. The runtime can
                -- do the same for Java userdata, so settle identity must be coordinate
                -- based rather than Lua object based.
                getChunk = function() return { loaded = chunk.loaded } end,
            }
        end
        local clearSquare = makeSquare(false)
        local vehicleSquare = makeSquare(true)
        local barnSquare = makeSquare(false, {
            {
                isFloor = function() return false end,
                isTableSurface = function() return false end,
                getContainer = function() return {} end,
            },
        })
        local cell = {
            getGridSquare = function(_, x)
                if x == 1 then return vehicleSquare end
                if x == 2 then return barnSquare end
                return clearSquare
            end,
        }

        getCell = function() return cell end
        addZombiesInOutfit = function(x, y, z, _, outfit)
            spawnCount = spawnCount + 1
            spawn = { x = x, y = y, z = z, outfit = outfit }
            return zombieList
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MATERIALIZE_DISTANCE = 40,
                ABSTRACT_DISTANCE = 50,
                MATERIALIZE_CHUNK_SETTLE_MS = 0,
                MATERIALIZE_CHUNK_RETRY_MS = 250,
                MATERIALIZE_NEIGHBOR_RADIUS = 1,
                MATERIALIZE_SAFE_RADIUS = 8,
                MATERIALIZE_MAX_PER_TICK = 10,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                GetNearestPlayerPosition = function() return { distSq = 0 } end,
                LogWarn = function(message) warnings[#warnings + 1] = message end,
                LogRecordDebug = function() end,
            },
            Registry = {
                GetLiveZombie = function() return nil end,
                RegisterLiveZombie = function(_, value) registeredBody = value end,
                MarkDirty = function(_, domain) dirtyDomain = domain end,
            },
            Health = {
                Update = function() end,
            },
            Animation = {
                ApplyLiveSetup = function() end,
                Apply = function() end,
            },
            Visuals = {
                ApplyHumanVisuals = function() end,
            },
            Equipment = {
                Apply = function() end,
            },
            PathService = {},
            ZombieAggro = {},
            Network = {
                BroadcastRecord = function() end,
            },
            Inventory = {
                EnsureRecordInventory = function() end,
            },
            SimulationClock = {
                Wake = function(_, key, dueAt)
                    if key == "presence" then
                        presenceWakeAt = dueAt
                    end
                end,
            },
            Scheduler = {
                Schedule = function(_, dueAt)
                    scheduledAt = dueAt
                end,
            },
        }

        T.load(ROOT .. "Pathing/PNC_TraversalQuery.lua")
        T.load(ROOT .. "Presence/PNC_MaterializationSafety.lua")
        T.load(ROOT .. "Presence/PNC_Presence.lua")

        local passengerRecord = {
            alive = true,
            presenceState = "abstract",
            x = 0,
            y = 0,
            z = 0,
            runtime = {
                vehiclePassenger = { active = true, vehicleId = "vehicle:7", seat = 1 },
            },
        }
        T.equal(
            PNC.Presence.ShouldMaterialize(passengerRecord),
            false,
            "abstract vehicle passenger stays bodyless"
        )

        local record = {
            id = "saved_vehicle_stuck",
            name = "Saved Vehicle Stuck",
            alive = true,
            presenceState = "abstract",
            x = 1.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }

        local materialized = PNC.Presence.Materialize(record, "range_enter")
        T.equal(materialized, body, "saved NPC materialized")
        T.equal(registeredBody, body, "repaired body registered")
        T.equal(spawn.x, 0.5, "vehicle-stuck spawn repaired x")
        T.equal(spawn.y, 0.5, "vehicle-stuck spawn repaired y")
        T.equal(spawn.outfit, "PNCShellCarrier",
            "PNC engine shell uses the durable carrier outfit")
        T.equal(record.x, spawn.x, "repaired record x")
        T.equal(record.presenceState, "live", "repaired record live")
        T.equal(record.runtime.positionRecovery.lastEvent, "materialize_relocate",
            "materialize recovery metadata")
        T.equal(record.runtime.positionRecovery.lastReason, "vehicle",
            "materialize recovery reason")
        T.equal(dirtyDomain, "position_recovery", "materialize recovery persisted")
        T.equal(#warnings, 1, "materialize recovery log count")
        T.truthy(
            string.find(warnings[1], "event=materialize_relocate", 1, true),
            "materialize recovery warning missing event"
        )

        local clearRecord = {
            id = "saved_clear",
            name = "Saved Clear",
            alive = true,
            presenceState = "abstract",
            x = 0.75,
            y = 0.75,
            z = 0,
            runtime = {},
        }
        materialized = PNC.Presence.Materialize(clearRecord, "range_enter")
        T.equal(materialized, body, "clear saved NPC materialized")
        T.equal(spawn.x, 0.75, "clear saved x preserved")
        T.equal(spawn.y, 0.75, "clear saved y preserved")
        T.equal(clearRecord.runtime.positionRecovery, nil, "clear saved NPC not repaired")
        T.equal(#warnings, 1, "clear materialization emitted no recovery log")

        local barnRecord = {
            id = "saved_barn_fixture",
            name = "Saved Barn Fixture",
            alive = true,
            presenceState = "abstract",
            x = 2.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }
        materialized = PNC.Presence.Materialize(barnRecord, "range_enter")
        T.equal(materialized, body, "barn-fixture NPC materialized")
        T.equal(spawn.x, 3.5, "barn-fixture spawn relocated x")
        T.equal(spawn.y, 0.5, "barn-fixture spawn relocated y")
        T.equal(
            barnRecord.runtime.positionRecovery.lastReason,
            "container_object",
            "barn-fixture recovery reason"
        )
        T.equal(#warnings, 2, "barn-fixture recovery logged once")

        PNC.Const.MATERIALIZE_CHUNK_SETTLE_MS = 1000
        now = 2000
        chunk.loaded = false
        local streamingRecord = {
            id = "streaming_chunk",
            name = "Streaming Chunk",
            alive = true,
            presenceState = "abstract",
            x = 0.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }
        local previousSpawnCount = spawnCount
        materialized = PNC.Presence.Materialize(streamingRecord, "range_enter")
        T.equal(materialized, nil, "first streaming attempt deferred")
        T.equal(spawnCount, previousSpawnCount, "deferred attempt created no body")
        T.equal(
            streamingRecord.runtime.materializationDeferredReason,
            "target_chunk_loading",
            "streaming defer reason"
        )
        T.equal(streamingRecord.runtime.materializeRetryAt, 2250, "streaming retry scheduled")
        T.equal(presenceWakeAt, 2250, "streaming presence lane wake scheduled")
        T.equal(scheduledAt, 2250, "streaming record retry scheduled")

        chunk.loaded = true
        now = 2250
        materialized = PNC.Presence.Materialize(streamingRecord, "range_enter")
        T.equal(materialized, nil, "newly loaded chunk begins settling")
        T.equal(
            streamingRecord.runtime.materializationDeferredReason,
            "target_chunk_settling",
            "newly loaded chunk settle reason"
        )

        now = 2750
        materialized = PNC.Presence.Materialize(streamingRecord, "range_enter")
        T.equal(materialized, nil, "partially settled chunk remains abstract")
        T.equal(spawnCount, previousSpawnCount, "settling attempts created no body")

        now = 3251
        materialized = PNC.Presence.Materialize(streamingRecord, "range_enter")
        T.equal(materialized, body, "settled chunk materialized")
        T.equal(spawnCount, previousSpawnCount + 1, "settled chunk created one body")
        T.equal(
            streamingRecord.runtime.materializationSafety,
            nil,
            "settled materialization state cleared"
        )
        T.equal(
            streamingRecord.runtime.materializationDeferredReason,
            nil,
            "settled defer reason cleared"
        )

        now = 4000
        local explicitRecord = {
            id = "explicit_live_spawn",
            name = "Explicit Live Spawn",
            alive = true,
            presenceState = "abstract",
            x = 0.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }
        previousSpawnCount = spawnCount
        materialized = PNC.Presence.Materialize(explicitRecord, "force_live_spawn")
        T.equal(materialized, body, "explicit live spawn bypasses range settle delay")
        T.equal(spawnCount, previousSpawnCount + 1, "explicit live spawn created one body")

        now = 5000
        local movingRecord = {
            id = "moving_in_settling_chunk",
            name = "Moving In Settling Chunk",
            alive = true,
            presenceState = "abstract",
            x = 0.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }
        previousSpawnCount = spawnCount
        materialized = PNC.Presence.Materialize(movingRecord, "range_enter")
        T.equal(materialized, nil, "moving NPC begins chunk settle")
        T.equal(
            movingRecord.runtime.materializationSafety.readySince,
            5000,
            "moving NPC settle start recorded"
        )

        now = 5500
        movingRecord.x = 3.5
        materialized = PNC.Presence.Materialize(movingRecord, "range_enter")
        T.equal(materialized, nil, "same-chunk movement remains settling")
        T.equal(
            movingRecord.runtime.materializationSafety.readySince,
            5000,
            "same-chunk movement preserves settle start"
        )

        now = 6001
        movingRecord.x = 8.5
        materialized = PNC.Presence.Materialize(movingRecord, "range_enter")
        T.equal(materialized, body, "moving abstract NPC materialized after settle")
        T.equal(spawnCount, previousSpawnCount + 1, "moving NPC created one body")
        T.equal(spawn.x, 8.5, "moving NPC uses latest abstract position")

        local failingRecord = {
            id = "spawn_exception_retry",
            name = "Spawn Exception Retry",
            alive = true,
            presenceState = "abstract",
            x = 0.5,
            y = 0.5,
            z = 0,
            runtime = {},
        }
        PNC.BodyLifecycle = {
            SpawnLiveBody = function()
                error("fixture_spawn_failure")
            end,
        }
        now = 7000
        materialized = PNC.Presence.Materialize(failingRecord, "force_live_spawn")
        T.equal(materialized, nil, "spawn exception remains abstract")
        T.equal(
            failingRecord.runtime.lifecycle.phase,
            "abstract",
            "spawn exception left a stale materializing phase"
        )
        T.equal(
            failingRecord.runtime.materializeRetryAt,
            7250,
            "spawn exception retry was scheduled"
        )
        T.equal(presenceWakeAt, 7250, "spawn exception woke presence lane")

        PNC.BodyLifecycle = {
            SpawnLiveBody = function() return body end,
            ClearEngineInvulnerability = function() return true end,
        }
        now = 7250
        materialized = PNC.Presence.Materialize(failingRecord, "force_live_spawn")
        T.equal(materialized, body, "failed spawn retried successfully")
        T.equal(
            failingRecord.runtime.lifecycle.phase,
            "live",
            "successful materialization did not mark lifecycle live"
        )
    end)

    T.test("profiler_moddata", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        getTimeInMillis = function() return now end
        local stores = {
            PNC_Core_Global = { records = { secret_dynamic_identifier_abcdefghijklmnopqrstuvwxyz = { revision = 2 } } },
            PNC_npc_secret_dynamic_identifier_abcdefghijklmnopqrstuvwxyz = {
                identity = { name = "redacted value" },
                inventory = { items = { item_123 = { fullType = "Base.Axe", modData = { custom = "large" } } } },
            },
            OtherMod_Data = { shouldNotAppear = true },
        }
        ModData = {
            getTableNames = function() return { "PNC_Core_Global", "PNC_npc_secret_dynamic_identifier_abcdefghijklmnopqrstuvwxyz", "OtherMod_Data" } end,
            get = function(name) return stores[name] end,
        }

        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        PsychopatzCore = { Storage = { StoreManager = StoreManager } }
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "DETAILED"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        Profiler.Start("DETAILED", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        }, { snapshotEnabled = false, capture = {
            performance = false, moddata = true, npc = true,
        } })

        PNC = {
            Registry = {
                StorageKeyForID = function() return "PNC_npc_secret_dynamic_identifier_abcdefghijklmnopqrstuvwxyz" end,
                Data = {
                    npc_one = {
                        name = "Alex Morgan",
                        inventory = {
                            items = { item_1 = { fullType = "Base.Hammer", stack = 1 } },
                            containers = { root = { items = { "item_1" } } },
                            equipped = { primary = "item_1" },
                            worn = { Back = "item_1" },
                            attached = { Belt = "item_1" },
                        },
                        runtime = { inventory = { nextItemSerial = 1, opLog = { { revision = 1 } } } },
                    },
                },
            },
        }

        local NPCShards = require "PNC/Core/Persistence/PNC_NPCShardStore"
        NPCShards.ResetCache()
        NPCShards.PutRecord("npc_one", {
            id = "npc_one",
            identity = { name = "redacted value" },
            inventory = { items = { item_123 = { fullType = "Base.Axe", modData = { custom = "large" } } } },
        })
        NPCShards.Flush({ layoutVersion = 1, schemaVersion = 1, directoryRevision = 1, records = {}, deathMarkers = {}, repairVersions = {} })

        local Analyzer = require "PNC/Integrations/PNC_PsychopatzModDataProfiler"
        local report = Analyzer.Scan(true)
        local Content = require "PNC/Integrations/PNC_PsychopatzModDataContent"
        local npcReport = Content.Scan()
        T.equal(report.persisted.npcShardRecords, 1, "Hoomans NPC shard records counted")
        T.truthy(report.persisted.modStorageCommits > 0, "ModStorage commits counted")
        T.equal(report.runtimeRecords.recordCount, 1, "runtime record count")
        T.equal(report.inventories.itemCount, 1, "inventory item count")
        T.equal(report.inventories.operationLogEntries, 1, "inventory op-log count")
        T.equal(npcReport.records[1].name, "Alex Morgan", "NPC display name")
        T.equal(npcReport.records[1].wornItems, 1, "NPC worn item count")
        T.equal(npcReport.records[1].equippedItems, 1, "NPC equipped item count")
        T.equal(npcReport.records[1].attachedItems, 1, "NPC attached item count")
        T.equal(npcReport.records[1].inventoryContainers, 1, "NPC container count")
        T.truthy(npcReport.records[1].runtimeContent.inventory, "runtime content missing")
        T.truthy(npcReport.records[1].persistedContent.inventory, "persisted content missing")
        T.truthy(report.persisted.estimatedBytes > 0, "persisted estimate missing")
        T.truthy(report.inventories.estimatedBytes > 0, "inventory estimate missing")
        T.equal(report.valuesRedacted, true, "report must redact values")
        T.equal(npcReport.limits.maxNPCs, 12,
            "periodic profiler NPC content limit")
        T.equal(npcReport.limits.maxNodesPerView, 120,
            "periodic profiler record node limit")
        Bootstrap.captureConfig = {
            mode = "DETAILED", enabled = { moddata = true, npc = true },
            npcScope = "selected", npcIDs = { "npc_one" },
            npcIntervalMs = 5000, modDataIntervalMs = 60000,
        }
        require "PNC/Integrations/PNC_PsychopatzNPCProfiler"
        local snapshot = Profiler.BuildSnapshot()
        T.truthy(snapshot.diagnostics["ProjectHoomans.modData"], "diagnostic missing from snapshot")
        T.equal(snapshot.diagnostics["ProjectHoomans.npcData"].records[1].id, "npc_one",
            "targeted NPC diagnostic missing")
        for _, item in ipairs(report.persisted.topPaths) do
            if string.find(item.path, "secret_dynamic_identifier", 1, true) then
                error("dynamic identifier leaked into diagnostic path")
            end
        end

        Profiler.Stop()
    end)

    T.test("return_home_pathing_recovery", function()
        -- Regression test for SP/MP return-home live pathing, walkable waypoint
        -- projection, intermediate pass-through radius, progressive stall recovery,
        -- and forced travel handoff abstraction.
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 50000
        local worldHours = 24.0

        isClient = function() return false end
        isServer = function() return true end

        PNC = {
            Const = {
                ORDER_TRAVEL = "travel",
                ORDER_FOLLOW = "follow",
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                TRAVEL_LIVE_MAX_DISTANCE = 64,
                TRAVEL_LIVE_PROGRESS_TIMEOUT_MS = 1000,
                TRAVEL_LIVE_RECOVERY_COOLDOWN_MS = 1000,
                TRAVEL_LIVE_MAX_RECOVERIES = 3,
                TRAVEL_LIVE_MAX_ESCALATIONS = 2,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                LogWarn = function() end,
                LogInfo = function() end,
            },
            OrderSystem = {
                SetOrder = function(rec, spec) rec.orderSpec = spec end,
            },
            Travel = {},
            Presence = { Internal = {} },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Model.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Projection.lua")
        PNC.Travel.Providers = {
            GetLiveMode = function() return "walk" end,
        }
        PNC.Travel.Service = {
            Internal = {
                ResolveRecord = function(r) return r end,
                WorldHour = function() return worldHours end,
                LogTravelDiag = function() end,
                MarkChanged = function() end,
            },
            Emit = function() end,
            SetState = function(rec, st, reason)
                rec.travel.state = st
                rec.travel.lastStateReason = reason
            end,
            FailJourney = function(rec, reason)
                rec.travel.state = "cancelled"
                rec.travel.failureReason = reason
            end,
            SyncLivePosition = function() end,
            ReachCurrentWaypoint = function(rec)
                rec.travel.segmentIndex = (tonumber(rec.travel.segmentIndex) or 1) + 1
            end,
            EnsureArrivalHandled = function() end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Service/PNC_Travel_Service_Live.lua")

        -- Mock cell where (10652, 9380) is solid, (10653, 9380) is walkable
        local mockCell = {
            getGridSquare = function(_, x, y, z)
                local solid = (x == 10652 and y == 9380)
                return {
                    isSolid = function() return solid end,
                    isSolidTrans = function() return false end,
                    isFree = function() return not solid end,
                }
            end,
        }
        getCell = function() return mockCell end

        local rec = {
            id = "npc_return_1",
            alive = true,
            presenceState = "live",
            x = 10660.5, y = 9380.5, z = 0,
            runtime = {},
            travel = {
                journeyId = "j_home_1",
                ownerRef = "colony_return_home",
                state = "en_route",
                arrivalRadius = 1,
                segmentIndex = 1,
                distanceTotal = 30,
                distanceTravelled = 0,
                route = {
                    segments = {
                        { fromX = 10660, fromY = 9380, fromZ = 0, toX = 10652, toY = 9380, toZ = 0 },
                        { fromX = 10652, fromY = 9380, fromZ = 0, toX = 10640, toY = 9380, toZ = 0 },
                    },
                },
            },
        }

        -- 1. Solid intermediate waypoint projects onto walkable tile & gets >= 3.5 stopDistance
        local target1 = PNC.Travel.Service.GetCurrentTarget(rec)
        T.truthy(target1 ~= nil, "GetCurrentTarget returns projected target")
        T.equal(target1.x, 10653.5, "solid waypoint 10652,9380 projects to closest walkable tile 10653.5")
        T.equal(target1.y, 9380.5)
        T.truthy(target1.stopDistance >= 3.5, "intermediate corridor waypoint uses >= 3.5 pass-through stopDistance")

        -- 2. Progressive live stall recovery skips blocked intermediate waypoint on Recovery 2
        local fakeBody = {
            getX = function() return 10660 end,
            getY = function() return 9380 end,
            getZ = function() return 0 end,
            getCell = function() return mockCell end,
        }
        PNC.Travel.Service.CheckLiveProgress(rec, fakeBody, nowMs)
        nowMs = nowMs + 2000
        PNC.Travel.Service.CheckLiveProgress(rec, fakeBody, nowMs) -- Recovery 1: re-project & reset
        T.equal(rec.travel.segmentIndex, 1, "Recovery 1 stays on segment 1 after re-projecting")
        nowMs = nowMs + 2000
        PNC.Travel.Service.CheckLiveProgress(rec, fakeBody, nowMs) -- Recovery 2: skip blocked intermediate waypoint
        T.equal(rec.travel.segmentIndex, 2, "Recovery 2 skips blocked intermediate waypoint instead of looping")

        -- 3. Final segment retains tight arrivalRadius
        local target2 = PNC.Travel.Service.GetCurrentTarget(rec)
        T.equal(target2.stopDistance, 1, "final destination segment retains exact arrivalRadius")

        -- 4. Presence.ShouldAbstract hands off forced-handoff stalled journey beyond MATERIALIZE_DISTANCE
        --    even with a stale ambient runtime.target, while refusing if mid-swing (attackAction ~= nil)
        PNC.Presence.Internal.FindNearestPlayer = function() return { distSq = 35 * 35 } end
        PNC.Presence.IsOutsideLiveBodyEnvelope = function() return false end
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        rec.travel.handoffForced = true
        rec.runtime.target = { kind = "zombie" }
        T.equal(PNC.Presence.ShouldAbstract(rec, { distSq = 35 * 35 }), true,
            "forced travel handoff abstracts stalled traveler beyond MATERIALIZE_DISTANCE past stale target")
        T.equal(PNC.Presence.ShouldAbstract(rec, { distSq = 15 * 15 }), false,
            "forced travel handoff keeps live body while any player is within MATERIALIZE_DISTANCE")
        rec.runtime.attackAction = { active = true }
        T.equal(PNC.Presence.ShouldAbstract(rec, { distSq = 35 * 35 }), false,
            "actively swinging NPC is not abstracted mid-attack")

        getCell = nil
    end)

    T.test("roster_portrait_codec", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = { Core = {} }
        require "PNC/Core/Identity/PNC_Identity"
        local identity = require "PNC/Core/Identity/PNC_Identity_Portrait"
        local codec = require "PNC/Core/Networking/PNC_RosterPortraitCodec"

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[key] = copy(child) end
            return output
        end
        PNC.Core.DeepCopy = copy

        local function compare(expected, actual, path)
            T.equal(type(actual), type(expected), path .. " type")
            if type(expected) == "table" then
                for key, value in pairs(expected) do
                    compare(value, actual[key], path .. "." .. tostring(key))
                end
                for key, _ in pairs(actual) do
                    T.truthy(expected[key] ~= nil, path .. " unexpected key " .. tostring(key))
                end
            else
                T.equal(actual, expected, path)
            end
        end

        local itemType = "RadioTraders.RTAlienSkinny_Costume"
        local source = {
            identitySeed = 1376740512,
            isFemale = false,
            appearance = {
                outfitMode = "none", skinTexture = "MaleBody03", hairStubble = false,
                chestHair = false, hairModel = "Short",
                outfitItemSpecs = {
                    { type = itemType, wornSlot = "fixture:costume",
                        itemState = { metadata = { customColor = false, enabled = true,
                            values = { 0, 1.1234567890123457, "variant-id" } } } },
                },
            },
            equipment = {
                worn = { ["fixture:costume"] = itemType },
                wornVisuals = {
                    ["fixture:costume"] = {
                        fullType = itemType, baseTexture = 0, textureChoice = 2,
                        hue = 0.12345678901234566, decal = "fixture:decal", modelIndex = 3,
                        customColor = true,
                        tint = { r = 0.23456789012345678, g = 0.6, b = 0.9, a = 1 },
                        color = { r = 0.71234567890123456, g = 0.2, b = 0.4, a = 0.8 },
                    },
                },
            },
        }
        local populated = identity.NormalizePortraitSummary(source)
        local packed = assert(codec.Pack(populated))
        compare(populated, codec.Unpack(packed), "resolved projection")
        T.equal(source.identitySeed, 1376740512, "identity input still immutable")

        source.equipment.worn["fixture:costume"] = nil
        source.equipment.wornVisuals["fixture:costume"] = nil
        source.appearance.outfitItemSpecs = {}
        local cleared = identity.NormalizePortraitSummary(source)
        compare(cleared, codec.Unpack(assert(codec.Pack(cleared))), "explicit empty clothing")
        T.equal(codec.Unpack(packed).equipment.worn["fixture:costume"], itemType, "prior output isolated")

        local oldCodec = copy(packed)
        oldCodec.a.future = "unsupported"
        T.equal(codec.Unpack(oldCodec), nil, "unknown wire fields trigger resolved repair")
        local futureProjection = copy(populated)
        futureProjection.appearance.future = "unsupported"
        T.equal(codec.Pack(futureProjection), nil, "unknown projection field uses full transport")

        -- A fixed-field transform preserves the authoritative ID and ordinal even
        -- without local definitions. A real renderer must still load the asset and
        -- validate the mapping before claiming native visual parity.
        local localVariants = { "VariantC", "VariantB", "VariantA" }
        local serverVariants = { "VariantA", "VariantB", "VariantC" }
        T.truthy(localVariants[3] ~= serverVariants[3], "fixture changes visual meaning at same index")
        T.equal(codec.Unpack(packed).equipment.wornVisuals["fixture:costume"].textureChoice,
            2, "representation cannot rewrite ordinal for mismatched catalog")
        T.equal(codec.Unpack(packed).equipment.worn["fixture:costume"], itemType,
            "missing client asset leaves authoritative type intact")
        local patch = require "PNC/Core/Networking/PNC_RosterPortraitPatch"
        local old = copy(populated)
        local target = copy(cleared)
        old.appearance.hairStubble = true
        old.appearance.beardModel = "Old"
        target.appearance.hairModel = "New"
        local changes = assert(patch.Create(old, target))
        local operation = {}
        for _, change in ipairs(changes) do
            operation[change.field] = change.op
        end
        T.equal(operation.hairStubble, "default", "restore schema default")
        T.equal(operation.beardModel, "clear", "clear optional appearance field")
        T.equal(operation.hairModel, "set", "set explicit appearance field")
        T.equal(operation.worn, "clear", "remove a visible wearable slot")
        compare(target, patch.Apply(old, changes), "patched projection")
        T.equal(old.equipment.worn["fixture:costume"], itemType, "atomic patch leaves baseline untouched")
        T.equal(patch.Create(target, copy(target)), nil, "unchanged projection emits no patch")
        T.equal(patch.Apply(old, { changes[1], changes[1] }), nil, "duplicate operation rejects atomically")
        T.equal(patch.Apply(old, { { group = "appearance", field = "identitySeed", op = "set", value = 1 } }),
            nil, "immutable identity cannot be patched")
        target.identitySeed = 777
        T.equal(patch.Create(old, target), nil, "identity differences require full resolved fallback")
        local invalid = copy(packed)
        invalid.a.h = {}
        T.equal(codec.Unpack(invalid), nil, "packed leaf type is validated")
        local invalidRaw = copy(old)
        invalidRaw.appearance.hairModel = {}
        T.falsy(codec.ValidateResolved(invalidRaw), "resolved leaf type is validated")
        T.equal(patch.Apply(old, {
            { group = "appearance", field = "hairStubble", op = "set", value = {} },
        }), nil, "patch leaf type is validated")
        T.equal(patch.Apply(old, {
            { group = "equipment", field = "worn", slot = "Hat", op = "set", value = false },
        }), nil, "patch worn slot type is validated")
        local omitted = copy(old)
        omitted.appearance.hairStubble = nil
        T.equal(patch.Create(old, omitted), nil, "generator cannot erase normalized required default")
    end)

    T.test("seed_delta", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local COMMON_ROOT = T.path("ProjectHoomans", "common_lua", "")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        local CORE_ROOT = T.path("PsychopatzCore", "common", "")

        T.addPackagePaths()

        local skillBias = { Strength = { min = 2, max = 2 } }
        local loadout = {
            bagChoices = {},
            supplies = {
                { key = "tmpl:supply:medical_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "root" },
            },
        }

        PsychopatzCore = {
            Actors = {
                Archetypes = {
                    Has = function() return true end,
                    ResolvePlan = function(_, _, opts)
                        local items = {}
                        for i = 1, #loadout.supplies do items[#items + 1] = loadout.supplies[i] end
                        local counts = {}
                        for _, s in ipairs((opts and opts.startingItems) or {}) do
                            local key = s.templateKey or s.key
                            if not key then
                                local ft = tostring(s.type or s.fullType or "unknown")
                                counts[ft] = (counts[ft] or 0) + 1
                                key = ft .. ":" .. tostring(counts[ft])
                            end
                            items[#items + 1] = {
                                key = "tmpl:unique:" .. tostring(key),
                                type = s.type or s.fullType,
                                stack = s.stack or s.quantity,
                                preferredContainer = s.preferredContainer,
                            }
                        end
                        return { starterItems = items, weaponMode = "melee" }
                    end,
                },
            },
        }

        PNC = {
            Const = { INVENTORY_OPLOG_MAX = 32, GENERATOR_VERSION = 1 },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
                    return output
                end,
                LogWarn = function()
                    PNC.KeyWarningCount = (PNC.KeyWarningCount or 0) + 1
                end,
            },
            Sandbox = {
                NPCMeleeWeaponSpawnChance = function() return 0 end,
                NPCRangedWeaponSpawnChance = function() return 0 end,
            },
            Identity = {
                NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
                MixSeed = function(seed, salt)
                    local value = tonumber(seed) or 1
                    for i = 1, #tostring(salt) do value = (value * 33 + string.byte(tostring(salt), i)) % 2147483646 end
                    return math.max(1, value)
                end,
                Index = function(seed, salt, count)
                    if count <= 0 then return 1 end
                    return (PNC.Identity.MixSeed(seed, salt) % count) + 1
                end,
                Range = function(seed, salt, low, high)
                    return low + (PNC.Identity.MixSeed(seed, salt) % ((high - low) + 1))
                end,
                RollAppearance = function() return { outfitItems = {} } end,
            },
            Archetypes = {
                Get = function()
                    return { id = "Test", skillBias = skillBias, loadout = loadout }
                end,
            },
            SkillCatalog = { GetAllSkillIDs = function() return { "Strength" } end },
            Equipment = {
                NormalizeLoadoutSpec = function(value)
                    value = value or {}
                    value.worn = value.worn or {}
                    value.attached = value.attached or {}
                    return value
                end,
            },
            UniqueNPCs = {
                GetInventoryTemplate = function(id)
                    if id ~= "unique:test:v1" then return nil end
                    return {
                        id = id,
                        version = 1,
                        items = {
                            { templateKey = "money", type = "Base.Money", stack = 1000 },
                            { type = "Base.Crowbar", stack = 1 },
                        },
                    }
                end,
            },
        }

        T.load(ROOT .. "Skills/PNC_Skills.lua")
        T.load(ROOT .. "Inventory/PNC_Inventory.lua")
        T.equal(type(PNC.Inventory.Internal.CorePhysicalAdapter), "table",
            "physical inventory adapter loads with the bridge")
        T.equal(type(PNC.Inventory.CoreBridge.captureLoose), "function",
            "bridge keeps its loose capture contract")
        T.equal(type(PNC.Inventory.CoreBridge.materializeItem), "function",
            "bridge keeps its item materialization contract")
        T.equal(type(PNC.Inventory.CaptureLooseInventory), "function",
            "inventory keeps its public physical capture API")

        local oversizedState = {
            customName = string.rep("x", 1100),
            unsupported = { nested = true },
            modData = {},
        }
        for stateIndex = 1, 70 do
            oversizedState.modData["key_" .. tostring(stateIndex)] = stateIndex
        end
        oversizedState.modData.nested = { rejected = true }
        local sanitizedState = PNC.Inventory.SanitizeItemState(oversizedState)
        local sanitizedKeyCount = 0
        for _, _ in pairs(sanitizedState.modData or {}) do
            sanitizedKeyCount = sanitizedKeyCount + 1
        end
        T.equal(sanitizedKeyCount, 64, "portable modData key bound")
        T.equal(#sanitizedState.customName, 1024, "portable string bound")
        T.equal(sanitizedState.unsupported, nil, "unsupported item state survived")
        T.equal(sanitizedState.modData.nested, nil, "nested modData survived")

        local record = {
            id = "npc_delta",
            identitySeed = 42,
            archetypeID = "Test",
            tacticalClass = "colonist",
            weaponMode = "melee",
            recruited = true,
            progression = { skillLevelDeltas = { Strength = 2 }, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }

        local oldBase = PNC.Skills.GetBaseLevel(record, "Strength")
        T.equal(PNC.Skills.GetLevel(record, "Strength"), math.min(10, oldBase + 2), "skill delta")
        T.equal(PNC.Skills.GetLevel(record.id, "Strength"), 0, "skill lookup accepted record id")

        local malformedProgress = {
            identitySeed = 42,
            archetypeID = "Test",
            tacticalClass = "colonist",
            weaponMode = "melee",
            progression = "legacy-invalid",
        }
        PNC.Skills.GetLevel(malformedProgress, "Strength")
        T.equal(type(malformedProgress.progression), "table", "invalid progression was not normalized")
        malformedProgress.progression.skillXP = 12
        malformedProgress.progression.skillLevelDeltas = "invalid"
        PNC.Skills.GetLevel(malformedProgress, "Strength")
        T.equal(type(malformedProgress.progression.skillXP), "table", "invalid skill XP map was not normalized")
        T.equal(type(malformedProgress.progression.skillLevelDeltas), "table", "invalid skill delta map was not normalized")

        PNC.AuthoredSkillRecord = {
            id = "npc_authored_skill",
            identitySeed = 42,
            archetypeID = "Test",
            tacticalClass = "colonist",
            weaponMode = "melee",
            skillBaseLevels = { Strength = 10 },
            progression = { skillLevelDeltas = {}, skillXP = {} },
        }
        T.equal(PNC.Skills.GetBaseLevel(PNC.AuthoredSkillRecord, "Strength"), 10,
            "authored starting skill level")
        T.equal(PNC.Skills.GetLevel(PNC.AuthoredSkillRecord, "Strength"), 10,
            "authored starting skill survives level lookup")

        skillBias.Strength = { min = 5, max = 5 }
        local newBase = PNC.Skills.GetBaseLevel(record, "Strength")
        T.equal(PNC.Skills.GetLevel(record, "Strength"), math.min(10, newBase + 2), "skill automatic rebase")

        local inventory = PNC.Inventory.CreateFromTemplate(record)
        local seedOnly = PNC.Inventory.Serialize(record)
        T.equal(seedOnly[2], "SEED_ONLY", "unchanged baseline persistence mode")
        T.equal(seedOnly[5], nil, "seed-only inventory persisted a delta")
        local bandageID
        for id, item in pairs(inventory.items) do
            if item.templateKey == "tmpl:supply:medical_bandage" then bandageID = id end
        end
        T.truthy(bandageID, "stable template key missing")
        T.truthy(PNC.Inventory.ApplyDelta(record, {
            { op = "remove", itemID = bandageID },
            { op = "add", item = { id = "loot_1", type = "Base.CustomLoot", container = "root" } },
        }, "test"), "inventory delta failed")

        local firstDelta = PNC.Inventory.BuildDeltaPayload(record, 0)
        T.equal(firstDelta.inventoryRevision, 1, "first delta revision")
        T.equal(#firstDelta.ops, 2, "first delta operation count")
        T.equal(firstDelta.summary.itemCount, 1, "first delta summary item count")

        T.truthy(PNC.Inventory.ApplyDelta(record, {
            { op = "update", itemID = "loot_1", stack = 3, cond = 0.75, ammoCount = 0 },
        }, "test_update"), "inventory update failed")

        local secondDelta = PNC.Inventory.BuildDeltaPayload(record, 1)
        T.equal(secondDelta.inventoryRevision, 2, "second delta revision")
        T.equal(#secondDelta.ops, 1, "second delta operation count")
        local fullPayload = PNC.Inventory.BuildFullPayload(record)
        T.equal(fullPayload.items.loot_1.stack, 3, "full payload stack")
        T.equal(fullPayload.items.loot_1.cond, 0.75, "full payload condition")
        T.equal(fullPayload.items.loot_1.ammoCount, 0, "full payload magazine state")
        T.truthy(PNC.Inventory.ApplyDelta(record, {
            { op = "add", item = { id = "fallback_1", type = "Base.HuntingKnife", container = "root" } },
        }, "test_fallback_add"), "fallback weapon add failed")
        local equipped, equipReason = PNC.Inventory.EquipPrimary(record, "fallback_1", "test_equip")
        T.equal(equipped, true, "primary equipment mutation")
        T.equal(equipReason, "equipped_primary", "primary equipment mutation reason")
        T.equal(record.inventory.equipped.primary, "fallback_1", "primary equipment slot")
        T.equal(record.inventory.items.fallback_1.equipSlot, "primary", "primary item slot")
        T.equal(PNC.Inventory.SetFavorite(
            record, "fallback_1", true, "test_favorite"
        ), true, "favorite mutation")
        T.equal(record.inventory.items.fallback_1.fav, true, "favorite item state")
        local equipDelta = PNC.Inventory.BuildDeltaPayload(record, 3)
        T.equal(equipDelta.inventoryRevision, 5, "equipment delta revision")
        T.equal(equipDelta.ops[1].op, "equip", "equipment delta operation")
        T.equal(equipDelta.ops[1].itemID, "fallback_1", "equipment delta item")
        T.equal(equipDelta.ops[2].op, "update", "favorite delta operation")
        T.equal(equipDelta.ops[2].fav, true, "favorite delta value")
        T.equal(equipDelta.equipment.primaryFullType, "Base.HuntingKnife",
            "delta carries authoritative equipment summary")
        local locked, lockReason = PNC.Inventory.SetInteractionLocked(
            record,
            "loot_1",
            true,
            "quest_item",
            "test_interaction_lock"
        )
        T.equal(locked, true, "interaction lock mutation")
        T.equal(lockReason, "interaction_locked", "interaction lock reason")
        local lockDelta = PNC.Inventory.BuildDeltaPayload(record, 5)
        T.equal(lockDelta.inventoryRevision, 6, "interaction lock delta revision")
        T.equal(lockDelta.ops[1].op, "update", "interaction lock delta operation")
        T.equal(lockDelta.ops[1].interactionLocked, true,
            "interaction lock delta state")
        T.equal(lockDelta.ops[1].interactionLockReason, "quest_item",
            "interaction lock delta reason")
        local weightState = PNC.Inventory.GetWeightState(record)
        T.truthy(weightState.usedWeight > 0, "weight cache was not rebuilt")
        T.truthy(weightState.remainingWeight >= 0, "remaining weight is invalid")

        local identityCardID
        for itemID, item in pairs(record.inventory.items) do
            if item.templateKey == "tmpl:identity_card:0" then
                identityCardID = itemID
                break
            end
        end
        T.equal(identityCardID, nil, "identity-card template stays metadata-only")
        T.equal(PNC.Inventory.BuildFullPayload(record).identityMetadata.npcId, record.id,
            "identity metadata survives full payload construction")

        local saved = PNC.Inventory.Serialize(record)
        T.equal(saved[1], 2, "NPC inventory schema")
        T.equal(saved[2], "BASELINE_DELTA", "NPC persistence mode")
        T.equal(saved[4].generatorVersion, 1, "generator version")
        T.equal(saved[5][1], 1, "core delta schema")

        PNC.UniqueTemplateRecord = {
            id = "npc_unique_template",
            identitySeed = 77,
            archetypeID = "Test",
            tacticalClass = "colonist",
            weaponMode = "melee",
            recruited = true,
            inventoryTemplateRef = "unique:test:v1",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.UniqueTemplateInventory = PNC.Inventory.CreateFromTemplate(
            PNC.UniqueTemplateRecord
        )
        PNC.UniqueTemplateMoney = nil
        for _, item in pairs(PNC.UniqueTemplateInventory.items) do
            if item.type == "Base.Money" then PNC.UniqueTemplateMoney = item end
        end
        T.truthy(PNC.UniqueTemplateMoney, "unique inventory template item missing")
        T.equal(PNC.UniqueTemplateMoney.stack, 1000, "unique inventory template stack")
        T.equal(PNC.UniqueTemplateMoney.templateKey, "tmpl:unique:money",
            "unique inventory template key")
        PNC.UniqueLegacyBandage = nil
        for _, item in pairs(PNC.UniqueTemplateInventory.items) do
            if item.type == "Base.Crowbar" then PNC.UniqueLegacyBandage = item end
        end
        T.truthy(PNC.UniqueLegacyBandage, "legacy unique inventory item missing")
        T.equal(PNC.UniqueLegacyBandage.templateKey, "tmpl:unique:Base.Crowbar:1",
            "legacy unique inventory item receives one deterministic key")
        T.equal(PNC.KeyWarningCount or 0, 0,
            "legacy template key repair does not emit a warning")
        PNC.UniqueTemplateSaved = PNC.Inventory.Serialize(PNC.UniqueTemplateRecord)
        T.equal(PNC.UniqueTemplateSaved[2], "SEED_ONLY", "unique unchanged baseline mode")
        T.equal(PNC.UniqueTemplateSaved[4].templateRef, "unique:test:v1",
            "unique inventory template reference persisted")

        PNC.CanonicalTemplateRecord = {
            id = "npc_canonical_template",
            identitySeed = 88,
            archetypeID = "Test",
            inventoryAuthority = "canonical",
            startingItems = {
                { key = "authored_pistol", type = "Base.Pistol", stack = 1 },
                { type = "Base.Bandage", stack = 1 },
            },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.CanonicalTemplateInventory = PNC.Inventory.CreateFromTemplate(
            PNC.CanonicalTemplateRecord
        )
        PNC.CanonicalAuthoredItem = nil
        PNC.CanonicalLegacyItem = nil
        for _, item in pairs(PNC.CanonicalTemplateInventory.items) do
            if item.type == "Base.Pistol" then PNC.CanonicalAuthoredItem = item end
            if item.type == "Base.Bandage" then PNC.CanonicalLegacyItem = item end
        end
        T.equal(PNC.CanonicalAuthoredItem.templateKey, "canonical:authored_pistol",
            "canonical authored key uses the shared template resolver")
        T.equal(PNC.CanonicalLegacyItem.templateKey, "canonical:2",
            "canonical legacy item keeps its deterministic index key")

        loadout.supplies[#loadout.supplies + 1] = {
            key = "new_template_item",
            type = "Base.NewTemplateItem",
            stack = 1,
            preferredContainer = "root",
        }
        local reloaded = {
            id = record.id,
            identitySeed = record.identitySeed,
            archetypeID = "Test",
            tacticalClass = "colonist",
            weaponMode = "melee",
            recruited = true,
            progression = record.progression,
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.Inventory.Deserialize(reloaded, saved)
        local hasBandage = false
        local hasLoot = false
        local hasNewTemplate = false
        for _, item in pairs(reloaded.inventory.items) do
            hasBandage = hasBandage or item.type == "Base.Bandage"
            hasLoot = hasLoot or item.type == "Base.CustomLoot"
            hasNewTemplate = hasNewTemplate or item.type == "Base.NewTemplateItem"
        end
        T.equal(hasBandage, false, "removed template item returned")
        T.equal(hasLoot, true, "added item lost on rebase")
        T.equal(hasNewTemplate, true, "new baseline item did not appear")
        T.equal(reloaded.inventory.items.loot_1.stack, 3, "updated stack lost on rebase")
        T.equal(reloaded.inventory.items.loot_1.ammoCount, 0, "magazine state lost on rebase")
        T.equal(reloaded.inventory.equipped.primary, "fallback_1", "equipped primary lost on rebase")
        T.equal(reloaded.inventory.items.fallback_1.equipSlot, "primary", "equipped item slot lost on rebase")
        T.equal(reloaded.inventory.items.fallback_1.fav, true, "favorite item lost on rebase")
        T.equal(reloaded.inventory.items.loot_1.interactionLocked, true,
            "interaction lock lost on rebase")
        T.equal(reloaded.inventory.items.loot_1.interactionLockReason, "quest_item",
            "interaction lock reason lost on rebase")
        local reloadedCard = PNC.Inventory.Internal.findItemByTemplateKey(
            reloaded.inventory,
            "tmpl:identity_card:0"
        )
        T.equal(reloadedCard, nil,
            "identity card is not reintroduced during inventory rebase")
        T.equal(PNC.Inventory.BuildFullPayload(reloaded).identityMetadata.npcId, reloaded.id,
            "identity metadata survives inventory rebase")

        do
        local malformedSource = {
            id = "npc_invalid_core_source",
            identitySeed = 501,
            archetypeID = "Test",
            tacticalClass = "colonist",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
            inventoryPersistenceMode = "FULL",
        }
        local malformedSave = PNC.Inventory.Serialize(malformedSource)
        T.equal(malformedSave[2], "FULL", "malformed Core save fixture mode")
        T.truthy(type(malformedSave[3]) == "table"
            and type(malformedSave[3][2]) == "table",
            "malformed Core save fixture has expected envelope")
        malformedSave[3][2][5] = 1
        local malformedTarget = {
            id = "npc_invalid_core_save",
            identitySeed = 501,
            archetypeID = "Test",
            tacticalClass = "colonist",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
            inventory = { marker = true },
        }
        local previousMalformedInventory = malformedTarget.inventory
        local bridgeOk, bridgeInventory, bridgeReason = pcall(
            PNC.Inventory.CoreBridge.deserialize,
            malformedTarget,
            malformedSave[3]
        )
        T.truthy(bridgeOk, "malformed Core save raised through the bridge")
        T.equal(bridgeInventory, nil, "malformed Core save was accepted")
        T.equal(bridgeReason, "npc_inventory_core_deserialize_failed",
            "malformed Core save failure reason")
        T.equal(malformedTarget.inventory, previousMalformedInventory,
            "malformed Core save changed the existing inventory")
        local malformedMetadataSave = PNC.Inventory.Serialize(malformedSource)
        malformedMetadataSave[3][3][1] = nil
        local metadataOk, metadataInventory, metadataReason = pcall(
            PNC.Inventory.CoreBridge.deserialize,
            malformedTarget,
            malformedMetadataSave[3]
        )
        T.truthy(metadataOk, "missing Core metadata raised through the bridge")
        T.equal(metadataInventory, nil, "missing Core metadata was accepted")
        T.equal(metadataReason, "npc_inventory_metadata_missing",
            "missing Core metadata failure reason")
        T.equal(malformedTarget.inventory, previousMalformedInventory,
            "missing Core metadata changed the existing inventory")
        local deserializeOk, fallbackInventory = pcall(
            PNC.Inventory.Deserialize,
            malformedTarget,
            malformedSave
        )
        T.truthy(deserializeOk, "malformed Core save raised through inventory restore")
        T.truthy(fallbackInventory and type(fallbackInventory.items) == "table"
            and malformedTarget.inventory == fallbackInventory,
            "malformed Core save did not fall back to a valid template inventory")
        end

        do
            local malformedDeltaSave = PNC.Core.DeepCopy(saved)
            local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
            local upserts = malformedDeltaSave[5][3]
            local upsert = type(upserts) == "table" and upserts[1] or nil
            local coreRecord = type(upsert) == "table" and upsert[2] or nil
            T.truthy(type(coreRecord) == "table",
                "baseline delta fixture has a core item upsert")
            if type(coreRecord) == "table" then
                coreRecord[C.FLAGS] = C.FLAG_MOD_DATA
                coreRecord[C.STATE] = { 1 }
                local malformedDeltaTarget = {
                    id = "npc_invalid_delta_save",
                    identitySeed = record.identitySeed,
                    archetypeID = "Test",
                    tacticalClass = "colonist",
                    progression = { skillLevelDeltas = {}, skillXP = {} },
                    equipment = { worn = {}, attached = {} },
                    runtime = {},
                }
                local deltaRestoreOk, fallback = pcall(
                    PNC.Inventory.Deserialize,
                    malformedDeltaTarget,
                    malformedDeltaSave
                )
                T.truthy(deltaRestoreOk,
                    "malformed baseline delta raised through inventory restore")
                T.truthy(fallback and type(fallback.items) == "table"
                    and malformedDeltaTarget.inventory == fallback,
                    "malformed baseline delta did not fall back to a template")
                local fallbackHasCustomLoot = false
                for _, item in pairs(fallback and fallback.items or {}) do
                    if item.type == "Base.CustomLoot" then fallbackHasCustomLoot = true end
                end
                T.falsy(fallbackHasCustomLoot,
                    "partial baseline delta leaked into the fallback inventory")
            end

            local malformedShapes = {
                { field = 2, value = true, name = "removed list is scalar" },
                { field = 3, value = true, name = "upsert list is scalar" },
                { field = 3, value = { true }, name = "upsert row is scalar" },
            }
            for i = 1, #malformedShapes do
                local shape = malformedShapes[i]
                local malformedShapeSave = PNC.Core.DeepCopy(saved)
                malformedShapeSave[5][shape.field] = shape.value
                local malformedShapeTarget = {
                    id = "npc_invalid_delta_shape_" .. tostring(i),
                    identitySeed = record.identitySeed,
                    archetypeID = "Test",
                    tacticalClass = "colonist",
                    progression = { skillLevelDeltas = {}, skillXP = {} },
                    equipment = { worn = {}, attached = {} },
                    runtime = {},
                }
                local restoreOk, fallbackInventory = pcall(
                    PNC.Inventory.Deserialize,
                    malformedShapeTarget,
                    malformedShapeSave
                )
                T.truthy(restoreOk, "malformed delta " .. shape.name .. " raised")
                T.truthy(fallbackInventory
                    and type(fallbackInventory.items) == "table"
                    and malformedShapeTarget.inventory == fallbackInventory,
                    "malformed delta " .. shape.name .. " did not use template fallback")
            end
        end

        isServer = function() return false end
        isClient = function() return false end
        isDebugEnabled = function() return true end
        local modData = {}
        ModData = { getOrCreate = function(key)
            modData[key] = modData[key] or {}
            return modData[key]
        end }
        local depositRecord = {
            id = "npc_storage_delta",
            identitySeed = 99,
            archetypeID = "Test",
            tacticalClass = "neutral",
            weaponMode = "melee",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.Inventory.CreateFromTemplate(depositRecord)
        local depositBandageID
        for itemID, compact in pairs(depositRecord.inventory.items) do
            if compact.templateKey == "tmpl:supply:medical_bandage" then
                depositBandageID = itemID
            end
        end
        PNC.Registry = {
            Get = function(id) return id == depositRecord.id and depositRecord or nil end,
            GetLiveZombie = function() return nil end,
            MarkDirty = function() end,
        }
        PNC.Factions = { GetPlayerFaction = function() return { id = "faction_a" } end }
        PNC.Communities = { GetForFaction = function()
            return {{ id = "colony_a", status = "active" }}
        end }
        local StorageService = require "PNC/Colony/Storage/ColonyStorageService/PNC_ColonyStorageService"
        local deposited, depositReason = StorageService.RequestNPCDeposit({
            getUsername = function() return "tester" end,
            getAccessLevel = function() return "" end,
        }, {
            requestId = "npc-storage:1",
            npcId = depositRecord.id,
            itemID = depositBandageID,
            quantity = 1,
            inventoryRevision = depositRecord.inventory.revision,
        })
        T.equal(deposited, true, "abstract NPC storage deposit")
        T.equal(depositReason, "deposited", "abstract NPC deposit reason")
        T.equal(depositRecord.inventory.items[depositBandageID].stack, 1,
            "baseline NPC sparse removal")
        T.equal(depositRecord.inventory.persistenceMode, "BASELINE_DELTA",
            "baseline NPC persistence mode after deposit")
        local depositedPersistence = PNC.Inventory.Serialize(depositRecord)
        T.equal(depositedPersistence[2], "BASELINE_DELTA",
            "storage deposit forced full NPC persistence")
        local factionStorage = PNC.ColonyStorageRepository.GetPrimary("faction_a")
        T.equal(factionStorage.inventory:getLogicalItemCount(), 1,
            "NPC deposit missing from faction storage")

        local function javaList(values)
            return { size = function() return #values end,
                get = function(_, index) return values[index + 1] end }
        end
        local function nativeItem(fullType)
            local item = { fullType = fullType, modData = {}, weight = 0.1 }
            local dualFood = fullType == "Mod.FoodApple"
            local replacementFood = fullType == "Base.PanFood"
            local food = dualFood or fullType == "Base.Apple"
                or fullType == "Base.FractionalApple"
                or replacementFood
                or string.find(fullType, "Mod.Food", 1, true) == 1
            local water = fullType == "Base.WaterBottle"
                or string.find(fullType, "Mod.Water", 1, true) == 1
            item.isFood = food
            item.isDrainable = water
            item.usedDelta = water and 1 or nil
            if water then
                local amount = 1
                local primary = {
                    getFluidTypeString = function() return "Water" end,
                    getFluidType = function() return "Water" end,
                }
                local container = {
                    getAmount = function() return amount end,
                    getCapacity = function() return 1 end,
                    isInputLocked = function() return false end,
                    canPlayerEmpty = function() return true end,
                    getRainCatcher = function() return 0 end,
                    getPrimaryFluid = function() return primary end,
                    getSpecificFluidAmount = function() return amount end,
                    isEmpty = function() return amount <= 0 end,
                    removeFluid = function(_, value)
                        amount = math.max(0, amount - value)
                        return { release = function() end }
                    end,
                }
                function item:getFluidContainer() return container end
            end
            function item:getFullType() return self.fullType end
            function item:getCondition() return self.condition end
            function item:getConditionMax() return 10 end
            function item:setCondition(value) self.condition = value end
            function item:getUsedDelta() return self.usedDelta end
            function item:setUsedDelta(value) self.usedDelta = value end
            function item:getCount() return self.count or 1 end
            function item:setCount(value) self.count = value end
            function item:IsDrainable() return self.usedDelta ~= nil end
            function item:isFavorite() return self.favorite == true end
            function item:setFavorite(value) self.favorite = value end
            function item:isCustomName() return self.customName ~= nil end
            function item:getName() return self.customName end
            function item:setName(value) self.customName = value end
            function item:getModData() return self.modData end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:setActualWeight(value) self.weight = value end
            function item:getCurrentAmmoCount() return self.ammoCount end
            function item:setCurrentAmmoCount(value) self.ammoCount = value end
            function item:getHungerChange()
                if fullType == "Base.FractionalApple" then return -0.15 end
                if replacementFood then return -0.80 end
                return food and -0.20 or 0
            end
            function item:getThirstChange()
                return dualFood and -0.10 or water and -0.15 or 0
            end
            function item:getUseDelta() return water and 0.25 or 0 end
            function item:getReplaceOnUse()
                return replacementFood and "Base.Pan" or nil
            end
            function item:getCalories()
                return replacementFood and 720 or nil
            end
            function item:getCarbohydrates()
                return replacementFood and 72 or nil
            end
            function item:getProteins()
                return replacementFood and 18 or nil
            end
            function item:getLipids()
                return replacementFood and 36 or nil
            end
            function item:isWaterSource() return water end
            function item:isBandage() return fullType == "Base.Bandage" end
            function item:getAge() return self.age or 0 end
            function item:getOffAge() return food and 5 or nil end
            function item:getOffAgeMax() return food and 10 or nil end
            function item:isCooked() return false end
            function item:isBurnt() return false end
            function item:isFrozen() return false end
            function item:getFreezingTime() return 0 end
            return item
        end
        InventoryItemFactory = { CreateItem = nativeItem }
        local liveItems = {}
        local liveContainer = {}
        function liveContainer:getItems() return javaList(liveItems) end
        function liveContainer:AddItem(item) liveItems[#liveItems + 1] = item return item end
        function liveContainer:DoRemoveItem(item)
            for i = #liveItems, 1, -1 do if liveItems[i] == item then table.remove(liveItems, i) return end end
        end
        local body = { getInventory = function() return liveContainer end }
        do
            local rollAppearance = PNC.Identity.RollAppearance
            local areExclusive = PNC.Identity.Appearance.AreExclusive
            PNC.Identity.RollAppearance = function()
                return { outfitItemSpecs = {
                    { type = "Base.Hat_BaseballCap", wornSlot = "Hat" },
                    { type = "Base.HoodieUP_WhiteTINT", wornSlot = "SweaterHat" },
                } }
            end
            PNC.Identity.Appearance.AreExclusive = function(first, second)
                return first == "SweaterHat" and second == "Hat"
            end
            local npc = { id = "npc_wardrobe", identitySeed = 42, archetypeID = "Test" }
            local wardrobe = assert(PNC.Inventory.CreateFromTemplate(npc))
            PNC.Identity.RollAppearance = rollAppearance
            PNC.Identity.Appearance.AreExclusive = areExclusive
            T.falsy(wardrobe.worn.Hat, "conflicting hat has no worn slot")
            T.truthy(wardrobe.worn.SweaterHat, "compatible hood is worn")
            T.truthy(PNC.Inventory.MaterializeLooseInventory(npc, body),
                "wardrobe projects into the live inventory")
            local carried = 0
            for _, item in ipairs(liveItems) do
                if item.fullType == "Base.Hat_BaseballCap" then
                    carried = carried + 1
                end
                T.falsy(item.fullType == "Base.HoodieUP_WhiteTINT",
                    "worn hoodie uses the separate equipment projection")
            end
            T.equal(carried, 1, "conflicting hat is physically carried exactly once")
            liveItems = {}
        end
        T.truthy(PNC.Inventory.MaterializeLooseInventory(reloaded, body),
            "abstract inventory did not materialize")
        local physicalLoot = false
        for i = 1, #liveItems do physicalLoot = physicalLoot or liveItems[i].fullType == "Base.CustomLoot" end
        T.equal(physicalLoot, true, "loose item missing from live physical inventory")
        local physicalFailureProbe = {
            originalEnsure = PNC.Inventory.EnsureRecordInventory,
            originalRefresh = PNC.Inventory.CoreBridge.refreshCanonical,
        }
        PNC.Inventory.EnsureRecordInventory = function(value) return value.inventory end
        PNC.Inventory.CoreBridge.refreshCanonical = function()
            return nil, "snapshot_encode_failed"
        end
        physicalFailureProbe.ok, physicalFailureProbe.reason =
            PNC.Inventory.MaterializeLooseInventory(
            reloaded,
            body
        )
        PNC.Inventory.CoreBridge.refreshCanonical = physicalFailureProbe.originalRefresh
        PNC.Inventory.EnsureRecordInventory = physicalFailureProbe.originalEnsure
        T.equal(physicalFailureProbe.ok, false, "canonical snapshot failure is reported")
        T.equal(physicalFailureProbe.reason, "snapshot_encode_failed",
            "canonical snapshot failure reason is preserved")
        local revisionBeforeCapture = reloaded.inventory.revision
        T.truthy(PNC.Inventory.CaptureLooseInventory(reloaded, body),
            "live inventory did not abstract")
        T.truthy(reloaded.inventory.revision > revisionBeforeCapture,
            "physical capture did not create a durable inventory revision")
        local capturedLoot = false
        for _, item in pairs(reloaded.inventory.items) do
            capturedLoot = capturedLoot or item.type == "Base.CustomLoot"
        end
        T.equal(capturedLoot, true, "physical item missing after abstraction")
        T.equal(reloaded.inventory.equipped.primary, "fallback_1",
            "physical round trip lost equipped item")

        local liveRecord = {
            id = "npc_storage_live",
            identitySeed = 123,
            archetypeID = "Test",
            tacticalClass = "neutral",
            weaponMode = "melee",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.Inventory.CreateFromTemplate(liveRecord)
        local liveBandageID
        for itemID, compact in pairs(liveRecord.inventory.items) do
            if compact.templateKey == "tmpl:supply:medical_bandage" then
                liveBandageID = itemID
            end
        end
        local transferItems = {}
        local transferContainer = {}
        function transferContainer:getItems() return javaList(transferItems) end
        function transferContainer:AddItem(item)
            transferItems[#transferItems + 1] = item
            return item
        end
        function transferContainer:DoRemoveItem(item)
            for index = #transferItems, 1, -1 do
                if transferItems[index] == item then
                    table.remove(transferItems, index)
                    return true
                end
            end
            return false
        end
        local transferBody = { getInventory = function() return transferContainer end }
        T.truthy(PNC.Inventory.MaterializeLooseInventory(liveRecord, transferBody),
            "live NPC inventory did not materialize")
        local physicalBefore = #transferItems
        PNC.Registry.Get = function(id)
            return id == liveRecord.id and liveRecord or nil
        end
        PNC.Registry.GetLiveZombie = function(id)
            return id == liveRecord.id and transferBody or nil
        end
        local liveDeposited, liveReason = StorageService.RequestNPCDeposit({
            getUsername = function() return "tester" end,
            getAccessLevel = function() return "" end,
        }, {
            requestId = "npc-storage:live",
            npcId = liveRecord.id,
            itemID = liveBandageID,
            quantity = 1,
            inventoryRevision = liveRecord.inventory.revision,
        })
        T.equal(liveDeposited, true, "live NPC storage deposit")
        T.equal(liveReason, "deposited", "live NPC deposit reason")
        T.equal(#transferItems, physicalBefore - 1,
            "live physical adapter did not remove item")
        T.equal(liveRecord.inventory.items[liveBandageID].stack, 1,
            "live compact overlay did not track removal")
        T.equal(PNC.Inventory.Serialize(liveRecord)[2], "BASELINE_DELTA",
            "live NPC deposit promoted persistence to FULL")

        local repairRecord = {
            id = "npc_storage_live_repair",
            identitySeed = 456,
            archetypeID = "Test",
            tacticalClass = "neutral",
            weaponMode = "melee",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        PNC.Inventory.CreateFromTemplate(repairRecord)
        local repairBandageID
        for itemID, compact in pairs(repairRecord.inventory.items) do
            if compact.templateKey == "tmpl:supply:medical_bandage" then
                repairBandageID = itemID
            end
        end
        local repairItems = {}
        local repairContainer = {}
        function repairContainer:getItems() return javaList(repairItems) end
        function repairContainer:AddItem(value)
            repairItems[#repairItems + 1] = value
            return value
        end
        function repairContainer:DoRemoveItem(value)
            for index = #repairItems, 1, -1 do
                if repairItems[index] == value then
                    table.remove(repairItems, index)
                    return true
                end
            end
            return false
        end
        local repairBody = { getInventory = function() return repairContainer end }
        PNC.Registry.Get = function(id)
            return id == repairRecord.id and repairRecord or nil
        end
        PNC.Registry.GetLiveZombie = function(id)
            return id == repairRecord.id and repairBody or nil
        end
        local transactionLogs = {}
        PNC.Core.LogInfo = function(message)
            transactionLogs[#transactionLogs + 1] = message
        end
        local repairedDeposit, repairedReason = StorageService.RequestNPCDeposit({
            getUsername = function() return "tester" end,
            getAccessLevel = function() return "" end,
        }, {
            requestId = "npc-storage:repair",
            npcId = repairRecord.id,
            itemID = repairBandageID,
            quantity = 1,
            inventoryRevision = repairRecord.inventory.revision,
            transactionLogging = true,
        })
        T.equal(repairedDeposit, true, "missing live mirror storage deposit")
        T.equal(repairedReason, "deposited", "missing live mirror deposit reason")
        T.equal(#repairItems, 0, "live mirror repair leaked a physical item")
        T.equal(#transactionLogs, 1, "committed transaction was not logged once")
        T.truthy(string.find(transactionLogs[1], "outcome=commit", 1, true),
            "transaction log omitted commit outcome")
        T.truthy(string.find(transactionLogs[1], "mirror_shortfall=1", 1, true),
            "transaction log omitted live mirror shortfall")
        local rejectedDeposit = StorageService.RequestNPCDeposit({
            getUsername = function() return "tester" end,
            getAccessLevel = function() return "" end,
        }, {
            requestId = "npc-storage:missing",
            npcId = repairRecord.id,
            itemID = "missing",
            quantity = 1,
            inventoryRevision = repairRecord.inventory.revision,
            transactionLogging = true,
        })
        T.equal(rejectedDeposit, false, "missing item transaction was not rejected")
        T.equal(#transactionLogs, 2, "rejected transaction was not logged once")
        T.truthy(string.find(transactionLogs[2], "outcome=reject", 1, true),
            "transaction log omitted rejection outcome")
        StorageService.RequestNPCDeposit({
            getUsername = function() return "tester" end,
            getAccessLevel = function() return "" end,
        }, {
            requestId = "npc-storage:logging-off",
            npcId = repairRecord.id,
            itemID = "missing",
            quantity = 1,
            inventoryRevision = repairRecord.inventory.revision,
        })
        T.equal(#transactionLogs, 2,
            "disabled transaction logging still emitted output")

        -- Needs -> supply -> inventory -> use vertical slice.
        PNC.Core.Now = function() return 0 end
        PNC.Core.IsAuthority = function() return true end
        PNC.Core.LogRecordDebug = function() end
        PNC.Const.BANDAGE_TYPE = "Base.Bandage"
        PNC.Const.BANDAGE_TYPES = { "Base.Bandage" }
        getGameTime = function()
            return { getWorldAgeHours = function() return 100 end }
        end
        T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsStateCodec.lua")
        T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsUtils.lua")
        T.load(SERVER_ROOT .. "PNC/Needs/PNC_NeedsRepository.lua")
        T.load(SERVER_ROOT .. "PNC/Needs/PNC_IndividualNeeds.lua")
        require "PNC/Supply/PNC_SupplyRequest"
        require "PNC/Supply/PNC_SupplyMetrics"
        require "PNC/Supply/PNC_ItemUtility"
        local fractionalTypeID = PsychopatzCore.Inventory.getItemTypeId(
            "Base.FractionalApple", true
        )
        local fractionalProfile = PNC.ItemUtility.GetStatic(
            fractionalTypeID, "Base.FractionalApple"
        )
        T.equal(fractionalProfile.hunger, 0.15,
            "native fractional hunger utility preservation")
        local savedCreateItem = InventoryItemFactory.CreateItem
        local savedScriptManager = getScriptManager
        InventoryItemFactory.CreateItem = function() return nil end
        getScriptManager = function()
            return { getItem = function(_, fullType)
                if fullType ~= "Base.ScriptScaleFood" then return nil end
                return {
                    getHungerChange = function() return -15 end,
                    getThirstChange = function() return 5 end,
                    getCalories = function() return 720 end,
                    getTypeString = function() return "Food" end,
                }
            end }
        end
        local scriptScaleTypeID = PsychopatzCore.Inventory.getItemTypeId(
            "Base.ScriptScaleFood", true
        )
        local scriptScaleProfile = PNC.ItemUtility.GetStatic(
            scriptScaleTypeID, "Base.ScriptScaleFood"
        )
        T.truthy(math.abs(scriptScaleProfile.hunger - 0.15) < 0.000001,
            "script hunger percentage was not normalized")
        T.truthy(math.abs(scriptScaleProfile.negativeThirst - 0.05) < 0.000001,
            "script thirst percentage was not normalized")
        T.equal(scriptScaleProfile.calories, 720,
            "script calories were incorrectly normalized")
        InventoryItemFactory.CreateItem = savedCreateItem
        getScriptManager = savedScriptManager
        require "PNC/Supply/PNC_SupplyIndex"
        require "PNC/Supply/PNC_SupplySelector"
        require "PNC/Supply/PNC_StorageAccessPolicy"
        require "PNC/Supply/PNC_SupplyInventory"
        require "PNC/Journals/PNC_JournalRoutes"
        require "PNC/Supply/PNC_NPCSupplyService"
        require "PNC/Needs/PNC_NeedSupplyBridge"

        local fluidOps, fluidRemaining =
            PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
                id = "abstract_water", type = "Base.WaterBottle", stack = 1,
                itemState = {
                    fluidAmount = 1, fluidCapacity = 1,
                    fluidPrimaryType = "Water",
                    fluids = { { type = "Water", amount = 1 } },
                },
            }, { hydration = true, useDelta = 0.25 })
        T.near(fluidRemaining, 0.75, 0.000001,
            "abstract hydration keeps remaining uses")
        T.near(fluidOps[1].itemState.fluidAmount, 0.75, 0.000001,
            "abstract hydration drains fluid amount")
        T.near(fluidOps[1].itemState.fluids[1].amount, 0.75, 0.000001,
            "abstract hydration drains mixture component")

        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
        PNC._testFoodOps, PNC._testFoodRemaining, PNC._testFoodUnused,
            PNC._testFoodFraction =
            PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
                id = "fractional_food", type = "Base.FractionalApple", stack = 1,
                uses = 1,
            }, { food = true, hydration = false, useDelta = 0.25,
                resourceKind = "FOOD" })
        T.equal(PNC._testFoodRemaining, 0,
            "food consumption depletes the complete remaining item")
        T.equal(PNC._testFoodOps[1].op, "remove",
            "food consumption did not remove the complete food item")
        T.near(PNC._testFoodFraction, 1, 0.000001,
            "food consumption reports the complete remaining portion")
        local partialDescriptor = PNC.ItemUtility.Internal.Describe({
            food = true, hydration = false, hunger = 0.40, thirst = 0,
            negativeThirst = 0, calories = 720, carbohydrates = 72,
            proteins = 18, lipids = 36, useDelta = 0.25, maxUsedDelta = 1,
        }, { usedDelta = 0.50 })
        T.near(partialDescriptor.remainingFraction, 0.50, 0.000001,
            "partially eaten food did not expose its remaining fraction")
        T.near(partialDescriptor.hunger, 0.20, 0.000001,
            "partially eaten food still awarded full hunger relief")
        T.near(partialDescriptor.calories, 360, 0.000001,
            "partially eaten food still awarded full calories")
        local staleNutritionDescriptor = PNC.ItemUtility.Internal.Describe({
            food = true, hydration = false, hunger = 0.40, thirst = 0,
            negativeThirst = 0, calories = 720, carbohydrates = 72,
            proteins = 18, lipids = 36, useDelta = 0.25, maxUsedDelta = 1,
        }, { usedDelta = 0.50, calories = 720, carbohydrates = 72,
            proteins = 18, lipids = 36 })
        T.near(staleNutritionDescriptor.calories, 360, 0.000001,
            "stale full nutrition metadata bypassed the remaining fraction")
        do
        local cookedDescriptor = PNC.ItemUtility.Internal.Describe({
            food = true, hydration = false, hunger = 0.40, thirst = 0,
            negativeThirst = 0, calories = 720, useDelta = 0,
        }, { cooked = true, hungChange = -0.40 })
        T.near(cookedDescriptor.hunger, 0.52, 0.000001,
            "cooked food metadata did not increase hunger relief")
        local rottenDescriptor = PNC.ItemUtility.Internal.Describe({
            food = true, hydration = false, hunger = 0.40, thirst = 0,
            negativeThirst = 0, calories = 720, offAge = 1, offAgeMax = 2,
            useDelta = 0,
        }, { age = 2, hungChange = -0.40 })
        T.near(rottenDescriptor.hunger, 0.40 / 2.2, 0.000001,
            "rotten food metadata did not reduce hunger relief")
        end
        PNC._testBurntEffect = PNC.SupplyInventoryInternal.BuildConsumptionEffect({
            hunger = 0.40, thirst = 0, calories = 100,
            carbohydrates = 20, proteins = 10, lipids = 5,
            burnt = true, fullType = "Base.FractionalApple",
        }, 0.25)
        T.near(PNC._testBurntEffect.hunger, 0.02, 0.000001,
            "burnt food hunger is reduced to one fifth after partial use")
        T.near(PNC._testBurntEffect.calories, 5, 0.000001,
            "burnt food calories are reduced to one fifth after partial use")
        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
        PNC._testSimpleEffect = PNC.SupplyInventoryInternal.BuildConsumptionEffect({
            hunger = 0.40, thirst = 0, calories = 100,
            carbohydrates = 20, proteins = 10, lipids = 5,
            burnt = true,
        }, 1)
        T.near(PNC._testSimpleEffect.hunger, 0.08, 0.000001,
            "simple mode still applies the burnt food multiplier")
        T.equal(PNC._testSimpleEffect.calories, 0,
            "simple mode avoids detailed nutrition work")

        PsychopatzCore.Inventory.getItemTypeId("Base.WaterBottle", true)
        local directWaterProbe = InventoryItemFactory.CreateItem("Base.WaterBottle")
        T.truthy(directWaterProbe, "water factory probe was unavailable")
        T.truthy(directWaterProbe.getFluidContainer,
            "water factory probe lacked a fluid container")
        local waterDefinition = PNC.Inventory.GetItemDefinitionState("Base.WaterBottle")
        T.truthy(waterDefinition, "default water definition was not resolved")
        T.equal(waterDefinition.fluidAmount, 1,
            "default water definition did not expose its fluid amount")
        local defaultDescriptor = PNC.ItemUtility.DescribeNPCItem({
            id = "default_water", type = "Base.WaterBottle", stack = 1,
        })
        T.equal(defaultDescriptor.hydration, true,
            "metadata-free default water was not usable for hydration")
        local emptyDescriptor = PNC.ItemUtility.DescribeNPCItem({
            id = "empty_water", type = "Base.WaterBottle", stack = 1,
            itemState = { fluidAmount = 0 },
        })
        T.equal(emptyDescriptor.hydration, false,
            "explicitly empty water was still usable for hydration")
        local defaultFluidOps, defaultFluidRemaining =
            PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
                id = "default_water", type = "Base.WaterBottle", stack = 1,
            }, defaultDescriptor)
        T.near(defaultFluidRemaining, 0.75, 0.000001,
            "default fluid consumption used the definition use delta")
        T.near(defaultFluidOps[1].itemState.fluidAmount, 0.75, 0.000001,
            "default fluid consumption did not materialize a sparse amount delta")
        T.equal(defaultFluidOps[1].itemState.fluids, nil,
            "default fluid consumption stored a redundant single-fluid list")

        PNC.Skills = PNC.Skills or {}
        PNC.Skills.AddXP = function() end
        PNC.NPCWounds = {
            Bandage = function(record, partID)
                record.bandagedPart = partID
                return true, "bandaged"
            end,
            FindTreatableWound = function() return "ForeArm_L", { damage = 5 } end,
        }
        T.load(SHARED_ROOT .. "PNC/Core/Health/PNC_Treatment.lua")

        local supplyTestOriginalSupplies = loadout.supplies
        loadout.supplies = {}
        local supplyRecords = {}
        local supplyBodies = {}
        PNC.Registry.Get = function(id) return supplyRecords[id] end
        PNC.Registry.GetLiveZombie = function(id) return supplyBodies[id] end
        PNC.Registry.MarkDirty = function() end
        local supplyFaction = { id = "supply_faction" }
        local supplyCommunity = {
            id = "supply_colony", factionID = supplyFaction.id, status = "active",
            home = { x = 10, y = 10, z = 0, radius = 20 }, memberIDs = {},
        }
        PNC.Factions.GetNPCFaction = function(id)
            return supplyCommunity.memberIDs[id] and supplyFaction or nil
        end
        PNC.Communities.GetNPCCommunity = function(id)
            return supplyCommunity.memberIDs[id] and supplyCommunity or nil
        end

        local supplySerial = 0
        local function supplyNPC(id, options)
            options = options or {}
            supplySerial = supplySerial + 1
            local savedSupplies = loadout.supplies
            if options.emptyBaseline then loadout.supplies = {} end
            local value = {
                id = id, identitySeed = 1000 + supplySerial, archetypeID = "Test",
                name = id,
                tacticalClass = "colonist", recruited = true, alive = true,
                x = 10, y = 10, z = 0,
                progression = { skillLevelDeltas = {}, skillXP = {} },
                equipment = { worn = {}, attached = {} }, runtime = {},
            }
            PNC.Inventory.CreateFromTemplate(value)
            loadout.supplies = savedSupplies
            supplyRecords[id] = value
            supplyCommunity.memberIDs[id] = true
            PNC.IndividualNeeds.Ensure(value, {
                hunger = options.hunger or 0.30,
                thirst = options.thirst or 0.30,
                fatigue = 0,
            })
            return value
        end

        local supplyStorage = PNC.ColonyStorageRepository.GetPrimary(
            supplyFaction.id, supplyCommunity.id
        )
        supplyStorage.inventory:clear()
        local SupplyService = PNC.NPCSupplyService
        local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

        -- The facility food route must be able to consume the exact item selected by
        -- its assignment, using the same physical inventory transaction as normal
        -- supply fulfillment.
        do
        local exactFoodNPC = supplyNPC("supply_exact_food", {
            emptyBaseline = true, hunger = 0.65,
        })
        T.truthy(PNC.Inventory.AddItems(exactFoodNPC, {
            { type = "Base.Apple", stack = 1 },
        }, "root", "test_exact_food"))
        local exactFoodID
        for itemID, item in pairs(exactFoodNPC.inventory.items) do
            if item.type == "Base.Apple" then exactFoodID = itemID end
        end
        T.truthy(exactFoodID, "exact food test item was not indexed")
        local exactFoodBefore = PNC.IndividualNeeds.Get(exactFoodNPC, "hunger")
        local exactFoodOK, exactFoodReason, exactFoodEffect =
            SupplyService.ConsumePersonalItem(
                exactFoodNPC, exactFoodID, 0.55, "FOOD")
        T.equal(exactFoodOK, true,
            "exact personal food consumption failed: " .. tostring(exactFoodReason))
        T.equal(exactFoodEffect.fullType, "Base.Apple",
            "exact personal food transaction consumed the wrong item type")
        T.falsy(exactFoodNPC.inventory.items[exactFoodID],
            "exact personal food item remained in the physical inventory")
        T.truthy(PNC.IndividualNeeds.Get(exactFoodNPC, "hunger") < exactFoodBefore,
            "exact personal food transaction did not apply hunger relief")
        end

        -- Food relief beyond visible hunger is retained as a persistent satiation
        -- reserve, then consumed by passive hunger increase before the visible stat.
        do
        local overflowNPC = supplyNPC("supply_hunger_overflow", {
            emptyBaseline = true, hunger = 0.20,
        })
        local overflowEffect = {
            hunger = 0.75, thirst = 0, calories = 0,
        }
        PNC.IndividualNeeds.Commands.ApplyFood(
            overflowNPC, overflowEffect, "test_overflow_food")
        T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0,
            0.000001, "food relief did not clear visible hunger")
        T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0.55,
            0.000001, "food relief overflow was discarded")
        PNC.IndividualNeeds.IncreaseHunger(overflowNPC, 0.25,
            "test_overflow_drain")
        T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0,
            0.000001, "passive hunger bypassed satiation reserve")
        T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0.30,
            0.000001, "passive hunger did not consume reserve first")
        PNC.IndividualNeeds.IncreaseHunger(overflowNPC, 0.40,
            "test_overflow_release")
        T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0.10,
            0.000001, "visible hunger did not resume after reserve depletion")
        T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0,
            0.000001, "hunger reserve remained after depletion")
        end

        do
        local encodedNeeds = PNC.NeedsStateCodec.Encode({
            overflow = {
                needs = { hunger = 0, thirst = 0, fatigue = 0 },
                hungerOverflow = 0.55,
            },
        }, 100)
        local decodedNeeds = PNC.NeedsStateCodec.Decode(encodedNeeds)
        T.near(decodedNeeds.overflow.hungerOverflow, 0.55, 0.001,
            "hunger overflow was not persisted")
        local oldShape = PNC.NeedsStateCodec.Decode({
            v = PNC.NeedsStateCodec.VERSION, at = 0,
            n = { legacy = { 0, 0, 0, 0, 0, nil, nil, 0, 0, 0, 0 } },
        })
        T.equal(oldShape.legacy.hungerOverflow, 0,
            "old needs records did not default hunger overflow to zero")
        end

        -- Build 42 uses Base.WaterBottle; the old Full/Empty names are model names.
        -- Existing compact records are migrated when their inventory is hydrated.
        local legacyWaterNPC = supplyNPC(
            "supply_legacy_water", { emptyBaseline = true }
        )
        T.truthy(PNC.Inventory.AddItems(legacyWaterNPC, {
            { type = "Base.WaterBottleFull", stack = 1 },
        }, "root", "test_legacy_water_alias"))
        local migratedWater
        for _, compact in pairs(legacyWaterNPC.inventory.items) do
            if compact.type == "Base.WaterBottle" then migratedWater = compact end
        end
        T.truthy(migratedWater, "legacy water alias was not normalized on creation")
        migratedWater.type = "Base.WaterBottleEmpty"
        PNC.Inventory.EnsureRecordInventory(legacyWaterNPC)
        T.equal(migratedWater.type, "Base.WaterBottle",
            "legacy water alias was not normalized during hydration")

        -- Storage is virtual while colony bases have no physical implementation. The
        -- same centralized policy can later enable the already-supported home check.
        local remoteNPC = supplyNPC("supply_remote", { emptyBaseline = true })
        remoteNPC.x, remoteNPC.y = 1000, 1000
        local remoteStorage, remoteReason =
            PNC.StorageAccessPolicy.Resolve(remoteNPC)
        T.equal(remoteStorage, supplyStorage,
            "virtual colony access rejected a remote member")
        T.equal(remoteReason, nil, "virtual colony access returned a failure")
        T.equal(PNC.StorageAccessPolicy.SetAccessMode(
            PNC.StorageAccessPolicy.MODE.PHYSICAL_HOME), true,
            "physical storage access mode was rejected")
        remoteStorage, remoteReason = PNC.StorageAccessPolicy.Resolve(remoteNPC)
        T.equal(remoteStorage, nil,
            "physical colony access admitted a remote member")
        T.equal(remoteReason, "storage_not_at_base",
            "physical colony access did not enforce the home area")
        T.equal(PNC.StorageAccessPolicy.SetAccessMode(
            PNC.StorageAccessPolicy.MODE.VIRTUAL_COLONY), true,
            "virtual storage access mode could not be restored")

        -- Personal inventory is consumed before storage is queried.
        local personalNPC = supplyNPC("supply_personal", { emptyBaseline = true })
        T.truthy(PNC.Inventory.AddItems(personalNPC, {
            { type = "Base.Apple", stack = 1, itemState = { age = 1 } },
        }, "root", "test_personal_food"))
        local storageBeforePersonal = supplyStorage.inventory:getLogicalItemCount()
        local personalOK = SupplyService.Process({
            requesterId = personalNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 70,
        })
        T.equal(personalOK, true, "personal food request")
        T.equal(supplyStorage.inventory:getLogicalItemCount(), storageBeforePersonal,
            "personal food withdrew storage")
        T.truthy(PNC.IndividualNeeds.Get(personalNPC, "hunger") < 0.30,
            "personal food did not change hunger")
        T.equal(PNC.Inventory.Serialize(personalNPC)[2], "SEED_ONLY",
            "temporary personal food delta did not compact")

        -- Personal need fulfillment is state-aware too. A critical hunger request
        -- must consume enough carried units to reach its target, not stop at the
        -- normal three-use provision batch.
        local criticalPersonalNPC = supplyNPC("supply_critical_personal", {
            emptyBaseline = true, hunger = 0.93, thirst = 0.53,
        })
        T.truthy(PNC.Inventory.AddItems(criticalPersonalNPC, {
            { type = "Base.Apple", stack = 12 },
        }, "root", "test_critical_personal_food"))
        local criticalUse, criticalUseReason = SupplyService.Process({
            requesterId = criticalPersonalNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.83 }, priority = 95,
        }, { personalOnly = true, force = true })
        T.equal(criticalUse, true,
            "critical personal food was not consumed: " .. tostring(criticalUseReason))
        T.truthy(PNC.IndividualNeeds.Get(criticalPersonalNPC, "hunger") <= 0.10,
            "critical personal food stopped at the normal provision cap")

        -- Instant storage food acquisition enters inventory, then is consumed once.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 2))
        local foodNPC = supplyNPC("supply_food", { emptyBaseline = true })
        local applesBefore = supplyStorage.inventory:count("Base.Apple")
        local foodOK = SupplyService.Process({
            requesterId = foodNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        })
        T.equal(foodOK, true, "storage food request")
        T.equal(supplyStorage.inventory:count("Base.Apple"), applesBefore - 1,
            "storage food count did not decrease exactly once")
        T.truthy(PNC.IndividualNeeds.Get(foodNPC, "hunger") < 0.30,
            "storage food was not used from NPC inventory")
        local Journal = PNC.ColonyStorageJournal
        local provisionActivity = Journal.Snapshot(supplyStorage)
        local provisionEntry = provisionActivity[#provisionActivity]
        T.equal(provisionEntry[Journal.FIELD.OPERATION], Journal.OPERATION.TAKE,
            "provision storage journal operation")
        T.equal(provisionEntry[Journal.FIELD.ACTOR], foodNPC.name,
            "provision storage journal actor")
        T.equal(provisionEntry[Journal.FIELD.REASON], "provision",
            "provision storage journal reason")
        T.equal(PNC.Inventory.Serialize(foodNPC)[2], "SEED_ONLY",
            "acquired and consumed apple left sparse history")

        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 2))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local multiFoodNPC = supplyNPC("supply_multi_food", { emptyBaseline = true })
        local multiBefore = supplyStorage.inventory:count("Base.Apple")
        local multiFoodOK = SupplyService.Process({
            requesterId = multiFoodNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.40 }, priority = 85,
        })
        T.equal(multiFoodOK, true, "multiple food request")
        T.equal(supplyStorage.inventory:count("Base.Apple"), multiBefore - 2,
            "multiple food request did not acquire bounded quantity")
        T.truthy(PNC.IndividualNeeds.Get(multiFoodNPC, "hunger") <= 0.001,
            "multiple acquired foods did not reach target")
        T.equal(PNC.Inventory.Serialize(multiFoodNPC)[2], "SEED_ONLY",
            "multiple temporary foods did not compact")

        -- A dual-purpose food must satisfy and apply both primitive needs through the
        -- food lane. This is the apple case: one physical consumption changes hunger
        -- and hydration instead of forcing a second drink request.
        supplyStorage.inventory:clear()
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Mod.FoodApple"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local dualFoodNPC = supplyNPC("supply_dual_food", {
            emptyBaseline = true, hunger = 0.30, thirst = 0.30,
        })
        local dualFoodBefore = supplyStorage.inventory:count("Mod.FoodApple")
        local dualFoodOK = SupplyService.Process({
            requesterId = dualFoodNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 85,
        })
        T.equal(dualFoodOK, true, "dual-purpose food request")
        T.equal(supplyStorage.inventory:count("Mod.FoodApple"),
            dualFoodBefore - 1, "dual-purpose food was consumed once")
        T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "hunger") < 0.30,
            "dual-purpose food did not reduce hunger")
        T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "thirst") < 0.30,
            "dual-purpose food did not reduce thirst")
        do
        T.truthy(PNC.Inventory.AddItems(dualFoodNPC, {
            { type = "Mod.FoodApple", stack = 1 },
        }, "root", "test_personal_dual_hydration"))
        local dualHydrationID
        for itemID, item in pairs(dualFoodNPC.inventory.items) do
            if item.type == "Mod.FoodApple" then dualHydrationID = itemID end
        end
        local dualHydrationBeforeHunger =
            PNC.IndividualNeeds.Get(dualFoodNPC, "hunger")
        local dualHydrationBeforeThirst =
            PNC.IndividualNeeds.Get(dualFoodNPC, "thirst")
        local dualHydrationOK, dualHydrationReason, dualHydrationEffect =
            SupplyService.ConsumePersonalItem(
                dualFoodNPC, dualHydrationID, 0.10, "HYDRATION")
        T.equal(dualHydrationOK, true,
            "dual-purpose hydration request failed: " .. tostring(dualHydrationReason))
        T.near(dualHydrationEffect.hunger, 0.20, 0.000001,
            "hydration lane discarded the food component")
        T.near(dualHydrationEffect.thirst, 0.10, 0.000001,
            "hydration lane discarded the thirst component")
        T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "hunger")
            < dualHydrationBeforeHunger,
            "dual-purpose hydration request did not reduce hunger")
        T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "thirst")
            < dualHydrationBeforeThirst,
            "dual-purpose hydration request did not reduce thirst")
        end

        -- State-aware storage selection may take more than the normal refill batch,
        -- while still stopping at the requested deficit.
        supplyStorage.inventory:clear()
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 12))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local urgentSelected = PNC.SupplySelector.SelectFromStorage(supplyStorage, {
            resourceKind = "FOOD", required = { hunger = 0.80 },
            stateAware = true, selectionLimit = 64,
        })
        local urgentQuantity = 0
        for _, selected in ipairs(urgentSelected or {}) do
            urgentQuantity = urgentQuantity + (tonumber(selected.quantity) or 0)
        end
        T.truthy(urgentQuantity > 3,
            "state-aware storage selection retained the normal three-item cap")

        -- FEFO chooses earlier-expiring safe food, never the rotten candidate.
        supplyStorage.inventory:clear()
        local freshApple = nativeItem("Base.Apple")
        freshApple.age = 1
        local oldApple = nativeItem("Base.Apple")
        oldApple.age = 8
        local rottenApple = nativeItem("Base.Apple")
        rottenApple.age = 12
        T.truthy(CoreInventory.deposit(supplyStorage.inventory, freshApple, 1))
        T.truthy(CoreInventory.deposit(supplyStorage.inventory, oldApple, 1))
        T.truthy(CoreInventory.deposit(supplyStorage.inventory, rottenApple, 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local fefoNPC = supplyNPC("supply_fefo", { emptyBaseline = true })
        T.equal(SupplyService.Process({
            requesterId = fefoNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        }), true, "FEFO food request")
        local remainingExpiry = {}
        for _, coreRecord in ipairs(supplyStorage.inventory.records) do
            local descriptor = PNC.ItemUtility.DescribeCoreRecord(coreRecord)
            remainingExpiry[#remainingExpiry + 1] = descriptor.expiry
        end
        table.sort(remainingExpiry, function(a, b) return a < b end)
        T.equal(#remainingExpiry, 2, "FEFO removed wrong quantity")
        T.truthy(remainingExpiry[1] < 0.2 and remainingExpiry[2] >= 1,
            "FEFO did not remove earlier-expiring safe food")

        -- Hydration retains the drainable with its remaining state.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.WaterBottle"), 1))
        local waterNPC = supplyNPC("supply_water", { emptyBaseline = true })
        local waterOK = SupplyService.Process({
            requesterId = waterNPC.id, resourceKind = "HYDRATION",
            required = { thirst = 0.15 }, priority = 90,
        })
        T.equal(waterOK, true, "storage hydration request")
        local retainedWater
        for _, compact in pairs(waterNPC.inventory.items) do
            if compact.type == "Base.WaterBottle" then retainedWater = compact end
        end
        T.truthy(retainedWater and math.abs((retainedWater.uses or 0) - 0.75) < 0.001,
            "hydration remaining-use state was not retained")
        T.truthy(PNC.IndividualNeeds.Get(waterNPC, "thirst") < 0.30,
            "hydration use did not change need")

        -- Medical acquisition precedes the existing treatment use path.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Bandage"), 1))
        local medicalNPC = supplyNPC("supply_medical", { emptyBaseline = true })
        local medicalAcquire = PNC.NeedSupplyBridge.EnsureMedical(
            medicalNPC, "BANDAGE", "ForeArm_L", true
        )
        T.equal(medicalAcquire, true, "medical acquisition")
        T.truthy(PNC.Treatment.HasNPCBandage(medicalNPC),
            "bandage did not enter NPC inventory")
        T.equal(PNC.Treatment.TryNPCBandage(medicalNPC, "ForeArm_L"), true,
            "existing treatment did not use acquired bandage")
        T.equal(medicalNPC.bandagedPart, "ForeArm_L",
            "medical condition was not changed by treatment")
        T.equal(PNC.Treatment.HasNPCBandage(medicalNPC), false,
            "used bandage remained in NPC inventory")

        -- Scarcity sets a cooldown and the retry performs no second candidate query.
        supplyStorage.inventory:clear()
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local scarceNPC = supplyNPC("supply_scarce", { emptyBaseline = true })
        local queriesBefore = PNC.SupplyMetrics.candidateQueries
        local scarceOK, scarceReason = SupplyService.Process({
            requesterId = scarceNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 60,
        })
        T.equal(scarceOK, false, "scarcity request unexpectedly succeeded")
        T.equal(scarceReason, "no_supply", "scarcity reason")
        local queriesAfter = PNC.SupplyMetrics.candidateQueries
        local retryOK, retryReason = SupplyService.Process({
            requesterId = scarceNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 60,
        })
        T.equal(retryOK, false, "scarcity retry unexpectedly succeeded")
        T.equal(retryReason, "retry_suppressed", "scarcity retry cooldown")
        T.equal(PNC.SupplyMetrics.candidateQueries, queriesAfter,
            "retry cooldown still queried storage")
        T.truthy(queriesAfter > queriesBefore, "initial scarcity did not query candidates")

        -- Hunger consumes only an already-carried provision.  It must not turn into
        -- an implicit trip to colony storage; the independent provision request
        -- allocates the food first, and a later need request consumes it.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 2))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local provisionedNPC = supplyNPC(
            "supply_personal_boundary", { emptyBaseline = true }
        )
        local storageBeforeNeed = supplyStorage.inventory:count("Base.Apple")
        local missingProvision, missingReason = SupplyService.Process({
            requesterId = provisionedNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        }, { personalOnly = true, force = true })
        T.equal(missingProvision, false,
            "empty carried provision unexpectedly satisfied hunger")
        T.equal(missingReason, "personal_missing",
            "empty carried provision failure reason")
        T.equal(supplyStorage.inventory:count("Base.Apple"), storageBeforeNeed,
            "hunger response fetched food directly from colony storage")
        local provisionAcquire = SupplyService.Process({
            requesterId = provisionedNPC.id, purpose = "PROVISION",
            resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80,
        }, { acquireOnly = true, ignorePersonal = true, force = true })
        T.equal(provisionAcquire, true,
            "reserve provision could not bypass need retry cooldown")
        T.equal(supplyStorage.inventory:count("Base.Apple"),
            storageBeforeNeed - 1, "provision did not allocate carried food")
        local carriedUse = SupplyService.Process({
            requesterId = provisionedNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        }, { personalOnly = true, force = true })
        T.equal(carriedUse, true, "carried provision was not consumed")
        T.equal(supplyStorage.inventory:count("Base.Apple"),
            storageBeforeNeed - 1, "carried consumption touched colony storage")

        -- One item cannot be duplicated across two NPC requests.
        supplyStorage.inventory:clear()
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local firstNPC = supplyNPC("supply_first", { emptyBaseline = true })
        local secondNPC = supplyNPC("supply_second", { emptyBaseline = true })
        local firstOK = SupplyService.Process({ requesterId = firstNPC.id,
            resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 })
        local secondOK = SupplyService.Process({ requesterId = secondNPC.id,
            resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 })
        T.equal(firstOK, true, "first reservation claimant")
        T.equal(secondOK, false, "second claimant duplicated single food")
        T.equal(supplyStorage.inventory:count("Base.Apple"), 0,
            "single reserved food remained in storage")

        -- A live NPC receives a native InventoryItem before personal use removes it.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local liveSupplyNPC = supplyNPC("supply_live", { emptyBaseline = true })
        local liveSupplyItems = {}
        local liveSupplyContainer = {}
        function liveSupplyContainer:getItems() return javaList(liveSupplyItems) end
        function liveSupplyContainer:AddItem(value)
            liveSupplyItems[#liveSupplyItems + 1] = value
            value.owner = self
            value.getContainer = function(self) return self.owner end
            return value
        end
        function liveSupplyContainer:AddItems(fullType, count)
            local values = {}
            for _ = 1, count do
                values[#values + 1] = self:AddItem(nativeItem(fullType))
            end
            return javaList(values)
        end
        function liveSupplyContainer:DoRemoveItem(value)
            for index = #liveSupplyItems, 1, -1 do
                if liveSupplyItems[index] == value then
                    table.remove(liveSupplyItems, index)
                    return true
                end
            end
            return false
        end
        local liveSupplyBody = {
            getInventory = function() return liveSupplyContainer end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        supplyBodies[liveSupplyNPC.id] = liveSupplyBody
        local liveAcquire = SupplyService.Process({
            requesterId = liveSupplyNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        }, { acquireOnly = true })
        T.equal(liveAcquire, true, "live instant acquisition")
        T.equal(#liveSupplyItems, 1,
            "live acquisition did not enter physical inventory")
        local liveUse, liveUseReason = SupplyService.Process({
            requesterId = liveSupplyNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        })
        local liveSupplyState = PNC.NPCSupplyService.GetDebugState(liveSupplyNPC)
        T.equal(liveUse, true, "live personal use " .. tostring(liveUseReason)
            .. " / " .. tostring(liveSupplyState.byKind.FOOD.lastUseFailure))
        T.equal(#liveSupplyItems, 0,
            "live food use did not mutate physical inventory")
        supplyBodies[liveSupplyNPC.id] = nil

        -- Native food replacements must survive as the same physical transaction.
        -- This models canned food, jars, pans, and similar Base-game vessels.
        do
        local replacementOps = PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
            id = "replacement_food", type = "Base.PanFood", stack = 1,
        }, { food = true, replaceOnUse = "Base.Pan", useDelta = 0 }, {
            resourceKind = "FOOD",
        })
        T.equal(replacementOps[1].op, "remove",
            "food with a replacement did not remove the consumed food")
        T.equal(replacementOps[2].op, "add",
            "food with a replacement did not add a fresh empty vessel")
        T.equal(replacementOps[2].item.type, "Base.Pan",
            "food replacement operation used the wrong empty vessel")

        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.PanFood"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local replacementNPC = supplyNPC("supply_live_replacement", {
            emptyBaseline = true, hunger = 0.30,
        })
        liveSupplyItems = {}
        supplyBodies[replacementNPC.id] = liveSupplyBody
        local replacementAcquire = SupplyService.Process({
            requesterId = replacementNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        }, { acquireOnly = true })
        T.equal(replacementAcquire, true, "replacement food acquisition")
        local replacementUse, replacementReason = SupplyService.Process({
            requesterId = replacementNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        })
        T.equal(replacementUse, true,
            "replacement food use failed: " .. tostring(replacementReason))
        T.equal(#liveSupplyItems, 1,
            "food replacement did not return an item to the native inventory")
        T.equal(liveSupplyItems[1].fullType, "Base.Pan",
            "food replacement returned the wrong native vessel")
        local replacementCompact
        for _, compact in pairs(replacementNPC.inventory.items) do
            if compact.type == "Base.Pan" then replacementCompact = compact end
        end
        T.truthy(replacementCompact,
            "food replacement was not committed to compact inventory")
        T.equal(replacementCompact.itemState and replacementCompact.itemState.age,
            nil, "food replacement retained stale food metadata")
        supplyBodies[replacementNPC.id] = nil
        end

        -- The same complete-food transaction must feed detailed nutrition in realism
        -- mode, while the primitive hunger value uses the overflow reserve.
        do
        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
        local realismFoodNPC = supplyNPC("supply_realism_food", {
            emptyBaseline = true, hunger = 0.20,
        })
        T.truthy(PNC.Inventory.AddItems(realismFoodNPC, {
            { type = "Base.PanFood", stack = 1 },
        }, "root", "test_realism_food"))
        local realismFoodID
        for itemID, compact in pairs(realismFoodNPC.inventory.items) do
            if compact.type == "Base.PanFood" then realismFoodID = itemID end
        end
        T.truthy(realismFoodID, "realism food item was not indexed")
        local realismFoodOK, realismFoodReason =
            SupplyService.ConsumePersonalItem(realismFoodNPC, realismFoodID,
                0.20, "FOOD")
        T.equal(realismFoodOK, true,
            "realism food use failed: " .. tostring(realismFoodReason))
        local realismReplacement
        for _, compact in pairs(realismFoodNPC.inventory.items) do
            if compact.type == "Base.Pan" then realismReplacement = compact end
        end
        T.truthy(realismReplacement,
            "realism food was not fully consumed into its empty vessel")
        T.near(PNC.IndividualNeeds.GetHungerOverflow(realismFoodNPC), 0.60,
            0.000001, "realism food did not preserve hunger overflow")
        local realismNutrition = PNC.IndividualNeeds.GetNutrition(realismFoodNPC)
        T.equal(realismNutrition.calories, 1520,
            "realism food calories were not applied")
        T.equal(realismNutrition.carbohydrates, 72,
            "realism food carbohydrates were not applied")
        T.equal(realismNutrition.proteins, 18,
            "realism food proteins were not applied")
        T.equal(realismNutrition.lipids, 36,
            "realism food lipids were not applied")
        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
        end

        -- A live NPC must drain the native B42 FluidContainer as well as the compact
        -- record. The empty bottle remains available after the final sip.
        do
        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.WaterBottle"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local liveWaterNPC = supplyNPC("supply_live_water", {
            emptyBaseline = true, thirst = 0.30,
        })
        local liveWaterItems = {}
        local liveWaterContainer = {}
        function liveWaterContainer:getItems() return javaList(liveWaterItems) end
        function liveWaterContainer:AddItem(value)
            liveWaterItems[#liveWaterItems + 1] = value
            value.owner = self
            value.getContainer = function(self) return self.owner end
            return value
        end
        function liveWaterContainer:DoRemoveItem(value)
            for index = #liveWaterItems, 1, -1 do
                if liveWaterItems[index] == value then
                    table.remove(liveWaterItems, index)
                    return true
                end
            end
            return false
        end
        local liveWaterBody = {
            getInventory = function() return liveWaterContainer end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        supplyBodies[liveWaterNPC.id] = liveWaterBody
        local liveWaterAcquire = SupplyService.Process({
            requesterId = liveWaterNPC.id, resourceKind = "HYDRATION",
            required = { thirst = 0.20 }, priority = 90,
        }, { acquireOnly = true })
        T.equal(liveWaterAcquire, true, "live hydration acquisition")
        T.equal(#liveWaterItems, 1,
            "live hydration acquisition did not enter physical inventory")
        local liveWaterCompactBefore
        for _, compact in pairs(liveWaterNPC.inventory.items) do
            if compact.type == "Base.WaterBottle" then
                liveWaterCompactBefore = compact
            end
        end
        local liveWaterDescriptor = PNC.ItemUtility.DescribeNPCItem(
            liveWaterCompactBefore)
        T.equal(liveWaterDescriptor.fluidHydration, true,
            "live water descriptor uses the fluid transaction path")
        T.near(liveWaterDescriptor.fluidAmount, 1, 0.000001,
            "live water descriptor exposes its native volume")
        local liveWaterUse, liveWaterReason = SupplyService.Process({
            requesterId = liveWaterNPC.id, resourceKind = "HYDRATION",
            required = { thirst = 0.20 }, priority = 90,
        })
        T.equal(liveWaterUse, true,
            "live hydration use " .. tostring(liveWaterReason))
        local expectedLiveWaterAmount = 1 - 0.20
            / liveWaterDescriptor.hydrationYieldPerLiter
        T.near(liveWaterItems[1]:getFluidContainer():getAmount(),
            expectedLiveWaterAmount,
            0.000001, "live hydration drained the native fluid container")
        local liveWaterCompact
        for _, compact in pairs(liveWaterNPC.inventory.items) do
            if compact.type == "Base.WaterBottle" then liveWaterCompact = compact end
        end
        T.truthy(liveWaterCompact,
            "live hydration removed the complete bottle instead of retaining it")
        T.near(PNC.Inventory.ResolveItemState(liveWaterCompact).fluidAmount,
            expectedLiveWaterAmount,
            0.000001, "live hydration compact state matches native fluid amount")
        supplyBodies[liveWaterNPC.id] = nil
        PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
        end

        -- Native Build 42 groups identical items into one InventoryItem count. A
        -- one-unit consume must decrement that count, not remove the whole stack;
        -- otherwise compact state retains apples that the live body no longer has.
        local stackedNPC = supplyNPC("supply_native_stack", {
            emptyBaseline = true, hunger = 0.30, thirst = 0.30,
        })
        T.truthy(PNC.Inventory.AddItems(stackedNPC, {
            { type = "Base.Apple", stack = 51 },
        }, "root", "test_native_stack_food"))
        local stackedItemID
        for itemID, compact in pairs(stackedNPC.inventory.items) do
            if compact.type == "Base.Apple" then stackedItemID = itemID end
        end
        T.truthy(stackedItemID, "native stack compact item was not created")
        local stackedItems = {}
        local stackedContainer = {}
        function stackedContainer:getItems() return javaList(stackedItems) end
        function stackedContainer:AddItem(value)
            stackedItems[#stackedItems + 1] = value
            value.owner = self
            value.getContainer = function(self) return self.owner end
            return value
        end
        function stackedContainer:DoRemoveItem(value)
            for index = #stackedItems, 1, -1 do
                if stackedItems[index] == value then
                    table.remove(stackedItems, index)
                    return true
                end
            end
            return false
        end
        local stackedNative = nativeItem("Base.Apple")
        stackedNative.count = 51
        stackedContainer:AddItem(stackedNative)
        local stackedBody = { getInventory = function() return stackedContainer end }
        supplyBodies[stackedNPC.id] = stackedBody
        local stackedUse, stackedReason = SupplyService.Process({
            requesterId = stackedNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 85,
        })
        T.equal(stackedUse, true, "stacked native food was consumed: "
            .. tostring(stackedReason))
        T.equal(stackedNative:getCount(), 50,
            "stacked native food removed the complete stack")
        T.equal(stackedNPC.inventory.items[stackedItemID].stack, 50,
            "compact stack did not decrement by one")
        supplyBodies[stackedNPC.id] = nil

        -- A temporary native projection failure must not roll back authoritative
        -- compact provisioning. The missing projection can reconcile on a later spawn.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local projectionNPC = supplyNPC(
            "supply_projection_fallback", { emptyBaseline = true }
        )
        liveSupplyItems = {}
        supplyBodies[projectionNPC.id] = liveSupplyBody
        local projectionFactory = InventoryItemFactory.CreateItem
        InventoryItemFactory.CreateItem = function() return nil end
        instanceItem = nil
        local projectionOK, projectionReason, projectionDetails =
            SupplyService.Process({
                requesterId = projectionNPC.id, resourceKind = "FOOD",
                required = { hunger = 0.20 }, priority = 80,
            }, { acquireOnly = true })
        InventoryItemFactory.CreateItem = projectionFactory
        T.equal(projectionOK, true,
            "native projection failure blocked compact provision: "
                .. tostring(projectionReason))
        T.equal(projectionDetails.physicalProjectionMissing, true,
            "native projection failure was not reported")
        T.equal(#liveSupplyItems, 0,
            "failed physical projection left partial native items")
        local compactProjectionApple = false
        for _, compactItem in pairs(
            PNC.Inventory.EnsureRecordInventory(projectionNPC).items or {}
        ) do
            if compactItem.type == "Base.Apple" then
                compactProjectionApple = true
                break
            end
        end
        T.equal(compactProjectionApple, true,
            "compact provision was not retained")
        supplyBodies[projectionNPC.id] = nil

        -- Live consumption repairs a compact/native mismatch for an already-visible
        -- NPC. This covers items delivered before live projection was added.
        local staleProjectionNPC = supplyNPC(
            "supply_stale_projection", { emptyBaseline = true }
        )
        T.truthy(PNC.Inventory.AddItems(staleProjectionNPC, {
            { type = "Base.Apple", stack = 1, itemState = { age = 1 } },
        }, "root", "test_stale_projection_food"))
        local staleItems = {}
        local staleContainer = {}
        function staleContainer:getItems() return javaList(staleItems) end
        function staleContainer:AddItem(item)
            staleItems[#staleItems + 1] = item
            return item
        end
        function staleContainer:DoRemoveItem(item)
            for index = #staleItems, 1, -1 do
                if staleItems[index] == item then
                    table.remove(staleItems, index)
                    return true
                end
            end
            return false
        end
        local staleBody = { getInventory = function() return staleContainer end }
        supplyBodies[staleProjectionNPC.id] = staleBody
        local staleOK, staleReason = SupplyService.Process({
            requesterId = staleProjectionNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        })
        T.equal(staleOK, true,
            "stale physical projection was not repaired: "
                .. tostring(staleReason))
        T.equal(staleReason, "personal_used",
            "repaired physical projection returned the wrong result")
        T.truthy(PNC.IndividualNeeds.Get(staleProjectionNPC, "hunger") < 0.30,
            "repaired physical projection did not change hunger")
        local staleCompactCount = 0
        for _, compact in pairs(staleProjectionNPC.inventory.items) do
            if compact.type == "Base.Apple" then staleCompactCount = staleCompactCount + 1 end
        end
        T.equal(staleCompactCount, 0,
            "repaired physical projection left compact food behind")
        supplyBodies[staleProjectionNPC.id] = nil

        -- Acquired compact state survives save/load without FULL promotion.
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.WaterBottle"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local saveNPC = supplyNPC("supply_save", { emptyBaseline = true })
        local saveAcquire = SupplyService.Process({
            requesterId = saveNPC.id, resourceKind = "HYDRATION",
            required = { thirst = 0.15 }, priority = 80,
        }, { acquireOnly = true })
        T.equal(saveAcquire, true, "save/load acquisition")
        local supplySaved = PNC.Inventory.Serialize(saveNPC)
        T.equal(supplySaved[2], "BASELINE_DELTA",
            "single acquisition promoted NPC to FULL")
        local saveReloaded = {
            id = saveNPC.id, identitySeed = saveNPC.identitySeed,
            archetypeID = saveNPC.archetypeID, tacticalClass = "colonist",
            recruited = true, alive = true, progression = saveNPC.progression,
            equipment = { worn = {}, attached = {} }, runtime = {},
        }
        PNC.Inventory.Deserialize(saveReloaded, supplySaved)
        local reloadedWater
        for _, compact in pairs(saveReloaded.inventory.items) do
            if compact.type == "Base.WaterBottle" then reloadedWater = compact end
        end
        T.truthy(reloadedWater, "acquired drainable item did not survive save/load")
        T.equal(reloadedWater.uses, nil,
            "default drainable uses were redundantly persisted")
        local reloadedWaterState = PNC.Inventory.ResolveItemState(reloadedWater)
        T.near(reloadedWaterState.usedDelta, 1, 0.000001,
            "default drainable state did not resolve after save/load")

        -- Consuming one baseline bandage records one missing template item.
        loadout.supplies = {{ key = "baseline_bandage", type = "Base.Bandage",
            stack = 2, preferredContainer = "root" }}
        local baselineMedicalNPC = supplyNPC("supply_baseline_medical")
        T.equal(PNC.Treatment.TryNPCBandage(
            baselineMedicalNPC, "ForeArm_L"), true,
            "baseline bandage use")
        local baselineMedicalSaved = PNC.Inventory.Serialize(baselineMedicalNPC)
        T.equal(baselineMedicalSaved[2], "BASELINE_DELTA",
            "baseline bandage use promoted FULL")
        T.equal(#(baselineMedicalSaved[5][3] or {}), 1,
            "baseline bandage decrement was not a sparse upsert")
        loadout.supplies = {}

        -- Unknown items fail conservatively instead of becoming food.
        supplyStorage.inventory:clear()
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Mod.UnknownWidget"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local unknownNPC = supplyNPC("supply_unknown", { emptyBaseline = true })
        local unknownOK, unknownReason = SupplyService.Process({
            requesterId = unknownNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 70,
        })
        T.equal(unknownOK, false, "unknown item selected as food")
        T.equal(unknownReason, "no_supply", "unknown item failure reason")

        local modWaterRecord = CoreInventory.encodeItem(
            nativeItem("Mod.WaterCanteen"), 1
        )
        local modWaterUtility = PNC.ItemUtility.DescribeCoreRecord(modWaterRecord)
        T.equal(modWaterUtility.hydration, true,
            "compatible modded drink was not recognized")
        T.equal(CoreInventory.getItemFullType(modWaterRecord[1]),
            "Mod.WaterCanteen", "modded ItemTypeId identity round trip")

        -- Destination failure rolls the InventoryTransaction back and releases stock.
        supplyStorage.inventory:clear()
        T.truthy(CoreInventory.deposit(supplyStorage.inventory,
            nativeItem("Base.Apple"), 1))
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local fullNPC = supplyNPC("supply_full", { emptyBaseline = true })
        fullNPC.inventory.maxWeight = 0
        PNC.Const.INVENTORY_HARD_CAPACITY = 0
        local acceptsFull, acceptsFullReason = PNC.Inventory.CanAccept(fullNPC, {
            { type = "Base.Apple", stack = 1 },
        }, "root")
        T.equal(acceptsFull, false,
            "test full inventory preflight " .. tostring(acceptsFullReason))
        local rollbackOK, rollbackReason = SupplyService.Process({
            requesterId = fullNPC.id, resourceKind = "FOOD",
            required = { hunger = 0.20 }, priority = 80,
        })
        T.equal(rollbackOK, false, "full inventory acquisition succeeded")
        T.equal(rollbackReason, "no_capacity", "full inventory rejection reason")
        T.equal(supplyStorage.inventory:count("Base.Apple"), 1,
            "failed transaction lost storage item")
        PNC.SeedDeltaHasReservations = function(value)
            for _ in pairs(value or {}) do return true end
            return false
        end
        T.falsy(PNC.SeedDeltaHasReservations(supplyStorage.inventory.reservations),
            "failed transaction leaked reservation")
        local fullHasApple = false
        for _, compact in pairs(fullNPC.inventory.items) do
            fullHasApple = fullHasApple or compact.type == "Base.Apple"
        end
        T.equal(fullHasApple, false, "failed transaction changed NPC inventory")
        PNC.Const.INVENTORY_HARD_CAPACITY = nil

        -- Candidate evaluation is bounded by records, never logical quantities.
        supplyStorage.inventory:clear()
        supplyStorage.inventory.maxWeight = 100000000
        for index = 1, 60 do
            T.truthy(CoreInventory.deposit(supplyStorage.inventory,
                nativeItem("Mod.Food" .. tostring(index)), 10000))
        end
        PNC.SupplyIndex.Invalidate(supplyStorage)
        local boundedNPC = supplyNPC("supply_bounded", { emptyBaseline = true })
        local evaluatedBefore = PNC.SupplyMetrics.candidateItemsEvaluated
        SupplyService.Process({ requesterId = boundedNPC.id,
            resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 },
            { acquireOnly = true })
        local evaluatedDelta = PNC.SupplyMetrics.candidateItemsEvaluated
            - evaluatedBefore
        T.truthy(evaluatedDelta <= PNC.NeedsDefinitions.SUPPLY_MAX_CANDIDATES,
            "candidate evaluation exceeded bound")

        -- Stable Needs evaluation performs zero stockpile queries.
        local stableNPC = supplyNPC("supply_stable", {
            emptyBaseline = true, hunger = 0.10, thirst = 0.10,
        })
        local stableQueries = PNC.SupplyMetrics.candidateQueries
        PNC.NeedSupplyBridge.Evaluate(stableNPC)
        T.equal(PNC.SupplyMetrics.candidateQueries, stableQueries,
            "stable NPC searched stockpile")
        loadout.supplies = supplyTestOriginalSupplies
    end)
end)

return T.finish("persistence_storage.persistence_storage_bravo")
