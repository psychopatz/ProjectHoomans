-- Consolidated ProjectHoomans domain test suite: settlement_facilities/settlement_facilities_echo (4 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("settlement_facilities.settlement_facilities_echo", function()
    T.test("stockpile_outside_base", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local baseZone = { geometry = { id = "base-zone" } }
        local region = { levels = { [0] = { rows = { [10] = { 30, 31 } } } } }
        local square = {
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function(_, ignore) return ignore == false end,
        }

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { get = function(id) return id == "zone:1" and baseZone or nil end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(_, x, y)
                    return x >= 0 and x <= 20 and y >= 0 and y <= 20
                end,
                containsPoint = function(_, x, y, z)
                    return z == 0 and x >= 30 and x <= 31 and y == 10
                end,
            }
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return z == 0 and x >= 30 and x <= 31 and y == 10 and square or nil
                end,
            }
        end

        PNC = {
            BaseService = {
                Get = function(id)
                    return id == "base:1" and {
                        id = "base:1", baseZoneId = "zone:1",
                        stockpileNodeIds = {}, facilityIds = { ["facility:1"] = true },
                    } or nil
                end,
            },
            SettlementRepository = {
                State = { components = {} },
                GetComponent = function(id)
                    return id == "component:stockpile" and {
                        role = "storage.stockpile", region = region,
                    } or nil
                end,
                GetFacility = function(id)
                    return id == "facility:1" and {
                        id = "facility:1", definitionId = "stockpile",
                        constructionState = "BUILT",
                        componentIds = { ["component:stockpile"] = true },
                    } or nil
                end,
                GetStockpileNode = function() return nil end,
            },
            PathService = {
                Internal = { isSquareWalkable = function() return true end },
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_StockpileAccessService.lua")
        local access = Service.FindNearest("base:1", 30, 10, 0, {
            requireLoaded = true,
        })
        T.truthy(access, "facility access can be outside the base geometry")
        T.equal(access.x, 30, "external region tile is a valid access target")
        T.truthy(Service.ContainsFacilityRegionTile("facility:1", 31, 10, 0),
            "drop validation uses stockpile region membership")

        local Validation = { Internal = {} }
        Validation.Internal.Result = function(ok, reason, details)
            return { ok = ok, reason = reason, details = details }
        end
        Validation.Internal.LevelDefinition = function()
            return { componentLimits = {
                ["storage.stockpile"] = { kind = "region", minCount = 1,
                    maxCount = 1, minTotalTiles = 1, maxTotalTiles = 1000 },
            } }
        end
        Validation.Internal.BaseContainsRegion = function() return false end
        Validation.Internal.FacilityContainsRegion = function() return false end
        Validation.Internal.ComponentStats = function()
            return { ["storage.stockpile"] = 1 }, { ["storage.stockpile"] = 2 }
        end
        Validation.Internal.WorkZoneTouchesFacility = function() return false end
        PNC.FacilityValidationService = Validation
        PNC.FacilityDefinitions = {
            GetComponentLimit = function()
                return { kind = "region", minCount = 1, maxCount = 1,
                    minTotalTiles = 1, maxTotalTiles = 1000 }
            end,
        }
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function() return false end,
                containsPoint = function(_, x, y, z)
                    return z == 0 and x >= 30 and x <= 31 and y == 10
                end,
                validate = function(value) return true, nil, value end,
                isConnected = function() return true end,
                countTiles = function() return 2 end,
                intersects = function() return false end,
                subtract = function(region) return region end,
                containsRegion = function() return false end,
                isConnected = function() return true end,
            }
        end
        -- The component validator is loaded after the access service; invalidate the
        -- earlier preload so its require observes the test's validation functions.
        package.loaded["PsychopatzCore/World/PC_GridRegion"] = nil
        T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityValidationService/PNC_FacilityValidationService_Components.lua")
        local check = PNC.FacilityValidationService.NormalizeComponent(
            { id = "base:1" },
            { id = "facility:1", definitionId = "stockpile", constructionRegion = {} },
            { id = "component:stockpile", kind = "region", role = "storage.stockpile",
                region = region }
        )
        T.falsy(check.ok, "stockpile storage can be moved outside the base")
        T.equal(check.reason, "OUTSIDE_BASE", "external stockpile move reason")

        local initialCheck = PNC.FacilityValidationService.NormalizeComponent(
            { id = "base:1" },
            { id = "facility:new", definitionId = "stockpile" },
            { kind = "region", role = "storage.stockpile", region = region }
        )
        T.falsy(initialCheck.ok,
            "initial stockpile creation must remain inside the base")
        T.equal(initialCheck.reason, "OUTSIDE_BASE",
            "initial stockpile outside-base reason")

        PNC.BaseValidationService = {
            Internal = {
                Result = function(ok, reason, details)
                    return { ok = ok, reason = reason, details = details }
                end,
            },
            ProjectFootprint = function(value) return value end,
        }
        PNC.SettlementDefinitions = {
            GetTerritoryCapacity = function() return 100 end,
        }
        package.loaded["PsychopatzCore/World/PC_GridRegion"] = nil
        T.load("ProjectHoomans", "server",
            "PNC/Settlement/BaseValidationService/PNC_BaseValidationService_Territory.lua")
        local territoryCheck = PNC.BaseValidationService.CanChange(
            PNC.BaseService.Get("base:1"),
            { levels = { [0] = { rows = { [10] = { 30, 31 } } } } },
            { levels = { [0] = { rows = { [10] = { 30, 31 } } } } },
            "REMOVE"
        )
        T.falsy(territoryCheck.ok,
            "external stockpile region blocks base territory shrinking")
        T.equal(territoryCheck.details.anchorType, "facility_component",
            "stockpile shrink guard identifies the anchored component")
    end)

    T.test("stockpile_visual", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" } })

        local function event()
            return { Add = function() end }
        end

        local tickCallback
        local loadSquareCallback
        local removeCallback
        Events = { OnInitGlobalModData = event(), OnGameStart = event(),
            OnTick = { Add = function(callback) tickCallback = callback end },
            LoadGridsquare = {
                Add = function(callback) loadSquareCallback = callback end,
            },
            OnObjectAboutToBeRemoved = {
                Add = function(callback) removeCallback = callback end,
            },
        }

        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {}
        end
        package.preload["PNC/Server/Server/PNC_Server_TickRegistry"] = function()
            return {
                Register = function(_, spec)
                    tickCallback = type(spec) == "table" and spec.pump or nil
                end,
            }
        end

        local function list(items)
            return {
                size = function() return #items end,
                get = function(_, index) return items[index + 1] end,
            }
        end

        local function region(x, y, z)
            return { levels = { [z] = { rows = { [y] = { x, x } } } } }
        end

        local squares = {}
        local function newSquare(x, y, z)
            local square = { x = x, y = y, z = z, objects = {},
                removeCalls = 0 }
            function square:getX() return self.x end
            function square:getY() return self.y end
            function square:getZ() return self.z end
            function square:getObjects() return list(self.objects) end
            function square:AddTileObject(object)
                -- Simulate the engine's AddTileObject/createContainersFromSpriteProperties
                -- path for a furniture sprite carrying native container metadata.
                if object.objectType == "isoobject" then
                    object.container = { engineCreated = true }
                end
                self.objects[#self.objects + 1] = object
            end
            function square:AddSpecialObject(object)
                self.specialCalls = (self.specialCalls or 0) + 1
                if object.objectType == "thumpable" then
                    -- Simulate IsoObject.addToWorld/createContainersFromSpriteProperties.
                    object.container = { engineCreated = true }
                    object.outlineOnMouseover = true
                end
                self.objects[#self.objects + 1] = object
            end
            function square:transmitRemoveItemFromSquare(object)
                self.removeCalls = self.removeCalls + 1
                for index = #self.objects, 1, -1 do
                    if self.objects[index] == object then
                        table.remove(self.objects, index)
                    end
                end
                return 0
            end
            function square:RemoveTileObject(object)
                return self:transmitRemoveItemFromSquare(object, true)
            end
            squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)] = square
            return square
        end

        local squareA = newSquare(10, 20, 0)
        local squareB = newSquare(30, 40, 0)
        getCell = function()
            return { getGridSquare = function(_, x, y, z)
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end }
        end

        local transmitCount = 0
        local now = 0
        local isoObjectCreates = 0
        local thumpableCreates = 0
        local function newObject(objectType, square, sprite)
            local object = { square = square, sprite = sprite, data = {},
                objectType = objectType, container = { stale = true },
                outlineOnMouseover = true }
            if objectType == "thumpable" then
                object.thumpable = true
                object.dismantable = true
                object.barricade = true
                object.hoppable = true
                object.door = true
                object.canPassThrough = true
            end
            function object:getModData() return self.data end
            function object:getSpriteName() return self.sprite end
            function object:removeAllContainers() self.container = nil end
            function object:setOutlineOnMouseover(value)
                self.outlineOnMouseover = value
            end
            function object:setIsContainer(value) self.isContainer = value end
            function object:setIsThumpable(value) self.thumpable = value end
            function object:setIsDismantable(value) self.dismantable = value end
            function object:setCanBarricade(value) self.barricade = value end
            function object:setIsHoppable(value) self.hoppable = value end
            function object:setIsDoor(value) self.door = value end
            function object:setCanPassThrough(value) self.canPassThrough = value end
            function object:transmitCompleteItemToClients()
                transmitCount = transmitCount + 1
            end
            function object:transmitModData() end
            return object
        end

        IsoObject = {
            new = function(square, sprite)
                isoObjectCreates = isoObjectCreates + 1
                return newObject("isoobject", square, sprite)
            end,
        }
        IsoThumpable = {
            new = function(_, square, sprite)
                thumpableCreates = thumpableCreates + 1
                return newObject("thumpable", square, sprite)
            end,
        }

        local components = {
            storage = { id = "storage", facilityId = "facility-1",
                role = "storage.stockpile", region = region(10, 20, 0) },
            work = { id = "work", facilityId = "facility-1",
                role = "work.zone", region = region(99, 99, 0) },
        }
        local facility = {
            id = "facility-1", definitionId = "stockpile", level = 1,
            constructionState = "BUILT", componentIds = { storage = true, work = true },
            constructionRegion = region(99, 99, 0),
        }

        PNC = {
            Core = { Now = function() return now end },
            FacilityDefinitions = {},
            SettlementRepository = {
                Loaded = true,
                State = { facilities = { facility = facility } },
                GetComponent = function(id) return components[id] end,
                GetFacility = function() return facility end,
                MarkDirty = function() end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Settlement/PNC_FacilityDefinitions/PNC_FacilityDefinitions_Core.lua")
        T.load("ProjectHoomans", "common_lua",
            "PNC/Core/Settlement/PNC_FacilityDefinitions/PNC_FacilityDefinitions_Stockpile.lua")
        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_StockpileVisualService.lua")

        T.equal(Service.GetVisualSpec(1).sprite, "furniture_storage_01_53",
            "level 1 uses the captured table object")
        T.equal(Service.GetVisualSpec(2).sprite, "furniture_storage_02_29",
            "level 2 uses the captured chest object")
        T.equal(Service.GetVisualSpec(3).sprite, "furniture_storage_01_49",
            "level 3 uses the captured drawers object")
        T.equal(Service.GetVisualSpec(4).sprite, "furniture_storage_01_46",
            "level 4 uses the captured drawers object")
        T.equal(Service.GetVisualSpec(5).sprite, "furniture_storage_01_32",
            "level 5 uses the captured drawers object")
        T.equal(Service.GetVisualSpec(1).objectType, "thumpable",
            "level 1 uses the persistent furniture object type")
        T.equal(Service.GetVisualSpec(6).sprite, "furniture_storage_01_12",
            "level 6 continues the captured furniture objects")
        T.equal(Service.GetVisualSpec(13).sprite, "furniture_storage_02_12",
            "tier 13 uses the last captured furniture sprite")
        T.equal(Service.GetVisualSpec(19).sprite, "furniture_storage_02_12",
            "unconfigured future tiers fall back to the latest visual")

        local ok, object = Service.Apply(facility)
        T.equal(ok, true, "stockpile visual is created")
        T.equal(object.sprite, "furniture_storage_01_53",
            "visual is placed on the stockpile region")
        T.equal(object.objectType, "thumpable",
            "stockpile visual uses the persistent furniture object")
        T.equal(isoObjectCreates, 0,
            "stockpile visual does not use the transient IsoObject constructor")
        T.equal(thumpableCreates, 1,
            "stockpile visual uses the thumpable constructor")
        T.equal(#squareA.objects, 1, "real world object is added to the target square")
        T.equal(#squareB.objects, 0, "work zone does not receive the visual")
        T.equal(transmitCount, 1, "created object is transmitted to clients")

        -- A base-game/other-mod object on the same square must never be treated as
        -- one of this mod's visuals, even if it happens to reuse the marker key.
        local baseObject = newObject("thumpable", squareA, "furniture_storage_01_49")
        baseObject.data.PNC_StockpileVisual = { owner = "OtherMod",
            facilityId = facility.id, sprite = baseObject.sprite, tier = 8,
            objectType = "thumpable" }
        squareA.objects[#squareA.objects + 1] = baseObject

        Service.Apply(facility)
        squareA.objects[1].container = { persisted = true }
        squareA.objects[1].outlineOnMouseover = true
        Service.Apply(facility)
        T.equal(#squareA.objects, 2, "reconcile does not duplicate the visual")
        T.equal(transmitCount, 1, "idempotent reconcile does not retransmit")
        T.equal(squareA.objects[2], baseObject,
            "other-mod object remains untouched during reconcile")
        T.equal(squareA.objects[1].container, nil,
            "reconcile removes a persisted furniture container")
        T.equal(squareA.objects[1].outlineOnMouseover, false,
            "reconcile removes the persisted interaction outline")

        facility.level = 2
        ok, object = Service.Apply(facility)
        T.equal(ok, true, "tier upgrade swaps the visual")
        T.equal(object.sprite, "furniture_storage_02_29",
            "level 2 object uses the requested sprite")
        T.equal(#squareA.objects, 2, "tier swap leaves the base object and one visual")
        T.truthy(squareA.removeCalls > 0, "tier swap removes the old world object")
        T.equal(transmitCount, 2, "tier swap transmits the replacement object")
        T.equal(squareA.objects[1], baseObject,
            "tier swap does not remove the other-mod object")

        local previous = facility.stockpileVisual
        components.storage.region = region(30, 40, 0)
        ok, object = Service.Apply(facility, previous)
        T.equal(ok, true, "moving the stockpile moves the visual")
        T.equal(#squareA.objects, 1, "old stockpile tile keeps the base object")
        T.equal(#squareB.objects, 1, "new stockpile tile receives the visual")
        T.equal(object.sprite, "furniture_storage_02_29",
            "moved visual keeps the current level")

        facility.level = 6
        ok, object = Service.Apply(facility)
        T.equal(ok, true, "level 6 swaps to the captured furniture object")
        T.equal(object.sprite, "furniture_storage_01_12",
            "level 6 uses the captured drawers sprite")
        T.equal(object.objectType, "thumpable",
            "level 6 creates the persistent furniture object")
        T.truthy(squareB.specialCalls > 0,
            "thumpable visual uses the special-object insertion path")
        T.equal(object.container, nil,
            "test object starts without a container after cleanup")
        T.equal(object.outlineOnMouseover, false,
            "visual does not present a hover interaction outline")
        T.equal(object.thumpable, false,
            "furniture visual cannot be damaged or opened as furniture")
        T.equal(object.dismantable, false,
            "furniture visual cannot be dismantled")
        T.equal(object.barricade, false,
            "furniture visual cannot be barricaded")
        T.equal(object.hoppable, false,
            "furniture visual cannot be hopped through")
        T.equal(object.door, false,
            "furniture visual cannot act as a door")
        T.equal(object.canPassThrough, false,
            "furniture visual retains blocking collision")
        T.equal(object.data.PNC_StockpileVisual.visualOnly, true,
            "world marker identifies the object as visual-only")
        T.equal(object.data.PNC_StockpileVisual.hasContainer, false,
            "world marker records that no container is available")

        -- The world object can disappear when its square is unloaded even though the
        -- persisted facility record remains. The square-load event should repair it
        -- without scanning every facility on every tick.
        T.truthy(loadSquareCallback, "stockpile visual installs a square-load repair")
        T.truthy(removeCallback, "stockpile visual observes visual removal")
        T.truthy(tickCallback, "stockpile visual installs a bounded retry tick")
        now = 500
        tickCallback()
        local missingObject = squareB.objects[1]
        removeCallback(missingObject)
        squareB.objects = {}
        loadSquareCallback(squareB)
        T.equal(#squareB.objects, 1,
            "square-load repair recreates a missing visual in a loaded square")

        local savedSquareB = squareB
        local unloadedObject = squareB.objects[1]
        removeCallback(unloadedObject)
        savedSquareB.objects = {}
        squares["30:40:0"] = nil
        now = 10000
        tickCallback()
        T.equal(#savedSquareB.objects, 0,
            "unloaded square defers visual repair")

        squareB = newSquare(30, 40, 0)
        loadSquareCallback(squareB)
        T.equal(#squareB.objects, 1,
            "square-load repair applies when the stockpile square loads again")

        -- A visual saved by the previous plain-object implementation has no current
        -- schema and must reset on the next reconcile.
        local legacyObject = squareB.objects[1]
        legacyObject.objectType = "isoobject"
        legacyObject.data.PNC_StockpileVisual.objectType = "isoobject"
        legacyObject.data.PNC_StockpileVisual.schemaVersion = nil
        ok, object = Service.Apply(facility)
        T.equal(ok, true, "old stockpile visual is reset and replaced")
        T.equal(object.objectType, "thumpable",
            "reset visual uses the persistent furniture object")
        T.equal(object.container, nil,
            "migrated visual has no container")
    end)

    T.test("storage_job_requirements", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[key] = copy(child) end
            return output
        end

        local storage = {
            id = "storage:debug", tier = 1, revision = 4,
            inventory = { records = {}, revision = 2 },
        }
        local worker = {
            id = "worker:debug", name = "Debug Worker", alive = true,
            inventory = { items = {}, equipped = {}, revision = 1 },
            equipment = {}, runtime = {},
        }
        local transferCount = 0
        local commitCount = 0
        local activityCount = 0
        local dirtyCount = 0
        local equippedHands = 0
        local requestIDs = {}
        local livePrimary
        local livePhysicalItem = {
            type = "Base.Axe",
            getFullType = function(item) return item.type end,
        }
        local liveBody = {
            id = worker.id,
            setPrimaryHandItem = function(_, item) livePrimary = item end,
            getPrimaryHandItem = function() return livePrimary end,
        }

        local function inventoryCopy(value)
            return copy(value)
        end

        local CoreInventory = {
            Serializer = {
                serialize = function(value) return inventoryCopy(value) end,
                deserialize = function(value) return inventoryCopy(value) end,
            },
            encodeItem = function(_, quantity)
                return { typeId = 44, quantity = quantity or 1 }
            end,
            deposit = function(inventory, value)
                inventory.records[#inventory.records + 1] = copy(value)
                return true, "deposited"
            end,
            transfer = function(source, destination, _, quantity)
                transferCount = transferCount + 1
                local ok, removed = source:remove(nil, quantity)
                if not ok then return false, removed end
                for index = 1, #removed do
                    local added, reason = destination:add(removed[index])
                    if not added then
                        source:restoreRemoved(removed)
                        return false, reason
                    end
                end
                return true, removed
            end,
        }

        local Service = {
            Internal = {
                Constants = { TYPE_ID = "typeId", QUANTITY = "quantity" },
                CoreInventory = CoreInventory,
                DebugAllowed = function() return true end,
                RememberRequest = function(_, requestID)
                    requestID = tostring(requestID or "")
                    if requestID == "" or requestIDs[requestID] then return false end
                    requestIDs[requestID] = true
                    return true
                end,
                Preflight = function() return true end,
                StorageSelectionSource = function(currentStorage, selections)
                    local selection = selections[1]
                    local selected = currentStorage.inventory.records[
                        selection.recordIndex]
                    local source = { quantity = selection.quantity }
                    function source:remove(_, quantity)
                        if quantity ~= self.quantity then return false, "quantity_mismatch" end
                        for index = #currentStorage.inventory.records, 1, -1 do
                            if currentStorage.inventory.records[index] == selected then
                                table.remove(currentStorage.inventory.records, index)
                                break
                            end
                        end
                        return true, { selected }
                    end
                    function source:restoreRemoved(records)
                        for index = 1, #records do
                            currentStorage.inventory.records[#currentStorage.inventory.records + 1] = records[index]
                        end
                        return true
                    end
                    function source:release() end
                    return source
                end,
                RecordActivity = function() activityCount = activityCount + 1 end,
                CommitStorage = function() commitCount = commitCount + 1 end,
                LogTransaction = function() end,
            },
            Metrics = { withdrawals = 0 },
            ResolveForPlayer = function() return storage end,
            DebugAction = function(_, args)
                return true, "added", storage, { products = args.products }
            end,
        }
        PNC = {
            ColonyStorageService = Service,
            JobRequirements = {
                Get = function(operation)
                    return operation == "LUMBER" and {
                        requirements = {
                            { role = "primary_tool", candidates = { "Base.Axe" },
                                quantity = 1, durable = true, equipSlot = "primary",
                                validator = "lumber_tool" },
                        },
                    } or nil
                end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    return {
                        type = fullType,
                        getFullType = function(item) return item.type end,
                    }
                end,
                ApplyHands = function() equippedHands = equippedHands + 1 end,
                IsNetworkedGame = function() return false end,
            },
            SupplyInventory = {
                CreateDestination = function(record)
                    local destination = {
                        itemIDs = {}, physicalItems = { livePhysicalItem },
                    }
                    function destination:add()
                        local itemID = "worker-item:1"
                        record.inventory.items[itemID] = {
                            id = itemID, type = "Base.Axe", stack = 1,
                        }
                        self.itemIDs[#self.itemIDs + 1] = itemID
                        return true, { itemIDs = { itemID } }
                    end
                    function destination:remove() return true end
                    return destination
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(record) return record.inventory end,
                EquipPrimary = function(record, itemID)
                    record.inventory.equipped.primary = itemID
                    record.equipment.primaryFullType = "Base.Axe"
                    return true, "equipped_primary"
                end,
                RebuildCaches = function() end,
            },
            Registry = {
                Get = function(id) return tostring(id) == worker.id and worker or nil end,
                GetLiveZombie = function(id)
                    return tostring(id) == worker.id and liveBody or nil
                end,
                MarkDirty = function() dirtyCount = dirtyCount + 1 end,
            },
            LumberService = {
                GetToolDiagnostic = function() return {
                    usable = false, reason = "lumber_tool_missing",
                } end,
            },
            Core = { DeepCopy = copy },
        }

        local Loaded = T.load("ProjectHoomans", "server",
            "PNC/Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_JobRequirements.lua")
        T.truthy(Loaded.DebugSupplyJobRequirements,
            "job requirement debug API is registered")

        local ok, reason, resultStorage, details =
            Loaded.DebugSupplyJobRequirements({ id = "admin" }, {
                storageId = storage.id, operation = "LUMBER", target = "worker",
                npcId = worker.id, requestId = "job-debug-1",
            })
        T.truthy(ok, reason or "lumber requirement grant")
        T.equal(reason, "job_requirements_granted", "grant outcome")
        T.equal(resultStorage, storage, "grant returns the changed storage")
        T.equal(details.products[1].fullType, "Base.Axe", "granted axe type")
        T.equal(worker.equipment.primaryFullType, "Base.Axe",
            "granted axe is equipped in the canonical record")
        T.equal(livePrimary, livePhysicalItem,
            "granted axe is the physical item placed in the live worker inventory")
        T.equal(transferCount, 1, "grant uses one storage transfer")
        T.equal(commitCount, 1, "grant commits storage once")
        T.equal(activityCount, 1, "grant records storage activity")
        T.equal(dirtyCount, 1, "grant marks the NPC dirty")
        T.equal(equippedHands, 0,
            "physical live grant does not create a duplicate hand item")

        local stored, storedReason, _, storedDetails =
            Loaded.DebugSupplyJobRequirements({ id = "admin" }, {
                storageId = storage.id, operation = "LUMBER", target = "storage",
                requestId = "job-debug-storage-1",
            })
        T.truthy(stored, storedReason or "storage-only requirement grant")
        T.equal(storedReason, "job_requirements_added",
            "storage-only requirement outcome")
        T.equal(storedDetails.target, "storage",
            "storage-only requirement target is preserved")

        local controllerSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Storage/PNC_StorageController.lua")
        local modalSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Storage/PNC_StorageJobRequirementsModal.lua")
        local modalModelSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Storage/PNC_StorageJobRequirementsModal_Model.lua")
        T.contains(controllerSource, '"job_requirements", "UI_PNC_Storage_JobRequirements"',
            "storage debug drawer still exposes a Lumber-only action")
        T.contains(controllerSource, "JobRequirementsModal.Open",
            "storage debug drawer does not open the job requirements modal")
        T.falsy(controllerSource:find("job_requirements_lumber", 1, true),
            "storage controller still hardcodes Lumber")
        T.contains(modalSource, 'target = "storage"',
            "job requirements modal does not target colony storage")
        T.contains(modalSource, "Model.Operations",
            "job requirements modal cannot enumerate registered jobs")
        T.contains(modalModelSource, "WorkRegistry.All",
            "job requirements modal does not include the work catalog")

        local duplicate, duplicateReason = Loaded.DebugSupplyJobRequirements(
            { id = "admin" }, {
                storageId = storage.id, operation = "LUMBER", target = "worker",
                npcId = worker.id, requestId = "job-debug-1",
            })
        T.falsy(duplicate, "duplicate requirement request rejected")
        T.equal(duplicateReason, "duplicate_request",
            "duplicate requirement request reason")
    end)

    T.test("storage_tooltip_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Inventory = { Internal = {} },
        }
        PNC.Inventory.Internal.countMapEntries = function(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local Query = require
            "PNC/Core/Colony/Storage/PNC_ColonyStorageQuery"

        local foodRecord = {
            [C.TYPE_ID] = 1001,
            [C.QUANTITY] = 2,
            [C.FLAGS] = C.FLAG_CONDITION + C.FLAG_FOOD,
            [C.CODEC_ID] = C.CODEC_FOOD,
            [C.STATE] = {
                3,
                { 1, false, false, false, 24, -0.2, -0.1 },
            },
            [C.UNIT_WEIGHT] = 0.2,
        }
        local fluidRecord = {
            [C.TYPE_ID] = 1002,
            [C.QUANTITY] = 1,
            [C.FLAGS] = C.FLAG_FLUID,
            [C.CODEC_ID] = C.CODEC_FLUID,
            [C.STATE] = {
                {
                    fluidAmount = 0.75,
                    fluidCapacity = 1,
                    fluidPrimaryType = "Water",
                    fluids = {
                        { type = "Water", amount = 0.5 },
                        { type = "Bleach", amount = 0.25 },
                    },
                },
            },
            [C.UNIT_WEIGHT] = 1.1,
        }

        local rows = Query.GetVisibleRows({ inventory = {
            records = { foodRecord, fluidRecord },
        } }, {})
        local foodRow
        local fluidRow
        for _, row in ipairs(rows) do
            if row.recordIndex == 1 then foodRow = row end
            if row.recordIndex == 2 then fluidRow = row end
        end

        T.truthy(foodRow and foodRow.tooltipState,
            "food storage state projection missing")
        T.equal(foodRow.tooltipState.age, 1,
            "food storage age was not decoded")
        T.equal(foodRow.tooltipState.condition, 3,
            "compact condition was not normalized for the tooltip")
        T.equal(foodRow.tooltipState.hungChange, -0.2,
            "food storage hunger state was not decoded")
        T.equal(foodRow.tooltipState.foodLastAgedHours, nil,
            "server aging checkpoint leaked into tooltip projection")

        T.truthy(fluidRow and fluidRow.tooltipState,
            "fluid storage state projection missing")
        T.equal(fluidRow.tooltipState.fluidAmount, 0.75,
            "fluid amount was not projected")
        T.equal(#fluidRow.tooltipState.fluids, 2,
            "fluid mixture components were not projected")
        T.equal(fluidRow.tooltipState.fluids[2].type, "Bleach",
            "fluid mixture component type was not preserved")
    end)
end)

return T.finish("settlement_facilities.settlement_facilities_echo")
