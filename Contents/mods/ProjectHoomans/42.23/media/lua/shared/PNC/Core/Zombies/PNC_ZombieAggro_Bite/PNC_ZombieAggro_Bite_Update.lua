local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local AggroInternal = ZombieAggro.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Settings = PNC.Sandbox
local State = ZombieAggro.State

local BITE_HARD_LIFETIME_MS = 3500
local RECOVERY_KEYS_SCRATCH = {}

local function updateRelease(zombieId, entry, record, zombie, now)
    local action
    BiteInternal.SignalBumpFinish(zombie)
    action = BiteInternal.ActionState(zombie)
    BiteInternal.SetBiteDiagnostic(record, entry, entry.releaseReason)
    if (action ~= "bumped"
            and (now - (tonumber(entry.releaseAt) or now)) >= 35)
        or now >= (tonumber(entry.releaseDeadline) or now)
    then
        BiteInternal.FinalizeRelease(
            zombieId, entry, now,
            action == "bumped" and "release_timeout"
                or entry.releaseReason
        )
    end
end

local function invalidTargetReason(record, npcBody)
    if not record or not npcBody or record.alive == false
        or record.presenceState ~= Const.PRESENCE_LIVE
        or (npcBody.isDead and npcBody:isDead())
    then
        return "target_invalid"
    end
    if not Settings.CanZombieTargetRecord(record) then
        return "target_protected"
    end
    return nil
end

local function biteDistance(zombie, npcBody)
    return Core.Distance(
        zombie:getX(), zombie:getY(), npcBody:getX(), npcBody:getY()
    )
end

local function shouldReleaseActiveBite(zombie, npcBody, record)
    local clear
    local reason = invalidTargetReason(record, npcBody)
    if reason then return reason end
    if biteDistance(zombie, npcBody)
        > (Const.ZOMBIE_BITE_DISTANCE * 1.35)
    then
        return "target_out_of_range"
    end
    clear, reason = ZombieAggro.HasBiteLane(zombie, npcBody, record)
    BiteInternal.RememberAttackLane(record, clear, reason)
    if not clear then
        return reason or "bite_lane_blocked"
    end
    return nil
end

