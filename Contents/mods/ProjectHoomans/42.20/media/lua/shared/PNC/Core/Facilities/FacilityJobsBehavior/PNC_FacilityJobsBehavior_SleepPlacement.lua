PNC = PNC or {}
PNC.FacilityJobsBehaviorInternal = PNC.FacilityJobsBehaviorInternal or {}

local Internal = PNC.FacilityJobsBehaviorInternal
local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"
local ActorControl = PNC.ActorControl
    or require "PNC/Core/ActorControl/PNC_ActorControl"

local function isAuthority()
    return not PNC.Core or not PNC.Core.IsAuthority
        or PNC.Core.IsAuthority() ~= false
end

local function canWrite(record, reason)
    if ActorControl and ActorControl.CanWrite then
        return ActorControl.CanWrite(
            record, nil, "sleep_placement", { reason = reason }) == true
    end
    return true
end

local function squareKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
end

local function movingObjectCount(square)
    local objects = square and square.getMovingObjects
        and square:getMovingObjects() or nil
    if not objects then return 0, nil end
    if objects.size and objects.get then
        return objects:size(), objects
    end
    return #objects, objects
end

local function movingObjectAt(objects, index)
    if not objects then return nil end
    if objects.get then return objects:get(index) end
    return objects[index + 1]
end

function Internal.ValidateSleepSquare(x, y, z, zombie, options)
    local square = SquareRules.GetSquare(x, y, z)
    local allowOccupied = type(options) == "table"
        and options.allowOccupied == true
    local index
    local count
    local objects
    local occupant
    if not square then
        -- An abstract worker may resolve geometry before its chunk is loaded.
        -- A live worker must not be committed into an unloaded or unknown tile.
        return type(getCell) ~= "function", "SLEEP_SQUARE_UNLOADED"
    end
    if allowOccupied then
        if square.isSolid and square:isSolid() == true then
            return false, "SLEEP_SQUARE_BLOCKED"
        end
        if square.isSolidTrans and square:isSolidTrans() == true then
            return false, "SLEEP_SQUARE_BLOCKED"
        end
        return true
    end
    if square.isFree then
        if square:isFree(false) ~= true then
            return false, "SLEEP_SQUARE_BLOCKED"
        end
    end
    count, objects = movingObjectCount(square)
    for index = 0, count - 1 do
        occupant = movingObjectAt(objects, index)
        if occupant and occupant ~= zombie then
            return false, "SLEEP_SQUARE_OCCUPIED"
        end
    end
    return true
end

local function addCandidate(output, seen, candidate)
    local x = tonumber(candidate and candidate.x)
    local y = tonumber(candidate and candidate.y)
    local z = tonumber(candidate and candidate.z)
    local key
    if not x or not y or not z then return end
    key = squareKey(x, y, z)
    if seen[key] then return end
    seen[key] = true
    output[#output + 1] = { x = x, y = y, z = z,
        approachKey = candidate.approachKey or key }
end

local function footprintCandidates(output, seen, order, runtime)
    local anchorX = tonumber(order and (order.sleepAnchorX
        or runtime and runtime.sleepAnchorX))
    local anchorY = tonumber(order and (order.sleepAnchorY
        or runtime and runtime.sleepAnchorY))
    local anchorZ = math.floor(tonumber(order and order.z)
        or tonumber(runtime and runtime.z) or 0)
    local width = math.max(1, math.floor(tonumber(order
        and (order.sleepGridWidth or runtime and runtime.sleepGridWidth)) or 1))
    local height = math.max(1, math.floor(tonumber(order
        and (order.sleepGridHeight or runtime and runtime.sleepGridHeight)) or 1))
    local baseX
    local baseY
    local offsets = {
        { x = 0, y = 1 }, { x = 1, y = 0 },
        { x = 0, y = -1 }, { x = -1, y = 0 },
    }
    local fx
    local fy
    local index
    if not anchorX or not anchorY then return end
    baseX = math.floor(anchorX - width / 2)
    baseY = math.floor(anchorY - height / 2)
    for fy = 0, height - 1 do
        for fx = 0, width - 1 do
            for index = 1, #offsets do
                local offset = offsets[index]
                local x = baseX + fx + offset.x + 0.5
                local y = baseY + fy + offset.y + 0.5
                addCandidate(output, seen, { x = x, y = y, z = anchorZ })
            end
        end
    end
end

local function addLiveBodyCandidate(output, seen, zombie, order, runtime)
    local x
    local y
    local z
    if not zombie or not zombie.getX or not zombie.getY then return end
    x, y = zombie:getX(), zombie:getY()
    if not x or not y then return end
    z = order and tonumber(order.z)
        or runtime and tonumber(runtime.z)
        or zombie.getZ and tonumber(zombie:getZ())
    if not z then return end
    addCandidate(output, seen, { x = x, y = y, z = z })
end

