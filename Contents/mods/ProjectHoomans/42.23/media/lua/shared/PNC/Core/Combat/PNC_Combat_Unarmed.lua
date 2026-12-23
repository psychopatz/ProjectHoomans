--[[
    PNC Combat Unarmed
    Owns unarmed shove and ground-finisher animation helpers plus zombie shove
    application used by melee and incapacitated combat flows.
]]

PNC = PNC or {}
PNC.CombatUnarmed = PNC.CombatUnarmed or {}

local Unarmed = PNC.CombatUnarmed
local ZombieReaction = PNC.CombatZombieReaction

local function isGroundTarget(target)
    local methods
    local i
    local method
    local ok
    local result
    local vars
    local actionState

    if not target then
        return false
    end

    methods = { "isOnFloor", "isFallOnFront", "isCrawling", "isKnockedDown", "isProne" }
    for i = 1, #methods do
        method = target[methods[i]]
        if type(method) == "function" then
            ok, result = pcall(method, target)
            if ok and result == true then
                return true
            end
        end
    end

    if target.getVariableBoolean then
        vars = { "bCrawling", "bBecomeCrawler", "FallOnFront", "bKnockedDown" }
        for i = 1, #vars do
            ok, result = pcall(target.getVariableBoolean, target, vars[i])
            if ok and result == true then
                return true
            end
        end
    end

    actionState = target.getActionStateName and string.lower(tostring(target:getActionStateName() or "")) or ""
    return actionState == "onground"
        or actionState == "sitonground"
        or actionState == "climbfence"
        or string.find(actionState, "knockeddown", 1, true) ~= nil
end

function Unarmed.IsGroundTarget(target)
    return isGroundTarget(target)
end

function Unarmed.PlayShove(zombie, record, target, options)
    if not zombie then
        return
    end
    if target and zombie.faceThisObject then
        zombie:faceThisObject(target)
    end
    if zombie.playSound and not (options and options.deferAudio == true) then
        zombie:playSound("AttackShove")
        zombie:playSound(zombie:isFemale() and "VoiceFemaleMeleeAttack" or "VoiceMaleMeleeAttack")
    end
end

function Unarmed.ApplyZombieShove(attackerZombie, targetZombie, options)
    local reactionOptions
    local started
    if not attackerZombie or not targetZombie or targetZombie:isDead() then
        return false
    end
    if ZombieReaction and ZombieReaction.ResolveReactionProfile then
        reactionOptions = ZombieReaction.ResolveReactionProfile(
            options and options.attackerRecord or nil,
            attackerZombie,
            targetZombie,
            { attackType = "melee", attackKind = "shove" },
            {
                attackKind = "shove",
                heavy = options and options.heavy == true,
                knockdown = options and options.knockdown,
                pushDistance = options and options.pushDistance,
                pushDurationMs = options and options.pushDurationMs,
                durationMs = options and options.durationMs,
                stepDistance = options and options.stepDistance,
            }
        )
        if options and options.kind then reactionOptions.kind = options.kind end
        if options and options.hitForce then
            reactionOptions.hitForce = tonumber(options.hitForce) or reactionOptions.hitForce
        end
        if options and options.stagger == false then
            reactionOptions.stagger = false
        end
    else
        reactionOptions = {
            kind = options and options.kind or "shove",
            hitReaction = nil,
            hitForce = tonumber(options and options.hitForce) or 1.08,
            pushDistance = tonumber(options and options.pushDistance) or 0.22,
            pushDurationMs = tonumber(options and options.pushDurationMs) or 160,
            durationMs = tonumber(options and options.durationMs) or 240,
            stepDistance = tonumber(options and options.stepDistance) or 0.07,
            stagger = options == nil or options.stagger ~= false,
            heavy = options and options.heavy == true,
            knockdown = options and options.knockdown == true,
        }
    end
    if ZombieReaction and ZombieReaction.Start then
        started = ZombieReaction.Start(attackerZombie, targetZombie, reactionOptions)
        if started and PNC.Network and PNC.Network.BroadcastZombieReaction then
            PNC.Network.BroadcastZombieReaction(targetZombie, attackerZombie, reactionOptions)
        end
        return started
    end
    if targetZombie.setAttackedBy then
        targetZombie:setAttackedBy(attackerZombie)
    end
    if targetZombie.setHitForce then
        targetZombie:setHitForce(reactionOptions.hitForce or 1.08)
    end
    if targetZombie.setStaggerBack then
        targetZombie:setStaggerBack(true)
    end
    return true
end

function Unarmed.ApplyHumanShove(attackerZombie, targetBody, targetRecord, options)
    if not attackerZombie or not targetBody then
        return false
    end
    if targetBody.isDead and targetBody:isDead() then
        return false
    end
    if targetBody.setStaggerBack then
        targetBody:setStaggerBack(true)
    end
    if targetBody.setHitForce then
        targetBody:setHitForce(tonumber(options and options.hitForce) or 0.95)
    end
    if targetRecord and PNC.Combat and type(PNC.Combat.CancelAttackAction) == "function" then
        PNC.Combat.CancelAttackAction(targetRecord, targetBody, nil, "shoved_back")
    end
    return true
end

function Unarmed.PlayGroundAttack(zombie, record, target, options)
    local anim = "PNC_Attack2HStamp"
    if not zombie then
        return anim
    end
    if target and (target.isCrawling and target:isCrawling() or target.isProne and target:isProne()) then
        anim = "PNC_Attack2HFloor"
    end
    if zombie.playSound and not (options and options.deferAudio == true) then
        if anim == "PNC_Attack2HStamp" then
            zombie:playSound("AttackStomp")
            zombie:playSound(zombie:isFemale() and "VoiceFemaleMeleeStomp" or "VoiceMaleMeleeStomp")
        else
            zombie:playSound(zombie:isFemale() and "VoiceFemaleMeleeAttack" or "VoiceMaleMeleeAttack")
        end
    end
    return anim
end
