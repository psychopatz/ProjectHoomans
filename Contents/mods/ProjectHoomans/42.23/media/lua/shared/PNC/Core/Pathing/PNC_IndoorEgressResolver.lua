-- Tier 0 Indoor Egress Resolver (SP/MP identical).
-- Routes indoor NPCs whose destination is exterior or unloaded through stairs
-- (z ~= 0) and a cached exterior doorway (window fallback only when all doors
-- are locked/barricaded/refused) instead of wall-grinding.

PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

require "PNC/Core/Pathing/PNC_BuildingFeatureCache"
require "PNC/Core/Pathing/PNC_IndoorEgressResolver/PNC_IndoorEgressResolver_Queries"
require "PNC/Core/Pathing/PNC_IndoorEgressResolver/PNC_IndoorEgressResolver_Scanner"

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal
local TRAPPED_HOLD_MS = 10000
local DOOR_THRESHOLD_DIST_SQ = 1.25 * 1.25 -- 1.5625 (aligned at opening threshold)
local DOOR_EXIT_STRAIGHT_DIST_SQ = 4.5     -- straight-on indoor exit within ~2.1t
local DOOR_ENTRY_MAX_LATERAL = 0.85        -- must align with doorway before crossing in
local DOOR_EXIT_MAX_LATERAL = 0.65         -- straight-on tolerance for indoor exit

local function resolveUpperFloor(record, body, finalTarget, now)
    local plannerInt = PNC.EnginePathPlanner and PNC.EnginePathPlanner.Internal
    if plannerInt and type(plannerInt.ResolveFloorTransitionTarget) == "function" then
        local groundGoal = {
            x = finalTarget.x,
            y = finalTarget.y,
            z = 0,
            stopDistance = finalTarget.stopDistance,
            mode = finalTarget.mode,
        }
        local stairTarget, stairStage = plannerInt.ResolveFloorTransitionTarget(
            record, body, groundGoal, now
        )
        if stairStage == "stair_approach" or stairStage == "stair_traverse" then
            return {
                x = stairTarget.x,
                y = stairTarget.y,
                z = stairTarget.z,
                stopDistance = stairTarget.stopDistance or 1.0,
                mode = finalTarget.mode,
                steeringKind = "indoor_egress_stairs",
                stairStage = stairStage,
            }, stairStage
        end
    end
    record.runtime.indoorEgress = {
        trapped = true,
        trappedUntil = now + TRAPPED_HOLD_MS,
        reason = "trapped_upper_floor",
    }
    return nil, "trapped_upper_floor"
end

local function buildOpeningTarget(best, mode, rawX, rawY, finalTarget)
    local inX, inY = best.inX + 0.5, best.inY + 0.5
    local outX, outY = best.outX + 0.5, best.outY + 0.5
    local stageX = mode == "entry" and outX or inX
    local stageY = mode == "entry" and outY or inY
    local crossX = mode == "entry" and inX or outX
    local crossY = mode == "entry" and inY or outY
    local dx = rawX - stageX
    local dy = rawY - stageY
    local dSq = (dx * dx) + (dy * dy)
    -- Cardinal opening normal: perpendicular lateral offset catches angled
    -- approaches along a wall (where zombie A* cuts through a nearby window
    -- if switched to the opposite side of the wall prematurely).
    local nx = crossX - stageX
    local ny = crossY - stageY
    local lateral = math.abs((dx * ny) - (dy * nx))
    local approaching
    if mode == "entry" then
        approaching = (dSq > DOOR_THRESHOLD_DIST_SQ) or (lateral > DOOR_ENTRY_MAX_LATERAL)
    elseif best.kind == "door" then
        approaching = (dSq > DOOR_THRESHOLD_DIST_SQ)
            and not (dSq <= DOOR_EXIT_STRAIGHT_DIST_SQ and lateral <= DOOR_EXIT_MAX_LATERAL)
    else
        approaching = dSq > DOOR_EXIT_STRAIGHT_DIST_SQ
    end
    local steeringKind = (mode == "entry" and "indoor_entry_" or "indoor_egress_") .. best.kind
    return {
        x = approaching and stageX or crossX,
        y = approaching and stageY or crossY,
        z = 0,
        stopDistance = approaching and 0.65 or 0.9,
        allowOccupiedGoal = best.kind == "door",
        mode = finalTarget.mode,
        steeringKind = steeringKind,
        egressStage = approaching and "approach" or "cross",
        egressInX = best.inX,
        egressInY = best.inY,
        egressOutX = best.outX,
        egressOutY = best.outY,
        egressKind = best.kind,
    }, (mode == "entry" and "entry_" or "egress_") .. best.kind
