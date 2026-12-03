-- Spatial, audience, and cohort context builders for Interaction Scene Adopters.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
local EncounterIntent = require "PNC/Semantics/PNC_SemanticCombatEncounterIntent"

local Context = {}

Context.EXCURSION_INTENT = {
    PREPARING = "EXCURSION_PREPARING",
    OUTBOUND = "EXCURSION_DEPARTING",
    RETURNING_HOME = "EXCURSION_RETURNING",
    AT_HOME = "EXCURSION_HOME",
    FAILED = "EXCURSION_FAILED",
}

local function compareRankedDistance(left, right)
    if left.distanceSq ~= right.distanceSq then
        return left.distanceSq < right.distanceSq
    end
    return left.id < right.id
end

local function sortList(list, comp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, comp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and comp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

function Context.Clean(value, maximum)
    value = tostring(value or "")
    if value == "" or string.find(value, "%c") then return nil end
    return string.sub(value, 1, maximum or 128)
end

function Context.SpatialSnapshot(value)
    if type(value) ~= "table" then return nil end
    return {
        targetKind = Context.Clean(value.targetKind, 64),
        targetRef = Context.Clean(value.targetRef, 128),
        targetPositionSource = Context.Clean(value.targetPositionSource, 64),
        headingSource = Context.Clean(value.headingSource, 64),
        clockHour = tonumber(value.clockHour),
        clockToken = Context.Clean(value.clockToken, 16),
        relativeSector8 = Context.Clean(value.relativeSector8, 32),
        distance = tonumber(value.distance),
        distanceBand = Context.Clean(value.distanceBand, 32),
        sameArea = value.sameArea == true,
        freshnessMs = tonumber(value.freshnessMs),
        presentationMode = Context.Clean(value.presentationMode, 16),
        presentationReason = Context.Clean(value.presentationReason, 96),
    }
end

function Context.DistanceSq(first, second)
    local ax = tonumber(first and first.x)
    local ay = tonumber(first and first.y)
    local az = tonumber(first and first.z)
    local bx = tonumber(second and second.x)
    local by = tonumber(second and second.y)
    local bz = tonumber(second and second.z)
    if not ax or not ay or not bx or not by then return math.huge end
    if az and bz and math.abs(az - bz) >= 1 then return math.huge end
    local dx = ax - bx
    local dy = ay - by
    return dx * dx + dy * dy
end

local function coordinate(value, field, method)
    if type(value) ~= "table" and type(value) ~= "userdata" then return nil end
    local direct = type(value) == "table" and tonumber(value[field]) or nil
    if direct ~= nil then return direct end
    local fn = value[method]
    if type(fn) == "function" then
        return tonumber(fn(value))
    end
    return nil
end

local function observerKey(player)
    if not player then return nil end
    if type(player.getOnlineID) == "function" then
        local value = player:getOnlineID()
        if value ~= nil then return "online:" .. tostring(value) end
    end
    if type(player.getUsername) == "function" then
        local value = tostring(player:getUsername() or "")
        if value ~= "" then return "user:" .. value end
    end
    return nil
end

function Context.AudienceFromPlayers(players, x, y, z, radius)
    local output = {}
    local seen = {}
    local radiusSq = radius * radius
    for _, player in ipairs(type(players) == "table" and players or {}) do
        local px = coordinate(player, "x", "getX")
        local py = coordinate(player, "y", "getY")
        local pz = coordinate(player, "z", "getZ")
        local key = observerKey(player)
        if key and not seen[key] and px and py
            and (z == nil or pz == nil or math.abs(z - pz) < 1)
        then
            local dx = px - x
            local dy = py - y
            if dx * dx + dy * dy <= radiusSq then
                output[#output + 1] = {
                    player = player,
                    actorID = key,
                    role = "observer",
                }
                seen[key] = true
                if #output >= Opportunity.MAX_AUDIENCE then break end
            end
        end
    end
    return output
end

function Context.LocalActors(adopters, x, y, radius)
    local spatial = PNC.SpatialIndex
    if not spatial or type(spatial.QueryActors) ~= "function" then
        return nil, "scene_actor_query_unavailable"
    end
    local metrics = adopters._metrics
    if metrics then
        metrics.actorQueries = (metrics.actorQueries or 0) + 1
    end
    return spatial.QueryActors(x, y, radius)
end

function Context.Participant(record, requestedFactRefs)
    if type(record) ~= "table" or record.alive == false or not record.id then
        return nil
    end
    local adapterContext = {}
    if type(requestedFactRefs) == "table" and #requestedFactRefs > 0 then
        adapterContext.requestedFactRefs = requestedFactRefs
    end
    return {
        id = tostring(record.id),
        actor = record,
        kind = "npc",
        adapterContext = adapterContext,
    }
end

function Context.FactionID(record)
    if PNC.Factions and type(PNC.Factions.GetFactionID) == "function" then
        return PNC.Factions.GetFactionID(record)
    end
    return record and record.affiliation and record.affiliation.factionID or nil
end

function Context.SameCombatCohort(anchor, candidate)
    if not anchor or not candidate or anchor == candidate
        or candidate.alive == false
    then
        return false
    end
    local owner = EncounterIntent.OwnerKey(anchor)
    if owner and owner == EncounterIntent.OwnerKey(candidate) then
        return true
    end
    local left = Context.FactionID(anchor)
    local right = Context.FactionID(candidate)
    return left ~= nil and right ~= nil and tostring(left) == tostring(right)
end

function Context.LocalCombatContext(adopters, record)
    local participants = {}
    local first = Context.Participant(record)
    if not first then return participants, {} end
    participants[1] = first

    local x = tonumber(record.x) or 0
    local y = tonumber(record.y) or 0
    local z = tonumber(record.z)
    local radius = adopters.COMBAT_RADIUS
    local area = Context.LocalActors(adopters, x, y, radius)
    if type(area) ~= "table" then return participants, {} end
    local radiusSq = radius * radius
    local ranked = {}
    for _, candidate in ipairs(type(area.npcs) == "table" and area.npcs or {}) do
        if Context.SameCombatCohort(record, candidate) then
            local dsq = Context.DistanceSq(record, candidate)
            if dsq <= radiusSq then
                ranked[#ranked + 1] = {
                    record = candidate,
                    distanceSq = dsq,
                    id = tostring(candidate.id or ""),
                }
            end
        end
    end
    sortList(ranked, compareRankedDistance)
    for _, row in ipairs(ranked) do
        local value = Context.Participant(row.record)
        if value then
            participants[#participants + 1] = value
            if #participants >= adopters.MAX_PARTICIPANTS then break end
        end
    end
    return participants, Context.AudienceFromPlayers(area.players, x, y, z, radius)
end

function Context.LocalKnowledgeContext(adopters, spec)
    local participants = {}
    local world = PNC.WorldKnowledge
    local factID = Context.Clean(spec and spec.factID, 128)
    if not factID or not world or type(world.Explain) ~= "function" then
        return participants, {}
    end
    local x = tonumber(spec.x)
    local y = tonumber(spec.y)
    local z = tonumber(spec.z)
    if not x or not y then return participants, {} end
    local radius = adopters.KNOWLEDGE_RADIUS
    local area = Context.LocalActors(adopters, x, y, radius)
    if type(area) ~= "table" then return participants, {} end
    local radiusSq = radius * radius
    local wantedFaction = Context.Clean(spec.factionID, 128)
    local ranked = {}
    for _, record in ipairs(type(area.npcs) == "table" and area.npcs or {}) do
        if record and record.alive ~= false and record.id then
            local sameFaction = wantedFaction == nil
                or tostring(Context.FactionID(record) or "") == wantedFaction
            local dz = z ~= nil and tonumber(record.z) ~= nil
                and math.abs(z - tonumber(record.z)) or 0
            local dx = (tonumber(record.x) or x) - x
            local dy = (tonumber(record.y) or y) - y
            local dsq = dx * dx + dy * dy
            if sameFaction and dz < 1 and dsq <= radiusSq then
                ranked[#ranked + 1] = {
                    record = record,
                    distanceSq = dsq,
                    id = tostring(record.id),
                }
            end
        end
    end
    sortList(ranked, compareRankedDistance)

    local speakerIndex
    for index, row in ipairs(ranked) do
        if world.Explain(row.record, factID) ~= nil then
            speakerIndex = index
            break
        end
    end
    if not speakerIndex then
        return participants, Context.AudienceFromPlayers(area.players, x, y, z, radius)
    end

    participants[#participants + 1] = Context.Participant(
        ranked[speakerIndex].record,
        { factID }
    )
    for index, row in ipairs(ranked) do
        if index ~= speakerIndex then
            participants[#participants + 1] = Context.Participant(row.record)
            if #participants >= adopters.MAX_PARTICIPANTS then break end
        end
    end
    if #participants < 2 then participants = {} end
    return participants, Context.AudienceFromPlayers(area.players, x, y, z, radius)
end

function Context.ExcursionContext(adopters, factionId)
    local service = PNC.CommunityExcursionService
    local registry = PNC.Registry
    if not service or type(service.Get) ~= "function"
        or not registry or type(registry.Get) ~= "function"
    then
        return {}, {}
    end
    local excursion = service.Get(factionId)
    local ids = type(excursion) == "table"
        and type(excursion.participants) == "table"
        and excursion.participants or {}
    local participants = {}
    local anchor
    for index = 1, math.min(#ids, adopters.MAX_PARTICIPANTS) do
        local record = registry.Get(ids[index])
        local value = Context.Participant(record)
        if value then
            participants[#participants + 1] = value
            anchor = anchor or record
        end
    end
    if #participants < 2 then return {}, {} end
    local x = tonumber(anchor and anchor.x)
    local y = tonumber(anchor and anchor.y)
    local z = tonumber(anchor and anchor.z)
    if not x or not y then return participants, {} end
    local area = Context.LocalActors(adopters, x, y, adopters.KNOWLEDGE_RADIUS)
    local audience = type(area) == "table"
        and Context.AudienceFromPlayers(area.players, x, y, z, adopters.KNOWLEDGE_RADIUS)
        or {}
    return participants, audience
end

return Context
