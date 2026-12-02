local T = require "tests/support/test"

local now, TF = 1000, function() return true end
local function sq(x, y, z, o)
    o = o or {}
    return {
        getX = function() return x end, getY = function() return y end, getZ = function() return z or 0 end,
        getBuilding = function() return o.b end, getRoom = function() return o.r end,
        isOutside = function() return o.r == nil end, isFree = function() return o.f ~= false end,
        isSolid = function() return o.s == true end, isSolidTrans = function() return o.st == true end,
        hasFloor = function() return o.fl ~= false end, isBlockedTo = function() return false end,
        getHoppable = function(_, n) return n and o.hN or (not n and o.hW or nil) end,
        getWindow = function() return o.win end, getObjects = function() return o.obj end,
    }
end

-- 1. IsFence rejects window frames; suppressed windows ignored
local function props(m) return { get = function(_, k) return m[k] end, has = function(_, k) return m[k] == true end, Is = function(_, k) return m[k] == true end } end
PNC = {
    Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract", MATERIALIZE_DISTANCE = 28 },
    Core = { Now = function() return now end, DeepCopy = function(v) return v end, DistanceSq = function(a, b, c, d) return (c - a) ^ 2 + (d - b) ^ 2 end },
}
local L = T.load
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal.lua")
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Objects.lua")
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences.lua")
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Passages.lua")

local wf1 = { _type = "IsoWindowFrame", getWindowFrameDirection = function() return "NS" end, isWindowFrame = function(_, d) assert(d ~= nil, "1 arg") return true end, isHoppable = TF }
local wf2 = { isHoppable = TF, getProperties = function() return props({ WindowN = true, HoppableN = true }) end }
local realF = { isHoppable = TF, getProperties = function() return props({ FenceTypeLow = "Wood" }) end }
local origInstanceof = _G.instanceof
_G.instanceof = function(obj, className)
    return type(obj) == "table" and obj._type == className
end
T.falsy(PNC.TraversalQuery.IsFence(wf1), "isWindowFrame")
T.falsy(PNC.TraversalQuery.IsFence(wf2), "WindowN")
T.truthy(PNC.TraversalQuery.IsFence(realF), "real fence")
_G.instanceof = origInstanceof

local rm = { getID = function() return 9 end }
local wObj = { isHoppable = TF }
local grid = { ["5:5"] = sq(5, 5, 0, { r = rm, win = wObj }), ["5:6"] = sq(5, 6, 0, { hN = wf2 }), ["6:5"] = sq(6, 5, 0, { r = rm }) }
getCell = function() return { getGridSquare = function(_, x, y) return grid[x .. ":" .. y] end } end
L("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/PNC_EnginePathPlanner_Context_Passage.lua")
PNC.TraversalQuery.IsWindow = function(o) return o == wObj end
local up = PNC.EnginePathPlanner.Internal.GetUpcomingPathPassage(
    { getX = function() return 5.5 end, getY = function() return 5.5 end, getZ = function() return 0 end,
      getForwardDirection = function() return { getX = function() return 0 end, getY = function() return 1 end } end },
    { requestX = 6.5, requestY = 5.5, activeSubGoalKind = "indoor_egress_door" }
)
T.falsy(up, "suppressed window / indoor-outdoor wall")

-- 2. Late cross extends deadline, grace holds watchdog
local zx, zy, zv = 0.5, 0.5, { PNCLegacyClimbFenceStarted = true }
local zb = {
    getX = function() return zx end, getY = function() return zy end, getZ = function() return 0 end,
    setX = function(_, v) zx = v end, setY = function(_, v) zy = v end, setZ = function() end,
    getVariableString = function(_, k) return zv[k] and tostring(zv[k]) or nil end,
    getVariableBoolean = function(_, k) return zv[k] == true end,
    getCurrentStateName = function() return "bumped" end, getActionStateName = function() return "bumped" end,
    setVariable = function(_, k, v) zv[k] = v end, clearVariable = function(_, k) zv[k] = nil end, reportEvent = function() end,
}
PNC.Cell, PNC.PathService = {}, {}
PNC.ActorControl = { IsPuppetOwned = TF, CanWrite = TF, NoteBlocked = function() end }
PNC.Animation = { RequestBump = TF, FinishBump = TF, AcquireDirectMotionControl = TF, HoldDirectMotionControl = TF, ReleaseDirectMotionControl = function() end }
local releasedRec
PNC.GroupNavigationService = { ReleasePassageSlot = function(r) releasedRec = r; return true end }
local PB = "PNC/Core/Pathing/"
L("ProjectHoomans", "shared", PB .. "PNC_TraversalAction.lua")
L("ProjectHoomans", "shared", PB .. "PNC_PathService/PNC_PathService_TraversalRuntime.lua")
L("ProjectHoomans", "shared", PB .. "PNC_PathService/Motion/PNC_PathService_MotionPassage.lua")
L("ProjectHoomans", "shared", PB .. "PNC_PathService/Lane/PNC_PathService_Lane_TraversalStatus.lua")
local rt = PNC.PathService.Internal
rt.Core, rt.describeGoal, rt.syncRecordPosition = PNC.Core, function() return "g" end, function() end
T.equal(rt.TraversalRuntime.getTraversalPhase(zb), "transfer", "PNCLegacyClimbFenceStarted")
zv.PNCLegacyClimbFenceStarted = nil
local rec, lane = { id = "w1", runtime = {} }, {}
rec.runtime.pathing = lane
rt.beginTraversalAction(zb, rec, lane, { kind = "fence_climb", anim = "A", startAnim = "S", endAnim = "E",
    upDurationMs = 850, crossingDurationMs = 560, finishHoldMs = 320, travelDurationMs = 600, fromX = 0.5, fromY = 0.5, fromZ = 0, toX = 1.5, toY = 0.5, toZ = 0 })
