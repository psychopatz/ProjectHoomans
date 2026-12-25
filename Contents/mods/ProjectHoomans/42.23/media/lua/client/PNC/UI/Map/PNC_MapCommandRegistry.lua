-- Stable map-command entry point. Selection and provider dispatch, context
-- menus, and map rendering/input hooks load in dependency order.
require "PNC/UI/Map/PNC_MapCommandRegistry_Core"
do -- [folded from PNC_MapCommandRegistry_Context]
PNC = PNC or {}
PNC.MapCommands = PNC.MapCommands or {}

local Commands = PNC.MapCommands
local Deps = Commands._ProviderDeps or {}
local selectionLabel = Deps.selectionLabel
local isProviderVisible = Deps.isProviderVisible
local populateProvider = Deps.populateProvider

function Commands.BuildContext(map, x, y, target)
    local playerNum = tonumber(map and map.playerNum) or 0
    local context = ISContextMenu.get(
        playerNum,
        x + map:getAbsoluteX(),
        y + map:getAbsoluteY()
    )
    local root = context:addOption(
        "NPC Commands - " .. selectionLabel()
    )
    local submenu = ISContextMenu:getNew(context)
    context:addSubMenu(root, submenu)
    local i
    local provider

    for i = 1, #Commands.Ordered do
        provider = Commands.Ordered[i]
        if isProviderVisible(provider, target, map) then
            populateProvider(submenu, provider, target, map)
        end
    end
    return context
end

function Commands.OpenForSelection(raw, centerX, centerY, zoom)
    if Commands.SetSelection(raw) <= 0 then return false end
    local first = Commands.Selection[1]
    centerX = tonumber(centerX) or first.x
    centerY = tonumber(centerY) or first.y
    if not ISWorldMap or not ISWorldMap.ShowWorldMap then return false end
    ISWorldMap.ShowWorldMap(0, centerX, centerY, tonumber(zoom) or 15)
    local map = ISWorldMap_instance or ISWorldMap.instance
    if not map then
        Commands.ClearSelection()
        return false
    end
    map._pncCommandMode = true
    -- The normal single-player map may pause simulation. Command mode is a
    -- live tactical/debug view, so journeys must keep advancing while open.
    if ISWorldMap.shouldPause and ISWorldMap.shouldPause()
        and getGameSpeed and getGameSpeed() == 0
        and setGameSpeed
    then
        setGameSpeed(1)
    end
    return true
end

function Commands.OpenForNPC(snapshot)
    return Commands.OpenForSelection(
        snapshot,
        snapshot and snapshot.x,
        snapshot and snapshot.y,
        15
    )
end
end
do -- [folded from PNC_MapCommandRegistry_Render]
PNC = PNC or {}
PNC.MapCommands = PNC.MapCommands or {}

local Commands = PNC.MapCommands
local Core = PNC.Core
local Layers = PNC.MapLayers
local Deps = Commands._ProviderDeps or {}
local mapPoint = Deps.mapPoint
local regionStateBounds = Deps.regionStateBounds
local selectionLabel = Deps.selectionLabel
local finishRegionSelection = Deps.finishRegionSelection

local function drawWorldRectangle(map, bounds, color)
    if not map or not map.mapAPI or not bounds then return end
    local x1 = map.mapAPI:worldToUIX(bounds.minX, bounds.minY)
    local y1 = map.mapAPI:worldToUIY(bounds.minX, bounds.minY)
    local x2 = map.mapAPI:worldToUIX(bounds.maxX + 1, bounds.minY)
    local y2 = map.mapAPI:worldToUIY(bounds.maxX + 1, bounds.minY)
    local x3 = map.mapAPI:worldToUIX(bounds.maxX + 1, bounds.maxY + 1)
    local y3 = map.mapAPI:worldToUIY(bounds.maxX + 1, bounds.maxY + 1)
    local x4 = map.mapAPI:worldToUIX(bounds.minX, bounds.maxY + 1)
    local y4 = map.mapAPI:worldToUIY(bounds.minX, bounds.maxY + 1)
    if map.javaObject and map.javaObject.DrawLine then
        local thickness = 2
        map.javaObject:DrawLine(nil, x1, y1, x2, y2, thickness,
            color.r, color.g, color.b, color.a)
        map.javaObject:DrawLine(nil, x2, y2, x3, y3, thickness,
            color.r, color.g, color.b, color.a)
        map.javaObject:DrawLine(nil, x3, y3, x4, y4, thickness,
            color.r, color.g, color.b, color.a)
        map.javaObject:DrawLine(nil, x4, y4, x1, y1, thickness,
            color.r, color.g, color.b, color.a)
    elseif map.drawRectBorder then
        local left = math.min(x1, x2, x3, x4)
        local top = math.min(y1, y2, y3, y4)
        local right = math.max(x1, x2, x3, x4)
        local bottom = math.max(y1, y2, y3, y4)
        map:drawRectBorder(left, top, right - left, bottom - top,
            color.a, color.r, color.g, color.b)
    end
