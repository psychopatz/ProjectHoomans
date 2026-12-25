-- Domain registration: UI. Ordered startup only; no gameplay policy.
do -- [folded from PNC_ContextProvider_Knowledge]
-- Normal dossier access is deliberately separate from the admin laboratory.

PNC = PNC or {}
PNC.ContextHub = PNC.ContextHub or {}

local Provider = { id = "npc_knowledge" }

local function text(key, fallback)
    if PNC.Translation and PNC.Translation.GetKey then
        return PNC.Translation.GetKey(key, fallback)
    end
    return fallback
end

local function canUseDebug()
    return PNC.Client
        and PNC.Client.CanUseDebug
        and PNC.Client.CanUseDebug() == true
end

function Provider.addOptions(menu, entry)
    menu:addOption(text("UI_PNC_Context_NPCDossier", "NPC Dossier"), nil, function()
        if PNC.CharacterWindow and PNC.CharacterWindow.OpenDossier then
            PNC.CharacterWindow.OpenDossier(entry.id)
        end
    end)
    if canUseDebug() then
        menu:addOption(text(
            "UI_PNC_Context_KnowledgeLaboratory",
            "Debug: Knowledge Laboratory"
        ), nil, function()
            if canUseDebug()
                and PNC.KnowledgeDebugUI
                and PNC.KnowledgeDebugUI.Open
            then
                PNC.KnowledgeDebugUI.Open(entry.id)
            end
        end)
    end
end

if PNC.ContextHub and type(PNC.ContextHub.RegisterProvider) == "function" then
    PNC.ContextHub.RegisterProvider(Provider)
end
end
do -- [folded from PNC_ContextProvider_Revive]
PNC = PNC or {}
PNC.ContextHub = PNC.ContextHub or {}

local ContextHub = PNC.ContextHub
local Const = PNC.Const
local ClientState = PNC.Network and PNC.Network.ClientState or nil

local Provider = {
    id = "revive",
}

local function tr(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    if not value or value == "" or value == key then
        return fallback
    end
    return value
end

local function snapshotFor(entry)
    return entry and (entry.snapshot
        or (ClientState.snapshots and ClientState.snapshots[entry.id])) or nil
end

function Provider.isEnabled(entry)
    -- Recovery is now driven entirely by ordinary body-part bandaging and
    -- gradual healing. Keep the provider registered for save/UI compatibility,
    -- but do not expose a second instant-revive interaction.
    return false
end

function Provider.addOptions(menu, entry, player)
    local count = PNC.Revive and PNC.Revive.CountBandages and PNC.Revive.CountBandages(player) or 0
    local dx = (tonumber(entry and entry.x) or 0) - (tonumber(player and player:getX()) or 0)
    local dy = (tonumber(entry and entry.y) or 0) - (tonumber(player and player:getY()) or 0)
    local sameLevel = math.abs((tonumber(entry and entry.z) or 0) - (tonumber(player and player:getZ()) or 0)) < 1
    local inRange = sameLevel and ((dx * dx) + (dy * dy)) <= (Const.REVIVE_RANGE * Const.REVIVE_RANGE)
    local label = tr("UI_PNC_Revive", "Revive")
        .. " (" .. tostring(Const.REVIVE_BANDAGE_COUNT) .. " "
        .. tr("UI_PNC_Bandages", "Bandages") .. ")"
    local option = menu:addOption(label, nil, function()
        if PNC.Client and PNC.Client.SendRevive then
            PNC.Client.SendRevive(entry.id)
        end
    end)
    if count < Const.REVIVE_BANDAGE_COUNT or not inRange then
        option.notAvailable = true
    end
end

if ContextHub and type(ContextHub.RegisterProvider) == "function" then
    ContextHub.RegisterProvider(Provider)
end
end
require "PNC/UI/Context/Providers/PNC_ContextProvider_Bandage"
require "PNC/UI/Context/Providers/PNC_ContextProvider_Carry"
