PNC = PNC or {}
PNC.Stamina = PNC.Stamina or {}

local Stamina = PNC.Stamina
local Core = PNC.Core
local Const = PNC.Const
local Skills = PNC.Skills

local MAX_STAMINA_SKILLS = {
    "Axe",
    "LongBlade",
    "LongBlunt",
    "ShortBlade",
    "ShortBlunt",
    "Spear",
    "Aiming",
}

-- Zero-allocation immutable combat modifier tiers keyed by stamina state.
local COMBAT_MOD_FRESH = { damageMult = 1.00, cooldownMult = 1.00, hitForceMult = 1.00 }
local COMBAT_MOD_WORKING = { damageMult = 0.92, cooldownMult = 1.05, hitForceMult = 0.94 }
local COMBAT_MOD_WINDED = { damageMult = 0.78, cooldownMult = 1.15, hitForceMult = 0.80 }
local COMBAT_MOD_EXHAUSTED = { damageMult = 0.58, cooldownMult = 1.30, hitForceMult = 0.60 }

local STAMINA_SYNC_MIN_INTERVAL_MS = 250
local STAMINA_SYNC_BUCKETS = 20 -- 5% quantized nameplate steps
local MAX_DRAIN_STEP_SECONDS = 2.0

local function clamp(value, minValue, maxValue)
    local numeric = tonumber(value) or minValue
    if numeric < minValue then
        return minValue
    end
    if numeric > maxValue then
        return maxValue
    end
    return numeric
end

local function isAuthority()
    return not Core
        or type(Core.IsAuthority) ~= "function"
        or Core.IsAuthority() == true
end

local function recordHasTrait(record, traitName)
    local traits = record and record.traits or nil
    if type(traits) ~= "table" then return false end
    if traits[traitName] == true then return true end
    local lower = string.lower(traitName)
    if traits[lower] == true then return true end
    for i = 1, #traits do
        local entry = traits[i]
        if entry == traitName or string.lower(tostring(entry or "")) == lower then
            return true
        end
    end
    return false
end

