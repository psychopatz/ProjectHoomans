local T = require "tests/support/test"

T.addPackagePaths({ { "ProjectHoomans", "shared" } })

local nowMs = 10000
local serverMode = false
isServer = function() return serverMode end

local squares = {}
local function sqKey(x, y, z)
    return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))
        .. ":" .. tostring(math.floor(z or 0))
end

local function makeSquare(x, y, z, opts)
    opts = opts or {}
    local sq = {
        x = x,
        y = y,
        z = z or 0,
        indoor = opts.indoor == true,
        building = opts.building,
        room = opts.room,
        region = opts.region,
        water = opts.water == true,
        solid = opts.solid == true,
        stairs = opts.stairs == true,
        doors = opts.doors or {},
        windows = opts.windows or {},
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        isInARoom = function(self) return self.indoor end,
        getRoom = function(self) return self.room end,
        getBuilding = function(self) return self.building end,
        getIsoWorldRegion = function(self) return self.region end,
        HasStairs = function(self) return self.stairs end,
        TreatAsSolidFloor = function(self) return not self.water and not self.noFloor end,
        hasFloor = function(self) return not self.noFloor end,
        isSolid = function(self) return self.solid end,
        isSolidTrans = function() return false end,
        isFree = function(self) return not self.occupied end,
        Is = function(self, flag) return flag == "water" and self.water == true end,
        getDoorTo = function(self, other)
            return other and self.doors[other] or nil
        end,
        getWindowTo = function(self, other)
            return other and self.windows[other] or nil
        end,
        getWindowThumpableTo = function() return nil end,
    }
    squares[sqKey(x, y, z or 0)] = sq
    return sq
end

IsoFlagType = { water = "water" }
LosUtil = {
    nextResult = "Clear",
    lineClear = function() return LosUtil.nextResult end,
}

local chunkBounds = { minX = -20, maxX = 84, minY = -20, maxY = 84 }
getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return squares[sqKey(x, y, z)]
        end,
        getChunkMap = function()
            return {
                getWorldXMinTiles = function() return chunkBounds.minX end,
                getWorldXMaxTiles = function() return chunkBounds.maxX end,
                getWorldYMinTiles = function() return chunkBounds.minY end,
                getWorldYMaxTiles = function() return chunkBounds.maxY end,
            }
        end,
    }
end

