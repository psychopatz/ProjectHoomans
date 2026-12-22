-- Consolidated ProjectHoomans domain test suite: factions_communities/factions_communities_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("factions_communities.factions_communities_alpha", function()
    T.test("abstract_group_map_layer", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "Layers/PNC_MapLayer_AbstractGroups.lua"

        package.preload["ISUI/Maps/ISWorldMap"] = function() return true end
        ISWorldMap = {}
        UIFont = { Small = "small" }

        local registered, requests = nil, 0
        local receivedAt = 2000
        -- Marker coordinates the layer asked the map to project.
        local positions = {}
        PNC = {
            MapRawEntityDebug = { ShowRawEntities = false },
            Core = { Now = function() return receivedAt end },
            MapDisplay = {
                AreBasesVisible = function() return true end,
                AreNamesVisible = function() return true end,
            },
            MapLayers = { Register = function(id, definition)
                registered = { id = id, definition = definition }
                return true
            end },
            Client = {
                CanUseDebug = function() return true end,
                RequestDirectorDebug = function()
                    requests = requests + 1
                    return true
                end,
            },
            Network = { ClientState = {
                directorDebugAuthorized = true,
                lastDirectorDebugReceiveAt = receivedAt,
                directorDebug = { groups = { {
                    id = "agroup_population_map", groupType = "LOOTER",
                    memberIds = { "npc_1", "npc_2", "npc_3" },
                    factionId = "faction_population_map", mission = "SCAVENGE",
                    state = "IDLE", location = { x = 100, y = 120, z = 0 },
                } } },
            } },
        }

        local worldHour = 100
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHour end }
        end

        T.load(FILE)
        T.truthy(registered and registered.id == "pnc_abstract_groups",
            "abstract group layer was not registered")
        T.truthy(registered.definition.order > 90,
            "group markers should render above community geometry")
        T.truthy(registered.definition.isVisible() == false,
            "raw group overlay must be hidden by default")
        PNC.MapRawEntityDebug.ShowRawEntities = true

        local rectangles, labels, hover = {}, {}, {}
        local map = {
            width = 600, height = 500,
            mapAPI = {
                worldToUIX = function(_, x) positions[#positions + 1] = x return x end,
                worldToUIY = function(_, _, y) return y end,
            },
            getMouseX = function() return 100 end,
            getMouseY = function() return 120 end,
            drawRect = function(_, ...) rectangles[#rectangles + 1] = { ... } end,
            drawRectBorder = function() end,
            drawTextCentre = function(_, value) labels[#labels + 1] = value end,
            drawText = function(_, value) hover[#hover + 1] = value end,
        }
        registered.definition.render(map)
        T.truthy(requests == 1, "map layer did not refresh Director data")
        T.truthy(#rectangles >= 2, "group marker and hover card were not rendered")
        T.truthy(labels[1] == "LOOTER", "group archetype label was not rendered")
        T.truthy(hover[2] == "Members: 3", "group hover population was not rendered")
        T.truthy(rectangles[1][6] == 1 and rectangles[1][7] == 0.22,
            "looter group did not use hostile map color")

        local layer = PNC.AbstractGroupMapLayer
        local ClientState = PNC.Network.ClientState

        -- A non-traveling group keeps its confirmed position exactly.
        T.truthy(layer.TrackCount == 0,
            "idle group must not allocate an interpolation track")
        T.near(layer.MarkerPosition(ClientState.directorDebug.groups[1]), 100, 1e-9,
            "idle group marker must stay at the confirmed location")

        -- Interpolation ------------------------------------------------------------

        local GROUP = {
            id = "agroup_mobile_map", groupType = "WANDERER",
            factionId = "faction_mobile_map", mission = "SCAVENGE",
            state = "TRAVELING",
            stateStartedAt = 100, stateEndsAt = 110,
            groupStateStartedAt = 100, groupStateEndsAt = 110,
            location = { x = 0, y = 0, z = 0 },
            targetLocation = { x = 200, y = 400, z = 0 },
            mobile = { active = true, presence = "abstract",
                debugState = "en_route" },
        }

        local function publish(group, at, received)
            worldHour = at
            receivedAt = received or receivedAt + 1
            ClientState.directorDebug.groups[1] = group
            ClientState.lastDirectorDebugReceiveAt = receivedAt
        end

        -- Give the snapshot a fresh receive stamp so the layer rebuilds tracks.
        worldHour = 100
        receivedAt = receivedAt + 1
        ClientState.directorDebug.groups[1] = GROUP
        ClientState.lastDirectorDebugReceiveAt = receivedAt
        positions = {}
        registered.definition.render(map)

        T.truthy(layer.TrackCount == 1, "traveling group should hold one track")
        T.near(layer.MarkerPosition(GROUP), 0, 1e-9,
            "marker must start at the origin")

        -- Mid-leg: a fresh snapshot arriving at hour 105 lets the marker glide
        -- strictly between origin and target.
        publish(GROUP, 105)
        registered.definition.render(map)
        T.truthy(layer.TrackCount == 1, "track must survive a mid-leg snapshot")
        local midX = layer.MarkerPosition(GROUP)
        T.truthy(midX > 0 and midX < 200,
            "mid-leg marker must be interpolated, got " .. tostring(midX))
        T.near(midX, 100, 1e-9, "mid-leg eased midpoint")
        T.near(select(2, layer.MarkerPosition(GROUP)), 200, 1e-9,
            "mid-leg y must be interpolated")

        -- The render pass must project the interpolated coordinate, not the raw one.
        positions = {}
        registered.definition.render(map)
        T.truthy(#positions > 0, "render did not project any group")
        T.truthy(positions[1] > 0 and positions[1] < 200,
            "render must draw the interpolated x, got " .. tostring(positions[1]))

        -- A stale snapshot must not let the marker run past what the server confirmed:
        -- the world clock moving on cannot push the marker toward the target until the
        -- next snapshot actually arrives.
        worldHour = 109
        local stale = layer.MarkerPosition(GROUP)
        T.near(stale, midX, 1e-9,
            "stale snapshot must pin the marker to the confirmed hour")
        T.truthy(stale <= midX + 1e-9,
            "marker must never run ahead of the last confirmed observation")

        -- Arrival: back to the confirmed target, and the track is retired.
        worldHour = 111
        receivedAt = receivedAt + 1
        ClientState.lastDirectorDebugReceiveAt = receivedAt
        ClientState.directorDebug.groups[1] = {
            id = "agroup_mobile_map", groupType = "WANDERER",
            state = "ARRIVED", location = { x = 200, y = 400, z = 0 },
        }
        registered.definition.render(map)
        T.near(layer.MarkerPosition(ClientState.directorDebug.groups[1]), 200, 1e-9,
            "arrived marker must sit on the confirmed target")
        T.truthy(layer.TrackCount == 0, "arrived group track must be retired")

        -- Live groups stay authoritative and are never interpolated.
        worldHour = 100
        receivedAt = receivedAt + 1
        ClientState.lastDirectorDebugReceiveAt = receivedAt
        ClientState.directorDebug.groups[1] = {
            id = "agroup_live_map", groupType = "WANDERER",
            state = "TRAVELING",
            groupStateStartedAt = 100, groupStateEndsAt = 110,
            location = { x = 0, y = 0, z = 0 },
            targetLocation = { x = 200, y = 400, z = 0 },
            mobile = { active = true, presence = "live" },
        }
        registered.definition.render(map)
        T.truthy(layer.TrackCount == 0, "live group must not be interpolated")
        T.near(layer.MarkerPosition(ClientState.directorDebug.groups[1]), 0, 1e-9,
            "live group marker must use its authoritative position")

        -- Tracks are released when the layer stops being visible.
        ClientState.directorDebug.groups[1] = GROUP
        worldHour = 100
        receivedAt = receivedAt + 1
        ClientState.lastDirectorDebugReceiveAt = receivedAt
        registered.definition.render(map)
        T.truthy(layer.TrackCount == 1, "track should be rebuilt")
        PNC.MapRawEntityDebug.ShowRawEntities = false
        registered.definition.render(map)
        T.truthy(layer.TrackCount == 0,
            "hiding the overlay must release interpolation state")
    end)

    T.test("base_territory_anchor", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
        local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"

        local function region(x1, y1, x2, y2)
            local rows = {}
            for y = y1, y2 do rows[y] = { x1, x2 } end
            return { levels = { [0] = { rows = rows } } }
        end

        local current = region(0, 0, 4, 4)
        T.truthy(Zones.register({ id = "base-zone-anchor-smoke",
            ownerType = "projecthoomans.base", ownerId = "base-anchor-smoke",
            type = "base", geometry = current }), "base zone registration")

        local facilities = {
            facility = {
                id = "facility-anchor-smoke", constructionRegion = region(0, 0, 0, 0),
                componentIds = {},
            },
            component_facility = {
                id = "facility-component-anchor-smoke",
                constructionRegion = region(1, 1, 1, 1),
                componentIds = { component = true },
            },
        }
        local components = {
            component = {
                id = "component-anchor-smoke", facilityId = "facility-component-anchor-smoke",
                kind = "region", role = "storage.stockpile", region = region(0, 0, 0, 0),
            },
        }
        local nodes = {
            node = { id = "node-anchor-smoke", x = 0, y = 0, z = 0 },
        }

        PNC = {
            BaseValidationService = {
                Internal = {
                    Result = function(ok, reason, details)
                        return { ok = ok == true, reason = reason, details = details }
                    end,
                },
                ProjectFootprint = function(value) return value end,
            },
            SettlementDefinitions = {
                GetTerritoryCapacity = function() return 100 end,
            },
            SettlementRepository = {
                GetFacility = function(id) return facilities[id] end,
                GetComponent = function(id) return components[id] end,
                GetStockpileNode = function(id) return nodes[id] end,
            },
            WorkRepository = { State = { byId = {} } },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Settlement/BaseValidationService/PNC_BaseValidationService_Territory.lua")
        local Validation = PNC.BaseValidationService

        local function baseWith(facilityIds, stockpileNodeIds)
            return {
                id = "base-anchor-smoke", baseZoneId = "base-zone-anchor-smoke",
                hqLevel = 1, barricadeCount = 0,
                facilityIds = facilityIds or {},
                stockpileNodeIds = stockpileNodeIds or {},
            }
        end

        local facilityCheck = Validation.CanChange(
            baseWith({ facility = true }), current, region(0, 0, 0, 0), "REMOVE")
        T.falsy(facilityCheck.ok, "facility footprint cannot be shrunk away")
        T.equal(facilityCheck.reason, "OUTSIDE_BASE", "facility anchor reason")
        T.equal(facilityCheck.details.anchorType, "facility",
            "facility anchor type")

        local componentCheck = Validation.CanChange(
            baseWith({ component_facility = true }), current,
            region(0, 0, 0, 0), "REMOVE")
        T.falsy(componentCheck.ok, "facility component cannot be shrunk away")
        T.equal(componentCheck.details.anchorType, "facility_component",
            "facility component anchor type")

        local nodeCheck = Validation.CanChange(
            baseWith({}, { node = true }), current, region(0, 0, 0, 0), "REMOVE")
        T.falsy(nodeCheck.ok, "storage access node cannot be shrunk away")
        T.equal(nodeCheck.details.anchorType, "stockpile_node",
            "storage node anchor type")

        PNC.WorkRepository.State.byId = {
            ["reconstruct-anchor-smoke"] = {
                id = "reconstruct-anchor-smoke", baseId = "base-anchor-smoke",
                operation = "RECONSTRUCT", status = "RECONSTRUCTING",
                payload = { change = { action = "set", component = {
                    id = "pending-component-anchor-smoke", kind = "region",
                    role = "storage.stockpile", region = region(0, 0, 0, 0),
                } } },
            },
        }
        local pendingCheck = Validation.CanChange(
            baseWith(), current, region(0, 0, 0, 0), "REMOVE")
        T.falsy(pendingCheck.ok, "pending reconstruction footprint can be stranded")
        T.equal(pendingCheck.details.anchorType, "pending_component",
            "pending reconstruction anchor type")

        PNC.BuildingServiceInternal = {
            FootprintForBlueprint = function() return region(0, 0, 0, 0) end,
        }
        PNC.WorkRepository.State.byId = {
            ["order-anchor-smoke"] = {
                id = "order-anchor-smoke", baseId = "base-anchor-smoke",
                operation = "BUILD_OBJECT", status = "WAITING_FOR_WORKER",
                payload = { blueprint = { x = 0, y = 0, z = 0 } },
            },
        }
        local orderCheck = Validation.CanChange(
            baseWith(), current, region(0, 0, 0, 0), "REMOVE")
        T.falsy(orderCheck.ok, "queued building footprint cannot be shrunk away")
        T.equal(orderCheck.details.anchorType, "building_order",
            "queued building anchor type")

        PNC.WorkRepository.State.byId["order-anchor-smoke"].status = "COMPLETED"
        local completedOrderCheck = Validation.CanChange(
            baseWith(), current, region(0, 0, 0, 0), "REMOVE")
        T.truthy(completedOrderCheck.ok, "completed building is no longer an anchor")
    end)

    T.test("command_hub_base_territory", function()
        -- uses shared kernel T
        local GridRegion = {
            countTiles = function(region)
                return tonumber(region and region.tileCount) or 0
            end,
            union = function(a, b)
                return {
                    tileCount = (tonumber(a and a.tileCount) or 0)
                        + (tonumber(b and b.tileCount) or 0),
                }
            end,
            subtract = function(a, b)
                return {
                    tileCount = math.max(0,
                        (tonumber(a and a.tileCount) or 0)
                        - (tonumber(b and b.tileCount) or 0)),
                }
            end,
        }

        local selectorOptions
        local createRequest
        local expandRequest
        local baseSnapshot = {}

        package.preload["PNC/UI/Shared/PNC_ColonyUIShared"] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                SettlementReason = function(reason) return tostring(reason or "") end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return GridRegion
        end
        package.preload["PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"] = function()
            return {
                EmptyRegion = function() return { tileCount = 0 } end,
                BaseRegion = function(window) return window.baseRegion end,
                Footprint = function(region) return region end,
                ValidateConnected = function(region)
                    return GridRegion.countTiles(region) > 0
                end,
                OpenSelector = function(_, options)
                    selectorOptions = options
                    return options
                end,
            }
        end

        PNC = {
            CommandHub = {},
            SettlementDefinitions = { STARTING_TERRITORY = 270 },
            ColonyManagementClient = {
                ReadSnapshot = function()
                    return { snapshot = baseSnapshot }
                end,
                ReadBaseSnapshot = function()
                    return { snapshot = baseSnapshot }
                end,
            },
            Client = {
                RequestCreateBase = function(options)
                    createRequest = options
                    return true, "sent", "create-request-1"
                end,
                RequestExpandBase = function(options)
                    expandRequest = options
                    return true, "sent", "expand-request-1"
                end,
            },
        }

        getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end

        local Territory = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_BaseTerritoryActions.lua")

        local window = {}
        baseSnapshot = {
            colony = { id = "colony-old", factionID = "faction-old" },
        }
        local selector = Territory.Begin(window, "create")
        T.truthy(selector, "create territory selector did not open")
        T.equal(selectorOptions.debugLabel, "base_territory_create",
            "create selector is missing its Command Hub identity")

        baseSnapshot.colony = { id = "colony-new", factionID = "faction-new" }
        T.truthy(selectorOptions.onConfirm({ tileCount = 12 }),
            "create selector rejected a valid request")
        T.equal(createRequest.colonyId, "colony-new",
            "create request used the stale colony id captured at selector open")
        T.equal(createRequest.factionId, "faction-new",
            "create request used the stale faction captured at selector open")
        T.equal(window.baseTerritoryRequestID, "create-request-1",
            "create request id was not retained for the async result")

        T.truthy(Territory.ApplyResult(window, {
            actionResult = {
                action = "base_create", requestId = "create-request-1", ok = true,
            },
        }), "create result was not applied to the Base status surface")
        T.falsy(Territory.ApplyResult(window, {
            actionResult = {
                action = "base_create", requestId = "create-request-1", ok = true,
            },
        }), "the same territory result was applied twice")

        baseSnapshot = {
            colony = { id = "colony-new", factionID = "faction-new" },
            settlement = {
                id = "base-1", revision = 1,
                geometry = { tileCount = 20 },
                territory = { territoryCapacity = 100 },
            },
        }
        selector = Territory.Begin(window, "expand")
        T.truthy(selector, "expand territory selector did not open")
        baseSnapshot.settlement.revision = 7
        T.truthy(selectorOptions.onConfirm({ tileCount = 3 }),
            "expand selector rejected a valid request")
        T.equal(expandRequest.baseId, "base-1",
            "expand request lost the current base id")
        T.equal(expandRequest.expectedRevision, 7,
            "expand request used the stale revision captured at selector open")
        T.equal(window.baseTerritoryRequestID, "expand-request-1",
            "expand request id was not retained for the async result")
    end)

    T.test("communities_foundation", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function tableSize(value)
            local count = 0
            for _, _ in pairs(value or {}) do
                count = count + 1
            end
            return count
        end

        local function validatePersistedValue(value, seen)
            local kind = type(value)
            if kind == "nil" or kind == "string"
                or kind == "number" or kind == "boolean"
            then
                if kind == "number"
                    and (
                        value ~= value
                        or value == math.huge
                        or value == -math.huge
                    )
                then
                    error("non-finite community value")
                end
                return
            end
            if kind ~= "table" or getmetatable(value) ~= nil then
                error("unsafe community value: " .. kind)
            end
            seen = seen or {}
            if seen[value] then error("community persistence cycle") end
            seen[value] = true
            for key, child in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe community key")
                end
                validatePersistedValue(child, seen)
            end
            seen[value] = nil
        end

        local globalData = {}
        local worldHour = 200

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function ZombRand() return 9 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionEmblems"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityProfiles.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        local FactionTypes = PNC.FactionTypes
        local CommunityTypes = PNC.CommunityTypes
        local CommunityMath = PNC.CommunityMath

        local dirty = {}
        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            record.recordRevision =
                (tonumber(record.recordRevision) or 0) + 1
            dirty[record.id] = true
            return true
        end

        local function newNPC(id)
            local record = {
                id = id,
                name = id,
                alive = true,
                tacticalClass = "colonist",
                affiliation = FactionTypes.NewAffiliation(),
                recordRevision = 0,
                presenceRevision = 7,
                social = {
                    revision = 8,
                    relationships = {
                        keep = { revision = 9 },
                    },
                    conduct = { revision = 10 },
                },
                x = 100,
                y = 100,
                z = 0,
            }
            PNC.Registry.Data[id] = record
            return record
        end

        -- Pure defaults, normalization, bounds, and geometry.
        local empty = CommunityTypes.NewRegistry()
        T.equal(empty.schemaVersion, 2, "community registry schema")
        T.equal(empty.revision, 0, "community registry revision")
        T.equal(tableSize(empty.byID), 0, "community registry empty")
        T.equal(tableSize(empty.sitesByID), 0,
            "community site registry empty")
        local settledDefaults =
            CommunityTypes.BuildCreationDefaults("settled", "settler")
        T.equal(settledDefaults.radius, 35, "settled radius")
        T.equal(settledDefaults.capacity.population, 12,
            "settled population capacity")
        T.equal(settledDefaults.security, 35,
            "settler security adjustment")
        T.equal(settledDefaults.capacity.storage, 120,
            "settler storage adjustment")
        local campedDefaults =
            CommunityTypes.BuildCreationDefaults("camped", "refugee")
        T.equal(campedDefaults.radius, 15, "camp radius")
        T.equal(campedDefaults.capacity.population, 8,
            "camp population capacity")
        T.equal(campedDefaults.morale, -10,
            "refugee camp morale adjustment")

        local normalized = CommunityTypes.NewCommunity({
            id = "community_bounds",
            factionID = "faction_bounds",
            name = "Bounds",
            mode = "settled",
            status = "invalid",
            home = {
                x = 10,
                y = 20,
                z = 99,
                radius = 999,
            },
            capacity = {
                population = 999,
                beds = -5,
                storage = 999999,
            },
            security = 999,
            morale = -999,
            supplies = { food = 99999999, tools = -1 },
        })
        T.equal(normalized.status, "inactive",
            "invalid status normalized")
        T.equal(normalized.home.z, 32, "z clamps")
        T.equal(normalized.home.radius, 200, "radius clamps")
        T.equal(normalized.capacity.population, 500,
            "population capacity clamps")
        T.equal(normalized.capacity.beds, 0, "beds clamp")
        T.equal(normalized.capacity.storage, 100000,
            "storage clamps")
        T.equal(normalized.security, 100, "security clamps")
        T.equal(normalized.morale, -100, "morale clamps")
        T.equal(normalized.supplies.food, 1000000,
            "supply upper clamp")
        T.equal(normalized.supplies.tools, 0,
            "supply lower clamp")
        local area = CommunityTypes.NewCommunity({
            id = "community_area",
            factionID = "faction_area",
            name = "Area",
            mode = "settled",
            status = "active",
            home = { x = 0, y = 0, z = 0, radius = 10 },
        })
        T.equal(
            CommunityMath.GetDistanceFromHome(area, 6, 8, 0),
            10,
            "distance helper"
        )
        T.truthy(
            CommunityMath.IsInsideHomeArea(area, 6, 8, 0),
            "inside home"
        )
        T.falsy(
            CommunityMath.IsInsideHomeArea(area, 0, 0, 1),
            "different floor outside"
        )
        T.truthy(CommunityTypes.AreEqual(
            CommunityTypes.NormalizeRegistry(
                CommunityTypes.NormalizeRegistry({ byID = {} })
            ),
            CommunityTypes.NormalizeRegistry({ byID = {} })
        ), "normalization idempotent")

        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Communities/PNC_CommunityService.lua")
        T.load(SERVER .. "Communities/PNC_CommunityValidation.lua")
        PNC.Factions.Load()
        PNC.Communities.Load()

        local factionIDs = {
            "faction_settlers",
            "faction_refugees",
        }
        local factionIndex = 0
        PNC.Factions.IDGenerator = function()
            factionIndex = factionIndex + 1
            return factionIDs[factionIndex]
        end
        local ok, _, settlers = PNC.Factions.Create({
            name = "Settlers",
            archetypeID = "settler",
            createdAt = worldHour,
        })
        T.truthy(ok, "create settler faction")
        local _, _, refugees = PNC.Factions.Create({
            name = "Refugees",
            archetypeID = "refugee",
            createdAt = worldHour,
        })

        -- IDs are authority-generated, collision checked, and never name-derived.
        local communityIDs = {
            "community_collision",
            "community_collision",
            "community_farm",
            "community_camp",
        }
        local communityIndex = 0
        PNC.Communities.IDGenerator = function()
            communityIndex = communityIndex + 1
            return communityIDs[communityIndex]
                or "community_extra_" .. tostring(communityIndex)
        end
        ok, _, area = PNC.Communities.Create({
            factionID = settlers.id,
            name = "Riverside Farm",
            mode = "settled",
            home = { x = 100, y = 100, z = 0 },
            createdAt = worldHour,
        })
        T.truthy(ok, "create settlement")
        T.equal(area.id, "community_collision",
            "first community ID")
        ok, _, area = PNC.Communities.Create({
            factionID = settlers.id,
            name = "Hill Farm",
            mode = "settled",
            home = { x = 140, y = 100, z = 0 },
        })
        T.truthy(ok, "same faction second community")
        T.equal(area.id, "community_farm",
            "community collision skipped")
        local farmID = area.id
        local _, _, camp = PNC.Communities.Create({
            factionID = refugees.id,
            name = "Highway Camp",
            mode = "camped",
            home = { x = 300, y = 300, z = 0 },
        })
        local campID = camp.id
        local farmSite = {
            kind = "building",
            home = { x = 140, y = 100, z = 0, radius = 12 },
            bounds = {
                minX = 134, minY = 94,
                maxX = 146, maxY = 106,
                minZ = 0, maxZ = 0,
            },
        }
        farmSite.id = PNC.Communities.BuildSiteID(farmSite)
        T.truthy(PNC.Communities.ReserveSite(
            farmID, farmSite, worldHour
        ), "reserve building site")
        T.equal(PNC.Communities.GetSite(
            farmSite.id
        ).occupantCommunityID, farmID,
            "site occupancy stored")
        local campSite = {
            kind = "radius",
            home = { x = 300, y = 300, z = 0, radius = 15 },
            bounds = {
                minX = 285, minY = 285,
                maxX = 315, maxY = 315,
                minZ = 0, maxZ = 0,
            },
        }
        campSite.id = PNC.Communities.BuildSiteID(campSite)
        T.truthy(PNC.Communities.ReserveSite(
            campID, campSite, worldHour
        ), "reserve camp site")
        T.equal(#PNC.Communities.GetForFaction(settlers.id), 2,
            "multiple communities per faction")
        T.equal(#PNC.Communities.GetForFaction(refugees.id), 1,
            "refugee camp indexed")
        T.falsy(PNC.Communities.Create({
            factionID = "faction_missing",
            name = "Invalid",
            mode = "settled",
            home = { x = 0, y = 0, z = 0 },
        }), "valid faction required")
        T.falsy(PNC.Communities.Create({
            factionID = settlers.id,
            name = "Invalid",
            mode = "mobile",
            home = { x = 0, y = 0, z = 0 },
        }), "invalid mode rejected")

        -- Membership requires matching faction and remains independent of other data.
        local alice = newNPC("npc_alice")
        local bob = newNPC("npc_bob")
        local outsider = newNPC("npc_outsider")
        local firstCommunityID = "community_collision"
        T.truthy(PNC.Factions.AddNPC(settlers.id, alice.id, {}),
            "alice joins settlers")
        T.truthy(PNC.Factions.AddNPC(settlers.id, bob.id, {}),
            "bob joins settlers")
        T.truthy(PNC.Factions.AddNPC(refugees.id, outsider.id, {}),
            "outsider joins refugees")
        T.truthy(PNC.Communities.AddNPC(
            firstCommunityID,
            bob.id,
            { communityRole = "resident", joinedAt = 200 }
        ), "bob joins first community")
        local alicePresence = alice.presenceRevision
        local aliceSocial = alice.social.revision
        local aliceRelationship =
            alice.social.relationships.keep.revision
        local aliceConduct = alice.social.conduct.revision
        local factionRelationRevision =
            PNC.Factions.Get(settlers.id).revision
        local beforeRecord = alice.recordRevision
        ok = PNC.Communities.AddNPC(farmID, alice.id, {
            communityRole = "guard",
            joinedAt = 201,
        })
        T.truthy(ok, "community assignment")
        T.equal(alice.affiliation.communityID, farmID,
            "community affiliation stored")
        T.equal(alice.affiliation.communityRole, "guard",
            "community role")
        T.equal(alice.recordRevision, beforeRecord + 1,
            "membership record revision")
        T.equal(alice.presenceRevision, alicePresence,
            "membership presence unchanged")
        T.equal(alice.social.revision, aliceSocial,
            "membership social unchanged")
        T.equal(alice.social.relationships.keep.revision,
            aliceRelationship, "relationship unchanged")
        T.equal(alice.social.conduct.revision, aliceConduct,
            "conduct unchanged")
        T.equal(PNC.Factions.Get(settlers.id).revision,
            factionRelationRevision, "faction revision unchanged")
        T.falsy(PNC.Communities.AddNPC(
            farmID, outsider.id, {}
        ), "owning faction required")
        T.falsy(PNC.Communities.AddNPC(
            firstCommunityID, alice.id, {}
        ), "one current community")

        -- Transfer is atomic inside one faction and rejects cross-faction transfer.
        local beforeRegistry =
            PNC.Communities.Registry.revision
        ok = PNC.Communities.TransferNPC(
            alice.id,
            firstCommunityID,
            { worldAgeHours = 202 }
        )
        T.truthy(ok, "same-faction community transfer")
        T.equal(alice.affiliation.communityID,
            firstCommunityID, "transfer destination")
        T.equal(PNC.Communities.Registry.revision,
            beforeRegistry + 1, "one registry transfer revision")
        T.falsy(PNC.Communities.TransferNPC(
            alice.id,
            campID,
            {}
        ), "cross-faction community transfer rejected")

        -- Leadership, removal, death, and abstract presence.
        T.falsy(PNC.Communities.SetLeader(
            firstCommunityID,
            outsider.id,
            203
        ), "leader must be member")
        T.truthy(PNC.Communities.SetLeader(
            firstCommunityID,
            alice.id,
            203
        ), "set community leader")
        T.equal(PNC.Communities.Get(
            firstCommunityID
        ).leaderNPCID, alice.id, "leader persisted")
        alice.presenceState = "abstract"
        T.equal(alice.affiliation.communityID,
            firstCommunityID, "abstract membership retained")
        alice.alive = false
        T.truthy(PNC.Communities.OnNPCDeath(alice.id),
            "community death reconciliation")
        T.equal(alice.affiliation.communityID, nil,
            "death clears active membership")
        T.equal(PNC.Communities.Get(
            firstCommunityID
        ).leaderNPCID, nil, "death clears leadership")
        T.equal(PNC.Communities.Get(
            firstCommunityID
        ).currentPopulation, 1, "death updates population")
        alice.alive = true
        T.truthy(PNC.Communities.AddNPC(
            firstCommunityID,
            alice.id,
            { communityRole = "resident" }
        ), "re-add alice")

        -- Supplies are atomic and bounded; insufficient removal fails.
        local communityRevision =
            PNC.Communities.Get(firstCommunityID).revision
        T.truthy(PNC.Communities.AddSupply(
            firstCommunityID, "food", 10
        ), "add supply")
        T.equal(PNC.Communities.GetSupply(
            firstCommunityID, "food"
        ), 10, "supply read")
        T.falsy(PNC.Communities.RemoveSupply(
            firstCommunityID, "food", 11
        ), "insufficient supply rejects")
        T.equal(PNC.Communities.GetSupply(
            firstCommunityID, "food"
        ), 10, "failed removal atomic")
        T.truthy(PNC.Communities.RemoveSupply(
            firstCommunityID, "food", 4
        ), "remove supply")
        T.equal(PNC.Communities.GetSupply(
            firstCommunityID, "food"
        ), 6, "supply removal")
        T.truthy(PNC.Communities.SetSupply(
            firstCommunityID, "food", 99999999
        ), "supply setter clamps")
        T.equal(PNC.Communities.GetSupply(
            firstCommunityID, "food"
        ), 1000000, "supply setter upper bound")
        T.truthy(PNC.Communities.Get(
            firstCommunityID
        ).revision > communityRevision, "supply revises community")

        -- Reads and identical setters are revision-neutral copies.
        local readCopy = PNC.Communities.Get(firstCommunityID)
        readCopy.name = "mutated"
        T.equal(PNC.Communities.Get(
            firstCommunityID
        ).name, "Riverside Farm", "read returns copy")
        local readRevision = PNC.Communities.Registry.revision
        PNC.Communities.List()
        PNC.Communities.GetForFaction(settlers.id)
        T.equal(PNC.Communities.Registry.revision,
            readRevision, "pure reads unchanged")
        local currentSecurity =
            PNC.Communities.Get(firstCommunityID).security
        T.falsy(PNC.Communities.SetSecurity(
            firstCommunityID,
            currentSecurity
        ), "identical setter unchanged")
        T.equal(PNC.Communities.Registry.revision,
            readRevision, "identical setter revision")

        -- Faction removal clears placement without changing unrelated revisions.
        local socialBeforeRemoval = alice.social.revision
        local presenceBeforeRemoval = alice.presenceRevision
        T.truthy(PNC.Factions.RemoveNPC(
            settlers.id,
            alice.id,
            "removed",
            210
        ), "faction removal")
        T.equal(alice.affiliation.communityID, nil,
            "faction removal clears community")
        T.equal(PNC.Communities.Get(
            firstCommunityID
        ).memberIDs[alice.id], nil,
            "faction removal clears member index")
        T.equal(alice.social.revision, socialBeforeRemoval,
            "faction removal social unchanged")
        T.equal(alice.presenceRevision, presenceBeforeRemoval,
            "faction removal presence unchanged")

        -- Faction archive and destroy retire owned community records.
        T.truthy(PNC.Communities.TransferNPC(
            bob.id,
            farmID,
            {
                communityRole = "worker",
                worldAgeHours = 219,
            }
        ), "bob community assignment")
        T.truthy(PNC.Factions.Archive(
            settlers.id,
            "community_test",
            220
        ), "archive owning faction")
        for _, community in ipairs(
            PNC.Communities.GetForFaction(settlers.id)
        ) do
            T.equal(community.status, "archived",
                "owned community archived")
            T.equal(community.leaderNPCID, nil,
                "archived community leader clear")
            T.equal(tableSize(community.memberIDs), 0,
                "archived community members clear")
        end

        -- Wiped communities release their sites for reuse; a stable player-character
        -- claim prevents later occupation without persisting an IsoPlayer.
        T.truthy(PNC.Communities.AddNPC(
            campID,
            outsider.id,
            { communityRole = "resident" }
        ), "outsider occupies camp")
        outsider.alive = false
        local wiped, wipedReason =
            PNC.Communities.OnNPCDeath(outsider.id)
        T.truthy(wiped, "wipeout reconciles")
        T.equal(wipedReason, "community_wiped_out",
            "last death destroys community")
        T.equal(PNC.Communities.Get(campID).status,
            "destroyed", "wiped community destroyed")
        T.equal(PNC.Communities.GetSite(campSite.id).status,
            "vacant", "wiped site released")
        local _, _, replacement = PNC.Communities.Create({
            factionID = refugees.id,
            name = "Replacement Camp",
            mode = "camped",
            home = campSite.home,
            createdAt = 222,
        })
        T.truthy(PNC.Communities.ReserveSite(
            replacement.id,
            campSite,
            222
        ), "vacant site reoccupied")
        T.truthy(PNC.Communities.Destroy(
            replacement.id,
            "claim_test",
            223
        ), "replacement releases site")
        local playerKey = PNC.EntityRef.ForPlayerIdentity(
            "Patrick",
            "char_site_test"
        )
        T.truthy(PNC.Communities.ClaimSite(
            campSite.id,
            playerKey,
            224
        ), "player character claims site")
        T.equal(PNC.Communities.GetSite(
            campSite.id
        ).claimantKey, playerKey,
            "stable claimant stored")
        local _, _, blockedCommunity = PNC.Communities.Create({
            factionID = refugees.id,
            name = "Blocked Camp",
            mode = "camped",
            home = campSite.home,
            createdAt = 225,
        })
        local reserved, reserveReason =
            PNC.Communities.ReserveSite(
                blockedCommunity.id,
                campSite,
                225
            )
        T.falsy(reserved, "claimed site cannot be occupied")
        T.equal(reserveReason, "site_claimed",
            "claim blocks occupation specifically")
        outsider.alive = true
        T.equal(bob.affiliation.communityID, nil,
            "faction archive clears community affiliation")
        T.truthy(PNC.Factions.Destroy(
            settlers.id,
            "community_test_destroy",
            221
        ), "destroy owning faction")
        for _, community in ipairs(
            PNC.Communities.GetForFaction(settlers.id)
        ) do
            T.equal(community.status, "destroyed",
                "owned community destroyed")
        end

        -- Migration is deterministic, creates no community, and clears partial refs.
        local oldAffiliation = FactionTypes.NormalizeAffiliation({
            schemaVersion = 1,
            factionID = refugees.id,
            membershipStatus = "member",
            role = "civilian",
            rank = "member",
        })
        T.equal(oldAffiliation.schemaVersion, 2,
            "affiliation migrates to V2")
        T.equal(oldAffiliation.communityID, nil,
            "old affiliation gets no invented community")
        T.equal(oldAffiliation.communityRole, "resident",
            "old affiliation default community role")
        local migratedRegistry =
            CommunityTypes.NormalizeRegistry({})
        T.equal(tableSize(migratedRegistry.byID), 0,
            "migration creates empty community registry")
        T.truthy(CommunityTypes.AreEqual(
            migratedRegistry,
            CommunityTypes.NormalizeRegistry(migratedRegistry)
        ), "community migration idempotent")

        local communitySnapshot = CommunityTypes.NormalizeRegistry(
            PNC.Core.DeepCopy(PNC.Communities.Registry)
        )
        validatePersistedValue(communitySnapshot)
        local partial = newNPC("npc_partial_reference")
        partial.affiliation = FactionTypes.NormalizeAffiliation({
            factionID = refugees.id,
            membershipStatus = "member",
            role = "civilian",
            rank = "member",
            communityID = "community_missing",
            communityRole = "worker",
            communityJoinedAt = 190,
        })
        local partialPresence = partial.presenceRevision
        PNC.Communities.Registry = CommunityTypes.NewRegistry()
        PNC.Communities.Loaded = false
        T.truthy(PNC.Communities.LoadRaw(communitySnapshot),
            "community snapshot reloads")
        T.equal(partial.affiliation.communityID, "community_missing",
            "detached snapshot load does not run live-world reconciliation")
        T.equal(partial.presenceRevision, partialPresence,
            "detached snapshot load leaves presence revision")
        T.equal(PNC.Communities.Get(campID).name,
            "Highway Camp", "community compatibility view rebuilds")
        PNC.Communities.Internal.reconcileNPCReferences()
        T.equal(partial.affiliation.communityID, nil,
            "live-world reconciliation clears missing community reference")

        -- Deterministic index rebuild and invariant detection/repair.
        local campRecord = PNC.Communities.Registry.byID[campID]
        campRecord.memberIDs.ghost = true
        PNC.Communities.Registry.byFaction = {}
        local invalid = PNC.CommunityValidation.ValidateRegistry()
        T.falsy(invalid.ok, "validator detects invalid indexes")
        T.truthy(PNC.CommunityValidation.RepairIndexes(),
            "index repair changes invalid indexes")
        local repaired = PNC.CommunityValidation.ValidateRegistry()
        T.truthy(repaired.ok, "index repair restores invariants")
        T.falsy(PNC.CommunityValidation.RepairIndexes(),
            "correct rebuild unchanged")

        -- Debug data is primitive-only and does not expose complete NPC records.
        T.load(SERVER .. "Communities/PNC_CommunityDebug.lua")
        local snapshot = PNC.CommunityDebug.BuildSnapshot(
            campID,
            refugees.id,
            outsider.id
        )
        validatePersistedValue(snapshot)
        T.equal(snapshot.selectedNPC.inventory, nil,
            "debug excludes inventory")
        T.truthy(snapshot.selectedNPC.presenceRevision ~= nil,
            "debug includes presence evidence")
        validatePersistedValue(PNC.Communities.Registry)
    end)

    T.test("community_debug_model", function()
        -- uses shared kernel T
        local CLIENT =
            T.path("ProjectHoomans", "client", "PNC/")

        function getText(key) return key end

        PNC = {}
        T.load(
            CLIENT
                .. "UI/Communities/PNC_CommunityDebugModel.lua"
        )

        local snapshot = {
            registry = {
                schemaVersion = 1,
                revision = 5,
                count = 1,
            },
            communities = {
                {
                    id = "community_test",
                    factionID = "faction_test",
                    name = "Test Farm",
                    mode = "settled",
                    status = "active",
                    home = { x = 10, y = 20, z = 0, radius = 35 },
                    leaderNPCID = "npc_test",
                    currentPopulation = 1,
                    populationCapacity = 12,
                    overcrowded = false,
                    capacity = { beds = 8, storage = 120 },
                    security = 35,
                    morale = 2,
                    supplies = {
                        food = 10,
                        medicine = 2,
                        ammunition = 0,
                        tools = 1,
                        materials = 3,
                    },
                    revision = 4,
                },
            },
            factions = {
                {
                    id = "faction_test",
                    name = "Test Settlers",
                    archetypeID = "settler",
                    status = "active",
                },
            },
            roster = {
                {
                    id = "npc_test",
                    name = "Test NPC",
                    communityID = "community_test",
                    communityName = "Test Farm",
                    communityRole = "guard",
                },
            },
            selectedCommunity = nil,
            selectedNPC = {
                id = "npc_test",
                name = "Test NPC",
                x = 11,
                y = 20,
                z = 0,
                communityID = "community_test",
                communityRole = "guard",
                insideHome = true,
                distanceFromHome = 1,
                affiliationRevision = 2,
                recordRevision = 3,
                presenceRevision = 7,
            },
            supplyCategories = {
                "food", "medicine", "ammunition", "tools", "materials",
            },
        }
        snapshot.selectedCommunity = snapshot.communities[1]

        local communities =
            PNC.CommunityDebugModel.BuildCommunityItems(snapshot)
        T.equal(#communities, 1, "community item count")
        T.contains(communities[1].detail, "settled/active",
            "community list detail")
        local factions =
            PNC.CommunityDebugModel.BuildFactionItems(snapshot)
        T.equal(#factions, 1, "faction item count")

        local mobileFactionSnapshot = {
            factions = {
                {
                    id = "faction_mobile",
                    name = "Road Raiders",
                    archetypeID = "looter",
                    status = "active",
                    mobile = {
                        active = true,
                        controlMode = "strategic",
                        pathMode = "player",
                        target = {
                            kind = "player_base",
                            baseID = "base_player",
                        },
                    },
                },
            },
            selectedFactionID = "faction_mobile",
            mobileGroups = {},
            mobileCounts = {
                road_roaming = 1,
                street_roaming = 0,
                en_route = 2,
                arrival_pending = 0,
            },
        }
        mobileFactionSnapshot.mobileGroups[1] =
            mobileFactionSnapshot.factions[1]
        local mobileItems =
            PNC.CommunityDebugModel.BuildFactionItems(
                mobileFactionSnapshot
            )
        T.contains(mobileItems[1].detail,
            "strategic/player-base=base_player",
            "mobile faction list detail")
        T.contains(mobileItems[1].detail,
            "STREET ROAMING",
            "mobile faction lifecycle detail")
        local mobileRows = PNC.CommunityDebugModel.BuildRows(
            mobileFactionSnapshot,
            true,
            nil
        )
        local mobileText = {}
        for _, item in ipairs(mobileRows) do
            mobileText[#mobileText + 1] = item.label .. "=" .. item.value
        end
        T.contains(table.concat(mobileText, "\n"),
            "Mobile control=strategic / path=player",
            "mobile control debug row")
        T.contains(table.concat(mobileText, "\n"),
            "Mobile states=road=1 street=0 en_route=2 pending=0",
            "mobile lifecycle aggregate row")
        T.contains(table.concat(mobileText, "\n"),
            "Mobile types=looter:strategic",
            "mobile type debug row")
        local npcs = PNC.CommunityDebugModel.BuildNPCItems(snapshot)
        T.contains(npcs[1].detail, "guard", "NPC role detail")
        local rows = PNC.CommunityDebugModel.BuildRows(
            snapshot,
            true,
            nil
        )
        local values = {}
        for _, item in ipairs(rows) do
            values[#values + 1] = item.label .. "=" .. item.value
        end
        local formatted = table.concat(values, "\n")
        T.contains(formatted, "Test Farm", "selected community")
        T.contains(formatted, "1/12", "population capacity")
        T.contains(formatted, "distance 1.0", "containment distance")
        T.contains(formatted, "presence=7", "presence revision")
        local denied = PNC.CommunityDebugModel.BuildRows(
            snapshot,
            false,
            "not_authorized"
        )
        T.equal(#denied, 1, "unauthorized model row")
        T.contains(denied[1].value, "not_authorized",
            "authorization reason")

        -- The overlay controller requests snapshots and toggles settings only; it has
        -- no service or persistent registry reference.
        local requested = 0
        local visible = false
        PNC.Core = { Now = function() return 2000 end }
        PNC.Network = {
            ClientState = {
                communityDebug = {
                    npcDiagnostics = {
                        { id = "npc_test", communityID = "community_test" },
                    },
                },
            },
        }
        PNC.Client = {
            RequestCommunityDebug = function()
                requested = requested + 1
                return true
            end,
        }
        PNC.Nameplates = {
            IsCommunityDebugEnabled = function() return visible end,
            SetCommunityDebugEnabled = function(value)
                visible = value == true
                return visible
            end,
            ToggleCommunityDebug = function()
                visible = not visible
                return visible
            end,
        }
        T.load(
            CLIENT
                .. "UI/Communities/PNC_CommunityDebugOverlay.lua"
        )
        T.equal(PNC.CommunityDebugOverlay.Toggle(), true,
            "overlay toggles on")
        T.equal(requested, 1, "overlay requests diagnostic")
        T.equal(
            PNC.CommunityDebugOverlay.GetNPCDiagnostic(
                "npc_test"
            ).communityID,
            "community_test",
            "overlay diagnostic lookup"
        )
        T.equal(PNC.CommunityDebugOverlay.Toggle(), false,
            "overlay toggles off")
        PNC.MapDisplay = {
            AreBasesVisible = function() return true end,
        }
        T.equal(PNC.CommunityDebugOverlay.Update(true), true,
            "map bases request diagnostics independently")
        T.equal(requested, 2,
            "map bases generated a sanitized request")
    end)

    T.test("community_director", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function tableSize(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local worldHour = 500
        local globalData = {}

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function ZombRand() return 13 end
        function getCell() return nil end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        PNC.Const = {
            PRESENCE_ABSTRACT = "abstract",
            PRESENCE_LIVE = "live",
            ORDER_ROAM = "roam",
            ROAM_MODE_AREA = "area",
        }
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionNameGenerator.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionEmblems"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityProfiles.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Registry = { Data = {} }
        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            record.recordRevision =
                (tonumber(record.recordRevision) or 0) + 1
            return true
        end

        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Communities/PNC_CommunityService.lua")
        T.load(SERVER .. "Communities/PNC_CommunitySiteResolver.lua")

        local npcSequence = 0
        PNC.Presence = {
            Abstract = function(record)
                record.presenceState = "abstract"
                return true
            end,
        }
        PNC.API = {}
        function PNC.API.Spawn(spec, _prepare)
            npcSequence = npcSequence + 1
            local id = "npc_director_" .. tostring(npcSequence)
            local record = {
                id = id,
                name = "Director NPC " .. tostring(npcSequence),
                alive = true,
                tacticalClass = spec.tacticalClass,
                recruited = false,
                ownerUsername = nil,
                ownerOnlineID = nil,
                x = spec.x,
                y = spec.y,
                z = spec.z,
                presenceState = "abstract",
                presenceRevision = 0,
                recordRevision = 0,
                affiliation = PNC.FactionTypes.NewAffiliation(),
                runtime = {},
                spawnRequestedLive = spec.forceLive == true,
            }
            PNC.Registry.Data[id] = record
            local added = PNC.Factions.AddNPC(
                spec.factionID,
                id,
                {
                    membershipStatus = spec.membershipStatus,
                    role = spec.factionRole,
                    joinedAt = spec.factionJoinedAt,
                }
            )
            if not added then
                PNC.Registry.Data[id] = nil
                return nil
            end
            return record
        end
        function PNC.API.Despawn(id, _options)
            PNC.Registry.Data[id] = nil
            return true
        end

        T.load(SERVER .. "Communities/PNC_CommunityDirector.lua")
        PNC.Factions.Load()
        PNC.Communities.Load()

        PNC.Factions.IDGenerator =
            function() return "faction_director" end
        PNC.Communities.IDGenerator =
            function() return "community_director" end

        local ok, _, faction = PNC.Factions.Create({
            name = "Unloaded Looter Group",
            archetypeID = "looter",
            createdAt = worldHour,
        })
        T.truthy(ok, "faction created")

        local primitiveSite = {
            kind = "building",
            home = {
                x = 10000,
                y = 12000,
                z = 0,
                radius = 14,
            },
            bounds = {
                minX = 9994,
                minY = 11994,
                maxX = 10006,
                maxY = 12006,
                minZ = 0,
                maxZ = 0,
            },
        }

        local result
        ok, _, result =
            PNC.CommunityDirector.GenerateForFaction(
                faction.id,
                {
                    siteSpec = primitiveSite,
                    groupSize = 4,
                    presenceMode = "live",
                    worldAgeHours = worldHour,
                    debug = true,
                }
            )
        T.truthy(ok, "unloaded group generated")
        T.equal(result.createdCount, 4, "four generated")
        T.equal(result.liveCount, 0, "unloaded live defers")
        T.equal(result.abstractCount, 4,
            "unloaded group remains abstract")
        T.equal(result.siteLoaded, false, "site unloaded")
        T.truthy(PNC.CommunityTypes.IsValidSiteID(
            result.siteID
        ), "site ID generated from primitives")

        local community = PNC.Communities.Get(
            result.communityID
        )
        T.equal(community.currentPopulation, 4,
            "community population")
        T.equal(community.site.status, "occupied",
            "site occupied")
        T.truthy(string.find(
            community.name,
            faction.name,
            1,
            true
        ), "community name retains faction identity")
        T.equal(community.leaderNPCID, result.npcIDs[1],
            "community leader generated")
        T.equal(PNC.Factions.Get(
            faction.id
        ).leaderNPCID, result.npcIDs[1],
            "faction leader generated")

        for _, npcID in ipairs(result.npcIDs) do
            local record = PNC.Registry.Get(npcID)
            T.equal(record.presenceState, "abstract",
                "persistent abstract record")
            T.equal(record.spawnRequestedLive, false,
                "unloaded site never force-materializes")
            T.equal(record.affiliation.factionID, faction.id,
                "faction membership")
            T.equal(record.affiliation.communityID,
                community.id, "community membership")
            T.equal(record.tacticalClass, "neutral",
                "tactical class preserved")
        end
        T.equal(
            PNC.Registry.Get(result.npcIDs[2]).affiliation.role,
            "raider",
            "looter group receives archetype role"
        )
        T.equal(
            PNC.Registry.Get(result.npcIDs[3]).affiliation.role,
            "enforcer",
            "looter group receives second archetype role"
        )

        -- A second generation reuses the existing community and site.
        local second
        ok, _, second =
            PNC.CommunityDirector.GenerateForFaction(
                faction.id,
                {
                    siteSpec = primitiveSite,
                    groupSize = 2,
                    presenceMode = "abstract",
                    worldAgeHours = worldHour + 1,
                }
            )
        T.truthy(ok, "existing community group generated")
        T.equal(second.communityID, community.id,
            "existing community reused")
        T.equal(second.siteID, result.siteID,
            "existing site reused")
        T.equal(PNC.Communities.Get(
            community.id
        ).currentPopulation, 6,
            "population expands")

        -- The final death retires the community and releases the building record.
        local allIDs = {}
        for id, _ in pairs(PNC.Registry.Data) do
            allIDs[#allIDs + 1] = id
        end
        table.sort(allIDs, function(a, b) return a < b end)
        for _, npcID in ipairs(allIDs) do
            local record = PNC.Registry.Get(npcID)
            record.alive = false
            T.truthy(PNC.Communities.OnNPCDeath(npcID),
                "death reconciles")
        end
        T.equal(PNC.Communities.Get(
            community.id
        ).status, "destroyed", "group wiped")
        T.equal(PNC.Communities.GetSite(
            result.siteID
        ).status, "vacant", "site released")
        T.equal(tableSize(
            PNC.Communities.Get(community.id).memberIDs
        ), 0, "retired membership cleared")
    end)

    T.test("community_excursion_participant", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/Factions/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/Communities/")

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local at = 10
        local handlers = {}
        local travelRequests = {}
        local events = {}
        local followOwned = false
        local factions = {}
        local communities = {}
        local registry = {}

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return at end }
        end

        PNC = {
            Core = {
                DeepCopy = copy,
                IsAuthority = function() return true end,
                LogWarn = function() end,
            },
            FactionConstants = {
                ID_MAX_LENGTH = 192,
                TAG_VALUE_MAX_LENGTH = 192,
                EXCURSION_SCHEMA_VERSION = 1,
                EXCURSION_STATE_AT_HOME = "AT_HOME",
                EXCURSION_STATE_PREPARING = "PREPARING",
                EXCURSION_STATE_OUTBOUND = "OUTBOUND",
                EXCURSION_STATE_VISITING = "VISITING",
                EXCURSION_STATE_RETURNING_HOME = "RETURNING_HOME",
                EXCURSION_STATE_FAILED = "FAILED",
                EXCURSION_STATES = {
                    AT_HOME = true,
                    PREPARING = true,
                    OUTBOUND = true,
                    VISITING = true,
                    RETURNING_HOME = true,
                    FAILED = true,
                },
                EXCURSION_MAX_PARTICIPANTS = 24,
                EXCURSION_MAX_ITINERARY = 16,
                EXCURSION_MAX_PURPOSE_LENGTH = 96,
                EXCURSION_MAX_REASON_LENGTH = 128,
                EXCURSION_MAX_INTENT_LENGTH = 96,
                MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL = "general",
                MOBILE_SETTLEMENT_VISIT_INTENT_COMMERCIAL = "commercial",
                MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH = 96,
            },
            FactionTypes = {},
        }
        PNC.FactionTypes.Internal = {}
        T.load(SHARED .. "PNC_FactionTypes.lua")

        local homeCommunity = {
            id = "community_m10d_generic_home",
            factionID = "faction_m10d_generic",
            status = "active",
            siteID = "site_m10d_generic_home",
            home = { x = 10, y = 10, z = 0, radius = 12 },
        }
        local destinationCommunity = {
            id = "community_m10d_generic_destination",
            factionID = "faction_m10d_generic_destination",
            status = "active",
            siteID = "site_m10d_generic_destination",
            home = { x = 100, y = 100, z = 0, radius = 12 },
        }
        local hostileCommunity = {
            id = "community_m10d_generic_hostile",
            factionID = "faction_m10d_generic_hostile",
            status = "active",
            siteID = "site_m10d_generic_hostile",
            home = { x = 200, y = 200, z = 0, radius = 12 },
        }
        local faction = {
            id = homeCommunity.factionID,
            status = "active",
            revision = 1,
            memberIDs = { npc_m10d_generic = true },
        }
        local npc = {
            id = "npc_m10d_generic",
            alive = true,
            x = 10,
            y = 10,
            affiliation = {
                factionID = faction.id,
                communityID = homeCommunity.id,
                membershipStatus = "member",
            },
            runtime = {},
        }
        factions[faction.id] = faction
        communities[homeCommunity.id] = homeCommunity
        communities[destinationCommunity.id] = destinationCommunity
        communities[hostileCommunity.id] = hostileCommunity
        registry[npc.id] = npc

        PNC.Factions = {
            Registry = { byID = factions },
            EnsureLoaded = function() end,
            IsMember = function(factionID, npcID)
                return factions[factionID]
                    and factions[factionID].memberIDs[npcID] == true
            end,
            Repository = {
                GetRecord = function(factionID) return factions[factionID] end,
                MarkChanged = function(record)
                    record.revision = (tonumber(record.revision) or 0) + 1
                end,
            },
        }
        PNC.Communities = {
            Get = function(communityID) return communities[communityID] end,
        }
        PNC.Registry = {
            Get = function(npcID) return registry[npcID] end,
        }
        PNC.MobileSettlementVisitService = {
            IsSettlementVisitEligible = function(_, target)
                return target and target.communityID == destinationCommunity.id,
                    target and target.communityID == destinationCommunity.id
                        and "eligible" or "destination_rejected"
            end,
        }
        PNC.Travel = {
            Arrivals = {
                StrictActionTypes = {},
                RegisterHandler = function(actionType, handler)
                    handlers[actionType] = handler
                    return true
                end,
            },
            Service = {
                IsFollowOwned = function() return followOwned end,
            },
        }
        PNC.API = {
            Travel = {
                Start = function(npcID, request)
                    travelRequests[#travelRequests + 1] = {
                        npcID = npcID,
                        request = copy(request),
                    }
                    npc.travel = {
                        state = "planned",
                        request = copy(request),
                    }
                    return {
                        journeyId = "journey_m10d_generic_" .. tostring(#travelRequests),
                        destination = copy(request.destination),
                        arrivalAction = copy(request.arrivalAction),
                        arrivedWorldHour = at,
                    }, "travel_started"
                end,
            },
        }
        PNC.HoomansWorldView = {
            WorldAgeHours = function() return at end,
            Emit = function(name, payload)
                events[#events + 1] = { name = name, payload = copy(payload) }
            end,
        }

        T.load(SERVER .. "PNC_CommunityExcursionService.lua")
        local Service = PNC.CommunityExcursionService
        local Constants = PNC.FactionConstants
        T.truthy(handlers.community_excursion_settlement,
            "generic settlement arrival handler is registered")
        T.truthy(handlers.community_excursion_home,
            "generic exact-home arrival handler is registered")

        local target = {
            kind = "settlement",
            communityID = destinationCommunity.id,
            locationID = "location_m10d_generic_destination",
            x = destinationCommunity.home.x,
            y = destinationCommunity.home.y,
            z = 0,
        }
        local started, startReason = Service.BeginParticipantExcursion({
            homeFactionID = faction.id,
            homeCommunityID = homeCommunity.id,
            participants = { npc.id },
            purpose = "commercial",
            visitIntent = "commercial",
            publicReason = "trading run",
            destination = target,
            itinerary = { target },
            expectedReturnAt = at + 12,
        }, at)
        T.truthy(started, startReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_OUTBOUND,
            "participant excursion reaches outbound")
        T.falsy(faction.mobile, "generic participant excursion does not make faction mobile")
        T.equal(npc.affiliation.factionID, faction.id,
            "participant keeps original faction membership")
        T.equal(npc.affiliation.communityID, homeCommunity.id,
            "participant keeps original home community membership")
        T.equal(#travelRequests, 1, "Hoomans starts one abstract participant journey")
        T.equal(travelRequests[1].request.arrivalAction.intent, "commercial",
            "generic travel carries the extensible visit intent")
        local homeFactionStatus = Service.GetSocialStatus(faction.id, {
            factionID = faction.id,
        })
        T.equal(homeFactionStatus.state, Constants.EXCURSION_STATE_OUTBOUND,
            "social status exposes authoritative outbound state")
        T.equal(homeFactionStatus.status, "away",
            "social status exposes the semantic away fact")
        T.equal(homeFactionStatus.phase, Constants.EXCURSION_STATE_OUTBOUND,
            "social status keeps the authoritative phase")
        T.equal(homeFactionStatus.locationState, "away",
            "social status exposes the away location state")
        T.equal(homeFactionStatus.publicReason, "trading run",
            "social status exposes the bounded public reason")
        T.truthy(homeFactionStatus.destinationKnown,
            "home faction can know the rough destination")
        T.equal(homeFactionStatus.destination.communityID,
            destinationCommunity.id, "authorized social view exposes rough destination")
        local semanticContext = Service.GetSemanticContext(faction.id, {
            factionID = faction.id,
        })
        T.equal(semanticContext.status, "away",
            "semantic context can answer the local trader-location question")
        T.equal(semanticContext.destinationCommunityID,
            destinationCommunity.id,
            "semantic context consumes the authoritative rough destination")
        local absences = Service.GetCommunityAbsences(homeCommunity.id, {
            factionID = faction.id,
        }, 4)
        T.equal(#absences, 1,
            "community absence projection includes the temporary traveler")
        T.equal(absences[1].factionID, faction.id,
            "community absence projection retains generic faction identity")
        local outsiderStatus = Service.GetSocialStatus(faction.id, {
            factionID = "faction_m10d_outsider",
        })
        T.falsy(outsiderStatus.destinationKnown,
            "outsider social view does not learn the route")
        T.falsy(outsiderStatus.destination,
            "outsider social view hides the destination")
        T.falsy(outsiderStatus.expectedReturnAt,
            "outsider social view hides the expected return")

        npc.travel = nil
        local arrived, arrivalReason = handlers.community_excursion_settlement(
            npc,
            {
                destination = copy(travelRequests[1].request.destination),
                arrivedWorldHour = at + 12,
            },
            copy(travelRequests[1].request.arrivalAction)
        )
        T.truthy(arrived, arrivalReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_VISITING,
            "generic arrival enters temporary visit without admission")
        T.equal(Service.GetNPCSocialStatus(npc.id, { factionID = faction.id }).state,
            Constants.EXCURSION_STATE_VISITING,
            "NPC social status projects the visiting phase")
        T.equal(npc.affiliation.factionID, faction.id,
            "commercial visit never transfers faction membership")
        T.equal(npc.affiliation.communityID, homeCommunity.id,
            "commercial visit never transfers community membership")

        -- Persist/reload the visiting record, then let the bounded reconciler start
        -- the exact-home leg. This is the same durable state the world director uses.
        faction.excursion = copy(faction.excursion)
        at = 30
        local processed = Service.ReconcileAll(at, 1)
        T.equal(processed, 1, "reconciliation processes a persisted visit")
        T.equal(Service.Get(faction.id).state,
            Constants.EXCURSION_STATE_RETURNING_HOME,
            "visit expiry starts the exact-home return")
        T.equal(#travelRequests, 2, "reconciliation starts one return journey")
        T.equal(travelRequests[2].request.arrivalAction.destinationCommunityID,
            homeCommunity.id, "return journey targets the exact home community")
        T.equal(Service.GetSocialStatus(faction.id, { factionID = faction.id }).state,
            Constants.EXCURSION_STATE_RETURNING_HOME,
            "social status exposes the returning phase")
        faction.excursion = copy(faction.excursion)
        T.equal(Service.ReconcileAll(at, 1), 1,
            "save/reload reconciliation sees the returning phase")
        T.equal(Service.Get(faction.id).state,
            Constants.EXCURSION_STATE_RETURNING_HOME,
            "return reload does not select an alternate settlement")

        npc.travel = nil
        local returned, returnReason = handlers.community_excursion_home(
            npc,
            {
                destination = copy(travelRequests[2].request.destination),
                arrivedWorldHour = at + 1,
            },
            copy(travelRequests[2].request.arrivalAction)
        )
        T.truthy(returned, returnReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_AT_HOME,
            "exact-home arrival restores at-home state")
        T.equal(Service.ResolveHome(faction.id).id, homeCommunity.id,
            "home resolver remains exact after return")

        local evaluatorCalls = 0
        T.truthy(Service.RegisterRequestEvaluator("commercial", function(
            request, submittedAt, context
        )
            evaluatorCalls = evaluatorCalls + 1
            T.equal(request.visitIntent, "commercial",
                "request seam preserves the generic visit intent")
            T.equal(submittedAt, at + 2,
                "request seam preserves the authoritative submission time")
            T.equal(context.relationshipState, "friendly",
                "request evaluator receives bounded relationship context")
            return { status = "deferred", reason = "awaiting_ai_review" }
        end), "request evaluator registers")
        local requestResult, requestReason = Service.SubmitRequest({
            homeFactionID = faction.id,
            requesterFactionID = "faction_m10d_requester",
            purpose = "commercial",
            visitIntent = "commercial",
            destination = target,
        }, at + 2, { relationshipState = "friendly" })
        T.truthy(requestResult, requestReason)
        T.equal(requestReason, "deferred",
            "request seam returns an AI-evaluable deferred decision")
        T.equal(requestResult.status, "deferred",
            "request seam preserves evaluator status")
        T.equal(evaluatorCalls, 1, "request evaluator runs once")
        T.equal(#travelRequests, 2,
            "request submission never commands a direct journey")
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_AT_HOME,
            "request submission leaves the excursion lifecycle unchanged")

        -- Invalid/hostile destination handling becomes a bounded failure and can
        -- retry through preparation without deleting the member or teleporting it.
        local hostileTarget = {
            kind = "settlement",
            communityID = hostileCommunity.id,
            locationID = "location_m10d_generic_hostile",
            x = hostileCommunity.home.x,
            y = hostileCommunity.home.y,
            z = 0,
        }
        local failedStart, failedStartReason = Service.BeginParticipantExcursion({
            homeFactionID = faction.id,
            homeCommunityID = homeCommunity.id,
            participants = { npc.id },
            purpose = "commercial",
            visitIntent = "commercial",
            destination = hostileTarget,
            itinerary = { hostileTarget },
            expectedReturnAt = at + 12,
        }, at + 3)
        T.truthy(failedStart, failedStartReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_OUTBOUND,
            "invalid destination test reaches the normal outbound phase")
        local failedTravel = copy(travelRequests[#travelRequests].request)
        npc.travel = nil
        local failedArrival, failedArrivalReason = handlers.community_excursion_settlement(
            npc,
            {
                destination = copy(failedTravel.destination),
                arrivedWorldHour = at + 4,
            },
            copy(failedTravel.arrivalAction)
        )
        T.truthy(failedArrival, failedArrivalReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_FAILED,
            "invalid destination becomes an explicit failure")
        T.equal(Service.Get(faction.id).failure.code, "destination_rejected",
            "failure preserves the Hoomans safety reason")
        local retryOK, retryReason = Service.Retry(faction.id, at + 5, {
            participants = { npc.id },
            itinerary = { target },
        })
        T.truthy(retryOK, retryReason)
        T.equal(Service.Get(faction.id).state, Constants.EXCURSION_STATE_PREPARING,
            "failed excursion retries through generic preparation")
        T.truthy(Service.SetPhase(faction.id, Constants.EXCURSION_STATE_AT_HOME,
            nil, at + 6), "failure fixture returns to home without teleporting")

        -- The generic safety gate rejects both player-following and protected work.
        followOwned = true
        local followOK, followReason = Service.CanParticipantDepart(
            faction.id, npc.id)
        T.falsy(followOK, "Follow Player prevents generic departure")
        T.equal(followReason, "FOLLOWING_PLAYER", "follow guard is diagnostic")
        followOwned = false
        npc.orderSpec = { kind = "work" }
        local workOK, workReason = Service.CanParticipantDepart(faction.id, npc.id)
        T.falsy(workOK, "protected work prevents generic departure")
        T.equal(workReason, "PROTECTED_TASK", "protected task is diagnostic")
        npc.orderSpec = nil

        T.truthy(#events >= 4, "generic phase changes emit lifecycle notifications")
    end)

    T.test("community_excursion", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/Factions/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/Communities/")

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local at = 10
        local events = {}
        local warnings = {}
        local factions = {}
        local communities = {}
        local registry = {}

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return at end }
        end

        PNC = {
            Core = {
                DeepCopy = copy,
                IsAuthority = function() return true end,
                LogWarn = function(message) warnings[#warnings + 1] = message end,
            },
            FactionConstants = {
                ID_MAX_LENGTH = 192,
                TAG_VALUE_MAX_LENGTH = 192,
                EXCURSION_SCHEMA_VERSION = 1,
                EXCURSION_STATE_AT_HOME = "AT_HOME",
                EXCURSION_STATE_PREPARING = "PREPARING",
                EXCURSION_STATE_OUTBOUND = "OUTBOUND",
                EXCURSION_STATE_VISITING = "VISITING",
                EXCURSION_STATE_RETURNING_HOME = "RETURNING_HOME",
                EXCURSION_STATE_FAILED = "FAILED",
                EXCURSION_STATES = {
                    AT_HOME = true,
                    PREPARING = true,
                    OUTBOUND = true,
                    VISITING = true,
                    RETURNING_HOME = true,
                    FAILED = true,
                },
                EXCURSION_MAX_PARTICIPANTS = 24,
                EXCURSION_MAX_ITINERARY = 16,
                EXCURSION_MAX_PURPOSE_LENGTH = 96,
                EXCURSION_MAX_REASON_LENGTH = 128,
            },
            FactionTypes = {},
        }

        PNC.FactionTypes.Internal = {}
        T.load(SHARED .. "PNC_FactionTypes.lua")

        local faction = {
            id = "faction_home",
            status = "active",
            revision = 7,
            memberIDs = { npc_trader = true, npc_guard = true },
        }
        local home = {
            id = "community_home",
            factionID = "faction_home",
            status = "active",
        }
        factions.faction_home = faction
        communities.community_home = home
        registry.npc_trader = {
            id = "npc_trader",
            affiliation = { factionID = "faction_home" },
        }
        registry.npc_guard = {
            id = "npc_guard",
            affiliation = { factionID = "faction_home" },
        }

        PNC.Factions = {
            Registry = { byID = factions },
            EnsureLoaded = function() end,
            IsMember = function(factionID, npcID)
                return factions[factionID]
                    and factions[factionID].memberIDs[npcID] == true
            end,
            Repository = {
                GetRecord = function(factionID) return factions[factionID] end,
                MarkChanged = function(record)
                    record.revision = (tonumber(record.revision) or 0) + 1
                end,
            },
        }
        PNC.Communities = {
            Get = function(communityID) return communities[communityID] end,
        }
        PNC.Registry = {
            Get = function(npcID) return registry[npcID] end,
        }
        PNC.HoomansWorldView = {
            WorldAgeHours = function() return at end,
            Emit = function(name, payload)
                events[#events + 1] = { name = name, payload = copy(payload) }
            end,
        }

        T.load(SERVER .. "PNC_CommunityExcursionService.lua")
        local Service = PNC.CommunityExcursionService
        local Constants = PNC.FactionConstants

        local observed = {}
        local listenerFailure = function()
            error("listener must not interrupt excursion state")
        end
        local listenerRejects = function()
            return false, "listener_rejected_for_diagnostics"
        end
        local listener = function(payload)
            observed[#observed + 1] = payload.state
        end
        T.truthy(Service.RegisterListener(listenerFailure),
            "failure listener registers within bounded observer budget")
        T.truthy(Service.RegisterListener(listenerRejects),
            "false listener registers within bounded observer budget")
        T.truthy(Service.RegisterListener(listener),
            "observer listener registers within bounded observer budget")

        local target = {
            kind = "settlement",
            communityID = "community_market",
            locationID = "location_market",
            x = 100,
            y = 200,
            z = 0,
        }
        local spec = {
            homeFactionID = "faction_home",
            homeCommunityID = "community_home",
            purpose = "commercial",
            publicReason = "trading run",
            participants = { "npc_trader", "npc_guard", "npc_trader" },
            itinerary = { target },
        }

        local created, createdReason = Service.Create(spec, at)
        T.truthy(created, createdReason)
        T.equal(created.state, Constants.EXCURSION_STATE_AT_HOME,
            "new excursion starts at the exact home")
        T.equal(created.homeCommunityID, "community_home",
            "home community is persisted as canonical identity")
        T.falsy(Service.GetPublicStatus("faction_home").active,
            "at-home public status is inactive")
        T.equal(#created.participants, 2,
            "participants are bounded and deduplicated")

        local duplicate, duplicateReason = Service.Create(spec, at)
        T.truthy(duplicate, "idempotent create returns the existing excursion")
        T.equal(duplicateReason, "excursion_exists",
            "active excursion cannot be replaced by a second create")

        local prepared = Service.Begin("faction_home", {
            purpose = "commercial",
            publicReason = "trading run",
            participants = { "npc_trader" },
            itinerary = { target },
        }, at + 1)
        T.equal(prepared.state, Constants.EXCURSION_STATE_PREPARING,
            "begin enters preparation")
        local outboundOK, outboundReason, outbound = Service.StartOutbound(
            "faction_home", target, at + 2, at + 20)
        T.truthy(outboundOK, outboundReason)
        T.equal(outbound.state, Constants.EXCURSION_STATE_OUTBOUND,
            "outbound phase records departure")
        T.equal(outbound.destination.communityID, "community_market",
            "outbound phase keeps the bounded destination")

        local visitingOK, visitingReason, visiting = Service.StartVisiting(
            "faction_home", at + 3)
        T.truthy(visitingOK, visitingReason)
        T.equal(visiting.state, Constants.EXCURSION_STATE_VISITING,
            "arrival enters visiting without changing membership")
        T.equal(Service.GetPublicStatus("faction_home").destination.communityID,
            "community_market", "public status exposes rough destination only")

        local returningOK, returningReason, returning = Service.StartReturningHome(
            "faction_home", at + 4)
        T.truthy(returningOK, returningReason)
        T.equal(returning.state, Constants.EXCURSION_STATE_RETURNING_HOME,
            "returning phase is explicit")
        T.falsy(returning.destination,
            "returning does not select an arbitrary destination")

        local homeOK, homeReason, homeAgain = Service.CompleteReturn(
            "faction_home", at + 5)
        T.truthy(homeOK, homeReason)
        T.equal(homeAgain.state, Constants.EXCURSION_STATE_AT_HOME,
            "completion restores the exact home phase")
        T.equal(homeAgain.homeCommunityID, "community_home",
            "completion retains exact home identity")

        local invalid, invalidReason = Service.StartVisiting("faction_home", at + 6)
        T.falsy(invalid, "phase graph rejects visiting directly from home")
        T.equal(invalidReason, "invalid_excursion_transition",
            "invalid transition has a stable reason")

        local startedAgain = Service.Begin("faction_home", {
            participants = { "npc_guard" },
            itinerary = { target },
        }, at + 7)
        T.equal(startedAgain.state, Constants.EXCURSION_STATE_PREPARING,
            "home excursion can be prepared again")
        local departedAgain = Service.StartOutbound(
            "faction_home", target, at + 8)
        T.truthy(departedAgain, "second excursion departs")
        local failedOK, failedReason, failed = Service.Fail(
            "faction_home", "route_blocked", at + 9, at + 12)
        T.truthy(failedOK, failedReason)
        T.equal(failed.state, Constants.EXCURSION_STATE_FAILED,
            "failure is a persisted lifecycle phase")
        T.equal(failed.failure.code, "route_blocked",
            "failure preserves a bounded diagnostic code")

        local retriedOK, retryReason = Service.Retry("faction_home", at + 13, {
            participants = { "npc_trader" },
            itinerary = { target },
        })
        local retried = Service.Get("faction_home")
        T.truthy(retriedOK, retryReason)
        T.equal(retried.state, Constants.EXCURSION_STATE_PREPARING,
            "failed excursion can retry through preparation")
        T.equal(retried.participants[1], "npc_trader",
            "retry reapplies bounded preparation data")

        local persisted = copy(faction.excursion)
        faction.excursion = persisted
        local reconciled = Service.ReconcileAll(at + 14, 1)
        T.equal(reconciled, 1, "reconciliation is bounded and sees persisted state")
        T.equal(Service.Get("faction_home").state,
            Constants.EXCURSION_STATE_PREPARING,
            "save/reload normalization preserves the current phase")

        home.status = "inactive"
        local invalidHome = Service.ReconcileAll(at + 15, 1)
        T.equal(invalidHome, 1, "invalid home is processed by reconciliation")
        T.equal(Service.Get("faction_home").state,
            Constants.EXCURSION_STATE_FAILED,
            "invalid home becomes an explicit failure")
        home.status = "active"

        T.truthy(#observed >= 8, "phase changes notify generic observers")
        T.truthy(#events >= #observed,
            "authoritative changes emit persistence events")
        T.truthy(#warnings >= 1,
            "observer failures are diagnosed without breaking lifecycle")
        local listenerDiagnostics = Service.GetListenerDiagnostics(8)
        T.truthy(#listenerDiagnostics >= 1,
            "false listener returns are retained as diagnostics")
        T.equal(listenerDiagnostics[#listenerDiagnostics].reason,
            "listener_rejected_for_diagnostics",
            "false listener diagnostics preserve the rejection reason")
    end)

    T.test("community_map_layer", function()
        -- uses shared kernel T
        local lastContext
        local originalCalls = 0

        ISWorldMap = {
            onRightMouseUp = function()
                originalCalls = originalCalls + 1
                return "original"
            end,
        }
        ISContextMenu = {}
        function ISContextMenu.get()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = {
                    name = name,
                    target = target,
                    callback = callback,
                }
                self.options[#self.options + 1] = option
                return option
            end
            lastContext = menu
            return menu
        end

        package.preload["ISUI/Maps/ISWorldMap"] =
            function() return ISWorldMap end
        package.preload["ISUI/ISContextMenu"] =
            function() return ISContextMenu end
        package.preload["PNC/Presentation/PNC_NPCTypePalette"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Components/PsychopatzFactionEmblemRenderer"] =
            function() return PsychopatzCore.FactionEmblemRenderer end

        local registered
        local sent
        local markerBlocksBase = false
        local emblemDraw
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        ] = function()
            return {
                FindMarkerAt = function()
                    return markerBlocksBase and { id = "npc_hover" } or nil
                end,
            }
        end
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.FactionEmblemRenderer = {
            DrawBanner = function(target, emblem, x, y, width, height, options)
                emblemDraw = {
                    target = target,
                    emblem = emblem,
                    x = x,
                    y = y,
                    width = width,
                    height = height,
                    options = options,
                }
                return true
            end,
        }
        PNC = {
            MapRawEntityDebug = { ShowRawEntities = true },
            NPCTypePalette = {
                Get = function(typeID)
                    local colors = {
                        dead = { r = 0.55, g = 0.55, b = 0.55 },
                        neutral = { r = 0.95, g = 0.75, b = 0.20 },
                        hostile = { r = 1.00, g = 0.25, b = 0.20 },
                        colonist = { r = 0.08, g = 0.42, b = 0.16 },
                        follower = { r = 0.15, g = 0.90, b = 0.25 },
                    }
                    return colors[typeID] or colors.neutral
                end,
            },
            MapLayers = {
                Register = function(id, definition)
                    registered = {
                        id = id,
                        definition = definition,
                    }
                    return true
                end,
            },
            MapCommands = { Active = false },
            MapDisplay = {
                AreBasesVisible = function() return true end,
            },
            CommunityDebugOverlay = {
                IsVisible = function() return true end,
                Update = function() return true end,
            },
            Network = {
                ClientState = {
                    communityDebugAuthorized = true,
                    communityDebug = {
                        communities = {
                            {
                                id = "community_old",
                                name = "Old Mill Gang",
                                siteID = "community_site_radius_1",
                                status = "destroyed",
                                destroyedAt = 10,
                            },
                        },
                        sites = {
                            {
                                id = "community_site_radius_1",
                                kind = "radius",
                                status = "vacant",
                                home = {
                                    x = 10,
                                    y = 10,
                                    z = 0,
                                    radius = 5,
                                },
                                bounds = {
                                    minX = 5,
                                    minY = 5,
                                    maxX = 15,
                                    maxY = 15,
                                },
                            },
                        },
                    },
                },
            },
            Client = {
                SendDebug = function(action, payload)
                    sent = { action = action, payload = payload }
                    return true
                end,
            },
        }

        UIFont = { Small = "small" }
        function getText(key)
            local values = {
                UI_PNC_CommunityClaimSite =
                    "Claim Abandoned Hideout",
                UI_PNC_CommunityMapClaimed = "claimed",
                UI_PNC_CommunityMapUnoccupied =
                    "Unoccupied hideout",
                UI_PNC_CommunityMapVacant = "vacant",
                UI_PNC_CommunityMapAtWar =
                    "At war with your faction",
                UI_PNC_CommunityMapPopulation = "Population",
                UI_PNC_CommunityMapLeader = "Leader",
                UI_PNC_CommunityMapCollapsed =
                    "Collapsed / unoccupied",
                UI_PNC_CommunityMapRelation = "Relation",
            }
            return values[key] or key
        end
        function getTextManager()
            return {
                MeasureStringX = function(_, _, value)
                    return #tostring(value) * 7
                end,
                getFontHeight = function() return 14 end,
            }
        end

        T.load(
            T.path("ProjectHoomans", "client", "")
                .. "PNC/UI/Map/Layers/PNC_MapLayer_Communities.lua"
        )

        T.equal(registered.id, "pnc_community_sites",
            "community layer registered")
        T.equal(registered.definition.order, 90,
            "community layer remains below NPC dots")

        local lineCount = 0
        local label
        local popupLines = {}
        local rectangles = {}
        local map = {
            width = 500,
            height = 500,
            playerNum = 0,
            mapAPI = {
                worldToUIX = function(_, x) return x end,
                worldToUIY = function(_, _, y) return y end,
                uiToWorldX = function(_, x) return x end,
                uiToWorldY = function(_, _, y) return y end,
            },
            javaObject = {
                DrawLine = function()
                    lineCount = lineCount + 1
                end,
            },
            getMouseX = function() return 10 end,
            getMouseY = function() return 10 end,
            drawRect = function(_, ...)
                rectangles[#rectangles + 1] = { ... }
            end,
            drawRectBorder = function() end,
            drawText = function(_, value)
                popupLines[#popupLines + 1] = value
            end,
            drawTextCentre = function(_, value)
                label = value
            end,
            getAbsoluteX = function() return 0 end,
            getAbsoluteY = function() return 0 end,
        }
        setmetatable(map, { __index = ISWorldMap })

        registered.definition.render(map)
        T.equal(lineCount, 32, "radius rendered")
        T.equal(label, "Old Mill Gang [vacant]",
            "community label rendered")
        local vacantMarker = rectangles[1]
        T.equal(vacantMarker[6], 0.55,
            "collapsed site uses dead gray palette")

        -- Active enemy communities use the same hostile red as NPC map markers.
        local state = PNC.Network.ClientState.communityDebug
        state.communities[1].status = "active"
        state.communities[1].currentPopulation = 4
        state.communities[1].populationCapacity = 12
        state.communities[1].factionID = "faction_enemy"
        state.sites[1].status = "occupied"
        state.factionRelations = {
            faction_enemy = {
                state = "war",
                atWar = true,
                allied = false,
                emblem = {
                    backgroundColorID = "red",
                    layers = {},
                },
                leaderName = "Mara Vance",
            },
        }
        map.getMouseX = function() return 15 end
        rectangles = {}
        popupLines = {}
        registered.definition.render(map)
        T.equal(rectangles[1][6], 1,
            "enemy base uses hostile red palette")
        T.equal(popupLines[2], "Leader: Mara Vance",
            "base hover identifies the faction leader")
        T.equal(popupLines[4], "At war with your faction",
            "base edge hover reports faction war status")
        T.truthy(emblemDraw ~= nil,
            "base hover renders the faction banner")
        T.equal(emblemDraw.target, map,
            "hover banner renders on the map")
        T.equal(emblemDraw.width, 36,
            "hover banner uses canonical width")
        T.equal(emblemDraw.height, 48,
            "hover banner uses canonical height")

        -- NPC marker hit-testing always wins over the base-outline hover card.
        markerBlocksBase = true
        popupLines = {}
        registered.definition.render(map)
        T.equal(#popupLines, 0,
            "base hover card suppressed over NPC marker")
        markerBlocksBase = false
        state.sites[1].status = "vacant"

        T.truthy(map:onRightMouseUp(10, 10),
            "vacant site consumes right click")
        T.equal(#lastContext.options, 1,
            "claim option created")
        local option = lastContext.options[1]
        option.callback(option.target)
        T.equal(sent.action, "community_debug_action",
            "claim uses guarded debug route")
        T.equal(sent.payload.communityAction, "claim_site",
            "claim action")
        T.equal(sent.payload.siteID,
            "community_site_radius_1", "claim site ID")

        T.equal(map:onRightMouseUp(100, 100), "original",
            "outside click delegates")
        T.equal(originalCalls, 1, "original called once")
    end)

    T.test("community_site_resolver", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        function isClient() return false end
        function isServer() return true end

        PNC = {}
        T.load(ROOT .. "Base/PNC_Core.lua")
        T.load(ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(ROOT .. "Communities/PNC_CommunityConstants.lua")
        T.load(ROOT .. "Communities/PNC_CommunityProfiles.lua")
        T.load(ROOT .. "Communities/PNC_CommunityMath.lua")
        T.load(ROOT .. "Communities/PNC_CommunityTypes.lua")

        local function definition(minX, minY, maxX, maxY)
            return {
                getX = function() return minX end,
                getY = function() return minY end,
                getX2 = function() return maxX + 1 end,
                getY2 = function() return maxY + 1 end,
                containsRoom = function(_, roomName)
                    return roomName == "bedroom"
                        or roomName == "kitchen"
                end,
            }
        end

        local function building(def)
            return {
                getDef = function() return def end,
            }
        end

        local firstBuilding = building(definition(0, 0, 4, 4))
        local secondBuilding = building(definition(9, 0, 13, 4))
        local distantDefinition = definition(1000, 1200, 1008, 1208)

        local function buildingAt(x, y)
            if x >= 0 and x <= 4 and y >= 0 and y <= 4 then
                return firstBuilding
            end
            if x >= 9 and x <= 13 and y >= 0 and y <= 4 then
                return secondBuilding
            end
            return nil
        end

        local cell = {}
        function cell:getGridSquare(x, y, z)
            if z ~= 0 or x < -20 or x > 20
                or y < -20 or y > 20
            then
                return nil
            end
            local found = buildingAt(x, y)
            return {
                getBuilding = function() return found end,
                isFree = function() return true end,
            }
        end
        function getCell() return cell end

        local metaDefinitions = {
            firstBuilding:getDef(),
            distantDefinition,
        }
        local metaList = {
            size = function() return #metaDefinitions end,
            get = function(_, index)
                return metaDefinitions[index + 1]
            end,
        }
        function getWorld()
            return {
                getMetaGrid = function()
                    return {
                        getBuildings = function()
                            return metaList
                        end,
                    }
                end,
            }
        end

        local occupiedID
        PNC.Communities = {
            BuildSiteID = function(site)
                local bounds = site.bounds
                return "community_site_building_"
                    .. tostring(bounds.minX) .. "_"
                    .. tostring(bounds.minY) .. "_"
                    .. tostring(bounds.maxX) .. "_"
                    .. tostring(bounds.maxY)
            end,
            GetSite = function(siteID)
                if siteID == occupiedID then
                    return { id = siteID, status = "occupied" }
                end
                return nil
            end,
        }

        T.load(SERVER .. "Communities/PNC_CommunitySiteResolver.lua")

        local first = PNC.CommunitySiteResolver.DescribeAt(
            2,
            2,
            0,
            { createdAt = 10 }
        )
        T.equal(first.kind, "building", "building detected")
        T.equal(first.bounds.minX, 0, "first min x")
        T.equal(first.bounds.maxX, 4, "first max x")
        T.equal(first.home.x, 2, "building center x")
        T.equal(first.building, nil,
            "engine building is not retained")
        occupiedID = first.id

        local available, reason =
            PNC.CommunitySiteResolver.FindAvailableNear(
                2,
                2,
                0,
                {
                    createdAt = 10,
                    searchRadius = 16,
                    searchStep = 1,
                }
            )
        T.equal(reason, "nearby_building_found",
            "nearby allocation reason")
        T.equal(available.kind, "building",
            "nearby building selected")
        T.equal(available.bounds.minX, 9,
            "occupied building skipped")
        T.equal(available.bounds.maxX, 13,
            "second building bounds")
        T.truthy(available.id ~= occupiedID,
            "distinct stable site ID")

        local randomHouse, randomReason =
            PNC.CommunitySiteResolver.FindRandomHouse({
                createdAt = 11,
                randomIndex = 1,
            })
        T.equal(randomReason, "random_house_found",
            "random house allocation reason")
        T.equal(randomHouse.bounds.minX, 1000,
            "occupied house skipped during world scan")
        T.equal(
            PNC.CommunitySiteResolver.IsSiteLoaded(randomHouse),
            false,
            "unloaded meta-grid house remains primitive"
        )

        local points =
            PNC.CommunitySiteResolver.FindSpawnPoints(
                available,
                4
            )
        T.equal(#points, 4, "four spawn points")
        for _, point in ipairs(points) do
            T.truthy(
                point.x >= 9 and point.x <= 14
                    and point.y >= 0 and point.y <= 5,
                "spawn point inside loaded building"
            )
        end
    end)

    T.test("core_faction_profile_bridge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Archetypes = require
            "PNC/Core/Factions/PNC_FactionArchetypes"
        local Profiles = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

        T.falsy(Profiles.Get("trader"),
            "Hoomans does not register a Dynamic Trading alias")
        T.falsy(Profiles.Get("DT.trader"),
            "optional Dynamic Trading profile is absent when its provider is absent")

        local registered, reason = Archetypes.Register("fixture:core_profile", {
            label = "Core Profile Fixture",
            allowedRoles = { leader = true, escort = true },
            defaultRole = "escort",
            behavior = { hostileToOutsiders = false },
            policyDefaults = { aggression = 0.2 },
            mobile = {
                enabled = true,
                roleOrder = { "leader", "escort" },
                npcArchetype = "General",
            },
        })
        T.truthy(registered, reason)

        local fixture = Profiles.Get("fixture:core_profile")
        T.truthy(fixture, "custom Hoomans profile is stored in Core")
        T.equal(fixture.sourceMod, "ProjectHoomans",
            "custom profile source is explicit")
        T.equal(Archetypes.SupportsMobile("fixture:core_profile"), true,
            "Hoomans mobile query uses Core capability")
        T.equal(Archetypes.GetMobileRoleOrder("fixture:core_profile")[2],
            "escort", "Hoomans mobile profile reads Core extension")

        Archetypes.ResetCustomForTests()
        T.falsy(Profiles.Get("fixture:core_profile"),
            "test cleanup removes the Core-owned custom profile")

        print("pnc_core_faction_profile_bridge_smoke: PASS")
    end)

    T.test("core_group_traversal_bridge", function()
        -- uses shared kernel T
        PNC = {}
        local Bridge = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Director/PNC_CoreGroupTraversalBridge.lua"
        )
        local ActorJourney = require
            "PsychopatzCore/Actors/PsychopatzActorJourney"

        local legacy = {
            id = "agroup_bridge",
            state = "TRAVELING",
            location = {
                id = "aloc_origin",
                type = "SETTLEMENT",
                x = 0, y = 0, z = 0,
            },
            targetLocation = {
                id = "aloc_target",
                type = "SETTLEMENT",
                x = 100, y = 0, z = 0,
            },
            stateStartedAt = 10,
            stateEndsAt = 20,
            memberIds = { "actor_a", "actor_b" },
        }

        local migrated, migrateReason = Bridge.Ensure(legacy, 15)
        T.truthy(migrated, migrateReason)
        T.equal(migrateReason, "legacy_migrated",
            "legacy travel should migrate exactly once")
        T.equal(migrated.groupID, legacy.id, "group journey owner")
        T.near(migrated.progress, 0.5, 0.0001,
            "legacy timing should map to Core progress")

        local projected = assert(Bridge.Project(legacy, 15))
        T.near(projected.x, 50, 0.0001,
            "group projection should use Core journey")

        local memberPoint, memberSource =
            Bridge.ProjectMember(legacy, "actor_a", nil, 15)
        T.truthy(memberPoint, "member projection missing")
        T.equal(memberSource, "group",
            "normal member must inherit group journey")
        T.near(memberPoint.x, 50, 0.0001,
            "normal member should share group position")

        local actorOverride = assert(ActorJourney.New(
            "actor_a",
            {
                origin = { x = 0, y = 50, z = 0 },
                destination = { x = 100, y = 50, z = 0 },
                speed = 10,
                startAt = 10,
            },
            10
        ))
        local overridePoint, overrideSource = Bridge.ProjectMember(
            legacy,
            "actor_a",
            {
                location = { position = { x = 0, y = 50, z = 0 } },
                journey = actorOverride,
            },
            15
        )
        T.equal(overrideSource, "actor_override",
            "separated actor must keep actor-owned travel")
        T.near(overridePoint.x, 50, 0.0001, "override x")
        T.near(overridePoint.y, 50, 0.0001, "override y")

        local missing, missingReason = Bridge.ProjectMember(
            legacy, "actor_missing", nil, 15)
        T.falsy(missing, "non-member projection must reject")
        T.equal(missingReason, "group_member_not_found",
            "non-member rejection reason")

        local arrived = assert(Bridge.Advance(legacy, 20))
        T.equal(arrived.state, "arrived",
            "Core journey should own arrival timing")
        T.near(arrived.progress, 1, 0.0001, "arrival progress")

        local fresh = {
            id = "agroup_fresh",
            location = {
                id = "aloc_origin",
                x = 0, y = 0, z = 0,
            },
            memberIds = { "actor_c" },
        }
        local begun = assert(Bridge.Begin(
            fresh,
            { id = "aloc_target", x = 60, y = 0, z = 0 },
            6,
            100
        ))
        T.equal(begun.state, "en_route", "fresh journey starts")
        T.near(begun.eta, 106, 0.0001, "fresh journey eta")
        T.near(fresh.stateEndsAt, 106, 0.0001,
            "legacy end time is compatibility summary only")
    end)

    T.test("debug_spawn_mobile_group", function()
        -- uses shared kernel T
        local CLIENT = T.path("ProjectHoomans", "client", "PNC/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        function isClient() return false end
        function isServer() return true end
        function getGameTime()
            return { getWorldAgeHours = function() return 14.5 end }
        end

        -- 1. Client menu exposes [Debug] Spawn Hoomans -> Single / Group submenus
        local sentCommands = {}
        PNC = {
            Client = {
                CanUseDebug = function() return true end,
                SendDebug = function(action, payload)
                    sentCommands[#sentCommands + 1] = { action = action, payload = payload }
                    return true
                end,
            },
            Core = { LogInfo = function() end, LogWarn = function() end },
            Const = {},
            ServerDebugCommandHandler = { Internal = {} },
        }

        local function makeMenu()
            local m = { options = {}, submenus = {} }
            function m:addOption(label, target, cb, ...)
                local opt = { label = label, target = target, cb = cb, args = { ... } }
                self.options[#self.options + 1] = opt
                return opt
            end
            function m:addSubMenu(opt, sub)
                self.submenus[opt.label] = sub
            end
            return m
        end
        ISContextMenu = { getNew = function() return makeMenu() end }

        T.load(CLIENT .. "UI/Context/PNC_DebugSpawnMenu.lua")
        local topCtx = makeMenu()
        local sq = { getX = function() return 100 end, getY = function() return 200 end, getZ = function() return 0 end }
        local root = PNC.DebugSpawnMenu.Add(topCtx, sq)
        T.truthy(root, "root debug spawn menu created")
        T.truthy(root.submenus["Single"], "Single submenu exists")
        T.truthy(root.submenus["Group"], "Group submenu exists")
        T.equal(#root.submenus["Single"].options, 3, "Single submenu retains Companion, Neutral, Hostile")
        T.equal(#root.submenus["Group"].options, 4, "Group submenu exposes Refugee, Refugee Travel, Looter, Looter Raid")

        -- Click Refugee Group (Ambient) -> 5 Members
        local refSub = root.submenus["Group"].submenus["Refugee Group (Ambient)"]
        T.truthy(refSub, "Refugee Group has size submenu")
        local opt5 = refSub.options[2]
        opt5.cb(opt5.target, opt5.args[1], opt5.args[2], opt5.args[3])
        T.equal(#sentCommands, 1, "group option sends debug command")
        T.equal(sentCommands[1].action, "spawn_mobile_group", "uses spawn_mobile_group action")
        T.equal(sentCommands[1].payload.archetypeID, "refugee", "passes refugee archetype")
        T.equal(sentCommands[1].payload.groupSize, 5, "passes 5 members")
        T.equal(sentCommands[1].payload.presenceMode, "live", "requests live presence at clicked tile")

        -- 2. Server Handler.SpawnMobileGroup routes through production Factions + MobileGroupDirector
        local createdFaction = nil
        local generatedSpec = nil
        local refreshedID = nil
        local travelStartedID = nil
        PNC.FactionArchetypes = {
            Get = function(id)
                if id == "refugee" or id == "looter" then return { id = id } end
                return nil
            end,
        }
        PNC.Factions = {
            Create = function(spec)
                createdFaction = { id = "faction:debug_1", archetypeID = spec.archetypeID, tags = spec.tags }
                return true, "created", createdFaction
            end,
        }
        PNC.MobileGroupDirector = {
            GenerateForFaction = function(fid, spec)
                generatedSpec = { fid = fid, spec = spec }
                return true, "generated", { memberCount = spec.groupSize }
            end,
            RefreshFactionObjective = function(fid)
                refreshedID = fid
                return true
            end,
            StartSettlementTravel = function(fid)
                travelStartedID = fid
                return true
            end,
        }

        package.loaded["PNC/Core/Companions/PNC_DebugCompanionInitialization"] = {}
        T.load(SERVER .. "Networking/Handlers/ServerDebugCommandHandler/PNC_ServerDebugCommandHandler_Core.lua")

        local faction, reason = PNC.ServerDebugCommandHandler.SpawnMobileGroup(nil, {
            archetypeID = "refugee",
            mobileControlMode = "ambient",
            mobilePathMode = "random",
            startSettlementTravel = true,
            groupSize = 5,
            x = 100, y = 200, z = 0,
        })
        T.truthy(faction, "SpawnMobileGroup creates real faction")
        T.equal(reason, "spawned", "returns spawned status")
        T.equal(createdFaction.tags.mobileGroup, true, "marks faction as real mobileGroup")
        T.equal(generatedSpec.fid, faction.id, "calls MobileGroupDirector.GenerateForFaction")
        T.equal(generatedSpec.spec.presenceMode, "live", "spawns live at requested square")
        T.truthy(generatedSpec.spec.siteSpec and generatedSpec.spec.siteSpec.home, "passes explicit siteSpec anchored at clicked square")
        T.equal(generatedSpec.spec.siteSpec.home.x, 100, "siteSpec home.x matches clicked x")
        T.equal(generatedSpec.spec.siteSpec.home.y, 200, "siteSpec home.y matches clicked y")
        T.equal(refreshedID, faction.id, "refreshes mobile objective immediately")
        T.equal(travelStartedID, faction.id, "starts settlement travel when requested")

        -- 3. Singleplayer ClientActions local handler dispatches spawn_mobile_group
        PNC.Network = { ClientState = {} }
        local spawnHandlers = dofile(CLIENT .. "Networking/ClientActions/PNC_ClientActions_Debug_Spawn.lua")
        T.truthy(type(spawnHandlers.spawn_mobile_group) == "function", "PNC_ClientActions_Debug_Spawn exposes spawn_mobile_group for singleplayer")
        local spOk, spReason = spawnHandlers.spawn_mobile_group(nil, {
            archetypeID = "looter",
            groupSize = 3,
            x = 50, y = 60, z = 0,
        })
        T.truthy(spOk, "singleplayer spawn_mobile_group executes server handler directly")
        T.equal(spReason, "spawned", "returns spawned reason in singleplayer")
    end)

    T.test("faction_companion_order", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "server", "PNC/Factions/PNC_FactionBehavior.lua")

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        local player = {
            getOnlineID = function() return 7 end,
        }
        local faction = {
            id = "player_faction",
            ownerPlayerKey = "player:alice:character_alice",
            memberIDs = {},
        }
        local records = {}

        PNC = {
            Const = {
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_HOSTILE = "hostile",
                TACTICAL_CLASS_NEUTRAL = "neutral",
                ORDER_FOLLOW = "follow",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_TRAVEL = "travel",
                ORDER_HOSTILE_HUNT = "hostile_hunt",
                ORDER_ROAM = "roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 6,
            },
            Core = {
                Now = function() return 1000 end,
                DeepCopy = copy,
            },
            Factions = {
                Registry = { byID = { player_faction = faction } },
                IsTerritorialTollFaction = function() return false end,
                IsFactionAtWar = function() return false end,
                GetFactionID = function(record)
                    return record.affiliation and record.affiliation.factionID
                end,
            },
            FactionArchetypes = { IsHostileToOutsiders = function() return false end },
            FactionConstants = {},
            FactionBalance = {},
            EntityRef = {
                Parse = function(key)
                    local accountIdentity = string.match(
                        tostring(key or ""), "^player:([^:]+):")
                    return {
                        accountIdentity = accountIdentity or "alice",
                        characterUUID = "character_alice",
                    }
                end,
            },
            PlayerCharacters = {
                RuntimeByUUID = { character_alice = player },
            },
            Types = {
                DefaultHostility = function()
                    return {
                        mode = "friendly",
                        attackPlayers = false,
                        attackNPCs = false,
                        attackZombies = true,
                    }
                end,
            },
            FactionTypes = {
                AreEqual = function(left, right)
                    if left == right then return true end
                    if type(left) ~= "table" or type(right) ~= "table" then
                        return false
                    end
                    for key, value in pairs(left) do
                        if not PNC.FactionTypes.AreEqual(value, right[key]) then
                            return false
                        end
                    end
                    for key, value in pairs(right) do
                        if not PNC.FactionTypes.AreEqual(value, left[key]) then
                            return false
                        end
                    end
                    return true
                end,
            },
            Registry = {
                Get = function(id) return records[id] end,
                MarkDirty = function() end,
            },
            OrderSystem = {
                SetOrder = function(record, order) record.orderSpec = copy(order) end,
            },
            Network = { BroadcastRecord = function() end },
            SimulationClock = { Wake = function() end },
            JobSystem = { OrderJobs = {
                production_work = "ProductionWork",
                colony_home = "AtHome",
                camp = "AtCamp",
            } },
        }

        T.load(FILE)

        local waiting = {
            id = "waiting",
            alive = true,
            recruited = true,
            tacticalClass = "colonist",
            ownerUsername = "alice",
            ownerOnlineID = 3,
            affiliation = { factionID = faction.id },
            hostility = PNC.Types.DefaultHostility("colonist"),
            orderSpec = { kind = "guard", x = 12, y = 8, z = 0 },
            runtime = {},
            x = 12,
            y = 8,
            z = 0,
        }
        records.waiting = waiting

        PNC.FactionBehavior.ApplyNPC(waiting, "periodic_reconciliation")
        T.truthy(waiting.orderSpec.kind == "guard",
            "faction reconciliation overwrote Stay with Follow")
        T.truthy(waiting.orderSpec.x == 12 and waiting.orderSpec.y == 8,
            "faction reconciliation changed the Stay anchor")

        local onlineOwned = copy(waiting)
        onlineOwned.id = "online_owned"
        onlineOwned.ownerUsername = nil
        onlineOwned.ownerOnlineID = 7
        onlineOwned.orderSpec = { kind = "guard", x = 14, y = 9, z = 0 }
        onlineOwned.runtime = {}
        records.online_owned = onlineOwned

        PNC.FactionBehavior.ApplyNPC(onlineOwned, "periodic_reconciliation")
        T.truthy(onlineOwned.orderSpec.kind == "guard",
            "online-ID ownership reconciliation overwrote Stay with Follow")
        T.truthy(onlineOwned.orderSpec.x == 14 and onlineOwned.orderSpec.y == 9,
            "online-ID ownership reconciliation changed the Stay anchor")

        local working = copy(waiting)
        working.id = "working"
        working.orderSpec = { kind = "production_work",
            workOrderId = "work:42", operation = "CONSTRUCT" }
        working.runtime = { workOrderId = "work:42" }
        records.working = working
        PNC.FactionBehavior.ApplyNPC(working, "periodic_reconciliation")
        T.truthy(working.orderSpec.kind == "production_work"
                and working.orderSpec.workOrderId == "work:42",
            "faction reconciliation interrupted a registered job order")

        local atHomeAfterRestart = copy(waiting)
        atHomeAfterRestart.id = "at_home_after_restart"
        atHomeAfterRestart.ownerUsername = "Alice"
        atHomeAfterRestart.ownerOnlineID = nil
        atHomeAfterRestart.orderSpec = {
            kind = "colony_home",
            baseId = "base-1",
            x = 15,
            y = 16,
            z = 0,
            radius = 2,
        }
        atHomeAfterRestart.runtime = {}
        records.at_home_after_restart = atHomeAfterRestart

        -- Registry/faction loading runs before the player has a live runtime entry.
        -- The durable owner key must still protect persisted player orders even when
        -- it does not equal the display username used by the NPC record.
        faction.ownerPlayerKey = "player:sp_slot_0:character_alice"
        PNC.PlayerCharacters.RuntimeByUUID.character_alice = nil
        PNC.FactionBehavior.ApplyNPC(atHomeAfterRestart, "registry_load")
        T.truthy(atHomeAfterRestart.orderSpec.kind == "colony_home",
            "offline startup reconciliation replaced At Home with Follow")
        T.truthy(atHomeAfterRestart.orderSpec.baseId == "base-1",
            "offline startup reconciliation lost the remembered home base")
        T.truthy(atHomeAfterRestart.ownerUsername == "Alice",
            "offline startup reconciliation lost the durable owner identity")

        local campedAfterRestart = copy(atHomeAfterRestart)
        campedAfterRestart.id = "camped_after_restart"
        campedAfterRestart.orderSpec = {
            kind = "camp",
            campId = "camp:trailhead",
            x = 42,
            y = 43,
            z = 0,
            radius = 3,
        }
        campedAfterRestart.runtime = {}
        records.camped_after_restart = campedAfterRestart

        PNC.FactionBehavior.ApplyNPC(campedAfterRestart, "registry_load")
        T.truthy(campedAfterRestart.orderSpec.kind == "camp",
            "offline startup reconciliation replaced Camp with Follow")
        T.truthy(campedAfterRestart.orderSpec.campId == "camp:trailhead",
            "offline startup reconciliation lost the camp identity")
        T.truthy(campedAfterRestart.orderSpec.x == 42
                and campedAfterRestart.orderSpec.y == 43,
            "offline startup reconciliation changed the camp anchor")

        faction.ownerPlayerKey = "player:alice:character_alice"
        PNC.PlayerCharacters.RuntimeByUUID.character_alice = player

        local joining = copy(waiting)
        joining.id = "joining"
        joining.recruited = false
        joining.tacticalClass = "neutral"
        joining.ownerUsername = nil
        joining.ownerOnlineID = nil
        joining.orderSpec = { kind = "guard", x = 20, y = 20, z = 0 }
        joining.runtime = {}
        records.joining = joining

        PNC.FactionBehavior.ApplyNPC(joining, "faction_joined")
        T.falsy(joining.orderSpec.kind == "follow",
            "faction membership does not confer the personal Follow order")
        T.equal(joining.ownerUsername, nil,
            "faction behavior does not invent personal ownership")
        T.equal(joining.recruited, false,
            "faction behavior does not bypass permanent recruitment")

        local released = copy(waiting)
        released.id = "released"
        released.affiliation = { membershipStatus = "unaffiliated" }
        released.recruited = true
        released.ownerUsername = "alice"
        released.ownerOnlineID = 7
        released.ownerCharacterUUID = "character_alice"
        released.orderSpec = {
            kind = "follow",
            ownerUsername = "alice",
            ownerCharacterUUID = "character_alice",
        }
        released.runtime = {}
        records.released = released

        PNC.FactionBehavior.ApplyUnaffiliated(released, "faction_removed")
        T.falsy(released.recruited,
            "faction removal did not release recruited state")
        T.equal(released.ownerUsername, nil,
            "faction removal did not clear the owner username")
        T.equal(released.ownerOnlineID, nil,
            "faction removal did not clear the owner online id")
        T.equal(released.ownerCharacterUUID, nil,
            "faction removal left a stale character owner identity")

        -- Mobile-faction planning must not outrank an explicit player-owned order.
        -- Before this boundary was moved ahead of the mobile branch, reconciliation
        -- changed this record back to area roaming whenever the site was active.
        faction.mobile = {
            active = true,
            pathMode = "area",
            site = { home = { x = 30, y = 31, z = 0, radius = 6 } },
        }
        local mobileJoining = copy(joining)
        mobileJoining.id = "mobile_joining"
        mobileJoining.recruited = true
        mobileJoining.orderSpec = { kind = "follow",
            ownerUsername = "alice", ownerOnlineID = 7 }
        mobileJoining.runtime = {}
        records.mobile_joining = mobileJoining
        PNC.FactionBehavior.ApplyNPC(mobileJoining, "mobile_reconciliation")
        T.truthy(mobileJoining.orderSpec.kind == "follow",
            "active mobile faction overwrote player Follow order")
        T.truthy(mobileJoining.orderSpec.ownerUsername == "alice",
            "mobile reconciliation changed Follow owner")
    end)

    T.test("faction_debug_model", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "UI/Factions/FactionDebugModel/PNC_FactionDebugModel.lua"

        local function expectRowContaining(rows, label, fragment)
            for _, item in ipairs(rows) do
                if item.label == label
                    and string.find(item.value, fragment, 1, true)
                then
                    return
                end
            end
            error("missing row " .. label .. " containing " .. fragment)
        end

        PNC = {}
        T.load(FILE)

        local snapshot = {
            registrySchemaVersion = 3,
            registryRevision = 4,
            selectedFactionID = "faction_test",
            selectedNPCID = "npc_one",
            currentPlayerFactionID = "faction_player",
            factions = {
                {
                    id = "faction_test",
                    name = "Test Cooperative",
                    archetypeID = "settler",
                    archetypeLabel = "Settlement",
                    status = "active",
                },
            },
            roster = {
                {
                    id = "npc_one",
                    name = "Alice",
                    affiliation = {
                        factionID = "faction_test",
                        membershipStatus = "member",
                        role = "medic",
                        rank = "senior",
                    },
                },
            },
            selectedFaction = {
                id = "faction_test",
                name = "Test Cooperative",
                archetypeID = "settler",
                archetypeLabel = "Settlement",
                status = "active",
                leaderNPCID = "npc_one",
                memberCount = 1,
                playerMemberCount = 0,
                revision = 3,
                createdAt = 10,
                archivedAt = 0,
                tags = { debugCreated = true },
                policy = {
                    outsiderPolicy = "neutral",
                    warThreshold = 70,
                    peaceThreshold = 25,
                },
            },
            selectedTargetFaction = {
                id = "faction_player",
                name = "Player Survivors",
            },
            relationForward = {
                targetFactionID = "faction_player",
                state = "war",
                previousState = "hostile",
                standing = -50,
                trust = -30,
                fear = 10,
                grievance = 70,
                atWar = true,
                allied = false,
                truceUntil = 0,
                revision = 2,
                incidents = {},
            },
            relationReverse = {
                targetFactionID = "faction_test",
                state = "hostile",
                previousState = "neutral",
                standing = -20,
                trust = -10,
                fear = 25,
                grievance = 30,
                atWar = true,
                allied = false,
                truceUntil = 0,
                revision = 4,
                incidents = {},
            },
            intentPreview = {
                intent = "attack",
                reason = "factions_at_war",
                attackAllowed = true,
                pursueAllowed = true,
                commandable = false,
            },
            intentTrace = {
                selectedRule = "at_war",
                fallback = false,
            },
            diplomacy = {
                {
                    targetFactionID = "faction_player",
                    state = "war",
                    atWar = true,
                    standing = -50,
                },
            },
            members = {
                {
                    npcID = "npc_one",
                    name = "Alice",
                    affiliation = {
                        membershipStatus = "member",
                        role = "medic",
                        rank = "senior",
                        joinedAt = 10,
                        revision = 2,
                    },
                },
            },
            actionResult = {
                ok = true,
                action = "leader",
                factionID = "faction_test",
                npcID = "npc_one",
            },
            activeAggregationEpisodes = {
                {
                    key = "faction_source|faction_target|npc:attacker|npc:victim",
                    state = "finalized_minor",
                    hitCount = 1,
                    totalDamage = 4,
                    expiresAt = 12,
                },
            },
            reconciliationJobs = {},
            telemetry = {
                count = 1,
                maximum = 512,
                enabled = true,
                entries = {
                    {
                        sequence = 7,
                        category = "aggregation",
                        operation = "record_attack",
                        result = "finalized_minor",
                        reason = "incident_added",
                    },
                },
            },
            validationResult = {
                ok = true,
                checks = 14,
                errors = {},
                warnings = {},
            },
        }

        local factionItems =
            PNC.FactionDebugModel.BuildFactionItems(snapshot)
        local npcItems = PNC.FactionDebugModel.BuildNPCItems(snapshot)
        T.truthy(#factionItems == 1, "one faction item")
        T.truthy(factionItems[1].detail == "Settlement / active",
            "faction list formatting")
        T.truthy(#npcItems == 1, "one NPC item")
        T.truthy(npcItems[1].detail == "faction_test",
            "NPC affiliation formatting")

        local provisionalSnapshot = {
            factions = snapshot.factions,
            currentPlayerDiplomacyFaction = {
                id = "faction_provisional",
                name = "Patrick Diplomacy",
                archetypeID = "settler",
                archetypeLabel = "Settlement",
                status = "active",
            },
        }
        local targetItems =
            PNC.FactionDebugModel.BuildTargetFactionItems(
                provisionalSnapshot
            )
        T.truthy(#targetItems == 2,
            "provisional diplomacy identity is target-selectable")
        T.truthy(targetItems[2].id == "faction_provisional",
            "provisional identity remains hidden from source list")

        local rows =
            PNC.FactionDebugModel.BuildRows(snapshot, true)
        expectRowContaining(rows, "Registry", "revision 4")
        expectRowContaining(rows, "Your faction", "faction_player")
        expectRowContaining(rows, "Faction", "Test Cooperative")
        expectRowContaining(rows, "Archetype", "Settlement")
        expectRowContaining(rows, "Leader", "npc_one")
        expectRowContaining(rows, "Member Alice", "npc_one")
        expectRowContaining(rows, "  affiliation", "member / medic / senior")
        expectRowContaining(rows, "Diplomacy faction_player", "war / standing")
        expectRowContaining(rows, "Source -> target", "war / standing")
        expectRowContaining(rows, "Last action", "leader")
        expectRowContaining(rows, "    full episode key",
            "faction_source|faction_target|npc:attacker|npc:victim")
        expectRowContaining(rows, "#7 aggregation", "record_attack")
        local shortened = PNC.FactionDebugModel.ShortenID(
            "faction_source|faction_target|npc:attacker|npc:victim",
            24
        )
        T.truthy(#shortened <= 24, "long ID shortened visually")
        T.truthy(shortened ~=
            "faction_source|faction_target|npc:attacker|npc:victim",
            "short ID presentation differs")

        local dashboard =
            PNC.FactionDebugModel.BuildDashboard(snapshot, true)
        T.truthy(dashboard.status == "ready", "dashboard ready")
        T.truthy(dashboard.source.name == "Test Cooperative",
            "dashboard source")
        T.truthy(dashboard.forward.atWar == true, "dashboard war state")
        T.truthy(dashboard.reverse.revision == 4,
            "dashboard preserves directed reverse relation")
        T.truthy(dashboard.intent.attackAllowed == true,
            "dashboard intent")
        T.truthy(dashboard.activeEpisodeCount == 1,
            "dashboard episode count")
        T.truthy(dashboard.validation.ok == true,
            "dashboard invariant status")

        local overview = PNC.FactionDebugModel.BuildGUIRows(
            snapshot, true, nil, "overview"
        )
        expectRowContaining(overview, "Source faction", "Test Cooperative")
        expectRowContaining(overview, "Diplomatic state", "war")
        expectRowContaining(overview, "Invariant check", "PASS")

        local mobileRows = PNC.FactionDebugModel.BuildRows({
            factions = {},
            selectedFaction = {
                id = "faction_mobile",
                name = "Road Raiders",
                archetypeID = "looter",
                archetypeLabel = "Looter Gang",
                status = "active",
                mobile = {
                    active = true,
                    controlMode = "strategic",
                    pathMode = "player",
                    activity = "traveling_to_settlement",
                    groupState = "TRAVELING",
                    presence = "abstract",
                    travel = {
                        kind = "settlement",
                        startedAt = 24,
                        departureDay = 1,
                        destination = {
                            kind = "ai_settlement",
                            locationID = "aloc_settlement",
                            x = 80,
                            y = 90,
                            z = 0,
                        },
                    },
                    strategicTarget = {
                        kind = "player_base",
                        baseID = "base_player",
                        x = 10,
                        y = 20,
                        z = 0,
                    },
                    site = {
                        id = "site_staging",
                        home = { x = 1, y = 2, z = 0 },
                    },
                    nextMoveAt = 42,
                    relocationCount = 1,
                },
            },
            currentPlayerFactionID = "faction_player",
        }, true, nil)
        expectRowContaining(mobileRows, "Group type", "control=strategic")
        expectRowContaining(mobileRows, "Mobile state", "EN ROUTE")
        expectRowContaining(mobileRows, "Mobile objective", "player base")
        expectRowContaining(mobileRows, "Mobile target", "aloc_settlement")
        expectRowContaining(mobileRows, "Settlement travel", "day 1")

        local mobilePoolSnapshot = {
            currentPlayerFactionID = "faction_player",
            mobileGroups = {
                {
                    id = "faction_road",
                    name = "Street Nav Group",
                    archetypeID = "trader",
                    mobile = {
                        active = true,
                        activity = "street_roaming",
                        ambient = { objective = "road" },
                        presence = "abstract",
                    },
                },
                {
                    id = "faction_ai_travel",
                    name = "AI Settlement Travelers",
                    archetypeID = "refugee",
                    mobile = {
                        active = true,
                        activity = "traveling_to_settlement",
                        groupState = "TRAVELING",
                        presence = "abstract",
                        travel = {
                            destination = {
                                kind = "ai_settlement",
                                factionID = "faction_ai",
                                locationID = "ai_settlement",
                                x = 100,
                                y = 110,
                                z = 0,
                            },
                        },
                    },
                },
                {
                    id = "faction_player_travel",
                    name = "Player Colony Raiders",
                    archetypeID = "looter",
                    mobile = {
                        active = true,
                        activity = "traveling_to_settlement",
                        groupState = "TRAVELING",
                        presence = "abstract",
                        travel = {
                            destination = {
                                kind = "player_colony",
                                factionID = "faction_player",
                                baseID = "base_player",
                                locationID = "player_colony",
                                x = 200,
                                y = 210,
                                z = 0,
                            },
                        },
                    },
                },
                {
                    id = "faction_street",
                    name = "Street Wanderers",
                    archetypeID = "trader",
                    mobile = {
                        active = true,
                        activity = "street_roaming",
                        ambient = { objective = "shelter" },
                        presence = "live",
                    },
                },
            },
            selectedFaction = {
                id = "faction_player_travel",
                name = "Player Colony Raiders",
                mobile = {
                    active = true,
                    activity = "traveling_to_settlement",
                    groupState = "TRAVELING",
                    presence = "abstract",
                    travel = {
                        startedAt = 50,
                        departureDay = 2,
                        destination = {
                            kind = "player_colony",
                            factionID = "faction_player",
                            baseID = "base_player",
                            locationID = "player_colony",
                            x = 200,
                            y = 210,
                            z = 0,
                        },
                    },
                },
            },
        }
        local mobileItems = PNC.FactionDebugModel.BuildMobileItems(
            mobilePoolSnapshot)
        T.equal(#mobileItems, 4, "mobile tab lists every mobile group")
        T.equal(mobileItems[1].pool, "staging",
            "mobile tab starts with the road staging pool")
        T.equal(mobileItems[3].pool, "player_colony",
            "mobile tab isolates groups traveling toward the player colony")
        local poolCounts = PNC.FactionDebugModel.BuildMobilePoolCounts(
            mobilePoolSnapshot)
        T.equal(poolCounts.staging, 1, "staging pool count")
        T.equal(poolCounts.en_route, 2, "en-route pool count includes player target")
        T.equal(poolCounts.player_colony, 1, "player colony pool count")
        T.equal(poolCounts.ai_settlement, 1, "AI settlement pool count")
        T.equal(poolCounts.street_roaming, 1, "street roaming pool count")
        local playerFilterItems = PNC.FactionDebugModel.BuildMobileItems(
            mobilePoolSnapshot, "player_colony")
        T.equal(#playerFilterItems, 1,
            "player colony filter only shows player-bound travelers")
        T.equal(playerFilterItems[1].category, "player_colony",
            "player colony filter category")
        local aiFilterItems = PNC.FactionDebugModel.BuildMobileItems(
            mobilePoolSnapshot, "ai_settlement")
        T.equal(#aiFilterItems, 1,
            "AI settlement filter only shows AI-bound travelers")
        T.equal(aiFilterItems[1].category, "ai_settlement",
            "AI settlement filter category")
        local mobileTabRows = PNC.FactionDebugModel.BuildGUIRows(
            mobilePoolSnapshot, true, nil, "mobile")
        expectRowContaining(mobileTabRows, "WAITING ON ROAD", "1 group")
        expectRowContaining(mobileTabRows, "TRAVELING TO PLAYER COLONY", "1 group")
        expectRowContaining(mobileTabRows, "TRAVELING TO AI SETTLEMENT", "1 group")
        expectRowContaining(mobileTabRows, "Destination", "base_player")

        local diplomacy = PNC.FactionDebugModel.BuildGUIRows(
            snapshot, true, nil, "diplomacy"
        )
        expectRowContaining(diplomacy, "Source -> target state", "war")
        expectRowContaining(diplomacy, "Target -> source state", "hostile")
        expectRowContaining(diplomacy, "Intent rule", "at_war")

        local members = PNC.FactionDebugModel.BuildGUIRows(
            snapshot, true, nil, "members"
        )
        expectRowContaining(members, "Alice", "npc_one")
        expectRowContaining(members, "Selected presence revision", "0")

        local diagnostics = PNC.FactionDebugModel.BuildGUIRows(
            snapshot, true, nil, "diagnostics"
        )
        expectRowContaining(diagnostics, "Invariant validation", "PASS")
        expectRowContaining(diagnostics, "#7 aggregation", "record_attack")

        local populationPending = PNC.FactionDebugModel.BuildGUIRows({
            factions = {}, roster = {}, populationDirector = {
                currentSettlements = 0, currentGroups = 0,
                pendingSettlements = 1, pendingGroups = 1,
                bootstrapPhase = "STARTER_IMMEDIATE",
                starter = { completed = false },
            },
        }, true, nil, "overview")
        expectRowContaining(populationPending, "Population starter", "PENDING")
        expectRowContaining(populationPending, "Generated population", "pending=1/1")

        local unauthorized =
            PNC.FactionDebugModel.BuildRows(nil, false)
        expectRowContaining(
            unauthorized,
            "Access",
            "Admin/debug mode required"
        )
    end)

    T.test("faction_debug_overlay", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "client", "PNC/")
        local MODEL = ROOT .. "UI/Factions/FactionDebugModel/PNC_FactionDebugModel.lua"
        local OVERLAY = ROOT .. "UI/Factions/FactionDebugOverlay/PNC_FactionDebugOverlay.lua"

        ISUIElement = {}
        function ISUIElement:derive()
            local class = {}
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function ISUIElement:initialise() end
        function ISUIElement:render() end
        function ISUIElement:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                visible = true,
            }, { __index = self })
        end
        function ISUIElement:setCapture() end
        function ISUIElement:addToUIManager() self.added = true end
        function ISUIElement:removeFromUIManager() self.added = false end
        function ISUIElement:setVisible(value) self.visible = value end
        function ISUIElement:getIsVisible() return self.visible end
        function ISUIElement:bringToTop() end
        function ISUIElement:setX(value) self.x = value end
        function ISUIElement:setY(value) self.y = value end
        function ISUIElement:drawRect(_, _, width, height)
            assert(width ~= nil and height ~= nil,
                "drawRect received missing dimensions")
        end
        function ISUIElement:drawRectBorder(_, _, width, height)
            assert(width ~= nil and height ~= nil,
                "drawRectBorder received missing dimensions")
        end
        function ISUIElement:drawText() end
        function ISUIElement:drawTextRight() end
        function ISUIElement:drawTextCentre() end

        package.preload["ISUI/ISUIElement"] =
            function() return ISUIElement end

        local factionOverlayEnabled = false

        PNC = {
            Core = {
                Now = function() return 5000 end,
            },
            Network = {
                ClientState = {
                    factionDebugAuthorized = true,
                    factionDebug = {
                        registryRevision = 9,
                        generatedAt = 24,
                        selectedFactionID = "faction_source",
                        selectedTargetFactionID = "faction_target",
                        selectedNPCID = "npc_one",
                        factions = {
                            {
                                id = "faction_source",
                                name = "Source",
                            },
                            {
                                id = "faction_target",
                                name = "Target",
                            },
                        },
                        selectedFaction = {
                            id = "faction_source",
                            name = "Source",
                            archetypeID = "looter",
                            archetypeLabel = "Looter Gang",
                            status = "active",
                            revision = 3,
                            memberCount = 1,
                            playerMemberCount = 0,
                        },
                        selectedTargetFaction = {
                            id = "faction_target",
                            name = "Target",
                            archetypeID = "settler",
                            archetypeLabel = "Settlement",
                            status = "active",
                            revision = 2,
                        },
                        relationForward = {
                            state = "war",
                            previousState = "hostile",
                            standing = -60,
                            trust = -40,
                            fear = 20,
                            grievance = 80,
                            atWar = true,
                            revision = 4,
                            incidents = {},
                        },
                        relationReverse = {
                            state = "war",
                            atWar = true,
                            incidents = {},
                        },
                        intentPreview = {
                            intent = "attack",
                            reason = "factions_at_war",
                            attackAllowed = true,
                            pursueAllowed = true,
                            commandable = false,
                        },
                        intentTrace = {
                            selectedRule = "at_war",
                            fallback = false,
                        },
                        roster = {
                            {
                                id = "npc_one",
                                name = "Raider",
                                recordRevision = 8,
                                presenceRevision = 2,
                                affiliation = {
                                    factionID = "faction_source",
                                    role = "raider",
                                    rank = "member",
                                },
                            },
                        },
                        npcDiagnostics = {
                            {
                                npcID = "npc_one",
                                factionID = "faction_source",
                                factionName = "Source",
                                archetypeID = "looter",
                                intent = "attack",
                                intentReason = "factions_at_war",
                                attackAllowed = true,
                                atWarWithPlayer = true,
                                relationship = {
                                    exists = true,
                                    approval = 12,
                                    respect = 8,
                                    familiarity = 6,
                                    state = "neutral",
                                    previousState = "unknown",
                                    revision = 2,
                                },
                                morale = 3,
                                relationshipChanges = {
                                    {
                                        sequence = 4,
                                        targetKey =
                                            "player:Patrick:char_player",
                                        kind = "social_event",
                                        eventID = "social:test:1",
                                        memoryType = "treated_wound",
                                        knowledgeSource = "experienced",
                                        approvalDelta = 4,
                                        respectDelta = 2,
                                        familiarityDelta = 1,
                                        moraleDelta = 1,
                                        stateBefore = "unknown",
                                        stateAfter = "neutral",
                                    },
                                },
                            },
                        },
                        activeAggregationEpisodes = {},
                        reconciliationJobs = {},
                        telemetry = {
                            enabled = true,
                            count = 1,
                            maximum = 128,
                            entries = {
                                {
                                    sequence = 1,
                                    category = "intent",
                                    result = "attack",
                                },
                            },
                        },
                        validationResult = {
                            ok = true,
                            checks = 5,
                            errors = {},
                            warnings = {},
                        },
                    },
                },
            },
            Nameplates = {
                IsFactionDebugEnabled = function()
                    return factionOverlayEnabled
                end,
                SetFactionDebugEnabled = function(value)
                    factionOverlayEnabled = value == true
                    return factionOverlayEnabled
                end,
                ToggleFactionDebug = function()
                    factionOverlayEnabled = not factionOverlayEnabled
                    return factionOverlayEnabled
                end,
            },
        }

        local requests = {}
        PNC.Client = {
            CanUseDebug = function() return true end,
            RequestFactionDebug = function(sourceID, npcID, targetID)
                requests[#requests + 1] = {
                    sourceID = sourceID,
                    npcID = npcID,
                    targetID = targetID,
                }
                return true
            end,
        }

        Events = {
            OnResetLua = {
                Add = function() end,
            },
        }
        UIFont = {
            Small = "Small",
            Medium = "Medium",
        }
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
            }
        end
        getText = function(key) return key end

        T.load(MODEL)
        package.preload["PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel"] =
            function() return PNC.FactionDebugModel end
        T.load(OVERLAY)

        T.equal(
            PNC.FactionDebugOverlay.IsVisible(),
            false,
            "overlay defaults closed"
        )
        T.equal(
            PNC.FactionDebugOverlay.Toggle(),
            true,
            "overlay opens"
        )
        T.equal(
            PNC.FactionDebugOverlay.IsVisible(),
            true,
            "overlay visible"
        )
        T.equal(requests[1].sourceID, "faction_source",
            "selected source requested")
        T.equal(requests[1].targetID, "faction_target",
            "selected target requested")
        T.equal(requests[1].npcID, "npc_one",
            "selected NPC requested")

        local dashboard = PNC.FactionDebugOverlay.NewDashboard(
            0, 0, 430, 492
        )
        dashboard:prerender()
        dashboard:render()
        T.equal(dashboard.embedded, true,
            "dashboard is embedded inspector presentation")
        T.equal(
            PNC.FactionDebugOverlay.GetNPCDiagnostic("npc_one")
                .attackAllowed,
            true,
            "world overlay indexes authoritative NPC diagnostic"
        )
        local relationshipChange
        local relationshipChangeCount
        relationshipChange,
        relationshipChangeCount =
            PNC.FactionDebugOverlay.GetRelationshipChange("npc_one")
        T.equal(relationshipChange.memoryType, "treated_wound",
            "world overlay exposes social change type")
        T.equal(relationshipChange.approvalDelta, 4,
            "world overlay exposes social score delta")
        T.equal(relationshipChangeCount, 1,
            "world overlay counts unseen social changes")

        PNC.FactionDebugOverlay.SetSelection(
            "faction_source",
            "faction_target",
            "npc_one"
        )
        PNC.FactionDebugOverlay.Update()
        T.equal(#requests >= 2, true, "selection refresh requested")

        T.equal(
            PNC.FactionDebugOverlay.Toggle(),
            false,
            "overlay closes"
        )
        T.equal(
            PNC.FactionDebugOverlay.IsVisible(),
            false,
            "overlay no longer visible"
        )
    end)

    T.test("faction_diplomacy", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function saveSafe(value, seen)
            local kind = type(value)
            if kind == "nil" or kind == "string"
                or kind == "number" or kind == "boolean"
            then
                if kind == "number" and (
                    value ~= value or value == math.huge
                    or value == -math.huge
                ) then
                    error("non-finite persisted number")
                end
                return
            end
            if kind ~= "table" or getmetatable(value) ~= nil then
                error("unsafe persisted faction value: " .. kind)
            end
            seen = seen or {}
            if seen[value] then error("cycle in persisted faction data") end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe faction key")
                end
                saveSafe(item, seen)
            end
            seen[value] = nil
        end

        local worldHour = 200
        local globalData = {}
        local authorityEnabled = true

        -- Exercise shared math/types and the authoritative services under the same
        -- missing-next constraint as Project Zomboid's Kahlua runtime.
        next = nil

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        PNC.Core.IsAuthority = function() return authorityEnabled end
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionBalance.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionEmblems"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PNC_FactionIntent.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")

        PNC.Registry = {
            Data = {},
            Get = function(id) return PNC.Registry.Data[id] end,
            EnsureLoaded = function() return true end,
            MarkDirty = function() return true end,
        }

        T.load(SERVER .. "Factions/PNC_FactionTelemetry.lua")
        T.load(SERVER .. "Factions/PNC_FactionService.lua")
        T.load(SERVER .. "Factions/PNC_FactionIncidentService.lua")
        T.load(SERVER .. "Factions/PNC_FactionValidation.lua")

        local Factions = PNC.Factions
        local Types = PNC.FactionTypes
        local Math = PNC.FactionDiplomacyMath
        Factions.Load()

        local generated = {
            "faction_alpha",
            "faction_bravo",
            "faction_charlie",
            "faction_delta",
        }
        local generatedIndex = 0
        Factions.IDGenerator = function()
            generatedIndex = generatedIndex + 1
            return generated[generatedIndex]
        end

        local _, _, alpha = Factions.Create({
            name = "Alpha",
            archetypeID = "settler",
            createdAt = worldHour,
        })
        local _, _, bravo = Factions.Create({
            name = "Bravo",
            archetypeID = "looter",
            createdAt = worldHour,
        })
        local _, _, charlie = Factions.Create({
            name = "Charlie",
            archetypeID = "settler",
            createdAt = worldHour,
        })
        local _, _, delta = Factions.Create({
            name = "Delta",
            archetypeID = "refugee",
            createdAt = worldHour,
        })

        -- Policy generation is deterministic per faction and archetype.
        local normalizedAlpha = Types.NormalizeFaction(alpha, alpha.id)
        T.equal(normalizedAlpha.policy.aggression,
            alpha.policy.aggression, "deterministic policy")
        T.equal(bravo.policy.outsiderPolicy,
            "predatory", "looter policy")
        local authoredPolicy = Types.NewPolicy(
            "settler",
            "faction_authored",
            {
                aggression = 2,
                caution = -1,
                outsiderPolicy = "sheltering",
            }
        )
        T.equal(authoredPolicy.aggression, 1, "policy upper clamp")
        T.equal(authoredPolicy.caution, 0, "policy lower clamp")
        T.equal(authoredPolicy.outsiderPolicy,
            "sheltering", "authored outsider policy")

        local newRelation = Types.NewRelation(alpha.id, bravo.id)
        T.equal(newRelation.state, "unknown", "new relation unknown")
        T.equal(newRelation.standing, 0, "new relation standing")
        T.equal(newRelation.revision, 0, "new relation revision")

        -- Directed incidents affect only the observing/victim faction.
        local revisionBefore = Factions.Registry.revision
        local ok, reason = PNC.FactionIncidentService.AddIncident(
            alpha.id,
            bravo.id,
            "member_attacked_minor",
            {
                worldAgeHours = worldHour,
                externalID = "test:minor:1",
            }
        )
        T.truthy(ok, "minor incident accepted")
        local bravoToAlpha = Factions.GetRelation(bravo.id, alpha.id)
        T.equal(bravoToAlpha.standing, -8, "directed standing")
        T.equal(bravoToAlpha.trust, -10, "directed trust")
        T.equal(bravoToAlpha.grievance, 10, "directed grievance")
        T.equal(Factions.GetRelation(alpha.id, bravo.id), nil,
            "reverse relation remains absent")
        T.equal(Factions.Registry.revision,
            revisionBefore + 1, "incident registry revision")
        local duplicateRevision = Factions.Registry.revision
        T.equal(PNC.FactionIncidentService.AddIncident(
            alpha.id,
            bravo.id,
            "member_attacked_minor",
            {
                worldAgeHours = worldHour,
                externalID = "test:minor:1",
            }
        ), false, "duplicate incident rejected")
        T.equal(Factions.Registry.revision, duplicateRevision,
            "duplicate incident revision-neutral")

        -- Numeric normalization clamps malformed metrics.
        local clamped = Types.NormalizeRelation({
            standing = 500,
            trust = -500,
            fear = -20,
            grievance = 900,
        }, alpha.id, bravo.id)
        T.equal(clamped.standing, 100, "standing clamp")
        T.equal(clamped.trust, -100, "trust clamp")
        T.equal(clamped.fear, 0, "fear clamp")
        T.equal(clamped.grievance, 100, "grievance clamp")

        -- State entry and hysteresis are deterministic.
        local friendly = Types.NormalizeRelation({
            standing = 35,
            trust = 15,
            grievance = 10,
            lastEvaluatedAt = 1,
        }, alpha.id, charlie.id)
        T.equal(friendly.state, "friendly", "friendly entry")
        friendly.standing = 22
        friendly.trust = 5
        friendly.grievance = 25
        T.equal(Math.ResolveState(friendly, 2),
            "friendly", "friendly hysteresis")
        friendly.standing = 19
        T.equal(Math.ResolveState(friendly, 2),
            "neutral", "friendly exit")
        local hostile = Types.NormalizeRelation({
            standing = -50,
            grievance = 20,
            lastEvaluatedAt = 1,
        }, alpha.id, charlie.id)
        T.equal(hostile.state, "hostile", "hostile entry")
        hostile.standing = -31
        T.equal(Math.ResolveState(hostile, 2),
            "hostile", "hostile hysteresis")

        -- Coarse recalculation decays metrics from elapsed world age.
        local decayed = Math.RecalculateRelation(
            Types.NormalizeRelation({
                standing = 10,
                trust = -10,
                fear = 10,
                grievance = 10,
                lastEvaluatedAt = 24,
            }, alpha.id, delta.id),
            48
        )
        T.equal(decayed.standing, 9.95, "standing decay")
        T.equal(decayed.trust, -9.975, "trust decay")
        T.equal(decayed.fear, 9.9, "fear decay")
        T.equal(decayed.grievance, 9.98, "peace grievance decay")

        -- Official treaties are symmetric even though metrics remain directed.
        local registryBeforeWar = Factions.Registry.revision
        T.truthy(Factions.DeclareWar(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour,
                reason = "manual_debug",
                instigatorFactionID = alpha.id,
            }
        ), "war declaration")
        T.truthy(Factions.AreAtWar(alpha.id, charlie.id),
            "war symmetric")
        T.equal(Factions.Registry.revision,
            registryBeforeWar + 1, "war atomic registry revision")
        T.equal(Factions.DeclareWar(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour,
                reason = "manual_debug",
                instigatorFactionID = alpha.id,
            }
        ), false, "duplicate war idempotent")
        T.truthy(Factions.StartTruce(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 1,
                truceUntil = worldHour + 25,
                instigatorFactionID = alpha.id,
            }
        ), "truce starts")
        T.equal(Factions.AreAtWar(alpha.id, charlie.id),
            false, "truce ends war")
        T.equal(Factions.GetTruceUntil(alpha.id, charlie.id),
            worldHour + 25, "truce symmetric")
        T.truthy(Factions.MakePeace(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 2,
                instigatorFactionID = alpha.id,
            }
        ), "peace")
        T.equal(Factions.GetTruceUntil(alpha.id, charlie.id),
            0, "peace clears truce")

        -- Alliance operations are symmetric and audited.
        T.truthy(Factions.FormAlliance(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 3,
                instigatorFactionID = alpha.id,
                override = true,
            }
        ), "alliance")
        T.truthy(Factions.AreAllied(alpha.id, charlie.id),
            "alliance symmetric")
        T.truthy(Factions.BreakAlliance(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 4,
                instigatorFactionID = charlie.id,
            }
        ), "break alliance")
        T.equal(Factions.AreAllied(alpha.id, charlie.id),
            false, "alliance break symmetric")
        T.truthy(Factions.FormAlliance(
            bravo.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 5,
                instigatorFactionID = bravo.id,
                override = true,
            }
        ), "second alliance")
        T.truthy(PNC.FactionIncidentService.AddIncident(
            bravo.id,
            charlie.id,
            "member_attacked_minor",
            {
                worldAgeHours = worldHour + 6,
                externalID = "test:ally_attack",
            }
        ), "ally attack incident")
        T.equal(Factions.AreAllied(bravo.id, charlie.id),
            false, "attacking ally breaks alliance")

        T.truthy(Factions.StartTruce(
            alpha.id,
            charlie.id,
            {
                worldAgeHours = worldHour + 7,
                truceUntil = worldHour + 31,
                instigatorFactionID = alpha.id,
            }
        ), "second truce")
        T.truthy(PNC.FactionIncidentService.AddIncident(
            alpha.id,
            charlie.id,
            "member_attacked_minor",
            {
                worldAgeHours = worldHour + 8,
                externalID = "test:truce_attack",
            }
        ), "truce attack incident")
        T.truthy(Factions.AreAtWar(alpha.id, charlie.id),
            "truce attack renews war")

        -- Predatory looters are hostile to outsiders by default.
        local neutralLooter = PNC.FactionIntent.Resolve({
            archetypeID = "looter",
            policy = bravo.policy,
            diplomaticState = "neutral",
            observerStrength = 2,
            targetStrength = 1,
        })
        T.equal(neutralLooter.intent, "attack",
            "looter neutral attack")
        T.equal(neutralLooter.attackAllowed, true,
            "looter default hostility")
        local personalEnemy = PNC.FactionIntent.Resolve({
            archetypeID = "refugee",
            policy = bravo.policy,
            diplomaticState = "neutral",
            personalState = "enemy",
        })
        T.equal(personalEnemy.intent, "attack",
            "personal enemy attack intent")
        T.equal(personalEnemy.attackAllowed, true,
            "personal enemy allows a directed attack")
        local pacifiedLooter = PNC.FactionIntent.Resolve({
            archetypeID = "looter",
            policy = bravo.policy,
            diplomaticState = "war",
            playerPacified = true,
        })
        T.equal(pacifiedLooter.intent, "tolerate",
            "player-scoped pacification suppresses looter attack")
        T.equal(pacifiedLooter.attackAllowed, false,
            "pacification is nonlethal")
        T.truthy(PNC.FactionIntent.Resolve({
            archetypeID = "looter",
            playerPacified = true,
            immediateSelfDefense = true,
        }).attackAllowed, "self-defense overrides pacification")
        T.truthy(PNC.FactionIntent.Resolve({
            archetypeID = "trader",
            policy = charlie.policy,
            diplomaticState = "war",
        }).attackAllowed, "war intent lethal")
        T.equal(PNC.FactionIntent.Resolve({
            archetypeID = "refugee",
            policy = delta.policy,
            diplomaticState = "neutral",
        }).intent, "avoid", "refugee caution")
        local companionIntent = PNC.FactionIntent.Resolve({
            samePlayerOwnedFaction = true,
            targetIsOwner = true,
            commandable = true,
        })
        T.equal(companionIntent.intent, "obey",
            "player owner companion intent")
        T.truthy(companionIntent.commandable,
            "player owner commandable")

        -- Attack callbacks aggregate: first hit is minor, a death upgrades the same
        -- persisted episode and can escalate under victim policy.
        local invalidAttackRevision = Factions.Registry.revision
        T.equal(PNC.FactionIncidentService.RecordAttack(
            alpha.id,
            delta.id,
            {
                worldAgeHours = worldHour + 9,
                actorKey = "malformed",
                subjectKey = "npc:victim",
            }
        ), false, "malformed attack key rejected")
        T.equal(Factions.Registry.revision, invalidAttackRevision,
            "malformed attack key revision neutral")
        T.truthy(PNC.FactionIncidentService.RecordAttack(
            alpha.id,
            delta.id,
            {
                worldAgeHours = worldHour + 10,
                actorKey = "npc:attacker",
                subjectKey = "npc:victim",
            }
        ), "attack episode starts")
        T.truthy(PNC.FactionIncidentService.RecordAttack(
            alpha.id,
            delta.id,
            {
                worldAgeHours = worldHour + 10.001,
                actorKey = "npc:attacker",
                subjectKey = "npc:victim",
                killed = true,
            }
        ), "attack episode upgrades")
        local deltaRelation = Factions.GetRelation(delta.id, alpha.id)
        local attackIncidents = {}
        for _, incident in ipairs(deltaRelation.incidents) do
            if incident.type == "member_attacked_minor"
                or incident.type == "member_attacked_severe"
                or incident.type == "member_killed"
            then
                attackIncidents[#attackIncidents + 1] = incident
            end
        end
        T.equal(#attackIncidents, 1,
            "attack episode stores one combat incident")
        T.equal(attackIncidents[1].type,
            "member_killed", "episode upgraded to death")
        T.truthy(Factions.AreAtWar(alpha.id, delta.id),
            "death policy escalates")
        local episode = PNC.FactionIncidentService
            .GetActiveEpisodes()[1]
        T.truthy(episode ~= nil, "aggregation diagnostics available")
        T.equal(episode.hitCount, 2, "aggregation hit count")
        T.equal(episode.state, "upgraded_to_severe",
            "aggregation upgrade state")
        T.equal(episode.actorKey, "npc:attacker",
            "aggregation stable actor key")
        T.equal(PNC.FactionIncidentService.PumpRuntime(
            worldHour + 11
        ), 1, "aggregation expiry cleanup")
        T.equal(#PNC.FactionIncidentService.GetActiveEpisodes(), 0,
            "expired aggregation removed")

        -- Optional intent traces preserve the ordinary result and are read-only.
        local intentSpec = {
            archetypeID = "looter",
            policy = bravo.policy,
            diplomaticState = "neutral",
            observerStrength = 1,
            targetStrength = 2,
        }
        local ordinaryIntent = PNC.FactionIntent.Resolve(intentSpec)
        local tracedIntent = PNC.FactionIntent.ResolveWithTrace(intentSpec)
        T.equal(tracedIntent.result.intent, ordinaryIntent.intent,
            "intent trace matches ordinary result")
        T.equal(tracedIntent.result.reason, ordinaryIntent.reason,
            "intent trace matches ordinary reason")
        T.equal(tracedIntent.trace.selectedRule, ordinaryIntent.reason,
            "intent trace selected rule")

        -- Runtime telemetry is safe, bounded, copied, and revision-neutral.
        PNC.Config.Factions.EnableValidationTelemetry = true
        local telemetryRevision = Factions.Registry.revision
        PNC.Config.Factions.reconciliationBatchSize = 999999
        T.equal(PNC.FactionBalance.Get("reconciliationBatchSize"),
            128, "balance override clamped")
        PNC.Config.Factions.reconciliationBatchSize = nil
        for index = 1, 520 do
            PNC.FactionTelemetry.RecordCallback({
                operation = "test_callback",
                worldAgeHours = worldHour,
                result = "accepted",
                sequenceInput = index,
                unsafe = function() end,
            })
        end
        local telemetrySnapshot =
            PNC.FactionTelemetry.BuildSnapshot({ maximum = 600 })
        T.equal(telemetrySnapshot.count, 512,
            "telemetry bounded")
        T.equal(#telemetrySnapshot.entries, 512,
            "telemetry snapshot bounded")
        T.equal(telemetrySnapshot.entries[1].sequenceInput, 9,
            "telemetry FIFO deterministic")
        T.equal(telemetrySnapshot.entries[1].unsafe, nil,
            "telemetry strips functions")
        telemetrySnapshot.entries[1].result = "tampered"
        T.equal(PNC.FactionTelemetry.GetRecent(512)[1].result,
            "accepted", "telemetry reads copied")
        T.equal(Factions.Registry.revision, telemetryRevision,
            "telemetry revision neutral")
        T.equal(globalData.PNC_Factions, nil,
            "legacy faction ModData root is never allocated")

        -- Isolated scenarios are deterministic and never touch persistence.
        local scenarioRevision = Factions.Registry.revision
        local scenarioA = PNC.FactionValidation.RunScenario(
            "war_then_peace"
        )
        local scenarioB = PNC.FactionValidation.RunScenario(
            "war_then_peace"
        )
        T.equal(scenarioA.finalDiplomaticState,
            scenarioB.finalDiplomaticState,
            "scenario deterministic")
        T.equal(scenarioA.revisionDeltas.registry, 0,
            "scenario registry delta zero")
        T.equal(Factions.Registry.revision, scenarioRevision,
            "scenario preview persistence neutral")

        local repairRevision = Factions.Registry.revision
        Factions.Registry.byArchetype = {}
        T.truthy(PNC.FactionValidation.RepairSecondaryIndexes(),
            "safe secondary index repair")
        T.equal(Factions.Registry.revision, repairRevision + 1,
            "secondary repair increments registry once")
        T.equal(PNC.FactionValidation.RepairSecondaryIndexes(),
            false, "secondary repair deterministic")

        -- The read-only checker detects treaty asymmetry.
        local savedReverse = Types.NormalizeRelation(
            Factions.Registry.byID[delta.id].relations[alpha.id],
            delta.id,
            alpha.id
        )
        Factions.Registry.byID[delta.id]
            .relations[alpha.id].atWar = false
        local checkerRevision = Factions.Registry.revision
        local invalidPair = PNC.FactionValidation.CheckRelation(
            alpha.id, delta.id
        )
        T.equal(invalidPair.ok, false,
            "invariant checker detects asymmetric war")
        T.equal(Factions.Registry.revision, checkerRevision,
            "invariant checker read-only")
        Factions.Registry.byID[delta.id].relations[alpha.id] =
            savedReverse
        T.truthy(PNC.FactionValidation.CheckRegistry().ok,
            "registry invariants hold after restoration")

        -- Invalid time and non-authority mutations are rejected without revisions.
        local rejectedRevision = Factions.Registry.revision
        T.equal(Factions.DeclareWar(
            bravo.id,
            charlie.id,
            {
                worldAgeHours = 0 / 0,
                reason = "manual_debug",
                instigatorFactionID = bravo.id,
            }
        ), false, "invalid treaty time")
        authorityEnabled = false
        T.equal(PNC.FactionIncidentService.AddIncident(
            bravo.id,
            charlie.id,
            "member_rescued",
            {
                worldAgeHours = worldHour,
                externalID = "client:rejected",
            }
        ), false, "client mutation rejected")
        authorityEnabled = true
        T.equal(Factions.Registry.revision, rejectedRevision,
            "rejections revision-neutral")

        -- Unsupported diplomacy data is not migrated. Current normalizers retain only
        -- current-version faction fields and never synthesize directed relations from
        -- the removed top-level pair table.
        local currentOnly = Types.NormalizeFactionRegistry({
            schemaVersion = 6,
            revision = 4,
            byID = {
                [alpha.id] = alpha,
                [bravo.id] = bravo,
            },
            diplomacy = {
                [alpha.id .. "|" .. bravo.id] = {
                    factionAID = alpha.id, factionBID = bravo.id,
                    state = "war", changedAt = 12, revision = 3,
                },
            },
        })
        T.truthy(currentOnly.byID[alpha.id],
            "current faction remains normalizable")
        T.truthy(currentOnly.byID[bravo.id],
            "current second faction remains normalizable")
        T.equal(currentOnly.byID[alpha.id].relations[bravo.id], nil,
            "removed pair table does not synthesize a forward treaty")
        T.equal(currentOnly.byID[bravo.id].relations[alpha.id], nil,
            "removed pair table does not synthesize a reverse treaty")

        local manyIncidents = {
            {
                id = "audit:war",
                type = "war_declared",
                sourceFactionID = alpha.id,
                targetFactionID = bravo.id,
                occurredAt = 1,
                severity = 1,
                preserve = true,
            },
        }
        for index = 1, 70 do
            manyIncidents[#manyIncidents + 1] = {
                id = "ordinary:" .. tostring(index),
                type = "member_attacked_minor",
                sourceFactionID = alpha.id,
                targetFactionID = bravo.id,
                occurredAt = index + 1,
                severity = index / 100,
            }
        end
        local boundedRelation = Types.NormalizeRelation({
            incidents = manyIncidents,
        }, bravo.id, alpha.id)
        T.equal(#boundedRelation.incidents,
            PNC.FactionConstants.INCIDENT_LIMIT,
            "incident history bounded")
        local auditPreserved = false
        for _, incident in ipairs(boundedRelation.incidents) do
            if incident.id == "audit:war" then
                auditPreserved = true
            end
        end
        T.truthy(auditPreserved, "treaty audit preserved")
        saveSafe(Factions.Registry)
        saveSafe(migratedOnce)
        -- Child-domain writers borrow the canonical aggregate and mark its owner.
        local aggregate = Factions.Repository.GetRecord(alpha.id)
        T.truthy(aggregate)
        T.equal(aggregate, Factions.Registry.byID[alpha.id], "repository duplicated faction state")
        local priorFactionRevision = aggregate.revision
        local priorRegistryRevision = Factions.Registry.revision
        Factions.Repository.MarkChanged(aggregate)
        T.equal(aggregate.revision, priorFactionRevision + 1)
        T.equal(Factions.Registry.revision, priorRegistryRevision + 1)
        T.equal(Factions.Repository.IsAuthority, Factions.Internal.authority)
        T.equal(Types.NormalizeTargetPoint, Types.Internal.NormalizeTargetPoint)
        T.equal(Types.NormalizeExcursion, Types.Internal.NormalizeExcursion)
    end)

    T.test("faction_emblem_renderer", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local CLIENT =
            T.path("ProjectHoomans", "client", "PNC/")

        T.addPackagePaths()
        PNC = {}
        require "PsychopatzCore/Actors/PsychopatzFactionEmblems"

        local textureLoads = 0
        function getTexture(path)
            textureLoads = textureLoads + 1
            return path
        end

        T.load(
            T.path("PsychopatzCore", "runtime_client", "")
                .. "PsychopatzCore/UI/Components/PsychopatzFactionEmblemRenderer.lua"
        )

        local rectangles = 0
        local borders = 0
        local layers = {}
        local target = {}
        function target:drawRect()
            rectangles = rectangles + 1
        end
        function target:drawRectBorder()
            borders = borders + 1
        end
        function target:drawTextureScaledAspect(
            texture,
            x,
            y,
            width,
            height,
            alpha,
            r,
            g,
            b
        )
            layers[#layers + 1] = {
                texture = texture,
                x = x,
                y = y,
                width = width,
                height = height,
                alpha = alpha,
                r = r,
                g = g,
                b = b,
            }
        end

        local emblem = (require "PsychopatzCore/Actors/PsychopatzFactionEmblems").Normalize({
            backgroundColorID = "blue",
            layers = {
                {
                    symbolID = "House",
                    colorID = "white",
                    scale = 0.95,
                },
                {
                    symbolID = "Star",
                    colorID = "gold",
                    scale = 0.45,
                    offsetX = 0.08,
                    offsetY = -0.08,
                },
            },
        }, "settler", "renderer")

        local BannerRenderer = PsychopatzCore.FactionEmblemRenderer
        T.equal(BannerRenderer.Draw, nil,
            "legacy square emblem Draw API must be retired")
        T.truthy(BannerRenderer.DrawBanner(
            target,
            emblem,
            10,
            20,
            40,
            56,
            { nowMs = 0 }
        ), "banner renderer rejected valid emblem")
        T.truthy(rectangles > 0,
            "banner renderer did not draw banner cloth")
        T.truthy(#layers == 2,
            "banner renderer did not composite all emblem layers onto cloth")
        T.truthy(layers[1].texture
            == "media/ui/LootableMaps/map_house.png",
            "banner renderer did not resolve vanilla symbol texture")

        -- Compact map-marker banner size (18x26) also renders cleanly and reuses cached textures.
        T.truthy(BannerRenderer.DrawBanner(
            target,
            emblem,
            10,
            20,
            18,
            26,
            { nowMs = 250 }
        ), "banner renderer rejected compact map size")
        T.truthy(textureLoads == 2,
            "symbol textures were not cached by stable ID")
    end)
end)

return T.finish("factions_communities.factions_communities_alpha")
