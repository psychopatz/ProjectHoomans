if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.FactionTolls = PNC.FactionTolls or {}
PNC.FactionTollServiceInternal =
    PNC.FactionTollServiceInternal or {}

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local Core = PNC.Core
local Const = PNC.Const
local Factions = PNC.Factions
local Communities = PNC.Communities
local EntityRef = PNC.EntityRef

local PUMP_INTERVAL_MS = 1000
local DEMAND_LIFETIME_HOURS = 0.05
local DEPARTURE_GRACE_HOURS = 0.02
local PAID_PACIFICATION_HOURS = 24

local FLEE_MIN_ORIGIN_MOVE_SQ = 6 * 6
local FLEE_FALLBACK_ORIGIN_SQ = 12 * 12
local FLEE_MIN_ELAPSED_MS = 1500
local FLEE_MIN_LEADER_DIST = 12
local FLEE_DELTA_BEYOND_INITIAL = 5
local LINGER_RADIUS_SQ = 11 * 11
local LINGER_CLEAR_RADIUS_SQ = 18 * 18
local GLOAT_LEADER_DELAY_MS = 3500
local GLOAT_MATE_DELAY_MS = 6000
local LINGER_GRACE_AFTER_PAY_MS = 8000
local LINGER_MOCK_DELAY_MS = 6000
local LINGER_HOSTILE_DELAY_MS = 16000

Tolls.PostRobberyByPlayerKey = Tolls.PostRobberyByPlayerKey or {}

local function hasPlayerFledStandoff(player, pending, leader, now)
    if not player or not pending or not pending.originX or not pending.originY then
        return false
    end
    if not player.getX or not player.getY then return false end
    local px = tonumber(player:getX())
    local py = tonumber(player:getY())
    if not px or not py then return false end
    local odx = px - pending.originX
    local ody = py - pending.originY
    local movedOriginSq = (odx * odx) + (ody * ody)
    -- Player must have actually moved away from where the standoff began
    -- (prevents false positives when starting slightly far or standing still).
    if movedOriginSq < FLEE_MIN_ORIGIN_MOVE_SQ then
        return false
    end
    local createdMs = tonumber(pending.createdAtMs) or 0
    if (now - createdMs) < FLEE_MIN_ELAPSED_MS and movedOriginSq < FLEE_FALLBACK_ORIGIN_SQ then
        return false
    end
    if leader and tonumber(leader.x) and tonumber(leader.y) then
        local ldx = px - tonumber(leader.x)
        local ldy = py - tonumber(leader.y)
        local curLeaderDist = math.sqrt((ldx * ldx) + (ldy * ldy))
        local initDist = tonumber(pending.initialLeaderDist)
        local threshold = initDist
            and math.max(FLEE_MIN_LEADER_DIST, initDist + FLEE_DELTA_BEYOND_INITIAL)
            or FLEE_MIN_LEADER_DIST
        return curLeaderDist >= threshold
    end
    return movedOriginSq >= FLEE_FALLBACK_ORIGIN_SQ
end

