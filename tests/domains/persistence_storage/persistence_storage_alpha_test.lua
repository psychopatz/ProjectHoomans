-- Consolidated ProjectHoomans domain test suite: persistence_storage/persistence_storage_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("persistence_storage.persistence_storage_alpha", function()
    T.test("backstory_persistence_stability", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions.lua"
        )
        do
            local base = "Contents/mods/ProjectHoomans/common/media/lua/shared/"
            local pipe = io.popen('find ' .. base .. 'PNC/Conversation/Definitions/Memory/Backstories -type f -name "*.lua" | sort', "r")
            if pipe then
                for full in pipe:lines() do
                    T.load(full)
                end
                pipe:close()
            end
        end

        local Memory = PNC.Conversation.Memory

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

        local function profileFact(profile, kind)
            local fact = profile and profile.facts and profile.facts[kind]
            T.truthy(fact, "missing backstory fact: " .. tostring(kind))
            return fact
        end

        local record = PNC.Types.NewRecord({
            id = "npc:backstory:stable",
            displayName = "Stable Backstory NPC",
            identitySeed = 90210,
            archetypeID = "parity_merchant",
            tacticalClass = "colonist",
            x = 10,
            y = 20,
            z = 0,
        })
        record.currentResidence = "Rosewood"
        record.medicalStatus = "healthy"

        local initial = Memory.GetBackstoryProfile(record)
        T.truthy(initial.saveSeed ~= nil,
            "backstory profile exposes the deterministic save seed projection")
        local initialHometown = profileFact(initial, "hometown")
        local initialJob = profileFact(initial, "former_job")
        local payload = PNC.Persistence.SerializeRecord(record)
        T.truthy(payload and payload.identity, "backstory persistence payload missing")
        T.truthy(payload.identity.backstory, "stable backstory metadata missing")
        T.equal(payload.identity.backstory.schemaVersion, 1,
            "backstory metadata schema changed")
        T.equal(payload.identity.backstory.selectionClass, "colonist",
            "backstory selection class changed")
        T.equal(payload.identity.backstory.selections.hometown, initialHometown.id,
            "hometown stable ID was not serialized")
        T.equal(payload.identity.backstory.selections.former_job, initialJob.id,
            "former job stable ID was not serialized")
        T.falsy(payload.identity.backstory.value,
            "resolved backstory value leaked into persistence")
        T.falsy(payload.identity.backstory.textKey,
            "localized backstory text leaked into persistence")
        T.falsy(payload.identity.backstory.facts,
            "complete generated biography leaked into persistence")
        T.falsy(payload.identity.currentResidence,
            "mutable residence was persisted as immutable identity")
        T.falsy(payload.identity.medicalStatus,
            "mutable medical status was persisted as immutable identity")

        local saveOnly = PNC.Types.NewRecord({
            id = "npc:backstory:save-only",
            displayName = "Save Only Backstory NPC",
            identitySeed = 90211,
            archetypeID = "parity_merchant",
            tacticalClass = "colonist",
            x = 11,
            y = 21,
            z = 0,
        })
        local saveOnlyPayload = PNC.Persistence.SerializeRecord(saveOnly)
        T.truthy(saveOnlyPayload.identity.backstory,
            "durable save did not pin an unqueried backstory")
        T.truthy(saveOnlyPayload.identity.backstory.selections.hometown,
            "durable save omitted the hometown stable ID")

        -- Catalog growth and a new catalog epoch must keep an established ID pinned.
        local originalCatalogVersion = Memory.BACKSTORY_CATALOG_VERSION
        Memory.RegisterBackstory({
            id = "backstory.shared.hometown.catalog_growth_probe",
            class = "shared",
            kind = "hometown",
            value = "catalog_growth_probe",
            textKey = "hometown.rosewood",
        })
        Memory.BACKSTORY_CATALOG_VERSION = originalCatalogVersion + 1
        local afterCatalogChange = Memory.GetBackstoryProfile(record)
        T.equal(profileFact(afterCatalogChange, "hometown").id, initialHometown.id,
            "catalog growth rerolled established hometown")
        T.equal(profileFact(afterCatalogChange, "former_job").id, initialJob.id,
            "catalog growth rerolled established former job")

        local restored = PNC.Persistence.DeserializeRecord(payload, record.id)
        T.truthy(restored, "stable backstory payload did not reload")
        local reloaded = Memory.GetBackstoryProfile(restored)
        T.equal(profileFact(reloaded, "hometown").id, initialHometown.id,
            "save/reload changed established hometown")
        T.equal(profileFact(reloaded, "former_job").id, initialJob.id,
            "save/reload changed established former job")
        T.equal(reloaded.identitySeed, initial.identitySeed,
            "save/reload changed identity seed")

        -- Authored identity definitions may override a fact by stable ID, without
        -- embedding its prose or resolved value.
        local authored = PNC.Types.NewRecord({
            id = "npc:backstory:authored",
            displayName = "Authored Backstory NPC",
            identitySeed = 77,
            archetypeID = "parity_merchant",
            tacticalClass = "colonist",
            identity = {
                backstory = {
                    schemaVersion = 1,
                    catalogVersion = originalCatalogVersion,
                    selectionClass = "colonist",
                    overrides = {
                        hometown = "backstory.shared.hometown.rosewood",
                    },
                },
            },
        })
        local authoredProfile = Memory.GetBackstoryProfile(authored)
        T.equal(profileFact(authoredProfile, "hometown").id,
            "backstory.shared.hometown.rosewood",
            "authored stable-ID override was ignored")
        local authoredPayload = PNC.Persistence.SerializeRecord(authored)
        T.equal(authoredPayload.identity.backstory.overrides.hometown,
            "backstory.shared.hometown.rosewood",
            "authored stable-ID override was not persisted")
        T.falsy(authoredPayload.identity.backstory.value,
            "authored resolved backstory value leaked into persistence")

        -- Legacy records without metadata can still reconstruct from the current
        -- seed/catalog, then become pinned on their next durable write.
        local legacyPayload = copy(payload)
        legacyPayload.identity.backstory = nil
        local legacy = PNC.Persistence.DeserializeRecord(legacyPayload, record.id)
        T.truthy(legacy, "legacy identity without backstory metadata was rejected")
        local legacyProfile = Memory.GetBackstoryProfile(legacy)
        T.truthy(profileFact(legacyProfile, "hometown").id,
            "legacy seed reconstruction produced no hometown")
        T.truthy(legacy.identity.backstory,
            "legacy profile was not pinned after reconstruction")

        Memory.BACKSTORY_CATALOG_VERSION = originalCatalogVersion

        -- Unpinned profiles use the Core save-seed boundary in addition to the NPC
        -- identity seed.  This keeps the same identity coherent across one save while
        -- allowing another save to produce a different authored biography.
        local seededA = PNC.Types.NewRecord({
            id = "npc:backstory:seed-a",
            displayName = "Seed A",
            identitySeed = 90212,
            tacticalClass = "colonist",
        })
        seededA.saveSeed = "projection-save-a"
        local seededProfileA = Memory.GetBackstoryProfile(seededA)
        local selectedA = profileFact(seededProfileA, "hometown").id
        local changedProjection = false
        for index = 1, 32 do
            local candidate = PNC.Types.NewRecord({
                id = "npc:backstory:seed-b:" .. tostring(index),
                displayName = "Seed B " .. tostring(index),
                identitySeed = 90212,
                tacticalClass = "colonist",
            })
            candidate.saveSeed = "projection-save-b:" .. tostring(index)
            local candidateProfile = Memory.GetBackstoryProfile(candidate)
            if profileFact(candidateProfile, "hometown").id ~= selectedA then
                changedProjection = true
                break
            end
        end
        T.truthy(changedProjection,
            "save seed participates in unpinned backstory selection")
    end)

    T.test("camp_persistence_facility_activity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_CAMP = "camp",
                ORDER_PATROL = "patrol",
                ROAM_DEFAULT_RADIUS = 8,
                ROAM_TARGET_RADIUS = 4,
                ROAM_REACHED_DISTANCE = 1.5,
                ROAM_PAUSE_MIN_MS = 1000,
                ROAM_PAUSE_MAX_MS = 3000,
            },
            Core = {
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do
                        if type(val) == "table" then
                            local sub = {}
                            for sk, sv in pairs(val) do sub[sk] = sv end
                            out[k] = sub
                        else
                            out[k] = val
                        end
                    end
                    return out
                end,
            },
        }

        local Repo = T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionRecordRepository.lua")

        -- 1. Standing camper serializes its camp order directly.
        local standingCamper = {
            id = "npc_1",
            recruited = true,
            anchorX = 100, anchorY = 200, anchorZ = 0,
            orderSpec = {
                kind = "camp",
                campId = "camp:1",
                x = 100, y = 200, z = 0,
                ownerUsername = "Pat",
            },
            runtime = {},
        }
        local serializedStanding = Repo.SerializeOrder(standingCamper)
        T.truthy(serializedStanding, "Standing camper order must serialize")
        T.equal(serializedStanding.kind, "camp", "Standing camper must remain camp")
        T.equal(serializedStanding.campId, "camp:1", "Standing camper campId preserved")

        -- 2. Camper currently sitting/sleeping in a temporary facility_activity must
        --    unwrap runtime.facilityActivity.previousOrder and serialize camp (NOT nil).
        local seatedCamper = {
            id = "npc_2",
            recruited = true,
            anchorX = 102, anchorY = 200, anchorZ = 0,
            orderSpec = {
                kind = "facility_activity",
                facilityId = "seat:1",
            },
            runtime = {
                facilityActivity = {
                    seating = true,
                    previousOrder = {
                        kind = "camp",
                        campId = "camp:1",
                        x = 102, y = 200, z = 0,
                        ownerUsername = "Pat",
                    },
                },
            },
        }
        local serializedSeated = Repo.SerializeOrder(seatedCamper)
        T.truthy(serializedSeated, "Seated camper must not serialize nil orderSpec")
        T.equal(serializedSeated.kind, "camp", "Seated camper must preserve durable camp order")
        T.equal(serializedSeated.campId, "camp:1", "Seated camper campId preserved")

        -- 3. Facility activity with no durable previousOrder still returns nil safely.
        local transientOnly = {
            id = "npc_3",
            anchorX = 104, anchorY = 200, anchorZ = 0,
            orderSpec = { kind = "facility_activity" },
            runtime = { facilityActivity = { seating = true } },
        }
        T.falsy(Repo.SerializeOrder(transientOnly), "Transient facility_activity without previousOrder returns nil")

        -- 4. RestoreDirective restores the camp order cleanly on reload.
        local reloaded = { id = "npc_2", recruited = true, anchorX = 102, anchorY = 200, anchorZ = 0 }
        Repo.RestoreDirective(reloaded, { orderSpec = serializedSeated })
        T.truthy(reloaded.orderSpec, "Reloaded camper should have orderSpec")
        T.equal(reloaded.orderSpec.kind, "camp", "Reloaded camper must stay on camp, not revert to follow")
        T.equal(reloaded.orderSpec.campId, "camp:1", "Reloaded camper keeps campId")
    end)

    T.test("client_native_path_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local actionState = "pathfind"
        local fenceHandled = false
        local fenceResult = "native_fence_wait"
        local state = {}
        local leaseBegins = 0
        local cancelCalls = 0
        local resetCalls = 0
        local suppressedCalls = 0
        local endedLeaseKey
        local clearedPath = "unchanged"
        local logs = {}
        local goal = {
            x = 10,
            y = 0,
            z = 0,
            revision = 9,
            stopDistance = 0.1,
        }

        local behavior = {
            cancel = function() cancelCalls = cancelCalls + 1 end,
            reset = function() resetCalls = resetCalls + 1 end,
        }

        local body = {}
        function body:getPathFindBehavior2() return behavior end
        function body:pathToLocationF() end
        function body:getActionStateName() return actionState end
        function body:getPath2() return nil end
        function body:setPath2(path) clearedPath = path end
        function body:getX() return 0 end
        function body:getY() return 0 end
        function body:getZ() return 0 end

        local Controller = {
            CONTROLLER_CHECK_MS = 250,
            STALL_TIMEOUT_MS = 300,
            RETRY_BASE_MS = 500,
            REQUEST_GRACE_MS = 200,
            EnsureState = function() return state end,
            BuildGoal = function() return goal end,
            ClearOwnedPath = function(_, currentState)
                currentState.owned = false
                currentState.leaseKey = nil
                return true
            end,
            UpdatePassageAction = function() return false, nil end,
            UpdateVanillaFenceClimb = function()
                return fenceHandled, fenceResult
            end,
            RequestKey = function() return "test-goal-key" end,
            BeginMovementLease = function() leaseBegins = leaseBegins + 1 end,
            TryNativePassage = function() return false, nil end,
            ShouldProbePassage = function() return false end,
            SubmitPathRequest = function() end,
            RememberProgress = function() end,
            DistanceToGoalSquared = function() return 100 end,
            FinishOwnedPath = function() end,
            NativeActionOwnsMovement = function() return false end,
            RetryDelay = function() return 700 end,
            LogState = function(_, event, detail)
                logs[#logs + 1] = tostring(event) .. " " .. tostring(detail)
            end,
            DescribeBody = function() return " body=recovery-test" end,
        }

        PNC = {
            Core = {
                IsClientOnly = function() return true end,
                Now = function() return now end,
            },
            LiveBodyControl = {
                SuppressZombieState = function()
                    suppressedCalls = suppressedCalls + 1
                end,
                EndNativeMovementLease = function(_, leaseKey)
                    endedLeaseKey = leaseKey
                end,
            },
            ClientPresenceSync = {
                Internal = {
                    IsLocalZombieController = function() return true end,
                    NativePathController = Controller,
                },
            },
        }

        local controllerSrc = T.read(T.path("ProjectHoomans", "client",
            "PNC/PresenceSync/ClientNativePathController/"
                .. "PNC_ClientNativePathController.lua"))
        local recoveryStart = controllerSrc:find(
            "do -- [folded from PNC_ClientNativePathController_Recovery]", 1, true)
        local recoveryStop = controllerSrc:find(
            "\nrequire \"PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Update\"",
            recoveryStart or 1, true)
        T.truthy(recoveryStart ~= nil and recoveryStop ~= nil,
            "missing folded recovery block in PNC_ClientNativePathController.lua")
        local recoveryChunk, recoveryErr = loadstring(
            controllerSrc:sub(recoveryStart, recoveryStop - 1),
            "PNC_ClientNativePathController_Recovery")
        T.truthy(recoveryChunk ~= nil, recoveryErr)
        recoveryChunk()
        T.load("ProjectHoomans", "client",
            "PNC/PresenceSync/ClientNativePathController/"
                .. "PNC_ClientNativePathController_Update.lua")

        local Internal = PNC.ClientPresenceSync.Internal

        -- Active window traversal keeps the native lease while its action state runs.
        state = {
            localController = true,
            nextControllerCheckAt = 2000,
            forcedTraversalUntil = 2500,
            forcedTraversalState = "climbwindow",
        }
        actionState = "climbwindow"
        local handled, reason = Internal.UpdateNativePathController({}, body, now)
        T.truthy(handled, "active window traversal was released early")
        T.equal(reason, "native_window_climb", "active traversal result changed")
        T.equal(leaseBegins, 1, "active traversal did not refresh its movement lease")

        -- The existing vanilla-fence updater retains ownership of its active phase.
        state = {
            localController = true,
            nextControllerCheckAt = 2000,
            forcedTraversalUntil = 2500,
            forcedTraversalState = "climbfence",
        }
        fenceHandled = true
        fenceResult = "native_fence_vanilla"
        handled, reason = Internal.UpdateNativePathController({}, body, now)
        T.truthy(handled, "vanilla fence phase was not handled")
        T.equal(reason, "native_fence_vanilla", "vanilla fence result changed")
        fenceHandled = false

        -- A stale forced action clears its lease fields and enters the bounded retry.
        now = 1200
        state = {
            localController = true,
            nextControllerCheckAt = 2000,
            forcedTraversalUntil = 1100,
            forcedTraversalState = "climbwindow",
        }
        actionState = "pathfind"
        handled, reason = Internal.UpdateNativePathController({}, body, now)
        T.truthy(handled, "expired traversal did not remain handled")
        T.equal(reason, "native_path_retry_wait", "expired traversal retry state changed")
        T.equal(state.forcedTraversalUntil, nil, "expired traversal timer remained set")
        T.equal(state.forcedTraversalState, nil, "expired traversal action remained set")
        T.equal(state.failed, true, "expired traversal did not enter retry state")
        T.equal(state.retryAt, 1700, "expired traversal retry deadline changed")

        -- A dropped engine request releases both behavior and the movement lease.
        now = 5000
        state = {
            localController = true,
            nextControllerCheckAt = 6000,
            owned = true,
            leaseKey = "native-test-lease",
            startedAt = 0,
            lastProgressAt = 5000,
            retries = 2,
        }
        actionState = "pathfind"
        handled, reason = Internal.UpdateNativePathController({}, body, now)
        T.truthy(handled, "dropped engine request was not handled")
        T.equal(reason, "native_path_failed", "dropped engine request result changed")
        T.equal(cancelCalls, 1, "dropped engine request did not cancel behavior")
        T.equal(resetCalls, 1, "dropped engine request did not reset behavior")
        T.equal(clearedPath, nil, "dropped engine request retained path2")
        T.equal(suppressedCalls, 1, "dropped engine request did not suppress zombie state")
        T.equal(endedLeaseKey, "native-test-lease", "dropped engine request ended the wrong lease")
        T.equal(state.failed, true, "dropped engine request did not mark failure")
        T.equal(state.owned, false, "dropped engine request retained path ownership")
        T.equal(state.leaseKey, nil, "dropped engine request retained its lease key")
        T.equal(state.retryAt, 5700, "dropped engine request retry deadline changed")
        T.contains(logs[#logs], "native_controller_failed", "failure diagnostic event")
        T.contains(logs[#logs], "engine_request_dropped", "failure diagnostic reason")
    end)

    T.test("colony_journal_client_order", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 100
        PNC = {
            Const = { CMD_COLONY_JOURNAL = "colony_journal" },
            Core = { Now = function() clock = clock + 1; return clock end },
            Client = { Internal = {} },
            Network = {
                ClientState = {
                    colonyJournal = { rows = {} },
                    colonyJournalRevision = 0,
                },
            },
        }

        local handlers = {}
        function PNC.Client.Internal.RegisterServerCommand(command, handler)
            if command then handlers[command] = handler end
        end

        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Colony.lua")

        local apply = PNC.Client.Internal.ApplyColonyJournal
        local row = function(sequence) return { sequence, sequence, 1, 3, "npc", "NPC" } end
        apply({ rows = { row(1), row(2) }, nextCursor = 2, latestSequence = 2 })

        local journal = PNC.Network.ClientState.colonyJournal
        T.equal(journal.rows[1][1], 2, "latest journal row is first")
        T.equal(journal.rows[2][1], 1, "older journal row follows latest")
        local revision = PNC.Network.ClientState.colonyJournalRevision

        apply({
            rows = { row(1), row(2) },
            afterCursor = 2,
            nextCursor = 2,
            latestSequence = 2,
        })
        T.equal(#journal.rows, 2,
            "replayed journal page does not duplicate rows")
        local replayRevision = PNC.Network.ClientState.colonyJournalRevision
        apply({
            rows = { row(1) },
            afterCursor = 0,
            nextCursor = 1,
            latestSequence = 2,
        })
        T.equal(#journal.rows, 2,
            "older journal response is ignored")
        T.equal(PNC.Network.ClientState.colonyJournalRevision, replayRevision,
            "older journal response does not redraw the journal")

        apply({ rows = {}, nextCursor = 2, latestSequence = 2 })
        T.equal(PNC.Network.ClientState.colonyJournalRevision, revision,
            "empty polling response does not redraw the journal")

        apply({ rows = { row(3) }, nextCursor = 3, latestSequence = 3 })
        T.equal(journal.rows[1][1], 3, "newly received row is prepended")
        T.equal(journal.rows[2][1], 2, "previous latest row moves down")
        T.truthy(handlers.colony_journal, "journal command handler is registered")
    end)

    T.test("colony_journal_feed", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isServer = function() return true end
        getGameTime = function()
            return { getWorldAgeHours = function() return 10 end }
        end

        PNC = {
            EventTypes = nil,
            Registry = { Data = {} },
            Factions = {
                GetPlayerFaction = function()
                    return { id = "faction-a" }
                end,
            },
            ColonyStorageRepository = {
                ByID = {
                    storage_a = {
                        id = "storage_a", ownerFactionId = "faction-a",
                        storageType = "primary",
                    },
                },
                EnsureLoaded = function() end,
                Get = function(storageID)
                    return PNC.ColonyStorageRepository.ByID[tostring(storageID)]
                end,
            },
        }

        local EventTypes = require "PNC/Core/Events/PNC_EventDefinitions"
        local Protocol = require "PNC/Core/Networking/PNC_ColonyJournalProtocol"
        local Feed = T.load(T.path(
            "ProjectHoomans", "server", "PNC/Journals/PNC_ColonyJournalFeed.lua"))

        local player = {
            getOnlineID = function() return 7 end,
            getUsername = function() return "alice" end,
        }

        local owned = {
            id = "npc_a", name = "Alice's Guard",
            affiliation = { factionID = "faction-a" },
        }
        local foreign = {
            id = "npc_b", name = "Foreign Guard",
            affiliation = { factionID = "faction-b" },
        }

        T.equal(Protocol.MAX_BATCH, 32, "journal batch is bounded")
        T.equal(Protocol.EventCode(EventTypes.NPC_WATER_REFILL_DRANK), 11,
            "combined refill-drink event has a stable compact code")
        T.equal(#Protocol.ToWire({
            sequence = 1, at = 2, source = 1, eventCode = 3,
            subjectID = "npc_a", label = "Guard", args = {},
        }), 10, "known wire rows use fixed primitive layout")

        Feed.AppendNPC(EventTypes.NPC_FOOD_CONSUMED, owned, 601,
            "Base.Apple", 0.25, 0.10)
        Feed.AppendNPC(EventTypes.NPC_FOOD_CONSUMED, foreign, 602,
            "Base.Berry", 0.25)
        Feed.AppendStorage(EventTypes.STORAGE_ITEM_DEPOSITED, "storage_a",
            "alice", 101, 3, "test", 603)

        local first = Feed.GetDelta(player, { after = 0, limit = 32 })
        T.equal(#first.rows, 2, "delta filters entries to the player's faction")
        T.equal(first.rows[1][4], Protocol.EventCode(EventTypes.NPC_FOOD_CONSUMED),
            "NPC event code is compact")
        T.equal(first.rows[1][9], 0.10,
            "NPC dual-consumption effect survives the colony journal wire format")
        T.equal(first.rows[2][3], Protocol.SOURCE_STORAGE,
            "storage source is represented in the wire row")
        T.equal(first.more, false, "small delta does not page")
        T.truthy(first.nextCursor >= 3, "cursor advances over global sequence")

        local after = first.nextCursor
        for index = 1, 35 do
            Feed.AppendNPC(EventTypes.NPC_SKILL_LEVEL_UP, owned, 700 + index,
                "Axe", index)
        end
        local page = Feed.GetDelta(player, { after = after, limit = 2 })
        T.equal(#page.rows, 2, "journal page respects requested limit")
        T.equal(page.more, true, "journal page reports remaining rows")
        T.equal(page.nextCursor, page.rows[2][1], "paged cursor is last sent sequence")

        local next = Feed.GetDelta(player, { after = page.nextCursor, limit = 32 })
        T.truthy(#next.rows > 0, "journal resumes after the page cursor")
    end)

    T.test("colony_journal_sidebar_button", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local source = T.read("ProjectHoomans", "client",
            "PNC/UI/Communities/PNC_ColonyJournalButton.lua")
        local windowSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Communities/PNC_ColonyJournalWindow.lua")

        T.contains(source, "PsychopatzCore.UI.Sidebar",
            "journal button uses the core sidebar provider")
        T.contains(source, "Sidebar.Register",
            "journal button is registered through the reusable provider")
        T.contains(source, 'id = "PNC.ColonyJournal"',
            "journal button has a stable provider id")
        T.contains(source, "RadioImageAnimation",
            "journal registration uses the core radio animation")
        T.contains(source, "imageRefreshInterval = 200",
            "sidebar refreshes animated radio frames at the configured cadence")
        T.contains(source, "Signal_found/2.png",
            "sidebar uses the shared inactive radio frame")
        T.contains(source, "Signal_search/",
            "sidebar uses the shared active radio animation")
        T.contains(source, "HasPlayerDevice",
            "sidebar stays available while the radio is present but inactive")
        T.falsy(string.find(source, "Item_WalkieTalkieCivilian", 1, true),
            "sidebar does not use the static walkie-talkie icon")
        T.falsy(string.find(source, "enabled = hasRadio", 1, true),
            "journal access icon is incorrectly disabled without a radio")
        T.contains(source, "ButtonAPI.HasRadio = hasRadio",
            "journal radio gate is not reusable by hub functionality")
        T.contains(source, "local hub = PNC.CommandHub",
            "journal icon does not depend on a second sidebar registration")
        T.contains(source, "return hub.Toggle()",
            "journal icon does not open the colony command hub")
        T.falsy(string.find(source, "ColonyJournalUI.Toggle", 1, true),
            "journal icon still opens the journal directly")
        T.falsy(string.find(source, "ISEquippedItem.initialise", 1, true),
            "journal module does not own the vanilla sidebar hook")
        T.falsy(string.find(source, "host:addChild(button)", 1, true),
            "journal module does not create a detached sidebar control")
        T.contains(windowSource, "PNC_ColonyStorageActivityPresentation",
            "journal reuses the storage activity formatter")
        T.contains(windowSource, "StorageJournal.FIELD",
            "journal maps compact storage fields before presentation")
        T.contains(windowSource, "Signal_found/2.png",
            "journal uses the radio idle signal frame")
        T.contains(windowSource, "Signal_search/",
            "journal uses the shared radio search animation")
        T.contains(windowSource, "imageX = header.x + header.width - imageSize",
            "journal positions the radio animation at the header right edge")
        T.contains(windowSource, "RadioDeviceState.HasPlayerDevice",
            "journal exposes radio possession separately from event-window access")
        T.contains(windowSource, "function JournalUI.CanOpen()",
            "journal does not expose an explicit window availability predicate")
        T.contains(windowSource, "return true",
            "journal window remains available without a radio")
        T.contains(windowSource, "WidgetWindow.Install",
            "journal window does not use the shared detachable widget control")
        T.contains(windowSource, 'id = "pnc-colony-journal-widget"',
            "journal widget does not have a stable toolbar id")
        T.contains(windowSource, "Options.ApplyOpacity(window, Options.GetOpacity())",
            "journal window does not consume shared command-hub opacity")
        T.contains(windowSource, 'Options.ApplySurfaceOpacity(self.list, "detail")',
            "journal list does not use the shared detail opacity role")
        T.contains(windowSource, 'self.contentOpacity = Options.GetContentOpacity("detail")',
            "journal header does not use the shared detail opacity role")
        T.contains(windowSource, "window.owner = owner or window.owner",
            "journal window is not attached to its colony hub owner")
        T.contains(windowSource, "function JournalUI.Close()",
            "journal window has no managed child close path")
        T.falsy(string.find(windowSource, "radioFooterRect", 1, true),
            "journal does not use a lower radio strip")
        T.falsy(string.find(windowSource, 'UI_PNC_ColonyJournal_Live', 1, true),
            "journal does not render a live status label")
        T.falsy(string.find(windowSource, 'UI_PNC_ColonyJournal_Offline', 1, true),
            "journal does not render a radio offline status label")
        T.falsy(string.find(windowSource, "Stored: %s x%d by %s", 1, true),
            "journal does not render raw storage wire fields")
    end)

    T.test("core_group_journey_persistence", function()
        -- uses shared kernel T
        PNC = {}
        T.addPackagePaths()
        require "PNC/Core/Director/PNC_DirectorConfig"
        local Types = require "PNC/Core/Director/PNC_AbstractWorldTypes"
        local Journey = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"

        local journey = assert(Journey.New(
            "agroup_persist",
            {
                origin = { x = 100, y = 200, z = 0 },
                destination = { x = 500, y = 200, z = 0 },
                originAnchorID = "aloc_a",
                destinationAnchorID = "aloc_b",
                speed = 40,
                startAt = 10,
            },
            10
        ))
        journey = assert(Journey.Advance(journey, 15))

        local raw = {
            revision = 7,
            locationsByID = {
                aloc_a = {
                    id = "aloc_a", type = "SETTLEMENT",
                    x = 100, y = 200, z = 0,
                },
                aloc_b = {
                    id = "aloc_b", type = "SETTLEMENT",
                    x = 500, y = 200, z = 0,
                },
            },
            groupsByID = {
                agroup_persist = {
                    id = "agroup_persist",
                    factionId = "faction_persist",
                    groupType = "CARAVAN",
                    memberIds = { "actor_1", "actor_2" },
                    leaderId = "actor_1",
                    mission = "TRAVEL",
                    state = "TRAVELING",
                    location = {
                        id = "aloc_a", type = "SETTLEMENT",
                        x = 100, y = 200, z = 0,
                    },
                    targetLocation = {
                        id = "aloc_b", type = "SETTLEMENT",
                        x = 500, y = 200, z = 0,
                    },
                    stateStartedAt = 10,
                    stateEndsAt = journey.eta,
                    journey = journey,
                },
            },
        }

        local normalized = Types.NormalizeRegistry(raw)
        local group = normalized.groupsByID.agroup_persist
        T.truthy(group, "normalized group missing")
        T.truthy(group.journey, "Core journey must survive normalization")
        T.equal(group.journey.journeyID, journey.journeyID,
            "journey identity must survive normalization")
        T.near(group.journey.distanceTravelled,
            journey.distanceTravelled, 0.0001,
            "journey progress must survive normalization")

        local reloaded = Types.NormalizeRegistry(normalized)
        local roundTrip = reloaded.groupsByID.agroup_persist
        T.truthy(roundTrip and roundTrip.journey,
            "journey must survive repeated save/load normalization")
        T.equal(roundTrip.journey.journeyID, journey.journeyID,
            "journey identity must stay stable")
        T.near(roundTrip.journey.progress, journey.progress, 0.0001,
            "journey progress must stay stable")
    end)

    T.test("domain_codec_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do result[key] = copy(item) end
            return result
        end

        PNC = {
            Core = {
                DeepCopy = copy,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            Const = { DEFAULT_HP_MAX = 100, GENERATOR_VERSION = 4 },
            Identity = {
                NormalizeSeed = function(value) return tonumber(value) or 1 end,
                NormalizeBirthDate = copy,
            },
        }

        local Health = require "PNC/Core/Health/PNC_HealthRepository"
        local raw = {
            current = 75, max = 100, state = "incapacitated", incapacitatedReason = "bullet",
            body = {
                partBase = 80, parts = { Head = 60 }, lastBleedAt = 999,
                wounds = { Head = { severity = 3, bleedingRate = 2 } },
                infection = { active = true, progress = 1.5 },
                wholeBodyAilments = { pain = { severity = 0.25 } },
            },
        }
        local encoded = Health.Serialize(raw, 100)
        local decoded = Health.Normalize(encoded, 100)
        T.equal(encoded.body.partBase, 80, "compact body retains a non-default baseline")
        T.equal(decoded.body.parts.Head.current, 60, "body override survives compact encoding")
        T.equal(decoded.body.parts.Neck.current, 80, "baseline reconstructs standard parts")
        T.equal(decoded.body.bleedingRate, 2, "open wounds reconstruct bleeding")
        T.equal(decoded.body.lastBleedAt, 0, "wall-clock bleeding state resets after restart")
        T.equal(decoded.body.infection.progress, 1, "infection retains its established bound")
        T.equal(decoded.body.wholeBodyAilments.pain.severity, 0.25, "ailment quantization roundtrip")
        T.equal(decoded.incapacitatedReason, "bullet", "incapacitation reason survives")
        T.equal(raw.body.infection.progress, 1.5, "schema projection leaves source state untouched")
        T.falsy(Health.SerializeStamina({ current = 100, max = 100 }),
            "full stamina stays omitted from compact saves")
        local record = {}
        Health.RestoreStamina({ current = 40, max = 100 }, record)
        T.equal(record.stamina.current, 40, "Health owns stamina restoration")
        Health.RestoreHealth(record, { current = 0, state = "corpse" })
        T.equal(record.alive, false, "Health owns saved alive/dead derivation")
        T.equal(record.health.state, "corpse", "health restoration preserves the saved terminal state")

        local Identity = require "PNC/Core/Identity/PNC_IdentityRepository"
        local profile = {
            seed = 7, displayName = "Codec", archetypeID = "codec",
            backstory = { selections = { hometown = "town:one" }, selectionClass = "neutral" },
            survivor = { voice = "one", voicePrefix = "two", voiceType = 1, voicePitch = 0.5 },
        }
        local normalized = Identity.Normalize(profile, { id = "codec", name = "Codec" })
        T.equal(normalized.seed, 7, "identity repository preserves canonical seed")
        T.equal(normalized.survivor.voiceProfile.complete, true, "voice profile provenance is complete")
        T.equal(normalized.backstory.selections.hometown, "town:one", "stable biography ID survives")
        T.falsy(normalized == profile, "identity schema output owns its copy")
        T.falsy(profile.survivor.voiceProfile, "identity serialization leaves source profile untouched")
        T.equal(Identity.ValidateRecord({ identity = { survivor = {
            voiceProfile = { schemaVersion = 2 },
        } } }), "voice_profile_unsupported", "voice schema still fails closed")
        T.falsy(PNC.Persistence, "owning codecs do not load persistence orchestration")
        T.falsy(PNC.Conversation, "identity codec does not load dialogue or realization")
    end)

    T.test("facility_activity_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        local released, restored
        PNC = {
            Core = { Distance = function() return 0 end },
            FacilityJobDefinitions = {
                Get = function() return { sceneId = "facility.test" } end,
            },
            FacilityReservations = {
                Release = function(id) released = id; return true end,
            },
            TaskLeaseService = {
                Get = function() return nil end,
            },
            Registry = {
                GetLiveZombie = function() return nil end,
            },
            OrderSystem = {
                RegisterNormalizer = function() end,
                SetOrder = function(_, order) restored = order end,
            },
            JobSystem = { RegisterOrder = function() end },
            BehaviorRegistry = { Register = function() end },
            AnimationScenes = {
                Stop = function() error("scene stop failed") end,
            },
        }

        T.autoLoadDir("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior")
        local Jobs = T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Api.lua")
        local record = {
            id = "npc:orphan",
            runtime = {
                animationScene = { id = "facility.test" },
                facilityActivity = {
                    reservationId = "reservation:orphan",
                    taskLeaseId = "task_lease:missing",
                    previousOrder = { kind = "colony_home" },
                },
            },
        }

        local ok, reason = Jobs.Stop(record, "orphan_recovery")
        T.truthy(ok, "activity stop succeeds even when scene interruption errors")
        T.equal(reason, "facility_activity_stopped", "stop reports cleanup")
        T.equal(record.runtime.facilityActivity, nil,
            "orphan activity is removed")
        T.equal(released, "reservation:orphan",
            "orphan reservation is released")
        T.equal(restored.kind, "colony_home", "previous order is restored")

        local abortRecord = {
            id = "npc:order_change",
            orderSpec = { kind = "facility_activity" },
            runtime = {
                animationScene = { id = "facility.test" },
                facilityActivity = {
                    reservationId = "reservation:order_change",
                    taskLeaseId = "task_lease:missing",
                    previousOrder = { kind = "follow" },
                },
            },
        }
        released, restored = nil, nil
        local aborted, abortReason = Jobs.AbortForOrderChange(
            abortRecord, nil, "order_changed")
        T.truthy(aborted, "order change abort succeeds even when scene stop errors")
        T.equal(abortReason, "facility_activity_aborted",
            "order change reports an abort")
        T.equal(abortRecord.runtime.facilityActivity, nil,
            "order change clears the facility activity")
        T.equal(abortRecord.runtime.animationScene, nil,
            "order change clears the blocking scene")
        T.equal(abortRecord.orderSpec.kind, "facility_activity",
            "order change abort does not restore the previous order")
        T.equal(restored, nil, "order change abort does not call SetOrder")
        T.equal(released, "reservation:order_change",
            "order change releases an orphaned reservation")

        local foodRecord = {
            id = "npc:interrupted-food",
            runtime = {
                facilityActivity = {
                    capability = "food.dine",
                    resourceKind = "",
                    reservationId = "",
                    taskLeaseId = "",
                    previousOrder = { kind = "follow" },
                },
            },
        }
        Jobs.OnSceneStopped(foodRecord, nil, {
            id = "survival.eat.inventory",
        }, "interrupted")
        T.equal(foodRecord.runtime.facilityActivity, nil,
            "interrupted home eating clears its activity")
        T.truthy((tonumber(foodRecord.runtime.personalFoodRetryAt) or 0) > 0,
            "interrupted home eating receives a bounded retry cooldown")
        T.equal(restored.kind, "follow",
            "interrupted home eating restores the previous order")
    end)

    T.test("follower_abandonment_persistence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Core = {},
        }

        local Repository = require "PNC/Core/Commands/PNC_CompanionRecordRepository"
        local sanitize = Repository.NormalizeAbandonment
        local marker = sanitize({
            eventID = "social:follow_abandonment:npc-1:2:3000",
            ownerKey = "player:account:character-1",
            ownerUsername = "Mara",
            ownerOnlineID = 4,
            hostileKind = "zombie",
            hostileID = 88,
            capturedAt = 3,
            relationshipApplied = true,
            ignored = "not persisted",
        })

        T.truthy(marker, "valid pending marker survives normalization")
        T.equal(marker.eventID, "social:follow_abandonment:npc-1:2:3000",
            "pending marker preserves its id")
        T.equal(marker.hostileKind, "zombie",
            "pending marker preserves hostile classification")
        T.equal(marker.relationshipApplied, true,
            "pending marker preserves relationship application state")
        T.equal(marker.ignored, nil,
            "pending marker remains a compact whitelisted shape")
        T.equal(sanitize({ eventID = "bad", hostileKind = "player" }), nil,
            "invalid hostile classifications are discarded")
    end)

    T.test("go_home_reload_and_world_item_race", function()
        -- Regression smoke proving:
        -- 1. CoreActorExtension persists and restores active return-home travel journeys
        --    (including standingOrder=colony_home & runtime.homeState=RETURNING_HOME)
        --    and repairs legacy dangling travel orders without losing colony_home.
        -- 2. HomeDutyService.SendHome replaces stale standingOrder=follow with
        --    colony_home and clears active WorldItemService intents.
        -- 3. PersistenceCoordinator.Pump flushes dirty CoreStore on dedicated servers.
        -- 4. WorldItemService blocks corpse-rip / autonomous scavenge while returning home
        --    (orderSpec.kind == "travel"), BehaviorSystem TickOwnership yields to active
        --    world_item leases (preventing AtHome/Travel tug-of-war), ActivityStatus
        --    prioritizes world_item above at_home, and Travel watchdog respects active
        --    SelfBandage pauses.
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        local now = 100000
        isServer = function() return true end
        isClient = function() return false end
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Actors = { RuntimeStore = { Registry = {} } },
        }

        local function deepCopy(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, val in pairs(v) do out[k] = deepCopy(val) end
            return out
        end

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_TRAVEL = "travel",
                ORDER_GUARD = "guard",
                ORDER_ROAM = "roam",
                ORDER_CAMP = "camp",
                ORDER_PATROL = "patrol",
                ORDER_SCAVENGE = "scavenge",
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                DEFAULT_HP_MAX = 100,
                ROAM_DEFAULT_RADIUS = 12,
                ROAM_TARGET_RADIUS = 4,
                ROAM_REACHED_DISTANCE = 1,
                ROAM_PAUSE_MIN_MS = 1000,
                ROAM_PAUSE_MAX_MS = 3000,
                TRAVEL_SCHEMA_VERSION = 1,
                TRAVEL_ARRIVAL_RADIUS = 1,
                TRAVEL_JOURNEY_WATCHDOG_INTERVAL_MS = 1000,
                TRAVEL_JOURNEY_STALL_TIMEOUT_MS = 5000,
                TRAVEL_JOURNEY_WATCHDOG_MAX_FAILURES = 1,
            },
            Core = {
                Now = function() return now end,
                DeepCopy = deepCopy,
                Clamp = function(v, lo, hi)
                    v = tonumber(v) or lo
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
                GenerateID = function(prefix) return tostring(prefix) .. "_test_1" end,
                IsAuthority = function() return true end,
                LogWarn = function() end,
            },
            Travel = {
                Route = {
                    NormalizePoint = function(pt, rec)
                        pt = type(pt) == "table" and pt or {}
                        return {
                            x = tonumber(pt.x) or tonumber(rec and rec.x) or 0,
                            y = tonumber(pt.y) or tonumber(rec and rec.y) or 0,
                            z = tonumber(pt.z) or tonumber(rec and rec.z) or 0,
                        }
                    end,
                },
                Providers = {
                    ResolveRoute = function(_, req)
                        local o = req.origin or { x = 0, y = 0, z = 0 }
                        local d = req.destination or { x = 10, y = 0, z = 0 }
                        local dist = math.sqrt((d.x - o.x) ^ 2 + (d.y - o.y) ^ 2)
                        return { totalDistance = dist, points = { o, d }, schemaVersion = 1 }, "corridor"
                    end,
                    ResolveSpeed = function() return 10, "walk" end,
                },
                Arrivals = {
                    Normalize = function(a) return type(a) == "table" and deepCopy(a) or { type = "roam" } end,
                },
            },
            Registry = {
                Data = {},
                DirtyByID = {},
                DirtyDomains = {},
                CoreStoreDirty = false,
                MarkDirty = function(rec) PNC.Registry.DirtyByID[tostring(rec.id)] = true end,
                ForEach = function(fn)
                    for _, rec in pairs(PNC.Registry.Data) do fn(rec) end
                end,
                FlushDirty = function() return 0 end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Model.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Base.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Transition.lua")
        PNC.OrderSystem.RegisterNormalizer("travel", function(_, spec)
            return { kind = "travel", journeyId = spec and spec.journeyId or nil }
        end)
        PNC.OrderSystem.RegisterNormalizer("colony_home", function(_, spec)
            return {
                kind = "colony_home",
                baseId = tostring(spec and spec.baseId or ""),
                x = tonumber(spec and spec.x) or 0,
                y = tonumber(spec and spec.y) or 0,
                z = tonumber(spec and spec.z) or 0,
                radius = math.max(1, tonumber(spec and spec.radius) or 3),
                homeZoneId = spec and spec.homeZoneId or nil,
                stockpileNodeId = spec and spec.stockpileNodeId or nil,
            }
        end)

        local CoreActorExtension = T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_CoreActorExtension.lua")

        -- 1. CoreActorExtension round-trips active return_home travel journey
        local returningRec = {
            id = "npc_drew_1",
            alive = true,
            recruited = true,
            ownerUsername = "Psychopatz",
            x = 10, y = 10, z = 0,
            anchorX = 10, anchorY = 10, anchorZ = 0,
            presenceState = "live",
            orderSpec = { kind = "travel", journeyId = "journey_home_42" },
            travel = PNC.Travel.Model.New(
                { id = "npc_drew_1", x = 10, y = 10, z = 0, presenceState = "live" },
                {
                    journeyId = "journey_home_42",
                    origin = { x = 10, y = 10, z = 0 },
                    destination = { x = 80, y = 80, z = 0 },
                    arrivalRadius = 2,
                    ownerRef = "colony_return_home",
                    arrivalAction = { type = "colony_home", baseId = "base-1", x = 80, y = 80, z = 0, radius = 2, homeZoneId = "zone:base-1" },
                    metadata = { purpose = "return_home", baseId = "base-1", reason = "player_requested" },
                },
                5.0
            ),
            runtime = {},
        }

        local ext = CoreActorExtension.Encode(returningRec, { world = { location = { position = { x = 10, y = 10, z = 0 } } } })
        T.truthy(type(ext) == "table", "CoreActorExtension.Encode produces payload")
        T.truthy(type(ext.travel) == "table", "CoreActorExtension.Encode persists active travel journey")
        T.equal(ext.travel.journeyId, "journey_home_42", "encoded travel keeps journeyId")
        T.equal(CoreActorExtension.RequiresStartupPromotion(ext, {}), true, "active travel requires startup promotion")

        local reloaded = {
            id = "npc_drew_1",
            alive = true,
            x = 10, y = 10, z = 0,
            anchorX = 10, anchorY = 10, anchorZ = 0,
            runtime = {},
        }
        CoreActorExtension.Apply(reloaded, ext)
        T.equal(reloaded.orderSpec and reloaded.orderSpec.kind, "travel", "reloaded record keeps travel order")
        T.truthy(type(reloaded.travel) == "table", "reloaded record restores travel table")
        T.equal(reloaded.travel.state, "en_route", "reloaded travel remains en_route")
        T.equal(reloaded.travel.metadata and reloaded.travel.metadata.purpose, "return_home", "reloaded travel keeps return_home metadata")
        T.equal(reloaded.runtime.homeState, "RETURNING_HOME", "reloaded runtime restores RETURNING_HOME")
        T.equal(reloaded.runtime.homeBaseId, "base-1", "reloaded runtime restores homeBaseId")
        T.equal(reloaded.standingOrder and reloaded.standingOrder.kind, "colony_home", "reloaded standingOrder is colony_home, never follow")

        -- Legacy save without ext.travel repairs dangling travel order to colony_home
        local legacyExt = deepCopy(ext)
        legacyExt.travel = nil
        local legacyRec = {
            id = "npc_legacy_1",
            alive = true,
            x = 20, y = 20, z = 0,
            anchorX = 20, anchorY = 20, anchorZ = 0,
            affiliation = { communityID = "comm-1" },
            runtime = {},
        }
        CoreActorExtension.Apply(legacyRec, legacyExt)
        T.equal(legacyRec.orderSpec and legacyRec.orderSpec.kind, "colony_home", "dangling legacy travel repairs to colony_home")

        -- 2. HomeDutyService.SendHome replaces standingOrder=follow and clears world_item intent
        local clearedIntents = {}
        PNC.WorldItemService = {
            ClearIntent = function(id, reason)
                clearedIntents[tostring(id)] = reason
                return true
            end,
        }
        PNC.HomeDutyService = {
            Internal = {
                SetAtHome = function() return true, "AT_HOME" end,
            },
            IsFollowing = function(rec) return rec.orderSpec and rec.orderSpec.kind == "follow" end,
            IsReturningHome = function(rec)
                return rec.travel and rec.travel.state == "en_route"
                    and rec.travel.metadata and rec.travel.metadata.purpose == "return_home" or false
            end,
            IsAtHome = function() return false end,
            GetHomePoint = function()
                return { x = 80, y = 80, z = 0, radius = 2, homeZoneId = "zone:base-1" }, nil, { id = "base-1", baseZoneId = "zone:base-1" }
            end,
        }
        PNC.Travel.Service = {
            Start = function(rec, req)
                local j = PNC.Travel.Model.New(rec, req, 5.0)
                rec.travel = j
                PNC.OrderSystem.SetOrder(rec, { kind = "travel", journeyId = j.journeyId })
                return j
            end,
        }
        T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Commands.lua")

        local followerRec = {
            id = "npc_follow_2",
            alive = true,
            x = 12, y = 12, z = 0,
            runtime = {},
        }
        PNC.OrderSystem.SetOrder(followerRec, { kind = "follow", ownerUsername = "Psychopatz" })
        T.equal(followerRec.standingOrder.kind, "follow", "initially standingOrder is follow")
        T.equal(followerRec.runtime.followOrderActive, true, "followOrderActive is true while following")

        local sentOk, sentState = PNC.HomeDutyService.SendHome(followerRec, "base-1", "player_requested", { allowFollowOverride = true })
        T.equal(sentOk, true, "SendHome succeeds with allowFollowOverride")
        T.equal(sentState, "RETURNING_HOME", "SendHome returns RETURNING_HOME")
        T.equal(followerRec.orderSpec.kind, "travel", "orderSpec switches to travel")
        T.equal(followerRec.standingOrder.kind, "colony_home", "standingOrder switches from follow to colony_home")
        T.equal(followerRec.runtime.followOrderActive, nil, "followOrderActive cleared on SendHome")
        T.equal(clearedIntents["npc_follow_2"], "return_home_command", "SendHome clears active WorldItemService intent")

        -- Even if a work/task teardown calls RestoreStandingOrder, it must NOT revert to follow!
        PNC.OrderSystem.RestoreStandingOrder(followerRec)
        T.equal(followerRec.orderSpec.kind, "colony_home", "RestoreStandingOrder restores colony_home, NEVER follow")

        -- 3. PersistenceCoordinator.Pump flushes dirty CoreStore ONLY when explicit coreActors domain is marked
        local coreStoreSaves = 0
        PsychopatzCore.Actors.RuntimeStore.Save = function()
            coreStoreSaves = coreStoreSaves + 1
            return true
        end
        PNC.PlayerCharacters = { Registry = { revision = 1, byUUID = {} } }
        PNC.PlayerCharacterTypes = { NormalizeRegistry = function(r) return r end }
        local Coordinator = T.load("ProjectHoomans", "server", "PNC/Server/PNC_PersistenceCoordinator.lua")
        -- Routine pump without coreActors domain mark must NOT rewrite RuntimeStore
        PNC.Registry.CoreStoreDirty = true
        Coordinator.Pump(now + 10000, { force = true })
        T.equal(coreStoreSaves, 0, "routine Pump without coreActors mark does not rewrite RuntimeStore")
        -- Explicit order transition marks coreActors -> dedicated server Pump flushes dirty CoreStore
        Coordinator.MarkDomainDirty("coreActors", "return_home_command")
        local pumped, pumpStatus = Coordinator.Pump(now + 15000, { force = true })
        T.equal(pumped, true, "Coordinator.Pump runs when coreActors is marked: " .. tostring(pumpStatus))
        T.equal(coreStoreSaves, 1, "dedicated server Coordinator.Pump flushes CoreStore after explicit order transition")
        T.equal(PNC.Registry.CoreStoreDirty, false, "CoreStoreDirty cleared after flush")

        -- 4. WorldItemService blocks corpse-rip during travel + TickOwnership yields for active world_item
        PNC.WorldItemContext = {
            Claims = { Claim = function() return true end, Release = function() end, ReleaseForNPC = function() end },
            FindBestCandidate = function() error("must not scan while traveling") end,
        }
        PNC.WorldItemCategories = {}
        PNC.CorpseDumpLoot = { RequestAction = function() error("must not scan corpse dump while traveling") end }
        PNC.WorldItemService = {}
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemService_Requests.lua")
        -- Reload only WorldItemService (skip CorseDumpLoot require overwrite)
        package.loaded["PNC/WorldItems/PNC_WorldItemService_Requests"] = PNC.WorldItemService
        package.loaded["PNC/WorldItems/PNC_CorpseDumpLootService"] = PNC.CorpseDumpLoot
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemService.lua")

        local travelingBleeding = {
            id = "npc_travel_bleed",
            alive = true,
            recruited = true,
            presenceState = "live",
            orderSpec = { kind = "travel", journeyId = "journey_home_42" },
            travel = returningRec.travel,
            inventory = { items = {} },
            runtime = {},
        }
        local ripOk, ripReason = PNC.WorldItemService.RequestBandageRip(travelingBleeding, { urgent = true })
        T.equal(ripOk, false, "RequestBandageRip refuses while returning home")
        T.equal(ripReason, "traveling", "RequestBandageRip reports traveling")

        local autoOk, autoReason = PNC.WorldItemService.TickAutonomous(travelingBleeding, now + 20000)
        T.equal(autoOk, false, "TickAutonomous refuses while returning home")
        T.equal(autoReason, "traveling", "TickAutonomous reports traveling")

        -- TickOwnership yields while world_item lease owns the actor at home (no AtHome tug-of-war)
        local activeLease = { leaseId = "lease-wi-1", npcId = "npc_home_rip", sourceDomain = "world_item" }
        PNC.TaskLeaseService = {
            ForNPC = function(id) return id == "npc_home_rip" and activeLease or nil end,
        }
        PNC.BehaviorSystem = {
            Internal = {
                TickOwnership = {
                    choreographyOwnsBehavior = function() return false end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua")

        local homeRipRec = {
            id = "npc_home_rip",
            alive = true,
            orderSpec = { kind = "colony_home", baseId = "base-1" },
            runtime = {
                worldItem = { action = "rip_bandage", purpose = "wounded_no_bandage", phase = "TRAVEL" },
            },
        }
        local owned = PNC.BehaviorSystem.Internal.TickOwnership.Run(homeRipRec, {}, now)
        T.equal(owned, true, "TickOwnership yields to active world_item lease so AtHome cannot halt movement")
        T.equal(homeRipRec.activeBehavior, "RipClothing", "TickOwnership preserves RipClothing activeBehavior")

        -- ActivityStatus prioritizes world_item (78) above work_and_home/at_home (70)
        PNC.WorkService = {
            BuildActionInformation = function() return { kind = "at_home", baseId = "base-1" } end,
        }
        local ActivityStatus = T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")
        local status = ActivityStatus.Build(homeRipRec)
        T.truthy(type(status) == "table", "ActivityStatus builds status for active world_item")
        T.equal(status.activityId, "world_item:rip_bandage", "world_item status takes priority over at_home Idle")

        -- Stale runtime.worldItem without lease/intent is cleaned automatically
        activeLease = nil
        local ownedStale = PNC.BehaviorSystem.Internal.TickOwnership.Run(homeRipRec, {}, now)
        T.equal(ownedStale, false, "TickOwnership does not yield for stale worldItem without lease/intent")
        T.equal(homeRipRec.runtime.worldItem, nil, "stale runtime.worldItem is cleared")

        -- 5. Travel watchdog does not stall-fail an NPC actively self-bandaging en route home
        PNC.Travel.Service = { Internal = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel_Service/PNC_Travel_Service_Core.lua")
        local bandagingTraveler = {
            id = "npc_bandaging_home",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "travel", journeyId = "journey_home_42" },
            travel = deepCopy(returningRec.travel),
            runtime = {
                selfTreatment = { phase = "bandaging", partId = "ForeArm_L" },
            },
        }
        bandagingTraveler.travel.liveLastProgressAt = now - 60000
        PNC.Registry.Data = { npc_bandaging_home = bandagingTraveler }
        local escalated = PNC.Travel.Service.AuditActiveLiveJourneys(now, true)
        T.equal(escalated, 0, "AuditActiveLiveJourneys does not stall-escalate while SelfBandage is active")
        T.equal(bandagingTraveler.travel.liveLastProgressAt, now, "AuditActiveLiveJourneys refreshes liveLastProgressAt during SelfBandage")
    end)

    T.test("grounded_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local cancelled = 0
        local held = 0
        local reactions = 0
        local stateName = "onground"
        local onFloor = true
        local knockedDown = true
        local reanimateTimer = 60
        local useless = true
        local attackedBy
        local thumpTargetClears = 0
        local onFloorWrites = 0
        local stateChanges = 0
        local authority = true
        local ragdollSimulationActive = false
        local variables = {}
        local playerHitReaction = ""
        local playerStateName = "idle"
        local playerIgnoreMovement = false
        local playerReactionEvents = 0
        local playerBumpWrites = 0

        local friendlyPlayer = {
            getObjectName = function() return "Player" end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "alice" end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local hostilePlayer = {
            getObjectName = function() return "Player" end,
            getOnlineID = function() return 8 end,
            getUsername = function() return "bob" end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getHitReaction = function() return playerHitReaction end,
            getActionStateName = function() return playerStateName end,
            setHitReaction = function(_, value) playerHitReaction = value end,
            reportEvent = function(_, event)
                T.equal(event, "washit", "wrong player reaction event")
                playerReactionEvents = playerReactionEvents + 1
                playerStateName = "hitreaction"
            end,
            setIgnoreMovement = function(_, value) playerIgnoreMovement = value end,
            setBumpType = function() playerBumpWrites = playerBumpWrites + 1 end,
            setBumpFall = function() playerBumpWrites = playerBumpWrites + 1 end,
            setBumpStaggered = function() playerBumpWrites = playerBumpWrites + 1 end,
            setBlockMovement = function() playerBumpWrites = playerBumpWrites + 1 end,
        }

        local hostileZombie = {
            getObjectName = function() return "Zombie" end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local modData = {}
        local body = {
            getActionStateName = function() return stateName end,
            isRagdollSimulationActive = function()
                return ragdollSimulationActive
            end,
            isOnFloor = function() return onFloor end,
            isKnockedDown = function() return knockedDown end,
            isUseless = function() return useless end,
            isNoTeeth = function() return true end,
            isReanimatedForGrappleOnly = function() return false end,
            getAttackedBy = function() return attackedBy end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getModData = function() return modData end,
            setTarget = function() end,
            setTargetSeenTime = function() end,
            setEatBodyTarget = function() end,
            setThumpTarget = function()
                thumpTargetClears = thumpTargetClears + 1
            end,
            clearAggroList = function() end,
            setAttackedBy = function() attackedBy = nil end,
            setStaggerBack = function() end,
            setHitReaction = function() end,
            setBumpDone = function() end,
            setBumpStaggered = function() end,
            setBumpFall = function() end,
            setBumpType = function() end,
            setKnockedDown = function(_, value) knockedDown = value end,
            setOnFloor = function(_, value)
                onFloorWrites = onFloorWrites + 1
                onFloor = value
            end,
            setFallOnFront = function() end,
            setReanimateTimer = function(_, value) reanimateTimer = value end,
            getReanimateTimer = function() return reanimateTimer end,
            setCanWalk = function() end,
            setVariable = function(_, key, value) variables[key] = value end,
            setSitAgainstWall = function() end,
            setCrawler = function() end,
            setFakeDead = function() end,
            setAnimatingBackwards = function() end,
            setUseless = function(_, value) useless = value end,
            setNoTeeth = function() end,
            setReanimatedForGrappleOnly = function() end,
            changeState = function()
                stateChanges = stateChanges + 1
            end,
        }

        ZombieIdleState = { instance = function() return {} end }
        ZombRand = function() return 100 end
        PNC = {
            Const = {
                NPC_GROUNDED_RECOVERY_MS = 1400,
                NPC_GROUNDED_COUNTER_STAGGER_CHANCE = 0.40,
                NPC_GROUNDED_COUNTER_STAGGER_RANGE = 2.25,
                NPC_GROUNDED_COUNTER_STAGGER_DURATION_MS = 650,
                NPC_GROUNDED_COUNTER_STAGGER_TIMEOUT_MS = 1400,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return authority end,
                IsManagedNPCBody = function(candidate) return candidate == body end,
            },
            Combat = {
                CancelAttackAction = function(record)
                    cancelled = cancelled + 1
                    record.runtime.attackAction = nil
                    return true
                end,
            },
            BehaviorMoveIntent = {
                Hold = function()
                    held = held + 1
                    return true
                end,
            },
            PlayerDamage = {
                IsFriendlyOwner = function(record, attacker)
                    return attacker == friendlyPlayer
                        and record.ownerOnlineID == 7
                end,
            },
            CombatZombieReaction = {
                Start = function(_, attacker, options)
                    T.truthy(attacker == hostileZombie, "wrong counter-stagger target")
                    T.truthy(options.knockdown == false,
                        "ground defense was allowed to knock down its attacker")
                    reactions = reactions + 1
                    return true
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl.lua"
        )

        local record = {
            id = "follower",
            ownerOnlineID = 7,
            runtime = { attackAction = { attackType = "melee" } },
        }
        PNC.Registry = {
            FindRecordByZombie = function(candidate)
                return candidate == body and record or nil
            end,
        }

        attackedBy = friendlyPlayer
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "friendly owner push was not handled")
        T.equal(stateName, "onground",
            "recovery bypassed the engine action context")
        T.equal(reanimateTimer, 0,
            "friendly owner push did not trigger native get-up")
        T.truthy(onFloor and knockedDown,
            "recovery cleared pose flags before native get-up selected a clip")
        T.falsy(useless, "native get-up did not lease the engine body")
        T.equal(stateChanges, 0, "recovery changed only the Java state machine")
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now + 100),
            "pending native get-up released movement ownership")
        T.equal(reanimateTimer, 0, "pending native get-up timer drifted")
        T.equal(record.runtime.attackAction, nil,
            "grounded companion retained an attack")
        T.equal(reactions, 0, "friendly owner counter-staggers")
        T.truthy(thumpTargetClears > 0, "grounded recovery retained thump target")
        local floorWritesBeforeSafety = onFloorWrites
        T.truthy(PNC.LiveBodyControl.EnforceManagedSafety(body, "test"),
            "managed safety did not recognize get-up lease")
        T.equal(onFloorWrites, floorWritesBeforeSafety,
            "managed safety cleared floor state during native get-up")

        local floorWritesBeforeGroundedMaintenance = onFloorWrites
        PNC.LiveBodyControl.ApplyHumanizedBodyFlags(body)
        T.equal(onFloorWrites, floorWritesBeforeGroundedMaintenance,
            "periodic body maintenance erased a landing signal")
        T.truthy(onFloor and knockedDown,
            "periodic body maintenance cleared the grounded pose")

        stateName = "getup-fromonback"
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now + 200),
            "native get-up state released movement ownership")
        stateName = "idle"
        onFloor = false
        knockedDown = false
        T.falsy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "completed get-up action retained grounded ownership")
        T.equal(modData.PNC_NativeGetUpLease, nil,
            "completed get-up retained its engine lease")

        stateName = "onground"
        onFloor = true
        knockedDown = true
        attackedBy = hostileZombie
        record.runtime.attackAction = { attackType = "melee" }
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "hostile knockdown was not held for recovery")
        T.equal(stateName, "onground", "hostile early recovery state")
        T.equal(reactions, 1, "grounded counter count")
        T.equal(record.runtime.attackAction, nil,
            "grounded hostile victim retained an attack")

        stateName = "onground"
        onFloor = true
        knockedDown = true
        attackedBy = hostilePlayer
        record.runtime.groundedRecovery = nil
        record.runtime.attackAction = { attackType = "melee" }
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now + 50),
            "hostile player knockdown was not held for recovery")
        T.equal(playerReactionEvents, 1, "player counter-stagger was not presented")
        T.equal(playerHitReaction, "HitReaction", "wrong player reaction state")
        T.equal(playerBumpWrites, 0,
            "player counter-stagger used the NPC bump lifecycle")
        T.equal(record.runtime.attackAction, nil,
            "grounded player attacker retained an NPC attack")
        PNC.PlayerReaction.Pump(now + 1600)
        T.equal(playerHitReaction, "", "player counter-stagger did not release")
        T.falsy(playerIgnoreMovement,
            "player counter-stagger retained native movement ownership")

        now = now + 500
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "ground recovery stopped being authoritative")
        T.equal(reactions, 1, "repeated ground counters")

        now = now + 1000
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "grounded timeout recovery was not handled")
        T.equal(stateName, "onground",
            "hostile recovery bypassed the action context")
        T.equal(reanimateTimer, 0,
            "hostile knockdown did not trigger native get-up after timeout")
        T.equal(variables.ShouldStandUp, true,
            "grounded recovery did not request the native stand-up transition")
        T.truthy(cancelled >= 2 and held >= 2,
            "ground recovery did not suppress combat and movement")

        record.runtime.groundedRecovery = nil
        record.activeJob = "Sleep"
        record.health = { state = "normal" }
        record.runtime.facilityActivity = {
            capability = "sleep",
            phase = "SLEEPING",
        }
        reanimateTimer = 60
        T.falsy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "sleeping NPC was forced to stand")
        T.equal(reanimateTimer, 60, "sleeping NPC get-up timer changed")
        T.equal(modData.PNC_NativeGetUpLease, nil,
            "sleeping NPC retained a native get-up lease")
        record.runtime.facilityActivity.phase = "WAKING"
        record.runtime.facilityActivity.sleepWakePending = true
        T.falsy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "waking sleep NPC was forced into a competing get-up lease")
        T.equal(reanimateTimer, 60, "waking sleep NPC get-up timer changed")
        record.runtime.facilityActivity.sleepWakePending = nil

        record.activeJob = nil
        record.runtime.facilityActivity = nil
        record.health.state = "incapacitated"
        T.falsy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now),
            "incapacitated NPC was forced to stand")
        T.equal(reanimateTimer, 60, "incapacitated NPC get-up timer changed")

        record.health.state = "normal"
        stateName = "getup-fromonback"
        authority = false
        local replicaFloorWrites = onFloorWrites
        T.truthy(PNC.LiveBodyControl.ShouldKeepEngineMovementActive(record, body),
            "replica did not preserve its native get-up ActionContext")
        PNC.LiveBodyControl.MaintainHumanizedBody(body, now, true, true)
        T.equal(onFloorWrites, replicaFloorWrites,
            "replica safety cleared floor state during native get-up")

        local ragdollStateChanges = stateChanges
        stateName = "falldown-ragdoll"
        onFloor = false
        knockedDown = true
        ragdollSimulationActive = true
        record.runtime.groundedRecovery = nil
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now + 100),
            "active ragdoll was not held for physics settlement")
        T.equal(stateChanges, ragdollStateChanges,
            "active ragdoll was forced into a grounded animation state")
        ZombieOnGroundState = {
            instance = function() return "ground_state" end,
        }
        ragdollSimulationActive = false
        T.truthy(PNC.LiveBodyControl.TickGroundedRecovery(record, body, now + 200),
            "settled ragdoll was not handed to native ground recovery")
        T.truthy(stateChanges > ragdollStateChanges,
            "settled ragdoll never left the ragdoll state")
        stateName = "idle"
        onFloor = false
        knockedDown = false
        record.runtime.groundedRecovery = nil

        local bodyControlSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl.lua"
        )
        T.falsy(string.find(
                bodyControlSource,
                'setVariable("bKnockedDown"',
                1,
                true
            ),
            "ground recovery writes callback-owned bKnockedDown")
        T.falsy(string.find(
                bodyControlSource,
                "PNC.Animation.PlayBump",
                1,
                true
            ),
            "ground recovery still routes native onground through bumped")
    end)

    T.test("identity_migration", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do result[key] = deepCopy(item) end
            return result
        end

        local store = {}
        local globalSaves = 0
        ModData = {
            getOrCreate = function(key)
                store[key] = store[key] or {}
                return store[key]
            end,
        }
        GlobalModData = { save = function() globalSaves = globalSaves + 1 end }
        getGameTime = function()
            return { getWorldAgeHours = function() return 500 end }
        end
        getTimeInMillis = function() return 500000 end
        ZombRand = function() return 7 end

        PNC = { Core = {
            DeepCopy = deepCopy,
            GenerateID = function(prefix) return prefix .. "_new" end,
            Now = function() return 500000 end,
            IsAuthority = function() return true end,
        } }
        T.load(SHARED .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Identity/PNC_PlayerCharacterTypes.lua")

        local records = {}
        for index = 1, 6 do
            local uuid = "char_legacy_" .. index
            records[uuid] = {
                uuid = uuid,
                accountIdentity = index % 2 == 0 and "Psychopatz" or "Bob",
                status = "active",
                createdAt = 100 + index,
                firstSeenAt = 100 + index,
                lastSeenAt = 200 + index,
                forename = "Psychopatz",
                surname = "Survivor",
                displayName = index % 2 == 0 and "Psychopatz" or "Bob",
                lastKnownX = 1000 + index,
                lastKnownY = 2000 + index,
                lastKnownZ = 0,
                revision = index,
            }
        end
        store.PNC_PlayerCharacters = {
            schemaVersion = 3,
            revision = 8,
            byUUID = records,
        }

        local oldRelationshipKey = "player:Bob:char_legacy_3"
        local npc = {
            id = "npc_doyle",
            social = { relationships = {
                [oldRelationshipKey] = {
                    familiarity = 45,
                    memories = {
                        { id = "met_doyle", type = "met", aboutKey = oldRelationshipKey,
                            createdAt = 150, strength = 1 },
                    },
                },
            } },
        }
        PNC.Registry = {
            Data = { npc_doyle = npc },
            Get = function(id) return PNC.Registry.Data[tostring(id)] end,
            ForEach = function(callback)
                for id, value in pairs(PNC.Registry.Data) do callback(value, id) end
            end,
            MarkDirty = function(record) record.dirty = true end,
            FlushDirty = function() return 1 end,
        }
        PNC.RelationshipMath = {
            RecalculateRelationship = function(value, key)
                value.targetID = key
                return value, true
            end,
        }

        PNC.NPCKnowledge = {
            Registry = { schemaVersion = 1, revision = 2, byCharacter = {
                char_legacy_5 = { byNPC = { npc_doyle = {
                    npcID = "npc_doyle", firstMetAt = 120,
                    lastInteractionAt = 240, revision = 2,
                    discovered = { ["identity.name"] = {
                        descriptorID = "identity.name", status = "confirmed",
                        value = "Doyle Wild", discoveredAt = 120,
                        lastUpdatedAt = 240, revision = 2,
                    } },
                    evidence = { { id = "doyle_intro", createdAt = 120 } },
                    journalEntries = {}, manualNotes = {},
                } } },
            } },
            EnsureLoaded = function() return true end,
            NormalizeRegistry = function(value) return deepCopy(value) end,
            Save = function()
                if not PNC.NPCKnowledge.Dirty then return false, "not_dirty" end
                store.PNC_NPCKnowledge = deepCopy(PNC.NPCKnowledge.Registry)
                PNC.NPCKnowledge.Dirty = false
                return true, "saved"
            end,
        }

        local function faction(id, key, member)
            return {
                id = id, status = "active", revision = 1,
                ownerPlayerKey = key, playerMemberKeys = { [key] = true },
                memberIDs = member and { [member] = true } or {},
                playerPacifications = {}, relations = {}, tags = {},
            }
        end
        PNC.Factions = {
            Registry = { revision = 1, byID = {
                faction_one = faction("faction_one", "player:Bob:char_legacy_3"),
                faction_two = faction("faction_two", "player:Psychopatz:char_legacy_6", "npc_doyle"),
            }, byPlayerKey = {} },
            EnsureLoaded = function() return true end,
            RebuildIndexes = function()
                PNC.Factions.Registry.byPlayerKey = {}
                for id, value in pairs(PNC.Factions.Registry.byID) do
                    for key in pairs(value.playerMemberKeys) do
                        PNC.Factions.Registry.byPlayerKey[key] = id
                    end
                end
            end,
            Save = function()
                if not PNC.Factions.Dirty then return false, "not_dirty" end
                PNC.Factions.Dirty = false
                return true, "saved"
            end,
        }

        T.load(SERVER .. "Player/PNC_PlayerCharacterService.lua")
        PNC.PlayerCharacters.Load()
        T.load(SERVER .. "Server/PNC_PersistenceCoordinator.lua")

        local username = "Bob"
        local mirror = { PNC_CharacterUUID = "char_legacy_6" }
        local player = {
            getPlayerNum = function() return 0 end,
            getUsername = function() return username end,
            getOnlineID = function() return -1 end,
            getModData = function() return mirror end,
            getDisplayName = function() return username end,
            getDescriptor = function()
                return {
                    getForename = function() return "Psychopatz" end,
                    getSurname = function() return "Survivor" end,
                }
            end,
            getX = function() return 1006 end,
            getY = function() return 2006 end,
            getZ = function() return 0 end,
        }

        local context, reason = PNC.PlayerContext.Resolve(player, "fixture_bootstrap")
        T.equal(reason, "new_identity", "unsupported registry starts a fresh identity")
        T.equal(context.accountKey, "sp_slot_0", "SP account key ignores username")
        T.equal(context.characterUUID, "char_new", "reset registry mints a new UUID")
        T.equal(PNC.PlayerCharacters.Registry.migration, nil,
            "reset registry has no migration state")
        T.equal(store.PNC_PlayerCharacters_v3_Backup, nil,
            "reset registry does not create a migration backup")
        T.equal(globalSaves, 0, "identity reset does not force an extra global save")
    end)

    T.test("inventory_persisted_repair", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })

        local inventory = { Internal = {} }
        local repairCalls = 0
        local dirtyReasons = {}

        inventory.Internal.normalizeLegacyBagSlot = function() end
        inventory.Internal.getRuntimeState = function() return {} end
        inventory.Internal.refreshNextItemSerial = function() end
        inventory.Internal.buildBaseCarryWeight = function() return 8 end
        inventory.Internal.normalizeString = function(value)
            if value == nil or tostring(value) == "" then return nil end
            return tostring(value)
        end
        inventory.Internal.ensureIdentityCard = function()
            return {}, false
        end
        inventory.Internal.removeLegacyIdentityItems = function(_, inv)
            local removed = false
            if inv and inv.items and inv.items.dogtag then
                inv.items.dogtag = nil
                removed = true
            end
            return removed
        end
        inventory.Internal.ensureFactionDogTag = function(record, inv)
            repairCalls = repairCalls + 1
            local item = inv.items.dogtag
            if item then return item, false end
            item = {
                id = "dogtag",
                type = "Base.Necklace_DogTag",
                templateKey = "tmpl:faction_dogtag:0",
                customName = "Dog Tags: patz Coalition",
            }
            inv.items.dogtag = item
            return item, true
        end
        inventory.Internal.normalizeHydrationItems = function()
            return false, false, 0
        end
        inventory.Internal.rebuildContainerMembership = function() return false end
        inventory.Internal.countMapEntries = function(value)
            local count = 0
            for _ in pairs(type(value) == "table" and value or {}) do
                count = count + 1
            end
            return count
        end

        PNC = {
            Inventory = inventory,
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local copy = {}
                    for key, entry in pairs(value) do
                        copy[key] = PNC.Core.DeepCopy(entry)
                    end
                    return copy
                end,
            },
            Const = { GENERATOR_VERSION = 4 },
            Registry = {
                MarkDirty = function(_, reason)
                    dirtyReasons[#dirtyReasons + 1] = reason
                end,
            },
            Factions = {
                Get = function(id)
                    return id == "faction_1"
                        and { id = id, name = "patz Coalition" }
                        or nil
                end,
            },
        }

        inventory.ApplyDelta = function(record, operations)
            for _, operation in ipairs(operations) do
                if operation.op == "remove" then
                    record.inventory.items[operation.itemID] = nil
                elseif operation.op == "add" then
                    local item = PNC.Core.DeepCopy(operation.item)
                    record.inventory.items[item.id] = item
                end
            end
            dirtyReasons[#dirtyReasons + 1] = "inventory"
            return true, operations
        end

        local persistedInventory = {
            items = {
                dogtag = {
                    id = "dogtag",
                    type = "Base.Necklace_DogTag",
                    templateKey = "tmpl:faction_dogtag:0",
                },
            },
            containers = { root = { items = { "dogtag" } } },
            template = { generatorVersion = 4 },
        }
        inventory.Deserialize = function(record)
            record.inventory = persistedInventory
            return persistedInventory
        end
        inventory.SyncEquipmentFromInventory = function() end
        inventory.RebuildCaches = function() end
        inventory.ReconcileWaterContainer = function() end
        inventory.CreateFromTemplate = function(record)
            record.inventory = { items = {}, containers = {} }
            return record.inventory
        end

        T.load(T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_Hydration.lua"
        ))

        local record = {
            id = "npc_jaime",
            name = "Jaime patz",
            affiliation = { factionID = "faction_1" },
            persistedInventory = {
                2,
                "BASELINE_DELTA",
                17,
                { generatorVersion = 4 },
                { 1, { "tmpl:faction_dogtag:0" }, {} },
            },
        }

        local inv = inventory.EnsureRecordInventory(record)
        T.equal(inv.items.dogtag, nil,
            "persisted legacy dogtag is removed instead of re-created")
        T.equal(repairCalls, 0,
            "persisted hydration does not generate a physical identity item")
        T.equal(record.persistedInventory, nil,
            "persisted payload is consumed after hydration")

        local secondRecord = {
            id = "npc_jaime_live",
            name = "Jaime patz",
            affiliation = { factionID = "faction_1" },
            inventory = {
                items = {},
                containers = { root = { items = {} } },
                template = { generatorVersion = 4 },
            },
        }
        inventory.EnsureRecordInventory(secondRecord)
        T.equal(secondRecord.inventory.items.dogtag, nil,
            "current generator inventories keep identity metadata out of items")
    end)

    T.test("journal_routes", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        local CORE = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return { getWorldAgeHours = function() return 2 end }
        end

        local dirtied = {}
        PNC = {
            Registry = {
                MarkDirty = function(record, domain)
                    dirtied[#dirtied + 1] = { record.id, domain }
                end,
            },
        }

        local Events = require "PsychopatzCore/Events/PC_EventBus"
        local CoreJournals = require "PsychopatzCore/Journal/PC_JournalService"
        local EventTypes = require "PNC/Core/Events/PNC_EventDefinitions"
        local Adapter = require "PNC/Journals/PNC_JournalRoutes"
        local StorageJournal = require
            "PNC/Core/Colony/Storage/PNC_ColonyStorageJournal"

        T.equal(Adapter.STORAGE_CAPACITY, StorageJournal.MAX_ENTRIES,
            "storage journal capacity has one authority")
        T.equal(CoreJournals.getType(Adapter.TYPE.COLONY_ACTIVITY).capacity,
            StorageJournal.MAX_ENTRIES,
            "storage journal route preserves canonical capacity")

        local owned = {
            id = "owned", recruited = true, ownerUsername = "player", alive = true,
        }
        local worldNPC = { id = "world", recruited = false, alive = true }
        local abstractNPC = { id = "abstract", recruited = false, persist = true }

        Events.emit(EventTypes.NPC_FOOD_CONSUMED, worldNPC, "Base.Apple", 0.2)
        Events.emit(EventTypes.NPC_DRINK_CONSUMED, abstractNPC, "Base.WaterBottle", 0.3)
        T.equal(Adapter.HasNPC(worldNPC.id), false, "world NPC journal stays lazy")
        T.equal(Adapter.HasNPC(abstractNPC.id), false, "abstract NPC journal stays lazy")

        Events.emit(EventTypes.NPC_FOOD_CONSUMED, owned, "Base.Apple", 0.2, 0.1)
        Events.emit(EventTypes.NPC_DRINK_CONSUMED, owned, "Base.WaterBottle", 0.3, 0.2)
        Events.emit(EventTypes.NPC_WATER_REFILLED, owned, "Base.WaterBottle", 0.75,
            "sink:10:10:0")
        Events.emit(EventTypes.NPC_WATER_REFILL_DRANK, owned, "Base.WaterBottle", 0.30,
            0.75, "sink:10:10:0")
        Events.emit(EventTypes.NPC_SKILL_LEVEL_UP, owned, "Axe", 4)
        Events.emit(EventTypes.NPC_WOUNDED, owned, "Hand_L", "laceration", 7)
        local ownedEntries = Adapter.GetNPC(owned.id)
        T.equal(#ownedEntries, 6, "owned NPC events accepted")
        T.equal(ownedEntries[1][1], EventTypes.NPC_FOOD_CONSUMED,
            "semantic event ID stored")
        T.equal(ownedEntries[1][3], "Base.Apple",
            "stable item identifier stored")
        T.equal(ownedEntries[1][5], 0.1,
            "food journal preserves the secondary hydration effect")
        T.equal(ownedEntries[2][5], 0.2,
            "drink journal preserves the secondary nourishment effect")
        local refillEntry
        for _, entry in ipairs(ownedEntries) do
            if entry[1] == EventTypes.NPC_WATER_REFILLED then
                refillEntry = entry
                break
            end
        end
        T.truthy(refillEntry, "water refill event was routed to the NPC journal")
        T.equal(refillEntry[3], "Base.WaterBottle",
            "water refill journal stores the container type")
        T.equal(refillEntry[4], 0.75,
            "water refill journal stores the amount filled")
        T.equal(refillEntry[5], "sink:10:10:0",
            "water refill journal stores the source identity")
        local drankEntry
        for _, entry in ipairs(ownedEntries) do
            if entry[1] == EventTypes.NPC_WATER_REFILL_DRANK then
                drankEntry = entry
                break
            end
        end
        T.truthy(drankEntry, "combined refill-drink event was routed to the NPC journal")
        T.equal(drankEntry[3], "Base.WaterBottle",
            "combined refill-drink journal stores the container type")
        T.equal(drankEntry[4], 0.30,
            "combined refill-drink journal stores thirst before clearing")
        T.equal(drankEntry[5], 0.75,
            "combined refill-drink journal stores the committed amount")
        T.equal(drankEntry[6], "sink:10:10:0",
            "combined refill-drink journal stores the source identity")
        T.equal(dirtied[#dirtied][2], "npc_journal", "NPC persistence marked dirty")

        for index = 1, 40 do
            Events.emit(EventTypes.NPC_SKILL_LEVEL_UP, owned, "Axe", index)
        end
        T.equal(#Adapter.GetNPC(owned.id), Adapter.NPC_CAPACITY, "NPC journal bounded")

        local payload = Adapter.ExportNPC(owned)
        CoreJournals.remove(Adapter.TYPE.NPC_HISTORY, owned.id)
        T.equal(Adapter.HasNPC(owned.id), false, "NPC journal removed")
        local ok, count = Adapter.ImportNPC(owned, payload)
        T.equal(ok, true, "NPC journal restored")
        T.equal(count, Adapter.NPC_CAPACITY, "NPC journal save round trip")

        local serializedText = ""
        for _, entry in ipairs(payload.entries or {}) do
            for _, value in ipairs(entry) do
                serializedText = serializedText .. tostring(value) .. "|"
            end
        end
        T.equal(string.find(serializedText, "ate an Apple", 1, true), nil,
            "rendered UI strings not persisted")
    end)

    T.test("kahlua_persistence", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function deepCopy(value)
            local output
            local key
            local item
            if type(value) ~= "table" then
                return value
            end
            output = {}
            for key, item in pairs(value) do
                output[key] = deepCopy(item)
            end
            return output
        end

        PNC = {
            Const = {
                PERSISTENCE_VERSION = 5,
                DEFAULT_HP_MAX = 100,
                ROAM_DEFAULT_RADIUS = 10,
                ROAM_TARGET_RADIUS = 2,
                ROAM_REACHED_DISTANCE = 0.75,
                ROAM_PAUSE_MIN_MS = 500,
                ROAM_PAUSE_MAX_MS = 1000,
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
            },
            Core = {
                DeepCopy = deepCopy,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
                Now = function() return 1000 end,
            },
            Identity = {
                NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
                ApplyRecordIdentity = function(record, definition)
                    record.identity = deepCopy(definition.identity or {})
                    record.identitySeed = definition.identitySeed
                    record.archetypeID = definition.archetypeID
                    record.name = definition.displayName or definition.name
                    record.isFemale = definition.isFemale == true
                end,
            },
            Skills = {
                GetBaseLevel = function(_, skillID)
                    return skillID == "Strength" and 2 or 0
                end,
            },
            Types = {
                NewRecord = function(definition)
                    return {
                        id = tostring(definition.id),
                        x = definition.x or 0,
                        y = definition.y or 0,
                        z = definition.z or 0,
                        anchorX = definition.anchorX or definition.x or 0,
                        anchorY = definition.anchorY or definition.y or 0,
                        anchorZ = definition.anchorZ or definition.z or 0,
                        ownerUsername = definition.ownerUsername,
                        weaponMode = definition.weaponMode or "melee",
                        equipmentSpawnMode = definition.equipmentSpawnMode,
                        equipmentPoolID = definition.equipmentPoolID,
                        patrolPoints = {},
                        equipment = definition.equipment or { worn = {}, attached = {} },
                        semanticCognition = definition.semanticCognition,
                        health = { current = 100, max = 100, state = "normal" },
                        recruited = definition.recruited == true,
                        persist = definition.persist ~= false,
                        alive = true,
                    }
                end,
            },
        }

        PNC.NeedsDefinitions = {}
        T.load(ROOT .. "Needs/PNC_PlayerNeedsModel.lua")

        PNC.ConvoEngine = {}
        T.load(T.path(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCognitionProjection.lua"
        ))
        T.load(T.path(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticActionPlan.lua"
        ))

        local originalNext = next
        next = nil
        T.load(ROOT .. "Persistence/PNC_Persistence.lua")

        local record = {
            id = "npc_kahlua",
            persist = true,
            recordRevision = 3,
            identitySeed = 42,
            identity = { seed = 42, displayName = "Kahlua Test", survivor = {} },
            name = "Kahlua Test",
            tacticalClass = "colonist",
            x = 1,
            y = 2,
            z = 0,
            anchorX = 1,
            anchorY = 2,
            anchorZ = 0,
            health = {
                current = 90,
                max = 100,
                state = "normal",
                body = {
                    parts = {
                        ForeArm_L = { current = 76, max = 100 },
                        Head = { current = 88.75, max = 100 },
                    },
                    wounds = {
                        ForeArm_L = {
                            partId = "ForeArm_L",
                            type = "bite",
                            severity = 12,
                            bleedingRate = 0.085,
                            bandaged = true,
                            bandagedAt = 900,
                            healAtWorldHour = 20,
                        },
                    },
                    infection = {
                        active = true,
                        fatal = false,
                        sourcePart = "ForeArm_L",
                        infectedAtWorldHour = 10,
                        fatalAtWorldHour = 58,
                        progress = 0.5,
                        stage = "nauseous",
                        fever = 11.1,
                        temperatureC = 37.4,
                        lastUpdatedWorldHour = 34,
                    },
                    bleedingRate = 0,
                    openWoundCount = 0,
                    bandagedWoundCount = 1,
                    lastBleedAt = 900,
                },
            },
            weaponMode = "melee",
            equipmentSpawnMode = "ranged",
            equipmentPoolID = "Default",
            equipment = { worn = {}, attached = {} },
            progression = { skillLevelDeltas = { Strength = 3 }, skillXP = {} },
            persistedInventory = { revision = 0 },
            liveBodyInstanceID = 9191,
            liveBodyOnlineID = 91,
            liveBodyPopulationID = "7319",
            runtime = {
                bodyLease = "lease-persisted",
            },
            orderSpec = {
                kind = "facility_activity",
                taskLeaseId = "stale-facility-lease",
            },
            campState = {
                schemaVersion = 1, campId = "camp:npc_kahlua",
                anchorX = 4, anchorY = 5, anchorZ = 0, campRadius = 3,
                resourceRadius = 12,
                capturedAtWorldHour = 34,
                resources = {
                    {
                        resourceKey = "bed:8:10:0", resourceKind = "sleep_surface",
                        targetResolver = "bed", originX = 4, originY = 5, originZ = 0,
                        object = { mustNotPersist = true },
                        seatSpots = {
                            { x = 8.5, y = 10.5, z = 0, approachKey = "E:Front",
                                valid = true, seatAnchorX = 8.5,
                                seatAnchorY = 10.5, seatAnchorZ = 0 },
                        },
                    },
                },
            },
            generation = { source = "WORLD_POPULATION_DIRECTOR",
                generationId = "POP_GROUP_0000042", sectorId = "psector_1_2",
                createdAt = 34, seed = 42 },
            vanillaTraits = { "Base.HighThirst", "Overweight" },
            vanillaTraitsAuthored = true,
            semanticCognition = {
                npcID = "npc_kahlua",
                revision = 2,
                facts = {
                    {
                        subject = "SEEN",
                        targetID = "npc_sarah",
                        status = "known",
                        value = true,
                        observedAt = 30,
                    },
                },
            },
            semanticActionPlan = {
                planID = "plan:npc_kahlua",
                npcID = "npc_kahlua",
                source = "semantic_dialogue",
                state = "RUNNING",
                currentStep = 1,
                steps = {
                    {
                        id = "step:guard",
                        action = "GUARD",
                        state = "TRAVEL",
                        assignment = { x = 4, y = 5, z = 0 },
                    },
                },
            },
        }

        local payload = PNC.Persistence.SerializeRecord(record)
        T.truthy(payload, "serialization failed without next()")
        T.truthy(payload.progression.skillLevelDeltas.Strength == 3, "skill delta serialization failed")
        T.truthy(payload.health.body.wounds.ForeArm_L, "body wound was not serialized")
        T.truthy(payload.health.body.infection.active == true, "infection was not serialized")
        T.truthy(payload.health.body.infection.stage == "nauseous", "infection stage was not serialized")
        T.truthy(payload.health.body.parts.ForeArm_L == 76,
            "body-part health was not compacted")
        T.truthy(payload.health.lastDamageAt == nil,
            "transient damage timestamp was persisted")
        T.truthy(payload.equipmentSpawnMode == "ranged", "equipment spawn override was not serialized")
        T.truthy(payload.equipmentPoolID == "Default", "equipment pool was not serialized")
        T.truthy(payload.bodyHint.instanceID == 9191, "live body instance hint was not serialized")
        T.truthy(payload.bodyHint.lease == "lease-persisted", "live body lease hint was not serialized")
        T.truthy(payload.bodyHint.populationId == "7319",
            "live body population hint was not serialized")
        T.truthy(payload.generation.generationId == "POP_GROUP_0000042",
            "population provenance was not serialized")
        T.truthy(payload.vanillaTraits.highthirst == true,
            "vanilla physiological trait was not serialized")
        T.truthy(payload.vanillaTraits.overweight == true,
            "vanilla weight trait was not serialized")
        T.truthy(payload.vanillaTraitsAuthored == true,
            "authored trait source was not serialized")
        T.equal(payload.semanticCognition.c, 1,
            "semantic cognition did not use the compact persistence codec")
        local serializedCognition = PNC.ConvoEngine.CognitionProjection.Normalize(
            payload.semanticCognition, record.id)
        T.truthy(serializedCognition.facts["SEEN|npc_sarah"],
            "semantic cognition was not serialized")
        T.equal(payload.semanticActionPlan.planID, "plan:npc_kahlua",
            "semantic action plan was not serialized")
        T.equal(payload.semanticActionPlan.steps[1].assignment.x, 4,
            "semantic action assignment was not serialized")
        T.equal(payload.campState, nil,
            "camp resource cache was serialized into the NPC record")

        local restored = PNC.Persistence.DeserializeRecord(payload, record.id)
        T.truthy(restored, "deserialization failed without next()")
        T.truthy(restored.progression.skillLevelDeltas.Strength == 3, "deserialized skill delta changed")
        T.truthy(restored.health.body.wounds.ForeArm_L.type == "bite", "body wound did not round trip")
        T.truthy(restored.health.body.infection.sourcePart == "ForeArm_L", "infection did not round trip")
        T.truthy(restored.health.body.infection.progress == 0.5, "infection progress did not round trip")
        T.truthy(restored.health.body.infection.stage == "nauseous", "infection stage did not round trip")
        T.truthy(restored.health.body.infection.temperatureC == 37.4, "infection fever did not round trip")
        T.truthy(restored.health.body.parts.ForeArm_L.current == 76, "body-part health did not round trip")
        T.truthy(restored.health.body.lastBleedAt == 0, "wall clock bleed timestamp was persisted")
        T.truthy(restored.equipmentSpawnMode == "ranged", "equipment spawn override did not round trip")
        T.truthy(restored.equipmentPoolID == "Default", "equipment pool did not round trip")
        T.truthy(restored.runtime.startupBodyHint.instanceID == "9191",
            "startup body instance hint did not round trip")
        T.truthy(restored.runtime.startupBodyHint.lease == "lease-persisted",
            "startup body lease hint did not round trip")
        T.truthy(restored.runtime.startupBodyHint.populationId == "7319",
            "startup body population hint did not round trip")
        T.truthy(restored.generation.generationId == "POP_GROUP_0000042",
            "population provenance did not round trip")
        T.truthy(restored.vanillaTraits.highthirst == true,
            "vanilla physiological trait did not round trip")
        T.truthy(restored.vanillaTraits.overweight == true,
            "vanilla weight trait did not round trip")
        T.truthy(restored.vanillaTraitsAuthored == true,
            "authored trait source did not round trip")
        local restoredCognition = PNC.ConvoEngine.CognitionProjection.Normalize(
            restored.semanticCognition, restored.id)
        T.truthy(restoredCognition.facts["SEEN|npc_sarah"],
            "semantic cognition did not round trip")
        T.equal(restored.semanticActionPlan.planID, "plan:npc_kahlua",
            "semantic action plan did not round trip")
        T.equal(restored.semanticActionPlan.npcID, restored.id,
            "semantic action plan NPC identity changed during restore")
        T.equal(restored.orderSpec, nil,
            "stale facility order was not repaired during deserialization")
        T.equal(restored.persistenceRepairVersions.facility_activity_runtime, 2,
            "facility repair revision was not recorded after deserialization")
        T.equal(restored.campState, nil,
            "legacy camp resource cache was restored into the NPC record")

        local repairedPayload = PNC.Persistence.SerializeRecord(restored)
        T.equal(repairedPayload.repairVersions.facility_activity_runtime, 2,
            "facility repair revision was not persisted")
        T.equal(repairedPayload.orderSpec, nil,
            "facility activity order was not excluded from durable persistence")

        local legacyPayload = deepCopy(payload)
        legacyPayload.orderSpec = {
            kind = "facility_activity",
            capability = "survival.eat.inventory",
            activityItemFullType = "Base.Chips",
        }
        legacyPayload.repairVersions = { facility_activity_runtime = 1 }
        local legacyRestored = PNC.Persistence.DeserializeRecord(
            legacyPayload, record.id
        )
        T.equal(legacyRestored.orderSpec, nil,
            "revision 2 did not clean a revision 1 facility breadcrumb")
        T.equal(legacyRestored.persistenceRepairVersions.facility_activity_runtime, 2,
            "revision 2 did not supersede the old facility repair")

        record.generation = {
            source = "starting_companion_trait",
            traitID = "PNC_HasBrother",
            relationshipKind = "brother",
            relationshipSince = "before_outbreak",
            playerCharacterUUID = "char_starting_player",
        }
        local startingPayload = PNC.Persistence.SerializeRecord(record)
        T.equal(startingPayload.generation.source, "starting_companion_trait",
            "starting companion source was serialized")
        T.equal(startingPayload.generation.traitID, "PNC_HasBrother",
            "starting companion trait was serialized")
        T.equal(startingPayload.generation.playerCharacterUUID,
            "char_starting_player", "starting companion owner was serialized")
        local startingRestored = PNC.Persistence.DeserializeRecord(
            startingPayload, record.id
        )
        T.equal(startingRestored.generation.relationshipKind, "brother",
            "starting companion relationship was restored")
        T.equal(startingRestored.generation.relationshipSince, "before_outbreak",
            "starting companion relationship age was restored")
        T.equal(startingRestored.generation.playerCharacterUUID,
            "char_starting_player", "starting companion owner was restored")

        local ownedFollower = deepCopy(record)
        ownedFollower.id = "npc_owned_follower"
        ownedFollower.recruited = true
        ownedFollower.ownerUsername = "Psychopatz"
        ownedFollower.ownerCharacterUUID = "char_owner_uuid"
        ownedFollower.orderSpec = {
            kind = "follow",
            ownerUsername = "Psychopatz",
            ownerOnlineID = 55,
            ownerCharacterUUID = "char_owner_uuid",
        }
        local ownedFollowerPayload = PNC.Persistence.SerializeRecord(ownedFollower)
        T.equal(ownedFollowerPayload.progression.recruited, true,
            "recruited ownership was not persisted in progression")
        T.equal(ownedFollowerPayload.ownerCharacterUUID, "char_owner_uuid",
            "companion character ownership was not serialized")
        T.equal(ownedFollowerPayload.orderSpec.ownerCharacterUUID, "char_owner_uuid",
            "follow order character ownership was not serialized")
        T.equal(ownedFollowerPayload.orderSpec.ownerOnlineID, nil,
            "session-scoped owner online id leaked into durable follow order")
        local ownedFollowerRestored = PNC.Persistence.DeserializeRecord(
            ownedFollowerPayload,
            ownedFollower.id
        )
        T.equal(ownedFollowerRestored.ownerCharacterUUID, "char_owner_uuid",
            "companion character ownership did not survive reload")
        T.equal(ownedFollowerRestored.recruited, true,
            "recruited ownership did not survive reload")
        T.equal(ownedFollowerRestored.orderSpec.ownerCharacterUUID, "char_owner_uuid",
            "follow order character ownership did not survive reload")

        next = originalNext
    end)

    T.test("lightweight_persistence_authority", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function makeEnv()
            for name, _ in pairs(package.loaded) do
                if string.sub(name, 1, 4) == "PNC/"
                    or string.sub(name, 1, 15) == "PsychopatzCore/"
                    or name == "PsychopatzCore"
                then
                    package.loaded[name] = nil
                end
            end
            PNC = {}
            PsychopatzCore = {}
            PSYCHOPATZ_PROFILER_MODE = nil

            local stores = {}
            local events = {}
            local nowMs = 10000
            local globalSaveCalls = 0
            local warnings = {}
            local squares = {}

            local function makeList(items)
                return {
                    size = function() return #items end,
                    get = function(_, i) return items[i + 1] end,
                    add = function(_, v) items[#items + 1] = v end,
                }
            end

            local function makeItem(fullType)
                local md = {}
                local cond = 10
                return {
                    getFullType = function() return tostring(fullType or "Base.Hammer") end,
                    getType = function()
                        local dot = string.find(tostring(fullType or ""), ".", 1, true)
                        return dot and string.sub(fullType, dot + 1) or tostring(fullType)
                    end,
                    getModData = function() return md end,
                    getCondition = function() return cond end,
                    getConditionMax = function() return 10 end,
                    setCondition = function(_, v) cond = tonumber(v) or cond end,
                    getWeight = function() return 1.0 end,
                    getActualWeight = function() return 1.0 end,
                    getDisplayName = function() return tostring(fullType) end,
                    IsClothing = function() return false end,
                    IsWeapon = function() return false end,
                    IsInventoryContainer = function() return false end,
                    isFavourite = function() return false end,
                    setFavorite = function() end,
                    getBodyLocation = function() return nil end,
                    getAttachmentType = function() return nil end,
                    getAmmoType = function() return nil end,
                    getCurrentAmmoCount = function() return 0 end,
                    getMaxAmmo = function() return 0 end,
                    getVisual = function() return nil end,
                    setName = function() end,
                }
            end

            local function makeInv()
                local items = {}
                return {
                    getItems = function() return makeList(items) end,
                    clear = function() items = {} end,
                    AddItem = function(_, ft) local it = makeItem(ft); items[#items + 1] = it; return it end,
                    Remove = function(_, t)
                        for i = #items, 1, -1 do if items[i] == t then table.remove(items, i) end end
                    end,
                    FindAndReturn = function(_, ft)
                        for i = 1, #items do if items[i]:getFullType() == ft then return items[i] end end
                        return nil
                    end,
                }
            end

            local function getSquare(x, y, z)
                local sx, sy, sz = math.floor(x or 0), math.floor(y or 0), math.floor(z or 0)
                local key = sx .. ":" .. sy .. ":" .. sz
                if not squares[key] then
                    squares[key] = {
                        getX = function() return sx end,
                        getY = function() return sy end,
                        getZ = function() return sz end,
                        isFree = function() return true end,
                        isSolidTrans = function() return false end,
                        isSolid = function() return false end,
                        HasStairs = function() return false end,
                        getObjects = function() return makeList({}) end,
                        getMovingObjects = function() return makeList({}) end,
                        getDeadBodys = function() return makeList({}) end,
                        TreatAsSolidFloor = function() return true end,
                    }
                end
                return squares[key]
            end

            local playerModData = {}
            local player = {
                __class = "IsoPlayer",
                getUsername = function() return "TestOwner" end,
                getDisplayName = function() return "TestOwner" end,
                getOnlineID = function() return 1 end,
                getX = function() return 100 end,
                getY = function() return 100 end,
                getZ = function() return 0 end,
                getAccessLevel = function() return "admin" end,
                isDead = function() return false end,
                isSneaking = function() return false end,
                isRunning = function() return false end,
                isSprinting = function() return false end,
                isAiming = function() return false end,
                getModData = function() return playerModData end,
                getCurrentSquare = function() return getSquare(100, 100, 0) end,
                getInventory = function() return makeInv() end,
            }

            local function installGlobals(savedStores)
                stores = savedStores or {}
                events = {}
                Events = setmetatable({}, {
                    __index = function(tbl, key)
                        local list = {}
                        events[key] = list
                        tbl[key] = {
                            Add = function(fn) list[#list + 1] = fn end,
                            Remove = function(fn)
                                for i = #list, 1, -1 do if list[i] == fn then table.remove(list, i) end end
                            end,
                        }
                        return tbl[key]
                    end,
                })
                ModData = {
                    get = function(k) return stores[k] end,
                    getOrCreate = function(k) stores[k] = stores[k] or {}; return stores[k] end,
                    remove = function(k) stores[k] = nil end,
                    getTableNames = function()
                        local out = {}
                        for k, _ in pairs(stores) do out[#out + 1] = k end
                        table.sort(out, function(a, b) return a < b end)
                        return out
                    end,
                    transmit = function() end,
                }
                GlobalModData = {
                    save = function() globalSaveCalls = globalSaveCalls + 1 end,
                }
                do
                    local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
                    local MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
                    local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
                    local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
                    stores.__memoryBackend = stores.__memoryBackend or MemoryBackend.new()
                    StoreManager.reset()
                    WorldAnchor._activeUuid = nil
                    WorldAnchor._clientUuid = nil
                    Backend.setOverride(stores.__memoryBackend)
                end
                SandboxVars = { ProjectHoomans = {} }
                isServer = function() return true end
                isClient = function() return false end
                getTimeInMillis = function() return nowMs end
                getTimestampMs = function() return nowMs end
                getText = function(k) return k end
                ZombRand = function(a, b) if b then return a end return 0 end
                getGameTime = function()
                    return {
                        getWorldAgeHours = function() return 50 + (nowMs / 3600000) end,
                        getServerTimeMills = function() return nowMs end,
                        getYear = function() return 1993 end,
                        getMonth = function() return 7 end,
                        getDay = function() return 9 end,
                        getHour = function() return 12 end,
                        getMinutes = function() return 0 end,
                        getTimeOfDay = function() return 12.0 end,
                        getDawn = function() return 6 end,
                        getDusk = function() return 20 end,
                    }
                end
                getCore = function() return { getOptionFontSize = function() return 1 end } end
                instanceItem = function(ft) return makeItem(ft) end
                InventoryItemFactory = { CreateItem = function(ft) return makeItem(ft) end }
                instanceof = function(o, c) return type(o) == "table" and o.__class == c end
                getCell = function()
                    return {
                        getZombieList = function() return makeList({}) end,
                        getGridSquare = function(_, x, y, z) return getSquare(x, y, z) end,
                    }
                end
                getWorld = function() return { getCell = getCell } end
                addZombiesInOutfit = function() return makeList({}) end
                getOnlinePlayers = function() return makeList({ player }) end
                getNumActivePlayers = function() return 1 end
                getSpecificPlayer = function() return nil end
                getPlayer = function() return player end
                sendServerCommand = function() end
                triggerEvent = function() end
                getFileReader = nil
                getFileWriter = nil
            end

            local function resetModuleCache()
                for name, _ in pairs(package.loaded) do
                    if string.sub(name, 1, 4) == "PNC/"
                        or string.sub(name, 1, 15) == "PsychopatzCore/"
                        or name == "PsychopatzCore"
                    then
                        package.loaded[name] = nil
                    end
                end
                PNC = {}
                PsychopatzCore = {}
            end

            return {
                installGlobals = installGlobals,
                resetModuleCache = resetModuleCache,
                now = function() return nowMs end,
                advanceMs = function(dt) nowMs = nowMs + dt end,
                getEvents = function() return events end,
                getStores = function() return stores end,
                getPlayer = function() return player end,
                getGlobalSaveCalls = function() return globalSaveCalls end,
                resetGlobalSaveCalls = function() globalSaveCalls = 0 end,
                recordWarning = function(msg) warnings[#warnings + 1] = tostring(msg) end,
                getWarnings = function() return warnings end,
                clearWarnings = function() warnings = {} end,
            }
        end

        local function countMap(tbl)
            local c = 0
            for _ in pairs(tbl or {}) do c = c + 1 end
            return c
        end

        local env = makeEnv()
        env.installGlobals(nil)

        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.Initialize()
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local actorReg = Actors.DefaultRegistry

        local CORE_APPEARANCE = {
            policySchemaVersion = 1,
            policy = { mode = "generated" },
            resolved = { female = false, skinTexture = "MaleBody01", hairModel = "Short" },
            contract = { source = "core_actor", immutable = true },
        }

        -- 1. Create clean new-save Core actors with canonical Core appearance envelopes.
        for i = 1, 20 do
            local near = i <= 4
            assert(actorReg:Create({
                actorId = "core:l2:" .. tostring(i),
                identitySeed = "l2_seed_" .. tostring(i),
                archetypeID = "core.survivor",
                appearance = CORE_APPEARANCE,
                providerLease = {
                    provider = "ProjectHoomans",
                    owner = "ProjectHoomans:l2",
                    state = "abstract",
                },
                world = { position = { x = near and (105 + i) or (4000 + i * 20), y = near and 100 or 4000, z = 0 } },
                extensions = {
                    ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_l2", role = "member" },
                },
            }))
        end

        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"

        local origWarn = PNC.Core.LogWarn
        PNC.Core.LogWarn = function(msg)
            env.recordWarning(msg)
            return origWarn(msg)
        end

        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end
        PNC.Persistence.CoreProvider.SyncAllPromotedCoreActors(PsychopatzCore)

        T.equal(countMap(PNC.Registry.DirtyByID), 0, "clean new save must have 0 dirty NPC records")
        local nilWarnFound = false
        for _, w in ipairs(env.getWarnings()) do
            if string.find(w, "produced no payload", 1, true) then nilWarnFound = true end
        end
        T.equal(nilWarnFound, false, "clean new save must emit zero legacy nil-payload warnings")
        T.equal(env.getGlobalSaveCalls(), 0, "startup must not call GlobalModData.save")

        -- 2. Explicit terminal outcome classification (Core-backed & Core-appearance mismatch) with zero retries.
        local initialAppearanceSchema = assert(actorReg:Get("core:l2:1").appearance
            and actorReg:Get("core:l2:1").appearance.policySchemaVersion)
        local initialPolicyHash = assert(actorReg:Get("core:l2:1").appearance.contract
            and actorReg:Get("core:l2:1").appearance.contract.policyHash)

        local coreActorRec = assert(PNC.Persistence.CoreProvider.PromoteCoreActor("core:l2:1", PsychopatzCore))
        local serPayload, serOutcome, serReason = PNC.Persistence.SerializeRecord(coreActorRec)
        T.equal(serPayload, nil, "Core-backed record must not serialize to legacy payload")
        T.equal(serOutcome, "TERMINAL_OR_NOT_APPLICABLE", "Core-backed record outcome must be terminal")
        T.equal(serReason, "owned_by_core_extension", "Core-backed terminal reason")

        local legacyBadApp = {
            id = "legacy_bad_app",
            name = "Bad App",
            tacticalClass = "neutral",
            persist = true,
            alive = true,
            x = 100,
            y = 100,
            z = 0,
            appearance = CORE_APPEARANCE,
            runtime = {},
        }
        local badAppPayload, badAppOutcome, badAppReason = PNC.Persistence.SerializeRecord(legacyBadApp)
        T.equal(badAppPayload, nil, "Core-appearance record must not down-convert")
        T.equal(badAppOutcome, "TERMINAL_OR_NOT_APPLICABLE", "Core-appearance mismatch outcome must be terminal")
        T.equal(badAppReason, "core_appearance_authority_mismatch", "Core-appearance mismatch reason")

        PNC.Registry.Data["legacy_bad_app"] = legacyBadApp
        PNC.Registry.MarkDirty(legacyBadApp, "test_bad_app")
        local termBefore = PNC.Registry.PersistenceMetrics.terminal
        local flushedBad, summaryBad = PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        T.equal(flushedBad, 0, "terminal bad-app record must not count as written")
        T.equal(summaryBad.terminal, 1, "summary must classify terminal outcome")
        T.equal(PNC.Registry.DirtyByID["legacy_bad_app"], nil, "terminal mismatch must clear DirtyByID on attempt 1")
        T.equal(PNC.Registry.PersistenceMetrics.terminal, termBefore + 1, "terminal metric incremented")
        PNC.Registry.Data["legacy_bad_app"] = nil

        -- 3. Retryable failure injection (legacy throw & Core commit conflict): exponential backoff & recovery.
        local transientRec = {
            id = "legacy_transient",
            name = "Transient",
            tacticalClass = "neutral",
            persist = true,
            alive = true,
            x = 100,
            y = 100,
            z = 0,
            health = { current = 100, max = 100, state = "normal" },
            runtime = {},
        }
        PNC.Registry.AddRecord(transientRec)
        local flushedInit = PNC.Registry.FlushDirty({ mode = "drain", now = env.now() })
        T.equal(flushedInit, 1, "initial legacy record flushed")

        local origSerialize = PNC.Persistence.SerializeRecord
        local injectLegacyFail = true
        PNC.Persistence.SerializeRecord = function(rec)
            if rec and rec.id == "legacy_transient" and injectLegacyFail then
                error("transient_io_failure")
            end
            return origSerialize(rec)
        end

        PNC.Registry.MarkDirty(transientRec, "test_retry")
        local r1, s1 = PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        T.equal(r1, 0, "failed write not counted as flushed")
        T.equal(s1.retryable, 1, "failed write classified RETRYABLE_FAILURE")
        T.truthy(PNC.Registry.DirtyByID["legacy_transient"], "retryable failure stays dirty")
        local retry1 = PNC.Registry.RetryState["legacy_transient"]
        T.truthy(retry1 and retry1.attempts == 1 and retry1.nextRetryAt == env.now() + 1000, "first backoff = 1000ms")

        -- Before backoff expires -> deferred, not retried.
        env.advanceMs(500)
        local rSkip, sSkip = PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        T.equal(rSkip, 0)
        T.equal(sSkip.deferred, 1, "pump respects retry backoff window")
        T.equal(retry1.attempts, 1, "attempts unchanged while inside backoff")

        -- Second failure doubles backoff to 2000ms.
        env.advanceMs(500)
        PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        local retry2 = PNC.Registry.RetryState["legacy_transient"]
        T.equal(retry2.attempts, 2, "second attempt recorded")
        T.equal(retry2.nextRetryAt, env.now() + 2000, "second backoff = 2000ms")

        -- Clear fault & advance past backoff -> recovers cleanly.
        injectLegacyFail = false
        env.advanceMs(2000)
        local rRec, sRec = PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        T.equal(rRec, 1, "recovered after fault cleared")
        T.equal(sRec.written, 1)
        T.equal(PNC.Registry.DirtyByID["legacy_transient"], nil, "dirty cleared after recovery")
        T.equal(PNC.Registry.RetryState["legacy_transient"], nil, "retry state cleared after recovery")

        -- 4. Bounded retry exhaustion quarantines instead of spinning forever, and resets on fresh mutation.
        injectLegacyFail = true
        PNC.Registry.MarkDirty(transientRec, "test_exhaust")
        for attempt = 1, 5 do
            env.advanceMs(35000)
            PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        end
        T.equal(PNC.Registry.DirtyByID["legacy_transient"], nil, "quarantined from DirtyByID after max attempts")
        T.truthy(PNC.Registry.RetryState["legacy_transient"] and PNC.Registry.RetryState["legacy_transient"].exhausted == true,
            "marked exhausted after 5 attempts")
        local retryMetricBefore = PNC.Registry.PersistenceMetrics.retryable
        PNC.Registry.FlushDirty({ mode = "pump", now = env.now() + 60000 })
        T.equal(PNC.Registry.PersistenceMetrics.retryable, retryMetricBefore, "quarantined record stops retrying")

        -- Fresh mutation clears exhaustion and succeeds once fault clears.
        injectLegacyFail = false
        PNC.Registry.MarkDirty(transientRec, "test_recovery_after_exhaust")
        T.equal(PNC.Registry.RetryState["legacy_transient"], nil, "fresh mutation clears previous exhaustion")
        T.equal(PNC.Registry.FlushDirty({ mode = "pump", now = env.now() }), 1, "fresh mutation recovers after quarantine")
        PNC.Persistence.SerializeRecord = origSerialize
        PNC.Registry.RemoveRecord("legacy_transient")

        -- Core-backed SyncPromotedCoreActorToCore retryable failure test:
        local origRegCommit = actorReg.Commit
        local failCoreCommit = true
        actorReg.Commit = function(self, id, patch, expectedRev)
            if failCoreCommit and id == "core:l2:1" then
                return nil, "revision_conflict"
            end
            return origRegCommit(self, id, patch, expectedRev)
        end
        coreActorRec.x = 123
        PNC.Registry.MarkDirty(coreActorRec, "position")
        local cFail, cSum = PNC.Registry.FlushDirty({ mode = "pump", now = env.now() })
        T.equal(cFail, 0, "Core commit conflict not counted as written")
        T.equal(cSum.retryable, 1, "Core commit conflict classified RETRYABLE_FAILURE")
        T.truthy(PNC.Registry.DirtyByID["core:l2:1"], "Core retryable failure retains dirty mark")
        failCoreCommit = false
        env.advanceMs(5000)
        local cOk = PNC.Registry.FlushDirty({ mode = "pump", now = env.now(), ignoreBackoff = true })
        T.equal(cOk, 1, "Core-backed record recovers after conflict clears")
        actorReg.Commit = origRegCommit

        -- 5. Coalescing PersistenceCoordinator.Commit vs Pump vs OnSave.
        local knowSaveCalls = 0
        local origKnowSave = PNC.NPCKnowledge.Save
        PNC.NPCKnowledge.Save = function(flushGlobal)
            T.equal(flushGlobal, false, "Coordinator must never request global ModData save inside domain Save")
            knowSaveCalls = knowSaveCalls + 1
            return origKnowSave(flushGlobal)
        end
        local flushCalls = 0
        local origFlush = PNC.Registry.FlushDirty
        PNC.Registry.FlushDirty = function(opts)
            flushCalls = flushCalls + 1
            return origFlush(opts)
        end
        local runtimeStore = PsychopatzCore.Actors.RuntimeStore
        local coreStoreSaves = 0
        local origStoreSave = runtimeStore.Save
        runtimeStore.Save = function(...)
            coreStoreSaves = coreStoreSaves + 1
            return origStoreSave(...)
        end

        env.resetGlobalSaveCalls()
        local commitsBefore = PNC.PersistenceCoordinator.Metrics.logicalCommits
        for i = 1, 15 do
            PNC.NPCKnowledge.RecordGiftPreferences(
                "char_l2_tester",
                "core:l2:1",
                { ["Base.TinCan"] = (i % 2 == 0) and "like" or "dislike" },
                "gift_reaction",
                "gift_l2_" .. tostring(i),
                500 + i
            )
            local ok, status = PNC.PersistenceCoordinator.Commit("knowledge_disclosure")
            T.truthy(ok, status)
            T.equal(status, "queued", "ordinary gameplay Commit must enqueue instead of synchronous flush")
        end

        T.equal(PNC.PersistenceCoordinator.Metrics.logicalCommits, commitsBefore + 15, "counted all 15 logical commits")
        T.equal(knowSaveCalls, 0, "15 rapid commits executed 0 synchronous NPCKnowledge.Save writes")
        T.equal(flushCalls, 0, "15 rapid commits executed 0 synchronous Registry.FlushDirty calls")
        T.equal(coreStoreSaves, 0, "15 rapid commits executed 0 RuntimeStore.Save calls")
        T.equal(env.getGlobalSaveCalls(), 0, "15 rapid commits executed 0 GlobalModData.save calls")

        -- Bounded Pump coalesces all 15 commits into 1 domain Save with 0 GlobalModData.save / RuntimeStore.Save.
        -- With maxDomains=1 per pump, pump 1 drains identity and pump 2 drains knowledge.
        env.advanceMs(3000)
        local pumped, pumpReason = PNC.PersistenceCoordinator.Pump(env.now())
        T.truthy(pumped, pumpReason)
        if knowSaveCalls == 0 then
            env.advanceMs(3000)
            local pumped2, pumpReason2 = PNC.PersistenceCoordinator.Pump(env.now())
            T.truthy(pumped2, pumpReason2)
        end
        T.equal(knowSaveCalls, 1, "15 rapid knowledge commits coalesced into 1 NPCKnowledge.Save write")
        T.equal(coreStoreSaves, 0, "background Pump did not rewrite full Core RuntimeStore")
        T.equal(env.getGlobalSaveCalls(), 0, "background Pump did not call GlobalModData.save")

        -- 6. Bounded physical checkpoint sampler (12 moved promoted actors; max 8 per pass; unrelated commit = 0 scans).
        for i = 5, 16 do
            assert(actorReg:Create({
                actorId = "core:ckpt:" .. tostring(i),
                identitySeed = "ckpt_" .. tostring(i),
                archetypeID = "core.survivor",
                appearance = CORE_APPEARANCE,
                providerLease = {
                    provider = "ProjectHoomans",
                    owner = "ProjectHoomans:l2",
                    state = "abstract",
                },
                world = { position = { x = 500 + i * 2, y = 500, z = 0 } },
                extensions = {
                    ["PsychopatzCore.SurvivorWorld"] = { factionID = "fac_l2", role = "member" },
                },
            }))
            assert(PNC.Persistence.CoreProvider.PromoteCoreActor("core:ckpt:" .. tostring(i), PsychopatzCore))
        end
        PNC.Registry.FlushDirty({ mode = "drain", now = env.now(), ignoreBackoff = true })
        T.equal(countMap(PNC.Registry.DirtyByID), 0, "all promoted checkpoint test actors flushed cleanly")

        for i = 5, 16 do
            local rec = assert(PNC.Registry.Get("core:ckpt:" .. tostring(i)))
            rec.x = (tonumber(rec.x) or 0) + 17
            rec.stamina = { current = 42, max = 100 }
        end

        local scansBeforeUnrelated = PNC.Registry.PersistenceMetrics.checkpointScans
        PNC.NPCKnowledge.RecordGiftPreferences(
            "char_l2_tester", "core:l2:1", { ["Base.WaterBottle"] = "like" }, "gift_reaction", "unrelated_1", 600
        )
        PNC.PersistenceCoordinator.Commit("unrelated_knowledge")
        T.equal(countMap(PNC.Registry.DirtyByID), 0, "unrelated logical commit must NOT scan all promoted actors")
        T.equal(PNC.Registry.PersistenceMetrics.checkpointScans, scansBeforeUnrelated, "no checkpoint scan on unrelated Commit")

        env.advanceMs(6000)
        local marked1, scanned1 = PNC.Registry.PumpPhysicalCheckpoints(env.now())
        T.equal(scanned1, 8, "first checkpoint pass bounded to PERSISTENCE_CHECKPOINT_MAX_RECORDS=8")
        T.truthy(marked1 >= 1 and marked1 <= 8, "first checkpoint pass only dirtied sampled changed actors")

        env.advanceMs(6000)
        local marked2, scanned2 = PNC.Registry.PumpPhysicalCheckpoints(env.now())
        T.equal(scanned2, 8, "second checkpoint pass bounded to 8")
        T.truthy(marked1 + marked2 >= 12, "round-robin checkpoint passes catch all 12 moved promoted actors")

        -- 7. Full save/reload round-trip with durability proof (HP, stamina, pos, inventory, Core appearance, knowledge).
        local mutRec = assert(PNC.Registry.Get("core:l2:1"))
        mutRec.x = 3456
        mutRec.y = 2345
        mutRec.health.current = 61
        mutRec.stamina = { current = 42, max = 100 }
        PNC.Inventory.AddItems(mutRec, { { type = "Base.Hammer", count = 1 } }, "root", "l2_save_test")
        PNC.Registry.MarkDirty(mutRec, "l2_roundtrip_edit")

        env.resetGlobalSaveCalls()
        local flushBefore = tonumber(PNC.PersistenceCoordinator.Metrics.globalSaveCalls) or 0
        for _, fn in ipairs(env.getEvents().OnSave or {}) do fn() end
        T.equal((tonumber(PNC.PersistenceCoordinator.Metrics.globalSaveCalls) or 0) - flushBefore, 1,
            "world save triggers exactly one Storage.FlushAll")
        T.equal(countMap(PNC.Registry.DirtyByID), 0, "world save drains all DirtyByID records")

        -- Boot completely fresh state from saved stores.
        local savedStores = env.getStores()
        env.resetModuleCache()
        env.installGlobals(savedStores)
        env.advanceMs(5000)

        local Bootstrap2 = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap2.Initialize()
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors2 = require "PsychopatzCore/Actors/PsychopatzActors"
        local reg2 = Actors2.DefaultRegistry

        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"
        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end

        local reloaded = assert(PNC.Registry.Get("core:l2:1")
            or PNC.Persistence.CoreProvider.PromoteCoreActor("core:l2:1", PsychopatzCore))
        T.equal(reloaded.x, 3456, "reloaded X preserved")
        T.equal(reloaded.y, 2345, "reloaded Y preserved")
        T.equal(reloaded.health.current, 61, "reloaded HP preserved")
        T.equal(reloaded.stamina and reloaded.stamina.current, 42, "reloaded stamina preserved")
        local canonical2 = assert(reg2:Get("core:l2:1"))
        T.equal(canonical2.appearance and canonical2.appearance.policySchemaVersion, initialAppearanceSchema,
            "Core appearance envelope preserved untouched across save/reload")
        T.equal(canonical2.appearance and canonical2.appearance.contract
            and canonical2.appearance.contract.policyHash, initialPolicyHash,
            "Core appearance policyHash preserved untouched across save/reload")
        local foundHammer = false
        for _, item in pairs(reloaded.inventory and reloaded.inventory.items or {}) do
            if item.type == "Base.Hammer" then foundHammer = true end
        end
        T.truthy(foundHammer, "reloaded Core-compacted inventory preserved Base.Hammer")

        local knowNote = assert(PNC.NPCKnowledge.GetGiftPreference("char_l2_tester", "core:l2:1", "Base.WaterBottle"))
        T.equal(knowNote.disposition, "like", "reloaded queued+pumped NPCKnowledge preserved")
        T.equal(countMap(PNC.Registry.DirtyByID), 0, "reloaded save leaves 0 dirty records")

        -- A recruited API spawn must use the same canonical actor before and after save.
        local recruited = assert(PNC.API.Spawn({
            id = "authority_recruit", name = "Authority Recruit",
            x = 100, y = 101, z = 0, tacticalClass = "neutral",
            equipment = { worn = { Shirt = "Base.Shirt_FormalWhite" } },
        }))
        local recruitedID = assert(recruited.coreActorID)
        local function rosterContains(id)
            local snapshot = PNC.ColonyManagement.BuildSnapshot(env.getPlayer(), { sections = { "roster" } })
            for _, person in ipairs(snapshot.people or {}) do
                if person.id == id then return true end
            end
            return false
        end
        assert(PNC.API.SetOrder(recruited.id, {
            kind = "follow", ownerUsername = env.getPlayer():getUsername(),
        }))
        T.equal(rosterContains(recruited.id), false, "follow alone grants no membership")

        local recruitedOK, recruitedReason, membership =
            PNC.Recruitment.Try(env.getPlayer(), { npcID = recruited.id })
        assert(recruitedOK, recruitedReason)
        T.equal(recruited.orderSpec.kind, "follow", "recruitment installs the normal follow order")
        T.truthy(recruited.ownerUsername, "follow has an owner")

        local function checkRecruitment(record, actor, actorID)
            T.equal(record.coreBacked, true, "API spawn uses Core persistence authority")
            T.equal(record.persistenceAuthority, "core_extension")
            T.equal(record.coreActorID, actorID or recruitedID)
            T.equal(record.affiliation.membershipStatus, "member")
            T.equal(record.affiliation.factionID, membership.factionID)
            T.equal(record.affiliation.communityID, membership.communityID)
            local affiliation = actor.extensions["PsychopatzCore.SurvivorWorld"]
            T.equal(affiliation and affiliation.factionID, membership.factionID)
            T.equal(affiliation and affiliation.communityID, membership.communityID)
            T.truthy(actor.extensions["ProjectHoomans.ActorExtension"], "Core owns the recruited extension")
        end

        local owner = recruited.ownerUsername
        local ownerCharacter = recruited.ownerCharacterUUID
        checkRecruitment(recruited, assert(reg2:Get(recruitedID)))
        local rp, rr = PNC.Factions.GetPlayerFaction(env.getPlayer())
        assert(rp, rr)
        local communities = PNC.Communities.GetForFaction(rp.id)
        assert(communities[1], "player faction has no community")
        T.equal(communities[1].memberIDs[recruited.id], true, "community member index")
        T.equal(rosterContains(recruited.id), true, "canonical community members appear in Colonists")
        local storageKey = PNC.Registry.Internal.StorageKeyForID(recruited.id)
        T.equal(env.getStores()[storageKey], nil, "Core-backed spawn wrote no legacy NPC payload")

        local failedRecord = assert(PNC.API.Spawn({
            id = "authority_recruit_failure", x = 100, y = 103, z = 0,
        }))
        local commitActor = reg2.Commit
        reg2.Commit = function(self, id, patch, rev)
            if id == failedRecord.coreActorID and patch.extensions
                and patch.extensions["ProjectHoomans.ActorExtension"]
                and patch.extensions["ProjectHoomans.ActorExtension"].recruited
            then
                return nil, "injected_commit_failure"
            end
            return commitActor(self, id, patch, rev)
        end
        local failed, failure = PNC.Recruitment.Assign(env.getPlayer(), failedRecord)
        reg2.Commit = commitActor
        T.equal(failed, false, "Core failure rejects recruitment")
        T.equal(failure, "injected_commit_failure")
        T.equal(failedRecord.recruited, false)
        T.falsy(failedRecord.orderSpec.kind == "follow", "failed recruit never follows")
        T.equal(failedRecord.affiliation.factionID, nil)
        T.equal(failedRecord.affiliation.communityID, nil)
        T.equal(rosterContains(failedRecord.id), false, "rollback removes both membership indexes")

        local rollbackCommunity = PNC.Communities.RemoveNPC
        PNC.Communities.RemoveNPC = function() return false, "injected_rollback_failure" end
        reg2.Commit = function(self, id, patch, rev)
            if id == failedRecord.coreActorID then return nil, "injected_commit_failure" end
            return commitActor(self, id, patch, rev)
        end
        local pendingOK, pendingReason = PNC.Recruitment.Assign(env.getPlayer(), failedRecord)
        PNC.Communities.RemoveNPC = rollbackCommunity
        reg2.Commit = commitActor
        T.equal(pendingOK, false)
        T.equal(pendingReason, "recruitment_rollback_pending")
        T.equal(rosterContains(failedRecord.id), false, "pending rollback is outside the roster")
        T.falsy(failedRecord.orderSpec.kind == "follow")
        local retried, retryReason = PNC.Recruitment.Assign(env.getPlayer(), failedRecord)
        assert(retried, retryReason)
        T.equal(rosterContains(failedRecord.id), true, "retry repairs rollback and recruits")

        local player = env.getPlayer()
        local debugCompanion = assert(PNC.ServerDebugCommandHandler.Spawn(env.getPlayer(), {
            tacticalClass = "colonist", archetypeID = "Mechanic",
            x = 100, y = 104, z = 0,
        }))
        local debugCompanionID = debugCompanion.id
        checkRecruitment(debugCompanion, assert(reg2:Get(debugCompanionID)), debugCompanionID)
        T.equal(rosterContains(debugCompanionID), true, "debug spawn enters the real Colonists roster")

        local starterTraits = PNC.StartingCompanionTraits.IDS
        player.getCharacterTraits = function()
            return { getKnownTraits = function() return { starterTraits.FRIEND, starterTraits.BROTHER } end }
        end
        local sanitizer = require "PNC/Core/Identity/PNC_StartingCompanionSanitizer"
        local authored = assert(sanitizer.SanitizeDefinition({
            displayName = "Riley Reyes",
            identity = { nickname = "Rye", survivor = { forename = "Riley", surname = "Reyes" } },
        }, starterTraits.FRIEND))
        local granted, grantReason = PNC.StartingCompanions.Ensure(
            player, assert(ownerCharacter), 50, { blueprints = { [starterTraits.FRIEND] = authored } }
        )
        assert(granted, grantReason)
        local startingGrants = PNC.PlayerCharacters.GetRegistryRecord(ownerCharacter).startingCompanions.grants
        local starterIDs = {}
        for _, trait in ipairs({ starterTraits.FRIEND, starterTraits.BROTHER }) do
            local id = assert(startingGrants[trait].npcID)
            starterIDs[#starterIDs + 1] = id
            local record = assert(PNC.Registry.Get(id))
            T.equal(record.orderSpec.kind, "follow", "starter joins before publication")
            local actor = assert(reg2:Get(record.coreActorID))
            checkRecruitment(record, actor, id)
            if trait == starterTraits.FRIEND then
                T.equal(actor.identity.survivor.forename, "Riley", "authored starter identity is canonical")
            end
            T.equal(rosterContains(id), true, "each starter is canonically rostered")
        end

        local localRecord = PNC.Types.NewRecord({
            id = "local_persistence_npc", displayName = "Local Persistence",
            x = 100, y = 102, z = 0,
        })
        assert(PNC.Registry.AddRecord(localRecord))
        local localKey = PNC.Registry.Internal.StorageKeyForID(localRecord.id)

        for _, onSave in ipairs(env.getEvents().OnSave or {}) do onSave() end
        local recruitedStores = env.getStores()
        T.truthy(PNC.Persistence.NPCShards.GetCachedRecord(localRecord.id), "local record saves under its ModStorage shard")
        env.resetModuleCache()
        env.installGlobals(recruitedStores)
        require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local reloadedActors = require "PsychopatzCore/Actors/PsychopatzActors"
        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"
        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end
        local recovered = assert(PNC.Registry.Get(recruited.id)
            or PNC.Persistence.CoreProvider.PromoteCoreActor(recruitedID, PsychopatzCore))
        checkRecruitment(recovered, assert(reloadedActors.Get(recruitedID)))
        T.equal(recovered.equipment.worn.Shirt, "Base.Shirt_FormalWhite",
            "recruited companion wears the same shirt after world reload")
        T.equal(recovered.ownerUsername, owner)
        T.equal(recovered.ownerCharacterUUID, ownerCharacter)
        T.equal(recovered.orderSpec.kind, "follow")
        T.equal(rosterContains(recovered.id), true, "reloaded canonical member appears in Colonists")
        local recoveredDebugCompanion = assert(PNC.Registry.Get(debugCompanionID))
        checkRecruitment(recoveredDebugCompanion, assert(reloadedActors.Get(debugCompanionID)), debugCompanionID)
        T.equal(rosterContains(debugCompanionID), true, "debug colonist remains rostered after reload")
        for _, id in ipairs(starterIDs) do
            local record = assert(PNC.Registry.Get(id))
            checkRecruitment(record, assert(reloadedActors.Get(id)), id)
            T.equal(record.orderSpec.kind, "follow")
            T.equal(rosterContains(id), true, "starter remains a colonist after reconnect")
        end
        local loadedLocal = assert(PNC.Registry.Get(localRecord.id))
        local adopted, adoptionReason =
            PNC.Persistence.CoreProvider.EnsureActor(loadedLocal, PsychopatzCore)
        T.falsy(adopted, "persisted local record cannot be adopted into Core")
        T.equal(adoptionReason, "local_record_already_persisted")
        PNC.Registry.MarkDirty(loadedLocal, "test_local_record_update")
        for _, onSave in ipairs(env.getEvents().OnSave or {}) do onSave() end
        T.falsy(PNC.Registry.DirtyByID[localRecord.id], "world save flushes the local update")
        T.falsy(reloadedActors.Get(localRecord.id), "world save does not migrate local records")
        local dismissed, dismissReason = PNC.ColonistDeparture.Depart(recovered, "manual", {
            player = env.getPlayer(),
        })
        assert(dismissed, dismissReason)
        T.equal(rosterContains(recovered.id), false, "dismissed NPC leaves the roster")
        T.equal(recovered.recruited, false)
        T.equal(recovered.ownerUsername, nil)
        T.falsy(recovered.orderSpec.kind == "follow", "dismissal stops following")
        for _, onSave in ipairs(env.getEvents().OnSave or {}) do onSave() end
        local dismissedActor = assert(reloadedActors.Get(recruitedID))
        local roundtrip = assert(PsychopatzCore.ActorPersistence.DecodeActor(
            assert(PsychopatzCore.ActorPersistence.SerializeActor(dismissedActor))
        ))
        local dismissedAffiliation = roundtrip.extensions["PsychopatzCore.SurvivorWorld"] or {}
        T.falsy(dismissedAffiliation.factionID == membership.factionID,
            "departure releases the player's faction")
        T.equal(dismissedAffiliation.communityID, nil)
        local dismissedExtension = roundtrip.extensions["ProjectHoomans.ActorExtension"] or {}
        T.equal(dismissedExtension.recruited, nil)
        T.equal(dismissedExtension.ownerUsername, nil)
        T.equal(env.getStores()[storageKey], nil, "recruit and dismissal never write a legacy payload")

        local dismissedStores = env.getStores()
        env.resetModuleCache()
        env.installGlobals(dismissedStores)
        require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local finalActors = require "PsychopatzCore/Actors/PsychopatzActors"
        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"
        for _, fn in ipairs(env.getEvents().OnInitGlobalModData or {}) do fn() end
        for _, fn in ipairs(env.getEvents().OnServerStarted or {}) do fn() end
        local dismissedRecord = assert(PNC.Registry.Get(recruitedID)
            or PNC.Persistence.CoreProvider.PromoteCoreActor(recruitedID, PsychopatzCore))
        T.equal(dismissedRecord.recruited, false, "dismissal survives a fresh reload")
        T.equal(dismissedRecord.ownerUsername, nil)
        T.equal(dismissedRecord.ownerCharacterUUID, nil)
        T.falsy(dismissedRecord.orderSpec.kind == "follow")
        T.equal(rosterContains(recruitedID), false, "dismissal survives roster reconstruction")
        T.falsy(finalActors.Get(localRecord.id), "restart does not migrate local records")
        T.truthy(PNC.Persistence.NPCShards.GetCachedRecord(localRecord.id), "local record remains owned by local persistence")
    end)

    T.test("lumber_task_recovery", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local order = {
            operation = "LUMBER", status = "TRAVEL_TO_STATION",
            workerId = "worker", lastProgressAt = 1000,
        }

        PNC = {
            WorkTaskProvider = {
                Internal = {
                    NeedsFatigueGate = function() return false end,
                    PhaseFor = function() return "TRAVEL" end,
                },
            },
            WorkDefinitions = {
                STATUS = {
                    CANCELLED = "CANCELLED", COMPLETED = "COMPLETED",
                    FAILED = "FAILED", BLOCKED = "BLOCKED",
                },
            },
            WorkFatigueGate = { Check = function() return true end },
            WorkService = {
                Queries = { Get = function() return order end },
            },
            Registry = { Get = function() return {} end },
            Tasking = {
                Internal = {
                    ApplyMovementRecovery = function(snapshot)
                        snapshot.movement = { active = true, provider = "engine_path" }
                        snapshot.watchable = true
                        return snapshot
                    end,
                },
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider_Lease.lua")
        local Provider = PNC.WorkTaskProvider

        local recovery = Provider.GetRecoveryState({
            sourceRef = "work:lumber", npcId = "worker",
        })
        T.falsy(recovery.watchable,
            "Lumber travel keeps its lease while PathService repaths")
        T.truthy(recovery.movement,
            "Lumber recovery still exposes PathService movement state")

        order.operation = "FARMING"
        recovery = Provider.GetRecoveryState({
            sourceRef = "work:farming", npcId = "worker",
        })
        T.truthy(recovery.watchable,
            "non-Lumber travel keeps the normal Tasking recovery policy")
    end)
end)

return T.finish("persistence_storage.persistence_storage_alpha")
