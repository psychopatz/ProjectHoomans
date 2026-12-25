-- Restore sparse Hoomans durable deltas onto a newly promoted Core-backed record.

local Codec = require "PNC/Core/Base/PNC_RecordCodec"
local HealthRepository = require "PNC/Core/Health/PNC_HealthRepository"
local SkillsRepository = require "PNC/Core/Skills/PNC_SkillsRepository"
local CompanionRecordRepository =
    require "PNC/Core/Commands/PNC_CompanionRecordRepository"
local CombatRecordRepository =
    require "PNC/Core/Combat/PNC_CombatRecordRepository"
local BodyRepository = require "PNC/Core/Presence/PNC_BodyRepository"
local TravelRepository = require "PNC/Core/Travel/PNC_TravelRepository"

PNC = PNC or {}
PNC.Persistence = PNC.Persistence or {}
local Extension = PNC.Persistence.CoreActorExtension or {}
PNC.Persistence.CoreActorExtension = Extension

local function deepCopy(value)
    if Extension.Internal and type(Extension.Internal.DeepCopy) == "function" then
        return Extension.Internal.DeepCopy(value)
    end
    if PNC.Core and type(PNC.Core.DeepCopy) == "function" then
        return PNC.Core.DeepCopy(value)
    end
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do
        out[k] = deepCopy(v)
    end
    return out
end

