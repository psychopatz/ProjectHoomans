if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local Core, Const, Factions, Communities, EntityRef =
    PNC.Core, PNC.Const, PNC.Factions, PNC.Communities, PNC.EntityRef
local hasImmediateZombieDanger = H.hasImmediateZombieDanger

local bystanderAmbushCooldownByPlayer = {}
local pendingAmbushRescues = {}

local function resolveNPCCombatTargetRecord(looter)
    if type(looter) ~= "table" or type(looter.runtime) ~= "table" then return nil end
    local tgt = looter.runtime.combatTarget or looter.runtime.target
    if type(tgt) ~= "table" or tgt.isPlayer == true or tgt.alive == false then return nil end
    if tgt.id ~= nil then
        local reg = PNC.Registry
        if reg and type(reg.Get) == "function" then
            local rec = reg.Get(tgt.id)
            if type(rec) == "table" and rec.alive ~= false then return rec end
        end
        return tgt
    end
    return nil
end

local function emitAmbushConvoBeat(speaker, partner, role, now)
    if type(speaker) ~= "table" or speaker.alive == false then return false end
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not transport or type(transport.Deliver) ~= "function" then return false end
    local text = nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool("semantic.combat.surrender") then
        local selected = dlg.Select("semantic.combat.surrender", {
            actorID = speaker.id,
            roleID = speaker.roleID,
            combatReactionRole = role,
            traits = speaker.traits,
        })
        if type(selected) == "string" and selected ~= "" then
            text = selected
        end
    end
    if not text then return false end
    local ref = "ambush:" .. tostring(speaker.id or "npc") .. ":" .. tostring(role) .. ":" .. tostring(math.floor(now / 1000))
    return (tonumber(transport.Deliver(speaker, now, {
        eventType = "looter_ambush_" .. tostring(role),
        eventRef = ref,
        speechEventID = ref,
        act = "INFORM",
        topic = "looter_ambush_bystander",
        text = text,
        poolID = "semantic.combat.surrender",
        lane = "scene",
        priority = 90,
        witnessRadius = 22,
        ttlMs = 5000,
    })) or 0) > 0
end

local function playerHasFirearmOrWeapon(player)
    if not player then return false, false end
    local ok, item = pcall(function() return player.getPrimaryHandItem and player:getPrimaryHandItem() or nil end)
    if not ok or not item then return false, false end
    local okRanged, ranged = pcall(function() return item.isRanged and item:isRanged() == true end)
    if okRanged and ranged == true then return true, true end
    local okWeap, isWeap = pcall(function() return item.IsWeapon and item:IsWeapon() == true end)
    return okWeap and isWeap == true, false
end

