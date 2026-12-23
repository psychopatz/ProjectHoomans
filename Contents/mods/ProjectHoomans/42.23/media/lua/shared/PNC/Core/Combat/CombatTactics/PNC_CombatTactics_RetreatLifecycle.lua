-- Bounded retreat progression, recovery transitions, and near-miss kiting.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const

local RETREAT_INTENT_OPTIONS = {
    source = "combat_retreat",
    priority = 100,
    lockKey = "combat_retreat",
    lockUntil = 0,
}

local function combatRetreatIntentOptions(state)
    RETREAT_INTENT_OPTIONS.lockUntil = state and state.lockUntil or 0
    return RETREAT_INTENT_OPTIONS
end

local function isAuthority()
    local ok
    local result
    if Core and type(Core.IsAuthority) == "function" then
        ok, result = pcall(Core.IsAuthority)
        return ok and result == true
    end
    return type(isServer) == "function" and isServer() == true
end

local function hordeEscapeDistance(distance)
    local minimumDistance = (tonumber(Const.COMBAT_HORDE_RADIUS) or 5.5)
        + (tonumber(Const.COMBAT_RETREAT_SAFETY_BUFFER) or 0.25)
    return math.max(tonumber(distance) or minimumDistance, minimumDistance)
end

local function clearHordeSurvivalPending(state)
    if not state then return end
    state.hordeSurvivalPending = false
    state.hordeSurvivalOriginX = nil
    state.hordeSurvivalOriginY = nil
    state.hordeSurvivalMinDistance = nil
end

local function recordHordeSurvival(record, state, currentX, currentY)
    local memoryEvents
    local entityRef
    local selfKey
    local ok
    local recorded
    local originX
    local originY
    local minimumDistance
    if not state or state.hordeSurvivalPending ~= true then
        return false
    end
    if not isAuthority() then return false end
    originX = tonumber(state.hordeSurvivalOriginX)
    originY = tonumber(state.hordeSurvivalOriginY)
    minimumDistance = tonumber(state.hordeSurvivalMinDistance)
        or hordeEscapeDistance(0)
    if not record or record.alive == false
        or originX == nil or originY == nil
        or currentX == nil or currentY == nil
        or Core.DistanceSq(originX, originY, currentX, currentY)
            < minimumDistance * minimumDistance
    then
        clearHordeSurvivalPending(state)
        return false
    end
    clearHordeSurvivalPending(state)
    memoryEvents = PNC.Conversation
        and PNC.Conversation.Memory
        and PNC.Conversation.Memory.Events or nil
    entityRef = PNC.EntityRef
    selfKey = entityRef and type(entityRef.ForNPC) == "function"
        and entityRef.ForNPC(record.id) or nil
    if not memoryEvents
        or type(memoryEvents.RecordRelationshipMemory) ~= "function"
        or not selfKey
    then
        return false
    end
    ok, recorded = pcall(
        memoryEvents.RecordRelationshipMemory,
        record,
        {
            type = "survived_horde_attack",
            aboutKey = selfKey,
            shareable = true,
        },
        selfKey
    )
    return ok and recorded == true
end

function Internal.MarkHordeSurvivalPending(record, state)
    local tracker
    if not state then return false end
    state.hordeSurvivalPending = true
    state.hordeSurvivalOriginX = tonumber(state.lastX)
        or tonumber(record and record.x)
    state.hordeSurvivalOriginY = tonumber(state.lastY)
        or tonumber(record and record.y)
    state.hordeSurvivalMinDistance = hordeEscapeDistance(0)
    if isAuthority() then
        tracker = PNC.SocialEncounterTracker
        if tracker and type(tracker.MarkHordeAttack) == "function" then
            pcall(tracker.MarkHordeAttack, record and record.id)
        end
    end
    return true
end

