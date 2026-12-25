-- Deterministic server-authoritative Scoped World Event Director.
-- Kahlua2-safe Lua 5.1: zero pcall, zero next(), zero math.random(), zero OnTick polling.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"

PNC = PNC or {}
PNC.ScopedWorldEventDirector = PNC.ScopedWorldEventDirector or {}

local Director = PNC.ScopedWorldEventDirector

Director.VERSION = 1
Director.SOURCE = "hoomans-world-event"
Director.MAX_ACTIVE_EVENTS = 6
Director.BUCKET_HOURS = 24
Director.DEMEANOR_AXES = {
    "moraleHope",
    "scarcityAnxiety",
    "vigilanceFear",
    "hostilityIrritability",
    "griefStress",
    "confidencePressure",
}

local function finite(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

local function clamp(value, low, high)
    local num = finite(value, low)
    if num < low then return low end
    if num > high then return high end
    return num
end

local function round2(value)
    return math.floor((tonumber(value) or 0) * 100 + 0.5) / 100
end

local function copyList(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function copyTable(tbl)
    local out = {}
    if type(tbl) ~= "table" then return out end
    for k, v in pairs(tbl) do
        if type(v) == "table" then
            out[k] = copyTable(v)
        else
            out[k] = v
        end
    end
    return out
end

function Director.Hash(text)
    local resolver = PNC.AbstractScavengeResolver
    if resolver and type(resolver.Hash) == "function" then
        return resolver.Hash(text)
    end
    local value = 2166136261
    local str = tostring(text or "")
    for index = 1, #str do
        value = (value * 16777619 + string.byte(str, index)) % 2147483647
    end
    return value
end

Director.CATALOG = Director.CATALOG or {}
Director.CATALOG_ORDER = Director.CATALOG_ORDER or {}

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

local function registerBuiltIn(def)
    if type(def) ~= "table" or not def.id then return end
    local id = tostring(def.id)
    if not Director.CATALOG[id] then
        Director.CATALOG_ORDER[#Director.CATALOG_ORDER + 1] = id
    end
    Director.CATALOG[id] = def
end

registerBuiltIn({
    id = "food_crisis",
    label = "Food Crisis",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 22,
    durationHours = 72,
    cooldownHours = 120,
    severity = 0.72,
    provenance = "public",
    mutuallyExclusiveWith = { "agricultural_surplus" },
    semanticTags = { "scarcity", "food", "crisis" },
    effects = {
        foodAvailabilityPressure = 0.65,
        scavengingYieldMultiplier = 0.60,
        moralePressure = 0.45,
        tradeScarcity = 0.55,
    },
    demeanor = {
        scarcityAnxiety = 22,
        moraleHope = -14,
        hostilityIrritability = 8,
        confidencePressure = 6,
    },
    factSummary = "Food supplies have tightened sharply across the area.",
})

registerBuiltIn({
    id = "agricultural_surplus",
    label = "Agricultural Surplus",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 16,
    durationHours = 72,
    cooldownHours = 120,
    severity = 0.40,
    provenance = "public",
    mutuallyExclusiveWith = { "food_crisis" },
    semanticTags = { "surplus", "food", "harvest" },
    effects = {
        foodAvailabilityPressure = -0.45,
        scavengingYieldMultiplier = 1.35,
        moralePressure = -0.35,
        tradeScarcity = -0.30,
    },
    demeanor = {
        moraleHope = 18,
        scarcityAnxiety = -14,
        confidencePressure = -6,
    },
    factSummary = "Surplus harvests have eased food shortages.",
})

registerBuiltIn({
    id = "bandit_bonanza",
    label = "Raider Surge",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 20,
    durationHours = 60,
    cooldownHours = 108,
    severity = 0.78,
    provenance = "public",
    semanticTags = { "raiders", "hostile", "security" },
    effects = {
        hostileActivityMultiplier = 1.75,
        travelRisk = 0.65,
        caravanRisk = 0.75,
        moralePressure = 0.35,
    },
    demeanor = {
        vigilanceFear = 24,
        hostilityIrritability = 10,
        confidencePressure = 10,
        moraleHope = -8,
    },
    factSummary = "Raider sightings and ambush activity have spiked along travel routes.",
})

registerBuiltIn({
    id = "severe_weather",
    label = "Severe Weather Front",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 18,
    durationHours = 36,
    cooldownHours = 84,
    severity = 0.60,
    provenance = "environmental",
    semanticTags = { "weather", "hazard", "shelter" },
    effects = {
        travelRisk = 0.45,
        scavengingYieldMultiplier = 0.80,
        moralePressure = 0.25,
    },
    demeanor = {
        vigilanceFear = 12,
        moraleHope = -10,
        confidencePressure = 8,
    },
    factSummary = "Severe weather is making travel and scavenging hazardous.",
})

registerBuiltIn({
    id = "epidemic",
    label = "Outbreak Wave",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 12,
    durationHours = 84,
    cooldownHours = 168,
    severity = 0.85,
    provenance = "public",
    semanticTags = { "medical", "illness", "crisis" },
    effects = {
        medicalDemand = 0.75,
        moralePressure = 0.55,
        scavengingYieldMultiplier = 0.85,
        travelRisk = 0.30,
    },
    demeanor = {
        griefStress = 16,
        vigilanceFear = 14,
        moraleHope = -16,
        confidencePressure = 12,
    },
    factSummary = "Illness has been spreading, straining medicine and morale.",
})

registerBuiltIn({
    id = "trade_disruption",
    label = "Trade Disruption",
    allowedScopes = { "region", "faction", "settlement", "local_area" },
    weight = 16,
    durationHours = 60,
    cooldownHours = 108,
    severity = 0.62,
    provenance = "public",
    semanticTags = { "trade", "logistics", "scarcity" },
    effects = {
        tradeScarcity = 0.60,
        caravanRisk = 0.50,
        travelRisk = 0.35,
        moralePressure = 0.20,
    },
    demeanor = {
        scarcityAnxiety = 16,
        vigilanceFear = 10,
        moraleHope = -8,
    },
    factSummary = "Trade routes have been disrupted, driving up scarcity and risk.",
})

PC_Util.sort(Director.CATALOG_ORDER, compareStringAsc)

function Director.RegisterEventDefinition(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" then
        return false, "invalid_event_definition"
    end
    local copy = copyTable(def)
    copy.weight = math.max(1, tonumber(copy.weight) or 10)
    copy.durationHours = math.max(1, tonumber(copy.durationHours) or 48)
    copy.cooldownHours = math.max(0, tonumber(copy.cooldownHours) or 72)
    copy.severity = clamp(copy.severity or 0.5, 0, 1)
    copy.provenance = tostring(copy.provenance or "public")
    if copy.allowedScopes == nil and copy.allowGlobal ~= true then
        copy.allowedScopes = { "region", "faction", "settlement", "local_area" }
    end
    if not Director.CATALOG[copy.id] then
        Director.CATALOG_ORDER[#Director.CATALOG_ORDER + 1] = copy.id
        PC_Util.sort(Director.CATALOG_ORDER, compareStringAsc)
    end
    Director.CATALOG[copy.id] = copy
    return true, copy
end

function Director.GetCatalog()
    local out = {}
    for i = 1, #Director.CATALOG_ORDER do
        local id = Director.CATALOG_ORDER[i]
        if Director.CATALOG[id] then
            out[#out + 1] = copyTable(Director.CATALOG[id])
        end
    end
    return out
end


local I = Director.Internal or {}
Director.Internal = I
I.finite = finite
I.clamp = clamp
I.round2 = round2
I.copyList = copyList
I.copyTable = copyTable
I.compareStringAsc = compareStringAsc

require "PNC/Director/ScopedWorldEventDirector/PNC_ScopedWorldEventDirector_Eval"
require "PNC/Director/ScopedWorldEventDirector/PNC_ScopedWorldEventDirector_Effects"

function Director.ResetRuntime()
    ScopedWorldEvents.Reset()
end

return Director
