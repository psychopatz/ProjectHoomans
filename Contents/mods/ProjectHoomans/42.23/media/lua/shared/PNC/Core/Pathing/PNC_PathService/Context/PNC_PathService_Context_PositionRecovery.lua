-- Invalid live-position recovery for immutable world geometry.

PNC = PNC or {}
PNC.PathService = PNC.PathService or {}
PNC.PathService.Internal = PNC.PathService.Internal or {}

local Internal = PNC.PathService.Internal
local Core = Internal.Core
local ActorControl = PNC.ActorControl

local function applyRecoveredBody(
    record,
    zombie,
    lane,
    now,
    reason,
    safeX,
    safeY,
    safeZ
)
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        if ActorControl.NoteBlocked then
            ActorControl.NoteBlocked(
                record,
                "position_recovery",
                "choreography_writer_blocked:position_recovery"
            )
        end
        return false
    end
    if Internal.LiveBodyControl and Internal.LiveBodyControl.SetAuthoritativePosition then
        if Internal.LiveBodyControl.SetAuthoritativePosition(
            zombie,
            safeX,
            safeY,
            safeZ
        ) == false then
            return false
        end
    else
        zombie:setX(safeX)
        zombie:setY(safeY)
        zombie:setZ(safeZ)
    end
    Internal.syncRecordPosition(record, zombie)
    lane.lastProgressAt = now
    lane.lastIssueAt = now
    lane.lastStepAt = now
    lane.lastX = safeX
    lane.lastY = safeY
    lane.lastZ = safeZ
    lane.noProgressCount = 0
    lane.recoveryCount = (tonumber(lane.recoveryCount) or 0) + 1
    lane.lastRecoveryReason = "position_" .. tostring(reason)
    lane.lastRecoverAt = now
    Internal.clearBlockedStep(lane)
    lane.steeringSide = nil
    lane.directStepCount = 0
    return true
end

local function recordRecovery(
    record,
    now,
    reason,
    fromX,
    fromY,
    fromZ,
    safeX,
    safeY,
    safeZ
)
    local recovery
    local message
    local logKey
    local shouldLog
    record.runtime = record.runtime or {}
    recovery = record.runtime.positionRecovery or {}
    record.runtime.positionRecovery = recovery
    recovery.count = (tonumber(recovery.count) or 0) + 1
    recovery.lastAt = now
    recovery.lastEvent = "live_unstuck"
    recovery.lastReason = reason
    recovery.fromX = fromX
    recovery.fromY = fromY
    recovery.fromZ = fromZ
    recovery.toX = safeX
    recovery.toY = safeY
    recovery.toZ = safeZ
    record.runtime.forceSyncEvent = "position_recovery"
    if PNC.Registry and PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(record, "position_recovery")
    end
    message = "NPC position recovery npc=" .. tostring(record.id)
        .. " name=" .. tostring(record.name or "Unknown NPC")
        .. " event=live_unstuck"
        .. " reason=" .. tostring(reason)
        .. " from=" .. tostring(fromX) .. "," .. tostring(fromY) .. "," .. tostring(fromZ)
        .. " to=" .. tostring(safeX) .. "," .. tostring(safeY) .. "," .. tostring(safeZ)
        .. " count=" .. tostring(recovery.count)
    logKey = tostring(reason)
        .. ":"
        .. tostring(math.floor(tonumber(fromX) or 0))
        .. ":"
        .. tostring(math.floor(tonumber(fromY) or 0))
        .. ":"
        .. tostring(math.floor(tonumber(fromZ) or 0))
    shouldLog = recovery.lastLogKey ~= logKey
        or now - (tonumber(recovery.lastLogAt) or 0)
            >= Internal.POSITION_RECOVERY_LOG_INTERVAL_MS
    if shouldLog then
        recovery.lastLogKey = logKey
        recovery.lastLogAt = now
        recovery.suppressedLogs = 0
        Core.LogWarn(message)
        if Core.LogRecordDebug then
            Core.LogRecordDebug(record, message)
        end
    else
        recovery.suppressedLogs = (tonumber(recovery.suppressedLogs) or 0) + 1
    end
end

local function isNearFurnitureTarget(fromX, fromY, floorZ, tx, ty, tz)
    tx, ty = tonumber(tx), tonumber(ty)
    if not tx or not ty then return false end
    if tz ~= nil and math.floor(tonumber(tz) or floorZ) ~= floorZ then
        return false
    end
    local dx = fromX - tx
    local dy = fromY - ty
    return (dx * dx) + (dy * dy) <= 2.25
end