local pathCalls = {}
local fallbackActivations = 0
local refusedDoors = {}
local behavior = {
    pathToLocation = function(_, x, y, z)
        pathCalls[#pathCalls + 1] = { x = x, y = y, z = z }
    end,
    pathToLocationF = function(_, x, y, z)
        pathCalls[#pathCalls + 1] = { x = x, y = y, z = z }
    end,
    update = function() return "Working" end,
    cancel = function() end,
    reset = function() end,
}

PNC = {
    Core = {
        Now = function() return nowMs end,
        Distance = function(x1, y1, x2, y2)
            local dx, dy = x2 - x1, y2 - y1
            return math.sqrt(dx * dx + dy * dy)
        end,
    },
    Const = {
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        MATERIALIZE_DISTANCE = 28,
        ABSTRACT_DISTANCE = 40,
        ENGINE_PATH_REPLAN_MS = 250,
        ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 50,
        ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 10,
        ENGINE_PATH_STAIR_SCAN_RADIUS = 8,
    },
    SimulationClock = { Wake = function() end },
    NavigationRouter = {
        ActivateFallback = function()
            fallbackActivations = fallbackActivations + 1
            return true
        end,
    },
    PathService = {
        IsDoorRefused = function(obj) return refusedDoors[obj] == true end,
        Internal = {},
    },
    Presence = {
        Internal = {
            FindNearestPlayer = function() return nil end,
        },
    },
}

T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LoadedPortalProjector.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")

local Planner = PNC.EnginePathPlanner
local Egress = PNC.IndoorEgressResolver
local Projector = PNC.LoadedPortalProjector
local Presence = PNC.Presence

local function makeBody(x, y, z)
    return {
        x = x, y = y, z = z or 0, useless = true,
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        getSquare = function(self) return squares[sqKey(self.x, self.y, self.z)] end,
        getPathFindBehavior2 = function() return behavior end,
        getPath2 = function() return nil end,
        setPath2 = function() end,
        getActionStateName = function() return "idle" end,
        isUseless = function(self) return self.useless end,
        setUseless = function(self, v) self.useless = v == true end,
        pathToLocationF = function(_, px, py, pz)
            pathCalls[#pathCalls + 1] = { x = px, y = py, z = pz }
        end,
    }
end

-- Build 50x50 exterior loaded grid (0..55, 0..55) + 4x4 building at (10..13, 10..13).
local houseDef = {
    getID = function() return 42 end,
    getX = function() return 10 end, getX2 = function() return 13 end,
    getY = function() return 10 end, getY2 = function() return 13 end,
}
local houseBld = { getDef = function() return houseDef end }
local houseRoom = {}
for x = 0, 55 do
    for y = 0, 55 do
        local isHouse = x >= 10 and x <= 13 and y >= 10 and y <= 13
        makeSquare(x, y, 0, {
            indoor = isHouse,
            building = isHouse and houseBld or nil,
            room = isHouse and houseRoom or nil,
        })
    end
end
-- East exterior door at (13,11)->(14,11), West exterior door at (10,11)->(9,11),
-- South exterior window at (11,13)->(11,14).
local eastDoor = { isBarricaded = function() return false end }
local westDoor = { isBarricaded = function() return false end }
local southWin = { isBarricaded = function() return false end, isPermaLocked = function() return false end }
squares[sqKey(13, 11, 0)].doors[squares[sqKey(14, 11, 0)]] = eastDoor
squares[sqKey(10, 11, 0)].doors[squares[sqKey(9, 11, 0)]] = westDoor
squares[sqKey(11, 13, 0)].windows[squares[sqKey(11, 14, 0)]] = southWin

-- 1. Indoor z=0 departure toward unloaded (500, 11, 0) chooses East exterior door.
Egress.ResetCache()
local record1 = { id = "npc_indoor_1", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local body1 = makeBody(11.5, 11.5, 0)
local steered1 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(steered1.steeringKind, "indoor_egress_door", "Tier 0 routes indoor NPC to exterior door")
T.near(steered1.x, 14.5, 0.01, "chooses east door facing target")
T.equal(#pathCalls, 1, "native path requested once")
T.near(pathCalls[1].x, 14.5, 0.01, "native path receives loaded doorway, never unloaded (500,11)")

-- 2. Blacklisting East door switches to West door; blacklisting West door falls back to South window.
Egress.BlacklistCurrentExit(record1, nowMs, "locked")
Planner.Invalidate(record1, "egress_exit_blacklisted", body1)
local steered2 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(steered2.steeringKind, "indoor_egress_door", "switches to alternate exterior door")
T.near(steered2.x, 9.5, 0.01, "chooses west door after east blacklisted")

Egress.BlacklistCurrentExit(record1, nowMs, "locked")
Planner.Invalidate(record1, "egress_exit_blacklisted", body1)
local steered3 = Planner.GetSteeringTarget(record1, body1, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(steered3.steeringKind, "indoor_egress_window", "falls back to window when all doors blacklisted")
T.near(steered3.y, 14.5, 0.01, "chooses south window")

-- 3. Upper floor z=1 delegates to FloorAssist stairs first.
makeSquare(11, 11, 1, { indoor = true, building = houseBld, room = houseRoom })
makeSquare(12, 11, 1, { indoor = true, building = houseBld, room = houseRoom, stairs = true })
local recUpper = { id = "npc_upper", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyUpper = makeBody(11.5, 11.5, 1)
local steeredUpper = Planner.GetSteeringTarget(recUpper, bodyUpper, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(steeredUpper.steeringKind, "indoor_egress_stairs", "upper floor resolves stairs first")

-- 4. Sealed enclosed IsoWorldRegion -> trapped_indoor, zero FakeLocomotion fallback.
local sealedReg = { getID = function() return 999 end, isEnclosed = function() return true end }
makeSquare(70, 70, 0, { indoor = false, region = sealedReg })
local recSealed = { id = "npc_sealed", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodySealed = makeBody(70.5, 70.5, 0)
Planner.GetSteeringTarget(recSealed, bodySealed, { x = 500, y = 70, z = 0, mode = "walk" })
T.equal(recSealed.runtime.localNavigation.steeringKind, "trapped_indoor",
    "sealed IsoWorldRegion enters bounded trapped_indoor")
T.equal(fallbackActivations, 0, "never activates FakeLocomotion fallback")

-- 5. Tier 2 LoadedPortalProjector in SP and MP: skips buildings/water, stays >= 16t inside edge, reprobes on failure.
-- Mark (38, 11) and neighbors as water so portal snaps off water onto dry ground.
for wx = 36, 41 do
    for wy = 9, 13 do
        squares[sqKey(wx, wy, 0)].water = true
    end
end
local recOut = { id = "npc_out", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyOut = makeBody(16.5, 11.5, 0)
local portalSP = Planner.GetSteeringTarget(recOut, bodyOut, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(portalSP.steeringKind, "loaded_portal", "SP projects loaded_portal")
T.truthy(portalSP.atLoadedEdge == true, "marks atLoadedEdge when ray hits unloaded boundary")
T.truthy(portalSP.x <= 40, "portal stays >= 16 tiles inside unloaded edge (55 - 16 = 39)")
local portalSq = squares[sqKey(portalSP.x, portalSP.y, 0)]
T.truthy(portalSq ~= nil and not portalSq.water and not portalSq.building,
    "portal snapped off water and buildings")

-- Reprobe angular offset on MarkPortalFailed
local prevX, prevY = portalSP.x, portalSP.y
Projector.MarkPortalFailed(recOut, prevX, prevY, 0, nowMs)
Planner.Invalidate(recOut, "portal_reprobe", bodyOut)
local portalProbe = Planner.GetSteeringTarget(recOut, bodyOut, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(portalProbe.steeringKind, "loaded_portal", "reprobe selects angular alternate portal")
T.truthy(math.floor(portalProbe.x) ~= math.floor(prevX) or math.floor(portalProbe.y) ~= math.floor(prevY),
    "angular reprobe picks a different tile")

-- MP parity: isServer() == true (no ChunkMap), requestX/Y populated for ClientNativePathController.
serverMode = true
local recMP = { id = "npc_mp", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyMP = makeBody(16.5, 11.5, 0)
local portalMP = Planner.GetSteeringTarget(recMP, bodyMP, { x = 500, y = 11, z = 0, mode = "walk" })
T.equal(portalMP.steeringKind, "loaded_portal", "MP projects loaded_portal without ChunkMap")
T.near(recMP.runtime.localNavigation.requestX, portalMP.x, 0.01, "MP writes portal X into requestX")
T.near(recMP.runtime.localNavigation.requestY, portalMP.y, 0.01, "MP writes portal Y into requestY")
serverMode = false

-- 6. BoundaryDepartureHandoff: abstracts at loaded edge when LOS == Blocked even < 28t,
-- keeps live when < 28t and LOS == Clear.
local recDep = {
    id = "npc_dep",
    x = 39, y = 11, z = 0,
    presenceState = "live",
    runtime = { boundaryDepartureReady = true },
}
local nearClear = { distSq = 15 * 15, player = { x = 25, y = 11, z = 0 } }
LosUtil.nextResult = "Clear"
T.falsy(Presence.ShouldAbstract(recDep, nearClear),
    "keeps body live when player is <28t with clear LOS")
LosUtil.nextResult = "Blocked"
T.truthy(Presence.ShouldAbstract(recDep, nearClear),
    "authorizes clean boundary departure when player LOS is Blocked")

T.finish("pnc_tier0_indoor_egress_and_tier2_portal_smoke")
