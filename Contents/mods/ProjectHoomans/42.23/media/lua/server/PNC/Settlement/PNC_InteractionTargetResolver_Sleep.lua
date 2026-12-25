if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

-- Furniture sleep surfaces and wall-safe, room-matched approach target resolution.
local Targets = PNC.FacilityInteractionTargets
local Internal = Targets.Internal
local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"
local isApproachSquare = Internal.isApproachSquare

local function sleepCapacity(surface, resource)
    local explicit = tonumber(resource and resource.sleepCapacity)
        or tonumber(surface and surface.sleepCapacity)
    if explicit and explicit >= 1 then
        return math.min(2, math.floor(explicit))
    end
    if tostring(resource and resource.sleepSurface
        or surface and surface.sleepSurface or "") == "sofa"
    then
        return 1
    end
    local width = tonumber(resource and (resource.gridWidth
        or resource.sleepGridWidth))
        or tonumber(surface and surface.gridWidth) or 1
    local height = tonumber(resource and (resource.gridHeight
        or resource.sleepGridHeight))
        or tonumber(surface and surface.gridHeight) or 1
    return (width >= 2 and height >= 2) and 2 or 1
end

local function sleepFootprint(surface, originX, originY)
    local width = math.max(1, math.floor(tonumber(surface.gridWidth) or 1))
    local height = math.max(1, math.floor(tonumber(surface.gridHeight) or 1))
    local gridX = tonumber(surface.gridX)
    local gridY = tonumber(surface.gridY)
    local baseX = gridX and originX - math.floor(gridX) or originX
    local baseY = gridY and originY - math.floor(gridY) or originY
    return baseX, baseY, width, height
end

local function isSamePlacementArea(bedSquare, adjSquare)
    if not bedSquare or not adjSquare then return true end
    if type(bedSquare.isOutside) == "function"
        and type(adjSquare.isOutside) == "function"
    then
        if bedSquare:isOutside() ~= adjSquare:isOutside() then
            return false
        end
    end
    if type(bedSquare.getRoom) == "function"
        and type(adjSquare.getRoom) == "function"
    then
        if bedSquare:getRoom() ~= adjSquare:getRoom() then
            return false
        end
    end
    return true
end

local function isWallClearBetween(bedSquare, adjSquare)
    if not bedSquare or not adjSquare then return true end
    if AdjacentFreeTileFinder
        and type(AdjacentFreeTileFinder.isTileOrAdjacent) == "function"
    then
        if AdjacentFreeTileFinder.isTileOrAdjacent(bedSquare, adjSquare) ~= true then
            return false
        end
    end
    if type(bedSquare.isBlockedTo) == "function"
        and bedSquare:isBlockedTo(adjSquare) == true
    then
        return false
    end
    if type(adjSquare.isBlockedTo) == "function"
        and adjSquare:isBlockedTo(bedSquare) == true
    then
        return false
    end
    return true
end

