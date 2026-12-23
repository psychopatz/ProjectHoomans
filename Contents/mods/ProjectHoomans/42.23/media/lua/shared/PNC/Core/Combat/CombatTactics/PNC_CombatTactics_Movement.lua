-- Combat movement requests and retreat destination selection.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Const = PNC.Const
local PathService = PNC.PathService
local TraversalQuery = PNC.TraversalQuery
local COMBAT_NAVIGATION = {
    navigationPolicy = "combat",
    navigationProvider = "engine_path",
}
-- Module-level constant ray angles & BFS scratch (zero per-call allocations).
local RETREAT_ANGLES = { 0, 0.55, -0.55, 1.05, -1.05, 1.57, -1.57, 2.1, -2.1, 2.6, -2.6, math.pi }
local CARDINAL_DX = { 1, -1, 0, 0 }
local CARDINAL_DY = { 0, 0, 1, -1 }
local BFS_DX = { 1, -1, 0, 0, 1, 1, -1, -1 }
local BFS_DY = { 0, 0, 1, -1, 1, -1, 1, -1 }
local BFS_QUEUE_X = {}
local BFS_QUEUE_Y = {}
local BFS_VISITED = {}
local RETREAT_SAFE_CLEARANCE_SQ = 9.0 -- 3.0 tiles clear of all threats triggers fast-path exit

local function countOpenExits(cx, cy, z)
    if not TraversalQuery or not TraversalQuery.CanStep then
        return 4
    end
    local open = 0
    for k = 1, 4 do
        local nx = cx + CARDINAL_DX[k]
        local ny = cy + CARDINAL_DY[k]
        if TraversalQuery.CanStep(cx, cy, z, nx, ny, z) then
            open = open + 1
        end
    end
    return open
end

local function findSquadPullHeading(record)
    local spatial = PNC.SpatialIndex
    if not record or not spatial or type(spatial.QueryNPCs) ~= "function" then
        return nil, nil
    end
    local nearby = spatial.QueryNPCs(record.x, record.y, 12.0)
    if type(nearby) ~= "table" then return nil, nil end
    local rz = tonumber(record.z) or 0
    local sumX, sumY, count = 0, 0, 0
    for i = 1, #nearby do
        local ally = nearby[i]
        if ally and ally ~= record and ally.alive ~= false
            and Internal.IsProtectedNPC
            and Internal.IsProtectedNPC(record, ally, nil)
            and math.abs((tonumber(ally.z) or rz) - rz) < 1
        then
            local ar = ally.runtime and ally.runtime.combatRetreat or nil
            if ar and ar.herdPhase == "pull"
                and ar.pullHeadingX ~= nil and ar.pullHeadingY ~= nil
            then
                sumX = sumX + tonumber(ar.pullHeadingX)
                sumY = sumY + tonumber(ar.pullHeadingY)
                count = count + 1
            end
        end
    end
    if count <= 0 then return nil, nil end
    local len = math.sqrt((sumX * sumX) + (sumY * sumY))
    if len <= 0.001 then return nil, nil end
    return sumX / len, sumY / len
end

