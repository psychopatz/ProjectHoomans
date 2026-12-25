if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Relationships = PNC.Relationships or {}
PNC.Relationships.Internal = PNC.Relationships.Internal or {}

local Relationships = PNC.Relationships
local Internal = Relationships.Internal
local Types = PNC.RelationshipTypes
local Math = PNC.RelationshipMath
local Constants = PNC.RelationshipConstants
local isAuthority = Internal.isAuthority
local resolveObserver = Internal.resolveObserver
local validateTarget = Internal.validateTarget
local getRelationship = Internal.getRelationship
local prepareSocial = Internal.prepareSocial
local finiteNumber = Internal.finiteNumber
local commit = Internal.commit

local function memoryLimit()
    local coreSocial = PsychopatzCore and PsychopatzCore.Actors
        and PsychopatzCore.Actors.Social or nil
    return math.max(1, math.floor(
        tonumber(coreSocial and coreSocial.MAX_MEMORIES)
            or tonumber(Constants.MEMORY_LIMIT) or 1
    ))
end

function Relationships.Get(observerNPCID, targetKey)
    local record
    local reason
    local relationship
    record, reason = resolveObserver(observerNPCID)
    if not record then
        return nil, reason
    end
    targetKey, reason = validateTarget(targetKey)
    if not targetKey then
        return nil, reason
    end
    relationship = getRelationship(record, targetKey)
    if not relationship then
        return nil, "relationship_not_found"
    end
    -- Return a canonical copy so a read API cannot mutate authoritative data.
    return Types.NormalizeRelationship(relationship, targetKey)
end

-- Bounded read API: never copies journals or exposes mutable owner tables.
local function compareByOccurredAtDesc(a, b)
    if a.occurredAt ~= b.occurredAt then return a.occurredAt > b.occurredAt end
    if a.sequence ~= b.sequence then return a.sequence > b.sequence end
    return a.sourceRef < b.sourceRef
end

