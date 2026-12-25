-- Tier 2 Loaded-Bubble Portal Projector: tile validation and spiral snap.

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.LoadedPortalProjector = PNC.LoadedPortalProjector or {}
PNC.LoadedPortalProjector.Internal = PNC.LoadedPortalProjector.Internal or {}

local Projector = PNC.LoadedPortalProjector
local Internal = Projector.Internal

function Internal.GetSpChunkBounds(cell)
    if PC_RuntimeRole.IsServer() then return nil end
    if not cell or type(cell.getChunkMap) ~= "function" then return nil end
    local cm = cell:getChunkMap(0)
    if not cm
        or type(cm.getWorldXMinTiles) ~= "function"
        or type(cm.getWorldXMaxTiles) ~= "function"
        or type(cm.getWorldYMinTiles) ~= "function"
        or type(cm.getWorldYMaxTiles) ~= "function"
    then
        return nil
    end
    local minX = tonumber(cm:getWorldXMinTiles())
    local maxX = tonumber(cm:getWorldXMaxTiles())
    local minY = tonumber(cm:getWorldYMinTiles())
    local maxY = tonumber(cm:getWorldYMaxTiles())
    if not minX or not maxX or not minY or not maxY then return nil end
    return {
        minX = minX,
        maxX = maxX,
        minY = minY,
        maxY = maxY,
        anchorX = (minX + maxX) * 0.5,
        anchorY = (minY + maxY) * 0.5,
    }
end

function Internal.IsInsideBounds(ix, iy, spBounds)
    if not spBounds then return true end
    return ix >= spBounds.minX and ix < spBounds.maxX
        and iy >= spBounds.minY and iy < spBounds.maxY
end

local function isWaterWithoutFloor(sq)
    if not IsoFlagType or not IsoFlagType.water then return false end
    local isWater = (type(sq.Is) == "function" and sq:Is(IsoFlagType.water) == true)
        or (type(sq.getProperties) == "function" and sq:getProperties()
            and type(sq:getProperties().has) == "function"
            and sq:getProperties():has(IsoFlagType.water) == true)
    if not isWater then return false end
    local hasBridge = type(sq.TreatAsSolidFloor) == "function"
        and sq:TreatAsSolidFloor() == true
        and type(sq.hasFloor) == "function"
        and sq:hasFloor() == true
    return not hasBridge
end

local function isValidPortalSquare(sq, ix, iy, iz, cell, record, now)
    if not sq then return false end
    if type(sq.getBuilding) == "function" and sq:getBuilding() ~= nil then return false end
    if type(sq.isInARoom) == "function" and sq:isInARoom() == true then return false end
    if type(sq.getIsoWorldRegion) == "function" then
        local reg = sq:getIsoWorldRegion()
        if reg and type(reg.isEnclosed) == "function" and reg:isEnclosed() == true then
            return false
        end
    end
    if isWaterWithoutFloor(sq) then return false end
    if Projector.IsPortalBlacklisted(record, ix, iy, iz, now) then return false end
    local query = PNC.TraversalQuery
    if query and type(query.CanTraverseAt) == "function" then
        if query.CanTraverseAt(ix + 0.5, iy + 0.5, iz, cell) ~= true then return false end
    else
        if type(sq.isSolid) == "function" and sq:isSolid() == true then return false end
        if type(sq.isSolidTrans) == "function" and sq:isSolidTrans() == true then return false end
        if type(sq.isFree) == "function" and sq:isFree(false) == false then return false end
    end
    local plannerInt = PNC.EnginePathPlanner and PNC.EnginePathPlanner.Internal
    if plannerInt and type(plannerInt.IsStandableSquare) == "function" then
        if plannerInt.IsStandableSquare(sq, iz) ~= true then return false end
    end
    return true
end

function Internal.SnapToValidPortal(cx, cy, cz, cell, record, now, spBounds)
    local gx, gy = math.floor(cx), math.floor(cy)
    local sq = Internal.IsInsideBounds(gx, gy, spBounds)
        and cell:getGridSquare(gx, gy, cz) or nil
    if isValidPortalSquare(sq, gx, gy, cz, cell, record, now) then
        return gx + 0.5, gy + 0.5
    end
    local bestX, bestY, bestDistSq = nil, nil, math.huge
    for r = 1, 2 do
        for dx = -r, r do
            for dy = -r, r do
                if math.abs(dx) == r or math.abs(dy) == r then
                    local tx, ty = gx + dx, gy + dy
                    local cand = Internal.IsInsideBounds(tx, ty, spBounds)
                        and cell:getGridSquare(tx, ty, cz) or nil
                    if isValidPortalSquare(cand, tx, ty, cz, cell, record, now) then
                        local ox, oy = (tx + 0.5) - cx, (ty + 0.5) - cy
                        local dSq = (ox * ox) + (oy * oy)
                        if dSq < bestDistSq then
                            bestDistSq = dSq
                            bestX, bestY = tx + 0.5, ty + 0.5
                        end
                    end
                end
            end
        end
        if bestX then return bestX, bestY end
    end
    return nil, nil
end
