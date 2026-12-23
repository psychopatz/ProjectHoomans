-- Ground-target checks and melee formation approach points.

PNC = PNC or {}
PNC.CombatTactics = PNC.CombatTactics or {}

local Tactics = PNC.CombatTactics
Tactics.Internal = Tactics.Internal or {}

local Internal = Tactics.Internal
local Const = PNC.Const
local Perception = PNC.Perception
local Spatial = PNC.SpatialIndex
local TraversalQuery = PNC.TraversalQuery

local MELEE_SLOT_ANGLE_OFFSETS = {
    0,
    math.pi / 4,
    -math.pi / 4,
    math.pi / 2,
    -math.pi / 2,
    3 * math.pi / 4,
    -3 * math.pi / 4,
    math.pi,
}
local HARD_STEP_BLOCK_REASONS = {
    wall = true,
    window = true,
    door = true,
    fence = true,
    blocked_edge = true,
    unloaded = true,
    vehicle = true,
}
local ALLY_SLOT_CROWD_DIST_SQ = 0.65 * 0.65

local function targetObject(target)
    if not target then return nil end
    if target.kind == "zombie" then
        return Perception and Perception.FindZombieByID
            and Perception.FindZombieByID(target.zombieId) or nil
    end
    if target.kind == "player" then return target.player end
    return nil
end

function Tactics.IsGroundTarget(target)
    local object = targetObject(target)
    local Unarmed = PNC.CombatUnarmed
    return object ~= nil
        and Unarmed
        and Unarmed.IsGroundTarget
        and Unarmed.IsGroundTarget(object) == true
end

function Tactics.ShouldUseGroundFinisher(record, target)
    local report
    if not Tactics.IsGroundTarget(target) then
        return false, "target_not_grounded"
    end
    report = Internal.AssessThreat(record, target)
    local style = Tactics.GetCombatStyleProfile
        and Tactics.GetCombatStyleProfile(record) or nil
    local maxPressure = tonumber(Const.COMBAT_GROUND_FINISHER_MAX_PRESSURE) or 1
    if style and tonumber(style.groundFinishPressureMax) then
        maxPressure = math.max(maxPressure, tonumber(style.groundFinishPressureMax))
    end
    local obj = targetObject(target)
    local actionState = obj and obj.getActionStateName
        and string.lower(tostring(obj:getActionStateName() or "")) or ""
    if actionState == "climbfence" then
        -- Opportunistic fence-vault punish: vaulting zombies are vulnerable
        -- even with a second threat nearby.
        maxPressure = math.max(maxPressure, 2)
    end
    local standingPressure = tonumber(report and report.standingPressureCount)
    if standingPressure == nil then
        standingPressure = tonumber(report and report.pressureCount) or 0
    end
    if standingPressure > maxPressure then
        return false, "ground_finisher_unsafe"
    end
    return true, "ground_finisher_safe"
end

