-- Steering-target planning and bounded native-route replanning.

local Planner = PNC.EnginePathPlanner
local Internal = Planner.Internal
local Core = PNC.Core
local Const = PNC.Const or {}
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl

local function targetDriftSquared(navigation, finalTarget)
    local requestX = tonumber(navigation and navigation.requestX)
    local requestY = tonumber(navigation and navigation.requestY)
    local targetX = tonumber(finalTarget and finalTarget.x)
    local targetY = tonumber(finalTarget and finalTarget.y)
    if requestX == nil or requestY == nil
        or targetX == nil or targetY == nil
    then
        return 0
    end
    local dx = targetX - requestX
    local dy = targetY - requestY
    return (dx * dx) + (dy * dy)
end

function Planner.GetSteeringTarget(record, body, finalTarget, owner)
    local allowed
    if not record or not body or type(finalTarget) ~= "table" then
        return finalTarget
    end
    if ActorControl and ActorControl.CanWrite then
        allowed = ActorControl.CanWrite(
            record,
            owner,
            "engine_path_steering",
            {
                reason = "engine_path_steering",
                allowPuppetMovement = owner == nil,
            }
        )
        if allowed == false then
            return finalTarget
        end
    end
    local navigation = Internal.EnsureNavigation(record)
    navigation.body = body
    local now = Core and Core.Now and Core.Now() or 0
    if record.runtime
        and (tonumber(record.runtime.grappleHoldUntil) or 0) > now
    then
        navigation.lastPlanReason = "zombie_grapple_hold"
        navigation.steeringKind = "final_native_deferred"
        return finalTarget
    end
    local effectiveTarget = finalTarget
    navigation.activeSubGoalKind = nil
    navigation.activeSubGoalAtLoadedEdge = false
    local groupNav = PNC.GroupNavigationService
    local skipGroupSteering = false
    local queuedLane = record.runtime and record.runtime.pathing or nil
    local hold = queuedLane and queuedLane.queuedPassageHold or nil
    if type(hold) == "table" then
        local collective = groupNav and groupNav.IsCollectiveAllowed
            and groupNav.IsCollectiveAllowed(record, nil)
        if now >= (tonumber(hold.expiresAt) or 0) or collective == false then
            queuedLane.queuedPassageHold = nil
        else
            if now >= (tonumber(hold.nextProbeAt) or 0)
                and groupNav and groupNav.AcquirePassageSlot and hold.passage
            then
                local granted, refreshed = groupNav.AcquirePassageSlot(
                    record, body, hold.passage, now
                )
                if granted then
                    queuedLane.queuedPassageHold = nil
                    queuedLane.ownerMode = "engine_path_waiting"
                    hold = nil
                else
                    hold.nextProbeAt = now + 250
                    if type(refreshed) == "table" then
                        hold.x = refreshed.x
                        hold.y = refreshed.y
                        hold.z = refreshed.z or hold.z
                    end
                end
            end
            if hold ~= nil then
                queuedLane.lastProgressAt = now
                queuedLane.lastGoalProgressAt = now
                queuedLane.noProgressCount = 0
                local hdx = (tonumber(hold.x) or 0) - (tonumber(body:getX()) or 0)
                local hdy = (tonumber(hold.y) or 0) - (tonumber(body:getY()) or 0)
                if ((hdx * hdx) + (hdy * hdy)) <= (0.85 * 0.85) then
                    Internal.ClearEngineRequest(body, navigation)
                    queuedLane.ownerMode = "passage_queued"
                    navigation.lastPlanReason = "passage_queued"
                    navigation.steeringKind = "passage_queued"
                    return hold
                end
                effectiveTarget = {
                    x = hold.x,
                    y = hold.y,
                    z = hold.z or 0,
                    stopDistance = 0.75,
                    mode = finalTarget.mode or "walk",
                    steeringKind = "passage_queued",
                }
                skipGroupSteering = true
            end
        end
    end
    local egressResolver = PNC.IndoorEgressResolver
    local egressTarget, egressReason = nil, nil
    local windowDetour = queuedLane and queuedLane.windowBlockedDetour or nil
    if type(windowDetour) == "table" then
        if now >= (tonumber(windowDetour.expiresAt) or 0) then
            queuedLane.windowBlockedDetour = nil
            windowDetour = nil
        elseif windowDetour.needsReplan == true then
            windowDetour.needsReplan = false
            Internal.ClearEngineRequest(body, navigation)
            -- Reset replan cooldown so the detour/doorway subgoal submits right away.
            navigation.plannedAt = 0
        end
    end
    if not skipGroupSteering and egressResolver and type(egressResolver.Resolve) == "function" then
        egressTarget, egressReason = egressResolver.Resolve(
            record, body, effectiveTarget, now
        )
        if egressReason == "trapped_indoor"
            or egressReason == "trapped_upper_floor"
        then
            Internal.ClearEngineRequest(body, navigation)
            navigation.lastPlanReason = egressReason
            navigation.steeringKind = "trapped_indoor"
            return finalTarget
        elseif egressReason == "egress_scan_deferred" then
            navigation.lastPlanReason = egressReason
            navigation.steeringKind = "final_native_deferred"
            return finalTarget
        elseif egressTarget ~= nil then
            if groupNav and groupNav.NotifyPreemption then
                groupNav.NotifyPreemption(record, 3, "indoor_egress", now)
            end
            effectiveTarget = egressTarget
        end
    end
    if not skipGroupSteering and egressTarget == nil and windowDetour ~= nil
        and egressResolver and type(egressResolver.ResolveWindowDetour) == "function"
    then
        local detourTarget, detourReason = egressResolver.ResolveWindowDetour(
            record, body, effectiveTarget, windowDetour, now
        )
        if detourTarget ~= nil then
            effectiveTarget = detourTarget
            egressTarget = detourTarget
        elseif detourReason == "detour_arrived" or detourReason == "detour_expired" then
            queuedLane.windowBlockedDetour = nil
            windowDetour = nil
        end
    end
    if not skipGroupSteering and egressTarget == nil then
        local portalTarget, portalReason = nil, nil
        local usedGroupPortal = false
        if groupNav and groupNav.IsCollectiveAllowed
            and groupNav.IsCollectiveAllowed(record, nil)
            and groupNav.ResolveSubgroupPortal
        then
            portalTarget, portalReason = groupNav.ResolveSubgroupPortal(
                record, body, effectiveTarget, now
            )
            if portalTarget ~= nil or portalReason == "at_loaded_boundary" then
                usedGroupPortal = true
            end
        end
        if not usedGroupPortal then
            local portalProjector = PNC.LoadedPortalProjector
            if portalProjector and type(portalProjector.Resolve) == "function" then
                portalTarget, portalReason = portalProjector.Resolve(
                    record, body, effectiveTarget, now
                )
            end
        end
        if portalReason == "at_loaded_boundary" then
            record.runtime = record.runtime or {}
            record.runtime.boundaryDepartureReady = true
            record.runtime.boundaryDepartureAt = now
            record.runtime.forcePresenceCheck = true
            if PNC.SimulationClock and PNC.SimulationClock.Wake then
                PNC.SimulationClock.Wake(record, "presence", now)
            end
            Internal.ClearEngineRequest(body, navigation)
            navigation.lastPlanReason = "at_loaded_boundary"
            navigation.steeringKind = "boundary_departure"
            return finalTarget
        elseif portalTarget ~= nil then
            effectiveTarget = portalTarget
        end
    end
    navigation.activeSubGoalKind = effectiveTarget.steeringKind
    navigation.activeSubGoalAtLoadedEdge = effectiveTarget.atLoadedEdge == true
    if type(Internal.SnapToStandableGoal) == "function" then
        local snapped, snapStatus = Internal.SnapToStandableGoal(effectiveTarget)
        if snapped == nil then
            if type(Internal.RefuseGoal) == "function" then
                Internal.RefuseGoal(
                    record,
                    finalTarget,
                    now,
                    Internal.DEFAULT_NO_FLOOR_REFUSAL_MS or 10000,
                    snapStatus or "target_no_solid_floor"
                )
            end
            navigation.lastPlanReason = snapStatus or "target_no_solid_floor"
            navigation.steeringKind = "final_native_deferred"
            return finalTarget
        end
        effectiveTarget = snapped
    end
    local stairStage = nil
    if type(Internal.ResolveFloorTransitionTarget) == "function" then
        effectiveTarget, stairStage = Internal.ResolveFloorTransitionTarget(
            record, body, effectiveTarget, now
        )
    end
    if type(Internal.IsGoalRefused) == "function" then
        local refused, refuseReason = Internal.IsGoalRefused(record, effectiveTarget, now)
        if refused then
            navigation.lastPlanReason = refuseReason or "target_goal_refused"
            navigation.steeringKind = "final_native_deferred"
            return finalTarget
        end
    end
    local nativeSafe
    local unsafeReason
    nativeSafe, unsafeReason = Planner.CanUseNativePath(body)
    if not nativeSafe then
        Internal.ClearEngineRequest(body, navigation)
        navigation.lastPlanReason = unsafeReason
        navigation.plannedAt = now
        navigation.steeringKind = "native_unavailable"
        return finalTarget
    end
    local lane = record.runtime and record.runtime.pathing or nil
    local nativeBackoffUntil = tonumber(
        lane and lane.nativeBackoffUntil
    ) or 0
    if nativeBackoffUntil > now then
        navigation.lastPlanReason = "native_stall_backoff"
        navigation.steeringKind = "final_native_deferred"
        return finalTarget
    end
    if lane and lane.ownerMode == "native_backoff" then
        lane.ownerMode = "engine_path_waiting"
    end
    local replanMs = math.max(
        250,
        tonumber(Const.ENGINE_PATH_REPLAN_MS) or 1000
    )
    if navigation.nativeActive then
        local stillNeeded
        local routeReason
        stillNeeded, routeReason = Internal.RouteNeed(
            record,
            body,
            effectiveTarget
        )
        if not stillNeeded then
            Internal.ClearEngineRequest(body, navigation)
            navigation.lastPlanReason = routeReason
            navigation.steeringKind = "final_direct"
            return effectiveTarget
        end
        local baseReplanDistance = math.max(
            0.5,
            tonumber(Const.ENGINE_PATH_TARGET_REPLAN_DISTANCE) or 1.5
        )
        local dx = (tonumber(effectiveTarget.x) or 0) - (tonumber(body:getX()) or 0)
        local dy = (tonumber(effectiveTarget.y) or 0) - (tonumber(body:getY()) or 0)
        local targetDistSq = (dx * dx) + (dy * dy)
        local replanDistance = baseReplanDistance
        if targetDistSq > 400 then
            replanDistance = math.max(baseReplanDistance, 3.5)
        elseif targetDistSq > 144 then
            replanDistance = math.max(baseReplanDistance, 2.5)
        end
        local levelChanged = math.floor(
            tonumber(navigation.requestZ) or body:getZ()
        ) ~= math.floor(tonumber(effectiveTarget.z) or body:getZ())
        local targetMoved = targetDriftSquared(
            navigation,
            effectiveTarget
        ) >= (replanDistance * replanDistance)
        if (levelChanged or targetMoved)
            and now - (tonumber(navigation.plannedAt) or 0) >= replanMs
        then
            -- Apply the per-window request budget to moving-target replans in
            -- both SP and MP authority so a group of followers never triggers a
            -- synchronized same-frame replan burst when the owner turns/runs.
            if Internal.ConsumeRequestBudget(now) then
                if Diagnostics then Diagnostics.Increment("Pathing.Replans") end
                Internal.BeginRequest(
                    body,
                    effectiveTarget,
                    navigation,
                    now,
                    stairStage
                        or (levelChanged
                            and "moving_target_level_replan"
                            or "moving_target_replan")
                )
            else
                navigation.lastPlanReason = "native_replan_budget_deferred"
                navigation.deferredPlans =
                    (tonumber(navigation.deferredPlans) or 0) + 1
            end
        end
        navigation.steeringKind = navigation.controllerMode
            == "behavior2_move"
            and "engine_native_behavior2"
            or "engine_native_client"
        return effectiveTarget
    end
    local needed, reason = Internal.RouteNeed(record, body, effectiveTarget)
    if not needed then
        navigation.lastPlanReason = reason
        navigation.steeringKind = "final_direct"
        return effectiveTarget
    end
    lane = record.runtime and record.runtime.pathing or nil
    if not lane or lane.phase ~= "active" then
        navigation.lastPlanReason = "native_waiting_for_move_lane"
        navigation.steeringKind = "final_native_deferred"
        return effectiveTarget
    end
    local retryDelayMs = replanMs * math.max(
        1,
        math.min(4, 1 + (tonumber(navigation.planFailures) or 0))
    )
    if (tonumber(navigation.plannedAt) or 0) > 0
        and now - (tonumber(navigation.plannedAt) or 0) < retryDelayMs
    then
        navigation.lastPlanReason = "native_replan_cooldown"
        navigation.steeringKind = "final_native_deferred"
        return effectiveTarget
    end
    if not Internal.IsMultiplayerAuthority()
        and not Internal.ConsumeRequestBudget(now)
    then
        navigation.lastPlanReason = "native_budget_deferred"
        navigation.steeringKind = "final_native_deferred"
        navigation.deferredPlans =
            (tonumber(navigation.deferredPlans) or 0) + 1
        return effectiveTarget
    end
    if groupNav and groupNav.CanSubmitNativePath
        and not groupNav.CanSubmitNativePath(record, now)
    then
        navigation.lastPlanReason = "native_group_stagger_deferred"
        navigation.steeringKind = "final_native_deferred"
        return effectiveTarget
    end
    if Diagnostics and (tonumber(navigation.planFailures) or 0) > 0 then
        Diagnostics.Increment("Pathing.Retries")
    end
    Internal.BeginRequest(
        body, effectiveTarget, navigation, now, stairStage or reason
    )
    return effectiveTarget
end
