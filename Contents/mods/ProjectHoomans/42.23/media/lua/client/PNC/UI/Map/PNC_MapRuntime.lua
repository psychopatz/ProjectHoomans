-- Domain registration: UI. Ordered startup only; no gameplay policy.
require "PNC/UI/Map/PNC_MapLayerRegistry"
PNC = PNC or {}
PNC.MapHoomansMenu = require "PsychopatzCore/UI/Map/PsychopatzMapToolsMenu"
require "PNC/UI/Map/PNC_MapDisplaySettings"
require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
require "PNC/UI/Factions/PNC_FactionPresentation"
require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"
require "PNC/UI/Map/PNC_MapCoreActorKnowledge"
do -- [folded from PNC_MapMarkerIconRegistry]
-- Client-side marker icon registry. Gameplay systems store only an icon ID;
-- presentation mods decide whether that ID is a glyph or a texture.

PNC = PNC or {}
PNC.MapMarkerIcons = PNC.MapMarkerIcons or {}

local Icons = PNC.MapMarkerIcons

Icons.Definitions = Icons.Definitions or {}

function Icons.Register(iconID, definition)
    iconID = tostring(iconID or "")
    if iconID == "" or type(definition) ~= "table" then return false end
    Icons.Definitions[iconID] = {
        id = iconID,
        glyph = definition.glyph and tostring(definition.glyph) or nil,
        texturePath = definition.texturePath
            and tostring(definition.texturePath) or nil,
        texture = definition.texture,
        size = math.max(6, tonumber(definition.size) or 10),
        color = type(definition.color) == "table"
            and {
                r = tonumber(definition.color.r) or 1,
                g = tonumber(definition.color.g) or 1,
                b = tonumber(definition.color.b) or 1,
                a = tonumber(definition.color.a) or 1,
            }
            or nil,
    }
    return true
end

function Icons.Unregister(iconID)
    iconID = tostring(iconID or "")
    if iconID == "" or Icons.Definitions[iconID] == nil then return false end
    Icons.Definitions[iconID] = nil
    return true
end

function Icons.Resolve(iconID)
    local definition = Icons.Definitions[tostring(iconID or "")]
    if not definition then return nil end
    if not definition.texture
        and definition.texturePath
        and getTexture
    then
        definition.texture = getTexture(definition.texturePath)
    end
    return definition
end

Icons.Register("trader", {
    glyph = "T",
    size = 10,
})
Icons.Register("quest_giver", {
    glyph = "!",
    size = 11,
})
Icons.Register("guard", {
    glyph = "G",
    size = 10,
})
Icons.Register("worker", {
    glyph = "W",
    size = 10,
})
end
require "PNC/UI/SettlementManagement/PNC_SettlementManagement_FishingZoneOverlay"
require "PNC/UI/Map/PNC_MapCommandRegistry"
do -- [folded from PNC_MapCommand_Travel]
-- Debug/test provider for issuing durable movement journeys from the map.

PNC = PNC or {}

local Commands = PNC.MapCommands

if Commands and type(Commands.RegisterProvider) == "function" then
Commands.RegisterProvider("travel", {
    order = 10,
    label = function(selection)
        if #selection == 1 then
            return "Move " .. tostring(selection[1].displayName) .. " here"
        end
        return "Move " .. tostring(#selection) .. " NPCs here"
    end,
    canExecute = function(selection, target)
        if not PNC.Client or not PNC.Client.CanUseDebug
            or not PNC.Client.CanUseDebug()
        then
            return false, "debug access required"
        end
        if #selection <= 0 then return false, "no NPC selected" end
        if not target or target.x == nil or target.y == nil then
            return false, "invalid destination"
        end
        return true
    end,
    execute = function(_, target)
        Commands.LastTarget = {
            x = target.x,
            y = target.y,
            z = target.z or 0,
        }
        return Commands.Dispatch("travel", target, {
            speedProfile = "walk",
            routeProvider = "corridor",
            ownerRef = "debug_map_command",
        })
    end,
})
end
end
do -- [folded from PNC_MapCommand_Lumber]
-- Client map provider for selecting a lumber work region on the world map.
PNC = PNC or {}

local Commands = PNC.MapCommands

if Commands and type(Commands.RegisterProvider) == "function" then
Commands.RegisterProvider("lumber_zone", {
    order = 20,
    region = true,
    label = "Select lumber work region",
    canExecute = function(selection, target)
        if #selection <= 0 then return false, "no NPC selected" end
        if not target or target.x == nil or target.y == nil then
            return false, "invalid map target"
        end
        return true
    end,
    execute = function(_, target, map, provider)
        return Commands.BeginRegionSelection(provider, target, map)
    end,
    executeRegion = function(_, target, _, region)
        return Commands.Dispatch("lumber_zone", target, {
            region = region,
        })
    end,
})
end
end
require "PNC/UI/Map/PNC_MapActorPresentation"
require "PNC/UI/Map/Layers/PNC_MapLayer_Communities"
require "PNC/UI/Map/Layers/PNC_MapLayer_PlayerSettlement"
require "PNC/UI/Map/Layers/PNC_MapLayer_AbstractGroups"
require "PNC/UI/Map/Layers/PNC_MapLayer_WorldDiscovery"
