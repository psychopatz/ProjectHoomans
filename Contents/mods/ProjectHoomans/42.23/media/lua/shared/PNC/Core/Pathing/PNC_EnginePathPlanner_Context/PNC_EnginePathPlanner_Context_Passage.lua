PNC = PNC or {}
PNC.EnginePathPlanner = PNC.EnginePathPlanner or {}
PNC.EnginePathPlanner.Internal = PNC.EnginePathPlanner.Internal or {}

local Internal = PNC.EnginePathPlanner.Internal
local Const = PNC.Const or {}

local function makePathPassage(fromSquare, toSquare, object, kind)
    return {
        fromX = fromSquare:getX(),
        fromY = fromSquare:getY(),
        fromZ = fromSquare:getZ(),
        toX = toSquare:getX(),
        toY = toSquare:getY(),
        toZ = toSquare:getZ(),
        object = object,
        kind = kind,
    }
end

local function isWindowPassableBrokenOrOpen(windowObj)
    local egress = PNC.IndoorEgressResolver
    if egress and type(egress.IsWindowPassableBrokenOrOpen) == "function" then
        return egress.IsWindowPassableBrokenOrOpen(windowObj) == true
    end
    return false
end

local function isWindowSuppressed(navigation, query, cell, fromSquare, toSquare, windowObj)
    local subKind = navigation and navigation.activeSubGoalKind or nil
    if subKind == "indoor_egress_door" or subKind == "indoor_entry_door" then
        return true
    end
    if subKind == "indoor_egress_window" or subKind == "indoor_entry_window" then
        return false
    end
    if not query or type(query.GetInteriorState) ~= "function" then
        return false
    end
    local fromIndoor = query.GetInteriorState(fromSquare)
    local toIndoor = query.GetInteriorState(toSquare)
    if fromIndoor == nil or toIndoor == nil then
        return false
    end
    local z = fromSquare.getZ and fromSquare:getZ() or 0
    local gx = tonumber(navigation and navigation.requestX)
    local gy = tonumber(navigation and navigation.requestY)
    if gx == nil or gy == nil then
        return false
    end
    local goalSq = cell:getGridSquare(math.floor(gx), math.floor(gy), math.floor(z))
    if not goalSq then
        return false
    end
    local goalIndoor = query.GetInteriorState(goalSq)
    if fromIndoor == false and goalIndoor == false and toIndoor == true then
        return true
    end
    if fromIndoor == true and goalIndoor == true and toIndoor == false then
        local fb = fromSquare.getBuilding and fromSquare:getBuilding() or nil
        local gb = goalSq.getBuilding and goalSq:getBuilding() or nil
        if fb ~= nil and fb == gb then
            return true
        end
    end
    if fromIndoor ~= goalIndoor and toIndoor == goalIndoor
        and isWindowPassableBrokenOrOpen(windowObj)
    then
        return false
    end
    return false
end

local function inspectSquareEdge(
    navigation,
    query,
    cell,
    fromSquare,
    toSquare
)
    local passage
    local fence
    local tall
    if not fromSquare or not toSquare or fromSquare == toSquare then
        return nil
    end
    passage = query.GetPassageBetween
        and query.GetPassageBetween(fromSquare, toSquare)
        or nil
    if passage then
        -- Open doors need no owner; recently refused closed doors back off
        -- instead of repeatedly intercepting engine movement; windows remain
        -- traversal edges unless suppressed in favor of a doorway/exterior path.
        local isDoor = query.IsDoor and query.IsDoor(passage)
        local isWindow = not isDoor and query.IsWindow and query.IsWindow(passage)
        local isOpenDoor = isDoor
            and query.IsClosedPassage
            and not query.IsClosedPassage(passage)
        local isRefusedDoor = isDoor
            and PNC.PathService
            and PNC.PathService.IsDoorRefused
            and PNC.PathService.IsDoorRefused(passage)
        if isWindow and isWindowSuppressed(navigation, query, cell, fromSquare, toSquare, passage) then
            return nil
        elseif not isOpenDoor and not isRefusedDoor then
            return makePathPassage(
                fromSquare,
                toSquare,
                passage,
                isWindow and "window" or "door"
            )
        end
    end
    if query.GetFenceBetween then
        local fromIndoor = query.GetInteriorState and query.GetInteriorState(fromSquare)
        local toIndoor = query.GetInteriorState and query.GetInteriorState(toSquare)
        if fromIndoor ~= nil and toIndoor ~= nil and fromIndoor ~= toIndoor then
            return nil
        end
        fence, tall = query.GetFenceBetween(fromSquare, toSquare)
        if fence then
            return makePathPassage(
                fromSquare,
                toSquare,
                fence,
                tall == true and "fence_tall" or "fence"
            )
        end
    end
    return nil
