-- Motion provider: failure handling, special navigation blocks, follow repath, and native fallback.

local Internal = PNC.PathService.Internal
local Diagnostics = PNC.PerformanceScalingDiagnostics
local Const = PNC.Const or {}

local Recovery = {}
Internal.NativeRecovery = Recovery

local function isFollowOwnerLane(lane)
    if not lane then return false end
    -- A companion can retain ORDER_FOLLOW while combat temporarily owns its
    -- movement. Classifying by the standing order makes melee slots, kites and
    -- fire-lane moves use FollowOwner's endless native-repath policy, which is
    -- exactly the MP circling/timeout loop seen in live logs. Only movement
    -- actually requested by the follow-owner lane gets that recovery policy.
    return string.sub(tostring(lane.intentReason or ""), 1, 12)
        == "follow_owner"
end

local function followNativeRetryJitterMs(record, lane, retryCount)
    local spread = math.max(
        0,
        tonumber(Const.FOLLOW_NATIVE_REPATH_JITTER_MS) or 0
    )
    if spread <= 0 then
        return 0
    end
    if lane.followNativeRecoverySeed == nil then
        local key = tostring(record and (record.id or record.npcId) or "follow")
        local hash = 0
        for index = 1, #key do
            hash = (hash * 33 + (string.byte(key, index) or 0)) % 100000
        end
        lane.followNativeRecoverySeed = hash
    end
    return (lane.followNativeRecoverySeed + ((retryCount or 1) * 73))
        % (spread + 1)
end

local function isCampAnchorLane(lane)
    if not lane then return false end
    -- Scope strictly to camp_anchor movement so camp defenders executing
    -- combat kites/approaches stay on engine_path instead of dropping into
    -- fake_locomotion fallback.
    return tostring(lane.intentReason or "") == "camp_anchor"
end