end

local function buildingBoundsAround(cell, x, y, z)
    local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
    local sq = cell:getGridSquare(ix, iy, iz)
    local bldSq = sq and Resolver.IsIndoorSquare(sq) and sq or nil
    if not bldSq then
        local offsets = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for i = 1, 4 do
            local nSq = cell:getGridSquare(ix + offsets[i][1], iy + offsets[i][2], iz)
            if nSq and Resolver.IsIndoorSquare(nSq) then
                bldSq = nSq
                break
            end
        end
    end
    if not bldSq then return nil end
    local cacheKey = Internal.EnclosureKeyFor and Internal.EnclosureKeyFor(bldSq) or nil
    local fc = PNC.BuildingFeatureCache
    local cachedEntry = cacheKey and fc and fc.Internal and fc.Internal.BuildingsByKey
        and fc.Internal.BuildingsByKey[cacheKey] or nil
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    if cachedEntry and type(cachedEntry.rects) == "table" and #cachedEntry.rects > 0 then
        for i = 1, #cachedEntry.rects do
            local r = cachedEntry.rects[i]
            if r.minX < minX then minX = r.minX end
            if r.maxX > maxX then maxX = r.maxX end
            if r.minY < minY then minY = r.minY end
            if r.maxY > maxY then maxY = r.maxY end
        end
        return minX, maxX, minY, maxY
    end
    local bld = type(bldSq.getBuilding) == "function" and bldSq:getBuilding() or nil
    local def = bld and type(bld.getDef) == "function" and bld:getDef() or nil
    if def and type(def.getX) == "function" and type(def.getX2) == "function"
        and type(def.getY) == "function" and type(def.getY2) == "function"
    then
        return math.floor(tonumber(def:getX()) or ix),
            math.floor(tonumber(def:getX2()) or ix),
            math.floor(tonumber(def:getY()) or iy),
            math.floor(tonumber(def:getY2()) or iy)
    end
    return nil
end

