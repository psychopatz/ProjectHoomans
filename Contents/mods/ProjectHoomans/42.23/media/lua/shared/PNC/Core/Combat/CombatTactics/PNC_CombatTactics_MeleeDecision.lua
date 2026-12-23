-- Pressure, stamina, shove, and retreat decisions before melee attacks.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const
local Skills = PNC.Skills
local Stamina = PNC.Stamina

local function resolveCentroid(record, target, radius)
    if Internal.BuildUnifiedThreatCentroid then
        return Internal.BuildUnifiedThreatCentroid(record, target, radius)
    end
    if Internal.BuildZombieThreatCentroid then
        return Internal.BuildZombieThreatCentroid(record, radius)
    end
    return target and target.x or nil, target and target.y or nil, target and 1 or 0
end

function Tactics.PreAttackDecision(record, zombie, target, effectiveMode, equipmentInfo)
    local report
    local state
    local now
    local dist
    local meleeLane
    local isZombieTarget
    local grounded
    local sourceX
    local sourceY
    local centroidCount
    local skillID
    local meleeSkill
    local pressureTolerance
    local shouldShove
    local canSpendMelee
    local retreatMinPressure
    local continued
    local continueReason
    local defenseRadius
    local safetyRadius
    local rangedSafeRadius
    local safetyBuffer
    local retreatDistance
    local retreatOwnsAttack
    local staminaRatio
    local burstMode
    if not record or not zombie or not target then
        return false, nil, nil
    end
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    isZombieTarget = target.kind == "zombie"
    dist = math.sqrt(tonumber(target.distSq)
        or Core.DistanceSq(record.x, record.y, target.x, target.y))
    local style = Tactics.GetCombatStyleProfile
        and Tactics.GetCombatStyleProfile(record, now) or nil
    local spacingMult = tonumber(style and style.spacingMult) or 1.0
    defenseRadius = tonumber(Const.NPC_ZOMBIE_DEFENSE_RADIUS) or 2.2
    safetyRadius = math.max(
        defenseRadius,
        (tonumber(Const.COMBAT_RECOVERY_SAFETY_RADIUS) or 4.6) * spacingMult
    )
    rangedSafeRadius = math.max(
        safetyRadius,
        (tonumber(Const.COMBAT_RANGED_RECOVERY_SAFETY_RADIUS) or 6.2) * spacingMult
    )
    safetyBuffer = tonumber(Const.COMBAT_RETREAT_SAFETY_BUFFER) or 0.25
    meleeLane = effectiveMode == "melee"
        or (
            effectiveMode == "mixed"
            and dist <= (tonumber(Const.MELEE_RANGE) or 1.3) * 1.1
        )
    retreatOwnsAttack = meleeLane
        or state.reengagePending == true
        or state.lowStaminaPhase ~= nil
        or state.phase == "strafe"
    report = Internal.AssessThreat(record, target)
    staminaRatio = tonumber(report and report.staminaRatio) or 1
    retreatMinPressure = tonumber(Const.COMBAT_TACTICAL_RETREAT_MIN_PRESSURE) or 2
    if retreatOwnsAttack then
        continued, continueReason = Internal.ContinueLockedRetreat(
            record, zombie, target, state, now
        )
        if continued then
            return true, continueReason or state.reason or "combat_retreat", nil
        end
        if continueReason == "retreat_stalled" then
            if Tactics.NeedsRecoveryRetreat(record) then
                state.lowStaminaPhase = "recover"
                if dist >= defenseRadius or (tonumber(state.retreatStallCount) or 0) >= 2 then
                    if Tactics.BeginStaminaRecovery then
                        Tactics.BeginStaminaRecovery(
                            record,
                            "recovering_stamina_safe"
                        )
                    end
                    record.runtime.combatTactical.decision = "recovering_stamina_safe"
                    Internal.RequestHold(record, zombie, "recovering_stamina_safe")
                    return true, "recovering_stamina_safe", nil
                end
            end
            return false, continueReason, nil
        end
    end
    if state.lowStaminaPhase == "recover" then
        local activeSafe = meleeLane and safetyRadius or rangedSafeRadius
        if Tactics.CanReengage(record) then
            if Tactics.EndStaminaRecovery then
                Tactics.EndStaminaRecovery(record)
            end
            state.lowStaminaPhase = nil
            state.lowStaminaAttackUntil = 0
        elseif isZombieTarget
            and dist <= (tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35)
            and (tonumber(report.surroundedCount) or 0) <= 2
            and not Tactics.IsGroundTarget(target)
        then
            -- Winded survival reflex: push an immediate closing threat back
            -- before peeling away so a winded NPC does not eat a free bite.
            record.runtime.combatTactical.decision = "winded_defensive_shove"
            return false, "winded_defensive_shove", "shove"
        elseif dist < activeSafe or (tonumber(report.surroundedCount) or 0) >= 1 then
            sourceX, sourceY, centroidCount = resolveCentroid(
                record, target, Const.COMBAT_HORDE_RADIUS
            )
            retreatDistance = math.max(2.6, activeSafe - dist + safetyBuffer)
            burstMode = (dist < defenseRadius and staminaRatio > 0.18) and "run" or "walk"
            record.runtime.combatTactical.decision = "exhausted_recovery_retreat"
            continued, continueReason = Internal.StartRetreat(
                record, zombie, target, retreatDistance, burstMode, 0.35,
                tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 1100,
                "exhausted_recovery_retreat", "retreat",
                sourceX, sourceY, record.z, activeSafe, true
            )
            if continued then state.lowStaminaPhase = "retreat" end
            return continued, continueReason, nil
        else
            if Tactics.BeginStaminaRecovery then
                Tactics.BeginStaminaRecovery(
                    record,
                    "recovering_stamina_safe"
                )
            end
            record.runtime.combatTactical.decision = "recovering_stamina_safe"
            Internal.RequestHold(record, zombie, "recovering_stamina_safe")
            return true, "recovering_stamina_safe", nil
        end
    end
    -- Damage-reactive kiting / evasive strafing runs for ALL matchups
    -- (zombies, NPC-NPC, Player-NPC) before weapon-specific attack arbitration.
    if Internal.TryCombatDamageKite
        and Internal.TryCombatDamageKite(
            record, zombie, target, state, now, report, dist, effectiveMode
        )
    then
        return true, state.reason or "combat_damage_kite", nil
    end
    if isZombieTarget
        and Internal.TryNearMissRetreat(record, zombie, target, state, now, report)
    then
        return true, state.reason or "near_miss_kite", nil
    end
    -- Proactive swarm / surround peel: break out by running BEFORE taking
    -- damage when surrounded by 3+ zombies or hostile humans (even at low
    -- stamina as long as > 5 stamina remains).
    if (tonumber(report.surroundedCount) or 0)
        >= (tonumber(Const.COMBAT_SURROUND_COUNT) or 3)
        and now >= (tonumber(state.swarmKiteCooldownUntil) or 0)
    then
        sourceX, sourceY, centroidCount = resolveCentroid(
            record, target, Const.COMBAT_HORDE_RADIUS
        )
        burstMode = Internal.StaminaCurrent(record) > 5 and "run" or "walk"
        record.runtime.combatTactical.decision = "swarm_surround_kite"
        continued, continueReason = Internal.StartRetreat(
            record, zombie, target,
            4.2 + math.min(tonumber(centroidCount) or 0, 5) * 0.35,
            burstMode, 0.5,
            tonumber(Const.COMBAT_KITE_DAMAGE_LOCK_MS) or 850,
            "swarm_surround_kite",
            Tactics.NeedsRecoveryRetreat(record) and "retreat" or nil,
            sourceX, sourceY, record.z, safetyRadius, true
        )
        if continued then
            state.swarmKiteCooldownUntil = now
                + (tonumber(Const.COMBAT_SWARM_KITE_COOLDOWN_MS) or 900)
            if Tactics.NeedsRecoveryRetreat(record) then
                state.lowStaminaPhase = "retreat"
            end
            if Internal.NotifyTacticalCallout then
                Internal.NotifyTacticalCallout(
                    record, "swarm_peel", target, now, report.surroundedCount
                )
            end
            return true, continueReason or "swarm_surround_kite", nil
        end
    end
    -- Unify stamina recovery kiting across melee, mixed, and ranged modes and
    -- across zombies, NPCs, and players so NPCs peel back at 35% stamina.
    if not meleeLane then
        if Tactics.NeedsRecoveryRetreat(record) then
            if dist < rangedSafeRadius or report.pressureCount >= 1 then
                sourceX, sourceY, centroidCount = resolveCentroid(
                    record, target, Const.COMBAT_HORDE_RADIUS
                )
                burstMode = (dist < 3.0 and staminaRatio > 0.18) and "run" or "walk"
                record.runtime.combatTactical.decision = "recovering_stamina"
                continued, continueReason = Internal.StartRetreat(
                    record, zombie, target,
                    math.max(3.0, rangedSafeRadius - dist + safetyBuffer)
                        + math.min(tonumber(centroidCount) or 0, 5) * 0.25,
                    burstMode, 0.5,
                    math.max(650, tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 1100),
                    "recovering_stamina", "retreat",
                    sourceX, sourceY, record.z, rangedSafeRadius, true
                )
                if continued then
                    state.lowStaminaPhase = "retreat"
                    return true, continueReason or "recovering_stamina", nil
                end
            end
            state.lowStaminaPhase = "recover"
            if Tactics.BeginStaminaRecovery then
                Tactics.BeginStaminaRecovery(record, "recovering_stamina_safe")
            end
            record.runtime.combatTactical.decision = "recovering_stamina_safe"
            Internal.RequestHold(record, zombie, "recovering_stamina_safe")
            return true, "recovering_stamina_safe", nil
        end
        return false, nil, nil
    end
    grounded = isZombieTarget and Tactics.IsGroundTarget(target) or false
    if isZombieTarget
        and not grounded
        and now <= (tonumber(state.nearMissUntil) or 0)
        and report.pressureCount < retreatMinPressure
        and dist <= (tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35)
    then
        state.nearMissUntil = 0
        record.runtime.combatTactical.decision = "lone_threat_counter"
        return false, "lone_threat_counter", "shove"
    end
    skillID = Skills and Skills.ResolveWeaponSkill
        and Skills.ResolveWeaponSkill(
            record,
            record.equipment and record.equipment.primaryFullType,
            "melee"
        ) or "Strength"
    meleeSkill = Skills and Skills.GetLevel
        and Skills.GetLevel(record, skillID) or 0
    pressureTolerance = 2
        + math.floor(math.min(meleeSkill, 9) / 3)
        + (equipmentInfo and equipmentInfo.hasWeapon and 1 or 0)
        + (tonumber(style and style.crowdToleranceDelta) or 0)
    pressureTolerance = math.max(1, math.min(
        tonumber(Const.COMBAT_PRESSURE_COUNT) or 4,
        pressureTolerance
    ))
    shouldShove = isZombieTarget
        and not grounded
        and dist <= (tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35)
        and report.surroundedCount
            < (tonumber(Const.COMBAT_SURROUND_COUNT) or 3)
        and report.pressureCount
            >= (tonumber(Const.COMBAT_SHOVE_PRESSURE_COUNT) or 2)
        and (
            equipmentInfo == nil
            or equipmentInfo.hasWeapon ~= true
            or report.pressureCount > pressureTolerance
        )
        and not Tactics.NeedsRecoveryRetreat(record)
    if shouldShove then
        record.runtime.combatTactical.decision = "pressure_shove"
        record.runtime.combatTactical.meleeSkill = meleeSkill
        record.runtime.combatTactical.pressureTolerance = pressureTolerance
        return false, "pressure_shove", "shove"
    end

    canSpendMelee = not Stamina
        or not Stamina.CanSpendAttack
        or Stamina.CanSpendAttack(record, "melee", skillID)
    if Tactics.NeedsRecoveryRetreat(record) and not grounded then
        sourceX, sourceY, centroidCount = resolveCentroid(
            record, target, Const.COMBAT_HORDE_RADIUS
        )
        retreatDistance = math.max(3.2, safetyRadius - dist + safetyBuffer)
            + math.min(tonumber(centroidCount) or 0, 5) * 0.25
        burstMode = (dist < defenseRadius and staminaRatio > 0.18) and "run" or "walk"
        record.runtime.combatTactical.decision = "recovering_stamina"
        continued, continueReason = Internal.StartRetreat(
            record, zombie, target,
            retreatDistance, burstMode, 0.45,
            math.max(700, tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 1100),
            "recovering_stamina", "retreat",
            sourceX, sourceY, record.z, safetyRadius, true
        )
        if continued then
            state.lowStaminaPhase = "retreat"
            return true, continueReason or "recovering_stamina", nil
        end
        -- Physically cornered / retreat rejected: allow an emergency counter
        -- so the NPC never stands frozen while trapped against a wall.
        if not canSpendMelee then
            record.runtime.emergencyMeleeUntil = now + 300
        end
        record.runtime.combatTactical.decision = "cornered_exhausted_counter"
        return false, "cornered_exhausted_counter", nil
    end
    record.runtime.combatTactical.decision = grounded
        and "ground_finisher_window" or "melee_commit_window"
    record.runtime.combatTactical.meleeSkill = meleeSkill
    record.runtime.combatTactical.pressureTolerance = pressureTolerance
    return false, nil, grounded and "ground" or nil
end

return Tactics