local function isIntentionallyOnFurniture(record, fromX, fromY, floorZ)
    local rt = record and record.runtime or nil
    if not rt then return false end
    local act = rt.facilityActivity
    if type(act) == "table" then
        if act.positioned == true
            or act.sleepSurfaceEntered == true
            or act.seatEntered == true
            or act.phase == "SEATED"
            or act.phase == "SLEEPING"
            or act.phase == "STARTING"
        then
            return true
        end
        if (act.seating == true or tostring(act.capability or "") == "sleep")
            and fromX ~= nil and fromY ~= nil
        then
            local t = act.seatAnchor or act.target
            if type(t) == "table"
                and isNearFurnitureTarget(fromX, fromY, floorZ, t.x, t.y, t.z)
            then
                return true
            end
        end
    end
    local rseat = rt.roamingSeat
    if type(rseat) == "table" then
        if rseat.seatEntered == true
            or rseat.positioned == true
            or rseat.phase == "SEATED"
            or rseat.phase == "STARTING"
        then
            return true
        end
        if fromX ~= nil and fromY ~= nil
            and (isNearFurnitureTarget(fromX, fromY, floorZ, rseat.x, rseat.y, rseat.z)
                or (type(rseat.seatAnchor) == "table"
                    and isNearFurnitureTarget(fromX, fromY, floorZ,
                        rseat.seatAnchor.x, rseat.seatAnchor.y, rseat.seatAnchor.z)))
        then
            return true
        end
    end
    local ramb = rt.roamAmbient
    if type(ramb) == "table" and (ramb.phase == "SLEEPING" or ramb.phase == "STARTING") then
        return true
    end
    return false
end

local function isStairSquare(sq)
    return sq ~= nil and type(sq.HasStairs) == "function" and sq:HasStairs() == true
end

local function isOnOrNearStairs(fromX, fromY, floorZ)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return false
    end
    local bx = math.floor(tonumber(fromX) or 0)
    local by = math.floor(tonumber(fromY) or 0)
    local bz = math.floor(tonumber(floorZ) or 0)
    if isStairSquare(cell:getGridSquare(bx, by, bz)) then
        return true
    end
    if bz > 0 and isStairSquare(cell:getGridSquare(bx, by, bz - 1)) then
        return true
    end
    -- Check cardinal neighbors for seam transitions onto/off stair landings.
    if isStairSquare(cell:getGridSquare(bx - 1, by, bz))
        or isStairSquare(cell:getGridSquare(bx + 1, by, bz))
        or isStairSquare(cell:getGridSquare(bx, by - 1, bz))
        or isStairSquare(cell:getGridSquare(bx, by + 1, bz))
    then
        return true
    end
    return false
end

local function findSameRoomOccupable(query, fromX, fromY, fromZ, maxRadius)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local bx, by, bz = math.floor(fromX), math.floor(fromY), math.floor(fromZ)
    local originSq = cell:getGridSquare(bx, by, bz)
    if not originSq then return nil end
    local originOutside = originSq.isOutside and originSq:isOutside() or nil
    local originRoom = originSq.getRoom and originSq:getRoom() or nil
    local bestX, bestY, bestDistSq
    for r = 1, (tonumber(maxRadius) or 3) do
        for dx = -r, r do
            for dy = -r, r do
                if math.abs(dx) == r or math.abs(dy) == r then
                    local tx, ty = bx + dx, by + dy
                    local sq = cell:getGridSquare(tx, ty, bz)
                    if sq and not isStairSquare(sq) then
                        local sameOutside = originOutside == nil
                            or (sq.isOutside and sq:isOutside() == originOutside)
                        local sameRoom = originRoom == nil
                            or (sq.getRoom and sq:getRoom() == originRoom)
                        local blocked = originSq.isBlockedTo
                            and originSq:isBlockedTo(sq) == true
                        if sameOutside and sameRoom and not blocked then
                            local occ = query.GetOccupancyReason(tx + 0.5, ty + 0.5, bz)
                            if occ ~= "solid" and occ ~= "solid_trans" and occ ~= "blocked"
                                and (not sq.isFree or sq:isFree(false) == true)
                            then
                                local dsq = (tx + 0.5 - fromX) * (tx + 0.5 - fromX)
                                    + (ty + 0.5 - fromY) * (ty + 0.5 - fromY)
                                if not bestDistSq or dsq < bestDistSq then
                                    bestX, bestY, bestDistSq = tx + 0.5, ty + 0.5, dsq
                                end
                            end
                        end
                    end
                end
            end
        end
        if bestX then return bestX, bestY, bz end
    end
    return nil
end

