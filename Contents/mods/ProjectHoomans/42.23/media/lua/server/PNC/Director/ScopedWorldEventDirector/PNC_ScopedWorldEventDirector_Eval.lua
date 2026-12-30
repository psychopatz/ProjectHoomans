-- Bucket evaluation delegating eligibility & lifecycle to PsychopatzCore primitives.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local CoreScheduler = require "PsychopatzCore/WorldEvents/PsychopatzEventBudgetScheduler"
local CoreLifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"

local Director = PNC.ScopedWorldEventDirector
local I = Director.Internal
local finite, projectCatalogEntry, publishEventFact = I.finite, I.projectCatalogEntry, I.publishEventFact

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

local function resolveSyntheticScope(opts)
    opts = type(opts) == "table" and opts or {}
    local scope = opts.scope and tostring(opts.scope) or nil
    local scopeID = opts.scopeID and tostring(opts.scopeID) or nil
    if scope == "global" then return nil, nil, "synthetic_global_scope_forbidden" end
    if not scope then
        if opts.settlementID then scope, scopeID = "settlement", tostring(opts.settlementID)
        elseif opts.factionID then scope, scopeID = "faction", tostring(opts.factionID)
        elseif opts.regionID then scope, scopeID = "region", tostring(opts.regionID)
        elseif opts.localAreaID then scope, scopeID = "local_area", tostring(opts.localAreaID) end
    elseif not scopeID then
        if scope == "settlement" and opts.settlementID then scopeID = tostring(opts.settlementID)
        elseif scope == "faction" and opts.factionID then scopeID = tostring(opts.factionID)
        elseif scope == "region" and opts.regionID then scopeID = tostring(opts.regionID)
        elseif scope == "local_area" and opts.localAreaID then scopeID = tostring(opts.localAreaID) end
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
    if not scopeID or tostring(scopeID) == "" then return nil, "non_global_scope_required" end
    scopeID = tostring(scopeID)
    local bucket = math.floor(tonumber(timeBucket) or 0)
    local bucketHours = math.max(1, finite(opts.bucketHours, Director.BUCKET_HOURS) or Director.BUCKET_HOURS)
    local nowHours = finite(opts.nowHours, bucket * bucketHours)

    local allDefs = CoreArchetypes.List()
    local eligible, totalWeight = {}, 0
    for i = 1, #allDefs do
        local def = allDefs[i]
        if (tonumber(def.weight) or 0) > 0 then
            local ok = CoreScheduler.CanStart(def, { scope = scope, scopeID = scopeID, entity = opts.entity }, nowHours, {
                ignoreCooldown = opts.ignoreCooldown == true,
                force = opts.ignoreActive == true,
                frequencyLevel = opts.frequencyLevel,
            })
            if ok then
                eligible[#eligible + 1] = def
                totalWeight = totalWeight + math.floor(tonumber(def.weight) or 1)
            end
        end
    end
    if #eligible == 0 or totalWeight <= 0 then return nil, "no_eligible_event" end

    local seedText = tostring(worldSeed) .. ":" .. scope .. ":" .. scopeID .. ":" .. tostring(bucket)
    if opts.allowQuiet == true then
        local quietRoll = Director.Hash(seedText .. ":quiet") % 100
        local quietChance = math.max(0, math.min(95, tonumber(opts.quietPercent) or 25))
        if quietRoll < quietChance then return nil, "quiet_bucket" end
    end

    local roll = Director.Hash(seedText .. ":pick") % totalWeight
    local acc = 0
    for i = 1, #eligible do
        acc = acc + math.floor(tonumber(eligible[i].weight) or 1)
        if roll < acc then return projectCatalogEntry(eligible[i]), "selected" end
    end
    return projectCatalogEntry(eligible[#eligible]), "selected"
end

function Director.EvaluateBucket(nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    CoreLifecycle.TickLifecycle(nowHours)
    ScopedWorldEvents.PruneExpired(nowHours)

    local activeOwned = ScopedWorldEvents.QueryActive({ source = Director.SOURCE }, nowHours)
    local cap = math.max(1, math.min(Director.MAX_ACTIVE_EVENTS, tonumber(opts.maxActive) or Director.MAX_ACTIVE_EVENTS))
    if #activeOwned >= cap then return nil, "active_cap_reached" end

    local scope, scopeID, scopeErr = resolveSyntheticScope(opts)
    if not scope then return nil, scopeErr end
    local bucket, bucketHours = Director.BucketForHours(nowHours, opts.bucketHours)
    if opts.timeBucket ~= nil then bucket = math.floor(tonumber(opts.timeBucket) or bucket) end
    local worldSeed = resolveWorldSeed(opts)

    local def, reason = Director.SelectEventForBucket(worldSeed, scope, scopeID, bucket, {
        bucketHours = bucketHours, nowHours = nowHours,
        allowQuiet = opts.allowQuiet, quietPercent = opts.quietPercent,
        ignoreCooldown = opts.ignoreCooldown, ignoreActive = opts.ignoreActive,
        entity = opts.entity, frequencyLevel = opts.frequencyLevel,
    })
    if not def then return nil, reason end

    local ev, startReason = CoreLifecycle.Start(def.id, {
        scope = scope, scopeID = scopeID, entity = opts.entity,
        scopeLabel = opts.scopeLabel or scopeID, x = opts.x, y = opts.y,
    }, {
        eventID = opts.eventID or ("wev:" .. def.id .. ":" .. scope .. ":" .. scopeID .. ":" .. tostring(bucket)),
        source = Director.SOURCE,
        nowHours = opts.startsAt ~= nil and finite(opts.startsAt, nowHours) or nowHours,
        originKind = "ph_director",
        ignoreCooldown = opts.ignoreCooldown == true,
        force = opts.ignoreActive == true,
        frequencyLevel = opts.frequencyLevel,
    })
    if not ev then return nil, startReason end

    local fact = publishEventFact(ev, def)
    return ev, startReason, fact
end

function Director.Pump(nowHours, _, opts)
    opts = type(opts) == "table" and opts or {}
    nowHours = math.max(0, finite(nowHours, 0) or 0)
    local prunedCount = ScopedWorldEvents.PruneExpired(nowHours)
    local scope, scopeID, scopeErr = resolveSyntheticScope(opts)
    if not scope then return prunedCount, nil, scopeErr end
    local ev, reason = Director.EvaluateBucket(nowHours, {
        worldSeed = opts.worldSeed, scope = scope, scopeID = scopeID,
        allowQuiet = opts.allowQuiet ~= false, quietPercent = opts.quietPercent or 25,
        communities = opts.communities, entity = opts.entity,
    })
    return prunedCount + (ev and 1 or 0), ev, reason
end
