local LiveBodyControl = PNC.LiveBodyControl
local Internal = LiveBodyControl.Internal
local ActorControl = PNC.ActorControl
local VANILLA_PASSAGE_GUARD_LOGGED = Internal.VANILLA_PASSAGE_GUARD_LOGGED
local passageMovementState = Internal.passageMovementState
local isClosedPassageDoor = Internal.isClosedPassageDoor
local openPassageDoorAhead = Internal.openPassageDoorAhead
local isClientState = Internal.isClientState

local function hasOwnedTraversalLease(lane, modData)
    if lane and (
        lane.traversalAction ~= nil
        or lane.vanillaFenceAction ~= nil
    ) then
        return true
    end
    if modData
        and modData.PNC_BumpActionLease == true
        and LiveBodyControl.IsTraversalBumpType
        and LiveBodyControl.IsTraversalBumpType(
            modData.PNC_BumpRequestedType
        )
    then
        return true
    end
    return false
end

local function clearFenceVaultVariables(zombie)
    if not zombie then return end
    -- ClimbOverFenceState.setParams() captures RUN/SPRINT directly from
    -- owner.isRunning()/isSprinting(), and enter() calls
    -- shouldFallAfterVaultOver() (which NPEs on null BodyDamage) whenever
    -- VaultOverRun/VaultOverSprint is true. Clear native running/sprinting too.
    if zombie.setRunning then
        zombie:setRunning(false)
    end
    if zombie.setSprinting then
        zombie:setSprinting(false)
    end
    if zombie.setVariable then
        zombie:setVariable("ClimbingFence", false)
        zombie:setVariable("ClimbFenceStarted", false)
        zombie:setVariable("ClimbFenceFinished", true)
        zombie:setVariable("VaultOverRun", false)
        zombie:setVariable("VaultOverSprint", false)
    end
    if zombie.clearVariable then
        zombie:clearVariable("ClimbFenceOutcome")
        zombie:clearVariable("ClimbFenceFlopped")
    end
end

local function hasActiveOrPendingFenceClimb(zombie, actionState, contextState)
    if actionState == "climbfence"
        or contextState == "climbfence"
        or actionState == "climbwall"
        or contextState == "climbwall"
    then
        return true
    end
    if zombie.isCurrentState then
        if ClimbOverFenceState and ClimbOverFenceState.instance
            and zombie:isCurrentState(ClimbOverFenceState.instance())
        then
            return true
        end
        if ClimbOverWallState and ClimbOverWallState.instance
            and zombie:isCurrentState(ClimbOverWallState.instance())
        then
            return true
        end
    end
    if zombie.getVariableBoolean and (
        zombie:getVariableBoolean("ClimbingFence") == true
        or zombie:getVariableBoolean("VaultOverRun") == true
        or zombie:getVariableBoolean("VaultOverSprint") == true
    ) then
        return true
    end
    return false
end

