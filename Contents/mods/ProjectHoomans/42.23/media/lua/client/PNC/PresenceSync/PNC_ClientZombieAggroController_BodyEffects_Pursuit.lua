PNC = PNC or {}
PNC.ZombieAggroEffects = PNC.ZombieAggroEffects or {}

local Effects = PNC.ZombieAggroEffects
Effects.Internal = Effects.Internal or {}
local Internal = Effects.Internal
local Core = PNC.Core
local Const = PNC.Const or {}

local PATH_REFRESH_MS = tonumber(Const.ZOMBIE_NPC_PATH_REFRESH_MS) or 350
local PATH_REFRESH_DISTANCE = tonumber(
    Const.ZOMBIE_NPC_PATH_REFRESH_DISTANCE) or 0.6
local PATH_STABLE_RETRY_MS = tonumber(Const.ZOMBIE_NPC_PATH_STABLE_RETRY_MS) or 1500
local BITE_DISTANCE = tonumber(Const.ZOMBIE_BITE_DISTANCE) or 1.2

Internal.Core = Core
Internal.PathRefreshMS = PATH_REFRESH_MS
Internal.PathRefreshDistance = PATH_REFRESH_DISTANCE
Internal.PathStableRetryMS = PATH_STABLE_RETRY_MS
Internal.BiteDistance = BITE_DISTANCE

local isMultiplayerMode = Internal.IsMultiplayerMode
local isManagedBody = Internal.IsManagedBody
local logPursuitDiagnostic = Internal.LogPursuitDiagnostic
local hasActivePNCBite = Internal.HasActivePNCBite
local PATH_REFRESH_MS = Internal.PathRefreshMS
local PATH_REFRESH_DISTANCE = Internal.PathRefreshDistance
local PATH_STABLE_RETRY_MS = Internal.PathStableRetryMS
local BITE_DISTANCE = Internal.BiteDistance

local function isDamageReactionAction(actionState)
    local reaction = PNC.CombatZombieReaction
    if reaction and type(reaction.IsDamageReactionStateName) == "function" then
        return reaction.IsDamageReactionStateName(actionState, true) == true
    end
    local name = string.lower(tostring(actionState or ""))
    if name == "" then return false end
    return name:find("bump", 1, true) ~= nil
        or name:find("stagger", 1, true) ~= nil
        or name:find("hitreaction", 1, true) ~= nil
        or name:find("hitwhilestaggered", 1, true) ~= nil
        or name:find("knockeddown", 1, true) ~= nil
        or name:find("knockdown", 1, true) ~= nil
        or name:find("falldown", 1, true) ~= nil
        or name:find("onground", 1, true) ~= nil
end

local function canWriteNativeControl(zombie, now, priority, intent)
    local aggro = PNC.ZombieAggro
    local internal = aggro and aggro.Internal or nil
    if internal and type(internal.CanWriteNativeControl) == "function" then
        return internal.CanWriteNativeControl(
            zombie,
            "ProjectHoomans",
            now,
            priority or 100,
            intent
        )
    end
    return true, "ProjectHoomans", nil
end

