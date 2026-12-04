-- Bounded active-zombie work set. Only zombies near a managed live body, or
-- zombies with an explicit PNC aggro/bite lease, need PNC-side updates.

PNC = PNC or {}
PNC.ZombieAggro = PNC.ZombieAggro or {}

local ZombieAggro = PNC.ZombieAggro
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Spatial = PNC.SpatialIndex
local Internal = ZombieAggro.Internal
local Diagnostics = PNC.PerformanceScalingDiagnostics

local function isForeignOwnedBody(body)
    local ownership = PNC.Compatibility
        and PNC.Compatibility.ActorOwnership or nil
    return ownership
        and ownership.IsForeignOwned
        and ownership.IsForeignOwned(body) == true
        or false
end

ZombieAggro.ActiveSet = ZombieAggro.ActiveSet or {
    byID = {},
    order = {},
    cursor = 1,
    holes = 0,
    lastRefreshAt = 0,
    pathRequestsThisPump = 0,
}

local function isLeased(entry, now)
    local zombie = entry and entry.zombie or nil
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    local bite = entry and ZombieAggro.State and ZombieAggro.State.bites
        and ZombieAggro.State.bites[entry.id] or nil
    return bite ~= nil
        or (modData and now < (tonumber(modData.PNC_AggroNPCUntil) or 0))
end

