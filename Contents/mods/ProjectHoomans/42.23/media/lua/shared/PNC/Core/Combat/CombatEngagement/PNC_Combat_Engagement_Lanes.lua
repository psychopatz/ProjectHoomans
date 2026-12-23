local Engagement = PNC.CombatEngagement
local Internal = Engagement.Internal
local Core = PNC.Core
local Const = PNC.Const
local Combat = PNC.Combat
local Equipment = PNC.Equipment
local Tactics = PNC.CombatTactics
local Common = PNC.BehaviorCommon
local logRangedDecision = Internal.LogRangedDecision
local setDebug = Internal.SetDebug
local haltForAttack = Internal.HaltForAttack
local clearRetreatFor = Internal.ClearRetreatFor
local logBlocked = Internal.LogBlocked
local holdRangedAim = Internal.HoldRangedAim
local holdRangedAction = Internal.HoldRangedAction
local activateRangedFallback = Internal.ActivateRangedFallback
local prepareMeleeLane = Internal.PrepareMeleeLane
local tryReposition = Internal.TryReposition
local COMBAT_NAVIGATION = Internal.CombatNavigation
local maintainRangedSpacing = function(context)
    local handler = Internal.MaintainRangedSpacing
    return handler and handler(context) or false
end

local function tryTacticalPrecheck(context)
    local moved
    local reason
    local action
    local attacked
    if not Tactics or not Tactics.PreAttackDecision then
        return false
    end
    moved, reason, action = Tactics.PreAttackDecision(
        context.record,
        context.zombie,
        context.target,
        context.mode,
        context.equipment
    )
    if moved then
        setDebug(context, reason or "combat_reposition")
        return true
    end
    if action ~= "shove" or not Combat.TryShove then
        return false
    end
    attacked, reason = Combat.TryShove(
        context.record,
        context.zombie,
        context.target,
        reason
    )
    if attacked then
        haltForAttack(context, "pressure_shove")
        setDebug(context, "pressure_shove", "melee")
        return true
    end
    return tryReposition(
        context,
        "melee",
        reason,
        "post_shove_retreat"
    )
end

Internal.TryTacticalPrecheck = tryTacticalPrecheck

local function moveToMelee(context, reason)
    local shouldApproach
    local stopDistance
    local approachMode
    local accepted
    local x = context.target.x
    local y = context.target.y
    local usingFormation = false
    if Tactics and Tactics.ResolveMeleeApproach then
        shouldApproach, stopDistance, approachMode =
            Tactics.ResolveMeleeApproach(
                context.record,
                context.distance
            )
    else
        shouldApproach = reason == "target_out_of_range"
        stopDistance = tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
            or 0.92
        approachMode = "run"
    end
    if reason ~= "target_out_of_range" and not shouldApproach then
        return false
    end
    if Tactics and Tactics.GetMeleeApproachPoint then
        x, y, usingFormation = Tactics.GetMeleeApproachPoint(
            context.record,
            context.target
        )
    end
    if tonumber(x) == nil or tonumber(y) == nil then
        return false
    end
    accepted = Common.MoveRecord(
        context.record,
        context.zombie,
        x,
        y,
        context.target.z,
        Common.ResolveCombatApproachMode(
            context.distance,
            approachMode or "run"
        ),
        usingFormation
            and (tonumber(Const.MELEE_FORMATION_STOP_DISTANCE) or 0.45)
            or (
                stopDistance
                or tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
                or 0.92
            ),
        usingFormation
            and "closing_to_melee_slot"
            or "closing_to_melee",
        COMBAT_NAVIGATION
    )
    setDebug(
        context,
        usingFormation
            and "closing_to_melee_slot"
            or "closing_to_melee"
    )
    if context.record.runtime
        and context.record.runtime.combatTactical
    then
        context.record.runtime.combatTactical.decision =
            usingFormation
                and "closing_to_melee_slot"
                or "closing_to_melee"
        context.record.runtime.combatTactical.approachDistance =
            context.distance
        context.record.runtime.combatTactical.approachAccepted =
            accepted ~= false
    end
    return accepted ~= false
