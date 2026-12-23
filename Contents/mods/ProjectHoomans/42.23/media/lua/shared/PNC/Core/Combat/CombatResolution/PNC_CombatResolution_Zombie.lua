local Resolution = PNC.CombatResolution

function Resolution.ApplyZombieDamage(attackerRecord, attackerZombie, target, hit)
    local perception = PNC.Perception
    local reaction = PNC.CombatZombieReaction
    local victim = target and target.worldObject or nil
    local fakeZombie
    local scaledDamage
    local applied = false
    local health
    local reactionOptions
    local threatID
    local threatTarget
    local protectedRecord
    local actorKey
    local targetKey
    local socialNow
    if not victim and target and target.zombieId and perception and perception.FindZombieByID then
        victim = perception.FindZombieByID(target.zombieId)
    end
    if not victim or victim:isDead() then return false, "invalid_zombie_target" end
    threatID = target and target.zombieId
        or (victim.getOnlineID and victim:getOnlineID())
        or (victim.getPersistentOutfitID
            and victim:getPersistentOutfitID())
    actorKey = attackerRecord
        and PNC.EntityRef
        and PNC.EntityRef.ForNPC(attackerRecord.id) or nil
    threatTarget = victim.getTarget and victim:getTarget() or nil
    protectedRecord = threatTarget
        and PNC.Registry
        and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(threatTarget) or nil
    targetKey = protectedRecord
        and PNC.EntityRef.ForNPC(protectedRecord.id) or nil
    socialNow = PNC.SocialEventHooks
        and PNC.SocialEventHooks.WorldAgeHours
        and PNC.SocialEventHooks.WorldAgeHours() or nil
    local vx = victim:getX()
    local vy = victim:getY()
    local vz = victim:getZ()
    if actorKey
        and socialNow
        and PNC.SocialEncounterTracker
        and PNC.SocialEncounterTracker.RecordActivity
    then
        PNC.SocialEncounterTracker.RecordActivity({
            actorKey = actorKey,
            targetKey = targetKey,
            threatID = threatID,
            threatWasTargeting = targetKey ~= nil,
            occurredAt = socialNow,
            actorX = attackerRecord.x,
            actorY = attackerRecord.y,
            actorZ = attackerRecord.z,
            targetX = protectedRecord and protectedRecord.x or nil,
            targetY = protectedRecord and protectedRecord.y or nil,
            targetZ = protectedRecord and protectedRecord.z or nil,
            x = vx,
            y = vy,
            z = vz,
        })
    end
    fakeZombie = getCell and getCell():getFakeZombieForHit() or nil
    scaledDamage = hit.attackType == "ranged"
        and math.max(0.12, hit.amount * 0.06)
        or math.max(0.18, hit.amount * 0.08)
    if reaction and reaction.ResolveReactionProfile then
        reactionOptions = reaction.ResolveReactionProfile(
            attackerRecord,
            attackerZombie or fakeZombie,
            victim,
            hit
        )
    else
        reactionOptions = {
            kind = hit.attackType == "ranged" and "ranged" or "melee",
            hitReaction = hit.attackType == "ranged" and "ShotBelly"
                or (hit.attackKind == "ground" and "Floor" or "HeadLeft"),
            hitForce = hit.attackType == "ranged" and 0.78 or 0.92,
            pushDistance = 0,
            pushDurationMs = 0,
            durationMs = hit.attackType == "ranged" and 140 or 220,
            stepDistance = hit.attackType == "ranged" and 0.02 or 0.06,
            stagger = false,
            settleMs = hit.attackType == "ranged" and 420 or 650,
            partId = hit.partId,
            woundType = hit.woundType,
        }
    end
    if reaction and reaction.ApplyWeaponHit then
        applied = reaction.ApplyWeaponHit(
            attackerZombie or fakeZombie,
            victim,
            hit.weaponItem,
            scaledDamage,
            reactionOptions
        )
    elseif hit.weaponItem and victim.Hit then
        applied = pcall(function()
            victim:Hit(hit.weaponItem, fakeZombie or attackerZombie, scaledDamage, false, 1, false)
        end)
    end
    if not applied then
        health = tonumber(victim:getHealth()) or 1
        victim:setHealth(health - scaledDamage)
        if victim:getHealth() <= 0 then
            if victim.Kill then
                victim:Kill(attackerZombie or fakeZombie)
            elseif victim.setHealth then
                victim:setHealth(0)
            end
        end
    end
    if not (reaction and reaction.ApplyWeaponHit) and reaction and reaction.Start then
        reaction.Start(attackerZombie or fakeZombie, victim, reactionOptions)
    end
    if PNC.ZombieAggro and PNC.ZombieAggro.OnZombieProvoked and (attackerZombie or fakeZombie) then
        PNC.ZombieAggro.OnZombieProvoked(victim, attackerZombie or fakeZombie)
    end
    if PNC.Network and PNC.Network.BroadcastZombieReaction then
        PNC.Network.BroadcastZombieReaction(victim, attackerZombie, reactionOptions)
    end
    local killed = ((victim.isDead and victim:isDead())
        or (victim.getHealth and (tonumber(victim:getHealth()) or 1) <= 0))
    if killed then
        local victimData = victim.getModData and victim:getModData() or nil
        local reanimFrom = type(victimData) == "table" and victimData.PNC_ReanimatedFrom or nil
        if reanimFrom and tostring(reanimFrom) ~= "" then
            -- Preserve turned-ally provenance on the re-killed zombie (which
            -- Build 42 copies into the spawned IsoDeadBody ModData) so Preview
            -- Hub and late-arriving witnesses recognize fallen reanimated allies.
            victimData.PNC_ReanimatedPutDown = true
            victimData.PNC_ReanimatedPutDownAt = Core and Core.Now and Core.Now() or 0
            if attackerRecord and attackerRecord.id then
                victimData.PNC_ReanimatedPutDownBy = tostring(attackerRecord.id)
            end
            -- Keep the re-killed former NPC's container explored so Build 42's
            -- ItemPickerJava never injects vanilla zombie loot on second death.
            if PNC.BodyLifecycle and PNC.BodyLifecycle.Internal
                and type(PNC.BodyLifecycle.Internal.markCorpseContainersExplored) == "function"
            then
                PNC.BodyLifecycle.Internal.markCorpseContainersExplored(victim)
            elseif victim.getInventory then
                local inv = victim:getInventory()
                if inv and inv.setExplored then inv:setExplored(true) end
            end
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if attackerRecord and beats and type(beats.OnTurnedAllyPutDown) == "function" then
                beats.OnTurnedAllyPutDown(attackerRecord, {
                    id = tostring(reanimFrom),
                    name = tostring(victimData.PNC_ReanimatedName or "them"),
                    factionID = victimData.PNC_ReanimatedFactionId,
                    x = vx,
                    y = vy,
                    z = vz,
                }, PNC.Core and PNC.Core.Now and PNC.Core.Now() or nil)
            end
        end
    end
    if actorKey
        and socialNow
        and threatID ~= nil
        and killed
        and PNC.SocialEventHooks
        and PNC.SocialEventHooks.OnThreatNeutralized
    then
        PNC.SocialEventHooks.OnThreatNeutralized({
            actorKey = actorKey,
            targetKey = targetKey,
            threatID = threatID,
            threatWasTargeting = targetKey ~= nil,
            occurredAt = socialNow,
            x = vx,
            y = vy,
            z = vz,
        })
    end
    local engineEvents = PNC.ConvoEngine and PNC.ConvoEngine.EngineEvents or nil
    if actorKey and killed and engineEvents
        and type(engineEvents.Publish) == "function"
    then
        engineEvents.Publish("engine:zombie_killed", {
            actorKey = actorKey,
            actorKind = "npc",
            npcID = attackerRecord and tostring(attackerRecord.id) or nil,
            zombieKey = threatID and tostring(threatID) or nil,
            occurredAt = socialNow,
            x = vx,
            y = vy,
            z = vz,
            source = "npc_combat_resolution",
        })
    end
    local reactionService = PNC.SemanticCombatReactionService
        or PNC.ConvoEngine and PNC.ConvoEngine.CombatReactionService or nil
    if attackerRecord and killed and reactionService
        and type(reactionService.OnNPCKill) == "function"
    then
        reactionService.OnNPCKill(attackerRecord, victim, {
            x = vx,
            y = vy,
            z = vz,
            attackType = hit.attackType,
            attackKind = hit.attackKind,
            tagTeamStomp = hit.tagTeamStomp == true,
            weaponItem = hit.weaponItem,
            weaponFullType = hit.weaponFullType,
            partId = hit.partId,
            woundType = hit.woundType,
            source = "npc_combat_resolution",
        })
    end
    return true, applied and "hit_zombie" or "hit_zombie_fallback", hit
end

return Resolution
