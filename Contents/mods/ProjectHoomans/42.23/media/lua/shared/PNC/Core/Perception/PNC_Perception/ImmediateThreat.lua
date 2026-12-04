PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Internal = Perception.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local BUDGETED_LOS_OPTS = { budgeted = true }

local function resolveObservedAttacker(record, now, limit)
    local observed
    local observedZombie
    local observedDistSq
    local observedVisible
    local observedVisibilityKind
    local observedTarget
    observed = record.runtime and record.runtime.zombieAttacker or nil
    if not observed then
        return nil
    end
    local obsAt = tonumber(observed.observedAt) or 0
    if now - obsAt > (tonumber(Const.ZOMBIE_ATTACKER_OBSERVATION_MS) or 1500) then
        if record.runtime then record.runtime.zombieAttacker = nil end
        return nil
    end
    observedZombie = Perception.FindZombieByID
        and Perception.FindZombieByID(observed.zombieId)
        or nil
    if not observedZombie
        or observedZombie:isDead()
        or math.abs(observedZombie:getZ() - record.z) >= 1
        or not Perception.IsActualZombieBody(observedZombie)
    then
        return nil
    end
    observedDistSq = Core.DistanceSq(
        record.x,
        record.y,
        observedZombie:getX(),
        observedZombie:getY()
    )
    if observedDistSq > limit * limit then return nil end
    observedVisible, observedVisibilityKind =
        Perception.CanSeeWorldObject(record, observedZombie)
    if not observedVisible then return nil end
    observedTarget = Internal.BuildZombieTarget(
        record,
        observedZombie,
        observedDistSq,
        observedVisibilityKind or "aggro_observed",
        observed.zombieId
    )
    if observedTarget then observedTarget.threatening = true end
    return observedTarget
end

local function findThreatInFrame(record, limit)
    local frame
    local entries
    local entry
    local zombie
    local observerBody
    local candidate
    local best
    local visible
    local visibilityKind
    local limitSq
    local maxProbes
    local probes = 0
    if not Perception.GetZombieFrame then return nil end
    observerBody = (PNC.Registry or Registry)
        and (PNC.Registry or Registry).GetLiveZombie
        and (PNC.Registry or Registry).GetLiveZombie(record.id)
        or nil
    if not observerBody then return nil end
    frame = Perception.GetZombieFrame(record, limit)
    entries = frame and frame.entries or nil
    if not entries or #entries == 0 then return nil end
    limitSq = limit * limit
    maxProbes = math.max(1, math.floor(
        tonumber(Const and Const.PERCEPTION_LOS_MAX_CANDIDATES) or 6
    ))
    -- Frame entries are sorted ascending by distSq. Check native engine target
    -- equality BEFORE calling LosUtil.lineClear so zombies driven by PNC
    -- coordinate pursuit (target == nil, handled in O(1) by resolveObservedAttacker)
    -- cost zero raycasts and zero table allocations.
    for i = 1, #entries do
        entry = entries[i]
        if entry then
            local dSq = tonumber(entry.distSq) or math.huge
            if dSq > limitSq then
                break
            end
            zombie = entry.zombie
            if zombie and zombie.getTarget
                and zombie:getTarget() == observerBody
            then
                if probes >= maxProbes then
                    break
                end
                probes = probes + 1
                visible, visibilityKind = Perception.CanSeeWorldObject(
                    record,
                    zombie,
                    BUDGETED_LOS_OPTS
                )
                if visibilityKind == "los_budget_deferred" then
                    break
                end
                if visible then
                    candidate = Internal.BuildZombieTarget(
                        record,
                        zombie,
                        dSq,
                        visibilityKind or "immediate_threat"
                    )
                    if candidate and candidate.threatening == true then
                        best = candidate
                        break
                    end
                end
            end
        end
    end
    return best
end

-- Zombie defense is universal for managed NPCs. This query still only
-- returns a visible actual zombie whose engine target is this NPC (or one
-- remembered from damage); proximity alone is not attack authorization.
function Perception.FindImmediateZombieThreat(record, radius)
    local now
    local recent
    local observedTarget
    local limit = tonumber(radius)
        or tonumber(Const.TARGET_IMMEDIATE_THREAT_RADIUS)
        or 4
    if not record then return nil end
    now = Core.Now and Core.Now() or 0
    recent = Perception.ResolveRecentAttacker(record, now)
    if recent and recent.kind == "zombie" then return recent end

    -- Multiplayer coordinate pursuit has no engine target. ZombieAggro keeps
    -- this observation fresh; the helper still enforces body, range, floor,
    -- and line-of-sight checks before returning it.
    observedTarget = resolveObservedAttacker(record, now, limit)
    if observedTarget then return observedTarget end
    return findThreatInFrame(record, limit)
end
