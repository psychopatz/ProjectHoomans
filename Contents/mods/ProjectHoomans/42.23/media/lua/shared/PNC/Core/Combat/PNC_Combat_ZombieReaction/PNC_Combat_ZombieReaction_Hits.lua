local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal

local ATTACK_INTERRUPT_STATES = {
    attack = true,
    ["attack-network"] = true,
    lunge = true,
    ["lunge-network"] = true,
}

local NEXT_REACTION_SEQ = 0

local function nextReactionSeq()
    NEXT_REACTION_SEQ = NEXT_REACTION_SEQ + 1
    return NEXT_REACTION_SEQ
end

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
    if Internal.IsZombieOnFloor then
        return Internal.IsZombieOnFloor(zombie) == true
    end
    if not zombie then return false end
    if zombie.isOnFloor and zombie:isOnFloor() == true then return true end
    if zombie.isKnockedDown and zombie:isKnockedDown() == true then return true end
    if zombie.isCrawling and zombie:isCrawling() == true then return true end
    if zombie.isProne and zombie:isProne() == true then return true end
    return false
end

local function currentActionState(zombie)
    if not zombie or not zombie.getActionStateName then return "" end
    return string.lower(tostring(zombie:getActionStateName() or ""))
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
    stateName = currentActionState(targetZombie)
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

