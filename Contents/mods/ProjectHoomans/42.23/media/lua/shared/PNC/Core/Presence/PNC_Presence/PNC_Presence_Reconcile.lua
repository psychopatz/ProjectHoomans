local Presence = PNC.Presence
local Internal = Presence.Internal
local Core = PNC.Core
local Const = PNC.Const
local Spatial = PNC.SpatialIndex
local Registry = PNC.Registry
local Audit = Internal.PresenceDiagnostics
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

function Presence.Reconcile(record)
    local nearest
    local bodyLost
    local shouldMaterialize
    local materializeReason
    local shouldAbstract
    if record.alive == false then return end
    -- A live shell that left the loaded world must be released before anything
    -- else. ShouldMaterialize is consulted first and its forceLive branch
    -- returns true for an already-live record, so Materialize short-circuits
    -- and the abstraction lane would never run: the record would stay paired
    -- with a body the engine already virtualized into an anonymous husk.
    bodyLost = record.presenceState == Const.PRESENCE_LIVE
        and PNC.BodyLifecycle
        and PNC.BodyLifecycle.IsRecordBodyLost
        and PNC.BodyLifecycle.IsRecordBodyLost(record) == true
    if bodyLost then
        if Presence.LogTraversal then
            Presence.LogTraversal(record, "body_lease_lost", nil, {
                "reason=body_lost",
            })
        end
        Presence.Abstract(record, "body_lost")
        return
    end
    nearest = Internal.FindNearestPlayer(record)
    record.runtime = record.runtime or {}
    record.runtime.nearestPlayerDistSq = nearest and nearest.distSq or nil
    record.runtime.lastPresenceCheckAt = Core.Now()
    record.runtime.forcePresenceCheck = nil
    record.runtime.materializeWakeAt = nil
    shouldMaterialize, materializeReason = Presence.ShouldMaterialize(
        record,
        nearest
    )
    shouldAbstract = not shouldMaterialize
        and Presence.ShouldAbstract(record, nearest)
    if record.presenceState == Const.PRESENCE_ABSTRACT
        and Audit
        and Audit.LogDecision
    then
        Audit.LogDecision(record,
            shouldMaterialize and "allow" or "block",
            materializeReason,
            nearest,
            {
                indexed = Internal.lastInterestIndexed,
                fallback = Internal.lastInterestUsedRegistryFallback,
                schedulerDueAt = record.runtime
                    and record.runtime.schedulerDueAt,
            })
    end
    if shouldMaterialize and record.presenceState ~= Const.PRESENCE_LIVE then
        local inServerTick = PNC.Server and PNC.Server.Internal
            and PNC.Server.Internal.InTick == true
        local nowMs = inServerTick and Core.Now and Core.Now() or 0
        local isForced = materializeReason == "force_live"
            or (record.runtime and record.runtime.forceLive == true)
        if inServerTick and not isForced and nowMs > 0
            and tonumber(Internal._lastAutoMaterializeTickAt) == nowMs
        then
            record.runtime.materializeRetryAt = nowMs + 150
            return
        end
        if inServerTick and not isForced and nowMs > 0 then
            Internal._lastAutoMaterializeTickAt = nowMs
        end
        if Presence.LogTraversal then
            Presence.LogTraversal(record, "presence_decision", nil, {
                "decision=materialize",
                "reason=range_enter",
            })
        end
        Presence.Materialize(record, "range_enter", nearest)
    elseif shouldAbstract then
        if Presence.LogTraversal then
            Presence.LogTraversal(record, "presence_decision", nil, {
                "decision=abstract",
                "reason=range_exit",
            })
        end
        Presence.Abstract(record, "range_exit")
    end
end

