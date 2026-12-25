-- PNC_ClientZombieAggroController_BodyEffects_Directives.lua
-- Coordinate pursuit directives, release, and native player handoff effects.

local Effects = PNC.ZombieAggroEffects
local Internal = Effects.Internal
local Core = Internal.Core
local isManagedBody = Internal.IsManagedBody
local logPursuitDiagnostic = Internal.LogPursuitDiagnostic
local BITE_DISTANCE = Internal.BiteDistance
local isDamageReactionAction = Internal.IsDamageReactionAction
local canWriteNativeControl = Internal.CanWriteNativeControl

function Effects.ApplyCoordinateDirective(
    zombie, targetX, targetY, targetZ, now, npcId, approach,
    owner, provider, leaseUntil, priority, reason
)
    local x = tonumber(targetX)
    local y = tonumber(targetY)
    local z = tonumber(targetZ)
    local dx
    local dy
    local distanceSq
    local zDistance
    local actionState
    local refreshed
    local requested
    local requestReason
    local nativePlayerOwned
    local nativePlayerTarget
    local aggro = PNC.ZombieAggro
    local internal = aggro and aggro.Internal or nil
    if not zombie or x == nil or y == nil or z == nil then
        return false
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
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
    local canWrite, nativeOwner = canWriteNativeControl(zombie, now, priority)
    if not canWrite then
        logPursuitDiagnostic(
            zombie,
            npcId,
            "mp_native_control_denied",
            "owner=" .. tostring(nativeOwner),
            now
        )
        return false
    end
    if zombie.getModData then
        local modData = zombie:getModData()
        if modData then
            modData.PNC_ZombiePursuitOwner = owner or "ProjectHoomans"
            modData.PNC_ZombiePursuitProvider = provider or "Hoomans"
            modData.PNC_ZombiePursuitTarget = npcId
            modData.PNC_ZombiePursuitRevision = tonumber(
                modData.PNC_ZombiePursuitRevision
            ) or 0
            modData.PNC_ZombiePursuitUntil = tonumber(leaseUntil)
                or (now + 1100)
            modData.PNC_ZombiePursuitPriority = tonumber(priority) or 100
            modData.PNC_ZombiePursuitReason = reason or "hoomans_npc"
        end
    end
    Effects.ClearHeldItems(zombie)
    Effects.ClearNativeCombatTarget(zombie)
    if zombie.isUseless and zombie.setUseless
        and zombie:isUseless()
    then
        zombie:setUseless(false)
    end
    dx = x - zombie:getX()
    dy = y - zombie:getY()
    distanceSq = (dx * dx) + (dy * dy)
    zDistance = math.abs(z - zombie:getZ())
    actionState = zombie.getActionStateName
        and string.lower(tostring(zombie:getActionStateName() or ""))
        or ""
    local hitSettling = PNC.CombatZombieReaction
        and type(PNC.CombatZombieReaction.IsEngineHitSettling) == "function"
        and PNC.CombatZombieReaction.IsEngineHitSettling(zombie, now) == true
        or false
    local inDamageReaction = isDamageReactionAction(actionState) or hitSettling
    if not inDamageReaction and (
        distanceSq > BITE_DISTANCE * BITE_DISTANCE
        or zDistance >= 0.3
        or approach == true
    ) then
        refreshed = Effects.ShouldRefreshPath(zombie, x, y, now, z)
        if refreshed then
            requested, requestReason = Effects.RequestCoordinatePath(
                zombie, x, y, z
            )
            logPursuitDiagnostic(
                zombie, npcId,
                requested and "mp_path_requested"
                    or "mp_path_request_failed",
                "api=" .. tostring(requestReason or "pathToLocationF")
                    .. " distance=" .. tostring(math.sqrt(distanceSq))
                    .. " zDistance=" .. tostring(zDistance)
                    .. " approach=" .. tostring(approach == true)
                    .. " action=" .. actionState
                    .. " targetX=" .. tostring(x)
                    .. " targetY=" .. tostring(y),
                now
            )
        else
            logPursuitDiagnostic(
                zombie, npcId, "mp_path_refresh_suppressed",
                "distance=" .. tostring(math.sqrt(distanceSq))
                    .. " approach=" .. tostring(approach == true)
                    .. " targetX=" .. tostring(x)
                    .. " targetY=" .. tostring(y),
                now
            )
        end
    elseif inDamageReaction then
        logPursuitDiagnostic(
            zombie, npcId, "mp_damage_reaction_hold",
            "action=" .. actionState
                .. " hitSettling=" .. tostring(hitSettling)
                .. " distance=" .. tostring(math.sqrt(distanceSq)),
            now
        )
    elseif zombie.faceLocation then
        zombie:faceLocation(x, y)
        logPursuitDiagnostic(
            zombie, npcId, "mp_close_range_hold",
            "distance=" .. tostring(math.sqrt(distanceSq))
                .. " zDistance=" .. tostring(zDistance)
                .. " approach=" .. tostring(approach == true)
                .. " biteDistance=" .. tostring(BITE_DISTANCE),
            now
        )
    else
        logPursuitDiagnostic(
            zombie, npcId, "mp_close_range_no_face_api",
            "distance=" .. tostring(math.sqrt(distanceSq))
                .. " zDistance=" .. tostring(math.abs(z - zombie:getZ())),
            now
        )
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", true)
    end
    local policy = PNC.ZombieAggro and PNC.ZombieAggro.PathPolicy or nil
    if policy and policy.UpdateLungeVisual then
        policy.UpdateLungeVisual(
            zombie,
            not inDamageReaction and zDistance < 0.35 and distanceSq <= 12.25
        )
    end
    return true
