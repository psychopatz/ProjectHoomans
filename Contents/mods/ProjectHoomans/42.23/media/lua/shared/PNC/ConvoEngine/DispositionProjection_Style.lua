-- Style, condition, and disposition table normalization helpers for DispositionProjection.
-- Cohesive internal slice loaded by DispositionProjection.lua. Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local finite = PC_Util.finite

local SOURCE_ALIASES = {
    "bravery", "confidence", "aggression", "compassion",
    "sociability", "forgiveness", "materialism", "loyalty",
    "empathy", "riskTolerance", "greed", "caution",
}

local function clamp(value, minimum, maximum)
    value = finite(value, minimum)
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

local function round2(value)
    return math.floor(value * 100 + 0.5) / 100
end

local function hasNumericSource(tbl)
    if type(tbl) ~= "table" then return false end
    for index = 1, #SOURCE_ALIASES do
        if finite(tbl[SOURCE_ALIASES[index]], nil) ~= nil then return true end
    end
    return false
end

local function isScale100(tbl)
    if type(tbl) ~= "table" then return false end
    if tbl.scale == 100 then return true end
    for index = 1, #SOURCE_ALIASES do
        local v = finite(tbl[SOURCE_ALIASES[index]], nil)
        if v ~= nil and (v > 1 or v < 0) then return true end
    end
    return false
end

local function toScale100(value, scale100, fallback)
    local v = finite(value, nil)
    if v == nil then return fallback end
    if not scale100 then v = v * 100 end
    return clamp(v, 0, 100)
end

local function unitFromAny(value, fallback)
    local v = finite(value, fallback)
    if v == nil then return 0 end
    if v > 1 then v = v / 100 end
    return clamp(v, 0, 1)
end