function Internal.repairInvalidBodyPosition(record, zombie, lane, now)
    local query = Internal.TraversalQuery or PNC.TraversalQuery
    local reason
    local fromX
    local fromY
    local fromZ
    local safeX
    local safeY
    local safeZ
    if not record or not zombie or not lane
        or not query
        or not query.GetOccupancyReason
        or not query.FindNearestOccupable
    then
        return false, nil
    end
    -- Never yank an NPC who is intentionally sleeping on a bed/sofa or sitting/approaching a chair.
    local curX = zombie.getX and zombie:getX() or nil
    local curY = zombie.getY and zombie:getY() or nil
    local curFloorZ = math.floor(tonumber(zombie.getZ and zombie:getZ()) or 0)
    if isIntentionallyOnFurniture(record, curX, curY, curFloorZ) then
        return false, nil
    end
    now = tonumber(now) or Core.Now()
    if now < (tonumber(lane.nextPositionSafetyAt) or 0) then
        return false, nil
    end
    lane.nextPositionSafetyAt = now + 500
    fromX = zombie:getX()
    fromY = zombie:getY()
    fromZ = zombie:getZ()
    local floorZ = math.floor(tonumber(fromZ) or 0)
    local hasFractionalBedZ = math.abs((tonumber(fromZ) or 0) - floorZ) > 0.05
    reason = query.GetOccupancyReason(fromX, fromY, floorZ)
    -- The current body naturally makes some square APIs report occupied.
    -- Do not relocate bodies merely because native movement is resolving
    -- vehicle contact. Vehicle collision remains engine-owned; recovery is
    -- reserved for immutable geometry (or a non-sleeping body left at mattress Z).
    if reason ~= "solid" and reason ~= "solid_trans" then
        lane.solidTransStallCount = 0
        lane.solidTransCheckX = nil
        lane.solidTransCheckY = nil
        if not hasFractionalBedZ then
            return false, reason
        end
        if isOnOrNearStairs(fromX, fromY, floorZ) then
            return false, "on_stairs"
        end
        reason = "fractional_furniture_z"
    elseif reason == "solid_trans" then
        if type(zombie.canStandAt) == "function"
            and zombie:canStandAt(fromX, fromY, floorZ) == true
        then
            lane.solidTransStallCount = 0
            lane.solidTransCheckX = nil
            lane.solidTransCheckY = nil
            return false, "solid_trans_standable"
        end
        if lane.ownerMode == "window_climb"
            or lane.ownerMode == "fence_climb"
            or lane.ownerMode == "door_open"
        then
            lane.solidTransStallCount = 0
            lane.solidTransCheckX = nil
            lane.solidTransCheckY = nil
            return false, "solid_trans_traversing"
        end
        local prevX = tonumber(lane.solidTransCheckX)
        local prevY = tonumber(lane.solidTransCheckY)
        if prevX == nil or prevY == nil then
            lane.solidTransCheckX = fromX
            lane.solidTransCheckY = fromY
            lane.solidTransStallCount = 0
            return false, "solid_trans_moving"
        end
        local dx = fromX - prevX
        local dy = fromY - prevY
        if (dx * dx) + (dy * dy) >= 0.0064 then
            lane.solidTransCheckX = fromX
            lane.solidTransCheckY = fromY
            lane.solidTransStallCount = 0
            return false, "solid_trans_moving"
        end
        local stallCount = (tonumber(lane.solidTransStallCount) or 0) + 1
        lane.solidTransStallCount = stallCount
        if stallCount < 2 then
            return false, "solid_trans_stall_wait"
        end
    end
    lane.solidTransStallCount = 0
    lane.solidTransCheckX = nil
    lane.solidTransCheckY = nil
    if zombie.setCollidable then zombie:setCollidable(true) end
    if zombie.setIgnoreMovement then zombie:setIgnoreMovement(false) end
    safeX, safeY, safeZ = findSameRoomOccupable(query, fromX, fromY, floorZ, 3)
    if safeX == nil and query.FindNearestMaterializationSquare then
        local cell = type(getCell) == "function" and getCell() or nil
        safeX, safeY, safeZ = query.FindNearestMaterializationSquare(
            fromX, fromY, floorZ, 6, cell)
    end
    if safeX == nil then
        safeX, safeY, safeZ = query.FindNearestOccupable(
            fromX,
            fromY,
            floorZ,
            4
        )
    end
    if safeZ ~= nil then safeZ = math.floor(tonumber(safeZ) or floorZ) end
    if safeX == nil or safeY == nil or safeZ == nil then
        return false, "no_safe_square:" .. tostring(reason)
    end
    if not applyRecoveredBody(
        record,
        zombie,
        lane,
        now,
        reason,
        safeX,
        safeY,
        safeZ
    ) then
        return false, "position_recovery_blocked"
    end
    recordRecovery(
        record,
        now,
        reason,
        fromX,
        fromY,
        fromZ,
        safeX,
        safeY,
        safeZ
    )
    return true, reason
end
