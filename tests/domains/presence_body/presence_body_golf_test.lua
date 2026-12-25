-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_golf (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_golf", function()
    T.test("perception_candidate_cache", function()
        -- uses shared kernel T
        local now = 1000
        local queryCalls = 0
        local candidates = { { id = "zombie" } }

        PNC = {
            Const = {
                PERCEPTION_CANDIDATE_CACHE_MS = 100,
                PERCEPTION_CANDIDATE_CACHE_MAX = 8,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    queryCalls = queryCalls + 1
                    return candidates
                end,
            },
            Registry = {},
            Relationships = {},
            Stealth = {},
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception.lua"
        )

        local first = PNC.Perception.GetZombieCandidatesAt(
            0, 0, 0, 6, "follow:owner", 150, 3, now
        )
        local second = PNC.Perception.GetZombieCandidatesAt(
            2, 0, 0, 6, "follow:owner", 150, 3, now + 1
        )
        T.truthy(first == second, "nearby perception candidates were not reused")
        T.equal(queryCalls, 1, "nearby perception candidates repeated the query")

        now = 1151
        PNC.Perception.GetZombieCandidatesAt(
            2, 0, 0, 6, "follow:owner", 150, 3, now
        )
        T.equal(queryCalls, 2, "expired perception candidates were not refreshed")

        PNC.Perception.GetZombieCandidatesAt(
            2, 0, 0, 6, "defense:npc", 150, 0, now
        )
        T.equal(queryCalls, 3, "independent perception scopes shared stale data")
    end)

    T.test("perception_frame", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local now = 1000
        local spatialQueries = 0
        local losChecks = 0
        local zombies = {}

        for i = 1, 20 do
            zombies[i] = {
                isDead = function() return false end,
                getX = function() return i * 0.5 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
        end

        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                ROAM_TARGET_RADIUS = 12,
                COMBAT_HORDE_RADIUS = 5.5,
                PERCEPTION_FRAME_MS = 200,
                PERCEPTION_FRAME_MOVE_TOLERANCE = 0.5,
                PERCEPTION_LOS_MAX_CANDIDATES = 6,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    spatialQueries = spatialQueries + 1
                    return zombies
                end,
            },
            Perception = {
                GetZombieCandidatesAt = function()
                    spatialQueries = spatialQueries + 1
                    return zombies
                end,
                CanSeeWorldObject = function()
                    losChecks = losChecks + 1
                    return true, "clear"
                end,
            },
        }

        T.load(ROOT .. "Perception/PNC_Perception_Frame.lua")

        local record = {
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }

        local visible = PNC.Perception.GetVisibleZombieEntries(record, 12)
        T.truthy(#visible == 6, "LOS candidate budget was not enforced")
        T.truthy(losChecks == 6, "unexpected LOS check count")
        T.truthy(PNC.Perception.CountZombiesInFrame(record, 3) == 6,
            "multi-radius count did not reuse the frame")
        T.truthy(spatialQueries == 1,
            "perception count rebuilt an already-valid frame")

        record.x = 0.2
        PNC.Perception.GetVisibleZombieEntries(record, 12)
        T.truthy(spatialQueries == 1 and losChecks == 6,
            "small observer movement invalidated the reusable frame")

        now = 1300
        PNC.Perception.GetVisibleZombieEntries(record, 12)
        T.truthy(spatialQueries == 2 and losChecks == 12,
            "expired perception frame was not rebuilt")

        local blockedRecord = {
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        PNC.Perception.CanSeeWorldObject = function(_, zombie)
            losChecks = losChecks + 1
            return zombie:getX() > 3, "blocked_test"
        end
        now = 2000
        T.truthy(#PNC.Perception.GetVisibleZombieEntries(blockedRecord, 12) == 0,
            "blocked first LOS window unexpectedly found a target")
        now = 2300
        T.truthy(#PNC.Perception.GetVisibleZombieEntries(blockedRecord, 12) > 0,
            "blocked LOS window did not rotate to farther candidates")
    end)

    T.test("performance_scaling_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Core = {},
            Registry = {
                Data = {
                    live = {
                        runtime = { pathing = { phase = "active" } },
                    },
                },
            },
            WorldCensus = { OrdinaryZombies = { {}, {}, {} } },
            Scheduler = {
                SlotByID = { live = 10, other = 11 },
                PhysicalEntries = 5,
                DueBacklog = 2,
                OldestOverdueMs = 125,
            },
            ZombieAggro = {
                ActiveSet = {
                    byID = { z1 = {}, z2 = {} },
                    order = { "z1", false, "z2" },
                    holes = 1,
                },
            },
            Tasking = {
                Dirty = {
                    queue = { { npcId = "live" }, { npcId = "stale" } },
                    byNPC = { live = {} },
                },
            },
            WorkRepository = {
                State = {
                    byId = {
                        a = { status = "WORKING", workerId = "live" },
                        b = { status = "BLOCKED" },
                    },
                },
            },
        }

        local clock = 1000
        local logs = {}
        PNC.Core.Now = function() return clock end
        PNC.Core.LogInfo = function(message) logs[#logs + 1] = message end

        local Diagnostics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua"
        )

        T.equal(
            Diagnostics.Counters["LiveAbstract.AbstractPathRequests"],
            0,
            "safety counters start at zero"
        )

        local timerName, timerStart = Diagnostics.BeginTiming("test.phase", clock)
        clock = 1007
        Diagnostics.EndTiming(timerName, timerStart, "npc-test")

        local record = { runtime = { pathing = { phase = "active" } } }
        Diagnostics.BeginFrame()
        Diagnostics.RecordPathPump(record, "scheduler")
        Diagnostics.RecordPathPump(record, "scheduler")
        Diagnostics.RecordLogicalAdvance(record, "engine")
        Diagnostics.RecordLogicalAdvance(record, "engine")
        Diagnostics.RecordDirtyMark("PATH_FAILED")

        local snapshot = Diagnostics.Snapshot()
        T.equal(snapshot.gauges["Pathing.ActiveRoutes"], 1, "active routes")
        T.equal(snapshot.gauges["ZombieAggro.LoadedZombieCount"], 3,
            "loaded zombies")
        T.equal(snapshot.gauges["ZombieAggro.QueuePhysicalSize"], 3,
            "aggro physical queue")
        T.equal(snapshot.gauges["ZombieAggro.QueueLiveSize"], 2,
            "aggro live queue")
        T.equal(snapshot.gauges["Scheduler.LiveRecords"], 2,
            "scheduler live records")
        T.equal(snapshot.gauges["Scheduler.PhysicalEntries"], 5,
            "scheduler physical entries")
        T.near(snapshot.gauges["Scheduler.PhysicalToLiveRatio"], 2.5, 0.001,
            "scheduler physical to live ratio")
        T.equal(snapshot.gauges["Tasking.DirtyQueueSize"], 2,
            "dirty physical queue")
        T.equal(snapshot.gauges["Tasking.DirtyQueueLiveSize"], 1,
            "dirty live queue")
        T.equal(snapshot.gauges["Tasking.WorkOrderCount"], 2,
            "work order count")
        T.equal(snapshot.gauges["Tasking.ClaimedOrders"], 1,
            "claimed orders")
        T.equal(snapshot.gauges["Tasking.BlockedOrders"], 1,
            "blocked orders")
        T.equal(snapshot.counters["Pathing.DuplicatePumpSameFrame"], 1,
            "duplicate route pump")
        T.equal(
            snapshot.counters["Pathing.DuplicateLogicalAdvanceSameFrame"],
            1,
            "duplicate logical advance"
        )
        T.falsy(Diagnostics.FirearmAuditEnabled, "firearm audit defaults off")
        T.falsy(Diagnostics.InventoryAuditEnabled, "inventory audit defaults off")
        T.falsy(Diagnostics.NeedsAuditEnabled, "needs audit defaults off")
        T.equal(Diagnostics.LogInventoryAudit("disabled", { "unexpected=field" }),
            false, "disabled inventory audit emitted a log")
        T.equal(Diagnostics.LogNeedsAudit("disabled", { "unexpected=field" }),
            false, "disabled needs audit emitted a log")
        Diagnostics.SetInventoryAuditEnabled(true)
        T.truthy(Diagnostics.LogInventoryAudit("mutation", {
            "npc=npc-test", "revisionBefore=1", "revisionAfter=2",
        }), "inventory audit emitted")
        T.contains(logs[#logs],
            "inventory_audit event=mutation npc=npc-test revisionBefore=1 revisionAfter=2",
            "inventory audit uses the dedicated log marker")
        local hostileAuditValue = setmetatable({}, {
            __tostring = function() error("unsafe audit value was converted") end,
        })
        local oversizedAuditFields = { hostileAuditValue, "line\nbreak" }
        for index = 3, 24 do
            oversizedAuditFields[index] = string.rep("x", 600)
        end
        T.truthy(Diagnostics.LogInventoryAudit(hostileAuditValue, oversizedAuditFields),
            "inventory audit safely formats bounded fields")
        local boundedAuditLog = logs[#logs]
        T.contains(boundedAuditLog, "event=<table>",
            "inventory audit does not invoke arbitrary event stringifiers")
        T.contains(boundedAuditLog, "line break",
            "inventory audit removes control characters from fields")
        T.contains(boundedAuditLog, "fields_truncated=true",
            "inventory audit marks excess fields")
        T.equal(string.find(boundedAuditLog, "\n", 1, true), nil,
            "inventory audit output cannot add extra log lines")
        T.truthy(#boundedAuditLog < 5000,
            "inventory audit output remains bounded")
        Diagnostics.SetInventoryAuditEnabled(false)
        Diagnostics.SetNeedsAuditEnabled(true)
        T.truthy(Diagnostics.LogNeedsAudit("changed", {
            "npc=npc-test", "need=thirst", "before=0.5", "after=0.0",
        }), "needs audit emitted")
        T.contains(logs[#logs],
            "needs_audit event=changed npc=npc-test need=thirst before=0.5 after=0.0",
            "needs audit uses the dedicated log marker")
        Diagnostics.SetFirearmAuditEnabled(true)
        T.truthy(Diagnostics.LogFirearmAudit("test_stage", {
            "side=authority",
            "shotId=test-shot",
        }), "firearm audit emitted")
        T.contains(logs[#logs], "firearm_audit event=test_stage side=authority shotId=test-shot",
            "firearm audit uses the dedicated log marker")
        T.equal(snapshot.breakdowns.dirtyMarksByReason.PATH_FAILED, 1,
            "dirty reason breakdown")
        T.equal(snapshot.timings["test.phase"].calls, 1, "timing sample count")
        T.near(snapshot.timings["test.phase"].lastMs, 7, 0.001,
            "timing sample duration")
        T.equal(snapshot.timings["test.phase"].lastContext, "npc-test",
            "timing context")

        local gauges = {}
        local rates = {}
        local api = {
            SetGauge = function(name, value) gauges[name] = value end,
            RecordRate = function(name, value) rates[name] = value end,
        }
        T.truthy(Diagnostics.Export(api), "first export")
        T.equal(
            gauges["ProjectHoomans.Scaling.Pathing.PathPumps.Total"],
            2,
            "exported path pump total"
        )
        T.equal(
            rates["ProjectHoomans.Scaling.Pathing.PathPumps.Rate"],
            0,
            "first export establishes rate baseline"
        )
        T.equal(gauges["ProjectHoomans.Scaling.Timing.test.phase.LastMs"], 7,
            "exported timing sample")
        Diagnostics.Increment("Pathing.PathPumps", 3)
        T.truthy(Diagnostics.Export(api), "second export")
        T.equal(
            rates["ProjectHoomans.Scaling.Pathing.PathPumps.Rate"],
            3,
            "counter delta exported as rate"
        )
    end)

    T.test("phase0_hotfixes", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        -- 1. Verify editable LiveBodyControl modules do not write read-only "alerted".
        local stateCoreSrc = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Core.lua"
        )
        local safetySrc = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Safety.lua"
        )
        T.falsy(string.find(stateCoreSrc, 'setVariable("alerted"', 1, true),
            "State_Core must not call setVariable(\"alerted\"")
        T.falsy(string.find(safetySrc, 'setVariable("alerted"', 1, true),
            "Safety must not call setVariable(\"alerted\"")

        -- 2. Verify CoreGroupTraversalBridge.SyncMemberLivePosition works on both
        -- canonical GroupRoute.Normalize routes (with cumulative) and legacy routes.
        PNC = {
            Core = { Now = function() return 50000 end },
        }
        local GroupRoute = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"
        local Bridge = require "PNC/Core/Director/PNC_CoreGroupTraversalBridge"

        local canonicalRoute = GroupRoute.Normalize({
            { x = 100, y = 100, z = 0 },
            { x = 200, y = 100, z = 0 },
            { x = 200, y = 200, z = 0 },
        }, { x = 100, y = 100, z = 0 }, { x = 200, y = 200, z = 0 })

        local group = {
            id = "grp_phase0_canonical",
            journey = {
                state = "en_route",
                distanceTravelled = 0,
                distanceTotal = canonicalRoute.totalDistance,
                speed = 50,
                lastAdvancedAt = 10,
                route = canonicalRoute,
            },
        }
        local okCanon, reasonCanon = Bridge.SyncMemberLivePosition(group, 160, 100, 0, 11)
        T.truthy(okCanon, "canonical route sync must succeed: " .. tostring(reasonCanon))
        T.near(group.journey.distanceTravelled, 60, 0.01, "canonical distance advanced")

        -- Legacy route missing route.cumulative must also backfill and sync.
        local legacyGroup = {
            id = "grp_phase0_legacy",
            journey = {
                state = "en_route",
                distanceTravelled = 0,
                distanceTotal = 200,
                speed = 50,
                lastAdvancedAt = 10,
                route = {
                    points = {
                        { x = 100, y = 100, z = 0 },
                        { x = 200, y = 100, z = 0 },
                        { x = 300, y = 100, z = 0 },
                    },
                    totalDistance = 200,
                },
            },
        }
        local okLegacy, reasonLegacy = Bridge.SyncMemberLivePosition(legacyGroup, 240, 100, 0, 11)
        T.truthy(okLegacy, "legacy route without cumulative must backfill and sync: " .. tostring(reasonLegacy))
        T.near(legacyGroup.journey.distanceTravelled, 140, 0.01, "legacy distance advanced")

        -- 3. Verify BehaviorFlee.Step dispatches via BehaviorCommon.MoveRecord.
        local moveCalls = {}
        local mockBody = { id = "body_flee" }
        PNC.Registry = {
            GetLiveZombie = function(id)
                if id == "npc_flee_1" then return mockBody end
                return nil
            end,
        }
        PNC.BehaviorCommon = {
            MoveRecord = function(record, zombie, tx, ty, tz, mode, stopDist, reason)
                moveCalls[#moveCalls + 1] = {
                    record = record,
                    zombie = zombie,
                    tx = tx,
                    ty = ty,
                    tz = tz,
                    mode = mode,
                    stopDist = stopDist,
                    reason = reason,
                }
                return true, "ok"
            end,
        }
        local Flee = require "PNC/Core/Behaviors/PNC_Behavior_Flee"
        local fleeRecord = { id = "npc_flee_1", alive = true, x = 110, y = 100, z = 0 }
        Flee.StartFlee(fleeRecord, { threatX = 100, threatY = 100, reason = "morale_break" }, 50000)
        local stepped, stepReason = Flee.Step(fleeRecord, 50050)
        T.truthy(stepped and stepReason == "fleeing", "BehaviorFlee.Step runs")
        T.equal(#moveCalls, 1, "BehaviorCommon.MoveRecord called once")
        T.equal(moveCalls[1].zombie, mockBody, "resolved body passed to MoveRecord")
        T.equal(moveCalls[1].mode, "run", "flee dispatches run mode")
        T.equal(moveCalls[1].reason, "flee", "flee dispatches flee reason")

        -- 4. Verify PNC_Animation_UpperAction never sets read-only "alerted" and never
        --    indexes opaque Build 42 AdvancedAnimator userdata.
        local upperSrc = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_Animation/PNC_Animation_UpperAction.lua"
        )
        T.falsy(string.find(upperSrc, 'setVariable("alerted"', 1, true),
            "UpperAction must not call setVariable(\"alerted\"")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_UpperAction.lua")
        local opaqueAnimator = setmetatable({}, {
            __index = function()
                error("attempted index of opaque AdvancedAnimator userdata")
            end,
        })
        local upperVars = {}
        local upperMockZombie = {
            setVariable = function(_, k, v) upperVars[k] = v end,
            getVariableString = function(_, k) return upperVars[k] end,
            getAdvancedAnimator = function() return opaqueAnimator end,
        }
        local layered = PNC.Animation.SyncUpperAction(upperMockZombie, "PNC_LoadPistol", true)
        T.equal(layered, false, "SyncUpperAction returns false so bumped reload fallback stays active")
        T.equal(upperVars.PNCUpperAction, "LoadPistol", "SyncUpperAction sets PNCUpperAction")
        T.equal(upperVars.alerted, nil, "SyncUpperAction never writes alerted variable")
        local cleared = PNC.Animation.SyncUpperAction(upperMockZombie, nil, false)
        T.equal(cleared, true, "SyncUpperAction clears PNCUpperAction cleanly")
        T.equal(upperVars.PNCUpperAction, "", "SyncUpperAction resets PNCUpperAction to empty")
    end)

    T.test("phase2_cooldowns_and_bottleneck", function()
        -- uses shared kernel T
        local now, lockX, TF = 1000, false, function() return true end
        PNC = {
            Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract", MATERIALIZE_DISTANCE = 28, RANGE_EXIT_REENTER_COOLDOWN_MS = 3000 },
            Core = { Now = function() return now end, IsAuthority = TF, DeepCopy = function(v) return v end, DistanceSq = function(x1, y1, x2, y2) return (x2 - x1) ^ 2 + (y2 - y1) ^ 2 end },
            BodyLifecycle = { RemoveLiveBody = TF },
        }

        -- 1. TraversalRuntime_Progress: failedFenceEdgeUntil only on same_side, never benign fallback
        local zx, zy, zv = 0.5, 0.5, {}
        local zb = {
            getX = function() return zx end, getY = function() return zy end, getZ = function() return 0 end,
            setX = function(_, v) if not lockX then zx = v end end, setY = function(_, v) zy = v end, setZ = function() end,
            getVariableString = function(_, k) return zv[k] end, getVariableBoolean = function(_, k) return zv[k] == true end,
            getCurrentStateName = function() return "BumpedState" end,
            setVariable = function(_, k, v) zv[k] = v end, clearVariable = function(_, k) zv[k] = nil end, reportEvent = function() end,
        }
        PNC.Cell, PNC.PathService = {}, {}
        PNC.ActorControl = { IsPuppetOwned = TF, CanWrite = TF, NoteBlocked = function() end }
        PNC.Animation = { RequestBump = TF, FinishBump = TF, AcquireDirectMotionControl = TF, HoldDirectMotionControl = TF, ReleaseDirectMotionControl = function() end }
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_TraversalAction.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/PNC_PathService_TraversalRuntime.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionPassage.lua")
        local rt = PNC.PathService.Internal
        rt.Core, rt.describeGoal, rt.syncRecordPosition = PNC.Core, function() return "g" end, function() end
        local sp = { kind = "fence_climb", anim = "A", startAnim = "S", endAnim = "E", upDurationMs = 850, crossingDurationMs = 560, finishHoldMs = 320, travelDurationMs = 600, fromX = 0.5, fromY = 0.5, fromZ = 0, toX = 1.5, toY = 0.5, toZ = 0 }

        local laneA = {}
        rt.beginTraversalAction(zb, { id = "f1" }, laneA, sp)
        now = 1900; rt.updateTraversalAction(zb, { id = "f1" }, laneA, now)
        T.equal(laneA.fenceFallbackCount, 1, "fallback count missed")
        T.falsy(laneA.failedFenceEdgeUntil, "benign fallback blacklisted edge")
        now = 2900; zx = 1.5; rt.updateTraversalAction(zb, { id = "f1" }, laneA, now)
        T.falsy(laneA.failedFenceEdgeUntil, "crossed fence blacklisted edge")

        local laneB = {}
        zx, now = 0.5, 3000
        rt.beginTraversalAction(zb, { id = "f2" }, laneB, sp)
        lockX = true
        rt.updateTraversalAction(zb, { id = "f2" }, laneB, 3900)
        rt.updateTraversalAction(zb, { id = "f2" }, laneB, 4000)
        rt.updateTraversalAction(zb, { id = "f2" }, laneB, 6500)
        T.truthy(laneB.failedFenceEdgeUntil and laneB.failedFenceEdgeUntil["0:0->1:0"] ~= nil, "same_side missed blacklist")
        lockX = false

        -- 2. Away bandage rip cooldown + bleeding bypass
        now = 10000
        local ripCalls = 0
        PNC.ProvisionScheduler = { Internal = { WorldHour = function() return 10 end } }
        PNC.ProvisionRuleRegistry = { Get = function() return { id = "bandage" } end }
        PNC.ProvisionEvaluator = { Evaluate = function() return { satisfied = false, incoming = 0, deficit = 1, onHand = 0 } end, BuildRequest = function() return { resourceKind = "medical" } end }
        PNC.SupplyMetrics = { Increment = function() end }
        PNC.HomeDutyService = { IsFollowing = TF, IsAtHome = function() return false end }
        PNC.WorldItemService = { RequestBandageRip = function() ripCalls = ripCalls + 1; return false, "no_cloth" end }
        T.load("ProjectHoomans", "server", "PNC/Provision/ProvisionScheduler/PNC_ProvisionScheduler_Processing.lua")
        local pRec = { id = "p1", presenceState = "live", health = { bleeding = false }, runtime = { provision = { incoming = {}, dirtyRules = {} } } }
        PNC.Registry = { Get = function() return pRec end }

        PNC.ProvisionScheduler.Internal.Process({ npcID = "p1", ruleID = "bandage" }); T.equal(ripCalls, 1, "first rip missed")
        now = now + 5000
        PNC.ProvisionScheduler.Internal.Process({ npcID = "p1", ruleID = "bandage" }); T.equal(ripCalls, 1, "cooldown ignored")
        pRec.health.bleeding = true
        PNC.ProvisionScheduler.Internal.Process({ npcID = "p1", ruleID = "bandage" }); T.equal(ripCalls, 2, "bleeding bypass missed")

        -- 3. Presence range_exit hysteresis + forceLive bypass + undirected bottleneck
        PNC.Registry = { IsLive = function(r) return r and r.presenceState == "live" end, GetLiveZombie = function() return nil end }
        PNC.PresenceAdmission = { Evaluate = TF }
        PNC.Presence = { Internal = { EnsureRuntime = function(r) r.runtime = r.runtime or {}; return r.runtime end, FindNearestPlayer = function() return { distSq = 4 } end, ResolveNetwork = function() return nil end } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Abstract.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        local mRec = { id = "m1", presenceState = "live", runtime = {} }
        PNC.Presence.Abstract(mRec, "range_exit")
        local okMat, matReason = PNC.Presence.ShouldMaterialize(mRec, { distSq = 4 })
        T.falsy(okMat, "materialized during hysteresis"); T.equal(matReason, "range_exit_hysteresis", "wrong hysteresis reason")
        now = now + 3500; T.truthy(PNC.Presence.ShouldMaterialize(mRec, { distSq = 4 }), "blocked after hysteresis")
        now = now + 100; mRec.presenceState = "live"; PNC.Presence.Abstract(mRec, "range_exit"); mRec.runtime.forceLive = true
        T.truthy(PNC.Presence.ShouldMaterialize(mRec, { distSq = 4 }), "forceLive did not bypass hysteresis")

        PNC.GroupNavigationService = { Internal = { GetCoordinator = function() return nil end } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Bottleneck.lua")
        T.truthy(PNC.GroupNavigationService.AcquirePassageSlot({ id = "a" }, nil, { fromX = 10, fromY = 20, toX = 11, toY = 20, fromZ = 0, toZ = 0 }, now))
        local gB, waitInfo = PNC.GroupNavigationService.AcquirePassageSlot({ id = "b" }, nil, { fromX = 11, fromY = 20, toX = 10, toY = 20, fromZ = 0, toZ = 0 }, now)
        T.falsy(gB, "reverse direction did not contend"); T.equal(waitInfo and waitInfo.holderId, "a", "unexpected holder")

        -- 4. RefreshMaterializationCandidates skips core promotions on useRegistryFallback tick
        local promoteQueries = 0
        local playerMock = { getX = function() return 0 end, getY = function() return 0 end }
        PNC.Core.ForEachPlayer = function(cb) cb(playerMock) end
        PNC.Registry.ForEach = function() end
        PNC.SpatialIndex = { NPCInitialized = false, QueryNPCs = function() return {} end, Rebuild = function() end }
        PNC.Persistence = { CoreProvider = {
            QueryPromotionCandidates = function() promoteQueries = promoteQueries + 1; return {} end,
            PromoteCoreActor = function() return nil end,
        } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Reconcile.lua")
        now = now + 5000
        PNC.Presence.RefreshMaterializationCandidates(now, false)
        T.equal(promoteQueries, 0, "core promotion ran during registry fallback tick")
    end)

    T.test("pilot_domain_boundaries", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")

        local function capture(path)
            local calls = {}
            local subscriptions = {}
            local originalRequire = require
            require = function(name)
                calls[#calls + 1] = name
                if name == "PsychopatzCore/Events/PC_EventBus" then
                    return {
                        subscribe = function(eventType, listener, owner)
                            subscriptions[#subscriptions + 1] = {
                                eventType = eventType,
                                listener = listener,
                                owner = owner,
                            }
                            return true
                        end,
                    }
                end
                if name == "PNC/Core/Events/PNC_EventDefinitions" then
                    return { NPC_INVENTORY_CHANGED = "inventory_changed" }
                end
                return true
            end
            local dirtyRecord
            PNC = {
                SupplyInventory = { Commands = {}, Queries = {} },
                NPCSupplyService = { Process = function() end },
                ProvisionEvaluator = {},
                ProvisionScheduler = {
                    MarkInventoryDirty = function(record)
                        dirtyRecord = record
                    end,
                },
                ProvisionPolicyService = {},
            }
            local loaded = T.load(path)
            require = originalRequire
            return calls, loaded, subscriptions, function() return dirtyRecord end
        end

        local supplyCalls, supply = capture(
            ROOT .. "server/PNC/Supply/PNC_Supply.lua"
        )
        local expectedSupply = {
            "PNC/Supply/PNC_SupplyRequest",
            "PNC/Supply/PNC_SupplyMetrics",
            "PNC/Supply/PNC_ItemUtility",
            "PNC/Supply/PNC_SupplyIndex",
            "PNC/Supply/PNC_SupplySelector",
            "PNC/Supply/PNC_StorageAccessPolicy",
            "PNC/Supply/PNC_SupplyInventory",
            "PNC/Supply/PNC_NPCSupplyService",
        }
        T.equal(#supplyCalls, #expectedSupply, "Supply require count")
        for index = 1, #expectedSupply do
            T.equal(supplyCalls[index], expectedSupply[index],
                "Supply require order " .. tostring(index))
        end
        T.equal(supply.Commands, PNC.SupplyInventory.Commands,
            "Supply command facade")
        T.equal(supply.Queries, PNC.SupplyInventory.Queries,
            "Supply query facade")

        local provisionCalls, provision, subscriptions, getDirtyRecord = capture(
            ROOT .. "server/PNC/Provision/PNC_Provision.lua"
        )
        local expectedProvision = {
            "PNC/Provision/PNC_ProvisionResolver",
            "PNC/Provision/PNC_ProvisionEvaluator",
            "PNC/Provision/PNC_ProvisionScheduler",
            "PNC/Provision/PNC_ProvisionPolicyService",
            "PsychopatzCore/Events/PC_EventBus",
            "PNC/Core/Events/PNC_EventDefinitions",
        }
        T.equal(#provisionCalls, #expectedProvision, "Provision require count")
        for index = 1, #expectedProvision do
            T.equal(provisionCalls[index], expectedProvision[index],
                "Provision require order " .. tostring(index))
        end
        T.equal(provision.Evaluator, PNC.ProvisionEvaluator,
            "Provision evaluator facade")
        T.equal(provision.Scheduler, PNC.ProvisionScheduler,
            "Provision scheduler facade")
        T.equal(#subscriptions, 1, "Provision inventory subscription count")
        T.equal(subscriptions[1].eventType, "inventory_changed",
            "Provision inventory subscription event")
        local changedRecord = { id = "event-npc" }
        subscriptions[1].listener(changedRecord)
        T.equal(getDirtyRecord(), changedRecord,
            "Provision inventory invalidation listener")

        local mutationSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations.lua"
        )
        mutationSource = mutationSource .. T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations/"
            .. "PNC_Inventory_Mutations_Delta.lua"
        )
        T.equal(mutationSource:find("PNC.ProvisionScheduler", 1, true), nil,
            "Inventory must not depend directly on Provision")
        if not mutationSource:find(
            "Events.emit(EventTypes.NPC_INVENTORY_CHANGED", 1, true
        ) then
            error("Inventory mutation event publisher missing")
        end

        local inventoryCalls = {}
        local stubEnsure = function() end
        local stubApplyDelta = function() end
        local stubAddItems = function() end
        local stubRemoveItems = function() end
        local stubRebuildCaches = function() end
        local stubCanAccept = function() end
        local stubGetPersistenceMode = function() end
        PNC = { Inventory = { Internal = {} } }
        local originalRequire = require
        require = function(name)
            inventoryCalls[#inventoryCalls + 1] = name
            PNC.Inventory.EnsureRecordInventory = stubEnsure
            PNC.Inventory.ApplyDelta = stubApplyDelta
            PNC.Inventory.AddItems = stubAddItems
            PNC.Inventory.RemoveItems = stubRemoveItems
            PNC.Inventory.RebuildCaches = stubRebuildCaches
            PNC.Inventory.CanAccept = stubCanAccept
            PNC.Inventory.GetPersistenceMode = stubGetPersistenceMode
            return true
        end
        T.load(ROOT .. "shared/PNC/Core/Inventory/PNC_Inventory.lua")
        require = originalRequire
        T.equal(PNC.Inventory.Commands.ApplyDelta, PNC.Inventory.ApplyDelta,
            "Inventory command compatibility")
        T.equal(PNC.Inventory.Commands.EnsureRecordInventory,
            PNC.Inventory.EnsureRecordInventory, "Inventory initialization command")
    end)

    T.test("player_assault_hostility_reaction", function()
        -- uses shared kernel T
        local player = { id = "player" }
        local provoked = 0
        local reactions = 0
        local lastSpec

        PNC = {
            Core = {
                Now = function() return 1000 end,
                ResolvePlayerByOnlineID = function(id)
                    return id == 7 and player or nil
                end,
                ResolvePlayerByUsername = function() return nil end,
            },
            CombatResolution = {},
            NPCWounds = {
                ApplyCombatDamage = function()
                    return true, {
                        outcome = "wounded",
                        healthState = "normal",
                        healthCurrent = 90,
                        healthMax = 100,
                        targetAlive = true,
                    }
                end,
            },
            Relationships = {
                ProvokeNeutralByPlayer = function(record)
                    provoked = provoked + 1
                    record.tacticalClass = "hostile"
                    return true, "changed"
                end,
            },
            SemanticCombatReactionService = {
                OnPlayerAssaultedNPC = function(record, targetPlayer, spec)
                    reactions = reactions + 1
                    T.equal(targetPlayer, player,
                        "assault reaction resolves the attacking player")
                    T.equal(record.tacticalClass, "hostile",
                        "reaction is emitted after neutral-to-hostile transition")
                    lastSpec = spec
                    return 1, "semantic_reaction_emitted"
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_NPC.lua"
        )

        local record = {
            id = "neutral",
            alive = true,
            tacticalClass = "neutral",
            x = 10,
            y = 20,
            z = 0,
            runtime = {},
            health = { state = "normal", current = 100, max = 100 },
        }
        local body = { isDead = function() return false end }

        local applied, reason = PNC.CombatResolution.ApplyNPCDamage(
            record,
            body,
            {
                attackerKind = "player",
                attackerOnlineID = 7,
                amount = 10,
                attackType = "melee",
                attackKind = "player_weapon_event",
                woundType = "laceration",
            }
        )

        T.truthy(applied, "player assault damage is committed")
        T.equal(reason, "hit_npc", "player assault uses normal NPC damage result")
        T.equal(provoked, 1, "neutral hostility transition runs once")
        T.equal(reactions, 1, "hostility transition emits one semantic reaction")
        T.equal(lastSpec.hostilityReason, "attacked_by_player",
            "semantic reaction is grounded in the assault cause")
        T.equal(lastSpec.attackType, "melee",
            "semantic reaction retains attack context")
    end)

    T.test("player_character_identity", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT =
            T.path("ProjectHoomans", "server", "PNC/")

        local function validatePersistedValue(value, seen)
            local valueType = type(value)
            local key
            local item
            if valueType == "nil"
                or valueType == "string"
                or valueType == "number"
                or valueType == "boolean"
            then
                return
            end
            if valueType ~= "table" or getmetatable(value) ~= nil then
                error("unsafe persisted value: " .. valueType)
            end
            seen = seen or {}
            if seen[value] then
                error("cycle in persisted identity data")
            end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe persisted identity key")
                end
                validatePersistedValue(item, seen)
            end
            seen[value] = nil
        end

        local globalData = {}
        local worldHour = 100
        local randomSequence = 0

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        function getGameTime()
            return {
                getYear = function()
                    return 1993
                end,
                getMonth = function()
                    return 8
                end,
                getDay = function()
                    return 1
                end,
                getWorldAgeHours = function()
                    return worldHour
                end,
            }
        end

        function getTimeInMillis()
            return math.floor(worldHour * 3600000)
        end

        function ZombRand()
            randomSequence = randomSequence + 1
            return randomSequence
        end

        local function makePlayer(accountIdentity, modData, options)
            local player = {}
            options = options or {}
            modData = modData or {}
            player.getUsername = function()
                return accountIdentity
            end
            player.getOnlineID = function()
                return options.onlineID or 1
            end
            player.getModData = function()
                return modData
            end
            player.getDisplayName = function()
                return options.displayName or accountIdentity
            end
            player.getDescriptor = function()
                return {
                    getForename = function()
                        return options.forename or "Test"
                    end,
                    getSurname = function()
                        return options.surname or "Survivor"
                    end,
                }
            end
            player.getX = function() return options.x or 10 end
            player.getY = function() return options.y or 20 end
            player.getZ = function() return options.z or 0 end
            player.isDead = function() return options.dead == true end
            player.getObjectName = function() return "Player" end
            return player, modData
        end

        T.load(T.path("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        PNC = {}
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT
            .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_Identity.lua")
        PNC.Identity.ApplyRecordIdentity =
            function(record, definition)
                record.identitySeed = 1
                record.identity = definition.identity
                    or { seed = 1, survivor = {} }
                record.name = definition.displayName
                    or definition.name or record.id
                record.archetypeID = definition.archetypeID or "General"
                record.isFemale = definition.isFemale == true
            end

        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductDefinitions.lua")
        T.load(SHARED_ROOT
            .. "Identity/PNC_PlayerCharacterTypes.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_RelationshipStates.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_RelationshipMath.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_SocialEventDefinitions.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Types.lua")
        T.load(SHARED_ROOT
            .. "Relationships/PNC_Relationships.lua")
        T.load(SHARED_ROOT .. "Persistence/PNC_Persistence.lua")

        PNC.Registry = {
            Data = {},
            DirtyByID = {},
            DirtyDomains = {},
        }

        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end

        function PNC.Registry.MarkDirty(record, domain)
            local id = tostring(record.id)
            if not PNC.Registry.DirtyByID[id] then
                record.recordRevision =
                    (tonumber(record.recordRevision) or 0) + 1
            end
            PNC.Registry.DirtyByID[id] = true
            PNC.Registry.DirtyDomains[id] =
                PNC.Registry.DirtyDomains[id] or {}
            PNC.Registry.DirtyDomains[id][domain] = true
            return true
        end

        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterDebug.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterService.lua")
        PNC.PlayerCharacters.Load()
        T.load(SERVER_ROOT .. "Social/PNC_ConductService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_RelationshipService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventDebug.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEncounterTracker.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventHooks.lua")

        local Service = PNC.PlayerCharacters
        local IdentityTypes = PNC.PlayerCharacterTypes
        local IdentityConstants = PNC.PlayerCharacterConstants

        -- 1. New registry defaults.
        local defaults = IdentityTypes.NewRegistry()
        T.equal(defaults.schemaVersion, 6, "registry schema")
        T.equal(defaults.revision, 0, "registry revision")
        T.equal(type(defaults.byUUID), "table", "registry UUID map")
        T.equal(type(defaults.byAccount), "table", "registry account map")
        T.equal(type(defaults.byAccountKey), "table", "registry account-key map")
        T.equal(type(defaults.uuidAliases), "table", "registry alias map")

        -- 2. New character record defaults.
        local defaultRecord = IdentityTypes.NewCharacterRecord({
            uuid = "char_default",
            accountIdentity = "Account",
            createdAt = 5,
        })
        T.equal(defaultRecord.status, "active", "character status")
        T.equal(defaultRecord.firstSeenAt, 5, "first seen default")
        T.equal(defaultRecord.diedAt, 0, "active diedAt")
        T.equal(defaultRecord.revision, 0, "character revision")
        T.equal(defaultRecord.conduct.scores.reliability, 0,
            "new character conduct neutral")
        T.equal(#defaultRecord.conduct.evidence, 0,
            "new character has no conduct evidence")
        local startingCompanionRecord = IdentityTypes.NewCharacterRecord({
            uuid = "char_starting_grant",
            accountIdentity = "Account",
            startingCompanions = {
                resolved = true,
                grants = {
                    PNC_HasBrother = {
                        status = "granted",
                        traitID = "PNC_HasBrother",
                        relationshipKind = "brother",
                        npcID = "npcCaseyRandom_0001",
                    },
                },
            },
        })
        T.truthy(startingCompanionRecord.startingCompanions.resolved,
            "starting companion collection remains resolved")
        T.equal(startingCompanionRecord.startingCompanions.grants.PNC_HasBrother.npcID,
            "npcCaseyRandom_0001", "starting companion identity preserved")

        Service.Load()
        local originalGenerator = Service.UUIDGenerator
        local generatedIndex = 0
        Service.UUIDGenerator = function()
            generatedIndex = generatedIndex + 1
            return "char_generated_" .. tostring(generatedIndex)
        end

        -- 3. Generation returns valid unique syntax.
        local generated = Service.GenerateUUID()
        T.truthy(IdentityTypes.IsValidUUID(generated), "generated UUID")

        -- 4. A collision is skipped without overwriting the existing record.
        globalData.PNC_PlayerCharacters = globalData.PNC_PlayerCharacters or {}
        local alice, aliceData = makePlayer("Alice", {}, {
            onlineID = 11,
            forename = "Alice",
        })
        local aliceUUID = Service.EnsureIdentity(alice, {
            worldAgeHours = 100,
            callback = "test_new",
        })
        local collisionCalls = 0
        Service.UUIDGenerator = function()
            collisionCalls = collisionCalls + 1
            if collisionCalls == 1 then return aliceUUID end
            return "char_after_collision"
        end
        T.equal(Service.GenerateUUID(), "char_after_collision",
            "collision retry")
        T.equal(Service.GetRegistryRecord(aliceUUID).accountIdentity,
            "Alice", "collision preserves owner")
        Service.UUIDGenerator = originalGenerator

        -- 5-6. Same object claim and repeated Ensure are idempotent.
        local registryRevision = Service.GetRegistrySnapshot().revision
        T.equal(Service.EnsureIdentity(alice, {
            worldAgeHours = 100,
        }), aliceUUID, "same survivor reuse")
        T.equal(Service.GetRegistrySnapshot().revision, registryRevision,
            "repeated ensure revision")

        -- A simultaneous same-account object cannot share the live UUID.
        local duplicatePlayer = makePlayer("Alice", {
            PNC_CharacterUUID = aliceUUID,
            PNC_CharacterIdentityVersion = 1,
        }, {
            onlineID = 19,
        })
        local duplicateValid, duplicateReason = Service.ValidateClaim(
            duplicatePlayer,
            aliceUUID
        )
        T.equal(duplicateValid, false, "duplicate binding rejected")
        T.equal(duplicateReason, "duplicate_live_binding",
            "duplicate binding reason")
        local duplicateUUID = Service.EnsureIdentity(duplicatePlayer, {
            worldAgeHours = 100,
        })
        T.falsy(duplicateUUID == aliceUUID, "duplicate object receives separate UUID")
        Service.Unbind(duplicatePlayer, "duplicate_test_complete")

        -- 7-8. Disconnect is active and reconnect reuses the mirror.
        T.truthy(Service.Unbind(alice, "disconnect", 101, true),
            "disconnect unbind")
        T.truthy(Service.IsCharacterActive(aliceUUID),
            "disconnect remains active")
        local reconnect = makePlayer("Alice", aliceData, {
            onlineID = 12,
            forename = "Alice",
        })
        worldHour = 102
        T.equal(Service.EnsureIdentity(reconnect, {
            worldAgeHours = worldHour,
            callback = "reconnect",
        }), aliceUUID, "reconnect UUID")

        -- 9-10. Death is correct and repeat notifications are idempotent.
        local historicalAliceKey = PNC.EntityRef.ForPlayerIdentity(
            "Alice",
            aliceUUID
        )
        T.truthy(PNC.Conduct.AddEvidence(
            historicalAliceKey,
            {
                id = "conduct:social:identity:historical:"
                    .. historicalAliceKey,
                eventID = "social:identity:historical",
                eventType = "saved_from_incapacitation",
                actorKey = historicalAliceKey,
                subjectKey = "npc:npc_identity_history_subject",
                createdAt = 102,
                effects = {
                    compassion = 8,
                    courage = 5,
                },
                strength = 1,
                decayPerDay = 0,
                permanent = true,
                visibility = "direct",
                shareable = true,
                tags = { identity_test = true },
            }
        ), "historical survivor conduct")
        local historicalConduct =
            PNC.Conduct.GetForPlayerCharacter(aliceUUID)
        T.equal(historicalConduct.scores.compassion, 8,
            "historical conduct score")

        local beforeDeath = Service.GetRegistrySnapshot().revision
        T.truthy(Service.MarkDead(reconnect, 103, "test_death"),
            "death marked")
        local afterDeath = Service.GetRegistrySnapshot().revision
        T.equal(afterDeath, beforeDeath + 1, "death registry revision")
        T.truthy(Service.IsCharacterDead(aliceUUID), "dead status")
        T.equal(Service.MarkDead(reconnect, 104, "duplicate"), false,
            "repeated death rejected")
        T.equal(Service.GetRegistrySnapshot().revision, afterDeath,
            "repeated death revision")

        -- 11-13. A new survivor gets a new UUID; history stays indexed.
        local newAlice, newAliceData = makePlayer("Alice", {}, {
            onlineID = 13,
            forename = "Alicia",
        })
        local newAliceUUID = Service.EnsureIdentity(newAlice, {
            worldAgeHours = 105,
            callback = "new_survivor",
        })
        T.falsy(newAliceUUID == aliceUUID, "new survivor UUID")
        T.truthy(Service.IsCharacterDead(aliceUUID),
            "old dead record preserved")
        local snapshot = Service.GetRegistrySnapshot()
        T.truthy(snapshot.byAccount.Alice[aliceUUID],
            "historical UUID indexed")
        T.truthy(snapshot.byAccount.Alice[newAliceUUID],
            "new UUID indexed")
        local newSurvivorConduct =
            PNC.Conduct.GetForPlayerCharacter(newAliceUUID)
        local retainedHistoricalConduct =
            PNC.Conduct.GetForPlayerCharacter(aliceUUID)
        T.equal(newSurvivorConduct.scores.compassion, 0,
            "new survivor does not inherit conduct")
        T.equal(#newSurvivorConduct.evidence, 0,
            "new survivor has no inherited evidence")
        T.equal(retainedHistoricalConduct.scores.compassion, 8,
            "dead survivor conduct retained")
        T.equal(#retainedHistoricalConduct.evidence, 1,
            "dead survivor evidence retained")

        -- A local single-player restart can lose the player ModData mirror. Reuse the
        -- matching active account character instead of silently minting a new UUID.
        T.truthy(Service.Unbind(newAlice, "restart_without_mirror"),
            "active character unbound for restart")
        local recoveredAlice, recoveredAliceData = makePlayer("Alice", {}, {
            onlineID = 14,
            forename = "Alicia",
        })
        T.equal(Service.EnsureIdentity(recoveredAlice, {
            worldAgeHours = 106,
            callback = "restart_without_mirror",
        }), newAliceUUID, "missing local mirror recovers active character")
        newAlice, newAliceData = recoveredAlice, recoveredAliceData

        -- 14-15. Another account cannot claim Alice's active UUID.
        local malloryData = {
            PNC_CharacterUUID = newAliceUUID,
            PNC_CharacterIdentityVersion = 1,
        }
        local mallory = makePlayer("Mallory", malloryData, {
            onlineID = 21,
        })
        T.equal(Service.ValidateClaim(
            mallory,
            newAliceUUID
        ), false, "cross-account validation")
        local malloryUUID = Service.EnsureIdentity(mallory, {
            worldAgeHours = 106,
        })
        T.falsy(malloryUUID == newAliceUUID, "cross-account replacement")
        T.equal(Service.GetRegistryRecord(newAliceUUID).accountIdentity,
            "Alice", "ownership unchanged")

        -- 16. A dead UUID claim is replaced for a live survivor.
        local deadClaimData = { PNC_CharacterUUID = aliceUUID }
        local deadClaimPlayer = makePlayer("Alice", deadClaimData, {
            onlineID = 14,
        })
        local deadReplacement = Service.EnsureIdentity(deadClaimPlayer, {
            worldAgeHours = 107,
        })
        T.falsy(deadReplacement == aliceUUID, "dead claim replacement")

        -- 17. An unknown valid-looking claim is not imported.
        local unknownData = { PNC_CharacterUUID = "char_untrusted" }
        local unknownPlayer = makePlayer("Unknown", unknownData, {
            onlineID = 31,
        })
        local unknownAssigned = Service.EnsureIdentity(unknownPlayer, {
            worldAgeHours = 108,
        })
        T.falsy(unknownAssigned == "char_untrusted", "unknown claim replacement")
        T.equal(Service.GetRegistryRecord("char_untrusted"), nil,
            "unknown claim not imported")

        -- 18. Malformed UUID claims fail validation and are replaced.
        local malformedData = { PNC_CharacterUUID = "not:a:uuid" }
        local malformedPlayer = makePlayer("Malformed", malformedData)
        T.equal(Service.ValidateClaim(
            malformedPlayer,
            malformedData.PNC_CharacterUUID
        ), false, "malformed validation")
        T.truthy(IdentityTypes.IsValidUUID(Service.EnsureIdentity(
            malformedPlayer,
            { worldAgeHours = 109 }
        )), "malformed replacement")

        -- 19-20. Missing account identity and online ID alone fail.
        local noAccount = makePlayer(nil, {}, { onlineID = 99 })
        T.equal(Service.EnsureIdentity(noAccount, {
            worldAgeHours = 110,
        }), nil, "missing account")
        T.equal(Service.GetEntityKey(noAccount), nil,
            "online ID is not identity")

        -- 21. Entity keys include both authoritative components.
        local newAliceKey = Service.GetEntityKey(newAlice, {
            worldAgeHours = 110,
        })
        T.equal(newAliceKey,
            "player:Alice:" .. newAliceUUID,
            "player entity key")

        -- 22. The registry and mirror survive a save/load rebind.
        T.truthy(Service.Save(), "identity registry save")
        Service.Loaded = false
        Service.ResetRuntimeBindings("test_reload")
        Service.Load()
        local loadedAlice = makePlayer("Alice", newAliceData, {
            onlineID = 15,
            forename = "Alicia",
        })
        T.equal(Service.EnsureIdentity(loadedAlice, {
            worldAgeHours = 111,
        }), newAliceUUID, "save/load entity identity")
        T.equal(Service.GetEntityKey(loadedAlice),
            newAliceKey, "save/load entity key")

        local npc = PNC.Types.NewRecord({
            id = "npc_identity_memory",
            displayName = "Identity Memory NPC",
            tacticalClass = "neutral",
            identity = { seed = 1, survivor = {} },
        })
        PNC.Registry.Data[npc.id] = npc
        local oldAliceKey = PNC.EntityRef.ForPlayerIdentity(
            "Alice",
            aliceUUID
        )
        T.truthy(PNC.Relationships.AddMemory(
            npc.id,
            oldAliceKey,
            {
                id = "memory_old_alice",
                type = "identity_history",
                aboutKey = oldAliceKey,
                createdAt = 100,
                approvalEffect = 10,
                respectEffect = 5,
                strength = 1,
                decayPerDay = 0,
                permanent = true,
                shareable = false,
                knowledgeSource = "experienced",
                tags = { identity_test = true },
            }
        ), "old identity memory")

        -- 23. New-survivor assignment never retargets old memories.
        T.truthy(npc.social.relationships[oldAliceKey] ~= nil,
            "old relationship remains")
        T.equal(npc.social.relationships[newAliceKey], nil,
            "new survivor inherits no relationship")

        -- 24-26. Identity work is isolated from every NPC revision domain.
        local npcRecordRevision = npc.recordRevision
        local npcPresenceRevision = npc.presenceRevision
        local npcSocialRevision = npc.social.revision
        Service.EnsureIdentity(loadedAlice, { worldAgeHours = 111 })
        T.equal(npc.recordRevision, npcRecordRevision,
            "NPC record revision isolated")
        T.equal(npc.presenceRevision, npcPresenceRevision,
            "NPC presence revision isolated")
        T.equal(npc.social.revision, npcSocialRevision,
            "NPC social revision isolated")

        -- 27. Meaningful registry changes increment both revision levels.
        local infoRecordBefore =
            Service.GetRegistryRecord(newAliceUUID)
        local registryBeforeInfo = Service.GetRegistrySnapshot().revision
        Service.Unbind(loadedAlice, "info_update")
        local movedAlice = makePlayer("Alice", newAliceData, {
            onlineID = 16,
            forename = "Alicia",
            x = 44,
        })
        Service.EnsureIdentity(movedAlice, { worldAgeHours = 112 })
        local infoRecordAfter = Service.GetRegistryRecord(newAliceUUID)
        T.truthy(infoRecordAfter.revision > infoRecordBefore.revision,
            "character info revision")
        T.truthy(Service.GetRegistrySnapshot().revision
            > registryBeforeInfo, "registry info revision")

        -- 28. Pure reads do not increment revisions.
        local readRevision = Service.GetRegistrySnapshot().revision
        Service.GetRegistryRecord(newAliceUUID)
        Service.GetCharacterUUID(movedAlice)
        Service.ResolveEntityKey(newAliceKey)
        Service.IsCharacterActive(newAliceUUID)
        T.equal(Service.GetRegistrySnapshot().revision, readRevision,
            "pure reads revision")

        -- 29-31. Normalization is idempotent, repairs byAccount, and drops bad data.
        local malformedRegistry = {
            schemaVersion = 99,
            revision = 4,
            byUUID = {
                char_valid = {
                    uuid = "wrong",
                    accountIdentity = "Repair",
                    status = "active",
                    createdAt = 1,
                },
                ["bad:key"] = {
                    accountIdentity = "Bad",
                },
                char_missing_account = {
                    status = "active",
                },
            },
            byAccount = {
                Wrong = { char_fake = true },
            },
        }
        local normalizedOnce =
            IdentityTypes.NormalizeRegistry(malformedRegistry)
        local normalizedTwice =
            IdentityTypes.NormalizeRegistry(normalizedOnce)
        T.truthy(Service.NormalizeRegistry(normalizedOnce).byUUID.char_valid
            ~= nil, "normalization callable")
        local function simpleEqual(left, right)
            local key
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            for key, _ in pairs(left) do
                if not simpleEqual(left[key], right[key]) then
                    return false
                end
            end
            for key, _ in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end
        T.truthy(simpleEqual(normalizedOnce, normalizedTwice),
            "normalization idempotent")
        T.truthy(normalizedOnce.byAccount.Repair.char_valid,
            "byAccount repaired")
        T.equal(normalizedOnce.byUUID["bad:key"], nil,
            "invalid UUID record discarded")
        T.equal(normalizedOnce.byUUID.char_missing_account, nil,
            "missing account record discarded")

        -- 32-33. An old save gets an empty registry; repeating migration is safe.
        local migrated = IdentityTypes.NormalizeRegistry({})
        T.equal(migrated.schemaVersion, 6, "old save migration")
        T.truthy(simpleEqual(
            migrated,
            IdentityTypes.NormalizeRegistry(migrated)
        ), "repeat registry migration")

        -- 34. Player social hooks now resolve the identity service automatically.
        local socialTarget = PNC.Types.NewRecord({
            id = "npc_identity_social",
            displayName = "Social Target",
            tacticalClass = "neutral",
            identity = { seed = 1, survivor = {} },
        })
        PNC.Registry.Data[socialTarget.id] = socialTarget
        local treatmentResult = PNC.SocialEventHooks.OnTreatmentCompleted(
            movedAlice,
            socialTarget,
            "Hand_L",
            {
                occurredAt = 113,
                actionID = "identity_test",
                woundType = "scratch",
            }
        )
        T.truthy(treatmentResult.ok, "player social identity resolution")
        T.truthy(socialTarget.social.relationships[newAliceKey] ~= nil,
            "social memory uses authoritative key")

        -- 35. Player events fail safely without authoritative account identity.
        T.equal(PNC.SocialEventHooks.OnTreatmentCompleted(
            noAccount,
            socialTarget,
            "Hand_R",
            {
                occurredAt = 114,
                actionID = "identity_failure",
            }
        ).ok, false, "social identity failure")

        -- 36. NPC-to-NPC Phase 2 processing is unchanged.
        local npcActor = PNC.Types.NewRecord({
            id = "npc_identity_actor",
            displayName = "NPC Actor",
            tacticalClass = "neutral",
            identity = { seed = 1, survivor = {} },
        })
        PNC.Registry.Data[npcActor.id] = npcActor
        T.truthy(PNC.SocialEvents.Emit({
            id = "social:identity:npc_to_npc",
            type = "treated_wound",
            actorKey = PNC.EntityRef.ForNPC(npcActor.id),
            targetKey = PNC.EntityRef.ForNPC(socialTarget.id),
            occurredAt = 130,
            sourceSystem = "wounds",
            context = {},
        }).ok, "NPC social event regression")

        -- 37-38 are executed separately by the repository runner:
        -- pnc_relationship_foundation_smoke.lua and pnc_social_events_smoke.lua.
        T.truthy(PNC.Relationships ~= nil, "Phase 1 loaded")
        T.truthy(PNC.SocialEvents ~= nil, "Phase 2 loaded")

        -- The lifecycle sweep clears a replaced object before rebinding its loaded
        -- survivor, avoiding a false duplicate-live assignment.
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterLifecycle.lua")
        local replacementObject = makePlayer("Alice", newAliceData, {
            onlineID = 17,
            forename = "Alicia",
            x = 44,
        })
        PNC.Core.ForEachPlayer = function(callback)
            callback(replacementObject)
        end
        PNC.PlayerCharacterLifecycle.LastPumpAt = nil
        PNC.PlayerCharacterLifecycle.Pump(999999, true)
        T.equal(Service.GetCharacterUUID(replacementObject),
            newAliceUUID, "player object replacement rebind")

        -- 39-40. Persisted registry is primitive-only and excludes runtime bindings.
        local persisted = Service.GetRegistrySnapshot()
        validatePersistedValue(persisted)
        T.equal(persisted.RuntimeByPlayer, nil,
            "runtime player bindings excluded")
        T.equal(persisted.RuntimeByUUID, nil,
            "runtime UUID bindings excluded")
        T.equal(persisted.runtime, nil, "runtime domain excluded")
        T.equal(
            persisted.schemaVersion,
            IdentityConstants.REGISTRY_SCHEMA_VERSION,
            "persisted registry schema"
        )
    end)

    T.test("player_damage_report_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local auditLines = {}
        PNC = {
            Const = {
                PLAYER_HIT_REPORT_COOLDOWN_MS = 80,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsRecordDebugEnabled = function(record)
                    return record and record.runtime
                        and record.runtime.debug == true or false
                end,
                LogRecordDebug = function(_, message)
                    auditLines[#auditLines + 1] = message
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_PlayerDamage.lua")

        local PlayerDamage = PNC.PlayerDamage
        local report, reason = PlayerDamage.Report.Create({
            id = "npc-1",
            attackerOnlineID = 12,
            bodyOnlineID = 77,
            bodyInstanceID = 991,
            bodyLease = "lease-1",
            weaponFullType = "Base.Axe",
            damage = 1.5,
            liveObject = {},
        })
        T.equal(reason, nil, "new report contract creation")
        T.equal(report.schemaVersion, 1, "new report is versioned")
        T.equal(report.id, "npc-1", "report target is a stable string ID")
        T.equal(report.attackerOnlineID, 12, "report player ID is numeric")
        T.equal(report.bodyInstanceID, "991", "body instance is a scalar ID")
        T.equal(report.damage, 1.5, "reported damage is normalized")
        T.equal(report.liveObject, nil, "report drops unknown runtime objects")

        local legacy = PlayerDamage.Report.Normalize({
            id = "legacy-npc",
            damage = "2.5",
            weaponFullType = "Base.Knife",
        })
        T.equal(legacy.schemaVersion, 1, "legacy reports normalize to v1")
        T.equal(legacy.damage, 2.5, "legacy numeric damage remains compatible")
        local rejected, rejectionReason = PlayerDamage.Report.Normalize({
            schemaVersion = 2,
            id = "npc-2",
        })
        T.equal(rejected, nil, "unsupported report version rejected")
        T.equal(rejectionReason, "unsupported_report_version",
            "unsupported version reason")
        rejected, rejectionReason = PlayerDamage.Report.Normalize({
            id = "npc-3",
            attackerOnlineID = "not-a-number",
        })
        T.equal(rejected, nil, "malformed authority identifier rejected")
        T.equal(rejectionReason, "invalid_report", "malformed field reason")

        local debugRecord = {
            id = string.rep("npc", 40),
            runtime = { debug = false },
        }
        T.equal(PlayerDamage.Internal.Audit(
            debugRecord, "client_request", "sent", "report_sent", 12,
            "Base.Axe", 1.5), false, "diagnostics are disabled by default")
        T.equal(#auditLines, 0, "disabled diagnostic does not log")
        debugRecord.runtime.debug = true
        T.equal(PlayerDamage.Internal.Audit(
            debugRecord, "client\n" .. string.rep("x", 100), "sent",
            "report_sent", 12, "Base.Axe", 1.5), true,
            "record debug enables the bounded diagnostic")
        T.contains(auditLines[1], "health.player_hit event=client",
            "diagnostic has a stable event signature")
        T.falsy(auditLines[1]:find("\n", 1, true),
            "diagnostic strips control characters")
        T.truthy(#auditLines[1] <= 600, "diagnostic fields are bounded")

        local admit = PlayerDamage.Internal.AdmitReportKey
        local playerLimit = PlayerDamage.Internal.ReportsPerPlayerLimit
        local trackingLimit = PlayerDamage.Internal.ReportTrackingLimit
        local index
        local admitted
        local capacityReason
        for index = 1, playerLimit do
            admitted = admit("player-1", "player-1:npc-" .. tostring(index), now)
            T.equal(admitted, true, "player report slot accepted " .. tostring(index))
        end
        admitted, capacityReason = admit("player-1", "player-1:npc-overflow", now)
        T.equal(admitted, false, "per-player report tracking is bounded")
        T.equal(capacityReason, "tracking_capacity", "per-player capacity reason")
        local duplicate, duplicateReason = admit(
            "player-1", "player-1:npc-1", now)
        T.equal(duplicate, false, "duplicate target remains rate limited")
        T.equal(duplicateReason, "rate_limited", "duplicate cooldown reason")
        admitted = admit("player-2", "player-2:npc-1", now)
        T.equal(admitted, true, "one player's ceiling does not block another")

        for index = 2, trackingLimit / playerLimit do
            local firstTarget = index == 2 and 2 or 1
            local targetIndex
            for targetIndex = firstTarget, playerLimit do
                local playerKey = "player-" .. tostring(index)
                admitted = admit(
                    playerKey,
                    playerKey .. ":npc-" .. tostring(targetIndex),
                    now
                )
                T.equal(admitted, true, "bounded report slot accepted")
            end
        end
        T.equal(PlayerDamage.Internal.ReportTracker.Count, trackingLimit,
            "global report queue has a fixed capacity")
        local count = 0
        local key
        for key in pairs(PlayerDamage.LastReportAt) do
            count = count + 1
        end
        T.equal(count, trackingLimit, "cooldown map is bounded by live queue slots")
        admitted, capacityReason = admit("player-overflow",
            "player-overflow:npc-1", now)
        T.equal(admitted, false, "global report capacity fails closed")
        T.equal(capacityReason, "tracking_capacity", "global capacity reason")

        now = now + 81
        admitted = admit("player-overflow", "player-overflow:npc-1", now)
        T.equal(admitted, true, "expired report slots are reclaimed")
        T.truthy(PlayerDamage.Internal.ReportTracker.Count < trackingLimit,
            "expired reports release bounded queue capacity")
        T.equal(PlayerDamage.LastReportAt["player-1:npc-1"], nil,
            "expired cooldown keys are removed")
    end)

    T.test("player_damage", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local CORE_ROOT = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()

        local now = 1000
        local records = {}
        local bodies = {}
        local broadcasts = 0

        ZombRand = function() return 0 end

        PNC = {
            Const = {
                TACTICAL_CLASS_COLONIST = "colonist",
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                DEFAULT_HP_MAX = 100,
                DEFAULT_ENGINE_BUFFER = 1000,
                INCAPACITATED_ENGINE_BUFFER = 1000,
                INCAPACITATED_HP = 1,
                INCAPACITATED_GRACE_MS = 1500,
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEBUG_COMBAT_HOLD_MS = 2500,
                PLAYER_HIT_DAMAGE_SCALE = 10,
                PLAYER_HIT_DAMAGE_MAX = 50,
                PLAYER_HIT_MELEE_RANGE = 3,
                PLAYER_HIT_RANGED_RANGE = 20,
                PLAYER_HIT_REPORT_COOLDOWN_MS = 80,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
                    return output
                end,
            },
            Identity = {
                NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
                MarkDirty = function() end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            BodyLifecycle = {
                CreateVanillaCorpse = function() end,
            },
            Network = {
                GetZombieOnlineID = function() return 77 end,
                BroadcastRecord = function() broadcasts = broadcasts + 1 end,
            },
        }

        T.load(ROOT .. "Base/PNC_Types.lua")
        T.load(ROOT .. "Health/PNC_Health.lua")
        T.load(ROOT .. "Health/PNC_NPCWounds.lua")
        require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution"
        T.load(ROOT .. "Health/PNC_PlayerDamage.lua")

        T.equal(PNC.Types.NormalizeTacticalClass("colonist"), "colonist", "colonist tactical class")
        T.equal(PNC.Types.NormalizeTacticalClass("companion"), "colonist", "legacy companion migration")
        T.equal(PNC.Types.NormalizeTacticalClass("friendly"), "colonist", "legacy friendly migration")
        T.equal(PNC.Types.NormalizeTacticalClass("neutral"), "neutral", "neutral tactical class")
        T.equal(PNC.Types.NormalizeTacticalClass("bandit"), "hostile", "hostile alias")
        T.equal(PNC.Types.NormalizeDefinition({ faction = "companion" }).tacticalClass, "colonist", "legacy definition migration")

        local function makeRecord(id, tacticalClass)
            return {
                id = id,
                tacticalClass = tacticalClass,
                presenceState = "live",
                alive = true,
                health = {
                    current = 100,
                    max = 100,
                    state = "normal",
                    lastDamageAt = 0,
                    recentDamageUntil = 0,
                    reviveProtectionUntil = 0,
                },
                runtime = {},
            }
        end

        local engineHealth = 1000
        local bodyModData = {
            PNC_NPC = true,
            PNC_UUID = "neutral_1",
            PNC_BodyLease = "lease_1",
        }
        local body = {
            getModData = function() return bodyModData end,
            getPersistentOutfitID = function() return 991 end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            setHealth = function(_, value) engineHealth = value end,
        }
        local weapon = {
            getFullType = function() return "Base.Axe" end,
            getMaxDamage = function() return 2 end,
            isRanged = function() return false end,
        }
        local player = {
            getOnlineID = function() return 12 end,
            getUsername = function() return "tester" end,
            getPrimaryHandItem = function() return weapon end,
            getSecondaryHandItem = function() return nil end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        records.neutral_1 = makeRecord("neutral_1", "neutral")
        bodies.neutral_1 = body
        local applied, reason = PNC.PlayerDamage.HandleClientReport(player, {
            id = "neutral_1",
            attackerOnlineID = 12,
            bodyOnlineID = 77,
            bodyInstanceID = 991,
            bodyLease = "lease_1",
            weaponFullType = "Base.Axe",
            damage = 1.5,
        })
        T.equal(applied, true, "neutral damage applied")
        T.equal(reason, "damaged", "neutral damage reason")
        T.equal(records.neutral_1.health.current, 85, "scaled neutral custom HP")
        T.equal(records.neutral_1.health.body.openWoundCount, 1, "player hit creates NPC body-part wound")
        T.equal(records.neutral_1.health.body.wounds.Head.type, "laceration", "player melee wound type")
        T.equal(engineHealth, 1000, "engine buffer restored")
        T.equal(broadcasts, 0,
            "player damage does not build a snapshot inline")
        T.equal(records.neutral_1.runtime.forceSyncEvent, "combat_damage",
            "player damage queues the coalesced combat snapshot")

        local colonist = makeRecord("colonist_1", "colonist")
        local legacyCompanion = makeRecord("legacy_1", "companion")
        local hostile = makeRecord("hostile_1", "hostile")
        records.hostile_1 = hostile
        bodies.hostile_1 = body
        T.equal(PNC.PlayerDamage.CanDamageRecord(colonist), false, "colonist protection")
        T.equal(PNC.PlayerDamage.CanDamageRecord(legacyCompanion), false, "legacy colonist protection")
        T.equal(PNC.PlayerDamage.CanDamageRecord(hostile), true, "hostile damage enabled")

        bodyModData.PNC_UUID = "hostile_1"
        T.equal(PNC.PlayerDamage.Apply(hostile, body, player, weapon, 1, "test"), true, "hostile hit applied")
        T.equal(hostile.health.current, 90, "hostile custom HP")

        bodyModData.PNC_UUID = "colonist_1"
        T.equal(PNC.PlayerDamage.Apply(colonist, body, player, weapon, 2, "test"), false, "colonist hit rejected")
        T.equal(colonist.health.current, 100, "colonist HP unchanged")

        now = 1200
        bodyModData.PNC_UUID = "neutral_1"
        local rejected, rejectedReason = PNC.PlayerDamage.HandleClientReport(player, {
            id = "neutral_1",
            attackerOnlineID = 999,
            weaponFullType = "Base.Axe",
            damage = 2,
        })
        T.equal(rejected, false, "spoofed attacker rejected")
        T.equal(rejectedReason, "attacker_mismatch", "spoofed attacker reason")

        now = 1300
        local staleOnlineBody, staleOnlineBodyReason =
            PNC.PlayerDamage.HandleClientReport(player, {
                id = "neutral_1",
                attackerOnlineID = 12,
                bodyOnlineID = 78,
                bodyInstanceID = 991,
                bodyLease = "lease_1",
                weaponFullType = "Base.Axe",
                damage = 1,
            })
        T.equal(staleOnlineBody, false, "stale online body ID rejected")
        T.equal(staleOnlineBodyReason, "online_id_mismatch",
            "stale online body reason")
        local staleBody, staleBodyReason = PNC.PlayerDamage.HandleClientReport(player, {
            id = "neutral_1",
            attackerOnlineID = 12,
            bodyOnlineID = 77,
            bodyInstanceID = 991,
            bodyLease = "stale_lease",
            weaponFullType = "Base.Axe",
            damage = 1,
        })
        T.equal(staleBody, false, "stale managed-body lease rejected")
        T.equal(staleBodyReason, "body_lease_mismatch", "stale lease reason")

        isServer = function() return true end
        records.neutral_1.runtime.bodyLease = "lease_1"
        local missingLease, missingLeaseReason = PNC.PlayerDamage.HandleClientReport(player, {
            id="neutral_1", attackerOnlineID=12, bodyOnlineID=77, weaponFullType="Base.Axe", damage=1,
        })
        T.equal(missingLease, false, "MP hit cannot identify a shell from online ID alone")
        T.equal(missingLeaseReason, "body_lease_mismatch")
        isServer = nil
        local validReport = {
            id = "neutral_1",
            attackerOnlineID = 12,
            bodyOnlineID = 77,
            bodyInstanceID = 991,
            bodyLease = "lease_1",
            weaponFullType = "Base.Axe",
            damage = 1,
        }
        isServer = function() return true end
        local afterLease, afterLeaseReason =
            PNC.PlayerDamage.HandleClientReport(player, validReport)
        T.equal(afterLease, true, "valid report after stale lease accepted")
        T.equal(afterLeaseReason, "damaged", "accepted report reason")
        isServer = nil
        T.equal(records.neutral_1.health.current, 75,
            "valid report applies server-scaled damage")
        local duplicate, duplicateReason =
            PNC.PlayerDamage.HandleClientReport(player, validReport)
        T.equal(duplicate, false, "duplicate report is rejected")
        T.equal(duplicateReason, "rate_limited", "duplicate report reason")

        local previousAuthority = PNC.Core.IsAuthority
        local healthBeforeClientRequest = records.neutral_1.health.current
        PNC.Core.IsAuthority = function() return false end
        local clientReport, clientReportReason =
            PNC.PlayerDamage.HandleClientReport(player, validReport)
        T.equal(clientReport, false, "client cannot admit a server hit report")
        T.equal(clientReportReason, "not_authority", "client report authority reason")
        local clientApply, clientApplyReason = PNC.PlayerDamage.Apply(
            records.neutral_1, body, player, weapon, 1, "client_call")
        T.equal(clientApply, false, "client cannot apply managed-body damage")
        T.equal(clientApplyReason, "not_authority", "client apply authority reason")
        T.equal(records.neutral_1.health.current, healthBeforeClientRequest,
            "client authority rejection leaves HP unchanged")
        PNC.Core.IsAuthority = nil
        local unavailableAuthority, unavailableAuthorityReason =
            PNC.PlayerDamage.HandleClientReport(player, validReport)
        T.equal(unavailableAuthority, false,
            "report admission fails closed without an authority service")
        T.equal(unavailableAuthorityReason, "not_authority",
            "missing report authority has an explicit reason")
        local applyWithoutAuthority, applyWithoutAuthorityReason =
            PNC.PlayerDamage.Apply(records.neutral_1, body, player, weapon,
                1, "missing_authority")
        T.equal(applyWithoutAuthority, false,
            "damage application fails closed without an authority service")
        T.equal(applyWithoutAuthorityReason, "not_authority",
            "missing application authority has an explicit reason")
        T.equal(records.neutral_1.health.current, healthBeforeClientRequest,
            "missing authority leaves HP unchanged")
        PNC.Core.IsAuthority = previousAuthority

        -- MP shove & unarmed BareHands + Z-float/range latency regressions
        do
            local prevServer = isServer
            isServer = function() return true end
            local bareHands = {
                getFullType = function() return "Base.BareHands" end,
                getMaxDamage = function() return 0.2 end,
                isRanged = function() return false end,
            }
            local unarmedPlayer = {
                getOnlineID = function() return 12 end,
                getUsername = function() return "tester" end,
                getPrimaryHandItem = function() return nil end,
                getSecondaryHandItem = function() return nil end,
                getUseHandWeapon = function() return bareHands end,
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
            records.neutral_1.runtime.bodyLease = "lease_1"
            bodyModData.PNC_UUID = "neutral_1"
            bodyModData.PNC_BodyLease = "lease_1"

            -- 1. Unarmed standing shove (Base.BareHands, damage=0, isShove=true) must NOT fail weapon_mismatch
            now = 3000
            local shoveOK, shoveReason = PNC.PlayerDamage.HandleClientReport(unarmedPlayer, {
                id = "neutral_1",
                attackerOnlineID = 12,
                bodyOnlineID = 77,
                bodyInstanceID = 991,
                bodyLease = "lease_1",
                weaponFullType = "Base.BareHands",
                damage = 0,
                isShove = true,
            })
            T.equal(shoveOK, true, "MP unarmed shove admitted: " .. tostring(shoveReason))
            T.equal(shoveReason, "shoved", "MP unarmed shove returns shoved reason")
            T.truthy((tonumber(bodyModData.PNC_PlayerHitReactionUntil) or 0) > now,
                "MP shove grants bounded hit-reaction grace lease")

            -- 2. Unarmed stomp (Base.BareHands, damage > 0) against downed/prone target applies damage cleanly
            now = 3200
            local savedIsOnFloor = body.isOnFloor
            body.isOnFloor = function() return true end
            local hpBeforeStomp = records.neutral_1.health.current
            local stompOK, stompReason = PNC.PlayerDamage.HandleClientReport(unarmedPlayer, {
                id = "neutral_1",
                attackerOnlineID = 12,
                bodyOnlineID = 77,
                bodyInstanceID = 991,
                bodyLease = "lease_1",
                weaponFullType = "Base.BareHands",
                damage = 1.0,
                isShove = true,
            })
            body.isOnFloor = savedIsOnFloor
            T.equal(stompOK, true, "MP unarmed stomp admitted: " .. tostring(stompReason))
            T.truthy(records.neutral_1.health.current < hpBeforeStomp, "MP unarmed stomp deals damage")

            -- 3. Slight MP Z float offset (0.25) and melee interpolation lag (3.5 tiles) are tolerated,
            --    while cross-floor (1.0) and excessive distance (5.0) remain rejected.
            local savedBodyX, savedBodyZ = body.getX, body.getZ
            body.getX = function() return 3.5 end
            body.getZ = function() return 0.25 end
            now = 3400
            local lagOK, lagReason = PNC.PlayerDamage.HandleClientReport(player, {
                id = "neutral_1",
                attackerOnlineID = 12,
                bodyOnlineID = 77,
                bodyInstanceID = 991,
                bodyLease = "lease_1",
                weaponFullType = "Base.Axe",
                damage = 1.0,
            })
            T.equal(lagOK, true, "MP melee lag tolerance admits 3.5-tile / 0.25-Z hit: " .. tostring(lagReason))

            body.getZ = function() return 1.0 end
            now = 3600
            local zReject, zRejectReason = PNC.PlayerDamage.HandleClientReport(player, {
                id = "neutral_1",
                attackerOnlineID = 12,
                bodyOnlineID = 77,
                bodyInstanceID = 991,
                bodyLease = "lease_1",
                weaponFullType = "Base.Axe",
                damage = 1.0,
            })
            T.equal(zReject, false, "cross-floor attack rejected")
            T.equal(zRejectReason, "out_of_range", "cross-floor reason is out_of_range")

            body.getX, body.getZ = savedBodyX, savedBodyZ
            isServer = prevServer
        end
    end)

    T.test("player_reaction", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local serverMode = false
        local clientOnly = false
        local sentCommand
        local hitReaction = ""
        local actionState = "idle"
        local ignoreMovement = false
        local reactionEvents = 0
        local legacyBumpWrites = 0
        local clientHandlers = {}

        isServer = function() return serverMode end

        local player = {
            getObjectName = function() return "Player" end,
            getOnlineID = function() return 12 end,
            getUsername = function() return "alice" end,
            getHitReaction = function() return hitReaction end,
            getActionStateName = function() return actionState end,
            setHitReaction = function(_, value) hitReaction = value end,
            reportEvent = function(_, event)
                T.equal(event, "washit", "unexpected reaction event")
                reactionEvents = reactionEvents + 1
                actionState = "hitreaction"
            end,
            setIgnoreMovement = function(_, value) ignoreMovement = value end,
            setBumpType = function() legacyBumpWrites = legacyBumpWrites + 1 end,
            setBumpFall = function() legacyBumpWrites = legacyBumpWrites + 1 end,
            setBumpStaggered = function() legacyBumpWrites = legacyBumpWrites + 1 end,
            setBlockMovement = function() legacyBumpWrites = legacyBumpWrites + 1 end,
        }

        local sourceNPC = {
            getOnlineID = function() return 88 end,
            getModData = function() return { PNC_UUID = "npc-88" } end,
        }

        PNC = {
            Const = {
                CMD_PLAYER_REACTION = "PlayerReaction",
                NPC_GROUNDED_COUNTER_STAGGER_DURATION_MS = 650,
                NPC_GROUNDED_COUNTER_STAGGER_TIMEOUT_MS = 1400,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return clientOnly end,
            },
            Network = {
                Internal = {
                    SendToPlayer = function(target, command, payload)
                        sentCommand = {
                            target = target,
                            command = command,
                            payload = payload,
                        }
                        return true
                    end,
                },
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, handler)
                        if command ~= nil then
                            clientHandlers[command] = handler
                        end
                        return true
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/PNC_PlayerReaction.lua"
        )
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Networking/PNC_ClientCombatCommands.lua"
        )

        T.truthy(PNC.PlayerReaction.StartCounterStagger(
            player,
            sourceNPC,
            { kind = "counter_stagger" }
        ), "singleplayer counter-stagger did not start")
        T.equal(hitReaction, "HitReaction", "singleplayer reaction was not applied")
        T.equal(reactionEvents, 1, "singleplayer reaction event count")
        T.equal(legacyBumpWrites, 0, "singleplayer used NPC bump fields")

        T.truthy(PNC.PlayerReaction.ApplyLocalCounterStagger(player, {
            kind = "counter_stagger",
            token = "counter-stagger:12:1000:1",
        }), "duplicate local reaction should be idempotent")
        T.equal(reactionEvents, 1, "duplicate local reaction retriggered animation")

        now = now + 1600
        PNC.PlayerReaction.Pump(now)
        T.equal(hitReaction, "", "singleplayer reaction did not release")
        T.falsy(ignoreMovement, "singleplayer reaction retained movement ownership")

        serverMode = true
        clientOnly = false
        sentCommand = nil
        now = now + 100
        T.truthy(PNC.PlayerReaction.StartCounterStagger(
            player,
            sourceNPC,
            { kind = "counter_stagger" }
        ), "multiplayer server did not dispatch reaction")
        T.truthy(sentCommand, "multiplayer server sent no command")
        T.equal(sentCommand.command, "PlayerReaction", "wrong multiplayer command")
        T.equal(sentCommand.payload.kind, "counter_stagger", "wrong multiplayer reaction kind")
        T.equal(sentCommand.payload.sourceNpcId, "npc-88", "missing source NPC identity")
        T.equal(hitReaction, "", "server mutated local player presentation")

        T.falsy(PNC.PlayerReaction.StartCounterStagger(
            player,
            sourceNPC,
            { kind = "counter_stagger" }
        ), "server stacked an active player reaction")

        serverMode = false
        clientOnly = true
        now = now + 1600
        getSpecificPlayer = function() return player end
        T.truthy(clientHandlers.PlayerReaction,
            "client command handler was not registered")
        PNC.PlayerReaction.Reset()
        clientHandlers.PlayerReaction(sentCommand.payload)
        T.equal(reactionEvents, 2, "owning client did not apply server reaction")
        T.falsy(PNC.PlayerReaction.ApplyLocalCounterStagger(player, {
            kind = "invalid",
            token = "invalid",
        }), "invalid reaction was accepted")

        now = now + 1600
        PNC.PlayerReaction.Pump(now)
        T.equal(hitReaction, "", "owning client reaction did not release")
        T.falsy(ignoreMovement, "owning client retained movement ownership")
        T.equal(legacyBumpWrites, 0, "owning client used NPC bump fields")
    end)

    T.test("player_roam", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Behaviors/PNC_Behavior_Roaming.lua"

        local now = 1000
        local visible = true
        local queryCount = 0
        local moveCount = 0
        local haltCount = 0
        local transitionCount = 0
        local arrivalAt
        local player = {
            x = 20,
            y = 0,
            z = 0,
        }

        function player:getX() return self.x end
        function player:getY() return self.y end
        function player:getZ() return self.z end
        function player:isAlive() return true end

        PNC = {
            Const = {
                JOB_ROAM = "Roam",
                ORDER_ROAM = "roam",
                ORDER_HOSTILE_ROAM = "hostile_roam",
                ROAM_MODE_AREA = "area",
                ROAM_MODE_PLAYER = "player",
                ROAM_DEFAULT_RADIUS = 8,
                ROAM_TARGET_RADIUS = 12,
                ROAM_REACHED_DISTANCE = 0.8,
                ROAM_PLAYER_TARGET_REFRESH_MS = 1000,
                ROAM_PLAYER_ARRIVAL_DISTANCE = 3,
                ROAM_PLAYER_AREA_RADIUS = 24,
                ROAM_PAUSE_MIN_MS = 5000,
                ROAM_PAUSE_MAX_MS = 12000,
                ROAM_THREAT_MOVING_SCAN_MS = 250,
                ROAM_THREAT_IDLE_SCAN_MS = 500,
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
                GetNearestPlayerPosition = function()
                    queryCount = queryCount + 1
                    return {
                        player = player,
                        x = player.x,
                        y = player.y,
                        z = player.z,
                    }
                end,
            },
            Perception = {
                CanSeeWorldObject = function()
                    return visible, visible and "clear" or "blocked"
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                end,
                HaltMovement = function()
                    haltCount = haltCount + 1
                end,
                MoveRecord = function(record, _, x, y, z, mode, distance, reason)
                    moveCount = moveCount + 1
                    record.lastMove = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        distance = distance,
                        reason = reason,
                    }
                end,
            },
            BehaviorTargeting = {
                ResolveRoamingEngageTarget = function()
                    return nil
                end,
            },
            BehaviorCombat = {
                TickEngage = function()
                    error("combat should not run without a target")
                end,
            },
            MobileGroupDirectorInternal = {
                WorldAge = function() return 42 end,
                EnterPlayerRoamArea = function(record, _, at)
                    transitionCount = transitionCount + 1
                    arrivalAt = at
                    record.orderSpec.roamMode = "area"
                    return true
                end,
            },
            BehaviorRegistry = {
                Register = function(_, tick)
                    PNC._roamingTick = tick
                end,
            },
            JobSystem = {
                RegisterOrder = function() end,
            },
            OrderSystem = {
                RegisterNormalizer = function() end,
            },
        }

        ZombRandFloat = function() return 0 end
        T.load(FILE)

        local record = {
            id = "player_roamer",
            factionID = "faction_mobile",
            x = 0,
            y = 0,
            z = 0,
            anchorX = 0,
            anchorY = 0,
            anchorZ = 0,
            runtime = {},
            orderSpec = {
                kind = "roam",
                roamMode = "player",
                moveMode = "walk",
                reachedDistance = 1.5,
            },
        }

        T.truthy(PNC._roamingTick(record, {}))
        T.equal(queryCount, 1, "initial player target query")
        T.equal(moveCount, 1, "initial player approach move")
        T.equal(record.lastMove.reason, "mobile_roam_to_player",
            "player approach reason")

        now = 1100
        player.x = 21
        T.truthy(PNC._roamingTick(record, {}))
        T.equal(queryCount, 1,
            "player target refresh is throttled between steering intervals")

        now = 2100
        T.truthy(PNC._roamingTick(record, {}))
        T.equal(queryCount, 2, "player target refresh after throttle interval")

        record.x = 20
        record.runtime = {}
        record.orderSpec.roamMode = "player"
        now = 2200
        visible = false
        T.truthy(PNC._roamingTick(record, {}))
        T.equal(transitionCount, 0,
            "hidden player does not end the approach phase")
        T.equal(haltCount, 0, "hidden player still receives an approach move")

        visible = true
        T.truthy(PNC._roamingTick(record, {}))
        T.equal(transitionCount, 1,
            "visible player at arrival distance enters area phase")
        T.equal(arrivalAt, 42,
            "player arrival uses world-age hours for the persistent timer")
        T.equal(moveCount, 4,
            "arrival transition does not issue another player path request")
    end)

    T.test("player_target_revalidation", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local factionAllows = false
        local stealthBlocks = false

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = { PRESENCE_CORPSE = "corpse" },
            Registry = {},
            Factions = {
                CanNPCTargetPlayer = function() return factionAllows end,
            },
            Stealth = {
                ShouldSuppressCompanionCombat = function() return stealthBlocks end,
                ShouldSuppressZombieAggro = function() return false end,
            },
        }

        require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution"

        local attacker = {
            id = "npc-1",
            alive = true,
            presenceState = "live",
        }
        local player = {
            isDead = function() return false end,
        }
        local rejected, reason = PNC.CombatResolution.ApplyTargetDamage(
            attacker,
            nil,
            { kind = "player", player = player },
            { damage = 10 }
        )
        T.falsy(rejected, "stale player target bypassed faction revalidation")
        T.equal(reason, "player_target_not_allowed",
            "stale player target returned the wrong rejection reason")

        factionAllows = true
        stealthBlocks = true
        rejected, reason = PNC.CombatResolution.ApplyTargetDamage(
            attacker,
            nil,
            { kind = "player", player = player },
            { damage = 10 }
        )
        T.falsy(rejected, "stealth player target bypassed combat suppression")
        T.equal(reason, "player_target_hidden",
            "stealth player target returned the wrong rejection reason")
    end)

    T.test("presence_admission", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Presence/PNC_PresenceAdmission.lua"

        local live = {}
        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
        }

        PNC = {
            Const = {
                MATERIALIZE_DISTANCE = 28,
                LIVE_BODY_MAX_GLOBAL = 4,
                LIVE_BODY_MAX_PER_PLAYER = 2,
            },
            Core = {
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                LogWarn = function() end,
            },
            Registry = {
                ForEachLive = function(callback)
                    for i = 1, #live do callback(live[i]) end
                end,
            },
        }

        T.load(FILE)

        local candidate = { id = "candidate", x = 1, y = 1 }
        local nearest = { player = player, distSq = 2 }
        T.truthy(PNC.PresenceAdmission.Evaluate(candidate, nearest),
            "empty live-body budget rejected a candidate")

        live[1] = { id = "near:1", x = 1, y = 0 }
        live[2] = { id = "near:2", x = 2, y = 0 }
        local allowed, reason = PNC.PresenceAdmission.Evaluate(candidate, nearest)
        T.truthy(allowed == false and reason == "player_live_body_cap",
            "per-player live-body cap was not enforced")

        live[2] = { id = "far:2", x = 100, y = 100 }
        T.truthy(PNC.PresenceAdmission.Evaluate(candidate, nearest),
            "far live bodies incorrectly consumed the per-player cap")
        live[3] = { id = "far:3", x = 110, y = 100 }
        live[4] = { id = "far:4", x = 120, y = 100 }
        allowed, reason = PNC.PresenceAdmission.Evaluate(candidate, nearest)
        T.truthy(allowed == false and reason == "global_live_body_cap",
            "global live-body cap was not enforced")

        live = {}
        T.truthy(PNC.PresenceAdmission.RegisterRule("threat_fixture",
            function(record)
                if record.blockedByThreat then
                    return false, "threat_blocked"
                end
                return true
            end
        ))
        candidate.blockedByThreat = true
        allowed, reason = PNC.PresenceAdmission.Evaluate(candidate, nearest)
        T.truthy(allowed == false and reason == "threat_blocked",
            "custom admission rule was not applied")
        T.truthy(PNC.PresenceAdmission.UnregisterRule("threat_fixture"),
            "custom admission rule was not removable")
    end)

    T.test("presence_interest_wake", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence.lua")
        local now = 1000
        local scheduled = 0
        local woken = 0
        local rebuildCalls = 0
        local rebuildForce

        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local record = {
            id = "npc_wake",
            x = 5,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
        }

        PNC = {
            Const = {
                MATERIALIZE_DISTANCE = 28,
                PRESENCE_INTEREST_REFRESH_MS = 250,
                PRESENCE_ABSTRACT = "abstract",
                SLOT_MS = 50,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                ForEachPlayer = function(callback)
                    callback(player)
                    callback(player)
                end,
            },
            Registry = {},
            SpatialIndex = {
                QueryNPCs = function() return { record } end,
                Rebuild = function(_, force)
                    rebuildCalls = rebuildCalls + 1
                    rebuildForce = force
                    return true
                end,
            },
            SimulationClock = {
                Wake = function(candidate, key, wakeAt)
                    T.truthy(candidate == record and key == "presence"
                        and wakeAt == now, "incorrect presence wake")
                    woken = woken + 1
                end,
            },
            Scheduler = {
                SLOT_MS = 50,
                Schedule = function(candidate, dueAt)
                    T.truthy(candidate == record and dueAt == now + 50,
                        "incorrect materialization schedule")
                    scheduled = scheduled + 1
                end,
            },
        }

        T.load(FILE)

        T.truthy(PNC.Presence.RefreshMaterializationCandidates(now, false) == 1,
            "nearby abstract NPC was not discovered")
        T.truthy(woken == 1 and scheduled == 1,
            "multiplayer player queries did not deduplicate the NPC wake")
        T.truthy(record.runtime.forcePresenceCheck == true,
            "presence force flag was not set")
        T.truthy(rebuildCalls == 1 and rebuildForce == false,
            "interest wake forced a duplicate spatial rebuild")

        now = 1100
        T.truthy(PNC.Presence.RefreshMaterializationCandidates(now, false) == 0,
            "interest wake throttle failed")
        T.truthy(scheduled == 1, "throttled wake scheduled duplicate work")
        T.truthy(rebuildCalls == 1,
            "throttled interest wake rebuilt the spatial index")
        now = 1250
        T.equal(PNC.Presence.RefreshMaterializationCandidates(now, false), 1,
            "expired wake stays discoverable until it is processed")
        T.equal(scheduled, 1, "refresh must not replace a due scheduler entry")
        T.equal(record.runtime.materializeWakeAt, 1050, "the original deadline remains due")
        record.runtime.materializeWakeAt = nil
        T.equal(PNC.Presence.RefreshMaterializationCandidates(now, true), 1,
            "interest may wake the NPC again after reconciliation consumes the wake")
        T.equal(scheduled, 2, "consumed wake can be scheduled again")
    end)

    T.test("presence_live_body_envelope", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local safetySource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_LiveBodySafety.lua"
        )
        T.truthy(safetySource:find("ForEachLive", 1, true),
            "live-body safety no longer uses the bounded live registry")
        T.falsy(safetySource:find("getZombieList", 1, true),
            "live-body safety introduced a world-zombie scan")
        T.falsy(safetySource:find("Registry.ForEach(", 1, true),
            "live-body safety introduced a full record-registry scan")

        local nearest = { distSq = 10 * 10 }
        local bodies = {}
        local behaviorSawBody = false
        local pathPumps = 0
        local abstractReasons = {}

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                LIVE_BODY_RETIRE_DISTANCE = 40,
                ORDER_FOLLOW = "follow",
            },
            Core = {
                Now = function() return 1000 end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (x1 or 0) - (x2 or 0)
                    local dy = (y1 or 0) - (y2 or 0)
                    return dx * dx + dy * dy
                end,
            },
            BehaviorCommon = {},
            BodyLifecycle = {
                IsStartupBodyCleanupComplete = function() return true end,
                IsRecordBodyLost = function() return false end,
            },
            Presence = {
                Internal = {
                    FindNearestPlayer = function() return nearest end,
                },
            },
        }

        T.load(ROOT .. "Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        local Presence = PNC.Presence
        local function record(state)
            return {
                id = "npc_envelope",
                alive = true,
                presenceState = state,
                x = 0, y = 0, z = 0,
                runtime = {},
            }
        end

        -- forceLive is an embodiment preference, never permission to create a shell
        -- outside player-owned live space.
        local forcedAbstract = record("abstract")
        forcedAbstract.runtime.forceLive = true
        T.truthy(Presence.ShouldMaterialize(
            forcedAbstract, { distSq = 10 * 10 }),
            "near forceLive did not materialize")
        T.falsy(Presence.ShouldMaterialize(
            forcedAbstract, { distSq = 29 * 29 }),
            "far forceLive materialized outside the materialization radius")
        nearest = nil
        T.falsy(Presence.ShouldMaterialize(forcedAbstract, nil),
            "forceLive materialized with no player")
        nearest = { distSq = 10 * 10 }

        -- The hard retirement envelope outranks forceLive and stale combat state.
        local forcedLive = record("live")
        forcedLive.runtime.forceLive = true
        T.falsy(Presence.ShouldAbstract(forcedLive, { distSq = 39 * 39 }),
            "near forceLive was retired")
        T.truthy(Presence.ShouldAbstract(forcedLive, { distSq = 40 * 40 }),
            "forceLive bypassed the hard retirement envelope")
        nearest = nil
        T.truthy(Presence.ShouldAbstract(forcedLive, nil),
            "forceLive survived with no player")
        nearest = { distSq = 10 * 10 }

        local combatLive = record("live")
        combatLive.runtime.target = { kind = "zombie", zombieId = 7 }
        T.falsy(Presence.ShouldAbstract(combatLive, { distSq = 30 * 30 }),
            "near combat target was retired")
        T.truthy(Presence.ShouldAbstract(combatLive, { distSq = 45 * 45 }),
            "combat target bypassed the hard retirement envelope")

        -- Local SP/splitscreen also respects the actual chunk-map edge. A tiny/debug
        -- 5x5-like 40-tile map must retire one chunk before its edge even though the
        -- NPC is well inside the generic 40-tile player-distance fence.
        local localPlayer = {
            getPlayerNum = function() return 0 end,
        }
        local localMap = {
            getWorldXMinTiles = function() return 0 end,
            getWorldXMaxTiles = function() return 40 end,
            getWorldYMinTiles = function() return 0 end,
            getWorldYMaxTiles = function() return 40 end,
        }
        isServer = function() return false end
        getCell = function()
            return {
                getChunkMap = function(_, index)
                    return index == 0 and localMap or nil
                end,
            }
        end
        local edgeLive = record("live")
        edgeLive.x = 32
        edgeLive.y = 20
        T.truthy(Presence.IsOutsideLiveBodyEnvelope(edgeLive, {
            player = localPlayer,
            distSq = 12 * 12,
        }), "local chunk-map edge did not retire the live shell")
        edgeLive.x = 31
        T.falsy(Presence.IsOutsideLiveBodyEnvelope(edgeLive, {
            player = localPlayer,
            distSq = 11 * 11,
        }), "safe local chunk-map interior retired the live shell")
        isServer = function() return true end

        -- Server fast-fence: do not wait for the normal 500ms presence cadence while
        -- a moving follower is already outside safe live space.
        PNC.Registry = {
            Data = {},
            GetLiveZombie = function(id) return bodies[id] end,
            RefreshLivePosition = function() end,
            ForEachLive = function(callback)
                for id, zombie in pairs(bodies) do
                    local rec = PNC.Registry.Data[id]
                    if rec and zombie then callback(rec, zombie, id) end
                end
            end,
        }
        PNC.Health = { Update = function() end }
        PNC.Stamina = { Update = function() end }
        PNC.BehaviorSystem = {
            Tick = function(_, zombie)
                behaviorSawBody = zombie ~= nil
            end,
        }
        PNC.PathService = {
            Pump = function()
                pathPumps = pathPumps + 1
            end,
        }
        PNC.Scheduler = {
            SLOT_MS = 50,
            GetCadence = function() return 100 end,
            Schedule = function() end,
        }
        PNC.SimulationClock = {
            IsDue = function()
                -- Presence/path are deliberately not due. The hard envelope must not
                -- depend on the ordinary simulation-clock lane.
                return false
            end,
        }
        PNC.SimulationLOD = {
            GetPresenceInterval = function() return 500 end,
            GetVitalsInterval = function() return 1000 end,
            GetDecisionInterval = function() return 100 end,
            GetPathInterval = function() return 100 end,
        }
        PNC.Network = {
            BroadcastRecord = function() end,
            QueuePeriodicRoster = function() end,
        }
        PNC.SpatialIndex = { UpdateNPC = function() end }
        PNC.Animation = {}
        PNC.Server = { Internal = {} }

        Presence.Abstract = function(rec, reason)
            abstractReasons[#abstractReasons + 1] = reason
            rec.presenceState = "abstract"
            bodies[rec.id] = nil
            return true
        end

        -- Global safety sweep must not depend on the NPC's own scheduler cadence.
        T.load(ROOT .. "Presence/PNC_Presence/PNC_Presence_Reconcile.lua")
        local swept = record("live")
        swept.id = "npc_global_sweep"
        swept.runtime.forceLive = true
        PNC.Registry.Data[swept.id] = swept
        bodies[swept.id] = { id = "sweep_body" }
        nearest = { distSq = 80 * 80 }
        T.equal(Presence.RetireUnsafeLiveBodies(1000, true), 1,
            "global safety sweep did not retire far live body")
        T.equal(swept.presenceState, "abstract",
            "global safety sweep left body live")
        T.equal(bodies[swept.id], nil,
            "global safety sweep left live registry body")
        T.equal(Presence.RetireUnsafeLiveBodies(1050, false), 0,
            "global safety sweep ignored its cadence bound")

        -- If the engine temporarily refuses removal, the record/registry body stays
        -- live for retry but the current behavior tick must still receive nil so it
        -- cannot issue another native path toward the unload boundary.
        local retryRecord = record("live")
        retryRecord.id = "npc_failed_retire"
        local retryBody = { id = "retry_body" }
        PNC.Registry.Data[retryRecord.id] = retryRecord
        bodies[retryRecord.id] = retryBody
        nearest = { distSq = 80 * 80 }
        local successfulAbstract = Presence.Abstract
        Presence.Abstract = function() return false end
        T.equal(Presence.EnforceLiveBodyEnvelope(retryRecord, retryBody), nil,
            "failed retirement exposed unsafe body to behavior/pathing")
        T.equal(bodies[retryRecord.id], retryBody,
            "failed retirement discarded the body needed for cleanup retry")
        Presence.Abstract = successfulAbstract
        bodies[retryRecord.id] = nil

        abstractReasons = {}
        local live = record("live")
        live.id = "npc_server_fence"
        live.runtime.forceLive = true
        live.runtime.nearestPlayerDistSq = 100
        live.nextThinkAt = 0
        PNC.Registry.Data[live.id] = live
        bodies[live.id] = { id = "body" }
        nearest = { distSq = 80 * 80 }

        T.load(T.path(
            "ProjectHoomans",
            "server",
            "PNC/Server/Server/PNC_Server_RecordProcessing.lua"
        ))
        PNC.Server.Internal.ProcessRecord(live, 1000)

        T.equal(live.presenceState, "abstract",
            "server fast-fence left far live body embodied")
        T.equal(abstractReasons[1], "live_body_safety_envelope",
            "server fast-fence used wrong retirement reason")
        T.falsy(behaviorSawBody,
            "behavior received the retired IsoZombie after safety abstraction")
        T.equal(pathPumps, 0,
            "pathing pumped a body after hard-envelope retirement")
    end)

    T.test("presence_reconcile_materialize", function()
        --[[
            Nearby abstract NPC materialization through the production decision path.

            This is intentionally different from the position-recovery test: it does
            not call Presence.Materialize directly. It starts with an abstract record,
            lets the real Reconcile -> ShouldMaterialize decision run, and verifies
            that the body is created and registered.
        ]]
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local now = 1000
        local nearby = { distSq = 4 }
        local spawnCount = 0
        local registered = {}
        local broadcastCount = 0
        local behaviorTickCount = 0
        local pathPumpCount = 0
        local scheduleCount = 0
        local deferPresenceForHandoff = false

        local body = {
            DoZombieStats = function() end,
            setUseless = function() end,
        }

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local square = {
            isFree = function() return true end,
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isVehicleIntersecting = function() return false end,
            hasFloor = function() return true end,
            getObjects = function() return makeList({}) end,
            getChunk = function() return { loaded = true } end,
        }

        getCell = function()
            return {
                getGridSquare = function() return square end,
            }
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MATERIALIZE_DISTANCE = 40,
                ABSTRACT_DISTANCE = 50,
                ABSTRACT_NEAR_DISTANCE = 80,
                MATERIALIZE_CHUNK_SETTLE_MS = 0,
                MATERIALIZE_CHUNK_RETRY_MS = 250,
                MATERIALIZE_NEIGHBOR_RADIUS = 1,
                MATERIALIZE_SAFE_RADIUS = 8,
                MATERIALIZE_MAX_PER_TICK = 10,
                LIVE_BODY_ADMISSION_RETRY_MS = 1000,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return dx * dx + dy * dy
                end,
                GetNearestPlayerPosition = function() return nearby end,
                LogWarn = function() end,
                LogRecordDebug = function() end,
            },
            Registry = {
                GetLiveZombie = function(id) return registered[id] end,
                RegisterLiveZombie = function(record, zombie)
                    registered[record.id] = zombie
                end,
                MarkDirty = function() end,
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
            BehaviorSystem = {
                Tick = function(record)
                    behaviorTickCount = behaviorTickCount + 1
                    if record.id == "abstract_follow_handoff"
                        or record.id == "abstract_follow_vehicle_guard"
                    then
                        record.runtime = record.runtime or {}
                        record.runtime.abstractFollowMaterializeRequested = true
                        record.runtime.abstractFollowOwnsForceLive = true
                        record.runtime.forceLive = true
                        record.runtime.forcePresenceCheck = true
                    end
                end,
            },
            PathService = {
                Pump = function() pathPumpCount = pathPumpCount + 1 end,
            },
            Network = {
                BroadcastRecord = function() broadcastCount = broadcastCount + 1 end,
            },
            BodyLifecycle = {
                IsStartupBodyCleanupComplete = function() return true end,
                HasPendingHuskForRecord = function() return false end,
                CleanupRecordShells = function() return 0 end,
                SpawnLiveBody = function()
                    spawnCount = spawnCount + 1
                    return body
                end,
                ClearEngineInvulnerability = function() return true end,
            },
            SimulationClock = {
                Wake = function() end,
                IsDue = function(_, key)
                    if key == "presence" and deferPresenceForHandoff then
                        return false
                    end
                    return true
                end,
            },
            Scheduler = {
                Schedule = function() scheduleCount = scheduleCount + 1 end,
                GetCadence = function() return 100 end,
            },
            Server = { Internal = {} },
        }

        T.load(ROOT .. "Pathing/PNC_TraversalQuery.lua")
        T.load(ROOT .. "Presence/PNC_MaterializationSafety.lua")
        T.load(ROOT .. "Presence/PNC_Presence.lua")
        T.load(T.path(
            "ProjectHoomans",
            "server",
            "PNC/Server/Server/PNC_Server_RecordProcessing.lua"
        ))

        -- Use the real presence position module, but make the player lookup explicit
        -- so this test isolates the decision/materialization path from the spatial
        -- index implementation.
        PNC.Presence.Internal.FindNearestPlayer = function()
            return nearby
        end

        local function assertMaterialized(record, message)
            PNC.Presence.Reconcile(record)
            T.equal(record.presenceState, "live", message .. ": presence state")
            T.equal(record.runtime.lifecycle.phase, "live",
                message .. ": lifecycle phase")
            T.equal(registered[record.id], body, message .. ": registry body")
        end

        local ordinary = {
            id = "nearby_abstract",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
        }
        assertMaterialized(ordinary, "ordinary nearby abstract NPC")

        local legacy = {
            id = "nearby_legacy_force_abstract",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = { forceAbstract = true },
        }
        assertMaterialized(legacy, "legacy forceAbstract nearby NPC")

        T.equal(spawnCount, 2, "nearby reconcile spawned exactly one body per NPC")
        T.equal(broadcastCount, 2, "nearby materialization broadcast each transition")

        local scheduled = {
            id = "nearby_scheduler_path",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
            nextThinkAt = 0,
        }
        PNC.Server.Internal.ProcessRecord(scheduled, now)
        T.equal(scheduled.presenceState, "live",
            "server ProcessRecord materialized nearby abstract NPC")
        T.equal(scheduled.runtime.lifecycle.phase, "live",
            "server ProcessRecord left live lifecycle")
        T.equal(registered[scheduled.id], body,
            "server ProcessRecord registered materialized body")
        T.equal(behaviorTickCount, 1, "server ProcessRecord ran behavior tick")
        T.equal(pathPumpCount, 1, "server ProcessRecord ran live path lane")
        T.equal(scheduleCount, 1, "server ProcessRecord rescheduled the record")

        -- Regression for the real abstract-follow failure: the follower requests its
        -- live body from inside Behavior.Tick, after the normal presence pass has
        -- already happened. ProcessRecord must reconcile that same tick rather than
        -- leaving the record abstract until a later cold cadence/interest scan.
        deferPresenceForHandoff = true
        local handoff = {
            id = "abstract_follow_handoff",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
            nextThinkAt = 0,
        }
        PNC.Server.Internal.ProcessRecord(handoff, now)
        T.equal(handoff.presenceState, "live",
            "abstract follow handoff materialized in the same server tick")
        T.equal(registered[handoff.id], body,
            "abstract follow handoff registered its live body")
        T.equal(scheduleCount, 2,
            "abstract follow handoff used one final scheduler entry")

        -- The same post-behavior path must not materialize a reserved vehicle
        -- passenger, even if a generic follow wake flag is present.
        local passenger = {
            id = "abstract_follow_vehicle_guard",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = {
                vehiclePassenger = { active = true, vehicleId = "vehicle:7", seat = 1 },
            },
            nextThinkAt = 0,
        }
        local passengerSpawnCount = spawnCount
        PNC.Server.Internal.ProcessRecord(passenger, now)
        T.equal(passenger.presenceState, "abstract",
            "abstract vehicle passenger remained bodyless during handoff")
        T.equal(spawnCount, passengerSpawnCount,
            "abstract vehicle passenger did not spawn a live body")
        deferPresenceForHandoff = false

        local locked = {
            id = "nearby_hard_abstract",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 10,
            z = 0,
            runtime = { hardAbstract = true },
        }
        PNC.Presence.Reconcile(locked)
        T.equal(locked.presenceState, "abstract",
            "explicit hard abstraction remains bodyless")
        T.equal(spawnCount, 4, "hard abstraction did not spawn a body")
    end)

    T.test("presence_registry_fallback", function()
        -- Relog-interest integration contract.
        --
        -- The fast spatial query is intentionally empty. The registry still contains
        -- a nearby abstract NPC, so the production interest pass must discover it,
        -- wake it, and schedule it without relying on a debug/direct materialize call.
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local scheduled = 0
        local woken = 0
        local rebuilds = 0
        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local record = {
            id = "relog_nearby_abstract",
            x = 5,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
        }

        PNC = {
            Const = {
                MATERIALIZE_DISTANCE = 28,
                PRESENCE_INTEREST_REFRESH_MS = 250,
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_LIVE = "live",
                PRESENCE_CORPSE = "corpse",
                ABSTRACT_DISTANCE = 40,
                ABSTRACT_NEAR_DISTANCE = 60,
                MATERIALIZE_CHUNK_RETRY_MS = 250,
                MATERIALIZE_CHUNK_SETTLE_MS = 0,
                MATERIALIZE_SAFE_RADIUS = 8,
                MATERIALIZE_NEIGHBOR_RADIUS = 1,
                MATERIALIZE_MAX_PER_TICK = 10,
                LIVE_BODY_ADMISSION_RETRY_MS = 1000,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return dx * dx + dy * dy
                end,
                ForEachPlayer = function(callback) callback(player) end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            Registry = {
                ForEach = function(callback) callback(record) end,
            },
            SpatialIndex = {
                NPCInitialized = true,
                QueryNPCs = function() return {} end,
                Rebuild = function()
                    rebuilds = rebuilds + 1
                    PNC.SpatialIndex.NPCInitialized = true
                    return true
                end,
            },
            SimulationClock = {
                Wake = function(candidate, key, wakeAt)
                    T.truthy(candidate == record and key == "presence"
                        and wakeAt == now, "registry fallback woke the wrong record")
                    woken = woken + 1
                end,
            },
            Scheduler = {
                SLOT_MS = 50,
                Schedule = function(candidate, dueAt)
                    T.truthy(candidate == record and dueAt == now + 50,
                        "registry fallback scheduled the wrong wake")
                    scheduled = scheduled + 1
                end,
            },
        }

        -- Alias the harness loader so the verifier does not mistake its member name
        -- for Lua 5.2's global load(string) API.
        local loadSource = T.load
        loadSource("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence.lua")

        T.equal(PNC.Presence.RefreshMaterializationCandidates(now, true), 1,
            "registry fallback did not discover nearby abstract NPC")
        T.equal(woken, 1, "registry fallback did not wake nearby abstract NPC")
        T.equal(scheduled, 1, "registry fallback did not schedule nearby abstract NPC")
        T.truthy(record.runtime.forcePresenceCheck == true,
            "registry fallback did not mark presence for reconciliation")
        T.equal(rebuilds, 1, "interest pass did not rebuild before querying")

        -- Simulate a later stale-index window after the relog pass. The periodic
        -- bounded registry reconciliation must still recover the record.
        record.runtime.materializeWakeAt = nil
        now = 16100
        T.equal(PNC.Presence.RefreshMaterializationCandidates(now, true), 1,
            "periodic registry fallback did not recover stale index")
        T.equal(woken, 2, "stale-index recovery did not wake the record")
        T.equal(scheduled, 2, "stale-index recovery did not schedule the record")
    end)
end)

return T.finish("presence_body.presence_body_golf")