-- Score a candidate retreat point against cached nearby threat points in O(K)
-- with zero spatial queries and zero allocations. Includes anti-corner open-exit
-- freedom, heading inertia (prevents back-and-forth flipping), coordinated
-- squad-pull cohesion, and an optional gentle pull toward the owner anchor.
local function scoreRetreatClearance(
    report, cx, cy, z, rx, ry, angleAbs, ownerX, ownerY,
    prefHeadX, prefHeadY, squadHeadX, squadHeadY
)
    local minDistSq = RETREAT_SAFE_CLEARANCE_SQ
    if type(report) == "table" then
        local count = tonumber(report.threatPointCount) or 0
        if count > 0 then
            local xs = report.threatPointsX
            local ys = report.threatPointsY
            minDistSq = math.huge
            for j = 1, count do
                local px = xs[j]
                local py = ys[j]
                if px ~= nil and py ~= nil then
                    local tdx = cx - px
                    local tdy = cy - py
                    local dSq = (tdx * tdx) + (tdy * tdy)
                    if dSq < minDistSq then
                        minDistSq = dSq
                    end
                end
            end
            if minDistSq == math.huge then
                minDistSq = RETREAT_SAFE_CLEARANCE_SQ
            end
        end
    end
    local openExits = countOpenExits(cx, cy, z)
    -- Strongly penalize dead-ends / fence corners (0-1 open exits) and reward
    -- open ground (3-4 open exits) so NPCs never back into fence traps.
    local cornerTerm = (openExits - 2) * 1.35
    local anchorTerm = 0
    if ownerX ~= nil and ownerY ~= nil then
        local odx = cx - ownerX
        local ody = cy - ownerY
        local oDist = math.sqrt((odx * odx) + (ody * ody))
        anchorTerm = -math.min(oDist, 10.0) * 0.12
    end
    local inertiaTerm = 0
    local squadTerm = 0
    if (prefHeadX ~= nil and prefHeadY ~= nil) or (squadHeadX ~= nil and squadHeadY ~= nil) then
        local rdx = cx - (tonumber(rx) or cx)
        local rdy = cy - (tonumber(ry) or cy)
        local rLen = math.sqrt((rdx * rdx) + (rdy * rdy))
        if rLen > 0.001 then
            local ux = rdx / rLen
            local uy = rdy / rLen
            if prefHeadX ~= nil and prefHeadY ~= nil then
                local dot = (ux * prefHeadX) + (uy * prefHeadY)
                if dot >= 0.70 then
                    inertiaTerm = 3.0 * dot
                elseif dot < -0.20 then
                    inertiaTerm = -2.5
                end
            end
            if squadHeadX ~= nil and squadHeadY ~= nil then
                local sDot = (ux * squadHeadX) + (uy * squadHeadY)
                if sDot >= 0.50 then
                    squadTerm = 2.0 * sDot
                end
            end
        end
    end
    return math.min(minDistSq, 25.0) + cornerTerm + anchorTerm + inertiaTerm + squadTerm - (angleAbs * 0.45)
end

-- Bounded connected CanStep BFS fallback: finds the best reachable tile within
-- 2-3 connected steps when straight rays are blocked by a fence corner or
-- doorway, guaranteeing retreat never selects a point across a chain-link fence.
local function findConnectedEscapeTile(
    rx, ry, rz, baseX, baseY, report, ownerX, ownerY, ownerMaxDistance,
    prefHeadX, prefHeadY, squadHeadX, squadHeadY
)
    if not TraversalQuery or not TraversalQuery.CanStep or not TraversalQuery.CanOccupy then
        return nil
    end
    local startX = math.floor(rx) + 0.5
    local startY = math.floor(ry) + 0.5
    local head = 1
    local tail = 1
    local visitedCount = 0
    local maxNodes = 16
    BFS_QUEUE_X[1] = startX
    BFS_QUEUE_Y[1] = startY
    local startKey = math.floor(startX) * 65536 + math.floor(startY)
    BFS_VISITED[startKey] = true
    visitedCount = 1

    local bestX, bestY, bestScore = nil, nil, -math.huge
    while head <= tail and visitedCount <= maxNodes do
        local cx = BFS_QUEUE_X[head]
        local cy = BFS_QUEUE_Y[head]
        head = head + 1
        for k = 1, 8 do
            local nx = cx + BFS_DX[k]
            local ny = cy + BFS_DY[k]
            local key = math.floor(nx) * 65536 + math.floor(ny)
            if not BFS_VISITED[key] then
                if TraversalQuery.CanOccupy(nx, ny, rz)
                    and TraversalQuery.CanStep(cx, cy, rz, nx, ny, rz)
                then
                    BFS_VISITED[key] = true
                    visitedCount = visitedCount + 1
                    if visitedCount <= maxNodes then
                        tail = tail + 1
                        BFS_QUEUE_X[tail] = nx
                        BFS_QUEUE_Y[tail] = ny
                    end
                    local candX, candY = nx, ny
                    if ownerX ~= nil and ownerY ~= nil and ownerMaxDistance ~= nil then
                        local odx = candX - ownerX
                        local ody = candY - ownerY
                        if (odx * odx) + (ody * ody) > (ownerMaxDistance * ownerMaxDistance) then
                            candX = nil
                        end
                    end
                    if candX ~= nil then
                        local vdx = candX - rx
                        local vdy = candY - ry
                        local vLen = math.sqrt((vdx * vdx) + (vdy * vdy))
                        if vLen >= 0.7 then
                            local dot = ((vdx / vLen) * baseX) + ((vdy / vLen) * baseY)
                            local angleAbs = math.acos(math.max(-1, math.min(1, dot)))
                            local score = scoreRetreatClearance(
                                report, candX, candY, rz, rx, ry, angleAbs, ownerX, ownerY,
                                prefHeadX, prefHeadY, squadHeadX, squadHeadY
                            )
                            if score > bestScore then
                                bestScore = score
                                bestX = candX
                                bestY = candY
                            end
                        end
                    end
                else
                    BFS_VISITED[key] = true
                end
            end
        end
    end
    for k in pairs(BFS_VISITED) do
        BFS_VISITED[k] = nil
    end
    if bestX ~= nil then
        return bestX, bestY
    end
    return nil