end

-- Behavior2 has approached the current edge; the body's forward direction
-- identifies the next crossing without inspecting opaque Path userdata.
function Internal.GetUpcomingPathPassage(body, navigation)
    local query
    local cell
    local bodyX
    local bodyY
    local bodyZ
    local fromSquare
    local forward
    local directionX
    local directionY
    local goalX
    local goalY
    local primaryX
    local primaryY
    local secondaryX
    local secondaryY
    local directionKeyX
    local directionKeyY
    local toSquare
    local passage
    if not body or not navigation then return nil end
    query = PNC.TraversalQuery
    cell = getCell and getCell() or nil
    if not query or not cell then return nil end
    bodyX = math.floor(body:getX())
    bodyY = math.floor(body:getY())
    bodyZ = math.floor(body:getZ())
    forward = body:getForwardDirection()
    directionX = forward and tonumber(forward:getX()) or 0
    directionY = forward and tonumber(forward:getY()) or 0
    goalX = (tonumber(navigation.requestX) or body:getX()) - body:getX()
    goalY = (tonumber(navigation.requestY) or body:getY()) - body:getY()
    if navigation.lastBehaviorResult == nil
        or math.abs(directionX) + math.abs(directionY) < 0.05
    then
        directionX = goalX
        directionY = goalY
    end
    directionKeyX = directionX > 0.05 and 1
        or (directionX < -0.05 and -1 or 0)
    directionKeyY = directionY > 0.05 and 1
        or (directionY < -0.05 and -1 or 0)
    if directionKeyX == 0 and directionKeyY == 0 then
        navigation.upcomingPassage = nil
        return nil
    end
    if navigation.inspectedEdgeX == bodyX
        and navigation.inspectedEdgeY == bodyY
        and navigation.inspectedEdgeZ == bodyZ
        and navigation.inspectedDirectionX == directionKeyX
        and navigation.inspectedDirectionY == directionKeyY
        and navigation.inspectedRequestRevision
            == navigation.requestRevision
        and navigation.inspectedBehaviorResult
            == navigation.lastBehaviorResult
    then
        local cached = navigation.upcomingPassage
        if cached and cached.kind == "door"
            and PNC.PathService
            and PNC.PathService.IsDoorRefused
            and PNC.PathService.IsDoorRefused(cached.object)
        then
            navigation.upcomingPassage = nil
            return nil
        end
        return cached
    end
    navigation.inspectedEdgeX = bodyX
    navigation.inspectedEdgeY = bodyY
    navigation.inspectedEdgeZ = bodyZ
    navigation.inspectedDirectionX = directionKeyX
    navigation.inspectedDirectionY = directionKeyY
    navigation.inspectedRequestRevision = navigation.requestRevision
    navigation.inspectedBehaviorResult = navigation.lastBehaviorResult
    navigation.upcomingPassage = nil
    if math.abs(directionX) >= math.abs(directionY) then
        primaryX, primaryY = directionKeyX, 0
        secondaryX, secondaryY = 0, directionKeyY
    else
        primaryX, primaryY = 0, directionKeyY
        secondaryX, secondaryY = directionKeyX, 0
    end
    fromSquare = cell:getGridSquare(bodyX, bodyY, bodyZ)
    if not fromSquare then return nil end
    local best = nil
    if primaryX ~= 0 or primaryY ~= 0 then
        toSquare = cell:getGridSquare(bodyX + primaryX, bodyY + primaryY, bodyZ)
        passage = inspectSquareEdge(navigation, query, cell, fromSquare, toSquare)
        if passage then
            if passage.kind == "door" then
                navigation.upcomingPassage = passage
                return passage
            end
            best = passage
        end
    end
    if secondaryX ~= 0 or secondaryY ~= 0 then
        toSquare = cell:getGridSquare(bodyX + secondaryX, bodyY + secondaryY, bodyZ)
        passage = inspectSquareEdge(navigation, query, cell, fromSquare, toSquare)
        if passage then
            if passage.kind == "door" then
                navigation.upcomingPassage = passage
                return passage
            end
            best = best or passage
        end
    end
    if best then
        navigation.upcomingPassage = best
        return best
    end
    -- When the body slides parallel along a fence, forwardDirection points
    -- along the fence instead of across it. Probe the goal-directed axis only
    -- for fences (or collided doors), never to hijack into side-wall windows.
    local doorCollided = type(body.isCollidedWithDoor) == "function"
        and body:isCollidedWithDoor() == true
    local goalStepX = goalX > 0.25 and 1 or (goalX < -0.25 and -1 or 0)
    local goalStepY = goalY > 0.25 and 1 or (goalY < -0.25 and -1 or 0)
    if goalStepX ~= 0 and goalStepX ~= primaryX and goalStepX ~= secondaryX then
        toSquare = cell:getGridSquare(bodyX + goalStepX, bodyY, bodyZ)
        passage = inspectSquareEdge(navigation, query, cell, fromSquare, toSquare)
        if passage and (passage.kind == "fence" or passage.kind == "fence_tall"
            or (passage.kind == "door" and doorCollided))
        then
            navigation.upcomingPassage = passage
            return passage
        end
    end
    if goalStepY ~= 0 and goalStepY ~= primaryY and goalStepY ~= secondaryY then
        toSquare = cell:getGridSquare(bodyX, bodyY + goalStepY, bodyZ)
        passage = inspectSquareEdge(navigation, query, cell, fromSquare, toSquare)
        if passage and (passage.kind == "fence" or passage.kind == "fence_tall"
            or (passage.kind == "door" and doorCollided))
        then
            navigation.upcomingPassage = passage
            return passage
        end
    end
    return nil
