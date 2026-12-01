-- Unified Group Navigation: affiliation clustering and coordinator sync.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

local GroupNav = PNC.GroupNavigationService
local Internal = GroupNav.Internal

local RECLUSTER_INTERVAL_MS = 250
local GOAL_BUCKET_SIZE = 24
local CACHE_PRUNE_THRESHOLD = 64
local lastReclusterAt = {}
local lastReclusterCount = 0

local function pruneReclusterCache(coord)
    if lastReclusterCount <= CACHE_PRUNE_THRESHOLD or not coord or not coord.Get then
        return
    end
    local kept = 0
    for k in pairs(lastReclusterAt) do
        if coord.Get(k) == nil then
            lastReclusterAt[k] = nil
        else
            kept = kept + 1
        end
    end
    lastReclusterCount = kept
end

local function resolveOwnerUUID(record)
    local order = record and record.orderSpec or nil
    local gen = record and record.generation or nil
    return record.ownerCharacterUUID
        or (order and order.ownerCharacterUUID)
        or (gen and tostring(gen.source or "") == "starting_companion_trait"
            and gen.playerCharacterUUID)
        or nil
end

function GroupNav.BuildAffiliationKey(record)
    if not record then return "solo:unknown" end
    local fac = record.factionID or record.factionId
    if fac ~= nil and tostring(fac) ~= "" then
        return "fac:" .. tostring(fac)
    end
    local uuid = resolveOwnerUUID(record)
    if uuid ~= nil and tostring(uuid) ~= "" then
        return "owner:" .. tostring(uuid)
    end
    local base = record.baseId or record.homeBaseId
    if base ~= nil and tostring(base) ~= "" then
        return "base:" .. tostring(base)
    end
    local convoyId = record.travel and record.travel.convoyId or nil
    if convoyId ~= nil and tostring(convoyId) ~= "" then
        return "convoy:" .. tostring(convoyId)
    end
    if record.abstractGroupId ~= nil and tostring(record.abstractGroupId) ~= "" then
        return "grp:" .. tostring(record.abstractGroupId)
    end
    return "solo:" .. tostring(record.id or "0")
end

function GroupNav.BuildClusterKey(record, finalTarget)
    local aff = GroupNav.BuildAffiliationKey(record)
    if string.sub(aff, 1, 5) == "solo:" then return nil end
    local tx = tonumber(finalTarget and finalTarget.x) or tonumber(record.x) or 0
    local ty = tonumber(finalTarget and finalTarget.y) or tonumber(record.y) or 0
    local tz = math.floor(tonumber(finalTarget and finalTarget.z) or tonumber(record.z) or 0)
    local gx = math.floor(tx / GOAL_BUCKET_SIZE)
    local gy = math.floor(ty / GOAL_BUCKET_SIZE)
    local speed = tostring(finalTarget and finalTarget.mode
        or (record.travel and record.travel.speedProfile) or "walk")
    return aff .. "|" .. tostring(gx) .. ":" .. tostring(gy)
        .. "|" .. speed .. "|z" .. tostring(tz)
end

local function resolvePlanner()
    return PsychopatzCore
        and PsychopatzCore.SurvivorWorld
        and PsychopatzCore.SurvivorWorld.RoutePlanner
        or nil
end

local function findRejoinReference(coord, group, selfId, subgroupId)
    local snap = coord.GetPlanSnapshot(group, subgroupId)
    local leader = snap and snap.leaderId and group.members[snap.leaderId] or nil
    if leader and leader.id ~= selfId then
        return leader.x, leader.y
    end
    local fallbackX, fallbackY = nil, nil
    for _, other in pairs(group.members or {}) do
        if other and other.id ~= selfId
            and (other.state == "active" or other.state == "local_egress")
        then
            if other.subgroupId == subgroupId then
                return other.x, other.y
            end
            if fallbackX == nil then
                fallbackX, fallbackY = other.x, other.y
            end
        end
    end
    return fallbackX, fallbackY
end

