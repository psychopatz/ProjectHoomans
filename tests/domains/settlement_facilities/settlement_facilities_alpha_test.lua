-- Consolidated ProjectHoomans domain test suite: settlement_facilities/settlement_facilities_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("settlement_facilities.settlement_facilities_alpha", function()
    T.test("anchor_only_facility_build_selector", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end

        package.preload[
            "PNC/UI/Shared/PNC_ColonyUIShared"
        ] = function()
            return { SettlementReason = function(reason) return reason end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return { containsRegion = function() return true end }
        end

        local openedOptions
        local request
        local placement
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"
        ] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                EmptyRegion = function() return { levels = {} } end,
                BaseRegion = function() return { levels = {} } end,
                FacilityRegion = function() return { levels = {} } end,
                UsedGuideLayers = function() return {} end,
                ValidateConnected = function() return true end,
                OpenSelector = function(_, options)
                    T.truthy(type(options) == "table",
                        "anchor-only facility passed nil selector options")
                    openedOptions = options
                    return true
                end,
                ApplyLocalResult = function() end,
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
            FacilityDefinitions = {
                Get = function(definitionId)
                    T.truthy(definitionId == "research_facility",
                        "unexpected facility definition")
                    return { directWorkstation = true,
                        buildRecipeObjectInfoName = "Base.Log_Table",
                        entityScript = "Base.Log_Table" }
                end,
            },
            BuildRecipeCatalog = {
                Get = function(name)
                    return { recipeKey = name, objectInfoName = name }
                end,
            },
            Client = {
                RequestCreateFacility = function(payload) request = payload end,
            },
        }

        local Facility = require(
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FacilityActions")
        local window = { snapshot = { settlement = { id = "base:1", revision = 4 } } }

        T.truthy(Facility.BeginBuild(window, "research_facility") == true,
            "research facility build did not open")
        T.falsy(openedOptions ~= nil, "research facility opened a room selector")
        T.equal(placement.objectInfoName, "Base.Log_Table",
            "research facility routes the native Log Table to placement")
    end)

    T.test("base_building_details_render", function()
        -- Regression guard for the Facilities tab render path.
        --
        -- A nil global inside DetailsPanel:render raised "Object tried to call nil in
        -- render" every frame, which aborted the UI draw and left the whole tab blank.
        -- A syntax check cannot catch that, so this test actually renders the panel.
        -- uses shared kernel T
        T.addPackagePaths()

        local drawn = {}
        local Option = { id = "research_table", name = "Research Table",
            description = "Construct the facility, then assign its research station.",
            status = "NEED MORE MATERIALS", enabled = false }

        local function panelClass()
            local class = {}
            function class:derive() return panelClass() end
            function class:new(x, y, width, height)
                local object = setmetatable({ x = x, y = y, width = width,
                    height = height, children = {} }, { __index = class })
                return object
            end
            function class:initialise() end
            function class:instantiate() end
            function class:addChild(child) self.children[#self.children + 1] = child end
            function class:setStencilRect() self.stencilled = true end
            function class:clearStencilRect() self.stencilled = false end
            function class:getWidth() return self.width end
            function class:getHeight() return self.height end
            function class:render() end
            function class:drawText(text, x, y)
                drawn[#drawn + 1] = { text = tostring(text), x = x, y = y }
            end
            function class:drawTextCentre(text, x, y)
                drawn[#drawn + 1] = { text = tostring(text), x = x, y = y }
            end
            return class
        end

        ISPanel = panelClass()
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload["PNC/UI/Shared/PNC_ColonyUIComponents"] = function()
            return {}
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingData"] = function()
            return { SelectedOption = function() return Option end }
        end
        package.preload[
            "PNC/UI/Shared/PNC_FacilityBuildProvider"
        ] = function()
            return { FacilityCard = panelClass() }
        end

        PsychopatzCore = {
            UI = {
                Theme = {
                    colors = {
                        textMuted = { r = 0.7, g = 0.7, b = 0.7, a = 1 },
                        text = { r = 1, g = 1, b = 1, a = 1 },
                        accent = { r = 0.2, g = 0.7, b = 0.8, a = 1 },
                    },
                    FontHeight = function() return 14 end,
                    TextWidth = function(_, value) return #tostring(value or "") * 7 end,
                },
                Layout = { Ellipsize = function(value) return tostring(value) end },
            },
        }
        PNC = { Translation = { GetKey = function(_, fallback) return fallback end } }
        UIFont = { Small = "Small", Medium = "Medium" }

        local Cards = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCards.lua")

        local window = { baseBuildingCategoryButtons = {}, baseBuildingCards = {},
            baseBuildCardOwner = { selectedId = nil }, snapshot = {},
            children = {} }
        function window:addChild(child) self.children[#self.children + 1] = child end
        Cards.Create(window)
        T.truthy(window.baseBuildingDetails ~= nil,
            "details strip is not created")
        local panel = window.baseBuildingDetails
        panel.width, panel.height = 900, 60
        panel.owner = window
        panel:render()
        T.equal(#drawn, 1, "details strip draws exactly one description body")
        T.contains(drawn[1].text, "Construct the facility",
            "details strip renders the selected facility description")
        T.falsy(panel.stencilled, "details strip releases its stencil after render")

        -- An empty selection must still render its guidance instead of erroring.
        Option = nil
        drawn = {}
        panel:render()
        T.equal(#drawn, 1, "empty details strip draws its empty-state hint")
    end)

    T.test("base_building_footer_layout", function()
        -- Footer buttons in the Facilities tab were fixed at 120/132px, so longer
        -- titles ("GIVE BUILDING MATERIALS", "SHOW QUEUE OVERLAY") were painted wider
        -- than their own button and bled over the neighbour. Buttons are now measured
        -- from their labels and wrapped onto extra rows when the window is narrow, and
        -- the right-aligned CANCEL can never overlap an action button.
        -- uses shared kernel T
        T.addPackagePaths()

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end

        local function control(title, visible)
            local value = { title = title, visible = visible ~= false }
            function value:getIsVisible() return self.visible end
            function value:setVisible(state) self.visible = state end
            function value:setHeader() end
            function value:setEnable() end
            return value
        end

        PsychopatzCore = {
            UI = {
                Theme = {
                    Font = function() return "Small" end,
                    TextWidth = function(_, text) return #tostring(text or "") * 7 end,
                },
                Layout = {
                    Pixels = function(value) return value end,
                    SetBounds = function(element, x, y, width, height)
                        element.bounds = { x = x, y = y, width = width, height = height }
                    end,
                    HorizontalSplit = function(rect, options)
                        local gap = options.gap or 0
                        local available = rect.width - gap
                        local first = math.floor(available
                            * (options.firstRatio or 0.4) + 0.5)
                        first = math.max(options.minFirst,
                            math.min(available - options.minSecond, first))
                        return {
                            gap = gap,
                            available = available,
                            first = { x = rect.x, width = first },
                            second = {
                                x = rect.x + first + gap,
                                width = available - first,
                            },
                            minimumFirst = options.minFirst,
                            maximumFirst = available - options.minSecond,
                        }
                    end,
                },
            },
        }

        local LayoutModel = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout.lua")

        local function buildWindow()
            local window = {
                uiScale = 1,
                baseBuildingCategoryButtons = {},
                baseBuildingSearch = control(""),
                baseBuildingPrevious = control(""),
                baseBuildingNext = control(""),
                baseBuildingBuildButton = control("BUILD"),
                baseBuildingDebugButton = control("GIVE BUILDING MATERIALS"),
                baseBuildingCancelPlacement = control("CANCEL PLACEMENT"),
                baseBuildingQueueOverlay = control("SHOW QUEUE OVERLAY"),
                baseBuildingCloseButton = control("CANCEL"),
                baseBuildingCards = {},
                baseBuildingDetails = control(""),
                baseBuildingMaterialPane = control(""),
                baseBuildingNativeQueuePane = control(""),
                baseBuildingPage = 1,
                baseBuildingPageCount = 1,
            }
            function window:layoutPane(pane, x, y, width, height)
                pane.bounds = { x = x, y = y, width = width, height = height }
            end
            return window
        end

        local content = { x = 10, y = 20, width = 1100, height = 700 }
        local window = buildWindow()
        LayoutModel.Apply(window, content)

        local debug = window.baseBuildingDebugButton.bounds
        local build = window.baseBuildingBuildButton.bounds
        local cancel = window.baseBuildingCloseButton.bounds
        T.truthy(debug and build and cancel, "footer buttons were laid out")

        -- The label must fit inside its own button (no bleed into the neighbour).
        local function labelWidth(text) return #text * 7 end
        T.truthy(debug.width >= labelWidth("GIVE BUILDING MATERIALS"),
            "long footer label fits its button")
        T.truthy(window.baseBuildingQueueOverlay.bounds.width
                >= labelWidth("SHOW QUEUE OVERLAY"),
            "queue overlay label fits its button")

        -- Width follows the label, so the shorter action is the narrower button.
        T.truthy(build.width < debug.width,
            "button width follows the measured label")

        -- Nothing overlaps the right-aligned CANCEL on the same row.
        local controls = { build, debug,
            window.baseBuildingCancelPlacement.bounds,
            window.baseBuildingQueueOverlay.bounds }
        for _, bounds in ipairs(controls) do
            if math.abs(bounds.y - cancel.y) < 1 then
                T.truthy(bounds.x + bounds.width <= cancel.x,
                    "action button overlaps CANCEL")
            end
        end

        -- A narrow window wraps instead of overlapping: rows stay inside the content.
        local narrow = buildWindow()
        LayoutModel.Apply(narrow, { x = 10, y = 20, width = 560, height = 520 })
        local rows = {}
        for _, element in ipairs({ narrow.baseBuildingBuildButton,
            narrow.baseBuildingDebugButton, narrow.baseBuildingCancelPlacement,
            narrow.baseBuildingQueueOverlay, narrow.baseBuildingCloseButton }) do
            T.truthy(element.bounds, "narrow layout placed every footer button")
            T.truthy(element.bounds.x >= 10, "footer button left inside the content")
            T.truthy(element.bounds.x + element.bounds.width <= 570,
                "footer button stays inside the content width")
            rows[tostring(element.bounds.y)] = true
        end
        local rowCount = 0
        for _ in pairs(rows) do rowCount = rowCount + 1 end
        T.truthy(rowCount >= 1, "narrow layout produced footer rows")
    end)

    T.test("base_building_material_source", function()
        -- The Facilities tab prices every requirement against the stockpile. It used to
        -- read the Base window's own snapshot, which carries no stockpile rows, so a
        -- full stockpile still showed "0 in stock" and BUILD stayed disabled.
        -- uses shared kernel T
        T.addPackagePaths()

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return {
                Probe = function(fullType)
                    return { name = tostring(fullType), texture = nil }
                end,
            }
        end

        -- Player inventory: two stacks of 10 and 2 units for the same type.
        local playerItems = {}
        local function itemsFor(fullType)
            local list = playerItems[fullType] or {}
            return {
                size = function() return #list end,
                get = function(_, index) return list[index + 1] end,
            }
        end
        getSpecificPlayer = function()
            return {
                getInventory = function()
                    return { getItemsFromType = function(_, fullType)
                        return itemsFor(fullType)
                    end }
                end,
            }
        end

        PNC = {
            FacilityDefinitions = {
                Get = function(id)
                    if id == "stockpile" then return { bootstrapFromPlayer = true } end
                    return { buildCosts = {} }
                end,
            },
            Network = { ClientState = {} },
        }

        local Data = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingData.lua")

        local option = {
            id = "research_table",
            buildMaterials = {
                { fullType = "Base.TreeBranch", amount = 4 },
                { itemTypes = { "Base.Axe", "Base.CrudeAxe" }, amount = 1 },
            },
        }

        -- 1. Real stockpile rows in the base snapshot, split across two stacks.
        local window = { snapshot = { storage = { rows = {
            { fullType = "Base.TreeBranch", quantity = 2 },
            { fullType = "Base.TreeBranch", quantity = 2 },
            { fullType = "Base.Axe", quantity = 1 },
        } } } }
        local rows = Data.MaterialRows(window, option)
        T.equal(#rows, 2, "one row per requirement")
        T.equal(rows[1].available, 4, "stacked rows are summed, not maxed")
        T.truthy(rows[1].ready, "requirement met by the stockpile is ready")
        T.equal(rows[2].available, 1,
            "alternative item types are counted across the group")
        T.truthy(rows[2].ready, "alternative type satisfies the requirement")
        T.truthy(rows[1].source == "STOCKPILE",
            "non-bootstrap facilities draw from the stockpile")

        -- 2. No rows in the base snapshot: fall back to the management projection
        --    instead of pricing everything at zero.
        PNC.Network.ClientState.colonyManagement = { storage = { rows = {
            { fullType = "Base.TreeBranch", quantity = 9 },
            { fullType = "Base.Axe", quantity = 3 },
        } } }
        window = { snapshot = {} }
        rows = Data.MaterialRows(window, option)
        T.equal(rows[1].available, 9, "management snapshot is used as a fallback")
        T.truthy(rows[1].ready, "fallback stock still satisfies the requirement")

        -- 3. Neither projection carries rows: report honestly as unavailable.
        PNC.Network.ClientState.colonyManagement = nil
        rows = Data.MaterialRows({ snapshot = {} }, option)
        T.equal(rows[1].available, 0, "missing stock reports zero available")
        T.falsy(rows[1].ready, "missing stock is not ready")

        -- 4. Bootstrap facilities are paid from the player, by unit not by stack.
        playerItems = { ["Base.Plank"] = {
            { getCount = function() return 6 end },
            { getCount = function() return 4 end },
        } }
        local bootstrap = {
            id = "stockpile",
            buildMaterials = { { fullType = "Base.Plank", amount = 10 } },
        }
        rows = Data.MaterialRows({ snapshot = {} }, bootstrap)
        T.equal(rows[1].available, 10, "player units are summed across stacks")
        T.truthy(rows[1].ready, "player stock satisfies the bootstrap cost")
        T.truthy(rows[1].source == "PLAYER",
            "bootstrap facilities are paid from the player")

        -- 5. Data.Stockpile prefers live base rows and falls back cleanly.
        PNC.Network.ClientState.colonyManagement = { storage = { rows = {} } }
        local stocked = { rows = { { fullType = "Base.Plank", quantity = 1 } } }
        T.equal(Data.Stockpile({ snapshot = { storage = stocked } }).rows[1].quantity,
            1, "base rows win when present")

        -- 6. The Base window's own snapshot must carry the stockpile projection, or the
        --    client has nothing to price requirements against.
        local snapshots = T.read("ProjectHoomans", "server",
            "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Snapshots.lua")
        T.contains(snapshots, "storage = storage",
            "base snapshot does not ship the stockpile projection")
        T.contains(snapshots, "includeRows = true",
            "base snapshot ships the stockpile without its rows")
    end)

    T.test("base_building_research_source", function()
        -- The Facilities build gate reads the learned technology list from the Base
        -- window's own projection. That projection never carried `research`, so a
        -- technology the colony had already learned still reported RESEARCH REQUIRED
        -- forever. The base snapshot now ships the learned ids; the client also falls
        -- back to the cached management projection.
        -- uses shared kernel T
        T.addPackagePaths()

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return { Probe = function(fullType) return { name = tostring(fullType) } end }
        end

        getSpecificPlayer = function() return nil end

        PNC = {
            FacilityDefinitions = { Get = function() return {} end },
            Network = { ClientState = {} },
        }

        local Data = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingData.lua")

        -- 1. Base projection carries the learned set.
        local learned = { "facility:workshop", "hq:2" }
        local research = Data.Research({ snapshot = {} }, {
            research = { learnedTechnologyIds = learned, knowledgeRevision = 4 },
        })
        T.truthy(research ~= nil, "base research projection is used")
        T.equal(research.learnedTechnologyIds[1], "facility:workshop",
            "learned technologies travel with the base snapshot")

        -- 2. No base research yet: fall back to the management projection, whose set is
        --    kept current by the colony knowledge delta.
        PNC.Network.ClientState.colonyManagement = {
            research = { learnedTechnologyIds = { "facility:workshop" } },
        }
        research = Data.Research({ snapshot = {} }, {})
        T.truthy(research ~= nil, "management research is used as a fallback")
        T.equal(research.learnedTechnologyIds[1], "facility:workshop",
            "fallback carries the learned technologies")

        -- 3. Neither projection: report nothing learned rather than inventing a set.
        PNC.Network.ClientState.colonyManagement = nil
        research = Data.Research({ snapshot = {} }, {})
        T.falsy(research ~= nil, "missing projections resolve to no research")

        -- 4. A base projection with an empty learned list must still win over a stale
        --    management cache (empty is a valid answer).
        research = Data.Research({ snapshot = {} },
            { research = { learnedTechnologyIds = {} } })
        T.truthy(research ~= nil, "empty learned list is a valid base answer")
        T.equal(#research.learnedTechnologyIds, 0,
            "empty learned list is preserved")

        -- 5. The server projection actually ships it.
        local snapshots = T.read("ProjectHoomans", "server",
            "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Snapshots.lua")
        T.contains(snapshots, "learnedTechnologyIds",
            "base snapshot does not ship learned technologies")
        T.contains(snapshots, "ResearchRepository.Get(colony.id, false)",
            "base snapshot walks the heavy research projection instead of the state")
        local view = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingView.lua")
        T.contains(view, "Data.Research(window, snapshot)",
            "facilities tab does not resolve research knowledge")
    end)

    T.test("base_zone_rooms_and_bed_designations", function()
        -- Smoke test for unified Base Zone interior slot spreading, modular Room Zones
        -- (living_room, dining_room, and custom room variants), RimWorld-style sleepable
        -- object designations (communal / owned bedroom + mood boost / hospital), and
        -- BaseZoneActivityService resource acquisition.
        -- uses shared kernel T
        T.addPackagePaths()

        local function rect(x1, y1, x2, y2, z)
            local rows = {}
            for y = y1, y2 do rows[y] = { x1, x2 } end
            return { levels = { [z or 0] = { rows = rows } } }
        end

        local now = 10000
        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
                    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, item in pairs(v) do out[k] = PNC.Core.DeepCopy(item) end
                    return out
                end,
            },
            EventTypes = { BASE_ZONE_CHANGED = "PNC_BASE_ZONE_CHANGED" },
        }

        local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
        require "PsychopatzCore/World/PC_GridRegion"

        local RoomDefs = T.load("ProjectHoomans", "shared",
            "PNC/Core/Settlement/PNC_RoomZoneDefinitions.lua")
        local SlotAnalyzer = T.load("ProjectHoomans", "shared",
            "PNC/Core/Settlement/PNC_InteriorSlotAnalyzer.lua")

        -- 1. InteriorSlotAnalyzer spreads colonists away from edges
        local baseRegion = rect(10, 10, 20, 20, 0)
        local slots = SlotAnalyzer.AnalyzeRegion(baseRegion, { cacheKey = "base_zone:b1", revision = 1 })
        T.truthy(#slots >= 4, "base zone produces multiple ranked interior slots")
        T.truthy(slots[1].x > 10 and slots[1].x < 20 and slots[1].y > 10 and slots[1].y < 20,
            "top interior slot sits strictly inside the perimeter, not on the edge")

        local slotA = SlotAnalyzer.PickSlotForNPC(baseRegion, "npc-alpha", { cacheKey = "base_zone:b1", revision = 1 })
        local slotB = SlotAnalyzer.PickSlotForNPC(baseRegion, "npc-beta", { cacheKey = "base_zone:b1", revision = 1 })
        T.truthy(slotA and slotB, "each colonist receives a valid interior slot")
        T.truthy(slotA.x ~= slotB.x or slotA.y ~= slotB.y,
            "distinct colonists spread to different interior slots")

        -- 2. Modular RoomZoneDefinitions + RoomZoneService
        T.truthy(RoomDefs.Get("living_room"), "living_room registered by default")
        T.truthy(RoomDefs.Get("dining_room"), "dining_room registered by default")
        RoomDefs.Register({
            id = "study_room",
            order = 16,
            titleFallback = "Study",
            capabilities = { "recreation" },
            detectorIds = { "seat" },
        })
        T.truthy(RoomDefs.Get("study_room"), "future room variant registers declaratively")

        local base = {
            id = "b1",
            colonyId = "col-1",
            factionId = "fac-1",
            baseZoneId = "base_zone_b1",
            roomZoneIds = {},
            objectDesignations = {},
            revision = 1,
        }
        Zones.register({
            schemaVersion = 1,
            id = base.baseZoneId,
            ownerType = "projecthoomans.base",
            ownerId = base.id,
            type = "base",
            subtype = "territory",
            geometry = baseRegion,
        })

        local records = {
            ["npc-1"] = { id = "npc-1", name = "Zack", alive = true, x = 15, y = 15, z = 0, moods = {} },
            ["npc-2"] = { id = "npc-2", name = "Heidi", alive = true, x = 15, y = 15, z = 0, moods = {} },
            ["npc-3"] = { id = "npc-3", name = "Bridgette", alive = true, x = 15, y = 15, z = 0,
                health = { bleeding = true, injurySeverity = 0.6 } },
        }
        local moodDeltas = {}
        PNC.Mood = {
            Adjust = function(rec, stat, delta)
                moodDeltas[rec.id] = moodDeltas[rec.id] or {}
                moodDeltas[rec.id][stat] = (moodDeltas[rec.id][stat] or 0) + delta
            end,
        }
        PNC.Registry = {
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function() return nil end,
        }
        PNC.SettlementRepository = {
            State = { bases = { b1 = base } },
            MarkDirty = function() end,
        }
        PNC.BaseValidationService = {
            CanUse = function() return true end,
        }
        PNC.BaseService = {
            Get = function(id) return id == "b1" and base or nil end,
        }

        local RoomSvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_RoomZoneService.lua")
        local DesigSvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_ObjectDesignationService.lua")
        local ActivitySvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_BaseZoneActivityService.lua")

        -- Room zone outside base is rejected
        local badRoom = RoomSvc.SetZone({}, {
            baseId = "b1", roomType = "living_room", region = rect(1, 1, 4, 4, 0),
        })
        T.equal(badRoom.ok, false, "room zone outside base is rejected")
        T.equal(badRoom.reason, "ROOM_OUTSIDE_BASE", "rejection reason is ROOM_OUTSIDE_BASE")

        -- Valid living_room and dining_room inside base
        local okLiving = RoomSvc.SetZone({}, {
            baseId = "b1", roomType = "living_room", region = rect(11, 11, 14, 14, 0),
        })
        T.equal(okLiving.ok, true, "living_room inside base succeeds")
        local okDining = RoomSvc.SetZone({}, {
            baseId = "b1", roomType = "dining_room", region = rect(16, 11, 19, 14, 0),
        })
        T.equal(okDining.ok, true, "dining_room inside base succeeds")

        -- 3. RimWorld-style sleepable object designations + mood boost
        local bedOwnedKey = "bed:24:24:0"
        local bedHospitalKey = "bed:26:24:0"
        local bedCommunalKey = "bed:28:24:0"

        T.equal(DesigSvc.GetRole(base, bedCommunalKey), "bedroom", "unset bed defaults to communal bedroom")
        T.equal(DesigSvc.GetOwner(base, bedCommunalKey), nil, "unset bed has no owner")

        local rOwn = DesigSvc.SetDesignation({}, {
            baseId = "b1", resourceKey = bedOwnedKey, role = "bedroom", ownerNpcId = "npc-1", x = 12, y = 12, z = 0,
        })
        T.equal(rOwn.ok, true, "assign bedroom owner succeeds")
        T.equal(DesigSvc.GetOwner(base, bedOwnedKey), "npc-1", "bed owned by npc-1")

        local rHosp = DesigSvc.SetDesignation({}, {
            baseId = "b1", resourceKey = bedHospitalKey, role = "hospital", x = 13, y = 12, z = 0,
        })
        T.equal(rHosp.ok, true, "assign hospital bed succeeds")
        T.equal(DesigSvc.IsHospitalBed(base, bedHospitalKey), true, "hospital bed flagged")

        local boosted = DesigSvc.ApplyOwnedBedMoodBoost(records["npc-1"], base, bedOwnedKey, true)
        T.equal(boosted, true, "owned bed applies mood boost to owner")
        T.truthy((moodDeltas["npc-1"].unhappiness or 0) < 0, "unhappiness decreases on owned bed")
        T.equal(DesigSvc.ApplyOwnedBedMoodBoost(records["npc-2"], base, bedOwnedKey, true), false,
            "non-owner does not receive owned bed mood boost")

        -- 4. Unified BaseZoneActivityService selection (Sleep, Living, Dining)
        local reservedKeys = {}
        local resSeq = 0
        PNC.FacilityReservations = {
            ByResource = reservedKeys,
            IsResourceAvailable = function(res)
                return not reservedKeys[res.resourceKey]
            end,
            ReserveResource = function(_, res, npcId)
                resSeq = resSeq + 1
                reservedKeys[res.resourceKey] = npcId
                return true, { id = "res-" .. tostring(resSeq) }
            end,
        }
        PNC.FacilityInteractionTargets = {
            ResolveResource = function(res)
                return { {
                    x = res.x, y = res.y, z = res.z or 0,
                    validSpot = true,
                    sleepSurface = res.sleepSurface,
                    sceneId = res.sleepSurface and "facility.sleep.bed" or "facility.living.sit",
                } }
            end,
        }
        PNC.FacilityResources = {
            GetRegionScan = function(cacheKey)
                if cacheKey == "room:b1:living_room" then
                    return { resources = {
                        { resourceKey = "seat:living:1", resourceKind = "seating_surface", x = 12.5, y = 12.5, z = 0 },
                    } }
                elseif cacheKey == "room:b1:dining_room" then
                    return { resources = {
                        { resourceKey = "seat:dining:plain", resourceKind = "seating_surface", x = 16.5, y = 12.5, z = 0 },
                        { resourceKey = "seat:dining:table", resourceKind = "seating_surface", x = 18.5, y = 12.5, z = 0, hasAdjacentTable = true },
                    } }
                end
                return { resources = {
                    { resourceKey = bedOwnedKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 12.5, y = 12.5, z = 0 },
                    { resourceKey = bedHospitalKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 13.5, y = 12.5, z = 0 },
                    { resourceKey = bedCommunalKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 14.5, y = 12.5, z = 0 },
                    { resourceKey = "seat:base:1", resourceKind = "seating_surface", x = 15.5, y = 15.5, z = 0 },
                } }
            end,
            IsValidSleepTarget = function() return true end,
        }

        -- Healthy owner gets their owned bed
        local sleepOwner = ActivitySvc.AcquireSleep(records["npc-1"], base, { abstract = true })
        T.truthy(sleepOwner and sleepOwner.ok, "owner acquires sleep")
        T.equal(sleepOwner.resourceKey, bedOwnedKey, "owner chooses their own designated bed")
        T.equal(sleepOwner.ownedBed, true, "ownedBed flag set")

        -- Healthy non-owner never steals owned bed or hospital bed; takes communal bed
        local sleepOther = ActivitySvc.AcquireSleep(records["npc-2"], base, { abstract = true })
        T.truthy(sleepOther and sleepOther.ok, "non-owner acquires sleep")
        T.equal(sleepOther.resourceKey, bedCommunalKey, "healthy non-owner gets communal bed, skips hospital/owned")

        -- Injured colonist gets hospital bed first
        local sleepInjured = ActivitySvc.AcquireSleep(records["npc-3"], base, { abstract = true })
        T.truthy(sleepInjured and sleepInjured.ok, "injured colonist acquires sleep")
        T.equal(sleepInjured.resourceKey, bedHospitalKey, "injured colonist prioritizes hospital bed")
        T.equal(sleepInjured.sleepVariant, "HOME_HOSPITAL", "hospital sleep variant tagged")

        -- Living prefers Living Room zone seat over general base seat
        local livingRes = ActivitySvc.AcquireLiving(records["npc-1"], base, { abstract = true })
        T.truthy(livingRes and livingRes.ok, "living seat acquired")
        T.equal(livingRes.resourceKey, "seat:living:1", "living prioritizes Living Room zone seat")
        T.equal(livingRes.roomType, "living_room", "roomType preserved for routine scoring")

        -- Dining prefers Dining Room table-adjacent seat even if slightly farther
        local diningRes = ActivitySvc.AcquireDining(records["npc-2"], base, { abstract = true })
        T.truthy(diningRes and diningRes.ok, "dining seat acquired")
        T.equal(diningRes.resourceKey, "seat:dining:table", "dining prioritizes table-adjacent seat in Dining Room")

        -- Base shrink clips room zones automatically
        local shrunkRegion = rect(10, 10, 15, 20, 0)
        Zones.updateGeometry(base.baseZoneId, shrunkRegion, Zones.get(base.baseZoneId).revision)
        RoomSvc.ClipToBase(base)
        T.equal(RoomSvc.GetZone(base, "dining_room"), nil, "dining_room outside shrunk base is clipped/removed")
        T.truthy(RoomSvc.GetZone(base, "living_room"), "living_room inside shrunk base survives")

        -- 5. Shelter analysis (open_air, partial_shelter, enclosed_indoor)
        local function makeCell(indoorFn)
            return {
                getGridSquare = function(_, x, y, z)
                    local ind = indoorFn(x, y, z)
                    return {
                        getX = function() return x end,
                        getY = function() return y end,
                        getZ = function() return z end,
                        getRoom = function() return ind and {} or nil end,
                        isOutside = function() return not ind end,
                    }
                end,
            }
        end

        local shelterOpen = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 14, 14, 0), {
            cell = makeCell(function() return false end),
        })
        T.equal(shelterOpen.state, "open_air", "all-outdoor base classifies as open_air")

        local shelterPartial = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 15, 14, 0), {
            cell = makeCell(function(x) return x <= 11 end),
        })
        T.equal(shelterPartial.state, "partial_shelter", "mixed indoor/yard base classifies as partial_shelter")

        local shelterIndoor = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 14, 14, 0), {
            cell = makeCell(function(x) return x <= 13 end),
        })
        T.equal(shelterIndoor.state, "enclosed_indoor", "mostly-indoor base with porch edge classifies as enclosed_indoor")

        -- 6. PruneOutsideBase removes designations left outside a shrunk base
        local pruneBedKey = "bed:38:24:0"
        local rOut = DesigSvc.SetDesignation({}, {
            baseId = "b1", resourceKey = pruneBedKey, role = "hospital",
            x = 12, y = 12, z = 0,
            footprintTiles = { { x = 12, y = 12, z = 0 }, { x = 13, y = 12, z = 0 } },
        })
        T.equal(rOut.ok, true, "bed inside shrunk base can be designated")
        local tinyRegion = rect(10, 10, 12, 12, 0)
        Zones.updateGeometry(base.baseZoneId, tinyRegion, Zones.get(base.baseZoneId).revision)
        local pruned = DesigSvc.PruneOutsideBase(base)
        T.truthy(pruned >= 1, "shrinking base prunes designations whose footprint extends outside")
        T.equal(DesigSvc.Get(base, pruneBedKey), nil, "pruned hospital bed designation is removed")

        -- 7. Multi-tile bed context menu at real world coords (10722, 10188, 0) with local gridX/gridY
        package.preload["ISUI/ISContextMenu"] = function()
            local M = {}
            function M:getNew()
                local sub = { options = {}, submenus = {} }
                function sub:addOption(name, target, fn)
                    local opt = { name = name, target = target, fn = fn }
                    self.options[#self.options + 1] = opt
                    return opt
                end
                function sub:addSubMenu(opt, child)
                    self.submenus[opt.name] = child
                end
                return sub
            end
            ISContextMenu = M
            return M
        end
        package.preload["PsychopatzCore/World/PsychopatzSquareRules"] = function()
            return {
                ClassifySleepSurface = function(obj) return obj and obj._bedKind or nil end,
                DescribeSleepSurface = function(sq, obj)
                    return {
                        object = obj,
                        x = sq:getX() + 0.5,
                        y = sq:getY() + 0.5,
                        z = sq:getZ(),
                        gridX = obj._gridX,
                        gridY = obj._gridY,
                        gridWidth = obj._gridW,
                        gridHeight = obj._gridH,
                    }
                end,
            }
        end
        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
        local bedBaseRegion = rect(10718, 10186, 10726, 10194, 0)
        PNC.ColonyManagementContext = {
            GetOwnedSettlement = function()
                return {
                    id = "b-real",
                    factionId = "fac-1",
                    geometry = { region = bedBaseRegion },
                    objectDesignations = {},
                }
            end,
            ContainsSquare = function(settlement, sq)
                return GridRegion.containsPoint(settlement.geometry.region, sq:getX(), sq:getY(), sq:getZ()) == true
            end,
        }
        PNC.Network = {
            ClientState = {
                colonyManagement = {
                    people = { { id = "npc-1", name = "Zack", alive = true } },
                },
            },
        }
        local DesigCtx = T.load("ProjectHoomans", "client",
            "PNC/UI/Context/PNC_WorldObjectDesignationContext.lua")

        local function makeContextMock()
            local ctx = { options = {}, submenus = {} }
            function ctx:addOption(name, target, fn)
                local opt = { name = name, target = target, fn = fn }
                self.options[#self.options + 1] = opt
                return opt
            end
            function ctx:addSubMenu(opt, child)
                self.submenus[opt.name] = child
            end
            return ctx
        end

        local bedSqInside = {
            getX = function() return 10722 end,
            getY = function() return 10188 end,
            getZ = function() return 0 end,
        }
        local bedObjInside = {
            _bedKind = "bed", _gridX = 0, _gridY = 1, _gridW = 1, _gridH = 2,
            getSquare = function() return bedSqInside end,
        }
        local ctxInside = makeContextMock()
        local addedInside = DesigCtx.Add(ctxInside, { bedObjInside }, bedSqInside)
        T.equal(addedInside, true, "multi-tile bed fully inside base shows Bed Assignment context menu")
        T.truthy(#ctxInside.options == 1 and string.find(ctxInside.options[1].name, "Bed Assignment", 1, true),
            "Bed Assignment root option added")

        local bedSqHalfOut = {
            getX = function() return 10726 end,
            getY = function() return 10188 end,
            getZ = function() return 0 end,
        }
        local bedObjHalfOut = {
            _bedKind = "bed", _gridX = 0, _gridY = 0, _gridW = 2, _gridH = 1,
            getSquare = function() return bedSqHalfOut end,
        }
        local ctxHalfOut = makeContextMock()
        local addedHalfOut = DesigCtx.Add(ctxHalfOut, { bedObjHalfOut }, bedSqHalfOut)
        T.equal(addedHalfOut, false, "multi-tile bed extending outside base does not show Bed Assignment")

        -- 8. Base Setup immersion beats (open_air -> walls_added & room_designated)
        local firedBeats = {}
        PNC.ConvoEngine = {
            DialogueBeats = {
                BuildWorldThread = function(anchor, partner, spec)
                    return { anchor = anchor, partner = partner, spec = spec }
                end,
                StartThread = function(plan)
                    firedBeats[#firedBeats + 1] = plan.spec.openRole
                    return "thread-" .. tostring(#firedBeats), true
                end,
            },
        }
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Registry.Records = {
            ["npc-1"] = { id = "npc-1", alive = true, presenceState = "live", affiliation = { communityID = "col-1" } },
            ["npc-2"] = { id = "npc-2", alive = true, presenceState = "live", affiliation = { communityID = "col-1" } },
        }
        local BaseBeats = T.load("ProjectHoomans", "server",
            "PNC/ConvoEngine/Beats/PNC_SemanticBeats_BaseSetup.lua")
        local b1Ok = BaseBeats.OnBaseCreated({ baseId = "b1", colonyId = "col-1", shelterState = "open_air" }, 100000)
        T.equal(b1Ok, true, "open_air base creation triggers base setup beat")
        T.equal(firedBeats[1], "open_air_open", "open_air beat uses open_air_open role")
        local b2Ok = BaseBeats.OnBaseZoneChanged({
            baseId = "b1", colonyId = "col-1",
            previousShelterState = "open_air", shelterState = "enclosed_indoor",
        }, 160000)
        T.equal(b2Ok, true, "expanding open_air base into indoor shelter triggers walls_added beat")
        T.equal(firedBeats[2], "walls_added_open", "walls_added beat uses walls_added_open role")
        local b3Ok = BaseBeats.OnBaseZoneChanged({
            baseId = "b1", colonyId = "col-1", roomType = "living_room",
        }, 160000)
        T.equal(b3Ok, true, "designating a room zone triggers room_designated beat")
        T.equal(firedBeats[3], "room_designated_open", "room_designated beat uses room_designated_open role")

        -- 9. Shared bed quality (goodBed > averageBed > badBed > floor) & occupant eviction
        local stoppedNpcs = {}
        local releasedIds = {}
        PNC.FacilityJobs = {
            Stop = function(rec, reason)
                stoppedNpcs[#stoppedNpcs + 1] = { id = rec.id, reason = reason }
                return true
            end,
        }
        PNC.FacilityReservations = {
            ByID = {
                ["res-sleep-1"] = { id = "res-sleep-1", npcId = "npc-1", resourceKey = "bed:30:30:0" },
                ["res-sleep-2"] = { id = "res-sleep-2", npcId = "npc-2", resourceKey = "bed:30:30:0" },
            },
            ByResource = { ["bed:30:30:0"] = "res-sleep-1" },
            ByResourceSlot = { ["bed:30:30:0:slot2"] = "res-sleep-2" },
            Release = function(id)
                releasedIds[#releasedIds + 1] = id
                PNC.FacilityReservations.ByID[id] = nil
                return true
            end,
        }
        Zones.updateGeometry(base.baseZoneId, rect(10, 10, 20, 20, 0), Zones.get(base.baseZoneId).revision)
        local activeUsers = DesigSvc.GetActiveUsers("bed:30:30:0")
        T.equal(#activeUsers, 2, "GetActiveUsers finds both single and multi-slot occupants")

        -- Switching to Hospital evicts healthy sleepers cleanly
        local evRes = DesigSvc.SetDesignation({}, {
            baseId = "b1", resourceKey = "bed:30:30:0", role = "hospital", x = 15, y = 15, z = 0,
        })
        T.equal(evRes.ok, true, "switching occupied bed to hospital succeeds")
        T.equal(evRes.details.evictedCount, 2, "both healthy sleepers evicted when bed becomes hospital")
        T.equal(#stoppedNpcs, 2, "FacilityJobs.Stop called for both evicted sleepers")
        T.equal(#releasedIds, 2, "FacilityReservations.Release called for both evicted sleepers")

        -- Verify shared bed quality profile hierarchy (goodBed > averageBed > badBed > floor)
        PNC.FacilityResources = { Register = function() end }
        local Det = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_FacilityResources_Detectors.lua")
        local qGood = Det.GetBedQualityProfile("goodBed", "bed")
        local qAvg = Det.GetBedQualityProfile("averageBed", "bed")
        local qBad = Det.GetBedQualityProfile("badBed", "bed")
        local qFloor = Det.GetBedQualityProfile("floor", "floor")
        T.truthy(qGood.multiplier > qAvg.multiplier and qAvg.multiplier > qBad.multiplier and qBad.multiplier > qFloor.multiplier,
            "bed quality recovery multipliers strictly order good > average > bad > floor")
        T.truthy(qGood.unhappiness < 0 and qFloor.unhappiness > qBad.unhappiness,
            "good bed improves mood while floor sleep has the worst discomfort penalty")

        -- 10. Wall-safe, room-matched sleep approach & RetrySleepApproach
        local bedroomRoom = { name = "kidsbedroom" }
        local hallwayRoom = { name = "hallway" }
        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isFree = function() return opts.free ~= false end,
                isOutside = function() return opts.outside == true end,
                getRoom = function() return opts.room end,
                isBlockedTo = function(_, other)
                    if not other then return false end
                    local ox, oy = other:getX(), other:getY()
                    if opts.blockedTo and opts.blockedTo[tostring(ox) .. ":" .. tostring(oy)] then
                        return true
                    end
                    return false
                end,
            }
        end

        -- Mirror Glenda's bedroom: 1x2 bed at (10722, 10187..10188),
        -- N (10722,10186) is outside wall, W (10721,10187..10188) is hallway behind wall,
        -- E (10723,10187) is nightstand (blocked), E (10723,10188) & S (10722,10189) are open bedroom floor.
        local worldSquares = {
            ["10722:10187:0"] = makeSquare(10722, 10187, 0, {
                free = false, room = bedroomRoom,
                blockedTo = { ["10722:10186"] = true, ["10721:10187"] = true },
            }),
            ["10722:10188:0"] = makeSquare(10722, 10188, 0, {
                free = false, room = bedroomRoom,
                blockedTo = { ["10721:10188"] = true },
            }),
            ["10722:10186:0"] = makeSquare(10722, 10186, 0, { free = true, outside = true, room = nil }),
            ["10721:10187:0"] = makeSquare(10721, 10187, 0, { free = true, room = hallwayRoom }),
            ["10721:10188:0"] = makeSquare(10721, 10188, 0, { free = true, room = hallwayRoom }),
            ["10723:10187:0"] = makeSquare(10723, 10187, 0, { free = false, room = bedroomRoom }),
            ["10723:10188:0"] = makeSquare(10723, 10188, 0, { free = true, room = bedroomRoom }),
            ["10722:10189:0"] = makeSquare(10722, 10189, 0, { free = true, room = bedroomRoom }),
        }

        package.loaded["PsychopatzCore/World/PsychopatzSquareRules"] = {
            GetSquare = function(x, y, z)
                return worldSquares[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))]
            end,
            FindBed = function(sq)
                if sq and sq:getX() == 10722 and (sq:getY() == 10187 or sq:getY() == 10188) then
                    return { _bed = true }
                end
                return nil
            end,
            ClassifySleepSurface = function(obj) return obj and obj._bed and "bed" or nil end,
            DescribeSleepSurface = function(sq, obj)
                return {
                    object = obj,
                    x = 10722.5, y = 10188.0, z = 0,
                    facing = "S", axis = "y",
                    gridX = 0, gridY = (sq:getY() == 10187) and 0 or 1,
                    gridWidth = 1, gridHeight = 2,
                }
            end,
        }

        PNC.FacilityInteractionTargets = {
            Internal = {
                isApproachSquare = function(sq) return sq ~= nil and sq:isFree(false) == true end,
            },
            Register = function() end,
            RegisterResource = function(_, fn) PNC._testBedResolver = fn end,
        }
        T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_InteractionTargetResolver_Sleep.lua")

        local glendaChar = {
            getX = function() return 10723.4 end,
            getY = function() return 10188.6 end,
        }
        local bedTargets = PNC._testBedResolver({
            resourceKey = "bed:21445:20376:0",
            resourceKind = "sleep_surface",
            sleepSurface = "bed",
            detectorId = "bed",
            originX = 10722, originY = 10188, originZ = 0,
            x = 10722.5, y = 10188.0, z = 0,
            gridX = 0, gridY = 1, gridWidth = 1, gridHeight = 2,
        }, { abstract = false, character = glendaChar })

        T.truthy(bedTargets and #bedTargets >= 1, "wall-adjacent bed resolves valid same-room targets")
        local primaryTarget = bedTargets[1]
        T.equal(primaryTarget.x, 10723.5, "nearest open same-room side x selected (not wall/nightstand)")
        T.equal(primaryTarget.y, 10188.5, "nearest open same-room side y selected")
        T.truthy(primaryTarget.approachCandidates and #primaryTarget.approachCandidates == 2,
            "all 2 valid same-room open sides preserved as approachCandidates")

        -- Verify RetrySleepApproach pivots to the second open side when the first is blocked
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Approach.lua")
        local sleepRec = {
            id = "npc-glenda",
            runtime = { pathing = { phase = "blocked" } },
        }
        local sleepOrder = { x = 10723.5, y = 10188.5, z = 0, approachKey = "10723:10188:0" }
        local sleepRt = {
            capability = "sleep",
            sleepSurface = "bed",
            positioned = false,
            approachIndex = 1,
            approachCandidates = primaryTarget.approachCandidates,
            failedApproaches = {},
        }
        local retried = PNC.FacilityJobsBehaviorInternal.RetrySleepApproach(
            sleepRec, nil, sleepOrder, sleepRt)
        T.equal(retried, true, "RetrySleepApproach succeeds while fallback side exists")
        T.equal(sleepOrder.x, 10722.5, "RetrySleepApproach pivots to fallback south side x")
        T.equal(sleepOrder.y, 10189.5, "RetrySleepApproach pivots to fallback south side y")
        T.equal(sleepRt.approachIndex, 2, "approachIndex advances to 2")

        -- 11. Single vs double bed capacity, lateral double-bed offsets, dynamic height & orientation
        T.equal(#bedTargets, 1, "1x2 single bed resolves capacity=1 (never 2)")
        T.truthy(primaryTarget.interactionZ and primaryTarget.interactionZ > 0.30 and primaryTarget.interactionZ < 0.45,
            "bed with missing Surface property falls back to mattress height (~32px / 96)")

        -- 2x2 double bed with explicit getSurfaceOffsetNoTable() = 28 -> lateral side-by-side slots
        local doubleBedObj = {
            _bed = true,
            getSurfaceOffsetNoTable = function() return 28 end,
        }
        package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].FindBed = function() return doubleBedObj end
        package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].DescribeSleepSurface = function(sq, obj)
            return {
                object = obj,
                x = 10723.0, y = 10188.0, z = 0,
                facing = "S", axis = "y",
                gridX = 0, gridY = 0,
                gridWidth = 2, gridHeight = 2,
            }
        end
        local doubleTargets = PNC._testBedResolver({
            resourceKey = "bed:double:1",
            resourceKind = "sleep_surface",
            sleepSurface = "bed",
            detectorId = "bed",
            originX = 10722, originY = 10187, originZ = 0,
            x = 10723.0, y = 10188.0, z = 0,
            gridX = 0, gridY = 0, gridWidth = 2, gridHeight = 2,
        }, { abstract = true })
        T.equal(#doubleTargets, 2, "2x2 double bed resolves capacity=2")
        T.truthy(doubleTargets[1].interactionX ~= doubleTargets[2].interactionX
            and doubleTargets[1].interactionY == doubleTargets[2].interactionY,
            "2x2 double bed offsets sleepers laterally side-by-side instead of head-to-foot")
        T.truthy(math.abs(doubleTargets[1].interactionZ - (29 / 96)) < 0.001,
            "dynamic surface offset reads getSurfaceOffsetNoTable() / 96")

        -- Axis-validated SleepDirection
        IsoDirections = { N = "DIR_N", S = "DIR_S", E = "DIR_E", W = "DIR_W" }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Helpers.lua")
        local alignedDir = PNC.FacilityJobsBehaviorInternal.SleepDirection({
            sleepFacing = "E", sleepGridWidth = 1, sleepGridHeight = 2,
        })
        T.equal(alignedDir, "DIR_S", "1x2 bed clamps lateral facing E to lengthwise S")

        -- ForceCompleteSleepWake relocates via shared materialization resolver and restores collidability & integer Z
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Sleep.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_SleepPlacement.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Lifecycle_SleepWake.lua")

        local collidableState = false
        local bodyX, bodyY, bodyZ = 10722.5, 10188.0, 0.34
        local fakeZombie = {
            getX = function() return bodyX end,
            getY = function() return bodyY end,
            getZ = function() return bodyZ end,
            setZ = function(_, v) bodyZ = v end,
            setCollidable = function(_, v) collidableState = v end,
            setOnBed = function() end,
            setBed = function() end,
        }
        PNC.LiveBodyControl = {
            SetAuthoritativePosition = function(_, x, y, z)
                bodyX, bodyY, bodyZ = x, y, z
                return true
            end,
        }
        -- Force bedside squares to fail ValidateSleepSquare while the materialization target (10724,10190,0) is free
        package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].GetSquare = function(x, y)
            if math.floor(tonumber(x) or 0) == 10724 and math.floor(tonumber(y) or 0) == 10190 then
                return { isFree = function() return true end, isSolid = function() return false end }
            end
            return { isFree = function() return false end, isSolid = function() return true end }
        end
        PNC.TraversalQuery = {
            FindNearestMaterializationSquare = function()
                return 10724.5, 10190.5, 0
            end,
        }
        PNC.FacilityJobsBehaviorInternal.LiveSleepObject = function() return nil end
        PNC.FacilityJobsBehaviorInternal.State = function(rec) return rec.runtime.facilityActivity end
        local finishCalled = false
        PNC.FacilityJobsBehaviorInternal.Finish = function() finishCalled = true; return true end
        local stuckRec = {
            id = "npc-glenda-stuck", x = 10722.5, y = 10188.0, z = 0.34,
            orderSpec = { kind = "facility_activity", capability = "sleep", x = 10722.5, y = 10188.0, z = 0 },
            runtime = {
                facilityActivity = {
                    capability = "sleep", sleepSurface = "bed", positioned = true,
                    sleepWakePending = true, phase = "WAKING",
                },
            },
        }
        PNC.FacilityJobsBehaviorInternal.ForceCompleteSleepWake(stuckRec, fakeZombie, "wake_deadline_exceeded")
        T.equal(collidableState, true, "ForceCompleteSleepWake restores setCollidable(true)")
        T.equal(bodyZ, 0, "ForceCompleteSleepWake restores integer floor Z")
        T.equal(bodyX, 10724.5, "ForceCompleteSleepWake relocates via shared materialization resolver X")
        T.equal(bodyY, 10190.5, "ForceCompleteSleepWake relocates via shared materialization resolver Y")
        T.equal(finishCalled, true, "ForceCompleteSleepWake cleanly finishes the sleep activity")

        -- 12. Agnostic bed orientation: Facing priority over SeatingManager, 4 cardinal axes,
        --     setTargetAndCurrentDirection(dx, dy), and replaced-orderSpec fallback
        do
            local function makeDir(name, dx, dy)
                return {
                    name = name,
                    dx = function() return dx end,
                    dy = function() return dy end,
                }
            end
            IsoDirections = {
                N = makeDir("N", 0, -1),
                S = makeDir("S", 0, 1),
                E = makeDir("E", 1, 0),
                W = makeDir("W", -1, 0),
            }

            -- Verify PsychopatzSquareRules prioritizes Facing property over SeatingManager sit-edge entry
            local prevSeatingMgr = SeatingManager
            SeatingManager = {
                getInstance = function()
                    return { getFacingDirection = function() return "W" end }
                end,
            }
            local RealSquareRules = T.load("PsychopatzCore", "shared",
                "PsychopatzCore/World/PsychopatzSquareRules.lua")
            local props = {
                get = function(_, k)
                    if k == "CustomName" then return "Blue Single Bed" end
                    if k == "BedType" then return "goodBed" end
                    if k == "Facing" then return "S" end
                    return nil
                end,
            }
            local grid = {
                getSpriteGridPosX = function() return 0 end,
                getSpriteGridPosY = function() return 0 end,
                getWidth = function() return 1 end,
                getHeight = function() return 2 end,
            }
            local sprite = {
                getName = function() return "furniture_bedding_01_9" end,
                getProperties = function() return props end,
                getSpriteGrid = function() return grid end,
            }
            local bedObj = {
                getSprite = function() return sprite end,
                getProperties = function() return props end,
                getSurfaceOffsetNoTable = function() return 32 end,
            }
            local sq = {
                getX = function() return 10722 end,
                getY = function() return 10187 end,
                getZ = function() return 0 end,
            }
            local described = RealSquareRules.DescribeSleepSurface(sq, bedObj)
            T.equal(described.facing, "S",
                "DescribeSleepSurface prioritizes Facing property (S) over SeatingManager edge (W)")
            SeatingManager = prevSeatingMgr

            -- Verify all 4 cardinal orientations map to the exact lengthwise IsoDirections
            T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
                sleepFacing = "N", sleepGridWidth = 1, sleepGridHeight = 2,
            }).name, "N", "1x2 bed facing N stays N")
            T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
                sleepFacing = "S", sleepGridWidth = 1, sleepGridHeight = 2,
            }).name, "S", "1x2 bed facing S stays S")
            T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
                sleepFacing = "E", sleepGridWidth = 2, sleepGridHeight = 1,
            }).name, "E", "2x1 bed facing E stays E")
            T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
                sleepFacing = "W", sleepGridWidth = 2, sleepGridHeight = 1,
            }).name, "W", "2x1 bed facing W stays W")

            -- Verify MaintainSleepPresentation calls setTargetAndCurrentDirection(dx, dy)
            -- and falls back to runtime.activityOrder when record.orderSpec was replaced
            local appliedDx, appliedDy
            local maintZombie = {
                setTargetAndCurrentDirection = function(_, dx, dy)
                    appliedDx, appliedDy = dx, dy
                end,
                setCollidable = function() end,
                setbFalling = function() end,
                setFallTime = function() end,
                setSittingOnFurniture = function() end,
                setOnBed = function() end,
                setOnFloor = function() end,
                setIsResting = function() end,
                setVariable = function() end,
                getZ = function() return 0 end,
                setZ = function() end,
            }
            local replacedOrder = { kind = "follow" }
            local sleepRuntime = {
                capability = "sleep",
                sleepSurface = "bed",
                activityOrder = {
                    sleepFacing = "W",
                    sleepGridWidth = 2,
                    sleepGridHeight = 1,
                    z = 0,
                },
            }
            PNC.FacilityJobsBehaviorInternal.MaintainSleepPresentation(
                { id = "npc-orient" }, maintZombie, sleepRuntime, replacedOrder)
            T.equal(appliedDx, -1, "MaintainSleepPresentation applies activityOrder W dx=-1 despite replaced orderSpec")
            T.equal(appliedDy, 0, "MaintainSleepPresentation applies activityOrder W dy=0 despite replaced orderSpec")
        end
    end)

    T.test("building_catalog_local_recipes", function()
        -- The Buildings tab lists every buildable object the engine knows about,
        -- including modded ones, minus the facility-backed recipes that already live in
        -- the FACILITIES tab. The lightweight base projection deliberately ships only
        -- the blueprint queue, so the client rebuilds the catalog from the shared
        -- SpriteConfigManager-backed catalog and prices it against the stockpile rows.
        -- uses shared kernel T
        T.addPackagePaths()
        T.stubClientUI()

        package.preload["PsychopatzCore/UI/Inventory/PsychopatzInventoryList"] = function()
            return {}
        end
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return { Probe = function(fullType) return { name = tostring(fullType) } end }
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingPlacement"] = function()
            return {}
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingQueueOverlay"] = function()
            return {}
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingQueueActions"] = function()
            return {}
        end

        -- Native build catalog: a normal wall, a facility-backed table, and a modded
        -- gate. All three come from the engine list in a real session.
        local descriptors = {
            { id = "Base.Wall", recipeKey = "Base.Wall",
                objectInfoName = "Base.Wall", displayName = "Wooden Wall",
                recipeName = "Wooden Wall", category = "Carpentry",
                buildWork = 40, requiredSkills = {},
                requirements = { { itemTypes = { "Base.Plank" }, amount = 2 } } },
            { id = "Base.Log_Table", recipeKey = "Base.Log_Table",
                objectInfoName = "Base.Log_Table", displayName = "Research Table",
                recipeName = "Research Table", category = "Furniture",
                buildWork = 60, requiredSkills = {},
                requirements = { { itemTypes = { "Base.Log" }, amount = 2 } } },
            { id = "MyMod.StoneGate", recipeKey = "MyMod.StoneGate",
                objectInfoName = "MyMod.StoneGate", displayName = "Stone Gate",
                recipeName = "Stone Gate", category = "Masonry",
                buildWork = 120, requiredSkills = {},
                requirements = { { itemTypes = { "Base.Stone" }, amount = 4 } } },
        }

        PNC = {
            BuildRecipeCatalog = {
                Generation = 7,
                Build = function() return descriptors end,
            },
            FacilityDefinitions = {
                ByID = {
                    research_facility = { buildRecipeObjectInfoName = "Base.Log_Table" },
                },
            },
            Network = { ClientState = { colonyManagement = { storage = { rows = {
                { fullType = "Base.Plank", quantity = 5 },
                { fullType = "Base.Log", quantity = 1 },
            } } } } },
        }
        PsychopatzCore = { UI = { Theme = {}, Layout = {} } }

        local Catalog = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")
        local window = { snapshot = {} }

        -- No shipped recipes: build locally from the shared catalog.
        local recipes = Catalog.CatalogRecipes(window, {})
        T.equal(#recipes, 2, "facility-backed recipes are excluded from Buildings")
        local byKey = {}
        for _, recipe in ipairs(recipes) do byKey[recipe.objectInfoName] = recipe end
        T.truthy(byKey["Base.Wall"], "vanilla build recipes are listed")
        T.truthy(byKey["MyMod.StoneGate"], "modded build recipes are listed")
        T.falsy(byKey["Base.Log_Table"],
            "facility-backed recipe stays out of the Buildings tab")

        T.truthy(byKey["Base.Wall"].materials[1].ready,
            "affordable recipe is marked ready from stockpile rows")
        T.equal(byKey["Base.Wall"].materials[1].available, 5,
            "recipe availability reads the stockpile projection")
        T.falsy(byKey["MyMod.StoneGate"].materials[1].ready,
            "recipe without stock is not ready")
        T.equal(byKey["MyMod.StoneGate"].materials[1].amount, 4,
            "recipe requirement amount is preserved")

        -- Fallback storage: the management projection is used when the base snapshot
        -- has not landed yet.
        PNC.Network.ClientState.colonyManagement.storage.rows = {}
        recipes = Catalog.CatalogRecipes(window, {})
        T.equal(#recipes, 2, "catalog still resolves without stockpile rows")
        for _, recipe in ipairs(recipes) do
            T.falsy(recipe.materials[1].ready,
                "no stockpile means nothing is priced as ready")
        end

        -- A server that does ship recipes still wins, and is still filtered.
        local shipped = {
            { objectInfoName = "Base.Wall", displayName = "Wooden Wall",
                category = "Carpentry", materials = {} },
            { objectInfoName = "Base.Log_Table", displayName = "Research Table",
                category = "Furniture", materials = {} },
        }
        recipes = Catalog.CatalogRecipes(window, { recipes = shipped })
        T.equal(#recipes, 1, "shipped recipes are filtered too")
        T.equal(recipes[1].objectInfoName, "Base.Wall",
            "shipped vanilla recipe is kept")
    end)

    T.test("building_completion", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function() return { geometry = { id = "base-zone" } } end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                normalize = function(region) return region end,
                countTiles = function() return 1 end,
                containsXY = function(_, x) return x <= 10 end,
            }
        end

        local builder = {
            getPlayerNum = function() return 0 end,
            getInventory = function() return nil end,
            isBuildCheat = function() return false end,
            getPerkLevel = function() return 0 end,
        }
        local createdCursor
        local wideTile = { getSpriteName = function() return "wide_wall" end }
        local wideFace = {
            getzLayers = function() return 1 end,
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
            getTileInfo = function() return wideTile end,
        }
        local wideInfo = { getFace = function() return wideFace end }
        ISBuildIsoEntity = {
            new = function(_, character, info, nSprite, containers, logic)
                createdCursor = {
                    character = character,
                    info = info,
                    nSprite = nSprite,
                    logic = logic,
                    create = function(self)
                        self.created = true
                        return true
                    end,
                    getSprite = function() end,
                }
                return createdCursor
            end,
        }
        package.preload["BuildingObjects/ISBuildIsoEntity"] = function()
            return ISBuildIsoEntity
        end

        local completionHandler
        local xpCalls = 0
        PNC = {
            BuildRecipeCatalog = {
                Get = function(name)
                    return {
                        objectInfoName = name,
                        displayName = "Log Fence",
                        nativeObjectInfo = name == "WideWall" and wideInfo or {},
                        nativeRecipe = {},
                        xpAwards = { { skillId = "Woodwork", amount = 4.5 } },
                        requirements = {},
                    }
                end,
            },
            WorkRepository = {
                MarkDirty = function() end,
            },
            WorkDefinitions = {},
            WorkService = {
                CancellationHandlers = {},
                RegisterTargetProvider = function() end,
                RegisterPreparation = function() end,
                RegisterCompletion = function(operation, handler)
                    if operation == "BUILD_OBJECT" then completionHandler = handler end
                end,
            },
            BaseService = {
                Get = function()
                    return { id = "base-1", baseZoneId = "base-zone" }
                end,
            },
            WorkInputService = { Commit = function() return true end },
            Registry = {
                GetLiveZombie = function() return builder end,
                Get = function() return { id = "npc-1", recruited = true } end,
            },
            Skills = {
                AddXP = function(record, skillID, amount)
                    xpCalls = xpCalls + 1
                    record.awardedSkill, record.awardedXP = skillID, amount
                    return true
                end,
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_BuildingService.lua")
        T.truthy(Service, "building service loads")
        T.truthy(completionHandler, "building completion handler is registered")

        local order = {
            id = "build-order-1", status = "WORKING",
            requiredWork = 100, progress = 100,
            workerId = "npc-1",
            payload = { blueprint = {
                objectInfoName = "crafted_04_116", nSprite = 1,
                x = 10, y = 10, z = 0,
            } },
        }
        local ok, reason = completionHandler(order)
        T.equal(ok, true, "building completion succeeds: " .. tostring(reason))
        T.falsy(reason, "building completion has no failure reason")
        T.equal(createdCursor.character, builder,
            "vanilla build cursor retains the live NPC character")
        T.equal(createdCursor.player, 0,
            "vanilla build cursor receives a valid player context")
        T.equal(createdCursor.created, true, "vanilla build cursor reaches create")
        T.equal(order.payload.placed, true, "completion marks the blueprint placed")
        T.equal(order.payload.xpGranted, true,
            "completion marks recipe XP as granted")
        T.equal(order.payload.xpAwarded["1"], true,
            "completion persists the awarded recipe entry")
        completionHandler(order)
        T.equal(xpCalls, 1, "recipe XP is not duplicated on completion retry")

        local cursorBeforeRejectedWideBuild = createdCursor
        local wideOrder = {
            id = "build-order-wide", status = "WORKING",
            requiredWork = 100, progress = 100,
            workerId = "npc-1",
            payload = { blueprint = {
                objectInfoName = "WideWall", nSprite = 1,
                x = 10, y = 10, z = 0,
            } },
        }
        local wideOK, wideReason = completionHandler(wideOrder)
        T.falsy(wideOK, "server accepted a footprint outside the base")
        T.equal(wideReason, "BUILD_TARGET_OUTSIDE_BASE",
            "server returned the wrong footprint boundary reason")
        T.equal(createdCursor, cursorBeforeRejectedWideBuild,
            "server created a building before rejecting its footprint")
    end)

    T.test("building_debug_items", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {}
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {}
        end

        local deposited
        local debugCalls = 0
        local seenRequests = {}
        PNC = {
            BuildingService = {},
            BuildRecipeCatalog = {
                Get = function(key)
                    T.equal(key, "TestWall", "debug action resolves selected recipe")
                    return {
                        recipeKey = "TestWall",
                        objectInfoName = "TestWall",
                        requirements = {
                            { itemTypes = { "Base.Plank", "Base.Log" }, amount = 2 },
                            { itemTypes = { "Base.Hammer" }, amount = 1,
                                consumed = false },
                        },
                    }
                end,
                Build = function() return {} end,
            },
            WorkRepository = {},
            WorkDefinitions = {},
            WorkService = {
                CancellationHandlers = {},
                RegisterTargetProvider = function() end,
                RegisterPreparation = function() end,
                RegisterCompletion = function() end,
            },
            ColonyStorageService = {
                ResolveForPlayer = function()
                    return { id = "storage-1" }
                end,
                DebugAction = function(player, args)
                    debugCalls = debugCalls + 1
                    if args.requestId and seenRequests[args.requestId] then
                        return false, "duplicate_request"
                    end
                    if args.requestId then seenRequests[args.requestId] = true end
                    deposited = {
                        player = player, debugAction = args.debugAction,
                        storageID = args.storageId, products = args.products,
                        transactionID = args.requestId,
                    }
                    return true, "ok", { id = "storage-1" }, {
                        products = args.products,
                    }
                end,
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_BuildingService.lua")
        local result, reason = Service.DebugGrantMaterials({ id = "admin" }, {
            recipeKey = "TestWall", requestId = "debug-request-1",
        })
        T.truthy(result, "debug material grant succeeds")
        T.equal(reason, "MATERIALS_GRANTED", "debug material grant reason")
        T.equal(deposited.storageID, "storage-1", "materials use colony stockpile")
        T.equal(deposited.debugAction, "add_many",
            "materials use the storage debug CRUD action")
        T.equal(deposited.transactionID, "debug-request-1",
            "debug grant is idempotent through request id")
        T.equal(#deposited.products, 2, "all recipe inputs are granted")
        T.equal(deposited.products[1].fullType, "Base.Plank",
            "first alternative is selected for recipe input")
        T.equal(deposited.products[1].quantity, 2,
            "recipe input quantity is preserved")
        T.equal(deposited.products[2].fullType, "Base.Hammer",
            "retained tool input is granted")
        T.equal(debugCalls, 1, "debug material grant commits once")

        local repeated, repeatedReason = Service.DebugGrantMaterials({ id = "admin" }, {
            recipeKey = "TestWall", requestId = "debug-request-1",
        })
        T.falsy(repeated, "duplicate debug request is rejected by storage CRUD")
        T.equal(repeatedReason, "duplicate_request",
            "duplicate debug request reason is preserved")
        T.equal(debugCalls, 2,
            "building service does not hide the storage duplicate response")

        PNC.ColonyStorageService.ResolveForPlayer = function()
            return nil, "debug_required"
        end
        local denied, deniedReason = Service.DebugGrantMaterials({}, {
            recipeKey = "TestWall", requestId = "debug-request-2",
        })
        T.falsy(denied, "non-debug player cannot grant materials")
        T.equal(deniedReason, "debug_required",
            "storage access failure is returned to the building action")
    end)

    T.test("building_favorites", function()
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

        local player = { data = {}, transmitted = 0 }
        function player:getModData() return self.data end
        function player:transmitModData() self.transmitted = self.transmitted + 1 end
        getSpecificPlayer = function() return player end

        BaseCraftingLogic = {
            getFavouriteModDataString = function(name)
                return "recipeFavourite:" .. tostring(name)
            end,
        }
        PNC = { Client = {}, BuildRecipeCatalog = {
            Get = function(name)
                return { nativeRecipe = {
                    getName = function() return tostring(name) end,
                } }
            end,
        } }

        local Building = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingCatalog.lua")

        local recipes = {
            { objectInfoName = "WallA", recipeKey = "WallA", recipeName = "WallA",
                displayName = "Wall A", category = "Carpentry", materials = {} },
            { objectInfoName = "WallB", recipeKey = "WallB", recipeName = "WallB",
                displayName = "Wall B", category = "Carpentry", materials = {} },
        }
        local window = {
            tab = "building", buildCategory = "ALL",
            buildCategoryList = newList(), buildRecipeList = newList(),
            buildQueueList = newList(), buildMaterialList = newList(),
        }

        Building.Rebuild(window, { building = { recipes = recipes, queue = {} } })
        T.falsy(Building.IsRecipeFavorite(recipes[1]),
            "recipe starts un-favorited")

        window.buildSelectedRecipe = recipes[1]
        local ok, value = Building.ToggleRecipeFavorite(window)
        T.truthy(ok, "favorite toggle succeeds")
        T.truthy(value, "toggle returns the new favorite state")
        T.truthy(Building.IsRecipeFavorite(recipes[1]),
            "favorite is read from the native recipe key")
        T.truthy(player.data["recipeFavourite:WallA"],
            "base-game recipe favorite ModData key is written")
        T.equal(player.transmitted, 1,
            "favorite change is transmitted through the base-game pipeline")

        window.buildFavoritesOnly = true
        Building.Rebuild(window, { building = { recipes = recipes, queue = {} } })
        T.equal(#window.buildRecipeList.items, 1,
            "favorites filter keeps only the favorite recipe")
        T.equal(window.buildRecipeList.items[1].item.recipe.objectInfoName, "WallA",
            "favorites filter returns the favorite recipe")
    end)

    T.test("building_placement_fallback", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" } })

        local function event()
            local value = { callback = nil }
            function value.Add(callback) value.callback = callback end
            return value
        end

        Events = { OnDoTileBuilding_Keyboard = event(), OnDoTileBuilding_Joypad = event(), OnGameStart = event() }
        ISBaseObject, ISBuildingObject, ISBuildIsoEntity = nil, nil, nil
        ISPNCBuildPlacementCursor = nil

        local square = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        local cell = {}
        function cell:setDrag(cursor) self.drag = cursor end
        function cell:getDrag() return self.drag end
        function cell:getGridSquare() return square end

        local character = { getPlayerNum = function() return 0 end }
        getSpecificPlayer = function() return character end
        getCell = function() return cell end
        getWorld = function()
            return { isValidSquare = function() return true end }
        end

        local tile = { getSpriteName = function() return "carpentry_01_1" end }
        local face = {
            getzLayers = function() return 1 end,
            getWidth = function() return 1 end,
            getHeight = function() return 1 end,
            getTileInfo = function() return tile end,
        }
        local info = { getFace = function() return face end }
        local queued
        PNC = {
            Network = {
                ClientState = {
                    colonyManagement = {
                        settlement = {
                            geometry = { region = { levels = {
                                [0] = { rows = { [20] = { 0, 20 } } },
                            } } },
                        },
                    },
                },
            },
            BuildRecipeCatalog = {
                Get = function() return { nativeObjectInfo = info } end,
            },
            Client = {
                RequestColonyAction = function(action, options)
                    queued = { action = action, options = options }
                end,
            },
            Core = { LogWarn = function() end },
        }

        local Placement = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingPlacement.lua")
        local window = {}
        local ok, reason = Placement.Begin(window, {
            recipeKey = "TestWall", objectInfoName = "TestWall",
        })
        T.equal(ok, true, "fallback placement creates a cursor without base server classes")
        T.falsy(reason, "fallback placement has no failure reason")
        T.truthy(window.buildPlacement, "fallback cursor is retained by the window")
        T.equal(cell:getDrag(), window.buildPlacement,
            "fallback cursor is registered with IsoCell")

        Events.OnDoTileBuilding_Keyboard.callback(window.buildPlacement, false,
            10, 20, 0, square)
        T.equal(queued.action, "building_queue",
            "fallback cursor uses the normal building queue request")
        T.equal(queued.options.x, 10, "fallback queue receives target x")
        T.equal(queued.options.y, 20, "fallback queue receives target y")
        T.falsy(cell:getDrag(), "fallback placement clears the IsoCell drag state")
    end)

    T.test("building_placement_feedback", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" }, { "PsychopatzCore", "common" } })

        local function event()
            local value = { callback = nil }
            function value.Add(callback) value.callback = callback end
            return value
        end

        Events = {
            OnDoTileBuilding_Keyboard = event(), OnDoTileBuilding_Joypad = event(), OnPreUIDraw = event(), OnGameStart = event(),
        }
        ISBaseObject, ISBuildingObject, ISBuildIsoEntity = nil, nil, nil
        ISPNCBuildPlacementCursor = nil

        local toolTip = {
            visible = false, title = nil, description = nil,
        }
        function toolTip:setVisible(value) self.visible = value end
        function toolTip:addToUIManager() self.added = true end
        function toolTip:removeFromUIManager() self.removed = true end
        function toolTip:setName(value) self.title = value end
        function toolTip:setTexture(value) self.texture = value end
        ISWorldObjectContextMenu = {
            addToolTip = function() return toolTip end,
        }

        local insideSquare = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        local outsideSquare = {
            getX = function() return 30 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        local cell = {}
        function cell:setDrag(cursor) self.drag = cursor end
        function cell:getDrag() return self.drag end
        function cell:getGridSquare(_, x) return x == 30 and outsideSquare or insideSquare end

        local character = { getPlayerNum = function() return 0 end }
        getSpecificPlayer = function() return character end
        getCell = function() return cell end
        getWorld = function()
            return { isValidSquare = function() return true end }
        end

        local tile = { getSpriteName = function() return "carpentry_01_1" end }
        local face = {
            getzLayers = function() return 1 end,
            getWidth = function() return 1 end,
            getHeight = function() return 1 end,
            getTileInfo = function() return tile end,
        }
        local info = { getFace = function() return face end }
        local highlights = 0
        addAreaHighlightForPlayer = function() highlights = highlights + 1 end

        local queued
        PNC = {
            Network = {
                ClientState = {
                    colonyManagement = {
                        settlement = {
                            geometry = { region = { levels = {
                                [0] = { rows = { [20] = { 0, 20 } } },
                            } } },
                        },
                    },
                },
            },
            BuildRecipeCatalog = {
                Get = function() return { nativeObjectInfo = info } end,
            },
            Client = {
                RequestColonyAction = function(action, options)
                    queued = { action = action, options = options }
                end,
            },
            Core = { LogWarn = function() end },
        }

        local Placement = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingPlacement.lua")
        local window = {}
        T.truthy(Placement.Begin(window, {
            recipeKey = "TestWall", objectInfoName = "TestWall",
        }), "feedback placement did not start")

        Events.OnPreUIDraw.callback()
        T.truthy(highlights > 0, "placement did not render the transient base guide")

        Events.OnDoTileBuilding_Keyboard.callback(window.buildPlacement, false,
            30, 20, 0, outsideSquare)
        T.falsy(queued, "outside-base placement sent a queue request")
        T.equal(window.buildPlacement.pncPlacementError,
            "BUILD_TARGET_OUTSIDE_BASE", "outside-base reason was not retained")
        T.equal(toolTip.title, "INVALID PLACEMENT",
            "outside-base tooltip did not expose its title")
        T.contains(toolTip.description, "Outside home base",
            "outside-base tooltip did not explain the boundary")

        Events.OnDoTileBuilding_Keyboard.callback(window.buildPlacement, false,
            10, 20, 0, insideSquare)
        T.equal(queued.action, "building_queue",
            "valid placement did not use the normal queue request")
        T.falsy(toolTip.visible, "placement tooltip remained visible after queueing")
    end)

    T.test("building_placement_policy", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" } })

        PNC = { Network = { ClientState = {} } }
        local Policy = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingPlacementPolicy.lua")

        local settlement = { geometry = { region = { levels = {
            [0] = { rows = { [10] = { 10, 12 } } },
        } } } }

        T.truthy(Policy.IsPointInsideBase(settlement, 11, 10, 0),
            "point inside base was rejected")
        T.falsy(Policy.IsPointInsideBase(settlement, 20, 10, 0),
            "point outside base was accepted")
        local valid, reason = Policy.ValidatePoint(settlement, 20, 10, 0)
        T.falsy(valid, "outside point passed validation")
        T.equal(reason, "BUILD_TARGET_OUTSIDE_BASE",
            "outside point returned the wrong placement reason")
        valid, reason = Policy.ValidatePoint(nil, 11, 10, 0)
        T.falsy(valid, "missing base passed placement validation")
        T.equal(reason, "BUILD_BASE_UNAVAILABLE",
            "missing base returned the wrong placement reason")

        PNC.Network.ClientState.colonyManagement = { settlement = settlement }
        valid = Policy.ValidateCurrentPoint(11, 10, 0)
        T.truthy(valid, "current settlement was not used by placement policy")

        local footprint = { levels = {
            [0] = { rows = { [10] = { 11, 13 } } },
        } }
        local footprintValid, footprintReason, _, invalid =
            Policy.ValidateFootprint(settlement, footprint)
        T.falsy(footprintValid, "footprint crossing the base boundary was accepted")
        T.equal(footprintReason, "BUILD_TARGET_OUTSIDE_BASE",
            "footprint boundary returned the wrong placement reason")
        T.truthy(invalid and invalid.levels[0]
            and invalid.levels[0].rows[10],
            "invalid footprint did not identify the outside row")
        T.equal(invalid.levels[0].rows[10][1], 13,
            "invalid footprint identified the wrong outside tile")

        local queuedTile = { getSpriteName = function() return "queued_wall" end }
        local queuedFace = {
            getzLayers = function() return 1 end,
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
            getTileInfo = function() return queuedTile end,
        }
        local queuedInfo = { getFace = function() return queuedFace end }
        PNC.BuildRecipeCatalog = {
            Get = function() return { nativeObjectInfo = queuedInfo } end,
        }
        PNC.Network.ClientState.colonyManagement.building = { queue = {
            { id = "work:queued", status = "BLOCKED", blueprint = {
                objectInfoName = "QueuedWall", nSprite = 1,
                x = 12, y = 10, z = 0,
            } },
        } }
        local collisionValid, collisionReason, _, collisionRegion,
            conflictingOrder = Policy.ValidateCurrentFootprint({ levels = {
                [0] = { rows = { [10] = { 11, 12 } } },
            } })
        T.falsy(collisionValid, "overlapping queued blueprint was accepted")
        T.equal(collisionReason, "BUILD_TARGET_ALREADY_QUEUED",
            "queued blueprint collision returned the wrong reason")
        T.truthy(collisionRegion and collisionRegion.levels[0]
            and collisionRegion.levels[0].rows[10],
            "collision did not identify the overlapping tiles")
        T.equal(conflictingOrder.id, "work:queued",
            "collision did not identify the conflicting order")
    end)

    T.test("building_placement_settlement_source", function()
        -- Placement validity used to resolve the settlement from the colony-management
        -- projection only. The Base window polls its own lighter projection, so a
        -- session that had not refreshed management rejected every tile as outside the
        -- base, making placement impossible with nothing in the log.
        -- uses shared kernel T
        local insideBase = true

        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function() return insideBase end,
                containsPoint = function() return insideBase end,
                countTiles = function() return 1 end,
                normalize = function(region) return region end,
            }
        end
        package.preload["PNC/Core/Settlement/PNC_BuildingFootprint"] = function()
            return { ForEachTile = function() end, FromCursor = function() return {} end }
        end
        package.preload["PNC/Core/Settlement/PNC_BuildingQueueCollision"] = function()
            return { Find = function() return nil, nil end }
        end

        local region = { levels = { [0] = { rows = { [10] = { 10, 12 } } } } }
        PNC = { Network = { ClientState = {
            colonyBase = { settlement = { id = "base:1",
                geometry = { region = region } } },
        } } }

        local Policy = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingPlacementPolicy.lua")

        -- Management projection is empty; the base projection carries the geometry.
        local settlement = Policy.CurrentSettlement()
        T.truthy(settlement ~= nil,
            "settlement is not resolved from the base projection")
        T.equal(settlement.id, "base:1", "the base projection settlement is used")
        local valid, reason = Policy.ValidateCurrentPoint(10, 10, 0)
        T.truthy(valid, "a tile inside the base territory is placeable")
        T.falsy(reason, "a placeable tile reports no failure reason")

        -- Management wins when it is populated.
        PNC.Network.ClientState.colonyManagement = { settlement = { id = "base:2",
            geometry = { region = region } } }
        T.equal(Policy.CurrentSettlement().id, "base:2",
            "management projection takes precedence when present")

        -- Neither projection: report the missing base instead of silently refusing.
        insideBase = false
        PNC.Network.ClientState.colonyManagement = nil
        PNC.Network.ClientState.colonyBase = nil
        T.falsy(Policy.CurrentSettlement() ~= nil,
            "missing projections resolve to no settlement")
        valid, reason = Policy.ValidateCurrentPoint(10, 10, 0)
        T.falsy(valid, "no settlement means no placement")
        T.equal(reason, "BUILD_BASE_UNAVAILABLE",
            "missing settlement reports an actionable reason")
    end)

    T.test("building_placement", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local function derive()
            local class = {}
            function class:derive()
                return derive()
            end
            function class:new(character, info, nSprite, containers)
                return setmetatable({ character = character, info = info,
                    nSprite = nSprite, containers = containers }, { __index = class })
            end
            return class
        end

        ISBaseObject = nil
        ISBuildingObject = nil
        ISBuildIsoEntity = nil
        ISInventoryPaneContextMenu = {
            getContainers = function() return { "player-container" } end,
        }
        package.preload["ISBaseObject"] = function()
            ISBaseObject = {}
            return ISBaseObject
        end
        package.preload["BuildingObjects/ISBuildingObject"] = function()
            ISBuildingObject = derive()
            return ISBuildingObject
        end
        package.preload["BuildingObjects/ISBuildIsoEntity"] = function()
            if not ISBuildingObject then error("building base was not loaded") end
            ISBuildIsoEntity = ISBuildingObject:derive("ISBuildIsoEntity")
            return ISBuildIsoEntity
        end
        -- The production game has this vanilla class loaded by the build menu before
        -- the colony UI opens. Seed the same native path for this focused smoke test.
        ISBuildIsoEntity = derive()

        local character = {
            getPlayerNum = function() return 0 end,
        }
        local cell = {}
        function cell:setDrag(cursor)
            self.drag = cursor
        end
        function cell:getDrag()
            return self.drag
        end

        getSpecificPlayer = function() return character end
        getCell = function() return cell end
        PNC = {
            BuildRecipeCatalog = {
                Get = function()
                    return { nativeObjectInfo = {} }
                end,
            },
            Core = { LogWarn = function() end },
        }

        local Placement = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingPlacement.lua")
        local window = {}
        local ok, reason = Placement.Begin(window, {
            recipeKey = "TestWall", objectInfoName = "TestWall",
        })
        T.equal(ok, true, "placement creates a world cursor")
        T.falsy(reason, "placement has no failure reason")
        T.truthy(window.buildPlacement, "placement cursor is retained by the window")
        T.equal(cell:getDrag(), window.buildPlacement,
            "placement cursor is registered with IsoCell")
        T.equal(window.buildPlacement.containers[1], "player-container",
            "native placement receives vanilla crafting containers")

        -- A repeated BUILD/PLACE click must not restart the live cursor: tearing the
        -- cursor down and rebuilding it is what made the placement overlay flash.
        local firstCursor = window.buildPlacement
        local repeatOk = Placement.Begin(window, {
            recipeKey = "TestWall", objectInfoName = "TestWall",
        })
        T.equal(repeatOk, true, "repeated placement click reports success")
        T.equal(window.buildPlacement, firstCursor,
            "repeated placement click keeps the live cursor")
        T.equal(cell:getDrag(), firstCursor,
            "repeated placement click keeps the IsoCell drag state")

        -- A different object still restarts the placement with a fresh cursor.
        local switchOk = Placement.Begin(window, {
            recipeKey = "TestDoor", objectInfoName = "TestDoor",
        })
        T.equal(switchOk, true, "switching objects restarts placement")
        T.truthy(window.buildPlacement ~= firstCursor,
            "switching objects creates a new cursor")

        Placement.Cancel(window)
        T.falsy(window.buildPlacement, "cancel clears the placement cursor")
        T.falsy(cell:getDrag(), "cancel clears the IsoCell drag state")

        local placementControls
        package.preload[
            "PNC/UI/Base/PNC_BaseBuildingPlacementModal"
        ] = function()
            return { Open = function(options) placementControls = options end }
        end
        PNC.FacilityBuildUI = {
            Reopen = function() end,
        }
        local facilityWindow = {}
        local facilityOk = Placement.Begin(facilityWindow, {
            recipeKey = "TestWorkstation", objectInfoName = "TestWall",
            facilityDefinitionId = "primitive_furnace",
            facilityBaseId = "base-1", facilityExpectedRevision = 2,
        })
        T.equal(facilityOk, true, "facility placement creates the native cursor")
        T.truthy(placementControls,
            "facility placement opens the rotate/back placement controls")
        Placement.Cancel(facilityWindow)
        T.falsy(facilityWindow.buildPlacement,
            "facility placement back path clears the native cursor")
    end)

    T.test("building_queue_actions", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local calls = {}
        PNC = { Client = {
            RequestColonyAction = function(action, options)
                calls[#calls + 1] = { action = action, options = options }
                return true, "sent"
            end,
        } }

        local Actions = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingQueueActions.lua")
        local order = { id = "work:queue-action", status = "BLOCKED" }
        local window = { snapshot = { building = { queue = { order } } } }

        T.truthy(Actions.RequestCancel(window, order),
            "building cancellation request was not sent")
        T.equal(calls[1].action, "work_cancel",
            "building cancellation used the wrong action")
        T.equal(calls[1].options.requestId, order.id,
            "building cancellation did not preserve the work identity")
        T.falsy(Actions.CanCancel(window, order),
            "pending building cancellation remained clickable")
        T.equal(Actions.ActionLabel(window, order), "CANCELLING...",
            "pending building cancellation did not expose its state")

        window.snapshot.actionResult = {
            action = "work_cancel", requestId = order.id,
            ok = false, reason = "CLEANUP_FAILED",
        }
        Actions.Reconcile(window, window.snapshot, { order })
        T.truthy(Actions.CanCancel(window, order),
            "failed building cancellation did not become retryable")
        T.equal(Actions.ActionLabel(window, order), "RETRY CANCEL",
            "failed building cancellation did not expose retry feedback")

        T.truthy(Actions.RequestCancel(window, order),
            "failed building cancellation could not be retried")
        T.equal(Actions.ActionLabel(window, order), "CANCELLING...",
            "retry did not return the row to pending state")
    end)

    T.test("building_queue_collision", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" } })

        local tile = { getSpriteName = function() return "wide_wall" end }
        local face = {
            getzLayers = function() return 1 end,
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
            getTileInfo = function() return tile end,
        }
        local info = { getFace = function() return face end }

        local Collision = T.load("ProjectHoomans", "shared",
            "PNC/Core/Settlement/PNC_BuildingQueueCollision.lua")
        local candidate = Collision.FootprintForBlueprint({
            objectInfoName = "WideWall", nSprite = 1, x = 10, y = 10, z = 0,
        }, info)
        local resolver = function() return info end

        local conflict, overlap = Collision.Find(candidate, {
            { id = "work:blocked", status = "BLOCKED", blueprint = {
                objectInfoName = "WideWall", nSprite = 1,
                x = 11, y = 10, z = 0,
            } },
        }, resolver)
        T.truthy(conflict, "overlapping multi-tile blueprint was not detected")
        T.equal(conflict.id, "work:blocked",
            "collision returned the wrong queued blueprint")
        T.truthy(overlap, "collision did not return its intersecting footprint")

        local completed = Collision.Find(candidate, {
            { id = "work:done", status = "COMPLETED", blueprint = {
                objectInfoName = "WideWall", nSprite = 1,
                x = 11, y = 10, z = 0,
            } },
        }, resolver)
        T.falsy(completed, "completed blueprint still blocked placement")
    end)

    T.test("building_queue_overlay", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local events
        events = {
            OnPreUIDraw = { Add = function(callback) events.render = callback end },
            OnMainMenuEnter = { Add = function(callback) events.reset = callback end },
        }
        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return events
        end

        PNC = { BuildRecipeCatalog = {} }
        local Overlay = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingQueueOverlay.lua")
        Overlay.Reset()

        local queue = {
            { id = "queued", status = "QUEUED", displayName = "Wall", percent = 0,
                blueprint = { objectInfoName = "Wall", x = 10, y = 11, z = 0 } },
            { id = "working", status = "WORKING", displayName = "Door", percent = 50,
                blueprint = { objectInfoName = "Door", x = 12, y = 11, z = 0 } },
            { id = "done", status = "COMPLETED", displayName = "Floor", percent = 100,
                blueprint = { objectInfoName = "Floor", x = 14, y = 11, z = 0 } },
        }

        Overlay.SetQueue(queue)
        T.equal(#Overlay.queue, 2, "overlay excludes completed buildings")
        T.falsy(Overlay.IsEnabled(), "queue overlay starts hidden")
        T.truthy(Overlay.Toggle(queue), "queue overlay toggles on")
        T.truthy(Overlay.IsEnabled(), "queue overlay reports visible")
        T.falsy(Overlay.Toggle(queue), "queue overlay toggles off")
        T.falsy(Overlay.IsEnabled(), "queue overlay reports hidden")

        Overlay.SetQueue({ queue[1] })
        T.equal(#Overlay.queue, 1, "queue overlay refreshes from latest snapshot")
        T.equal(Overlay.queue[1].id, "queued", "queue overlay retains order identity")
        T.truthy(events.render, "queue overlay registers a world draw callback")
        T.truthy(events.reset, "queue overlay registers a reset callback")
    end)
end)

return T.finish("settlement_facilities.settlement_facilities_alpha")