local origHard = lane.traversalAction.hardFinishAt
now = 2100; rt.updateTraversalAction(zb, rec, lane, now)
rt.updateTraversalAction(zb, rec, lane, 2160)
T.truthy(lane.traversalAction.hardFinishAt > origHard, "hardFinishAt not extended")
T.falsy(PNC.PathService.GetMovementRecoveryState(rec, zb, lane.traversalAction.hardFinishAt + 200).forceRecovery, "grace")
T.truthy(PNC.PathService.GetMovementRecoveryState(rec, zb, lane.traversalAction.hardFinishAt + 1600).forceRecovery, "after grace")
now = lane.traversalAction.hardFinishAt + 10
rt.updateTraversalAction(zb, rec, lane, now)
T.equal(zx, 1.5, "timedOut landing"); T.equal(releasedRec, rec, "slot released")

-- 3. InvalidateEdgeCache + z=1 amenities + wait snap
local function list(a) return { size = function() return #a end, get = function(_, i) return a[i + 1] end } end
local bed0 = { isBed = TF, getProperties = function() return props({ BedType = "badBed", Facing = "S" }) end }
local bed1 = { isBed = TF, getProperties = function() return props({ BedType = "goodBed", Facing = "E" }) end }
local bldg = { getDef = function() return { getID = function() return 88 end, getX = function() return 2 end, getX2 = function() return 3 end, getY = function() return 2 end, getY2 = function() return 3 end } end }
local cg = {
    ["2:2:0"] = sq(2, 2, 0, { b = bldg, r = rm, obj = list({ bed0 }) }), ["2:3:0"] = sq(2, 3, 0, { b = bldg, r = rm }),
    ["2:2:1"] = sq(2, 2, 1, { b = bldg, r = rm, obj = list({ bed1 }) }), ["3:2:1"] = sq(3, 2, 1, { b = bldg, r = rm }),
    ["8:20:0"] = sq(8, 20, 0, { s = true }), ["10:20:0"] = sq(10, 20, 0, {}),
}
getCell = function() return { getGridSquare = function(_, x, y, z) return cg[x .. ":" .. y .. ":" .. (z or 0)] end } end
L("ProjectHoomans", "shared", PB .. "PNC_IndoorEgressResolver.lua")
local b1 = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), cg["2:2:1"], "bed", 2, 2, now, 1)
T.truthy(b1 and b1.z == 1 and b1.bedType == "goodBed" and b1.approachX == 3.5, "z=1")
PNC.TraversalQuery.InvalidateEdgeCache(cg["2:2:1"])
T.falsy(PNC.BuildingFeatureCache.Internal.BuildingsByKey["b:88"], "evict")

L("ProjectHoomans", "shared", PB .. "PNC_GroupNavigationService/PNC_GroupNavigationService_Bottleneck.lua")
PNC.GroupNavigationService.Internal.GetCoordinator = function() return nil end
PNC.GroupNavigationService.AcquirePassageSlot({ id = "h1" }, nil, { fromX = 10, fromY = 20, toX = 11, toY = 20, fromZ = 0, toZ = 0 }, now)
local g2, wp = PNC.GroupNavigationService.AcquirePassageSlot({ id = "h2" }, nil, { fromX = 10, fromY = 20, toX = 11, toY = 20, fromZ = 0, toZ = 0 }, now)
T.falsy(g2); T.truthy(wp and wp.x == 10.5 and wp.y == 20.5, "snap")
