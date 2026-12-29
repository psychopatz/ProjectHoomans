-- Pure NPC trait effect composition reusing Core ActorTraits.PeekDefinition
-- and LRU-cached AggregateModifiers (zero full-catalog scans, zero hot closures).
-- Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.NPCTraitEffects = PNC.NPCTraitEffects or {}

local Effects = PNC.NPCTraitEffects
local Traits = PNC.NPCTraits

local function getCoreTraits()
    return PsychopatzCore and PsychopatzCore.ActorTraits or nil
end

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge or value == -math.huge then
        return fallback
    end
    return value
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function copy(value)
    local output = {}
    for key, item in pairs(value or {}) do
        output[key] = type(item) == "table" and copy(item) or item
    end
    return output
end

local function selectedTraits(source)
    if type(source) ~= "table" then return {} end
    if source.npcTraits ~= nil or source.dynamicTraits ~= nil then
        return Traits.Collect(source)
    end
    return Traits.ResolveSet(source)
end

local function activeIDs(source)
    local selected = selectedTraits(source)
    local ids = {}
    for id, enabled in pairs(selected) do
        if enabled == true then ids[#ids + 1] = id end
    end
    return ids, selected
end

local function peekDefinition(id)
    local def = Traits and type(Traits.PeekDefinition) == "function" and Traits.PeekDefinition(id) or nil
    if def then return def end
    local ct = getCoreTraits()
    if ct and type(ct.PeekDefinition) == "function" then
        return ct.PeekDefinition(id)
    end
    return Traits and Traits.Definitions and Traits.Definitions[id] or nil
end

local function multiply(current, value)
    return current * (finite(value, 1) or 1)
end

local function clampMultiplier(value)
    return clamp(value, 0.10, 3.00)
end

local function traitCacheKey(source)
    local revision = tonumber(Traits and Traits.Revision) or 0
    if type(source) ~= "table"
        or (source.npcTraits == nil and source.dynamicTraits == nil)
    then
        return nil
    end
    local npcFP = source.npcTraitFingerprint
    if npcFP == nil and Traits and Traits.Fingerprint then
        npcFP = Traits.Fingerprint(source.npcTraits or {})
    end
    local dynFP = source.dynamicTraitFingerprint
    if dynFP == nil and Traits and Traits.Fingerprint then
        dynFP = Traits.Fingerprint(source.dynamicTraits or {})
    end
    return tostring(revision) .. ":" .. tostring(npcFP or "") .. ":" .. tostring(dynFP or "")
end

-- Aggregates personality deltas onto the 0..1 scale via Core's cached AggregateModifiers.
local function aggregatePersonalityUnit(ids)
    local out = {}
    if #ids == 0 then return out end
    local ct = getCoreTraits()
    if ct and type(ct.AggregateModifiers) == "function" then
        local agg = ct.AggregateModifiers(ids, "personality")
        for field, val in pairs(agg) do
            local n = finite(val, 0) or 0
            out[field] = (math.abs(n) > 1.0) and (n / 100.0) or n
        end
        return out
    end
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local pers = def and def.effects and def.effects.personality or nil
        if type(pers) == "table" then
            for field, val in pairs(pers) do
                local n = finite(val, 0) or 0
                if math.abs(n) > 1.0 then n = n / 100.0 end
                out[field] = (out[field] or 0) + n
            end
        end
    end
    return out
end

local Internal = {
    Traits = Traits,
    finite = finite,
    clamp = clamp,
    clampMultiplier = clampMultiplier,
    traitCacheKey = traitCacheKey,
    activeIDs = activeIDs,
    peekDefinition = peekDefinition,
    aggregatePersonalityUnit = aggregatePersonalityUnit,
}

local attachCombat = require "PNC/Core/Traits/PNC_NPCTraitEffects_Combat"
if type(attachCombat) == "function" then attachCombat(Effects, Internal) end

function Effects.GetTraitSet(source)
    return selectedTraits(source)
end

function Effects.GetFingerprint(source)
    return Traits.Fingerprint(selectedTraits(source))
end

function Effects.GetNeedRateMultiplier(record, needType, state, activity)
    local value = 1
    local sleeping = tostring(activity or "") == "sleeping"
    local need = tostring(needType or "")
    local fatigue = finite(state and state.fatigue, 0) or 0
    local ids = activeIDs(record)
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local effect = def and def.effects and def.effects.needs and def.effects.needs[need] or nil
        if effect then
            local threshold = finite(effect.threshold, nil)
            if threshold == nil or fatigue >= threshold then
                local mult = sleeping and effect.sleepingMultiplier or effect.awakeMultiplier
                if mult ~= nil then value = multiply(value, mult) end
            end
        end
    end
    return clampMultiplier(value)
end

function Effects.GetConditionRateMultiplier(record, condition, rate)
    local value = 1
    local key = tostring(condition or "")
    local positive = (finite(rate, 0) or 0) > 0
    local ids = activeIDs(record)
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local effect = def and def.effects and def.effects.conditions and def.effects.conditions[key] or nil
        if effect then
            value = multiply(value, positive and effect.positiveMultiplier or effect.negativeMultiplier)
        end
    end
    return clampMultiplier(value)
end

function Effects.ResolveSleepPolicy(record, base)
    local policy = {
        actionable = finite(base and base.actionable, 0.70),
        critical = finite(base and base.critical, 0.80),
        completion = finite(base and base.completion, 0.12),
        recoveryPerGameHour = finite(base and base.recoveryPerGameHour, 0.45),
    }
    local actM, critM, compM, recM = 1, 1, 1, 1
    local ids = activeIDs(record)
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local effect = def and def.effects and def.effects.needs and def.effects.needs.sleepPolicy or nil
        if effect then
            actM = multiply(actM, effect.actionThresholdMultiplier)
            critM = multiply(critM, effect.criticalThresholdMultiplier)
            compM = multiply(compM, effect.wakeThresholdMultiplier)
            recM = multiply(recM, effect.recoveryMultiplier)
        end
    end
    policy.actionable = clamp(policy.actionable * actM, 0, 1)
    policy.critical = clamp(policy.critical * critM, 0, 1)
    policy.completion = clamp(policy.completion * compM, 0, 1)
    policy.recoveryPerGameHour = math.max(0, policy.recoveryPerGameHour * recM)
    return policy
end

function Effects.GetBehaviorModifier(record, behaviorID)
    local key = tostring(behaviorID or "")
    local ids = activeIDs(record)
    if #ids == 0 then return 0 end
    local ct = getCoreTraits()
    if ct and type(ct.AggregateModifiers) == "function" then
        local agg = ct.AggregateModifiers(ids, "behavior")
        return finite(agg[key], 0) or 0
    end
    local total = 0
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local beh = def and def.effects and def.effects.behavior or nil
        if beh then total = total + (finite(beh[key], 0) or 0) end
    end
    return total
end

function Effects.ApplyPersonality(profile, source)
    local output = copy(profile)
    if type(output) ~= "table" then output = {} end
    local ids = activeIDs(source)
    local pDeltas = aggregatePersonalityUnit(ids)
    for field, delta in pairs(pDeltas) do
        output[field] = clamp((finite(output[field], 0.5) or 0.5) + (finite(delta, 0) or 0), 0, 1)
    end

    local categoryBiases = {}
    for i = 1, #ids do
        local def = peekDefinition(ids[i])
        local biasesByCat = def and def.effects and def.effects.categoryBiases or nil
        if type(biasesByCat) == "table" then
            for category, biases in pairs(biasesByCat) do
                categoryBiases[category] = categoryBiases[category] or {}
                for candidate, value in pairs(biases) do
                    categoryBiases[category][candidate] =
                        (categoryBiases[category][candidate] or 0) + (finite(value, 0) or 0)
                end
            end
        end
    end
    for category, biases in pairs(categoryBiases) do
        local best, bestValue = output[category], 0
        for candidate, value in pairs(biases) do
            if value > bestValue then best, bestValue = candidate, value end
        end
        if bestValue >= 1 and best ~= nil then output[category] = best end
    end
    return output
end

return Effects
