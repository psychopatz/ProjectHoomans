PNC = PNC or {}
PNC.CombatZombieReaction = PNC.CombatZombieReaction or {}

local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal or {}
ZombieReaction.Internal = Internal

Internal.PUSH_INTERVAL_MS = 45
Internal.DEFAULT_DURATION_MS = 220
Internal.DEFAULT_PUSH_DURATION_MS = 150
Internal.DEFAULT_PUSH_DISTANCE = 0.18
Internal.DEFAULT_STEP_DISTANCE = 0.06
Internal.ENGINE_HIT_SETTLE_MS = 650
Internal.MIN_ENGINE_REACTION_MS = 110

-- Exact Build 42.23 vanilla HitReaction values (zombie/combat/HitReaction.java)
-- minus bare "Shot" (which triggers an unchecked (IsoPlayer) cast inside
-- CombatManager.processHit when wielder is an IsoZombie) and minus the invalid
-- player-only string "HitReaction" (which enters zombie hitreaction without a
-- matching AnimSet clip so ActiveAnimFinishing never fires).
Internal.VALID_VANILLA_HIT_REACTIONS = {
    headleft = "HeadLeft",
    headright = "HeadRight",
    headtop = "HeadTop",
    uppercut = "Uppercut",
    floor = "Floor",
    gettingupfront = "GettingUpFront",
    knifedeath = "KnifeDeath",
    hitspeardeath1 = "HitSpearDeath1",
    hitspeardeath2 = "HitSpearDeath2",
    chainsaw = "Chainsaw",
    onknees = "OnKnees",
    eating = "Eating",
    shotheadfwd = "ShotHeadFwd",
    shotheadfwd02 = "ShotHeadFwd02",
    shotheadbwd = "ShotHeadBwd",
    shotbelly = "ShotBelly",
    shotbellystep = "ShotBellyStep",
    shotbellystepbehind = "ShotBellyStepBehind",
    shotchest = "ShotChest",
    shotchestl = "ShotChestL",
    shotchestr = "ShotChestR",
    shotcheststepl = "ShotChestStepL",
    shotcheststepr = "ShotChestStepR",
    shotshoulderl = "ShotShoulderL",
    shotshoulderr = "ShotShoulderR",
    shotshoulderstepl = "ShotShoulderStepL",
    shotshoulderstepr = "ShotShoulderStepR",
    shotlegl = "ShotLegL",
    shotlegr = "ShotLegR",
}

function Internal.NormalizeHitReaction(value, fallback)
    if value == nil then return fallback end
    local key = string.lower(tostring(value))
    if key == "" then return fallback end
    local canonical = Internal.VALID_VANILLA_HIT_REACTIONS[key]
    if canonical ~= nil then
        return canonical
    end
    return fallback
end

ZombieReaction.NormalizeHitReaction = Internal.NormalizeHitReaction

function Internal.GetSquare(x, y, z)
    if not getCell then return nil end
    return getCell():getGridSquare(math.floor(x), math.floor(y), z)
end

function Internal.IsSquareWalkable(x, y, z, fromX, fromY, fromZ)
    local TraversalQuery = PNC.TraversalQuery
    if TraversalQuery and TraversalQuery.CanStep then
        return TraversalQuery.CanStep(fromX, fromY, fromZ, x, y, z)
    end
    local square = Internal.GetSquare(x, y, z)
    if not square then return false end
    return square:isFree(false)
        and (not square:isSolid())
        and (not square:isSolidTrans())
end

function Internal.GetReactionState(zombie)
    local modData = zombie and zombie.getModData
        and zombie:getModData() or nil
    return modData, modData and modData.PNC_CombatReaction or nil
end

function Internal.ClearReactionState(zombie, modData)
    if modData then modData.PNC_CombatReaction = nil end
end

function ZombieReaction.IsDamageReactionStateName(actionState, includeBumped)
    local name = string.lower(tostring(actionState or ""))
    if name == "" then return false end
    if includeBumped == true and name:find("bump", 1, true) ~= nil then
        return true
    end
    return name:find("stagger", 1, true) ~= nil
        or name:find("hitreaction", 1, true) ~= nil
        or name:find("hitwhilestaggered", 1, true) ~= nil
        or name:find("knockeddown", 1, true) ~= nil
        or name:find("knockdown", 1, true) ~= nil
        or name:find("falldown", 1, true) ~= nil
        or name:find("onground", 1, true) ~= nil
end

