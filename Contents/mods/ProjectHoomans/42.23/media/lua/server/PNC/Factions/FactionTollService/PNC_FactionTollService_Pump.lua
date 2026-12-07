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

local FLEE_ESCALATE_DIST_SQ = 20 * 20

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
    end
    if leader and type(Tolls.ActivateSquadAggro) == "function" then
        Tolls.ActivateSquadAggro(leader, now)
    end
    H.Result(player, true, reason, pending)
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
    table.sort(communities, function(left, right)
        return tostring(left.id) < tostring(right.id)
    end)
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
            local fledOutOfRange = false
            if not timedOut and pending.originX and pending.originY
                and player and player.getX and player.getY
            then
                local dx = (tonumber(player:getX()) or 0) - pending.originX
                local dy = (tonumber(player:getY()) or 0) - pending.originY
                fledOutOfRange = (dx * dx + dy * dy) > FLEE_ESCALATE_DIST_SQ
            end
            if timedOut then
                escalatePlayerDemand(player, key, pending, "toll_timeout_war", "toll_timeout_open", at, now)
            elseif fledOutOfRange then
                escalatePlayerDemand(player, key, pending, "toll_flee_war", "toll_flee_chase_open", at, now)
            end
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

