-- Weapon- and posture-aware Build 42 zombie reaction resolver.
-- Produces vanilla AnimSets/zombie/{hitreaction,staggerback} inputs so NPC
-- melee, shove, ground finisher, and firearm hits mirror player hit parity
-- without ever emitting bare "Shot" (IsoPlayer cast) or invalid "HitReaction".

local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal

local MELEE_HEAVY_REACTIONS = { "HeadTop", "HeadLeft", "HeadRight", "Uppercut" }
local MELEE_STANDARD_REACTIONS = { "HeadLeft", "HeadRight", "Uppercut", "HeadTop" }

local function clamp(value, minimum, maximum)
    value = tonumber(value)
    if value == nil or value ~= value then return minimum end
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

local function safeCall(target, methodName, ...)
    local fn
    local ok
    local value
    if not target then return nil end
    fn = target[methodName]
    if type(fn) ~= "function" then return nil end
    ok, value = pcall(fn, target, ...)
    if ok then return value end
    return nil
end

local function randomUnit(options)
    if type(options) == "table" and type(options.random) == "function" then
        return clamp(options.random(), 0, 1)
    end
    if type(options) == "table" and options.roll ~= nil then
        return clamp(options.roll, 0, 1)
    end
    if type(ZombRandFloat) == "function" then
        return clamp(ZombRandFloat(0, 1), 0, 1)
    end
    if type(ZombRand) == "function" then
        return clamp(ZombRand(1000001) / 1000000, 0, 1)
    end
    if math and type(math.random) == "function" then
        return clamp(math.random(), 0, 1)
    end
    return 0.5
end

local function pickEntry(list, options)
    local count = list and #list or 0
    local idx
    if count <= 0 then return nil end
    if count == 1 then return list[1] end
    idx = math.floor(randomUnit(options) * count) + 1
    if idx < 1 then idx = 1 end
    if idx > count then idx = count end
    return list[idx]
end

