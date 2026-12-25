-- Motion provider: progress accounting and watchdog policy for native engine paths.

local Internal = PNC.PathService.Internal
local Diagnostics = PNC.PerformanceScalingDiagnostics
local Const = PNC.Const or {}

require "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativeRecovery"
local Recovery = Internal.NativeRecovery
local isFollowOwnerLane = Recovery.IsFollowOwnerLane
local auditTraversal = Recovery.AuditTraversal
local requestTraversalHandoff = Recovery.RequestTraversalHandoff
local handleSpecialNavigationBlock = Recovery.HandleSpecialNavigationBlock
local scheduleFollowNativeRepath = Recovery.ScheduleFollowNativeRepath
local activateNativeFallback = Recovery.ActivateNativeFallback
local handleNativeFailure = Recovery.HandleNativeFailure

local function recordPhysicalStep(
    lane,
    now,
    fromX,
    fromY,
    fromZ,
    toX,
    toY,
    toZ,
    stepDistance
)
    if stepDistance <= 0.0001 then
        return
    end
    lane.lastPhysicalMoveAt = now
    lane.lastX = toX
    lane.lastY = toY
    lane.followNativeRecoveryCount = 0
    lane.followNativeRecoveryGoalRevision =
        tonumber(lane.goalRevision) or 0
    lane.nativeStallRecoveryCount = 0
    lane.nativeBackoffUntil = 0
    lane.visualMovingUntil = now + Internal.LOCOMOTION_VISUAL_LEASE_MS
    if Internal.MotionHints and Internal.MotionHints.Remember then
        Internal.MotionHints.Remember(
            lane,
            fromX,
            fromY,
            fromZ,
            toX,
            toY,
            toZ,
            now,
            {
                kind = "engine_path",
                profile = lane.motionProfile,
            }
        )
    end
end

local function recordGoalProgress(
    record,
    lane,
    now,
    goalDistance,
    goalProgress
)
    if goalProgress >= 0.01 then
        lane.bestGoalDistance = goalDistance
        lane.lastProgressAt = now
        lane.lastGoalProgressAt = now
        lane.detourGraceStartedAt = nil
        lane.nonProgressStepCount = 0
        lane.noProgressCount = 0
        lane.blockReason = nil
        if isFollowOwnerLane(lane)
            and record
            and record.runtime
            and record.runtime.followState
        then
            record.runtime.followState.nativeFailureStreak = 0
            record.runtime.followState.nativeFailureAt = nil
        end
    else
        lane.nonProgressStepCount =
            (tonumber(lane.nonProgressStepCount) or 0) + 1
    end
end

local function isNativeProgressSuspended(zombie, nativeTraversalState)
    if nativeTraversalState ~= nil then
        return true
    end
    if not zombie then return false end
    if type(zombie.isAnimationUpdatingThisFrame) == "function"
        and zombie:isAnimationUpdatingThisFrame() == false
    then
        return true
    end
    local hasPath = type(zombie.getPath2) == "function" and zombie:getPath2() ~= nil
    if not hasPath and type(zombie.getPathFindBehavior2) == "function" then
        local behavior = zombie:getPathFindBehavior2()
        if behavior ~= nil
            and type(behavior.isGoalNone) == "function"
            and behavior:isGoalNone() ~= true
            and not (type(behavior.getIsCancelled) == "function"
                and behavior:getIsCancelled() == true)
        then
            return true
        end
    end
    if type(zombie.getActionStateName) == "function" then
        local action = string.lower(tostring(zombie:getActionStateName() or ""))
        if action == "climbfence"
            or action == "climboverfence"
            or action == "climbwindow"
            or action == "climbthroughwindow"
            or action == "playersitonfurniture"
        then
            return true
        end
    end
    return false
end