end

local function renderCommandStatus(map)
    if not Commands.Active or not map then return end
    local regionState = Commands.RegionSelection
    local label
    if regionState and regionState.map == map then
        label = "Select lumber region - drag across the trees"
        local minX, minY, maxX, maxY = regionStateBounds(regionState)
        if minX then
            label = label .. " | "
                .. tostring((maxX - minX + 1) * (maxY - minY + 1))
                .. " tiles"
        end
    else
        label = "Commanding " .. selectionLabel()
            .. " - right-click a destination"
    end
    if Commands.LastResult
        and Core.Now() - (tonumber(Commands.LastResultAt) or 0) <= 5000
    then
        if Commands.LastResult.ok == true then
            label = label .. " | accepted "
                .. tostring(Commands.LastResult.accepted or 0)
        else
            label = label .. " | failed: "
                .. tostring(Commands.LastResult.reason or "unknown")
        end
    end
    local font = UIFont.Small
    local textManager = getTextManager()
    local width = textManager:MeasureStringX(font, label) + 20
    local height = textManager:getFontHeight(font) + 10
    local x = math.max(8, (map.width - width) / 2)
    local y = 8
    map:drawRect(x, y, width, height, 0.88, 0.04, 0.04, 0.04)
    map:drawRectBorder(x, y, width, height, 1, 0.25, 0.75, 1)
    map:drawTextCentre(
        label,
        x + width / 2,
        y + 5,
        1,
        1,
        1,
        1,
        font
    )
    local target = Commands.LastTarget
    if target and target.x and target.y and map.mapAPI then
        local sx = map.mapAPI:worldToUIX(target.x, target.y)
        local sy = map.mapAPI:worldToUIY(target.x, target.y)
        map:drawRect(sx - 5, sy - 1, 10, 2, 1, 0.2, 1, 0.2)
        map:drawRect(sx - 1, sy - 5, 2, 10, 1, 0.2, 1, 0.2)
    end
    if regionState and regionState.map == map then
        local minX, minY, maxX, maxY, z = regionStateBounds(regionState)
        if minX then
            drawWorldRectangle(map, {
                minX = minX, minY = minY, maxX = maxX, maxY = maxY,
                minZ = z, maxZ = z,
            }, { r = 0.25, g = 1, b = 0.25, a = 1 })
        end
    elseif Commands.LastRegionBounds then
        drawWorldRectangle(map, Commands.LastRegionBounds,
            { r = 0.25, g = 1, b = 0.25, a = 1 })
    end
end

if Layers and Layers.Register then
    Layers.Register("pnc_map_command_status", {
        order = 1000,
        isVisible = function() return Commands.Active end,
        render = renderCommandStatus,
    })
end

local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
MapHost.Events.Register("ProjectHoomans:map_commands", {
    order = 50,
    onMouseDown = function(map, x, y)
        local state = Commands.RegionSelection
        if state and state.map == map then
            local point = mapPoint(map, x, y, state.z)
            if point then
                state.dragging = true
                state.startX, state.startY = point.x, point.y
                state.currentX, state.currentY = point.x, point.y
            end
            return true
        end
        return false
    end,
    onMouseMove = function(map)
        local state = Commands.RegionSelection
        if state and state.map == map then
            if state.dragging then
                local point = mapPoint(map, map:getMouseX(),
                    map:getMouseY(), state.z)
                if point then
                    state.currentX, state.currentY = point.x, point.y
                end
            end
            return true
        end
        return false
    end,
    onMouseMoveOutside = function(map)
        local state = Commands.RegionSelection
        if state and state.map == map then
            if state.dragging then
                local point = mapPoint(map, map:getMouseX(),
                    map:getMouseY(), state.z)
                if point then
                    state.currentX, state.currentY = point.x, point.y
                end
            end
            return true
        end
        return false
    end,
    onMouseUp = function(map, x, y)
        if Commands.RegionSelection
            and Commands.RegionSelection.map == map
        then
            return finishRegionSelection(map, x, y)
        end
        return false
    end,
    onMouseUpOutside = function(map, x, y)
        if Commands.RegionSelection
            and Commands.RegionSelection.map == map
        then
            return finishRegionSelection(map, x, y)
        end
        return false
    end,
    onRightMouseDown = function()
        return Commands.Active and #Commands.Selection > 0
    end,
    onRightMouseUp = function(map, x, y)
        if not Commands.Active or #Commands.Selection <= 0 then
            return false
        end
        if Commands.RegionSelection then
            Commands.CancelRegionSelection()
            return true
        end
        local target = {
            x = map.mapAPI:uiToWorldX(x, y),
            y = map.mapAPI:uiToWorldY(x, y),
            z = 0,
        }
        Commands.BuildContext(map, x, y, target)
        return true
    end,
    onClose = function(map)
        map._pncCommandMode = nil
        Commands.ClearSelection()
        return false
    end,
})
end
return PNC.MapCommands
