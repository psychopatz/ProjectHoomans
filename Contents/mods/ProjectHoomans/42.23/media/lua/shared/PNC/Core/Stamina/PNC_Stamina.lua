PNC = PNC or {}
PNC.Stamina = PNC.Stamina or {}

local Stamina = PNC.Stamina
local Core = PNC.Core
local Const = PNC.Const
local Skills = PNC.Skills

require "PNC/Core/Stamina/PNC_Stamina_State"
local Internal = Stamina.Internal
local clamp = Internal.Clamp
local isAuthority = Internal.IsAuthority
local resolveRestRecoveryMultiplier = Internal.ResolveRestRecoveryMultiplier
local ensureState = Internal.EnsureState
local applySevereEncumbranceDamage = Internal.ApplySevereEncumbranceDamage
local ratioFor = Internal.RatioFor
local maybeQueueStaminaSync = Internal.MaybeQueueStaminaSync
local updateState = Internal.UpdateState

-- Zero-allocation immutable combat modifier tiers keyed by stamina state.
local COMBAT_MOD_FRESH = { damageMult = 1.00, cooldownMult = 1.00, hitForceMult = 1.00 }
local COMBAT_MOD_WORKING = { damageMult = 0.92, cooldownMult = 1.05, hitForceMult = 0.94 }
local COMBAT_MOD_WINDED = { damageMult = 0.78, cooldownMult = 1.15, hitForceMult = 0.80 }
local COMBAT_MOD_EXHAUSTED = { damageMult = 0.58, cooldownMult = 1.30, hitForceMult = 0.60 }

local MAX_DRAIN_STEP_SECONDS = 2.0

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
