-- Consolidated ProjectHoomans domain test suite: abstract_world_travel/abstract_world_travel_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("abstract_world_travel.abstract_world_travel_bravo", function()
    T.test("mobile_departure", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        function isClient() return false end
        function isServer() return true end
        function getGameTime()
            return { getWorldAgeHours = function() return 48 end }
        end

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")
        T.load(SHARED .. "Communities/PNC_CommunityMath.lua")
        T.load(SHARED .. "Communities/PNC_CommunityTypes.lua")
        T.load(SHARED .. "Director/PNC_DirectorConfig.lua")

        local registry = {}
        local locations = {}
        local groups = {}
        local updates = 0
        local traversalStarts = 0

        local function copy(value)
            return PNC.Core.DeepCopy(value)
        end

        local function faction(id)
            return registry[id]
        end

        PNC.Factions = {
            Registry = { byID = registry },
            Get = faction,
            IsMobileGroup = function(value)
                return value and value.mobile and value.mobile.active == true
            end,
            UpdateMobileGroup = function(id, patch)
                local value = registry[id]
                for key, item in pairs(patch or {}) do
                    value.mobile[key] = copy(item)
                end
                updates = updates + 1
                return true, "updated", copy(value.mobile)
            end,
        }

        PNC.Communities = {
            ListSites = function()
                return {
                    {
                        id = "community_site_ai",
                        home = { x = 500, y = 500, z = 0, radius = 12 },
                        bounds = {
                            minX = 490, minY = 490, maxX = 510, maxY = 510,
                            minZ = 0, maxZ = 0,
                        },
                        occupantCommunityID = "community_ai",
                    },
                    {
                        id = "community_site_player",
                        home = { x = 200, y = 200, z = 0, radius = 12 },
                        bounds = {
                            minX = 190, minY = 190, maxX = 210, maxY = 210,
                            minZ = 0, maxZ = 0,
                        },
                        occupantCommunityID = "community_player",
                    },
                }
            end,
            Get = function(id)
                return id == "community_ai"
                    and { id = id, factionID = "faction_ai" }
                    or id == "community_player"
                        and { id = id, factionID = "faction_player" }
                    or nil
            end,
        }

        PNC.AbstractLocations = {
            RegisterSite = function(site)
                local location = {
                    id = "aloc_" .. site.id,
                    type = "SETTLEMENT",
                    x = site.home.x,
                    y = site.home.y,
                    z = site.home.z,
                }
                locations[location.id] = location
                return location, "registered"
            end,
            Get = function(id) return locations[id] end,
        }
        PNC.SettlementRepository = {
            State = { bases = {} },
        }
        PNC.BaseService = {
            BuildSnapshot = function(base)
                return { geometry = base.geometry }
            end,
        }

        groups = {
            faction_looters = {
                id = "agroup_faction_looters",
                location = { id = "aloc_mobile_origin" },
                state = "TRAVELING",
                targetLocation = { id = "aloc_old_road_sample" },
            },
        }
        PNC.AbstractGroups = {
            FindByFactionID = function(id) return groups[id] end,
            HasLiveMembers = function() return false end,
        }
        PNC.AbstractGroupManagerInternal = {
            Touch = function() end,
        }
        PNC.AbstractTraversal = {
            Begin = function()
                traversalStarts = traversalStarts + 1
                return true, "travel_started"
            end,
        }

        registry.faction_looters = {
            id = "faction_looters",
            status = "active",
            archetypeID = "looter",
            mobile = {
                active = true,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_AMBIENT,
                activity = PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
                ambient = {
                    objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
                },
                site = {
                    id = "community_site_origin",
                    home = { x = 100, y = 100, z = 0, radius = 12 },
                },
                lastDepartureAt = -1,
            },
        }
        registry.faction_ai = {
            id = "faction_ai",
            playerMemberKeys = {},
        }
        registry.faction_player = {
            id = "faction_player",
            playerMemberKeys = { player_one = true },
        }

        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Core.lua")
        T.load(SERVER ..
            "Director/MobileGroupDirector/PNC_MobileGroupDirector_DepartureTargets.lua")
        T.load(SERVER ..
            "Director/MobileGroupDirector/PNC_MobileGroupDirector_Departures.lua")

        local Director = PNC.MobileGroupDirector
        local H = PNC.MobileGroupDirectorInternal
        Director.DailyDepartureRoll = function() return 0 end

        T.equal(H.NextDailyDepartureAt(5), 6,
            "daily departure starts at daytime after a nighttime initialization")
        T.equal(H.NextDailyDepartureAt(6), 6,
            "daily departure can run immediately at daytime initialization")
        T.equal(H.NextDailyDepartureAt(20), 30,
            "daily departure rolls forward to the next daytime window")

        local targetWithoutPlayerBase = T.truthy(
            H.ResolveSettlementDepartureTarget(registry.faction_looters),
            "hostile group receives an AI settlement target"
        )
        T.equal(targetWithoutPlayerBase.kind, "ai_settlement",
            "hostile group cannot target a player colony before a base exists")
        T.equal(targetWithoutPlayerBase.siteID, "community_site_ai",
            "unbased player community is not reclassified as an AI settlement")

        PNC.SettlementRepository.State.bases.base_player = {
            id = "base_player",
            factionId = "faction_player",
            baseZoneId = "base_zone_player",
            geometry = {
                minX = 700, minY = 700, maxX = 720, maxY = 720,
                minZ = 0, maxZ = 0,
            },
        }
        T.equal(H.PlayerBaseCount(), 1,
            "player base gate recognizes a registered player base")

        local target = T.truthy(
            H.ResolveSettlementDepartureTarget(registry.faction_looters),
            "hostile group receives a settlement target after player base creation"
        )
        T.equal(target.kind, "player_colony",
            "hostile group prefers a player colony once a base exists")
        T.equal(target.siteID, "community_site_player",
            "player settlement target carries its site identity")

        registry.faction_trader = {
            id = "faction_trader",
            status = "active",
            archetypeID = "trader",
            mobile = {
                active = true,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_AMBIENT,
                activity = PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
                ambient = {
                    objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
                },
                site = {
                    id = "community_site_origin",
                    home = { x = 100, y = 100, z = 0, radius = 12 },
                },
                lastDepartureAt = -1,
            },
        }
        local peacefulTarget = T.truthy(
            H.ResolveSettlementDepartureTarget(registry.faction_trader),
            "peaceful group receives a settlement target"
        )
        T.equal(peacefulTarget.kind, "ai_settlement",
            "peaceful group prefers an AI settlement")
        local peacefulStarted, peacefulReason = Director.StartSettlementTravel(
            "faction_trader",
            peacefulTarget,
            48
        )
        T.truthy(peacefulStarted, peacefulReason)
        T.equal(registry.faction_trader.mobile.travel.purpose,
            PNC.FactionConstants.MOBILE_TRAVEL_PURPOSE_ADMISSION,
            "non-hostile settlement travel carries the admission purpose")
        registry.faction_trader.mobile.activity =
            PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING
        registry.faction_trader.mobile.travel = nil
        registry.faction_trader.mobile.ambient = {
            objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
        }
        registry.faction_trader.mobile.lastDepartureAt = 48
        registry.faction_trader.mobile.ambient = nil
        registry.faction_trader.mobile.visit = { expiresAt = 47 }
        T.truthy(H.IsStreetRoaming(registry.faction_trader),
            "expired settlement visits can re-enter the normal departure pool")
        registry.faction_trader.mobile.visit.expiresAt = 49
        T.falsy(H.IsStreetRoaming(registry.faction_trader),
            "active settlement visits keep the group out of the departure pool")
        registry.faction_trader.mobile.visit = nil
        registry.faction_trader.mobile.ambient = {
            objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
        }

        local started, reason = Director.StartSettlementTravel(
            "faction_looters",
            target,
            48
        )
        T.truthy(started, reason)
        T.equal(registry.faction_looters.mobile.activity,
            PNC.FactionConstants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT,
            "departure persists the explicit travel activity")
        T.equal(registry.faction_looters.mobile.travel.destination.kind,
            "player_colony",
            "departure persists the selected settlement kind")
        T.equal(registry.faction_looters.mobile.travel.purpose,
            PNC.FactionConstants.MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT,
            "looter settlement travel remains on the hostile encounter path")
        T.equal(registry.faction_looters.mobile.lastDepartureAt, 48,
            "departure persists the daily attempt timestamp")
        T.equal(groups.faction_looters.state, "ARRIVED",
            "departure supersedes an in-flight ambient road leg")
        T.equal(groups.faction_looters.targetLocation, nil,
            "old ambient road target is cleared before settlement travel")
        T.equal(traversalStarts, 1,
            "abstract group starts the existing traversal")

        local before = updates
        local moved = Director.PumpDepartures(48, 1)
        T.equal(moved, 0, "a traveling group cannot depart twice in one day")
        T.equal(updates, before, "same-day pump does not rewrite traveling state")

        registry.faction_trader.mobile.lastDepartureAt = -1
        registry.faction_trader_two = {
            id = "faction_trader_two",
            status = "active",
            archetypeID = "trader",
            mobile = {
                active = true,
                controlMode = PNC.FactionConstants.MOBILE_CONTROL_AMBIENT,
                activity = PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING,
                ambient = {
                    objective = PNC.FactionConstants.MOBILE_AMBIENT_ROAD,
                },
                site = {
                    id = "community_site_origin",
                    home = { x = 100, y = 100, z = 0, radius = 12 },
                },
                lastDepartureAt = -1,
            },
        }
        local budgetMoved = Director.PumpDepartures(72, 1)
        T.equal(budgetMoved, 1, "daily departure budget caps movement")
        T.equal(registry.faction_trader_two.mobile.lastDepartureAt, -1,
            "budget overflow keeps the next group's daily chance available")
    end)

    T.test("mobile_rain_shelter", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        function isClient() return false end
        function isServer() return true end

        local currentRain = 0.0
        local currentTemp = 18.0
        local climateCalls = 0
        function getClimateManager()
            climateCalls = climateCalls + 1
            return {
                getRainIntensity = function() return currentRain end,
                getTemperature = function() return currentTemp end,
            }
        end

        local fakeNowMs = 1000
        PNC = {
            Core = { Now = function() return fakeNowMs end },
            Const = {
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ROAM_MODE_ROAD = "road",
                ROAM_MODE_SHELTER = "shelter",
                ROAM_TARGET_RADIUS = 12,
            },
            FactionConstants = {
                MOBILE_CONTROL_AMBIENT = "ambient",
                MOBILE_CONTROL_STRATEGIC = "strategic",
                MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT = "traveling_to_settlement",
                MOBILE_AMBIENT_DAY = "day",
                MOBILE_AMBIENT_NIGHT = "night",
                MOBILE_AMBIENT_ROAD = "road",
                MOBILE_AMBIENT_SHELTER = "shelter",
                MOBILE_AMBIENT_DAY_START_HOUR = 6,
                MOBILE_AMBIENT_NIGHT_START_HOUR = 19,
                MOBILE_AMBIENT_CHECK_HOURS = 1,
                MOBILE_AMBIENT_OBJECTIVE_HOURS = 4,
                MOBILE_AMBIENT_RETRY_HOURS = 0.5,
            },
            DirectorConfig = {},
        }

        -- Load WeatherDressingService for its real hysteretic O(1) weather cache
        T.load(SERVER .. "World/PNC_WeatherDressingService.lua")

        local releasedReasons = {}
        PNC.AmbientVisitService = {
            IsActive = function() return true end,
            ReleaseMobileShelter = function(rec, reason)
                releasedReasons[#releasedReasons + 1] = { id = rec.id, reason = reason }
                return true
            end,
        }

        local neutralMember = { id = "neutral_1", alive = true }
        PNC.Registry = {
            Get = function(id)
                if id == "neutral_1" then return neutralMember end
                return nil
            end,
        }

        local roadCalls = 0
        local shelterCalls = 0
        local H = {
            Internal = {
                AmbientTargets = {
                    beginDiagnosticTiming = function() return nil, nil end,
                    endDiagnosticTiming = function() end,
                    finite = function(v, fb) return tonumber(v) or fb end,
                    shelterTargetIsLocal = function() return true end,
                },
                ambientOwnershipSnapshot = function() return {} end,
                updateMobile = function(faction, patch)
                    for k, v in pairs(patch) do faction.mobile[k] = v end
                    return faction
                end,
                memberRecords = function() return { neutralMember } end,
            },
            FindRoadTarget = function()
                roadCalls = roadCalls + 1
                return { kind = "road", x = 100, y = 100, z = 0, radius = 10 }
            end,
            FindShelterTarget = function()
                shelterCalls = shelterCalls + 1
                return {
                    kind = "building",
                    siteID = "shelter_bldg_1",
                    x = 120, y = 120, z = 0,
                    bounds = { minX = 115, minY = 115, maxX = 125, maxY = 125, minZ = 0, maxZ = 0 },
                }
            end,
            IsValidShelterSite = function() return true end,
            SyncAbstractObjective = function() end,
            RepairMobileOrders = function() end,
        }
        PNC.MobileGroupDirectorInternal = H

        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Ambient_Objective.lua")

        -- Re-bind stubs after loading Ambient_Objective and before loading Ambient_Refresh.
        H.Internal.updateMobile = function(faction, patch)
            for k, v in pairs(patch) do faction.mobile[k] = v end
            return faction
        end
        H.FindRoadTarget = function()
            roadCalls = roadCalls + 1
            return { kind = "road", x = 100, y = 100, z = 0, radius = 10 }
        end
        H.FindShelterTarget = function()
            shelterCalls = shelterCalls + 1
            return {
                kind = "building",
                siteID = "shelter_bldg_1",
                x = 120, y = 120, z = 0,
                bounds = { minX = 115, minY = 115, maxX = 125, maxY = 125, minZ = 0, maxZ = 0 },
            }
        end
        H.PlayerOwnershipSnapshot = function() return {} end
        H.IsValidShelterSite = function() return true end
        H.SyncAbstractObjective = function() end
        H.RepairMobileOrders = function() end

        T.load(SERVER .. "Director/MobileGroupDirector/PNC_MobileGroupDirector_Ambient_Refresh.lua")

        local faction = {
            id = "neutral_group_1",
            archetypeID = "neutral",
            memberIDs = { neutral_1 = true },
            mobile = {
                controlMode = "ambient",
                revision = 1,
                ambient = {},
            },
        }

        -- 1. Daytime dry -> road roaming
        currentRain = 0.0
        fakeNowMs = 10000
        PNC.WeatherDressingService.NextSampleAt = 0
        local ctxDry = { ambientTargetSelectionBudget = 2 }
        faction = H.RefreshAmbient(faction, 12.0, ctxDry)
        T.equal(faction.mobile.ambient.objective, "road", "dry daytime neutral group takes road objective")
        T.equal(faction.mobile.ambient.rainShelter, false, "rainShelter flag is false when dry")

        -- 2. Daytime heavy rain (>= 0.25) -> switches to existing shelter pipeline
        currentRain = 0.40
        fakeNowMs = 30000
        PNC.WeatherDressingService.NextSampleAt = 0
        local ctxRain = { ambientTargetSelectionBudget = 2 }
        local callsBefore = climateCalls
        faction = H.RefreshAmbient(faction, 12.2, ctxRain)
        T.equal(faction.mobile.ambient.objective, "shelter", "raining daytime neutral group seeks shelter")
        T.equal(faction.mobile.ambient.rainShelter, true, "marks shelter as rain-driven")
        T.equal(shelterCalls, 1, "reuses existing FindShelterTarget")
        T.equal(ctxRain.rainShelterActive, true, "caches rain state on pump context")
        -- Second call with same pump context makes zero extra ClimateManager calls
        H.IsRainShelterActive(ctxRain)
        T.equal(climateCalls, callsBefore + 1, "context cache avoids repeated ClimateManager calls")

        -- 3. Hysteresis: light drizzle (0.18 > 0.12) keeps neutral group sheltered without flapping
        currentRain = 0.18
        fakeNowMs = 50000
        PNC.WeatherDressingService.NextSampleAt = 0
        local ctxDrizzle = { ambientTargetSelectionBudget = 2 }
        faction = H.RefreshAmbient(faction, 12.5, ctxDrizzle)
        T.equal(faction.mobile.ambient.objective, "shelter", "hysteresis keeps group sheltered in lingering drizzle")

        -- 4. Rain stops during daytime -> releases shelter cleanly with weather_cleared reason and resumes road
        releasedReasons = {}
        currentRain = 0.0
        fakeNowMs = 70000
        PNC.WeatherDressingService.NextSampleAt = 0
        local ctxClear = { ambientTargetSelectionBudget = 2 }
        faction = H.RefreshAmbient(faction, 13.0, ctxClear)
        T.equal(faction.mobile.ambient.objective, "road", "resumes road roaming once rain stops")
        T.equal(#releasedReasons, 1, "releases mobile shelter lease when rain clears")
        T.equal(releasedReasons[1].reason, "mobile_shelter_weather_cleared", "records weather_cleared release reason")

        -- 5. Nighttime dry still shelters as before
        currentRain = 0.0
        fakeNowMs = 90000
        PNC.WeatherDressingService.NextSampleAt = 0
        local ctxNight = { ambientTargetSelectionBudget = 2 }
        faction = H.RefreshAmbient(faction, 21.0, ctxNight)
        T.equal(faction.mobile.ambient.objective, "shelter", "dry nighttime still uses shelter objective")
        T.equal(faction.mobile.ambient.rainShelter, false, "nighttime dry shelter is not flagged as rainShelter")
    end)

    T.test("mobile_traversal_lifecycle", function()
        -- uses shared kernel T
        local now = 100
        local live = true
        local emitted = {}

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Registry = {
                Get = function()
                    return { alive = true, presenceState = live and "live" or "abstract" }
                end,
                GetLiveZombie = function()
                    return live and {} or nil
                end,
            },
            HoomansWorldView = {
                Emit = function(eventName)
                    emitted[#emitted + 1] = eventName
                end,
            },
            AbstractLocations = {
                Depart = function() end,
                Arrive = function() end,
            },
            AbstractGroupManagerInternal = { Touch = function() end },
            DirectorConfig = {},
        }

        PNC.AbstractGroups = {
            SetState = function(group, state, at, endsAt)
                group.state = state
                group.stateStartedAt = at
                group.stateEndsAt = endsAt
                return true
            end,
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Director/AbstractGroupManager/PNC_AbstractGroupManager_ThreatAndLOD.lua"
        )
        local Groups = PNC.AbstractGroups

        local group = {
            id = "agroup_mobile",
            memberIds = { "npc_mobile" },
            state = "TRAVELING",
            targetLocation = { id = "road_target" },
            mobileAmbient = true,
            simulation = { lod = "ACTIVE" },
        }

        local lod = Groups.RefreshLOD(group, now)
        T.equal(lod, "ACTIVE", "live group remains active")
        T.equal(group.state, "ACTIVE",
            "stale live traversal shadow is repaired")
        T.equal(group.targetLocation, nil,
            "stale live traversal target is cleared")
        T.truthy(emitted[1] == "GROUP_LIVE_TRAVEL_REPAIRED",
            "live traversal repair emits an observable event")

        group.state = "TRAVELING"
        group.targetLocation = { id = "directed_target" }
        group.mobileAmbient = false
        local directedLod = Groups.RefreshLOD(group, now + 1)
        T.equal(directedLod, "ACTIVE", "directed live group remains active")
        T.equal(group.state, "TRAVELING",
            "directed live traversal state is preserved")
        T.equal(group.targetLocation.id, "directed_target",
            "directed live traversal target is preserved")

        live = false
        group.state = "ACTIVE"
        group.simulation.lod = "ACTIVE"
        local abstractLod = Groups.RefreshLOD(group, now + 1)
        T.equal(abstractLod, "ABSTRACT", "abstract group transitions to abstract LOD")
        T.equal(group.state, "ARRIVED", "abstracted non-traveling group arrives")
    end)

    T.test("native_path_stall", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1400
        local invalidations = 0
        local interactions = 0
        local fallbackActivations = 0
        local diagnosticFallbacks = 0
        local lane = {
            phase = "active",
            navigationProvider = "engine_path",
            goal = { x = 5.5, y = 0.5, z = 0, mode = "walk" },
            stopDistance = 0.45,
            bestGoalDistance = 5,
            lastGoalProgressAt = 1000,
            lastProgressAt = 1000,
            visualMovingUntil = 0,
        }
        local navigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        local record = { id = "native-stall", runtime = {
            pathing = lane,
            localNavigation = navigation,
        } }
        local body = {
            getX = function() return 0.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Core = { Now = function() return now end },
            Const = { ENGINE_PATH_FALLBACK_COOLDOWN_MS = 2000 },
            NavigationRouter = {
                ActivateFallback = function(_, reason, durationMs)
                    fallbackActivations = fallbackActivations + 1
                    T.equal(reason, "native_stall_backoff",
                        "native fallback reason")
                    T.equal(durationMs, 2000,
                        "native fallback cooldown")
                    return true
                end,
            },
            PerformanceScalingDiagnostics = {
                RecordPathPump = function() end,
                Increment = function(name)
                    if name == "Pathing.NativeFallbacks" then
                        diagnosticFallbacks = diagnosticFallbacks + 1
                    end
                end,
            },
            PathService = { Internal = {} },
            EnginePathPlanner = {
                Pump = function() return true, "native_behavior_pending" end,
                Invalidate = function(_, reason)
                    invalidations = invalidations + 1
                    if invalidations == 1 then
                        T.equal(reason, "native_stall_door_open",
                            "stall recovery invalidation reason")
                    elseif invalidations == 2 then
                        T.equal(reason, "native_progress_timeout",
                            "native timeout invalidation reason")
                    else
                        T.equal(reason, "native_path_fallback",
                            "native fallback invalidation reason")
                    end
                    navigation.nativeActive = false
                    return true
                end,
                Internal = {
                    GetNativeTraversalState = function() return nil end,
                },
            },
        }

        local Internal = PNC.PathService.Internal
        Internal.Core = {
            Now = function() return now end,
            Distance = function(x1, y1, x2, y2)
                local dx = x2 - x1
                local dy = y2 - y1
                return math.sqrt(dx * dx + dy * dy)
            end,
        }
        Internal.INTERACTION_STALL_MS = 260
        Internal.PROGRESS_TIMEOUT_MS = 2200
        Internal.LOCOMOTION_VISUAL_LEASE_MS = 120
        Internal.ensureMoveLane = function() return lane end
        Internal.repairInvalidBodyPosition = function() return false end
        Internal.applyCombatFacing = function() end
        Internal.hasActiveAttack = function() return false end
        Internal.consumeMoveIntent = function() return nil end
        Internal.isDoorCollision = function() return false end
        Internal.hasClosedPassageToward = function() return false end
        Internal.refreshResolvedLocomotion = function() return "walk" end
        Internal.setWalkAnim = function() end
        Internal.syncRecordPosition = function() end
        Internal.isAtGoal = function() return false end
        Internal.describeGoal = function() return "5.5,0.5,0" end
        Internal.logMoveWarning = function() end
        Internal.logMoveDebug = function() end
        Internal.tryDoorOrWindowInteraction = function()
            interactions = interactions + 1
            return true, "door_open"
        end
        Internal.clearBlockedStep = function() end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Motion.lua")
        local PathService = PNC.PathService

        local handled, state = PathService.Pump(record, body, "test")
        T.truthy(handled, "native stall remains handled during recovery")
        T.equal(state, "door_open", "native stall opens the blocking door")
        T.equal(interactions, 1, "native stall invokes passage recovery")
        T.equal(invalidations, 1, "opened door invalidates the stale native route")
        T.equal(lane.lastGoalProgressAt, now,
            "door recovery resets the goal-progress watchdog")

        -- A route that keeps reporting a live native controller but never changes its
        -- physical goal distance must yield to the scripted mover instead of sitting
        -- in repeated native retries.
        Internal.tryDoorOrWindowInteraction = function() return false end
        lane.navigationProvider = "engine_path"
        lane.noProgressCount = 0
        lane.nativeStallRecoveryCount = 0
        lane.lastGoalProgressAt = 1000
        lane.lastProgressAt = 1000
        navigation.nativeActive = true
        now = 4000
        handled, state = PathService.Pump(record, body, "test_timeout")
        T.truthy(handled and state == "native_repath",
            "first native timeout did not request one bounded replan")
        T.equal(lane.noProgressCount, 1,
            "first native timeout did not record missing progress")

        navigation.nativeActive = true
        now = 7000
        handled, state = PathService.Pump(record, body, "test_timeout")
        T.truthy(handled and state == "native_path_fallback",
            "repeated native timeout did not switch to scripted fallback")
        T.equal(lane.navigationProvider, nil,
            "native fallback left the stale provider on the active lane")
        T.equal(lane.ownerMode, "fake_locomotion",
            "native fallback did not transfer movement ownership")
        T.equal(lane.fallbackCount, 1,
            "native fallback was not recorded on the movement lane")
        T.equal(fallbackActivations, 1,
            "native fallback was not activated exactly once")
        T.equal(diagnosticFallbacks, 1,
            "native fallback was not exposed to diagnostics")
    end)

    T.test("navigation_router", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_NavigationRouter.lua"

        local plannerCalls = 0
        local plannerClears = 0
        local plannerInvalidations = 0
        local routerNow = 0

        PNC = {
            Core = { Now = function() return routerNow end },
            EnginePathPlanner = {
                CanUseNativePath = function(body)
                    if body and body.nativeUnsafe == true then
                        return false, "native_behavior_unavailable"
                    end
                    return true
                end,
                GetSteeringTarget = function(_, _, target)
                    plannerCalls = plannerCalls + 1
                    return {
                        x = target.x - 1,
                        y = target.y,
                        z = target.z,
                        mode = target.mode,
                        stopDistance = 0.35,
                    }
                end,
                Clear = function()
                    plannerClears = plannerClears + 1
                end,
                Invalidate = function(_, reason)
                    T.truthy(reason == "test_stall")
                    plannerInvalidations = plannerInvalidations + 1
                    return true
                end,
            },
        }

        T.load(FILE)

        local combatRecord = {
            activeBehavior = "FollowOwner:moving",
            runtime = {
                target = { kind = "zombie" },
                combatBlockReason = "engaging_zombie",
            },
        }
        local policy, provider = PNC.NavigationRouter.Resolve(
            combatRecord,
            "investigating_last_seen"
        )
        T.truthy(policy == "combat", "active combat did not select combat policy")
        T.truthy(provider == "engine_path",
            "combat policy did not select native engine pathing")
        T.truthy(plannerCalls == 0, "policy resolution invoked native planning")

        local unsafeRecord = { runtime = {} }
        local unsafePolicy, unsafeProvider = PNC.NavigationRouter.Resolve(
            unsafeRecord,
            "follow_owner",
            nil,
            { nativeUnsafe = true }
        )
        T.truthy(unsafePolicy == "local" and unsafeProvider == "engine_path",
            "body without a native behavior escaped unified native ownership")
        T.truthy(unsafeRecord.runtime.navigationRouter.lastFallbackReason
                == "native_behavior_unavailable",
            "router did not retain native fallback reason")

        local travelRecord = {
            activeBehavior = "Travel:en_route",
            runtime = {},
        }
        local travelPolicy
        local travelProvider
        local travelSpec
        travelPolicy, travelProvider, travelSpec = PNC.NavigationRouter.Resolve(
            travelRecord,
            "journey:test"
        )
        T.truthy(travelPolicy == "travel", "journey did not select travel policy")
        T.truthy(
            travelProvider == "engine_path",
            "travel policy did not select native engine planner"
        )
        local target = { x = 10, y = 4, z = 0, mode = "walk" }
        local steering = PNC.NavigationRouter.GetSteeringTarget(
            travelRecord,
            {},
            target,
            travelPolicy,
            travelProvider,
            travelSpec
        )
        T.truthy(plannerCalls == 1, "travel did not invoke native engine planner")
        T.truthy(steering.x == 9, "travel provider result was not returned")
        T.truthy(
            PNC.NavigationRouter.Invalidate(travelRecord, "test_stall"),
            "active route provider was not invalidated"
        )
        T.truthy(plannerInvalidations == 1, "planner invalidation was not forwarded")

        policy, provider = PNC.NavigationRouter.Resolve(
            travelRecord,
            "melee_kiting",
            { navigationPolicy = "combat" }
        )
        T.truthy(policy == "combat" and provider == "engine_path")
        T.truthy(plannerClears == 1,
            "switching navigation policy did not clear the previous route")

        T.truthy(PNC.NavigationRouter.ActivateFallback(
            travelRecord,
            "native_stall_backoff",
            2000
        ), "native stall did not activate bounded fallback")
        policy, provider = PNC.NavigationRouter.Resolve(
            travelRecord,
            "journey:test",
            { navigationPolicy = "travel" }
        )
        T.truthy(policy == "fallback" and provider == "direct",
            "active native fallback did not take the direct scripted lane")
        T.truthy(PNC.NavigationRouter.IsFallbackActive(travelRecord, 1000),
            "native fallback expired before its bounded cooldown")
        T.falsy(PNC.NavigationRouter.IsFallbackActive(travelRecord, 3000),
            "native fallback did not expire")
        routerNow = 3000
        policy, provider = PNC.NavigationRouter.Resolve(
            travelRecord,
            "journey:test",
            { navigationPolicy = "travel" }
        )
        T.truthy(policy == "travel" and provider == "engine_path",
            "expired native fallback did not restore native policy")

        local tacticalCalls = 0
        T.truthy(PNC.NavigationRouter.RegisterProvider("kite_test", {
            GetSteeringTarget = function(_, _, finalTarget)
                tacticalCalls = tacticalCalls + 1
                return finalTarget
            end,
        }))
        T.truthy(PNC.NavigationRouter.RegisterPolicy("kite_test", {
            provider = "kite_test",
        }))
        local kiteSpec
        policy, provider, kiteSpec = PNC.NavigationRouter.Resolve(
            combatRecord,
            "melee_kiting",
            { navigationPolicy = "kite_test" }
        )
        PNC.NavigationRouter.GetSteeringTarget(
            combatRecord,
            {},
            target,
            policy,
            provider,
            kiteSpec
        )
        T.truthy(tacticalCalls == 1, "registered tactical provider was not routed")
    end)

    T.test("path_facing_smoothing", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/"

        PNC = {
            Core = {
                Now = function() return 0 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt((dx * dx) + (dy * dy))
                end,
            },
            PathService = {
                Internal = {},
            },
        }

        T.load(ROOT .. "PNC_PathService/PNC_PathService_Context.lua")
        T.load(ROOT .. "PNC_PathService/PNC_PathService_Facing.lua")

        local faceCalls = 0
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            faceLocation = function()
                faceCalls = faceCalls + 1
            end,
        }
        local lane = {}

        T.truthy(
            PNC.PathService.ApplyTravelFacing(body, lane, 1, 0, 100),
            "initial locomotion facing was not applied"
        )
        local angle = math.rad(2)
        T.truthy(
            PNC.PathService.ApplyTravelFacing(
                body,
                lane,
                math.cos(angle),
                math.sin(angle),
                140
            ),
            "small continuous heading change was suppressed"
        )
        T.truthy(faceCalls == 2, "locomotion heading was not refreshed dynamically")

        local traversalLane = {}
        PNC.PathService.Internal.noteTraversalAttempt(
            traversalLane,
            "fence_climb",
            "fence:10:10:0",
            10.5,
            9.5,
            0,
            10.5,
            10.5,
            0,
            1000,
            1
        )
        T.truthy(PNC.PathService.Internal.isRepeatedTraversalAttempt(
            traversalLane,
            "fence:10:10:0",
            10.5,
            11.5,
            0,
            99,
            1200
        ), "moving goal allowed an immediate reverse fence crossing")
    end)

    T.test("path_service_ambient_facing", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/"

        local now = 1000
        local faceCalls = 0
        local targets = {}
        local forward = {
            getX = function() return 1 end,
            getY = function() return 0 end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                PRESENCE_LIVE = "live",
            },
            PathService = {
                Internal = {},
            },
        }

        T.load(ROOT .. "PNC_PathService/PNC_PathService_Context.lua")
        T.load(ROOT .. "PNC_PathService/PNC_PathService_Facing.lua")

        PNC.PathService.Internal.ensureMoveLane = function(record)
            record.runtime = record.runtime or {}
            record.runtime.pathing = record.runtime.pathing or {}
            return record.runtime.pathing
        end

        T.load(ROOT .. "PNC_PathService/PNC_PathService_AmbientFacing.lua")

        local body = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return forward end,
            getActionStateName = function() return "idle" end,
            getPath2 = function() return nil end,
            isAlive = function() return true end,
            isDead = function() return false end,
            faceLocation = function(_, x, y)
                faceCalls = faceCalls + 1
                targets[#targets + 1] = { x = x, y = y }
            end,
        }
        local record = {
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }

        T.equal(
            PNC.PathService.RequestAmbientFacing(record, body, "follow_owner"),
            false,
            "ambient scan started before its initial delay"
        )
        T.equal(faceCalls, 0, "ambient scan faced during its initial delay")

        now = 5000
        T.equal(
            PNC.PathService.RequestAmbientFacing(record, body, "follow_owner"),
            true,
            "ambient scan did not start after its initial delay"
        )
        T.equal(faceCalls, 1, "ambient scan applied more than one initial facing")
        T.truthy(targets[1].x ~= 10 or targets[1].y ~= 20,
            "ambient scan chose the body position as its target")

        now = 5200
        T.equal(
            PNC.PathService.RequestAmbientFacing(record, body, "follow_owner"),
            true,
            "ambient lease was not retained"
        )
        T.equal(faceCalls, 1, "ambient lease caused per-frame facing writes")

        now = 6000
        T.equal(
            PNC.PathService.RequestAmbientFacing(record, body, "follow_owner"),
            false,
            "ambient scan ignored its cooldown"
        )
        T.truthy(
            PNC.PathService.RequestIdleFacing(record, body, 12, 20, "follow_owner"),
            "normal owner facing did not resume after ambient lease"
        )
        T.equal(faceCalls, 2, "owner facing was not restored after ambient lease")
        local state = record.runtime.ambientFacing
        local function expectIneligible(label, mutate)
            state.activeUntil = 0
            state.nextAt = now
            mutate()
            T.equal(
                PNC.PathService.RequestAmbientFacing(record, body, label),
                false,
                label .. " allowed ambient facing"
            )
        end

        expectIneligible("moving_follow", function()
            record.runtime.followState = { ownerMoving = true }
        end)
        record.runtime.followState = nil
        expectIneligible("targeted", function()
            record.runtime.target = {}
        end)
        record.runtime.target = nil
        expectIneligible("native_path", function()
            record.runtime.localNavigation = { nativeActive = true }
        end)
        record.runtime.localNavigation = nil
        expectIneligible("turnalerted", function()
            body.getActionStateName = function() return "turnalerted" end
        end)

        T.equal(faceCalls, 2, "ineligible ambient checks changed facing")
    end)

    T.test("path_service_motion_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 5000
        local lane = {
            phase = "active",
            navigationProvider = "engine_path",
            goal = { x = 8.5, y = 2.5, z = 0, mode = "walk" },
            visualMovingUntil = 0,
        }
        local navigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        local record = {
            runtime = {
                pathing = lane,
                localNavigation = navigation,
            },
        }
        local body = {
            getX = function() return 1.5 end,
            getY = function() return 2.5 end,
            getZ = function() return 0 end,
        }
        local attackActive = true
        local invalidations = {}
        local intentConsumptions = 0
        local activeMoveCalls = 0
        local nativePumpCalls = 0
        local nativePumpSource
        local steeringCalls = 0
        local passageProbeCalls = 0

        PNC = {
            Const = {},
            Core = { Now = function() return now end },
            LiveBodyControl = {
                IsMultiplayer = function() return false end,
            },
            PathService = { Internal = {} },
            EnginePathPlanner = {
                Invalidate = function(_, reason)
                    invalidations[#invalidations + 1] = reason
                    navigation.nativeActive = false
                end,
                GetSteeringTarget = function()
                    steeringCalls = steeringCalls + 1
                end,
                Pump = function(_, _, source)
                    nativePumpCalls = nativePumpCalls + 1
                    nativePumpSource = source
                    return true, "native_behavior_pending"
                end,
            },
        }

        local Internal = PNC.PathService.Internal
        Internal.LiveBodyControl = PNC.LiveBodyControl
        Internal.Core = {
            Now = function() return now end,
            Distance = function(x1, y1, x2, y2)
                local dx = x2 - x1
                local dy = y2 - y1
                return math.sqrt(dx * dx + dy * dy)
            end,
        }
        Internal.ensureMoveLane = function() return lane end
        Internal.repairInvalidBodyPosition = function() return false end
        Internal.applyCombatFacing = function() end
        Internal.hasActiveAttack = function() return attackActive end
        Internal.consumeMoveIntent = function()
            intentConsumptions = intentConsumptions + 1
            return nil
        end
        Internal.isDoorCollision = function() return false end
        Internal.hasClosedPassageToward = function()
            passageProbeCalls = passageProbeCalls + 1
            return false
        end
        Internal.applyHoldAnimation = function() end
        Internal.tryNativeAdjacentPassage = function() return false end
        Internal.refreshResolvedLocomotion = function() return "walk" end
        Internal.setWalkAnim = function() end
        Internal.recordNativeMove = function(_, _, _, _, _, _, nativeState)
            return true, nativeState
        end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Motion.lua")

        -- The loaded progress/passage providers define their production helpers;
        -- keep this ownership test focused on the pump boundary itself.
        Internal.tryNativeAdjacentPassage = function() return false end
        Internal.recordNativeMove = function(_, _, _, _, _, _, nativeState)
            return true, nativeState
        end

        local handled
        local state
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "attack_active",
            "attack animation lease did not retain first ownership")
        T.equal(intentConsumptions, 0,
            "movement intent was consumed during the attack lease")
        T.equal(invalidations[1], "combat_attack_lease",
            "attack lease did not invalidate native movement")

        -- A traversal must take ownership even if the body still reports an active
        -- bump lease from the animation layer.
        attackActive = true
        navigation.nativeActive = true
        lane.traversalAction = { phase = "up" }
        Internal.updateActiveMove = function()
            activeMoveCalls = activeMoveCalls + 1
            return true, "fence_climb"
        end
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "fence_climb",
            "scripted traversal did not override its own attack-looking bump lease")
        T.equal(activeMoveCalls, 1,
            "scripted traversal was not advanced exactly once")
        T.equal(nativePumpCalls, 0,
            "native engine advanced while scripted traversal owned motion")
        T.equal(passageProbeCalls, 0,
            "ordinary ownership pump performed a proactive passage scan")

        lane.traversalAction = nil
        attackActive = false
        navigation.nativeActive = true
        local intentBeforeNative = intentConsumptions
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "native_waiting_for_zombie_update",
            "single-player scheduler advanced the native lane")
        T.equal(nativePumpCalls, 0,
            "single-player scheduler pumped the native engine")
        T.equal(intentConsumptions, intentBeforeNative + 1,
            "single-player scheduler did not process native movement intent")

        -- Once a native intent has been consumed, the scheduler should yield before
        -- running the same active-route preamble again. A new revision still remains
        -- eligible for immediate consumption in the production path.
        record.runtime.moveIntent = { kind = "move", revision = 1 }
        lane.intentRevision = 1
        local stableIntentCount = intentConsumptions
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "native_waiting_for_zombie_update",
            "single-player native route did not yield after intent consumption")
        T.equal(intentConsumptions, stableIntentCount,
            "single-player native route re-consumed a stable intent")

        navigation.nativeActive = false
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "native_waiting",
            "inactive native lane fell through to fake locomotion")
        T.equal(steeringCalls, 1,
            "inactive native lane did not request steering exactly once")
        T.equal(activeMoveCalls, 1,
            "native waiting lane invoked fake locomotion")
        T.equal(passageProbeCalls, 0,
            "native waiting lane performed a proactive passage scan")

        -- Multiplayer native movement is pumped by PathService. The planner must
        -- receive the caller label as its third argument; passing the lane table here
        -- hides the actual pump source and makes duplicate-pump diagnosis unreliable.
        PNC.LiveBodyControl.IsMultiplayer = function() return true end
        navigation.nativeActive = true
        handled, state = PNC.PathService.Pump(record, body, "ownership_test")
        T.truthy(handled and state == "native_behavior_pending",
            "multiplayer native lane did not reach the planner")
        T.equal(nativePumpSource, "ownership_test",
            "native planner received the route lane instead of the caller label")
    end)

    T.test("pathing_bump_classification", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local combatBumpActive = false

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Animation = {
                IsCombatBumpActionActive = function()
                    return combatBumpActive
                end,
            },
            PathService = { Internal = {} },
        }
        PNC.PathService.Internal.Core = PNC.Core
        PNC.PathService.Internal.Animation = PNC.Animation

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_WorldState.lua")

        local Internal = PNC.PathService.Internal
        local record = { runtime = {} }
        local body = {}

        T.falsy(
            Internal.hasActiveAttack(record, now, body),
            "non-combat bump lease blocked pathing"
        )

        combatBumpActive = true
        T.truthy(
            Internal.hasActiveAttack(record, now, body),
            "combat bump lease did not block pathing"
        )

        record.runtime.attackAction = { finishAt = 1200 }
        combatBumpActive = false
        T.truthy(
            Internal.hasActiveAttack(record, now, body),
            "authoritative attack action was ignored"
        )

        now = 1300
        T.falsy(
            Internal.hasActiveAttack(record, now, body),
            "expired authoritative attack action remained active"
        )
    end)

    T.test("runtime_hotpath_optimization", function()
        -- Regression smoke test for server/client hot-path optimizations:
        -- Tasking.Collect emergency short-circuit, Autonomy Validate context reuse &
        -- combat/follow guards, ShockingReaction vs CombatGuard preemption,
        -- Provision combat bandage-rip guard, and SP/MP LocalSnapshots safety.
        -- uses shared kernel T
        T.addPackagePaths()

        local fn, err = loadfile("tests/benchmarks/tasking_provision_and_snapshot_flow.lua")
        assert(fn, "failed to load hotpath benchmark: " .. tostring(err))
        fn()
    end)

    T.test("stranger_encounters", function()
        -- Smoke test for emergent cross-faction stranger encounters:
        -- wariness calculation (group size, personality, armed posture, Knox paranoia),
        -- wary firearm standoff (CombatStance + AimPistol/AimRifle + 3-stance resolution),
        -- re-encounter reunion & grounded WorldKnowledge road warnings, and bonded-loss
        -- grief_loss suicide cause hook.
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.Core = {
            Now = function() return 10000 end,
            IsAuthority = function() return true end,
        }

        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        T.load(T.path("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_ActorReference.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Suicide.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticSpeechPerformance_Cues.lua"))

        PNC.ConvoEngine.DialogueBeats = PNC.ConvoEngine.DialogueBeats or {}
        local Beats = PNC.ConvoEngine.DialogueBeats
        local emitted = {}
        Beats.RegisterHook = function() end
        Beats.Emit = function(eventName, payload)
            emitted[#emitted + 1] = { eventName = eventName, payload = payload }
            return true, "thread_" .. tostring(#emitted)
        end
        T.load(T.path("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters.lua"))

        local Ref = PNC.ActorReference
        local Suicide = PNC.BehaviorSuicide

        -- 1. ConvoDSL loads stranger_encounters.convo cleanly with zero errors
        local diag = ConvoDSL.Reload("EN")
        T.equal(#(diag.errors or {}), 0,
            "EN ConvoBlocks must load with zero errors: " .. table.concat(diag.errors or {}, "; "))
        local encPool = Catalog.Get("semantic.social.stranger.encounter")
        T.truthy(encPool and type(encPool.variants) == "table" and #encPool.variants >= 16,
            "semantic.social.stranger.encounter pool must contain standoff, reunion, rumor, and grief lines")

        -- 2. Wariness calculation: personality + group size + armed posture + Knox paranoia
        local guardedNpc = {
            id = "g1", name = "Cole Mercer", factionID = "fac_a", socialStyle = "guarded",
            traits = { "frayed_nerves" }, x = 10, y = 10, z = 0,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 6 } },
        }
        local warmNpc = {
            id = "w1", name = "Clara Brooks", factionID = "fac_a", socialStyle = "warm",
            traits = { "friendly", "iron_nerves" }, personality = { trust = 0.85 },
            x = 10, y = 10, z = 0,
        }
        local stranger = {
            id = "s1", name = "Dante Ruiz", factionID = "fac_b", x = 13, y = 10, z = 0,
            equipment = { primary = { fullType = "Base.HuntingRifle", isRanged = true, currentAmmoCount = 4 } },
        }

        local waryOutnumbered = Beats.ComputeEncounterWariness(guardedNpc, stranger, {
            groupSizeA = 1, groupSizeB = 3, hasFirearmA = true,
        })
        local warmOutnumbering = Beats.ComputeEncounterWariness(warmNpc, stranger, {
            groupSizeA = 3, groupSizeB = 1, hasFirearmA = false,
        })
        T.truthy(waryOutnumbered >= 0.75, "guarded + outnumbered + armed must yield high wariness")
        T.truthy(warmOutnumbering < 0.30, "warm + outnumbering must yield low wariness")

        -- Knox fever on stranger spikes wariness
        local sickStranger = {
            id = "s_sick", name = "Mila", factionID = "fac_b",
            health = { body = { infection = { active = true, progress = 0.60 } } },
        }
        local knoxWariness = Beats.ComputeEncounterWariness(warmNpc, sickStranger, { groupSizeA = 1, groupSizeB = 1 })
        T.truthy(knoxWariness >= warmOutnumbering + 0.25, "visible Knox fever must spike stranger wariness")

        -- 3. Wary firearm standoff: draws gun via CombatStance, plays AimPistol, ACCEPT exchanges names
        local stanceMaintained = {}
        local perfAnims = {}
        local pairFam = {}
        local function fKey(a, b) return tostring(a) .. "->" .. tostring(b) end

        PNC.CombatStance = {
            Maintain = function(rec) stanceMaintained[rec.id] = (stanceMaintained[rec.id] or 0) + 1; return true end,
            IsArmed = function() return false end,
        }
        PNC.ConvoEngine.SpeechPerformance.Perform = function(rec, spec)
            perfAnims[#perfAnims + 1] = { npcId = rec.id, anim = spec.anim }
            return true
        end
        PNC.Relationships = {
            GetFamiliarity = function(obs, key) return pairFam[fKey(obs, key)] or 0 end,
            ApplyConversationEffect = function(obs, key, spec)
                local k = fKey(obs, key)
                pairFam[k] = (pairFam[k] or 0) + (tonumber(spec.familiarityDelta) or 0)
                return true
            end,
        }
        PNC.ConvoEngine.ConversationDirector = {
            EvaluateCandidate = function() return true end,
            SelectSuggestionForNPC = function() return { speechAct = "ACCEPT" } end,
            MarkSpoken = function() end,
        }

        Beats.ResetStrangerEncountersRuntime()
        local okStandoff = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_a", members = { guardedNpc } },
            { teamKey = "fac_b", members = { stranger } },
        }, 50000, { cooldownScale = 1.0 }, false)

        T.truthy(okStandoff and #emitted == 1, "wary armed stranger encounter must emit standoff")
        T.equal(emitted[1].eventName, "ambient.stranger_standoff", "event must be ambient.stranger_standoff")
        T.equal(emitted[1].payload.replyRole, "standoff_reply_comply", "ACCEPT must use standoff_reply_comply")
        T.truthy((stanceMaintained["g1"] or 0) >= 1, "challenger must draw gun via CombatStance.Maintain")
        T.equal(perfAnims[1].anim, "PNC_Anim_AimPistol", "handgun challenger must play PNC_Anim_AimPistol")
        T.equal(Ref.KnowsName(guardedNpc, stranger), true, "peaceful standoff resolution must unlock mutual names")

        -- 4. Re-encounter with grounded WorldKnowledge road warning (power out)
        PNC.ConvoEngine.BeatContext = {
            GetWorldUtilities = function() return { powerOn = false, waterOn = true } end,
        }
        local okReunion = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_a", members = { guardedNpc } },
            { teamKey = "fac_b", members = { stranger } },
        }, 400000, { cooldownScale = 1.0 }, false)
        T.truthy(okReunion and #emitted == 2, "acquainted cross-faction pair must emit reunion/rumor")
        T.equal(emitted[2].eventName, "ambient.stranger_reunion", "event must be ambient.stranger_reunion")
        T.equal(emitted[2].payload.openRole, "rumor_warn_open", "grounded power outage must trigger rumor_warn_open")
        T.truthy(string.find(emitted[2].payload.tokens["slot.rumor"], "power", 1, true), "rumor must reflect power outage")

        -- 5. Bonded-loss grief_loss cause via OnBondedNPCDeath
        local deceased = {
            id = "npc_sister", name = "Hannah", isFemale = true, familyId = "fam_42",
            x = 30, y = 30, z = 0, alive = false,
        }
        local brother = {
            id = "npc_brother", name = "Liam", isFemale = false, familyId = "fam_42",
            x = 32, y = 30, z = 0, alive = true, presenceState = "live",
            needs = { stress = 0.2 },
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 5 } },
        }
        PNC.Registry = {
            ForEach = function(fn) fn(brother) end,
            Get = function(id) return id == brother.id and brother or nil end,
        }
        local griefTriggered = Suicide.OnBondedNPCDeath(deceased, 500000, { force = true })
        T.truthy(griefTriggered, "OnBondedNPCDeath must trigger grief_loss for bonded armed family member")
        T.equal(brother.runtime.suicideState.causeId, "grief_loss", "suicide causeId must be grief_loss")
        T.equal(brother.runtime.suicideState.tokens["target.name"], "Hannah", "grief tokens must carry lost.name")
        T.equal(brother.runtime.suicideState.tokens["target.him_her"], "her", "grief tokens must carry proper lost.obj pronoun")

        -- 6. Actor-agnostic Stranger NPC -> Player armed standoff + 3-stance player resolution
        local playerActor = {
            id = "player",
            isPlayer = true,
            key = "player:jordan",
            name = "Jordan",
            armed = true,
            x = 12, y = 10, z = 0,
        }
        local waryGuard = {
            id = "g_player", name = "Vance", factionID = "fac_roam", socialStyle = "guarded",
            traits = { "frayed_nerves" }, x = 10, y = 10, z = 0,
            equipment = { primary = { fullType = "Base.Pistol", isRanged = true, currentAmmoCount = 5 } },
        }
        local stanceCleared = false
        PNC.CombatStance.Clear = function() stanceCleared = true; return true end

        Beats.ResetStrangerEncountersRuntime()
        local okPlayerStandoff = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_roam", members = { waryGuard } },
            { teamKey = "player_party", members = { playerActor } },
        }, 600000, { cooldownScale = 1.0 }, false)
        T.truthy(okPlayerStandoff, "stranger standoff must work when target is a Player")
        local pending = Beats.GetPendingStrangerEncounter("player:jordan", 600500)
        T.truthy(pending and pending.kind == "standoff", "player must receive pending standoff frontier")
        T.equal(#pending.frontier, 3, "pending standoff must expose 3-stance frontier")

        local resOk, resAct = Beats.ResolveStrangerEncounterChoice("player:jordan", "accept", { now = 601000 })
        T.truthy(resOk and resAct == "ACCEPT", "player ACCEPT choice must resolve standoff")
        T.truthy(stanceCleared, "peaceful standoff resolution must lower challenger CombatStance")
        T.falsy(Beats.GetPendingStrangerEncounter("player:jordan", 601000), "pending encounter must clear after resolution")

        -- 7. Territory / camp challenge (unarmed camped defender vs passing stranger)
        local campDefender = {
            id = "camp_1", name = "Owen", factionID = "fac_camp", activeJob = "AtCamp",
            socialStyle = "neutral", x = 40, y = 40, z = 0,
        }
        local passerby = {
            id = "pass_1", name = "Tessa", factionID = "fac_road", x = 43, y = 40, z = 0,
        }
        local okTerritory = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_camp", members = { campDefender } },
            { teamKey = "fac_road", members = { passerby } },
        }, 700000, { cooldownScale = 1.0 }, false)
        T.truthy(okTerritory, "camped NPC must challenge unfamiliar passerby")
        T.equal(emitted[#emitted].eventName, "ambient.stranger_territory", "must emit ambient.stranger_territory")

        -- 8. Mercy / micro-aid request from visibly hungry stranger
        local hungryStranger = {
            id = "aid_1", name = "Ben", factionID = "fac_solo", x = 60, y = 60, z = 0,
            needs = { hunger = 0.85 },
        }
        local kindColonist = {
            id = "aid_2", name = "Grace", factionID = "fac_col", socialStyle = "warm", x = 62, y = 60, z = 0,
        }
        local okAid = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_solo", members = { hungryStranger } },
            { teamKey = "fac_col", members = { kindColonist } },
        }, 800000, { cooldownScale = 1.0 }, false)
        T.truthy(okAid, "hungry stranger must be able to request micro-aid")
        T.equal(emitted[#emitted].eventName, "ambient.stranger_aid", "must emit ambient.stranger_aid")
        T.equal(emitted[#emitted].payload.tokens["slot.need"], "some food", "must request food when hungry")

        -- 9. Mourning witness empathy reaction
        local passerEmpath = {
            id = "emp_1", name = "Maya", factionID = "fac_road2", socialStyle = "warm", x = 80, y = 80, z = 0,
        }
        local mourner = {
            id = "mourn_1", name = "Paul", factionID = "fac_col2", activeJob = "SuicideWitness", x = 82, y = 80, z = 0,
        }
        local okMournWitness = Beats.TryCrossFactionEncounter({
            { teamKey = "fac_road2", members = { passerEmpath } },
            { teamKey = "fac_col2", members = { mourner } },
        }, 900000, { cooldownScale = 1.0 }, false)
        T.truthy(okMournWitness, "passing stranger must react to mourning NPC")
        T.equal(emitted[#emitted].eventName, "ambient.mourning_witness", "must emit ambient.mourning_witness")
    end)

    T.test("travel_directory", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local CLIENT = T.path("ProjectHoomans", "client", "PNC/")

        local worldHour = 0.5
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end
        getSpecificPlayer = function()
            return {
                getUsername = function() return "Alice" end,
            }
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_FOLLOW = "follow",
                TRAVEL_SCHEMA_VERSION = 1,
                TRAVEL_ROUTE_MAX_POINTS = 128,
                TRAVEL_METADATA_MAX_DEPTH = 3,
                TRAVEL_METADATA_MAX_ENTRIES = 64,
                TRAVEL_SPEED_WALK_TILES_PER_HOUR = 100,
                TRAVEL_SPEED_RUN_TILES_PER_HOUR = 200,
                TRAVEL_SPEED_VEHICLE_TILES_PER_HOUR = 500,
                TRAVEL_ARRIVAL_RADIUS = 1,
                MAP_PRESENTATION_MAX_KNOWN_PLAYERS = 64,
                MAP_PRESENTATION_ROLE_MAX_LENGTH = 32,
                MAP_PRESENTATION_ICON_MAX_LENGTH = 64,
            },
            Core = {
                IsClientOnly = function() return true end,
                GenerateID = function() return "journey:directory" end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Network = {
                ClientState = {
                    snapshots = {},
                    npcKnowledge = {
                        ["idle:1"] = {
                            categories = {
                                {
                                    descriptors = {
                                        {
                                            descriptorID = "identity.name",
                                            status = "known",
                                            value = "Idle NPC",
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
            MapCommands = {
                IsSelected = function(id) return id == "selected:hidden" end,
            },
        }

        T.load(SHARED .. "Map/PNC_MapPresentation.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Route.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Providers.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Model.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Projection.lua")
        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(CLIENT .. "Travel/PNC_TravelDirectory.lua")

        local record = {
            id = "directory:1",
            x = 0,
            y = 0,
            z = 0,
            presenceState = "abstract",
        }
        local journey = PNC.Travel.Model.New(record, {
            journeyId = "journey:directory",
            destination = { x = 100, y = 0, z = 0 },
            speedTilesPerWorldHour = 100,
        }, 0)
        local summary = PNC.Travel.Model.BuildSummary(journey, true)
        T.truthy(summary.route.segments == nil,
            "network summary leaked derived route segments")

        PNC.Network.ClientState.snapshots[record.id] = {
            id = record.id,
            name = "Directory Walker",
            tacticalClass = "colonist",
            presenceState = "abstract",
            x = 0,
            y = 0,
            z = 0,
            travel = summary,
        }

        local projected = T.truthy(PNC.TravelDirectory.GetProjected(record.id))
        T.truthy(math.abs(projected.x - 50) < 0.001,
            "client directory did not extrapolate abstract movement")
        T.equal(projected.presenceState, "abstract",
            "client directory dropped the NPC presence state")
        T.truthy(math.abs(projected.percent - 0.5) < 0.001,
            "client directory progress is incorrect")
        T.truthy(type(summary.route.segments) == "table",
            "client route geometry was not compiled into the cache")
        local cachedRoute = summary.route
        PNC.TravelDirectory.GetProjected(record.id)
        T.truthy(summary.route == cachedRoute,
            "client route geometry was rebuilt on a subsequent frame")

        summary.state = "cancelled"
        T.truthy(PNC.TravelDirectory.GetProjected(record.id) ~= nil,
            "cancelled journey hid the NPC's current location")
        summary.state = "en_route"
        summary.visibility = "hidden"
        T.truthy(PNC.TravelDirectory.GetProjected(record.id) == nil,
            "hidden journey remained visible")
        summary.visibility = "all"

        PNC.Network.ClientState.snapshots["idle:1"] = {
            id = "idle:1",
            name = "Idle NPC",
            tacticalClass = "neutral",
            presenceState = "abstract",
            x = 25,
            y = 35,
            z = 0,
            portrait = {
                identitySeed = 3,
                faceOnly = true,
                appearance = { hairModel = "Short" },
                equipment = { worn = {} },
            },
            organizationalFaction = {
                id = "faction_idle",
                name = "Idle Survivors",
                archetypeID = "settler",
                emblem = {
                    schemaVersion = 1,
                    backgroundColorID = "green",
                    layers = {
                        {
                            symbolID = "House",
                            colorID = "white",
                            scale = 0.76,
                            offsetX = 0,
                            offsetY = 0,
                        },
                    },
                    revision = 2,
                },
            },
        }
        local idle = T.truthy(PNC.TravelDirectory.GetProjected("idle:1"))
        T.truthy(idle.name == "Idle NPC" and idle.x == 25 and idle.state == "idle",
            "non-travelling NPC was missing from the map directory")
        T.truthy(idle.portrait and idle.portrait.appearance.hairModel == "Short",
            "map projection dropped compact portrait metadata")
        T.truthy(idle.organizationalFaction
            and idle.organizationalFaction.emblem
            and idle.organizationalFaction.emblem.revision == 2,
            "map projection dropped layered faction emblem")

        PNC.Network.ClientState.snapshots["dead:neutral"] = {
            id = "dead:neutral",
            name = "Dead NPC",
            tacticalClass = "dead",
            presenceState = "corpse",
            alive = false,
            deathMarker = true,
            colonist = false,
            x = 45,
            y = 55,
            z = 0,
        }
        local deadNeutral = PNC.TravelDirectory.GetProjected("dead:neutral")
        T.equal(deadNeutral, nil,
            "unowned compact death marker leaked onto the map")

        PNC.Network.ClientState.snapshots["dead:colonist"] = {
            id = "dead:colonist",
            name = "Dead Colonist",
            tacticalClass = "dead",
            presenceState = "corpse",
            alive = false,
            deathMarker = true,
            colonyOwned = true,
            colonist = true,
            x = 65,
            y = 75,
            z = 0,
        }
        local deadColonist =
            T.truthy(PNC.TravelDirectory.GetProjected("dead:colonist"))
        T.truthy(deadColonist.deathMarker == true and deadColonist.colonist == true,
            "compact dead colonist marker lost its classification")

        PNC.Network.ClientState.snapshots["dead:legacy"] = {
            id = "dead:legacy",
            name = "Legacy Dead Record",
            presenceState = "corpse",
            alive = false,
            x = 85,
            y = 95,
            z = 0,
        }
        T.truthy(PNC.TravelDirectory.GetProjected("dead:legacy") == nil,
            "non-marker dead record leaked onto the map")

        PNC.Network.ClientState.snapshots["dead:legacy_colonist"] = {
            id = "dead:legacy_colonist",
            name = "Legacy Colonist Marker",
            tacticalClass = "dead",
            presenceState = "corpse",
            alive = false,
            deathMarker = true,
            colonyOwned = false,
            colonist = true,
            x = 95,
            y = 105,
            z = 0,
        }
        T.truthy(PNC.TravelDirectory.GetProjected("dead:legacy_colonist") == nil,
            "legacy colonist flag leaked an unowned death marker")

        PNC.Network.ClientState.snapshots["known:alice"] = {
            id = "known:alice",
            name = "Known NPC",
            tacticalClass = "neutral",
            presenceState = "abstract",
            x = 1,
            y = 1,
            z = 0,
            mapPresentation = {
                visibility = "known",
                knownBy = { Alice = true },
                roleTag = "trader",
                iconID = "trader",
            },
        }
        local known = T.truthy(PNC.TravelDirectory.GetProjected("known:alice"))
        T.truthy(known.roleTag == "trader" and known.iconID == "trader",
            "map presentation metadata was not exposed by the directory")

        PNC.Network.ClientState.snapshots["legacy:missing_presence"] = {
            id = "legacy:missing_presence",
            name = "Legacy Abstract NPC",
            tacticalClass = "neutral",
            x = 4,
            y = 4,
            z = 0,
        }
        local legacy = T.truthy(
            PNC.TravelDirectory.GetProjected("legacy:missing_presence")
        )
        T.equal(legacy.presenceState, "abstract",
            "legacy map record leaked a missing presence state")

        PNC.Network.ClientState.snapshots["known:bob"] = {
            id = "known:bob",
            name = "Unknown NPC",
            tacticalClass = "neutral",
            presenceState = "abstract",
            x = 2,
            y = 2,
            z = 0,
            mapPresentation = {
                visibility = "known",
                knownBy = { Bob = true },
            },
        }
        T.truthy(PNC.TravelDirectory.GetProjected("known:bob") == nil,
            "another player's known NPC leaked onto this player's map")

        PNC.Network.ClientState.snapshots["selected:hidden"] = {
            id = "selected:hidden",
            name = "Selected Hidden NPC",
            tacticalClass = "neutral",
            presenceState = "abstract",
            x = 3,
            y = 3,
            z = 0,
            mapPresentation = { visibility = "hidden" },
        }
        T.truthy(PNC.TravelDirectory.GetProjected("selected:hidden") ~= nil,
            "local selection did not override marker visibility")
    end)

    T.test("travel_live_handoff", function()
        -- Regression coverage for the live/abstract travel handoff:
        -- a live journey that embodied locomotion cannot serve must move to the
        -- elapsed-time abstract lane, and every escalation path must end the journey.
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local PRESENCE = ROOT .. "Presence/PNC_Presence/"

        local nowMs = 1000
        local worldHour = 0
        local records = {}
        local orders = {}
        local notifyCount = 0
        local notifyArgs = nil
        local warnCount = 0
        local nearestByID = {}

        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do
                output[key] = deepCopy(item)
            end
            return output
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_TRAVEL = "travel",
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 6,
                TRAVEL_SCHEMA_VERSION = 2,
                TRAVEL_DEFAULT_ARRIVAL_ACTION = "roam",
                TRAVEL_ROUTE_MAX_POINTS = 128,
                TRAVEL_METADATA_MAX_DEPTH = 3,
                TRAVEL_METADATA_MAX_ENTRIES = 64,
                TRAVEL_SPEED_WALK_TILES_PER_HOUR = 300,
                TRAVEL_SPEED_RUN_TILES_PER_HOUR = 480,
                TRAVEL_ARRIVAL_RADIUS = 1,
                TRAVEL_POSITION_REFRESH_MS = 250,
                TRAVEL_LIVE_PROGRESS_TIMEOUT_MS = 12000,
                TRAVEL_LIVE_RECOVERY_COOLDOWN_MS = 5000,
                TRAVEL_LIVE_MAX_DISTANCE = 64,
                TRAVEL_LIVE_MAX_RECOVERIES = 3,
                TRAVEL_LIVE_MAX_ESCALATIONS = 2,
                TRAVEL_LIVE_ESCALATION_COOLDOWN_MS = 15000,
                TRAVEL_JOURNEY_STALL_TIMEOUT_MS = 45000,
                TRAVEL_JOURNEY_WATCHDOG_INTERVAL_MS = 5000,
                TRAVEL_JOURNEY_WATCHDOG_MAX_PER_PASS = 8,
                TRAVEL_JOURNEY_WATCHDOG_MAX_FAILURES = 2,
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    return tostring(prefix) .. ":fixture"
                end,
                DeepCopy = deepCopy,
                LogWarn = function() warnCount = warnCount + 1 end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                ForEach = function(callback)
                    for id, record in pairs(records) do callback(record, id) end
                end,
                MarkDirty = function() end,
                GetLiveZombie = function() return nil end,
            },
            Network = {
                QueueRosterDelta = function() end,
            },
            Scheduler = {
                SLOT_MS = 50,
                Schedule = function() end,
            },
            SimulationClock = {
                Wake = function() end,
            },
            SpatialIndex = {
                UpdateNPC = function() end,
            },
            BehaviorCommon = {},
            TraversalQuery = {
                GetOccupancyReason = function() return nil end,
            },
            HomeDutyService = {
                OnTravelFailed = function(record, reason, journey)
                    notifyCount = notifyCount + 1
                    notifyArgs = { record = record, reason = reason, journey = journey }
                    return true
                end,
            },
        }

        PNC.OrderSystem = {
            SetOrder = function(record, order)
                orders[#orders + 1] = order
                record.orderSpec = order
            end,
        }

        PNC.Presence = PNC.Presence or {}
        PNC.Presence.Internal = PNC.Presence.Internal or {}
        PNC.Presence.Internal.FindNearestPlayer = function(record)
            return nearestByID[record.id]
        end

        T.load(ROOT .. "Travel/PNC_Travel_Route.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Providers.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Arrivals.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Model.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Projection.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Service.lua")
        T.load(PRESENCE .. "PNC_Presence_Decisions.lua")

        local Service = PNC.Travel.Service
        local Model = PNC.Travel.Model
        local Presence = PNC.Presence

        local function newRecord(id)
            local record = {
                id = id,
                name = id,
                x = 0,
                y = 0,
                z = 0,
                alive = true,
                presenceState = "live",
                runtime = {},
            }
            records[id] = record
            return record
        end

        local function startJourney(record, distance, options)
            options = type(options) == "table" and options or {}
            local journey = T.truthy(Service.Start(record, {
                destination = { x = distance, y = 0, z = 0 },
                routeProvider = "direct",
                speedTilesPerWorldHour = 100,
                ownerMod = options.ownerMod,
                ownerRef = options.ownerRef,
                arrivalAction = options.arrivalAction,
            }), "journey start for " .. tostring(record.id))
            T.near(journey.distanceTotal, distance, 1, "route distance")
            return journey
        end

        -- 1. Distance policy ------------------------------------------------------
        local longRecord = newRecord("handoff_long")
        local longJourney = startJourney(longRecord, 200)
        T.truthy(Model.LiveHandoffRequired(longJourney),
            "a 200 tile live journey must hand off")

        local shortRecord = newRecord("handoff_short")
        local shortJourney = startJourney(shortRecord, 40)
        T.falsy(Model.LiveHandoffRequired(shortJourney),
            "a 40 tile live journey stays embodied")

        shortJourney.controller = "abstract"
        T.falsy(Model.LiveHandoffRequired(shortJourney),
            "an abstract journey never re-requests a handoff")
        shortJourney.controller = "live"

        shortJourney.handoffForced = true
        T.truthy(Model.LiveHandoffRequired(shortJourney),
            "a forced handoff applies to a short journey")

        shortJourney.handoffForced = nil
        shortJourney.state = "arrived"
        T.falsy(Model.LiveHandoffRequired(shortJourney),
            "a terminal journey never hands off")

        -- The shipped default applies when the constant is missing.
        local savedMax = PNC.Const.TRAVEL_LIVE_MAX_DISTANCE
        PNC.Const.TRAVEL_LIVE_MAX_DISTANCE = nil
        T.truthy(Model.LiveHandoffRequired(longJourney),
            "missing max distance falls back to the shipped default")
        local shortFallback = newRecord("handoff_default_short")
        local shortFallbackJourney = startJourney(shortFallback, 60)
        T.falsy(Model.LiveHandoffRequired(shortFallbackJourney),
            "default max distance keeps a 60 tile journey embodied")
        PNC.Const.TRAVEL_LIVE_MAX_DISTANCE = savedMax

        -- 2. Presence handoff decision --------------------------------------------
        longRecord.presenceState = "live"
        nearestByID[longRecord.id] = { distSq = 30 * 30 }
        T.truthy(Presence.ShouldAbstract(longRecord, nearestByID[longRecord.id]),
            "handoff abstracts beyond the materialize radius before the range rule")

        nearestByID[longRecord.id] = { distSq = 10 * 10 }
        T.falsy(Presence.ShouldAbstract(longRecord, nearestByID[longRecord.id]),
            "handoff keeps the body while a player is close enough to see it")

        nearestByID[longRecord.id] = nil
        T.truthy(Presence.ShouldAbstract(longRecord, nil),
            "handoff abstracts a long journey with no player nearby")

        T.falsy(Presence.ShouldAbstract(shortRecord, { distSq = 20 * 20 }),
            "a short journey keeps the normal 40 tile range rule")

        longRecord.runtime.forceLive = true
        T.truthy(Presence.ShouldAbstract(longRecord, { distSq = 30 * 30 }),
            "a forced-live record still hands off a journey it cannot walk")
        T.falsy(Presence.ShouldAbstract(longRecord, { distSq = 10 * 10 }),
            "a forced-live record keeps its body while a player is close")
        nearestByID[longRecord.id] = nil
        T.falsy(Presence.ShouldMaterialize(longRecord, nil),
            "a forced-live handoff journey is not pulled back with no player nearby")
        T.truthy(Presence.ShouldMaterialize(longRecord, { distSq = 10 * 10 }),
            "a forced-live handoff journey materializes for a nearby player")
        longRecord.runtime.forceLive = nil

        longRecord.runtime.target = { kind = "zombie" }
        T.falsy(Presence.ShouldAbstract(longRecord, { distSq = 30 * 30 }),
            "an unleased combat target still refuses abstraction")
        longRecord.runtime.target = nil

        -- 3. Terminal failure and owner notification ------------------------------
        local homeRecord = newRecord("handoff_home")
        homeRecord.presenceState = "live"
        local homeJourney = startJourney(homeRecord, 200, {
            ownerMod = "ProjectHoomans",
            ownerRef = "colony_return_home",
            arrivalAction = { type = "colony_home", baseId = "base:1" },
        })
        T.truthy(homeRecord.orderSpec.kind == "travel",
            "the journey installed its travel order")
        local failed, failReason = Service.FailJourney(
            homeRecord, "live_unreachable", "fixture")
        T.truthy(failed, "fail journey reported success")
        T.equal(failReason, "live_unreachable", "failure reason")
        T.equal(homeJourney.state, "cancelled", "failed journey is terminal")
        T.falsy(homeJourney.handoffForced, "failure clears the pending handoff")
        T.equal(homeJourney.failureReason, "live_unreachable", "failure reason stored")
        T.truthy(homeRecord.orderSpec == nil,
            "the travel order was released to the order system")
        T.equal(notifyCount, 1, "the journey owner was notified once")
        T.equal(notifyArgs.reason, "live_unreachable", "owner notification reason")
        T.truthy(notifyArgs.journey == homeJourney, "owner notification journey")

        local orphanRecord = newRecord("handoff_orphan")
        orphanRecord.presenceState = "live"
        startJourney(orphanRecord, 200, { ownerRef = "map_command" })
        Service.FailJourney(orphanRecord, "owner_lost", "fixture")
        T.equal(notifyCount, 1, "an unregistered owner is not notified")

        -- A terminal journey never re-projects the record.
        local beforeX = homeRecord.x
        homeRecord.travel.state = "cancelled"
        worldHour = worldHour + 10
        Service.Advance(homeRecord, worldHour)
        T.near(homeRecord.x, beforeX, 0.0001,
            "a cancelled journey must not move its record")

        -- 4. Orphaned-journey watchdog -------------------------------------------
        local watchedRecord = newRecord("handoff_watchdog")
        watchedRecord.presenceState = "live"
        local watchedJourney = startJourney(watchedRecord, 200, { ownerRef = "map_command" })
        -- Simulate a travel order that was replaced by another order.
        watchedRecord.orderSpec = { kind = "guard", x = 0, y = 0, z = 0 }
        watchedJourney.liveLastProgressAt = nowMs - 60000
        Service.LastLiveJourneyAuditAt = 0
        T.equal(Service.AuditActiveLiveJourneys(nowMs, true), 1,
            "an orphaned live journey is escalated")
        T.truthy(watchedJourney.handoffForced, "watchdog requests the handoff")
        T.equal(watchedJourney.watchdogFailures, 1, "watchdog failure count")
        T.truthy(watchedRecord.runtime.forcePresenceCheck == true,
            "watchdog wakes the presence pass")

        nowMs = nowMs + 6000
        Service.LastLiveJourneyAuditAt = 0
        Service.AuditActiveLiveJourneys(nowMs, true)
        T.equal(watchedJourney.state, "en_route", "second strike keeps the journey")
        nowMs = nowMs + 6000
        Service.LastLiveJourneyAuditAt = 0
        Service.AuditActiveLiveJourneys(nowMs, true)
        T.equal(watchedJourney.state, "cancelled",
            "repeated owner loss ends the journey")

        -- An owned journey with recent progress is left alone.
        local healthyRecord = newRecord("handoff_healthy")
        healthyRecord.presenceState = "live"
        local healthyJourney = startJourney(healthyRecord, 200)
        healthyJourney.liveLastProgressAt = nowMs
        Service.LastLiveJourneyAuditAt = 0
        T.equal(Service.AuditActiveLiveJourneys(nowMs, true), 0,
            "a progressing owned journey is not escalated")

        -- Abstract journeys are owned by the abstract sweep.
        local abstractRecord = newRecord("handoff_abstract")
        abstractRecord.presenceState = "abstract"
        local abstractJourney = startJourney(abstractRecord, 200)
        abstractJourney.liveLastProgressAt = nowMs - 60000
        Service.LastLiveJourneyAuditAt = 0
        T.equal(Service.AuditActiveLiveJourneys(nowMs, true), 0,
            "abstract journeys are skipped by the live watchdog")

        -- 5. Live stall escalation ladder ----------------------------------------
        local stallRecord = newRecord("handoff_stall")
        stallRecord.presenceState = "live"
        local stallJourney = startJourney(stallRecord, 200)
        local stalledBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        nowMs = 1000
        Service.CheckLiveProgress(stallRecord, stalledBody, nowMs)
        T.equal(stallJourney.liveRecoveryCount or 0, 0,
            "the first live sample establishes the progress lease")
        local escalations = 0
        local step
        for step = 1, 8 do
            nowMs = nowMs + 14000
            Service.CheckLiveProgress(stallRecord, stalledBody, nowMs)
            if stallJourney.handoffForced == true then escalations = escalations + 1 end
        end
        T.truthy((stallJourney.liveRecoveryCount or 0) > 3,
            "repeated stalls drive the recovery ladder")
        T.truthy(escalations >= 1, "the ladder requested the abstract handoff")
        T.truthy(warnCount >= 1, "escalation is observable in the log")
    end)

    T.test("travel_service", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local worldHour = 0
        local nowMs = 1000
        local records = {}
        local dirtyCount = 0
        local rosterCount = 0
        local arrivalCount = 0

        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                ORDER_FOLLOW = "follow",
                ORDER_TRAVEL = "travel",
                ORDER_ROAM = "roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 6,
                TRAVEL_SCHEMA_VERSION = 2,
                TRAVEL_DEFAULT_ARRIVAL_ACTION = "roam",
                TRAVEL_ROUTE_MAX_POINTS = 128,
                TRAVEL_METADATA_MAX_DEPTH = 3,
                TRAVEL_METADATA_MAX_ENTRIES = 64,
                TRAVEL_SPEED_WALK_TILES_PER_HOUR = 300,
                TRAVEL_SPEED_RUN_TILES_PER_HOUR = 480,
                TRAVEL_SPEED_VEHICLE_TILES_PER_HOUR = 1500,
                TRAVEL_ARRIVAL_RADIUS = 1,
                TRAVEL_POSITION_REFRESH_MS = 250,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    return tostring(prefix) .. ":fixture"
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                ForEach = function(callback)
                    for id, record in pairs(records) do callback(record, id) end
                end,
                MarkDirty = function() dirtyCount = dirtyCount + 1 end,
                GetLiveZombie = function() return nil end,
            },
            Network = {
                QueueRosterDelta = function() rosterCount = rosterCount + 1 end,
            },
            Scheduler = {
                SLOT_MS = 50,
                Schedule = function() end,
            },
            SimulationClock = {
                Wake = function() end,
            },
            SpatialIndex = {
                UpdateNPC = function() end,
            },
        }

        T.load(ROOT .. "Travel/PNC_Travel_Route.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Providers.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Arrivals.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Model.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Projection.lua")
        T.load(ROOT .. "Travel/PNC_Travel_Service.lua")

        PNC.Travel.Service.RegisterListener("arrived", function()
            arrivalCount = arrivalCount + 1
        end)

        local waypointRecord = {
            id = "waypoint",
            name = "Waypoint Walker",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
        }
        records[waypointRecord.id] = waypointRecord

        local journey = T.truthy(PNC.Travel.Service.Start(waypointRecord, {
            journeyId = "journey:waypoint",
            destination = { x = 200, y = 0, z = 0 },
            route = {
                { x = 100, y = 0, z = 0, waitWorldHours = 0.5, tag = "checkpoint" },
                { x = 200, y = 0, z = 0 },
            },
            speedTilesPerWorldHour = 100,
            ownerMod = "TravelFixture",
            ownerRef = "mission:42",
            metadata = { purpose = "trade", nested = { safe = true } },
        }))
        T.near(journey.etaWorldHour, 2.5, 0.0001, "initial ETA includes wait")
        T.truthy(waypointRecord.orderSpec.kind == "travel", "travel order was not installed")

        worldHour = 1.25
        PNC.Travel.Service.Advance(waypointRecord, worldHour)
        T.truthy(journey.state == "waiting", "waypoint wait state was not entered")
        T.near(waypointRecord.x, 100, 0.001, "wait waypoint x")
        T.near(journey.waitRemainingWorldHours, 0.25, 0.001, "wait time did not consume elapsed world time")

        worldHour = 1.75
        PNC.Travel.Service.Advance(waypointRecord, worldHour)
        T.truthy(journey.state == "en_route", "journey did not leave waypoint wait")
        T.near(waypointRecord.x, 125, 0.001, "post-wait travel position")

        T.truthy(PNC.Travel.Service.Pause(waypointRecord, "fixture_pause"))
        worldHour = 9
        local paused = PNC.Travel.Service.GetProgress(waypointRecord, worldHour)
        T.near(paused.x, 125, 0.001, "paused journey moved")
        T.truthy(paused.state == "paused", "paused projection changed state")
        T.truthy(PNC.Travel.Service.Resume(waypointRecord, "fixture_resume"))
        worldHour = 9.5
        PNC.Travel.Service.Advance(waypointRecord, worldHour)
        T.near(waypointRecord.x, 175, 0.001, "resumed journey progress")

        local retargeted = T.truthy(PNC.Travel.Service.Retarget(waypointRecord, {
            destination = { x = 275, y = 0, z = 0 },
            durationWorldHours = 1,
        }))
        T.truthy(retargeted.journeyId == "journey:waypoint",
            "retarget changed the stable journey id")
        T.truthy(retargeted.routeVersion == 2, "retarget did not revise route geometry")
        T.near(retargeted.origin.x, 175, 0.001, "retarget origin")
        T.near(retargeted.speedTilesPerWorldHour, 100, 0.001, "duration-derived speed")

        -- A route provider is the extension seam for roads, threat avoidance, jobs,
        -- trading routes, and other future planners.
        T.truthy(PNC.Travel.Providers.RegisterRouteProvider("fixture_detour",
            function(_, _, origin, destination)
                return {
                    origin,
                    { x = origin.x, y = 50, z = origin.z, tag = "detour" },
                    destination,
                }
            end
        ))
        local providerRecord = {
            id = "provider",
            name = "Provider Walker",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
        }
        records[providerRecord.id] = providerRecord
        local providerJourney = T.truthy(PNC.Travel.Service.Start(providerRecord, {
            journeyId = "journey:provider",
            destination = { x = 100, y = 0, z = 0 },
            routeProvider = "fixture_detour",
            speedProfile = "walk",
        }))
        T.truthy(#providerJourney.route.points == 3,
            "custom route provider geometry was not retained")
        T.truthy(providerJourney.routeProvider == "fixture_detour",
            "custom route provider id was lost")
        T.truthy(PNC.Travel.Providers.RegisterRouteProvider("fixture_broken",
            function()
                error("fixture provider failure")
            end
        ))
        local fallbackRoute, fallbackProvider = PNC.Travel.Providers.ResolveRoute(
            providerRecord,
            {
                origin = { x = 0, y = 0, z = 0 },
                destination = { x = 10, y = 0, z = 0 },
                routeProvider = "fixture_broken",
            }
        )
        T.truthy(fallbackProvider == "direct" and #fallbackRoute.points == 2,
            "failed route provider did not degrade to a direct route")

        local handoffRecord = {
            id = "handoff",
            name = "Handoff Walker",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
        records[handoffRecord.id] = handoffRecord
        worldHour = 0
        local handoffJourney = T.truthy(PNC.Travel.Service.Start(handoffRecord, {
            journeyId = "journey:handoff",
            destination = { x = 100, y = 0, z = 0 },
            speedTilesPerWorldHour = 100,
        }))
        local body = {
            getX = function() return 25 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        worldHour = 0.25
        PNC.Travel.Service.SyncLivePosition(
            handoffRecord,
            body,
            worldHour
        )
        T.near(handoffJourney.distanceTravelled, 25, 0.001, "live body progress did not project onto the route")
        PNC.Travel.Service.OnAbstracted(handoffRecord, body)
        handoffRecord.presenceState = "abstract"
        worldHour = 0.75
        PNC.Travel.Service.Advance(handoffRecord, worldHour)
        T.near(handoffRecord.x, 75, 0.001, "abstract handoff did not continue from the live position")
        handoffRecord.presenceState = "live"
        PNC.Travel.Service.OnMaterialized(handoffRecord)
        T.truthy(handoffJourney.controller == "live",
            "materialization did not return journey control to the live body")
        T.near(handoffRecord.x, 75, 0.001, "materialization handoff changed the canonical position")

        local liveArrivalRecord = {
            id = "live-arrival",
            name = "Live Arrival",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
        records[liveArrivalRecord.id] = liveArrivalRecord
        worldHour = 0
        local liveArrivalJourney = T.truthy(PNC.Travel.Service.Start(
            liveArrivalRecord,
            {
                journeyId = "journey:live-arrival",
                destination = { x = 10, y = 5, z = 0 },
                arrivalAction = {
                    type = "roam",
                    radius = 9,
                },
            }
        ))
        local arrivedBody = {
            getX = function() return 10 end,
            getY = function() return 5 end,
            getZ = function() return 0 end,
        }
        PNC.Travel.Service.TickLive(liveArrivalRecord, arrivedBody, worldHour)
        T.truthy(liveArrivalJourney.state == "arrived",
            "live journey did not reach arrival state")
        T.truthy(liveArrivalJourney.arrivalHandled == true
            and liveArrivalJourney.arrivalHandledBy == "roam",
            "live journey arrival action was not handled")
        T.truthy(liveArrivalRecord.orderSpec.kind == "roam",
            "live arrival did not switch to roaming")
        T.near(liveArrivalRecord.orderSpec.x, 10, 0.001, "live arrival roam center x")
        T.near(liveArrivalRecord.orderSpec.y, 5, 0.001, "live arrival roam center y")
        T.near(liveArrivalRecord.orderSpec.radius, 9, 0.001, "live arrival roam radius")

        -- A home route may reach the authoritative home zone while its direct final
        -- tile is blocked by a fence. Zone entry must finish the journey so the
        -- return-home progress cannot remain active forever.
        local homeArrivalCalls = 0
        PNC.HomeDutyService = {
            IsAtHome = function(record, baseId)
                return baseId == "base:home" and (tonumber(record.x) or 0) >= 10
            end,
        }
        T.truthy(PNC.Travel.Arrivals.RegisterHandler("colony_home",
            function(record, _, action)
                homeArrivalCalls = homeArrivalCalls + 1
                record.orderSpec = {
                    kind = "colony_home", baseId = action.baseId,
                    x = action.x, y = action.y, z = action.z,
                    radius = action.radius,
                }
                return true, "at_home"
            end
        ), "home arrival handler did not register")
        local homeReachedRecord = {
            id = "home-zone-arrival",
            name = "Home Zone Arrival",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
        records[homeReachedRecord.id] = homeReachedRecord
        worldHour = 0
        local homeJourney = T.truthy(PNC.Travel.Service.Start(
            homeReachedRecord,
            {
                journeyId = "journey:home-zone-arrival",
                destination = { x = 100, y = 0, z = 0 },
                arrivalAction = {
                    type = "colony_home", baseId = "base:home",
                    x = 100, y = 0, z = 0, radius = 3,
                },
            }
        ))
        local homeBody = {
            getX = function() return 10 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        PNC.Travel.Service.TickLive(homeReachedRecord, homeBody, worldHour)
        T.equal(homeJourney.state, "arrived",
            "home-zone entry did not finalize the return journey")
        T.equal(homeJourney.lastStateReason, "home_zone_reached",
            "home-zone arrival lost its diagnostic reason")
        T.equal(homeArrivalCalls, 1,
            "home-zone arrival handler was not dispatched exactly once")
        T.equal(homeReachedRecord.orderSpec.kind, "colony_home",
            "home-zone arrival did not install the durable home order")

        -- A live body can be just outside the stop radius while its route projection
        -- has already reached the endpoint. It must finalize arrival instead of
        -- remaining en_route with a permanent 100% progress bar.
        local overshootRecord = {
            id = "live-overshoot",
            name = "Live Overshoot",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
        records[overshootRecord.id] = overshootRecord
        local overshootJourney = T.truthy(PNC.Travel.Service.Start(
            overshootRecord,
            {
                journeyId = "journey:live-overshoot",
                destination = { x = 10, y = 5, z = 0 },
                arrivalAction = { type = "roam", radius = 4 },
            }
        ))
        local overshootBody = {
            getX = function() return 10 end,
            getY = function() return 7 end,
            getZ = function() return 0 end,
        }
        PNC.Travel.Service.TickLive(overshootRecord, overshootBody, worldHour)
        T.truthy(overshootJourney.state == "arrived",
            "live endpoint projection did not finalize arrival")
        T.near(overshootRecord.x, 10, 0.001,
            "live endpoint recovery x")
        T.near(overshootRecord.y, 5, 0.001,
            "live endpoint recovery y")
        T.truthy(PNC.Travel.Service.GetProgress(overshootRecord).state == "arrived",
            "live endpoint recovery left the journey en route")

        -- A live journey that remains physically stationary must release its old
        -- movement owner without losing the durable journey identity.
        local resetCount = 0
        local fallbackCount = 0
        PNC.Const.TRAVEL_LIVE_PROGRESS_TIMEOUT_MS = 1000
        PNC.Const.TRAVEL_LIVE_RECOVERY_COOLDOWN_MS = 1000
        PNC.Const.ENGINE_PATH_FALLBACK_COOLDOWN_MS = 2000
        PNC.PathService = {
            Commands = {
                Reset = function()
                    resetCount = resetCount + 1
                end,
            },
        }
        PNC.NavigationRouter = {
            ActivateFallback = function(_, reason, durationMs)
                fallbackCount = fallbackCount + 1
                T.equal(reason, "travel_live_stall", "live stall reason")
                T.equal(durationMs, 2000, "live stall fallback duration")
                return true
            end,
        }
        local stalledRecord = {
            id = "live-stalled",
            name = "Live Stalled",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
        records[stalledRecord.id] = stalledRecord
        local stalledJourney = T.truthy(PNC.Travel.Service.Start(stalledRecord, {
            journeyId = "journey:live-stalled",
            destination = { x = 40, y = 0, z = 0 },
        }))
        T.equal(resetCount, 1, "new travel did not reset the prior movement owner")
        local stalledBody = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local recovered, recoveryReason = PNC.Travel.Service.CheckLiveProgress(
            stalledRecord, stalledBody, 1000)
        T.falsy(recovered, "first live progress sample recovered too early")
        recovered, recoveryReason = PNC.Travel.Service.CheckLiveProgress(
            stalledRecord, stalledBody, 2501)
        T.truthy(recovered and recoveryReason == "recovered",
            "stationary live journey did not self-recover")
        T.equal(stalledJourney.journeyId, "journey:live-stalled",
            "live recovery replaced the durable journey")
        T.equal(stalledJourney.state, "en_route",
            "live recovery changed the durable travel state")
        T.equal(fallbackCount, 1, "live stall did not activate fallback")
        T.equal(resetCount, 2, "live stall did not reset the movement owner")

        local customArrivalCalls = 0
        local customAction
        T.truthy(PNC.Travel.Arrivals.RegisterHandler("trading",
            function(record, _, action)
                customArrivalCalls = customArrivalCalls + 1
                customAction = action
                record.orderSpec = {
                    kind = "trading",
                    marketID = action.marketID,
                }
                return true, "trading_started"
            end
        ), "custom arrival handler did not register")
        local tradingRecord = {
            id = "trading-arrival",
            name = "Trading Arrival",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
        }
        records[tradingRecord.id] = tradingRecord
        worldHour = 0
        local tradingJourney = T.truthy(PNC.Travel.Service.Start(tradingRecord, {
            journeyId = "journey:trading-arrival",
            destination = { x = 10, y = 0, z = 0 },
            speedTilesPerWorldHour = 10,
            arrivalAction = {
                type = "trading",
                marketID = "market:west-point",
            },
        }))
        worldHour = 1
        PNC.Travel.Service.Advance(tradingRecord, worldHour)
        T.truthy(customArrivalCalls == 1,
            "custom arrival handler was not called exactly once")
        T.truthy(customAction.marketID == "market:west-point",
            "custom arrival action lost its parameters")
        T.truthy(tradingRecord.orderSpec.kind == "trading"
            and tradingRecord.orderSpec.marketID == "market:west-point",
            "custom arrival handler could not install its behavior")
        PNC.Travel.Service.Advance(tradingRecord, worldHour + 1)
        T.truthy(customArrivalCalls == 1,
            "completed arrival action was dispatched twice")
        local tradingSummary = PNC.Travel.Model.BuildSummary(
            tradingJourney,
            true
        )
        local restoredTrading = PNC.Travel.Model.Normalize(
            tradingSummary,
            tradingRecord,
            worldHour
        )
        T.truthy(restoredTrading.arrivalAction.type == "trading"
            and restoredTrading.arrivalAction.marketID == "market:west-point"
            and restoredTrading.arrivalHandled == true,
            "arrival action did not survive journey persistence")

        -- Follow owns the position lane even when an older save left a terminal
        -- return-home journey attached to the record. The stale route must not project
        -- its base destination into the abstract follower or the map summary.
        local blockedFollowRecord = {
            id = "blocked-follow-start",
            name = "Blocked Follow Start",
            x = 7400,
            y = 6100,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = { followOrderActive = true },
            orderSpec = { kind = "follow" },
        }
        records[blockedFollowRecord.id] = blockedFollowRecord
        local blockedFollowJourney, blockedFollowReason =
            PNC.Travel.Service.Start(blockedFollowRecord, {
                destination = { x = 100, y = 100, z = 0 },
            })
        T.falsy(blockedFollowJourney,
            "generic travel must not replace a Follow owner")
        T.equal(blockedFollowReason, "FOLLOWING_PLAYER",
            "Follow replacement refusal is explicit")
        local explicitTravel = T.truthy(PNC.Travel.Service.Start(
            blockedFollowRecord,
            {
                destination = { x = 100, y = 100, z = 0 },
                allowFollowOverride = true,
            }
        ))
        T.truthy(explicitTravel, "explicit movement override remains available")

        local staleFollowRecord = {
            id = "stale-follow",
            name = "Stale Follow",
            x = 7400,
            y = 6100,
            z = 0,
            alive = true,
            presenceState = "abstract",
            runtime = {},
            orderSpec = { kind = "travel" },
        }
        records[staleFollowRecord.id] = staleFollowRecord
        worldHour = 0
        local staleFollowJourney = T.truthy(PNC.Travel.Service.Start(
            staleFollowRecord,
            {
                journeyId = "journey:stale-follow",
                destination = { x = 100, y = 100, z = 0 },
                speedTilesPerWorldHour = 100,
            }
        ))
        staleFollowRecord.x, staleFollowRecord.y = 7400, 6100
        staleFollowRecord.orderSpec = { kind = "follow" }
        staleFollowRecord.runtime.followOrderActive = true
        staleFollowJourney.state = "arrived"
        staleFollowJourney.arrivalHandled = true
        staleFollowJourney.distanceTravelled = staleFollowJourney.distanceTotal
        local protected, protectedChanged = PNC.Travel.Service.Advance(
            staleFollowRecord, 20)
        T.equal(protected, staleFollowJourney,
            "follow protection returns the attached stale journey")
        T.falsy(protectedChanged, "stale follow journey must not advance")
        T.near(staleFollowRecord.x, 7400, 0.001,
            "terminal travel must not reset the follower x")
        T.near(staleFollowRecord.y, 6100, 0.001,
            "terminal travel must not reset the follower y")
        T.falsy(PNC.Travel.Service.GetProgress(staleFollowRecord),
            "follow position must not expose stale travel progress")

        staleFollowJourney.state = "en_route"
        local superseded, supersedeReason = PNC.Travel.Service.Supersede(
            staleFollowRecord, "companion_follow_requested")
        T.truthy(superseded, "follow supersedes an active stale journey")
        T.equal(supersedeReason, "travel_superseded", "supersede reason")
        T.falsy(staleFollowRecord.travel,
            "follow supersede must retire the stale journey")
        T.equal(staleFollowRecord.orderSpec.kind, "follow",
            "supersede must not replace the follow order")

        -- Population-scale abstraction: all 100 records advance in one O(N) refresh,
        -- without creating or pathing any live engine bodies.
        records = {}
        for i = 1, 100 do
            local record = {
                id = "scale:" .. tostring(i),
                name = "Scale Traveller " .. tostring(i),
                x = i,
                y = i * 2,
                z = 0,
                alive = true,
                presenceState = "abstract",
                runtime = {},
            }
            records[record.id] = record
            T.truthy(PNC.Travel.Service.Start(record, {
                journeyId = "journey:scale:" .. tostring(i),
                destination = { x = i + 300, y = i * 2, z = 0 },
                durationWorldHours = 1,
            }))
        end
        rosterCount = 0
        worldHour = 10
        for _, record in pairs(records) do
            record.travel.lastAdvancedWorldHour = 10
            record.travel.departedWorldHour = 10
        end
        nowMs = 2000
        worldHour = 10.5
        T.truthy(PNC.Travel.Service.RefreshAbstractPositions(nowMs, true) == 100,
            "100-NPC abstract refresh count")
        T.truthy(rosterCount == 0,
            "abstract interpolation emitted per-step roster traffic")
        for _, record in pairs(records) do
            T.near(record.travel.distanceTravelled, 150, 0.001, "100-NPC half-route projection")
        end
        nowMs = 3000
        worldHour = 11
        T.truthy(PNC.Travel.Service.RefreshAbstractPositions(nowMs, true) == 100,
            "100-NPC arrival refresh count")
        T.truthy(rosterCount == 100,
            "arrival state changes were not replicated once per traveller")
        for _, record in pairs(records) do
            T.truthy(record.travel.state == "arrived",
                "abstract traveller did not arrive coherently")
            T.truthy(record.orderSpec.kind == "roam",
                "abstract arrival did not switch to default roaming")
            T.near(record.orderSpec.radius, 6, 0.001, "abstract default roam radius")
        end

        T.truthy(dirtyCount > 0 and rosterCount > 0,
            "travel changes were not connected to persistence/network dirtiness")
        T.truthy(arrivalCount >= 100, "arrival events were not emitted")
    end)

    T.test("travel_tactics_and_durability", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatProfile.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractAftermathService.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractHazardResolver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Travel_Tactics.lua")

        local function assertTrue(cond, label)
            if not cond then error((label or "assertTrue") .. " failed") end
        end

        local function assertEq(a, b, label)
            if a ~= b then error((label or "assertEq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
        end

        local Tactics = PNC.BehaviorTravelTactics
        local Hazard = PNC.AbstractHazardResolver
        local Aftermath = PNC.AbstractAftermathService
        local WorldEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
        local CoreHazards = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"

        local function fakeZed(x, y)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isDead = function() return false end,
            }
        end

        local prevSpatial = PNC.SpatialIndex
        local mockZombies = {}
        PNC.SpatialIndex = {
            QueryZombies = function() return mockZombies end,
        }

        local guard = {
            id = "tactics_guard_1",
            alive = true,
            recruited = true,
            x = 100,
            y = 100,
            z = 0,
            health = { current = 100, max = 100 },
            affiliation = { role = "guard" },
            equipment = {
                primaryFullType = "Base.Shotgun",
                ammoCount = 24,
                wornItems = { "Base.Vest_BulletArmy" },
            },
            runtime = {},
        }
        local target = { x = 200, y = 100, z = 0 }

        -- 1. Clear road -> proceed.
        mockZombies = {}
        local dClear = Tactics.Evaluate(guard, nil, target, 1000)
        assertEq(dClear.action, "proceed", "clear road proceeds")

        -- 2. Single close zombie -> proactive engage.
        mockZombies = { fakeZed(104, 100) }
        local dEngage = Tactics.Evaluate(guard, nil, target, 2000)
        assertEq(dEngage.action, "engage", "single close zombie triggers proactive engage")
        assertTrue(dEngage.combatTarget ~= nil, "proactive combatTarget populated")

        -- 3. Medium pack ahead -> lateral flank detour away from horde centroid (y=102 -> flank to negative y).
        mockZombies = {
            fakeZed(108, 102), fakeZed(109, 103), fakeZed(110, 102),
            fakeZed(111, 104), fakeZed(112, 103),
        }
        local dFlank = Tactics.Evaluate(guard, nil, target, 3000)
        assertEq(dFlank.action, "flank", "medium pack triggers lateral flank detour")
        assertTrue(dFlank.moveY < 100, "flank steers away from horde centroid side")

        -- 4. Overwhelming horde -> break contact & flee + temporary corridor penalty.
        CoreHazards.Reset()
        mockZombies = {}
        for i = 1, 12 do
            mockZombies[i] = fakeZed(106 + (i % 4), 100 + math.floor(i / 4))
        end
        local dFlee = Tactics.Evaluate(guard, nil, target, 4000)
        assertEq(dFlee.action, "flee", "overwhelming horde triggers flee")
        assertEq(dFlee.mode, "run", "flee sprints")
        assertTrue(dFlee.moveX < 100, "flee moves away from horde centroid")
        assertTrue(guard.runtime.fleeingFromThreat == true, "fleeingFromThreat flag set for off-camera SOS handoff")
        assertTrue(CoreHazards.GetDebugSummary().temporaryPenaltyCount >= 1, "live horde applied temporary corridor penalty")

        -- 5. Off-camera SOS refuge priority: forest fallback when no building, then area fallback.
        local prevSandbox = _G.SandboxVars
        _G.SandboxVars = {
            ProjectHoomans = {
                OffCameraColonistSOSChance = 100.0,
                OffCameraColonistSOSItemLossPercent = 0.0,
            },
        }
        local prevGetWorld = _G.getWorld
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getBuildingsIntersecting = function()
                            return { size = function() return 0 end }
                        end,
                        getZonesIntersecting = function()
                            return {
                                size = function() return 1 end,
                                get = function()
                                    return {
                                        getType = function() return "DeepForest" end,
                                        getX = function() return 140 end,
                                        getY = function() return 130 end,
                                        getWidth = function() return 20 end,
                                        getHeight = function() return 20 end,
                                    }
                                end,
                            }
                        end,
                    }
                end,
            }
        end

        WorldEvents.Reset()
        local forestCol = { id = "col_forest", name = "Forest Scout", alive = true, recruited = true, x = 100, y = 100, z = 0, health = { current = 100, max = 100 } }
        local outcomeForest = Hazard.ApplyColonistLossPolicy(forestCol, 100, 100, 10.0, "live_flee_escape", "forest_test")
        assertEq(outcomeForest, "SOS", "forest refuge triggers SOS")
        assertEq(forestCol.sosState.refugeKind, "forest", "forest zone chosen when no building nearby")
        assertEq(forestCol.x, 150, "moved to forest center x")

        -- No building and no forest -> open area fallback.
        _G.getWorld = function() return nil end
        local areaCol = { id = "col_area", name = "Road Scout", alive = true, recruited = true, x = 100, y = 100, z = 0, health = { current = 100, max = 100 } }
        local outcomeArea = Hazard.ApplyColonistLossPolicy(areaCol, 100, 100, 10.0, "live_flee_escape", "area_test")
        assertEq(outcomeArea, "SOS", "area refuge triggers SOS")
        assertEq(areaCol.sosState.refugeKind, "area", "area refuge used when no building or forest")

        -- 6. Reload durability: aftermath/SOS events survive WorldEvents reset via Store.Registry.
        local prevStore = PNC.HoomansWorldView
        PNC.HoomansWorldView = { Registry = {}, WorldAgeHours = function() return 15.0 end }
        -- Re-bind aftermath store sync via direct snapshot round-trip.
        local snap = WorldEvents.ExportSnapshot()
        WorldEvents.Reset()
        assertEq(#WorldEvents.List(), 0, "cleared before restore")
        local restoredCount = WorldEvents.RestoreSnapshot(snap, 15.0)
        assertTrue(restoredCount >= 2, "both SOS events restored across server restart")

        PNC.HoomansWorldView = prevStore
        PNC.SpatialIndex = prevSpatial
        _G.SandboxVars = prevSandbox
        _G.getWorld = prevGetWorld
        CoreHazards.Reset()
        WorldEvents.Reset()
        print("PASS: pnc_travel_tactics_and_durability_smoke")
    end)

    T.test("traversal_route_edges", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/"

        instanceof = function(object, className)
            return object and object.__type == className
        end

        local function makeSquare(x, y)
            return {
                x = x,
                y = y,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function() return 0 end,
                isFree = function() return true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                getBuilding = function() return nil end,
                getRoom = function() return nil end,
                isWallTo = function() return false end,
                isBlockedTo = function() return false end,
            }
        end

        local squares = {
            ["0:0"] = makeSquare(0, 0),
            ["1:0"] = makeSquare(1, 0),
            ["2:0"] = makeSquare(2, 0),
            ["1:1"] = makeSquare(1, 1),
        }
        local cell = {
            getGridSquare = function(_, x, y)
                return squares[tostring(x) .. ":" .. tostring(y)]
            end,
        }
        getCell = function() return cell end

        local door = {
            __type = "IsoDoor",
            IsOpen = function() return false end,
            isLocked = function() return false end,
            isLockedByKey = function() return false end,
            isBarricaded = function() return false end,
            isObstructed = function() return false end,
        }
        squares["0:0"].getDoorTo = function(_, other)
            return other == squares["1:0"] and door or nil
        end

        PNC = { Const = {} }

        T.load(ROOT .. "PNC_TraversalQuery.lua")

        local canPlan, kind = PNC.TraversalQuery.CanPlanStep(
            0.5, 0.5, 0, 1.5, 0.5, 0, cell, {}, {}
        )
        T.truthy(canPlan and kind == "door_open", "usable door was not routable")

        door.isLocked = function() return true end
        canPlan, kind = PNC.TraversalQuery.CanPlanStep(
            0.5, 0.5, 0, 1.5, 0.5, 0, cell, {}, {}
        )
        T.truthy(not canPlan and kind == "door_unusable", "locked door was routed")
        door.isLocked = function() return false end
        squares["0:0"].getDoorTo = function() return nil end

        local window = {
            __type = "IsoWindow",
            IsOpen = function() return false end,
            isSmashed = function() return false end,
            isPermaLocked = function() return false end,
            isBarricaded = function() return false end,
        }
        squares["0:0"].getWindowTo = function(_, other)
            return other == squares["1:0"] and window or nil
        end
        canPlan, kind = PNC.TraversalQuery.CanPlanStep(
            0.5, 0.5, 0, 1.5, 0.5, 0, cell, {}, {}
        )
        T.truthy(canPlan and kind == "window_climb", "usable window was not routable")
        squares["0:0"].getWindowTo = function() return nil end

        squares["0:0"].getHoppableTo = function(_, other)
            return other == squares["1:0"] and window or nil
        end
        T.truthy(
            PNC.TraversalQuery.GetFenceBetween(squares["0:0"], squares["1:0"]) == nil,
            "window was incorrectly classified as a fence"
        )
        squares["0:0"].getHoppableTo = nil

        local genericHoppable = {
            isHoppable = function() return true end,
        }
        squares["0:0"].getHoppableTo = function(_, other)
            return other == squares["1:0"] and genericHoppable or nil
        end
        T.truthy(
            PNC.TraversalQuery.GetFenceBetween(squares["0:0"], squares["1:0"]) == genericHoppable,
            "generic hoppable fence was rejected"
        )
        squares["0:0"].getHoppableTo = nil

        local fenceProperties = {
            get = function(_, name)
                return name == "FenceTypeLow" and "Wood" or nil
            end,
        }
        local fence = {
            getProperties = function() return fenceProperties end,
            isHoppable = function() return true end,
        }
        -- IsoGridSquare.getHoppableThumpable()/getWallHoppable() take a GridSquareEdge,
        -- not the north flag, so the boolean edge probe must model the real overloads:
        -- getHoppable(boolean) / getHoppableWall(boolean) / getThumpableWallOrHoppable(boolean).
        squares["1:0"].getThumpableWallOrHoppable = function(_, northEdge)
            return northEdge == false and fence or nil
        end
        canPlan, kind = PNC.TraversalQuery.CanPlanStep(
            0.5, 0.5, 0, 1.5, 0.5, 0, cell, {}, {}
        )
        T.truthy(canPlan and kind == "fence_climb", "hoppable fence was not routable")
        T.truthy(
            PNC.TraversalQuery.GetFenceBetween(squares["0:0"], squares["1:1"]) == nil,
            "diagonal fence lookup accepted a non-crossing edge"
        )
        local passageBody = {
            getX = function() return 0.1 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
        }
        T.truthy(
            PNC.TraversalQuery.FindPassageToward(
                passageBody, 2.5, 0.5, 0, cell
            ) == nil,
            "fence was selected before the body reached its edge"
        )
        passageBody.getX = function() return 0.5 end
        T.truthy(
            PNC.TraversalQuery.FindPassageToward(
                passageBody, 2.5, 0.5, 0, cell
            ) ~= nil,
            "nearby fence edge was not selected"
        )

        local tallFenceProperties = {
            get = function(_, name)
                return name == "FenceTypeHigh" and "Metal" or nil
            end,
        }
        local tallFence = {
            getProperties = function() return tallFenceProperties end,
            isTallHoppable = function() return true end,
        }
        squares["0:0"].getHoppableTo = function(_, other)
            return other == squares["1:0"] and tallFence or nil
        end
        canPlan, kind = PNC.TraversalQuery.CanPlanStep(
            0.5, 0.5, 0, 1.5, 0.5, 0, cell, {}, {}
        )
        T.truthy(
            canPlan and kind == "fence_climb_tall",
            "pair-based tall hoppable fence was not routable"
        )
    end)

    T.test("vanilla_utilities_world_events", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })
        package.path = "../psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path

        local mockPowerOn = true
        local mockWorldDays = 10
        local mockWaterShutDay = 14
        local nowMs = 10000
        local deliveredBeats = {}
        local hookHandlers = {
            OnElectricityChanged = {},
            OnGameStart = {},
            EveryHours = {},
        }

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = function() return nowMs end

        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return mockWorldDays end,
                getWorldAgeHours = function() return mockWorldDays * 24 end,
            }
        end

        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return mockPowerOn end,
                getElecShutModifier = function() return 12 end,
                getWaterShutModifier = function() return mockWaterShutDay end,
            }
        end

        getWorld = function()
            return {
                isHydroPowerOn = function() return mockPowerOn end,
            }
        end

        Events = {
            OnElectricityChanged = {
                Add = function(fn) hookHandlers.OnElectricityChanged[#hookHandlers.OnElectricityChanged + 1] = fn end,
            },
            OnGameStart = {
                Add = function(fn) hookHandlers.OnGameStart[#hookHandlers.OnGameStart + 1] = fn end,
            },
            EveryHours = {
                Add = function(fn) hookHandlers.EveryHours[#hookHandlers.EveryHours + 1] = fn end,
            },
        }

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedWorldEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Adapter = Core.WorldEventAdapter
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local npcs = {
            { id = "npc_u1", coreActorID = "actor_u1", name = "Nina", alive = true, x = 100, y = 100, z = 0 },
            { id = "npc_u2", coreActorID = "actor_u2", name = "Tariq", alive = true, x = 102, y = 100, z = 0 },
        }

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return nowMs end,
                NowWorldAgeHours = function() return mockWorldDays * 24 end,
                ForEachPlayer = function(cb)
                    cb({
                        getX = function() return 100 end,
                        getY = function() return 100 end,
                        getZ = function() return 0 end,
                        getOnlineID = function() return 1 end,
                    })
                end,
            },
            SpatialIndex = {
                QueryNPCs = function() return npcs end,
            },
            Perception = {
                GetTeamKey = function() return "team_u" end,
                AreWarningAllies = function() return true end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    RegisterHook = function() end,
                    FindCalmSpeakerNearPlayer = function() return npcs[1], npcs[2] end,
                    Emit = function(evName, payload)
                        deliveredBeats[#deliveredBeats + 1] = { name = evName, payload = payload }
                        return true
                    end,
                },
                BeatContext = {
                    GetWorldUtilities = function()
                        return {
                            powerOn = mockPowerOn,
                            waterOn = mockWorldDays < mockWaterShutDay,
                            elecShutDay = 12,
                            waterShutDay = mockWaterShutDay,
                            currentDay = math.floor(mockWorldDays),
                            powerOutToday = (not mockPowerOn) and math.floor(mockWorldDays) == 12,
                            waterOutToday = (mockWorldDays >= mockWaterShutDay) and math.floor(mockWorldDays) == mockWaterShutDay,
                        }
                    end,
                },
            },
        }

        require "PNC/WorldKnowledge/PNC_WorldKnowledge"
        require "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ"
        require "PNC/Director/PNC_ScopedWorldEventDirector"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities"

        ScopedWorldEvents.Reset()
        Observer.Reset()
        CoreWKG.Reset()
        PNC.ConvoEngine.DialogueBeats.ResetUtilitiesRuntime()

        -- 1. Hoomans default water reader uses Core utility authority cleanly
        local readers = PNC.WorldKnowledge.DefaultAuthorityReaders()
        local wVal, wSrc = readers.water()
        T.equal(wVal, true, "day 10 water initially ON")
        T.truthy(tostring(wSrc):find("WaterShutModifier", 1, true) ~= nil, "water source grounded")

        -- 2. Initial state on -> 0 global utility cutoff events
        PNC.ConvoEngine.DialogueBeats.CheckUtilities(nowMs)
        T.falsy(ScopedWorldEvents.Get("core:utility:electricity_cutoff"), "no premature power cutoff")
        T.falsy(ScopedWorldEvents.Get("core:utility:water_cutoff"), "no premature water cutoff")

        -- 3. Electricity cuts off on day 12 via Beats/OnElectricityChanged -> single Core event + fact + beat
        mockPowerOn = false
        mockWorldDays = 12.1
        nowMs = 30000
        for _, fn in ipairs(hookHandlers.OnElectricityChanged) do
            fn()
        end
        local elecEv = ScopedWorldEvents.Get("core:utility:electricity_cutoff")
        T.truthy(elecEv ~= nil, "Core electricity cutoff registered on transition")
        T.equal(elecEv.scope, "global", "electricity cutoff global")
        T.truthy(CoreWKG.Ledger.Get(CoreWKG.LedgerState, "fact:core:utility.electricity_cutoff:global") ~= nil,
            "electricity cutoff fact in Core WorldKnowledge")
        T.equal(#deliveredBeats, 1, "beat emitted once for power shutoff")

        -- 4. Water cuts off on day 14 -> single Core event + fact + beat
        mockWorldDays = 14.1
        nowMs = 60000
        PNC.ConvoEngine.DialogueBeats.CheckUtilities(nowMs)
        local waterEv = ScopedWorldEvents.Get("core:utility:water_cutoff")
        T.truthy(waterEv ~= nil, "Core water cutoff registered on transition")
        T.equal(waterEv.scope, "global", "water cutoff global")
        T.truthy(CoreWKG.Ledger.Get(CoreWKG.LedgerState, "fact:core:utility.water_cutoff:global") ~= nil,
            "water cutoff fact in Core WorldKnowledge")
        T.equal(#deliveredBeats, 2, "beat emitted once for water shutoff")

        -- 5. Repeat checks do NOT duplicate Core utility events or beats
        nowMs = 90000
        PNC.ConvoEngine.DialogueBeats.CheckUtilities(nowMs)
        T.equal(#ScopedWorldEvents.QueryActive({ global = true }), 2, "still exactly 2 global utility events")
        T.equal(#deliveredBeats, 2, "no duplicate beat emissions")

        -- 6. Synthetic event director rejects global defaults
        local synGlobal, synErr = PNC.ScopedWorldEventDirector.EvaluateBucket(336, { scope = "global", timeBucket = 14 })
        T.falsy(synGlobal, "synthetic crisis blocked from global scope")
        T.equal(synErr, "synthetic_global_scope_forbidden", "synthetic global error reason")
    end)

    T.test("world_clock", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 1000
        local worldHours = 29.0
        local timeOfDay = 14.0
        local engineReads = 0

        getGameTime = function()
            engineReads = engineReads + 1
            return {
                getWorldAgeHours = function() return worldHours end,
                getTimeOfDay = function() return timeOfDay end,
            }
        end

        PNC = {
            Core = {
                Now = function() return nowMs end,
            },
        }

        local Clock = T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_WorldClock.lua")

        -- 1. Caching: multiple reads inside CACHE_TTL_MS hit engine only once.
        Clock.Reset()
        local snap1 = Clock.Snapshot(nowMs)
        T.equal(engineReads, 1, "first Snapshot should sample engine once")
        T.equal(snap1.timeOfDay, 14.0, "timeOfDay mismatch")
        T.equal(snap1.band, "day", "14:00 should be day")
        T.falsy(snap1.isNightCamp, "14:00 should not be night camp")
        T.falsy(snap1.isSleepCurfew, "14:00 should not be sleep curfew")

        nowMs = nowMs + 100
        T.equal(Clock.GetTimeOfDay(), 14.0, "cached GetTimeOfDay mismatch")
        T.equal(Clock.GetWorldAgeHours(), 29.0, "cached GetWorldAgeHours mismatch")
        T.falsy(Clock.IsNightCampHour(), "cached IsNightCampHour mismatch")
        T.falsy(Clock.IsSleepCurfewHour(), "cached IsSleepCurfewHour mismatch")
        T.equal(engineReads, 1, "subsequent reads within TTL should use cache")

        -- 2. Cache expiry refreshes from engine.
        timeOfDay = 20.0
        worldHours = 35.0
        nowMs = nowMs + Clock.CACHE_TTL_MS
        local snap2 = Clock.Snapshot(nowMs)
        T.equal(engineReads, 2, "Snapshot after TTL should resample engine")
        T.equal(snap2.timeOfDay, 20.0, "refreshed timeOfDay mismatch")
        T.equal(snap2.band, "dusk", "20:00 should be dusk")
        T.truthy(snap2.isNightCamp, "20:00 should be night camp")
        T.falsy(snap2.isSleepCurfew, "20:00 should not yet be 11 PM sleep curfew")

        -- 3. 11 PM curfew & overnight cycle key consistency.
        timeOfDay = 23.5
        worldHours = 38.5
        local snap3 = Clock.Snapshot(nowMs, true)
        T.equal(engineReads, 3, "forced Snapshot should resample engine")
        T.truthy(snap3.isNightCamp, "23:30 should be night camp")
        T.truthy(snap3.isSleepCurfew, "23:30 should be sleep curfew")
        T.equal(snap3.band, "night", "23:30 should be night band")

        local keyEvening, dawnEvening = Clock.NightCycleKey(35.0, 20.0)
        local keyLate, dawnLate = Clock.NightCycleKey(41.0, 2.0)
        T.equal(keyEvening, keyLate, "20:00 and 02:00 of the same night must share one cycle key")
        T.near(dawnEvening, dawnLate, 0.01, "dawn world-age hour should match across midnight")
        T.near(Clock.NightRemainingHours(20.0), 10.0, 0.01, "20:00 -> 06:00 should be 10h remaining")
        T.near(Clock.NightRemainingHours(2.0), 4.0, 0.01, "02:00 -> 06:00 should be 4h remaining")
        T.equal(Clock.NightRemainingHours(12.0), 0, "12:00 daytime should have 0 night hours remaining")
    end)
end)

return T.finish("abstract_world_travel.abstract_world_travel_bravo")