--- Restore sparse Hoomans durable deltas onto a newly promoted Core-backed record.
function Extension.Apply(record, ext)
    if type(record) ~= "table" or type(ext) ~= "table" then
        return record
    end
    if ext.uniqueDefinitionId ~= nil then
        record.uniqueDefinitionId = Codec.normalizeString(ext.uniqueDefinitionId)
    end
    if ext.uniqueDefinitionVersion ~= nil then
        record.uniqueDefinitionVersion = math.max(
            1, math.floor(Codec.normalizeNumber(ext.uniqueDefinitionVersion, 1))
        )
    end
    if ext.tacticalClass ~= nil then
        record.tacticalClass = PNC.Types and PNC.Types.NormalizeTacticalClass
            and PNC.Types.NormalizeTacticalClass(ext.tacticalClass)
            or tostring(ext.tacticalClass)
    end
    if type(ext.hostility) == "table" then
        record.hostility = CombatRecordRepository.NormalizeHostility(
            ext.hostility, record.tacticalClass
        )
    end

    record.recruited = ext.recruited == true
    if ext.ownerUsername ~= nil then
        record.ownerUsername = Codec.normalizeString(ext.ownerUsername)
    end
    if ext.ownerCharacterUUID ~= nil then
        record.ownerCharacterUUID = Codec.normalizeString(ext.ownerCharacterUUID)
    end

    if type(ext.spawn) == "table" then
        record.spawnX = Codec.normalizeNumber(ext.spawn.x, record.x)
        record.spawnY = Codec.normalizeNumber(ext.spawn.y, record.y)
        record.spawnZ = Codec.normalizeNumber(ext.spawn.z, record.z)
    end
    if type(ext.anchor) == "table" then
        record.anchorX = Codec.normalizeNumber(ext.anchor.x, record.x)
        record.anchorY = Codec.normalizeNumber(ext.anchor.y, record.y)
        record.anchorZ = Codec.normalizeNumber(ext.anchor.z, record.z)
    end

    CompanionRecordRepository.RestoreDirective(record, {
        patrolPoints = ext.patrolPoints,
        patrolIndex = ext.patrolIndex,
        orderSpec = ext.orderSpec,
    })

    if type(ext.travel) == "table" then
        local activeTravel, journeyID = TravelRepository.RestoreRecord(
            record,
            ext,
            CompanionRecordRepository.IsFollowing(record)
        )
        if activeTravel then
            CompanionRecordRepository.SetTravelOrder(record, journeyID)
            local meta = record.travel and record.travel.metadata or nil
            local arrival = record.travel and record.travel.arrivalAction or nil
            if type(meta) == "table" and meta.purpose == "return_home" then
                record.runtime = record.runtime or {}
                local baseId = meta.baseId
                    or (type(arrival) == "table" and arrival.baseId)
                    or nil
                record.runtime.homeBaseId = baseId or record.runtime.homeBaseId
                record.runtime.homeState = "RETURNING_HOME"
                record.runtime.homeJourneyId = journeyID
                record.runtime.followOrderActive = nil
                if type(arrival) == "table" and arrival.type == "colony_home" then
                    record.standingOrder = {
                        kind = "colony_home",
                        baseId = tostring(baseId or ""),
                        x = tonumber(arrival.x),
                        y = tonumber(arrival.y),
                        z = tonumber(arrival.z) or tonumber(record.z) or 0,
                        radius = math.max(1, tonumber(arrival.radius) or 3),
                        homeZoneId = arrival.homeZoneId,
                        stockpileNodeId = arrival.stockpileNodeId,
                    }
                end
            end
        end
    elseif type(record.orderSpec) == "table"
        and tostring(record.orderSpec.kind or "")
            == tostring(PNC.Const and PNC.Const.ORDER_TRAVEL or "travel")
        and record.travel == nil
    then
        -- Older saves persisted orderSpec={kind="travel"} without the journey
        -- payload. Repair the dangling travel order to colony_home so colonists
        -- resume returning home instead of freezing in an empty travel state.
        local communityID = (type(record.affiliation) == "table"
            and record.affiliation.communityID) or record.communityID
        if communityID ~= nil and tostring(communityID) ~= "" then
            record.orderSpec = {
                kind = "colony_home",
                baseId = "",
                x = tonumber(record.anchorX) or tonumber(record.x) or 0,
                y = tonumber(record.anchorY) or tonumber(record.y) or 0,
                z = tonumber(record.anchorZ) or tonumber(record.z) or 0,
                radius = 3,
            }
        else
            record.orderSpec = nil
        end
    end

    if type(ext.health) == "table" then
        HealthRepository.RestoreHealth(record, ext.health)
    end
    if ext.alive == false then
        record.alive = false
    end
    if type(ext.stamina) == "table" then
        HealthRepository.RestoreStamina(ext.stamina, record)
    end

    if ext.weaponMode ~= nil or ext.attackType ~= nil then
        record.weaponMode = tostring(ext.weaponMode or record.weaponMode or "melee")
        record.attackType = CombatRecordRepository.NormalizeAttackType(
            ext.attackType, record.weaponMode
        )
    end

    if type(ext.allowedJobs) == "table" then
        record.allowedJobs = deepCopy(ext.allowedJobs)
    end
    if type(ext.jobPriorities) == "table" then
        record.jobPriorities = deepCopy(ext.jobPriorities)
    end
    if type(ext.sosState) == "table" and ext.sosState.active == true then
        record.sosState = deepCopy(ext.sosState)
    end

    if type(ext.progression) == "table" then
        local progression = SkillsRepository.NormalizeProgression(ext.progression)
        progression.recruited = record.recruited == true
        SkillsRepository.RestoreRecord(record, progression)
    end
    if type(ext.skillBaseLevels) == "table" then
        record.skillBaseLevels = SkillsRepository.NormalizeBaseLevels(
            ext.skillBaseLevels
        )
    end
    if ext.recipeKnowledge ~= nil and PNC.RecipeKnowledge
        and type(PNC.RecipeKnowledge.Normalize) == "function"
    then
        record.recipeKnowledge = PNC.RecipeKnowledge.Normalize(ext.recipeKnowledge)
        if record.runtime then record.runtime.recipeKnowledgeIndex = nil end
    end

    if type(ext.conditionStats) == "table" and PNC.ConditionStats
        and type(PNC.ConditionStats.NormalizeState) == "function"
    then
        record.conditionStats = PNC.ConditionStats.NormalizeState(
            ext.conditionStats, 0
        )
    end
    if type(ext.npcTraits) == "table" and PNC.NPCTraits
        and type(PNC.NPCTraits.NormalizeSet) == "function"
    then
        record.npcTraits = PNC.NPCTraits.NormalizeSet(ext.npcTraits)
        if type(PNC.NPCTraits.Fingerprint) == "function" then
            record.npcTraitFingerprint = PNC.NPCTraits.Fingerprint(record.npcTraits)
        end
    end
    if ext.vanillaTraitsAuthored == true and type(ext.vanillaTraits) == "table"
        and PNC.PlayerNeedsModel
        and type(PNC.PlayerNeedsModel.NormalizeTraits) == "function"
    then
        record.vanillaTraits = PNC.PlayerNeedsModel.NormalizeTraits(ext.vanillaTraits)
        record.vanillaTraitsAuthored = true
    end
    if ext.dynamicTraitsAuthored == true and type(ext.dynamicTraits) == "table"
        and PNC.ConditionStats
        and type(PNC.ConditionStats.NormalizeTraits) == "function"
    then
        record.dynamicTraits = PNC.ConditionStats.NormalizeTraits(ext.dynamicTraits)
        record.dynamicTraitsAuthored = true
        if PNC.NPCTraits and type(PNC.NPCTraits.Fingerprint) == "function" then
            record.dynamicTraitFingerprint =
                PNC.NPCTraits.Fingerprint(record.dynamicTraits)
        end
    end

    CompanionRecordRepository.RestoreMarkers(record, ext)
    if type(ext.generation) == "table" then
        record.generation = deepCopy(ext.generation)
    end
    if ext.corpse ~= nil or record.alive == false then
        BodyRepository.RestoreCorpse(record, ext.corpse)
    end
    return record
end
