if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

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

local function setSquadHoldUpStance(leader, armed)
    if type(leader) ~= "table" or not PNC.Equipment or type(PNC.Equipment.ApplyCombatState) ~= "function" then
        return
    end
    local fid = Factions and Factions.GetFactionID and Factions.GetFactionID(leader) or leader.factionID
    local function applyOne(rec)
        local z = PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(rec.id) or nil
        if z then pcall(PNC.Equipment.ApplyCombatState, z, rec, armed == true) end
    end
    applyOne(leader)
    if fid and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function"
        and tonumber(leader.x) and tonumber(leader.y)
    then
        local nearby = PNC.SpatialIndex.QueryNPCs(leader.x, leader.y, 16) or {}
        local count = 0
        for i = 1, #nearby do
            local r = nearby[i]
            if r and r.id ~= leader.id and r.alive ~= false
                and (Factions.GetFactionID(r) or r.factionID) == fid
            then
                applyOne(r)
                count = count + 1
                if count >= 2 then break end
            end
        end
    end
end

local function evaluateIntimidateSuccess(player, leader, demand)
    local playerPower = 0.35
    if demand and demand.playerHasWeapon == true then
        playerPower = playerPower + 0.25
    elseif player and player.getPrimaryHandItem then
        local okW, primary = pcall(player.getPrimaryHandItem, player)
        if okW and primary ~= nil then playerPower = playerPower + 0.25 end
    end
    local px = player and player.getX and tonumber(player:getX()) or (leader and tonumber(leader.x)) or 0
    local py = player and player.getY and tonumber(player:getY()) or (leader and tonumber(leader.y)) or 0
    local companionCount = 0
    local looterCount = 1
    local looterBravery = 0.5
    local fid = leader and (Factions and Factions.GetFactionID and Factions.GetFactionID(leader) or leader.factionID) or nil
    if leader and type(leader.personality) == "table" and leader.personality.bravery ~= nil then
        looterBravery = tonumber(leader.personality.bravery) or 0.5
    end
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        local nearby = PNC.SpatialIndex.QueryNPCs(px, py, 16) or {}
        for i = 1, #nearby do
            local r = nearby[i]
            if r and r.alive ~= false and (not r.health or r.health.state ~= "incapacitated") then
                if r.recruited == true or (r.ownerUsername ~= nil and tostring(r.ownerUsername) ~= "") then
                    companionCount = companionCount + 1
                elseif fid and r.id ~= (leader and leader.id)
                    and (Factions and Factions.GetFactionID and Factions.GetFactionID(r) or r.factionID) == fid
                then
                    looterCount = looterCount + 1
                end
            end
        end
    end
    local oddsBonus = ((1 + companionCount) - looterCount) * 0.14
    local chance = math.max(0.15, math.min(0.90, playerPower + oddsBonus - (looterBravery * 0.30)))
    local roll = (type(ZombRand) == "function" and (ZombRand(1000) / 1000)) or math.random()
    return roll <= chance, chance
end

function H.Result(player, ok, reason, demand, fields)
    local payload = fields or {}
    payload.kind = "result"
    payload.ok = ok == true
    payload.reason = reason
    payload.demandID = demand and demand.id or nil
    payload.factionID = demand and demand.factionID or nil
    payload.factionName = demand and demand.factionName or nil
    payload.communityName =
        demand and demand.communityName or nil
    payload.amount = demand and demand.amount or 0
    H.Send(player, payload)
    return ok, reason
end

