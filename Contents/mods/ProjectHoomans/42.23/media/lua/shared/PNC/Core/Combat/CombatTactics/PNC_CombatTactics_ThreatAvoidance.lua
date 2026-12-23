-- General threat avoidance and fallback reposition orchestration.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const
local Skills = PNC.Skills
local Stamina = PNC.Stamina

local function hordeEscapeDistance(distance)
    local minimumDistance = (tonumber(Const.COMBAT_HORDE_RADIUS) or 5.5)
        + (tonumber(Const.COMBAT_RETREAT_SAFETY_BUFFER) or 0.25)
    return math.max(tonumber(distance) or minimumDistance, minimumDistance)
end

function Tactics.AvoidThreat(record, zombie, target, options)
    local state
    local now
    local staminaRatio
    local distance
    local mode
    local continued
    local continueReason
    local radius
    local report
    local started
    local startReason
    if not record or not target then return false, "avoid_target_missing" end
    options = type(options) == "table" and options or {}
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    continued, continueReason =
        Internal.ContinueLockedRetreat(record, zombie, target, state, now)
    if continued then
        return true, state.reason or "companion_avoiding_threat"
    end
    if continueReason == "retreat_stalled"
        or now < (tonumber(state and state.retryAt) or 0)
    then
        return false, "retreat_stalled"
    end
    report = Internal.AssessThreat(record, target)
    if options.forceAvoid ~= true
        and not Tactics.IsHordeAttackRetreatTriggered(state, report, now)
    then
        Internal.ClearActiveRetreat(record, state)
        state.retryAt = 0
        return false, "retreat_trigger_not_met"
    end
    staminaRatio = Stamina and Stamina.GetRatio
        and Stamina.GetRatio(record) or 1
    distance = math.sqrt(tonumber(target.distSq) or Core.DistanceSq(
        record.x, record.y, target.x, target.y
    ))
    radius = tonumber(options.radius)
        or tonumber(Const.COMPANION_AVOID_THREAT_RADIUS)
        or 10
    if distance > radius then
        Internal.ClearActiveRetreat(record, state)
        state.retryAt = 0
        return false, "threat_outside_avoid_radius"
    end
    mode = staminaRatio > (tonumber(Const.COMBAT_RETREAT_STAMINA_RATIO) or 0.1)
        and "run" or "walk"
    started, startReason = Internal.StartRetreat(
        record, zombie, target,
        hordeEscapeDistance(
            tonumber(options.distance)
                or tonumber(Const.COMPANION_AVOID_THREAT_DISTANCE) or 5
        ),
        tostring(options.mode or mode),
        tonumber(options.stopDistance) or 0.8,
        tonumber(options.lockMs)
            or tonumber(Const.COMPANION_AVOID_THREAT_LOCK_MS) or 750,
        tostring(options.reason or "companion_avoiding_threat"),
        options.recoveryMode
            or (
                staminaRatio
                    <= (tonumber(Const.COMBAT_RETREAT_STAMINA_RATIO) or 0.1)
                and "retreat" or nil
            )
    )
    if started then
        state.attackPressureUntil = 0
        state.damagePressureUntil = 0
        if Internal.MarkHordeSurvivalPending then
            Internal.MarkHordeSurvivalPending(record, state)
        end
    end
    if started then
        record.runtime = record.runtime or {}
        local rNow = Core.Now and Core.Now() or 0
        record.runtime.backingOutUntil = rNow + 450
    end
    return started, startReason
end