local function tableHasEntries(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do
        return true
    end
    return false
end

local function resolveTraitDrainMultiplier(record)
    local traits = record and record.traits or nil
    if not tableHasEntries(traits) then
        return 1.0
    end
    local mult = 1.0
    if recordHasTrait(record, "Athletic") or recordHasTrait(record, "Fit") then
        mult = mult * 0.82
    elseif recordHasTrait(record, "OutOfShape") or recordHasTrait(record, "Unfit") then
        mult = mult * 1.20
    end
    if recordHasTrait(record, "Overweight") or recordHasTrait(record, "Obese") then
        mult = mult * 1.25
    end
    if recordHasTrait(record, "Asthmatic") then
        mult = mult * 1.30
    end
    return mult
end

-- Zero-allocation check for active torso breathing-core wounds or trauma
-- (mirrors PNC_NPCWounds_PartCatalog.lua torso.staminaPenalty = 0.25).
local function hasTorsoBreathingImpairment(record)
    local body = record and record.bodyHealth or nil
    if type(body) ~= "table" then return false end
    local wounds = body.wounds
    if type(wounds) == "table" then
        local u = wounds.Torso_Upper
        if type(u) == "table" and u.dressingHealed ~= true
            and (u.bandaged ~= true or (tonumber(u.damage) or 0) >= 6)
        then
            return true
        end
        local l = wounds.Torso_Lower
        if type(l) == "table" and l.dressingHealed ~= true
            and (l.bandaged ~= true or (tonumber(l.damage) or 0) >= 6)
        then
            return true
        end
    end
    local parts = body.parts
    if type(parts) == "table" then
        local up = parts.Torso_Upper
        if type(up) == "table" then
            local ratio = (tonumber(up.current) or 100) / math.max(1, tonumber(up.max) or 100)
            if ratio <= 0.65 then return true end
        end
        local lo = parts.Torso_Lower
        if type(lo) == "table" then
            local ratio = (tonumber(lo.current) or 100) / math.max(1, tonumber(lo.max) or 100)
            if ratio <= 0.65 then return true end
        end
    end
    return false
end

local function resolveFatigueRecoveryMultiplier(record)
    local fatigue = tonumber(record and record.needs and record.needs.fatigue) or 0
    if fatigue <= 0 then return 1.0 end
    return clamp(1.0 - (clamp(fatigue, 0, 1) * 0.70), 0.25, 1.0)
end

local function resolveRestRecoveryMultiplier(record, zombie)
    local rt = record and record.runtime or nil
    if rt then
        local act = rt.facilityActivity
        if type(act) == "table" then
            if act.phase == "SLEEPING" or act.sleepSurfaceEntered == true then
                return 2.8
            end
            if act.phase == "SEATED" or act.seatEntered == true then
                return 2.0
            end
        end
        local ramb = rt.roamAmbient
        if type(ramb) == "table" and ramb.phase == "SLEEPING" then
            return 2.8
        end
        local rseat = rt.roamingSeat
        if type(rseat) == "table"
            and (rseat.phase == "SEATED" or rseat.seatEntered == true)
        then
            return 2.0
        end
        if rt.vehicleSeat ~= nil or rt.inVehicle == true then
            return 2.0
        end
    end
    if zombie and type(zombie.getVehicle) == "function" and zombie:getVehicle() ~= nil then
        return 2.0
    end
    return 1.0
end

local function ensureState(record, nowOverride)
    local averageCombat
    local endurance
    local strength
    local resolvedMax
    local effectiveMax
    local encumbrance
    local previousBaseMax
    local current
    local runtime
    local derivedCache
    local inventoryRevision
    local now
    if type(record) ~= "table" then
        return nil
    end
    now = tonumber(nowOverride) or Core.Now()
    record.runtime = record.runtime or {}
    runtime = record.runtime
    inventoryRevision = tonumber(
        record.inventory and record.inventory.revision
    ) or 0
    derivedCache = runtime.staminaDerivedCache
    if derivedCache
        and inventoryRevision == derivedCache.inventoryRevision
        and now < derivedCache.refreshAt
    then
        local existing = record.stamina
        if type(existing) == "table" and existing.max == derivedCache.max
            and existing.current ~= nil
        then
            if existing.current > derivedCache.max then
                existing.current = derivedCache.max
            elseif existing.current < 0 then
                existing.current = 0
            end
            return existing
        end
        if type(existing) ~= "table" then
            existing = {}
            record.stamina = existing
        end
        -- Derived values are immutable until the inventory revision or the
        -- refresh deadline changes. Do not rewrite the whole stamina table on
        -- every hot combat tick; besides the allocations, those assignments
        -- used to dominate large-follower captures.
        existing.baseMax = existing.baseMax or derivedCache.baseMax
        existing.max = existing.max or derivedCache.max
        existing.encumbranceLevel = existing.encumbranceLevel
            or derivedCache.encumbranceLevel
        existing.encumbranceRatio = existing.encumbranceRatio
            or derivedCache.encumbranceRatio
        existing.encumbranceDrainMultiplier =
            existing.encumbranceDrainMultiplier
            or derivedCache.encumbranceDrainMultiplier
        existing.encumbranceRecoveryMultiplier =
            existing.encumbranceRecoveryMultiplier
            or derivedCache.encumbranceRecoveryMultiplier
        existing.current = clamp(
            tonumber(existing.current) or tonumber(derivedCache.max) or 100,
            0,
            tonumber(derivedCache.max) or 100
        )
        existing.state = existing.state or "fresh"
        existing.visibleUntil = tonumber(existing.visibleUntil) or 0
        existing.lastUpdatedAt = tonumber(existing.lastUpdatedAt) or now
        return existing
    end
    averageCombat = Skills.GetAverage(record, MAX_STAMINA_SKILLS)
    endurance = Skills.GetLevel(record, "Fitness")
    strength = Skills.GetLevel(record, "Strength")
    resolvedMax = math.floor(
        (tonumber(Const and Const.STAMINA_BASE_MAX) or 130)
            + ((averageCombat + endurance + strength) * 2.5)
    )
    encumbrance = PNC.Inventory
        and PNC.Inventory.GetEncumbranceState
        and PNC.Inventory.GetEncumbranceState(record)
        or nil
    local torsoImpaired = hasTorsoBreathingImpairment(record)
    local torsoMaxMult = torsoImpaired and 0.85 or 1.0
    local torsoRecoveryMult = torsoImpaired and 0.75 or 1.0
    local fatigueRecoveryMult = resolveFatigueRecoveryMultiplier(record)
    local traitDrainMult = resolveTraitDrainMultiplier(record)
    local fitnessRecoveryMult = 1.0 + (clamp(endurance, 0, 10) / 10) * 0.25

    effectiveMax = math.max(1, math.floor(resolvedMax
        * (tonumber(encumbrance and encumbrance.staminaMultiplier) or 1)
        * torsoMaxMult))
    if type(record.stamina) ~= "table" then
        record.stamina = {}
    end
    previousBaseMax = tonumber(record.stamina.baseMax)
    current = tonumber(record.stamina.current)
    if current == nil then
        current = effectiveMax
    elseif previousBaseMax and previousBaseMax > 0 and previousBaseMax ~= resolvedMax then
        current = current * (resolvedMax / previousBaseMax)
    end
    record.stamina.baseMax = resolvedMax
    record.stamina.max = effectiveMax
    record.stamina.current = clamp(current, 0, effectiveMax)
    record.stamina.encumbranceLevel = encumbrance and encumbrance.level or "normal"
    record.stamina.encumbranceRatio = encumbrance and encumbrance.ratio or 0
    record.stamina.encumbranceDrainMultiplier =
        encumbrance and encumbrance.drainMultiplier or 1
    record.stamina.encumbranceRecoveryMultiplier =
        encumbrance and encumbrance.recoveryMultiplier or 1
    record.stamina.state = record.stamina.state or "fresh"
    record.stamina.visibleUntil = tonumber(record.stamina.visibleUntil) or 0
    record.stamina.lastUpdatedAt =
        tonumber(record.stamina.lastUpdatedAt) or now

    local cache = derivedCache
    if type(cache) ~= "table" then
        cache = {}
        runtime.staminaDerivedCache = cache
    end
    cache.inventoryRevision = tonumber(
        record.inventory and record.inventory.revision
    ) or inventoryRevision
    cache.refreshAt = now + math.max(
        250,
        tonumber(Const.STAMINA_DERIVED_REFRESH_MS) or 1000
    )
    cache.baseMax = record.stamina.baseMax
    cache.max = record.stamina.max
    cache.encumbranceLevel = record.stamina.encumbranceLevel
    cache.encumbranceRatio = record.stamina.encumbranceRatio
    cache.encumbranceDrainMultiplier = record.stamina.encumbranceDrainMultiplier
    cache.encumbranceRecoveryMultiplier = record.stamina.encumbranceRecoveryMultiplier
    cache.fitness = clamp(endurance, 0, 10)
    cache.strength = clamp(strength, 0, 10)
    cache.traitDrainMult = traitDrainMult
    cache.torsoImpaired = torsoImpaired
    cache.torsoRecoveryMult = torsoRecoveryMult
    cache.fatigueRecoveryMult = fatigueRecoveryMult
    cache.fitnessRecoveryMult = fitnessRecoveryMult
    return record.stamina
end

local function applySevereEncumbranceDamage(record, zombie, now)
    local stamina = record and record.stamina or nil
    local runtime
    local lastDamageAt
    local interval
    if not stamina
        or (tonumber(stamina.encumbranceRatio) or 0)
            < (tonumber(Const.ENCUMBRANCE_SEVERE_RATIO) or 1.75)
    then
        if record and record.runtime then
            record.runtime.lastEncumbranceDamageAt = nil
        end
        return false
    end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    lastDamageAt = tonumber(runtime.lastEncumbranceDamageAt)
    interval = tonumber(Const.ENCUMBRANCE_DAMAGE_INTERVAL_MS) or 5000
    if not lastDamageAt then
        runtime.lastEncumbranceDamageAt = now
        return false
    end
    if now - lastDamageAt < interval then return false end
    runtime.lastEncumbranceDamageAt = now
    if PNC.Health and PNC.Health.ApplyStrainDamage then
        return PNC.Health.ApplyStrainDamage(
            record,
            zombie,
            tonumber(Const.ENCUMBRANCE_DAMAGE_AMOUNT) or 1,
            tonumber(Const.ENCUMBRANCE_DAMAGE_FLOOR_RATIO) or 0.75,
            "severe_encumbrance"
        )
    end
    return false
end

local function ratioFor(stamina)
    if not stamina then
        return 1
    end
    return clamp(
        (tonumber(stamina.current) or tonumber(stamina.max) or 1)
            / math.max(1, tonumber(stamina.max) or 1),
        0,
        1
    )
end

local function maybeQueueStaminaSync(record, stamina, now, stateChanged)
    if not record or not stamina or not isAuthority() then
        return false
    end
    local runtime = record.runtime
    if type(runtime) ~= "table" then return false end
    local ratio = ratioFor(stamina)
    local bucket = math.floor(ratio * STAMINA_SYNC_BUCKETS + 0.5)
    local lastBucket = runtime._lastSyncedStaminaBucket
    if not stateChanged and lastBucket == bucket then
        return false
    end
    local lastSyncAt = tonumber(runtime._lastStaminaSyncAt) or 0
    if not stateChanged and lastBucket ~= nil
        and (now - lastSyncAt) < STAMINA_SYNC_MIN_INTERVAL_MS
    then
        return false
    end
    runtime._lastSyncedStaminaBucket = bucket
    runtime._lastStaminaSyncAt = now
    if PNC.Network and type(PNC.Network.QueueStaminaDelta) == "function" then
        PNC.Network.QueueStaminaDelta(record)
    elseif runtime.forceSyncEvent == nil then
        runtime.forceSyncEvent = "health_wounds"
    end
    return true
end

function Stamina.InvalidateDerivedCache(record)
    local cache = type(record) == "table" and record.runtime
        and record.runtime.staminaDerivedCache or nil
    if type(cache) == "table" then
        cache.refreshAt = 0
        return true
    end
    return false
end

local function updateState(record, stamina, now)
    local ratio
    stamina = stamina or ensureState(record, now)
    if not stamina then
        return nil, false
    end
    local prevState = stamina.state
    ratio = ratioFor(stamina)
    if ratio <= 0.15 then
        stamina.state = "exhausted"
    elseif ratio <= 0.4 then
        stamina.state = "winded"
    elseif ratio <= 0.7 then
        stamina.state = "working"
    else
        stamina.state = "fresh"
    end
    local changed = prevState ~= nil and stamina.state ~= prevState
    if changed then
        if PNC.Registry and PNC.Registry.MarkDirty then
            PNC.Registry.MarkDirty(record, "stamina")
        end
        if stamina.state == "exhausted"
            or (stamina.state == "winded" and prevState ~= "exhausted")
        then
            local callouts = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts
            if callouts and type(callouts.OnStaminaFatigue) == "function"
                and isAuthority()
            then
                pcall(callouts.OnStaminaFatigue, record, stamina.state, now or (Core and Core.Now and Core.Now()))
            end
        end
    end
    return stamina, changed
end

function Stamina.GetRatio(record)
    local stamina = ensureState(record)
    return ratioFor(stamina)
end

-- Zero-allocation cached combat degradation lookup used by melee damage,
-- swing cooldown, and hitForce resolution.
function Stamina.GetCombatModifiers(record)
    if type(record) ~= "table" then
        return COMBAT_MOD_FRESH
    end
    local stamina = record.stamina
    local state = type(stamina) == "table" and stamina.state or nil
    if state == "fresh" then return COMBAT_MOD_FRESH end
    if state == "working" then return COMBAT_MOD_WORKING end
    if state == "winded" then return COMBAT_MOD_WINDED end
    if state == "exhausted" then return COMBAT_MOD_EXHAUSTED end
    local ratio = type(stamina) == "table" and ratioFor(stamina) or 1
    if ratio <= 0.15 then return COMBAT_MOD_EXHAUSTED end
    if ratio <= 0.40 then return COMBAT_MOD_WINDED end
    if ratio <= 0.70 then return COMBAT_MOD_WORKING end
    return COMBAT_MOD_FRESH
end

local function readWeaponExertionMultiplier(weaponItem)
    if not weaponItem then return 1.0 end
    local weight = nil
    if type(weaponItem.getActualWeight) == "function" then
        weight = tonumber(weaponItem:getActualWeight())
    elseif type(weaponItem.getWeight) == "function" then
        weight = tonumber(weaponItem:getWeight())
    end
    local weightMult = 1.0
    if weight ~= nil and weight > 0 then
        -- 1.5 kg (machete/crowbar) => 1.00x; 0.4 kg knife => 0.67x; 3.5 kg sledge => 1.55x.
        weightMult = clamp(0.55 + (clamp(weight, 0.4, 3.5) * 0.30), 0.65, 1.55)
    end
    local endMod = 1.0
    if type(weaponItem.getEnduranceMod) == "function" then
        local raw = tonumber(weaponItem:getEnduranceMod())
        if raw ~= nil and raw > 0 then
            endMod = clamp(raw, 0.50, 2.00)
        end
    end
    return clamp(weightMult * endMod, 0.50, 2.20)
end

function Stamina.GetAttackDrain(record, attackType, skillID, weaponItem)
    local kind = tostring(attackType or "")
    local baseCost
    local skillLevel
    local normalized
    if kind == "ranged" then
        baseCost = tonumber(Const.STAMINA_RANGED_COST) or 0.75
    elseif kind == "downed_shove" then
        baseCost = tonumber(Const.STAMINA_DOWNED_SHOVE_COST) or 6
    else
        baseCost = tonumber(Const.STAMINA_MELEE_COST) or 12
    end
    skillLevel = Skills and Skills.GetLevel
        and Skills.GetLevel(record, skillID or "Strength") or 0
    normalized = clamp(skillLevel / 10, 0, 1)
    local floorDrain = kind == "ranged" and 0.25 or 1
    local drain = math.max(floorDrain, baseCost * (1 - (normalized * 0.65)))
    if kind ~= "ranged" and kind ~= "downed_shove" then
        if weaponItem ~= nil then
            drain = drain * readWeaponExertionMultiplier(weaponItem)
        end
        if PNC.Equipment and PNC.Equipment.IsUsingTwoHandedOneHanded
            and PNC.Equipment.IsUsingTwoHandedOneHanded(record, weaponItem)
        then
            drain = drain * 1.75
        end
    end
    if kind ~= "ranged"
        and PNC.Mood and PNC.Mood.GetCombatModifiers
    then
        local moodMods = PNC.Mood.GetCombatModifiers(record)
        drain = drain * (tonumber(moodMods and moodMods.staminaDrainMultiplier) or 1.0)
    end
    local cache = record and record.runtime and record.runtime.staminaDerivedCache or nil
    if cache and cache.traitDrainMult and kind ~= "ranged" then
        drain = drain * cache.traitDrainMult
    end
    return math.max(kind == "ranged" and 0.25 or 0.5, drain)
end

function Stamina.CanSpendAttack(record, attackType, skillID, weaponItem)
    local stamina = ensureState(record)
    local drain
    if not stamina then
        return false
    end
    drain = Stamina.GetAttackDrain(record, attackType, skillID, weaponItem)
    return (tonumber(stamina.current) or 0)
        >= math.min(drain, tonumber(Const.STAMINA_ATTACK_MIN_RESERVE) or 10)
end

-- Single unified authority exertion pipeline for offensive attacks, whiffs,
-- per-damage-roll defensive evades/parry shoves, and fence/window vaults.
function Stamina.SpendAction(record, actionKind, opts)
    if not isAuthority() then
        return false, 0
    end
    opts = type(opts) == "table" and opts or nil
    local now = tonumber(opts and opts.now) or Core.Now()
    local stamina = ensureState(record, now)
    if not stamina then
        return false, 0
    end
    local kind = tostring(actionKind or "melee")
    local cache = record.runtime and record.runtime.staminaDerivedCache or nil
    local fitness = cache and tonumber(cache.fitness)
        or (Skills and Skills.GetLevel and clamp(Skills.GetLevel(record, "Fitness"), 0, 10) or 0)
    local strength = cache and tonumber(cache.strength)
        or (Skills and Skills.GetLevel and clamp(Skills.GetLevel(record, "Strength"), 0, 10) or 0)
    local traitMult = cache and tonumber(cache.traitDrainMult) or 1.0
    local drain = 0
    local regenBlockMs = 0

    if kind == "defend_evade" or kind == "defend_shove" then
        local nearbyCount = math.max(1, math.floor(tonumber(opts and opts.nearbyCount) or 1))
        local crowdMult = 1.0 + math.min(6, math.max(0, nearbyCount - 1)) * 0.22
        local side = string.lower(tostring(opts and opts.attackSide or "front"))
        local behindMult = (side == "behind" or side == "back") and 1.30 or 1.0
        if kind == "defend_shove" then
            local mitigation = 1.0 - ((fitness * 0.30 + strength * 0.15) / 10)
            drain = clamp(6.5 * crowdMult * behindMult * mitigation * traitMult, 2.5, 18.0)
            regenBlockMs = 900
        else
            local mitigation = 1.0 - ((fitness / 10) * 0.45)
            drain = clamp(4.0 * crowdMult * behindMult * mitigation * traitMult, 1.5, 14.0)
            regenBlockMs = 700
        end
    elseif kind == "melee_whiff" then
        drain = Stamina.GetAttackDrain(
            record, "melee", opts and opts.skillID, opts and opts.weaponItem
        ) * 0.50
        regenBlockMs = 500
    elseif kind == "vault_fence" then
        local mitigation = 1.0 - ((fitness / 10) * 0.35)
        drain = clamp(4.5 * mitigation * traitMult, 2.0, 8.5)
        regenBlockMs = 450
    elseif kind == "climb_wall" then
        local encMult = tonumber(stamina.encumbranceDrainMultiplier) or 1
        local mitigation = 1.0 - ((fitness * 0.25 + strength * 0.20) / 10)
        drain = clamp(12.5 * mitigation * encMult * traitMult, 5.0, 24.0)
        regenBlockMs = 1100
    elseif kind == "climb_window" then
        local encMult = tonumber(stamina.encumbranceDrainMultiplier) or 1
        local mitigation = 1.0 - ((fitness / 10) * 0.35)
        drain = clamp(7.5 * mitigation * encMult * traitMult, 3.0, 14.0)
        regenBlockMs = 700
    elseif kind == "exercise" then
        local baseAmount = tonumber(opts and opts.amount) or 3.5
        local mitigation = 1.0 - ((fitness / 10) * 0.25)
        drain = math.max(0.5, baseAmount * mitigation * traitMult)
        regenBlockMs = 1000
    else
        drain = Stamina.GetAttackDrain(
            record, kind, opts and opts.skillID, opts and opts.weaponItem
        )
        if kind ~= "ranged" then
            regenBlockMs = 600
        end
    end

    if opts and tonumber(opts.multiplier) ~= nil then
        drain = math.max(0, drain * tonumber(opts.multiplier))
    end

    stamina.current = clamp(
        (tonumber(stamina.current) or 0) - drain,
        0,
        tonumber(stamina.max) or 100
    )
    stamina.visibleUntil = math.max(
        tonumber(stamina.visibleUntil) or 0,
        now + (tonumber(Const.STAMINA_VISIBLE_MS) or 4000)
    )
    if regenBlockMs > 0 then
        stamina.regenBlockedUntil = math.max(
            tonumber(stamina.regenBlockedUntil) or 0,
            now + regenBlockMs
        )
    end
    local _, stateChanged = updateState(record, stamina, now)
    maybeQueueStaminaSync(record, stamina, now, stateChanged)
    return true, drain
end

function Stamina.SpendAttack(record, attackType, skillID, weaponItem)
    local ok = Stamina.SpendAction(record, attackType, {
        skillID = skillID,
        weaponItem = weaponItem,
    })
    return ok
end

function Stamina.Update(record, zombie, now)
    local stamina
    local lastUpdatedAt
    local elapsed
    local drainElapsed
    local recoverRate
    local runtime
    local moveDrain
    local isDrainingMovement
    local pathing
    local moving
    local severelyEncumbered
    if not record or not isAuthority() then
        return
    end
    now = now or Core.Now()
    runtime = record.runtime
    stamina = record.stamina
    local severeRatio = (Const and Const.ENCUMBRANCE_SEVERE_RATIO) or 1.75
    -- O(1) stationary-idle fast-path: skip ensureState/clamp/tonumber churn
    -- for full-stamina stationary NPCs whose derived cache is still valid.
    if stamina and runtime then
        local cache = runtime.staminaDerivedCache
        if cache and now < cache.refreshAt
            and ((record.inventory and record.inventory.revision) or 0) == cache.inventoryRevision
            and stamina.current and stamina.max
            and stamina.current >= stamina.max
            and (stamina.encumbranceRatio or 0) < severeRatio
        then
            pathing = runtime.pathing
            if not pathing or (pathing.phase ~= "requested" and pathing.phase ~= "active") then
                stamina.lastUpdatedAt = now
                return
            end
        end
    end
    stamina = ensureState(record, now)
    if not stamina then
        return
    end
    runtime = record.runtime
    lastUpdatedAt = stamina.lastUpdatedAt or now
    elapsed = (now - lastUpdatedAt) / 1000
    stamina.lastUpdatedAt = now
    if elapsed <= 0 then
        return
    end

    pathing = runtime and runtime.pathing or nil
    moving = pathing
        and (pathing.phase == "requested" or pathing.phase == "active")
        or false
    severelyEncumbered = (stamina.encumbranceRatio or 0) >= severeRatio
    if not moving
        and stamina.current >= stamina.max
        and not severelyEncumbered
    then
        return
    end

    applySevereEncumbranceDamage(record, zombie, now)

    drainElapsed = math.min(elapsed, MAX_DRAIN_STEP_SECONDS)
    if Stamina.ApplyMovementDrain then
        moveDrain, isDrainingMovement = Stamina.ApplyMovementDrain(
            record, drainElapsed, zombie
        )
    else
        moveDrain, isDrainingMovement = 0, false
    end

    local regenBlocked = now < (tonumber(stamina.regenBlockedUntil) or 0)
    local runningNow = zombie and type(zombie.isRunning) == "function"
        and zombie:isRunning() == true or false

    -- Mutual exclusion: never simultaneously drain and recover on the same
    -- tick. Running, active movement drain, or recent defensive/grapple
    -- exertion suppresses recovery cleanly.
    if isDrainingMovement == true or runningNow or regenBlocked then
        recoverRate = 0
    else
        local restMult = resolveRestRecoveryMultiplier(record, zombie)
        if restMult > 1.0 then
            recoverRate = (tonumber(Const.STAMINA_RECOVERY_IDLE) or 6.5) * restMult
        elseif moving then
            recoverRate = math.max(
                tonumber(Const.STAMINA_RECOVERY_MOVING) or 3.5,
                3.5
            )
        elseif record.health and record.health.state == "incapacitated" then
            recoverRate = tonumber(Const.STAMINA_RECOVERY_DOWNED) or 2.5
        elseif runtime and runtime.target ~= nil then
            recoverRate = tonumber(Const.STAMINA_RECOVERY_COMBAT) or 2.5
        else
            recoverRate = tonumber(Const.STAMINA_RECOVERY_IDLE) or 6.5
        end
        if runtime and (runtime.staminaRecoveryMode == "retreat"
            or runtime.staminaRecoveryMode == "move_recovery")
        then
            if not moving then
                recoverRate = math.max(
                    recoverRate,
                    tonumber(Const.STAMINA_RECOVERY_RETREAT_HOLD)
                        or tonumber(Const.STAMINA_RECOVERY_IDLE)
                        or 9.5
                )
            else
                -- Backing away in recovery walk still catches breath faster
                -- than ordinary travel walking so exhausted retreats converge.
                recoverRate = math.max(
                    recoverRate,
                    tonumber(Const.STAMINA_RECOVERY_RETREAT_WALK)
                        or tonumber(Const.STAMINA_RECOVERY_COMBAT)
                        or 4.5
                )
            end
        end
        local cache = runtime and runtime.staminaDerivedCache or nil
        recoverRate = recoverRate
            * (tonumber(stamina.encumbranceRecoveryMultiplier) or 1)
            * (cache and tonumber(cache.fatigueRecoveryMult) or 1)
            * (cache and tonumber(cache.torsoRecoveryMult) or 1)
            * (cache and tonumber(cache.fitnessRecoveryMult) or 1)
    end

    if recoverRate > 0 then
        local previous = tonumber(stamina.current) or 0
        stamina.current = clamp(
            previous + (recoverRate * elapsed),
            0,
            tonumber(stamina.max) or 100
        )
    end
    local _, stateChanged = updateState(record, stamina, now)
    if moveDrain > 0 or recoverRate > 0 or stateChanged then
        maybeQueueStaminaSync(record, stamina, now, stateChanged)
    end
end

function Stamina.BuildSnapshot(record)
    -- Vitals updates own derived stamina/encumbrance refreshes. Replication is
    -- much more frequent and must not redo skill and inventory resolution for
    -- every recipient payload. Newly created records still initialize here.
    local stamina = record and record.stamina or nil
    if type(stamina) ~= "table" then
        stamina = ensureState(record)
    end
    return {
        current = stamina and stamina.current or 0,
        max = stamina and stamina.max or 100,
        baseMax = stamina and stamina.baseMax or 100,
        state = stamina and stamina.state or "fresh",
        encumbranceLevel = stamina and stamina.encumbranceLevel or "normal",
        encumbranceRatio = stamina and stamina.encumbranceRatio or 0,
        visibleUntil = stamina and stamina.visibleUntil or 0,
    }
end

require "PNC/Core/Stamina/PNC_Stamina_Movement"
