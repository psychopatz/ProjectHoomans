-- Stable strategic-entity discovery entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Discovery = PNC.WorldDiscovery
Discovery.WorldEntityCache = Discovery.WorldEntityCache or {
    list = nil,
    builtAt = 0,
}

require "PNC/WorldDiscovery/WorldDiscovery_Entities/PNC_WorldDiscovery_Entities_Registry"
require "PNC/WorldDiscovery/WorldDiscovery_Entities/PNC_WorldDiscovery_Entities_Phases"
-- [folded from PNC_WorldDiscovery_Entities_Snapshots.lua]
do
local Discovery = PNC.WorldDiscovery
local Internal = Discovery.Internal
local Types = PNC.WorldDiscoveryTypes

function Internal.ApproximateCoordinate(value, entityID, axis)
    local hash = axis == "x" and 17 or 31
    local token = tostring(entityID or "") .. axis
    for index = 1, #token do
        hash = (hash * 33 + string.byte(token, index)) % 9973
    end
    return tonumber(value) + ((hash % 161) - 80)
end

local function compareSortEntry1(left, right)
    if left.kind ~= right.kind then return left.kind < right.kind end
    return left.entityID < right.entityID
end

function Discovery.BuildSnapshot(player, result)
    local record, uuid = Internal.PlayerRecord(player, true)
    if not record then
        return { state = "error", reason = uuid, entities = {} }
    end
    local entities = {}
    local currentByKind = { settlement = {}, mobile_group = {} }
    for _, current in ipairs(Discovery.ListWorldEntities()) do
        currentByKind[current.kind][current.entityID] = current
    end
    for _, kind in ipairs({
        Types.KIND_SETTLEMENT,
        Types.KIND_MOBILE_GROUP,
    }) do
        for entityID, entry in pairs(record.entities[kind] or {}) do
            local current = currentByKind[kind][entityID]
            local phase = Types.ClampPhase(entry.phase)
            local x = current and current.x or entry.x
            local y = current and current.y or entry.y
            local factionKnown = entry.factionKnown == true
                or phase >= Types.PHASE_CONTACTED
            local factionID = factionKnown
                and (entry.factionID or current and current.factionID)
                or nil
            local factionName = factionKnown and entry.factionName or nil
            if factionKnown and not factionName and factionID
                and Internal.FactionName
            then
                factionName = Internal.FactionName(factionID, nil)
            end
            if factionName == "Unknown signal"
                or factionName == "an unnamed group"
            then
                factionName = nil
            end
            factionKnown = factionID ~= nil or factionName ~= nil
            if phase == Types.PHASE_RUMORED then
                x = Internal.ApproximateCoordinate(x, entityID, "x")
                y = Internal.ApproximateCoordinate(y, entityID, "y")
            end
            local entityName = phase >= Types.PHASE_CONTACTED
                and current and current.name or nil
            local nameKey
            if entityName == nil or tostring(entityName) == "" then
                nameKey = kind == Types.KIND_SETTLEMENT
                    and "UI_PNC_Discovery_UnknownSettlement"
                    or "UI_PNC_UnknownSignal"
                entityName = kind == Types.KIND_SETTLEMENT
                    and "Unknown settlement" or "Unknown mobile signal"
            end
            entities[#entities + 1] = {
                entityID = entityID,
                kind = kind,
                phase = phase,
                phaseName = Types.PhaseName(phase),
                source = entry.source,
                discoveredAt = entry.discoveredAt,
                updatedAt = entry.updatedAt,
                arrivalState = Types.ArrivalState(entry.arrivalState),
                searchedAt = tonumber(entry.searchedAt) or 0,
                contactedAt = tonumber(entry.contactedAt) or 0,
                presenceStatus = Types.PresenceStatus(
                    entry.presenceStatus),
                name = entityName,
                nameKey = nameKey,
                factionID = phase >= Types.PHASE_CONTACTED
                    and current and current.factionID or factionID,
                factionKnown = factionKnown,
                factionName = factionName,
                groupType = phase >= Types.PHASE_LOCATED
                    and current and current.groupType or nil,
                population = phase >= Types.PHASE_CONTACTED
                    and current and current.population or nil,
                -- Internal non-player-facing voice/radio speaker ID so hailing
                -- Rumored/Located contacts opens the unified radio inline box
                -- without leaking their name or faction before introduction.
                leaderNPCID = current and (current.leaderNPCID or current.leaderActorID
                    or (type(current.memberIds) == "table" and current.memberIds[1])) or nil,
                x = x,
                y = y,
                z = current and current.z or entry.z or 0,
                approximate = phase == Types.PHASE_RUMORED,
            }
        end
    end
    PC_Util.sort(entities, compareSortEntry1)
    return {
        state = "known",
        characterUUID = uuid,
        revision = tonumber(record.revision) or 0,
        entities = entities,
        result = result,
        radioCooldownHours = Discovery.RadioCooldownHours(),
        lastRadioScanAt = tonumber(record.lastRadioScanAt) or 0,
        serverWorldHour = Internal.WorldHour(),
    }
end

function Internal.DistanceSquared(player, entity)
    local dx = (tonumber(player:getX()) or 0) - entity.x
    local dy = (tonumber(player:getY()) or 0) - entity.y
    return dx * dx + dy * dy
end
end

return Discovery