function GroupNav.SyncMember(record, body, finalTarget, now)
    local coord = Internal.GetCoordinator()
    if not coord or not record or record.id == nil then return nil, nil, nil end
    local key = GroupNav.BuildClusterKey(record, finalTarget)
    if not key then return nil, nil, nil end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0

    local existingGroup = coord.Get(key)
    local route = existingGroup and existingGroup.route or (record.travel and record.travel.route) or nil
    local bx = body and body.getX and body:getX() or tonumber(record.x) or 0
    local by = body and body.getY and body:getY() or tonumber(record.y) or 0
    local bz = body and body.getZ and body:getZ() or tonumber(record.z) or 0

    if not route and finalTarget then
        local planner = resolvePlanner()
        if planner and type(planner.PlanOrMergeRoute) == "function" then
            route = planner.PlanOrMergeRoute(
                { x = bx, y = by, z = bz },
                { x = finalTarget.x, y = finalTarget.y, z = finalTarget.z or bz },
                { allowCacheMerge = true }
            )
        end
    end

    record.runtime = record.runtime or {}
    local prevKey = record.runtime.groupNavKey
    if prevKey and prevKey ~= key then
        local oldGroup = coord.Get(prevKey)
        if oldGroup then
            coord.RemoveMember(oldGroup, record.id)
            if #oldGroup.memberOrder == 0 and lastReclusterAt[prevKey] ~= nil then
                lastReclusterAt[prevKey] = nil
                lastReclusterCount = math.max(0, lastReclusterCount - 1)
            end
        end
    end
    record.runtime.groupNavKey = key

    local group = coord.GetOrCreate(key, route, {})
    local member = coord.RegisterMember(group, record.id, bx, by, bz, "active", now)
    coord.UpdateMemberPosition(group, record.id, bx, by, bz)

    if record.runtime.groupRejoinPending == true then
        record.runtime.groupRejoinPending = nil
        local lx, ly = findRejoinReference(coord, group, tostring(record.id), member.subgroupId)
        if lx ~= nil and ly ~= nil then
            local dx, dy = lx - bx, ly - by
            if ((dx * dx) + (dy * dy)) > (coord.SPLIT_THRESHOLD * coord.SPLIT_THRESHOLD) then
                local planner = resolvePlanner()
                if planner and type(planner.PlanOrMergeRoute) == "function" and finalTarget then
                    local mergedRoute = planner.PlanOrMergeRoute(
                        { x = bx, y = by, z = bz },
                        { x = finalTarget.x, y = finalTarget.y, z = finalTarget.z or bz },
                        { existingRoute = group.route, allowCacheMerge = true }
                    )
                    if mergedRoute then
                        record.runtime.groupRejoinRoute = mergedRoute
                    end
                    Internal.Stats.rejoinsMerged = Internal.Stats.rejoinsMerged + 1
                end
            end
        end
    elseif record.runtime.groupRejoinRoute ~= nil and member.subgroupId == "main" then
        local mergeR = tonumber(coord.MERGE_THRESHOLD) or 16
        local lx, ly = findRejoinReference(coord, group, tostring(record.id), member.subgroupId)
        if lx == nil or ((lx - bx) * (lx - bx) + (ly - by) * (ly - by)) <= (mergeR * mergeR) then
            record.runtime.groupRejoinRoute = nil
        end
    end

    if (now - (tonumber(lastReclusterAt[key]) or 0)) >= RECLUSTER_INTERVAL_MS then
        if lastReclusterAt[key] == nil then
            lastReclusterCount = lastReclusterCount + 1
        end
        lastReclusterAt[key] = now
        coord.Recluster(group, now)
        pruneReclusterCache(coord)
    end
    return group, member, coord.GetPlanSnapshot(group, member.subgroupId)
end

function GroupNav.Reset()
    lastReclusterAt = {}
    lastReclusterCount = 0
    Internal.ResetPortalState()
    Internal.ResetFormationTokens()
    local coord = Internal.GetCoordinator()
    if coord and coord.Reset then coord.Reset() end
end
