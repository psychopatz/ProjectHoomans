--[[
    PNC Client Combat Commands
    Applies transient replicated combat events and maintains bite/reaction
    replicas using the same shared presenters as Singleplayer.
]]

PNC = PNC or {}
PNC.Client = PNC.Client or {}
PNC.Client.Internal = PNC.Client.Internal or {}

local Client = PNC.Client
local Internal = Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState
local Diagnostics = PNC.PerformanceScalingDiagnostics

local function getBiteInternal()
    return PNC.ZombieAggro and PNC.ZombieAggro.BiteInternal or nil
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
        "side=client_command",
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

Client.BiteReplicas = Client.BiteReplicas or {}
Client.ZombieReactionReplicas = Client.ZombieReactionReplicas or {}

local function applyPlayerReaction(args)
    local player
    if not args or not PNC.PlayerReaction
        or not PNC.PlayerReaction.ApplyLocalCounterStagger
    then
        return false
    end
    player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    if not player then return false end
    if args.targetOnlineID ~= nil and player.getOnlineID
        and tonumber(player:getOnlineID()) ~= tonumber(args.targetOnlineID)
    then
        return false
    end
    return PNC.PlayerReaction.ApplyLocalCounterStagger(player, args) == true
end

local function applyZombieReaction(args)
    local targetZombie
    local attackerZombie
    local reaction
    if not args then
        return false
    end
    targetZombie = PNC.Network and PNC.Network.FindZombieByOnlineID
        and PNC.Network.FindZombieByOnlineID(args.targetOnlineID) or nil
    if not targetZombie then
        return false
    end
    attackerZombie = PNC.Network and PNC.Network.FindZombieByOnlineID
        and PNC.Network.FindZombieByOnlineID(args.attackerOnlineID) or nil
    reaction = PNC.CombatZombieReaction
    if not reaction or not reaction.ApplyReplicatedHit then
        return false
    end
    local applied = reaction.ApplyReplicatedHit(
        attackerZombie,
        targetZombie,
        args
    )
    if applied then
        -- Keep replica alive past HARD_STUCK_HITREACTION_MS (2200ms) so the
        -- stuck-state watchdog always gets a chance to recover wedged zombies.
        Client.ZombieReactionReplicas[
            tostring(args.targetOnlineID)
        ] = {
            targetOnlineID = args.targetOnlineID,
            deadline = Core.Now() + 2600,
        }
    end
    return applied
end

local function releaseReplicaVisual(attackerZombie, finalize, forceRecover)
    local biteInternal = getBiteInternal()
    if biteInternal and type(biteInternal.ReleaseZombieAttackVisual) == "function" then
        biteInternal.ReleaseZombieAttackVisual(
            attackerZombie,
            finalize == true,
            forceRecover == true
        )
        return
    end
    if not attackerZombie then return end
    if attackerZombie.setBumpDone then attackerZombie:setBumpDone(true) end
    if attackerZombie.setVariable then
        attackerZombie:setVariable("BumpDone", true)
        attackerZombie:setVariable("BumpAnimFinished", true)
    end
    if finalize == true then
        if attackerZombie.setBumpType then attackerZombie:setBumpType("") end
        if attackerZombie.setBumpedChr then attackerZombie:setBumpedChr(nil) end
        if attackerZombie.setVariable then
            attackerZombie:setVariable("PNCZombieBitingNPC", false)
        end
    end
end

local function resolveReplicaNPCBody(args)
    local targetNPCBody = PNC.Network.FindZombieByOnlineID(args.targetOnlineID)
    if not targetNPCBody and PNC.ClientPresenceSync then
        local npcKey = tostring(args.npcId or "")
        local snapshot = ClientState.snapshots and ClientState.snapshots[npcKey] or nil
        if snapshot and snapshot.liveBodyLease and PNC.ClientPresenceSync.BodyByLease then
            targetNPCBody = PNC.ClientPresenceSync.BodyByLease[
                npcKey .. ":" .. tostring(snapshot.liveBodyLease)
            ]
        elseif not snapshot or not snapshot.liveBodyLease then
            targetNPCBody = PNC.ClientPresenceSync.BodyByID
                and PNC.ClientPresenceSync.BodyByID[npcKey] or nil
        end
    end
    return targetNPCBody