local function addBodyRingCandidates(output, seen, zombie, order, runtime)
    local baseX
    local baseY
    local z
    local radius
    local dx
    local dy
    if not zombie or not zombie.getX or not zombie.getY then return end
    baseX, baseY = math.floor(zombie:getX()), math.floor(zombie:getY())
    z = order and tonumber(order.z)
        or runtime and tonumber(runtime.z)
        or zombie.getZ and tonumber(zombie:getZ())
    if not z then return end
    -- A sleeping body can share the original square with another actor by
    -- the time its scene is interrupted. Search only two bounded rings; the
    -- final validator still rejects solid, unloaded, and occupied squares.
    for radius = 1, 2 do
        for dx = -radius, radius do
            for dy = -radius, radius do
                if math.abs(dx) + math.abs(dy) == radius then
                    addCandidate(output, seen, {
                        x = baseX + dx + 0.5,
                        y = baseY + dy + 0.5,
                        z = z,
                    })
                end
            end
        end
    end
end

local function exitCandidates(runtime, order, zombie)
    local output, seen = {}, {}
    local index
    addCandidate(output, seen, runtime and runtime.approachPosition)
    -- Floor sleep has no furniture interaction pose. Retain the live body's
    -- current square as the first safe exit candidate instead of requiring a
    -- nonexistent pre-snap coordinate.
    addLiveBodyCandidate(output, seen, zombie, order, runtime)
    for index = 1, #(runtime and runtime.approachCandidates or {}) do
        addCandidate(output, seen, runtime.approachCandidates[index])
    end
    footprintCandidates(output, seen, order, runtime)
    addBodyRingCandidates(output, seen, zombie, order, runtime)
    return output
end

local function exitSameArea(bedSquare, exitSquare)
    if not bedSquare or not exitSquare then return true end
    if type(bedSquare.isOutside) == "function"
        and type(exitSquare.isOutside) == "function"
        and bedSquare:isOutside() ~= exitSquare:isOutside()
    then
        return false
    end
    if type(bedSquare.getRoom) == "function"
        and type(exitSquare.getRoom) == "function"
        and bedSquare:getRoom() ~= exitSquare:getRoom()
    then
        return false
    end
    if type(bedSquare.isBlockedTo) == "function"
        and bedSquare:isBlockedTo(exitSquare) == true
    then
        return false
    end
    return true
end

function Internal.FindSleepExit(record, zombie, runtime, order, options)
    local activeOrder = order or record and record.orderSpec
    local candidates = exitCandidates(runtime, activeOrder, zombie)
    local emergency = type(options) == "table" and options.emergency == true
    local bedX = tonumber(activeOrder and (activeOrder.interactionX or activeOrder.sleepAnchorX))
    local bedY = tonumber(activeOrder and (activeOrder.interactionY or activeOrder.sleepAnchorY))
    local bedZ = math.floor(tonumber(activeOrder and activeOrder.z)
        or tonumber(runtime and runtime.z) or 0)
    local bedSquare = (bedX and bedY) and SquareRules.GetSquare(
        math.floor(bedX), math.floor(bedY), bedZ) or nil
    local index
    local valid
    local reason
    if not isAuthority() then return nil, "SLEEP_NOT_AUTHORITY" end
    for index = 1, #candidates do
        valid, reason = Internal.ValidateSleepSquare(
            candidates[index].x, candidates[index].y, candidates[index].z,
            zombie)
        if valid then
            local exitSq = bedSquare and SquareRules.GetSquare(
                math.floor(candidates[index].x),
                math.floor(candidates[index].y),
                math.floor(candidates[index].z)) or nil
            if not bedSquare or exitSameArea(bedSquare, exitSq) then
                return candidates[index]
            end
        end
    end
    -- Reuse the shared materialization nearest-free-space resolver so waking
    -- NPCs never deadlock when immediate bedside tiles are crowded or blocked.
    local probeX = (zombie and zombie.getX and tonumber(zombie:getX()))
        or tonumber(record and record.x)
        or bedX
    local probeY = (zombie and zombie.getY and tonumber(zombie:getY()))
        or tonumber(record and record.y)
        or bedY
    local probeZ = math.floor(tonumber(activeOrder and activeOrder.z)
        or tonumber(record and record.z) or 0)
    if probeX and probeY then
        local cell = type(getCell) == "function" and getCell() or nil
        local now = PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now()) or 0
        if PNC.MaterializationSafety and type(PNC.MaterializationSafety.Resolve) == "function" then
            local mx, my, mz = PNC.MaterializationSafety.Resolve(record, now, cell, {
                x = probeX, y = probeY, z = probeZ, requireSettle = false,
            })
            if mx and my then
                return { x = mx, y = my, z = math.floor(tonumber(mz) or probeZ) }
            end
        end
        if PNC.TraversalQuery
            and type(PNC.TraversalQuery.FindNearestMaterializationSquare) == "function"
        then
            local mx, my, mz = PNC.TraversalQuery.FindNearestMaterializationSquare(
                probeX, probeY, probeZ, 6, cell)
            if mx and my then
                return { x = mx, y = my, z = math.floor(tonumber(mz) or probeZ) }
            end
        end
    end
    if emergency then
        for index = 1, #candidates do
            valid, reason = Internal.ValidateSleepSquare(
                candidates[index].x, candidates[index].y, candidates[index].z,
                zombie, { allowOccupied = true })
            if valid then return candidates[index] end
        end
    end
    return nil, reason or "SLEEP_EXIT_UNAVAILABLE"
