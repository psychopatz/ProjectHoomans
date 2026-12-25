-- Consolidated ProjectHoomans domain test suite: settlement_facilities/settlement_facilities_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("settlement_facilities.settlement_facilities_charlie", function()
    T.test("colony_management_ui_boundary", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")

        local requested = 0
        PNC = {
            Core = { Now = function() return 44 end },
            Network = { ClientState = {
                colonyManagement = { colony = { name = "Boundary Colony" } },
                colonyManagementRevision = 7,
                lastColonyManagementReceiveAt = 33,
            } },
            Client = {
                RequestColonyManagement = function()
                    requested = requested + 1
                    return true, "requested"
                end,
            },
        }

        local Client = T.load(ROOT
            .. "client/PNC/Networking/PNC_ColonyManagementClient.lua")
        T.equal(Client, PNC.ColonyManagementClient,
            "canonical client adapter return")
        T.falsy(PNC.ColonyManagementUI,
            "legacy colony UI namespace survived adapter load")

        local snapshot = Client.ReadSnapshot()
        T.equal(snapshot.snapshot.colony.name, "Boundary Colony", "snapshot projection")
        T.equal(snapshot.revision, 7, "snapshot revision")
        T.equal(snapshot.receivedAt, 33, "snapshot receive time")
        local changed, update = Client.HasUpdate(6, 33)
        T.equal(changed, true, "new revision detected")
        T.equal(update.revision, 7, "update envelope")
        changed = Client.HasUpdate(7, 33)
        T.equal(changed, false, "stale state ignored")
        local ok, reason, requestedAt = Client.RequestSnapshot()
        T.equal(ok, true, "snapshot request")
        T.equal(reason, "requested", "snapshot request reason")
        T.equal(requestedAt, 44, "snapshot request time")
        T.equal(requested, 1, "snapshot request count")

        local function exists(relative)
            local handle = io.open(ROOT .. relative, "r")
            if handle then handle:close() end
            return handle ~= nil
        end

        for _, relative in ipairs({
            "client/PNC/UI/Communities/ColonyManagement/PNC_ColonyManagement.lua",
            "client/PNC/UI/Communities/ColonyManagement/PNC_ColonyManagement_Window.lua",
            "client/PNC/UI/Communities/ColonyManagement/PNC_ColonyManagement_Tabs.lua",
            "client/PNC/UI/Communities/ColonyManagement/PNC_ColonyManagement_ScavengeTab.lua",
            "client/PNC/UI/Building/PNC_Building.lua",
            "client/PNC/UI/Building/PNC_BuildingWindow.lua",
            "client/PNC/Scavenge/PNC_ScavengeController.lua",
            "client/PNC/UI/Scavenge/PNC_ScavengeWindow.lua",
        }) do
            T.falsy(exists(relative), "retired UI file still exists: " .. relative)
        end

        local composition = T.read(ROOT
            .. "client/PNC/Composition/PNC_ClientComposition.lua")
        T.contains(composition, "PNC/Networking/PNC_ColonyManagementClient",
            "composition does not load the canonical client adapter")
        T.falsy(composition:find("PNC/UI/Communities/ColonyManagement/PNC_ColonyManagement",
            1, true), "composition still loads the retired colony UI")
        T.falsy(composition:find("PNC/UI/Building/PNC_Building", 1, true),
            "composition still loads the retired Building shim")
        T.falsy(composition:find("PNC/UI/Scavenge/PNC_ScavengeWindow", 1, true),
            "composition still loads the retired Scavenge window")

        local router = T.read(ROOT
            .. "client/PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Exploration.lua")
        T.contains(router, "ClientState.scavengePolicy",
            "scavenge router lost policy state projection")
        T.falsy(router:find("PNC.ColonyScavengeTab", 1, true),
            "scavenge router still targets the retired colony tab")

        local settlementTab = T.read(ROOT
            .. "client/PNC/UI/SettlementManagement/PNC_SettlementManagement_Tab.lua")
        T.falsy(settlementTab:find("ISPNCColonyManagementWindow", 1, true),
            "Base settlement controls still target the retired window shell")
    end)

    T.test("colony_management_ui_model", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            NeedsDefinitions = {
                GetLevel = function(_, value)
                    if value >= 0.84 then return "CRITICAL" end
                    if value >= 0.45 then return "MODERATE" end
                    return "NORMAL"
                end,
            },
            ConditionStats = {
                TYPES = { "stress", "boredom", "panic" },
                DEFINITIONS = {
                    stress = { minimum = 0, maximum = 1, default = 0 },
                    boredom = { minimum = 0, maximum = 100, default = 0 },
                    panic = { minimum = 0, maximum = 100, default = 0 },
                },
                GetLevel = function() return "STABLE" end,
            },
        }
        getText = function(key) return key end
        getItemNameFromFullType = function(fullType)
            if fullType == "Base.Apple" then return "Apple" end
        end

        local Presentation = require(
            "PNC/UI/Communities/PNC_ColonyPresentation"
        )

        local snapshot = {
            colony = { mode = "camp" },
            people = {
                {
                    id = "npc_1", name = "Morgan", role = "resident",
                    activity = "working",
                    needs = { hunger = 0.12, thirst = 0.95, fatigue = 0.30 },
                    conditionStats = { stress = 0.4, boredom = 10, panic = 20 },
                    morale = 35,
                    journal = {
                        { "projecthoomans.npc.skill.levelUp", 150, "Axe", 3 },
                        { "projecthoomans.npc.needs.foodConsumed", 120,
                            "Base.Apple", 0.2 },
                    },
                },
            },
            attention = {
                { name = "Morgan", needType = "thirst", value = 0.95,
                    severity = "CRITICAL" },
            },
        }

        local roster = Presentation.BuildRoster(snapshot)
        T.equal(#roster, 1, "roster row count")
        T.equal(roster[1].id, "npc_1", "roster preserves selection identity")
        T.equal(roster[1].detail, "working", "roster keeps only the activity detail")
        T.falsy(roster[1].detail:find("resident", 1, true),
            "roster does not repeat the colonist role")
        T.equal(roster[1].indicators[1].id, "thirst",
            "critical need keeps its need icon")
        T.equal(roster[1].indicators[2].id, "critical",
            "critical need adds the angry icon")
        T.falsy(roster[1].worstLevel, "roster no longer exposes a severity badge")

        local selectedRoster = {
            getItem = function() return { item = roster[1] } end,
        }
        local Shared = require(
            "PNC/UI/Shared/PNC_ColonyUIShared"
        )
        T.equal(Shared.ListValue(selectedRoster), snapshot.people[1],
            "roster selection unwraps the colonist snapshot")

        local overview = Presentation.BuildOverview(snapshot)
        T.equal(#overview, 4, "overview always produces visible rows")
        T.equal(overview[1].label, "STATUS", "overview status row")

        local people = Presentation.BuildPeople(roster[1])
        T.equal(#people, 12, "people tab includes nutrition and journal rows")
        T.equal(people[1].label, "Morgan", "selected person details")
        T.equal(people[5].meter, true, "people needs use meters")
        T.equal(people[10].label, "COLONIST JOURNAL", "journal section is visible")
        T.equal(people[11].label, "Reached Axe level 3", "newest journal entry first")
        T.equal(people[12].label, "Ate Apple (+20% hunger)",
            "journal resolves item names on the client")
        local emptyJournal = Presentation.BuildPeople({
            value = {
                id = "npc_2", name = "Taylor", needs = {}, journal = {},
            },
        })
        T.equal(emptyJournal[10].detail, "0 entries", "empty journal count")
        T.equal(emptyJournal[11].label, "No recorded history yet",
            "empty journal remains visible")

        local needs = Presentation.BuildNeeds(roster[1])
        T.equal(#needs, 10, "needs, nutrition, and condition meter rows")
        T.equal(needs[2].needType, "hunger", "hunger meter binding")
        T.equal(needs[10].key, "morale", "morale meter binding")

        local pendingNeeds = Presentation.BuildNeeds(nil, {
            identityStatus = { state = "pending" },
        })
        T.equal(pendingNeeds[1].label, "COLONIST IDENTITY IS STILL SYNCING",
            "pending multiplayer identity is not reported as an empty colony")
        local factionNeeds = Presentation.BuildNeeds(nil, {
            identityStatus = { state = "ready", factionState = "missing" },
        })
        T.equal(factionNeeds[1].label, "NO PLAYER FACTION",
            "missing multiplayer faction is not reported as an empty colony")

        ISPanel = {
            derive = function(self)
                local child = {}
                child.__index = child
                setmetatable(child, { __index = self })
                return child
            end,
        }
        PsychopatzCore = {
            UI = {
                Theme = { colors = {} },
                Layout = {},
            },
        }
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISComboBox"] = function()
            ISComboBox = ISComboBox or {}
            return ISComboBox
        end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
            return {
                Open = function()
                    return {
                        loaded = true,
                        Load = function() end,
                        Get = function(_, _, fallback) return fallback end,
                        Set = function() end,
                    }
                end,
            }
        end
        local Components = require(
            "PNC/UI/Shared/PNC_ColonyUIComponents"
        )
        local bound = {
            items = { { stale = true } },
            yScroll = -900,
            scrollHeight = 900,
            smoothScrollTargetY = -900,
            smoothScrollY = -900,
        }
        function bound:clear() self.items = {} end
        function bound:setScrollHeight(value) self.scrollHeight = value end
        function bound:setYScroll(value) self.yScroll = value end
        function bound:addItem(key, row)
            self.items[#self.items + 1] = { key = key, item = row }
        end
        Components.SetRows(bound, overview)
        T.equal(#bound.items, 4, "detail rows are bound to the list")
        T.equal(bound.yScroll, 0, "stale detail scroll is reset")
        T.equal(bound.smoothScrollTargetY, nil, "stale smooth scroll is reset")
        T.equal(bound.items[1].item.label, "STATUS", "bound row remains visible")

        local scrollbar = { x = -13, y = 0, width = 13, height = 1 }
        function scrollbar:getWidth() return self.width end
        function scrollbar:setX(value) self.x = value end
        function scrollbar:setY(value) self.y = value end
        function scrollbar:setHeight(value) self.height = value end
        local resizedList = { width = 420, height = 600, vscroll = scrollbar }
        function resizedList:getWidth() return self.width end
        function resizedList:getHeight() return self.height end
        Components.LayoutScrollbar(resizedList)
        T.equal(scrollbar.x, 407, "scrollbar follows resized container edge")
        T.equal(scrollbar.height, 600, "scrollbar follows resized container height")
    end)

    T.test("colony_name_prompt", function()
        -- uses shared kernel T
        local UI = {
            Layout = {
                Pixels = function(value) return value end,
                Flow = function(_, bounds)
                    return { bottom = bounds.y + 70 }
                end,
                SetBounds = function() end,
            },
            Theme = {
                colors = {
                    text = { r = 1, g = 1, b = 1, a = 1 },
                    danger = { r = 1, g = 0, b = 0, a = 1 },
                },
            },
        }

        local function entry()
            local value = ""
            return {
                getText = function() return value end,
                setText = function(_, nextValue) value = tostring(nextValue or "") end,
                focus = function() end,
            }
        end

        function UI.CreateTextEntry(parent)
            local control = entry()
            if parent and parent.addChild then parent:addChild(control) end
            return control
        end

        function UI.CreateButton(parent, options)
            local control = {
                internal = options.id,
                title = options.title,
                onclick = options.onclick,
            }
            function control:setVisible(value) self.visible = value end
            if parent and parent.addChild then parent:addChild(control) end
            return control
        end

        local Window = {}
        function Window:derive(name)
            local class = { Type = name }
            setmetatable(class, { __index = self })
            class.__index = class
            return class
        end
        function Window:new(x, y, width, height)
            local object = {
                x = x, y = y, width = width, height = height,
                children = {}, visible = false,
            }
            setmetatable(object, self)
            return object
        end
        function Window:initialise() end
        function Window:createChildren() end
        function Window:requestResponsiveLayout() end
        function Window:getContentRect()
            return { x = 10, y = 30, width = self.width - 20, height = self.height - 42 }
        end
        function Window:addChild(child) self.children[#self.children + 1] = child end
        function Window:drawText() end

        PsychopatzWindow = Window
        PsychopatzCore = { UI = UI }
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return UI
        end
        UIFont = { Small = 1 }

        local lastWindowOptions

        function UI.NewWindow(class, options)
            lastWindowOptions = options
            local window = class:new(0, 0, 430, 170, options)
            window.title = options.title
            window.uiScale = 1
            function window:instantiate() self:createChildren() end
            function window:addToUIManager() self.added = true end
            function window:setVisible(value) self.visible = value end
            function window:getIsVisible() return self.visible end
            function window:setAlwaysOnTop(value) self.alwaysOnTop = value end
            function window:setCapture(value) self.capture = value end
            function window:bringToTop() self.focused = true end
            function window:removeFromUIManager() self.added = false end
            return window
        end

        local renamed
        local dismissed = 0
        PNC = {
            Client = {
                RenameFaction = function(name)
                    renamed = name
                    return true, "renamed"
                end,
                DismissFactionNamePrompt = function()
                    dismissed = dismissed + 1
                    return true, "dismissed"
                end,
            },
        }

        local Prompt = T.load("ProjectHoomans", "client",
            "PNC/UI/Communities/PNC_ColonyNamePrompt.lua")
        local snapshot = {
            faction = { id = "faction-player", name = "Morgan Clan", revision = 4 },
        }

        T.truthy(Prompt.Open({ snapshot = snapshot, mode = "rename" }),
            "manual rename did not open the modal")
        T.equal(Prompt.instance.mode, "rename", "manual modal mode changed")
        T.equal(Prompt.instance.title, "CHANGE NAME", "manual modal title changed")
        T.equal(Prompt.instance.nameEntry:getText(), "Morgan Clan",
            "manual modal did not bind the current faction name")
        T.equal(Prompt.instance.saveButton.title, "SAVE",
            "manual modal save action changed")
        T.equal(Prompt.instance.cancelButton.title, "CANCEL",
            "manual modal cancel action changed")
        T.equal(lastWindowOptions.collapsible, false,
            "faction name prompt remained collapsible")
        T.equal(lastWindowOptions.persistenceKey, false,
            "faction name prompt persisted transient geometry")
        T.truthy(Prompt.instance.alwaysOnTop,
            "faction name prompt was not kept above the game UI")
        T.truthy(Prompt.instance.capture,
            "faction name prompt did not capture input")
        local manualWindow = Prompt.instance
        Prompt.instance.nameEntry:setText("Morgan Wardens")
        Prompt.instance:onSave()
        T.equal(renamed, "Morgan Wardens", "manual modal did not submit the new name")
        T.falsy(manualWindow.capture,
            "faction name prompt kept input capture after closing")
        T.falsy(Prompt.instance, "manual modal remained open after a successful rename")

        snapshot.faction.renamePending = true
        snapshot.people = { { id = "npc-one" } }
        T.truthy(Prompt.OpenIfNeeded(snapshot),
            "first-faction prompt did not open through the shared opener")
        T.equal(Prompt.instance.mode, "first", "first-faction mode changed")
        T.equal(Prompt.instance.title, "NAME YOUR FACTION",
            "first-faction title changed")
        T.truthy(Prompt.instance.alwaysOnTop,
            "first-faction prompt was not kept above the game UI")
        T.truthy(Prompt.instance.capture,
            "first-faction prompt did not capture input")
        T.falsy(Prompt.OpenIfNeeded(snapshot),
            "first-faction prompt ignored its revision de-duplication")
        snapshot.faction.revision = snapshot.faction.revision + 1
        T.falsy(Prompt.OpenIfNeeded(snapshot),
            "first-faction prompt reopened after an unrelated revision bump")
        Prompt.Close()
        T.equal(dismissed, 0,
            "programmatic Prompt.Close did not persist dismissal")

        local dismissSnapshot = {
            faction = { id = "faction-dismiss", name = "Morgan Clan", revision = 2, renamePending = true },
            people = { { id = "npc-one" } },
        }
        T.truthy(Prompt.OpenIfNeeded(dismissSnapshot),
            "first-faction prompt did not open for a new faction")
        local firstWindow = Prompt.instance
        firstWindow:onCancel()
        T.falsy(firstWindow.capture,
            "dismissed faction name prompt kept input capture")
        T.equal(dismissed, 1,
            "Later button did not persist faction name prompt dismissal")

        local closeSnapshot = {
            faction = { id = "faction-close", name = "Morgan Clan", revision = 3, renamePending = true },
            people = { { id = "npc-one" } },
        }
        T.truthy(Prompt.OpenIfNeeded(closeSnapshot),
            "first-faction prompt did not open for close-button check")
        Prompt.instance:close()
        T.equal(dismissed, 2,
            "title-bar close did not persist faction name prompt dismissal")
    end)

    T.test("colony_storage", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        local CORE = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()

        local modData = {}
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }
        isServer = function() return false end
        isClient = function() return false end
        isDebugEnabled = function() return true end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { get = function(id)
                if id == "zone_a" then
                    return { geometry = { minX = 0, maxX = 20,
                        minY = 0, maxY = 20 } }
                end
            end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return { containsXY = function(region, x, y)
                return x >= region.minX and x <= region.maxX
                    and y >= region.minY and y <= region.maxY
            end }
        end

        PNC = {
            Const = {
                INVENTORY_TRANSFER_MAX_ITEMS = 64,
                INVENTORY_TRANSFER_MAX_QUANTITY = 1024,
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, child in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(child)
                    end
                    return output
                end,
                LogWarn = function() end,
                Now = function() return 1000 end,
                GenerateID = function(prefix) return prefix .. ":test" end,
                ResolvePlayerByUsername = function() return nil end,
            },
            Inventory = { Internal = {} },
            Registry = { Get = function() return nil end },
            Equipment = {},
            BaseService = { GetForColony = function(id)
                if id == "colony_faction_a" or id == "colony_faction_b" then
                    return { id = "base_" .. id, baseZoneId = "zone_a" }
                end
            end },
        }
        local stockpileBuilt = true
        PNC.FacilityValidationService = {
            GetStockpile = function(_, builtOnly)
                return stockpileBuilt and builtOnly == true and {
                    id = "facility:stockpile", constructionState = "BUILT",
                } or nil
            end,
        }
        PNC.Inventory.Internal.getItemWeight = function() return 0.1 end
        PNC.Inventory.Internal.countMapEntries = function(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end
        local provisionWakeups = {}
        PNC.ProvisionScheduler = {
            MarkFactionDirty = function(factionID)
                provisionWakeups[#provisionWakeups + 1] = factionID
                return 0
            end,
        }

        local factions = {
            A = { id = "faction_a" },
            B = { id = "faction_b" },
        }
        PNC.Factions = {
            GetPlayerFaction = function(player) return factions[player.factionKey] end,
        }
        PNC.Communities = {
            GetForFaction = function(factionID)
                return {{ id = "colony_" .. factionID, status = "active" }}
            end,
        }

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local nextID = 0
        local function item(fullType, weight)
            nextID = nextID + 1
            local value = { fullType = fullType, weight = weight, id = nextID, modData = {} }
            function value:getID() return self.id end
            function value:getFullType() return self.fullType end
            function value:getActualWeight() return self.weight end
            function value:getWeight() return self.weight end
            function value:getModData() return self.modData end
            function value:isFavorite() return false end
            function value:getAge() return 0 end
            function value:getCurrentAmmoCount() return 0 end
            function value:getWetness() return 0 end
            return value
        end

        local function container(items)
            local value = { values = items }
            function value:getItems() return list(self.values) end
            function value:DoRemoveItem(target)
                for index = #self.values, 1, -1 do
                    if self.values[index] == target then
                        table.remove(self.values, index)
                        return true
                    end
                end
                return false
            end
            function value:AddItem(target)
                self.values[#self.values + 1] = target
                target.owner = self
                return target
            end
            for index = 1, #items do
                items[index].owner = value
                items[index].getContainer = function(self) return self.owner end
            end
            return value
        end

        local Definitions = require "PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"
        require "PNC/Journals/PNC_JournalRoutes"
        local Repository = require "PNC/Colony/Storage/PNC_ColonyStorageRepository"
        local Service = require "PNC/Colony/Storage/ColonyStorageService/PNC_ColonyStorageService"
        local Journal = require "PNC/Core/Colony/Storage/PNC_ColonyStorageJournal"
        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local function activity(storage) return Journal.Snapshot(storage) end

        T.equal(Definitions.GetCapacity(1), 200, "tier one capacity")
        T.equal(Definitions.GetCapacity(2), 250, "tier two capacity")

        local playerItem = item("Base.Bandage", 0.1)
        local playerContainer = container({ playerItem })
        local playerA = {
            factionKey = "A",
            getUsername = function() return "player_a" end,
            getInventory = function() return playerContainer end,
            getAccessLevel = function() return "" end,
            isEquipped = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
        }
        local playerB = {
            factionKey = "B",
            getUsername = function() return "player_b" end,
            getInventory = function() return container({}) end,
            getAccessLevel = function() return "" end,
            isEquipped = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
        }

        local storageA = Repository.GetPrimary("faction_a", "colony_faction_a")
        local storageB = Repository.GetPrimary("faction_b", "colony_faction_b")
        T.truthy(storageA and storageB and storageA ~= storageB, "faction isolation")
        T.equal(storageA.tier, 1, "initial tier")
        T.equal(storageA.inventory:getLogicalItemCount(), 0, "initial empty storage")
        PNC.PlayerCharacters = {
            GetEntityKey = function(player)
                return player.factionKey == "A"
                    and "player:account_a:character_a"
                    or "player:account_b:character_b"
            end,
        }
        PNC.Factions.GetFactionForPlayerKey = function(key)
            if key == "player:account_a:character_a" then return factions.A end
            if key == "player:account_b:character_b" then return factions.B end
        end
        local resolvedStorage, resolvedReason = Service.ResolveForPlayer(playerA,
            nil, { playerKey = "player:account_a:character_a" })
        T.equal(resolvedStorage and resolvedStorage.id, storageA.id,
            "storage resolves through the authoritative multiplayer identity")
        T.equal(resolvedReason, nil,
            "authoritative storage identity does not produce a rejection")
        PNC.PlayerCharacters = nil
        local access = Service.BuildPlayerAccess(playerA, storageA)
        T.equal(access.hasStockpile, true,
            "built stockpile facility grants storage access")
        stockpileBuilt = false
        access = Service.BuildPlayerAccess(playerA, storageA)
        T.equal(access.hasStockpile, false,
            "reconstructing stockpile disables storage access")
        stockpileBuilt = true

        local awayItem = item("Base.Bandage", 0.1)
        local awayContainer = container({ awayItem })
        local awayPlayer = {
            factionKey = "A",
            getUsername = function() return "player_away" end,
            getInventory = function() return awayContainer end,
            getAccessLevel = function() return "" end,
            isEquipped = function() return false end,
            getX = function() return 30 end,
            getY = function() return 30 end,
        }
        local awayOK, awayReason = Service.RequestPlayerDeposit(awayPlayer, {
            requestId = "deposit:away",
            itemIDs = { tostring(awayItem:getID()) },
        })
        T.equal(awayOK, false, "away player storage remains read only")
        T.equal(awayReason, "outside_base", "away player rejection reason")
        T.equal(#awayContainer.values, 1, "read-only rejection preserves inventory")

        PNC.ResearchService = { Queries = { HasTechnology = function() return false end } }
        local upgraded, upgradeReason = Service.Upgrade(playerB, {
            storageId = storageB.id,
        })
        T.equal(upgraded, false, "storage upgrade is research gated")
        T.equal(upgradeReason, "TECHNOLOGY_REQUIRED", "storage research gate reason")
        PNC.ResearchService.Queries.HasTechnology = function(_, technologyId)
            return technologyId == "storage:2"
        end
        upgraded = Service.Upgrade(playerB, { storageId = storageB.id })
        T.equal(upgraded, true, "researched storage capability permits Base upgrade")
        T.equal(storageB.tier, 2, "Base storage action applies researched tier")

        local ok, reason = Service.RequestPlayerDeposit(playerA, {
            requestId = "deposit:1",
            itemIDs = { tostring(playerItem:getID()) },
        })
        T.equal(ok, true, "player deposit")
        T.equal(reason, "deposited", "player deposit reason")
        T.equal(#playerContainer.values, 0, "player source removal")
        T.equal(storageA.inventory:getLogicalItemCount(), 1, "storage destination add")
        T.equal(storageB.inventory:getLogicalItemCount(), 0, "other faction unchanged")
        T.equal(provisionWakeups[#provisionWakeups], "faction_a",
            "storage deposit immediately wakes provision scheduler")
        T.equal(#activity(storageA), 1, "successful deposit journal entry")
        T.equal(activity(storageA)[1][Journal.FIELD.OPERATION],
            Journal.OPERATION.STORE, "deposit journal operation")
        T.equal(activity(storageA)[1][Journal.FIELD.ACTOR], "player_a",
            "deposit journal actor")

        ok, reason = Service.RequestPlayerDeposit(playerA, {
            requestId = "deposit:1",
            itemIDs = { tostring(playerItem:getID()) },
        })
        T.equal(ok, false, "duplicate request rejected")
        T.equal(reason, "duplicate_request", "duplicate request reason")
        T.equal(#activity(storageA), 1,
            "rejected transaction entered activity journal")

        local foreignItem = item("Base.Hammer", 1)
        playerContainer:AddItem(foreignItem)
        ok, reason = Service.RequestPlayerDeposit(playerA, {
            requestId = "deposit:foreign",
            storageId = storageB.id,
            itemIDs = { tostring(foreignItem:getID()) },
        })
        T.equal(ok, false, "foreign storage rejected")
        T.equal(reason, "storage_not_owned", "foreign storage reason")
        T.equal(#playerContainer.values, 1, "foreign rejection preserved source")

        storageA.inventory:clear()
        local heavy = item("Base.HeavyTest", 201)
        playerContainer:AddItem(heavy)
        ok, reason = Service.RequestPlayerDeposit(playerA, {
            requestId = "deposit:heavy",
            itemIDs = { tostring(heavy:getID()) },
        })
        T.equal(ok, false, "capacity rejection")
        T.equal(reason, "storage_full", "capacity rejection reason")
        T.equal(#playerContainer.values, 2, "capacity rollback preserved source")
        T.equal(storageA.inventory:getLogicalItemCount(), 0, "capacity rollback preserved destination")

        local storageInternal = Service.Internal
        local C = storageInternal.Constants
        local observedStorageRevision = storageA.revision
        local storageChanged = storageInternal.HasStorageChanged(
            storageA.id, observedStorageRevision)
        T.falsy(storageChanged,
            "unchanged storage revision does not invalidate waiting jobs")
        local reservationRecords = {
            {
                [C.UNIT_WEIGHT] = 150,
                [C.QUANTITY] = 1,
            },
        }
        local reserved, reserveReason = storageInternal.ReserveOutputCapacity(
            storageA, reservationRecords, "lumber:worker_a")
        T.equal(reserved, true, "output capacity reservation")
        local competing, competingReason = storageInternal.ReserveOutputCapacity(
            storageA, reservationRecords, "lumber:worker_b")
        T.equal(competing, false, "competing output reservation rejected")
        T.equal(competingReason, "storage_full",
            "competing output reservation reports capacity")
        T.truthy(storageInternal.ReleaseOutputCapacity("lumber:worker_a"),
            "output capacity reservation released")

        local nails = item("Base.Nails", 0.01)
        T.truthy(Inventory.deposit(storageA.inventory, nails, 100), "nails batch deposit")
        T.equal(storageA.inventory:getLogicalItemCount(), 100, "nails logical quantity")
        T.equal(storageA.inventory:getRecordCount(), 1, "nails batched record")
        local beforeWeight = storageA.inventory:getWeight()
        local beforeRecords = storageA.inventory:getRecordCount()
        ok = Service.DebugUpgrade(playerA, { storageId = storageA.id })
        T.equal(ok, true, "debug tier upgrade")
        T.equal(storageA.tier, 2, "upgraded tier")
        T.equal(storageA.inventory.maxWeight, 250, "upgraded capacity")
        T.equal(storageA.inventory:getWeight(), beforeWeight, "upgrade retained contents")
        T.equal(storageA.inventory:getRecordCount(), beforeRecords, "upgrade retained records")

        Repository.MarkDirty()
        T.truthy(Repository.Save(), "storage save")
        Repository.ByID = {}
        Repository.PrimaryByFaction = {}
        Repository.Loaded = false
        T.truthy(Repository.Load(), "storage load")
        local loaded = Repository.Get(storageA.id)
        T.truthy(loaded, "storage persisted")
        T.equal(loaded.tier, 2, "persisted tier")
        T.equal(loaded.inventory:getLogicalItemCount(), 100, "persisted contents")
        T.equal(loaded.inventory.maxWeight, 250, "capacity rederived from tier")
        T.equal(#activity(loaded), 1, "activity journal persisted")

        local snapshot = Service.BuildSnapshot(playerA)
        T.equal(snapshot.logicalItemCount, 100, "snapshot logical quantity")
        T.equal(#snapshot.rows, 1, "snapshot batched row")
        T.equal(snapshot.rows[1].quantity, 100, "snapshot row quantity")

        InventoryItemFactory = {
            CreateItem = function(fullType)
                return item(fullType, fullType == "Base.Nails" and 0.01 or 1)
            end,
        }
        local withdrawalRevision = loaded.revision
        ok, reason = Service.RequestPlayerWithdrawal(playerA, {
            requestId = "withdraw:1",
            storageId = loaded.id,
            inventoryRevision = loaded.inventory.revision,
            playerContainer = "root",
            records = {{ recordIndex = 1, quantity = 5 }},
        })
        T.equal(ok, true, "player withdrawal: " .. tostring(reason))
        T.equal(reason, "withdrawn", "player withdrawal reason")
        T.equal(loaded.inventory:getLogicalItemCount(), 95,
            "withdrawal removes storage quantity once")
        T.equal(#playerContainer.values, 7,
            "withdrawal materializes items in player inventory")
        T.equal(#activity(loaded), 2, "withdrawal journal entry")
        storageChanged = storageInternal.HasStorageChanged(
            loaded.id, withdrawalRevision)
        T.truthy(storageChanged,
            "removing any stored item invalidates the shared storage revision")
        T.equal(activity(loaded)[2][Journal.FIELD.OPERATION],
            Journal.OPERATION.TAKE, "withdrawal journal operation")
        T.equal(activity(loaded)[2][Journal.FIELD.QUANTITY], 5,
            "withdrawal journal quantity")

        ok, reason = Service.RequestPlayerWithdrawal(playerA, {
            requestId = "withdraw:stale",
            storageId = loaded.id,
            inventoryRevision = loaded.inventory.revision - 1,
            records = {{ recordIndex = 1, quantity = 1 }},
        })
        T.equal(ok, false, "stale withdrawal rejected")
        T.equal(reason, "revision_conflict", "stale withdrawal reason")

        local failingContainer = container({})
        failingContainer.AddItem = function() return nil end
        local failingPlayer = {
            factionKey = "A",
            getUsername = function() return "player_failure" end,
            getInventory = function() return failingContainer end,
            getAccessLevel = function() return "" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
        }
        local beforeRollback = loaded.inventory:getLogicalItemCount()
        local workingFactory = InventoryItemFactory.CreateItem
        InventoryItemFactory.CreateItem = function() return nil end
        ok, reason = Service.RequestPlayerWithdrawal(failingPlayer, {
            requestId = "withdraw:rollback",
            storageId = loaded.id,
            inventoryRevision = loaded.inventory.revision,
            records = {{ recordIndex = 1, quantity = 2 }},
        })
        InventoryItemFactory.CreateItem = workingFactory
        T.equal(ok, false, "failed player destination rejects withdrawal")
        T.equal(loaded.inventory:getLogicalItemCount(), beforeRollback,
            "failed withdrawal restores storage")
        T.equal(next(loaded.inventory.reservations), nil,
            "failed withdrawal releases reservations")

        PNC.Equipment.CreateItem = function(fullType)
            return item(fullType, fullType == "Base.Nails" and 0.01 or 1)
        end
        ok, reason = Service.DebugAction(playerA, {
            storageId = loaded.id,
            debugAction = "add",
            fullType = "Base.Nails",
            quantity = 5,
        })
        T.equal(ok, true, "debug add test item")
        T.equal(loaded.inventory:count("Base.Nails"), 100,
            "debug add item did not reach storage")

        local beforePlanks = loaded.inventory:count("Base.Plank")
        local beforeNails = loaded.inventory:count("Base.Nails")
        local beforeDebugActivity = #activity(loaded)
        ok, reason = Service.DebugAction(playerA, {
            storageId = loaded.id,
            debugAction = "add_many",
            requestId = "debug-build:1",
            products = {
                { fullType = "Base.Plank", quantity = 2 },
                { fullType = "Base.Nails", quantity = 3 },
            },
        })
        T.equal(ok, true, "batch debug add uses storage CRUD")
        T.equal(reason, "added", "batch debug add reason")
        T.equal(loaded.inventory:count("Base.Plank"), beforePlanks + 2,
            "batch debug add stores the requested item")
        T.equal(loaded.inventory:count("Base.Nails"), beforeNails + 3,
            "batch debug add stores every requested quantity")
        T.equal(#activity(loaded), beforeDebugActivity + 2,
            "batch debug add records storage activity for each item type")
        local duplicateOK, duplicateReason = Service.DebugAction(playerA, {
            storageId = loaded.id,
            debugAction = "add_many",
            requestId = "debug-build:1",
            products = {{ fullType = "Base.Plank", quantity = 2 }},
        })
        T.equal(duplicateOK, false, "batch debug add rejects duplicate request")
        T.equal(duplicateReason, "duplicate_request",
            "batch debug add duplicate reason")
        T.equal(loaded.inventory:count("Base.Plank"), beforePlanks + 2,
            "duplicate batch does not change storage")

        for index = 1, 12 do
            T.truthy(Service.RecordActivity(loaded, {
                operation = "STORE",
                actor = "worker_" .. tostring(index),
                fullType = "Base.Nails",
                quantity = index,
                reason = index == 12 and "fishing" or nil,
            }), "public journal API")
        end
        T.equal(#activity(loaded), 10, "journal hard cap")
        T.equal(activity(loaded)[1][Journal.FIELD.ACTOR], "worker_3",
            "journal discarded oldest entry")
        T.equal(activity(loaded)[10][Journal.FIELD.REASON], "fishing",
            "optional extensible reason token")
        local serialized = Repository.SerializeStorage(loaded)
        T.equal(serialized.activityJournal[1], Journal.VERSION,
            "journal serialization version")
        T.equal(#serialized.activityJournal[2].entries, 10,
            "serialized journal hard cap")
        T.equal(#serialized.activityJournal[2].entries[1], 6,
            "compact semantic journal entry")
        local legacyID = "legacy_storage"
        T.equal(Journal.Deserialize({ 1, {{
            Journal.OPERATION.STORE, 123, "legacy_actor",
            serialized.activityJournal[2].entries[1][4], 2, "scavenging",
        }} }, legacyID), false, "old journal payload is rejected")
        T.equal(#Journal.Snapshot(legacyID), 0,
            "old journal payload resets to an empty journal")
        snapshot = Service.BuildSnapshot(playerA)
        T.equal(#snapshot.activity, 10, "snapshot activity cap")
        T.equal(snapshot.access.writable, true, "snapshot exposes writable base access")
        getText = function(key) return key end
        getItemNameFromFullType = function(fullType)
            return fullType == "Base.Nails" and "Nails" or fullType
        end
        local ActivityPresentation = require
            "PNC/UI/Communities/PNC_ColonyStorageActivityPresentation"
        local activityRows = ActivityPresentation.Rows(snapshot.activity)
        T.equal(#activityRows, 10, "activity presentation row count")
        T.truthy(string.find(activityRows[1].message,
            "worker_12 stored 12 x Nails", 1, true),
            "structured activity translated at render time")
        T.truthy(string.find(activityRows[1].message, "(fishing)", 1, true),
            "activity reason presentation")

        PNC.Inventory.EnsureRecordInventory = function(record)
            return record.inventory
        end
        PNC.Inventory.RemoveItems = function(record, ids)
            for _, id in ipairs(ids or {}) do
                if not record.inventory.items[id] then return false end
            end
            for _, id in ipairs(ids or {}) do
                record.inventory.items[id] = nil
            end
            record.inventory.revision = record.inventory.revision + 1
            return true
        end
        PNC.Inventory.ApplyDelta = function(record, operations)
            for _, operation in ipairs(operations or {}) do
                local compact = record.inventory.items[operation.itemID]
                if not compact then return false end
                if operation.stack then compact.stack = operation.stack end
            end
            record.inventory.revision = record.inventory.revision + 1
            return true
        end
        PNC.Inventory.RebuildCaches = function() return true end
        local courierNPC = {
            id = "npc:courier", name = "Courier", alive = true,
            runtime = {}, inventory = {
                revision = 0, cachedWeight = 0, maxWeight = 20,
                equipped = {}, worn = {}, attached = {},
                items = {
                    cargo = { id = "cargo", type = "Base.Bandage",
                        container = "root", stack = 2 },
                    favorite = { id = "favorite", type = "Base.Hammer",
                        container = "root", stack = 1, fav = true },
                    identity_card = { id = "identity_card", type = "Base.IDcard",
                        container = "root", stack = 1,
                        customName = "ID Card: Courier" },
                },
                containers = { root = {
                    id = "root", items = { "cargo", "favorite", "identity_card" },
                    maxWeight = 20,
                } },
            },
        }
        PNC.Registry.Get = function(id)
            return id == courierNPC.id and courierNPC or nil
        end
        PNC.Registry.GetLiveZombie = function() return nil end
        PNC.Registry.MarkDirty = function() end
        PNC.CompanionCommands = {
            IsOwnedByPlayer = function(record)
                return record == courierNPC
            end,
        }
        local courierAtHome = false
        PNC.HomeDutyService = {
            IsAtHome = function() return courierAtHome end,
            SendHome = function()
                return true, "RETURNING_HOME", { journeyId = "courier:journey" }
            end,
        }
        local courierOK, courierReason = Service.RequestNPCCourierDeposit(playerA, {
            requestId = "courier:1", npcId = courierNPC.id,
            storageId = loaded.id,
        })
        T.equal(courierOK, true, "courier job accepted away from home")
        T.equal(courierReason, "courier_returning_home", "courier return status")
        T.equal(courierNPC.runtime.storageCourier.state, "RETURNING_HOME",
            "courier exposes in-progress state")
        courierAtHome = true
        local completed, completionReason = Service.CompleteNPCCourier(courierNPC)
        T.equal(completed, true, "courier deposits after reaching home")
        T.equal(completionReason, "deposited", "courier completion reason")
        T.equal(courierNPC.runtime.storageCourier.state, "COMPLETED",
            "courier exposes completion state")
        T.equal(courierNPC.inventory.items.cargo, nil,
            "courier removes deposited compact cargo")
        T.truthy(courierNPC.inventory.items.favorite,
            "courier preserves favorite items")
        T.truthy(courierNPC.inventory.items.identity_card,
            "courier preserves forbidden identity cards")
        local forbiddenDeposit, forbiddenReason = Service.RequestNPCDeposit(playerA, {
            requestId = "courier:forbidden-direct", npcId = courierNPC.id,
            storageId = loaded.id, itemID = "identity_card", quantity = 1,
            inventoryRevision = courierNPC.inventory.revision,
        })
        T.equal(forbiddenDeposit, false,
            "direct NPC deposit rejects legacy identity card")
        T.equal(forbiddenReason, "item_off_limits",
            "forbidden identity card deposit reason")

        ok, reason = Service.DebugAction(playerA, {
            storageId = loaded.id,
            debugAction = "add",
            fullType = "Base.Money",
            quantity = 2,
        })
        T.equal(ok, true, "production activity test money")
        PNC.SupplyInventory = { Commands = {
            AddCoreRecords = function(_, records)
                local ids = {}
                for index = 1, #records do ids[index] = "carried:" .. tostring(index) end
                return true, nil, { itemIDs = ids }
            end,
        } }
        local productionReservation = T.truthy(Service.ReserveProductionMaterials(
            loaded.id, {{ itemTypes = { "Base.Money" }, amount = 2 }},
            "construction:test"))
        local collected, collection = Service.CollectProductionReservation(
            productionReservation.id, "work:test", "construction_materials",
            loaded.id, { id = "npc:builder", name = "Ahmad Stahl" })
        T.equal(collected, true, "NPC collected construction money")
        T.equal(#collection.itemIds, 1, "collected stack projected to NPC inventory")
        local productionActivity = activity(loaded)
        local latestProductionActivity = productionActivity[#productionActivity]
        T.equal(latestProductionActivity[Journal.FIELD.OPERATION],
            Journal.OPERATION.TAKE, "production collection journal operation")
        T.equal(latestProductionActivity[Journal.FIELD.ACTOR], "Ahmad Stahl",
            "production collection journal actor")
        T.equal(latestProductionActivity[Journal.FIELD.QUANTITY], 2,
            "production collection journal quantity")
        T.equal(latestProductionActivity[Journal.FIELD.REASON], "construction",
            "production collection journal reason")

        -- MP replication regression: player deposit/withdrawal MUST sync native containers
        local removedSyncCalls, addedSyncCalls = 0, 0
        local prevIsServer = isServer
        local prevSendRemove = sendRemoveItemFromContainer
        local prevSendAdd = sendAddItemToContainer
        isServer = function() return true end
        sendRemoveItemFromContainer = function() removedSyncCalls = removedSyncCalls + 1 end
        sendAddItemToContainer = function() addedSyncCalls = addedSyncCalls + 1 end
        local mpOats = item("Base.OatsRaw", 0.5)
        mpOats.getContainer = function(self) return self.owner end
        playerA:getInventory():AddItem(mpOats)
        local mpDepOK, mpDepReason = Service.RequestPlayerDeposit(playerA, {
            requestId = "mp:deposit:1",
            storageId = loaded.id,
            itemIDs = { mpOats:getID() },
        })
        T.equal(mpDepOK, true, "MP player deposit succeeds: " .. tostring(mpDepReason))
        T.equal(removedSyncCalls, 1, "MP player deposit emits sendRemoveItemFromContainer")
        local mpWdOK, mpWdReason = Service.RequestPlayerWithdrawal(playerA, {
            requestId = "mp:withdraw:1",
            storageId = loaded.id,
            inventoryRevision = loaded.inventory.revision,
            records = { { recordIndex = #loaded.inventory.records, quantity = 1 } },
        })
        T.equal(mpWdOK, true, "MP player withdrawal succeeds: " .. tostring(mpWdReason))
        T.equal(addedSyncCalls, 1, "MP player withdrawal emits sendAddItemToContainer")
        isServer = prevIsServer
        sendRemoveItemFromContainer = prevSendRemove
        sendAddItemToContainer = prevSendAdd
    end)

    T.test("companion_camp_site_hint", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local roomDefinition = {
            getIDString = function() return "test-room" end,
            getName = function() return "bedroom" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getX2 = function() return 12 end,
            getY2 = function() return 12 end,
            getZ = function() return 0 end,
        }
        local room = {}
        local building = {
            getID = function() return "test-building-runtime" end,
            getDef = function()
                return { getIDString = function() return "test-building" end }
            end,
            rooms = { room },
            isToxic = function() return false end,
            isResidential = function() return true end,
        }
        local roomSquare = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getRoom = function() return room end,
            isInARoom = function() return true end,
            isFree = function() return true end,
            getObjects = function() return {} end,
        }
        local roomSquareFar = {
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getRoom = function() return room end,
            isInARoom = function() return true end,
            isFree = function() return true end,
            getObjects = function() return {} end,
        }
        room.getRoomDef = function() return roomDefinition end
        room.getBuilding = function() return building end
        room.getSquares = function() return { roomSquare, roomSquareFar } end
        room.getFreeTile = function() return roomSquare end

        local campfire = {
            getID = function() return 77 end,
            getX = function() return 14 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local campfireSquare = {
            getX = function() return 14 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getCampfire = function() return campfire end,
            getObjects = function() return {} end,
        }
        local squares = {
            ["10:10:0"] = roomSquare,
            ["11:10:0"] = roomSquareFar,
            ["14:10:0"] = campfireSquare,
        }
        local cell = {
            getBuildingList = function() return { building } end,
            getGridSquare = function(_, x, y, z)
                return squares[tostring(x) .. ":" .. tostring(y) .. ":"
                    .. tostring(z)]
            end,
        }
        local locatorCalls = 0

        PNC = {
            NearbyResourceLocator = {
                FindObject = function()
                    locatorCalls = locatorCalls + 1
                    return nil
                end,
            },
            FacilityInteractionTargets = {},
            ConvoEngine = {},
        }
        getCell = function() return cell end

        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticCampSite.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry.lua")
        T.load("ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua")
        T.load("ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticCampSiteResolver.lua")

        local Resolver = PNC.ConvoEngine.CampSiteResolver
        local CampSite = PNC.ConvoEngine.CampSite
        local player = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        local roomHint = {
            version = 1,
            kind = "camp_site",
            scope = "room",
            siteScope = "room",
            siteID = "room:test-building:test-room",
            roomID = "test-room",
            buildingID = "test-building",
            -- The client points at the far side of the room. The server must keep
            -- the room identity but choose the nearer server-owned movement anchor.
            x = 11.5,
            y = 10.5,
            z = 0,
            radius = 32,
            score = 1,
        }

        local roomSite, roomReason = Resolver.ValidateClientSite({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.HERE,
            clientHint = roomHint,
        }, {
            selectionOrigin = player,
            player = player,
            cell = cell,
        })
        T.truthy(roomSite, "authoritative room validation accepts the exact hint")
        T.equal(roomReason, nil, "room hint validation has no failure reason")
        T.equal(roomSite.scope, "room", "room hint validation keeps room scope")
        T.equal(roomSite.siteID, roomHint.siteID,
            "room hint validation derives the stable room identity")
        T.truthy(roomSite.roomBounds,
            "room hint validation uses server-owned room bounds")
        T.equal(roomSite.x, 10.5,
            "room validation replaces the raw client square with a bounded anchor")
        T.equal(roomSite.movementX, 10.5,
            "room validation exposes the authoritative movement anchor")
        T.equal(locatorCalls, 0,
            "room hint validation does not invoke the broad world locator")

        local campfireSite, campfireReason = Resolver.ValidateClientSite({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.HERE,
            clientHint = {
                version = 1,
                kind = "campfire",
                scope = "campfire",
                siteScope = "campfire",
                campfireID = "campfire@14:10:0",
                x = 14.5,
                y = 10.5,
                z = 0,
                radius = 32,
                score = 1,
            },
        }, {
            selectionOrigin = player,
            player = player,
            cell = cell,
        })
        T.truthy(campfireSite,
            "authoritative campfire validation accepts the exact loaded square")
        T.equal(campfireReason, nil, "campfire hint validation has no failure reason")
        T.equal(campfireSite.scope, "campfire",
            "campfire hint validation keeps campfire scope")
        T.equal(campfireSite.campfireID, "campfire@14:10:0",
            "campfire hint validation keeps the server-owned fire identity")
        T.equal(locatorCalls, 0,
            "campfire hint validation does not invoke the broad world locator")

        local legacyCampfireSite, legacyCampfireReason = Resolver.ValidateClientSite({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.HERE,
            clientHint = {
                version = 1,
                kind = "campfire",
                scope = "campfire",
                siteScope = "campfire",
                campfireID = "campfire:14:10:0:-1",
                x = 14.5,
                y = 10.5,
                z = 0,
                radius = 32,
                score = 1,
            },
        }, {
            selectionOrigin = player,
            player = player,
            cell = cell,
        })
        T.truthy(legacyCampfireSite,
            "server validation accepts the legacy client GlobalObject identity")
        T.equal(legacyCampfireReason, nil,
            "legacy GlobalObject identity has no stale-hint failure reason")
        T.equal(legacyCampfireSite.campfireID, "campfire@14:10:0",
            "legacy client identity resolves to the canonical server identity")
        T.equal(locatorCalls, 0,
            "legacy campfire validation remains bounded and locator-free")

        local staleRoomHint = {}
        for key, value in pairs(roomHint) do staleRoomHint[key] = value end
        staleRoomHint.siteID = "room:other-building:other-room"
        local staleSite, staleReason = Resolver.ValidateClientSite({
            kind = CampSite.KIND,
            scope = "here",
            clientHint = staleRoomHint,
        }, {
            selectionOrigin = player,
            cell = cell,
        })
        T.falsy(staleSite, "stale room identity is rejected")
        T.equal(staleReason, "camp_room_hint_stale",
            "stale room identity reports a bounded validation reason")

        local notLoadedSite, notLoadedReason = Resolver.ValidateClientSite({
            kind = CampSite.KIND,
            scope = "here",
            clientHint = {
                version = 1,
                kind = "camp_site",
                scope = "room",
                siteScope = "room",
                x = 30.5,
                y = 30.5,
                z = 0,
                radius = 32,
            },
        }, {
            selectionOrigin = player,
            cell = cell,
        })
        T.falsy(notLoadedSite, "an unloaded hinted square is rejected")
        T.equal(notLoadedReason, "camp_room_hint_not_loaded",
            "unloaded hinted square reports a bounded validation reason")
    end)

    T.test("courier_unified_home_deposit", function()
        -- Regression coverage for unified go-home + courier bulk deposit + multi-NPC abstract handoff.
        -- uses shared kernel T
        T.addPackagePaths()

        local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"

        local nowMs = 1000
        local worldHour = 0
        local records = {}
        local liveBodies = {}
        local cancelledTasks = {}
        local releasedWorkers = {}
        local nearestByID = {}

        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = deepCopy(v) end
            return out
        end

        local function makeNativeContainer()
            local items = {}
            local container = {}
            function container:getItems()
                return {
                    size = function() return #items end,
                    get = function(_, idx) return items[idx + 1] end,
                }
            end
            function container:AddItem(item)
                items[#items + 1] = item
                item._container = container
                return item
            end
            function container:DoRemoveItem(item)
                for i = 1, #items do
                    if items[i] == item then
                        table.remove(items, i)
                        item._container = nil
                        return true
                    end
                end
                return false
            end
            function container:_raw() return items end
            return container
        end

        local function makeNativeItem(fullType, weight, nestedContainer)
            local item = {
                _fullType = fullType,
                _weight = weight or 1.0,
                _container = nil,
                _nested = nestedContainer,
            }
            function item:getFullType() return self._fullType end
            function item:getType() return self._fullType end
            function item:getActualWeight() return self._weight end
            function item:getWeight() return self._weight end
            function item:getContainer() return self._container end
            function item:getItemContainer() return self._nested end
            function item:getInventory() return self._nested end
            function item:isEquipped() return self._equipped == true end
            return item
        end

        local function makeBody(rootContainer, equippedSet)
            equippedSet = equippedSet or {}
            return {
                getInventory = function() return rootContainer end,
                isEquipped = function(_, item) return equippedSet[item] == true end,
                isAttachedItem = function() return false end,
            }
        end

        local baseRecord = {
            id = "base:1",
            communityID = "colony:1",
            baseZoneId = "zone:1",
            x = 500,
            y = 500,
            z = 0,
            radius = 6,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                ORDER_TRAVEL = "travel",
                ORDER_FOLLOW = "follow",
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
                TRAVEL_LIVE_MAX_DISTANCE = 64,
                TRAVEL_ABSTRACT_REENTRY_MARGIN = 8,
                MATERIALIZE_DISTANCE = 28,
                ABSTRACT_DISTANCE = 40,
                LIVE_BODY_RETIRE_DISTANCE = 40,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    nowMs = nowMs + 1
                    return tostring(prefix) .. ":" .. tostring(nowMs)
                end,
                DeepCopy = deepCopy,
                LogWarn = function() end,
                LogInfo = function() end,
                ResolvePlayerByUsername = function(name) return tostring(name) == "psychopatz" and { getUsername = function() return "psychopatz" end, getOnlineID = function() return 1 end } or nil end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                ForEach = function(cb)
                    for id, rec in pairs(records) do cb(rec, id) end
                end,
                MarkDirty = function() end,
                GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
            },
            Network = {
                QueueRosterDelta = function() end,
                BroadcastRecord = function() end,
                SendCharacterPayload = function() end,
            },
            Scheduler = { SLOT_MS = 50, Schedule = function() end },
            SimulationClock = { Wake = function() end },
            SpatialIndex = { UpdateNPC = function() end },
            BehaviorCommon = {},
            OrderSystem = {
                Normalizers = { travel = true },
                SetOrder = function(record, order)
                    record.orderSpec = order
                    record.runtime = record.runtime or {}
                    if order and order.kind == "follow" then
                        record.runtime.followOrderActive = true
                    else
                        record.runtime.followOrderActive = nil
                    end
                end,
            },
            TaskLeaseService = {
                ForNPC = function(id)
                    local r = records[tostring(id)]
                    return r and r.runtime and r.runtime.mockLease or nil
                end,
            },
            Tasking = {
                Commands = {
                    CancelForNPC = function(id, reason)
                        cancelledTasks[tostring(id)] = tostring(reason)
                        local r = records[tostring(id)]
                        if r and r.runtime then r.runtime.mockLease = nil end
                        return true
                    end,
                },
            },
            WorkService = {
                Commands = {
                    ReleaseWorker = function(id, reason)
                        releasedWorkers[tostring(id)] = tostring(reason)
                        local r = records[tostring(id)]
                        if r and r.runtime then r.runtime.workOrderId = nil end
                        return true
                    end,
                },
            },
            CompanionCommands = {
                IsOwnedByPlayer = function() return true end,
            },
            BaseService = {
                Get = function(id) return tostring(id) == "base:1" and baseRecord or nil end,
                GetByCommunity = function() return baseRecord end,
                GetForColony = function() return baseRecord end,
                GetForFaction = function() return baseRecord end,
                GetForPlayer = function() return baseRecord end,
            },
            StockpileAccessService = {
                FindNearest = function(baseId)
                    if tostring(baseId) == "base:1" then
                        return { id = "stockpile:1", x = 500, y = 500, z = 0, radius = 6 }
                    end
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(record)
                    record.inventory = record.inventory or {
                        revision = 1,
                        items = {},
                        containers = { root = { id = "root", items = {} } },
                    }
                    return record.inventory
                end,
                RemoveItems = function(record, itemIDs)
                    local inv = record.inventory
                    for _, itemID in ipairs(itemIDs) do
                        local item = inv.items[itemID]
                        if item then
                            local cid = item.container or "root"
                            local c = inv.containers[cid]
                            if c and c.items then
                                for i = #c.items, 1, -1 do
                                    if c.items[i] == itemID then table.remove(c.items, i) end
                                end
                            end
                            if item.bagContainer then
                                inv.containers[item.bagContainer] = nil
                            end
                            inv.items[itemID] = nil
                        end
                    end
                    inv.revision = (tonumber(inv.revision) or 0) + 1
                    return true
                end,
                ApplyDelta = function(record, ops)
                    for _, op in ipairs(ops) do
                        if op.op == "update" and record.inventory.items[op.itemID] then
                            record.inventory.items[op.itemID].stack = op.stack
                        end
                    end
                    record.inventory.revision = (tonumber(record.inventory.revision) or 0) + 1
                    return true
                end,
                RestoreSnapshot = function(record, snap)
                    record.inventory = deepCopy(snap)
                end,
            },
        }

        PNC.Presence = PNC.Presence or {}
        PNC.Presence.Internal = PNC.Presence.Internal or {}
        PNC.Presence.Internal.FindNearestPlayer = function(record)
            return nearestByID[record.id]
        end

        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        -- Load real Travel + Presence Decisions
        T.load(SHARED .. "Travel/PNC_Travel_Route.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Providers.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Arrivals.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Model.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Projection.lua")
        T.load(SHARED .. "Travel/PNC_Travel_Service.lua")
        T.load(SHARED .. "Presence/PNC_Presence/PNC_Presence_Decisions.lua")

        -- Load real HomeDutyService
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function(id)
                    if tostring(id) == "zone:1" then
                        return {
                            geometry = {
                                levels = { [0] = { rows = {
                                    [495] = { 495, 505 },
                                    [500] = { 495, 505 },
                                    [505] = { 495, 505 },
                                } } },
                                minX = 495, maxX = 505, minY = 495, maxY = 505,
                            },
                        }
                    end
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(region, x, y)
                    return x >= region.minX and x <= region.maxX
                        and y >= region.minY and y <= region.maxY
                end,
            }
        end
        T.load(SERVER .. "Production/PNC_HomeDutyService.lua")

        -- Minimal Storage Repository + Definitions for real ColonyStorageService
        local storageCapacity = 100
        local storageObj = {
            id = "storage:1",
            tier = 1,
            revision = 1,
            ownerFactionId = "faction:1",
            inventory = CoreInventory.createVirtualInventory({ maxWeight = 100 }),
        }

        PNC.ColonyStorageDefinitions = {
            GetCapacity = function() return storageCapacity end,
        }
        PNC.ColonyStorageRepository = {
            Get = function(id) return tostring(id) == "storage:1" and storageObj or nil end,
            MarkDirty = function() end,
        }
        package.preload["PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"] = function()
            return PNC.ColonyStorageDefinitions
        end
        package.preload["PNC/Colony/Storage/PNC_ColonyStorageRepository"] = function()
            return PNC.ColonyStorageRepository
        end

        package.preload["PNC/Core/Inventory/PNC_InventoryItemState"] = function()
            return {
                Encode = function(item, qty)
                    local typeId = CoreInventory.getItemTypeId(item.type, true)
                    local rec = {}
                    rec[C.TYPE_ID] = typeId
                    rec[C.QUANTITY] = qty or 1
                    rec[C.UNIT_WEIGHT] = tonumber(item.weight) or 1.0
                    return rec
                end,
            }
        end

        PNC.ColonyStorageService = PNC.ColonyStorageService or { Internal = {} }
        PNC.ColonyStorageService.Internal = PNC.ColonyStorageService.Internal or {}
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Internal.lua")
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_SourceAdapters.lua")
        T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Deposits.lua")

        local StorageService = PNC.ColonyStorageService
        StorageService.Metrics = { deposits = 0, transferFailures = 0, capacityRejects = 0 }
        StorageService.ProcessedRequests = {}
        StorageService.ResolveForPlayer = function() return storageObj end
        StorageService.BuildPlayerAccess = function()
            return { hasStockpile = true, baseId = "base:1" }
        end

        local player = { getUsername = function() return "psychopatz" end }

        -- =========================================================================
        -- TEST 1: Following NPC ordered to Deposit All to Storage overrides follow
        --         via unified HomeDutyService.DispatchReturnHome and completes on arrival
        -- =========================================================================
        local follower = {
            id = "npc:alta",
            name = "Alta patz",
            alive = true,
            x = 100,
            y = 100,
            z = 0,
            presenceState = "abstract",
            affiliation = { communityID = "colony:1" },
            orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
            runtime = {
                followOrderActive = true,
                mockLease = { id = "lease:1" },
                workOrderId = "work:1",
            },
            inventory = {
                revision = 1,
                items = {
                    worn_bag = {
                        id = "worn_bag", type = "Base.Bag_Schoolbag", stack = 1,
                        weight = 1.0, wornSlot = "Back", bagContainer = "bag_1",
                        container = "root",
                    },
                    canned = {
                        id = "canned", type = "Base.TinnedBeans", stack = 2,
                        weight = 0.8, container = "bag_1",
                    },
                    paper_bag = {
                        id = "paper_bag", type = "Base.PaperBag", stack = 1,
                        weight = 0.1, bagContainer = "bag_2", container = "root",
                    },
                    chips = {
                        id = "chips", type = "Base.Crisps", stack = 1,
                        weight = 0.2, container = "bag_2",
                    },
                    id_card = {
                        id = "id_card", type = "Base.IDcard", stack = 1,
                        weight = 0.01, container = "root",
                    },
                },
                containers = {
                    root = { id = "root", items = { "worn_bag", "paper_bag", "id_card" } },
                    bag_1 = { id = "bag_1", items = { "canned" } },
                    bag_2 = { id = "bag_2", items = { "chips" } },
                },
            },
        }
        records[follower.id] = follower

        local ok, reason = StorageService.RequestNPCCourierDeposit(player, {
            requestId = "req:1",
            npcId = follower.id,
            storageId = "storage:1",
        })
        T.equal(ok, true, "following NPC accepts Deposit All to Storage")
        T.equal(reason, "courier_returning_home", "courier enters RETURNING_HOME")
        T.equal(cancelledTasks[follower.id], "storage_courier_requested",
            "unified DispatchReturnHome cancelled active task")
        T.equal(releasedWorkers[follower.id], "storage_courier_requested",
            "unified DispatchReturnHome released active work order")
        T.equal(follower.orderSpec.kind, "travel", "follow order replaced by durable travel")
        T.falsy(follower.runtime.followOrderActive, "followOrderActive cleared")

        -- Advance abstract travel to arrival
        worldHour = worldHour + 10
        PNC.Travel.Service.Advance(follower, worldHour)
        T.equal(follower.runtime.storageCourier.state, "COMPLETED",
            "arrival at home automatically completes courier deposit")
        T.equal(follower.inventory.items.canned, nil, "bagged food deposited")
        T.equal(follower.inventory.items.chips, nil, "unequipped paper bag contents deposited")
        T.equal(follower.inventory.items.paper_bag, nil, "emptied unequipped paper bag deposited")
        T.truthy(follower.inventory.items.worn_bag, "worn backpack preserved")
        T.truthy(follower.inventory.items.id_card, "forbidden ID card preserved")

        -- =========================================================================
        -- TEST 2: Live NPC with nested bags removes physical items recursively
        --         without touching worn items of the same fullType
        -- =========================================================================
        local rootPhys = makeNativeContainer()
        local backpackPhys = makeNativeContainer()
        local paperBagPhys = makeNativeContainer()

        local physWornBackpack = makeNativeItem("Base.Bag_Schoolbag", 1.0, backpackPhys)
        physWornBackpack._equipped = true
        local physWornSneakers = makeNativeItem("Base.Shoes_TrainerTINT", 1.0)
        physWornSneakers._equipped = true
        local physSpareSneakers = makeNativeItem("Base.Shoes_TrainerTINT", 1.0)
        local physRadish = makeNativeItem("Base.RedRadish", 0.3)
        local physPaperBag = makeNativeItem("Base.PaperBag", 0.1, paperBagPhys)
        local physCherry = makeNativeItem("Base.Cherry", 0.2)

        rootPhys:AddItem(physWornBackpack)
        rootPhys:AddItem(physWornSneakers)
        rootPhys:AddItem(physPaperBag)
        backpackPhys:AddItem(physSpareSneakers)
        backpackPhys:AddItem(physRadish)
        paperBagPhys:AddItem(physCherry)

        local liveNPC = {
            id = "npc:live1",
            name = "Live Courier",
            alive = true,
            x = 500,
            y = 500,
            z = 0,
            presenceState = "live",
            affiliation = { communityID = "colony:1" },
            runtime = {},
            inventory = {
                revision = 1,
                items = {
                    worn_pack = {
                        id = "worn_pack", type = "Base.Bag_Schoolbag", stack = 1,
                        weight = 1.0, wornSlot = "Back", bagContainer = "b_pack",
                        container = "root",
                    },
                    worn_shoes = {
                        id = "worn_shoes", type = "Base.Shoes_TrainerTINT", stack = 1,
                        weight = 1.0, wornSlot = "Shoes", container = "root",
                    },
                    spare_shoes = {
                        id = "spare_shoes", type = "Base.Shoes_TrainerTINT", stack = 1,
                        weight = 1.0, container = "b_pack",
                    },
                    radish = {
                        id = "radish", type = "Base.RedRadish", stack = 1,
                        weight = 0.3, container = "b_pack",
                    },
                    unequip_bag = {
                        id = "unequip_bag", type = "Base.PaperBag", stack = 1,
                        weight = 0.1, bagContainer = "b_paper", container = "root",
                    },
                    cherry = {
                        id = "cherry", type = "Base.Cherry", stack = 1,
                        weight = 0.2, container = "b_paper",
                    },
                },
                containers = {
                    root = { id = "root", items = { "worn_pack", "worn_shoes", "unequip_bag" } },
                    b_pack = { id = "b_pack", items = { "spare_shoes", "radish" } },
                    b_paper = { id = "b_paper", items = { "cherry" } },
                },
            },
        }
        records[liveNPC.id] = liveNPC
        liveBodies[liveNPC.id] = makeBody(rootPhys, {
            [physWornBackpack] = true,
            [physWornSneakers] = true,
        })

        local liveOk, liveReason, liveDetails = StorageService.RequestNPCCourierDeposit(player, {
            requestId = "req:2",
            npcId = liveNPC.id,
            storageId = "storage:1",
        })
        T.equal(liveOk, true, "live NPC at home completes deposit immediately")
        T.equal(liveReason, "deposited", "live deposit succeeded")
        T.equal(liveDetails and liveDetails.liveMirrorShortfall, nil,
            "recursive physical scan removes nested bag items with zero mirror shortfall")
        T.equal(#backpackPhys:_raw(), 0, "physical backpack emptied of spare shoes and radish")
        T.equal(#paperBagPhys:_raw(), 0, "physical paper bag emptied of cherry")
        T.equal(#rootPhys:_raw(), 2, "physical root keeps only worn backpack and worn sneakers")
        T.truthy(liveNPC.inventory.items.worn_pack, "compact worn backpack kept")
        T.truthy(liveNPC.inventory.items.worn_shoes, "compact worn sneakers kept")
        T.equal(liveNPC.inventory.items.spare_shoes, nil, "compact spare sneakers deposited")
        T.equal(liveNPC.inventory.items.unequip_bag, nil, "compact unequipped paper bag deposited")

        -- =========================================================================
        -- TEST 3: Unequipped bag containing a favorite item keeps bag + favorite,
        --         still deposits non-favorite items inside it
        -- =========================================================================
        local favNPC = {
            id = "npc:fav",
            name = "Fav Holder",
            alive = true,
            x = 500,
            y = 500,
            z = 0,
            presenceState = "abstract",
            affiliation = { communityID = "colony:1" },
            runtime = {},
            inventory = {
                revision = 1,
                items = {
                    plastic_bag = {
                        id = "plastic_bag", type = "Base.Plasticbag", stack = 1,
                        weight = 0.1, bagContainer = "b_plas", container = "root",
                    },
                    fav_item = {
                        id = "fav_item", type = "Base.WaterBottleFull", stack = 1,
                        weight = 1.0, fav = true, container = "b_plas",
                    },
                    loose_food = {
                        id = "loose_food", type = "Base.Apple", stack = 1,
                        weight = 0.2, container = "b_plas",
                    },
                },
                containers = {
                    root = { id = "root", items = { "plastic_bag" } },
                    b_plas = { id = "b_plas", items = { "fav_item", "loose_food" } },
                },
            },
        }
        records[favNPC.id] = favNPC
        local favOk = StorageService.RequestNPCCourierDeposit(player, {
            requestId = "req:3",
            npcId = favNPC.id,
            storageId = "storage:1",
        })
        T.equal(favOk, true, "deposit with favorite inside unequipped bag succeeds")
        T.equal(favNPC.inventory.items.loose_food, nil, "non-favorite item inside bag deposited")
        T.truthy(favNPC.inventory.items.fav_item, "favorite item preserved")
        T.truthy(favNPC.inventory.items.plastic_bag, "unequipped bag holding favorite preserved")

        -- =========================================================================
        -- TEST 4: Nearly-full storage deposits what fits (partial deposit)
        -- =========================================================================
        storageCapacity = storageObj.inventory:getWeight() + 2.5
        local partialNPC = {
            id = "npc:partial",
            name = "Hauler",
            alive = true,
            x = 500,
            y = 500,
            z = 0,
            presenceState = "abstract",
            affiliation = { communityID = "colony:1" },
            runtime = {},
            inventory = {
                revision = 1,
                items = {
                    a_item = { id = "a_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
                    b_item = { id = "b_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
                    c_item = { id = "c_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
                    d_item = { id = "d_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
                },
                containers = {
                    root = { id = "root", items = { "a_item", "b_item", "c_item", "d_item" } },
                },
            },
        }
        records[partialNPC.id] = partialNPC
        local partOk, _, partDetails = StorageService.RequestNPCCourierDeposit(player, {
            requestId = "req:4",
            npcId = partialNPC.id,
            storageId = "storage:1",
        })
        T.equal(partOk, true, "partial deposit succeeds when storage has partial room")
        T.equal(partialNPC.runtime.storageCourier.reason, "deposited_partial",
            "courier records deposited_partial reason")
        T.equal(partDetails and partDetails.skippedCount, 2, "2 items skipped due to capacity")
        local remaining = 0
        for _ in pairs(partialNPC.inventory.items) do remaining = remaining + 1 end
        T.equal(remaining, 2, "exact 2 remaining items kept on NPC")

        -- =========================================================================
        -- TEST 5: Multi-NPC squad (4 companions) sent home together stay abstract
        --         across the 28-tile handoff ring without bouncing back to LIVE
        -- =========================================================================
        local squad = {}
        for i = 1, 4 do
            local rec = {
                id = "npc:squad_" .. tostring(i),
                name = "Squad " .. tostring(i),
                alive = true,
                x = 100 + i,
                y = 100,
                z = 0,
                presenceState = "live",
                affiliation = { communityID = "colony:1" },
                orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
                runtime = { followOrderActive = true },
            }
            records[rec.id] = rec
            squad[i] = rec
            local sent = PNC.HomeDutyService.DispatchReturnHome(
                rec, "base:1", "companion_command", { allowFollowOverride = true })
            T.equal(sent, true, "squad member " .. i .. " sent home")
            -- At 29 tiles from player, all 4 hand off to abstract
            nearestByID[rec.id] = { distSq = 29 * 29 }
            T.equal(PNC.Presence.ShouldAbstract(rec, nearestByID[rec.id]), true,
                "squad member " .. i .. " abstracts at 29 tiles")
            rec.presenceState = "abstract"
            PNC.Travel.Service.OnAbstracted(rec, nil)
            -- Player shifts slightly so dist is 25 tiles (inside 28, outside 20 hysteresis):
            -- none of the 4 should bounce back to LIVE!
            nearestByID[rec.id] = { distSq = 25 * 25 }
            local mat = PNC.Presence.ShouldMaterialize(rec, nearestByID[rec.id])
            T.equal(mat, false, "squad member " .. i .. " stays abstract at 25 tiles (hysteresis)")
        end

        worldHour = worldHour + 10
        local advanced = PNC.Travel.Service.RefreshAbstractPositions(nowMs + 1000, true)
        T.truthy(advanced >= 4, "RefreshAbstractPositions advanced all 4 squad members")
        for i = 1, 4 do
            T.equal(squad[i].travel.state, "arrived",
                "squad member " .. i .. " reached home")
        end


        -- =========================================================================
        -- TEST 6: Survival reserve keeps 1 water + 1 clean bandage + equipped ammo,
        --         still deposits surplus water, dirty bandages, and loot
        -- =========================================================================
        storageCapacity = 500
        storageObj.inventory.maxWeight = 500
        local radioNotices = {}
        PNC.AbstractAftermathService = {
            BroadcastOutcome = function(event, _at)
                radioNotices[#radioNotices + 1] = {
                    kind = event and event.kind,
                    x = event and event.x,
                    y = event and event.y,
                    msg = event and event.text,
                }
            end,
        }

        local survivorNPC = {
            id = "npc:surv",
            name = "Rick",
            alive = true,
            x = 500,
            y = 500,
            z = 0,
            presenceState = "abstract",
            affiliation = { communityID = "colony:1" },
            runtime = {},
            inventory = {
                revision = 1,
                items = {
                    pistol = {
                        id = "pistol", type = "Base.Pistol", stack = 1,
                        weight = 1.5, equipSlot = "primary", ammoType = "Base.Bullets9mm",
                        container = "root",
                    },
                    ammo_9mm = {
                        id = "ammo_9mm", type = "Base.Bullets9mm", stack = 15,
                        weight = 0.02, container = "root",
                    },
                    water_1 = {
                        id = "water_1", type = "Base.WaterBottleFull", stack = 1,
                        weight = 0.8, container = "root",
                    },
                    water_2 = {
                        id = "water_2", type = "Base.WaterBottleFull", stack = 1,
                        weight = 0.8, container = "root",
                    },
                    bandage_1 = {
                        id = "bandage_1", type = "Base.Bandage", stack = 1,
                        weight = 0.1, container = "root",
                    },
                    bandage_2 = {
                        id = "bandage_2", type = "Base.Bandage", stack = 1,
                        weight = 0.1, container = "root",
                    },
                    dirty_rag = {
                        id = "dirty_rag", type = "Base.BandageDirty", stack = 1,
                        weight = 0.1, container = "root",
                    },
                    loot_can = {
                        id = "loot_can", type = "Base.TinnedSoup", stack = 1,
                        weight = 0.8, container = "root",
                    },
                },
                containers = {
                    root = {
                        id = "root",
                        items = { "pistol", "ammo_9mm", "water_1", "water_2", "bandage_1", "bandage_2", "dirty_rag", "loot_can" },
                    },
                },
            },
        }
        records[survivorNPC.id] = survivorNPC

        local survOk = StorageService.RequestNPCCourierDeposit(player, {
            requestId = "req:6",
            npcId = survivorNPC.id,
            storageId = "storage:1",
            returnAfterDeposit = true,
            keepSurvivalReserve = true,
        })
        T.equal(survOk, true, "round-trip courier with survival reserve succeeds")
        T.truthy(survivorNPC.inventory.items.pistol, "equipped pistol preserved")
        T.truthy(survivorNPC.inventory.items.ammo_9mm, "ammo for equipped pistol preserved")
        T.truthy(survivorNPC.inventory.items.water_1, "first water bottle preserved as survival reserve")
        T.equal(survivorNPC.inventory.items.water_2, nil, "surplus water bottle deposited")
        T.truthy(survivorNPC.inventory.items.bandage_1, "first clean bandage preserved as survival reserve")
        T.equal(survivorNPC.inventory.items.bandage_2, nil, "surplus bandage deposited")
        T.equal(survivorNPC.inventory.items.dirty_rag, nil, "dirty bandage not treated as reserve and deposited")
        T.equal(survivorNPC.inventory.items.loot_can, nil, "loot can deposited")
        T.equal(survivorNPC.orderSpec and survivorNPC.orderSpec.kind, "follow",
            "returnAfterDeposit automatically sends courier back to follow player")
        T.truthy(#radioNotices >= 1, "radio completion notice emitted on deposit")
        T.equal(radioNotices[#radioNotices].kind, "COURIER_DEPOSIT_COMPLETE",
            "radio notice uses COURIER_DEPOSIT_COMPLETE event type")
        T.truthy(string.find(radioNotices[#radioNotices].msg, "heading back to you", 1, true) ~= nil,
            "radio notice mentions round-trip return to player")
    end)

    T.test("facility_activity_ownership", function()
        -- uses shared kernel T
        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_PATROL = "patrol",
                ORDER_CAMP = "camp",
                JOB_AT_CAMP = "AtCamp",
            },
        }

        local liveLeases = { ["lease:active"] = true }
        PNC.FacilityJobsBehaviorInternal = {
            HasLiveTaskLease = function(leaseId)
                return liveLeases[leaseId] == true
            end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Jobs/PNC_JobSystem.lua")
        local JobSystem = PNC.JobSystem
        JobSystem.RegisterOrder("follow", "FollowOwner")
        JobSystem.RegisterOrder("camp", "AtCamp")

        local record = {
            orderSpec = { kind = "follow" },
            runtime = {
                facilityActivity = {
                    capability = "survival.eat.inventory",
                    taskLeaseId = "lease:active",
                },
            },
        }

        T.truthy(JobSystem.IsFacilityActivityActive(record),
            "live facility activity owns the record")
        T.equal(JobSystem.Select(record), "FacilityActivity",
            "facility activity wins over follow")

        liveLeases["lease:active"] = nil
        T.falsy(JobSystem.IsFacilityActivityActive(record),
            "released lease is no longer active")
        T.equal(JobSystem.Select(record), "FollowOwner",
            "follow resumes after the facility lease is gone")

        record.runtime.facilityActivity = {
            capability = "survival.eat.inventory",
        }
        T.truthy(JobSystem.IsFacilityActivityActive(record),
            "manual activity without a task lease remains owned")
        T.equal(JobSystem.Select(record), "FacilityActivity",
            "manual activity also wins over follow")

        local facilityApproach = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Approach.lua"
        )
        local facilitySeating = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Seating.lua"
        )
        local facilityTick = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Tick.lua"
        )
        T.falsy(string.find(facilityApproach, "runtime.target = {", 1, true),
            "facility approach must not publish a combat target")
        T.falsy(string.find(facilitySeating, "runtime.target = {", 1, true),
            "facility seating must not publish a combat target")
        T.falsy(string.find(facilityTick, "runtime.target = {", 1, true),
            "facility ticking must not publish a combat target")

        record.runtime.facilityActivity.stopRequested = true
        T.falsy(JobSystem.IsFacilityActivityActive(record),
            "stopping activity releases behavior ownership")
        T.equal(JobSystem.Select(record), "FollowOwner",
            "follow resumes after activity stop is requested")

        -- A stopped sleep activity is different: its native wake transaction must
        -- retain ownership until the bed/resting surface is released.
        record.runtime.facilityActivity = {
            capability = "sleep",
            stopRequested = true,
            sleepWakePending = true,
        }
        T.truthy(JobSystem.IsFacilityActivityActive(record),
            "pending sleep wake retains behavior ownership")
        T.equal(JobSystem.Select(record), "FacilityActivity",
            "facility wake transaction wins over follow")

        -- Camp transit is the movement owner. A stale/manual facility activity must
        -- not take the actor back between coordinator ticks, while the native sleep
        -- wake transaction is still allowed to finish cleanly.
        record.orderSpec = { kind = "camp", placementState = "moving" }
        record.runtime.facilityActivity = {
            capability = "survival.eat.inventory",
            taskLeaseId = "lease:active",
        }
        liveLeases["lease:active"] = true
        T.equal(JobSystem.Select(record), "AtCamp",
            "camp transit keeps movement ownership over stale facility work")

        record.runtime.facilityActivity = {
            capability = "sleep",
            stopRequested = true,
            sleepWakePending = true,
        }
        T.equal(JobSystem.Select(record), "FacilityActivity",
            "camp transit waits for native sleep wake cleanup")
    end)

    T.test("facility_area_edit_selector", function()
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
            return {
                containsRegion = function() return true end,
            }
        end

        local opened
        local request
        local baseRegion = { levels = { [0] = { rows = { [10] = { 10, 12 } } } } }
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"
        ] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                EmptyRegion = function() return { levels = {} } end,
                BaseRegion = function() return baseRegion end,
                FacilityRegion = function(facility) return facility.constructionRegion end,
                WorkZoneRegion = function() return { levels = {} } end,
                ComponentById = function(facility, id)
                    for _, component in ipairs(facility.components or {}) do
                        if component.id == id then return component end
                    end
                end,
                ComponentForRole = function() return nil end,
                UsedGuideLayers = function() return {} end,
                ValidateConnected = function() return true end,
                OpenSelector = function(_, options)
                    opened = options
                    return options
                end,
                ApplyLocalResult = function() end,
            }
        end
        package.preload["PNC/UI/Base/PNC_BaseBuildingPlacement"] =
            function() return {} end

        PNC = {
            Farming = {},
            FacilityDefinitions = {
                GetLevel = function(definitionId)
                    if definitionId == "stockpile" then
                        return { componentLimits = {
                            ["storage.stockpile"] = { kind = "region",
                                minCount = 1, maxCount = 1,
                                minTotalTiles = 1, maxTotalTiles = 1000 },
                        } }
                    end
                    return { componentLimits = {
                        ["work.zone"] = { kind = "region", minCount = 1,
                            maxCount = 1, minTotalTiles = 1, maxTotalTiles = 1 },
                    } }
                end,
            },
            Client = {
                RequestSetFacilityComponent = function(payload) request = payload end,
            },
        }

        local Facility = require(
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FacilityActions")
        local region = { levels = { [0] = { rows = { [10] = { 10, 10 } } } } }
        local window = { snapshot = { settlement = {
            id = "base:1", geometry = { region = baseRegion },
        } } }
        local facility = {
            id = "facility:1", definitionId = "forge", level = 1, revision = 7,
            constructionRegion = region,
            components = {{ id = "zone:1", kind = "region", role = "work.zone",
                region = region }},
        }

        T.truthy(Facility.BeginArea(window, facility, "work.zone", "zone:1"),
            "work-area edit did not open the selector")
        T.equal(opened.selectionKind, "point",
            "work-area edit should use single-tile placement")
        local replacement = { levels = { [0] = { rows = { [11] = { 10, 10 } } } } }
        opened.onConfirm(replacement)
        T.equal(request.facilityId, "facility:1",
            "work-area edit submitted the wrong facility")
        T.equal(request.component.id, "zone:1",
            "work-area edit did not preserve the component identity")
        T.equal(request.component.region, replacement,
            "work-area edit did not submit the placed tile")

        opened = nil
        T.truthy(Facility.BeginBuild(window, "stockpile"),
            "stockpile build did not open the area selector")
        T.equal(opened.guideRegion, baseRegion,
            "draft stockpile did not receive the base guide region")
        T.equal(opened.selectionKind, "region",
            "stockpile build should select a region")
        T.truthy(opened.tileValidator,
            "base-constrained stockpile did not receive tile validation")
        T.equal(opened.guideRenderZ, nil,
            "stockpile guide should render its stored region levels")
    end)

    T.test("facility_build_target", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" } })

        PNC = {
            Translation = { GetKey = function(_, key) return key end },
            FacilityDefinitions = { Get = function(id)
                local objects = {
                    forge = "Base.Forge",
                    primitive_forge = "Base.Forge_Primitive_Forge",
                    advanced_forge = "Base.Advanced_Forge",
                }
                local objectInfoName = objects[id]
                return objectInfoName and {
                    id = id, stationId = id, directWorkstation = true,
                    entityScript = objectInfoName,
                    buildRecipeObjectInfoName = objectInfoName,
                    displayNameKey = id,
                } or nil
            end },
            BuildRecipeCatalog = { Get = function(objectInfoName)
                return { objectInfoName = objectInfoName,
                    displayName = objectInfoName }
            end },
        }

        local Target = T.load("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_FacilityBuildTarget.lua")

        local expected = {
            { id = "forge", object = "Base.Forge" },
            { id = "primitive_forge", object = "Base.Forge_Primitive_Forge" },
            { id = "advanced_forge", object = "Base.Advanced_Forge" },
        }

        for _, entry in ipairs(expected) do
            local target = Target.Resolve({
                definitionId = "missing_alias",
                facilityId = entry.id,
                id = entry.id,
            })
            T.truthy(target, "station target did not resolve: " .. entry.id)
            T.equal(target.optionId, entry.id,
                "station target returned the wrong facility id: " .. entry.id)
            T.equal(target.objectInfoName, entry.object,
                "station target returned the wrong native object: " .. entry.id)
            T.truthy(Target.MatchesOption({
                id = "different_card",
                buildRecipeObjectInfoName = entry.object,
            }, target), "native object did not match its Base card: " .. entry.id)
        end

        T.falsy(Target.Resolve(nil), "missing station resolved unexpectedly")
    end)

    T.test("facility_capacity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local facility = {
            id = "bedroom:1", baseId = "base:1", definitionId = "bedroom",
            level = 1, constructionState = "BUILT", revision = 4,
        }
        local base = { id = "base:1" }
        local emitted

        PNC = {
            SettlementRepository = {
                GetFacility = function(id)
                    return tostring(id) == facility.id and facility or nil
                end,
            },
            BaseService = {
                Get = function(id) return tostring(id) == base.id and base or nil end,
            },
            BaseValidationService = {
                CanUse = function() return true end,
            },
            FacilityResources = {
                NormalizeCapacity = function(value)
                    if value == nil or value == "" or value == "auto" then
                        return nil
                    end
                    local capacity = tonumber(value)
                    if not capacity or capacity ~= math.floor(capacity)
                        or capacity < 1 or capacity > 999
                    then
                        return nil, "INVALID_ROOM_CAPACITY"
                    end
                    return capacity
                end,
            },
            EventTypes = { FACILITY_SETTINGS_CHANGED = "settings_changed" },
            FacilityService = {
                Internal = {
                    touch = function(_, value)
                        value.revision = (tonumber(value.revision) or 0) + 1
                    end,
                    updateState = function() end,
                    emit = function(_, value) emitted = value end,
                },
                RebuildIndexes = function() end,
            },
        }

        local Service = require
            "PNC/Settlement/FacilityService/PNC_FacilityService_Settings"

        local result = Service.SetCapacity({}, {
            facilityId = facility.id, expectedRevision = 4, capacity = 5,
        })
        T.truthy(result.ok, "room capacity override saves")
        T.equal(facility.capacity, 5, "room capacity is stored on the facility")
        T.equal(facility.revision, 5, "capacity update advances facility revision")
        T.equal(emitted.setting, "capacity", "capacity update emits setting metadata")

        local invalid = Service.SetCapacity({}, {
            facilityId = facility.id, expectedRevision = 5, capacity = 0,
        })
        T.falsy(invalid.ok, "zero room capacity is rejected")
        T.equal(invalid.reason, "INVALID_ROOM_CAPACITY",
            "invalid room capacity returns a stable reason")
        T.equal(facility.capacity, 5, "invalid capacity does not mutate the room")

        local automatic = Service.SetCapacity({}, {
            facilityId = facility.id, expectedRevision = 5, capacity = "auto",
        })
        T.truthy(automatic.ok, "automatic capacity can be restored")
        T.equal(facility.capacity, nil, "automatic capacity clears the override")
    end)

    T.test("facility_component_rows", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getText = function(key) return key end
        PsychopatzCore = { UI = {
            Theme = { colors = {} },
            Layout = {},
        } }
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload[
            "PNC/UI/Shared/PNC_ColonyUIComponents"
        ] = function() return {} end
        package.preload[
            "PNC/UI/Shared/PNC_ColonyUIShared"
        ] = function() return {} end

        PNC = { FacilityDefinitions = {
            GetLevel = function()
                return { componentLimits = {
                    ["work.craft"] = {
                        kind = "anchor", minCount = 1, maxCount = 1,
                    },
                    ["work.disassemble"] = {
                        kind = "anchor", minCount = 1, maxCount = 1,
                    },
                } }
            end,
        } }

        local Browser = require(
            "PNC/UI/SettlementManagement/"
            .. "PNC_SettlementManagement_FacilityBrowser")

        local rows = Browser.BuildComponentRows({
            definitionId = "workshop", level = 1, components = {},
        })
        T.truthy(#rows == 2, "workshop should expose two component roles")
        T.truthy(rows[1].key == "work.craft"
            and rows[1].componentAction.role == "work.craft",
            "craft station does not have its own assign action")
        T.truthy(rows[2].key == "work.disassemble"
            and rows[2].componentAction.role == "work.disassemble",
            "disassembly station does not have its own assign action")

        rows = Browser.BuildComponentRows({
            definitionId = "workshop", level = 1,
            components = {{
                id = "craft:1", kind = "anchor", role = "work.craft",
                x = 10, y = 11, z = 0,
            }},
        })
        T.truthy(#rows == 3, "placed component should add an editable child row")
        T.truthy(rows[1].componentAction == nil,
            "full craft role still offered an extra assignment")
        T.truthy(rows[2].componentAction.componentId == "craft:1"
            and rows[2].actionLabel == "MANAGE"
            and rows[2].secondaryAction.remove == true,
            "placed craft station does not have its own edit action")
        T.truthy(rows[3].componentAction.role == "work.disassemble",
            "unplaced disassembly action disappeared after craft assignment")

        PNC.FacilityDefinitions.GetLevel = function()
            return { componentLimits = {
                ["sleep.bed"] = { kind = "anchor", minCount = 1, maxCount = 4 },
            } }
        end
        rows = Browser.BuildComponentRows({
            definitionId = "barracks", level = 1,
            components = {
                { id = "bed:1", kind = "anchor", role = "sleep.bed",
                    x = 10, y = 11, z = 0 },
                { id = "bed:2", kind = "anchor", role = "sleep.bed",
                    x = 12, y = 11, z = 0 },
            },
        })
        T.truthy(#rows == 3,
            "barracks should expose each bed as an individual component")
        T.truthy(rows[2].key == "bed:1"
            and rows[2].componentAction.componentId == "bed:1"
            and rows[2].secondaryAction.remove == true,
            "first bed does not have individual manage and deconstruct actions")
        T.truthy(rows[3].key == "bed:2"
            and rows[3].componentAction.componentId == "bed:2"
            and rows[3].secondaryAction.remove == true,
            "second bed does not have individual manage and deconstruct actions")

        PNC.FacilityDefinitions.GetLevel = function()
            return { componentLimits = {} }
        end
        rows = Browser.BuildComponentRows({
            definitionId = "bedroom", level = 1, components = {},
            roomProfile = {
                bedCount = 2, capacity = 1, capacityOverride = 1,
                scanStatus = "READY",
            },
        })
        T.equal(rows[1].key, "room_capacity",
            "room inspector exposes the capacity setting")
        T.equal(rows[1].detail, "1 SLEEPERS",
            "room inspector shows the configured capacity")
        T.equal(rows[1].componentAction.kind, "set_room_capacity",
            "room capacity row opens the setting editor")

        rows = Browser.BuildComponentRows({
            definitionId = "stockpile", level = 1,
            components = {{
                id = "stockpile:1", kind = "region", role = "storage.stockpile",
                width = 2, height = 2, tileCount = 4,
            }},
        }, {
            storageId = "storage:1", capacity = 200,
            usedWeight = 25, freeWeight = 175,
            access = { hasStockpile = true, insideBase = true },
        })
        T.truthy(#rows == 2, "stockpile inspector should show capacity and area")
        T.truthy(rows[1].componentAction.kind == "open_stockpile"
            and rows[1].actionLabel == "OPEN STORAGE",
            "built in-base stockpile does not expose storage management")
        T.truthy(rows[2].componentAction.kind == "stockpile_move"
            and rows[2].actionLabel == "MOVE"
            and rows[2].secondaryAction == nil,
            "stockpile area must only expose move")

        rows = Browser.BuildComponentRows({
            definitionId = "stockpile", level = 1,
            components = {{ id = "stockpile:1", kind = "region",
                role = "storage.stockpile", tileCount = 1 }},
        }, {
            storageId = "storage:1", capacity = 200,
            usedWeight = 0.9899999778717756,
            freeWeight = 199.01000002212822,
            access = { hasStockpile = true, insideBase = false, writable = false },
        })
        T.truthy(rows[1].componentAction.kind == "open_stockpile",
            "remote walkie-talkie view must remain accessible")
        T.truthy(rows[1].detail == "1.0 / 200.0 | 199.0 FREE | REMOTE VIEW",
            "stockpile summary is not rounded or remote state is unclear")

        PNC.FacilityDefinitions.GetLevel = function()
            return { componentLimits = {
                ["work.zone"] = { kind = "region", minCount = 1, maxCount = 1,
                    minTotalTiles = 1, maxTotalTiles = 1 },
            } }
        end
        rows = Browser.BuildComponentRows({
            definitionId = "forge", level = 1,
            components = {{ id = "zone:1", kind = "region", role = "work.zone",
                tileCount = 1 }},
        })
        T.equal(#rows, 2, "facility inspector exposes its required work zone")
        T.equal(rows[2].componentAction.kind, "region",
            "work zone remains editable through the region selector")
        T.equal(rows[2].secondaryAction, nil,
            "required work zone cannot be deleted from the component row")
    end)

    T.test("facility_debug_materials", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {}
        end

        local deposits = {}
        local denied = false
        local seen = {}
        PNC = {
            SettlementRepository = {
                State = { facilities = {}, components = {} },
                MarkDirty = function() end,
            },
            FacilityValidationService = {},
            BuildRecipeCatalog = {
                Get = function(objectInfoName)
                    if objectInfoName ~= "Base.Forge" then return nil end
                    return { requirements = {
                        { itemTypes = { "Base.IronBar" }, amount = 4 },
                    } }
                end,
            },
            FacilityDefinitions = {
                Get = function(id)
                    if id == "forge" then
                        return { directWorkstation = true,
                            buildRecipeObjectInfoName = "Base.Forge",
                            buildCosts = {} }
                    end
                    if id ~= "research" then return nil end
                    return {
                        buildCosts = {
                            { fullType = "Base.Plank", amount = 3 },
                            { itemTypes = { "Base.Nails", "Base.Screws" }, amount = 2 },
                        },
                    }
                end,
            },
            FacilityCostService = {},
            ColonyStorageService = {
                ResolveForPlayer = function()
                    return denied and nil or { id = "storage-1" },
                        denied and "debug_required" or nil
                end,
                DebugAction = function(_, args)
                    if seen[args.requestId] then return false, "duplicate_request" end
                    seen[args.requestId] = true
                    if denied then return false, "debug_required" end
                    deposits[#deposits + 1] = args
                    return true, "added", { id = "storage-1" }, {
                        products = args.products,
                    }
                end,
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityService/PNC_FacilityService_Core.lua")
        local result, reason = Service.DebugGrantMaterials({ id = "admin" }, {
            definitionId = "research", requestId = "facility-debug-1",
        })
        T.truthy(result, "facility debug material grant succeeds")
        T.equal(reason, "FACILITY_MATERIALS_GRANTED",
            "facility debug grant reason")
        T.equal(deposits[1].debugAction, "add_many",
            "facility debug grant uses storage CRUD")
        T.equal(deposits[1].storageId, "storage-1",
            "facility debug grant targets colony storage")
        T.equal(#deposits[1].products, 2, "all declared build costs are granted")
        T.equal(deposits[1].products[1].fullType, "Base.Plank",
            "facility cost full type is preserved")
        T.equal(deposits[1].products[1].quantity, 3,
            "facility cost quantity is preserved")
        T.equal(deposits[1].products[2].fullType, "Base.Nails",
            "facility cost alternative uses first item type")

        local repeated, repeatedReason = Service.DebugGrantMaterials({ id = "admin" }, {
            definitionId = "research", requestId = "facility-debug-1",
        })
        T.falsy(repeated, "duplicate facility debug request is rejected")
        T.equal(repeatedReason, "duplicate_request",
            "storage duplicate response is preserved")

        local forge, forgeReason = Service.DebugGrantMaterials({ id = "admin" }, {
            definitionId = "forge", requestId = "facility-debug-forge-1",
        })
        T.truthy(forge, "direct workstation debug grant succeeds")
        T.equal(forgeReason, "FACILITY_MATERIALS_GRANTED",
            "direct workstation debug grant reason")
        T.equal(deposits[2].products[1].fullType, "Base.IronBar",
            "direct workstation debug uses native recipe material")
        T.equal(deposits[2].products[1].quantity, 4,
            "direct workstation debug uses native recipe quantity")

        denied = true
        local blocked, blockedReason = Service.DebugGrantMaterials({ id = "guest" }, {
            definitionId = "research", requestId = "facility-debug-2",
        })
        T.falsy(blocked, "unauthorized facility debug grant is rejected")
        T.equal(blockedReason, "debug_required",
            "storage debug gate is preserved")
    end)

    T.test("facility_deconstruction_world", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        local removedObject = false
        local object = {
            getSpriteName = function() return "workstation_sprite" end,
            getName = function() return "" end,
            getScriptName = function() return "none" end,
        }
        local objects = {
            size = function() return 1 end,
            get = function(_, index) return index == 0 and object or nil end,
        }
        local square = {
            getSpecialObjects = function() return objects end,
            transmitRemoveItemFromSquare = function(_, value, safelyRemove)
                removedObject = value == object and safelyRemove == true
                return 0
            end,
        }
        getCell = function()
            return { getGridSquare = function() return square end }
        end

        local facility = {
            id = "facility-1", baseId = "base-1", definitionId = "primitive_furnace",
            componentIds = { component = true },
            workstationPlacement = {
                placed = true, x = 10, y = 12, z = 0,
                sprite = "workstation_sprite", entityScript = "primitive_furnace",
            },
        }
        local base = { id = "base-1", facilityIds = { [facility.id] = true },
            revision = 4 }
        PNC = {
            FacilityService = { Internal = {
                emit = function() end,
                isBuilt = function() return true end,
                removeComponent = function() return true end,
            }, RebuildIndexes = function() end },
            SettlementRepository = {
                State = { facilities = { [facility.id] = facility }, components = {
                    component = {},
                } },
                GetFacility = function(id)
                    return id == facility.id and facility or nil
                end,
                MarkDirty = function() end,
            },
            BaseService = { Get = function(id)
                return id == base.id and base or nil
            end },
            FacilityReservations = { ReleaseComponent = function() end },
            EventTypes = { FACILITY_DESTROYED = "FacilityDestroyed" },
        }
        PsychopatzCore = { Events = {} }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityService/PNC_FacilityService_Removal.lua")
        local ok, reason = Service.FinalizeDestroy(facility)
        T.equal(ok, true, "facility deconstruction finalizes")
        T.equal(reason, "FacilityDestroyed", "facility deconstruction reason")
        T.truthy(removedObject,
            "deconstruction removes the placed workstation from the world")
        T.falsy(PNC.SettlementRepository.State.facilities[facility.id],
            "deconstruction removes the facility record")
        T.falsy(base.facilityIds[facility.id],
            "deconstruction removes the facility from the base index")
    end)

    T.test("facility_resource_reservation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local legacyComponent = {
            id = "legacy-bed", facilityId = "bedroom:1", role = "sleep.bed",
            kind = "anchor",
        }
        local facility = {
            id = "bedroom:1", definitionId = "bedroom", level = 1,
            components = { legacyComponent },
        }
        local resource = {
            resourceKey = "bed:11:41:0", resourceKind = "sleep_surface",
            role = "sleep.bed", exclusive = true,
            object = {},
        }
        local floorResource = {
            resourceKey = "bedroom:1:floor", resourceKind = "floor_sleep",
            role = "sleep.bed", exclusive = false,
        }

        PNC = {
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix) return prefix .. ":1" end,
            },
            SettlementRepository = {
                GetFacility = function(id)
                    return tostring(id) == facility.id and facility or nil
                end,
                GetComponent = function(id)
                    return tostring(id) == legacyComponent.id and legacyComponent or nil
                end,
            },
            FacilityDefinitions = {
                GetLevel = function()
                    return { activityLimits = { sleep = { maxConcurrent = 2 } } }
                end,
            },
            FacilityService = {
                ListByCapability = function() return { facility } end,
                RevalidateTargets = function() return true end,
            },
        }
        PNC.FacilityResources = {
            CopyDescriptor = function(value)
                local copy = {}
                for key, item in pairs(value) do
                    if key ~= "object" then copy[key] = item end
                end
                return copy
            end,
            GetBinding = function()
                return { detectorId = "bed", role = "sleep.bed" }
            end,
            GetCapacity = function(room)
                return room.capacity or 1
            end,
            Select = function(room, _, options)
                if PNC.FacilityReservations
                    and PNC.FacilityReservations.ByResource[resource.resourceKey]
                then
                    if room.capacity then
                        return {
                            resource = floorResource,
                            target = { x = 10.5, y = 40.5, z = 0,
                                sceneId = "facility.sleep.floor",
                                sleepSurface = "floor" },
                            targets = {}, role = floorResource.role,
                            resourceKind = floorResource.resourceKind,
                            resourceKey = floorResource.resourceKey,
                        }
                    end
                    return nil
                end
                return {
                    resource = resource,
                    target = { x = 10.5, y = 40.5, z = 0,
                        sceneId = "facility.sleep.bed", sleepSurface = "bed" },
                    targets = {}, role = resource.role,
                    resourceKind = resource.resourceKind,
                    resourceKey = resource.resourceKey,
                }
            end,
        }

        local Reservations = require "PNC/Settlement/PNC_FacilityReservations"
        local first = PNC.FacilityService.AcquireActivity(
            facility.id, "npc:1", "sleep", { ttlMs = 5000 })
        T.truthy(first.ok, "first NPC acquires discovered bed")
        T.equal(first.componentId, nil, "resource activity has no fake component id")
        T.equal(first.resourceKey, resource.resourceKey,
            "resource key reaches the activity assignment")
        T.equal(Reservations.ByID[first.reservationId].resource.object, nil,
            "resource reservations keep world objects out of runtime state")

        local second = PNC.FacilityService.AcquireActivity(
            facility.id, "npc:2", "sleep", { ttlMs = 5000 })
        T.falsy(second.ok, "reserved discovered bed is exclusive")
        T.equal(second.reason, "NO_ACTIVITY_CAPACITY",
            "reserved discovered bed reports no capacity")

        T.truthy(Reservations.Release(first.reservationId, "complete"),
            "resource reservation releases through the generic API")
        T.falsy(Reservations.ByResource[resource.resourceKey],
            "released resource is available again")

        facility.capacity = 2
        local bedSleeper = PNC.FacilityService.AcquireActivity(
            facility.id, "npc:3", "sleep", { ttlMs = 5000 })
        local floorSleeper = PNC.FacilityService.AcquireActivity(
            facility.id, "npc:4", "sleep", { ttlMs = 5000 })
        T.truthy(bedSleeper.ok and floorSleeper.ok,
            "room capacity allows a floor sleeper after its bed is occupied")
        T.equal(floorSleeper.resourceKey, floorResource.resourceKey,
            "capacity overflow selects the shared floor resource")
        local overCapacity = PNC.FacilityService.AcquireActivity(
            facility.id, "npc:5", "sleep", { ttlMs = 5000 })
        T.falsy(overCapacity.ok, "room capacity limits total sleepers")
        T.equal(overCapacity.reason, "NO_ACTIVITY_CAPACITY",
            "room capacity returns the normal activity capacity reason")
        Reservations.Release(bedSleeper.reservationId, "complete")
        Reservations.Release(floorSleeper.reservationId, "complete")

        local doubleBed = {
            resourceKey = "bed:double", resourceKind = "sleep_surface",
            sleepSurface = "bed", sleepCapacity = 2, exclusive = true,
        }
        facility.capacity = 10
        local slotOneOk, slotOne = Reservations.ReserveResource(
            facility.id, doubleBed, "npc:slot1", "sleep", 5000,
            { sleepSlotId = "slot:1", sleepCapacity = 2 })
        local slotTwoOk, slotTwo = Reservations.ReserveResource(
            facility.id, doubleBed, "npc:slot2", "sleep", 5000,
            { sleepSlotId = "slot:2", sleepCapacity = 2 })
        T.truthy(slotOneOk and slotTwoOk,
            "two sleepers can reserve separate slots on a double bed: "
                .. tostring(slotOneOk) .. "/" .. tostring(slotTwoOk))
        T.equal(Reservations.ByResource[doubleBed.resourceKey], nil,
            "slot reservations do not collapse a double bed into one resource lock")
        local duplicateSlotOk, duplicateSlotReason = Reservations.ReserveResource(
            facility.id, doubleBed, "npc:slot3", "sleep", 5000,
            { sleepSlotId = "slot:1", sleepCapacity = 2 })
        T.falsy(duplicateSlotOk, "a claimed sleep slot cannot be double-booked")
        T.equal(duplicateSlotReason, "RESOURCE_SLOT_RESERVED",
            "duplicate sleep slot reports the slot-level reservation reason")
        Reservations.Release(slotOne.id, "complete")
        Reservations.Release(slotTwo.id, "complete")
    end)

    T.test("facility_resources", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local squares = {}
        local function makeSquare(x, y, objects)
            local value = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                getObjects = function() return javaList(objects or {}) end,
                isFree = function() return true end,
            }
            squares[x .. ":" .. y .. ":0"] = value
            return value
        end

        local function bedObject()
            local properties = {
                get = function(_, key)
                    local values = {
                        CustomName = "Bed", BedType = "GoodBed", Facing = "E",
                    }
                    return values[key]
                end,
            }
            local grid = {
                getSpriteGridPosX = function() return 0 end,
                getSpriteGridPosY = function() return 0 end,
                getWidth = function() return 2 end,
                getHeight = function() return 2 end,
            }
            local sprite = {
                getName = function() return "furniture_bedding_01_0" end,
                getProperties = function() return properties end,
                getSpriteGrid = function() return grid end,
            }
            return {
                getSprite = function() return sprite end,
                getProperties = function() return properties end,
                getSurfaceOffsetNoTable = function() return 0.15 end,
            }
        end

        local firstBed = bedObject()
        makeSquare(10, 20, { firstBed })
        makeSquare(11, 20, {})
        makeSquare(12, 20, { bedObject() })
        makeSquare(13, 20, {})
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[x .. ":" .. y .. ":" .. z]
                end,
            }
        end

        PNC = {}
        local Resources = require "PNC/Settlement/PNC_FacilityResources"
        local Targets = require "PNC/Settlement/PNC_InteractionTargetResolver"
        local region = { levels = { [0] = { rows = { [20] = { 10, 13 } } } } }
        local facility = {
            id = "bedroom:1", constructionState = "BUILT",
            constructionRegion = region,
        }
        local scan = Resources.Refresh(facility)
        T.equal(scan.status, "READY", "loaded bedroom region scan")
        T.equal(#scan.resources, 2, "bed detector finds each bed once")
        T.truthy(scan.resources[1].resourceKey ~= scan.resources[2].resourceKey,
            "detected beds have distinct resource keys")
        T.equal(scan.resources[1].surfaceOffset, 0.15,
            "bed surface offset is retained for placement")

        local target = Targets.ResolveResource(scan.resources[1], { abstract = true })[1]
        T.equal(target.sceneId, "facility.sleep.bed", "bed resource selects bed scene")
        T.equal(target.sleepSurface, "bed", "bed resource selects bed surface")
        T.equal(target.interactionSurfaceOffset, 0.15,
            "bed target carries surface offset")
        T.equal(target.interactionZ, (0.15 + 1) / 96,
            "bed target converts surface height to world Z")
        local targets = Targets.ResolveResource(scan.resources[1], { abstract = true })
        T.equal(#targets, 2, "two-tile bed exposes two sleep slots")
        T.equal(targets[1].sleepSlotId, "slot:1", "first bed slot is stable")
        T.equal(targets[2].sleepSlotId, "slot:2", "second bed slot is stable")
        T.truthy(targets[1].interactionX ~= targets[2].interactionX
            or targets[1].interactionY ~= targets[2].interactionY,
            "double-bed slots have distinct interaction poses")
        local isolated = {
            resourceKey = "bed:isolated", resourceKind = "sleep_surface",
            detectorId = "bed", sleepSurface = "bed", originX = 50, originY = 50,
            originZ = 0, x = 51, y = 50.5, z = 0, gridX = 0, gridY = 0,
            gridWidth = 2, gridHeight = 1,
        }
        T.equal(#Targets.ResolveResource(isolated, {
            abstract = false, character = {},
        }), 0, "live sleep resolution rejects a bed without an approach square")
        T.truthy(Resources.IsValidSleepTarget(scan.resources[1], target),
            "bed target passes the physical sleep-target gate")
        T.falsy(Resources.IsValidSleepTarget(
            { resourceKind = "seating_surface", sleepSurface = "bed" },
            target), "seating resources cannot be reclassified as sleep")
        T.falsy(Resources.IsValidSleepTarget(
            { resourceKind = "sleep_surface", detectorId = "seat",
                sleepSurface = "bed" }, target),
            "seat detectors cannot be reclassified as bed sleep")
        T.falsy(Resources.IsValidSleepTarget(
            { resourceKind = "sleep_surface", sleepSurface = "bed" },
            { sceneId = "facility.living.sitFurniture", sleepSurface = "bed" }),
            "chair scenes cannot pass as bed sleep")

        PNC.FacilityDefinitions = {
            GetLevel = function()
                return { resourceBindings = {
                    sleep = { detectorId = "bed", role = "sleep.bed",
                        resourceKind = "sleep_surface",
                        virtual = { key = "floor", resourceKind = "floor_sleep",
                            sceneId = "facility.sleep.floor", sleepSurface = "floor" },
                    },
                } }
            end,
        }
        local snapshot = Resources.BuildSnapshot(facility)
        T.equal(snapshot.profile.bedCount, 2, "room profile counts discovered beds")
        T.equal(snapshot.profile.capacity, 4,
            "automatic room capacity follows detected bed slots")
        T.equal(snapshot.profile.classification, "sleep",
            "multiple beds classify the room as sleep")
        T.equal(#snapshot.components, 2, "discovered beds become read-only components")
        T.equal(snapshot.components[1].kind, "discovered",
            "discovered component is not an editable anchor")
        T.equal(snapshot.components[1].object, nil,
            "world object reference does not cross snapshot boundary")

        facility.capacity = 1
        local singleCapacity = Resources.BuildSnapshot(facility)
        T.equal(singleCapacity.profile.capacity, 1,
            "room capacity override controls effective occupancy")
        T.equal(singleCapacity.profile.classification, "sleep",
            "capacity of one keeps a multi-bed room private")

        facility.capacity = 5
        local sharedCapacity = Resources.BuildSnapshot(facility)
        T.equal(sharedCapacity.profile.capacity, 5,
            "larger room capacity override is exposed in the profile")
        T.equal(sharedCapacity.profile.classification, "sleep",
            "capacity above one classifies the room as sleep")

        local emptyFacility = {
            id = "bedroom:2", constructionState = "BUILT",
            constructionRegion = { levels = { [0] = { rows = { [20] = { 30, 30 } } } } },
        }
        makeSquare(30, 20, {})
        Resources.Refresh(emptyFacility)
        local empty = Resources.BuildSnapshot(emptyFacility)
        T.equal(empty.profile.bedCount, 0, "empty room has no discovered beds")
        T.equal(empty.profile.sleepSurface, "floor", "empty room uses floor fallback")

        local sofaProperties = {
            get = function(_, key)
                local values = {
                    CustomName = "Sofa", FurnitureType = "Seating",
                }
                return values[key]
            end,
        }
        local sofaGrid = {
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
            getSpriteGridPosX = function() return 0 end,
            getSpriteGridPosY = function() return 0 end,
        }
        local sofaSprite = {
            getName = function() return "furniture_seating_01_0" end,
            getProperties = function() return sofaProperties end,
            getSpriteGrid = function() return sofaGrid end,
            tilesetName = "furniture_seating",
        }
        local sofa = {
            getName = function() return "Sofa" end,
            getSprite = function() return sofaSprite end,
            getProperties = function() return sofaProperties end,
            getSurfaceOffsetNoTable = function() return 0.10 end,
        }
        makeSquare(31, 20, { sofa })
        makeSquare(31, 21, {})
        local sofaFacility = {
            id = "bedroom:sofa", constructionState = "BUILT",
            constructionRegion = { levels = { [0] = { rows = { [20] = { 31, 31 } } } } },
        }
        local sofaScan = Resources.Refresh(sofaFacility)
        T.equal(#sofaScan.resources, 1, "sofa detector finds an approved sofa")
        T.equal(sofaScan.resources[1].detectorId, "sofa",
            "sofa remains separate from generic seating resources")
        T.equal(sofaScan.resources[1].sleepSurface, "sofa",
            "sofa resource carries its sleep surface classification")
        local sofaTarget = Targets.ResolveResource(
            sofaScan.resources[1], { abstract = true })[1]
        T.equal(sofaTarget.sceneId, "facility.sleep.sofa",
            "sofa resource selects the dedicated sofa sleep scene")
        T.equal(sofaTarget.sleepSurface, "sofa",
            "sofa target preserves its sleep surface classification")

        PNC.FacilityDefinitions = {
            GetLevel = function()
                return { resourceBindings = {
                    sleep = {
                        detectorId = "bed", detectorIds = { "bed", "sofa" },
                        role = "sleep.bed", resourceKind = "sleep_surface",
                        virtual = { key = "floor", resourceKind = "floor_sleep",
                            sceneId = "facility.sleep.floor", sleepSurface = "floor" },
                    },
                } }
            end,
        }
        local sofaSnapshot = Resources.BuildSnapshot(sofaFacility)
        T.equal(sofaSnapshot.profile.sofaCount, 1,
            "room profile counts discovered sofas")
        T.equal(sofaSnapshot.profile.sleepSurfaceCount, 1,
            "sofas count as physical sleep surfaces")
        T.equal(sofaSnapshot.profile.sleepSurface, nil,
            "sofa-only rooms do not use the floor profile")
        local selectedSofa = Resources.Select(sofaFacility, "sleep")
        T.equal(selectedSofa.resourceKey, sofaScan.resources[1].resourceKey,
            "sleep selection can acquire a sofa resource")
        T.equal(selectedSofa.target.sceneId, "facility.sleep.sofa",
            "sleep selection does not route sofas through chair seating")

        local floorBinding = {
            detectorId = "seat", role = "living.chair",
            resourceKind = "seating_surface",
            virtual = {
                key = "floor", role = "living.floor",
                resourceKind = "floor_seating", exclusive = false,
                perNpc = true, seating = true, floorSeating = true,
                allowActivityOverflow = true,
                sceneId = "facility.living.sit",
                stopDistance = 0.45, arrivalDistance = 0.55,
            },
        }
        PNC.FacilityDefinitions.GetLevel = function()
            return {
                resourceBindings = { living = floorBinding },
                activityLimits = { living = { maxConcurrent = 8 } },
            }
        end
        makeSquare(40, 40, {})
        makeSquare(41, 40, {})
        local emptyLiving = {
            id = "living:floor", definitionId = "living_room", level = 1,
            constructionState = "BUILT",
            constructionRegion = {
                levels = { [0] = { rows = { [40] = { 40, 41 } } } },
            },
        }
        local firstFloor = Resources.Select(emptyLiving, "living", {
            npcId = "npc:floor:1",
        })
        local secondFloor = Resources.Select(emptyLiving, "living", {
            npcId = "npc:floor:2",
        })
        T.equal(firstFloor.resourceKind, "floor_seating",
            "living selection falls back to a virtual floor seat")
        T.equal(firstFloor.target.sceneId, "facility.living.sit",
            "facility floor fallback selects the ground sitting scene")
        T.truthy(firstFloor.target.seating and firstFloor.target.floorSeating,
            "facility floor fallback remains a seated presentation")
        T.truthy(firstFloor.resourceKey ~= secondFloor.resourceKey,
            "facility floor seating allocates a stable per-NPC resource key")
        T.truthy(firstFloor.target.x >= 40.5 and firstFloor.target.x <= 41.5
                and firstFloor.target.y == 40.5,
            "facility floor target remains inside its construction region")
        PNC.SettlementRepository = {
            GetFacility = function(id)
                return tostring(id) == emptyLiving.id and emptyLiving or nil
            end,
        }
        local rehydratedFloor = Resources.ResolveActivityTarget({
            id = "npc:floor:1",
            runtime = { facilityActivity = {
                capability = "living", facilityId = emptyLiving.id,
                resourceKey = firstFloor.resourceKey,
                resourceKind = "floor_seating", floorSeating = true,
            } },
        })
        T.equal(rehydratedFloor.resourceKey, firstFloor.resourceKey,
            "facility floor seating rehydrates by its per-NPC resource key")
        T.equal(rehydratedFloor.sceneId, "facility.living.sit",
            "rehydrated facility floor seating retains its ground scene")

        PNC.FacilityService = {
            ListByCapability = function() return { emptyLiving } end,
        }
        PNC.Registry = { GetLiveZombie = function() return nil end }
        PNC.FacilityReservations = {
            Internal = {}, ByResource = {},
            ReserveResource = function(_, resource, npcId, capability)
                return true, {
                    id = "floor-seat-reservation", resourceKey = resource.resourceKey,
                    npcId = npcId, purpose = capability,
                }
            end,
        }
        T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityReservations/PNC_FacilityReservations_Acquisition.lua")
        local acquiredFloor = PNC.FacilityService.AcquireActivity(
            emptyLiving.id, "npc:acquired-floor", "living", { abstract = true })
        T.truthy(acquiredFloor.ok,
            "generic facility acquisition accepts the floor seating resource")
        T.equal(acquiredFloor.facility, emptyLiving,
            "generic facility acquisition returns the selected facility")
        T.truthy(acquiredFloor.floorSeating
                and acquiredFloor.target.floorSeating,
            "generic facility acquisition preserves floor seating metadata")
    end)

    T.test("facility_state_reconcile", function()
        -- Facilities whose construction order disappeared used to stay non-BUILT
        -- forever. For a stockpile that is a hard lock-out: no storage access, and no
        -- UI path to rebuild it (the Command Hub hides the button, the FACILITIES tab
        -- never lists the stockpile, and CANCEL CONSTRUCTION needs an order that no
        -- longer exists). The reconciler heals those states from evidence.
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }

        local logLines = {}
        local facilities = {}
        local orders = {}
        local storageForSettlement = nil
        local refreshed = {}

        -- facilityIds is a set (base.facilityIds[id] = true), not an array.
        local base = { id = "base:1", colonyId = "colony:1", facilityIds = {
            ["facility:stockpile"] = true, ["facility:table"] = true,
            ["facility:built"] = true,
        } }

        PNC = {
            Core = {
                LogInfo = function(message) logLines[#logLines + 1] = "INFO " .. tostring(message) end,
                LogWarn = function(message) logLines[#logLines + 1] = "WARN " .. tostring(message) end,
            },
            WorkService = {
                Queries = { Get = function(id) return orders[id] end },
            },
            ColonyStorageRepository = {
                GetForSettlement = function() return storageForSettlement end,
            },
            BaseService = { Get = function(id) return id == "base:1" and base or nil end },
            BaseValidationService = { CanUse = function() return true end },
            SettlementRepository = {
                Load = function() end,
                MarkDirty = function() end,
                GetFacility = function(id) return facilities[id] end,
                State = { bases = { ["base:1"] = base }, facilities = facilities },
            },
            FacilityService = {
                RefreshState = function(facility) refreshed[#refreshed + 1] = facility.id end,
                RebuildIndexes = function() end,
                Internal = {},
            },
        }

        local Service = T.load("ProjectHoomans", "server",
            "PNC/Settlement/FacilityService/PNC_FacilityService_Reconcile.lua")

        -- 1. Reconstructing with its order gone: restore to built.
        facilities["facility:stockpile"] = { id = "facility:stockpile",
            definitionId = "stockpile", baseId = "base:1", level = 1,
            constructionState = "RECONSTRUCTING",
            constructionWorkOrderId = "order:gone" }
        orders["order:gone"] = { id = "order:gone", status = "CANCELLED" }
        storageForSettlement = { id = "storage:1" }
        local count, report = Service.ReconcileConstructionStates(base)
        local stockpile = facilities["facility:stockpile"]
        T.equal(stockpile.constructionState, "BUILT",
            "lost reconstruct restores the facility to built")
        T.falsy(stockpile.constructionWorkOrderId ~= nil,
            "stale work order reference is cleared")
        T.truthy(count >= 1, "a repair is reported")
        T.truthy(#refreshed > 0, "repaired facility state is refreshed")
        T.contains(table.concat(logLines, "|"), "facility_state_repaired",
            "repairs are logged")

        -- 2. A facility with a live order is left alone.
        logLines = {}
        facilities["facility:table"] = { id = "facility:table",
            definitionId = "research_facility", baseId = "base:1", level = 1,
            constructionState = "UNDER_CONSTRUCTION",
            constructionWorkOrderId = "order:live" }
        orders["order:live"] = { id = "order:live", status = "IN_PROGRESS" }
        count = Service.ReconcileConstructionStates(base)
        T.equal(facilities["facility:table"].constructionState, "UNDER_CONSTRUCTION",
            "an in-progress construction is not touched")
        T.equal(facilities["facility:table"].constructionWorkOrderId, "order:live",
            "an in-progress construction keeps its order")

        -- 3. Planned stockpile whose storage the colony is using: this is the softlock
        --    the player hit - a planned stockpile loses storage access entirely.
        facilities["facility:stockpile"] = { id = "facility:stockpile",
            definitionId = "stockpile", baseId = "base:1", level = 1,
            constructionState = "PLANNED", constructionWorkOrderId = nil }
        count = Service.ReconcileConstructionStates(base)
        T.equal(facilities["facility:stockpile"].constructionState, "BUILT",
            "planned stockpile with live storage is restored")

        -- 4. Planned stockpile with no storage: leave it planned (it is rebuildable)
        --    but drop any stale order reference.
        storageForSettlement = nil
        facilities["facility:stockpile"] = { id = "facility:stockpile",
            definitionId = "stockpile", baseId = "base:1", level = 1,
            constructionState = "PLANNED", constructionWorkOrderId = "order:gone" }
        count = Service.ReconcileConstructionStates(base)
        T.equal(facilities["facility:stockpile"].constructionState, "PLANNED",
            "unbuilt stockpile with no storage stays planned")
        T.falsy(facilities["facility:stockpile"].constructionWorkOrderId ~= nil,
            "stale order reference is cleared so it can be queued again")

        -- 5. Built facilities are never rewritten.
        facilities["facility:built"] = { id = "facility:built",
            definitionId = "research_facility", baseId = "base:1", level = 1,
            constructionState = "BUILT" }
        count = Service.ReconcileConstructionStates(base)
        T.equal(facilities["facility:built"].constructionState, "BUILT",
            "built facilities are untouched")

        -- 6. The player-facing action validates permissions before healing.
        local result = Service.ReconcileAction(nil, { facilityId = "facility:built" })
        T.truthy(result.ok, "reconcile action succeeds for an authorised player")
        T.equal(result.reason, "FACILITY_STATE_OK",
            "a healthy facility reports no repair needed")
        PNC.BaseValidationService.CanUse = function() return false end
        result = Service.ReconcileAction(nil, { facilityId = "facility:built" })
        T.falsy(result.ok, "reconcile action refuses an unauthorised player")
        T.equal(result.reason, "NO_PERMISSION", "permission failure is reported")
        PNC.BaseValidationService.CanUse = function() return true end

        -- 7. The load-time heal walks every base.
        facilities["facility:stockpile"] = { id = "facility:stockpile",
            definitionId = "stockpile", baseId = "base:1", level = 1,
            constructionState = "RECONSTRUCTING",
            constructionWorkOrderId = "order:gone" }
        storageForSettlement = { id = "storage:1" }
        T.truthy(Service.ReconcileAllConstructionStates() >= 1,
            "load-time heal repairs stuck facilities")
    end)

    T.test("facility_state", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        PNC = {}
        local State = T.load("ProjectHoomans", "shared",
            "PNC/Core/Settlement/PNC_FacilityState.lua")

        T.truthy(State.IsBuilt({}), "legacy facility without lifecycle is not built")
        T.falsy(State.IsBuilt(nil), "missing facility is recognized as built")
        T.truthy(State.IsBuilt({ constructionState = "" }),
            "empty lifecycle state is not treated as built")
        T.truthy(State.IsBuilt({ constructionState = "BUILT" }),
            "built facility is not recognized")
        T.falsy(State.IsBuilt({ constructionState = "PLANNED" }),
            "planned facility is recognized as built")
        T.falsy(State.IsBuilt({ constructionState = "UNDER_CONSTRUCTION" }),
            "under-construction facility is recognized as built")
        T.falsy(State.IsBuilt({ constructionState = "RECONSTRUCTING" }),
            "reconstructing facility is recognized as built")
        T.equal(State.DisplayState({ cachedState = "OPERATIONAL" }), "OPERATIONAL",
            "legacy operational display state was lost")
        T.equal(State.DisplayState({ constructionState = "PLANNED",
            cachedState = "OPERATIONAL" }), "PLANNED",
            "lifecycle state did not take display precedence")
    end)

    T.test("fence_exact_edge_and_building_cache", function()
        -- uses shared kernel T
        local now, TF = 1000, function() return true end
        local function sq(x, y, z, o)
            o = o or {}
            return {
                getX = function() return x end, getY = function() return y end, getZ = function() return z or 0 end,
                getBuilding = function() return o.b end, getRoom = function() return o.r end,
                isOutside = function() return o.r == nil end, isFree = function() return o.f ~= false end,
                isSolid = function() return o.s == true end, isSolidTrans = function() return o.st == true end,
                hasFloor = function() return o.fl ~= false end, isBlockedTo = function() return false end,
                getHoppable = function(_, n) return n and o.hN or (not n and o.hW or nil) end,
                getWall = function(_, n) return n and o.wN or (not n and o.wW or nil) end,
                getObjects = function() return o.obj end,
            }
        end

        -- 1. Fence edge ownership, lane-preserving transfer point, and approach readiness
        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = { Now = function() return now end, DeepCopy = function(v) return v end },
            TraversalQuery = { IsFence = function(o) if o and o.fence then return true, o.tall == true end return false, false end },
        }
        local L = T.load
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal.lua")
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences.lua")

        local fL = { fence = true, tall = false }
        local sqA, sqB, sqC = sq(4, 6, 0), sq(4, 7, 0, { hN = fL }), sq(4, 8, 0)
        T.falsy(PNC.TraversalQuery.GetFenceBetween(sq(4, 5, 0), sqA), "phantom fence 1 tile early")
        local got, tall = PNC.TraversalQuery.GetFenceBetween(sqA, sqB)
        T.equal(got, fL, "north edge missed"); T.falsy(tall, "low fence tall")
        T.falsy(PNC.TraversalQuery.GetFenceBetween(sqB, sqC), "post-edge fence")
        T.equal(PNC.TraversalQuery.GetFenceBetween(sq(10, 4, 0, { hW = fL }), sq(9, 4, 0)), fL, "west edge missed")

        local tx, ty = PNC.TraversalQuery.GetFenceTransferPoint(sqA, sqB, 4.23, 6.10)
        T.equal(tx, 4.23, "parallel lane drifted"); T.equal(ty, 7.30, "landing margin < 0.30")
        T.falsy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.20, sqA, sqB, 0, 1), "far accepted")
        T.falsy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.70, sqA, sqB, 1, 0.1), "oblique accepted")
        T.truthy(PNC.TraversalQuery.IsFenceApproachReady(4.5, 6.70, sqA, sqB, 0, 1), "aligned rejected")

        -- 2. BuildingFeatureCache (RoomDef:getRects, room reachability, lazy amenities, InvalidateAt) + IndoorEgressResolver
        local function list(a) return { size = function() return #a end, get = function(_, i) return a[i + 1] end } end
        local function rc(x, y, w, h) return { getX = function() return x end, getY = function() return y end, getW = function() return w end, getH = function() return h end } end
        local r1, r2 = { getID = function() return 101 end }, { getID = function() return 102 end }
        local bDef = { getID = function() return 77 end, getRooms = function() return list({ { getRects = function() return list({ rc(1, 1, 2, 2) }) end }, { getRects = function() return list({ rc(3, 1, 3, 2) }) end } }) end }
        local bldg = { getDef = function() return bDef end }
        local function pMap(m) return { Val = function(_, k) return m[k] end, get = function(_, k) return m[k] end, Is = function(_, k) return m[k] == true end, has = function(_, k) return m[k] == true end } end
        local d1, d2, openDoor, grid = { d = 1 }, { d = 2 }, false, {}
        for x = 1, 5 do
            for y = 1, 2 do
                local objs = (x == 1 and y == 1 and list({ { getProperties = function() return pMap({ CanSit = true, Facing = "S" }) end } }))
                    or (x == 4 and y == 1 and list({ { isBed = TF, getProperties = function() return pMap({ BedType = "goodBed", Facing = "E" }) end } }))
                    or (x == 5 and y == 1 and list({ { isWaterSource = TF, getProperties = function() return pMap({ Facing = "W" }) end } })) or nil
                grid[x .. ":" .. y] = sq(x, y, 0, { b = bldg, r = (x <= 2 and r1 or r2), obj = objs, wW = (x == 3 and not openDoor) and { w = 1 } or nil })
            end
        end
        grid["1:3"], grid["5:3"] = sq(1, 3, 0), sq(5, 3, 0)
        getCell = function() return { getGridSquare = function(_, x, y) return grid[x .. ":" .. y] end } end
        PNC.TraversalQuery.GetPassageBetween = function(a, b)
            local ax, ay, bx, by = a:getX(), a:getY(), b:getX(), b:getY()
            if ax == 1 and ay + by == 5 and bx == 1 then return d1, "door" end
            if ax == 5 and ay + by == 5 and bx == 5 then return d2, "door" end
            if openDoor and ay == 2 and by == 2 and ax + bx == 5 and math.abs(ax - bx) == 1 then return { isLocked = function() return false end }, "door" end
        end
        L("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
        PNC.IndoorEgressResolver.Internal.QueryPassageBetween = PNC.TraversalQuery.GetPassageBetween
        PNC.IndoorEgressResolver.Internal.IsDoorUsable = TF

        now = 10000
        local actor = { getX = function() return 3.1 end, getY = function() return 2.9 end, getZ = function() return 0 end }
        local res = PNC.IndoorEgressResolver.Resolve({ id = "eg", runtime = {} }, actor, { x = 1, y = 10, z = 0 }, now)
        T.equal(res and res.egressInX, 5, "egress chose sealed wing")
        local encKey = PNC.IndoorEgressResolver.Internal.EnclosureKeyFor(grid["3:2"])
        T.falsy(PNC.BuildingFeatureCache.IsRoomReachable(encKey, grid["3:2"], 1, 2), "sealed wall reachable")

        openDoor = true
        grid["3:1"], grid["3:2"] = sq(3, 1, 0, { b = bldg, r = r2 }), sq(3, 2, 0, { b = bldg, r = r2 })
        PNC.BuildingFeatureCache.InvalidateAt(3, 2, 0, getCell())
        now = 10100
        local res2 = PNC.IndoorEgressResolver.Resolve({ id = "eg", runtime = {} }, actor, { x = 1, y = 10, z = 0 }, now)
        T.equal(res2 and res2.egressInX, 1, "reopened door missed after InvalidateAt")
        T.truthy(PNC.BuildingFeatureCache.IsRoomReachable(encKey, grid["3:2"], 1, 2), "door opening did not connect rooms")

        local s = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "seat", 3, 2, now)
        local b = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "bed", 3, 2, now)
        local w = PNC.BuildingFeatureCache.FindNearestAmenity(getCell(), grid["3:2"], "water", 3, 2, now)
        T.truthy(s and s.object == nil and s.approachX == 1.5 and s.approachY == 2.5, "seat amenity wrong")
        T.truthy(b and b.object == nil and b.approachX == 5.5 and b.approachY == 1.5 and b.bedType == "goodBed", "bed amenity wrong")
        T.truthy(w and w.object == nil and w.approachX == 4.5 and w.approachY == 1.5, "water amenity wrong")
    end)
end)

return T.finish("settlement_facilities.settlement_facilities_charlie")
