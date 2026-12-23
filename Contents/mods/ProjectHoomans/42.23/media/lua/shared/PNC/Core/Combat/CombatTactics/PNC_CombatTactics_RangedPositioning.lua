-- Clear-shot strafing and ranged distance maintenance.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const
local TraversalQuery = PNC.TraversalQuery

function Tactics.RepositionForClearShot(record, zombie, target)
    local state
    local now
    local dx
    local dy
    local length
    local direction
    local distance
    local candidateX
    local candidateY
    local alternateX
    local alternateY
    local z
    if not record or not zombie or not target then return false, nil end
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    if Internal.ContinueLockedRetreat(record, zombie, target, state, now) then
        return true, state.reason or "clearing_fire_lane"
    end
    if now < (tonumber(state.retryAt) or 0) then
        return false, "retreat_stalled"
    end
    dx = target.x - record.x
    dy = target.y - record.y
    length = math.sqrt((dx * dx) + (dy * dy))
    if length <= 0.001 then return false, "invalid_fire_lane" end
    direction = Internal.StableDirection(record.id) < math.pi and 1 or -1
    distance = tonumber(Const.RANGED_FIRE_LANE_STRAFE_DISTANCE) or 1.6
    candidateX = record.x + (-dy / length) * distance * direction
    candidateY = record.y + (dx / length) * distance * direction
    alternateX = record.x - (-dy / length) * distance * direction
    alternateY = record.y - (dx / length) * distance * direction
    z = target.z or record.z
    local canStep = TraversalQuery and TraversalQuery.CanStep or nil
    local canOccupy = TraversalQuery and TraversalQuery.CanOccupy or nil
    local primaryClear = (not canOccupy or canOccupy(candidateX, candidateY, z))
        and (not canStep or canStep(record.x, record.y, record.z or z, candidateX, candidateY, z))
    if not primaryClear then
        local altClear = (not canOccupy or canOccupy(alternateX, alternateY, z))
            and (not canStep or canStep(record.x, record.y, record.z or z, alternateX, alternateY, z))
        if not altClear then
            return false, "fire_lane_strafe_blocked"
        end
        candidateX = alternateX
        candidateY = alternateY
    end
    state.phase = "strafe"
    state.reason = "clearing_fire_lane"
    state.lockUntil = now + (tonumber(Const.RANGED_FIRE_LANE_LOCK_MS) or 500)
    state.goalX = candidateX
    state.goalY = candidateY
    state.goalZ = z
    state.goalMode = "walk"
    state.goalStopDistance = 0.25
    state.recoveryMode = nil
    state.safetyRadius = nil
    state.reengagePending = false
    state.refreshAt = now + 220
    state.startedAt = now
    state.lastProgressAt = now
    state.lastX = zombie and zombie.getX and zombie:getX()
        or tonumber(record.x) or 0
    state.lastY = zombie and zombie.getY and zombie:getY()
        or tonumber(record.y) or 0
    Internal.SetRetreatState(record, true, nil)
    Internal.RequestMove(
        record, zombie, candidateX, candidateY, z,
        "walk", 0.25, "clearing_fire_lane", {
            source = "combat_retreat",
            priority = 100,
            lockKey = "combat_retreat",
            lockUntil = state.lockUntil,
        }
    )
    return true, "clearing_fire_lane"
end

