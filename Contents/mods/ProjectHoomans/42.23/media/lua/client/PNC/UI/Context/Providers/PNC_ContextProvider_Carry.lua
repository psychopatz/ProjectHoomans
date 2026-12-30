-- Client context menu provider for Incapacitated Carry & Companion Orders.
--
-- Exposes:
--   1. Right-click any incapacitated NPC -> "Carry [Name]"
--   2. Right-click any incapacitated NPC -> "Order Teammate to Carry -> [Name (Xm)]"
--   3. Right-click a carrying companion -> "Put Down [Name]"
--   4. Right-click world ground while local player is carrying -> "Put Down [Name]"

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ContextHub = PNC.ContextHub or {}

local ContextHub = PNC.ContextHub
local Const = PNC.Const or {}
local ClientState = PNC.Network and PNC.Network.ClientState or {}
local Identity = PNC.NPCIdentityPresentation

local Provider = {
    id = "carry",
}
PNC.ContextCarry = Provider

local COMMAND_RADIUS = 20

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    if not value or value == "" or value == key then
        return fallback
    end
    return value
end

local function formatLabel(key, fallback, arg1)
    local template = tr(key, fallback)
    if arg1 ~= nil then
        return string.gsub(template, "%%1", tostring(arg1))
    end
    return template
end

local function sendCarryRequest(payload)
    local moduleName = Const.MODULE or "PNC"
    local cmdName = Const.CMD_CARRY_REQUEST or "CarryRequest"
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToServer) == "function" then
        transport.SendToServer(moduleName, cmdName, payload)
        return true
    end
    if PNC.Network and type(PNC.Network.SendToServer) == "function" then
        PNC.Network.SendToServer(cmdName, payload)
        return true
    end
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if transport and transport.CanSendToAuthority(moduleName, cmdName) then
        local player = type(getPlayer) == "function" and getPlayer() or nil
        if player then
            transport.SendToAuthority(moduleName, cmdName, payload, player)
            return true
        end
    end
    return false
end

local function snapshotFor(entry)
    if type(entry) ~= "table" then return nil end
    return entry.snapshot
        or (ClientState.snapshots and ClientState.snapshots[entry.id])
        or nil
end

local function displayNameForId(npcId, entry)
    if entry and Identity and type(Identity.GetContextLabel) == "function" then
        local label = Identity.GetContextLabel(entry)
        if label and label ~= "" then return label end
    end
    local snap = npcId and ClientState.snapshots
        and ClientState.snapshots[tostring(npcId)] or nil
    if snap and snap.name and tostring(snap.name) ~= "" then
        return tostring(snap.name)
    end
    return tr("UI_PNC_UnknownSurvivor", "Survivor")
end

local function isCarryBlueprintId(bpId)
    bpId = tostring(bpId or "")
    return string.sub(bpId, 1, 6) == "carry."
end

local function activePlayerCarryInfo()
    local client = PNC.Choreography and PNC.Choreography.Client or nil
    local snap = client and client.State and client.State.snapshot or nil
    if type(snap) == "table" and isCarryBlueprintId(snap.blueprintId) then
        local phase = tostring(snap.phase or "")
        if phase == "MOVING" or phase == "FACING"
            or phase == "READY" or phase == "PLAYING"
        then
            local targetId = snap.npcID
            if not targetId and type(snap.actors) == "table" then
                for _, actor in pairs(snap.actors) do
                    if actor and actor.kind == "nearby_live_npc"
                        and actor.bindingID
                    then
                        targetId = actor.bindingID
                        break
                    end
                end
            end
            return true, targetId
        end
    end
    local playerAnim = PNC.Choreography
        and PNC.Choreography.PlayerAnimation or nil
    local active = playerAnim and playerAnim.Active or nil
    if type(active) == "table" and type(active.entry) == "table" then
        local style = tostring(active.entry.style or "")
        if string.sub(style, 1, 6) == "carry_" then
            return true, nil
        end
    end
    return false, nil
end

local function isEntryCarried(entry)
    if not entry then return false end
    local id = tostring(entry.id or "")
    if PNC.CarryService and PNC.CarryService.Queries
        and PNC.CarryService.Queries.IsCarried
        and PNC.CarryService.Queries.IsCarried(id)
    then
        return true
    end
    local zombie = entry.zombie
    if zombie and zombie.getVariableBoolean
        and zombie:getVariableBoolean("PNC_AnimActive") == true
        and zombie.getVariableString
        and tostring(zombie:getVariableString("PNC_AnimRole") or "") == "Passenger"
    then
        return true
    end
    return false
end

local function isEntryCarrying(entry)
    if not entry then return false, nil end
    local id = tostring(entry.id or "")
    if PNC.CarryService and PNC.CarryService.Queries
        and PNC.CarryService.Queries.GetByCarrier
    then
        local carry = PNC.CarryService.Queries.GetByCarrier(id)
        if carry then
            return true, carry.targetNpcId
        end
    end
    local zombie = entry.zombie
    if zombie and zombie.getVariableBoolean
        and zombie:getVariableBoolean("PNC_AnimActive") == true
        and zombie.getVariableString
        and tostring(zombie:getVariableString("PNC_AnimRole") or "") == "Carrier"
    then
        return true, nil
    end
    return false, nil
end