end

local function applyZombieBite(args)
    local attackerZombie
    local targetNPCBody
    local key
    local state
    local now
    local phase
    local eventSeq
    local biteInternal
    local snapshot
    local played
    local reason
    if not args or not PNC.Network or not PNC.Network.FindZombieByOnlineID then
        return false
    end
    key = tostring(args.attackerOnlineID or "")
    if key == "" then
        return false
    end
    now = Core.Now()
    attackerZombie = PNC.Network.FindZombieByOnlineID(args.attackerOnlineID)
    eventSeq = tonumber(args.eventSeq)
    -- Deduplicate listen-host / SP local loopback when authority already
    -- invoked the shared presenter directly for this exact eventSeq.
    if eventSeq ~= nil and attackerZombie and attackerZombie.getModData then
        local modData = attackerZombie:getModData()
        if modData and tonumber(modData.PNC_LastBiteEventSeq) == eventSeq then
            return false
        end
    end

    state = Client.BiteReplicas[key] or {
        attackerOnlineID = args.attackerOnlineID,
        startedAt = now,
    }
    Client.BiteReplicas[key] = state
    if eventSeq ~= nil and tonumber(state.lastEventSeq) ~= nil
        and eventSeq <= tonumber(state.lastEventSeq)
    then
        return false
    end
    if eventSeq ~= nil then
        state.lastEventSeq = eventSeq
    end

    phase = tostring(args.phase or "start")
    if phase == "clear" then
        state.phase = "release"
        state.releaseAt = now
        state.releaseDeadline = now + (tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650)
        biteInternal = getBiteInternal()
        if biteInternal and type(biteInternal.ApplyBitePhaseVisuals) == "function" then
            biteInternal.ApplyBitePhaseVisuals(
                args, attackerZombie, resolveReplicaNPCBody(args), nil, now
            )
        else
            releaseReplicaVisual(attackerZombie, false, false)
        end
        return true
    end

    state.targetOnlineID = args.targetOnlineID
    state.npcId = args.npcId
    state.bumpType = tostring(args.bumpType or "PNC_Bite")
    state.woundType = args.woundType and tostring(args.woundType) or nil
    state.npcBumpType = args.npcBumpType and tostring(args.npcBumpType) or nil
    state.attackSide = args.attackSide and tostring(args.attackSide) or nil
    state.startedAt = now
    state.localReleaseAt = now
        + (tonumber(Const.ZOMBIE_BITE_APPLY_DELAY_MS) or 450)
        + (tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650)
        + 350

    if not attackerZombie then
        state.phase = phase
        state.applied = false
        return true
    end

    targetNPCBody = resolveReplicaNPCBody(args)
    snapshot = ClientState.snapshots
        and ClientState.snapshots[tostring(args.npcId or "")] or nil
    biteInternal = getBiteInternal()

    if phase == "defended" then
        state.phase = "release"
        state.releaseAt = now
        state.releaseDeadline = now + 350
        if biteInternal and type(biteInternal.ApplyBitePhaseVisuals) == "function" then
            biteInternal.ApplyBitePhaseVisuals(
                args, attackerZombie, targetNPCBody, snapshot, now
            )
        else
            releaseReplicaVisual(attackerZombie, true, false)
        end
        state.visualAnimation = "defended"
        state.applied = true
        return true
    end

    if phase == "impact" then
        if state.impactApplied == true then
            return true
        end
        state.impactApplied = true
        state.phase = "impact"
        state.localReleaseAt = now + 1350
    elseif phase == "fail" then
        state.phase = "fail"
        state.localReleaseAt = now + 950
    else
        state.phase = "windup"
        state.impactApplied = false
    end

    if biteInternal and type(biteInternal.ApplyBitePhaseVisuals) == "function" then
        played, reason = biteInternal.ApplyBitePhaseVisuals(
            args, attackerZombie, targetNPCBody, snapshot, now
        )
        state.visualBumpType = tostring(args.bumpType or "PNC_Bite")
        state.visualAnimation = played == true and "played"
            or tostring(reason or "rejected")
    end
    state.applied = true
    return true