local function containsAny(haystack, needles)
    local i
    if haystack == "" then return false end
    for i = 1, #needles do
        if string.find(haystack, needles[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function isZombieOnFloor(zombie)
    local actionState
    if not zombie then return false end
    if safeCall(zombie, "isOnFloor") == true
        or safeCall(zombie, "isKnockedDown") == true
        or safeCall(zombie, "isCrawling") == true
        or safeCall(zombie, "isProne") == true
    then
        return true
    end
    actionState = string.lower(tostring(safeCall(zombie, "getActionStateName") or ""))
    return actionState == "onground"
        or actionState == "sitonground"
        or string.find(actionState, "knockeddown", 1, true) ~= nil
        or string.find(actionState, "falldown", 1, true) == 1
end

local function resolveStrengthMultiplier(attackerRecord)
    local skills = PNC.Skills
    local strength = 5
    local traits
    local mult
    local i
    local trait
    if attackerRecord and skills and type(skills.GetLevel) == "function" then
        strength = tonumber(skills.GetLevel(attackerRecord, "Strength")) or 5
    end
    mult = 0.85 + clamp(strength, 0, 10) * 0.03
    traits = attackerRecord and attackerRecord.traits or nil
    if type(traits) == "table" then
        for i = 1, #traits do
            trait = string.lower(tostring(traits[i] or ""))
            if trait == "strong" then
                mult = mult * 1.25
            elseif trait == "stout" then
                mult = mult * 1.12
            elseif trait == "feeble" then
                mult = mult * 0.85
            elseif trait == "weak" then
                mult = mult * 0.72
            end
        end
    end
    return clamp(mult, 0.55, 1.55), strength
end

local function readWeaponProperties(weaponItem, attackerZombie, targetZombie, hit)
    local fullType = string.lower(tostring(
        (hit and hit.weaponFullType)
            or safeCall(weaponItem, "getFullType")
            or ""
    ))
    local subCategory = string.lower(tostring(safeCall(weaponItem, "getSubCategory") or ""))
    local category = string.lower(tostring(safeCall(weaponItem, "getCategory") or ""))
    local damageCategory = string.lower(tostring(safeCall(weaponItem, "getDamageCategory") or ""))
    local isRanged = (hit and hit.attackType == "ranged")
        or safeCall(weaponItem, "isRanged") == true
        or safeCall(weaponItem, "isRangedWeapon") == true
    local twoHanded = safeCall(weaponItem, "isTwoHandWeapon") == true
    local pushBackMod = tonumber(safeCall(weaponItem, "getPushBackMod"))
    local knockdownMod = tonumber(safeCall(weaponItem, "getKnockdownMod"))
    local alwaysKnockdown = safeCall(weaponItem, "isAlwaysKnockdown") == true
    local knockBackOnNoDeath = safeCall(weaponItem, "isKnockBackOnNoDeath")
    local critChance = tonumber(safeCall(weaponItem, "getCriticalChance"))
    local staggerTimeMod = nil
    if weaponItem and attackerZombie and targetZombie
        and type(weaponItem.getStaggerBackTimeMod) == "function"
    then
        staggerTimeMod = tonumber(safeCall(
            weaponItem,
            "getStaggerBackTimeMod",
            attackerZombie,
            targetZombie
        ))
    end
    return {
        weaponItem = weaponItem,
        fullType = fullType,
        subCategory = subCategory,
        category = category,
        damageCategory = damageCategory,
        isRanged = isRanged == true,
        twoHanded = twoHanded == true,
        pushBackMod = pushBackMod,
        knockdownMod = knockdownMod,
        alwaysKnockdown = alwaysKnockdown,
        knockBackOnNoDeath = knockBackOnNoDeath,
        critChance = critChance,
        staggerTimeMod = staggerTimeMod,
    }
end

local function classifyWeaponFamily(props, attackKind, isOnFloor)
    local combined = props.fullType .. " " .. props.subCategory .. " " .. props.damageCategory
    if attackKind == "shove" then
        return "shove"
    end
    -- Prone/crawling/on-floor zombies only transition out of onground via
    -- hitreaction == "Floor" (actiongroups/zombie/onground/to_hitreaction-onfloor.xml),
    -- including for ranged weapons. Standing Shot* strings on a floored zombie
    -- fail to match and risk freezing the ActionGraph.
    if attackKind == "ground" or isOnFloor == true then
        return "ground"
    end
    if props.isRanged then
        if containsAny(combined, { "shotgun", "sawnoff", "doublebarrel", "js2000", "spas" }) then
            return "shotgun"
        end
        if props.twoHanded or containsAny(combined, {
            "rifle", "carbine", "sniper", "m14", "m16", "ak", "assault", "varmint", "hunting", "msr",
        }) then
            return "rifle"
        end
        return "handgun"
    end
    if not props.weaponItem and props.fullType == "" then
        return "barehand"
    end
    if containsAny(combined, { "chainsaw" }) then
        return "chainsaw"
    end
    if containsAny(combined, { "spear" }) then
        return "spear"
    end
    if props.staggerTimeMod == 0
        or containsAny(combined, {
            "smallblade", "shortblade", "knife", "dagger", "shiv",
            "scalpel", "cleaver", "screwdriver", "letteropener", "icepick",
            "steakknife", "kitchenknife", "huntingknife", "butterknife",
        })
    then
        return "small_blade"
    end
    if props.twoHanded and (
        props.alwaysKnockdown
        or (props.pushBackMod and props.pushBackMod >= 0.70)
        or (props.knockdownMod and props.knockdownMod >= 1.50)
        or containsAny(combined, {
            "sledge", "woodaxe", "fireaxe", "axe", "crowbar", "baseball",
            "bat", "shovel", "pickaxe", "maul", "katana", "guitar", "banjo",
            "golfclub", "hockey", "longblunt",
        })
    ) then
        return "heavy_2h"
    end
    if props.twoHanded then
        return "twohanded"
    end
    if props.weaponItem or props.fullType ~= "" then
        return "onehanded"
    end
    return "barehand"
end

local function resolveShotReaction(isBehind, attackPosition, isCrit, partId, options)
    local pos = string.upper(tostring(attackPosition or "FRONT"))
    local part = string.lower(tostring(partId or ""))
    if isCrit or part == "head" or part == "neck" then
        if isBehind then
            return "ShotHeadBwd"
        end
        return randomUnit(options) < 0.5 and "ShotHeadFwd" or "ShotHeadFwd02"
    end
    if pos == "LEFT" then
        if string.find(part, "leg", 1, true) ~= nil then return "ShotLegL" end
        if string.find(part, "arm", 1, true) ~= nil then
            return isBehind and "ShotShoulderStepL" or "ShotShoulderL"
        end
        return isBehind and "ShotChestL" or (randomUnit(options) < 0.5 and "ShotChestL" or "ShotChestStepL")
    end
    if pos == "RIGHT" then
        if string.find(part, "leg", 1, true) ~= nil then return "ShotLegR" end
        if string.find(part, "arm", 1, true) ~= nil then
            return isBehind and "ShotShoulderStepR" or "ShotShoulderR"
        end
        return isBehind and "ShotChestR" or (randomUnit(options) < 0.5 and "ShotChestR" or "ShotChestStepR")
    end
    if isBehind then
        return "ShotBellyStepBehind"
    end
    if string.find(part, "torso_upper", 1, true) ~= nil then
        return randomUnit(options) < 0.5 and "ShotChestL" or "ShotChestR"
    end
    return randomUnit(options) < 0.5 and "ShotBelly" or "ShotBellyStep"
end

function ZombieReaction.ResolveReactionProfile(
    attackerRecord,
    attackerZombie,
    targetZombie,
    hit,
    options
)
    hit = type(hit) == "table" and hit or {}
    options = type(options) == "table" and options or {}
    local attackKind = string.lower(tostring(
        options.attackKind or hit.attackKind or hit.attackType or "melee"
    ))
    local weaponItem = options.weaponItem or hit.weaponItem or nil
    local props = readWeaponProperties(weaponItem, attackerZombie, targetZombie, hit)
    local onFloor = isZombieOnFloor(targetZombie)
    local family = classifyWeaponFamily(props, attackKind, onFloor)
    local strengthMult, strengthLevel = resolveStrengthMultiplier(attackerRecord)
    local isBehind = options.hitFromBehind
    if isBehind == nil and attackerZombie and targetZombie then
        isBehind = safeCall(attackerZombie, "isBehind", targetZombie) == true
    else
        isBehind = isBehind == true
    end
    local attackPosition = options.playerAttackPosition
    if attackPosition == nil and attackerZombie and targetZombie then
        attackPosition = safeCall(targetZombie, "testDotSide", attackerZombie)
    end
    attackPosition = tostring(attackPosition or (isBehind and "BEHIND" or "FRONT"))

    local critChance = clamp((props.critChance or 12) / 100, 0.04, 0.55)
    local isCrit = options.critical == true
        or hit.critical == true
        or (hit.partId == "Head" and family ~= "barehand" and family ~= "shove")
        or (randomUnit(options) < critChance)

    local pushBack = props.pushBackMod
    local knockdownMod = props.knockdownMod or 1.0
    local reaction = nil
    local mode = "hitreaction"
    local stagger = false
    local knockdown = false
    local hitForce = 0.75
    local staggerTimeMod = props.staggerTimeMod
    local settleMs = 600
    local pushDistance = 0
    local pushDurationMs = 0
    local durationMs = 220
    local stepDistance = 0.06

    if family == "ground" then
        mode = "hitreaction"
        reaction = "Floor"
        stagger = false
        knockdown = false
        hitForce = clamp(0.60 * strengthMult, 0.45, 0.95)
        staggerTimeMod = 0.5
        settleMs = 460
    elseif family == "shove" then
        mode = "stagger"
        reaction = nil
        stagger = true
        hitForce = clamp(
            (options.heavy == true and 1.25 or 0.96) * strengthMult,
            0.55,
            1.55
        )
        staggerTimeMod = clamp(0.95 * strengthMult, 0.70, 1.35)
        local kdChance = options.heavy == true and 1.0
            or clamp(0.22 + (isBehind and 0.35 or 0) + (strengthLevel * 0.02), 0.15, 0.85)
        knockdown = options.knockdown == true
            or (not onFloor and options.knockdown ~= false and randomUnit(options) < kdChance)
        pushDistance = tonumber(options.pushDistance) or (knockdown and 0.26 or 0.22)
        pushDurationMs = tonumber(options.pushDurationMs) or 160
        durationMs = tonumber(options.durationMs) or 240
        stepDistance = tonumber(options.stepDistance) or 0.07
        settleMs = knockdown and 950 or 620
    elseif family == "barehand" then
        mode = "stagger"
        reaction = nil
        stagger = true
        hitForce = clamp((0.34 + strengthLevel * 0.03) * strengthMult, 0.28, 0.72)
        staggerTimeMod = 0.55
        knockdown = (not onFloor) and isCrit and isBehind
        pushDistance = 0.12
        pushDurationMs = 110
        durationMs = 180
        stepDistance = 0.04
        settleMs = knockdown and 820 or 460
    elseif family == "small_blade" then
        local isLethal = (options.lethal == true or hit.lethal == true) and not onFloor
        mode = "hitreaction"
        reaction = isLethal and "KnifeDeath" or "Uppercut"
        stagger = false
        hitForce = clamp((0.28 + (pushBack or 0.30) * 0.32) * strengthMult, 0.22, 0.48)
        staggerTimeMod = staggerTimeMod ~= nil and clamp(staggerTimeMod, 0, 1.5) or 0.0
        knockdown = (not onFloor) and (props.alwaysKnockdown or (isCrit and isBehind))
        settleMs = knockdown and 820 or 420
    elseif family == "chainsaw" then
        mode = "hitreaction"
        reaction = "Chainsaw"
        stagger = false
        hitForce = clamp(1.05 * strengthMult, 0.80, 1.50)
        staggerTimeMod = 1.0
        knockdown = (not onFloor) and (props.alwaysKnockdown or isCrit)
        settleMs = knockdown and 950 or 680
    elseif family == "spear" then
        local isLethal = (options.lethal == true or hit.lethal == true) and not onFloor
        mode = "hitreaction"
        if isLethal then
            reaction = randomUnit(options) < 0.5 and "HitSpearDeath1" or "HitSpearDeath2"
        else
            reaction = "HeadRight"
        end
        stagger = false
        hitForce = clamp((0.58 + (pushBack or 0.55) * 0.52) * strengthMult, 0.52, 1.30)
        staggerTimeMod = staggerTimeMod or clamp((pushBack or 0.55) * 1.1, 0.6, 1.3)
        local kdChance = clamp(
            0.08 + math.max(0, knockdownMod - 1.0) * 0.14
                + (isCrit and 0.24 or 0) + (isBehind and 0.12 or 0),
            0.05,
            0.55
        )
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 950 or 640
    elseif family == "heavy_2h" then
        mode = "hitreaction"
        reaction = pickEntry(MELEE_HEAVY_REACTIONS, options) or "HeadTop"
        stagger = false
        hitForce = clamp((0.78 + (pushBack or 0.85) * 0.65) * strengthMult, 0.90, 1.65)
        staggerTimeMod = staggerTimeMod or clamp((pushBack or 0.85) * 1.25, 0.85, 1.55)
        local kdChance = clamp(
            0.18 + math.max(0, knockdownMod - 1.0) * 0.20
                + (isCrit and 0.34 or 0) + (isBehind and 0.15 or 0),
            0.14,
            0.88
        )
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 1050 or 720
    elseif family == "twohanded" then
        mode = "hitreaction"
        reaction = pickEntry(MELEE_STANDARD_REACTIONS, options) or "HeadLeft"
        stagger = false
        hitForce = clamp((0.62 + (pushBack or 0.65) * 0.60) * strengthMult, 0.68, 1.40)
        staggerTimeMod = staggerTimeMod or clamp((pushBack or 0.65) * 1.15, 0.70, 1.40)
        local kdChance = clamp(
            0.12 + math.max(0, knockdownMod - 1.0) * 0.18
                + (isCrit and 0.28 or 0) + (isBehind and 0.14 or 0),
            0.08,
            0.72
        )
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 980 or 660
    elseif family == "onehanded" then
        mode = "hitreaction"
        reaction = pickEntry(MELEE_STANDARD_REACTIONS, options) or "HeadLeft"
        stagger = false
        hitForce = clamp((0.46 + (pushBack or 0.50) * 0.60) * strengthMult, 0.45, 1.25)
        staggerTimeMod = staggerTimeMod or clamp((pushBack or 0.50) * 1.05, 0.55, 1.25)
        local kdChance = clamp(
            0.06 + math.max(0, knockdownMod - 1.0) * 0.16
                + (isCrit and 0.26 or 0) + (isBehind and 0.12 or 0),
            0.04,
            0.62
        )
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 920 or 600
    elseif family == "shotgun" then
        mode = "hitreaction"
        reaction = resolveShotReaction(isBehind, attackPosition, isCrit, hit.partId, options)
        stagger = false
        hitForce = clamp(0.95 + (pushBack or 0.80) * 0.45, 0.90, 1.60)
        staggerTimeMod = 1.15
        local kdChance = clamp(
            0.35 + math.max(0, knockdownMod - 1.0) * 0.18 + (isCrit and 0.25 or 0),
            0.30,
            0.80
        )
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 960 or 580
    elseif family == "rifle" then
        mode = "hitreaction"
        reaction = resolveShotReaction(isBehind, attackPosition, isCrit, hit.partId, options)
        stagger = false
        hitForce = clamp(0.68 + (pushBack or 0.50) * 0.35, 0.62, 1.25)
        staggerTimeMod = 0.85
        local kdChance = clamp(0.08 + (isCrit and 0.24 or 0), 0.06, 0.45)
        knockdown = (not onFloor) and (props.alwaysKnockdown or randomUnit(options) < kdChance)
        settleMs = knockdown and 880 or 480
    else
        -- handgun / generic ranged
        mode = "hitreaction"
        reaction = resolveShotReaction(isBehind, attackPosition, isCrit, hit.partId, options)
        stagger = false
        hitForce = clamp(0.42 + (pushBack or 0.30) * 0.30, 0.38, 0.85)
        staggerTimeMod = 0.60
        knockdown = (not onFloor) and (props.alwaysKnockdown or (isCrit and randomUnit(options) < 0.22))
        settleMs = knockdown and 820 or 420
    end

    if reaction ~= nil and Internal.NormalizeHitReaction then
        reaction = Internal.NormalizeHitReaction(reaction, nil)
    end
    if reaction ~= nil and knockdown == true and Internal.EnsureKnockdownCompatibleReaction then
        reaction, knockdown = Internal.EnsureKnockdownCompatibleReaction(
            reaction,
            knockdown,
            attackPosition
        )
    end
    if reaction == nil then
        mode = "stagger"
        stagger = true
    end
    if not props.isRanged
        and attackerRecord
        and PNC.Stamina and type(PNC.Stamina.GetCombatModifiers) == "function"
    then
        local staminaMods = PNC.Stamina.GetCombatModifiers(attackerRecord)
        hitForce = hitForce * (tonumber(staminaMods and staminaMods.hitForceMult) or 1.0)
    end
    if Internal.ClampSafeHitForce then
        hitForce = Internal.ClampSafeHitForce(hitForce, 0.75)
    end
    if Internal.NormalizePlayerAttackPosition then
        attackPosition = Internal.NormalizePlayerAttackPosition(
            attackPosition,
            isBehind,
            stagger == true and knockdown == true
        )
    end

    return {
        kind = props.isRanged and "ranged" or (family == "shove" and "shove" or "melee"),
        weaponFamily = family,
        mode = mode,
        hitReaction = reaction,
        hitForce = hitForce,
        staggerTimeMod = staggerTimeMod,
        stagger = stagger == true,
        knockdown = knockdown == true,
        critical = isCrit == true,
        hitFromBehind = isBehind == true,
        playerAttackPosition = attackPosition,
        pushDistance = pushDistance,
        pushDurationMs = pushDurationMs,
        durationMs = durationMs,
        stepDistance = stepDistance,
        settleMs = settleMs,
        partId = hit.partId,
        woundType = hit.woundType,
    }
end

return ZombieReaction