local function handleNativeTimeout(
    record,
    zombie,
    lane,
    enginePlanner,
    now,
    nativeTraversalState
)
    if isNativeProgressSuspended(zombie, nativeTraversalState) then
        lane.lastGoalProgressAt = now
        return nil
    end
    if now - (tonumber(lane.lastGoalProgressAt) or now)
            < Internal.PROGRESS_TIMEOUT_MS
    then
        return nil
    end
    -- Detour grace: if the actor is actively stepping along a live path2
    -- detour around a fence, vehicle, or zombie pack, allow up to 2.5s before
    -- firing native_no_goal_progress so clean detours are not cut short.
    local hasLivePath = zombie and type(zombie.getPath2) == "function"
        and zombie:getPath2() ~= nil
    if hasLivePath and (tonumber(lane.lastStepDistance) or 0) >= 0.03 then
        local graceStart = tonumber(lane.detourGraceStartedAt)
        if not graceStart then
            lane.detourGraceStartedAt = now
            return nil
        end
        if (now - graceStart) < 2500 then
            return nil
        end
    end
    lane.detourGraceStartedAt = nil
    lane.noProgressCount = (tonumber(lane.noProgressCount) or 0) + 1
    lane.blockReason = "native_no_goal_progress"
    auditTraversal(record, "native_progress_timeout", zombie, lane, {
        "reason=" .. tostring(lane.blockReason),
        "nativeState=" .. tostring(nativeTraversalState or "none"),
    })
    Internal.logMoveWarning(
        record,
        zombie,
        lane,
        "native_progress_timeout",
        lane.blockReason,
        "goal=" .. Internal.describeGoal(lane.goal)
    )
    if isFollowOwnerLane(lane) then
        -- Keep a stalled visible follower on the native provider. If it is
        -- outside the materialization radius, the existing Presence handoff
        -- owns the transition to abstract FollowOwner; nearby followers keep
        -- a bounded native replan and remain visible.
        if lane.followNativeRecoveryCount
            and tonumber(lane.followNativeRecoveryCount) >= 2
            and requestTraversalHandoff(
                record,
                zombie,
                lane,
                "native_progress_timeout"
            )
        then
            return true, "presence_handoff_requested"
        end
        return scheduleFollowNativeRepath(
            record,
            zombie,
            lane,
            now,
            "native_progress_timeout",
            enginePlanner
        )
    end
    if lane.noProgressCount >= 3 then
        if enginePlanner.Invalidate then
            enginePlanner.Invalidate(
                record,
                "native_progress_timeout",
                zombie
            )
        end
        lane.lastNavigationInvalidatedAt = now
        if requestTraversalHandoff(
            record,
            zombie,
            lane,
            "native_progress_timeout"
        ) then
            return true, "presence_handoff_requested"
        end
        return Internal.completeMove(
            zombie,
            record,
            lane,
            "blocked",
            "native_progress_timeout"
        )
    end
    if lane.noProgressCount >= 2 then
        local specialHandled, specialState = handleSpecialNavigationBlock(
            record, zombie, lane, now, "native_progress_timeout", enginePlanner
        )
        if specialHandled then
            return true, specialState
        end
        lane.nativeStallRecoveryCount =
            (tonumber(lane.nativeStallRecoveryCount) or 0) + 1
        if lane.nativeStallRecoveryCount >= 3 then
            if enginePlanner.Invalidate then
                enginePlanner.Invalidate(
                    record,
                    "native_progress_timeout",
                    zombie
                )
            end
            lane.lastNavigationInvalidatedAt = now
            if requestTraversalHandoff(
                record,
                zombie,
                lane,
                "native_stall_backoff_exhausted"
            ) then
                return true, "presence_handoff_requested"
            end
            return Internal.completeMove(
                zombie,
                record,
                lane,
                "blocked",
                "native_progress_timeout"
            )
        end
        lane.nativeBackoffUntil = now + math.max(
            1000,
            tonumber(Const.NATIVE_STALL_BACKOFF_MS) or 5000
        )
        lane.ownerMode = "native_backoff"
        lane.lastRecoveryReason = "native_stall_backoff"
        lane.lastRecoverAt = now
        if Diagnostics then
            Diagnostics.Increment("Pathing.StallBackoffs")
        end
        if enginePlanner.Invalidate then
            enginePlanner.Invalidate(
                record,
                "native_path_fallback",
                zombie
            )
        end
        lane.lastNavigationInvalidatedAt = now
        activateNativeFallback(
            record,
            lane,
            now,
            "native_stall_backoff"
        )
        return true, "native_path_fallback"
    end
    if enginePlanner.Invalidate then
        enginePlanner.Invalidate(
            record,
            "native_progress_timeout",
            zombie
        )
    end
    lane.lastNavigationInvalidatedAt = now
    lane.lastGoalProgressAt = now
    if Diagnostics then
        Diagnostics.Increment("Pathing.Replans")
        Diagnostics.Increment("Pathing.Retries")
    end
    return true, "native_repath"
end

