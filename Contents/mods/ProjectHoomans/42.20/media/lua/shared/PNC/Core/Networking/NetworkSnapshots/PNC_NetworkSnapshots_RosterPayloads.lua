--[[
    PNC Network Snapshots - Roster Payloads
    Builds compact roster and death-marker snapshots.
]]

local Network = PNC.Network
local Parts = Network.Internal.SnapshotParts
local Core = PNC.Core
local Const = PNC.Const
local Stamina = PNC.Stamina
local Identity = PNC.Identity
local Settings = PNC.Sandbox
local Equipment = PNC.Equipment
local buildIdentityOwnershipSummary =
    Parts.BuildIdentityOwnershipSummary
local buildStaminaRecoverySummary = Parts.BuildStaminaRecoverySummary

function Network.BuildRosterSnapshot(record, includeTravelRoute, leanPortrait)
    local aiState
    local inCombat
    local staminaInfo
    local identity
    local ownership
    local radioGear
    if type(record) ~= "table" then
        return nil
    end
    if record.runtimeView == true then leanPortrait = false end
    aiState, inCombat = Parts.ResolveAIState(record)
    staminaInfo = Stamina and Stamina.BuildSnapshot and Stamina.BuildSnapshot(record) or {}
    identity = Parts.BuildIdentitySummary(record)
    ownership = buildIdentityOwnershipSummary(record)
    radioGear = Equipment and Equipment.RadioGear
        and Equipment.RadioGear.Describe
        and Equipment.RadioGear.Describe(record) or nil
    return {
        interestDetailed = false,
        id = record.id,
        displayName = identity.displayName,
        archetypeID = identity.archetypeID,
        archetypeLabel = identity.archetypeLabel,
        identitySeed = identity.identitySeed,
        factionID = ownership.factionID,
        colonyOwned = ownership.colonyOwned,
        portraitRef = leanPortrait == true
            and Network.Internal.GetPortraitReference(record) or nil,
        portrait = leanPortrait ~= true and Identity
            and Identity.BuildPortraitSummary
            and Identity.BuildPortraitSummary(record)
            or nil,
        tacticalClass = record.tacticalClass,
        hostility = Parts.BuildHostilitySummary
            and Parts.BuildHostilitySummary(record) or nil,
        organizationalFaction =
            Parts.BuildOrganizationalFactionSummary(record),
        worldDiscovery = Parts.BuildWorldDiscoverySummary(record),
        presenceState = record.presenceState,
        presenceRevision = record.presenceRevision,
        replicaSequence = record.runtime
            and record.runtime.replicaSequence or nil,
        zombieTargetable = Settings
            and Settings.CanZombieTargetRecord
            and Settings.CanZombieTargetRecord(record)
            or false,
        x = record.x,
        y = record.y,
        z = record.z,
        orderKind = record.orderSpec and record.orderSpec.kind or nil,
        attackType = record.attackType or "auto",
        ownerUsername = ownership.ownerUsername,
        ownerOnlineID = ownership.ownerOnlineID,
        radioGear = radioGear,
        hpCurrent = record.health and record.health.current or nil,
        hpMax = record.health and record.health.max or nil,
        healthState = record.health and record.health.state or nil,
        staminaCurrent = staminaInfo.current,
        staminaMax = staminaInfo.max,
        staminaBaseMax = staminaInfo.baseMax,
        staminaState = staminaInfo.state,
        staminaRecovery = buildStaminaRecoverySummary(record),
        encumbranceLevel = staminaInfo.encumbranceLevel,
        encumbranceRatio = staminaInfo.encumbranceRatio,
        aiState = aiState,
        inCombat = inCombat,
        recruited = ownership.recruited,
        relationshipCategory = record.generation
                and record.generation.relationshipKind == "lover"
            and "Lover" or nil,
        startingRelationship = record.generation
            and record.generation.source == "starting_companion_trait"
            and {
                kind = record.generation.relationshipKind,
                since = record.generation.relationshipSince,
            } or nil,
        persist = record.persist ~= false,
        travel = Parts.BuildTravelSummary(record, includeTravelRoute ~= false),
        mapPresentation = Parts.BuildMapPresentationSummary(record),
    }
end

function Network.BuildDeathMarkerSnapshot(marker)
    if type(marker) ~= "table"
        or marker.id == nil
        or marker.lifecycleOnly == true
    then
        return nil
    end
    return {
        interestDetailed = false,
        id = tostring(marker.id),
        displayName = tostring(marker.name or marker.id),
        tacticalClass = "dead",
        presenceState = Const.PRESENCE_CORPSE,
        alive = false,
        deathMarker = true,
        colonyOwned = marker.colonyOwned == true,
        factionID = marker.factionID,
        colonist = marker.colonyOwned == true,
        infected = marker.infected == true,
        portrait = marker.portrait and Core.DeepCopy(marker.portrait) or nil,
        corpseToken = marker.corpseToken,
        createdWorldHour = marker.createdWorldHour,
        x = tonumber(marker.x) or 0,
        y = tonumber(marker.y) or 0,
        z = tonumber(marker.z) or 0,
        hpCurrent = 0,
        hpMax = 0,
        healthState = "dead",
        aiState = "Dead",
        inCombat = false,
        recruited = false,
        persist = true,
    }
end

return Network
