local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal

local ATTACK_INTERRUPT_STATES = {
    attack = true,
    ["attack-network"] = true,
    lunge = true,
    ["lunge-network"] = true,
}

local function syncFallbackWielder(fakeZombie, attackerZombie)
    if not fakeZombie or not attackerZombie then return end
    if attackerZombie.getX and fakeZombie.setX then
        fakeZombie:setX(attackerZombie:getX())
    end
    if attackerZombie.getY and fakeZombie.setY then
        fakeZombie:setY(attackerZombie:getY())
    end
    if attackerZombie.getZ and fakeZombie.setZ then
        fakeZombie:setZ(attackerZombie:getZ())
    end
end

local function isZombieOnFloor(zombie)
    if not zombie then return false end
    if zombie.isOnFloor and zombie:isOnFloor() == true then return true end
    if zombie.isKnockedDown and zombie:isKnockedDown() == true then return true end
    if zombie.isCrawling and zombie:isCrawling() == true then return true end
    if zombie.isProne and zombie:isProne() == true then return true end
    return false
end

local function shouldInterruptCloseLunge(attackerZombie, targetZombie, wasOnFloor)
    local stateName
    local dx
    local dy
    if not attackerZombie or not targetZombie
        or wasOnFloor == true
        or (wasOnFloor == nil and isZombieOnFloor(targetZombie))
    then
        return false
    end
    stateName = targetZombie.getActionStateName
        and string.lower(tostring(targetZombie:getActionStateName() or ""))
        or ""
    if not ATTACK_INTERRUPT_STATES[stateName] then
        return false
    end
    if attackerZombie.getX and attackerZombie.getY
        and targetZombie.getX and targetZombie.getY
    then
        dx = targetZombie:getX() - attackerZombie:getX()
        dy = targetZombie:getY() - attackerZombie:getY()
        return ((dx * dx) + (dy * dy)) <= (1.05 * 1.05)
    end
    return true
end

local function applyDirectReaction(targetZombie, reactionName, options)
    local useHitReaction = reactionName ~= nil
    local useStagger = (not useHitReaction)
        and (options == nil or options.stagger ~= false)
    local knockdown = options and options.knockdown == true and not isZombieOnFloor(targetZombie)
    if useHitReaction then
        if targetZombie.setStaggerBack then
            targetZombie:setStaggerBack(false)
        end
        if targetZombie.setHitReaction then
            targetZombie:setHitReaction(reactionName)
        end
        if knockdown and targetZombie.setKnockedDown then
            targetZombie:setKnockedDown(true)
        end
        if targetZombie.reportEvent then
            targetZombie:reportEvent("wasHit")
        end
        return true, false
    end
    if targetZombie.setHitReaction then
        targetZombie:setHitReaction("")
    end
    if useStagger and targetZombie.setStaggerBack then
        targetZombie:setStaggerBack(true)
    end
    if knockdown and targetZombie.setKnockedDown then
        targetZombie:setKnockedDown(true)
    end
    return false, useStagger == true
end

