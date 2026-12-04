local BodyBinding = require "PNC/Core/Networking/PNC_MultiplayerBodyBinding"
-- Shared presence payload builder provider.
local Network = PNC.Network
local H = Network.Internal.PresencePayload
if not H then return Network end
local Core = H.Core
local Equipment = PNC.Equipment
local Stamina = H.Stamina
local Firearms = H.Firearms
local Settings = H.Settings
local buildTravelSummary = H.BuildTravelSummary
local resolveAIState = H.ResolveAIState
local buildCommandFeedback = H.BuildCommandFeedback
local buildCorpseHaulDiagnostic = H.BuildCorpseHaulDiagnostic
local buildBandageFeedback = H.BuildBandageFeedback
local buildActionInformation = H.BuildActionInformation
local buildStaminaRecoverySummary = H.BuildStaminaRecoverySummary
local buildVisualState = H.BuildVisualState
local buildPathDebugState = H.BuildPathDebugState
local buildCampResourceDebugState = H.BuildCampResourceDebugState
local buildSeatingDebugState = H.BuildSeatingDebugState
local buildIdentityOwnershipSummary = H.BuildIdentityOwnershipSummary
local buildHostilitySummary = H.BuildHostilitySummary
    or (Network.Internal.SnapshotParts
        and Network.Internal.SnapshotParts.BuildHostilitySummary)
if not H.BuildCombatDebugDelta then
    require "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_PresencePayload_CombatDebug"
end
local buildCombatDebugDelta = H.BuildCombatDebugDelta

function Network.BuildPresenceDelta(record)
    local aiState
    local inCombat
    local bodyBinding
    local liveBodyOnlineID
    local liveBodyLease
    local now = Core.Now()
    local rt = record.runtime
    local recRev = tonumber(record.recordRevision) or 0
    local invRev = tonumber(record.inventory and record.inventory.revision) or 0
    local memo = rt and rt._presenceDeltaMemo or nil
    if not memo or memo.recRev ~= recRev then
        memo = {
            recRev = recRev,
            invRev = -1,
            bucket250 = -1,
            bucket500 = -1,
            ownership = buildIdentityOwnershipSummary(record),
        }
        if rt then rt._presenceDeltaMemo = memo end
    end
    local ownership = memo.ownership
    if memo.invRev ~= invRev then
        memo.invRev = invRev
        memo.radioGear = Equipment and Equipment.RadioGear
            and Equipment.RadioGear.Describe
            and Equipment.RadioGear.Describe(record) or nil
    end
    local radioGear = memo.radioGear
    local bucket250 = math.floor(now / 250)
    if memo.bucket250 ~= bucket250 or memo.lastJob ~= record.activeJob then
        memo.bucket250 = bucket250
        memo.lastJob = record.activeJob
        memo.travel = buildTravelSummary(record, false)
        memo.workPresentation = Equipment
            and Equipment.BuildWorkPresentationSummary
            and Equipment.BuildWorkPresentationSummary(record)
            or nil
    end
    -- Read live record.stamina directly to avoid both a 250ms stale stamina
    -- readout in SP/MP and a per-250ms table allocation from BuildSnapshot.
    local staminaInfo = type(record.stamina) == "table" and record.stamina
        or (Stamina and Stamina.BuildSnapshot and Stamina.BuildSnapshot(record))
        or {}
    local bucket500 = math.floor(now / 500)
    local seatingRef = record.runtime and record.runtime.seating or nil
    if memo.bucket500 ~= bucket500
        or memo.campStateRef ~= record.campState
        or memo.orderSpecRef ~= record.orderSpec
        or memo.seatingRef ~= seatingRef
    then
        memo.bucket500 = bucket500
        memo.campStateRef = record.campState
        memo.orderSpecRef = record.orderSpec
        memo.seatingRef = seatingRef
        memo.campResourceDebug = buildCampResourceDebugState(record)
        memo.seatingDebug = buildSeatingDebugState(record)
    end
    local firearmState = Firearms and Firearms.BuildDebugState
        and Firearms.BuildDebugState(record)
        or nil
    local vehiclePassenger = record.runtime and record.runtime.vehiclePassenger or nil
    local medicalCareState = PNC.Treatment
        and PNC.Treatment.BuildMedicalCareSnapshot
        and PNC.Treatment.BuildMedicalCareSnapshot(record) or nil
    aiState, inCombat = resolveAIState(record)
    bodyBinding, liveBodyOnlineID, liveBodyLease =
        BodyBinding.Projection(record)
    local pathDebugState
    local lastPathDebugAt = record.runtime
        and tonumber(record.runtime.pathDebugReplicatedAt) or 0
    if lastPathDebugAt <= 0 or now - lastPathDebugAt >= 350 then
        pathDebugState = buildPathDebugState(record)
        if record.runtime then
            record.runtime.pathDebugReplicatedAt = now
        end
    end
    local combatDebugState = buildCombatDebugDelta(
        record,
        inCombat,
        now,
        firearmState
    )
    return {
        deltaKind = "presence",
        interestDetailed = true,
        id = record.id,
        x = record.x,
        y = record.y,
        z = record.z,
        -- Keep the compact ownership identity on presence deltas as well as
        -- roster/detail payloads. A client may first learn an NPC through a
        -- mobile presence update, so conversation and map UI must not infer
        -- membership from the tactical class.
        tacticalClass = record.tacticalClass,
        hostility = buildHostilitySummary
            and buildHostilitySummary(record) or nil,
        factionID = ownership.factionID,
        colonyOwned = ownership.colonyOwned,
        recruited = ownership.recruited,
        ownerUsername = ownership.ownerUsername,
        ownerOnlineID = ownership.ownerOnlineID,
        radioGear = radioGear,
        presenceState = record.presenceState,
        zombieTargetable = Settings
            and Settings.CanZombieTargetRecord
            and Settings.CanZombieTargetRecord(record)
            or false,
        alive = record.alive,
        hpCurrent = record.health and record.health.current or nil,
        hpMax = record.health and record.health.max or nil,
        healthState = record.health and record.health.state or nil,
        attackType = record.attackType or "auto",
        commandFeedback = buildCommandFeedback(record),
        corpseHaulManualDiagnostic = buildCorpseHaulDiagnostic(record),
        bandageFeedback = buildBandageFeedback(record),
        actionInformation = buildActionInformation(record),
        staminaRecovery = buildStaminaRecoverySummary(record),
        treatmentState = PNC.BehaviorTreatment
            and PNC.BehaviorTreatment.BuildSnapshot
            and PNC.BehaviorTreatment.BuildSnapshot(record) or nil,
        medicalCareState = medicalCareState,
        recentDamageUntil = record.health and record.health.recentDamageUntil or 0,
        recentDamageType = record.health and record.health.recentDamageType or nil,
        staminaCurrent = staminaInfo.current,
        staminaMax = staminaInfo.max,
        staminaBaseMax = staminaInfo.baseMax,
        staminaState = staminaInfo.state,
        staminaVisibleUntil = staminaInfo.visibleUntil,
        encumbranceLevel = staminaInfo.encumbranceLevel,
        encumbranceRatio = staminaInfo.encumbranceRatio,
        presenceRevision = record.presenceRevision,
        replicaSequence = record.runtime
            and record.runtime.replicaSequence or nil,
        liveBodyInstanceID = record.liveBodyInstanceID,
        bodyBinding = bodyBinding,
        liveBodyOnlineID = liveBodyOnlineID,
        liveBodyLease = liveBodyLease,
        aiState = aiState,
        activeBehavior = record.activeBehavior,
        inCombat = inCombat,
        attackMode = record.runtime and record.runtime.target ~= nil or false,
        -- `combat` was never a local in this builder. That made every
        -- presence delta report a false stance, so multiplayer replicas could
        -- not honor the combat lease even while the server had one active.
        combatStance = record.runtime
            and (record.runtime.combatStance == true or inCombat == true)
            or inCombat == true,
        firearmState = firearmState,
        vehiclePassenger = vehiclePassenger and {
            active = vehiclePassenger.active == true,
            vehicleId = vehiclePassenger.vehicleId,
            seat = vehiclePassenger.seat,
            ownerOnlineID = vehiclePassenger.ownerOnlineID,
            boardedAt = vehiclePassenger.boardedAt,
        } or nil,
        visualState = buildVisualState(record),
        -- Presence deltas omit the full clothing projection, but work-held
        -- state must refresh while a live job is running.
        workPresentation = memo.workPresentation,
        pathDebugState = pathDebugState,
        combatDebugState = combatDebugState,
        campResourceDebug = memo.campResourceDebug,
        seatingDebug = memo.seatingDebug,
        secondaryChannel = PNC.SecondaryChannel
            and type(PNC.SecondaryChannel.BuildDeltaPayload) == "function"
            and PNC.SecondaryChannel.BuildDeltaPayload(record, now) or nil,
        travel = memo.travel,
    }
