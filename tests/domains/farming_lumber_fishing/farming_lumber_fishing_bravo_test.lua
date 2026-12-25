-- Consolidated ProjectHoomans domain test suite: farming_lumber_fishing/farming_lumber_fishing_bravo (6 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("farming_lumber_fishing.farming_lumber_fishing_bravo", function()
    T.test("lumber_map_command", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local records = {
            one = { id = "one", alive = true },
        }
        local created

        PNC = {
            Const = {
                MAP_COMMAND_MAX_SELECTION = 32,
                MAP_COMMAND_COORDINATE_LIMIT = 1000000,
                COMPANION_COMMAND_RADIUS = 20,
                LUMBER_DEFAULT_RADIUS = 12,
                LUMBER_MAX_RADIUS = 32,
            },
            Core = {
                LogWarn = function() end,
            },
            Registry = {
                Get = function(id) return records[id] end,
            },
            CompanionCommands = {
                CanPlayerCommand = function() return true end,
            },
            LumberService = {
                CreateZone = function(args)
                    created = args
                    return { id = "lumber-zone-1" }
                end,
                GetSnapshot = function(id) return { id = id } end,
            },
        }

        T.load(ROOT .. "MapCommands/PNC_MapCommandService.lua")
        T.load(ROOT .. "MapCommands/PNC_MapCommand_Lumber.lua")

        local player = {
            getUsername = function() return "map-tester" end,
        }
        local region = {
            levels = {
                [0] = {
                    rows = {
                        [10] = { 100, 102 },
                        [11] = { 100, 102 },
                    },
                },
            },
        }

        local result = PNC.MapCommandService.Execute(player, {
            commandID = "lumber_zone",
            npcIds = { "one" },
            target = { x = 101, y = 10, z = 0 },
            options = { region = region },
        }, {})

        T.truthy(result.ok == true and result.accepted == 1
            and result.reason == "lumber_zone_created",
            "lumber region command was rejected")
        T.truthy(created and created.region == region
            and created.minX == nil and created.maxX == nil,
            "lumber map command did not forward authoritative region geometry")

        local legacy = PNC.MapCommandService.Execute(player, {
            commandID = "lumber_zone",
            npcIds = { "one" },
            target = { x = 100, y = 200, z = 0 },
            options = { radius = 3 },
        }, {})

        T.truthy(legacy.ok == true and created.minX == 97 and created.maxX == 103
            and created.minY == 197 and created.maxY == 203,
            "legacy lumber radius request lost compatibility")
    end)

    T.test("lumber_service", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local GridRegion = {}
        function GridRegion.validate(region) return true, nil, region end
        function GridRegion.bounds(region)
            local level = region.levels[0]
            local rows = level.rows
            local minX, maxX, minY, maxY
            for y, spans in pairs(rows) do
                minX = minX and math.min(minX, spans[1]) or spans[1]
                maxX = maxX and math.max(maxX, spans[2]) or spans[2]
                minY = minY and math.min(minY, y) or y
                maxY = maxY and math.max(maxY, y) or y
            end
            return { minX = minX, maxX = maxX, minY = minY, maxY = maxY,
                minZ = 0, maxZ = 0 }
        end
        function GridRegion.containsPoint(_, x, y, z)
            return z == 0 and x >= 0 and x <= 4 and y >= 0 and y <= 4
        end
        function GridRegion.countTiles(region)
            local total = 0
            for _, level in pairs(region.levels) do
                for _, spans in pairs(level.rows) do
                    total = total + spans[2] - spans[1] + 1
                end
            end
            return total
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return GridRegion
        end
        local CoreZones = { records = {} }
        function CoreZones.register(zone)
            CoreZones.records[zone.id] = zone
            return true, zone
        end
        function CoreZones.remove(id) CoreZones.records[id] = nil; return true end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return CoreZones
        end

        local now, serial = 1000, 0
        local records = {}
        local squares = {}
        local outputs = {}
        local fatigueReads = 0
        local presenceWakeCalls = 0
        local presenceScheduleCalls = 0
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end

        local function newTree(health, logYield)
            local tree = { health = health, hits = 0, logYield = logYield or 1 }
            function tree:getSize() return 3 end
            function tree:getLogYield() return self.logYield end
            function tree:getHealth() return self.health end
            function tree:WeaponHit()
                self.hits = self.hits + 1
                self.health = 0
            end
            return tree
        end

        local abstractTree = newTree(10, 2)
        squares["1:1:0"] = {
            x = 1, y = 1, z = 0,
            getTree = function() return abstractTree end,
            isFree = function() return true end,
        }
        for x = 0, 4 do
            for y = 0, 4 do
                local key = tostring(x) .. ":" .. tostring(y) .. ":0"
                squares[key] = squares[key] or {
                    isFree = function() return true end,
                }
            end
        end
        squares["1:1:0"].getTree = function() return abstractTree end

        PNC = {
            Const = { ORDER_LUMBER = "lumber" },
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
                DeepCopy = copy,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            Tasking = { Events = { Emit = function() end } },
            SimulationClock = {
                Wake = function() presenceWakeCalls = presenceWakeCalls + 1 end,
            },
            Scheduler = {
                SLOT_MS = 50,
                Schedule = function() presenceScheduleCalls = presenceScheduleCalls + 1 end,
            },
            IndividualNeeds = {
                Get = function(record, needType)
                    fatigueReads = fatigueReads + 1
                    return needType == "fatigue" and record.fatigue or nil
                end,
            },
            Inventory = {
                AddItems = function(_, specs)
                    outputs[#outputs + 1] = specs[1]
                    return true, "added"
                end,
            },
            OrderSystem = {
                SetOrder = function(record, spec) record.orderSpec = copy(spec) end,
            },
        }
        local loadGridSquare
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            LoadGridsquare = { Add = function(fn) loadGridSquare = fn end },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Lumber/PNC_LumberRuntime.lua")
        local Service = PNC.LumberService
        local zone, reason = Service.CreateZone({
            id = "lumber:test",
            minX = 0, minY = 0, maxX = 2, maxY = 2, z = 0,
        })
        T.truthy(zone, reason or "zone creation")
        T.equal(CoreZones.records[zone.id].type, "lumber",
            "zone registered with core")
        T.equal(Service.ScanZone(zone.id, 32), true, "bounded zone scan")
        local tree = Service.GetTree("1:1:0")
        T.truthy(tree, "loaded tree discovered")
        T.equal(tree.remainingWork, 10, "tree ledger starts from health")

        -- Abstract work must not touch the physical tree object, whether the target
        -- square is loaded offscreen or unavailable.
        records.worker = {
            id = "worker", alive = true, x = 0, y = 0, z = 0,
            presenceState = "abstract", equipment = {
                primaryFullType = "Base.Axe",
            },
        }
        T.truthy(Service.AssignWorker(zone.id, "worker"))
        local job = Service.GetJob("worker")
        local lease = { npcId = "worker", leaseId = "lease:abstract",
            executionMode = "ABSTRACT" }
        T.truthy(Service.StartJob(lease), "abstract job start")
        -- A nearby player still requires the live lane. Lumber only requests the
        -- presence handoff; it does not spawn or mutate the worker directly.
        records.worker.runtime.nearestPlayerDistSq = 0
        now = 1100
        local handoffTicked, handoffComplete, handoffReason = Service.TickJob(lease)
        T.truthy(handoffTicked and not handoffComplete,
            "nearby loaded tree waits for live handoff")
        T.equal(handoffReason, "live_handoff_requested",
            "nearby loaded tree requests presence handoff")
        T.equal(presenceWakeCalls, 1, "presence wake requested once")
        T.equal(presenceScheduleCalls, 1, "presence scheduler wake requested once")
        records.worker.runtime.nearestPlayerDistSq = nil

        -- A loaded square outside the presence observation range should not stall
        -- abstract simulation. It requests no live handoff and leaves the tree
        -- object untouched.
        now = 1500
        local loadedTicked, loadedComplete, loadedReason = Service.TickJob(lease)
        T.truthy(loadedTicked and not loadedComplete,
            "loaded offscreen tree remains abstractly executable")
        T.equal(loadedReason, "abstract_chopping",
            "loaded offscreen tree uses abstract progress")
        T.equal(abstractTree.hits, 0,
            "abstract loaded-tree progress does not call WeaponHit")
        T.equal(presenceWakeCalls, 1,
            "offscreen abstract work does not request materialization")

        squares["1:1:0"] = nil
        now = 2000
        local ticked, complete = Service.TickJob(lease)
        T.truthy(ticked and not complete, "abstract chopping tick")
        now = 3000
        ticked, complete = Service.TickJob(lease)
        T.truthy(ticked, "abstract output tick")
        T.equal(Service.GetTree("1:1:0").status, "DEPLETED",
            "abstract ledger depletion")
        T.equal(outputs[1].type, "Base.Log", "abstract output type")
        T.equal(outputs[1].stack, 2, "abstract output yield")
        local abstractOutputEffect = Service.GetTree("1:1:0").outputEffect
        T.equal(abstractOutputEffect.kind, "LUMBER_OUTPUT",
            "abstract output creates a durable ledger effect")
        T.equal(abstractOutputEffect.state, "APPLIED",
            "abstract output ledger reaches delivered state")
        T.equal(abstractOutputEffect.items[1].quantity, 2,
            "abstract output ledger preserves the delivered batch")
        Service.RestoreOrder("worker")
        T.equal(records.worker.orderSpec, nil,
            "lumber completion restores the default order when none existed")

        -- If the completed abstract tree becomes loaded later, remove only the
        -- already-accounted-for tree object without dropping a second wood reward.
        local reconciled = false
        squares["1:1:0"] = {
            x = 1, y = 1, z = 0,
            getTree = function() return abstractTree end,
            transmitRemoveItemFromSquare = function(_, object)
                reconciled = object == abstractTree
                squares["1:1:0"] = nil
                return 1
            end,
        }
        T.truthy(loadGridSquare, "tree-load reconciliation hook")
        loadGridSquare(squares["1:1:0"])
        T.truthy(reconciled, "abstract completion reconciles loaded tree")

        -- An initially unloaded zone remains discoverable and retries its unresolved
        -- tiles when the corresponding chunk becomes available.
        local retryZone = Service.CreateZone({
            id = "lumber:retry", minX = 4, minY = 4, maxX = 4, maxY = 4, z = 0,
        })
        squares["4:4:0"] = nil
        Service.ScanZone(retryZone.id, 4)
        T.equal(retryZone.scan.complete, false, "unloaded scan remains pending")
        local retryTree = newTree(10, 1)
        squares["4:4:0"] = {
            getTree = function() return retryTree end,
            isFree = function() return true end,
        }
        Service.ScanZone(retryZone.id, 1)
        T.truthy(Service.GetTree("4:4:0"), "unloaded tile is retried")

        -- Live work uses the physical tree's WeaponHit path and does not duplicate
        -- the vanilla world output into the abstract inventory.
        local liveTree = newTree(10, 1)
        local liveKey = "4:4:0"
        local liveSquare = {
            worldObjects = {},
            getTree = function() return liveTree end,
            isFree = function() return true end,
        }
        function liveSquare:getWorldObjects()
            return self.worldObjects
        end
        function liveSquare:removeWorldObject(worldObject)
            for index, value in ipairs(self.worldObjects) do
                if value == worldObject then
                    table.remove(self.worldObjects, index)
                    return true
                end
            end
            return false
        end
        squares[liveKey] = liveSquare
        local function newWorldItem(id, fullType)
            local item = { id = id, fullType = fullType, modData = {} }
            function item:getID() return self.id end
            function item:getFullType() return self.fullType end
            function item:getType() return self.fullType end
            function item:getModData() return self.modData end
            return item
        end
        local function newWorldObject(item)
            local worldObject = { item = item }
            function worldObject:getItem() return self.item end
            function worldObject:getKeyId() return self.item.id end
            return worldObject
        end
        local inventory = { items = {} }
        function inventory:getItems() return self.items end
        function inventory:canAddItem() return true end
        function inventory:AddItem(item)
            self.items[#self.items + 1] = item
            return item
        end
        liveTree.WeaponHit = function(self)
            self.hits = self.hits + 1
            self.health = 0
            local log = newWorldItem("wood:1", "Base.Log")
            local splinters = newWorldItem("wood:2", "Base.Splinters")
            liveSquare.worldObjects[#liveSquare.worldObjects + 1] = newWorldObject(log)
            liveSquare.worldObjects[#liveSquare.worldObjects + 1] = newWorldObject(splinters)
        end
        local axe = {
            fullType = "Base.Axe",
            hasTag = function(_, tag) return tag == "chop" end,
            getTreeDamage = function() return 35 end,
            isBroken = function() return false end,
        }
        function axe:getFullType() return self.fullType end
        function axe:getID() return "axe:1" end
        local moveCalls = 0
        local moveStopDistance
        local liveToolCreated = false
        local enduranceChecks = 0
        local body = {
            x = 2.5, y = 4.5, z = 0, primary = nil,
            inventory = inventory,
            getPrimaryHandItem = function(self) return self.primary end,
            getInventory = function(self) return self.inventory end,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getMoodles = function() return nil end,
            isEnduranceSufficientForAction = function()
                enduranceChecks = enduranceChecks + 1
                return false
            end,
            setVariable = function() end,
            faceLocationF = function() end,
            setPrimaryHandItem = function(self, item) self.primary = item end,
        }
        ItemTag = { CHOP_TREE = "chop" }
        local hammer = {
            fullType = "Base.Hammer",
            hasTag = function(_, tag) return tag == "chop" end,
            getTreeDamage = function() return 0 end,
            isBroken = function() return false end,
        }
        local rejectedHammer, hammerReason = Service.Internal.inspectLiveTool(hammer)
        T.falsy(rejectedHammer,
            "live lumber rejects a zero-damage hammer despite its chop tag")
        T.equal(hammerReason, "tool_cannot_chop",
            "live lumber reports the native zero-damage tool")

        PNC.BehaviorCommon = {
            MoveRecord = function(_, zombie, _, _, _, _, stopDistance)
                moveCalls = moveCalls + 1
                moveStopDistance = stopDistance
                zombie.lastMoveReason = "lumber"
            end,
            HaltMovement = function() end,
        }
        PNC.Equipment = {
            EnsureCombatHands = function() return true, "server_replica" end,
            CreateItem = function(fullType)
                liveToolCreated = fullType == "Base.Axe"
                return axe
            end,
        }
        records.live = {
            id = "live", alive = true, x = 2.5, y = 4.5, z = 0,
            fatigue = 0,
            presenceState = "live", equipment = { primaryFullType = "Base.Axe" },
            runtime = {},
        }
        local liveZombieLookup = function(id)
            return tostring(id) == "live" and body or nil
        end
        PNC.Registry.GetLiveZombie = liveZombieLookup
        local liveZone = Service.CreateZone({
            id = "lumber:live", minX = 3, minY = 3, maxX = 4, maxY = 4, z = 0,
        })
        Service.ScanZone(liveZone.id, 32)
        T.truthy(Service.AssignWorker(liveZone.id, "live"))
        local liveLease = { npcId = "live", leaseId = "lease:live",
            executionMode = "LIVE" }
        T.truthy(Service.StartJob(liveLease), "live job start")
        now = 5000
        T.truthy(Service.TickJob(liveLease), "live travel tick")
        T.equal(moveCalls, 1, "live lumber reissues movement when not adjacent")
        T.equal(moveStopDistance, 0.25,
            "live lumber uses a tight native approach stop distance")

        local travelResetCalls = 0
        PNC.PathService = {
            Commands = {
                Reset = function(_, _, reason)
                    travelResetCalls = travelResetCalls + 1
                    T.equal(reason, "lumber_travel_stall",
                        "live travel watchdog identifies its reset reason")
                    return true, "reset"
                end,
            },
        }
        now = 18000
        local recoveredTravel, recoveredComplete, recoveredReason =
            Service.TickJob(liveLease)
        T.truthy(recoveredTravel and not recoveredComplete,
            "stalled live travel remains recoverable")
        T.equal(recoveredReason, "lumber_travel_recovery",
            "stalled live travel reports a bounded recovery")
        T.equal(travelResetCalls, 1,
            "stalled live travel resets the shared path lane once")
        T.equal(Service.GetJob("live").phase, "WAITING_FOR_TRAVEL",
            "stalled live travel exposes its recovery phase")

        squares[liveKey] = nil
        now = 20000
        local waitingTick, waitingComplete = Service.TickJob(liveLease)
        T.truthy(waitingTick and not waitingComplete,
            "live lumber waits for an unloaded target chunk")
        T.equal(Service.GetTree(liveKey).status, "IN_PROGRESS",
            "unloaded live target is not invalidated")
        T.equal(Service.GetJob("live").phase, "WAITING_FOR_TREE_CHUNK",
            "unloaded live target exposes its wait phase")
        T.equal(records.live.runtime.lumber.waitingFor, "world",
            "unloaded live target publishes a world wait diagnostic")
        squares[liveKey] = liveSquare
        body.x, records.live.x = 3.5, 3.5
        local originalLiveHit = liveTree.WeaponHit
        liveTree.WeaponHit = function(self)
            self.hits = self.hits + 1
        end
        now = 23000
        local noDamageTick, noDamageComplete, noDamageReason =
            Service.TickJob(liveLease)
        T.truthy(noDamageTick and not noDamageComplete,
            "live lumber detects a hit without native tree progress")
        T.equal(noDamageReason, "tool_zero_tree_damage",
            "live lumber reports zero native tree damage")
        T.equal(Service.GetJob("live").phase, "WAITING_FOR_TOOL",
            "zero native damage pauses live work for tool recovery")
        liveTree.WeaponHit = originalLiveHit
        now = 24500
        T.truthy(Service.TickJob(liveLease), "live chopping tick")
        T.truthy(liveToolCreated, "live lumber materialized the configured axe")
        T.equal(body.primary, axe, "live lumber equips the axe in the primary hand")
        T.equal(#inventory.items, 1, "live lumber owns the axe in the inventory")
        T.truthy(fatigueReads > 0,
            "live lumber reads the NPC-owned fatigue system")
        T.equal(enduranceChecks, 0,
            "live lumber never probes player endurance or Moodles")
        T.equal(liveTree.hits, 2, "server live tree hit")
        T.equal(Service.GetTree(liveKey).status, "DEPLETED",
            "live tree depletion")
        local liveOutputEffect = Service.GetTree(liveKey).outputEffect
        T.equal(liveOutputEffect.state, "PENDING",
            "live output remains pending for floor pickup")
        T.equal(liveOutputEffect.deliveryMode, "WORLD_FLOOR",
            "live output records its world-floor delivery mode")
        T.equal(liveOutputEffect.lootSource, "vanilla_tree_loot",
            "live output records the vanilla tree loot source")
        T.equal(#liveSquare.worldObjects, 2,
            "live tree produced its vanilla floor objects")
        T.equal(liveOutputEffect.items[1].fullType, "Base.Log",
            "live output captures the vanilla floor item type")
        T.equal(liveOutputEffect.items[1].id, "wood:1",
            "live output captures the vanilla floor item identity")
        T.equal(liveOutputEffect.items[2].fullType, "Base.Splinters",
            "live output captures secondary vanilla loot")
        T.equal(liveOutputEffect.actualQuantity, 2,
            "live output captures the complete loot quantity")
        T.equal(liveSquare.worldObjects[1]:getItem():getModData().PNC_LumberOutputEffectVersion,
            1,
            "live output uses the current item marker schema")
        T.equal(#outputs, 1, "live output is owned by vanilla")

        PNC.Registry.GetLiveZombie = function() return nil end
        now = 25000
        local workerWaitTick, workerWaitComplete = Service.TickJob(liveLease)
        T.truthy(workerWaitTick and not workerWaitComplete,
            "live output waits when its NPC body is unavailable")
        T.equal(Service.GetJob("live").phase, "WAITING_FOR_WORKER",
            "live output records the missing worker phase")
        T.equal(liveOutputEffect.waitReason, "LUMBER_LIVE_WORKER_REQUIRED",
            "live output exposes the missing worker in the ledger")
        PNC.Registry.GetLiveZombie = liveZombieLookup

        -- Live output is a durable delivery pipeline: the worker performs a one-shot
        -- grab animation, removes the exact tagged floor item, carries it to the
        -- selected stockpile, performs a deposit animation, then transfers it into
        -- storage. These mocks model only the engine boundaries needed by that flow.
        local stockpile = { id = "storage:1" }
        local transferCalls, activityCalls = 0, 0
        PNC.AnimationScenes = {
            Request = function(record, _, sceneID)
                record.runtime.lastAnimationScene = {
                    id = sceneID, reason = "completed",
                }
                return true
            end,
            Stop = function() end,
        }
        PNC.Inventory.CaptureLooseInventory = function(record, actor)
            record.inventory = { items = {} }
            for _, item in ipairs(actor.inventory.items) do
                record.inventory.items[#record.inventory.items + 1] = {
                    id = item:getID(), type = item:getFullType(), stack = 1,
                }
            end
            return true
        end
        PNC.HomeDutyService = {
            GetBase = function()
                return { id = "base:1", factionId = "faction:1",
                    settlementId = "settlement:1" }
            end,
        }
        PNC.StockpileAccessService = {
            FindNearest = function()
                return { id = "node:1", storageId = "storage:1",
                    x = 6.0, y = 6.0, z = 0 }
            end,
        }
        PNC.ColonyStorageRepository = {
            Get = function(id) return id == stockpile.id and stockpile or nil end,
        }
        PNC.ColonyStorageService = {
            LiveNPCSource = function(record, item, quantity, actor)
                return { record = record, item = item, quantity = quantity,
                    actor = actor }
            end,
            TransferIntoStorage = function(_, source, quantity)
                transferCalls = transferCalls + quantity
                source.item.stack = source.item.stack - quantity
                return true
            end,
            RecordActivity = function() activityCalls = activityCalls + 1 end,
        }
        body.x, body.y, records.live.x, records.live.y = 4.5, 4.5, 4.5, 4.5
        now = 26000
        local outputTick = Service.TickJob(liveLease)
        T.truthy(outputTick, "live output approaches its floor loot")
        now = 26500
        outputTick = Service.TickJob(liveLease)
        T.truthy(outputTick, "live output completes its grab animation")
        T.equal(liveOutputEffect.pickupState, "NPC_INVENTORY",
            "live output records the worker pickup")
        T.equal(#liveSquare.worldObjects, 0,
            "live pickup removes the tagged floor item")
        T.equal(#inventory.items, 3,
            "live pickup adds floor loot alongside the equipped axe")
        T.equal(Service.GetJob("live").phase, "OUTPUT_DESTINATION_APPROACH",
            "live pickup advances to stockpile travel")
        T.equal(liveOutputEffect.destinationNodeId, "node:1",
            "live output persists the selected stockpile node")
        T.equal(liveOutputEffect.destinationStorageId, "storage:1",
            "live output persists the selected storage")
        body.x, body.y, records.live.x, records.live.y = 6.0, 6.0, 6.0, 6.0
        now = 28000
        outputTick = Service.TickJob(liveLease)
        T.truthy(outputTick, "live output approaches the stockpile")
        now = 28500
        outputTick = Service.TickJob(liveLease)
        T.truthy(outputTick, "live output starts its deposit animation")
        now = 29000
        local outputWorked, outputComplete = Service.TickJob(liveLease)
        T.truthy(outputWorked and outputComplete,
            "live output deposits and completes the lumber job")
        T.equal(transferCalls, 2, "live output transfers all loot to storage")
        T.equal(activityCalls, 1, "live output records stockpile activity")
        T.equal(liveOutputEffect.state, "APPLIED",
            "live output ledger reaches applied state")
        T.equal(liveOutputEffect.pickupState, "STOCKPILE",
            "live output records final delivery")
        T.falsy(Service.GetJob("live").pendingOutput,
            "live output clears the durable pending batch")

        local missingTool = {
            id = "missing-tool", alive = true, equipment = {}, inventory = {},
        }
        local missingDiagnostic = Service.GetToolDiagnostic(missingTool, nil)
        T.falsy(missingDiagnostic.usable, "missing lumber tool is not usable")
        T.equal(missingDiagnostic.reason, "lumber_tool_missing",
            "lumber diagnostic identifies the missing tool")
        local abstractDiagnostic = Service.GetToolDiagnostic(records.worker, nil)
        T.truthy(abstractDiagnostic.usable,
            "abstract lumber diagnostic accepts the canonical equipped axe")
        T.equal(abstractDiagnostic.source, "canonical_inventory",
            "abstract lumber diagnostic identifies its source")

        -- Management snapshots expose the WorkService bridge without replacing the
        -- LumberService tree ledger as the source of execution state.
        local liveJob = Service.GetJob("live")
        liveJob.workOrderId = "work:live"
        PNC.WorkRepository = {
            Get = function(id)
                return id == "work:live" and {
                    status = "WORKING", progress = 0, requiredWork = 1,
                } or nil
            end,
        }
        local liveSnapshot = Service.GetSnapshot(liveZone.id)
        T.equal(liveSnapshot.workers[1].executionMode, "LIVE",
            "lumber snapshot reports live execution")
        T.equal(liveSnapshot.workers[1].workOrderId, "work:live",
            "lumber snapshot reports durable work order")
        T.equal(liveSnapshot.workers[1].workOrderStatus, "WORKING",
            "lumber snapshot reports work order status")
    end)

    T.test("lumber_work_adapter", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local records = {
            worker = { id = "worker", runtime = {}, orderSpec = {
                kind = "production_work", workOrderId = "work:1",
            } },
        }
        local job = {
            id = "lumber-job:1", npcId = "worker", zoneId = "zone:1",
            active = true, state = "READY", phase = "WAITING", targetKey = nil,
        }
        local order
        local registrations = {}
        local tickComplete = false
        local addedProgress = 0
        local releasedTree = nil
        local queueCalls = 0
        local worldEffectProviders = {}
        local worldEffectHandlers = {}

        local status = {
            CANCELLED = "CANCELLED", COMPLETED = "COMPLETED", FAILED = "FAILED",
            CANCELLING = "CANCELLING",
            TRAVEL_TO_STATION = "TRAVEL_TO_STATION", WORKING = "WORKING",
            WAITING_RESOURCE = "WAITING_RESOURCE",
            WAITING_FOR_WORLD = "WAITING_FOR_WORLD",
            WAITING_FOR_WORKER = "WAITING_FOR_WORKER",
            TRAVEL_TO_STOCKPILE = "TRAVEL_TO_STOCKPILE",
        }

        PNC = {
            WorkDefinitions = { STATUS = status },
            WorkService = {
                Internal = {
                    setLiveOrder = function(record, value, target, phase)
                        record.orderSpec = {
                            kind = "production_work", workOrderId = value.id,
                            operation = "LUMBER", x = target.x, y = target.y,
                            z = target.z, phase = phase,
                        }
                    end,
                },
                Commands = {
                    Queue = function(spec)
                        queueCalls = queueCalls + 1
                        order = {
                            id = "work:1", operation = spec.operation,
                            payload = spec.payload, requiredWork = spec.requiredWork,
                            status = "QUEUED", priority = spec.priority,
                        }
                        return order
                    end,
                    AddProgress = function(_, _, amount)
                        addedProgress = addedProgress + amount
                        order.status = "COMPLETED"
                        return true
                    end,
                },
                Queries = {
                    Get = function() return order end,
                },
                RegisterTargetProvider = function(operation, handler)
                    registrations.target = { operation, handler }
                    return true
                end,
                RegisterExecution = function(operation, handler)
                    registrations.execution = { operation, handler }
                    return true
                end,
                RegisterAbstractExecution = function(operation, handler)
                    registrations.abstract = { operation, handler }
                    return true
                end,
                CompletionHandlers = {}, CancellationHandlers = {},
            },
            WorldEffectService = {
                RegisterProvider = function(id, provider)
                    worldEffectProviders[id] = provider
                    return true
                end,
                Register = function(kind, handler)
                    worldEffectHandlers[kind] = handler
                    return true
                end,
            },
            LumberService = {
                Data = {
                    jobs = { worker = job },
                    trees = {
                        ["tree:1"] = {
                            key = "tree:1",
                            worldEffect = { id = "remove:1", kind = "TREE_REMOVE",
                                state = "PENDING" },
                            outputEffect = { id = "output:1", kind = "LUMBER_OUTPUT",
                                state = "PENDING" },
                        },
                    },
                },
                GetJob = function() return job end,
                GetZone = function() return {
                    enabled = true,
                    bounds = { minX = 10, minY = 20, maxX = 12, maxY = 22,
                        minZ = 0, maxZ = 0 },
                } end,
                GetTree = function() return nil end,
                FindApproach = function() return nil end,
                TickJob = function() return true, tickComplete, "zone_exhausted" end,
                ReleaseTree = function(key) releasedTree = key end,
                ApplyDeferredTreeRemoval = function() return true, "TREE_REMOVED" end,
            },
            Registry = { Get = function(id) return records[tostring(id)] end },
            WorkRepository = { MarkDirty = function() end },
        }

        local mockLumberService = {}
        for key, value in pairs(PNC.LumberService) do
            mockLumberService[key] = value
        end
        T.load("ProjectHoomans", "server",
            "PNC/Lumber/PNC_LumberRuntime.lua")
        for key, value in pairs(mockLumberService) do
            PNC.LumberService[key] = value
        end
        local Adapter = PNC.LumberWorkAdapter
        T.equal(registrations.target[1], "LUMBER", "lumber target registration")
        T.equal(registrations.execution[1], "LUMBER", "lumber execution registration")
        T.equal(registrations.abstract[1], "LUMBER",
            "abstract lumber execution registration")
        T.truthy(worldEffectProviders.LUMBER,
            "lumber world-effect provider registration")
        T.truthy(worldEffectHandlers.TREE_REMOVE,
            "tree removal world-effect registration")
        local lumberProvider = worldEffectProviders.LUMBER
        local ledgerOwners = lumberProvider.List()
        T.equal(#ledgerOwners, 1, "lumber provider lists output-bearing trees")
        local ledgerEffects = lumberProvider.GetEffects(ledgerOwners[1])
        T.equal(#ledgerEffects, 2,
            "lumber provider exposes removal and output effects")
        T.truthy(lumberProvider.IsPending(ledgerOwners[1], ledgerEffects[1]),
            "tree removal remains owned by the world-effects pump")
        T.falsy(lumberProvider.IsPending(ledgerOwners[1], ledgerEffects[2]),
            "lumber output is not auto-applied as a world mutation")

        local ensured, queued = Adapter.EnsureOrder(job)
        T.truthy(ensured, "work order created")
        T.equal(queued.payload.lumberJobId, job.id, "tree job payload persisted")
        T.equal(queued.payload.npcId, "worker", "worker payload persisted")
        T.equal(queueCalls, 1, "lumber order queued once")
        T.equal(records.worker.activeBehavior, "Lumber:WAITING_FOR_WORKER",
            "queued lumber order publishes its worker wait")
        T.equal(records.worker.runtime.lumber.waitingFor, "worker",
            "queued lumber order identifies the missing lease")
        order.workerId = "worker"

        local target = registrations.target[2](order, records.worker)
        T.truthy(target.ok, "zone target acquired")
        T.equal(target.target.x, 11.5, "zone target x")
        T.equal(target.target.y, 21.5, "zone target y")

        local executed = registrations.execution[2](order, {
            npcId = "worker", leaseId = "lease:1", executionMode = "LIVE",
        })
        T.truthy(executed, "tree execution delegated")
        T.equal(job.leaseId, "lease:1", "work lease bound to tree job")
        T.equal(job.workOrderId, order.id, "work order bound to tree job")

        job.approach = { x = 11.5, y = 21.5, z = 0 }
        job.phase = "CHOPPING"
        job.targetKey = "tree:1"
        local trackedTree = ledgerOwners[1]
        trackedTree.maxWork, trackedTree.remainingWork = 100, 60
        local activeLedgerEffects = lumberProvider.GetEffects(trackedTree)
        T.equal(#activeLedgerEffects, 3,
            "lumber provider exposes the active tree ledger alongside effects")
        T.equal(activeLedgerEffects[3].kind, "LUMBER_WORK",
            "active lumber ledger uses a debug-only work effect")
        T.equal(activeLedgerEffects[3].progress, 40,
            "active lumber ledger reports tree progress")
        T.falsy(lumberProvider.IsPending(trackedTree, activeLedgerEffects[3]),
            "active lumber ledger cannot be auto-applied as a world mutation")
        executed = registrations.execution[2](order, {
            npcId = "worker", leaseId = "lease:1", executionMode = "LIVE",
        })
        T.truthy(executed, "chopping phase remains executable")
        T.equal(order.status, status.WORKING,
            "lumber phase projects working status to the scheduler")
        T.equal(order.phase, "CHOPPING",
            "lumber phase projects the live phase to the order")

        job.targetKey = nil
        tickComplete = true
        executed = registrations.execution[2](order, {
            npcId = "worker", leaseId = "lease:1", executionMode = "LIVE",
        })
        T.truthy(executed, "zone completion delegated")
        T.equal(addedProgress, 1, "work order advances only after zone exhaustion")

        Adapter.Complete(order)
        T.falsy(job.active, "completion retires lumber job")
        T.equal(releasedTree, nil, "completion does not release an unclaimed tree")

        job.active, job.state, job.phase = true, "READY", "WAITING"
        job.workOrderId, job.leaseId, job.targetKey = order.id, "lease:2", "tree:1"
        order.status = "WAITING_FOR_WORKER"
        T.truthy(Adapter.Cancel(order), "worker release is recoverable")
        T.truthy(job.active, "worker release keeps lumber job active")
        T.equal(job.workOrderId, order.id,
            "worker release keeps the durable order link for requeue")
        T.equal(releasedTree, "tree:1", "worker release returns tree claim")
        T.equal(Adapter.Reconcile(), 1,
            "reconcile keeps a recoverable lumber order linked")
        T.equal(queueCalls, 1, "reconcile does not duplicate a recoverable order")

        job.workOrderId, job.leaseId, job.targetKey = order.id, "lease:3", "tree:2"
        order.status = status.CANCELLING
        order.cancellationRequested = true
        T.truthy(Adapter.Cancel(order), "cancellation handled")
        T.falsy(job.active, "cancellation retires lumber job")
    end)

    T.test("nearby_water", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function square(x, y, objects)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                getObjects = function() return list(objects or {}) end,
                getWorldObjects = function() return list({}) end,
            }
        end

        local function waterItem(id, amount, tainted)
            local fluid = {
                getFluidTypeString = function() return tainted and "TaintedWater"
                    or "Water" end,
            }
            local container = {
                amount = amount,
                getItems = function() return list({}) end,
                isEmpty = function(self) return self.amount <= 0 end,
                getPrimaryFluid = function() return fluid end,
                getAmount = function(self) return self.amount end,
                contains = function() return tainted == true end,
                removeFluid = function(self, value)
                    self.amount = math.max(0, self.amount - value)
                    return { amount = value }
                end,
            }
            local item = {
                amount = amount,
                getID = function() return id end,
                getFullType = function() return "Base.WaterBottle" end,
                getFluidContainer = function() return container end,
                isTaintedWater = function() return tainted == true end,
                syncItemFields = function() end,
            }
            return item, container
        end

        local cleanItem, cleanContainer = waterItem(2, 1.0, false)
        local taintedItem = waterItem(1, 1.0, true)
        local cupboard = {
            getContainer = function()
                return { getItems = function() return list({ taintedItem, cleanItem }) end }
            end,
        }
        local originSquare = square(10, 10, { cupboard })
        local cell = {
            getGridSquare = function(_, x, y)
                if x == 10 and y == 10 then return originSquare end
                return nil
            end,
        }
        local body = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        local faucetAmount = 10
        local faucet = {
            getID = function() return 7 end,
            hasFluid = function() return true end,
            getFluidAmount = function() return faucetAmount end,
            getFluidContainer = function() return {
                isEmpty = function() return false end,
                isWaterOnlySource = function() return true end,
            } end,
            isTaintedWater = function() return false end,
            -- Build 42.20's finite IsoObject source-consumption API.
            useFluid = function(_, amount)
                local consumed = math.min(faucetAmount, amount)
                faucetAmount = faucetAmount - consumed
                return consumed
            end,
            moveFluidToTemporaryContainer = function(_, amount)
                faucetAmount = faucetAmount - amount
                return { amount = amount }
            end,
        }
        local faucetSquare = square(9, 10, { faucet })
        local faucetBody = {
            getX = function() return 8.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        getCell = function() return cell end
        getTimestampMs = function() return 1000 end
        Fluid = { TaintedWater = "TaintedWater" }
        FluidContainer = { DisposeContainer = function() end }

        PNC = {}
        local Locator = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_NearbyResourceLocator.lua")
        PNC.NearbyResourceLocator = Locator
        local Service = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_NearbyWaterService.lua")

        local located = Locator.Find(body, {
            cell = cell, radius = 1,
            accept = function(entry) return entry.item == cleanItem end,
        })
        T.equal(located.item, cleanItem, "locator selects the nearest accepted item")

        local record = { id = "npc:water" }
        PNC.Registry = { GetLiveZombie = function() return body end }
        PNC.IndividualNeeds = { Get = function() return 0.40 end }
        local source = Service.Find(record)
        T.equal(source.item, cleanItem, "water service rejects tainted containers")
        T.equal(Service.DesiredLiters(record, 1.0), 0.80,
            "water amount follows the NPC thirst requirement")
        local ok, consumed, remaining = Service.Consume(record, source, 0.80)
        T.truthy(ok, "clean water is consumed server-side")
        T.equal(consumed, 0.80, "only the required liters are removed")
        T.near(remaining, 0.20, 0.000001, "remaining liters are reported")
        T.near(cleanContainer.amount, 0.20, 0.000001,
            "the original water container is preserved and partially drained")

        cell.getGridSquare = function(_, x, y)
            if x == 9 and y == 10 then return faucetSquare end
            if x == 10 and y == 10 then return originSquare end
            return nil
        end
        PNC.Registry.GetLiveZombie = function() return faucetBody end
        local faucetSource = Service.Find({ id = "npc:faucet" })
        T.equal(faucetSource.kind, "faucet", "nearby faucet is a water source")
        T.truthy(Service.IsFillableFaucet(faucet),
            "a source with a supported transfer mutation is refillable")
        local exactFaucet = Service.FindAt({ id = "npc:faucet" }, 9, 10, 0)
        T.equal(exactFaucet.object, faucet,
            "an explicitly clicked faucet resolves on the server")
        local approach, approaches = Service.BuildApproach(
            { id = "npc:faucet" }, exactFaucet)
        T.equal(approach.x, 10.5, "faucet approach uses an adjacent square")
        T.equal(approach.y, 10.5, "faucet approach never targets its occupied tile")
        T.equal(approach.interactionFacing, "W", "NPC faces the faucet after arrival")
        T.truthy(#approaches >= 1, "faucet exposes retryable approach candidates")
        local faucetOK, faucetConsumed = Service.Consume(
            { id = "npc:faucet" }, faucetSource, 0.8)
        T.truthy(faucetOK, "clean faucet water is consumable")
        T.equal(faucetConsumed, 0.8, "faucet supplies the requested liters")
        T.near(faucetAmount, 9.2, 0.000001,
            "faucet consumption mutates the live source amount")

        local infiniteFaucet = {
            hasFluid = function() return true end,
            getFluidAmount = function() return 10000 end,
            getFluidCapacity = function() return 10000 end,
            getFluidContainer = function() return {
                isEmpty = function() return true end,
                getAmount = function() return 0 end,
                isWaterOnlySource = function() return true end,
            } end,
            transferFluidTo = function(_, _, amount) return amount end,
        }
        local infiniteAmount = infiniteFaucet.getFluidAmount()
        T.truthy(Service.IsCleanFaucet(infiniteFaucet),
            "a Build 42 infinite sink remains valid with an empty exposed container")
        T.truthy(Service.IsInfiniteFaucet(infiniteFaucet),
            "the Build 42 10000-unit source sentinel is recognized as infinite")
        T.truthy(Service.IsFillableFaucet(infiniteFaucet),
            "the real transferFluidTo API marks an infinite sink refillable")
        local infiniteOK, infiniteConsumed = Service.Consume(
            { id = "npc:infinite-faucet" }, {
                kind = "faucet", object = infiniteFaucet,
                x = 9, y = 10, z = 0,
            }, 0.8)
        T.truthy(infiniteOK, "an infinite sink supplies water without a finite amount")
        T.equal(infiniteConsumed, 0.8,
            "infinite sink consumption reports the requested liters")
        T.equal(infiniteFaucet.getFluidAmount(), infiniteAmount,
            "infinite sink consumption does not debit the engine source sentinel")

        cell.getGridSquare = function() return nil end
        PNC.Registry.GetLiveZombie = function()
            return { getX = function() return 50 end,
                getY = function() return 50 end,
                getZ = function() return 0 end }
        end
        local unloaded, unloadedReason = Service.Resolve(
            { id = "npc:unloaded" }, "missing-water")
        T.falsy(unloaded, "unloaded water does not produce a stale source")
        T.equal(unloadedReason, "WATER_WORLD_UNLOADED",
            "unloaded water reports a retryable world state")

        -- Hydration planning reuses one decision boundary for container drinking,
        -- refilling, and direct world drinking. The live source is selected only for
        -- the refill plan and remains the same source key for the activity.
        cell.getGridSquare = function(_, x, y)
            if x == 9 and y == 10 then return faucetSquare end
            if x == 10 and y == 10 then return originSquare end
            return nil
        end
        PNC.Registry.GetLiveZombie = function() return faucetBody end
        local planRecord = { id = "npc:hydration-plan", alive = true }
        local planBottle = { id = "plan-bottle", type = "Base.WaterBottle" }
        local planDescription = {
            amount = 0, capacity = 1, freeCapacity = 1,
            canDrink = false, canFill = true,
        }
        local planBottleRef = planBottle
        PNC.Inventory = {
            GetWaterContainer = function() return planBottleRef end,
            FindWaterContainer = function() return planBottleRef end,
            DescribeLiquidContainer = function() return planDescription end,
            ReconcileWaterContainer = function() end,
        }
        PNC.NPCSupplyService = {
            HasPersonalSupply = function() return false end,
        }
        local refillPlan = Service.ResolveHydrationPlan(planRecord)
        T.equal(refillPlan.action, "fill_container",
            "an empty liquid container prefers refill")
        T.equal(refillPlan.containerID, "plan-bottle",
            "the refill plan carries the selected container")
        T.equal(refillPlan.source.object, faucet,
            "the refill plan carries the selected clean source")
        local selectedSourceKey = refillPlan.sourceKey
        local manualRefillPlan = Service.ResolveHydrationPlan(planRecord, "refill")
        T.equal(manualRefillPlan.action, "fill_container",
            "manual refill uses the dedicated refill planning mode")
        T.equal(manualRefillPlan.sourceKey, selectedSourceKey,
            "manual refill reuses the hydration source identity")
        planDescription.canDrink = true
        planDescription.canFill = true
        planDescription.amount = 1
        planDescription.freeCapacity = 0
        local refreshedDrinkPlan = Service.ResolveHydrationPlan(planRecord)
        T.equal(refreshedDrinkPlan.action, "drink_container",
            "a stale cached refill plan is re-evaluated when the bottle becomes full")
        Service.InvalidateHydrationPlan(planRecord)
        local drinkPlan = Service.ResolveHydrationPlan(planRecord)
        T.equal(drinkPlan.action, "drink_container",
            "a container with water is preferred before world drinking")
        T.equal(drinkPlan.containerID, "plan-bottle",
            "container drinking keeps the planned container identity")
        Service.InvalidateHydrationPlan(planRecord)
        local fullRefillPlan, fullRefillReason = Service.ResolveHydrationPlan(
            planRecord, "refill")
        T.falsy(fullRefillPlan, "manual refill rejects a full container")
        T.equal(fullRefillReason, "WATER_CONTAINER_FULL",
            "manual refill reports a full container instead of generic hydration failure")
        planBottleRef = nil
        planDescription.canDrink = false
        planDescription.canFill = false
        Service.InvalidateHydrationPlan(planRecord)
        local worldPlan = Service.ResolveHydrationPlan(planRecord)
        T.equal(worldPlan.action, "drink_source",
            "direct world drinking is the final fallback without a container")
        T.equal(worldPlan.sourceKey, selectedSourceKey,
            "the shared source identity remains stable across hydration decisions")

        PNC.NPCSupplyService.HasPersonalSupply = function()
            return true, "Base.WaterBottle", "personal-bottle-1"
        end
        Service.InvalidateHydrationPlan(planRecord)
        local genericDrinkPlan = Service.ResolveHydrationPlan(planRecord)
        T.equal(genericDrinkPlan.action, "drink_container",
            "generic personal hydration remains an inventory action")
        T.equal(genericDrinkPlan.activityItemID, "personal-bottle-1",
            "generic personal hydration preserves the selected item identity")
    end)

    T.test("scavenge_animation_scenes", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local registered = {}
        PNC = { AnimationScenes = {
            Register = function(id, definition)
                registered[id] = definition
                return true
            end,
        } }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Scavenge/PNC_ScavengeAnimationScenes.lua")

        T.equal(registered["scavenge.loot"].bump, "Loot",
            "standard container scene")
        T.equal(registered["scavenge.loot_high"].bump, "LootHigh",
            "high container scene")
        T.equal(registered["scavenge.loot_low"].bump, "LootLow",
            "floor and corpse scene")
        T.equal(registered["scavenge.loot"].durationMs, 650,
            "loot presentation stays brief")
        for _, id in ipairs({ "scavenge.loot", "scavenge.loot_high",
            "scavenge.loot_low" }) do
            T.equal(registered[id].pool, "scavenge.loot",
                "loot variants share one randomized pool")
        end
        T.truthy(registered["scavenge.loot"].interrupts.movement,
            "movement interrupts stale loot scenes")
    end)

    T.test("scavenge_context_provider", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" }, { "ProjectHoomans", "shared" } })

        local provider
        local policyState = {
            enabled = true,
            categories = {
                food = false, water = false, medical = false, weapons = false,
                ammo = false, tools = false, materials = false, clothing = false,
            },
            preferences = { containers = true, floorItems = true, corpses = true },
        }

        PNC = {
            Const = { ORDER_FOLLOW = "follow", COMPANION_COMMAND_RADIUS = 20 },
            ContextHub = {
                RegisterProvider = function(value) provider = value; return true end,
                ApplyOptionPresentation = function(option, presentation)
                    option.presentation = presentation
                end,
            },
            CompanionCommands = {
                CanPlayerCommand = function() return true end,
            },
            Client = {
                GetScavengePolicy = function() return policyState end,
                SetScavengeEnabled = function(enabled)
                    policyState.enabled = enabled == true
                    return true
                end,
                SetScavengeCategory = function(categoryId, enabled)
                    policyState.categories[categoryId] = enabled == true
                    return true
                end,
                SetScavengeCategories = function(map)
                    for k, _ in pairs(policyState.categories) do
                        policyState.categories[k] = map and map[k] == true or false
                    end
                    return true
                end,
                SetScavengePreferences = function(prefs)
                    policyState.preferences = prefs
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/WorldItems/PNC_WorldItemCategories.lua")

        local function newMenu()
            return {
                options = {},
                checked = {},
                addOption = function(self, title, _, callback)
                    local option = { title = title, callback = callback }
                    self.options[#self.options + 1] = option
                    return option
                end,
                addSubMenu = function(_, option, submenu)
                    option.submenu = submenu
                end,
                setOptionChecked = function(self, option, checked)
                    self.checked[option.title] = checked == true
                end,
            }
        end

        ISContextMenu = {
            getNew = function() return newMenu() end,
        }

        T.load("ProjectHoomans", "client",
            "PNC/UI/Context/Providers/PNC_ContextProvider_Scavenge.lua")
        T.truthy(provider, "dedicated scavenging context provider registered")

        local player = {
            getOnlineID = function() return 7 end,
            getUsername = function() return "owner" end,
        }
        local follower = { id = "bob", name = "Bob", record = {
            orderSpec = { kind = "follow", ownerOnlineID = 7 },
        } }
        local idleNpc = { id = "carl", name = "Carl", record = {
            orderSpec = { kind = "idle" },
        } }

        T.truthy(provider.isEnabled(follower, player),
            "current follower exposes category scavenging context")
        T.falsy(provider.isEnabled(idleNpc, player),
            "non-following NPC does not expose follow category scavenge submenu")

        local menu = newMenu()
        provider.addOptions(menu, follower, player)
        T.equal(#menu.options, 1, "scavenging uses a single submenu")
        local submenu = menu.options[1].submenu
        -- 1 global auto toggle + 13 categories + 1 Sources submenu + 1 Allow Stealing toggle + 1 Clear = 17 options
        T.equal(#submenu.options, 17, "submenu provides auto toggle, 13 categories, sources, allow stealing, and clear")

        submenu.options[1].callback()
        T.equal(policyState.enabled, false, "first option toggles auto-scavenge enabled flag")

        -- Toggle Food (option 2) and Medical (option 4)
        submenu.options[2].callback()
        submenu.options[4].callback()
        T.equal(policyState.categories.food, true, "toggled food category on")
        T.equal(policyState.categories.medical, true, "toggled medical category on")

        -- Sources submenu (third from last)
        local sourcesSub = submenu.options[#submenu.options - 2].submenu
        T.equal(#sourcesSub.options, 3, "sources submenu exposes containers, floor, corpses")
        sourcesSub.options[1].callback()
        T.equal(policyState.preferences.containers, false, "containers source preference toggled off")

        -- Allow Stealing in Settlements toggle
        submenu.options[#submenu.options - 1].callback()
        T.equal(policyState.preferences.allowStealing, true, "allow stealing checkbox toggles settlement stealing on")

        -- Clear Categories (last option)
        submenu.options[#submenu.options].callback()
        T.equal(policyState.categories.food, false, "clear resets food category")
        T.equal(policyState.categories.medical, false, "clear resets medical category")
    end)
end)

return T.finish("farming_lumber_fishing.farming_lumber_fishing_bravo")