end

local function pumpCombatReplicas()
    local now = Core.Now()
    local key
    local state
    local zombie
    local asn
    local reaction
    if PNC.PlayerReaction and PNC.PlayerReaction.Pump then
        PNC.PlayerReaction.Pump(now)
    end
    for key, state in pairs(Client.BiteReplicas) do
        zombie = PNC.Network and PNC.Network.FindZombieByOnlineID
            and PNC.Network.FindZombieByOnlineID(state.attackerOnlineID) or nil
        if state.phase ~= "release" and now >= (tonumber(state.localReleaseAt) or math.huge) then
            state.phase = "release"
            state.releaseAt = now
            state.releaseDeadline = now + (tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650)
        end
        if state.phase == "release" then
            releaseReplicaVisual(zombie, false, false)
            asn = zombie and zombie.getActionStateName
                and string.lower(tostring(zombie:getActionStateName() or "")) or ""
            local timedOut = now >= (tonumber(state.releaseDeadline) or now)
            if (zombie and asn ~= "bumped" and (now - (tonumber(state.releaseAt) or now)) >= 35)
                or timedOut
            then
                releaseReplicaVisual(zombie, true, timedOut and asn == "bumped")
                Client.BiteReplicas[key] = nil
            end
        elseif zombie and state.applied ~= true then
            applyZombieBite({
                attackerOnlineID = state.attackerOnlineID,
                targetOnlineID = state.targetOnlineID,
                npcId = state.npcId,
                bumpType = state.bumpType,
                woundType = state.woundType,
                npcBumpType = state.npcBumpType,
                attackSide = state.attackSide,
                phase = state.phase == "windup" and "start" or state.phase,
            })
        end
    end
    reaction = PNC.CombatZombieReaction
    for key, state in pairs(Client.ZombieReactionReplicas) do
        zombie = PNC.Network and PNC.Network.FindZombieByOnlineID
            and PNC.Network.FindZombieByOnlineID(
                state.targetOnlineID
            )
            or nil
        if zombie and reaction and reaction.Pump then
            if not reaction.Pump(zombie, now) then
                Client.ZombieReactionReplicas[key] = nil
            end
        elseif now >= (tonumber(state.deadline) or 0) then
            Client.ZombieReactionReplicas[key] = nil
        end
    end
    if reaction and reaction.PumpAll then
        reaction.PumpAll(now)
    end
end

Internal.PumpCombatReplicas = pumpCombatReplicas
Client.PumpCombatReplicas = pumpCombatReplicas
-- Compatibility alias for older client bootstrap code and external tooling.
Internal.PumpBiteReplicas = pumpCombatReplicas

Internal.RegisterServerCommand(Const.CMD_ZOMBIE_REACTION, function(args)
    applyZombieReaction(args)
end)

if Const.CMD_PLAYER_REACTION then
    Internal.RegisterServerCommand(Const.CMD_PLAYER_REACTION, function(args)
        applyPlayerReaction(args)
    end)
end

Internal.RegisterServerCommand(Const.CMD_ZOMBIE_BITE, function(args)
    applyZombieBite(args)
end)

Internal.RegisterServerCommand(Const.CMD_FIREARM_SHOT, function(args)
    local startedAt = Core and Core.Now and Core.Now() or 0
    logFirearmAudit("command_received", args,
        "payload=" .. tostring(type(args) == "table"))
    if PNC.ClientFirearmEffects and PNC.ClientFirearmEffects.Play then
        local played = PNC.ClientFirearmEffects.Play(args)
        logFirearmAudit("command_complete", args,
            "result=" .. tostring(played),
            "elapsedMs=" .. tostring((Core and Core.Now and Core.Now() or 0) - startedAt))
    else
        logFirearmAudit("command_rejected", args,
            "reason=client_effects_unavailable",
            "elapsedMs=" .. tostring((Core and Core.Now and Core.Now() or 0) - startedAt))
    end
end)
