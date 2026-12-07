-- Relationship, memory, spatial, and horde-band fact builders for Combat Awareness.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}
PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}

local Core = PNC.Core
local Registry = PNC.Registry
local Perception = PNC.Perception
local Const = PNC.Const
local Network = PNC.Network
local EncounterIntent = PNC.ConvoEngine
    and PNC.ConvoEngine.CombatEncounterIntent
    or require "PNC/ConvoEngine/PNC_SemanticCombatEncounterIntent"
local CombatReactionProfile = PNC.ConvoEngine
    and PNC.ConvoEngine.CombatReactionProfile
    or require "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile"
local TacticalSpatial = PNC.TacticalSpatialProjection
    or require "PNC/Core/Spatial/PNC_TacticalSpatialProjection"
local TacticalLanguage = PNC.ConvoEngine
    and PNC.ConvoEngine.TacticalSpatialLanguage
    or require "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"
local ContextProviders = PNC.ConvoEngine
    and PNC.ConvoEngine.SocialContext or nil
if type(ContextProviders) ~= "table" then
    local ok, loaded = pcall(require, "PNC/Core/Social/PNC_SemanticSocialContext")
    ContextProviders = ok and loaded or nil
end

local Facts = {}
Facts.ZOMBIE_HORDE_MEMORY = "zombie_horde_encounter"
Facts.ZOMBIE_STAMINA_MEMORY = "zombie_stamina_retreat"

function Facts.Call(object, method, ...)
    if not object or type(object[method]) ~= "function" then
        return nil
    end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.safeBoundary) == "function" then
        local ok, value = util.safeBoundary("CombatAwareness.Call:" .. tostring(method), object[method], object, ...)
        if ok then return value end
        return nil
    end
    local ok, value = pcall(object[method], object, ...)
    if ok then return value end
    return nil
end

function Facts.Audit(fields)
    if not (PNC.Config
        and PNC.Config.Relationships
        and PNC.Config.Relationships.DebugCombatCallbacks == true)
    then
        return
    end
    local message = "[ZombieKillAudit] " .. table.concat(fields, " ")
    if Core and Core.LogInfo then
        Core.LogInfo(message)
    else
        print("[PNC][INFO] " .. message)
    end
end

function Facts.Coordinate(object, method, fallback)
    local value = Facts.Call(object, method)
    if value == nil then value = fallback end
    return tonumber(value)
end

function Facts.DistanceSq(x1, y1, x2, y2)
    if Core and Core.DistanceSq then
        return Core.DistanceSq(x1, y1, x2, y2)
    end
    local dx = x2 - x1
    local dy = y2 - y1
    return (dx * dx) + (dy * dy)
end

function Facts.CanSee(record, target)
    if not Perception or type(Perception.CanSeeWorldObject) ~= "function" then
        return false
    end
    return Perception.CanSeeWorldObject(record, target) == true
end

function Facts.PlayerCanHearNPC(player, record, radiusSq)
    local px = Facts.Coordinate(player, "getX")
    local py = Facts.Coordinate(player, "getY")
    local pz = Facts.Coordinate(player, "getZ")
    local nx = tonumber(record and record.x)
    local ny = tonumber(record and record.y)
    local nz = tonumber(record and record.z)
    if not px or not py or not pz or not nx or not ny or not nz then
        return false
    end
    if math.abs(pz - nz) >= 1 or Facts.DistanceSq(px, py, nx, ny) > radiusSq then
        return false
    end
    return Facts.CanSee(record, player)
end

function Facts.RelationshipDelta(before, after)
    return {
        approval = (tonumber(after and after.approval) or 0) - (tonumber(before and before.approval) or 0),
        respect = (tonumber(after and after.respect) or 0) - (tonumber(before and before.respect) or 0),
        familiarity = (tonumber(after and after.familiarity) or 0) - (tonumber(before and before.familiarity) or 0),
    }
end

function Facts.RelationshipState(relationship)
    return tostring(relationship and (relationship.state or relationship.category) or "unknown")
end

function Facts.RelationshipTier(relationship)
    local state = Facts.RelationshipState(relationship)
    if state == "enemy" or state == "rival" then return "reserved" end
    local approval = tonumber(relationship and relationship.approval) or 0
    local familiarity = tonumber(relationship and relationship.familiarity) or 0
    if state == "friend" or approval >= 30 then return "warm" end
    if approval >= 10 or familiarity >= 5 then return "familiar" end
    return "reserved"
end

