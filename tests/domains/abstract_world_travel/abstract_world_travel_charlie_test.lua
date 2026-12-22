-- Consolidated ProjectHoomans domain test suite: abstract_world_travel/abstract_world_travel_charlie (4 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("abstract_world_travel.abstract_world_travel_charlie", function()
    T.test("world_discovery_arrival", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/WorldDiscovery/")
        local PROXIMITY = ROOT .. "PNC_WorldDiscovery_Proximity.lua"

        local player = {
            x = 100,
            y = 100,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
        }
        local records = {
            npc_one = { id = "npc_one", alive = true,
                presenceState = "abstract", x = 0, y = 0, z = 0 },
            npc_two = { id = "npc_two", alive = true,
                presenceState = "abstract", x = 0, y = 0, z = 0 },
        }
        local group = {
            id = "group_one",
            memberIds = { "npc_one", "npc_two" },
            location = { x = 100, y = 100, z = 0 },
        }
        local playerRecord = {
            entities = { mobile_group = {} },
        }
        local saved = 0
        local sent = 0
        local synced = 0
        local materialized = 0

        isServer = function() return false end
        getSpecificPlayer = function() return player end
        Events = {
            OnTick = { Add = function(callback) _G.discoveryTick = callback end },
        }

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return 1000 end,
                LogInfo = function() end,
            },
            WorldDiscoveryTypes = {
                KIND_SETTLEMENT = "settlement",
                KIND_MOBILE_GROUP = "mobile_group",
                PHASE_LOCATED = 2,
                ARRIVAL_UNCHECKED = "unchecked",
                ARRIVAL_SEARCHED = "searched",
                PRESENCE_UNKNOWN = "unknown",
                PRESENCE_PRESENT = "present",
                PRESENCE_ABSENT = "absent",
                ArrivalState = function(value)
                    return value == "searched" and "searched" or "unchecked"
                end,
            },
            WorldDiscovery = {
                Internal = {
                    CharacterUUID = function() return "character:test" end,
                    PlayerRecord = function() return playerRecord end,
                    DistanceSquared = function(currentPlayer, entity)
                        local dx = currentPlayer:getX() - entity.x
                        local dy = currentPlayer:getY() - entity.y
                        return dx * dx + dy * dy
                    end,
                },
                ProximityStateByPlayer = {},
                LastProximityScanAt = {},
                PROXIMITY_SCAN_MS = 2000,
                PROXIMITY_SLICE_MS = 100,
                PROXIMITY_SCAN_BUDGET = 24,
                SETTLEMENT_DISCOVERY_RANGE = 40,
                MOBILE_GROUP_DISCOVERY_RANGE = 30,
                GetCachedWorldEntities = function() return {
                    { entityID = "group_one", kind = "mobile_group",
                        x = 100, y = 100, z = 0 },
                } end,
                SetResolvedPhase = function(_, entity)
                    playerRecord.entities.mobile_group[entity.entityID] = {
                        entityID = entity.entityID,
                        phase = 2,
                        arrivalState = "unchecked",
                    }
                    return playerRecord.entities.mobile_group[entity.entityID],
                        "advanced"
                end,
                MarkArrived = function(_, entity, presence)
                    local entry = playerRecord.entities.mobile_group[entity.entityID]
                    entry.arrivalState = "searched"
                    entry.presenceStatus = presence
                    return entry, "advanced"
                end,
                BuildSnapshot = function(_, result)
                    return { state = "known", result = result, entities = {} }
                end,
                Save = function() saved = saved + 1 end,
                ResolvePhysicalPresence = nil,
            },
            AbstractGroups = {
                Get = function() return group end,
                SynchronizeMembersAtLocation = function()
                    synced = synced + 1
                    for _, record in pairs(records) do
                        record.x, record.y, record.z = 100, 100, 0
                    end
                end,
            },
            Registry = {
                Get = function(id) return records[id] end,
                GetLiveZombie = function() return nil end,
            },
            Presence = {
                Materialize = function(record)
                    materialized = materialized + 1
                    record.presenceState = "live"
                    return true
                end,
            },
            Network = {
                SendWorldDiscovery = function() sent = sent + 1 end,
            },
        }

        T.load(PROXIMITY)
        local Discovery = PNC.WorldDiscovery
        local Types = PNC.WorldDiscoveryTypes

        local presence = Discovery.ResolvePhysicalPresence(player, {
            entityID = "group_one", kind = Types.KIND_MOBILE_GROUP,
            x = 100, y = 100, z = 0,
        })
        T.equal(presence, Types.PRESENCE_PRESENT,
            "arrival materializes an abstract mobile group when its site is reached")
        T.equal(synced, 1,
            "arrival synchronizes abstract member positions before materialization")
        T.equal(materialized, 2,
            "arrival materializes each available mobile member")

        Discovery.UpdateProximity()
        T.equal(playerRecord.entities.mobile_group.group_one.arrivalState,
            Types.ARRIVAL_SEARCHED,
            "proximity stores the searched state separately from discovery phase")
        T.equal(playerRecord.entities.mobile_group.group_one.presenceStatus,
            Types.PRESENCE_PRESENT,
            "proximity stores successful physical presence")
        T.equal(saved, 1, "proximity batches arrival persistence")
        T.equal(sent, 1, "proximity sends the updated discovery snapshot")
    end)

    T.test("world_discovery_debug_map", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        local ROOT = T.path("ProjectHoomans", "root", "")
        local MENU = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapHoomansMenu.lua"

        ISPanel = {}
        function ISPanel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end
        function ISPanel:new(x, y, width, height)
            local panel = { x = x, y = y, width = width, height = height,
                children = {}, visible = true }
            setmetatable(panel, { __index = self })
            return panel
        end
        function ISPanel:initialise() end
        function ISPanel:createChildren() end
        function ISPanel:instantiate() self:createChildren() end
        function ISPanel:addChild(child) self.children[#self.children + 1] = child end
        function ISPanel:addToUIManager() end
        function ISPanel:removeFromUIManager() end
        function ISPanel:bringToTop() end
        function ISPanel:setAlwaysOnTop() end
        function ISPanel:setCapture() end
        function ISPanel:setVisible(value) self.visible = value end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = { x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick, visible = true }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setTitle(value) self.title = value end
        function ISButton:setX(value) self.x = value end
        function ISButton:setY(value) self.y = value end
        function ISButton:setHeight(value) self.height = value end
        function ISButton:setVisible(value) self.visible = value end

        local originalCalls = 0
        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, height = 32 }
            end,
            prerender = function() end,
            onRightMouseUp = function()
                originalCalls = originalCalls + 1
                return "vanilla"
            end,
        }
        ISContextMenu = {}
        function ISContextMenu.get()
            return { addOption = function() end }
        end
        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["ISUI/ISContextMenu"] = function() return ISContextMenu end

        local requests = {}
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        ] = function()
            return { InvalidateCache = function() end }
        end
        PNC = {
            Client = {
                CanUseDebug = function() return true end,
                RequestWorldDiscovery = function(action, args)
                    requests[#requests + 1] = { action = action, args = args }
                    return true
                end,
                RequestCommunityDebug = function() return true end,
                RequestDirectorDebug = function() return true end,
            },
        }
        PsychopatzCore = {
            DebugHub = {
                tools = {},
            },
        }
        isDebugEnabled = function() return true end
        getText = function(key) return key end
        getCore = function()
            return { getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end }
        end

        T.load(MENU)
        T.load(ROOT .. "client/PNC/UI/Map/PNC_MapRawEntityDebug.lua")
        local debugTools = PsychopatzCore.DebugHub.tools
        local map = { children = {}, addChild = ISPanel.addChild }
        setmetatable(map, { __index = ISWorldMap })
        map:createChildren()

        T.equal(map:onRightMouseUp(10, 20), "vanilla",
            "PNC discovery debug leaves the vanilla teleport menu untouched")
        T.equal(originalCalls, 1, "vanilla right-click handler runs exactly once")
        T.truthy(map.psychopatzMapToolsButton,
            "authorized map did not receive Core map tools")
        map.psychopatzMapToolsButton.onclick()
        local menu = PNC.MapHoomansMenu.instance
        T.falsy(menu and menu.entryButtons["ProjectHoomans:raw_entities"],
            "raw-overlay debug leaked into the shared map menu")
        T.falsy(debugTools["pnc.map.raw_entities"],
            "duplicate Hoomans raw-overlay button should not clutter the Core map debug menu")
        T.equal(PNC.MapRawEntityDebug.ShowRawEntities, false,
            "undiscovered debug overlays start hidden")
        PNC.MapRawEntityDebug.ToggleRawEntities()
        T.equal(PNC.MapRawEntityDebug.ShowRawEntities, true,
            "compatibility toggle shim still enables raw entity overlays")
    end)

    T.test("world_discovery_map_visibility", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "Layers/PNC_MapLayer_WorldDiscovery.lua"

        package.preload["ISUI/Maps/ISWorldMap"] = function() return true end

        local visibilityFilter
        local registered
        PNC = {
            WorldDiscoveryTypes = {
                KIND_SETTLEMENT = "settlement",
                KIND_MOBILE_GROUP = "mobile_group",
                PHASE_RUMORED = 1,
                PHASE_LOCATED = 2,
                PHASE_CONTACTED = 3,
            },
            Network = { ClientState = { worldDiscovery = { entities = {} } } },
            MapLayers = { Register = function(id, definition)
                registered = { id = id, definition = definition }
                return true
            end },
            TravelDirectory = {
                RegisterVisibilityFilter = function(id, callback)
                    T.truthy(id == "pnc_world_discovery")
                    visibilityFilter = callback
                    return true
                end,
            },
        }

        T.load(FILE)
        T.truthy(visibilityFilter, "world discovery did not protect NPC travel markers")

        local generated = {
            generation = { source = "WORLD_POPULATION_DIRECTOR" },
            affiliation = { communityID = "home", factionID = "wanderers" },
        }
        T.truthy(visibilityFilter(generated) == false,
            "new population NPC leaked onto the map before discovery")

        PNC.Network.ClientState.worldDiscovery.entities = {
            { kind = "settlement", entityID = "home", phase = 2 },
        }
        T.truthy(visibilityFilter(generated) == false,
            "located aggregate signal leaked individual NPC identities")

        PNC.Network.ClientState.worldDiscovery.entities[1].phase = 3
        T.truthy(visibilityFilter(generated) == true,
            "contacted settlement did not reveal its generated NPC markers")
        T.truthy(visibilityFilter({ id = "hand-authored" }) == true,
            "discovery filter hid a non-population NPC")

        PNC.Network.ClientState.worldDiscovery.entities = {}
        PNC.MapRawEntityDebug = { ShowRawEntities = true }
        T.truthy(visibilityFilter(generated) == true,
            "explicit raw debug overlay did not reveal generated NPC markers")

        local map = {
            mapAPI = {
                worldToUIX = function(_, x) return x end,
                worldToUIY = function(_, _, y) return y end,
            },
        }
        PNC.Network.ClientState.worldDiscovery.entities = {
            { kind = "mobile_group", entityID = "mobile", x = 10, y = 10 },
            { kind = "settlement", entityID = "home", x = 11, y = 11 },
        }
        T.equal(PNC.WorldDiscoveryMapLayer.FindAt(map, 10, 10, 12).kind,
            "mobile_group", "mobile discovery has a map hit target")
        PNC.Network.ClientState.worldDiscovery.entities = {
            { kind = "mobile_group", entityID = "mobile", x = 10, y = 10 },
        }
        PNC.MapDisplay = { AreBasesVisible = function() return true end }
        T.equal(registered.definition.isVisible(), true,
            "earned discovery remains visible with the raw NPC map toggle on")
        T.equal(PNC.WorldDiscoveryMapLayer.FindAt(map, 10, 10, 12).kind,
            "mobile_group", "mobile discovery renders a map marker")
        PNC.Network.ClientState.worldDiscovery.entities = {
            { kind = "mobile_group", entityID = "searched", x = 10, y = 10,
                phase = 2, arrivalState = "searched" },
        }
        T.falsy(registered.definition.isVisible(),
            "searched signal does not keep the discovery layer open")
        T.equal(PNC.WorldDiscoveryMapLayer.FindAt(map, 10, 10, 12), nil,
            "searched signal no longer has a map hit target")
    end)

    T.test("world_discovery", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")
        local CORE_ROOT = T.path("PsychopatzCore", "root", "")
        local CORE_COMMON = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()

        local persisted = {}
        local nowMS = 0
        local hour = 10
        local characterUUID = "character:test"
        local player = {
            x = 1000, y = 1000,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getUsername = function() return "Casey Morgan" end,
            getAccessLevel = function() return "admin" end,
        }

        isClient = function() return false end
        isServer = function() return false end
        isDebugEnabled = function() return true end
        getSpecificPlayer = function() return player end
        getGameTime = function()
            return { getWorldAgeHours = function() return hour end }
        end
        ModData = {
            getOrCreate = function(key)
                persisted[key] = persisted[key] or {}
                return persisted[key]
            end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            OnTick = { Add = function() end },
        }

        PNC = {
            Core = { Now = function() return nowMS end },
            PlayerCharacters = {
                GetCharacterUUID = function() return characterUUID end,
            },
        }

        T.load(CORE_ROOT
            .. "shared/PsychopatzCore/00_PsychopatzCore_Init.lua")
        local airedBroadcasts = {}
        PsychopatzCore.CustomRadio.AirEvent = function(channelID, eventType, context)
            airedBroadcasts[#airedBroadcasts + 1] = {
                channelID = channelID,
                eventType = eventType,
                context = context,
            }
            return true, PsychopatzCore.CustomRadio.SelectMessage(
                channelID, eventType, context
            )
        end
        T.load(ROOT .. "shared/PNC/Core/Discovery/PNC_WorldDiscoveryTypes.lua")
        T.load("ProjectHoomans", "common_shared", "PNC/Core/Discovery/PNC_RadioDiscoveryChannel.lua")

        local communities = {
            settlement_one = {
                id = "settlement_one", name = "Haven", status = "active",
                factionID = "faction_haven", currentPopulation = 6,
                memberIDs = { npc_two = true }, leaderNPCID = "npc_two",
                site = { home = { x = 100, y = 200, z = 0 } },
            },
        }
        local groups = {
            group_one = {
                id = "group_one", factionId = "faction_roam",
                groupType = "REFUGEE",
                memberIds = { "npc_one", "npc_two", "npc_dead" },
                location = { x = 120, y = 220, z = 0 },
            },
        }
        PNC.Communities = {
            List = function() return { communities.settlement_one } end,
            Get = function(id) return communities[id] end,
        }
        PNC.AbstractGroups = {
            List = function() return { groups.group_one } end,
            Get = function(id) return groups[id] end,
            FindByFactionID = function(id)
                return id == "faction_roam" and groups.group_one or nil
            end,
        }
        PNC.Factions = {
            Get = function(id)
                return { id = id, name = id == "faction_roam"
                    and "Road Refugees" or "Haven Faction",
                    archetypeID = id == "faction_roam" and "refugee" or "settler" }
            end,
        }
        local settlementBaseAvailable = false
        PNC.BaseService = {
            GetForColony = function(id)
                if settlementBaseAvailable and id == "settlement_one" then
                    return { id = "base_one", colonyId = id }
                end
            end,
            BuildSnapshot = function(base)
                if not base then return nil end
                return { geometry = { bounds = {
                    minX = 90, minY = 190, maxX = 110, maxY = 210,
                    minZ = 0, maxZ = 0,
                } } }
            end,
        }
        PNC.Registry = {
            Get = function(id)
                return {
                    id = id,
                    name = id == "npc_one" and "Mara Cole" or "Jonas Reed",
                    alive = id ~= "npc_dead",
                    identity = { displayName = id == "npc_one"
                        and "Mara Cole" or "Jonas Reed", survivor = {
                        forename = id == "npc_one" and "Mara" or "Jonas",
                        surname = id == "npc_one" and "Cole" or "Reed",
                    } },
                    affiliation = {
                    communityID = "settlement_one",
                    factionID = "faction_roam",
                } }
            end,
        }
        PNC.Identity = {
            GetCharacterSummary = function(record)
                return {
                    displayName = record.identity.displayName,
                    survivor = record.identity.survivor,
                }
            end,
        }

        T.load(ROOT .. "server/PNC/WorldDiscovery/PNC_WorldDiscovery.lua")
        local Discovery = PNC.WorldDiscovery
        local Types = PNC.WorldDiscoveryTypes
        T.equal(PNC.RadioDiscoveryChannel.FREQUENCY, 69000,
            "scan channel uses 69.0 MHz")

        local disclosures = {}
        local knownNames = {}
        local playerNameKnowledge = {}
        PNC.PlayerContext = {
            Resolve = function()
                return {
                    characterUUID = characterUUID,
                    playerNameKnowledge = playerNameKnowledge,
                }
            end,
        }
        PNC.NPCKnowledge = {
            DiscoverTopicForPlayer = function(_, npcID, topicID, _, sourceType)
                disclosures[#disclosures + 1] = {
                    npcID = npcID, topicID = topicID, sourceType = sourceType,
                }
                return { revealed = { "identity.name", "faction.identity" } }
            end,
            GetDescriptor = function(_, npcID, descriptorID)
                if descriptorID == "identity.name" and knownNames[npcID] then
                    return { value = npcID == "npc_one" and "Mara Cole"
                        or "Jonas Reed" }
                end
                return nil
            end,
            BuildPlayerSnapshotForPlayer = function(_, npcID)
                return { npcID = npcID, categories = {} }
            end,
        }
        PNC.Network = { SendNPCKnowledge = function() end }
        Discovery.RadioIdentityRevealRoll = function() return 0 end
        Discovery.RadioArgumentRoll = function() return 99 end
        Discovery.RadioConflictRoll = function() return 99 end
        Discovery.RadioRandomIndex = function() return 1 end

        local refugeeFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery", {
                kind = Types.KIND_MOBILE_GROUP,
                groupType = "REFUGEE",
                location = "grid 10, 20",
                random = function() return 1 end,
            })
        T.equal(refugeeFlavor.packID, "projecthoomans.refugee",
            "refugees use their dedicated believable message pack")
        local looterFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery", {
                kind = Types.KIND_MOBILE_GROUP,
                groupType = "LOOTER",
                location = "grid 10, 20",
                random = function() return 1 end,
            })
        T.equal(looterFlavor.packID, "projecthoomans.looter",
            "looters use their deceptive message pack")

        local function entityOf(snapshot, kind)
            for _, entity in ipairs(snapshot.entities or {}) do
                if entity.kind == kind then return entity end
            end
            return nil
        end

        Discovery.Load()
        T.equal(#Discovery.BuildSnapshot(player).entities, 0,
            "new character starts with no discovered entities")
        T.equal(Discovery.ResolveEntity(Types.KIND_SETTLEMENT, "settlement_one"), nil,
            "community without a claimed base emits no settlement signal")
        settlementBaseAvailable = true

        local rumor = Discovery.SetPhase(player, Types.KIND_SETTLEMENT,
            "settlement_one", Types.PHASE_RUMORED, "radio")
        T.equal(rumor.phase, Types.PHASE_RUMORED,
            "radio can create a rumored settlement")
        local rumoredSnapshot = Discovery.BuildSnapshot(player)
        T.equal(rumoredSnapshot.entities[1].approximate, true,
            "rumored map position is approximate")
        T.equal(rumoredSnapshot.entities[1].name, "Unknown settlement",
            "rumor does not leak settlement identity")
        Discovery.SetPhase(player, Types.KIND_SETTLEMENT,
            "settlement_one", Types.PHASE_LOCATED, "traversal")
        Discovery.SetPhase(player, Types.KIND_SETTLEMENT,
            "settlement_one", Types.PHASE_RUMORED, "radio")
        T.equal(Discovery.BuildSnapshot(player).entities[1].phase,
            Types.PHASE_LOCATED, "discovery phases never regress")

        player.x, player.y = 100, 200
        hour = 11
        local missed = Discovery.RadioScan(player, "wrong.channel",
            PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(missed.result.reason, "invalid_channel",
            "only the registered vanilla scan channel can discover signals")
        local radio = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(radio.result.ok, true, "radio finds an undiscovered mobile group")
        T.equal(radio.result.phase, Types.PHASE_RUMORED,
            "first radio hit records a rumor")
        T.equal(entityOf(radio, Types.KIND_MOBILE_GROUP).factionKnown, true,
            "an introduced radio faction is added to the strategic contact")
        T.equal(entityOf(radio, Types.KIND_MOBILE_GROUP).factionName,
            "Road Refugees",
            "the disclosed faction name is visible in the contact snapshot")
        T.equal(radio.result.factionRevealed, true,
            "radio scan result preserves the faction disclosure")
        T.equal(radio.result.radioBroadcast.speech.effect_profile, "radio",
            "radio scan result selects the radio DSP profile")
        T.truthy(#radio.result.radioBroadcast.lines > 0,
            "radio scan result carries speakable broadcast lines")
        T.equal(#airedBroadcasts, 1,
            "a discovery trigger airs one native custom-channel broadcast")
        local primaryRadioLine
        local secondaryRadioLine
        for _, line in ipairs(radio.result.radioBroadcast.lines) do
            if line.speakerRole == "secondary" then
                secondaryRadioLine = line
            elseif line.speakerRole == "primary" then
                primaryRadioLine = line
            end
        end
        T.equal(primaryRadioLine and primaryRadioLine.speakerNPCID,
            airedBroadcasts[1].context.speakerNPCID,
            "radio result keeps the selected primary speaker for voice continuity")
        T.equal(secondaryRadioLine and secondaryRadioLine.speakerNPCID,
            airedBroadcasts[1].context.secondarySpeakerNPCID,
            "radio result keeps the selected secondary speaker for voice continuity")
        T.equal(airedBroadcasts[1].context.groupType, "REFUGEE",
            "broadcast context identifies the discovered group kind")
        T.equal(airedBroadcasts[1].context.playerNameKnown, false,
            "unknown radio speakers do not receive the player's name")
        T.equal(airedBroadcasts[1].context.playerFullName,
            airedBroadcasts[1].context.playerFirstName,
            "unknown radio speakers receive one stable safe address")
        T.falsy(string.find(airedBroadcasts[1].context.playerFullName,
            "Casey", 1, true), "unknown radio address does not leak the player name")
        T.equal(airedBroadcasts[1].context.playerNameKnown, false,
            "radio name addressing remains scoped to player-name knowledge")
        T.equal(airedBroadcasts[1].context.npcFullName, "Mara Cole",
            "radio speaker identity comes from a real group member")
        T.equal(airedBroadcasts[1].context.factionName, "Road Refugees",
            "introduced speaker exposes the real faction name token")
        T.equal(#disclosures, 1,
            "radio introduction persists only the faction knowledge topic")
        T.equal(disclosures[1].npcID, "npc_one",
            "radio introduction persists faction knowledge for the speaking NPC")
        T.equal(disclosures[1].topicID, "faction",
            "radio introduction persists the explicitly claimed faction")
        T.equal(disclosures[1].sourceType, "radio_disclosure",
            "radio faction knowledge keeps the radio evidence source")
        T.falsy(knownNames.npc_one,
            "radio introduction does not mark the NPC name as known")
        local throttled = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(throttled.result.reason, "radio_cooldown",
            "radio scans are server-throttled after a successful attempt")
        T.equal(throttled.result.cooldownSeconds, 1800,
            "the default radio cooldown is thirty in-game minutes")
        airedBroadcasts[1].context.random = function() return 1 end
        local dynamicFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery",
            airedBroadcasts[1].context
        )
        T.equal(dynamicFlavor.lines[2].text,
            "Mayday, mayday. Is anyone still listening?",
            "native chatter does not add a speaker label")
        T.equal(dynamicFlavor.lines[2].speakerRole, "primary",
            "native chatter marks the primary speaker separately from its text")
        T.equal(dynamicFlavor.lines[3].text,
            "Tell them about the wounded. The fever is getting worse.",
            "background reply does not add a speaker label")
        T.equal(dynamicFlavor.lines[3].speakerRole, "secondary",
            "background reply marks the secondary speaker separately from its text")
        T.equal(Discovery.RADIO_ARGUMENT_CHANCE, 25,
            "radio arguments remain an occasional flavor variant")
        Discovery.RadioArgumentRoll = function() return 0 end
        local argumentContext = Discovery.BuildRadioTemplateContext(
            player,
            Discovery.ResolveEntity(Types.KIND_MOBILE_GROUP, "group_one"),
            Types.PHASE_RUMORED
        )
        T.equal(argumentContext.argumentVariant, true,
            "argument flavor is enabled by its deterministic roll")
        T.equal(argumentContext.hasSecondSpeaker, true,
            "argument flavor requires a second living speaker")
        T.equal(argumentContext.speakerNPCID, "npc_one",
            "argument flavor keeps the selected living primary speaker")
        T.equal(argumentContext.secondarySpeakerNPCID, "npc_two",
            "argument flavor selects a second living speaker")
        T.equal(argumentContext.argumentPrimaryName, "Mara",
            "argument flavor names the primary member internally")
        T.equal(argumentContext.argumentSecondaryName, "Jonas",
            "argument flavor names the secondary member internally")
        local argumentFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery", argumentContext
        )
        T.equal(argumentFlavor.packID, "projecthoomans.argument",
            "argument flavor uses the dedicated message pack")
        T.equal(argumentFlavor.lines[2].speakerRole, "primary",
            "argument flavor starts with the primary speaker")
        T.equal(argumentFlavor.lines[3].speakerRole, "secondary",
            "argument flavor replies with the secondary speaker")
        T.equal(argumentFlavor.lines[4].speakerRole, "primary",
            "argument flavor returns to the primary speaker")
        T.equal(argumentFlavor.lines[5].speakerRole, "secondary",
            "argument flavor keeps the exchange conversational")
        T.equal(argumentFlavor.lines[2].text,
            "Jonas, stop talking over me. I'm trying to get a message through.",
            "the primary speaker names the secondary target")
        T.equal(argumentFlavor.lines[3].text,
            "No, Mara, you're the one filling the channel with the same warning.",
            "the secondary speaker names the primary target")
        T.equal(argumentFlavor.lines[6].text,
            "My name is Mara Cole. I speak for Road Refugees.",
            "argument flavor retains the existing optional introduction text")
        Discovery.RadioIdentityRevealRoll = function() return 99 end
        local unnamedArgumentContext = Discovery.BuildRadioTemplateContext(
            player,
            Discovery.ResolveEntity(Types.KIND_MOBILE_GROUP, "group_one"),
            Types.PHASE_RUMORED
        )
        unnamedArgumentContext.random = function() return 1 end
        T.equal(unnamedArgumentContext.identityIntroduced, false,
            "argument names do not depend on the identity introduction roll")
        T.equal(unnamedArgumentContext.argumentPrimaryName, "Mara",
            "argument flavor still names its primary member as a target")
        T.equal(unnamedArgumentContext.argumentSecondaryName, "Jonas",
            "argument flavor still names its secondary member as a target")
        local unnamedArgumentFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery", unnamedArgumentContext
        )
        T.equal(unnamedArgumentFlavor.lines[2].text,
            "Jonas, stop talking over me. I'm trying to get a message through.",
            "argument target names remain presentation-only flavor")
        T.equal(#unnamedArgumentFlavor.lines, 6,
            "argument flavor omits the separate introduction when not rolled")
        Discovery.RadioArgumentRoll = function() return 99 end
        T.equal(Discovery.RADIO_IDENTITY_REVEAL_CHANCE, 35,
            "radio identity introductions remain chance based")
        Discovery.RadioIdentityRevealRoll = function() return 99 end
        local anonymousContext = Discovery.BuildRadioTemplateContext(
            player,
            Discovery.ResolveEntity(Types.KIND_MOBILE_GROUP, "group_one"),
            Types.PHASE_RUMORED
        )
        T.equal(anonymousContext.identityIntroduced, false,
            "most broadcasts can remain anonymous")
        T.equal(anonymousContext.npcFullName, "unknown caller",
            "anonymous broadcasts do not leak the selected member name")
        T.equal(anonymousContext.speakerNPCID, "npc_one",
            "anonymous broadcasts still retain an internal voice-continuity identity")
        knownNames.npc_one = true
        playerNameKnowledge.npc_one = true
        local knownContext = Discovery.BuildRadioTemplateContext(
            player,
            Discovery.ResolveEntity(Types.KIND_MOBILE_GROUP, "group_one"),
            Types.PHASE_RUMORED
        )
        T.equal(knownContext.playerFirstName, "Casey",
            "a known speaker may address the player by name")
        T.equal(knownContext.playerNameKnown, true,
            "known-name state is attached to the selected radio speaker")
        local knownFlavor = PsychopatzCore.CustomRadio.SelectMessage(
            PNC.RadioDiscoveryChannel.ID, "discovery",
            setmetatable({ random = function() return 1 end }, {
                __index = knownContext,
            })
        )
        local addressedByName = false
        for _, line in ipairs(knownFlavor.lines or {}) do
            if string.find(line.text or "", "Casey", 1, true) then
                addressedByName = true
            end
        end
        T.truthy(addressedByName,
            "known radio speakers may use the player's name in flavor text")
        Discovery.RadioIdentityRevealRoll = function() return 0 end

        characterUUID = "character:call-contact"
        Discovery.SetPhase(player, Types.KIND_MOBILE_GROUP, "group_one",
            Types.PHASE_RUMORED, "radio")
        Discovery.MarkFactionRevealed(player,
            Discovery.ResolveEntity(Types.KIND_MOBILE_GROUP, "group_one"),
            "Road Refugees", "radio_disclosure", true)
        local standaloneSaved, standaloneReason = Discovery.Save()
        T.falsy(standaloneSaved,
            "discovery compatibility view must not own standalone persistence")
        T.equal(standaloneReason,
            "survivor_world_discovery_cutover_unavailable",
            "standalone discovery save fails closed without Core cutover")
        local called = Discovery.HandleAction(player, {
            action = "call_contact",
            kind = Types.KIND_MOBILE_GROUP,
            entityID = "group_one",
        })
        T.equal(called.result.reason, "contact_located",
            "calling a known rumor triangulates its exact position")
        T.equal(entityOf(called, Types.KIND_MOBILE_GROUP).approximate, false,
            "a called contact returns an exact map position")
        T.equal(entityOf(called, Types.KIND_MOBILE_GROUP).factionName,
            "Road Refugees",
            "calling a contact preserves its previously disclosed faction")
        characterUUID = "character:test"

        hour = 12
        local located = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(located.result.phase, Types.PHASE_LOCATED,
            "second radio hit triangulates the same signal")
        T.equal(#airedBroadcasts, 2,
            "each successful discovery can randomize a fresh broadcast")

        local mobileEntity = Discovery.ResolveEntity(
            Types.KIND_MOBILE_GROUP, "group_one")
        local _, arrivalReason = Discovery.MarkArrived(
            player, mobileEntity, Types.PRESENCE_ABSENT, "traversal")
        T.equal(arrivalReason, "advanced",
            "physical traversal records a separate arrival state")
        local arrived = entityOf(Discovery.BuildSnapshot(player),
            Types.KIND_MOBILE_GROUP)
        T.equal(arrived.arrivalState, Types.ARRIVAL_SEARCHED,
            "arrival state is included in the player snapshot")
        T.equal(arrived.presenceStatus, Types.PRESENCE_ABSENT,
            "arrival preserves whether a physical group was found")

        Discovery.DiscoverNPCContext(player, "npc_one")
        local contacted = Discovery.BuildSnapshot(player)
        T.equal(entityOf(contacted, Types.KIND_SETTLEMENT).phase,
            Types.PHASE_CONTACTED,
            "conversation contacts settlement")
        T.equal(entityOf(contacted, Types.KIND_MOBILE_GROUP).phase,
            Types.PHASE_CONTACTED,
            "conversation contacts mobile group")
        T.equal(entityOf(contacted, Types.KIND_MOBILE_GROUP).arrivalState,
            Types.ARRIVAL_CONTACTED,
            "conversation upgrades the arrival state without deleting knowledge")
        T.equal(entityOf(contacted, Types.KIND_MOBILE_GROUP).presenceStatus,
            Types.PRESENCE_PRESENT,
            "conversation confirms physical presence")
        T.equal(entityOf(contacted, Types.KIND_SETTLEMENT).name, "Haven",
            "contact reveals settlement identity")

        characterUUID = "character:debug-all"
        local debugAll = Discovery.HandleAction(player, {
            action = "debug_discover_all", scope = "all",
        })
        T.equal(debugAll.result.ok, true,
            "debug map can discover every strategic entity")
        T.equal(debugAll.result.count, 2,
            "discover-all advances settlement and mobile group together")
        T.equal(#debugAll.entities, 2,
            "discover-all returns both entities in one snapshot")
        T.equal(debugAll.entities[1].phase, Types.PHASE_LOCATED,
            "debug discovery reveals an exact map location")

        local discoverySnapshot =
            Types.NormalizeRegistry(Discovery.Registry)
        Discovery.Registry = discoverySnapshot
        Discovery.Loaded = true
        Discovery.Dirty = false
        T.equal(#Discovery.BuildSnapshot(player).entities, 2,
            "discovery compatibility snapshot round-trip preserves entities")

        local reset = Discovery.HandleAction(player, { action = "debug_reset" })
        T.equal(reset.result.ok, true,
            "debug modal can reset an accidentally revealed character")
        T.equal(#reset.entities, 0,
            "reset restores radio discovery to an empty character map")
        PNC.Sandbox = {
            RadioDiscoveryEnabled = function() return false end,
            RadioDiscoveryCooldownHours = function() return 0.5 end,
            RadioDiscoverySignalChance = function() return 100 end,
        }
        local disabledRadio = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(disabledRadio.result.reason, "radio_discovery_disabled",
            "sandbox can disable passive radio discovery")
        PNC.Sandbox.RadioDiscoveryEnabled = function() return true end
        PNC.Sandbox.RadioDiscoverySignalChance = function() return 0 end
        local missedSignal = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(missedSignal.result.reason, "no_signal",
            "sandbox signal chance can suppress a valid candidate")
        local throttledMiss = Discovery.RadioScan(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(throttledMiss.result.reason, "radio_cooldown",
            "failed signal attempts still receive request pacing")
        PNC.Sandbox = nil

        local manyGroups = {}
        for index = 1, 100 do
            manyGroups[index] = {
                id = "scale_group_" .. tostring(index),
                factionId = "scale_faction",
                groupType = "WANDERER",
                memberIds = {},
                location = { x = 5000 + index, y = 5000, z = 0 },
            }
        end
        PNC.AbstractGroups.List = function() return manyGroups end
        player.x, player.y = 0, 0
        Discovery.PROXIMITY_SCAN_BUDGET = 5
        Discovery.ProximityStateByPlayer = {}
        Discovery.InvalidateWorldEntityCache()
        nowMS = 10000
        Discovery.UpdateProximity()
        T.equal(Discovery.ProximityStateByPlayer[characterUUID].cursor, 6,
            "proximity discovery processes only its fixed per-tick budget")
        nowMS = 10050
        Discovery.UpdateProximity()
        T.equal(Discovery.ProximityStateByPlayer[characterUUID].cursor, 6,
            "proximity slices respect their short continuation throttle")
        nowMS = 10100
        Discovery.UpdateProximity()
        T.equal(Discovery.ProximityStateByPlayer[characterUUID].cursor, 11,
            "large discovery scans resume from their cursor instead of restarting")

        local airedBeforeAmbient = #airedBroadcasts
        Discovery.RadioAmbientState = {
            lastAiredAt = nil,
            hasAired = false,
            lastVariant = nil,
            sequence = 0,
            lastRequestAtByPlayer = {},
        }
        Discovery.RadioAmbientRoll = function() return 0 end
        nowMS = 20000
        local ambient = Discovery.RadioAmbient(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(ambient.result.ok, true,
            "ambient radio can air without a discovery target")
        T.equal(ambient.result.eventType, "ambient",
            "ambient radio uses a separate event type")
        T.equal(ambient.result.radioBroadcast.packID,
            "projecthoomans.ambient_open_band",
            "ambient radio starts with the open-band variant")
        T.equal(#airedBroadcasts, airedBeforeAmbient + 1,
            "ambient radio airs one native broadcast")
        T.equal(Discovery.BuildSnapshot(player).result, nil,
            "ambient radio does not add a discovery result")

        nowMS = 20000
        local ambientThrottled = Discovery.RadioAmbient(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(ambientThrottled.result.reason, "ambient_request_cooldown",
            "ambient requests are throttled per listener")

        nowMS = 110000
        Discovery.RadioAmbientRoll = function() return 99 end
        local ambientMissed = Discovery.RadioAmbient(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(ambientMissed.result.reason, "ambient_missed",
            "ambient chatter is not guaranteed at every eligible trigger")
        T.equal(#airedBroadcasts, airedBeforeAmbient + 1,
            "a missed ambient roll does not air a broadcast")

        nowMS = 200000
        Discovery.RadioAmbientRoll = function() return 0 end
        local ambientCrossTalk = Discovery.RadioAmbient(player,
            PNC.RadioDiscoveryChannel.ID, PNC.RadioDiscoveryChannel.FREQUENCY)
        T.equal(ambientCrossTalk.result.radioBroadcast.packID,
            "projecthoomans.ambient_cross_talk",
            "ambient selection rotates to the cross-talk variant")
        T.equal(airedBroadcasts[#airedBroadcasts].context.hasSecondSpeaker, true,
            "cross-talk ambience carries a separate secondary radio voice")
        T.equal(#airedBroadcasts, airedBeforeAmbient + 2,
            "only successful ambient rolls add broadcasts")
    end)
end)

return T.finish("abstract_world_travel.abstract_world_travel_charlie")
