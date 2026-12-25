-- Lateral strafing, combat damage kiting, and near-miss retreat triggers.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}
local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}
local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const

local TACTICAL_CALLOUT_OPTS = { enemyCount = 1 }

function Internal.NotifyTacticalCallout(record, maneuverKind, target, now, enemyCount)
    if not Internal._isAuthority() then return false end
    local callouts = PNC and PNC.ConvoEngine
        and PNC.ConvoEngine.CombatTargetCallouts or nil
    if not callouts or type(callouts.OnTacticalManeuver) ~= "function" then
        return false
    end
    TACTICAL_CALLOUT_OPTS.enemyCount = math.max(1, tonumber(enemyCount) or 1)
    local ok, emitted = pcall(
        callouts.OnTacticalManeuver,
        record,
        maneuverKind,
        target,
        now,
        TACTICAL_CALLOUT_OPTS
    )
    return ok and emitted == true
end

local function recordHealthRatio(record)
    local health = record and record.health or nil
    local maxHp = tonumber(health and health.max) or 100
    if maxHp <= 0 then return 1 end
    local curHp = tonumber(health and health.current)
    if curHp == nil then return 1 end
    return curHp / maxHp
end

function Internal.StartLateralStrafe(record, zombie, target, state, distance, mode, lockMs, reason)
    local now = Core.Now()
    if not record or not zombie or not target or not state then
        return false, nil
    end
    if now < (tonumber(state.retryAt) or 0) then
        return false, "retreat_stalled"
    end
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local rz = tonumber(target.z) or tonumber(record.z) or 0
    local dx = (tonumber(target.x) or rx) - rx
    local dy = (tonumber(target.y) or ry) - ry
    local len = math.sqrt((dx * dx) + (dy * dy))
    if len <= 0.001 then
        return false, nil
    end
    local dir = (tonumber(state.strafeDir) or 1) >= 0 and 1 or -1
    local px = (-dy / len) * dir
    local py = (dx / len) * dir
    local dist = tonumber(distance) or (tonumber(Const.COMBAT_RANGED_STRAFE_DISTANCE) or 2.2)
    local candX = rx + px * dist
    local candY = ry + py * dist
    local tq = PNC.TraversalQuery
    local canUse = true
    if tq and tq.CanOccupy and tq.CanStep then
        canUse = tq.CanOccupy(candX, candY, rz)
            and tq.CanStep(rx, ry, record.z or rz, candX, candY, rz)
        if not canUse then
            dir = -dir
            px = -px
            py = -py
            candX = rx + px * dist
            candY = ry + py * dist
            canUse = tq.CanOccupy(candX, candY, rz)
                and tq.CanStep(rx, ry, record.z or rz, candX, candY, rz)
        end
    end
    if not canUse then
        return false, "strafe_blocked"
    end
    -- Alternate direction on subsequent strafes so movement stays evasive.
    state.strafeDir = -dir
    state.phase = "strafe"
    state.reason = reason or "ranged_evasive_strafe"
    state.lockUntil = now + math.max(180, tonumber(lockMs) or (tonumber(Const.COMBAT_RANGED_STRAFE_LOCK_MS) or 600))
    state.goalX = candX
    state.goalY = candY
    state.goalZ = rz
    state.goalMode = mode or "walk"
    state.goalStopDistance = 0.3
    state.recoveryMode = nil
    state.safetyRadius = nil
    state.reengagePending = false
    state.refreshAt = now + 220
    state.startedAt = now
    state.lastProgressAt = now
    state.lastX = zombie and zombie.getX and zombie:getX() or rx
    state.lastY = zombie and zombie.getY and zombie:getY() or ry
    Internal.SetRetreatState(record, true, nil)
    if not Internal.RequestMove(
        record, zombie, candX, candY, rz, state.goalMode,
        state.goalStopDistance, state.reason,
        Internal._combatRetreatIntentOptions(state)
    ) then
        Internal.ClearActiveRetreat(record, state)
        state.retryAt = now + 450
        return false, "retreat_rejected"
    end
    return true, state.reason
end

