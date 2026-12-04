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
    local frame = Perception and type(Perception.GetZombieFrame) == "function"
        and Perception.GetZombieFrame(record, maxRad) or nil
    if type(frame) == "table" and type(frame.entries) == "table" then
        local sSq = surroundRad * surroundRad
        local pSq = pressureRad * pressureRad
        local hSq = hordeRad * hordeRad
        local maxSq = maxRad * maxRad
        worldSurroundedCount = 0
        worldPressureCount = 0
        worldHordeCount = 0
        local entries = frame.entries
        for i = 1, #entries do
            local dSq = tonumber(entries[i] and entries[i].distSq) or math.huge
            if dSq > maxSq then
                break
            end
            if dSq <= hSq then worldHordeCount = worldHordeCount + 1 end
            if dSq <= pSq then worldPressureCount = worldPressureCount + 1 end
            if dSq <= sSq then worldSurroundedCount = worldSurroundedCount + 1 end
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
        if worldHordeCount > 0 or worldPressureCount > 0 then
            visiblePressureCount = Internal.CountVisibleZombies(record, pressureRad)
            visibleHordeCount = Internal.CountVisibleZombies(record, hordeRad)
        end
    end
    report = {
        targetKey = targetKey,
        x = record.x,
        y = record.y,
        targetX = target and target.x or nil,
        targetY = target and target.y or nil,
        staminaRatio = staminaRatio,
        staminaCurrent = staminaCurrent,
        retreating = runtime.retreatMode == true,
        surroundedCount = worldSurroundedCount,
        pressureCount = worldPressureCount,
        hordeCount = worldHordeCount,
        visiblePressureCount = visiblePressureCount,
        visibleHordeCount = visibleHordeCount,
        targetCrowdCount = targetCrowdCount,
        expiresAt = now + (tonumber(Const.COMBAT_TACTICAL_DIAGNOSTIC_MS) or 200),
    }
    runtime.combatThreatAssessment = report
    runtime.combatTactical = {
        surrounded = report.surroundedCount,
        pressure = report.pressureCount,
        visiblePressure = report.visiblePressureCount,
        horde = report.hordeCount,
        visibleHorde = report.visibleHordeCount,
        targetCrowd = report.targetCrowdCount,
        stamina = report.staminaRatio,
        staminaCurrent = report.staminaCurrent,
        assessedAt = now,
    }
    return report
end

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
