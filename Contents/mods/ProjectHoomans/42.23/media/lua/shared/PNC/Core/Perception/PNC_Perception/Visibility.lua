PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Internal = Perception.Internal
local Core = PNC.Core
local Const = PNC.Const
local Spatial = PNC.SpatialIndex
local Registry = PNC.Registry
local Relationships = PNC.Relationships

function Internal.IsRecordEnemy(source, target)
    return Relationships and Relationships.AreNPCsEnemies
        and Relationships.AreNPCsEnemies(source, target)
        or false
end

local Diagnostics = PNC.PerformanceScalingDiagnostics
local BUDGETED_LOS_OPTS = { budgeted = true }

-- Single shared short-TTL tile-pair LOS cache and per-tick uncached probe budget
-- used across Perception and ZombieAggro (zero per-caller perception caches).
Perception.SharedLOSCache = Perception.SharedLOSCache or {
    bucket = -1,
    entries = {},
    count = 0,
    tickAt = -1,
    probesThisTick = 0,
    hitsThisTick = 0,
    deferredThisTick = 0,
}

local function isVisibleResultName(name)
    return name == "clear"
        or name == "clearthroughopendoor"
        or name == "clearthroughwindow"
end

local function tilePairKey(x1, y1, z1, x2, y2, z2)
    -- Canonicalize endpoint order so (A->B) and (B->A) share one cache entry.
    if x1 > x2 or (x1 == x2 and (y1 > y2 or (y1 == y2 and z1 > z2))) then
        x1, x2 = x2, x1
        y1, y2 = y2, y1
        z1, z2 = z2, z1
    end
    return tostring(x1) .. "," .. tostring(y1) .. "," .. tostring(z1)
        .. ":" .. tostring(x2) .. "," .. tostring(y2) .. "," .. tostring(z2)
end

function Perception.ResetSharedLOSCache()
    local cache = Perception.SharedLOSCache
    cache.bucket = -1
    cache.entries = {}
    cache.count = 0
    cache.tickAt = -1
    cache.probesThisTick = 0
    cache.hitsThisTick = 0
    cache.deferredThisTick = 0
end

function Perception.CheckTileLOS(x1, y1, z1, x2, y2, z2, options)
    local cache = Perception.SharedLOSCache
    local now = Core and Core.Now and Core.Now() or 0
    local ttlMs = math.max(50, tonumber(Const and Const.PERCEPTION_LOS_CACHE_MS) or 250)
    local bucket = math.floor(now / ttlMs)
    local ox = math.floor(tonumber(x1) or 0)
    local oy = math.floor(tonumber(y1) or 0)
    local oz = math.floor(tonumber(z1) or 0)
    local tx = math.floor(tonumber(x2) or 0)
    local ty = math.floor(tonumber(y2) or 0)
    local tz = math.floor(tonumber(z2) or 0)
    if math.abs(oz - tz) >= 1 then
        return false, "different_floor"
    end
    if ox == tx and oy == ty and oz == tz then
        return true, "clear"
    end
    if cache.bucket ~= bucket then
        cache.bucket = bucket
        cache.entries = {}
        cache.count = 0
    end
    if cache.tickAt ~= now then
        cache.tickAt = now
        cache.probesThisTick = 0
        cache.hitsThisTick = 0
        cache.deferredThisTick = 0
    end
    local key = tilePairKey(ox, oy, oz, tx, ty, tz)
    local cached = cache.entries[key]
    if cached ~= nil then
        cache.hitsThisTick = cache.hitsThisTick + 1
        if Diagnostics and Diagnostics.Increment then
            Diagnostics.Increment("Perception.SharedLOS.CacheHits")
        end
        return isVisibleResultName(cached), cached
    end
    local budget = math.max(1, math.floor(
        tonumber(Const and Const.PERCEPTION_LOS_TICK_BUDGET) or 24
    ))
    -- Per-tick probe budget is opt-in ({ budgeted = true }) for speculative
    -- multi-target scans so authoritative checks (bite lane, committed attack
    -- visibility, active target validation) are never aborted mid-action.
    local budgeted = type(options) == "table"
        and options.budgeted == true
        and options.force ~= true
    if budgeted and cache.probesThisTick >= budget then
        cache.deferredThisTick = cache.deferredThisTick + 1
        if Diagnostics and Diagnostics.Increment then
            Diagnostics.Increment("Perception.SharedLOS.BudgetDeferred")
        end
        return false, "los_budget_deferred"
    end
    local cell = getCell and getCell() or nil
    if not cell or not LosUtil or not LosUtil.lineClear then
        return false, "los_unavailable"
    end
    cache.probesThisTick = cache.probesThisTick + 1
    if Diagnostics and Diagnostics.Increment then
        Diagnostics.Increment("Perception.SharedLOS.Probes")
    end
    local result = LosUtil.lineClear(cell, ox, oy, oz, tx, ty, tz, false)
    local resultName = string.lower(tostring(result or ""))
    local maxEntries = math.max(64, math.floor(
        tonumber(Const and Const.PERCEPTION_LOS_CACHE_MAX) or 512
    ))
    if cache.count >= maxEntries then
        cache.entries = {}
        cache.count = 0
    end
    cache.entries[key] = resultName
    cache.count = cache.count + 1
    return isVisibleResultName(resultName), resultName
end