function Facts.SocialRole(record)
    if ContextProviders and type(ContextProviders.ResolveNPCType) == "function" then
        local value = ContextProviders.ResolveNPCType(record)
        if value then return tostring(value) end
    end
    return "neutral"
end

function Facts.DayIndex(worldAgeHours)
    local interactions = PNC and PNC.VanillaEmoteInteractions
    if interactions and type(interactions.DayIndex) == "function" then
        local value = interactions.DayIndex(worldAgeHours)
        if tonumber(value) then
            return math.max(0, math.floor(tonumber(value)))
        end
    end
    return math.floor(math.max(0, tonumber(worldAgeHours) or 0) / 24)
end

function Facts.MemoryToday(relationship, memoryType, worldAgeHours)
    local interactions = PNC and PNC.VanillaEmoteInteractions
    local memories = relationship and relationship.memories or {}
    local targetDay = Facts.DayIndex(worldAgeHours)
    local hasToday
    if interactions and type(interactions.HasMemoryToday) == "function" then
        hasToday = interactions.HasMemoryToday(relationship, memoryType, worldAgeHours) == true
    end
    if hasToday == false then return nil, false end
    for index = 1, #memories do
        local memory = memories[index]
        local createdAt = tonumber(memory and memory.createdAt)
        if memory and memory.type == memoryType
            and createdAt ~= nil
            and Facts.DayIndex(createdAt) == targetDay
        then
            return tostring(memory.id or ""), true
        end
    end
    return nil, hasToday == true
end

function Facts.RememberZombieAwareness(record, playerKey, memoryType, worldAgeHours, countSize, source)
    local relationships = PNC and PNC.Relationships
    local relationship = record.social and record.social.relationships
        and record.social.relationships[playerKey] or nil
    local tags = { combat = true, witnessed = true, zombie_threat = true }
    local day = Facts.DayIndex(worldAgeHours)
    if memoryType == Facts.ZOMBIE_HORDE_MEMORY then
        tags.zombie_horde = true
    elseif memoryType == Facts.ZOMBIE_STAMINA_MEMORY then
        tags.stamina_retreat = true
    end
    if countSize then tags["horde_size_" .. countSize] = true end
    if source == "follow" or source == "combat" then
        tags["detected_by_" .. source] = true
    end
    local memoryID, alreadyRecorded = Facts.MemoryToday(relationship, memoryType, worldAgeHours)
    if alreadyRecorded then
        return memoryID ~= "" and memoryID or nil
    end
    if not relationships or type(relationships.AddMemory) ~= "function" then
        return nil
    end
    memoryID = "zombie-awareness:" .. memoryType .. ":" .. tostring(record.id) .. ":" .. tostring(day)
    local added = relationships.AddMemory(record.id, playerKey, {
        id = memoryID, type = memoryType, aboutKey = playerKey,
        createdAt = worldAgeHours, approvalEffect = 0, respectEffect = 0,
        moraleEffect = 0, strength = 0.55, decayPerDay = 0.04,
        permanent = false, shareable = false, knowledgeSource = "experienced",
        tags = tags,
    })
    return added == true and memoryID or nil
end

function Facts.CountBand(count)
    local classifier = PNC and PNC.ZombieObservation
    if classifier and type(classifier.Classify) == "function" then
        local classified = classifier.Classify(count)
        return classified and classified.socialBand or nil
    end
    count = math.max(0, tonumber(count) or 0)
    if count < 3 then return nil end
    if count >= 8 then return "large" end
    if count >= 5 then return "several" end
    return "few"
end

function Facts.PressureBand(count)
    local classifier = PNC and PNC.ZombieObservation
    if classifier and type(classifier.Classify) == "function" then
        local classified = classifier.Classify(count)
        return classified and classified.band or "none"
    end
    count = math.max(0, tonumber(count) or 0)
    if count <= 0 then return "none" end
    if count <= 2 then return "few" end
    if count <= 5 then return "several" end
    if count <= 11 then return "horde" end
    return "massive_horde"
end

local PRESSURE_RANK = { none = 0, few = 1, several = 2, horde = 3, massive_horde = 4 }

function Facts.PressureRank(band)
    return PRESSURE_RANK[tostring(band or "none")] or 0
end

local function quantityText(count, band)
    count = math.max(0, math.floor(tonumber(count) or 0))
    if count > 0 then return tostring(count) .. " zombies are close enough to matter." end
    if band == "massive_horde" then return "A massive horde is nearby." end
    if band == "horde" then return "A horde is nearby." end
    if band == "several" then return "Several zombies are nearby." end
    if band == "few" then return "A few zombies are nearby." end
    return "The immediate area looks clear."
end