function Internal.ContinueLockedRetreat(record, zombie, target, state, now)
    local currentX
    local currentY
    local movedX
    local movedY
    local goalX
    local goalY
    local stopDistance
    local stallMs
    local retryMs
    local safetyRadius
    local recoveryRetreat
    local reengagePending
    local targetDistance
    if not state or (state.phase ~= "retreat" and state.phase ~= "strafe") then
        return false, nil
    end
    if state.goalX == nil or state.goalY == nil then return false, nil end
    -- Single-owner tick guard: if ThreatGuard or FollowOwner already pumped
    -- this locked retreat at `now`, acknowledge ownership without issuing a
    -- second competing MoveIntent on the same tick.
    if state.lastPumpedAt == now then
        return true, state.reason or "combat_retreat"
    end
    state.lastPumpedAt = now
    currentX = zombie and zombie.getX and zombie:getX()
        or tonumber(record and record.x) or 0
    currentY = zombie and zombie.getY and zombie:getY()
        or tonumber(record and record.y) or 0
    goalX = tonumber(state.goalX) or currentX
    goalY = tonumber(state.goalY) or currentY
    stopDistance = tonumber(state.goalStopDistance) or 0.8
    safetyRadius = tonumber(state.safetyRadius)
    recoveryRetreat = state.lowStaminaPhase == "retreat"
    reengagePending = state.reengagePending == true
    if safetyRadius and target and target.x ~= nil and target.y ~= nil then
        targetDistance = math.sqrt(Core.DistanceSq(
            currentX, currentY, target.x, target.y
        ))
        if targetDistance >= safetyRadius then
            Internal.ClearActiveRetreat(record, state)
            recordHordeSurvival(record, state, currentX, currentY)
            if (reengagePending or recoveryRetreat) and not Tactics.CanReengage(record) then
                state.lowStaminaPhase = "recover"
                if Tactics.BeginStaminaRecovery then
                    Tactics.BeginStaminaRecovery(record, "recovering_stamina_safe")
                end
                Internal.RequestHold(record, zombie, "recovering_stamina_safe")
                return true, "recovering_stamina_safe"
            end
            Internal.RequestHold(record, zombie, "recovering_stamina_safe")
            if recoveryRetreat then
                state.lowStaminaPhase = "recover"
                if Tactics.BeginStaminaRecovery then
                    Tactics.BeginStaminaRecovery(record, "recovering_stamina_safe")
                end
                return true, "recovering_stamina_safe"
            end
            return false, "retreat_safe_radius"
        end
    end
    if Core.DistanceSq(currentX, currentY, goalX, goalY)
        <= stopDistance * stopDistance
    then
        Internal.ClearActiveRetreat(record, state)
        recordHordeSurvival(record, state, currentX, currentY)
        state.retryAt = 0
        state.retreatStallCount = 0
        local stillInDanger = safetyRadius
            and target and target.x ~= nil and target.y ~= nil
            and Core.DistanceSq(currentX, currentY, target.x, target.y)
                < (safetyRadius * safetyRadius)
        if stillInDanger then
            -- Threat closed in while retreating: never stop to catch breath inside zombie bite range.
            return false, "retreat_still_in_danger"
        end
        if (reengagePending or recoveryRetreat) and not Tactics.CanReengage(record) then
            state.lowStaminaPhase = "recover"
            if Tactics.BeginStaminaRecovery then
                Tactics.BeginStaminaRecovery(record, "recovering_stamina_safe")
            end
            Internal.RequestHold(record, zombie, "recovering_stamina_safe")
            return true, "recovering_stamina_safe"
        end
        if recoveryRetreat then
            state.lowStaminaPhase = "counter"
            state.lowStaminaAttackUntil = now
                + (tonumber(Const.COMBAT_EXHAUSTED_COUNTER_MS) or 1800)
        end
        return false, "retreat_complete"
    end
    local traversalActive = PNC.PathService
        and PNC.PathService.IsTraversalActive
        and PNC.PathService.IsTraversalActive(record, zombie) == true
    local animThrottled = zombie
        and type(zombie.isAnimationUpdatingThisFrame) == "function"
        and zombie:isAnimationUpdatingThisFrame() == false
    if traversalActive or animThrottled then
        -- Do not accumulate retreat stall timeout while climbing a fence/window
        -- or during MovingObjectUpdateScheduler throttled animation frames.
        state.lastProgressAt = now
    elseif state.lastX == nil or state.lastY == nil then
        state.lastX = currentX
        state.lastY = currentY
        state.lastProgressAt = now
    else
        movedX = currentX - state.lastX
        movedY = currentY - state.lastY
        if (movedX * movedX) + (movedY * movedY)
            >= (tonumber(Const.COMBAT_RETREAT_PROGRESS_DISTANCE) or 0.18) ^ 2
        then
            state.lastX = currentX
            state.lastY = currentY
            state.lastProgressAt = now
            state.retreatStallCount = 0
        end
    end
    stallMs = tonumber(Const.COMBAT_RETREAT_STALL_MS) or 900
    retryMs = tonumber(Const.COMBAT_RETREAT_RETRY_MS) or 800
    if recoveryRetreat then
        retryMs = math.min(retryMs, 350)
    end
    if now - (tonumber(state.lastProgressAt) or now) >= stallMs then
        Internal.ClearActiveRetreat(record, state)
        clearHordeSurvivalPending(state)
        local stalls = (tonumber(state.retreatStallCount) or 0) + 1
        state.retreatStallCount = stalls
        if stalls >= 2 then
            retryMs = math.max(retryMs, 900)
        end
        state.retryAt = now + retryMs
        return false, "retreat_stalled"
    end
    -- Emergent Horde Pull & Herd-Thinning live supervision:
    -- 1. Dynamically pace stamina (walk >= 2.8 tiles, run < 2.4 tiles).
    -- 2. Every 250ms (after 1.2s pull dwell, or immediately if an isolated
    --    straggler is < 1.8 tiles), check for a separated lead straggler to
    --    snap-turn and kill ("thin"), or exit cleanly once horde thins out.
    if state.herdPhase == "pull" then
        local report = record.runtime and record.runtime.combatThreatAssessment or nil
        if not report and Internal.AssessThreat and target then
            report = Internal.AssessThreat(record, target)
        end
        local nearestSq = math.huge
        if type(report) == "table" and (tonumber(report.threatPointCount) or 0) > 0 then
            local xs = report.threatPointsX
            local ys = report.threatPointsY
            for j = 1, report.threatPointCount do
                local px, py = xs[j], ys[j]
                if px ~= nil and py ~= nil then
                    local dSq = Core.DistanceSq(currentX, currentY, px, py)
                    if dSq < nearestSq then nearestSq = dSq end
                end
            end
        elseif target and target.x ~= nil and target.y ~= nil then
            nearestSq = Core.DistanceSq(currentX, currentY, target.x, target.y)
        end
        local staminaRatio = tonumber(report and report.staminaRatio) or 1.0
        local hordeCount = tonumber(report and report.hordeCount) or 0
        local surroundedCount = tonumber(report and report.surroundedCount) or 0
        if nearestSq < (2.4 * 2.4) and staminaRatio > 0.18 then
            state.goalMode = "run"
        elseif nearestSq >= (2.8 * 2.8) then
            state.goalMode = "walk"
        end
        if hordeCount <= 2 or nearestSq >= (10.0 * 10.0) then
            state.herdPhase = "none"
            state.herdThinTargetId = nil
            state.herdThinCommitUntil = 0
            Internal.ClearActiveRetreat(record, state)
            return false, "horde_pull_clear"
        end
        local pullDwellElapsed = now - (tonumber(state.herdPhaseEnteredAt) or 0)
        if now >= (tonumber(state.herdLastScanAt) or 0)
            and surroundedCount == 0
            and staminaRatio >= 0.30
            and Tactics.FindSeparatedLeadStraggler
        then
            state.herdLastScanAt = now + 250
            local straggler = Tactics.FindSeparatedLeadStraggler(record, target, 3, 9.0)
            local sDistSq = straggler and tonumber(straggler.distSq) or math.huge
            if straggler and (pullDwellElapsed >= 1200 or sDistSq <= (1.8 * 1.8)) then
                state.herdPhase = "thin"
                state.herdPhaseEnteredAt = now
                state.herdThinTargetId = tostring(straggler.zombieId or "")
                state.herdThinCommitUntil = now + 1400
                Internal.ClearActiveRetreat(record, state)
                if PNC.BehaviorCommon and PNC.BehaviorCommon.SetCombatTarget then
                    PNC.BehaviorCommon.SetCombatTarget(record, straggler, "herd_thin_straggler")
                end
                if record.runtime and record.runtime.combatTactical then
                    record.runtime.combatTactical.pivotReason = "herd_thin_straggler"
                end
                return false, "herd_thin_opportunity"
            end
        end
    end
    Internal.SetRetreatState(record, true, state.recoveryMode)
    if now < (tonumber(state.refreshAt) or 0) then
        return true, state.reason or "combat_retreat"
    end
    if not Internal.RequestMove(
        record, zombie, state.goalX, state.goalY, state.goalZ or record.z,
        state.goalMode or "walk", state.goalStopDistance or 0.8,
        state.reason or "combat_retreat",
        combatRetreatIntentOptions(state)
    ) then
        Internal.ClearActiveRetreat(record, state)
        clearHordeSurvivalPending(state)
        state.retryAt = now + retryMs
        return false, "retreat_rejected"
    end
    state.refreshAt = now + 220
    return true, state.reason or "combat_retreat"
