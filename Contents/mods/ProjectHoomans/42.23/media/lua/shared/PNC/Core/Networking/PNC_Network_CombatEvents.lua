--[[
    PNC Networking - Combat Events
    Replicates transient zombie reactions, bites, and firearm-shot effects
    through a single SP / Listen-Host / Dedicated MP pipeline.
]]

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.Network = PNC.Network or {}
PNC.Network.Internal = PNC.Network.Internal or {}

local Network = PNC.Network
local Internal = Network.Internal
local Core = PNC.Core
local Const = PNC.Const
local Diagnostics = PNC.PerformanceScalingDiagnostics
local sendToInterestedNPC = Internal.SendToInterestedNPC
local sendToPlayer = Internal.SendToPlayer

local NEXT_BITE_EVENT_SEQ = 0

local function nextBiteEventSeq()
    NEXT_BITE_EVENT_SEQ = NEXT_BITE_EVENT_SEQ + 1
    return NEXT_BITE_EVENT_SEQ
end

local function resolveRuntimeRole()
    if PsychopatzCore and PsychopatzCore.RuntimeRole then
        return PsychopatzCore.RuntimeRole
    end
    local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
    if ok and type(mod) == "table" then
        return mod
    end
    return nil
end

local function hasLocalClient()
    local role = resolveRuntimeRole()
    if role and type(role.HasLocalClient) == "function" then
        return role.HasLocalClient() == true
    end
    return not PC_RuntimeRole.IsServer()
end

local function hasRemoteClients()
    local role = resolveRuntimeRole()
    if role and type(role.HasRemoteClients) == "function" then
        return role.HasRemoteClients() == true
    end
    return PC_RuntimeRole.IsServer() and sendServerCommand ~= nil
end