function Effects.ShouldRefreshPath(zombie, targetX, targetY, now, targetZ)
    local modData = zombie.getModData
        and zombie:getModData() or nil
    local policy = PNC.ZombieAggro and PNC.ZombieAggro.PathPolicy or nil
    local pathAtKey = "PNC_ClientAggroPathAt"
    local pathXKey = "PNC_ClientAggroPathX"
    local pathYKey = "PNC_ClientAggroPathY"
    local pathZKey = "PNC_ClientAggroPathZ"
    local x = tonumber(targetX) or zombie:getX()
    local y = tonumber(targetY) or zombie:getY()
    local z = tonumber(targetZ) or zombie:getZ()
    if not isMultiplayerMode() then
        -- Singleplayer shared pursuit and this client hook control the same
        -- zombie. Share their path timestamp so they cannot reset one route
        -- twice through independent throttles.
        pathAtKey = "PNC_AggroPathAt"
        pathXKey = "PNC_AggroPathX"
        pathYKey = "PNC_AggroPathY"
        pathZKey = "PNC_AggroPathZ"
    end
    local stalled = policy and policy.UpdateProgress
        and policy.UpdateProgress(zombie, modData, now) or false
    local lastX = modData and tonumber(modData[pathXKey]) or nil
    local lastY = modData and tonumber(modData[pathYKey]) or nil
    local lastZ = modData and tonumber(modData[pathZKey]) or nil
    local levelChanged = lastZ ~= nil and math.floor(lastZ) ~= math.floor(z)
    if not stalled and not levelChanged
        and policy and policy.IsFinderNearGoal
        and policy.IsFinderNearGoal(zombie, x, y, z)
    then
        return false
    end
    local action = zombie.getActionStateName
        and string.lower(tostring(zombie:getActionStateName() or "")) or ""
    local stateLost = action == "turnalerted"
        or action == "lunge"
        or action == "lunge-network"
    local dx = lastX and x - lastX or math.huge
    local dy = lastY and y - lastY or math.huge
    local lastAt = modData and tonumber(modData[pathAtKey]) or nil
    local elapsed = lastAt and now - lastAt or math.huge
    local movedSq = (dx * dx) + (dy * dy)
    local backoffMs = modData and tonumber(modData.PNC_AggroBackoffMs) or 0
    local effectiveRefreshMs = stateLost and 150 or math.max(PATH_REFRESH_MS, backoffMs)
    local effectiveStableMs = math.max(PATH_STABLE_RETRY_MS, backoffMs)
    if modData and lastAt and not levelChanged and (
        elapsed < effectiveRefreshMs
        or (not stateLost
            and movedSq < PATH_REFRESH_DISTANCE * PATH_REFRESH_DISTANCE
            and elapsed < effectiveStableMs)
    ) then
        return false
    end
    local sameFloor = math.floor(zombie:getZ()) == math.floor(z)
    local distSq = (x - zombie:getX()) ^ 2 + (y - zombie:getY()) ^ 2
    local closeWalkFast = sameFloor and distSq <= 36
        and (action == "walktoward" or action == "walktoward-network")
    if not closeWalkFast and policy and policy.CanAdmitAStar
        and not policy.CanAdmitAStar(
            zombie, now, levelChanged, sameFloor and distSq <= 36
        )
    then
        return false
    end
    if modData then
        modData[pathAtKey] = now
        modData[pathXKey] = x
        modData[pathYKey] = y
        modData[pathZKey] = z
        if policy and policy.ComputeRepathCooldown then
            policy.ComputeRepathCooldown(modData, stalled, levelChanged)
        end
    end
    return true
end

function Effects.RequestCoordinatePath(zombie, targetX, targetY, targetZ)
    local aggro = PNC.ZombieAggro
    if aggro and aggro.RequestCoordinatePath then
        return aggro.RequestCoordinatePath(
            zombie,
            targetX,
            targetY,
            targetZ
        )
    end
    if zombie.pathToLocationF then
        zombie:pathToLocationF(targetX, targetY, targetZ)
        return true, "pathToLocationF"
    end
    return false
end

