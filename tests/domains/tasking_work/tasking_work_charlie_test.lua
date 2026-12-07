-- Consolidated ProjectHoomans domain test suite: tasking_work/tasking_work_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("tasking_work.tasking_work_charlie", function()
    T.test("facility_debug_work", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local normalizer, jobName, handler
        local move
        local requestedScene
        local positioned
        local facing
        local pathResets = 0
        local worldHour = 10
        local sleepSurfaceSat
        local sleepResting
        local sleepBed
        local sleepWakePumps = 0
        local sleepAwakeFinished = false
        local sleepAwakePlays = 0
        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            OrderSystem = {
                RegisterNormalizer = function(_, value) normalizer = value end,
                SetOrder = function(record, order) record.orderSpec = order end,
            },
            JobSystem = { RegisterOrder = function(_, value) jobName = value end },
            BehaviorRegistry = { Register = function(_, value) handler = value end },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function(_, _, reason) move = reason end,
                MoveRecord = function(_, _, x, y, z, _, _, reason)
                    move = { x = x, y = y, z = z, reason = reason }
                end,
            },
            AnimationScenes = {
                Request = function(record, _, sceneId)
                    requestedScene = sceneId
                    record.runtime.animationScene = { id = sceneId }
                    return true
                end,
            },
            LiveBodyControl = {
                SetAuthoritativePosition = function(_, x, y, z)
                    positioned = { x = x, y = y, z = z }
                end,
            },
            PathService = {
                Reset = function(_, targetRecord)
                    pathResets = pathResets + 1
                    targetRecord.runtime.pathing = nil
                    targetRecord.runtime.localNavigation = nil
                end,
            },
            NeedsUtils = { WorldAgeHours = function() return worldHour end },
            IndividualNeeds = {
                Modify = function(record, needType, amount)
                    record.needs[needType] = math.max(0,
                        math.min(1, record.needs[needType] + amount))
                    return record.needs[needType]
                end,
            },
        }
        IsoDirections = { E = "east", S = "south" }

        require "PNC/Core/Facilities/PNC_FacilityJobs_Definitions"
        require "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityEffects"
        require "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior"
        T.equal(jobName, "FacilityActivity", "facility activity job registration")
        T.equal(type(handler), "function", "facility behavior registration")

        local order = normalizer({}, {
            capability = "sleep", facilityId = "barracks_a",
            componentId = "bed_a", x = 10, y = 5, z = 0,
        })
        local record = {
            x = 0, y = 0, z = 0, orderSpec = order,
            needs = { fatigue = 0.8 },
            runtime = {
                facilityActivity = { capability = "sleep" },
                pathing = { phase = "active" },
                localNavigation = { nativeActive = true },
            },
        }
        T.equal(handler(record, nil, jobName, 0), true, "travelling handler")
        T.equal(record.runtime.facilityActivity.phase, "TRAVELLING", "travel phase")
        T.equal(move.reason, "facility_activity", "production movement request")

        record.x, record.y = 10, 5
        T.equal(handler(record, {}, jobName, 0), true, "working handler")
        T.equal(record.runtime.facilityActivity.phase, "STARTING", "scene start phase")
        T.equal(move, "facility_working", "arrival movement hold")
        T.equal(pathResets, 1, "arrival releases native path ownership")
        T.equal(record.runtime.pathing, nil, "stale movement lane cleared before sleep")
        T.equal(requestedScene, "facility.sleep.floor", "floor sleep is the fallback scene")
        T.equal(record.activeJob, "Sleep", "sleep activity drives needs model")

        worldHour = 11
        T.equal(PNC.FacilityJobs.OnSceneTick(record, {},
            record.runtime.animationScene, 1000), true, "sleep scene remains active")
        T.equal(record.needs.fatigue < 0.8, true, "sleep scene cures fatigue")

        record.needs.fatigue = 0.1
        worldHour = 12
        T.equal(PNC.FacilityJobs.OnSceneTick(record, {},
            record.runtime.animationScene, 2000), false, "rested NPC completes sleep")
        T.equal(record.runtime.facilityActivity.completionRequested, true,
            "sleep completion is recorded")

        requestedScene, positioned = nil, nil
        local bedOrder = normalizer({}, {
            capability = "sleep", facilityId = "barracks_a",
            componentId = "bed_b", x = 11.5, y = 5.5, z = 0,
            interactionX = 12, interactionY = 5.5, interactionZ = 0,
            interactionAxis = "x", sceneId = "facility.sleep.bed",
            sleepSurface = "bed",
        })
        local bedZombie = {
            getX = function() return 11.5 end,
            getY = function() return 5.5 end,
            getZ = function() return 0 end,
            setSitOnFurnitureObject = function(_, value) end,
            setSitOnFurnitureDirection = function(_, value) end,
            setIsResting = function(_, value) sleepResting = value end,
            setBed = function(_, value) sleepBed = value end,
            reportEvent = function() end,
            setOnFloor = function() end,
            setSitOnGround = function() end,
            clearVariable = function() end,
            getVariableBoolean = function(_, key)
                return key == "BumpAnimFinished" and sleepAwakeFinished
                    or false
            end,
            setForwardIsoDirection = function(_, value) facing = value end,
        }
        local bedObject = {
            setSatChair = function(_, value) sleepSurfaceSat = value end,
        }
        PNC.SleepRuntime.LiveObjects["npc:bed"] = bedObject
        local bedRecord = {
            id = "npc:bed",
            x = 11.5, y = 5.5, z = 0, orderSpec = bedOrder,
            needs = { fatigue = 0.8 },
            runtime = { facilityActivity = { capability = "sleep" } },
        }
        T.equal(handler(bedRecord, bedZombie, jobName, 0), true,
            "bed sleep handler starts from approach tile")
        T.equal(positioned.x, 12, "bed sleeper is moved to furniture center")
        T.equal(positioned.y, 5.5, "bed sleeper center y")
        T.equal(facing, "east", "bed sleeper follows furniture axis")
        T.equal(requestedScene, "facility.sleep.bed", "bed XML scene selected")
        T.equal(bedRecord.runtime.facilityActivity.sleepSurface, "bed",
            "runtime exposes selected sleep surface")

        T.equal(sleepResting, true, "bed sleeper enters native resting state")
        T.equal(sleepBed, bedObject, "bed sleeper retains its native bed object")
        T.equal(sleepSurfaceSat, true, "bed surface is occupied during sleep")
        sleepWakePumps = 0
        PNC.Animation = {
            PlayBump = function(_, _, bump)
                if bump == "AwakeBed" then sleepAwakePlays = sleepAwakePlays + 1 end
                return true
            end,
            MaintainBump = function() end,
            FinishBump = function() end,
            PumpBumpRelease = function()
                sleepWakePumps = sleepWakePumps + 1
                return sleepWakePumps == 1
            end,
        }
        PNC.FacilityJobs.OnSceneStopped(
            bedRecord,
            bedZombie,
            { id = "facility.sleep.bed" },
            "interrupted:command"
        )
        bedRecord.runtime.animationScene = nil
        T.equal(bedRecord.runtime.facilityActivity.sleepWakePending, true,
            "sleep interruption enters the wake transaction")
        T.equal(sleepResting, true,
            "sleep interruption clears resting state only after bump release")
        T.equal(sleepSurfaceSat, true,
            "sleep interruption clears furniture occupancy only after bump release")
        T.equal(handler(bedRecord, bedZombie, jobName, 0), true,
            "sleep wake waits for the native bump release boundary")
        T.equal(bedRecord.runtime.facilityActivity.sleepWakePending, true,
            "sleep wake transaction ended before native release")
        sleepAwakeFinished = true
        T.equal(handler(bedRecord, bedZombie, jobName, 0), true,
            "sleep wake starts the bed wake animation")
        T.equal(sleepAwakePlays, 1, "bed wake animation was not started")
        T.equal(handler(bedRecord, bedZombie, jobName, 0), true,
            "sleep wake completes after the bed wake animation")
        T.equal(bedRecord.runtime.facilityActivity, nil,
            "interrupted sleep activity is cleared after waking")
        T.equal(sleepResting, false,
            "waking clears the native resting state")
        T.equal(sleepBed, nil, "waking clears the native bed object")
        T.equal(sleepSurfaceSat, false,
            "waking releases the furniture occupancy")

        local seatSat
        local seatSitting
        local seatObject = {
            isFurnitureOccupied = function() return false end,
            setSatChair = function(_, value) seatSat = value end,
        }
        local seatX, seatY, seatZ = 0, 0, 0
        local seatZombie = {
            getX = function() return seatX end,
            getY = function() return seatY end,
            getZ = function() return seatZ end,
            setSitOnFurnitureObject = function(_, value) seatObject.owner = value end,
            setSitOnFurnitureDirection = function(_, value) seatObject.direction = value end,
            setSittingOnFurniture = function(_, value) seatSitting = value end,
            setIsResting = function(_, value) seatObject.resting = value end,
            setBed = function(_, value) seatObject.bed = value end,
            setVariable = function(_, key, value) seatObject[key] = value end,
            clearVariable = function(_, key) seatObject[key] = nil end,
            setForwardIsoDirection = function(_, value) facing = value end,
        }
        PNC.SeatingRuntime.LiveObjects["npc:chair"] = seatObject
        PNC.FacilityResources = {
            BuildSeatSpots = function(character, object)
                T.equal(character, seatZombie,
                    "live seat refresh evaluates against the current body")
                T.equal(object, seatObject,
                    "live seat refresh evaluates against the reserved furniture")
                return {
                    {
                        x = 10.25, y = 5.75, z = 0,
                        direction = "E", side = "Front",
                        approachKey = "E:Front", valid = true,
                    },
                    {
                        x = 10.25, y = 6.75, z = 0,
                        direction = "S", side = "Front",
                        approachKey = "S:Front", valid = true,
                    },
                }
            end,
        }
        local seatOrder = normalizer({}, {
            capability = "living", facilityId = "home_a", resourceKey = "seat:a",
            resourceKind = "seating_surface", seating = true,
            x = 10.25, y = 5.75, z = 0, seatDirection = "E", seatSide = "Front",
            approachKey = "E:Front", validSpot = true,
        })
        local seatRecord = {
            id = "npc:chair", x = 0, y = 0, z = 0, orderSpec = seatOrder,
            runtime = { facilityActivity = {
                capability = "living", seating = true, resourceKind = "seating_surface",
                resourceKey = "seat:a", resource = {}, seatDirection = "E",
                seatSide = "Front", approachKey = "E:Front", validSpot = true,
            } },
        }
        T.equal(handler(seatRecord, seatZombie, jobName, 0), true,
            "chair seating keeps travelling until its exact anchor is reached")
        seatX, seatY, seatZ = 10.25, 5.75, 0
        seatRecord.x, seatRecord.y, seatRecord.z = seatX, seatY, seatZ
        T.equal(handler(seatRecord, seatZombie, jobName, 0), true,
            "chair seating starts at the exact SeatingManager anchor")
        T.equal(positioned.x, 10.25, "chair seating snaps to the anchor x")
        T.equal(positioned.y, 5.75, "chair seating snaps to the anchor y")
        T.equal(seatSat, true, "chair is marked occupied while the NPC is seated")
        T.equal(seatSitting, true, "NPC receives the furniture sitting state")
        T.equal(requestedScene, "facility.living.sitFurniture",
            "chair seating selects the dedicated furniture scene")
        T.equal(seatRecord.runtime.facilityActivity.phase, "STARTING",
            "chair seating enters the scene startup phase")

        PNC.SeatingRuntime.LiveObjects["npc:chair-retry"] = seatObject
        local retryOrder = normalizer({}, {
            capability = "living", facilityId = "home_a", resourceKey = "seat:a",
            resourceKind = "seating_surface", seating = true,
            x = 10.25, y = 5.75, z = 0, seatDirection = "E", seatSide = "Front",
            approachKey = "E:Front", validSpot = true,
        })
        local retryRecord = {
            id = "npc:chair-retry", x = 10.25, y = 5.75, z = 0,
            orderSpec = retryOrder,
            runtime = {
                pathing = { phase = "blocked" },
                facilityActivity = {
                    capability = "living", seating = true,
                    resourceKind = "seating_surface", resourceKey = "seat:a",
                    resource = {}, seatDirection = "E", seatSide = "Front",
                    approachKey = "E:Front", validSpot = true,
                },
            },
        }
        T.equal(handler(retryRecord, seatZombie, jobName, 0), true,
            "blocked chair approach is retried")
        T.equal(retryRecord.orderSpec.approachKey, "S:Front",
            "blocked chair approach advances to the next valid spot")
        T.equal(move.x, 10.25, "seat retry keeps the alternate approach x")
        T.equal(move.y, 6.75, "seat retry moves to the alternate approach y")
        T.truthy(retryRecord.runtime.facilityActivity.failedApproaches["E:Front"],
            "blocked chair approach is remembered as failed")

        local originalSceneRequest = PNC.AnimationScenes.Request
        PNC.AnimationScenes.Request = function() return false, "scene_missing" end
        local failedStart = normalizer({}, {
            capability = "sleep", facilityId = "barracks_a",
            x = 0, y = 0, z = 0,
        })
        local failedStartRecord = {
            id = "npc:scene-start-failure", x = 0, y = 0, z = 0,
            orderSpec = failedStart,
            runtime = { facilityActivity = {
                capability = "sleep", taskLeaseId = "", lastProgressAt = 1,
            } },
        }
        local failedStartBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        T.equal(handler(failedStartRecord, failedStartBody, jobName, 0), true,
            "scene startup failure remains recoverable on the first attempt")
        T.truthy(failedStartRecord.runtime.facilityActivity,
            "scene startup failure cleared the activity too early")
        T.equal(handler(failedStartRecord, failedStartBody, jobName, 0), true,
            "scene startup failure retries on the second attempt")
        T.truthy(failedStartRecord.runtime.facilityActivity,
            "scene startup retry cleared the activity too early")
        T.equal(handler(failedStartRecord, failedStartBody, jobName, 0), true,
            "scene startup failure completes its bounded retry window")
        T.equal(failedStartRecord.runtime.facilityActivity, nil,
            "repeated scene startup failure left a stale facility activity")
        PNC.AnimationScenes.Request = originalSceneRequest
    end)

    T.test("facility_work_target_standable", function()
        -- A stockpile reconstruct used to block at 0% with the Constructor one tile away
        -- from the goal. The work target for a region facility was the region's first
        -- tile, which the stockpile's own containers occupy, so the engine reported
        -- native_path_unreachable forever. Region work targets must be standable.
        -- uses shared kernel T
        T.addPackagePaths()

        local standable = {}
        local function mark(x, y, z) standable[x .. ":" .. y .. ":" .. z] = true end

        local squares = {}
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function() return true end,
                containsPoint = function() return true end,
                countTiles = function() return 1 end,
                normalize = function(region) return region end,
            }
        end

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if not standable[x .. ":" .. y .. ":" .. z] then return nil end
                    return {
                        hasFloor = function() return true end,
                        isFree = function() return true end,
                    }
                end,
            }
        end

        PNC = {
            World = { SquareRules = nil },
            SettlementRepository = {},
            FacilityValidationService = {},
            FacilityDefinitions = { RequiresWorkZone = function() return false end },
            FacilityCostService = {},
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityService/PNC_FacilityService_Targets.lua")

        -- Stockpile-shaped region: a 3x3 block whose corner tile is the one the old
        -- resolver returned, occupied by the storage containers.
        local region = { levels = { [0] = { rows = {} } } }
        for y = 11280, 11282 do
            region.levels[0].rows[y] = { 7900, 7902 }
        end

        local facility = { id = "facility:stockpile",
            constructionRegion = region, componentIds = {} }

        -- Nothing standable at all: fall back to the previous behaviour (the region's
        -- first tile) rather than reporting no target.
        local point, reason = Service.ResolveWorkTarget(facility)
        T.truthy(point ~= nil, "work target still resolves when nothing is standable")
        T.falsy(reason ~= nil, "a fallback target reports no reason")
        T.equal(point.x, 7900, "fallback keeps the region's first tile")

        -- A free tile elsewhere inside the region is preferred.
        mark(7901, 11281, 0)
        point = Service.ResolveWorkTarget(facility)
        T.truthy(point ~= nil, "region scan produced a target")
        T.equal(point.x, 7901, "free tile inside the region is used")
        T.equal(point.y, 11281, "free tile inside the region is used (y)")
        T.equal(point.role, "facility.footprint",
            "region target keeps the footprint role")

        -- Only a neighbour is free: expand outwards from the region.
        standable = {}
        mark(7903, 11280, 0)
        point = Service.ResolveWorkTarget(facility)
        T.truthy(point ~= nil, "neighbour scan produced a target")
        T.equal(point.x, 7903, "adjacent standable tile is used")
        T.truthy(point.adjacentToRegion == true,
            "adjacent target is flagged as outside the region")
    end)

    T.test("home_duty", function()
        -- uses shared kernel T
        local arrivals = {}
        local startedRequest
        local released
        local abstracted
        local reconciled
        local broadcast
        local provisionOrder
        local cancelledProvision
        local nearestNode = {
            id = "stockpile-1", x = 15, y = 16, z = 0, radius = 2,
        }
        local nearestQuery

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function(id)
                    if id == "zone-1" then
                        return { geometry = {
                            levels = { [0] = { rows = {
                                [10] = { 10, 20 }, [15] = { 10, 20 },
                                [20] = { 10, 20 },
                            } } },
                            minX = 10, maxX = 20, minY = 10, maxY = 20,
                        } }
                    end
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(region, x, y)
                    return x >= region.minX and x <= region.maxX
                        and y >= region.minY and y <= region.maxY
                end,
            }
        end

        PNC = {
            Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract",
                ORDER_FOLLOW = "follow", ORDER_CAMP = "camp" },
            Core = { Now = function() return 1234 end },
            BaseService = {
                Get = function(id)
                    return id == "base-1" and {
                        id = "base-1", colonyId = "colony-1",
                        baseZoneId = "zone-1",
                    } or nil
                end,
                GetForColony = function(id)
                    return id == "colony-1" and {
                        id = "base-1", colonyId = "colony-1",
                        baseZoneId = "zone-1",
                    } or nil
                end,
            },
            StockpileAccessService = {
                FindNearest = function(baseId, x, y, z)
                    nearestQuery = { x = x, y = y, z = z }
                    if baseId == "base-1" then
                        return nearestNode
                    end
                end,
            },
            Travel = {
                Model = { IsActive = function(travel)
                    return travel and travel.state == "en_route"
                end },
                Arrivals = { RegisterHandler = function(id, handler)
                    arrivals[id] = handler
                end },
                Service = {
                    Start = function(record, request)
                        startedRequest = request
                        local journey = { journeyId = "journey-home", state = "en_route",
                            metadata = request.metadata }
                        record.travel = journey
                        return journey
                    end,
                    Cancel = function(record)
                        record.travel.state = "cancelled"
                        return true
                    end,
                },
            },
            OrderSystem = { SetOrder = function(record, order)
                record.orderSpec = order
            end },
            Registry = {
                MarkDirty = function() end,
            },
            WorkService = {
                Queries = {
                    Get = function(id)
                        return provisionOrder and id == provisionOrder.id
                            and provisionOrder or nil
                    end,
                },
                Commands = {
                    Cancel = function(id, reason)
                        if not provisionOrder or id ~= provisionOrder.id then
                            return false, "WORK_ORDER_UNAVAILABLE"
                        end
                        cancelledProvision = tostring(id) .. ":" .. tostring(reason)
                        return true, provisionOrder
                    end,
                    ReleaseWorker = function(id, reason)
                        released = id .. ":" .. reason
                        return true
                    end,
                },
            },
            Presence = {
                Abstract = function(record, reason)
                    abstracted = reason
                    record.presenceState = "abstract"
                    return true
                end,
                Reconcile = function() reconciled = true end,
            },
            SpatialIndex = { UpdateNPC = function() end },
            Network = { BroadcastRecord = function(_, reason) broadcast = reason end },
        }

        T.load(T.path("ProjectHoomans", "server", "PNC/Production/PNC_HomeDutyService.lua"))

        local cancelledTask
        local cancelledFishing
        local activeFishingJob = { id = "fishing-1", active = true }
        PNC.TaskLeaseService = {
            ForNPC = function(id)
                return id == "npc-task" and { npcId = id, sourceDomain = "fishing" }
                    or nil
            end,
        }
        PNC.Tasking = {
            Commands = {
                CancelForNPC = function()
                    cancelledTask = true
                    return true, "LEASE_RELEASED"
                end,
            },
        }
        PNC.FishingService = {
            GetJob = function() return activeFishingJob end,
            CancelJob = function()
                cancelledFishing = true
                activeFishingJob.active = false
                return true, "fishing_task_cancelled"
            end,
        }
        local taskRecord = { id = "npc-task", alive = true }
        local taskStopped, taskStopReason =
            PNC.HomeDutyService.Internal.CancelActiveTask(
                taskRecord, "player_return_home")
        T.equal(taskStopped, true, "home command task cleanup succeeds")
        T.equal(taskStopReason, nil, "home task cleanup has no rejection reason")
        T.truthy(cancelledTask, "home command cancels the tasking lease")
        T.truthy(cancelledFishing, "home command cancels persisted fishing state")

        local npc = {
            id = "npc-1", alive = true, x = 1, y = 2, z = 0,
            presenceState = "abstract", runtime = {},
            affiliation = { communityID = "colony-1" },
        }

        local campOnly = {
            id = "npc-camp-only", alive = true, x = 1, y = 2, z = 0,
            runtime = {}, orderSpec = { kind = "camp", x = 1, y = 2, z = 0, radius = 3 },
        }
        local campState = PNC.HomeDutyService.BuildState(campOnly)
        T.equal(campState.state, "AT_CAMP",
            "camp state is visible without requiring a home base")
        T.equal(campState.atCamp, true, "camp state exposes its dedicated flag")

        T.equal(PNC.HomeDutyService.IsAtHome(npc, "base-1"), false,
            "away colonist not at home")
        local sent, reason = PNC.HomeDutyService.SendHome(npc, "base-1", "test")
        T.equal(sent, true, "return-home journey accepted")
        T.equal(reason, "RETURNING_HOME", "return-home state")
        T.truthy(startedRequest.destination.x >= 10 and startedRequest.destination.x <= 20,
            "journey targets inside base-zone x")
        T.truthy(startedRequest.destination.y >= 10 and startedRequest.destination.y <= 20,
            "journey targets interior base-zone y instead of edge stockpile")
        T.equal(startedRequest.arrivalAction.type, "colony_home",
            "journey uses durable home arrival")
        T.truthy(startedRequest.arrivalRadius >= 1,
            "home journey sets a valid arrival radius")
        T.equal(startedRequest.metadata.purpose, "return_home",
            "journey metadata identifies home travel")
        T.equal(PNC.HomeDutyService.BuildState(npc).state, "RETURNING_HOME",
            "home state exposes travel")
        local firstHomeArrival = startedRequest.arrivalAction

        -- A stale AtHome order must not keep owning the behavior tick while the
        -- return-home journey is still active.
        npc.x, npc.y = 15, 15
        npc.orderSpec = { kind = "colony_home", baseId = "base-1",
            x = 15, y = 15, z = 0, radius = 3 }
        local alreadyReturning, alreadyReturningReason =
            PNC.HomeDutyService.EnsureHomeAnchor(
                npc, "base-1", "stale_home_order")
        T.equal(alreadyReturning, true,
            "stale home order preserves the active return journey")
        T.equal(alreadyReturningReason, "RETURNING_HOME",
            "stale home order returns the durable travel state")
        T.equal(npc.orderSpec.kind, "travel",
            "stale home order restores travel ownership")
        T.equal(npc.orderSpec.journeyId, npc.travel.journeyId,
            "restored travel order points at the active journey")

        npc.x, npc.y, npc.travel.state = 15, 15, "arrived"
        nearestNode = { id = "stockpile-2", x = 90, y = 91, z = 0, radius = 4 }
        local arrived = arrivals.colony_home(npc, npc.travel,
            firstHomeArrival)
        T.equal(arrived, true, "arrival handled")
        T.equal(npc.orderSpec.kind, "colony_home", "arrival installs At Home order")
        T.equal(npc.orderSpec.x, firstHomeArrival.x,
            "arrival commits the authority-created home x")
        T.equal(npc.orderSpec.y, firstHomeArrival.y,
            "arrival commits the authority-created home y")
        T.equal(PNC.HomeDutyService.BuildState(npc).state, "AT_HOME",
            "home state after arrival")
        nearestNode = { id = "stockpile-1", x = 15, y = 16, z = 0, radius = 2 }
        npc.affiliation.communityID = nil
        T.equal(PNC.HomeDutyService.BuildState(npc).state, "AT_HOME",
            "remembered home base survives missing legacy affiliation")
        T.equal(PNC.HomeDutyService.GetColonyId(npc), "colony-1",
            "remembered home base resolves colony eligibility")

        local activeFollower = {
            id = "npc-active-follower", alive = true, x = 15, y = 15, z = 0,
            runtime = {
                facilityActivity = {
                    previousOrder = { kind = "follow" },
                },
            },
            orderSpec = { kind = "facility_activity" },
        }
        T.truthy(PNC.HomeDutyService.IsFollowing(activeFollower),
            "temporary facility activity preserves follower duty context")
        activeFollower.runtime.facilityActivity.previousOrder = { kind = "camp" }
        T.truthy(PNC.HomeDutyService.IsCamped(activeFollower),
            "temporary facility activity preserves camp duty context")

        -- A loaded blocked center tile must not become the durable home anchor when
        -- another tile in the same sparse zone is usable.
        getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    return {
                        isSolid = function() return false end,
                        isSolidTrans = function() return false end,
                        isFree = function()
                            return not (x == 15 and y == 15)
                        end,
                    }
                end,
            }
        end
        local checkedHome = PNC.HomeDutyService.GetHomePoint(npc, "base-1")
        T.truthy(checkedHome and checkedHome.y ~= 15,
            "home anchor selected a blocked center tile")
        getCell = nil

        local legacyHome = {
            id = "npc-legacy-home", alive = true, x = 15, y = 15, z = 0,
            runtime = {},
            orderSpec = { kind = "colony_home", baseId = "base-1",
                x = 15, y = 15, z = 0, radius = 3 },
            affiliation = { communityID = "colony-1" },
        }
        local legacyPoint = PNC.HomeDutyService.GetHomePoint(
            legacyHome, "base-1")
        T.truthy(legacyPoint.x >= 10 and legacyPoint.x <= 20
            and legacyPoint.y >= 10 and legacyPoint.y <= 20,
            "valid interior home anchor stays inside the base zone")

        nearestQuery = nil
        local legacyFollower = {
            id = "npc-legacy-follower", alive = true, x = 900, y = 901, z = 0,
            runtime = {},
            orderSpec = { kind = "follow", ownerUsername = "owner" },
            affiliation = { communityID = "colony-1" },
        }
        local legacyFollowerPoint = PNC.HomeDutyService.GetHomePoint(
            legacyFollower, "base-1")
        T.truthy(legacyFollowerPoint.x >= 10 and legacyFollowerPoint.x <= 20
            and legacyFollowerPoint.y >= 10 and legacyFollowerPoint.y <= 20,
            "follow home anchor resolves to an interior base-zone tile")

        local staleHome = {
            id = "npc-stale-home", alive = true, x = 15, y = 16, z = 0,
            presenceState = "abstract", runtime = {},
            orderSpec = { kind = "colony_home", baseId = "base-1",
                x = 15, y = 9, z = 0, radius = 2 },
            affiliation = { communityID = "colony-1" },
        }
        local repaired, repairReason = PNC.HomeDutyService.EnsureHomeAnchor(
            staleHome, "base-1", "test_stale_anchor")
        T.equal(repaired, true, "stale home anchor is repaired")
        T.equal(repairReason, "RETURNING_HOME",
            "stale home anchor uses the durable return journey")
        T.truthy(startedRequest.destination.x >= 10 and startedRequest.destination.x <= 20,
            "stale home anchor retargets inside base-zone x")
        T.truthy(startedRequest.destination.y >= 10 and startedRequest.destination.y <= 20,
            "stale home anchor retargets inside base-zone y")

        PNC.BehaviorCommon = {
            ClearCombatTarget = function() end,
            HaltMovement = function() end,
        }
        PNC.BehaviorCompanion = {
            Internal = { TryRespondToThreat = function() return false end },
        }
        PNC.Animation = {}
        PNC.NavigationRouter = {}
        PNC.BehaviorRegistry = { Register = function() end }
        PNC.JobSystem = { RegisterOrder = function() end }
        T.load(T.path("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_AtHome.lua"))
        local idleStale = {
            id = "npc-idle-stale", alive = true, x = 15, y = 16, z = 0,
            presenceState = "abstract", runtime = {},
            orderSpec = { kind = "colony_home", baseId = "base-1",
                x = 15, y = 9, z = 0, radius = 2 },
            affiliation = { communityID = "colony-1" },
        }
        T.equal(PNC.BehaviorAtHome.Tick(idleStale), true,
            "idle behavior handles a stale home anchor")
        T.equal(idleStale.activeBehavior, "AtHome:returning",
            "idle behavior hands stale anchor to travel")

        npc.x, npc.y = 2, 3
        npc.presenceState = "live"
        npc.runtime.workOrderId = "work-1"
        npc.travel = nil
        local recovered, recoverReason, details =
            PNC.HomeDutyService.Recover(npc, "base-1")
        T.equal(recovered, true, "recovery accepted")
        T.equal(recoverReason, "COLONIST_RECOVERED", "recovery reason")
        T.equal(released, "npc-1:colonist_recovered", "work claim released")
        T.equal(abstracted, "colonist_recovery", "live body safely abstracted")
        T.truthy(npc.x >= 10 and npc.x <= 20, "recovered inside base-zone x")
        T.truthy(npc.y >= 10 and npc.y <= 20, "recovered inside base-zone y")
        T.equal(npc.orderSpec.kind, "colony_home", "recovered colonist is At Home")
        T.equal(reconciled, true, "presence reconciled at destination")
        T.equal(broadcast, "colonist_recovered", "recovery replicated")

        local traveler = {
            id = "npc-2", alive = true, x = 15, y = 15, z = 0,
            presenceState = "abstract", runtime = {},
            affiliation = { communityID = "colony-1" },
        }
        local player = {
            getX = function() return 200 end,
            getY = function() return 300 end,
            getZ = function() return 0 end,
            getUsername = function() return "owner" end,
            getOnlineID = function() return 42 end,
        }
        local following, followReason = PNC.HomeDutyService.SendToPlayer(
            traveler, player, "test")
        T.equal(following, true, "map-scale follow journey accepted")
        T.equal(followReason, "FOLLOWING_PLAYER", "follow command state")
        T.equal(traveler.orderSpec.kind, "follow", "follow command installs follow order")
        T.equal(traveler.orderSpec.ownerUsername, "owner", "follow owner is preserved")
        T.truthy(traveler.orderSpec.homeAnchor.y >= 10
            and traveler.orderSpec.homeAnchor.y <= 20,
            "follow order preserves the colonist interior home anchor")
        local preservedFollowHome = PNC.HomeDutyService.GetHomePoint(
            traveler, nil)
        T.equal(preservedFollowHome.y, traveler.orderSpec.homeAnchor.y,
            "follow home resolution preserves the interior home anchor")

        local explicitHome, explicitHomeReason = PNC.HomeDutyService.SendHome(
            traveler, nil, "companion_command", { allowFollowOverride = true })
        T.equal(explicitHome, true,
            "explicit go-home can replace a follower even inside the home zone")
        T.equal(explicitHomeReason, "RETURNING_HOME",
            "explicit go-home starts the durable home journey")
        T.equal(startedRequest.destination.y, preservedFollowHome.y,
            "explicit go-home uses the preserved home anchor")

        local implicitHome, implicitHomeReason = PNC.HomeDutyService.SendHome(
            traveler, "base-1", "work_fatigue_gate")
        T.equal(implicitHome, false,
            "implicit home duty must not replace an active follower")
        T.equal(implicitHomeReason, "FOLLOWING_PLAYER",
            "implicit home refusal identifies the active Follow owner")

        local buildingWorker = {
            id = "npc-builder", alive = true, x = 15, y = 15, z = 0,
            presenceState = "abstract", runtime = { workOrderId = "build-1" },
            affiliation = { communityID = "colony-1" },
        }
        local keptHome, keptReason = PNC.HomeDutyService.SendToPlayer(
            buildingWorker, player, "player_requested")
        T.equal(keptHome, false, "building worker must not follow the player")
        T.equal(keptReason, "WORK_ORDER_IN_PROGRESS",
            "building worker follow refusal is explicit")
        T.equal(buildingWorker.runtime.workOrderId, "build-1",
            "follow refusal preserves the construction claim")

        local provisionWorker = {
            id = "npc-provisioner", alive = true, x = 15, y = 15, z = 0,
            presenceState = "abstract", runtime = { workOrderId = "work-provision" },
            affiliation = { communityID = "colony-1" },
        }
        provisionOrder = { id = "work-provision", operation = "PROVISION_PICKUP" }
        local provisionFollowed, provisionFollowReason =
            PNC.HomeDutyService.SendToPlayer(provisionWorker, player, "player_requested")
        T.equal(provisionFollowed, true,
            "follow can override an interruptible provision pickup")
        T.equal(provisionFollowReason, "FOLLOWING_PLAYER",
            "provision follow installs the player order")
        T.equal(cancelledProvision, "work-provision:follow_player_requested",
            "follow cancels the provision pickup with an explicit reason")

        local courierCompleted
        PNC.ColonyStorageService = {
            CompleteNPCCourier = function(record)
                courierCompleted = record.id
                record.runtime.storageCourier.state = "COMPLETED"
                return true, "deposited"
            end,
        }
        local courier = {
            id = "npc-courier", alive = true, x = 1, y = 2, z = 0,
            presenceState = "abstract",
            runtime = { storageCourier = {
                state = "RETURNING_HOME", baseId = "base-1",
            } },
            affiliation = { communityID = "colony-1" },
        }
        T.equal(PNC.HomeDutyService.SendHome(courier, "base-1", "storage_courier"),
            true, "courier uses home journey")
        courier.x, courier.y, courier.travel.state = 15, 15, "arrived"
        T.equal(arrivals.colony_home(courier, courier.travel,
            startedRequest.arrivalAction), true, "courier arrival handled")
        T.equal(courierCompleted, "npc-courier",
            "home arrival completes the pending courier job")
        T.equal(courier.runtime.storageCourier.state, "COMPLETED",
            "courier completion remains visible")
    end)

    T.test("native_task_projection_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local queuedMessages = {}
        local taskDispatchCalls = 0

        PsychopatzCore = {
            ConvoEngine = {
                IR = {
                    New = function(value) return value end,
                },
            },
            Conversation = {
                Registry = {
                    CollectTextKeys = function() return {} end,
                },
                TextCatalog = {
                    EnsureSource = function() return true end,
                    ValidateSource = function() return true end,
                },
                Text = {
                    Resolve = function(value) return value and value.fallback or "" end,
                },
            },
            Translation = {
                GetKey = function(_, _, fallback) return fallback end,
            },
        }

        PNC = {
            Core = { Now = function() return 100 end },
            ClientCompanionAuthority = {
                IsCompanion = function(record) return record and record.companion == true end,
                IsOwnedByPlayer = function(record) return record and record.owned == true end,
            },
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "player:1", socialProfile = {} },
                    colonyManagement = {},
                    conversationRelationships = {},
                    npcKnowledge = {},
                    npcPresentations = {},
                    semanticTaskResults = {},
                    semanticTaskOutcomes = {},
                },
            },
            Conversation = {
                Audience = {
                    BuildProfile = function()
                        return {
                            audience = "companion",
                            tacticalClass = "companion",
                            playerHostile = false,
                            audiences = { "companion" },
                            baseEstablished = true,
                        }
                    end,
                },
                Relationship = {
                    GetPresentation = function() return {} end,
                },
                Composer = {},
            },
            ConvoEngine = {
                SemanticDialogueRuntime = {
                    IsEnabled = function() return true end,
                },
                CapabilityCatalog = {
                    ListActions = function()
                        return {
                            {
                                id = "WAIT_AT",
                                bindingID = "pnc:task.wait_at",
                                dispatchable = true,
                                binding = { id = "pnc:task.wait_at", owner = "PNC.ConvoEngine.TaskAdapter" },
                            },
                        }
                    end,
                },
                CommandAdapter = {
                    Dispatch = function()
                        return { status = "unmapped", accepted = false }
                    end,
                },
                TaskAdapter = {},
                DialogueInput = { Internal = {} },
            },
        }

        ZombRand = function() return 1 end
        getGameTime = function()
            return { getWorldAgeHours = function() return 12 end }
        end

        PNC.Identity = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticTaskProjection.lua")
        PNC.ConvoEngine.SuggestionPredicates = {}
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/SuggestionPredicates.lua")
        PNC.ConvoEngine.DialogueBranchOffers = {}
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/BranchOffers.lua")
        PNC.ConvoEngine.ActorConversationContext = {}
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_ActorConversationContext.lua")
        PNC.ConvoEngine.DialogueChoiceRanking = {}
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Suggestions/Ranking.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Suggestions/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Suggestions/StaticProvider.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Suggestions/CapabilityProvider.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Suggestions/SocialProvider.lua")
        local Suggestions = T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/Suggestions.lua")

        local Composer = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Context.lua"
        )
        local ContextProjection = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_ContextProjection.lua"
        )
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )

        local function hasWaitAt(suggestions)
            for _, row in ipairs(suggestions and suggestions.permittedCapabilities or {}) do
                if row.id == "action.wait_at"
                    or (type(row.binding) == "table" and row.binding.id == "pnc:task.wait_at")
                then
                    return true, row
                end
            end
            for _, group in ipairs(suggestions and suggestions.groups or {}) do
                for _, row in ipairs(group.capabilities or {}) do
                    if row.id == "action.wait_at"
                        or (type(row.binding) == "table" and row.binding.id == "pnc:task.wait_at")
                    then
                        return true, row
                    end
                end
            end
            return false, nil
        end

        local entry = {
            id = "npc:native_wait",
            record = {
                id = "npc:native_wait",
                companion = true,
                owned = true,
                activeBehavior = "idle",
                health = { state = "healthy" },
            },
        }
        local destination = {
            kind = "campfire",
            targetID = "campfire@native",
            x = 100,
            y = 200,
            z = 0,
        }

        local composerContext = Composer.BuildContext(entry, { id = "player:1" }, "sunrise", "friendly")
        composerContext.suggestionDestination = destination

        local session = {
            conversationID = "conv:native_wait",
            semanticTaskRequests = {},
            queueMessage = function(_, kind, payload, meta)
                queuedMessages[#queuedMessages + 1] = {
                    kind = kind,
                    payload = payload,
                    meta = meta,
                }
                return true
            end,
        }

        local view = {
            spec = {
                npcID = "npc:native_wait",
                context = {
                    npcID = "npc:native_wait",
                    conversationBlockContext = composerContext,
                    suggestionDestination = destination,
                },
            },
            session = session,
        }
        Input.ActiveView = view

        local function buildNativeSuggestions()
            local projected = ContextProjection.Build(view, function()
                return { ready = false, status = "unavailable" }
            end)
            return Suggestions.Build({}, projected, nil), projected
        end

        PNC.ConvoEngine.TaskAdapter.Dispatch = function(actionIntent, context)
            taskDispatchCalls = taskDispatchCalls + 1
            return {
                status = "accepted",
                accepted = true,
                request = { requestID = "task:native:" .. tostring(taskDispatchCalls) },
                planID = "plan:native:wait",
            }
        end

        -- 1. Before request: WAIT_AT is visible and eligible via native context projection.
        local beforeSuggestions, beforeProjected = buildNativeSuggestions()
        local beforePresent, beforeRow = hasWaitAt(beforeSuggestions)
        T.equal(beforePresent, true, "WAIT_AT is visible in native context before request")
        T.equal(beforeRow.status, "eligible", "WAIT_AT is eligible before request")
        T.equal(beforeProjected.taskProjection.WAIT_AT, nil, "no active/terminal WAIT_AT projection before request")

        -- 2. Authoritative request/admission updates session.semanticTaskRequests and native projection.
        local admittedResult = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:native:1",
            ir = { normalizedText = "wait at campfire", confidence = 0.95 },
            decision = {
                action = "WAIT_AT",
                branch = "COMMAND_ACCEPTED",
                route = "deterministic",
                actionIntent = { action = "WAIT_AT", target = destination },
            },
        }, "wait at campfire")
        T.equal(admittedResult.accepted, true, "WAIT_AT task request is admitted")
        T.equal(taskDispatchCalls, 1, "exactly one dispatch occurs on admission")

        local activeSuggestions, activeProjected = buildNativeSuggestions()
        T.equal(type(activeProjected.taskProjection.WAIT_AT), "table",
            "native ContextProjection projects WAIT_AT while active")
        T.equal(activeProjected.taskProjection.WAIT_AT.status, "active",
            "native ContextProjection marks WAIT_AT active")
        T.equal(activeProjected.taskProjection.WAIT_AT.authoritative, true,
            "native taskProjection entry is authoritative")
        local activePresent = hasWaitAt(activeSuggestions)
        T.equal(activePresent, false, "WAIT_AT retires from native suggestions while active")

        -- 3. Duplicate typed/click input dispatches zero times while active.
        local duplicateActive = Input.Internal.DispatchAction(view, {
            sequence = "dialogue:native:2",
            ir = { normalizedText = "wait at campfire", confidence = 0.95 },
            decision = {
                action = "WAIT_AT",
                branch = "COMMAND_ACCEPTED",
                route = "deterministic",
                actionIntent = { action = "WAIT_AT", target = destination },
            },
        }, "wait at campfire")
        T.equal(duplicateActive.accepted, false, "duplicate WAIT_AT while active is rejected")
        T.equal(duplicateActive.reason, "task_already_active", "duplicate WAIT_AT reports task_already_active")
        T.equal(taskDispatchCalls, 1, "duplicate WAIT_AT while active dispatches zero times")

        -- 4. Terminal states (completed / failed / rejected) project via ReceiveSemanticTaskResult
        --    and keep WAIT_AT retired with zero duplicate dispatch.
        local terminalStatuses = { "completed", "failed", "rejected" }
        for index = 1, #terminalStatuses do
            local terminalStatus = terminalStatuses[index]
            local reqID = index == 1 and "task:native:1" or ("task:terminal:" .. terminalStatus)
            if index > 1 then
                session.semanticTaskRequests[reqID] = { action = "WAIT_AT" }
            end
            local ok = Input.ReceiveSemanticTaskResult({
                requestID = reqID,
                npcID = "npc:native_wait",
                action = "WAIT_AT",
                accepted = terminalStatus == "completed",
                status = terminalStatus,
            })
            T.equal(ok, true, "ReceiveSemanticTaskResult handles terminal status " .. terminalStatus)
            T.equal(session.semanticTaskRequests[reqID], nil, "terminal result clears pending request")

            local termSuggestions, termProjected = buildNativeSuggestions()
            T.equal(termProjected.taskProjection.WAIT_AT.status, terminalStatus,
                "native ContextProjection projects terminal status " .. terminalStatus)
            local composerTerminal = Composer.BuildContext(entry, { id = "player:1" }, "sunrise", "friendly")
            T.equal(composerTerminal.taskProjection.WAIT_AT.status, terminalStatus,
                "native Composer.BuildContext projects terminal status " .. terminalStatus)
            local termPresent = hasWaitAt(termSuggestions)
            T.equal(termPresent, false,
                "WAIT_AT stays retired in native suggestions for terminal status " .. terminalStatus)

            local dupTerm = Input.Internal.DispatchAction(view, {
                sequence = "dialogue:native:term:" .. terminalStatus,
                ir = { normalizedText = "wait at campfire", confidence = 0.95 },
                decision = {
                    action = "WAIT_AT",
                    branch = "COMMAND_ACCEPTED",
                    route = "deterministic",
                    actionIntent = { action = "WAIT_AT", target = destination },
                },
            }, "wait at campfire")
            T.equal(dupTerm.accepted, false, "duplicate WAIT_AT in terminal state is rejected")
            T.equal(dupTerm.reason, "task_already_" .. terminalStatus,
                "duplicate WAIT_AT reports task_already_" .. terminalStatus)
            T.equal(taskDispatchCalls, 1, "duplicate WAIT_AT in terminal state dispatches zero times")
        end
    end)

    T.test("need_facility_triggers", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local record = {
            id = "npc:route", alive = true, runtime = {},
            x = 10, y = 12, z = 0,
            needs = { hunger = 0.65, thirst = 0.60, fatigue = 0.90 },
            health = { current = 60, max = 100, state = "normal" },
            conditionStats = { boredom = 65, stress = 0.4 },
        }
        local facilities = {
            sleep = { { id = "barracks" } },
            ["food.dine"] = { { id = "dining" } },
            ["health.recover"] = { { id = "hospital" } },
            recreation = { { id = "living" } },
        }
        local capacity = {}
        local dirty = 0
        local provider
        local supplyCalls = 0
        local atHome = true
        local hasPersonalFood = true
        local hasPersonalHydration = false
        local consumedPersonalItem

        PNC = {
            Const = { ORDER_FOLLOW = "follow", ORDER_CAMP = "camp" },
            NeedsDefinitions = { SUPPLY = {
                hunger = { trigger = 0.35, target = 0.10, resourceKind = "FOOD",
                    priorityBase = 50 },
                thirst = { trigger = 0.25, target = 0.10,
                    resourceKind = "HYDRATION", priorityBase = 55 },
                medical = { priorityBase = 80 },
            } },
            IndividualNeeds = {
                Get = function(target, needType) return target.needs[needType] end,
                Queries = { GetSleepIntent = function(target)
                    if target.needs.fatigue < 0.72 then return nil end
                    return { precedence = "CRITICAL_NEED", urgency = 0.9 }
                end },
                RegisterListener = function() end,
                Commands = {
                    ApplyDrink = function(target, relief)
                        target.needs.thirst = target.needs.thirst - relief.thirst
                        return true
                    end,
                },
            },
            Health = { Ensure = function(target) return target.health end },
            ConditionStats = { Ensure = function(target)
                return target.conditionStats
            end },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            HomeDutyService = {
                GetBase = function() return { id = "base" } end,
                IsAtHome = function() return atHome end,
            },
            WaterHydrationPolicy = {
                GetContext = function(_, _, options)
                    if options and options.manualOverride == true then
                        return { kind = "MANUAL_OVERRIDE", manualOverride = true }
                    end
                    if atHome then return { kind = "HOME", baseId = "base" } end
                    return nil, "WATER_LOCATION_REQUIRED"
                end,
                AllowsActivity = function(_, target, activity)
                    if activity and activity.manualOverride == true then
                        return true, "MANUAL_OVERRIDE"
                    end
                    local context = PNC.WaterHydrationPolicy.GetContext(target)
                    return context ~= nil, context and context.kind
                        or "WATER_LOCATION_REQUIRED"
                end,
                RestrictTargets = function(_, _, source, target, approaches)
                    return target, approaches
                end,
            },
            CampResourceService = {
                FindWater = function()
                    return { resourceKey = "camp:faucet" }, { x = 10.5, y = 12.5,
                        z = 0 }, {}, { kind = "faucet" }
                end,
            },
            BaseService = {
                Get = function(id) return { id = id or "base" } end,
            },
            BaseZoneActivityService = {
                BaseIdFromFacilityId = function(fid)
                    local s = tostring(fid or "")
                    if s:sub(1, 10) == "base_zone:" then return s:sub(11) end
                    return nil
                end,
                AcquireSleep = function(_, base)
                    return {
                        ok = true,
                        facility = { id = "base_zone:" .. tostring(base.id), baseId = base.id },
                        facilityId = "base_zone:" .. tostring(base.id),
                        reservationId = "reservation:sleep",
                        resourceKind = "sleep_surface",
                        target = { x = 11, y = 13, z = 0, sceneId = "facility.sleep.bed" },
                    }
                end,
                AcquireDining = function(_, base)
                    return {
                        ok = true,
                        facility = { id = "base_zone:" .. tostring(base.id), baseId = base.id },
                        facilityId = "base_zone:" .. tostring(base.id),
                        reservationId = "reservation:dining",
                        resourceKind = "personal_food",
                        target = { x = 11, y = 13, z = 0, sceneId = "survival.eat.inventory" },
                    }
                end,
            },
            FacilityService = {
                ListByCapability = function(_, capability)
                    return facilities[capability] or {}
                end,
                AcquireActivity = function(_, _, capability)
                    return {
                        ok = true, facilityId = "dining",
                        componentId = "table:1", reservationId = "reservation:dining",
                        resourceKind = "dining_surface",
                        target = { x = 11, y = 13, z = 0,
                            sceneId = "survival.eat.inventory" },
                    }
                end,
            },
            FacilityReservations = {
                ByID = {},
                HasCapacity = function(_, capability)
                    return capacity[capability] ~= false
                end,
            },
            Tasking = {
                Diagnostics = { counters = { facilityLookups = 0 } },
                Events = {
                    Emit = function() dirty = dirty + 1 end,
                },
                Commands = {
                    RegisterProvider = function(_, value) provider = value end,
                },
            },
            TaskLeaseService = { ForNPC = function() return nil end },
            CompanionCommands = { IsCompanion = function() return true end },
            NPCSupplyService = {
                HasPersonalSupply = function(_, kind)
                    if kind == "FOOD" then
                        return hasPersonalFood,
                            hasPersonalFood and "Base.Chips" or nil,
                            hasPersonalFood and "food:chips" or nil
                    end
                    if kind == "HYDRATION" then
                        return hasPersonalHydration,
                            hasPersonalHydration and "Base.WaterBottle" or nil,
                            hasPersonalHydration and "drink:1" or nil
                    end
                    return true
                end,
                ConsumePersonalItem = function(_, itemID, required, resourceKind)
                    consumedPersonalItem = {
                        itemID = itemID, required = required,
                        resourceKind = resourceKind,
                    }
                    return true, "PERSONAL_ITEM_CONSUMED", {
                        hunger = resourceKind == "FOOD" and required or 0,
                        thirst = resourceKind == "HYDRATION" and required or 0,
                    }
                end,
                Process = function()
                    supplyCalls = supplyCalls + 1
                    record.needs.hunger = 0.05
                    return true, "fulfilled"
                end,
            },
        }

        local Triggers = T["load"]("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers.lua")
        T["load"]("ProjectHoomans", "server", "PNC/Needs/PNC_NeedSupplyBridge.lua")

        T.equal(provider, Triggers, "single provider owns all facility need routes")
        local candidates = Triggers.GetCandidates(record.id)
        T.equal(#candidates, 4, "all configured need routes produce candidates")

        -- CAMP placement is a movement transaction. NeedFacility must not reacquire a
        -- bed/table/water lease until the coordinator reports that the NPC arrived.
        PNC.CampMovementCoordinator = {
            IsPlacementLocked = function() return true end,
        }
        T.equal(#Triggers.GetCandidates(record.id), 0,
            "camp placement fences need candidates")
        T.falsy(Triggers.PreferFacility(record, "hunger"),
            "camp placement fences need wakeups")
        PNC.CampMovementCoordinator.IsPlacementLocked = function() return false end

        local homeFoodCandidate
        for _, candidate in ipairs(candidates) do
            if candidate.sourceRef == "hunger" then homeFoodCandidate = candidate end
        end
        T.truthy(homeFoodCandidate, "resident hunger uses the home dining route")
        local homeAssignment = Triggers.Assign(homeFoodCandidate)
        T.equal(homeAssignment.resourceKind, "personal_food",
            "home dining carries the transactional food resource kind")
        T.equal(homeAssignment.activityItemID, "food:chips",
            "home dining carries the exact selected food item")
        T.equal(homeAssignment.activityItemFullType, "Base.Chips",
            "home dining carries the selected food type")
        local homeStartOptions
        PNC.FacilityJobs = {
            Start = function(_, _, _, options)
                homeStartOptions = options
                return true, "started"
            end,
        }
        PNC.TaskLeaseService.SetPhase = function() end
        T.truthy(Triggers.Start({
            npcId = record.id, sourceRef = "hunger", capability = "food.dine",
            leaseId = "lease:home-food", executionMode = "ABSTRACT",
        }, homeAssignment), "home dining starts through the shared activity service")
        T.equal(homeStartOptions.resourceKind, "personal_food",
            "home dining start preserves the food transaction lane")
        T.equal(homeStartOptions.activityItemID, "food:chips",
            "home dining start preserves the exact food item")
        T.equal(homeStartOptions.activityItemFullType, "Base.Chips",
            "home dining start preserves the exact food type")

        T.truthy(Triggers.PreferFacility(record, "hunger"),
            "dining is preferred while a table is available")
        T.equal(dirty, 1, "facility preference schedules one task reevaluation")
        local Events = require "PsychopatzCore/Events/PC_EventBus"
        Events.emit(PNC.EventTypes.NPC_INVENTORY_CHANGED, record)
        T.equal(dirty, 2,
            "personal inventory arrival did not wake need-task reevaluation")
        PNC.NeedSupplyBridge.Evaluate(record, "FOOD")
        T.equal(supplyCalls, 0,
            "dining preference does not bypass the inventory eating primitive")

        local savedBaseZoneSvc = PNC.BaseZoneActivityService
        PNC.BaseZoneActivityService = nil
        capacity["food.dine"] = false
        PNC.NeedSupplyBridge.Evaluate(record, "FOOD")
        T.equal(supplyCalls, 1,
            "inventory eating remains the fallback when dining has no capacity")
        PNC.BaseZoneActivityService = savedBaseZoneSvc

        record.needs.hunger = 0.65
        local dining = {
            needEffect = "primitive", primitiveNeed = "hunger",
            effectDelayMs = 0,
        }
        local ok, complete = PNC.NeedFacilityEffects.Tick(
            record, { facilityId = "dining" }, dining, 0, 1000)
        T.truthy(ok and complete,
            "dining completes through the same inventory eating primitive")
        T.equal(supplyCalls, 2, "dining invokes inventory supply exactly once")

        -- A live personal-food activity must commit the selected item itself rather
        -- than falling back to a second, potentially different inventory selection.
        record.needs.hunger = 0.65
        consumedPersonalItem = nil
        local exactFoodState = { activityItemID = "food:chips" }
        local exactFoodDefinition = {
            needEffect = "primitive", primitiveNeed = "hunger", effectDelayMs = 0,
        }
        local exactFoodOK, exactFoodComplete, exactFoodReason, exactFoodValue =
            PNC.NeedFacilityEffects.Tick(
                record, exactFoodState, exactFoodDefinition, 0, 1000)
        T.truthy(exactFoodOK and exactFoodComplete,
            "personal food effect completes after its delayed commit")
        T.equal(exactFoodReason, "NEED_COMPLETE",
            "personal food effect reports completion")
        T.equal(consumedPersonalItem.itemID, "food:chips",
            "personal food effect consumes the selected item")
        T.equal(consumedPersonalItem.resourceKind, "FOOD",
            "personal food effect uses the food transaction lane")
        T.near(consumedPersonalItem.required, 0.55, 0.000001,
            "personal food effect requests the hunger deficit")
        T.near(exactFoodValue, 0.55, 0.000001,
            "personal food effect exposes the applied hunger relief")

        record.runtime.facilityActivity = { activityItemID = "food:chips" }
        consumedPersonalItem = nil
        local runtimeFoodOK, runtimeFoodComplete = PNC.NeedFacilityEffects.Tick(
            record, {}, exactFoodDefinition, 0, 2000)
        T.truthy(runtimeFoodOK and runtimeFoodComplete,
            "food effect can recover the selected item from activity runtime")
        T.equal(consumedPersonalItem.itemID, "food:chips",
            "abstract-style food state uses the runtime item identity")
        record.runtime.facilityActivity = nil

        local healthDefinition = {
            needEffect = "health", recoveryPerGameHour = 0.20,
            completionThreshold = 0.98,
        }
        ok, complete = PNC.NeedFacilityEffects.Tick(
            record, {}, healthDefinition, 1, 1000)
        T.truthy(ok, "hospital recovery effect applies")
        T.equal(record.health.current, 80, "hospital restores health over time")
        T.falsy(complete, "hospital continues until its completion threshold")

        local recreationDefinition = {
            needEffect = "recreation", boredomReliefPerGameHour = 30,
            stressReliefPerGameHour = 0.10, completionThreshold = 15,
        }
        ok = PNC.NeedFacilityEffects.Tick(
            record, {}, recreationDefinition, 1, 1000)
        T.truthy(ok, "living-room recreation effect applies")
        T.equal(record.conditionStats.boredom, 35,
            "recreation reduces boredom independently of primitive needs")

        local nearbyWater = {
            key = "Base.WaterBottle@10.5:10.5:0#1", x = 10.5, y = 10.5, z = 0,
            item = { getFluidContainer = function()
                return { getAmount = function() return 1 end }
            end },
        }
        PNC.NearbyWaterService = {
            Find = function() return nearbyWater end,
            Resolve = function() return nearbyWater end,
            DesiredLiters = function() return 0.8 end,
            Consume = function(_, _, liters) return true, liters, 0.2 end,
        }
        record.needs.thirst = 0.60
        local residentNearbyCandidates = Triggers.GetCandidates(record.id)
        local residentNearbyCandidate
        for _, candidate in ipairs(residentNearbyCandidates) do
            if candidate.sourceRef == "world_hydration" then
                residentNearbyCandidate = candidate
            end
        end
        T.truthy(residentNearbyCandidate,
            "a resident can use a valid world water source")
        record.orderSpec = { kind = "follow" }
        local nearbyCandidates = Triggers.GetCandidates(record.id)
        local nearbyCandidate
        for _, candidate in ipairs(nearbyCandidates) do
            if candidate.sourceRef == "world_hydration" then nearbyCandidate = candidate end
        end
        T.truthy(nearbyCandidate,
            "a follower can use a valid world water source")
        T.equal(nearbyCandidate.capability, "survival.drink.world",
            "world hydration uses the non-facility drink capability")
        T.truthy(Triggers.PreferFacility(record, "hydration"),
            "nearby water is preferred for a follower")
        local nearbyDefinition = { needEffect = "world_water", effectDelayMs = 0 }
        ok, complete = PNC.NeedFacilityEffects.Tick(
            record, { resource = nearbyWater }, nearbyDefinition, 0, 1000)
        T.truthy(ok and complete, "world water completes through the shared effect")
        T.near(record.needs.thirst, 0.20, 0.000001,
            "world water applies proportional thirst relief")

        -- FacilityJobs strips Java item/object handles before placing a resource in
        -- runtime state. The effect commit must re-resolve that primitive descriptor;
        -- otherwise the scene completes without consuming water or relieving thirst.
        local liveWater = {
            key = "Base.WaterBottle@10.5:10.5:0#1", kind = "item",
            x = 10.5, y = 10.5, z = 0,
            item = { getFluidContainer = function()
                return { getAmount = function() return 1 end }
            end },
        }
        local resolveCalls = 0
        local consumedEntry
        PNC.NearbyWaterService = {
            Resolve = function()
                resolveCalls = resolveCalls + 1
                return liveWater
            end,
            DesiredLiters = function() return 0.8 end,
            Consume = function(_, entry, liters)
                consumedEntry = entry
                return true, liters, 0.2
            end,
        }
        record.needs.thirst = 0.60
        local primitiveResource = {
            key = liveWater.key, kind = liveWater.kind,
            x = liveWater.x, y = liveWater.y, z = liveWater.z,
        }
        local hydrationState = {
            resource = primitiveResource,
            resourceKey = liveWater.key,
        }
        ok, complete = PNC.NeedFacilityEffects.Tick(
            record, hydrationState, nearbyDefinition, 0, 2000)
        T.truthy(ok and complete,
            "world water rehydrates a stripped item descriptor at commit time")
        T.equal(resolveCalls, 1, "world water resolves a live source once")
        T.equal(consumedEntry, liveWater,
            "world water consumes the resolved live item rather than the descriptor")
        T.equal(hydrationState.resource.item, nil,
            "world water keeps Java handles out of runtime descriptors")
        T.near(record.needs.thirst, 0.20, 0.000001,
            "rehydrated world water applies thirst relief")
        local retryNow = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
        record.runtime.worldWaterRetryAt = retryNow + 60000
        local cooldownCandidates = Triggers.GetCandidates(record.id)
        local cooldownNearby
        for _, candidate in ipairs(cooldownCandidates) do
            if candidate.sourceRef == "world_hydration" then cooldownNearby = candidate end
        end
        T.falsy(cooldownNearby,
            "failed world water commits suppress immediate task re-entry")
        record.runtime.worldWaterRetryAt = nil

        -- Personal hydration, including a dual-purpose food, bypasses a water route
        -- and lets NeedSupplyBridge consume the carried item directly.
        hasPersonalHydration = true
        local supplyBeforePersonalHydration = supplyCalls
        local wakeBeforePersonalHydration = dirty
        record.needs.thirst = 0.60
        T.truthy(Triggers.PreferFacility(record, "hydration"),
            "personal hydration schedules the inventory drink activity")
        T.equal(dirty, wakeBeforePersonalHydration + 1,
            "personal hydration preference emitted one need wake")
        local personalCandidate
        for _, candidate in ipairs(Triggers.GetCandidates(record.id)) do
            if candidate.sourceRef == "personal_hydration" then
                personalCandidate = candidate
            end
        end
        T.truthy(personalCandidate,
            "personal hydration uses the inventory drink task lane")
        T.equal(personalCandidate.capability, "survival.drink.inventory",
            "personal hydration resolves to the inventory drink capability")
        local personalAssignment = Triggers.Assign(personalCandidate)
        T.equal(personalAssignment.resourceKind, "personal_drink",
            "personal hydration carries the transactional resource kind")
        T.equal(personalAssignment.activityItemFullType, "Base.WaterBottle",
            "personal hydration carries the selected bottle type")
        PNC.NeedSupplyBridge.Evaluate(record, "HYDRATION")
        T.equal(supplyCalls, supplyBeforePersonalHydration,
            "personal hydration task preference does not double-consume directly")
        hasPersonalHydration = false

        record.orderSpec = { kind = "follow" }
        atHome = false
        record.needs.hunger = 0.65
        local beforeFollowFood = supplyCalls
        T.truthy(Triggers.PreferFacility(record, "hunger"),
            "a free follower schedules a temporary personal-food action")
        PNC.NeedSupplyBridge.Evaluate(record, "FOOD")
        T.equal(supplyCalls, beforeFollowFood,
            "the needs scheduler does not consume follower food before its task")
        local followerCandidates = Triggers.GetCandidates(record.id)
        local followerFood
        for _, candidate in ipairs(followerCandidates) do
            if candidate.sourceRef == "follower_food" then followerFood = candidate end
        end
        T.truthy(followerFood, "follower food uses the reusable need-task lane")
        T.equal(followerFood.capability, "survival.eat.inventory",
            "follower food resolves to the personal eating capability")
        local valid, validationReason = Triggers.Validate(followerFood)
        T.truthy(valid, validationReason or "free follower food intent validates")
        local followerAssignment = Triggers.Assign(followerFood)
        T.equal(followerAssignment.activityItemID, "food:chips",
            "follower food carries the exact selected item ID")
        T.equal(followerAssignment.activityItemFullType, "Base.Chips",
            "follower food carries the selected item type")
        T.equal(followerAssignment.target.x, record.x,
            "follower food task is anchored at the NPC's current position")
        local startedCapability
        local startedOptions
        PNC.FacilityJobs = { Start = function(_, _, capability, options)
            startedCapability, startedOptions = capability, options
            return true, "started"
        end }
        local started = Triggers.Start({
            npcId = record.id, sourceRef = "follower_food",
            leaseId = "lease:food", executionMode = "LIVE",
        }, followerAssignment)
        T.truthy(started, "follower food starts through FacilityJobs")
        T.equal(startedCapability, "survival.eat.inventory",
            "follower food uses the reusable activity executor")
        T.equal(startedOptions.taskLeaseId, "lease:food",
            "follower food preserves its task lease")
        T.equal(startedOptions.activityItemID, "food:chips",
            "follower food passes the exact item ID to FacilityJobs")

        -- Starting the activity swaps the visible order to facility_activity. The
        -- previous follow order must still keep the away route valid until the scene
        -- completes, otherwise Tasking cancels the lease and interrupts eating.
        record.orderSpec = {
            kind = "facility_activity", capability = "survival.eat.inventory",
        }
        record.runtime.facilityActivity = {
            automatic = true, taskLeaseId = "lease:food",
            previousOrder = { kind = "follow" },
        }
        T.truthy(PNC.NeedFacilityAwayRoutes.IsFollowing(record),
            "facility eating preserves the follower context")
        T.truthy(PNC.NeedFacilityAwayRoutes.IsAwayCompanion(record),
            "facility eating remains an away-companion activity")
        local activeValid, activeReason = Triggers.Validate(followerFood)
        T.truthy(activeValid, activeReason
            or "active follower eating remains valid")
        T.truthy(Triggers.CanContinue({
            npcId = record.id, sourceRef = "follower_food",
            leaseId = "lease:food", capability = "survival.eat.inventory",
        }), "active follower eating lease remains continuable")
        record.runtime.facilityActivity = nil
        record.orderSpec = { kind = "follow" }

        hasPersonalFood = false
        record.needs.hunger = 0.65
        T.falsy(Triggers.PreferFacility(record, "hunger"),
            "an NPC without personal food never enters the eating scene")
        local noFoodCandidate
        for _, candidate in ipairs(Triggers.GetCandidates(record.id)) do
            if candidate.sourceRef == "follower_food" then noFoodCandidate = candidate end
        end
        T.falsy(noFoodCandidate,
            "the task provider omits follower eating when no food is available")
        hasPersonalFood = true

        record.orderSpec = {
            kind = "camp", x = 42, y = 44, z = 0,
            zoneID = "room:kitchen", zoneLabel = "kitchen",
        }
        record.needs.hunger = 0.65
        record.needs.thirst = 0.60
        local campCandidates = Triggers.GetCandidates(record.id)
        local campFood
        local campWater
        for _, candidate in ipairs(campCandidates) do
            if candidate.sourceRef == "follower_food" then campFood = candidate end
            if candidate.sourceRef == "camp_water" then campWater = candidate end
        end
        T.truthy(campFood, "camp uses the reusable personal-food route")
        T.truthy(campWater, "camp uses the captured Camp water route")
        local campFoodAssignment = Triggers.Assign(campFood)
        T.equal(campFoodAssignment.target.x, 42,
            "camped hunger routes to the assigned zone instead of the stale NPC position")
        T.equal(campFoodAssignment.target.y, 44,
            "camped hunger preserves the assigned zone destination")
        local beforeSchedulerWake = dirty
        T.truthy(Triggers.WakeActionable(record),
            "the generic needs wake finds an actionable Camp need")
        T.equal(dirty, beforeSchedulerWake + 1,
            "the generic needs wake emits one coalesced task reevaluation")

        record.runtime.inCombatUntil = 2000
        PNC.Core = { Now = function() return 1000 end }
        T.falsy(Triggers.PreferFacility(record, "hunger"),
            "a recent combat lease blocks the follower eating task")
        record.runtime.inCombatUntil = nil

        record.runtime.target = { id = "zombie:target", kind = "zombie" }
        local beforeCombatWater = supplyCalls
        T.falsy(Triggers.PreferFacility(record, "hydration"),
            "active combat does not schedule a nearby-water movement task")
        PNC.NeedSupplyBridge.Evaluate(record, "HYDRATION")
        T.equal(supplyCalls, beforeCombatWater + 1,
            "combat remains active while hydration falls back to inventory")
        record.runtime.target = nil

        PNC.FacilityJobDefinitions = {
            Get = function(capability)
                if capability == "food.dine" then
                    return { needEffect = "primitive" }
                end
                return nil
            end,
        }
        PNC.PathService = {
            GetMovementRecoveryState = function()
                return {
                    active = true, watchable = true,
                    lastProgressAt = 1200, provider = "engine_path",
                }
            end,
        }
        record.runtime.facilityActivity = {
            taskLeaseId = "lease:travel",
            capability = "food.dine",
            phase = "TRAVELLING",
            lastProgressAt = 1000,
        }
        local recovery = Triggers.GetRecoveryState({
            npcId = record.id, sourceRef = "hunger", leaseId = "lease:travel",
            capability = "food.dine", phase = "TRAVEL",
        })
        T.equal(recovery.phase, "TRAVEL",
            "NeedFacility did not preserve the PathService travel phase")
        T.truthy(recovery.watchable,
            "NeedFacility did not consume the PathService movement watchdog")
        T.equal(recovery.lastProgressAt, 1200,
            "NeedFacility did not use PathService movement progress")

        PNC.PathService.GetMovementRecoveryState = function()
            return { active = false, watchable = false, lastProgressAt = 1200 }
        end
        recovery = Triggers.GetRecoveryState({
            npcId = record.id, sourceRef = "hunger", leaseId = "lease:travel",
            capability = "food.dine", phase = "TRAVEL",
        })
        T.truthy(recovery.watchable and recovery.timeoutMs == 15000,
            "an inactive PathService lane did not get a bounded recovery window")

        record.runtime.facilityActivity.phase = "STARTING"
        record.runtime.facilityActivity.lastProgressAt = 2000
        recovery = Triggers.GetRecoveryState({
            npcId = record.id, sourceRef = "hunger", leaseId = "lease:travel",
            capability = "food.dine", phase = "WAITING",
        })
        T.truthy(recovery.watchable and recovery.timeoutMs == 15000,
            "NeedFacility scene startup did not have a bounded watchdog")
        record.runtime.facilityActivity = nil

        atHome = true
        record.needs.fatigue = 0.90
        record.runtime.manualActivityDisabled = "sleep"
        T.falsy(Triggers.PreferFacility(record, "sleep"),
            "sleep stays disabled after the manual sleep toggle is turned off")
        local suppressedSleep = false
        for _, candidate in ipairs(Triggers.GetCandidates(record.id)) do
            if candidate.sourceRef == "sleep" then suppressedSleep = true end
        end
        T.falsy(suppressedSleep,
            "the fatigue provider does not immediately requeue disabled sleep")
        record.runtime.manualActivityDisabled = nil

        -- A refill lease must not survive a planner change after the destination was
        -- filled. Only the explicit scene cleanup tick may continue without a current
        -- refill plan; otherwise a full bottle re-enters the same scene forever.
        local refillPlanValid = true
        local refillContainer = { id = "route:bottle" }
        PNC.Inventory = {
            GetWaterContainer = function() return refillContainer end,
            IsRefillableWaterContainer = function(item)
                return item == refillContainer
            end,
        }
        PNC.NearbyWaterService = {
            ResolveHydrationPlan = function(_, mode)
                if mode == "refill" then
                    if refillPlanValid then
                        return { action = "fill_container", sourceKey = "sink:route" }
                    end
                    return nil, "WATER_CONTAINER_FULL"
                end
                if not refillPlanValid then
                    return { action = "drink_container", activityItemID = "route:bottle" }
                end
                return nil
            end,
            FindFillSource = function()
                return { key = "sink:route" }
            end,
        }
        local activeRefillRecord = {
            id = "npc:active-refill", runtime = {
                facilityActivity = { taskLeaseId = "lease:refill" },
            },
        }
        local activeRefillLease = { leaseId = "lease:refill" }
        local refillRoute = PNC.NeedFacilityAwayRoutes.Get("water_refill")
        T.truthy(refillRoute.CanContinue(activeRefillRecord, activeRefillLease),
            "an active refill remains valid while its shared plan is fillable")
        refillPlanValid = false
        T.falsy(refillRoute.CanContinue(activeRefillRecord, activeRefillLease),
            "a full destination invalidates the stale refill lease")
        activeRefillRecord.runtime.facilityActivity.completionRequested = true
        activeRefillRecord.runtime.facilityActivity.failedReason =
            "WATER_CONTAINER_FULL"
        T.falsy(refillRoute.CanContinue(activeRefillRecord, activeRefillLease),
            "a failed refill cannot continue just because completion was requested")
        activeRefillRecord.runtime.facilityActivity.failedReason = nil

        -- A queued candidate can retain its original refill plan after the effect has
        -- failed. Every planned-route admission path must still honor the cooldown.
        refillPlanValid = true
        activeRefillRecord.runtime.facilityActivity = nil
        activeRefillRecord.runtime.waterRefillRetryAt = 6000
        local originalGetLiveZombie = PNC.Registry.GetLiveZombie
        PNC.Registry.GetLiveZombie = function() return {} end
        T.falsy(refillRoute.IsAvailable(activeRefillRecord),
            "planned refill availability honors the failure cooldown")
        local refillValid, refillReason = refillRoute.Validate(activeRefillRecord)
        T.falsy(refillValid,
            "planned refill validation honors the failure cooldown")
        T.equal(refillReason, "WATER_REFILL_RETRY_COOLDOWN",
            "planned refill validation exposes the cooldown reason")
        local refillAssignment, assignmentReason = refillRoute.Assign(
            activeRefillRecord)
        T.falsy(refillAssignment,
            "stale queued refill assignment is rejected during the cooldown")
        T.equal(assignmentReason, "WATER_REFILL_RETRY_COOLDOWN",
            "stale queued refill assignment exposes the cooldown reason")
        PNC.Registry.GetLiveZombie = originalGetLiveZombie
    end)

    T.test("provision_live_workflow", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        local now = 1000
        local homeRequests = 0
        local returningHome = false
        local atHome = false
        PNC = {
            Core = { Now = function() return now end, DeepCopy = deepCopy },
            Registry = { Data = {} },
            OrderSystem = { SetOrder = function(record, order)
                record.orderSpec = order
            end },
            BaseService = { GetForColony = function(id)
                return id == "colony:1" and { id = "base:1" } or nil
            end },
            StockpileAccessService = { FindNearest = function()
                return { id = "stockpile:1", x = 20, y = 21, z = 0 }
            end },
            ColonyStorageService = {},
            HomeDutyService = {
                IsAtHome = function() return atHome end,
                IsReturningHome = function() return returningHome end,
                SendHome = function()
                    homeRequests = homeRequests + 1
                    return true, "RETURNING_HOME"
                end,
            },
        }

        function PNC.Registry.Get(id) return PNC.Registry.Data[tostring(id)] end
        function PNC.Registry.GetLiveZombie(id)
            return id == "live_provisioner" and {
                getX = function() return 3 end,
                getY = function() return 4 end,
                getZ = function() return 0 end,
            } or nil
        end

        PNC.Registry.Data.live_provisioner = {
            id = "live_provisioner", alive = true,
            affiliation = { factionID = "faction:1", communityID = "colony:1" },
            x = 3, y = 4, z = 0, runtime = {},
        }

        local Definitions = require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        local Repository = require "PNC/Production/PNC_WorkRepository"
        Repository.Import(nil)
        local Work = require "PNC/Production/PNC_WorkService"
        Work.ClaimsByStation, Work.ClaimsByWorker = {}, {}

        local reservation = { id = "production:provision:1" }
        local reserved = true
        local collected = 0
        local released = 0
        local reservationCalls = 0
        PNC.ColonyStorageService.ReserveProductionMaterials = function()
            reservationCalls = reservationCalls + 1
            reserved = true
            return reservation
        end
        PNC.ColonyStorageService.GetProductionReservation = function(id)
            return reserved and id == reservation.id and reservation or nil
        end
        PNC.ColonyStorageService.ReleaseProductionReservation = function(id)
            if id == reservation.id then reserved, released = false, released + 1 end
            return true
        end
        PNC.ColonyStorageService.CollectProductionReservation = function()
            reserved, collected = false, collected + 1
            return true, { itemIds = { "item:1" }, records = { { quantity = 1 } } }
        end

        local Scheduler = PNC.ProvisionScheduler or { Internal = {} }
        PNC.ProvisionScheduler = Scheduler
        T.load("ProjectHoomans", "server",
            "PNC/Provision/ProvisionScheduler/PNC_ProvisionScheduler_WorkBridge.lua")
        T.truthy(Scheduler.BindWorkService(Work), "provision work bridge bound")

        local record = PNC.Registry.Data.live_provisioner
        local storage = {
            id = "storage:1", settlementId = "colony:1",
            ownerFactionId = "faction:1",
        }
        local state = {}
        atHome = true
        record.orderSpec = { kind = "follow" }
        local blocked, blockedReason = Scheduler.QueueLivePickup(record, storage, {
            purpose = "PROVISION", resourceKind = "FOOD", priority = 80,
        }, {
            { descriptor = { fullType = "Base.Apple" }, quantity = 1 },
        }, {})
        T.equal(blocked, nil, "following NPC cannot queue provision pickup")
        T.equal(blockedReason, "provision_blocked_while_following",
            "following provision blocker")
        T.equal(reservationCalls, 0,
            "following provision blocker runs before storage reservation")
        record.orderSpec = nil
        local queued, reason, details = Scheduler.QueueLivePickup(record, storage, {
            purpose = "PROVISION", resourceKind = "FOOD", priority = 80,
        }, {
            { descriptor = { fullType = "Base.Apple" }, quantity = 1 },
        }, state)
        T.equal(queued, false, "live provision waits for stockpile pickup")
        T.equal(reason, "provision_pickup_queued", "live provision queue reason")
        T.truthy(details and details.workOrderId, "live provision work order id")
        T.equal(state.phase, "TRAVEL_TO_STOCKPILE", "live provision phase")
        atHome = false

        local order = Work.Queries.Get(details.workOrderId)
        T.equal(order.operation, "PROVISION_PICKUP", "provision work operation")
        T.equal(order.locationPolicy.start, "HOME",
            "provision pickup starts at home")
        T.equal(order.locationPolicy.execution, "HOME",
            "provision pickup executes at home")
        T.equal(order.locationPolicy.returnHome, "HOME",
            "provision pickup returns an away worker home before retrying")
        T.equal(order.status, Definitions.STATUS.QUEUED, "provision order queued")
        -- Tasking owns the eventual claim once its provider is installed. WorkService
        -- must still initiate the home handoff for a home-only order.
        local taskingEvents = 0
        PNC.Tasking = {
            Providers = { work = {} },
            Commands = {},
            Events = { Emit = function() taskingEvents = taskingEvents + 1 end },
        }
        returningHome = true
        local workerAvailable, workerReason = Work.Internal.workerAvailable(record, order)
        T.falsy(workerAvailable,
            "provision does not reacquire a worker already returning home")
        T.equal(workerReason, "WORKER_RETURNING_HOME",
            "provision reports the worker return-home gate")
        local assignmentDiagnostics = Work.Queries.BuildAssignmentDiagnostics(
            record.id)
        T.equal(assignmentDiagnostics.totalOrders, 1,
            "assignment diagnostics count the durable order")
        T.equal(assignmentDiagnostics.assignableOrders, 1,
            "assignment diagnostics count the waiting order")
        T.equal(assignmentDiagnostics.eligibleOrders, 0,
            "assignment diagnostics reject the returning worker")
        T.equal(assignmentDiagnostics.rejectionCounts.WORKER_RETURNING_HOME, 1,
            "assignment diagnostics retain the rejection reason")
        returningHome = false
        Work.Tick(now + 1)
        order = Work.Queries.Get(order.id)
        T.equal(order.status, Definitions.STATUS.WAITING_FOR_WORKER,
            "away provision waits for a home worker")
        T.equal(order.blockedReason, "WORKER_RETURNING_HOME",
            "away provision reports the return-home handoff")
        T.equal(homeRequests, 1,
            "away provision redirects the NPC home")
        T.truthy(taskingEvents > 0,
            "home handoff wakes the tasking arbiter")
        -- The remainder of this workflow exercises the legacy direct scheduler path;
        -- the assertions above cover the task-provider handoff itself.
        PNC.Tasking.Providers.work = nil
        atHome = true
        T.truthy(Work.Commands.Assign(order.id, record.id),
            "home worker claims the provision order")
        atHome = false
        Work.Tick(Work.NextPassAt + 1)
        order = Work.Queries.Get(order.id)
        T.equal(order.payload.reservationId, nil,
            "abandoned provision releases its storage reservation")
        T.equal(homeRequests, 2,
            "abandoned provision redirects its worker home")
        atHome = true
        Work.Tick(Work.NextPassAt + 1)
        order = Work.Queries.Get(order.id)
        T.equal(order.status, Definitions.STATUS.TRAVEL_TO_STOCKPILE,
            "provision order starts at stockpile")
        T.equal(record.orderSpec.phase, "COLLECT_INPUTS",
            "live provision targets stockpile first")
        T.equal(record.orderSpec.x, 20, "stockpile x target")
        T.equal(record.orderSpec.y, 21, "stockpile y target")

        Work.Tick(now + 1)
        T.equal(homeRequests, 2,
            "provision scheduler does not redirect a worker already at home")
        T.equal(Work.Queries.Get(order.id).status,
            Definitions.STATUS.TRAVEL_TO_STOCKPILE,
            "provision scheduler preserved the stockpile travel phase")

        T.truthy(Work.Commands.CollectInputs(order.id, record.id),
            "live provision collects at stockpile")
        order = Work.Queries.Get(order.id)
        T.equal(collected, 1, "provision storage transfer occurs at stockpile")
        T.equal(order.status, Definitions.STATUS.TRAVEL_TO_STATION,
            "provision moves to completion phase after pickup")
        T.equal(record.orderSpec.phase, "WORK_AT_STATION",
            "provision order leaves collection phase")

        T.truthy(Work.Commands.AddProgress(order.id, record.id, 1),
            "live provision completes after pickup")
        T.equal(Work.Queries.Get(order.id).status, Definitions.STATUS.COMPLETED,
            "provision order completed")
        T.equal(released, 1, "abandoned provision released its reservation once")
    end)

    T.test("task_cancellation", function()
        -- uses shared kernel T
        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        local clock, sequence = 1000, 0
        PNC = { Core = {
            Now = function() return clock end,
            GenerateID = function(prefix) sequence = sequence + 1
                return prefix .. ":" .. tostring(sequence) end,
        } }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Tasking/PNC_TaskRequestDefinitions.lua")
        local Leases = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskLeaseService.lua")

        local lease = T.truthy(Leases.Create({ npcId = "npc", taskId = "task",
            kind = "SLEEP", sourceDomain = "needs", sourceRef = "fatigue",
            precedence = "NORMAL_NEED", urgency = 0.8, capability = "sleep.bed",
            interruptPolicy = "NORMAL" }, {}))
        T.truthy(Leases.SetPhase(lease.leaseId, "ATOMIC_COMMIT"),
            "lease enters atomic commit")
        local ok, reason = Leases.RequestCancellation(lease.leaseId, "player")
        T.truthy(ok, "atomic cancellation is recorded")
        T.equal(reason, "CANCELLATION_DEFERRED", "atomic cancellation is deferred")
        T.equal(lease.phase, "ATOMIC_COMMIT", "atomic phase is not interrupted")
        ok, reason = Leases.RequestCancellation(lease.leaseId, "player_again")
        T.truthy(ok, "repeated cancellation is idempotent")
        T.equal(reason, "CANCELLATION_DEFERRED", "idempotent result remains deferred")
        T.truthy(Leases.SetPhase(lease.leaseId, "WORKING"), "atomic section finishes")
        T.truthy(lease.cancellationRequested, "cancellation remains pending for cleanup")

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local releasedReservation, cancelledInputs
        local order = { id = "work:1", operation = "CRAFT", status = "WORKING",
            completionStarted = true, workerId = "npc", stationId = "station",
            facilityReservationId = "reservation", progress = 4, requiredWork = 10,
            revision = 1, payload = { input = { staged = true } } }
        PNC.WorkRepository = {
            Get = function(id) return id == order.id and order or nil end,
            MarkDirty = function() end,
        }
        PNC.WorkInputService = { Cancel = function() cancelledInputs = true end }
        PNC.FacilityReservations = { Release = function(id)
            releasedReservation = id; return true
        end }
        PNC.Tasking = { Internal = {
            SafeCall = function(_, callback, _, ...)
                local callbackOK, first, second = pcall(callback, ...)
                if not callbackOK then return false, nil, first end
                return true, first, second
            end,
        } }
        local staleLease = T.truthy(Leases.Create({
            npcId = "stale-npc", taskId = "stale-task", kind = "SLEEP",
            sourceDomain = "needs", sourceRef = "fatigue",
            precedence = "NORMAL_NEED", urgency = 0.8, capability = "sleep.bed",
            interruptPolicy = "NORMAL",
        }, { reservationId = "already-released" }))
        PNC.FacilityReservations.Release = function(id)
            if id == "already-released" then
                return false, "RESERVATION_NOT_FOUND"
            end
            releasedReservation = id
            return true
        end
        ok, reason = Leases.Release(staleLease.leaseId, "stale_cleanup")
        T.truthy(ok, "missing facility reservation is idempotent at lease cleanup")
        T.equal(reason.leaseId, staleLease.leaseId,
            "stale lease still returns its released record")
        T.equal(Leases.Get(staleLease.leaseId), nil,
            "stale lease is removed after reservation already disappeared")
        T.equal(Leases.ForNPC("stale-npc"), nil,
            "stale npc lease index is removed after cleanup")
        PNC.Tasking = nil
        PNC.Registry = { Get = function() return { id = "npc", runtime = {
            workOrderId = order.id,
        } } end }
        PNC.OrderSystem = { SetOrder = function() end }
        local Work = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkService.lua")
        ok, reason = Work.Commands.Cancel(order.id, "player")
        T.truthy(ok, "work cancellation is accepted during atomic completion")
        T.equal(reason, "CANCELLATION_DEFERRED", "work cancellation reports deferral")
        T.equal(order.status, "CANCELLING", "durable request exposes cancelling state")
        T.equal(releasedReservation, nil, "atomic cancellation does not clean up early")
        order.completionStarted = false
        T.truthy(Work.Commands.Cancel(order.id, "player"),
            "deferred cancellation resumes through the same command")
        T.equal(order.status, "CANCELLED", "deferred work reaches cancelled")
        T.equal(releasedReservation, "reservation", "facility reservation is released")
        T.truthy(cancelledInputs, "input reservation cleanup shares cancellation path")
        T.truthy(Work.Commands.Cancel(order.id, "player_again"),
            "terminal cancellation remains idempotent")

        Work.CancellationHandlers = Work.CancellationHandlers or {}
        local failedOrder = { id = "work:failed-cancel", operation = "BUILD_OBJECT",
            status = "BLOCKED", blockedReason = "WORKER_UNAVAILABLE", revision = 1,
            payload = { input = { consume = true } } }
        local originalGet = PNC.WorkRepository.Get
        PNC.WorkRepository.Get = function(id)
            if id == failedOrder.id then return failedOrder end
            return originalGet(id)
        end
        Work.CancellationHandlers.BUILD_OBJECT = function()
            return false, "CLEANUP_FAILED"
        end
        ok, reason = Work.Commands.Cancel(failedOrder.id, "player")
        T.falsy(ok, "failed cleanup was reported as a successful cancellation")
        T.equal(reason, "CLEANUP_FAILED", "cleanup failure reason was lost")
        T.equal(failedOrder.status, "BLOCKED",
            "failed cancellation did not restore the blocked status")
        T.equal(failedOrder.cancellationFailureReason, "CLEANUP_FAILED",
            "failed cancellation did not retain its diagnostic reason")

        PNC.ColonyStorageService = {
            ReleaseProductionReservation = function()
                return false, "reservation_not_found"
            end,
        }
        local Input = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkInputService.lua")
        local compactedOrder = { id = "work:compacted", payload = {
            input = { consume = true, committed = false },
        } }
        T.truthy(Input.Cancel(compactedOrder),
            "compacted building input could not be cancelled idempotently")
        compactedOrder.payload.input.reservationId = "already-released"
        T.truthy(Input.Cancel(compactedOrder),
            "already-released reservation blocked cancellation")
    end)

    T.test("task_request_contract", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        local npc2 = { id = "npc-2", name = "Riley",
            affiliation = { communityID = "colony-1" },
            runtime = { facilityActivity = {
                capability = "sleep", phase = "WORKING", taskLeaseId = "lease",
            } } }
        local npc3 = { id = "npc-3", name = "Morgan",
            affiliation = { communityID = "colony-1" },
            runtime = { facilityActivity = {
                capability = "food.dine", phase = "WORKING", taskLeaseId = "",
            } } }
        local cancelledLease
        local stoppedActivity
        local cancelledMedical
        PNC = {
            Core = { Now = function() return 70000 end },
            Registry = { Get = function(id)
                return id == "npc-2" and npc2 or id == "npc-3" and npc3 or nil
            end, ForEach = function(callback)
                callback(npc2); callback(npc3)
            end },
            TaskLeaseService = { ByID = {
                lease = { leaseId = "lease", taskId = "need:npc-2:sleep",
                    npcId = "npc-2", kind = "SLEEP", sourceDomain = "needs",
                    phase = "TRAVEL", startedAt = 65000, lastProgressAt = 66000 },
            }, Get = function(id) return id == "lease"
                and PNC.TaskLeaseService.ByID.lease or nil end },
            CompanionCommands = { IsOwnedByPlayer = function() return true end },
            FacilityJobs = { Stop = function(record)
                stoppedActivity = record.id; return true
            end },
            Tasking = { Commands = { CancelLease = function(id)
                cancelledLease = id; return true
            end } },
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Tasking/PNC_TaskRequestDefinitions.lua")

        local cancelled
        PNC.WorkService = {
            Queries = {
                Get = function(id) return id == "work:1" and {
                    id = id, colonyId = "colony-1", factionId = "faction-1",
                } or nil end,
                BuildTaskSnapshot = function()
                    return {{ id = "work:1", status = "WORKING", operation = "CRAFT",
                        createdAt = 1000, lastProgressAt = 2000 }}
                end,
            },
            Commands = {
                Cancel = function(id) cancelled = id; return true end,
                Pause = function() return true end,
                Resume = function() return true end,
            },
        }
        PNC.ProductionContext = { ForPlayer = function()
            return { colony = { id = "colony-1" }, faction = { id = "faction-1" } }
        end }

        local medicalTask = {
            id = "medical:1", operation = "MEDICAL_CARE",
            status = "WAITING_FOR_DOCTOR", phase = "WAITING_FOR_DOCTOR",
            patientKind = "npc", patientId = "npc-3",
            communityId = "colony-1", factionId = "faction-1",
            woundParts = { "Hand_L", "ForeArm_L" }, currentWoundIndex = 1,
            priority = 50, lastProgressAt = 69000,
        }
        PNC.MedicalCareService = {
            TERMINAL = { COMPLETED = true, CANCELLED = true,
                FAILED = true, QUARANTINED = true },
            List = function() return { medicalTask } end,
            Get = function(id) return id == medicalTask.id and medicalTask or nil end,
            Cancel = function(id)
                cancelledMedical = id
                medicalTask.status = "CANCELLED"
                return true
            end,
        }

        local Requests = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskRequestService.lua")
        local rows = Requests.Queries.BuildSnapshot("colony-1", 70000)
        T.equal(#rows, 4, "durable, medical, leased, and active activities share one read model")
        T.equal(rows[1].requestId, "work:1", "work order remains canonical ID")
        T.equal(rows[1].lifecycleState, "WORKING", "work lifecycle is normalized")
        T.truthy(rows[1].stalled, "stalled is derived from meaningful progress")
        T.equal(rows[2].requestId, "need:npc-2:sleep", "lease appears as transient task")
        T.falsy(rows[2].durable, "transient task is not persisted as a request")
        T.equal(rows[3].requestId, "activity:npc-3",
            "lease-free active activity appears as a transient task")
        T.equal(rows[4].requestId, "medical:1", "medical request keeps canonical ID")
        T.equal(rows[4].taskGroup, "medical", "medical request is grouped for the UI")
        T.equal(rows[4].lifecycleState, "WAITING_WORKER",
            "medical lifecycle is normalized for the shared task view")
        T.equal(rows[4].cancelAction, "cancel_medical",
            "unclaimed medical request uses its durable cancellation action")
        T.truthy(Requests.Commands.CancelForPlayer({}, "work:1", "test"),
            "authorized cancel routes to state owner")
        T.equal(cancelled, "work:1", "request adapter delegates mutation")
        T.truthy(Requests.Commands.CancelTransientForPlayer({},
            "need:npc-2:sleep", "test"), "transient task cancellation is authorized")
        T.equal(cancelledLease, "lease", "transient task cancellation targets its lease")
        T.truthy(Requests.Commands.CancelTransientForPlayer({},
            "activity:npc-3", "test"), "lease-free activity cancellation is authorized")
        T.equal(stoppedActivity, "npc-3",
            "lease-free activity cancellation stops the activity owner")
        T.truthy(Requests.Commands.CancelMedicalForPlayer({}, "medical:1", "test"),
            "authorized medical cancellation routes to the medical owner")
        T.equal(cancelledMedical, "medical:1",
            "medical cancellation targets the durable request")
    end)

    T.test("tasking_budget", function()
        -- uses shared kernel T
        -- Verifies that tasking stops after its time budget and resumes queued work
        -- on the next scheduled pump.

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local clock = 0
        local queue = {}
        for index = 1, 5 do
            queue[#queue + 1] = { npcId = "npc:" .. tostring(index) }
        end

        local Tasking = {
            Commands = {},
            Providers = {},
            Executors = {},
            Internal = {
                SafeCall = function(_, callback, _, ...)
                    return true, callback(...)
                end,
            },
            Events = { Emit = function() end },
            Inbox = {
                Count = function() return #queue end,
                Pop = function()
                    local entry = table.remove(queue, 1)
                    return entry
                end,
                Causes = function() return {} end,
            },
            Diagnostics = { counters = {
                eventProcesses = 0, executorFailures = 0, executorTicks = 0,
            } },
            TaskLeaseService = { Active = {}, Get = function() return nil end },
            NextPumpAt = 0,
            ExecutorCursor = 0,
            PUMP_INTERVAL_MS = 250,
            TIME_BUDGET_MS = 2,
            MAX_REEVALUATIONS_PER_PUMP = 8,
            MAX_EXECUTOR_TICKS_PER_PUMP = 16,
            ORPHAN_RECONCILE_INTERVAL_MS = 5000,
            NextOrphanReconcileAt = 0,
            Initialized = true,
        }

        PNC = {
            Core = { Now = function() return clock end },
            Tasking = Tasking,
            TaskLeaseService = Tasking.TaskLeaseService,
        }

        Tasking.Commands.Reevaluate = function()
            clock = clock + 1
            return true
        end

        T.load("ProjectHoomans", "server", "PNC/Tasking/Tasking/PNC_Tasking_Pump.lua")

        local first = Tasking.Commands.Pump(0)
        T.equal(first, 2, "first tasking pump respects its time budget")
        T.equal(#queue, 3, "first tasking pump leaves queued work")

        clock = 250
        local second = Tasking.Commands.Pump(clock)
        T.equal(second, 2, "second tasking pump resumes queued work")
        T.equal(#queue, 1, "second tasking pump leaves only the final entry")

        clock = 500
        local third = Tasking.Commands.Pump(clock)
        T.equal(third, 1, "third tasking pump drains the remaining entry")
        T.equal(#queue, 0, "tasking queue is eventually drained")
    end)

    T.test("tasking_event_inbox", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "")
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        local clock, sequence = 1000, 0
        local record = { id = "npc", alive = true, runtime = {} }
        PNC = {
            Core = {
                Now = function() return clock end,
                GenerateID = function(prefix)
                    sequence = sequence + 1
                    return prefix .. ":" .. tostring(sequence)
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = item end
                    return output
                end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                ForEach = function(callback) callback(record) end,
            },
        }
        Events = { OnTick = { Add = function() end } }

        local Priority = T.load(ROOT .. "PNC/Tasking/PNC_TaskPriority.lua")
        local Intent = T.load(ROOT .. "PNC/Tasking/PNC_TaskIntent.lua")
        local Leases = T.load(ROOT .. "PNC/Tasking/PNC_TaskLeaseService.lua")
        package.preload["PNC/Tasking/PNC_TaskPriority"] = function() return Priority end
        package.preload["PNC/Tasking/PNC_TaskIntent"] = function() return Intent end
        package.preload["PNC/Tasking/PNC_TaskLeaseService"] = function() return Leases end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload[
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"
        ] = function() return {} end

        local Tasking = T.load(ROOT .. "PNC/Tasking/PNC_Tasking.lua")
        Tasking.Initialized = true

        local first = Tasking.Events.Emit("NEED_CHANGED", {
            npcId = record.id, source = "test", entityId = "hunger",
        })
        local second = Tasking.Events.Emit("INVENTORY_CHANGED", {
            npcId = record.id, source = "test", entityId = "food",
        })
        T.truthy(first and second, "task events are accepted")
        T.equal(Tasking.Inbox.Count(), 1, "events coalesce by NPC")
        local entry = Tasking.Inbox.Pop()
        T.equal(entry.cause, "INVENTORY_CHANGED", "latest cause is selected")
        local causes = Tasking.Inbox.Causes(entry)
        T.equal(#causes, 2, "coalesced causes remain auditable")
        T.equal(Tasking.Inbox.Count(), 0, "popping clears pending state")

        local observed
        local listener = function(event) observed = event end
        T.truthy(Tasking.Events.Subscribe("EVENT_OBSERVED", listener, "test"),
            "task event listener registers")
        T.truthy(Tasking.Events.Subscribe("EVENT_OBSERVED", listener, "test"),
            "task event listener registration is idempotent")
        Tasking.Events.Emit("EVENT_OBSERVED", { npcId = record.id,
            source = "test", payload = { value = 7 } }, { enqueue = false })
        T.equal(observed.payload.value, 7, "task listener receives typed event")
        T.equal(Tasking.Events.ClearOwner("test"), 1,
            "task event owner cleanup removes listeners")

        local safe, _, reason = Tasking.Internal.SafeCall("test_callback",
            function() error("provider exploded") end, { npcId = record.id })
        T.falsy(safe, "callback failure is contained")
        T.contains(reason, "provider exploded", "callback failure is recorded")
        T.equal(Tasking.Diagnostics.counters.callbackFailures, 1,
            "callback failure counter increments")

        local lease = T.truthy(Leases.Create({
            npcId = record.id, taskId = "task:test", kind = "TEST",
            sourceDomain = "test", sourceRef = "test", precedence = "NORMAL_WORK",
            urgency = 0.5, capability = "test",
        }, {}))
        local valid, invalidReason = Leases.SetPhase(lease.leaseId, "DONE")
        T.falsy(valid, "lease cannot skip directly to done")
        T.equal(invalidReason, "INVALID_TASK_PHASE_TRANSITION",
            "invalid phase transition has a stable reason")
        T.truthy(Leases.SetPhase(lease.leaseId, "WAITING_FOR_WORLD"),
            "phase aliases normalize to the canonical waiting phase")
        T.equal(lease.phase, "WAITING", "waiting phase is canonical")
        T.truthy(Leases.RequestCancellation(lease.leaseId, "test"),
            "lease cancellation is recorded")
        T.truthy(Leases.Release(lease.leaseId, "test"),
            "lease release remains possible after cancellation")
        T.truthy(Leases.CheckInvariants(), "lease indexes remain consistent")
    end)

    T.test("tasking_priority", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "")
        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        PNC = {}
        local Priority = T.load(ROOT .. "PNC/Tasking/PNC_TaskPriority.lua")

        local bands = Priority.ORDER
        for index = 1, #bands - 1 do
            T.truthy(Priority.Compare({ precedence = bands[index], urgency = 0 },
                { precedence = bands[index + 1], urgency = 1 }) > 0,
                bands[index] .. " must outrank " .. bands[index + 1])
        end
        T.truthy(Priority.Compare({ precedence = "CRITICAL_NEED", urgency = 0 },
            { precedence = "NORMAL_WORK", urgency = 1 }) > 0,
            "scores must not leak across precedence bands")
        local allowed, reason = Priority.CanPreempt({ precedence = "NORMAL_WORK",
            urgency = 0.76, phase = "WORKING" }, { precedence = "NORMAL_WORK",
            urgency = 0.77 })
        T.truthy(not allowed and reason == "CURRENT_TASK_STICKY",
            "tiny same-band changes should remain sticky")
        T.truthy(Priority.CanPreempt({ precedence = "NORMAL_WORK", urgency = 1,
            phase = "WORKING" }, { precedence = "CRITICAL_NEED", urgency = 0 }))
        allowed, reason = Priority.CanPreempt({ precedence = "NORMAL_WORK",
            urgency = 0, phase = "ATOMIC_COMMIT" }, { precedence = "HARD_EMERGENCY",
            urgency = 1 })
        T.truthy(not allowed and reason == "CURRENT_TASK_ATOMIC",
            "atomic commits must not be interrupted")
        T.truthy(not Priority.CanPreempt({ precedence = "CRITICAL_NEED", urgency = 0,
            phase = "WORKING" }, { precedence = "NORMAL_WORK", urgency = 1 }),
            "work must not interrupt critical self-care")
    end)

    T.test("tasking_safe_call_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local warnings = {}
        PNC = {
            Core = {
                Now = function() return now end,
                LogWarn = function(message) warnings[#warnings + 1] = message end,
            },
            Tasking = {
                Commands = {},
                Queries = {},
                Events = {},
                Inbox = {},
                Providers = {},
                Executors = {},
                Internal = {},
                Diagnostics = {
                    counters = { callbackFailures = 0 },
                    recentFailures = {},
                },
            },
            TaskPriority = {},
            TaskLeaseService = {},
            PerformanceScalingDiagnostics = {},
        }

        local Tasking = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Tasking/PNC_Tasking_Core.lua")

        local safe, _, reason = Tasking.Internal.SafeCall(
            "executor.tick",
            function() error("provider exploded", 0) end,
            { npcId = "darin", leaseId = "lease-1", domain = "needs" }
        )
        T.falsy(safe, "callback failure remains contained")
        T.contains(reason, "provider exploded", "callback reason is returned")
        T.equal(Tasking.Diagnostics.counters.callbackFailures, 1,
            "callback failure counter increments")
        T.equal(#warnings, 1, "callback failure is visible in the warning log")
        T.contains(warnings[1], "stage=executor.tick", "warning includes stage")
        T.contains(warnings[1], "npc=darin", "warning includes npc")
        T.contains(warnings[1], "lease=lease-1", "warning includes lease")
        T.contains(warnings[1], "domain=needs", "warning includes domain")
        T.contains(warnings[1], "provider exploded", "warning includes error")

        Tasking.Internal.SafeCall(
            "executor.tick",
            function() error("provider exploded", 0) end,
            { npcId = "darin", leaseId = "lease-1", domain = "needs" }
        )
        T.equal(#warnings, 1, "identical callback failures are rate limited")
    end)

    T.test("tasking_sleep", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "")
        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        local now, id = 1000, 0
        local records = {
            one = { id = "one", alive = true, needs = { fatigue = 0.85 }, runtime = {} },
            two = { id = "two", alive = true, needs = { fatigue = 0.85 }, runtime = {} },
        }
        PNC = { Core = {
            Now = function() return now end,
            GenerateID = function(prefix) id = id + 1; return prefix .. ":" .. id end,
            DeepCopy = function(value)
                if type(value) ~= "table" then return value end
                local output = {}; for key, item in pairs(value) do output[key] = item end
                return output
            end,
        }, Registry = { Get = function(value) return records[value] end,
            ForEach = function(callback) for _, record in pairs(records) do callback(record) end end },
        FacilityReservations = { ByID = {}, Release = function(reservationId)
            PNC.FacilityReservations.ByID[reservationId] = nil; return true
        end }, }
        Events = { OnTick = { Add = function() end } }

        local Priority = T.load(ROOT .. "PNC/Tasking/PNC_TaskPriority.lua")
        local Intent = T.load(ROOT .. "PNC/Tasking/PNC_TaskIntent.lua")
        local Leases = T.load(ROOT .. "PNC/Tasking/PNC_TaskLeaseService.lua")
        package.preload["PNC/Tasking/PNC_TaskPriority"] = function() return Priority end
        package.preload["PNC/Tasking/PNC_TaskIntent"] = function() return Intent end
        package.preload["PNC/Tasking/PNC_TaskLeaseService"] = function() return Leases end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload[
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"
        ] = function() return {} end
        local Tasking = T.load(ROOT .. "PNC/Tasking/PNC_Tasking.lua")

        local available, facilityValid = true, true
        Tasking.Commands.RegisterProvider("Needs", {
            GetCandidates = function(npcId) return {{ taskId = "sleep:" .. npcId,
                npcId = npcId, kind = "SLEEP", sourceDomain = "Needs",
                sourceRef = "fatigue", precedence = "CRITICAL_NEED", urgency = 0.85,
                capability = "sleep" }} end,
            Validate = function() return facilityValid end,
            Assign = function(intent)
                if not available then return nil, "NO_ACTIVITY_CAPACITY" end
                available = false
                local reservationId = "bed:1"
                PNC.FacilityReservations.ByID[reservationId] = true
                return { facilityId = "barracks", componentId = "bed",
                    reservationId = reservationId, executionMode = "ABSTRACT" }
            end,
            Start = function() return true end,
            CanContinue = function(lease)
                return PNC.FacilityReservations.ByID[lease.reservationId] ~= nil
            end,
            Cancel = function() available = true end,
        })
        T.truthy(Tasking.Commands.Reevaluate("one", "NEED_STATE_CHANGED"))
        local first = Tasking.Queries.GetLease("one")
        T.truthy(first and first.facilitySlotId == "bed", "sleep must lease the bed slot")
        local second, reason = Tasking.Commands.Reevaluate("two", "NEED_STATE_CHANGED")
        T.truthy(not second and reason == "NO_ACTIVITY_CAPACITY",
            "two NPCs must not own the same bed")
        Tasking.Commands.CancelForNPC("one", "test_cancel")
        local metadataLease = Leases.Create({
            npcId = "one", taskId = "food:one", kind = "EAT",
            sourceDomain = "Needs", sourceRef = "hunger",
            precedence = "NORMAL_NEED", urgency = 0.5,
            capability = "food.dine",
        }, {
            facilityId = "dining", componentId = "table",
            resourceKind = "personal_food",
            activityItemID = "food:apple",
            activityItemFullType = "Base.Apple",
            executionMode = "ABSTRACT",
        })
        T.equal(metadataLease.activityItemID, "food:apple",
            "task leases preserve the exact food item identity")
        T.equal(metadataLease.activityItemFullType, "Base.Apple",
            "task leases preserve the food full type")
        T.equal(metadataLease.resourceKind, "personal_food",
            "task leases preserve the transactional food resource kind")
        T.truthy(Leases.Release(metadataLease.leaseId, "test_metadata"),
            "food metadata lease releases cleanly")
        available = true
        T.truthy(Tasking.Commands.Reevaluate("two", "FACILITY_SLOT_RELEASED"),
            "released bed should become assignable")
        PNC.FacilityReservations.ByID["bed:1"] = nil
        facilityValid = false
        Tasking.Commands.Reevaluate("two", "FACILITY_DESTROYED")
        T.truthy(Tasking.Queries.GetLease("two") == nil,
            "destroyed facility must invalidate its lease")
        local diagnostics = Tasking.Queries.GetDiagnostics("two")
        T.truthy(diagnostics.counters.reevaluations == 4
            and diagnostics.dirtyQueueLength == 0,
            "task diagnostics should remain bounded and read-only")
    end)

    T.test("u1_work_foundation_unification", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 1000
        local idSeq = 0
        local tickListeners = {}
        local haltedMovements = {}
        local releasedOutputs = {}
        local cancelledInputs = {}
        local releasedTools = {}

        Events = {
            OnTick = {
                Add = function(fn)
                    tickListeners[#tickListeners + 1] = fn
                end,
            },
        }

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
            Events = {
                emit = function() end,
            },
        }

        local function shallowCopy(tbl)
            if type(tbl) ~= "table" then return tbl end
            local out = {}
            for k, v in pairs(tbl) do
                if type(v) == "table" then
                    out[k] = shallowCopy(v)
                else
                    out[k] = v
                end
            end
            return out
        end

        local liveZombie = { id = "body:npc-1" }
        local records = {
            ["npc-1"] = {
                id = "npc-1",
                alive = true,
                x = 10,
                y = 10,
                z = 0,
                runtime = {
                    workApproachWatch = { default = { key = "k" } },
                    workApproachDiagnostic = { phase = "MOVE" },
                },
                affiliation = { communityID = "col-1", factionID = "fac-1", role = "worker" },
                jobs = { Farmer = true, Lumber = true, Fishing = true },
            },
        }

        PNC = {
            Const = {
                ORDER_LUMBER = "lumber",
            },
            Core = {
                Now = function() return clock end,
                GenerateID = function(prefix)
                    idSeq = idSeq + 1
                    return tostring(prefix or "id") .. "_" .. tostring(idSeq)
                end,
                DeepCopy = shallowCopy,
                Log = function() end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            EventTypes = {
                TASK_LEASE_CREATED = "TASK_LEASE_CREATED",
                TASK_LEASE_RELEASED = "TASK_LEASE_RELEASED",
                WORK_ORDER_QUEUED = "WORK_ORDER_QUEUED",
                WORK_ORDER_CANCELLED = "WORK_ORDER_CANCELLED",
                WORK_ORDER_COMPLETED = "WORK_ORDER_COMPLETED",
            },
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                GetLiveZombie = function(id)
                    return tostring(id) == "npc-1" and liveZombie or nil
                end,
                ForEach = function(cb)
                    for _, rec in pairs(records) do cb(rec) end
                end,
            },
            BehaviorCommon = {
                HaltMovement = function(record, body, reason)
                    haltedMovements[#haltedMovements + 1] = {
                        npcId = record and record.id,
                        body = body,
                        reason = reason,
                    }
                    return true
                end,
            },
            WorkOutputService = {
                ReleaseOutputCapacity = function(order)
                    releasedOutputs[#releasedOutputs + 1] = order and order.id
                    return true
                end,
                FlushAbstractDelivery = function() return true, "COMPLETED" end,
                TickLiveDelivery = function() return true, true, "COMPLETED" end,
            },
            WorkInputService = {
                Cancel = function(order)
                    cancelledInputs[#cancelledInputs + 1] = order and order.id
                    return true
                end,
            },
            WorkItemService = {
                OperationHasRequirements = function() return false end,
                Release = function(record, op)
                    releasedTools[#releasedTools + 1] = tostring(record.id) .. ":" .. tostring(op)
                    return true
                end,
            },
            ColonyStorageService = {},
            SettlementRepository = {
                Load = function() end,
                State = { bases = {} },
                GetFacility = function() return nil end,
            },
            PZFarming = {},
            PlantingCatalog = {},
            Farming = { FARMER_JOB = "Farmer", FACILITY_ID = "farm_plot" },
            Fishing = { FISHING_JOB = "Fishing" },
            WorldEffectService = {
                Register = function() end,
                RegisterProvider = function() end,
            },
        }

        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                validate = function(g) return true, nil, g end,
                bounds = function() return { minX = 0, maxX = 1, minY = 0, maxY = 1, minZ = 0 } end,
                containsPoint = function() return true end,
            }
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { register = function() end, unregister = function() end, get = function() return nil end }
        end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = function()
            return {}
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end
        package.preload["PNC/Core/Production/WorkDefinition/PNC_WorkPolicy"] = function()
            return {
                IsEnabled = function() return true end,
                GetPriority = function() return 2 end,
            }
        end
        package.preload["PNC/Production/WorldEffects/PNC_WorldEffectService"] = function()
            return PNC.WorldEffectService
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        PNC.WorkRepository.Import(nil)

        local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
        local Leases = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskLeaseService.lua")
        local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local Runner = T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")

        -- 1. PNC.Tasking.Claims contract
        Claims.Reset()
        local ok1, claim1 = Claims.Acquire("station:workbench:1", "npc-1", {
            leaseId = "lease-1",
            domain = "work",
            ttlMs = 500,
            at = 1000,
        })
        T.equal(ok1, true, "Claims.Acquire succeeds for initial owner")
        T.equal(claim1.leaseId, "lease-1", "claim binds leaseId")

        local okConflict, conflictReason = Claims.Acquire("station:workbench:1", "npc-2", {
            ttlMs = 500,
            at = 1100,
        })
        T.falsy(okConflict, "Claims.Acquire rejects competing owner")
        T.equal(conflictReason, "RESOURCE_CLAIMED", "conflict returns RESOURCE_CLAIMED")

        local okRenew = Claims.Renew("station:workbench:1", "npc-1", 1000, 1200)
        T.equal(okRenew, true, "Claims.Renew extends TTL for matching owner")
        T.equal(Claims.IsClaimed("station:workbench:1", "npc-2", 2199), true,
            "renewed claim remains active before expiry")

        local okTakeover = Claims.Acquire("station:workbench:1", "npc-2", {
            ttlMs = 500,
            at = 2200,
        })
        T.equal(okTakeover, true, "expired claim allows takeover by new owner")
        T.equal(Claims.ReleaseByOwner("npc-2", "cleanup"), 1,
            "ReleaseByOwner clears all owner claims")
        T.equal(Claims.GetDiagnostics().activeCount, 0,
            "diagnostics tracks zero active claims after ReleaseByOwner")

        -- 2. TaskLeaseService.Release + Tasking rollback automatically clear claims
        Claims.Reset()
        local rollbackCalls = 0
        local testDomainProvider = {
            GetCandidates = function()
                return {
                    {
                        taskId = "task:claim:test",
                        npcId = "npc-1",
                        kind = "TEST",
                        sourceDomain = "claim_test",
                        sourceRef = "ref:1",
                        precedence = "NORMAL_WORK",
                        urgency = 0.5,
                        capability = "work.test",
                    },
                }
            end,
            Validate = function() return true end,
            Assign = function(intent)
                local okClaim = Claims.Acquire("resource:alpha", intent.npcId, { ttlMs = 5000, at = 3000 })
                T.equal(okClaim, true, "provider acquires claim during Assign")
                return {
                    claimKeys = { "resource:alpha" },
                    executionMode = "ABSTRACT",
                }
            end,
            Start = function()
                return true
            end,
            RollbackAssignment = function()
                rollbackCalls = rollbackCalls + 1
                return true
            end,
        }
        T.truthy(Tasking.Commands.RegisterProvider("claim_test", testDomainProvider),
            "registers claim_test Tasking provider")

        local okAssign, createdLease = Tasking.Internal.Assign({
            taskId = "task:claim:test",
            npcId = "npc-1",
            kind = "TEST",
            sourceDomain = "claim_test",
            sourceRef = "ref:1",
            precedence = "NORMAL_WORK",
            urgency = 0.5,
            capability = "work.test",
        })
        T.equal(okAssign, true, "Tasking.Internal.Assign creates lease and attaches claimKeys")
        T.equal(#Claims.ListByLease(createdLease.leaseId), 1,
            "claim is indexed under created TaskLease")

        local releasedLease = Leases.Release(createdLease.leaseId, "test_complete")
        T.truthy(releasedLease, "TaskLeaseService.Release succeeds")
        T.equal(Claims.IsClaimed("resource:alpha", nil, 3100), false,
            "TaskLeaseService.Release automatically releases attached claims")

        testDomainProvider.Start = function() return false, "SIMULATED_START_FAILURE" end
        local okFailAssign, failReason = Tasking.Internal.Assign({
            taskId = "task:claim:fail",
            npcId = "npc-1",
            kind = "TEST",
            sourceDomain = "claim_test",
            sourceRef = "ref:2",
            precedence = "NORMAL_WORK",
            urgency = 0.5,
            capability = "work.test",
        })
        T.falsy(okFailAssign, "Assign fails when Start rejects")
        T.equal(failReason, "SIMULATED_START_FAILURE", "Start failure propagates reason")
        T.equal(Claims.IsClaimed("resource:alpha", nil, 3200), false,
            "Assign failure rolls back acquired claims")
        T.truthy(rollbackCalls >= 1, "provider RollbackAssignment invoked")

        -- 3 & 4 & 5. Four-chore WorkService unification & zero standalone polling loops
        local farmingServiceStub = {
            Data = { zones = {} },
            Internal = {},
            HasActionableWork = function() return false end,
        }
        PNC.FarmingService = farmingServiceStub
        PNC.Tasking.Providers.farming = { legacy = true }
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingWorkAdapter.lua")
        T.equal(PNC.Tasking.Providers.farming, nil,
            "FarmingWorkAdapter removes legacy farming Tasking provider when WorkService active")

        PNC.FishingService = {
            Data = { jobs = {}, zones = {} },
            ValidateZone = function() return false end,
        }
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingWorkAdapter.lua")

        local LumberService = T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberService.lua")
        LumberService.Data = { zones = {}, zoneOrder = {}, trees = {}, jobs = {} }
        LumberService.Loaded = true
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberWorkAdapter.lua")

        local tickHooksBeforeCorpse = #tickListeners
        local CorpseService = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")
        T.falsy(CorpseService.TickHookRegistered,
            "CorpseHaulService does not register standalone Events.OnTick when WorkService active")
        T.equal(#tickListeners, tickHooksBeforeCorpse,
            "no Events.OnTick listener added by CorpseHaulService under WorkService")

        T.equal(type(Work.ReconcileHandlers.FARMING), "function",
            "FARMING reconciler registered on WorkService")
        T.equal(type(Work.ReconcileHandlers.FISHING), "function",
            "FISHING reconciler registered on WorkService")
        T.equal(type(Work.ReconcileHandlers.LUMBER), "function",
            "LUMBER reconciler registered on WorkService")
        T.equal(type(Work.ReconcileHandlers.CORPSE_HAUL), "function",
            "CORPSE_HAUL reconciler registered on WorkService")
        T.equal(type(Work.TargetProviders.FARMING), "function",
            "Work.RegisterOperation bound FARMING TargetProvider")
        T.equal(type(Work.TargetProviders.FISHING), "function",
            "Work.RegisterOperation bound FISHING TargetProvider")
        T.equal(type(Work.TargetProviders.LUMBER), "function",
            "Work.RegisterOperation bound LUMBER TargetProvider")

        local originalLumberReconcile = PNC.LumberWorkAdapter.Reconcile
        local lumberReconcileCount = 0
        PNC.LumberWorkAdapter.Reconcile = function()
            lumberReconcileCount = lumberReconcileCount + 1
            return 0
        end
        LumberService.Pump(10000)
        T.equal(lumberReconcileCount, 0,
            "LumberService.Pump skips duplicate LumberWorkAdapter.Reconcile when WorkService owns reconciler")
        PNC.LumberWorkAdapter.Reconcile = originalLumberReconcile

        local corpsePumpCalls = 0
        local originalCorpsePump = CorpseService.Pump
        CorpseService.Pump = function(at)
            corpsePumpCalls = corpsePumpCalls + 1
            return originalCorpsePump(at)
        end
        Work.ReconcileHandlers.CORPSE_HAUL = function(at) return CorpseService.Pump(at) end
        PNC.SettlementRepository.State.bases["base-1"] = { id = "base-1" }
        Work.NextPassAt = 0
        Work.Tick(20000)
        T.equal(corpsePumpCalls, 1,
            "WorkService.Tick drives CORPSE_HAUL reconciler deterministically")
        PNC.SettlementRepository.State.bases["base-1"] = nil

        -- 6. WorkToilRunner.AbortOrder & Live/Abstract parity
        Claims.Reset()
        local origReleaseOutput = PNC.WorkOutputService and PNC.WorkOutputService.ReleaseOutputCapacity
        PNC.WorkOutputService = PNC.WorkOutputService or {}
        PNC.WorkOutputService.ReleaseOutputCapacity = function(order, storage)
            releasedOutputs[#releasedOutputs + 1] = order and order.id
            if type(origReleaseOutput) == "function" then
                return origReleaseOutput(order, storage)
            end
            return true
        end
        PNC.WorkOutputService.FlushAbstractDelivery = function() return true, "COMPLETED" end
        PNC.WorkOutputService.TickLiveDelivery = function() return true, true, "COMPLETED" end

        local abortOrder = {
            id = "order:abort:1",
            operation = "FARMING",
            workerId = "npc-1",
            payload = { input = { staged = true } },
            outputEffect = { kind = "TEST" },
        }
        Claims.Acquire("work_station:plot:1", "order:abort:1", {
            leaseId = "lease:abort:1",
            domain = "work",
            ttlMs = 0,
        })
        local aborted, abortReason = Runner.AbortOrder(abortOrder, {
            leaseId = "lease:abort:1",
            npcId = "npc-1",
        }, "unit_abort")
        T.equal(aborted, true, "WorkToilRunner.AbortOrder returns true")
        T.equal(abortReason, "unit_abort", "AbortOrder returns abort reason")
        T.equal(Claims.IsClaimed("work_station:plot:1"), false,
            "AbortOrder releases order and lease claims")
        T.equal(#releasedOutputs, 1, "AbortOrder releases output capacity")
        T.equal(#cancelledInputs, 1, "AbortOrder cancels staged inputs")
        T.equal(#releasedTools, 1, "AbortOrder releases held tools")
        T.equal(records["npc-1"].runtime.workApproachWatch, nil,
            "AbortOrder clears workApproachWatch")
        T.equal(#haltedMovements, 1, "AbortOrder halts live body movement")

        local liveOrder = {
            id = "order:parity:live",
            operation = "LUMBER",
            workerId = "npc-1",
            executionMode = "LIVE",
            x = 10,
            y = 10,
            z = 0,
            outputEffect = { kind = "TEST" },
        }
        local abstractOrder = {
            id = "order:parity:abstract",
            operation = "LUMBER",
            workerId = "npc-absent",
            executionMode = "ABSTRACT",
            x = 10,
            y = 10,
            z = 0,
            outputEffect = { kind = "TEST" },
        }
        records["npc-absent"] = { id = "npc-absent", alive = true, x = 10, y = 10, z = 0, runtime = {} }
        local parityAdapter = {
            workTarget = function() return "output_ready" end,
        }
        local okLive, resLive = Runner.RunToilStep(liveOrder, { npcId = "npc-1", executionMode = "LIVE" }, parityAdapter)
        local okAbstract, resAbstract = Runner.RunToilStep(abstractOrder, { npcId = "npc-absent", executionMode = "ABSTRACT" }, parityAdapter)
        T.equal(okLive, true, "Live RunToilStep completes cleanly")
        T.equal(okAbstract, true, "Abstract RunToilStep completes cleanly")
        T.equal(liveOrder.phase, Runner.PHASES.COMPLETED, "Live toil reaches COMPLETED")
        T.equal(abstractOrder.phase, Runner.PHASES.COMPLETED, "Abstract toil reaches COMPLETED")
        T.equal(resLive, resAbstract, "Live and Abstract execution return identical completion status")

        -- 7. Static zero isFarmer gate verification
        local farmingServiceSrc = T.read("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingService.lua")
        local farmingProviderSrc = T.read("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
        local farmingAdapterSrc = T.read("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingWorkAdapter.lua")
        T.falsy(farmingServiceSrc:find("isFarmer", 1, true), "PNC_FarmingService has zero isFarmer references")
        T.falsy(farmingProviderSrc:find("isFarmer", 1, true), "PNC_FarmingService_Provider has zero isFarmer references")
        T.falsy(farmingAdapterSrc:find("isFarmer", 1, true), "PNC_FarmingWorkAdapter has zero isFarmer references")
    end)

    T.test("u3_autonomy_copresence", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
        })

        local now = 10000
        local worldHours = 8.0
        local worldEvents = {}

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        Events = {
            OnGameBoot = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            OnTick = { Add = function() end },
        }

        getText = function(key) return key end

        local function makePNCBase()
            local records = {}
            local seq = 0
            return {
                Core = {
                    Now = function() return now end,
                    GenerateID = function(prefix)
                        seq = seq + 1
                        return tostring(prefix or "id") .. "-" .. tostring(seq)
                    end,
                    DeepCopy = function(v)
                        if type(v) ~= "table" then return v end
                        local out = {}
                        for k, val in pairs(v) do
                            if type(val) == "table" then
                                local inner = {}
                                for ik, iv in pairs(val) do inner[ik] = iv end
                                out[k] = inner
                            else
                                out[k] = val
                            end
                        end
                        return out
                    end,
                    LogWarn = function() end,
                    LogInfo = function() end,
                },
                Const = {
                    ORDER_CAMP = "camp",
                    ORDER_ROAM = "roam",
                    ORDER_GUARD = "guard",
                    JOB_AT_CAMP = "AtCamp",
                    CAMP_STOP_DISTANCE = 0.45,
                    GUARD_STOP_DISTANCE = 0.55,
                    GUARD_REACHED_DISTANCE = 0.55,
                    GUARD_ENGAGE_RADIUS = 3,
                    ROAM_REACHED_DISTANCE = 0.8,
                },
                Registry = {
                    Data = records,
                    Get = function(id) return records[tostring(id or "")] end,
                    ForEach = function(visitor)
                        for _, rec in pairs(records) do visitor(rec) end
                    end,
                    GetLiveZombie = function(id)
                        local rec = records[tostring(id or "")]
                        return rec and rec.liveZombie or nil
                    end,
                    MarkDirty = function() end,
                },
            }
        end

        PNC = makePNCBase()
        local AutonomyRegistry = T.load("ProjectHoomans", "common_lua", "PNC/AutonomyAd/Registry.lua")
        T.truthy(AutonomyRegistry and AutonomyRegistry.GetAd("ad.rest_seat"),
            "compiled ad.rest_seat must load from AutonomyAd Registry")
        T.truthy(AutonomyRegistry.GetSituation("situation.camp_chat"),
            "compiled situation.camp_chat must load from AutonomyAd Registry")

        local Scorer = T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_AutonomyScorer.lua")

        -- 1. Scorer curves, traits, moods, distance, hysteresis, cooldowns, zero-alloc Debug OFF, and <= 64 cap.
        local sociablyBored = {
            id = "npc-1",
            alive = true,
            x = 10,
            y = 10,
            needs = { fatigue = 0.4, boredom = 0.5 },
            traits = { Sociable = true },
            moods = { bored = 1.0 },
            runtime = {},
        }
        local reserved = {
            id = "npc-2",
            alive = true,
            x = 10,
            y = 10,
            needs = { fatigue = 0.0, boredom = 0.0 },
            traits = { Reserved = true },
            runtime = {},
        }

        local loungeAd = AutonomyRegistry.GetAd("ad.social_lounge")
        local score1, band1, diag1 = Scorer.ScoreAd(sociablyBored, loungeAd, { x = 10, y = 10 }, now, nil, true)
        T.truthy(score1 ~= nil and score1 > 0.9,
            "sociable bored NPC should score high on ad.social_lounge")
        T.equal(band1, "OPTIONAL", "ad.social_lounge must remain inside OPTIONAL band")
        T.truthy(diag1 and diag1.traitDelta > 0 and diag1.moodDelta > 0,
            "diagnostics must report positive trait and mood deltas")

        local scoreOff, bandOff, diagOff = Scorer.ScoreAd(sociablyBored, loungeAd, { x = 10, y = 10 }, now, nil, false)
        T.truthy(scoreOff ~= nil and diagOff == nil,
            "ScoreAd with includeDiagnostics=false must allocate zero diagnostics")

        local lowScore, lowReason = Scorer.ScoreAd(reserved, loungeAd, { x = 10, y = 10 }, now, nil, false)
        T.equal(lowScore, nil, "reserved zero-boredom NPC below hysteresis.enter must be rejected")
        T.equal(lowReason, "BELOW_HYSTERESIS_ENTER",
            "inactive low score must fail with BELOW_HYSTERESIS_ENTER")

        -- Active hysteresis retains between exit (0.18) and enter (0.35), rejects below exit (0.18).
        local stickyRecord = {
            id = "npc-sticky",
            alive = true,
            x = 0,
            y = 0,
            needs = { boredom = 0.0 }, -- curve value at 0.0 is 0.25 (between exit=0.18 and enter=0.35)
            runtime = {},
        }
        local sActive, bActive = Scorer.ScoreAd(stickyRecord, loungeAd, { x = 0, y = 0 }, now, "ad.social_lounge", false)
        T.truthy(sActive ~= nil and bActive == "OPTIONAL",
            "hysteresis must retain active ad between exit and enter thresholds")
        stickyRecord.traits = { Reserved = true } -- 0.25 - 0.20 + 0.05 = 0.10 < exit(0.18)
        local sExit, rExit = Scorer.ScoreAd(stickyRecord, loungeAd, { x = 0, y = 0 }, now, "ad.social_lounge", false)
        T.equal(sExit, nil, "score below hysteresis.exit must drop active ad")
        T.equal(rExit, "BELOW_HYSTERESIS_EXIT", "expected BELOW_HYSTERESIS_EXIT reason")

        -- Cooldown after RecordFailure
        Scorer.RecordFailure("npc-1", "ad.social_lounge", "test_fail", now, 5000)
        local cdScore, cdReason = Scorer.ScoreAd(sociablyBored, loungeAd, { x = 10, y = 10 }, now + 1000, nil, false)
        T.equal(cdScore, nil, "cooldown must suppress failed ad before expiry")
        T.equal(cdReason, "COOLDOWN_ACTIVE", "expected COOLDOWN_ACTIVE reason")
        local postCdScore = Scorer.ScoreAd(sociablyBored, loungeAd, { x = 10, y = 10 }, now + 5001, nil, false)
        T.truthy(postCdScore ~= nil, "ad must recover once cooldown expires")
        Scorer.Reset()

        -- Cap at 64 evaluations
        local savedAds = AutonomyRegistry.ads
        local manyAds = {}
        local ctxCount = 0
        for i = 1, 80 do
            local id = string.format("ad.cap_%02d", i)
            manyAds[id] = {
                id = id,
                band = "IDLE",
                curve = { { value = 0, score = 0.6 }, { value = 1, score = 0.6 } },
                hysteresis = { enter = 0.2, exit = 0.1, critical = 0.9 },
                maxRange = 20,
            }
        end
        AutonomyRegistry.ads = manyAds
        local scoredMany = Scorer.EvaluateAll(sociablyBored, function()
            ctxCount = ctxCount + 1
            return { x = 10, y = 10 }
        end, now, { includeDiagnostics = false })
        T.equal(ctxCount, 64, "EvaluateAll must cap ad evaluation at 64 ads")
        T.equal(#scoredMany, 64, "EvaluateAll must return at most 64 candidates")
        AutonomyRegistry.ads = savedAds

        -- Promotion hydration
        local promoRecord = { id = "npc-promo", needs = { hunger = 0.85, fatigue = 0.70 }, runtime = {} }
        Scorer.RecordFailure("npc-promo", "ad.rest_seat", "old_fail", now, 60000)
        local hOk, hState = Scorer.HydrateOnPromotion(promoRecord, 4, now + 100)
        T.truthy(hOk and hState and hState.hydrated == true,
            "HydrateOnPromotion must mark record hydrated")
        T.truthy(promoRecord.needs.hunger < 0.85 and promoRecord.needs.fatigue < 0.70,
            "HydrateOnPromotion must apply bounded baseline need relief")
        T.falsy(Scorer.IsInCooldown("npc-promo", "ad.rest_seat", now + 100),
            "HydrateOnPromotion must clear stale cooldowns")

        -- 2. CoPresenceService: SpatialIndex.QueryNPCs + Registry.Data distance-first fallback + SceneAdopters routing
        local submittedSocial = {}
        local SceneAdoptersStub = {
            SubmitSocial = function(spec)
                submittedSocial[#submittedSocial + 1] = spec
                return true, "ACCEPTED", { sceneId = "scene-1" }
            end,
        }
        PNC.ConvoEngine = { Interaction = { SceneAdopters = SceneAdoptersStub } }
        local CoPresence = T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_CoPresenceService.lua")

        -- Build 36 far away peers with alphabetically early IDs + 1 close peer "npc-z-near"
        for i = 1, 36 do
            local fid = string.format("npc-a-far-%02d", i)
            PNC.Registry.Data[fid] = { id = fid, alive = true, x = 500 + i, y = 500, z = 0, runtime = {} }
        end
        PNC.Registry.Data["npc-hero"] = {
            id = "npc-hero", alive = true, x = 10, y = 10, z = 0,
            orderSpec = { kind = "camp" },
            runtime = {},
        }
        PNC.Registry.Data["npc-z-near"] = {
            id = "npc-z-near", alive = true, x = 12, y = 11, z = 0,
            runtime = {},
        }

        local cpOk, cpReason = CoPresence.TryTriggerForNPC(PNC.Registry.Data["npc-hero"], now, {
            adId = "ad.roam_patrol",
            submitSocial = SceneAdoptersStub.SubmitSocial,
        })
        T.truthy(cpOk == true and cpReason == "SUBMITTED",
            "Registry.Data fallback must find nearby peer regardless of alphabetical sort")
        T.equal(#submittedSocial, 1, "CoPresence must submit once into SceneAdopters")
        T.equal(submittedSocial[1].situationId, "situation.camp_chat",
            "roam/camp context must pick situation.camp_chat")
        T.equal(submittedSocial[1].roles["npc-hero"], "initiator", "role binding must assign initiator")
        T.equal(submittedSocial[1].roles["npc-z-near"], "responder", "role binding must assign responder")

        -- Cooldown check
        local cpCdOk, cpCdReason = CoPresence.TryTriggerForNPC(PNC.Registry.Data["npc-hero"], now + 1000, {
            adId = "ad.roam_patrol",
        })
        T.falsy(cpCdOk, "CoPresence situation must respect cooldown")
        T.equal(cpCdReason, "SITUATION_COOLDOWN", "expected SITUATION_COOLDOWN")

        -- SpatialIndex.QueryNPCs path
        CoPresence.Reset()
        local queryCalls = 0
        PNC.SpatialIndex = {
            QueryNPCs = function(x, y, radius)
                queryCalls = queryCalls + 1
                return {
                    PNC.Registry.Data["npc-hero"],
                    { id = "npc-spatial-1", alive = true, x = x + 1, y = y, z = 0, runtime = {} },
                    { id = "npc-spatial-2", alive = true, x = x, y = y + 2, z = 0, runtime = {} },
                }
            end,
        }
        local spOk = CoPresence.TryTriggerForNPC(PNC.Registry.Data["npc-hero"], now + 100000, {
            situationId = "situation.lounge_hangout",
            submitSocial = SceneAdoptersStub.SubmitSocial,
        })
        T.truthy(spOk and queryCalls == 1,
            "CoPresenceService must query PNC.SpatialIndex.QueryNPCs when available")
        T.equal(submittedSocial[2].convoFamilyId, "agree",
            "lounge hangout situation must use compiled convoFamilyId agree")
        PNC.SpatialIndex = nil

        -- 3. Tasking + 8-band precedence wall + Claims + zero read-only seat reservation leaks
        PNC.Registry.Data = {}
        local npc = {
            id = "npc-task-1",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            orderSpec = { kind = "colony_home" },
            needs = { fatigue = 0.85, boredom = 0.90 },
            traits = { Sociable = true, Lazy = true },
            moods = { bored = 1.0, tired = 1.0 },
            runtime = {},
        }
        PNC.Registry.Data[npc.id] = npc
        PNC.Registry.Get = function(id) return PNC.Registry.Data[tostring(id or "")] end
        PNC.Registry.ForEach = function(visitor)
            for _, r in pairs(PNC.Registry.Data) do visitor(r) end
        end
        PNC.CompanionCommands = { IsCompanion = function() return true end }
        PNC.HomeDutyService = {
            GetBase = function() return { id = "base-1" } end,
            IsAtHome = function(rec)
                return rec and rec.orderSpec and rec.orderSpec.kind == "colony_home"
            end,
        }

        local reservations = {}
        local acquireCalls = 0
        local startFacilityCalls = 0
        local stopFacilityCalls = 0
        PNC.BaseZoneActivityService = {
            PreviewLiving = function(_, base)
                return {
                    camp = false,
                    baseId = base.id,
                    facilityId = "base_zone:" .. tostring(base.id),
                    roomType = "living_room",
                    resourceKey = "chair-1",
                    x = 11, y = 11, z = 0,
                }
            end,
            AcquireLiving = function(_, base)
                acquireCalls = acquireCalls + 1
                local resId = "res-" .. tostring(acquireCalls)
                reservations[resId] = true
                return {
                    ok = true,
                    facility = { id = "base_zone:" .. tostring(base.id), baseId = base.id },
                    facilityId = "base_zone:" .. tostring(base.id),
                    resourceKey = "chair-1",
                    resourceKind = "seating_surface",
                    reservationId = resId,
                    target = { x = 11, y = 11, z = 0 },
                }
            end,
        }
        PNC.FacilityService = {
            ListByCapability = function() return {} end,
            AcquireActivity = function() return { ok = false } end,
        }
        PNC.FacilityReservations = {
            ByID = reservations,
            Release = function(id) reservations[id] = nil; return true end,
        }
        PNC.FacilityJobs = {
            Start = function(rec, facility, cap, opts)
                startFacilityCalls = startFacilityCalls + 1
                rec.runtime.facilityActivity = {
                    facilityId = facility.id,
                    capability = cap,
                    automatic = true,
                    phase = "SITTING",
                    reservationId = opts.acquired and opts.acquired.reservationId,
                }
                return true
            end,
            TickRecord = function() return true end,
            Stop = function(rec)
                stopFacilityCalls = stopFacilityCalls + 1
                rec.runtime.facilityActivity = nil
                return true
            end,
        }

        package.preload["PNC/Tasking/PNC_WorkTaskProvider"] = function() return {} end
        package.preload["PNC/Tasking/PNC_CorpseHaulService"] = function() return {} end
        package.preload["PNC/Tasking/PNC_TaskRequestService"] = function() return {} end
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskPriority.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskLeaseService.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskProviders.lua")

        T.equal(PNC.LivingRoomService, nil, "legacy PNC.LivingRoomService must be retired")
        T.equal(PNC.AmbientFacilityService, nil, "legacy PNC.AmbientFacilityService must be retired")
        T.equal(PNC.RoamingSeat, nil, "legacy PNC.RoamingSeat must be retired")
        T.equal(PNC.RoamAmbient, nil, "legacy PNC.RoamAmbient must be retired")
        T.truthy(PNC.AutonomyExecutors and PNC.AutonomyExecutors.FacilitySeat
            and PNC.AutonomyExecutors.RoamingSeat and PNC.AutonomyExecutors.RoamAmbient,
            "AutonomyTaskProvider must fold FacilitySeat, RoamingSeat, RoamAmbient under PNC.AutonomyExecutors")

        T.truthy(PNC.Tasking.WATCHDOG_DOMAINS.autonomy == true,
            "autonomy must be registered in WATCHDOG_DOMAINS")
        T.equal(PNC.Tasking.Events.Types.AMBIENT_OPPORTUNITY, "AMBIENT_OPPORTUNITY",
            "AMBIENT_OPPORTUNITY task event type must be registered")

        -- Read-only GetCandidates MUST NOT reserve any seats!
        local cands = PNC.AutonomyTaskProvider.GetCandidates(npc.id, { at = now })
        T.truthy(#cands >= 1, "eligible home companion must receive autonomy candidates")
        T.equal(acquireCalls, 0,
            "GetCandidates must be read-only and never allocate FacilityReservations")

        -- Add a NORMAL_WORK competitor and verify 8-band precedence wall blocks OPTIONAL/IDLE autonomy!
        local mockWorkState = { assigned = false, cancelled = false }
        PNC.Tasking.Commands.RegisterProvider("mock_work", {
            GetCandidates = function(npcId)
                if not mockWorkState.available then return {} end
                return { {
                    taskId = "mock:work:1",
                    npcId = npcId,
                    kind = "CONSTRUCT",
                    operation = "CONSTRUCT",
                    sourceDomain = "mock_work",
                    sourceRef = "work-1",
                    precedence = "NORMAL_WORK",
                    capability = "work.construction",
                    urgency = 0.05, -- even very low intra-band urgency!
                } }
            end,
            Validate = function() return mockWorkState.available == true end,
            Assign = function() mockWorkState.assigned = true; return { claimKeys = nil } end,
            Start = function() return true end,
            CanContinue = function() return mockWorkState.available == true end,
            Tick = function() return true end,
            Cancel = function() mockWorkState.assigned = false; mockWorkState.cancelled = true; return true end,
            Complete = function() mockWorkState.assigned = false; return true end,
        })

        -- Evaluate when no work exists -> autonomy wins & acquires Claim + Seat reservation!
        mockWorkState.available = false
        local evalOk, lease = PNC.Tasking.Commands.Reevaluate(npc.id, "autonomy_idle")
        T.truthy(evalOk and lease and lease.sourceDomain == "autonomy",
            "autonomy must acquire lease when higher bands have no tasks")
        T.equal(acquireCalls, 1, "Assign must acquire facility seat exactly once")
        T.truthy(npc.runtime.taskLeaseId == lease.leaseId
            and npc.runtime.facilityActivity
            and npc.runtime.facilityActivity.taskLeaseId == lease.leaseId,
            "Provider.Start must stamp taskLeaseId onto runtime and facilityActivity")
        local leaseClaims = PNC.Tasking.Claims.ListByLease(lease.leaseId)
        T.equal(#leaseClaims, 1, "autonomy lease must hold unified Tasking.Claims entry")

        -- Query BuildBrain attaches activeBand, claims, autonomyDiagnostics
        local brain = PNC.Tasking.Queries.BuildBrain(npc.id)
        T.equal(brain.activeBand, "OPTIONAL", "BuildBrain must report active OPTIONAL band")
        T.equal(#brain.leaseClaims, 1, "BuildBrain must expose leaseClaims")
        T.truthy(brain.autonomyDiagnostics and #brain.autonomyDiagnostics.candidates >= 1,
            "BuildBrain must expose autonomyDiagnostics candidates")
        -- Verify GetDiagnostics didn't leak reservations either!
        T.equal(acquireCalls, 1, "GetDiagnostics must be read-only without calling AcquireSeat")

        -- Now introduce NORMAL_WORK with urgency=0.05 -> must preempt OPTIONAL autonomy!
        mockWorkState.available = true
        local preOk, workLease = PNC.Tasking.Commands.Reevaluate(npc.id, "work_arrived")
        T.truthy(preOk and workLease and workLease.sourceDomain == "mock_work",
            "NORMAL_WORK (urgency 0.05) must strictly preempt OPTIONAL autonomy")
        T.equal(stopFacilityCalls, 1, "preempted autonomy must stop underlying facility seat")
        T.equal(#PNC.Tasking.Claims.ListByLease(lease.leaseId), 0,
            "preempted autonomy lease must release Tasking.Claims")
        T.equal(npc.runtime.autonomyAdId, nil, "preemption must clear autonomyAdId")

        -- And high-scoring OPTIONAL autonomy cannot preempt active NORMAL_WORK
        local reEvalOk, afterLease = PNC.Tasking.Commands.Reevaluate(npc.id, "autonomy_check")
        T.truthy(reEvalOk and afterLease and afterLease.sourceDomain == "mock_work",
            "OPTIONAL autonomy must never preempt NORMAL_WORK")
        PNC.Tasking.Commands.CancelLease(workLease.leaseId, "test_done")
        mockWorkState.available = false

        -- 4. Test roam_ambient ticket ownership without self-preemption + Behavior Ownership guard!
        local roamNpc = {
            id = "npc-roam-ambient",
            alive = true,
            x = 20,
            y = 20,
            z = 0,
            orderSpec = { kind = "roam" },
            needs = { boredom = 0.8 },
            runtime = {
                roaming = { phase = "idle", idleSince = now - 5000 },
            },
        }
        PNC.Registry.Data[roamNpc.id] = roamNpc
        PNC.AnimationScenes = {
            Request = function(rec, _, sceneId)
                rec.runtime.animationScene = { id = sceneId }
                return true
            end,
            Start = function(rec, sceneId)
                rec.runtime.animationScene = { id = sceneId }
                return true
            end,
            Interrupt = function(rec) rec.runtime.animationScene = nil end,
            ClearScene = function(rec) rec.runtime.animationScene = nil end,
        }
        local roamExec = PNC.AutonomyExecutors.RoamAmbient
        roamExec.GetWorldAgeHours = function() return 8.0 end
        roamExec.LiveEligible = function(rec) return rec ~= nil and rec.alive ~= false end

        local roamEvalOk, roamLease = PNC.Tasking.Commands.Reevaluate(roamNpc.id, "roam_idle")
        T.truthy(roamEvalOk and roamLease and roamLease.sourceDomain == "autonomy",
            "roam companion must run ambient action via autonomy provider")
        T.truthy(roamNpc.runtime.roamAmbient
            and roamNpc.runtime.roamAmbient.taskLeaseId == roamLease.leaseId,
            "roamAmbient state must record active taskLeaseId")
        T.truthy(PNC.AutonomyTaskProvider.Tick(roamLease) == true,
            "Provider.Tick must step roamAmbient without self-preemption on taskLeaseId")

        PNC.BehaviorSystem = PNC.BehaviorSystem or { Internal = { TickOwnership = {} } }
        PNC.BehaviorSystem.Internal = PNC.BehaviorSystem.Internal or {}
        PNC.BehaviorSystem.Internal.TickOwnership = PNC.BehaviorSystem.Internal.TickOwnership or {}
        PNC.BehaviorSystem.Internal.TickOwnership.choreographyOwnsBehavior = function()
            return false
        end
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua")
        local directTicks = 0
        local origRoamTick = roamExec.Tick
        roamExec.Tick = function(...)
            directTicks = directTicks + 1
            return origRoamTick(...)
        end
        local tickRun = PNC.BehaviorSystem.Internal.TickOwnership.Run
        T.truthy(tickRun(roamNpc, nil, now),
            "TickOwnership.Run must return true while active autonomy lease holds roamAmbient")
        T.equal(directTicks, 0,
            "TickOwnership.Run must not double-tick roamAmbient owned by active autonomy lease")
        -- Now simulate released lease while orphan state still lingers
        roamNpc.runtime.roamAmbient.taskLeaseId = "dead-lease-999"
        tickRun(roamNpc, nil, now)
        T.equal(roamNpc.runtime.roamAmbient, nil,
            "TickOwnership.Run must stop orphaned roamAmbient whose taskLeaseId was released")
        roamExec.Tick = origRoamTick
        PNC.Tasking.Commands.CancelLease(roamLease.leaseId, "test_roam_done")

        -- 5. Behavior callers route solely through AMBIENT_OPPORTUNITY & Server_SubsystemPumps has zero LivingRoomService fallback
        local emittedAmbientEvents = 0
        local unsub = PNC.Tasking.Events.Subscribe("AMBIENT_OPPORTUNITY", function()
            emittedAmbientEvents = emittedAmbientEvents + 1
        end)
        PNC.Core.Distance = function(x1, y1, x2, y2)
            local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return math.sqrt(dx * dx + dy * dy)
        end
        PNC.BehaviorCommon = {
            ClearCombatTarget = function() end,
            HaltMovement = function() end,
            MoveRecord = function() end,
        }
        PNC.BehaviorRoaming = {
            Internal = {
                AreaMovement = {
                    Core = PNC.Core,
                    Const = PNC.Const,
                    Common = PNC.BehaviorCommon,
                    ChooseAreaGoal = function() end,
                    SyncAreaBounds = function() end,
                    AreaStateChanged = function() return false end,
                    HasActivePassage = function() return false end,
                    BeginAreaPause = function() return false end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Roaming_AreaMovement.lua")
        local roamBehaviorState = { phase = "idle", waitUntil = now + 5000, goalX = 20, goalY = 20, goalZ = 0 }
        PNC.BehaviorRoaming.Internal.AreaMovement.Run(
            { id = "npc-br", alive = true, runtime = {} },
            nil,
            { kind = "roam" },
            roamBehaviorState,
            now
        )
        T.equal(emittedAmbientEvents, 1,
            "AreaMovement must emit AMBIENT_OPPORTUNITY instead of polling RoamAmbient/RoamingSeat when autonomy active")
        if unsub then PNC.Tasking.Events.Unsubscribe(unsub) end

        local serverPumpSrc = T.read("ProjectHoomans", "server", "PNC/Server/Server/PNC_Server_SubsystemPumps.lua")
        T.falsy(serverPumpSrc:find("LivingRoomService", 1, true),
            "Server_SubsystemPumps must not contain retired LivingRoomService fallback")

        -- 6. Colonist Debug UI rows + ColonistWindow debug tab taskBrainNpcID request
        local DebugRows = T.load("ProjectHoomans", "client", "PNC/UI/Colonist/PNC_ColonistDebugRows.lua")
        local noBrainRows = DebugRows.Build({ id = "npc-1", role = "colonist", needs = {}, runtime = {} }, {}, {})
        for i = 1, #noBrainRows do
            T.falsy(tostring(noBrainRows[i].key or ""):find("^debug_ai_"),
                "ColonistDebugRows must emit zero AI debug rows when person.taskBrain is absent")
        end

        local withBrainRows = DebugRows.Build({
            id = "npc-1",
            role = "colonist",
            needs = {},
            runtime = {},
            taskBrain = brain,
        }, {}, {})
        local seenKeys = {}
        for i = 1, #withBrainRows do
            seenKeys[withBrainRows[i].key] = withBrainRows[i]
        end
        T.truthy(seenKeys.debug_ai_band, "ColonistDebugRows must render active AI band row")
        T.contains(seenKeys.debug_ai_band.detail, "OPTIONAL",
            "AI band row must include OPTIONAL band")
        T.truthy(seenKeys.debug_ai_claims, "ColonistDebugRows must render Tasking Claims row")
        T.truthy(seenKeys.debug_ai_autonomy_cand_1, "ColonistDebugRows must render top Autonomy candidate row")

        local windowSrc = T.read("ProjectHoomans", "client", "PNC/UI/Colonist/PNC_ColonistWindow.lua")
        T.contains(windowSrc, 'self.tab == "task" or self.tab == "debug"',
            "ColonistWindow must request taskBrainNpcID on debug tab without enabling Debug-OFF polling")
    end)

    T.test("u4_reactivity_secondary", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        local now = 50000
        Events = {
            OnGameBoot = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            OnTick = { Add = function() end },
            OnWorldSound = { Add = function() end },
        }
        getText = function(key) return key end

        -- Load Core capability kernel + PsychopatzShockingEventBus
        require "PsychopatzCore/Composition/PC_SharedComposition"
        local okCap, capFacade = PsychopatzCore.Require("core.shocking_events", "u4_smoke")
        local ShockBus = (okCap and type(capFacade) == "table" and capFacade)
            or PsychopatzCore.ShockingEventBus
        T.truthy(ShockBus and type(ShockBus.Emit) == "function",
            "Core PsychopatzShockingEventBus capability must load cleanly")
        ShockBus.Reset()

        local seq = 0
        local records = {}
        local haltedCalls = 0
        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    seq = seq + 1
                    return tostring(prefix or "id") .. "-" .. tostring(seq)
                end,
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
                LogWarn = function() end,
                LogInfo = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                DOMAIN_DELTA_PROTOCOL = 1,
                ORDER_CAMP = "camp",
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ORDER_FOLLOW = "follow",
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
                BODY_SHELL_OUTFIT = "PNC_Carrier",
                BODY_SHELL_CARRIER_VERSION = 1,
            },
            Registry = {
                Data = records,
                Get = function(id) return records[tostring(id or "")] end,
                GetLiveZombie = function(id)
                    local rec = records[tostring(id or "")]
                    return rec and rec.liveZombie or nil
                end,
            },
            BehaviorCommon = {
                HaltMovement = function() haltedCalls = haltedCalls + 1 end,
            },
            IndividualNeeds = { Queries = {} },
        }

        -- Load compiled U2 registries directly from common layer
        local ReactionRegistry = T.load("ProjectHoomans", "common_lua", "PNC/ReactionPolicy/Registry.lua")
        local ScenarioRegistry = T.load("ProjectHoomans", "common_lua", "PNC/WorkScenario/Registry.lua")
        T.truthy(ReactionRegistry.GetProfile("profile.colonist_default"),
            "compiled profile.colonist_default must exist")
        T.truthy(ReactionRegistry.GetReaction("reaction.explosion_flee"),
            "compiled reaction.explosion_flee must exist")
        T.truthy(ScenarioRegistry.GetScenario("scenario.evening_lounge"),
            "compiled scenario.evening_lounge must exist")

        -- Load U4 modules
        local PerceptionSvc = T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_PerceptionService.lua")
        local Secondary = T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_SecondaryChannel.lua")
        local Catalog = T.load("ProjectHoomans", "client", "PNC/Audio/PNC_NPCVoiceCatalog.lua")

        -- Minimal PsychopatzCore.RuntimeRole for server modules
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local Agitation = T.load("ProjectHoomans", "server", "PNC/Agitation/PNC_AgitationService.lua")
        local Evaluator = T.load("ProjectHoomans", "server", "PNC/Tasking/Reactions/PNC_ReactionPolicyEvaluator.lua")
        local ScenarioScheduler = T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_ScenarioScheduler.lua")

        package.preload["PNC/Tasking/PNC_WorkTaskProvider"] = function() return {} end
        package.preload["PNC/Tasking/PNC_CorpseHaulService"] = function() return {} end
        package.preload["PNC/Tasking/PNC_TaskRequestService"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskPriority.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskLeaseService.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        local ReactionProvider = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Reactions/PNC_ShockingReactionTaskProvider.lua")

        -- =========================================================================
        -- 1. PerceptionService: cadence, azimuth cone pre-filter, budgeted LOS queue, ClueMemory, WorldSound
        -- =========================================================================
        PerceptionSvc.Reset()
        local observer = {
            id = "npc-obs",
            alive = true,
            x = 100,
            y = 100,
            z = 0,
            orderSpec = { kind = "guard" }, -- selects profile.guard_alert
            runtime = { facingDirX = 1, facingDirY = 0 },
        }
        records[observer.id] = observer

        local guardProfile = PerceptionSvc.GetProfile(observer)
        T.equal(guardProfile.id, "profile.guard_alert", "guard order must select guard_alert profile")
        T.equal(PerceptionSvc.GetCadenceMs(observer, guardProfile, now), 1000, "idle cadence should be 1000ms")
        observer.runtime.combatTarget = { id = "z1" }
        T.equal(PerceptionSvc.GetCadenceMs(observer, guardProfile, now), 100, "combat cadence should be 100ms")
        observer.runtime.combatTarget = nil

        T.truthy(PerceptionSvc.ShouldScan(observer, now, guardProfile), "first scan should run")
        T.falsy(PerceptionSvc.ShouldScan(observer, now + 500, guardProfile), "scan should respect idle cadence")
        T.truthy(PerceptionSvc.ShouldScan(observer, now + 1000, guardProfile), "scan should unlock after cadence")

        -- Azimuth cone pre-filter: target behind (+x facing, target at -x) at distance 10m -> rejected
        local frontOk = PerceptionSvc.CheckVisionCone(observer, 110, 100, 0, guardProfile)
        local backOk = PerceptionSvc.CheckVisionCone(observer, 90, 100, 0, guardProfile)
        local peripheralOk = PerceptionSvc.CheckVisionCone(observer, 98.5, 100, 0, guardProfile) -- dist 1.5m <= 2.5m
        T.truthy(frontOk, "target directly in front inside visionRange must pass cone")
        T.falsy(backOk, "distant target behind facing azimuth must fail cone pre-filter")
        T.truthy(peripheralOk, "close-proximity target inside 2.5m passes peripheral exemption")

        -- Budgeted LOS queue (max 8 per tick) + blocked LOS never leaks target into ClueMemory
        local losCalls = 0
        local clearSet = { ["t-1"] = true, ["t-2"] = true }
        PNC.Perception = {
            CanSeeWorldObject = function(_, obj)
                losCalls = losCalls + 1
                if clearSet[obj.id] then return true, "clear" end
                return false, "blocked"
            end,
        }
        for i = 1, 12 do
            local tid = "t-" .. tostring(i)
            PerceptionSvc.QueueLOSCheck(observer, {
                id = tid,
                getX = function() return 105 + i end,
                getY = function() return 100 end,
                getZ = function() return 0 end,
            }, tid, nil, { at = now })
        end
        local ran1 = PerceptionSvc.PumpLOSQueue(now, 8)
        T.equal(ran1, 8, "first PumpLOSQueue tick must enforce budget=8")
        T.equal(losCalls, 8, "first tick executed 8 LOS checks")
        local ran2 = PerceptionSvc.PumpLOSQueue(now + 100, 8)
        T.equal(ran2, 4, "second tick processes remaining 4 queued LOS checks")
        T.truthy(PerceptionSvc.GetMostRecentClue(observer, "visual_lkp", now),
            "clear LOS must record visual_lkp clue")
        local clues = PerceptionSvc.GetClues(observer, now)
        T.equal(#clues, 2, "only clear LOS targets record visual_lkp clues; blocked LOS never wall-hacks")

        -- ClueMemory bounded eviction (maxClues=8 on guard_alert) and TTL expiration
        for i = 1, 12 do
            PerceptionSvc.RecordClue(observer, {
                key = "clue-" .. tostring(i),
                kind = "sound",
                x = 100 + i,
                y = 100,
                z = 0,
            }, now + i)
        end
        T.equal(#PerceptionSvc.GetClues(observer, now + 20), 8,
            "ClueMemory must evict oldest entries beyond profile.maxClues")
        T.equal(#PerceptionSvc.GetClues(observer, now + 50000), 0,
            "ClueMemory must prune expired clues after clueMemoryTtlMs")

        -- OnWorldSound -> records sound clue + emits ShockingEventBus event
        ShockBus.Reset()
        ReactionProvider.Reset()
        local heardCount = PerceptionSvc.OnWorldSound(105, 100, 0, 50, 80, "player-gun")
        T.equal(heardCount, 1, "OnWorldSound must notify nearby listener")
        T.truthy(PerceptionSvc.GetMostRecentClue(observer, "sound", now),
            "OnWorldSound must record sound clue into listener ClueMemory")

        -- =========================================================================
        -- 2. ShockingReactionTaskProvider + ReactionPolicyEvaluator + 5 Intents + Claims
        -- =========================================================================
        -- Since ShockBus subscribed ReactionProvider on load, OnWorldSound above emitted shock.gunfire!
        local cands = ReactionProvider.GetCandidates(observer.id, { at = now })
        T.equal(#cands, 1, "shock.gunfire from OnWorldSound must offer reaction candidate")
        T.equal(cands[1].kind, "StopAndAssess", "gunfire maps to StopAndAssess")
        T.equal(cands[1].precedence, "HARD_EMERGENCY", "reaction uses compiled HARD_EMERGENCY band")

        local okGun, leaseGun = PNC.Tasking.Commands.Reevaluate(observer.id, "shock_gunfire")
        T.truthy(okGun and leaseGun and leaseGun.sourceDomain == "reaction",
            "Tasking must assign HARD_EMERGENCY reaction lease")
        T.equal(#PNC.Tasking.Claims.ListByLease(leaseGun.leaseId), 1,
            "reaction lease must hold unified Tasking.Claims entry")
        T.truthy(observer.runtime.secondaryChannel and observer.runtime.secondaryChannel.lastBarkId == "bark.alert_hey",
            "reaction start must request bark.alert_hey on secondary channel")

        -- Test remaining 4 non-lethal intents + Tick + cleanup
        PNC.Tasking.Commands.CancelLease(leaseGun.leaseId, "test_next")
        T.equal(#PNC.Tasking.Claims.ListByLease(leaseGun.leaseId), 0,
            "CancelLease must release reaction claim cleanly")

        -- weapon_aimed -> BackAway
        ShockBus.Emit({ eventType = "shock.weapon_aimed", x = 104, y = 100, z = 0, radius = 15, severity = 82, at = now + 2000 })
        local _, leaseBack = PNC.Tasking.Commands.Reevaluate(observer.id, "shock_aim")
        T.equal(leaseBack.kind, "BackAway", "shock.weapon_aimed must trigger BackAway")
        ReactionProvider.Tick(leaseBack)
        T.truthy(observer.runtime.reactionMoveTarget and observer.runtime.reactionMoveTarget.reason == "reaction_back_away",
            "BackAway tick moves NPC away from source")
        PNC.Tasking.Commands.CancelLease(leaseBack.leaseId, "test_next")

        -- explosion -> SmartFlee
        ShockBus.Emit({ eventType = "shock.explosion", x = 103, y = 100, z = 0, radius = 25, severity = 95, at = now + 4000 })
        local _, leaseFlee = PNC.Tasking.Commands.Reevaluate(observer.id, "shock_exp")
        T.equal(leaseFlee.kind, "SmartFlee", "shock.explosion must trigger SmartFlee")
        ReactionProvider.Tick(leaseFlee)
        T.truthy(observer.runtime.reactionMoveTarget and observer.runtime.reactionMoveTarget.reason == "reaction_smart_flee",
            "SmartFlee tick moves NPC away 18m")
        PNC.Tasking.Commands.CancelLease(leaseFlee.leaseId, "test_next")

        -- suspicious_sound -> Investigate ClueMemory LKP
        PerceptionSvc.RecordClue(observer, { key = "lkp:noise", kind = "sound", x = 112, y = 106, z = 0 }, now + 5900)
        ShockBus.Emit({ eventType = "shock.suspicious_sound", x = 112, y = 106, z = 0, radius = 20, severity = 60, at = now + 6000 })
        local _, leaseInv = PNC.Tasking.Commands.Reevaluate(observer.id, "shock_sound")
        T.equal(leaseInv.kind, "Investigate", "shock.suspicious_sound must trigger Investigate")
        ReactionProvider.Tick(leaseInv)
        T.truthy(observer.runtime.reactionMoveTarget and observer.runtime.reactionMoveTarget.x == 112,
            "Investigate must move toward ClueMemory last-known position")
        PNC.Tasking.Commands.CancelLease(leaseInv.leaseId, "test_next")

        -- ally_assaulted (friend) -> WarnGroup alerts nearby same-faction allies
        observer.factionID = "fac-1"
        local ally = { id = "npc-ally", alive = true, x = 103, y = 102, z = 0, factionID = "fac-1", runtime = {} }
        records[ally.id] = ally
        ShockBus.Emit({ eventType = "shock.ally_assaulted", x = 102, y = 100, z = 0, radius = 15, severity = 90, sourceId = ally.id, at = now + 8000 })
        local _, leaseWarn = PNC.Tasking.Commands.Reevaluate(observer.id, "shock_ally")
        T.equal(leaseWarn.kind, "WarnGroup", "shock.ally_assaulted with friend tier triggers WarnGroup")
        ReactionProvider.Tick(leaseWarn)
        T.truthy(ally.runtime.secondaryChannel and ally.runtime.secondaryChannel.alertLevel == "wary",
            "WarnGroup must raise nearby ally alert level to wary")
        T.truthy(PerceptionSvc.GetMostRecentClue(ally, "hearsay_warning", now + 8000),
            "WarnGroup must share hearsay_warning clue to nearby ally")
        PNC.Tasking.Commands.CancelLease(leaseWarn.leaseId, "test_next")

        -- =========================================================================
        -- 3. AgitationService: sparse lazy decay, cooldown, stage escalation, defuse
        -- =========================================================================
        Agitation.Reset()
        T.equal(Agitation.GetActiveCount(), 0, "sparse agitation store starts empty")
        -- Register an unrelated work lease to verify agitation/secondary never cancels tasks!
        local fakeWorkLease = { leaseId = "work-lease-keep", npcId = ally.id, taskId = "work:keep", precedence = "NORMAL_WORK" }
        PNC.TaskLeaseService.ForNPC = function(id) return id == ally.id and fakeWorkLease or nil end

        local agOk, agStage = Agitation.ApplyTrigger(ally, "weapon_draw", "player-1", now)
        T.truthy(agOk and agStage == "wary", "weapon_draw (+28) escalates stage to wary")
        local cdOk, cdReason = Agitation.ApplyTrigger(ally, "weapon_draw", "player-1", now + 200)
        T.falsy(cdOk, "agitation trigger respects rule cooldownMs")
        T.equal(cdReason, "AGITATION_COOLDOWN", "expected AGITATION_COOLDOWN reason")
        Agitation.ApplyTrigger(ally, "antagonize", "player-1", now + 1500)
        Agitation.ApplyTrigger(ally, "weapon_draw", "player-1", now + 2500) -- 28+22+28 = 78 -> tense
        local _, tenseStage = Agitation.ApplyTrigger(ally, "antagonize", "player-1", now + 3500, { emitShock = true })
        T.equal(tenseStage, "hostile", "repeated provocation crosses hostile threshold (>=85)")
        T.truthy(PNC.TaskLeaseService.ForNPC(ally.id) == fakeWorkLease,
            "SecondaryChannel & Agitation must NEVER cancel active TaskLeaseService lease")

        local defOk, defStage = Agitation.ApplyTrigger(ally, "defuse", "player-1", now + 4500)
        T.truthy(defOk and defStage == "tense", "defuse (-20) de-escalates hostile -> tense")

        -- Lazy time decay frees sparse storage cleanly without per-tick loops
        local decayedState = Agitation.GetState(ally.id, now + 4500 + 200000)
        T.equal(decayedState.score, 0, "lazy decay reaches 0 after elapsed idle seconds")
        T.equal(Agitation.GetActiveCount(), 0, "decayed NPC pruned automatically from sparse AgitationService")
        PNC.TaskLeaseService.ForNPC = function() return nil end

        -- =========================================================================
        -- 4. ScenarioScheduler: time-of-day scenario chaining & intra-band boost
        -- =========================================================================
        local colonist = { id = "npc-col", alive = true, x = 50, y = 50, z = 0, tags = { "colony" }, runtime = {} }
        local sMorning = ScenarioScheduler.GetActiveScenario(colonist, 8.0)
        local sAfternoon = ScenarioScheduler.GetActiveScenario(colonist, 14.0)
        local sEvening = ScenarioScheduler.GetActiveScenario(colonist, 19.0)
        T.equal(sMorning.id, "scenario.morning_chores", "8:00 selects morning_chores")
        T.equal(sAfternoon.id, "scenario.afternoon_work", "14:00 chains to afternoon_work")
        T.equal(sEvening.id, "scenario.evening_lounge", "19:00 chains to evening_lounge")
        local boost = ScenarioScheduler.GetScenarioBoostForAd(colonist, "ad.social_lounge", 19.0)
        T.truthy(boost > 0, "evening_lounge provides intra-band boost to ad.social_lounge")

        -- =========================================================================
        -- 5. SecondaryChannel: coincident gaze guard, exhaustion decay, delta replication, recycle cleanup
        -- =========================================================================
        local gazeCalls = 0
        local animVars = {}
        local fakeBody = {
            getX = function() return 100.0 end,
            getY = function() return 100.0 end,
            faceLocationF = function() gazeCalls = gazeCalls + 1 end,
            setVariable = function(_, k, v) animVars[k] = v end,
        }

        local cOk, cReason = Secondary.ApplyGazeToBody(fakeBody, 100.01, 100.0)
        T.falsy(cOk, "coincident gaze target must be rejected before calling faceLocationF")
        T.equal(cReason, "COINCIDENT_TARGET", "expected COINCIDENT_TARGET reason")
        T.equal(gazeCalls, 0, "faceLocationF must NOT be called for coincident target")

        local okGaze = Secondary.ApplyGazeToBody(fakeBody, 104.0, 103.0)
        T.truthy(okGaze and gazeCalls == 1, "non-coincident target invokes faceLocationF")

        -- Bark speech priority gating + multiplicative line-exhaustion decay
        local barkRec = { id = "npc-bark", alive = true, runtime = {} }
        local b1Ok = Secondary.RequestBark(barkRec, "bark.pain_shout", now) -- priority 90
        T.truthy(b1Ok, "initial high-priority bark succeeds")
        local bLowOk, bLowErr = Secondary.RequestBark(barkRec, "bark.whisper_check", now + 200) -- pri 45 < 90
        T.falsy(bLowOk, "active higher-priority bark suppresses lower-priority whisper")
        T.equal(bLowErr, "LOWER_SPEECH_PRIORITY", "expected LOWER_SPEECH_PRIORITY")

        -- Exhaustion decay (bark.alert_hey decay = 0.5: 1 -> 0.5 -> 0.25 -> 0.125 < 0.15 => BARK_EXHAUSTED)
        local exhaustedReason = nil
        for attempt = 1, 6 do
            local ok, err = Secondary.RequestBark(barkRec, "bark.alert_hey", now + attempt * 7000)
            if not ok then
                exhaustedReason = err
                break
            end
        end
        T.equal(exhaustedReason, "BARK_EXHAUSTED",
            "repeated identical bark without rest must decay below play threshold")

        -- Lazy recovery restores line after waiting without needing per-tick decay loops
        local recoveredOk = Secondary.RequestBark(barkRec, "bark.alert_hey", now + 180000)
        T.truthy(recoveredOk, "line exhaustion must lazily recover over time")

        -- Delta payload + ApplyClientSnapshot + Voice cleanup on demotion/abstraction
        local voiceStopped = 0
        local voicePlayed = 0
        PNC.NPCVoice = {
            MODE_WORLD = "world",
            Catalog = Catalog,
            PlayWorld = function() voicePlayed = voicePlayed + 1; return 1 end,
            PlayLocal = function() voicePlayed = voicePlayed + 1; return 1 end,
            Stop = function() voiceStopped = voiceStopped + 1; return true end,
        }

        Secondary.SetAlertLevel(barkRec, "tense")
        Secondary.SetPosture(barkRec, "crouch")
        Secondary.SetSecondaryState(barkRec, "warn", nil, 4000, now + 180000)
        Secondary.RequestGaze(barkRec, 110, 112, 3000, now + 180000)
        local deltaPayload = Secondary.BuildDeltaPayload(barkRec, now + 180000)
        T.truthy(deltaPayload and deltaPayload.alertLevel == "tense" and deltaPayload.posture == "crouch",
            "BuildDeltaPayload must serialize non-default secondary variables and gaze")

        local modData = {}
        local applied = Secondary.ApplyClientSnapshot({
            id = barkRec.id,
            secondaryChannel = deltaPayload,
        }, fakeBody, modData)
        T.truthy(applied and animVars.PNCAlertLevel == "tense" and animVars.PNCPosture == "crouch",
            "ApplyClientSnapshot must write Build 42 AnimSet variables onto live body")
        T.equal(voicePlayed, 1, "first barkSeq triggers NPCVoice once")
        -- Duplicate snapshot frame with same barkSeq must not replay audio
        Secondary.ApplyClientSnapshot({ id = barkRec.id, secondaryChannel = deltaPayload }, fakeBody, modData)
        T.equal(voicePlayed, 1, "duplicate snapshot with same barkSeq must not replay bark audio")

        -- Abstraction & recycle cleanup
        Secondary.ClearForRecord(barkRec, fakeBody)
        T.equal(animVars.PNCAlertLevel, "calm", "ClearForRecord/ClearAnimVars resets PNCAlertLevel")
        T.equal(animVars.PNCPosture, "relaxed", "ClearForRecord/ClearAnimVars resets PNCPosture")
        T.equal(barkRec.runtime.secondaryChannel, nil, "ClearForRecord frees runtime secondaryChannel")

        -- DomainDeltas routing check
        PNC.Network = { Internal = { SnapshotParts = {}, PresencePayload = {} } }
        package.preload["PNC/Core/Networking/PNC_MultiplayerBodyBinding"] = function()
            return { Projection = function() return nil, nil, nil end }
        end
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DomainDeltas.lua")
        T.equal(PNC.Network.ResolveEventDeltaKind("secondary_channel"), "presence",
            "secondary_channel delta event routes to presence domain")

        -- =========================================================================
        -- 6. BuildBrain + ColonistDebugRows integration
        -- =========================================================================
        local qRecord = {
            id = "npc-dbg",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            tags = { "colony" },
            runtime = {},
        }
        records[qRecord.id] = qRecord
        PerceptionSvc.RecordClue(qRecord, { key = "c1", kind = "sound", x = 12, y = 12, z = 0 }, now)
        Agitation.ApplyTrigger(qRecord, "weapon_draw", "p1", now)
        ScenarioScheduler.GetActiveScenario(qRecord, 19.0)

        local qBrain = PNC.Tasking.Queries.BuildBrain(qRecord.id)
        T.truthy(qBrain.agitation and qBrain.agitation.stage == "wary",
            "BuildBrain must attach agitation state")
        T.equal(qBrain.clueCount, 1, "BuildBrain must attach clueCount")
        T.equal(qBrain.scenarioId, "scenario.evening_lounge", "BuildBrain must attach active scenarioId")
        T.truthy(qBrain.secondaryChannel and qBrain.secondaryChannel.alertLevel == "wary",
            "BuildBrain must attach compact secondaryChannel summary")

        local DebugRows = T.load("ProjectHoomans", "client", "PNC/UI/Colonist/PNC_ColonistDebugRows.lua")
        local noBrain = DebugRows.Build({ id = qRecord.id, needs = {}, runtime = {} }, {}, {})
        for i = 1, #noBrain do
            T.falsy(tostring(noBrain[i].key or ""):find("^debug_ai_"),
                "ColonistDebugRows must emit zero AI rows when Debug/taskBrain inactive")
        end
        local withBrain = DebugRows.Build({ id = qRecord.id, needs = {}, runtime = {}, taskBrain = qBrain }, {}, {})
        local foundReactivity = false
        for i = 1, #withBrain do
            if withBrain[i].key == "debug_ai_reactivity" then foundReactivity = withBrain[i] end
        end
        T.truthy(foundReactivity, "ColonistDebugRows must render debug_ai_reactivity when taskBrain present")
        T.contains(foundReactivity.detail, "scenario.evening_lounge",
            "debug_ai_reactivity row must report active scenarioId")
    end)

    T.test("u6_unified_ai_scale", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        local clock = 200000
        local tickListeners = {}
        local soundListeners = {}

        Events = {
            OnGameBoot = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            OnTick = {
                Add = function(fn)
                    tickListeners[#tickListeners + 1] = fn
                end,
            },
            OnWorldSound = {
                Add = function(fn)
                    soundListeners[#soundListeners + 1] = fn
                end,
            },
        }
        getText = function(key) return key end

        -- ---------------------------------------------------------------------------
        -- Core capability bootstrap & isolated U6 runtime fixtures
        -- ---------------------------------------------------------------------------
        require "PsychopatzCore/Composition/PC_SharedComposition"
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
        local okShock, shockFacade = PsychopatzCore.Require("core.shocking_events", "u6_scale_smoke")
        local ShockBus = (okShock and type(shockFacade) == "table" and shockFacade)
            or PsychopatzCore.ShockingEventBus
        T.truthy(ShockBus and type(ShockBus.Emit) == "function",
            "Core ShockingEventBus capability loads cleanly")
        ShockBus.Reset()

        local seq = 0
        local records = {}
        local cancelledLeases = 0
        local haltedBodies = 0
        local releasedOutputs = {}
        local cancelledInputs = {}
        local releasedTools = {}

        local function shallowCopy(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, val in pairs(v) do
                if type(val) == "table" then
                    out[k] = shallowCopy(val)
                else
                    out[k] = val
                end
            end
            return out
        end

        PNC = {
            Core = {
                Now = function() return clock end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    seq = seq + 1
                    return tostring(prefix or "id") .. "-" .. tostring(seq)
                end,
                DeepCopy = shallowCopy,
                ShallowCopy = function(t)
                    local o = {}
                    for k, v in pairs(t or {}) do o[k] = v end
                    return o
                end,
                Log = function() end,
                LogWarn = function() end,
                LogInfo = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                DOMAIN_DELTA_PROTOCOL = 1,
                ORDER_CAMP = "camp",
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ORDER_FOLLOW = "follow",
                ORDER_LUMBER = "lumber",
                BODY_TAG_VERSION = 1,
            },
            EventTypes = {
                TASK_LEASE_CREATED = "TASK_LEASE_CREATED",
                TASK_LEASE_RELEASED = "TASK_LEASE_RELEASED",
                WORK_ORDER_QUEUED = "WORK_ORDER_QUEUED",
                WORK_ORDER_CANCELLED = "WORK_ORDER_CANCELLED",
                WORK_ORDER_COMPLETED = "WORK_ORDER_COMPLETED",
            },
            Registry = {
                Data = records,
                Get = function(id) return records[tostring(id or "")] end,
                ForEach = function(cb)
                    for _, rec in pairs(records) do cb(rec) end
                end,
                GetLiveZombie = function(id)
                    local rec = records[tostring(id or "")]
                    return rec and rec.liveZombie or nil
                end,
                MarkDirty = function() end,
            },
            SpatialIndex = {
                QueryNPCs = function(x, y, r)
                    local out = {}
                    local r2 = (r or 16) * (r or 16)
                    for _, rec in pairs(records) do
                        if rec.alive ~= false and rec.presenceState == "live"
                            and rec.x ~= nil and rec.y ~= nil
                        then
                            local dx = rec.x - x
                            local dy = rec.y - y
                            if dx * dx + dy * dy <= r2 then
                                out[#out + 1] = rec
                            end
                        end
                    end
                    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
                    return out
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            BehaviorCommon = {
                HaltMovement = function()
                    haltedBodies = haltedBodies + 1
                    return true
                end,
            },
            IndividualNeeds = {
                Queries = {
                    GetNeed = function(rec, needKey)
                        return rec and rec.needs and rec.needs[needKey] or 50
                    end,
                },
            },
            WorkOutputService = {
                ReleaseOutputCapacity = function(order)
                    releasedOutputs[#releasedOutputs + 1] = order and order.id
                    return true
                end,
                FlushAbstractDelivery = function() return true, "COMPLETED" end,
                TickLiveDelivery = function() return true, true, "COMPLETED" end,
            },
            WorkInputService = {
                Cancel = function(order)
                    cancelledInputs[#cancelledInputs + 1] = order and order.id
                    return true
                end,
            },
            WorkItemService = {
                OperationHasRequirements = function() return false end,
                Release = function(record, op)
                    releasedTools[#releasedTools + 1] = tostring(record.id) .. ":" .. tostring(op)
                    return true
                end,
            },
            ColonyStorageService = {},
            SettlementRepository = {
                Load = function() end,
                State = { bases = {} },
                GetFacility = function() return nil end,
            },
            PZFarming = {},
            PlantingCatalog = {},
            Farming = { FARMER_JOB = "Farmer", FACILITY_ID = "farm_plot" },
            Fishing = { FISHING_JOB = "Fishing" },
            WorldEffectService = {
                Register = function() end,
                RegisterProvider = function() end,
            },
        }

        -- Load compiled common-layer IR catalogs (CodeBuilder U2 + U5a outputs)
        local AutonomyRegistry = T.load("ProjectHoomans", "common_lua", "PNC/AutonomyAd/Registry.lua")
        local ReactionRegistry = T.load("ProjectHoomans", "common_lua", "PNC/ReactionPolicy/Registry.lua")
        local ScenarioRegistry = T.load("ProjectHoomans", "common_lua", "PNC/WorkScenario/Registry.lua")
        local ConversationRegistry = T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.truthy(AutonomyRegistry and AutonomyRegistry.GetAd("ad.rest_seat"), "AutonomyAd registry loaded")
        T.truthy(ReactionRegistry and ReactionRegistry.GetReaction("reaction.explosion_flee"), "ReactionPolicy registry loaded")
        T.truthy(ScenarioRegistry and ScenarioRegistry.GetScenario("scenario.evening_lounge"), "WorkScenario registry loaded")
        T.truthy(ConversationRegistry and type(ConversationRegistry.DIRECTOR_INDEX) == "table", "ConvoEngine DIRECTOR_INDEX loaded")

        local Diagnostics = T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics_Runtime.lua")
        local Priority = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskPriority.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskIntent.lua")
        local Leases = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskLeaseService.lua")
        PNC.Performance = PNC.Performance or { SafeCall = function(_, fn, ...) return true, fn(...) end }
        PNC.Tasking = {
            Commands = {},
            Queries = {},
            Events = {},
            Inbox = {},
            Providers = {},
            Executors = {},
            Internal = {},
            Dirty = { queue = {}, byNPC = {}, head = 1, tail = 0, pendingCount = 0 },
            Diagnostics = {
                byNPC = {},
                counters = {
                    reevaluations = 0, candidates = 0, preemptions = 0,
                    facilityLookups = 0, executorTicks = 0, callbackFailures = 0, eventEmits = 0,
                },
                recentFailures = {},
                recentEvents = {},
            },
        }
        local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Tasking/PNC_Tasking_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Tasking/PNC_Tasking_EventInbox.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Tasking/PNC_Tasking_Queries.lua")
        local Tasking = PNC.Tasking

        local Scorer = T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/PNC_AutonomyScorer.lua")
        local PerceptionSvc = T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_PerceptionService.lua")
        local Secondary = T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_SecondaryChannel.lua")
        local Agitation = T.load("ProjectHoomans", "server", "PNC/Agitation/PNC_AgitationService.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Reactions/PNC_ReactionPolicyEvaluator.lua")
        local ReactionProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/Reactions/PNC_ShockingReactionTaskProvider.lua")

        local SocialWitness = T.load("ProjectHoomans", "server", "PNC/Social/PNC_SocialWitnessService.lua")
        local JointLease = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Social/PNC_JointSceneLeaseService.lua")
        local DialogueDirector = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector.lua")
        local StreetInteraction = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Social/PNC_StreetInteractionService.lua")

        -- ===========================================================================
        -- 1. O(N)/O(L): 200 abstract SurvivorWorld actors + 6 promoted live NPCs
        -- ===========================================================================
        for i = 1, 200 do
            local absId = "npc-abs-" .. tostring(i)
            records[absId] = {
                id = absId,
                alive = true,
                presenceState = "abstract",
                x = 500 + i,
                y = 500,
                z = 0,
                runtime = {},
                social = Social.NewState(),
            }
        end

        local liveNPCs = {}
        for i = 1, 6 do
            local liveId = "npc-live-" .. tostring(i)
            local rec = {
                id = liveId,
                alive = true,
                presenceState = "live",
                x = 10 + i * 2,
                y = 10,
                z = 0,
                liveZombie = { id = "body:" .. liveId },
                needs = { fatigue = 80, boredom = 85 },
                runtime = { facingDirX = 1, facingDirY = 0 },
                social = Social.NewState(),
            }
            records[liveId] = rec
            liveNPCs[i] = rec
        end

        T.equal(Agitation.GetActiveCount(), 0, "sparse AgitationService holds 0 entries for unagitated abstract pool")
        T.equal(Scorer.MAX_ADS_EVALUATED, 64, "AutonomyScorer enforces <= 64 ad evaluation cap")
        T.near(Priority.SAME_BAND_MARGIN, 0.08, 1e-6, "TaskPriority preserves SAME_BAND_MARGIN = 0.08")

        local autonomyScored = Scorer.EvaluateAll(liveNPCs[1], nil, clock)
        T.truthy(#autonomyScored >= 1, "compiled AutonomyScorer evaluates promoted live NPC cleanly")
        for i = 1, #autonomyScored do
            local band = autonomyScored[i].band
            T.truthy(band == "OPTIONAL" or band == "IDLE",
                "AutonomyScorer strictly confines ads to OPTIONAL/IDLE bands")
        end
        for i = 1, 200 do
            local absRec = records["npc-abs-" .. tostring(i)]
            T.equal(absRec.runtime.secondaryChannel, nil, "abstract NPC holds zero SecondaryChannel state")
            T.equal(JointLease.GetForNPC(absRec.id), nil, "abstract NPC holds zero JointSceneLease state")
            T.equal(DialogueDirector.GetActorTelemetry(absRec.id), nil, "abstract NPC holds zero DialogueDirector state")
        end

        -- 8-band precedence wall: max-score OPTIONAL (0.99) NEVER preempts NORMAL_WORK or HARD_EMERGENCY
        T.equal(Priority.Compare(
            { precedence = "NORMAL_WORK", urgency = 0.05, taskId = "work:1" },
            { precedence = "OPTIONAL", urgency = 0.99, taskId = "auto:1" }
        ), 1, "8-band wall prevents OPTIONAL(0.99) from outranking NORMAL_WORK(0.05)")
        T.falsy(Priority.CanPreempt(
            { precedence = "NORMAL_WORK", urgency = 0.05 },
            { precedence = "OPTIONAL", urgency = 0.99 }
        ), "CanPreempt forbids OPTIONAL from preempting NORMAL_WORK")

        -- ===========================================================================
        -- 2. O(live): 32-threat dense crowd, <= 8/tick LOS budget & cleanup teardown
        -- ===========================================================================
        PerceptionSvc.Reset()
        local losCalls = 0
        local clearTargets = { ["threat-1"] = true, ["threat-2"] = true, ["threat-3"] = true }
        PNC.Perception = {
            CanSeeWorldObject = function(_, obj)
                losCalls = losCalls + 1
                return clearTargets[obj.id] == true, clearTargets[obj.id] and "clear" or "blocked"
            end,
        }

        local guardRec = liveNPCs[1]
        guardRec.orderSpec = { kind = "guard" }
        for i = 1, 32 do
            local tid = "threat-" .. tostring(i)
            PerceptionSvc.QueueLOSCheck(guardRec, {
                id = tid,
                getX = function() return guardRec.x + 4 + i * 0.1 end,
                getY = function() return guardRec.y end,
                getZ = function() return 0 end,
            }, tid, nil, { at = clock })
        end
        T.equal(PerceptionSvc.PumpLOSQueue(clock, 8), 8, "LOS queue processes at most 8 checks on tick 1")
        T.equal(PerceptionSvc.PumpLOSQueue(clock + 100, 8), 8, "LOS queue processes at most 8 checks on tick 2")
        T.equal(losCalls, 16, "budgeted LOS queue executed exactly 16 checks over 2 ticks for 32 queued threats")
        T.equal(#PerceptionSvc.GetClues(guardRec, clock + 100), 3,
            "blocked LOS threats never leak into ClueMemory")

        -- Verify demotion/reanimation/cleanup releases SecondaryChannel, Claims, JointLease, and Agitation
        local animVars = {}
        local fakeBody = {
            getX = function() return 10.0 end,
            getY = function() return 10.0 end,
            faceLocationF = function() end,
            setVariable = function(_, k, v) animVars[k] = v end,
        }
        PNC.NPCVoice = {
            MODE_WORLD = "world",
            PlayWorld = function() return 1 end,
            Stop = function() return true end,
        }
        Secondary.SetAlertLevel(liveNPCs[2], "tense")
        Secondary.SetPosture(liveNPCs[2], "crouch")
        Agitation.ApplyTrigger(liveNPCs[2], "weapon_draw", "threat-1", clock)
        JointLease.Acquire({
            participants = { liveNPCs[2], liveNPCs[3] },
            speakerId = liveNPCs[2].id,
            responderId = liveNPCs[3].id,
        }, clock)
        T.truthy(JointLease.GetForNPC(liveNPCs[2].id) ~= nil, "JointSceneLease active before demotion cleanup")

        Secondary.ClearForRecord(liveNPCs[2], fakeBody)
        Agitation.Clear(liveNPCs[2].id)
        JointLease.OnParticipantUnavailable(liveNPCs[2].id, "demoted_abstract", clock)
        Claims.ReleaseByOwner(liveNPCs[2].id, "demoted_abstract")
        T.equal(liveNPCs[2].runtime.secondaryChannel, nil, "demotion clears SecondaryChannel")
        T.equal(animVars.PNCAlertLevel, "calm", "demotion resets Build 42 PNCAlertLevel var")
        T.equal(animVars.PNCPosture, "relaxed", "demotion resets Build 42 PNCPosture var")
        T.equal(JointLease.GetForNPC(liveNPCs[2].id), nil, "demotion aborts active JointSceneLease")
        T.equal(Claims.Get("joint_scene:npc:" .. liveNPCs[2].id), nil, "demotion releases Tasking.Claims")
        T.equal(Agitation.GetActiveCount(), 0, "demotion prunes sparse AgitationService state")

        -- ===========================================================================
        -- 3. ShockingEventBus burst (200 events -> 128 cap, 1000ms dedup) & HARD_EMERGENCY abort
        -- ===========================================================================
        ShockBus.Reset()
        ReactionProvider.Reset()

        local firstEv, firstStatus = ShockBus.Emit({
            eventType = "shock.gunfire",
            x = 20, y = 10, z = 0,
            radius = 25, severity = 90,
            dedupKey = "burst-gun-1",
            at = clock,
        })
        local secondEv, secondStatus = ShockBus.Emit({
            eventType = "shock.gunfire",
            x = 20, y = 10, z = 0,
            radius = 25, severity = 90,
            dedupKey = "burst-gun-1",
            at = clock + 200,
        })
        T.truthy(firstEv and firstStatus == "emitted", "first shocking event accepted")
        T.equal(secondStatus, "deduplicated", "1000ms dedup window suppresses duplicate burst event")
        T.equal(secondEv and secondEv.id, firstEv and firstEv.id, "dedup returns original event id")

        for i = 1, 200 do
            ShockBus.Emit({
                eventType = "shock.suspicious_sound",
                x = 20 + (i % 5), y = 10, z = 0,
                radius = 20, severity = 50,
                dedupKey = "burst:" .. tostring(i),
                at = clock + i,
            })
        end
        T.equal(ShockBus.GetStats().activeCount, 128, "PsychopatzShockingEventBus FIFO cap bounds queue to 128 events")
        local nearbyBurst = ShockBus.QueryNear(20, 10, 0, 50, { at = clock + 250 })
        T.truthy(#nearbyBurst <= 128, "QueryNear returns bounded nearby events")

        -- HARD_EMERGENCY TASK_LEASE_CREATED aborts an active JointSceneLease cleanly
        JointLease.Reset()
        DialogueDirector.Reset()
        local leaseOk = JointLease.Acquire({
            participants = { liveNPCs[3], liveNPCs[4] },
            speakerId = liveNPCs[3].id,
            responderId = liveNPCs[4].id,
        }, clock + 300)
        T.truthy(leaseOk, "JointSceneLease acquired prior to HARD_EMERGENCY shock")
        Tasking.Events.Emit("TASK_LEASE_CREATED", {
            npcId = liveNPCs[3].id,
            entityId = "shock:gun:1",
            payload = { taskId = "shock:gun:1", sourceDomain = "reaction", precedence = "HARD_EMERGENCY" },
        }, { enqueue = false })
        T.equal(JointLease.GetForNPC(liveNPCs[3].id), nil,
            "HARD_EMERGENCY reaction lease aborts active JointSceneLease")
        T.equal(Claims.Get("joint_scene:npc:" .. liveNPCs[4].id), nil,
            "HARD_EMERGENCY abort cleans partner JointScene claims")

        -- ===========================================================================
        -- 4. O(dirty) Colony Work unification (4 reconcilers, zero OnTick bypass, AbortOrder cleanup)
        -- ===========================================================================
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        PNC.WorkRepository.Import(nil)

        local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local Runner = T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")

        PNC.FarmingService = { Data = { zones = {} }, Internal = {}, HasActionableWork = function() return false end }
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingWorkAdapter.lua")
        PNC.FishingService = { Data = { jobs = {}, zones = {} }, ValidateZone = function() return false end }
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingWorkAdapter.lua")
        local LumberService = T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberService.lua")
        LumberService.Data = { zones = {}, zoneOrder = {}, trees = {}, jobs = {} }
        LumberService.Loaded = true
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberWorkAdapter.lua")
        local tickCountBeforeCorpse = #tickListeners
        local CorpseService = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")
        T.equal(#tickListeners, tickCountBeforeCorpse,
            "CorpseHaulService adds zero Events.OnTick bypass loops when WorkService active")

        T.equal(type(Work.ReconcileHandlers.FARMING), "function", "WorkService owns FARMING reconciler")
        T.equal(type(Work.ReconcileHandlers.FISHING), "function", "WorkService owns FISHING reconciler")
        T.equal(type(Work.ReconcileHandlers.LUMBER), "function", "WorkService owns LUMBER reconciler")
        T.equal(type(Work.ReconcileHandlers.CORPSE_HAUL), "function", "WorkService owns CORPSE_HAUL reconciler")

        -- O(dirty): throttle skips redundant reconciler passes when clean
        local corpseRuns = 0
        Work.ReconcileHandlers.CORPSE_HAUL = function()
            corpseRuns = corpseRuns + 1
            return 0
        end
        PNC.SettlementRepository.State.bases["base-u6"] = { id = "base-u6" }
        Work.NextPassAt = 0
        Work.Tick(clock + 1000)
        local runsAfterFirst = corpseRuns
        Work.Tick(clock + 1010) -- same cadence window -> skipped (0 work)
        PNC.SettlementRepository.State.bases["base-u6"] = nil
        T.equal(runsAfterFirst, 1, "WorkService runs dirty pass once")
        T.equal(corpseRuns, 1, "WorkService skips unscheduled clean-frame chore polls")

        -- AbortOrder clears Tasking.Claims cleanly
        Claims.Acquire("work_station:farm:u6", "order:u6:1", { leaseId = "lease:u6:1", domain = "work", ttlMs = 0 })
        local abOk = Runner.AbortOrder({
            id = "order:u6:1",
            operation = "FARMING",
            workerId = liveNPCs[1].id,
            payload = { input = { staged = true } },
            outputEffect = { kind = "TEST" },
        }, { leaseId = "lease:u6:1", npcId = liveNPCs[1].id }, "u6_abort")
        T.truthy(abOk, "WorkToilRunner.AbortOrder succeeds")
        T.equal(Claims.IsClaimed("work_station:farm:u6"), false, "AbortOrder releases work Claims cleanly")

        -- ===========================================================================
        -- 5. Co-Presence 5-Stage Micro-Beats, Street Acts & Witness-Only Hearsay
        -- ===========================================================================
        DialogueDirector.Reset()
        JointLease.Reset()
        Agitation.Reset()
        local speaker, responder, listener = liveNPCs[1], liveNPCs[3], liveNPCs[4]
        local blockedObs = { id = "npc-blocked-u6", alive = true, presenceState = "live", x = responder.x + 12, y = responder.y, z = 0, runtime = {}, social = Social.NewState() }
        local distantObs = { id = "npc-far-u6", alive = true, presenceState = "live", x = 300, y = 300, z = 0, runtime = {}, social = Social.NewState() }

        local stOk, scene = DialogueDirector.StartScene({
            act = "GREET",
            speakerId = speaker.id,
            responderId = responder.id,
            participants = { speaker, responder, listener },
            firstContact = true,
            maxTurns = 4,
            waitTimeoutMs = 5000,
        }, clock + 2000)
        T.truthy(stOk and scene and scene.llmCalls == 0, "3-NPC micro-beat scene starts deterministically with 0 LLM calls")
        T.equal(scene.stage, "wait_with_timeout", "scene enters wait_with_timeout stage")

        local mixOk, mixRes = DialogueDirector.InjectGlobalMixin(scene.sceneId, {
            mixinType = "bystander_bark",
            severity = "low",
            tensionDelta = 15,
            barkId = "bark.whisper_check",
        }, clock + 2500)
        T.truthy(mixOk and mixRes and mixRes.action == "interleaved", "global mix-in interrupts deterministically")

        local pObj = { id = "player_u6", isPlayer = true, x = responder.x + 1, y = responder.y, z = 0 }
        local antOk, antRes = StreetInteraction.HandleStreetAct(pObj, responder, "ANTAGONIZE", {
            at = clock + 3000,
            witnessCandidates = { responder, listener, blockedObs, distantObs },
            losCheck = function(obs) return obs.id ~= blockedObs.id end,
        })
        T.truthy(antOk and antRes.llmCalls == 0 and antRes.agitation and antRes.agitation.score >= 20,
            "RDR2 ANTAGONIZE updates AgitationService score with zero LLM calls")
        T.truthy(#(responder.social.memoryBank or {}) >= 1, "direct responder records PsychopatzSocial memory")
        T.truthy(#(listener.social.memoryBank or {}) >= 1, "clear-LOS witness records PsychopatzSocial memory")
        T.equal(#(blockedObs.social.memoryBank or {}), 0, "LOS-blocked NPC receives zero leaked memories")
        T.equal(#(distantObs.social.memoryBank or {}), 0, "out-of-range NPC receives zero leaked memories")

        local hs1 = SocialWitness.PropagateHearsay(listener, distantObs, { at = clock + 4000 })
        T.truthy(hs1 and hs1.propagated == true and hs1.hopCount == 1, "1-hop hearsay propagates shareable memory")
        local hsBounce = SocialWitness.PropagateHearsay(distantObs, listener, { at = clock + 5000 })
        T.falsy(hsBounce.propagated, "hearsay does not bounce already-recorded baseEventId back")

        -- ===========================================================================
        -- 6. Domain-Delta MP Replication & Profiler-OFF Zero Overhead
        -- ===========================================================================
        PNC.Network = { Internal = { SnapshotParts = {}, PresencePayload = {} } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DomainDeltas.lua")
        T.equal(PNC.Network.ResolveEventDeltaKind("secondary_channel"), "presence",
            "secondary_channel routes through narrow presence delta")

        Secondary.ClearForRecord(liveNPCs[5], fakeBody)
        T.equal(Secondary.BuildDeltaPayload(liveNPCs[5], clock + 6000), nil,
            "clean NPC with default SecondaryChannel emits nil delta (zero wire bloat)")
        Secondary.SetAlertLevel(liveNPCs[5], "tense")
        Secondary.SetPosture(liveNPCs[5], "crouch")
        local dirtySecDelta = Secondary.BuildDeltaPayload(liveNPCs[5], clock + 6000)
        T.truthy(dirtySecDelta and dirtySecDelta.alertLevel == "tense" and dirtySecDelta.posture == "crouch",
            "dirty SecondaryChannel emits compact anim-var delta")
        T.equal(dirtySecDelta.appearance, nil, "secondary delta omits heavy appearance data")

        -- Profiler OFF guarantees zero counter/timing overhead and zero persisted record telemetry
        Diagnostics.Enabled = false
        Diagnostics.TimingEnabled = false
        Diagnostics.RuntimeLogEnabled = false
        local beforePumps = tonumber(Diagnostics.Counters["Pathing.PathPumps"]) or 0
        local tName, tStart = Diagnostics.BeginTiming("u6.scale.hot_path", clock + 6100)
        Diagnostics.RecordPathPump(liveNPCs[1], "u6_scale")
        Diagnostics.RecordDirtyMark("u6_test")
        Diagnostics.EndTiming(tName, tStart, liveNPCs[1].id)
        T.equal(tName, nil, "profiler-OFF BeginTiming is a zero-cost no-op")
        T.equal(tonumber(Diagnostics.Counters["Pathing.PathPumps"]) or 0, beforePumps,
            "profiler-OFF RecordPathPump adds zero counter overhead")
        T.equal(liveNPCs[1].diagnostics, nil, "records carry zero persisted diagnostic telemetry")
        T.equal(liveNPCs[1].performance, nil, "records carry zero persisted performance telemetry")
    end)

    T.test("unified_combat_and_task_animation", function()
        -- Regression smoke proving:
        -- 1. Base-Wide Shared Threat Alert Bus (WorkBlackboard + ThreatGuard): 10 colonists on
        --    a base share 1 discovery scan; defenders 2..10 wake at 0ms even inside throttle
        --    and engage in O(1) without running duplicate SpatialIndex/perception sweeps.
        -- 2. Unified long-distance Travel combat in ThreatGuard: en_route travelers engage
        --    hostile NPCs & close zombies via ThreatGuard, and yield when fleeingFromThreat.
        -- 3. Generalized PNC.TaskAnimation.StopForWorker cleans scavenge.rip, sceneActionProps,
        --    LootPosition, and work AnimSet variables across Work, Scavenge, and Medical.
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 20000
        local spatialQueries = 0
        local immediateZombieScans = 0
        local immediateNpcScans = 0
        local engagements = 0
        local stopCalls = 0
        local activeZombie = {
            kind = "zombie", zombieId = 777, x = 115, y = 115, z = 0,
            visible = true, threatening = true,
        }
        local activeHostileNpc = nil

        local baseZoneGeometry = {
            bounds = { minX = 100, maxX = 140, minY = 100, maxY = 140, z = 0 },
        }

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function(id)
                    if id == "zone:base-1" then return { id = id, geometry = baseZoneGeometry } end
                    return nil
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(g, x, y)
                    local b = g and g.bounds
                    return b ~= nil and x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
                end,
            }
        end
        package.preload["PsychopatzCore/Collections/PC_Util"] = function()
            return { sort = table.sort }
        end

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam",
                ORDER_FOLLOW = "follow",
                ORDER_TRAVEL = "travel",
                ORDER_IDLE = "idle",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                GUARD_ENGAGE_RADIUS = 3,
                GUARD_RADIUS = 3,
                COLONY_HOME_ENGAGE_RADIUS = 12,
                TRAVEL_IMMEDIATE_ENGAGE_RADIUS = 5.5,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                THREAT_GUARD_SCAN_MS = 350,
                THREAT_GUARD_VALIDATE_MS = 250,
                THREAT_GUARD_RELEASE_GRACE_MS = 900,
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Translation = { GetKey = function(k) return tostring(k) end },
            HomeDutyService = {
                IsWithinHome = function(_, x, y, _, baseId)
                    return baseId == "base-1" and x >= 100 and x <= 140 and y >= 100 and y <= 140
                end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    spatialQueries = spatialQueries + 1
                    return activeZombie and { { id = 777 } } or {}
                end,
            },
            Perception = {
                IsActualZombieTarget = function(v) return v and v.kind == "zombie" end,
            },
            BehaviorTargeting = {
                UpdateTargetFromWorld = function(_, cur)
                    if cur and cur.zombieId == 777 then return activeZombie end
                    return cur
                end,
                ResolveImmediateNPCThreat = function()
                    immediateNpcScans = immediateNpcScans + 1
                    return activeHostileNpc
                end,
                ResolveImmediateZombieThreat = function()
                    immediateZombieScans = immediateZombieScans + 1
                    return activeZombie
                end,
            },
            BehaviorCompanion = {
                Internal = {
                    ResolveThreatTarget = function() return activeZombie end,
                    EngageResolvedTarget = function(rec, _, resolved)
                        engagements = engagements + 1
                        rec.runtime.target = resolved
                        return true
                    end,
                },
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(rec, resolved)
                    rec.runtime.target = resolved
                    return true
                end,
                ClearCombatTarget = function(rec)
                    rec.runtime.target = nil
                    rec.runtime.inCombatUntil = 0
                end,
                HaltMovement = function() end,
            },
            AnimationScenes = {
                Register = function() end,
                Get = function(id)
                    if id == "scavenge.rip" then return { id = id, category = "scavenge" } end
                    return nil
                end,
                Stop = function(rec)
                    if rec and rec.runtime and rec.runtime.animationScene then
                        stopCalls = stopCalls + 1
                        rec.runtime.animationScene = nil
                        return true
                    end
                    return false
                end,
                Interrupt = function() return true end,
            },
        }

        local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
        local ThreatGuard = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")

        -- ---------------------------------------------------------------------------
        -- 1. Base-Wide Shared Threat Alert Bus: 10 defenders, only 1 full scan!
        -- ---------------------------------------------------------------------------
        local defenders = {}
        for i = 1, 10 do
            defenders[i] = {
                id = string.format("base-def-%02d", i),
                alive = true,
                attackType = "auto",
                x = 110 + (i % 5),
                y = 110 + math.floor(i / 5),
                z = 0,
                runtime = {
                    homeBaseId = "base-1",
                    -- Defenders 2..10 are inside their scan throttle window!
                    threatGuardNextScanAt = (i == 1) and 0 or (now + 300),
                },
                orderSpec = {
                    kind = "colony_home", baseId = "base-1",
                    x = 110, y = 110, z = 0, radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
                },
            }
        end

        -- Defender 1 scans once and publishes base threat alert onto WorkBlackboard
        T.equal(ThreatGuard.Tick(defenders[1], {}, now), true, "defender 1 acquires zombie on base")
        T.equal(spatialQueries, 1, "defender 1 performs 1 SpatialIndex query")
        T.equal(immediateZombieScans, 1, "defender 1 performs 1 immediate zombie scan")
        T.truthy(Blackboard.GetBaseThreat("base-1", now) ~= nil,
            "base threat published to WorkBlackboard")

        -- Defenders 2..10 wake up at 0ms (despite throttle!) and engage in O(1) via shared alert!
        for i = 2, 10 do
            T.equal(ThreatGuard.Tick(defenders[i], {}, now), true,
                "defender " .. i .. " wakes immediately from shared base alert")
        end
        T.equal(engagements, 10, "all 10 base defenders engaged threat")
        T.equal(spatialQueries, 1,
            "defenders 2..10 perform 0 additional SpatialIndex queries (shared alert fast-path)")
        T.equal(immediateZombieScans, 1,
            "defenders 2..10 perform 0 additional immediate zombie scans")

        -- Alert expires cleanly after TTL
        T.equal(Blackboard.GetBaseThreat("base-1", now + 3000), nil,
            "ephemeral base threat alert expires after TTL")

        -- Opt-in perimeter early-warning hook: disabled by default, publishes when enabled
        local mockZ = { getID = function() return 901 end, getX = function() return 105 end, getY = function() return 105 end, getZ = function() return 0 end }
        T.equal(Blackboard.ObserveBasePerimeterThreat("base-1", mockZ, 105, 105, 0, now + 3100), nil,
            "perimeter early warning is opt-in (no-op by default)")
        Blackboard.PERIMETER_EARLY_WARNING_ENABLED = true
        local perimAlert = Blackboard.ObserveBasePerimeterThreat("base-1", mockZ, 105, 105, 0, now + 3100)
        T.truthy(perimAlert ~= nil and perimAlert.zombieId == 901,
            "perimeter early warning publishes base threat when enabled")
        Blackboard.PERIMETER_EARLY_WARNING_ENABLED = false
        Blackboard.ClearBaseThreat("base-1")

        -- Durable StandingOrder survives transient work order even when previousOrder is nil
        T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Base.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem_Transition.lua")
        PNC.OrderSystem.RegisterNormalizer("colony_home", function(_, s) return s end)
        PNC.OrderSystem.RegisterNormalizer("production_work", function(_, s) return s end)
        local standingRec = { id = "col-stand-1", anchorX = 110, anchorY = 110, anchorZ = 0, runtime = {} }
        PNC.OrderSystem.SetOrder(standingRec, { kind = "colony_home", baseId = "base-1", x = 110, y = 110, z = 0, homeZoneId = "zone:base-1" })
        PNC.OrderSystem.SetOrder(standingRec, { kind = "production_work", workOrderId = "w1", operation = "CONSTRUCT" })
        T.equal(standingRec.standingOrder.kind, "colony_home",
            "durable standingOrder preserved across transient production_work")
        PNC.OrderSystem.RestoreStandingOrder(standingRec, nil)
        T.equal(standingRec.orderSpec.kind, "colony_home",
            "RestoreStandingOrder recovers colony_home even when previousOrder is nil")
        T.equal(standingRec.orderSpec.homeZoneId, "zone:base-1",
            "RestoreStandingOrder preserves homeZoneId")

        -- ---------------------------------------------------------------------------
        -- 2. Unified Long-Distance Travel Combat in ThreatGuard + Flee Yield
        -- ---------------------------------------------------------------------------
        activeZombie = nil
        activeHostileNpc = {
            kind = "npc", id = "bandit-9", x = 502, y = 500, z = 0,
            visible = true, threatening = true,
        }
        local traveler = {
            id = "traveler-1",
            alive = true,
            attackType = "auto",
            x = 500, y = 500, z = 0,
            runtime = {},
            orderSpec = { kind = "travel", journeyId = "j-long-1" },
            travel = {
                journeyId = "j-long-1",
                state = "en_route",
                destination = { x = 900, y = 900, z = 0 },
                metadata = { purpose = "expedition" },
            },
        }
        local travelCtx = ThreatGuard.Internal.ResolveContext(traveler)
        T.truthy(travelCtx ~= nil and travelCtx.source == "travel",
            "long-distance en_route traveler admitted into unified ThreatGuard")
        T.equal(ThreatGuard.Tick(traveler, {}, now), true,
            "long-distance traveler engages hostile bandit via unified ThreatGuard")
        T.equal(traveler.activeBehavior, "CombatGuard:engaged",
            "traveler enters CombatGuard:engaged against hostile NPC")

        -- When TravelTactics activates horde retreat (fleeingFromThreat = true), ThreatGuard yields!
        local fleeingTraveler = {
            id = "traveler-flee-2",
            alive = true,
            attackType = "auto",
            x = 500, y = 500, z = 0,
            runtime = { fleeingFromThreat = true },
            orderSpec = { kind = "travel", journeyId = "j-long-2" },
            travel = {
                journeyId = "j-long-2",
                state = "en_route",
                destination = { x = 900, y = 900, z = 0 },
            },
        }
        T.equal(ThreatGuard.Internal.ResolveContext(fleeingTraveler), nil,
            "ThreatGuard yields to horde retreat when fleeingFromThreat is true")

        -- ---------------------------------------------------------------------------
        -- 3. Generalized PNC.TaskAnimation teardown for Scavenge & Medical
        -- ---------------------------------------------------------------------------
        T.truthy(PNC.TaskAnimation == PNC.WorkAnimation,
            "PNC.TaskAnimation unified facade exported")
        local vars = { LootPosition = "Low", PNCWorkOperation = "CONSTRUCT", PNCLumbering = true }
        local body = {
            setVariable = function(_, k, v) vars[k] = v end,
        }
        local scavRec = {
            id = "scav-1",
            runtime = {
                animationScene = { id = "scavenge.rip", reason = "world_item_rip_bandage" },
                sceneActionProps = { secondary = "Base.RippedSheets" },
            },
        }
        local stopped = PNC.TaskAnimation.StopForWorker(scavRec, body, "combat_preempt")
        T.equal(stopped, true, "TaskAnimation.StopForWorker stops scavenge.rip")
        T.equal(scavRec.runtime.animationScene, nil, "scavenge scene cleared")
        T.equal(scavRec.runtime.sceneActionProps, nil, "sceneActionProps cleared")
        T.equal(vars.LootPosition, "", "LootPosition variable cleared")
        T.equal(vars.PNCWorkOperation, "", "PNCWorkOperation variable cleared")
        T.equal(vars.PNCLumbering, false, "PNCLumbering variable cleared")
        T.equal(stopCalls, 1, "AnimationScenes.Stop invoked once")
    end)
end)

return T.finish("tasking_work.tasking_work_charlie")
