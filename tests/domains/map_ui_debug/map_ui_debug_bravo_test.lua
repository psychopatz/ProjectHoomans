-- Consolidated ProjectHoomans domain test suite: map_ui_debug/map_ui_debug_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("map_ui_debug.map_ui_debug_bravo", function()
    T.test("map_command_registry", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
        local sent
        local registeredLayer
        local gameSpeed = 0
        local originalRightClicks = 0
        local originalMouseDrags = 0
        local submenu

        local map = {
            playerNum = 0,
            width = 800,
            height = 600,
            mouseX = 0,
            mouseY = 0,
            getAbsoluteX = function() return 0 end,
            getAbsoluteY = function() return 0 end,
            getMouseX = function(self) return self.mouseX end,
            getMouseY = function(self) return self.mouseY end,
            mapAPI = {
                uiToWorldX = function(_, x) return x + 1000 end,
                uiToWorldY = function(_, _, y) return y + 2000 end,
            },
        }

        package.preload["ISUI/Maps/ISWorldMap"] = function()
            ISWorldMap = {
                onMouseDown = function()
                    originalMouseDrags = originalMouseDrags + 1
                    return false
                end,
                onMouseMove = function()
                    originalMouseDrags = originalMouseDrags + 1
                    return false
                end,
                onMouseMoveOutside = function()
                    originalMouseDrags = originalMouseDrags + 1
                    return false
                end,
                onMouseUp = function()
                    originalMouseDrags = originalMouseDrags + 1
                    return false
                end,
                onMouseUpOutside = function()
                    originalMouseDrags = originalMouseDrags + 1
                    return false
                end,
                onRightMouseDown = function() return true end,
                onRightMouseUp = function()
                    originalRightClicks = originalRightClicks + 1
                    return false
                end,
                close = function() return true end,
                ShowWorldMap = function()
                    ISWorldMap_instance = map
                end,
                shouldPause = function() return true end,
            }
            return ISWorldMap
        end

        local function newMenu()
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
            function menu:addSubMenu(_, child)
                self.submenu = child
            end
            return menu
        end

        package.preload["ISUI/ISContextMenu"] = function()
            ISContextMenu = {
                get = function()
                    local context = newMenu()
                    submenu = newMenu()
                    context.prebuiltSubmenu = submenu
                    return context
                end,
                getNew = function(_, context)
                    return context.prebuiltSubmenu
                end,
            }
            return ISContextMenu
        end

        getGameSpeed = function() return gameSpeed end
        setGameSpeed = function(value) gameSpeed = value end

        PNC = {
            Const = {
                MAP_COMMAND_MAX_SELECTION = 32,
            },
            Core = {
                Now = function() return 1000 end,
                LogWarn = function() end,
            },
            MapLayers = {
                Register = function(_, definition)
                    registeredLayer = definition
                    return true
                end,
            },
            Client = {
                CanUseDebug = function() return true end,
                SendMapCommand = function(commandID, npcIds, target, options)
                    sent = {
                        commandID = commandID,
                        npcIds = npcIds,
                        target = target,
                        options = options,
                    }
                    return true
                end,
            },
        }

        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load(FILE .. "PNC_MapCommandRegistry.lua")
        local mapRuntimeSrc = T.read(FILE .. "PNC_MapRuntime.lua")
        local function loadFoldedMapBlock(marker)
            local startPos = mapRuntimeSrc:find(marker, 1, true)
            T.truthy(startPos ~= nil, "missing folded block: " .. marker)
            local nextBlock = mapRuntimeSrc:find("\ndo -- [folded from ", startPos + 1, true)
            local nextRequire = mapRuntimeSrc:find("\nrequire ", startPos + 1, true)
            local stopPos = nextBlock or nextRequire or (#mapRuntimeSrc + 1)
            if nextBlock and nextRequire and nextRequire < nextBlock then
                stopPos = nextRequire
            end
            local chunk, err = loadstring(mapRuntimeSrc:sub(startPos, stopPos - 1), marker)
            T.truthy(chunk ~= nil, err)
            chunk()
        end
        loadFoldedMapBlock("do -- [folded from PNC_MapCommand_Travel]")
        loadFoldedMapBlock("do -- [folded from PNC_MapCommand_Lumber]")

        T.truthy(PNC.MapCommands.OpenForNPC({
            id = "npc:1",
            displayName = "Map Tester",
            x = 50,
            y = 60,
            z = 0,
        }), "command map did not open")
        T.truthy(gameSpeed == 1, "command map left single-player simulation paused")
        T.truthy(PNC.MapCommands.IsSelected("npc:1"),
            "command map lost the selected NPC")
        T.truthy(registeredLayer and registeredLayer.order == 1000,
            "command status did not register as an independent map layer")

        setmetatable(map, { __index = ISWorldMap })
        T.truthy(map:onRightMouseUp(25, 35) == true,
            "command mode did not consume right click")
        T.truthy(originalRightClicks == 0,
            "vanilla debug map context replaced the NPC command context")
        T.truthy(submenu and #submenu.options == 2,
            "map providers did not populate the map context menu")
        T.truthy(submenu.options[1].name == "Move Map Tester here",
            "travel context label lost the NPC name")
        submenu.options[1].callback()
        T.truthy(sent and sent.commandID == "travel"
            and sent.npcIds[1] == "npc:1"
            and sent.target.x == 1025
            and sent.target.y == 2035,
            "map travel provider dispatched the wrong command payload")
        T.truthy(submenu.options[2].name == "Select lumber work region",
            "lumber provider did not expose region selection")
        submenu.options[2].callback()
        T.truthy(PNC.MapCommands.RegionSelection ~= nil,
            "lumber provider did not start map region selection")

        map.mouseX, map.mouseY = 30, 45
        T.truthy(map:onMouseDown(10, 20) == true,
            "lumber region selection did not consume left mouse down")
        T.truthy(map:onMouseMove(20, 25) == true,
            "lumber region selection did not consume map drag")
        T.truthy(map:onMouseUp(30, 45) == true,
            "lumber region selection did not finish on mouse up")
        T.truthy(originalMouseDrags == 0,
            "lumber region selection leaked into vanilla map panning")
        T.truthy(sent and sent.commandID == "lumber_zone"
            and sent.options and sent.options.region,
            "lumber region selection dispatched no region payload")
        local region = sent.options.region
        T.truthy(region.levels[0] and region.levels[0].rows[2020]
            and region.levels[0].rows[2020][1] == 1010
            and region.levels[0].rows[2020][2] == 1030
            and region.levels[0].rows[2045][1] == 1010,
            "lumber region payload had incorrect world bounds")
        T.truthy(not PNC.MapCommands.RegionSelection,
            "lumber region selection remained active after dispatch")

        map:close()
        T.truthy(not PNC.MapCommands.IsSelected("npc:1"),
            "closing the command map retained stale selection")
        map:onRightMouseUp(1, 1)
        T.truthy(originalRightClicks == 1,
            "normal map right click was not restored after command mode")
    end)

    T.test("map_command_service", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local records = {
            one = { id = "one", alive = true },
            two = { id = "two", alive = true },
        }
        local starts = {}

        PNC = {
            Const = {
                MAP_COMMAND_MAX_SELECTION = 32,
                MAP_COMMAND_COORDINATE_LIMIT = 1000000,
            },
            Core = {
                LogWarn = function() end,
            },
            Registry = {
                Get = function(id) return records[id] end,
            },
            Travel = {
                Service = {
                    Start = function(record, request)
                        starts[#starts + 1] = {
                            record = record,
                            request = request,
                        }
                        return {
                            journeyId = "journey:" .. record.id,
                        }
                    end,
                },
            },
        }

        T.load(ROOT .. "MapCommands/PNC_MapCommandService.lua")
        T.load(ROOT .. "MapCommands/PNC_MapCommand_Travel.lua")

        local unauthorized = PNC.MapCommandService.Execute(nil, {
            commandID = "travel",
            npcIds = { "one" },
            target = { x = 100, y = 200, z = 0 },
        }, {
            debugAuthorized = false,
        })
        T.truthy(unauthorized.ok == false
            and unauthorized.reason == "debug_unauthorized",
            "debug travel command bypassed authorization")

        local result = PNC.MapCommandService.Execute(nil, {
            requestId = "request:1",
            commandID = "travel",
            npcIds = { "one", "two", "missing" },
            target = { x = 100, y = 200, z = 0 },
            options = {
                speedProfile = "walk",
                arrivalAction = {
                    type = "trading",
                    marketID = "fixture-market",
                },
            },
        }, {
            debugAuthorized = true,
        })
        T.truthy(result.ok == true and result.accepted == 2 and result.rejected == 1,
            "travel map command did not report per-NPC results")
        T.truthy(#starts == 2, "travel map command did not start both journeys")
        T.truthy(starts[1].request.destination.x == 100
            and starts[1].request.ownerRef == "debug_map_command",
            "travel map command lost its destination or ownership metadata")
        T.truthy(starts[1].request.arrivalAction.type == "trading"
            and starts[1].request.arrivalAction.marketID == "fixture-market",
            "travel map command lost its arrival action")

        local invalid = PNC.MapCommandService.Execute(nil, {
            commandID = "travel",
            npcIds = { "one" },
            target = { x = 0 / 0, y = 0 },
        }, {
            debugAuthorized = true,
        })
        T.truthy(invalid.ok == false and invalid.reason == "target_invalid",
            "invalid map coordinate reached a handler")

        T.truthy(PNC.MapCommandService.RegisterHandler("scavenge_fixture", {
            execute = function(_, npcIds)
                return { accepted = #npcIds, rejected = 0 }
            end,
        }), "future map-command handler could not register")
        T.truthy(PNC.MapCommandService.UnregisterHandler("scavenge_fixture"),
            "future map-command handler could not unregister")
    end)

    T.test("map_display_settings", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapDisplaySettings.lua"
        local MENU = T.path("PsychopatzCore", "client", "PsychopatzCore/UI/Map/")
            .. "PsychopatzMapToolsMenu.lua"

        package.preload["ISUI/Maps/ISWorldMap"] = function() return true end
        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISPanel"] = function() return true end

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
        function ISPanel:drawRect() end
        function ISPanel:drawRectBorder() end
        function ISPanel:drawTextCentre() end
        function ISPanel:drawText() end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = {
                    x = 300,
                    y = 400,
                    height = 32,
                }
            end,
            prerender = function() end,
        }
        ISContextMenu = {}
        function ISContextMenu.get()
            return { addOption = function() end }
        end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x,
                y = y,
                width = width,
                height = height,
                title = title,
                target = target,
                onclick = onclick,
            }
            function button:initialise() end
            function button:instantiate() end
            function button:setTitle(value) self.title = value end
            function button:setX(value) self.x = value end
            function button:setY(value) self.y = value end
            function button:setHeight(value) self.height = value end
            function button:setVisible(value) self.visible = value end
            function button:setEnable(value) self.enable = value end
            function button:setImage(value) self.image = value end
            function button:forceImageSize(width, height)
                self.forcedWidthImage = width
                self.forcedHeightImage = height
            end
            return button
        end
        package.preload["ISUI/ISContextMenu"] = function() return ISContextMenu end

        PNC = {}
        PNC.MapHoomansMenu = T.load(MENU)
        T.load(FILE)

        local map = {
            width = 500,
            height = 500,
            children = {},
            addChild = function(self, child)
                self.children[#self.children + 1] = child
            end,
        }
        setmetatable(map, { __index = ISWorldMap })
        map:createChildren()

        T.truthy(map.psychopatzMapToolsButton ~= nil,
            "Core map tools button was not attached")
        T.falsy(map.pncNamesButton, "NPC names retained a standalone button")
        T.falsy(map.pncBasesButton, "NPC world retained a standalone button")
        map.psychopatzMapToolsButton.onclick()
        local menu = PNC.MapHoomansMenu.instance
        T.truthy(menu and menu.entryButtons["ProjectHoomans:npc_names"],
            "shared menu did not register NPC names")
        T.truthy(menu.entryButtons["ProjectHoomans:npc_world"],
            "shared menu did not register NPC world")
        local namesButton = menu.entryButtons["ProjectHoomans:npc_names"]
        local basesButton = menu.entryButtons["ProjectHoomans:npc_world"]
        T.truthy(namesButton.title == "SURVIVOR NAME TAGS: OFF",
            "NPC names default was not off")
        T.truthy(basesButton.title == "SETTLEMENTS & ZONES: ON",
            "authorized NPC-world map presentation was not enabled by default")
        menu:onButton(namesButton)
        T.truthy(PNC.MapDisplay.AreNamesVisible(),
            "NPC names button did not enable labels")
        T.truthy(namesButton.title == "SURVIVOR NAME TAGS: ON",
            "NPC names button title did not update")
        menu:onButton(basesButton)
        T.truthy(not PNC.MapDisplay.AreBasesVisible(),
            "NPC-world button did not disable strategic markers")
        T.truthy(basesButton.title == "SETTLEMENTS & ZONES: OFF",
            "NPC-world disabled title did not update")
        menu:onButton(basesButton)
        T.truthy(PNC.MapDisplay.AreBasesVisible(),
            "NPC-world button did not enable strategic markers")
        T.truthy(basesButton.title == "SETTLEMENTS & ZONES: ON",
            "NPC-world enabled title did not update")
    end)

    T.test("map_hoomans_menu", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "common" },
        })

        local FILE = T.path("PsychopatzCore", "client", "PsychopatzCore/UI/Map/")
            .. "PsychopatzMapToolsMenu.lua"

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
        function ISPanel:drawRect() end
        function ISPanel:drawRectBorder() end
        function ISPanel:drawTextCentre() end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = { x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                visible = true, enable = true }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setTitle(value) self.title = value end
        function ISButton:setX(value) self.x = value end
        function ISButton:setY(value) self.y = value end
        function ISButton:setHeight(value) self.height = value end
        function ISButton:setEnable(value) self.enable = value end
        function ISButton:setVisible(value) self.visible = value end
        function ISButton:setImage(value) self.image = value end
        function ISButton:forceImageSize(width, height)
            self.forcedWidthImage = width
            self.forcedHeightImage = height
        end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, width = 200, height = 48 }
            end,
            prerender = function() end,
            close = function(self) self.closed = true return "vanilla" end,
        }
        ISContextMenu = {}
        function ISContextMenu.get()
            return { addOption = function() end }
        end
        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["ISUI/ISContextMenu"] = function() return ISContextMenu end

        getTexture = function(path) return path end
        getText = function(key) return key end
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end,
            }
        end

        PNC = {}
        PNC.MapHoomansMenu = T.load(FILE)
        local Menu = PNC.MapHoomansMenu
        local activated = false
        T.truthy(Menu.Register("future_tool", {
            order = 50,
            title = "Future Tool",
            tooltip = "A future Hoomans tool",
            icon = "media/ui/MP/mp_ui_mods.png",
            iconSize = 20,
            onActivate = function() activated = true end,
        }), "future menu item was not registered")

        local map = { children = {}, addChild = ISPanel.addChild }
        setmetatable(map, { __index = ISWorldMap })
        map:createChildren()
        T.truthy(map.psychopatzMapToolsButton, "Core map tools button was not attached")
        T.equal(map.psychopatzMapToolsButton.title, "Map Tools",
            "Core map tools button has a readable label")
        T.equal(map.psychopatzMapToolsButton.iconTexture,
            "media/ui/inventoryPanes/Button_Settings.png",
            "Core map tools reuses the vanilla settings cog")
        T.equal(map.psychopatzMapToolsButton.tooltip,
            "Open shared map controls and debug tools.",
            "Core map tools tooltip does not expose a raw translation key")
        T.equal(map.psychopatzMapToolsButton.x, 188,
            "Core map tools button is laid out left of the vanilla map controls")
        T.falsy(map.pncNamesButton, "NPC names still owns a map button")
        T.falsy(map.pncBasesButton, "NPC world still owns a map button")
        T.falsy(map.pncHoomansButton,
            "Project Hoomans still owns a second map button")

        map.psychopatzMapToolsButton.onclick()
        local modal = Menu.instance
        T.truthy(modal and modal.entryButtons.future_tool,
            "registered tool did not appear in the Hoomans menu")
        T.equal(modal.entryButtons.future_tool.iconTexture,
            "media/ui/MP/mp_ui_mods.png",
            "menu item retained its icon")
        T.truthy(modal:onButton(modal.entryButtons.future_tool),
            "registered tool did not activate")
        T.truthy(activated, "registered tool callback was not called")

        T.truthy(Menu.Register("later_tool", {
            order = 60,
            title = "Later Tool",
            onActivate = function() return true end,
        }), "late menu item was not registered")
        T.truthy(modal.entryButtons.later_tool,
            "open menu did not accept a newly registered item")
        T.truthy(Menu.Unregister("later_tool"),
            "registered menu item could not be removed")
        T.falsy(modal.entryButtons.later_tool.visible,
            "removed menu item stayed visible")

        map:close()
        T.falsy(Menu.instance, "closing the map did not close Hoomans menu")
        T.equal(map.closed, true, "Hoomans close hook did not preserve vanilla close")
    end)

    T.test("map_layer_registry", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapLayerRegistry.lua"

        local calls = {}
        local warnings = 0

        package.preload["ISUI/Maps/ISWorldMap"] = function()
            ISWorldMap = {
                render = function()
                    calls[#calls + 1] = "vanilla"
                end,
            }
            return ISWorldMap
        end

        PNC = {
            Core = {
                LogWarn = function() warnings = warnings + 1 end,
            },
        }

        T.load(FILE)
        local patchedRender = ISWorldMap.render

        T.truthy(PNC.MapLayers.Register("late", {
            order = 200,
            render = function() calls[#calls + 1] = "late" end,
        }))
        T.truthy(PNC.MapLayers.Register("early", {
            order = 10,
            render = function() calls[#calls + 1] = "early" end,
        }))
        T.truthy(PNC.MapLayers.Register("broken", {
            order = 100,
            render = function() error("fixture failure") end,
        }))

        local map = {}
        setmetatable(map, { __index = ISWorldMap })
        map:render()

        T.truthy(calls[1] == "vanilla", "map layers rendered before vanilla map content")
        T.truthy(calls[2] == "early" and calls[3] == "late",
            "map layers did not use stable order or isolate a failed layer")
        T.truthy(warnings == 1, "failed map layer was not reported exactly once")

        -- Re-loading the registry must not stack another monkey patch.
        T.load(FILE)
        T.truthy(ISWorldMap.render == patchedRender,
            "map layer registry patched ISWorldMap more than once")
        T.truthy(PNC.MapLayers.Unregister("broken"), "map layer unregister failed")
    end)

    T.test("map_presentation", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Map/PNC_MapPresentation.lua"

        PNC = {
            Const = {
                MAP_PRESENTATION_MAX_KNOWN_PLAYERS = 2,
                MAP_PRESENTATION_ROLE_MAX_LENGTH = 8,
                MAP_PRESENTATION_ICON_MAX_LENGTH = 10,
            },
        }

        T.load(FILE)

        local default = PNC.MapPresentation.Normalize(nil)
        T.truthy(default.visibility == "all", "default marker visibility is not all")
        T.truthy(PNC.MapPresentation.IsVisibleFor(default, "Alice", false),
            "default marker was hidden")

        local record = {}
        T.truthy(PNC.MapPresentation.Apply(record, {
            visibility = "known",
            roleTag = "very-long-trader",
            iconID = "quest_giver_long",
        }))
        T.truthy(record.mapPresentation.roleTag == "very-lon",
            "role tag was not bounded")
        T.truthy(record.mapPresentation.iconID == "quest_give",
            "icon id was not bounded")

        PNC.MapPresentation.SetKnown(record, "Alice", true)
        PNC.MapPresentation.SetKnown(record, "Bob", true)
        PNC.MapPresentation.SetKnown(record, "Carol", true)
        local count = 0
        for _ in pairs(record.mapPresentation.knownBy) do count = count + 1 end
        T.truthy(count == 2, "known-player set exceeded its bound")
        T.truthy(PNC.MapPresentation.IsVisibleFor(record.mapPresentation, "Alice", false),
            "known player could not see marker")
        T.truthy(not PNC.MapPresentation.IsVisibleFor(
            record.mapPresentation,
            "Unknown",
            false
        ), "unknown player could see known-only marker")
        T.truthy(PNC.MapPresentation.IsVisibleFor(
            { visibility = "hidden" },
            "Unknown",
            true
        ), "selected marker did not override hidden mode")
        T.truthy(not PNC.MapPresentation.IsVisibleFor(
            { visibility = "selected" },
            "Alice",
            false
        ), "unselected marker leaked from selected-only mode")
    end)

    T.test("map_tracking", function()
        -- uses shared kernel T
        local SERVICE = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapTracking.lua"
        local UI = T.path("ProjectHoomans", "client", "PNC/UI/Map/")
            .. "PNC_MapTrackingRuntime.lua"
        local MENU = T.path("PsychopatzCore", "client", "PsychopatzCore/UI/Map/")
            .. "PsychopatzMapToolsMenu.lua"

        local tickHandlers = {}
        local resetHandlers = {}
        local markerCalls = {}
        local requests = 0
        local clock = 1000
        local player = { x = 0, y = 0 }
        function player:getX() return self.x end
        function player:getY() return self.y end

        local markerHandler = { markers = {} }
        function markerHandler.Set(id, icon, duration, x, y, color, desc)
            local marker = markerHandler.markers[id]
            if not marker then
                marker = {}
                function marker:getDuration() return self.duration end
            end
            marker.icon = icon
            marker.duration = duration
            marker.x = x
            marker.y = y
            marker.color = color
            marker.desc = desc
            markerHandler.markers[id] = marker
            markerCalls[#markerCalls + 1] = marker
            return marker
        end
        function markerHandler.Remove(id)
            if not markerHandler.markers[id] then return false end
            markerHandler.markers[id] = nil
            return true
        end

        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"] =
            function() return markerHandler end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(region, x, y)
                    local level = region and region.levels and region.levels[0]
                    local rows = level and (level.rows or level) or {}
                    local spans = rows[y]
                    for index = 1, #(spans or {}), 2 do
                        if x >= spans[index] and x <= spans[index + 1] then
                            return true
                        end
                    end
                    return false
                end,
            }
        end

        ISPanel = {}
        function ISPanel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end
        function ISPanel:new(x, y, width, height)
            local panel = {
                x = x, y = y, width = width, height = height,
                children = {}, visible = true,
            }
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
        function ISPanel:drawRect() end
        function ISPanel:drawRectBorder() end
        function ISPanel:drawTextCentre() end
        function ISPanel:prerender() end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                enabled = true, visible = true,
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setTitle(value) self.title = value end
        function ISButton:setX(value) self.x = value end
        function ISButton:setY(value) self.y = value end
        function ISButton:setHeight(value) self.height = value end
        function ISButton:setEnable(value) self.enabled = value end
        function ISButton:setVisible(value) self.visible = value end
        function ISButton:setImage(value) self.image = value end
        function ISButton:forceImageSize(width, height)
            self.forcedWidthImage = width
            self.forcedHeightImage = height
        end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, height = 32 }
                self.pncDebugButton = { x = -44, y = 400, width = 88, height = 32 }
            end,
            prerender = function() end,
            close = function(self) self.closed = true return "vanilla" end,
        }

        Events = {
            OnTick = { Add = function(handler) tickHandlers[#tickHandlers + 1] = handler end },
            OnResetLua = { Add = function(handler) resetHandlers[#resetHandlers + 1] = handler end },
        }

        local translations = {
            UI_PNC_MapTrack_Button = "Track",
            UI_PNC_MapTrack_ButtonHelp = "Open Hoomans tracking options.",
            UI_PNC_MapTrack_Title = "Track",
            UI_PNC_MapTrack_Hint = "Choose a location to track.",
            UI_PNC_MapTrack_BaseOn = "BASE: ON",
            UI_PNC_MapTrack_BaseOff = "BASE: OFF",
            UI_PNC_MapTrack_BaseHelp = "Toggle the marker that guides you to your base.",
            UI_PNC_MapTrack_BaseMissing = "Create a base zone before tracking your base.",
            UI_PNC_MapTrack_BaseArrived = "You are already at your base.",
            UI_PNC_MapTrack_Marker = "Base",
        }
        getText = function(key) return translations[key] or key end
        getTexture = function(path) return path end
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end,
            }
        end
        getSpecificPlayer = function() return player end
        IsoUtils = {
            DistanceTo = function(x1, y1, x2, y2)
                local dx, dy = x1 - x2, y1 - y2
                return math.sqrt(dx * dx + dy * dy)
            end,
        }

        PNC = {
            Core = { Now = function() return clock end },
            EventMarkers = markerHandler,
            Client = {
                RequestColonyManagement = function()
                    requests = requests + 1
                    return true
                end,
            },
            Network = {
                ClientState = {
                    colonyManagementRevision = 1,
                    colonyManagement = {
                        settlement = {
                            id = "base_one",
                            revision = 1,
                            geometry = {
                                region = {
                                    levels = {
                                        [0] = { rows = {
                                            [100] = { 100, 104 },
                                            [101] = { 100, 104 },
                                            [102] = { 100, 104 },
                                        } },
                                    },
                                },
                            },
                        },
                    },
                },
            },
        }

        PNC.MapHoomansMenu = T.load(MENU)
        T.load(SERVICE)
        T.load(UI)
        local Tracking = PNC.MapTracking
        local Menu = PNC.MapHoomansMenu

        local map = {
            children = {},
            addChild = function(self, child) self.children[#self.children + 1] = child end,
        }
        setmetatable(map, { __index = ISWorldMap })
        map:createChildren()

        T.truthy(map.psychopatzMapToolsButton,
            "map did not receive the Core map tools button")
        T.truthy(map.pncTrackButton,
            "Core host did not receive the standalone Track toolbar button")
        T.equal(map.pncTrackButton.title, "Track", "Track translation")
        T.equal(map.pncTrackButton.iconTexture, "media/ui/MP/mp_ui_internet.png",
            "Track uses the multiplayer internet icon")
        T.equal(map.pncTrackButton.tooltip, "Open Hoomans tracking options.",
            "Track tooltip does not expose a raw translation key")
        T.falsy(Menu.instance and Menu.instance.entryButtons
            and Menu.instance.entryButtons["ProjectHoomans:track_base"],
            "Track still leaked into the Map Tools menu")
        map.pncTrackButton.onclick()
        local modal = Tracking.instance
        T.truthy(modal and modal.baseButton, "Track button did not open its modal")
        T.truthy(modal.baseButton.enabled, "Base button disabled despite valid base geometry")
        T.truthy(requests > 0, "opening Track did not refresh colony data")

        local target = Tracking.GetBaseTarget()
        T.near(target.x, 102.5, 0.001, "base target x")
        T.near(target.y, 101.5, 0.001, "base target y")
        T.equal(target.z, 0, "base target z")

        T.truthy(modal:onButton(modal.baseButton), "enabling Base tracking failed")
        T.truthy(Tracking.IsBaseTracked(), "Base tracking did not become active")
        T.truthy(markerHandler.markers[Tracking.MarkerID], "base marker was not created")
        T.equal(markerHandler.markers[Tracking.MarkerID].icon, "tent.png",
            "base marker icon")

        clock = 1500
        player.x = 20
        tickHandlers[1]()
        T.truthy(#markerCalls >= 2, "marker distance was not refreshed while moving")

        player.x, player.y = target.x + 9, target.y
        clock = 2000
        tickHandlers[1]()
        T.falsy(Tracking.IsBaseTracked(), "arrival did not clear Base tracking")
        T.falsy(markerHandler.markers[Tracking.MarkerID],
            "arrival did not remove the base marker")

        player.x, player.y = 0, 0
        T.truthy(modal:onButton(modal.baseButton), "second Base enable failed")
        T.falsy(modal:onButton(modal.baseButton), "Base toggle-off returned active")
        T.falsy(markerHandler.markers[Tracking.MarkerID],
            "untoggle did not remove the base marker")

        player.x, player.y = target.x, target.y
        modal:syncButtons()
        T.falsy(modal.baseButton.enabled,
            "Base button stayed enabled when player was already home")
        T.equal(modal.baseButton.tooltip, "You are already at your base.",
            "already-home tooltip was not shown")
        T.falsy(modal:onButton(modal.baseButton),
            "already-home Base button still attempted to toggle")

        local geometry = PNC.Network.ClientState.colonyManagement.settlement.geometry
        geometry.revision = 2
        geometry.bounds = { minX = 100, minY = 100, maxX = 124, maxY = 100 }
        geometry.region = { levels = { [0] = { rows = {
            [100] = { 100, 124 },
        } } } }
        PNC.Network.ClientState.colonyManagementRevision = 2
        player.x, player.y = 100.5, 100.5
        modal:syncButtons()
        T.truthy(Tracking.IsAtBase(),
            "base containment did not recognize the settlement border")
        T.falsy(modal.baseButton.enabled,
            "Base button stayed enabled inside a large settlement")
        T.equal(modal.baseButton.tooltip, "You are already at your base.",
            "large-settlement already-home tooltip was not shown")

        player.x, player.y = 0, 0
        PNC.Network.ClientState.colonyManagementRevision = 2
        PNC.Network.ClientState.colonyManagement = {}
        modal:syncButtons()
        T.falsy(modal.baseButton.enabled, "Base button stayed enabled without a base")
        T.falsy(modal:onButton(modal.baseButton),
            "disabled Base button still toggled tracking")

        map.pncTrackButton.onclick()
        T.truthy(Tracking.instance, "Track modal could not be reopened")
        map:close()
        T.falsy(Tracking.instance, "closing the map did not close Track modal")
        T.equal(map.closed, true, "map close hook did not preserve vanilla close")
    end)

    T.test("nameplate_debug", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "client", "")

        PNC = {
            Const = { PRESENCE_LIVE = "LIVE" },
            Core = { Now = function() return 1000 end },
            NPCWounds = {
                Parts = {
                    Hand_L = { label = "Left Hand" },
                },
            },
        }
        UIFont = { Small = "Small", Medium = "Medium" }

        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Treatment/PNC_Treatment_Policy.lua")
        T.load(ROOT .. "PNC/UI/Nameplates/PNC_NameplateDebug.lua")
        T.load(ROOT .. "PNC/UI/Nameplates/PNC_NameplatePresentation.lua")

        local outlineDraws = {}
        local outlineManager = {
            drawText = function(_, text, x, y, r, g, b, alpha)
                outlineDraws[#outlineDraws + 1] = {
                    text = text, x = x, y = y,
                    r = r, g = g, b = b, alpha = alpha,
                }
            end,
        }
        PNC.NameplatePresentation.DrawOutlinedText(
            outlineManager, "nil-color-safe", 10, 20, nil, nil, UIFont.Small
        )
        T.equal(#outlineDraws, 5, "outlined text tolerates missing color")
        T.equal(outlineDraws[5].r, 1, "missing color defaults red")
        T.equal(outlineDraws[5].g, 1, "missing color defaults green")
        T.equal(outlineDraws[5].b, 1, "missing color defaults blue")

        local snapshot = {
            id = "npc_debug",
            presenceState = "LIVE",
            aiState = "Combat",
            staminaState = "fresh",
            bodyHealth = {
                infection = {
                    active = true,
                    stage = "fever",
                    fever = 72.4,
                    temperatureC = 39.6,
                },
            },
            debugState = {
                aiState = "Combat",
                activeJob = "hostile_hunt",
                orderKind = "attack",
                targetKind = "zombie",
                combatModeResolved = "melee",
                weaponStatus = "melee_ready",
                staminaState = "fresh",
                combatBlockReason = "-",
            },
        }

        local onlyTarget = {
            debugShowPresence = false,
            debugShowAI = false,
            debugShowJob = false,
            debugShowOrder = false,
            debugShowTarget = true,
            debugShowCombat = false,
            debugShowStamina = false,
            debugShowBlock = false,
        }
        local filtered = PNC.NameplateDebug.BuildText(snapshot, true, onlyTarget)
        T.equal(filtered, "Target: zombie", "component filtering")
        T.falsy(string.find(tostring(filtered), tostring("AI:"), 1, true), "hidden AI component")
        T.falsy(string.find(tostring(filtered), tostring("Weapon:"), 1, true), "hidden combat component")

        snapshot.debugState.activeBehavior = "FollowOwner:idle"
        local behaviorSummary = PNC.NameplateDebug.BuildText(snapshot, true, {
            showNameplateDebug = true,
            showAIDebug = false,
            debugShowPresence = false,
            debugShowAI = true,
            debugShowJob = false,
            debugShowOrder = false,
            debugShowTarget = false,
            debugShowCombat = false,
            debugShowMagazine = false,
            debugShowStamina = false,
            debugShowBlock = false,
        })
        T.contains(behaviorSummary, "Behavior: FollowOwner:idle",
            "nameplate debug exposes the raw behavior state")

        local presenceBehaviorSummary = PNC.NameplateDebug.BuildText({
            presenceState = "LIVE",
            aiState = "Idle",
            activeBehavior = "FollowOwner:idle",
        }, true, {
            showNameplateDebug = true,
            showAIDebug = false,
            debugShowAI = true,
        })
        T.contains(presenceBehaviorSummary, "Behavior: FollowOwner:idle",
            "presence-only snapshots expose the raw behavior state")

        snapshot.combatDebugState = {
            attackType = "auto",
            mode = "melee",
            decision = "lone_threat_counter",
            visibleZombieCount = 1,
            nearbyZombieCount = 2,
        }
        local combatSummary = PNC.NameplateDebug.BuildText(snapshot, true, {
            debugShowPresence = false,
            debugShowAI = false,
            debugShowJob = false,
            debugShowOrder = false,
            debugShowTarget = false,
            debugShowCombat = true,
            debugShowMagazine = false,
            debugShowStamina = false,
            debugShowBlock = false,
        })
        T.contains(combatSummary, "Intent: auto/melee",
            "combat intent summary")
        T.contains(combatSummary, "Tactic: lone_threat_counter",
            "combat tactic summary")
        T.contains(combatSummary, "ViewZ: 1/2",
            "visible zombie summary")

        snapshot.campResourceDebug = {
            mode = "activity",
            campId = "camp:trailhead",
            resourceRadius = 12,
            bedCount = 2,
            waterCount = 1,
            otherCount = 0,
            facilities = {
                {
                    detectorId = "bed",
                    resourceKind = "sleep_surface",
                    resourceKey = "bed:10:20:0",
                    x = 10.5, y = 20.5, z = 0,
                },
                {
                    detectorId = "faucet",
                    resourceKind = "water_source",
                    resourceKey = "faucet:11:20:0:1",
                    x = 11.5, y = 20.5, z = 0,
                },
            },
            activity = {
                capability = "sleep",
                phase = "WORKING",
                resourceKind = "sleep_surface",
                resourceKey = "bed:10:20:0",
                sleepSurface = "bed",
                abstract = true,
            },
        }
        local campText = PNC.NameplateDebug.CampResourceText(snapshot, {
            showCampDebug = true,
        })
        T.contains(campText, "Camp: activity", "camp activity overlay mode")
        T.contains(campText, "Task: SLEEP", "camp task summary")
        T.contains(campText, "Phase: WORKING", "camp phase summary")
        T.falsy(string.find(campText, "found=", 1, true),
            "camp nameplate omits facility dump counts")
        T.falsy(string.find(campText, "bed:10:20:0", 1, true),
            "camp nameplate omits resource coordinates and keys")
        T.equal(PNC.NameplateDebug.CampResourceText(snapshot, {
            showCampDebug = false,
        }), "", "camp overlay component disabled")
        local campOnlyText = PNC.NameplateDebug.BuildText(snapshot, true, {
            showCampDebug = true,
            debugShowPresence = false,
            debugShowAI = false,
            debugShowJob = false,
            debugShowOrder = false,
            debugShowTarget = false,
            debugShowCombat = false,
            debugShowMagazine = false,
            debugShowStamina = false,
            debugShowBlock = false,
        })
        T.equal(campOnlyText, campText, "camp overlay is independently rendered")
        T.equal(PNC.NameplateDebug.BuildText(snapshot, true, {
            showCampDebug = true,
        }), campText, "camp overlay does not enable AI debug text")

        local infected = PNC.NameplateDebug.InfectionText(snapshot, {
            debugShowInfection = true,
        })
        T.contains(infected, "INFECTED: YES", "infection marker")
        T.contains(infected, "Stage: fever", "infection stage")
        T.contains(infected, "Fever: 72%", "infection fever")
        T.contains(infected, "Temp: 39.6 C", "infection temperature")
        T.equal(PNC.NameplateDebug.InfectionText(snapshot, {
            debugShowInfection = false,
        }), "", "infection component disabled")

        snapshot.bodyHealth.infection.active = false
        snapshot.bodyHealth.infection.fatal = false
        snapshot.bodyHealth.infection.pendingFatal = false
        T.equal(PNC.NameplateDebug.InfectionText(snapshot, {
            debugShowInfection = true,
        }), "", "healthy NPC has no infection warning")

        snapshot.visualState = {
            sceneActive = true,
            sceneId = "idle.ambient",
            sceneBump = "SmellGag",
            sceneRevision = 4,
            scenePlaybackRevision = 2,
            sceneStepId = "smell_gag",
            sceneStepPosition = 2,
            sceneStepCount = 4,
            sceneSequenceIteration = 3,
            sceneRepeatMode = "loop",
        }
        local sceneBody = {
            getCurrentActionContextStateName = function()
                return "bumped"
            end,
            getAnimationStateName = function()
                return "bumped"
            end,
            getBumpType = function()
                return "PNC_SmellGag"
            end,
            isAnimationUpdatingThisFrame = function()
                return true
            end,
            dbgGetAnimTrackName = function(_, layer, track)
                if layer == 0 and track == 0 then
                    return "Bob_EmoteSmellGag"
                end
                return ""
            end,
            dbgGetAnimTrackTime = function()
                return 0.5
            end,
            dbgGetAnimTrackWeight = function()
                return 1
            end,
        }
        local sceneLine
        local sceneTrackLine
        sceneLine, sceneTrackLine =
            PNC.NameplateDebug.AnimationSceneText(
                sceneBody,
                snapshot
            )
        T.contains(sceneLine, "SCENE idle.ambient", "scene overlay ID")
        T.contains(sceneLine, "policy=loop", "scene overlay repeat policy")
        T.contains(sceneLine, "step=2/4:smell_gag", "scene overlay queue")
        T.contains(sceneLine, "rev=4:2", "scene overlay playback revision")
        T.contains(sceneTrackLine, "req=SmellGag", "scene requested bump")
        T.contains(sceneTrackLine, "actual=PNC_SmellGag", "scene actual bump")
        T.contains(sceneTrackLine, "clip=Bob_EmoteSmellGag", "scene clip")
        T.contains(sceneTrackLine, "frame@30=15", "scene frame")

        snapshot.treatmentState = {
            phase = "bandaging",
            partId = "Hand_L",
            bandageType = "Base.RippedSheets",
            bandageName = "Ripped Sheets",
        }
        local treatmentText = PNC.NameplatePresentation.TreatmentStatus(snapshot)
        T.contains(treatmentText, "Bandaging Left Hand", "active treatment body part")
        T.contains(treatmentText, "Ripped Sheets", "active treatment material")
        snapshot.treatmentState.phase = "idle"
        snapshot.bodyHealth.wounds = {
            Hand_L = {
                bandaged = true,
                bandageDirty = true,
                bandageType = "Base.Bandage",
            },
        }
        treatmentText = PNC.NameplatePresentation.TreatmentStatus(snapshot)
        T.contains(treatmentText, "Dirty bandage", "dirty treatment marker")
        T.equal(treatmentText, "Dirty bandage: Left Hand (Bandage)", "dirty dressing uses the item display name")

        PNC.FacilityDefinitions = { Get = function(id)
            return id == "barracks" and {
                displayNameKey = "UI_PNC_Facility_Barracks",
            } or nil
        end }
        snapshot.actionInformation = { kind = "work_order",
            operation = "CONSTRUCT", status = "WORKING", percent = 10,
            facilityDefinitionId = "barracks" }
        local actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Building", "work action verb")
        T.contains(actionText, "barracks", "work action target")
        T.contains(actionText, "10%", "work action progress")
        snapshot.actionInformation = { kind = "work_order",
            operation = "BUILD_OBJECT", status = "WORKING", percent = 57,
            objectInfoName = "crafted_04_116", buildDisplayName = "Log Fence" }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Building", "object build action verb")
        T.contains(actionText, "Log Fence", "object build action target")
        T.contains(actionText, "57%", "object build action progress")
        snapshot.actionInformation = {
            kind = "work_order",
            operation = "LUMBER",
            status = "TRAVEL_TO_STATION",
            phase = "CHOPPING",
            percent = 31,
        }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Chopping LUMBER", "lumber work phase is shown")
        T.contains(actionText, "work 31%", "lumber work progress is explicit")
        T.falsy(string.find(actionText, "traveling", 1, true),
            "chopping lumber is not mislabeled as traveling")
        snapshot.actionInformation.phase = "OUTPUT_DESTINATION_APPROACH"
        snapshot.actionInformation.status = "TRAVEL_TO_STOCKPILE"
        snapshot.actionInformation.percent = 99
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Delivering wood", "lumber delivery phase is shown")
        T.contains(actionText, "work 99%", "lumber delivery retains work progress")
        T.falsy(string.find(actionText, "traveling", 1, true),
            "lumber delivery is not mislabeled as generic traveling")
        snapshot.actionInformation.phase = "WAITING_FOR_STOCKPILE"
        snapshot.actionInformation.waitingFor = "stockpile"
        snapshot.actionInformation.waitingReason = "storage_full"
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Waiting for stockpile (storage full)",
            "lumber stockpile capacity reason is visible")
        snapshot.actionInformation.phase = "BLOCKED"
        snapshot.actionInformation.waitingFor = nil
        snapshot.actionInformation.waitingReason = nil
        snapshot.actionInformation.blockedReason = "lumber_travel_stalled"
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Blocked: navigation stalled",
            "lumber navigation block reason is visible")
        snapshot.actionInformation = { kind = "return_home", percent = 35 }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Returning Home", "home travel action")
        T.contains(actionText, "35%", "home travel progress")
        snapshot.actionInformation = { kind = "at_home" }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Idle", "idle-at-home action")
        snapshot.actionInformation = {
            kind = "activity",
            activityId = "facility:sleep",
            labelKey = "UI_PNC_Activity_Sleeping",
            fallback = "Sleeping",
            phase = "SLEEPING",
            facilityDefinitionId = "barracks",
        }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Sleeping", "facility activity label")
        T.contains(actionText, "barracks", "facility activity target")
        snapshot.actionInformation = {
            kind = "activity",
            activityId = "facility:survival.eat.inventory",
            labelKey = "UI_PNC_Activity_Eating",
            fallback = "Eating",
            phase = "STARTING",
            activityItemFullType = "Base.Apple",
            activityItemLabelKey = "UI_PNC_Action_FoodTarget",
        }
        getText = function(key)
            if key == "UI_PNC_Action_FoodTarget" then return "food" end
            if key == "UI_PNC_Activity_Eating" then return "Eating" end
            if key == "UI_PNC_Activity_Drinking" then return "Drinking" end
            if key == "UI_PNC_Activity_Consuming" then return "Consuming" end
            if key == "UI_PNC_Recovery_Gasping" then return "*Gasping*" end
            return key
        end
        getItemNameFromFullType = function(fullType)
            return fullType == "Base.Apple" and "Apple" or fullType
        end
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Eating", "eating activity label")
        T.contains(actionText, "Apple", "eating activity item")
        T.contains(actionText, "preparing", "eating activity phase")
        snapshot.actionInformation.labelKey = "UI_PNC_Activity_Drinking"
        snapshot.actionInformation.fallback = "Drinking"
        snapshot.actionInformation.activityConsumptionMode = "dual"
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Consuming", "dual-purpose activity uses a neutral verb")
        T.falsy(string.find(actionText, "Drinking", 1, true),
            "dual-purpose activity does not mislabel food as drinking")
        snapshot.staminaRecovery = {
            active = true,
            sessionId = 2,
            emoteKey = "UI_PNC_Recovery_Gasping",
        }
        local recoveryText, recoveryColor, recoveryActive =
            PNC.NameplatePresentation.RecoveryStatus(snapshot)
        T.equal(recoveryText, "*Gasping*", "recovery emote was localized")
        T.equal(recoveryActive, true, "active recovery emote was hidden")
        T.equal(recoveryColor.r, 1.0, "recovery emote did not use its own color")
        snapshot.staminaRecovery.active = false
        recoveryText, recoveryColor, recoveryActive =
            PNC.NameplatePresentation.RecoveryStatus(snapshot)
        T.equal(recoveryText, "", "inactive recovery emote remained visible")
        T.equal(recoveryActive, false, "inactive recovery status remained active")
        snapshot.actionInformation = {
            kind = "work_order",
            operation = "PROVISION_PICKUP",
            status = "TRAVEL_TO_STOCKPILE",
            percent = 0,
            activityItemFullType = "Base.Apple",
        }
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.contains(actionText, "Grabbing", "provision pickup action verb")
        T.contains(actionText, "Apple", "provision pickup actual item")
        snapshot.actionInformation = {
            kind = "behavior",
            behaviorId = "GuardAnchor",
            activityId = "job:GuardAnchor",
            fallback = "Guard Anchor",
        }
        snapshot.bodyHealth.wounds = {}
        actionText = PNC.NameplatePresentation.ActionStatus(snapshot)
        T.equal(actionText, "", "behavior state is not rendered as an action")
        snapshot.actionInformation = nil

        local entriesSource = T.read(
            "ProjectHoomans", "client", "PNC/UI/Nameplates/PNC_NameplateEntries.lua"
        )
        T.falsy(string.find(tostring(entriesSource), tostring("hpText"), 1, true), "numeric HP cache returned")

        PNC.NameplateBodies = {}
        PNC.Network = { ClientState = { snapshots = {} } }
        PNC.FactionDebugOverlay = {
            GetNPCDiagnostic = function()
                return {
                    factionName = "Mill Looters",
                    archetypeID = "looter",
                    role = "raider",
                    rank = "member",
                    relationState = "war",
                    atWarWithPlayer = true,
                    intent = "attack",
                    intentReason = "factions_at_war",
                    attackAllowed = true,
                    tacticalClass = "hostile",
                    attackPlayers = true,
                    attackNPCs = true,
                    attackZombies = true,
                    orderKind = "hostile_hunt",
                    activeJob = "HuntNearestPlayer",
                    relationship = {
                        approval = 12,
                        respect = 8,
                        familiarity = 6,
                        state = "neutral",
                        revision = 2,
                    },
                    morale = 3,
                }
            end,
            GetRelationshipChange = function()
                return {
                    kind = "social_event",
                    memoryType = "treated_wound",
                    knowledgeSource = "experienced",
                    approvalDelta = 4,
                    respectDelta = 2,
                    familiarityDelta = 1,
                    moraleDelta = 1,
                    stateBefore = "unknown",
                    stateAfter = "neutral",
                }, 1
            end,
        }
        T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        T.load("ProjectHoomans", "client", "PNC/UI/Nameplates/PNC_NameplateEntries.lua")
        local factionLine1
        local factionLine2
        local factionLine3
        local relationshipLine
        local relationshipChangeLine
        local factionTone
        local relationshipTone
        local relationshipChangeTone
        factionLine1,
        factionLine2,
        factionLine3,
        relationshipLine,
        relationshipChangeLine,
        factionTone,
        relationshipTone,
        relationshipChangeTone =
            PNC.NameplateEntries.BuildFactionDebugLines(
                { id = "npc_debug" },
                { showFactionDebug = true }
            )
        T.contains(factionLine1, "Mill Looters",
            "faction nameplate organization")
        T.contains(factionLine2, "war=true",
            "faction nameplate war state")
        T.contains(factionLine2, "attack=true",
            "faction nameplate resolved attack")
        T.contains(factionLine3, "order=hostile_hunt",
            "faction nameplate tactical order")
        T.equal(factionTone, "danger",
            "faction nameplate hostile tone")
        T.contains(relationshipLine, "A=+12",
            "relationship nameplate approval")
        T.contains(relationshipLine, "state=neutral",
            "relationship nameplate state")
        T.contains(relationshipChangeLine,
            "CHANGE treated_wound [social_event]",
            "relationship nameplate change type")
        T.contains(relationshipChangeLine, "dA=+4",
            "relationship nameplate approval delta")
        T.contains(relationshipChangeLine,
            "unknown>neutral",
            "relationship nameplate state transition")
        T.equal(relationshipTone, "neutral",
            "relationship nameplate current tone")
        T.equal(relationshipChangeTone, "success",
            "relationship nameplate positive change tone")

        local rendererSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer.lua"
        )
        T.falsy(string.find(tostring(rendererSource), tostring("entry.hpText"), 1, true), "numeric HP rendering returned")

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer.lua"
        )
        T.truthy(
            type(PNC.NameplateRenderer.Render) == "function",
            "canonical renderer entry loads its public API"
        )
        local pathLines = PNC.NameplateRenderer.BuildPathDebugLines({
            navigationPolicy = "local",
            navigationProvider = "engine_path",
            navigationPlanReason = "native_path_moving",
            navigationSteeringKind = "engine_native",
            navigationTraversalKind = "window_climb",
            movePhase = "active",
            moveMode = "walk",
            moveLastStep = "slide_preferred",
            moveGoalDistance = 0.82,
            moveNonProgressSteps = 4,
            moveRetargetCount = 3,
            moveSteeringTurnDot = 0,
            moveBlockReason = "no_goal_progress",
            navigationInvalidationReason = "fake_locomotion_stalled",
        })
        T.contains(pathLines[1], "NAV local/engine_path", "path algorithm")
        T.contains(pathLines[1], "native_path_moving", "native path state")
        T.contains(pathLines[1], "engine_native", "native movement owner")
        T.contains(pathLines[1], "window_climb", "path action edge")
        T.contains(pathLines[2], "np=4", "path non-progress counter")
        T.contains(pathLines[2], "rt=3", "path retarget counter")
        T.contains(pathLines[2], "turn=90", "path turn angle")
        T.contains(pathLines[3], "no_goal_progress", "path block reason")
        T.contains(
            pathLines[3],
            "fake_locomotion_stalled",
            "path replan reason"
        )

        local combatLines = PNC.NameplateRenderer.BuildCombatDebugLines({
            mode = "ranged",
            decision = "clearing_fire_lane",
            surroundedCount = 1,
            pressureCount = 4,
            visiblePressureCount = 3,
            pressureTolerance = 2,
            hordeCount = 7,
            visibleHordeCount = 5,
            targetCrowdCount = 3,
            target = {
                kind = "zombie",
                distSq = 16,
                visible = true,
                visibilityKind = "clear",
                threatening = true,
            },
            aimConfidence = 0.72,
            aimReadyInMs = 180,
            fireLaneSafe = false,
            fireLaneBlocker = { kind = "npc" },
            magazineCount = 5,
            magazineCapacity = 15,
            action = {
                attackType = "ranged",
                attackKind = "ranged",
                anim = "PNC_AttackRifle",
                animationRetries = 1,
                animationTriggerMode = "wasBumped+bumped_state",
                animationActionState = "bumped",
                hitRemainingMs = 120,
                finishRemainingMs = 420,
            },
            tacticalMove = {
                phase = "strafe",
                mode = "walk",
                reason = "clearing_fire_lane",
                lockRemainingMs = 300,
            },
        }, 3.5)
        T.contains(combatLines[1], "COMBAT ranged", "combat mode")
        T.contains(combatLines[1], "clearing_fire_lane", "combat decision")
        T.contains(combatLines[2], "pressure=3/4", "visible pressure")
        T.contains(combatLines[2], "tol=2", "pressure tolerance")
        T.contains(combatLines[2], "horde=5/7", "visible horde")
        T.contains(combatLines[3], "d=3.5", "live target distance")
        T.contains(combatLines[3], "ACTIVE", "active threat")
        T.contains(combatLines[4], "aim=72%", "aim confidence")
        T.contains(combatLines[4], "lane=BLOCKED:npc", "friendly fire blocker")
        T.contains(combatLines[4], "ammo=5/15", "combat ammo")
        T.contains(combatLines[5], "ACTION ranged/ranged", "attack timing")
        T.contains(
            combatLines[5],
            "via=wasBumped+bumped_state",
            "attack animation trigger"
        )
        T.contains(combatLines[5], "state=bumped", "attack action state")
        T.contains(combatLines[6], "MOVE strafe/walk", "tactical movement")

        local viewLines = PNC.NameplateRenderer.BuildCombatDebugLines({
            mode = "melee",
            attackType = "auto",
            decision = "melee_commit_window",
            visibleZombieCount = 2,
            nearbyZombieCount = 3,
            tacticalState = "retreat",
            retreatPhase = "retreat",
            retreatReason = "near_miss_kite",
            biteLaneClear = false,
            biteLaneReason = "bite_lane_wall",
            viewZombies = {
                {
                    id = "z1",
                    distSq = 1.44,
                    intent = "selected",
                    actionState = "walktoward",
                    visibilityKind = "clear",
                    targetKind = "npc",
                    targetId = "npc-a",
                    targetName = "Alex",
                    targetSource = "aggro_lease",
                },
                {
                    id = "z2",
                    distSq = 4,
                    intent = "biting",
                    actionState = "bumped",
                    visibilityKind = "clear",
                    bumpType = "Bite",
                },
            },
        })
        T.contains(viewLines[3], "VIEW zombies=2/3",
            "combat view counts")
        T.contains(viewLines[3], "intent=auto",
            "combat attack intent")
        T.contains(viewLines[4], "target=npc[Alex] via=aggro_lease",
            "zombie NPC target identity")
        T.contains(viewLines[5], "target=none",
            "zombie without target identity")
        T.contains(viewLines[3], "biteLane=bite_lane_wall",
            "blocked zombie attack lane")
        T.contains(viewLines[4], "id=z1 d=1.2 mode=selected",
            "selected visible zombie detail")
        T.contains(viewLines[5], "id=z2 d=2 mode=biting",
            "biting visible zombie detail")

        local animationLine =
            PNC.NameplateRenderer.BuildBodyAnimationDebugLine({
                getModData = function()
                    return {
                        PNC_ClientAttackRequestedAnim =
                            "PNC_Attack1H1",
                        PNC_BumpActionLease = true,
                    }
                end,
                getActionStateName = function() return "bumped" end,
                getBumpType = function() return "Attack1H1" end,
                isUseless = function() return true end,
                isMoving = function() return false end,
                isSneaking = function() return false end,
                getVariableBoolean = function() return false end,
            }, {
                anim = "PNC_Attack1H1",
            })
        T.contains(
            animationLine,
            "req=PNC_Attack1H1",
            "live animation request"
        )
        T.contains(
            animationLine,
            "bump=Attack1H1",
            "live engine bump"
        )
        T.contains(
            animationLine,
            "state=bumped",
            "live action state"
        )
        T.contains(
            animationLine,
            "useless=true",
            "live body mode"
        )
        local animationTrackLine =
            PNC.NameplateRenderer.BuildAnimationTrackDebugLine({
                getCurrentActionContextStateName = function()
                    return "bumped"
                end,
                getAnimationStateName = function()
                    return "bumped"
                end,
                isAnimationUpdatingThisFrame = function()
                    return true
                end,
                dbgGetAnimTrackName = function(_, layer, track)
                    if layer == 0 and track == 0 then
                        return "Bob_IdleBat"
                    end
                    if layer == 0 and track == 1 then
                        return "Bob_Attack1Hand01_Hit"
                    end
                    return ""
                end,
                dbgGetAnimTrackTime = function(_, layer, track)
                    return track == 1 and 0.42 or 0.75
                end,
                dbgGetAnimTrackWeight = function(_, layer, track)
                    return track == 1 and 1.0 or 0.0
                end,
            })
        T.contains(
            animationTrackLine,
            "clip=Bob_Attack1Hand01_Hit",
            "visible animation track"
        )
        T.contains(
            animationTrackLine,
            "slot=0:1",
            "visible animation slot"
        )
        T.contains(
            animationTrackLine,
            "frame@30=12",
            "live animation frame"
        )
        T.contains(
            animationTrackLine,
            "weight=1.000",
            "visible animation blend weight"
        )
        PNC.AnimationTrace = {
            GetOverlayLine = function()
                return "TRACE #7 fail=action_handoff_missing"
            end,
        }
        T.contains(
            PNC.NameplateRenderer.BuildAnimationTraceDebugLine({}),
            "fail=action_handoff_missing",
            "retained animation trace overlay"
        )

        local renderedLines = 0
        local renderedGeometry = {
            cone = 0,
            target = 0,
            blocker = 0,
            movement = 0,
        }
        local renderedText = {}
        isoToScreenX = function(_, x, y) return (x - y) * 32 end
        isoToScreenY = function(_, x, y, z)
            return (x + y) * 16 - z * 96
        end
        getTextManager = function()
            return {
                getFontHeight = function() return 12 end,
                MeasureStringX = function(_, _, text) return #text * 6 end,
            }
        end
        PNC.NameplatePresentation.DrawOutlinedText =
            function(_, text)
                renderedText[#renderedText + 1] = text
            end
        local manager = {
            playerIndex = 0,
            x = 0,
            y = 0,
            drawLine2 = function(_, _, _, _, _, _, r, g, b)
                renderedLines = renderedLines + 1
                if math.abs(r - 0.25) < 0.001
                    and math.abs(g - 0.90) < 0.001
                    and math.abs(b - 1.00) < 0.001
                then
                    renderedGeometry.cone = renderedGeometry.cone + 1
                elseif math.abs(r - 1.00) < 0.001
                    and math.abs(g - 0.22) < 0.001
                    and math.abs(b - 0.16) < 0.001
                then
                    renderedGeometry.target = renderedGeometry.target + 1
                elseif math.abs(r - 1.00) < 0.001
                    and math.abs(g - 0.15) < 0.001
                    and math.abs(b - 0.80) < 0.001
                then
                    renderedGeometry.blocker = renderedGeometry.blocker + 1
                elseif math.abs(r - 0.50) < 0.001
                    and math.abs(g - 1.00) < 0.001
                    and math.abs(b - 0.30) < 0.001
                then
                    renderedGeometry.movement = renderedGeometry.movement + 1
                end
            end,
        }
        local forward = {
            getX = function() return 1 end,
            getY = function() return 0 end,
        }
        local zombie = {
            isDead = function() return false end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return forward end,
        }
        local attackerZombie = {
            isDead = function() return false end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getActionStateName = function() return "bumped" end,
            getBumpType = function() return "Bite" end,
            getPath2 = function() return nil end,
        }
        PNC.Perception = {
            FindZombieByID = function(id)
                if id == "attacker-zed" then
                    return attackerZombie
                end
                return nil
            end,
        }
        PNC.NameplateRenderer.RenderCombatDebug(manager, {
            zombie = zombie,
            snapshot = {
                attackMode = true,
                combatDebugState = {
                    mode = "ranged",
                    decision = "clearing_fire_lane",
                    zombieAttacker = {
                        zombieId = "attacker-zed",
                        targetKind = "npc",
                        targetId = "npc-debug",
                        targetName = "Alex Mercer",
                        phase = "windup",
                        ageMs = 40,
                        x = 1,
                        y = 0,
                        z = 0,
                        actionState = "bumped",
                        bumpType = "Bite",
                        path2Active = false,
                    },
                    target = {
                        kind = "zombie",
                        id = "z1",
                        x = 4,
                        y = 0,
                        z = 0,
                        visible = true,
                    },
                    fireLaneSafe = false,
                    fireLaneBlocker = {
                        kind = "npc",
                        id = "ally",
                        x = 2,
                        y = 0,
                        z = 0,
                    },
                    tacticalMove = {
                        phase = "strafe",
                        reason = "clearing_fire_lane",
                        x = 0,
                        y = 2,
                        z = 0,
                        mode = "walk",
                    },
                    meleeRange = 1.3,
                    rangedPreferredDistance = 5,
                    rangedRange = 8.5,
                    pressureRadius = 3,
                    hordeRadius = 5.5,
                    coneRadius = 8.5,
                    coneHalfAngleDegrees = 55,
                },
            },
        })
        T.truthy(renderedLines > 0, "combat geometry was not rendered")
        T.truthy(renderedGeometry.cone > 0, "combat cone was not rendered")
        T.truthy(renderedGeometry.target > 0, "combat target marker was not rendered")
        T.truthy(renderedGeometry.blocker > 0, "fire-lane blocker was not rendered")
        T.truthy(renderedGeometry.movement > 0, "tactical movement was not rendered")
        local renderedTextJoined = table.concat(renderedText, "\n")
        T.contains(
            renderedTextJoined,
            "COMBAT ranged",
            "combat label rendered"
        )
        T.contains(
            renderedTextJoined,
            "ZED -> Alex Mercer | zed=attacker-zed",
            "zombie attacker target name rendered"
        )
        T.contains(
            renderedTextJoined,
            "state=bumped bump=Bite",
            "zombie attacker action graph rendered"
        )

        getCore = function()
            return { getZoom = function() return 1 end }
        end
        getTimeInMillis = function() return 1000 end
        local speechDraws = {}
        TextDrawObject = {
            new = function()
                local object = {}
                object.setDefaultColors = function(_, r, g, b, a)
                    object.defaultColor = { r = r, g = g, b = b, a = a }
                end
                object.setOutlineColors = function(_, r, g, b, a)
                    object.outlineColor = { r = r, g = g, b = b, a = a }
                end
                object.ReadString = function(_, font, text, maxChars)
                    object.font = font
                    object.text = text
                    object.maxChars = maxChars
                end
                object.getHeight = function() return 36 end
                object.Draw = function(_, x, y, outlines, alpha)
                    speechDraws[#speechDraws + 1] = {
                        object = object,
                        x = x,
                        y = y,
                        outlines = outlines,
                        alpha = alpha,
                    }
                end
                return object
            end,
        }
        local positionedText = {}
        PNC.NameplatePresentation.DrawOutlinedText = function(_, text, x, y)
            positionedText[#positionedText + 1] = { text = text, x = x, y = y }
        end
        local liveRenderManager = {
            playerIndex = 0,
            x = 0,
            y = 0,
            player = {
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            },
            clearStencilRect = function() end,
            entries = {
                {
                    debugOnly = false,
                    zombie = {
                        isDead = function() return false end,
                        getX = function() return 0 end,
                        getY = function() return 0 end,
                        getZ = function() return 0 end,
                    },
                    snapshot = { healthState = "normal" },
                    name = "Replying NPC",
                    nameWidth = 60,
                    nameColor = { r = 1, g = 1, b = 1, a = 1 },
                    healthVisible = false,
                    staminaVisible = false,
                    speechText = "This reply wraps across several lines.",
                    speechTextWidth = 120,
                    speechVisible = true,
                    speech = {
                        message = {
                            presentationState = {
                                speechColor = { r = 255, g = 128, b = 32, a = 1 },
                            },
                        },
                    },
                    actionVisible = true,
                    actionText = "Working 50%",
                    actionTextWidth = 66,
                    actionColor = { r = 0.35, g = 0.88, b = 1, a = 1 },
                },
            },
        }
        PNC.NameplateRenderer.Render(liveRenderManager, { enabled = true })
        T.equal(#speechDraws, 1, "speech text object was rendered")
        T.equal(speechDraws[1].object.font, "Medium",
            "nameplate reply uses the larger player font")
        T.equal(speechDraws[1].object.maxChars, 42,
            "nameplate reply uses bounded wrapping")
        T.equal(speechDraws[1].object.defaultColor.g, 128 / 255,
            "nameplate reply keeps message color")
        T.equal(speechDraws[1].object.outlineColor.r, 0,
            "nameplate reply has a dark text glow")
        T.equal(speechDraws[1].y, -205,
            "wrapped reply is anchored above the activity line")
        T.equal(positionedText[1].text, "Working 50%",
            "activity text remains rendered separately")
        T.equal(positionedText[1].y, -166,
            "activity text keeps its reserved slot")

        positionedText = {}
        liveRenderManager.entries[1].recoveryVisible = true
        liveRenderManager.entries[1].recoveryText = "*Panting*"
        liveRenderManager.entries[1].recoveryTextWidth = 54
        liveRenderManager.entries[1].recoveryColor = { r = 1, g = 0.78, b = 0.42, a = 1 }
        PNC.NameplateRenderer.Render(liveRenderManager, { enabled = true })
        T.equal(positionedText[1].text, "*Panting*",
            "recovery emote did not take priority over activity text")

        local unknownBody = {
            getX = function() return 2 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
        }
        PNC.NameplateBodies.Index = function() return {} end
        PNC.NameplateBodies.Resolve = function(_, uuid)
            return uuid == "unknown-npc" and unknownBody or nil
        end
        PNC.NameplateBodies.Tag = function() end
        PNC.Network.ClientState.snapshots = {
            ["unknown-npc"] = {
                id = "unknown-npc",
                name = "Secret Name",
                alive = true,
                presenceState = "LIVE",
                x = 2,
                y = 2,
                z = 0,
                hpCurrent = 100,
                hpMax = 100,
                staminaCurrent = 100,
                staminaMax = 100,
                healthState = "normal",
                debugState = { aiState = "Combat" },
            },
        }
        getPlayerScreenLeft = function() return 0 end
        getPlayerScreenTop = function() return 0 end
        getPlayerScreenWidth = function() return 1280 end
        getPlayerScreenHeight = function() return 720 end
        getTimeInMillis = function() return 1000 end
        getCell = function()
            return { getZombieList = function() return {} end }
        end
        getSpecificPlayer = function()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
        end
        local overlayManager = {
            playerIndex = 0,
            entries = {},
            updateCounter = 5,
            setX = function() end,
            setY = function() end,
            setWidth = function() end,
            setHeight = function() end,
        }
        PNC.NameplateEntries.Refresh(overlayManager, {
            enabled = true,
            showNameplateDebug = true,
            showAIDebug = false,
            debugShowAnimation = false,
        })
        T.truthy(overlayManager.entries["unknown-npc"] ~= nil,
            "debug scope keeps an undisclosed NPC in the render set")
        T.falsy(overlayManager.entries["unknown-npc"].scopes.identity,
            "debug scope does not disclose NPC identity")
        T.truthy(overlayManager.entries["unknown-npc"].scopes.debug,
            "debug scope is independently enabled")
        T.falsy(overlayManager.entries["unknown-npc"].actionVisible,
            "debug scope does not promote activity text")
        T.equal(overlayManager.entries["unknown-npc"].name,
            "Stranger",
            "undisclosed identity remains private in entry data")

        PNC.NameplateSpeech.SetPending(
            "unknown-npc",
            "other-npc-request",
            "other-npc-conversation"
        )
        overlayManager.updateCounter = 5
        PNC.NameplateEntries.Refresh(overlayManager, {
            enabled = true,
            showAIDebug = false,
            debugShowAnimation = false,
        })
        T.truthy(overlayManager.entries["unknown-npc"] ~= nil,
            "active speech keeps an undisclosed NPC in the render set")
        T.truthy(overlayManager.entries["unknown-npc"].speech
            and overlayManager.entries["unknown-npc"].speech.pending,
            "other-NPC loading state reaches the nameplate pipeline")
        T.falsy(overlayManager.entries["unknown-npc"].scopes.identity,
            "conversation scope does not disclose NPC identity")
        T.falsy(overlayManager.entries["unknown-npc"].scopes.debug,
            "conversation scope does not enable debug text")
        T.truthy(overlayManager.entries["unknown-npc"].scopes.conversation,
            "conversation scope is independently enabled")
        T.falsy(overlayManager.entries["unknown-npc"].actionVisible,
            "conversation scope does not promote activity text")
        T.equal(overlayManager.entries["unknown-npc"].speechText, ".",
            "other-NPC loading state uses the shared typing indicator")

        local conversationOnlyManager = {
            playerIndex = 0,
            x = 0,
            y = 0,
            player = liveRenderManager.player,
            clearStencilRect = function() end,
            entries = {
                {
                    debugOnly = false,
                    scopes = {
                        identity = false,
                        debug = false,
                        conversation = true,
                    },
                    zombie = zombie,
                    snapshot = { healthState = "normal" },
                    name = "Unknown survivor",
                    nameWidth = 90,
                    nameColor = { r = 1, g = 1, b = 1, a = 1 },
                    healthVisible = true,
                    staminaVisible = true,
                    speechText = "Only the conversation scope is visible.",
                    speechTextWidth = 120,
                    speechVisible = true,
                    speech = {
                        message = {
                            presentationState = {
                                speechColor = { r = 80, g = 220, b = 255, a = 1 },
                            },
                        },
                    },
                    actionVisible = true,
                    actionText = "Working 50%",
                    actionTextWidth = 66,
                    actionColor = { r = 0.35, g = 0.88, b = 1, a = 1 },
                },
            },
        }
        local speechCountBefore = #speechDraws
        local textCountBefore = #positionedText
        PNC.NameplateRenderer.Render(conversationOnlyManager, { enabled = true })
        T.equal(#speechDraws, speechCountBefore + 1,
            "conversation-only entry still renders speech")
        T.equal(#positionedText, textCountBefore,
            "conversation-only entry does not render identity or activity")

        local debugOnlyManager = {
            playerIndex = 0,
            x = 0,
            y = 0,
            player = liveRenderManager.player,
            clearStencilRect = function() end,
            entries = {
                {
                    debugOnly = true,
                    scopes = {
                        identity = false,
                        debug = true,
                        conversation = false,
                    },
                    worldX = 2,
                    worldY = 2,
                    worldZ = 0,
                    name = "Unknown survivor",
                    nameWidth = 90,
                    nameColor = { r = 1, g = 1, b = 1, a = 1 },
                    debugText = "AI: combat",
                    debugTextWidth = 60,
                },
            },
        }
        local debugTextCountBefore = #positionedText
        PNC.NameplateRenderer.Render(debugOnlyManager, {
            enabled = true,
            showNameplateDebug = true,
            showAIDebug = false,
        })
        T.equal(#positionedText, debugTextCountBefore + 1,
            "debug-only entry renders its independent overlay")
        T.equal(positionedText[#positionedText].text, "AI: combat",
            "debug-only entry does not render the undisclosed identity")
        PNC.NameplateSpeech.ClearPending("unknown-npc", "other-npc-request")
    end)

    T.test("nameplate_tool_feedback", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local clock = 1000
        getTimeInMillis = function() return clock end
        UIFont = { Small = "Small", Medium = "Medium", Large = "Large" }
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, value)
                    return #tostring(value) * 7
                end,
                getFontHeight = function() return 12 end,
            }
        end
        PNC = {
            Core = { Now = function() return clock end },
            Nameplates = {
                Settings = {
                    relationshipFeedbackScale = 1.0,
                    nameplateTextScale = 1.0,
                    nameplateBarScale = 1.0,
                },
            },
        }
        PNC.SettingsStore = {
            Set = function(_, key, value)
                PNC.Nameplates.Settings[key] = value
                return value
            end,
        }

        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateDisplaySettings.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplatePresentation.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateToolFeedback.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateToolFeedbackRenderer.lua")

        local Feedback = PNC.NameplateToolFeedback
        Feedback.Reset()
        T.truthy(Feedback.PushResult({
            npcID = "npc-stay",
            commandID = "stay",
            accepted = true,
            reason = "commanded",
            requestID = "request-1",
            callID = "call-1",
            commandSource = "llm_tool",
        }, clock), "accepted LLM order publishes feedback")

        local accepted = Feedback.Get("npc-stay", clock + 100)
        T.equal(accepted.status, "accepted", "accepted feedback status")
        T.equal(Feedback.GetDisplayText(accepted),
            "Switching to Guard mode", "stay order uses guard-mode label")
        T.falsy(Feedback.PushResult({
            npcID = "npc-stay",
            commandID = "stay",
            accepted = true,
            reason = "commanded",
            requestID = "request-1",
            callID = "call-1",
        }, clock + 120), "duplicate tool result is ignored")

        T.truthy(Feedback.PushResult({
            npcID = "npc-follow",
            commandID = "follow",
            accepted = false,
            reason = "not_owner",
            requestID = "request-2",
            callID = "call-2",
        }, clock + 140), "rejected LLM order publishes feedback")
        local rejected = Feedback.Get("npc-follow", clock + 160)
        T.equal(rejected.status, "rejected", "rejected feedback status")
        T.equal(Feedback.GetDisplayText(rejected),
            "Follow mode unavailable", "rejected order uses command label")
        T.truthy(Feedback.Get("npc-stay", clock + 200),
            "separate NPC feedback remains independent")

        local handlers = {}
        PNC.Const = {
            CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
            CMD_LLM_SOCIAL_REACTION_RESULT = "LLMSocialReactionResult",
            CMD_PLAYER_EMOTE_INTERACTION_RESULT = "PlayerEmoteInteractionResult",
            CMD_COMPANION_COMMAND_RESULT = "CompanionCommandResult",
            CMD_SOCIAL_GREETING = "SocialGreeting",
            CMD_MAP_COMMAND_RESULT = "MapCommandResult",
            CMD_FACTION_TOLL = "FactionToll",
            CMD_CONVERSATION_CEASEFIRE_RESULT = "ConversationCeasefireResult",
            CMD_CONVERSATION_BLOCK = "ConversationBlock",
            CMD_CONVERSATION_OUTCOME = "ConversationOutcome",
            CMD_CONVERSATION_RECRUIT_RESULT = "ConversationRecruitResult",
            CMD_CONVERSATION_SETTLEMENT_ADMISSION_RESULT =
                "ConversationSettlementAdmissionResult",
            CMD_CONVERSATION_DEPARTURE_RESULT = "ConversationDepartureResult",
        }
        PNC.Network = { ClientState = {} }
        PNC.Client = {
            Internal = {
                RegisterServerCommand = function(command, callback)
                    handlers[command] = callback
                end,
            },
        }
        PNC.Conversation = {}
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_InteractionResults.lua")
        Feedback.Reset()
        handlers.CompanionCommandResult({
            commandID = "stay",
            id = "npc-router",
            requestID = "request-router",
            callID = "call-router",
            commandSource = "llm_tool",
            accepted = true,
        })
        T.equal(Feedback.GetDisplayText(Feedback.Get("npc-router", clock)),
            "Switching to Guard mode",
            "LLM command result enters the nameplate feedback pipe")

        local calls = { rects = {}, texts = {} }
        local manager = {
            drawRect = function(_, x, y, width, height, alpha, r, g, b)
                calls.rects[#calls.rects + 1] = { x, y, width, height, alpha, r, g, b }
            end,
            drawText = function(_, value)
                calls.texts[#calls.texts + 1] = value
            end,
        }
        local rendered = PNC.NameplateToolFeedbackRenderer.Draw(
            manager,
            "npc-router",
            100,
            80,
            { currentTime = clock + 200, zoom = 1 }
        )
        T.truthy(rendered, "active tool feedback renders")
        T.truthy(#calls.rects > 0, "tool feedback renders a status marker")
        T.contains(table.concat(calls.texts, "|"), "Guard mode",
            "tool feedback renderer draws the command label")

        clock = clock + Feedback.DURATION_MS + 1
        T.falsy(Feedback.Get("npc-router", clock),
            "tool feedback expires")
    end)

    T.test("native_goal_circuit_breaker", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/PNC_PathService_Lane.lua"

        local now = 1000
        PNC = {
            Core = { Now = function() return now end },
            Const = {
                ENGINE_PATH_FAILURE_LIMIT = 2,
                ENGINE_PATH_BLOCKED_GOAL_COOLDOWN_MS = 10000,
                ENGINE_PATH_BLOCKED_GOAL_CHANGE_DISTANCE = 1.5,
            },
            PathService = { Internal = {} },
        }
        PNC.PathService.Internal.Core = PNC.Core

        T.load(FILE)

        local Internal = PNC.PathService.Internal
        local lane = {}
        local goal = { x = 10, y = 20, z = 0 }

        T.truthy(not Internal.noteNativeGoalFailure(lane, goal, now),
            "first native failure opened the circuit")
        T.truthy(Internal.noteNativeGoalFailure(lane, goal, now + 100),
            "second native failure did not open the circuit")
        T.truthy(Internal.isNativeGoalBlocked(lane, goal, now + 200),
            "same unreachable goal was not suppressed")
        T.truthy(not Internal.isNativeGoalBlocked(
                lane,
                { x = 12, y = 20, z = 0 },
                now + 200
            ),
            "meaningfully changed goal remained suppressed")
        T.truthy(lane.nativeFailureCount == 0,
            "changed goal did not reset native failure history")

        -- Follow goals need the same one-retry grace as ordinary engine routes. A
        -- transient single-player handoff failure must not immediately block a
        -- companion's route.
        lane = { intentReason = "follow_owner_walk" }
        T.truthy(not Internal.noteNativeGoalFailure(lane, goal, now),
            "follow goal blocked after its first native failure")
        T.truthy(Internal.noteNativeGoalFailure(lane, goal, now + 100),
            "follow goal did not block after its retry failed")
    end)

    T.test("npc_authoring_body_map", function()
        local F = require('tests/support/pnc_authoring_ui')()
        -- uses shared kernel T
        local textures = {}
        getTexture = function(path)
            local shape = { x = 50, y = 50, w = 20, h = 20 }
            if string.find(path, 'head$', 1) then shape = { x = 50, y = 5, w = 22, h = 25 }
            elseif string.find(path, 'neck$', 1) then shape = { x = 54, y = 32, w = 14, h = 12 }
            elseif string.find(path, 'chest$', 1) then shape = { x = 35, y = 40, w = 50, h = 75 }
            elseif string.find(path, 'abdomen$', 1) then shape = { x = 40, y = 95, w = 40, h = 45 }
            elseif string.find(path, 'groin$', 1) then shape = { x = 44, y = 120, w = 30, h = 25 } end
            local t = { path = path, getOffsetX = function() return shape.x end, getOffsetY = function() return shape.y end,
                getWidth = function() return shape.w end, getHeight = function() return shape.h end }
            textures[path] = t
            return t
        end
        local Map = require 'PNC/UI/NPCAuthoring/PNC_NPCAuthoringBodyMap'
        local selected
        local map = Map:new(0, 0, 246, 604, function(id) selected = id end)
        map:initialise(); map:instantiate()
        map:SetState(false, { head = { equipped = 0 }, neck = { equipped = 1 }, torso = { equipped = 2 }, waist = { equipped = 1 } }, 'torso')
        map:onMouseDown(120, 30)
        T.equal(selected, 'head', 'scaled head selection uses native trimmed texture bounds')
        map:onMouseDown(120, 70)
        T.equal(selected, 'neck', 'neck has its own clickable region')
        map:onMouseDown(120, 250)
        T.equal(selected, 'waist', 'native groin z-order wins over overlapping abdomen')
        T.falsy(map:Hit(-1, -1), 'outside body map never changes a loadout region')
        map:onMouseDown(3, 3)
        T.equal(selected, nil, 'empty silhouette space clears the body-map selection')
        local drawn = {}
        function map:drawTextureScaledUniform(texture, _, _, _, alpha, r, g, b) drawn[texture.path] = { alpha, r, g, b } end
        map:render()
        local green = drawn['media/ui/BodyParts/bps_male_neck']
        T.truthy(green[3] > green[2] and green[3] > green[4], 'equipped region is green')
        local empty = drawn['media/ui/BodyParts/bps_male_head']
        T.truthy(empty[3] < .7, 'empty region does not claim to have equipment')
        map:SetState(true, map.counts, 'head')
        T.truthy(textures['media/ui/BodyParts/bps_female_head'], 'changing NPC gender rebinds native female silhouette')
        map.width, map.height = 80, 400
        local x, y, scale = map:Projection()
        T.near(scale, 80 / 123, .0001, 'compact width preserves native aspect ratio')
        map:onMouseDown(x + 60 * scale, y + 15 * scale)
        T.equal(selected, 'head', 'letterboxed/scaled silhouette retains correct hit coordinates')
        BodyPartType = { FromIndex = function(index) return index end, getDisplayName = function(index) return 'Part ' .. index end }
        getCore = function() return { getScreenWidth = function() return 640 end, getScreenHeight = function() return 480 end } end
        getMouseX, getMouseY = function() return 630 end, function() return 470 end
        getTextManager = function() return { getFontHeight = function() return 18 end, MeasureStringX = function(_, _, value) return #value * 8 end } end
        PNC.NPCAuthoringCatalog.Find = function(id) return { label = 'Item ' .. id, script = { getNormalTexture = function() return { icon = id } end } } end
        map.width, map.height, map.sex = 246, 604, nil
        map:SetState(false, map.counts, 'torso', {
            { group = 'torso', type = 'Hoodie' }, { group = 'torso', type = 'Vest' }, { group = 'head', type = 'Hat' },
        })
        function map:getMouseX() return 120 end
        function map:getMouseY() return 120 end
        map:onMouseMove()
        local tip = map.tooltipUI
        T.truthy(tip.visible and tip.inUIManager, 'hover registers a visible native-lifecycle tooltip')
        T.equal(tip.heading, 'Part 6', 'tooltip names the actual body part rather than only its clothing group')
        T.equal(#tip.rows, 2, 'tooltip lists only equipped items in the hovered region group')
        T.equal(tip.rows[1].texture.icon, 'Hoodie', 'tooltip carries the actual equipped item icon')
        tip:prerender()
        local icons = 0
        function tip:drawRectBorder() end
        function tip:drawText() end
        function tip:drawTextureScaledAspect() icons = icons + 1 end
        tip:render()
        T.equal(icons, 2, 'tooltip renders both equipped item icons')
        T.truthy(tip.x >= 0 and tip.x + tip.width <= 640 and tip.y >= 0 and tip.y + tip.height <= 480, 'tooltip stays inside the screen near its lower-right edge')
        map:setVisible(false); tip:prerender()
        T.falsy(tip.inUIManager, 'hiding the owner removes a tooltip even without another mouse move')
        map:onMouseMoveOutside()
        T.falsy(tip.visible, 'leaving the silhouette clears the tooltip')
    end)

    T.test("perception_debug", function()
        -- uses shared kernel T
        T.addPackagePaths()
        -- The shared preview façade lives in Core's client tree. Keep the normal
        -- Hoomans paths, then append Core's client-root lookup without depending on a
        -- machine-specific runtime path.
        T.addPackagePaths({ { "PsychopatzCore", "client" } })

        local SquareRules = {
            GetObjectProperty = function() return nil end,
            ClassifySleepSurface = function(object)
                return object and object.sleepSurface
            end,
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsClientCode = function() return true end },
            World = { SquareRules = SquareRules },
        }
        PNC = { ConvoEngine = {} }

        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetCatalog.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCampSite.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry.lua")

        SeatingManager = {
            getInstance = function()
                return {
                    getTilePositionCount = function(_, object)
                        return tonumber(object and object.seatCount) or 0
                    end,
                }
            end,
        }

        local function object(x, y, z, name, sprite)
            local value = {
                x = x, y = y, z = z, name = name, sprite = sprite,
            }
            value.getX = function(self) return self.x end
            value.getY = function(self) return self.y end
            value.getZ = function(self) return self.z end
            value.getName = function(self) return self.name end
            value.getObjectName = function(self) return self.name end
            value.getSpriteName = function(self) return self.sprite end
            value.getSprite = function() return nil end
            value.getContainer = function() return nil end
            return value
        end

        local roomDefinition = {
            getIDString = function() return "living-room-1" end,
            getName = function() return "living room" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getX2 = function() return 14 end,
            getY2 = function() return 14 end,
            getZ = function() return 0 end,
        }
        local room = {}
        local roomSquare
        local building
        room.getRoomDef = function() return roomDefinition end
        room.getIDString = function() return "living-room-1" end
        room.getName = function() return "living room" end
        room.getSquares = function() return { roomSquare } end
        room.getFreeTile = function() return roomSquare end

        local chair = object(10, 10, 0, "Wooden chair", "furniture_seating_01_0")
        chair.seatCount = 1
        local bed = object(11, 10, 0, "Bed", "furniture_bedding_01_0")
        bed.sleepSurface = "bed"
        local sink = object(12, 10, 0, "Sink", "fixtures_sinks_01_0")
        sink.isWaterSource = function() return true end
        sink.getFluidAmount = function() return 0 end
        sink.transferFluidTo = function() end
        local bin = object(13, 10, 0, "Recycling container", "trashcontainers_01_16")
        local wetFloor = object(10, 10, 0, "floors_interior_tilesandwood_01_42",
            "floors_interior_tilesandwood_01_42")
        wetFloor.hasFluid = function() return true end
        wetFloor.getFluidAmount = function() return 0 end
        wetFloor.getWaterAmount = function() return 0 end
        local bodyWater = object(10, 10, 0, "Water", "water_01")
        local bodyWaterProperties = {
            has = function(_, key) return key == "water" end,
        }
        bodyWater.getSprite = function()
            return {
                getProperties = function() return bodyWaterProperties end,
            }
        end
        local depletedCooler = object(10, 10, 0, "Water Cooler", "water_cooler")
        depletedCooler.getFluidAmount = function() return 0 end
        local campfire = object(14, 10, 0, "Campfire", "campfire")
        campfire.isCampfire = function() return true end

        local objects = { chair, bed, sink, bin, wetFloor, bodyWater, depletedCooler }
        roomSquare = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getRoom = function() return room end,
            isInARoom = function() return true end,
            isFree = function() return true end,
            getObjects = function() return objects end,
            getCampfire = function() return campfire end,
        }
        room.getBuilding = function() return building end

        building = {
            getID = function() return "building-1" end,
            getDef = function()
                return { getIDString = function() return "building-1" end }
            end,
            getRooms = function() return { room } end,
            isToxic = function() return false end,
            isResidential = function() return true end,
        }

        local squares = {
            ["10:10:0"] = roomSquare,
        }
        local cell = {
            getBuildingList = function() return { building } end,
            getGridSquare = function(_, x, y, z)
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }
        local player = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return roomSquare end,
        }
        getCell = function() return cell end
        package.loaded["PsychopatzCore/World/PsychopatzSquareRules"] = SquareRules

        local Perception = T.load("ProjectHoomans", "client",
            "PNC/Perception/WorldObjectPerception/PNC_ClientWorldObjectPerception.lua")
        local Model = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_Model.lua")
        local DebugSettings = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_Settings.lua")
        T.falsy(DebugSettings.Defaults.enabled,
            "overlay activation is not persisted in shared nameplate settings")
        T.falsy(DebugSettings.Get("enabled", false),
            "perception settings reject the nameplate enabled key")

        local snapshot = Perception.BuildSnapshot({
            origin = player,
            cell = cell,
            nowMs = 100,
            cacheMs = 0,
        })
        T.equal(snapshot.status, "READY", "perception snapshot is ready")
        T.equal(snapshot.diagnostics.clientOnly, true,
            "perception snapshot declares client-only observation")
        T.equal(snapshot.diagnostics.serverRequests, 0,
            "perception snapshot does not send server search requests")

        local byName = {}
        for _, item in ipairs(snapshot.objects) do
            byName[item.facts.nativeName] = item
        end
        T.truthy(byName["Wooden chair"].facts.validSitting,
            "chair uses the seating classifier")
        T.contains(table.concat(byName["Wooden chair"].facts.usage, ","), "Sitting",
            "chair exposes sitting usage")
        T.truthy(byName["Wooden chair"].facts.validCampZone,
            "indoor object is associated with a valid room camp zone")
        T.falsy(byName["floors_interior_tilesandwood_01_42"],
            "ordinary floor is not a perception candidate")
        T.equal(byName.Water.facts.waterState, "ACTIVE",
            "water sprite is recognized as an active body-water source")
        T.equal(byName["Water Cooler"].facts.waterState, "DEPLETED",
            "named finite water sources preserve their depleted state")

        local unknownSnapshot = Perception.BuildSnapshot({
            origin = player,
            cell = cell,
            nowMs = 110,
            cacheMs = 0,
            includeUnknown = true,
        })
        local unknownFloor
        for _, item in ipairs(unknownSnapshot.objects) do
            if item.facts.nativeName == "floors_interior_tilesandwood_01_42" then
                unknownFloor = item
            end
        end
        T.truthy(unknownFloor,
            "explicit unknown-object mode can inspect ordinary floor entries")
        T.falsy(unknownFloor.facts.waterDetected,
            "ordinary floor fluid methods do not create a water source fact")

        local sittingOnly = {
            showObjectNames = true,
            showSemanticNames = false,
            showUsage = true,
            showSitting = true,
            showSleeping = false,
            showWater = false,
            showCampZones = false,
            showJobs = false,
        }
        T.truthy(Model.ObjectVisible(byName["Wooden chair"], sittingOnly),
            "sitting-only filters keep valid sitting objects")
        T.falsy(Model.ObjectVisible(byName["Recycling container"], sittingOnly),
            "sitting-only filters hide semantic-only objects")
        T.falsy(Model.ObjectVisible(byName.Bed, sittingOnly),
            "sitting-only filters hide sleeping objects")

        ISUIElement = {}
        package.preload["ISUI/ISUIElement"] = function() return ISUIElement end
        local DebugOverlay = T.load("ProjectHoomans", "client",
            "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_Overlay.lua")
        local sittingColor = DebugOverlay.ColorForObject(
            byName["Wooden chair"], sittingOnly)
        T.near(sittingColor.r, 0.24, 0.001,
            "valid sitting objects use the dedicated overlay color")
        T.near(sittingColor.g, 1.00, 0.001,
            "sitting overlay color is visibly green")
        local OverlayPrimitives = require "PsychopatzCore/Preview/PC_PreviewPrimitives"
        T.equal(OverlayPrimitives.ZoneLabel({
            kind = "room", label = "living room", roomType = "LIVING_ROOM",
        }), "living room", "room overlays expose their friendly zone label")
        T.equal(OverlayPrimitives.ZoneLabel({
            kind = "room", roomType = "BEDROOM",
        }), "bedroom", "room labels have a readable type fallback")
        T.equal(OverlayPrimitives.ZoneLabel({
            kind = "room", roomType = "UNCLASSIFIED",
        }), "room", "unclassified rooms use the generic zone label")

        -- A client may not expose the server-side SeatingManager. The debug surface
        -- must still show a useful, explicitly approximate perception result.
        SeatingManager = nil
        Perception.ClearSnapshotCache()
        local approximateSnapshot = Perception.BuildSnapshot({
            origin = player, cell = cell, nowMs = 150, cacheMs = 0,
        })
        local approximateChair
        for _, item in ipairs(approximateSnapshot.objects) do
            if item.facts.nativeName == "Wooden chair" then approximateChair = item end
        end
        T.truthy(approximateChair and approximateChair.facts.validSitting,
            "client metadata fallback still detects a sitting object")
        T.equal(approximateChair.facts.sittingValidation,
            "client_metadata_approximation",
            "client sitting fallback is visibly marked approximate")
        SeatingManager = {
            getInstance = function()
                return {
                    getTilePositionCount = function(_, value)
                        return tonumber(value and value.seatCount) or 0
                    end,
                }
            end,
        }

        local classifySleepSurface = SquareRules.ClassifySleepSurface
        SquareRules.ClassifySleepSurface = nil
        Perception.ClearSnapshotCache()
        local approximateSleepSnapshot = Perception.BuildSnapshot({
            origin = player, cell = cell, nowMs = 175, cacheMs = 0,
        })
        local approximateBed
        for _, item in ipairs(approximateSleepSnapshot.objects) do
            if item.facts.nativeName == "Bed" then approximateBed = item end
        end
        T.truthy(approximateBed and approximateBed.facts.validSleeping,
            "client metadata fallback still detects a sleeping object")
        T.equal(approximateBed.facts.sleepingValidation,
            "client_metadata_approximation",
            "client sleeping fallback is visibly marked approximate")
        SquareRules.ClassifySleepSurface = classifySleepSurface

        T.truthy(byName.Bed and byName.Bed.facts.validSleeping,
            "bed uses the sleep-surface classifier: "
                .. tostring(byName.Bed and byName.Bed.facts.sleepingSurface)
                .. " / " .. tostring(byName.Bed and byName.Bed.facts.nativeName))
        T.equal(byName.Sink.facts.waterState, "ACTIVE",
            "marked zero-amount source is shown as active")
        T.truthy(byName.Sink.facts.validDrinking,
            "active source exposes drinking capability")
        T.equal(byName["Recycling container"].facts.semanticName, "bin",
            "recycle bin exposes the NPC command name")
        T.truthy(byName["Recycling container"].targetID,
            "observed object has a primitive target identity")
        T.equal(snapshot.campPreview.status, "SAFE",
            "camp preview finds the nearby indoor room first")
        T.equal(snapshot.campPreview.source, "client_loaded_rooms",
            "camp preview preserves room-first policy")
        T.equal(snapshot.campPreview.roomType, "LIVING_ROOM",
            "camp preview keeps normalized room type")

        -- Some loaded-cell versions expose the room on the current square before the
        -- building index is populated. The player's current indoor room is still a
        -- valid first-choice camp site in that state.
        local originalBuildingList = cell.getBuildingList
        cell.getBuildingList = function() return {} end
        local clientCampHints = PNC.ConvoEngine.ClientCampSiteHints
        if clientCampHints and clientCampHints.ClearCache then
            clientCampHints.ClearCache()
        end
        Perception.ClearSnapshotCache()
        local directRoomSnapshot = Perception.BuildSnapshot({
            origin = player, cell = cell, nowMs = 125, cacheMs = 0,
        })
        T.equal(directRoomSnapshot.campPreview.status, "SAFE",
            "current room remains safe when building enumeration is incomplete")
        T.equal(directRoomSnapshot.campPreview.source, "client_loaded_rooms",
            "current-room fast path remains room-first")
        cell.getBuildingList = originalBuildingList

        local chairDetails = Model.DetailRows(byName["Wooden chair"], {
            showObjectNames = true, showSemanticNames = true, showUsage = true,
            showJobs = true,
        })
        local roomCampDetail
        for _, row in ipairs(chairDetails) do
            if row.label == "camp zone" then roomCampDetail = row.value end
        end
        T.contains(roomCampDetail or "", "VALID / room",
            "object details identify the room-based camp zone")

        local campfireZone
        for _, zone in ipairs(snapshot.zones) do
            if zone.kind == "campfire" then campfireZone = zone end
        end
        T.truthy(campfireZone, "snapshot exposes campfire zone")
        T.equal(campfireZone.radius, 16, "campfire zone uses the shared radius")

        local plant = object(10, 10, 0, "test plant", "plant_test")
        plant.plant = true
        objects[#objects + 1] = plant
        T.truthy(Perception.RegisterProvider("plant", {
            order = 70,
            label = "Plants",
            candidate = function(value)
                return value and value.plant == true
            end,
            describe = function(value)
                return value.plant and { plantDetected = true } or nil
            end,
        }), "future perception providers can register")
        Perception.ClearSnapshotCache()
        snapshot = Perception.BuildSnapshot({
            origin = player, cell = cell, nowMs = 200, cacheMs = 0,
        })
        local plantFacts
        for _, item in ipairs(snapshot.objects) do
            if item.facts.plantDetected then plantFacts = item.facts end
        end
        T.truthy(plantFacts,
            "a future provider can decorate the shared perception snapshot")

        local campfireSquare = {
            getX = function() return 4 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getRoom = function() return nil end,
            isInARoom = function() return false end,
            getObjects = function() return {} end,
            getCampfire = function() return campfire end,
        }
        local campfireCell = {
            getBuildingList = function() return {} end,
            getGridSquare = function(_, x, y, z)
                if x == 4 and y == 0 and z == 0 then return campfireSquare end
                return nil
            end,
        }
        local outsidePlayer = {
            getX = function() return 0.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return campfireSquare end,
        }
        getCell = function() return campfireCell end
        Perception.ClearSnapshotCache()
        local campfireSnapshot = Perception.BuildSnapshot({
            origin = outsidePlayer,
            cell = campfireCell,
            nowMs = 300,
            cacheMs = 0,
        })
        T.equal(campfireSnapshot.campPreview.status, "SAFE",
            "camp preview falls back to a nearby campfire")
        T.equal(campfireSnapshot.campPreview.source, "client_loaded_campfire",
            "camp preview reports campfire fallback source")

        -- GlobalObject campfires must remain discoverable even when ordinary objects
        -- exhaust the bounded observation budget on the player's square.
        local denseObjects = {}
        for index = 1, 520 do
            denseObjects[index] = object(0, 0, 0, "clutter " .. tostring(index),
                "clutter_test")
        end
        local lateChair = object(0, 0, 0, "Late wooden chair",
            "furniture_seating_01_0")
        lateChair.seatCount = 1
        denseObjects[#denseObjects + 1] = lateChair
        local denseCampfire = object(0, 0, 0, "Dense campfire", "campfire")
        denseCampfire.isCampfire = function() return true end
        local denseSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getRoom = function() return nil end,
            isInARoom = function() return false end,
            getObjects = function() return denseObjects end,
            getCampfire = function() return denseCampfire end,
        }
        local denseCell = {
            getBuildingList = function() return {} end,
            getGridSquare = function(_, x, y, z)
                if x == 0 and y == 0 and z == 0 then return denseSquare end
                return nil
            end,
        }
        local densePlayer = {
            getX = function() return 0.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return denseSquare end,
        }
        getCell = function() return denseCell end
        Perception.ClearSnapshotCache()
        local denseSnapshot = Perception.BuildSnapshot({
            origin = densePlayer, cell = denseCell, nowMs = 325, cacheMs = 0,
        })
        T.equal(denseSnapshot.campPreview.status, "SAFE",
            "campfire remains visible after ordinary-object truncation")
        T.equal(denseSnapshot.campPreview.source, "client_loaded_campfire",
            "dense scan preserves the campfire fallback source")
        local denseCampfireFacts
        for _, item in ipairs(denseSnapshot.objects) do
            if item.facts.isCampfire then denseCampfireFacts = item.facts end
        end
        T.truthy(denseCampfireFacts,
            "detailed perception retains the prioritized campfire observation")
        local lateChairFacts
        for _, item in ipairs(denseSnapshot.objects) do
            if item.facts.nativeName == "Late wooden chair" then
                lateChairFacts = item.facts
            end
        end
        T.truthy(lateChairFacts and lateChairFacts.validSitting,
            "recognized objects survive irrelevant floor/clutter entries")
        T.falsy(denseSnapshot.diagnostics.scan.truncated,
            "irrelevant objects do not consume the ordinary-object cap")
        T.truthy((denseSnapshot.diagnostics.scan.inspectedObjectCount or 0) >= 521,
            "scan diagnostics distinguish inspected entries from candidates")

        -- The bounded budget still applies when the loaded square really contains
        -- more recognized candidates; this keeps the debug scan finite.
        local cappedObjects = {}
        for index = 1, 520 do
            cappedObjects[index] = object(0, 0, 0,
                "table clutter " .. tostring(index), "table_test")
        end
        local cappedCampfire = object(0, 0, 0, "Capped campfire", "campfire")
        cappedCampfire.isCampfire = function() return true end
        local cappedSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getRoom = function() return nil end,
            isInARoom = function() return false end,
            getObjects = function() return cappedObjects end,
            getCampfire = function() return cappedCampfire end,
        }
        local cappedCell = {
            getBuildingList = function() return {} end,
            getGridSquare = function(_, x, y, z)
                if x == 0 and y == 0 and z == 0 then return cappedSquare end
                return nil
            end,
        }
        getCell = function() return cappedCell end
        Perception.ClearSnapshotCache()
        local cappedSnapshot = Perception.BuildSnapshot({
            origin = densePlayer, cell = cappedCell, nowMs = 337, cacheMs = 0,
        })
        T.truthy(cappedSnapshot.diagnostics.scan.truncated,
            "recognized candidates still report a bounded scan cap")
        T.equal(cappedSnapshot.diagnostics.scan.objectCount, 512,
            "candidate cap counts recognized objects rather than floor entries")
        local cappedCampfireFacts
        for _, item in ipairs(cappedSnapshot.objects) do
            if item.facts.isCampfire then cappedCampfireFacts = item.facts end
        end
        T.truthy(cappedCampfireFacts,
            "prioritized campfire remains visible beside capped candidates")

        local emptyCell = {
            getBuildingList = function() return {} end,
            getGridSquare = function() return nil end,
        }
        local emptyPlayer = {
            getX = function() return 40.5 end,
            getY = function() return 40.5 end,
            getZ = function() return 0 end,
        }
        getCell = function() return emptyCell end
        Perception.ClearSnapshotCache()
        local unsafeSnapshot = Perception.BuildSnapshot({
            origin = emptyPlayer,
            cell = emptyCell,
            nowMs = 350,
            cacheMs = 0,
        })
        T.equal(unsafeSnapshot.campPreview.status, "UNSAFE",
            "camp preview is unsafe when no room or campfire is visible")
        T.truthy(unsafeSnapshot.campPreview.reason,
            "unsafe camp preview retains its rejection reason")

        local rows = Model.ObjectRows(snapshot, {
            showObjectNames = true,
            showSemanticNames = true,
            showUsage = true,
            showJobs = true,
        })
        T.truthy(#rows > 0, "presentation model builds object rows")
        T.falsy(Model.ObjectVisible({ facts = {
            indoor = true, usage = { "Indoor room: kitchen" },
        } }, {
            showObjectNames = true, showSemanticNames = true, showUsage = true,
        }), "room membership alone does not create an object marker")
        T.truthy(Model.ObjectVisible(byName["Recycling container"], {
            showObjectNames = true, showSemanticNames = true,
        }), "semantic command objects remain inspectable")
        T.contains(Model.ObjectLabel({ facts = {
            nativeName = "Campfire", semanticName = "campfire",
            usage = { "Campfire" }, jobs = { "camp" },
        } }, { showJobs = true }), "[campfire]",
            "presentation model includes NPC command name")

        -- The world highlight API is a per-frame native queue. Verify the overlay
        -- keeps its render plan stable between frames and enforces the visual budget
        -- without changing the underlying snapshot contents.
        local previousPlayer = getSpecificPlayer
        local previousScreenLeft = getPlayerScreenLeft
        local previousScreenTop = getPlayerScreenTop
        local previousScreenWidth = getPlayerScreenWidth
        local previousScreenHeight = getPlayerScreenHeight
        local previousIsoX = isoToScreenX
        local previousIsoY = isoToScreenY
        local previousMouseX = getMouseX
        local previousMouseY = getMouseY
        local previousCameraX = getCameraOffX
        local previousCameraY = getCameraOffY
        local previousHighlights = addAreaHighlightForPlayer
        local previousEvents = Events
        local highlightCalls = 0
        local renderPlayer = {
            getPlayerNum = function() return 0 end,
            getX = function() return 0.5 end,
            getY = function() return 0.5 end,
            getZ = function() return 0 end,
        }
        getSpecificPlayer = function() return renderPlayer end
        getPlayerScreenLeft = function() return 0 end
        getPlayerScreenTop = function() return 0 end
        getPlayerScreenWidth = function() return 1920 end
        getPlayerScreenHeight = function() return 1080 end
        isoToScreenX = function(_, x, y) return 960 + (x - y) * 20 end
        isoToScreenY = function(_, x, y) return 540 + (x + y) * 10 end
        getMouseX = function() return 99999 end
        getMouseY = function() return 99999 end
        getCameraOffX = function() return 0 end
        getCameraOffY = function() return 0 end
        addAreaHighlightForPlayer = function() highlightCalls = highlightCalls + 1 end
        Events = {
            OnPreUIDraw = {
                Add = function() end,
                Remove = function() end,
            },
        }
        ISUIElement.new = function(_, x, y, width, height)
            local drawer = { x = x, y = y, width = width, height = height }
            function drawer:initialise() end
            function drawer:setCapture() end
            function drawer:setX(value) self.x = value end
            function drawer:setY(value) self.y = value end
            function drawer:setWidth(value) self.width = value end
            function drawer:setHeight(value) self.height = value end
            return drawer
        end
        DebugSettings.Set("showSitting", true, false)
        DebugSettings.Set("showSleeping", false, false)
        DebugSettings.Set("showWater", false, false)
        DebugSettings.Set("showCampZones", false, false)
        DebugSettings.Set("showSemanticNames", false, false)
        DebugSettings.Set("showJobs", false, false)
        DebugSettings.Set("showUnknownObjects", false, false)
        DebugSettings.Set("showObjectNames", true, false)
        DebugSettings.Set("showUsage", true, false)
        DebugSettings.Set("showTooltip", true, false)
        local renderObjects = {}
        for index = 1, 70 do
            renderObjects[index] = {
                x = (index - 1) % 8,
                y = math.floor((index - 1) / 8),
                z = 0,
                facts = { validSitting = true },
            }
        end
        DebugOverlay.SetSnapshot({
            status = "READY", objects = renderObjects, zones = {},
        })
        DebugOverlay.SetEnabled(true)
        DebugOverlay.Render()
        local firstFrameCalls = highlightCalls
        local firstPlan = DebugOverlay.renderPlan
        DebugOverlay.Render()
        T.equal(firstFrameCalls, DebugOverlay.MAX_RENDER_OBJECTS,
            "overlay enforces the native object highlight budget")
        T.equal(highlightCalls, firstFrameCalls * 2,
            "overlay submits only the bounded plan on each native frame")
        T.equal(DebugOverlay.renderPlan, firstPlan,
            "overlay reuses its render plan between unchanged frames")

        -- Presentation-only settings must not make the enabled overlay pay the
        -- world-render cost.  This is the state reached when the hub is open but the
        -- user has unchecked every visualization layer.
        DebugSettings.Set("showSitting", false, false)
        DebugOverlay.Render()
        T.equal(highlightCalls, firstFrameCalls * 2,
            "overlay submits no native highlights when every world layer is hidden")

        DebugOverlay.SetEnabled(false)
        T.falsy(DebugOverlay.snapshot,
            "explicitly disabling the overlay releases its retained snapshot")
        getSpecificPlayer = previousPlayer
        getPlayerScreenLeft = previousScreenLeft
        getPlayerScreenTop = previousScreenTop
        getPlayerScreenWidth = previousScreenWidth
        getPlayerScreenHeight = previousScreenHeight
        isoToScreenX = previousIsoX
        isoToScreenY = previousIsoY
        getMouseX = previousMouseX
        getMouseY = previousMouseY
        getCameraOffX = previousCameraX
        getCameraOffY = previousCameraY
        addAreaHighlightForPlayer = previousHighlights
        Events = previousEvents
    end)

    T.test("profiler_bridge_lazy_activation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local sampleCallback
        Events = { EveryOneSecond = { Add = function(callback) sampleCallback = callback end,
            Remove = function(callback) if sampleCallback == callback then sampleCallback = nil end end } }
        getTimeInMillis = function() return 2000 end
        package.preload["PsychopatzCore/Profiler/PsychopatzProfilerClient"] = function()
            return { Start = function() return true end, Stop = function() return true end }
        end

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "OFF"
        Bootstrap.captureConfig = Bootstrap.BuildConfig({ mode = "OFF", capture = "performance" })
        PsychopatzCore.BridgeBootstrap = { IsEnabled = function() return true end }
        local original = function() return "original" end
        PNC = { SpatialIndex = { Rebuild = original }, Registry = { Data = {}, LiveByID = {} },
            WorldCensus = { OrdinaryZombies = {}, ManagedBodies = {} }, Scheduler = { Buckets = {} } }

        require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.equal(PNC.SpatialIndex.Rebuild, original, "lazy controller changed OFF hot path")
        T.equal(PsychopatzCore.Profiler, nil, "lazy controller loaded profiler backend")
        T.truthy(Bootstrap.captureControllers.ProjectHoomans, "bridge controller was not registered")

        local result = Bootstrap.ApplyCaptureConfig({ mode = "DETAILED", capture = { "performance" } })
        T.equal(result.applied, true, "bridge could not activate Project Hoomans profiler")
        T.truthy(PNC.SpatialIndex.Rebuild ~= original, "live activation did not install wrapper")
        PsychopatzCore.Profiler.Stop()
        T.equal(PNC.SpatialIndex.Rebuild, original, "live activation wrapper did not restore")
    end)

    T.test("profiler_capture_gates", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "DETAILED"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        Profiler.Start("DETAILED", { nowMs = function() return 0 end }, {
            snapshotEnabled = false,
            capture = { performance = false, moddata = false, npc = false },
        })

        local original = function() return "unchanged" end
        PNC = {
            SpatialIndex = { Rebuild = original },
            Registry = { Data = {} },
        }
        package.loaded["PNC/Integrations/PNC_PsychopatzProfiler"] = nil
        require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.equal(PNC.SpatialIndex.Rebuild, original, "disabled performance changed hot function")
        T.equal(#Profiler.GetMetrics(), 0, "disabled performance allocated metrics")
        T.equal(package.loaded["PNC/Integrations/PNC_PsychopatzModDataProfiler"], nil,
            "disabled ModData loaded analyzer")
        T.equal(package.loaded["PNC/Integrations/PNC_PsychopatzNPCProfiler"], nil,
            "disabled NPC capture loaded analyzer")
        Profiler.Stop()
    end)

    T.test("profiler_integration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "BASIC"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local now = 0
        local callback
        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
            addSampleCallback = function(value) callback = value end,
            removeSampleCallback = function(value) if callback == value then callback = nil end end,
        })

        local originalSpatial = function() return "spatial" end
        local originalBuildPayload = function() return "payload" end
        PNC = {
            SpatialIndex = { Rebuild = originalSpatial },
            WorldCensus = { Refresh = function() end, OrdinaryZombies = { 1, 2 }, ManagedBodies = { 1 } },
            Perception = { GetZombieFrame = function() end },
            BehaviorSystem = { Tick = function() end },
            PathService = { Pump = function() end },
            Scheduler = { PopDue = function() end, PumpJobs = function() end, Buckets = { one = {} } },
            Registry = { Data = { a = {}, b = {} }, LiveByID = { a = {} } },
            ZombieAggro = { ActiveSet = { order = { 1, 2 }, holes = 1 } },
            Network = {
                Internal = { BuildRecordPayload = originalBuildPayload },
                InstallServerProfilerWrappers = function(wrap)
                    wrap(PNC.Network.Internal, "BuildRecordPayload", "Network.BroadcastRecord.BuildPayload")
                end,
            },
        }

        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        if PNC.SpatialIndex.Rebuild == originalSpatial then error("active integration did not wrap coarse") end
        T.equal(PNC.SpatialIndex.Rebuild(), "spatial", "wrapper changed return")
        Integration.InstallServer()
        -- Default BASIC mode installs coarse wrappers only; deep Network.Internal wrappers remain off.
        T.equal(PNC.Network.Internal.BuildRecordPayload, originalBuildPayload,
            "default BASIC coarse mode must not wrap deep server internals")
        local counts = Integration.GetInstalledWrapperCounts()
        T.truthy(counts.coarse >= 1, "coarse wrapper count missing")
        T.equal(counts.deep, 0, "default coarse mode installed deep wrappers")
        now = 1000
        Profiler.Sample(1000)
        local gauges = Profiler.GetMetrics("gauge", "ProjectHoomans")
        if #gauges < 6 then error("Project Hoomans samplers were not registered") end
        Profiler.Stop()
        T.equal(PNC.SpatialIndex.Rebuild, originalSpatial, "stop did not restore original hot function")
        T.equal(PNC.Network.Internal.BuildRecordPayload, originalBuildPayload, "network phase did not stay restored")
        T.equal(callback, nil, "profiler callback survived stop")

        -- Explicit time-bounded deep capture wraps both coarse and deep functions and expires cleanly.
        now = 2000
        Profiler.Start("DETAILED", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
            addSampleCallback = function(value) callback = value end,
            removeSampleCallback = function(value) if callback == value then callback = nil end end,
        }, {
            snapshotEnabled = false,
            performanceDepth = "deep",
            deepDurationMs = 15000,
            capture = { performance = true },
        })
        Integration.ApplyCaptureConfig({ mode = "DETAILED" })
        Integration.InstallServer()
        T.truthy(PNC.SpatialIndex.Rebuild ~= originalSpatial, "deep capture missing coarse wrapper")
        T.truthy(PNC.Network.Internal.BuildRecordPayload ~= originalBuildPayload,
            "explicit deep capture did not wrap server network phase")
        T.equal(PNC.Network.Internal.BuildRecordPayload(), "payload", "network phase wrapper changed return")
        now = 17000
        Profiler.Sample(1000)
        T.equal(Profiler.GetPerformanceDepth(), "coarse", "deep capture did not expire back to coarse")
        T.equal(PNC.Network.Internal.BuildRecordPayload, originalBuildPayload,
            "deep expiry did not restore deep network wrapper")
        T.truthy(PNC.SpatialIndex.Rebuild ~= originalSpatial,
            "deep expiry unexpectedly removed coarse wrapper")
        Profiler.Stop()
        T.equal(PNC.SpatialIndex.Rebuild, originalSpatial, "stop did not restore coarse wrapper after expiry")
        T.equal(callback, nil, "profiler callback survived stop after deep expiry")

        Bootstrap.mode = "OFF"
        package.loaded["PNC/Integrations/PNC_PsychopatzProfiler"] = nil
        local offOriginal = function() return "off" end
        PNC = { SpatialIndex = { Rebuild = offOriginal } }
        require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.equal(PNC.SpatialIndex.Rebuild, offOriginal, "OFF integration changed the hot path")
        T.equal(Profiler.GetState(), nil, "OFF integration created profiler state")

        -- A live bridge can still load the Hoomans integration while PsychopatzCore is
        -- OFF. The server installer must treat the missing profiler object as a
        -- disabled feature instead of crashing during composition.
        PNC = { ProfilerIntegration = { Internal = {} } }
        PNC.ProfilerIntegration._loadingProviders = true
        package.loaded["PNC/Integrations/PNC_PsychopatzProfiler/PNC_PsychopatzProfiler_Server"] = nil
        local disabledServerIntegration = require
            "PNC/Integrations/PNC_PsychopatzProfiler/PNC_PsychopatzProfiler_Server"
        PNC.ProfilerIntegration._loadingProviders = nil
        T.falsy(disabledServerIntegration.InstallServer(),
            "missing profiler state was not treated as disabled")
        T.equal(disabledServerIntegration.WrapServerTick(offOriginal), offOriginal,
            "missing profiler state changed the server tick")
    end)

    T.test("profiler_live_reconfigure", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })

        local sampleCallback
        Events = { EveryOneSecond = {
            Add = function(callback) sampleCallback = callback end,
            Remove = function(callback) if sampleCallback == callback then sampleCallback = nil end end,
        } }
        getTimeInMillis = function() return 1000 end
        package.preload["PsychopatzCore/Profiler/PsychopatzProfilerClient"] = function()
            return { Start = function() return true end, Stop = function() return true end }
        end

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "DETAILED"
        Bootstrap.captureConfig = Bootstrap.BuildConfig({ mode = "DETAILED", capture = "performance" })
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        Profiler.Start("DETAILED", { nowMs = getTimeInMillis }, {
            snapshotEnabled = false, capture = { performance = true },
        })

        local original = function() return "original" end
        PNC = { SpatialIndex = { Rebuild = original }, Registry = { Data = {}, LiveByID = {} },
            WorldCensus = { OrdinaryZombies = {}, ManagedBodies = {} }, Scheduler = { Buckets = {} } }
        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.truthy(PNC.SpatialIndex.Rebuild ~= original, "performance was not initially wrapped")

        local result = Bootstrap.ApplyCaptureConfig({ mode = "DETAILED", capture = { "moddata" } })
        T.equal(result.applied, true, "ModData live configuration")
        T.equal(result.restart_required, false, "live controller requested restart")
        T.equal(PNC.SpatialIndex.Rebuild, original, "disabled performance wrapper survived")
        T.equal(Profiler.IsSectionEnabled("moddata"), true, "ModData capture not enabled")
        T.truthy(Profiler.GetState().snapshotProviders["ProjectHoomans.modData"], "ModData provider missing")

        result = Bootstrap.ApplyCaptureConfig({ mode = "DETAILED", capture = { "performance" } })
        T.equal(result.applied, true, "performance live configuration")
        T.truthy(PNC.SpatialIndex.Rebuild ~= original, "performance wrapper not restored live")
        Profiler.Stop()
        T.equal(PNC.SpatialIndex.Rebuild, original, "live wrapper did not restore")
    end)

    T.test("profiler_off_and_expiry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local tickHandlers = {}
        local sampleCallback = nil

        getTimeInMillis = function() return now end
        isServer = function() return true end
        isClient = function() return false end
        Events = {
            OnTick = {
                Add = function(fn)
                    for i = 1, #tickHandlers do
                        if tickHandlers[i] == fn then return end
                    end
                    tickHandlers[#tickHandlers + 1] = fn
                end,
                Remove = function(fn)
                    for i = #tickHandlers, 1, -1 do
                        if tickHandlers[i] == fn then table.remove(tickHandlers, i) end
                    end
                end,
            },
            EveryOneSecond = {
                Add = function(fn) sampleCallback = fn end,
                Remove = function(fn) if sampleCallback == fn then sampleCallback = nil end end,
            },
        }
        package.preload["PsychopatzCore/Profiler/PsychopatzProfilerClient"] = function()
            return { Start = function() return true end, Stop = function() return true end,
                SetCaptureActive = function() end, ClearServerSnapshot = function() end }
        end

        local function makeCallback(label)
            return function() return label end
        end

        local origSpatialRebuild = makeCallback("spatial_rebuild")
        local origCensusRefresh = makeCallback("census_refresh")
        local origBroadcast = makeCallback("broadcast")
        local origBuildSnapshot = makeCallback("full_snapshot")
        local origCombatDelta = makeCallback("combat_delta")
        local origPresenceDelta = makeCallback("presence_delta")
        local origFlushDeltas = makeCallback("flush_deltas")
        local origCommit = makeCallback("commit")
        local origFlushDirty = makeCallback("flush_dirty")
        local origMaterialize = makeCallback("materialize")
        local origBehaviorTick = makeCallback("behavior_tick")
        local origPathPump = makeCallback("path_pump")
        local origProcessRecord = makeCallback("process_record")
        local origServerTick = makeCallback("server_tick")
        local origExistingJob = makeCallback("existing_job")
        local origNewJob = makeCallback("new_job")

        local function createWorld()
            tickHandlers = { origServerTick }
            local registerJob = function(name, interval, cb)
                PNC.Scheduler.Jobs[name] = { interval = interval, callback = cb }
                return true, PNC.Scheduler.Jobs[name]
            end
            PNC = {
                Core = { Now = function() return now end },
                Server = {
                    OnTick = origServerTick,
                    Internal = { ProcessRecord = origProcessRecord },
                    InstallProfilerWrappers = function(wrap)
                        wrap(PNC.Server.Internal, "ProcessRecord", "Server.Update.NPC.ProcessRecord")
                    end,
                },
                Registry = { Data = {}, LiveByID = {}, DirtyByID = {}, FlushDirty = origFlushDirty },
                PersistenceCoordinator = { Commit = origCommit },
                Presence = { Materialize = origMaterialize },
                WorldCensus = { Refresh = origCensusRefresh, OrdinaryZombies = {}, ManagedBodies = {} },
                SpatialIndex = { Rebuild = origSpatialRebuild },
                BehaviorSystem = { Tick = origBehaviorTick },
                PathService = { Pump = origPathPump },
                Scheduler = {
                    Buckets = {},
                    Jobs = { Existing = { interval = 1000, callback = origExistingJob } },
                    RegisterJob = registerJob,
                },
                Network = {
                    BroadcastRecord = origBroadcast,
                    BuildSnapshot = origBuildSnapshot,
                    BuildCombatDamageDelta = origCombatDelta,
                    BuildPresenceDelta = origPresenceDelta,
                    FlushRosterDeltas = origFlushDeltas,
                },
            }
            return registerJob
        end

        -- 1. Strict OFF without bridge installs zero wrappers and does not load backend.
        local origRegisterJob = createWorld()
        PsychopatzCore = nil
        PSYCHOPATZ_PROFILER_MODE = nil
        getFileReader = function() return nil end
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.Initialize()
        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.equal(PsychopatzCore.Profiler, nil, "OFF without bridge must not load Profiler backend")
        T.equal(PNC.SpatialIndex.Rebuild, origSpatialRebuild, "OFF touched SpatialIndex.Rebuild")
        T.equal(PNC.BehaviorSystem.Tick, origBehaviorTick, "OFF touched BehaviorSystem.Tick")
        T.equal(PNC.Server.OnTick, origServerTick, "OFF touched Server.OnTick")

        -- 2. Strict OFF with bridge enabled registers controller only and installs zero wrappers.
        package.loaded["PNC/Integrations/PNC_PsychopatzProfiler"] = nil
        package.loaded["PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"] = nil
        package.loaded["PsychopatzCore/Profiler/PsychopatzProfilerFeatureRegistry"] = nil
        PsychopatzCore = { BridgeBootstrap = { IsEnabled = function() return true end } }
        origRegisterJob = createWorld()
        Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.Initialize()
        Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        T.equal(PsychopatzCore.Profiler, nil, "OFF with bridge must not load Profiler backend")
        T.equal(Integration.GetInstalledWrapperCounts().total, 0, "OFF with bridge installed wrappers")
        T.equal(PNC.SpatialIndex.Rebuild, origSpatialRebuild, "OFF bridge touched SpatialIndex")
        T.equal(PNC.BehaviorSystem.Tick, origBehaviorTick, "OFF bridge touched BehaviorSystem")
        T.equal(PNC.Server.OnTick, origServerTick, "OFF bridge touched Server.OnTick")

        -- 3. Live switch to COARSE wraps only coarse boundaries and leaves deep untouched.
        local res = Bootstrap.ApplyCaptureConfig({ mode = "BASIC", capture = { "performance" } })
        T.equal(res.applied, true, "coarse live apply")
        T.equal(res.performance_depth, "coarse", "coarse performance depth")
        local counts = Integration.GetInstalledWrapperCounts()
        T.truthy(counts.coarse > 0 and counts.coarse <= 15, "expected bounded coarse wrappers")
        T.equal(counts.deep, 0, "coarse mode installed deep wrappers")
        T.truthy(PNC.SpatialIndex.Rebuild ~= origSpatialRebuild, "coarse did not wrap SpatialIndex")
        T.truthy(PNC.WorldCensus.Refresh ~= origCensusRefresh, "coarse did not wrap WorldCensus")
        T.truthy(PNC.PersistenceCoordinator.Commit ~= origCommit, "coarse did not wrap Commit")
        T.truthy(PNC.Registry.FlushDirty ~= origFlushDirty, "coarse did not wrap FlushDirty")
        T.truthy(PNC.Presence.Materialize ~= origMaterialize, "coarse did not wrap Materialize")
        T.truthy(PNC.Server.OnTick ~= origServerTick, "coarse did not wrap Server.OnTick")
        T.equal(tickHandlers[1], PNC.Server.OnTick, "OnTick event not updated to coarse wrapper")
        T.equal(#tickHandlers, 1, "coarse duplicated OnTick listener")
        T.equal(PNC.BehaviorSystem.Tick, origBehaviorTick, "coarse wrapped deep BehaviorSystem.Tick")
        T.equal(PNC.PathService.Pump, origPathPump, "coarse wrapped deep PathService.Pump")
        T.equal(PNC.Server.Internal.ProcessRecord, origProcessRecord, "coarse wrapped deep ProcessRecord")
        T.equal(PNC.Scheduler.RegisterJob, origRegisterJob, "coarse wrapped deep Scheduler.RegisterJob")

        -- 4. Live switch to explicit time-bounded DEEP installs deep + job hooks, then expires cleanly.
        now = 5000
        res = Bootstrap.ApplyCaptureConfig({
            mode = "DETAILED",
            capture = { "performance" },
            performance_depth = "deep",
            deep_duration_ms = 5000,
        })
        T.equal(res.applied, true, "deep live apply")
        T.equal(res.performance_depth, "deep", "deep performance depth")
        T.equal(res.deep_expires_at_ms, 10000, "deep expiry timestamp")
        counts = Integration.GetInstalledWrapperCounts()
        T.truthy(counts.coarse > 0 and counts.deep > 0, "deep mode missing coarse or deep wrappers")
        T.truthy(PNC.BehaviorSystem.Tick ~= origBehaviorTick, "deep missing BehaviorSystem")
        T.truthy(PNC.PathService.Pump ~= origPathPump, "deep missing PathService")
        T.truthy(PNC.Server.Internal.ProcessRecord ~= origProcessRecord, "deep missing ProcessRecord")
        T.truthy(PNC.Scheduler.Jobs.Existing.callback ~= origExistingJob, "deep missing existing job wrapper")
        T.truthy(PNC.Scheduler.RegisterJob ~= origRegisterJob, "deep missing RegisterJob hook")
        PNC.Scheduler.RegisterJob("Dynamic", 500, origNewJob)
        T.truthy(PNC.Scheduler.Jobs.Dynamic.callback ~= origNewJob, "deep RegisterJob did not wrap new job")

        -- Advance clock past expiry and run Sample.
        now = 10000
        PsychopatzCore.Profiler.Sample(1000)
        T.equal(PsychopatzCore.Profiler.GetPerformanceDepth(), "coarse", "expiry downgraded profiler depth")
        T.equal(Bootstrap.GetPerformanceDepth(), "coarse", "expiry updated bootstrap depth")
        counts = Integration.GetInstalledWrapperCounts()
        T.equal(counts.deep, 0, "deep wrappers remained after expiry")
        T.truthy(counts.coarse > 0, "coarse wrappers lost after deep expiry")
        T.equal(PNC.BehaviorSystem.Tick, origBehaviorTick, "BehaviorSystem not restored on expiry")
        T.equal(PNC.PathService.Pump, origPathPump, "PathService not restored on expiry")
        T.equal(PNC.Server.Internal.ProcessRecord, origProcessRecord, "ProcessRecord not restored on expiry")
        T.equal(PNC.Scheduler.Jobs.Existing.callback, origExistingJob, "existing job not restored on expiry")
        T.equal(PNC.Scheduler.Jobs.Dynamic.callback, origNewJob, "dynamic job not restored on expiry")
        T.equal(PNC.Scheduler.RegisterJob, origRegisterJob, "RegisterJob hook not restored on expiry")
        T.truthy(PNC.SpatialIndex.Rebuild ~= origSpatialRebuild, "coarse SpatialIndex lost on expiry")
        T.truthy(PNC.Server.OnTick ~= origServerTick, "coarse Server.OnTick lost on expiry")

        -- 5. Disable transitions back to OFF and restores every remaining coarse wrapper and OnTick.
        Bootstrap.Disable()
        counts = Integration.GetInstalledWrapperCounts()
        T.equal(counts.total, 0, "Disable left wrappers installed")
        T.equal(PNC.SpatialIndex.Rebuild, origSpatialRebuild, "SpatialIndex not restored on Disable")
        T.equal(PNC.WorldCensus.Refresh, origCensusRefresh, "WorldCensus not restored on Disable")
        T.equal(PNC.Network.BroadcastRecord, origBroadcast, "BroadcastRecord not restored on Disable")
        T.equal(PNC.Network.BuildSnapshot, origBuildSnapshot, "BuildSnapshot not restored on Disable")
        T.equal(PNC.Network.BuildCombatDamageDelta, origCombatDelta, "CombatDelta not restored on Disable")
        T.equal(PNC.Network.BuildPresenceDelta, origPresenceDelta, "PresenceDelta not restored on Disable")
        T.equal(PNC.Network.FlushRosterDeltas, origFlushDeltas, "FlushRosterDeltas not restored on Disable")
        T.equal(PNC.PersistenceCoordinator.Commit, origCommit, "Commit not restored on Disable")
        T.equal(PNC.Registry.FlushDirty, origFlushDirty, "FlushDirty not restored on Disable")
        T.equal(PNC.Presence.Materialize, origMaterialize, "Materialize not restored on Disable")
        T.equal(PNC.Server.OnTick, origServerTick, "Server.OnTick not restored on Disable")
        T.equal(#tickHandlers, 1, "Disable left duplicate OnTick listener")
        T.equal(tickHandlers[1], origServerTick, "Events.OnTick not restored to original Server.OnTick")
        T.equal(sampleCallback, nil, "EveryOneSecond sample callback survived Disable")
    end)

    T.test("profiler_water_markers", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.mode = "BASIC"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local now = 0

        local function callback(name)
            return function() return name end
        end

        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        })

        PNC = {
            Core = { Now = function() return now end },
            Server = { Internal = { ProcessRecord = callback("process") } },
            Registry = { Data = {}, LiveByID = {}, DirtyByID = {} },
            WorldCensus = { OrdinaryZombies = {}, ManagedBodies = {} },
            Scheduler = { PopDue = callback("pop"), PumpJobs = callback("jobs"),
                Schedule = callback("schedule"), Buckets = {} },
            SpatialIndex = { Rebuild = callback("rebuild"),
                UpdateNPC = callback("update") },
            Perception = { GetZombieFrame = callback("frame") },
            BehaviorSystem = { Tick = callback("behavior") },
            PathService = { Pump = callback("path") },
            Network = {
                BroadcastRecord = callback("broadcast"),
                BuildSnapshot = callback("snapshot"),
                BuildPresenceDelta = callback("presence"),
                FlushRosterDeltas = callback("flush"),
                Internal = {
                    QueueBroadcastRoster = callback("queue"),
                    CollectRecordRecipients = callback("recipients"),
                    BuildRecordPayload = callback("payload"),
                    SendRecordPayload = callback("send"),
                },
            },
            NeedFacilityTriggers = {
                GetCandidates = callback("candidates"),
                Assign = callback("assign"),
                Start = callback("start"),
            },
            NeedFacilityEffects = { Tick = callback("effect") },
            NearbyWaterService = {
                ResolveHydrationPlan = callback("plan"),
                FindSource = callback("source"),
                BuildApproach = callback("approach"),
                Consume = callback("drink"),
            },
            WaterContainerService = {
                CanRefill = callback("admission"),
                Refill = callback("refill"),
            },
            FacilityJobsBehaviorInternal = {
                Tick = callback("facility_tick"),
                OnSceneTick = callback("scene_tick"),
            },
        }

        local targets = {
            { PNC.NeedFacilityTriggers, "GetCandidates",
                "ProjectHoomans.Server.Update.NPC.Needs.Candidates" },
            { PNC.NeedFacilityTriggers, "Assign",
                "ProjectHoomans.Server.Update.NPC.Needs.Assignment" },
            { PNC.NeedFacilityTriggers, "Start",
                "ProjectHoomans.Server.Update.NPC.Needs.Start" },
            { PNC.NeedFacilityEffects, "Tick",
                "ProjectHoomans.Server.Update.NPC.Needs.EffectTick" },
            { PNC.NearbyWaterService, "ResolveHydrationPlan",
                "ProjectHoomans.Server.Update.NPC.Water.Plan" },
            { PNC.NearbyWaterService, "FindSource",
                "ProjectHoomans.Server.Update.NPC.Water.SourceSearch" },
            { PNC.NearbyWaterService, "BuildApproach",
                "ProjectHoomans.Server.Update.NPC.Water.Approach" },
            { PNC.NearbyWaterService, "Consume",
                "ProjectHoomans.Server.Update.NPC.Water.DrinkCommit" },
            { PNC.WaterContainerService, "CanRefill",
                "ProjectHoomans.Server.Update.NPC.Water.RefillAdmission" },
            { PNC.WaterContainerService, "Refill",
                "ProjectHoomans.Server.Update.NPC.Water.RefillTransaction" },
            { PNC.FacilityJobsBehaviorInternal, "Tick",
                "ProjectHoomans.Server.Update.NPC.FacilityActivity.Tick" },
            { PNC.FacilityJobsBehaviorInternal, "OnSceneTick",
                "ProjectHoomans.Server.Update.NPC.FacilityActivity.SceneTick" },
        }

        local originals = {}
        for index = 1, #targets do
            local owner = targets[index][1]
            local key = targets[index][2]
            originals[index] = {
                callback = owner[key],
                returnValue = owner[key](),
            }
        end

        local Integration = require "PNC/Integrations/PNC_PsychopatzProfiler"
        Integration.InstallServer()

        for index = 1, #targets do
            T.equal(targets[index][1][targets[index][2]], originals[index].callback,
                targets[index][3] .. " must remain unwrapped in default coarse mode")
        end
        Profiler.Stop()

        now = 0
        Profiler.Start("BASIC", {
            nowMs = function() return now end,
            sourceType = function() return "test" end,
        }, {
            performanceDepth = "deep",
            deepDurationMs = 20000,
            capture = { performance = true },
        })
        Integration.ApplyCaptureConfig({ mode = "BASIC" })
        Integration.InstallServer()

        for index = 1, #targets do
            local owner = targets[index][1]
            local key = targets[index][2]
            local metric = targets[index][3]
            T.truthy(owner[key] ~= originals[index].callback,
                metric .. " was not installed")
            T.equal(owner[key](), originals[index].returnValue,
                metric .. " changed the wrapped return value")
        end

        now = 1000
        PNC.Registry.Data.water = {
            runtime = { facilityActivity = {
                resourceKind = "water_refill", manualOverride = true,
            }},
        }
        Profiler.Sample(1000)
        local metrics = Profiler.GetMetrics("timer", "ProjectHoomans")
        local seen = {}
        for index = 1, #metrics do seen[metrics[index].name] = true end
        for index = 1, #targets do
            T.truthy(seen[targets[index][3]],
                targets[index][3] .. " was not recorded")
        end
        local gauges = Profiler.GetMetrics("gauge", "ProjectHoomans")
        local seenGauges = {}
        for index = 1, #gauges do seenGauges[gauges[index].name] = true end
        T.truthy(seenGauges["ProjectHoomans.NPC.Water.Active"],
            "water activity gauge was not registered")
        T.truthy(seenGauges["ProjectHoomans.NPC.Water.RefillActive"],
            "refill activity gauge was not registered")
        T.truthy(seenGauges["ProjectHoomans.NPC.Water.ManualOverrides"],
            "manual water override gauge was not registered")

        now = 20000
        Profiler.Sample(1000)
        for index = 1, #targets do
            T.equal(targets[index][1][targets[index][2]], originals[index].callback,
                targets[index][3] .. " was not restored on deep expiry")
        end

        Profiler.Stop()
        for index = 1, #targets do
            T.equal(targets[index][1][targets[index][2]], originals[index].callback,
                targets[index][3] .. " was not restored")
        end
    end)
end)

return T.finish("map_ui_debug.map_ui_debug_bravo")
