-- Shared retreat state and public combat-pressure markers.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const
local Perception = PNC.Perception

local STAMINA_RECOVERY_EMOTE_KEYS = {
    "UI_PNC_Recovery_Panting",
    "UI_PNC_Recovery_Gasping",
    "UI_PNC_Recovery_BreathingHeavily",
    "UI_PNC_Recovery_CatchingBreath",
    "UI_PNC_Recovery_Huffing",
    "UI_PNC_Recovery_Winded",
}

local function recoverySeed(record)
    local identity = record and (
        record.id or record.npcID or record.entityKey or record.name
    ) or "npc"
    local numeric = tonumber(identity)
    local text
    local hash
    local index
    if numeric ~= nil then
        return math.abs(math.floor(numeric))
    end
    text = tostring(identity)
    hash = 0
    for index = 1, #text do
        hash = (hash * 31 + (string.byte(text, index) or 0)) % 2147483647
    end
    return hash
end

local function ensureRecoveryState(record)
    local runtime
    if not record then return nil end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    runtime.combatRecovery = runtime.combatRecovery or {}
    return runtime.combatRecovery
end

function Tactics.BeginStaminaRecovery(record, reason)
    local state = ensureRecoveryState(record)
    local sessionID
    local emoteIndex
    if not state then return nil end
    if state.active == true and state.emoteKey then
        return state
    end
    sessionID = (tonumber(state.sessionId) or 0) + 1
    emoteIndex = ((recoverySeed(record) + sessionID - 1)
        % #STAMINA_RECOVERY_EMOTE_KEYS) + 1
    state.active = true
    state.sessionId = sessionID
    state.emoteKey = STAMINA_RECOVERY_EMOTE_KEYS[emoteIndex]
    state.reason = tostring(reason or "stamina_recovery")
    state.startedAt = Core.Now()
    return state
end

function Tactics.EndStaminaRecovery(record)
    local runtime = record and record.runtime or nil
    local state = runtime and runtime.combatRecovery or nil
    if not state or state.active ~= true then return false end
    state.active = false
    state.emoteKey = nil
    state.reason = nil
    state.endedAt = Core.Now()
    return true
end

function Tactics.BuildStaminaRecoverySnapshot(record)
    local runtime = record and record.runtime or nil
    local state = runtime and runtime.combatRecovery or nil
    return {
        active = state and state.active == true or false,
        sessionId = tonumber(state and state.sessionId) or 0,
        emoteKey = state and state.active == true and state.emoteKey or nil,
    }
end

function Tactics.IsStaminaRecoveryReason(reason)
    reason = tostring(reason or "")
    return reason == "recovering_stamina"
        or reason == "exhausted_recovery_retreat"
end

local function resolveImmediateZombieThreat(record)
    local threat
    local now = Core.Now and Core.Now() or 0
    if not record or not Perception then return nil end
    if Perception.ResolveRecentAttacker then
        threat = Perception.ResolveRecentAttacker(record, now)
        if threat and threat.kind == "zombie" then
            return threat
        end
    end
    if Perception.FindImmediateZombieThreat then
        threat = Perception.FindImmediateZombieThreat(record)
        if threat and threat.kind == "zombie" then
            return threat
        end
    end
    return nil
end

function Internal.EnsureRetreatState(record)
    local runtime
    local state
    if not record then
        return nil
    end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    state = runtime.combatRetreat or {}
    runtime.combatRetreat = state
    state.phase = state.phase or nil
    state.reason = state.reason or nil
    state.lockUntil = tonumber(state.lockUntil) or 0
    state.goalX = state.goalX ~= nil and tonumber(state.goalX) or nil
    state.goalY = state.goalY ~= nil and tonumber(state.goalY) or nil
    state.goalZ = state.goalZ ~= nil and tonumber(state.goalZ) or nil
    state.goalMode = state.goalMode or nil
    state.goalStopDistance = tonumber(state.goalStopDistance) or 0.8
    state.vectorX = state.vectorX ~= nil and tonumber(state.vectorX) or nil
    state.vectorY = state.vectorY ~= nil and tonumber(state.vectorY) or nil
    state.damagePressureUntil = tonumber(state.damagePressureUntil) or 0
    state.attackPressureUntil = tonumber(state.attackPressureUntil) or 0
    state.lastZombieAttackAt = tonumber(state.lastZombieAttackAt) or 0
    state.lastZombieAttackX = state.lastZombieAttackX ~= nil
        and tonumber(state.lastZombieAttackX) or nil
    state.lastZombieAttackY = state.lastZombieAttackY ~= nil
        and tonumber(state.lastZombieAttackY) or nil
    state.lastZombieAttackZ = state.lastZombieAttackZ ~= nil
        and tonumber(state.lastZombieAttackZ) or nil
    state.lastZombieAttackOutcome = state.lastZombieAttackOutcome or nil
    state.lastZombieDamageAt = tonumber(state.lastZombieDamageAt) or 0
    state.lastZombieDamageX = state.lastZombieDamageX ~= nil and tonumber(state.lastZombieDamageX) or nil
    state.lastZombieDamageY = state.lastZombieDamageY ~= nil and tonumber(state.lastZombieDamageY) or nil
    state.lastZombieDamageZ = state.lastZombieDamageZ ~= nil and tonumber(state.lastZombieDamageZ) or nil
    state.lastDamageAt = tonumber(state.lastDamageAt) or 0
    state.lastDamageKind = state.lastDamageKind or nil
    state.lastDamageAttackType = state.lastDamageAttackType or nil
    state.lastDamageAmount = tonumber(state.lastDamageAmount) or 0
    state.lastDamageX = state.lastDamageX ~= nil and tonumber(state.lastDamageX) or nil
    state.lastDamageY = state.lastDamageY ~= nil and tonumber(state.lastDamageY) or nil
    state.lastDamageZ = state.lastDamageZ ~= nil and tonumber(state.lastDamageZ) or nil
    state.damageKiteCooldownUntil = tonumber(state.damageKiteCooldownUntil) or 0
    state.swarmKiteCooldownUntil = tonumber(state.swarmKiteCooldownUntil) or 0
    state.footworkCooldownUntil = tonumber(state.footworkCooldownUntil) or 0
    state.strafeCooldownUntil = tonumber(state.strafeCooldownUntil) or 0
    state.strafeDir = tonumber(state.strafeDir) or 1
    state.nearMissUntil = tonumber(state.nearMissUntil) or 0
    state.lastNearMissAt = tonumber(state.lastNearMissAt) or 0
    state.lastNearMissX = state.lastNearMissX ~= nil
        and tonumber(state.lastNearMissX) or nil
    state.lastNearMissY = state.lastNearMissY ~= nil
        and tonumber(state.lastNearMissY) or nil
    state.lastNearMissZ = state.lastNearMissZ ~= nil
        and tonumber(state.lastNearMissZ) or nil
    state.approachActive = state.approachActive == true
    state.recoveryMode = state.recoveryMode or nil
    state.retreatDistance = tonumber(state.retreatDistance) or nil
    state.safetyRadius = tonumber(state.safetyRadius) or nil
    state.reengagePending = state.reengagePending == true
    state.hordeSurvivalPending = state.hordeSurvivalPending == true
    state.hordeSurvivalOriginX = state.hordeSurvivalOriginX ~= nil
        and tonumber(state.hordeSurvivalOriginX) or nil
    state.hordeSurvivalOriginY = state.hordeSurvivalOriginY ~= nil
        and tonumber(state.hordeSurvivalOriginY) or nil
    state.hordeSurvivalMinDistance =
        tonumber(state.hordeSurvivalMinDistance) or nil
    state.lowStaminaPhase = state.lowStaminaPhase or nil
    state.lowStaminaAttackUntil = tonumber(state.lowStaminaAttackUntil) or 0
    state.refreshAt = tonumber(state.refreshAt) or 0
    state.startedAt = tonumber(state.startedAt) or 0
    state.lastProgressAt = tonumber(state.lastProgressAt) or 0
    state.lastX = state.lastX ~= nil and tonumber(state.lastX) or nil
    state.lastY = state.lastY ~= nil and tonumber(state.lastY) or nil
    state.retryAt = tonumber(state.retryAt) or 0
    state.herdPhase = state.herdPhase or "none"
    state.herdPhaseEnteredAt = tonumber(state.herdPhaseEnteredAt) or 0
    state.herdThinTargetId = state.herdThinTargetId or nil
    state.herdThinCommitUntil = tonumber(state.herdThinCommitUntil) or 0
    state.herdLastScanAt = tonumber(state.herdLastScanAt) or 0
    state.pullHeadingX = state.pullHeadingX ~= nil and tonumber(state.pullHeadingX) or nil
    state.pullHeadingY = state.pullHeadingY ~= nil and tonumber(state.pullHeadingY) or nil
    return state
end

function Internal.ClearActiveRetreat(record, state)
    if state then
        state.phase = nil
        state.reason = nil
        state.lockUntil = 0
        state.goalX = nil
        state.goalY = nil
        state.goalZ = nil
        state.goalMode = nil
        state.goalStopDistance = 0.8
        state.vectorX = nil
        state.vectorY = nil
        state.recoveryMode = nil
        state.retreatDistance = nil
        state.safetyRadius = nil
        state.reengagePending = false
        state.refreshAt = 0
        state.startedAt = 0
        state.lastProgressAt = 0
        state.lastX = nil
        state.lastY = nil
    end
    if record
        and PNC.BehaviorMoveIntent
        and PNC.BehaviorMoveIntent.ReleaseLock
    then
        PNC.BehaviorMoveIntent.ReleaseLock(record, "combat_retreat")
    end
    if record then
        record.runtime = record.runtime or {}
        record.runtime.retreatMode = false
        if record.runtime.staminaRecoveryMode == "retreat" then
            record.runtime.staminaRecoveryMode = nil
        end
        if record.runtime.tacticalState == "retreat" or record.runtime.tacticalState == "avoid_horde" then
            record.runtime.tacticalState = nil
        end
    end
end

function Internal.SetRetreatState(record, enabled, recoveryMode)
    if not record then
        return
    end
    record.runtime = record.runtime or {}
    record.runtime.retreatMode = enabled == true
    record.runtime.staminaRecoveryMode = enabled == true and recoveryMode or nil
    record.runtime.tacticalState = enabled == true and (recoveryMode or "retreat") or nil
end

function Internal.StaminaCurrent(record)
    if record and record.stamina then
        return tonumber(record.stamina.current) or math.huge
    end
    return math.huge
end

function Tactics.ClearRetreatState(record)
    local state = Internal.EnsureRetreatState(record)
    Internal.ClearActiveRetreat(record, state)
    if state then
        state.retryAt = 0
        state.lowStaminaPhase = nil
        state.lowStaminaAttackUntil = 0
        state.herdPhase = "none"
        state.herdPhaseEnteredAt = 0
        state.herdThinTargetId = nil
        state.herdThinCommitUntil = 0
        state.herdLastScanAt = 0
        state.pullHeadingX = nil
        state.pullHeadingY = nil
    end
    Tactics.EndStaminaRecovery(record)
end

local function resolveShieldSafeRatio()
    local sb = PNC.Sandbox
    if sb and type(sb.NPCZombieDamageModelEnabled) == "function"
        and sb.NPCZombieDamageModelEnabled() == false
    then
        return 0
    end
    if sb and type(sb.NPCZombieDamageStaminaStartRatio) == "function" then
        return tonumber(sb.NPCZombieDamageStaminaStartRatio()) or 0.30
    end
    return 0.30
end

function Tactics.CanReengage(record)
    local current = Internal.StaminaCurrent(record)
    local stamina = record and record.stamina
    local maximum = tonumber(stamina and stamina.max) or 0
    local currentThreshold = tonumber(Const.COMBAT_EXHAUSTED_REENGAGE_CURRENT) or 55
    local safeRatio = resolveShieldSafeRatio()
    local ratioThreshold = math.max(
        tonumber(Const.COMBAT_REENGAGE_STAMINA_RATIO) or 0.58,
        safeRatio > 0 and (safeRatio + 0.15) or 0
    )
    local threshold = currentThreshold
    if maximum > 0 then
        threshold = math.max(threshold, maximum * ratioThreshold)
    end
    return current >= threshold
end

function Tactics.IsHordeAttackRetreatTriggered(state, report, now)
    local hordeCount = math.max(
        tonumber(report and report.worldHordeCount) or 0,
        tonumber(report and report.hordeCount) or 0,
        tonumber(report and report.visibleHordeCount) or 0
    )
    local hordeThreshold = tonumber(Const.COMBAT_HORDE_COUNT) or 4
    return state ~= nil
        and hordeCount >= hordeThreshold
        and tonumber(state.attackPressureUntil) >= (tonumber(now) or Core.Now())
end

function Tactics.ShouldInterruptAttackForRetreat(record)
    local runtime = record and record.runtime or nil
    local state = Internal.EnsureRetreatState(record)
    local now
    local target
    local zombieThreat
    local report
    if not state then
        return false, nil
    end
    if state.phase == "retreat" then
        return true, state.reason or "combat_retreat"
    end
    now = Core.Now and Core.Now() or 0
    local hasAttackPressure = (tonumber(state.attackPressureUntil) or 0) >= now
    local hasDamagePressure = (tonumber(state.damagePressureUntil) or 0) >= now
        and now >= (tonumber(state.damageKiteCooldownUntil) or 0)
    -- O(1) early exit when no recent attack/damage pressure is active.
    if not hasAttackPressure and not hasDamagePressure then
        return false, nil
    end
    runtime = record.runtime or {}
    target = runtime.target
    zombieThreat = resolveImmediateZombieThreat(record)
    if zombieThreat then
        target = zombieThreat
        if PNC.BehaviorCommon
            and PNC.BehaviorCommon.SetCombatTarget
        then
            PNC.BehaviorCommon.SetCombatTarget(
                record,
                zombieThreat,
                "combat_retreat_probe"
            )
        end
    end
    if hasDamagePressure then
        return true, state.lastDamageKind == "zombie"
            and "zombie_damage_retreat" or "combat_damage_kite"
    end
    if not target or not Internal.AssessThreat then
        return false, nil
    end
    report = Internal.AssessThreat(record, target)
    if Tactics.IsHordeAttackRetreatTriggered(state, report, now) then
        return true, state.lastZombieAttackOutcome == "damaged"
            and "zombie_damage_retreat" or "near_miss_kite"
    end
    if (tonumber(report and report.surroundedCount) or 0)
        >= (tonumber(Const.COMBAT_SURROUND_COUNT) or 3)
        and now >= (tonumber(state.swarmKiteCooldownUntil) or 0)
    then
        return true, "swarm_surround_kite"
    end
    return false, nil
end

function Tactics.MarkCombatDamage(
    record,
    attackerKind,
    sourceX,
    sourceY,
    sourceZ,
    amount,
    now,
    attackType
)
    local state = Internal.EnsureRetreatState(record)
    local kind = tostring(attackerKind or "zombie")
    now = tonumber(now) or Core.Now()
    if not state then
        return
    end
    state.lastDamageAt = now
    state.lastDamageKind = kind
    state.lastDamageAttackType = attackType and tostring(attackType) or nil
    state.lastDamageAmount = tonumber(amount) or 0
    state.lastDamageX = sourceX ~= nil and tonumber(sourceX) or nil
    state.lastDamageY = sourceY ~= nil and tonumber(sourceY) or nil
    state.lastDamageZ = sourceZ ~= nil and tonumber(sourceZ) or nil
    if kind == "zombie" then
        state.lastZombieDamageAt = now
        state.lastZombieDamageX = state.lastDamageX
        state.lastZombieDamageY = state.lastDamageY
        state.lastZombieDamageZ = state.lastDamageZ
        state.lastZombieAttackAt = now
        state.lastZombieAttackX = state.lastDamageX
        state.lastZombieAttackY = state.lastDamageY
        state.lastZombieAttackZ = state.lastDamageZ
        state.lastZombieAttackOutcome = "damaged"
    end
    state.attackPressureUntil = now
        + (tonumber(Const.COMBAT_KITE_DAMAGE_PRESSURE_MS) or 2500)
    state.damagePressureUntil = state.attackPressureUntil
end

function Tactics.MarkZombieDamage(record, sourceX, sourceY, sourceZ, now)
    Tactics.MarkCombatDamage(
        record, "zombie", sourceX, sourceY, sourceZ, 0, now, "melee"
    )
end

function Tactics.MarkZombieNearMiss(record, sourceX, sourceY, sourceZ, now)
    local state = Internal.EnsureRetreatState(record)
    now = tonumber(now) or Core.Now()
    if not state then return end
    state.lastNearMissAt = now
    state.lastNearMissX = sourceX ~= nil and tonumber(sourceX) or nil
    state.lastNearMissY = sourceY ~= nil and tonumber(sourceY) or nil
    state.lastNearMissZ = sourceZ ~= nil and tonumber(sourceZ) or nil
    state.lastZombieAttackAt = now
    state.lastZombieAttackX = state.lastNearMissX
    state.lastZombieAttackY = state.lastNearMissY
    state.lastZombieAttackZ = state.lastNearMissZ
    state.lastZombieAttackOutcome = "near_miss"
    state.attackPressureUntil = now
        + (tonumber(Const.COMBAT_KITE_DAMAGE_PRESSURE_MS) or 2500)
    state.nearMissUntil = now
        + (tonumber(Const.COMBAT_KITE_NEAR_MISS_WINDOW_MS) or 1400)
end

-- Cached personality-driven combat style scalars (recomputed every 2000ms or
-- on HP-band shift; zero per-tick allocations). Reuses existing numeric
-- record.personality (bravery, aggression, loyalty, compassion) so NPCs fight
-- distinctively without creating a parallel AI brain.
function Tactics.GetCombatStyleProfile(record, now)
    if type(record) ~= "table" then
        return {
            archetype = "skirmisher",
            crowdToleranceDelta = 0,
            spacingMult = 1.0,
            allyPeelBonus = 1.25,
            groundFinishPressureMax = 1,
        }
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    local rt = record.runtime
    if type(rt) ~= "table" then
        rt = {}
        record.runtime = rt
    end
    local hp = record.health
    local hpMax = tonumber(hp and hp.max) or 100
    local hpCur = tonumber(hp and hp.current)
    local hpRatio = (hpCur ~= nil and hpMax > 0) and (hpCur / hpMax) or 1.0
    local hpBand = hpRatio <= 0.35 and 0 or (hpRatio <= 0.65 and 1 or 2)
    local cached = rt.combatStyle
    if type(cached) == "table"
        and cached.hpBand == hpBand
        and now < (tonumber(cached.expiresAt) or 0)
    then
        return cached
    end
    local p = type(record.personality) == "table" and record.personality
        or (type(record.traits) == "table" and record.traits) or nil
    local bravery = tonumber(p and p.bravery) or 0.50
    local aggression = tonumber(p and p.aggression) or 0.50
    local loyalty = tonumber(p and p.loyalty) or 0.50
    local compassion = tonumber(p and p.compassion) or 0.50
    if bravery > 1 then bravery = bravery / 100 end
    if aggression > 1 then aggression = aggression / 100 end
    if loyalty > 1 then loyalty = loyalty / 100 end
    if compassion > 1 then compassion = compassion / 100 end

    local archetype = "skirmisher"
    local crowdDelta = 0
    local spacingMult = 1.0
    local allyPeel = 1.25
    local groundMax = 1

    if hpBand == 0 or bravery < 0.35 then
        archetype = "cautious"
        crowdDelta = -1
        spacingMult = hpBand == 0 and 1.30 or 1.18
        allyPeel = 1.05 + math.max(0, loyalty - 0.5) * 0.8
        groundMax = 1
    elseif bravery >= 0.70 and aggression >= 0.55 then
        archetype = "vanguard"
        crowdDelta = 1
        spacingMult = 0.88
        allyPeel = 1.55 + math.max(0, loyalty - 0.5) * 0.6
        groundMax = 2
    elseif (loyalty >= 0.70 or compassion >= 0.70) then
        archetype = "loyal"
        crowdDelta = bravery >= 0.55 and 1 or 0
        spacingMult = 1.0
        allyPeel = 2.0 + math.max(0, compassion - 0.5) * 0.4
        groundMax = bravery >= 0.60 and 2 or 1
    end

    if type(cached) ~= "table" then
        cached = {}
        rt.combatStyle = cached
    end
    cached.archetype = archetype
    cached.crowdToleranceDelta = crowdDelta
    cached.spacingMult = spacingMult
    cached.allyPeelBonus = allyPeel
    cached.groundFinishPressureMax = groundMax
    cached.hpBand = hpBand
    cached.expiresAt = now + 2000
    return cached
end

function Tactics.NeedsRecoveryRetreat(record)
    local current = Internal.StaminaCurrent(record)
    local stamina = record and record.stamina
    local maximum = tonumber(stamina and stamina.max) or 0
    if maximum > 0 then
        local safeRatio = resolveShieldSafeRatio()
        local triggerRatio = math.max(
            tonumber(Const.COMBAT_RETREAT_STAMINA_RATIO) or 0.35,
            safeRatio > 0 and math.min(0.45, safeRatio + 0.05) or 0
        )
        if (current / maximum) <= triggerRatio then
            return true
        end
    end
    return current < (tonumber(Const.COMBAT_RETREAT_STAMINA_CURRENT) or 35)
end

return Tactics
