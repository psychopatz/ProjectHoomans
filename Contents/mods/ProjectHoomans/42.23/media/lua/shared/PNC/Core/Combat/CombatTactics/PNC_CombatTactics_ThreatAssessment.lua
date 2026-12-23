-- Spatial threat assessment and deterministic tactical geometry helpers.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Core = PNC.Core
local Const = PNC.Const
local Perception = PNC.Perception
local Stamina = PNC.Stamina
local Relationships = PNC.Relationships
local MAX_THREAT_POINTS = 12

local function isHostileNPC(record, other, target)
    if not other
        or other == record
        or other.alive == false
        or (other.health and other.health.state == "incapacitated")
    then
        return false
    end
    if target and target.kind == "npc"
        and tostring(other.id or "") == tostring(target.id or "")
    then
        return true
    end
    local policy = PNC.ConflictPolicy
    if policy and type(policy.CanAttack) == "function" then
        return policy.CanAttack(record, other) == true
    end
    if Relationships and type(Relationships.AreNPCsEnemies) == "function" then
        return Relationships.AreNPCsEnemies(record, other) == true
    end
    return false
end

local function appendThreatPoint(report, px, py)
    local count = (tonumber(report.threatPointCount) or 0) + 1
    if count > MAX_THREAT_POINTS then
        return
    end
    report.threatPointsX[count] = px
    report.threatPointsY[count] = py
    report.threatPointCount = count
end

function Internal.CountZombiesNearPoint(x, y, z, radius, cacheKey)
    local zombies
    local count = 0
    local i
    local zombie
    local distSq
    local radiusSq = (tonumber(radius) or 0) ^ 2
    if not Perception or not Perception.GetZombieCandidatesAt then
        return 0
    end
    zombies = Perception.GetZombieCandidatesAt(
        x,
        y,
        z,
        tonumber(radius) or 0,
        "combat-point:" .. tostring(cacheKey or "default"),
        tonumber(Const.PERCEPTION_CANDIDATE_CACHE_MS) or 250,
        2,
        Core.Now()
    )
    for i = 1, #zombies do
        zombie = zombies[i]
        if zombie and (not zombie:isDead()) and (not Core.IsManagedNPCBody(zombie)) and math.abs(zombie:getZ() - z) < 1 then
            distSq = Core.DistanceSq(x, y, zombie:getX(), zombie:getY())
            if distSq <= radiusSq then
                count = count + 1
            end
        end
    end
    return count
end

function Internal.CountVisibleZombies(record, radius)
    if Perception and Perception.CountVisibleZombiesInFrame then
        return Perception.CountVisibleZombiesInFrame(record, radius)
    end
    if Perception and Perception.GetVisibleZombieEntries then
        local entries = Perception.GetVisibleZombieEntries(record, radius)
        return #entries
    end
    return Perception and Perception.CountEnemyZombies
        and Perception.CountEnemyZombies(record, radius) or 0
end

-- Count the physical frame entries here so threat pressure remains grounded
-- in actual unmanaged zombies rather than the saved presentation policy.
function Internal.CountWorldZombies(record, radius)
    if Perception and Perception.CountZombiesInFrame then
        return Perception.CountZombiesInFrame(record, radius)
    end
    if Perception and Perception.GetZombieCandidatesAt then
        return Internal.CountZombiesNearPoint(
            record.x,
            record.y,
            record.z,
            radius,
            "world:" .. tostring(record.id or record)
        )
    end
    return Perception and Perception.CountEnemyZombies
        and Perception.CountEnemyZombies(record, radius) or 0
end

