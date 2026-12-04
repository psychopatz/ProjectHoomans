local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local AggroInternal = ZombieAggro.Internal
local Core = PNC.Core
local Const = PNC.Const
local State = ZombieAggro.State

local function validateTarget(zombie, npcBody, record)
    local laneClear
    local laneReason
    if not zombie or not npcBody or not record then
        return false, "missing_target"
    end
    if zombie.isDead and zombie:isDead() then
        return false, "zombie_dead"
    end
    if record.alive == false
        or record.health and record.health.state == "dead"
    then
        return false, "npc_dead"
    end
    if record.presenceState ~= Const.PRESENCE_LIVE then
        return false, "npc_not_live"
    end
    if npcBody.isDead and npcBody:isDead() then
        return false, "npc_body_dead"
    end
    if BiteInternal.ShouldPreventZombieAttack(record) then
        return false, "npc_attack_protected"
    end
    laneClear, laneReason = ZombieAggro.HasBiteLane(
        zombie, npcBody, record
    )
    BiteInternal.RememberAttackLane(record, laneClear, laneReason)
    if laneClear ~= true then
        return false, laneReason or "bite_lane_blocked"
    end
    return true
end

local function isZombieInDamageReaction(action)
    local reaction = PNC.CombatZombieReaction
    if reaction and type(reaction.IsDamageReactionStateName) == "function" then
        return reaction.IsDamageReactionStateName(action, false) == true
    end
    local lower = string.lower(tostring(action or ""))
    return lower == "staggerback"
        or lower == "hitreaction"
        or lower == "hitwhilestaggered"
        or lower == "falldown"
        or lower == "onground"
        or lower:find("knockeddown", 1, true) ~= nil
end

local function canOwnBite(zombie, now)
    local action = string.lower(tostring(BiteInternal.ActionState(zombie) or ""))
    local bumpType = zombie.getBumpType and tostring(zombie:getBumpType() or "") or ""
    if action == "bumped"
        or isZombieInDamageReaction(action)
        or (BiteInternal.IsZombieBiteBumpType
            and BiteInternal.IsZombieBiteBumpType(bumpType))
    then
        return false
    end
    if ZombieAggro.Activate then
        ZombieAggro.Activate(zombie, now, "bite")
    end
    return not AggroInternal.canZombieAttack
        or AggroInternal.canZombieAttack(zombie, now)
end

local function chooseBumpType(npcBody, record)
    if (record.health and record.health.state == "incapacitated")
        or (npcBody.isOnFloor and npcBody:isOnFloor())
        or (npcBody.isProne and npcBody:isProne())
        or (npcBody.isCrawling and npcBody:isCrawling())
    then
        return "BiteLow"
    end
    return "Bite"
end

local function configureAttack(zombie, npcBody)
    local previousNoTeeth = zombie.isNoTeeth
        and zombie:isNoTeeth() or false
    if npcBody.setZombiesDontAttack then
        -- BumpedChr is the PNC attack lane. Keep the carrier shell outside
        -- vanilla zombie target acquisition while the scripted bite runs.
        npcBody:setZombiesDontAttack(true)
    end
    if zombie.setBumpedChr then zombie:setBumpedChr(npcBody) end
    if zombie.setNoTeeth then
        -- PNC owns the damage roll; suppress native AttackState damage.
        zombie:setNoTeeth(true)
    end
    return previousNoTeeth
end

local function createEntry(
    zombieId, zombie, npcBody, record, bumpType, previousNoTeeth, now
)
    local applyDelay = tonumber(Const.ZOMBIE_BITE_APPLY_DELAY_MS) or 450
    local visualHold = tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650
    return {
        zombieId = zombieId,
        npcId = record.id,
        zombie = zombie,
        npcBody = npcBody,
        bumpType = bumpType,
        phase = "windup",
        startedAt = now,
        applyAt = now + applyDelay,
        clearAt = now + applyDelay + visualHold,
        appliedDamage = false,
        broadcastClear = false,
        previousNoTeeth = previousNoTeeth,
    }
end

local function announceBiteStart(entry, record, now)
    local startBump = (entry.bumpType == "BiteLow" or entry.dragDown == true)
        and "PNC_ZombieBiteLowStart"
        or "PNC_ZombieBiteStart"
    entry.visualBumpType = startBump
    local dispatched = BiteInternal.DispatchBitePhase(
        entry.zombie,
        entry.npcBody,
        record,
        "start",
        startBump,
        nil,
        entry.npcStruggleBump,
        entry.attackSide,
        now
    )
    entry.visualAnimation = dispatched and "start_played" or "start_deferred"
    Core.LogRecordDebug(
        record,
        "Zombie " .. tostring(entry.zombieId)
            .. " started bite on NPC " .. tostring(record.id)
    )
end

function ZombieAggro.TryStartBite(zombie, npcBody, record)
    local zombieId
    local now
    local bumpType
    local entry
    local valid
    local validationReason
    valid, validationReason = validateTarget(zombie, npcBody, record)
    if not valid then
        if ZombieAggro.LogPursuitDiagnostic then
            ZombieAggro.LogPursuitDiagnostic(
                zombie,
                record and record.id or nil,
                "bite",
                "validation_rejected",
                "reason=" .. tostring(validationReason),
                Core.Now()
            )
        end
        return false
    end
    zombieId = AggroInternal.ensureZombieID(zombie)
    if not zombieId then
        if ZombieAggro.LogPursuitDiagnostic then
            ZombieAggro.LogPursuitDiagnostic(
                zombie, record.id, "bite", "missing_zombie_id", "",
                Core.Now()
            )
        end
        return false
    end
    if BiteInternal.GetBiteEntry(zombieId) then
        if ZombieAggro.LogPursuitDiagnostic then
            ZombieAggro.LogPursuitDiagnostic(
                zombie, record.id, "bite", "bite_already_active",
                "zombieId=" .. tostring(zombieId), Core.Now()
            )
        end
        return true
    end
    now = Core.Now()
    if not canOwnBite(zombie, now) then
        if ZombieAggro.LogPursuitDiagnostic then
            ZombieAggro.LogPursuitDiagnostic(
                zombie, record.id, "bite", "action_or_cooldown_rejected",
                "zombieId=" .. tostring(zombieId)
                    .. " action=" .. tostring(
                        BiteInternal.ActionState(zombie)
                    )
                    .. " bumpType=" .. tostring(
                        zombie.getBumpType
                            and zombie:getBumpType() or ""
                    ),
                now
            )
        end
        return false
    end
    bumpType = chooseBumpType(npcBody, record)
    entry = createEntry(
        zombieId, zombie, npcBody, record, bumpType,
        configureAttack(zombie, npcBody), now
    )
    State.bites[zombieId] = entry
    if BiteInternal.BeginGrapple then
        BiteInternal.BeginGrapple(entry, record, zombie, npcBody, now)
    end
    announceBiteStart(entry, record, now)
    BiteInternal.SetBiteDiagnostic(record, entry, "started")
    return true
end
