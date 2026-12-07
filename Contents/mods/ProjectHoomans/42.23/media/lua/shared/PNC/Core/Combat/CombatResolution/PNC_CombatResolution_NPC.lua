local Resolution = PNC.CombatResolution
local Core = PNC.Core

local function sameID(left, right)
    return left ~= nil
        and right ~= nil
        and tostring(left) == tostring(right)
end

local function bodyState(body)
    local ok
    local dead
    if not body then
        return "missing"
    end
    if not body.isDead then
        return "unknown"
    end
    ok, dead = pcall(body.isDead, body)
    if not ok then
        return "unknown"
    end
    return dead == true and "dead" or "live"
end

local function attachTargetState(detail, targetRecord, targetBody)
    if type(detail) ~= "table" then
        detail = {
            outcome = tostring(detail or "damage_rejected"),
        }
    end
    if detail.targetBodyState == nil then
        detail.targetBodyState = bodyState(targetBody)
    end
    if detail.healthState == nil then
        detail.healthState = targetRecord and targetRecord.health
            and tostring(targetRecord.health.state or "") or ""
    end
    if detail.healthCurrent == nil then
        detail.healthCurrent = targetRecord and targetRecord.health
            and tonumber(targetRecord.health.current) or nil
    end
    if detail.healthMax == nil then
        detail.healthMax = targetRecord and targetRecord.health
            and tonumber(targetRecord.health.max) or nil
    end
    if detail.targetAlive == nil then
        detail.targetAlive = targetRecord
            and targetRecord.alive ~= false or false
    end
    return detail
end

local function resolveOwnerDefense(attackerRecord, targetRecord, hit)
    local perception = PNC.Perception
    local radius
    local alert
    local companionOwned = attackerRecord
        and attackerRecord.recruited == true
        and (
            attackerRecord.ownerOnlineID ~= nil
            or tostring(attackerRecord.ownerUsername or "") ~= ""
            or attackerRecord.orderSpec
                and tostring(attackerRecord.orderSpec.kind or "") == "follow"
        )
    if not hit
        or hit.groupAlert ~= true
        or hit.ownerDefense ~= true
    then
        return false, "not_owner_defense_alert"
    end
    local factions = PNC.Factions
    if factions and type(factions.GetFactionID) == "function" then
        local attackerFactionID = factions.GetFactionID(attackerRecord)
        local targetFactionID = factions.GetFactionID(targetRecord)
        if attackerFactionID ~= nil
            and targetFactionID ~= nil
            and tostring(attackerFactionID) == tostring(targetFactionID)
        then
            return false, "same_faction"
        end
    end
    -- Owner-defense evidence is captured when the companion commits the
    -- attack because the impact lands on a delayed animation frame.  The
    -- short-lived perception alert may legitimately expire before that frame;
    -- do not invalidate an already-authorized companion strike solely because
    -- the live alert aged out.  This path is intentionally companion-only.
    if companionOwned
        and hit.alertOnly ~= true
        and hit.alertSequence ~= nil
        and targetRecord
        and targetRecord.id ~= nil
    then
        return true, "committed_owner_defense"
    end
    if not attackerRecord
        or not perception
        or type(perception.FindNPCGroupAlert) ~= "function"
    then
        return false, "alert_service_unavailable"
    end
    radius = tonumber(hit.alertRadius)
        or PNC.Const and tonumber(PNC.Const.NPC_GROUP_ALERT_RADIUS)
        or 8
    alert = perception.FindNPCGroupAlert(attackerRecord, radius, true)
    if not alert then
        return false, "alert_missing_or_expired"
    end
    if alert.groupAlert ~= true or alert.ownerDefense ~= true then
        return false, "alert_not_owner_defense"
    end
    if alert.alertOnly == true then
        return false, "alert_not_actionable"
    end
    if not sameID(alert.id, targetRecord and targetRecord.id) then
        return false, "alert_target_mismatch"
    end
    if hit.alertSequence == nil
        or alert.alertSequence == nil
        or tostring(hit.alertSequence) ~= tostring(alert.alertSequence)
    then
        return false, "alert_sequence_mismatch"
    end
    return true, "owner_defense_alert"
end