function ZombieAggro.UpdateBiteState(zombie, now)
    local zombieId
    local entry
    local record
    local npcBody
    local releaseReason
    local actionState
    if not zombie then return false end
    zombieId = AggroInternal.ensureZombieID(zombie)
    entry = BiteInternal.GetBiteEntry(zombieId)
    if not entry then return false end
    now = tonumber(now) or Core.Now()
    if entry._lastPumpedAt == now then
        return true
    end
    entry._lastPumpedAt = now
    record = Registry.Get(entry.npcId)
    npcBody = entry.npcBody
    if zombie.isDead and zombie:isDead() then
        BiteInternal.BeginRelease(zombieId, npcBody, "attacker_dead", now)
        return true
    end
    if entry.phase == "release" then
        updateRelease(zombieId, entry, record, zombie, now)
        return true
    end
    if entry.isEatingDowned ~= true
        and now >= ((tonumber(entry.startedAt) or now) + BITE_HARD_LIFETIME_MS)
    then
        BiteInternal.BeginRelease(zombieId, npcBody, "hard_timeout", now)
        BiteInternal.FinalizeRelease(zombieId, entry, now, "hard_timeout")
        return true
    end
    actionState = string.lower(tostring(BiteInternal.ActionState(zombie) or ""))
    local reaction = PNC.CombatZombieReaction
    local interruptedByHit = actionState == "staggerback"
        or (reaction and type(reaction.IsDamageReactionStateName) == "function"
            and reaction.IsDamageReactionStateName(actionState, false) == true)
    if interruptedByHit then
        if ZombieAggro.LogPursuitDiagnostic then
            ZombieAggro.LogPursuitDiagnostic(
                zombie,
                entry.npcId,
                "bite",
                "bite_interrupted_by_hit",
                "action=" .. actionState
                    .. " phase=" .. tostring(entry.phase)
                    .. " damageApplied="
                    .. tostring(entry.appliedDamage == true),
                now
            )
        end
        BiteInternal.BeginRelease(
            zombieId, npcBody, "attacker_hit_" .. actionState, now
        )
        return true
    end
    if entry.isEatingDowned == true then
        if not record or record.alive == false
            or not record.health or record.health.state ~= "incapacitated"
            or not npcBody or (npcBody.isDead and npcBody:isDead())
            or biteDistance(zombie, npcBody) > (Const.ZOMBIE_BITE_DISTANCE * 1.65)
        then
            BiteInternal.BeginRelease(zombieId, npcBody, "eat_target_ended", now)
            return true
        end
        if zombie.faceThisObject then zombie:faceThisObject(npcBody) end
        record.runtime = record.runtime or {}
        record.runtime.grappleHoldUntil = now + 900
        if now - (tonumber(entry.lastBloodAt) or 0) >= 1800 then
            entry.lastBloodAt = now
            local sq = npcBody.getCurrentSquare and npcBody:getCurrentSquare() or nil
            local chunk = sq and sq.getChunk and sq:getChunk() or nil
            if chunk and chunk.addBloodSplat then
                local rx = tonumber(npcBody:getX()) or tonumber(record.x) or 0
                local ry = tonumber(npcBody:getY()) or tonumber(record.y) or 0
                local rz = tonumber(npcBody:getZ()) or tonumber(record.z) or 0
                local splatType = type(ZombRand) == "function" and ZombRand(8) or 1
                pcall(chunk.addBloodSplat, chunk, rx, ry, rz, splatType)
            end
        end
        if now - (tonumber(entry.lastSoundAt) or 0) >= 2400 then
            entry.lastSoundAt = now
            if BiteInternal.HasLocalClientPresentation
                and BiteInternal.HasLocalClientPresentation()
                and zombie.playSound
            then
                pcall(zombie.playSound, zombie, "ZombieBite")
            end
        end
        return true
    end
    releaseReason = shouldReleaseActiveBite(zombie, npcBody, record)
    if releaseReason then
        BiteInternal.BeginRelease(zombieId, npcBody, releaseReason, now)
        return true
    end
    if entry.appliedDamage ~= true
        and now >= (tonumber(entry.applyAt) or now)
    then
        BiteInternal.ApplyBiteDamage(entry, record, zombie, npcBody, now)
        -- A defended bite finalizes immediately so its stagger reaction is not
        -- overwritten by a trailing clear phase.
        if State.bites[zombieId] == nil or entry.phase == "finished" then
            return true
        end
    end
    if now >= (tonumber(entry.clearAt) or now) then
        BiteInternal.BeginRelease(zombieId, npcBody, "complete", now)
    end
    return true
end

-- Pump ALL active bites (windup, impact, AND release) independently of
-- ZombieAggro.ActiveSet so a zombie can never stay frozen in PNC_ZombieBiteStart
-- or PNC_Bite when an NPC retreats out of aggro range or ActiveSet yields.
function ZombieAggro.PumpBiteRecovery(now)
    local bites = State.bites
    local count = 0
    local i
    if type(bites) ~= "table" then return 0 end
    now = tonumber(now) or Core.Now()
    for zombieId in pairs(bites) do
        count = count + 1
        RECOVERY_KEYS_SCRATCH[count] = zombieId
    end
    for i = 1, count do
        local zombieId = RECOVERY_KEYS_SCRATCH[i]
        RECOVERY_KEYS_SCRATCH[i] = nil
        local entry = bites[zombieId]
        if entry then
            local zombie = entry.zombie
            if not zombie then
                BiteInternal.FinalizeRelease(
                    zombieId, entry, now, "attacker_missing"
                )
            elseif (zombie.isDead and zombie:isDead())
                or (zombie.getSquare and zombie:getSquare() == nil)
            then
                BiteInternal.BeginRelease(
                    zombieId, entry.npcBody, "attacker_lost", now
                )
                local releaseAt = tonumber(entry.releaseAt) or now
                BiteInternal.SignalBumpFinish(zombie)
                if (now - releaseAt) >= 35
                    or now >= (tonumber(entry.releaseDeadline) or now)
                then
                    BiteInternal.FinalizeRelease(
                        zombieId, entry, now, "attacker_lost"
                    )
                end
            else
                ZombieAggro.UpdateBiteState(zombie, now)
            end
        end
    end
    return count
end