function Tactics.TryReposition(record, zombie, target, effectiveMode, reason, equipmentInfo)
    local aiming
    local dist
    local report
    local now
    local state
    local sourceX
    local sourceY
    if not record or not zombie or not target then return false, nil end
    if reason == "friendly_fire_risk" then
        return Tactics.RepositionForClearShot(record, zombie, target)
    end
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    dist = math.sqrt(tonumber(target.distSq or 0) or 0)
    report = Internal.AssessThreat(record, target)
    if Internal.ContinueLockedRetreat(record, zombie, target, state, now) then
        return true, state.reason or "combat_retreat"
    end
    if Internal.TryCombatDamageKite
        and Internal.TryCombatDamageKite(
            record, zombie, target, state, now, report, dist, effectiveMode
        )
    then
        return true, state.reason or "combat_damage_kite"
    end
    if Internal.TryNearMissRetreat(record, zombie, target, state, now, report) then
        return true, state.reason or "near_miss_kite"
    end
    if Tactics.NeedsRecoveryRetreat(record) then
        if Internal.BuildUnifiedThreatCentroid then
            sourceX, sourceY = Internal.BuildUnifiedThreatCentroid(
                record, target, Const.COMBAT_HORDE_RADIUS
            )
        end
        local safeRadius = (effectiveMode == "ranged" or effectiveMode == "mixed")
            and (tonumber(Const.COMBAT_RANGED_RECOVERY_SAFETY_RADIUS) or 6.2)
            or (tonumber(Const.COMBAT_RECOVERY_SAFETY_RADIUS) or 4.6)
        local moveMode = (dist < 2.2 and (tonumber(report.staminaRatio) or 1) > 0.18)
            and "run" or "walk"
        local started, startReason = Internal.StartRetreat(
            record, zombie, target,
            3.6 + math.min(report.pressureCount, 4) * 0.35,
            moveMode, 0.55, Const.COMBAT_KITE_RETREAT_LOCK_MS,
            "recovering_stamina", "retreat",
            sourceX, sourceY, record.z, safeRadius, true
        )
        if started then
            state.lowStaminaPhase = "retreat"
            return true, startReason or "recovering_stamina"
        end
    end
    -- 1v1 and multi-threat melee footwork: step back cleanly between melee
    -- swings so NPCs kite like players instead of standing still during cooldown.
    -- Skip during active herd-thinning ambush so the NPC finishes off the
    -- separated straggler decisively before the trailing pack catches up.
    if effectiveMode == "melee"
        and reason == "cooldown_active"
        and state.herdPhase ~= "thin"
        and now >= (tonumber(state.footworkCooldownUntil) or 0)
        and not (target.kind == "zombie" and Tactics.IsGroundTarget
            and Tactics.IsGroundTarget(target) == true)
    then
        local commitRange = (tonumber(Const.MELEE_COMMIT_RANGE) or 1.35) + 0.55
        if dist <= commitRange then
            if Internal.BuildUnifiedThreatCentroid then
                sourceX, sourceY = Internal.BuildUnifiedThreatCentroid(
                    record, target, Const.COMBAT_PRESSURE_RADIUS
                )
            end
            local stepDist = tonumber(Const.COMBAT_MELEE_FOOTWORK_STEP) or 1.15
            local footMode = (report.pressureCount >= 2
                and (tonumber(report.staminaRatio) or 1) > 0.35)
                and "run" or "walk"
            local started, startReason = Internal.StartRetreat(
                record, zombie, target,
                stepDist, footMode, 0.25,
                tonumber(Const.COMBAT_MELEE_FOOTWORK_LOCK_MS) or 420,
                "melee_footwork_kite", nil,
                sourceX, sourceY, record.z, nil, false
            )
            if started then
                state.footworkCooldownUntil = now
                    + (tonumber(Const.COMBAT_MELEE_FOOTWORK_COOLDOWN_MS) or 650)
                return true, startReason or "melee_footwork_kite"
            end
        end
    end
    Internal.ClearActiveRetreat(record, state)
    if effectiveMode == "ranged" or effectiveMode == "mixed" then
        aiming = Skills and Skills.GetLevel
            and Skills.GetLevel(record, "Aiming") or 0
        local standoff = tonumber(Const.RANGED_MIN_STANDOFF) or 2.2
        if (target.kind == "zombie" or target.kind == "npc" or target.kind == "player")
            and dist < standoff
        then
            if Internal.BuildUnifiedThreatCentroid then
                sourceX, sourceY = Internal.BuildUnifiedThreatCentroid(
                    record, target, Const.COMBAT_HORDE_RADIUS
                )
            end
            return Internal.StartRetreat(
                record, zombie, target,
                2.2 + math.min(aiming, 6) * 0.14,
                (report.pressureCount >= 2 or dist < 1.8) and "run" or "walk",
                0.25, Const.COMBAT_KITE_RETREAT_LOCK_MS,
                "maintaining_range", nil,
                sourceX, sourceY, record.z
            )
        end
        -- Against human opponents at mid/long range, strafe laterally between
        -- shots so ranged duels aren't static turret exchanges.
        if (target.kind == "npc" or target.kind == "player")
            and reason == "cooldown_active"
            and dist >= standoff
            and now >= (tonumber(state.strafeCooldownUntil) or 0)
            and Internal.StartLateralStrafe
        then
            local strafed, strafeReason = Internal.StartLateralStrafe(
                record, zombie, target, state,
                tonumber(Const.COMBAT_RANGED_STRAFE_DISTANCE) or 2.2,
                (tonumber(report.staminaRatio) or 1) > 0.40 and "run" or "walk",
                tonumber(Const.COMBAT_RANGED_STRAFE_LOCK_MS) or 600,
                "ranged_duel_strafe"
            )
            if strafed then
                state.strafeCooldownUntil = now
                    + (tonumber(Const.COMBAT_RANGED_STRAFE_COOLDOWN_MS) or 950)
                return true, strafeReason or "ranged_duel_strafe"
            end
        end
        return false, nil
    end
    return false, nil
end

return Tactics
