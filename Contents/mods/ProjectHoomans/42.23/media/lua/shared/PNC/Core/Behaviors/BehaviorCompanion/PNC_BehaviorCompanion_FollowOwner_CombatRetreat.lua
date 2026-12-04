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
            or retreatReason == "retreat_safe_radius")
        and retreatState.lowStaminaPhase ~= "recover"
        and not (CombatTactics.NeedsRecoveryRetreat
            and CombatTactics.NeedsRecoveryRetreat(record) == true)
    then
        if combatTarget and combatTarget.kind == "zombie"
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