local function isCommandableSnapshot(player, snap)
    if not player or type(snap) ~= "table" then return false end
    if snap.alive == false then return false end
    if snap.recruited == true then return true end
    local oid = player.getOnlineID and tostring(player:getOnlineID()) or nil
    local uname = player.getUsername and tostring(player:getUsername() or "") or nil
    if snap.ownerOnlineID and oid and tostring(snap.ownerOnlineID) == oid then
        return true
    end
    if snap.ownerUsername and uname and uname ~= ""
        and tostring(snap.ownerUsername) == uname
    then
        return true
    end
    if tostring(snap.tacticalClass or "")
        == tostring(Const.TACTICAL_CLASS_COLONIST or "colonist")
    then
        return true
    end
    return false
end

local function compareCompanionDist(a, b)
    if a.distSq ~= b.distSq then return a.distSq < b.distSq end
    return tostring(a.id) < tostring(b.id)
end

local function collectNearbyCompanions(player, targetId)
    local results = {}
    if not player or not player.getX or not player.getY then
        return results
    end
    local px = tonumber(player:getX()) or 0
    local py = tonumber(player:getY()) or 0
    local pz = player.getZ and tonumber(player:getZ()) or 0
    local maxSq = COMMAND_RADIUS * COMMAND_RADIUS
    local snapshots = ClientState.snapshots or {}
    for npcId, snap in pairs(snapshots) do
        local idStr = tostring(npcId)
        if idStr ~= tostring(targetId or "")
            and type(snap) == "table"
            and isCommandableSnapshot(player, snap)
            and tostring(snap.healthState or "normal") ~= "incapacitated"
            and snap.presenceState == (Const.PRESENCE_LIVE or "live")
            and not isEntryCarrying({ id = idStr })
            and not isEntryCarried({ id = idStr })
        then
            local sx = tonumber(snap.x)
            local sy = tonumber(snap.y)
            local sz = tonumber(snap.z) or 0
            if sx and sy and math.abs(sz - pz) < 1 then
                local dx = sx - px
                local dy = sy - py
                local dSq = dx * dx + dy * dy
                if dSq <= maxSq then
                    results[#results + 1] = {
                        id = idStr,
                        name = displayNameForId(idStr, { id = idStr, snapshot = snap }),
                        distSq = dSq,
                    }
                end
            end
        end
    end
    if #results > 1 then
        if PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort then
            PsychopatzCore.Util.sort(results, compareCompanionDist)
        else
            PC_Util.sort(results, compareCompanionDist)
        end
    end
    return results
end

function Provider.AddWorldCarryOptions(context, player)
    if not context or not player then return false end
    local carrying, targetId = activePlayerCarryInfo()
    if not carrying then return false end
    local label
    if targetId then
        label = formatLabel(
            "UI_PNC_Carry_PutDown",
            "Put Down %1",
            displayNameForId(targetId)
        )
    else
        label = tr("UI_PNC_Carry_PutDownGeneric", "Put Down")
    end
    context:addOption(label, nil, function()
        sendCarryRequest({
            action = "request_drop",
            mode = "graceful",
            reason = "player_context_put_down",
        })
    end)
    return true
end

function Provider.isEnabled(entry, player, contextData)
    if not entry or not player then return false end
    local snap = snapshotFor(entry)
    if snap and tostring(snap.healthState or "") == "incapacitated"
        and not isEntryCarried(entry)
    then
        return true
    end
    local carrying = isEntryCarrying(entry)
    if carrying and snap and isCommandableSnapshot(player, snap) then
        return true
    end
    return false
end

function Provider.addOptions(menu, entry, player, contextData)
    if not menu or not entry or not player then return end
    local snap = snapshotFor(entry)
    local targetId = tostring(entry.id or "")

    if snap and tostring(snap.healthState or "") == "incapacitated"
        and not isEntryCarried(entry)
    then
        local playerCarrying = activePlayerCarryInfo()
        if not playerCarrying then
            local targetName = displayNameForId(targetId, entry)
            local carryLabel = formatLabel(
                "UI_PNC_Carry_Target",
                "Carry %1",
                targetName
            )
            menu:addOption(carryLabel, nil, function()
                sendCarryRequest({
                    action = "start_player_carry",
                    targetNpcId = targetId,
                })
            end)
        end

        local companions = collectNearbyCompanions(player, targetId)
        if #companions > 0 then
            local orderLabel = tr(
                "UI_PNC_Carry_OrderTeammate",
                "Order Teammate to Carry"
            )
            local orderOpt = menu:addOption(orderLabel)
            local subMenu = ISContextMenu:getNew(menu)
            menu:addSubMenu(orderOpt, subMenu)
            for i = 1, #companions do
                local comp = companions[i]
                local distMeters = math.floor(math.sqrt(comp.distSq) + 0.5)
                local itemLabel = comp.name .. " (" .. tostring(distMeters) .. "m)"
                subMenu:addOption(itemLabel, nil, function()
                    sendCarryRequest({
                        action = "order_companion_carry",
                        carrierNpcId = comp.id,
                        targetNpcId = targetId,
                    })
                end)
            end
        end
    end

    local carrying, carriedTargetId = isEntryCarrying(entry)
    if carrying and snap and isCommandableSnapshot(player, snap) then
        local dropLabel
        if carriedTargetId then
            dropLabel = formatLabel(
                "UI_PNC_Carry_PutDown",
                "Put Down %1",
                displayNameForId(carriedTargetId)
            )
        else
            dropLabel = tr("UI_PNC_Carry_PutDownGeneric", "Put Down")
        end
        menu:addOption(dropLabel, nil, function()
            sendCarryRequest({
                action = "order_companion_drop",
                carrierNpcId = targetId,
                mode = "graceful",
                reason = "player_context_companion_put_down",
            })
        end)
    end
end

ContextHub.RegisterProvider(Provider)

return Provider
