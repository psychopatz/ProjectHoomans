if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local Director = PNC.ScopedWorldEventDirector
local I = Director.Internal
local finite, clamp, round2, copyList, copyTable, compareStringAsc =
    I.finite, I.clamp, I.round2, I.copyList, I.copyTable, I.compareStringAsc

function Director.BucketForHours(nowHours, bucketHours)
    local step = math.max(1, finite(bucketHours, Director.BUCKET_HOURS) or Director.BUCKET_HOURS)
    local t = math.max(0, finite(nowHours, 0) or 0)
    return math.floor(t / step), step
end

local function resolveWorldSeed(opts)
    if type(opts) == "table" and opts.worldSeed ~= nil then
        return tostring(opts.worldSeed)
    end
    if PNC.PopulationSectors and type(PNC.PopulationSectors.WorldSeed) == "function" then
        local seed = PNC.PopulationSectors.WorldSeed()
        if seed ~= nil then return tostring(seed) end
    end
    return "PNC_DEFAULT_WORLD"
end

local function isMutuallyExclusive(def, activeEvents)
    local activeTypes = {}
    for i = 1, #activeEvents do
        activeTypes[tostring(activeEvents[i].eventType or "")] = true
    end
    if activeTypes[def.id] then return true end
    for i = 1, #(def.mutuallyExclusiveWith or {}) do
        if activeTypes[tostring(def.mutuallyExclusiveWith[i])] then
            return true
        end
    end
    for activeType in pairs(activeTypes) do
        local other = Director.CATALOG[activeType]
        if other and type(other.mutuallyExclusiveWith) == "table" then
            for i = 1, #other.mutuallyExclusiveWith do
                if tostring(other.mutuallyExclusiveWith[i]) == def.id then
                    return true
                end
            end
        end
    end
    return false
end

local function isOnCooldown(def, scope, scopeID, nowHours, history)
    local cooldown = math.max(0, tonumber(def.cooldownHours) or 0)
    if cooldown <= 0 then return false end
    for i = 1, #history do
        local item = history[i]
        if item.eventType == def.id
            and item.scope == scope
            and tostring(item.scopeID or "global") == tostring(scopeID or "global")
        then
            local ended = tonumber(item.archivedAt or item.endsAt or item.startsAt) or 0
            if (nowHours - ended) < cooldown then
                return true
            end
        end
    end
    return false
end

local function scopeAllowed(def, scope)
    if scope == "global" and def.allowGlobal ~= true then
        return false
    end
    if type(def.allowedScopes) ~= "table" then return true end
    for i = 1, #def.allowedScopes do
        if def.allowedScopes[i] == scope then return true end
    end
    return def.allowedScopes[scope] == true
end

local function resolveSyntheticScope(opts)
    opts = type(opts) == "table" and opts or {}
    local scope = opts.scope and tostring(opts.scope) or nil
    local scopeID = opts.scopeID and tostring(opts.scopeID) or nil
    if scope == "global" then
        return nil, nil, "synthetic_global_scope_forbidden"
    end
    if not scope then
        if opts.settlementID then
            scope, scopeID = "settlement", tostring(opts.settlementID)
        elseif opts.factionID then
            scope, scopeID = "faction", tostring(opts.factionID)
        elseif opts.regionID then
            scope, scopeID = "region", tostring(opts.regionID)
        elseif opts.localAreaID then
            scope, scopeID = "local_area", tostring(opts.localAreaID)
        end
    elseif not scopeID then
        if scope == "settlement" and opts.settlementID then scopeID = tostring(opts.settlementID)
        elseif scope == "faction" and opts.factionID then scopeID = tostring(opts.factionID)
        elseif scope == "region" and opts.regionID then scopeID = tostring(opts.regionID)
        elseif scope == "local_area" and opts.localAreaID then scopeID = tostring(opts.localAreaID)
        end
    end
    if not scope or not scopeID or scopeID == "" then
        return nil, nil, "non_global_scope_required"
    end
    return scope, scopeID, nil
end

