local T = require "tests/support/test"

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

