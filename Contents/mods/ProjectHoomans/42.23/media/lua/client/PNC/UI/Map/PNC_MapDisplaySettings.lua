-- Per-client world-map presentation controls.
-- Delegates cleanly to PsychopatzCore.MapDisplaySettings so Map Tools exposes
-- ONE unified set of SETTLEMENTS & ZONES / NAME TAGS / TRAVEL ROUTES toggles
-- across both ProjectHoomans and standalone DynamicTrading (zero split toggles).

require "ISUI/Maps/ISWorldMap"

PNC = PNC or {}
PNC.MapDisplay = PNC.MapDisplay or {}

local Display = PNC.MapDisplay
local CoreDisplay = require "PsychopatzCore/UI/Map/PsychopatzMapDisplaySettings"
local Menu = require "PsychopatzCore/UI/Map/PsychopatzMapToolsMenu"

Display.NamesVisible = CoreDisplay.AreNamesVisible()
Display.BasesVisible = CoreDisplay.AreSettlementsVisible()

local function text(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    if value and value ~= "" and value ~= key then return value end
    return fallback or key
end

function Display.GetNamesTitle()
    local on = Display.AreNamesVisible()
    return text(
        on and "UI_PNC_MapNamesOn" or "UI_PNC_MapNamesOff",
        on and "SURVIVOR NAME TAGS: ON" or "SURVIVOR NAME TAGS: OFF"
    )
end

function Display.GetNamesTooltip()
    local on = Display.AreNamesVisible()
    return text(
        on and "UI_PNC_MapNamesOnHelp" or "UI_PNC_MapNamesOffHelp",
        on and "Hide survivor name tags on the map (selected/hovered still show)"
            or "Show survivor name tags on the map"
    )
end

function Display.GetBasesTitle()
    local on = Display.AreBasesVisible()
    return text(
        on and "UI_PNC_MapWorldOn" or "UI_PNC_MapWorldOff",
        on and "SETTLEMENTS & ZONES: ON" or "SETTLEMENTS & ZONES: OFF"
    )
end

function Display.GetBasesTooltip()
    local on = Display.AreBasesVisible()
    return text(
        on and "UI_PNC_MapWorldOnHelp" or "UI_PNC_MapWorldOffHelp",
        on and "Hide discovered settlement banners, base radii, and survivor groups"
            or "Show discovered settlement banners, base radii, and survivor groups"
    )
end

function Display.AreNamesVisible()
    Display.NamesVisible = CoreDisplay.AreNamesVisible()
    return Display.NamesVisible
end

function Display.SetNamesVisible(visible)
    Display.NamesVisible = CoreDisplay.SetNamesVisible(visible == true)
    return Display.NamesVisible
end

function Display.AreBasesVisible()
    Display.BasesVisible = CoreDisplay.AreSettlementsVisible()
    return Display.BasesVisible
end

function Display.SetBasesVisible(visible)
    Display.BasesVisible = CoreDisplay.SetSettlementsVisible(visible == true)
    if Display.BasesVisible
        and PNC.CommunityDebugOverlay
        and PNC.CommunityDebugOverlay.Update
    then
        PNC.CommunityDebugOverlay.Update(true)
    end
    if Display.BasesVisible
        and PNC.AbstractGroupMapLayer
        and PNC.AbstractGroupMapLayer.Update
    then
        PNC.AbstractGroupMapLayer.Update(true)
    end
    return Display.BasesVisible
end

function Display.ToggleBases()
    return Display.SetBasesVisible(not Display.AreBasesVisible())
end

function Display.ToggleNames()
    return Display.SetNamesVisible(not Display.AreNamesVisible())
end

CoreDisplay.Subscribe("projecthoomans.map_display", function(field, value)
    if field == "settlements" then
        Display.BasesVisible = value == true
        if value == true then
            if PNC.CommunityDebugOverlay and PNC.CommunityDebugOverlay.Update then
                pcall(PNC.CommunityDebugOverlay.Update, true)
            end
            if PNC.AbstractGroupMapLayer and PNC.AbstractGroupMapLayer.Update then
                pcall(PNC.AbstractGroupMapLayer.Update, true)
            end
        end
    elseif field == "names" then
        Display.NamesVisible = value == true
    end
end)

-- Retire legacy duplicate entries if hot-reloaded on an existing session
if Menu and type(Menu.Unregister) == "function" then
    Menu.Unregister("ProjectHoomans:npc_names")
    Menu.Unregister("ProjectHoomans:npc_world")
end

return Display
