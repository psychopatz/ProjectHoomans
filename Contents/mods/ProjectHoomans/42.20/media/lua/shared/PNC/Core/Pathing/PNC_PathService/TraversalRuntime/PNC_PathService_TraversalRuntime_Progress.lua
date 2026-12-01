-- Per-frame traversal phase evaluation and authoritative movement.

PNC = PNC or {}
PNC.PathService = PNC.PathService or {}
PNC.PathService.Internal = PNC.PathService.Internal or {}

local Internal = PNC.PathService.Internal
local Runtime = Internal.TraversalRuntime
local Animation = PNC.Animation
local LiveBodyControl = PNC.LiveBodyControl
local TraversalAction = PNC.TraversalAction
local ActorControl = PNC.ActorControl

local function clamp01(value)
    return math.max(0, math.min(1, tonumber(value) or 0))
end

local function easeInOut(progress)
    progress = clamp01(progress)
    if progress < 0.5 then return 2 * progress * progress end
    local inverse = (-2 * progress) + 2
    return 1 - ((inverse * inverse) * 0.5)
end

local function advanceTraversalPhase(zombie, record, action, now)
    local phase
    local progress
    local phaseStartedAt
    local crossPendingAt
    local startedCrossing
    phase,
        progress,
        phaseStartedAt,
        crossPendingAt,
        startedCrossing = TraversalAction.Evaluate(
            action,
            now,
            Runtime.getTraversalPhase(zombie)
        )
    action.phase = phase
    action.crossPendingAt = crossPendingAt
    if not startedCrossing then return progress end
    action.phaseStartedAt = phaseStartedAt
    local upDelay = now - ((tonumber(action.startedAt) or now)
        + (tonumber(action.upDurationMs) or 0))
    if upDelay > 150 then
        action.hardFinishAt = math.max(
            tonumber(action.hardFinishAt) or 0,
            now + (tonumber(action.crossingDurationMs)
                or tonumber(action.travelDurationMs) or 560)
                + math.min(tonumber(action.finishHoldMs) or 320, 320)
        )
    end
    if Animation and Animation.PlayBump then
        Animation.PlayBump(
            zombie,
            record,
            action.endAnim,
            {
                keepManagedUseless = true,
                leaseUntil = action.hardFinishAt,
            }
        )
    elseif zombie.setBumpType then
        zombie:setBumpType(action.endAnim)
    end
    return progress
end

local function setTraversalPosition(zombie, record, lane, now, x, y, z)
    local puppetMovementWrite = false
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        puppetMovementWrite = ActorControl.CanWrite
            and ActorControl.CanWrite(
                record,
                nil,
                "traversal_position",
                { allowPuppetMovement = true }
            ) == true
        if not puppetMovementWrite then
            return false
        end
    end
    if puppetMovementWrite then
        zombie:setX(x)
        zombie:setY(y)
        zombie:setZ(z)
        if zombie.setLastX then zombie:setLastX(x) end
        if zombie.setLastY then zombie:setLastY(y) end
        if zombie.setLastZ then zombie:setLastZ(z) end
    elseif LiveBodyControl and LiveBodyControl.SetAuthoritativePosition then
        if LiveBodyControl.SetAuthoritativePosition(zombie, x, y, z) == false then
            return false
        end
    else
        zombie:setX(x)
        zombie:setY(y)
        zombie:setZ(z)
    end
    Internal.syncRecordPosition(record, zombie)
    lane.lastPhysicalMoveAt = now
    return true
end

