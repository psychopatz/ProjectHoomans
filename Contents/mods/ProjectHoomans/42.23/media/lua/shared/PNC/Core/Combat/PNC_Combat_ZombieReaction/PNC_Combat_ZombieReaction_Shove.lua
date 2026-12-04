local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal

local NEXT_SHOVE_SEQ = 100000

local function nextShoveSeq()
    NEXT_SHOVE_SEQ = NEXT_SHOVE_SEQ + 1
    return NEXT_SHOVE_SEQ
end

local function resolvePushDirection(attackerZombie, targetZombie)
    local dx
    local dy
    local len
    local forward
    if attackerZombie and targetZombie then
        dx = targetZombie:getX() - attackerZombie:getX()
        dy = targetZombie:getY() - attackerZombie:getY()
        len = math.sqrt((dx * dx) + (dy * dy))
        if len > 0.001 then return dx / len, dy / len end
    end
    forward = targetZombie and targetZombie.getForwardDirection
        and targetZombie:getForwardDirection() or nil
    if forward then
        dx = tonumber(forward:getX()) or 0
        dy = tonumber(forward:getY()) or 0
        len = math.sqrt((dx * dx) + (dy * dy))
        if len > 0.001 then return dx / len, dy / len end
    end
    return 1, 0
end

local function beginReaction(attackerZombie, targetZombie, options)
    local modData
    local state
    local dirX
    local dirY
    local now
    local durationMs
    local pushDurationMs
    local pushDistance
    local stepDistance
    local hitReaction
    local useStagger
    local knockdown
    local onFloor
    local actionState
    local inHitReaction
    local inStagger
    local settleMs
    local hardWindowMs
    local seq

    if not targetZombie or targetZombie:isDead() then return false end
    modData, state = Internal.GetReactionState(targetZombie)
    if not modData then return false end

    options = type(options) == "table" and options or {}
    now = PNC.Core.Now()
    durationMs = math.max(80,
        tonumber(options.durationMs)
            or Internal.DEFAULT_DURATION_MS)
    pushDurationMs = math.max(0,
        tonumber(options.pushDurationMs)
            or Internal.DEFAULT_PUSH_DURATION_MS)
    pushDistance = math.max(0,
        tonumber(options.pushDistance)
            or Internal.DEFAULT_PUSH_DISTANCE)
    stepDistance = math.max(0.02,
        tonumber(options.stepDistance)
            or Internal.DEFAULT_STEP_DISTANCE)
    dirX, dirY = resolvePushDirection(attackerZombie, targetZombie)

    onFloor = Internal.IsZombieOnFloor and Internal.IsZombieOnFloor(targetZombie) == true
        or false
    actionState = targetZombie.getActionStateName
        and string.lower(tostring(targetZombie:getActionStateName() or ""))
        or ""
    inHitReaction = actionState:find("hitreaction", 1, true) ~= nil
    inStagger = actionState:find("stagger", 1, true) ~= nil
        or actionState:find("hitwhilestaggered", 1, true) ~= nil

    hitReaction = Internal.NormalizeHitReaction(options.hitReaction, nil)
    knockdown = (not onFloor) and (
        options.knockdown == true
        or (options.heavy == true and options.knockdown ~= false)
    ) or false

    if onFloor then
        -- Floor zombies cannot enter staggerback cleanly; use Floor hitreaction.
        hitReaction = "Floor"
        useStagger = false
        knockdown = false
        pushDistance = 0
        pushDurationMs = 0
    else
        if hitReaction ~= nil and knockdown then
            hitReaction, knockdown = Internal.EnsureKnockdownCompatibleReaction(
                hitReaction,
                knockdown,
                options.playerAttackPosition
            )
        end
        useStagger = (hitReaction == nil) and (options.stagger ~= false)
    end

    options.hitReaction = hitReaction
    options.knockdown = knockdown
    options.stagger = useStagger

    -- Always clear usePhysicHitReaction before entering staggerback/hitreaction
    -- so a previously shot zombie can never fall into dead-end staggerback-ragdoll.
    Internal.ApplyHitContext(attackerZombie, targetZombie, options)

    if hitReaction ~= nil then
        if targetZombie.setStaggerBack then
            targetZombie:setStaggerBack(false)
        end
        if targetZombie.setHitReaction then
            targetZombie:setHitReaction(hitReaction)
        end
        if targetZombie.setKnockedDown then
            targetZombie:setKnockedDown(knockdown == true)
        end
        if targetZombie.reportEvent then
            targetZombie:reportEvent("wasHit")
        end
    else
        -- Explicit shoves request vanilla StaggerBackState directly without
        -- overriding BumpType or writing invalid player "HitReaction" strings.
        -- If currently inside hitreaction, leave HitReaction intact until
        -- hitreaction/to_staggerback.xml runs ZombieHitReactionState.exit().
        if (not inHitReaction) and targetZombie.setHitReaction then
            targetZombie:setHitReaction("")
        end
        if useStagger and targetZombie.setStaggerBack then
            targetZombie:setStaggerBack(true)
        end
        if targetZombie.setKnockedDown then
            targetZombie:setKnockedDown(knockdown == true)
        end
        -- Re-shoving a zombie that is already in staggerback refreshes its
        -- vanilla StaggerBackState delay timer cleanly instead of stalling.
        if inStagger and useStagger and not knockdown
            and targetZombie.setStateEventDelayTimer
        then
            local force = Internal.ClampSafeHitForce(options.hitForce, 0.92)
            local timeMod = tonumber(options.staggerTimeMod) or 1.0
            local timer = math.max(20.0, math.min(30.0, 35.0 * force * timeMod))
            targetZombie:setStateEventDelayTimer(timer)
        end
    end

    settleMs = math.max(durationMs, tonumber(options.settleMs) or 0)
    hardWindowMs = hitReaction ~= nil
        and Internal.HARD_STUCK_HITREACTION_MS
        or Internal.HARD_STUCK_STAGGER_MS
    seq = tonumber(options.reactionSeq) or nextShoveSeq()
    options.reactionSeq = seq

    state = state or {}
    state.kind = tostring(options.kind or "melee")
    state.weaponFamily = options.weaponFamily or state.weaponFamily
    state.startedAt = now
    state.engineOwned = false
    state.pncForcedStagger = useStagger == true
    state.pncHitReaction = hitReaction ~= nil
    state.knockdown = knockdown == true
    state.expiresAt = math.max(tonumber(state.expiresAt) or 0, now + settleMs)
    state.hardStuckAt = math.max(
        tonumber(state.hardStuckAt) or 0,
        now + math.max(settleMs + 600, hardWindowMs)
    )
    state.pushExpiresAt = math.max(tonumber(state.pushExpiresAt) or 0,
        now + pushDurationMs)
    state.remainingPush = math.max(tonumber(state.remainingPush) or 0,
        pushDistance)
    state.stepDistance = math.max(tonumber(state.stepDistance) or 0,
        stepDistance)
    state.lastPushAt = tonumber(state.lastPushAt) or 0
    state.dirX = dirX
    state.dirY = dirY
    state.lastAppliedSeq = seq
    modData.PNC_CombatReaction = state
    Internal.TrackReactionZombie(targetZombie)

    if PNC.ZombieAggro and PNC.ZombieAggro.OnZombieProvoked
        and attackerZombie
    then
        PNC.ZombieAggro.OnZombieProvoked(targetZombie, attackerZombie)
    end
    return true
end

Internal.BeginReaction = beginReaction

function ZombieReaction.Start(attackerZombie, targetZombie, options)
    return beginReaction(attackerZombie, targetZombie, options or {})
end

return ZombieReaction
