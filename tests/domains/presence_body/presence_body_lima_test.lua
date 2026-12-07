-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_lima (6 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_lima", function()
    T.test("world_census_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local bodyOne = {
            getOnlineID = function() return 77 end,
            getModData = function() return { PNC_UUID = "npc_one" } end,
            isDead = function() return false end,
        }
        local bodyTwo = {
            getOnlineID = function() return 77 end,
            getModData = function() return { PNC_UUID = "npc_two" } end,
            isDead = function() return false end,
        }
        local bodies = { bodyOne, bodyTwo }

        local zombieList = {
            size = function() return #bodies end,
            get = function(_, index) return bodies[index + 1] end,
        }

        getCell = function()
            return { getZombieList = function() return zombieList end }
        end

        PNC = {
            Const = {
                WORLD_CENSUS_REFRESH_MS = 100,
                WORLD_CENSUS_IDLE_REFRESH_MS = 500,
            },
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix) return tostring(prefix) .. ":generated" end,
                IsManagedNPCBody = function() return true end,
            },
            Network = {
                GetZombieOnlineID = function(zombie)
                    return zombie:getOnlineID()
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/World/PNC_WorldCensus.lua")
        local Census = PNC.WorldCensus
        T.equal(Census.FindByOnlineID(77, 1000), nil,
            "ambiguous online ID fails closed in world census")

        T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/PNC_NameplateBodies.lua")
        local index = PNC.NameplateBodies.Index(zombieList)
        T.equal(index.byOnlineID["77"], false,
            "nameplate index records online-ID collision")
        T.equal(PNC.NameplateBodies.Resolve(index, "npc_one", {
            liveBodyOnlineID = 77,
        }), bodyOne, "nameplate resolver falls back to UUID identity")
    end)

    T.test("world_census", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        local scans = 0
        local zombies = {}
        for i = 1, 25 do
            zombies[i] = {
                isDead = function() return false end,
                getX = function() return i end,
                getY = function() return 0 end,
                getModData = function(self)
                    self.data = self.data or {}
                    return self.data
                end,
            }
        end

        PNC = {
            Const = {
                WORLD_CENSUS_REFRESH_MS = 100,
                WORLD_CENSUS_IDLE_REFRESH_MS = 500,
                SPATIAL_REBUILD_MS = 100,
                SPATIAL_CELL_SIZE = 16,
                PRESENCE_CORPSE = "corpse",
            },
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    return prefix .. "_" .. tostring(scans)
                end,
                IsManagedNPCBody = function() return false end,
                ForEachPlayer = function() end,
            },
            Registry = {
                LiveByID = {},
                ForEach = function() end,
            },
        }

        getCell = function()
            return {
                getZombieList = function()
                    scans = scans + 1
                    return {
                        size = function() return #zombies end,
                        get = function(_, index) return zombies[index + 1] end,
                    }
                end,
            }
        end

        T.load(ROOT .. "World/PNC_WorldCensus.lua")
        T.load(ROOT .. "Spatial/PNC_SpatialIndex.lua")

        T.truthy(PNC.SpatialIndex.Rebuild(now, false) == true,
            "initial spatial rebuild failed")
        T.truthy(scans == 1, "spatial rebuild did not use exactly one census scan")
        T.truthy(#PNC.WorldCensus.GetAll(now, false) == 25,
            "census did not retain loaded zombies")
        T.truthy(scans == 1,
            "second census consumer rescanned inside the refresh window")
        T.truthy(#PNC.SpatialIndex.QueryZombies(8, 0, 16) == 25,
            "census zombies were not indexed")

        now = 1050
        T.truthy(PNC.WorldCensus.Refresh(now, false) == false,
            "census throttle did not hold")
        T.truthy(scans == 1, "throttled census still scanned")

        now = 1499
        T.truthy(PNC.WorldCensus.Refresh(now, false) == false,
            "idle census refreshed before its relaxed interval")
        T.truthy(scans == 1, "idle census performed an early scan")

        now = 1500
        T.truthy(PNC.WorldCensus.Refresh(now, false) == true,
            "census did not refresh after its interval")
        T.truthy(scans == 2, "census refresh scan count is incorrect")
        T.truthy(PNC.SpatialIndex.Rebuild(now, false) == true,
            "spatial index did not consume a newer census generation")
        T.truthy(scans == 2,
            "spatial consumer rescanned an already-fresh census")

        -- Spatial refreshes may run after another census consumer in the same census
        -- generation. Rebuilding player cells must not erase the retained zombie
        -- grid merely because there is no newer zombie snapshot to consume.
        now = 1600
        T.truthy(PNC.SpatialIndex.Rebuild(now, false) == true,
            "spatial refresh with unchanged census generation failed")
        T.truthy(scans == 2,
            "unchanged census generation triggered another engine scan")
        T.truthy(#PNC.SpatialIndex.QueryZombies(8, 0, 16) == 25,
            "unchanged census generation erased the zombie index")
    end)

    T.test("world_effect_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local clock, serial = 1000, 0
        local dirty = 0
        local applied = 0
        local square
        local loadSquare

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        PNC = {
            Core = {
                Now = function() return clock end,
                DeepCopy = copy,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
            },
            Registry = {
                Get = function() return { name = "Tester" } end,
            },
            WorkRepository = {
                State = { byId = {} },
                Load = function() end,
                MarkDirty = function() dirty = dirty + 1 end,
            },
        }

        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if square and x == 10 and y == 20 and z == 0 then
                        return square
                    end
                    return nil
                end,
            }
        end

        Events = {
            LoadGridsquare = { Add = function(fn) loadSquare = fn end },
            OnTick = { Add = function() end },
        }

        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
        local owner = {
            id = "owner:one",
            worldEffect = {
                id = "effect:one", kind = "TEST_EFFECT", state = "PENDING",
                x = 10, y = 20, z = 0, createdAt = clock,
            },
        }

        T.truthy(Effects.RegisterProvider("test", {
            List = function() return { owner } end,
            GetOwnerID = function(value) return value.id end,
            GetEffects = function(value) return { value.worldEffect } end,
            MarkDirty = function() dirty = dirty + 1 end,
        }), "test provider registration")
        T.truthy(Effects.Register("TEST_EFFECT", {
            Apply = function(value, effect)
                if not square then return false, "TARGET_CHUNK_LOADING" end
                value.applied = true
                effect.state = "APPLIED"
                applied = applied + 1
                return true, "APPLIED"
            end,
        }), "test effect registration")

        Effects.RebuildIndex()
        local snapshot = Effects.BuildSnapshot()
        T.equal(snapshot.summary.pending, 1, "pending effect appears in summary")
        T.equal(snapshot.rows[1].endpoints[1].loaded, false,
            "unloaded endpoint is visible in debug snapshot")

        local appliedNow, visited = Effects.Reconcile(clock, nil, 4)
        T.equal(appliedNow, 0, "unloaded effect is not applied")
        T.equal(visited, 1, "bounded retry visits one effect")
        T.equal(owner.worldEffect.attempts, 1,
            "failed world application records an attempt")
        T.equal(owner.worldEffect.lastReason, "TARGET_CHUNK_LOADING",
            "failed world application exposes its reason")

        square = { getX = function() return 10 end,
            getY = function() return 20 end, getZ = function() return 0 end }
        -- The load hook bypasses the old retry backoff because the exact prerequisite
        -- (the target square) has just become available.
        clock = 1500
        T.truthy(loadSquare, "generic load-square hook registered")
        loadSquare(square)
        T.equal(applied, 0, "LoadGridsquare only marks dirty chunk without synchronous apply")
        Effects.Pump(clock)
        T.equal(applied, 1, "server finish Pump drains dirty chunk and applies the effect")
        T.equal(owner.worldEffect.state, "APPLIED",
            "effect reaches the applied state")
        T.truthy(owner.applied, "effect adapter receives its owner")

        local all = Effects.BuildSnapshot({ state = "ALL" })
        T.equal(all.summary.applied, 1, "applied effect remains inspectable")
        T.equal(all.rows[1].state, "APPLIED", "all-state filter exposes applied row")
        T.truthy(dirty > 0, "effect lifecycle marks its provider dirty")

        local lumberOwner = {
            id = "tree:one",
            outputEffect = {
                id = "lumber-output:one", kind = "LUMBER_OUTPUT",
                operation = "LUMBER_OUTPUT", state = "PENDING", phase = "CARRYING",
                sourceMode = "LIVE", deliveryMode = "WORLD_FLOOR",
                lootSource = "vanilla_tree_loot", pickupState = "NPC_INVENTORY",
                x = 10, y = 20, z = 0, quantity = 2, expectedLogYield = 2,
                sourceX = 10, sourceY = 20, sourceZ = 0,
                destinationX = 30, destinationY = 40, destinationZ = 0,
                destinationNodeId = "node:one", destinationStorageId = "storage:one",
                totalQuantity = 3, actualQuantity = 3,
                items = {
                    { fullType = "Base.Log", quantity = 1, delivered = true },
                    { fullType = "Base.Splinters", quantity = 2 },
                },
            },
        }
        T.truthy(Effects.RegisterProvider("lumber", {
            List = function() return { lumberOwner } end,
            GetOwnerID = function(value) return value.id end,
            GetEffects = function(value) return { value.outputEffect } end,
        }), "lumber provider registration")
        local lumberSnapshot = Effects.BuildSnapshot({
            state = "ALL", kind = "LUMBER_OUTPUT",
        })
        T.equal(#lumberSnapshot.rows, 1,
            "lumber output is visible through the world-effects snapshot")
        T.equal(lumberSnapshot.rows[1].actualQuantity, 3,
            "lumber debug row exposes actual captured item quantity")
        T.equal(lumberSnapshot.rows[1].progress, 1,
            "lumber debug row reports delivered item progress")
        T.equal(lumberSnapshot.rows[1].phase, "CARRYING",
            "lumber debug row exposes the delivery phase")
        T.equal(#lumberSnapshot.rows[1].endpoints, 2,
            "lumber debug row exposes floor and stockpile endpoints")
        T.equal(lumberSnapshot.rows[1].endpoints[2].loaded, false,
            "lumber debug row reports an unloaded stockpile endpoint")
    end)

    T.test("world_object_scanner", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 5000
        local gridCalls = 0
        local reservations = {}

        local bedObj = { kind = "bed", id = "bed-1" }
        local sofaObj = { kind = "sofa", id = "sofa-1" }
        local chairObj = { kind = "chair", id = "chair-1" }
        local heaterObj = { kind = "heater", id = "heater-1" }

        local squares = {}
        for x = 40, 60 do
            for y = 40, 60 do
                local objs = {}
                if x == 51 and y == 50 then objs = { bedObj }
                elseif x == 49 and y == 50 then objs = { sofaObj }
                elseif x == 50 and y == 52 then objs = { chairObj }
                elseif x == 52 and y == 51 then objs = { heaterObj }
                end
                squares[tostring(x) .. ":" .. tostring(y)] = {
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return 0 end,
                    isSolid = function() return false end,
                    isSolidTrans = function() return false end,
                    isFree = function() return #objs == 0 end,
                    getObjects = function() return objs end,
                }
            end
        end

        local cell = {
            getGridSquare = function(_, x, y)
                gridCalls = gridCalls + 1
                return squares[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))]
            end,
        }
        getCell = function() return cell end

        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
                    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    return { {
                        x = resource.x,
                        y = resource.y,
                        z = resource.z or 0,
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                        validSpot = true,
                    } }
                end,
            },
            FacilityReservations = {
                IsReserved = function(_, key) return reservations[key] == true end,
                IsResourceAvailable = function(resource)
                    return reservations[tostring(resource.resourceKey or "")] ~= true
                end,
                ByResource = reservations,
            },
        }

        local WorldObjects = T.load("ProjectHoomans", "server",
            "PNC/World/WorldObjects/PNC_WorldObjects.lua")

        -- Replace bed/sofa/seat detectors with lightweight test matchers on the
        -- canonical unified registry.
        WorldObjects.Register("bed", {
            resourceKind = "sleep_surface",
            capability = "sleep",
            sleepSurface = "bed",
            sleepPriority = 100,
            matches = function(_, o) return o and o.kind == "bed" end,
            describe = function(sq, o)
                return {
                    resourceKey = "bed:" .. tostring(o.id),
                    x = sq:getX() + 0.5,
                    y = sq:getY() + 0.5,
                    z = sq:getZ(),
                    object = o,
                }
            end,
        })
        WorldObjects.Register("sofa", {
            resourceKind = "sleep_surface",
            capability = "sleep",
            sleepSurface = "sofa",
            sleepPriority = 50,
            matches = function(_, o) return o and o.kind == "sofa" end,
            describe = function(sq, o)
                return {
                    resourceKey = "sofa:" .. tostring(o.id),
                    x = sq:getX() + 0.5,
                    y = sq:getY() + 0.5,
                    z = sq:getZ(),
                    object = o,
                }
            end,
        })
        WorldObjects.Register("seat", {
            resourceKind = "seating_surface",
            capability = "living",
            matches = function(_, o) return o and o.kind == "chair" end,
            describe = function(sq, o)
                return {
                    resourceKey = "seat:" .. tostring(o.id),
                    x = sq:getX() + 0.5,
                    y = sq:getY() + 0.5,
                    z = sq:getZ(),
                    object = o,
                }
            end,
        })

        local RoamAmbient = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Discovery.lua")

        PNC.AutonomyExecutors = PNC.AutonomyExecutors or {}
        PNC.AutonomyExecutors.RoamingSeat = {
            SEARCH_RADIUS = 6,
            MAX_OBJECTS = 96,
            Internal = {
                facilityResources = function() return PNC.FacilityResources end,
                interactionTargets = function() return PNC.FacilityInteractionTargets end,
                eachObject = function() end,
                isReserved = function(res) return reservations[res.resourceKey] == true end,
                idHash = function() return 0 end,
                distanceTo = function(z, x, y)
                    return PNC.Core.Distance(z:getX(), z:getY(), x, y)
                end,
                AMBIENT_FACILITY_ID = "ambient",
                FLOOR_SCENE_ID = "facility.living.sit",
            },
        }
        T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamingSeat_Discovery.lua")
        local RoamingSeat = PNC.AutonomyExecutors.RoamingSeat

        local npc1 = {
            getX = function() return 50.5 end,
            getY = function() return 50.5 end,
            getZ = function() return 0 end,
        }
        local npc2 = {
            getX = function() return 51.0 end,
            getY = function() return 50.5 end,
            getZ = function() return 0 end,
        }
        local rec1 = { id = "npc-1" }

        -- 1. RoamAmbient scans once and prefers bed (priority 100) over sofa (50).
        gridCalls = 0
        local sleepPick = RoamAmbient.FindSleepSurface(npc1)
        T.truthy(sleepPick, "RoamAmbient finds sleep surface via unified scanner")
        T.equal(sleepPick.resource.resourceKey, "bed:bed-1",
            "bed outranks sofa by priority")
        T.equal(sleepPick.object, bedObj, "live object reference is preserved")
        local callsAfterFirst = gridCalls
        T.truthy(callsAfterFirst > 0, "initial radius scan inspected grid squares")

        -- 2. RoamingSeat in the same spatial bucket reuses the EXACT same scan cache!
        local seatPick = RoamingSeat.FindCandidate(rec1, npc1)
        T.truthy(seatPick, "RoamingSeat finds chair via unified scanner")
        T.equal(seatPick.resource.resourceKey, "seat:chair-1",
            "chair discovered from the same shared spatial-bucket scan")
        T.equal(seatPick.object, chairObj, "chair live object reference preserved")
        T.equal(gridCalls, callsAfterFirst,
            "RoamingSeat performs zero additional grid lookups on shared bucket cache")

        -- 3. Another nearby NPC respects reservations and falls back to sofa without
        --    re-scanning the world!
        reservations["bed:bed-1"] = true
        local sleepPick2 = RoamAmbient.FindSleepSurface(npc2)
        T.truthy(sleepPick2, "second NPC finds unreserved sofa")
        T.equal(sleepPick2.resource.resourceKey, "sofa:sofa-1",
            "reserved bed is skipped in favor of unreserved sofa")
        T.equal(gridCalls, callsAfterFirst,
            "second nearby NPC also reuses the shared spatial-bucket cache")

        -- 4. Adding and removing a custom plug-in object type works cleanly.
        WorldObjects.Register("heater", {
            resourceKind = "heat_source",
            capability = "heat",
            matches = function(_, o) return o and o.kind == "heater" end,
            describe = function(sq, o)
                return {
                    resourceKey = "heater:" .. tostring(o.id),
                    x = sq:getX() + 0.5,
                    y = sq:getY() + 0.5,
                    z = sq:getZ(),
                    object = o,
                }
            end,
        })
        WorldObjects.ClearCache()
        local heatPick = WorldObjects.FindBestInRadius(rec1, npc1, "heat", { radius = 6 })
        T.truthy(heatPick, "new plug-in heater discovered via unified FindBestInRadius")
        T.equal(heatPick.resource.resourceKey, "heater:heater-1",
            "heater resourceKey returned")

        T.equal(WorldObjects.Unregister("heater"), true, "heater unregisters cleanly")
        local missingHeat = WorldObjects.FindBestInRadius(rec1, npc1, "heat", { radius = 6 })
        T.equal(missingHeat, nil, "unregistered heater is no longer returned")
    end)

    T.test("world_unification_perf", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local nowMs = 10000
        local counters = {
            getSquare = 0,
            getObjects = 0,
            getWorldObjects = 0,
        }

        -- 1. Pure MP client guard check: server unification modules must no-op cleanly.
        isServer = function() return false end
        isClient = function() return true end
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return false end,
            },
        }
        PNC = {}
        local originalRequire = require
        require = function(name)
            error("pure MP client required server module: " .. tostring(name))
        end
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemContext.lua")
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemContext_Approach.lua")
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemContext_Objects.lua")
        require = originalRequire
        T.falsy(PNC.WorldItemContext,
            "pure MP client must not initialize PNC.WorldItemContext")

        -- 2. Server-authoritative multi-subsystem cache sharing + surgical invalidation.
        isServer = function() return true end
        isClient = function() return false end
        getTimestampMs = function() return nowMs end
        SafeHouse = {
            _list = {},
            getSafehouseList = function() return SafeHouse._list end,
        }

        local grid = {}
        local function sqKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z or 0)
        end

        local function makeMockItem(id, fullType, isFood)
            return {
                getID = function() return id end,
                getFullType = function() return fullType end,
                getDisplayName = function() return fullType end,
                getName = function() return fullType end,
                getCategory = function() return isFood and "Food" or "Item" end,
                IsFood = function() return isFood == true end,
                getHungChange = function() return isFood and -20 or 0 end,
                isRotten = function() return false end,
                isPoison = function() return false end,
                isBurnt = function() return false end,
                isFavorite = function() return false end,
                isEquipped = function() return false end,
            }
        end

        local function makeJavaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function makeContainer(items)
            local jlist = makeJavaList(items)
            return {
                getItems = function() return jlist end,
            }
        end

        local function makeSquare(x, y, z)
            z = z or 0
            local sq = {
                x = x, y = y, z = z,
                _objects = {}, _corpses = {}, _worldObjects = {},
            }
            function sq:getX() return self.x end
            function sq:getY() return self.y end
            function sq:getZ() return self.z end
            function sq:isSolid() return false end
            function sq:isSolidTrans() return false end
            function sq:isFree() return true end
            function sq:getObjects()
                counters.getObjects = counters.getObjects + 1
                return self._objects
            end
            function sq:getStaticMovingObjects() return self._corpses end
            function sq:getWorldObjects()
                counters.getWorldObjects = counters.getWorldObjects + 1
                return self._worldObjects
            end
            grid[sqKey(x, y, z)] = sq
            return sq
        end

        local mockCell = {
            getGridSquare = function(_, x, y, z)
                counters.getSquare = counters.getSquare + 1
                return grid[sqKey(math.floor(x), math.floor(y), math.floor(z or 0))]
            end,
        }
        function getCell() return mockCell end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        PNC = {
            Core = {
                Now = function() return nowMs end,
                Distance = function(ax, ay, bx, by)
                    local dx, dy = (bx - ax), (by - ay)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = {},
            ConvoEngine = {},
        }

        local Context = T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemContext.lua")
        local Locator = T.load("ProjectHoomans", "server", "PNC/World/PNC_NearbyResourceLocator.lua")
        local Water = T.load("ProjectHoomans", "server", "PNC/World/PNC_NearbyWaterService.lua")
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects.lua")
        local WorkOutput = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkOutputService.lua")

        -- Build a 25x25 town grid (625 squares) with food containers, water sink, beat object, floor items.
        for y = 100, 124 do
            for x = 100, 124 do
                makeSquare(x, y, 0)
            end
        end

        local pantrySq = grid[sqKey(114, 112, 0)]
        local soup = makeMockItem("soup-1", "Base.CannedSoup", true)
        pantrySq._objects[#pantrySq._objects + 1] = {
            getObjectName = function() return "Container" end,
            getSprite = function() return { getName = function() return "furniture_shelving_01_1" end } end,
            getID = function() return 101 end,
            getContainer = function() return makeContainer({ soup }) end,
            getContainerCount = function() return 1 end,
            getContainerByIndex = function() return makeContainer({ soup }) end,
        }

        local sinkSq = grid[sqKey(113, 112, 0)]
        local cleanSink = {
            _tag = "clean_sink",
            getObjectName = function() return "Sink" end,
            getSprite = function() return { getName = function() return "appliances_plumbing_01_1" end } end,
            getID = function() return 202 end,
            hasFluid = function() return true end,
            getFluidAmount = function() return 10000 end,
            getFluidCapacity = function() return 10000 end,
            getFluidContainer = function()
                return { isEmpty = function() return true end, isWaterOnlySource = function() return true end }
            end,
            isTaintedWater = function() return false end,
            transferFluidTo = function(_, _, amount) return amount end,
        }
        sinkSq._objects[#sinkSq._objects + 1] = cleanSink

        local outputSq = grid[sqKey(112, 113, 0)]
        local plankItem = makeMockItem("plank-1", "Base.Plank", false)
        local floorPlankWO = { getItem = function() return plankItem end }
        outputSq._worldObjects[#outputSq._worldObjects + 1] = floorPlankWO

        local npcBodies = {}
        for i = 1, 10 do
            local bx, by = 112.5, 112.5
            npcBodies[i] = {
                getX = function() return bx end,
                getY = function() return by end,
                getZ = function() return 0 end,
            }
        end
        PNC.Registry = {
            GetLiveZombie = function(id)
                local idx = tonumber(string.match(tostring(id), "%d+")) or 1
                return npcBodies[idx] or npcBodies[1]
            end,
        }

        -- Setup SemanticBeats world-object hook
        local Beats = PNC.ConvoEngine.DialogueBeats
        local startedThreads = 0
        Beats.FindCalmSpeakerNearPlayer = function()
            return { id = "npc-1", x = 112.5, y = 112.5, z = 0 }, nil
        end
        Beats.StartThread = function()
            startedThreads = startedThreads + 1
        end
        Beats.RegisterObjectBeatHook("test-sink-remark", {
            priority = 50,
            cooldownMs = 1000,
            maxDistance = 3,
            matches = function(obj) return obj == cleanSink end,
            evaluate = function() return { opening = { semantic = "beat.sink" } } end,
        })

        Context.InvalidateCache()
        Context.Cache.ResetStats()
        Context.ResetMetrics()

        -- Pass 1 (warms r=4 neighborhood via multi-subsystem queries)
        local itemCand = Context.FindBestCandidate({ id = "npc-1", x = 112.5, y = 112.5, z = 0 }, {
            radius = 6,
            filter = { categories = { food = true } },
        })
        T.equal(itemCand.item, soup, "WorldItemContext locates food container")

        local objCand = Context.FindBestObject(npcBodies[1], {
            radius = 6,
            accept = function(c) return c.object == cleanSink end,
        })
        T.equal(objCand.object, cleanSink, "WorldItemContext.FindBestObject locates water sink")

        local beatOk, beatHookId = Beats.CheckNearbyWorldObjects(nowMs)
        T.truthy(beatOk, "SemanticBeats discovered sink via shared WorldItemContext cache")
        T.equal(beatHookId, "test-sink-remark", "SemanticBeats matched registered object hook")
        T.equal(startedThreads, 1, "SemanticBeats started dialogue thread once")

        local firstLocItem = Locator.Find(npcBodies[1], {
            radius = 4,
            cacheKey = "warm:1",
            accept = function(e) return e.item == soup end,
        })
        T.truthy(firstLocItem and firstLocItem.item == soup, "first Locator.Find locates food")

        -- Pass 2: 10 concurrent NPCs querying NearbyResourceLocator + NearbyWaterService + FindBestCandidate
        -- + WorkOutput at the same timestamp -> must hit warm buckets with ZERO raw getGridSquare/getObjects!
        local callsBeforeWarm = {
            getSquare = counters.getSquare,
            getObjects = counters.getObjects,
            getWorldObjects = counters.getWorldObjects,
        }
        local statsBeforeWarm = Context.Cache.GetStats()

        local t0 = os.clock()
        for i = 1, 10 do
            local rec = { id = "npc-" .. tostring(i), x = 112.5, y = 112.5, z = 0 }
            local locItem = Locator.Find(npcBodies[i], {
                radius = 4,
                accept = function(e) return e.item == soup end,
            })
            T.truthy(locItem and locItem.item == soup, "NearbyResourceLocator.Find shares cache for food")

            local locSink = Locator.FindObject(npcBodies[i], {
                radius = 4,
                accept = function(e) return e.object == cleanSink end,
            })
            T.truthy(locSink and locSink.object == cleanSink, "NearbyResourceLocator.FindObject shares cache for sink")

            local waterSrc = Water.FindAt(rec, 113, 112, 0)
            T.truthy(waterSrc and waterSrc.object == cleanSink, "NearbyWaterService.FindAt hits cached sink")

            local approach = Water.BuildApproach(rec, waterSrc)
            T.truthy(approach ~= nil, "NearbyWaterService.BuildApproach builds walkable tile via shared helper")

            local preDrop = WorkOutput.CaptureGroundOutput(outputSq, nil, nil, { snapshotOnly = true })
            T.truthy(preDrop[floorPlankWO], "WorkOutputService inspects cached worldObjects on output tile")
        end
        local warmElapsedMs = (os.clock() - t0) * 1000
        local statsAfterWarm = Context.Cache.GetStats()

        T.equal(counters.getSquare - callsBeforeWarm.getSquare, 0,
            "warm cross-subsystem pass issued zero extra cell:getGridSquare calls")
        T.equal(counters.getObjects - callsBeforeWarm.getObjects, 0,
            "warm cross-subsystem pass issued zero extra square:getObjects calls")
        T.equal(counters.getWorldObjects - callsBeforeWarm.getWorldObjects, 0,
            "warm cross-subsystem pass issued zero extra square:getWorldObjects calls")
        T.truthy(statsAfterWarm.hits > statsBeforeWarm.hits,
            "shared bucket cache recorded cross-subsystem hits (" .. tostring(statsAfterWarm.hits - statsBeforeWarm.hits) .. ")")
        T.truthy(warmElapsedMs < 150,
            "50 warm multi-subsystem queries completed in <150ms (got " .. string.format("%.2fms", warmElapsedMs) .. ")")

        -- 3. Surgical invalidation: ClearSquare clears ONLY the target square.
        local sqBeforeClear = counters.getSquare
        Context.ClearSquare(mockCell, 113, 112, 0)

        -- Reading neighbor (112, 112) stays cached (0 getGridSquare calls)
        Context.GetSquareSnapshot(mockCell, 112, 112, 0, nowMs)
        T.equal(counters.getSquare, sqBeforeClear,
            "ClearSquare leaves untouched neighboring squares cached")

        -- Reading dirty (113, 112) fetches fresh square (exactly 1 getGridSquare call)
        Context.GetSquareSnapshot(mockCell, 113, 112, 0, nowMs)
        T.equal(counters.getSquare, sqBeforeClear + 1,
            "ClearSquare forces fresh read on the single cleared square only")

        -- 4. Special object (GlobalObject) parity when routed through WorldItemContext
        local specialMarker = { getID = function() return 999 end }
        local specialFound = Locator.FindObject(npcBodies[1], {
            radius = 0,
            specialObject = function(sq)
                if sq == grid[sqKey(112, 112, 0)] then
                    return { object = specialMarker, source = "global_test", key = "global@112:112:0" }
                end
                return nil
            end,
            accept = function(c) return c.source == "global_test" end,
        })
        T.truthy(specialFound and specialFound.object == specialMarker,
            "NearbyResourceLocator.FindObject -> WorldItemContext preserves GlobalObject specialObject hook")

        print(string.format("[UNIFIED PERF] 50 warm cross-subsystem queries: %.2fms, cacheHitsDelta=%d, warmGridCalls=0",
            warmElapsedMs, statsAfterWarm.hits - statsBeforeWarm.hits))
    end)

    T.test("psychopatz_preview", function()
        -- Contract smoke test for the reusable PsychopatzCore preview kernel.
        -- This deliberately avoids Hoomans perception modules so the Core lifecycle
        -- can be verified in isolation.
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({ { "PsychopatzCore", "client" } })

        PsychopatzCore = {}

        local function event()
            local value = { adds = {}, removes = {} }
            value.Add = function(callback)
                value.adds[#value.adds + 1] = callback
            end
            value.Remove = function(callback)
                value.removes[#value.removes + 1] = callback
            end
            return value
        end

        Events = {
            OnPreUIDraw = event(),
            OnMainMenuEnter = event(),
        }

        local Preview = T.load("PsychopatzCore", "client",
            "PsychopatzCore/Preview/PC_Preview.lua")
        local providerID = "test.preview"
        local refreshCount = 0
        local source
        local providerDefinition = {
            id = providerID,
            source = "preview smoke test",
            title = "Preview smoke test",
            refreshSnapshot = function()
                refreshCount = refreshCount + 1
                return source
            end,
            getSettings = function()
                return { showObjects = true, showZones = true }
            end,
            getSettingsRevision = function() return 1 end,
            objectVisible = function(record, settings)
                return settings.showObjects == true and record.tags
                    and record.tags.target == true
            end,
            objectPriority = function() return 25 end,
            objectColor = function()
                return { r = 0.2, g = 0.9, b = 0.4, a = 0.8 }
            end,
            zoneVisible = function(record, settings)
                return settings.showZones == true and record.tags
                    and record.tags.camp == true
            end,
            zoneColor = function()
                return { r = 0.9, g = 0.5, b = 0.1, a = 0.3 }
            end,
            tooltipLines = function(record)
                return record.details or {}
            end,
            layers = {
                {
                    id = "objects",
                    kind = "object",
                    settingKey = "showObjects",
                    tag = "target",
                    priority = 25,
                },
                {
                    id = "zones",
                    kind = "zone",
                    settingKey = "showZones",
                    tag = "camp",
                    priority = 10,
                },
            },
        }

        local registered, provider = Preview.RegisterProvider(providerDefinition)
        T.truthy(registered, "Core accepts a valid preview provider")
        T.equal(provider.id, providerID, "provider registration returns normalized ID")
        T.truthy(Preview.GetProvider(providerID), "provider is discoverable by ID")
        T.falsy(Preview.GetSession(providerID),
            "provider registration does not allocate a render session")
        T.falsy(Preview.IsHookInstalled(),
            "provider registration does not install a frame hook")
        T.equal(#Events.OnPreUIDraw.adds, 0,
            "idle provider registration performs no native event work")
        T.truthy(Preview.HasRenderableLayers(providerID, {
            showObjects = true, showZones = false,
        }), "enabled object layer is renderable")

        source = {
            status = "READY",
            source = "local snapshot",
            objects = {
                {
                    x = "12", y = 18, z = 0,
                    tags = { target = true },
                    details = { "target detail" },
                    runtimeObject = function() return "must not cross boundary" end,
                },
            },
            zones = {
                {
                    kind = "room",
                    label = "bedroom",
                    roomBounds = { minX = 10, minY = 16, maxX = 14, maxY = 20,
                        z = 0 },
                    tags = { camp = true },
                },
            },
        }

        local refreshed = Preview.Refresh(providerID)
        T.equal(refreshCount, 1,
            "refresh callback runs only from the explicit refresh API")
        T.equal(refreshed.status, "READY",
            "explicit refresh stores a normalized snapshot")
        T.equal(#Events.OnPreUIDraw.adds, 0,
            "explicit refresh still leaves the render hook dormant")

        local normalized = Preview.NormalizeSnapshot(source, providerID)
        T.equal(normalized.status, "READY", "snapshot status is preserved")
        T.equal(normalized.providerID, providerID,
            "snapshot receives its provider identity")
        T.equal(normalized.objects[1].x, 12,
            "snapshot coordinates are normalized to numbers")
        T.falsy(normalized.objects[1].runtimeObject,
            "snapshot boundary strips runtime functions")
        T.equal(normalized.zones[1].x, 12,
            "bounds-only zones receive a derived anchor")
        T.equal(normalized.zones[1].y, 18,
            "bounds-only zone anchor preserves its center")

        local stored = Preview.SetSnapshot(providerID, source)
        T.equal(stored.status, "READY", "Core stores a normalized snapshot")
        T.equal(#Events.OnPreUIDraw.adds, 0,
            "snapshot refresh alone does not install a frame hook")
        T.truthy(Preview.GetSnapshot(providerID),
            "stored snapshot is available to the session")

        local enabled = Preview.SetEnabled(providerID, true)
        T.truthy(enabled, "enabling a preview session succeeds")
        T.truthy(Preview.IsHookInstalled(),
            "render hook starts only after explicit enable")
        T.equal(#Events.OnPreUIDraw.adds, 1,
            "Core installs one shared frame callback")
        T.equal(#Events.OnMainMenuEnter.adds, 1,
            "Core installs one lifecycle reset callback")

        local sameEnabled = Preview.SetEnabled(providerID, true)
        T.truthy(sameEnabled, "re-enabling an active session is harmless")
        T.equal(#Events.OnPreUIDraw.adds, 1,
            "re-enabling does not duplicate the frame callback")

        local disabled = Preview.SetEnabled(providerID, false)
        T.falsy(disabled, "disabling a preview session succeeds")
        T.falsy(Preview.IsHookInstalled(),
            "disabling removes the shared frame hook")
        T.equal(#Events.OnPreUIDraw.removes, 1,
            "Core removes the frame callback")
        T.equal(#Events.OnMainMenuEnter.removes, 1,
            "Core removes the lifecycle callback")
        T.falsy(Preview.GetSnapshot(providerID),
            "disabling releases the retained snapshot")

        Preview.UnregisterProvider(providerID)
        T.falsy(Preview.GetProvider(providerID),
            "unregister removes the provider definition")
    end)
end)

return T.finish("presence_body.presence_body_lima")