function Relationships.QuerySemanticEvidence(observerNPCID, targetKey, actorID, worldAgeHours, query)
    local Evidence = require "PNC/ConvoEngine/Interaction/Evidence"
    worldAgeHours = finiteNumber(worldAgeHours)
    if worldAgeHours == nil then
        local time = getGameTime and getGameTime() or nil
        worldAgeHours = time and time.getWorldAgeHours and finiteNumber(time:getWorldAgeHours())
    end
    if worldAgeHours == nil or worldAgeHours < 0 then return {} end
    local record = resolveObserver(observerNPCID)
    if not record or not validateTarget(targetKey) then return {} end
    local relationship = getRelationship(record, targetKey)
    local memories = relationship and relationship.memories or {}
    local Events = PNC.Conversation and PNC.Conversation.Memory
        and PNC.Conversation.Memory.Events
    if not Events then return {} end
    local rows = {}
    local maximum = memoryLimit()
    local first = math.max(1, #memories - maximum + 1)
    for index = #memories, first, -1 do
        local memory = memories[index]
        local entry = Events.GetType(memory.type)
        local metadata = entry and entry.semantic
        if not metadata and PsychopatzCore and PsychopatzCore.SocialPolicy
            and type(PsychopatzCore.SocialPolicy.Resolve) == "function"
        then
            local compiled = PsychopatzCore.SocialPolicy.Resolve(memory.type)
            if compiled and compiled.evidence and compiled.evidence.semantic ~= false then
                metadata = {
                    retain = true,
                    retentionSalience = compiled.salience or 100,
                    classes = compiled.evidence.classes or {},
                    relations = compiled.evidence.relations or {},
                }
            end
        end
        local strength = Math.CalculateMemoryStrengthAtTime(memory, worldAgeHours)
        if metadata and strength > 0 and memory.aboutKey == targetKey and Evidence.MatchesMeaning(metadata, query) then
            rows[#rows + 1] = { sourceRef = memory.id, eventType = memory.type,
                actorID = metadata.actorRole == "observer" and observerNPCID or actorID,
                targetID = metadata.actorRole == "observer" and actorID or observerNPCID,
                classes = metadata.classes, relations = metadata.relations,
                retentionSalience = metadata.retentionSalience,
                confidence = memory.confidence,
                sourceMode = memory.sourceMode,
                sourceKey = memory.sourceKey,
                count = memory.count,
                effectiveStrength = strength, occurredAt = memory.createdAt,
                sequence = memory.eventSequence or index,
                ageHours = math.max(0, (tonumber(worldAgeHours) or memory.createdAt) - memory.createdAt),
                provenance = memory.sourceMode == "hearsay" and "relationship.memories:hearsay" or "relationship.memories",
                visibility = memory.knowledgeSource }
        end
    end
    PC_Util.sort(rows, compareByOccurredAtDesc)
    while #rows > 16 do table.remove(rows) end
    return rows
end

function Relationships.GetOrCreate(observerNPCID, targetKey)
    local record
    local reason
    local social
    local socialChanged
    local relationship
    local rawRelationship
    local relationshipChanged
    if not isAuthority() then
        return nil, "not_authority"
    end
    record, reason = resolveObserver(observerNPCID)
    if not record then
        return nil, reason
    end
    targetKey, reason = validateTarget(targetKey)
    if not targetKey then
        return nil, reason
    end
    social, socialChanged = prepareSocial(record)
    rawRelationship = getRelationship(record, targetKey)
    relationship = rawRelationship
        and Types.NormalizeRelationship(rawRelationship, targetKey)
        or Types.NewRelationship(targetKey)
    relationshipChanged = rawRelationship == nil
        or not Types.AreEqual(rawRelationship, relationship)
    if socialChanged or relationshipChanged then
        commit(
            record,
            social,
            targetKey,
            relationship,
            relationshipChanged,
            nil,
            {
                kind = rawRelationship == nil
                    and "relationship_created"
                    or "relationship_normalized",
            }
        )
    end
    return Types.NormalizeRelationship(
        record.social.relationships[targetKey],
        targetKey
    ), rawRelationship == nil and "created" or "existing"
end

-- Debug-only synthetic baseline support. The server command that calls this
-- is admin gated. Memories, cooldowns, saturation, and familiarity are left
-- intact so the normal recalculation remains explainable and reproducible.
local function setBaseline(
    observerNPCID,
    targetKey,
    standing,
    worldAgeHours,
    eventKind
)
    local record
    local reason
    local social
    local socialChanged
    local rawRelationship
    local relationship
    if not isAuthority() then return nil, "not_authority" end
    if type(standing) ~= "table" then return nil, "invalid_standing" end
    worldAgeHours = finiteNumber(worldAgeHours)
    if worldAgeHours == nil or worldAgeHours < 0 then
        return nil, "invalid_world_age_hours"
    end
    record, reason = resolveObserver(observerNPCID)
    if not record then return nil, reason end
    targetKey, reason = validateTarget(targetKey)
    if not targetKey then return nil, reason end
    social, socialChanged = prepareSocial(record)
    rawRelationship = getRelationship(record, targetKey)
    relationship = rawRelationship
        and Types.NormalizeRelationship(rawRelationship, targetKey)
        or Types.NewRelationship(targetKey)
    relationship.baselineApproval = Math.Clamp(
        standing.approval,
        Constants.APPROVAL_MIN,
        Constants.APPROVAL_MAX
    )
    relationship.baselineRespect = Math.Clamp(
        standing.respect,
        Constants.RESPECT_MIN,
        Constants.RESPECT_MAX
    )
    if standing.familiarity ~= nil then
        relationship.familiarity = Math.Clamp(
            standing.familiarity,
            Constants.FAMILIARITY_MIN,
            Constants.FAMILIARITY_MAX
        )
    end
    relationship = Math.RecalculateRelationship(
        relationship,
        targetKey,
        worldAgeHours
    )
    commit(
        record,
        social,
        targetKey,
        relationship,
        socialChanged or not Types.AreEqual(rawRelationship, relationship),
        worldAgeHours,
        { kind = eventKind or "baseline_set" }
    )
    return Types.NormalizeRelationship(
        record.social.relationships[targetKey],
        targetKey
    )
end


function Relationships.SetInitialBaseline(
    observerNPCID, targetKey, standing, worldAgeHours
)
    return setBaseline(
        observerNPCID, targetKey, standing, worldAgeHours,
        "initial_baseline_set"
    )
end

function Relationships.SetDebugBaseline(
    observerNPCID, targetKey, standing, worldAgeHours
)
    return setBaseline(
        observerNPCID, targetKey, standing, worldAgeHours,
        "debug_baseline_set"
    )
end

local function getNumeric(observerNPCID, targetKey, field)
    local record
    local reason
    local relationship
    record, reason = resolveObserver(observerNPCID)
    if not record then
        return nil, reason
    end
    targetKey, reason = validateTarget(targetKey)
    if not targetKey then
        return nil, reason
    end
    relationship = getRelationship(record, targetKey)
    if not relationship then
        return nil, "relationship_not_found"
    end
    if field == "state" then
        return relationship.state or Constants.STATE_UNKNOWN
    end
    return relationship[field]
end

function Relationships.GetApproval(observerNPCID, targetKey)
    return getNumeric(observerNPCID, targetKey, "approval")
end

function Relationships.GetRespect(observerNPCID, targetKey)
    return getNumeric(observerNPCID, targetKey, "respect")
end

function Relationships.GetFamiliarity(observerNPCID, targetKey)
    return getNumeric(observerNPCID, targetKey, "familiarity")
end

function Relationships.GetState(observerNPCID, targetKey)
    return getNumeric(observerNPCID, targetKey, "state")
end