local function collectBedFootprintSquares(surface, originX, originY, originZ)
    local obj = type(surface) == "table" and surface.object or nil
    local squares = {}
    local occupiedSet = {}
    if obj and type(obj.hasSpriteGrid) == "function" and obj:hasSpriteGrid() == true
        and type(obj.getSpriteGridObjectsIncludingSelf) == "function"
        and type(ArrayList) == "table" and type(ArrayList.new) == "function"
    then
        local parts = ArrayList.new()
        obj:getSpriteGridObjectsIncludingSelf(parts)
        for i = 0, parts:size() - 1 do
            local part = parts:get(i)
            local psq = part and part.getSquare and part:getSquare() or nil
            if psq and psq.getX and psq.getY then
                local px = math.floor(psq:getX())
                local py = math.floor(psq:getY())
                local pz = math.floor(psq.getZ and psq:getZ() or originZ)
                local k = tostring(px) .. ":" .. tostring(py) .. ":" .. tostring(pz)
                if not occupiedSet[k] then
                    occupiedSet[k] = true
                    squares[#squares + 1] = { x = px, y = py, z = pz, square = psq }
                end
            end
        end
    end
    local baseX, baseY, width, height = sleepFootprint(surface, originX, originY)
    if #squares == 0 then
        for fy = 0, height - 1 do
            for fx = 0, width - 1 do
                local px, py = baseX + fx, baseY + fy
                local k = tostring(px) .. ":" .. tostring(py) .. ":" .. tostring(originZ)
                if not occupiedSet[k] then
                    occupiedSet[k] = true
                    squares[#squares + 1] = {
                        x = px, y = py, z = originZ,
                        square = SquareRules.GetSquare(px, py, originZ),
                    }
                end
            end
        end
    end
    return squares, occupiedSet, width, height
end

local function compareStringAsc(a, b)
    if a.distSq ~= b.distSq then return a.distSq < b.distSq end
    if a.approachOrder ~= b.approachOrder then
        return a.approachOrder < b.approachOrder
    end
    return tostring(a.approachKey) < tostring(b.approachKey)
end

local function sleepApproachCandidates(surface, originX, originY, originZ,
    context)
    context = type(context) == "table" and context or {}
    local bedSquares, occupiedSet, width, height = collectBedFootprintSquares(
        surface, originX, originY, originZ)
    local hasLoadedBedSquare = false
    for i = 1, #bedSquares do
        if bedSquares[i].square ~= nil then
            hasLoadedBedSquare = true
            break
        end
    end
    -- Only defer live walkability/wall checks when running abstractly on an
    -- unloaded chunk. Whenever squares are loaded, enforce wall & room checks.
    local allowDeferred = context.abstract == true and not hasLoadedBedSquare
    local offsets = {
        { x = 0, y = 1, order = 1 }, { x = 1, y = 0, order = 2 },
        { x = 0, y = -1, order = 3 }, { x = -1, y = 0, order = 4 },
    }
    local char = context.character
    local refX = char and char.getX and tonumber(char:getX())
        or tonumber(context.refX)
    local refY = char and char.getY and tonumber(char:getY())
        or tonumber(context.refY)

    local candidates, fallbackCandidates, seen = {}, {}, {}
    for bi = 1, #bedSquares do
        local bedEntry = bedSquares[bi]
        local bedSq = bedEntry.square
        for offsetIndex = 1, #offsets do
            local offset = offsets[offsetIndex]
            local x, y = bedEntry.x + offset.x, bedEntry.y + offset.y
            local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(originZ)
            if not occupiedSet[key] and not seen[key] then
                local adjSq = allowDeferred and true
                    or SquareRules.GetSquare(x, y, originZ)
                local sameArea = allowDeferred
                    or (adjSq ~= nil
                        and isSamePlacementArea(bedSq, adjSq)
                        and isWallClearBetween(bedSq, adjSq))
                local valid = allowDeferred
                    or (sameArea and isApproachSquare(adjSq))
                if valid then
                    seen[key] = true
                    local ax, ay = x + 0.5, y + 0.5
                    local distSq = 0
                    if refX and refY then
                        local dx, dy = ax - refX, ay - refY
                        distSq = dx * dx + dy * dy
                    end
                    candidates[#candidates + 1] = {
                        x = ax, y = ay, z = originZ,
                        approachKey = key,
                        approachOrder = offset.order,
                        distSq = distSq,
                    }
                elseif sameArea and adjSq ~= nil
                    and (not adjSq.isSolid or adjSq:isSolid() ~= true)
                    and (not adjSq.isSolidTrans or adjSq:isSolidTrans() ~= true)
                    and (not adjSq.hasFloor or adjSq:hasFloor() == true)
                then
                    seen[key] = true
                    local ax, ay = x + 0.5, y + 0.5
                    local distSq = 0
                    if refX and refY then
                        local dx, dy = ax - refX, ay - refY
                        distSq = dx * dx + dy * dy
                    end
                    fallbackCandidates[#fallbackCandidates + 1] = {
                        x = ax, y = ay, z = originZ,
                        approachKey = key,
                        approachOrder = offset.order,
                        distSq = distSq,
                    }
                end
            end
        end
    end
    if #candidates == 0 and #fallbackCandidates > 0 then
        candidates = fallbackCandidates
    end
    if refX and refY and #candidates > 1 then
        PC_Util.sort(candidates, compareStringAsc)
    end
    return candidates, width, height
end

local function buildApproachList(approaches, primaryIndex)
    local list = {}
    if approaches[primaryIndex] then
        list[#list + 1] = approaches[primaryIndex]
    end
    for i = 1, #approaches do
        if i ~= primaryIndex then
            list[#list + 1] = approaches[i]
        end
    end
    return list
end

local function sleepSurfaceTargets(surface, originX, originY, originZ,
    sleepSurface, context, resourceKey, resourceKind)
    local approaches, width, height = sleepApproachCandidates(
        surface, originX, originY, originZ, context)
    local capacity = sleepCapacity(surface, {
        sleepSurface = sleepSurface,
        sleepCapacity = surface.sleepCapacity,
        gridWidth = width,
        gridHeight = height,
    })
    local axis = tostring(surface.axis or "")
    if axis ~= "x" and axis ~= "y" then
        axis = width >= height and "x" or "y"
    end
    local targets = {}
    for index = 1, capacity do
        local primaryIdx = approaches[index] and index or 1
        local approach = approaches[primaryIdx]
        if approach then
            local interactionX = tonumber(surface.x) or originX + 0.5
            local interactionY = tonumber(surface.y) or originY + 0.5
            if capacity > 1 then
                local offset = index == 1 and -0.45 or 0.45
                -- Offset double-bed sleepers laterally (side-by-side) across the mattress.
                if axis == "y" then interactionX = interactionX + offset
                else interactionY = interactionY + offset end
            end
            targets[#targets + 1] = {
                x = approach.x, y = approach.y, z = approach.z,
                interactionX = interactionX, interactionY = interactionY,
                interactionZ = tonumber(surface.z) or originZ,
                interactionAxis = axis,
                interactionFacing = surface.facing,
                interactionSurfaceOffset = surface.surfaceOffset,
                sleepAnchorX = surface.x, sleepAnchorY = surface.y,
                sleepAnchorZ = tonumber(surface.z) or originZ,
                sleepAxis = axis, sleepFacing = surface.facing,
                sleepSprite = surface.spriteName,
                sleepGridX = surface.gridX, sleepGridY = surface.gridY,
                sleepGridWidth = surface.gridWidth or width,
                sleepGridHeight = surface.gridHeight or height,
                sleepSlotId = "slot:" .. tostring(index),
                sleepSlotIndex = index, sleepCapacity = capacity,
                bedCapacity = capacity,
                approachKey = approach.approachKey,
                approachCandidates = buildApproachList(approaches, primaryIdx),
                sceneId = "facility.sleep." .. sleepSurface,
                sleepSurface = sleepSurface, object = surface.object,
                resourceKey = resourceKey, resourceKind = resourceKind,
            }
        end
    end
    return targets
end

local function resolveDynamicSurfaceOffset(surface, fallbackPx)
    local best = tonumber(surface and surface.surfaceOffset) or 0
    local obj = type(surface) == "table" and surface.object or nil
    if obj then
        if type(obj.getSurfaceOffsetNoTable) == "function" then
            local ok, v = pcall(obj.getSurfaceOffsetNoTable, obj)
            if ok and tonumber(v) and tonumber(v) > best then
                best = tonumber(v)
            end
        end
        if type(obj.hasSpriteGrid) == "function" and obj:hasSpriteGrid() == true
            and type(obj.getSpriteGridObjectsIncludingSelf) == "function"
            and type(ArrayList) == "table" and type(ArrayList.new) == "function"
        then
            local parts = ArrayList.new()
            obj:getSpriteGridObjectsIncludingSelf(parts)
            for i = 0, parts:size() - 1 do
                local part = parts:get(i)
                if part and type(part.getSurfaceOffsetNoTable) == "function" then
                    local ok, v = pcall(part.getSurfaceOffsetNoTable, part)
                    if ok and tonumber(v) and tonumber(v) > best then
                        best = tonumber(v)
                    end
                end
            end
        end
        if best <= 0 and SeatingManager and type(SeatingManager.getInstance) == "function"
            and type(obj.getSprite) == "function"
        then
            local mgr = SeatingManager.getInstance()
            local sprite = obj:getSprite()
            if mgr and sprite and type(mgr.getTranslation) == "function"
                and Vector3f and type(Vector3f.new) == "function"
            then
                local vec = Vector3f.new()
                local facing = tostring(surface and surface.facing or "S")
                local ok = pcall(mgr.getTranslation, mgr, sprite, facing, vec)
                if ok and vec and tonumber(vec:z()) and tonumber(vec:z()) > 0 then
                    best = tonumber(vec:z()) * 96.0
                end
            end
        end
    end
    if best <= 0 then
        best = tonumber(fallbackPx) or 32
    end
    return best
end

local function sleepSpotTargets(component, context)
    context = type(context) == "table" and context or {}
    local square = SquareRules.GetSquare(component.x, component.y, component.z)
    local surface = SquareRules.DescribeSleepSurface(square)
    if not surface then
        return { {
            x = component.x + 0.5,
            y = component.y + 0.5,
            z = component.z,
            sceneId = "facility.sleep.floor",
            sleepSurface = "floor",
        } }
    end
    local sleepSurface = SquareRules.ClassifySleepSurface(surface.object)
    local baseZ = math.floor(tonumber(surface.z) or tonumber(component.z) or 0)
    local surfaceOffset = resolveDynamicSurfaceOffset(surface, 32)
    surface.surfaceOffset = surfaceOffset
    local surfaceZ = baseZ + math.min(0.45, (surfaceOffset + 1) / 96)
    surface.sleepCapacity = component.sleepCapacity
        or component.bedCapacity or surface.sleepCapacity
    surface.z = surfaceZ
    return sleepSurfaceTargets(surface, math.floor(component.x),
        math.floor(component.y), math.floor(component.z), sleepSurface,
        context, component.id, component.resourceKind)
end

local function resourceSleepTargets(resource, context)
    local sleepSurface = tostring(resource.sleepSurface
        or resource.detectorId or "")
    if sleepSurface ~= "bed" and sleepSurface ~= "sofa" then return {} end
    local originX = math.floor(tonumber(resource.originX)
        or tonumber(resource.x) or 0)
    local originY = math.floor(tonumber(resource.originY)
        or tonumber(resource.y) or 0)
    local originZ = math.floor(tonumber(resource.originZ)
        or tonumber(resource.z) or 0)
    local square = SquareRules.GetSquare(originX, originY, originZ)
    local object = square and (sleepSurface == "sofa"
        and SquareRules.FindSofa(square) or SquareRules.FindBed(square)) or nil
    local surface = square and object
        and SquareRules.DescribeSleepSurface(square, object) or nil
    local loaded = square ~= nil
    if loaded and (not surface
        or SquareRules.ClassifySleepSurface(surface.object) ~= sleepSurface)
    then
        return {}
    end
    surface = surface or {
        object = resource.object,
        x = tonumber(resource.x) or originX + 0.5,
        y = tonumber(resource.y) or originY + 0.5,
        z = tonumber(resource.z) or originZ,
        axis = resource.axis,
        facing = resource.facing,
        surfaceOffset = resource.surfaceOffset,
        spriteName = resource.spriteName or resource.sprite,
        gridX = resource.gridX, gridY = resource.gridY,
        gridWidth = resource.gridWidth,
        gridHeight = resource.gridHeight,
    }
    local baseZ = math.floor(tonumber(surface.z) or originZ)
    local surfaceOffset = resolveDynamicSurfaceOffset(surface, 32)
    surface.surfaceOffset = surfaceOffset
    -- Project Zomboid stores furniture surface height in pixels (96 px = 1 Z).
    -- Clamp below 0.45 so the live body stays on the mattress without crossing floors.
    local interactionZ = baseZ + math.min(0.45, (surfaceOffset + 1) / 96)
    surface.sleepCapacity = resource.sleepCapacity
        or resource.bedCapacity or surface.sleepCapacity
    surface.z = interactionZ
    return sleepSurfaceTargets(surface, originX, originY, originZ,
        sleepSurface, context, resource.resourceKey, resource.resourceKind)
end

Internal.sleepCapacity = sleepCapacity
Internal.sleepFootprint = sleepFootprint
Internal.sleepApproachCandidates = sleepApproachCandidates
Internal.sleepSurfaceTargets = sleepSurfaceTargets
Internal.sleepSpotTargets = sleepSpotTargets
Internal.resourceSleepTargets = resourceSleepTargets

Targets.Register("sleepSpot", sleepSpotTargets)
Targets.Register("bed", sleepSpotTargets)
Targets.RegisterResource("bed", resourceSleepTargets)
Targets.RegisterResource("sofa", resourceSleepTargets)

return Targets