function Tolls.HandleResponse(player, args)
    args = type(args) == "table" and args or {}
    local at = H.WorldAgeHours()
    local key = H.PlayerKey(player, at)
    local demand = key
        and Tolls.PendingByPlayerKey[key] or nil
    if not key or not demand
        or args.demandID ~= demand.id
    then
        return H.Result(
            player,
            false,
            "invalid_or_expired_demand",
            demand
        )
    end
    if demand.expiresAt <= at then
        Tolls.PendingByPlayerKey[key] = nil
        return H.Result(player, false, "demand_expired", demand)
    end
    local response = tostring(args.response or "")
    if response == "pay" then
        local needCash = tonumber(demand.amount) or 0
        local needItem = demand.itemFullType
        local paidCash, remaining = true, 0
        if needCash > 0 then
            paidCash, remaining = H.RemoveMoney(player, needCash)
        end
        local paidItem = true
        if paidCash and needItem and needItem ~= "" then
            paidItem = H.RemoveDemandedItem(player, needItem)
        end
        if not paidCash or not paidItem then
            return H.Result(
                player,
                false,
                not paidItem and "missing_demanded_item" or "insufficient_money",
                demand,
                { reopen = true, available = remaining }
            )
        end
        Factions.PacifyForPlayer(
            demand.factionID,
            key,
            {
                worldAgeHours = at,
                durationHours =
                    PAID_PACIFICATION_HOURS,
                reason = "territorial_toll_paid",
            }
        )
        H.ApplyRelationshipOutcome(
            demand,
            key,
            "extortion_complied",
            1,
            -3,
            2,
            at,
            {
                extortion = true,
                compliance = true,
                profitable = true,
            }
        )
        Tolls.PendingByPlayerKey[key] = nil
        local now = Core.Now and Core.Now() or 0
        local leader = demand.leaderNPCID and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(demand.leaderNPCID) or nil
        if leader and type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(leader, player, "toll_paid_open", demand, now)
        end
        setSquadHoldUpStance(leader, false)
        local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
        if transport and type(transport.ExtendSceneLock) == "function" and demand.sceneKey then
            -- Extend existing lock briefly through the post-robbery gloat (~8s), then auto-expire.
            if not transport.ExtendSceneLock(demand.sceneKey, 8000, now)
                and type(Tolls.AcquireTollSceneLock) == "function" and leader
            then
                Tolls.AcquireTollSceneLock(demand.sceneKey, leader, nil, 8000, now)
            end
        elseif type(Tolls.AcquireTollSceneLock) == "function" and demand.sceneKey and leader then
            Tolls.AcquireTollSceneLock(demand.sceneKey, leader, nil, 8000, now)
        end
        if leader then
            local victimFemale = false
            if player and type(player.isFemale) == "function" then
                local okF, fem = pcall(player.isFemale, player)
                victimFemale = okF and fem == true
            end
            Tolls.PostRobberyByPlayerKey = Tolls.PostRobberyByPlayerKey or {}
            Tolls.PostRobberyByPlayerKey[key] = {
                factionID = demand.factionID,
                leaderNPCID = demand.leaderNPCID,
                demand = demand,
                paidAtMs = now,
                victimFemale = victimFemale,
                gloatLeaderSent = false,
                gloatMateSent = false,
                lingerMockSent = false,
                lingerStartedAtMs = nil,
            }
        end
        return H.Result(
            player,
            true,
            "toll_paid",
            demand,
            {
                remaining = remaining,
                itemTaken = demand.itemName,
                pacifiedUntil =
                    at + PAID_PACIFICATION_HOURS,
            }
        )
    end
    if response == "refuse" then
        if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
            PNC.CeasefireService.RevokeCeasefire(key, demand.factionID, "toll_refused")
        end
        local playerFaction =
            Factions.GetDiplomacyFactionForPlayerKey(key)
        if not playerFaction then
            local ensured
            ensured, _, playerFaction =
                Factions.EnsurePlayerDiplomacyFaction(
                    player,
                    { worldAgeHours = at }
                )
            if not ensured then playerFaction = nil end
        end
        if not playerFaction then
            return H.Result(
                player,
                false,
                "player_faction_unavailable",
                demand
            )
        end
        Factions.DeclareWar(
            demand.factionID,
            playerFaction.id,
            {
                worldAgeHours = at,
                reason = "scripted",
                instigatorFactionID = demand.factionID,
            }
        )
        H.ApplyRelationshipOutcome(
            demand,
            key,
            "defied_extortion",
            -15,
            4,
            5,
            at,
            {
                extortion = true,
                defiance = true,
                threat = true,
            }
        )
        Tolls.PendingByPlayerKey[key] = nil
        local leader = demand.leaderNPCID and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(demand.leaderNPCID) or nil
        if leader and type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(leader, player, "toll_refused_open", demand, Core.Now and Core.Now() or 0)
        end
        if leader and type(Tolls.ActivateSquadAggro) == "function" then
            Tolls.ActivateSquadAggro(leader, Core.Now and Core.Now() or 0)
        end
        if type(Tolls.ReleaseTollSceneLock) == "function" and demand.sceneKey then
            Tolls.ReleaseTollSceneLock(demand.sceneKey)
        end
        return H.Result(
            player,
            true,
            "toll_refused_war",
            demand
        )
    end
    if response == "intimidate" then
        Tolls.PendingByPlayerKey[key] = nil
        local now = Core.Now and Core.Now() or 0
        local leader = demand.leaderNPCID and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(demand.leaderNPCID) or nil
        local succeeded = args.forceIntimidate ~= nil and (args.forceIntimidate == true)
            or evaluateIntimidateSuccess(player, leader, demand)
        if succeeded then
            Factions.PacifyForPlayer(demand.factionID, key, {
                worldAgeHours = at,
                durationHours = PAID_PACIFICATION_HOURS,
                reason = "toll_intimidated",
            })
            setSquadHoldUpStance(leader, false)
            if leader and type(Tolls.EmitTollConvoBeat) == "function" then
                Tolls.EmitTollConvoBeat(leader, player, "toll_intimidated_open", demand, now)
            end
            if leader and PNC.BehaviorFlee and type(PNC.BehaviorFlee.StartFlee) == "function" then
                local px = player and player.getX and tonumber(player:getX()) or leader.x
                local py = player and player.getY and tonumber(player:getY()) or leader.y
                PNC.BehaviorFlee.StartFlee(leader, { threatX = px, threatY = py, reason = "intimidated" }, now)
            end
            if type(Tolls.ReleaseTollSceneLock) == "function" and demand.sceneKey then
                Tolls.ReleaseTollSceneLock(demand.sceneKey)
            end
            return H.Result(player, true, "toll_intimidated", demand)
        end
        if PNC.CeasefireService and type(PNC.CeasefireService.RevokeCeasefire) == "function" then
            PNC.CeasefireService.RevokeCeasefire(key, demand.factionID, "toll_intimidate_failed")
        end
        local playerFaction = Factions.GetDiplomacyFactionForPlayerKey(key)
        if not playerFaction and Factions.EnsurePlayerDiplomacyFaction then
            local ensured, _, createdFac = Factions.EnsurePlayerDiplomacyFaction(player, { worldAgeHours = at })
            if ensured then playerFaction = createdFac end
        end
        if playerFaction and Factions.DeclareWar then
            Factions.DeclareWar(demand.factionID, playerFaction.id, {
                worldAgeHours = at,
                reason = "scripted",
                instigatorFactionID = demand.factionID,
            })
        end
        if leader and type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(leader, player, "toll_intimidate_fail_open", demand, now)
        end
        if leader and type(Tolls.ActivateSquadAggro) == "function" then
            Tolls.ActivateSquadAggro(leader, now)
        end
        if type(Tolls.ReleaseTollSceneLock) == "function" and demand.sceneKey then
            Tolls.ReleaseTollSceneLock(demand.sceneKey)
        end
        return H.Result(player, true, "toll_intimidate_failed_war", demand)
    end
    if response == "leave" then
        if demand.allowLeave == false or demand.isMobile == true then
            return H.Result(player, false, "leave_not_allowed", demand, { reopen = true })
        end
        Tolls.PendingByPlayerKey[key] = nil
        Tolls.InsideByPlayerKey[key] = Tolls.InsideByPlayerKey[key] or {}
        Tolls.InsideByPlayerKey[key][demand.factionID] = true
        local leader = demand.leaderNPCID and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(demand.leaderNPCID) or nil
        setSquadHoldUpStance(leader, false)
        if leader and type(Tolls.EmitTollConvoBeat) == "function" then
            Tolls.EmitTollConvoBeat(leader, player, "toll_leave_open", demand, Core.Now and Core.Now() or 0)
        end
        Tolls.DepartureByPlayerKey[key] = {
            demand = demand,
            expiresAt = at + DEPARTURE_GRACE_HOURS,
        }
        if type(Tolls.ReleaseTollSceneLock) == "function" and demand.sceneKey then
            Tolls.ReleaseTollSceneLock(demand.sceneKey)
        end
        return H.Result(
            player,
            true,
            "toll_deferred",
            demand
        )
    end
    return H.Result(player, false, "invalid_response", demand)
end

return Tolls

