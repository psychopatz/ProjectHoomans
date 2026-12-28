local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.addPackagePaths({ "shared", "server" })

local function makeSquare(x, y, z, opts)
    opts = opts or {}
    return {
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isOutside = function() return opts.outside == true end,
        getBuilding = function() return opts.building end,
        isSolid = function() return opts.solid == true end,
        isSolidTrans = function() return false end,
        haveFire = function() return false end,
        isFree = function() return opts.free ~= false end,
        getCampfire = function() return opts.campfire end,
    }
end

T.suite("camp_indoor_return_and_night_camp", function()
    T.test("at_camp_returns_indoors_after_failed_placement_or_combat", function()
        local moves = {}
        local halts = {}
        _G.PNC = {
            Const = { ORDER_CAMP = "camp", JOB_AT_CAMP = "AtCamp", CAMP_RADIUS = 3, CAMP_STOP_DISTANCE = 0.45 },
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function(_, _, reason) halts[#halts + 1] = reason end,
                MoveRecord = function(_, _, x, y, z, mode, stop, tag)
                    moves[#moves + 1] = { x = x, y = y, z = z, tag = tag }
                end,
            },
            Animation = { Apply = function() end },
            TraversalQuery = {
                GetInteriorState = function(sq) return sq and not sq:isOutside() end,
            },
        }
        local AtCamp = T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_AtCamp.lua")
        local outdoorSq = makeSquare(10, 10, 0, { outside = true })
        local zombie = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return outdoorSq end,
        }
        local record = {
            id = "npc_camp_1",
            x = 10, y = 10, z = 0,
            orderSpec = {
                kind = "camp",
                x = 12, y = 10, z = 0,
                movementX = 12, movementY = 10, movementZ = 0,
                radius = 5,
                buildingID = "bldg_1",
                placementState = "failed",
            },
        }
        AtCamp.Tick(record, zombie)
        T.equal(record.activeBehavior, "AtCamp:returning", "failed placement outdoors must return to anchored building")
        T.equal(#moves, 1, "expected MoveRecord call back to camp anchor")
        T.equal(#halts, 0, "must not permanently halt on failed placement")
    end)

    T.test("camp_sleep_refuses_outdoor_rain_and_requires_return_indoors_for_anchored_building", function()
        local raining = true
        local outdoorSq = makeSquare(20, 20, 0, { outside = true })
        _G.PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        _G.PNC = {
            Const = { ORDER_CAMP = "camp", CAMP_RADIUS = 3, CAMP_RESOURCE_RADIUS = 12 },
            Core = { Now = function() return 1000 end },
            WeatherDressingService = { IsRaining = function() return raining end },
            TraversalQuery = {
                GetSquare = function() return outdoorSq end,
                GetInteriorState = function(sq) return sq and not sq:isOutside() end,
            },
            CampResourceService = {
                Internal = {
                    Number = function(v, fb) return tonumber(v) or fb end,
                    CampScope = function(order) return order and order.scope or "campfire" end,
                    CampContext = function(rec) return rec and rec.orderSpec end,
                    TargetWithinCamp = function() return true end,
                },
                GetSnapshot = function() return { resources = {} }, nil end,
            },
            Registry = {
                GetLiveZombie = function()
                    return {
                        getX = function() return 20 end,
                        getY = function() return 20 end,
                        getZ = function() return 0 end,
                        getCurrentSquare = function() return outdoorSq end,
                    }
                end,
            },
        }
        T.load("ProjectHoomans", "server", "PNC/World/CampResourceService/PNC_CampResourceService_Targets.lua")
        local outdoorCampRec = {
            id = "npc_outdoor_1",
            x = 20, y = 20, z = 0,
            orderSpec = { kind = "camp", scope = "campfire", x = 20, y = 20, z = 0 },
        }
        local res, target, _, reason = PNC.CampResourceService.FindSleep(outdoorCampRec, {})
        T.falsy(res, "outdoor camp must refuse floor sleep while raining")
        T.equal(reason, "CAMP_SLEEP_RAIN_BLOCKED")

        raining = false
        local resDry, targetDry = PNC.CampResourceService.FindSleep(outdoorCampRec, {})
        T.truthy(resDry and targetDry, "outdoor camp may floor sleep when dry")
    end)

    T.test("night_camp_respects_rain_reassigns_builder_and_allows_no_shelter_hold", function()
        local raining = true
        local spawnedFires = 0
        local squares = {}
        local function sqAt(x, y, z)
            local k = x .. ":" .. y .. ":" .. z
            if not squares[k] then
                squares[k] = makeSquare(x, y, z, { outside = true, free = true })
            end
            return squares[k]
        end
        _G.getCell = function()
            return { getGridSquare = function(_, x, y, z) return sqAt(x, y, z) end }
        end
        _G.SCampfireSystem = {
            instance = {
                getLuaObjectOnSquare = function() return nil end,
                addCampfire = function(_, sq)
                    spawnedFires = spawnedFires + 1
                    return {
                        addFuel = function() end,
                        lightFire = function() end,
                        saveData = function() end,
                        getIsoObject = function() return { getModData = function() return {} end } end,
                    }
                end,
            },
        }
        _G.PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        _G.PNC = {
            Const = { ORDER_GUARD = "guard", ORDER_ROAM = "roam", ORDER_CAMP = "camp", PRESENCE_LIVE = "live" },
            Core = { Now = function() return 5000 end, IsAuthority = function() return true end },
            WorldClock = { GetTimeOfDay = function() return 21 end, IsNightCampHour = function() return true end, IsSleepCurfewHour = function() return false end, GetWorldAgeHours = function() return 21 end },
            WeatherDressingService = { IsRaining = function() return raining end },
            AutonomyExecutors = { RoamAmbient = {} },
        }
        T.load("ProjectHoomans", "server", "PNC/World/PNC_NightCampService.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Policy.lua")

        local zombie = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return sqAt(100, 100, 0) end,
        }
        local rec1 = {
            id = "trav_1",
            factionID = "mob_1",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "guard", x = 100, y = 100, z = 0 },
            runtime = { mobileNoShelterHold = true },
        }
        local rec2 = {
            id = "trav_2",
            factionID = "mob_1",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "guard", x = 100, y = 100, z = 0 },
            runtime = { mobileNoShelterHold = true },
        }

        T.truthy(PNC.AutonomyExecutors.RoamAmbient.IsRoamOrder(rec1), "mobileNoShelterHold guard order must be eligible for RoamAmbient")
        T.truthy(PNC.AutonomyExecutors.RoamAmbient.CanAttempt(rec1, zombie, nil, 5000), "mobileNoShelterHold must pass CanAttempt without roaming table")

        local plan = { action = "sleep", key = "sleep:0", wakeAt = 30, timeOfDay = 21 }
        local rainCandidate = PNC.NightCampService.ResolveNightCandidate(rec1, zombie, plan, 5000)
        T.falsy(rainCandidate, "outdoor night camp must not start while raining")

        raining = false
        local c1 = PNC.NightCampService.ResolveNightCandidate(rec1, zombie, plan, 5000)
        T.truthy(c1, "outdoor night camp must start when dry at night")
        T.equal(c1.role, "builder", "first member must be assigned builder")

        -- Interrupt/release builder before fire is built; second member must take over building.
        PNC.NightCampService.ReleaseMember(rec1)
        local c2 = PNC.NightCampService.ResolveNightCandidate(rec2, zombie, plan, 6000)
        T.truthy(c2, "second member must be able to join camp")
        T.equal(c2.role, "builder", "second member must take over builder role after builder release")
    end)
end)

T.finish()