function LiveBodyControl.BlockVanillaPassage(zombie, lane, now)
    local modData
    local actionState
    local contextState
    local object
    local kind
    local behavior
    local fenceHazard
    local nativeStateSuppressed = false
    if not zombie then return false end
    modData = zombie.getModData and zombie:getModData() or nil
    actionState = LiveBodyControl.GetActionStateName(zombie)
    contextState = LiveBodyControl.GetActionContextStateName
        and LiveBodyControl.GetActionContextStateName(zombie) or actionState

    -- Central guard across all behaviors (combat, kiting, self-treatment, idle):
    -- managed IsoZombie shells have getBodyDamage() == null, so entering
    -- ClimbOverFenceState.shouldFallAfterVaultOver() throws an NPE. Intercept
    -- any active or pending native fence/vault state even when the actor is
    -- stationary, bumped (e.g. SelfBandage), or rotated away from the fence.
    if not hasOwnedTraversalLease(lane, modData)
        and hasActiveOrPendingFenceClimb(zombie, actionState, contextState)
    then
        clearFenceVaultVariables(zombie)
        behavior = zombie.getPathFindBehavior2
            and zombie:getPathFindBehavior2() or nil
        if behavior then
            if behavior.cancel then behavior:cancel() end
            if behavior.reset then behavior:reset() end
        end
        if zombie.setPath2 then zombie:setPath2(nil) end
        Internal.clearVanillaIntent(zombie)
        if LiveBodyControl.ResetNativePassageActionContext then
            LiveBodyControl.ResetNativePassageActionContext(zombie)
        end
        if LiveBodyControl.ResetNativeMovementState then
            LiveBodyControl.ResetNativeMovementState(zombie)
        end
        if zombie.changeState
            and ZombieIdleState
            and ZombieIdleState.instance
        then
            zombie:changeState(ZombieIdleState.instance())
        end
        if PNC.PerformanceScalingDiagnostics
            and PNC.PerformanceScalingDiagnostics.Increment
        then
            pcall(PNC.PerformanceScalingDiagnostics.Increment,
                "LiveBodyControl.VanillaFenceBlocked")
        end
        if lane then
            lane.lastVanillaFenceGuardAt = tonumber(now)
                or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
        end
        return true, "fence"
    end

    object, kind = LiveBodyControl.GetVanillaPassageAhead(zombie)
    if not object then
        return false
    end
    --[[
        A climbable passage ahead is the exact geometry where vanilla reaches
        IsoZombie.tryThump() -> IsoGameCharacter.climbThroughWindow() this same
        frame. Two things must happen before that:

        Heavy hand items are stowed earlier in the zombie-update lane by
        ClearHeavyItemsForClimbAhead (client only, because the failing packet is
        client only). Here native movement is stopped: the original guard only
        did this for bodies already in a PNC passage state, so a shell whose
        action state was idle - right after a window smash or a
        rematerialization, for example - fell through to the player-only climb.
    ]]
    local climbable = kind == "window"
        or kind == "window_frame"
        or kind == "thumpable"
    fenceHazard = kind == "fence"
    -- A hoppable low door or fence is vaulted through the player-only
    -- ClimbOverFenceState, which throws for an IsoZombie. It must be treated as
    -- a hazard on both sides, not just on the client.
    local vaultHazard = kind == "door"
        and LiveBodyControl.IsHoppableLowDoor(object)
    local moving = LiveBodyControl.IsNativeMoving(zombie)
    local hasNativePath = zombie.getPath2 and zombie:getPath2() ~= nil or false
    if not passageMovementState(actionState)
        and not ((climbable and isClientState() and moving)
            or ((vaultHazard or fenceHazard) and (moving or hasNativePath)))
    then
        -- Even when stationary or in a non-movement bump (e.g. SelfBandage),
        -- strip vault-run/climb variables near a fence/low-door so ActionContext
        -- cannot transition into ClimbOverFenceState on the next postupdate.
        if (vaultHazard or fenceHazard) and not hasOwnedTraversalLease(lane, modData) then
            clearFenceVaultVariables(zombie)
        end
        return false
    end
    if kind == "door" then
        if vaultHazard then
            -- Fall through to the block below. Opening a hoppable low door
            -- would only create the vaultable state that throws, so the PNC
            -- action runtime owns this crossing instead.
        elseif isClosedPassageDoor(object) then
            -- Open a closed door the body is pressed against and let the
            -- vanilla path continue, instead of cancelling movement and leaving
            -- the body to re-request a path that the closed door keeps failing.
            if openPassageDoorAhead(zombie, object, now) then
                return false, kind
            end
        else
            -- An already open, non-vaultable door is not a blockage.
            return false, kind
        end
    end
    if hasOwnedTraversalLease(lane, modData) then
        return false
    end
    if vaultHazard or fenceHazard then
        clearFenceVaultVariables(zombie)
    end
    behavior = zombie.getPathFindBehavior2
        and zombie:getPathFindBehavior2() or nil
    if behavior then
        if behavior.cancel then behavior:cancel() end
        if behavior.reset then behavior:reset() end
    end
    if zombie.setPath2 then zombie:setPath2(nil) end
    Internal.clearVanillaIntent(zombie)
    if (climbable or vaultHazard or fenceHazard)
        and LiveBodyControl.ResetNativeMovementState
    then LiveBodyControl.ResetNativeMovementState(zombie) end
    if LiveBodyControl.SuppressZombieState then
        nativeStateSuppressed = LiveBodyControl.SuppressZombieState(
            zombie,
            lane,
            now
        ) == true
    end
    -- SuppressZombieState intentionally does nothing for an idle action
    -- context.  IsoZombie.tryThump() runs after this callback and checks the
    -- native root state instead, so an idle action context can still leave a
    -- PathFind/WalkToward root active and enter the player-only
    -- ClimbOverFenceState.  Force the managed body idle at this boundary when
    -- no PNC traversal lease owns the passage (the owned-lease case returned
    -- above).
    if not nativeStateSuppressed
        and zombie.changeState
        and ZombieIdleState
        and ZombieIdleState.instance
    then
        zombie:changeState(ZombieIdleState.instance())
    end
    if PNC.PerformanceScalingDiagnostics
        and PNC.PerformanceScalingDiagnostics.Increment
    then
        if climbable then
            pcall(PNC.PerformanceScalingDiagnostics.Increment,
                "LiveBodyControl.VanillaClimbBlocked")
        elseif vaultHazard then
            pcall(PNC.PerformanceScalingDiagnostics.Increment,
                "LiveBodyControl.VanillaVaultBlocked")
        elseif fenceHazard then
            pcall(PNC.PerformanceScalingDiagnostics.Increment,
                "LiveBodyControl.VanillaFenceBlocked")
        end
    end
    if lane and fenceHazard then
        lane.lastVanillaFenceGuardAt = tonumber(now)
            or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    end
    if lane and climbable then
        local guardNow = tonumber(now)
            or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
        local objSq = object and type(object.getSquare) == "function"
            and object:getSquare() or nil
        local wx = objSq and type(objSq.getX) == "function" and objSq:getX()
            or math.floor(tonumber(zombie:getX()) or 0)
        local wy = objSq and type(objSq.getY) == "function" and objSq:getY()
            or math.floor(tonumber(zombie:getY()) or 0)
        local wz = objSq and type(objSq.getZ) == "function" and objSq:getZ()
            or math.floor(tonumber(zombie:getZ()) or 0)
        local prev = lane.windowBlockedDetour
        local prevCount = (type(prev) == "table" and guardNow < (tonumber(prev.expiresAt) or 0))
            and (tonumber(prev.count) or 0) or 0
        local sameWindow = type(prev) == "table" and prev.x == wx and prev.y == wy and prev.z == wz
        lane.windowBlockedDetour = {
            x = wx,
            y = wy,
            z = wz,
            at = guardNow,
            expiresAt = guardNow + 4000,
            count = prevCount + 1,
            needsReplan = true,
            -- Preserve an already-picked detour waypoint only if we haven't
            -- struck the exact same window again after starting it.
            detourX = (not sameWindow and type(prev) == "table") and prev.detourX or nil,
            detourY = (not sameWindow and type(prev) == "table") and prev.detourY or nil,
            steeringKind = (not sameWindow and type(prev) == "table") and prev.steeringKind or nil,
        }
    end
    local logNow = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local lastLoggedAt = tonumber(VANILLA_PASSAGE_GUARD_LOGGED[zombie]) or -1
    -- Routine fence guards are already counted via LiveBodyControl.VanillaFenceBlocked.
    -- Keep LogWarn for genuinely blocked/locked doors or unexpected passage kinds.
    if kind ~= "fence"
        and (lastLoggedAt < 0 or (logNow - lastLoggedAt) >= 30000)
        and PNC.Core
        and PNC.Core.LogWarn
    then
        VANILLA_PASSAGE_GUARD_LOGGED[zombie] = logNow
        PNC.Core.LogWarn(
            "[PNC][PATH] vanilla_passage_guard kind=" .. tostring(kind)
                .. " action=" .. tostring(actionState)
                .. " bump=" .. tostring(
                    modData and modData.PNC_BumpRequestedType or ""
                )
        )
    end
    return true, kind
end

-- Recover a stale vanilla passage through the exposed character state and
-- traversal variables. ActionContext itself is internal Java userdata and
-- cannot be indexed or mutated from Lua in Build 42.