end

local function handleMelee(context, debugMode, allowApproach)
    local attacked
    local reason
    local commitRange =
        tonumber(Const.MELEE_COMMIT_RANGE)
        or tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
        or 1.0
    -- Mid-fight backup melee swap: if the NPC's primary weapon just broke or
    -- became unusable, grab an intact backup melee weapon from inventory once
    -- per 4s instead of fighting barehanded.
    if context.equipment
        and context.equipment.hasWeapon ~= true
        and Equipment and type(Equipment.ActivateMeleeFallback) == "function"
    then
        local nowMs = Core and Core.Now and Core.Now() or 0
        local lastSwapAt = tonumber(context.record.runtime.lastMeleeFallbackTryAt) or 0
        if (nowMs - lastSwapAt) >= 4000 or nowMs < lastSwapAt then
            context.record.runtime.lastMeleeFallbackTryAt = nowMs
            local swapped, swapReason = Equipment.ActivateMeleeFallback(
                context.record,
                context.zombie,
                "melee_weapon_broken"
            )
            if swapped and swapReason == "switched_to_melee" then
                context.equipment = Equipment.Describe(context.record)
                context.mode = context.equipment.combatModeResolved
            end
        end
    end
    attacked, reason = Combat.TryMelee(
        context.record,
        context.zombie,
        context.target
    )
    if attacked then
        clearRetreatFor(context)
        haltForAttack(context, "attacking_melee")
        setDebug(context, "attacking_melee", debugMode)
        return true
    end
    local needsRecovery = reason == "stamina_exhausted"
        or (Tactics and Tactics.NeedsRecoveryRetreat
            and Tactics.NeedsRecoveryRetreat(context.record) == true)
    -- Reactive tag-team ground stomp & close-range shove-and-peel:
    -- 1. If a player or teammate knocked down/crawled a zombie within 3.2 tiles
    --    and standing threats are safe (no standing zombie inside 1.7 tiles),
    --    pivot opportunistically to stomp/finish it before it stands back up.
    -- 2. Against a dense standing horde, shove-and-pull even if zombies already
    --    closed inside commitRange, instead of facetanking inside the pack.
    local swarmChargeBlocked = false
    if allowApproach ~= false
        and not needsRecovery
        and context.target
        and context.target.kind == "zombie"
        and Tactics
        and Tactics.Internal
        and type(Tactics.Internal.AssessThreat) == "function"
    then
        local nowMs = Core and Core.Now and Core.Now() or 0
        local rState = Tactics.Internal.EnsureRetreatState
            and Tactics.Internal.EnsureRetreatState(context.record) or nil
        local report = Tactics.Internal.AssessThreat(context.record, context.target)
        local targetCrowd = tonumber(report and report.targetCrowdCount) or 0
        local hordeCount = tonumber(report and report.standingHordeCount)
            or tonumber(report and report.hordeCount) or 0
        local pressureCount = tonumber(report and report.standingPressureCount)
            or tonumber(report and report.pressureCount) or 0
        local surroundedCount = tonumber(report and report.standingSurroundedCount)
            or tonumber(report and report.surroundedCount) or 0
        local staminaRatio = tonumber(report and report.staminaRatio) or 1.0
        local style = Tactics.GetCombatStyleProfile
            and Tactics.GetCombatStyleProfile(context.record, nowMs) or nil
        local crowdDelta = tonumber(style and style.crowdToleranceDelta) or 0
        local crowdLimit = math.max(2, (tonumber(Const.COMBAT_TARGET_CROWD_COUNT) or 3) + crowdDelta)
        local hordeLimit = math.max(3, (tonumber(Const.COMBAT_HORDE_COUNT) or 4) + crowdDelta)
        local groundMax = tonumber(style and style.groundFinishPressureMax) or 1

        -- Opportunistic tag-team stomp / crawler finish when standing threats are safe.
        if surroundedCount == 0
            and pressureCount <= groundMax
            and Tactics.FindOpportunisticGroundTarget
            and not (Tactics.IsGroundTarget and Tactics.IsGroundTarget(context.target))
        then
            local stompTarget = Tactics.FindOpportunisticGroundTarget(
                context.record, 3.2, groundMax
            )
            if stompTarget then
                context.target = stompTarget
                if Common and Common.SetCombatTarget then
                    Common.SetCombatTarget(context.record, stompTarget, "tag_team_stomp")
                end
                if Internal.RefreshDistance then
                    Internal.RefreshDistance(context)
                else
                    context.distance = math.sqrt(tonumber(stompTarget.distSq) or 0)
                end
                if context.record.runtime and context.record.runtime.combatTactical then
                    context.record.runtime.combatTactical.pivotReason = "tag_team_stomp"
                end
                attacked, reason = Combat.TryMelee(
                    context.record,
                    context.zombie,
                    context.target
                )
                if attacked then
                    clearRetreatFor(context)
                    haltForAttack(context, "attacking_melee")
                    setDebug(context, "attacking_melee", debugMode)
                    return true
                end
            end
        end

        -- Respect an active herd-thinning commit while the chosen straggler
        -- stays isolated and the trailing pack has not closed in.
        local thinCommitActive = rState ~= nil
            and rState.herdPhase == "thin"
            and nowMs < (tonumber(rState.herdThinCommitUntil) or 0)
            and tostring(context.target.zombieId or "") == tostring(rState.herdThinTargetId or "")
            and targetCrowd < crowdLimit
            and pressureCount < 3
            and surroundedCount < 2

        local denseThreat = targetCrowd >= crowdLimit
            or hordeCount >= hordeLimit
            or surroundedCount >= 2
        if not thinCommitActive
            and denseThreat
            and (
                (tonumber(context.distance) or 0) > commitRange
                or hordeCount >= hordeLimit
                or surroundedCount >= 2
            )
        then
            -- Close-range shove-and-peel: if a dense pack already closed inside
            -- shove range, shove one back to make room before pulling out.
            local shoveRange = tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35
            if (tonumber(context.distance) or math.huge) <= shoveRange
                and surroundedCount >= 1
                and Combat and Combat.TryShove
                and not (Tactics.IsGroundTarget and Tactics.IsGroundTarget(context.target))
            then
                local shoved = Combat.TryShove(
                    context.record, context.zombie, context.target, "swarm_peel_shove"
                )
                if shoved then
                    haltForAttack(context, "swarm_peel_shove")
                    setDebug(context, "swarm_peel_shove", "melee")
                    return true
                end
            end
            local inPullDwell = rState ~= nil
                and rState.herdPhase == "pull"
                and (nowMs - (tonumber(rState.herdPhaseEnteredAt) or 0)) < 1200
            local straggler = nil
            if surroundedCount == 0 and not inPullDwell then
                if Tactics.FindSeparatedLeadStraggler then
                    straggler = Tactics.FindSeparatedLeadStraggler(
                        context.record, context.target, crowdLimit, 9.0
                    )
                end
                if not straggler and Tactics.FindIsolatedPerimeterZombie then
                    local cand = Tactics.FindIsolatedPerimeterZombie(
                        context.record, context.target, crowdLimit, 10.0
                    )
                    if cand and (cand.pivotReason == "ally_peel" or (tonumber(cand.pivotCrowd) or 99) <= 1) then
                        straggler = cand
                    end
                end
            end
            if straggler then
                local pivotReason = tostring(straggler.pivotReason or "herd_thin_straggler")
                if rState then
                    rState.herdPhase = "thin"
                    rState.herdPhaseEnteredAt = nowMs
                    rState.herdThinTargetId = tostring(straggler.zombieId or "")
                    rState.herdThinCommitUntil = nowMs + 1400
                end
                context.target = straggler
                if Common and Common.SetCombatTarget then
                    Common.SetCombatTarget(context.record, straggler, pivotReason)
                end
                if Internal.RefreshDistance then
                    Internal.RefreshDistance(context)
                else
                    context.distance = math.sqrt(tonumber(straggler.distSq) or 0)
                end
                if context.record.runtime and context.record.runtime.combatTactical then
                    context.record.runtime.combatTactical.pivotReason = pivotReason
                end
                attacked, reason = Combat.TryMelee(
                    context.record,
                    context.zombie,
                    context.target
                )
                if attacked then
                    clearRetreatFor(context)
                    haltForAttack(context, "attacking_melee")
                    setDebug(context, "attacking_melee", debugMode)
                    return true
                end
            else
                swarmChargeBlocked = true
                local isFollowing = context.record.orderSpec
                    and tostring(context.record.orderSpec.kind or "")
                        == tostring(Const.ORDER_FOLLOW or "follow")
                if isFollowing and Common and Common.GetOwner then
                    local owner = Common.GetOwner(context.record)
                    if owner and owner.getX and owner.getY and Core and Core.DistanceSq then
                        local oDistSq = Core.DistanceSq(
                            context.record.x, context.record.y, owner:getX(), owner:getY()
                        )
                        if oDistSq > (11.0 * 11.0) then
                            if rState then rState.herdPhase = "none" end
                            setDebug(context, "yielding_to_follow_outside_swarm", debugMode)
                            return false
                        end
                    end
                end
                if rState and Tactics.Internal.StartRetreat then
                    if rState.herdPhase ~= "pull" then
                        rState.herdPhase = "pull"
                        rState.herdPhaseEnteredAt = nowMs
                        rState.herdThinTargetId = nil
                        rState.herdThinCommitUntil = 0
                    end
                    local srcX, srcY = context.target.x, context.target.y
                    if Tactics.Internal.BuildUnifiedThreatCentroid then
                        local cx, cy, count = Tactics.Internal.BuildUnifiedThreatCentroid(
                            context.record, context.target, Const.COMBAT_HORDE_RADIUS
                        )
                        if cx ~= nil and cy ~= nil and (tonumber(count) or 0) > 0 then
                            srcX, srcY = cx, cy
                        end
                    end
                    local pullMode = ((tonumber(context.distance) or math.huge) < 2.4
                        and staminaRatio > 0.18) and "run" or "walk"
                    local started, pullReason = Tactics.Internal.StartRetreat(
                        context.record,
                        context.zombie,
                        context.target,
                        6.0,
                        pullMode,
                        0.6,
                        1500,
                        "horde_pull_kite",
                        nil,
                        srcX,
                        srcY,
                        context.record.z,
                        nil,
                        false
                    )
                    if started then
                        setDebug(context, pullReason or "horde_pull_kite", debugMode)
                        return true
                    end
                end
                if isFollowing then
                    setDebug(context, "yielding_to_follow_outside_swarm", debugMode)
                    return false
                end
                haltForAttack(context, "holding_outside_swarm")
                if Combat and Combat.FaceTarget then
                    Combat.FaceTarget(
                        context.record, context.zombie, context.target, 350, "swarm_watch"
                    )
                end
                setDebug(context, "holding_outside_swarm", debugMode)
                return true
            end
        elseif not thinCommitActive and rState and rState.herdPhase ~= "none" and hordeCount <= 2 then
            rState.herdPhase = "none"
            rState.herdThinTargetId = nil
            rState.herdThinCommitUntil = 0
        end
    end
    if allowApproach ~= false
        and not needsRecovery
        and not swarmChargeBlocked
        -- Distance is authoritative even if another gate (cooldown,
        -- or a stale action lease) supplied the reason. Never march an
        -- exhausted NPC back into melee instead of recovering stamina.
        and (
            reason == "target_out_of_range"
            or (tonumber(context.distance) or math.huge) > commitRange
        )
        and moveToMelee(context, reason)
    then
        return true
    end
    if tryReposition(
        context,
        "melee",
        reason,
        "melee_kiting"
    ) then
        return true
    end
    if needsRecovery then
        haltForAttack(context, "recovering_stamina")
        setDebug(context, "recovering_stamina", debugMode)
        return true
    end
    setDebug(context, reason, debugMode)
    logBlocked(context, debugMode .. " melee", reason)
    return true