function ZombieReaction.ApplyWeaponHit(
    attackerZombie,
    targetZombie,
    weaponItem,
    scaledDamage,
    options
)
    local fakeZombie
    local wielder
    local applied = false
    local beforeHealth
    local afterHealth
    local hitReaction
    local prevZombieHitReaction = nil
    local hadPrevCrit = false
    local prevCrit = false
    local ownsHitReaction = false
    local forcedStagger = false
    local modData
    local state
    if not targetZombie or targetZombie:isDead() then return false end
    options = type(options) == "table" and options or {}
    hitReaction = Internal.NormalizeHitReaction(options.hitReaction, nil)
    Internal.ApplyHitContext(attackerZombie, targetZombie, options)

    if weaponItem and targetZombie.Hit then
        beforeHealth = tonumber(targetZombie:getHealth()) or 0
        fakeZombie = getCell and getCell():getFakeZombieForHit() or nil
        wielder = attackerZombie or fakeZombie
        if wielder == fakeZombie and attackerZombie then
            syncFallbackWielder(fakeZombie, attackerZombie)
        end
        if wielder and wielder.setVariable then
            if wielder.getVariableString then
                prevZombieHitReaction = wielder:getVariableString("ZombieHitReaction")
            end
            wielder:setVariable("ZombieHitReaction", hitReaction or "")
        end
        if wielder and wielder.setCriticalHit then
            if wielder.isCriticalHit then
                hadPrevCrit = true
                prevCrit = wielder:isCriticalHit() == true
            end
            wielder:setCriticalHit(options.critical == true or options.knockdown == true)
        end
        -- Last-resort Java boundary only: the overloaded engine call may reject
        -- a valid-looking Kahlua signature. The health fallback handles it.
        applied = pcall(function()
            targetZombie:Hit(
                weaponItem,
                wielder,
                tonumber(scaledDamage) or 0,
                false,
                1,
                false
            )
        end)
        if wielder and wielder.setVariable then
            if prevZombieHitReaction ~= nil and prevZombieHitReaction ~= "" then
                wielder:setVariable("ZombieHitReaction", prevZombieHitReaction)
            elseif wielder.clearVariable then
                wielder:clearVariable("ZombieHitReaction")
            else
                wielder:setVariable("ZombieHitReaction", "")
            end
        end
        if wielder and wielder.setCriticalHit and hadPrevCrit then
            wielder:setCriticalHit(prevCrit)
        elseif wielder and wielder.setCriticalHit then
            wielder:setCriticalHit(false)
        end
        afterHealth = tonumber(targetZombie:getHealth()) or beforeHealth
        applied = applied == true and afterHealth < (beforeHealth - 0.0001)
        -- IsoZombie.hitConsequences (Build 42.23 IsoZombie.java:4275) installs
        -- `wielder` into `targetZombie.target`. Because NPC bodies are
        -- IsoZombie shells (not IsoPlayer), immediately clear any native target
        -- slot pointing at an NPC/fake wielder so window/attack states never
        -- dereference player-only methods during hitSettling.
        if targetZombie.getTarget and targetZombie.setTarget then
            local currentTarget = targetZombie:getTarget()
            if currentTarget ~= nil and (
                currentTarget == wielder
                or currentTarget == attackerZombie
                or (PNC.Core and PNC.Core.IsManagedNPCBody
                    and PNC.Core.IsManagedNPCBody(currentTarget))
            ) then
                targetZombie:setTarget(nil)
            end
        end
    end

    if not targetZombie:isDead() then
        local wasOnFloor = isZombieOnFloor(targetZombie)
        if targetZombie.setAttackedBy and attackerZombie then
            targetZombie:setAttackedBy(attackerZombie)
        end
        -- Restore Build 42 IsoPlayer parity post-Hit:
        -- 1) IsoGameCharacter.processHitDamage skips the 2.0x hitForce boost
        --    for non-IsoPlayer wielders, weakening weapon stagger strength.
        -- 2) IsoZombie.hitConsequences skips setKnockedDown on MP servers.
        -- 3) IsoZombie.Hit gates close-range lunge/attack StaggerBack interrupt
        --    on (wielder instanceof IsoPlayer).
        if options.hitForce ~= nil and targetZombie.setHitForce then
            targetZombie:setHitForce(tonumber(options.hitForce) or 0.92)
        end
        if options.staggerTimeMod ~= nil and targetZombie.setStaggerTimeMod then
            targetZombie:setStaggerTimeMod(tonumber(options.staggerTimeMod) or 1.0)
        end
        if applied then
            if options.knockdown == true and not wasOnFloor
                and targetZombie.setKnockedDown
            then
                targetZombie:setKnockedDown(true)
                if hitReaction ~= nil and targetZombie.setStaggerBack then
                    targetZombie:setStaggerBack(false)
                end
            elseif hitReaction == nil and options.stagger ~= false
                and targetZombie.setStaggerBack
            then
                targetZombie:setStaggerBack(true)
                forcedStagger = true
            end
            if shouldInterruptCloseLunge(attackerZombie, targetZombie, wasOnFloor) then
                if targetZombie.setHitForce then
                    targetZombie:setHitForce(
                        math.max(tonumber(options.hitForce) or 0.5, 0.5)
                    )
                end
                if targetZombie.setStaggerBack then
                    targetZombie:setStaggerBack(true)
                    forcedStagger = true
                end
                if StaggerBackState and StaggerBackState.instance
                    and targetZombie.changeState
                then
                    targetZombie:changeState(StaggerBackState.instance())
                end
            end
            ownsHitReaction = hitReaction ~= nil
        else
            ownsHitReaction, forcedStagger = applyDirectReaction(
                targetZombie,
                hitReaction,
                options
            )
            if shouldInterruptCloseLunge(attackerZombie, targetZombie, wasOnFloor)
                and StaggerBackState and StaggerBackState.instance
                and targetZombie.changeState
            then
                if targetZombie.setHitForce then
                    targetZombie:setHitForce(
                        math.max(tonumber(options.hitForce) or 0.5, 0.5)
                    )
                end
                if targetZombie.setStaggerBack then
                    targetZombie:setStaggerBack(true)
                    forcedStagger = true
                end
                targetZombie:changeState(StaggerBackState.instance())
            end
        end
        Internal.BeginEngineHitSettle(
            targetZombie,
            options,
            ownsHitReaction
        )
        modData, state = Internal.GetReactionState(targetZombie)
        if modData and state then
            state.pncForcedStagger = forcedStagger == true
            state.pncHitReaction = ownsHitReaction == true
        end
    end
    -- Manual displacement remains reserved for explicit shoves / barehand push.
    if options.manualPush == true then
        Internal.BeginReaction(attackerZombie, targetZombie, options)
    end
    return applied == true
