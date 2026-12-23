--[[
    PNC Combat Melee
    Owns melee, shove, and downed-shove entry points. It decides which attack
    action to start and leaves hit timing to the attack action pump.
]]

PNC = PNC or {}
PNC.Combat = PNC.Combat or {}

local Combat = PNC.Combat
local Internal = PNC.Combat.Internal or {}
local Core = PNC.Core
local Const = PNC.Const
local Equipment = PNC.Equipment
local Perception = PNC.Perception
local Unarmed = PNC.CombatUnarmed
local Skills = PNC.Skills
local Stamina = PNC.Stamina
local Resolution = PNC.CombatResolution
local TraitEffects = PNC.NPCTraitEffects
local Tactics = PNC.CombatTactics

function Combat.TryMelee(record, zombie, target)
    local now = Core.Now()
    local profile = record.combatProfile or {}
    local damage = tonumber(profile.meleeDamage) or 10
    local dist
    local equipmentInfo
    local zombieTarget
    local anim
    local weaponItem
    local isFirearm
    local isBarehand
    local cooldownMs
    local skillID
    local skillLevel
    local strengthLevel
    local meleeModifiers
    local groundSafe
    local liveTarget
    local emergencyMelee
    local attackAudio
    local actionExtra
    local hitDelay
    local duration
    local strikeProfile

    if not target then
        return false, "no_target"
    end
    if PNC.PathService and PNC.PathService.IsTraversalActive and PNC.PathService.IsTraversalActive(record, zombie) then
        return false, "traversal_active"
    end
    if Combat.HasActiveAttack and Combat.HasActiveAttack(record, now) then
        return false, "attack_in_progress"
    end

    -- Range owns approach arbitration. Checking cooldown first made an NPC
    -- outside strike reach stand still for the cooldown window (or forever
    -- after a stale timestamp) instead of proactively closing on its target.
    if Internal.refreshTargetDistance then
        dist, liveTarget = Internal.refreshTargetDistance(
            record,
            zombie,
            target
        )
    else
        dist = math.sqrt(tonumber(target.distSq) or 0)
    end
    if dist > (
        tonumber(Const.MELEE_COMMIT_RANGE)
            or tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
            or 1.0
    ) then
        return false, "target_out_of_range"
    end

    equipmentInfo = Equipment.Describe(record)
    weaponItem = Internal.resolveWeaponItem and Internal.resolveWeaponItem(record, zombie) or nil
    isFirearm = equipmentInfo
        and equipmentInfo.hasUsableFirearm == true
        or false
    if not isFirearm
        and Internal.isFirearmWeapon
    then
        isFirearm = Internal.isFirearmWeapon(
            record,
            weaponItem,
            equipmentInfo
        ) == true
    end
    if isFirearm then
        weaponItem = nil
    end
    -- WeaponType is primarily an animation-family resolver and may classify a
    -- valid modded weapon as barehand. Combat capability follows the actual
    -- equipped InventoryItem instead. Firearms are deliberately excluded from
    -- this lane even if a stale hand item survives a logical weapon switch.
    isBarehand = isFirearm
        or not (weaponItem and weaponItem.IsWeapon and weaponItem:IsWeapon())
    cooldownMs = isBarehand
        and (tonumber(profile.unarmedCooldownMs) or Const.UNARMED_COOLDOWN_MS)
        or (tonumber(profile.meleeCooldownMs) or 900)
    meleeModifiers = TraitEffects
        and TraitEffects.ResolveMeleeModifiers
        and TraitEffects.ResolveMeleeModifiers(record) or {}
    if Resolution and Resolution.GetMeleeCooldown then
        cooldownMs = Resolution.GetMeleeCooldown(record, cooldownMs,
            meleeModifiers, {
                actionDurationMs = Internal.ATTACK_TIMINGS.melee.duration,
            })
    end
    if not Internal.canAttack(record, now, cooldownMs) then
        return false, "cooldown_active"
    end
    skillID = Skills and Skills.ResolveWeaponSkill
        and Skills.ResolveWeaponSkill(
            record,
            record.equipment and record.equipment.primaryFullType,
            "melee",
            weaponItem
        )
        or "Strength"
    emergencyMelee = target.kind == "zombie"
        and record.runtime
        and now <= (
            tonumber(record.runtime.emergencyMeleeUntil) or 0
        )
        or false
    if Stamina and Stamina.CanSpendAttack
        and not Stamina.CanSpendAttack(record, "melee", skillID, weaponItem)
        and not emergencyMelee
    then
        return false, "stamina_exhausted"
    end
    skillLevel = Skills and Skills.GetLevel and Skills.GetLevel(record, skillID) or 0
    strengthLevel = Skills and Skills.GetLevel and Skills.GetLevel(record, "Strength") or 0

    if not isBarehand and Resolution and Resolution.GetAttackDamage and Resolution.IsWeaponDamageEnabled and Resolution.IsWeaponDamageEnabled() then
        damage = Resolution.GetAttackDamage(record, "melee", weaponItem, damage, skillLevel)
    else
        damage = damage * (0.9 + math.min(skillLevel, 8) * 0.04 + math.min(strengthLevel, 6) * 0.02)
        if Stamina and type(Stamina.GetCombatModifiers) == "function" then
            local staminaMods = Stamina.GetCombatModifiers(record)
            damage = damage * (tonumber(staminaMods and staminaMods.damageMult) or 1.0)
        end
    end
    if emergencyMelee then
        damage = damage * 0.55
        record.runtime.emergencyMeleeUntil = nil
    end
    if Internal.prepareAttackMovement then
        Internal.prepareAttackMovement(
            record,
            zombie,
            "melee_windup"
        )
    end
    record.runtime.lastAttackAt = now
    record.runtime.inCombatUntil = now + Const.DEBUG_COMBAT_HOLD_MS
    Internal.faceTarget(zombie, target, record, Internal.ATTACK_TIMINGS.melee.duration, "melee_windup")

    if target.kind == "zombie" then
        zombieTarget = liveTarget
            or Perception.FindZombieByID
                and Perception.FindZombieByID(target.zombieId)
            or nil
        if zombieTarget then
            groundSafe = Unarmed
                and Unarmed.IsGroundTarget
                and Unarmed.IsGroundTarget(zombieTarget)
                and (
                    not Tactics
                    or not Tactics.ShouldUseGroundFinisher
                    or Tactics.ShouldUseGroundFinisher(record, target) == true
                )
            if groundSafe then
                -- Smart boot stomp vs. urgent ground weapon strike:
                -- Conserve melee weapon durability with a 0-wear boot stomp
                -- when no standing threat is pressuring (or weapon is < 35%
                -- durability / unarmed). Under standing pressure, use a fast
                -- 1.35x weapon ground strike to finish the target quickly.
                local report = Tactics and Tactics.Internal
                    and Tactics.Internal.AssessThreat
                    and Tactics.Internal.AssessThreat(record, target) or nil
                local standingPressure = tonumber(report and report.standingPressureCount)
                if standingPressure == nil then
                    standingPressure = tonumber(report and report.pressureCount) or 0
                end
                local lowWeaponCond = false
                if not isBarehand and weaponItem
                    and weaponItem.getCondition and weaponItem.getConditionMax
                then
                    local cMax = tonumber(weaponItem:getConditionMax()) or 0
                    local cCur = tonumber(weaponItem:getCondition()) or cMax
                    lowWeaponCond = cMax > 0 and (cCur / cMax) < 0.35
                end
                local useBootStomp = isBarehand
                    or standingPressure == 0
                    or lowWeaponCond
                if useBootStomp then
                    damage = math.max(
                        tonumber(profile.unarmedGroundDamage) or Const.UNARMED_GROUND_DAMAGE or 14,
                        14
                    )
                    anim = "PNC_Attack2HStamp"
                    if Unarmed and Unarmed.PlayGroundAttack then
                        Unarmed.PlayGroundAttack(zombie, record, zombieTarget, { deferAudio = true })
                    end
                else
                    damage = damage * 1.35
                    anim = Unarmed and Unarmed.PlayGroundAttack
                        and Unarmed.PlayGroundAttack(zombie, record, zombieTarget, { deferAudio = true })
                        or "PNC_Attack2HFloor"
                end
                attackAudio = Internal.resolveMeleeAudio
                    and Internal.resolveMeleeAudio(
                        record,
                        useBootStomp and nil or weaponItem,
                        equipmentInfo,
                        "ground",
                        anim
                    )
                    or nil
                local groundExtra = {
                    noWeaponWear = useBootStomp == true,
                    tagTeamStomp = target.pivotReason == "tag_team_stomp",
                }
                if attackAudio then groundExtra.audio = attackAudio end
                Internal.buildAttackAction(
                    record,
                    target,
                    "ground",
                    "melee",
                    anim,
                    damage,
                    skillID,
                    groundExtra
                )
                return true, useBootStomp and "ground_stomp_started" or "ground_attack_started"
            end
        end
    end

    if isBarehand then
        damage = tonumber(profile.unarmedDamage) or Const.UNARMED_DAMAGE
        anim = Internal.triggerUnarmedAttackAnim
            and Internal.triggerUnarmedAttackAnim()
            or "PNC_AttackBareHands1"
    else
        anim = Internal.triggerMeleeWeaponAnim(
            zombie,
            record,
            equipmentInfo
        )
    end
    if Internal.resolveMeleeAudio then
        attackAudio = Internal.resolveMeleeAudio(
            record,
            weaponItem,
            equipmentInfo,
            "melee",
            anim
        )
    else
        -- Compatibility fallback for stripped test compositions and older
        -- saves that have not loaded the combat-audio composition module.
        if not isBarehand then
            Internal.playAttackSound(zombie, record, weaponItem)
        end
    end
    actionExtra = attackAudio and { audio = attackAudio } or {}
    if Resolution and Resolution.GetMeleeTiming then
        hitDelay, duration = Resolution.GetMeleeTiming(
            Internal.ATTACK_TIMINGS.melee.hitDelay,
            Internal.ATTACK_TIMINGS.melee.duration,
            meleeModifiers
        )
        actionExtra.hitDelayMs = hitDelay
        actionExtra.durationMs = duration
    end
    if Resolution and Resolution.BuildMeleeStrikeProfile then
        strikeProfile = Resolution.BuildMeleeStrikeProfile(record, target, {
            distance = dist,
            skillID = skillID,
            skillLevel = skillLevel,
            strengthLevel = strengthLevel,
            modifiers = meleeModifiers,
        })
        actionExtra.meleeStrikeProfile = strikeProfile
    end
    Internal.buildAttackAction(
        record,
        target,
        "melee",
        "melee",
        anim or "PNC_Attack1H1",
        damage,
        skillID,
        actionExtra
    )
    return true, isBarehand
        and "unarmed_attack_started"
        or "melee_attack_started"
