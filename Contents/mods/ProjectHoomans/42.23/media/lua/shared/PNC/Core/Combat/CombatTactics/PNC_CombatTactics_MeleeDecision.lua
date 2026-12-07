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

function Tactics.PreAttackDecision(record, zombie, target, effectiveMode, equipmentInfo)
    local report
    local state
    local now
    local dist
    local meleeLane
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
    local safetyRadius
    local safetyBuffer
    local retreatDistance
    local retreatOwnsAttack
    if not record or not zombie or not target or target.kind ~= "zombie" then
        return false, nil, nil
    end
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    dist = math.sqrt(tonumber(target.distSq)
        or Core.DistanceSq(record.x, record.y, target.x, target.y))
    safetyRadius = tonumber(Const.NPC_ZOMBIE_DEFENSE_RADIUS) or 2.2
    safetyBuffer = tonumber(Const.COMBAT_RETREAT_SAFETY_BUFFER) or 0.25
    meleeLane = effectiveMode == "melee"
        or (
            effectiveMode == "mixed"
            and dist <= (tonumber(Const.MELEE_RANGE) or 1.3) * 1.1
        )
    retreatOwnsAttack = meleeLane
        or state.reengagePending == true
        or state.lowStaminaPhase ~= nil
    report = Internal.AssessThreat(record, target)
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
                if dist >= safetyRadius or (tonumber(state.retreatStallCount) or 0) >= 2 then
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
        if Tactics.CanReengage(record) then
            if Tactics.EndStaminaRecovery then
                Tactics.EndStaminaRecovery(record)
            end
            state.lowStaminaPhase = nil
            state.lowStaminaAttackUntil = 0
        elseif dist < safetyRadius then
            retreatDistance = math.max(0.8, safetyRadius - dist + safetyBuffer)
            record.runtime.combatTactical.decision = "exhausted_recovery_retreat"
            continued, continueReason = Internal.StartRetreat(
                record, zombie, target, retreatDistance, "walk", 0.3,
                tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 1100,
                "exhausted_recovery_retreat", "retreat",
                nil, nil, nil, safetyRadius, true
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
    -- This check intentionally runs for ranged and mixed records before their
    -- weapon-specific attack arbitration. Otherwise a successful shot can
    -- consume the tick and the next shot can erase the retreat opportunity.
    if Internal.TryNearMissRetreat(record, zombie, target, state, now, report) then
        return true, state.reason or "near_miss_kite", nil
    end
    -- Unify exhausted recovery retreat across melee, mixed, and ranged modes
    -- so low-stamina shooters also peel back and recover instead of firing at 0.
    if not meleeLane then
        if Tactics.NeedsRecoveryRetreat(record) then
            local rangedSafe = math.max(safetyRadius, 3.8)
            if dist < rangedSafe or report.pressureCount >= retreatMinPressure then
                sourceX, sourceY, centroidCount = Internal.BuildZombieThreatCentroid(
                    record, Const.COMBAT_HORDE_RADIUS
                )
                record.runtime.combatTactical.decision = "recovering_stamina"
                continued, continueReason = Internal.StartRetreat(
                    record, zombie, target,
                    math.max(2.6, rangedSafe - dist + safetyBuffer)
                        + math.min(tonumber(centroidCount) or 0, 5) * 0.25,
                    "walk", 0.5,
                    math.max(650, tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 450),
                    "recovering_stamina", "retreat",
                    sourceX, sourceY, record.z, rangedSafe, true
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
    grounded = Tactics.IsGroundTarget(target)
    if not grounded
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
    pressureTolerance = math.min(
        tonumber(Const.COMBAT_PRESSURE_COUNT) or 4,
        pressureTolerance
    )
    shouldShove = not grounded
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
    if Tactics.NeedsRecoveryRetreat(record)
        and report.pressureCount >= retreatMinPressure
    then
        sourceX, sourceY, centroidCount = Internal.BuildZombieThreatCentroid(
            record, Const.COMBAT_HORDE_RADIUS
        )
        record.runtime.combatTactical.decision = "recovering_stamina"
        continued, continueReason = Internal.StartRetreat(
            record, zombie, target,
            2.8 + math.min(tonumber(centroidCount) or 0, 5) * 0.35,
            "walk", 0.6,
            math.max(650, tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 450),
            "recovering_stamina", "retreat",
            sourceX, sourceY, record.z, safetyRadius, true
        )
        if continued then state.lowStaminaPhase = "retreat" end
        return continued, continueReason, nil
    end
    if Tactics.NeedsRecoveryRetreat(record) and not grounded then
        if state.lowStaminaPhase ~= "counter" then
            state.lowStaminaPhase = "counter"
            state.lowStaminaAttackUntil = now
                + (tonumber(Const.COMBAT_EXHAUSTED_COUNTER_MS) or 1800)
        end
        if now < (tonumber(state.lowStaminaAttackUntil) or 0) then
            record.runtime.combatTactical.decision = "exhausted_lone_counter"
            if not canSpendMelee then
                record.runtime.emergencyMeleeUntil = now + 300
            end
            return false, "exhausted_lone_counter", nil
        end
        retreatDistance = math.max(4.5, safetyRadius - dist + safetyBuffer)
        record.runtime.combatTactical.decision = "exhausted_recovery_retreat"
        continued, continueReason = Internal.StartRetreat(
            record, zombie, target, retreatDistance, "walk", 0.3,
            tonumber(Const.COMBAT_KITE_RETREAT_LOCK_MS) or 1100,
            "exhausted_recovery_retreat", "retreat",
            nil, nil, nil, safetyRadius, true
        )
        if continued then state.lowStaminaPhase = "retreat" end
        return continued, continueReason, nil
    end
    record.runtime.combatTactical.decision = grounded
        and "ground_finisher_window" or "melee_commit_window"
    record.runtime.combatTactical.meleeSkill = meleeSkill
    record.runtime.combatTactical.pressureTolerance = pressureTolerance
    return false, nil, grounded and "ground" or nil
end

return Tactics
