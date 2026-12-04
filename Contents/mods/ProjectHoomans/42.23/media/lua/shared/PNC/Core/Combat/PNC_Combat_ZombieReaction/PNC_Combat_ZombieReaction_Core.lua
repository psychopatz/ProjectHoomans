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
-- Hard stuck-state watchdogs. Never clear HitReaction("") during normal clip
-- playback because AnimSets/zombie/hitreaction/ShotDefault.xml matches empty
-- hitreaction without an m_AnimName clip, preventing ActiveAnimFinishing.
Internal.HARD_STUCK_HITREACTION_MS = 2200
Internal.HARD_STUCK_STAGGER_MS = 1600
Internal.ActiveReactions = Internal.ActiveReactions
    or setmetatable({}, { __mode = "k" })

-- Exact Build 42.23 vanilla HitReaction values (zombie/combat/HitReaction.java
-- + AnimSets/zombie/hitreaction/BiteDefended.xml) minus bare "Shot" (unchecked
-- (IsoPlayer) cast inside CombatManager.processHit when wielder is IsoZombie)
-- and minus invalid player-only "HitReaction".
Internal.VALID_VANILLA_HIT_REACTIONS = {
    bitedefended = "BiteDefended",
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

-- Verified against Build 42 actiongroups/zombie/hitreaction/to_knockeddown-*.xml
-- and to_hitreaction-shothead-*.xml. Only these HitReaction strings have valid
-- knockdown/ground transitions out of hitreaction.
Internal.KNOCKDOWN_CAPABLE_HIT_REACTIONS = {
    HeadLeft = true,
    HeadRight = true,
    HeadTop = true,
    Uppercut = true,
    ShotChestStepL = true,
    ShotChestStepR = true,
    ShotLegL = true,
    ShotLegR = true,
    ShotShoulderL = true,
    ShotShoulderR = true,
    ShotHeadFwd = true,
    ShotHeadFwd02 = true,
    ShotHeadBwd = true,
}

local KNOCKDOWN_PROMOTION_MAP = {
    ShotChest = "ShotChestStepL",
    ShotChestL = "ShotChestStepL",
    ShotChestR = "ShotChestStepR",
    ShotShoulderStepL = "ShotShoulderL",
    ShotShoulderStepR = "ShotShoulderR",
    ShotBelly = "ShotChestStepL",
    ShotBellyStep = "ShotChestStepL",
    ShotBellyStepBehind = "ShotChestStepR",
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

function Internal.EnsureKnockdownCompatibleReaction(reactionName, knockdown, attackPos)
    if knockdown ~= true or reactionName == nil then
        return reactionName, knockdown == true
    end
    if Internal.KNOCKDOWN_CAPABLE_HIT_REACTIONS[reactionName] == true then
        return reactionName, true
    end
    local promoted = KNOCKDOWN_PROMOTION_MAP[reactionName]
    if promoted ~= nil then
        if promoted == "ShotChestStepL"
            and string.upper(tostring(attackPos or "")) == "RIGHT"
        then
            promoted = "ShotChestStepR"
        end
        return promoted, true
    end
    return reactionName, false
end

-- Base-game AnimSets/zombie/staggerback/ checks hitforce < 0.4 (GeneralStagger)
-- vs hitforce > 0.4 (defaultStaggerBack), leaving a gap at exactly 0.4.
function Internal.ClampSafeHitForce(force, fallback)
    local value = tonumber(force) or tonumber(fallback) or 0.92
    if value >= 0.39 and value <= 0.41 then
        return value >= 0.40 and 0.45 or 0.35
    end
    return value
end

-- Base-game testDotSide() returns FRONT/BEHIND/LEFT/RIGHT, which matches
-- AnimSets/zombie/staggerback/from*.xml for standing shoves. However,
-- actiongroups/zombie/staggerback/to_staggerback-knockeddown-fromBehind.xml
-- checks playerAttackPosition == "BACK" and to_staggerback-knockeddown.xml
-- checks playerAttackPosition == "FRONT".
function Internal.NormalizePlayerAttackPosition(attackPos, hitFromBehind, forStaggerKnockdown)
    local upper = string.upper(tostring(attackPos or ""))
    if upper == "" then
        upper = hitFromBehind == true and "BEHIND" or "FRONT"
    end
    if forStaggerKnockdown == true then
        if upper == "BEHIND" or upper == "BACK" or hitFromBehind == true then
            return "BACK"
        end
        return "FRONT"
    end
    if upper == "BACK" then
        return "BEHIND"
    end
    if upper ~= "FRONT" and upper ~= "BEHIND" and upper ~= "LEFT" and upper ~= "RIGHT" then
        return hitFromBehind == true and "BEHIND" or "FRONT"
    end
    return upper
end

-- Build 42 CombatManager.processHit sets usePhysicHitReaction=true on ranged
-- hits. That flag blocks all to_knockeddown-*.xml edges (<isFalse>) and causes
-- subsequent shoves to enter staggerback-ragdoll which has no to_idle exit.
function Internal.DisableRagdollPhysics(zombie)
    if not zombie then return end
    if zombie.setUsePhysicHitReaction then
        zombie:setUsePhysicHitReaction(false)
    end
end

function Internal.TrackReactionZombie(zombie)
    if not zombie then return end
    Internal.ActiveReactions[zombie] = true
end

function Internal.UntrackReactionZombie(zombie)
    if not zombie then return end
    Internal.ActiveReactions[zombie] = nil
end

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
    Internal.UntrackReactionZombie(zombie)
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

function Internal.IsGroundOrFallStateName(actionState)
    local name = string.lower(tostring(actionState or ""))
    return name:find("onground", 1, true) ~= nil
        or name:find("falldown", 1, true) ~= nil
        or name:find("knockeddown", 1, true) ~= nil
        or name:find("getup", 1, true) ~= nil
end

function Internal.IsZombieOnFloor(zombie)
    if not zombie then return false end
    if zombie.isOnFloor and zombie:isOnFloor() == true then return true end
    if zombie.isCrawling and zombie:isCrawling() == true then return true end
    if zombie.isProne and zombie:isProne() == true then return true end
    local actionState = zombie.getActionStateName
        and string.lower(tostring(zombie:getActionStateName() or ""))
        or ""
    return actionState == "onground"
        or actionState == "sitonground"
end

-- ReleaseReactionState(zombie, state, forceRecovery):
--   forceRecovery == false: normal post-clip cleanup after the engine has
--     already exited hitreaction/staggerback. Never clears HitReaction("")
--     while still inside hitreaction (which would select empty ShotDefault.xml).
--   forceRecovery == true: hard stuck-state watchdog recovery. Clears all
--     stale reaction flags (including bKnockedDown and usePhysicHitReaction)
--     and transitions a wedged zombie cleanly back to ZombieIdleState.
function Internal.ReleaseReactionState(zombie, state, forceRecovery)
    local actionState
    local isGroundOrFall
    local inHitReaction
    local inStagger
    local shouldReleaseStagger
    if not zombie then return end
    actionState = zombie.getActionStateName
        and string.lower(tostring(zombie:getActionStateName() or ""))
        or ""
    isGroundOrFall = Internal.IsGroundOrFallStateName(actionState)
    if isGroundOrFall then
        return
    end
    inHitReaction = actionState:find("hitreaction", 1, true) ~= nil
    inStagger = actionState:find("stagger", 1, true) ~= nil
        or actionState:find("hitwhilestaggered", 1, true) ~= nil
    local inOrphanedBiteBump = forceRecovery == true
        and actionState == "bumped"
        and zombie.getVariableBoolean
        and zombie:getVariableBoolean("PNCZombieBitingNPC") == true
        or false

    if forceRecovery ~= true and (inHitReaction or inStagger) then
        -- Still actively playing its engine reaction clip; never strip
        -- HitReaction("") mid-state or ShotDefault.xml will freeze it.
        return
    end

    Internal.DisableRagdollPhysics(zombie)
    if inOrphanedBiteBump then
        if zombie.setVariable then
            zombie:setVariable("PNCZombieBitingNPC", false)
            zombie:setVariable("BumpDone", true)
            zombie:setVariable("BumpAnimFinished", true)
        end
        if zombie.setBumpDone then zombie:setBumpDone(true) end
        if zombie.setBumpType then zombie:setBumpType("") end
        if zombie.setBumpedChr then zombie:setBumpedChr(nil) end
    end
    shouldReleaseStagger = forceRecovery == true
        or (state and state.pncForcedStagger == true)
        or inStagger
    if shouldReleaseStagger and zombie.setStaggerBack then
        zombie:setStaggerBack(false)
    end
    if forceRecovery == true and zombie.setKnockedDown then
        zombie:setKnockedDown(false)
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
    if (forceRecovery == true or (not inHitReaction and state and state.pncHitReaction == true))
        and zombie.setHitReaction
    then
        zombie:setHitReaction("")
    end
    if (forceRecovery == true
            or shouldReleaseStagger
            or (not inHitReaction and state and state.pncHitReaction == true))
        and zombie.setStateEventDelayTimer
    then
        zombie:setStateEventDelayTimer(0)
    end
    if forceRecovery == true and (inHitReaction or inStagger or inOrphanedBiteBump) then
        if zombie.reportEvent then
            zombie:reportEvent("ActiveAnimFinishing")
        end
        if zombie.changeState and ZombieIdleState and ZombieIdleState.instance then
            zombie:changeState(ZombieIdleState.instance())
        end
    end
end

function Internal.ApplyHitContext(attackerZombie, targetZombie, options)
    local attackPos
    local hitFromBehind
    local forStaggerKnockdown
    if not targetZombie then return end
    Internal.DisableRagdollPhysics(targetZombie)
    if targetZombie.setAttackedBy then
        targetZombie:setAttackedBy(attackerZombie
            or (getCell and getCell():getFakeZombieForHit() or nil))
    end
    if options and options.hitFromBehind ~= nil then
        hitFromBehind = options.hitFromBehind == true
    elseif attackerZombie and attackerZombie.isBehind then
        hitFromBehind = attackerZombie:isBehind(targetZombie) == true
    end
    if hitFromBehind ~= nil and targetZombie.setHitFromBehind then
        targetZombie:setHitFromBehind(hitFromBehind)
    end
    if targetZombie.setPlayerAttackPosition then
        attackPos = options and options.playerAttackPosition or nil
        if attackPos == nil and attackerZombie and targetZombie.testDotSide then
            attackPos = targetZombie:testDotSide(attackerZombie)
        end
        forStaggerKnockdown = options ~= nil
            and options.knockdown == true
            and (options.hitReaction == nil or options.stagger == true)
        attackPos = Internal.NormalizePlayerAttackPosition(
            attackPos,
            hitFromBehind,
            forStaggerKnockdown
        )
        targetZombie:setPlayerAttackPosition(attackPos)
    end
    if targetZombie.setHitForce then
        targetZombie:setHitForce(
            Internal.ClampSafeHitForce(options and options.hitForce, 0.92)
        )
    end
    if options and options.staggerTimeMod ~= nil and targetZombie.setStaggerTimeMod then
        targetZombie:setStaggerTimeMod(tonumber(options.staggerTimeMod) or 1.0)
    end
end

function Internal.BeginEngineHitSettle(targetZombie, options, ownsHitReaction)
    local modData
    local state
    local now
    local settleMs
    local hardWindowMs
    if not targetZombie or targetZombie:isDead() then return false end
    modData, state = Internal.GetReactionState(targetZombie)
    if not modData then return false end
    now = PNC.Core.Now()
    settleMs = math.max(
        160,
        tonumber(options and options.settleMs) or Internal.ENGINE_HIT_SETTLE_MS
    )
    hardWindowMs = ownsHitReaction == true
        and Internal.HARD_STUCK_HITREACTION_MS
        or Internal.HARD_STUCK_STAGGER_MS
    state = state or {}
    state.kind = options and tostring(options.kind or "weapon_hit")
        or "weapon_hit"
    state.weaponFamily = options and options.weaponFamily or state.weaponFamily
    state.engineOwned = true
    state.startedAt = now
    state.pncForcedStagger = false
    state.pncHitReaction = ownsHitReaction == true
    state.knockdown = options and options.knockdown == true or false
    state.expiresAt = math.max(tonumber(state.expiresAt) or 0, now + settleMs)
    state.hardStuckAt = math.max(
        tonumber(state.hardStuckAt) or 0,
        now + math.max(settleMs + 600, hardWindowMs)
    )
    state.remainingPush = 0
    modData.PNC_CombatReaction = state
    Internal.TrackReactionZombie(targetZombie)
    return true
end

return ZombieReaction
