local T = require "tests/support/test"

T.addPackagePaths({ { "ProjectHoomans", "shared" } })

local nowMs = 10000
local serverMode = false
isServer = function() return serverMode end
instanceof = function(obj, cls)
    return type(obj) == "table" and obj._class == cls
end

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
        solidTrans = opts.solidTrans == true,
        occupied = opts.occupied == true,
        doors = opts.doors or {},
        windows = opts.windows or {},
        walls = opts.walls or {},
        blockedEdges = opts.blockedEdges or {},
        objects = opts.objects or {},
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        isInARoom = function(self) return self.indoor end,
        getRoom = function(self) return self.room end,
        getBuilding = function(self) return self.building end,
        getIsoWorldRegion = function(self) return self.region end,
        HasStairs = function() return false end,
        TreatAsSolidFloor = function(self) return not self.water and not self.noFloor end,
        hasFloor = function(self) return not self.noFloor end,
        isSolid = function(self) return self.solid end,
        isSolidTrans = function(self) return self.solidTrans end,
        isFree = function(self)
            return not self.solid and not self.solidTrans and not self.occupied
        end,
        Is = function(self, flag) return flag == "water" and self.water == true end,
        getDoorTo = function(self, other)
            return other and self.doors[other] or nil
        end,
        getWindowTo = function(self, other)
            return other and self.windows[other] or nil
        end,
        getWindowThumpableTo = function() return nil end,
        isWallTo = function(self, other)
            return other and self.walls[other] == true or false
        end,
        isBlockedTo = function(self, other)
            return other and self.blockedEdges[other] == true or false
        end,
        getObjects = function(self)
            return {
                size = function() return #self.objects end,
                get = function(_, idx) return self.objects[idx + 1] end,
            }
        end,
    }
    squares[sqKey(x, y, z or 0)] = sq
    return sq
end

getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return squares[sqKey(x, y, z)]
        end,
    }
end

local behavior = {
    pathToLocation = function() end,
    pathToLocationF = function() end,
    update = function() return "Working" end,
    cancel = function() end,
    reset = function() end,
}

local refusedDoors = {}
local logs = {}

