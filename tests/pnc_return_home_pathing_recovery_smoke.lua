-- Regression test for SP/MP return-home live pathing, walkable waypoint
-- projection, intermediate pass-through radius, progressive stall recovery,
-- and forced travel handoff abstraction.
local T = require "tests/support/test"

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
T.finish("pnc_return_home_pathing_recovery_smoke")