local function compact()
    local state = ZombieAggro.ActiveSet
    local compacted = {}
    local i
    local id
    for i = 1, #state.order do
        id = state.order[i]
        if id and state.byID[id] then
            compacted[#compacted + 1] = id
        end
    end
    state.order = compacted
    state.cursor = math.min(math.max(1, state.cursor), math.max(1, #compacted))
    state.holes = 0
    if Diagnostics then
        Diagnostics.Increment("ZombieAggro.Compactions")
    end
end

local function hasLiveBodies()
    local liveByID = Registry and Registry.LiveByID or nil
    if not liveByID then
        return true
    end
    for id, body in pairs(liveByID) do
        if id ~= nil and body ~= nil then
            return true
        end
    end
    return false
end

local function isEntryDue(entry, zombie, now, closeRangeSq)
    if entry.urgent == true
        or entry.nextProcessAt == nil
        or now >= (tonumber(entry.nextProcessAt) or 0)
    then
        return true
    end
    local bites = ZombieAggro.State and ZombieAggro.State.bites or nil
    if bites and bites[entry.id] ~= nil then
        return true
    end
    local currentTarget = zombie.getTarget and zombie:getTarget() or nil
    if currentTarget ~= nil and currentTarget ~= entry.targetNpcBody then
        return true
    end
    if zombie.getAttackedBy and zombie:getAttackedBy() ~= nil
        and entry.targetNpcBody == nil
    then
        return true
    end
    local targetBody = entry.targetNpcBody
    if targetBody ~= nil then
        if (targetBody.isDead and targetBody:isDead())
            or (targetBody.getSquare and targetBody:getSquare() == nil)
        then
            return true
        end
    end
    return false
end

function ZombieAggro.Activate(zombie, now, reason, ttl, skipForeignCheck)
    local state = ZombieAggro.ActiveSet
    local id
    local entry
    local isNew
    if not zombie or (skipForeignCheck ~= true and isForeignOwnedBody(zombie)) then
        return false
    end
    id = Internal.ensureZombieID(zombie)
    if not id then return false end
    id = tostring(id)
    now = tonumber(now) or Core.Now()
    entry = state.byID[id]
    isNew = entry == nil
    if isNew then
        entry = {
            id = id,
            zombie = zombie,
            urgent = true,
        }
        state.byID[id] = entry
        state.order[#state.order + 1] = id
    elseif reason == "provoked" or reason == "attacked" then
        entry.urgent = true
        entry.nextProcessAt = nil
    end
    entry.zombie = zombie
    entry.reason = reason or entry.reason or "near_npc"
    entry.expiresAt = math.max(
        tonumber(entry.expiresAt) or 0,
        now + (tonumber(ttl) or tonumber(Const.ZOMBIE_AGGRO_ACTIVE_TTL_MS) or 1500)
    )
    return true
end

function ZombieAggro.RefreshActiveSet(now, force, startedWallMs)
    local state = ZombieAggro.ActiveSet
    local candidates
    local i
    local radius = tonumber(Const.ZOMBIE_AGGRO_RADIUS) or 12
    local radiusSq = radius * radius
    local zombie
    local queryCache
    local cellSize
    local cellX
    local cellY
    local cellZ
    local cellKey
    local queryRadius
    local wallClock = type(getTimestampMs) == "function" and getTimestampMs or nil
    local maxTickMs = tonumber(Const.ZOMBIE_AGGRO_MAX_TICK_MS) or 8
    now = tonumber(now) or Core.Now()
    if force ~= true and now - (tonumber(state.lastRefreshAt) or 0)
        < (tonumber(Const.ZOMBIE_AGGRO_ACTIVE_REFRESH_MS) or 250)
    then
        return false
    end
    state.lastRefreshAt = now
    if not hasLiveBodies() then
        if state.holes >= 8 and state.holes * 2 >= #state.order then
            compact()
        end
        return true
    end
    state._queryCache = state._queryCache or {}
    state._queryCachePool = state._queryCachePool or {}
    state._queryBuffer = state._queryBuffer or {}
    state._seenForeign = state._seenForeign or {}
    state._activatedThisRefresh = state._activatedThisRefresh or {}
    queryCache = state._queryCache
    local queryCachePool = state._queryCachePool
    local poolUsed = 0
    local seenForeign = state._seenForeign
    local activatedThisRefresh = state._activatedThisRefresh
    for k in pairs(queryCache) do queryCache[k] = nil end
    for k in pairs(seenForeign) do seenForeign[k] = nil end
    for k in pairs(activatedThisRefresh) do activatedThisRefresh[k] = nil end
    cellSize = math.max(
        2,
        tonumber(Const.CLIENT_ZOMBIE_AGGRO_CELL_SIZE) or 8
    )
    -- Query from cell center with half-diagonal padding so every NPC in the
    -- same cell shares one tighter spatial query without sweeping the whole cell.
    queryRadius = radius + (cellSize * 0.75)
    if Diagnostics then
        Diagnostics.Increment("ZombieAggro.AggroRefreshes")
    end
    if Spatial and Spatial.Rebuild and Spatial.LastRebuildAttemptAt ~= now then
        Spatial.Rebuild(now, false)
    end
    if Registry and Spatial and Spatial.QueryZombies then
        local offScreenDistSq = (tonumber(Const.ZOMBIE_AGGRO_OFFSCREEN_DIST) or 22)
        offScreenDistSq = offScreenDistSq * offScreenDistSq
        local offScreenIntervalMs = tonumber(Const.ZOMBIE_AGGRO_OFFSCREEN_REFRESH_MS) or 1000
        local function processLiveRecord(record, body)
            if startedWallMs ~= nil and wallClock and maxTickMs > 0
                and (wallClock() - startedWallMs) >= maxTickMs
            then
                if Diagnostics then
                    Diagnostics.Increment("ZombieAggro.TimeBudgetYields")
                end
                return false
            end
            if record and body and record.alive ~= false then
                local rt = record.runtime
                local nearestDistSq = rt and tonumber(rt.nearestPlayerDistSq) or nil
                if nearestDistSq ~= nil and nearestDistSq > offScreenDistSq then
                    local lastOffAt = tonumber(rt._lastOffScreenAggroRefreshAt) or 0
                    if now >= lastOffAt and (now - lastOffAt) < offScreenIntervalMs then
                        return true
                    end
                    rt._lastOffScreenAggroRefreshAt = now
                end
                if Diagnostics then
                    Diagnostics.Increment("ZombieAggro.RefreshNPCs")
                end
                cellX = math.floor(body:getX() / cellSize)
                cellY = math.floor(body:getY() / cellSize)
                cellZ = math.floor(body:getZ() or 0)
                cellKey = tostring(cellX) .. ":" .. tostring(cellY)
                    .. ":" .. tostring(cellZ)
                candidates = queryCache[cellKey]
                if not candidates then
                    if Diagnostics then
                        Diagnostics.Increment("ZombieAggro.CandidateQueries")
                        if record.presenceState
                            ~= PNC.Const.PRESENCE_LIVE
                        then
                            Diagnostics.Increment(
                                "LiveAbstract.AbstractAggroQueries"
                            )
                        end
                    end
                    local queryX = (cellX + 0.5) * cellSize
                    local queryY = (cellY + 0.5) * cellSize
                    poolUsed = poolUsed + 1
                    candidates = queryCachePool[poolUsed]
                    if not candidates then
                        candidates = {}
                        queryCachePool[poolUsed] = candidates
                    end
                    local rawCandidates = Spatial.QueryZombies(
                        queryX,
                        queryY,
                        queryRadius,
                        candidates
                    )
                    if type(rawCandidates) == "table" and rawCandidates ~= candidates then
                        candidates = rawCandidates
                    end
                    queryCache[cellKey] = candidates
                end
                if Diagnostics then
                    Diagnostics.Increment(
                        "ZombieAggro.CandidateCount",
                        #candidates
                    )
                end
                for i = 1, #candidates do
                    zombie = candidates[i]
                    if zombie and not activatedThisRefresh[zombie] then
                        local foreign = seenForeign[zombie]
                        if foreign == nil then
                            foreign = isForeignOwnedBody(zombie)
                            seenForeign[zombie] = foreign
                        end
                        if not foreign
                            and math.abs(zombie:getZ() - body:getZ()) < 1
                            and Core.DistanceSq(
                                body:getX(),
                                body:getY(),
                                zombie:getX(),
                                zombie:getY()
                            ) <= radiusSq
                        then
                            activatedThisRefresh[zombie] = true
                            ZombieAggro.Activate(
                                zombie, now, "near_npc", nil, true
                            )
                        end
                    end
                end
            end
            return true
        end
        if Registry.ForEachLive then
            local timedOut = false
            Registry.ForEachLive(function(record, body)
                if timedOut then return end
                if processLiveRecord(record, body) == false then
                    timedOut = true
                end
            end)
        elseif type(Registry.LiveByID) == "table" and type(Registry.Get) == "function" then
            for npcId, body in pairs(Registry.LiveByID) do
                if processLiveRecord(Registry.Get(npcId), body) == false then
                    break
                end
            end
        end
    end
    if state.holes >= 8 and state.holes * 2 >= #state.order then
        compact()
    end
    return true
end

function ZombieAggro.PumpActiveSet(now, callback, startedWallMsOverride)
    local state = ZombieAggro.ActiveSet
    local budget = math.max(1,
        math.floor(tonumber(Const.ZOMBIE_AGGRO_MAX_PER_TICK) or 24))
    local maxTickMs = tonumber(Const.ZOMBIE_AGGRO_MAX_TICK_MS) or 8
    local wallClock = type(getTimestampMs) == "function" and getTimestampMs or nil
    local startedWallMs = startedWallMsOverride or (wallClock and wallClock() or nil)
    local orderCount = #state.order
    local visited = 0
    local processed = 0
    local id
    local entry
    local zombie
    local closeRange = (tonumber(Const.ZOMBIE_BITE_DISTANCE) or 1.2) + 1.5
    local closeRangeSq = closeRange * closeRange
    now = tonumber(now) or Core.Now()
    if type(callback) ~= "function" or orderCount <= 0 then return 0 end
    state.pathRequestsThisPump = 0
    state.pumpStartedWallMs = startedWallMs

    while processed < budget and visited < orderCount do
        if startedWallMs ~= nil and maxTickMs > 0 then
            local elapsedWall = wallClock() - startedWallMs
            if elapsedWall >= maxTickMs then
                if Diagnostics then
                    Diagnostics.Increment("ZombieAggro.TimeBudgetYields")
                end
                break
            end
        end
        if state.cursor > orderCount then state.cursor = 1 end
        id = state.order[state.cursor]
        state.cursor = state.cursor + 1
        visited = visited + 1
        entry = id and state.byID[id] or nil
        zombie = entry and entry.zombie or nil
        if entry and zombie
            and not (zombie.isDead and zombie:isDead())
            and (not zombie.getSquare or zombie:getSquare() ~= nil)
            and (now < (tonumber(entry.expiresAt) or 0)
                or isLeased(entry, now))
        then
            if isEntryDue(entry, zombie, now, closeRangeSq) then
                if isForeignOwnedBody(zombie) then
                    state.byID[id] = nil
                    state.order[state.cursor - 1] = false
                    state.holes = state.holes + 1
                else
                    entry.urgent = false
                    local cooldownMs, targetNpcBody, closeBlocked =
                        callback(zombie, now, true)
                    processed = processed + 1
                    if type(cooldownMs) == "number" and cooldownMs > 0 then
                        entry.nextProcessAt = now + cooldownMs
                    else
                        entry.nextProcessAt = nil
                    end
                    entry.targetNpcBody = targetNpcBody
                    entry.closeBlocked = closeBlocked == true
                end
            end
        elseif entry then
            state.byID[id] = nil
            state.order[state.cursor - 1] = false
            state.holes = state.holes + 1
        end
    end
    if Diagnostics then
        Diagnostics.Increment("ZombieAggro.ProcessedCount", processed)
    end
    return processed
end

function ZombieAggro.ConsumePathRequestBudget()
    local state = ZombieAggro.ActiveSet
    local maximum = math.max(
        1,
        math.floor(
            tonumber(Const.ZOMBIE_AGGRO_PATH_REQUESTS_PER_TICK) or 4
        )
    )
    local used = tonumber(state.pathRequestsThisPump) or 0
    if used >= maximum then
        return false
    end
    local maxTickMs = tonumber(Const.ZOMBIE_AGGRO_MAX_TICK_MS) or 8
    local startedWallMs = state.pumpStartedWallMs
    if startedWallMs ~= nil and used >= 1 and maxTickMs > 0
        and type(getTimestampMs) == "function"
    then
        if (getTimestampMs() - startedWallMs) >= (maxTickMs * 0.5) then
            return false
        end
    end
    state.pathRequestsThisPump = used + 1
    return true
end

function ZombieAggro.ForEachActive(callback)
    local state = ZombieAggro.ActiveSet
    local i
    local id
    local entry
    if type(callback) ~= "function" then return end
    for i = 1, #state.order do
        id = state.order[i]
        entry = id and state.byID[id] or nil
        if entry and entry.zombie and not isForeignOwnedBody(entry.zombie) then
            callback(entry.zombie, entry)
        end
    end
end
