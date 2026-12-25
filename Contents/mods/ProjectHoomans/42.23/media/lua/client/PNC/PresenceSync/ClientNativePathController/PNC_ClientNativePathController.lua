--[[
    Multiplayer native path controller.
    Ordered entry point for client-owned engine path delegation.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

require "PNC/Core/Pathing/PNC_TraversalAction"
do -- [folded from PNC_ClientNativePathController_Constants]
--[[
    PNC Client Native Path Controller: shared timing configuration
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Internal = Sync.Internal
Internal.NativePathController =
    Internal.NativePathController or {}
local Controller = Internal.NativePathController
local Const = PNC.Const or {}

local CONTROLLER_CHECK_MS = 250
local PROGRESS_EPSILON_SQ = 0.0025
local STALL_TIMEOUT_MS = math.max(
    1500,
    tonumber(Const and Const.CLIENT_NATIVE_PATH_STALL_MS)
        or 3000
)
local RETRY_BASE_MS = math.max(
    250,
    tonumber(Const and Const.CLIENT_NATIVE_PATH_RETRY_BASE_MS)
        or 350
)
local RETRY_MAX_MS = math.max(
    RETRY_BASE_MS,
    tonumber(Const and Const.CLIENT_NATIVE_PATH_RETRY_MAX_MS)
        or 4000
)
local REQUEST_GRACE_MS = math.max(
    500,
    tonumber(Const and Const.CLIENT_NATIVE_PATH_REQUEST_GRACE_MS)
        or 900
)
local MOVEMENT_LEASE_MS = math.max(
    250,
    tonumber(Const and Const.CLIENT_NATIVE_MOVEMENT_LEASE_MS)
        or 750
)
local PASSAGE_PROBE_COOLDOWN_MS = math.max(
    100,
    tonumber(Const and Const.CLIENT_NATIVE_PASSAGE_PROBE_COOLDOWN_MS)
        or 250
)
local PASSAGE_STALL_PROBE_MS = math.max(
    250,
    tonumber(Const and Const.CLIENT_NATIVE_PASSAGE_STALL_PROBE_MS)
        or 750
)
local WINDOW_SMASH_IMPACT_MS = 650
local WINDOW_SMASH_FINISH_MS = 1050

Controller.CONTROLLER_CHECK_MS = CONTROLLER_CHECK_MS
Controller.PROGRESS_EPSILON_SQ = PROGRESS_EPSILON_SQ
Controller.STALL_TIMEOUT_MS = STALL_TIMEOUT_MS
Controller.RETRY_BASE_MS = RETRY_BASE_MS
Controller.RETRY_MAX_MS = RETRY_MAX_MS
Controller.REQUEST_GRACE_MS = REQUEST_GRACE_MS
Controller.MOVEMENT_LEASE_MS = MOVEMENT_LEASE_MS
Controller.PASSAGE_PROBE_COOLDOWN_MS = PASSAGE_PROBE_COOLDOWN_MS
Controller.PASSAGE_STALL_PROBE_MS = PASSAGE_STALL_PROBE_MS
Controller.WINDOW_SMASH_IMPACT_MS = WINDOW_SMASH_IMPACT_MS
Controller.WINDOW_SMASH_FINISH_MS = WINDOW_SMASH_FINISH_MS
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_State"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Goal"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Passage"
do -- [folded from PNC_ClientNativePathController_Binding]
--[[
    PNC Client Native Path Controller: snapshot binding
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Internal = Sync.Internal
Internal.NativePathController =
    Internal.NativePathController or {}
local Controller = Internal.NativePathController
local Core = PNC.Core
local LiveBodyControl = PNC.LiveBodyControl
local ensureState = Controller.EnsureState
local buildGoal = Controller.BuildGoal
local requestKey = Controller.RequestKey
local hasBodyActionLock = Controller.HasBodyActionLock
local clearOwnedPath = Controller.ClearOwnedPath
local beginMovementLease = Controller.BeginMovementLease
local finishPassageBump = Controller.FinishPassageBump

function Internal.BindNativePathSnapshot(snapshot, body, now)
    if not body
        or not Core
        or not Core.IsClientOnly
        or Core.IsClientOnly() ~= true
    then
        return false
    end
    now = tonumber(now)
        or (Core.Now and Core.Now() or 0)
    local state = ensureState(body)
    local goal = buildGoal(snapshot, body)
    local key = goal and requestKey(snapshot, goal) or nil
    state.snapshot = snapshot
    state.lastSeenAt = now
    state.releasePending = false
    if state.passageAction
        and snapshot
        and snapshot.visualState
        and snapshot.visualState.attackActive == true
    then
        finishPassageBump(body)
        state.passageAction = nil
    end
    -- Presence visuals run immediately after this bind. Release a delegated
    -- PathFindBehavior2 route here, before PlayBump selects the attack clip;
    -- waiting for the later OnZombieUpdate callback lets pathfind locomotion
    -- swallow the first (and often only) melee animation edge.
    if not goal
        and state.owned == true
        and (
            hasBodyActionLock(body)
            or (
                snapshot
                and snapshot.visualState
                and snapshot.visualState.attackActive == true
            )
        )
    then
        clearOwnedPath(body, state)
    end
    if goal
        and (
            state.requestKey ~= key
            or state.owned == true
        )
    then
        beginMovementLease(body, state, key, now)
    elseif not goal
        and LiveBodyControl
        and LiveBodyControl.EndNativeMovementLease
    then
        LiveBodyControl.EndNativeMovementLease(
            body,
            state.leaseKey
        )
        state.leaseKey = nil
    end
    if (goal or hasBodyActionLock(body))
        and LiveBodyControl
        and LiveBodyControl.SetManagedBodyUseless
    then
        LiveBodyControl.SetManagedBodyUseless(
            body,
            false,
            true
        )
    elseif (goal or hasBodyActionLock(body))
        and body.setUseless
    then
        body:setUseless(false)
    end
    return goal ~= nil
end
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Request"
do -- [folded from PNC_ClientNativePathController_Recovery]
--[[
    PNC Client Native Path Controller: forced traversal and request recovery.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}
PNC.ClientPresenceSync.Internal.NativePathController =
    PNC.ClientPresenceSync.Internal.NativePathController or {}

local Controller = PNC.ClientPresenceSync.Internal.NativePathController
local LiveBodyControl = PNC.LiveBodyControl
local updateVanillaFenceClimb = Controller.UpdateVanillaFenceClimb
local beginMovementLease = Controller.BeginMovementLease
local clearOwnedPath = Controller.ClearOwnedPath
local retryDelay = Controller.RetryDelay
local logState = Controller.LogState
local describeBody = Controller.DescribeBody
local RETRY_BASE_MS = Controller.RETRY_BASE_MS

local function updateForcedTraversal(body, state, key, now)
    if state.forcedTraversalState == "climbfence"
        and updateVanillaFenceClimb
    then
        local fenceHandled
        local fenceState
        fenceHandled, fenceState = updateVanillaFenceClimb(
            body, state, now
        )
        if fenceHandled then
            return true, fenceState
        end
    end
    local forcedState = state.forcedTraversalState
        or "climbwindow"
    local actionState = body.getActionStateName
        and string.lower(tostring(
            body:getActionStateName() or ""
        )) or ""
    if actionState == forcedState
        and now < state.forcedTraversalUntil
    then
        beginMovementLease(body, state, key, now)
        return true, forcedState == "climbwindow"
            and "native_window_climb"
            or "native_traversal"
    end
    if actionState == forcedState
        and LiveBodyControl
        and LiveBodyControl.SuppressZombieState
    then
        LiveBodyControl.SuppressZombieState(body, state, now)
    end
    state.forcedTraversalUntil = nil
    state.forcedTraversalState = nil
    state.forcedTraversalAction = nil
    state.requestKey = nil
    state.failed = true
    state.retryAt = now + RETRY_BASE_MS
    return false, nil
end

local function recoverFailedPath(
    snapshot,
    body,
    state,
    behavior,
    goal,
    now,
    requestDropped
)
    if behavior.cancel then behavior:cancel() end
    if behavior.reset then behavior:reset() end
    if body.setPath2 then body:setPath2(nil) end
    if LiveBodyControl
        and LiveBodyControl.SuppressZombieState
    then
        LiveBodyControl.SuppressZombieState(body, state, now)
    end
    if LiveBodyControl
        and LiveBodyControl.EndNativeMovementLease
    then
        LiveBodyControl.EndNativeMovementLease(
            body,
            state.leaseKey
        )
    end
    state.failed = true
    state.owned = false
    state.leaseKey = nil
    state.retryAt = now + retryDelay(state)
    logState(
        snapshot,
        "native_controller_failed",
        "reason=" .. tostring(
            requestDropped
                and "engine_request_dropped"
                or "movement_stalled"
        )
            .. " revision=" .. tostring(goal.revision)
            .. " retry=" .. tostring(state.retries)
            .. describeBody(body)
    )
    return true, "native_path_failed"
end

Controller.UpdateForcedTraversal = updateForcedTraversal
Controller.RecoverFailedPath = recoverFailedPath
end
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Update"
require "PNC/PresenceSync/ClientNativePathController/PNC_ClientNativePathController_Lifecycle"

return PNC.ClientPresenceSync.Internal