-- O(1) window-collision detour resolver: breaks the zombie-A* window-grinding
-- loop when BlockVanillaPassage stops a shell from climbing an intact/suppressed
-- window during outdoor->outdoor or indoor->indoor movement.
function Resolver.ResolveWindowDetour(record, body, finalTarget, detourState, now)
    if not record or not body or type(finalTarget) ~= "table"
        or type(detourState) ~= "table"
    then
        return nil, "invalid_args"
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    if now >= (tonumber(detourState.expiresAt) or 0) then
        return nil, "detour_expired"
    end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, "no_cell"
    end
    local rawX = tonumber(body:getX()) or 0
    local rawY = tonumber(body:getY()) or 0
    local bz = math.floor(tonumber(body:getZ()) or 0)
    local tx = tonumber(finalTarget.x) or rawX
    local ty = tonumber(finalTarget.y) or rawY
    local tz = math.floor(tonumber(finalTarget.z) or bz)
    if bz ~= tz or bz ~= 0 then return nil, "different_floor" end

    -- Reuse an already-selected detour waypoint until the NPC reaches it.
    if detourState.detourX ~= nil and detourState.detourY ~= nil then
        local ddx = rawX - detourState.detourX
        local ddy = rawY - detourState.detourY
        if ((ddx * ddx) + (ddy * ddy)) <= (1.0 * 1.0) then
            return nil, "detour_arrived"
        end
        return {
            x = detourState.detourX,
            y = detourState.detourY,
            z = bz,
            stopDistance = 0.8,
            mode = finalTarget.mode,
            steeringKind = detourState.steeringKind or "building_perimeter_detour",
        }, detourState.steeringKind or "building_perimeter_detour"
    end

    local bodySq = cell:getGridSquare(math.floor(rawX), math.floor(rawY), bz)
    local goalSq = cell:getGridSquare(math.floor(tx), math.floor(ty), tz)
    if not bodySq or not goalSq then return nil, "unloaded" end
    local bodyIndoor = Resolver.IsIndoorSquare(bodySq)
    local goalIndoor = Resolver.IsIndoorSquare(goalSq)
    local wx = tonumber(detourState.x) or math.floor(rawX)
    local wy = tonumber(detourState.y) or math.floor(rawY)

    -- Case A: Outdoor -> Outdoor cutting across a building corner/window.
    -- Pick the best standable exterior corner from cached building bounds (O(1)).
    if not bodyIndoor and not goalIndoor then
        local minX, maxX, minY, maxY = buildingBoundsAround(cell, wx, wy, bz)
        if minX ~= nil then
            local corners = {
                { minX - 1, minY - 1 },
                { maxX + 1, minY - 1 },
                { minX - 1, maxY + 1 },
                { maxX + 1, maxY + 1 },
            }
            local bestX, bestY, bestScore = nil, nil, math.huge
            for i = 1, 4 do
                local cx, cy = corners[i][1], corners[i][2]
                local cSq = cell:getGridSquare(cx, cy, bz)
                if cSq and not Resolver.IsIndoorSquare(cSq)
                    and Internal.IsExteriorStandable(cSq)
                then
                    local wdx = (cx + 0.5) - (wx + 0.5)
                    local wdy = (cy + 0.5) - (wy + 0.5)
                    local bdx = (cx + 0.5) - rawX
                    local bdy = (cy + 0.5) - rawY
                    if ((wdx * wdx) + (wdy * wdy)) >= 2.0
                        and ((bdx * bdx) + (bdy * bdy)) >= 1.5
                    then
                        local score = math.sqrt((bdx * bdx) + (bdy * bdy))
                            + math.sqrt(((tx - (cx + 0.5)) ^ 2) + ((ty - (cy + 0.5)) ^ 2))
                        if score < bestScore then
                            bestScore = score
                            bestX, bestY = cx + 0.5, cy + 0.5
                        end
                    end
                end
            end
            if bestX ~= nil then
                detourState.detourX = bestX
                detourState.detourY = bestY
                detourState.steeringKind = "building_perimeter_detour"
                return {
                    x = bestX,
                    y = bestY,
                    z = bz,
                    stopDistance = 0.8,
                    mode = finalTarget.mode,
                    steeringKind = "building_perimeter_detour",
                }, "building_perimeter_detour"
            end
        end
    end

    -- Case B: Indoor -> Indoor same building trying to exit through a window.
    -- Step 2 tiles (or 1 tile fallback) inward away from the window wall toward the target.
    if bodyIndoor and goalIndoor and Internal.SameBuildingOrRegion(bodySq, goalSq) then
        local awayX = rawX - (wx + 0.5)
        local awayY = rawY - (wy + 0.5)
        local alen = math.sqrt((awayX * awayX) + (awayY * awayY))
        if alen < 0.01 then
            awayX = tx - rawX
            awayY = ty - rawY
            alen = math.sqrt((awayX * awayX) + (awayY * awayY))
        end
        if alen < 0.01 then
            awayX, awayY, alen = 1, 0, 1
        end
        local dirX, dirY = awayX / alen, awayY / alen
        local candidates = {
            { math.floor(rawX + dirX * 2), math.floor(rawY + dirY * 2) },
            { math.floor(rawX - dirY * 2), math.floor(rawY + dirX * 2) },
            { math.floor(rawX + dirY * 2), math.floor(rawY - dirX * 2) },
            { math.floor(rawX + dirX), math.floor(rawY + dirY) },
            { math.floor(rawX - dirY), math.floor(rawY + dirX) },
            { math.floor(rawX + dirY), math.floor(rawY - dirX) },
        }
        local bestX, bestY, bestScore = nil, nil, math.huge
        for i = 1, #candidates do
            local cx, cy = candidates[i][1], candidates[i][2]
            if cx ~= math.floor(rawX) or cy ~= math.floor(rawY) then
                local cSq = cell:getGridSquare(cx, cy, bz)
                if cSq and Resolver.IsIndoorSquare(cSq)
                    and Internal.SameBuildingOrRegion(bodySq, cSq)
                    and Internal.IsInteriorStandable(cSq)
                then
                    local score = ((tx - (cx + 0.5)) ^ 2) + ((ty - (cy + 0.5)) ^ 2)
                    if score < bestScore then
                        bestScore = score
                        bestX, bestY = cx + 0.5, cy + 0.5
                    end
                end
            end
        end
        if bestX ~= nil then
            detourState.detourX = bestX
            detourState.detourY = bestY
            detourState.steeringKind = "interior_window_detour"
            return {
                x = bestX,
                y = bestY,
                z = bz,
                stopDistance = 0.8,
                mode = finalTarget.mode,
                steeringKind = "interior_window_detour",
            }, "interior_window_detour"
        end
    end

    return nil, "no_detour_candidate"