function ZombieReaction.IsDamageReactionState(zombie, includeBumped)
    local name = zombie
        and zombie.getActionStateName
        and tostring(zombie:getActionStateName() or "")
        or ""
    return ZombieReaction.IsDamageReactionStateName(name, includeBumped)
end

Internal.IsDamageReactionStateName = ZombieReaction.IsDamageReactionStateName
Internal.IsDamageReactionState = ZombieReaction.IsDamageReactionState

function Internal.ReleaseReactionState(zombie, state, force)
    local actionState
    local isGroundOrFall
    local shouldReleaseStagger
    if not zombie then return end
    actionState = zombie.getActionStateName
        and string.lower(tostring(zombie:getActionStateName() or ""))
        or ""
    isGroundOrFall = actionState:find("onground", 1, true) ~= nil
        or actionState:find("falldown", 1, true) ~= nil
        or actionState:find("knockeddown", 1, true) ~= nil
    shouldReleaseStagger = (not isGroundOrFall) and (
        force == true
        or (state and state.pncForcedStagger == true)
        or Internal.IsDamageReactionStateName(actionState, true)
    )
    if shouldReleaseStagger and zombie.setStaggerBack then
        zombie:setStaggerBack(false)
    end
    if shouldReleaseStagger and zombie.setBumpDone then
        zombie:setBumpDone(true)
    end
    if shouldReleaseStagger and zombie.setVariable then
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end
    if shouldReleaseStagger and zombie.setBumpType then
        local bumpType = zombie.getBumpType
            and tostring(zombie:getBumpType() or "")
            or ""
        if bumpType:lower() == "stagger" then
            zombie:setBumpType("")
        end
    end
    if (not isGroundOrFall)
        and (force == true or (state and state.pncHitReaction == true))
        and zombie.setHitReaction
    then
        zombie:setHitReaction("")
    end
    if (not isGroundOrFall)
        and (shouldReleaseStagger or (state and state.pncHitReaction == true))
        and zombie.setStateEventDelayTimer
    then
        zombie:setStateEventDelayTimer(0)
    end
end

function Internal.ApplyHitContext(attackerZombie, targetZombie, options)
    local attackPos
    local hitFromBehind
    if not targetZombie then return end
    if targetZombie.setAttackedBy then
        targetZombie:setAttackedBy(attackerZombie
            or (getCell and getCell():getFakeZombieForHit() or nil))
    end
    if targetZombie.setPlayerAttackPosition then
        attackPos = options and options.playerAttackPosition or nil
        if attackPos == nil and attackerZombie and targetZombie.testDotSide then
            attackPos = targetZombie:testDotSide(attackerZombie)
        end
        if attackPos ~= nil then
            targetZombie:setPlayerAttackPosition(tostring(attackPos))
        end
    end
    if targetZombie.setHitFromBehind then
        if options and options.hitFromBehind ~= nil then
            hitFromBehind = options.hitFromBehind == true
        elseif attackerZombie and attackerZombie.isBehind then
            hitFromBehind = attackerZombie:isBehind(targetZombie) == true
        end
        if hitFromBehind ~= nil then
            targetZombie:setHitFromBehind(hitFromBehind)
        end
    end
    if targetZombie.setHitForce then
        targetZombie:setHitForce(tonumber(options and options.hitForce) or 0.92)
    end
    if options and options.staggerTimeMod ~= nil and targetZombie.setStaggerTimeMod then
        targetZombie:setStaggerTimeMod(tonumber(options.staggerTimeMod) or 1.0)
    end
end

function Internal.BeginEngineHitSettle(targetZombie, options, ownsHitReaction)
    local modData
    local state
    local now
    if not targetZombie or targetZombie:isDead() then return false end
    modData, state = Internal.GetReactionState(targetZombie)
    if not modData then return false end
    now = PNC.Core.Now()
    state = state or {}
    state.kind = options and tostring(options.kind or "weapon_hit")
        or "weapon_hit"
    state.weaponFamily = options and options.weaponFamily or state.weaponFamily
    state.engineOwned = true
    state.startedAt = now
    state.pncForcedStagger = false
    state.pncHitReaction = ownsHitReaction == true
    state.knockdown = options and options.knockdown == true or false
    state.expiresAt = math.max(
        tonumber(state.expiresAt) or 0,
        now + math.max(160,
            tonumber(options and options.settleMs)
                or Internal.ENGINE_HIT_SETTLE_MS)
    )
    state.remainingPush = 0
    modData.PNC_CombatReaction = state
    return true
end

return ZombieReaction
