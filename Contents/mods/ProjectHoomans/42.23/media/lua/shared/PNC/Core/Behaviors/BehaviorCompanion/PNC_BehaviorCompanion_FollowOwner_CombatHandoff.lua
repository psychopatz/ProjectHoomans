-- Combat and threat ownership handoff for live FollowOwner ticks.
-- Keep retreat, urgent threat response, and owner-leash threat scanning in
-- one boundary so formation movement cannot replace an active combat lease.
PNC = PNC or {}
PNC.BehaviorCompanion = PNC.BehaviorCompanion or {}
PNC.BehaviorCompanion.Internal = PNC.BehaviorCompanion.Internal or {}

local Companion = PNC.BehaviorCompanion
local Internal = Companion.Internal
local H = Internal.FollowOwnerCombatHandoff
if type(H) ~= "table" then return Companion end

local Const = H.Const
local RetreatHandoff = H.RetreatHandoff
local HordeHandoff = H.HordeHandoff
local LeashHandoff = H.LeashHandoff

function H.TryHandle(
    record,
    zombie,
    owner,
    ownerDist,
    followState,
    hazard,
    now,
    ownerEngaged,
    ownerVehicle
)
    local hordeCount = tonumber(hazard and hazard.count) or 0
    local prioritizeOwner
    local retreatState
    local retreatHandled
    local hordeHandled
    local leashHandled

    if tostring(record and record.attackType or Const.ATTACK_TYPE_AUTO or "auto")
        == tostring(Const.ATTACK_TYPE_NONE or "none")
    then
        if PNC.CombatTactics and PNC.CombatTactics.ClearRetreatState then
            PNC.CombatTactics.ClearRetreatState(record)
        end
        if PNC.BehaviorCommon and PNC.BehaviorCommon.ClearCombatTarget then
            PNC.BehaviorCommon.ClearCombatTarget(
                record,
                "attack_disabled",
                zombie
            )
        end
        -- If the player is far away (>= leash), never stop to shove zombies —
        -- run straight to the player.
        local leash = tonumber(Const.FOLLOW_COMBAT_LEASH_DISTANCE) or 5.5
        if (tonumber(ownerDist) or 0) >= leash then
            return false
        end
        if Internal.TryPushNearbyThreat
            and Internal.TryPushNearbyThreat(record, zombie, now)
        then
            Internal.SetFollowMode(record, "combat_self_defense")
            return true
        end
        -- In Don't Attack mode, if the owner is stationary and zombies are
        -- closing right onto the companion, run away from the threat instead
        -- of standing still in HoldAndFaceOwner.
        if (not followState or followState.ownerMoving ~= true)
            and (tonumber(ownerDist) or 0) < 3.5
            and PNC.Perception and PNC.Perception.FindImmediateZombieThreat
            and PNC.CombatTactics and PNC.CombatTactics.AvoidThreat
        then
            local nearThreat = PNC.Perception.FindImmediateZombieThreat(record)
            if nearThreat and (tonumber(nearThreat.distSq) or math.huge) <= (3.2 * 3.2) then
                local avoided = PNC.CombatTactics.AvoidThreat(record, zombie, nearThreat, {
                    forceAvoid = true,
                    mode = "run",
                    distance = 4.0,
                    radius = 8,
                    reason = "pacifist_evade_threat",
                })
                if avoided then
                    Internal.SetFollowMode(record, "combat_retreat")
                    return true
                end
            end
        end
        return false
    end

    -- Combat retreat owns movement once it has started. The provider keeps
    -- the retreat lease ahead of formation and horde-steering movement
    -- (while yielding recovery holds whenever the owner moves away).
    if RetreatHandoff and RetreatHandoff.TryHandle then
        retreatHandled, retreatState = RetreatHandoff.TryHandle(
            record,
            zombie,
            now
        )
        if retreatHandled then
            return true
        end
    end
    local curTarget = record.runtime and record.runtime.target or nil
    local activeHerdTactic = (retreatState ~= nil
        and (retreatState.herdPhase == "pull" or retreatState.herdPhase == "thin"))
        or (curTarget ~= nil
            and (curTarget.pivotReason == "tag_team_stomp"
                or curTarget.pivotReason == "herd_thin_straggler"))
    local baseLeash = tonumber(Const.FOLLOW_COMBAT_LEASH_DISTANCE) or 5.5
    local effectiveLeash = activeHerdTactic and math.max(9.5, baseLeash) or baseLeash
    prioritizeOwner = ownerDist >= effectiveLeash
        or (
            not activeHerdTactic
            and followState.ownerMoving == true
            and hordeCount
                >= (tonumber(Const.FOLLOW_HORDE_AVOID_COUNT) or 3)
        )
    -- Damage memory and the zombie-aggro bridge are cheap urgent signals.
    -- They bypass the owner leash so a separated follower never ignores an
    -- attacker just because it was already trying to catch up.
    local liveZombieAttacker = record.runtime.zombieAttacker
    if type(liveZombieAttacker) == "table" then
        local obsAt = tonumber(liveZombieAttacker.observedAt) or 0
        local ttlMs = tonumber(Const.ZOMBIE_ATTACKER_OBSERVATION_MS) or 1500
        if obsAt <= 0 or now < obsAt or (now - obsAt) > ttlMs then
            record.runtime.zombieAttacker = nil
            liveZombieAttacker = nil
        end
    end
    if record.runtime.recentThreat
        or liveZombieAttacker
        or record.runtime.target
            and record.runtime.target.immediateSelfDefense == true
    then
        if Internal.TryRespondToImmediateThreat(record, zombie) then
            Internal.SetFollowMode(record, "combat_self_defense")
            return true
        end
    end
    if prioritizeOwner then
        if PNC.BehaviorCommon and PNC.BehaviorCommon.ClearCombatTarget then
            PNC.BehaviorCommon.ClearCombatTarget(
                record,
                "prioritize_owner_follow",
                zombie
            )
        end
        return false
    end
    if HordeHandoff and HordeHandoff.TryHandle then
        hordeHandled = HordeHandoff.TryHandle(
            record,
            zombie,
            followState,
            hazard,
            retreatState,
            now
        )
        if hordeHandled then
            return true
        end
    end
    if LeashHandoff and LeashHandoff.TryHandle then
        leashHandled = LeashHandoff.TryHandle(
            record,
            zombie,
            owner,
            ownerDist,
            followState,
            now,
            ownerEngaged,
            ownerVehicle,
            prioritizeOwner
        )
        if leashHandled then
            return true
        end
    end
    return false
end

return Companion