-- Enforce Build 42 ActionGroup invariants for direct reaction entry:
--   * Floored/crawling/falldown zombies only take HitReaction="Floor".
--   * Always clear usePhysicHitReaction so to_knockeddown-* is unblocked and
--     staggerback can never slip into dead-end staggerback-ragdoll.
--   * Never combine bStaggerBack=true with HitReaction (blocks to_knockeddown-*).
--   * Never clear HitReaction("") while already inside hitreaction (ShotDefault
--     has no clip); letting hitreaction/to_staggerback.xml exit clears it safely.
local function applyDirectReaction(targetZombie, reactionName, options)
    local onFloor = isZombieOnFloor(targetZombie)
    local actionState = currentActionState(targetZombie)
    local inHitReaction = actionState:find("hitreaction", 1, true) ~= nil
    local knockdown = options and options.knockdown == true and not onFloor
    local useHitReaction
    local useStagger

    Internal.DisableRagdollPhysics(targetZombie)

    if onFloor then
        reactionName = "Floor"
        knockdown = false
    elseif reactionName ~= nil and knockdown then
        reactionName, knockdown = Internal.EnsureKnockdownCompatibleReaction(
            reactionName,
            knockdown,
            options and options.playerAttackPosition or nil
        )
    end

    useHitReaction = reactionName ~= nil
    useStagger = (not useHitReaction)
        and (not onFloor)
        and (options == nil or options.stagger ~= false)

    if useHitReaction then
        if targetZombie.setStaggerBack then
            targetZombie:setStaggerBack(false)
        end
        if targetZombie.setHitReaction then
            targetZombie:setHitReaction(reactionName)
        end
        if targetZombie.setKnockedDown then
            targetZombie:setKnockedDown(knockdown == true)
        end
        if targetZombie.reportEvent then
            targetZombie:reportEvent("wasHit")
        end
        return true, false, reactionName, knockdown == true
    end

    if (not inHitReaction) and targetZombie.setHitReaction then
        targetZombie:setHitReaction("")
    end
    if useStagger and targetZombie.setStaggerBack then
        targetZombie:setStaggerBack(true)
    end
    if targetZombie.setKnockedDown then
        targetZombie:setKnockedDown(knockdown == true)
    end
    return false, useStagger == true, nil, knockdown == true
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
    local knockdown
    local prevZombieHitReaction = nil
    local hadPrevCrit = false
    local prevCrit = false
    local ownsHitReaction = false
    local forcedStagger = false
    local modData
    local state
    local wasOnFloor
    local seq
    if not targetZombie or targetZombie:isDead() then return false end
    options = type(options) == "table" and options or {}
    wasOnFloor = isZombieOnFloor(targetZombie)
    hitReaction = Internal.NormalizeHitReaction(options.hitReaction, nil)
    knockdown = options.knockdown == true and not wasOnFloor
    if wasOnFloor then
        hitReaction = "Floor"
        knockdown = false
    elseif hitReaction ~= nil and knockdown then
        hitReaction, knockdown = Internal.EnsureKnockdownCompatibleReaction(
            hitReaction,
            knockdown,
            options.playerAttackPosition
        )
    end
    options.hitReaction = hitReaction
    options.knockdown = knockdown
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
            wielder:setCriticalHit(options.critical == true or knockdown == true)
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
        -- CombatManager.processHit sets usePhysicHitReaction=true on ranged
        -- hits, which blocks to_knockeddown-* edges and traps subsequent
        -- shoves inside staggerback-ragdoll (no to_idle exit). Clear it here.
        Internal.DisableRagdollPhysics(targetZombie)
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
            targetZombie:setHitForce(
                Internal.ClampSafeHitForce(options.hitForce, 0.92)
            )
        end
        if options.staggerTimeMod ~= nil and targetZombie.setStaggerTimeMod then
            targetZombie:setStaggerTimeMod(tonumber(options.staggerTimeMod) or 1.0)
        end
        if applied then
            if wasOnFloor then
                if targetZombie.setHitReaction then
                    targetZombie:setHitReaction("Floor")
                end
                if targetZombie.setStaggerBack then
                    targetZombie:setStaggerBack(false)
                end
            elseif knockdown == true and targetZombie.setKnockedDown then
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
                Internal.DisableRagdollPhysics(targetZombie)
                if currentActionState(targetZombie):find("hitreaction", 1, true) == nil
                    and targetZombie.setHitReaction
                then
                    -- StaggerBackState.exit() never clears HitReaction; strip
                    -- any HitReaction set by Hit() before forcing StaggerBack.
                    targetZombie:setHitReaction("")
                end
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
                ownsHitReaction = false
            else
                ownsHitReaction = hitReaction ~= nil
            end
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
                Internal.DisableRagdollPhysics(targetZombie)
                if currentActionState(targetZombie):find("hitreaction", 1, true) == nil
                    and targetZombie.setHitReaction
                then
                    targetZombie:setHitReaction("")
                end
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
                ownsHitReaction = false
            end
        end
        seq = tonumber(options.reactionSeq) or nextReactionSeq()
        options.reactionSeq = seq
        Internal.BeginEngineHitSettle(
            targetZombie,
            options,
            ownsHitReaction
        )
        modData, state = Internal.GetReactionState(targetZombie)
        if modData and state then
            state.pncForcedStagger = forcedStagger == true
            state.pncHitReaction = ownsHitReaction == true
            state.lastAppliedSeq = seq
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
    local appliedReaction
    local appliedKnockdown
    local incomingSeq
    if not targetZombie or (targetZombie.isDead and targetZombie:isDead()) then
        return false
    end
    options = type(options) == "table" and options or {}
    modData, state = Internal.GetReactionState(targetZombie)
    incomingSeq = tonumber(options.reactionSeq)
    -- Deduplicate listen-host / SP local loopback so an authority-applied hit
    -- is never applied a second time to the same zombie one tick later.
    if incomingSeq ~= nil and state
        and tonumber(state.lastAppliedSeq) == incomingSeq
    then
        return false
    end
    health = tonumber(options.health)
    -- This is a server-authored result, not client-side damage simulation.
    if health and health > 0 and targetZombie.setHealth then
        targetZombie:setHealth(health)
    end
    hitReaction = Internal.NormalizeHitReaction(options.hitReaction, nil)
    if isZombieOnFloor(targetZombie) then
        hitReaction = "Floor"
        options.knockdown = false
        options.stagger = false
    elseif hitReaction ~= nil and options.knockdown == true then
        hitReaction, options.knockdown =
            Internal.EnsureKnockdownCompatibleReaction(
                hitReaction,
                true,
                options.playerAttackPosition
            )
    end
    options.hitReaction = hitReaction
    Internal.ApplyHitContext(attackerZombie, targetZombie, options)
    ownsHitReaction, forcedStagger, appliedReaction, appliedKnockdown =
        applyDirectReaction(targetZombie, hitReaction, options)
    local settleMs = tonumber(options.settleMs)
        or (appliedKnockdown == true and 950
            or (tostring(options.kind or "") == "ranged" and 460 or 600))
    Internal.BeginEngineHitSettle(
        targetZombie,
        {
            kind = options.kind,
            weaponFamily = options.weaponFamily,
            knockdown = appliedKnockdown == true,
            settleMs = settleMs,
        },
        ownsHitReaction
    )
    modData, state = Internal.GetReactionState(targetZombie)
    if modData and state then
        state.pncForcedStagger = forcedStagger == true
        state.pncHitReaction = ownsHitReaction == true
        state.knockdown = appliedKnockdown == true
        state.hitReaction = appliedReaction
        if incomingSeq ~= nil then
            state.lastAppliedSeq = incomingSeq
        end
    end
    return true
end

return ZombieReaction
