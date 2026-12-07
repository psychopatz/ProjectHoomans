-- Consolidated ProjectHoomans domain test suite: settlement_facilities/settlement_facilities_delta (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("settlement_facilities.settlement_facilities_delta", function()
    T.test("group_camp_coordinator_integration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local records = {}
        local bodies = {}
        local buildRootOnly
        local coordinatorCalls = 0
        local coordinatorOptions

        local function makeRecord(id)
            local record = {
                id = id,
                alive = true,
                recruited = true,
                presenceState = "live",
                owner = "alice",
                orderSpec = {
                    kind = "follow",
                    ownerUsername = "alice",
                    ownerOnlineID = 7,
                },
                runtime = {},
            }
            records[id] = record
            bodies[id] = {
                isDead = function() return false end,
                getX = function() return id == "npc-a" and 2 or 4 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
            return record
        end

        makeRecord("npc-a")
        makeRecord("npc-b")
        -- Nearby group CAMP must not require the old order to still be FOLLOW. The
        -- command is allowed to replace another owned companion order.
        records["npc-b"].orderSpec.kind = "guard"

        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getUsername = function() return "alice" end,
            getOnlineID = function() return 7 end,
            isDead = function() return false end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ORDER_FOLLOW = "follow",
                ORDER_CAMP = "camp",
                COMPANION_COMMAND_RADIUS = 20,
                CAMP_RADIUS = 3,
                CAMP_RESOURCE_RADIUS = 12,
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_MELEE = "melee",
                ATTACK_TYPE_RANGED = "ranged",
                ATTACK_TYPE_NONE = "none",
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1234 end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Identity = {
                Verifier = {
                    IsCompanion = function(record) return record.recruited == true end,
                    IsOwnedByPlayer = function(record, value)
                        return record.owner == value.getUsername()
                    end,
                },
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
                ForEach = function(callback)
                    callback(records["npc-a"])
                    callback(records["npc-b"])
                end,
            },
            OrderSystem = {
                SetOrder = function(record, orderSpec)
                    record.orderSpec = orderSpec
                end,
            },
            Network = {
                BroadcastRecord = function() end,
            },
            ConvoEngine = {
                CampSiteResolver = {
                    ValidateClientSite = function(target)
                        local hint = target.clientHint
                        return {
                            kind = "camp_site",
                            scope = hint.scope,
                            siteScope = hint.siteScope,
                            siteID = hint.siteID,
                            x = hint.x,
                            y = hint.y,
                            z = hint.z,
                            radius = 3,
                            stopDistance = 0.7,
                            label = hint.label,
                        }
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Commands/PNC_CompanionCommandRegistry.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Commands/PNC_CompanionCommandDefinitions.lua"
        )

        PNC.CampZoneService = {
            BuildGroup = function(_, recipients, options)
                buildRootOnly = options.rootOnly
                T.equal(#recipients, 2, "registry sends only explicit live group ids")
                return { revision = 3, assignments = {} }
            end,
        }
        PNC.CampMovementCoordinator = {
            StartGroupCamp = function(site, recipients, directory, options)
                    coordinatorCalls = coordinatorCalls + 1
                    coordinatorOptions = options
                T.equal(site.siteID, "room:living",
                    "coordinator receives the validated client root site")
                T.equal(directory, nil,
                    "root transit does not build a full zone directory")
                for index = 1, #recipients do
                    recipients[index].orderSpec = {
                        kind = "camp",
                        campId = options.campId,
                        x = site.x,
                        y = site.y,
                        z = site.z,
                        placementState = index == 1 and "moving" or "queued",
                    }
                end
                return #recipients, "commanded", { "npc-a", "npc-b" }
            end,
        }

        local affected, reason, targetIDs = PNC.CompanionCommands.Execute(player, {
            commandID = "camp",
            scope = "group",
            targetIDs = { "npc-a", "npc-b" },
            campSiteHint = {
                scope = "room",
                siteScope = "room",
                siteID = "room:living",
                x = 5,
                y = 5,
                z = 0,
                label = "living room",
            },
        })
        T.equal(affected, 2, "group camp returns coordinator target count")
        T.equal(reason, "commanded", "group camp returns coordinator reason")
        T.equal(#targetIDs, 2, "group camp returns coordinator target ids")
        T.equal(buildRootOnly, nil,
            "normal coordinator admission skips zone allocation entirely")
        T.equal(coordinatorCalls, 1,
            "registry invokes one coordinator session for the group")
        T.equal(coordinatorOptions.ownerKey, "7",
            "coordinator ownership is tied to the issuing player")
        T.equal(records["npc-a"].orderSpec.placementState, "moving",
            "coordinator owns the first placement state")
        T.equal(records["npc-b"].orderSpec.placementState, "queued",
            "coordinator owns later placement states")
    end)

    T.test("immersion_rooms_vehicles_chronicle", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Core = { Now = function() return 100000 end } }

        local sim = {
            hour = 22, -- night
            powerOn = false,
        }

        function getGameTime()
            return {
                getTimeOfDay = function() return sim.hour end,
                getWorldAgeDaysSinceBegin = function() return 3 end,
            }
        end

        function getWorld()
            return { isHydroPowerOn = function() return sim.powerOn end }
        end

        function getClimateManager()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getSnowIntensity = function() return 0 end,
                getWindIntensity = function() return 0 end,
                getWindspeedKph = function() return 0 end,
                getTemperature = function() return 18 end,
                getIsThunderStorming = function() return false end,
                getWeatherPeriod = function() return { isRunning = function() return false end } end,
            }
        end

        -- 1. Load & verify all 3 new ConvoDSL packs
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local convoFiles = {
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_immersion_beats.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_building_rooms.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_territory_arrival.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_vehicle_banter.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/story_quiet_moment.convo",
        }
        for _, path in ipairs(convoFiles) do
            local fh = assert(io.open(path, "r"), "convo file exists: " .. path)
            local text = fh:read("*a")
            fh:close()
            local script, err = ConvoDSL.ParseText(text, path, "EN")
            T.equal(err, nil, "parse clean: " .. path)
            ConvoDSL.ApplyScripts({ script }, "EN")
        end

        local poolChecks = {
            { "semantic.world.room.notice", "room_pharmacy_open" },
            { "semantic.world.room.notice", "room_armory_open" },
            { "semantic.world.room.notice", "room_police_open" },
            { "semantic.world.room.notice", "room_firestation_open" },
            { "semantic.world.room.notice", "room_military_open" },
            { "semantic.world.room.notice", "room_prison_open" },
            { "semantic.world.room.notice", "room_school_open" },
            { "semantic.world.room.notice", "room_grocery_open" },
            { "semantic.world.room.notice", "room_hardware_open" },
            { "semantic.world.room.notice", "room_gasstation_open" },
            { "semantic.world.room.notice", "room_warehouse_open" },
            { "semantic.world.room.notice", "room_farm_open" },
            { "semantic.world.room.notice", "room_house_open" },
            { "semantic.world.territory.arrival", "own_base_open" },
            { "semantic.world.territory.arrival", "allied_base_open" },
            { "semantic.world.territory.arrival", "neutral_base_open" },
            { "semantic.world.territory.arrival", "hostile_base_open" },
            { "semantic.world.territory.arrival", "left_hostile_base_open" },
            { "semantic.world.darkness", "dark_indoors_open" },
            { "semantic.world.darkness", "light_restored_open" },
            { "semantic.world.daycycle", "dusk_warning_open" },
            { "semantic.world.daycycle", "dawn_survived_open" },
            { "semantic.world.quiet_moment", "quiet_downtime_open" },
            { "semantic.world.vehicle.banter", "vehicle_enter_open" },
            { "semantic.world.vehicle.banter", "vehicle_low_fuel_open" },
            { "semantic.world.vehicle.banter", "vehicle_exit_open" },
        }
        for _, c in ipairs(poolChecks) do
            local sel = Catalog.Select(c[1], { npcID = "n1", combatReactionRole = c[2] }, "s1")
            T.truthy(sel ~= nil and type(sel.fallback) == "string" and #sel.fallback > 0,
                "resolved " .. c[1] .. " role=" .. c[2])
        end

        local quietStory = ConvoDSL.GetStory("convo.quiet_moment.downtime")
        T.truthy(quietStory ~= nil, "story convo.quiet_moment.downtime compiled into FlowRegistry")

        -- 2. Verify Room-Entry + Darkness/Light + Night->Dawn watchers (actor-agnostic AI squad)
        local Beats = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"
        local Dir = PNC.ConvoEngine.ConversationDirector

        local aiA = { id = "ai1", alive = true, isIndoors = true, roomName = "pharmacy", hasLight = false }
        local aiB = { id = "ai2", alive = true, isIndoors = true, roomName = "pharmacy", hasLight = false }
        local aiGroup = { teamKey = "faction:road_crew", members = { aiA, aiB } }

        local origFind = Beats.FindCalmGroupsNearPlayer
        local origEmit = Beats.Emit
        local origEmitGroups = Beats.EmitForNearbyGroups
        local emitted = {}
        Beats.FindCalmGroupsNearPlayer = function() return { aiGroup } end
        Beats.Emit = function(ev, payload)
            emitted[#emitted + 1] = { ev = ev, payload = payload }
            return true, "ok"
        end
        Beats.EmitForNearbyGroups = function(ev, payload)
            emitted[#emitted + 1] = { ev = ev, payload = payload }
            return true, "ok", 1
        end

        Beats.ResetRuntime()
        -- At night in unpowered pharmacy: triggers room_pharmacy + dark_indoors + dusk_warning
        Beats.CheckStateWatchers(100000)
        Beats.CheckStateWatchers(120000) -- dwell 20s arms darkness_lit & night_survived

        -- Turn on light + advance to dawn (hour = 6)
        aiA.hasLight = true
        aiB.hasLight = true
        sim.hour = 6
        local BC = PNC.ConvoEngine.BeatContext
        BC.GetWorldWeather(130000, true)
        Beats.CheckStateWatchers(130000)

        local saw = {}
        for _, e in ipairs(emitted) do
            local p = e.payload or {}
            if p.rolePrefix then saw[p.rolePrefix] = true end
        end
        T.equal(saw.room_pharmacy, true, "room_pharmacy onset fired")
        T.equal(saw.dark_indoors, true, "dark_indoors onset fired")
        T.equal(saw.light_restored, true, "light_restored remediation fired")
        T.equal(saw.dawn_survived, true, "dawn_survived remediation fired")

        -- 3. Verify bounded 5-entry Group Chronicle in ConversationDirector
        for i = 1, 7 do
            Dir.RecordStoryMoment("faction:road_crew", {
                kind = "milestone_" .. tostring(i),
                topic = "road_morale",
                salience = 65,
            }, 200000 + i * 1000)
        end
        local chron = Dir.GetChronicle("faction:road_crew")
        T.equal(#chron, 5, "Group Chronicle bounded to 5 entries")
        T.equal(chron[1].kind, "milestone_7", "newest chronicle entry is first")

        -- 4. Verify event-driven Vehicle Banter (low fuel, enter, exit, cooldowns)
        emitted = {}
        local lowFuelChar = {
            getVehicle = function() return { getRemainingFuelPercentage = function() return 10 end } end,
        }
        local fullFuelChar = {
            getVehicle = function() return { getRemainingFuelPercentage = function() return 80 end } end,
        }
        T.equal(Beats.OnVehicleEntered(lowFuelChar, 300000), true, "low fuel warning emits on enter")
        T.equal(emitted[#emitted].payload.kind, "vehicle_low_fuel", "kind is vehicle_low_fuel")
        T.equal(Beats.OnVehicleEntered(fullFuelChar, 301000), true, "normal enter emits when enter cooldown ready")
        T.equal(emitted[#emitted].payload.kind, "vehicle_enter", "kind is vehicle_enter")
        T.equal(Beats.OnVehicleEntered(fullFuelChar, 302000), false, "enter cooldown suppresses spam")
        T.equal(Beats.OnVehicleExited(fullFuelChar, 303000), true, "vehicle exit emits")
        T.equal(emitted[#emitted].payload.kind, "vehicle_exit", "kind is vehicle_exit")

        -- 5. Verify unified TerritoryPerception + own_base arrival + hostile_base escape remediation
        local Perception = require "PNC/Core/Perception/PNC_Perception/TerritoryPerception"
        PNC.Communities = {
            List = function()
                return {
                    { id = "comm_gang_1", name = "Iron Skulls", factionID = "fac_gang", status = "active", homeX = 500, homeY = 500, homeRadius = 30 },
                }
            end,
        }
        PNC.Factions = {
            Registry = {
                byID = {
                    fac_gang = { id = "fac_gang", name = "Iron Skulls", isHostile = true },
                    fac_ours = { id = "fac_ours", name = "Rosewood Crew" },
                },
            },
            AreHostile = function(a, b) return (a == "fac_ours" and b == "fac_gang") end,
        }
        PNC.SettlementRepository = {
            State = {
                bases = {
                    base_home = { id = "base_home", name = "Rosewood HQ", factionId = "fac_ours", centerX = 100, centerY = 100, radius = 25 },
                },
            },
        }

        local homeRes = Perception.ResolveTerritoryAt(105, 105, 0, "fac_ours")
        T.truthy(homeRes ~= nil and homeRes.relation == "own_base", "SettlementRepository base detected as own_base")
        local gangRes = Perception.ResolveTerritoryAt(505, 505, 0, "fac_ours")
        T.truthy(gangRes ~= nil and gangRes.relation == "hostile_base", "Hostile gang community detected as hostile_base")

        emitted = {}
        aiA.factionId = "fac_ours"
        aiA.x, aiA.y = 505, 505
        aiB.x, aiB.y = 506, 505
        Beats.ResetRuntime()
        Beats.CheckStateWatchers(500000) -- enters hostile gang turf -> hostile_base onset
        Beats.CheckStateWatchers(512000) -- dwell 12s arms territory.hostile_escaped
        aiA.x, aiA.y = 105, 105          -- returns safely to own_base!
        aiB.x, aiB.y = 106, 105
        Beats.CheckStateWatchers(520000) -- emits left_hostile_base remediation

        local sawHostileOnset, sawLeftHostile = false, false
        for _, e in ipairs(emitted) do
            local p = e.payload or {}
            if p.rolePrefix == "hostile_base" and p.phase == "onset" then sawHostileOnset = true end
            if p.rolePrefix == "left_hostile_base" and p.phase == "remediated" then sawLeftHostile = true end
        end
        T.equal(sawHostileOnset, true, "crossing into hostile gang radius fires hostile_base beat")
        T.equal(sawLeftHostile, true, "leaving hostile gang radius fires left_hostile_base remediation beat")

        Beats.FindCalmGroupsNearPlayer = origFind
        Beats.Emit = origEmit
        Beats.EmitForNearbyGroups = origEmitGroups
        print("pnc_immersion_rooms_vehicles_chronicle_smoke: ok")
    end)

    T.test("mobile_settlement_admission", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local at = 10
        local registry = {}
        local communities = {}
        local factions = {}
        local clearCalls = 0

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return at end }
        end

        PNC = {
            Core = {
                DeepCopy = copy,
                IsAuthority = function() return true end,
            },
            FactionConstants = {
                ID_MAX_LENGTH = 192,
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_SETTLEMENT_VISIT = "settlement_visit",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
                MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL = "general",
                MOBILE_SETTLEMENT_VISIT_INTENT_COMMERCIAL = "commercial",
                MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH = 96,
            },
            DirectorConfig = {
                MOBILE_SETTLEMENT_VISIT_HOURS = 12,
                MOBILE_SETTLEMENT_AI_JOIN_CHANCE = 1,
            },
            Sandbox = {},
            Registry = {
                Get = function(id) return registry[tostring(id)] end,
            },
            HoomansWorldView = { Registry = { encounters = {} } },
        }
        PNC.FactionConstants.VALID_MOBILE_TRAVEL_PURPOSES = {
            settlement_admission = true,
            settlement_visit = true,
            hostile_contact = true,
        }
        local sandboxChance = 100
        PNC.Sandbox.MobileSettlementAIJoinChance = function()
            return sandboxChance
        end

        local playerFaction = {
            id = "faction_player",
            status = "active",
            playerMemberKeys = { player_one = true },
        }
        local settlement = {
            id = "community_player",
            factionID = "faction_player",
            status = "active",
            capacity = { population = 8 },
            currentPopulation = 1,
            memberIDs = {},
        }
        communities[settlement.id] = settlement
        local aiSettlement = {
            id = "community_ai",
            factionID = "faction_ai_owner",
            status = "active",
            capacity = { population = 8 },
            currentPopulation = 1,
            memberIDs = {},
        }
        communities[aiSettlement.id] = aiSettlement

        factions.faction_mobile = {
            id = "faction_mobile",
            status = "active",
            archetypeID = "refugee",
            mobile = {
                active = true,
                visit = nil,
            },
            memberIDs = { npc_one = true, npc_two = true },
        }
        factions.faction_looter = {
            id = "faction_looter",
            status = "active",
            archetypeID = "looter",
            mobile = { active = true },
            memberIDs = { npc_looter = true },
        }
        factions.faction_ai_mobile = {
            id = "faction_ai_mobile",
            status = "active",
            archetypeID = "settler",
            mobile = { active = true },
            memberIDs = { npc_ai = true },
        }
        factions.faction_commercial = {
            id = "faction_commercial",
            status = "active",
            archetypeID = "trader",
            mobile = { active = true },
            memberIDs = { npc_commercial = true },
        }
        factions.faction_ai_owner = {
            id = "faction_ai_owner",
            status = "active",
            archetypeID = "settler",
            memberIDs = {},
        }
        factions.faction_player = playerFaction

        registry.npc_one = {
            id = "npc_one", alive = true,
            affiliation = { factionID = "faction_mobile", role = "civilian",
                rank = "member", membershipStatus = "member" },
            hostility = { attackPlayers = false },
        }
        registry.npc_two = {
            id = "npc_two", alive = true,
            affiliation = { factionID = "faction_mobile", role = "civilian",
                rank = "member", membershipStatus = "member" },
            hostility = { attackPlayers = false },
        }
        registry.npc_looter = {
            id = "npc_looter", alive = true,
            affiliation = { factionID = "faction_looter", role = "raider",
                rank = "member", membershipStatus = "member" },
            hostility = { attackPlayers = true },
        }
        registry.npc_ai = {
            id = "npc_ai", alive = true,
            affiliation = { factionID = "faction_ai_mobile", role = "civilian",
                rank = "member", membershipStatus = "member" },
            hostility = { attackPlayers = false },
        }
        registry.npc_commercial = {
            id = "npc_commercial", alive = true,
            affiliation = { factionID = "faction_commercial", role = "trader",
                rank = "member", membershipStatus = "member" },
            hostility = { attackPlayers = false },
        }

        PNC.Factions = {
            Registry = { byID = factions },
            Get = function(id) return factions[id] end,
            GetMobileGroup = function(id)
                return factions[id] and copy(factions[id].mobile) or nil
            end,
            GetFactionID = function(record)
                return record and record.affiliation and record.affiliation.factionID
            end,
            GetRelation = function(sourceID, targetID)
                local source = factions[sourceID]
                return source and source.relations
                    and source.relations[targetID] or nil
            end,
            GetPlayerFaction = function() return playerFaction end,
            UpdateMobileGroup = function(id, patch)
                local mobile = factions[id].mobile
                for key, value in pairs(patch or {}) do mobile[key] = copy(value) end
                return true, "updated", copy(mobile)
            end,
            SetMobileGroup = function(id, spec)
                factions[id].mobile = copy(spec)
                return true, "updated", copy(spec)
            end,
            ClearMobileGroup = function(id)
                factions[id].mobile = nil
                clearCalls = clearCalls + 1
                return true, "cleared"
            end,
            TransferNPC = function(npcID, destinationID)
                local record = registry[npcID]
                local sourceID = record.affiliation.factionID
                factions[sourceID].memberIDs[npcID] = nil
                factions[destinationID].memberIDs = factions[destinationID].memberIDs or {}
                factions[destinationID].memberIDs[npcID] = true
                record.affiliation.factionID = destinationID
                return true, "transferred"
            end,
        }
        playerFaction.memberIDs = {}
        PNC.Communities = {
            Get = function(id) return communities[id] end,
            AddNPC = function(id, npcID)
                local record = registry[npcID]
                local destination = communities[id]
                if destination.currentPopulation
                    >= destination.capacity.population
                then
                    return false, "population_capacity_reached"
                end
                record.affiliation.communityID = id
                destination.memberIDs[npcID] = true
                destination.currentPopulation = destination.currentPopulation + 1
                return true, "added"
            end,
        }

        T.load(SERVER .. "Director/PNC_MobileSettlementVisitService.lua")
        local Service = PNC.MobileSettlementVisitService
        local target = {
            kind = "player_colony",
            factionID = "faction_player",
            communityID = "community_player",
            locationID = "aloc_player",
        }

        local eligible, reason = Service.IsAdmissionEligible(
            factions.faction_mobile,
            target,
            at
        )
        T.truthy(eligible, reason)
        factions.faction_mobile.relations = {
            faction_player = { state = "hostile" },
        }
        T.falsy(Service.IsAdmissionEligible(
            factions.faction_mobile,
            target,
            at
        ), "forward hostile relation blocks admission")
        factions.faction_mobile.relations = nil
        factions.faction_player.relations = {
            faction_mobile = { state = "hostile" },
        }
        T.falsy(Service.IsAdmissionEligible(
            factions.faction_mobile,
            target,
            at
        ), "reverse hostile relation blocks admission")
        factions.faction_player.relations = nil
        T.falsy(Service.IsAdmissionEligible(factions.faction_looter, target, at),
            "looters never qualify for admission")

        local aiTarget = {
            kind = "ai_settlement",
            factionID = "faction_ai_owner",
            communityID = "community_ai",
            locationID = "aloc_ai",
        }
        local aiEligible, aiEligibleReason = Service.IsAdmissionEligible(
            factions.faction_ai_mobile,
            aiTarget,
            at
        )
        T.truthy(aiEligible, aiEligibleReason)
        local aiStarted, aiReason, aiJoined = Service.OnSettlementArrival(
            factions.faction_ai_mobile,
            aiTarget,
            {
                kind = "settlement",
                purpose = "settlement_admission",
                revision = 1,
            },
            at,
            nil,
            {}
        )
        T.truthy(aiStarted, aiReason)
        T.equal(aiJoined, 1, "AI admission roll admits the eligible member")
        T.equal(registry.npc_ai.affiliation.factionID, "faction_ai_owner",
            "AI settlement admission transfers into the destination faction")
        T.equal(registry.npc_ai.affiliation.communityID, "community_ai",
            "AI settlement admission adds the NPC to the community")
        T.falsy(factions.faction_ai_mobile.mobile,
            "an emptied AI mobile group is cleared after admission")

        local commercialStarted, commercialReason = Service.OnSettlementArrival(
            factions.faction_commercial,
            target,
            {
                kind = "settlement",
                purpose = "settlement_visit",
                intent = "commercial",
                revision = 9,
            },
            at,
            nil,
            {}
        )
        T.truthy(commercialStarted, commercialReason)
        T.equal(commercialReason, "settlement_visit_started",
            "generic temporary settlement visit starts")
        T.equal(registry.npc_commercial.affiliation.factionID,
            "faction_commercial",
            "temporary settlement visit never transfers faction membership")
        T.truthy(factions.faction_commercial.mobile.visit,
            "temporary settlement visit persists bounded state")
        T.equal(factions.faction_commercial.mobile.visit.kind, "settlement_visit",
            "temporary visit is distinct from admission")
        T.equal(factions.faction_commercial.mobile.visit.intent, "commercial",
            "temporary visit preserves its extensible intent")
        T.equal(#factions.faction_commercial.mobile.settlementHistory, 1,
            "accepted settlement visit records bounded recent history")
        T.equal(factions.faction_commercial.mobile.settlementHistory[1].communityID,
            "community_player",
            "recent history uses the canonical community identity")
        T.truthy(
            factions.faction_commercial.mobile.settlementHistory[1].cooldownUntil
                > at,
            "recent history carries a bounded revisit cooldown")
        local commercialPresentation = Service.GetNPCVisit(
            "npc_commercial", {}, at)
        T.truthy(commercialPresentation,
            "temporary visit has the normal public/social presentation")
        T.equal(commercialPresentation.kind, "settlement_visit",
            "presentation keeps non-admission visit kind")
        T.equal(commercialPresentation.intent, "commercial",
            "presentation keeps visit intent")
        local commercialAdmission, commercialAdmissionReason = Service.AdmitPlayer(
            {}, "npc_commercial", commercialPresentation.visitID, at)
        T.falsy(commercialAdmission, commercialAdmissionReason)
        T.equal(commercialAdmissionReason, "settlement_admission_required",
            "temporary visit cannot be consumed by the admission action")
        local duplicateCommercial, duplicateCommercialReason =
            Service.OnSettlementArrival(
                factions.faction_commercial,
                target,
                {
                    kind = "settlement",
                    purpose = "settlement_visit",
                    intent = "commercial",
                    revision = 9,
                },
                at,
                nil,
                {}
            )
        T.truthy(duplicateCommercial, duplicateCommercialReason)
        T.equal(duplicateCommercialReason, "duplicate_settlement_visit",
            "same temporary arrival revision is idempotent")
        T.truthy(Service.ExpireFaction(factions.faction_commercial, 23),
            "temporary visit uses the shared bounded expiry path")
        T.falsy(factions.faction_commercial.mobile.visit,
            "expired temporary visit is cleared")

        sandboxChance = 0
        local sandboxBlocked, sandboxBlockedReason = Service.OnSettlementArrival(
            factions.faction_mobile,
            aiTarget,
            {
                kind = "settlement",
                purpose = "settlement_admission",
                revision = 2,
            },
            at,
            nil,
            {}
        )
        T.falsy(sandboxBlocked, sandboxBlockedReason)
        T.equal(registry.npc_one.affiliation.factionID, "faction_mobile",
            "sandbox join chance can disable AI admission")
        sandboxChance = 100

        PNC.HoomansWorldView.Registry.encounters[1] = {
            id = "report_1",
            outcome = "QUEUED",
        }

        local arrivalNotifications = {}
        local arrivalListener = function(details)
            arrivalNotifications[#arrivalNotifications + 1] = details
        end
        T.truthy(Service.RegisterArrivalListener(arrivalListener),
            "settlement arrival observer registers")
        local cleanFailureCalls = 0
        local continuationCalls = 0
        local cleanFailureListener = function()
            cleanFailureCalls = cleanFailureCalls + 1
            return false, "test_listener_declined"
        end
        local continuationListener = function()
            continuationCalls = continuationCalls + 1
            return true
        end
        T.truthy(Service.RegisterArrivalListener(cleanFailureListener),
            "clean-failure observer registers")
        T.truthy(Service.RegisterArrivalListener(continuationListener),
            "observer after clean failure registers")

        local noVisit, noVisitReason = Service.OnSettlementArrival(
            factions.faction_mobile,
            target,
            {
                kind = "settlement",
                purpose = "settlement_admission",
                destination = target,
                revision = 1,
            },
            at,
            { memberIds = { "npc_one", "npc_two" } },
            { { id = "report_1", outcome = "QUEUED" } }
        )
        T.falsy(noVisit, "encounter arrival does not create an admission visit")
        T.equal(noVisitReason, "encounter_pending", "encounters keep priority")
        T.truthy(factions.faction_mobile.mobile.pendingSettlementArrival,
            "encounter-backed arrival is persisted for a later retry")
        T.truthy(factions.faction_mobile.mobile.pendingSettlementArrival.reportIDs.report_1,
            "pending arrival remembers the encounter report")
        PNC.AbstractGroups = {
            FindByFactionID = function(id)
                if id == "faction_mobile" then
                    return {
                        location = { id = "aloc_player" },
                        memberIds = { "npc_one", "npc_two" },
                    }
                end
                return nil
            end,
        }
        T.equal(Service.PumpPendingArrivals(at, 4), 0,
            "queued encounters hold the admission retry")
        PNC.HoomansWorldView.Registry.encounters[1].outcome = "IGNORE"
        T.equal(Service.PumpPendingArrivals(at, 4), 1,
            "resolved non-hostile encounters release the admission retry")
        T.truthy(factions.faction_mobile.mobile.visit,
            "resolved arrival creates the bounded player visit")
        T.equal(#arrivalNotifications, 1,
            "accepted Hoomans arrival emits one observer notification")
        T.equal(arrivalNotifications[1].community.id, "community_player",
            "arrival notification carries the canonical community")
        T.equal(arrivalNotifications[1].faction.id, "faction_mobile",
            "arrival notification carries the source faction")
        T.equal(arrivalNotifications[1].travel.revision, 1,
            "arrival notification carries the travel revision")
        T.equal(cleanFailureCalls, 1,
            "clean-failure observer is called once")
        T.equal(continuationCalls, 1,
            "a clean-failure observer does not stop later observers")
        local diagnostics = Service.GetArrivalListenerDiagnostics(8)
        local foundDiagnostic = false
        for _, diagnostic in ipairs(diagnostics) do
            if diagnostic.reason == "test_listener_declined"
                and diagnostic.kind == "rejected"
            then
                foundDiagnostic = true
            end
        end
        T.truthy(foundDiagnostic,
            "clean listener false/reason is visible in bounded diagnostics")
        T.truthy(Service.UnregisterArrivalListener(arrivalListener),
            "settlement arrival observer unregisters")
        T.truthy(Service.UnregisterArrivalListener(cleanFailureListener),
            "clean-failure observer unregisters")
        T.truthy(Service.UnregisterArrivalListener(continuationListener),
            "later observer unregisters")

        T.equal(factions.faction_mobile.mobile.visit.expiresAt, 22,
            "visit has a bounded expiry")

        local presentation = Service.GetNPCVisit("npc_one", {}, at)
        T.truthy(presentation, "pending member exposes player-safe visit data")
        T.equal(presentation.kind, "settlement_admission", "visit kind")

        PNC.AbstractGroups = {
            FindByFactionID = function(id)
                if id == "faction_mobile" then
                    return { location = { id = "aloc_elsewhere" } }
                end
                return nil
            end,
        }
        local moved, movedReason = Service.AdmitPlayer(
            {}, "npc_one", presentation.visitID, at
        )
        T.falsy(moved, "a visit cannot be used after the group changes location")
        T.equal(movedReason, "settlement_visit_location_changed",
            "location mismatch is reported")
        PNC.AbstractGroups.FindByFactionID = function(id)
            if id == "faction_mobile" then
                return { location = { id = "aloc_player" } }
            end
            return nil
        end

        settlement.currentPopulation = settlement.capacity.population
        local fullAdmission, fullAdmissionReason = Service.AdmitPlayer(
            {}, "npc_one", presentation.visitID, at
        )
        T.falsy(fullAdmission, fullAdmissionReason)
        T.equal(fullAdmissionReason, "population_capacity_reached",
            "player colony capacity blocks admission")
        T.equal(registry.npc_one.affiliation.factionID, "faction_mobile",
            "capacity rejection rolls back the faction transfer")
        settlement.currentPopulation = 1

        local admitted, admissionReason = Service.AdmitPlayer(
            {}, "npc_one", presentation.visitID, at
        )
        T.truthy(admitted, admissionReason)
        T.equal(registry.npc_one.affiliation.factionID, "faction_player",
            "admission transfers the NPC into the settlement faction")
        T.equal(registry.npc_one.affiliation.communityID, "community_player",
            "admission adds the NPC to the settlement community")
        T.falsy(Service.GetNPCVisit("npc_one", {}, at),
            "admitted member no longer offers the same visit")
        T.truthy(Service.GetNPCVisit("npc_two", {}, at),
            "remaining member keeps the one-by-one opportunity")

        at = 23
        T.truthy(Service.ExpireVisits(at, 4) >= 1,
            "expired visits are cleared by the bounded pump")
        T.falsy(factions.faction_mobile.mobile.visit,
            "expired visit is removed from persistent mobile state")

        T.equal(clearCalls, 1,
            "only the emptied AI group is cleared while player members remain pending")
    end)

    T.test("perception_debug_camp_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "client" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsClientCode = function() return true end },
            Core = { Now = function() return 123 end },
        }
        PNC = { PerceptionDebug = {} }

        local Diagnostics = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_CampDiagnostics.lua")

        local runtimeHint = {
            source = "client_loaded_rooms",
            scope = "room",
            label = "bedroom",
            siteID = "room:1",
            x = 1,
            y = 2,
            z = 0,
            runtimeObject = function() end,
        }

        Diagnostics.RecordClient("PENDING", "network_queued", {
            commandID = "camp",
            npcID = "npc:1",
            scope = "here",
            requestID = "request:1",
        }, runtimeHint)
        Diagnostics.RecordServer({
            commandID = "camp",
            id = "npc:1",
            scope = "here",
            requestID = "request:1",
            accepted = false,
            reason = "camp_room_hint_stale",
            siteScope = "room",
            siteID = "room:1",
            siteLabel = "bedroom",
            details = {
                version = 1,
                route = "group_command",
                campID = "camp:1",
                placementMode = "root_only",
                placementState = "moving",
                activeNPCID = "npc:1",
                acceptedCount = 1,
                targetCount = 2,
                site = { scope = "room", label = "bedroom" },
                targets = {
                    { npcID = "npc:1", state = "moving",
                        reason = "camp_started", runtimeObject = function() end },
                },
                runtimeObject = function() end,
            },
        })

        local snapshot = Diagnostics.Get()
        T.equal(snapshot.client.status, "PENDING",
            "client camp transport state is retained")
        T.equal(snapshot.client.reason, "network_queued",
            "client camp transport reason is retained")
        T.equal(snapshot.server.status, "REJECTED",
            "authoritative camp rejection is retained")
        T.equal(snapshot.server.reason, "camp_room_hint_stale",
            "authoritative camp rejection reason is retained")
        T.equal(snapshot.last.stage, "server",
            "the latest camp result is the authoritative result")
        T.equal(snapshot.client.hint.runtimeObject, nil,
            "camp diagnostics copy only primitive hint data")
        T.equal(snapshot.server.hint.source, "server_authoritative_site",
            "server camp metadata becomes an inspectable primitive hint")
        T.equal(snapshot.server.hint.label, "bedroom",
            "server camp metadata preserves the authoritative zone label")
        T.equal(snapshot.server.details.route, "group_command",
            "authoritative camp route is retained")
        T.equal(snapshot.server.details.placementState, "moving",
            "authoritative placement state is retained")
        T.equal(snapshot.server.details.targets[1].runtimeObject, nil,
            "camp target diagnostics copy only bounded primitive data")

        local Model = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_Model.lua")
        local rows = Model.CampPreviewRows({
            campPreview = {
                policy = "room then campfire",
                status = "SAFE",
                source = "client_loaded_rooms",
                scope = "room",
                label = "bedroom",
                roomType = "bedroom",
                siteID = "room:1",
            },
            diagnostics = { campCommand = snapshot },
        })
        local rowText = {}
        for index = 1, #rows do
            rowText[#rowText + 1] = tostring(rows[index].label or "")
                .. "=" .. tostring(rows[index].value or "")
        end
        rowText = table.concat(rowText, "\n")
        T.contains(rowText, "REJECTED",
            "camp preview rows expose the server result to the debug hub")
        T.contains(rowText, "bedroom",
            "camp preview rows expose the resolved room label")

        local scanCalls = 0
        PNC.Perception = {
            WorldObjects = {
                DEFAULT_RADIUS = 32,
                MAX_OBJECTS = 256,
                ClearSnapshotCache = function() scanCalls = scanCalls + 1 end,
                GetSnapshot = function()
                    return {
                        status = "READY",
                        objects = {},
                        zones = {},
                        campPreview = {
                            status = "SAFE",
                            scope = "room",
                            label = "bedroom",
                        },
                    }
                end,
            },
        }
        local Provider = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_CoreProvider.lua")
        local refreshed = Provider.RefreshSnapshot()
        T.equal(scanCalls, 1,
            "the Core provider refreshes the local observer only explicitly")
        T.equal(refreshed.diagnostics.campCommand.server.reason,
            "camp_room_hint_stale",
            "the Core provider attaches event diagnostics to the frozen snapshot")

        Diagnostics.Clear()
        local cleared = Diagnostics.Get()
        T.equal(cleared.client, nil, "clearing diagnostics removes client state")
        T.equal(cleared.server, nil, "clearing diagnostics removes server state")
        T.equal(cleared.last, nil, "clearing diagnostics removes the latest state")
    end)

    T.test("player_settlement_map_layer", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "Layers/PNC_MapLayer_PlayerSettlement.lua"

        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end

        local registered
        local requests = 0
        local lineCalls = {}
        local popupLines = {}
        local label
        local markerBlocksSettlement = false
        local basesVisible = true
        local emblemDraw

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        ] = function()
            return {
                FindMarkerAt = function()
                    return markerBlocksSettlement and { id = "npc" } or nil
                end,
            }
        end

        ISWorldMap = {}
        UIFont = { Small = "small" }
        getText = function(key)
            local values = {
                UI_PNC_MapPlayerSettlement_Label = "Home Base",
                UI_PNC_MapPlayerSettlement_Status = "YOUR SETTLEMENT",
                UI_PNC_MapPlayerSettlement_HQ = "HQ LEVEL",
                UI_PNC_MapPlayerSettlement_Coverage = "COVERAGE",
                UI_PNC_MapPlayerSettlement_Population = "POPULATION",
                UI_PNC_MapPlayerSettlement_Facilities = "FACILITIES",
                UI_PNC_MapPlayerSettlement_Stockpile = "STOCKPILE NODES",
                UI_PNC_MapPlayerSettlement_Coordinates = "COORDINATES",
                UI_PNC_MapPlayerSettlement_Faction = "FACTION",
                UI_PNC_MapPlayerSettlement_Unknown = "Unknown",
            }
            return values[key] or key
        end
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, value) return #tostring(value) * 6 end,
                getFontHeight = function() return 14 end,
            }
        end

        PNC = {
            Core = { Now = function() return 1000 end },
            MapDisplay = {
                AreBasesVisible = function() return basesVisible end,
            },
            MapLayers = {
                Register = function(id, definition)
                    registered = { id = id, definition = definition }
                    return true
                end,
            },
            FactionEmblemRenderer = {
                Draw = function(target, emblem, x, y, size)
                    emblemDraw = { target = target, emblem = emblem, size = size }
                end,
            },
            ColonyManagementClient = {
                RequestSnapshot = function()
                    requests = requests + 1
                    return true
                end,
            },
            Network = { ClientState = { colonyManagement = nil } },
        }

        T.load(FILE)

        T.equal(registered.id, "pnc_player_settlement",
            "player settlement layer registered")
        T.equal(registered.definition.order, 95,
            "player settlement renders before NPC travel dots")
        T.truthy(registered.definition.isVisible(),
            "player settlement is visible without debug authorization")

        local map = {
            width = 800,
            height = 600,
            mapAPI = {
                worldToUIX = function(_, x) return x end,
                worldToUIY = function(_, _, y) return y end,
                uiToWorldX = function(_, x) return x end,
                uiToWorldY = function(_, _, y) return y end,
            },
            javaObject = {
                DrawLine = function(_, _, x1, y1, x2, y2)
                    lineCalls[#lineCalls + 1] = {
                        x1 = x1, y1 = y1, x2 = x2, y2 = y2,
                    }
                end,
            },
            getMouseX = function() return 101 end,
            getMouseY = function() return 201 end,
            drawRect = function() end,
            drawRectBorder = function() end,
            drawTextCentre = function(_, value) label = value end,
            drawText = function(_, value) popupLines[#popupLines + 1] = value end,
        }

        registered.definition.render(map)
        T.equal(requests, 1, "map requested the settlement snapshot")
        T.equal(#lineCalls, 0, "missing settlement did not render a border")

        local settlement = {
            id = "base_one",
            hqLevel = 2,
            territory = { claimedArea = 9, territoryCapacity = 16 },
            facilities = { { id = "farm" } },
            stockpileNodes = { { id = "node" } },
            geometry = {
                tileCount = 9,
                bounds = { minX = 100, minY = 200, maxX = 102, maxY = 202 },
                region = { levels = { [0] = { rows = {
                    [200] = { 100, 102 },
                    [201] = { 100, 102 },
                    [202] = { 100, 102 },
                } } } },
            },
        }
        PNC.Network.ClientState.colonyManagement = {
            colony = { name = "Hearthwatch", currentPopulation = 3 },
            faction = { name = "Hearthwatchers", emblem = { layers = {} } },
            people = { {}, {}, {} },
            settlement = settlement,
        }
        lineCalls, popupLines, label = {}, {}, nil
        registered.definition.render(map)
        T.equal(#lineCalls, 4, "settlement border rendered")
        T.equal(lineCalls[1].x2, 103,
            "border uses the outside edge of the inclusive max tile")
        T.equal(lineCalls[2].y2, 203,
            "border height follows the settlement bounds")
        T.equal(label, "Hearthwatch", "settlement label rendered")
        T.equal(popupLines[1], "Hearthwatch", "hover title rendered")
        T.contains(table.concat(popupLines, "|"), "YOUR SETTLEMENT",
            "hover identifies the player settlement")
        T.contains(table.concat(popupLines, "|"), "COVERAGE: 9 / 16",
            "hover reports settlement coverage")
        T.contains(table.concat(popupLines, "|"), "COORDINATES: 100, 200 - 102, 202",
            "hover reports settlement coordinates")
        T.truthy(emblemDraw and emblemDraw.target == map,
            "hover renders the faction emblem")
        T.truthy(PNC.PlayerSettlementMapLayer.FindAt(map, 101, 201),
            "settlement hit testing uses the canonical region")
        T.falsy(PNC.PlayerSettlementMapLayer.FindAt(map, 105, 201),
            "outside settlement point did not hit")

        settlement.geometry.bounds.maxX = 104
        settlement.geometry.bounds.maxY = 204
        settlement.geometry.region.levels[0].rows[203] = { 100, 104 }
        settlement.geometry.region.levels[0].rows[204] = { 100, 104 }
        lineCalls = {}
        registered.definition.render(map)
        T.equal(lineCalls[1].x2, 105,
            "expanded settlement border grew with the new max X")
        T.equal(lineCalls[2].y2, 205,
            "expanded settlement border grew with the new max Y")

        markerBlocksSettlement = true
        popupLines = {}
        registered.definition.render(map)
        T.equal(#popupLines, 0,
            "NPC travel marker retains hover priority over the settlement")

        basesVisible = false
        lineCalls = {}
        registered.definition.render(map)
        T.equal(#lineCalls, 0, "BASES toggle hides the player settlement layer")
    end)

    T.test("posture_seating", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local now = 10000
        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (x2 or 0) - (x1 or 0)
                    local dy = (y2 or 0) - (y1 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = {
                PRESENCE_LIVE = "live",
            },
        }

        local function makeDir(name)
            local d = { _name = name }
            function d:RotRight() return makeDir(name .. "_ROT_R") end
            function d:RotLeft() return makeDir(name .. "_ROT_L") end
            return d
        end

        IsoDirections = {
            N = makeDir("N"),
            S = makeDir("S"),
            E = makeDir("E"),
            W = makeDir("W"),
            fromString = function(s) return IsoDirections[s] end,
        }

        -- 1. Load LiveBodyControl State_Presentation + State_Posture
        PNC.LiveBodyControl = { Internal = {} }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Presentation.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Posture.lua")

        local LBC = PNC.LiveBodyControl

        -- Standing actor allows standing idle and body rotation
        local standingRecord = {
            id = "npc_1",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "roam" },
            runtime = {},
        }
        local standingBody = {
            getX = function() return 10.5 end,
            getY = function() return 20.5 end,
            isSittingOnFurniture = function() return false end,
            isSitOnGround = function() return false end,
            getVariableBoolean = function() return false end,
        }
        T.equal(LBC.GetPosture(standingRecord, standingBody), "STANDING",
            "idle standing actor resolves to STANDING posture")
        T.falsy(LBC.IsBodyRotationLocked(standingRecord, standingBody),
            "standing actor allows body rotation")
        T.truthy(LBC.AllowsStandingIdle(standingRecord, standingBody),
            "standing actor allows standing idle scenes")

        -- Furniture-seated roaming actor locks body rotation and blocks standing idle
        local seatedRecord = {
            id = "npc_2",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "roam" },
            runtime = {
                roamingSeat = {
                    seating = true,
                    seatEntered = true,
                    phase = "SEATED",
                    seatDirection = "E",
                    seatSide = "Left",
                },
            },
        }
        T.equal(LBC.GetPosture(seatedRecord, standingBody), "SEATED_FURNITURE",
            "roaming furniture seat resolves to SEATED_FURNITURE posture")
        T.truthy(LBC.IsBodyRotationLocked(seatedRecord, standingBody),
            "furniture-seated actor locks body rotation")
        T.falsy(LBC.AllowsStandingIdle(seatedRecord, standingBody),
            "furniture-seated roaming actor blocks standing idle injection")

        -- Extensible custom posture provider (e.g. future wall leaning)
        LBC.RegisterPostureProvider("test_lean", function(rec)
            if rec and rec.runtime and rec.runtime.leaning then
                return LBC.POSTURE_LEANING
            end
            return nil
        end)
        local leanRecord = {
            id = "npc_3",
            alive = true,
            presenceState = "live",
            orderSpec = { kind = "roam" },
            runtime = { leaning = true },
        }
        T.equal(LBC.GetPosture(leanRecord, standingBody), "LEANING",
            "custom posture provider resolves LEANING posture")
        T.truthy(LBC.IsBodyRotationLocked(leanRecord, standingBody),
            "leaning posture locks body rotation")
        T.falsy(LBC.AllowsStandingIdle(leanRecord, standingBody),
            "leaning posture blocks standing idle injection")
        LBC.UnregisterPostureProvider("test_lean")

        -- 2. Verify SecondaryChannel.ApplyGaze respects body rotation lock
        local facedCount = 0
        local gazeBody = {
            getX = function() return 10.0 end,
            getY = function() return 20.0 end,
            faceLocationF = function() facedCount = facedCount + 1 end,
        }
        local Secondary = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_SecondaryChannel.lua")
        Secondary.RequestGaze(seatedRecord, 15.0, 20.0, 5000, now)
        local gazeOk, gazeReason = Secondary.ApplyGaze(seatedRecord, gazeBody, now)
        T.falsy(gazeOk, "gaze refuses to rotate furniture-seated body")
        T.equal(gazeReason, "BODY_ROTATION_LOCKED",
            "gaze reports BODY_ROTATION_LOCKED while seated")
        T.equal(facedCount, 0, "faceLocationF is not called on seated body")

        Secondary.RequestGaze(standingRecord, 15.0, 20.0, 5000, now)
        local standGazeOk = Secondary.ApplyGaze(standingRecord, gazeBody, now)
        T.truthy(standGazeOk, "gaze still rotates standing body")
        T.equal(facedCount, 1, "faceLocationF is called on standing body")

        -- 3. Verify AnimationScenes.TryIdle blocks roamingSeat even when no scene active
        PNC.AnimationScenes = {
            Internal = {
                NextRandom = function() return 0 end,
                ChoosePoolScene = function() return "idle.ambient" end,
            },
            Pools = { idle = { "idle.ambient" } },
            Request = function()
                error("TryIdle must not request idle scene for seated roaming NPC")
            end,
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes/PNC_AnimationScenes_Idle.lua")
        seatedRecord.runtime.nextIdleAnimationSceneAt = 0
        local idleTriggered = PNC.AnimationScenes.TryIdle(seatedRecord, standingBody, now)
        T.falsy(idleTriggered, "TryIdle refuses to override seated roaming NPC")

        -- 4. Verify ApplySeatFacing does NOT apply 90-degree sideways rotation on Left/Right
        PNC.FacilityJobsBehaviorInternal = {
            SEAT_STOP_DISTANCE = 0.10,
            SEAT_ARRIVAL_TOLERANCE = 0.14,
            IsFloorSeating = function() return false end,
            AuditSeat = function() end,
            ClearFurnitureOccupancy = function() end,
            MaintainFloorSeatPresentation = function() end,
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Seating.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Seats.lua")

        local appliedFacing = nil
        local seatBody = {
            setForwardIsoDirection = function(_, dir) appliedFacing = dir end,
            setSittingOnFurniture = function() end,
            setVariable = function() end,
            setIsResting = function() end,
        }
        PNC.FacilityJobsBehaviorInternal.ApplySeatFacing(seatBody, IsoDirections.N, "Left")
        T.equal(appliedFacing, IsoDirections.N,
            "Left approach faces chair direction N directly (not rotated 90 degrees)")
        PNC.FacilityJobsBehaviorInternal.ApplySeatFacing(seatBody, IsoDirections.W, "Right")
        T.equal(appliedFacing, IsoDirections.W,
            "Right approach faces chair direction W directly (not rotated 90 degrees)")

        appliedFacing = nil
        local maintained = PNC.FacilityJobsBehaviorInternal.MaintainFurnitureSeat(
            seatedRecord, seatBody, seatedRecord.runtime.roamingSeat, nil)
        T.truthy(maintained, "MaintainFurnitureSeat succeeds while seated")
        T.equal(appliedFacing, IsoDirections.E,
            "MaintainFurnitureSeat reasserts chair forward direction E")

        -- 5. Verify BuildSeatSpots uses SeatingManager.getTranslation for exact seat anchor
        local squares = {}
        local chairSquare = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function() return true end,
        }
        local approachSq = {
            getX = function() return 11 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function() return true end,
        }
        squares["10:20:0"] = chairSquare
        squares["11:20:0"] = approachSq
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end
        Vector3f = {
            new = function()
                local v = { vx = 0, vy = 0, vz = 0 }
                function v:x() return self.vx end
                function v:y() return self.vy end
                function v:z() return self.vz end
                return v
            end,
        }
        local chairObj = {
            getSquare = function() return chairSquare end,
            getSprite = function()
                return { getName = function() return "furniture_seating_outdoor_01_16" end }
            end,
        }
        SeatingManager = {
            getInstance = function()
                return {
                    getTilePositionCount = function() return 1 end,
                    getAdjacentPosition = function(_, _, _, dir, side, _, _, outPos)
                        if dir == "E" and side == "Front" then
                            outPos.vx, outPos.vy, outPos.vz = 11.15, 20.5, 0
                            return true
                        end
                        return false
                    end,
                    getTranslation = function(_, _, dir, outVec)
                        if dir == "E" then
                            outVec.vx, outVec.vy, outVec.vz = 0.12, -0.05, 0
                            return outVec
                        end
                        return nil
                    end,
                }
            end,
        }
        local testChar = {
            getX = function() return 11.2 end,
            getY = function() return 20.5 end,
            canStandAt = function() return true end,
        }
        local Resources = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_FacilityResources.lua")
        local spots = Resources.BuildSeatSpots(testChar, chairObj)
        T.equal(#spots, 1, "BuildSeatSpots finds the E:Front seat spot")
        T.near(spots[1].x, 11.15, 0.0001, "approach point keeps getAdjacentPosition x")
        T.near(spots[1].seatAnchorX, 10.62, 0.0001,
            "seatAnchorX uses exact SeatingManager.getTranslation offset (10 + 0.5 + 0.12)")
        T.near(spots[1].seatAnchorY, 20.45, 0.0001,
            "seatAnchorY uses exact SeatingManager.getTranslation offset (20 + 0.5 - 0.05)")

        -- 6. Verify TickOwnership still ticks AnimationScenes while roamingSeat lease is active
        local animTicked = 0
        PNC.TaskLeaseService = {
            Get = function(id) return id == "lease_1" and { leaseId = "lease_1" } or nil end,
        }
        PNC.AutonomyExecutors = { RoamingSeat = {} }
        PNC.BehaviorSystem = {
            Internal = {
                TickOwnership = {
                    AnimationScenes = {
                        InterruptForSafety = function() end,
                        Tick = function()
                            animTicked = animTicked + 1
                            return true
                        end,
                    },
                    choreographyOwnsBehavior = function() return false end,
                },
            },
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua")
        local leasedSeatRecord = {
            id = "npc_leased",
            runtime = {
                roamingSeat = { taskLeaseId = "lease_1", seating = true },
                animationScene = { id = "ambient.roam.sitFurniture" },
            },
        }
        local owned = PNC.BehaviorSystem.Internal.TickOwnership.Run(
            leasedSeatRecord, standingBody, now)
        T.truthy(owned, "TickOwnership still retains ownership for leased roamingSeat")
        T.equal(animTicked, 1,
            "TickOwnership ticks AnimationScenes while leased roamingSeat has active scene")
    end)

    T.test("research_location_policy", function()
        -- An away researcher used to stall the server: research orders inherited the
        -- default HOME/HOME location policy, so the scheduler hit its
        -- "worker_left_home" branch on every pass - releasing the claim, marking the
        -- repository dirty, pushing a SendHome command, re-finding a worker and
        -- re-claiming the station, forever. Research is abstract work and must default
        -- to ANYWHERE/REMOTE/STAY.
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        PNC = { WorkService = {} }

        local Definitions = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions_Constants.lua")

        local research = Definitions.LocationPolicy("RESEARCH")
        T.truthy(research ~= nil, "RESEARCH has a default location policy")
        T.equal(research.start, "HOME",
            "research is assigned to a colonist who is at the base")
        T.equal(research.execution, "REMOTE", "research executes remotely")
        T.equal(research.returnHome, "STAY", "research does not force a trip home")

        local readBook = Definitions.LocationPolicy("READ_BOOK")
        T.truthy(readBook ~= nil, "READ_BOOK has a default location policy")
        T.equal(readBook.start, "HOME", "book study is also assigned at the base")
        T.equal(readBook.execution, "REMOTE", "book study also executes remotely")

        T.falsy(Definitions.LocationPolicy("CRAFT") ~= nil,
            "station crafting keeps the home-based default")
        T.falsy(Definitions.LocationPolicy(nil) ~= nil,
            "a missing operation has no default policy")

        -- The scheduler's away-release branch requires StartsAtHome AND NOT
        -- ExecutionIsRemote. REMOTE is what stops it firing for an away researcher.
        T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_WorkLocation.lua")
        local Location = PNC.WorkService.Location
        T.truthy(Location ~= nil, "work-location policy module did not load")
        local order = { operation = "RESEARCH",
            locationPolicy = Definitions.LocationPolicy("RESEARCH") }
        T.truthy(Location.ExecutionIsRemote(order),
            "research order is marked remote-executing")
        T.truthy(Location.StartsAtHome(order),
            "research is still assigned at the base")
        T.falsy(Location.ReturnsHome(order),
            "research order does not send the worker home")

        -- The key regression: an assigned researcher who wanders must KEEP the order
        -- instead of the scheduler releasing and re-claiming it every pass.
        T.truthy(Location.ExecutionIsRemote(order),
            "away researcher keeps the order instead of being released")

        -- An explicit caller policy still wins over the default.
        local explicit = { operation = "CRAFT",
            locationPolicy = { start = "HOME", execution = "HOME",
                returnHome = "HOME" } }
        T.truthy(Location.StartsAtHome(explicit),
            "explicit caller policy is still honoured")
        T.falsy(Location.ExecutionIsRemote(explicit),
            "explicit caller policy is not overridden")

        -- And the queue path applies the default when the caller states none.
        local queueRoot = T.read("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_QueueAndClaims.lua")
        local queueProvider = T.read("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_Queue.lua")
        T.contains(queueRoot .. "\n" .. queueProvider, "Definitions.LocationPolicy",
            "queue does not apply the operation default location policy")
    end)

    T.test("research_model", function()
        -- uses shared kernel T
        local translations = { HQ2 = "Headquarters II", GROUP_HQ = "COLONY UPGRADES",
            GROUP_UTILITIES = "UTILITIES" }
        getText = function(key) return translations[key] or key end
        PNC = {}

        local Model = T.load("ProjectHoomans", "client",
            "PNC/UI/Research/PNC_ResearchModel.lua")

        local snapshot = {
            settlement = {
                facilities = {{ definitionId = "research_facility",
                    constructionState = "BUILT", components = {
                        { role = "work.research" },
                    } }},
            },
            research = {
                entries = {
                    { id = "hq:2", category = "settlement", labelKey = "HQ2",
                        groupId = "colony_upgrades", groupOrder = 10, itemOrder = 20,
                        groupTitleKey = "GROUP_HQ", requiredWork = 80 },
                    { id = "storage:2", category = "storage", labelKey = "STORAGE2",
                        groupId = "utilities", groupOrder = 20, itemOrder = 2,
                        groupTitleKey = "GROUP_UTILITIES", requiredWork = 65,
                        known = true },
                    { id = "hq:3", category = "settlement", labelKey = "HQ3",
                        groupId = "colony_upgrades", groupOrder = 10, itemOrder = 30,
                        groupTitleKey = "GROUP_HQ", prerequisiteTechnology = "hq:2",
                        prerequisiteKnown = false, requiredWork = 140 },
                },
                candidates = {
                    { mode = "blueprint", recipeId = 7, displayName = "Spear",
                        recordIndex = 3, quantity = 1, known = false },
                    { mode = "book", bookFullType = "Base.BookCooking",
                        displayName = "Cooking", recordIndex = 4, quantity = 2,
                        known = false },
                },
                orders = {{ id = "work:1", operation = "RESEARCH", status = "WORKING",
                    progress = 20, requiredWork = 80, workerId = "npc:1",
                    payload = { mode = "technology", technologyId = "hq:2" } }},
            },
        }

        local view = Model.Build(snapshot)
        T.equal(#view.groups, 4, "research groups should be hierarchical")
        T.equal(view.groups[1].id, "colony_upgrades", "group ordering")
        T.equal(view.groups[1].items[1].status, "active", "active status")
        T.equal(view.groups[1].items[1].progress, 25, "active progress")
        T.equal(view.groups[2].id, "utilities", "utilities grouping")
        T.equal(view.groups[2].knownCount, 1, "known count")
        T.equal(view.groups[3].id, "blueprints", "blueprint source grouping")
        T.equal(view.groups[4].id, "books", "book source grouping")
        T.equal(view.activeQueue[1].name, "Headquarters II", "queue target name")
        T.equal(view.selectedKey, "technology:hq:2", "active item selection")

        local collapsed = Model.Build(snapshot, {
            collapsedGroups = { utilities = true },
            selectedKey = "technology:hq:2",
        })
        T.truthy(collapsed.groups[2].collapsed, "collapse state")

        local filtered = Model.Build(snapshot, { filter = "blueprint" })
        T.equal(#filtered.groups, 1, "source filter group count")
        T.equal(filtered.groups[1].id, "blueprints", "source filter group")
        T.truthy(filtered.groups[1].items[1].researchable,
            "blueprint should be researchable with a research table")

        local unavailable = Model.Build({ research = {
            entries = snapshot.research.entries,
            candidates = snapshot.research.candidates,
            orders = {},
        } })
        T.equal(unavailable.groups[1].items[1].status, "unavailable",
            "missing table status")
        T.falsy(unavailable.groups[1].items[1].researchable,
            "missing table should block action")
    end)

    T.test("research_row_render", function()
        -- The research tree stores each row as an envelope under entry.item:
        --   { kind = "item", item = <row>, selected = <bool> }
        -- The renderer used to read entry.item AS the row, so every row drew the
        -- envelope: no name, the default source label, and a nil status that fell back
        -- to the "NO RESEARCH TABLE" badge even while a research table was built and
        -- research was running.
        -- uses shared kernel T
        T.addPackagePaths()

        local drawn, badges = {}, {}

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end

        PsychopatzCore = {
            UI = {
                Theme = {
                    colors = {
                        text = { r = 1, g = 1, b = 1, a = 1 },
                        textMuted = { r = 0.7, g = 0.7, b = 0.7, a = 1 },
                        accent = { r = 0.2, g = 0.7, b = 0.8, a = 1 },
                        surfaceRaised = { r = 0.1, g = 0.1, b = 0.1, a = 1 },
                        success = { r = 0.4, g = 0.8, b = 0.5, a = 1 },
                        warning = { r = 0.9, g = 0.7, b = 0.3, a = 1 },
                    },
                    Font = function() return "Small" end,
                    TextWidth = function(_, value) return #tostring(value or "") * 7 end,
                },
                Layout = {
                    Ellipsize = function(value) return tostring(value or "") end,
                },
                DrawListSelection = function() return true end,
                DrawBadge = function(_, text)
                    badges[#badges + 1] = tostring(text)
                    return #tostring(text) * 7
                end,
            },
        }
        PNC = { Translation = { GetKey = function(_, fallback) return fallback end } }

        local Presentation = T.load("ProjectHoomans", "client",
            "PNC/UI/Research/PNC_ResearchPresentation.lua")

        local function list()
            return {
                uiScale = 1, itemheight = 40,
                drawText = function(_, text) drawn[#drawn + 1] = tostring(text) end,
                drawRect = function() end,
                getWidth = function() return 400 end,
            }
        end

        -- A real tree row: envelope in entry.item, row one level deeper.
        drawn, badges = {}, {}
        Presentation.DrawCatalogRow(list(), 0, {
            item = { kind = "item", selected = true,
                item = { key = "technology:hq2", name = "Headquarters II",
                    status = "available", source = "technology",
                    requiredWork = 120 } },
        }, false)
        T.truthy(#drawn > 0, "row drew nothing at all")
        T.contains(table.concat(drawn, "|"), "Headquarters II",
            "row renders the item name from the envelope")
        T.contains(table.concat(drawn, "|"), "120 WORK",
            "row renders the item detail line")
        T.equal(badges[1], "AVAILABLE",
            "row badge reflects the item status, not a fallback")
        T.falsy(table.concat(drawn, "|"):find("NO RESEARCH TABLE", 1, true),
            "row no longer shows the missing-station warning for an available item")

        -- Unknown status: no badge at all rather than the missing-station warning.
        drawn, badges = {}, {}
        Presentation.DrawCatalogRow(list(), 0, {
            item = { kind = "item", selected = false,
                item = { key = "technology:x", name = "Mystery",
                    status = "something-new", source = "technology" } },
        }, false)
        T.equal(#badges, 0, "unknown status draws no badge")

        -- An explicit unavailable status still reports the missing station.
        drawn, badges = {}, {}
        Presentation.DrawCatalogRow(list(), 0, {
            item = { kind = "item", selected = false,
                item = { key = "technology:y", name = "No Table",
                    status = "unavailable", source = "technology" } },
        }, false)
        T.equal(badges[1], "NO RESEARCH TABLE",
            "a genuinely unavailable row still reports the missing station")

        -- Group envelope rows keep their header rendering.
        drawn, badges = {}, {}
        Presentation.DrawCatalogRow(list(), 0, {
            item = { kind = "group",
                group = { id = "upgrades", title = "COLONY UPGRADES",
                    knownCount = 0, totalCount = 21, activeCount = 1 } },
        }, false)
        T.contains(table.concat(drawn, "|"), "COLONY UPGRADES",
            "group header still renders its title")
        T.contains(table.concat(drawn, "|"), "0/21",
            "group header still renders its known/total count")
        T.equal(#badges, 0, "group header draws no status badge")
    end)

    T.test("roaming_floor_seat", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local now = 2000
        local stabilized = 0
        local reserved = {}

        ZombRand = function() return 0 end

        local function distance(x1, y1, x2, y2)
            local dx = (x2 or 0) - (x1 or 0)
            local dy = (y2 or 0) - (y1 or 0)
            return math.sqrt(dx * dx + dy * dy)
        end

        local square = {
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function() return true end,
            objects = {},
        }
        function square:getObjects() return self.objects end

        getCell = function()
            return {
                getGridSquare = function() return square end,
            }
        end

        local body = {
            x = 10.5, y = 20.5, z = 0,
            variables = {},
        }
        function body:getX() return self.x end
        function body:getY() return self.y end
        function body:getZ() return self.z end
        function body:setOnFloor(value) self.onFloor = value end
        function body:setSitAgainstWall(value) self.sitAgainstWall = value end
        function body:setSitOnGround(value) self.sitOnGround = value end
        function body:setSittingOnFurniture(value) self.sittingOnFurniture = value end
        function body:setSitOnFurnitureObject(value) self.furnitureObject = value end
        function body:setSitOnFurnitureDirection(value) self.furnitureDirection = value end
        function body:setIsResting(value) self.resting = value end
        function body:setVariable(key, value) self.variables[key] = value end
        function body:clearVariable(key) self.variables[key] = nil end

        PNC = {
            Const = {
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                GUARD_STOP_DISTANCE = 0.55,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Distance = distance,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                end,
                HaltMovement = function() end,
                MoveRecord = function() end,
            },
            FacilityResources = {
                GetDetector = function() return nil end,
                CopyDescriptor = function(resource)
                    local copy = {}
                    for key, value in pairs(resource) do
                        if type(value) ~= "table" then copy[key] = value end
                    end
                    return copy
                end,
            },
            FacilityReservations = {
                ByResource = reserved,
                ReserveResource = function(_, resource, npcId, purpose)
                    local reservation = {
                        id = "roam-floor-reservation:" .. tostring(npcId),
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                        npcId = npcId,
                        purpose = purpose,
                    }
                    return true, reservation
                end,
                Release = function() return true end,
                Start = function() return true end,
            },
            PerformanceScalingDiagnostics = {
                NewSeatingSessionId = function(id)
                    return "seat:" .. tostring(id) .. ":1"
                end,
            },
            AnimationScenes = {
                Request = function(record, _, sceneId)
                    record.runtime.animationScene = { id = sceneId }
                    return true
                end,
                Interrupt = function(record)
                    record.runtime.animationScene = nil
                    return true
                end,
                Internal = {
                    ClearScene = function(record)
                        record.runtime.animationScene = nil
                        return true
                    end,
                },
            },
            SeatingRuntime = { LiveObjects = {} },
            LiveBodyControl = {
                StabilizePresentationBody = function()
                    stabilized = stabilized + 1
                end,
            },
        }

        local BehaviorInternal = T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_State.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces.lua")
        PNC.FacilityJobs = {
            Seating = {
                RefreshLiveSeatTarget = function() return true end,
                RetryApproach = function() return true end,
                ResetPath = function() end,
                PositionAtSeatAnchor = function() return true end,
                EnterFurnitureSeat = function(_, _, runtime)
                    runtime.seatEntered = true
                    runtime.phase = "SEATED"
                    return true
                end,
                EnterFloorSeat = BehaviorInternal.EnterFloorSeat,
                ClearFurnitureSeat = BehaviorInternal.ClearFurnitureSeat,
                RestorePosition = function() end,
            },
        }

        local RoamingSeat = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamingSeat.lua")
        T.equal(PNC.RoamingSeat, nil, "legacy PNC.RoamingSeat global must be retired")
        T.equal(RoamingSeat.TryStart, nil, "retired polling TryStart must not exist on RoamingSeat executor")
        T.equal(RoamingSeat.TryStartGuard, nil, "retired polling TryStartGuard must not exist on RoamingSeat executor")
        local record = {
            id = "roamer-floor-seat",
            alive = true,
            x = 10.5, y = 20.5, z = 0,
            runtime = {
                roaming = { phase = "idle", idleSince = 0 },
            },
            orderSpec = { kind = "roam" },
        }

        T.truthy(RoamingSeat.CanAttempt(record, body, record.runtime.roaming, now),
            "idle roamer must be eligible for RoamingSeat executor")
        local floorCandidate = RoamingSeat.FindCandidate(record, body)
        T.truthy(RoamingSeat.StartCandidate(record, body, floorCandidate, now, "roam"),
            "idle roamer starts a ground sitting fallback without a chair")
        local state = record.runtime.roamingSeat
        T.truthy(state and state.floorSeating,
            "roaming fallback records floor seating state")
        T.equal(state.resourceKind, "floor_seating",
            "roaming fallback uses the floor seating resource kind")
        T.equal(state.sceneId, "facility.living.sit",
            "roaming fallback uses the looping ground sitting scene")

        body.x, body.y = state.x, state.y
        T.truthy(RoamingSeat.Tick(record, body, now + 1),
            "roaming floor seat enters after reaching its target")
        T.truthy(body.sitOnGround,
            "roaming floor seat sets the native ground-sitting flag")
        T.falsy(body.sittingOnFurniture,
            "roaming floor seat does not set the furniture-sitting flag")
        T.truthy(body.resting,
            "roaming floor seat sets the native resting flag")
        T.equal(record.runtime.animationScene.id, "facility.living.sit",
            "roaming floor seat starts the looping ground scene")
        T.equal(stabilized, 1,
            "roaming floor seat stabilizes the managed presentation body")

        RoamingSeat.OnSceneStopped(
            record,
            body,
            { id = "facility.living.sit" },
            "interrupted:combat"
        )
        T.falsy(body.sitOnGround,
            "combat interruption clears the native ground-sitting flag")
        T.falsy(body.resting,
            "combat interruption clears the native resting flag")
        T.truthy(record.runtime.roamingSeat,
            "combat interruption preserves the roaming seat for resumption")

        body.x, body.y = 10.5, 20.5
        local guardRecord = {
            id = "guard-floor-seat",
            alive = true,
            x = 10.5, y = 20.5, z = 0,
            anchorX = 10.5, anchorY = 20.5, anchorZ = 0,
            runtime = {},
            orderSpec = {
                kind = "guard", x = 10.5, y = 20.5, z = 0,
            },
        }
        PNC.BehaviorCompanion = { Internal = {} }
        local guardAmbientOpportunities = {}
        PNC.Tasking = {
            Events = {
                Emit = function(ev, payload)
                    if ev == "AMBIENT_OPPORTUNITY" then
                        guardAmbientOpportunities[#guardAmbientOpportunities + 1] = payload
                    end
                end,
            },
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_StaticOrders.lua")
        PNC.BehaviorCompanion.Internal.TickGuardAnchor(guardRecord, body)
        T.equal(#guardAmbientOpportunities, 1,
            "TickGuardAnchor emits AMBIENT_OPPORTUNITY to Tasking instead of calling legacy TryStartGuard")
        T.equal(guardAmbientOpportunities[1].cause, "guard_seat")
        T.truthy(RoamingSeat.CanAttemptGuard(guardRecord, body, guardRecord.orderSpec, now),
            "guard order must pass CanAttemptGuard at its anchor")
        local guardCandidate = RoamingSeat.FindCandidate(guardRecord, body)
        T.truthy(RoamingSeat.StartCandidate(guardRecord, body, guardCandidate, now, "guard"),
            "guard order starts the ground sitting fallback at its anchor")
        local guardState = guardRecord.runtime.roamingSeat
        T.truthy(guardState and guardState.floorSeating
                and guardState.ownerKind == "guard",
            "guard fallback records a persistent floor seating owner")
        T.falsy(guardState.seatUntil,
            "guard floor seating does not use the roaming timeout")
        body.x, body.y = guardState.x, guardState.y
        T.truthy(RoamingSeat.Tick(guardRecord, body, now + 1),
            "guard floor seating did not enter after reaching its floor target")
        T.truthy(RoamingSeat.OnSceneTick(
            guardRecord, body, { id = "facility.living.sit" }, now + 100000),
            "guard ground sitting remains active beyond the roaming dwell window")

        -- Physical seating is the first-choice path. Put a valid chair behind the
        -- same detector used by the live roaming service and make sure the service
        -- does not fall through to the virtual floor slot.
        local chairObject = {}
        square.objects = { chairObject }
        PNC.FacilityResources.GetDetector = function()
            return {
                matches = function(_, object) return object == chairObject end,
                describe = function(_, object)
                    return {
                        object = object,
                        resourceKind = "seating_surface",
                        role = "living.chair",
                        resourceKey = "seat:nearby",
                    }
                end,
            }
        end
        PNC.FacilityInteractionTargets = {
            ResolveResource = function(resource)
                return {
                    {
                        x = 10.5, y = 20.5, z = 0,
                        sceneId = "ambient.roam.sitFurniture",
                        resourceKey = resource.resourceKey,
                        resourceKind = "seating_surface",
                        seating = true, validSpot = true,
                        seatDirection = "S", seatSide = "Front",
                    },
                }
            end,
        }
        local chairRecord = {
            id = "roamer-chair-seat",
            alive = true,
            x = 10.5, y = 20.5, z = 0,
            runtime = {
                roaming = { phase = "idle", idleSince = 0 },
            },
            orderSpec = { kind = "roam" },
        }
        T.truthy(RoamingSeat.CanAttempt(chairRecord, body, chairRecord.runtime.roaming, now + 2000),
            "chair record must be eligible for RoamingSeat executor")
        local chairCandidate = RoamingSeat.FindCandidate(chairRecord, body)
        T.truthy(RoamingSeat.StartCandidate(chairRecord, body, chairCandidate, now + 2000, "roam"),
            "roaming service did not select a valid nearby chair")
        local chairState = chairRecord.runtime.roamingSeat
        T.equal(chairState.resourceKind, "seating_surface",
            "a valid chair must win before the floor fallback")
        T.falsy(chairState.floorSeating,
            "a valid chair selection must not be marked as floor seating")
        T.equal(chairState.sceneId, "ambient.roam.sitFurniture",
            "a valid chair must use the furniture sitting scene")
    end)

    T.test("seated_threat", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        local threatActive = true
        local interrupts = 0
        local engagements = 0
        local clears = 0
        local expectedRadius = 3
        local target = {
            kind = "zombie",
            zombieId = 42,
            x = 11,
            y = 10,
            z = 0,
            visible = true,
            threatening = true,
            lastSeenAt = -3000,
        }

        PNC = {
            Const = {
                CAMP_ENGAGE_RADIUS = 3,
                CAMP_RADIUS = 3,
            },
            Core = {
                Now = function() return now end,
            },
            BehaviorTargeting = {
                UpdateTargetFromWorld = function(_, current)
                    return threatActive and current or nil
                end,
                ResolveImmediateZombieThreat = function()
                    return threatActive and target or nil
                end,
            },
            Perception = {
                IsActualZombieTarget = function(value)
                    return value and value.kind == "zombie"
                end,
                FindImmediateZombieThreat = function(_, radius)
                    T.equal(radius, expectedRadius,
                        "seated threat search uses the stay engagement radius")
                    return threatActive and target or nil
                end,
            },
            BehaviorCombat = {
                TickEngage = function() engagements = engagements + 1 end,
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(record, resolved)
                    record.runtime.target = resolved
                    return true
                end,
                ClearCombatTarget = function(record)
                    clears = clears + 1
                    record.runtime.target = nil
                    record.runtime.inCombatUntil = 0
                end,
            },
            AnimationScenes = {
                Interrupt = function(record, _, reason)
                    T.equal(reason, "combat",
                        "seated threat uses the combat scene interruption reason")
                    interrupts = interrupts + 1
                    record.runtime.animationScene = nil
                    return true
                end,
            },
        }

        local ThreatGuard = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua"
        )

        local record = {
            id = "camp-seat-threat",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            runtime = {
                facilityActivity = {
                    automatic = true,
                    seating = true,
                    floorSeating = true,
                    taskLeaseId = "",
                    previousOrder = {
                        kind = "camp",
                        x = 10,
                        y = 10,
                        z = 0,
                        radius = 3,
                    },
                },
                animationScene = {
                    id = "facility.living.sit",
                    blocking = true,
                },
            },
            orderSpec = { kind = "facility_activity" },
        }

        local body = {}
        T.truthy(ThreatGuard.Tick(record, body, now),
            "seated camp NPC enters combat when a nearby zombie is visible")
        T.equal(interrupts, 1, "seated scene is interrupted exactly once")
        T.equal(engagements, 1, "seated threat enters the existing combat pipeline")
        T.equal(record.runtime.target, target,
            "seated threat stores the resolved combat target")
        T.truthy(record.runtime.threatGuard
                and record.runtime.threatGuard.active == true,
            "seated combat keeps a transient resume state")

        threatActive = false
        now = 2000
        T.falsy(ThreatGuard.Tick(record, body, now),
            "seated combat yields when the zombie is resolved")
        T.equal(clears, 1, "seated combat clears its transient combat lease")
        T.falsy(record.runtime.target, "resolved seated combat has no stale target")
        T.falsy(record.runtime.threatGuard,
            "resolved seated combat clears its resume state")
        T.truthy(record.runtime.facilityActivity,
            "resolved seated combat preserves the facility activity for resumption")
        T.equal(record.orderSpec.kind, "facility_activity",
            "resolved seated combat does not replace the facility order")

        expectedRadius = 2
        target = {
            kind = "zombie",
            zombieId = 43,
            x = 21,
            y = 20,
            z = 0,
            visible = true,
            threatening = true,
            lastSeenAt = -3000,
        }
        threatActive = true
        now = 2000
        local homeRecord = {
            id = "home-seat-threat",
            alive = true,
            x = 21,
            y = 20,
            z = 0,
            runtime = {
                facilityActivity = {
                    automatic = true,
                    seating = true,
                    taskLeaseId = "",
                    previousOrder = {
                        kind = "colony_home",
                        x = 20,
                        y = 20,
                        z = 0,
                        radius = 2,
                    },
                },
                animationScene = {
                    id = "facility.living.sitFurniture",
                    blocking = true,
                },
            },
            orderSpec = { kind = "facility_activity" },
        }
        T.truthy(ThreatGuard.Tick(homeRecord, body, now),
            "seated home NPC enters combat when a nearby zombie is visible")
        T.equal(interrupts, 2,
            "seated home scene is interrupted by a nearby hostile")
        T.equal(engagements, 2,
            "seated home threat uses the existing combat pipeline")

        threatActive = false
        now = 3000
        T.falsy(ThreatGuard.Tick(homeRecord, body, now),
            "seated home combat yields when the zombie is resolved")
        T.truthy(homeRecord.runtime.facilityActivity,
            "resolved home combat preserves the facility activity for resumption")

        -- Guard orders can also own a manually/externally started seat activity. They
        -- use the guard anchor as the threat context instead of bypassing the seated
        -- threat arbiter entirely.
        expectedRadius = 3
        target = {
            kind = "zombie",
            zombieId = 44,
            x = 12,
            y = 10,
            z = 0,
            visible = true,
            threatening = true,
            lastSeenAt = -3000,
        }
        threatActive = true
        now = 3000
        local guardRecord = {
            id = "guard-seat-threat",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            runtime = {
                facilityActivity = {
                    automatic = true,
                    seating = true,
                    floorSeating = true,
                    taskLeaseId = "",
                    previousOrder = {
                        kind = "guard",
                        x = 10,
                        y = 10,
                        z = 0,
                    },
                },
                animationScene = {
                    id = "facility.living.sit",
                    blocking = true,
                },
            },
            orderSpec = { kind = "facility_activity" },
        }
        T.truthy(guardRecord.runtime.facilityActivity.floorSeating,
            "seated guard threat case uses the ground sitting presentation")
        T.truthy(ThreatGuard.Tick(guardRecord, body, now),
            "seated guard enters combat when a nearby zombie is visible")
        T.equal(interrupts, 3,
            "seated guard scene is interrupted by a nearby hostile")
        T.equal(engagements, 3,
            "seated guard threat uses the existing combat pipeline")

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes/PNC_AnimationScenes_Safety.lua"
        )
        local coordinateRecord = {
            runtime = {
                animationScene = { id = "facility.living.sitFurniture" },
                target = { x = 12, y = 12, z = 0 },
            },
            health = {},
        }
        T.falsy(PNC.AnimationScenes.InterruptForSafety(
            coordinateRecord,
            body,
            now
        ), "facility coordinates do not masquerade as combat targets")

        local combatRecord = {
            runtime = {
                animationScene = { id = "facility.living.sitFurniture" },
                target = target,
            },
            health = {},
        }
        T.truthy(PNC.AnimationScenes.InterruptForSafety(
            combatRecord,
            body,
            now
        ), "actor targets still interrupt a blocking scene")
    end)

    T.test("seating", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local squares = {}
        local function squareKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function makeSquare(x, y, z, objects)
            local square = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getObjects = function() return javaList(objects or {}) end,
                isFree = function() return true end,
            }
            squares[squareKey(x, y, z)] = square
            return square
        end

        local chair = {
            seatable = true,
            getSprite = function()
                return { getName = function() return "furniture_chair_01_0" end }
            end,
        }

        makeSquare(10, 20, 0, { chair })
        makeSquare(11, 20, 0, {})
        makeSquare(10, 21, 0, {})
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[squareKey(x, y, z)]
                end,
            }
        end

        local vector = {}
        local seatAnimState
        local seatAnimNode
        function vector:x() return self.valueX end
        function vector:y() return self.valueY end
        function vector:z() return self.valueZ end

        Vector3f = { new = function() return vector end }
        SeatingManager = {
            getInstance = function()
                return {
                    getTilePositionCount = function(_, object)
                        return object.seatable and 1 or 0
                    end,
                    getAdjacentPosition = function(_, _, object, direction, side,
                        animState, animNode, position)
                        seatAnimState, seatAnimNode = animState, animNode
                        if object ~= chair or direction ~= "E" or side ~= "Front" then
                            return false
                        end
                        position.valueX = 11.5
                        position.valueY = 20.5
                        position.valueZ = 0
                        return true
                    end,
                }
            end,
        }

        local character = {
            getX = function() return 11 end,
            getY = function() return 20 end,
        }

        PNC = { Core = { Now = function() return 1000 end } }
        local Resources = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_FacilityResources.lua")
        local Targets = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_InteractionTargetResolver.lua")

        local facility = {
            id = "living:seat-test",
            constructionState = "BUILT",
            constructionRegion = {
                levels = { [0] = { rows = { [20] = { 10, 10 } } } },
            },
        }
        local scan = Resources.Refresh(facility)
        T.equal(#scan.resources, 1, "seat detector finds a chair")
        local resource = scan.resources[1]
        T.equal(resource.resourceKind, "seating_surface",
            "chair becomes a seating resource")
        T.equal(resource.seatCount, 1, "seat capacity comes from SeatingManager")
        resource.seatSpots = Resources.BuildSeatSpots(character, chair)
        T.equal(#resource.seatSpots, 1,
            "vanilla SeatingManager approach spot is captured for a live NPC")
        T.equal(resource.seatSpots[1].approachKey, "E:Front",
            "captured spot preserves the vanilla direction metadata")
        T.near(resource.seatSpots[1].seatAnchorX, 11.5, 0.0001,
            "captured spot preserves the exact SeatingManager anchor")
        T.near(resource.seatSpots[1].x, 11.5, 0.0001,
            "unblocked chair keeps its walk approach point")
        T.equal(seatAnimState, "bumped",
            "seat discovery uses the zombie animation state")
        T.equal(seatAnimNode, "PNC_Anim_SitChair",
            "seat discovery uses the PNC chair animation node")

        local copied = Resources.CopyDescriptor(resource)
        T.falsy(copied.object, "seat world object is excluded from primitive copies")
        T.equal(#copied.seatSpots, 1,
            "nested seat spots survive the persistence boundary")

        local targets = Targets.ResolveResource(resource, {
            abstract = false,
            character = character,
        })
        T.equal(#targets, 1, "seating resource resolves one valid target")
        T.equal(targets[1].sceneId, "facility.living.sitFurniture",
            "seating target selects the furniture activity scene")
        T.truthy(targets[1].seating, "target is marked as seating")
        T.equal(targets[1].seatDirection, "E",
            "target carries the vanilla seat direction")
        T.equal(targets[1].seatSide, "Front",
            "target carries the vanilla seat side")
        T.equal(targets[1].approachKey, "E:Front",
            "target carries the exact vanilla approach key")
        T.near(targets[1].stopDistance, 0.10, 0.0001,
            "seating target uses a tight movement stop")
        T.near(targets[1].arrivalDistance, 0.14, 0.0001,
            "seating target uses a tight arrival tolerance")
        T.truthy(targets[1].validSpot, "target is marked as a valid approach spot")

        local reservationPurpose
        PNC.Const = {
            ORDER_CAMP = "camp",
            CAMP_RESOURCE_RADIUS = 1,
            CAMP_RESOURCE_MAX = 8,
        }
        PNC.Registry = {
            GetLiveZombie = function() return character end,
            MarkDirty = function() end,
        }
        PNC.FacilityReservations = {
            ByResource = {},
            ReserveResource = function(_, resource, npcId, purpose)
                reservationPurpose = purpose
                local reservation = {
                    id = "seat-reservation", resourceKey = resource.resourceKey,
                    npcId = npcId, purpose = purpose,
                }
                PNC.FacilityReservations.ByResource[resource.resourceKey] =
                    reservation.id
                return true, reservation
            end,
        }
        local Camp = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_CampResourceService.lua")
        local campRecord = {
            id = "npc:camp-seat", alive = true, x = 10, y = 20, z = 0,
            runtime = {},
            orderSpec = {
                kind = "camp", campId = "camp:test", x = 10, y = 20, z = 0,
                resourceRadius = 1,
            },
        }
        local campSnapshot = Camp.Capture(campRecord, true)
        T.equal(#campSnapshot.resources, 1,
            "camp snapshot captures the nearby seating surface")
        T.equal(#campSnapshot.resources[1].seatSpots, 1,
            "camp snapshot retains vanilla approach spots")
        T.equal(campSnapshot.campRadius, 3,
            "camp snapshot keeps the small movement radius separately")
        local campSeat = Camp.AcquireSeat(campRecord, { abstract = true })
        T.truthy(campSeat and campSeat.ok,
            "camp seating acquires a saved abstract target")
        T.equal(campSeat.target.seatDirection, "E",
            "camp seating rehydrates the saved vanilla direction")
        T.equal(reservationPurpose, "living",
            "camp seating uses the living reservation purpose")

        campRecord.runtime.facilityActivity = {
            campActivity = true, capability = "living",
            facilityId = campSeat.facilityId, resourceKey = campSeat.resourceKey,
            resourceKind = campSeat.resourceKind, abstract = true,
            target = campSeat.target,
        }
        campRecord.orderSpec = {
            kind = "facility_activity", facilityId = campSeat.facilityId,
            resourceKey = campSeat.resourceKey,
            resourceKind = campSeat.resourceKind,
        }
        PNC.Registry.GetLiveZombie = function() return nil end
        local abstractTarget = Camp.ResolveActivityTarget(campRecord)
        T.truthy(abstractTarget and abstractTarget.seatDirection == "E",
            "abstract camp seating rehydrates its saved seat spot")

        local previousCampSnapshot = Camp.GetSnapshot
        Camp.GetSnapshot = function() return { resources = {} } end
        local emptyCampRecord = {
            id = "npc:camp-floor-seat", alive = true, x = 10, y = 20, z = 0,
            runtime = {},
            orderSpec = {
                kind = "camp", campId = "camp:floor-seat", x = 10, y = 20, z = 0,
                radius = 3, resourceRadius = 1,
            },
        }
        local floorCampSeat = Camp.AcquireSeat(emptyCampRecord, { abstract = true })
        T.truthy(floorCampSeat and floorCampSeat.ok,
            "camp seating falls back to a virtual floor slot without furniture")
        T.equal(floorCampSeat.resourceKind, "floor_seating",
            "camp floor fallback carries its distinct resource kind")
        T.equal(floorCampSeat.target.sceneId, "facility.living.sit",
            "camp floor fallback selects the ground sitting scene")
        T.truthy(floorCampSeat.target.seating
                and floorCampSeat.target.floorSeating,
            "camp floor fallback remains a seated presentation")
        Camp.GetSnapshot = previousCampSnapshot

        local ambientStartOptions
        local ambientRecord = {
            id = "npc:ambient-seat", alive = true, x = 10, y = 20, z = 0,
            runtime = {}, orderSpec = { kind = "camp" },
        }
        PNC.CompanionCommands = {
            IsCompanion = function() return true end,
        }
        PNC.Registry.ForEach = function(visitor) visitor(ambientRecord) end
        PNC.CampResourceService = {
            AcquireSeat = function() return campSeat end,
        }
        PNC.FacilityJobs = {
            Start = function(_, _, capability, options)
                ambientStartOptions = options
                T.equal(capability, "living",
                    "ambient camp seating uses the living capability")
                return true
            end,
        }
        local FacilitySeat = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_FacilitySeat.lua")
        T.equal(PNC.LivingRoomService, nil, "legacy LivingRoomService global must be retired")
        T.equal(PNC.AmbientFacilityService, nil, "legacy AmbientFacilityService global must be retired")
        T.equal(FacilitySeat.Pump, nil, "retired polling Pump must not exist on FacilitySeat executor")

        PNC.CampResourceService.AcquireSeat = function() return nil end
        local eligible1, camp1, base1 = FacilitySeat.IsEligible(ambientRecord)
        T.truthy(eligible1 and camp1 == true, "camp companion must be eligible for FacilitySeat")
        T.equal(FacilitySeat.AcquireSeat(ambientRecord, nil, camp1, base1), nil,
            "camp seating does not fall through to the home-seat resolver")

        PNC.CampResourceService.AcquireSeat = function() return campSeat end
        local eligible2, camp2, base2 = FacilitySeat.IsEligible(ambientRecord)
        local acquiredCamp = eligible2 and FacilitySeat.AcquireSeat(ambientRecord, nil, camp2, base2) or nil
        T.truthy(acquiredCamp and FacilitySeat.StartSeat(ambientRecord, acquiredCamp, camp2, nil),
            "idle camp companion starts a FacilitySeat autonomy activity")
        T.truthy(ambientStartOptions and ambientStartOptions.campActivity,
            "ambient seating marks the activity as camp-owned")
        T.truthy(ambientStartOptions and ambientStartOptions.seating,
            "ambient seating marks the activity as furniture seating")

        PNC.IndividualNeeds = {
            Queries = { GetSleepIntent = function() return { urgency = 1 } end },
        }
        T.falsy(FacilitySeat.IsEligible(ambientRecord),
            "actionable sleep prevents ambient dining-chair selection")
        PNC.IndividualNeeds = nil

        T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/PNC_NameplateDebug.lua")
        local seatingText = PNC.NameplateDebug.SeatingText({
            seatingDebug = {
                active = true, mode = "camp", foundCount = 1,
                facilityCount = 1, phase = "SITTING",
                seatState = "SEATED",
                selectedResourceKey = resource.resourceKey,
            },
        }, { showAIDebug = true })
        T.contains(seatingText, "Seats: camp ACTIVE",
            "seating debug summary reports camp activity")
        T.contains(seatingText, "Phase: SITTING",
            "seating debug summary reports the activity phase")
        T.contains(seatingText, "Seat: SEATED",
            "seating debug summary exposes the seat lifecycle state")
        T.falsy(string.find(seatingText, "found=", 1, true),
            "seating nameplate omits facility dump counts")

        local blockedSquare = makeSquare(30, 30, 0, {})
        blockedSquare.isSolid = function() return true end
        local blockedApproachSquare = makeSquare(31, 30, 0, {})
        blockedApproachSquare.isSolid = function() return true end
        local blockedChair = {
            getSquare = function() return blockedSquare end,
        }
        SeatingManager = {
            getInstance = function()
                return {
                    getAdjacentPosition = function(_, _, object, direction, side,
                        _, _, position)
                        if object ~= blockedChair or direction ~= "E"
                            or side ~= "Front"
                        then return false end
                        position.valueX = 30.5
                        position.valueY = 30.5
                        position.valueZ = 0
                        return true
                    end,
                }
            end,
        }
        local blockedSpots = Resources.BuildSeatSpots(character, blockedChair)
        T.equal(#blockedSpots, 1,
            "blocked furniture still exposes its rejected candidate for debugging")
        T.falsy(blockedSpots[1].valid,
            "solid approach tiles are rejected before an NPC walks there")
        T.equal(blockedSpots[1].rejectionReason, "solid",
            "blocked seating records the concrete approach rejection reason")
        T.near(blockedSpots[1].seatAnchorX, 30.5, 0.0001,
            "blocked seating retains the animation anchor separately")

        local BehaviorInternal = T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_State.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces.lua")
        local stabilized = 0
        PNC.LiveBodyControl = {
            StabilizePresentationBody = function()
                stabilized = stabilized + 1
            end,
        }
        local floorBody = {
            setIsResting = function(self, value) self.resting = value end,
            setOnFloor = function(self, value) self.onFloor = value end,
            setSitAgainstWall = function(self, value) self.againstWall = value end,
            setSitOnGround = function(self, value) self.sitOnGround = value end,
            setSittingOnFurniture = function(self, value)
                self.sittingOnFurniture = value
            end,
            setVariable = function(self, key, value) self.variables[key] = value end,
            clearVariable = function(self, key) self.variables[key] = nil end,
            variables = {},
        }
        local floorRecord = {
            id = "npc:floor-presentation", orderSpec = {
                resourceKind = "floor_seating", floorSeating = true,
            }, runtime = {},
        }
        local floorRuntime = {
            seating = true, floorSeating = true, resourceKind = "floor_seating",
            seatEntered = false, seatState = "TRAVELLING",
        }
        T.truthy(BehaviorInternal.EnterFloorSeat(floorRecord, floorBody,
            floorRuntime, floorRecord.orderSpec),
            "floor seating enters through its dedicated presentation lifecycle")
        T.truthy(floorBody.sitOnGround and floorBody.resting
                and not floorBody.sittingOnFurniture,
            "floor seating sets the native ground and resting flags")
        T.equal(stabilized, 1,
            "floor seating stabilizes the managed body at presentation entry")
        floorBody.sitOnGround = false
        floorBody.resting = false
        floorBody.variables.PNCSeated = nil
        T.truthy(BehaviorInternal.MaintainFloorSeat(
            floorRecord,
            floorBody,
            floorRuntime,
            floorRecord.orderSpec
        ), "floor seating does not restore its presentation flags")
        T.truthy(floorBody.sitOnGround and floorBody.resting
                and floorBody.variables.PNCSeated,
            "floor seating maintenance restores the active ground pose")
        BehaviorInternal.ClearFurnitureSeat(floorRecord, floorBody, floorRuntime)
        T.falsy(floorBody.sitOnGround or floorBody.resting,
            "floor seating cleanup clears native ground and resting flags")
        T.equal(floorRuntime.seatState, "STANDING",
            "floor seating cleanup returns the lifecycle to standing")
    end)

    T.test("server_colony_management_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {}
        local buildCount = 0
        local actionArgs
        local colonyCall
        local deltaCall
        local requestArgs

        local function buildSnapshot()
            buildCount = buildCount + 1
            return {
                marker = "snapshot-" .. tostring(buildCount),
                settlement = { id = "settlement-1" },
                storage = { revision = buildCount },
            }
        end

        PNC = {
            Const = {
                CMD_COLONY_MANAGEMENT_REQUEST = "ColonyManagementRequest",
                CMD_COLONY_MANAGEMENT_ACTION = "ColonyManagementAction",
            },
            Network = {
                SendColonyManagement = function(receivedPlayer, snapshot)
                    colonyCall = { player = receivedPlayer, snapshot = snapshot }
                end,
                SendSettlementDelta = function(receivedPlayer, settlement, result,
                        storage)
                    deltaCall = {
                        player = receivedPlayer,
                        settlement = settlement,
                        result = result,
                        storage = storage,
                    }
                end,
            },
            ColonyManagement = {
                BuildSnapshot = function(receivedPlayer, options)
                    T.equal(receivedPlayer, player, "snapshot player")
                    requestArgs = options
                    return buildSnapshot()
                end,
                HandleAction = function(receivedPlayer, args)
                    T.equal(receivedPlayer, player, "action player")
                    actionArgs = args
                    return buildSnapshot(), { ok = true, action = args and args.action }
                end,
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerColonyManagementCommandHandler"

        local brainRequest = { taskBrainNpcID = "npc-1" }
        T.equal(Router.Handle("ColonyManagementRequest", player, brainRequest), true,
            "colony snapshot request handled")
        T.equal(colonyCall.player, player, "colony snapshot response player")
        T.equal(colonyCall.snapshot.marker, "snapshot-1",
            "colony snapshot response")
        T.equal(requestArgs, brainRequest, "task brain selection reaches server")

        colonyCall = nil
        local ordinaryArgs = { action = "assign_work", npcID = "npc-1" }
        Router.Handle("ColonyManagementAction", player, ordinaryArgs)
        T.equal(actionArgs, ordinaryArgs, "colony action payload identity")
        T.equal(colonyCall.snapshot.actionResult.ok, true,
            "colony action result not attached")
        T.equal(deltaCall, nil, "ordinary colony action sent settlement delta")

        Router.Handle("ColonyManagementAction", player, nil)
        T.equal(actionArgs, nil, "nil colony action payload normalized")
        T.equal(colonyCall.snapshot.actionResult.ok, true,
            "nil colony action result not attached")

        local settlementActions = {
            "base_create", "base_expand", "base_shrink", "barricade_build",
            "hq_upgrade", "facility_create", "facility_upgrade",
            "facility_capacity_set",
            "facility_component_set", "facility_component_remove",
            "facility_destroy", "stockpile_node_create", "stockpile_node_remove",
        }
        for _, action in ipairs(settlementActions) do
            colonyCall = nil
            deltaCall = nil
            Router.Handle("ColonyManagementAction", player, { action = action })
            if action == "base_create" then
                T.equal(colonyCall.player, player, action .. " snapshot player")
                T.equal(colonyCall.snapshot.marker, "snapshot-" .. tostring(buildCount),
                    action .. " snapshot")
                T.equal(colonyCall.snapshot.actionResult.action, action,
                    action .. " result")
                T.equal(deltaCall, nil, action .. " sent settlement delta")
            else
                T.equal(deltaCall.player, player, action .. " delta player")
                T.equal(deltaCall.settlement.id, "settlement-1",
                    action .. " settlement")
                T.equal(deltaCall.result.action, action, action .. " result")
                T.equal(type(deltaCall.storage.revision), "number",
                    action .. " storage")
                T.equal(colonyCall, nil, action .. " sent full snapshot")
            end
        end

        local sendDelta = PNC.Network.SendSettlementDelta
        PNC.Network.SendSettlementDelta = nil
        Router.Handle("ColonyManagementAction", player, { action = "base_expand" })
        T.equal(colonyCall.snapshot.actionResult.action, "base_expand",
            "missing delta transport did not send full snapshot")
        PNC.Network.SendSettlementDelta = sendDelta

        PNC.ColonyManagement.HandleAction = nil
        Router.Handle("ColonyManagementAction", player, { action = "unknown" })
        T.equal(colonyCall.snapshot.actionResult.ok, false,
            "unavailable action handler fallback succeeded")
        T.equal(colonyCall.snapshot.actionResult.reason, "unknown_colony_action",
            "unavailable action handler fallback reason")
    end)

    T.test("settlement_foundation", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"

        local sequence = 0
        function ZombRand() sequence = sequence + 1; return sequence end
        function getTimeInMillis() sequence = sequence + 1; return sequence end

        local persistedModData = {}
        ModData = {
            getOrCreate = function(key)
                persistedModData[key] = persistedModData[key] or {}
                return persistedModData[key]
            end,
        }

        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Events/PNC_EventDefinitions"
        require "PNC/Core/Settlement/PNC_SettlementDefinitions"
        require "PNC/Core/Farming/PNC_Farming"
        require "PNC/Core/Farming/PNC_PlantingCatalog"
        require "PNC/Core/Settlement/PNC_FacilityDefinitions"
        require "PsychopatzCore/Events/PC_EventBus"
        require "PNC/Settlement/PNC_SettlementRepository"
        require "PNC/Settlement/PNC_BaseValidationService"
        require "PNC/Settlement/PNC_BaseService"
        require "PNC/Settlement/PNC_FacilityValidationService"
        require "PNC/Settlement/PNC_FacilityCostService"
        require "PNC/Settlement/PNC_FacilityService"
        require "PNC/Core/Settlement/PNC_RoomZoneDefinitions"
        require "PNC/Core/Settlement/PNC_InteriorSlotAnalyzer"
        require "PNC/Settlement/PNC_RoomZoneService"
        require "PNC/Settlement/PNC_ObjectDesignationService"
        require "PNC/Settlement/PNC_BaseZoneActivityService"
        require "PNC/Settlement/PNC_InteractionTargetResolver"
        require "PNC/Settlement/PNC_FacilityReservations"
        require "PNC/Settlement/PNC_StockpileAccessService"

        -- Match the Build 42 Kahlua sandbox for the settlement runtime path.
        next = nil

        PNC.BasePermissions = {
            CanManage = function() return true end,
            CanCreate = function() return true end,
        }
        PNC.SettlementRepository.Import({})
        PNC.FacilityService.RebuildIndexes()
        local constructionSequence = 0
        PNC.ConstructionService = {
            QueueBuild = function(_, facility)
                constructionSequence = constructionSequence + 1
                facility.constructionState = "UNDER_CONSTRUCTION"
                facility.constructionWorkOrderId = "construction:"
                    .. tostring(constructionSequence)
                return { id = facility.constructionWorkOrderId,
                    operation = "CONSTRUCT" }
            end,
            QueueReconstruct = function(_, facility, change)
                constructionSequence = constructionSequence + 1
                facility.constructionState = "RECONSTRUCTING"
                facility.constructionWorkOrderId = "reconstruction:"
                    .. tostring(constructionSequence)
                facility.pendingTestChange = change
                return { id = facility.constructionWorkOrderId,
                    operation = "RECONSTRUCT" }
            end,
        }

        local money = {}
        local inventory = {}
        local function moneyItem()
            local item = {}
            function item:getFullType() return "Base.Money" end
            function item:getActualWeight() return 0 end
            function item:getWeight() return 0 end
            function item:getCondition() return 10 end
            function item:getConditionMax() return 10 end
            function item:getModData() return {} end
            function item:getContainer() return inventory end
            return item
        end
        money[1] = moneyItem()
        local function javaList(values)
            return { size = function() return #values end,
                get = function(_, index) return values[index + 1] end }
        end
        function inventory:getItems() return javaList(money) end
        function inventory:getItemsFromType(fullType)
            local values = fullType == "Base.Money" and money or {}
            return javaList(values)
        end
        function inventory:Remove(item)
            local index
            for index = #money, 1, -1 do
                if money[index] == item then table.remove(money, index); return end
            end
        end
        function inventory:AddItem(item) money[#money + 1] = item; return item end
        local player = { getInventory = function() return inventory end }
        local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        CoreInventory.getItemTypeId("Base.Money", true)
        local stockpileInventory = CoreInventory.createVirtualInventory()
        T.truthy(stockpileInventory:add(moneyItem()), "stockpile placeholder money")
        local stockpile = { id = "storage_test", ownerFactionId = "faction_test",
            inventory = stockpileInventory, revision = 0 }
        local stockpileCommits = 0
        PNC.ColonyStorageService = {
            ResolveForPlayer = function() return stockpile end,
            Internal = {
                CommitStorage = function(value)
                    value.revision = value.revision + 1
                    stockpileCommits = stockpileCommits + 1
                end,
                RecordActivity = function() end,
            },
        }

        local function rectangle(x1, y1, x2, y2, z)
            local rows = {}
            for y = y1, y2 do rows[y] = { x1, x2 } end
            return { levels = { [z or 0] = { rows = rows } } }
        end

        local created = PNC.BaseService.Create({}, {
            colonyId = "community_test", factionId = "faction_test",
            region = rectangle(0, 0, 9, 9), requestId = "create_base",
        })
        T.truthy(created.ok, "base creation")
        local base = created.base
        PNC.ResearchService = { Queries = { HasTechnology = function(_, id)
            return id == "hq:2"
        end } }
        T.equal(PNC.BaseService.GetTerritorySummary(base).territoryCapacity, 270,
            "starting territory")
        local baseSnapshot = PNC.BaseService.BuildSnapshot(base)
        T.equal(baseSnapshot.geometry.region.levels[0].rows[0][1], 0,
            "authoring snapshot includes canonical footprint")
        local researchLevel = PNC.FacilityDefinitions.GetLevel(
            "research_facility", 1)
        T.equal(researchLevel.componentLimits["research.room"], nil,
            "research room is not a functional component")
        T.equal(researchLevel.componentLimits["work.research"].minCount, 1,
            "log table remains the research workstation component")
        T.equal(researchLevel.componentLimits["work.research"].managed, true,
            "log table is managed by the facility")
        T.equal(researchLevel.componentLimits["work.blueprint"], nil,
            "blueprint study no longer requires a virtual bench")
        T.equal(researchLevel.componentLimits["work.reverse"], nil,
            "reverse engineering no longer requires a virtual lab")
        local researchDefinition = PNC.FacilityDefinitions.Get("research_facility")
        T.equal(researchDefinition.directWorkstation, true,
            "research facility uses the native workstation build flow")
        T.equal(researchDefinition.entityScript, "Base.Log_Table",
            "research facility uses the native Log Table entity")
        T.equal(researchDefinition.buildRecipeObjectInfoName, "Base.Log_Table",
            "research facility resolves the native Log Table recipe")
        T.equal(researchDefinition.iconPath, nil,
            "research facility uses the native table icon")
        local workshopLevel = PNC.FacilityDefinitions.GetLevel("workshop", 1)
        T.equal(workshopLevel.componentLimits["workshop.room"], nil,
            "workshop room is not a functional component")
        T.equal(workshopLevel.componentLimits["work.craft"].minCount, 1,
            "craft station remains a workshop component")
        T.equal(workshopLevel.componentLimits["work.disassemble"].minCount, 1,
            "disassembly station remains a workshop component")
        T.equal(PNC.FacilityDefinitions.Get("water_collector"), nil,
            "settlement no longer registers a water collector facility")

        local playerZoneConflict = PNC.BaseService.Create({}, {
            colonyId = "community_other", factionId = "faction_test",
            region = rectangle(5, 5, 7, 7), requestId = "player_zone_conflict",
        })
        T.equal(playerZoneConflict.reason, "PLAYER_ZONE_OCCUPIED",
            "new base cannot overlap an existing player zone")

        PNC.Communities = {
            List = function()
                return { {
                    id = "npc_community", status = "active",
                    factionID = "faction_npc",
                    home = { x = 30, y = 30, z = 0, radius = 4 },
                } }
            end,
        }
        local npcBaseConflict = PNC.BaseService.Create({}, {
            colonyId = "community_third", factionId = "faction_test",
            region = rectangle(29, 29, 31, 31), requestId = "npc_base_conflict",
        })
        T.equal(npcBaseConflict.reason, "NPC_BASE_OCCUPIED",
            "new base cannot overlap an NPC community")
        PNC.Communities = nil

        local safehouse = {
            getX = function() return 40 end,
            getY = function() return 40 end,
            getW = function() return 5 end,
            getH = function() return 5 end,
        }
        SafeHouse = {
            getSafehouseList = function()
                return { size = function() return 1 end,
                    get = function(_, index) return index == 0 and safehouse or nil end }
            end,
        }
        local safehouseConflict = PNC.BaseService.Create({}, {
            colonyId = "community_fourth", factionId = "faction_test",
            region = rectangle(41, 41, 42, 42), requestId = "safehouse_conflict",
        })
        T.equal(safehouseConflict.reason, "PLAYER_ZONE_OCCUPIED",
            "new base cannot overlap a vanilla safehouse")
        SafeHouse = nil

        for index = 1, 13 do
            local built = PNC.BaseService.BuildBarricade({}, {
                baseId = base.id, expectedRevision = base.revision,
                requestId = "barricade_" .. tostring(index),
            })
            T.truthy(built.ok, "barricade " .. tostring(index))
        end
        T.equal(PNC.BaseService.GetTerritorySummary(base).territoryCapacity, 400,
            "HQ1 capped territory")
        T.equal(PNC.BaseService.BuildBarricade({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "barricade_rejected" }).reason,
            "HQ_TERRITORY_LIMIT", "barricade hard limit")

        local upgradedHQ = PNC.BaseService.UpgradeHQ({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "hq2" })
        T.truthy(upgradedHQ.ok, "HQ upgrade")
        T.equal(PNC.BaseService.UpgradeHQ({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "hq3_locked" }).reason,
            "TECHNOLOGY_REQUIRED", "HQ upgrade requires its researched capability")
        T.equal(PNC.BaseService.GetTerritorySummary(base).territoryCapacity, 400,
            "HQ upgrade grants no territory")
        T.truthy(PNC.BaseService.BuildBarricade({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "barricade_14" }).ok,
            "post-upgrade barricade")
        T.equal(PNC.BaseService.GetTerritorySummary(base).territoryCapacity, 410,
            "post-upgrade territory")

        local expanded = PNC.BaseService.Expand({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "expand",
            regionDelta = rectangle(10, 0, 10, 4) })
        T.truthy(expanded.ok, "connected expansion")
        T.equal(PNC.BaseService.Expand({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "remote",
            regionDelta = rectangle(20, 20, 21, 21) }).reason,
            "BASE_DISCONNECTED", "remote island")
        T.equal(PNC.BaseService.Expand({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "diagonal",
            regionDelta = rectangle(11, 5, 11, 5) }).reason,
            "BASE_DISCONNECTED", "diagonal-only expansion")

        T.equal(PNC.FacilityService.Create(player, { baseId = base.id,
            definitionId = "farm", expectedRevision = base.revision,
            component = { kind = "region", role = "facility.footprint",
                region = rectangle(0, 0, 3, 3, 0) },
        }).reason, "STOCKPILE_REQUIRED", "stockpile gates every other facility")

        local stockpileResult = PNC.FacilityService.Create(player, {
            baseId = base.id, definitionId = "stockpile",
            expectedRevision = base.revision,
            component = { kind = "region", role = "storage.stockpile",
                region = rectangle(9, 9, 9, 9, 0) },
        })
        T.truthy(stockpileResult.ok, "bootstrap stockpile creation")
        local stockpileFacility = stockpileResult.facility
        T.equal(#stockpileFacility.componentIds, 0,
            "component ids remain a keyed collection")
        stockpileFacility.constructionState = "BUILT"
        PNC.FacilityService.RefreshState(stockpileFacility)
        T.equal(stockpileFacility.cachedState, "OPERATIONAL",
            "built stockpile is operational")
        local stockpileComponentId
        for componentId, _ in pairs(stockpileFacility.componentIds) do
            local component = PNC.SettlementRepository.GetComponent(componentId)
            if component and component.role == "storage.stockpile" then
                stockpileComponentId = componentId
            end
        end
        local stockpileEdit = PNC.FacilityService.SetComponent(player, {
            facilityId = stockpileFacility.id,
            expectedRevision = stockpileFacility.revision,
            component = { id = stockpileComponentId, kind = "region",
                role = "storage.stockpile", region = rectangle(9, 8, 9, 8, 0) },
        })
        T.truthy(stockpileEdit.ok and stockpileEdit.pendingComponent,
            "stockpile can move outside its old footprint through reconstruction")
        T.truthy(PNC.FacilityService.FinalizeSetComponent(stockpileFacility.id,
            stockpileEdit.pendingComponent), "stockpile edit completes")
        T.equal(stockpileFacility.constructionRegion.levels[0].rows[8][1], 9,
            "completed stockpile move replaces its construction footprint")
        T.equal(PNC.FacilityService.RemoveComponent(player, {
            facilityId = stockpileFacility.id,
            expectedRevision = stockpileFacility.revision,
            componentId = stockpileComponentId,
        }).reason, "STOCKPILE_CANNOT_DECONSTRUCT",
            "stockpile component cannot be deconstructed")
        T.equal(PNC.FacilityService.Destroy(player, {
            facilityId = stockpileFacility.id,
            expectedRevision = stockpileFacility.revision,
        }).reason, "STOCKPILE_CANNOT_DECONSTRUCT",
            "stockpile facility cannot be deconstructed")
        local access = PNC.StockpileAccessService.FindNearest(base.id, 0, 0, 0)
        T.equal(access.facilityId, stockpileFacility.id,
            "stockpile facility supplies the collection access target")
        stockpileFacility.constructionState = "RECONSTRUCTING"
        local rebuildingAccess = PNC.StockpileAccessService.FindNearest(base.id, 0, 0, 0)
        T.equal(rebuildingAccess.facilityId, stockpileFacility.id,
            "stockpile remains a collection target during its own upgrade")
        stockpileFacility.constructionState = "BUILT"
        T.equal(PNC.FacilityService.Create(player, {
            baseId = base.id, definitionId = "stockpile",
            expectedRevision = base.revision,
            component = { kind = "region", role = "storage.stockpile",
                region = rectangle(8, 9, 8, 9, 0) },
        }).reason, "STOCKPILE_ALREADY_EXISTS", "stockpile is singleton")

        local barracksResult = PNC.FacilityService.Create(player, { baseId = base.id,
            definitionId = "farm", expectedRevision = base.revision,
            component = { kind = "region", role = "facility.footprint",
                region = rectangle(0, 6, 3, 8, 0) } })
        T.truthy(barracksResult.ok, "farm creation")
        T.equal(barracksResult.workOrder.operation, "CONSTRUCT",
            "facility creation queues construction")
        T.equal(barracksResult.facility.cachedState, "UNDER_CONSTRUCTION",
            "facility remains unusable during construction")
        local barracks = barracksResult.facility
        T.equal(barracksResult.component, nil,
            "construction does not create functional components")
        T.equal(PNC.FacilityService.SetComponent({}, { facilityId = barracks.id,
            expectedRevision = barracks.revision,
            component = { kind = "region", role = "growing.plot",
                region = rectangle(0, 0, 1, 1, 0) } }).reason,
            "FACILITY_NOT_BUILT", "components stay locked during construction")
        barracks.constructionState = "BUILT"
        PNC.FacilityService.RefreshState(barracks)

        local plot = PNC.FacilityService.SetComponent({}, {
            facilityId = barracks.id, expectedRevision = barracks.revision,
            component = { kind = "region", role = "growing.plot",
                region = rectangle(0, 6, 1, 7, 0) },
        })
        T.truthy(plot.ok, "farm plot assignment")
        if plot.pendingComponent then
            T.truthy(PNC.FacilityService.FinalizeSetComponent(
                barracks.id, plot.pendingComponent),
                "farm plot assignment completes construction")
        end
        T.equal(barracks.cachedState, "OPERATIONAL", "farm state")
        local workTarget = PNC.FacilityService.ResolveWorkTarget(barracks)
        T.truthy(workTarget ~= nil, "farm resolves a valid work target")

        local researchResult = PNC.FacilityService.Create(player, {
            baseId = base.id, definitionId = "research_facility",
            expectedRevision = base.revision,
            component = { kind = "region", role = "facility.footprint",
                region = rectangle(7, 7, 7, 7) },
            nativeBuild = true,
        })
        T.truthy(researchResult.ok,
            "research facility accepts a native table construction footprint")
        local researchFacility = researchResult.facility
        researchFacility.constructionState = "BUILT"
        PNC.FacilityService.RefreshState(researchFacility)
        local researchStation
        for componentId, _ in pairs(researchFacility.componentIds) do
            local component = PNC.SettlementRepository.GetComponent(componentId)
            if component and component.role == "work.research" then
                researchStation = component
            end
        end
        T.equal(researchStation and researchStation.tileCount, 1,
            "native Log Table occupies one fixed tile")
        T.equal(researchStation and researchStation.managedByFacility, true,
            "native Log Table anchor is managed by the facility")
        T.equal(researchFacility.workstationPlacement.entityScript, "Base.Log_Table",
            "native Log Table placement is persisted on the facility")
        T.equal(researchFacility.cachedState, "OPERATIONAL",
            "one Log Table makes all research lanes operational")
        local researchTarget = PNC.FacilityService.ResolveWorkTarget(researchFacility)
        T.equal(researchTarget.role, "work.research",
            "native workstation target keeps its physical work role")
        T.equal(researchTarget.componentId, researchStation.id,
            "native workstation target points to the managed Log Table anchor")
        T.equal(#PNC.FacilityService.ListByCapability(base.id, "work.blueprint"), 1,
            "shared Log Table exposes blueprint activity")
        T.equal(#PNC.FacilityService.ListByCapability(base.id, "work.reverse"), 1,
            "shared Log Table exposes reverse-engineering activity")
        local refreshedResearch = PNC.FacilityService.ListByCapability(
            base.id, "work.research")
        T.equal(#refreshedResearch, 1,
            "native Log Table is independently usable")
        T.equal(researchFacility.cachedState, "OPERATIONAL",
            "completed research facility remains operational")
        local retiredRoomId = "legacy:workshop.room"
        researchFacility.componentIds[retiredRoomId] = true
        PNC.SettlementRepository.State.components[retiredRoomId] = {
            id = retiredRoomId, facilityId = researchFacility.id,
            kind = "region", role = "workshop.room",
            region = rectangle(7, 7, 8, 8),
        }
        PNC.FacilityService.RebuildIndexes()
        T.equal(PNC.SettlementRepository.State.components[retiredRoomId], nil,
            "retired room component is removed from saved settlement state")
        T.equal(researchFacility.componentIds[retiredRoomId], nil,
            "retired room component is removed from its facility")
        local retiredResearchBenchId = "legacy:research.bench"
        researchFacility.componentIds[retiredResearchBenchId] = true
        PNC.SettlementRepository.State.components[retiredResearchBenchId] = {
            id = retiredResearchBenchId, facilityId = researchFacility.id,
            kind = "anchor", role = "work.blueprint", x = 7, y = 7, z = 0,
        }
        PNC.FacilityService.RebuildIndexes()
        T.equal(PNC.SettlementRepository.State.components[retiredResearchBenchId], nil,
            "retired virtual research bench is removed from saved settlement state")
        T.equal(researchFacility.componentIds[retiredResearchBenchId], nil,
            "retired virtual research bench is removed from its facility")

        local farmResult = PNC.FacilityService.Create(player, { baseId = base.id,
            definitionId = "farm", expectedRevision = base.revision,
            component = { kind = "region", role = "facility.footprint",
                region = rectangle(5, 5, 6, 6) } })
        T.truthy(farmResult.ok, "farm creation")
        local farm = farmResult.facility
        farm.constructionState = "BUILT"
        PNC.FacilityService.RefreshState(farm)
        T.equal(#money, 1, "construction no longer consumes player inventory")
        T.equal(stockpileInventory:count("Base.Money"), 1,
            "construction materials remain reserved until work completes")
        T.equal(stockpileCommits, 0, "facility creation does not commit materials")
        T.truthy(PNC.BaseService.Expand({}, { baseId = base.id,
            expectedRevision = base.revision, requestId = "farm_land",
            regionDelta = rectangle(10, 0, 11, 9) }).ok, "farm territory expansion")
        farm.constructionRegion = rectangle(0, 0, 11, 9, 0)
        local plotOne = rectangle(0, 0, 3, 3, 0)
        local plotOrder = PNC.FacilityService.SetComponent({}, { facilityId = farm.id,
            expectedRevision = farm.revision, component = {
                kind = "region", role = "growing.plot", region = plotOne,
            } })
        T.truthy(plotOrder.ok and plotOrder.component, "growing plot assigns immediately")

        local farmComponentId = plotOrder.component.id
        local plotTwo = PNC.FacilityService.SetComponent({}, { facilityId = farm.id,
            expectedRevision = farm.revision, component = {
                kind = "region", role = "growing.plot", region = rectangle(4, 0, 7, 3, 0),
            } })
        T.truthy(plotTwo.ok, "second growing plot fits level one slots")
        T.equal(PNC.FacilityService.SetComponent({}, { facilityId = farm.id,
            expectedRevision = farm.revision, component = {
                kind = "region", role = "growing.plot", region = rectangle(8, 0, 11, 3, 0),
            } }).reason, "FACILITY_COMPONENT_LIMIT", "farm level plot slots")
        T.equal(PNC.FacilityService.SetComponent({}, { facilityId = farm.id,
            expectedRevision = farm.revision, component = {
                id = farmComponentId, kind = "region", role = "growing.plot",
                region = rectangle(0, 0, 4, 3, 0),
            } }).reason, "GROWING_PLOT_WIDTH_LIMIT", "plot width limit")
        T.truthy(PNC.FacilityService.Upgrade({}, { facilityId = farm.id,
            expectedRevision = farm.revision }).ok, "farm level two queued")
        T.truthy(PNC.FacilityService.FinalizeUpgrade(farm.id, 2),
            "farm level two completed")
        T.truthy(PNC.FacilityService.SetComponent({}, { facilityId = farm.id,
            expectedRevision = farm.revision, component = {
                id = farmComponentId, kind = "region", role = "growing.plot",
                region = rectangle(0, 0, 3, 3, 0),
            } }).ok, "growing plot edits without reconstruction")
        T.equal(farm.constructionState, "BUILT",
            "growing plot edits do not create construction work")
        T.equal(PNC.SettlementRepository.GetComponent(farmComponentId).tileCount, 16,
            "growing plot edit commits immediately")
        T.equal(farm.constructionState, "BUILT",
            "completed zone reconstruction unlocks facility")

        local activity = PNC.BaseZoneActivityService.AcquireSleep(
            { id = "npc_test", x = 5, y = 5, z = 0 }, base, { abstract = true })
        T.truthy(activity and activity.ok and activity.target, "base zone sleep activity")
        if activity.reservationId then
            T.truthy(PNC.FacilityReservations.Complete(activity.reservationId),
                "reservation completion")
        end

        local stockpile = PNC.StockpileAccessService.Create({}, { baseId = base.id,
            expectedRevision = base.revision, x = 1, y = 1, z = 0, storageId = "storage_test" })
        T.truthy(stockpile.ok, "stockpile access node")
        T.equal(PNC.StockpileAccessService.HasArrived(stockpile.node, 2, 1, 0), true,
            "radius arrival")

        local before = base.revision
        T.equal(PNC.BaseService.Expand({}, { baseId = base.id,
            expectedRevision = before - 1, requestId = "stale",
            regionDelta = rectangle(10, 5, 10, 5) }).reason,
            "REVISION_CONFLICT", "optimistic revision")
        T.equal(base.revision, before, "rejected edit is atomic")

        local persisted = PNC.SettlementRepository.Export()
        T.equal(persisted.schemaVersion, 1, "persistence schema")
        T.equal(persisted.facilities[barracks.id].cachedState, nil,
            "derived facility state is not persisted")
        T.equal(persisted.components[farmComponentId].tileCount, nil,
            "derived tile count is not persisted")
        T.equal(persisted.reservations, nil, "reservations are runtime only")
        T.truthy(PNC.SettlementRepository.Save(), "settlement state saves to ModStorage")
        T.truthy(PNC.Storage.Read(PNC.SettlementRepository.MODDATA_KEY)
            .bases[base.id], "saved ModStorage contains base")
        PNC.SettlementRepository.State = {
            schemaVersion = 1, bases = {}, facilities = {}, components = {},
            stockpileNodes = {}, zones = {},
        }
        PNC.SettlementRepository.Loaded = false
        T.truthy(PNC.SettlementRepository.Load(true), "settlement state reloads")
        T.truthy(PNC.SettlementRepository.GetBase(base.id),
            "base survives a simulated restart")
        T.truthy(PNC.SettlementRepository.Import(persisted), "persistence reload")
        PNC.FacilityService.RebuildIndexes()
        T.equal(PNC.SettlementRepository.GetFacility(barracks.id).cachedState,
            "OPERATIONAL", "derived state rebuilt after load")
    end)

    T.test("settlement_layout_overlay", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local tickCallback
        local resetCallback
        Events = {
            OnPreUIDraw = { Add = function() end },
            OnTick = { Add = function(callback) tickCallback = callback end },
            OnMainMenuEnter = { Add = function(callback) resetCallback = callback end },
        }

        local Overlay = require "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay"
        local region = { levels = { [0] = { rows = { [4] = { 2, 5 } } } } }
        local layers = Overlay.BuildLayers({
            id = "base_a", geometry = { region = region },
            facilities = {{
                id = "facility_a", definitionId = "farm",
                constructionState = "BUILT", components = {
                    { id = "field_a", kind = "region", role = "growing.plot",
                        region = region },
                    { id = "anchor_a", kind = "anchor", role = "work.anchor",
                        x = 3, y = 4, z = 0 },
                },
            }},
            stockpileNodes = {{ id = "stock_a", x = 4, y = 4, z = 0 }},
        }, true)

        T.equal(#layers, 4, "base, facility, anchor, and stockpile layers")
        T.equal(layers[2].componentId, "field_a", "component identity retained")
        T.equal(layers[3].region.levels[0].rows[4][1], 3, "anchor tile region")
        T.equal(layers[4].kind, "stockpile", "stockpile overlay kind")
        T.equal(layers[1].color.a < layers[2].color.a, true,
            "base territory is less distracting than built rooms")
        T.equal(layers[2].color.g < layers[3].color.g, true,
            "built room is darker than its anchor component")
        T.equal(layers[2].color.a > layers[1].color.a, true,
            "built room remains lightly more opaque than home territory")

        local markers = Overlay.BuildMarkers({
            facilities = {{
                id = "facility_a", definitionId = "farm",
                constructionRegion = region,
                components = {
                    { id = "field_a", kind = "region", role = "growing.plot",
                        region = region },
                    { id = "anchor_a", kind = "anchor", role = "work.research",
                        x = 3, y = 4, z = 0 },
                },
            }},
            stockpileNodes = {{ id = "stock_a", x = 4, y = 4, z = 0 }},
        })
        T.equal(#markers, 3, "room, anchor, and stockpile markers")
        T.equal(markers[1].kind, "room", "room marker kind")
        T.equal(markers[1].x, 4, "room marker dynamic horizontal center")
        T.equal(markers[1].y, 4.5, "room marker dynamic vertical center")
        T.equal(markers[2].role, "work.research", "component marker role")
        T.equal(markers[1].tileScale, 1, "room marker fills one tile")
        T.equal(markers[2].tileScale, 1, "component marker fills one tile")

        local stockpileMarkers = Overlay.BuildMarkers({ facilities = {{
            id = "stockpile_1", definitionId = "stockpile", level = 1,
            constructionRegion = region, components = {{
                id = "stockpile_zone", kind = "region", role = "work.zone",
                region = region,
            }},
        }} })
        T.equal(stockpileMarkers[1].label, "Stockpile Lv 1",
            "stockpile marker includes its storage level")

        local workRegion = { levels = { [0] = { rows = { [6] = { 6, 6 } } } } }
        local zonedSettlement = { facilities = {
            { id = "forge_1", definitionId = "forge", workZoneEnabled = true,
                constructionRegion = workRegion,
                components = {{ id = "zone_1", kind = "region", role = "work.zone",
                    region = workRegion }} },
            { id = "forge_2", definitionId = "forge", workZoneEnabled = true,
                constructionRegion = workRegion,
                components = {{ id = "zone_2", kind = "region", role = "work.zone",
                    region = workRegion }} },
        } }
        local workLayers = Overlay.BuildLayers(zonedSettlement, false)
        T.equal(#workLayers, 2, "each facility exposes its work-zone overlay")
        T.equal(workLayers[1].kind, "work_zone", "work-zone layer kind")
        T.equal(workLayers[1].color.a < 0.30, true,
            "work-zone highlight stays translucent over the native workstation")
        local workMarkers = Overlay.BuildMarkers(zonedSettlement)
        T.equal(#workMarkers, 2, "each facility exposes a work-zone marker")
        T.equal(workMarkers[1].label, "Worker Standing Area - Forge #1",
            "first work-zone marker identifies its labor spot")
        T.equal(workMarkers[2].label, "Worker Standing Area - Forge #2",
            "second work-zone marker identifies its labor spot")

        local bedroomRegion = { levels = { [0] = { rows = {
            [10] = { 10, 14 }, [11] = { 10, 14 },
        } } } }
        local bedroomLayers = Overlay.BuildLayers({ facilities = {{
            id = "bedroom_1", definitionId = "bedroom", zoneOverlay = true,
            constructionState = "BUILT", constructionRegion = bedroomRegion,
            workZoneEnabled = false,
            components = {{ id = "bedroom_work_zone", kind = "region",
                role = "work.zone", region = {
                    levels = { [0] = { rows = { [10] = { 10, 10 } } } },
                } }},
        }} }, false)
        T.equal(#bedroomLayers, 1,
            "zone-backed bedroom exposes only its room layer")
        T.equal(bedroomLayers[1].kind, "facility_zone",
            "bedroom footprint uses the reusable facility-zone layer")
        T.equal(bedroomLayers[1].hoverOnly, false,
            "bedroom zone is visible without hovering")
        T.equal(bedroomLayers[1].color.r > 0.40, true,
            "bedroom zone keeps its dedicated color visible")
        local bedroomMarkers = Overlay.BuildMarkers({ facilities = {{
            id = "bedroom_1", definitionId = "bedroom", zoneOverlay = true,
            constructionRegion = bedroomRegion,
            workZoneEnabled = false,
            components = {{ id = "bedroom_work_zone", kind = "region",
                role = "work.zone", region = bedroomRegion }},
        }} })
        T.equal(#bedroomMarkers, 1,
            "zone-backed bedroom exposes only its room marker")
        T.equal(bedroomMarkers[1].kind, "room",
            "bedroom footprint gets a room marker")

        local constructionLayers = Overlay.BuildLayers({ facilities = {{
            id = "facility_building", definitionId = "research_facility",
            constructionState = "UNDER_CONSTRUCTION",
            constructionRegion = region, components = {},
        }} }, false)
        T.equal(#constructionLayers, 1, "construction footprint layer")
        T.equal(constructionLayers[1].color.r, 1,
            "active construction uses its dynamic state color")

        local renderedIcons = 0
        local renderedIconSizes = {}
        local renderedAreas = 0
        local hoverLabel
        ISUIElement = {}
        function ISUIElement:new(x, y, width, height)
            return {
                x = x, y = y, width = width, height = height,
                initialise = function() end,
                setCapture = function() end,
                setX = function(self, value) self.x = value end,
                setY = function(self, value) self.y = value end,
                setWidth = function(self, value) self.width = value end,
                setHeight = function(self, value) self.height = value end,
                drawTextureScaledAspect = function(_, _, _, _, width, height)
                    renderedIcons = renderedIcons + 1
                    renderedIconSizes[#renderedIconSizes + 1] = {
                        width = width, height = height,
                    }
                end,
                drawText = function(_, text)
                    hoverLabel = text
                end,
            }
        end
        getSpecificPlayer = function()
            return { getPlayerNum = function() return 0 end }
        end
        getPlayerScreenLeft = function() return 0 end
        getPlayerScreenTop = function() return 0 end
        getPlayerScreenWidth = function() return 1280 end
        getPlayerScreenHeight = function() return 720 end
        isoToScreenX = function(_, x) return x * 20 end
        isoToScreenY = function(_, _, y) return y * 20 end
        getTexture = function(path) return { path = path } end
        addAreaHighlightForPlayer = function()
            renderedAreas = renderedAreas + 1
        end
        Overlay.SetSettlement({
            id = "base_a", geometry = { region = region },
            facilities = {{
                id = "facility_a", definitionId = "farm",
                constructionState = "BUILT", constructionRegion = region,
                components = {
                    { id = "field_a", kind = "region", role = "growing.plot",
                        region = region },
                    { id = "anchor_a", kind = "anchor", role = "work.research",
                        x = 3, y = 4, z = 0 },
                },
            }},
            stockpileNodes = {{ id = "stock_a", x = 4, y = 4, z = 0 }},
        })
        Overlay.SetEnabled(true)
        Overlay.Render()
        T.equal(renderedAreas, 3, "room areas stay hidden until their icon is hovered")
        T.equal(renderedIcons, 0, "overlay uses ground highlights without icons")
        for _, size in ipairs(renderedIconSizes) do
            T.equal(size.width, 40, "overlay icon tracks full projected tile width")
            T.equal(size.height, 40, "overlay icon remains square")
        end

        getMouseX = function() return 80 end
        getMouseY = function() return 90 end
        Overlay.Render()
        T.equal(renderedAreas, 7, "hovering a room icon reveals its room area")
        T.equal(hoverLabel, "Farm", "hovering a room icon shows its facility name")

        local groundMarkers = Overlay.BuildMarkers({ facilities = {{
            id = "forge_1", definitionId = "forge", constructionRegion = region,
            components = {
                { id = "station_1", kind = "anchor", role = "work.craft",
                    managedByFacility = true, x = 3, y = 4, z = 0 },
                { id = "zone_1", kind = "region", role = "work.zone",
                    region = region },
            },
        }} })
        T.equal(groundMarkers[1].texturePath, nil,
            "workstation marker has no image")
        T.equal(groundMarkers[2].texturePath, nil,
            "work-zone marker has no image and remains a ground spot")

        local resetSettlement = { id = "base_reset", revision = 4,
            geometry = { region = region }, facilities = {}, stockpileNodes = {
                { id = "stock_reset", x = 4, y = 4, z = 0 },
            } }
        PNC.Network = { ClientState = {
            colonyManagement = { settlement = resetSettlement },
            colonyManagementRevision = 10,
        } }
        Overlay.SetSettlement(resetSettlement)
        Overlay.SetEnabled(true)
        T.truthy(resetCallback, "overlay installs a reset callback")
        T.truthy(tickCallback, "overlay installs a snapshot sync tick")
        resetCallback()
        T.falsy(Overlay.IsEnabled(), "reset temporarily hides the old overlay")
        tickCallback()
        T.falsy(Overlay.IsEnabled(), "stale snapshot does not restore the overlay")
        PNC.Network.ClientState.colonyManagementRevision = 11
        tickCallback()
        T.truthy(Overlay.IsEnabled(), "fresh snapshot restores the previous overlay state")
        T.equal(Overlay.settlementId, "base_reset",
            "fresh snapshot rebuilds the settlement overlay")
    end)

    T.test("settlement_tab_overlay_button", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getText = function(key) return key end

        local styled
        PsychopatzCore = { UI = {
            SetButtonVariant = function(button, variant)
                styled = { button = button, variant = variant }
            end,
        } }
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_Actions"
        ] = function() return {
            Handle = function() return true end,
            NextAnchorRole = function() return "work.craft" end,
            AnchorAssignLabel = function() return "ASSIGN CRAFT TABLE" end,
            AreaRole = function() return "workshop.room" end,
        } end
        local browserRebuilt = false
        local selectedFacility
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FacilityBrowser"
        ] = function() return {
            Rebuild = function() browserRebuilt = true end,
            GetSelected = function() return selectedFacility end,
        } end
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay"
        ] = function()
            return {
                SetSettlement = function() end,
                IsEnabled = function() return true end,
            }
        end

        PNC = { FacilityDefinitions = { Get = function() end } }
        local BaseTab = require(
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_Tab"
        )
        local title
        local overlayButton = { setTitle = function(_, value) title = value end }
        local window = {
            baseControls = { overlay = overlayButton },
            baseContextControls = {},
        }

        T.equal(BaseTab.Rebuild(window, { settlement = { facilities = {} } }), true,
            "base tab rebuild")
        T.equal(title, "HIDE BASE LAYOUT", "enabled overlay title")
        T.equal(styled.button, overlayButton, "overlay button styling target")
        T.equal(styled.variant, "warning", "enabled overlay style")
        T.equal(browserRebuilt, true, "facility browser rebuild")

        local function control(id)
            return { internal = id, setVisible = function(self, visible)
                self.visible = visible
            end, setTitle = function(self, value) self.title = value end }
        end
        local upgrade, cancel, destroy = control("facility_upgrade"),
            control("facility_cancel_construction"), control("facility_destroy")
        window.tab = "base"
        window.baseContextControls = { upgrade, cancel, destroy }
        selectedFacility = { constructionState = "UNDER_CONSTRUCTION",
            constructionWorkOrderId = "work:1" }
        BaseTab.UpdateContextControls(window)
        T.equal(upgrade.visible, false, "upgrade hidden before building completes")
        T.equal(cancel.visible, true, "cancel construction is available before completion")
        T.equal(destroy.visible, false, "deconstruction is hidden before completion")
        selectedFacility.constructionState = "BUILT"
        BaseTab.UpdateContextControls(window)
        T.equal(upgrade.visible, true, "upgrade unlocks after construction")
    end)

    T.test("sleep_nightcamp_combat", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "shared" },
        })

        local now = 50000
        local worldHours = 23.0

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Distance = function(x1, y1, x2, y2)
                    local dx = (x2 or 0) - (x1 or 0)
                    local dy = (y2 or 0) - (y1 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = { PRESENCE_LIVE = "live" },
            SleepRuntime = { SurfaceOccupants = {}, LiveObjects = {} },
        }

        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end

        local function makeDir(name) return { _name = name } end
        IsoDirections = {
            N = makeDir("N"), S = makeDir("S"), E = makeDir("E"), W = makeDir("W"),
            fromString = function(s) return IsoDirections[s] end,
        }

        ZombieIdleState = { instance = function() return "IDLE_STATE" end }

        -- 1. Unified IsSleeping recognizes roamAmbient sleepers
        PNC.LiveBodyControl = { Internal = {} }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Presentation.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Posture.lua")

        local roamSleeper = {
            id = "roam_1",
            alive = true,
            presenceState = "live",
            runtime = {
                roamAmbient = {
                    action = "sleep",
                    sleepSurfaceEntered = true,
                    phase = "SLEEPING",
                },
            },
        }
        T.truthy(PNC.LiveBodyControl.IsSleeping(roamSleeper),
            "IsSleeping recognizes roamAmbient sleepers")
        T.equal(PNC.LiveBodyControl.GetPosture(roamSleeper, nil), "SLEEPING",
            "roamAmbient sleeper resolves to SLEEPING posture")
        T.truthy(PNC.LiveBodyControl.IsBodyRotationLocked(roamSleeper, nil),
            "roamAmbient sleeper locks body rotation")

        -- 2. PrepareSleepSurface sets setOnBed(true), respects N facing, never fires EventSitOnFurniture
        PNC.FacilityJobsBehaviorInternal = {}
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Helpers.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Sleep.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_SleepPlacement.lua")

        local bedObj = { setSatChair = function() end }
        PNC.FacilityJobsBehaviorInternal.LiveSleepObject = function() return bedObj end

        local eventsFired = {}
        local bodyState = { onBed = false, facing = nil, bed = nil }
        local sleepBody = {
            getX = function() return 10.5 end,
            getY = function() return 20.5 end,
            getZ = function() return 0 end,
            setOnFloor = function() end,
            setSitOnGround = function() end,
            setSittingOnFurniture = function() end,
            setSitOnFurnitureObject = function() end,
            setSitOnFurnitureDirection = function() end,
            setForwardIsoDirection = function(_, d) bodyState.facing = d end,
            setOnBed = function(_, v) bodyState.onBed = v end,
            setIsResting = function() end,
            setBed = function(_, b) bodyState.bed = b end,
            setVariable = function() end,
            clearVariable = function() end,
            reportEvent = function(_, ev) eventsFired[#eventsFired + 1] = ev end,
        }

        local sleepRuntime = {
            capability = "sleep",
            sleepSurface = "bed",
            resourceKey = "bed:10:20:0",
            sleepFacing = "N",
            sleepAxis = "y",
        }
        local okPrep = PNC.FacilityJobsBehaviorInternal.PrepareSleepSurface(
            roamSleeper, sleepBody, sleepRuntime, sleepRuntime)
        T.truthy(okPrep, "PrepareSleepSurface succeeds on bed")
        T.truthy(bodyState.onBed, "PrepareSleepSurface sets setOnBed(true)")
        T.equal(bodyState.facing, IsoDirections.N,
            "PrepareSleepSurface respects sleepFacing N instead of forcing S")
        T.equal(#eventsFired, 0,
            "PrepareSleepSurface does not fire EventSitOnFurniture on a bed")

        -- 3. Combat-wake fast-path exits in 1 tick even when attacker occupies bedside square
        local attacker = { id = "zombie_attacker" }
        local squares = {}
        local function makeSq(x, y, z, opts)
            opts = opts or {}
            local sq = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isSolid = function() return opts.solid == true end,
                isSolidTrans = function() return false end,
                haveFire = function() return false end,
                isOutside = function() return opts.outside ~= false end,
                getBuilding = function() return opts.building end,
                getCampfire = function() return opts.campfire end,
                isFree = function() return opts.occupied ~= true and opts.solid ~= true end,
                getMovingObjects = function()
                    local list = opts.occupied and { attacker } or {}
                    return {
                        size = function() return #list end,
                        get = function(_, idx) return list[idx + 1] end,
                    }
                end,
            }
            squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)] = sq
            return sq
        end

        makeSq(10, 20, 0, { solid = true })
        makeSq(11, 20, 0, { occupied = true }) -- Attacker standing on approach square!
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end

        local normalExit = PNC.FacilityJobsBehaviorInternal.FindSleepExit(
            roamSleeper, sleepBody, { approachPosition = { x = 11.5, y = 20.5, z = 0 } }, nil)
        T.falsy(normalExit, "normal sleep exit avoids occupied square")

        local emergencyExit = PNC.FacilityJobsBehaviorInternal.FindSleepExit(
            roamSleeper, sleepBody, { approachPosition = { x = 11.5, y = 20.5, z = 0 } },
            nil, { emergency = true })
        T.truthy(emergencyExit, "combat emergency sleep exit succeeds even when bedside square is occupied")
        T.near(emergencyExit.x, 11.5, 0.01, "emergency exit picks bedside square")

        -- 4. NightCampService: Indoor bedroom preference + O(1) cache
        local addedCampfires = 0
        local removedCampfires = 0
        local liveCampfires = {}

        SCampfireSystem = {
            instance = {
                getLuaObjectOnSquare = function(_, sq)
                    return liveCampfires[tostring(sq:getX()) .. ":" .. tostring(sq:getY())]
                end,
                addCampfire = function(_, sq)
                    addedCampfires = addedCampfires + 1
                    local md = {}
                    local iso = { getModData = function() return md end }
                    local luaObj = {
                        fuel = 0, lit = false,
                        addFuel = function(self, f) self.fuel = f end,
                        lightFire = function(self) self.lit = true end,
                        saveData = function() end,
                        getIsoObject = function() return iso end,
                    }
                    liveCampfires[tostring(sq:getX()) .. ":" .. tostring(sq:getY())] = luaObj
                    return luaObj
                end,
                removeCampfire = function(_, luaObj)
                    removedCampfires = removedCampfires + 1
                    for k, v in pairs(liveCampfires) do
                        if v == luaObj then liveCampfires[k] = nil end
                    end
                end,
            },
        }

        local NightCamp = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_NightCampService.lua")
        NightCamp.Reset()

        local roomCalls = 0
        local fakeBuilding = {
            getDef = function()
                return {
                    getID = function() return 42 end,
                    getRooms = function()
                        roomCalls = roomCalls + 1
                        local list = {
                            { getName = function() return "kitchen" end, getX = function() return 30 end, getY = function() return 30 end, getW = function() return 2 end, getH = function() return 2 end, getZ = function() return 0 end },
                            { getName = function() return "bedroom" end, getX = function() return 35 end, getY = function() return 35 end, getW = function() return 2 end, getH = function() return 2 end, getZ = function() return 0 end },
                        }
                        return {
                            size = function() return #list end,
                            get = function(_, idx) return list[idx + 1] end,
                        }
                    end,
                }
            end,
        }
        makeSq(31, 31, 0, { outside = false, building = fakeBuilding })
        makeSq(35, 35, 0, { outside = false, building = fakeBuilding })
        makeSq(36, 35, 0, { outside = false, building = fakeBuilding })
        makeSq(35, 36, 0, { outside = false, building = fakeBuilding })
        makeSq(36, 36, 0, { outside = false, building = fakeBuilding })

        local indoorBody = { getX = function() return 31.5 end, getY = function() return 31.5 end, getZ = function() return 0 end }
        local indoorRec1 = { id = "in_1", identitySeed = 1 }
        local indoorRec2 = { id = "in_2", identitySeed = 2 }

        local inCand1 = NightCamp.ResolveNightCandidate(indoorRec1, indoorBody, { wakeAt = 30 }, now)
        local inCand2 = NightCamp.ResolveNightCandidate(indoorRec2, indoorBody, { wakeAt = 30 }, now)
        T.truthy(inCand1, "indoor NPC resolves a night room spot")
        T.truthy(inCand1.target.x >= 35 and inCand1.target.y >= 35,
            "indoor NPC prefers bedroom over kitchen")
        T.truthy(inCand2, "second indoor NPC resolves a night room spot")
        T.equal(roomCalls, 1, "building room scan is cached O(1) across group members")

        -- 5. NightCampService: Outdoor group shares 1 temporary campfire + 1 awake sentry + clean removal
        for x = 48, 56 do
            for y = 48, 56 do
                makeSq(x, y, 0, { outside = true })
            end
        end
        local outBody = { getX = function() return 52.5 end, getY = function() return 52.5 end, getZ = function() return 0 end }
        local campRec1 = { id = "bandit_1", factionID = "bandits_alpha" }
        local campRec2 = { id = "bandit_2", factionID = "bandits_alpha" }

        local outCand1 = NightCamp.ResolveNightCandidate(campRec1, outBody, { wakeAt = 30 }, now)
        T.truthy(outCand1, "outdoor group builder resolves campfire build spot")
        local gCamp
        for _, camp in pairs(NightCamp.GroupCamps or {}) do
            gCamp = camp
            break
        end
        T.truthy(gCamp, "outdoor group creates a shared group camp")
        NightCamp.CommitTemporaryCampfire(gCamp, now)
        outCand1 = NightCamp.ResolveNightCandidate(campRec1, outBody, { wakeAt = 30 }, now)
        local outCand2 = NightCamp.ResolveNightCandidate(campRec2, outBody, { wakeAt = 30 }, now)

        T.truthy(outCand1 and outCand2, "outdoor group members both resolve camp spots")
        T.equal(addedCampfires, 1, "outdoor group shares a single temporary SCampfireSystem campfire")
        local sentryCand = outCand1.role == "sentry" and outCand1 or outCand2
        local sleeperCand = outCand1.role == "sleeper" and outCand1 or outCand2
        T.equal(sleeperCand.role, "sleeper", "one outdoor member sleeps")
        T.equal(sentryCand.role, "sentry", "one outdoor member becomes awake campfire sentry")
        T.equal(sentryCand.target.sceneId, "ambient.roam.camp.sentry",
            "sentry uses ambient.roam.camp.sentry scene")
        T.equal(sleeperCand.target.sceneId, "ambient.roam.sleep.floor",
            "sleeper uses ambient.roam.sleep.floor scene")

        -- Release all members -> temporary campfire is removed immediately (zero clutter/bloat)
        NightCamp.ReleaseMember(campRec1)
        T.equal(removedCampfires, 0, "campfire stays while sentry is still at camp")
        NightCamp.ReleaseMember(campRec2)
        T.equal(removedCampfires, 1, "temporary campfire is removed once last member leaves")
        T.equal(NightCamp.TempCampfireCount, 0, "TempCampfireCount returns to 0")
    end)

    T.test("stockpile_access_target", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local zone = { geometry = { id = "base-zone" } }
        local base = {
            id = "base:1", baseZoneId = "zone:1",
            stockpileNodeIds = {}, facilityIds = { ["facility:1"] = true },
        }
        local storedNodes = {}
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { get = function(id) return id == "zone:1" and zone or nil end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(_, x, y)
                    return x >= 0 and x <= 20 and y >= 0 and y <= 20
                end,
                containsPoint = function(_, x, y, z)
                    return z == 0 and x >= 0 and x <= 20 and y >= 0 and y <= 20
                end,
            }
        end

        local blockedX, blockedY = 10, 10
        local square = {
            isSolid = function() return false end,
            isSolidTrans = function() return false end,
            isFree = function(_, ignore) return ignore == false end,
        }
        getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    return x >= 9 and x <= 12 and y >= 9 and y <= 12
                        and square or nil
                end,
            }
        end

        PNC = {
            BaseService = {
                Get = function(id) return id == "base:1" and base or nil end,
            },
            SettlementRepository = {
                GetComponent = function(id)
                    return id == "component:stockpile" and {
                        role = "storage.stockpile",
                        region = { levels = { [0] = { rows = { [10] = { 10, 10 } } } } },
                    } or nil
                end,
                GetFacility = function(id)
                    return id == "facility:1" and {
                        id = "facility:1", definitionId = "stockpile",
                        constructionState = "BUILT",
                        componentIds = { ["component:stockpile"] = true },
                    } or nil
                end,
                GetStockpileNode = function(id) return storedNodes[id] end,
            },
            PathService = {
                Internal = {
                    isSquareWalkable = function(x, y)
                        return not (x == blockedX and y == blockedY)
                    end,
                },
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_StockpileAccessService.lua")

        local access = Service.FindNearest("base:1", 0, 0, 0, {
            requireLoaded = true,
        })
        T.truthy(access, "a loaded stockpile access point is found")
        T.equal(access.facilityId, "facility:1", "facility supplies the access point")
        T.equal(access.x, 9, "blocked stockpile tile uses an adjacent access x")
        T.equal(access.y, 10, "adjacent access remains aligned with the stockpile")

        local unloadedCell = getCell
        getCell = function() return { getGridSquare = function() return nil end } end
        T.falsy(Service.FindNearest("base:1", 0, 0, 0, {
            requireLoaded = true,
        }), "live work does not target an unloaded stockpile")
        getCell = unloadedCell

        -- Equal-distance stored nodes must resolve deterministically. This matters
        -- because the selected node becomes the durable home/facing anchor.
        storedNodes["node-z"] = { id = "node-z", baseId = "base:1",
            x = 5, y = 5, z = 0, radius = 2 }
        storedNodes["node-a"] = { id = "node-a", baseId = "base:1",
            x = 5, y = 5, z = 0, radius = 2 }
        base.stockpileNodeIds = { ["node-z"] = true, ["node-a"] = true }
        local tied = Service.FindNearest("base:1", 5, 5, 0)
        T.truthy(tied, "equal-distance stored access nodes resolve")
        T.equal(tied.id, "node-a",
            "equal-distance home access selection uses a stable node id tie-break")
    end)
end)

return T.finish("settlement_facilities.settlement_facilities_delta")
