if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local CoreLifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
local Director = PNC.ScopedWorldEventDirector
local I = Director.Internal
local finite, clamp, round2, copyList, copyTable, compareStringAsc =
    I.finite, I.clamp, I.round2, I.copyList, I.copyTable, I.compareStringAsc

local function compareByEventIDAsc(a, b)
    if a.startsAt == b.startsAt then return a.eventID < b.eventID end
    return a.startsAt < b.startsAt
end

local function collectUniqueEvents(scopes, nowHours)
    local byID = {}
    local ordered = {}
    local function addBatch(queryOpts)
        local list = ScopedWorldEvents.QueryActive(queryOpts, nowHours)
        for i = 1, #list do
            local ev = list[i]
            if ev and ev.eventID and not byID[ev.eventID] then
                byID[ev.eventID] = ev
                ordered[#ordered + 1] = ev
            end
        end
    end

    if scopes.includeGlobal ~= false then
        addBatch({ global = true })
    end
    if scopes.settlementID then
        addBatch({ settlementID = scopes.settlementID, includeGlobal = false })
    end
    if scopes.regionID then
        addBatch({ regionID = scopes.regionID, includeGlobal = false })
    end
    if scopes.factionID then
        addBatch({ factionID = scopes.factionID, includeGlobal = false })
    end
    if scopes.localAreaID then
        addBatch({ localAreaID = scopes.localAreaID, includeGlobal = false })
    end

    PC_Util.sort(ordered, compareByEventIDAsc)
    return ordered
end

local function effectSpecFor(key)
    local known = ScopedWorldEvents.EFFECT_SPECS and ScopedWorldEvents.EFFECT_SPECS[key]
    if known then return known end
    if string.sub(key, -10) == "Multiplier" then
        return { mode = "multiplier", neutral = 1, min = 0.1, max = 4 }
    end
    return { mode = "additive", neutral = 0, min = -2, max = 2 }
end

function Director.AggregateEffectsForContext(ctx, nowHours)
    ctx = type(ctx) == "table" and ctx or {}
    local events = collectUniqueEvents({
        includeGlobal = ctx.includeGlobal ~= false,
        settlementID = ctx.settlementID,
        regionID = ctx.regionID,
        factionID = ctx.factionID,
        localAreaID = ctx.localAreaID,
    }, nowHours)
    local combined = {}
    for key, spec in pairs(ScopedWorldEvents.EFFECT_SPECS or {}) do
        combined[key] = spec.neutral
    end
    local eventIDs = {}
    local maxSeverity = 0
    for i = 1, #events do
        local ev = events[i]
        eventIDs[#eventIDs + 1] = ev.eventID
        if (tonumber(ev.severity) or 0) > maxSeverity then
            maxSeverity = tonumber(ev.severity) or 0
        end
        for key, val in pairs(ev.effects or {}) do
            local spec = effectSpecFor(key)
            if spec.mode == "multiplier" then
                combined[key] = (combined[key] or spec.neutral) * val
            else
                combined[key] = (combined[key] or spec.neutral) + val
            end
        end
    end
    for key, val in pairs(combined) do
        local spec = effectSpecFor(key)
        combined[key] = clamp(val, spec.min, spec.max)
    end
    return {
        effects = combined,
        events = events,
        eventCount = #events,
        eventIDs = eventIDs,
        maxSeverity = maxSeverity,
    }
end

local function communityRegion(settlementID)
    if not settlementID or not PNC.Communities or type(PNC.Communities.Get) ~= "function" then
        return nil
    end
    local comm = PNC.Communities.Get(settlementID)
    return comm and (comm.regionID or comm.regionId) or nil
end

function Director.ContextForFaction(faction)
    if type(faction) ~= "table" then return {} end
    local settlementID = faction.homeCommunityID or faction.homeCommunityId or faction.communityID
    return {
        factionID = faction.id,
        settlementID = settlementID,
        regionID = faction.regionID or faction.regionId or communityRegion(settlementID),
        localAreaID = faction.mobile and faction.mobile.site and faction.mobile.site.id or nil,
    }
end

function Director.ContextForGroup(group, location)
    local settlementID = (type(group) == "table" and group.homeCommunityId)
        or (type(location) == "table" and location.communityID)
        or nil
    return {
        factionID = type(group) == "table" and group.factionId or nil,
        settlementID = settlementID,
        regionID = (type(group) == "table" and (group.regionID or group.regionId))
            or (type(location) == "table" and (location.regionID or location.regionId))
            or communityRegion(settlementID),
        localAreaID = (type(location) == "table" and location.id)
            or (type(group) == "table" and type(group.location) == "table" and group.location.id)
            or nil,
    }
end

function Director.ContextForActor(record)
    if type(record) ~= "table" then return {} end
    local aff = type(record.affiliation) == "table" and record.affiliation or {}
    local settlementID = record.settlementID or record.communityID or aff.communityID
    local factionID = aff.factionID or record.factionID
    local regionID = record.regionID or record.regionId or communityRegion(settlementID)
    if not regionID and factionID and PNC.Factions and type(PNC.Factions.Get) == "function" then
        local faction = PNC.Factions.Get(factionID)
        if faction then
            regionID = faction.regionID or faction.regionId
            if not settlementID then
                settlementID = faction.homeCommunityID or faction.communityID
                regionID = regionID or communityRegion(settlementID)
            end
        end
    end
    return {
        factionID = factionID,
        settlementID = settlementID,
        regionID = regionID,
        localAreaID = record.localAreaID or record.locationID,
    }
end

function Director.AggregateEffectsForFaction(faction, nowHours)
    return Director.AggregateEffectsForContext(Director.ContextForFaction(faction), nowHours)
end

function Director.AggregateEffectsForGroup(group, location, nowHours)
    return Director.AggregateEffectsForContext(Director.ContextForGroup(group, location), nowHours)
end

function Director.AggregateEffectsForSector(sectorID, nowHours)
    local regionID = nil
    if PNC.PopulationSectors and type(PNC.PopulationSectors.Get) == "function" then
        local sector = PNC.PopulationSectors.Get(sectorID)
        regionID = sector and (sector.regionID or sector.regionId) or nil
    end
    return Director.AggregateEffectsForContext({ regionID = regionID }, nowHours)
end

function Director.AggregateEffectsForActor(record, nowHours)
    return Director.AggregateEffectsForContext(Director.ContextForActor(record), nowHours)
end

local function basePersonalityFor(record)
    local projection = PNC.ConvoEngine and PNC.ConvoEngine.DispositionProjection
    if projection and type(projection.Resolve) == "function" then
        local resolved = projection.Resolve(record, { temporaryDemeanor = {} })
        if resolved and resolved.baseDisposition then
            return resolved.baseDisposition
        end
    end
    return {
        bravery = 50, confidence = 50, aggression = 50, compassion = 50,
        sociability = 50, forgiveness = 50, materialism = 50, loyalty = 50,
    }
end

local function axisScaleForPersonality(axis, base)
    local bravery = (tonumber(base.bravery) or 50) / 100
    local confidence = (tonumber(base.confidence) or 50) / 100
    local materialism = (tonumber(base.materialism) or 50) / 100
    local aggression = (tonumber(base.aggression) or 50) / 100
    local compassion = (tonumber(base.compassion) or 50) / 100

    if axis == "vigilanceFear" or axis == "confidencePressure" then
        return 1.35 - 0.70 * ((bravery + confidence) * 0.5)
    elseif axis == "scarcityAnxiety" then
        return 0.70 + 0.65 * materialism
    elseif axis == "hostilityIrritability" then
        return 0.70 + 0.65 * aggression
    elseif axis == "griefStress" then
        return 0.70 + 0.65 * compassion
    elseif axis == "moraleHope" then
        return 0.75 + 0.50 * confidence
    end
    return 1.0
end

function Director.ApplyActorImpulse(record, axes, nowHours, opts)
    if type(record) ~= "table" or type(axes) ~= "table" then return nil end
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    local halfLife = math.max(1, finite(opts.halfLifeHours, 48) or 48)
    local duration = math.max(halfLife, finite(opts.durationHours, halfLife * 4) or (halfLife * 4))

    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local existing = type(record.runtime.chronologyImpulse) == "table"
        and record.runtime.chronologyImpulse or nil
    local merged = {}
    if existing and type(existing.axes) == "table" and nowHours < (tonumber(existing.expiresAt) or 0) then
        local elapsed = math.max(0, nowHours - (tonumber(existing.updatedAt) or nowHours))
        local decay = 0.5 ^ (elapsed / math.max(1, tonumber(existing.halfLifeHours) or 48))
        for i = 1, #Director.DEMEANOR_AXES do
            local axis = Director.DEMEANOR_AXES[i]
            merged[axis] = (tonumber(existing.axes[axis]) or 0) * decay
        end
    end
    for i = 1, #Director.DEMEANOR_AXES do
        local axis = Director.DEMEANOR_AXES[i]
        local delta = finite(axes[axis], 0) or 0
        merged[axis] = clamp((merged[axis] or 0) + delta, -50, 50)
    end
    record.runtime.chronologyImpulse = {
        axes = merged,
        updatedAt = nowHours,
        halfLifeHours = halfLife,
        expiresAt = nowHours + duration,
    }
    return Director.ProjectActorDemeanor(record, nowHours, opts)
end

local function inferDemeanorFromEffects(effects)
    if type(effects) ~= "table" then return nil end
    local out, anyVal = {}, false
    local morale = finite(effects.moralePressure, 0) or 0
    if morale ~= 0 then
        out.moraleHope = -math.floor(morale * 24 + 0.5)
        anyVal = true
    end
    local scarcity = math.max(finite(effects.foodAvailabilityPressure, 0) or 0, finite(effects.waterAvailabilityPressure, 0) or 0, finite(effects.ammoDemand, 0) or 0)
    if scarcity > 0.05 then
        out.scarcityAnxiety = math.floor(scarcity * 22 + 0.5)
        anyVal = true
    end
    local hostile = math.max(0, (finite(effects.hostileActivityMultiplier, 1) or 1) - 1) + math.max(0, finite(effects.caravanRisk, 0) or 0) * 0.5
    if hostile > 0.05 then
        out.vigilanceFear = math.floor(hostile * 24 + 0.5)
        anyVal = true
    end
    local med = finite(effects.medicalDemand, 0) or 0
    if med > 0.05 then
        out.griefStress = math.floor(med * 18 + 0.5)
        anyVal = true
    end
    return anyVal and out or nil
end

function Director.ProjectActorDemeanor(record, nowHours, opts)
    if type(record) ~= "table" then return nil end
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    local base = basePersonalityFor(record)
    local combined = {}
    for i = 1, #Director.DEMEANOR_AXES do
        combined[Director.DEMEANOR_AXES[i]] = 0
    end

    local ctx = type(opts.scopeContext) == "table" and opts.scopeContext or Director.ContextForActor(record)
    local agg = Director.AggregateEffectsForContext(ctx, nowHours)
    for i = 1, #agg.events do
        local ev = agg.events[i]
        local archID = (type(ev.metadata) == "table" and ev.metadata.archetypeID) or tostring(ev.eventType or "")
        local def = CoreArchetypes.Get(archID)
        local phExt = def and type(def.extensions) == "table" and def.extensions["ph.director"] or nil
        local template = (type(phExt) == "table" and phExt.demeanor)
            or (ev.metadata and ev.metadata.demeanor)
            or inferDemeanorFromEffects(ev.effects)
        if type(template) == "table" then
            local severityScale = 0.5 + (tonumber(ev.severity) or 0.5) * 0.75
            for j = 1, #Director.DEMEANOR_AXES do
                local axis = Director.DEMEANOR_AXES[j]
                local baseDelta = finite(template[axis], 0) or 0
                if baseDelta ~= 0 then
                    local scaled = baseDelta * severityScale * axisScaleForPersonality(axis, base)
                    combined[axis] = combined[axis] + scaled
                end
            end
        end
    end

    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local impulse = type(runtime.chronologyImpulse) == "table" and runtime.chronologyImpulse or nil
    if impulse and type(impulse.axes) == "table" then
        if nowHours >= (tonumber(impulse.expiresAt) or 0) then
            runtime.chronologyImpulse = nil
        else
            local elapsed = math.max(0, nowHours - (tonumber(impulse.updatedAt) or nowHours))
            local hl = math.max(1, tonumber(impulse.halfLifeHours) or 48)
            local decay = 0.5 ^ (elapsed / hl)
            local anyNonZero = false
            for i = 1, #Director.DEMEANOR_AXES do
                local axis = Director.DEMEANOR_AXES[i]
                local val = (tonumber(impulse.axes[axis]) or 0) * decay
                if math.abs(val) >= 0.05 then
                    combined[axis] = combined[axis] + val
                    anyNonZero = true
                end
            end
            if not anyNonZero then
                runtime.chronologyImpulse = nil
            end
        end
    end

    for i = 1, #Director.DEMEANOR_AXES do
        local axis = Director.DEMEANOR_AXES[i]
        combined[axis] = round2(clamp(combined[axis], -50, 50))
    end

    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    record.runtime.temporaryDemeanor = combined

    -- Mirror dominant world-event / chronology demeanor impulse into canonical
    -- PsychopatzCore.Feeling RAM stimulus (0 bytes persisted).
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    if not Feeling then
        local okF, loadedF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        if okF and type(loadedF) == "table" then Feeling = loadedF end
    end
    if Feeling and type(Feeling.RecordDemeanorAxes) == "function" then
        Feeling.RecordDemeanorAxes(record, combined, {
            worldAgeHours = nowHours,
            ttlHours = 6.0,
        })
    end

    return combined
end

function Director.GrantActorEventFact(record, eventOrID, provenance, nowHours, opts)
    local wk = PNC.WorldKnowledge
    if not wk or not wk.Core or type(record) ~= "table" then
        return nil, "world_knowledge_unavailable"
    end
    opts = type(opts) == "table" and opts or {}
    local eventID = type(eventOrID) == "table" and eventOrID.eventID or tostring(eventOrID or "")
    if eventID == "" then return nil, "event_id_required" end
    local factID = wk.Core.Fact.StableID({
        producer = "hoomans:world_event",
        kind = "world.event",
        subject = type(eventOrID) == "table" and tostring(eventOrID.eventType or "world_event")
            or opts.eventType or "world_event",
        eventID = eventID,
    })
    local actorID = wk.ActorID and wk.ActorID(record) or tostring(record.coreActorID or record.id or "")
    if actorID == "" then return nil, "actor_invalid" end
    local prov = tostring(provenance or "public")
    return wk.Core.Acquire(actorID, factID, {
        authorized = true,
        provenance = prov,
        sourceActorID = opts.sourceActorID,
        source = opts.source or ("world_event_" .. prov),
        acquisitionPath = opts.acquisitionPath or prov,
        confidence = opts.confidence or (prov == "experienced" and 1.0 or prov == "public" and 0.85 or 0.55),
        learnedAt = finite(nowHours, 0) or 0,
    })
end

function Director.NotifySceneCleared(eventOrSpatialID, actorInfo, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local targetID = tostring(eventOrSpatialID or "")
    if targetID == "" then return nil, "event_id_required" end
    if string.sub(targetID, 1, 6) == "we_sp:" then
        targetID = string.sub(targetID, 7)
    end
    return CoreLifecycle.RecordProgress(targetID, "clear_scene", 1, actorInfo, {
        nowHours = finite(nowHours, 0) or 0,
        registry = opts.registry,
        entity = opts.entity,
    })
end
