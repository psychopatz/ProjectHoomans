-- Derived stamina state, trait/wound/rest multipliers, encumbrance strain, and sync helpers.

PNC = PNC or {}
PNC.Stamina = PNC.Stamina or {}
local Stamina = PNC.Stamina
Stamina.Internal = Stamina.Internal or {}
local Internal = Stamina.Internal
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

local STAMINA_SYNC_MIN_INTERVAL_MS = 250
local STAMINA_SYNC_BUCKETS = 20 -- 5% quantized nameplate steps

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
    if PNC.PlayerNeedsModel and type(PNC.PlayerNeedsModel.HasTrait) == "function"
        and PNC.PlayerNeedsModel.HasTrait(record, traitName) == true
    then
        return true
    end
    if PNC.NPCTraits and type(PNC.NPCTraits.HasTrait) == "function"
        and PNC.NPCTraits.HasTrait(record, traitName) == true
    then
        return true
    end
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

local function resolveTraitDrainMultiplier(record, encumbranceRatio)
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
    if recordHasTrait(record, "pnc_glass_jaw") then
        mult = mult * 1.20
    end
    if recordHasTrait(record, "pnc_bad_back") and (tonumber(encumbranceRatio) or 0) >= 0.75 then
        mult = mult * 1.15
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
    local traitDrainMult = resolveTraitDrainMultiplier(record, encumbrance and encumbrance.ratio or 0)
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

Internal.Clamp = clamp
Internal.IsAuthority = isAuthority
Internal.ResolveRestRecoveryMultiplier = resolveRestRecoveryMultiplier
Internal.EnsureState = ensureState
Internal.ApplySevereEncumbranceDamage = applySevereEncumbranceDamage
Internal.RatioFor = ratioFor
Internal.MaybeQueueStaminaSync = maybeQueueStaminaSync
Internal.UpdateState = updateState
