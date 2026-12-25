-- Authoritative colonist departure composition root.
-- Context and policy helpers load before departure execution and the pump.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ColonistDeparture = PNC.ColonistDeparture or {}

local Service = PNC.ColonistDeparture
Service.Internal = Service.Internal or {}

-- [folded: PNC_ColonistDepartureService_Core.lua]
do
PNC = PNC or {}
PNC.ColonistDeparture = PNC.ColonistDeparture or {}

local Service = PNC.ColonistDeparture
local Core = PNC.Core
local Const = PNC.Const
local FactionConstants = PNC.FactionConstants
local Factions = PNC.Factions
local Registry = PNC.Registry
local Relationships = PNC.Relationships
local Graph = PNC.RelationshipGraph
local Policy = PNC.ColonistDeparturePolicy
local EntityRef = PNC.EntityRef
local PlayerCharacters = PNC.PlayerCharacters
local Mobile = PNC.MobileGroupDirector
local MobileInternal = PNC.MobileGroupDirectorInternal
local Resolver = PNC.CommunitySiteResolver

Service.PUMP_INTERVAL_HOURS = 1
Service.DEFAULT_PUMP_BUDGET = 8
Service.MANUAL_PENALTY_APPROVAL = -50
Service.MANUAL_PENALTY_RESPECT = -50

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback) or 0
    end
    return value
end

local function worldAge(value)
    value = tonumber(value)
    if value and value == value
        and value ~= math.huge and value ~= -math.huge
    then
        return math.max(0, value)
    end
    local time = getGameTime and getGameTime() or nil
    return time and time.getWorldAgeHours
        and math.max(0, tonumber(time:getWorldAgeHours()) or 0) or 0
end

local function markDirty(record, reason)
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, reason or "colonist_departure")
    end
end

local function log(message)
    if Core and Core.LogInfo then
        Core.LogInfo("[PNC ColonistDeparture] " .. tostring(message))
    end
end

local function playerKeyFor(player, at)
    local key
    local ok
    if not player then return nil end
    if PlayerCharacters and PlayerCharacters.GetEntityKey then
        ok, key = pcall(
            PlayerCharacters.GetEntityKey,
            player,
            { callback = "colonist_departure", worldAgeHours = at }
        )
        if ok and key and tostring(key) ~= "" then
            return tostring(key)
        end
    end
    local findKey = Factions and Factions.FindPlayerKey
    if findKey then
        ok, key = pcall(
            findKey,
            player,
            "colonist_departure"
        )
        if ok and key and tostring(key) ~= "" then
            return tostring(key)
        end
    end
    return nil
end

local function relationshipFor(record, playerKey)
    if not Relationships or not Relationships.Get then return nil end
    return Relationships.Get(record.id, playerKey)
end

function Service.Evaluate(record, relationship, context)
    if not Policy or not Policy.Evaluate then return nil end
    local personality = Graph and Graph.ResolveNPCPersonality
        and Graph.ResolveNPCPersonality(record) or {}
    return Policy.Evaluate(
        relationship and relationship.approval,
        relationship and relationship.respect,
        personality,
        context
    )
end

function Service.GetPreview(record, relationship)
    local evaluation = Service.Evaluate(record, relationship)
    return Policy and Policy.CopyPreview
        and Policy.CopyPreview(evaluation) or evaluation
end

local function sourceFaction(record)
    local factionID = record and record.affiliation
        and record.affiliation.factionID or nil
    local faction = factionID and Factions and Factions.Get
        and Factions.Get(factionID) or nil
    if not faction or Factions.IsMobileGroup(faction) then
        return nil, "not_player_colonist"
    end
    if not faction.ownerPlayerKey
        or not EntityRef or not EntityRef.IsPlayer
        or not EntityRef.IsPlayer(faction.ownerPlayerKey)
    then
        return nil, "not_player_faction"
    end
    return faction
end

function Service.CanPlayerManage(player, record, suppliedKey)
    if not record or record.alive == false then
        return false, "npc_not_found"
    end
    if record.recruited ~= true then return false, "npc_not_recruited" end
    local at = worldAge()
    local key = suppliedKey or playerKeyFor(player, at)
    if not key then return false, "player_identity_unavailable" end
    local faction, factionReason = sourceFaction(record)
    if not faction then return false, factionReason end
    if faction.ownerPlayerKey ~= key then
        return false, "not_colonist_owner"
    end
    return true, nil, key, faction
