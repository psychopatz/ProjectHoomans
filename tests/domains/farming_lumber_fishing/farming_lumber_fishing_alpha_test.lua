-- Consolidated ProjectHoomans domain test suite: farming_lumber_fishing/farming_lumber_fishing_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("farming_lumber_fishing.farming_lumber_fishing_alpha", function()
    T.test("farming_mechanics", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local function list(items)
            return {
                size = function() return #items end,
                get = function(_, index) return items[index + 1] end,
            }
        end

        local record = {
            id = "farmer_1",
            inventory = {
                items = {
                    seed_1 = { type = "Base.CabbageSeed", stack = 1 },
                },
            },
        }

        local fluid = {
            amount = 1,
            getAmount = function(self) return self.amount end,
            adjustAmount = function(self, value) self.amount = value end,
        }

        local waterItem = {
            isWaterSource = function() return true end,
            getFluidContainer = function() return fluid end,
            getFullType = function() return "Base.WateringCan" end,
            syncItemFields = function(self) self.synced = true end,
        }

        local nativeInventory = {
            getItems = function() return list({ waterItem }) end,
        }

        local body = {
            getInventory = function() return nativeInventory end,
            getPerkLevel = function() return 3 end,
        }

        local plant = {
            state = "plow",
            waterLvl = 0,
            nbOfGrow = 0,
            health = 50,
            fertilizer = 0,
            saveCount = 0,
            isAlive = function() return true end,
            canHarvest = function() return true end,
            seed = function(self, cropType, skill)
                self.seededType = cropType
                self.typeOfSeed = cropType
                self.seedSkill = skill
                self.state = "seeded"
            end,
            water = function(self, _, uses)
                self.waterLvl = math.min(100, self.waterLvl + uses * 10)
            end,
            fertilize = function(self, args)
                self.compost = args.compost == true
                self.fertilizer = self.fertilizer + 1
            end,
            saveData = function(self) self.saveCount = self.saveCount + 1 end,
        }

        local unplowedPlant = nil
        local dirtSquare = {
            getX = function() return 11 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getFloor = function() return { getSpriteName = function() return "blends_natural_01_64" end } end,
        }
        local concreteSquare = {
            getX = function() return 12 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getFloor = function() return { getSpriteName = function() return "blends_street_01_16" end } end,
        }
        local system = {
            hoursElapsed = 10,
            getLuaObjectAt = function(_, x, y, z)
                if x == 10 and y == 20 and z == 0 then return plant end
                if x == 11 and y == 20 and z == 0 then return unplowedPlant end
                return nil
            end,
            plow = function(_, sq)
                if sq == dirtSquare then
                    unplowedPlant = { state = "plow", waterLvl = 0 }
                end
            end,
            growPlant = function(_, target)
                target.nbOfGrow = target.nbOfGrow + 1
            end,
            harvest = function(_, target, player)
                target.harvestedBy = player
                target.state = "harvested"
            end,
        }

        SFarmingSystem = { instance = system }
        ZomboidGlobals = { farmingFluidContainerMillilitresPerUse = 250 }
        Perks = { Farming = "Farming" }
        farming_vegetableconf = { props = { Cabbages = { fullGrown = 5 } } }
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if x == 11 and y == 20 and z == 0 then return dirtSquare end
                    if x == 12 and y == 20 and z == 0 then return concreteSquare end
                    return {}
                end,
            }
        end

        PNC = {
            Core = { Now = function() return 1000 end },
            FarmingService = { Internal = {
                BaseFor = function()
                    return { factionId = "f1", colonyId = "c1" }
                end,
            } },
            Farming = {
                RectangleInfo = function()
                    return true, nil, {
                        minX = 10, maxX = 10, minY = 20, maxY = 20,
                        z = 0, width = 1, height = 1, tileCount = 1,
                    }
                end,
            },
            FarmingCatalog = {
                Resolve = function()
                    return {
                        typeOfSeed = "Cabbages",
                        seedTypes = { "Base.CabbageSeed" },
                    }
                end,
            },
            FarmingResearch = T.load("ProjectHoomans", "shared",
                "PNC/Core/Farming/PNC_FarmingResearch.lua"),
            Inventory = {
                CaptureLooseInventory = function() end,
                EnsureRecordInventory = function(target) return target.inventory end,
            },
            SupplyInventory = {
                RemoveCoreItemIds = function(target, ids)
                    target.inventory.items[ids[1]].stack = 0
                    return true
                end,
            },
        }

        local source = T.read("ProjectHoomans", "server",
            "PNC/Farming/PNC_PZFarmingAdapter.lua")
        T.falsy(string.find(source, "pcall", 1, true),
            "farming adapter does not hide engine failures with pcall")

        local Adapter = T.load("ProjectHoomans", "server",
            "PNC/Farming/PNC_PZFarmingAdapter.lua")
        PNC.ColonyStorageRepository = {
            GetPrimary = function() return { id = "storage-1" } end,
        }
        PNC.ColonyStorageService = {
            ReserveProductionMaterials = function(storageId, requirements)
                T.equal(storageId, "storage-1", "farming material storage")
                T.equal(requirements[1].itemTypes[1], "Base.TomatoSeed",
                    "farming material request")
                return {
                    id = "reservation-1",
                    requirements = {{ selectedType = "Base.TomatoSeed" }},
                }
            end,
            CollectProductionReservation = function()
                return true, { records = {}, itemIds = {} }
            end,
            ReleaseProductionReservation = function() return true end,
        }
        local farmingMaterials = T.load("ProjectHoomans", "server",
            "PNC/Farming/FarmingService/PNC_FarmingService_Materials.lua")
        local seedRuntime = {}
        T.truthy(farmingMaterials.EnsureSeed(record, nil, {
            seedTypes = { "Base.CabbageSeed" },
        }, seedRuntime), "existing seed is selected")
        T.equal(seedRuntime.activityItemFullType, "Base.CabbageSeed",
            "existing seed exposes its full type")
        local waterRuntime = {}
        T.truthy(farmingMaterials.EnsureWater(record, nil, waterRuntime, body),
            "existing water container is selected")
        T.equal(waterRuntime.activityItemFullType, "Base.WateringCan",
            "existing water container exposes its full type")
        local retrievedRuntime = {}
        T.truthy(farmingMaterials.RetrieveMaterial(record, { id = "farm-1" }, {
            "Base.TomatoSeed",
        }, retrievedRuntime), "reserved farming material is collected")
        T.equal(retrievedRuntime.activityItemFullType, "Base.TomatoSeed",
            "collected farming material keeps the reserved full type")
        local component = { region = {} }
        local tile = { x = 10, y = 20, z = 0 }

        local planted, plantReason = Adapter.Plant(record, body, component, tile, "cabbages")
        T.equal(planted, true, "planting succeeds")
        T.equal(plantReason, "PLANTED", "planting reason")
        T.equal(plant.seededType, "Cabbages", "vanilla receives crop key")
        T.equal(record.inventory.items.seed_1.stack, 0, "seed item is consumed")

        local watered, waterReason = Adapter.Water(record, body, tile)
        T.equal(watered, true, "watering succeeds")
        T.equal(waterReason, "WATERED", "watering reason")
        T.equal(plant.waterLvl, 10, "plant receives one water use")
        T.equal(fluid.amount, 0.75, "fluid amount is reduced")
        T.equal(waterItem.synced, true, "fluid item is synchronized")

        local growth, growthReason = Adapter.ApplyResearchEffect(
            component, "fast_growth", body)
        T.equal(growth, true, "fast growth succeeds")
        T.equal(growthReason, "PLOT_GROWN", "fast growth uses vanilla grow result")
        T.truthy(plant.nbOfGrow > 5, "fast growth reaches harvest level")

        local boosted, boostReason = Adapter.ApplyResearchEffect(
            component, "boost_yield", body)
        T.equal(boosted, true, "yield boost succeeds")
        T.equal(boostReason, "YIELD_BOOSTED", "yield boost reason")
        T.equal(plant.bonusYield, true, "vanilla bonus-yield flag is enabled")

        local fertilized, fertilizerReason = Adapter.ApplyResearchEffect(
            component, "fertilize", body)
        T.equal(fertilized, true, "fertilizer effect succeeds")
        T.equal(fertilizerReason, "FERTILIZER_APPLIED", "fertilizer reason")
        T.equal(plant.compost, true, "vanilla compost path is used")

        local gmo, gmoReason = Adapter.ApplyResearchEffect(
            component, "gmo_upgrade", body)
        T.equal(gmo, true, "GMO effect succeeds")
        T.equal(gmoReason, "GMO_UPGRADE_APPLIED", "GMO reason")
        T.equal(plant.health, 100, "GMO raises plant health")
        T.equal(plant.cursed, false, "GMO clears cursed state")

        local harvested, harvestReason = Adapter.Harvest(record, body, tile)
        T.equal(harvested, true, "harvesting succeeds")
        T.equal(harvestReason, "HARVESTED", "harvesting reason")
        T.equal(plant.harvestedBy, body, "vanilla receives the live farmer body")

        local okDirt = Adapter.CanPlowSquare(dirtSquare)
        local okConcrete, concreteReason = Adapter.CanPlowSquare(concreteSquare)
        T.equal(okDirt, true, "CanPlowSquare accepts natural dirt/grass floor")
        T.equal(okConcrete, false, "CanPlowSquare rejects street concrete floor")
        T.equal(concreteReason, "SQUARE_NOT_ARABLE", "concrete rejection reason")

        local plowed, plowReason = Adapter.Plow(record, body, { x = 11, y = 20, z = 0 })
        T.equal(plowed, true, "Adapter.Plow tills arable ground")
        T.equal(plowReason, "PLOWED", "plow return reason")
        T.equal(unplowedPlant and unplowedPlant.state, "plow", "system:plow creates furrow")
    end)

    T.test("farming_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local camped = true
        local fatigue = 0
        local record = { id = "farmer", alive = true, job = "Farmer", fatigue = fatigue,
            runtime = {} }
        local facility = { id = "farm:1", revision = 1 }
        local provider

        PNC = {
            Farming = { FARMER_JOB = "Farming" },
            FarmingService = {
                Internal = {
                    BaseFor = function() return { id = "base:1" } end,
                },
                HasConfiguredWork = function() return true end,
            },
            HomeDutyService = {
                IsCamped = function() return camped end,
                GetBase = function() return { id = "base:1" } end,
            },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return nil end,
            },
            SettlementRepository = {
                GetFacility = function() return facility end,
                GetComponent = function() return {} end,
            },
            FacilityService = {
                ListByCapability = function() return { facility } end,
                AcquireActivity = function() return { ok = true, target = true } end,
            },
            FacilityReservations = {
                HasCapacity = function() return true end,
            },
            WorkPolicy = {
                IsEnabled = function() return true end,
                GetPriority = function() return 1 end,
            },
            IndividualNeeds = {
                Get = function(target, needType)
                    return needType == "fatigue" and target.fatigue or nil
                end,
            },
            Tasking = {
                Commands = {
                    RegisterProvider = function(_, value)
                        provider = value
                        return true
                    end,
                },
            },
        }

        local loaded = T.load("ProjectHoomans", "server",
            "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
        T.equal(provider, nil,
            "legacy duplicate farming Tasking provider is retired under UnifiedWorkSystemV2")
        provider = PNC.FarmingService.Internal.Provider
        T.truthy(provider, "internal farming provider table retained for compatibility checks")
        T.equal(#provider.GetCandidates(record.id), 0,
            "camped NPC has no farming candidate")
        T.falsy(provider.Validate({ npcId = record.id, sourceRef = facility.id }),
            "camped farming candidate does not validate")
        local _, campReason = provider.Assign({ npcId = record.id,
            sourceRef = facility.id })
        T.equal(campReason, "NPC_CAMPED", "camped farming assignment is rejected")
        T.falsy(provider.Start({ npcId = record.id }),
            "camped farming task cannot start")
        T.falsy(provider.CanContinue({ npcId = record.id, facilityId = facility.id,
            componentId = "component:1", executionMode = "ABSTRACT" }),
            "camped farming lease cannot continue")

        camped = false
        record.job = nil
        record.affiliation = { role = "worker" }
        T.equal(#provider.GetCandidates(record.id), 1,
            "non-camped colonist with Farmer policy enabled (without farmer role) is eligible")

        record.fatigue = 0.90
        T.equal(#provider.GetCandidates(record.id), 0,
            "fatigued farmer has no planting candidate")
        T.falsy(provider.Validate({ npcId = record.id, sourceRef = facility.id }),
            "fatigued farming candidate does not validate")
        local _, fatigueReason = provider.Assign({ npcId = record.id,
            sourceRef = facility.id })
        T.equal(fatigueReason, "WORKER_NEEDS_REST",
            "fatigued farming assignment reports the rest gate")
    end)

    T.test("farming_work_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local nowMs = 10000
        local serial = 0
        local worldPlants = {}
        local worldSquares = {
            ["10:20:0"] = {
                getX = function() return 10 end,
                getY = function() return 20 end,
                getZ = function() return 0 end,
                getFloor = function() return { getSpriteName = function() return "blends_natural_01_64" end } end,
            },
        }

        SFarmingSystem = {
            instance = {
                getLuaObjectAt = function(_, x, y, z)
                    return worldPlants[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
                plow = function(_, sq)
                    local key = tostring(sq:getX()) .. ":" .. tostring(sq:getY()) .. ":" .. tostring(sq:getZ())
                    local p = {
                        state = "plow", waterLvl = 0, nbOfGrow = 0,
                        isAlive = function() return true end,
                        canHarvest = function(self) return self.mature == true end,
                        seed = function(self, cropType)
                            self.state = "seeded"
                            self.typeOfSeed = cropType
                            self.waterLvl = 60
                        end,
                        water = function(self, _, uses)
                            self.waterLvl = math.min(100, (self.waterLvl or 0) + uses * 100)
                        end,
                    }
                    worldPlants[key] = p
                end,
                harvest = function(_, target)
                    target.state = "plow"
                    target.mature = false
                    -- simulate yield delivered to worker inventory
                    PNC._testHarvestGrant("Base.Cabbage", 3)
                end,
            },
        }
        farming_vegetableconf = {
            props = {
                Cabbages = {
                    seedTypes = { "Base.CabbageSeed" },
                    vegetableName = "Base.Cabbage",
                    timeToGrow = 5,
                    harvestLevel = 1,
                },
            },
        }
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return worldSquares[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(z)]
                end,
            }
        end

        local storageStock = {
            ["Base.Trowel"] = 1,
            ["Base.CabbageSeed"] = 5,
            ["Base.WateringCan"] = 1,
        }
        local deposits = {}
        local reservations = {}
        local orders = {}

        local worker = {
            id = "colonist-1",
            name = "Colonist One",
            alive = true,
            x = 5,
            y = 5,
            z = 0,
            affiliation = { role = "worker", communityID = "col-1" },
            workPolicy = { Farmer = true },
            inventory = { items = {} },
            runtime = {},
        }
        local liveBody = {
            getX = function() return worker.x end,
            getY = function() return worker.y end,
            getZ = function() return worker.z end,
            getInventory = function() return { getItems = function() return { size = function() return 0 end } end } end,
        }

        local function grantItem(ft, qty)
            local items = worker.inventory.items
            for _, it in pairs(items) do
                if it.type == ft then it.stack = it.stack + qty return end
            end
            serial = serial + 1
            items["item:" .. tostring(serial)] = { id = "item:" .. tostring(serial), type = ft, stack = qty }
        end

        PNC = {
            Core = {
                Now = function() return nowMs end,
                GenerateID = function(p) serial = serial + 1 return tostring(p) .. ":" .. tostring(serial) end,
            },
            _testHarvestGrant = grantItem,
            Translation = { GetKey = function(_, fb) return fb end },
            Registry = {
                Get = function(id) return id == worker.id and worker or nil end,
                GetLiveZombie = function(id) return id == worker.id and liveBody or nil end,
            },
            BaseService = {
                Get = function(id) return id == "base:1" and { id = "base:1", colonyId = "col-1", factionId = "fac-1" } or nil end,
                GetForColony = function(cid) return cid == "col-1" and { id = "base:1", colonyId = "col-1", factionId = "fac-1" } or nil end,
            },
            HomeDutyService = {
                IsCamped = function() return false end,
                GetBase = function() return { id = "base:1", colonyId = "col-1", factionId = "fac-1" } end,
            },
            WorkPolicy = {
                IsEnabled = function(r, job) return r.workPolicy and r.workPolicy[job] == true end,
                GetPriority = function() return 5 end,
            },
            Inventory = {
                EnsureRecordInventory = function(r) return r.inventory end,
                CaptureLooseInventory = function() return true end,
                RemoveCoreItemIds = function(r, ids)
                    for _, id in ipairs(ids) do
                        if r.inventory.items[id] then
                            r.inventory.items[id].stack = math.max(0, r.inventory.items[id].stack - 1)
                        end
                    end
                    return true
                end,
            },
            SupplyInventory = {
                RemoveCoreItemIds = function(r, ids)
                    for _, id in ipairs(ids) do
                        if r.inventory.items[id] then
                            r.inventory.items[id].stack = math.max(0, r.inventory.items[id].stack - 1)
                        end
                    end
                    return true
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                MoveRecord = function(r, _, x, y, z) r.movedTo = { x = x, y = y, z = z } end,
                HaltMovement = function() end,
            },
            AnimationScenes = {
                Request = function(r, _, sceneId)
                    r.runtime.lastAnimationScene = { id = sceneId, reason = "completed" }
                    return true
                end,
            },
            StockpileAccessService = {
                FindNearest = function() return { id = "node-1", storageId = "stor-1", x = 5, y = 5, z = 0 } end,
            },
            ColonyStorageRepository = {
                GetPrimary = function()
                    local rows = {}
                    for ft, q in pairs(storageStock) do
                        if q > 0 then rows[#rows + 1] = { fullType = ft, quantity = q } end
                    end
                    return {
                        id = "stor-1", revision = 1,
                        access = { x = 5, y = 5, z = 0 },
                        rows = rows,
                        inventory = { records = {} },
                    }
                end,
                Get = function(id) return id == "stor-1" and PNC.ColonyStorageRepository.GetPrimary() or nil end,
            },
            ColonyStorageService = {
                GetStorageRevision = function() return 1 end,
                HasStorageChanged = function() return false end,
                LiveNPCSource = function(_, item, qty)
                    return { item = item, quantity = qty, preview = function() return { { type = item.type, stack = qty, unitWeight = 1 } } end }
                end,
                ReserveOutputCapacity = function() return true end,
                ReleaseOutputCapacity = function() return true end,
                TransferIntoStorage = function(_, source, qty)
                    storageStock[source.item.type] = (storageStock[source.item.type] or 0) + qty
                    deposits[#deposits + 1] = { type = source.item.type, quantity = qty }
                    return true
                end,
                DepositProductionItems = function(_, items)
                    for _, p in ipairs(items) do
                        storageStock[p.fullType] = (storageStock[p.fullType] or 0) + p.quantity
                        deposits[#deposits + 1] = { type = p.fullType, quantity = p.quantity }
                    end
                    return true
                end,
                ReserveProductionMaterials = function(_, reqs)
                    for _, req in ipairs(reqs) do
                        for _, ft in ipairs(req.itemTypes or {}) do
                            if (storageStock[ft] or 0) >= req.amount then
                                serial = serial + 1
                                reservations["res:" .. serial] = { fullType = ft, amount = req.amount }
                                return { id = "res:" .. serial, requirements = { { selectedType = ft } } }
                            end
                        end
                    end
                    return nil, "MATERIALS_NOT_AVAILABLE"
                end,
                CollectProductionReservation = function(resId)
                    local r = reservations[resId]
                    if not r then return false, "res_missing" end
                    storageStock[r.fullType] = (storageStock[r.fullType] or 0) - r.amount
                    grantItem(r.fullType, r.amount)
                    reservations[resId] = nil
                    return true, { itemIds = { "collected" }, records = {} }
                end,
                ReleaseProductionReservation = function() return true end,
            },
            WorkItemService = {
                OperationHasRequirements = function(op) return op == "FARMING" end,
                Ensure = function(rec, _, _, _)
                    for _, it in pairs(rec.inventory.items) do
                        if it.type == "Base.Trowel" and it.stack > 0 then return true end
                    end
                    return false, "DIGGING_TOOL_MISSING"
                end,
                Release = function() return true end,
            },
            WorkDefinitions = {
                STATUS = { QUEUED = "QUEUED", CANCELLED = "CANCELLED", COMPLETED = "COMPLETED", FAILED = "FAILED", WORKING = "WORKING" },
            },
            WorkService = {
                RegisterOperation = function(op, handlers) PNC._reg = PNC._reg or {} PNC._reg[op] = handlers return true end,
                Commands = {
                    Queue = function(spec)
                        local id = spec.id or "work:1"
                        orders[id] = { id = id, operation = spec.operation, colonyId = "col-1", factionId = "fac-1",
                            baseId = "base:1", requiredWork = 1, priority = spec.priority, precedence = spec.precedence,
                            payload = spec.payload, status = "QUEUED" }
                        return orders[id]
                    end,
                    Cancel = function(id) if orders[id] then orders[id].status = "CANCELLED" end return true end,
                    AddProgress = function(id) if orders[id] then orders[id].status = "COMPLETED" end return true end,
                },
                Queries = { Get = function(id) return orders[id] end },
            },
            WorkRepository = { MarkDirty = function() end },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Farming/PNC_PlantingCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Farming/PNC_Farming.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkInputService.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkOutputService.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_PZFarmingAdapter.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingService.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/PNC_FarmingWorkAdapter.lua")

        -- Simulate WateringCan pickup + Trowel pickup from storage
        grantItem("Base.Trowel", 1)

        local zone, zErr = PNC.FarmingService.CreateZone({
            id = "farm-z1", ownerId = "col-1", colonyId = "col-1", factionId = "fac-1", baseId = "base:1",
            minX = 10, maxX = 10, minY = 20, maxY = 20, z = 0, desiredCrop = "cabbages",
        })
        T.truthy(zone ~= nil, "CreateZone succeeds without pre-built furrows: " .. tostring(zErr))

        local order = orders["farming-zone:farm-z1"]
        T.truthy(order ~= nil, "CreateZone automatically queues NORMAL_WORK FARMING order")
        order.workerId = worker.id
        local reg = PNC._reg.FARMING
        T.truthy(reg ~= nil, "FARMING registered with WorkService")

        -- 1. Live approach -> start farm animation -> plow unplowed dirt tile
        worker.x, worker.y = 5, 5
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true)
        T.truthy(worker.movedTo ~= nil and worker.movedTo.x == 10.5, "Colonist walks toward farm tile to plow")
        worker.x, worker.y = 10.5, 20.5
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- starts facility.farm.work
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- completes anim & plows
        T.equal(worldPlants["10:20:0"] and worldPlants["10:20:0"].state, "plow", "Colonist plows raw dirt tile")

        -- 2. Colonist lacks seeds -> returns to stockpile node to collect Base.CabbageSeed -> walks to tile -> plants
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- reserves & starts walking to stockpile (5,5)
        T.truthy(worker.movedTo ~= nil and worker.movedTo.x == 5, "Colonist walks to stockpile node for seeds")
        worker.x, worker.y = 5, 5
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- starts work.grab at stockpile
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- finishes work.grab & collects seed
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- starts walking back to tile (10.5,20.5)
        worker.x, worker.y = 10.5, 20.5
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- starts facility.farm.work
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true) -- completes anim & plants
        T.equal(worldPlants["10:20:0"].state, "seeded", "Colonist physically seeds newly plowed tile")

        -- 3. Well-watered GROWING zone has no actionable work -> completes order
        worldPlants["10:20:0"].waterLvl = 100
        T.falsy(PNC.FarmingService.HasActionableWork(zone), "Well-watered GROWING zone has no actionable work")
        T.truthy(reg.ExecutionHandler(order, { npcId = worker.id }) == true)
        T.equal(order.status, "COMPLETED", "Growing well-watered zone completes order so colonist is released")

        -- 4. Crop matures -> HARVEST -> WorkOutputService delivers harvest to colony storage
        worldPlants["10:20:0"].mature = true
        local okH, hOrder = PNC.FarmingWorkAdapter.EnsureZoneOrder(zone)
        T.truthy(okH and hOrder ~= nil, "Mature crop re-queues FARMING order")
        hOrder.workerId = worker.id
        worker.x, worker.y = 10.5, 20.5
        T.truthy(reg.ExecutionHandler(hOrder, { npcId = worker.id }) == true) -- starts facility.farm.work
        T.truthy(reg.ExecutionHandler(hOrder, { npcId = worker.id }) == true) -- harvests crop
        T.truthy(hOrder.pendingOutput ~= nil, "Harvest registers output with WorkOutputService")
        worker.x, worker.y = 5, 5
        T.truthy(reg.ExecutionHandler(hOrder, { npcId = worker.id }) == true) -- starts work.deposit at stockpile
        T.truthy(reg.ExecutionHandler(hOrder, { npcId = worker.id }) == true) -- completes deposit
        T.truthy((storageStock["Base.Cabbage"] or 0) >= 3, "Harvested crops deposited into ColonyStorageRepository")

        -- 5. Real SFarmingSystem unloaded progression (zero shadow abstractTiles):
        -- unplowed -> FARM_PLOW WorldEffect -> SPlantGlobalObject seed -> water -> harvest to storage
        local sfPlants = {}
        SFarmingSystem = {
            instance = {
                getLuaObjectAt = function(_, x, y, z)
                    return sfPlants[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z or 0)]
                end,
                plow = function(_, sq)
                    local k = tostring(sq:getX()) .. ":" .. tostring(sq:getY()) .. ":" .. tostring(sq:getZ())
                    local p = {
                        state = "plow", waterLvl = 0, nbOfGrow = 0, hasVegetable = false, hasSeed = false,
                        seed = function(self, cropType)
                            self.state = "seeded"
                            self.typeOfSeed = cropType
                            self.nbOfGrow = 0
                        end,
                        water = function(self) self.waterLvl = 100 end,
                        canHarvest = function(self) return self.hasVegetable == true end,
                        saveData = function() end,
                    }
                    sfPlants[k] = p
                    return p
                end,
                removePlant = function(_, plant)
                    for k, v in pairs(sfPlants) do
                        if v == plant then sfPlants[k] = nil end
                    end
                end,
            },
        }
        local azone = PNC.FarmingService.CreateZone({
            id = "farm-az", ownerId = "col-1", colonyId = "col-1", factionId = "fac-1", baseId = "base:1",
            minX = 30, maxX = 30, minY = 30, maxY = 30, z = 0, desiredCrop = "cabbages",
        })
        T.equal(azone.abstractTiles, nil, "Shadow abstractTiles retired in UnifiedWorkSystemV2")
        local aorder = orders["farming-zone:farm-az"]
        aorder.workerId = worker.id
        storageStock["Base.CabbageSeed"] = 5
        T.truthy(reg.AbstractExecutionHandler(aorder, { npcId = worker.id }) == true) -- emits FARM_PLOW WorldEffect
        T.equal(#(azone.worldEffects or {}), 1, "Unloaded dirt tile emits durable FARM_PLOW WorldEffect")
        T.equal(azone.worldEffects[1].kind, "FARM_PLOW", "WorldEffect kind is FARM_PLOW")

        -- Simulate SPlantGlobalObject plowed in SFarmingSystem (unloaded): direct SEED -> WATER -> HARVEST
        sfPlants["30:30:0"] = {
            state = "plow", waterLvl = 0, nbOfGrow = 0, hasVegetable = false, hasSeed = false,
            seed = function(self, cropType)
                self.state = "seeded"
                self.typeOfSeed = cropType
                self.nbOfGrow = 0
            end,
            water = function(self) self.waterLvl = 100 end,
            canHarvest = function(self) return self.hasVegetable == true end,
            saveData = function() end,
        }
        azone.worldEffects = {}
        aorder.phase, aorder.status = nil, "WORKING"
        T.truthy(reg.AbstractExecutionHandler(aorder, { npcId = worker.id }) == true) -- direct SEED
        T.equal(sfPlants["30:30:0"].state, "seeded", "Abstract seed directly mutates SPlantGlobalObject")
        sfPlants["30:30:0"].waterLvl = 40
        PNC.PZFarmingAdapter.FindWater = function() return { item = {} } end
        aorder.phase, aorder.status = nil, "WORKING"
        T.truthy(reg.AbstractExecutionHandler(aorder, { npcId = worker.id }) == true) -- direct WATER
        T.equal(sfPlants["30:30:0"].waterLvl, 100, "Abstract water directly mutates SPlantGlobalObject")
        sfPlants["30:30:0"].hasVegetable = true
        aorder.phase, aorder.status = nil, "WORKING"
        T.truthy(reg.AbstractExecutionHandler(aorder, { npcId = worker.id }) == true) -- direct HARVEST
        T.truthy((storageStock["Base.Cabbage"] or 0) >= 5, "Abstract farming deposits harvest into ColonyStorage")
    end)

    T.test("fishing_diagnostics", function()
        -- uses shared kernel T
        local setting
        local logs = 0
        local traces = 0
        local lastTrace

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            DebugSettings = {
                Register = function(spec) setting = spec end,
                IsEnabled = function() return false end,
            },
            DebugTrace = {
                Record = function(value)
                    traces = traces + 1
                    lastTrace = value
                end,
            },
        }

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogInfo = function() logs = logs + 1 end,
            },
            Equipment = {
                GetActivePrimaryLease = function()
                    return { owner = "work:FISHING", priority = 50 }
                end,
            },
            FishingService = {},
        }

        local Diagnostics = T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingService_Diagnostics.lua")
        T.equal(setting.id, "ProjectHoomans.FishingAudit",
            "fishing audit setting is registered centrally")
        T.falsy(Diagnostics.IsEnabled(), "fishing audit defaults disabled")
        T.equal(setting.defaultEnabled, false, "fishing audit is opt-in")
        T.equal(setting.runtimeMutable, true, "fishing audit is runtime mutable")

        setting.apply(true)
        local record = {
            id = "npc:1",
            runtime = {
                fishingAnimationRequest = {
                    scene = "fishing.cast", ok = true, reason = "requested",
                },
            },
        }
        local job = { id = "job:1", npcId = "npc:1", zoneId = "zone:1",
            phase = "WAITING_FOR_TOOL", catches = 0, attemptIndex = 0 }
        local body = {
            getModData = function()
                return { PNCActionPropStatus = { ok = true } }
            end,
        }
        T.truthy(Diagnostics.RecordTransition(record, job, body,
            "fishing_tool_not_equipped", { event = "tool_wait" }),
            "first fishing transition is recorded")
        T.equal(lastTrace.data.leaseOwner, "work:FISHING",
            "diagnostics expose the active lease owner")
        T.equal(lastTrace.data.leasePriority, 50,
            "diagnostics expose the active lease priority")
        T.equal(lastTrace.data.animationScene, "fishing.cast",
            "diagnostics expose the requested fishing scene")
        T.equal(lastTrace.data.animationRequest, true,
            "diagnostics expose the animation request result")
        T.equal(lastTrace.data.actionPropAttach, "attached",
            "diagnostics expose action-prop attachment")
        T.equal(logs, 1, "fishing transition logs once")
        T.equal(traces, 1, "fishing transition enters the debug trace")
        T.falsy(Diagnostics.RecordTransition(record, job, body,
            "fishing_tool_not_equipped", { event = "tool_wait" }),
            "unchanged fishing transition is deduplicated")

        job.requiredWorkPoints = 100
        job.workPoints = 12
        job.attemptIndex = 1
        local roll = { chance = 0.45, roll = 0.20, success = true }
        T.truthy(Diagnostics.RecordAttempt(record, job, nil, roll, {
            itemType = "Base.FishFillet", output = "accepted",
            outputReason = "fishing_catch",
        }), "fishing attempt records chance and outcome")
        T.equal(logs, 2, "fishing attempt logs once")
        T.equal(traces, 2, "fishing attempt enters the debug trace")
        T.falsy(Diagnostics.RecordAttempt(record, job, nil, roll, {
            itemType = "Base.FishFillet", output = "accepted",
            outputReason = "fishing_catch",
        }), "unchanged fishing attempt is deduplicated")

        job.catches = 1
        T.truthy(Diagnostics.RecordTransition(record, job, nil, "catch",
            { event = "catch" }), "catch event records its attempt")
        T.equal(logs, 3, "distinct fishing event logs once")

        setting.apply(false)
        T.falsy(Diagnostics.IsEnabled(), "fishing audit can be disabled")
    end)

    T.test("fishing_executor", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local jobs = {
            npc = { id = "fishing:job", zoneId = "fishing:zone", active = true,
                revision = 1, createdAt = 10 },
        }
        local record = { id = "npc", alive = true, x = 1, y = 1, z = 0 }
        local cancelled
        local camped = false

        PNC = {
            Const = { ORDER_FISHING = "fishing" },
            FishingService = {
                GetJob = function(id) return jobs[tostring(id)] end,
                GetZone = function() return { id = "fishing:zone", enabled = true } end,
                ValidateZone = function() return true end,
                IsNearby = function() return false end,
                ValidateJob = function() return true end,
                StartJob = function() return true end,
                TickJob = function() return false, false, "fishing_npc_tired" end,
                CancelJob = function() cancelled = true; return true end,
            },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return nil end,
            },
            HomeDutyService = {
                IsCamped = function() return camped end,
            },
            Tasking = {
                Commands = {
                    RegisterProvider = function(domain, provider)
                        PNC.FishingRegisteredDomain = domain
                        PNC.FishingRegistered = provider
                        return true, provider
                    end,
                    CancelLease = function(_, reason)
                        PNC.FishingCancelReason = reason
                        return true
                    end,
                },
            },
        }

        local Executor = T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingExecutor.lua")
        T.equal(PNC.FishingRegisteredDomain, nil,
            "legacy duplicate fishing Tasking provider is retired under UnifiedWorkSystemV2")
        local candidates = Executor.GetCandidates("npc")
        T.equal(#candidates, 1, "nearby fishing candidate")
        T.truthy(Executor.Validate(candidates[1]), "fishing candidate validates")
        jobs.npc.leaseId = "lease:1"
        camped = true
        T.equal(#Executor.GetCandidates("npc"), 0,
            "camped NPC has no fishing candidate")
        T.falsy(Executor.Validate(candidates[1]),
            "camped fishing candidate does not validate")
        local _, campReason = Executor.Assign(candidates[1])
        T.equal(campReason, "NPC_CAMPED", "camped fishing assignment is rejected")
        T.falsy(Executor.CanContinue({ npcId = "npc", sourceRef = jobs.npc.id,
            leaseId = "lease:1" }), "camped fishing lease cannot continue")
        camped = false
        local assignment = Executor.Assign(candidates[1])
        T.equal(assignment.executionMode, "ABSTRACT", "abstract assignment")
        T.truthy(Executor.Start({ npcId = "npc", leaseId = "lease:1" }),
            "fishing start")
        jobs.npc.phase, jobs.npc.lastProgressAt = "WORKING", 100
        local recovery = Executor.GetRecoveryState({ npcId = "npc",
            lastProgressAt = 0 })
        T.truthy(recovery.watchable, "fishing exposes active work recovery")
        T.equal(recovery.lastProgressAt, 100,
            "fishing recovery uses service progress")
        jobs.npc.phase = "WAITING"
        recovery = Executor.GetRecoveryState({ npcId = "npc" })
        T.falsy(recovery.watchable, "fishing waiting state is not treated as a stall")
        jobs.npc.phase = "TRAVEL"
        recovery = Executor.GetRecoveryState({ npcId = "npc" })
        T.truthy(recovery.watchable, "fishing travel is observable by recovery")
        T.falsy(Executor.Tick({ npcId = "npc", leaseId = "lease:1" }),
            "terminal fishing tick")
        T.equal(PNC.FishingCancelReason, "fishing_npc_tired", "tick cancellation")
        T.truthy(Executor.Cancel({ npcId = "npc" }, "test"), "fishing cancel")
        T.truthy(cancelled, "service cancellation")
    end)

    T.test("fishing_live_arrival", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local serial = 0
        local rod = { id = "rod", fullType = "Base.FishingRod", cond = 10 }
        local body = {
            x = 0, y = 0, z = 0, primary = rod,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getPrimaryHandItem = function(self) return self.primary end,
        }
        local record = {
            id = "npc:live-fishing",
            alive = true,
            recruited = true,
            presenceState = "live",
            equipment = { primaryFullType = "Base.FishingRod" },
            inventory = {
                items = { rod = rod },
                equipped = { primary = "rod" },
            },
        }

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local squares = {}
        local function key(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local Properties = {}
        function Properties:has(flag)
            return flag == "water" and self.water == true
        end

        for x = 0, 2 do
            for y = 0, 2 do
                local square = {
                    water = x == 2 and y == 1,
                    isFree = function() return true end,
                }
                function square:getProperties()
                    return setmetatable({ water = self.water }, { __index = Properties })
                end
                squares[key(x, y, 0)] = square
            end
        end

        _G.IsoFlagType = { water = "water" }
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[key(x, y, z)]
                end,
            }
        end

        local GridRegion = {}
        function GridRegion.validate(region) return true, nil, region end
        function GridRegion.bounds(region)
            return { minX = 0, maxX = 2, minY = 0, maxY = 2,
                minZ = 0, maxZ = 0 }
        end
        function GridRegion.countTiles() return 9 end
        function GridRegion.isConnected() return true end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return GridRegion
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { register = function() return true end }
        end

        local added = 0
        PNC = {
            Fishing = T.load("ProjectHoomans", "shared",
                "PNC/Core/Fishing/PNC_Fishing.lua"),
            Const = {
                FISHING_DEFAULT_RADIUS = 16,
                FISHING_INTERACTION_RADIUS = 1.75,
                FISHING_MAX_ZONE_TILES = 10000,
                FISHING_MAX_WORKERS = 16,
                FISHING_WORK_POINTS_PER_SECOND = 20,
                FISHING_REQUIRED_WORK_POINTS = 100,
                FISHING_BASE_CATCH_CHANCE = 1,
                FISHING_SKILL_CATCH_BONUS = 0,
                FISHING_FATIGUE_STOP = 0.70,
                ORDER_FISHING = "fishing",
            },
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
                DeepCopy = copy,
            },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return body end,
            },
            Inventory = {
                CanAccept = function() return true, "accepted" end,
                AddItems = function(_, specs)
                    added = added + #specs
                    return true, "added"
                end,
            },
            Skills = { GetLevel = function() return 0 end,
                AddXP = function() return true end },
            OrderSystem = {
                SetOrder = function(target, order)
                    target.orderSpec = copy(order)
                end,
            },
            Tasking = { Events = { Emit = function() end } },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingService.lua")
        local zone, reason = Service.CreateZone({
            id = "fishing:live-arrival", minX = 0, minY = 0,
            maxX = 2, maxY = 2, z = 0, npcIds = { record.id },
            catchChance = 1, requiredWorkPoints = 100,
            workPointsPerSecond = 20,
        })
        T.truthy(zone, reason or "live fishing zone creation")
        local spot = zone.fishingSpots[1]
        T.truthy(spot, "live fishing stand point exists")

        body.x, body.y, body.z = spot.standX + 0.46, spot.standY + 1.61, spot.standZ
        record.x, record.y, record.z = body.x, body.y, body.z
        T.truthy(Service.AssignWorker(zone.id, record.id), "live worker assigned")
        local lease = {
            npcId = record.id, leaseId = "lease:live-fishing", executionMode = "LIVE",
        }
        T.truthy(Service.StartJob(lease), "live fishing started")
        T.equal(Service.GetJob(record.id).phase, "TOOL_CHECK",
            "nearby live fishing starts in the explicit tool-check phase")

        now = 2500
        local ticked, _, tickReason = Service.TickJob(lease)
        T.truthy(ticked, tickReason or "live fishing tick")
        T.equal(Service.GetJob(record.id).phase, "WORKING",
            "nearby live fishing promotes into the working phase")
        T.equal(record.runtime.fishing.phase, "WORKING",
            "shared fishing runtime exposes the working phase")
    end)

    T.test("fishing_live_pipeline", function()
        -- uses shared kernel T
        -- This is intentionally a pipeline test rather than a service-only test. It
        -- starts with a valid rod in a non-primary slot, runs the shared work-item
        -- lease and hand presentation, drives a live job through travel and the
        -- stand, and then exercises combat priority and a replica body.
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local serial = 0
        local requests = {}
        local added = {}
        local moves = {}
        local fishingTransitions = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[key] = copy(child) end
            return output
        end

        local function makeItem(itemID, fullType)
            local item = {
                id = itemID, type = fullType, fullType = fullType, cond = 10,
            }
            function item:getFullType() return self.fullType end
            function item:IsWeapon() return true end
            function item:isRequiresEquippedBothHands() return false end
            return item
        end

        local hammer = makeItem("hammer", "Base.ClawHammer")
        local rod = makeItem("rod", "Base.FishingRod")
        local record

        local function presentationItem(fullType)
            local item = makeItem("presentation:" .. tostring(fullType), fullType)
            return item
        end

        local function inventoryEnsure(target)
            return target.inventory
        end

        local function equipPrimary(target, itemID)
            local inventory = target.inventory
            local previous = inventory.equipped.primary
            if previous and inventory.items[previous] then
                inventory.items[previous].equipSlot = nil
            end
            inventory.equipped.primary = itemID
            if itemID and inventory.items[itemID] then
                inventory.items[itemID].equipSlot = "primary"
                target.equipment.primaryFullType = inventory.items[itemID].type
            else
                target.equipment.primaryFullType = nil
            end
            return true, "equipped"
        end

        local function makeBody(x, y, z, primary)
            local body = {
                x = x, y = y, z = z, primary = primary, secondary = nil,
                variables = {}, attached = {}, modData = {},
            }
            function body:getX() return self.x end
            function body:getY() return self.y end
            function body:getZ() return self.z end
            function body:getPrimaryHandItem() return self.primary end
            function body:getSecondaryHandItem() return self.secondary end
            function body:setPrimaryHandItem(item) self.primary = item end
            function body:setSecondaryHandItem(item) self.secondary = item end
            function body:setVariable(key, value) self.variables[key] = value end
            function body:resetEquippedHandsModels() self.handReset = (self.handReset or 0) + 1 end
            function body:setAttachedItem(location, item) self.attached[location] = item end
            function body:getModData() return self.modData end
            function body:faceLocationF(xTarget, yTarget)
                self.faced = { x = xTarget, y = yTarget }
            end
            return body
        end

        local body = makeBody(100.5, 100.5, 0, hammer)

        local visuals = {
            ClearAttachedItems = function(target) target.attached = {} end,
            RefreshModel = function() end,
        }

        local inventory = {
            EnsureRecordInventory = inventoryEnsure,
            EquipPrimary = equipPrimary,
            CanAccept = function() return true, "accepted" end,
            AddItems = function(_, specs)
                added[#added + 1] = specs[1]
                return true, "added"
            end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
                DeepCopy = copy,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x1 - x2, y1 - y2
                    return math.sqrt(dx * dx + dy * dy)
                end,
                LogWarn = function() end,
                LogInfo = function() end,
            },
            Visuals = visuals,
            Inventory = inventory,
            Const = {
                FISHING_DEFAULT_RADIUS = 16,
                FISHING_INTERACTION_RADIUS = 1.75,
                FISHING_MAX_ZONE_TILES = 10000,
                FISHING_MAX_WORKERS = 16,
                FISHING_WORK_POINTS_PER_SECOND = 20,
                FISHING_REQUIRED_WORK_POINTS = 100,
                FISHING_BASE_CATCH_CHANCE = 1,
                FISHING_SKILL_CATCH_BONUS = 0,
                FISHING_FATIGUE_STOP = 0.70,
                ORDER_FISHING = "fishing",
                PRESENCE_ABSTRACT = "abstract",
            },
            Registry = {
                Get = function() return record end,
                GetLiveZombie = function() return body end,
            },
            Skills = {
                GetLevel = function() return 0 end,
                AddXP = function() return true end,
            },
            OrderSystem = {
                SetOrder = function(target, order) target.orderSpec = copy(order) end,
                RegisterNormalizer = function() end,
            },
            Tasking = { Events = { Emit = function() end } },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function() end,
                MoveRecord = function(_, _, x, y, z, _, _, reason)
                    moves[#moves + 1] = { x = x, y = y, z = z, reason = reason }
                end,
            },
            JobSystem = { RegisterOrder = function() end },
            BehaviorRegistry = { Register = function() end },
        }
        PsychopatzCore.DebugTrace = {
            Record = function(entry)
                fishingTransitions[#fishingTransitions + 1] = entry
            end,
        }

        WeaponType = {
            FIREARM = {}, HANDGUN = {}, SPEAR = {}, HEAVY = {},
            TWO_HANDED = {}, ONE_HANDED = {},
        }
        WeaponType.getWeaponType = function() return WeaponType.ONE_HANDED end

        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment_Items.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment_Slots.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Equipment/PNC_Equipment.lua")
        PNC.Equipment.CreateItem = function(fullType)
            if fullType ~= "Base.ClawHammer"
                and fullType ~= "Base.FishingRod"
            then
                return nil, "invalid_full_type"
            end
            return presentationItem(fullType), "test_item"
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_JobRequirements.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_WorkItemService.lua")

        local squares = {}
        local function squareKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local Properties = {}
        function Properties:has(flag)
            return flag == "water" and self.water == true
        end

        for x = 0, 2 do
            for y = 0, 2 do
                local square = {
                    water = x == 2 and y == 1,
                    isFree = function() return true end,
                }
                function square:getProperties()
                    return setmetatable({ water = self.water }, { __index = Properties })
                end
                squares[squareKey(x, y, 0)] = square
            end
        end

        IsoFlagType = { water = "water" }
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[squareKey(x, y, z)]
                end,
            }
        end

        local GridRegion = {}
        function GridRegion.validate(region) return true, nil, region end
        function GridRegion.bounds()
            return { minX = 0, maxX = 2, minY = 0, maxY = 2,
                minZ = 0, maxZ = 0 }
        end
        function GridRegion.countTiles() return 9 end
        function GridRegion.isConnected() return true end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return GridRegion
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { register = function() return true end }
        end

        record = {
            id = "npc:live-fishing-pipeline", alive = true, recruited = true,
            presenceState = "live", x = body.x, y = body.y, z = body.z,
            equipment = { primaryFullType = hammer.type },
            inventory = {
                equipped = { primary = hammer.id },
                items = { hammer = hammer, rod = rod },
            },
        }

        local fishingRequests = {}
        PNC.AnimationScenes = {
            Request = function(target, _, sceneID)
                fishingRequests[#fishingRequests + 1] = sceneID
                target.runtime = target.runtime or {}
                target.runtime.animationScene = { id = sceneID }
                return true, "requested"
            end,
            Stop = function() return true end,
        }

        local WorkItems = PNC.WorkItemService
        local ensured, ensureReason, ensureReport = WorkItems.Ensure(
            record, "FISHING", body, {
                owner = "work:FISHING", priority = "WORK",
                applyHands = true, forceHeld = true,
            })
        T.truthy(ensured, ensureReason or "shared fishing work item acquired")
        T.equal(ensureReport.selected.fullType, "Base.FishingRod",
            "shared selector chose the rod from inventory")
        T.equal(WorkItems.GetLease(record, "FISHING").owner, "work:FISHING",
            "fishing lease owner")
        T.equal(record.inventory.equipped.primary, "rod",
            "fishing lease equips the rod in the authoritative inventory")
        T.equal(body:getPrimaryHandItem():getFullType(), "Base.FishingRod",
            "fishing lease presents the rod in the native primary hand")

        local SharedFishing = T.load("ProjectHoomans", "shared",
            "PNC/Core/Fishing/PNC_Fishing.lua")
        PNC.Fishing = SharedFishing
        local Service = T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingService.lua")
        Service.FishingDiagnostics.SetEnabled(true)
        local zone, zoneReason = Service.CreateZone({
            id = "fishing:live-pipeline", minX = 0, minY = 0,
            maxX = 2, maxY = 2, z = 0, npcIds = { record.id },
            catchChance = 1, requiredWorkPoints = 100,
            workPointsPerSecond = 20,
        })
        T.truthy(zone, zoneReason or "live fishing zone")
        local spot = zone.fishingSpots[1]
        T.truthy(spot, "live fishing stand")

        T.truthy(Service.AssignWorker(zone.id, record.id), "worker assigned")
        local lease = {
            npcId = record.id, leaseId = "lease:live-pipeline", executionMode = "LIVE",
        }
        T.truthy(Service.StartJob(lease), "live fishing started")
        T.equal(Service.GetJob(record.id).phase, "TRAVEL",
            "live fishing starts in travel when the stand is distant")

        local Behavior = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Fishing.lua")
        Behavior.Tick(record, body)
        T.equal(#moves, 1, "fishing behavior requests one travel move")
        T.equal(Service.GetJob(record.id).workPoints, 0,
            "travel does not award work points")

        local assignedSpot = Service.GetJob(record.id).spot
        body.x, body.y, body.z = assignedSpot.standX, assignedSpot.standY,
            assignedSpot.standZ
        record.x, record.y, record.z = body.x, body.y, body.z
        now = 7000
        local ticked, _, tickReason = Service.TickJob(lease)
        T.truthy(ticked, tickReason or "live fishing reaches the stand")
        local job = Service.GetJob(record.id)
        T.equal(job.phase, "WORKING", "arrival promotes fishing to working")
        T.equal(record.runtime.fishing.phase, "WORKING",
            "working phase is published to the runtime/nameplate path")
        T.equal(job.workPoints, 0,
            "live arrival does not award travel time as work")
        now = 11000
        local progressTicked, _, progressReason = Service.TickJob(lease)
        T.truthy(progressTicked, progressReason or "live fishing progress tick")
        job = Service.GetJob(record.id)
        T.truthy(job.workPoints > 0, "working phase accumulates points")
        now = 13000
        ticked, _, tickReason = Service.TickJob(lease)
        T.truthy(ticked, tickReason or "live fishing working tick")
        job = Service.GetJob(record.id)
        T.truthy(job.attemptIndex >= 1, "working phase rolls an attempt")
        T.equal(job.lastAttemptChance, 1, "attempt chance is recorded")
        T.truthy(job.lastAttemptRoll ~= nil, "attempt roll is recorded")
        T.equal(job.lastAttemptSuccess, true, "successful attempt is recorded")
        T.truthy(#added >= 1, "successful attempt routes fish through inventory")
        local sawAttemptPhase = false
        local sawOutputPhase = false
        for _, entry in ipairs(fishingTransitions) do
            local phase = entry.data and entry.data.phase or nil
            sawAttemptPhase = sawAttemptPhase or phase == "ATTEMPT"
            sawOutputPhase = sawOutputPhase or phase == "OUTPUT"
        end
        T.truthy(sawAttemptPhase, "attempt phase is observable in diagnostics")
        T.truthy(sawOutputPhase, "output phase is observable in diagnostics")

        Behavior.Tick(record, body)
        T.equal(fishingRequests[#fishingRequests], "fishing.strike",
            "attempt requests the fishing strike scene")
        T.equal(body.variables.PNCPrimary, "Base.FishingRod",
            "live work presentation keeps the rod selected")

        local acquiredCombat = PNC.Equipment.AcquirePrimaryLease(
            record, "combat", hammer.id, { priority = "COMBAT", reason = "test_combat" })
        T.truthy(acquiredCombat, "combat lease takes priority")
        PNC.Equipment.ApplyCombatState(body, record, true, true)
        T.equal(body:getPrimaryHandItem():getFullType(), "Base.ClawHammer",
            "combat temporarily overrides the fishing tool")
        local releasedCombat = PNC.Equipment.ReleaseCombatLease(
            record, body, "test_combat_end")
        T.truthy(releasedCombat, "combat lease releases")
        T.equal(PNC.Equipment.GetActivePrimaryLease(record).owner, "work:FISHING",
            "fishing lease becomes active after combat")
        T.equal(body:getPrimaryHandItem():getFullType(), "Base.FishingRod",
            "fishing rod is restored after combat")

        isClient = function() return true end
        isServer = function() return false end
        local remoteRecord = {
            id = record.id, activeJob = "Fishing", orderSpec = record.orderSpec,
            equipment = { primaryFullType = "Base.ClawHammer" },
            runtime = {
                workItems = copy(record.runtime.workItems),
                workPresentation = PNC.Equipment.BuildWorkPresentationSummary(record),
            },
        }
        local remoteBody = makeBody(assignedSpot.standX, assignedSpot.standY,
            assignedSpot.standZ, nil)
        local replicaOK, replicaReason = PNC.Equipment.ApplyReplicaHands(
            remoteBody, remoteRecord)
        T.truthy(replicaOK, replicaReason or "replica work presentation")
        T.equal(remoteBody:getPrimaryHandItem():getFullType(), "Base.FishingRod",
            "multiplayer replica presents the leased fishing rod")
    end)

    T.test("fishing_overlay", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local highlights = {}
        addAreaHighlightForPlayer = function(...)
            highlights[#highlights + 1] = { ... }
        end
        getSpecificPlayer = function()
            return { getPlayerNum = function() return 0 end }
        end

        PNC = {}
        local Overlay = T.load("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FishingZoneOverlay.lua")
        local zone = {
            valid = true,
            geometry = { levels = { [0] = { rows = { [0] = { 1, 2 } } } } },
            fishingSpots = {{ standX = 1.5, standY = 0.5, standZ = 0 }},
        }

        T.truthy(Overlay.SetZone(zone), "valid fishing zone was not accepted")
        T.truthy(Overlay.IsEnabled(), "valid fishing overlay was not enabled")
        Overlay.Render()
        T.equal(#highlights, 2, "fishing zone and shoreline overlays were not rendered")
        T.truthy(Overlay.SetZone(zone, "external"),
            "owned fishing overlay could not be refreshed")
        T.falsy(Overlay.Clear("ProjectHoomans.CommandHub.Zone"),
            "command-hub cleanup removed an externally owned fishing overlay")
        T.truthy(Overlay.IsEnabled(),
            "external fishing overlay was not preserved by scoped cleanup")
        Overlay.Clear()
        T.falsy(Overlay.IsEnabled(), "fishing overlay did not clear")
    end)

    T.test("fishing_resolver", function()
        -- uses shared kernel T
        PNC = {
            Const = {
                FISHING_BASE_CATCH_CHANCE = 0.25,
                FISHING_SKILL_CATCH_BONUS = 0.05,
            },
            Skills = {
                GetLevel = function(_, skill)
                    return skill == "Fishing" and 4 or 0
                end,
            },
        }

        local Fishing = T.load("ProjectHoomans", "shared",
            "PNC/Core/Fishing/PNC_Fishing.lua")
        local zone = {
            id = "fishing:test",
            catchChance = 0.25,
            loot = {
                { type = "Test.Fish", weight = 1 },
            },
        }
        local record = { id = "npc:test" }

        local nativeFishTypes = {}
        for _, entry in ipairs(Fishing.DEFAULT_LOOT) do
            nativeFishTypes[entry.type] = true
            T.falsy(entry.type == "Base.FishFillet",
                "default fishing pool must not return fillets")
            T.falsy(entry.type == "Base.Crayfish",
                "default rod pool must not use fishing-net crayfish")
        end
        T.equal(#Fishing.DEFAULT_LOOT, 21,
            "default fishing pool mirrors the native fish count")

        local seenNativeTypes = {}
        for index = 1, 1000 do
            local spec = Fishing.SelectLoot({ id = "npc:default:" .. index }, {}, 1)
            T.truthy(nativeFishTypes[spec.type],
                "default fishing pool returned an unexpected item")
            seenNativeTypes[spec.type] = true
        end
        local seenCount = 0
        for _ in pairs(seenNativeTypes) do seenCount = seenCount + 1 end
        T.truthy(seenCount >= 10,
            "default fishing pool should produce varied native fish")

        T.equal(Fishing.SkillLevel(record), 4, "fishing skill level")
        T.near(Fishing.CatchChance(record, zone), 0.45, 0.000001,
            "skill affects catch chance")
        T.equal(Fishing.UnitRoll("stable-seed"), Fishing.UnitRoll("stable-seed"),
            "roll is deterministic")
        T.equal(Fishing.SelectLoot(record, zone, 1).type, "Test.Fish",
            "loot selection")
        T.equal(Fishing.RequiredWorkPoints({}), 100, "default work points")
        T.equal(Fishing.WorkPointsPerSecond({}), 5, "default work rate")
    end)

    T.test("fishing_selector", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end

        local squares = {}
        local function key(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end
        for x = 0, 2 do
            for y = 0, 0 do
                squares[key(x, y, 0)] = {
                    water = x == 2,
                    isFree = function() return true end,
                }
            end
        end
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[key(x, y, z)]
                end,
            }
        end

        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
        local opened
        local request
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"
        ] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                EmptyRegion = function() return { levels = {} } end,
                ValidateConnected = function(region)
                    return GridRegion.countTiles(region) > 0
                        and GridRegion.isConnected(region, 4)
                end,
                OpenSelector = function(_, options)
                    opened = options
                    return options
                end,
                ApplyLocalResult = function() end,
            }
        end

        PNC = {
            Const = { FISHING_MAX_ZONE_TILES = 10000 },
            Client = {
                SendMapCommand = function(commandID, npcIds, target, options)
                    request = {
                        commandID = commandID, npcIds = npcIds,
                        target = target, options = options,
                    }
                    return true, { ok = true }
                end,
            },
        }

        local Actions = require(
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FishingActions")
        local window = {
            selectedPersonID = "npc:1",
            snapshot = { settlement = { geometry = { region = { levels = {} } } } },
        }

        T.truthy(Actions.Begin(window), "fishing selector did not open")
        local validRegion = { levels = { [0] = { rows = { [0] = { 0, 2 } } } } }
        local selectorState = {}
        local valid, reason = opened.validate(validRegion, {}, selectorState)
        T.truthy(valid, reason or "land and water should validate")
        T.equal(selectorState.highlightColor.g, 1.00,
            "valid fishing selection is not shown green")
        opened.onConfirm(validRegion)
        T.equal(request.commandID, "fishing_zone", "wrong fishing command")
        T.equal(request.npcIds[1], "npc:1", "selected NPC was not assigned")
        T.equal(request.options.region, validRegion,
            "selected region was not submitted")

        local invalidRegion = { levels = { [0] = { rows = { [0] = { 0, 1 } } } } }
        local invalidState = {}
        local invalid = opened.validate(invalidRegion, {}, invalidState)
        T.falsy(invalid, "land-only selection should be rejected")
        T.equal(invalidState.highlightColor.r, 1.00,
            "invalid fishing selection is not shown red")
    end)

    T.test("fishing_service", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local serial = 0
        local records = {
            npc = {
                id = "npc", alive = true, recruited = true,
                x = 1.5, y = 1.5, z = 0, presenceState = "abstract",
                equipment = { primaryFullType = "Base.FishingRod" },
            },
        }
        local squares = {}
        local added = {}
        local canAccept = true

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local function key(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local Properties = {}
        function Properties:has(flag) return flag == "water" and self.water == true end

        for x = 0, 2 do
            for y = 0, 2 do
                local square = { water = x == 2 and y == 1, isFree = function() return true end }
                function square:getProperties() return setmetatable({ water = self.water }, { __index = Properties }) end
                squares[key(x, y, 0)] = square
            end
        end

        _G.IsoFlagType = { water = "water" }
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z) return squares[key(x, y, z)] end,
            }
        end

        local GridRegion = {}
        function GridRegion.validate(region) return true, nil, region end
        function GridRegion.bounds(region)
            local level = region.levels[0]
            local minX, maxX, minY, maxY
            for y, span in pairs(level.rows) do
                minX = minX and math.min(minX, span[1]) or span[1]
                maxX = maxX and math.max(maxX, span[2]) or span[2]
                minY = minY and math.min(minY, y) or y
                maxY = maxY and math.max(maxY, y) or y
            end
            return { minX = minX, maxX = maxX, minY = minY, maxY = maxY,
                minZ = 0, maxZ = 0 }
        end
        function GridRegion.countTiles(region)
            local count = 0
            for _, spans in pairs(region.levels[0].rows) do
                for index = 1, #spans, 2 do
                    count = count + spans[index + 1] - spans[index] + 1
                end
            end
            return count
        end
        function GridRegion.isConnected() return true end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function() return GridRegion end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { register = function() return true end }
        end

        local SharedFishing = T.load("ProjectHoomans", "shared",
            "PNC/Core/Fishing/PNC_Fishing.lua")

        PNC = {
            Fishing = SharedFishing,
            Const = {
                FISHING_DEFAULT_RADIUS = 16,
                FISHING_MAX_ZONE_TILES = 10000,
                FISHING_MAX_WORKERS = 16,
                FISHING_WORK_POINTS_PER_SECOND = 20,
                FISHING_REQUIRED_WORK_POINTS = 100,
                FISHING_BASE_CATCH_CHANCE = 0.25,
                FISHING_SKILL_CATCH_BONUS = 0.05,
                FISHING_FATIGUE_STOP = 0.70,
                ORDER_FISHING = "fishing",
            },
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
            },
            Inventory = {
                CanAccept = function() return canAccept, canAccept and "accepted" or "no_capacity" end,
                AddItems = function(_, specs)
                    added[#added + 1] = specs[1]
                    return true, "added"
                end,
            },
            Skills = {
                GetLevel = function() return 4 end,
                AddXP = function() return true end,
            },
            OrderSystem = {
                SetOrder = function(record, order) record.orderSpec = copy(order) end,
            },
            Tasking = { Events = { Emit = function() end } },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingService.lua")
        local zone, reason = Service.CreateZone({
            id = "fishing:test", minX = 0, minY = 0, maxX = 2, maxY = 2, z = 0,
            npcIds = { "npc" }, catchChance = 1, requiredWorkPoints = 100,
            workPointsPerSecond = 20,
        })
        T.truthy(zone, reason or "fishing zone creation")
        T.equal(zone.valid, true, "water and land validate")
        T.truthy(#zone.fishingSpots > 0, "shoreline spot derived")
        T.equal(zone.fishingSpots[1].waterX, 2.5, "spot faces water")

        local selectedRegion = {
            levels = { [0] = { rows = {
                [0] = { 0, 1 }, [1] = { 0, 2 }, [2] = { 0, 2 },
            } } },
        }
        local shapedZone, shapedReason = Service.CreateZone({
            id = "fishing:shaped", region = selectedRegion,
        })
        T.truthy(shapedZone, shapedReason or "selected fishing region creation")
        T.equal(shapedZone.geometry, selectedRegion,
            "selected fishing region was not preserved")

        local lease = { npcId = "npc", leaseId = "lease:fishing", executionMode = "ABSTRACT" }
        records.npc.x, records.npc.y = 100, 100
        T.truthy(Service.StartJob(lease), "abstract fishing start")
        T.equal(Service.GetJob("npc").activityItemFullType, "Base.FishingRod",
            "fishing job captures the equipped rod")
        T.equal(records.npc.runtime.fishing.activityItemFullType, "Base.FishingRod",
            "fishing runtime exposes the equipped rod")
        now = 12000
        local ticked, _, tickReason = Service.TickJob(lease)
        T.truthy(ticked, tickReason or "abstract fishing tick")
        T.truthy(#added > 0, "catch enters canonical inventory")
        T.truthy(Service.GetJob("npc").catches > 0, "catch count advances")
        T.equal(Service.GetJob("npc").lastCatchItemType, added[#added].type,
            "last catch item is retained on the fishing job")
        T.equal(records.npc.runtime.fishing.lastCatchItemType, added[#added].type,
            "last catch item reaches fishing runtime")
        local claimCount = 0
        for _, _ in pairs(Service.Runtime.spotClaims) do claimCount = claimCount + 1 end
        T.equal(claimCount, 0,
            "abstract fishing does not reserve an exclusive live shoreline claim")

        records.npc.fatigue = 0.71
        local tiredOK, _, tiredReason = Service.TickJob(lease)
        T.falsy(tiredOK, "tired NPC stops fishing")
        T.equal(tiredReason, "fishing_npc_tired", "tired stop reason")
        records.npc.fatigue = 0
        records.npc.x, records.npc.y = 100, 100
        local farOK, _, farReason = Service.TickJob(lease)
        T.truthy(farOK, farReason or "far abstract NPC continues simulated fishing")
        T.equal(Service.GetJob("npc").phase, "WORKING",
            "abstract fishing is not gated by live-world proximity")
        records.npc.x, records.npc.y = 1.5, 1.5
        canAccept = false
        local fullOK, _, fullReason = Service.TickJob(lease)
        T.truthy(fullOK, "full inventory holds fishing instead of cancelling it")
        T.equal(fullReason, "fishing_inventory_full", "full inventory stop reason")
        T.equal(Service.GetJob("npc").phase, "WAITING_FOR_OUTPUT",
            "full inventory exposes an output wait phase")
        canAccept = true
        now = 13000
        local resumed, _, resumedReason = Service.TickJob(lease)
        T.truthy(resumed, resumedReason or "fishing resumes after output capacity returns")
        now = 18000
        resumed, _, resumedReason = Service.TickJob(lease)
        T.truthy(resumed, resumedReason or "fishing resumes after output wait")
        T.truthy(Service.GetJob("npc").catches > 1,
            "the deferred catch is retried after output capacity returns")

        local failedSpotID = tostring(zone.fishingSpots[1].id)
        local stalledJob = {
            npcId = "stalled", executionMode = "LIVE", spotId = failedSpotID,
            failedSpots = { [failedSpotID] = true },
        }
        local replacement = Service.Internal.ReserveFishingSpot(
            zone, stalledJob, records.npc)
        T.truthy(not replacement or tostring(replacement.id) ~= failedSpotID,
            "a live retry does not immediately reuse its failed fishing spot")
    end)

    T.test("fishing_tool_handoff", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local hammer = { id = "hammer", fullType = "Base.ClawHammer" }
        local rod = { id = "rod", fullType = "Base.FishingRod", cond = 10 }
        local body = {
            getPrimaryHandItem = function(self) return self.primary end,
        }
        body.primary = hammer

        local record = {
            id = "npc:fishing-tool",
            equipment = { primaryFullType = "Base.ClawHammer" },
            inventory = {
                items = { hammer = hammer, rod = rod },
                equipped = { primary = "hammer" },
            },
        }

        PNC = {
            Registry = {
                GetLiveZombie = function() return body end,
            },
            FishingService = { Runtime = {}, Internal = {} },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Fishing/PNC_FishingService_Job.lua")

        local resolve = PNC.FishingService.Internal.ResolveFishingTool
        local missing = resolve(record, "rod")
        T.equal(missing.fullType, "Base.FishingRod", "rod is found in inventory")
        T.equal(missing.reason, "fishing_tool_not_equipped",
            "hammer primary reports the real fishing handoff reason")
        T.falsy(missing.ready, "hammer primary cannot start fishing")

        record.inventory.equipped.primary = "rod"
        body.primary = rod
        local ready = resolve(record, "rod")
        T.truthy(ready.ready, "equipped rod is accepted by the resolver")
        T.equal(ready.nativePrimary, "Base.FishingRod",
            "native primary reports the presented rod")
    end)

    T.test("fishing_work_adapter", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local nowMs = 1000
        local records = {
            fisher = {
                id = "fisher",
                name = "Fisher",
                x = 10,
                y = 10,
                z = 0,
                affiliation = { communityID = "col-1" },
                runtime = {},
                inventory = { items = {} },
            },
        }
        local deposits = {}
        local orders = {}
        local registrations = {}
        local releaseCalls = 0
        local job = {
            id = "fish-job:1",
            npcId = "fisher",
            zoneId = "fish-zone:1",
            active = true,
            state = "READY",
            phase = "WAITING",
            spotId = "spot-1",
            spot = { id = "spot-1", standX = 12, standY = 12, standZ = 0 },
        }
        local zone = {
            id = "fish-zone:1",
            ownerId = "col-1",
            enabled = true,
            valid = true,
            bounds = { minX = 11, maxX = 14, minY = 11, maxY = 14, minZ = 0, maxZ = 0 },
            fishingSpots = { { id = "spot-1", standX = 12, standY = 12, standZ = 0 } },
        }

        local serial = 0
        PNC = {
            Core = {
                Now = function() return nowMs end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
            },
            Const = { WORK_LEASE_TTL_MS = 15000 },
            WorkDefinitions = {
                STATUS = {
                    QUEUED = "QUEUED",
                    CANCELLED = "CANCELLED",
                    COMPLETED = "COMPLETED",
                    FAILED = "FAILED",
                    WORKING = "WORKING",
                },
            },
            Registry = {
                Get = function(id) return records[id] end,
            },
            BaseService = {
                GetForColony = function(cid)
                    return { id = "base:1", colonyId = cid, factionId = "fac:1" }
                end,
            },
            ColonyStorageRepository = {
                ListForColony = function(cid)
                    return cid == "col-1" and { { id = "storage-1", access = { x = 5, y = 5, z = 0 } } } or {}
                end,
                Get = function(id)
                    return id == "storage-1" and { id = "storage-1", access = { x = 5, y = 5, z = 0 } } or nil
                end,
            },
            ColonyStorageService = {
                DepositProductionItems = function(storageId, items)
                    deposits[#deposits + 1] = { storageId = storageId, items = items }
                    return true, "ok"
                end,
            },
            ProductionContext = {
                ForWorker = function()
                    return { storage = { id = "storage-1" }, access = { x = 5, y = 5, z = 0 } }
                end,
            },
            WorkItemService = {
                Release = function()
                    releaseCalls = releaseCalls + 1
                    return true
                end,
            },
            WorkService = {
                RegisterOperation = function(op, handlers)
                    registrations[op] = handlers
                    return true
                end,
                Commands = {
                    Queue = function(spec)
                        local id = spec.id or ("work:" .. tostring(#deposits + 1))
                        orders[id] = {
                            id = id,
                            operation = spec.operation,
                            requiredWorkerId = spec.requiredWorkerId,
                            workerId = spec.requiredWorkerId,
                            priority = spec.priority,
                            precedence = spec.precedence,
                            requiredWork = spec.requiredWork,
                            payload = spec.payload,
                            status = "QUEUED",
                        }
                        return orders[id]
                    end,
                    Cancel = function(id)
                        if orders[id] then orders[id].status = "CANCELLED" end
                        return true
                    end,
                    AddProgress = function(id)
                        if orders[id] then orders[id].status = "COMPLETED" end
                        return true
                    end,
                },
                Queries = {
                    Get = function(id) return orders[id] end,
                },
            },
            WorkRepository = {},
            Tasking = {},
            FishingService = {
                Data = { zones = { ["fish-zone:1"] = zone }, jobs = { fisher = job } },
                SPOT_RETRY_COOLDOWN_MS = 5000,
                GetZone = function(id) return id == "fish-zone:1" and zone or nil end,
                GetJob = function(id) return id == "fisher" and job or nil end,
                ValidateZone = function(z) return z and z.enabled == true and z.valid == true end,
                AssignWorker = function(_, npcId) return true, records[npcId] and job end,
                StartJob = function(lease)
                    job.leaseId = lease and lease.leaseId
                    return true
                end,
                TickJob = function() return true, false, "working" end,
                IsNearby = function(record, _, _, spot, body)
                    local x = body and body:getX() or record.x
                    local y = body and body:getY() or record.y
                    return math.abs(x - spot.standX) + math.abs(y - spot.standY) <= 1.5
                end,
                CancelJob = function() job.active = false return true end,
                Internal = {
                    Now = function() return nowMs end,
                    MarkDirty = function() end,
                    UpdateFishingRuntime = function() end,
                    ReserveFishingSpot = function(z, j) j.spot = z.fishingSpots[1] j.spotId = "spot-1" return j.spot end,
                    ReleaseFishingSpot = function() end,
                },
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkOutputService.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/WorkToilRunner/PNC_WorkToilRunner_Approach.lua")
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingWorkAdapter.lua")
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingExecutor.lua")
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingService_WorkOutput.lua")

        local reg = registrations.FISHING
        T.truthy(reg ~= nil, "FISHING registers on WorkService")
        local cands = PNC.FishingExecutor.GetCandidates()
        T.truthy(type(cands) == "table" and #cands == 0,
            "FishingExecutor defers candidates to FishingWorkAdapter")

        local okZone, zoneOrder = PNC.FishingWorkAdapter.EnsureZoneOrder(zone)
        T.truthy(okZone == true and zoneOrder ~= nil, "EnsureZoneOrder queues autonomous FISHING order")
        T.equal(zoneOrder.id, "fishing-zone:fish-zone:1", "autonomous order id matches zone")
        T.equal(zoneOrder.precedence, "NORMAL_WORK", "autonomous order uses NORMAL_WORK precedence")
        T.equal(zoneOrder.priority, 50, "autonomous order uses priority 50")
        T.truthy(zoneOrder.requiredWorkerId == nil, "autonomous order has no requiredWorkerId")

        zoneOrder.workerId = "fisher"
        local okManual, reusedOrder = PNC.FishingWorkAdapter.EnsureOrder(job)
        T.truthy(okManual == true and reusedOrder == zoneOrder,
            "EnsureOrder reuses claimed autonomous zone order for assigned fisher")

        local target = reg.TargetProvider(zoneOrder, records.fisher)
        T.truthy(target ~= nil and target.ok == true, "TargetProvider resolves fishing target")
        T.equal(target.targetKind, "fishing_zone", "targetKind matches fishing_zone")

        T.truthy(reg.ExecutionHandler(zoneOrder, { npcId = "fisher", leaseId = "lease-1" }) == true,
            "ExecutionHandler ticks active fishing job")

        -- Abstract catch routes through WorkOutputService.FlushAbstractDelivery into colony storage
        local H = PNC.FishingService.Internal
        local committed, out1, out2 = H.CommitCatchOutput(
            false, job, zone, records.fisher, nil, { type = "Base.Bass" }, 1,
            function(ok, comp, rsn) return ok, comp, rsn end,
            function() return true end,
            function() return true end
        )
        T.truthy(committed == true and out1 == nil and out2 == nil,
            "Abstract catch commits via WorkOutputService")
        T.equal(#deposits, 1, "Abstract catch deposits into colony storage")
        T.equal(deposits[1].items[1].fullType, "Base.Bass", "Deposited catch item matches spec")

        -- Live catch captures inventory output and drives WorkToilRunner approach observation
        records.fisher.x, records.fisher.y = 20, 20
        local travelState, tOk, _, tReason = H.ObserveLiveTravel(
            job, zone, records.fisher, nil, nowMs,
            function(ok, comp, rsn) return ok, comp, rsn end,
            function(r, _, s) return math.abs(r.x - s.standX) + math.abs(r.y - s.standY) end
        )
        T.equal(travelState, "handled", "ObserveLiveTravel handles distant live worker")
        T.truthy(tOk == true and tReason == "traveling", "Initial live travel returns traveling")

        local doneOk = reg.CompletionHandler(zoneOrder)
        T.truthy(doneOk == true and releaseCalls == 1 and job.active == false,
            "CompletionHandler releases WorkItemService tool and cancels job")
    end)

    T.test("group_travel_street_handoff", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Director/PNC_CoreGroupTraversalBridge.lua")

        -- Verify seamless materialize/abstract street handoff for traveling SurvivorWorld groups.
        local function assertEq(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEq") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
            end
        end

        local function assertTrue(cond, label)
            if not cond then
                error((label or "assertTrue") .. " failed")
            end
        end

        local Bridge = require "PNC/Core/Director/PNC_CoreGroupTraversalBridge"
        assertTrue(type(Bridge.ExtractRemainingWaypoints) == "function", "ExtractRemainingWaypoints exists")
        assertTrue(type(Bridge.SyncMemberLivePosition) == "function", "SyncMemberLivePosition exists")

        -- Build a multi-waypoint corridor group journey directly.
        local group = {
            id = "grp_street_handoff_1",
            state = "TRAVELING",
            location = { id = "loc_a", x = 100, y = 100, z = 0 },
            targetLocation = { id = "loc_b", x = 400, y = 100, z = 0 },
            memberIds = { "npc_handoff_1" },
            journey = {
                schemaVersion = 1,
                journeyID = "j_handoff_1",
                groupID = "grp_street_handoff_1",
                state = "en_route",
                mode = "abstract",
                speed = 50,
                startAt = 10,
                lastAdvancedAt = 11,
                eta = 16,
                distanceTotal = 300,
                distanceTravelled = 50,
                progress = 50 / 300,
                segmentIndex = 1,
                segmentProgress = 0.5,
                x = 150,
                y = 100,
                z = 0,
                origin = { x = 100, y = 100, z = 0 },
                destination = { x = 400, y = 100, z = 0 },
                route = {
                    points = {
                        { x = 100, y = 100, z = 0, tag = "origin" },
                        { x = 200, y = 100, z = 0, tag = "corridor" },
                        { x = 300, y = 100, z = 0, tag = "corridor" },
                        { x = 400, y = 100, z = 0, tag = "destination" },
                    },
                    cumulative = { 0, 100, 200, 300 },
                    totalDistance = 300,
                    provider = "corridor",
                },
            },
        }

        local waypoints = Bridge.ExtractRemainingWaypoints(group, 150, 100, 0)
        assertTrue(type(waypoints) == "table" and #waypoints == 3, "3 remaining waypoints extracted")
        assertEq(waypoints[1].x, 200, "first remaining waypoint x")
        assertEq(waypoints[3].x, 400, "final waypoint x")

        -- Stub PNC.AbstractGroups lookup for Service.OnMaterialized / OnAbstracted.
        local prevAbstractGroups = PNC.AbstractGroups
        PNC.AbstractGroups = {
            FindByMember = function(id)
                if id == "npc_handoff_1" then return group end
                return nil
            end,
            Get = function(id)
                if id == group.id then return group end
                return nil
            end,
        }

        local record = {
            id = "npc_handoff_1",
            name = "Street Traveler",
            alive = true,
            recruited = false,
            x = 150,
            y = 100,
            z = 0,
            runtime = {},
        }

        local fakeBodyX, fakeBodyY, fakeBodyZ = 150, 100, 0
        local fakeBody = {
            getX = function() return fakeBodyX end,
            getY = function() return fakeBodyY end,
            getZ = function() return fakeBodyZ end,
        }

        local prevGetLiveZombie = PNC.Registry and PNC.Registry.GetLiveZombie
        if PNC.Registry then
            PNC.Registry.GetLiveZombie = function(id)
                if id == "npc_handoff_1" then return fakeBody end
                return nil
            end
        end

        -- 1. Materialize hands remaining corridor waypoints to live travel.
        PNC.Travel.Service.OnMaterialized(record)
        assertTrue(type(record.travel) == "table", "ephemeral travel attached on materialize")
        assertTrue(record.travel.ephemeralGroupHandoff == true, "marked ephemeralGroupHandoff")
        assertEq(record.travel.handoffGroupId, group.id, "handoffGroupId matches")
        assertTrue(type(record.orderSpec) == "table" and record.orderSpec.ephemeralDefault == true, "orderSpec marked ephemeralDefault")
        local target = PNC.Travel.Service.GetCurrentTarget(record)
        assertTrue(target ~= nil and target.x == 200 and target.y == 100, "live target points to next street waypoint")

        -- 2. Simulate walking forward along the street to x=260, then abstract.
        fakeBodyX = 260
        PNC.Travel.Service.OnAbstracted(record, fakeBody)
        assertEq(record.travel, nil, "ephemeral record.travel cleared on abstract")
        assertEq(record.orderSpec, nil, "ephemeral travel order cleared on abstract")
        assertTrue(group.journey.distanceTravelled >= 159.9 and group.journey.distanceTravelled <= 160.1,
            "group journey distanceTravelled advanced to ~160 (got " .. tostring(group.journey.distanceTravelled) .. ")")
        assertEq(group.journey.x, 260, "group journey x synced to live body")

        -- 3. Verify backward position does not rewind group journey.
        local syncedBackward, backReason = Bridge.SyncMemberLivePosition(group, 120, 100, 0, 12)
        assertEq(syncedBackward, false, "backward position rejected")
        assertEq(backReason, "not_advanced", "backward reason is not_advanced")

        if PNC.Registry then
            PNC.Registry.GetLiveZombie = prevGetLiveZombie
        end
        PNC.AbstractGroups = prevAbstractGroups
        print("PASS: pnc_group_travel_street_handoff_smoke")
    end)

    T.test("inventory_fluid_seed", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                GENERATOR_VERSION = 3,
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    if fullType == "Base.WaterBottle" then
                        local primary = {
                            getFluidTypeString = function() return "Water" end,
                            getFluidType = function() return "Water" end,
                        }
                        local container = {
                            getAmount = function() return 1 end,
                            getCapacity = function() return 1 end,
                            isInputLocked = function() return false end,
                            canPlayerEmpty = function() return true end,
                            getRainCatcher = function() return 0 end,
                            getPrimaryFluid = function() return primary end,
                            getSpecificFluidAmount = function() return 1 end,
                        }
                        return {
                            getConditionMax = function() return 10 end,
                            getUsedDelta = function() return 1 end,
                            getFluidContainer = function() return container end,
                        }
                    end
                    return {
                        getMaxCapacity = function() return 1 end,
                    }
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Model.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_Hydration.lua")

        local Inventory = PNC.Inventory
        local Internal = Inventory.Internal
        local dirtyReason

        PNC.Registry = {
            MarkDirty = function(_, reason) dirtyReason = reason end,
        }
        Inventory.SyncEquipmentFromInventory = function() end
        Inventory.RebuildCaches = function() end
        Internal.ItemContainerProfileCache = {}

        local legacyFull = {
            id = "water_full", type = "Base.WaterBottle", stack = 1,
        }
        T.equal(Inventory.NormalizeItemState(legacyFull), false,
            "default water bottle was treated as a mutation")
        T.equal(legacyFull.itemState, nil,
            "default water bottle stored redundant fluid metadata")
        local effectiveFull = Inventory.ResolveItemState(legacyFull)
        T.equal(effectiveFull.fluidAmount, 1,
            "metadata-free water bottle did not resolve to its definition amount")
        T.equal(effectiveFull.fluidPrimaryType, "Water",
            "metadata-free water bottle did not resolve its definition fluid")

        local explicitDefault = {
            id = "water_explicit_default", type = "Base.WaterBottle", stack = 1,
            uses = 1, itemState = {
                fluidAmount = 1, fluidCapacity = 1,
                fluidPrimaryType = "Water",
                fluids = { { type = "Water", amount = 1 } },
            },
        }
        T.equal(Inventory.NormalizeItemState(explicitDefault), true,
            "redundant default water state was not compacted")
        T.equal(explicitDefault.uses, nil,
            "redundant default drainable uses remained in memory")
        T.equal(explicitDefault.itemState, nil,
            "redundant default fluid state remained in memory")

        local explicitEmpty = {
            id = "water_empty", type = "Base.WaterBottle", stack = 1, uses = 0,
        }
        T.equal(Inventory.NormalizeItemState(explicitEmpty), true,
            "explicit empty water bottle was not normalized")
        T.equal(explicitEmpty.itemState.fluidAmount, 0,
            "explicit empty water bottle did not preserve emptiness")
        T.equal(explicitEmpty.itemState.fluidPrimaryType, nil,
            "explicit empty water bottle retained a primary fluid")
        local effectiveEmpty = Inventory.ResolveItemState(explicitEmpty)
        T.equal(effectiveEmpty.fluidAmount, 0,
            "explicit empty water bottle resolved as full")
        T.equal(effectiveEmpty.fluidPrimaryType, nil,
            "explicit empty water bottle resolved an inherited fluid")

        local record = {
            id = "npc_fluid_seed",
            inventory = {
                revision = 1, cachedWeight = 0, maxWeight = 8,
                rootMaxWeight = 8, equipped = { primary = nil, secondary = nil,
                    bag = nil }, worn = {}, attached = {},
                items = {
                    water = { id = "water", type = "Base.WaterBottle", stack = 1,
                        container = "root" },
                },
                containers = { root = { maxWeight = 8, items = { "water" } } },
                template = { generatorVersion = 3 },
            },
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
        }
        Inventory.EnsureRecordInventory(record)
        T.equal(record.inventory.items.water.itemState, nil,
            "default water bottle stored redundant record state")
        T.equal(dirtyReason, nil,
            "metadata-only identity projection does not dirty a clean seed inventory")
    end)

    T.test("lumber_behavior", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local moveCalls = 0
        local haltCalls = 0
        local registered = {}

        PNC = {
            Const = { ORDER_LUMBER = "lumber" },
            Core = {
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x1 - x2, y1 - y2
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            OrderSystem = {
                RegisterNormalizer = function(kind) registered.normalizer = kind end,
            },
            JobSystem = {
                RegisterOrder = function(kind) registered.order = kind end,
            },
            BehaviorRegistry = {
                Register = function(job) registered.job = job end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                MoveRecord = function() moveCalls = moveCalls + 1 end,
                HaltMovement = function() haltCalls = haltCalls + 1 end,
            },
        }

        local Lumber = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Lumber.lua")
        T.equal(registered.normalizer, "lumber", "lumber order normalizer registered")
        T.equal(registered.order, "lumber", "lumber order registered")
        T.equal(registered.job, "Lumber", "lumber behavior registered")

        local record = {
            id = "worker:live", x = 0, y = 0, z = 0,
            runtime = {
                lumber = {
                    phase = "TRAVEL", approachX = 10.5, approachY = 20.5,
                    approachZ = 0, treeX = 10, treeY = 20,
                },
            },
        }
        local body = {
            getX = function() return 10.5 end,
            getY = function() return 20.5 end,
            getZ = function() return 0 end,
            faceLocationF = function() end,
        }

        T.truthy(Lumber.TickWork(record, body, {
            operation = "LUMBER", x = 1.5, y = 1.5, z = 0,
        }), "live lumber behavior accepts the production order")
        T.equal(moveCalls, 0,
            "live lumber does not reissue travel from stale record coordinates")
        T.equal(haltCalls, 1,
            "live lumber holds the body at the approach point")
    end)

    T.test("lumber_diagnostics", function()
        -- uses shared kernel T
        local setting
        local logs = 0
        local traces = 0

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            DebugSettings = {
                Register = function(spec) setting = spec end,
                IsEnabled = function() return false end,
            },
            DebugTrace = {
                Record = function() traces = traces + 1 end,
            },
        }

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogInfo = function() logs = logs + 1 end,
            },
            LumberService = {},
        }

        local Diagnostics = T.load("ProjectHoomans", "server",
            "PNC/Lumber/LumberService/PNC_LumberService_Diagnostics.lua")
        T.equal(setting.id, "ProjectHoomans.LumberAudit",
            "lumber audit setting is registered centrally")
        T.falsy(Diagnostics.IsEnabled(), "lumber audit defaults disabled")
        T.equal(setting.defaultEnabled, false, "lumber audit is opt-in")
        T.equal(setting.runtimeMutable, true, "lumber audit is runtime mutable")

        setting.apply(true)
        T.truthy(Diagnostics.IsEnabled(), "lumber audit can be enabled")
        local record = { id = "npc:1", runtime = {} }
        local job = { id = "job:1", phase = "CHOPPING", targetKey = "tree:1" }
        T.truthy(Diagnostics.RecordTransition(record, job, nil, "abstract_chopping", {
            treeLoaded = true,
        }), "first transition is recorded")
        T.equal(logs, 1, "lumber transition logs once")
        T.equal(traces, 1, "lumber transition enters the debug trace")
        T.falsy(Diagnostics.RecordTransition(record, job, nil, "abstract_chopping", {
            treeLoaded = true,
        }), "unchanged transition is deduplicated")
        T.equal(logs, 1, "duplicate transition does not spam logs")

        setting.apply(false)
        T.falsy(Diagnostics.IsEnabled(), "lumber audit can be disabled")
    end)

    T.test("lumber_executor", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local jobs = {
            worker = {
                id = "job:worker", npcId = "worker", zoneId = "zone:1",
                active = true, revision = 3, createdAt = 10,
            },
        }
        local live = true
        local started, cancelled, completed

        PNC = {
            Const = { ORDER_LUMBER = "lumber" },
            LumberService = {
                GetJob = function(id) return jobs[tostring(id)] end,
                GetZone = function(id)
                    return tostring(id) == "zone:1"
                        and { enabled = true, workers = { worker = true } }
                        or nil
                end,
                ValidateJob = function(npcId, jobId)
                    return tostring(npcId) == "worker"
                        and tostring(jobId) == "job:worker"
                end,
                StartJob = function(lease)
                    started = true
                    jobs.worker.leaseId = lease.leaseId
                    return true
                end,
                TickJob = function() return true, false, "working" end,
                CancelJob = function() cancelled = true; return true end,
                RestoreOrder = function() end,
                ReleaseTree = function() end,
            },
            Registry = {
                GetLiveZombie = function() return live and {} or nil end,
            },
            Tasking = {
                Commands = {
                    RegisterProvider = function(_, provider)
                        -- Supports both colon-style and function-style test doubles.
                        if type(_) == "table" then return true, provider end
                        return true, _
                    end,
                },
            },
            OrderSystem = {
                RegisterNormalizer = function() return true end,
            },
            JobSystem = { RegisterOrder = function() return true end },
            BehaviorRegistry = { Register = function() return true end },
        }

        -- The production call is dot-style; expose a capture that accepts it.
        PNC.Tasking.Commands.RegisterProvider = function(domain, provider)
            PNC.LumberExecutorRegisteredDomain = domain
            PNC.LumberExecutorRegistered = provider
            return true, provider
        end

        local Executor = T.load("ProjectHoomans", "server",
            "PNC/Lumber/PNC_LumberExecutor.lua")
        T.equal(PNC.LumberExecutorRegisteredDomain, nil,
            "legacy duplicate lumber Tasking provider is retired under UnifiedWorkSystemV2")
        local candidates = Executor.GetCandidates("worker")
        T.equal(#candidates, 1, "one lumber candidate")
        T.equal(candidates[1].sourceRef, "job:worker", "candidate job reference")
        T.truthy(Executor.Validate(candidates[1]), "candidate remains valid")
        local assignment = Executor.Assign(candidates[1])
        T.equal(assignment.executionMode, "LIVE", "live execution mode")
        T.truthy(Executor.Start({ npcId = "worker", leaseId = "lease:1",
            sourceRef = "job:worker", executionMode = assignment.executionMode }),
            "provider start")
        T.truthy(started, "service start called")
        jobs.worker.phase, jobs.worker.lastProgressAt = "CHOPPING", 100
        local recovery = Executor.GetRecoveryState({ npcId = "worker",
            lastProgressAt = 0 })
        T.truthy(recovery.watchable, "lumber exposes active chop recovery")
        T.equal(recovery.lastProgressAt, 100,
            "lumber recovery uses service progress")
        jobs.worker.phase = "WAITING_FOR_TOOL"
        recovery = Executor.GetRecoveryState({ npcId = "worker" })
        T.falsy(recovery.watchable, "lumber tool wait is not treated as a stall")
        T.truthy(Executor.CanContinue({
            npcId = "worker", leaseId = "lease:1", sourceRef = "job:worker",
        }), "provider can continue")
        T.truthy(Executor.Tick({ npcId = "worker", leaseId = "lease:1" }),
            "provider tick")
        T.truthy(Executor.Cancel({ npcId = "worker", leaseId = "lease:1" }, "test"),
            "provider cancel")
        T.truthy(cancelled, "service cancel called")

        live = false
        assignment = Executor.Assign(candidates[1])
        T.equal(assignment.executionMode, "ABSTRACT", "abstract execution mode")

        -- In the complete server composition the WorkService adapter is present. The
        -- compatibility executor must then stay unregistered so one lumber job cannot
        -- be claimed by both durable routes.
        PNC.LumberWorkAdapter = { EnsureOrder = function() return true end }
        PNC.WorkService = {}
        PNC.LumberExecutorRegisteredDomain = nil
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberExecutor.lua")
        T.equal(PNC.LumberExecutorRegisteredDomain, nil,
            "direct lumber provider is fenced when WorkService is available")
    end)
end)

return T.finish("farming_lumber_fishing.farming_lumber_fishing_alpha")
