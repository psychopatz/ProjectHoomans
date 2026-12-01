-- Unified Group Navigation: shared Tier 2 portal projection & roam goals.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

local GroupNav = PNC.GroupNavigationService
local Internal = GroupNav.Internal

local PORTAL_REFRESH_MS = 500
local ROAM_MIN_STEP_SQ = 16
local ROAM_TTL_MS = 20000
local ROAM_CACHE_PRUNE_THRESHOLD = 64
local sharedRoamGoals = {}
local sharedRoamCount = 0

local function pruneSharedRoamGoals(now)
    if sharedRoamCount <= ROAM_CACHE_PRUNE_THRESHOLD then return end
    local kept = 0
    for k, entry in pairs(sharedRoamGoals) do
        if not entry or (now - (tonumber(entry.at) or 0)) > ROAM_TTL_MS then
            sharedRoamGoals[k] = nil
        else
            kept = kept + 1
        end
    end
    sharedRoamCount = kept
end

Internal.Stats = Internal.Stats or {
    leaderPortalSolves = 0,
    followerPortalReuses = 0,
    rejoinsMerged = 0,
    stallsSplit = 0,
}

function GroupNav.ResolveSubgroupPortal(record, body, finalTarget, now)
    if not GroupNav.IsCollectiveAllowed(record, nil) then
        return nil, "collective_disabled"
    end
    local coord = Internal.GetCoordinator()
    local projector = PNC.LoadedPortalProjector
    if not coord or not projector or type(projector.Resolve) ~= "function" then
        return nil, "dependencies_missing"
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local group, member, snap = GroupNav.SyncMember(record, body, finalTarget, now)
    if not group or not member or not snap then
        return nil, "solo"
    end
    local sub = group.subgroups[member.subgroupId]
    if not sub or #sub.memberOrder < 1 then
        return nil, "solo"
    end

    local bx = body and body.getX and body:getX() or tonumber(record.x) or 0
    local by = body and body.getY and body:getY() or tonumber(record.y) or 0
    local bz = math.floor(tonumber(body and body.getZ and body:getZ() or record.z) or 0)
    local stale = snap.portalX == nil or snap.portalY == nil
        or (now - (sub.portal and tonumber(sub.portal.updatedAt) or 0)) >= PORTAL_REFRESH_MS
    if snap.portalX and snap.portalY then
        local ldx, ldy = snap.portalX - bx, snap.portalY - by
        if ((ldx * ldx) + (ldy * ldy)) <= 36 then stale = true end
    end

    if tostring(record.id) == snap.leaderId or stale then
        local portalTarget, portalReason = projector.Resolve(record, body, finalTarget, now)
        if not portalTarget then
            return nil, portalReason
        end
        coord.SetSubgroupPortal(
            group, member.subgroupId,
            portalTarget.x, portalTarget.y, portalTarget.z,
            portalTarget.x - bx, portalTarget.y - by,
            portalTarget.atLoadedEdge == true, now
        )
        Internal.Stats.leaderPortalSolves = Internal.Stats.leaderPortalSolves + 1
        return portalTarget, portalReason
    end

    Internal.Stats.followerPortalReuses = Internal.Stats.followerPortalReuses + 1
    local px, py, pz = snap.portalX, snap.portalY, snap.portalZ or bz
    if not snap.atLoadedEdge and (tonumber(member.slotIndex) or 0) > 0 then
        px, py, pz = GroupNav.ResolveInteriorSafeSlot(
            px, py, pz, snap.headingX, snap.headingY, member.slotIndex, nil
        )
    end
    return {
        x = px,
        y = py,
        z = pz,
        stopDistance = 2.0,
        mode = finalTarget.mode,
        steeringKind = "loaded_portal",
        atLoadedEdge = snap.atLoadedEdge == true,
        subgroupId = snap.subgroupId,
        sharedGroupPortal = true,
    }, snap.atLoadedEdge and "loaded_edge_portal" or "loaded_portal"
end