function Internal.AssessThreat(record, target)
    local now = Core.Now()
    local staminaRatio = Stamina and Stamina.GetRatio and Stamina.GetRatio(record) or 1
    local staminaCurrent = tonumber(
        record and record.stamina and record.stamina.current
    ) or 100
    local runtime = record and record.runtime or {}
    local cached = runtime.combatThreatAssessment
    local targetKey = target and (
        tostring(target.kind or "") .. ":"
        .. tostring(target.id or target.zombieId or target.onlineID or "")
    ) or "none"
    local targetCrowdCount = 0
    local worldSurroundedCount
    local worldPressureCount
    local worldHordeCount
    local standingWorldSurrounded = 0
    local standingWorldPressure = 0
    local standingWorldHorde = 0
    local groundedNearbyCount = 0
    local report
    if cached
        and cached.targetKey == targetKey
        and cached.x ~= nil
        and cached.y ~= nil
        and now < (tonumber(cached.expiresAt) or 0)
        and Core.DistanceSq(
            tonumber(cached.x) or record.x,
            tonumber(cached.y) or record.y,
            record.x,
            record.y
        ) <= 0.16
        and (
            not target
            or cached.targetX == nil
            or Core.DistanceSq(
                tonumber(cached.targetX) or target.x,
                tonumber(cached.targetY) or target.y,
                target.x,
                target.y
            ) <= 0.16
        )
    then
        return cached
    end
    if target and target.kind == "zombie" then
        targetCrowdCount = Internal.CountZombiesNearPoint(
            target.x,
            target.y,
            target.z or record.z,
            Const.COMBAT_TARGET_CROWD_RADIUS,
            target.zombieId or target.id or targetKey
        )
    end
    local surroundRad = tonumber(Const.COMBAT_SURROUND_RADIUS) or 1.8
    local pressureRad = tonumber(Const.COMBAT_PRESSURE_RADIUS) or 3.0
    local hordeRad = tonumber(Const.COMBAT_HORDE_RADIUS) or 5.5
    local visiblePressureCount = 0
    local visibleHordeCount = 0
    local maxRad = math.max(surroundRad, pressureRad, hordeRad)
    local sSq = surroundRad * surroundRad
    local pSq = pressureRad * pressureRad
    local hSq = hordeRad * hordeRad
    local maxSq = maxRad * maxRad
    -- Reuse cached report table in-place to avoid per-tick garbage in hot combat loops.
    report = type(cached) == "table" and cached or {}
    report.threatPointsX = report.threatPointsX or {}
    report.threatPointsY = report.threatPointsY or {}
    report.threatPointCount = 0
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local rz = tonumber(record.z) or 0
    local frame = Perception and type(Perception.GetZombieFrame) == "function"
        and Perception.GetZombieFrame(record, maxRad) or nil
    local isGroundTargetFn = PNC.CombatUnarmed and PNC.CombatUnarmed.IsGroundTarget or nil
    if type(frame) == "table" and type(frame.entries) == "table" then
        worldSurroundedCount = 0
        worldPressureCount = 0
        worldHordeCount = 0
        local entries = frame.entries
        for i = 1, #entries do
            local entry = entries[i]
            local dSq = tonumber(entry and entry.distSq) or math.huge
            if dSq > maxSq then
                break
            end
            local isDowned = isGroundTargetFn ~= nil
                and entry.zombie ~= nil
                and isGroundTargetFn(entry.zombie) == true
            if dSq <= hSq then
                worldHordeCount = worldHordeCount + 1
                if not isDowned then
                    standingWorldHorde = standingWorldHorde + 1
                end
                if entry.x ~= nil and entry.y ~= nil then
                    appendThreatPoint(report, tonumber(entry.x), tonumber(entry.y))
                end
            end
            if dSq <= pSq then
                worldPressureCount = worldPressureCount + 1
                if isDowned then
                    groundedNearbyCount = groundedNearbyCount + 1
                else
                    standingWorldPressure = standingWorldPressure + 1
                end
            end
            if dSq <= sSq then
                worldSurroundedCount = worldSurroundedCount + 1
                if not isDowned then
                    standingWorldSurrounded = standingWorldSurrounded + 1
                end
            end
        end
        -- Only run visible counts when physical zombies actually exist in horde radius.
        if worldHordeCount > 0 then
            if type(Perception.GetVisibleZombieEntries) == "function" then
                local visEntries = Perception.GetVisibleZombieEntries(record, hordeRad) or {}
                for i = 1, #visEntries do
                    local dSq = tonumber(visEntries[i] and visEntries[i].distSq) or math.huge
                    if dSq <= hSq then
                        visibleHordeCount = visibleHordeCount + 1
                        if dSq <= pSq then
                            visiblePressureCount = visiblePressureCount + 1
                        end
                    end
                end
            else
                visiblePressureCount = Internal.CountVisibleZombies(record, pressureRad)
                visibleHordeCount = Internal.CountVisibleZombies(record, hordeRad)
            end
        end
    else
        worldSurroundedCount = Internal.CountWorldZombies(record, surroundRad)
        worldPressureCount = Internal.CountWorldZombies(record, pressureRad)
        worldHordeCount = Internal.CountWorldZombies(record, hordeRad)
        standingWorldSurrounded = worldSurroundedCount
        standingWorldPressure = worldPressureCount
        standingWorldHorde = worldHordeCount
        if worldHordeCount > 0 or worldPressureCount > 0 then
            visiblePressureCount = Internal.CountVisibleZombies(record, pressureRad)
            visibleHordeCount = Internal.CountVisibleZombies(record, hordeRad)
        end
    end

    -- Unified human threat counting (hostile NPCs + hostile player) within the
    -- same 200ms cached window so NPC-NPC and Player-NPC fights share identical
    -- surround/pressure/centroid awareness at near-zero marginal cost.
    local humanSurroundedCount = 0
    local humanPressureCount = 0
    local humanHordeCount = 0
    local spatial = PNC.SpatialIndex
    if spatial and type(spatial.QueryNPCs) == "function" then
        local nearbyNPCs = spatial.QueryNPCs(rx, ry, maxRad)
        if type(nearbyNPCs) == "table" then
            for i = 1, #nearbyNPCs do
                local other = nearbyNPCs[i]
                if isHostileNPC(record, other, target)
                    and math.abs((tonumber(other.z) or rz) - rz) < 1
                then
                    local ox = tonumber(other.x)
                    local oy = tonumber(other.y)
                    if ox ~= nil and oy ~= nil then
                        local dSq = Core.DistanceSq(rx, ry, ox, oy)
                        if dSq <= hSq then
                            humanHordeCount = humanHordeCount + 1
                            appendThreatPoint(report, ox, oy)
                            if dSq <= pSq then
                                humanPressureCount = humanPressureCount + 1
                                if dSq <= sSq then
                                    humanSurroundedCount = humanSurroundedCount + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if target and target.kind == "player"
        and target.x ~= nil and target.y ~= nil
        and math.abs((tonumber(target.z) or rz) - rz) < 1
    then
        local tx = tonumber(target.x)
        local ty = tonumber(target.y)
        local dSq = tonumber(target.distSq) or Core.DistanceSq(rx, ry, tx, ty)
        if dSq <= hSq then
            humanHordeCount = humanHordeCount + 1
            appendThreatPoint(report, tx, ty)
            if dSq <= pSq then
                humanPressureCount = humanPressureCount + 1
                if dSq <= sSq then
                    humanSurroundedCount = humanSurroundedCount + 1
                end
            end
        end
    end

    report.targetKey = targetKey
    report.x = rx
    report.y = ry
    report.targetX = target and target.x or nil
    report.targetY = target and target.y or nil
    report.staminaRatio = staminaRatio
    report.staminaCurrent = staminaCurrent
    report.retreating = runtime.retreatMode == true
    report.worldSurroundedCount = worldSurroundedCount
    report.worldPressureCount = worldPressureCount
    report.worldHordeCount = worldHordeCount
    report.humanSurroundedCount = humanSurroundedCount
    report.humanPressureCount = humanPressureCount
    report.humanHordeCount = humanHordeCount
    report.surroundedCount = worldSurroundedCount + humanSurroundedCount
    report.pressureCount = worldPressureCount + humanPressureCount
    report.hordeCount = worldHordeCount + humanHordeCount
    report.standingSurroundedCount = standingWorldSurrounded + humanSurroundedCount
    report.standingPressureCount = standingWorldPressure + humanPressureCount
    report.standingHordeCount = standingWorldHorde + humanHordeCount
    report.groundedNearbyCount = groundedNearbyCount
    report.visiblePressureCount = visiblePressureCount + humanPressureCount
    report.visibleHordeCount = visibleHordeCount + humanHordeCount
    report.targetCrowdCount = targetCrowdCount
    report.expiresAt = now + (tonumber(Const.COMBAT_TACTICAL_DIAGNOSTIC_MS) or 200)
    runtime.combatThreatAssessment = report
    local tactical = type(runtime.combatTactical) == "table" and runtime.combatTactical or {}
    tactical.surrounded = report.surroundedCount
    tactical.pressure = report.pressureCount
    tactical.standingPressure = report.standingPressureCount
    tactical.groundedNearby = report.groundedNearbyCount
    tactical.visiblePressure = report.visiblePressureCount
    tactical.horde = report.hordeCount
    tactical.visibleHorde = report.visibleHordeCount
    tactical.humanPressure = humanPressureCount
    tactical.targetCrowd = report.targetCrowdCount
    tactical.stamina = report.staminaRatio
    tactical.staminaCurrent = report.staminaCurrent
    tactical.assessedAt = now
    runtime.combatTactical = tactical
    return report
