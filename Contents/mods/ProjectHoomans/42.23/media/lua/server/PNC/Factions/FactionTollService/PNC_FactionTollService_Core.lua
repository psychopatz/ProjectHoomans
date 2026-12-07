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
local DEMAND_LIFETIME_HOURS = 0.25
local DEPARTURE_GRACE_HOURS = 0.04
local PAID_PACIFICATION_HOURS = 24

Tolls.PendingByPlayerKey =
    Tolls.PendingByPlayerKey or {}
Tolls.InsideByPlayerKey =
    Tolls.InsideByPlayerKey or {}
Tolls.DepartureByPlayerKey =
    Tolls.DepartureByPlayerKey or {}
Tolls.LastPumpAt = Tolls.LastPumpAt or nil

local PUMP_INTERVAL_MS = 1000
local DEMAND_LIFETIME_HOURS = 0.25
local DEPARTURE_GRACE_HOURS = 0.04
local PAID_PACIFICATION_HOURS = 24

function H.WorldAgeHours()
    local gameTime = getGameTime and getGameTime() or nil
    return gameTime and gameTime.getWorldAgeHours
        and math.max(
            0,
            tonumber(gameTime:getWorldAgeHours()) or 0
        ) or 0
end

function H.PlayerKey(player, at)
    if not player or not PNC.PlayerCharacters
        or not PNC.PlayerCharacters.GetEntityKey
    then
        return nil
    end
    return PNC.PlayerCharacters.GetEntityKey(player, {
        callback = "faction_toll",
        worldAgeHours = at,
    })
end

function H.Send(player, payload)
    return PNC.Network
        and PNC.Network.SendToPlayer
        and PNC.Network.SendToPlayer(
            player,
            Const.CMD_FACTION_TOLL,
            payload
        ) or false
end

function H.Inside(community, player)
    if PNC.Perception and type(PNC.Perception.IsInsideCommunityTerritory) == "function" then
        return PNC.Perception.IsInsideCommunityTerritory(community, player) == true
    end
    return community and community.status == "active"
        and player and player.getX and player.getY
        and PNC.CommunityMath
        and PNC.CommunityMath.IsInsideHomeArea
        and PNC.CommunityMath.IsInsideHomeArea(
            community,
            player:getX(),
            player:getY(),
            player.getZ and player:getZ() or 0
        ) == true
end

function H.DemandAmount(community)
    local population = math.max(
        1,
        math.floor(
            tonumber(community.currentPopulation) or 1
        )
    )
    return math.max(10, math.min(50, 8 + population * 2))
end

function H.Eligible(faction, playerFaction, key, at)
    local tollFaction = (Factions.IsLooterTollFaction
        and Factions.IsLooterTollFaction(faction))
        or Factions.IsTerritorialTollFaction(faction)
    if not faction
        or faction.status ~= "active"
        or not tollFaction
        or playerFaction and playerFaction.id == faction.id
    then
        return false
    end
    if playerFaction and (
        Factions.AreAtWar(faction.id, playerFaction.id)
        or Factions.AreAllied(faction.id, playerFaction.id)
    ) then
        return false
    end
    return not Factions.GetPlayerPacification(
        faction.id,
        key,
        at
    )
end

local DEMAND_TIMEOUT_MS = 120000

function H.CreateDemand(
    player,
    key,
    faction,
    community,
    at
)
    if Tolls.PendingByPlayerKey[key] then return false end
    local now = Core and Core.Now and tonumber(Core.Now()) or 0
    local baseAmount = H.DemandAmount(community)
    local tribute = type(H.InspectTargetTribute) == "function"
        and H.InspectTargetTribute(player, baseAmount) or {
            mode = "cash_only",
            cashAmount = baseAmount,
        }
    local leaderNPCID = community and community.leaderId
        or (type(H.RepresentativeNPCID) == "function" and H.RepresentativeNPCID(faction.id))
        or nil
    local demandAmount = tonumber(tribute.cashAmount or baseAmount) or 0
    local cashAvailable = tonumber(tribute.cashAvailable) or 0
    local hasDemandedItem = (not tribute.itemFullType) or tostring(tribute.itemFullType) ~= ""
    local canAfford = (demandAmount <= 0 or cashAvailable >= demandAmount) and hasDemandedItem
    local playerHasWeapon = false
    if player and player.getPrimaryHandItem then
        local okW, primary = pcall(player.getPrimaryHandItem, player)
        if okW and primary ~= nil then
            playerHasWeapon = true
        end
    end
    local isMobile = community and community.mobile == true
    local allowLeave = not isMobile
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    local initialLeaderDist = nil
    local leaderRec = leaderNPCID and PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(leaderNPCID) or nil
    if px and py and leaderRec and tonumber(leaderRec.x) and tonumber(leaderRec.y) then
        local dx = px - tonumber(leaderRec.x)
        local dy = py - tonumber(leaderRec.y)
        initialLeaderDist = math.sqrt(dx * dx + dy * dy)
    end
    local demand = {
        id = table.concat({
            faction.id,
            key,
            tostring(math.floor(at * 1000)),
        }, "|"),
        playerKey = key,
        factionID = faction.id,
        factionName = faction.name,
        communityID = community.id,
        communityName = community.name,
        leaderNPCID = leaderNPCID,
        isMobile = isMobile,
        allowLeave = allowLeave,
        amount = demandAmount,
        cashAvailable = cashAvailable,
        canAfford = canAfford,
        canIntimidate = true,
        playerHasWeapon = playerHasWeapon,
        tributeMode = tribute.mode or "cash_only",
        itemFullType = tribute.itemFullType,
        itemName = tribute.itemName,
        itemValue = tribute.itemValue or 0,
        storyID = "convo.faction.looter_toll",
        createdAt = at,
        expiresAt = at + DEMAND_LIFETIME_HOURS,
        createdAtMs = now,
        expiresAtMs = now + DEMAND_TIMEOUT_MS,
        originX = px,
        originY = py,
        initialLeaderDist = initialLeaderDist,
    }
    Tolls.PendingByPlayerKey[key] = demand
    H.Send(player, {
        kind = "demand",
        demandID = demand.id,
        factionID = demand.factionID,
        factionName = demand.factionName,
        communityID = demand.communityID,
        communityName = demand.communityName,
        leaderNPCID = demand.leaderNPCID,
        isMobile = demand.isMobile,
        allowLeave = demand.allowLeave,
        timeoutMs = DEMAND_TIMEOUT_MS,
        amount = demand.amount,
        cashAvailable = demand.cashAvailable,
        canAfford = demand.canAfford,
        canIntimidate = demand.canIntimidate,
        playerHasWeapon = demand.playerHasWeapon,
        tributeMode = demand.tributeMode,
        itemFullType = demand.itemFullType,
        itemName = demand.itemName,
        itemValue = demand.itemValue,
        storyID = demand.storyID,
        tokens = {
            ["slot.toll.amount"] = tostring(demand.amount or 0),
            ["slot.item.name"] = tostring(demand.itemName or "gear"),
        },
    })
    return true
end

return Tolls