function Resolution.ApplyNPCDamage(targetRecord, targetBody, hit)
    local wounds = PNC.NPCWounds
    local network = PNC.Network
    local relationships = PNC.Relationships
    local attackerRecord
    local applied
    local result
    local relationOk
    local enemy
    local ownerDefenseAllowed
    local ownerDefenseReason
    local targetWasAlive
    if not targetRecord or not wounds or not wounds.ApplyCombatDamage then
        return false, "invalid_npc_target", attachTargetState({
            outcome = "invalid_npc_target",
            reason = not targetRecord
                and "missing_target_record"
                or "wound_service_unavailable",
        }, targetRecord, targetBody)
    end
    targetWasAlive = targetRecord.alive ~= false
    if hit and hit.attackerKind == "npc" and hit.attackerID
        and PNC.Registry and PNC.Registry.Get
        and relationships and relationships.AreNPCsEnemies
    then
        attackerRecord = PNC.Registry.Get(hit.attackerID)
        if attackerRecord then
            relationOk, enemy = pcall(
                relationships.AreNPCsEnemies,
                attackerRecord,
                targetRecord
            )
            if not relationOk or enemy ~= true then
                ownerDefenseAllowed, ownerDefenseReason =
                    resolveOwnerDefense(attackerRecord, targetRecord, hit)
            end
            if (not relationOk or enemy ~= true)
                and hit.immediateSelfDefense ~= true
                and ownerDefenseAllowed ~= true
            then
                return false, "npc_target_not_allowed", attachTargetState({
                    outcome = "authorization_rejected",
                    reason = "npc_target_not_allowed",
                    relationOk = relationOk == true,
                    enemy = enemy == true,
                    immediateSelfDefense = hit.immediateSelfDefense == true,
                    groupAlert = hit.groupAlert == true,
                    ownerDefense = hit.ownerDefense == true,
                    ownerDefenseReason = ownerDefenseReason,
                }, targetRecord, targetBody)
            end
        end
    end
    if attackerRecord
        and hit
        and hit.attackerKind == "npc"
        and PNC.Perception
        and PNC.Perception.PublishNPCGroupAlert
    then
        PNC.Perception.PublishNPCGroupAlert(
            attackerRecord,
            {
                kind = "npc",
                id = targetRecord.id,
                x = targetRecord.x,
                y = targetRecord.y,
                z = targetRecord.z,
            },
            Core and Core.Now and Core.Now() or 0
        )
    end
    applied, result = wounds.ApplyCombatDamage(targetRecord, targetBody, hit)
    result = attachTargetState(result, targetRecord, targetBody)
    if not applied then
        return false, "npc_damage_rejected", result
    end
    -- If a carrying NPC takes damage, interrupt the carry so they drop their
    -- passenger and react normally instead of staying locked in carry locomotion.
    if targetRecord.alive ~= false
        and PNC.ActorControl and type(PNC.ActorControl.IsLocomotiveCarrier) == "function"
        and PNC.ActorControl.IsLocomotiveCarrier(targetRecord) == true
        and PNC.CarryService and PNC.CarryService.Commands
        and type(PNC.CarryService.Commands.OnCarrierInterrupted) == "function"
    then
        pcall(PNC.CarryService.Commands.OnCarrierInterrupted, targetRecord, "combat_damage")
    end
    if hit and hit.attackerKind == "npc"
        and hit.attackerID
        and PNC.SocialEventHooksInternal
        and PNC.SocialEventHooksInternal.RecordNPCDamagedByNPC
    then
        pcall(
            PNC.SocialEventHooksInternal.RecordNPCDamagedByNPC,
            targetRecord,
            targetBody,
            PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(hit.attackerID) or nil,
            hit
        )
    end
    if hit and hit.attackerKind == "npc" and hit.attackerID then
        attackerRecord = PNC.Registry
            and PNC.Registry.Get
            and PNC.Registry.Get(hit.attackerID) or nil
        if attackerRecord then
            if PNC.Factions and PNC.Factions.OnNPCAggression then
                local at = getGameTime and getGameTime()
                    and getGameTime().getWorldAgeHours
                    and getGameTime():getWorldAgeHours() or 0
                PNC.Factions.OnNPCAggression(
                    attackerRecord,
                    targetRecord,
                    at,
                    {
                        killed = targetRecord.alive == false,
                        severe = hit and (
                            tonumber(hit.amount) or 0
                        ) >= (
                            PNC.FactionBalance
                            and PNC.FactionBalance.Get(
                                "severeAttackDamageThreshold"
                            ) or 25
                        ),
                        damage = hit and tonumber(hit.amount) or 0,
                        callback = "npc_damage",
                    }
                )
            end
            if targetRecord.alive ~= false
                and PNC.ConflictPolicy
                and type(PNC.ConflictPolicy.OnDamageEvent) == "function"
            then
                PNC.ConflictPolicy.OnDamageEvent(targetRecord, attackerRecord, {
                    attackerKind = "npc",
                    damage = hit and tonumber(hit.amount) or 0,
                    threatX = attackerRecord.x or (hit and hit.x),
                    threatY = attackerRecord.y or (hit and hit.y),
                })
            end
        end
    end
    if targetWasAlive
        and targetRecord.alive == false
        and PNC.CombatMoraleService
        and type(PNC.CombatMoraleService.OnAllyDowned) == "function"
    then
        local killerActor = attackerRecord
        if not killerActor and hit and hit.attackerKind == "player" then
            killerActor = Core and Core.ResolvePlayerByOnlineID
                and Core.ResolvePlayerByOnlineID(hit.attackerOnlineID)
                or Core and Core.ResolvePlayerByUsername
                    and Core.ResolvePlayerByUsername(hit.attackerUsername)
                or nil
        end
        PNC.CombatMoraleService.OnAllyDowned(targetRecord, "killed", {
            attacker = killerActor,
            attackerKind = hit and hit.attackerKind or nil,
            attackerUsername = hit and hit.attackerUsername or nil,
            threatX = (killerActor and (killerActor.getX and killerActor:getX() or killerActor.x)) or (hit and hit.x),
            threatY = (killerActor and (killerActor.getY and killerActor:getY() or killerActor.y)) or (hit and hit.y),
        })
    end
    if targetWasAlive
        and targetRecord.alive == false
        and hit and hit.attackerKind == "npc"
        and hit.attackerID
        and attackerRecord
    then
        local reactionService = PNC.SemanticCombatReactionService
            or PNC.ConvoEngine
                and PNC.ConvoEngine.CombatReactionService or nil
        if reactionService
            and type(reactionService.OnNPCHumanKill) == "function"
        then
            local hostilityReason = enemy == true
                and "enemy"
                or hit.immediateSelfDefense == true
                    and "immediate_self_defense"
                    or ownerDefenseAllowed == true
                        and "owner_defense"
                        or "authorized_hostile"
            reactionService.OnNPCHumanKill(
                attackerRecord,
                targetRecord,
                targetBody,
                {
                    x = targetRecord.x,
                    y = targetRecord.y,
                    z = targetRecord.z,
                    attackType = hit.attackType,
                    attackKind = hit.attackKind,
                    weaponItem = hit.weaponItem,
                    weaponFullType = hit.weaponFullType,
                    partId = hit.partId,
                    woundType = hit.woundType,
                    hostilityReason = hostilityReason,
                    source = "npc_combat_resolution",
                }
            )
        end
    end
    if hit and hit.attackerKind == "player" then
        local player = Core and Core.ResolvePlayerByOnlineID
            and Core.ResolvePlayerByOnlineID(hit.attackerOnlineID)
            or Core and Core.ResolvePlayerByUsername
                and Core.ResolvePlayerByUsername(hit.attackerUsername)
            or nil
        local damageOutcome = nil
        if targetRecord.alive ~= false
            and PNC.ConflictPolicy
            and type(PNC.ConflictPolicy.OnDamageEvent) == "function"
        then
            damageOutcome = PNC.ConflictPolicy.OnDamageEvent(targetRecord, player, {
                attackerKind = "player",
                attackerUsername = hit.attackerUsername,
                damage = hit and tonumber(hit.amount) or 0,
                threatX = hit and hit.x,
                threatY = hit and hit.y,
            })
        end
        local choseFleeOrSurrender = (damageOutcome == "flee")
            or (string.sub(tostring(damageOutcome or ""), 1, 9) == "surrender")
            or (type(targetRecord.fleeState) == "table" and targetRecord.fleeState.active == true)
        local provoked = false
        if not choseFleeOrSurrender
            and relationships and relationships.ProvokeNeutralByPlayer
        then
            provoked = relationships.ProvokeNeutralByPlayer(targetRecord)
        end
        if provoked == true then
            local reactionService = PNC.SemanticCombatReactionService
                or PNC.ConvoEngine
                    and PNC.ConvoEngine.CombatReactionService or nil
            if player and reactionService
                and type(reactionService.OnPlayerAssaultedNPC) == "function"
            then
                reactionService.OnPlayerAssaultedNPC(
                    targetRecord,
                    player,
                    {
                        attackType = hit.attackType,
                        attackKind = hit.attackKind,
                        woundType = hit.woundType,
                        x = targetRecord.x,
                        y = targetRecord.y,
                        z = targetRecord.z,
                        hostilityReason = "attacked_by_player",
                        assaultKind = "neutral_turned_hostile",
                    }
                )
            end
        elseif targetRecord.alive ~= false
            and targetRecord.tacticalClass == (PNC.Const and PNC.Const.TACTICAL_CLASS_HOSTILE or "hostile")
        then
            local assaultReactions = PNC.ConvoEngine
                and PNC.ConvoEngine.PlayerAssaultReactions or nil
            if player and assaultReactions
                and type(assaultReactions.OnHostileAttackedByPlayer) == "function"
            then
                pcall(assaultReactions.OnHostileAttackedByPlayer, targetRecord, player, {
                    attackType = hit.attackType,
                    attackKind = hit.attackKind,
                    woundType = hit.woundType,
                    weaponItem = hit.weaponItem,
                    weaponFullType = hit.weaponFullType,
                    damage = hit.amount,
                    x = targetRecord.x,
                    y = targetRecord.y,
                    z = targetRecord.z,
                })
            end
        end
    end
    targetRecord.runtime = targetRecord.runtime or {}
    if network then
        if targetRecord.alive == false and network.BroadcastRemoval then
            targetRecord.runtime.forceSyncEvent = nil
            network.BroadcastRemoval(targetRecord.id, "death")
            targetRecord.lastSyncAt = targetRecord.presenceRevision
        elseif targetRecord.runtime.forceSyncEvent == nil then
            -- Damage is committed locally immediately, but the full snapshot
            -- is flushed by the server record loop.  Several combat systems
            -- can touch the same target in one tick; coalescing here keeps
            -- each hit from rebuilding and broadcasting a separate payload.
            -- The existing force-sync event still carries the updated health.
            targetRecord.runtime.forceSyncEvent = "combat_damage"
        end
    end
    return true, "hit_npc", result
end

return Resolution