end

function Tactics.BuildUnifiedThreatCentroid(record, target, radius)
    local runtime = record and record.runtime or nil
    local report = runtime and runtime.combatThreatAssessment or nil
    local rx = tonumber(record and record.x) or 0
    local ry = tonumber(record and record.y) or 0
    local maxSq = (tonumber(radius) or tonumber(Const.COMBAT_HORDE_RADIUS) or 5.5) ^ 2
    if type(report) == "table" and (tonumber(report.threatPointCount) or 0) > 0 then
        local xs = report.threatPointsX
        local ys = report.threatPointsY
        local count = 0
        local sumX = 0
        local sumY = 0
        for i = 1, report.threatPointCount do
            local px = xs[i]
            local py = ys[i]
            if px ~= nil and py ~= nil and Core.DistanceSq(rx, ry, px, py) <= maxSq then
                sumX = sumX + px
                sumY = sumY + py
                count = count + 1
            end
        end
        if count > 0 then
            return sumX / count, sumY / count, count
        end
    end
    local cx, cy, zCount = Tactics.BuildZombieThreatCentroid(record, radius)
    if cx ~= nil and cy ~= nil and zCount > 0 then
        if target and target.kind ~= "zombie" and target.x ~= nil and target.y ~= nil then
            return (cx * zCount + target.x) / (zCount + 1),
                (cy * zCount + target.y) / (zCount + 1),
                zCount + 1
        end
        return cx, cy, zCount
    end
    if target and target.x ~= nil and target.y ~= nil then
        return tonumber(target.x), tonumber(target.y), 1
    end
    return nil, nil, 0