end

function Internal.CommitSleepExit(record, zombie, runtime, candidate, options)
    local ok
    local reason
    local exitZ
    if not candidate then return false, "SLEEP_EXIT_UNAVAILABLE" end
    if not isAuthority() then return false, "SLEEP_NOT_AUTHORITY" end
    if not canWrite(record, "sleep_exit_placement") then
        return false, "choreography_writer_blocked:sleep_placement"
    end
    ok, reason = Internal.ValidateSleepSquare(
        candidate.x, candidate.y, candidate.z, zombie, options)
    if not ok then return false, reason end
    exitZ = math.floor(tonumber(candidate.z) or 0)
    if zombie and PNC.LiveBodyControl
        and PNC.LiveBodyControl.SetAuthoritativePosition
    then
        if PNC.LiveBodyControl.SetAuthoritativePosition(
            zombie, candidate.x, candidate.y, exitZ) == false
        then
            return false, "SLEEP_EXIT_WRITE_FAILED"
        end
    end
    record.x, record.y, record.z = candidate.x, candidate.y, exitZ
    runtime.approachPosition = nil
    runtime.sleepExitPosition = {
        x = candidate.x, y = candidate.y, z = exitZ,
    }
    runtime.positioned = false
    runtime.phase = "WAKING_EXITED"
    return true
end

function Internal.TrySnapToSleep(record, zombie, runtime, order)
    local x
    local y
    local z
    local distance
    local arrivalDistance
    local valid
    local reason
    if not runtime or (runtime.capability ~= "sleep"
        and runtime.action ~= "sleep")
    then
        return true, "NOT_SLEEP"
    end
    if not order then return true, "NO_SLEEP_INTERACTION" end
    if not isAuthority() then return true, "SLEEP_NOT_AUTHORITY" end
    if not zombie or not zombie.getX or not zombie.getY
        or not PNC.LiveBodyControl
        or not PNC.LiveBodyControl.SetAuthoritativePosition
    then
        return true, "SLEEP_ABSTRACT"
    end
    x, y, z = zombie:getX(), zombie:getY(), zombie:getZ()
    distance = PNC.Core and PNC.Core.Distance
        and PNC.Core.Distance(x, y, order.x, order.y)
        or math.sqrt((x - order.x) * (x - order.x)
            + (y - order.y) * (y - order.y))
    arrivalDistance = math.max(tonumber(order.arrivalDistance) or 0.85, 2.6)
    local bedDist = (order.interactionX and order.interactionY)
        and (PNC.Core and PNC.Core.Distance
            and PNC.Core.Distance(x, y, order.interactionX, order.interactionY)
            or math.sqrt((x - order.interactionX) * (x - order.interactionX)
                + (y - order.interactionY) * (y - order.interactionY)))
        or distance
    if math.min(distance, bedDist) > arrivalDistance
        or math.floor(z) ~= math.floor(tonumber(order.z) or z)
    then
        return false, "SLEEP_NOT_CLOSE"
    end
    if not order.interactionX or not order.interactionY then
        -- Floor sleep intentionally has no object interaction pose. Preserve
        -- the live approach position so wake cleanup can validate and commit
        -- a real free square instead of waiting forever with no candidates.
        runtime.approachPosition = { x = x, y = y, z = z }
        runtime.positioned = false
        return true, "SLEEP_APPROACH_RECORDED"
    end
    if not canWrite(record, "sleep_entry_placement") then
        return false, "choreography_writer_blocked:sleep_placement"
    end
    if Internal.ResetPath then
        Internal.ResetPath(record, zombie, "sleep_entry_snap")
    end
    runtime.approachPosition = { x = x, y = y, z = math.floor(tonumber(z) or 0) }
    local floorZ = math.floor(tonumber(order.z) or tonumber(z) or 0)
    if PNC.LiveBodyControl.SetAuthoritativePosition(
        zombie, order.interactionX, order.interactionY, floorZ) == false
    then
        return false, "SLEEP_ENTRY_WRITE_FAILED"
    end
    if zombie.setbFalling then zombie:setbFalling(false) end
    if zombie.setFallTime then zombie:setFallTime(0) end
    record.x, record.y, record.z = order.interactionX,
        order.interactionY, floorZ
    runtime.positioned = true
    runtime.sleepSlotId = tostring(order.sleepSlotId
        or runtime.sleepSlotId or "")
    runtime.sleepCapacity = tonumber(order.sleepCapacity
        or runtime.sleepCapacity)
    return true, "SLEEP_POSITIONED"
end

function Internal.RestoreSleepPosition(record, zombie, runtime, order, options)
    if not runtime or runtime.positioned ~= true then return true end
    local candidate, reason = Internal.FindSleepExit(
        record, zombie, runtime, order or record and record.orderSpec, options)
    if not candidate then return false, reason end
    local commitOpts = type(options) == "table" and options.emergency == true
        and { allowOccupied = true } or options
    return Internal.CommitSleepExit(record, zombie, runtime, candidate, commitOpts)
end

return Internal
