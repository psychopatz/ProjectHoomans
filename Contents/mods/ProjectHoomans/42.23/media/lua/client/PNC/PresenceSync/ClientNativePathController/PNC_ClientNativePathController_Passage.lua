--[[
    PNC Client Native Path Controller: ordered passage behavior entry.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Controller = Sync.Internal.NativePathController
Controller.PassageInternal = Controller.PassageInternal or {}
do -- [folded from PNC_ClientNativePathController_Passage_Common]
--[[
    PNC Native Passage: shared animation state and diagnostics.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Controller = Sync.Internal.NativePathController
local Passage = Controller.PassageInternal
local Shared = Passage.Shared or {}
Passage.Shared = Shared
local Core = PNC.Core
local LiveBodyControl = PNC.LiveBodyControl
local Animation = PNC.Animation

local function squareKey(square)
    if not square then return nil end
    return tostring(square:getX())
        .. ":" .. tostring(square:getY())
        .. ":" .. tostring(square:getZ())
end

local function logPassageEvent(snapshot, body, state, action, eventName,
    reason)
    local objectSquare
    local modData
    local actionState
    local contextState
    local bumpType
    if not Core or not Core.LogInfo then return end
    objectSquare = action and action.object
        and action.object.getSquare
        and action.object:getSquare() or nil
    modData = body and body.getModData and body:getModData() or nil
    actionState = body and body.getActionStateName
        and body:getActionStateName() or ""
    contextState = LiveBodyControl
        and LiveBodyControl.GetActionContextStateName
        and LiveBodyControl.GetActionContextStateName(body) or ""
    bumpType = body and body.getBumpType
        and body:getBumpType() or modData
        and modData.PNC_BumpRequestedType or ""
    Core.LogInfo(
        "[PNC][PATH] passage_" .. tostring(eventName or "event")
            .. " npc=" .. tostring(snapshot and snapshot.id or "nil")
            .. " kind=" .. tostring(action and action.kind or "")
            .. " key=" .. tostring(action and action.key or "")
            .. " objectSquare=" .. tostring(squareKey(objectSquare)
                or "nil")
            .. " from=" .. tostring(action and (
                action.fromX or action.startX) or "nil")
            .. "," .. tostring(action and (
                action.fromY or action.startY) or "nil")
            .. "," .. tostring(action and (
                action.fromZ or action.startZ) or "nil")
            .. " to=" .. tostring(action and (
                action.toX or action.endX) or "nil")
            .. "," .. tostring(action and (
                action.toY or action.endY) or "nil")
            .. "," .. tostring(action and (
                action.toZ or action.endZ) or "nil")
            .. " action=" .. tostring(actionState)
            .. " context=" .. tostring(contextState)
            .. " bump=" .. tostring(bumpType or "")
            .. " reason=" .. tostring(reason or "")
    )
end

local function finishPassageBump(body)
    if Animation and Animation.FinishBump then
        Animation.FinishBump(body, true)
    elseif body and body.setVariable then
        body:setVariable("BumpAnimFinished", true)
    end
end

local function traversalPhase(body)
    if body and body.getVariableString then
        return string.lower(tostring(
            body:getVariableString("PNCTraversalPhase") or ""
        ))
    end
    return ""
end

local function bumpFinished(body)
    if body and body.getVariableBoolean
        and body:getVariableBoolean("BumpAnimFinished") == true
    then
        return true
    end
    if body and body.getVariableString then
        local value = string.lower(tostring(
            body:getVariableString("BumpAnimFinished") or ""
        ))
        return value == "true" or value == "1"
    end
    return false
end

local function objectBool(object, methodName)
    local method = object and object[methodName] or nil
    return type(method) == "function" and method(object) == true
end

Shared.SquareKey = squareKey
Shared.LogPassageEvent = logPassageEvent
Shared.FinishPassageBump = finishPassageBump
Shared.TraversalPhase = traversalPhase
Shared.BumpFinished = bumpFinished
Shared.ObjectBool = objectBool

Controller.FinishPassageBump = finishPassageBump
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Fence_Common"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Fence_Start"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Fence_Update"
do -- [folded from PNC_ClientNativePathController_Passage_Fence]
--[[
    PNC Native Passage: fence retry routing and vanilla climb recovery.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Controller = Sync.Internal.NativePathController
local Passage = Controller.PassageInternal
local Fence = Passage.FenceInternal

local TraversalQuery = PNC.TraversalQuery
local LiveBodyControl = PNC.LiveBodyControl
local clearOwnedPath = Controller.ClearOwnedPath
local beginMovementLease = Controller.BeginMovementLease

local function updateVanillaFenceClimb(body, state, now)
    local action = state and state.forcedTraversalAction or nil
    local actionState
    local crossed
    if not action then return false, nil end
    actionState = Fence.ActionStateName(body)
    crossed = Fence.Crossed(body, action)
    if crossed then
        clearOwnedPath(body, state)
        state.forcedTraversalAction = nil
        state.forcedTraversalState = nil
        state.forcedTraversalUntil = nil
        state.requestKey = nil
        state.fenceCooldownKey = action.fenceKey
        state.fenceCooldownUntil = now + Fence.Policy.CooldownMs
        state.failed = true
        state.retryAt = now
        return true, "native_fence_vanilla_crossed"
    end
    if actionState == "climbfence"
        and now < (tonumber(action.finishAt) or now)
    then
        beginMovementLease(body, state, action.key, now)
        return true, "native_fence_vanilla"
    end
    if now < (tonumber(action.startGraceUntil) or now) then
        beginMovementLease(body, state, action.key, now)
        return true, "native_fence_vanilla_starting"
    end
    if actionState == "climbfence"
        and LiveBodyControl
        and LiveBodyControl.SuppressZombieState
    then
        LiveBodyControl.SuppressZombieState(body, state, now)
    end
    clearOwnedPath(body, state)
    state.forcedTraversalAction = nil
    state.forcedTraversalState = nil
    state.forcedTraversalUntil = nil
    state.requestKey = nil
    state.fenceRetryKey = action.fenceKey
    state.fenceRetryAt = now + Fence.Policy.RetryBackoffMs
    state.failed = true
    state.retryAt = state.fenceRetryAt
    return true, "native_fence_vanilla_same_side"
end

local function tryFence(snapshot, body, state, passage, object, now)
    if not TraversalQuery.IsFence
        or TraversalQuery.IsFence(object) ~= true
    then
        return false, nil, nil
    end
    local key = Fence.Key(object, passage)
    if state.fenceRetryKey == key
        and now < (tonumber(state.fenceRetryAt) or 0)
    then
        clearOwnedPath(body, state)
        return true, true, "native_fence_retry_wait"
    end
    if state.fenceRetryKey == key then
        state.fenceRetryKey = nil
        state.fenceRetryAt = nil
    end
    if state.fenceCooldownKey == key
        and now < (tonumber(state.fenceCooldownUntil) or 0)
    then
        clearOwnedPath(body, state)
        return true, true, "native_fence_cooldown"
    end
    if state.fenceCooldownKey == key then
        state.fenceCooldownKey = nil
        state.fenceCooldownUntil = nil
    end
    local handled, reason = Fence.StartClimb(
        snapshot, body, state, passage, object, now
    )
    return true, handled, reason
end

Passage.TryFence = tryFence
Controller.UpdateVanillaFenceClimb = updateVanillaFenceClimb
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Window_Actions"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Window_Update"
do -- [folded from PNC_ClientNativePathController_Passage_Window]
--[[
    PNC Native Passage: select and start window obstruction responses.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Controller = Sync.Internal.NativePathController
local Passage = Controller.PassageInternal
local Shared = Passage.Shared
local Window = Passage.WindowInternal

local TraversalQuery = PNC.TraversalQuery
local PathService = PNC.PathService

local clearOwnedPath = Controller.ClearOwnedPath
local logState = Controller.LogState
local describeBody = Controller.DescribeBody
local WINDOW_COOLDOWN_MS = Window.CooldownMs
local WINDOW_LANDING_BACKOFF_MS = Window.LandingBackoffMs
local logPassageEvent = Shared.LogPassageEvent
local objectBool = Shared.ObjectBool

local function isWindowShortcutBlocked(body, goal, destination)
    if not goal or not destination
        or not TraversalQuery
        or not TraversalQuery.GetSquare
        or not TraversalQuery.GetInteriorState
    then
        return false
    end
    local actorSq = body and body.getSquare and body:getSquare()
        or TraversalQuery.GetSquare(body:getX(), body:getY(), body:getZ())
    local goalSq = TraversalQuery.GetSquare(goal.x, goal.y, goal.z or body:getZ())
    local fromIndoor = TraversalQuery.GetInteriorState(actorSq)
    local goalIndoor = TraversalQuery.GetInteriorState(goalSq)
    local destIndoor = TraversalQuery.GetInteriorState(destination)
    if fromIndoor == nil or goalIndoor == nil or destIndoor == nil then
        return false
    end
    if fromIndoor == false and goalIndoor == false and destIndoor == true then
        return true
    end
    if fromIndoor == true and goalIndoor == true and destIndoor == false then
        local ab = actorSq and actorSq.getBuilding and actorSq:getBuilding() or nil
        local gb = goalSq and goalSq.getBuilding and goalSq:getBuilding() or nil
        if ab ~= nil and ab == gb then
            return true
        end
    end
    return false
end

local function tryWindow(snapshot, body, state, passage, object, now, goal)
    if not TraversalQuery.IsWindow
        or not TraversalQuery.IsWindow(object)
    then
        return false, nil
    end
    local destination = Window.ResolveDestination(body, object, passage)
    if isWindowShortcutBlocked(body, goal or (state and state.goal), destination) then
        return false, "native_window_shortcut_blocked"
    end
    local open = objectBool(object, "IsOpen")
        or objectBool(object, "isOpen")
    local smashed = objectBool(object, "isSmashed")
        or objectBool(object, "IsSmashed")
    if not open and not smashed then
        if PathService and PathService.OpenWindowForNPC
            and PathService.OpenWindowForNPC(body, object)
        then
            clearOwnedPath(body, state)
            state.failed = true
            state.retryAt = now + 250
            logPassageEvent(
                snapshot,
                body,
                state,
                { kind = "window_open", object = object },
                "window_open",
                "opened"
            )
            logState(snapshot, "native_window_open", describeBody(body))
            return true, "native_window_open"
        end
        return Window.StartSmash(
            snapshot,
            body,
            state,
            object,
            now
        )
    end
    local canClimb = false
    if TraversalQuery.CanUseWindow then
        canClimb = TraversalQuery.CanUseWindow(object, body) == true
    elseif object.canClimbThrough then
        canClimb = object:canClimbThrough(body) == true
    end
    if canClimb then
        destination = destination or Window.ResolveDestination(body, object, passage)
        if destination
            and TraversalQuery.CanTraverseAt
            and not TraversalQuery.CanTraverseAt(
                destination:getX() + 0.5,
                destination:getY() + 0.5,
                destination:getZ()
            )
        then
            -- Do not enter a window animation when the opposite square is
            -- already occupied. The old flow started the climb, discovered
            -- the blocked landing only at completion, and immediately
            -- selected the same window again on the next retry.
            clearOwnedPath(body, state)
            state.failed = true
            state.retryAt = now + WINDOW_LANDING_BACKOFF_MS
            state.windowRetryObject = object
            state.windowRetryAt = state.retryAt
            logPassageEvent(
                snapshot,
                body,
                state,
                { kind = "window_climb", object = object,
                    toSquare = destination },
                "landing_blocked",
                "preflight"
            )
            logState(
                snapshot,
                "native_window_landing_wait",
                "backoff=" .. tostring(WINDOW_LANDING_BACKOFF_MS)
                    .. " " .. describeBody(body)
            )
            return true, "native_window_landing_wait"
        end
        -- Never hand an equipped managed IsoZombie to vanilla window state.
        -- The native state assumes player BodyDamage and was the source of
        -- the transient zombie animation/freeze and ClimbThroughWindowState
        -- failures seen during multiplayer traversal.
        return Window.StartClimb(
            snapshot,
            body,
            state,
            object,
            passage,
            now
        )
    end
    return false, nil
end

Passage.TryWindow = tryWindow
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage_Routing"