end
Internal.BuildUnifiedThreatCentroid = Tactics.BuildUnifiedThreatCentroid

function Tactics.BuildZombieThreatCentroid(record, radius)
    local zombies
    local zombie
    local count = 0
    local sumX = 0
    local sumY = 0
    local i
    if not record or not Perception
        or not Perception.GetZombieCandidatesAt
    then
        return nil, nil, 0
    end
    zombies = Perception.GetZombieCandidatesAt(
        record.x,
        record.y,
        record.z,
        tonumber(radius) or 0,
        "combat-centroid:" .. tostring(record.id or record),
        tonumber(Const.PERCEPTION_CANDIDATE_CACHE_MS) or 100,
        0,
        Core.Now()
    )
    for i = 1, #zombies do
        zombie = zombies[i]
        if zombie
            and (not zombie:isDead())
            and (not Core.IsManagedNPCBody(zombie))
            and math.abs(zombie:getZ() - record.z) < 1
        then
            count = count + 1
            sumX = sumX + zombie:getX()
            sumY = sumY + zombie:getY()
        end
    end
    if count <= 0 then return nil, nil, 0 end
    return sumX / count, sumY / count, count
end
Internal.BuildZombieThreatCentroid = Tactics.BuildZombieThreatCentroid

function Internal.StableDirection(id)
    local value = tostring(id or "")
    local hash = 0
    local i
    for i = 1, #value do
        hash = (hash * 33 + string.byte(value, i)) % 360
    end
    return (hash / 360) * math.pi * 2
end

function Internal.PointNearSegment(px, py, ax, ay, bx, by, corridor)
    local vx = bx - ax
    local vy = by - ay
    local lengthSq = (vx * vx) + (vy * vy)
    local projection
    local closestX
    local closestY
    if lengthSq <= 0.001 then return false end
    projection = (((px - ax) * vx) + ((py - ay) * vy)) / lengthSq
    if projection <= 0.06 or projection >= 0.98 then return false end
    closestX = ax + (vx * projection)
    closestY = ay + (vy * projection)
    return Core.DistanceSq(px, py, closestX, closestY)
        <= corridor * corridor
end

function Internal.IsProtectedNPC(record, other, target)
    if not other
        or other == record
        or other.alive == false
        or tostring(other.id or "") == tostring(target and target.id or "")
    then
        return false
    end
    if Relationships and Relationships.AreNPCsEnemies then
        return not Relationships.AreNPCsEnemies(record, other)
    end
    return tostring(other.tacticalClass or "") == tostring(record.tacticalClass or "")
end

function Tactics.InstallProfilerWrappers(wrap)
    if type(wrap) ~= "function" then return end
    wrap(Internal, "AssessThreat",
        "ProjectHoomans.Server.Update.NPC.Combat.ThreatAssessment")
    wrap(Internal, "BuildZombieThreatCentroid",
        "ProjectHoomans.Server.Update.NPC.Combat.ThreatCentroid")
end

return Tactics