function Internal.TryCombatDamageKite(record, zombie, target, state, now, report, dist, effectiveMode)
    if not state or not target then
        return false, nil
    end
    if (tonumber(state.damagePressureUntil) or 0) < now then
        return false, nil
    end
    if now < (tonumber(state.damageKiteCooldownUntil) or 0) then
        return false, nil
    end
    local damageKind = tostring(state.lastDamageKind or target.kind or "zombie")
    local attackType = tostring(state.lastDamageAttackType or "")
    local staminaRatio = tonumber(report and report.staminaRatio) or 1
    local isRangedHit = attackType == "ranged"
        or (damageKind ~= "zombie" and (tonumber(dist) or 0) > 3.2)
    local hpRatio = recordHealthRatio(record)
    local lowHpThreshold = tonumber(Const.COMBAT_RANGED_LOW_HP_RATIO) or 0.45
    local cooldownMs = tonumber(Const.COMBAT_DAMAGE_KITE_COOLDOWN_MS) or 1200

    if isRangedHit then
        -- Under gunfire/ranged fire: fall back to break LOS when low HP,
        -- otherwise strafe laterally so the NPC doesn't stand still eating shots.
        if hpRatio <= lowHpThreshold then
            local fallbackMode = staminaRatio > 0.20 and "run" or "walk"
            local started, startReason = Internal.StartRetreat(
                record, zombie, target,
                6.0, fallbackMode, 0.6,
                950, "ranged_low_hp_fallback", nil,
                state.lastDamageX, state.lastDamageY, state.lastDamageZ,
                7.5, false
            )
            if started then
                state.damagePressureUntil = 0
                state.attackPressureUntil = 0
                state.damageKiteCooldownUntil = now + cooldownMs
                Internal.NotifyTacticalCallout(record, "ranged_low_hp_fallback", target, now, 1)
                return true, startReason or "ranged_low_hp_fallback"
            end
        end
        local strafeMode = staminaRatio > 0.35 and "run" or "walk"
        local strafed, strafeReason = Internal.StartLateralStrafe(
            record, zombie, target, state,
            tonumber(Const.COMBAT_RANGED_STRAFE_DISTANCE) or 2.2,
            strafeMode,
            tonumber(Const.COMBAT_RANGED_STRAFE_LOCK_MS) or 600,
            "ranged_evasive_strafe"
        )
        if strafed then
            state.damagePressureUntil = 0
            state.attackPressureUntil = 0
            state.damageKiteCooldownUntil = now + cooldownMs
            Internal.NotifyTacticalCallout(record, "ranged_strafe", target, now, 1)
            return true, strafeReason or "ranged_evasive_strafe"
        end
    end

    local hordeCount = math.max(
        tonumber(report and report.hordeCount) or 0,
        tonumber(report and report.worldHordeCount) or 0
    )
    local surroundedCount = tonumber(report and report.surroundedCount) or 0
    local isHorde = hordeCount >= (tonumber(Const.COMBAT_HORDE_COUNT) or 4)
    local sourceX, sourceY = state.lastDamageX, state.lastDamageY
    if (isHorde or surroundedCount >= 2) and Internal.BuildUnifiedThreatCentroid then
        local cx, cy, count = Internal.BuildUnifiedThreatCentroid(
            record, target, Const.COMBAT_HORDE_RADIUS
        )
        if cx ~= nil and cy ~= nil and (tonumber(count) or 0) > 0 then
            sourceX, sourceY = cx, cy
        end
    end
    local kiteDistance = isHorde
        and Internal._hordeEscapeDistance(tonumber(Const.COMBAT_KITE_DAMAGE_DISTANCE) or 2.4)
        or (surroundedCount >= 2 and 3.8 or (tonumber(Const.COMBAT_KITE_DAMAGE_DISTANCE) or 2.6))
    local moveMode = ((isHorde or surroundedCount >= 2 or (tonumber(dist) or 0) < 1.8)
        and staminaRatio > 0.20) and "run" or "walk"
    local reason = damageKind == "zombie" and "zombie_damage_retreat" or "combat_damage_kite"
    if record.runtime and record.runtime.combatTactical then
        record.runtime.combatTactical.decision = reason
    end
    local started, startReason = Internal.StartRetreat(
        record, zombie, target,
        kiteDistance, moveMode, 0.55,
        tonumber(Const.COMBAT_KITE_DAMAGE_LOCK_MS) or 800,
        reason, nil,
        sourceX, sourceY, state.lastDamageZ or record.z,
        nil,
        true
    )
    if started then
        state.damagePressureUntil = 0
        state.attackPressureUntil = 0
        state.nearMissUntil = 0
        state.damageKiteCooldownUntil = now + cooldownMs
        if isHorde and damageKind == "zombie" then
            Internal.MarkHordeSurvivalPending(record, state)
        end
        Internal.NotifyTacticalCallout(
            record, "damage_disengage", target, now, math.max(1, surroundedCount)
        )
    end
    return started, startReason or reason
end

function Internal.TryNearMissRetreat(record, zombie, target, state, now, report)
    local reason
    local sourceX
    local sourceY
    local sourceZ
    local started
    local startReason
    if not state
        or not target
        or target.kind ~= "zombie"
    then
        return false, nil
    end
    local hordeTriggered = Tactics.IsHordeAttackRetreatTriggered(state, report, now)
    local surroundedNearMiss = (tonumber(state.nearMissUntil) or 0) >= now
        and (tonumber(report and report.surroundedCount) or 0) >= 2
        and now >= (tonumber(state.swarmKiteCooldownUntil) or 0)
    if not hordeTriggered and not surroundedNearMiss then
        return false, nil
    end
    state.nearMissUntil = 0
    reason = state.lastZombieAttackOutcome == "damaged"
        and "zombie_damage_retreat" or "near_miss_kite"
    sourceX = state.lastZombieAttackX or state.lastNearMissX
    sourceY = state.lastZombieAttackY or state.lastNearMissY
    sourceZ = state.lastZombieAttackZ or state.lastNearMissZ
    if record.runtime and record.runtime.combatTactical then
        record.runtime.combatTactical.decision = reason
    end
    local staminaRatio = tonumber(report and report.staminaRatio) or 1
    started, startReason = Internal.StartRetreat(
        record, zombie, target,
        hordeTriggered
            and Internal._hordeEscapeDistance(tonumber(Const.COMBAT_KITE_DAMAGE_DISTANCE) or 2.4)
            or 3.4,
        (report and math.max(
            tonumber(report.worldSurroundedCount) or 0,
            tonumber(report.surroundedCount) or 0
        ) >= 2 and staminaRatio > 0.20) and "run" or "walk",
        0.6,
        tonumber(Const.COMBAT_KITE_DAMAGE_LOCK_MS) or 700,
        reason, nil, sourceX, sourceY, sourceZ,
        nil, true
    )
    if started then
        state.attackPressureUntil = 0
        state.damagePressureUntil = 0
        state.swarmKiteCooldownUntil = now + (tonumber(Const.COMBAT_SWARM_KITE_COOLDOWN_MS) or 900)
        if hordeTriggered then
            Internal.MarkHordeSurvivalPending(record, state)
        end
    end
    return started, startReason or reason
end