end

function Internal.StartRetreat(record, zombie, target, distance, mode, stopDistance, lockMs, reason, recoveryMode, sourceX, sourceY, sourceZ, safetyRadius, reengagePending)
    local state = Internal.EnsureRetreatState(record)
    local retreat
    local now = Core.Now()
    local wasStaminaRetreat
    local socialHooks
    if not state then return false, nil end
    if now < (tonumber(state.retryAt) or 0) then
        return false, "retreat_stalled"
    end
    if state.phase == "retreat"
        and now < (tonumber(state.lockUntil) or 0)
    then
        return true, state.reason or "retreat_locked"
    end
    wasStaminaRetreat = state.phase == "retreat"
        and state.recoveryMode == "retreat"
        and Tactics.IsStaminaRecoveryReason
        and Tactics.IsStaminaRecoveryReason(state.reason)
    retreat = Internal.BuildRetreatFromSource(
        record, target, distance, sourceX, sourceY, sourceZ, state
    )
    if not retreat then return false, nil end
    state.phase = "retreat"
    state.reason = reason
    state.lockUntil = now
        + math.max(120, tonumber(lockMs) or Const.COMBAT_KITE_RETREAT_LOCK_MS)
    state.goalX = retreat.x
    state.goalY = retreat.y
    state.goalZ = retreat.z
    state.goalMode = mode
    state.goalStopDistance = tonumber(stopDistance) or 0.8
    state.recoveryMode = recoveryMode
    state.retreatDistance = distance
    state.safetyRadius = tonumber(safetyRadius)
    state.reengagePending = reengagePending == true
    state.refreshAt = now + 220
    state.startedAt = now
    state.lastProgressAt = now
    state.lastX = zombie and zombie.getX and zombie:getX()
        or tonumber(record.x) or 0
    state.lastY = zombie and zombie.getY and zombie:getY()
        or tonumber(record.y) or 0
    Internal.SetRetreatState(record, true, recoveryMode)
    if not Internal.RequestMove(
        record, zombie, retreat.x, retreat.y, retreat.z, mode,
        stopDistance, reason, combatRetreatIntentOptions(state)
    ) then
        Internal.ClearActiveRetreat(record, state)
        state.retryAt = now
            + (tonumber(Const.COMBAT_RETREAT_RETRY_MS) or 800)
        return false, "retreat_rejected"
    end
    if recoveryMode == "retreat"
        and Tactics.IsStaminaRecoveryReason
        and Tactics.IsStaminaRecoveryReason(reason)
        and Tactics.BeginStaminaRecovery
    then
        Tactics.BeginStaminaRecovery(record, reason)
        if not wasStaminaRetreat then
            socialHooks = PNC and PNC.SocialEventHooks
            if socialHooks
                and type(socialHooks.RecordZombieStaminaRetreat) == "function"
            then
                pcall(
                    socialHooks.RecordZombieStaminaRetreat,
                    record,
                    reason,
                    now
                )
            end
            local callouts = PNC and PNC.ConvoEngine
                and PNC.ConvoEngine.CombatTargetCallouts or nil
            if callouts and type(callouts.OnStaminaFatigue) == "function" then
                local stamRatio = PNC.Stamina and type(PNC.Stamina.GetRatio) == "function"
                    and tonumber(PNC.Stamina.GetRatio(record)) or 0
                local fatigueState = stamRatio <= 0.15 and "exhausted" or "winded"
                pcall(
                    callouts.OnStaminaFatigue,
                    record,
                    fatigueState,
                    now,
                    { retreating = true, target = target }
                )
            end
        end
    end
    return true, reason
end

local TACTICAL_CALLOUT_OPTS = { enemyCount = 1 }

function Internal.NotifyTacticalCallout(record, maneuverKind, target, now, enemyCount)
    if not isAuthority() then return false end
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
        state.goalStopDistance, state.reason, combatRetreatIntentOptions(state)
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
        and hordeEscapeDistance(tonumber(Const.COMBAT_KITE_DAMAGE_DISTANCE) or 2.4)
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
            and hordeEscapeDistance(tonumber(Const.COMBAT_KITE_DAMAGE_DISTANCE) or 2.4)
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

return Tactics
