-- Pure value copy, normalization, and validation helpers for PNC.NPCTraits.
-- Cohesive internal slice loaded by PNC_NPCTraitRegistry.lua.
-- Kahlua2-safe Lua 5.1.

local Validate = {}

local FIREARM_KEYS = {
    "fireRateMultiplier",
    "aimTimeMultiplier",
    "hitChanceBias",
    "pressureAccuracyBias",
    "confidenceThresholdBias",
}

local MELEE_KEYS = {
    "attackRateMultiplier",
    "windupTimeMultiplier",
    "hitChanceBias",
    "pressureAccuracyBias",
}

function Validate.Copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local output = {}
    seen[value] = output
    for key, item in pairs(value) do
        output[Validate.Copy(key, seen)] = Validate.Copy(item, seen)
    end
    return output
end

function Validate.Normalize(value)
    if type(value) ~= "string" then return nil end
    value = string.lower(value)
    if value == "" or string.find(value, "%s") then return nil end
    return value
end

function Validate.ValidFiniteNumber(value)
    local numeric = tonumber(value)
    return numeric ~= nil
        and numeric == numeric
        and numeric ~= math.huge
        and numeric ~= -math.huge
end

function Validate.Generation(Traits, definition, id)
    local generation = definition and definition.generation
    if generation == nil then return true end
    if type(generation) ~= "table" then
        return false, "invalid_generation:" .. id
    end
    local group = Validate.Normalize(generation.group)
    if not group then
        return false, "generation_group_required:" .. id
    end
    if not Traits.GenerationGroups[group] then
        return false, "unknown_generation_group:" .. group .. ":" .. id
    end
    local weight = tonumber(generation.weight)
    if not Validate.ValidFiniteNumber(weight) or weight < 0 then
        return false, "invalid_generation_weight:" .. id
    end
    return true
end

function Validate.CombatEffects(effects, id)
    local combat = type(effects) == "table" and effects.combat or nil
    if combat ~= nil and type(combat) ~= "table" then
        return false, "invalid_combat_channel:" .. id
    end
    local firearm = combat and combat.firearm or nil
    if firearm ~= nil then
        if type(firearm) ~= "table" then
            return false, "invalid_combat_firearm:" .. id
        end
        for i = 1, #FIREARM_KEYS do
            local key = FIREARM_KEYS[i]
            local value = firearm[key]
            if value ~= nil and not Validate.ValidFiniteNumber(value) then
                return false, "invalid_combat_firearm_" .. key .. ":" .. id
            end
        end
    end
    local melee = combat and combat.melee or nil
    if melee == nil then return true end
    if type(melee) ~= "table" then
        return false, "invalid_combat_melee:" .. id
    end
    for i = 1, #MELEE_KEYS do
        local key = MELEE_KEYS[i]
        local value = melee[key]
        if value ~= nil and not Validate.ValidFiniteNumber(value) then
            return false, "invalid_combat_melee_" .. key .. ":" .. id
        end
    end
    return true
end

return Validate
