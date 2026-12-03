-- Consolidated ProjectHoomans domain test suite: persistence_storage/persistence_storage_charlie (6 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("persistence_storage.persistence_storage_charlie", function()
    T.test("survivor_world_save_authority", function()
        -- uses shared kernel T
        PsychopatzCore = nil
        local retiredRootWrites = {}
        local extensionSaves = 0
        local dirtyReasons = {}

        local function extensions()
            return {
                Active = true,
                MarkDirty = function(reason)
                    dirtyReasons[#dirtyReasons + 1] = tostring(reason)
                end,
                Save = function()
                    extensionSaves = extensionSaves + 1
                    return true, "extension_saved"
                end,
            }
        end

        local reset = {
            Read = function() return nil end,
            Check = function() return "empty_state" end,
            Mark = function() end,
            Write = function(key)
                retiredRootWrites[#retiredRootWrites + 1] = key
                return true, "written"
            end,
        }

        -- Faction view commit must delegate once cutover is active.
        PNC = {
            Core = {},
            Factions = {
                Internal = {
                    authority = function() return true end,
                    copy = function(value) return value end,
                    rebuildIndexes = function() end,
                },
                Registry = { revision = 1, byID = {} },
                Loaded = true,
                Dirty = true,
            },
            FactionConstants = {
                REGISTRY_MODDATA_KEY = "PNC_Factions",
                REGISTRY_SCHEMA_VERSION = 6,
                ID_GENERATION_RETRIES = 1,
            },
            FactionTypes = {
                NormalizeFactionRegistry = function(value) return value end,
                AreEqual = function() return true end,
                IsValidFactionID = function() return true end,
            },
            FactionArchetypes = {},
            EntityRef = {},
            ModDataStore = reset,
            SurvivorWorldExtensions = extensions(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Factions/FactionService/PNC_FactionService_WorldView.lua")
        local saved, reason = PNC.Factions.Commit()
        T.truthy(saved, reason)
        T.equal(reason, "extension_saved", "faction save redirect")

        -- Community view commit must delegate too.
        PNC = {
            Core = {},
            Communities = {
                Internal = {
                    authority = function() return true end,
                    copy = function(value) return value end,
                    assignTable = function() end,
                    rebuildDerivedIndexes = function() end,
                    reconcileLeaders = function() end,
                    reconcileNPCReferences = function() end,
                },
                Registry = {
                    revision = 1, byID = {},
                    byFaction = {}, sitesByID = {},
                },
                Loaded = true,
                Dirty = true,
            },
            CommunityConstants = {
                REGISTRY_MODDATA_KEY = "PNC_Communities",
                REGISTRY_SCHEMA_VERSION = 2,
                ID_GENERATION_RETRIES = 1,
            },
            CommunityTypes = {
                NormalizeRegistry = function(value) return value end,
                IsValidCommunityID = function() return true end,
            },
            CommunityMath = {},
            FactionTypes = {},
            ModDataStore = reset,
            SurvivorWorldExtensions = extensions(),
        }
        T.load("ProjectHoomans", "server",
            "PNC/Communities/CommunityService/PNC_CommunityService_WorldView.lua")
        saved, reason = PNC.Communities.Commit()
        T.truthy(saved, reason)
        T.equal(reason, "extension_saved", "community save redirect")

        T.equal(extensionSaves, 2,
            "faction and community view commits must delegate")
        T.equal(#retiredRootWrites, 0,
            "active cutover must never rewrite old generic roots")
        T.equal(dirtyReasons[1], "faction_view_commit",
            "faction view commit reason")
        T.equal(dirtyReasons[2], "community_view_commit",
            "community view commit reason")

        -- A missing cutover must fail closed even in a detached/partial runtime; there
        -- is no supported standalone generic-world writer anymore.
        PNC = {
            Core = {},
            Factions = {
                Internal = {
                    authority = function() return true end,
                    copy = function(value) return value end,
                    rebuildIndexes = function() end,
                },
                Registry = { revision = 1, byID = {} },
                Loaded = true,
                Dirty = true,
            },
            FactionConstants = {
                REGISTRY_MODDATA_KEY = "PNC_Factions",
                REGISTRY_SCHEMA_VERSION = 6,
                ID_GENERATION_RETRIES = 1,
            },
            FactionTypes = {
                NormalizeFactionRegistry = function(value) return value end,
                AreEqual = function() return true end,
                IsValidFactionID = function() return true end,
            },
            FactionArchetypes = {},
            EntityRef = {},
            ModDataStore = reset,
        }
        T.load("ProjectHoomans", "server",
            "PNC/Factions/FactionService/PNC_FactionService_WorldView.lua")
        saved, reason = PNC.Factions.Commit()
        T.falsy(saved,
            "partial runtime must not fall back to retired faction writes")
        T.equal(reason, "survivor_world_cutover_unavailable",
            "missing cutover fails closed")
        T.equal(#retiredRootWrites, 0,
            "fail-closed save still writes no retired generic root")
    end)

    T.test("tasking_recovery", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "")
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local stopped = {}
        local events = {}
        PNC = {
            Core = { Now = function() return now end },
            Tasking = {
                Internal = {},
                Diagnostics = { counters = {} },
                Events = { Emit = function(name, event) events[#events + 1] = {
                    name = name, event = event,
                } end },
                Providers = {},
            },
            TaskRequestDefinitions = {
                NON_INTERRUPTIBLE_PHASE = {
                    ATOMIC_COMMIT = true, COMPLETING = true,
                },
            },
        }

        local Tasking = T.load(ROOT .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery.lua")
        local H = Tasking.Internal
        H.SafeCall = function(_, callback, _, ...)
            local ok, first, second = pcall(callback, ...)
            if not ok then return false, nil, first end
            return true, first, second
        end
        H.StopLease = function(lease, reason)
            stopped[#stopped + 1] = { lease = lease, reason = reason }
            return true, {}
        end

        local healthy = {
            leaseId = "healthy", npcId = "one", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 1000,
        }
        local handled, state = H.RecoverStalledLease(healthy, 2000)
        T.falsy(handled, "fresh work progress should not recover")
        T.equal(state, "HEALTHY", "fresh work progress state")
        T.equal(#stopped, 0, "fresh work progress should not stop the lease")

        local resumed = {
            leaseId = "resumed", npcId = "resumed-npc", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
            choreographyResumeAt = 1000,
        }
        handled, state = H.RecoverStalledLease(resumed, 60000)
        T.falsy(handled, "a restored task should receive a fresh watchdog window")
        T.equal(state, "HEALTHY", "restored task watchdog baseline")

        Tasking.Providers.work = {
            GetRecoveryState = function()
                return { lastProgressAt = 59000, phase = "WORKING" }
            end,
        }
        local providerFresh = {
            leaseId = "provider-fresh", npcId = "provider", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
        }
        handled, state = H.RecoverStalledLease(providerFresh, 60001)
        T.falsy(handled, "provider progress should refresh the watchdog")
        T.equal(state, "HEALTHY", "provider progress state")
        Tasking.Providers.work = nil

        local travel = {
            leaseId = "travel", npcId = "traveler", sourceDomain = "work",
            phase = "TRAVEL", startedAt = 0, lastProgressAt = 0,
        }
        handled, state = H.RecoverStalledLease(travel, 60001)
        T.falsy(handled, "travel remains owned by path recovery")
        T.equal(state, "NOT_APPLICABLE", "travel watchdog boundary")

        local stalled = {
            leaseId = "stalled", npcId = "two", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
        }
        handled, state = H.RecoverStalledLease(stalled, 60001)
        T.truthy(handled, "stalled work should release its lease")
        T.equal(state, "RECOVERED", "stalled work recovery state")
        T.equal(stopped[1].reason, "task_progress_timeout",
            "stall recovery reason")
        T.equal(Tasking.Diagnostics.counters.stallRecoveries, 1,
            "stall recovery diagnostic")

        handled, state = H.RecoverStalledLease(resumed, 61001)
        T.truthy(handled, "a task stalled after restore should still recover")
        T.equal(state, "RECOVERED", "restored task eventual recovery state")
        T.equal(resumed.choreographyResumeAt, 1000,
            "resume baseline should remain until provider reports progress")

        local cleanupFailure = {
            leaseId = "cleanup", npcId = "three", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
        }
        H.StopLease = function() return false, "cleanup_failed" end
        handled, state = H.RecoverStalledLease(cleanupFailure, 60001)
        T.falsy(handled, "failed cleanup should remain bounded")
        T.equal(state, "RECOVERY_PENDING", "failed cleanup retry state")
        handled, state = H.RecoverStalledLease(cleanupFailure, 60002)
        T.falsy(handled, "retry backoff should suppress repeated cleanup")
        T.equal(state, "RECOVERY_BACKOFF", "cleanup retry backoff")
        handled, state = H.RecoverStalledLease(cleanupFailure, 65001)
        T.falsy(handled, "exhausted cleanup should quarantine")
        T.equal(state, "QUARANTINED", "cleanup quarantine state")
        T.equal(Tasking.Diagnostics.counters.stallQuarantines, 1,
            "stall quarantine diagnostic")

        local cancelling = {
            leaseId = "cancelling", npcId = "cancelled", sourceDomain = "work",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
            cancellationRequested = true,
        }
        local stopCount = #stopped
        handled, state = H.RecoverStalledLease(cancelling, 60001)
        T.falsy(handled, "cancellation must outrank stall recovery")
        T.equal(state, "CANCELLING", "cancellation recovery boundary")
        T.equal(#stopped, stopCount, "cancellation must not be rewritten as a timeout")

        Tasking.Providers.NeedFacility = {
            GetRecoveryState = function()
                return { lastProgressAt = 0, phase = "WORKING" }
            end,
        }
        H.StopLease = function(lease, reason)
            stopped[#stopped + 1] = { lease = lease, reason = reason }
            return true, {}
        end
        local needLease = {
            leaseId = "need", npcId = "four", sourceDomain = "NeedFacility",
            phase = "WORKING", startedAt = 0, lastProgressAt = 0,
        }
        handled, state = H.RecoverStalledLease(needLease, 60001)
        T.truthy(handled, "NeedFacility effect stall should release its lease")
        T.equal(state, "RECOVERED", "NeedFacility watchdog state")

        Tasking.Providers.NeedFacility.GetRecoveryState = function()
            return {
                lastProgressAt = 60000,
                phase = "TRAVEL",
                watchable = true,
                timeoutMs = 1000,
                recoveryReason = "path_lane_missing",
            }
        end
        local needTravel = {
            leaseId = "need-travel", npcId = "five", sourceDomain = "NeedFacility",
            phase = "TRAVEL", startedAt = 0, lastProgressAt = 0,
        }
        handled, state = H.RecoverStalledLease(needTravel, 61001)
        T.truthy(handled, "NeedFacility travel stall should use PathService recovery")
        T.equal(state, "RECOVERED", "NeedFacility travel recovery state")
        T.equal(stopped[#stopped].reason, "path_lane_missing",
            "travel recovery did not preserve the provider reason")

        H.StopLease = function() return true, {} end
        handled, state = H.RecoverExecutorFailure(needLease, 70000,
            "task_executor_failed")
        T.truthy(handled, "executor failure should use the common cleanup boundary")
        T.equal(state, "RECOVERED", "executor recovery state")
        T.equal(Tasking.Diagnostics.counters.executorRecoveries, 1,
            "executor recovery diagnostic")

        local entry = T.read(ROOT .. "PNC/Tasking/PNC_Tasking.lua")
        local pump = T.read(ROOT .. "PNC/Tasking/Tasking/PNC_Tasking_Pump.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Pump_Context.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Pump_Reconciliation.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Pump_Evaluation.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Pump_Execution.lua")
        local core = T.read(ROOT .. "PNC/Tasking/Tasking/PNC_Tasking_Core.lua")
        local provider = T.read(ROOT .. "PNC/Tasking/PNC_WorkTaskProvider.lua")
            .. T.read(ROOT .. "PNC/Tasking/PNC_WorkTaskProvider_Context.lua")
            .. T.read(ROOT .. "PNC/Tasking/PNC_WorkTaskProvider_Assignment.lua")
            .. T.read(ROOT .. "PNC/Tasking/PNC_WorkTaskProvider_Lease.lua")
            .. T.read(ROOT .. "PNC/Tasking/PNC_WorkTaskProvider_Execution.lua")
        local commands = T.read(ROOT
            .. "PNC/Production/WorkService/PNC_WorkService_Commands.lua")
        local scheduler = T.read(ROOT
            .. "PNC/Production/WorkService/PNC_WorkService_Scheduler.lua")
        local schedulerOrders = T.read(ROOT
            .. "PNC/Production/WorkService/PNC_WorkService_Scheduler_Orders.lua")
        local needProvider = T.read(ROOT
            .. "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers_Provider.lua")
        local facilityLifecycle = T.read(T.path("ProjectHoomans", "shared", "")
            .. "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Lifecycle.lua")
        local facilityStart = T.read(ROOT
            .. "PNC/Settlement/FacilityJobs/FacilityJobs_Service/PNC_FacilityJobs_Service_Start.lua")
        local provisionProcessing = T.read(ROOT
            .. "PNC/Provision/ProvisionScheduler/PNC_ProvisionScheduler_Processing.lua")
        T.contains(entry, "PNC_Tasking_Recovery", "tasking recovery module load")
        T.contains(core, "TASK_PROVIDER_RECOVERY_UNSUPPORTED",
            "watchdog providers require recovery snapshots")
        T.contains(pump, "RecoverStalledLease", "pump stall watchdog")
        T.contains(pump, "RecoverExecutorFailure", "pump executor recovery")
        T.contains(pump, "if not suspended then promoteMaterializedLease(lease) end",
            "Puppet ownership pauses abstract-task promotion")
        local recoverySource = T.read(ROOT
            .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery_Context.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery_Retry.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery_Stall.lua")
            .. T.read(ROOT
                .. "PNC/Tasking/Tasking/PNC_Tasking_Recovery_Executor.lua")
        T.contains(recoverySource, "choreographyResumeAt",
            "Puppet resume watchdog baseline")
        T.contains(provider, "RecordRecovery", "durable work recovery counter")
        T.contains(provider, "recoveryQuarantined", "quarantined work exclusion")
        T.contains(commands, "function Service.Commands.Quarantine",
            "durable work quarantine command")
        T.contains(scheduler .. "\n" .. schedulerOrders, "recoveryQuarantined",
            "scheduler quarantine guard")
        T.contains(needProvider, "function Triggers.GetRecoveryState",
            "NeedFacility progress contract")
        T.contains(needProvider, "return stopped == true",
            "NeedFacility cleanup result propagation")
        T.contains(facilityLifecycle, "function Internal.RecordProgress",
            "facility effect progress owner")
        T.contains(facilityStart, "lastProgressAt = activityStartedAt",
            "facility activity progress baseline")
        T.contains(provisionProcessing, "provision_pickup_quarantined",
            "provision quarantine handoff")

        local directProviders = {
            { path = ROOT .. "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua",
                name = "farming" },
            { path = ROOT .. "PNC/Fishing/PNC_FishingExecutor.lua",
                name = "fishing" },
            { path = ROOT .. "PNC/Lumber/PNC_LumberExecutor.lua",
                name = "lumber" },
            { path = ROOT .. "PNC/WorldItems/PNC_WorldItemExecutor_Lifecycle.lua",
                name = "world_item" },
        }
        for _, item in ipairs(directProviders) do
            T.contains(T.read(item.path), "GetRecoveryState",
                item.name .. " recovery contract")
        end

        local orderSystem = T.read(T.path("ProjectHoomans", "shared", "")
            .. "PNC/Core/Orders/PNC_OrderSystem.lua")
        local behaviorSystem = T.read(T.path("ProjectHoomans", "shared", "")
            .. "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Preflight.lua")
        local lumberExecutor = T.read(ROOT .. "PNC/Lumber/PNC_LumberExecutor.lua")
        T.contains(orderSystem, "function OrderSystem.RecoverStalled",
            "direct orders share the bounded recovery boundary")
        T.contains(orderSystem, "GetMovementRecoveryState",
            "direct order recovery observes PathService")
        T.contains(behaviorSystem, "OrderSystem.RecoverStalled",
            "behavior tick runs direct order recovery")
        T.contains(lumberExecutor, "LUMBER_WORK_AUTHORITY",
            "legacy lumber assignment is fenced from WorkService")
        T.falsy(lumberExecutor:find('RegisterProvider("lumber"', 1, true),
            "direct lumber provider is retired in favor of WorkService")
    end)

    T.test("toll_surrender_flee_migration", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Core = { Now = function() return 100000 end, NowWorldAgeHours = function() return 24 end } }

        -- 1. Parse & verify all 5 new ConvoDSL packs + trait-conditioned replies
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local files = {
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/story_looter_toll.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_looter_toll.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_surrender_ceasefire.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/story_surrender_mercy.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_combat_flee.convo",
        }
        for _, path in ipairs(files) do
            local fh = assert(io.open(path, "r"), "convo file exists: " .. path)
            local text = fh:read("*a")
            fh:close()
            local script, err = ConvoDSL.ParseText(text, path, "EN")
            T.equal(err, nil, "parse clean: " .. path)
            ConvoDSL.ApplyScripts({ script }, "EN")
        end

        T.truthy(ConvoDSL.GetStory("convo.faction.looter_toll") ~= nil, "story_looter_toll compiled")
        T.truthy(ConvoDSL.GetStory("convo.combat.surrender_mercy") ~= nil, "story_surrender_mercy compiled")

        local braveReply = Catalog.Select("semantic.world.toll.demand",
            { npcID = "n1", combatReactionRole = "toll_refused_reply", speakerStyle = "brave" }, "s1")
        local defReply = Catalog.Select("semantic.world.toll.demand",
            { npcID = "n1", combatReactionRole = "toll_refused_reply", speakerStyle = "neutral" }, "s1")
        T.truthy(braveReply and defReply and braveReply.id ~= defReply.id,
            "brave target uses distinct trait-conditioned toll reply")

        -- 2. Verify MarketSense toll item valuation + unified headless conversation parser
        require "PNC/Factions/FactionTollService/PNC_FactionTollService_Money"
        local H = PNC.FactionTollServiceInternal
        local mockItems = {
            {
                getFullType = function() return "Base.Jacket_Leather" end,
                getDisplayName = function() return "Leather Jacket" end,
                getActualWeight = function() return 2.0 end,
            },
        }
        local mockActor = {
            getInventory = function()
                return {
                    getItemsFromType = function() return { size = function() return 0 end } end,
                    getItems = function()
                        return { size = function() return #mockItems end, get = function(_, i) return mockItems[i + 1] end }
                    end,
                }
            end,
        }
        local mockMS = {
            GetPriceDetails = function(ft)
                if ft == "Base.Jacket_Leather" then return { finalPrice = 65 } end
                return nil
            end,
        }
        local tribute = H.InspectTargetTribute(mockActor, 20, { marketSense = mockMS })
        T.equal(tribute.mode, "item_only", "cash-poor target gets dynamic item demand")
        T.equal(tribute.itemName, "Leather Jacket", "MarketSense selects valuable Leather Jacket")

        local TollConvo = require "PNC/Conversation/PNC_FactionTollConversation"
        T.equal(TollConvo.ParseFreeTextDecision("fine, take it"), "pay", "free text parses pay")
        T.equal(TollConvo.ParseFreeTextDecision("I'm backing out"), "leave", "free text parses leave")
        T.equal(TollConvo.ParseFreeTextDecision("come take it yourself"), "refuse", "free text parses refuse")

        -- 3. Verify CeasefireService (human-only, 80% one-shot, revocation, AI mercy vs no_mercy)
        local Ceasefire = require "PNC/Social/PNC_CeasefireService"
        local Flee = require "PNC/Core/Behaviors/PNC_Behavior_Flee"
        local Emotes = require "PNC/Core/Commands/PNC_VanillaEmoteInteractions"
        T.truthy(Emotes.Get("surrender") ~= nil, "surrender registered in VanillaEmoteInteractions")

        Ceasefire.ResetRuntime()
        local playerRef = { isPlayer = true, key = "player:1", id = "player:1", x = 100, y = 100 }
        local zombieHostile = { id = "z1", kind = "zombie", isZombie = true, alive = true }
        local okZ, reasonZ = Ceasefire.AttemptSurrender(playerRef, { zombieHostile }, { roll = 0.1 })
        T.equal(okZ, false, "zombies never accept surrender")
        T.equal(reasonZ, "no_human_opponents", "zombie excluded cleanly")

        local looter = { id = "looter_1", factionID = "fac_gang", alive = true, x = 105, y = 100, runtime = { target = playerRef } }
        local ok1, r1 = Ceasefire.AttemptSurrender(playerRef, { looter }, { roll = 0.75 })
        T.equal(ok1, true, "80% roll (0.75) accepts ceasefire")
        T.equal(r1, "ceasefire_accepted", "ceasefire accepted")
        local ok2, r2 = Ceasefire.AttemptSurrender(playerRef, { looter }, { roll = 0.10 })
        T.equal(ok2, false, "second surrender in same conflict is blocked")
        T.equal(r2, "ceasefire_already_used", "one-shot enforced")

        Ceasefire.RevokeCeasefire("player:1", "fac_bandit", "toll_refused")
        local bandit = { id = "bandit_1", factionID = "fac_bandit", alive = true, x = 110, y = 100 }
        local okRev, rRev = Ceasefire.AttemptSurrender(playerRef, { bandit }, { roll = 0.01 })
        T.equal(okRev, false, "provoked faction refuses ceasefire even on 0.01 roll")
        T.equal(rRev, "ceasefire_revoked", "revocation enforced")

        -- AI last-man-standing surrenders to player -> pending_player_mercy -> no_mercy turns hostile again
        local lastLooter = { id = "looter_last", alive = true, x = 108, y = 100, runtime = {} }
        local okLms, rLms, meta = Ceasefire.CheckLastManStandingSurrender(lastLooter, 1, { playerRef })
        T.equal(okLms, true, "last-man-standing AI surrenders to player")
        T.equal(rLms, "pending_player_mercy", "opens player mercy choice")
        T.equal(meta.storyID, "convo.combat.surrender_mercy", "uses surrender_mercy story")
        local okNM, rNM = Ceasefire.ResolveMercyDecision(lastLooter, playerRef, "no_mercy")
        T.equal(okNM, false, "no_mercy rejects surrender")
        T.equal(rNM, "no_mercy_hostile_resumed", "no_mercy resumes hostility")
        T.equal(lastLooter.isHostile, true, "NPC turned hostile again")

        -- Spared NPC enters BehaviorFlee -> steps to safe distance -> triggers far-migration
        local sparedLooter = { id = "looter_spared", alive = true, x = 105, y = 100, runtime = {} }
        local okSp, rSp = Ceasefire.ResolveMercyDecision(sparedLooter, playerRef, "spare")
        T.equal(okSp, true, "spare accepted")
        T.equal(rSp, "spared_and_fleeing", "spared NPC starts fleeing")
        T.equal(sparedLooter.activeBehavior, "flee", "activeBehavior switched to flee")

        -- 4. Verify strengthened AbstractTraversal.ChooseFarMigrationDestination synthetic waypoint fallback
        PNC.HoomansWorldView = { WorldAgeHours = function() return 24 end, Emit = function() end }
        PNC.AbstractGroups = { Get = function() return nil end }
        PNC.AbstractLocations = { GetNearby = function() return {} end }
        PNC.AbstractTraversal = { Internal = {} }
        require "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Destinations"
        local group = { id = "grp_looters", location = { id = "loc_1", x = 8000, y = 11500, z = 0 }, visited = {} }
        local farDest, farReason = PNC.AbstractTraversal.ChooseFarMigrationDestination(group, 8000, 11500, { minDistance = 400, maxDistance = 900 })
        T.truthy(farDest ~= nil, "far migration destination always resolves even with empty location list")
        T.equal(farReason, "far_waypoint_synthesized", "synthesizes bounded far waypoint")
        local dx, dy = farDest.x - 8000, farDest.y - 11500
        T.truthy(math.sqrt(dx * dx + dy * dy) >= 350, "synthesized waypoint is genuinely far from threat")

        print("pnc_toll_surrender_flee_migration_smoke: ok")
    end)

    T.test("w1_world_effect_journal_clock", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 1000
        local worldHours = 10.0
        local serial = 0
        local loadSquareFn = nil
        local squares = {}
        local removedTrees = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        local function sqKey(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Events = { emit = function() end },
            Util = require "PsychopatzCore/Collections/PC_Util",
        }

        Events = {
            LoadGridsquare = { Add = function(fn) loadSquareFn = fn end },
            OnTick = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
        }

        _G.getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getTimeOfDay = function() return worldHours % 24 end,
            }
        end

        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end

        PNC = {
            Core = {
                Now = function() return clock end,
                DeepCopy = copy,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix or "id") .. ":" .. tostring(serial)
                end,
                Log = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            EventTypes = {},
            Registry = {
                Get = function(id)
                    return {
                        id = id,
                        alive = true,
                        name = "Worker",
                        affiliation = { factionID = "f1", communityID = "c1" },
                        runtime = {},
                    }
                end,
            },
        }

        package.preload["PNC/Core/Persistence/PNC_Storage"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end

        local WorldClock = T.load("ProjectHoomans", "shared",
            "PNC/Core/Base/PNC_WorldClock.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local WorkRepository = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)

        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")

        -- ---------------------------------------------------------------------------
        -- 1. 8x8 Chunk Indexing + Coalesced LoadGridsquare + 4/tick Drain Budget
        -- ---------------------------------------------------------------------------
        T.equal(Effects.CHUNK_SIZE, 8, "chunk index uses 8x8 chunks")
        T.equal(Effects.MAX_EFFECTS_PER_TICK, 4, "chunk drain budget is 4 effects/tick")
        T.equal(Effects.ChunkKey(16, 24), "2:3", "ChunkKey maps (16,24) -> 2:3")
        T.equal(Effects.ChunkKey(23, 31), "2:3", "ChunkKey maps (23,31) -> 2:3")
        T.equal(Effects.ChunkKey(24, 32), "3:4", "ChunkKey maps (24,32) -> 3:4")

        local appliedOrderIds = {}
        Effects.Register("BATCH_TEST", {
            Apply = function(order, effect)
                appliedOrderIds[#appliedOrderIds + 1] = order.id
                order.status = "COMPLETED"
                return { status = "APPLIED", reason = "BATCH_APPLIED" }
            end,
        })

        -- Create 10 pending effects all inside chunk 2:3 (x=16..23, y=24..31)
        local orders = {}
        for i = 1, 10 do
            local id = string.format("work:batch-%02d", i)
            local ord = {
                id = id,
                operation = "CORPSE_HAUL",
                status = "WORLD_EFFECT_PENDING",
                priority = 40,
                requiredWork = 100,
                progress = 100,
                worldEffect = {
                    id = "eff:" .. id,
                    kind = "BATCH_TEST",
                    state = "PENDING",
                    x = 16 + (i - 1) % 8,
                    y = 24 + math.floor((i - 1) / 8),
                    z = 0,
                },
            }
            orders[i] = ord
            WorkRepository.Put(ord)
        end
        Effects.RebuildIndex()

        -- Fire 64 LoadGridsquare events for chunk 2:3 — must coalesce O(1) and apply 0 synchronously!
        T.truthy(type(loadSquareFn) == "function", "LoadGridsquare hook registered")
        for dx = 0, 7 do
            for dy = 0, 7 do
                loadSquareFn({
                    getX = function() return 16 + dx end,
                    getY = function() return 24 + dy end,
                    getZ = function() return 0 end,
                })
            end
        end
        T.equal(#appliedOrderIds, 0,
            "64 LoadGridsquare calls perform zero synchronous reconciliations")
        T.equal(Effects.Runtime.dirtyChunkCount, 1,
            "64 squares in one 8x8 chunk coalesce into 1 dirty chunk")

        -- Unrelated empty chunk load must NOT add dirty chunk once indexed
        loadSquareFn({
            getX = function() return 800 end,
            getY = function() return 800 end,
            getZ = function() return 0 end,
        })
        T.equal(Effects.Runtime.dirtyChunkCount, 1,
            "empty chunk LoadGridsquare does not dirty chunk queue")

        -- Tick 1: drain <= 4 effects
        local a1 = Effects.Pump(clock)
        T.equal(a1, 4, "Tick 1 drains exactly 4 effects")
        T.equal(Effects.Runtime.dirtyChunkCount, 1,
            "chunk remains dirty while 6 effects remain")

        -- Tick 2 (even 1ms later, before PUMP_INTERVAL_MS!): drain next 4 effects
        local a2 = Effects.Pump(clock + 1)
        T.equal(a2, 4, "Tick 2 drains next 4 effects immediately on finish")
        T.equal(Effects.Runtime.dirtyChunkCount, 1,
            "chunk remains dirty while 2 effects remain")

        -- Tick 3: drain remaining 2 effects and clear dirty chunk
        local a3 = Effects.Pump(clock + 2)
        T.equal(a3, 2, "Tick 3 drains final 2 effects")
        T.equal(Effects.Runtime.dirtyChunkCount, 0,
            "dirty chunk cleared after all pending effects visited")

        -- ---------------------------------------------------------------------------
        -- 2. Immediate ModData Pruning + 20-Entry In-Memory Debug Ring Buffer
        -- ---------------------------------------------------------------------------
        for i = 1, 10 do
            T.equal(orders[i].worldEffect, nil,
                "APPLIED effect pruned immediately from ModData order " .. orders[i].id)
        end
        local history = Effects.GetRecentHistory()
        T.equal(#history, 10, "10 applied effects recorded in in-memory ring buffer")

        -- Push 15 TERMINAL_DROP effects (total 25 terminal -> ring buffer must cap at 20!)
        Effects.Register("DROP_TEST", {
            Apply = function()
                return { status = "TERMINAL_DROP", state = "CONFLICT", reason = "PLAYER_CONFLICT" }
            end,
        })
        for i = 1, 15 do
            local id = string.format("work:drop-%02d", i)
            local ord = {
                id = id,
                operation = "CORPSE_HAUL",
                status = "WORLD_EFFECT_PENDING",
                worldEffect = {
                    id = "eff:" .. id,
                    kind = "DROP_TEST",
                    state = "PENDING",
                    x = 80, y = 80, z = 0,
                    nextRetryAt = 0,
                },
            }
            WorkRepository.Put(ord)
        end
        Effects.RebuildIndex()
        Effects.Reconcile(clock + 1000, nil, 20, true)
        for i = 1, 15 do
            local ord = WorkRepository.Get(string.format("work:drop-%02d", i))
            T.equal(ord.worldEffect, nil,
                "TERMINAL_DROP effect pruned immediately from ModData")
        end
        T.equal(#Effects.GetRecentHistory(), 20,
            "in-memory debug ring buffer capped at 20 entries")

        local snap = Effects.BuildSnapshot({ state = "ALL", limit = 50 })
        T.equal(snap.summary.pending, 0, "no pending effects remain")
        T.equal(snap.summary.conflict, 15, "snapshot exposes pruned conflict entries via ring buffer")
        T.equal(snap.summary.applied, 5, "snapshot retains 5 most recent applied entries in ring buffer")

        -- ---------------------------------------------------------------------------
        -- 3. TREE_REMOVE Strict 3-State Contract + ModData Pruning
        -- ---------------------------------------------------------------------------
        PNC.LumberService = {
            Data = { trees = {} },
            Runtime = { claims = {} },
            Internal = {
                Now = function() return clock end,
                MarkDirty = function() PNC.LumberService.Dirty = true end,
                Integer = function(v) return math.floor(tonumber(v) or 0) end,
                ZoneContains = function() return true end,
                ZoneBounds = function() return { minX = 0, maxX = 10, minY = 0, maxY = 10, minZ = 0 } end,
                EnsureZoneRuntime = function() end,
            },
        }
        PNC.LumberWorkAdapter = {
            Internal = { Service = PNC.LumberService, WorldEffects = Effects },
        }
        T.load("ProjectHoomans", "server",
            "PNC/Lumber/LumberService/PNC_LumberService_Trees_Access.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Lumber/PNC_LumberWorkAdapter_WorldEffects.lua")

        local treeObj = {
            key = "32:32:0", x = 32, y = 32, z = 0,
            status = "DEPLETED", signature = "4:3",
            worldEffect = {
                id = "tree_remove:32:32:0",
                kind = "TREE_REMOVE",
                state = "PENDING",
                treeKey = "32:32:0", x = 32, y = 32, z = 0,
                signature = "4:3",
            },
        }
        PNC.LumberService.Data.trees["32:32:0"] = treeObj
        Effects.RebuildIndex()

        -- Unloaded tree returns RETRY_WAIT and stays PENDING
        Effects.Reconcile(clock + 2000, nil, 4, true)
        T.equal(treeObj.worldEffect.state, "PENDING",
            "unloaded TREE_REMOVE returns RETRY_WAIT and stays PENDING")
        T.equal(treeObj.worldEffect.waitReason, "TREE_CHUNK_LOADING",
            "unloaded TREE_REMOVE records TREE_CHUNK_LOADING")

        -- Load square with matching tree -> APPLIED and pruned from tree.worldEffect
        local mockTree = {
            getSize = function() return 4 end,
            getLogYield = function() return 3 end,
        }
        squares[sqKey(32, 32, 0)] = {
            getX = function() return 32 end,
            getY = function() return 32 end,
            getZ = function() return 0 end,
            getTree = function() return mockTree end,
            transmitRemoveItemFromSquare = function(_, obj)
                removedTrees[#removedTrees + 1] = obj
                return 1
            end,
        }
        loadSquareFn(squares[sqKey(32, 32, 0)])
        local treeApplied = Effects.Pump(clock + 2001)
        T.equal(treeApplied, 1, "loaded TREE_REMOVE applies via dirty-chunk drain")
        T.equal(#removedTrees, 1, "engine tree removed via transmitRemoveItemFromSquare")
        T.equal(treeObj.worldEffect, nil,
            "applied TREE_REMOVE pruned immediately from LumberService ModData")

        -- ---------------------------------------------------------------------------
        -- 4. WorldAgeHours Deterministic Time-Leap Convergence (Wall-Clock Frozen)
        -- ---------------------------------------------------------------------------
        -- Freeze wall clock at clock = 5000 while leaping worldHours!
        clock = 5000
        WorldClock.SetTestWorldAgeHours(100.0)
        local h0, avail0 = WorldClock.GetWorldAgeHours(clock, true)
        T.equal(avail0, true, "WorldClock test seam reports available")
        T.near(h0, 100.0, 1e-6, "WorldClock starts at 100.0h")

        -- Retry backoff driven by WorldAgeHours even when wall clock is frozen!
        local retryRuns = 0
        local retryOrder = {
            id = "work:retry-hours",
            operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING",
            worldEffect = {
                id = "eff:retry-hours",
                kind = "HOURS_RETRY_TEST",
                state = "PENDING",
                x = 120, y = 120, z = 0,
            },
        }
        Effects.Register("HOURS_RETRY_TEST", {
            Apply = function()
                retryRuns = retryRuns + 1
                if retryRuns == 1 then
                    return { status = "RETRY_WAIT", reason = "WAITING_FOR_HOURS" }
                end
                return { status = "APPLIED", reason = "APPLIED_ON_TIME_LEAP" }
            end,
        })
        WorkRepository.Put(retryOrder)
        Effects.RebuildIndex()

        Effects.Reconcile(clock, nil, 4, false)
        T.equal(retryRuns, 1, "first attempt runs immediately")
        T.truthy(retryOrder.worldEffect.nextRetryHours > 100.0,
            "retry backoff scheduled in WorldAgeHours")

        -- Still at 100.0h -> not due
        Effects.Reconcile(clock, nil, 4, false)
        T.equal(retryRuns, 1, "retry does not fire before nextRetryHours")

        -- Leap +1.0 in-game hour (wall clock STILL frozen at 5000ms!)
        WorldClock.SetTestWorldAgeHours(101.0)
        local appliedLeap = Effects.Reconcile(clock, nil, 4, false)
        T.equal(appliedLeap, 1, "WorldAgeHours time-leap triggers retry & applies with frozen wall clock")
        T.equal(retryOrder.worldEffect, nil, "time-leap applied effect pruned from ModData")

        -- Abstract work progress time-leap via WorldClock.ElapsedWorkSeconds
        local sec0, newH0, used0 = WorldClock.ElapsedWorkSeconds(nil, 100.0, 5000, 5000, 10)
        T.equal(sec0, 0, "initial sample establishes WorldAgeHours baseline")
        T.equal(used0, true, "uses WorldAgeHours clock")
        T.near(newH0, 100.0, 1e-6, "returns baseline hour")

        local secLeap, newH1, used1 = WorldClock.ElapsedWorkSeconds(100.0, 102.0, 5000, 5000, 10)
        T.equal(used1, true, "time leap uses WorldAgeHours clock")
        T.near(secLeap, 300.0, 1e-6, "2.0 game hours -> 300 abstract work seconds even with frozen wall clock")
        T.near(newH1, 102.0, 1e-6, "advances stored hour")

        WorldClock.SetTestWorldAgeHours(nil)
    end)

    T.test("world_save_body_retirement", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local retired = {}
        local records = {
            {
                id = "npc_save_a",
                alive = true,
                presenceState = "live",
                runtime = {},
            },
            {
                id = "npc_save_b",
                alive = true,
                presenceState = "live",
                runtime = {},
            },
            {
                id = "npc_save_abstract",
                alive = true,
                presenceState = "abstract",
                runtime = {},
            },
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ABSTRACT_DISTANCE = 40,
                LIVE_BODY_RETIRE_DISTANCE = 40,
                LIVE_BODY_SAFETY_SWEEP_MS = 100,
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
            },
            Registry = {
                ForEachLive = function(callback)
                    callback(records[1], { id = "body_a" })
                    callback(records[2], { id = "body_b" })
                end,
            },
            Presence = {
                Internal = {},
            },
        }

        PNC.Presence.Abstract = function(record, reason)
            retired[#retired + 1] = {
                id = record.id,
                reason = reason,
            }
            record.presenceState = "abstract"
            return true
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_LiveBodySafety.lua"
        )

        local count, deferred, reason =
            PNC.Presence.RetireLiveBodiesForWorldSave("world_save_retire")
        T.equal(count, 2, "world save did not retire all live carriers")
        T.equal(deferred, 0, "world save unexpectedly deferred body retirement")
        T.equal(reason, "retired", "world save retirement reason")
        T.equal(retired[1].reason, "world_save_retire",
            "first save retirement reason")
        T.equal(retired[2].reason, "world_save_retire",
            "second save retirement reason")
        T.equal(records[1].presenceState, "abstract",
            "first live record remained embodied")
        T.equal(records[2].presenceState, "abstract",
            "second live record remained embodied")
        T.truthy(records[1].runtime.preSaveRetired,
            "first record missing save-retirement marker")
        T.truthy(records[2].runtime.forcePresenceCheck,
            "second record was not queued for post-save presence")
        T.equal(records[3].presenceState, "abstract",
            "already abstract record was mutated")

        -- Failed engine removal stays visible to the save boundary as deferred.
        PNC.Registry.ForEachLive = function(callback)
            records[1].presenceState = "live"
            callback(records[1], { id = "body_a" })
        end
        PNC.Presence.Abstract = function() return false end
        count, deferred, reason =
            PNC.Presence.RetireLiveBodiesForWorldSave("world_save_retire")
        T.equal(count, 0, "failed save retirement counted as success")
        T.equal(deferred, 1, "failed save retirement was not surfaced")
        T.equal(reason, "body_removal_deferred",
            "failed save retirement reason")

        -- The persistence coordinator must retire physical carriers before it commits
        -- the PNC registry snapshot. Reversing this ordering would persist wasLive and
        -- recreate the restart rehydration problem even though the shell was removed.
        local coordinator = T.read(
            "ProjectHoomans",
            "server",
            "PNC/Server/PNC_PersistenceCoordinator.lua"
        )
        local retirePos = coordinator:find(
            "RetireLiveBodiesForWorldSave", 1, true
        )
        local commitPos = coordinator:find(
            'Coordinator.Commit("world_save")', 1, true
        )
        T.truthy(retirePos and commitPos and retirePos < commitPos,
            "world-save persistence runs before live-body retirement")
    end)

    T.test("world_save_coordinator", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local saveHook
        local globalSaves = 0
        local calls = {}

        Events = {
            OnSave = {
                Add = function(callback)
                    T.equal(saveHook, nil, "one coordinated save hook")
                    saveHook = callback
                end,
            },
        }
        GlobalModData = {
            save = function() globalSaves = globalSaves + 1 end,
        }

        local function service(name)
            return {
                Dirty = true,
                Save = function(flushGlobal)
                    T.equal(flushGlobal, false, name .. " defers global flush")
                    calls[name] = (calls[name] or 0) + 1
                    PNC[name].Dirty = false
                    return true, "saved"
                end,
            }
        end

        PNC = {
            Storage = {
                FlushAll = function() globalSaves = globalSaves + 1 end,
            },
            Core = {
                DeepCopy = function(value) return value end,
                Now = function() return 1000 end,
                LogWarn = function(message) error(message) end,
            },
            PlayerCharacterTypes = {
                NormalizeRegistry = function(registry) return registry end,
            },
            Registry = {
                DirtyByID = { npc_one = true },
                DirtyDomains = { npc_one = { test = true } },
                DirectoryDirty = true,
                FlushDirty = function()
                    calls.Registry = (calls.Registry or 0) + 1
                    return 1
                end,
            },
        }
        PNC.PlayerCharacters = service("PlayerCharacters")
        PNC.PlayerCharacters.Registry = { byUUID = {}, uuidAliases = {} }
        PNC.NPCKnowledge = service("NPCKnowledge")
        PNC.Factions = service("Factions")
        PNC.Communities = service("Communities")
        PNC.HoomansWorldView = service("HoomansWorldView")
        PNC.SurvivorWorldExtensions = service("SurvivorWorldExtensions")
        PNC.SurvivorWorldExtensions.Save = function(flushGlobal)
            T.equal(flushGlobal, false,
                "SurvivorWorldExtensions defers global flush")
            calls.SurvivorWorldExtensions =
                (calls.SurvivorWorldExtensions or 0) + 1
            PNC.SurvivorWorldExtensions.Dirty = false
            PNC.Factions.Dirty = false
            PNC.Communities.Dirty = false
            PNC.HoomansWorldView.Dirty = false
            return true, "saved"
        end
        PNC.WorldDiscovery = service("WorldDiscovery")
        PNC.Conversation = { History = service("ConversationHistory") }
        -- The generic mock looks services up directly on PNC.
        PNC.ConversationHistory = PNC.Conversation.History

        T.load(SERVER .. "Server/PNC_PersistenceCoordinator.lua")
        T.equal(type(saveHook), "function", "coordinator registers world-save hook")

        saveHook()

        for _, name in ipairs({
            "PlayerCharacters", "NPCKnowledge",
            "SurvivorWorldExtensions", "WorldDiscovery",
            "ConversationHistory", "Registry",
        }) do
            T.equal(calls[name], 1, name .. " saved once")
        end
        T.equal(calls.Factions, nil,
            "factions no longer own an active persistence write")
        T.equal(calls.Communities, nil,
            "communities no longer own an active persistence write")
        T.equal(calls.HoomansWorldView, nil,
            "abstract world no longer owns an active persistence write")
        T.equal(globalSaves, 1, "all services share one GlobalModData flush")
    end)
end)

return T.finish("persistence_storage.persistence_storage_charlie")
