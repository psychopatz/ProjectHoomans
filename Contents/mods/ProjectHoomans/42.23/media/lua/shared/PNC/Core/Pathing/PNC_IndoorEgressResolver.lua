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
local DOOR_APPROACH_DIST_SQ = 6.25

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
    local dSq = ((rawX - stageX) * (rawX - stageX)) + ((rawY - stageY) * (rawY - stageY))
    local approaching = (best.kind == "door" or mode == "entry") and (dSq > DOOR_APPROACH_DIST_SQ)
    local steeringKind = (mode == "entry" and "indoor_entry_" or "indoor_egress_") .. best.kind
    return {
        x = approaching and stageX or crossX,
        y = approaching and stageY or crossY,
        z = 0,
        stopDistance = approaching and 0.85 or 0.9,
        mode = finalTarget.mode,
        steeringKind = steeringKind,
        egressStage = (best.kind == "door" or mode == "entry")
            and (approaching and "approach" or "cross") or nil,
        egressInX = best.inX,
        egressInY = best.inY,
        egressOutX = best.outX,
        egressOutY = best.outY,
        egressKind = best.kind,
    }, (mode == "entry" and "entry_" or "egress_") .. best.kind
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