local function logFirearmAudit(eventName, payload, ...)
    local fields
    local i
    if not Diagnostics
        or Diagnostics.FirearmAuditEnabled ~= true
        or type(Diagnostics.LogFirearmAudit) ~= "function"
    then
        return false
    end
    fields = {
        "side=network",
        "shotId=" .. tostring(payload and payload.shotId or ""),
        "npc=" .. tostring(payload and payload.npcId or ""),
        "class=" .. tostring(payload and payload.tacticalClass or "unknown"),
        "faction=" .. tostring(payload and payload.factionID or ""),
        "hostility=" .. tostring(payload and payload.hostilityMode or ""),
    }
    for i = 1, select("#", ...) do
        fields[#fields + 1] = tostring(select(i, ...))
    end
    return Diagnostics.LogFirearmAudit(eventName, fields)
end

function Network.GetZombieOnlineID(zombie)
    local onlineID
    if not zombie or not zombie.getOnlineID then
        return nil
    end
    onlineID = tonumber(zombie:getOnlineID())
    if not onlineID or onlineID < 0 then
        return nil
    end
    return onlineID
end

function Network.FindZombieByOnlineID(onlineID)
    local cell
    local zombieList
    local zombie
    local match
    local i
    onlineID = tonumber(onlineID)
    if onlineID == nil or not getCell then
        return nil
    end
    if PNC.WorldCensus and PNC.WorldCensus.FindByOnlineID then
        local cached = PNC.WorldCensus.FindByOnlineID(
            onlineID,
            Core.Now()
        )
        if cached then return cached end
    end
    -- The census is intentionally bounded/observational and may not yet know
    -- a freshly replicated remote zombie. For an exact requested online id,
    -- fall through to the local engine list instead of treating a census miss
    -- as proof that no replica exists.
    cell = getCell()
    if not cell or not cell.getZombieList then
        return nil
    end
    zombieList = cell:getZombieList()
    if not zombieList then
        return nil
    end
    for i = zombieList:size() - 1, 0, -1 do
        zombie = zombieList:get(i)
        if Network.GetZombieOnlineID(zombie) == onlineID then
            if match and match ~= zombie then
                return nil
            end
            match = zombie
        end
    end
    return match
end

function Network.BroadcastZombieReaction(targetZombie, attackerZombie, options)
    local targetOnlineID
    local attackerOnlineID
    local health
    local payload
    local attackerModData
    local npcId
    if not Core.IsAuthority()
        or not hasRemoteClients()
        or not sendToInterestedNPC
        or not targetZombie
        or (targetZombie.isDead and targetZombie:isDead())
    then
        return false
    end
    targetOnlineID = Network.GetZombieOnlineID(targetZombie)
    if not targetOnlineID then
        return false
    end
    attackerOnlineID = Network.GetZombieOnlineID(attackerZombie)
    health = targetZombie.getHealth and tonumber(targetZombie:getHealth()) or nil
    options = options or {}
    payload = {
        targetOnlineID = targetOnlineID,
        attackerOnlineID = attackerOnlineID,
        kind = tostring(options.kind or "weapon_hit"),
        weaponFamily = options.weaponFamily and tostring(options.weaponFamily) or nil,
        mode = options.mode and tostring(options.mode) or nil,
        hitReaction = options.hitReaction and tostring(options.hitReaction) or nil,
        hitForce = tonumber(options.hitForce) or 0.92,
        staggerTimeMod = options.staggerTimeMod ~= nil and tonumber(options.staggerTimeMod) or nil,
        stagger = options.stagger == true,
        knockdown = options.knockdown == true,
        hitFromBehind = options.hitFromBehind ~= nil and (options.hitFromBehind == true) or nil,
        playerAttackPosition = options.playerAttackPosition
            and tostring(options.playerAttackPosition) or nil,
        settleMs = options.settleMs ~= nil and tonumber(options.settleMs) or nil,
        health = health and health > 0 and health or nil,
        partId = options.partId and tostring(options.partId) or nil,
        woundType = options.woundType and tostring(options.woundType) or nil,
        reactionSeq = options.reactionSeq ~= nil and tonumber(options.reactionSeq) or nil,
    }
    attackerModData = attackerZombie and attackerZombie.getModData and attackerZombie:getModData() or nil
    npcId = attackerModData and attackerModData.PNC_UUID or nil
    return sendToInterestedNPC(npcId, Const.CMD_ZOMBIE_REACTION, payload) > 0
end

-- Unified SP / Listen-Host / Dedicated MP bite phase dispatcher:
--   1. Runs the single shared presenter locally when HasLocalClient() is true.
--   2. Replicates the exact same flat payload to interested remote clients
--      when HasRemoteClients() is true, carrying eventSeq so listen-host
--      loopback cannot double-apply the same phase.
function Network.BroadcastZombieBite(
    attackerZombie,
    targetNPCBody,
    npcId,
    phase,
    bumpType,
    woundType,
    npcBumpType,
    extra
)
    local attackerOnlineID
    local targetOnlineID
    local phaseName
    local eventSeq
    local payload
    local localApplied = false
    local remoteSent = false
    local biteInternal = PNC.ZombieAggro and PNC.ZombieAggro.BiteInternal or nil
    if not Core.IsAuthority() then
        return false
    end
    phaseName = phase == "clear" and "clear"
        or phase == "impact" and "impact"
        or phase == "defended" and "defended"
        or phase == "fail" and "fail"
        or "start"
    eventSeq = nextBiteEventSeq()
    attackerOnlineID = Network.GetZombieOnlineID(attackerZombie)
    targetOnlineID = Network.GetZombieOnlineID(targetNPCBody)
    payload = {
        attackerOnlineID = attackerOnlineID,
        targetOnlineID = targetOnlineID,
        npcId = npcId and tostring(npcId) or nil,
        phase = phaseName,
        bumpType = bumpType and tostring(bumpType) or "PNC_Bite",
        woundType = phaseName == "impact" and woundType
            and tostring(woundType) or nil,
        npcBumpType = npcBumpType and tostring(npcBumpType) or nil,
        attackSide = extra and extra.attackSide and tostring(extra.attackSide) or nil,
        soundName = extra and extra.soundName and tostring(extra.soundName) or nil,
        eventSeq = eventSeq,
    }

    if hasLocalClient()
        and biteInternal
        and type(biteInternal.ApplyBitePhaseVisuals) == "function"
    then
        local modData = attackerZombie and attackerZombie.getModData
            and attackerZombie:getModData() or nil
        if modData then
            modData.PNC_LastBiteEventSeq = eventSeq
        end
        localApplied = biteInternal.ApplyBitePhaseVisuals(
            payload,
            attackerZombie,
            targetNPCBody,
            extra and extra.record or nil,
            extra and extra.now or nil
        ) == true
    end

    if hasRemoteClients()
        and attackerOnlineID ~= nil
        and sendToInterestedNPC
    then
        remoteSent = sendToInterestedNPC(npcId, Const.CMD_ZOMBIE_BITE, payload) > 0
    end

    return localApplied or remoteSent
end

function Network.BroadcastFirearmShot(payload)
    local deliveryRadius
    local sent = 0
    local client
    logFirearmAudit("broadcast_start", payload,
        "authority=" .. tostring(Core and Core.IsAuthority and Core.IsAuthority()),
        "server=" .. tostring(PC_RuntimeRole.IsServer()))
    if not Core.IsAuthority() or type(payload) ~= "table" then
        logFirearmAudit("broadcast_rejected", payload, "reason=authority_or_payload")
        return false
    end
    if hasRemoteClients() then
        if not sendToPlayer then
            logFirearmAudit("broadcast_rejected", payload,
                "reason=sendToPlayer_unavailable")
            return false
        end
        -- A gunshot can be heard beyond an NPC's normal detailed-interest
        -- bubble. Deliver this transient event by the weapon's own noise
        -- radius, with the interest distance as the minimum visual range.
        deliveryRadius = math.max(
            tonumber(payload.soundRadius) or 0,
            tonumber(Const.INTEREST_LEAVE_DISTANCE) or 56
        )
        Core.ForEachPlayer(function(player)
            local dx
            local dy
            local dz
            if not player then return end
            dx = (tonumber(player:getX()) or 0) - (tonumber(payload.sx) or 0)
            dy = (tonumber(player:getY()) or 0) - (tonumber(payload.sy) or 0)
            dz = math.abs((tonumber(player:getZ()) or 0) - (tonumber(payload.sz) or 0))
            if dz <= 2 and ((dx * dx) + (dy * dy)) <= (deliveryRadius * deliveryRadius) then
                sendToPlayer(player, Const.CMD_FIREARM_SHOT, payload)
                sent = sent + 1
            end
        end)
        logFirearmAudit("broadcast_server_complete", payload,
            "deliveryRadius=" .. tostring(deliveryRadius),
            "playersSent=" .. tostring(sent))
        return sent > 0
    end
    client = PNC and PNC.Client
    if client and type(client.HandleServerCommand) == "function" then
        client.HandleServerCommand(Const.CMD_FIREARM_SHOT, payload)
        logFirearmAudit("broadcast_local_complete", payload,
            "route=local_client_dispatch", "playersSent=local")
        return true
    end
    logFirearmAudit("broadcast_rejected", payload,
        "reason=local_client_command_handler_unavailable")
    return false
end
