local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local AggroInternal = ZombieAggro.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local State = ZombieAggro.State

function BiteInternal.FinalizeRelease(zombieId, entry, now, reason)
    local zombie = entry and entry.zombie or nil
    local npcBody = entry and entry.npcBody or nil
    local record = entry and Registry.Get(entry.npcId) or nil
    if npcBody and npcBody.setZombiesDontAttack then
        -- Releasing the abstract bite must not reopen the native attack
        -- route. Managed NPCs are IsoZombie shells for their whole live
        -- lifetime; the next PNC aggro tick may start another abstract bite.
        npcBody:setZombiesDontAttack(true)
    end
    if BiteInternal.ReleaseZombieAttackVisual then
        -- Never force-reset to ZombieIdleState on "defended" because
        -- CombatZombieReaction.Start already transitioned the zombie into
        -- StaggerBackState. For every other release reason, recover any zombie
        -- still stuck in bumped so no zombie can freeze mid-bite pose.
        local shouldForceRecover = reason ~= "defended"
        BiteInternal.ReleaseZombieAttackVisual(
            zombie,
            true,
            shouldForceRecover
        )
    else
        BiteInternal.SignalBumpFinish(zombie)
        if zombie and zombie.setBumpType then zombie:setBumpType("") end
        if zombie and zombie.setBumpedChr then zombie:setBumpedChr(nil) end
        if zombie and zombie.setVariable then
            zombie:setVariable("PNCZombieBitingNPC", false)
        end
    end
    if zombie and zombie.setNoTeeth then
        zombie:setNoTeeth(entry and entry.previousNoTeeth == true or false)
    end
    if entry then
        entry.phase = "finished"
        entry.finishedAt = now
        entry.releaseReason = reason or entry.releaseReason
        BiteInternal.SetBiteDiagnostic(record, entry, entry.releaseReason)
    end
    State.bites[zombieId] = nil
    if record and record.runtime and ZombieAggro.CountActiveEaters then
        record.runtime.activeEaterCount = ZombieAggro.CountActiveEaters(record.id)
    end
    if BiteInternal.ReleaseGrappleHold then
        BiteInternal.ReleaseGrappleHold(record, entry)
    end
end

function BiteInternal.BeginRelease(zombieId, npcBody, reason, now)
    local entry
    local record
    if not zombieId or not State.bites then return false end
    entry = State.bites[zombieId]
    if not entry then return false end
    if entry.phase == "release" then return true end
    now = tonumber(now) or Core.Now()
    entry.phase = "release"
    entry.releaseAt = now
    entry.releaseDeadline = now
        + (tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650)
    entry.releaseReason = reason or "complete"
    entry.npcBody = entry.npcBody or npcBody
    record = Registry.Get(entry.npcId)
    if entry.broadcastClear ~= true then
        entry.broadcastClear = true
        if BiteInternal.DispatchBitePhase then
            BiteInternal.DispatchBitePhase(
                entry.zombie,
                entry.npcBody,
                record,
                "clear",
                entry.bumpType,
                nil,
                nil,
                entry.attackSide,
                now
            )
        else
            BiteInternal.SignalBumpFinish(entry.zombie)
        end
    else
        BiteInternal.SignalBumpFinish(entry.zombie)
    end
    if BiteInternal.ReleaseGrappleHold then
        BiteInternal.ReleaseGrappleHold(record, entry)
    end
    BiteInternal.SetBiteDiagnostic(record, entry, entry.releaseReason)
    return true
end

-- A player handoff may interrupt only the pre-impact windup. Once damage has
-- been resolved, the bite is an atomic combat event and UpdateBiteState keeps
-- its bounded release path intact.
function BiteInternal.CancelBeforeImpact(zombieId, reason, now)
    local entry
    if not zombieId or not State.bites then return false end
    entry = State.bites[zombieId]
    if not entry
        or entry.phase ~= "windup"
        or entry.appliedDamage == true
    then
        return false
    end
    now = tonumber(now) or Core.Now()
    BiteInternal.BeginRelease(
        zombieId,
        entry.npcBody,
        reason or "native_player_handoff",
        now
    )
    BiteInternal.FinalizeRelease(
        zombieId,
        entry,
        now,
        reason or "native_player_handoff"
    )
    return true
end

function ZombieAggro.ClearBiteEntryForZombie(zombie, reason)
    local zombieId = AggroInternal.ensureZombieID(zombie)
    return BiteInternal.BeginRelease(
        zombieId, nil, reason or "cleared", Core.Now()
    )
end

-- Seamlessly transfer zombies actively eating a downed NPC onto the newly
-- spawned vanilla IsoDeadBody so native ZombieEatBodyState continues the feast
-- in both SP and MP without snapping zombies idle.
function ZombieAggro.HandoffEatersToCorpse(record, corpse)
    if not record or not record.id or not corpse or type(State.bites) ~= "table" then
        return 0
    end
    local targetKey = tostring(record.id)
    local now = Core.Now()
    local handed = 0
    local toHand = {}
    for zombieId, entry in pairs(State.bites) do
        if entry and tostring(entry.npcId or "") == targetKey
            and entry.isEatingDowned == true
            and entry.phase ~= "release"
            and entry.phase ~= "finished"
        then
            toHand[#toHand + 1] = { id = zombieId, entry = entry }
        end
    end
    for i = 1, #toHand do
        local item = toHand[i]
        local z = item.entry and item.entry.zombie or nil
        BiteInternal.FinalizeRelease(item.id, item.entry, now, "corpse_handoff")
        if z and (not z.isDead or not z:isDead()) and type(z.setEatBodyTarget) == "function" then
            local ok = pcall(z.setEatBodyTarget, z, corpse, false)
            if ok then
                handed = handed + 1
            end
        end
    end
    return handed
end

function ZombieAggro.ClearBiteEntriesForNPCBody(npcBody, reason)
    local zombieId
    local entry
    if not npcBody or not State.bites then return end
    for zombieId, entry in pairs(State.bites) do
        if entry and entry.npcBody == npcBody then
            BiteInternal.BeginRelease(
                zombieId, npcBody, reason or "npc_body_cleared", Core.Now()
            )
        end
    end
end