end

local function resolveOutdoorEntry(record, body, cell, finalTarget, tx, ty, tz, bz, now)
    local tix, tiy = math.floor(tx), math.floor(ty)
    local targetSq = cell:getGridSquare(tix, tiy, tz)
    if not targetSq or not Resolver.IsIndoorSquare(targetSq) then
        Resolver.Clear(record)
        return nil, "outdoors"
    end
    local entrySq = (tz == 0) and targetSq or cell:getGridSquare(tix, tiy, 0)
    if not entrySq or not Resolver.IsIndoorSquare(entrySq) or bz ~= 0 then
        Resolver.Clear(record)
        return nil, "outdoors"
    end

    local cacheKey = Internal.EnclosureKeyFor(entrySq)
        or ("xy:" .. tostring(tix) .. ":" .. tostring(tiy))
    local exits, err = Internal.GetOrScanExits(cell, entrySq, tix, tiy, cacheKey, now)
    if not exits then
        return nil, err or "egress_scan_deferred"
    end

    local rawX = tonumber(body:getX()) or tix
    local rawY = tonumber(body:getY()) or tiy
    local best = Internal.SelectBestEntry(
        record, body, exits, rawX, rawY, tx, ty, now, entrySq, cacheKey
    )
    if not best then
        Resolver.Clear(record)
        return nil, "entry_no_usable_opening"
    end

    record.runtime = record.runtime or {}
    record.runtime.indoorEgress = {
        mode = "entry",
        inX = best.inX,
        inY = best.inY,
        outX = best.outX,
        outY = best.outY,
        z = 0,
        kind = best.kind,
        startedAt = now,
    }
    return buildOpeningTarget(best, "entry", rawX, rawY, finalTarget)
end

function Resolver.Resolve(record, body, finalTarget, now)
    if not record or not body or type(finalTarget) ~= "table" then
        return nil, "invalid_args"
    end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, "no_cell"
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local rawX = tonumber(body:getX()) or 0
    local rawY = tonumber(body:getY()) or 0
    local bx = math.floor(rawX)
    local by = math.floor(rawY)
    local bz = math.floor(tonumber(body:getZ()) or 0)
    local tx = tonumber(finalTarget.x) or bx
    local ty = tonumber(finalTarget.y) or by
    local tz = math.floor(tonumber(finalTarget.z) or bz)
    local bodySq = cell:getGridSquare(bx, by, bz)
    if not bodySq or not Resolver.IsIndoorSquare(bodySq) then
        return resolveOutdoorEntry(record, body, cell, finalTarget, tx, ty, tz, bz, now)
    end
    local targetSq = cell:getGridSquare(math.floor(tx), math.floor(ty), tz)
    if targetSq ~= nil and Resolver.IsIndoorSquare(targetSq)
        and Internal.SameBuildingOrRegion(bodySq, targetSq) and bz == tz
    then
        Resolver.Clear(record)
        return nil, "same_building_interior"
    end

    record.runtime = record.runtime or {}
    if bz ~= 0 then
        return resolveUpperFloor(record, body, finalTarget, now)
    end

    local cacheKey = Internal.EnclosureKeyFor(bodySq)
        or ("xy:" .. tostring(bx) .. ":" .. tostring(by))
    local exits, err = Internal.GetOrScanExits(cell, bodySq, bx, by, cacheKey, now)
    if not exits then
        return nil, err or "egress_scan_deferred"
    end

    local best = Internal.SelectBestExit(
        record, exits, bx + 0.5, by + 0.5, tx, ty, now, bodySq, cacheKey
    )
    if not best then
        record.runtime.indoorEgress = {
            trapped = true,
            trappedUntil = now + TRAPPED_HOLD_MS,
            reason = "trapped_indoor",
        }
        return nil, "trapped_indoor"
    end

    record.runtime.indoorEgress = {
        mode = "exit",
        inX = best.inX,
        inY = best.inY,
        outX = best.outX,
        outY = best.outY,
        z = 0,
        kind = best.kind,
        startedAt = now,
    }
    return buildOpeningTarget(best, "exit", rawX, rawY, finalTarget)
end

return Resolver