-- Zero-allocation opportunistic tag-team stomp & crawler finisher selector.
-- Scans the already-cached Perception zombie frame for knocked-down, prone,
-- crawling, or fence-vaulting zombies within 3.2 tiles when standing threats
-- are manageable (no standing zombie rushing inside 1.7 tiles).
function Tactics.FindOpportunisticGroundTarget(record, maxRange, maxStandingPressure)
    if not record or not Perception or type(Perception.GetZombieFrame) ~= "function" then
        return nil
    end
    local Unarmed = PNC.CombatUnarmed
    if not Unarmed or type(Unarmed.IsGroundTarget) ~= "function" then
        return nil
    end
    local searchRadius = tonumber(maxRange) or 3.2
    local frame = Perception.GetZombieFrame(record, math.max(searchRadius, 4.5))
    local entries = type(frame) == "table" and frame.entries or nil
    if type(entries) ~= "table" or #entries == 0 then
        return nil
    end
    local searchSq = searchRadius * searchRadius
    local rushSq = 1.7 * 1.7
    local pressureSq = (tonumber(Const.COMBAT_PRESSURE_RADIUS) or 3.0) ^ 2
    local pressureCap = tonumber(maxStandingPressure) or 1
    local rz = tonumber(record.z) or 0
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local isSuppressed = Perception.IsAssistTargetSuppressed
    local canOccupy = TraversalQuery and TraversalQuery.CanOccupy or nil

    local standingPressure = 0
    local bestEntry = nil
    local bestScore = math.huge
    local bestIsCrawler = false
    local limit = math.min(#entries, 24)
    for i = 1, limit do
        local entry = entries[i]
        local dSq = tonumber(entry and entry.distSq) or math.huge
        if dSq > math.max(searchSq, pressureSq) then break end
        local ez = tonumber(entry.z) or rz
        if math.abs(ez - rz) < 1 and entry.zombie ~= nil then
            local isDowned = Unarmed.IsGroundTarget(entry.zombie) == true
            if not isDowned then
                -- Never commit to a ground stomp while a standing zombie is
                -- right in our face (< 1.7 tiles).
                if dSq <= rushSq then
                    return nil
                end
                if dSq <= pressureSq then
                    standingPressure = standingPressure + 1
                    if standingPressure > pressureCap then
                        return nil
                    end
                end
            elseif dSq <= searchSq then
                local zId = entry.zombieId and tostring(entry.zombieId) or ""
                if zId ~= ""
                    and entry.x ~= nil and entry.y ~= nil
                    and (not isSuppressed or not isSuppressed(record, "zombie", zId, now))
                    and (not canOccupy or canOccupy(entry.x, entry.y, ez))
                then
                    local isCrawler = (entry.zombie.isCrawling and entry.zombie:isCrawling() == true)
                        or (entry.zombie.getVariableBoolean and entry.zombie:getVariableBoolean("bCrawling") == true)
                        or false
                    -- Prioritize crawlers (ankle-bite hazards) and closest downed targets.
                    local score = dSq - (isCrawler and 2.5 or 0)
                    if score < bestScore then
                        bestScore = score
                        bestEntry = entry
                        bestIsCrawler = isCrawler
                    end
                end
            end
        end
    end
    if not bestEntry then return nil end
    return {
        kind = "zombie",
        zombieId = bestEntry.zombieId,
        worldObject = bestEntry.zombie,
        x = bestEntry.x,
        y = bestEntry.y,
        z = bestEntry.z or rz,
        distSq = bestEntry.distSq,
        visible = bestEntry.visible ~= false,
        pivotReason = "tag_team_stomp",
        isCrawler = bestIsCrawler,
    }
end

function Tactics.ResolveMeleeApproach(record, dist)
    local state = Internal.EnsureRetreatState(record)
    local shouldApproach
    local preferredMode
    dist = tonumber(dist) or math.huge
    if not state then return false, Const.MELEE_RANGE, "walk" end
    if state.approachActive then
        if dist <= (Const.MELEE_RANGE - Const.COMBAT_KITE_MELEE_STOP_BUFFER) then
            state.approachActive = false
        end
    elseif dist > (Const.MELEE_RANGE + Const.COMBAT_KITE_MELEE_ENTER_BUFFER) then
        state.approachActive = true
    end
    shouldApproach = state.approachActive == true
    preferredMode = dist
        > (Const.MELEE_RANGE + Const.COMBAT_KITE_MELEE_HOLD_BUFFER)
        and "run" or "walk"
    return shouldApproach,
        tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
            or math.max(0.75, (tonumber(Const.MELEE_RANGE) or 1.3) - 0.35),
        preferredMode
end

local function isValidMeleeSlot(cx, cy, slotZ, tx, ty)
    local canOccupy = TraversalQuery and TraversalQuery.CanOccupy or nil
    local canStep = TraversalQuery and TraversalQuery.CanStep or nil
    local stepped
    local stepReason
    if canOccupy and not canOccupy(cx, cy, slotZ) then
        return false
    end
    if canStep then
        stepped, stepReason = canStep(cx, cy, slotZ, tx, ty, slotZ)
        if not stepped and HARD_STEP_BLOCK_REASONS[stepReason] then
            return false
        end
    end
    return true
end

local function countNearbySlotAllies(record, target, candidates, cx, cy)
    local crowded = 0
    local other
    local ox
    local oy
    local dx
    local dy
    local j
    for j = 1, #candidates do
        other = candidates[j]
        if Internal.IsProtectedNPC(record, other, target)
            and math.abs((tonumber(other.z) or record.z) - record.z) < 1
        then
            ox = tonumber(other.x)
            oy = tonumber(other.y)
            if ox and oy then
                dx = ox - cx
                dy = oy - cy
                if ((dx * dx) + (dy * dy)) < ALLY_SLOT_CROWD_DIST_SQ then
                    crowded = crowded + 1
                end
            end
        end
    end
    return crowded
end

function Tactics.GetMeleeApproachPoint(record, target)
    local candidates
    local other
    local allyCount = 0
    local baseAngle
    local radius
    local slotZ
    local bestX
    local bestY
    local bestCrowded
    local i
    if not record or not target or not Spatial or not Spatial.QueryNPCs
        or tonumber(target.x) == nil or tonumber(target.y) == nil
    then
        return target and target.x, target and target.y, false
    end
    candidates = Spatial.QueryNPCs(
        target.x, target.y,
        tonumber(Const.COMBAT_FORMATION_QUERY_RADIUS) or 2.4
    )
    for i = 1, #candidates do
        other = candidates[i]
        if Internal.IsProtectedNPC(record, other, target)
            and math.abs((tonumber(other.z) or record.z) - record.z) < 1
        then
            allyCount = allyCount + 1
        end
    end
    if allyCount <= 0 then return target.x, target.y, false end
    baseAngle = Internal.StableDirection(record.id)
    radius = tonumber(Const.COMBAT_FORMATION_SLOT_RADIUS) or 1.05
    slotZ = target.z or record.z
    for i = 1, #MELEE_SLOT_ANGLE_OFFSETS do
        local angle = baseAngle + MELEE_SLOT_ANGLE_OFFSETS[i]
        local cx = target.x + math.cos(angle) * radius
        local cy = target.y + math.sin(angle) * radius
        if isValidMeleeSlot(cx, cy, slotZ, target.x, target.y) then
            local crowded = countNearbySlotAllies(
                record, target, candidates, cx, cy
            )
            if crowded == 0 then
                return cx, cy, true
            end
            if bestCrowded == nil or crowded < bestCrowded then
                bestX, bestY, bestCrowded = cx, cy, crowded
            end
        end
    end
    if bestX ~= nil then
        return bestX, bestY, true
    end
    return target.x, target.y, false
end

local ALLY_DISTRESS_ZOMBIE_RAD_SQ = 2.6 * 2.6
local _allyTargetCounts = {}
local _distressedAlliesX = {}
local _distressedAlliesY = {}

local function isAllyInDistress(other)
    if type(other) ~= "table" or other.alive == false then return false end
    if other.health and other.health.state == "incapacitated" then return true end
    local rt = other.runtime
    if type(rt) ~= "table" then return false end
    if rt.selfTreatment and rt.selfTreatment.phase == "bandaging" then return true end
    if rt.combatRetreat and rt.combatRetreat.lowStaminaPhase == "recover" then return true end
    if rt.combatTactical and (tonumber(rt.combatTactical.surrounded) or 0) >= 2 then return true end
    return false
end

-- Zero-allocation tactical zombie target selector reusing the already-cached
-- Perception zombie frame + SpatialIndex.QueryNPCs. Scores reachable perimeter
-- zombies by: (1) low crowd density, (2) ally-in-distress peel priority
-- (weighted by personality loyalty/style), and (3) anti-dogpile target spread.
function Tactics.FindIsolatedPerimeterZombie(record, currentTarget, maxCrowd, maxRange)
    if not record or not Perception or type(Perception.GetZombieFrame) ~= "function" then
        return nil
    end
    local searchRadius = tonumber(maxRange) or 10.0
    local frame = Perception.GetZombieFrame(record, searchRadius)
    local entries = type(frame) == "table" and frame.entries or nil
    if type(entries) ~= "table" or #entries == 0 then
        return nil
    end
    local crowdRad = tonumber(Const.COMBAT_TARGET_CROWD_RADIUS) or 2.2
    local crowdRadSq = crowdRad * crowdRad
    local crowdLimit = tonumber(maxCrowd) or tonumber(Const.COMBAT_TARGET_CROWD_COUNT) or 3
    local maxRangeSq = searchRadius * searchRadius
    local curId = currentTarget and tostring(currentTarget.zombieId or "") or ""
    local rz = tonumber(record.z) or 0
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local isSuppressed = Perception.IsAssistTargetSuppressed
    local canOccupy = TraversalQuery and TraversalQuery.CanOccupy or nil
    local style = Tactics.GetCombatStyleProfile
        and Tactics.GetCombatStyleProfile(record, now) or nil
    local allyPeelBonus = tonumber(style and style.allyPeelBonus) or 1.25

    -- Collect nearby allies' current targets (anti-dogpile) and distressed
    -- ally positions (ally-peel priority) using reusable module scratch.
    for k in pairs(_allyTargetCounts) do _allyTargetCounts[k] = nil end
    local distressedCount = 0
    if Spatial and type(Spatial.QueryNPCs) == "function" then
        local nearbyAllies = Spatial.QueryNPCs(record.x, record.y, searchRadius)
        if type(nearbyAllies) == "table" then
            for aIdx = 1, #nearbyAllies do
                local ally = nearbyAllies[aIdx]
                if Internal.IsProtectedNPC(record, ally, currentTarget)
                    and math.abs((tonumber(ally.z) or rz) - rz) < 1
                then
                    local aTarget = ally.runtime and ally.runtime.target or nil
                    if type(aTarget) == "table" and aTarget.kind == "zombie" and aTarget.zombieId ~= nil then
                        local tid = tostring(aTarget.zombieId)
                        _allyTargetCounts[tid] = (_allyTargetCounts[tid] or 0) + 1
                    end
                    if isAllyInDistress(ally) and ally.x ~= nil and ally.y ~= nil then
                        distressedCount = distressedCount + 1
                        _distressedAlliesX[distressedCount] = tonumber(ally.x)
                        _distressedAlliesY[distressedCount] = tonumber(ally.y)
                    end
                end
            end
        end
    end

    local bestEntry = nil
    local bestScore = math.huge
    local bestCrowd = crowdLimit
    local bestPivotReason = "straggler_pivot"
    local limit = math.min(#entries, 24)
    for i = 1, limit do
        local entry = entries[i]
        local dSq = tonumber(entry and entry.distSq) or math.huge
        if dSq > maxRangeSq then break end
        local zId = entry.zombieId and tostring(entry.zombieId) or ""
        local ez = tonumber(entry.z) or rz
        if zId ~= "" and zId ~= curId
            and math.abs(ez - rz) < 1
            and entry.x ~= nil and entry.y ~= nil
            and (not isSuppressed or not isSuppressed(record, "zombie", zId, now))
            and (not canOccupy or canOccupy(entry.x, entry.y, ez))
        then
            local ex = tonumber(entry.x)
            local ey = tonumber(entry.y)
            local crowd = 1
            for j = 1, limit do
                if j ~= i then
                    local other = entries[j]
                    if other and other.x ~= nil and other.y ~= nil
                        and math.abs((tonumber(other.z) or rz) - ez) < 1
                    then
                        local dx = ex - tonumber(other.x)
                        local dy = ey - tonumber(other.y)
                        if ((dx * dx) + (dy * dy)) <= crowdRadSq then
                            crowd = crowd + 1
                            if crowd >= crowdLimit then break end
                        end
                    end
                end
            end
            local threateningDistressedAlly = false
            for dIdx = 1, distressedCount do
                local adx = ex - _distressedAlliesX[dIdx]
                local ady = ey - _distressedAlliesY[dIdx]
                if ((adx * adx) + (ady * ady)) <= ALLY_DISTRESS_ZOMBIE_RAD_SQ then
                    threateningDistressedAlly = true
                    break
                end
            end
            if crowd < crowdLimit or (threateningDistressedAlly and crowd <= crowdLimit) then
                local dogpileCount = _allyTargetCounts[zId] or 0
                local dogpilePenalty = dogpileCount >= 2 and (dogpileCount * 7.5) or 0
                local peelPull = threateningDistressedAlly and (14.0 * allyPeelBonus) or 0
                local score = (crowd * 12.0) + dSq + dogpilePenalty - peelPull
                if score < bestScore then
                    bestScore = score
                    bestEntry = entry
                    bestCrowd = crowd
                    bestPivotReason = threateningDistressedAlly and "ally_peel" or "straggler_pivot"
                end
            end
        end
    end
    if not bestEntry then return nil end
    return {
        kind = "zombie",
        zombieId = bestEntry.zombieId,
        worldObject = bestEntry.zombie,
        x = bestEntry.x,
        y = bestEntry.y,
        z = bestEntry.z or rz,
        distSq = bestEntry.distSq,
        visible = bestEntry.visible ~= false,
        pivotReason = bestPivotReason,
        pivotCrowd = bestCrowd,
    }
end

-- Leading-edge straggler selector for emergent herd-thinning.
-- Reuses the already-cached Perception zombie frame (zero extra spatial queries)
-- and requires BOTH low local cluster density (<= 2 within 2.2 tiles) AND
-- trailing-pack separation (<= 1 other zombie within 2.6 tiles behind the
-- candidate along the NPC -> zombie axis) so turning to kill the straggler
-- never walks straight into the main horde behind its shoulders.
function Tactics.FindSeparatedLeadStraggler(record, currentTarget, maxCrowd, maxRange)
    if not record or not Perception or type(Perception.GetZombieFrame) ~= "function" then
        return nil
    end
    local searchRadius = tonumber(maxRange) or 9.0
    local frame = Perception.GetZombieFrame(record, searchRadius)
    local entries = type(frame) == "table" and frame.entries or nil
    if type(entries) ~= "table" or #entries == 0 then
        return nil
    end
    local crowdRadSq = (tonumber(Const.COMBAT_TARGET_CROWD_RADIUS) or 2.2) ^ 2
    local trailRadSq = 2.6 * 2.6
    local localMax = math.min(2, math.max(1, (tonumber(maxCrowd) or 3) - 1))
    local maxRangeSq = searchRadius * searchRadius
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local rz = tonumber(record.z) or 0
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    local isSuppressed = Perception.IsAssistTargetSuppressed
    local canOccupy = TraversalQuery and TraversalQuery.CanOccupy or nil

    local bestEntry = nil
    local bestScore = math.huge
    local bestCrowd = localMax
    local bestTrailing = 0
    local limit = math.min(#entries, 24)
    for i = 1, limit do
        local entry = entries[i]
        local dSq = tonumber(entry and entry.distSq) or math.huge
        if dSq > maxRangeSq then break end
        local zId = entry.zombieId and tostring(entry.zombieId) or ""
        local ez = tonumber(entry.z) or rz
        if zId ~= ""
            and math.abs(ez - rz) < 1
            and entry.x ~= nil and entry.y ~= nil
            and (not isSuppressed or not isSuppressed(record, "zombie", zId, now))
            and (not canOccupy or canOccupy(entry.x, entry.y, ez))
        then
            local ex = tonumber(entry.x)
            local ey = tonumber(entry.y)
            local toX = ex - rx
            local toY = ey - ry
            local toLen = math.sqrt((toX * toX) + (toY * toY))
            local dirX = toLen > 0.001 and (toX / toLen) or 1
            local dirY = toLen > 0.001 and (toY / toLen) or 0

            local crowd = 1
            local trailingBehind = 0
            local crowdedOut = false
            for j = 1, limit do
                if j ~= i then
                    local other = entries[j]
                    if other and other.x ~= nil and other.y ~= nil
                        and math.abs((tonumber(other.z) or rz) - ez) < 1
                    then
                        local odx = tonumber(other.x) - ex
                        local ody = tonumber(other.y) - ey
                        local odSq = (odx * odx) + (ody * ody)
                        if odSq <= crowdRadSq then
                            crowd = crowd + 1
                            if crowd > localMax then
                                crowdedOut = true
                                break
                            end
                        end
                        if odSq <= trailRadSq then
                            local proj = (odx * dirX) + (ody * dirY)
                            if proj >= -0.2 then
                                trailingBehind = trailingBehind + 1
                                if trailingBehind > 1 then
                                    crowdedOut = true
                                    break
                                end
                            end
                        end
                    end
                end
            end
            if not crowdedOut then
                local score = (crowd * 10.0) + (trailingBehind * 8.0) + dSq
                if score < bestScore then
                    bestScore = score
                    bestEntry = entry
                    bestCrowd = crowd
                    bestTrailing = trailingBehind
                end
            end
        end
    end
    if not bestEntry then return nil end
    return {
        kind = "zombie",
        zombieId = bestEntry.zombieId,
        worldObject = bestEntry.zombie,
        x = bestEntry.x,
        y = bestEntry.y,
        z = bestEntry.z or rz,
        distSq = bestEntry.distSq,
        visible = bestEntry.visible ~= false,
        pivotReason = "herd_thin_straggler",
        pivotCrowd = bestCrowd,
        trailingBehind = bestTrailing,
    }
end

Tactics.FindBestTacticalZombieTarget = Tactics.FindIsolatedPerimeterZombie

return Tactics