end

local function GetFollowOwnerAnchor(record, isHordePull)
    local orderSpec = record and record.orderSpec
    local Common = PNC.BehaviorCommon
    local owner
    local ownerX
    local ownerY
    local ownerZ
    if type(orderSpec) ~= "table"
        or orderSpec.kind ~= (Const.ORDER_FOLLOW or "follow")
        or not Common
        or not Common.GetOwner
    then
        return nil
    end
    owner = Common.GetOwner(record)
    if not owner or not owner.getX or not owner.getY then
        return nil
    end
    ownerX = tonumber(owner:getX())
    ownerY = tonumber(owner:getY())
    ownerZ = owner.getZ and tonumber(owner:getZ()) or nil
    if not ownerX or not ownerY then
        return nil
    end
    if ownerZ and record.z ~= nil and math.abs(ownerZ - record.z) > 0.5 then
        return nil
    end
    local baseLeash = tonumber(Const.FOLLOW_RETREAT_MAX_DISTANCE)
        or tonumber(Const.FOLLOW_COMBAT_LEASH_DISTANCE) or 5.5
    if isHordePull then
        baseLeash = math.max(9.0, baseLeash)
    end
    return ownerX, ownerY, ownerZ, baseLeash
end

local function ClampToFollowOwner(x, y, ownerX, ownerY, maxDistance)
    local dx = x - ownerX
    local dy = y - ownerY
    local distance = math.sqrt((dx * dx) + (dy * dy))
    if distance <= maxDistance or distance <= 0.001 then
        return x, y
    end
    return ownerX + (dx / distance) * maxDistance,
        ownerY + (dy / distance) * maxDistance
end

function Internal.RequestMove(
    record,
    zombie,
    x,
    y,
    z,
    mode,
    stopDistance,
    reason,
    options
)
    local MoveIntent = PNC.BehaviorMoveIntent
    -- Respect crippled-leg / pelvic mobility impairment so limping NPCs do not
    -- stall trying to sprint away from a swarm.
    if mode == "run"
        and PNC.NPCWounds
        and type(PNC.NPCWounds.GetMobilityState) == "function"
        and PNC.NPCWounds.GetMobilityState(record) ~= nil
    then
        mode = "walk"
    end
    if MoveIntent and MoveIntent.RequestMove
        and record and record.presenceState == Const.PRESENCE_LIVE
    then
        return MoveIntent.RequestMove(
            record, x, y, z, mode, stopDistance, reason,
            COMBAT_NAVIGATION, nil, options
        )
    end
    if PathService and PathService.MoveToward then
        return PathService.MoveToward(
            record, zombie, x, y, z, mode, stopDistance, reason,
            COMBAT_NAVIGATION, nil, options
        )
    end
    return false
