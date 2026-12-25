-- Server-authoritative mutation API for directed personal relationships.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

PNC = PNC or {}
PNC.Relationships = PNC.Relationships or {}
PNC.Relationships.Internal = PNC.Relationships.Internal or {}

require "PNC/Social/RelationshipService/PNC_RelationshipService_Context"
require "PNC/Social/RelationshipService/PNC_RelationshipService_Commit"
require "PNC/Social/RelationshipService/PNC_RelationshipService_Bond"
require "PNC/Social/RelationshipService/PNC_RelationshipService_Romance"
require "PNC/Social/RelationshipService/PNC_RelationshipService_NPCSocial"
-- [folded: PNC_RelationshipService_InteractionJournal.lua]
do
PNC = PNC or {}
PNC.Relationships = PNC.Relationships or {}
PNC.Relationships.Internal = PNC.Relationships.Internal or {}

local Relationships = PNC.Relationships
local Internal = Relationships.Internal
local Types = PNC.RelationshipTypes
local Math = PNC.RelationshipMath
local isAuthority = Internal.isAuthority
local resolveObserver = Internal.resolveObserver
local validateTarget = Internal.validateTarget
local getRelationship = Internal.getRelationship
local prepareSocial = Internal.prepareSocial
local commit = Internal.commit

local function snapshot(value)
    if Types and Types.NormalizeRelationshipSnapshot then
        return Types.NormalizeRelationshipSnapshot(value)
    end
    value = type(value) == "table" and value or {}
    return {
        approval = tonumber(value.approval) or 0,
        respect = tonumber(value.respect) or 0,
        familiarity = tonumber(value.familiarity) or 0,
        state = tostring(value.state or "unknown"),
        revision = tonumber(value.revision) or 0,
    }
end

local function delta(before, after)
    return {
        approval = (tonumber(after and after.approval) or 0)
            - (tonumber(before and before.approval) or 0),
        respect = (tonumber(after and after.respect) or 0)
            - (tonumber(before and before.respect) or 0),
        familiarity = (tonumber(after and after.familiarity) or 0)
            - (tonumber(before and before.familiarity) or 0),
    }
end

function Relationships.RecordInteraction(observerNPCID, targetKey, entry)
    local record
    local reason
    local social
    local socialChanged
    local rawRelationship
    local relationship
    local at
    local specification
    local appended
    local key
    local value
    if not isAuthority() then return false, "not_authority" end
    if type(entry) ~= "table" then return false, "invalid_interaction" end
    record, reason = resolveObserver(observerNPCID)
    if not record then return false, reason end
    targetKey, reason = validateTarget(targetKey)
    if not targetKey then return false, reason end
    specification = {}
    for key, value in pairs(entry) do specification[key] = value end
    if not specification.eventID or tostring(specification.eventID) == "" then
        return false, "interaction_event_id_required"
    end
    social, socialChanged = prepareSocial(record)
    rawRelationship = getRelationship(record, targetKey)
    relationship = rawRelationship
        and Types.NormalizeRelationship(rawRelationship, targetKey)
        or Types.NewRelationship(targetKey)
    at = math.max(0, tonumber(specification.worldAgeHours
        or specification.at) or 0)
    specification.before = specification.before or snapshot(rawRelationship)
    specification.after = specification.after or snapshot(relationship)
    specification.delta = specification.delta
        or delta(specification.before, specification.after)
    specification.at = specification.at or at
    specification.worldAgeHours = specification.worldAgeHours or at
    specification.applied = specification.applied == true
    appended = Internal.appendInteraction and Internal.appendInteraction(
        relationship,
        rawRelationship,
        at,
        { interaction = specification, eventID = specification.eventID },
        targetKey
    )
    if not appended then return false, "duplicate_interaction" end
    if Math and Math.RecalculateRelationship then
        relationship = Math.RecalculateRelationship(
            relationship,
            targetKey,
            at
        )
    end
    commit(
        record,
        social,
        targetKey,
        relationship,
        socialChanged or rawRelationship == nil,
        at,
        {
            kind = "interaction_recorded",
            eventID = specification.eventID,
        }
    )
    return true, "recorded", Types.NormalizeRelationship(
        record.social.relationships[targetKey],
        targetKey
    )
