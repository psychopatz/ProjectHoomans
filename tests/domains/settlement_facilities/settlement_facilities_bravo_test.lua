-- Consolidated ProjectHoomans domain test suite: settlement_facilities/settlement_facilities_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("settlement_facilities.settlement_facilities_bravo", function()
    T.test("building_stockpile_action", function()
        -- uses shared kernel T
        PsychopatzCore = { UI = {} }
        local CoreRegistry = T.load("PsychopatzCore", "client",
            "PsychopatzCore/UI/PsychopatzCommandHubRegistry.lua")
        package.preload["PsychopatzCore/UI/PsychopatzCommandHub"] = function()
            return { Registry = CoreRegistry, Trace = function() end }
        end
        package.preload["PNC/Core/Settlement/PNC_FacilityState"] = function()
            return {
                IsBuilt = function(facility)
                    return facility and facility.constructionState == "BUILT"
                end,
                -- Mirrors the shared module: a missing state means already built.
                ConstructionState = function(facility)
                    local value = facility and facility.constructionState
                    if value == nil or tostring(value) == "" then return "BUILT" end
                    return tostring(value)
                end,
            }
        end

        local beginBuild
        package.preload["PNC/UI/SettlementManagement/PNC_SettlementManagement_FacilityActions"] = function()
            return {
                BeginBuild = function(window, definitionId)
                    beginBuild = { window = window, definitionId = definitionId }
                    return true
                end,
            }
        end

        local playerInventory = {
            getItemsFromType = function(_, fullType)
                return {
                    size = function()
                        return fullType == "Base.Money" and 1 or 0
                    end,
                }
            end,
        }
        function getSpecificPlayer()
            return { getInventory = function() return playerInventory end }
        end

        PNC = {
            CommandHub = {},
            FacilityDefinitions = {
                Get = function(id)
                    if id ~= "stockpile" then return nil end
                    return {
                        buildCosts = {
                            { fullType = "Base.Money", amount = 1 },
                        },
                    }
                end,
            },
        }
        local Registry = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_Registry.lua")

        local snapshot = {}
        PNC.ColonyManagementClient = {
            ReadSnapshot = function() return { snapshot = snapshot } end,
        }

        local stockpile = Registry.Get("stockpile")
        local building = Registry.Get("base")
        T.truthy(stockpile, "stockpile bootstrap is not registered on the hub")
        T.truthy(stockpile.onClick, "stockpile bootstrap has no hub action")
        T.truthy(building, "base category is missing")

        T.truthy(Registry.IsVisible(stockpile),
            "stockpile bootstrap disappeared without a settlement")
        T.falsy(Registry.IsEnabled(stockpile),
            "stockpile bootstrap enabled without a colony base")

        snapshot = {
            colony = { id = "colony-1" },
            settlement = { facilities = {} },
        }
        T.truthy(Registry.IsVisible(stockpile),
            "stockpile bootstrap disappeared before being built")
        T.truthy(Registry.IsEnabled(stockpile),
            "stockpile bootstrap did not enable with a colony base")
        T.truthy(Registry.IsEnabled(building),
            "Base did not open before a stockpile existed")

        local owner = {}
        local handled = stockpile.onClick(stockpile, owner)
        T.truthy(handled, "hub stockpile button did not start the build workflow")
        T.equal(beginBuild.window, owner,
            "hub stockpile button did not pass the hub as selector owner")
        T.equal(beginBuild.definitionId, "stockpile",
            "hub stockpile button did not use the stockpile definition")

        -- A stockpile record that is only PLANNED and idle must keep the bootstrap
        -- button: the FACILITIES tab never lists the stockpile, so hiding the button
        -- left a stuck stockpile with no rebuild path at all (a soft-lock).
        snapshot = {
            colony = { id = "colony-1" },
            settlement = { facilities = {
                { definitionId = "stockpile", constructionState = "PLANNED" },
            } },
        }
        T.truthy(Registry.IsVisible(stockpile),
            "planned stockpile hid its own rebuild path")
        T.falsy(PNC.CommandHub.Gates.GetBaseAndStockpileStatus().hasStockpile,
            "planned stockpile was reported as usable storage")

        -- Work in flight hides the button; it is already being handled.
        snapshot.settlement.facilities[1].constructionState = "RECONSTRUCTING"
        T.falsy(Registry.IsVisible(stockpile),
            "stockpile being reconstructed still offered a second build")

        snapshot.settlement.facilities[1].constructionState = "BUILT"
        local status = PNC.CommandHub.Gates.GetBaseAndStockpileStatus()
        T.truthy(status.hasStockpile, "built stockpile was not recognized")
        T.truthy(Registry.IsEnabled(building),
            "building safeguard did not enable after stockpile completion")
        T.falsy(Registry.IsVisible(stockpile),
            "stockpile bootstrap remained visible after being built")

        local buildingTabSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")
        T.falsy(string.find(buildingTabSource, '"build_stockpile"', 1, true),
            "stockpile bootstrap leaked back into the Building child UI")
    end)

    T.test("building_tab_selection", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })
        T.stubClientUI()

        package.preload["ISUI/ISTextEntryBox"] = function()
            return true
        end

        local function newList()
            local list = { items = {}, selected = 0, yScroll = 0 }
            function list:clear()
                self.items = {}
                self.selected = 0
                self.yScroll = 0
            end
            function list:addItem(name, item)
                self.items[#self.items + 1] = { text = name, item = item }
            end
            function list:selectedRow()
                local entry = self.items[self.selected or 0]
                return entry and entry.item or nil
            end
            return list
        end

        ISPsychopatzInventoryList = {
            new = function() return newList() end,
        }
        package.preload["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"] = function()
            return ISPsychopatzInventoryList
        end
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return { Probe = function() return {} end }
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingPlacement"] = function()
            return { Cancel = function() end }
        end

        PNC = { Client = {} }
        local Building = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")

        local recipes = {
            { objectInfoName = "WallA", recipeKey = "WallA", displayName = "Wall A",
                category = "Carpentry", materials = {} },
            { objectInfoName = "WallB", recipeKey = "WallB", displayName = "Wall B",
                category = "Carpentry", materials = {} },
            { objectInfoName = "Fence", recipeKey = "Fence", displayName = "Fence",
                category = "Outdoors", materials = {} },
        }
        local queue = {
            { id = "order-a", displayName = "Wall A", percent = 40,
                status = "WORKING", materials = {
                    { itemTypes = { "Base.Plank" }, amount = 2, available = 2,
                        ready = true },
                } },
            { id = "order-b", displayName = "Wall B", percent = 10,
                status = "QUEUED", materials = {} },
        }

        local window = {
            tab = "building", buildCategory = "ALL",
            buildCategoryList = newList(), buildRecipeList = newList(),
            buildQueueList = newList(), buildMaterialList = newList(),
        }
        Building.Rebuild(window, { building = { recipes = recipes, queue = queue } })

        window.buildCategory = "Carpentry"
        window.buildCategoryList.selected = 2
        window.buildSelectedRecipe = recipes[2]
        window.buildRecipeList.selected = 2
        window.buildRecipeList.yScroll = 64
        window.buildQueueList.selected = 1
        window.buildQueueList.yScroll = 32

        Building.Rebuild(window, { building = { recipes = recipes, queue = queue } })
        T.equal(window.buildCategoryList:selectedRow().category, "Carpentry",
            "category selection survives snapshot rebuild")
        T.equal(window.buildRecipeList:selectedRow().recipe.objectInfoName, "WallB",
            "recipe selection survives snapshot rebuild")
        T.equal(window.buildRecipeList.yScroll, 64,
            "recipe scroll position survives snapshot rebuild")
        T.equal(window.buildQueueList:selectedRow().order.id, "order-a",
            "queue selection survives snapshot rebuild")
        T.equal(window.buildQueueList.yScroll, 32,
            "queue scroll position survives snapshot rebuild")
        T.equal(window.buildMaterialList.items[1].item.name, "Base.Plank",
            "materials follow the selected queue order after rebuild")

        local debugRequest
        PNC.Client.RequestColonyAction = function(action, args)
            debugRequest = { action = action, args = args }
        end
        window.buildDebugAvailable = true
        recipes[1].materials = {{ itemTypes = { "Base.Plank" }, amount = 1,
            available = 0, ready = false }}
        Building.Rebuild(window, { building = { recipes = recipes, queue = queue } })
        local missingRow
        for _, entry in ipairs(window.buildRecipeList.items or {}) do
            if entry.item and entry.item.recipe == recipes[1] then
                missingRow = entry.item
                break
            end
        end
        T.equal(missingRow.catalogCells.action, "GIVE",
            "debug-enabled missing building exposes material shortcut")
        Building.OnRecipeCell(window, missingRow, "action")
        T.equal(debugRequest.action, "building_debug_get_items",
            "building material shortcut uses existing debug action")
        T.equal(debugRequest.args.recipeKey, "WallA",
            "building material shortcut targets selected recipe")
    end)

    T.test("camp_foundation", function()
        -- uses shared kernel T
        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        local function distance(x1, y1, x2, y2)
            local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
            local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return math.sqrt(dx * dx + dy * dy)
        end

        local movement
        local halted = false
        local cleared = false
        local campWakeCause

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                CAMP_RADIUS = 3,
                CAMP_STOP_DISTANCE = 0.45,
                CAMP_ENGAGE_RADIUS = 3,
            },
            Core = {
                Now = function() return 1000 end,
                DeepCopy = copy,
                Distance = distance,
            },
            Registry = {
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            Tasking = {
                Events = {
                    Emit = function(_, details) campWakeCause = details.cause end,
                },
            },
            BehaviorCommon = {
                ClearCombatTarget = function() cleared = true end,
                HaltMovement = function() halted = true end,
                MoveRecord = function(_, _, x, y, z, mode, stopDistance, reason)
                    movement = {
                        x = x, y = y, z = z, mode = mode,
                        stopDistance = stopDistance, reason = reason,
                    }
                end,
            },
            Animation = { Apply = function() end },
            NavigationRouter = { Clear = function() end },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_BehaviorRegistry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Jobs/PNC_JobSystem.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Orders/PNC_OrderSystem.lua")
        local AtCamp = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_AtCamp.lua")

        T.equal(PNC.JobSystem.OrderJobs.camp, "AtCamp",
            "camp order selects the dedicated job")
        T.truthy(PNC.BehaviorRegistry.Handlers.AtCamp,
            "camp behavior is registered without changing the coordinator")

        local record = {
            id = "npc:camp",
            alive = true,
            x = 20,
            y = 30,
            z = 0,
            anchorX = 20,
            anchorY = 30,
            anchorZ = 0,
            runtime = {},
        }

        PNC.OrderSystem.SetOrder(record, {
            kind = "camp", radius = 4,
        })
        T.equal(record.orderSpec.kind, "camp", "camp order persists through normalization")
        T.equal(record.orderSpec.x, 20, "camp defaults its anchor to the NPC position")
        T.equal(record.orderSpec.y, 30, "camp defaults its anchor to the NPC position")
        T.equal(record.orderSpec.radius, 4, "camp radius persists through normalization")
        T.equal(campWakeCause, "CAMP_ENTERED",
            "entering camp wakes task evaluation after the camp snapshot boundary")
        T.equal(PNC.JobSystem.Select(record), "AtCamp",
            "camp order resolves through the normal job selector")

        AtCamp.Tick(record)
        T.equal(record.activeBehavior, "AtCamp", "camp behavior idles at its anchor")
        T.truthy(halted, "camp behavior halts inside the camp radius")
        T.truthy(cleared, "camp behavior clears stale combat state while idling")

        record.x = 26
        movement = nil
        halted = false
        AtCamp.Tick(record)
        T.equal(record.activeBehavior, "AtCamp:returning",
            "camp behavior returns an NPC that leaves the camp radius")
        T.equal(movement.reason, "camp_anchor", "camp return uses the camp movement lane")
        T.equal(movement.mode, "walk", "camp return uses walking movement")
        T.equal(halted, false, "camp return does not halt before reaching camp")

        record.x = 20
        AtCamp.Tick(record)
        T.equal(record.activeBehavior, "AtCamp",
            "camp behavior remains passive when ThreatGuard is not running")
    end)

    T.test("camp_movement_coordinator", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 0
        local setOrders = 0
        local broadcasts = 0
        local records = {}
        local bodies = {}

        local function bodyFor(id, x)
            local body = { id = id, x = x, y = 0, z = 0 }
            function body:getX() return self.x end
            function body:getY() return self.y end
            function body:getZ() return self.z end
            function body:isDead() return false end
            return body
        end

        local function recordFor(id, x)
            local record = {
                id = id,
                alive = true,
                presenceState = "live",
                x = x,
                y = 0,
                z = 0,
                runtime = {},
            }
            records[id] = record
            bodies[id] = bodyFor(id, x)
            return record
        end

        recordFor("npc-alice", 0)
        recordFor("npc-bob", 10)

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ORDER_CAMP = "camp",
            },
            Core = {
                Now = function() return now end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
            },
            CompanionCommands = {
                Get = function(commandID)
                    if commandID ~= "camp" then return nil end
                    return {
                        buildOrder = function(_, _, options)
                            return {
                                kind = "camp",
                                x = options.x,
                                y = options.y,
                                z = options.z,
                                radius = options.campSite.radius,
                                stopDistance = options.campSite.stopDistance,
                                scope = options.zone.scope,
                                siteScope = options.zone.siteScope,
                                siteID = options.zone.siteID,
                                campfireID = options.zone.campfireID,
                                campId = options.campId,
                                placementState = options.placementState,
                                placementCampID = options.placementCampID,
                                placementIndex = options.placementIndex,
                            }
                        end,
                    }
                end,
            },
            OrderSystem = {
                SetOrder = function(record, orderSpec)
                    setOrders = setOrders + 1
                    record.orderSpec = orderSpec
                end,
            },
            Network = {
                BroadcastRecord = function() broadcasts = broadcasts + 1 end,
            },
        }

        local Coordinator = T.load(
            "ProjectHoomans",
            "server",
            "PNC/World/PNC_CampMovementCoordinator.lua"
        )

        local root = {
            kind = "camp_site",
            scope = "campfire",
            siteScope = "campfire",
            siteID = "campfire:test",
            campfireID = "campfire:test",
            x = 5,
            y = 0,
            z = 0,
            radius = 3,
            stopDistance = 1,
            label = "campfire",
        }

        local accepted, reason, targetIDs = Coordinator.StartGroupCamp(
            root,
            { records["npc-alice"], records["npc-bob"] },
            { revision = 4, assignments = {} },
            { campId = "camp:test", ownerKey = "player", now = 0 }
        )
        T.equal(accepted, 2, "coordinator accepts both live targets")
        T.equal(reason, "commanded", "coordinator command result")
        T.equal(#targetIDs, 2, "coordinator returns both affected ids")
        T.equal(records["npc-alice"].orderSpec.placementState, "moving",
            "only the first target starts moving")
        T.equal(records["npc-bob"].orderSpec.placementState, "queued",
            "later targets remain queued")
        T.equal(records["npc-alice"].orderSpec.x, 5,
            "first target uses the single validated root")
        T.equal(records["npc-bob"].orderSpec.x, 5,
            "later target uses the same root instead of a distant zone")
        T.equal(Coordinator.IsPlacementLocked(records["npc-bob"]), true,
            "queued placement owns the behavior boundary")

        Coordinator.Pump(100)
        T.equal(records["npc-bob"].orderSpec.placementState, "queued",
            "queued target is not promoted before the first target arrives")
        bodies["npc-alice"].x = 5
        Coordinator.Pump(400)
        T.equal(records["npc-alice"].orderSpec.placementState, "arrived",
            "first target reaches the root before the next movement starts")
        T.equal(records["npc-bob"].orderSpec.placementState, "queued",
            "next target waits for the placement handoff delay")

        Coordinator.Pump(800)
        T.equal(records["npc-bob"].orderSpec.placementState, "moving",
            "next target is promoted one at a time")
        bodies["npc-bob"].x = 5
        Coordinator.Pump(1200)
        T.equal(records["npc-bob"].orderSpec.placementState, "arrived",
            "second target reaches the same root")
        Coordinator.Pump(1600)
        T.equal(Coordinator.PendingCount, 0,
            "completed placement session is removed from the pending queue")
        T.equal(Coordinator.IsPlacementLocked(records["npc-alice"]), false,
            "arrived target is released from the movement lock")
        T.equal(Coordinator.IsPlacementLocked(records["npc-bob"]), false,
            "all arrived targets are released from the movement lock")
        T.equal(setOrders, 5, "one order is written per placement state transition")
        T.equal(broadcasts, 5, "placement transitions use normal record broadcast")

        -- A blocked/failed placement must release the single movement slot so the
        -- next member can be attempted, while the failed member stays held rather
        -- than starting an unbounded fallback path of its own.
        local blocked = true
        PNC.PathService = {
            GetMovementRecoveryState = function()
                if blocked then
                    return { phase = "blocked", lastProgressAt = 0 }
                end
                return { phase = "idle", lastProgressAt = now }
            end,
        }
        recordFor("npc-charlie", 0)
        recordFor("npc-dana", 10)
        local failedAccepted, failedReason = Coordinator.StartGroupCamp(
            root,
            { records["npc-charlie"], records["npc-dana"] },
            { revision = 5, assignments = {} },
            { campId = "camp:failure", ownerKey = "player", now = 0 }
        )
        T.equal(failedAccepted, 2, "failure scenario accepts both live targets")
        T.equal(failedReason, "commanded", "failure scenario command result")
        Coordinator.Pump(100)
        Coordinator.Pump(10200)
        T.equal(records["npc-charlie"].orderSpec.placementState, "failed",
            "blocked placement is marked failed")
        T.equal(records["npc-dana"].orderSpec.placementState, "queued",
            "failure does not start the next target in the same tick")
        blocked = false
        Coordinator.Pump(10600)
        T.equal(records["npc-dana"].orderSpec.placementState, "moving",
            "next target starts after the failed placement handoff")
        bodies["npc-dana"].x = 5
        Coordinator.Pump(10900)
        T.equal(records["npc-dana"].orderSpec.placementState, "arrived",
            "replacement target reaches the shared root")
        Coordinator.Pump(11300)
        T.equal(Coordinator.PendingCount, 0,
            "failure session also drains completely")
        T.equal(Coordinator.IsPlacementLocked(records["npc-charlie"]), false,
            "failed target releases placement lock so AtCamp can return indoors")

        -- Reassigning a queued member must not be overwritten when its old session
        -- reaches that queue slot.
        recordFor("npc-eve", 0)
        recordFor("npc-frank", 10)
        local replacedAccepted = Coordinator.StartGroupCamp(
            root,
            { records["npc-eve"], records["npc-frank"] },
            { revision = 6, assignments = {} },
            { campId = "camp:replace", ownerKey = "player", now = 0 }
        )
        T.equal(replacedAccepted, 2, "replacement scenario accepts both targets")
        records["npc-frank"].orderSpec = { kind = "follow" }
        records["npc-frank"].runtime.campPlacement = nil
        bodies["npc-eve"].x = 5
        Coordinator.Pump(100)
        Coordinator.Pump(500)
        T.equal(records["npc-frank"].orderSpec.kind, "follow",
            "queued reassignment is not overwritten by camp promotion")
        Coordinator.Pump(750)
        T.equal(Coordinator.PendingCount, 0,
            "reassigned queue entry is skipped without wedging the session")
    end)

    T.test("camp_native_failure", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local fallbackCalls = 0
        local completeCalls = 0
        local warningCalls = 0

        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
                    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
            },
            Const = {
                ORDER_CAMP = "camp",
                ENGINE_PATH_FALLBACK_COOLDOWN_MS = 5000,
            },
            NavigationRouter = {
                ActivateFallback = function()
                    fallbackCalls = fallbackCalls + 1
                    return true
                end,
            },
            PathService = { Internal = {} },
        }

        local Internal = PNC.PathService.Internal
        Internal.Core = PNC.Core
        Internal.clearNativeGoalBlock = function(lane)
            lane.nativeFailureCount = 0
        end
        Internal.describeGoal = function(goal)
            return tostring(goal.x) .. "," .. tostring(goal.y)
        end
        Internal.logMoveWarning = function()
            warningCalls = warningCalls + 1
        end
        Internal.noteNativeGoalFailure = function()
            error("camp native failure must recover before the goal circuit breaker")
        end
        Internal.completeMove = function()
            completeCalls = completeCalls + 1
            return true, "blocked"
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeProgress.lua"
        )

        local body = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        local lane = {
            goal = { x = 4.5, y = 10.5, z = 0 },
            intentReason = "camp_anchor",
            requestedOrder = "camp",
            lastProgressAt = now,
            lastGoalProgressAt = now,
        }

        local handled, state = Internal.recordNativeMove(
            { runtime = {} },
            body,
            lane,
            {},
            {},
            now,
            "engine_path_failed",
            body:getX(),
            body:getY(),
            body:getZ()
        )

        T.truthy(handled and state == "native_path_fallback",
            "camp native failure did not activate movement fallback")
        T.equal(fallbackCalls, 1,
            "camp native failure did not call the navigation fallback")
        T.equal(completeCalls, 0,
            "camp native failure incorrectly completed the move as blocked")
        T.equal(warningCalls, 1,
            "camp native fallback was not diagnosed")
        T.equal(lane.ownerMode, "fake_locomotion",
            "camp native fallback did not transfer lane ownership")
    end)

    T.test("camp_overlay", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PNC = {
            Const = { ORDER_CAMP = "camp" },
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Network = { Internal = { SnapshotParts = {} } },
            Registry = { GetLiveZombie = function() return nil end },
            FacilityReservations = { ByResource = {
                ["seat:12:20:0:0"] = "reservation:other",
            } },
        }

        local Parts = T.load("ProjectHoomans", "shared",
            "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DetailedDebugState.lua")

        local record = {
            id = "npc:camp-overlay",
            x = 10, y = 20, z = 0,
            orderSpec = {
                kind = "camp", campId = "camp:test",
                x = 10, y = 20, z = 0, radius = 3, resourceRadius = 12,
            },
            runtime = {
                facilityActivity = {
                    campActivity = true, capability = "living",
                    resourceKey = "seat:12:20:0:0",
                    resourceKind = "seating_surface", phase = "SEATED",
                },
            },
            campState = {
                campId = "camp:test", anchorX = 10, anchorY = 20, anchorZ = 0,
                campRadius = 3, resourceRadius = 12, resources = {
                    {
                        detectorId = "bed", resourceKind = "sleep_surface",
                        resourceKey = "bed:10:20:0", x = 10.5, y = 20.5, z = 0,
                        originX = 10, originY = 20, originZ = 0,
                    },
                    {
                        detectorId = "faucet", resourceKind = "water_source",
                        resourceKey = "faucet:11:20:0:1", x = 11.5, y = 20.5, z = 0,
                        originX = 11, originY = 20, originZ = 0,
                    },
                    {
                        detectorId = "seat", resourceKind = "seating_surface",
                        resourceKey = "seat:12:20:0:0", role = "living.chair",
                        x = 12.5, y = 20.5, z = 0,
                        originX = 12, originY = 20, originZ = 0,
                    },
                },
            },
        }

        local debug = Parts.BuildCampResourceDebugState(record)
        T.equal(debug.resourceCount, 3, "camp overlay keeps all captured resources")
        T.equal(debug.bedCount, 1, "camp overlay counts beds")
        T.equal(debug.waterCount, 1, "camp overlay counts water sources")
        T.equal(debug.seatingCount, 1, "camp overlay counts seats separately")
        T.equal(debug.otherCount, 0, "camp overlay does not misclassify seats")
        T.equal(debug.campRadius, 3, "camp overlay exposes the activity radius")
        T.equal(debug.resourceRadius, 12,
            "camp overlay keeps the discovery radius separate")
        T.equal(debug.facilities[1].category, "bed", "bed category is exposed")
        T.equal(debug.facilities[1].supportedJobs[1], "sleep",
            "beds expose sleep as a supported job")
        T.equal(debug.facilities[2].category, "water", "water category is exposed")
        T.equal(debug.facilities[2].supportedJobs[1], "drink",
            "water sources expose drink as a supported job")
        T.equal(debug.facilities[3].category, "seating", "seat category is exposed")
        T.equal(debug.facilities[3].supportedJobs[1], "sit",
            "seats expose sit as a supported job")
        T.truthy(debug.facilities[3].selected,
            "active camp resource is selected in the overlay")
        T.truthy(debug.facilities[3].available,
            "active reservation remains available to its owner")

        record.runtime.facilityActivity.resourceKey = "bed:10:20:0"
        local secondDebug = Parts.BuildCampResourceDebugState(record)
        T.truthy(secondDebug.facilities[1].selected,
            "camp diagnostics keep selection as a per-NPC overlay")
        T.falsy(secondDebug.facilities[3].selected,
            "camp diagnostics do not leak another NPC's selection")
        T.falsy(secondDebug.facilities[3].available,
            "camp diagnostics still apply reservations after static caching")
        T.truthy(debug.facilities[3].selected,
            "cached static camp diagnostics do not mutate an earlier payload")
    end)

    T.test("camp_resource_service_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                CAMP_RADIUS = 3,
                CAMP_RESOURCE_RADIUS = 12,
            },
            Core = { Now = function() return 1000 end },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/World/CampResourceService/PNC_CampResourceService.lua")

        T.equal(Service, PNC.CampResourceService,
            "the compatibility entry point returns the canonical service table")
        T.truthy(Service.Internal and Service.Internal.CampContext,
            "the context spoke publishes its bounded camp contract")
        T.truthy(Service.Internal.SnapshotMatches,
            "the discovery spoke publishes snapshot validation")
        T.truthy(Service.Internal.ResolveSleep and Service.Internal.Reserve,
            "the target spoke publishes selection and reservation adapters")
        T.truthy(Service.Internal.ApplyTarget,
            "the activity spoke publishes the target application boundary")

        T.truthy(Service.Capture and Service.GetSnapshot and Service.Pump,
            "discovery APIs remain available through the public service")
        T.truthy(Service.FindSleep and Service.FindSeat and Service.FindWater,
            "target selection APIs remain available through the public service")
        T.truthy(Service.AcquireSleep and Service.AcquireSeat
                and Service.AcquireWater and Service.RefreshActivity,
            "activity APIs remain available through the public service")

        local record = {
            id = "npc:camp-modules",
            runtime = {},
            orderSpec = {
                kind = "camp", campId = "camp:modules", x = 10, y = 10, z = 0,
            },
        }
        local entry = Service.Attach(record, record.orderSpec)
        T.truthy(entry and record.runtime.campCacheId,
            "context owns camp cache attachment")
        T.truthy(Service.IsWithinCamp(record, { x = 10.5, y = 10.5, z = 0 }),
            "context owns camp target containment")
        T.falsy(Service.IsWithinCamp(record, { x = 50, y = 50, z = 0 }),
            "camp target containment rejects stale distant targets")

        Service.OnOrderChanged(record, nil, record.orderSpec)
        T.truthy(record.runtime.campCacheId,
            "camp lifecycle keeps the shared cache attached")
        Service.OnOrderChanged(record, record.orderSpec, { kind = "follow" })
        T.falsy(record.runtime.campCacheId,
            "camp lifecycle detaches the cache when camp ends")

        local accepted, provider = Service.RegisterProvider("module_smoke", {
            CaptureSquare = function() end,
        })
        T.truthy(accepted and provider and Service.Providers.module_smoke,
            "discovery accepts a valid provider through its explicit contract")
        local rejected, reason = Service.RegisterProvider("", {})
        T.falsy(rejected, "discovery rejects malformed providers")
        T.equal(reason, "INVALID_CAMP_RESOURCE_PROVIDER",
            "malformed providers expose a stable failure reason")
        Service.Providers.module_smoke = nil
    end)

    T.test("camp_room_objects", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local gridSquareCalls = 0
        local chairA = { kind = "chair", id = "chair-a" }
        local chairB = { kind = "chair", id = "chair-b" }
        local bedA = { kind = "bed", id = "bed-a" }

        local room = {}
        local roomDef = {
            getIDString = function() return "lounge-1" end,
            getName = function() return "livingroom" end,
            getX = function() return 20 end,
            getY = function() return 10 end,
            getX2 = function() return 28 end,
            getY2 = function() return 18 end,
            getZ = function() return 0 end,
        }
        local building = {
            getID = function() return "bldg-1" end,
            getDef = function()
                return { getIDString = function() return "bldg-1" end }
            end,
        }

        local roomSquares = {}
        local grid = {}
        for x = 20, 27 do
            for y = 10, 17 do
                local objects = {}
                if x == 21 and y == 11 then objects = { chairA }
                elseif x == 26 and y == 16 then objects = { chairB }
                elseif x == 24 and y == 11 then objects = { bedA }
                end
                local sq = {
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return 0 end,
                    getRoom = function() return room end,
                    isInARoom = function() return true end,
                    isFree = function() return #objects == 0 end,
                    getObjects = function() return objects end,
                }
                roomSquares[#roomSquares + 1] = sq
                grid[tostring(x) .. ":" .. tostring(y)] = sq
            end
        end
        room.getRoomDef = function() return roomDef end
        room.getBuilding = function() return building end
        room.getSquares = function() return roomSquares end
        room.getFreeTile = function() return roomSquares[1] end

        local cell = {
            getGridSquare = function(_, x, y, z)
                gridSquareCalls = gridSquareCalls + 1
                return grid[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))]
            end,
        }
        getCell = function() return cell end

        local reservations = {}
        local emittedEvents = {}

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ORDER_CAMP = "camp",
                CAMP_RADIUS = 3,
                CAMP_RESOURCE_RADIUS = 12,
                CAMP_RESOURCE_MAX = 32,
                CAMP_RESOURCE_SCAN_SQUARES_PER_TICK = 32,
            },
            Core = {
                Now = function() return now end,
            },
            Registry = {
                MarkDirty = function() end,
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
            FacilityResources = {
                GetDetector = function(id)
                    if id == "bed" then
                        return {
                            collect = function(sq, emit)
                                for _, obj in ipairs(sq:getObjects()) do
                                    if obj.kind == "bed" then emit(obj) end
                                end
                            end,
                            matches = function(_, obj)
                                return obj and obj.kind == "bed"
                            end,
                            describe = function(sq, obj)
                                return {
                                    id = obj.id,
                                    x = sq:getX(),
                                    y = sq:getY(),
                                    z = sq:getZ(),
                                    sleepSurface = "bed",
                                    sleepPriority = 100,
                                }
                            end,
                            key = function(info)
                                return "bed:" .. tostring(info.id)
                            end,
                        }
                    end
                    if id == "seat" then
                        return {
                            matches = function(_, obj)
                                return obj and obj.kind == "chair"
                            end,
                            describe = function(sq, obj)
                                return {
                                    resourceKey = "seat:" .. tostring(obj.id),
                                    x = sq:getX(),
                                    y = sq:getY(),
                                    z = sq:getZ(),
                                }
                            end,
                        }
                    end
                    return nil
                end,
                InspectSleepObject = function(sq, obj, detectorId)
                    if detectorId == "bed" and obj.kind == "bed" then
                        return {
                            resourceKey = "bed:" .. tostring(obj.id),
                            resourceKind = "sleep_surface",
                            detectorId = "bed",
                            sleepSurface = "bed",
                            sleepPriority = 100,
                            x = sq:getX(),
                            y = sq:getY(),
                            z = sq:getZ(),
                        }
                    end
                    return nil
                end,
                InspectSeatingObject = function(sq, obj)
                    if obj.kind == "chair" then
                        return {
                            resourceKey = "seat:" .. tostring(obj.id),
                            resourceKind = "seating_surface",
                            x = sq:getX(),
                            y = sq:getY(),
                            z = sq:getZ(),
                        }
                    end
                    return nil
                end,
            },
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    return { {
                        x = resource.x + 0.5,
                        y = resource.y + 0.5,
                        z = resource.z,
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                        sleepSurface = resource.sleepSurface,
                        seating = resource.resourceKind == "seating_surface",
                    } }
                end,
            },
            FacilityReservations = {
                IsReserved = function(_, key) return reservations[key] == true end,
                ReserveResource = function(_, resource)
                    reservations[resource.resourceKey] = true
                    return true, { id = "res:" .. tostring(resource.resourceKey) }
                end,
            },
            Tasking = {
                Events = {
                    Emit = function(eventType, payload)
                        emittedEvents[#emittedEvents + 1] = {
                            type = eventType,
                            payload = payload,
                        }
                    end,
                },
            },
        }

        local Geometry = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry.lua")
        PNC.ConvoEngine.CampSiteGeometry = Geometry

        local CampResources = T.load("ProjectHoomans", "server",
            "PNC/World/CampResourceService/PNC_CampResourceService.lua")

        local bounds = { minX = 20, minY = 10, maxX = 27, maxY = 17, z = 0 }
        local npc1 = {
            id = "npc-1",
            alive = true,
            x = 21.5,
            y = 12.5,
            z = 0,
            runtime = {},
            orderSpec = {
                kind = "camp",
                campId = "camp:group:1",
                scope = "room",
                siteScope = "room",
                siteID = "room:bldg-1:lounge-1",
                roomID = "lounge-1",
                buildingID = "bldg-1",
                roomBounds = bounds,
                x = 22.5,
                y = 12.5,
                z = 0,
                radius = 3,
                resourceRadius = 12,
                placementState = "arrived",
            },
        }
        local npc2 = {
            id = "npc-2",
            alive = true,
            x = 26.5,
            y = 15.5,
            z = 0,
            runtime = {},
            orderSpec = {
                kind = "camp",
                campId = "camp:group:1",
                scope = "room",
                siteScope = "room",
                siteID = "room:bldg-1:lounge-1",
                roomID = "lounge-1",
                buildingID = "bldg-1",
                roomBounds = bounds,
                x = 25.5,
                y = 15.5,
                z = 0,
                radius = 3,
                resourceRadius = 12,
                placementState = "arrived",
            },
        }

        -- 1. Pending room scan does NOT prematurely fall back to floor seating/sleep.
        local seatPending, _, _, seatReason = CampResources.FindSeat(npc1, { abstract = true })
        T.equal(seatPending, nil, "FindSeat waits while room scan is pending")
        T.equal(seatReason, "CAMP_RESOURCE_CAPTURE_PENDING",
            "FindSeat reports pending room capture instead of floor fallback")

        local sleepPending, _, _, sleepReason = CampResources.FindSleep(npc1, { abstract = true })
        T.equal(sleepPending, nil, "FindSleep waits while room scan is pending")
        T.equal(sleepReason, "CAMP_RESOURCE_CAPTURE_PENDING",
            "FindSleep reports pending room capture instead of floor fallback")

        -- 2. Bounded Pump finishes the 64-tile room in 2 ticks using room:getSquares()
        --    directly (only 1 cell:getGridSquare lookup to get the room).
        CampResources.Pump(1001)
        CampResources.Pump(1002)
        T.equal(gridSquareCalls, 1,
            "room scan iterates room:getSquares() directly instead of scanning cell grid")

        -- 3. Both members with different interior slots share ONE cached snapshot.
        local snap1 = CampResources.GetSnapshot(npc1, false)
        local snap2 = CampResources.GetSnapshot(npc2, false)
        T.truthy(snap1, "first member receives completed room snapshot")
        T.equal(snap2, snap1,
            "second member at a different slot reuses the exact same room snapshot")
        T.equal(gridSquareCalls, 1,
            "second member triggers zero additional square lookups")

        -- 4. Nearest unreserved chair is picked per NPC, and bed is discovered.
        local seat1 = CampResources.FindSeat(npc1, { abstract = true })
        local seat2 = CampResources.FindSeat(npc2, { abstract = true })
        T.truthy(seat1, "first NPC finds a chair in the room")
        T.equal(seat1.resourceKey, "seat:chair-a",
            "first NPC picks the chair nearest to its position")
        T.truthy(seat2, "second NPC finds a chair in the room")
        T.equal(seat2.resourceKey, "seat:chair-b",
            "second NPC picks the chair nearest to its own position")

        local sleep1 = CampResources.FindSleep(npc1, { abstract = true })
        T.truthy(sleep1, "tired NPC finds the bed in the room")
        T.equal(sleep1.resourceKey, "bed:bed-a",
            "tired NPC selects the room bed over floor sleep")

        -- 5. FacilitySeat.IsEligible respects camp placementState.
        PNC.CompanionCommands = { IsCompanion = function() return true end }
        PNC.ActorControl = { IsPuppetOwned = function() return false end }
        local FacilitySeat = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_FacilitySeat.lua")

        npc1.orderSpec.placementState = "moving"
        T.equal(FacilitySeat.IsEligible(npc1), false,
            "FacilitySeat does not interrupt a camp member still moving to its slot")
        npc1.orderSpec.placementState = "arrived"
        local eligible, isCamp = FacilitySeat.IsEligible(npc1)
        T.equal(eligible, true, "FacilitySeat allows an arrived camp member to sit")
        T.equal(isCamp, true, "FacilitySeat identifies arrived member as camping")
    end)

    T.test("camp_room_space_and_slots", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local nowMs = 1000
        getTimestampMs = function() return nowMs end

        local function makeRoom(id, name, minX, minY, width, height, building, options)
            options = options or {}
            local squares = {}
            local grid = {}
            local room = { id = id, squareListCalls = 0, freeChecks = 0 }
            local def = {
                getIDString = function() return id end,
                getName = function() return name end,
                getX = function() return minX end,
                getY = function() return minY end,
                getX2 = function() return minX + width end,
                getY2 = function() return minY + height end,
                getZ = function() return 0 end,
            }
            local blocked = options.blocked or {}
            local doors = options.doors or {}
            for x = minX, minX + width - 1 do
                for y = minY, minY + height - 1 do
                    local key = tostring(x) .. ":" .. tostring(y)
                    local isBlocked = blocked[key] == true
                    local doorDir = doors[key]
                    local sq = {
                        x = x,
                        y = y,
                        getX = function() return x end,
                        getY = function() return y end,
                        getZ = function() return 0 end,
                        getRoom = function() return room end,
                        isInARoom = function() return true end,
                        isFree = function()
                            room.freeChecks = room.freeChecks + 1
                            return not isBlocked
                        end,
                        isDoorTo = function(_, other)
                            return doorDir ~= nil and other == doorDir.target
                        end,
                        isBlockedTo = function(_, other)
                            if doorDir ~= nil and other == doorDir.target then
                                return false
                            end
                            return true
                        end,
                    }
                    if doorDir then
                        sq[doorDir.method] = function() return doorDir.target end
                    end
                    squares[#squares + 1] = sq
                    grid[key] = sq
                end
            end
            room.getRoomDef = function() return def end
            room.getName = function() return name end
            room.getBuilding = function() return building end
            room.getSquares = function()
                room.squareListCalls = room.squareListCalls + 1
                return squares
            end
            room.getFreeTile = function() return squares[1] end
            room._grid = grid
            room._squares = squares
            return room
        end

        local building = {
            getID = function() return "bldg-shop" end,
            getDef = function()
                return { getIDString = function() return "bldg-shop" end }
            end,
            isToxic = function() return false end,
            isResidential = function() return false end,
            rooms = {},
        }

        local outsideDoorTarget = {
            getX = function() return 19 end,
            getY = function() return 14 end,
            getZ = function() return 0 end,
            getRoom = function() return nil end,
            isInARoom = function() return false end,
        }

        -- Tiny 2x4 hallway right next to an 8x8 main room in the same building.
        local hallway = makeRoom("hall-1", "hallway", 10, 10, 2, 4, building)
        local mainRoom = makeRoom("shop-1", "store", 20, 10, 8, 8, building, {
            doors = {
                ["20:14"] = { method = "getW", target = outsideDoorTarget },
            },
        })
        building.rooms = { hallway, mainRoom }

        local allSquares = {}
        for _, r in ipairs(building.rooms) do
            for k, sq in pairs(r._grid) do allSquares[k .. ":0"] = sq end
        end

        local cell = {
            getBuildingList = function() return { building } end,
            getGridSquare = function(_, x, y, z)
                return allSquares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }
        getCell = function() return cell end

        local Geometry = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry.lua")

        -- 1. Standing in a tiny hallway prefers the large room in the same building.
        local playerInHall = {
            getX = function() return 10.5 end,
            getY = function() return 11.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return hallway._grid["10:11"] end,
        }
        local chosen, err = Geometry.FindNearestRoom(cell, playerInHall, {}, {
            radius = 24,
            groupSize = 5,
        })
        T.equal(err, nil, "room search succeeds from a cramped hallway")
        T.truthy(chosen, "a camp site is returned")
        T.equal(chosen.roomID, "shop-1",
            "large open room beats cramped hallway in the same building")
        T.truthy(chosen.capacity >= 60, "large room reports real usable floor capacity")
        T.falsy(chosen.narrow, "8x8 room is not flagged as narrow")

        -- 2. Anchor sits in the open interior, away from the doorway at (20, 14).
        local doorDist = math.abs(math.floor(chosen.movementX) - 20)
            + math.abs(math.floor(chosen.movementY) - 14)
        T.truthy(doorDist >= 3,
            "room anchor stays well away from the doorway tile (20, 14)")
        T.truthy(chosen.slots and #chosen.slots >= 5,
            "large room provides spaced interior slots for a 5-member group")

        -- 3. Performance: two-phase selection only runs detailed floor analysis on
        --    a bounded number of finalists when many rooms are present.
        Geometry.ClearRoomAnalysisCache()
        local manyBuilding = {
            getID = function() return "bldg-many" end,
            getDef = function()
                return { getIDString = function() return "bldg-many" end }
            end,
            isToxic = function() return false end,
            isResidential = function() return true end,
            rooms = {},
        }
        local manySquares = {}
        for i = 1, 12 do
            local w = i == 12 and 8 or 3
            local h = i == 12 and 8 or 3
            local r = makeRoom("rm-" .. tostring(i), "room" .. tostring(i),
                100 + i * 4, 100, w, h, manyBuilding)
            manyBuilding.rooms[#manyBuilding.rooms + 1] = r
            for k, sq in pairs(r._grid) do manySquares[k .. ":0"] = sq end
        end
        local manyCell = {
            getBuildingList = function() return { manyBuilding } end,
            getGridSquare = function(_, x, y, z)
                return manySquares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }
        local outsideOrigin = {
            getX = function() return 100.5 end,
            getY = function() return 98.5 end,
            getZ = function() return 0 end,
        }
        local manyBest = Geometry.FindNearestRoom(manyCell, outsideOrigin, {}, {
            radius = 60,
            groupSize = 5,
        })
        T.truthy(manyBest, "multi-room selection resolves a room")
        -- Outdoors, proximity dominates (distance * 1.5 - min(space,32) * 0.35),
        -- so the nearest adequate room (rm-1) beats a distant 8x8 room (rm-12).
        T.equal(manyBest.roomID, "rm-1", "nearest room wins outdoors among 12 candidates")
        local analyzedCount = 0
        for i = 1, #manyBuilding.rooms do
            if manyBuilding.rooms[i].freeChecks > 0 then
                analyzedCount = analyzedCount + 1
            end
        end
        T.truthy(analyzedCount <= Geometry.MAX_DETAILED_ROOMS,
            "detailed square analysis is capped to MAX_DETAILED_ROOMS finalists")

        -- 4. Analysis cache avoids re-scanning the same room within ANALYSIS_CACHE_MS.
        local firstAnalysis = Geometry.AnalyzeRoom(mainRoom, chosen.roomBounds, cell)
        T.truthy(firstAnalysis, "initial analysis after cache clear succeeds")
        local checksBefore = mainRoom.freeChecks
        local cachedAnalysis = Geometry.AnalyzeRoom(mainRoom, chosen.roomBounds, cell)
        T.truthy(cachedAnalysis, "cached analysis is returned")
        T.equal(mainRoom.freeChecks, checksBefore,
            "cached room analysis does not re-iterate room squares")

        -- 5. Group camp coordinator spreads members across distinct room slots and
        --    does not mark a member arrived on the doorway tile.
        local records = {}
        local bodies = {}
        local now = 0
        local function makeNPC(id, x, y)
            local rec = {
                id = id,
                alive = true,
                presenceState = "live",
                x = x,
                y = y,
                z = 0,
                runtime = {},
            }
            local body = { id = id, x = x, y = y, z = 0, sq = nil }
            function body:getX() return self.x end
            function body:getY() return self.y end
            function body:getZ() return self.z end
            function body:isDead() return false end
            function body:getCurrentSquare() return self.sq end
            records[id] = rec
            bodies[id] = body
            return rec
        end

        local group = {}
        for i = 1, 5 do
            group[i] = makeNPC("npc-" .. tostring(i), 18, 14)
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ORDER_CAMP = "camp",
                CAMP_RADIUS = 3,
                CAMP_STOP_DISTANCE = 0.45,
                JOB_AT_CAMP = "AtCamp",
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
                    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
            },
            ConvoEngine = {
                CampSite = PNC.ConvoEngine and PNC.ConvoEngine.CampSite,
                CampSiteGeometry = Geometry,
            },
            CompanionCommands = {
                Get = function(commandID)
                    if commandID ~= "camp" then return nil end
                    return {
                        buildOrder = function(_, _, options)
                            return {
                                kind = "camp",
                                x = options.x,
                                y = options.y,
                                z = options.z,
                                movementX = options.movementX,
                                movementY = options.movementY,
                                movementZ = options.movementZ,
                                radius = options.zone.radius,
                                stopDistance = options.zone.stopDistance,
                                hasSlot = options.zone.hasSlot,
                                scope = options.zone.scope,
                                siteScope = options.zone.siteScope,
                                siteID = options.zone.siteID,
                                roomID = options.zone.roomID,
                                buildingID = options.zone.buildingID,
                                roomBounds = options.zone.roomBounds,
                                campId = options.campId,
                                placementState = options.placementState,
                                placementCampID = options.placementCampID,
                                placementIndex = options.placementIndex,
                            }
                        end,
                    }
                end,
            },
            OrderSystem = {
                SetOrder = function(record, orderSpec) record.orderSpec = orderSpec end,
            },
            Network = { BroadcastRecord = function() end },
        }

        local Coordinator = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_CampMovementCoordinator.lua")

        local accepted, startReason = Coordinator.StartGroupCamp(
            chosen, group, nil, { campId = "camp:spread", ownerKey = "p1", now = 0 })
        T.equal(accepted, 5, "all 5 group members accepted")
        T.equal(startReason, "commanded", "group camp commanded")

        local seenSlots = {}
        for i = 1, 5 do
            local order = group[i].orderSpec
            T.equal(order.hasSlot, true, "member order marks analyzed interior slot")
            local key = tostring(order.movementX) .. ":" .. tostring(order.movementY)
            T.falsy(seenSlots[key],
                "each group member receives a distinct interior room slot")
            seenSlots[key] = true
        end

        -- Stepping onto the doorway tile (20, 14) inside the room must NOT complete
        -- arrival when the member's interior slot is deeper inside the room.
        local first = group[1]
        local firstBody = bodies[first.id]
        firstBody.x = 20.5
        firstBody.y = 14.5
        firstBody.sq = mainRoom._grid["20:14"]
        first.x = 20.5
        first.y = 14.5
        Coordinator.Pump(400)
        T.equal(first.orderSpec.placementState, "moving",
            "member standing on doorway tile is still moving toward interior slot")

        -- Reaching the assigned interior slot completes arrival.
        firstBody.x = first.orderSpec.movementX
        firstBody.y = first.orderSpec.movementY
        firstBody.sq = mainRoom._grid[tostring(math.floor(firstBody.x))
            .. ":" .. tostring(math.floor(firstBody.y))]
        first.x = firstBody.x
        first.y = firstBody.y
        Coordinator.Pump(800)
        T.equal(first.orderSpec.placementState, "arrived",
            "member reaching interior slot transitions to arrived")

        -- 6. BehaviorAtCamp keeps moving a slotted member past the doorway.
        local moveCalls = 0
        local haltCalls = 0
        PNC.BehaviorCommon = {
            ClearCombatTarget = function() end,
            HaltMovement = function() haltCalls = haltCalls + 1 end,
            MoveRecord = function() moveCalls = moveCalls + 1 end,
        }
        PNC.Animation = { Apply = function() end }
        local AtCamp = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_AtCamp.lua")

        local second = group[2]
        second.orderSpec.placementState = "moving"
        local secondBody = bodies[second.id]
        secondBody.x = 20.5
        secondBody.y = 14.5
        secondBody.sq = mainRoom._grid["20:14"]
        second.x = 20.5
        second.y = 14.5
        AtCamp.Tick(second, secondBody)
        T.equal(moveCalls, 1,
            "AtCamp keeps walking a moving member from the doorway to its slot")
        T.equal(haltCalls, 0,
            "AtCamp does not halt a moving member on the doorway tile")

        secondBody.x = second.orderSpec.movementX
        secondBody.y = second.orderSpec.movementY
        secondBody.sq = mainRoom._grid[tostring(math.floor(secondBody.x))
            .. ":" .. tostring(math.floor(secondBody.y))]
        second.x = secondBody.x
        second.y = secondBody.y
        AtCamp.Tick(second, secondBody)
        T.equal(haltCalls, 1,
            "AtCamp halts once the member reaches its interior slot")
    end)

    T.test("camp_sleep", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local squares = {}
        local reservations = {}
        local nextReservation = 0
        local gridSquareCalls = 0

        local function squareKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local function newSquare(x, y, z, objects)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getObjects = function() return objects end,
            }
        end

        local bed = { bed = true }
        local sofa = { sofa = true }
        local faucet = { faucet = true }
        squares[squareKey(10, 10, 0)] = newSquare(10, 10, 0, { bed })
        squares[squareKey(11, 10, 0)] = newSquare(11, 10, 0, { faucet })
        squares[squareKey(11, 11, 0)] = newSquare(11, 11, 0, { sofa })

        local bedDetector = {
            matches = function(_, object) return object.bed == true end,
            describe = function(square)
                return {
                    x = square:getX() + 0.5, y = square:getY() + 0.5,
                    z = square:getZ(), axis = "x", facing = "E",
                    surfaceOffset = 0,
                }
            end,
            key = function(resource)
                return "bed:" .. tostring(resource.x) .. ":" .. tostring(resource.y)
            end,
            sleepSurface = "bed",
            sleepPriority = 100,
        }

        local sofaDetector = {
            matches = function(_, object) return object.sofa == true end,
            describe = function(square)
                return {
                    x = square:getX() + 0.5, y = square:getY() + 0.5,
                    z = square:getZ(), axis = "x", facing = "E",
                    surfaceOffset = 0,
                }
            end,
            key = function(resource)
                return "sofa:" .. tostring(resource.x) .. ":" .. tostring(resource.y)
            end,
            sleepSurface = "sofa",
            sleepPriority = 50,
        }

        local bedValid = true

        PNC = {
            Const = {
                ORDER_CAMP = "camp", CAMP_RESOURCE_RADIUS = 2,
                CAMP_RESOURCE_MAX = 16,
                CAMP_RESOURCE_SCAN_SQUARES_PER_TICK = 2,
            },
            Core = { Now = function() return 1000 end },
            NeedsUtils = { WorldAgeHours = function() return 12 end },
            Registry = { MarkDirty = function() end },
            FacilityResources = {
                GetDetector = function(id)
                    if id == "bed" then return bedDetector end
                    if id == "sofa" then return sofaDetector end
                    return nil
                end,
                ApplyMaterializationTarget = function(_, _, target)
                    return target.interactionX ~= nil
                end,
            },
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    if resource.resourceKind ~= "sleep_surface"
                        or (resource.sleepSurface == "bed" and not bedValid)
                    then
                        return {}
                    end
                    local sleepSurface = resource.sleepSurface or "bed"
                    return { {
                        x = resource.x + 1, y = resource.y, z = resource.z,
                        interactionX = resource.x, interactionY = resource.y,
                        interactionZ = resource.z, interactionFacing = resource.facing,
                        sceneId = "facility.sleep." .. sleepSurface,
                        sleepSurface = sleepSurface,
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                    } }
                end,
            },
            NearbyWaterService = {
                IsCleanFaucet = function(object) return object.faucet == true end,
            },
            NearbyResourceLocator = {
                ObjectKeyFor = function(_, x, y, z, ordinal)
                    return "faucet:" .. tostring(x) .. ":" .. tostring(y)
                        .. ":" .. tostring(z) .. ":" .. tostring(ordinal)
                end,
            },
            FacilityReservations = {
                ByID = {}, ByResource = {},
                ReserveResource = function(facilityId, resource, npcId, purpose)
                    nextReservation = nextReservation + 1
                    local id = "reservation:" .. tostring(nextReservation)
                    local reservation = {
                        id = id, facilityId = facilityId,
                        resourceKey = resource.resourceKey, npcId = npcId,
                        purpose = purpose,
                    }
                    reservations[id] = reservation
                    PNC.FacilityReservations.ByID[id] = reservation
                    if resource.exclusive ~= false then
                        PNC.FacilityReservations.ByResource[resource.resourceKey] = id
                    end
                    return true, reservation
                end,
                Release = function(id)
                    local reservation = reservations[id]
                    if not reservation then return false end
                    reservations[id] = nil
                    PNC.FacilityReservations.ByID[id] = nil
                    PNC.FacilityReservations.ByResource[reservation.resourceKey] = nil
                    return true
                end,
            },
        }

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    gridSquareCalls = gridSquareCalls + 1
                    return squares[squareKey(x, y, z)]
                end,
            }
        end

        local Service = T.load("ProjectHoomans", "server",
            "PNC/World/CampResourceService/PNC_CampResourceService.lua")

        local record = {
            id = "npc:camp-sleep",
            alive = true, x = 10, y = 10, z = 0,
            needs = { thirst = 0.60 },
            runtime = {},
            orderSpec = {
                kind = "camp", campId = "camp:test", x = 10, y = 10, z = 0,
                resourceRadius = 2,
            },
        }

        local snapshot = Service.Capture(record, true)
        T.equal(snapshot.schemaVersion, Service.SCHEMA_VERSION,
            "camp snapshots carry the current sleep-resource schema")
        T.equal(#snapshot.resources, 3,
            "camp snapshot captures beds, sofas, and faucets in the search radius")
        T.equal(snapshot.resources[1].resourceKind, "sleep_surface",
            "camp resource descriptors are deterministically ordered")
        T.equal(snapshot.resources[2].resourceKind, "water_source",
            "camp snapshot retains faucet descriptors for future needs")
        T.equal(snapshot.resources[3].sleepSurface, "sofa",
            "camp snapshot preserves sofa sleep classification")
        T.falsy(snapshot.resources[1].object,
            "camp snapshots do not retain world object references")

        local firstCaptureCalls = gridSquareCalls
        local peerRecord = {
            id = "npc:camp-peer", alive = true, x = 20, y = 20, z = 0,
            runtime = {}, orderSpec = {
                kind = "camp", campId = "camp:test", x = 10, y = 10, z = 0,
                resourceRadius = 2,
            },
        }
        local peerSnapshot = Service.Capture(peerRecord, false)
        T.equal(gridSquareCalls, firstCaptureCalls,
            "members of one camp reuse a single resource scan")
        T.equal(peerSnapshot, snapshot,
            "members of one camp share the runtime resource snapshot")

        local zonePeerRecord = {
            id = "npc:camp-zone-peer", alive = true, x = 20, y = 20, z = 0,
            runtime = {}, orderSpec = {
                kind = "camp", campId = "camp:test", x = 10, y = 10, z = 0,
                resourceRadius = 2, zoneID = "room:bedroom",
            },
        }
        local zonePeerSnapshot = Service.Capture(zonePeerRecord, false)
        T.truthy(zonePeerSnapshot and zonePeerSnapshot ~= snapshot,
            "different assigned zones do not share one camp resource snapshot")
        T.truthy(gridSquareCalls > firstCaptureCalls,
            "a different assigned zone performs its own bounded resource capture")

        local asyncRecord = {
            id = "npc:camp-async", alive = true, x = 10, y = 10, z = 0,
            runtime = {}, orderSpec = {
                kind = "camp", campId = "camp:async", x = 10, y = 10, z = 0,
                resourceRadius = 2,
            },
        }
        local callsBeforeAsync = gridSquareCalls
        local pendingSnapshot, pendingReason = Service.GetSnapshot(asyncRecord, false)
        T.falsy(pendingSnapshot,
            "first production camp lookup queues discovery instead of scanning inline")
        T.equal(pendingReason, "CAMP_RESOURCE_CAPTURE_PENDING",
            "queued camp discovery exposes a retryable pending result")
        T.equal(gridSquareCalls, callsBeforeAsync,
            "queued camp discovery does not touch grid squares on the request path")
        local firstPumpCalls = gridSquareCalls
        local pumpedSquares = Service.Pump(1000)
        T.truthy(pumpedSquares > 0 and pumpedSquares <= 2,
            "camp discovery respects the shared per-tick square budget")
        Service.Pump(1001)
        T.truthy(gridSquareCalls > firstPumpCalls,
            "the camp pump advances discovery incrementally")
        local asyncSnapshot
        for index = 1, 32 do
            Service.Pump(1000 + index)
            asyncSnapshot = Service.GetCachedSnapshot(asyncRecord)
            if asyncSnapshot then break end
        end
        T.truthy(asyncSnapshot,
            "incremental camp discovery eventually publishes a shared snapshot")
        T.equal(#asyncSnapshot.resources, 3,
            "incremental camp discovery preserves the complete bounded result")

        snapshot.schemaVersion = 2
        record.campState = snapshot
        local migratedSnapshot = Service.Capture(record, false)
        T.equal(migratedSnapshot.schemaVersion, Service.SCHEMA_VERSION,
            "old camp snapshots are rescanned after sleep classification changes")

        local waterAssignment = Service.AcquireWater(record, { abstract = true })
        T.truthy(waterAssignment and waterAssignment.ok,
            "camp water acquires a captured faucet for an abstract NPC")
        T.equal(waterAssignment.resourceKind, "world_water",
            "camp water uses the shared world-water activity capability")
        T.equal(waterAssignment.executionMode, "ABSTRACT",
            "unmaterialized camp water uses the abstract executor")
        T.truthy(PNC.IndividualNeeds == nil,
            "the camp resource test keeps need effects isolated until execution")
        PNC.IndividualNeeds = {
            Commands = {
                ApplyDrink = function(target, relief)
                    target.needs.thirst = target.needs.thirst - relief.thirst
                end,
            },
        }
        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityEffects.lua")
        record.runtime.facilityActivity = {
            campActivity = true, abstract = true,
        }
        local drank, drinkComplete = Effects.Tick(record, {
            resource = waterAssignment.resource,
            resourceKey = waterAssignment.resourceKey,
        }, { needEffect = "world_water", effectDelayMs = 0 }, 0, 1000)
        T.truthy(drank and drinkComplete,
            "abstract camp water satisfies thirst from the captured faucet descriptor")
        T.near(record.needs.thirst, 0.10, 0.000001,
            "abstract camp water applies proportional thirst relief")
        PNC.FacilityReservations.Release(waterAssignment.reservationId, "test_cleanup")
        PNC.IndividualNeeds = nil
        PNC.NeedFacilityEffects = nil
        record.runtime.facilityActivity = nil

        local assignment = Service.AcquireSleep(record, { abstract = true })
        T.truthy(assignment and assignment.ok,
            "camp sleep acquires an abstract-capable reservation")
        T.equal(assignment.resourceKind, "sleep_surface",
            "camp sleep prefers a discovered bed")
        T.equal(assignment.resource.sleepSurface, "bed",
            "camp sleep prioritizes beds over sofas")
        T.equal(assignment.executionMode, "ABSTRACT",
            "unmaterialized camp sleep uses the abstract executor")

        record.runtime.facilityActivity = {
            campActivity = true, capability = "sleep",
            facilityId = assignment.facilityId,
            resourceKey = assignment.resourceKey,
            resourceKind = assignment.resourceKind, sleepSurface = "bed",
            target = assignment.target,
        }
        record.orderSpec = {
            kind = "facility_activity", facilityId = assignment.facilityId,
            resourceKey = assignment.resourceKey,
            resourceKind = assignment.resourceKind, sleepSurface = "bed",
        }
        local rehydratedTarget = Service.ResolveActivityTarget(record)
        T.truthy(rehydratedTarget and rehydratedTarget.interactionX,
            "camp sleep rehydrates its bed target from the snapshot")

        record.runtime.facilityActivity.reservationId = assignment.reservationId
        bedValid = false
        squares[squareKey(10, 10, 0)] = newSquare(10, 10, 0, {})
        local refreshed = Service.RefreshActivity(record)
        T.truthy(refreshed,
            "camp sleep refreshes a stale bed reservation instead of getting stuck")
        T.equal(record.runtime.facilityActivity.sleepSurface, "sofa",
            "stale camp bed activity reassigns to an approved sofa")
        T.falsy(reservations[assignment.reservationId],
            "stale bed reservation is released after fallback")

        squares[squareKey(11, 11, 0)] = newSquare(11, 11, 0, {})
        local floorResource = Service.FindSleep(record, {
            abstract = true, force = true, excludeKey = assignment.resourceKey,
        })
        T.equal(floorResource.resourceKind, "floor_sleep",
            "a reserved bed falls back to a deterministic floor sleep slot")
        T.equal(floorResource.resourceKey, "camp:test:floor:npc:camp-sleep",
            "floor fallback remains stable for the same camp and NPC")

        record.orderSpec = {
            kind = "camp", campId = "camp:test", x = 10, y = 10, z = 0,
            resourceRadius = 2,
        }
        bedValid = true
        squares[squareKey(10, 10, 0)] = newSquare(10, 10, 0, { bed })
        local Routes = T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers_AwayRoutes.lua")
        T.truthy(Routes.Get("camp_sleep"),
            "camp sleep is exposed through the reusable away-need route registry")
        local startedOptions
        PNC.FacilityJobs = {
            Start = function(_, _, capability, options)
                startedOptions = options
                T.equal(capability, "sleep",
                    "camp route starts through the shared sleep capability")
                return true, "started"
            end,
        }
        local campRoute = Routes.Get("camp_sleep")
        local campAssignment = campRoute.Assign(record)
        local started = campRoute.Start(record, {
            leaseId = "lease:camp-sleep", executionMode = "ABSTRACT",
        }, campAssignment)
        T.truthy(started, "camp route starts an abstract sleep activity")
        T.truthy(startedOptions.campActivity,
            "camp sleep marks the shared facility activity as camp-owned")
        T.equal(startedOptions.campRadius, 3,
            "camp sleep carries the bounded activity radius")
        T.equal(startedOptions.abstract, true,
            "camp sleep preserves abstract execution mode")

        local phase
        local completed
        PNC.Registry.Get = function() return record end
        PNC.Tasking = {
            Events = { Emit = function() end },
            Commands = {
                RegisterExecutor = function() end,
                SetPhase = function(_, value) phase = value end,
                Complete = function() completed = true end,
                CancelForNPC = function() end,
            },
        }
        PNC.FacilityReservations.Start = function() return true end
        PNC.FacilityJobDefinitions = {
            Get = function() return { needEffect = "need" } end,
        }
        PNC.NeedFacilityEffects = {
            Tick = function() return true, true, "rested" end,
        }
        PNC.TaskLeaseService = {
            SetPhase = function(_, value) phase = value end,
        }
        local executors = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskExecutors.lua")
        local abstractTicked = executors.Abstract.Tick({
            leaseId = "lease:abstract-camp", npcId = record.id,
            reservationId = campAssignment.reservationId, capability = "sleep",
            lastEffectWorldHour = 12,
        })
        T.truthy(abstractTicked and completed,
            "abstract camp sleep applies its need effect and completes the lease")
        T.equal(phase, "WORKING",
            "abstract camp sleep reports the standard working phase")
    end)

    T.test("camp_zone_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local rooms = {}
        local squaresByRoom = {}
        local campID = "camp:test"

        local function copyBounds(bounds)
            return {
                minX = bounds.minX, minY = bounds.minY,
                maxX = bounds.maxX, maxY = bounds.maxY, z = bounds.z,
            }
        end

        local CampSite = {
            KIND = "camp_site",
            SCOPES = { ROOM = "room", CAMPFIRE = "campfire" },
            NormalizeScope = function(value)
                value = tostring(value or "")
                if value == "room" or value == "campfire" then return value end
                return nil
            end,
            NormalizeBounds = function(bounds)
                if type(bounds) ~= "table" then return nil end
                if bounds.minX == nil or bounds.minY == nil
                    or bounds.maxX == nil or bounds.maxY == nil
                then
                    return nil
                end
                return copyBounds(bounds)
            end,
        }

        local function makeSquare(roomID, x, y, features)
            local square = {
                roomID = roomID,
                x = x,
                y = y,
                z = 0,
                features = features or {},
            }
            function square:getX() return self.x end
            function square:getY() return self.y end
            function square:getZ() return self.z end
            return square
        end

        local building = { id = "house:test" }
        function building:getID() return self.id end
        local otherBuilding = { id = "house:other" }
        function otherBuilding:getID() return self.id end

        local function makeRoom(id, roomType, label, x, features, roomBuilding)
            local room = {
                id = id,
                roomType = roomType,
                label = label,
                x = x,
                building = roomBuilding or building,
            }
            room.squares = {
                makeSquare(id, x, 0, features),
                makeSquare(id, x + 1, 0, {}),
            }
            function room:getBuilding() return self.building end
            function room:getSquares() return self.squares end
            return room
        end

        rooms.living = makeRoom("living", "LIVING_ROOM", "living room", 0,
            { seat = true })
        rooms.kitchen = makeRoom("kitchen", "KITCHEN", "kitchen", 4,
            { water = true })
        rooms.bedroom = makeRoom("bedroom", "BEDROOM", "bedroom", 8,
            { bed = true })
        rooms.otherBuilding = makeRoom("other", "LIVING_ROOM", "other living room", 12,
            { seat = true }, otherBuilding)
        for _, room in pairs(rooms) do
            for _, square in ipairs(room.squares) do
                squaresByRoom[room.id .. ":" .. tostring(square.x)] = square
            end
        end

        local rootSquare = rooms.living.squares[1]
        local cell = {
            getRoomList = function()
                return { rooms.living, rooms.kitchen, rooms.bedroom }
            end,
        }

        PNC = {
            Const = {},
            Core = { Now = function() return 100 end },
            ConvoEngine = { CampSite = CampSite },
            Registry = {
                GetLiveZombie = function()
                    return {
                        getX = function() return 0 end,
                        getY = function() return 0 end,
                        getZ = function() return 0 end,
                    }
                end,
            },
            CampResourceService = {
                Providers = {
                    bed = {
                        CaptureSquare = function(square, add)
                            if square.features.bed then
                                add({
                                    resourceKind = "sleep_surface",
                                    resourceKey = "bed:" .. tostring(square.x),
                                })
                            end
                        end,
                    },
                    sofa = { CaptureSquare = function() end },
                    faucet = {
                        CaptureSquare = function(square, add)
                            if square.features.water then
                                add({
                                    resourceKind = "water_source",
                                    resourceKey = "faucet:" .. tostring(square.x),
                                })
                            end
                        end,
                    },
                    seat = {
                        CaptureSquare = function(square, add)
                            if square.features.seat then
                                add({
                                    resourceKind = "seating_surface",
                                    resourceKey = "seat:" .. tostring(square.x),
                                })
                            end
                        end,
                    },
                },
            },
            NeedFacilityTriggerDefinitions = {
                Get = function(id) return { id = id } end,
                Evaluate = function(definition, record)
                    local needs = record.needs or {}
                    local value = tonumber(needs[definition.id]) or 0
                    local threshold = definition.id == "sleep" and 0.70 or 0.70
                    if value <= threshold then return false end
                    return true, {
                        value = value,
                        urgency = value,
                        precedence = value >= 0.85
                            and "CRITICAL_NEED" or "NORMAL_NEED",
                    }
                end,
            },
        }

        PNC.ConvoEngine.CampSiteGeometry = {
            GetSquare = function(_, x)
                if math.floor(tonumber(x) or -1) == 0 then return rootSquare end
                return nil
            end,
            MatchesRoom = function(square, site)
                return square and tostring(square.roomID) == tostring(site.roomID)
            end,
            EnumerateRooms = function(_, callback)
                callback(rooms.living, building, 1)
                callback(rooms.kitchen, building, 2)
                callback(rooms.bedroom, building, 3)
                callback(rooms.otherBuilding, otherBuilding, 4)
                return 4
            end,
            DescribeRoom = function(room)
                return {
                    kind = "camp_site",
                    scope = "room",
                    siteScope = "room",
                    siteID = "room:" .. room.id,
                    roomID = room.id,
                    buildingID = building.id,
                    roomType = room.roomType,
                    roomName = room.label,
                    roomBounds = {
                        minX = room.x, minY = 0, maxX = room.x + 1,
                        maxY = 0, z = 0,
                    },
                    x = room.x + 0.5,
                    y = 0.5,
                    z = 0,
                    label = room.label,
                    radius = 3,
                    resourceRadius = 12,
                }
            end,
            RuntimeAccess = {
                RoomFor = function() return rooms.living end,
            },
        }

        getCell = function() return cell end

        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/World/PNC_CampZoneService.lua"
        )

        local rootSite = {
            kind = "camp_site",
            scope = "room",
            siteScope = "room",
            siteID = "room:living",
            roomID = "living",
            buildingID = building.id,
            roomType = "LIVING_ROOM",
            roomName = "living room",
            roomBounds = { minX = 0, minY = 0, maxX = 1, maxY = 0, z = 0 },
            x = 0.5, y = 0.5, z = 0,
            label = "living room",
            radius = 3,
            resourceRadius = 12,
        }

        local records = {
            sleepy = { id = "npc_sleepy", needs = { sleep = 0.95 } },
            thirsty = { id = "npc_thirsty", needs = { hydration = 0.95 } },
            hungry = { id = "npc_hungry", needs = { hunger = 0.95 } },
            socialA = { id = "npc_social_a", needs = {} },
            socialB = { id = "npc_social_b", needs = {} },
        }

        local directory = Service.BuildGroup(rootSite, {
            records.sleepy,
            records.thirsty,
            records.hungry,
            records.socialA,
            records.socialB,
        }, { campId = campID, cell = cell })

        T.truthy(directory, "camp zone directory was not built")
        T.equal(directory.zoneCount, 3, "loaded room directory size")
        T.equal(directory.assignments.npc_sleepy.zoneID, "room:bedroom",
            "sleep need did not choose bedroom")
        T.equal(directory.assignments.npc_sleepy.zoneLabel, "bedroom",
            "sleep assignment omitted room label")
        T.equal(directory.assignments.npc_thirsty.zoneID, "room:kitchen",
            "hydration need did not choose water room")
        T.equal(directory.assignments.npc_hungry.zoneID, "room:kitchen",
            "hunger need did not choose kitchen")
        T.equal(directory.assignments.npc_social_a.zoneID, "room:living",
            "normal NPC did not choose living room")
        T.equal(directory.zones[1].capabilities.water, false,
            "living-room floor was misclassified as water")
        T.equal(directory.zones[4], nil,
            "group camp crossed into a different building")
        T.equal(Service.GetAssignment(campID, "npc_sleepy").needKind, "sleep",
            "stored assignment omitted need kind")

        local socialDirectory = Service.BuildGroup(rootSite, {
            records.socialA,
            records.socialB,
        }, { campId = "camp:social", cell = cell })
        T.equal(socialDirectory.assignments.npc_social_a.zoneID, "room:living",
            "normal NPC did not choose living room")
        T.equal(socialDirectory.assignments.npc_social_b.zoneID, "room:kitchen",
            "normal NPCs were not distributed across social rooms")

        local previousMaximum = Service.MAX_RETAINED_CAMPS
        Service.MAX_RETAINED_CAMPS = 1
        Service.BuildGroup(rootSite, { records.socialA }, {
            campId = "camp:retained:one", cell = cell,
        })
        Service.BuildGroup(rootSite, { records.socialB }, {
            campId = "camp:retained:two", cell = cell,
        })
        T.equal(Service.Get("camp:retained:one"), nil,
            "old camp directories were not pruned")
        T.truthy(Service.Get("camp:retained:two"),
            "newest camp directory was pruned")
        Service.MAX_RETAINED_CAMPS = previousMaximum
        Service.Release("camp:retained:two")
    end)

    T.test("campfire_and_fire_damage", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 10000
        local randRoll = 5000
        ZombRand = function(limit)
            if not limit or limit <= 1 then return 0 end
            return randRoll % limit
        end
        IsoFlagType = { burning = "burning" }

        PNC = {
            Const = {},
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function(z) return z and z._managed == true end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Registry = {
                MarkDirty = function() end,
                FindRecordByZombie = function(z) return z and z._record or nil end,
            },
            LiveBodyControl = {},
            Health = { Internal = {} },
            NPCWounds = { Internal = {} },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants/HealthThreats.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_Events.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_LiveState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Death.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Damage.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Update.lua")

        local WoundCodec = T.load("ProjectHoomans", "shared", "PNC/Core/Health/Repository/PNC_HealthWoundCodec.lua")

        PNC.NPCWounds.Recalculate = function(record)
            local body = PNC.NPCWounds.Ensure(record)
            local open = 0
            for _ in pairs(body.wounds) do open = open + 1 end
            body.openWoundCount = open
        end
        PNC.NPCWounds.HasActiveInfection = function() return false end
        PNC.NPCWounds.Update = function() return false end

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                hasLitCampfire = function() return opts.campfire == true end,
                hasFarmingPlant = function() return opts.plant == true end,
                isFree = function() return opts.free ~= false end,
                getProperties = function()
                    return {
                        has = function(_, flag)
                            return flag == IsoFlagType.burning and opts.burning == true
                        end,
                    }
                end,
            }
        end

        local function makeGrid(squaresByKey)
            return {
                getGridSquare = function(_, x, y, z)
                    return squaresByKey[string.format("%d,%d,%d", x, y, z)]
                end,
            }
        end

        local function makeZombie(cell, square, record)
            local z = {
                _managed = true,
                _record = record,
                _square = square,
                _x = square:getX() + 0.5,
                _y = square:getY() + 0.5,
                _z = square:getZ(),
                _onFire = false,
                _running = false,
                _fireSpread = 50,
                _fireKillRate = 0.0038,
                _stopBurningCalls = 0,
                _health = 1000,
            }
            function z:getCell() return cell end
            function z:getSquare() return self._square end
            function z:setCurrent(sq) self._square = sq end
            function z:getX() return self._x end
            function z:getY() return self._y end
            function z:getZ() return self._z end
            function z:setX(v) self._x = v end
            function z:setY(v) self._y = v end
            function z:setZ(v) self._z = v end
            function z:isOnFire() return self._onFire end
            function z:setOnFire(v) self._onFire = v == true end
            function z:StopBurning()
                self._stopBurningCalls = self._stopBurningCalls + 1
                self._onFire = false
            end
            function z:setFireSpreadProbability(v) self._fireSpread = v end
            function z:setFireKillRate(v) self._fireKillRate = v end
            function z:isRunning() return self._running end
            function z:setRunning(v) self._running = v == true end
            function z:setHealth(v) self._health = v end
            function z:isDead() return self._health <= 0 end
            return z
        end

        local function makeRecord(id)
            local record = {
                id = id,
                alive = true,
                x = 10,
                y = 10,
                z = 0,
                runtime = {},
            }
            PNC.Health.Ensure(record)
            PNC.NPCWounds.Ensure(record)
            return record
        end

        -- 1. Campfire protection: extinguishes campfire-only ignition, disables spread, nudges off campfire.
        do
            local safeSq = makeSquare(10, 10, 0, {})
            local campSq = makeSquare(11, 10, 0, { campfire = true, burning = true })
            local cell = makeGrid({ ["10,10,0"] = safeSq, ["11,10,0"] = campSq })
            local record = makeRecord("npc_camp_safe")
            local zombie = makeZombie(cell, safeSq, record)

            -- Establish prior safe square (not on fire).
            PNC.LiveBodyControl.ProtectManagedCampfire(zombie)
            T.equal(zombie._fireSpread, 0, "fire spread probability was not zeroed")
            T.equal(zombie._fireKillRate, 0, "raw zombie fire kill rate was not zeroed")

            -- Step onto lit campfire and simulate vanilla IsoZombie instant ignition.
            zombie:setCurrent(campSq)
            zombie:setX(11.5)
            zombie:setOnFire(true)

            local protected = PNC.LiveBodyControl.ProtectManagedCampfire(zombie)
            T.truthy(protected, "ProtectManagedCampfire did not protect NPC on lit campfire")
            T.falsy(zombie:isOnFire(), "campfire ignition was not extinguished")
            T.equal(zombie:getSquare(), safeSq, "NPC was not relocated off lit campfire tile")

            -- Even if Health.UpdateFireDamage runs while on a campfire tile before step-off, it deals zero damage.
            zombie:setCurrent(campSq)
            zombie:setOnFire(true)
            PNC.Health.UpdateFireDamage(record, zombie, nowMs)
            T.falsy(zombie:isOnFire(), "UpdateFireDamage did not extinguish campfire-only ignition")
            T.equal(record.health.current, 100, "campfire ignition should not damage NPC")
            T.equal(record.health.body.openWoundCount, 0, "campfire ignition should not add burn wounds")
        end

        -- 2. Non-campfire fire damage adapter: applies burn wounds across body parts and can kill NPC.
        do
            local fireSq = makeSquare(20, 20, 0, { burning = true })
            local safeSq = makeSquare(21, 20, 0, {})
            local cell = makeGrid({ ["20,20,0"] = fireSq, ["21,20,0"] = safeSq })
            local record = makeRecord("npc_wildfire")
            local zombie = makeZombie(cell, fireSq, record)

            zombie:setOnFire(true)
            nowMs = 20000
            T.truthy(PNC.Health.UpdateFireDamage(record, zombie, nowMs), "initial fire tick did not run")
            T.truthy(record.health.current < 100, "initial fire ignition did not reduce health")

            local burnCount = 0
            for _, wound in pairs(record.health.body.wounds) do
                T.equal(wound.type, "burn", "fire damage did not apply burn wound type")
                T.truthy(wound.burned, "burn wound did not set burned flag")
                burnCount = burnCount + 1
            end
            T.equal(burnCount, 1, "initial ignition should apply 1 burn wound")

            -- Advance time so fire spreads burns across additional body parts.
            nowMs = nowMs + 3000
            PNC.Health.UpdateFireDamage(record, zombie, nowMs)
            local secondBurnCount = 0
            for _, wound in pairs(record.health.body.wounds) do
                if wound.type == "burn" and wound.burned == true then
                    secondBurnCount = secondBurnCount + 1
                end
            end
            T.truthy(secondBurnCount >= 2, "continued burning did not spread burn wounds across body parts")

            -- Keep burning on hazard tile until fire incapacitates and kills the NPC.
            local ticks = 0
            while record.alive ~= false and ticks < 40 do
                nowMs = nowMs + 1000
                PNC.Health.UpdateFireDamage(record, zombie, nowMs)
                ticks = ticks + 1
            end
            T.equal(record.alive, false, "continuous fire did not kill NPC")
            T.equal(record.health.state, "dead", "fire-killed NPC health state was not dead")
            T.falsy(zombie:isOnFire(), "fire-killed NPC body was not extinguished")
        end

        -- 3. Auto-extinguish off hazard fire tile.
        do
            local safeSq = makeSquare(30, 30, 0, {})
            local cell = makeGrid({ ["30,30,0"] = safeSq })
            local record = makeRecord("npc_extinguish")
            local zombie = makeZombie(cell, safeSq, record)
            zombie:setOnFire(true)
            zombie:setRunning(true)

            nowMs = 50000
            PNC.Health.UpdateFireDamage(record, zombie, nowMs)
            T.truthy(zombie:isOnFire(), "NPC should still be on fire right after ignition")

            -- Force a low random roll so extinguish succeeds off the hazard square.
            randRoll = 0
            nowMs = nowMs + 1000
            PNC.Health.UpdateFireDamage(record, zombie, nowMs)
            T.falsy(zombie:isOnFire(), "NPC off hazard tile did not auto-extinguish")
            T.equal(record.runtime.fireState, nil, "fireState was not cleared after extinguish")
        end

        -- 4. Wound codec preserves burned flag.
        do
            local sanitized = WoundCodec.sanitizeWound("Torso_Upper", {
                type = "burn",
                severity = 12,
                damage = 12,
                burned = true,
            })
            T.truthy(sanitized.burned, "WoundCodec.sanitizeWound dropped burned flag")
            local compacted = WoundCodec.compactWound(sanitized)
            T.truthy(compacted.burned, "WoundCodec.compactWound dropped burned flag")
        end

        -- 5. FireSafety behavior: flees active fire, interrupts bandaging, avoids walking into fire, and self-extinguishes.
        do
            local moveCalls = {}
            local haltCalls = {}
            PNC.BehaviorCommon = {
                MoveRecord = function(rec, z, x, y, zv, mode, stopDist, reason)
                    moveCalls[#moveCalls + 1] = { x = x, y = y, z = zv, mode = mode, reason = reason }
                    rec.runtime.moveIntent = { x = x, y = y, z = zv, mode = mode, reason = reason }
                end,
                HaltMovement = function(rec, z, reason)
                    haltCalls[#haltCalls + 1] = reason
                end,
                ClearCombatTarget = function() end,
            }
            PNC.Animation = {
                Apply = function() end,
                FinishBump = function() end,
            }
            local FireSafety = T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_FireSafety.lua")

            local grid = {}
            for x = 40, 46 do
                for y = 40, 46 do
                    local isFire = (x == 42 and y == 42)
                    grid[string.format("%d,%d,0", x, y)] = makeSquare(x, y, 0, { burning = isFire })
                end
            end
            local cell = makeGrid(grid)
            local fireSq = grid["42,42,0"]
            local safeSq = grid["45,45,0"]
            local approachSq = grid["41,42,0"]

            local record = makeRecord("npc_fire_safety")
            record.runtime.selfTreatment = { phase = "bandaging", partId = "Torso_Upper" }
            local zombie = makeZombie(cell, fireSq, record)
            zombie:setOnFire(true)

            -- Standing in fire while bandaging: interrupts bandaging and sprints away.
            nowMs = 60000
            T.truthy(FireSafety.Tick(record, zombie, nowMs), "FireSafety did not take ownership while in fire")
            T.equal(record.activeBehavior, "FireSafety:flee", "NPC did not enter FireSafety:flee")
            T.equal(record.runtime.selfTreatment.phase, "idle", "bandaging was not interrupted when in fire")
            T.equal(moveCalls[#moveCalls].mode, "run", "NPC did not sprint away from fire")
            T.equal(moveCalls[#moveCalls].reason, "flee_fire", "flee move reason mismatch")

            -- Reached safe tile while still on fire: actively sprints around on safe ground to extinguish.
            zombie:setCurrent(safeSq)
            zombie:setX(45.5)
            zombie:setY(45.5)
            nowMs = 61000
            T.truthy(FireSafety.Tick(record, zombie, nowMs), "FireSafety did not enter extinguish phase on safe tile")
            T.equal(record.activeBehavior, "FireSafety:extinguish", "NPC did not enter FireSafety:extinguish")
            T.equal(moveCalls[#moveCalls].mode, "run", "burning NPC did not actively sprint while extinguishing")
            T.equal(moveCalls[#moveCalls].reason, "extinguish_run", "extinguish sprint reason mismatch")
            T.truthy(zombie:isOnFire(), "NPC should still be extinguishing before timer finishes")

            nowMs = 61000 + (PNC.Const.FIRE_SELF_EXTINGUISH_MS or 2200)
            T.falsy(FireSafety.Tick(record, zombie, nowMs), "FireSafety should release ownership once extinguished")
            T.falsy(zombie:isOnFire(), "NPC did not extinguish self after FIRE_SELF_EXTINGUISH_MS")

            -- Fence barrier test: TraversalQuery.CanStep blocks crossing x=41 <-> x=42,
            -- so fleeing from (42,42) must never pick a tile with x <= 41.
            PNC.TraversalQuery = {
                CanStep = function(fx, fy, fz, tx, ty, tz)
                    if (fx == 42 and tx == 41) or (fx == 41 and tx == 42) then
                        return false, "fence"
                    end
                    return true, "clear"
                end,
            }
            local fenceSafe = FireSafety.FindSafeTileAwayFromFire(zombie, fireSq)
            T.truthy(fenceSafe ~= nil, "fence-free BFS failed to find a reachable safe tile")
            T.truthy(fenceSafe:getX() >= 42, "fence-free BFS picked a tile across the fence")
            PNC.TraversalQuery = nil

            -- Walking straight toward a burning tile while not on fire: redirects away.
            zombie:setCurrent(approachSq)
            zombie:setX(41.5)
            zombie:setY(42.5)
            record.runtime.moveIntent = { x = 42.5, y = 42.5, z = 0, mode = "walk", reason = "follow" }
            local prevMoves = #moveCalls
            T.truthy(FireSafety.Tick(record, zombie, nowMs + 500), "FireSafety did not intercept move straight into fire")
            T.equal(record.activeBehavior, "FireSafety:flee", "NPC walking into fire did not redirect")
            T.truthy(#moveCalls > prevMoves and moveCalls[#moveCalls].reason == "flee_fire", "redirect did not issue flee_fire")
        end
    end)

    T.test("client_colony_base_scope", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local handlers = {}
        local now = 42
        local state = {}

        PNC = {
            Const = { MODULE = "PNC",
                CMD_COLONY_MANAGEMENT_REQUEST = "RequestColonyManagement",
                CMD_COLONY_MANAGEMENT = "ColonyManagement",
                CMD_SETTLEMENT_DELTA = "SettlementDelta",
                CMD_COLONY_JOURNAL = "ColonyJournal",
                CMD_COLONY_KNOWLEDGE_DELTA = "ColonyKnowledgeDelta" },
            Core = {
                Now = function() return now end,
                IsClientOnly = function() return true end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Network = { ClientState = state },
            Client = { Internal = {
                RegisterServerCommand = function(command, handler)
                    handlers[command] = handler
                end,
            } },
        }

        PNC.KnowledgeInterest = {}
        PNC.Client.IsWorldReady = function() return true end
        local sent
        getSpecificPlayer = function() return {} end
        sendClientCommand = function(_, module, command, args)
            sent = { module = module, command = command, args = args }
        end

        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Colony.lua")

        handlers.ColonyManagement({
            scope = "base",
            snapshot = { colony = { id = "colony-1" } },
        })
        T.equal(state.colonyBase.colony.id, "colony-1",
            "base response did not reach the base client state")
        T.equal(state.colonyManagement, nil,
            "base response overwrote the full colony state")
        T.equal(state.colonyBaseRevision, 1, "base revision did not advance")
        T.equal(state.lastColonyBaseReceiveAt, now,
            "base receive timestamp was not recorded")

        handlers.SettlementDelta({
            settlement = { id = "base-1", revision = 3 },
            actionResult = { action = "base_create", ok = true },
        })
        T.equal(state.colonyBase.settlement.id, "base-1",
            "settlement delta did not refresh the base state")
        T.equal(state.colonyBase.actionResult.action, "base_create",
            "settlement action result did not reach the base state")
        T.equal(state.colonyBaseRevision, 2,
            "settlement delta did not advance the base revision")

        T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientRequests.lua")
        T.truthy(PNC.Client.RequestBaseBootstrap(),
            "multiplayer base bootstrap request was not accepted")
        T.equal(sent.command, "RequestColonyManagement",
            "base bootstrap used the wrong server command")
        T.equal(sent.args.snapshotScope, "base",
            "base bootstrap did not request the compact scope")

        PNC.Core.IsClientOnly = function() return false end
        PNC.ColonyManagement = {
            BuildBaseSnapshot = function()
                return { colony = { id = "local-colony" } }
            end,
            BuildSnapshot = function()
                error("base bootstrap called the full snapshot builder")
            end,
        }
        T.truthy(PNC.Client.RequestBaseBootstrap(),
            "single-player base bootstrap request was not accepted")
        T.equal(state.colonyBase.colony.id, "local-colony",
            "single-player base bootstrap did not use the compact builder")
    end)

    T.test("client_companion_camp_feedback", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path(
            "ProjectHoomans",
            "client",
            "PNC/Networking/"
        )

        T.addPackagePaths()

        local executeCount = 0
        local rejectionCount = 0
        local exchange
        local lastArgs
        local queuedArgs
        local observedHintOrigin
        local visibleHint = {
            version = 1,
            source = "client_loaded_rooms",
            kind = "camp_site",
            scope = "room",
            siteScope = "room",
            siteID = "room:test-building:test-room",
            roomID = "test-room",
            buildingID = "test-building",
            x = 2.5,
            y = 0.5,
            z = 0,
            radius = 32,
            score = 1,
        }
        local player = {
            getUsername = function() return "alice" end,
            isDead = function() return false end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local record = {
            id = "owned",
            alive = true,
            recruited = true,
            tacticalClass = "colonist",
            ownerUsername = "alice",
            presenceState = "live",
            x = 2,
            y = 0,
            z = 0,
        }
        local body = {
            isDead = function() return false end,
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_COMPANION_COMMAND = "CompanionCommand",
                COMPANION_COMMAND_RADIUS = 20,
            },
            Core = {
                IsClientOnly = function() return false end,
                Now = function() return 100 end,
            },
            Network = {
                ClientState = {},
            },
            ConvoEngine = {
                ClientCampSiteHints = {
                    MAX_RADIUS = 32,
                    Resolve = function(_, context)
                        observedHintOrigin = context and context.selectionOrigin
                        if visibleHint then return visibleHint end
                        return nil, "no_matching_loaded_object"
                    end,
                },
            },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return body end,
                ForEach = function(callback) callback(record, record.id) end,
            },
            CompanionCommands = {
                Get = function(commandID)
                    return commandID == "camp"
                        and { id = "camp", emote = "freeze" }
                        or { id = commandID }
                end,
                CanPlayerCommand = function() return true, "commandable" end,
                CanApply = function() return true, "commandable" end,
                Execute = function(_, args)
                    executeCount = executeCount + 1
                    lastArgs = args
                    return 1, "commanded"
                end,
            },
            CompanionCommandPresentation = {
                ShowCommandRejection = function()
                    rejectionCount = rejectionCount + 1
                    return true
                end,
                ShowCampInteraction = function(_, target, targets, outcome, context)
                    exchange = {
                        target = target,
                        targets = targets,
                        outcome = outcome,
                        context = context,
                    }
                    return true
                end,
            },
            Client = {},
        }

        getSpecificPlayer = function() return player end
        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = function()
            return {}
        end

        T.load(CLIENT_ROOT .. "PNC_ClientActions.lua")

        T.truthy(PNC.Client.SendCompanionCommand(
            "camp", "owned", nil, { record = record }
        ), "room targeted camp was rejected despite a visible site")
        T.equal(executeCount, 1,
            "room targeted camp did not reach the order executor")
        T.equal(lastArgs.campSiteHint.scope, "room",
            "room targeted camp did not attach the client site hint")
        T.equal(observedHintOrigin, player,
            "direct camp discovery incorrectly used the companion as its origin")
        T.equal(rejectionCount, 0,
            "room targeted camp presented a safety warning")

        visibleHint = {
            version = 1,
            source = "client_loaded_campfire",
            kind = "campfire",
            scope = "campfire",
            siteScope = "campfire",
            campfireID = "campfire@test",
            x = 3.5,
            y = 0.5,
            z = 0,
            radius = 32,
            score = 1,
        }
        T.truthy(PNC.Client.SendCompanionCommand(
            "camp", nil, "group", {
                targets = { { id = "owned" }, { id = "owned_second" } },
            }
        ), "campfire group camp was rejected despite a visible site")
        T.equal(executeCount, 2,
            "campfire group camp did not reach the order executor")
        T.equal(lastArgs.campSiteHint.scope, "campfire",
            "campfire group camp did not attach the client site hint")
        T.equal(lastArgs.targetIDs[1], "owned",
            "group camp omitted the first compact nearby target id")
        T.equal(lastArgs.targetIDs[2], "owned_second",
            "group camp omitted the second compact nearby target id")
        T.equal(rejectionCount, 0,
            "campfire group camp presented a safety warning")

        visibleHint = nil
        T.falsy(PNC.Client.SendCompanionCommand(
            "camp", "owned", nil, { record = record }
        ), "camp without a visible site reached execution")
        T.equal(executeCount, 2,
            "camp without a visible site reached the order executor")
        T.equal(rejectionCount, 1,
            "camp without a visible site did not present its rejection")

        visibleHint = {
            version = 1,
            source = "client_loaded_rooms",
            kind = "camp_site",
            scope = "room",
            siteScope = "room",
            x = 2.5,
            y = 0.5,
            z = 0,
            radius = 32,
            score = 1,
        }
        PNC.Core.IsClientOnly = function() return true end
        sendClientCommand = function(_, _, _, args) queuedArgs = args end
        local queued, queuedReason = PNC.Client.SendCompanionCommand(
            "camp", "owned", nil, { record = record })
        T.equal(queued, true, "multiplayer camp with a visible site was not queued")
        T.equal(queuedReason, "network_queued",
            "multiplayer camp returned the wrong queue result")
        T.equal(executeCount, 2,
            "multiplayer camp incorrectly executed through the local authority")
        T.equal(queuedArgs.campSiteHint.scope, "room",
            "multiplayer camp omitted its primitive site hint")

        local target = { id = "owned", name = "Mel patz" }
        local emoteResult = false
        local emoteReason = "camp_no_visible_site"
        local originalEmote

        ISEmoteRadialMenu = {
            PNCCompanionCommandsInstalled = false,
            init = function() end,
            emote = function(_, emote)
                originalEmote = emote
                return emote
            end,
        }
        package.preload["ISUI/ISEmoteRadialMenu"] = function()
            return ISEmoteRadialMenu
        end
        package.preload["PNC/Commands/PNC_CompanionTargetResolver"] = function()
            return {
                ResolveRecipients = function()
                    return { target = target, targets = { target } }
                end,
                CollectNearbyCompanions = function()
                    return { target = target, targets = { target } }
                end,
                BuildConversationEntry = function(candidate)
                    return candidate
                end,
            }
        end
        PNC.VanillaEmoteInteractions = nil
        PNC.CompanionCommandEmotes = nil
        PNC.Client.ExecuteCompanionCommand = function(_, commandID, npcId)
            return emoteResult, emoteReason
        end
        T.load(T.path(
            "ProjectHoomans",
            "client",
            "PNC/Commands/PNC_CompanionCommandEmotes.lua"
        ))

        ISEmoteRadialMenu.PNCClosestCompanion = target
        emoteResult = false
        emoteReason = "camp_no_visible_site"
        ISEmoteRadialMenu:emote("PNC_ClosestCommand_camp")
        T.equal(exchange.outcome, "invalid",
            "camp emote did not route the unsafe result to the exchange")
        T.equal(exchange.context.origin, "companion_emote",
            "camp emote did not mark its conversation origin")

        ISEmoteRadialMenu.PNCClosestCompanion = nil
        emoteReason = "no_targets"
        ISEmoteRadialMenu:emote("PNC_ClosestCommand_camp")
        T.equal(exchange.outcome, "none",
            "camp emote without an NPC did not route the empty exchange")

        ISEmoteRadialMenu.PNCClosestCompanion = target
        emoteResult = true
        emoteReason = "commanded"
        ISEmoteRadialMenu:emote("PNC_ClosestCommand_camp")
        T.equal(exchange.outcome, "valid",
            "camp emote did not route the valid result to the exchange")
        T.equal(originalEmote, "freeze", "camp emote visual was preserved")
    end)

    T.test("colony_base_scope", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local player = {}
        local sent
        local baseBuilds = 0
        local fullBuilds = 0
        local actionArgs

        PNC = {
            Const = {
                CMD_COLONY_MANAGEMENT_REQUEST = "ColonyManagementRequest",
                CMD_COLONY_MANAGEMENT_ACTION = "ColonyManagementAction",
            },
            Network = {
                SendColonyManagement = function(receivedPlayer, snapshot, scope)
                    sent = { player = receivedPlayer, snapshot = snapshot, scope = scope }
                end,
            },
            ColonyManagement = {
                BuildSnapshot = function()
                    fullBuilds = fullBuilds + 1
                    return { marker = "full" }
                end,
                BuildBaseSnapshot = function()
                    baseBuilds = baseBuilds + 1
                    return { marker = "base" }
                end,
                HandleAction = function(receivedPlayer, args)
                    actionArgs = args
                    return { marker = "base", settlement = {} }, {
                        ok = true, action = args.action, requestId = args.requestId,
                    }
                end,
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerColonyManagementCommandHandler"

        Router.Handle("ColonyManagementRequest", player, { snapshotScope = "base" })
        T.equal(baseBuilds, 1, "base request did not use the compact builder")
        T.equal(fullBuilds, 0, "base request also built the full snapshot")
        T.equal(sent.scope, "base", "base response did not preserve its scope")
        T.equal(sent.snapshot.marker, "base", "base response used the wrong projection")

        Router.Handle("ColonyManagementRequest", player, {})
        T.equal(fullBuilds, 1, "ordinary request stopped using the full builder")
        T.equal(sent.scope, nil, "ordinary response leaked a base scope")

        Router.Handle("ColonyManagementAction", player, {
            action = "base_create", snapshotScope = "base", requestId = "base-1",
        })
        T.equal(actionArgs.snapshotScope, "base",
            "base action lost its compact response scope")
        T.equal(sent.scope, "base", "base action response lost its scope")
        T.equal(sent.snapshot.actionResult.action, "base_create",
            "base action result was not attached to the compact response")
    end)

    T.test("colony_management_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getText = function(key) return key end

        local registered = {}
        local function event(name)
            return { Add = function(callback) registered[name] = callback end }
        end
        Events = {
            OnFillWorldObjectContextMenu = event("context"),
            OnGameStart = event("start"),
            OnCreatePlayer = event("create"),
        }

        package.preload["ISUI/ISContextMenu"] = function() return true end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsPoint = function(region, x, y, z)
                    return region.owned == true and x == 10 and y == 11 and z == 0
                end,
            }
        end

        local overlayEnabled = false
        local toggledSettlement
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay"
        ] = function()
            return {
                IsEnabled = function() return overlayEnabled end,
                Toggle = function(settlement)
                    toggledSettlement = settlement
                    overlayEnabled = not overlayEnabled
                end,
            }
        end

        ISContextMenu = {
            getNew = function()
                return {
                    options = {},
                    addOption = function(self, label, target, callback)
                        local option = { label = label, target = target,
                            callback = callback }
                        self.options[#self.options + 1] = option
                        return option
                    end,
                }
            end,
        }

        local opened, requested = 0, 0
        local owned = {
            id = "base:owned", factionId = "faction:player",
            geometry = { region = { owned = true } },
        }
        PNC = {
            Network = { ClientState = { colonyManagement = {
                faction = { id = "faction:player" }, settlement = owned,
            } } },
            NPCSelection = { GetWorldSquare = function(objects) return objects[1] end },
            CommandHub = { Open = function() opened = opened + 1 end },
            Client = { RequestColonyManagement = function()
                requested = requested + 1
            end },
        }

        local Context = require "PNC/UI/Context/PNC_ColonyManagementContext"

        local function square(x, y, z)
            return { getX = function() return x end, getY = function() return y end,
                getZ = function() return z end }
        end

        local function menu()
            return {
                options = {},
                addOption = function(self, label)
                    local option = { label = label }
                    self.options[#self.options + 1] = option
                    return option
                end,
                addSubMenu = function(self, root, submenu) root.submenu = submenu end,
            }
        end

        local context = menu()
        T.truthy(Context.Add(context, square(10, 11, 0)) == true,
            "owned colony tile did not expose management context")
        T.truthy(context.options[1].label == "Manage Colony",
            "management submenu label")
        local submenu = context.options[1].submenu
        T.truthy(submenu.options[1].label == "Open Command Hub",
            "open management option label")
        T.truthy(submenu.options[2].label == "Turn On Base Overlay",
            "hidden overlay option label")
        submenu.options[1].callback()
        T.truthy(opened == 1, "context option did not open colony management")
        submenu.options[2].callback(submenu.options[2].target)
        T.truthy(toggledSettlement == owned and overlayEnabled == true,
            "context option did not enable the owned settlement overlay")

        context = menu()
        Context.Add(context, square(10, 11, 0))
        T.truthy(context.options[1].submenu.options[2].label == "Turn Off Base Overlay",
            "enabled overlay option label")

        context = menu()
        T.truthy(Context.Add(context, square(99, 99, 0)) == false
            and #context.options == 0,
            "outside tile exposed colony management")

        PNC.Network.ClientState.colonyManagement.faction.id = "faction:other"
        context = menu()
        T.truthy(Context.Add(context, square(10, 11, 0)) == false
            and #context.options == 0,
            "foreign colony exposed management context")

        registered.start()
        registered.create()
        T.truthy(requested == 2, "owned settlement snapshot was not prefetched")
    end)

    T.test("colony_management_sections", function()
        --[[
            Colony-management projection groups.

            The complete snapshot is larger than one engine packet, so a caller states
            which groups it needs. These assertions pin the two halves of that contract:

              1. a sectioned build returns only the requested groups, and never builds
                 the expensive projections it was not asked for, and
              2. a build without `sections` still returns the complete snapshot, so
                 every existing consumer keeps its current contract.
        ]]
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")

        local ownerKey = "player:mp_account:character_mp"
        local calls = {}
        local lastStorageOptions

        local function count(name)
            calls[name] = (calls[name] or 0) + 1
        end

        local function callCount(name)
            return calls[name] or 0
        end

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[key] = deepCopy(child) end
            return output
        end

        local faction = {
            id = "faction_mp",
            name = "Multiplayer Colony",
            archetypeID = "settler",
            revision = 1,
            tags = {},
            ownerPlayerKey = ownerKey,
            playerMemberKeys = { [ownerKey] = true },
        }

        local player = {
            getUsername = function() return "mp-user" end,
            getOnlineID = function() return 17 end,
        }

        PNC = {
            Core = { DeepCopy = deepCopy },
            Const = { ORDER_FOLLOW = "follow" },
            NeedsDefinitions = {
                TYPES = { "hunger", "thirst", "fatigue" },
                GetLevel = function() return "NORMAL" end,
            },
            NeedsUtils = { WorldAgeHours = function() return 100 end },
            WorkPolicy = {
                IsEnabled = function() return true end,
                Snapshot = function() return {} end,
            },
            IndividualNeeds = {
                Ensure = function(record) return record.needs end,
                GetHighestPriority = function() return nil, 0 end,
                GetActivity = function() return "Following" end,
            },
            PlayerCharacters = {
                GetEntityKey = function() return ownerKey, "resolved" end,
                GetCharacterUUID = function() return nil end,
            },
            Factions = {
                Get = function(id) return id == faction.id and faction or nil end,
                GetFactionForPlayerKey = function(key)
                    return key == ownerKey and faction or nil
                end,
            },
            ColonyStorageService = {
                BuildSnapshot = function(_, options)
                    count("storageProjection")
                    lastStorageOptions = options
                    local rows = { { name = "Nails", quantity = 4 } }
                    if options and options.includeRows == false then rows = nil end
                    return {
                        storageId = "storage_mp",
                        usedWeight = 12,
                        debugAuthorized = true,
                        rows = rows,
                        access = {
                            hasStockpile = true,
                            insideBase = true,
                            reason = "writable",
                        },
                    }
                end,
                ResolveForPlayer = function()
                    count("storageRecord")
                    return { id = "storage_mp", revision = 3 }
                end,
            },
            ColonyStorageRepository = {
                Get = function() return { id = "storage_mp" } end,
            },
            ColonyResearchService = {
                BuildSnapshot = function()
                    count("research")
                    return { entries = { { id = "tech_one" } } }
                end,
            },
            CraftingService = {
                Queries = {
                    BuildSnapshot = function()
                        count("workshop")
                        return { knownRecipes = { "recipe_one" }, orders = {} }
                    end,
                },
            },
            BuildingService = {
                BuildSnapshot = function()
                    count("building")
                    return { recipes = { { id = "wall" } }, queue = {} }
                end,
            },
            TaskRequestService = {
                Queries = {
                    BuildSnapshot = function()
                        count("tasks")
                        return { { id = "task_one" } }
                    end,
                },
            },
            ProvisionPolicyService = {
                BuildSnapshot = function()
                    count("provision")
                    return { lanes = {} }
                end,
            },
            ProvisionEvaluator = {
                MeasureStorage = function()
                    count("provisionStorage")
                    return { food = 1 }
                end,
            },
            BaseService = {
                GetForColony = function()
                    count("base")
                    return { id = "base_mp", colonyId = "colony_mp" }
                end,
                BuildSnapshot = function()
                    count("settlement")
                    return { id = "base_mp", facilities = {}, stockpileNodeIds = {} }
                end,
            },
            SettlementRepository = {
                GetStockpileNode = function() return nil end,
            },
            FacilityService = { BuildSnapshot = function() return nil end },
            LumberService = { GetSnapshot = function() return nil end },
            FishingService = { GetSnapshot = function() return nil end },
            Communities = {
                GetForFaction = function()
                    return { { id = "colony_mp", status = "active", memberIDs = { npc_one = true, npc_two = true } } }
                end,
            },
            Journals = {
                NPC_CAPACITY = 32,
                GetNPC = function(npcID)
                    count("journal")
                    return { { message = "entry-" .. tostring(npcID), time = 1 } }
                end,
            },
            Registry = { Data = {
                npc_one = {
                    id = "npc_one", name = "One", alive = true, recruited = true,
                    affiliation = { factionID = faction.id },
                    needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
                },
            } },
        }

        PNC.Registry.Get = function(id) return PNC.Registry.Data[id] end

        T.load(SHARED .. "PNC/Core/Identity/PNC_Identity_Verifier.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_CompanionCommandRegistry.lua")
        T.load(SERVER .. "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Core.lua")
        T.load(SERVER .. "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Snapshots.lua")

        local function hasKey(value, key)
            return value[key] ~= nil
        end

        -- ---------------------------------------------------------------------------
        -- Unchanged default: no `sections` means the complete snapshot.
        -- ---------------------------------------------------------------------------
        local full = PNC.ColonyManagement.BuildSnapshot(player)
        for _, key in ipairs({
            "colony", "faction", "identityStatus", "storage", "storageStatus",
            "provisionStorage", "research", "workshop", "building", "tasks",
            "provisionSettings", "settlement", "utilities", "zoneState",
            "people", "attention", "levels", "supplyShortages", "generatedAt",
        }) do
            T.truthy(hasKey(full, key), "full snapshot keeps " .. key)
        end
        T.equal(#full.people, 1, "full snapshot still lists colonists")
        T.equal(full.people[1].journal ~= nil, true, "full snapshot keeps journal detail")

        -- ---------------------------------------------------------------------------
        -- The colonist window's request: header + roster + settlement only.
        -- ---------------------------------------------------------------------------
        for key in pairs(calls) do calls[key] = nil end
        local roster = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "roster", "settlement" },
        })
        T.truthy(hasKey(roster, "colony"), "sectioned roster keeps the colony header")
        T.truthy(hasKey(roster, "identityStatus"), "sectioned roster keeps identity")
        T.truthy(hasKey(roster, "faction"), "sectioned roster keeps the faction")
        T.equal(#roster.people, 1, "sectioned roster lists colonists")
        T.truthy(hasKey(roster, "settlement"), "sectioned roster keeps settlement")
        for _, key in ipairs({
            "storage", "storageStatus", "provisionStorage", "research", "workshop",
            "building", "tasks", "provisionSettings", "zoneState",
        }) do
            T.falsy(hasKey(roster, key), "sectioned roster omits " .. key)
        end
        T.equal(callCount("storageProjection"), 0,
            "stockpile row projection is not built for a roster request")
        T.equal(callCount("research"), 0, "research is not built for a roster request")
        T.equal(callCount("workshop"), 0, "workshop is not built for a roster request")
        T.equal(callCount("building"), 0, "building is not built for a roster request")
        T.equal(callCount("provision"), 0, "provision settings not built")
        T.equal(callCount("tasks"), 1,
            "settlement decoration still resolves the task projection once")
        T.equal(callCount("settlement"), 1, "settlement built once")

        -- ---------------------------------------------------------------------------
        -- The storage window's request: header + stockpile only.
        -- ---------------------------------------------------------------------------
        for key in pairs(calls) do calls[key] = nil end
        local storage = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "storage" },
        })
        T.truthy(hasKey(storage, "storage"), "storage projection present")
        T.truthy(hasKey(storage, "storageStatus"), "storage status present")
        T.falsy(hasKey(storage, "people"), "storage request omits the colonist roster")
        T.falsy(hasKey(storage, "settlement"), "storage request omits settlement")
        T.equal(callCount("storageProjection"), 1, "stockpile projection built once")
        T.equal(callCount("settlement"), 0, "settlement not built for storage")

        -- ---------------------------------------------------------------------------
        -- Research and construction need the storage record, never the row projection.
        -- ---------------------------------------------------------------------------
        for key in pairs(calls) do calls[key] = nil end
        local catalogs = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "research", "building" },
        })
        T.truthy(hasKey(catalogs, "research"), "research present")
        T.truthy(hasKey(catalogs, "building"), "building present")
        T.falsy(hasKey(catalogs, "storage"), "research request omits stockpile rows")
        T.equal(callCount("storageProjection"), 0,
            "research does not build the stockpile row projection")
        T.equal(callCount("storageRecord"), 1,
            "research resolves the storage record instead")
        T.equal(callCount("research"), 1, "research built once")
        T.equal(callCount("building"), 1, "building built once")

        -- ---------------------------------------------------------------------------
        -- The light access projection: same authorization state, no stockpile rows.
        -- ---------------------------------------------------------------------------
        for key in pairs(calls) do calls[key] = nil end
        lastStorageOptions = nil
        local access = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "research", "storageAccess" },
        })
        T.truthy(hasKey(access, "storageAccess"), "access projection present")
        T.falsy(hasKey(access, "storage"), "access request omits the full projection")
        T.falsy(hasKey(access, "people"), "access request omits the colonist roster")
        T.truthy(hasKey(access, "research"), "access request keeps research")
        T.equal(access.storageAccess.debugAuthorized, true,
            "access projection keeps the debug authorization flag")
        T.equal(callCount("storageProjection"), 1, "access projection built once")
        T.equal(callCount("research"), 1, "research built for the access request")
        T.truthy(lastStorageOptions ~= nil, "storage service received options")
        T.equal(lastStorageOptions.includeRows, false,
            "access projection skips the stockpile row scan")

        -- A full storage request still carries the rows, and does not duplicate the
        -- access table alongside them.
        for key in pairs(calls) do calls[key] = nil end
        local fullStorage = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "storage" },
        })
        T.truthy(hasKey(fullStorage, "storage"), "full storage projection present")
        T.truthy(hasKey(fullStorage.storage, "rows"), "full storage keeps the rows")
        T.falsy(hasKey(fullStorage, "storageAccess"),
            "full storage does not duplicate the access table")

        -- ---------------------------------------------------------------------------
        -- The journal is the heaviest per-colonist field and travels only for the
        -- colonist the client names as its detail target.
        -- ---------------------------------------------------------------------------
        PNC.Registry.Data.npc_two = {
            id = "npc_two", name = "Two", alive = true, recruited = true,
            affiliation = { factionID = faction.id },
            needs = { hunger = 0.2, thirst = 0.2, fatigue = 0.2 },
        }
        local detail = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "roster" },
            detailNpcID = "npc_two",
        })
        T.equal(#detail.people, 2, "detail request still lists every colonist")
        local byID = {}
        for _, person in ipairs(detail.people) do byID[person.id] = person end
        T.truthy(byID.npc_two.journal ~= nil, "detail target carries its journal")
        T.equal(#byID.npc_two.journal, 1, "detail target journal entries arrive")
        T.falsy(byID.npc_one.journal ~= nil, "other colonists omit the journal")
        T.truthy(byID.npc_one.needs ~= nil, "other colonists keep their needs")
        T.truthy(byID.npc_one.activity ~= nil, "other colonists keep their activity")
        T.equal(callCount("journal"), 1,
            "only the detail target's journal is fetched")

        local noDetail = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "header", "roster" },
        })
        local fullByID = {}
        for _, person in ipairs(noDetail.people) do fullByID[person.id] = person end
        T.truthy(fullByID.npc_one.journal ~= nil,
            "a request without a detail target keeps every journal")

        -- ---------------------------------------------------------------------------
        -- Unknown or empty section names fall back to the header only.
        -- ---------------------------------------------------------------------------
        for key in pairs(calls) do calls[key] = nil end
        local header = PNC.ColonyManagement.BuildSnapshot(player, {
            sections = { "not_a_section" },
        })
        T.truthy(hasKey(header, "colony"), "unknown section keeps the header")
        T.falsy(hasKey(header, "people"), "unknown section omits the roster")
        T.equal(callCount("storageProjection"), 0, "unknown section builds nothing else")
    end)

    T.test("colony_management", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")

        local communitySaves = 0
        local factionSaves = 0
        local faction = {
            id = "faction_player",
            name = "Rivera Enclave",
            ownerPlayerKey = "player:Tester",
            revision = 2,
            tags = { factionNamePending = true },
        }
        local community = {
            id = "community_player",
            factionID = "faction_player",
            name = "New Colony",
            renamePending = true,
            status = "active",
            revision = 1,
        }
        local brainBuilds = 0
        local companion = {
            id = "npc_alex",
            name = "Alex Rivera",
            alive = true,
            recruited = true,
            ownerUsername = "Tester",
            orderSpec = { kind = "follow", ownerUsername = "Tester" },
            affiliation = { factionID = "faction_player", communityRole = "resident" },
            health = { state = "normal" },
            needs = { hunger = 0.82, thirst = 0.10, fatigue = 0.10 },
            medicalStatus = {
                bleeding = false, openWoundCount = 0, bandagedWoundCount = 1,
            },
            runtime = { activityInformation = {
                kind = "activity", capability = "sleep", phase = "QUEUED",
            } },
        }

        isDebugEnabled = function() return true end

        community.memberIDs = { [companion.id] = true }

        PNC = {
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = type(item) == "table"
                            and PNC.Core.DeepCopy(item) or item
                    end
                    return output
                end,
            },
            NeedsDefinitions = {
                TYPES = { "hunger", "thirst", "fatigue" },
                Get = function(needType)
                    if needType == "hunger" or needType == "thirst"
                        or needType == "fatigue"
                    then return { id = needType } end
                end,
                GetLevel = function(_, value)
                    if value >= 0.84 then return "CRITICAL" end
                    if value >= 0.70 then return "SEVERE" end
                    if value >= 0.45 then return "MODERATE" end
                    if value >= 0.15 then return "MINOR" end
                    return "NORMAL"
                end,
            },
            NPCWounds = {
                BuildStatusSummary = function(record)
                    return record.medicalStatus or {
                        bleeding = false, openWoundCount = 0,
                        bandagedWoundCount = 0,
                    }
                end,
            },
            IndividualNeeds = {
                Ensure = function(record) return record.needs end,
                GetHighestPriority = function() return "hunger", 82 end,
                GetActivity = function() return "Following" end,
                Modify = function(record, needType, amount)
                    record.needs[needType] = math.max(0,
                        math.min(1, record.needs[needType] + amount))
                    return record.needs[needType]
                end,
                Reset = function(record)
                    record.needs = { hunger = 0, thirst = 0, fatigue = 0 }
                    return true
                end,
            },
            ActivityStatus = {
                Build = function(record)
                    return record.runtime and record.runtime.activityInformation
                end,
            },
            NeedsUtils = { WorldAgeHours = function() return 42 end },
            CompanionCommands = {
                IsOwnedByPlayer = function(record, player)
                    return record.ownerUsername == player:getUsername()
                end,
            },
            Registry = {
                Data = { [companion.id] = companion },
                Get = function(id)
                    return id == companion.id and companion or nil
                end,
                MarkDirty = function(record, reason)
                    record.lastDirtyReason = reason
                end,
            },
            Journals = {
                NPC_CAPACITY = 32,
                GetNPC = function(id, limit, newestFirst)
                    T.equal(id, companion.id, "journal request uses companion id")
                    T.equal(limit, 32, "journal request stays bounded")
                    T.equal(newestFirst, true, "journal request is newest first")
                    return {
                        { "projecthoomans.npc.needs.foodConsumed", 120,
                            "Base.Apple", 0.2 },
                    }
                end,
            },
            Factions = {
                GetPlayerFaction = function() return faction end,
                SetPlayerFactionName = function(_, name)
                    if name == "" then return false, "invalid_name" end
                    faction.name = name
                    faction.tags.factionNamePending = nil
                    faction.tags.factionNamePromptDismissed = nil
                    faction.tags.factionNameConfirmed = true
                    faction.revision = faction.revision + 1
                    return true, "renamed", faction
                end,
                DismissPlayerFactionNamePrompt = function()
                    faction.tags.factionNamePending = nil
                    faction.tags.factionNamePromptDismissed = true
                    faction.revision = faction.revision + 1
                    return true, "dismissed", faction
                end,
                Commit = function() factionSaves = factionSaves + 1 end,
            },
            Communities = {
                GetForFaction = function() return { community } end,
                SetName = function(id, name)
                    if id ~= community.id then return false, "community_not_found" end
                    community.name = name
                    community.renamePending = false
                    community.revision = community.revision + 1
                    return true, "renamed"
                end,
                Commit = function() communitySaves = communitySaves + 1 end,
            },
            SettlementRepository = {
                GetFacility = function(id)
                    if id == "facility_farm" then
                        return { id = id, baseId = "base_player", definitionId = "farm" }
                    end
                end,
            },
            BaseService = {
                GetForColony = function()
                    return { id = "base_player", facilityIds = {
                        facility_farm = true,
                    }, stockpileNodeIds = {} }
                end,
                BuildSnapshot = function(base)
                    return { id = base.id }
                end,
                Get = function(id)
                    if id == "base_player" then return { id = id } end
                end,
            },
            BaseValidationService = { CanUse = function() return true end },
            FacilityService = {
                BuildSnapshot = function(id)
                    return { id = id, definitionId = "farm",
                        constructionState = "UNDER_CONSTRUCTION" }
                end,
                ResolveWorkTarget = function()
                    return { x = 12, y = 18, z = 0, componentId = "field_a",
                        role = "growing.plot" }
                end,
            },
            FacilityDefinitions = {
                Get = function() return { displayNameKey = "UI_PNC_Facility_Farm" } end,
            },
            FacilityJobs = {
                StartForFacility = function(record, facilityId, options)
                    record.runtime = record.runtime or {}
                    record.runtime.facilityActivity = {
                        facilityId = facilityId, phase = "QUEUED", debugHold = true,
                    }
                    record.runtime.facilityDebugWork = record.runtime.facilityActivity
                    record.orderSpec = { kind = "facility_activity", capability = "farm.work" }
                    return true, "facility_activity_started"
                end,
                Stop = function(record)
                    record.runtime.facilityActivity = nil
                    record.runtime.facilityDebugWork = nil
                    return true, "facility_activity_stopped"
                end,
            },
            OrderSystem = {
                SetOrder = function(record, order)
                    record.orderSpec = order or { kind = "guard", x = 0, y = 0, z = 0 }
                end,
            },
            WorkDefinitions = {
                COLONY_JOBS = { "Constructor", "Researcher", "WorkshopWorker" },
                JOB_BY_OPERATION = { CONSTRUCT = "Constructor" },
            },
            WorkRepository = { Get = function() return nil end },
            WorkService = { Queries = {
                BuildTaskSnapshot = function(colonyId)
                    T.equal(colonyId, community.id, "task snapshot colony")
                    return {{ id = "task-1", operation = "CONSTRUCT",
                        status = "WORKING", workerId = companion.id, percent = 25,
                        facilityId = "facility_farm" }}
                end,
            } },
            Tasking = { Queries = {
                BuildBrain = function(id)
                    brainBuilds = brainBuilds + 1
                    return { npcId = id }
                end,
            } },
        }

        local Management = T.load(ROOT .. "Colony/PNC_ColonyManagement.lua")
        local player = { getUsername = function() return "Tester" end }
        local snapshot = Management.BuildSnapshot(player)
        local baseSnapshot = Management.BuildBaseSnapshot(player)

        T.equal(baseSnapshot.colony.id, community.id,
            "base bootstrap resolves the active player colony")
        T.equal(baseSnapshot.colony.factionID, faction.id,
            "base bootstrap preserves the owning faction")
        T.equal(baseSnapshot.settlement.id, "base_player",
            "base bootstrap resolves the existing base")
        T.equal(baseSnapshot.people, nil,
            "base bootstrap does not include the full colonist payload")
        T.equal(baseSnapshot.building, nil,
            "base bootstrap does not include the full building catalog")

        T.equal(#snapshot.people, 1, "owned companion appears")
        T.equal(snapshot.people[1].name, "Alex Rivera", "companion identity presented")
        T.equal(snapshot.people[1].followingCurrentPlayer, true,
            "snapshot marks the current player's follower")
        T.equal(snapshot.people[1].actionInformation.capability, "sleep",
            "colony snapshot exposes canonical activity information")
        T.equal(snapshot.people[1].medicalStatus.bandagedWoundCount, 1,
            "colony snapshot exposes bandaged wound state")
        T.falsy(snapshot.people[1].medicalStatus.bleeding,
            "bandaged wound is not reported as active bleeding")
        T.equal(#snapshot.people[1].journal, 1, "companion journal included")
        T.equal(#snapshot.attention, 1, "critical need appears in attention")
        T.equal(snapshot.attention[1].needType, "hunger", "critical need type")
        T.equal(snapshot.faction.name, "Rivera Enclave", "faction is in snapshot")
        T.equal(snapshot.faction.renamePending, true, "initial faction prompt is pending")
        T.equal(snapshot.people[1].allowedJobs.Constructor, true,
            "every NPC may construct by default")
        T.equal(snapshot.people[1].allowedJobs.Researcher, true,
            "missing legacy permissions render as allowed")
        T.equal(snapshot.people[1].jobPriorities.Constructor, 3,
            "missing legacy permissions do not expose the default priority")
        T.equal(brainBuilds, 0,
            "ordinary colony snapshots do not build every colonist brain")
        local brainSnapshot = Management.BuildSnapshot(player, {
            taskBrainNpcID = companion.id,
        })
        T.equal(brainBuilds, 1, "selected task brain is built on demand")
        T.equal(brainSnapshot.people[1].taskBrain.npcId, companion.id,
            "selected task brain is attached to its colonist")
        T.equal(#snapshot.tasks, 1, "active tasks included in colony snapshot")
        T.equal(snapshot.tasks[1].workerId, companion.id,
            "task snapshot includes assigned colonist")
        T.equal(snapshot.settlement.facilities[1].activeTask.percent, 25,
            "base facility exposes its active construction progress")

        local factionSnapshot, factionResult = Management.HandleAction(player, {
            action = "faction_rename", name = "River Wardens",
        })
        T.equal(factionResult.ok, true, "owned faction rename succeeds")
        T.equal(factionSnapshot.faction.name, "River Wardens",
            "faction rename returns updated snapshot")
        T.equal(factionSnapshot.faction.renamePending, false,
            "faction prompt clears after rename")
        T.equal(factionSaves, 1, "faction rename commits immediately")

        faction.tags.factionNamePending = true
        faction.tags.factionNameConfirmed = nil
        local dismissSnapshot, dismissResult = Management.HandleAction(player, {
            action = "faction_name_dismiss",
        })
        T.equal(dismissResult.ok, true, "owned faction name prompt dismiss succeeds")
        T.equal(dismissResult.reason, "dismissed", "dismiss result reason")
        T.equal(dismissSnapshot.faction.renamePending, false,
            "faction prompt clears after dismiss")
        T.equal(faction.tags.factionNamePromptDismissed, true,
            "dismiss persists tag on faction")
        T.equal(factionSaves, 2, "faction name dismiss commits immediately")

        local jobsSnapshot, jobsResult = Management.HandleAction(player, {
            action = "job_permission_set", npcID = companion.id,
            job = "Constructor", enabled = false,
        })
        T.equal(jobsResult.ok, true, "constructor permission can be disabled")
        T.equal(jobsSnapshot.people[1].allowedJobs.Constructor, false,
            "explicit opt-out returns in the colony snapshot")
        T.equal(jobsSnapshot.people[1].jobPriorities.Constructor, 0,
            "disabled job does not expose priority zero")
        jobsSnapshot, jobsResult = Management.HandleAction(player, {
            action = "job_permission_set", npcID = companion.id,
            job = "Constructor", enabled = true,
        })
        T.equal(jobsResult.ok, true, "constructor permission can be restored")
        T.equal(jobsSnapshot.people[1].allowedJobs.Constructor, true,
            "restored permission returns in the colony snapshot")
        T.equal(jobsSnapshot.people[1].jobPriorities.Constructor, 3,
            "restored legacy toggle does not restore default priority")
        T.equal(companion.lastDirtyReason, "allowed_jobs",
            "job permission persists through registry dirtiness")

        local renamed, result = Management.RenameForPlayer(player, {
            communityID = community.id,
            name = "Riverside Watch",
        })
        T.equal(result.ok, true, "owned colony rename succeeds")
        T.equal(renamed.colony.name, "Riverside Watch", "renamed snapshot returned")
        T.equal(renamed.colony.renamePending, false, "name prompt is cleared")
        T.equal(communitySaves, 1, "rename commits community state immediately")

        local debugSnapshot, debugResult = Management.HandleAction(player, {
            action = "debug_need", npcID = companion.id, operation = "modify",
            needType = "thirst", amount = 0.25,
        })
        T.equal(debugResult.ok, true, "debug need mutation succeeds")
        T.equal(debugSnapshot.people[1].needs.thirst, 0.35,
            "debug tab action returns the authoritative updated need")

        local workSnapshot, workResult = Management.HandleAction(player, {
            action = "debug_facility_work", npcID = companion.id,
            facilityId = "facility_farm", operation = "start",
        })
        T.equal(workResult.ok, true, "debug facility work starts")
        T.equal(companion.orderSpec.kind, "facility_activity",
            "debug facility work installs production order")
        T.equal(workSnapshot.people[1].facilityDebugWork.phase, "QUEUED",
            "facility work state is visible in management snapshot")

        local _, stopResult = Management.HandleAction(player, {
            action = "debug_facility_work", npcID = companion.id, operation = "stop",
        })
        T.equal(stopResult.ok, true, "debug facility work stops")
        T.equal(companion.runtime.facilityDebugWork, nil, "debug work state cleared")
    end)
end)

return T.finish("settlement_facilities.settlement_facilities_bravo")
