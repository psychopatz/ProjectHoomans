local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local Core = PNC.Core
local Const = PNC.Const
local Health = PNC.Health
local Settings = PNC.Sandbox
local CombatDefense = PNC.CombatDefense

-- All zombie-vs-NPC attacks (bite, scratch, laceration) use authentic vanilla
-- zombie attack clips under AnimSets/zombie/bumped/, never human melee clips.
function BiteInternal.ResolveVisualBumpType(woundType, biteBumpType, dragDown)
    if dragDown == true then
        return "PNC_ZombieEndDeath"
    end
    if biteBumpType == "BiteLow" or biteBumpType == "PNC_BiteLow" then
        return "PNC_BiteLow"
    end
    return "PNC_Bite"
end

local function prepareImpact(entry, record, zombie, npcBody, now)
    entry.phase = "impact"
    entry.appliedDamage = true
    entry.impactAt = now
    if npcBody.setHitFromBehind and zombie.isBehind then
        npcBody:setHitFromBehind(zombie:isBehind(npcBody))
    end
    if npcBody.setPlayerAttackPosition and npcBody.testDotSide then
        npcBody:setPlayerAttackPosition(npcBody:testDotSide(zombie))
    end
    if PNC.BehaviorCommon and PNC.BehaviorCommon.SetCombatTarget then
        PNC.BehaviorCommon.SetCombatTarget(record, {
            kind = "zombie",
            zombieId = entry.zombieId,
            x = zombie:getX(), y = zombie:getY(), z = zombie:getZ(),
            distSq = Core.DistanceSq(
                zombie:getX(), zombie:getY(), npcBody:getX(), npcBody:getY()
            ),
        }, "zombie_bite")
    end
    record.runtime.targetKind = "zombie"
    record.runtime.combatBlockReason = "under_zombie_bite"
end

local function resolveFallback(entry, record, zombie, npcBody)
    local applied = Health.ApplyDamage(record, npcBody, {
        amount = Const.ZOMBIE_ATTACK_DAMAGE,
        type = "zombie_bite",
        attackerKind = "zombie",
        attackerZombieId = entry.zombieId,
        x = zombie:getX(), y = zombie:getY(), z = zombie:getZ(),
    })
    return applied, {
        outcome = applied and "wounded" or "blocked",
        woundType = "bite",
    }
end

local function resolveWound(entry, record, zombie, npcBody, defense)
    local wounds = PNC.NPCWounds
    if wounds and wounds.ApplyResolvedZombieAttack and defense then
        return wounds.ApplyResolvedZombieAttack(
            record, npcBody, zombie, entry.zombieId, defense
        )
    end
    if wounds and wounds.ResolveZombieAttack then
        if Settings and Settings.NPCZombieDamageModelEnabled
            and Settings.NPCZombieDamageModelEnabled()
        then
            return false, {
                outcome = "damage_resolver_unavailable",
                partId = nil,
            }
        end
        return wounds.ResolveZombieAttack(
            record, npcBody, zombie, entry.zombieId
        )
    end
    return resolveFallback(entry, record, zombie, npcBody)
end

local function resolveAttack(entry, record, zombie, npcBody, now)
    local avoided
    local defense
    if CombatDefense and CombatDefense.ResolveZombieAttack then
        avoided, defense = CombatDefense.ResolveZombieAttack(
            record, npcBody, zombie, now, { attackSide = entry.attackSide }
        )
    end
    if avoided then
        return false, defense, defense, true
    end
    local applied, result = resolveWound(
        entry, record, zombie, npcBody, defense
    )
    return applied, result, defense, false
end

local function copyDefenseOutcome(entry, result, defense)
    entry.outcome = result and result.outcome or "blocked"
    entry.partId = result and result.partId or nil
    entry.woundType = result and result.woundType or nil
    entry.protection = result and result.protection or 0
    entry.woundChance = result and result.chance or 0
    entry.damageModel = defense and defense.damageModel == true or false
    entry.staminaRatio = defense and defense.staminaRatio or nil
    entry.safeStaminaRatio = defense and defense.safeStaminaRatio or nil
    entry.fatigueExposure = defense and defense.fatigueExposure or nil
    entry.crowdChance = defense and defense.crowdChance or nil
    entry.skillMitigation = defense and defense.skillMitigation or nil
    entry.damageChance = result and result.damageChance
        or defense and defense.damageChance or nil
    entry.damageRoll = result and result.damageRoll
        or defense and defense.damageRoll or nil
    entry.clothingBlockChance = result and result.blockChance or nil
    entry.clothingRoll = result and result.clothingRoll or nil
    entry.durabilityLoss = result and result.durabilityLoss or 0
    entry.defenseRadius = defense and defense.radius or nil
    entry.nearbyCount = defense and defense.nearbyCount or nil
    entry.fitness = defense and defense.fitness or nil
    entry.avoidChance = defense and defense.avoidChance or nil
    entry.avoidRoll = defense and defense.roll or nil
    entry.pushed = defense and defense.pushed == true or false
    entry.staminaSpent = defense and tonumber(defense.staminaSpent) or 0
    -- CombatDefense.ResolveNearMiss already applied ZombieReaction.Start and
    -- BroadcastZombieReaction when defense.pushed == true. Mark it so grapple
    -- resolution does not apply a duplicate second shove on the same tick.
    entry.pushReactionApplied = entry.pushed == true
