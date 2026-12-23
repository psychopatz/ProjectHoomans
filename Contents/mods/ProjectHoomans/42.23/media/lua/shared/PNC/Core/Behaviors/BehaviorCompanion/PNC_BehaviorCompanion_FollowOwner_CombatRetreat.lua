-- Locked combat-retreat ownership for live FollowOwner ticks.

PNC = PNC or {}
PNC.BehaviorCompanion = PNC.BehaviorCompanion or {}
PNC.BehaviorCompanion.Internal = PNC.BehaviorCompanion.Internal or {}

local Companion = PNC.BehaviorCompanion
local H = Companion.Internal.FollowOwnerCombatRetreat
if type(H) ~= "table" then
    return Companion
end

local Const = H.Const
local CombatTactics = H.CombatTactics
local BehaviorCombat = H.BehaviorCombat
local SetFollowMode = H.SetFollowMode

function H.TryHandle(record, zombie, now)
    local retreatState
    local retreatWasActive
    local retreatContinued
    local retreatReason
    local combatTarget

    if not CombatTactics
        or not CombatTactics.Internal
        or not CombatTactics.Internal.EnsureRetreatState
    then
        return false, nil
    end
    retreatState = CombatTactics.Internal.EnsureRetreatState(record)
    if retreatState and retreatState.lowStaminaPhase == "recover" then
        if CombatTactics.CanReengage and not CombatTactics.CanReengage(record) then
            -- Never freeze in place to catch breath if the owner is moving away
            -- or out of close range, or if zombies are closing in: yield to
            -- FollowOwner movement so the companion keeps up with the player.
            local Common = PNC.BehaviorCommon
            local owner = Common and Common.GetOwner and Common.GetOwner(record) or nil
            local followState = Companion.Internal and Companion.Internal.GetFollowState
                and Companion.Internal.GetFollowState(record) or nil
            local ownerMoving = followState and followState.ownerMoving == true
            local ownerFar = false
            if owner and owner.getX and owner.getY and PNC.Core and PNC.Core.DistanceSq then
                local walkDist = tonumber(Const and Const.FOLLOW_WALK_DISTANCE) or 4.0
                ownerFar = PNC.Core.DistanceSq(
                    record.x, record.y, owner:getX(), owner:getY()
                ) >= (walkDist * walkDist)
            end
            local threatTooClose = false
            local activeTarget = record.runtime and record.runtime.target or nil
            if activeTarget and activeTarget.x ~= nil and activeTarget.y ~= nil
                and PNC.Core and PNC.Core.DistanceSq
            then
                local safeRad = tonumber(Const and Const.COMBAT_RECOVERY_SAFETY_RADIUS) or 4.6
                threatTooClose = PNC.Core.DistanceSq(
                    record.x, record.y, activeTarget.x, activeTarget.y
                ) < (safeRad * safeRad)
            end
            if ownerMoving or ownerFar or threatTooClose then
                return false, retreatState
            end
            if CombatTactics.Internal.RequestHold then
                CombatTactics.Internal.RequestHold(record, zombie, "recovering_stamina_safe")
            end
            SetFollowMode(record, "combat_retreat")
            return true, retreatState
        end
        retreatState.lowStaminaPhase = nil
        retreatState.lowStaminaAttackUntil = 0
        if CombatTactics.EndStaminaRecovery then
            CombatTactics.EndStaminaRecovery(record)
        end
    end
    retreatWasActive = retreatState
        and (retreatState.phase == "retreat" or retreatState.phase == "strafe")
    if not retreatWasActive then
        return false, retreatState
    end

    -- Yield without duplicate MoveIntent writes if ThreatGuard already pumped
    -- this retreat on the same tick.
    if retreatState.lastPumpedAt == now then
        SetFollowMode(record, "combat_retreat")
        return true, retreatState
    end

    combatTarget = record.runtime and record.runtime.target or nil
    retreatContinued, retreatReason =
        CombatTactics.Internal.ContinueLockedRetreat(
            record,
            zombie,
            combatTarget,
            retreatState,
            now
        )
    if retreatContinued then
        SetFollowMode(record, "combat_retreat")
        return true, retreatState
    end
    if (retreatReason == "retreat_complete"
            or retreatReason == "retreat_safe_radius"
            or retreatReason == "herd_thin_opportunity"
            or retreatReason == "horde_pull_clear")
        and retreatState.lowStaminaPhase ~= "recover"
        and not (CombatTactics.NeedsRecoveryRetreat
            and CombatTactics.NeedsRecoveryRetreat(record) == true)
    then
        -- Refresh combatTarget after ContinueLockedRetreat because
        -- herd_thin_opportunity updates record.runtime.target to the straggler.
        combatTarget = record.runtime and record.runtime.target or combatTarget
        if combatTarget
            and (combatTarget.kind == "zombie"
                or combatTarget.kind == "npc"
                or combatTarget.kind == "player")
            and BehaviorCombat and BehaviorCombat.TickEngage
            and tostring(record.attackType or Const.ATTACK_TYPE_AUTO)
                ~= tostring(Const.ATTACK_TYPE_NONE or "none")
        then
            BehaviorCombat.TickEngage(record, zombie, combatTarget)
            SetFollowMode(record, "combat")
            return true, retreatState
        end
    end
    return false, retreatState
end

return Companion
