--[[
    PNC self-treatment behavior.

    The authority owns this state machine. Live NPCs retreat, perform a
    body-part-specific bandage animation, and cancel when danger closes in.
    Abstract NPCs use the same inventory and wound APIs on a coarse cadence.
]]

PNC = PNC or {}
PNC.BehaviorTreatment = PNC.BehaviorTreatment or {}

local Behavior = PNC.BehaviorTreatment
local Core = PNC.Core
local Const = PNC.Const
local Perception = PNC.Perception
local Animation = PNC.Animation
local MoveIntent = PNC.BehaviorMoveIntent
local CombatTactics = PNC.CombatTactics
local Common = PNC.BehaviorCommon

local function requiresMedicalItem(Treatment, record)
    if Treatment and Treatment.RequiresNPCMedicalItem then
        return Treatment.RequiresNPCMedicalItem(record) == true
    end
    -- Compatibility with isolated/older test compositions. The real
    -- treatment module always exposes the explicit ownership policy.
    return true
end

local BANDAGE_ANIM_BY_PART = {
    Head = "BandageHead",
    Neck = "BandageHead",
    Torso_Upper = "BandageUpperBody",
    Torso_Lower = "BandageLowerBody",
    Groin = "BandageLowerBody",
    UpperArm_L = "BandageLeftArm",
    ForeArm_L = "BandageLeftArm",
    Hand_L = "BandageLeftArm",
    UpperArm_R = "BandageRightArm",
    ForeArm_R = "BandageRightArm",
    Hand_R = "BandageRightArm",
    UpperLeg_L = "BandageLeftLeg",
    LowerLeg_L = "BandageLeftLeg",
    Foot_L = "BandageLeftLeg",
    UpperLeg_R = "BandageRightLeg",
    LowerLeg_R = "BandageRightLeg",
    Foot_R = "BandageRightLeg",
}

function Behavior.ResolveBandageAnimation(partId)
    return BANDAGE_ANIM_BY_PART[tostring(partId or "")]
        or "BandageUpperBody"
end

local function ensureState(record)
    record.runtime = record.runtime or {}
    record.runtime.selfTreatment = record.runtime.selfTreatment or {
        phase = "idle",
        retryAt = 0,
        nextAbstractAt = 0,
    }
    return record.runtime.selfTreatment
end

local function nearest(left, right)
    if not left then return right end
    if not right then return left end
    return (tonumber(right.distSq) or math.huge)
        < (tonumber(left.distSq) or math.huge) and right or left
end

local function findThreat(record, radius)
    local threat
    local hostility = record and record.hostility or {}
    if hostility.attackNPCs ~= false and Perception and Perception.FindNearestEnemyNPC then
        threat = nearest(threat, Perception.FindNearestEnemyNPC(record, radius))
    end
    if Perception and Perception.FindNearestEnemyZombie then
        threat = nearest(threat, Perception.FindNearestEnemyZombie(record, radius))
    end
    if (record.tacticalClass == Const.TACTICAL_CLASS_HOSTILE or hostility.attackPlayers == true)
        and Perception and Perception.FindNearestEnemyPlayer
    then
        threat = nearest(threat, Perception.FindNearestEnemyPlayer(record, radius))
    end
    return threat
end

local function insideSafetyRadius(threat, radius)
    return threat ~= nil
        and (tonumber(threat.distSq) or math.huge)
            <= radius * radius
end

local function clearAction(record, zombie, reason)
    local state = ensureState(record)
    if (state.phase == "bandaging" or state.phase == "ai_ripping")
        and zombie and Animation and Animation.FinishBump
    then
        Animation.FinishBump(zombie, true)
    end
    state.phase = "idle"
    state.partId = nil
    state.bandageType = nil
    state.useSplint = nil
    state.treatmentAction = nil
    state.treatmentPlan = nil
    state.bandageName = nil
    state.startedAt = 0
    state.finishAt = 0
    state.interruptedReason = reason
    record.runtime.tacticalState = nil
    record.runtime.forceSyncEvent = "self_treatment_interrupted"
end

local function yieldToCombat(record, zombie, threat, now)
    local state = ensureState(record)
    if state.phase == "bandaging" or state.phase == "ai_ripping" then
        clearAction(record, zombie, "threat_nearby")
    else
        state.phase = "idle"
        state.interruptedReason = "threat_nearby"
        record.runtime.tacticalState = nil
    end
    state.retryAt = now + (tonumber(Const.SELF_BANDAGE_RETRY_MS) or 5000)
    Common.SetCombatTarget(record, threat, "treatment_threat")
    -- Treatment must never choose movement while an enemy owns the tactical
    -- lane. The combat layer decides whether to counter, shove, or retreat.
    -- Returning false lets that decision happen in this same behavior tick.
    if CombatTactics and CombatTactics.ClearRetreatState then
        CombatTactics.ClearRetreatState(record)
    end
    return false
end