end

function Internal.StageUpcomingPathPassage(record, body, navigation)
    local lane = record and record.runtime
        and record.runtime.pathing or nil
    local passage = Internal.GetUpcomingPathPassage(body, navigation)
    local dx
    local dy
    local handoffDistance
    if not lane or not passage then return false end
    dx = body:getX() - ((tonumber(passage.fromX) or 0) + 0.5)
    dy = body:getY() - ((tonumber(passage.fromY) or 0) + 0.5)
    if passage.kind == "door" or passage.kind == "window" then
        handoffDistance = math.max(
            1.0,
            math.min(1.35, tonumber(Const.ENGINE_PATH_PASSAGE_HANDOFF_DISTANCE) or 1.35)
        )
    else
        handoffDistance = math.max(
            1.25,
            tonumber(Const.ENGINE_PATH_PASSAGE_HANDOFF_DISTANCE) or 2.0
        )
    end
    if (dx * dx) + (dy * dy)
        > handoffDistance * handoffDistance
    then
        return false
    end
    lane.blockedStepFromX = passage.fromX + 0.5
    lane.blockedStepFromY = passage.fromY + 0.5
    lane.blockedStepFromZ = passage.fromZ
    lane.blockedStepToX = passage.toX + 0.5
    lane.blockedStepToY = passage.toY + 0.5
    lane.blockedStepToZ = passage.toZ
    lane.blockedStepReason =
        "native_path_" .. tostring(passage.kind or "passage")
    return true
end

return Internal