PNC = {
    Core = {
        Now = function() return nowMs end,
        Distance = function(x1, y1, x2, y2)
            local dx, dy = x2 - x1, y2 - y1
            return math.sqrt(dx * dx + dy * dy)
        end,
        LogWarn = function(msg) logs[#logs + 1] = msg end,
        LogDebug = function() end,
    },
    Const = {
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        ENGINE_PATH_REPLAN_MS = 250,
        ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 50,
        ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 20,
    },
    TraversalQuery = nil,
    PathService = {
        Internal = {
            POSITION_RECOVERY_LOG_INTERVAL_MS = 15000,
            syncRecordPosition = function(rec, body)
                rec.x, rec.y, rec.z = body:getX(), body:getY(), body:getZ()
            end,
            clearBlockedStep = function() end,
        },
        IsDoorRefused = function(obj) return refusedDoors[obj] == true end,
    },
    Registry = {
        MarkDirty = function() end,
    },
}
PNC.PathService.Internal.Core = PNC.Core

T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_TraversalQuery.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Interactions/PNC_PathService_PassagePolicy.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_PositionRecovery.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Profiles.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_FakeLocomotion/PNC_FakeLocomotion_Steering.lua")

local Planner = PNC.EnginePathPlanner
local PlannerInt = Planner.Internal
local Egress = PNC.IndoorEgressResolver
local Query = PNC.TraversalQuery
local PassagePolicy = PNC.PathService.Internal
local FakeSteering = PNC.FakeLocomotion.Internal

local function makeBody(x, y, z, fx, fy)
    local b = {
        x = x, y = y, z = z or 0,
        fx = fx or 1, fy = fy or 0,
        useless = true,
        canStand = false,
        doorCollided = false,
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        setX = function(self, v) self.x = v end,
        setY = function(self, v) self.y = v end,
        setZ = function(self, v) self.z = v end,
        getSquare = function(self) return squares[sqKey(self.x, self.y, self.z)] end,
        getCurrentSquare = function(self) return squares[sqKey(self.x, self.y, self.z)] end,
        getPathFindBehavior2 = function() return behavior end,
        getPath2 = function() return nil end,
        setPath2 = function() end,
        getActionStateName = function() return "idle" end,
        isUseless = function(self) return self.useless end,
        setUseless = function(self, v) self.useless = v == true end,
        canStandAt = function(self) return self.canStand end,
        isCollidedWithDoor = function(self) return self.doorCollided end,
        setCollidable = function() end,
        setIgnoreMovement = function() end,
        getForwardDirection = function(self)
            return {
                getX = function() return self.fx end,
                getY = function() return self.fy end,
            }
        end,
        pathToLocationF = function() end,
    }
    return b
end

-- Build 40x40 exterior grid with an 8x8 building at (10..17, 10..17).
-- Place 16 windows along West/North/South walls before the East unlocked door
-- so we verify windows never evict doors from the egress cache!
local bldDef = {
    getID = function() return 701 end,
    getX = function() return 10 end, getX2 = function() return 17 end,
    getY = function() return 10 end, getY2 = function() return 17 end,
}
local bld = { getDef = function() return bldDef end }
local backRoom = {}
local frontRoom = {}
for x = 0, 39 do
    for y = 0, 39 do
        local isHouse = x >= 10 and x <= 17 and y >= 10 and y <= 17
        makeSquare(x, y, 0, {
            indoor = isHouse,
            building = isHouse and bld or nil,
            room = isHouse and (x <= 13 and backRoom or frontRoom) or nil,
        })
    end
end

local function makeWindow(id)
    return {
        id = id,
        _class = "IsoWindow",
        smashWindow = function() end,
        isGlassRemoved = function() return false end,
        isBarricaded = function() return false end,
        isPermaLocked = function() return false end,
        getSquare = function(self) return self.sq end,
        getOppositeSquare = function(self) return self.oppSq end,
    }
end

local function makeDoor(id, locked)
    return {
        id = id,
        _class = "IsoDoor",
        ToggleDoor = function() end,
        isBarricaded = function() return false end,
        isLocked = function() return locked == true end,
        isLockedByKey = function() return locked == true end,
        couldBeOpen = function(_, _) return not locked end,
        getKeyId = function() return 55 end,
    }
end

-- Seed 16 windows first (scanned before East door at x=17):
for wy = 10, 17 do
    local w1 = makeWindow("win_west_" .. wy)
    w1.sq = squares[sqKey(10, wy, 0)]
    w1.oppSq = squares[sqKey(9, wy, 0)]
    squares[sqKey(10, wy, 0)].windows[squares[sqKey(9, wy, 0)]] = w1

    local w2 = makeWindow("win_south_" .. wy)
    w2.sq = squares[sqKey(10 + (wy - 10), 17, 0)]
    w2.oppSq = squares[sqKey(10 + (wy - 10), 18, 0)]
    squares[sqKey(10 + (wy - 10), 17, 0)].windows[squares[sqKey(10 + (wy - 10), 18, 0)]] = w2
end

-- Locked front door on West wall at (10,12)->(9,12), unlocked East door at (17,13)->(18,13)
local lockedWestDoor = makeDoor("door_west_locked", true)
local unlockedEastDoor = makeDoor("door_east_unlocked", false)
squares[sqKey(10, 12, 0)].doors[squares[sqKey(9, 12, 0)]] = lockedWestDoor
squares[sqKey(17, 13, 0)].doors[squares[sqKey(18, 13, 0)]] = unlockedEastDoor

-- 1. Two-stage egress: indoor back-room NPC > 2.5t from unlocked East door walks
-- to interior side of door first (approach), then crosses out (cross).
-- Barricade the West door first to force routing to the East door despite 16 windows
-- scanned before it (and then unbarricade for test 2 so only entry lock is tested).
Egress.ResetCache()
lockedWestDoor.isBarricaded = function() return true end
local recOut = { id = "npc_egress_2stage", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyIn = makeBody(11.5, 13.5, 0) -- 6 tiles from East door, only 1.5t from West windows!
local sApproach = Planner.GetSteeringTarget(recOut, bodyIn, { x = 4, y = 13, z = 0, mode = "walk" })
T.equal(sApproach.steeringKind, "indoor_egress_door", "must still choose unlocked East door despite 16 windows")
T.equal(sApproach.egressStage, "approach", "uses interior approach stage when > 2.5t from door")
T.near(sApproach.x, 17.5, 0.01, "approaches interior square of East door first")
T.near(sApproach.y, 13.5, 0.01, "approaches East door Y")

bodyIn.x, bodyIn.y = 16.5, 13.5 -- within 2.5 tiles of (17.5, 13.5)
Planner.Invalidate(recOut, "step_closer", bodyIn)
local sCross = Planner.GetSteeringTarget(recOut, bodyIn, { x = 4, y = 13, z = 0, mode = "walk" })
T.equal(sCross.steeringKind, "indoor_egress_door", "keeps door steering on cross stage")
T.equal(sCross.egressStage, "cross", "switches to cross stage within 2.5t")
T.near(sCross.x, 18.5, 0.01, "crosses to exterior square outside East door")
lockedWestDoor.isBarricaded = function() return false end

-- 2. Bidirectional building entry: outdoor NPC skips locked West door & windows,
-- walks around outside to unlocked East door approach -> cross (SP & MP identical).
local recEntry = { id = "npc_entry_1", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyEntry = makeBody(4.5, 12.5, 0) -- stands right outside locked West door (9,12)!
local eApproach = Planner.GetSteeringTarget(recEntry, bodyEntry, { x = 13.5, y = 13.5, z = 0, mode = "walk" })
T.equal(eApproach.steeringKind, "indoor_entry_door", "outdoor->indoor skips locked West door & West windows for unlocked East door")
T.equal(eApproach.egressStage, "approach", "approaches exterior doorstep of unlocked East door first")
T.near(eApproach.x, 18.5, 0.01, "exterior doorstep X")
T.near(eApproach.y, 13.5, 0.01, "exterior doorstep Y")

bodyEntry.x, bodyEntry.y = 18.2, 13.5
Planner.Invalidate(recEntry, "arrived_doorstep", bodyEntry)
local eCross = Planner.GetSteeringTarget(recEntry, bodyEntry, { x = 13.5, y = 13.5, z = 0, mode = "walk" })
T.equal(eCross.steeringKind, "indoor_entry_door", "stays indoor_entry_door on cross")
T.equal(eCross.egressStage, "cross", "crosses into East interior tile")
T.near(eCross.x, 17.5, 0.01, "interior entry tile X")

-- MP parity check (isServer() == true)
serverMode = true
local recEntryMP = { id = "npc_entry_mp", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyEntryMP = makeBody(4.5, 12.5, 0)
local eMP = Planner.GetSteeringTarget(recEntryMP, bodyEntryMP, { x = 13.5, y = 13.5, z = 0, mode = "walk" })
T.equal(eMP.steeringKind, "indoor_entry_door", "MP server resolves identical indoor_entry_door")
T.near(recEntryMP.runtime.localNavigation.requestX, 18.5, 0.01, "MP writes doorstep X into requestX")
serverMode = false

-- Fallback to window for entry only if ALL doors are locked/barricaded:
unlockedEastDoor.isLocked = function() return true end
unlockedEastDoor.isLockedByKey = function() return true end
unlockedEastDoor.couldBeOpen = function() return false end
local recEntryWin = { id = "npc_entry_win", presenceState = "live", runtime = { pathing = { phase = "active" } } }
local bodyEntryWin = makeBody(8.5, 12.5, 0)
local eWin = Planner.GetSteeringTarget(recEntryWin, bodyEntryWin, { x = 13.5, y = 13.5, z = 0, mode = "walk" })
T.equal(eWin.steeringKind, "indoor_entry_window", "falls back to entry window only when all doors are locked")

-- Restore East door unlocked for passage tests below:
unlockedEastDoor.isLocked = function() return false end
unlockedEastDoor.isLockedByKey = function() return false end
unlockedEastDoor.couldBeOpen = function() return true end

-- 3. Window hijack suppression & door priority in GetUpcomingPathPassage + PassagePolicy
local cornerWin = makeWindow("win_corner")
cornerWin.sq = squares[sqKey(10, 13, 0)]
cornerWin.oppSq = squares[sqKey(9, 13, 0)]
squares[sqKey(10, 13, 0)].windows[squares[sqKey(9, 13, 0)]] = cornerWin
local cornerDoor = makeDoor("door_corner", false)
squares[sqKey(10, 13, 0)].doors[squares[sqKey(10, 14, 0)]] = cornerDoor

-- Primary probes West (window), secondary probes South (door): must pick door!
local cornerBody = makeBody(10.5, 13.5, 0, -0.8, 0.6)
local navCorner = { requestX = 10.5, requestY = 16.5, requestRevision = 1, lastBehaviorResult = "Working" }
local upcomingCorner = PlannerInt.GetUpcomingPathPassage(cornerBody, navCorner)
T.truthy(upcomingCorner, "returns passage at corner")
T.equal(upcomingCorner.kind, "door", "GetUpcomingPathPassage prioritizes door over primary window")
T.equal(upcomingCorner.object, cornerDoor, "picked corner door")

-- Outdoor->Outdoor window shortcut suppressed:
local outShortcutBody = makeBody(9.5, 13.5, 0, 1.0, 0.0)
local navOutShortcut = { requestX = 9.5, requestY = 25.5, requestRevision = 2, lastBehaviorResult = "Working" }
T.equal(PlannerInt.GetUpcomingPathPassage(outShortcutBody, navOutShortcut), nil,
    "suppresses side window when start and goal are both outdoors")

-- During indoor_egress_door, windows are suppressed in GetUpcomingPathPassage:
local egressDoorNav = {
    requestX = 17.5, requestY = 13.5,
    requestRevision = 3,
    activeSubGoalKind = "indoor_egress_door",
    lastBehaviorResult = "Working",
}
local bodyPastWestWin = makeBody(10.5, 11.5, 0, -1.0, 0.0)
T.equal(PlannerInt.GetUpcomingPathPassage(bodyPastWestWin, egressDoorNav), nil,
    "suppresses windows while navigating to indoor_egress_door")

-- StageUpcomingPathPassage enforces 1.35t handoff distance for doors/windows:
local navStageFar = { requestX = 10.5, requestY = 16.5, requestRevision = 4, lastBehaviorResult = "Working" }
local bodyStageFar = makeBody(9.1, 13.9, 0, 0.8, 0.6) -- > 1.35t? check from (10.5,13.5) -> dx=1.4 -> > 1.35
bodyStageFar.x, bodyStageFar.y = 10.0, 14.95 -- floor=(10,14), let's place in same tile? No, dx/dy uses passage.fromX+0.5!
local farNav = { requestX = 17.5, requestY = 13.5, requestRevision = 5, lastBehaviorResult = "Working" }
local nearDoorRec = { runtime = { pathing = {} } }
cornerBody.x, cornerBody.y = 10.5, 13.5
T.truthy(PlannerInt.StageUpcomingPathPassage(nearDoorRec, cornerBody, navCorner),
    "stages door within 1.35t")

-- PassagePolicy shouldDeferWindowForDoor:
local blockedShortcut, blockReason = PassagePolicy.shouldDeferWindowForDoor({
    record = { runtime = {} },
    actorSquare = squares[sqKey(9, 13, 0)],
    cell = getCell(),
    goalX = 9.5, goalY = 25.5, goalZ = 0,
}, cornerWin)
T.truthy(blockedShortcut, "PassagePolicy blocks outdoor window shortcut")
T.equal(blockReason, "window_outdoor_shortcut_blocked", "exact outdoor shortcut reason")

local blockedIndoorExit, indoorReason = PassagePolicy.shouldDeferWindowForDoor({
    record = { runtime = {} },
    actorSquare = squares[sqKey(10, 13, 0)],
    cell = getCell(),
    goalX = 16.5, goalY = 13.5, goalZ = 0,
}, cornerWin)
T.truthy(blockedIndoorExit, "PassagePolicy blocks same-building exterior window exit")
T.equal(indoorReason, "window_indoor_exit_blocked", "exact indoor exit block reason")

-- 4. FindPassageToward ±3 tiles adjacent wall door search & cross-wall stop
local wallSqMap = {}
for wx = 0, 10 do
    wallSqMap[sqKey(wx, 5, 0)] = makeSquare(wx, 5, 0)
    wallSqMap[sqKey(wx, 6, 0)] = makeSquare(wx, 6, 0)
end
local wDirect = makeWindow("w_direct")
local dThreeOver = makeDoor("d_three_over", false)
wallSqMap[sqKey(2, 5, 0)].windows[wallSqMap[sqKey(2, 6, 0)]] = wDirect
wallSqMap[sqKey(5, 5, 0)].doors[wallSqMap[sqKey(5, 6, 0)]] = dThreeOver
local wallCell = { getGridSquare = function(_, x, y, z) return wallSqMap[sqKey(x, y, z)] end }
local actor3 = makeBody(2.5, 5.5, 0)
local found3 = Query.FindPassageToward(actor3, 2.5, 8.5, 0, wallCell)
T.truthy(found3, "FindPassageToward resolves passage")
T.equal(found3.object, dThreeOver, "FindPassageToward finds unlocked door 3 tiles over on same wall")

-- Now put a cross-wall between x=3 and x=4: must fall back to direct window!
wallSqMap[sqKey(3, 5, 0)].walls[wallSqMap[sqKey(4, 5, 0)]] = true
local foundBlockedWall = Query.FindPassageToward(actor3, 2.5, 8.5, 0, wallCell)
T.equal(foundBlockedWall.object, wDirect, "stops adjacent wall door scan at cross-wall")

-- 5a. Narrow-space recovery: solid_trans hysteresis
local transBody = makeBody(30.5, 30.5, 0)
squares[sqKey(30, 30, 0)].solidTrans = true
local transRec = { id = "npc_narrow", name = "Narrow", runtime = {} }
local transLane = {}
-- canStandAt == true skips recovery:
transBody.canStand = true
nowMs = 20000
local recOk, recReason = PassagePolicy.repairInvalidBodyPosition(transRec, transBody, transLane, nowMs)
T.falsy(recOk, "must not teleport while engine canStandAt == true")
T.equal(recReason, "solid_trans_standable", "standable reason")
-- Moving on solid_trans skips recovery:
transBody.canStand = false
nowMs = 20600
recOk, recReason = PassagePolicy.repairInvalidBodyPosition(transRec, transBody, transLane, nowMs)
T.falsy(recOk, "first solid_trans sample records position without teleporting")
T.equal(recReason, "solid_trans_moving", "initial moving check")
nowMs = 21200
transBody.x = 30.7 -- moved >= 0.08t
recOk, recReason = PassagePolicy.repairInvalidBodyPosition(transRec, transBody, transLane, nowMs)
T.falsy(recOk, "moving body on solid_trans resets stall count")
-- Two stationary samples -> recovers:
nowMs = 21800
recOk, recReason = PassagePolicy.repairInvalidBodyPosition(transRec, transBody, transLane, nowMs)
T.falsy(recOk, "first stationary sample waits")
T.equal(recReason, "solid_trans_stall_wait", "stall wait before teleport")
nowMs = 22400
recOk, recReason = PassagePolicy.repairInvalidBodyPosition(transRec, transBody, transLane, nowMs)
T.truthy(recOk, "recovers after 2 consecutive stalled checks on solid_trans")
T.equal(recReason, "solid_trans", "reports solid_trans recovery reason")

-- 5b. SnapToStandableGoal on z == 0
squares[sqKey(14, 14, 0)].occupied = true
local snappedTight, didSnap = PlannerInt.SnapToStandableGoal({
    x = 14.5, y = 14.5, z = 0, stopDistance = 0.7, mode = "walk", steeringKind = "test_kind",
})
T.truthy(didSnap, "snaps tight ground-floor occupied goal to adjacent standable tile")
T.equal(snappedTight.steeringKind, "test_kind", "preserves metadata on snapped target")
T.truthy(math.floor(snappedTight.x) ~= 14 or math.floor(snappedTight.y) ~= 14, "moved off occupied tile")

local workstationGoal, didWorkSnap = PlannerInt.SnapToStandableGoal({
    x = 14.5, y = 14.5, z = 0, stopDistance = 1.2, mode = "walk",
})
T.falsy(didWorkSnap, "preserves furniture/workstation target with stopDistance > 0.85")
T.near(workstationGoal.x, 14.5, 0.01, "workstation X untouched")

-- 5c. Diagonal corner-clipping guard in TraversalQuery.CanStep
squares[sqKey(25, 25, 0)] = makeSquare(25, 25, 0)
squares[sqKey(26, 26, 0)] = makeSquare(26, 26, 0)
squares[sqKey(26, 25, 0)] = makeSquare(26, 25, 0, { solid = true })
squares[sqKey(25, 26, 0)] = makeSquare(25, 26, 0)
local stepDiagBlocked, stepDiagReason = Query.CanStep(25.5, 25.5, 0, 26.5, 26.5, 0, getCell())
T.falsy(stepDiagBlocked, "rejects diagonal step cutting across a solid corner")
T.equal(stepDiagReason, "diagonal_corner_blocked", "diagonal corner block reason")

squares[sqKey(26, 25, 0)].solid = false
local stepDiagClear = Query.CanStep(25.5, 25.5, 0, 26.5, 26.5, 0, getCell())
T.truthy(stepDiagClear, "allows clean open diagonal step")

-- 5d. FakeLocomotion center_corridor candidate when off-center
local offCandidates = FakeSteering.BuildStepCandidates(20.15, 20.5, { x = 20.15, y = 25.5, z = 0 }, 0.5, 1, 0, 1)
local hasCenter = false
for i = 1, #offCandidates do
    if offCandidates[i].label == "center_corridor" then
        hasCenter = true
        T.truthy(offCandidates[i].x > 20.15 and offCandidates[i].x <= 20.55,
            "center_corridor steers back toward tile center X=20.5")
    end
end
T.truthy(hasCenter, "emits center_corridor candidate when off-center in narrow tile")

T.finish("pnc_door_priority_and_narrow_spaces_smoke")