end
end
require "PNC/Social/RelationshipService/PNC_RelationshipService_Queries"
require "PNC/Social/RelationshipService/PNC_RelationshipService_MemoryCommands"
require "PNC/Social/RelationshipService/PNC_RelationshipService_EventMutation"
-- [folded: PNC_RelationshipService_Consequences.lua]
do
PNC = PNC or {}
PNC.RelationshipConsequences = PNC.RelationshipConsequences or {}

local Consequences = PNC.RelationshipConsequences
local Core = PNC.Core
local EntityRef = PNC.EntityRef

local function debugEnabled()
    return PNC.Config
        and PNC.Config.Relationships
        and PNC.Config.Relationships.DebugSocialEvents == true
end

local function log(message, force)
    if not force and not debugEnabled() then return end
    message = "[PNC RelationshipConsequence] " .. tostring(message)
    if Core and Core.LogInfo then
        Core.LogInfo(message)
    elseif print then
        print(message)
    end
end

local function stateOf(value)
    return tostring(type(value) == "table" and value.state or "unknown")
end

local function playerOwned(record)
    if record.recruited == true then
        return true, "recruited"
    end
    if tostring(record.ownerUsername or "") ~= "" then
        return true, "owner_username"
    end
    if record.ownerOnlineID ~= nil then
        return true, "owner_online_id"
    end
    return false, nil
end

local function wake(record)
    local now = Core and Core.Now and Core.Now() or 0
    if PNC.SimulationClock and PNC.SimulationClock.Wake then
        PNC.SimulationClock.Wake(record, nil, now)
    end
    if PNC.Scheduler and PNC.Scheduler.Schedule then
        PNC.Scheduler.Schedule(
            record,
            now + (tonumber(PNC.Scheduler.SLOT_MS) or 50)
        )
    end
end

-- The relationship state remains directed and target-specific.  We do not
-- convert the whole NPC to tacticalClass=hostile here: that would make an
-- NPC attack unrelated players and faction reconciliation could overwrite it.
-- FactionBehavior.ResolveIntent consumes the resulting personal enemy state
-- for this exact player target.
function Consequences.OnRelationshipChanged(
    record,
    targetKey,
    before,
    after,
    changeSpec
)
    local beforeState
    local afterState
    local crossedEnemy
    local owned
    local ownershipReason
    local action = "none"
    local reason
    if not Core or not Core.IsAuthority
        or Core.IsAuthority() ~= true
    then
        return false, "not_authority"
    end
    if not record or record.alive == false then
        return false, "invalid_record"
    end
    if not EntityRef or not EntityRef.IsPlayer
        or not EntityRef.IsPlayer(targetKey)
    then
        return false, "not_player_target"
    end
    beforeState = stateOf(before)
    afterState = stateOf(after)
    crossedEnemy = afterState == "enemy"
        and beforeState ~= "enemy"
    if afterState ~= "enemy" then
        reason = "state_not_enemy"
    elseif not crossedEnemy then
        reason = "already_enemy"
    else
        owned, ownershipReason = playerOwned(record)
        if owned then
            reason = ownershipReason
        else
            action = "personal_enemy_intent"
            reason = "enemy_threshold_crossed"
            wake(record)
        end
    end
    log(
        "npc=" .. tostring(record.id)
            .. " target=" .. tostring(targetKey)
            .. " event=" .. tostring(
                type(changeSpec) == "table" and changeSpec.eventID or nil
            )
            .. " state=" .. beforeState .. "->" .. afterState
            .. " approval=" .. tostring(
                tonumber(after and after.approval) or 0
            )
            .. " respect=" .. tostring(
                tonumber(after and after.respect) or 0
            )
            .. " action=" .. action
            .. " reason=" .. tostring(reason),
        crossedEnemy
    )
    return crossedEnemy, action, reason
end
end
require "PNC/Social/RelationshipService/PNC_RelationshipService_Maintenance"
require "PNC/Social/RelationshipService/PNC_RelationshipService_PersonalBoundary"

return PNC.Relationships