-- A route request can be valid but not actionable yet because its destination
-- chunk is not materialized. Keep this in the shared path supervisor so
-- fishing, travel, work, and follow all receive the same bounded behavior.
function Internal.handleNativeTargetReadinessWait(
    record,
    zombie,
    lane,
    navigation,
    now
)
    local startedAt = tonumber(
        navigation and navigation.targetReadinessWaitStartedAt
    )
    local timeoutMs = math.max(
        1000,
        tonumber(Const.ENGINE_PATH_TARGET_READINESS_TIMEOUT_MS) or 6000
    )
    if not startedAt then
        return true, "target_readiness_waiting"
    end
    if navigation and navigation.lastPlanReason == "target_chunk_unloaded"
        and PNC.LoadedPortalProjector
    then
        navigation.plannedAt = 0
        navigation.targetReadinessWaitStartedAt = nil
        return true, "portal_reprobe"
    end
    lane.ownerMode = "engine_path_waiting"
    lane.blockReason = navigation.lastPlanReason
        or "target_chunk_unloaded"
    lane.lastIssueAt = now
    if now - startedAt < timeoutMs then
        return true, "target_readiness_waiting"
    end
    auditTraversal(record, "target_readiness_timeout", zombie, lane, {
        "reason=" .. tostring(lane.blockReason),
        "waitMs=" .. tostring(now - startedAt),
    })
    if requestTraversalHandoff(
        record,
        zombie,
        lane,
        lane.blockReason or "target_chunk_unloaded"
    ) then
        return true, "presence_handoff_requested"
    end
    -- Travel has its own durable journey watchdog, which will consume the
    -- lack of physical progress. Do not complete that journey as blocked here.
    navigation.targetReadinessWaitStartedAt = now
    navigation.plannedAt = now
    return true, "target_readiness_retry"
end

function Internal.recordNativeMove(
    record,
    zombie,
    lane,
    navigation,
    enginePlanner,
    now,
    nativeState,
    fromX,
    fromY,
    fromZ
)
    local toX = zombie:getX()
    local toY = zombie:getY()
    local toZ = zombie:getZ()
    local dx = toX - fromX
    local dy = toY - fromY
    local stepDistance = math.sqrt((dx * dx) + (dy * dy))
    local goalDistance = Internal.Core.Distance(
        toX,
        toY,
        lane.goal.x,
        lane.goal.y
    )
    local bestGoalDistance = tonumber(lane.bestGoalDistance)
        or goalDistance
    local goalProgress = bestGoalDistance - goalDistance
    if lane.bestGoalDistance == nil then
        lane.bestGoalDistance = goalDistance
    end
    if lane.lastGoalProgressAt == nil then
        lane.lastGoalProgressAt = tonumber(lane.lastProgressAt) or now
    end
    if nativeState == "engine_path_failed"
        or nativeState == "engine_path_timeout"
    then
        return handleNativeFailure(
            record, zombie, lane, now, nativeState, enginePlanner
        )
    end

    local nativeTraversalState = navigation
        and navigation.nativeTraversalState or nil
    lane.ownerMode = nativeTraversalState
        and "engine_traversal" or "engine_path"
    lane.lastIssueAt = now
    lane.lastStepAt = now
    lane.lastStepDistance = stepDistance
    lane.lastStepLabel = nativeState
    lane.goalDistance = goalDistance
    lane.lastProgressDelta = goalProgress
    recordPhysicalStep(
        lane,
        now,
        fromX,
        fromY,
        fromZ,
        toX,
        toY,
        toZ,
        stepDistance
    )
    if stepDistance > 0.0001
        and PNC.Presence
        and PNC.Presence.ClearTraversalHandoff
    then
        PNC.Presence.ClearTraversalHandoff(record, "native_progress")
    end
    recordGoalProgress(record, lane, now, goalDistance, goalProgress)
    if Internal.syncRecordPosition then
        Internal.syncRecordPosition(record, zombie)
    end
    if Internal.isAtGoal(zombie, lane.goal, lane.stopDistance) then
        return Internal.completeMove(
            zombie, record, lane, "arrived", nativeState
        )
    end
    local handled, state = Internal.tryNativeStallPassage(
        record,
        zombie,
        lane,
        enginePlanner,
        now,
        nativeTraversalState
    )
    if handled then
        return handled, state
    end
    handled, state = handleNativeTimeout(
        record,
        zombie,
        lane,
        enginePlanner,
        now,
        nativeTraversalState
    )
    if handled then
        return handled, state
    end
    return true, nativeState
end