end

function Effects.ReleaseCoordinateDirective(zombie, intent)
    local modData
    local canWrite
    local nativeOwner
    if not zombie then
        return false
    end
    canWrite, nativeOwner = canWriteNativeControl(
        zombie,
        Core and Core.Now and Core.Now() or 0,
        100,
        intent
    )
    if not canWrite then
        logPursuitDiagnostic(
            zombie,
            nil,
            "native_control_release_denied",
            "owner=" .. tostring(nativeOwner),
            Core and Core.Now and Core.Now() or 0
        )
        return false
    end
    modData = zombie.getModData and zombie:getModData() or nil
    if modData then
        modData.PNC_ClientAggroPathAt = nil
        modData.PNC_ClientAggroPathX = nil
        modData.PNC_ClientAggroPathY = nil
    end
    if PNC.ZombieAggro
        and PNC.ZombieAggro.Internal
        and PNC.ZombieAggro.Internal.ReleasePursuitLease
    then
        PNC.ZombieAggro.Internal.ReleasePursuitLease(
            zombie,
            "ProjectHoomans"
        )
    end
    -- Cancel the old coordinate goal without creating a native NPC target.
    -- Vanilla may reacquire a player on its next state update.
    local behavior = zombie.getPathFindBehavior2
        and zombie:getPathFindBehavior2() or nil
    if behavior and behavior.cancel then behavior:cancel() end
    if zombie.setPath2 then zombie:setPath2(nil) end
    if zombie.setVariable then
        zombie:setVariable("bPathfind", false)
        zombie:setVariable("bMoving", false)
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", false)
        zombie:setVariable("PNCZombieLunge", false)
    end
    if intent == "native_player_handoff" and modData then
        modData.PNC_NativeCombatHandoffApplied = true
    end
    return true
end

function Effects.ApplyPlayerTarget(zombie, player)
    local currentTarget = zombie.getTarget and zombie:getTarget() or nil
    local canWrite, nativeOwner = canWriteNativeControl(
        zombie,
        Core and Core.Now and Core.Now() or 0,
        100,
        "native_player_handoff"
    )
    if not canWrite then
        logPursuitDiagnostic(
            zombie,
            nil,
            "player_handoff_denied",
            "owner=" .. tostring(nativeOwner),
            Core and Core.Now and Core.Now() or 0
        )
        return false
    end
    if PNC.ZombieAggro
        and PNC.ZombieAggro.Internal
        and PNC.ZombieAggro.Internal.GetPursuitLease
        and PNC.ZombieAggro.Internal.GetPursuitLease(
            zombie,
            Core and Core.Now and Core.Now() or 0
        )
    then
        Effects.ReleaseCoordinateDirective(zombie, "native_player_handoff")
        currentTarget = zombie.getTarget and zombie:getTarget() or nil
    end
    if isManagedBody(currentTarget) then
        Effects.ReleaseManagedTarget(zombie)
        currentTarget = zombie.getTarget and zombie:getTarget() or nil
    end
    if player and currentTarget ~= player and zombie.setTarget then
        zombie:setTarget(player)
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", false)
        zombie:setVariable("PNCZombieLunge", false)
    end
end

function Effects.HandoffToNativePlayer(zombie, player, now, hasDirective)
    local aggro = PNC.ZombieAggro
    local internal = aggro and aggro.Internal or nil
    if hasDirective then
        Effects.ReleaseCoordinateDirective(zombie, "native_player_handoff")
    end
    if internal and internal.BeginNativePlayerHandoff then
        return internal.BeginNativePlayerHandoff(
            zombie, player, now, "player_target_client"
        )
    end
    if player and zombie.getTarget and zombie:getTarget() ~= player
        and zombie.setTarget
    then
        zombie:setTarget(player)
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", false)
        zombie:setVariable("PNCZombieLunge", false)
    end
    return true
end

function Effects.ReleaseManagedTarget(zombie)
    local target = zombie.getTarget and zombie:getTarget() or nil
    local attackedBy = zombie.getAttackedBy
        and zombie:getAttackedBy() or nil
    if not canWriteNativeControl(
        zombie,
        Core and Core.Now and Core.Now() or 0,
        100
    ) then
        return false
    end
    if isManagedBody(target) and zombie.setTarget then
        zombie:setTarget(nil)
    end
    if isManagedBody(attackedBy) and zombie.setAttackedBy then
        zombie:setAttackedBy(nil)
    end
    if zombie.setTargetSeenTime then
        zombie:setTargetSeenTime(0)
    end
    if zombie.clearAggroList then
        zombie:clearAggroList()
    end
    if zombie.setVariable then
        zombie:setVariable("NoLungeAttack", false)
        zombie:setVariable("ZombieBiteDone", false)
    end
    if zombie.setNoTeeth then
        zombie:setNoTeeth(false)
    end
end
