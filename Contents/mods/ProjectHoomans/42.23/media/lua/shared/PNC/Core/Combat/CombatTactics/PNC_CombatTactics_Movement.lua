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
-- Module-level constant ray angles (zero per-call table allocation).
local RETREAT_ANGLES = { 0, 0.55, -0.55, 1.05, -1.05, 1.57, -1.57, 2.1, -2.1, 2.6, -2.6, math.pi }
local RETREAT_SAFE_CLEARANCE_SQ = 9.0 -- 3.0 tiles clear of all threats triggers fast-path exit

-- Score a candidate retreat point against cached nearby threat points in O(K)
-- with zero spatial queries and zero allocations.
local function scoreRetreatClearance(report, cx, cy, angleAbs)
    if type(report) ~= "table" then
        return RETREAT_SAFE_CLEARANCE_SQ - angleAbs * 0.25
    end
    local count = tonumber(report.threatPointCount) or 0
    if count <= 0 then
        return RETREAT_SAFE_CLEARANCE_SQ - angleAbs * 0.25
    end
    local xs = report.threatPointsX
    local ys = report.threatPointsY
    local minDistSq = math.huge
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
    -- Prefer high minimum clearance from every nearby threat, with a gentle
    -- tie-breaker toward the straight-away base vector.
    return math.min(minDistSq, 25.0) - (angleAbs * 0.45)
end

local function GetFollowOwnerAnchor(record)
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
    return ownerX, ownerY, ownerZ,
        tonumber(Const.FOLLOW_RETREAT_MAX_DISTANCE)
            or tonumber(Const.FOLLOW_COMBAT_LEASH_DISTANCE) or 5.5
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
    ownerX, ownerY, ownerZ, ownerMaxDistance = GetFollowOwnerAnchor(record)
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
                    if not hasThreatPoints then
                        bestDx = dx
                        bestDy = dy
                        bestDist = tryDist
                        foundOpen = true
                        break
                    end
                    local score = scoreRetreatClearance(
                        report, candidateX, candidateY, math.abs(angle)
                    )
                    if score > bestScore then
                        bestScore = score
                        bestDx = dx
                        bestDy = dy
                        bestDist = tryDist
                        foundOpen = true
                    end
                    -- Fast-path: if straight-back ray is already >= 3 tiles
                    -- clear of all threats, avoid testing the remaining 11 rays.
                    if i == 1 and score >= RETREAT_SAFE_CLEARANCE_SQ then
                        break
                    end
                end
            end
            if foundOpen then break end
        end
        if not foundOpen then
            -- Indoor / cluttered-aisle fallback: if straight-line rays hit
            -- shelves or walls, let the engine pathfinder route around
            -- obstacles toward the owner (for followers) or an occupiable
            -- tile away from the threat instead of getting stuck.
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
            for i = 1, #RETREAT_ANGLES do
                angle = RETREAT_ANGLES[i]
                cosAngle = math.cos(angle)
                sinAngle = math.sin(angle)
                dx = (baseX * cosAngle) - (baseY * sinAngle)
                dy = (baseX * sinAngle) + (baseY * cosAngle)
                local fx = record.x + (dx * distance)
                local fy = record.y + (dy * distance)
                if TraversalQuery.CanOccupy(fx, fy, retreatZ) then
                    return { x = fx, y = fy, z = retreatZ }
                end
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
