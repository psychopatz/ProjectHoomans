-- PNC_NameplateRenderer_CombatDebug_Cones.lua
-- Vision cones, fire lanes, warning links, and clue markers for combat debug.

local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal
local C = Internal.CombatDebugColors
local screenPoint = Internal.ScreenPoint
local drawWorldLine = Internal.DrawWorldLine
local drawWorldThickLine = Internal.DrawWorldThickLine or drawWorldLine
local drawScreenThickLine = Internal.CombatDebugDrawScreenThickLine
local drawWorldMarker = Internal.DrawWorldMarker
local drawWorldCircle = Internal.DrawWorldCircle

local function normalizeDirection(x, y)
    local length = math.sqrt((x * x) + (y * y))
    if length <= 0.001 then return 0, 1 end
    return x / length, y / length
end

local function directionAngle(y, x)
    if math.atan2 then return math.atan2(y, x) end
    if x > 0 then return math.atan(y / x) end
    if x < 0 and y >= 0 then return math.atan(y / x) + math.pi end
    if x < 0 and y < 0 then return math.atan(y / x) - math.pi end
    if y > 0 then return math.pi * 0.5 end
    if y < 0 then return math.pi * -0.5 end
    return 0
end

local function resolveCombatFacing(zombie, target)
    local forward
    local x
    local y
    if zombie and zombie.getForwardDirection then
        forward = zombie:getForwardDirection()
        if forward then
            x = tonumber(forward:getX()) or 0
            y = tonumber(forward:getY()) or 0
            if math.abs(x) + math.abs(y) > 0.001 then
                return normalizeDirection(x, y)
            end
        end
    end
    if zombie and target then
        return normalizeDirection(
            (tonumber(target.x) or zombie:getX()) - zombie:getX(),
            (tonumber(target.y) or zombie:getY()) - zombie:getY()
        )
    end
    return 0, 1
end

local function resolveConePalette(debugState)
    if type(debugState.target) == "table"
        or type(debugState.action) == "table"
    then
        return C.COMBAT_CONE_ENGAGED_COLOR
    end
    local agStage = tostring(debugState.agitationStage or "calm")
    local secAlert = tostring(debugState.secondaryAlertLevel or "calm")
    if type(debugState.warningLink) == "table"
        or debugState.warnedBy ~= nil
        or (secAlert ~= "calm" and secAlert ~= "")
        or (agStage ~= "calm" and agStage ~= "")
    then
        return C.COMBAT_CONE_ALERT_COLOR
    end
    return C.COMBAT_CONE_COLOR
end

local function drawCombatCone(manager, zombie, debugState, isSelected)
    local target = debugState.target
    local originX = zombie:getX()
    local originY = zombie:getY()
    local z = zombie:getZ()
    local directionX, directionY = resolveCombatFacing(zombie, target)
    local baseAngle = directionAngle(directionY, directionX)
    local halfAngle = math.rad(
        tonumber(debugState.coneHalfAngleDegrees) or 55
    )
    local radius = tonumber(debugState.coneRadius) or 8.5
    local segments = isSelected == true and 10 or 8
    local palette = resolveConePalette(debugState)
    local outerThickness = isSelected == true and 3 or 2
    local sideThickness = 2
    local innerBandColor = C.CONE_INNER_COLORS[palette] or palette
    local ribColor = C.CONE_RIB_COLORS[palette] or palette
    local ox, oy = screenPoint(manager, originX, originY, z)
    local startAngle = baseAngle - halfAngle
    local span = halfAngle * 2
    local i

    -- Single subtle mid-range band projecting each vertex once.
    local innerRadius = radius * 0.58
    local prevIx, prevIy
    for i = 0, 5 do
        local angle = startAngle + (span * (i / 5))
        local sx, sy = screenPoint(
            manager,
            originX + math.cos(angle) * innerRadius,
            originY + math.sin(angle) * innerRadius,
            z
        )
        if prevIx ~= nil then
            manager:drawLine2(
                prevIx, prevIy, sx, sy,
                innerBandColor.a, innerBandColor.r, innerBandColor.g, innerBandColor.b
            )
        end
        prevIx, prevIy = sx, sy
    end

    local midIdx = math.floor(segments / 2)
    local prevSx, prevSy
    for i = 0, segments do
        local angle = startAngle + (span * (i / segments))
        local wx = originX + math.cos(angle) * radius
        local wy = originY + math.sin(angle) * radius
        local sx, sy = screenPoint(manager, wx, wy, z)
        if prevSx ~= nil then
            drawScreenThickLine(
                manager, prevSx, prevSy, sx, sy, palette, outerThickness, 0.72
            )
        end
        prevSx, prevSy = sx, sy
        if i == 0 or i == segments then
            drawScreenThickLine(
                manager, ox, oy, sx, sy, palette, sideThickness, 0.6
            )
        elseif i == midIdx then
            local tipColor = isSelected == true and C.SELECTED_CHEVRON_COLOR or palette
            drawScreenThickLine(manager, ox, oy, sx, sy, tipColor, 2, 0.5)
            local tipSize = math.min(0.65, radius * 0.12)
            local lx, ly = screenPoint(
                manager,
                wx - math.cos(angle - 0.5) * tipSize,
                wy - math.sin(angle - 0.5) * tipSize,
                z
            )
            local rx, ry = screenPoint(
                manager,
                wx - math.cos(angle + 0.5) * tipSize,
                wy - math.sin(angle + 0.5) * tipSize,
                z
            )
            drawScreenThickLine(manager, sx, sy, lx, ly, tipColor, 2, 0.5)
            drawScreenThickLine(manager, sx, sy, rx, ry, tipColor, 2, 0.5)
        elseif isSelected == true and i % 3 == 0 then
            manager:drawLine2(
                ox, oy, sx, sy, ribColor.a, ribColor.r, ribColor.g, ribColor.b
            )
        end
    end