end

function Internal.RequestHold(record, zombie, reason)
    local MoveIntent = PNC.BehaviorMoveIntent
    if MoveIntent and MoveIntent.Hold
        and record and record.presenceState == Const.PRESENCE_LIVE
    then
        return MoveIntent.Hold(record, reason)
    end
    if PathService and PathService.Reset then
        if PathService.Commands and PathService.Commands.Reset then
            PathService.Commands.Reset(record, zombie, reason)
        else
            PathService.Reset(zombie, record, reason)
        end
        return true
    end
    return false
end

function Internal.BuildRetreatFromSource(record, target, distance, sourceX, sourceY, sourceZ, state)
    local dx
    local dy
    local len
    local baseX
    local baseY
    local angles
    local angle
    local cosAngle
    local sinAngle
    local candidateX
    local candidateY
    local retreatZ
    local i
    local ownerX
    local ownerY
    local ownerZ
    local ownerMaxDistance
    local stepX
    local stepY
    if not record then return nil end
    local isHordePull = state ~= nil and state.herdPhase == "pull"
    ownerX, ownerY, ownerZ, ownerMaxDistance = GetFollowOwnerAnchor(record, isHordePull)
    local prefHeadX = state and state.pullHeadingX or nil
    local prefHeadY = state and state.pullHeadingY or nil
    local squadHeadX, squadHeadY = nil, nil
    if isHordePull then
        squadHeadX, squadHeadY = findSquadPullHeading(record)
    end
    if sourceX ~= nil and sourceY ~= nil then
        dx = record.x - tonumber(sourceX)
        dy = record.y - tonumber(sourceY)
    elseif state and state.vectorX ~= nil and state.vectorY ~= nil then
        dx = tonumber(state.vectorX)
        dy = tonumber(state.vectorY)
    elseif target then
        dx = record.x - target.x
        dy = record.y - target.y
    else
        dx = 1
        dy = 0
    end
    len = math.sqrt((dx * dx) + (dy * dy))
    if len <= 0.001 then
        dx = 1
        dy = 0
        len = 1
    end
    baseX = dx / len
    baseY = dy / len
    retreatZ = tonumber(sourceZ) or target and target.z or record.z
    local report = record.runtime and record.runtime.combatThreatAssessment or nil
    local hasThreatPoints = type(report) == "table"
        and (tonumber(report.threatPointCount) or 0) > 0
    if TraversalQuery and TraversalQuery.CanStep and TraversalQuery.CanOccupy then
        local foundOpen = false
        local resolvedDistance = distance
        local bestScore = -math.huge
        local bestDx = baseX
        local bestDy = baseY
        local bestDist = distance
        local halfDist = math.max(1.2, distance * 0.5)
        local shortDist = 1.4
        for dIdx = 1, 3 do
            local tryDist = dIdx == 1 and distance or (dIdx == 2 and halfDist or shortDist)
            for i = 1, #RETREAT_ANGLES do
                angle = RETREAT_ANGLES[i]
                cosAngle = math.cos(angle)
                sinAngle = math.sin(angle)
                dx = (baseX * cosAngle) - (baseY * sinAngle)
                dy = (baseX * sinAngle) + (baseY * cosAngle)
                candidateX = record.x + (dx * tryDist)
                candidateY = record.y + (dy * tryDist)
                if ownerX then
                    candidateX, candidateY = ClampToFollowOwner(
                        candidateX, candidateY, ownerX, ownerY, ownerMaxDistance
                    )
                end
                local rayDx = candidateX - record.x
                local rayDy = candidateY - record.y
                local rayLen = math.sqrt((rayDx * rayDx) + (rayDy * rayDy))
                local rayClear = rayLen >= 0.4
                    and TraversalQuery.CanOccupy(candidateX, candidateY, retreatZ)
                if rayClear then
                    -- Walk tile-by-tile along the candidate ray so retreat
                    -- never selects a point across a hedge, fence, or wall.
                    local segments = math.max(1, math.ceil(rayLen))
                    local prevX = record.x
                    local prevY = record.y
                    for seg = 1, segments do
                        local frac = seg / segments
                        local nextX = record.x + (rayDx * frac)
                        local nextY = record.y + (rayDy * frac)
                        if not TraversalQuery.CanStep(
                            prevX, prevY, record.z,
                            nextX, nextY, retreatZ
                        ) then
                            rayClear = false
                            break
                        end
                        prevX = nextX
                        prevY = nextY
                    end
                end
                if rayClear then
                    local score = scoreRetreatClearance(
                        report, candidateX, candidateY, retreatZ, record.x, record.y,
                        math.abs(angle), ownerX, ownerY,
                        prefHeadX, prefHeadY, squadHeadX, squadHeadY
                    )
                    if score > bestScore then
                        bestScore = score
                        bestDx = dx
                        bestDy = dy
                        bestDist = tryDist
                        foundOpen = true
                    end
                    -- Fast-path: if straight-back ray is already >= 3 tiles
                    -- clear of all threats with open exits (and no active
                    -- pull-heading preference to balance), skip remaining rays.
                    if i == 1 and hasThreatPoints and not isHordePull
                        and score >= (RETREAT_SAFE_CLEARANCE_SQ + 1.2)
                    then
                        break
                    end
                end
            end
            if foundOpen then break end
        end
        if not foundOpen then
            -- Connected CanStep BFS fallback: route laterally out of fence
            -- corners or cluttered aisles without ever choosing a tile across
            -- a chain-link fence or solid wall.
            local bfsX, bfsY = findConnectedEscapeTile(
                record.x, record.y, retreatZ, baseX, baseY, report,
                ownerX, ownerY, ownerMaxDistance,
                prefHeadX, prefHeadY, squadHeadX, squadHeadY
            )
            if bfsX ~= nil and bfsY ~= nil then
                if state then
                    local bdx = bfsX - record.x
                    local bdy = bfsY - record.y
                    local bLen = math.sqrt((bdx * bdx) + (bdy * bdy))
                    if bLen > 0.001 then
                        state.vectorX = bdx / bLen
                        state.vectorY = bdy / bLen
                        if isHordePull then
                            state.pullHeadingX = state.vectorX
                            state.pullHeadingY = state.vectorY
                        end
                    end
                end
                return { x = bfsX, y = bfsY, z = retreatZ }
            end
            if ownerX ~= nil and ownerY ~= nil
                and ((ownerX - record.x) * (ownerX - record.x)
                    + (ownerY - record.y) * (ownerY - record.y)) >= 1.0
                and TraversalQuery.CanOccupy(ownerX, ownerY, ownerZ or retreatZ)
            then
                return {
                    x = ownerX,
                    y = ownerY,
                    z = ownerZ or retreatZ,
                }
            end
            return nil
        end
        baseX = bestDx
        baseY = bestDy
        distance = bestDist
    end
    if state then
        state.vectorX = baseX
        state.vectorY = baseY
        if isHordePull then
            state.pullHeadingX = baseX
            state.pullHeadingY = baseY
        end
    end
    candidateX = record.x + (baseX * distance)
    candidateY = record.y + (baseY * distance)
    if ownerX then
        candidateX, candidateY = ClampToFollowOwner(
            candidateX, candidateY, ownerX, ownerY, ownerMaxDistance
        )
    end
    return {
        x = candidateX,
        y = candidateY,
        z = retreatZ,
    }
end

return Tactics