local function auditTraversal(record, eventName, zombie, lane, extra)
    local presence = PNC.Presence
    local fields
    if not presence or not presence.LogTraversal then
        return
    end
    fields = {
        "goal=" .. tostring(lane and lane.goal
            and Internal.describeGoal(lane.goal) or "nil"),
        "targetKind=" .. tostring(lane and lane.targetKind or "nil"),
        "targetValidation=" .. tostring(
            lane and lane.targetValidation or "nil"
        ),
        "ownerMode=" .. tostring(lane and lane.ownerMode or "nil"),
        "noProgress=" .. tostring(lane and lane.noProgressCount or 0),
    }
    for _, field in ipairs(extra or {}) do
        fields[#fields + 1] = tostring(field)
    end
    presence.LogTraversal(record, eventName, zombie, fields)
end

local function requestTraversalHandoff(record, zombie, lane, reason)
    -- Travel owns its elapsed-time handoff policy. FollowOwner also has a
    -- durable owner target and an existing range-based live/abstract policy;
    -- Presence owns the range-based live/abstract transition. Do not invoke
    -- it for a durable Travel journey, which has its own elapsed-time
    -- projection and handoff policy; FollowOwner is intentionally allowed
    -- through so a far/stalled live body can return to the existing abstract
    -- owner-follow lane instead of being converted to fake locomotion.
    if record and record.travel then
        return false
    end
    if PNC.Presence and PNC.Presence.RequestTraversalHandoff
        and PNC.Presence.RequestTraversalHandoff(record, reason)
    then
        auditTraversal(record, "handoff_requested", zombie, lane, {
            "reason=" .. tostring(reason or "movement_stall"),
            "lane=non_travel",
        })
        return true
    end
    return false
end

local activateNativeFallback

local function handleSpecialNavigationBlock(
    record,
    zombie,
    lane,
    now,
    reason,
    enginePlanner
)
    local navigation = record and record.runtime
        and record.runtime.localNavigation or nil
    local subKind = navigation and navigation.activeSubGoalKind or nil
    if subKind == "indoor_egress_door"
        or subKind == "indoor_egress_window"
        or subKind == "indoor_entry_door"
        or subKind == "indoor_entry_window"
    then
        local isDoorSub = subKind == "indoor_egress_door"
            or subKind == "indoor_entry_door"
        local eg = record and record.runtime and record.runtime.indoorEgress or nil
        local doorKey = eg and (tostring(eg.outX or "") .. ":" .. tostring(eg.outY or "")) or subKind
        if isDoorSub and reason ~= "door_refused" and reason ~= "locked" then
            if lane._doorSubGoalFailKey ~= doorKey then
                lane._doorSubGoalFailKey = doorKey
                lane._doorSubGoalFailures = 1
            else
                lane._doorSubGoalFailures = (tonumber(lane._doorSubGoalFailures) or 0) + 1
            end
            if lane._doorSubGoalFailures < 2 then
                if enginePlanner and enginePlanner.Invalidate then
                    enginePlanner.Invalidate(record, "egress_door_retry", zombie)
                end
                lane.noProgressCount = 0
                lane.lastGoalProgressAt = now
                lane.lastProgressAt = now
                return true, "egress_door_retry"
            end
        end
        lane._doorSubGoalFailKey = nil
        lane._doorSubGoalFailures = 0
        if PNC.IndoorEgressResolver
            and PNC.IndoorEgressResolver.BlacklistCurrentExit
        then
            PNC.IndoorEgressResolver.BlacklistCurrentExit(record, now, reason)
        end
        if enginePlanner and enginePlanner.Invalidate then
            enginePlanner.Invalidate(record, "egress_exit_blacklisted", zombie)
        end
        lane.noProgressCount = 0
        lane.lastGoalProgressAt = now
        lane.lastProgressAt = now
        return true, "egress_exit_blacklisted"
    end
    if subKind == "loaded_portal" then
        if PNC.LoadedPortalProjector
            and PNC.LoadedPortalProjector.MarkPortalFailed
        then
            PNC.LoadedPortalProjector.MarkPortalFailed(
                record,
                navigation.requestX,
                navigation.requestY,
                navigation.requestZ,
                now
            )
        end
        if enginePlanner and enginePlanner.Invalidate then
            enginePlanner.Invalidate(record, "portal_reprobe", zombie)
        end
        lane.noProgressCount = 0
        lane.lastGoalProgressAt = now
        lane.lastProgressAt = now
        return true, "portal_reprobe"
    end
    if navigation and (
        navigation.lastPlanReason == "trapped_indoor"
        or navigation.lastPlanReason == "trapped_upper_floor"
    ) then
        lane.ownerMode = "trapped_indoor"
        lane.noProgressCount = 0
        lane.lastGoalProgressAt = now
        if now >= (tonumber(lane.visualMovingUntil) or 0) then
            Internal.applyHoldAnimation(zombie, record, lane)
        end
        return true, "trapped_indoor"
    end
    local projector = PNC.LoadedPortalProjector
    if projector and projector.ShouldBlockWallGrindFallback
        and projector.ShouldBlockWallGrindFallback(record, lane, navigation, zombie)
    then
        if enginePlanner and enginePlanner.Invalidate then
            enginePlanner.Invalidate(record, reason or "unloaded_replan", zombie)
        end
        lane.noProgressCount = 0
        lane.lastGoalProgressAt = now
        if navigation and navigation.lastPlanReason == "at_loaded_boundary" then
            record.runtime = record.runtime or {}
            record.runtime.boundaryDepartureReady = true
            record.runtime.boundaryDepartureAt = now
            record.runtime.forcePresenceCheck = true
            if PNC.SimulationClock and PNC.SimulationClock.Wake then
                PNC.SimulationClock.Wake(record, "presence", now)
            end
            if not record.travel then
                requestTraversalHandoff(record, zombie, lane, "at_loaded_boundary")
            end
            return true, "boundary_departure"
        end
        return true, "native_repath"
    end
    return false, nil
end

local function scheduleFollowNativeRepath(
    record,
    zombie,
    lane,
    now,
    reason,
    enginePlanner
)
    local goalRevision = tonumber(lane.goalRevision) or 0
    if lane.followNativeRecoveryGoalRevision ~= goalRevision then
        lane.followNativeRecoveryGoalRevision = goalRevision
        lane.followNativeRecoveryCount = 0
        lane.nativeBackoffUntil = 0
    end
    local existingBackoffUntil = tonumber(lane.nativeBackoffUntil) or 0
    if existingBackoffUntil > now then
        lane.ownerMode = "native_backoff"
        lane.lastRecoveryReason = "follow_native_repath_backoff"
        return true, "native_repath_backoff"
    end

    -- Lane revisions are intentionally cheap for a moving owner, but they
    -- must not reset the failure budget. Keep a record-level streak across
    -- revisions and clear it only when distance-to-goal actually improves.
    local runtime = record and (record.runtime or {}) or {}
    if record then record.runtime = runtime end
    local followState = runtime.followState or {}
    runtime.followState = followState
    local failureWindow = math.max(
        1000,
        tonumber(Const.FOLLOW_NATIVE_FAILURE_WINDOW_MS) or 15000
    )
    local lastFailureAt = tonumber(followState.nativeFailureAt) or -math.huge
    if now - lastFailureAt > failureWindow then
        followState.nativeFailureStreak = 0
    end
    followState.nativeFailureAt = now
    followState.nativeFailureStreak =
        (tonumber(followState.nativeFailureStreak) or 0) + 1
    if followState.nativeFailureStreak >= math.max(
        2,
        tonumber(Const.FOLLOW_NATIVE_FAILURES_BEFORE_FALLBACK) or 3
    ) then
        followState.nativeFailureStreak = 0
        activateNativeFallback(
            record,
            lane,
            now,
            reason or "follow_native_repath_exhausted"
        )
        lane.lastProgressAt = now
        lane.lastGoalProgressAt = now
        lane.noProgressCount = 0
        if Internal.clearNativeGoalBlock then
            Internal.clearNativeGoalBlock(lane)
        end
        return true, "native_path_fallback"
    end

    local retryCount = math.min(
        8,
        (tonumber(lane.followNativeRecoveryCount) or 0) + 1
    )
    local retryDelay = math.max(
        250,
        tonumber(Const.FOLLOW_PATH_BLOCKED_COOLDOWN_MS)
            or tonumber(Const.ENGINE_PATH_REPLAN_MS)
            or 1000
    )
    local retryJitter = followNativeRetryJitterMs(
        record,
        lane,
        retryCount
    )
    local planner = enginePlanner or PNC.EnginePathPlanner
    if planner and planner.Invalidate then
        planner.Invalidate(record, reason or "follow_native_repath", zombie)
    end
    lane.followNativeRecoveryCount = retryCount
    lane.lastNavigationInvalidatedAt = now
    lane.nativeBackoffUntil = now
        + retryDelay * math.min(4, retryCount)
        + retryJitter
    lane.ownerMode = "native_backoff"
    lane.lastRecoveryReason = "follow_native_repath"
    lane.lastRecoverAt = now
    lane.lastProgressAt = now
    lane.lastGoalProgressAt = now
    lane.noProgressCount = 0
    lane.nativeStallRecoveryCount = 0
    lane.blockReason = nil
    if Internal.clearNativeGoalBlock then
        Internal.clearNativeGoalBlock(lane)
    end
    if Diagnostics and type(Diagnostics.Increment) == "function" then
        Diagnostics.Increment("Pathing.Replans")
        Diagnostics.Increment("Pathing.Retries")
    end
    auditTraversal(record, "native_repath", zombie, lane, {
        "reason=" .. tostring(reason or "follow_native_repath"),
        "retry=" .. tostring(retryCount),
        "jitterMs=" .. tostring(retryJitter),
        "policy=follow_native_provider",
    })
    return true, "native_repath"
end

activateNativeFallback = function(record, lane, now, reason)
    local router = PNC.NavigationRouter
    local durationMs = math.max(
        1000,
        tonumber(Const.ENGINE_PATH_FALLBACK_COOLDOWN_MS)
            or tonumber(Const.NATIVE_STALL_BACKOFF_MS)
            or 5000
    )
    if router and router.ActivateFallback then
        router.ActivateFallback(record, reason, durationMs)
    end
    -- The current lane is already active. Drop only its native provider so
    -- the very next PathService pump can use the bounded scripted mover;
    -- tasking keeps the same lease and destination during recovery.
    lane.navigationProvider = nil
    lane.navigationPolicy = "fallback"
    lane.ownerMode = "fake_locomotion"
    lane.nativeBackoffUntil = 0
    lane.fallbackCount = (tonumber(lane.fallbackCount) or 0) + 1
    lane.recoveryCount = (tonumber(lane.recoveryCount) or 0) + 1
    lane.lastRecoveryReason = tostring(reason or "native_path_fallback")
    lane.lastRecoverAt = now
    if Diagnostics then
        Diagnostics.Increment("Pathing.NativeFallbacks")
    end
    auditTraversal(record, "native_fallback", nil, lane, {
        "reason=" .. tostring(reason or "native_path_fallback"),
    })
end

local function handleNativeFailure(
    record,
    zombie,
    lane,
    now,
    nativeState,
    enginePlanner
)
    lane.ownerMode = "engine_path_waiting"
    lane.lastStepAt = now
    lane.lastStepDistance = 0
    lane.lastStepLabel = nativeState
    local specialHandled, specialState = handleSpecialNavigationBlock(
        record, zombie, lane, now, nativeState, enginePlanner
    )
    if specialHandled then
        return true, specialState
    end
    if isFollowOwnerLane(lane) then
        -- A follow failure is a native-provider failure, not an order
        -- failure. Keep the engine_path provider and let its normal bounded
        -- retry acquire a fresh route. Activating the direct provider here
        -- made visible followers use fake locomotion after one transient
        -- Behavior2 failure.
        return scheduleFollowNativeRepath(
            record,
            zombie,
            lane,
            now,
            nativeState or "native_path_failed",
            enginePlanner
        )
    end
    if isCampAnchorLane(lane) then
        auditTraversal(record, "native_route_failed", zombie, lane, {
            "reason=" .. tostring(nativeState or "native_path_failed"),
            "policy=follow_or_camp_fallback",
        })
        -- Follow and camp are durable local movement commands. Native
        -- failure is a provider failure, not an order failure: keep the lane
        -- alive and give the scripted mover the same destination so it can
        -- approach/interact with a doorway or recover from stale engine
        -- ownership state.
        activateNativeFallback(
            record,
            lane,
            now,
            nativeState or "native_path_failed"
        )
        lane.lastProgressAt = now
        lane.lastGoalProgressAt = now
        lane.noProgressCount = 0
        if Internal.clearNativeGoalBlock then
            Internal.clearNativeGoalBlock(lane)
        end
        Internal.logMoveWarning(
            record,
            zombie,
            lane,
            "native_path_fallback",
            nativeState or "native_path_failed",
            "goal=" .. Internal.describeGoal(lane.goal)
        )
        return true, "native_path_fallback"
    end
    if Internal.noteNativeGoalFailure
        and Internal.noteNativeGoalFailure(lane, lane.goal, now)
    then
        if requestTraversalHandoff(
            record,
            zombie,
            lane,
            nativeState or "native_path_unreachable"
        ) then
            return true, "presence_handoff_requested"
        end
        Internal.logMoveWarning(
            record,
            zombie,
            lane,
            "native_goal_blocked",
            "failure_limit",
            "goal=" .. Internal.describeGoal(lane.goal)
        )
        return Internal.completeMove(
            zombie,
            record,
            lane,
            "blocked",
            "native_path_unreachable"
        )
    end
    if now >= (tonumber(lane.visualMovingUntil) or 0) then
        Internal.applyHoldAnimation(zombie, record, lane)
    end
    return true, nativeState
end

Recovery.IsFollowOwnerLane = isFollowOwnerLane
Recovery.AuditTraversal = auditTraversal
Recovery.RequestTraversalHandoff = requestTraversalHandoff
Recovery.HandleSpecialNavigationBlock = handleSpecialNavigationBlock
Recovery.ScheduleFollowNativeRepath = scheduleFollowNativeRepath
Recovery.ActivateNativeFallback = activateNativeFallback
Recovery.HandleNativeFailure = handleNativeFailure