function Tactics.MaintainRangedSpacing(record, zombie, target)
    local state
    local now
    local dist
    local preferredMin
    local report
    local pressure
    local sourceX
    local sourceY
    local centroidCount
    local retreatDistance
    local mode
    local reason
    local attackRetreatTriggered
    if not record or not zombie or not target then return false, nil end
    now = Core.Now()
    state = Internal.EnsureRetreatState(record)
    if Internal.ContinueLockedRetreat(record, zombie, target, state, now) then
        return true, state.reason or "ranged_disengage"
    end
    dist = math.sqrt(tonumber(target.distSq or 0) or 0)
    preferredMin = tonumber(Const.RANGED_PREFERRED_MIN_DISTANCE) or 5.0
    report = Internal.AssessThreat(record, target)
    attackRetreatTriggered = Tactics.IsHordeAttackRetreatTriggered(
        state, report, now
    )
    pressure = (target.kind == "zombie" and (
        report.pressureCount >= (tonumber(Const.RANGED_PRESSURE_COUNT) or 2)
        or (
            report.hordeCount >= (tonumber(Const.COMBAT_HORDE_COUNT) or 4)
            and attackRetreatTriggered
        )
        or (
            dist < preferredMin
            and report.targetCrowdCount >= Const.COMBAT_TARGET_CROWD_COUNT
        )
    )) or (target.kind ~= "zombie" and dist < math.min(3.5, preferredMin))
    if dist >= preferredMin and not pressure then
        Internal.ClearActiveRetreat(record, state)
        return false, nil
    end
    if pressure then
        if Internal.BuildUnifiedThreatCentroid then
            sourceX, sourceY, centroidCount = Internal.BuildUnifiedThreatCentroid(
                record, target, Const.COMBAT_HORDE_RADIUS
            )
        else
            sourceX, sourceY, centroidCount = Internal.BuildZombieThreatCentroid(
                record, Const.COMBAT_HORDE_RADIUS
            )
        end
    end
    retreatDistance = (tonumber(Const.RANGED_RETREAT_STEP) or 3.2)
        + math.max(0, preferredMin - dist)
        + math.min(tonumber(centroidCount) or 0, 5) * 0.2
    mode = pressure
        and report.staminaRatio > Const.COMBAT_RETREAT_STAMINA_RATIO
        and "run" or "walk"
    reason = pressure and "ranged_avoiding_horde" or "ranged_disengage"
    return Internal.StartRetreat(
        record, zombie, target, math.min(5.5, retreatDistance),
        mode, 0.45, math.max(Const.COMBAT_KITE_RETREAT_LOCK_MS, 650),
        reason,
        report.staminaRatio <= Const.COMBAT_RETREAT_STAMINA_RATIO
            and "retreat" or nil,
        sourceX, sourceY, record.z
    )
end

local RELOAD_KITE_ANGLES = { 0, 0.523599, -0.523599, 1.047198, -1.047198, 1.570796, -1.570796 }

local function buildUnifiedReloadThreat(record, target, rx, ry, rz, radius)
    local sumX, sumY, count = 0, 0, 0
    local nearestDistSq = math.huge
    local radiusSq = radius * radius

    local function addPoint(px, py, weight)
        if px == nil or py == nil then return end
        local dx, dy = px - rx, py - ry
        local dSq = (dx * dx) + (dy * dy)
        if dSq <= radiusSq then
            local w = weight or 1
            sumX = sumX + px * w
            sumY = sumY + py * w
            count = count + w
            if dSq < nearestDistSq then nearestDistSq = dSq end
        end
    end

    if target and target.x ~= nil and target.y ~= nil then
        local tz = tonumber(target.z) or rz
        if math.abs(tz - rz) < 1 then
            addPoint(tonumber(target.x), tonumber(target.y), 1.5)
        end
    end

    if Internal.BuildZombieThreatCentroid then
        local cx, cy, zCount = Internal.BuildZombieThreatCentroid(record, radius)
        if cx ~= nil and cy ~= nil and (tonumber(zCount) or 0) > 0 then
            addPoint(cx, cy, math.min(4, tonumber(zCount) or 1))
        end
    end

    local spatial = PNC.SpatialIndex
    local rels = PNC.Relationships
    if spatial and type(spatial.QueryNPCs) == "function" then
        local nearby = spatial.QueryNPCs(rx, ry, radius) or {}
        for i = 1, #nearby do
            local other = nearby[i]
            if other and other ~= record and other.alive ~= false
                and math.abs((tonumber(other.z) or rz) - rz) < 1
            then
                local isEnemy = false
                if rels and type(rels.AreNPCsEnemies) == "function" then
                    isEnemy = rels.AreNPCsEnemies(record, other) == true
                elseif target and target.kind == "npc"
                    and tostring(other.id or "") == tostring(target.id or "")
                then
                    isEnemy = true
                end
                if isEnemy then
                    addPoint(tonumber(other.x), tonumber(other.y), 1.5)
                end
            end
        end
    end

    if count <= 0 then return nil, nil, math.huge end
    return sumX / count, sumY / count, nearestDistSq
end