local function pickSharedRoamPoint(order, ox, oy, stepIndex)
    local bounds = type(order.roadBounds) == "table" and order.roadBounds
        or (type(order.shelterBounds) == "table" and order.shelterBounds or nil)
    local seed = ((math.max(0, stepIndex) * 1103515245 + 12345) % 65536)
    local u = (seed % 257) / 256
    local v = (math.floor(seed / 257) % 256) / 256
    if bounds and tonumber(bounds.minX) and tonumber(bounds.minY)
        and tonumber(bounds.maxX) and tonumber(bounds.maxY)
    then
        local minX = math.min(tonumber(bounds.minX), tonumber(bounds.maxX))
        local maxX = math.max(tonumber(bounds.minX), tonumber(bounds.maxX))
        local minY = math.min(tonumber(bounds.minY), tonumber(bounds.maxY))
        local maxY = math.max(tonumber(bounds.minY), tonumber(bounds.maxY))
        if stepIndex == 0 then
            return (minX + maxX) * 0.5, (minY + maxY) * 0.5
        end
        return minX + u * (maxX - minX), minY + v * (maxY - minY)
    end
    local r = tonumber(order.radius)
    if stepIndex > 0 and r and r > 0 then
        local ang = u * 6.2831853
        local dist = math.sqrt(v) * math.min(24, r)
        return ox + math.cos(ang) * dist, oy + math.sin(ang) * dist
    end
    return ox, oy
end

function GroupNav.ResolveSharedRoamGoal(record, order, state, now, forceAdvance)
    if type(order) ~= "table" then return nil end
    local aff = GroupNav.BuildAffiliationKey(record)
    local groupKey = tostring(order.ambientSourceID or aff)
    local entry = sharedRoamGoals[groupKey]
    local rev = tostring(order.ambientSourceID or "") .. ":" .. tostring(order.roamMode or "")
    local ox = tonumber(order.x) or tonumber(record.x) or 0
    local oy = tonumber(order.y) or tonumber(record.y) or 0
    local oz = tonumber(order.z) or tonumber(record.z) or 0
    local stepNow = entry and tonumber(entry.stepIndex) or 0
    local sameStep = state and tonumber(state.roamStepIndex) == stepNow
    local expired = entry ~= nil and ((tonumber(now) or 0) - (tonumber(entry.at) or 0)) > ROAM_TTL_MS
    if not entry or entry.rev ~= rev or expired or (forceAdvance == true and sameStep) then
        local nextStep = (entry and entry.rev == rev) and (stepNow + 1) or 0
        local gx, gy = pickSharedRoamPoint(order, ox, oy, nextStep)
        local nowMs = tonumber(now) or 0
        local isNew = entry == nil
        entry = {
            x = gx, y = gy, z = oz,
            rev = rev, at = nowMs, stepIndex = nextStep,
        }
        sharedRoamGoals[groupKey] = entry
        if isNew then
            sharedRoamCount = sharedRoamCount + 1
            pruneSharedRoamGoals(nowMs)
        end
    end
    if state then
        state.roamStepIndex = entry.stepIndex
        if (state.goalX == nil)
            or (((state.goalX - entry.x) ^ 2 + (state.goalY - entry.y) ^ 2) > ROAM_MIN_STEP_SQ)
            or forceAdvance == true
        then
            state.goalX, state.goalY, state.goalZ = entry.x, entry.y, entry.z
            state.phase = "moving"
        end
    end
    return entry.x, entry.y, entry.z
end

function GroupNav.ReportLocalStall(record, now)
    local coord = Internal.GetCoordinator()
    local key = record and record.runtime and record.runtime.groupNavKey or nil
    if not coord or not key or record.id == nil then return false end
    local group = coord.Get(key)
    if not group then return false end
    local split, count = coord.ReportMemberStall(group, record.id, now)
    if split then Internal.Stats.stallsSplit = Internal.Stats.stallsSplit + 1 end
    return split, count
end

function GroupNav.GetStats()
    return {
        leaderPortalSolves = Internal.Stats.leaderPortalSolves,
        followerPortalReuses = Internal.Stats.followerPortalReuses,
        rejoinsMerged = Internal.Stats.rejoinsMerged,
        stallsSplit = Internal.Stats.stallsSplit,
    }
end

function Internal.ResetPortalState()
    sharedRoamGoals = {}
    sharedRoamCount = 0
    Internal.Stats.leaderPortalSolves = 0
    Internal.Stats.followerPortalReuses = 0
    Internal.Stats.rejoinsMerged = 0
    Internal.Stats.stallsSplit = 0
end