function Director.SelectEventForBucket(worldSeed, scope, scopeID, timeBucket, opts)
    opts = type(opts) == "table" and opts or {}
    if scope == nil or scope == "global" then
        return nil, scope == "global" and "synthetic_global_scope_forbidden" or "non_global_scope_required"
    end
    scope = tostring(scope)
    if not scopeID or tostring(scopeID) == "" then
        return nil, "non_global_scope_required"
    end
    scopeID = tostring(scopeID)
    local bucket = math.floor(tonumber(timeBucket) or 0)
    local bucketHours = math.max(1, finite(opts.bucketHours, Director.BUCKET_HOURS) or Director.BUCKET_HOURS)
    local nowHours = finite(opts.nowHours, bucket * bucketHours)

    local activeForScope = opts.ignoreActive == true and {}
        or ScopedWorldEvents.QueryActive({
            scope = scope,
            scopeID = scope == "global" and nil or scopeID,
            includeGlobal = false,
            source = Director.SOURCE,
        }, nowHours)
    local history = opts.ignoreCooldown == true and {} or ScopedWorldEvents.GetHistory(64)

    local eligible = {}
    local totalWeight = 0
    for i = 1, #Director.CATALOG_ORDER do
        local def = Director.CATALOG[Director.CATALOG_ORDER[i]]
        if def and (tonumber(def.weight) or 0) > 0
            and scopeAllowed(def, scope)
            and not isMutuallyExclusive(def, activeForScope)
            and not isOnCooldown(def, scope, scopeID, nowHours, history)
        then
            eligible[#eligible + 1] = def
            totalWeight = totalWeight + math.floor(tonumber(def.weight) or 1)
        end
    end
    if #eligible == 0 or totalWeight <= 0 then return nil, "no_eligible_event" end

    local seedText = tostring(worldSeed) .. ":" .. scope .. ":"
        .. scopeID .. ":" .. tostring(bucket)
    if opts.allowQuiet == true then
        local quietRoll = Director.Hash(seedText .. ":quiet") % 100
        local quietChance = math.max(0, math.min(95, tonumber(opts.quietPercent) or 25))
        if quietRoll < quietChance then
            return nil, "quiet_bucket"
        end
    end

    local roll = Director.Hash(seedText .. ":pick") % totalWeight
    local acc = 0
    for i = 1, #eligible do
        local def = eligible[i]
        acc = acc + math.floor(tonumber(def.weight) or 1)
        if roll < acc then
            return def, "selected"
        end
    end
    return eligible[#eligible], "selected"
end

local function publishEventFact(ev, def)
    local wk = PNC.WorldKnowledge
    if not wk or type(wk.Publish) ~= "function" then return nil end
    return wk.Publish({
        producer = "hoomans:world_event",
        kind = "world.event",
        subject = { id = tostring(ev.eventType), kind = "world_event", name = def and def.label or ev.eventType },
        location = ev.scope ~= "global"
            and { id = tostring(ev.scopeID), kind = tostring(ev.scope) }
            or nil,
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
            summary = def and def.factSummary or ev.eventType,
        },
    })
end

function Director.EvaluateBucket(nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    ScopedWorldEvents.PruneExpired(nowHours)

    local activeOwned = ScopedWorldEvents.QueryActive({ source = Director.SOURCE }, nowHours)
    local cap = math.max(1, math.min(Director.MAX_ACTIVE_EVENTS,
        tonumber(opts.maxActive) or Director.MAX_ACTIVE_EVENTS))
    if #activeOwned >= cap then
        return nil, "active_cap_reached"
    end

    local scope, scopeID, scopeErr = resolveSyntheticScope(opts)
    if not scope then
        return nil, scopeErr
    end
    local bucket, bucketHours = Director.BucketForHours(nowHours, opts.bucketHours)
    if opts.timeBucket ~= nil then
        bucket = math.floor(tonumber(opts.timeBucket) or bucket)
    end
    local worldSeed = resolveWorldSeed(opts)

    local def, reason = Director.SelectEventForBucket(worldSeed, scope, scopeID, bucket, {
        bucketHours = bucketHours,
        nowHours = nowHours,
        allowQuiet = opts.allowQuiet,
        quietPercent = opts.quietPercent,
        ignoreCooldown = opts.ignoreCooldown,
        ignoreActive = opts.ignoreActive,
    })
    if not def then return nil, reason end

    local startsAt = opts.startsAt ~= nil and finite(opts.startsAt, bucket * bucketHours)
        or (bucket * bucketHours)
    local duration = finite(opts.durationHours, def.durationHours) or def.durationHours
    local endsAt = startsAt + math.max(1, duration)

    local ev, regReason = ScopedWorldEvents.Register({
        eventID = opts.eventID or ("wev:" .. def.id .. ":" .. scope .. ":" .. scopeID .. ":" .. tostring(bucket)),
        eventType = def.id,
        semanticTags = copyList(def.semanticTags),
        scope = scope,
        scopeID = scopeID,
        affectedSettlements = opts.affectedSettlements,
        x = opts.x,
        y = opts.y,
        radius = opts.radius,
        startsAt = startsAt,
        endsAt = endsAt,
        severity = opts.severity or def.severity,
        source = Director.SOURCE,
        provenance = def.provenance or "public",
        effects = copyTable(def.effects),
        metadata = {
            worldSeed = worldSeed,
            timeBucket = bucket,
            catalogID = def.id,
            label = def.label,
            summary = def.factSummary,
        },
    }, {
        nowHours = nowHours,
        communities = opts.communities,
        resolveSettlements = opts.resolveSettlements,
    })
    if not ev then return nil, regReason end

    local fact = publishEventFact(ev, def)
    return ev, regReason, fact
end

function Director.Pump(nowHours, _, opts)
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    local prunedCount = ScopedWorldEvents.PruneExpired(nowHours)
    local scope, scopeID, scopeErr = resolveSyntheticScope(opts)
    if not scope then
        return prunedCount, nil, scopeErr
    end
    local ev, reason = Director.EvaluateBucket(nowHours, {
        worldSeed = opts.worldSeed,
        scope = scope,
        scopeID = scopeID,
        allowQuiet = opts.allowQuiet ~= false,
        quietPercent = opts.quietPercent or 25,
        communities = opts.communities,
    })
    return prunedCount + (ev and 1 or 0), ev, reason
end