end

local function drawFireLane(manager, zombie, debugState, target)
    local originX = zombie:getX()
    local originY = zombie:getY()
    local z = zombie:getZ()
    local targetX = tonumber(target.x)
    local targetY = tonumber(target.y)
    local targetZ = tonumber(target.z) or z
    local dx
    local dy
    local length
    local perpendicularX
    local perpendicularY
    local corridor = 0.62
    local color
    if not targetX or not targetY then return end
    if debugState.fireLaneSafe == false then
        color = C.COMBAT_UNSAFE_COLOR
    elseif debugState.aimReadyInMs
        and tonumber(debugState.aimReadyInMs) > 0
    then
        color = C.COMBAT_AIM_COLOR
    else
        color = (
            debugState.mode == "ranged"
                or debugState.mode == "mixed"
        )
            and C.COMBAT_SAFE_COLOR
            or C.COMBAT_TARGET_COLOR
    end
    drawWorldLine(
        manager,
        originX,
        originY,
        z,
        targetX,
        targetY,
        targetZ,
        color
    )
    if debugState.mode ~= "ranged"
        and debugState.mode ~= "mixed"
    then
        return
    end
    dx = targetX - originX
    dy = targetY - originY
    length = math.sqrt((dx * dx) + (dy * dy))
    if length <= 0.001 then return end
    perpendicularX = (-dy / length) * corridor
    perpendicularY = (dx / length) * corridor
    local sideColor = C.FIRE_LANE_SIDE_COLORS[color] or color
    drawWorldLine(
        manager,
        originX + perpendicularX,
        originY + perpendicularY,
        z,
        targetX + perpendicularX,
        targetY + perpendicularY,
        targetZ,
        sideColor
    )
    drawWorldLine(
        manager,
        originX - perpendicularX,
        originY - perpendicularY,
        z,
        targetX - perpendicularX,
        targetY - perpendicularY,
        targetZ,
        sideColor
    )
end

local function drawWarningLink(manager, worldX, worldY, worldZ, debugState)
    local link = type(debugState.warningLink) == "table"
        and debugState.warningLink or nil
    if not link then return end
    local lx = tonumber(link.x)
    local ly = tonumber(link.y)
    local lz = tonumber(link.z) or worldZ
    if not lx or not ly then return end
    drawWorldThickLine(
        manager,
        worldX,
        worldY,
        worldZ,
        lx,
        ly,
        lz,
        C.WARNING_LINK_COLOR,
        3,
        0.65
    )
    drawWorldMarker(
        manager,
        lx,
        ly,
        lz,
        C.WARNING_LINK_COLOR,
        C.COMBAT_MARKER_HALF_SIZE + 2
    )
end

local function drawVisionConeOnly(manager, zombie, debugState, worldX, worldY, worldZ, isSelected)
    drawCombatCone(manager, zombie, debugState, isSelected)
    local peripheralRadius = tonumber(debugState.peripheralRadius) or 2.5
    if peripheralRadius > 0 then
        drawWorldCircle(
            manager,
            worldX,
            worldY,
            worldZ,
            peripheralRadius,
            C.PERIPHERAL_CONE_COLOR,
            false,
            isSelected == true and 16 or 12,
            1
        )
    end
    drawWarningLink(manager, worldX, worldY, worldZ, debugState)
    local clues = type(debugState.clues) == "table" and debugState.clues or nil
    if clues then
        for i = 1, #clues do
            local c = clues[i]
            local cx = c and tonumber(c.x)
            local cy = c and tonumber(c.y)
            local cz = (c and tonumber(c.z)) or worldZ
            if cx and cy then
                if isSelected == true then
                    drawWorldThickLine(
                        manager, worldX, worldY, worldZ, cx, cy, cz, C.CLUE_LINE_COLOR, 2, 0.45
                    )
                else
                    drawWorldLine(manager, worldX, worldY, worldZ, cx, cy, cz, C.CLUE_LINE_COLOR)
                end
                drawWorldMarker(manager, cx, cy, cz, C.CLUE_MARKER_COLOR, 7)
            end
        end
    end
end

Internal.DrawFireLane = drawFireLane
Internal.DrawVisionConeOnly = drawVisionConeOnly