local function startBandage(record, zombie, partId, now)
    local Treatment = PNC.Treatment
    local plan = Treatment and Treatment.ResolveNextAction
        and Treatment.ResolveNextAction(record, record, partId) or nil
    if not plan then
        local splint = Treatment and Treatment.GetNPCSplintPlan and Treatment.GetNPCSplintPlan(record, partId)
        plan = splint or (Treatment and Treatment.GetNPCBandagePlan
            and Treatment.GetNPCBandagePlan(record))
        if not plan and Treatment and Treatment.FindNPCBandage then
            plan = Treatment.FindNPCBandage(record)
        end
        if plan then
            plan.action = splint ~= nil and "splint" or "bandage"
            plan.useSplint = splint ~= nil
        end
    end
    local state = ensureState(record)
    local emitter
    local modData
    local soundKey
    local bandageAnim
    if not plan then return false end
    state.phase = "bandaging"
    state.partId = partId
    state.treatmentAction = plan.action or "bandage"
    state.treatmentPlan = plan
    state.useSplint = plan.action == "splint" or plan.useSplint == true
    state.bandageType = plan.fullType
    state.bandageName = plan.displayName
    state.startedAt = now
    state.finishAt = now + Treatment.GetNPCBandageDuration(record)
    state.interruptedReason = nil
    record.runtime.forceSyncEvent = "self_treatment_started"
    record.activeBehavior = "SelfBandage"
    record.runtime.tacticalState = "self_bandage"
    Common.ClearCombatTarget(record, "self_treatment_started", zombie)
    record.runtime.attackAction = nil
    -- Treatment owns the tactical lane now. A previous melee/ranged action
    -- may have left the short combat presentation lease alive, which made
    -- the nameplate report Fighting while the bandage action was running.
    record.runtime.inCombatUntil = 0
    if MoveIntent and MoveIntent.Hold then
        MoveIntent.Hold(record, "self_bandage")
    end
    bandageAnim = Behavior.ResolveBandageAnimation(partId)
    if zombie and Animation and Animation.PlayBump then
        Animation.PlayBump(
            zombie,
            record,
            bandageAnim,
            {
                leaseUntil = state.finishAt,
            }
        )
    end
    modData = zombie and zombie.getModData
        and zombie:getModData() or nil
    soundKey = tostring(partId) .. ":" .. tostring(state.startedAt)
    if modData then
        -- The local client sees the same body in SP/listen-host worlds. Mark
        -- the authority-started action so snapshot presentation maintains it
        -- instead of selecting the same node a second time.
        modData.PNC_ClientTreatmentAnimKey = soundKey
    end
    emitter = zombie and zombie.getEmitter and zombie:getEmitter() or nil
    if emitter and emitter.playSound then
        emitter:playSound("FirstAidApplyBandage")
        if modData then
            -- Local-authority worlds use the same snapshot presentation path.
            -- Seed its dedupe key so the replicated SFX is not played twice.
            modData.PNC_ClientTreatmentSoundKey = soundKey
        end
    end
    return true
end

local function tickAbstract(record, now, partId)
    local state = ensureState(record)
    local Treatment = PNC.Treatment
    if now < (tonumber(state.nextAbstractAt) or 0) then return false end
    if record.runtime.target ~= nil
        or now < (tonumber(record.runtime.inCombatUntil) or 0)
    then
        state.nextAbstractAt = now
            + (tonumber(Const.ABSTRACT_SELF_BANDAGE_INTERVAL_MS) or 30000)
        return false
    end
    local plan = Treatment and Treatment.ResolveNextAction
        and Treatment.ResolveNextAction(record, record, partId) or nil
    if not plan then
        if requiresMedicalItem(Treatment, record)
            and (not Treatment or not Treatment.HasNPCBandage
                or not Treatment.HasNPCBandage(record))
        then
            if PNC.NeedSupplyBridge and PNC.NeedSupplyBridge.EnsureMedical then
                PNC.NeedSupplyBridge.EnsureMedical(record, "BANDAGE", partId, false)
            end
            return false
        end
    end
    state.nextAbstractAt = now
        + (tonumber(Const.ABSTRACT_SELF_BANDAGE_INTERVAL_MS) or 30000)
    local applied = false
    if plan and Treatment and Treatment.ExecuteResolvedAction then
        applied = Treatment.ExecuteResolvedAction(record, record, partId, plan) == true
    elseif Treatment and Treatment.TryNPCBandage then
        applied = Treatment.TryNPCBandage(record, partId) == true
    end
    if applied then
        state.phase = "abstract"
        state.partId = partId
        state.bandageName = nil
        record.activeBehavior = "AbstractSelfTreatment"
        return true
    end
    return false
end

Behavior.Internal = Behavior.Internal or {}
Behavior.Internal.Tick = {
    Core = Core,
    Const = Const,
    Perception = Perception,
    Animation = Animation,
    MoveIntent = MoveIntent,
    CombatTactics = CombatTactics,
    ensureState = ensureState,
    findThreat = findThreat,
    insideSafetyRadius = insideSafetyRadius,
    clearAction = clearAction,
    yieldToCombat = yieldToCombat,
    startBandage = startBandage,
    tickAbstract = tickAbstract,
    requiresMedicalItem = requiresMedicalItem,
}
require "PNC/Core/Behaviors/PNC_Behavior_Treatment_Tick"
function Behavior.BuildSnapshot(record)
    local state = record and record.runtime and record.runtime.selfTreatment or nil
    if not state then return nil end
    return {
        phase = state.phase,
        partId = state.partId,
        bandageType = state.bandageType,
        useSplint = state.useSplint == true,
        bandageName = state.bandageName,
        startedAt = state.startedAt,
        finishAt = state.finishAt,
        interruptedReason = state.interruptedReason,
        lastResult = state.lastResult,
    }
end

return Behavior