end

local function resolveImpactSoundName(entry, result, applied, avoided)
    if applied then
        return result and result.woundType == "bite"
            and "ZombieBite" or "ZombieScratch"
    end
    if avoided and entry and entry.pushed then
        return "ZombieThumpGeneric"
    end
    return nil
end

function BiteInternal.ApplyBiteDamage(entry, record, zombie, npcBody, now)
    local applied
    local result
    local defense
    local avoided
    local outcomePhase
    local npcOutcomeBump
    local visualBump
    local soundName
    if not record or record.alive == false
        or record.health and record.health.state == "dead"
        or record.presenceState ~= Const.PRESENCE_LIVE
        or not npcBody
        or npcBody.isDead and npcBody:isDead()
    then
        entry.outcome = "target_invalid"
        entry.appliedDamage = true
        BiteInternal.SetBiteDiagnostic(record, entry, "target_invalid")
        return false
    end
    prepareImpact(entry, record, zombie, npcBody, now)
    applied, result, defense, avoided = resolveAttack(
        entry, record, zombie, npcBody, now
    )
    copyDefenseOutcome(entry, result, defense)
    soundName = resolveImpactSoundName(entry, result, applied, avoided)
    if BiteInternal.ResolveGrappleOutcome then
        outcomePhase, npcOutcomeBump = BiteInternal.ResolveGrappleOutcome(
            entry, record, zombie, npcBody, applied, avoided, now
        )
    end
    if applied then
        visualBump = BiteInternal.ResolveVisualBumpType(
            entry.woundType or "bite",
            entry.bumpType,
            entry.dragDown == true
        )
        entry.visualBumpType = visualBump
        entry.clearAt = math.max(
            tonumber(entry.clearAt) or 0,
            now + (entry.dragDown == true and 2200 or 1000)
        )
        local played = BiteInternal.DispatchBitePhase(
            zombie,
            npcBody,
            record,
            "impact",
            visualBump,
            entry.woundType or "bite",
            npcOutcomeBump,
            entry.attackSide,
            now,
            soundName
        )
        entry.visualAnimation = played and "played" or "deferred"
    elseif outcomePhase == "defended" then
        entry.visualBumpType = ""
        entry.clearAt = now
        entry.broadcastClear = true
        BiteInternal.DispatchBitePhase(
            zombie,
            npcBody,
            record,
            "defended",
            entry.bumpType,
            nil,
            npcOutcomeBump,
            entry.attackSide,
            now,
            soundName
        )
        entry.visualAnimation = "defended"
        -- Atomic handoff: finalize the bite entry now without dispatching a
        -- trailing "clear" phase that would race with the active staggerback.
        if BiteInternal.FinalizeRelease then
            BiteInternal.FinalizeRelease(entry.zombieId, entry, now, "defended")
        end
    else
        visualBump = "PNC_ZombieBiteFail"
        entry.visualBumpType = visualBump
        entry.clearAt = math.max(tonumber(entry.clearAt) or 0, now + 760)
        local played = BiteInternal.DispatchBitePhase(
            zombie,
            npcBody,
            record,
            "fail",
            visualBump,
            nil,
            npcOutcomeBump,
            entry.attackSide,
            now,
            soundName
        )
        entry.visualAnimation = played and "fail_played" or "fail_deferred"
    end
    if BiteInternal.HasRemoteClientReplication
        and BiteInternal.HasRemoteClientReplication()
    then
        record.runtime.forceSyncEvent = "zombie_bite"
    end
    BiteInternal.SetBiteDiagnostic(record, entry, "impact")
    Core.LogRecordDebug(
        record,
        "Zombie " .. tostring(entry.zombieId)
            .. " resolved lunge on NPC " .. tostring(record.id)
            .. " outcome=" .. tostring(entry.outcome)
            .. " part=" .. tostring(entry.partId or "none")
    )
end