local function collectCandidate(
    seen, ordered, record, player, radiusSq, source
)
    local distSq
    local entry
    if not record or not record.id or record.alive == false
        or record.presenceState ~= Const.PRESENCE_ABSTRACT
    then
        return
    end
    distSq = Core.DistanceSq(
        record.x, record.y, player:getX(), player:getY()
    )
    if distSq > radiusSq then return end
    entry = seen[record.id]
    if not entry then
        entry = {
            record = record,
            distSq = distSq,
            source = source or "spatial",
        }
        seen[record.id] = entry
        ordered[#ordered + 1] = entry
    elseif distSq < entry.distSq then
        entry.distSq = distSq
        if source == "spatial" then entry.source = source end
    end
end

local function candidatePriority(record)
    local runtime = record and record.runtime or nil
    if runtime and runtime.forceLive == true then
        return 3
    end
    local order = record and record.orderSpec or nil
    if order
        and tostring(order.kind or "") == tostring(Const.ORDER_FOLLOW or "follow")
    then
        return 2
    end
    return 1
end

local function compareCandidates(left, right)
    local leftPri = candidatePriority(left.record)
    local rightPri = candidatePriority(right.record)
    if leftPri ~= rightPri then
        return leftPri > rightPri
    end
    if left.distSq == right.distSq then
        return tostring(left.record.id) < tostring(right.record.id)
    end
    return left.distSq < right.distSq
end

local function collectCandidates(radius, useRegistryFallback)
    local seen = {}
    local ordered = {}
    local players = {}
    local candidates
    local indexedCount = 0
    local i
    Core.ForEachPlayer(function(player)
        players[#players + 1] = player
        candidates = Spatial.QueryNPCs(
            player:getX(),
            player:getY(),
            radius
        )
        indexedCount = indexedCount + #candidates
        for i = 1, #candidates do
            collectCandidate(
                seen,
                ordered,
                candidates[i],
                player,
                radius * radius,
                "spatial"
            )
        end
    end)
    if useRegistryFallback and Registry and Registry.ForEach then
        Registry.ForEach(function(record)
            local player
            for i = 1, #players do
                player = players[i]
                collectCandidate(
                    seen,
                    ordered,
                    record,
                    player,
                    radius * radius,
                    "registry_fallback"
                )
            end
        end)
    end
    PCUtil.sort(ordered, compareCandidates)
    return ordered, #players, indexedCount, players
end

local function promoteNearbyCoreCandidates(
    seen,
    ordered,
    players,
    radius,
    now
)
    local coreProvider = PNC.Persistence and PNC.Persistence.CoreProvider or nil
    if not coreProvider
        or type(coreProvider.QueryPromotionCandidates) ~= "function"
        or type(coreProvider.PromoteCoreActor) ~= "function"
        or type(players) ~= "table"
        or #players == 0
    then
        return 0
    end

    local maxPerRefresh = math.max(
        1,
        math.floor(tonumber(Const.CORE_PROMOTE_MAX_PER_REFRESH) or 1)
    )
    local globalMax = math.max(
        1,
        math.floor(tonumber(Const.LIVE_BODY_MAX_GLOBAL) or 32)
    )
    local playerMax = math.max(
        1,
        math.floor(tonumber(Const.LIVE_BODY_MAX_PER_PLAYER) or 20)
    )
    local liveTotal = 0
    if Registry and type(Registry.ForEachLive) == "function" then
        Registry.ForEachLive(function()
            liveTotal = liveTotal + 1
        end)
    end
    local capLimit = math.min(globalMax, playerMax * math.max(1, #players))
    local headroom = math.max(0, capLimit - liveTotal - #ordered)
    local budget = math.min(maxPerRefresh, headroom)
    local auditDiag = PNC.PerformanceScalingDiagnostics
    local auditEnabled = auditDiag
        and type(auditDiag.IsPresenceTraversalAuditEnabled) == "function"
        and auditDiag.IsPresenceTraversalAuditEnabled() == true
        and type(auditDiag.LogPresenceTraversal) == "function"
    if budget <= 0 then
        if auditEnabled then
            auditDiag.LogPresenceTraversal("core_promotion_budget_exhausted", {
                "liveTotal=" .. tostring(liveTotal),
                "ordered=" .. tostring(#ordered),
                "capLimit=" .. tostring(capLimit),
            })
        end
        return 0
    end

    local candidates = coreProvider.QueryPromotionCandidates(
        players, radius, now, PsychopatzCore
    )
    if type(candidates) ~= "table" or #candidates == 0 then
        return 0
    end

    local promoted = 0
    for i = 1, #candidates do
        if promoted >= budget then break end
        local entry = candidates[i]
        if entry and entry.actorId and not seen[entry.actorId] then
            local record, promoteReason = coreProvider.PromoteCoreActor(
                entry.actorId,
                PsychopatzCore,
                { reason = "presence_interest" }
            )
            if record then
                if tonumber(entry.projectedX) and tonumber(entry.projectedY) then
                    record.x = tonumber(entry.projectedX)
                    record.y = tonumber(entry.projectedY)
                    record.z = tonumber(entry.projectedZ) or tonumber(record.z) or 0
                end
                if auditEnabled then
                    auditDiag.LogPresenceTraversal("core_promotion_accepted", {
                        "actor=" .. tostring(entry.actorId),
                        "dist=" .. tostring(math.floor(math.sqrt(tonumber(entry.distSq) or 0))),
                        "pos=" .. tostring(math.floor(tonumber(record.x) or 0)) .. "," .. tostring(math.floor(tonumber(record.y) or 0)),
                        "projected=" .. tostring(tonumber(entry.projectedX) ~= nil),
                        "reason=" .. tostring(promoteReason or "promoted"),
                    })
                end
                local candidateEntry = {
                    record = record,
                    distSq = entry.distSq,
                    source = "core_spatial",
                }
                seen[record.id] = candidateEntry
                ordered[#ordered + 1] = candidateEntry
                promoted = promoted + 1
            elseif auditEnabled then
                auditDiag.LogPresenceTraversal("core_promotion_rejected", {
                    "actor=" .. tostring(entry.actorId),
                    "dist=" .. tostring(math.floor(math.sqrt(tonumber(entry.distSq) or 0))),
                    "reason=" .. tostring(promoteReason or "promote_nil"),
                })
            end
        end
    end

    if promoted > 0 then
        PCUtil.sort(ordered, compareCandidates)
    end
    return promoted
end

local function wakeCandidates(ordered, now)
    local slotMs = tonumber(PNC.Scheduler and PNC.Scheduler.SLOT_MS)
        or 50
    local startupState = PNC.BodyLifecycle
        and PNC.BodyLifecycle.StartupCleanup or nil
    local settleUntil = startupState and startupState.complete == true
        and tonumber(startupState.settleUntil) or 0
    local burstUntil = startupState and startupState.complete == true
        and ((tonumber(startupState.completedAt) or 0)
            + (tonumber(Const.BODY_SHELL_STARTUP_BURST_MS) or 5000))
        or 0
    local inStartupBurst = settleUntil > 0 and now <= burstUntil
    local spacingMs = inStartupBurst
        and math.max(
            slotMs,
            tonumber(Const.BODY_SHELL_STARTUP_MATERIALIZE_SPACING_MS) or 250
        )
        or slotMs
    local baseAt = settleUntil > now and settleUntil or now
    local maxNewWakes = math.max(
        8,
        (tonumber(Const.MATERIALIZE_MAX_PER_TICK) or 2) * 5
    )
    local woken = 0
    local i
    local entry
    local record
    for i = 1, #ordered do
        entry = ordered[i]
        record = entry.record
        record.runtime = record.runtime or {}
        record.runtime.nearestPlayerDistSq = entry.distSq
        record.runtime.presenceInterestSource = entry.source
        record.runtime.presenceInterestIndexed = entry.source == "spatial"
        record.runtime.presenceInterestFallback =
            entry.source == "registry_fallback"
        local retryAt = tonumber(record.runtime.materializeRetryAt) or 0
        -- Interest refresh runs before PopDue. Keep the wake until Reconcile
        -- consumes it, even when it is already due or the scheduler is busy.
        local hasPendingWake = (retryAt > now)
            or record.runtime.materializeWakeAt ~= nil
        if not hasPendingWake and woken < maxNewWakes then
            woken = woken + 1
            local wakeClockAt = baseAt
            local targetAt = baseAt + (woken * spacingMs)
            if inStartupBurst then
                local nextMatAt = tonumber(startupState.nextMaterializeAt) or 0
                if nextMatAt > wakeClockAt then
                    wakeClockAt = nextMatAt
                end
                targetAt = wakeClockAt + ((woken - 1) * spacingMs)
            end
            record.runtime.forcePresenceCheck = true
            record.runtime.materializeWakeAt = targetAt
            if PNC.SimulationClock and PNC.SimulationClock.Wake then
                PNC.SimulationClock.Wake(record, "presence", wakeClockAt)
            end
            if PNC.Scheduler and PNC.Scheduler.Schedule then
                PNC.Scheduler.Schedule(record, targetAt)
            end
        end
    end
end

function Presence.RefreshMaterializationCandidates(now, force)
    local ordered
    local count
    local playerCount
    local indexedCount
    local players
    local useRegistryFallback
    local indexWasReady
    local promotedCount = 0
    local radius = tonumber(Const.MATERIALIZE_DISTANCE) or 28
    now = tonumber(now) or Core.Now()
    Internal.lastRefreshPromotions = 0
    if force ~= true
        and now - (tonumber(Internal.LastInterestRefreshAt) or 0)
            < (tonumber(Const.PRESENCE_INTEREST_REFRESH_MS) or 250)
    then
        return 0
    end
    Internal.LastInterestRefreshAt = now
    if not Spatial or not Spatial.QueryNPCs then return 0 end
    indexWasReady = Spatial.NPCInitialized == true
    if Spatial.Rebuild and (not indexWasReady or Spatial.LastRebuildAt ~= now) then
        -- Rebuild before querying. On a relog the registry can be loaded while
        -- the index is still empty; querying first creates a one-tick blind
        -- spot and makes the nearby NPC look permanently abstract.
        Spatial.Rebuild(now, false)
    end
    useRegistryFallback = not indexWasReady
        or Spatial.NPCInitialized ~= true
        or Internal.LastRegistryFallbackAt == nil
        or now - (tonumber(Internal.LastRegistryFallbackAt) or 0) >= (tonumber(Const.PRESENCE_REGISTRY_FALLBACK_MS) or 15000)
    ordered, playerCount, indexedCount, players = collectCandidates(
        radius,
        useRegistryFallback
    )
    if useRegistryFallback then
        Internal.LastRegistryFallbackAt = now
    end
    local seen = {}
    for i = 1, #ordered do
        if ordered[i] and ordered[i].record and ordered[i].record.id then
            seen[ordered[i].record.id] = ordered[i]
        end
    end
    local promoInterval = tonumber(Const.CORE_PROMOTE_REFRESH_MS) or 1500
    local lastPromoAt = tonumber(Internal.LastCorePromoteAt) or 0
    local shouldPromote = (force == true)
        or (lastPromoAt == 0)
        or (now < lastPromoAt)
        or ((now - lastPromoAt) >= promoInterval)
    if force ~= true and useRegistryFallback == true then
        shouldPromote = false
    end
    if not shouldPromote and type(Internal.LastCorePromotePlayers) == "table" then
        local prev = Internal.LastCorePromotePlayers
        if #prev ~= #players then
            shouldPromote = true
        else
            for pi = 1, #players do
                local pl = players[pi]
                local pp = prev[pi]
                if pl and pp and pl.getX and pl.getY then
                    local dx = pl:getX() - pp.x
                    local dy = pl:getY() - pp.y
                    if (dx * dx + dy * dy) >= 64 then
                        shouldPromote = true
                        break
                    end
                end
            end
        end
    end
    if shouldPromote then
        Internal.LastCorePromoteAt = now
        local snapPlayers = {}
        for pi = 1, #players do
            local pl = players[pi]
            if pl and pl.getX and pl.getY then
                snapPlayers[pi] = { x = pl:getX(), y = pl:getY() }
            end
        end
        Internal.LastCorePromotePlayers = snapPlayers
        promotedCount = promoteNearbyCoreCandidates(
            seen, ordered, players, radius, now
        )
    else
        promotedCount = 0
    end
    Internal.lastRefreshPromotions = promotedCount
    count = #ordered
    Internal.lastInterestIndexed = indexedCount
    Internal.lastInterestUsedRegistryFallback = useRegistryFallback
    if Audit and Audit.LogInterest then
        Audit.LogInterest(now, playerCount, indexedCount,
            useRegistryFallback, count)
    end
    wakeCandidates(ordered, now)
    return count
end
