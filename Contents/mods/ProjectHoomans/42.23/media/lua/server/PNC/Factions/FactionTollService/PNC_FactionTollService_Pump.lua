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


require "PNC/Factions/FactionTollService/PNC_FactionTollService_Pump_Banter"
require "PNC/Factions/FactionTollService/PNC_FactionTollService_Pump_Ambush"

local hasPlayerFledStandoff, settledCommunityPerceivesPlayer, pickSquadmateForBanter, hasImmediateZombieDanger =
    H.hasPlayerFledStandoff, H.settledCommunityPerceivesPlayer, H.pickSquadmateForBanter, H.hasImmediateZombieDanger
local pumpPlayerStandoffBanter, escalatePlayerDemand, pumpPendingAmbushRescues, pumpBystanderAmbushEncounter =
    H.pumpPlayerStandoffBanter, H.escalatePlayerDemand, H.pumpPendingAmbushRescues, H.pumpBystanderAmbushEncounter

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

