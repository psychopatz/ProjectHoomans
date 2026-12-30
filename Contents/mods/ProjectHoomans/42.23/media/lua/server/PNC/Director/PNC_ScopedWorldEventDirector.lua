-- Project Hoomans World Event Director consumer backed by PsychopatzCore
-- EventArchetypes, EventBudgetScheduler, EventConsequenceBridge, and EventLifecycle.
-- Retires legacy duplicate inline catalog while keeping existing PH callers compatible.
-- Kahlua2-safe Lua 5.1: zero next(), zero math.random(), zero OnTick polling.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local ConsequenceBridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
require "PNC/Definitions/WorldEvents/PNC_CoreWorldEventExtensions"
require "PNC/WorldEvents/PNC_WorldEventsUIProvider"

PNC = PNC or {}
PNC.ScopedWorldEventDirector = PNC.ScopedWorldEventDirector or {}

local Director = PNC.ScopedWorldEventDirector

Director.VERSION = 2
Director.SOURCE = "hoomans-world-event"
Director.MAX_ACTIVE_EVENTS = 6
Director.BUCKET_HOURS = 24
Director.DEMEANOR_AXES = {
    "moraleHope", "scarcityAnxiety", "vigilanceFear",
    "hostilityIrritability", "griefStress", "confidencePressure",
}

local finite = PC_Util.finite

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
        out[k] = type(v) == "table" and copyTable(v) or v
    end
    return out
end

local function compareStringAsc(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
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

local function projectCatalogEntry(def)
    if type(def) ~= "table" then return nil end
    local copy = copyTable(def)
    local phExt = type(def.extensions) == "table" and def.extensions["ph.director"] or nil
    copy.demeanor = type(phExt) == "table" and type(phExt.demeanor) == "table" and copyTable(phExt.demeanor) or nil
    copy.factSummary = type(def.presentation) == "table" and def.presentation.factSummary or def.label
    return copy
end

-- Live read-through view onto Core's single EventArchetypes registry (zero split catalog).
Director.CATALOG = setmetatable({}, {
    __index = function(_, key)
        local def = CoreArchetypes.Get(key)
        return def and projectCatalogEntry(def) or nil
    end,
})

function Director.RegisterEventDefinition(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" then
        return false, "invalid_event_definition"
    end
    local copy = copyTable(def)
    copy.sourceMod = tostring(copy.sourceMod or "ProjectHoomans")
    copy.category = tostring(copy.category or "resource")
    copy.weight = math.max(1, tonumber(copy.weight) or 10)
    copy.durationHours = math.max(1, tonumber(copy.durationHours) or 48)
    copy.cooldownHours = math.max(0, tonumber(copy.cooldownHours) or 72)
    copy.severity = clamp(copy.severity or 0.5, 0, 1)
    if copy.allowedScopes == nil and copy.allowGlobal ~= true then
        copy.allowedScopes = { "region", "faction", "settlement", "local_area" }
    end
    copy.presentation = type(copy.presentation) == "table" and copy.presentation or {}
    if copy.factSummary and not copy.presentation.factSummary then
        copy.presentation.factSummary = copy.factSummary
    end
    copy.extensions = type(copy.extensions) == "table" and copy.extensions or {}
    if type(copy.demeanor) == "table" then
        copy.extensions["ph.director"] = copy.extensions["ph.director"] or {}
        copy.extensions["ph.director"].demeanor = copyTable(copy.demeanor)
    end
    local ok, err = CoreArchetypes.Register(copy.id, copy)
    if not ok then return false, err end
    return true, projectCatalogEntry(CoreArchetypes.Get(copy.id))
end

function Director.GetCatalog()
    local all = CoreArchetypes.List()
    local out = {}
    for i = 1, #all do
        out[#out + 1] = projectCatalogEntry(all[i])
    end
    return out
end

local function publishEventFact(ev, def)
    local wk = PNC.WorldKnowledge
    if not wk or type(wk.Publish) ~= "function" then return nil end
    local pres = CoreArchetypes.ResolvePresentation(def or ev.eventType, {
        scopeLabel = (type(ev.metadata) == "table" and ev.metadata.scopeLabel) or ev.scopeID or "the area",
    })
    return wk.Publish({
        producer = "hoomans:world_event",
        kind = "world.event",
        subject = { id = tostring(ev.eventType), kind = "world_event", name = def and def.label or ev.eventType },
        location = ev.scope ~= "global" and { id = tostring(ev.scopeID), kind = tostring(ev.scope) } or nil,
        eventID = ev.eventID,
        occurredAt = ev.startsAt,
        observedAt = ev.startsAt,
        expiresAt = ev.endsAt,
        severity = ev.severity,
        retention = "historical",
        payload = {
            eventID = ev.eventID,
            eventType = ev.eventType,
            scope = ev.scope,
            scopeID = ev.scopeID,
            label = def and def.label or ev.eventType,
            summary = pres.summary,
        },
    })
end

ConsequenceBridge.RegisterConsumer("ph.director", {
    onStart = function(ev, def)
        publishEventFact(ev, def)
    end,
})

local I = Director.Internal or {}
Director.Internal = I
I.finite = finite
I.clamp = clamp
I.round2 = round2
I.copyList = copyList
I.copyTable = copyTable
I.compareStringAsc = compareStringAsc
I.publishEventFact = publishEventFact
I.projectCatalogEntry = projectCatalogEntry

require "PNC/Director/ScopedWorldEventDirector/PNC_ScopedWorldEventDirector_Eval"
require "PNC/Director/ScopedWorldEventDirector/PNC_ScopedWorldEventDirector_Effects"

function Director.ResetRuntime()
    ScopedWorldEvents.Reset()
    ConsequenceBridge.ResetAllCaches()
end

return Director