function Effects.ApplySingleplayerAggro(
    zombie, body, distanceSq, now, npcId
)
    local refreshed
    local requested
    local requestReason
    local biteActive
    local canWrite
    local nativeOwner
    local nativePlayerOwned
    local nativePlayerTarget
    local aggro = PNC.ZombieAggro
    local internal = aggro and aggro.Internal or nil
    if internal and internal.ShouldYieldToNativePlayerAttack then
        nativePlayerOwned, nativePlayerTarget =
            internal.ShouldYieldToNativePlayerAttack(zombie, now)
        if nativePlayerOwned then
            Effects.HandoffToNativePlayer(
                zombie, nativePlayerTarget, now, false
            )
            return false
        end
    end
    canWrite, nativeOwner = canWriteNativeControl(zombie, now, 100)
    if not canWrite then
        logPursuitDiagnostic(
            zombie,
            npcId,
            "sp_native_control_denied",
            "owner=" .. tostring(nativeOwner),
            now
        )
        return false
    end
    Effects.ClearHeldItems(zombie)
    -- PNC bodies are IsoZombie shells. Build 42's native attack and window
    -- traversal events assume their target is an IsoPlayer and can dereference
    -- player-only state such as Moodles. Keep the shell out of those slots in
    -- both fresh and stale-target cases.
    Effects.ClearNativeCombatTarget(zombie)
    if body.setZombiesDontAttack then
        -- Native zombies must not acquire the IsoZombie shell as a combat
        -- target. PNC's abstract bite lane remains independently targetable.
        body:setZombiesDontAttack(true)
    end
    if zombie.isUseless and zombie.setUseless
        and zombie:isUseless()
    then
        zombie:setUseless(false)
    end
    -- Coordinate pursuit is safe for the IsoZombie shell representation. Do
    -- not call pathToCharacter here: Build 42 may promote that character goal
    -- into the same native combat state we are explicitly avoiding.
    if distanceSq > BITE_DISTANCE * BITE_DISTANCE then
        refreshed = Effects.ShouldRefreshPath(
            zombie,
            body:getX(),
            body:getY(),
            now
        )
        if refreshed then
            requested, requestReason = Effects.RequestCoordinatePath(
                zombie,
                body:getX(),
                body:getY(),
                body:getZ()
            )
            logPursuitDiagnostic(
                zombie, npcId,
                requested and "sp_path_requested"
                    or "sp_path_request_failed",
                "api=" .. tostring(requestReason or "pathToLocationF")
                    .. " distance=" .. tostring(math.sqrt(distanceSq))
                    .. " action=" .. tostring(
                        zombie.getActionStateName
                            and zombie:getActionStateName() or "unknown"
                    ),
                now
            )
        else
            logPursuitDiagnostic(
                zombie, npcId, "sp_path_refresh_suppressed",
                "distance=" .. tostring(math.sqrt(distanceSq)), now
            )
        end
    else
        biteActive = hasActivePNCBite(zombie)
        if not biteActive then
            refreshed = Effects.ShouldRefreshPath(
                zombie,
                body:getX(),
                body:getY(),
                now
            )
            if refreshed then
                requested, requestReason = Effects.RequestCoordinatePath(
                    zombie,
                    body:getX(),
                    body:getY(),
                    body:getZ()
                )
            end
            logPursuitDiagnostic(
                zombie, npcId,
                requested and "sp_close_path_requested"
                    or refreshed and "sp_close_path_request_failed"
                    or "sp_close_goal_kept",
                "distance=" .. tostring(math.sqrt(distanceSq))
                    .. " api=" .. tostring(requestReason or "pathToLocationF")
                    .. " action=" .. tostring(
                        zombie.getActionStateName
                            and zombie:getActionStateName() or "unknown"
                    ),
                now
            )
            if zombie.faceLocation then
                zombie:faceLocation(body:getX(), body:getY())
            elseif zombie.faceThisObject then
                zombie:faceThisObject(body)
            end
        else
            if zombie.faceLocation then
                zombie:faceLocation(body:getX(), body:getY())
            elseif zombie.faceThisObject then
                zombie:faceThisObject(body)
            end
            logPursuitDiagnostic(
                zombie, npcId, "sp_close_range_hold",
                "distance=" .. tostring(math.sqrt(distanceSq))
                    .. " biteDistance=" .. tostring(BITE_DISTANCE)
                    .. " action=" .. tostring(
                        zombie.getActionStateName
                            and zombie:getActionStateName() or "unknown"
                    ),
                now
            )
        end
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", true)
    end
    local policy = PNC.ZombieAggro and PNC.ZombieAggro.PathPolicy or nil
    if policy and policy.UpdateLungeVisual then
        local spZDist = math.abs(
            (tonumber(body:getZ()) or 0) - (tonumber(zombie:getZ()) or 0)
        )
        policy.UpdateLungeVisual(zombie, spZDist < 0.35 and distanceSq <= 12.25)
    end
    return true
end

Internal.IsDamageReactionAction = isDamageReactionAction
Internal.CanWriteNativeControl = canWriteNativeControl

require "PNC/PresenceSync/PNC_ClientZombieAggroController_BodyEffects_Directives"

return Effects
