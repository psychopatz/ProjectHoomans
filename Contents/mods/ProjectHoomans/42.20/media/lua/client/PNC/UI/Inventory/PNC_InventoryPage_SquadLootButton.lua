-- Adds a 'Tell squad to loot' button to the Build 42 loot window container controls.
-- Dispatches the exact selected container through the unified ScavengeRuntime
-- 'loot_container' action so companions respect ScavengePolicy checks, play
-- scavenge animations, and emit dynamic container-name dialogue.

require "ISUI/LootWindow/ISLootWindowContainerControls"
require "ISUI/LootWindow/ISLootWindowObjectControlHandler"

PNC = PNC or {}
PNC.InventoryPageSquadLoot = PNC.InventoryPageSquadLoot or {}

local Mod = PNC.InventoryPageSquadLoot
local BUTTON_INTERNAL = "PNC_SQUAD_LOOT_CONTAINER"

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, value = pcall(obj[method], obj, ...)
    if not ok then return nil end
    return value
end

local function resolveContainerTitle(container)
    local cType = safeCall(container, "getType")
    if type(cType) ~= "string" or cType == "" then return "container" end
    local key = "IGUI_ContainerTitle_" .. cType
    if type(getTextOrNull) == "function" then
        local ok, txt = pcall(getTextOrNull, key)
        if ok and type(txt) == "string" and txt ~= "" and txt ~= key then
            return txt
        end
    elseif type(getText) == "function" then
        local ok, txt = pcall(getText, key)
        if ok and type(txt) == "string" and txt ~= "" and txt ~= key then
            return txt
        end
    end
    local clean = string.gsub(cType, "_", " ")
    return clean
end

local function resolveContainerSpecFromContainer(inv, fallbackObject)
    if not inv then return nil end
    local cType = safeCall(inv, "getType")
    if cType == "floor" then return nil end
    local parent = safeCall(inv, "getParent") or fallbackObject
    local sq = (parent and safeCall(parent, "getSquare")) or safeCall(inv, "getSourceGrid")
    if not sq then return nil end
    local x = tonumber(safeCall(sq, "getX"))
    local y = tonumber(safeCall(sq, "getY"))
    local z = tonumber(safeCall(sq, "getZ")) or 0
    if not x or not y then return nil end
    local objIndex = nil
    if parent then
        local objs = safeCall(sq, "getObjects")
        local sz = objs and tonumber(safeCall(objs, "size")) or 0
        for i = 0, sz - 1 do
            if safeCall(objs, "get", i) == parent then
                objIndex = i + 1
                break
            end
        end
    end
    return {
        x = x,
        y = y,
        z = z,
        objectIndex = objIndex,
        containerType = cType and tostring(cType) or nil,
        containerName = resolveContainerTitle(inv),
    }
end

local function resolveContainerSpec(page)
    if not page or page.onCharacter == true then return nil end
    local inv = page.inventory or (page.inventoryPane and page.inventoryPane.inventory)
    return resolveContainerSpecFromContainer(inv, nil)
end

ISLootWindowObjectControlHandler_PNC_SquadLoot =
    ISLootWindowObjectControlHandler:derive("ISLootWindowObjectControlHandler_PNC_SquadLoot")
local Handler = ISLootWindowObjectControlHandler_PNC_SquadLoot

function Handler:shouldBeVisible()
    if not self.lootWindow or self.lootWindow.onCharacter == true then return false end
    if not self.container then return false end
    return resolveContainerSpecFromContainer(self.container, self.object) ~= nil
end

function Handler:getControl()
    local label = tr("UI_PNC_Scavenge_TellSquadLoot", "Tell squad to loot")
    local control = self:getButtonControl(label)
    control.internal = BUTTON_INTERNAL
    local containerName = resolveContainerTitle(self.container)
    control.tooltip = string.format(
        tr("UI_PNC_Scavenge_SquadLootTooltip", "Call nearby followers to loot this %s"),
        tostring(containerName or "container")
    )
    return control
end

function Handler:handleJoypadContextMenu(context)
    local label = tr("UI_PNC_Scavenge_TellSquadLoot", "Tell squad to loot")
    self:addJoypadContextMenuOption(context, label)
end

function Handler:perform()
    if isGamePaused and isGamePaused() then return end
    local spec = resolveContainerSpecFromContainer(self.container, self.object)
    if not spec then return end
    local client = PNC.Client
    if client and type(client.RequestSquadLootContainer) == "function" then
        client.RequestSquadLootContainer(spec)
    end
end

function Handler:new()
    local o = ISLootWindowObjectControlHandler.new(self)
    return o
end

function Mod.Install()
    if not ISLootWindowContainerControls or type(ISLootWindowContainerControls.AddHandler) ~= "function" then
        return false
    end
    ISLootWindowContainerControls.AddHandler(Handler)
    Mod._installed = true
    return true
end

Mod.Handler = Handler
Mod.ResolveContainerSpec = resolveContainerSpec
Mod.ResolveContainerTitle = resolveContainerTitle
Mod.Install()

return Mod
