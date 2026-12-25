if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Tolls = PNC.FactionTolls
local H = PNC.FactionTollServiceInternal
local Core, Const, Factions, Communities, EntityRef =
    PNC.Core, PNC.Const, PNC.Factions, PNC.Communities, PNC.EntityRef
local FLEE_MIN_ORIGIN_MOVE_SQ = 6 * 6
local FLEE_FALLBACK_ORIGIN_SQ = 12 * 12
local FLEE_MIN_ELAPSED_MS = 1500
local FLEE_MIN_LEADER_DIST = 12
local FLEE_DELTA_BEYOND_INITIAL = 5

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


H.hasPlayerFledStandoff = hasPlayerFledStandoff
H.settledCommunityPerceivesPlayer = settledCommunityPerceivesPlayer
H.pickSquadmateForBanter = pickSquadmateForBanter
H.selectBanterRoleForPlayer = selectBanterRoleForPlayer
H.hasImmediateZombieDanger = hasImmediateZombieDanger
H.pickNearbyCompanionForChime = pickNearbyCompanionForChime
H.pumpPlayerStandoffBanter = pumpPlayerStandoffBanter
H.escalatePlayerDemand = escalatePlayerDemand
