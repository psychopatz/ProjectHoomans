-- Consolidated ProjectHoomans domain test suite: tasking_work/tasking_work_echo (7 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("tasking_work.tasking_work_echo", function()
    T.test("workshop_catalog_grouping", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return {
                Probe = function(fullType)
                    return { name = tostring(fullType), texture = nil }
                end,
            }
        end

        package.preload["PNC/Core/Settlement/PNC_FacilityState"] = function()
            return { IsBuilt = function() return true end }
        end

        PNC = {
            WorkDefinitions = {
                CRAFTING_SKILL_ORDER = { "CARVING", "BLACKSMITH" },
                GetStation = function(_, operation)
                    if operation == "CRAFT" then
                        return {
                            id = "workshop", facilityId = "workshop",
                            role = "work.craft", labelKey = "CRAFTING STATION",
                        }
                    end
                    return nil
                end,
                GetProductionSkillId = function(descriptor)
                    return descriptor and descriptor.productionSkillId
                end,
                GetProductionSkillLabel = function(skillId)
                    return tostring(skillId)
                end,
            },
            WorkshopCatalogRebuild = {},
        }

        local Helpers = T.load("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopCatalog_Rebuild_Helpers.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopCatalog_Rebuild_Rows.lua")
        local Internal = Helpers.Internal

        local function station(id, label)
            return {
                id = id, facilityId = id, role = "work.craft",
                labelKey = label or id,
            }
        end

        local function recipe(id, skillId, requiredStation)
            return {
                id = id, status = "AVAILABLE", requiredStation = requiredStation,
                descriptor = {
                    displayName = id, productionSkillId = skillId, inputs = {},
                    outputs = { { itemTypes = { "Base." .. id } } },
                },
            }
        end

        local function list()
            return {
                items = {},
                clear = function(self) self.items = {} end,
                addItem = function(self, key, item)
                    self.items[#self.items + 1] = { key = key, item = item }
                end,
            }
        end

        local function translation(_, fallback) return fallback end

        local carving = recipe("Carve Bat", "CARVING", nil)
        local forgeWorkshop = recipe("Forge Hinge", "BLACKSMITH", station("workshop",
            "CRAFTING STATION"))
        local forgeAdvanced = recipe("Forge Buckle", "BLACKSMITH", station("forge",
            "ADVANCED FORGE"))
        forgeAdvanced.descriptor.requiresSpecificWorkstation = true
        local recipes = { forgeAdvanced, carving, forgeWorkshop }

        T.falsy(Internal.StationGroupingRequired({ carving }, "CRAFT", "CARVING"),
            "single default station must not create a nested station group")
        T.truthy(Internal.StationGroupingRequired(recipes, "CRAFT", "BLACKSMITH"),
            "multiple stations must retain station grouping")

        local window = {
            tab = "workshop", workshopQuantities = {},
            workshopCollapsedGroups = {}, workshopRecipeList = list(),
        }
        Internal.RebuildCraftRows(window, recipes, translation, function() return true end)

        local rows = window.workshopRecipeList.items
        T.equal(#rows, 7, "runtime-shaped catalog produced expected row count")
        T.equal(rows[1].item.skillHeader, true, "carving skill header emitted")
        T.equal(rows[2].item.rowKind, "recipe",
            "single-station carving rows sit directly under the skill")
        T.falsy(rows[2].item.stationHeader,
            "single-station carving row is not a station header")
        T.equal(rows[3].item.skillHeader, true, "blacksmith skill header emitted")
        T.equal(rows[4].item.stationHeader, true,
            "blacksmith keeps its first meaningful station group")
        T.equal(rows[5].item.rowKind, "recipe", "first blacksmith recipe emitted")
        T.equal(rows[6].item.stationHeader, true,
            "blacksmith keeps its second meaningful station group")
        T.equal(rows[7].item.rowKind, "recipe", "second blacksmith recipe emitted")

        local missingWindow = {
            tab = "workshop", workshopQuantities = {},
            workshopCollapsedGroups = {}, workshopRecipeList = list(),
        }
        Internal.RebuildCraftRows(missingWindow, recipes, translation,
            function(stationValue)
                return stationValue and stationValue.id ~= "forge"
            end)
        local missingRows = missingWindow.workshopRecipeList.items
        local missingHeader = missingRows[4].item
        local missingRecipe = missingRows[5].item
        T.truthy(missingHeader.stationHeader
            and string.find(missingHeader.name, "MISSING STATION", 1, true),
            "missing station status was not promoted to its nested header")
        T.truthy(missingHeader.catalogControls
            and missingHeader.catalogControls.action
            and missingHeader.catalogControls.action[1].title == "BUILD STATION",
            "missing station header did not expose one build action")
        T.equal(missingRecipe.catalogCells.action, "",
            "missing station action was repeated on every recipe row")
        T.falsy(missingRecipe.catalogControls.action,
            "missing station recipe still created a duplicate action button")

        local singleMissingWindow = {
            tab = "workshop", workshopQuantities = {},
            workshopCollapsedGroups = {}, workshopRecipeList = list(),
        }
        Internal.RebuildCraftRows(singleMissingWindow, { forgeAdvanced }, translation,
            function() return false end)
        local singleMissingRows = singleMissingWindow.workshopRecipeList.items
        T.equal(#singleMissingRows, 3,
            "a single missing station must still get an actionable nested header")
        T.truthy(singleMissingRows[2].item.stationHeader
            and singleMissingRows[2].item.stationMissing,
            "single missing station header was omitted")
    end)

    T.test("workshop_group_state", function()
        -- uses shared kernel T
        local State = T.load("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopGroupState.lua")
        local catalogSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopCatalog.lua")
        local searchSource = T.read("PsychopatzCore", "client",
            "PsychopatzCore/UI/Components/PsychopatzTextEntry.lua")

        T.contains(catalogSource, "CreateSearchEntry",
            "workshop must use the shared search entry")
        T.contains(catalogSource, "workshopCollapseAll",
            "workshop must expose a collapse-all control")
        T.contains(catalogSource, "workshopExpandAll",
            "workshop must expose an expand-all control")
        T.contains(searchSource, "Search_Icon_On.png",
            "shared search entry must use the vanilla search icon")
        T.contains(searchSource, "CreateSearchEntry",
            "core must expose a reusable search entry")

        local groups = {
            ["skill:CRAFT:|:BLACKSMITH"] = true,
            ["station:CRAFT:forge|advanced%"] = true,
            ["expanded-group"] = false,
        }
        local encoded = State.Encode(groups)
        T.equal(encoded,
            "skill:CRAFT:%7C:BLACKSMITH|station:CRAFT:forge%7Cadvanced%25",
            "collapsed group serialization must be deterministic and escaped")
        local decoded = State.Decode(encoded)
        T.truthy(decoded["skill:CRAFT:|:BLACKSMITH"],
            "escaped group separator was not restored")
        T.truthy(decoded["station:CRAFT:forge|advanced%"],
            "escaped group key was not restored")
        T.falsy(decoded["expanded-group"],
            "expanded groups must not be persisted")

        local store = { loaded = false, values = { workshopCollapsedGroups = encoded } }
        function store:Load() self.loaded = true end
        function store:Get(key, fallback) return self.values[key] or fallback end
        function store:Set(key, value) self.values[key] = value end
        local loaded = State.Load(store)
        T.truthy(store.loaded and loaded["station:CRAFT:forge|advanced%"],
            "stored collapse state did not load through the settings store")
        State.Save(store, { ["skill:CRAFT:BLACKSMITH"] = true })
        T.equal(store.values.workshopCollapsedGroups, "skill:CRAFT:BLACKSMITH",
            "stored collapse state did not save through the settings store")
    end)

    T.test("workstation_approach", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        PNC = {}

        local Targets = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_InteractionTargetResolver.lua")

        local component = {
            id = "research:table",
            kind = "anchor",
            role = "work.research",
            targetResolver = "workstationEdge",
            revision = 1,
            x = 10, y = 10, z = 0,
            occupiedRegion = { levels = {
                [0] = { rows = { [10] = { 10, 11 } } },
            } },
        }
        local targets = Targets.Resolve(component, { abstract = true })
        T.truthy(#targets > 0, "workstation edge resolver creates approach targets")
        for _, target in ipairs(targets) do
            T.truthy(target.interactionTarget,
                "workstation edge target identifies the physical interaction tile")
            T.truthy(target.approachKey,
                "workstation edge target has a stable collision key")
            T.falsy(math.floor(target.x) == 10 and math.floor(target.y) == 10,
                "workstation edge targets stay outside the occupied table tiles")
        end
        T.truthy(targets[1].interactionX == 10.5
            or targets[1].interactionX == 11.5,
            "workstation edge target retains the table tile it borders")

        local exact = Targets.Resolve({
            id = "legacy:anchor", kind = "anchor", x = 20, y = 20, z = 0,
            revision = 1,
        }, { abstract = true })
        T.equal(exact[1].x, 20,
            "workstation approach remains opt-in for other workstations")
        T.equal(exact[1].y, 20,
            "non-opted-in workstations retain the legacy exact target")
    end)

    T.test("workstation_build_metadata", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
        })

        local function derive(self)
            local child = {}; child.__index = child
            setmetatable(child, { __index = self })
            return child
        end

        ISPanel = { derive = derive }
        PsychopatzWindow = { derive = derive }
        PsychopatzCore = {
            UI = {
                Theme = { colors = {} },
                Layout = {},
            },
        }
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end

        getText = function(key)
            return key == "UI_PNC_Facility_ResearchTable" and "RESEARCH TABLE"
                or key
        end
        getItemNameFromFullType = function(fullType)
            return ({ ["Base.IronBar"] = "Iron Bar" })[fullType] or fullType
        end
        getTexture = function(path) return path end

        PNC = {
            WorkDefinitions = {
                CRAFTING_SKILL_ORDER = { "Blacksmithing", "Cooking" },
                GetStationSkillProfile = function(id)
                    return id == "forge" and { "Blacksmithing" } or {}
                end,
                GetProductionSkillLabel = function(id) return id end,
            },
            BuildRecipeCatalog = {
                Get = function(objectInfoName)
                    if objectInfoName == "Base.Forge" then
                        return {
                            objectInfoName = "Base.Forge",
                            recipeKey = "Base.Forge",
                            displayName = "Forge",
                            category = "Blacksmithing",
                            iconName = "forge_sprite",
                            iconTexture = "native_forge_texture",
                            requirements = {
                                { itemTypes = { "Base.IronBar" }, amount = 3 },
                            },
                        }
                    end
                    if objectInfoName == "Base.Log_Table" then
                        return {
                            objectInfoName = "Base.Log_Table",
                            recipeKey = "Base.Log_Table",
                            displayName = "Log Table",
                            category = "Carpentry",
                            iconName = "log_table_sprite",
                            iconTexture = "native_log_table_texture",
                            requirements = {
                                { itemTypes = { "Base.Log" }, amount = 1 },
                            },
                        }
                    end
                    return nil
                end,
            },
            FacilityDefinitions = { ByID = {
                stockpile = true, primitive_forge = true, forge = true,
                research_facility = true,
            } },
        }

        function PNC.FacilityDefinitions.Get(id)
            if id == "stockpile" then
                return { id = id, category = "housing", displayNameKey = id,
                    descriptionKey = id, buildCosts = {
                        { fullType = "Base.Money", amount = 1 },
                    } }
            end
            if id == "primitive_forge" then
                return { id = id, category = "Blacksmithing", displayNameKey = id,
                    descriptionKey = id, directWorkstation = true,
                    stationId = id, entityScript = "Base.Primitive_Forge",
                        buildRecipeObjectInfoName = "Base.Forge", requiredTechnology = nil }
            end
            if id == "research_facility" then
                return { id = id, category = "technology", displayNameKey = id,
                    buildDisplayNameKey = "UI_PNC_Facility_ResearchTable",
                    descriptionKey = id, directWorkstation = true,
                    stationId = "research_facility", entityScript = "Base.Log_Table",
                    buildRecipeObjectInfoName = "Base.Log_Table",
                    requiredTechnology = nil }
            end
            return { id = id, category = "Blacksmithing", displayNameKey = id,
                descriptionKey = id, directWorkstation = true, stationId = "forge",
                entityScript = "Base.Forge", buildRecipeObjectInfoName = "Base.Forge",
                requiredTechnology = "facility:workshop" }
        end

        function PNC.FacilityDefinitions.GetLevel(_id, _level)
            return { requiredHQLevel = 1 }
        end

        local BuildUI = T.load("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_FacilityBuildProvider.lua")
        local options = BuildUI.BuildOptions({ hqLevel = 1, facilities = {
            { definitionId = "stockpile", constructionState = "BUILT" },
        } }, {
            rows = {
                { fullType = "Base.IronBar", quantity = 3 },
                { fullType = "Base.Log", quantity = 1 },
                { fullType = "Base.Money", quantity = 1 },
            },
        })

        local primitive, proper, research
        for _, option in ipairs(options) do
            if option.id == "primitive_forge" then primitive = option end
            if option.id == "forge" then proper = option end
            if option.id == "research_facility" then research = option end
        end
        T.truthy(primitive, "primitive workstation is present")
        T.equal(primitive.name, "Forge", "native build name replaces facility id")
        T.equal(primitive.category, "Blacksmithing",
            "native production category is used")
        T.equal(primitive.texture, "native_forge_texture",
            "native build texture is used before the sprite-name fallback")
        T.equal(primitive.costText, "3 Iron Bar (3 total)",
            "native material cost is shown")
        T.truthy(primitive.enabled, "primitive workstation is not research gated")
        T.falsy(proper.enabled, "proper workstation remains research gated")
        T.contains(proper.status, "RESEARCH REQUIRED",
            "proper workstation exposes research gating")
        T.contains(proper.status, "Workshop",
            "gated workstation names the research that unlocks it")
        T.truthy(research, "research Log Table workstation is present")
        T.equal(research.name, "RESEARCH TABLE",
            "research facility uses its build-specific Research Table name")
        T.equal(research.texture, "native_log_table_texture",
            "research facility uses the native Log Table icon")
        T.equal(research.costText, "1 Base.Log (1 total)",
            "research facility uses the native Log Table materials")
        T.truthy(research.enabled,
            "research Log Table workstation is not technology gated")
    end)

    T.test("workstation_builder_launch", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local placement
        local selectorOpened = false
        package.preload[
            "PNC/UI/Shared/PNC_ColonyUIShared"
        ] = function() return { SettlementReason = function(reason) return reason end } end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return { bounds = function() return nil end,
                containsPoint = function() return true end }
        end
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"
        ] = function()
            return {
                OpenSelector = function() selectorOpened = true end,
                BaseRegion = function() return {} end,
                EmptyRegion = function() return {} end,
                UsedGuideLayers = function() return {} end,
                Tr = function(_, fallback) return fallback end,
            }
        end
        package.preload[
            "PNC/UI/Base/PNC_BaseBuildingPlacement"
        ] = function()
            return {
                Begin = function(_, recipe)
                    placement = recipe
                    return true
                end,
            }
        end

        PNC = {
            Farming = {},
            BuildRecipeCatalog = {
                Get = function(name)
                    return { recipeKey = name, objectInfoName = name }
                end,
            },
            FacilityDefinitions = {
                Get = function(id)
                    if id ~= "forge" then return nil end
                    return { directWorkstation = true,
                        buildRecipeObjectInfoName = "Base.Forge",
                        entityScript = "Base.Forge" }
                end,
            },
        }

        local Facility = T.load("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FacilityActions.lua")
        local window = { snapshot = {
            settlement = { id = "base:1", revision = 7 },
        } }

        T.truthy(Facility.BeginBuild(window, "forge"),
            "direct workstation build enters placement")
        T.falsy(selectorOpened, "direct workstation bypasses room selector")
        T.equal(placement.objectInfoName, "Base.Forge",
            "native object identity reaches builder")
        T.equal(placement.facilityDefinitionId, "forge",
            "builder order retains facility identity")
        T.equal(placement.facilityBaseId, "base:1",
            "builder order retains base identity")
        T.equal(placement.facilityExpectedRevision, 7,
            "builder order retains revision guard")
    end)

    T.test("workstation_work", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}; for key, entry in pairs(value) do output[key] = deepCopy(entry) end
            return output
        end

        local clock = 1000
        PNC = { Core = { Now = function() return clock end, DeepCopy = deepCopy },
            Skills = { GetLevel = function(record, skillId)
                return record.skills and record.skills[skillId] or 0
            end },
            Registry = { Data = {}, GetLiveZombie = function() return nil end },
            OrderSystem = { SetOrder = function(record, order) record.orderSpec = order end },
        }
        function PNC.Registry.Get(id) return PNC.Registry.Data[tostring(id)] end
        function PNC.Registry.ForEach(callback)
            for _, record in pairs(PNC.Registry.Data) do callback(record) end
        end

        local occupied = {}
        local stations = {
            ["work.research"] = { "research:1" },
            ["work.craft"] = { "workshop:1:craft" },
        }
        PNC.FacilityService = { AcquireActivity = function(_, npcId, capability)
            for _, stationId in ipairs(stations[capability] or {}) do
                if not occupied[stationId] then
                    local reservationId = "facility:" .. stationId
                    occupied[stationId] = reservationId
                    return { ok = true, componentId = stationId,
                        facilityId = string.match(stationId, "^([^:]+:[^:]+)") or stationId,
                        reservationId = reservationId, abstract = true,
                        target = { x = 10, y = 10, z = 0 } }
                end
            end
            return { ok = false, reason = "NO_ACTIVITY_CAPACITY" }
        end }
        PNC.FacilityReservations = { Release = function(id)
            for stationId, reservationId in pairs(occupied) do
                if reservationId == id then occupied[stationId] = nil end
            end
            return true
        end }

        local workers = {
            { id = "researcher", alive = true,
                affiliation = { factionID = "f1", communityID = "c1" },
                skills = { Carpentry = 4 }, runtime = {} },
            { id = "crafter1", alive = true,
                affiliation = { factionID = "f1", communityID = "c1" },
                skills = { Carpentry = 5 }, runtime = {} },
            { id = "crafter2", alive = true,
                affiliation = { factionID = "f1", communityID = "c1" },
                skills = { Carpentry = 5 }, runtime = {} },
            { id = "crafter3", alive = true,
                affiliation = { factionID = "f1", communityID = "c1" },
                skills = { Carpentry = 5 }, runtime = {} },
            { id = "unskilled", alive = true,
                affiliation = { factionID = "f1", communityID = "c1" },
                skills = { Carpentry = 1 }, runtime = {} },
        }
        for _, worker in ipairs(workers) do PNC.Registry.Data[worker.id] = worker end

        local Definitions = require "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions"
        local Repository = require "PNC/Production/PNC_WorkRepository"
        Repository.Import(nil)
        local Work = require "PNC/Production/PNC_WorkService"
        Work.ClaimsByStation, Work.ClaimsByWorker = {}, {}
        Work.RegisterCompletion("CRAFT", function() return true end)
        Work.RegisterCompletion("DISASSEMBLE", function() return true end)
        Work.RegisterCompletion("RESEARCH", function() return true end)
        Work.RegisterTargetProvider("LUMBER", function(order, worker)
            return { ok = true, componentId = "lumber:" .. tostring(worker.id),
                targetKind = "lumber_zone", target = { x = 20, y = 20, z = 0 } }
        end)
        Work.RegisterCompletion("LUMBER", function() return true end)

        -- Project Zomboid's Kahlua runtime does not expose Lua's global next().
        -- Keep this absent so worker selection cannot regress to calling it directly.
        _G.next = nil

        local function queue(operation, requiredWork, skill)
            return Work.Commands.Queue({ operation = operation, colonyId = "c1",
                factionId = "f1", baseId = "b1", requiredWork = requiredWork or 10,
                requiredSkills = {{ skillId = "Carpentry", level = skill or 2 }} })
        end

        local craft1 = queue("CRAFT")
        T.truthy(Work.Commands.Assign(craft1.id, "crafter1"), "first craft claim")
        T.equal(Work.Queries.Get(craft1.id).stationId, "workshop:1:craft", "craft station")

        local craft2 = queue("CRAFT")
        local ok, reason = Work.Commands.Assign(craft2.id, "crafter2")
        T.equal(ok, false, "second same-workshop craft rejected")
        T.equal(reason, "NO_ACTIVITY_CAPACITY", "same craft blocker")

        local disassembly = queue("DISASSEMBLE")
        ok, reason = Work.Commands.Assign(disassembly.id, "crafter2")
        T.equal(ok, false, "salvage shares the crafting station")
        T.equal(reason, "NO_ACTIVITY_CAPACITY", "shared station blocker")

        stations["work.craft"][2] = "workshop:2:craft"
        T.truthy(Work.Commands.Assign(craft2.id, "crafter3"), "second workshop craft")
        T.equal(Work.Queries.Get(craft2.id).stationId, "workshop:2:craft",
            "second workshop station")

        local research1 = queue("RESEARCH")
        T.truthy(Work.Commands.Assign(research1.id, "researcher"), "research claim")
        local research2 = queue("RESEARCH")
        ok = Work.Commands.Assign(research2.id, "unskilled")
        T.equal(ok, false, "research capacity or eligibility blocks second")

        local gated = queue("CRAFT", 10, 5)
        ok, reason = Work.Commands.Assign(gated.id, "unskilled")
        T.equal(ok, false, "skill gate")
        T.equal(reason, "SKILL_TOO_LOW", "skill blocker")

        clock = clock + 5000
        T.truthy(Work.Commands.AddElapsed(craft1.id, "crafter1", 5),
            "abstract work progress")
        T.truthy(Work.Queries.Get(craft1.id).progress > 5,
            "skill scaled rate")
        clock = clock + 5000
        T.truthy(Work.Commands.AddElapsed(craft1.id, "crafter1", 5),
            "abstract completion")
        T.equal(Work.Queries.Get(craft1.id).status, Definitions.STATUS.COMPLETED,
            "completed once")
        T.equal(Work.ClaimsByStation["workshop:1:craft"], nil,
            "completion releases station")

        local pinnedLumber = Work.Commands.Queue({ operation = "LUMBER",
            colonyId = "c1", factionId = "f1", requiredWorkerId = "crafter1",
            requiredWork = 1, payload = { lumberJobId = "legacy-job" } })
        PNC.Registry.Data.crafter1.orderSpec = {
            kind = "lumber", lumberJobId = "legacy-job",
        }
        ok, reason = Work.Commands.Assign(pinnedLumber.id, "crafter2")
        T.equal(ok, false, "lumber order rejects a non-selected worker")
        T.equal(reason, "REQUIRED_WORKER_MISMATCH", "lumber worker pin blocker")
        T.truthy(Work.Commands.Assign(pinnedLumber.id, "crafter1"),
            "lumber order accepts the selected worker")
        T.equal(Work.Queries.Get(pinnedLumber.id).previousOrder, nil,
            "lumber claim ignores its legacy projection")
        T.truthy(Work.Commands.Cancel(pinnedLumber.id),
            "lumber worker pin releases cleanly")
        T.equal(PNC.Registry.Data.crafter1.orderSpec, nil,
            "bridge does not restore a stale lumber projection")

        T.truthy(Work.Commands.Assign(disassembly.id, "crafter1"),
            "salvage can use the released crafting station")
        T.equal(Work.Queries.Get(disassembly.id).stationId,
            "workshop:1:craft", "salvage uses the shared crafting station")
        T.truthy(Work.Commands.Cancel(disassembly.id), "cancel")
        T.equal(occupied["workshop:1:craft"], nil,
            "cancel releases shared facility reservation")

        local collected = false
        PNC.Registry.Data.liveCrafter = { id = "liveCrafter", alive = true,
            affiliation = { factionID = "f1", communityID = "c1" },
            x = 2, y = 3, z = 0,
            skills = { Carpentry = 5 }, runtime = {} }
        PNC.Registry.GetLiveZombie = function(id)
            return id == "liveCrafter" and {} or nil
        end
        PNC.StockpileAccessService = { FindNearest = function()
            return { id = "stockpile:1", x = 4, y = 5, z = 0 }
        end }
        Work.RegisterCollection("CRAFT", function(order, worker)
            collected = order ~= nil and worker.id == "liveCrafter"
            order.payload.inputsStaged = true
            return true
        end)
        local liveCraft = queue("CRAFT")
        liveCraft = Work.Queries.Get(liveCraft.id)
        liveCraft.payload = { reservationId = "materials:1" }
        PNC.WorkRepository.Put(liveCraft)
        T.truthy(Work.Commands.Assign(liveCraft.id, "liveCrafter"),
            "live craft assignment")
        T.equal(Work.Queries.Get(liveCraft.id).status,
            Definitions.STATUS.TRAVEL_TO_STOCKPILE, "stockpile leg starts first")
        T.equal(PNC.Registry.Data.liveCrafter.orderSpec.phase, "COLLECT_INPUTS",
            "live worker targets stockpile")
        T.truthy(Work.Commands.CollectInputs(liveCraft.id, "liveCrafter"),
            "stockpile collection")
        T.equal(collected, true, "collection handler invoked")
        T.equal(PNC.Registry.Data.liveCrafter.orderSpec.phase, "WORK_AT_STATION",
            "worker continues to station after collection")

        T.truthy(Work.Commands.Cancel(liveCraft.id), "clear legacy live craft")
        local standardizedCollected = false
        PNC.WorkInputService = {
            RequiresCollection = function(order)
                return order.payload and order.payload.input
                    and order.payload.input.staged ~= true
            end,
            Collect = function(order, worker)
                standardizedCollected = worker.id == "liveCrafter"
                order.payload.input.staged = true
                return true
            end,
            Cancel = function() return true end,
        }
        local standardCraft = T.truthy(Work.Commands.Queue({ operation = "CRAFT",
            colonyId = "c1", factionId = "f1", baseId = "b1", requiredWork = 10,
            requiredSkills = {{ skillId = "Carpentry", level = 2 }},
            payload = { input = { reservationId = "materials:2" } } }))
        T.truthy(Work.Commands.Assign(standardCraft.id, "liveCrafter"),
            "standard input craft assignment")
        T.equal(Work.Queries.Get(standardCraft.id).status,
            Definitions.STATUS.TRAVEL_TO_STOCKPILE,
            "standard input contract starts at stockpile")
        T.truthy(Work.Commands.CollectInputs(standardCraft.id, "liveCrafter"),
            "standard input collection")
        T.equal(standardizedCollected, true,
            "standard input service takes precedence over legacy handler")
        T.equal(PNC.Registry.Data.liveCrafter.orderSpec.phase, "WORK_AT_STATION",
            "standard input flow continues to workstation")
    end)

    T.test("zombie_reaction_release", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Combat/PNC_Combat_ZombieReaction.lua"

        local now = 1000
        local actionState = "hitreaction"
        local staggerBack = false
        local bumpDone = true
        local bumpType = ""
        local hitReaction = ""
        local delayTimer = 1
        local reportedEvents = {}
        local modData = {}

        PNC = {
            Core = {
                Now = function() return now end,
            },
        }

        local attacker = {
            getX = function() return 0 end,
            getY = function() return 0 end,
        }
        local target = {
            isDead = function() return false end,
            getModData = function() return modData end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getHealth = function() return 1 end,
            setHealth = function() end,
            getActionStateName = function() return actionState end,
            setAttackedBy = function() end,
            setHitForce = function() end,
            setHitReaction = function(_, value) hitReaction = value end,
            setStaggerBack = function(_, value) staggerBack = value end,
            setBumpDone = function(_, value) bumpDone = value end,
            setVariable = function() end,
            setBumpType = function(_, value) bumpType = value end,
            getBumpType = function() return bumpType end,
            setStateEventDelayTimer = function(_, value) delayTimer = value end,
            reportEvent = function(_, eventName)
                reportedEvents[#reportedEvents + 1] = eventName
            end,
        }

        T.load(FILE)

        -- 1. Valid vanilla hit reaction enters hitreaction cleanly without BumpType("stagger").
        T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
            attacker,
            target,
            {
                kind = "melee",
                hitReaction = "HeadLeft",
                stagger = false,
                settleMs = 520,
            }
        ))
        T.equal(hitReaction, "HeadLeft",
            "replicated melee hit did not apply valid vanilla HitReaction")
        T.equal(staggerBack, false,
            "replicated HitReaction should not also latch staggerBack")
        T.equal(bumpType, "",
            "replicated HitReaction must not override BumpType with stagger")
        T.equal(reportedEvents[#reportedEvents], "wasHit",
            "replicated HitReaction did not signal wasHit")
        T.truthy(modData.PNC_CombatReaction ~= nil,
            "replicated reaction did not register a release lease")
        T.truthy(PNC.CombatZombieReaction.Pump(target, 1050),
            "reaction ended before its minimum engine ownership window")

        actionState = "walktoward"
        T.truthy(not PNC.CombatZombieReaction.Pump(target, 1120),
            "reaction retained AI ownership after the engine returned to walking")
        T.truthy(not staggerBack and bumpDone and bumpType == "",
            "reaction release left zombie stagger/bump flags active")
        T.truthy(hitReaction == "" and delayTimer == 0,
            "reaction release left engine hit state inputs latched")
        T.truthy(modData.PNC_CombatReaction == nil,
            "reaction lease survived its engine-state exit")

        -- 2. Invalid "HitReaction" string is rejected and falls back cleanly to staggerback.
        now = 2000
        actionState = "staggerback"
        delayTimer = 1
        T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
            attacker,
            target,
            {
                kind = "melee",
                hitReaction = "HitReaction",
                stagger = true,
                settleMs = 200,
            }
        ))
        T.equal(hitReaction, "",
            "invalid HitReaction string must not be written to zombie")
        T.equal(staggerBack, true,
            "fallback stagger reaction did not latch staggerBack")
        T.equal(bumpType, "",
            "fallback stagger reaction must not override BumpType")
        T.truthy(PNC.CombatZombieReaction.Pump(target, 2201),
            "active stagger clip must not be aborted early at settleMs expiry")
        T.truthy(not PNC.CombatZombieReaction.Pump(target, 3601),
            "stuck reaction survived its hard watchdog timeout")
        T.truthy(not staggerBack and bumpDone and bumpType == "",
            "hard timeout did not restore zombie AI inputs")
        T.equal(delayTimer, 0,
            "hard timeout did not clear state event delay timer")

        -- 3. Genuine knockdown / falldown is not prematurely wiped by lease expiration.
        now = 3000
        actionState = "falldown"
        hitReaction = "HeadTop"
        delayTimer = 1
        T.truthy(PNC.CombatZombieReaction.ApplyReplicatedHit(
            attacker,
            target,
            {
                kind = "melee",
                hitReaction = "HeadTop",
                knockdown = true,
                settleMs = 200,
            }
        ))
        T.truthy(not PNC.CombatZombieReaction.Pump(target, 3201),
            "expired knockdown lease did not release PNC tracking")
        T.equal(hitReaction, "HeadTop",
            "genuine falldown should not have HitReaction prematurely cleared")
        T.equal(delayTimer, 1,
            "genuine falldown should not have state event delay timer wiped")
        T.equal(modData.PNC_CombatReaction, nil,
            "expired knockdown lease remained in modData")
    end)
end)

return T.finish("tasking_work.tasking_work_echo")
