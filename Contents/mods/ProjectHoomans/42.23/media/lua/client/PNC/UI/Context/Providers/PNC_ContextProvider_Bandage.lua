local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ContextHub = PNC.ContextHub or {}

local ContextHub = PNC.ContextHub
local ClientState = PNC.Network.ClientState
local Provider = { id = "bandage" }

local function tr(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function canUseDebug()
    return PNC.Client
        and PNC.Client.CanUseDebug
        and PNC.Client.CanUseDebug() == true
end

local function snapshotFor(entry)
    return entry and (entry.snapshot
        or ClientState.snapshots and ClientState.snapshots[entry.id]) or nil
end

local function woundsFor(entry)
    local snapshot = snapshotFor(entry)
    local payload = entry and ClientState.characterPayloads and ClientState.characterPayloads[entry.id] or nil
    local body = snapshot and snapshot.bodyHealth
        or payload and payload.health and payload.health.body
        or entry and entry.record and entry.record.health and entry.record.health.body
    return body and body.wounds or {}
end

local function _compareSort1(left, right) return left.label < right.label end

local function openWounds(entry)
    local output = {}
    local partId
    local wound
    local parts = PNC.NPCWounds and PNC.NPCWounds.Parts or {}
    for partId, wound in pairs(woundsFor(entry)) do
        if wound and not wound.dressingHealed and (wound.bandaged ~= true or wound.bandageDirty == true) then
            output[#output + 1] = {
                partId = tostring(partId),
                wound = wound,
                label = parts[partId] and parts[partId].label or tostring(partId),
            }
        end
    end
    PC_Util.sort(output, _compareSort1)
    return output
end

function Provider.isEnabled(entry)
    for _, wound in pairs(woundsFor(entry)) do
        if wound then return true end
    end
    return false
end

function Provider.addOptions(menu, entry, player)
    local wounds = openWounds(entry)
    local bandages = PNC.Treatment and PNC.Treatment.ListBandages
        and PNC.Treatment.ListBandages(player) or {}
    local dx = (tonumber(entry and entry.x) or 0) - (tonumber(player and player:getX()) or 0)
    local dy = (tonumber(entry and entry.y) or 0) - (tonumber(player and player:getY()) or 0)
    local sameLevel = math.abs((tonumber(entry and entry.z) or 0) - (tonumber(player and player:getZ()) or 0)) < 1
    local range = tonumber(PNC.Const.BANDAGE_RANGE) or 3
    local inRange = sameLevel and ((dx * dx) + (dy * dy)) <= (range * range)
    for partId, wound in pairs(woundsFor(entry)) do
        if wound and (wound.bandaged == true or wound.splinted == true) then
            local parts = PNC.NPCWounds and PNC.NPCWounds.Parts
            local part = parts and parts[partId]
            local selectedPart = partId
            local partLabel = part and part.label or tostring(partId)
            local function addRemoval(translationKey, splint)
                local option = menu:addOption(getText(translationKey) .. " - " .. partLabel, nil, function()
                    PNC.Client.RemoveBandage(entry.id, selectedPart, splint)
                end)
                option.notAvailable = not inRange
            end
            if wound.bandaged then addRemoval("ContextMenu_Remove_Bandage", false) end
            if wound.splinted then addRemoval("ContextMenu_Remove_Splint", true) end
        end
    end
    local i
    for i = 1, #wounds do
        local row = wounds[i]
        local typeLabel = tr("UI_PNC_Wound_" .. tostring(row.wound.type), tostring(row.wound.type or "Wound"))
        local actionLabel = row.wound.bandageDirty == true
            and tr("UI_PNC_ChangeBandage", "Change bandage")
            or tr("UI_PNC_Bandage", "Bandage")
        local option = menu:addOption(
            actionLabel .. " " .. row.label .. " (" .. typeLabel .. ")",
            nil
        )
        if PNC.BandageMenu and PNC.BandageMenu.AddMaterialOptions then
            PNC.BandageMenu.AddMaterialOptions(
                menu,
                option,
                player,
                function(bandageType)
                    if PNC.Client and PNC.Client.SendBandage then
                        PNC.Client.SendBandage(
                            entry.id,
                            row.partId,
                            false,
                            bandageType
                        )
                    end
                end,
                inRange,
                bandages
            )
        else
            option.notAvailable = true
        end
    end
    if canUseDebug() and #wounds > 0 then
        local debugMenu = ISContextMenu:getNew(menu)
        menu:addSubMenu(menu:addOption(tr("UI_PNC_DebugBandage", "Debug Bandage (No Item)")), debugMenu)
        for i = 1, #wounds do
            local row = wounds[i]
            local partId = row.partId
            local debugOption = debugMenu:addOption(row.label, nil, function()
                if canUseDebug() and PNC.Client.SendBandage then
                    PNC.Client.SendBandage(entry.id, partId, true)
                end
            end)
            if not inRange then debugOption.notAvailable = true end
        end
    end
end

ContextHub.RegisterProvider(Provider)

return Provider