end


-- Combat damage is a high-frequency mutation. It must replicate the
-- authoritative health/wound result, but it does not need to rebuild the
-- inventory, skills, appearance, route, and debug projections carried by a
-- detailed snapshot. Keep this payload merge-compatible with the client
-- snapshot cache so UI and remote incapacitation state update immediately.
function Network.BuildCombatDamageDelta(record)
    local health = record and record.health or {}
    local runtime = record and record.runtime or {}
    local bodyBinding, liveBodyOnlineID, liveBodyLease =
        BodyBinding.Projection(record)
    local wounds = PNC.NPCWounds
    local bodyHealth = wounds and wounds.BuildSnapshot
        and wounds.BuildSnapshot(record) or nil
    local staminaInfo = Stamina and Stamina.BuildSnapshot
        and Stamina.BuildSnapshot(record) or {}
    local visualState = buildVisualState and buildVisualState(record) or nil
    return {
        deltaKind = "combat_damage",
        interestDetailed = true,
        id = record and record.id or nil,
        x = record and record.x or nil,
        y = record and record.y or nil,
        z = record and record.z or nil,
        presenceState = record and record.presenceState or nil,
        alive = record and record.alive or false,
        hpCurrent = health.current,
        hpMax = health.max,
        healthState = health.state,
        staminaCurrent = staminaInfo.current,
        staminaMax = staminaInfo.max,
        staminaState = staminaInfo.state,
        staminaVisibleUntil = staminaInfo.visibleUntil,
        recentDamageUntil = health.recentDamageUntil or 0,
        recentDamageType = health.recentDamageType,
        bodyHealth = bodyHealth,
        activeJob = record and record.activeJob or nil,
        activeBehavior = record and record.activeBehavior or nil,
        inCombat = true,
        attackMode = runtime.target ~= nil or runtime.attackAction ~= nil,
        combatStance = runtime.combatStance == true
            or runtime.target ~= nil
            or runtime.attackAction ~= nil,
        visualState = visualState,
        weaponFullType = record and record.equipment
            and record.equipment.primaryFullType or nil,
        presenceRevision = record and record.presenceRevision or nil,
        replicaSequence = runtime.replicaSequence,
        liveBodyInstanceID = record and record.liveBodyInstanceID or nil,
        bodyBinding = bodyBinding,
        liveBodyOnlineID = liveBodyOnlineID,
        liveBodyLease = liveBodyLease,
    }
end

return Network