local function canStepTo(zombie, nx, ny, nz)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return true
    end
    local nextSq = cell:getGridSquare(math.floor(nx), math.floor(ny), math.floor(nz))
    if not nextSq then return false end
    if type(nextSq.isSolidFloor) == "function" and nextSq:isSolidFloor() ~= true then
        return false
    end
    if type(nextSq.isFree) == "function" and nextSq:isFree(false) ~= true then
        return false
    end
    local curSq = zombie and type(zombie.getCurrentSquare) == "function"
        and zombie:getCurrentSquare() or nil
    if curSq and curSq ~= nextSq
        and type(curSq.isBlockedTo) == "function"
        and curSq:isBlockedTo(nextSq) == true
    then
        return false
    end
    return true
end

-- Collision-safe backpedal step while a reload bump animation is playing.
-- Moves the body away from nearby threats without switching Java action states
-- into PathFindState, so the reload animation continues uninterrupted.
function Tactics.StepReloadKite(record, zombie, target, now)
    if not record or not zombie then return false, nil end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    record.runtime = record.runtime or {}
    record.runtime.reloadKiteBlocked = false
    if (tonumber(record.runtime.grappleHoldUntil) or 0) > now then
        return false, "grappled"
    end
    local rx = type(zombie.getX) == "function" and tonumber(zombie:getX()) or tonumber(record.x)
    local ry = type(zombie.getY) == "function" and tonumber(zombie:getY()) or tonumber(record.y)
    local rz = type(zombie.getZ) == "function" and tonumber(zombie:getZ()) or tonumber(record.z) or 0
    if rx == nil or ry == nil then return false, nil end

    local preferredMin = math.max(5.0, tonumber(Const and Const.RANGED_PREFERRED_MIN_DISTANCE) or 5.5)
    local scanRadius = math.max(preferredMin + 1.5, tonumber(Const and Const.COMBAT_HORDE_RADIUS) or 6.5)
    local threatX, threatY, nearestThreatSq = buildUnifiedReloadThreat(record, target, rx, ry, rz, scanRadius)

    local targetDist = target and math.sqrt(tonumber(target.distSq) or (
        (target.x ~= nil and target.y ~= nil) and (((target.x - rx) ^ 2) + ((target.y - ry) ^ 2)) or math.huge
    )) or math.huge
    local nearestDist = math.min(targetDist, math.sqrt(nearestThreatSq))
    local report = (target and Internal.AssessThreat) and Internal.AssessThreat(record, target) or nil
    local pressure = report and (tonumber(report.pressureCount) or 0) >= 1
    if nearestDist >= preferredMin and not pressure then
        record.runtime.lastReloadKiteAt = now
        return false, nil
    end

    if threatX == nil or threatY == nil then
        threatX = target and tonumber(target.x) or nil
        threatY = target and tonumber(target.y) or nil
    end
    if threatX == nil or threatY == nil then return false, nil end

    local dx, dy = rx - threatX, ry - threatY
    local len = math.sqrt((dx * dx) + (dy * dy))
    if len < 0.001 then
        dx, dy = 1, 0
    else
        dx, dy = dx / len, dy / len
    end

    local lastAt = tonumber(record.runtime.lastReloadKiteAt) or (now - 100)
    local dt = math.max(0.05, math.min(0.25, (now - lastAt) / 1000))
    record.runtime.lastReloadKiteAt = now
    -- Brisk backpedal/kite speed so shooters open space while reloading against both zombies & hostile NPCs.
    local step = math.min(0.42, 2.25 * dt)

    local baseAngle = math.atan2(dy, dx)
    for i = 1, #RELOAD_KITE_ANGLES do
        local ang = baseAngle + RELOAD_KITE_ANGLES[i]
        local nx = rx + math.cos(ang) * step
        local ny = ry + math.sin(ang) * step
        if canStepTo(zombie, nx, ny, rz) then
            if type(zombie.setX) == "function" then zombie:setX(nx) end
            if type(zombie.setY) == "function" then zombie:setY(ny) end
            if type(zombie.setNextX) == "function" then zombie:setNextX(nx) end
            if type(zombie.setNextY) == "function" then zombie:setNextY(ny) end
            record.x = nx
            record.y = ny
            record.runtime.reloadKiteActiveUntil = now + 260
            record.runtime.backingOutUntil = now + 260
            if type(zombie.faceLocationF) == "function" then
                pcall(zombie.faceLocationF, zombie, threatX, threatY)
            end
            return true, "reloading_kiting"
        end
    end
    record.runtime.reloadKiteBlocked = true
    return false, "reload_kite_blocked"
end

return Tactics
