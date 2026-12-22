-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_charlie", function()
    T.test("door_priority_and_narrow_spaces", function()
        -- uses shared kernel T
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
    end)

    T.test("engine_native_owner", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = { Const = {}, EnginePathPlanner = {} }
        local stateChanges = 0
        local movingWrites = 0
        ZombieIdleState = {
            instance = function() return "idle" end,
        }

        local body = {
            getActionStateName = function() return "WalkToward" end,
            getCurrentStateName = function() return "WalkTowardState" end,
            getPath2 = function() return {} end,
            changeState = function() stateChanges = stateChanges + 1 end,
            setMoving = function(_, value)
                movingWrites = movingWrites + 1
                T.falsy(value, "native owner fence clears stale moving flag")
            end,
        }

        local Internal = T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/"
                .. "PNC_EnginePathPlanner_Context_NativeState.lua")

        T.truthy(Internal.EnsureNativeMovementOwner(body),
            "native owner fence releases stale WalkToward state")
        T.truthy(PNC.EnginePathPlanner.ReconcileNativeMovementOwner(body),
            "public owner fence exposes the final engine boundary")
        T.equal(stateChanges, 2, "both owner-fence entry points use idle transition")

        body.getActionStateName = function() return "WalkTowardNetwork" end
        T.truthy(PNC.EnginePathPlanner.ReconcileNativeMovementOwner(body),
            "network walk state is also reconciled")

        body.getActionStateName = function() return "WalkToward" end
        body.getPath2 = function() return nil end
        T.falsy(PNC.EnginePathPlanner.ReconcileNativeMovementOwner(body),
            "walk state remains intact until Behavior2 publishes path2")
        T.equal(movingWrites, 0, "native owner fence preserves the movement flag")
    end)

    T.test("english_grammar_and_agreement", function()
        -- Smoke test: Shared NLU + NLG English grammar, pronoun classification,
        -- past indicative vs past subjunctive ("were"), family/kinship subject-verb
        -- agreement, verb conjugation, articles, and dynamic TokenFormatter realization.

        local repoRoot = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans"
        local coreRoot = "/home/psychopatz/Zomboid/Workshop/psychopatzCore"

        package.path = table.concat({
            repoRoot .. "/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua",
            repoRoot .. "/Contents/mods/ProjectHoomans/common/media/lua/shared/?.lua",
            coreRoot .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
            package.path,
        }, ";")

        local function assertEq(actual, expected, msg)
            if actual ~= expected then
                error("ASSERT FAILED (" .. tostring(msg) .. "): expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Grammar = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishGrammar"
        local Formatter = require "PNC/ConvoEngine/TokenFormatter"

        -- 1. Pronoun classification: "Us", "I", "She", "They"
        local pUs = Grammar.ClassifyPronoun("us")
        assertEq(pUs.person, 1, "us person")
        assertEq(pUs.number, "pl", "us number")
        assertEq(pUs.case, "obj", "us case")

        local pI = Grammar.ClassifyPronoun("I")
        assertEq(pI.person, 1, "I person")
        assertEq(pI.number, "sg", "I number")
        assertEq(pI.case, "subj", "I case")

        -- 2. NLU sentence analysis (tense, mood, pronouns, kinship, compound subjects)
        local n1 = Sem.Normalizer.Normalize("I walked home")
        assertEq(n1.grammar.tense, "past", "I walked home tense")
        assertEq(n1.grammar.mood, "indicative", "I walked home mood")
        assertEq(n1.grammar.subjectPerson, 1, "I walked home subjectPerson")
        assertEq(n1.grammar.subjectNumber, "sg", "I walked home subjectNumber")

        local n2 = Sem.Normalizer.Normalize("She told us")
        assertEq(n2.grammar.tense, "past", "She told us tense")
        assertEq(n2.grammar.subjectPerson, 3, "She told us subjectPerson")
        assertEq(n2.grammar.subjectGender, "female", "She told us subjectGender")
        assertEq(n2.grammar.pronouns[2].case, "obj", "us in 'She told us' is obj")
        assertEq(n2.grammar.pronouns[2].number, "pl", "us in 'She told us' is pl")

        local n3 = Sem.Normalizer.Normalize("If I were you")
        assertEq(n3.grammar.tense, "past", "If I were you tense")
        assertEq(n3.grammar.mood, "subjunctive", "If I were you mood")

        local n4 = Sem.Normalizer.Normalize("We were in Rosewood")
        assertEq(n4.grammar.tense, "past", "We were tense")
        assertEq(n4.grammar.mood, "indicative", "We were mood")
        assertEq(n4.grammar.subjectPerson, 1, "We were subjectPerson")
        assertEq(n4.grammar.subjectNumber, "pl", "We were subjectNumber")

        local n5 = Sem.Normalizer.Normalize("My dad and I weren't there")
        assertEq(n5.grammar.tense, "past", "dad and I weren't tense")
        assertEq(n5.grammar.subjectPerson, 1, "dad and I compound subjectPerson=1")
        assertEq(n5.grammar.subjectNumber, "pl", "dad and I compound subjectNumber=pl")
        assertEq(n5.grammar.kinship[1].gender, "male", "dad kinship gender")

        -- 3. NLG Surface Inflection & Family Agreement (single template, multiple contexts!)
        local familyTemplate = "{subj.pron} {subj.be} {gram.a:mechanic} and {subj.pron} {gram.v:walk} home."

        local dadAlive = Formatter.Format(familyTemplate, {
            _subject = { person = 3, number = "sg", gender = "male", tense = "present" },
        })
        assertEq(dadAlive, "he is a mechanic and he walks home.", "dad alive present")

        local dadPast = Formatter.Format(familyTemplate, {
            _subject = { person = 3, number = "sg", gender = "male", tense = "past" },
        })
        assertEq(dadPast, "he was a mechanic and he walked home.", "dad deceased/past")

        local momPast = Formatter.Format("{subj.pron} {gram.v:tell} {other.obj}.", {
            _subject = { person = 3, number = "sg", gender = "female", tense = "past" },
            ["other.obj"] = Grammar.Pronoun(1, "pl", nil, "obj"),
        })
        assertEq(momPast, "she told us.", "she told us realization")

        local subjunctiveLine = Formatter.Format("If {subj.pron} {subj.be} you, I'd stay close.", {
            _subject = { person = 1, number = "sg", tense = "past", mood = "subjunctive" },
        })
        assertEq(subjunctiveLine, "If I were you, I'd stay close.", "past subjunctive 'If I were you'")

        local parentsPlural = Formatter.Format("My parents {subj.be} still out there; {subj.pron} {subj.be_past} in Rosewood.", {
            _subject = { person = 3, number = "pl", tense = "present" },
        })
        assertEq(parentsPlural, "My parents are still out there; they were in Rosewood.", "plural parents agreement")

        -- 4. Articles & Possessives
        assertEq(Grammar.Article("hour"), "an", "an hour")
        assertEq(Grammar.Article("university"), "a", "a university")
        assertEq(Grammar.Article("office"), "an", "an office")
        assertEq(Grammar.Possessive("Marcus"), "Marcus'", "Marcus'")
        assertEq(Grammar.Possessive("Joe"), "Joe's", "Joe's")

        print("PASS pnc_english_grammar_and_agreement_smoke")
    end)

    T.test("english_nlp_and_fuzzy", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local NLP = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP"
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
        local Registry = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
        local Fuzzy = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFuzzyMatcher"
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"

        -- 1. Shorthand, dropped apostrophes & elongation collapse
        local n1 = Normalizer.Normalize("heyyyyy bro wats ur name???")
        T.equal(n1.normalizedText, "hey bro what is your name", "shorthand + elongation normalized")
        T.equal(table.concat(n1.cleanTokens, " "), "hey what is your name", "fillers stripped cleanly")
        T.equal(n1.playerTone, "casual", "casual tone detected")
        T.equal(n1.isQuestion, true, "question flag detected")

        local n2 = Normalizer.Normalize("pls gimme meds quick!!")
        T.equal(n2.normalizedText, "please give me medicine quick", "gaming shorthand expanded")
        T.equal(n2.playerTone, "urgent", "urgent tone detected from quick + !")
        T.equal(n2.isExclamation, true, "exclamation flag detected")

        local n3 = Normalizer.Normalize("shut up idiot")
        T.equal(n3.playerTone, "hostile", "hostile tone detected")

        local n4 = Normalizer.Normalize("thanks please help")
        T.equal(n4.playerTone, "polite", "polite tone detected")

        -- 2. Lemmatizer (irregulars + regular rules)
        T.equal(NLP.Lemmatize("bleeding"), "bleed", "irregular bleeding->bleed")
        T.equal(NLP.Lemmatize("fought"), "fight", "irregular fought->fight")
        T.equal(NLP.Lemmatize("bandaged"), "bandage", "irregular bandaged->bandage")
        T.equal(NLP.Lemmatize("zombies"), "zombie", "irregular zombies->zombie")
        T.equal(NLP.Lemmatize("running"), "run", "irregular running->run")
        T.equal(NLP.Lemmatize("berries"), "berry", "ies->y lemmatization")

        -- 3. O(1) Phonetic skeleton & lemma fuzzy matching
        Registry.RegisterConcept({ id = "TEST_MEDICINE", category = "item", aliases = { "medicine" }, priority = 10 })
        Registry.RegisterConcept({ id = "TEST_ZOMBIE", category = "entity", aliases = { "zombie" }, priority = 10 })
        Registry.RegisterConcept({ id = "TEST_BLEED", category = "action", aliases = { "bleed" }, priority = 10 })
        Fuzzy.Rebuild()

        local phMed = Fuzzy.Find("medisin")
        T.truthy(phMed and phMed.matches and phMed.matches[1].id == "TEST_MEDICINE", "phonetic match medisin->medicine")

        local phZom = Fuzzy.Find("zomby")
        T.truthy(phZom and phZom.matches and phZom.matches[1].id == "TEST_ZOMBIE", "phonetic match zomby->zombie")

        local lmBleed = Fuzzy.Find("bleeding")
        T.truthy(lmBleed and lmBleed.matches and lmBleed.matches[1].id == "TEST_BLEED", "lemma match bleeding->bleed")

        -- 4. Parse ring-buffer cache consistency & immutability
        Parser.ResetCache()
        local r1 = Parser.ParseCandidates("heyyyyy bro wats ur name???")
        local r2 = Parser.ParseCandidates("heyyyyy bro wats ur name???")
        T.equal(r1.normalizedText, r2.normalizedText, "cached parse returns identical normalizedText")
        T.equal(r1.diagnostics.playerTone, "casual", "playerTone attached to diagnostics")
        r1.normalizedText = "MUTATED"
        local r3 = Parser.ParseCandidates("heyyyyy bro wats ur name???")
        T.equal(r3.normalizedText, "hey bro what is your name", "cached parse is safely cloned (immutable)")

        print("pnc_english_nlp_and_fuzzy_smoke: ok")
    end)

    T.test("epistemic_factual_and_compositional_stance", function()
        -- Compositional Stance Exchange + Epistemic Factual Queries (Watch-Aware Time
        -- & Non-Colonist Inventory Skeptic Gate) smoke test.
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        _G.PNC = _G.PNC or {}
        PNC.Const = { MODULE = "PNC", CMD_SEMANTIC_INVENTORY_QUERY_RESULT = "inv_res", PRESENCE_LIVE = "live" }
        PNC.Core = { Now = function() return 500000 end, IsAuthority = function() return true end }

        require "PNC/ConvoEngine/PNC_ConversationDirector"
        local Stance = PNC.ConvoEngine.StanceAlignment

        -- 1) Universal Compositional Stance Action resolution (Layer 1 scaling)
        T.equal(Stance.ResolveCompositionalAction("aligned", "compassion"), "aligned_compassion", "compassion aligned action")
        T.equal(Stance.ResolveCompositionalAction("clashed", "caution"), "clashed_caution", "caution clashed action")
        T.equal(Stance.ResolveCompositionalAction("respected_clash", "caution"), "respected_clash", "respected_clash preserved")
        T.equal(Stance.ResolveCompositionalAction("diplomatic", "social"), "diplomatic", "diplomatic preserved")

        -- 2) Watch-aware Time query (exact time with watch vs sky estimate without watch)
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.ConvoEngine.LocalResponse = PNC.ConvoEngine.LocalResponse or {
            Internal = {
                CopyArgs = function(t) return t end,
                CatalogResponse = function() return nil end,
                ClockText = function(w)
                    return string.format("It's %02d:%02d.", w.time.hour, w.time.minute)
                end,
                DayText = function() return "Day 1" end,
                WeatherText = function() return "Clear" end,
                IdentityText = function() return "Maya" end,
                IdentityKnown = function() return true end,
            },
        }
        require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Observations"
        local ResolveTime = PNC.ConvoEngine.LocalResponse.Internal.ResolveTime

        local world = { time = { hour = 15, minute = 20 }, gameDay = 3 }
        local npcWithWatch = {
            id = "w1",
            equipment = { wrist = { fullType = "Base.WristWatch_Right_ClassicBlack" } },
        }
        local npcNoWatch = {
            id = "w2",
            equipment = { weapon = { fullType = "Base.BaseballBat" } },
            inventory = { items = { { fullType = "Base.Bandage" } } },
        }

        local resExact = ResolveTime(world, { npcRecord = npcWithWatch })
        T.equal(resExact.args.hasWatch, true, "NPC wearing a watch reports hasWatch=true")
        T.equal(resExact.args.estimated, false, "NPC with watch gives exact time")
        T.contains(resExact.fallback, "15:20", "exact time includes 15:20")

        local resEst = ResolveTime(world, { npcRecord = npcNoWatch })
        T.equal(resEst.args.hasWatch, false, "NPC without watch reports hasWatch=false")
        T.equal(resEst.args.estimated, true, "NPC without watch estimates time")
        T.equal(resEst.args.isDark, false, "15:20 is daytime sun estimate")
        T.contains(resEst.fallback, "mid-afternoon", "15:20 without watch estimates mid-afternoon")

        local resNoon = ResolveTime({ time = { hour = 12, minute = 30 }, gameDay = 3 }, { npcRecord = npcNoWatch })
        T.contains(resNoon.fallback, "around noon", "12:30 without watch estimates around noon by the sun")

        local resNight = ResolveTime({ time = { hour = 2, minute = 15 }, gameDay = 3 }, { npcRecord = npcNoWatch })
        T.equal(resNight.args.isDark, true, "02:15 is nighttime estimate")
        T.contains(resNight.fallback, "past midnight", "02:15 without watch estimates past midnight")

        -- Verify canonical PNC.Inventory.EnsureRecordInventory delta hydration + revision cache invalidation
        local hydratedInv = { revision = 1, items = { { fullType = "Base.Bandage" } } }
        local hydrateCalls = 0
        PNC.Inventory = {
            EnsureRecordInventory = function()
                hydrateCalls = hydrateCalls + 1
                return hydratedInv
            end,
        }
        local deltaNPC = { id = "w_delta", runtime = {} } -- record.inventory intentionally nil (delta-compressed)
        local resDelta1 = ResolveTime(world, { npcRecord = deltaNPC })
        T.equal(resDelta1.args.hasWatch, false, "delta-hydrated NPC without watch estimates time")
        T.equal(hydrateCalls, 1, "EnsureRecordInventory hydrated compressed NPC inventory")
        -- Add watch & bump revision -> cache invalidates automatically
        hydratedInv.items[2] = { fullType = "Base.DigitalWatch_Red" }
        hydratedInv.revision = 2
        local resDelta2 = ResolveTime(world, { npcRecord = deltaNPC })
        T.equal(resDelta2.args.hasWatch, true, "revision bump invalidates watch cache and detects newly acquired watch")
        PNC.Inventory = nil

        -- 3) Non-colonist Inventory Skeptic Gate (colonists always allowed; skeptical strangers gated by trust)
        local relMap = {}
        PNC.Relationships = {
            Get = function(obsId, targetKey) return relMap[tostring(obsId) .. "->" .. tostring(targetKey)] end,
        }
        local colonist = { id = "c1", alive = true, ownerUsername = "Rick", social = { personality = { socialStyle = "guarded" } } }
        local skepticStranger = { id = "s1", alive = true, social = { personality = { socialStyle = "guarded" } } }
        PNC.Registry = {
            Get = function(id)
                if id == "c1" then return colonist end
                if id == "s1" then return skepticStranger end
                return nil
            end,
        }
        PNC.Conversation = { Authority = { Internal = { ValidateLease = function() return true end } } }
        PNC.ConvoEngine.InventoryQueryService = {
            Internal = {
                Contract = { Normalize = function(r) return r end },
                Diagnostics = { IsEnabled = function() return false end },
                CopyValue = function(v) return v end,
            },
            Query = function() return { status = "found", items = { { fullType = "Base.TinnedBeans", count = 2 } }, totalCount = 2, distinctItems = 1 } end,
        }
        require "PNC/ConvoEngine/Inventory/PNC_SemanticInventoryQueryService_Request"
        local InvSvc = PNC.ConvoEngine.InventoryQueryService

        local function makePlayerCtx()
            return { player = { username = "Rick" }, conversationToken = "tok1" }
        end
        local colRes = InvSvc.HandleRequest({ npcID = "c1", requestID = "r1", query = { mode = "all" } }, makePlayerCtx())
        T.equal(colRes.accepted, true, "colonist/companion always grants full inventory visibility even if guarded")

        local skepRefused = InvSvc.HandleRequest({ npcID = "s1", requestID = "r2", query = { mode = "all" } }, makePlayerCtx())
        T.equal(skepRefused.status, "refused", "skeptical non-colonist with low trust refuses inventory check")
        T.equal(skepRefused.reason, "inventory_skeptic_refused", "refusal reason is inventory_skeptic_refused")
        T.truthy(type(skepRefused.refusedText) == "string" and #skepRefused.refusedText > 0, "skeptic refusal includes grounded line")

        relMap["s1->player:Rick"] = { approval = 30, respect = 10 }
        local skepTrusted = InvSvc.HandleRequest({ npcID = "s1", requestID = "r3", query = { mode = "all" } }, makePlayerCtx())
        T.equal(skepTrusted.accepted, true, "skeptical non-colonist shares inventory once trust >= 25 approval is earned")

        -- 4) PsychopatzCore.TimeFormat: client 24h (army clock) vs 12h (AM/PM) setting
        package.path = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path
        local TimeFormat = require "PsychopatzCore/Text/PsychopatzTimeFormat"
        local clock24Setting = true
        _G.getCore = function()
            return { getOptionClock24Hour = function() return clock24Setting end }
        end
        T.equal(TimeFormat.FormatClockSentence(15, 20), "It's 15:20.", "24h army clock formats 15:20")
        T.equal(TimeFormat.FormatClockSentence(0, 5), "It's 00:05.", "24h army clock formats 00:05")
        clock24Setting = false
        T.equal(TimeFormat.FormatClockSentence(15, 20), "It's 3:20 PM.", "12h AM/PM clock formats 3:20 PM")
        T.equal(TimeFormat.FormatClockSentence(0, 5), "It's 12:05 AM.", "12h AM/PM clock formats 12:05 AM")
        T.equal(TimeFormat.FormatClockSentence(12, 0), "It's 12:00 PM.", "12h AM/PM clock formats 12:00 PM")
        T.equal(TimeFormat.FormatDate(1993, 7, 12), "July 12, 1993", "FormatDate formats calendar date")
        T.equal(TimeFormat.FormatDateSentence(1993, 7, 12), "It's July 12, 1993.", "FormatDateSentence formats sentence")
        T.equal(TimeFormat.FormatDateSentence(nil, nil, nil, 5), "It's day 5.", "FormatDateSentence falls back to gameDay")
        T.equal(TimeFormat.FormatDateTime(1993, 7, 12, 15, 20, { gameDay = 4, use24Hour = true }), "July 12, 1993 (Day 4, 15:20)", "FormatDateTime 24h with gameDay")
        T.equal(TimeFormat.FormatDateTime(1993, 7, 12, 15, 20, { use24Hour = false }), "July 12, 1993, 3:20 PM", "FormatDateTime 12h AM/PM")
        T.equal(TimeFormat.FormatISO(1993, 7, 12, 15, 20), "1993-07-12T15:20:00", "FormatISO formats strict ISO-8601")
        T.equal(TimeFormat.FormatDayClock(1440 * 2 + 15 * 60 + 20, { use24Hour = true }), "D3 15:20", "FormatDayClock 24h")
        T.equal(TimeFormat.FormatDayClock(1440 * 2 + 15 * 60 + 20, { use24Hour = false }), "D3 3:20 PM", "FormatDayClock 12h")
        T.equal(TimeFormat.ResolveTimeBand(6), "dawn", "ResolveTimeBand 6 is dawn")
        T.equal(TimeFormat.ResolveTimeBand(22), "night", "ResolveTimeBand 22 is night")
        T.equal(TimeFormat.FormatRelativeHours(0.5), "just now", "FormatRelativeHours <1h")
        T.equal(TimeFormat.FormatRelativeHours(30), "yesterday", "FormatRelativeHours 30h is yesterday")
        T.equal(PsychopatzCore.DateTime, TimeFormat, "PsychopatzCore.DateTime alias points to TimeFormat")

        print("pnc_epistemic_factual_and_compositional_stance_smoke: OK")
    end)

    T.test("event_bus", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "PsychopatzCore", "common" } })
        PsychopatzCore = { Events = { _listeners = {} } }
        local Events = T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Events/PC_EventBus.lua")
        local owner = {}
        local calls, lateCalls = 0, 0
        local listener
        listener = function()
            calls = calls + 1
            Events.unsubscribe("test", listener)
            Events.subscribe("test", function() lateCalls = lateCalls + 1 end, owner)
        end

        T.truthy(Events.subscribe("test", listener, owner),
            "event listener registers")
        T.truthy(Events.subscribe("test", listener, owner),
            "duplicate registration is idempotent")
        T.equal(Events.getListenerCount("test"), 1,
            "duplicate registration does not multiply delivery")
        T.equal(Events.emit("test"), 1,
            "stable snapshot delivers the original listener")
        T.equal(calls, 1, "listener runs once")
        T.equal(lateCalls, 0, "listeners added during emit wait for next emit")
        T.equal(Events.emit("test"), 1, "new snapshot delivers the new listener")
        T.equal(lateCalls, 1, "new listener runs on the next emit")
        T.equal(Events.clearOwner(owner), 1, "owner cleanup removes subscriptions")
    end)

    T.test("fake_locomotion_stall", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_FakeLocomotion.lua"

        PNC = {
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
            },
            LocomotionProfiles = {
                GetBaseProfile = function()
                    return {
                        speed = 1,
                        moveAnim = "Walk",
                    }
                end,
            },
            TraversalQuery = {
                -- Block every candidate that advances toward the goal. Lateral and
                -- return-to-origin candidates stay walkable, reproducing the old
                -- orbit/walk-in-place loop.
                CanStep = function(_, _, _, toX)
                    if toX > 0.00001 then
                        return false, "wall"
                    end
                    return true, "clear"
                end,
            },
            LiveBodyControl = {
                SetAuthoritativePosition = function(body, x, y, z)
                    body.x = x
                    body.y = y
                    body.z = z
                    return true
                end,
            },
        }

        T.load(FILE)

        local body = {
            x = 0,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            faceLocation = function() end,
        }
        local record = { x = 0, y = 0, z = 0 }
        local lane = {
            mode = "walk",
            resolvedMode = "walk",
            lastStepAt = 0,
            lastProgressAt = 100,
        }
        local goal = { x = 1, y = 0, z = 0, mode = "walk" }
        local result
        local stalled = false

        for index = 1, 40 do
            local moved
            moved, result = PNC.FakeLocomotion.StepTowardGoal(
                body,
                record,
                lane,
                goal,
                1000 + (index * 50)
            )
            if not moved and result == "stalled" then
                stalled = true
                break
            end
        end

        T.truthy(stalled, "non-progress oscillation never became stalled")
        T.truthy(
            lane.lastProgressAt == 100,
            "lateral/return steps incorrectly refreshed goal progress"
        )
        T.truthy(
            (tonumber(lane.nonProgressStepCount) or 0) >= 24,
            "non-progress steps were not accumulated"
        )
        T.truthy(lane.lastStepLabel == "stalled", "stall was not exposed on lane")

        PNC.TraversalQuery.CanStep = function()
            return true, "clear"
        end
        local facedX
        local facedY
        PNC.PathService = {
            ApplyTravelFacing = function(_, _, x, y)
                facedX = x
                facedY = y
                return true
            end,
        }
        body.x = 0
        body.y = 0
        record = { x = 0, y = 0, z = 0 }
        lane = {
            mode = "walk",
            resolvedMode = "walk",
            lastStepAt = 1000,
            steeringDirX = 1,
            steeringDirY = 0,
        }
        local curvedMove = PNC.FakeLocomotion.StepTowardGoal(
            body,
            record,
            lane,
            { x = 0, y = 1, z = 0, mode = "walk" },
            1050
        )
        T.truthy(curvedMove, "smoothed turn did not move")
        T.truthy(
            body.x > 0 and body.y > 0,
            "sharp waypoint turn snapped instead of blending its heading"
        )
        T.truthy(
            math.sqrt((facedX * facedX) + (facedY * facedY)) >= 0.99,
            "locomotion facing still used the sub-threshold tiny step"
        )

        PNC.LiveBodyControl.IsMultiplayer = function()
            return true
        end
        local beforeX = body.x
        local beforeY = body.y
        local mpMoved
        mpMoved, result = PNC.FakeLocomotion.StepTowardGoal(
            body,
            record,
            lane,
            { x = 5, y = 5, z = 0, mode = "run" },
            1100
        )
        T.truthy(not mpMoved and result == "native_mp_required",
            "legacy fake locomotion remained reachable in multiplayer")
        T.truthy(body.x == beforeX and body.y == beforeY,
            "multiplayer fake-locomotion gate changed body position")
    end)

    T.test("family_appearance", function()
        -- uses shared kernel T
        PNC = {
            IdentityNames = {
                Generate = function() return "Test Survivor" end,
            },
        }

        local visual = {
            getSkinColor = function()
                return { getRedFloat = function() return 0.41 end,
                    getGreenFloat = function() return 0.29 end,
                    getBlueFloat = function() return 0.18 end }
            end,
            getHairColor = function()
                return { getRedFloat = function() return 0.11 end,
                    getGreenFloat = function() return 0.06 end,
                    getBlueFloat = function() return 0.02 end }
            end,
            getHairModel = function() return "Short" end,
            getBeardModel = function() return nil end,
            getSkinTexture = function() return "MaleBody02" end,
        }

        local descriptor = {
            getHumanVisual = function() return visual end,
            isFemale = function() return false end,
            setFemale = function() end,
            getForename = function() return "Test" end,
            getSurname = function() return "Survivor" end,
            getVoicePrefix = function() return "Male" end,
        }

        SurvivorType = { Neutral = 1 }
        SurvivorFactory = {
            CreateSurvivor = function() return descriptor end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Factory.lua")

        local playerAppearance = T.truthy(
            PNC.Identity.GetCharacterAppearance({
                getHumanVisual = function() return visual end,
            }),
            "player appearance is read from HumanVisual"
        )
        T.equal(playerAppearance.skinColor.r, 0.41,
            "player skin color is captured")
        T.equal(playerAppearance.hairColor.b, 0.02,
            "player hair color is captured")
        T.equal(playerAppearance.skinTexture, "MaleBody02",
            "player skin texture is captured")

        local identity = T.truthy(PNC.Identity.GenerateResolvedIdentity({
            id = "npc_family_test",
            isFemale = false,
            identitySeed = 7,
        }), "resolved identity is generated")
        T.equal(identity.survivor.skinColor.g, 0.29,
            "generated identity stores skin color")
        T.equal(identity.survivor.hairColor.r, 0.11,
            "generated identity stores hair color")
        T.equal(identity.survivor.skinTexture, "MaleBody02",
            "generated identity stores skin texture")
    end)

    T.test("fence_interaction", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        IsoDirections = {
            N = "N",
            S = "S",
            E = "E",
            W = "W",
        }

        local fenceTall = false
        local zombieX = 0.5
        local actionState = "pathfind"
        local climbDirection

        local fromSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getObjects = function()
                return { size = function() return 0 end }
            end,
        }
        local toSquare = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getObjects = function()
                return { size = function() return 0 end }
            end,
        }
        local fence = { getSquare = function() return fromSquare end }
        local cell = {
            getGridSquare = function(_, x)
                if x == 0 then return fromSquare end
                if x == 1 then return toSquare end
                return nil
            end,
        }

        getCell = function() return cell end
        instanceof = function() return false end

        local capturedSpec
        local notedKind
        local invalidationCount = 0
        PNC = {
            TraversalQuery = {
                GetPassageBetween = function() return fence end,
                FindPassageToward = function() return nil end,
                IsDoor = function() return false end,
                GetFenceBetween = function() return fence, fenceTall end,
                IsFenceApproachReady = function() return true end,
                GetFenceTransferPoint = function(_, _, x, y)
                    return x + 1, y
                end,
            },
            TraversalProfiles = {
                Resolve = function()
                    return {
                        anim = "FenceLow",
                        startAnim = "FenceStart",
                        endAnim = "FenceEnd",
                        upDurationMs = 420,
                        crossingDurationMs = 560,
                        finishHoldMs = 320,
                        travelDurationMs = 600,
                    }
                end,
            },
            PathService = { Internal = {} },
            LiveBodyControl = {
                IsMultiplayer = function() return false end,
                SetManagedBodyUseless = function() return false end,
            },
            EnginePathPlanner = {
                Invalidate = function()
                    invalidationCount = invalidationCount + 1
                end,
            },
        }

        local Internal = PNC.PathService.Internal
        Internal.Core = {
            Now = function() return 1000 end,
            Distance = function(x1, y1, x2, y2)
                local dx = x2 - x1
                local dy = y2 - y1
                return math.sqrt((dx * dx) + (dy * dy))
            end,
        }
        Internal.SPECIAL_ACTION_COOLDOWN_MS = 500
        Internal.describeSquare = function(square)
            return tostring(square:getX()) .. "," .. tostring(square:getY())
        end
        Internal.describePoint = function(x, y, z)
            return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
        end
        Internal.logMoveDebug = function() end
        Internal.roundHalf = function(value)
            if value > 0.25 then return 1 end
            if value < -0.25 then return -1 end
            return 0
        end
        Internal.isRepeatedTraversalAttempt = function() return false end
        Internal.beginTraversalAction = function(_, _, _, spec)
            capturedSpec = spec
            return true
        end
        Internal.noteTraversalAttempt = function(_, kind)
            notedKind = kind
        end

        local zombie = {
            getX = function() return zombieX end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            getSquare = function()
                return zombieX < 1 and fromSquare or toSquare
            end,
            getActionStateName = function() return actionState end,
            climbOverFence = function(_, direction)
                climbDirection = direction
                actionState = "climbfence"
            end,
            getForwardDirection = function()
                return { getX = function() return 1 end,
                    getY = function() return 0 end }
            end,
            isCollidedWithDoor = function() return false end,
        }
        local lane = {
            blockedStepFromX = 0.5,
            blockedStepFromY = 0.5,
            blockedStepFromZ = 0,
            blockedStepToX = 1.5,
            blockedStepToY = 0.5,
            blockedStepToZ = 0,
            goalRevision = 4,
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Interactions.lua")

        -- A goal-directed fence probe must not be enough to start a hop.  The lane
        -- has to carry the actor's own failed fence step; otherwise a nearby NPC can
        -- inherit a fence candidate while merely being stalled or pathing alongside
        -- it.
        PNC.TraversalQuery.FindFenceAhead = function()
            return {
                object = fence,
                tall = fenceTall,
                square = fromSquare,
                fromSquare = fromSquare,
                landingSquare = toSquare,
                dirX = 1,
                dirY = 0,
            }
        end
        local unblockedLane = { goalRevision = 3 }
        capturedSpec = nil
        local handled, reason
        handled, reason = Internal.tryDoorOrWindowInteraction(
            zombie, { id = "unblocked-fence-test" }, unblockedLane, 3.5, 0.5, 0
        )
        T.falsy(handled, "goal-directed fence probe started a hop without a bump")
        T.falsy(capturedSpec,
            "unblocked fence probe created a traversal action")
        PNC.TraversalQuery.FindFenceAhead = nil

        handled, reason = Internal.tryDoorOrWindowInteraction(
            zombie, { id = "fence-test" }, lane, 3.5, 0.5, 0
        )
        T.truthy(handled, "blocked fence interaction was not handled")
        T.equal(reason, "fence_climb", "blocked fence interaction reason")
        T.equal(capturedSpec.kind, "fence_climb", "small fence action kind")
        T.equal(capturedSpec.anim, "FenceLow", "small fence profile animation")
        T.equal(capturedSpec.startAnim, "FenceStart",
            "small fence start animation")
        T.equal(capturedSpec.endAnim, "FenceEnd",
            "small fence end animation")
        T.equal(capturedSpec.transitionSettleMs, 0,
            "small fence added an artificial transition pause")
        T.equal(capturedSpec.toX, 1.5, "small fence landing x")
        T.equal(capturedSpec.toY, 0.5, "small fence landing y")
        T.equal(notedKind, "fence_climb", "fence attempt tracking")
        T.equal(invalidationCount, 1,
            "small fence did not invalidate the native path handoff")

        -- Tall fences retain the same custom transfer action.
        fenceTall = true
        zombieX = 0.5
        actionState = "pathfind"
        capturedSpec = nil
        local tallLane = {
            blockedStepFromX = 0.5,
            blockedStepFromY = 0.5,
            blockedStepFromZ = 0,
            blockedStepToX = 1.5,
            blockedStepToY = 0.5,
            blockedStepToZ = 0,
            goalRevision = 5,
        }
        handled, reason = Internal.tryDoorOrWindowInteraction(
            zombie, { id = "tall-fence-test" }, tallLane, 3.5, 0.5, 0
        )
        T.truthy(handled, "tall fence interaction was not handled")
        T.equal(reason, "fence_climb", "tall fence interaction reason")
        T.equal(capturedSpec.kind, "fence_climb", "tall fence action kind")
        T.equal(capturedSpec.toX, 1.5, "tall fence landing x")
        T.equal(capturedSpec.toSquare, toSquare, "tall fence landing square")
        T.equal(invalidationCount, 2,
            "tall fence did not invalidate the native path handoff")

        T.truthy(Internal.shouldSuppressSpecialAction(
            lane, lane.lastSpecialActionKey, 1499
        ), "special-action cooldown ended early")
        T.falsy(Internal.shouldSuppressSpecialAction(
            lane, lane.lastSpecialActionKey, 1500
        ), "special-action cooldown exceeded its boundary")

        -- Regression: when LiveBodyControl.BlockVanillaPassage cancels a native path
        -- at a fence without populating blockedStepToX, a recent lastVanillaFenceGuardAt
        -- must still trigger fence_climb instead of rejecting with fence_not_bumped.
        fenceTall = false
        zombieX = 0.5
        capturedSpec = nil
        Internal.passageFindFenceAhead = function()
            return {
                object = fence,
                tall = false,
                square = fromSquare,
                fromSquare = fromSquare,
                landingSquare = toSquare,
            }
        end
        Internal.passageImprovesGoalDistance = function() return true end
        local guardLane = {
            lastVanillaFenceGuardAt = 950,
            goalRevision = 6,
        }
        handled, reason = Internal.tryDoorOrWindowInteraction(
            zombie, { id = "guard-fence-test" }, guardLane, 3.5, 0.5, 0
        )
        T.truthy(handled, "recent vanilla fence guard hit must start fence_climb without blockedStepToX")
        T.equal(reason, "fence_climb", "vanilla fence guard handoff reason")
        T.equal(guardLane.lastVanillaFenceGuardAt, nil, "vanilla fence guard timestamp cleared once climb starts")
    end)

    T.test("flow_preflight", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = PsychopatzCore or {}
        PNC = PNC or {
            Const = { MODULE = "PNC" },
            Core = { IsClientOnly = function() return false end, Now = function() return 100 end },            ConvoEngine = {},
        }

        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require "PNC/ConvoEngine/PNC_SemanticEngineFacts"
        require "PNC/ConvoEngine/PNC_SemanticEngineEvents"
        require "PNC/ConvoEngine/Registry"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"

        local ResponseCatalog = PNC.ConvoEngine.ResponseCatalog
        local FlowRegistry = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.FlowRegistry)
            or require "PsychopatzCore/ConvoEngine/FlowRegistry"
        local Generator = require "PNC/ConvoEngine/FlowGenerator"

        -- Verify parameterized task / command / quest templateIDs resolve to non-empty fallbacks.
        local okValid, resValid = ResponseCatalog.Preflight("semantic.s10a.valid.check", {
            variants = {
                { id = "default", templateID = "task.consume.active" },
                { id = "friendly", templateID = "command.follow.queued.friendly" },
                { id = "combat", templateID = "combat.horde.ack.engage_default" },
            },
        }, { strictVariants = true })
        T.truthy(okValid, "canonical ConvoPlan templates should pass strict Preflight")

        -- Capture pre-failure counts so preflight failure is proven atomic (zero partial mutation).
        local function countMap(tbl)
            local n = 0
            for _ in pairs(tbl or {}) do n = n + 1 end
            return n
        end

        local poolsBefore = countMap(ResponseCatalog.POOLS)
        local poolRevBefore = ResponseCatalog.REVISION or 0
        local flowRevBefore = FlowRegistry.GetRevision()

        -- Build a synthetic catalog artifact containing both a valid pool and an invalid variant.
        local brokenArtifact = {
            coverage = {
                { id = "BROKEN_ACTION", capabilityID = "pnc:task.broken" },
            },
            responsePools = {
                {
                    id = "semantic.generated.parameterized_task.valid_canary.active",
                    capabilityID = "pnc:task.canary",
                    action = "VALID_CANARY",
                    variants = {
                        { id = "default", templateID = "task.consume.active" },
                    },
                },
                {
                    id = "semantic.generated.parameterized_task.broken_action.active",
                    capabilityID = "pnc:task.broken",
                    action = "BROKEN_ACTION",
                    variants = {
                        { id = "default", templateID = "task.consume.active" },
                        { id = "broken_var", templateID = "missing.unresolvable.template" },
                    },
                },
            },
            flows = {
                {
                    id = "pnc.generated.parameterized_task.pnc.task.broken",
                    nodes = {
                        active = {
                            responsePool = "semantic.generated.parameterized_task.broken_action.active",
                        },
                    },
                },
            },
        }

        local fakeCatalog = { VERSION = 1 }
        local okFail, errFail = pcall(function()
            Generator.Register(fakeCatalog, brokenArtifact)
        end)
        T.falsy(okFail, "preflight must fail closed on unresolvable automatic variant")
        local errText = tostring(errFail or "")
        T.truthy(string.find(errText, "pool=semantic.generated.parameterized_task.broken_action.active", 1, true),
            "diagnostic must name pool: " .. errText)
        T.truthy(string.find(errText, "reason=", 1, true),
            "diagnostic must name reason: " .. errText)
        T.truthy(string.find(errText, "capability=pnc:task.broken", 1, true),
            "diagnostic must name capability: " .. errText)
        T.truthy(string.find(errText, "action=BROKEN_ACTION", 1, true),
            "diagnostic must name action: " .. errText)
        T.truthy(string.find(errText, "template=missing.unresolvable.template", 1, true),
            "diagnostic must name template: " .. errText)
        T.truthy(string.find(errText, "realization=broken_var", 1, true),
            "diagnostic must name realization: " .. errText)

        -- Verify neither ResponseCatalog nor FlowRegistry was partially mutated by valid_canary.
        T.falsy(ResponseCatalog.Get("semantic.generated.parameterized_task.valid_canary.active"),
            "canary pool must not leak into ResponseCatalog when batch preflight fails")
        T.equal(countMap(ResponseCatalog.POOLS), poolsBefore, "pool count unchanged after failed preflight")
        T.equal(ResponseCatalog.REVISION or 0, poolRevBefore, "ResponseCatalog revision unchanged")
        T.equal(FlowRegistry.GetRevision(), flowRevBefore, "FlowRegistry revision unchanged")

        print("pnc_s10a_flow_preflight_smoke PASS")
    end)

    T.test("gift_foundation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Identity/PNC_Identity.lua"
        )
        local Identity = PNC.Identity
        T.truthy(Identity and Identity.Float, "identity seed API is available")

        local Contract = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Gifts/PNC_GiftContract.lua"
        )
        local Adapter = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Gifts/PNC_GiftMarketSenseAdapter.lua"
        )
        local Profile = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Gifts/PNC_GiftPreferenceProfile.lua"
        )
        local Evaluator = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Gifts/PNC_GiftEvaluator.lua"
        )
        local Runtime = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Gifts/PNC_GiftRuntimeEvaluator.lua"
        )

        local instanceCalls = 0
        local definitionCalls = 0
        local api = {
            GetPriceDetailsForInstance = function(fullType, item)
                instanceCalls = instanceCalls + 1
                return {
                    primary = "Food",
                    category = "Food",
                    subcategory = "Fruit",
                    leaf = "Apple",
                    tags = { "Food", "FoodFruit" },
                    expandedTags = { "Food.Fruit", "Food.Fruit.Apple" },
                    price = item and item.instancePrice or 12,
                    priceHeuristic = { role = "edible" },
                }
            end,
            GetPriceDetails = function(fullType)
                definitionCalls = definitionCalls + 1
                return {
                    primary = "Food",
                    category = "Food",
                    subcategory = "Fruit",
                    leaf = "Apple",
                    tags = { "Food", "FoodFruit" },
                    expandedTags = { "Food.Fruit", "Food.Fruit.Apple" },
                    price = 10,
                    priceHeuristic = { role = "edible" },
                }
            end,
            GetTags = function(fullType)
                return {
                    primary = "Food",
                    category = "Food",
                    tags = { "Food", "FoodFruit" },
                    expandedTags = { "Food.Fruit", "Food.Fruit.Apple" },
                }
            end,
        }

        local apple = Adapter.BuildFacts("Base.Apple", {
            instancePrice = 14,
        }, { api = api })
        T.equal(instanceCalls, 1,
            "concrete inventory gifts use MarketSense instance pricing")
        T.equal(definitionCalls, 0,
            "instance pricing does not fall back to definition pricing")
        T.equal(apple.subcategoryKey, "fruit",
            "MarketSense subcategory is retained as a preference key")
        T.equal(apple.leafKey, "apple",
            "MarketSense leaf is retained as a preference key")
        T.equal(apple.price, 14,
            "instance price is retained in gift facts")
        T.truthy(apple.tagSet.foodfruit,
            "MarketSense taxonomy tags are indexed in gift facts")
        T.equal(apple.capabilities.edible, true,
            "gift facts reuse the MarketSense semantic edible capability")

        local definitionApple = Adapter.BuildFacts("Base.Apple", nil, { api = api })
        T.equal(definitionCalls, 1,
            "definition gift facts use the MarketSense definition path")
        T.equal(definitionApple.priceSource, "definition",
            "definition facts retain their pricing source")

        MarketSense = api
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/PNC_ConversationGifts.lua"
        )
        T.equal(PNC.Gifts.IsValidItemType("Base.Apple"), true,
            "MarketSense-backed items are valid gifts even without item-name substrings")
        T.equal(PNC.Gifts.GetItemScore("Base.Apple").marketSense, true,
            "legacy gift entry points can consume MarketSense facts")

        local runtimeEvaluation = Runtime.Evaluate({
            id = "npc-1",
            identitySeed = 4242,
            archetypeID = "General",
        }, { "Base.Apple" })
        local runtimeRepeat = Runtime.Evaluate({
            id = "npc-1",
            identitySeed = 4242,
            archetypeID = "General",
        }, { "Base.Apple" })
        T.truthy(runtimeEvaluation,
            "authoritative gift bridge evaluates MarketSense-backed gifts")
        T.equal(runtimeEvaluation.disposition, runtimeRepeat.disposition,
            "authoritative bridge remains deterministic for one identity seed")
        T.truthy(runtimeEvaluation.diagnostics[1],
            "authoritative bridge retains bounded evaluation diagnostics")

        local seafood = Adapter.BuildFactsFromDetails("Base.Sardine", {
            primary = "Food",
            category = "Food",
            subcategory = "Seafood",
            leaf = "Sardine",
            tags = { "Food", "FoodSeafood" },
            expandedTags = { "Food.Seafood", "Food.Seafood.Fish" },
            price = 22,
        }, { priceSource = "provided" })
        T.equal(seafood.subcategoryKey, "seafood",
            "rich MarketSense subcategories are not collapsed to generic food")

        local authored = Profile.New(12345, "General", {
            favoriteSubcategories = { "fruit" },
            hatedSubcategories = { "seafood" },
        })
        local favorite = Profile.Resolve(authored, apple)
        local hated = Profile.Resolve(authored, seafood)
        T.equal(favorite.disposition, "favorite",
            "authored favorite subcategories override generated preference")
        T.equal(hated.disposition, "hated",
            "authored hated tags override generated preference")
        T.equal(favorite.reason, "authored_override",
            "preference diagnostics identify authored overrides")

        local generatedA = Profile.New(777, "General")
        local generatedB = Profile.New(777, "General")
        local first = Profile.Resolve(generatedA, apple)
        local second = Profile.Resolve(generatedB, apple)
        T.equal(first.disposition, second.disposition,
            "same identity seed produces stable gift disposition")
        T.equal(first.matchKey, second.matchKey,
            "same identity seed produces stable taxonomy match")
        T.falsy(generatedA.itemPreferences,
            "generated preferences do not allocate an item preference map")
        T.falsy(generatedA.preferences,
            "generated preferences are not stored as a persistent preference table")
        T.equal(generatedA.identitySeed, Identity.NormalizeSeed(777, "General"),
            "runtime preference profile reuses the existing identity seed")

        local bundle = Evaluator.Evaluate({
            { itemID = "apple-1", quantity = 4, facts = apple },
            { itemID = "fish-1", quantity = 1, facts = seafood },
        }, authored, {
            personality = { materialism = 0.75 },
            needMultipliers = { fruit = 1.2 },
        })
        T.equal(bundle.accepted, true, "non-empty gift bundle is evaluable")
        T.equal(bundle.totalQuantity, 5, "bundle quantity is aggregated")
        T.near(bundle.totalPrice, 78, 0.0001,
            "bundle price uses MarketSense value times quantity")
        T.equal(#bundle.breakdown, 2, "bundle retains an explainable breakdown")
        T.truthy(bundle.relationshipEffect,
            "evaluator returns a relationship effect without applying it")
        T.contains(bundle.diagnostics[1].detail, "identity seed",
            "evaluation explains that preference state is seed-derived")

        local oneApple = Evaluator.Evaluate({
            { quantity = 1, facts = apple },
        }, authored)
        local fourApples = Evaluator.Evaluate({
            { quantity = 4, facts = apple },
        }, authored)
        T.truthy(fourApples.score < oneApple.score * 4,
            "bundle quantity uses diminishing returns")

        local empty = Evaluator.Evaluate({}, authored)
        T.equal(empty.accepted, false, "empty gift bundle is rejected by evaluation")
        T.equal(empty.totalQuantity, 0, "empty bundle keeps a zero quantity")
        T.equal(empty.status, "empty", "empty bundle exposes a safe status")
    end)

    T.test("grid_region_selector_preview", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        ISPanelJoypad = {
            derive = function(base)
                local derived = {}
                setmetatable(derived, { __index = base })
                return derived
            end,
            new = function(_, x, y, width, height)
                return { x = x, y = y, width = width, height = height }
            end,
            prerender = function() end,
        }
        package.preload["ISUI/ISPanelJoypad"] = function()
            return ISPanelJoypad
        end

        ISUIElement = {
            new = function(_, x, y, width, height)
                return { x = x, y = y, width = width, height = height }
            end,
        }
        package.preload["ISUI/ISUIElement"] = function()
            return ISUIElement
        end

        PsychopatzCore = {
            UI = {
                Theme = { colors = {
                    window = { a = 1, r = 0, g = 0, b = 0 },
                    borderStrong = { a = 1, r = 1, g = 1, b = 1 },
                    accent = { r = 1, g = 1, b = 1 },
                    text = { r = 1, g = 1, b = 1 },
                    textMuted = { r = 1, g = 1, b = 1 },
                    danger = { r = 1, g = 0, b = 0 },
                    success = { r = 0, g = 1, b = 0 },
                } },
                Layout = { Ellipsize = function(value) return value end },
            },
        }

        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return {} end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                new = function() return { levels = {} } end,
                normalize = function(region)
                    return region or { levels = {} }
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegionEditor"] = function()
            return {}
        end
        package.preload["PsychopatzCore/World/PsychopatzSquareRules"] = function()
            return {}
        end

        getCore = function()
            return { getScreenWidth = function() return 1280 end }
        end
        getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end
        getCell = function()
            return { getGridSquare = function() return {} end }
        end

        local Selector = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/World/PsychopatzGridRegionSelector.lua")
        local region = { levels = { [0] = { rows = { [4] = { 0, 2 } } } } }
        local selector = Selector:new({
            player = getSpecificPlayer(0),
            tileValidator = function(x)
                return x <= 1, x <= 1 and nil or "OUTSIDE_BASE"
            end,
        })

        local invalid, count, reason = selector:collectInvalidTiles(region)
        T.equal(count, 1, "selector did not count invalid preview tiles")
        T.equal(reason, "OUTSIDE_BASE", "selector lost invalid tile reason")
        T.equal(invalid.levels[0].rows[4][1], 2,
            "selector invalid preview started at the wrong tile")
        T.equal(invalid.levels[0].rows[4][2], 2,
            "selector invalid preview ended at the wrong tile")

        Selector.instance = selector
        T.truthy(Selector.IsWorldInputOwned(),
            "selector did not claim world input while open")
        T.equal(Selector.WorldInputOwner(), "PsychopatzCore.GridRegionSelector",
            "selector exposed the wrong world-input owner")
        Selector.instance = nil
    end)

    T.test("helicopter_epistemic", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })
        package.path = "../psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path

        local heliState = { active = true, x = 8050, y = 11550 }
        local spatialQueries = 0

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 6 end,
                getWorldAgeHours = function() return 144 end,
            }
        end
        getWorld = function()
            return {
                helicopter = {
                    isActive = function() return heliState.active end,
                    x = heliState.x,
                    y = heliState.y,
                },
            }
        end
        getCell = function()
            return {
                getGridSquare = function(_, x)
                    -- Mock: x >= 8100 is indoors (has a Room), x < 8100 is outdoors
                    if x >= 8100 then
                        return {
                            getRoom = function() return { name = "livingroom" } end,
                        }
                    end
                    return {
                        getRoom = function() return nil end,
                    }
                end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedWorldEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Location = Core.WorldEventLocation
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local outdoorNPC = {
            id = "npc_out", coreActorID = "actor_out", name = "Maya", alive = true,
            x = 8060, y = 11540, z = 0,
        }
        local indoorNPC = {
            id = "npc_in", coreActorID = "actor_in", name = "Leo", alive = true,
            x = 8120, y = 11540, z = 0,
        }
        local farNPC = {
            id = "npc_far", coreActorID = "actor_far", name = "Sora", alive = true,
            x = 12000, y = 4000, z = 0,
        }
        local radioNPC = {
            id = "npc_radio", coreActorID = "actor_radio", name = "Evan", alive = true,
            x = 13000, y = 4000, z = 0,
        }

        PNC = {
            Registry = {
                Get = function(id)
                    local list = { outdoorNPC, indoorNPC, farNPC, radioNPC }
                    for _, r in ipairs(list) do
                        if r.id == id then return r end
                    end
                    return nil
                end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    spatialQueries = spatialQueries + 1
                    return { outdoorNPC, indoorNPC }
                end,
            },
        }

        require "PNC/WorldKnowledge/PNC_WorldKnowledge"
        require "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ"

        ScopedWorldEvents.Reset()
        Observer.Reset()
        CoreWKG.Reset()
        PNC.WorldKnowledge.ResetWorldStateRuntime()
        Location.ClearProviders()
        Location.RegisterProvider("hoomans_town", function(x, y)
            if x >= 8000 and x <= 8200 then
                return {
                    settlementID = "settlement:rosewood",
                    regionID = "region_south",
                    label = "Rosewood",
                    kind = "settlement",
                }
            end
            return nil
        end, 10)

        local res = assert(PNC.WorldKnowledge.ObserveHelicopterEpisode(144, {
            helicopter = {
                isActive = function() return heliState.active end,
                x = heliState.x,
                y = heliState.y,
            },
        }))
        T.equal(res.action, "started", "helicopter started")
        T.equal(spatialQueries, 1, "used single bounded spatial query (no full NPC scan)")
        T.equal(ScopedWorldEvents.GetStats().activeCount, 1, "one canonical ScopedWorldEvents entry for all NPCs")

        -- 1. Outdoor witness has witnessed provenance & location-grounded rendering
        local qOut = PNC.WorldKnowledge.QueryActorFact(outdoorNPC, { factID = res.factID }, 144)
        T.equal(qOut.epistemicStatus, "known", "outdoor witness knows helicopter")
        T.equal(qOut.provenance, "witnessed", "outdoor provenance is witnessed")
        T.truthy(qOut.summary:find("saw a helicopter pass over Rosewood", 1, true) ~= nil,
            "outdoor witness renders grounded location: " .. tostring(qOut.summary))

        -- 2. Indoor nearby listener has environmental provenance & cautious indoor rendering
        local qIn = PNC.WorldKnowledge.QueryActorFact(indoorNPC, { factID = res.factID }, 144)
        T.equal(qIn.epistemicStatus, "known", "indoor listener heard helicopter")
        T.equal(qIn.provenance, "environmental", "indoor provenance is environmental")
        T.equal(qIn.reference.acquisitionPath, "helicopter_indoor_audio", "indoor acquisition path")
        T.truthy(qIn.summary:find("heard a helicopter", 1, true) ~= nil,
            "indoor listener renders hearing helicopter: " .. tostring(qIn.summary))
        T.falsy(qIn.summary:find("saw", 1, true),
            "indoor listener does not falsely claim visual sighting")

        -- 3. Uninformed far NPC is unknown until told; radio recipient gets radio provenance
        local qFarBefore = PNC.WorldKnowledge.QueryActorFact(farNPC, { factID = res.factID }, 144)
        T.equal(qFarBefore.epistemicStatus, "unknown", "far NPC does not know helicopter omnisciently")

        local shared = assert(PNC.WorldKnowledge.PropagateConversation(outdoorNPC, farNPC, {
            authorized = true,
            channel = "conversation",
            now = 145,
        }))
        T.equal(#shared, 1, "told propagation shares single canonical fact")
        local qFarAfter = PNC.WorldKnowledge.QueryActorFact(farNPC, { factID = res.factID }, 145)
        T.equal(qFarAfter.provenance, "told", "far NPC gets told provenance")
        T.equal(qFarAfter.epistemicStatus, "uncertain", "told rumor is uncertain")
        T.truthy(qFarAfter.summary:find("told me", 1, true) ~= nil, "told summary reflects hearsay")

        local radioShared = assert(PNC.WorldKnowledge.PropagateConversation(outdoorNPC, radioNPC, {
            authorized = true,
            channel = "radio",
            now = 146,
        }))
        T.equal(#radioShared, 1, "radio propagation shares same canonical fact")
        local qRadio = PNC.WorldKnowledge.QueryActorFact(radioNPC, { factID = res.factID }, 146)
        T.equal(qRadio.provenance, "radio", "radio provenance preserved")
        T.truthy(qRadio.summary:find("Radio traffic", 1, true) ~= nil, "radio summary reflects radio channel")
    end)

    T.test("husk_late_restore", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local store = {
            -- Production is v2; this deliberately exercises migration of the v1
            -- nine-field row instead of silently dropping an existing-save husk.
            layoutVersion = 1,
            entries = {},
        }
        local records = {}
        local now = 1000

        local function makeList(count)
            return {
                size = function() return count or 0 end,
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
                GenerateID = function(prefix) return prefix .. "_late_restore" end,
                LogWarn = function() end,
                LogInfo = function() end,
                LogDebug = function() end,
            },
            Const = {
                HUSK_LEDGER_MODDATA_KEY = "PNC_LateRestoreTest",
                HUSK_LEDGER_LAYOUT_VERSION = 2,
                HUSK_LEDGER_MATCH_RADIUS = 2,
                HUSK_LEDGER_MAX_ENTRIES = 8,
                HUSK_LEDGER_MAX_PER_RECORD = 2,
                HUSK_LEDGER_TTL_HOURS = 72,
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_FOLLOW = "follow",
                BODY_SHELL_REHYDRATE_ANON_RADIUS = 1.0,
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_RESPAWN_DELAY_MS = 50,
                BODY_SHELL_MAINTENANCE_MS = 1000,
                BODY_SHELL_STARTUP_PASSES = 3,
                BODY_SHELL_STARTUP_SETTLE_MS = 1500,
            },
            Network = {
                BroadcastBodyRemoval = function() end,
            },
            LiveBodyControl = {
                ApplyHumanizedBodyFlags = function() end,
                SuppressZombieSounds = function() end,
            },
        }

        ModData = {
            getOrCreate = function() return store end,
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        PNC.Registry = {
            LiveByID = {},
            Loaded = true,
            EnsureLoaded = function() end,
            Get = function(id) return records[tostring(id)] end,
            ForEach = function(callback)
                for _, record in pairs(records) do callback(record) end
            end,
        }

        local function makeBody(spec)
            local body
            local modData = spec.modData or {}
            local removed = false
            body = {
                getX = function() return spec.x end,
                getY = function() return spec.y end,
                getZ = function() return spec.z or 0 end,
                getPersistentOutfitID = function() return spec.outfitID end,
                getModData = function() return modData end,
                getWornItems = function() return makeList(spec.clothed and 1 or 0) end,
                getItemVisuals = function() return makeList(spec.clothed and 1 or 0) end,
                isDead = function() return removed end,
                removeFromWorld = function() removed = true end,
                removeFromSquare = function() removed = true end,
            }
            body.wasRemoved = function() return removed end
            return body
        end

        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskLedger.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup.lua")

        local Lifecycle = PNC.BodyLifecycle

        local function seedPersistedEntries(rows)
            Lifecycle.HuskLedger.loaded = false
            Lifecycle.HuskLedger.entries = {}
            Lifecycle.HuskLedger.index = {}
            PNC.Storage.Write(PNC.Const.HUSK_LEDGER_MODDATA_KEY, {
                schemaVersion = 2,
                layoutVersion = 2,
                shellCarrierPolicyVersion = 1,
                entries = rows,
                shellOutfitIds = {},
                shellCarrierIds = {},
            })
        end

        -- Legacy row: the old implementation persisted outfit id 0. It must still be
        -- recoverable when the NPC is abstract and the restored body arrives late,
        -- even after the startup coordinator has already gone quiet.
        records.legacy = {
            id = "legacy",
            alive = true,
            presenceState = "abstract",
            x = 100,
            y = 200,
            z = 0,
            runtime = {},
        }
        seedPersistedEntries({
            { 100.4, 200.6, 0, "0", 100, 0, "legacy",
                "audit_after_virtualization" },
        })
        local legacyBody = makeBody({
            x = 100.4, y = 200.6, z = 0, clothed = true, outfitID = 0,
        })
        T.equal(Lifecycle.HuskLedgerCount(), 1, "legacy ledger row did not load")
        T.falsy(Lifecycle.FindHuskEntry(legacyBody),
            "zero-identity row must not identify an ordinary zombie")
        T.falsy(Lifecycle.InterceptLoadedShell(legacyBody, "late_restore"),
            "anonymous zombie must not be intercepted")
        T.equal(legacyBody.wasRemoved(), false,
            "anonymous zombie was deleted by positional coincidence")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "unproven legacy row must remain diagnostic evidence")

        -- Some older startup seeds contain the historical nonzero outfit id even
        -- though the body restored by PZ now reports zero. That mixed row is also a
        -- migration case, not a new identity proof.
        seedPersistedEntries({
            { 150.4, 250.6, 0, "777", 100, 0, "legacy_seed", "startup_seed" },
        })
        records.legacy_seed = {
            id = "legacy_seed",
            alive = true,
            presenceState = "abstract",
            x = 150,
            y = 250,
            z = 0,
            runtime = {},
        }
        local legacySeedBody = makeBody({ x = 150.4, y = 250.6, z = 0 })
        T.falsy(Lifecycle.InterceptLoadedShell(legacySeedBody, "late_seed_restore"),
            "mixed seed must not identify a zero-ID zombie")
        T.equal(legacySeedBody.wasRemoved(), false,
            "mixed seed deleted an unidentified zombie")

        -- Multiplayer can finish startup before this chunk is streamed. A replacement
        -- companion may already be canonical when the old zero-ID startup shell later
        -- enters the server census. That old shell is still a duplicate, but only the
        -- narrow owned/following startup_seed lane may reclaim it.
        seedPersistedEntries({
            { 175.25, 275.25, 0, "888", 100, 0, "mp_late_companion",
                "startup_seed" },
        })
        records.mp_late_companion = {
            id = "mp_late_companion",
            alive = true,
            recruited = true,
            ownerUsername = "alice",
            ownerOnlineID = 41,
            orderSpec = { kind = "follow" },
            presenceState = "live",
            x = 180,
            y = 280,
            z = 0,
            runtime = { bodyLease = "new_mp_lease" },
        }
        local mpCanonical = makeBody({
            x = 180, y = 280, z = 0, outfitID = 999,
            modData = {
                PNC_UUID = "mp_late_companion",
                PNC_NPC = true,
                PNC_BodyKind = "live",
                PNC_BodyLease = "new_mp_lease",
            },
        })
        PNC.Registry.LiveByID.mp_late_companion = mpCanonical
        local mpLateHusk = makeBody({
            x = 175.25, y = 275.25, z = 0, outfitID = 0, clothed = true,
        })
        T.falsy(Lifecycle.FindHuskEntry(mpLateHusk),
            "companion ownership must not prove anonymous identity")
        T.falsy(Lifecycle.InterceptLoadedShell(mpLateHusk, "mp_late_stream"),
            "anonymous companion-position zombie must remain unclaimed")
        T.equal(mpLateHusk.wasRemoved(), false,
            "unidentified zombie near companion was deleted")

        -- The same positional evidence is not sufficient for an unowned neutral.
        seedPersistedEntries({
            { 190.25, 290.25, 0, "777", 100, 0, "mp_neutral",
                "startup_seed" },
        })
        records.mp_neutral = {
            id = "mp_neutral",
            alive = true,
            recruited = false,
            presenceState = "live",
            x = 195,
            y = 295,
            z = 0,
            runtime = { bodyLease = "neutral_lease" },
        }
        local neutralCanonical = makeBody({
            x = 195, y = 295, z = 0, outfitID = 778,
            modData = {
                PNC_UUID = "mp_neutral",
                PNC_NPC = true,
                PNC_BodyKind = "live",
                PNC_BodyLease = "neutral_lease",
            },
        })
        PNC.Registry.LiveByID.mp_neutral = neutralCanonical
        local ordinaryNearOldNeutral = makeBody({
            x = 190.25, y = 290.25, z = 0, outfitID = 0, clothed = true,
        })
        T.falsy(Lifecycle.FindHuskEntry(ordinaryNearOldNeutral),
            "position-only ordinary zombie was attributed to an unowned neutral")
        T.equal(ordinaryNearOldNeutral.wasRemoved(), false,
            "ordinary zombie near an old neutral position was removed")

        -- Vehicle reservation: an anonymous stale shell may be removed, but a marked
        -- canonical passenger body must remain owned by the vehicle lane.
        seedPersistedEntries({
            { 300.4, 400.6, 0, "0", 100, 0, "passenger",
                "audit_after_virtualization" },
        })
        records.passenger = {
            id = "passenger",
            alive = true,
            presenceState = "live",
            x = 300,
            y = 400,
            z = 0,
            runtime = { vehiclePassenger = { active = true } },
        }
        local passengerShell = makeBody({ x = 300.4, y = 400.6, z = 0 })
        T.falsy(Lifecycle.InterceptLoadedShell(passengerShell, "vehicle_shell"),
            "vehicle reservation must not identify an anonymous zombie")
        T.equal(passengerShell.wasRemoved(), false,
            "vehicle reservation deleted an anonymous zombie")

        seedPersistedEntries({
            { 500.4, 600.6, 0, "0", 100, 0, "canonical_passenger",
                "audit_after_virtualization" },
        })
        records.canonical_passenger = {
            id = "canonical_passenger",
            alive = true,
            presenceState = "live",
            x = 500,
            y = 600,
            z = 0,
            runtime = {
                bodyLease = "lease_passenger",
                vehiclePassenger = { active = true },
            },
        }
        local canonical = makeBody({
            x = 500.4,
            y = 600.6,
            z = 0,
            modData = {
                PNC_UUID = "canonical_passenger",
                PNC_NPC = true,
                PNC_BodyKind = "live",
                PNC_BodyLease = "lease_passenger",
            },
        })
        PNC.Registry.LiveByID.canonical_passenger = canonical
        T.falsy(Lifecycle.InterceptLoadedShell(canonical, "vehicle_canonical"),
            "canonical vehicle passenger was intercepted as a husk")
        T.equal(canonical.wasRemoved(), false,
            "canonical vehicle passenger body was removed")
    end)

    T.test("husk_ledger", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")

        local worldHours = 100
        local store = {}

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogDebug = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
                IsManagedNPCBody = function() return false end,
                IsAuthority = function() return true end,
            },
            Const = {
                HUSK_LEDGER_MODDATA_KEY = "Test_HuskLedger",
                HUSK_LEDGER_LAYOUT_VERSION = 1,
                HUSK_LEDGER_MAX_ENTRIES = 4,
                HUSK_LEDGER_MAX_PER_RECORD = 2,
                HUSK_LEDGER_TTL_HOURS = 72,
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
            },
        }

        ModData = {
            getOrCreate = function()
                return store
            end,
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function()
                    return worldHours
                end,
            }
        end

        local function makeZombie(x, y, z, outfitId, populationId)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getPersistentOutfitID = function() return outfitId end,
                persistentId = populationId,
            }
        end

        local function makeRecord(id, x, y, z, hint)
            return {
                id = id,
                x = x,
                y = y,
                z = z,
                liveBodyInstanceID = hint,
                runtime = {},
            }
        end

        T.load(SHARED
            .. "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua")
        T.load(SHARED
            .. "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_HuskLedger.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Ledger = Lifecycle.HuskLedger

        local record = makeRecord("npc_a", 100, 200, 0, "42")
        local loss = makeZombie(100.4, 200.6, 0, 42, 901)

        local entry = Lifecycle.NoteLostBody(record, loss, "removal_after_virtualization")
        T.truthy(entry, "lost body was not recorded")
        T.near(entry.x, 100.4, 0.001, "recorded husk x")
        T.near(entry.y, 200.6, 0.001, "recorded husk y")
        T.equal(entry.outfitId, "42", "recorded outfit identity hint")
        T.equal(entry.populationId, "901", "recorded population identity hint")
        T.equal(entry.npcId, "npc_a", "recorded npc id")
        T.equal(#Ledger.entries, 1, "ledger entry count")
        -- Persistence is a compact positional payload in ModStorage binary shards.
        T.truthy(Lifecycle.SaveHuskLedger(), "husk ledger failed to save")
        local persisted = PNC.Storage.Read(PNC.Const.HUSK_LEDGER_MODDATA_KEY)
        T.equal(#persisted.entries, 1, "persisted husk row count")
        T.near(persisted.entries[1][1], 100.4, 0.001, "packed husk x")
        T.equal(persisted.entries[1][4], "42", "packed outfit identity hint")
        T.equal(persisted.entries[1][7], "npc_a", "packed npc id")
        T.equal(persisted.entries[1][10], "901", "packed population identity hint")
        T.falsy(persisted.entries[1].x, "packed rows must not repeat field names")
        T.equal(Ledger.writes, 1, "ledger write count")

        -- Round trip: reloading from ModStorage reconstructs the same losses.
        Ledger.loaded = false
        Ledger.entries = {}
        Ledger.index = {}
        T.equal(Lifecycle.HuskLedgerCount(), 1, "packed ledger did not reload")
        T.truthy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 0, 42, 901)),
            "reloaded loss is not matchable")
        local reloaded = Ledger.entries[1]
        T.equal(reloaded.npcId, "npc_a", "reloaded npc id")
        T.equal(reloaded.outfitId, "42", "reloaded outfit hint")
        T.equal(reloaded.populationId, "901", "reloaded population hint")
        T.falsy(reloaded.chunkKey == nil, "reloaded entries must be indexed")

        -- A second loss for the same record in the same chunk refreshes the entry
        -- instead of arming a second reap.
        Lifecycle.NoteLostBody(record, makeZombie(101.2, 201.1, 0, 42), "removal_unverified")
        T.equal(#Ledger.entries, 1, "same-chunk loss duplicated the ledger entry")
        T.near(Ledger.entries[1].x, 101.2, 0.001, "refreshed husk x")
        T.equal(Ledger.writes, 1, "refresh counted as a new write")
        T.truthy(Lifecycle.SaveHuskLedger(), "refreshed husk ledger failed to save")
        persisted = PNC.Storage.Read(PNC.Const.HUSK_LEDGER_MODDATA_KEY)
        T.near(persisted.entries[1][1], 101.2, 0.001, "refresh was not re-persisted")

        -- Without an engine identity hint a husk cannot be told apart from an ordinary
        -- zombie, so no reap may be armed.
        local hintless = Lifecycle.NoteLostBody(
            makeRecord("npc_hintless", 300, 300, 0, nil),
            makeZombie(300, 300, 0, nil),
            "audit_body_missing"
        )
        T.falsy(hintless, "identity-less loss armed a reap")
        T.equal(Ledger.skipped, 1, "identity-less loss was not counted as skipped")

        -- Matching is strict: outfit identity, radius and level must all agree.
        T.equal(Lifecycle.FindHuskEntry(makeZombie(101.2, 201.1, 0, 42, 901)),
            Ledger.entries[1], "matching husk body was not found")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 0, 77)),
            "husk matched with the wrong persistent outfit")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 0, 42, 902)),
            "husk matched with the wrong population identity")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(110, 200.6, 0, 42)),
            "husk matched outside the recorded radius")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 1, 42)),
            "outfit and adjacent position must not identify an ordinary zombie")
        T.truthy(Lifecycle.FindHuskEntry(makeZombie(800, 900, 2, 99, 901)),
            "exact population identity survives movement/outfit changes")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 2, 42)),
            "husk matched on another level")

        T.equal(Lifecycle.HuskLedgerCount(), 1, "ledger count before consuming")
        local entry = Ledger.entries[1]
        T.truthy(Lifecycle.ConsumeHuskEntry(entry), "ledger entry was not consumed")
        T.equal(Lifecycle.HuskLedgerCount(), 0, "ledger count after consuming")
        T.falsy(Lifecycle.FindHuskEntry(makeZombie(100.4, 200.6, 0, 42)),
            "consumed husk still matched")

        -- Rearming after a failed removal keeps the loss without duplicating it.
        T.truthy(Lifecycle.HuskLedgerRearm(entry), "ledger rearm was rejected")
        T.truthy(Lifecycle.HuskLedgerRearm(entry), "ledger rearm duplicated the entry")
        T.equal(Lifecycle.HuskLedgerCount(), 1, "ledger count after rearm")
        Lifecycle.ConsumeHuskEntry(entry)

        -- Per-record bound: a presence loop cannot accumulate unbounded losses.
        local index
        for index = 1, 5 do
            Lifecycle.NoteLostBody(
                makeRecord("npc_loop", index * 64, 0, 0, "42"),
                makeZombie(index * 64, 0, 0, 42),
                "loop"
            )
        end
        local loopEntries = 0
        for index = 1, #Ledger.entries do
            if Ledger.entries[index].npcId == "npc_loop" then
                loopEntries = loopEntries + 1
            end
        end
        T.equal(loopEntries, 2, "per-record ledger bound was not enforced")

        -- Total bound: oldest entries are evicted once the ledger is full.
        for index = 1, 6 do
            Lifecycle.NoteLostBody(
                makeRecord("npc_fill_" .. tostring(index), index * 96, 500, 0, "42"),
                makeZombie(index * 96, 500, 0, 42),
                "fill"
            )
        end
        T.truthy(#Ledger.entries <= 4, "ledger total bound was not enforced")

        -- TTL: world time moving forward expires stale losses.
        worldHours = worldHours + 200
        Lifecycle.PumpHuskLedger(2000)
        T.equal(Lifecycle.HuskLedgerCount(), 0,
            "expired losses stayed armed after the ttl")
        T.truthy(Ledger.expired > 0, "expiry was not counted")

        -- Startup seeding: a save created before this lifecycle existed carries husks
        -- whose loss was never observed. The persisted body hint is enough to arm the
        -- reap for them, once per session.
        local seededRecord = makeRecord("npc_seed", 600, 700, 0, nil)
        seededRecord.presenceState = "abstract"
        seededRecord.runtime.startupBodyHint = {
            instanceID = "42",
            populationId = "928",
            x = 600.5,
            y = 700.5,
            z = 0,
        }
        PNC.Registry = {
            Loaded = true,
            LiveByID = {},
            EnsureLoaded = function() end,
            GetLiveZombie = function() return nil end,
            ForEach = function(callback) callback(seededRecord) end,
        }
        T.falsy(Lifecycle.HuskLedgerSeeded, "ledger was seeded before it was asked to")
        T.equal(Lifecycle.SeedHuskLedgerFromRecords(3000), 1,
            "persisted body hint was not seeded")
        T.equal(Lifecycle.SeedHuskLedgerFromRecords(3000), 0,
            "seeding was not once per session")
        local seededEntry = Lifecycle.FindHuskEntry(makeZombie(600.5, 700.5, 0, 42, 928))
        T.truthy(seededEntry, "seeded loss is not matchable")
        T.equal(seededEntry.npcId, "npc_seed", "seeded loss npc id")
        T.near(seededEntry.x, 600.5, 0.001, "seeded loss uses the persisted position")

        local diagnostics = Lifecycle.BuildHuskLedgerDiagnostics()
        T.equal(diagnostics.entries, 1, "ledger diagnostics entry count")
        T.equal(diagnostics.skipped, 1, "ledger diagnostics skip count")

        -- Debug snapshot bounds: this feeds the World Effects window and a multiplayer
        -- payload, so entries and outfit rows are capped and clearing is persisted.
        Lifecycle.NoteShellOutfitID(42)
        for index = 1, 6 do
            Lifecycle.NoteLostBody(
                makeRecord("npc_dbg_" .. tostring(index), 2000 + index * 64, 3000, 0, "42"),
                makeZombie(2000 + index * 64, 3000, 0, 42),
                "debug_fill"
            )
        end
        local snapshot = Lifecycle.BuildHuskDebugSnapshot({
            entryLimit = 3, outfitLimit = 2,
        })
        T.equal(#snapshot.entries, 3, "debug snapshot entry bound")
        T.truthy(snapshot.truncated, "debug snapshot truncation flag")
        T.truthy(snapshot.ledger.estimatedBytes > 0, "debug snapshot size estimate")
        T.equal(snapshot.shellOutfits.count, 1, "debug snapshot shell outfit count")
        T.equal(snapshot.shellOutfits.ids, "42", "debug snapshot shell outfit ids")
        T.falsy(snapshot.bodies.disabled, "debug snapshot spawn gate default")
        T.equal(snapshot.bodies.orphans, 0,
            "orphan census must be inert without a zombie-disabled world")

        -- The learned shell outfit set is bounded so the persisted diagnostics cannot
        -- grow every session (the engine picks an outfit id per call).
        for index = 100, 160 do
            Lifecycle.NoteShellOutfitID(index)
        end
        T.truthy(Lifecycle.ShellOutfitCount() <= 32,
            "learned shell outfit set was not bounded")

        T.truthy(Lifecycle.ClearHuskLedger(), "ledger clear failed")
        T.equal(Lifecycle.HuskLedgerCount(), 0, "ledger clear left entries behind")
        T.truthy(Lifecycle.SaveHuskLedger(), "ledger clear save failed")
        T.equal(#(PNC.Storage.Read(PNC.Const.HUSK_LEDGER_MODDATA_KEY).entries), 0, "ledger clear was not persisted")
    end)

    T.test("husk_lifecycle_end_to_end", function()
        --[[
            End-to-end husk lifecycle.

            Simulates the exact production sequence that produced piling husks:

              1. a live shell is bound and leased (forceLive, the hostile case),
              2. the engine virtualizes it - the body loses its square and its ModData
                 never returns,
              3. presence reconcile must release the record even though forceLive would
                 normally keep it embodied,
              4. the loss must be recorded with an engine identity hint,
              5. the population manager hands the husk back through OnZombieCreate and
                 the reaper must delete it, leaving no anonymous body behind.
        ]]
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local BODY_ROOT = SHARED .. "PNC/Core/Presence/PNC_BodyLifecycle/"

        local records = {}
        local nowMs = 10000
        local nearestDistSq = 10 * 10
        local bodyRemovalBroadcasts = {}

        PNC = {
            Core = {
                Now = function() return nowMs end,
                GenerateID = function(prefix) return prefix .. "_1" end,
                IsAuthority = function() return true end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogDebug = function() end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_FOLLOW = "follow",
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                BODY_TAG_VERSION = 1,
                BODY_LOST_GRACE_MS = 400,
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
                HUSK_REAP_MAX_ATTEMPTS = 4,
            },
            Network = {
                BroadcastBodyRemoval = function(id, instanceID, onlineID, reason)
                    bodyRemovalBroadcasts[#bodyRemovalBroadcasts + 1] = {
                        id = id,
                        instanceID = instanceID,
                        onlineID = onlineID,
                        reason = reason,
                    }
                    return true
                end,
            },
            BehaviorCommon = {},
            PathService = {
                Reset = function() end,
            },
            WorldCensus = {
                GetAll = function() return {} end,
            },
            Presence = {
                -- Mirrors the production early return for an already-live record: the
                -- engine body handle is handed straight back.
                Materialize = nil,
                Internal = {
                    FindNearestPlayer = function()
                        -- Keep this legacy-reaper scenario inside the hard live-body
                        -- envelope. The first square-less frame still deserves the
                        -- body-loss grace window; far/no-player shells are now retired
                        -- immediately by the safety envelope before PZ can virtualize.
                        return { distSq = nearestDistSq }
                    end,
                    ResolveNetwork = function() return nil end,
                },
            },
        }

        PNC.Presence.Materialize = function(record)
            return PNC.Registry.LiveByID[record.id]
        end

        PNC.Registry = {
            LiveByID = {},
            EnsureLoaded = function() end,
            MarkDirty = function() end,
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function(id)
                return PNC.Registry.LiveByID[tostring(id)]
            end,
            ForEach = function(callback)
                local _, record
                for _, record in pairs(records) do
                    callback(record)
                end
            end,
        }

        getCell = function()
            return {
                getZombieList = function()
                    return { size = function() return 0 end }
                end,
            }
        end

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 50 end,
            }
        end

        local function makeBody(outfitId)
            local body
            body = {
                current = { x = 100, y = 200, z = 0 },
                modData = {},
                getModData = function() return body.modData end,
                getPersistentOutfitID = function() return outfitId end,
                getOnlineID = function() return 7 end,
                getX = function() return 100.4 end,
                getY = function() return 200.6 end,
                getZ = function() return 0 end,
                getCurrentSquare = function() return body.current end,
                removeFromWorld = function(self) self.removedFromWorld = true end,
                removeFromSquare = function(self)
                    self.removedFromSquare = true
                    self.current = nil
                end,
            }
            return body
        end

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_State.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskLedger.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveBodies.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskReaper.lua")
        T.load(SHARED .. "PNC/Core/Behaviors/PNC_Behavior_Common.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Decisions.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Abstract.lua")
        T.load(SHARED .. "PNC/Core/Presence/PNC_Presence/PNC_Presence_Reconcile.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Presence = PNC.Presence
        local Reaper = Lifecycle.HuskReaper

        -- 1. A forceLive record with a bound, leased shell.
        local record = {
            id = "npc_e2e",
            alive = true,
            presenceState = "abstract",
            x = 100,
            y = 200,
            z = 0,
            runtime = { forceLive = true },
        }
        records[record.id] = record
        local zombie = makeBody(42)
        T.equal(Lifecycle.StampLiveBody(record, zombie), "body_1",
            "live body was not leased")
        PNC.Registry.LiveByID[record.id] = zombie
        record.presenceState = "live"
        T.equal(zombie.modData.PNC_UUID, record.id, "body was not stamped")

        -- 2. The engine virtualizes the shell: `current` is cleared by removeFromSquare
        -- inside ZombiePopulationManager and the ModData is not persisted anywhere.
        zombie.current = nil

        -- 3. Presence reconcile must release the record even though forceLive would
        -- otherwise short-circuit into Materialize and never reach abstraction. The
        -- first pass only arms the loss grace window; the second pass releases it.
        nowMs = nowMs + 1000
        Presence.Reconcile(record)
        T.equal(record.presenceState, "live",
            "shell was abstracted before the loss grace window elapsed")
        nowMs = nowMs + 500
        Presence.Reconcile(record)
        T.equal(record.presenceState, "abstract",
            "lost shell was not abstracted by reconcile")
        T.equal(record.runtime.bodyLease, nil, "released shell kept its lease")
        T.equal(PNC.Registry.LiveByID[record.id], nil,
            "released shell stayed in the live registry")

        -- 4. The loss is remembered with the engine identity hint that survives
        -- virtualization.
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "virtualized shell was not recorded in the husk ledger")
        local entry = Lifecycle.HuskLedger.entries[1]
        T.equal(entry.npcId, record.id, "ledger entry npc id")
        T.equal(entry.outfitId, "42", "ledger entry identity hint")
        T.near(entry.x, 100.4, 0.001, "ledger entry x")
        T.near(entry.y, 200.6, 0.001, "ledger entry y")

        -- 5. The population manager hands the husk back as an unmarked body, which the
        -- reaper must delete instead of letting it become a permanent world husk.
        local husk = makeBody(42)
        Lifecycle.OnZombieCreate(husk)
        T.equal(#Reaper.pending, 1, "returned husk was not queued")
        nowMs = nowMs + 1000
        T.equal(Lifecycle.PumpHuskReaper(nowMs + 1, true), 1,
            "returned husk was not reaped")
        T.equal(husk.removedFromWorld, true, "husk stayed in the world")
        T.equal(husk.current, nil, "husk still occupies a square")
        T.equal(Lifecycle.HuskLedgerCount(), 0, "reaped husk left its loss armed")
        T.equal(Reaper.reaped, 1, "reap was not counted")
        T.equal(Reaper.abandoned, 0, "clean reap was recorded as abandoned")
        T.equal(#bodyRemovalBroadcasts, 1,
            "verified server husk reap did not broadcast body removal")
        T.equal(bodyRemovalBroadcasts[1].id, record.id,
            "husk body removal broadcast lost the NPC identity")
        T.equal(bodyRemovalBroadcasts[1].onlineID, 7,
            "husk body removal broadcast lost the exact MP online body id")

        -- 6. A husk that comes back wearing a different persistent outfit is not ours
        -- to delete; it must be left alone and the loss must stay armed.
        local otherRecord = {
            id = "npc_e2e_other",
            alive = true,
            presenceState = "abstract",
            x = 400,
            y = 500,
            z = 0,
            runtime = { forceLive = true },
        }
        records[otherRecord.id] = otherRecord
        local otherZombie = makeBody(42)
        Lifecycle.StampLiveBody(otherRecord, otherZombie)
        PNC.Registry.LiveByID[otherRecord.id] = otherZombie
        otherRecord.presenceState = "live"
        otherZombie.current = nil
        nowMs = nowMs + 1000
        Presence.Reconcile(otherRecord)
        nowMs = nowMs + 500
        Presence.Reconcile(otherRecord)
        T.equal(Lifecycle.HuskLedgerCount(), 1, "second loss was not recorded")
        local stranger = makeBody(77)
        Lifecycle.OnZombieCreate(stranger)
        T.equal(#Reaper.pending, 0, "unrelated outfit was queued for reaping")
        Lifecycle.PumpHuskReaper(nowMs + 1, true)
        T.falsy(stranger.removedFromWorld, "unrelated body was removed")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "unmatched loss did not stay armed for a later pass")
    end)

    T.test("husk_reaper", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local BODY_ROOT = SHARED .. "PNC/Core/Presence/PNC_BodyLifecycle/"

        local updateHandler
        Events = { OnZombieUpdate = { Add = function(handler) updateHandler = handler end } }

        local authority = true
        -- The orphan rule is only active in worlds that cannot spawn vanilla zombies,
        -- so the ledger-path sections below run with it off.
        local spawnsDisabled = false
        local nowMs = 5000
        local foreignOwned = {}
        local managed = {}
        local censusBodies = {}
        local reapedLogs = 0

        PNC = {
            Core = {
                Now = function() return nowMs end,
                LogInfo = function(message)
                    if string.find(tostring(message), "husk reaped", 1, true) then
                        reapedLogs = reapedLogs + 1
                    end
                end,
                LogWarn = function() end,
                LogDebug = function() end,
                IsAuthority = function() return authority end,
                IsManagedNPCBody = function(zombie) return managed[zombie] == true end,
            },
            Const = {
                HUSK_LEDGER_MATCH_RADIUS = 2.0,
                HUSK_REAP_MAX_ATTEMPTS = 2,
                HUSK_REAP_PUMP_INTERVAL_MS = 250,
                HUSK_REAP_SWEEP_INTERVAL_MS = 1000,
                HUSK_REAP_PENDING_MAX = 8,
            },
            WorldCensus = {
                GetAll = function() return censusBodies end,
            },
            LiveBodyControl = {
                ApplyHumanizedBodyFlags = function(zombie) zombie.humanized = true end,
                SuppressZombieSounds = function(zombie) zombie.soundsSuppressed = true end,
            },
        }

        IsoWorld = {
            getZombiesDisabled = function() return spawnsDisabled end,
        }

        PNC.Compatibility = {
            ActorOwnership = {
                IsForeignOwned = function(zombie)
                    return foreignOwned[zombie] == true
                end,
            },
        }

        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        local function makeHusk(x, y, z, outfitId, blockRemoval)
            local body
            body = {
                current = { x = x, y = y, z = z },
                modData = {},
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getCurrentSquare = function() return body.current end,
                getPersistentOutfitID = function() return outfitId end,
                getModData = function() return body.modData end,
                removeFromWorld = function(self)
                    self.removedFromWorld = true
                end,
                removeFromSquare = function(self)
                    self.removedFromSquare = true
                    if not blockRemoval then
                        self.current = nil
                    end
                end,
            }
            return body
        end

        local function makeRecord(id, x, y, z, hint)
            return {
                id = id,
                x = x,
                y = y,
                z = z,
                liveBodyInstanceID = hint,
                runtime = {},
            }
        end

        local function armLoss(id, x, y, z, outfitId)
            -- These fixtures represent carriers positively learned from PNC creation.
            PNC.BodyLifecycle.NoteShellCarrierID(outfitId)
            local record = makeRecord(id, x, y, z, tostring(outfitId))
            return PNC.BodyLifecycle.NoteLostBody(
                record, makeHusk(x, y, z, outfitId), "removal_after_virtualization")
        end

        T.load(BODY_ROOT .. "PNC_BodyLifecycle_BodyFactory.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskLedger.lua")
        T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskReaper.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Reaper = Lifecycle.HuskReaper
        local Internal = Lifecycle.Internal
        T.equal(updateHandler, Lifecycle.OnHuskZombieUpdate, "husk update hook not registered")

        -- 1. A husk handed back by the population manager is matched, queued and then
        -- removed on the next pump.
        local entry = armLoss("npc_reap", 100.4, 200.6, 0, 42)
        T.truthy(entry, "husk loss was not armed")
        local husk = makeHusk(100.4, 200.6, 0, 42)
        Lifecycle.OnZombieCreate(husk)
        T.equal(#Reaper.pending, 1, "matched husk was not queued")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "queued husk loss was consumed before removal was verified")
        T.truthy(Lifecycle.HasPendingHuskForRecord("npc_reap"),
            "queued husk was invisible to materialization deduplication")

        T.equal(Lifecycle.PumpHuskReaper(5000, true), 1, "pump reclaimed no husk")
        T.equal(husk.removedFromWorld, true, "husk was not removed from the world")
        T.equal(husk.removedFromSquare, true, "husk was not removed from its square")
        T.equal(husk.current, nil, "husk still occupies a square")
        T.equal(husk.humanized, true, "husk was removed without the safety flags")
        T.equal(Reaper.reaped, 1, "reap counter")
        T.equal(reapedLogs, 1, "reap was not reported")
        T.equal(#Reaper.pending, 0, "pending queue was not drained")
        T.falsy(Lifecycle.HasPendingHuskForRecord("npc_reap"),
            "reaped husk still blocked materialization")

        -- 2. A persisted startup seed is only a future identity hint. It must remain
        -- matchable by the reaper, but it must not block a nearby abstract NPC when no
        -- matching husk is currently present in the world.
        local startupSeed = Lifecycle.NoteLostBody(
            makeRecord("npc_startup_seed", 1100.4, 1200.6, 0, "42"),
            makeHusk(1100.4, 1200.6, 0, 42),
            "startup_seed"
        )
        T.truthy(startupSeed, "startup seed was not armed")
        T.truthy(Lifecycle.FindHuskEntry(makeHusk(1100.4, 1200.6, 0, 42)),
            "startup seed was not matchable")
        T.falsy(Lifecycle.HasPendingHuskForRecord("npc_startup_seed"),
            "startup seed incorrectly blocked materialization")
        T.truthy(Lifecycle.ConsumeHuskEntry(startupSeed),
            "startup seed cleanup failed")

        -- 2b. A persisted non-seed loss is only a future population-manager hint
        -- when no matching unmarked body is loaded. It must not strand the record in
        -- abstract mode for the ledger TTL.
        Lifecycle.NoteShellCarrierID(43)
        local staleEntry = Lifecycle.NoteLostBody(
            makeRecord("npc_stale_ledger", 1200.4, 1300.6, 0, "43"),
            makeHusk(1200.4, 1300.6, 0, 43),
            "audit_body_missing"
        )
        T.truthy(staleEntry, "stale ledger loss was not armed")
        censusBodies = {}
        T.falsy(Lifecycle.HasPendingHuskForRecord("npc_stale_ledger"),
            "stale ledger row blocked materialization without a loaded husk")

        -- An identity-matching unmarked body remains protected even though the
        -- ledger row is persisted rather than queued by the create callback.
        local loadedLedgerHusk = makeHusk(1200.4, 1300.6, 0, 43)
        censusBodies = { loadedLedgerHusk }
        local pendingLoaded, pendingLoadedReason =
            Lifecycle.HasPendingHuskForRecord("npc_stale_ledger")
        T.truthy(pendingLoaded,
            "loaded ledger husk did not block materialization")
        T.equal(pendingLoadedReason, "loaded_husk",
            "loaded ledger husk reported the wrong guard reason")
        censusBodies = {}
        T.truthy(Lifecycle.ConsumeHuskEntry(staleEntry),
            "stale ledger cleanup failed")

        -- 3. Our own body: the factory's spawn window must suppress interception even
        -- when a ledger entry would otherwise match.
        armLoss("npc_own", 300.4, 400.6, 0, 42)
        local own = makeHusk(300.4, 400.6, 0, 42)
        Internal.SpawnInProgress = true
        Lifecycle.OnZombieCreate(own)
        Internal.SpawnInProgress = false
        T.equal(#Reaper.pending, 0, "spawn window did not suppress interception")
        T.equal(Lifecycle.HuskLedgerCount(), 1, "suppressed match consumed the loss")

        -- 4. A marked body belongs to the registry/audit lanes, never the reaper.
        local marked = makeHusk(300.4, 400.6, 0, 42)
        marked.modData.PNC_UUID = "npc_own"
        Lifecycle.OnZombieCreate(marked)
        T.equal(#Reaper.pending, 0, "marked body was queued for reaping")

        -- 5. An unmarked body with no ledger match is untouched.
        local ordinary = makeHusk(500, 500, 0, 7)
        Lifecycle.OnZombieCreate(ordinary)
        T.equal(#Reaper.pending, 0, "ordinary zombie was queued for reaping")

        -- 6. Client side / non-authority instances never reap.
        authority = false
        local foreign = makeHusk(300.4, 400.6, 0, 42)
        Lifecycle.OnZombieCreate(foreign)
        T.equal(#Reaper.pending, 0, "non-authority instance queued a reap")
        authority = true

        -- 7. A removal that does not take keeps the loss so a later pass can retry.
        local stuck = makeHusk(300.4, 400.6, 0, 42, true)
        Lifecycle.OnZombieCreate(stuck)
        T.equal(#Reaper.pending, 1, "stuck husk was not queued")
        Lifecycle.PumpHuskReaper(6000, true)
        T.equal(#Reaper.pending, 0, "failed removal stayed queued forever")
        T.equal(Reaper.failed, 1, "failed removal was not counted")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "failed removal forgot the husk instead of rearming it")
        T.equal(Reaper.abandoned, 0, "unexpected early abandon")

        -- 8. Attempts are bounded: an unreapable husk stops being retried and is kept
        -- only as an expiring diagnostic record, so a refusal cannot loop forever.
        local attempts = 0
        while attempts < 6 and Reaper.abandoned == 0 do
            attempts = attempts + 1
            local stuckAgain = makeHusk(300.4, 400.6, 0, 42, true)
            Lifecycle.OnZombieCreate(stuckAgain)
            Lifecycle.PumpHuskReaper(7000 + attempts * 1000, true)
        end
        T.equal(Reaper.abandoned, 1, "unreapable husk was not abandoned")
        T.truthy(Reaper.failed >= 2, "persistent removal failure was not counted")
        T.equal(Lifecycle.HuskLedgerCount(), 1,
            "abandoned husk was not kept as a bounded record")
        T.falsy(Lifecycle.FindHuskEntry(makeHusk(300.4, 400.6, 0, 42)),
            "abandoned husk was still matchable")

        -- 9. The loaded sweep catches husks whose create event was missed. It must not
        -- touch the abandoned record either.
        local sweepEntry = armLoss("npc_sweep", 800.4, 900.6, 0, 42)
        T.truthy(sweepEntry, "sweep loss was not armed")
        local sweepHusk = makeHusk(800.4, 900.6, 0, 42)
        censusBodies = { sweepHusk }
        Reaper.lastSweepAt = 0
        Reaper.lastPumpAt = 0
        T.truthy(Lifecycle.PumpHuskReaper(20000, true) >= 1,
            "loaded sweep did not reclaim the husk")
        T.equal(sweepHusk.removedFromWorld, true, "swept husk was not removed")

        -- 10. Positive carrier fallback. Spawn settings are not ownership evidence:
        -- ordinary zombies may already exist in an existing save. Only a learned
        -- PNC-only carrier id can trigger the no-ledger fallback.
        T.truthy(Lifecycle.IsShellOutfitID(42), "shell outfit id was not learned")
        T.truthy(Lifecycle.IsShellOutfitID(42), "learned shell outfit not recognized")
        T.falsy(Lifecycle.IsShellOutfitID(7), "unrelated outfit recognized as a shell")
        T.truthy(Lifecycle.IsShellCarrierID(42), "shell carrier id was not learned")

        -- The spawn gate is cached for a short window, so advance the clock past it
        -- before changing the configuration.
        spawnsDisabled = true
        nowMs = nowMs + 2000
        censusBodies = {}
        local ordinaryDisabled = makeHusk(1500.4, 1600.6, 0, 0)
        T.falsy(Lifecycle.IsOrphanedShell(ordinaryDisabled),
            "unmarked ordinary body was treated as an orphan")
        Lifecycle.OnZombieCreate(ordinaryDisabled)
        T.equal(#Reaper.pending, 0,
            "unmarked ordinary body was queued in a zombie-disabled world")

        local orphan = makeHusk(1501.4, 1601.6, 0, 42)
        T.truthy(Lifecycle.IsOrphanedShell(orphan),
            "learned carrier shell was not recognized")
        Lifecycle.OnZombieCreate(orphan)
        T.equal(#Reaper.pending, 1, "orphaned shell was not queued")
        Lifecycle.PumpHuskReaper(30000, true)
        T.equal(orphan.removedFromWorld, true, "orphaned shell was not reclaimed")
        T.equal(Reaper.orphanReaps, 1, "orphan reclaim was not counted")

        -- A foreign-owned body (for example a Bandits NPC shell) is never ours.
        local bandit = makeHusk(1550.4, 1650.6, 0, 0)
        foreignOwned[bandit] = true
        T.falsy(Lifecycle.IsOrphanedShell(bandit),
            "foreign-owned body was treated as an orphan")
        Lifecycle.OnZombieCreate(bandit)
        T.equal(#Reaper.pending, 0, "foreign-owned body was queued")
        foreignOwned[bandit] = nil

        -- Marked bodies stay owned by the registry/audit lanes.
        local markedOrphan = makeHusk(1560.4, 1660.6, 0, 0)
        markedOrphan.modData.PNC_UUID = "someone"
        Lifecycle.OnZombieCreate(markedOrphan)
        T.equal(#Reaper.pending, 0, "marked body was queued as an orphan")

        -- Toggling zombie spawning back on disables the rule entirely.
        spawnsDisabled = false
        nowMs = nowMs + 2000
        local vanillaSafe = makeHusk(1700.4, 1800.6, 0, 7)
        T.falsy(Lifecycle.IsOrphanedShell(vanillaSafe),
            "unlearned vanilla outfit was treated as a carrier")
        Lifecycle.OnZombieCreate(vanillaSafe)
        T.equal(#Reaper.pending, 0,
            "a vanilla-eligible world queued an unmarked zombie")
        Lifecycle.PumpHuskReaper(31000, true)
        T.falsy(vanillaSafe.removedFromWorld, "vanilla-eligible body was removed")

        local report = Lifecycle.DebugHuskReport()
        T.contains(report, "shellOutfits=2", "husk report shell outfit count")
        T.contains(report, "orphans=", "husk report orphan census")
        T.contains(report, "fingerprint=", "husk report fingerprint census")
        T.contains(report, "reaped=", "husk report reap count")

        local diagnostics = Lifecycle.BuildHuskReaperDiagnostics()
        T.truthy(diagnostics.reaped >= 2, "reaper diagnostics reap count")
        T.equal(diagnostics.pending, 0, "reaper diagnostics pending count")
        T.equal(diagnostics.abandoned, 1, "reaper diagnostics abandon count")

        -- 11. A queued husk can cross the virtualization boundary again before the
        -- deferred removal pump. It must not consume its ledger identity merely
        -- because the Lua object is already detached; the next incarnation must still
        -- map back to the same NPC.
        local vanishedEntry = armLoss("npc_requeue", 1800.4, 1900.6, 0, 45)
        T.truthy(vanishedEntry, "vanishing husk loss was not armed")
        T.truthy(Lifecycle.IsShellCarrierID(45),
            "historical carrier id was not learned")
        local vanished = makeHusk(1800.4, 1900.6, 0, 45)
        Lifecycle.OnZombieCreate(vanished)
        T.equal(#Reaper.pending, 1, "vanishing husk was not queued")
        vanished.current = nil
        Lifecycle.PumpHuskReaper(32000, true)
        T.equal(#Reaper.pending, 0, "detached husk stayed queued")
        T.falsy(vanished.removedFromWorld,
            "already-virtualized husk was reported as removed")
        T.equal(Lifecycle.FindHuskEntry(makeHusk(1800.4, 1900.6, 0, 45)),
            vanishedEntry,
            "detached husk identity was consumed before removal")
        local returnedVanished = makeHusk(2200.4, 2300.6, 0, 45)
        censusBodies = { returnedVanished }
        Lifecycle.OnZombieCreate(returnedVanished)
        T.equal(#Reaper.pending, 1,
            "historical carrier husk at a new position was not associated")
        T.equal(Reaper.pending[1].entry.npcId, "npc_requeue",
            "historical carrier husk became anonymous")
        Lifecycle.PumpHuskReaper(33000, true)
        T.equal(returnedVanished.removedFromWorld, true,
            "historical carrier husk was not reaped")

        -- 12. Distinct carrier ids from repeated live/abstract churn remain separate
        -- ledger rows instead of overwriting the old shell identity.
        local firstHistory = armLoss("npc_history", 2400.4, 2500.6, 0, 46)
        local secondHistory = armLoss("npc_history", 2401.4, 2501.6, 0, 47)
        T.truthy(firstHistory and secondHistory,
            "repeated carrier losses were not recorded")
        T.truthy(Lifecycle.IsShellCarrierID(46),
            "first repeated carrier id was not learned")
        T.truthy(Lifecycle.IsShellCarrierID(47),
            "second repeated carrier id was not learned")
        T.equal(Lifecycle.FindHuskEntry(makeHusk(2400.4, 2500.6, 0, 46)),
            firstHistory,
            "old carrier row was overwritten by the newest loss")
        T.equal(Lifecycle.FindHuskEntry(makeHusk(2401.4, 2501.6, 0, 47)),
            secondHistory,
            "new carrier row was not retained")

        -- Late outfit initialization / missed creation must be caught before the
        -- census sweep. Both normal and saturated queues suppress combat.
        Reaper.pending = {}
        censusBodies = {}
        local carrier = 100 * 65536 + 7
        local lateEntry = armLoss("late_hat", 10, 10, 0, carrier)
        local late = makeHusk(10, 10, 0, carrier + 32768)
        late.setTarget = function(self, target) self.target = target end
        late.setUseless = function(self, value) self.useless = value end
        late.target = "player"
        Lifecycle.OnHuskZombieUpdate(late)
        T.equal(late.target, nil, "late restored shell retained player target")
        T.truthy(late.useless, "late restored shell retained zombie AI")
        T.equal(Reaper.pending[1].entry, lateEntry, "hat change lost ledger association")
        late.target = "player"
        late.useless = false
        Lifecycle.OnHuskZombieUpdate(late)
        T.equal(#Reaper.pending, 1, "update duplicated pending entry")
        T.truthy(late.useless, "pending shell was not neutralized again")
        PNC.Const.HUSK_REAP_PENDING_MAX = 1
        local overflow = makeHusk(12, 12, 0, carrier)
        overflow.setUseless = function(self, value) self.useless = value end
        Lifecycle.OnHuskZombieUpdate(overflow)
        T.truthy(overflow.useless, "full queue left proven husk dangerous")
        T.equal(#Reaper.pending, 1, "queue exceeded bound")
        Lifecycle.PumpHuskReaper(40000, true)
        T.truthy(late.removedFromWorld, "late restored husk not removed")
        Lifecycle.OnHuskZombieUpdate(overflow)
        Lifecycle.PumpHuskReaper(41000, true)
        T.truthy(overflow.removedFromWorld, "overflow husk did not retry")
        local client = makeHusk(12, 12, 0, carrier)
        authority = false
        Lifecycle.OnHuskZombieUpdate(client)
        T.equal(#Reaper.pending, 0, "MP client queued authoritative removal")
        authority = true
        local ordinary = makeHusk(12, 12, 0, carrier + 1)
        Lifecycle.OnHuskZombieUpdate(ordinary)
        T.equal(#Reaper.pending, 0, "ordinary zombie queued as husk")
        local protected = makeHusk(12, 12, 0, carrier)
        managed[protected] = true
        Lifecycle.OnHuskZombieUpdate(protected)
        T.equal(#Reaper.pending, 0, "active NPC queued as husk")
        foreignOwned[protected] = true
        managed[protected] = nil
        Lifecycle.OnHuskZombieUpdate(protected)
        T.equal(#Reaper.pending, 0, "foreign NPC queued as husk")
    end)

    T.test("identity_deterministic_name", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Identity = {}, ConvoEngine = {} }
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Names.lua")

        local descriptor = {
            isFemale = function() return false end,
            setFemale = function(self, value) self.female = value end,
            getForename = function() return "FactoryRandom" end,
            getSurname = function() return "FactorySurname" end,
        }
        SurvivorFactory = {
            FemaleForenames = { "CoreNativeAda", "CoreNativeBea" },
            MaleForenames = { "CoreNativeCal", "CoreNativeDan" },
            Surnames = { "CoreNativeNorth", "CoreNativeSouth" },
            CreateSurvivor = function() return descriptor end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Factory.lua")

        local source = {
            id = "npc_deterministic_name",
            identitySeed = "identity-seed-a",
            saveSeed = "save-seed-a",
            isFemale = false,
            archetypeID = "General",
        }
        local first = PNC.Identity.GenerateResolvedIdentity(source)
        local second = PNC.Identity.GenerateResolvedIdentity(source)
        T.equal(first.displayName, second.displayName,
            "NPC generated name is stable for save and identity seeds")
        T.truthy(string.find(first.displayName, "CoreNative", 1, true) ~= nil,
            "NPC generated name uses the Core native catalog")
        T.falsy(string.find(first.displayName, "Factory", 1, true) ~= nil,
            "NPC name does not inherit SurvivorFactory global random name")

        local sharedSurname = PNC.Identity.GenerateResolvedIdentity({
            id = "npc_shared_surname",
            identitySeed = "identity-seed-shared",
            saveSeed = "save-seed-a",
            isFemale = false,
            surname = "RelativeFamily",
        })
        T.truthy(string.find(sharedSurname.displayName, "RelativeFamily", 1, true)
            ~= nil, "explicit surname override is retained")
        T.falsy(string.find(sharedSurname.displayName, "FactorySurname", 1, true)
            ~= nil, "missing first name still comes from deterministic Core")

        local sharedForename = PNC.Identity.GenerateResolvedIdentity({
            id = "npc_shared_forename",
            identitySeed = "identity-seed-shared",
            saveSeed = "save-seed-a",
            isFemale = false,
            forename = "RelativeFirst",
        })
        T.truthy(string.find(sharedForename.displayName, "RelativeFirst", 1, true)
            ~= nil, "explicit first-name override is retained")
        T.falsy(string.find(sharedForename.displayName, "FactorySurname", 1, true)
            ~= nil, "missing surname still comes from deterministic Core")
    end)
end)

return T.finish("presence_body.presence_body_charlie")