---Pure, testable nerve check for `intimidate` in a bystander ambush.
---Returns: (passed:boolean, playerPower:number, looterPower:number)
function H.EvaluateAmbushIntimidateNerve(player, companions, looters)
    local hasWeapon, hasFirearm = playerHasFirearmOrWeapon(player)
    local playerPower = 1.0 + (hasFirearm and 1.2 or (hasWeapon and 0.5 or 0.0)) + (#(companions or {}) * 1.0)
    local looterPower = 0
    for i = 1, #(looters or {}) do
        local l = looters[i]
        if type(l) == "table" and l.alive ~= false then
            local hp = (type(l.health) == "table" and tonumber(l.health.current)) or 100
            local weight = hp < 55 and 0.6 or 1.0
            looterPower = looterPower + weight
        end
    end
    if looterPower <= 0 then return true, playerPower, 0 end
    return playerPower >= looterPower + 0.5, playerPower, looterPower
end

local function clearLooterCombat(looter)
    if type(looter) ~= "table" then return end
    if type(looter.runtime) == "table" then
        looter.runtime.combatTarget = nil
        looter.runtime.target = nil
        looter.runtime.attackAction = nil
        looter.runtime.inCombatUntil = 0
    end
end

local function pumpPendingAmbushRescues(player, playerKey, now)
    local entry = pendingAmbushRescues[playerKey]
    if type(entry) ~= "table" then return end
    if now >= (tonumber(entry.expiresAt) or 0) then
        pendingAmbushRescues[playerKey] = nil
        return
    end
    local victim = entry.victim
    if type(victim) ~= "table" or victim.alive == false then
        pendingAmbushRescues[playerKey] = nil
        return
    end
    local anyThreatAlive = false
    for i = 1, #(entry.looters or {}) do
        local l = entry.looters[i]
        if type(l) == "table" and l.alive ~= false
            and not (type(l.fleeState) == "table" and l.fleeState.active == true)
        then
            anyThreatAlive = true
            break
        end
    end
    if not anyThreatAlive then
        pendingAmbushRescues[playerKey] = nil
        emitAmbushConvoBeat(victim, player, "ambush_neutral_rescued_thanks", now)
    end
end

local function pumpBystanderAmbushEncounter(player, playerKey, at, now)
    pumpPendingAmbushRescues(player, playerKey, now)
    local nextAllowed = tonumber(bystanderAmbushCooldownByPlayer[playerKey]) or 0
    if now < nextAllowed then return end
    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if not sessionSvc or type(sessionSvc.StartEncounter) ~= "function" then return end
    local spatial = PNC.SpatialIndex
    if not spatial or type(spatial.QueryNPCs) ~= "function" then return end
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    local pz = player and player.getZ and tonumber(player:getZ()) or 0
    if not px or not py then return end

    local nearby = spatial.QueryNPCs(px, py, 16) or {}
    local foundLooter, foundVictim = nil, nil
    local nearbyLooters, nearbyCompanions = {}, {}
    local uname = player and player.getUsername and tostring(player:getUsername() or "") or playerKey
    for i = 1, #nearby do
        local rec = nearby[i]
        if type(rec) == "table" and rec.alive ~= false
            and math.abs((tonumber(rec.z) or 0) - pz) < 1.0
        then
            if type(Tolls.IsLooterRecord) == "function" and Tolls.IsLooterRecord(rec) == true then
                nearbyLooters[#nearbyLooters + 1] = rec
                if not foundLooter then
                    local provoked = (type(rec.hostility) == "table" and rec.hostility.provokedByPlayer == true)
                        or (type(rec.runtime) == "table" and rec.runtime.provokedByPlayer == true)
                    if not provoked then
                        local victim = resolveNPCCombatTargetRecord(rec)
                        if victim and not Tolls.IsLooterRecord(victim) then
                            foundLooter, foundVictim = rec, victim
                        end
                    end
                end
            elseif rec.recruited == true or (uname ~= "" and tostring(rec.ownerUsername or "") == uname) then
                nearbyCompanions[#nearbyCompanions + 1] = rec
            end
        end
    end
    if not foundLooter or not foundVictim then return end

    bystanderAmbushCooldownByPlayer[playerKey] = now + 45000
    local looterFid = (Factions and type(Factions.GetFactionID) == "function"
        and Factions.GetFactionID(foundLooter)) or foundLooter.factionID or foundLooter.factionId
    local squadLooters = {}
    for i = 1, #nearbyLooters do
        local lr = nearbyLooters[i]
        local fid = (Factions and type(Factions.GetFactionID) == "function"
            and Factions.GetFactionID(lr)) or lr.factionID or lr.factionId
        if not looterFid or not fid or tostring(fid) == tostring(looterFid) then
            squadLooters[#squadLooters + 1] = lr
        end
    end
    if #squadLooters == 0 then squadLooters[1] = foundLooter end

    local choiceMade = false
    local sessionID = "ambush_bystander:" .. tostring(foundLooter.id) .. ":" .. tostring(math.floor(now / 1000))
    sessionSvc.StartEncounter({
        id = sessionID,
        storyID = "convo.faction.looter_ambush_bystander",
        topic = "looter_ambush_bystander",
        subject = "AMBUSH",
        urgent = true,
        maxTurns = 4,
        participants = { foundVictim, foundLooter, { id = playerKey, name = uname, isPlayer = true, actor = player } },
        now = now,
        hooks = {
            onChoice = function(_, choice)
                choiceMade = true
                local cid = tostring(type(choice) == "table" and choice.id or choice or "")
                if cid == "help_neutral" then
                    for i = 1, #squadLooters do
                        local lr = squadLooters[i]
                        lr.hostility = lr.hostility or {}
                        lr.hostility.provokedByPlayer = true
                        lr.runtime = lr.runtime or {}
                        lr.runtime.provokedByPlayer = true
                    end
                    pendingAmbushRescues[playerKey] = {
                        victim = foundVictim,
                        looters = squadLooters,
                        expiresAt = now + 90000,
                    }
                    if PNC.Relationships and type(PNC.Relationships.ApplyConversationEffect) == "function" then
                        pcall(PNC.Relationships.ApplyConversationEffect, tostring(foundVictim.id), playerKey, {
                            interactionType = "helped_in_ambush",
                            approval = 15,
                            trust = 10,
                            worldAgeHours = at,
                        })
                    end
                elseif cid == "intimidate" then
                    local nervePassed = H.EvaluateAmbushIntimidateNerve(player, nearbyCompanions, squadLooters)
                    if nervePassed then
                        if looterFid and Factions and type(Factions.PacifyForPlayer) == "function" then
                            pcall(Factions.PacifyForPlayer, looterFid, playerKey, {
                                worldAgeHours = at,
                                durationHours = 2,
                                reason = "ambush_intimidated_backoff",
                            })
                        end
                        for i = 1, #squadLooters do
                            local lr = squadLooters[i]
                            clearLooterCombat(lr)
                            if PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
                                pcall(PNC.BehaviorFlee.StartFlee, lr, {
                                    threatX = px,
                                    threatY = py,
                                    reason = "intimidated",
                                }, now)
                            end
                        end
                        clearLooterCombat(foundVictim)
                        emitAmbushConvoBeat(foundLooter, player, "ambush_looter_intimidate_backoff", now)
                        if PNC.Relationships and type(PNC.Relationships.ApplyConversationEffect) == "function" then
                            pcall(PNC.Relationships.ApplyConversationEffect, tostring(foundVictim.id), playerKey, {
                                interactionType = "helped_in_ambush",
                                approval = 20,
                                trust = 15,
                                worldAgeHours = at,
                            })
                        end
                        local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                        if beats and type(beats.SchedulePacedStep) == "function" then
                            beats.SchedulePacedStep({
                                tag = "ambush_rescue",
                                threadID = sessionID,
                                dueAt = now + 1800,
                                speaker = foundVictim,
                                addressee = player,
                                allowInCombat = true,
                                deliver = function(_, _, fireNow)
                                    return emitAmbushConvoBeat(foundVictim, player, "ambush_neutral_rescued_thanks", fireNow)
                                end,
                            })
                        end
                    else
                        for i = 1, #squadLooters do
                            local lr = squadLooters[i]
                            lr.hostility = lr.hostility or {}
                            lr.hostility.provokedByPlayer = true
                            lr.runtime = lr.runtime or {}
                            lr.runtime.provokedByPlayer = true
                        end
                    end
                elseif cid == "stay_out" then
                    if looterFid and Factions and type(Factions.PacifyForPlayer) == "function" then
                        pcall(Factions.PacifyForPlayer, looterFid, playerKey, {
                            worldAgeHours = at,
                            durationHours = 2,
                            reason = "bystander_stayed_out",
                        })
                    end
                    if PNC.Relationships and type(PNC.Relationships.ApplyConversationEffect) == "function" then
                        pcall(PNC.Relationships.ApplyConversationEffect, tostring(foundVictim.id), playerKey, {
                            interactionType = "abandoned_in_ambush",
                            approval = -5,
                            trust = -5,
                            worldAgeHours = at,
                        })
                    end
                    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                    if beats and type(beats.SchedulePacedStep) == "function" then
                        beats.SchedulePacedStep({
                            tag = "ambush_betrayal",
                            threadID = sessionID,
                            dueAt = now + 1400,
                            speaker = foundVictim,
                            addressee = player,
                            allowInCombat = true,
                            deliver = function(_, _, fireNow)
                                return emitAmbushConvoBeat(foundVictim, player, "ambush_neutral_betrayed", fireNow)
                            end,
                        })
                    end
                end
            end,
        },
    })

    -- Staggered 3-way opening: looter warns bystander at +1.6s, optional companion chimes in at +3.2s.
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.SchedulePacedStep) == "function" then
        beats.SchedulePacedStep({
            tag = "ambush_warn",
            threadID = sessionID,
            dueAt = now + 1600,
            speaker = foundLooter,
            addressee = player,
            allowInCombat = true,
            deliver = function(_, _, fireNow)
                if choiceMade then return false end
                return emitAmbushConvoBeat(foundLooter, player, "ambush_looter_warn_bystander", fireNow)
            end,
        })
        local comp = nearbyCompanions[1]
        if comp then
            beats.SchedulePacedStep({
                tag = "ambush_chime",
                threadID = sessionID,
                dueAt = now + 3200,
                speaker = comp,
                addressee = player,
                allowInCombat = true,
                deliver = function(_, _, fireNow)
                    if choiceMade then return false end
                    return emitAmbushConvoBeat(comp, player, "ambush_companion_chime", fireNow)
                end,
            })
        end
    end
end


H.pumpPendingAmbushRescues = pumpPendingAmbushRescues
H.pumpBystanderAmbushEncounter = pumpBystanderAmbushEncounter
