--[[
    PNC Zombie Aggro Bite Grapple
    Coordinates paired zombie + NPC grapple/struggle/shove-off/drag-down
    animations and bounded NPC movement holds across SP and MP.
]]

local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local Core = PNC.Core
local Const = PNC.Const
local State = ZombieAggro.State

local DRAG_DOWN_MIN_GRAPPLERS = 3

local function isDragDownAllowed()
    local lore = type(SandboxVars) == "table" and SandboxVars.ZombieLore or nil
    if type(lore) == "table" and lore.ZombiesDragDown == false then
        return false
    end
    return true
end

local function isNPCLowPosture(npcBody, record)
    if record and record.health and record.health.state == "incapacitated" then
        return true
    end
    if not npcBody then return false end
    return (npcBody.isOnFloor and npcBody:isOnFloor() == true)
        or (npcBody.isProne and npcBody:isProne() == true)
        or (npcBody.isCrawling and npcBody:isCrawling() == true)
        or false
end

function BiteInternal.CountActiveGrapplers(npcId)
    local bites = State and State.bites or nil
    local count = 0
    if not npcId or type(bites) ~= "table" then return 0 end
    local targetKey = tostring(npcId)
    for _, entry in pairs(bites) do
        if entry and tostring(entry.npcId or "") == targetKey
            and entry.phase ~= "release" and entry.phase ~= "finished"
        then
            count = count + 1
        end
    end
    return count
end

function BiteInternal.ResolveAttackSide(zombie, npcBody)
    if zombie and npcBody then
        if type(npcBody.testDotSide) == "function" then
            local side = string.lower(tostring(npcBody:testDotSide(zombie) or "front"))
            if side == "behind" or side == "back" then
                return "behind"
            elseif side == "left" then
                return "left"
            elseif side == "right" then
                return "right"
            end
            return "front"
        elseif type(zombie.isBehind) == "function" and zombie:isBehind(npcBody) == true then
            return "behind"
        end
    end
    return "front"
end

function BiteInternal.ResolveNPCStruggleBump(zombie, npcBody, dragDown, isLow)
    if dragDown == true then
        return "PNC_NPCEndDeath"
    end
    if isLow == true then
        return "PNC_NPCBiteReactLow"
    end
    local side = BiteInternal.ResolveAttackSide(zombie, npcBody)
    if side == "behind" then
        return "PNC_NPCBiteReactBehind"
    elseif side == "left" then
        return "PNC_NPCBiteReactLeft"
    elseif side == "right" then
        return "PNC_NPCBiteReactRight"
    end
    return "PNC_NPCBiteDefended"
end

function BiteInternal.ResolveNPCImpactBump(zombie, npcBody, dragDown, isLow)
    if dragDown == true then
        return "PNC_NPCEndDeath"
    end
    if isLow == true then
        return "PNC_NPCBiteReactLow"
    end
    local side = BiteInternal.ResolveAttackSide(zombie, npcBody)
    if side == "behind" then
        return "PNC_NPCBiteReactBehind"
    elseif side == "left" then
        return "PNC_NPCBiteReactLeft"
    elseif side == "right" then
        return "PNC_NPCBiteReactRight"
    end
    return "PNC_NPCBiteReactFront"
end

-- All PNC_Shove*.xml nodes under AnimSets/zombie/bumped/ key on
-- BumpType == "PNC_Shove" and select weapon variants via PNCPrimaryType.
function BiteInternal.ResolveNPCShoveBump()
    return "PNC_Shove"
end

local function applyBreakFreeReaction(zombie, npcBody, record)
    if not zombie or (zombie.isDead and zombie:isDead()) then
        return false
    end
    if BiteInternal.ReleaseZombieAttackVisual then
        BiteInternal.ReleaseZombieAttackVisual(zombie, true, false)
    end
    local unarmed = PNC.CombatUnarmed
    if unarmed and type(unarmed.ApplyZombieShove) == "function" then
        return unarmed.ApplyZombieShove(npcBody, zombie, {
            attackerRecord = record,
            kind = "grapple_break_free",
            knockdown = false,
            hitForce = 0.55,
            pushDistance = 0.16,
            pushDurationMs = 140,
            durationMs = 240,
        }) == true
    end
    local reaction = PNC.CombatZombieReaction
    if reaction and type(reaction.Start) == "function" then
        local started = reaction.Start(npcBody, zombie, {
            kind = "grapple_break_free",
            hitReaction = "BiteDefended",
            stagger = false,
            knockdown = false,
            hitForce = 0.55,
            pushDistance = 0.14,
            pushDurationMs = 120,
            durationMs = 260,
            settleMs = 520,
        })
        if started and PNC.Network and PNC.Network.BroadcastZombieReaction then
            PNC.Network.BroadcastZombieReaction(zombie, npcBody, {
                kind = "grapple_break_free",
                hitReaction = "BiteDefended",
                stagger = false,
                knockdown = false,
                hitForce = 0.55,
                settleMs = 520,
            })
        end
        return started == true
    end
    return false