local function settledCommunityPerceivesPlayer(community, player)
    if type(Tolls.CanLooterPerceiveTarget) ~= "function" then
        return true
    end
    local fid = community and community.factionID
    if not fid then return true end
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    local candidates = nil
    if px and py and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        candidates = PNC.SpatialIndex.QueryNPCs(px, py, 24)
    elseif PNC.Registry and type(PNC.Registry.List) == "function" then
        candidates = PNC.Registry.List()
    elseif PNC.Registry and type(PNC.Registry.ForEachLive) == "function" then
        candidates = {}
        PNC.Registry.ForEachLive(function(r)
            candidates[#candidates + 1] = r
        end)
    end
    if type(candidates) ~= "table" or #candidates == 0 then
        return true
    end
    local liveGuardsFound = 0
    for i = 1, #candidates do
        local rec = candidates[i]
        if type(rec) == "table" and rec.alive ~= false
            and Factions and type(Factions.GetFactionID) == "function"
            and Factions.GetFactionID(rec) == fid
        then
            liveGuardsFound = liveGuardsFound + 1
            if Tolls.CanLooterPerceiveTarget(rec, player) == true then
                return true
            end
        end
    end
    -- If no live guards are spawned for this community, fall back to territory-entry trigger.
    return liveGuardsFound == 0
end

local function pickSquadmateForBanter(leader, excludeID)
    if type(leader) ~= "table" or not leader.factionID then return nil end
    local fid = tostring(leader.factionID)
    local lx = tonumber(leader.x)
    local ly = tonumber(leader.y)
    local candidates = nil
    if lx and ly and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        candidates = PNC.SpatialIndex.QueryNPCs(lx, ly, 16)
    elseif PNC.Registry and type(PNC.Registry.ForEachLive) == "function" then
        candidates = {}
        PNC.Registry.ForEachLive(function(r) candidates[#candidates + 1] = r end)
    end
    if type(candidates) ~= "table" then return nil end
    for i = 1, #candidates do
        local r = candidates[i]
        if type(r) == "table" and r.alive ~= false
            and tostring(r.id or "") ~= tostring(leader.id or "")
            and tostring(r.id or "") ~= tostring(excludeID or "")
            and Factions and type(Factions.GetFactionID) == "function"
            and tostring(Factions.GetFactionID(r) or "") == fid
        then
            local dx = (tonumber(r.x) or 0) - (lx or 0)
            local dy = (tonumber(r.y) or 0) - (ly or 0)
            if (dx * dx + dy * dy) <= (16 * 16) then
                return r
            end
        end
    end
    return nil
end

local function selectBanterRoleForPlayer(player, pending)
    if player and player.getBodyDamage then
        local okBd, bd = pcall(player.getBodyDamage, player)
        if okBd and bd then
            local okHp, hp = pcall(bd.getOverallBodyHealth, bd)
            if okHp and tonumber(hp) and tonumber(hp) < 75 then
                return "toll_banter_injured"
            end
        end
    end
    if pending and pending.itemName and tostring(pending.itemName) ~= "" then
        return "toll_banter_item"
    end
    if pending and pending.canAfford == false then
        return "toll_banter_broke"
    end
    if player and player.getPrimaryHandItem then
        local okW, primary = pcall(player.getPrimaryHandItem, player)
        if okW and primary ~= nil then
            return "toll_banter_armed"
        end
    end
    return "toll_banter_cash"
end

local function hasImmediateZombieDanger(record, radius)
    if type(record) ~= "table" then return false end
    if PNC.Perception and type(PNC.Perception.FindImmediateZombieThreat) == "function" then
        local zThreat = PNC.Perception.FindImmediateZombieThreat(record, tonumber(radius) or 4.5)
        if zThreat ~= nil then return true end
    end
    return false
end

local function pickNearbyCompanionForChime(player)
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    if not px or not py then return nil end
    local candidates = nil
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        candidates = PNC.SpatialIndex.QueryNPCs(px, py, 14)
    elseif PNC.Registry and type(PNC.Registry.ForEachLive) == "function" then
        candidates = {}
        PNC.Registry.ForEachLive(function(r) candidates[#candidates + 1] = r end)
    end
    if type(candidates) ~= "table" then return nil end
    for i = 1, #candidates do
        local r = candidates[i]
        if type(r) == "table" and r.alive ~= false
            and (not r.health or r.health.state ~= "incapacitated")
            and (r.recruited == true or (r.ownerUsername ~= nil and tostring(r.ownerUsername) ~= ""))
        then
            local dx = (tonumber(r.x) or 0) - px
            local dy = (tonumber(r.y) or 0) - py
            if (dx * dx + dy * dy) <= (14 * 14) then
                return r
            end
        end
    end
    return nil
end

local function pumpPlayerStandoffBanter(player, pending, now)
    if type(pending) ~= "table" or type(Tolls.EmitTollConvoBeat) ~= "function" then
        return
    end
    local createdMs = tonumber(pending.createdAtMs)
    local expiresMs = tonumber(pending.expiresAtMs)
    if not createdMs or not expiresMs or expiresMs <= createdMs then return end
    local elapsed = now - createdMs
    local remaining = expiresMs - now
    local leader = pending.leaderNPCID and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(pending.leaderNPCID) or nil
    if not leader or leader.alive == false then return end

    -- 0. Nearby companion trait-driven chime-in (~8s in).
    if elapsed >= 8000 and not pending._companionChimeSent then
        pending._companionChimeSent = true
        local comp = pickNearbyCompanionForChime(player)
        if comp then
            local bravery = type(comp.personality) == "table" and tonumber(comp.personality.bravery) or 0.5
            local cRole = bravery >= 0.60 and "toll_companion_brave_chime" or "toll_companion_cautious_chime"
            Tolls.EmitTollConvoBeat(comp, player, cRole, pending, now)
        end
    end

    -- 1. Squadmate banter (~20s in, or ~5s on short test timeouts).
    local banter1At = (expiresMs - createdMs) >= 60000 and 20000 or 5000
    if elapsed >= banter1At and not pending._banter1Sent then
        pending._banter1Sent = true
        local mate = pickSquadmateForBanter(leader, nil)
        if mate then
            pending._banter1ID = mate.id
            Tolls.EmitTollConvoBeat(mate, player, selectBanterRoleForPlayer(player, pending), pending, now)
        end
    end

    -- 2. Leader mid-countdown warning (~50s in on 2m window, or <=13s left on short windows).
    local midTrigger = ((expiresMs - createdMs) >= 60000 and elapsed >= 50000)
        or (remaining <= 13000 and remaining > 7000)
    if midTrigger and not pending._countdownMidSent then
        pending._countdownMidSent = true
        Tolls.EmitTollConvoBeat(leader, player, "toll_countdown_mid", pending, now)
    end

    -- 3. Second squadmate chime-in (~75s in on 2m window, or <=9.5s left).
    local banter2Trigger = ((expiresMs - createdMs) >= 60000 and elapsed >= 75000)
        or (remaining <= 9500 and remaining > 6500)
    if banter2Trigger and not pending._banter2Sent then
        pending._banter2Sent = true
        local mate2 = pickSquadmateForBanter(leader, pending._banter1ID)
        if mate2 then
            local role2 = pending.canAfford == false and "toll_banter_broke" or "toll_banter_cash"
            Tolls.EmitTollConvoBeat(mate2, player, role2, pending, now)
        end
    end

    -- 4. Leader final countdown (~15s left on 2m window, or <=6.5s left).
    local finalWindow = (expiresMs - createdMs) >= 60000 and 15000 or 6500
    if remaining <= finalWindow and remaining > 0 and not pending._countdownFinalSent then
        pending._countdownFinalSent = true
        Tolls.EmitTollConvoBeat(leader, player, "toll_countdown_final", pending, now)
    end
end

local function escalatePlayerDemand(player, key, pending, reason, beatRole, at, now)
    Tolls.PendingByPlayerKey[key] = nil
    local previous = Tolls.InsideByPlayerKey[key] or {}
    previous[pending.factionID] = nil
    if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
        PNC.CeasefireService.RevokeCeasefire(key, pending.factionID, reason)
    end
    local diplomacyFaction = Factions.GetDiplomacyFactionForPlayerKey
        and Factions.GetDiplomacyFactionForPlayerKey(key) or nil
    if not diplomacyFaction and Factions.EnsurePlayerDiplomacyFaction then
        local ensured, _, createdFac = Factions.EnsurePlayerDiplomacyFaction(player, { worldAgeHours = at })
        if ensured then diplomacyFaction = createdFac end
    end
    if diplomacyFaction and Factions.DeclareWar then
        Factions.DeclareWar(pending.factionID, diplomacyFaction.id, {
            worldAgeHours = at,
            reason = "scripted",
            instigatorFactionID = pending.factionID,
        })
    end
    local leader = pending.leaderNPCID and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(pending.leaderNPCID) or nil
    if leader and type(Tolls.EmitTollConvoBeat) == "function" then
        Tolls.EmitTollConvoBeat(leader, player, beatRole, pending, now)
        if reason == "toll_flee_war" then
            local mate = pickSquadmateForBanter(leader, nil)
            if mate then
                Tolls.EmitTollConvoBeat(mate, player, "toll_flee_chase_mate", pending, now)
            end
        end
    end
    if leader and type(Tolls.ActivateSquadAggro) == "function" then
        Tolls.ActivateSquadAggro(leader, now)
    end
    if type(Tolls.ReleaseTollSceneLock) == "function" and pending and pending.sceneKey then
        Tolls.ReleaseTollSceneLock(pending.sceneKey)
    end
    H.Result(player, true, reason, pending)
end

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

local function pumpPostRobberyAndLinger(player, key, at, now)
    local post = Tolls.PostRobberyByPlayerKey and Tolls.PostRobberyByPlayerKey[key] or nil
    if type(post) ~= "table" then return end
    local leader = post.leaderNPCID and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(post.leaderNPCID) or nil
    if not leader or leader.alive == false
        or (leader.health and leader.health.state == "incapacitated")
    then
        Tolls.PostRobberyByPlayerKey[key] = nil
        return
    end
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    local lx = tonumber(leader.x)
    local ly = tonumber(leader.y)
    if not px or not py or not lx or not ly then
        Tolls.PostRobberyByPlayerKey[key] = nil
        return
    end
    local dx = px - lx
    local dy = py - ly
    local dSq = (dx * dx) + (dy * dy)
    if dSq > LINGER_CLEAR_RADIUS_SQ then
        Tolls.PostRobberyByPlayerKey[key] = nil
        return
    end
    local elapsed = now - (tonumber(post.paidAtMs) or now)
    local beatCtx = {
        amount = post.demand and post.demand.amount or 0,
        itemName = post.demand and post.demand.itemName or "gear",
        victimFemale = post.victimFemale == true,
    }
    if elapsed >= GLOAT_LEADER_DELAY_MS and not post.gloatLeaderSent then
        post.gloatLeaderSent = true
        if type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(leader, player, "toll_gloat_leader", beatCtx, now)
        end
    end
    if elapsed >= GLOAT_MATE_DELAY_MS and not post.gloatMateSent then
        post.gloatMateSent = true
        local mate = pickSquadmateForBanter(leader, nil)
        if mate and type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(mate, player, "toll_gloat_mate", beatCtx, now)
        end
    end
    if elapsed < LINGER_GRACE_AFTER_PAY_MS then return end
    if dSq <= LINGER_RADIUS_SQ then
        if not post.lingerStartedAtMs then
            post.lingerStartedAtMs = now
        end
        local lingerElapsed = now - post.lingerStartedAtMs
        if lingerElapsed >= LINGER_MOCK_DELAY_MS and not post.lingerMockSent then
            post.lingerMockSent = true
            if type(Tolls.EmitTollConvoBeat) == "function" then
                Tolls.EmitTollConvoBeat(leader, player, "toll_linger_mock_open", beatCtx, now)
                local mate = pickSquadmateForBanter(leader, nil)
                if mate then
                    Tolls.EmitTollConvoBeat(mate, player, "toll_linger_mock_mate", beatCtx, now)
                end
            end
        elseif lingerElapsed >= LINGER_HOSTILE_DELAY_MS then
            Tolls.PostRobberyByPlayerKey[key] = nil
            if Factions and type(Factions.ClearPlayerPacification) == "function" then
                pcall(Factions.ClearPlayerPacification, post.factionID, key)
            end
            escalatePlayerDemand(
                player,
                key,
                post.demand or { factionID = post.factionID, leaderNPCID = post.leaderNPCID },
                "toll_linger_war",
                "toll_linger_hostile_open",
                at,
                now
            )
        end
    else
        post.lingerStartedAtMs = nil
    end
end

local function compareSortEntry1(left, right)
    return tostring(left.id) < tostring(right.id)
end

function Tolls.Pump(now)
    now = tonumber(now) or (Core.Now and Core.Now()) or 0
    if Tolls.LastPumpAt
        and now - Tolls.LastPumpAt < PUMP_INTERVAL_MS
    then
        return 0
    end
    Tolls.LastPumpAt = now
    local at = H.WorldAgeHours()
    if type(Tolls.PumpActiveStandoffs) == "function" then
        Tolls.PumpActiveStandoffs(now, at)
    end
    local communitiesApi = PNC.Communities or Communities
    local communities = communitiesApi
        and communitiesApi.List and communitiesApi.List() or {}
    PC_Util.sort(communities, compareSortEntry1)
    local created = 0
    local mobileInsideByPlayer = {}
    if type(Tolls.PumpMobileAndNPCEncounters) == "function" then
        created = created + (tonumber(Tolls.PumpMobileAndNPCEncounters(now, at, mobileInsideByPlayer)) or 0)
    end
    if not Core.ForEachPlayer then return created end
    Core.ForEachPlayer(function(player)
        local key = H.PlayerKey(player, at)
        if not key then return end
        local pending = Tolls.PendingByPlayerKey[key]
        if pending then
            local timedOut = (pending.expiresAtMs ~= nil and now >= pending.expiresAtMs)
                or (pending.expiresAt ~= nil and pending.expiresAt <= at)
            local leader = pending.leaderNPCID and PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(pending.leaderNPCID) or nil
            local fledOutOfRange = (not timedOut) and hasPlayerFledStandoff(player, pending, leader, now)
            if timedOut then
                escalatePlayerDemand(player, key, pending, "toll_timeout_war", "toll_timeout_open", at, now)
            elseif fledOutOfRange then
                escalatePlayerDemand(player, key, pending, "toll_flee_war", "toll_flee_chase_open", at, now)
            elseif leader and hasImmediateZombieDanger(leader, 4.0) then
                -- Zombies right on top of the looter: break standoff cleanly WITHOUT declaring human war.
                Tolls.PendingByPlayerKey[key] = nil
                if type(Tolls.EmitTollConvoBeat) == "function" then
                    Tolls.EmitTollConvoBeat(leader, player, "toll_zombie_interrupt_open", pending, now)
                end
                if type(Tolls.ReleaseTollSceneLock) == "function" and pending.sceneKey then
                    Tolls.ReleaseTollSceneLock(pending.sceneKey)
                end
                H.Result(player, true, "toll_interrupted_by_zombies", pending)
            else
                pumpPlayerStandoffBanter(player, pending, now)
            end
        else
            pumpBystanderAmbushEncounter(player, key, at, now)
            pumpPostRobberyAndLinger(player, key, at, now)
        end
        local previous =
            Tolls.InsideByPlayerKey[key] or {}
        local current = {}
        for mobileFid, active in pairs(mobileInsideByPlayer[key] or {}) do
            if active == true then current[mobileFid] = true end
        end
        local playerFaction =
            Factions.GetDiplomacyFactionForPlayerKey(key)
        for _, community in ipairs(communities) do
            local faction = Factions.Registry.byID[
                community.factionID
            ]
            if not current[community.factionID]
                and H.Eligible(
                    faction,
                    playerFaction,
                    key,
                    at
                )
                and H.Inside(community, player)
                and settledCommunityPerceivesPlayer(community, player)
            then
                current[community.factionID] = true
                if not previous[community.factionID]
                    and H.CreateDemand(
                        player,
                        key,
                        faction,
                        community,
                        at
                    )
                then
                    created = created + 1
                end
            end
        end
        local departure =
            Tolls.DepartureByPlayerKey[key]
        if departure then
            local demand = departure.demand
            if not demand
                or not current[demand.factionID]
            then
                Tolls.DepartureByPlayerKey[key] = nil
            elseif departure.expiresAt <= at then
                if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
                    PNC.CeasefireService.RevokeCeasefire(key, demand.factionID, "toll_departure_ignored")
                end
                local diplomacyFaction =
                    Factions.GetDiplomacyFactionForPlayerKey(
                        key
                    )
                if diplomacyFaction then
                    Factions.DeclareWar(
                        demand.factionID,
                        diplomacyFaction.id,
                        {
                            worldAgeHours = at,
                            reason = "scripted",
                            instigatorFactionID =
                                demand.factionID,
                        }
                    )
                    H.ApplyRelationshipOutcome(
                        demand,
                        key,
                        "ignored_extortion_warning",
                        -18,
                        2,
                        5,
                        at,
                        {
                            extortion = true,
                            defiance = true,
                            trespass = true,
                        }
                    )
                    H.Result(
                        player,
                        true,
                        "toll_departure_ignored_war",
                        demand
                    )
                end
                Tolls.DepartureByPlayerKey[key] = nil
            end
        end
        Tolls.InsideByPlayerKey[key] = current
    end)
    return created
end

return Tolls