end

local Internal = Service.Internal or {}
Service.Internal = Internal
Internal.Finite = finite
Internal.WorldAge = worldAge
Internal.MarkDirty = markDirty
Internal.Log = log
Internal.RelationshipFor = relationshipFor
Internal.PlayerKeyFor = playerKeyFor
Internal.SourceFaction = sourceFaction
end
require "PNC/Colonists/PNC_ColonistDepartureService_Destination"
require "PNC/Colonists/PNC_ColonistDepartureService_Depart"
-- [folded: PNC_ColonistDepartureService_Pump.lua]
do
PNC = PNC or {}
PNC.ColonistDeparture = PNC.ColonistDeparture or {}

local Service = PNC.ColonistDeparture
local Internal = Service.Internal or {}
Service.Internal = Internal
local Core = PNC.Core
local Registry = PNC.Registry
local worldAge = Internal.WorldAge
local finite = Internal.Finite
local relationshipFor = Internal.RelationshipFor
local sourceFaction = Internal.SourceFaction
local markDirty = Internal.MarkDirty

local function markPending(record, source, ownerKey, at, evaluation)
    local marker = record.colonistDeparture
    if type(marker) ~= "table" or marker.state == "completed" then
        marker = {
            state = "pending",
            eventID = "colonist_departure:" .. tostring(record.id),
            ownerKey = ownerKey,
            sourceFactionID = source.id,
            belowThresholdChecks = 0,
            firstDetectedAt = at,
            lastEvaluatedAt = 0,
        }
    end
    if at - finite(marker.lastEvaluatedAt, 0)
        < Service.PUMP_INTERVAL_HOURS
        and finite(marker.lastEvaluatedAt, 0) > 0
    then
        return marker, false
    end
    marker.state = "pending"
    marker.ownerKey = ownerKey
    marker.sourceFactionID = source.id
    marker.belowThresholdChecks = math.min(
        8, math.max(0, math.floor(finite(
            marker.belowThresholdChecks, 0
        ))) + 1
    )
    marker.firstDetectedAt = finite(marker.firstDetectedAt, at)
    marker.lastEvaluatedAt = at
    marker.approvalThreshold = evaluation.approvalThreshold
    marker.respectThreshold = evaluation.respectThreshold
    record.colonistDeparture = marker
    markDirty(record, "colonist_departure_threshold")
    return marker, true
end

function Service.Pump(at, budget)
    if not Core or not Core.IsAuthority or Core.IsAuthority() ~= true then
        return 0
    end
    at = worldAge(at)
    budget = math.max(1, math.floor(tonumber(budget)
        or Service.DEFAULT_PUMP_BUDGET))
    if Service.LastPumpAt
        and at - Service.LastPumpAt < Service.PUMP_INTERVAL_HOURS
    then
        return 0
    end
    Service.LastPumpAt = at
    if Registry and Registry.EnsureLoaded then Registry.EnsureLoaded() end
    local departures = 0
    for _, record in pairs(Registry and Registry.Data or {}) do
        if departures >= budget then break end
        if record and record.alive ~= false and record.recruited == true
            and record.affiliation and record.affiliation.factionID
        then
            local source = sourceFaction(record)
            if source then
                local ownerKey = source.ownerPlayerKey
                local relationship = relationshipFor(record, ownerKey)
                local evaluation = Service.Evaluate(record, relationship)
                if evaluation and evaluation.eligible then
                    local marker, changed = markPending(
                        record, source, ownerKey, at, evaluation
                    )
                    if changed and marker.belowThresholdChecks
                        >= evaluation.confirmationChecks
                    then
                        local ok = Service.Depart(record, "automatic", {
                            ownerKey = ownerKey,
                            worldAgeHours = at,
                            evaluation = evaluation,
                        })
                        if ok then departures = departures + 1 end
                    end
                elseif record.colonistDeparture
                    and record.colonistDeparture.state == "pending"
                    and evaluation and evaluation.recoverable
                then
                    record.colonistDeparture = nil
                    markDirty(record, "colonist_departure_recovered")
                end
            end
        end
    end
    return departures
end
end

return Service