local function hordeSummary(phase)
    if phase == "escalated" then return "the nearby zombie horde grew more dangerous" end
    if phase == "deescalated" then return "the nearby zombie horde is thinning out" end
    if phase == "cleared" then return "the nearby zombie horde cleared" end
    return "a zombie horde was detected"
end

local function locationFact(record)
    local x, y, z = tonumber(record and record.x), tonumber(record and record.y), tonumber(record and record.z)
    if x and y and z then return { x = x, y = y, z = z } end
    return tostring(record and (record.locationLabel or record.location) or "nearby")
end

function Facts.BuildHordeSpatial(record, now, episodeID)
    local tactics = PNC.CombatTactics
    if not tactics or type(tactics.BuildZombieThreatCentroid) ~= "function"
        or not TacticalSpatial or type(TacticalSpatial.Project) ~= "function"
    then
        return nil, "tactical_spatial_unavailable"
    end
    local radius = tonumber(Const and Const.ZOMBIE_TARGET_RADIUS) or 12
    local x, y, count = tactics.BuildZombieThreatCentroid(record, radius)
    if not x or not y or (tonumber(count) or 0) <= 0 then
        return nil, "horde_centroid_unavailable"
    end
    local spatial, reason = TacticalSpatial.Project(record, {
        kind = "zombie_group", id = episodeID, x = x, y = y,
        z = tonumber(record and record.z) or 0, observedAt = now,
        positionSource = "combat_centroid",
    }, { now = now, sameAreaThreshold = 0.5, maxThreatAgeMs = 2000 })
    if not spatial then return nil, reason end
    local profile = CombatReactionProfile
        and type(CombatReactionProfile.Build) == "function"
        and CombatReactionProfile.Build(record, "", {
            role = "witness", actorKind = "npc", inCombat = true,
            zombieObservation = record.runtime and record.runtime.zombieObservation,
        }) or nil
    local mode, modeReason = TacticalLanguage.SelectMode(record, profile, spatial)
    spatial.presentationMode = mode
    spatial.presentationReason = modeReason
    return spatial
end

function Facts.BuildAwarenessFacts(record, eventID, eventType, band, count, reason, phase, episodeID, tacticalSpatial)
    local pressure = Facts.PressureBand(count)
    local fact = {
        eventRef = eventID, authoritative = true, disclosure = "player",
        location = locationFact(record), countBand = band,
        count = count ~= nil and math.max(0, math.floor(tonumber(count) or 0)) or nil,
        pressureBand = pressure, quantity = quantityText(count, pressure),
        summary = eventType == Facts.ZOMBIE_HORDE_MEMORY
            and hordeSummary(phase) or "the group retreated to recover stamina",
        retreatReason = reason, hordePhase = phase, hordeEpisodeID = episodeID,
        spatial = tacticalSpatial,
    }
    if count ~= nil then fact.countBand = Facts.CountBand(count) end
    return { [tostring(eventID)] = fact }
end

function Facts.NewZombieAwarenessEventID(record, eventType, now)
    local runtime = record.runtime or {}
    local sequence = math.floor(tonumber(runtime.zombieAwarenessEventSequence) or 0) + 1
    record.runtime = runtime
    runtime.zombieAwarenessEventSequence = sequence
    return "social:" .. eventType .. ":" .. tostring(record.id) .. ":"
        .. tostring(math.floor(tonumber(now) or 0)) .. ":" .. tostring(sequence)
end

function Facts.ObserveEventFacts(eventRef, npcID, record)
    eventRef = tostring(eventRef or "")
    if eventRef == "" then return nil end
    local eventType
    if string.find(eventRef, "social:zombie_horde_encounter:", 1, true) then
        eventType = Facts.ZOMBIE_HORDE_MEMORY
    elseif string.find(eventRef, "social:zombie_stamina_retreat:", 1, true) then
        eventType = Facts.ZOMBIE_STAMINA_MEMORY
    else
        return nil
    end
    record = record or Registry and Registry.Get and Registry.Get(npcID) or nil
    if not record then return nil end
    local runtime = record.runtime or {}
    local count = tonumber(runtime.zombieObservation and runtime.zombieObservation.hordeCount)
        or tonumber(runtime.combatThreatAssessment and runtime.combatThreatAssessment.hordeCount)
        or tonumber(runtime.hordeCount)
    local episode = runtime.zombieHordeAwareness
    return Facts.BuildAwarenessFacts(
        record, eventRef, eventType, Facts.CountBand(count), count,
        runtime.retreatReason, episode and episode.lastPhase, episode and episode.episodeID
    )
end

return Facts
