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
        getWall = function(_, n) return n and o.wN or (not n and o.wW or nil) end,
        getObjects = function() return o.obj end,
    }
end

-- 1. Fence edge ownership, lane-preserving transfer point, and approach readiness
PNC = {
    Const = { PRESENCE_LIVE = "live" },
    Core = { Now = function() return now end, DeepCopy = function(v) return v end },
    TraversalQuery = { IsFence = function(o) if o and o.fence then return true, o.tall == true end return false, false end },
}
local L = T.load
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal.lua")
L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences.lua")

local fL = { fence = true, tall = false }
local sqA, sqB, sqC = sq(4, 6, 0), sq(4, 7, 0, { hN = fL }), sq(4, 8, 0)
T.falsy(PNC.TraversalQuery.GetFenceBetween(sq(4, 5, 0), sqA), "phantom fence 1 tile early")
local got, tall = PNC.TraversalQuery.GetFenceBetween(sqA, sqB)
T.equal(got, fL, "north edge missed"); T.falsy(tall, "low fence tall")
T.falsy(PNC.TraversalQuery.GetFenceBetween(sqB, sqC), "post-edge fence")
T.equal(PNC.TraversalQuery.GetFenceBetween(sq(10, 4, 0, { hW = fL }), sq(9, 4, 0)), fL, "west edge missed")

local tx, ty = PNC.TraversalQuery.GetFenceTransferPoint(sqA, sqB, 4.23, 6.10)
T.equal(tx, 4.23, "parallel lane drifted"); T.equal(ty, 7.30, "landing margin < 0.30")
T.falsy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.20, sqA, sqB, 0, 1), "far accepted")
T.falsy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.70, sqA, sqB, 1, 0.1), "oblique accepted")
T.truthy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.70, sqA, sqB, 0, 1), "aligned rejected")

-- 2. BuildingFeatureCache (RoomDef:getRects, room reachability, lazy amenities, InvalidateAt) + IndoorEgressResolver
local function list(a) return { size = function() return #a end, get = function(_, i) return a[i + 1] end } end
local function rc(x, y, w, h) return { getX = function() return x end, getY = function() return y end, getW = function() return w end, getH = function() return h end } end
local r1, r2 = { getID = function() return 101 end }, { getID = function() return 102 end }
local bDef = { getID = function() return 77 end, getRooms = function() return list({ { getRects = function() return list({ rc(1, 1, 2, 2) }) end }, { getRects = function() return list({ rc(3, 1, 3, 2) }) end } }) end }
local bldg = { getDef = function() return bDef end }
local function pMap(m) return { Val = function(_, k) return m[k] end, get = function(_, k) return m[k] end, Is = function(_, k) return m[k] == true end, has = function(_, k) return m[k] == true end } end
local d1, d2, openDoor, grid = { d = 1 }, { d = 2 }, false, {}
for x = 1, 5 do
    for y = 1, 2 do
        local objs = (x == 1 and y == 1 and list({ { getProperties = function() return pMap({ CanSit = true, Facing = "S" }) end } }))
            or (x == 4 and y == 1 and list({ { isBed = TF, getProperties = function() return pMap({ BedType = "goodBed", Facing = "E" }) end } }))
            or (x == 5 and y == 1 and list({ { isWaterSource = TF, getProperties = function() return pMap({ Facing = "W" }) end } })) or nil
        grid[x .. ":" .. y] = sq(x, y, 0, { b = bldg, r = (x <= 2 and r1 or r2), obj = objs, wW = (x == 3 and not openDoor) and { w = 1 } or nil })
    end
end
grid["1:3"], grid["5:3"] = sq(1, 3, 0), sq(5, 3, 0)
getCell = function() return { getGridSquare = function(_, x, y) return grid[x .. ":" .. y] end } end
PNC.TraversalQuery.GetPassageBetween = function(a, b)
    local ax, ay, bx, by = a:getX(), a:getY(), b:getX(), b:getY()
    if ax == 1 and ay + by == 5 and bx == 1 then return d1, "door" end
    if ax == 5 and ay + by == 5 and bx == 5 then return d2, "door" end
    if openDoor and ay == 2 and by == 2 and ax + bx == 5 and math.abs(ax - bx) == 1 then return { isLocked = function() return false end }, "door" end
end
L("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
PNC.IndoorEgressResolver.Internal.QueryPassageBetween = PNC.TraversalQuery.GetPassageBetween
PNC.IndoorEgressResolver.Internal.IsDoorUsable = TF

now = 10000
local actor = { getX = function() return 3.1 end, getY = function() return 2.9 end, getZ = function() return 0 end }
local res = PNC.IndoorEgressResolver.Resolve({ id = "eg", runtime = {} }, actor, { x = 1, y = 10, z = 0 }, now)
T.equal(res and res.egressInX, 5, "egress chose sealed wing")
local encKey = PNC.IndoorEgressResolver.Internal.EnclosureKeyFor(grid["3:2"])
T.falsy(PNC.BuildingFeatureCache.IsRoomReachable(encKey, grid["3:2"], 1, 2), "sealed wall reachable")

openDoor = true
grid["3:1"], grid["3:2"] = sq(3, 1, 0, { b = bldg, r = r2 }), sq(3, 2, 0, { b = bldg, r = r2 })
PNC.BuildingFeatureCache.InvalidateAt(3, 2, 0, getCell())
now = 10100
local res2 = PNC.IndoorEgressResolver.Resolve({ id = "eg", runtime = {} }, actor, { x = 1, y = 10, z = 0 }, now)
T.equal(res2 and res2.egressInX, 1, "reopened door missed after InvalidateAt")
T.truthy(PNC.BuildingFeatureCache.IsRoomReachable(encKey, grid["3:2"], 1, 2), "door opening did not connect rooms")

local s = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "seat", 3, 2, now)
local b = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "bed", 3, 2, now)
local w = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "water", 3, 2, now)
T.truthy(s and s.object == nil and s.approachX == 1.5 and s.approachY == 2.5, "seat amenity wrong")
T.truthy(b and b.object == nil and b.approachX == 5.5 and b.approachY == 1.5 and b.bedType == "goodBed", "bed amenity wrong")
T.truthy(w and w.object == nil and w.approachX == 4.5 and w.approachY == 1.5, "water amenity wrong")