return function(Projection, Internal)
    Internal.clamp = clamp
    Internal.round2 = round2
    Internal.hasNumericSource = hasNumericSource
    Internal.unitFromAny = unitFromAny

    function Internal.normalizeDemeanor(actor, opts)
        local source = nil
        if type(opts) == "table" and type(opts.temporaryDemeanor) == "table" then
            source = opts.temporaryDemeanor
        elseif type(actor) == "table" and type(actor.temporaryDemeanor) == "table" then
            source = actor.temporaryDemeanor
        elseif type(actor) == "table" and type(actor.runtime) == "table"
            and type(actor.runtime.temporaryDemeanor) == "table"
        then
            source = actor.runtime.temporaryDemeanor
        end
        local output = {}
        for index = 1, #Projection.DEMEANOR_AXES do
            local axis = Projection.DEMEANOR_AXES[index]
            local raw = source and finite(source[axis], 0) or 0
            output[axis] = round2(clamp(raw, -50, 50))
        end
        return output
    end

    function Internal.normalizeCondition(actor, opts)
        local cond = {}
        local rawActor = type(actor) == "table" and actor or {}
        local rawOpts = type(opts) == "table" and opts or {}
        local c = type(rawOpts.condition) == "table" and rawOpts.condition
            or (type(rawActor.condition) == "table" and rawActor.condition)
            or (type(rawActor.conditionStats) == "table" and rawActor.conditionStats)
            or {}
        local n = type(rawOpts.needs) == "table" and rawOpts.needs
            or (type(rawActor.needs) == "table" and rawActor.needs)
            or (type(rawActor.runtime) == "table" and type(rawActor.runtime.needs) == "table"
                and type(rawActor.runtime.needs.cachedLevels) == "table"
                and rawActor.runtime.needs.cachedLevels)
            or {}
        local h = type(rawActor.health) == "table" and rawActor.health or {}
        local body = type(h.body) == "table" and h.body or {}

        cond.panic = unitFromAny(c.panic, 0)
        cond.stress = unitFromAny(c.stress, 0)
        cond.fatigue = unitFromAny(c.fatigue ~= nil and c.fatigue or n.fatigue, 0)
        cond.injury = unitFromAny(c.injury ~= nil and c.injury or rawActor.injury, 0)
        cond.pain = unitFromAny(c.pain, 0)
        cond.bleeding = (c.bleeding == true)
            or (h.bleeding == true)
            or (finite(body.bleedingRate, 0) or 0) > 0
            or (finite(body.openWoundCount, 0) or 0) > 0
            or (finite(h.bleedingRate, 0) or 0) > 0
            or (finite(h.openWoundCount, 0) or 0) > 0
            or false
        return cond
    end

    function Internal.normalizeDispositionTable(tbl)
        if type(tbl) ~= "table" then
            return {
                bravery = 50, confidence = 50, aggression = 50, compassion = 50,
                sociability = 50, forgiveness = 50, materialism = 50, loyalty = 50,
            }
        end
        local scale100 = isScale100(tbl)
        local bravery = toScale100(tbl.bravery, scale100, nil)
            or toScale100(tbl.riskTolerance, scale100, nil)
            or toScale100(tbl.confidence, scale100, nil)
        if bravery == nil then
            local caut = toScale100(tbl.caution, scale100, nil)
            bravery = (caut ~= nil) and (100 - caut) or 50
        end
        local confidence = toScale100(tbl.confidence, scale100, nil) or bravery
        local compassion = toScale100(tbl.compassion, scale100, nil)
            or toScale100(tbl.empathy, scale100, 50)
        local materialism = toScale100(tbl.materialism, scale100, nil)
            or toScale100(tbl.greed, scale100, 50)
        return {
            bravery = round2(bravery),
            confidence = round2(confidence),
            aggression = round2(toScale100(tbl.aggression, scale100, 50)),
            compassion = round2(compassion),
            sociability = round2(toScale100(tbl.sociability, scale100, 50)),
            forgiveness = round2(toScale100(tbl.forgiveness, scale100, 50)),
            materialism = round2(materialism),
            loyalty = round2(toScale100(tbl.loyalty, scale100, 50)),
        }
    end

    function Projection.ResolveStyle(disposition, condition, opts)
        local d = Internal.normalizeDispositionTable(disposition)
        local c = type(condition) == "table" and condition or {}
        local o = type(opts) == "table" and opts or {}

        local panic = unitFromAny(c.panic, 0)
        local stress = unitFromAny(c.stress, 0)
        local relState = string.lower(tostring(o.relationshipState or c.relationshipState or ""))
        local isHostile = o.isHostile == true or c.isHostile == true
            or relState == "enemy" or relState == "rival"

        if panic >= 0.65
            or (panic >= 0.45 and d.confidence < 60)
            or (stress >= 0.80 and d.confidence < 70)
            or d.confidence <= 32 or d.bravery <= 32
        then
            return "shaken"
        end
        if isHostile or (d.compassion <= 25 and d.sociability <= 35 and d.forgiveness <= 35) then
            return "cold"
        end
        if d.aggression >= 70 or (d.aggression >= 68 and d.compassion < 50) then
            return "aggressive"
        end
        if d.compassion >= 66 and d.sociability >= 42 then
            return "supportive"
        end
        if d.bravery >= 68 and d.confidence >= 65 and panic < 0.45 then
            return "brave"
        end
        if d.sociability <= 34 then return "reserved" end
        if d.materialism >= 60 or o.tactical == true then return "practical" end
        return "default"
    end

    function Projection.ToUnitDisposition(disposition)
        local d = Internal.normalizeDispositionTable(disposition)
        return {
            bravery = round2(d.bravery / 100),
            confidence = round2(d.confidence / 100),
            aggression = round2(d.aggression / 100),
            compassion = round2(d.compassion / 100),
            empathy = round2(d.compassion / 100),
            sociability = round2(d.sociability / 100),
            forgiveness = round2(d.forgiveness / 100),
            materialism = round2(d.materialism / 100),
            loyalty = round2(d.loyalty / 100),
            riskTolerance = round2(d.bravery / 100),
        }
    end
end