end

function ZombieReaction.ApplyReplicatedHit(
    attackerZombie,
    targetZombie,
    options
)
    local health
    local modData
    local state
    local hitReaction
    local ownsHitReaction
    local forcedStagger
    if not targetZombie or (targetZombie.isDead and targetZombie:isDead()) then
        return false
    end
    options = type(options) == "table" and options or {}
    health = tonumber(options.health)
    -- This is a server-authored result, not client-side damage simulation.
    if health and health > 0 and targetZombie.setHealth then
        targetZombie:setHealth(health)
    end
    Internal.ApplyHitContext(attackerZombie, targetZombie, options)
    hitReaction = Internal.NormalizeHitReaction(options.hitReaction, nil)
    -- Never apply an invalid HitReaction string or combine HitReaction with
    -- BumpType("stagger"): vanilla ActionGraph transitions either enter
    -- hitreaction (driven by a valid vanilla HitReaction + wasHit) OR enter
    -- staggerback (driven by bStaggerBack without a BumpType override).
    ownsHitReaction, forcedStagger = applyDirectReaction(
        targetZombie,
        hitReaction,
        options
    )
    local settleMs = tonumber(options.settleMs)
        or (options.knockdown == true and 950
            or (tostring(options.kind or "") == "ranged" and 460 or 600))
    Internal.BeginEngineHitSettle(
        targetZombie,
        {
            kind = options.kind,
            weaponFamily = options.weaponFamily,
            knockdown = options.knockdown == true,
            settleMs = settleMs,
        },
        ownsHitReaction
    )
    modData, state = Internal.GetReactionState(targetZombie)
    if modData and state then
        state.pncForcedStagger = forcedStagger == true
        state.pncHitReaction = ownsHitReaction == true
        state.knockdown = options.knockdown == true
    end
    return true
end

return ZombieReaction
