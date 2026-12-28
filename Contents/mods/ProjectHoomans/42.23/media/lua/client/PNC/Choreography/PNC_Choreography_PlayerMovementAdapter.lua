-- Puppet-owned local-player movement adapter.

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}
PNC.Choreography.PlayerMovement = PNC.Choreography.PlayerMovement or {}

require "TimedActions/WalkToTimedAction"
require "TimedActions/ISTimedActionQueue"

local Adapter = PNC.Choreography.PlayerMovement
local Anchors = PNC.Choreography.Anchors
local CorePlayer = PsychopatzCore
    and PsychopatzCore.Animation
    and PsychopatzCore.Animation.Player
    or nil

local function player()
    if CorePlayer and CorePlayer.ResolveLocalPlayer then
        return CorePlayer.ResolveLocalPlayer()
    end
    if type(getSpecificPlayer) == "function" then
        return getSpecificPlayer(0)
    end
    return nil
end

local function queueOf(body)
    if not body or not ISTimedActionQueue
        or not ISTimedActionQueue.getTimedActionQueue
    then
        return nil
    end
    return ISTimedActionQueue.getTimedActionQueue(body)
end

local function queueIsIdle(queue)
    return not queue or not queue.queue or #queue.queue == 0
end

local function clearStaleOperaWalkActions(queue)
    if not queue or type(queue.queue) ~= "table" then return end
    local onlyOpera = true
    for _, act in ipairs(queue.queue) do
        if not (type(act) == "table" and act.choreographySessionId ~= nil) then
            onlyOpera = false
            break
        end
    end
    if not onlyOpera or #queue.queue == 0 then return end
    if queue.current and queue.current.choreographySessionId ~= nil
        and queue.current.forceStop
    then
        queue.current:forceStop()
    end
    if type(queue.clearQueue) == "function" then
        queue:clearQueue()
    else
        for i = #queue.queue, 1, -1 do
            table.remove(queue.queue, i)
        end
    end
end

local function targetSquare(target)
    if type(getCell) ~= "function" or type(target) ~= "table" then
        return nil
    end
    local cell = getCell()
    if not cell or not cell.getGridSquare then return nil end
    return cell:getGridSquare(
        math.floor(tonumber(target.worldX) or tonumber(target.x) or 0),
        math.floor(tonumber(target.worldY) or tonumber(target.y) or 0),
        math.floor(tonumber(target.worldZ) or tonumber(target.z) or 0)
    )
end

local function validPlayer(body)
    if CorePlayer and CorePlayer.Validate then
        return CorePlayer.Validate(body)
    end
    if not body then return false, "no_local_player" end
    if body.isDead and body:isDead() then return false, "player_is_dead" end
    if body.isSeatedInVehicle and body:isSeatedInVehicle() then
        return false, "player_seated_in_vehicle"
    end
    return true
end

local function playerManuallyCancelled(body)
    if not body then return true end
    if body.pressedCancelAction and body:pressedCancelAction() == true then return true end
    if body.isAttacking and body:isAttacking() == true then return true end
    if body.isAiming and body:isAiming() == true then return true end
    return false
end

local function snapPlayerToSubTile(body, target)
    if not body or type(target) ~= "table" then return false end
    local point = Anchors and Anchors.WorldPoint and Anchors.WorldPoint(target) or nil
    if not point then return false end
    if body.setX then body:setX(point.x) end
    if body.setY then body:setY(point.y) end
    if body.setLx then body:setLx(point.x) end
    if body.setLy then body:setLy(point.y) end
    if body.setMoving then body:setMoving(false) end
    if body.setPath2 then body:setPath2(nil) end
    return true
end

function Adapter.Start(sessionID, target, callbacks)
    local body = player()
    local valid, reason = validPlayer(body)
    if not valid then return false, reason end
    local queue = queueOf(body)
    clearStaleOperaWalkActions(queue)
    if not queueIsIdle(queue) then return false, "player_movement_busy" end
    if type(ISWalkToTimedAction) ~= "table"
        or type(ISWalkToTimedAction.new) ~= "function"
    then
        return false, "native_player_walk_action_unavailable"
    end
    local square = targetSquare(target)
    if not square then return false, "player_anchor_square_unavailable" end

    callbacks = type(callbacks) == "table" and callbacks or {}

    -- When already within 1 tile of the sub-tile anchor, snap directly into
    -- position without risking ISWalkToTimedAction finishing at tile center.
    -- Let Adapter.Observe report "arrived" on the next tick (non-reentrant).
    if Anchors and Anchors.IsAt and Anchors.IsAt(body, target, 1.0) then
        snapPlayerToSubTile(body, target)
        Adapter.Active = {
            sessionId = tostring(sessionID),
            body = body,
            action = nil,
            target = target,
            startedAt = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
            walkCompleted = true,
            completed = true,
        }
        return true, "player_movement_requested", Adapter.Active
    end

    local active = {
        sessionId = tostring(sessionID),
        body = body,
        action = nil,
        target = target,
        startedAt = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
        walkCompleted = false,
        completed = false,
    }
    local context = {
        sessionId = tostring(sessionID),
        onArrived = callbacks.onArrived,
        active = active,
    }
    local action = ISWalkToTimedAction:new(body, square)
    action.choreographySessionId = tostring(sessionID)
    action.choreographyTarget = {
        x = target.x,
        y = target.y,
        z = target.z,
    }
    active.action = action
    if action.setOnComplete then
        action:setOnComplete(function(completion)
            if completion and type(completion.active) == "table" then
                completion.active.walkCompleted = true
            end
            if completion and type(completion.onArrived) == "function" then
                completion.onArrived(completion.sessionId)
            end
        end, context)
    end
    ISTimedActionQueue.add(action)
    Adapter.Active = active
    return true, "player_movement_requested", Adapter.Active
