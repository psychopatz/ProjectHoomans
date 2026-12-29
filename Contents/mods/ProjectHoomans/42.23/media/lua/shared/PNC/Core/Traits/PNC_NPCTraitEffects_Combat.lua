-- Firearm and melee modifier composition for PNC.NPCTraitEffects.
-- Reuses Core ActorTraits.PeekDefinition and cached AggregateModifiers("personality")
-- to avoid full-catalog scans and per-call closures. Kahlua2-safe Lua 5.1.

return function(Effects, Internal)
    local Traits = Internal.Traits
    local finite = Internal.finite
    local clamp = Internal.clamp
    local clampMultiplier = Internal.clampMultiplier
    local traitCacheKey = Internal.traitCacheKey
    local activeIDs = Internal.activeIDs
    local peekDefinition = Internal.peekDefinition
    local aggregatePersonalityUnit = Internal.aggregatePersonalityUnit

    local function multiplyField(output, field, value)
        value = finite(value, nil)
        if value ~= nil then output[field] = output[field] * value end
    end

    local function addBias(output, field, value)
        value = finite(value, nil)
        if value ~= nil then output[field] = output[field] + value end
    end

    function Effects.ResolveFirearmModifiers(source)
        local cacheKey = traitCacheKey(source)
        local runtime = type(source) == "table" and source.runtime or nil
        local cached = runtime and runtime.npcFirearmModifiers or nil
        if cached and cacheKey and cached.key == cacheKey then
            return cached.value
        end

        local output = {
            fireRateMultiplier = 1.0,
            aimTimeMultiplier = 1.0,
            hitChanceBias = 0.0,
            pressureAccuracyBias = 0.0,
            confidenceThresholdBias = 0.0,
            traitFingerprint = cacheKey or "",
            registryRevision = tonumber(Traits and Traits.Revision) or 0,
        }
        local ids = activeIDs(source)
        for index = 1, #ids do
            local def = peekDefinition(ids[index])
            local firearm = def and def.effects and def.effects.combat and def.effects.combat.firearm or nil
            if type(firearm) == "table" then
                multiplyField(output, "fireRateMultiplier", firearm.fireRateMultiplier)
                multiplyField(output, "aimTimeMultiplier", firearm.aimTimeMultiplier)
                addBias(output, "hitChanceBias", firearm.hitChanceBias)
                addBias(output, "pressureAccuracyBias", firearm.pressureAccuracyBias)
                addBias(output, "confidenceThresholdBias", firearm.confidenceThresholdBias)
            end
        end

        local pDeltas = aggregatePersonalityUnit(ids)
        local bravery = clamp(0.5 + (finite(pDeltas.bravery, 0) or 0), 0, 1)
        local aggression = clamp(0.5 + (finite(pDeltas.aggression, 0) or 0), 0, 1)

        output.pressureAccuracyBias = output.pressureAccuracyBias + (bravery - 0.5) * 0.10
        output.confidenceThresholdBias = output.confidenceThresholdBias
            - (aggression - 0.5) * 0.06
            - (bravery - 0.5) * 0.04
        output.fireRateMultiplier = clampMultiplier(output.fireRateMultiplier)
        output.aimTimeMultiplier = clampMultiplier(output.aimTimeMultiplier)
        output.hitChanceBias = clamp(output.hitChanceBias, -0.75, 0.75)
        output.pressureAccuracyBias = clamp(output.pressureAccuracyBias, -0.50, 0.50)
        output.confidenceThresholdBias = clamp(output.confidenceThresholdBias, -0.15, 0.15)

        if cacheKey and type(source) == "table" then
            source.runtime = source.runtime or {}
            source.runtime.npcFirearmModifiers = { key = cacheKey, value = output }
        end
        return output
    end

    function Effects.ResolveMeleeModifiers(source)
        local cacheKey = traitCacheKey(source)
        local runtime = type(source) == "table" and source.runtime or nil
        local cached = runtime and runtime.npcMeleeModifiers or nil
        if cached and cacheKey and cached.key == cacheKey then
            return cached.value
        end

        local output = {
            attackRateMultiplier = 1.0,
            windupTimeMultiplier = 1.0,
            hitChanceBias = 0.0,
            pressureAccuracyBias = 0.0,
            traitFingerprint = cacheKey or "",
            registryRevision = tonumber(Traits and Traits.Revision) or 0,
        }
        local ids = activeIDs(source)
        for index = 1, #ids do
            local def = peekDefinition(ids[index])
            local melee = def and def.effects and def.effects.combat and def.effects.combat.melee or nil
            if type(melee) == "table" then
                multiplyField(output, "attackRateMultiplier", melee.attackRateMultiplier)
                multiplyField(output, "windupTimeMultiplier", melee.windupTimeMultiplier)
                addBias(output, "hitChanceBias", melee.hitChanceBias)
                addBias(output, "pressureAccuracyBias", melee.pressureAccuracyBias)
            end
        end

        local pDeltas = aggregatePersonalityUnit(ids)
        local bravery = clamp(0.5 + (finite(pDeltas.bravery, 0) or 0), 0, 1)
        local aggression = clamp(0.5 + (finite(pDeltas.aggression, 0) or 0), 0, 1)

        output.hitChanceBias = output.hitChanceBias + (aggression - 0.5) * 0.04
        output.pressureAccuracyBias = output.pressureAccuracyBias + (bravery - 0.5) * 0.12
        output.attackRateMultiplier = clampMultiplier(output.attackRateMultiplier)
        output.windupTimeMultiplier = clampMultiplier(output.windupTimeMultiplier)
        output.hitChanceBias = clamp(output.hitChanceBias, -0.75, 0.75)
        output.pressureAccuracyBias = clamp(output.pressureAccuracyBias, -0.50, 0.50)

        if cacheKey and type(source) == "table" then
            source.runtime = source.runtime or {}
            source.runtime.npcMeleeModifiers = { key = cacheKey, value = output }
        end
        return output
    end
end