end

function Combat.TryShove(record, zombie, target, reason)
    local now = Core.Now()
    local targetObj
    local profile = record and record.combatProfile or {}
    if not record or not zombie or not target then
        return false, "no_target"
    end
    local targetKind = tostring(target.kind or "")
    if targetKind ~= "zombie" and targetKind ~= "npc" and targetKind ~= "player" then
        return false, "shove_target_unsupported"
    end
    if PNC.PathService and PNC.PathService.IsTraversalActive
        and PNC.PathService.IsTraversalActive(record, zombie)
    then
        return false, "traversal_active"
    end
    if Combat.HasActiveAttack and Combat.HasActiveAttack(record, now) then
        return false, "attack_in_progress"
    end
    if not Internal.canAttack(
        record,
        now,
        tonumber(profile.shoveCooldownMs) or Const.INCAP_SHOVE_COOLDOWN_MS
    ) then
        return false, "cooldown_active"
    end
    local dist
    if Internal.refreshTargetDistance then
        dist, targetObj = Internal.refreshTargetDistance(record, zombie, target)
    else
        dist = math.sqrt(tonumber(target.distSq) or 0)
    end
    if dist > (tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35) then
        return false, "target_out_of_range"
    end
    local emergencyShove = reason == "exhausted_defensive_shove"
        or reason == "constraint_push_only"
        or reason == "winded_defensive_shove"
    if Stamina and Stamina.CanSpendAttack
        and not Stamina.CanSpendAttack(record, "melee", "Strength")
        and not emergencyShove
    then
        return false, "stamina_exhausted"
    end
    if targetKind == "zombie" then
        targetObj = targetObj
            or target.worldObject
            or (Perception.FindZombieByID and Perception.FindZombieByID(target.zombieId))
            or nil
        if not targetObj then return false, "invalid_zombie_target" end
    elseif targetKind == "npc" then
        targetObj = targetObj
            or (PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(target.id))
            or nil
        if not targetObj then return false, "invalid_npc_target" end
    elseif targetKind == "player" then
        targetObj = targetObj or target.player or nil
        if not targetObj then return false, "invalid_player_target" end
    end
    if Internal.prepareAttackMovement then
        Internal.prepareAttackMovement(
            record,
            zombie,
            reason or "shove_windup"
        )
    end
    record.runtime.lastAttackAt = now
    record.runtime.inCombatUntil = now + Const.DEBUG_COMBAT_HOLD_MS
    Internal.faceTarget(
        zombie,
        target,
        record,
        Internal.ATTACK_TIMINGS.shove.duration,
        reason or "tactical_shove"
    )
    if Unarmed and Unarmed.PlayShove then
        Unarmed.PlayShove(zombie, record, targetObj, { deferAudio = true })
    end
    local attackAudio = Internal.resolveMeleeAudio
        and Internal.resolveMeleeAudio(record, nil, nil, "shove", "PNC_Shove")
        or nil
    Internal.buildAttackAction(
        record,
        target,
        "shove",
        "melee",
        "PNC_Shove",
        targetKind == "zombie" and (tonumber(profile.shoveDamage) or Const.UNARMED_DAMAGE) or 0,
        "Strength",
        attackAudio and { audio = attackAudio } or nil
    )
    return true, reason or "shove_started"
end