function Perception.CanSeeWorldObject(record, targetObject, options)
    local observer
    if not record or not targetObject then
        return false
    end
    observer = Registry and Registry.GetLiveZombie and Registry.GetLiveZombie(record.id) or nil
    if not observer or (observer.isDead and observer:isDead()) then
        return false
    end
    if math.abs(observer:getZ() - targetObject:getZ()) >= 1 then
        return false
    end
    return Perception.CheckTileLOS(
        observer:getX(),
        observer:getY(),
        observer:getZ(),
        targetObject:getX(),
        targetObject:getY(),
        targetObject:getZ(),
        options
    )
end

local UNREACHABLE_ASSIST_BACKOFF_MS = 8000
local UNREACHABLE_ASSIST_MAX_KEYS = 16

local function assistTargetKey(kind, id)
    if id == nil or tostring(id) == "" then return nil end
    return tostring(kind or "zombie") .. ":" .. tostring(id)
end

function Perception.SuppressUnreachableAssist(record, target, now, ttlMs)
    if type(record) ~= "table" or type(target) ~= "table" then return false end
    local id = target.zombieId or target.id or target.onlineID or target.actorId
    local key = assistTargetKey(target.kind, id)
    if not key then return false end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    local duration = tonumber(ttlMs)
        or tonumber(Const and Const.UNREACHABLE_ASSIST_BACKOFF_MS)
        or UNREACHABLE_ASSIST_BACKOFF_MS
    record.runtime = record.runtime or {}
    local map = record.runtime.unreachableAssistUntil
    if type(map) ~= "table" then
        map = {}
        record.runtime.unreachableAssistUntil = map
    end
    local count = 0
    for k, exp in pairs(map) do
        if (tonumber(exp) or 0) <= now then
            map[k] = nil
        else
            count = count + 1
        end
    end
    if count >= UNREACHABLE_ASSIST_MAX_KEYS and map[key] == nil then
        for k in pairs(map) do
            map[k] = nil
            break
        end
    end
    map[key] = now + duration
    return true
end

function Perception.IsAssistTargetSuppressed(record, kind, id, now)
    local map = type(record) == "table" and record.runtime
        and record.runtime.unreachableAssistUntil or nil
    if type(map) ~= "table" then return false end
    local key = assistTargetKey(kind, id)
    if not key then return false end
    local exp = tonumber(map[key])
    if not exp then return false end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    if now < exp then
        return true
    end
    map[key] = nil
    return false
end

function Internal.BuildZombieTarget(
    record,
    zombie,
    distSq,
    visibilityKind,
    knownZombieId
)
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    local zombieId = knownZombieId
        or (modData and modData.PNC_ZombieID or nil)
    if not Perception.IsActualZombieBody(zombie) then
        return nil
    end
    if not zombieId and Spatial and Spatial.GetZombieID then
        zombieId = Spatial.GetZombieID(zombie)
    end
    if not zombieId then
        return nil
    end
    local target = {
        kind = "zombie",
        zombie = zombie,
        zombieId = zombieId,
        x = zombie:getX(),
        y = zombie:getY(),
        z = zombie:getZ(),
        distSq = distSq,
        visible = true,
        visibilityKind = visibilityKind or "clear",
        lastSeenAt = Core.Now(),
    }
    target.threatening = Perception.IsTargetThreatening(record, target)
    target.zombie = nil
    return target
end

function Internal.CollectEnemyZombies(record, radius)
    local zombies
    local results = {}
    local i
    local zombie
    local distSq
    local visible
    local visibilityKind
    if not record or not Perception.GetZombieCandidatesAt then
        return results
    end
    radius = tonumber(radius) or Const.ZOMBIE_TARGET_RADIUS
    if Perception.GetVisibleZombieEntries then
        return Perception.GetVisibleZombieEntries(record, radius)
    end
    zombies = Perception.GetZombieCandidatesAt
        and Perception.GetZombieCandidatesAt(
            record.x,
            record.y,
            record.z,
            radius,
            "visibility:" .. tostring(record.id or record),
            tonumber(Const.PERCEPTION_CANDIDATE_CACHE_MS) or 100,
            0,
            Core.Now()
        ) or {}
    local svc = PNC.PerceptionService
    local useConeFilter = svc and type(svc.PassesBodyVisionCone) == "function"
    local observer = useConeFilter and Registry and Registry.GetLiveZombie
        and Registry.GetLiveZombie(record.id) or nil
    local profile = useConeFilter and svc.GetProfile and svc.GetProfile(record) or nil
    for i = 1, #zombies do
        zombie = zombies[i]
        if zombie and (not zombie:isDead()) and (not Core.IsManagedNPCBody(zombie)) and math.abs(zombie:getZ() - record.z) < 1 then
            distSq = Core.DistanceSq(record.x, record.y, zombie:getX(), zombie:getY())
            local inCone = distSq <= (radius * radius)
                and (not useConeFilter or svc.PassesBodyVisionCone(record, zombie, profile, observer, { radius = radius }))
            if inCone then
                visible, visibilityKind = Perception.CanSeeWorldObject(
                    record,
                    zombie,
                    BUDGETED_LOS_OPTS
                )
                if visibilityKind == "los_budget_deferred" then
                    break
                end
                if visible then
                    results[#results + 1] = {
                        zombie = zombie,
                        distSq = distSq,
                        visibilityKind = visibilityKind,
                    }
                end
            end
        end
    end
    return results
end