end

function Adapter.IsOwned(sessionID)
    return Adapter.Active ~= nil
        and tostring(Adapter.Active.sessionId or "") == tostring(sessionID or "")
end

function Adapter.Observe(sessionID, tolerance)
    local active = Adapter.Active
    if not active or tostring(active.sessionId or "") ~= tostring(sessionID or "") then
        return false, "player_movement_not_owned"
    end
    local body = player()
    if body ~= active.body then return false, "local_player_changed" end
    local valid, reason = validPlayer(body)
    if not valid then return false, reason end
    if playerManuallyCancelled(body) then
        return false, "player_movement_cancelled"
    end
    local tol = tonumber(tolerance) or 0.45
    if active.completed then
        return true, "arrived"
    end
    local queue = queueOf(body)
    if active.action and queue and queue.current == active.action then
        if Anchors.IsAt(body, active.target, tol) then
            active.completed = true
            return true, "arrived"
        end
        return true, "moving"
    end
    -- ISWalkToTimedAction walks to the integer tile center (~0.32-0.50 tiles
    -- from sub-tile paired anchors) and then exits the queue cleanly.
    if active.walkCompleted == true or Anchors.IsAt(body, active.target, math.max(tol, 1.05)) then
        snapPlayerToSubTile(body, active.target)
        active.completed = true
        return true, "arrived"
    end
    return false, "player_movement_cancelled"
end

local function stopBodyWalk(body)
    if not body then return end
    if ISTimedActionQueue and type(ISTimedActionQueue.clear) == "function" then
        ISTimedActionQueue.clear(body)
    end
    if body.StopAllActionQueue then body:StopAllActionQueue() end
    if body.setMoving then body:setMoving(false) end
    if body.setPath2 then body:setPath2(nil) end
    if body.getPathFindBehavior2 then
        local pfb = body:getPathFindBehavior2()
        if pfb and pfb.cancel then pfb:cancel() end
        if pfb and pfb.reset then pfb:reset() end
    end
end

function Adapter.Stop(sessionID)
    local active = Adapter.Active
    if not active or tostring(active.sessionId or "") ~= tostring(sessionID or "") then
        return false, "player_movement_not_owned"
    end
    local queue = queueOf(active.body)
    if active.action and queue and queue.current == active.action then
        if queue.queue and #queue.queue > 1 then
            return false, "player_movement_has_queued_actions"
        end
        if active.action.forceStop then
            active.action:forceStop()
            stopBodyWalk(active.body)
            return true, "player_movement_stop_requested"
        end
        return false, "player_movement_stop_api_unavailable"
    end
    stopBodyWalk(active.body)
    if active.action == nil then
        return true, "player_movement_stop_requested"
    end
    return false, "player_movement_already_released"
end

function Adapter.Clear(sessionID)
    if Adapter.Active
        and tostring(Adapter.Active.sessionId or "") == tostring(sessionID or "")
    then
        Adapter.Active = nil
        return true
    end
    return false
end

function Adapter.Face(target)
    local body = player()
    local valid, reason = validPlayer(body)
    if not valid then return false, reason end
    if not body.faceLocation and not body.faceLocationF then
        return false, "player_facing_api_unavailable"
    end
    local point = Anchors.WorldPoint(target)
    if not point then return false, "player_facing_target_unavailable" end
    if body.faceLocationF then
        body:faceLocationF(point.x, point.y)
    elseif body.faceLocation then
        body:faceLocation(point.x, point.y)
    end
    -- Stationary Build 42 players can ignore or slowly interpolate faceLocation
    -- at sub-tile paired distances (< 0.8 tiles); update forwardDirection in-place
    -- when available so the facing barrier completes deterministically.
    if body.getX and body.getY and body.getForwardDirection and body.setForwardDirection then
        local dx = point.x - (tonumber(body:getX()) or 0)
        local dy = point.y - (tonumber(body:getY()) or 0)
        local len = math.sqrt(dx * dx + dy * dy)
        if len >= 0.05 then
            local fd = body:getForwardDirection()
            if fd and fd.set then
                fd:set(dx / len, dy / len)
                body:setForwardDirection(fd)
            end
        end
    end
    return true, "player_facing_requested"
end

function Adapter.GetPlayer()
    return player()
end

return Adapter
