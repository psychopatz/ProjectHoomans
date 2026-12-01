-- Tier 0 Indoor Egress Resolver (SP/MP identical).
-- Routes indoor NPCs whose destination is exterior or unloaded through stairs
-- (z ~= 0) and a cached exterior doorway (window fallback only when all doors
-- are locked/barricaded/refused) instead of wall-grinding.

PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

require "PNC/Core/Pathing/PNC_IndoorEgressResolver/PNC_IndoorEgressResolver_Queries"
require "PNC/Core/Pathing/PNC_IndoorEgressResolver/PNC_IndoorEgressResolver_Scanner"

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal
local TRAPPED_HOLD_MS = 10000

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

function Resolver.Resolve(record, body, finalTarget, now)
    if not record or not body or type(finalTarget) ~= "table" then
        return nil, "invalid_args"
    end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, "no_cell"
    end
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local bx = math.floor(tonumber(body:getX()) or 0)
    local by = math.floor(tonumber(body:getY()) or 0)
    local bz = math.floor(tonumber(body:getZ()) or 0)
    local bodySq = cell:getGridSquare(bx, by, bz)
    if not bodySq or not Resolver.IsIndoorSquare(bodySq) then
        Resolver.Clear(record)
        return nil, "outdoors"
    end
    local tx = tonumber(finalTarget.x) or bx
    local ty = tonumber(finalTarget.y) or by
    local tz = math.floor(tonumber(finalTarget.z) or bz)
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
        record, exits, bx + 0.5, by + 0.5, tx, ty, now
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
        inX = best.inX,
        inY = best.inY,
        outX = best.outX,
        outY = best.outY,
        z = 0,
        kind = best.kind,
        startedAt = now,
    }
    return {
        x = best.outX + 0.5,
        y = best.outY + 0.5,
        z = 0,
        stopDistance = 0.9,
        mode = finalTarget.mode,
        steeringKind = best.kind == "door"
            and "indoor_egress_door" or "indoor_egress_window",
        egressInX = best.inX,
        egressInY = best.inY,
        egressOutX = best.outX,
        egressOutY = best.outY,
        egressKind = best.kind,
    }, best.kind == "door" and "egress_door" or "egress_window"
end

return Resolver