end

Internal.HandleMelee = handleMelee

local function moveToRangedRange(context, debugMode, stopFactor)
    Common.MoveRecord(
        context.record,
        context.zombie,
        context.target.x,
        context.target.y,
        context.target.z,
        Common.ResolveCombatApproachMode(
            context.distance,
            "run"
        ),
        (tonumber(Const.RANGED_RANGE) or 8.5)
            * (tonumber(stopFactor) or 0.8),
        "closing_to_range",
        COMBAT_NAVIGATION
    )
    setDebug(context, "closing_to_range", debugMode)
end

local function handleRanged(context, debugMode, stopFactor)
    local attacked
    local reason
    local rangedRange = tonumber(Const.RANGED_RANGE) or 8.5
    local runtime = context.record and context.record.runtime or nil
    local retreatState = runtime and runtime.combatRetreat or nil
    local now = Core and Core.Now and Core.Now() or 0
    local activeReposition = retreatState ~= nil
        and (retreatState.phase == "retreat" or retreatState.phase == "strafe")
        and retreatState.goalX ~= nil
        and retreatState.goalY ~= nil
        and now < (tonumber(retreatState.lockUntil) or 0)
    local heldAimBeforeTry = false
    if not activeReposition and context.distance <= rangedRange then
        holdRangedAim(context)
        heldAimBeforeTry = true
    end
    attacked, reason = Combat.TryRanged(
        context.record,
        context.zombie,
        context.target
    )
    logRangedDecision(context, attacked, reason, debugMode)
    if attacked then
        clearRetreatFor(context)
        haltForAttack(context, "attacking_ranged")
        setDebug(context, "attacking_ranged", debugMode)
        return true
    end
    if holdRangedAction(context, reason, debugMode, activeReposition, heldAimBeforeTry) then
        return true
    end
    if activateRangedFallback(context, reason) then
        return true
    end
    if debugMode == "mixed"
        and reason == "friendly_fire_risk"
        and context.distance
            <= (tonumber(Const.MIXED_MELEE_FALLBACK_RANGE) or 4.0)
    then
        clearRetreatFor(context)
        prepareMeleeLane(context, "friendly_fire_risk")
        return handleMelee(context, "mixed", true)
    end
    if reason == "target_out_of_range" then
        moveToRangedRange(context, debugMode, stopFactor)
        return true
    end
    -- Fire/aim arbitration comes first. Spacing is a cooldown recovery action,
    -- not a reason to replace every rapid-fire shot with a 650ms retreat lock
    -- while the target is still at safe shooting distance. Once a disengage
    -- lock is already active, allow it to finish while aiming builds.
    local preferredSpacing = tonumber(Const.RANGED_PREFERRED_MIN_DISTANCE) or 5.0
    if (reason == "cooldown_active" or (activeReposition and reason == "aiming"))
        and (activeReposition or (tonumber(context.distance) or 0) < preferredSpacing)
        and maintainRangedSpacing(context)
    then
        return true
    end
    if tryReposition(
        context,
        "ranged",
        reason,
        "maintaining_range"
    ) then
        return true
    end
    if activeReposition and context.distance <= rangedRange then
        holdRangedAim(context)
    end
    setDebug(context, reason, debugMode)
    logBlocked(context, debugMode .. " ranged", reason)
    return true
end

Internal.HandleRanged = handleRanged

return Engagement
