-- Committed shove, melee, and ranged hit resolution.

local Combat = PNC.Combat
local Internal = Combat.Internal
local AttackExecution = Internal.AttackExecution
local Perception = PNC.Perception
local Unarmed = PNC.CombatUnarmed
local Skills = PNC.Skills
local Stamina = PNC.Stamina
local Resolution = PNC.CombatResolution
local FirearmEffects = PNC.FirearmEffects
local Diagnostics = PNC.PerformanceScalingDiagnostics

local function applyTargetDamage(record, zombie, target, options)
    if not Resolution
        or type(Resolution.ApplyTargetDamage) ~= "function"
    then
        return false, "damage_service_unavailable", nil
    end
    -- Keep this as a direct final call.  Wrapping the call in a Lua `and`
    -- expression collapses its multiple return values and loses the damage
    -- detail needed by the authority audit.
    return Resolution.ApplyTargetDamage(record, zombie, target, options)
end

local function logFirearmAudit(eventName, record, action, ...)
    local fields
    local i
    if not Diagnostics
        or Diagnostics.FirearmAuditEnabled ~= true
        or type(Diagnostics.LogFirearmAudit) ~= "function"
    then
        return false
    end
    fields = {
        "side=authority",
        "shotId=unassigned",
        "npc=" .. tostring(record and record.id or ""),
        "class=" .. tostring(record and record.tacticalClass or "unknown"),
        "faction=" .. tostring(record and record.affiliation
            and record.affiliation.factionID or ""),
        "hostility=" .. tostring(record and record.hostility
            and record.hostility.mode or ""),
        "actionType=" .. tostring(action and action.attackType or ""),
    }
    for i = 1, select("#", ...) do
        fields[#fields + 1] = tostring(select(i, ...))
    end
    return Diagnostics.LogFirearmAudit(eventName, fields)
end

local function commitMeleeImpactAudio(record, action, target)
    if Internal.commitMeleeImpactAudio then
        Internal.commitMeleeImpactAudio(record, action, target)
    end
end

local function resolveRangedOutcome(record, target, action)
    local rangedHit
    local rangedReason
    local rangedProfile
    if not Resolution or not Resolution.ResolveRangedShot then
        return true, nil, nil
    end
    if type(action.rangedOutcome) ~= "table" then
        rangedHit, rangedReason, rangedProfile =
            Resolution.ResolveRangedShot(record, target, {
                profile = action.rangedShotProfile,
            })
        action.rangedOutcome = {
            hit = rangedHit == true,
            reason = rangedReason or "ranged_miss",
            profile = rangedProfile,
        }
        logFirearmAudit("ranged_attack_resolved", record, action,
            "result=" .. tostring(action.rangedOutcome.reason),
            "chance=" .. tostring(rangedProfile and rangedProfile.hitChance or ""),
            "roll=" .. tostring(rangedProfile and rangedProfile.roll or ""))
    end
    return action.rangedOutcome.hit == true,
        action.rangedOutcome.reason or "ranged_miss",
        action.rangedOutcome.profile
end

local function resolveMeleeOutcome(record, target, action)
    local meleeHit
    local meleeReason
    local meleeProfile
    if not Resolution or not Resolution.ResolveMeleeStrike then
        return true, nil, nil
    end
    if type(action.meleeOutcome) ~= "table" then
        meleeHit, meleeReason, meleeProfile =
            Resolution.ResolveMeleeStrike(record, target, {
                profile = action.meleeStrikeProfile,
            })
        action.meleeOutcome = {
            hit = meleeHit == true,
            reason = meleeReason or "melee_miss",
            profile = meleeProfile,
        }
    end
    return action.meleeOutcome.hit == true,
        action.meleeOutcome.reason or "melee_miss",
        action.meleeOutcome.profile
end

local function awardMeleeHitXP(record, action)
    if not Skills then return end
    local weaponSkill = action.skillID or "Strength"
    local weaponXP = action.attackKind == "ground" and 4 or 5
    if Skills.AddXPBatch then
        local batch = {
            { skillId = weaponSkill, amount = weaponXP },
            { skillId = "Maintenance", amount = 1 },
        }
        if weaponSkill ~= "Strength" then
            batch[#batch + 1] = { skillId = "Strength", amount = 2 }
        end
        Skills.AddXPBatch(record, batch)
    elseif Skills.AddXP then
        Skills.AddXP(record, weaponSkill, weaponXP)
        Skills.AddXP(record, "Maintenance", 1)
    end
end

local function commitMeleeSwingResources(record, zombie, action, weaponItem)
    if action.meleeResourcesCommitted == true then return end
    action.meleeResourcesCommitted = true
    AttackExecution.applyWeaponWear(record, zombie, weaponItem)
    if Stamina and Stamina.SpendAttack then
        Stamina.SpendAttack(record, "melee", action.skillID, weaponItem)
    end
end

function Internal.applyAttackActionHit(record, zombie, action, target)
    local zombieTarget
    local weaponItem = Internal.resolveWeaponItem
        and Internal.resolveWeaponItem(record, zombie) or nil
    local weaponFullType = action and action.weaponFullType
        or record and record.equipment
        and record.equipment.primaryFullType or nil
    local attackApplied
    local attackReason
    local attackDetail
    local rangedReady
    local rangedReason
    local rangedProfile
    local meleeReady
    local meleeReason
    local meleeProfile
    if not action or not target then
        return false, "target_lost"
    end

    if action.attackType == "ranged" and action.ammoConsumed ~= true then
        local consumed
        local ammoReason
        if Resolution and Resolution.ConsumeAmmo then
            consumed, ammoReason = Resolution.ConsumeAmmo(record, weaponItem)
            if not consumed then
                return false, ammoReason or "out_of_ammo"
            end
        end
        action.ammoConsumed = true
    end

    if action.attackType == "ranged" and action.shotEffectDone ~= true then
        action.shotEffectDone = true
        logFirearmAudit("attack_effect_gate", record, action,
            "effectDone=true", "firearmEmitter=" .. tostring(FirearmEffects ~= nil))
        if FirearmEffects and FirearmEffects.Emit then
            FirearmEffects.Emit(
                record,
                zombie,
                target,
                weaponItem
            )
        else
            logFirearmAudit("attack_effect_rejected", record, action,
                "reason=firearm_effect_service_unavailable")
        end
    end

    if action.attackType == "ranged" then
        rangedReady, rangedReason, rangedProfile =
            resolveRangedOutcome(record, target, action)
        if not rangedReady then
            return false, rangedReason, rangedProfile
        end
    end

    if action.attackKind == "shove" then
        if target.kind == "zombie" then
            zombieTarget = target.worldObject
                or (Perception and Perception.FindZombieByID and Perception.FindZombieByID(target.zombieId))
                or nil
            if not zombieTarget then
                return false, "invalid_zombie_target"
            end
            if Unarmed and Unarmed.ApplyZombieShove
                and Unarmed.ApplyZombieShove(zombie, zombieTarget, { attackerRecord = record })
            then
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID or "Strength")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Strength", 2)
                end
                return true, "shoved_zombie"
            end
            return false, "zombie_shove_failed"
        elseif target.kind == "npc" or target.kind == "player" then
            local targetRecord = target.kind == "npc" and PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(target.id) or nil
            local targetBody = target.kind == "player" and target.player
                or (target.kind == "npc" and PNC.Registry and PNC.Registry.GetLiveZombie
                    and PNC.Registry.GetLiveZombie(target.id))
                or nil
            if not targetBody then
                return false, target.kind == "player" and "invalid_player_target" or "invalid_npc_target"
            end
            if Unarmed and Unarmed.ApplyHumanShove
                and Unarmed.ApplyHumanShove(zombie, targetBody, targetRecord, { attackerRecord = record })
            then
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID or "Strength")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Strength", 2)
                end
                return true, target.kind == "player" and "shoved_player" or "shoved_npc"
            end
            return false, "human_shove_failed"
        end
        return false, "shove_target_unsupported"
    end

    if action.attackType == "melee" and action.attackKind ~= "ground" then
        meleeReady, meleeReason, meleeProfile =
            resolveMeleeOutcome(record, target, action)
        if not meleeReady then
            if meleeReason ~= "not_authority" then
                commitMeleeSwingResources(record, zombie, action, weaponItem)
            end
            return false, meleeReason or "melee_miss", meleeProfile
        end
    end

    if action.attackKind == "ground" or action.attackType == "melee" then
        if target.kind == "player" then
            attackApplied, attackReason = Resolution and Resolution.ApplyTargetDamage
                and Resolution.ApplyTargetDamage(record, zombie, target, {
                    damage = action.damage,
                    attackType = "melee",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                })
            if attackApplied then
                commitMeleeImpactAudio(record, action, target)
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID, weaponItem)
                end
                awardMeleeHitXP(record, action)
                return true, attackReason or "hit_player"
            end
            return false, attackReason or "invalid_player_target"
        end
        if target.kind == "npc" then
            local prof = Diagnostics and Diagnostics.Enabled == true
            local clk = prof and (getTimeInMillis or getTimestampMs) or nil
            local t0 = clk and clk() or 0
            attackApplied, attackReason, attackDetail = applyTargetDamage(
                record,
                zombie,
                target,
                {
                    damage = action.damage,
                    attackType = "melee",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                }
            )
            local tDmg = clk and (clk() - t0) or 0
            if attackApplied then
                local t1 = clk and clk() or 0
                commitMeleeImpactAudio(record, action, target)
                local tAud = clk and (clk() - t1) or 0
                local t2 = clk and clk() or 0
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID, weaponItem)
                end
                local tWear = clk and (clk() - t2) or 0
                local t3 = clk and clk() or 0
                awardMeleeHitXP(record, action)
                local tXp = clk and (clk() - t3) or 0
                if prof and record.runtime and (tDmg + tAud + tWear + tXp) >= 20 then
                    record.runtime._cbtSub = "dmg=" .. tostring(tDmg)
                        .. ",aud=" .. tostring(tAud)
                        .. ",wear=" .. tostring(tWear)
                        .. ",xp=" .. tostring(tXp)
                end
                return true, attackReason or "hit_npc", attackDetail
            end
            return false, attackReason or "npc_damage_rejected", attackDetail
        end
        if target.kind == "foreign_npc" then
            attackApplied, attackReason = Resolution and Resolution.ApplyTargetDamage
                and Resolution.ApplyTargetDamage(record, zombie, target, {
                    damage = action.damage,
                    attackType = "melee",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                })
            if attackApplied then
                commitMeleeImpactAudio(record, action, target)
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID, weaponItem)
                end
                awardMeleeHitXP(record, action)
                return true, attackReason or "hit_foreign_npc"
            end
            return false, attackReason or "foreign_damage_rejected"
        end
        if target.kind == "zombie" then
            attackApplied, attackReason = Internal.applyDamageToZombie(
                record, zombie, target, action.damage, "melee", weaponItem, weaponFullType, action.attackKind,
                { tagTeamStomp = action.tagTeamStomp == true }
            )
            if attackApplied then
                commitMeleeImpactAudio(record, action, target)
                if action.noWeaponWear ~= true then
                    AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                end
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "melee", action.skillID, weaponItem)
                end
                awardMeleeHitXP(record, action)
            end
            return attackApplied, attackReason
        end
    end

    if action.attackType == "ranged" then
        if target.kind == "player" then
            attackApplied, attackReason = Resolution and Resolution.ApplyTargetDamage
                and Resolution.ApplyTargetDamage(record, zombie, target, {
                    damage = action.damage,
                    attackType = "ranged",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                })
            if attackApplied then
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "ranged", action.skillID or "Aiming")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Aiming", 5)
                    Skills.AddXP(record, "Reloading", 2)
                end
                return true, attackReason or "hit_player"
            end
            return false, attackReason or "invalid_player_target"
        end
        if target.kind == "npc" then
            attackApplied, attackReason, attackDetail = applyTargetDamage(
                record,
                zombie,
                target,
                {
                    damage = action.damage,
                    attackType = "ranged",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                }
            )
            if attackApplied then
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "ranged", action.skillID or "Aiming")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Aiming", 5)
                    Skills.AddXP(record, "Reloading", 2)
                end
                return true, attackReason or "hit_npc", attackDetail
            end
            return false, attackReason or "npc_damage_rejected", attackDetail
        end
        if target.kind == "foreign_npc" then
            attackApplied, attackReason = Resolution and Resolution.ApplyTargetDamage
                and Resolution.ApplyTargetDamage(record, zombie, target, {
                    damage = action.damage,
                    attackType = "ranged",
                    attackKind = action.attackKind,
                    weaponItem = weaponItem,
                    weaponFullType = weaponFullType,
                })
            if attackApplied then
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "ranged", action.skillID or "Aiming")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Aiming", 5)
                    Skills.AddXP(record, "Reloading", 2)
                end
                return true, attackReason or "hit_foreign_npc"
            end
            return false, attackReason or "foreign_damage_rejected"
        end
        if target.kind == "zombie" then
            attackApplied, attackReason = Internal.applyDamageToZombie(
                record, zombie, target, action.damage, "ranged", weaponItem, weaponFullType, action.attackKind
            )
            if attackApplied then
                AttackExecution.applyWeaponWear(record, zombie, weaponItem)
                if Stamina and Stamina.SpendAttack then
                    Stamina.SpendAttack(record, "ranged", action.skillID or "Aiming")
                end
                if Skills and Skills.AddXP then
                    Skills.AddXP(record, "Aiming", 5)
                    Skills.AddXP(record, "Reloading", 2)
                end
            end
            return attackApplied, attackReason
        end
    end

    return false, "unknown_target"
end

function PNC.Combat.InstallProfilerWrappers(wrap)
    if type(wrap) ~= "function" then return end
    wrap(Internal, "applyAttackActionHit",
        "ProjectHoomans.Server.Update.NPC.Combat.AttackHitResolution")
end
