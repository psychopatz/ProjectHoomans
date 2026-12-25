-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_echo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_echo", function()
    T.test("modular_world_upgrades", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatProfile.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractAftermathService.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractAftermathMaterializer.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractHazardResolver.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatContinuity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Travel_Tactics.lua")

        local function assertTrue(cond, label)
            if not cond then error((label or "assertTrue") .. " failed") end
        end

        local function assertEq(a, b, label)
            if a ~= b then error((label or "assertEq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
        end

        local Tactics = PNC.BehaviorTravelTactics
        local Aftermath = PNC.AbstractAftermathService
        local Materializer = PNC.AbstractAftermathMaterializer
        local Continuity = PNC.AbstractCombatContinuity
        local WorldEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"

        -- 1. Squad-shared live tactics caching: 4 members -> only 1 SpatialIndex scan!
        local spatialCalls = 0
        local prevSpatial = PNC.SpatialIndex
        local zeds = {}
        for i = 1, 5 do
            zeds[i] = {
                getX = function() return 108 + i end,
                getY = function() return 103 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
            }
        end
        PNC.SpatialIndex = {
            QueryZombies = function()
                spatialCalls = spatialCalls + 1
                return zeds
            end,
        }

        Tactics.GroupCache = {}
        local target = { x = 200, y = 100, z = 0 }
        local decisions = {}
        for i = 1, 4 do
            local member = {
                id = "squad_m_" .. i,
                alive = true,
                x = 100, y = 100, z = 0,
                health = { current = 100, max = 100 },
                travel = { handoffGroupId = "grp_shared_1" },
                runtime = {},
            }
            decisions[i] = Tactics.Evaluate(member, nil, target, 5000)
            assertEq(decisions[i].action, "flank", "squad member " .. i .. " shares flank directive")
        end
        assertEq(spatialCalls, 1, "4-person squad executed only 1 SpatialIndex scan")

        -- 2. Physical aftermath loot materialization (one-shot when player approaches).
        WorldEvents.Reset()
        local droppedItems = {}
        local prevGetCell = _G.getCell
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    if x == 1300 and y == 1300 then
                        return {
                            AddWorldInventoryItem = function(_, itemType)
                                droppedItems[#droppedItems + 1] = itemType
                            end,
                        }
                    end
                    return nil
                end,
            }
        end

        Aftermath.RegisterSite({
            kind = "COLONIST_DEAD",
            x = 1300,
            y = 1300,
            lootTier = "high",
            npcName = "Fallen Scout",
        }, 10.0)

        local playerNear = { getX = function() return 1310 end, getY = function() return 1305 end }
        local spawnedCount = Materializer.Pump(11.0, 2, { playerNear })
        assertEq(spawnedCount, 1, "aftermath site materialized once")
        assertTrue(#droppedItems >= 3, "high-tier aftermath loot dropped on square")
        local againCount = Materializer.Pump(12.0, 2, { playerNear })
        assertEq(againCount, 0, "second pump does not duplicate loot")

        -- 3. Live -> Abstract combat continuity finishes mid-fight off-camera.
        local prevSandbox = _G.SandboxVars
        _G.SandboxVars = {
            ProjectHoomans = {
                OffCameraColonistSOSChance = 100.0,
                OffCameraColonistSOSItemLossPercent = 0.0,
            },
        }
        local fightingColonist = {
            id = "col_midfight_1",
            name = "Riley",
            alive = true,
            recruited = true,
            x = 1500, y = 1500, z = 0,
            health = { current = 40, max = 100 },
            equipment = {},
            runtime = {
                inCombat = true,
                inCombatUntil = 999999,
                travelTactics = { lastDecision = { threatCount = 12 } },
            },
        }
        local handedOff, outcome, res = Continuity.OnLiveCombatAbstracted(
            fightingColonist, nil, "range_exit", 14.0, 5000
        )
        assertTrue(handedOff == true, "mid-fight abstraction handed off to off-camera resolver")
        assertEq(outcome, "OVERWHELMED", "weak colonist in 12-zed fight resolved overwhelmed")
        assertEq(res.policyOutcome, "SOS", "100% SOS chance sheltered colonist off-camera")

        -- 4. SOS Rescue Completion clears sosState and cancels the Core COLONIST_SOS event.
        local rescuedOk, rescuedReason = Materializer.CompleteSOSRescue(fightingColonist, nil)
        assertTrue(rescuedOk == true and rescuedReason == "rescued", "SOS rescue succeeded")
        assertEq(fightingColonist.sosState, nil, "sosState cleared after rescue")
        assertEq(#WorldEvents.List({ kind = "COLONIST_SOS" }), 0, "COLONIST_SOS world event cancelled")

        -- 5. Emergent radio sighting for traveling TRADER caravan + cooldown enforcement.
        Aftermath._lastSightingGlobalAt = -100
        Aftermath._sightingGroupCooldowns = {}
        local traderGroup = {
            id = "grp_trader_sight_1",
            groupType = "TRADER",
            state = "TRAVELING",
            journey = { state = "en_route", x = 1420, y = 1180 },
        }
        local pub1, kind1 = Aftermath.MaybePublishSighting(traderGroup, 20.0)
        assertTrue(pub1 == true and kind1 == "CARAVAN_SIGHTING", "trader caravan sighting published")
        assertEq(#WorldEvents.List({ kind = "CARAVAN_SIGHTING" }), 1, "sighting registered in Core WorldEvents")
        local pub2, reason2 = Aftermath.MaybePublishSighting(traderGroup, 21.0)
        assertTrue(pub2 == false and reason2 == "global_cooldown", "sighting respects global cooldown")

        _G.SandboxVars = prevSandbox
        _G.getCell = prevGetCell
        PNC.SpatialIndex = prevSpatial
        WorldEvents.Reset()
        print("PASS: pnc_modular_world_upgrades_smoke")
    end)

    T.test("movement_door_priority_and_fire", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")

        PNC = {
            Const = {},
            Core = {
                Now = function() return 10000 end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
        }

        T.load(ROOT .. "PNC_TraversalQuery.lua")

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isSolid = function() return opts.solid == true end,
                isSolidTrans = function() return false end,
                isFree = function() return opts.free ~= false end,
                isVehicleIntersecting = function() return opts.vehicle == true end,
                isOnFire = function() return opts.fire == true end,
                getDoorTo = function(_, other)
                    return opts.doorTo and opts.doorTo(other) or nil
                end,
                getWindowTo = function(_, other)
                    return opts.windowTo and opts.windowTo(other) or nil
                end,
            }
        end

        -- 1. Direct vehicle and fire occupancy rejection (zero VehicleAvoidance wrapper)
        local fireCell = {
            getGridSquare = function(_, x, y, z)
                if x == 5 then return makeSquare(5, 5, 0, { fire = true }) end
                if x == 6 then return makeSquare(6, 5, 0, { vehicle = true }) end
                return makeSquare(x, y, z)
            end,
        }
        T.equal(PNC.TraversalQuery.GetOccupancyReason(5, 5, 0, fireCell), "fire", "rejects burning square")
        T.equal(PNC.TraversalQuery.GetOccupancyReason(6, 5, 0, fireCell), "vehicle", "rejects vehicle-intersecting square directly")
        T.equal(PNC.TraversalQuery.CanOccupy(7, 5, 0, fireCell), true, "allows clean open square")

        -- 2. Door-over-window priority when an unlocked door sits 1 tile over on the same wall
        local windowObj = { id = "win_1", smashWindow = function() end, isGlassRemoved = function() return false end }
        local doorObj = { id = "door_1", ToggleDoor = function() end, isBarricaded = function() return false end }

        local sqMap = {}
        sqMap["10:10"] = makeSquare(10, 10, 0, {
            windowTo = function(o) return o:getX() == 11 and o:getY() == 10 and windowObj or nil end,
        })
        sqMap["11:10"] = makeSquare(11, 10, 0)
        sqMap["10:11"] = makeSquare(10, 11, 0, {
            doorTo = function(o) return o:getX() == 11 and o:getY() == 11 and doorObj or nil end,
        })
        sqMap["11:11"] = makeSquare(11, 11, 0)

        local wallCell = {
            getGridSquare = function(_, x, y)
                return sqMap[tostring(x) .. ":" .. tostring(y)]
            end,
        }
        local actor = { getX = function() return 10.5 end, getY = function() return 10.5 end, getZ = function() return 0 end }
        local chosen = PNC.TraversalQuery.FindPassageToward(actor, 13.5, 10.5, 0, wallCell)
        T.truthy(chosen, "finds passage toward goal")
        T.equal(chosen.object.id, "door_1", "prioritizes unlocked door 1 tile over instead of climbing window")

        -- 3. Falls back to window when adjacent door is barricaded
        doorObj.isBarricaded = function() return true end
        local chosenBarricaded = PNC.TraversalQuery.FindPassageToward(actor, 13.5, 10.5, 0, wallCell)
        T.truthy(chosenBarricaded, "falls back to window when adjacent door is barricaded")
        T.equal(chosenBarricaded.object.id, "win_1", "uses window when adjacent door is barricaded")
    end)

    T.test("native_handoff_audit_sampling", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local logCalls = 0

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        PNC = {
            Core = { Now = function() return now end },
            Const = {},
            EnginePathPlanner = {},
            PerformanceScalingDiagnostics = {
                NativeHandoffAuditEnabled = true,
                LogNativeHandoff = function()
                    logCalls = logCalls + 1
                    return true
                end,
            },
        }

        local Internal = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context/"
                .. "PNC_EnginePathPlanner_Context_NativeState.lua"
        )

        local body = {
            getCurrentStateName = function() return "WalkTowardState" end,
            getPath2 = function() return nil end,
            isMoving = function() return true end,
        }
        local record = {
            id = "audit-sample",
            runtime = { localNavigation = {} },
        }

        T.truthy(Internal.RecordNativeHandoff(
            record, body, "before", record.runtime.localNavigation, "test"
        ), "first native audit sample was dropped")
        T.equal(logCalls, 1, "first native audit sample count")

        now = 1500
        T.falsy(Internal.RecordNativeHandoff(
            record, body, "after", record.runtime.localNavigation, "test"
        ), "unchanged native audit boundary was not throttled")
        T.equal(logCalls, 1, "unchanged native audit boundary logged repeatedly")

        now = 2001
        T.truthy(Internal.RecordNativeHandoff(
            record, body, "before", record.runtime.localNavigation, "test"
        ), "native audit did not resume after its sample interval")
        T.equal(logCalls, 2, "native audit interval sample count")

        body.getPath2 = function() return {} end
        now = 2100
        T.truthy(Internal.RecordNativeHandoff(
            record, body, "before", record.runtime.localNavigation, "test"
        ), "native path transition was not logged")
        T.equal(logCalls, 3, "native path transition sample count")

        now = 2200
        T.falsy(Internal.RecordNativeHandoff(
            record, body, "after", record.runtime.localNavigation, "test"
        ), "native path sample ignored its shorter interval")
        T.equal(logCalls, 3, "native path state logged repeatedly")

        T.truthy(Internal.RecordNativeHandoff(
            record, body, "forced", record.runtime.localNavigation, "test", true
        ), "forced native audit sample was dropped")
        T.equal(logCalls, 4, "forced native audit sample count")
    end)

    T.test("native_invalidate_idempotence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clearCalls = 0
        PNC = {
            EnginePathPlanner = {
                Internal = {
                    ClearEngineRequest = function()
                        clearCalls = clearCalls + 1
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner/"
                .. "PNC_EnginePathPlanner_Lifecycle.lua"
        )

        local navigation = {
            provider = "engine_path",
            nativeActive = false,
            requestPending = false,
        }
        local record = { runtime = { localNavigation = navigation } }

        local invalidated, reason = PNC.EnginePathPlanner.Invalidate(
            record,
            "follow_hold",
            {}
        )
        T.falsy(invalidated, "inactive native route was invalidated again")
        T.equal(reason, "native_already_inactive",
            "inactive native route exposes the idempotent result")
        T.equal(clearCalls, 0, "inactive native route still ran native cleanup")

        navigation.nativeActive = true
        invalidated, reason = PNC.EnginePathPlanner.Invalidate(
            record,
            "follow_hold",
            {}
        )
        T.truthy(invalidated, "active native route was not invalidated")
        T.equal(reason, nil, "active native invalidation changed its return contract")
        T.equal(clearCalls, 1, "active native route did not run native cleanup")
    end)

    T.test("native_passage_cache", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local fenceVisible = false
        local forward = {
            getX = function() return 1 end,
            getY = function() return 0 end,
        }
        local fromSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local toSquare = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local fence = {}

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if x == 0 and y == 0 and z == 0 then return fromSquare end
                    if x == 1 and y == 0 and z == 0 then return toSquare end
                    return nil
                end,
            }
        end

        PNC = {
            Core = { Now = function() return 1000 end },
            Const = {},
            TraversalQuery = {
                GetPassageBetween = function() return nil end,
                GetFenceBetween = function(from, to)
                    if fenceVisible and from == fromSquare and to == toSquare then
                        return fence, false
                    end
                    return nil, false
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua"
        )

        local body = {
            getX = function() return 0.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return forward end,
        }
        local navigation = {
            requestX = 3.5,
            requestY = 0.5,
            requestRevision = 1,
        }

        T.equal(
            PNC.EnginePathPlanner.Internal.GetUpcomingPathPassage(body, navigation),
            nil,
            "pre-route passage"
        )
        fenceVisible = true
        navigation.lastBehaviorResult = "Working"
        local passage =
            PNC.EnginePathPlanner.Internal.GetUpcomingPathPassage(body, navigation)
        T.truthy(passage, "post-route passage reused stale negative cache")
        T.equal(passage.object, fence, "post-route fence")
    end)

    T.test("nearby_resource_locator_special", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local timestamp = 100
        local specialObject = {
            getID = function() return 41 end,
        }
        local square = {
            getX = function() return 2 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            getObjects = function()
                return {
                    size = function() return 0 end,
                    get = function() return nil end,
                }
            end,
        }
        local cell = {
            getGridSquare = function(_, x, y, z)
                if x == 2 and y == 2 and z == 0 then return square end
                return nil
            end,
        }

        getTimestampMs = function() return timestamp end
        getCell = function() return cell end
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            NearbyResourceLocator = {},
        }

        local Locator = T.load(
            "ProjectHoomans",
            "server",
            "PNC/World/PNC_NearbyResourceLocator.lua"
        )
        local found = Locator.FindObject({
            getX = function() return 2.5 end,
            getY = function() return 2.5 end,
            getZ = function() return 0 end,
        }, {
            radius = 0,
            cacheKey = "special-smoke",
            specialObject = function(candidateSquare)
                if candidateSquare ~= square then return nil end
                return {
                    object = specialObject,
                    source = "global_test_object",
                    key = "global@2:2:0",
                }
            end,
            accept = function(candidate)
                return candidate.source == "global_test_object"
            end,
        })

        T.truthy(found, "special square objects are discoverable")
        T.equal(found.source, "global_test_object",
            "special discovery preserves its source")
        T.equal(found.key, "global@2:2:0",
            "special discovery preserves its stable key")
        T.equal(found.x, 2.5, "special discovery uses the square center")
        T.equal(found.object, specialObject,
            "special discovery passes the live object only to the locator result")
    end)

    T.test("necroa_player_warning_throttle", function()
        -- uses shared kernel T
        local OBSERVERS_FILE = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Compatibility/Mods/Necroa/PNC_Necroa_ExposureServer_Observers.lua"
        )

        local worldHour = 12
        local hasMask = false
        local emitted = {}
        local presented = 0
        local presentedContext
        local observerRecord = { id = "npc-warning", alive = true }
        local observerBody = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local player = {
            getOnlineID = function() return 7 end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        getTimeInMillis = function() return worldHour * 3600000 end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        PNC = {
            Compatibility = {
                Necroa = {
                    Mask = {
                        HasMask = function() return hasMask end,
                    },
                },
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, _, _, context)
                    presented = presented + 1
                    presentedContext = context
                end,
            },
            Registry = {
                ForEachLive = function(callback)
                    callback(observerRecord, observerBody)
                end,
            },
            SocialEventHooks = {
                ResolvePlayerKey = function()
                    return "player:7"
                end,
            },
            SocialEvents = {
                Emit = function(event)
                    emitted[#emitted + 1] = event
                    return {
                        ok = true,
                        eventID = event.id,
                        details = {},
                    }
                end,
            },
            VanillaEmoteInteractions = {
                ResolveNPCType = function() return "colonist" end,
            },
        }

        local Observers = T.load(OBSERVERS_FILE)
        require("tests.dialogue_test_loader").loadAll({ includeCompat = true })
        local Exposure = {
            RADIUS = 14,
            State = {
                npcMask = {},
                playerMask = {},
                playerWarningAt = {},
            },
        }

        Observers.Player(Exposure, player)
        T.equal(#emitted, 1, "unmasked player received an initial warning")
        T.equal(presented, 1, "initial warning was presented once")
        T.truthy(presentedContext and presentedContext.ambientFlavor
            and presentedContext.ambientFlavor.semanticOwned,
            "Necroa warning is semantic-owned before presentation")
        T.equal(
            presentedContext.ambientFlavor.source.kind,
            "semantic_speech",
            "Necroa warning does not use the legacy prose source"
        )
        T.truthy(presentedContext.ambientFlavor.text
            and presentedContext.ambientFlavor.text ~= "",
            "Necroa warning carries selected semantic wording")

        Observers.Player(Exposure, player)
        worldHour = 12.5
        Observers.Player(Exposure, player)
        T.equal(#emitted, 1, "repeated ticks do not flood the warning")

        worldHour = 13
        Observers.Player(Exposure, player)
        T.equal(#emitted, 2, "warning repeats after one in-game hour")

        hasMask = true
        Observers.Player(Exposure, player)
        worldHour = 13.5
        hasMask = false
        Observers.Player(Exposure, player)
        T.equal(#emitted, 2, "mask removal inside the same hour stays throttled")

        worldHour = 14
        Observers.Player(Exposure, player)
        T.equal(#emitted, 3, "warning resumes in the next game hour")
    end)

    T.test("npc_authoring_body_parts", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local function copy(v) if type(v) ~= 'table' then return v end; local out = {}; for k, child in pairs(v) do out[k] = copy(child) end; return out end
        PNC.NPCAuthoring = { Registry = { Copy = copy } }
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Identity/PNC_Identity_Appearance.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringLoadout.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local A, Slots, Catalog = PNC.Identity.Appearance, PNC.NPCAuthoringSlots, PNC.NPCAuthoringCatalog
        A.AreExclusive = function(a, b) return a == 'Pants' and b == 'Shorts' or a == 'Shorts' and b == 'Pants' end -- native metadata boundary
        PNC.Equipment = { NormalizeLoadoutSpec = function(value) return value end }
        PNC.UniqueNPCAppearanceUI.Internal.locations = function() return { 'Back', 'Pants', 'Shorts', 'UnderwearBra', 'ForearmLeft', 'Neck', 'mod:UtilitySocket' } end
        Catalog.Clothing = function() return { { id = 'Base.Item' } } end
        Catalog.Find = function(id) return { id = id, label = id } end
        local placeholder = { getName = function() return 'Question_On' end }
        getItemTex = function(id)
            return id == 'Base.Bag_Schoolbag' and placeholder or { id = id }
        end
        getScriptManager = function()
            return { getItem = function(_, id) return {
                getNormalTexture = function() return { id = id } end,
            } end }
        end
        Catalog.Items = function() return { { id = 'Base.Money', label = 'Money', search = 'base.money money' } } end
        Catalog.Create = function(id) return { fullType = id } end
        PNC.Inventory = { CaptureNativeItem = function(native) return { type = native.fullType } end }
        T.equal(Slots.Group('base:ForearmLeft').id, 'hands', 'forearm is not mistaken for an ear')
        T.equal(Slots.Group('base:UnderwearBra').id, 'torso', 'bra is not mistaken for an ear')
        T.equal(Slots.Group('base:UnderwearLongJohns').id, 'legs', 'leg underwear is grouped with legs')
        T.equal(Slots.Group('base:FullSuitHead').id, 'head', 'specific head component wins over generic suit')
        for _, id in ipairs({ 'base:left_ringfinger', 'base:right_middlefinger', 'base:rightwrist' }) do
            T.equal(Slots.Group(id).id, 'hands', id .. ' belongs with hand accessories')
        end
        for _, id in ipairs({ 'base:tshirt', 'base:shortsleeveshirt', 'base:jersey', 'base:vesttexture', 'base:wound' }) do
            T.equal(Slots.Group(id).id, 'torso', id .. ' belongs with torso layers')
        end
        T.equal(Slots.Group('base:makeup_eyesshadow').id, 'head', 'makeup is available from the head')
        T.equal(Slots.Group('base:cuirass').id, 'torso', 'cuirass is torso armor')
        T.equal(Slots.Group('base:scbanotank').id, 'head', 'SCBA without tank belongs to head')
        T.equal(Slots.Group('base:BathRobe').id, 'torso', 'bathrobes are torso layers')
        T.equal(Slots.Group('base:ShortPants').id, 'legs', 'short pants are legwear')
        T.equal(Slots.Group('base:LongSkirt').id, 'legs', 'long skirts are legwear')
        T.equal(Slots.Group('base:SportShoulderpadOnTop').id, 'torso', 'sports shoulder pads are torso layers')
        T.equal(Slots.Group('mod:UtilitySocket').id, 'other', 'unknown mod locations remain accessible')
        local draft = { identity = { survivor = {} }, appearance = { slots = { Pants = { mode = 'item', type = 'Base.Pants' } } }, startingItems = {
            { key = 'money', type = 'Base.Money', stack = 5, preferredContainer = 'bag' },
            { key = 'food', type = 'Base.Food', stack = 2 },
        } }
        local function has(rows, id) for _, row in ipairs(rows) do if row.id == id then return true end end; return false end
        T.falsy(has(Slots.Build(draft), 'Shorts'), 'an empty exclusive slot is hidden while pants are equipped')
        T.truthy(PNC.NPCAuthoringLoadout.SetSlot(draft, { kind = 'worn', id = 'Pants' }))
        T.truthy(has(Slots.Build(draft), 'Shorts'), 'clearing the blocking item restores the alternative immediately')
        local bagDraft = { appearance = {}, startingItems = {} }
        local back = { kind = 'worn', id = 'base:Back' }
        T.truthy(PNC.NPCAuthoringLoadout.SetSlot(bagDraft, back, {
            type = 'Base.Bag_DuffelBag', maxWeight = 20, itemState = { visualTextureChoice = 3 },
        }))
        T.equal(bagDraft.appearance.slots['base:Back'].mode, 'none', 'outfit layer is cleared while the bag stays in starting inventory')
        local function backItem()
            for _, row in ipairs(Slots.Build(bagDraft)) do
                if row.group == 'back' then return row.type end
            end
        end
        T.equal(backItem(), 'Base.Bag_DuffelBag', 'authored bag fills the Back tile independently from the outfit layer')
        T.truthy(PNC.NPCAuthoringLoadout.SetSlot(bagDraft, back))
        T.equal(backItem(), nil, 'clearing the Back tile removes the bag')

        local e = F.Class:new(0, 0, 1060, 700, { mode = 'debug', uiScale = 1 })
        e:initialise(); e:instantiate(); e.draft = draft
        F.Model.BuildBlueprint = function() return {} end
        function e:pullForm() return true end
        function e:refreshPreview() self:refreshLoadoutPage() end
        e:refreshLoadoutPage()
        T.equal(#e.carriedList.items, 2, 'carried inventory has one list row per authored item')
        e.loadoutPart = 'carry'; e:onResponsiveLayout()
        T.truthy(e.carriedPanel.visible, 'carried inventory is a distinct view')
        T.falsy(e.slotContent.visible, 'carried inventory does not show body slot tiles')
        T.falsy(e.loadoutModeRow.entry.visible, 'equipment-generation choices do not crowd carried inventory')
        e.carriedList.selected = 1; e.carriedActions[2].onclick(e)
        T.equal(e.itemExplorer.mode, 'carry', 'editing an existing carried item uses inventory controls')
        T.equal(e.itemExplorer.quantity:getText(), '5', 'editing starts with existing quantity')
        T.equal(e.itemExplorer.destination.options[e.itemExplorer.destination.selected].data, 'bag', 'editing retains the designated destination')
        T.truthy(e.itemExplorer.onChoose({ id = 'Base.Money' }, 7, 'root'))
        T.equal(e.draft.startingItems[2].stack, 7, 'confirmed inventory edit uses the requested quantity')
        T.equal(e.draft.startingItems[1].type, 'Base.Food', 'editing money leaves food intact')
        T.equal(e.draft.startingItems[2].preferredContainer, nil, 'pockets destination replaces the old bag destination')
        Catalog.Weapons = function() return { ['Base.Axe'] = true, ['Mod.Pistol'] = true } end
        Catalog.Create = function(id) return { fullType = id, isTwoHandWeapon = function() return id == 'Base.Axe' end } end
        PNC.Inventory.CaptureNativeItem = function(native) return { type = native.fullType, itemState = { condition = 7, ammoCount = 4 } } end
        local primary, secondary
        for _, row in ipairs(e.slotRows) do
            if row.kind == 'held' and row.id == 'primary' then primary = row end
            if row.kind == 'held' and row.id == 'secondary' then secondary = row end
        end
        e:openSlot(primary)
        T.truthy(e.itemExplorer.allowed['Mod.Pistol'], 'explicit weapon picker discovers mod weapons')
        T.falsy(e.itemExplorer.allowed['Base.Money'], 'weapon picker starts with weapons instead of carried supplies')
        T.truthy(e.itemExplorer.onChoose({ id = 'Base.Axe' }, 1))
        T.equal(e.draft.equipmentSpawnMode, 'none', 'explicit weapon replaces generated fallback policy')
        local chosen = e.draft.startingItems[#e.draft.startingItems]
        T.equal(chosen.equipSlot, 'primary', 'chosen weapon authors the real primary slot')
        T.equal(chosen.itemState.ammoCount, 4, 'weapon native payload is preserved')
        T.falsy(e:applyLoadout(secondary, 'Mod.Pistol', 1), 'two-handed weapon cannot silently conflict with the other hand')
        local tryOn, fitReason = e:buildLoadoutCandidate(secondary, 'Mod.Pistol', 1, nil, nil, true)
        T.truthy(tryOn, 'a weapon with a hand conflict still gets a candidate for visual inspection')
        T.truthy(fitReason, 'visual inspection retains the reason equip is blocked')
        T.equal(tryOn.startingItems[#tryOn.startingItems].type, 'Mod.Pistol')
        T.equal(e.draft.startingItems[#e.draft.startingItems].type, 'Base.Axe', 'inspection keeps existing gear equipped')
        T.truthy(e:applyLoadout(primary), 'explicit weapon can be cleared')
        for _, item in ipairs(e.draft.startingItems) do T.falsy(item.equipSlot, 'cleared hand does not retain an invisible weapon') end
        e.presentationMode = 'companion'; e.loadoutPart = 'held'; e:onResponsiveLayout()
        T.falsy(e.loadoutModeRow.entry.visible, 'companion weapon choices never show generated melee/ranged mode buttons')
        T.truthy(e.bodyMap.visible, 'loadout navigation uses the native body silhouette')
        T.equal(#e.loadoutParts, 4, 'only bags/inventory/weapons/other shortcuts remain outside the silhouette')
        ISButton = { render = function() end }
        getTextManager = function() return { getFontHeight = function() return 36 end } end
        local shortcuts = {}
        for _, control in ipairs(e.loadoutParts) do shortcuts[control.part.id] = control end
        local shortcut = shortcuts.back
        T.equal(shortcut.navImage.id, 'Base.Bag_Schoolbag')
        T.equal(shortcut.secondaryIcon.id, 'Base.Bag_FannyPackFront')
        T.equal(shortcuts.held.navImage.id, 'Base.Axe')
        T.equal(shortcuts.held.secondaryIcon.id, 'Base.DoubleBarrelShotgun')
        shortcut.height, shortcut.navImage, shortcut.secondaryIcon = 76, nil, nil
        function shortcut:drawTextCentre(_, _, y) T.truthy(y >= 0 and y + 36 <= self.height, 'shortcut caption fits large native fonts') end
        shortcut.render(shortcut)
    end)

    T.test("npc_authoring_browser_interaction", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local e = F.Class:new(0, 0, 1060, 620, { mode = 'debug', uiScale = 1 })
        e:initialise(); e:instantiate()
        local browser, applied = e.itemExplorer
        local items = { { id = 'A', label = 'Alpha', search = 'alpha' }, { id = 'B', label = 'Beta', search = 'beta' } }
        browser:Show({ mode = 'outfit', items = items, onChoose = function(item) applied = item.id; return true end })
        T.falsy(browser.quantity.visible, 'outfits do not expose item quantity')
        T.falsy(browser.destination.visible, 'outfits do not expose bag destinations')
        T.falsy(browser.compatible, 'the compatibility bypass control is absent')
        T.equal(browser.confirm.title, 'Apply outfit', 'outfits have a contextual apply action')
        T.falsy(browser.confirm.enabled, 'an explicit selection is required')
        browser.tiles[1].onclick(browser, browser.tiles[1])
        T.equal(browser.selectedID, 'A', 'native-style target/button callback selects the stable ID')
        T.truthy(browser.confirm.enabled, 'the reviewed selection is actionable')
        T.equal(browser.tiles[1].backgroundColor.g, .32, 'selection is visibly highlighted')
        browser.search:setText('beta')
        T.equal(browser.visibleRows[1].id, 'B', 'filtering changes the visible result')
        T.falsy(browser.selectedID, 'a filtered-out selection is cleared')
        T.falsy(browser.confirm.enabled, 'a filtered-out item cannot be applied')
        browser.confirm.onclick(browser)
        T.falsy(applied, 'a stale callback cannot apply the hidden item')
        browser.tiles[1].onclick(browser, browser.tiles[1]); browser.confirm.onclick(browser)
        T.equal(applied, 'B', 'only the explicitly selected visible result is applied')
        T.falsy(browser.visible, 'successful Apply dismisses the browser')
        for _, mode in ipairs({ 'preset', 'choice', 'worn', 'held', 'attach', 'carry' }) do
            browser:Show({ mode = mode, items = items, onChoose = function() return true end })
            T.equal(browser.quantity.visible, mode == 'carry', 'quantity is contextual to carried inventory')
            T.equal(browser.destination.visible, mode == 'carry', 'destination is contextual to carried inventory')
            browser:Hide()
        end
        browser:Show({ mode = 'outfit', items = items, onChoose = function() return false, 'rejected' end })
        browser.tiles[1].onclick(browser, browser.tiles[1]); browser.confirm.onclick(browser)
        T.truthy(browser.visible, 'rejection retains the editable selection')
        T.equal(browser.hintText, 'rejected', 'the apply failure is explained')
        browser.search:setText('missing')
        T.equal(browser.total, 0, 'empty filters have no results')
        T.equal(browser.hintText, 'No matching results', 'empty state is explicit')
        T.equal(browser.counter.name, '0-0 / 0', 'pagination uses a supported ASCII range')
    end)

    T.test("npc_authoring_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        local nativeCalls = 0
        ItemType = { WEAPON = {}, NORMAL = {} }
        PNC.Equipment = { CreateItem = function() nativeCalls = nativeCalls + 1 end }
        local items = {}
        for i = 1, 523 do
            local id, label = "Mod" .. (i % 2) .. ".Item" .. i, string.format("Item %04d", i)
            items[i] = { getFullName = function() return id end, getDisplayName = function() return label end,
                getObsolete = function() return i == 1 end, isHidden = function() return i == 2 end,
                getModuleName = function() return "Mod" .. (i % 2) end,
                getDisplayCategory = function() return i % 2 == 0 and "Tools" or "Clothing" end,
                getItemType = function() return i == 501 and ItemType.WEAPON or ItemType.NORMAL end }
        end
        getAllItems = function() return { size = function() return #items end, get = function(_, n) return items[n + 1] end } end
        local Catalog = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog"
        T.equal(#Catalog.Items(), 521, "obsolete/hidden entries are excluded while mod scripts are discovered")
        local seen = {}
        for offset = 0, 520, 48 do
            local rows, total = Catalog.Query({ offset = offset, limit = 48 })
            T.equal(total, 521, "paging retains total")
            for _, row in ipairs(rows) do T.falsy(seen[row.id], "pages do not duplicate items"); seen[row.id] = true end
        end
        local count = 0
        for _ in pairs(seen) do count = count + 1 end
        T.equal(count, 521, "all results beyond 200 remain reachable")
        local rows = Catalog.Query({ source = "Mod0", category = "Tools", query = "Item 0500" })
        T.equal(#rows, 1, "module/category/search intersect")
        T.equal(rows[1].id, "Mod0.Item500", "intersection returns expected mod item")
        rows = Catalog.Query({ allowed = { ["Mod1.Item501"] = true } })
        T.equal(#rows, 1, "slot compatibility filters results")
        T.equal(nativeCalls, 0, "discovery/paging never creates native items")
        local weapons = Catalog.Weapons()
        T.truthy(weapons['Mod1.Item501'], 'mod weapons are discovered by native script type')
        T.falsy(weapons['Mod0.Item500'], 'nonweapon tools are not mislabeled as weapons')
        T.equal(nativeCalls, 0, 'weapon discovery never instantiates the item catalog')
        local sources, categories = Catalog.Filters({ ["Mod1.Item501"] = true }, "", nil)
        T.equal(#sources, 1, "source filters only contain compatible matches")
        T.equal(categories[1], "Clothing", "only populated compatible categories appear")
        T.equal(#categories, 1, "empty compatible categories are omitted")
        local _, searchedCategories = Catalog.Filters(nil, "Item 0500", "Mod0")
        T.equal(searchedCategories[1], "Tools", "search and source narrow available categories")

        local question = { getName = function() return "Question_On" end }
        local paintingIcon, applianceIcon = {}, {}
        local painting, appliance = Catalog.Find("Mod0.Item500"), Catalog.Find("Mod1.Item501")
        painting.script.getNormalTexture = function() return question end
        painting.script.getIcon = function() return "Painting" end
        appliance.script.getNormalTexture = function() return question end
        getItemTex = function() return question end
        getTexture = function(path) return path == "Item_Painting" and paintingIcon or nil end
        getScriptManager = function()
            return { getItem = function(_, id) return Catalog.Find(id).script end }
        end
        local iconFactoryCalls = 0
        InventoryItemFactory = {
            CreateItem = function(id)
                iconFactoryCalls = iconFactoryCalls + 1
                if id == appliance.id then return { getTex = function() return applianceIcon end } end
            end,
        }
        T.equal(Catalog.Texture(painting), paintingIcon, "script icon replaces the question mark")
        T.equal(iconFactoryCalls, 0, "script icon skips item construction")
        T.equal(Catalog.Texture(appliance), applianceIcon, "moveable icon comes from the native item")
        T.equal(Catalog.Texture(appliance), applianceIcon, "repeated tile draws reuse the icon")
        T.equal(iconFactoryCalls, 1, "Core caches the moveable icon lookup")

        local function hiddenVisual(id, location, category)
            return {
                getFullName = function() return id end,
                getDisplayName = function() return id end,
                getObsolete = function() return false end,
                isHidden = function() return true end,
                getBodyLocation = function() return location end,
                getDisplayCategory = function() return category end,
            }
        end
        MakeUpDefinitions = { makeup = { {
            name = "FullFaceCamo1", item = "Base.MakeUp_CamoFullFace1",
        } } }
        getText = function(key)
            return key == "MakeUpType_FullFaceCamo1" and "Camo Face Paint" or key
        end
        local resolvedTexture
        getTexture = function(path)
            if path == resolvedTexture then return path end
        end
        local makeup = hiddenVisual("Base.MakeUp_CamoFullFace1", "base:makeup_fullface", "Appearance")
        makeup.getClothingItemAsset = function()
            return { getBaseTextures = function() return {
                size = function() return 1 end,
                get = function() return [[body\makeup\camo]] end,
            } end }
        end
        local customMakeup = hiddenVisual("Mod.MakeUp_StormEyes2", "base:makeup_eyes", "Appearance")
        local injury = hiddenVisual("Base.Wound_Chest_Scratch_Male", "base:wound", "Wound")
        local zombieDamage = hiddenVisual("Base.ZedDmg", "base:zeddmg", "Appearance")
        items = { makeup, injury, zombieDamage, customMakeup }
        PNC.UniqueNPCAppearanceUI = { Internal = { itemOptions = function(location)
            if location == "base:wound" then return { { id = injury:getFullName() } } end
            return { { id = makeup:getFullName() } }
        end } }
        Catalog.Invalidate()
        T.equal(#Catalog.Query(), 0, "hidden overlays stay out of ordinary item browsing")
        T.equal(#Catalog.Clothing("base:makeup_fullface"), 1, "makeup is available in its native slot")
        T.equal(#Catalog.Clothing("base:wound", false), 1, "male wound overlay is selectable")
        T.equal(#Catalog.Clothing("base:wound", true), 0, "male wound overlay is hidden for female bodies")
        T.equal(#Catalog.Clothing("base:zeddmg"), 0, "native zombie damage is excluded from the editor")
        T.equal(#Catalog.Query({ allowed = { [makeup:getFullName()] = true } }), 1, "slot browser can show hidden makeup")
        local makeupEntry = Catalog.Find(makeup:getFullName())
        T.equal(makeupEntry.label, "Camo Face Paint", "makeup uses the game's display name")
        T.equal(Catalog.Find(customMakeup:getFullName()).label, "Storm Eyes 2", "untranslated mod makeup has a readable fallback")
        T.equal(#Catalog.Query({ allowed = { [makeup:getFullName()] = true }, query = "face paint" }), 1,
            "makeup can be searched by its display name")
        resolvedTexture = "media/textures/body/makeup/camo.png"
        T.equal(Catalog.Texture(makeupEntry), resolvedTexture, "native layer art remains available when the makeup icon is unavailable")
        resolvedTexture = "Item_MakeupFoundation"
        T.equal(Catalog.Texture(makeupEntry), resolvedTexture, "makeup uses the full-size inventory product icon")
        ScriptManager = { instance = { FindItem = function() return makeup end } }
        PNC.Equipment.CreateItem = function(id) nativeCalls = nativeCalls + 1; return { id = id } end
        T.falsy(Catalog.Create(makeup:getFullName()), "hidden makeup cannot be added through the carried-item picker")
        T.falsy(Catalog.Create(makeup:getFullName(), "base:wound"), "hidden makeup cannot be added to an unrelated slot")
        T.truthy(Catalog.Create(makeup:getFullName(), "base:makeup_fullface"), "hidden makeup can be constructed for its native slot")

        items = {
            hiddenVisual("Base.YardstickDEBUG", nil, "Hidden"),
            hiddenVisual("Base.FISH_DEV_ITEM", nil, "Fishing"),
            hiddenVisual("Base.BareHands", nil, "Weapon"),
            hiddenVisual("Mod.DebugFallback", nil, "Hidden"),
        }
        for _, entry in ipairs(items) do entry.isHidden = function() return false end end
        Catalog.Invalidate()
        T.equal(#Catalog.Query(), 0, "debug items are blocked even when native metadata marks them visible")
        items = {}
        Catalog.Invalidate()
        T.equal(#Catalog.Items(), 0, "explicit invalidation discovers removed scripts")
    end)

    T.test("npc_authoring_composition", function()
        -- uses shared kernel T
        local F = require("tests/support/pnc_authoring_ui")()
        local Class = F.Class
        for _, mode in ipairs({ "companion", "debug" }) do
            local e = Class:new(0, 0, 1000, 620, { mode = mode, uiScale = 1 })
            e:initialise(); e:instantiate()
            T.equal(#e.tabPanel.viewList, 5, "both hosts use the same five pages")
            T.equal(e.forenameEntry.parent, e.pages.bio, "identity belongs to Bio")
            T.equal(e.skillCombo.parent, e.pages.attributes, "skills belong to Attributes")
            T.equal(e.details.parent, e.pages.relations, "inspector belongs to Details")
            T.equal(e.equipmentModeCombo.parent, e.pages.loadout, "generation policy belongs to Loadout")
            T.falsy(e.appearanceTab.outfitCombo.visible, "outfit combo is not exposed in the shared editor")
            T.equal(e.slotContent.parent, e.pages.loadout, "loadout uses an equipment tile viewport")
            T.equal(e.itemExplorer.parent, e, "both callers share a dedicated item explorer")
            T.truthy(e.equipmentModeCombo.buttons, "equipment policy uses segmented buttons")
            T.truthy(e.genderCombo.buttons, "gender uses icon buttons")
            e:setRoster({ { id = "brother", label = "Phil" }, { id = "sister", label = "Fran" } }, "brother", function(id) e.chosen = id end)
            function e:pullForm() self.flushed = true end
            e.roster.onmousedown(e, e.roster.items[2].item)
            T.truthy(e.flushed, "selection flushes the focused form")
            T.equal(e.chosen, "sister", "roster callback identifies the selected NPC")
            e:onResponsiveLayout()
            T.truthy(e.slotContent.y + e.slotContent.height <= e.pages.loadout.contentHeight, "slots fit in bounded scroll content")
            T.truthy(e.pages.loadout.contentHeight >= e.pages.loadout.height, "long page has a bounded scroll viewport")
        end
    end)

    T.test("npc_authoring_delete_browser", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local e = F.Class:new(0, 0, 1060, 700, { mode = 'debug', uiScale = 1 })
        e:initialise(); e:instantiate()
        local browser, deleted = e.itemExplorer, {}
        local records = { { id = 'a', label = 'Alpha', search = 'alpha' }, { id = 'b', label = 'Beta', search = 'beta' } }
        browser:Show({ mode = 'preset', items = records, reloadItems = function() return records end,
            onDelete = function(item)
                deleted[#deleted + 1] = item.id
                for index, row in ipairs(records) do if row.id == item.id then table.remove(records, index); break end end
                return true
            end })
        T.falsy(browser.deleteButton.enabled, 'Delete requires a selected saved record')
        browser.tiles[1].onclick(browser, browser.tiles[1]); browser.deleteButton.onclick(browser)
        T.equal(#deleted, 0, 'first click only arms confirmation')
        browser.search:setText('beta')
        T.equal(browser.deleteArmedID, nil, 'filtering away the record cancels its deletion confirmation')
        browser.tiles[1].onclick(browser, browser.tiles[1]); browser.deleteButton.onclick(browser)
        T.equal(#deleted, 0, 'new selection needs its own confirmation')
        browser.deleteButton.onclick(browser)
        T.equal(deleted[1], 'b', 'confirmation deletes only the reviewed record')
        T.equal(#browser.visibleRows, 0, 'deleted record disappears immediately from current results')
        T.falsy(browser.confirm.enabled, 'deleted stale selection cannot be loaded')
        browser:Show({ mode = 'outfit', items = records })
        T.falsy(browser.deleteButton.visible, 'outfit catalogs do not expose saved-record deletion')
    end)

    T.test("npc_authoring_edit_binding", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, Session, Adapter, Model, IDs = F.T, F.Session, F.Adapter, F.Model, F.TID
        local session = Session.New({ sessionSeed = 42, context = F.context('Family', false, 'straight') })
        session:Reconcile({ IDs.FRIEND, IDs.BROTHER }, session:GetContext())
        local adapter = Adapter.New(session, IDs.FRIEND)
        PNC.UniqueNPCAppearanceUI = { Internal = { Appearance = PNC.Identity.Appearance } }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Options_Core.lua')
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Options_Catalog.lua')
        ISPNCUniqueNPCAppearanceWindow = { Internal = PNC.UniqueNPCAppearanceUI.Internal }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Editing.lua')
        ISPNCNPCAuthoringEditor = { Internal = { Model = Model, UI = {}, tr = function(_, fallback) return fallback end } }
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Preview.lua')
        local parent = setmetatable({ presentationAdapter = adapter }, { __index = ISPNCNPCAuthoringEditor })
        local appearance = setmetatable({ parentEditor = parent, draft = adapter:BuildDraft() }, { __index = ISPNCUniqueNPCAppearanceWindow })
        parent.draft, parent.appearanceTab = appearance.draft, appearance
        local rebinds = 0
        function parent:fieldCapability(id) return self.presentationAdapter:FieldCapability(id) end
        function parent:refreshFromAdapter()
            rebinds = rebinds + 1
            self.draft = self.presentationAdapter:BuildDraft(); self.appearanceTab.draft = self.draft
        end
        function parent:commitAdapterDraft()
            local changed, reason = self.presentationAdapter:CommitDraft(self.appearanceTab.draft)
            if changed then self:refreshFromAdapter() end
            return changed, reason
        end
        function appearance:syncFromDraft() end -- Native widget paint boundary.
        for _, tone in ipairs({ 'tone:1', 'tone:5', 'tone:2' }) do
            appearance:onSkinModeChanged({ selected = 1, options = { { data = tone } } })
            local expected = PNC.UniqueNPCAppearanceUI.Internal.skinTextureForTone(tone, parent.draft.isFemale)
            local _, value = F.Blueprint.Get(session:GetBlueprint(IDs.FRIEND), 'appearance.skinTexture')
            T.equal(value, expected, 'native skin selector commits through the real canonical adapter')
            T.equal(appearance.draft.identity.survivor.skinTexture, expected, 'rebound displayed draft matches accepted skin value')
        end
        T.equal(rebinds, 3, 'each accepted skin selection rebinds once')
        parent.presentationAdapter = Adapter.New(session, IDs.BROTHER)
        parent:refreshFromAdapter()
        local before = F.Blueprint.Fingerprint(session:GetBlueprint(IDs.BROTHER))
        T.falsy(appearance:onSkinModeChanged({ selected = 1, options = { { data = 'tone:5' } } }), 'a stale locked skin callback is rejected')
        T.equal(F.Blueprint.Fingerprint(session:GetBlueprint(IDs.BROTHER)), before, 'family skin selection cannot mutate inherited data')
        T.equal(appearance.draft.identity.survivor.skinTexture, 'MaleBody03', 'inherited skin remains displayed')
        -- The adapter validates the entire edit before its one session mutation.
        local candidate = parent.presentationAdapter:BuildDraft()
        candidate.identity.survivor.forename = 'Changed'
        candidate.skillLevels = { unknown = -1 }
        local changed, reason = parent.presentationAdapter:CommitDraft(candidate)
        T.falsy(changed, 'invalid multi-field edits fail atomically')
        T.truthy(reason, 'invalid edits explain the rejection')
        T.equal(F.Blueprint.Fingerprint(session:GetBlueprint(IDs.BROTHER)), before, 'invalid candidate cannot partially rename the companion')
    end)

    T.test("npc_authoring_explorer_initialization", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local Catalog = T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local browser = ISPNCNPCAuthoringItemExplorer:new(0, 0, 1, 1)
        T.equal(browser.options, nil, 'native explorer starts without a browsing session')
        browser:onResize() -- Native callbacks may also arrive before child creation.
        browser:initialise(); browser:instantiate()
        for _, size in ipairs({ { 1, 1 }, { 96, 128 }, { 1060, 620 } }) do
            browser.width, browser.height = size[1], size[2]
            browser:onResize()
            T.equal(browser.options, nil, 'idle resizing never invents browsing options')
        end
        T.equal(#browser.tiles, 0, 'opening the host does not allocate a hidden page of item tiles')
        local editor = F.Class:new(0, 0, 1060, 700, { mode = 'companion', uiScale = 1 })
        editor:initialise(); editor:instantiate(); editor:onResponsiveLayout()
        T.equal(editor.itemExplorer.options, nil, 'real host layout safely resizes its idle explorer during startup')
        T.falsy(editor.itemExplorer.visible, 'idle explorer remains hidden')
        local deleted = 0
        browser:Show({ mode = 'preset', items = { { id = 'example', label = 'Example', search = 'example' } },
            onDelete = function() deleted = deleted + 1; return true end, reloadItems = function() return {} end })
        T.truthy(browser.visible, 'a later explicit Show still opens normally')
        T.truthy(browser.confirm.width > 0, 'configured browsing lays out normal actions')
        browser.tiles[1].onclick(browser, browser.tiles[1])
        browser.deleteButton.onclick(browser); T.equal(deleted, 0, 'initialization repair retains explicit deletion confirmation')
        browser.deleteButton.onclick(browser); T.equal(deleted, 1, 'configured delete action still executes once')
        browser:Hide(); browser:onResize()
        T.falsy(browser.visible, 'resizing a dismissed session does not reopen it')
        local passes, previews, items = 0, 0, {}
        for index = 1, 60 do
            local source = index <= 50 and 'Base' or 'Mod'
            items[index] = { id = 'item' .. index, label = 'Item ' .. index,
                source = source, category = source == 'Base' and 'Tools' or 'Clothing',
                search = source:lower() .. ' item' .. index }
        end
        function Catalog.Items()
            passes = passes + 1
            return items
        end
        browser:Show({ initialID = 'item55', preview = function()
            previews = previews + 1
            return { key = 'selected' }
        end })
        T.equal(passes, 1, 'opening with an initial selection scans the catalog once')
        T.equal(browser.offset, 48, 'initial selection still locates the correct page')
        T.equal(browser:currentSelection().id, 'item55')
        T.equal(previews, 1, 'initial selection builds a single portrait')
        browser.previous.onclick(browser)
        T.equal(passes, 1, 'paging reuses the filtered results')
        T.equal(previews, 1, 'paging does not generate portraits for unselected rows')
        browser.sources.onmousedown(browser, { value = 'Mod' })
        T.equal(browser.total, 10, 'source filtering narrows the page')
        T.equal(browser.categories.items[2].item.value, 'Clothing', 'categories follow the active source')
        T.equal(passes, 1, 'changing source reuses collected matches')
        browser.search:setText('base')
        T.equal(passes, 2, 'search edits scan once')
        T.equal(browser.source, nil, 'search clears unavailable sources')
        T.equal(browser.total, 50, 'results use the fallback source immediately')
        T.equal(browser.categories.items[2].item.value, 'Tools', 'fallback source restores matching categories')
        T.equal(previews, 1, 'search does not request portraits for unselected rows')
        browser.refreshButton.onclick(browser)
        T.equal(passes, 3, 'manual refresh invalidates previously collected matches')
    end)

    T.test("npc_authoring_explorer_layout", function()
        -- uses shared kernel T
        local F = require("tests/support/pnc_authoring_ui")()
        local count = 0
        local items = {}
        for i = 1, 260 do
            local n = i
            items[i] = { getFullName = function() return 'Base.Item' .. n end,
                getDisplayName = function() return 'Very long modded display name ' .. n end,
                getObsolete = function() return false end, isHidden = function() return false end,
                getDisplayCategory = function() return 'Tools' end, getModuleName = function() return 'Base' end,
                getNormalTexture = function() return nil end }
        end
        getAllItems = function() return { size = function() return #items end, get = function(_, n) return items[n + 1] end } end
        PNC.Equipment = { NormalizeLoadoutSpec = function(value) return value end,
            CreateItem = function() count = count + 1 end }
        PNC.UniqueNPCAppearanceUI.Internal.locations = function() return { 'Hat', 'Pants' } end
        PNC.UniqueNPCAppearanceUI.Internal.itemOptions = function() return { { id = 'Base.Item1', label = 'Example' } } end
        T.load('ProjectHoomans', 'client', 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringCatalog.lua')
        local e = F.Class:new(0, 0, 1000, 620, { mode = 'debug', uiScale = 1 })
        e:initialise(); e:instantiate(); e:refreshLoadoutPage()
        T.truthy(#e.slotTiles > 0, 'supported equipment is shown as tiles')
        T.equal(count, 0, 'equipment overview does not instantiate the catalog')
        local explorer = e.itemExplorer
        local function inside(c, width, height, message)
            if c.visible then T.truthy(c.x >= 0 and c.y >= 0 and c.x + c.width <= width + 1
                and c.y + c.height <= height + 1, message) end
        end
        for _, scale in ipairs({ 1, 1.25, 1.5 }) do
            getTextManager = function() return { getFontHeight = function() return math.floor(18 * scale) end } end
            for _, size in ipairs({ { 780, 420 }, { 1060, 620 }, { 1540, 900 } }) do
                e.width, e.height, e.uiScale = size[1], size[2], scale
                e:onResponsiveLayout()
                for _, part in ipairs({ 'head', 'legs', 'carry' }) do
                    e.loadoutPart = part; e:onResponsiveLayout()
                    for _, action in ipairs(e.loadoutParts) do inside(action, e.pages.loadout.width, e.pages.loadout.contentHeight, 'body-part navigation fits scrollable page') end
                    if part == 'carry' then
                        inside(e.carriedPanel, e.pages.loadout.width, e.pages.loadout.contentHeight, 'inventory view fits scrollable page')
                        inside(e.carriedList, e.carriedPanel.width, e.carriedPanel.height, 'inventory list fits its panel at compact/large-font sizes')
                        for _, action in ipairs(e.carriedActions) do inside(action, e.carriedPanel.width, e.carriedPanel.height, 'inventory actions fit their panel') end
                    end
                end
                for scope, dice in pairs(e.pageDice) do inside(dice, e.pages[scope].width, e.pages[scope].contentHeight or e.pages[scope].height, 'tab dice stays inside its page') end
                for _, tile in ipairs(e.slotTiles) do
                    inside(tile, e.slotContent.width, e.slotContent.contentHeight, 'slot tile stays inside its scroll content')
                    inside(tile.clear, e.slotContent.width, e.slotContent.contentHeight, 'clear action stays inside slot content')
                end
                explorer:Show({ title = 'Choose item', onChoose = function() return true end })
                T.falsy(explorer.contextActionButton.visible, 'item browsers never inherit preset-saving controls')
                e:onResponsiveLayout()
                T.falsy(e.tabPanel.visible, 'explorer hides underlying page hit targets')
                T.falsy(e.pageDice.bio.visible, 'tab action cannot change the NPC behind a modal')
                T.falsy(e.roster.visible, 'explorer prevents changing the target behind the picker')
                for _, control in ipairs({ explorer.sources, explorer.categories, explorer.search, explorer.grid,
                    explorer.details, explorer.quantity, explorer.destination, explorer.confirm, explorer.closeButton,
                    explorer.previous, explorer.nextButton, explorer.counter }) do
                    inside(control, explorer.width, explorer.height, 'explorer control stays in viewport')
                end
                for _, tile in ipairs(explorer.tiles) do inside(tile, explorer.grid.width, explorer.grid.contentHeight, 'item tile stays in scroll content') end
                T.equal(explorer.total, 260, 'all modded definitions remain browseable')
                T.near(explorer.confirm.x + explorer.confirm.width / 2, explorer.grid.x + explorer.grid.width / 2, 1, 'single picker action is centered under the item grid')
                explorer.nextButton.onclick(explorer)
                T.equal(explorer.offset, 48, 'Next advances the page')
                explorer:Hide()
                T.truthy(e.tabPanel.visible, 'dismissal restores editor controls')
                for _, mode in ipairs({ 'carry', 'outfit', 'preset' }) do
                    local saves = 0
                    explorer:Show({ mode = mode, items = mode ~= 'carry' and { { id = 'one', label = 'Long catalog entry', search = 'long catalog entry' } } or nil,
                        contextAction = mode == 'preset' and { title = 'Save roster preset...', onClick = function() saves = saves + 1 end } or nil,
                        preview = mode == 'preset' and function(_, index) return { key = 'saved-member:' .. index }, 'Member ' .. index, 2 end or nil,
                        onChoose = function() return true end })
                    if mode == 'preset' then
                        explorer.tiles[1].onclick(explorer, explorer.tiles[1])
                        T.equal(explorer.preview.spec.key, 'saved-member:1', 'preset selection targets the side portrait')
                        explorer.portraitNext.onclick(explorer)
                        T.equal(explorer.preview.spec.key, 'saved-member:2', 'roster next control changes the portrait')
                        explorer.portraitPrevious.onclick(explorer)
                        T.equal(explorer.preview.spec.key, 'saved-member:1', 'roster previous control returns to the first member')
                    end
                    for _, control in ipairs({ explorer.heading, explorer.hint, explorer.sources, explorer.categories,
                        explorer.grid, explorer.details, explorer.quantity, explorer.quantityLabel, explorer.destination,
                        explorer.confirm, explorer.previous, explorer.counter, explorer.nextButton, explorer.contextActionButton,
                        explorer.preview, explorer.portraitPrevious, explorer.portraitNext, explorer.portraitCaption }) do
                        inside(control, explorer.width, explorer.height, 'contextual browser control fits its viewport')
                    end
                    if mode == 'preset' then
                        T.truthy(explorer.search.y >= explorer.contextActionButton.y + explorer.contextActionButton.height,
                            'preset saving reserves its own row above search')
                        explorer.contextActionButton.onclick(explorer)
                        T.equal(saves, 1, 'preset action routes only to its configured callback')
                        explorer:Show({ mode = 'preset', items = {}, contextAction = { title = 'Save roster preset...', onClick = function() saves = saves + 1 end } })
                        explorer.contextActionButton.onclick(explorer)
                        T.equal(saves, 2, 'the first roster can be saved from an empty preset browser')
                        T.falsy(explorer.preview.visible, 'empty/changed selection hides the old NPC portrait')
                        T.falsy(explorer.portraitNext.visible, 'empty selection hides roster navigation')
                    end
                    explorer:Hide()
                end
                for _, group in ipairs(e.attributeGroups) do
                    inside(group.browse, e.pages.attributes.width, e.pages.attributes.contentHeight, 'attribute picker fits its content')
                    inside(group.configured, e.pages.attributes.width, e.pages.attributes.contentHeight, 'grouped configured values fit content')
                end
            end
        end
        local applied = 0
        explorer:Show({ mode = 'carry', items = { { id = 'supply', label = 'Supply', search = 'supply' } },
            onChoose = function(_, quantity, destination)
                T.equal(quantity, 3, 'double-click uses the current quantity')
                T.equal(destination, 'bag', 'double-click uses the current destination')
                applied = applied + 1; return true
            end })
        explorer.quantity:setText('0'); explorer.tiles[1]:onMouseDoubleClick()
        T.equal(applied, 0, 'double-click cannot bypass quantity validation')
        explorer.quantity:setText('3'); explorer.destination:selectData('bag'); explorer.tiles[1]:onMouseDoubleClick()
        T.equal(applied, 1, 'double-click performs the same action as Equip/Add')
        T.falsy(explorer.visible, 'successful double-click dismisses the browser')
        explorer.tiles[1].onclick(explorer, explorer.tiles[1])
        explorer.tiles[1]:onMouseDoubleClick()
        T.equal(applied, 1, 'the trailing native mouse-up/double-click cannot apply twice')
        explorer:Show({ mode = 'worn', items = { { id = 'bad', label = 'Incompatible', search = 'bad' } }, allowed = {},
            onChoose = function() error('incompatible item applied') end })
        explorer.tiles[1]:onMouseDoubleClick()
        T.truthy(explorer.visible, 'double-click cannot bypass slot compatibility')
    end)

    T.test("npc_authoring_form_commit", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        local function copy(value)
            if type(value) ~= 'table' then return value end
            local out = {}; for key, item in pairs(value) do out[key] = copy(item) end; return out
        end
        string.trim = string.trim or function(value) return string.match(value, '^%s*(.-)%s*$') end
        PNC.NPCAuthoring = { Registry = { Copy = copy } }
        PNC.NPCAuthoringEditorProfile.Label = function(id) return id end
        local I = F.Class.Internal
        I.appearanceOptions, I.beardOptions = function() return {} end, function() return {} end
        F.Model.NameParts = function(draft) return draft.identity.survivor.forename, draft.identity.survivor.surname end
        F.Model.BuildBlueprint = function(draft)
            if draft.identity.survivor.forename == 'invalid' then return nil, 'invalid_name' end
            return {}
        end
        T.load('ProjectHoomans', 'client', 'PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Actions.lua')
        local e = F.Class:new(0, 0, 1000, 620, { mode = 'debug', uiScale = 1 })
        function e:syncControls() end -- Populate once, then exercise production sync below.
        e:initialise(); e:instantiate()
        e.syncControls = nil
        function e:refreshConfiguredDetails() end
        function e:refreshLoadoutPage() end
        function e:requestResponsiveLayout() end
        function e:setStatus(reason) self.statusText = reason end
        local previews = 0
        function e:refreshPreview() previews = previews + 1 end
        e.draft.identity.survivor = { forename = 'Robin', surname = 'Tester' }
        e.draft.displayName = 'Robin Tester'
        e:syncControls()
        e.forenameEntry:setText('Riley ')
        T.equal(e.draft.identity.survivor.forename, 'Robin', 'typing does not replace accepted draft')
        e:syncControls()
        T.equal(e.forenameEntry:getText(), 'Riley ', 'production full-form synchronization preserves the pending buffer')
        e.forenameEntry:onCommandEntered()
        T.equal(e.draft.identity.survivor.forename, 'Riley', 'commit validates and normalizes the field')
        T.equal(previews, 1, 'accepted text produces one preview update')
        local accepted = e.draft
        e.forenameEntry:setText('invalid')
        e.forenameEntry:onCommandEntered()
        T.equal(e.draft, accepted, 'rejected candidate leaves accepted draft object untouched')
        T.equal(e.statusText, 'invalid_name', 'rejection reason is surfaced')
        T.equal(e.forenameEntry:getText(), 'invalid', 'rejected text remains editable')
        T.equal(previews, 1, 'invalid candidate cannot reach preview update')
        e.forenameEntry:setText('Recovered')
        e.forenameEntry:onCommandEntered()
        T.equal(e.draft.identity.survivor.forename, 'Recovered', 'correcting invalid text recovers normally')
        T.equal(previews, 2, 'recovery performs one accepted preview update')
        e.presentationMode = 'companion'
        e.presentationAdapter = {}
        e.commitAdapterDraft = function() return false end
        e.draft.identity.survivor.hairModel = nil
        e.draft.identity.survivor.beardModel = nil
        e.draft.authoringClears = {}
        local synced = 0
        function e.appearanceTab:refreshGenderOptions() synced = synced + 1 end
        e:syncControls()
        T.truthy(synced > 0, 'production synchronization also refreshes the visible appearance controls')
        e:pullForm()
        T.falsy(e.draft.authoringClears['appearance.hairModel'], 'unrelated companion commit cannot clear generated hair')
        T.falsy(e.draft.authoringClears['appearance.beardModel'], 'unrelated companion commit cannot clear generated beard')
        e.genderCombo:selectData(true); e:pullForm()
        T.equal(e.draft.isFemale, true, 'editable companion gender is read by the production form commit')
        e.genderCombo:selectData(false); e:pullForm()
        T.equal(e.draft.isFemale, false, 'production form preserves the male false value')
    end)

    T.test("npc_authoring_native_capture", function()
        local F = require('tests/support/pnc_authoring_session')()
        local T, A = F.T, PNC.Identity.Appearance
        local locations = { ['Base.Shorts'] = 'base:shorts', ['Base.Pants'] = 'base:pants' }
        PNC.Equipment = { CreateItem = function(id) return { getBodyLocation = function() return locations[id] end } end }
        BodyLocations = { getGroup = function() return { isExclusive = function(_, left, right) return left ~= right end } end }
        local items = { { type = 'Base.Shorts' }, { type = 'Base.Pants' } }
        local worn = { size = function() return #items end, getItemByIndex = function(_, index) return items[index + 1] end, getLocation = function(_, item) return locations[item.type] end }
        SurvivorDesc = { new = function() return { setFemale = function() end, dressInNamedOutfit = function() end, getWornItems = function() return worn end } end }
        PNC.Inventory.CaptureNativeItem = function(item) return { type = item.type, itemState = { visualTextureChoice = 4 } } end
        local Capture = require 'PNC/Identity/PNC_UniqueNPCOutfitCapture'
        local slots = Capture.Capture('NativeOutfit', false)
        T.equal(slots['base:shorts'], nil, 'later native garment replaces an exclusive prior garment')
        T.equal(slots['base:pants'].itemState.visualTextureChoice, 4, 'native visual state survives conflict reconciliation')
        T.truthy(A.Validate({ slots = slots }), 'materialized outfits remain valid for later skin and name edits')
        T.falsy(A.Validate({ slots = { ['base:shorts'] = { mode = 'item', type = 'Base.Shorts' }, ['base:pants'] = { mode = 'item', type = 'Base.Pants' } } }), 'manual conflicting authored slots remain rejected')
        local draft = F.Model.FromDefinition({ id = 'person', displayName = 'Test Person', isFemale = false, appearance = { slots = slots } })
        draft.runtimeRecord = { inventory = { items = { stale = { type = 'Base.Shorts', wornSlot = 'base:shorts' } } } }
        draft.identity.survivor.skinTexture = 'MaleBody02'; draft.appearanceAuthored.skinTexture = true
        local blueprint, why = F.Model.BuildBlueprint(draft)
        T.truthy(blueprint, why)
        local _, appearance = F.Blueprint.Get(blueprint, 'appearance')
        T.equal(appearance.slots['base:shorts'], nil, 'old preview clothing cannot poison a new skin candidate')
        T.equal(select(2, F.Blueprint.Get(blueprint, 'appearance.skinTexture')), 'MaleBody02', 'skin edit remains serializable')
    end)

    T.test("npc_authoring_native_metrics", function()
        -- uses shared kernel T
        local F = require('tests/support/pnc_authoring_ui')()
        -- Native ISComboBox stores constructor height in baseHeight; its renderer uses
        -- that value for the arrow even when the panel height changes afterward.
        local original = ISComboBox
        ISComboBox = { new = function(_, x, y, w, h)
            local combo = original:new(x, y, w, h)
            combo.baseHeight = h
            return combo
        end }
        local parent = F.Base:new(0, 0, 1, 1)
        local combo = F.Class.Internal.newCombo(parent)
        T.truthy(combo.baseHeight >= 24, 'shared combo starts with a native usable base height')
        for _, height in ipairs({ 28, 37, 48 }) do
            F.UI.Layout.SetBounds(combo, 20, 30, 230, height)
            PNC.NPCAuthoringFields.NativeMetrics(parent)
            T.equal(combo.baseHeight, height, 'native arrow follows the resized input height')
            T.equal((combo.baseHeight - 8) / 2, (combo.height - 8) / 2, 'arrow is centered in current control bounds')
        end
        local label = F.Base:new(0, 0, 1, 1)
        label.originalX = 0
        function label:setName(name) self.name = name; self.x = self.originalX end
        parent:addChild(label)
        F.UI.Layout.SetBounds(label, 240, 12, 200, 28)
        PNC.NPCAuthoringFields.NativeMetrics(parent)
        label:setName('Updated caption')
        T.equal(label.x, 240, 'native setName cannot restore a stale original label position')
        local stepper = PNC.NPCAuthoringFields.Level(parent)
        for n = 0, 10 do stepper:addOptionWithData(tostring(n), n) end
        stepper:selectData(10)
        stepper.buttons[2].onclick(stepper)
        T.equal(stepper.options[stepper.selected].data, 10, 'skill level cannot exceed 10')
        stepper:selectData(0)
        stepper.buttons[1].onclick(stepper)
        T.equal(stepper.options[stepper.selected].data, 0, 'skill level cannot go below 0')
    end)
end)

return T.finish("presence_body.presence_body_echo")