function Internal.updateTraversalAction(zombie, record, lane, now)
    local action = lane and lane.traversalAction or nil
    local finished
    local timedOut
    local finishReason
    local actionState
    local progress
    local eased
    local nextX
    local nextY
    local nextZ
    local crossed
    local previousPhase
    local observedPhase
    if not action then return false, nil end
    if LiveBodyControl
        and LiveBodyControl.IsMultiplayer
        and LiveBodyControl.IsMultiplayer()
    then
        Internal.clearTraversalAction(zombie, lane, "native_mp_owner")
        return false, "native_mp_owner"
    end
    if not zombie or not record then
        Internal.clearTraversalAction(zombie, lane, "body_missing")
        return false, "body_missing"
    end
    now = tonumber(now) or Internal.Core.Now()
    if LiveBodyControl and LiveBodyControl.SetManagedBodyUseless then
        LiveBodyControl.SetManagedBodyUseless(zombie, true)
    end
    if LiveBodyControl and LiveBodyControl.ResetNativeMovementState then
        LiveBodyControl.ResetNativeMovementState(zombie)
    end
    if zombie.setPath2 then zombie:setPath2(nil) end
    if zombie.setTarget then zombie:setTarget(nil) end
    previousPhase = action.phase
    observedPhase = Runtime.getTraversalPhase(zombie)
    progress = advanceTraversalPhase(zombie, record, action, now)
    if action.kind == "fence_climb"
        and previousPhase ~= action.phase
        and Internal.logMoveDebug
    then
        Internal.logMoveDebug(
            record,
            zombie,
            lane,
            "fence_phase",
            action.phase,
            "observed=" .. tostring(observedPhase)
                .. " action=" .. tostring(
                    Runtime.getActionStateName(zombie)
                )
                .. " elapsedMs=" .. tostring(
                    now - (tonumber(action.startedAt) or now)
                )
                .. " pos=" .. tostring(zombie:getX())
                .. "," .. tostring(zombie:getY())
                .. " target=" .. tostring(action.endX)
                .. "," .. tostring(action.endY)
        )
    end
    if action.kind == "fence_climb"
        and previousPhase == "up"
        and action.phase == "cross_pending"
        and tostring(observedPhase) ~= "transfer"
    then
        if lane then
            lane.fenceFallbackCount = (tonumber(lane.fenceFallbackCount) or 0) + 1
        end
        if Internal.logMoveWarning then
            Internal.logMoveWarning(
                record,
                zombie,
                lane,
                "fence_transfer_signal_missing",
                "timer_fallback",
                "elapsedMs=" .. tostring(
                    now - (tonumber(action.startedAt) or now)
                )
                    .. " action=" .. tostring(
                        Runtime.getActionStateName(zombie)
                    )
                    .. " pos=" .. tostring(zombie:getX())
                    .. "," .. tostring(zombie:getY())
                    .. " target=" .. tostring(action.endX)
                    .. "," .. tostring(action.endY)
            )
        end
    end
    eased = easeInOut(progress)
    nextX = (tonumber(action.startX) or zombie:getX())
        + (((tonumber(action.endX) or zombie:getX())
        - (tonumber(action.startX) or zombie:getX())) * eased)
    nextY = (tonumber(action.startY) or zombie:getY())
        + (((tonumber(action.endY) or zombie:getY())
        - (tonumber(action.startY) or zombie:getY())) * eased)
    nextZ = (tonumber(action.startZ) or zombie:getZ())
        + (((tonumber(action.endZ) or zombie:getZ())
        - (tonumber(action.startZ) or zombie:getZ())) * eased)
    if not setTraversalPosition(
        zombie,
        record,
        lane,
        now,
        nextX,
        nextY,
        nextZ
    ) then
        return false, "choreography_traversal_blocked"
    end
    lane.lastProgressAt = now
    lane.lastIssueAt = now
    actionState = Runtime.getActionStateName(zombie)
    if actionState == "bumped" then action.sawBumpState = true end
    finished = Runtime.isTraversalFinished(zombie, action)
    if not finished
        and action.sawBumpState == true
        and progress >= 1
        and actionState ~= "bumped"
    then
        finished = true
    end
    timedOut = now >= (tonumber(action.hardFinishAt) or now)
    if progress < 1 and not timedOut then return true, action.kind end
    if action.kind == "window_smash"
        and action.interactionApplied ~= true
    then
        action.interactionApplied = true
        if Internal.smashWindowForNPC then
            Internal.smashWindowForNPC(zombie, action.obstacle)
        end
    end
    nextX = tonumber(action.endX) or zombie:getX()
    nextY = tonumber(action.endY) or zombie:getY()
    nextZ = tonumber(action.endZ) or zombie:getZ()
    if not setTraversalPosition(
        zombie,
        record,
        lane,
        now,
        nextX,
        nextY,
        nextZ
    ) then
        return false, "choreography_traversal_blocked"
    end
    crossed = Runtime.isFenceCrossed(zombie, action)
    if not crossed and not timedOut then
        return true, action.kind .. "_same_side"
    end
    if not finished and not timedOut then
        return true, action.kind .. "_finish"
    end
    -- Position is authoritative for the crossing boundary. Build 42 can
    -- omit the final animation-state signal for a managed IsoZombie, but if
    -- the carrier is already on the landing side the traversal succeeded.
    -- Treating that case as a timeout invalidates the route and sends fishing
    -- and other shoreline work back into the same passage repeatedly.
    finishReason = crossed
        and (finished and "anim_finished" or "crossed")
        or "same_side"
    if Internal.logTraversalEvent then
        Internal.logTraversalEvent(
            record,
            zombie,
            lane,
            crossed and "complete" or "failed",
            finishReason,
            "kind=" .. tostring(action.kind or "")
                .. " anim=" .. tostring(action.anim or "")
                .. " elapsedMs=" .. tostring(
                    now - (tonumber(action.startedAt) or now)
                )
                .. " crossed=" .. tostring(crossed == true)
                .. " finished=" .. tostring(finished == true)
                .. " timedOut=" .. tostring(timedOut == true)
        )
    end
    if finishReason == "hard_timeout" and Internal.logMoveWarning then
        Internal.logMoveWarning(
            record,
            zombie,
            lane,
            "traversal_hard_timeout",
            action.kind,
            "anim=" .. tostring(action.anim or "nil")
        )
    end
    if action.kind == "fence_climb" and crossed ~= true and lane then
        lane.failedFenceEdgeUntil = lane.failedFenceEdgeUntil or {}
        local edgeCount = 0
        for k, exp in pairs(lane.failedFenceEdgeUntil) do
            if (tonumber(exp) or 0) <= now then
                lane.failedFenceEdgeUntil[k] = nil
            else
                edgeCount = edgeCount + 1
            end
        end
        if edgeCount >= 16 then lane.failedFenceEdgeUntil = {} end
        local edgeKey = tostring(math.floor(tonumber(action.startX) or 0))
            .. ":" .. tostring(math.floor(tonumber(action.startY) or 0))
            .. "->" .. tostring(math.floor(tonumber(action.endX) or 0))
            .. ":" .. tostring(math.floor(tonumber(action.endY) or 0))
        lane.failedFenceEdgeUntil[edgeKey] = now + 30000
    end
    Internal.clearTraversalAction(zombie, lane, finishReason, record)
    lane.lastProgressAt = now
    lane.lastIssueAt = now
    return false, "completed"
end