end

function BiteInternal.BeginGrapple(entry, record, zombie, npcBody, now)
    if not entry or not zombie or not npcBody then return nil end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    local attackSide = BiteInternal.ResolveAttackSide(zombie, npcBody)
    entry.attackSide = attackSide

    if zombie.faceThisObject then zombie:faceThisObject(npcBody) end
    if attackSide ~= "behind" and npcBody.faceThisObject then
        npcBody:faceThisObject(zombie)
    end

    local grapplers = BiteInternal.CountActiveGrapplers(entry.npcId)
    local dragDown = isDragDownAllowed() and grapplers >= DRAG_DOWN_MIN_GRAPPLERS
    local isLow = isNPCLowPosture(npcBody, record)
    if dragDown then
        entry.dragDown = true
        entry.bumpType = "BiteLow"
        if npcBody.setOnFloor then npcBody:setOnFloor(true) end
    end

    local npcBump = BiteInternal.ResolveNPCStruggleBump(
        zombie, npcBody, dragDown, isLow
    )
    entry.npcStruggleBump = npcBump

    local applyDelay = tonumber(Const and Const.ZOMBIE_BITE_APPLY_DELAY_MS) or 450
    if record then
        record.runtime = record.runtime or {}
        local isNoAttack = tostring(record.attackType or "")
            == tostring(Const and Const.ATTACK_TYPE_NONE or "none")
        -- Only hard-hold movement during a real multi-zombie drag-down or a
        -- brief struggle window; never chain-freeze a fleeing/Don't-Attack NPC
        -- for 600ms on every zombie lunge.
        if dragDown then
            record.runtime.grappleHoldUntil = now + applyDelay + 150
        elseif not isNoAttack then
            record.runtime.grappleHoldUntil = now + math.min(applyDelay, 260)
        end
    end
    return npcBump
end

function BiteInternal.ResolveGrappleOutcome(
    entry, record, zombie, npcBody, applied, avoided, now
)
    local isLow = isNPCLowPosture(npcBody, record)
    local dragDown = entry and entry.dragDown == true or false
    if record and record.runtime and not dragDown then
        -- Always release the movement hold once the lunge resolves (avoided,
        -- pushed, or impacted) so the NPC can immediately kite or follow.
        record.runtime.grappleHoldUntil = nil
    end
    if avoided and entry and entry.pushed == true then
        local shoveBump = BiteInternal.ResolveNPCShoveBump(npcBody)
        entry.npcOutcomeBump = shoveBump
        if record and record.runtime then
            record.runtime.grappleHoldUntil = nil
        end
        if entry.pushReactionApplied ~= true then
            applyBreakFreeReaction(zombie, npcBody, record)
            entry.pushReactionApplied = true
            if (tonumber(entry.staminaSpent) or 0) <= 0
                and PNC.Stamina and type(PNC.Stamina.SpendAction) == "function"
            then
                PNC.Stamina.SpendAction(record, "defend_shove", {
                    nearbyCount = entry.nearbyCount or 1,
                    attackSide = entry.attackSide,
                    now = now,
                })
            end
        end
        return "defended", shoveBump
    end
    if applied then
        local hitBump = BiteInternal.ResolveNPCImpactBump(
            zombie, npcBody, dragDown, isLow
        )
        entry.npcOutcomeBump = hitBump
        return "impact", hitBump
    end
    if avoided then
        local defendBump = "PNC_NPCBiteDefended"
        entry.npcOutcomeBump = defendBump
        return "fail", defendBump
    end
    return "fail", nil
end

function BiteInternal.ReleaseGrappleHold(record, entry)
    if not record or not record.runtime or not entry then return end
    if BiteInternal.CountActiveGrapplers(entry.npcId) <= 0 then
        record.runtime.grappleHoldUntil = nil
    end
end

return ZombieAggro
