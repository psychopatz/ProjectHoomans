local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal
local drawWorldLine = Internal.DrawWorldLine
local drawScreenThickLine = Internal.DrawScreenThickLine
    or function(manager, sx1, sy1, sx2, sy2, color)
        manager:drawLine2(sx1, sy1, sx2, sy2, color.a, color.r, color.g, color.b)
    end
local drawWorldMarker = Internal.DrawWorldMarker
local drawWorldCircle = Internal.DrawWorldCircle

local DEBUG_COLOR = { r = 0.8, g = 0.9, b = 1.0, a = 1.0 }
local COMBAT_CONE_COLOR = { r = 0.25, g = 0.9, b = 1.0, a = 0.94 }
local COMBAT_CONE_ALERT_COLOR = { r = 1.0, g = 0.78, b = 0.14, a = 0.95 }
local COMBAT_CONE_ENGAGED_COLOR = { r = 1.0, g = 0.28, b = 0.18, a = 0.95 }
local COMBAT_TARGET_COLOR = { r = 1.0, g = 0.22, b = 0.16, a = 0.92 }
local COMBAT_SAFE_COLOR = { r = 0.2, g = 1.0, b = 0.42, a = 0.86 }
local COMBAT_AIM_COLOR = { r = 1.0, g = 0.82, b = 0.18, a = 0.86 }
local COMBAT_UNSAFE_COLOR = { r = 1.0, g = 0.18, b = 0.42, a = 0.94 }
local COMBAT_PRESSURE_COLOR = { r = 1.0, g = 0.56, b = 0.1, a = 0.38 }
local COMBAT_HORDE_COLOR = { r = 1.0, g = 0.12, b = 0.08, a = 0.3 }
local COMBAT_MELEE_COLOR = { r = 1.0, g = 0.42, b = 0.16, a = 0.58 }
local COMBAT_RANGE_COLOR = { r = 0.3, g = 0.58, b = 1.0, a = 0.36 }
local COMBAT_MOVE_COLOR = { r = 0.5, g = 1.0, b = 0.3, a = 0.88 }
local COMBAT_DEFENSE_COLOR = { r = 0.16, g = 1.0, b = 0.30, a = 0.78 }
local COMBAT_BLOCKER_COLOR = { r = 1.0, g = 0.15, b = 0.8, a = 0.95 }
local ZOMBIE_ATTACKER_COLOR = { r = 1.0, g = 0.28, b = 0.12, a = 0.96 }
local PERIPHERAL_CONE_COLOR = { r = 0.25, g = 0.9, b = 1.0, a = 0.78 }
local CLUE_MARKER_COLOR = { r = 1.0, g = 0.72, b = 0.16, a = 0.92 }
local WARNING_LINK_COLOR = { r = 1.0, g = 0.78, b = 0.14, a = 0.95 }
local SELECTED_CHEVRON_COLOR = { r = 1.0, g = 1.0, b = 1.0, a = 0.98 }
local CONE_INNER_COLORS = {
    [COMBAT_CONE_COLOR] = { r = COMBAT_CONE_COLOR.r, g = COMBAT_CONE_COLOR.g, b = COMBAT_CONE_COLOR.b, a = 0.34 },
    [COMBAT_CONE_ALERT_COLOR] = { r = COMBAT_CONE_ALERT_COLOR.r, g = COMBAT_CONE_ALERT_COLOR.g, b = COMBAT_CONE_ALERT_COLOR.b, a = 0.34 },
    [COMBAT_CONE_ENGAGED_COLOR] = { r = COMBAT_CONE_ENGAGED_COLOR.r, g = COMBAT_CONE_ENGAGED_COLOR.g, b = COMBAT_CONE_ENGAGED_COLOR.b, a = 0.34 },
}
local CONE_RIB_COLORS = {
    [COMBAT_CONE_COLOR] = { r = COMBAT_CONE_COLOR.r, g = COMBAT_CONE_COLOR.g, b = COMBAT_CONE_COLOR.b, a = 0.28 },
    [COMBAT_CONE_ALERT_COLOR] = { r = COMBAT_CONE_ALERT_COLOR.r, g = COMBAT_CONE_ALERT_COLOR.g, b = COMBAT_CONE_ALERT_COLOR.b, a = 0.28 },
    [COMBAT_CONE_ENGAGED_COLOR] = { r = COMBAT_CONE_ENGAGED_COLOR.r, g = COMBAT_CONE_ENGAGED_COLOR.g, b = COMBAT_CONE_ENGAGED_COLOR.b, a = 0.28 },
}
local CLUE_LINE_COLOR = {
    r = CLUE_MARKER_COLOR.r, g = CLUE_MARKER_COLOR.g, b = CLUE_MARKER_COLOR.b, a = 0.62,
}
local FIRE_LANE_SIDE_COLORS = {
    [COMBAT_UNSAFE_COLOR] = { r = COMBAT_UNSAFE_COLOR.r, g = COMBAT_UNSAFE_COLOR.g, b = COMBAT_UNSAFE_COLOR.b, a = COMBAT_UNSAFE_COLOR.a * 0.42 },
    [COMBAT_AIM_COLOR] = { r = COMBAT_AIM_COLOR.r, g = COMBAT_AIM_COLOR.g, b = COMBAT_AIM_COLOR.b, a = COMBAT_AIM_COLOR.a * 0.42 },
    [COMBAT_SAFE_COLOR] = { r = COMBAT_SAFE_COLOR.r, g = COMBAT_SAFE_COLOR.g, b = COMBAT_SAFE_COLOR.b, a = COMBAT_SAFE_COLOR.a * 0.42 },
    [COMBAT_TARGET_COLOR] = { r = COMBAT_TARGET_COLOR.r, g = COMBAT_TARGET_COLOR.g, b = COMBAT_TARGET_COLOR.b, a = COMBAT_TARGET_COLOR.a * 0.42 },
}
local COMBAT_MARKER_HALF_SIZE = 9
local COMBAT_DEBUG_CIRCLE_SEGMENTS = 18

Internal.CombatDebugDrawScreenThickLine = drawScreenThickLine
Internal.CombatDebugColors = {
    DEBUG_COLOR = DEBUG_COLOR,
    COMBAT_CONE_COLOR = COMBAT_CONE_COLOR,
    COMBAT_CONE_ALERT_COLOR = COMBAT_CONE_ALERT_COLOR,
    COMBAT_CONE_ENGAGED_COLOR = COMBAT_CONE_ENGAGED_COLOR,
    COMBAT_TARGET_COLOR = COMBAT_TARGET_COLOR,
    COMBAT_SAFE_COLOR = COMBAT_SAFE_COLOR,
    COMBAT_AIM_COLOR = COMBAT_AIM_COLOR,
    COMBAT_UNSAFE_COLOR = COMBAT_UNSAFE_COLOR,
    COMBAT_PRESSURE_COLOR = COMBAT_PRESSURE_COLOR,
    COMBAT_HORDE_COLOR = COMBAT_HORDE_COLOR,
    COMBAT_MELEE_COLOR = COMBAT_MELEE_COLOR,
    COMBAT_RANGE_COLOR = COMBAT_RANGE_COLOR,
    COMBAT_MOVE_COLOR = COMBAT_MOVE_COLOR,
    COMBAT_DEFENSE_COLOR = COMBAT_DEFENSE_COLOR,
    COMBAT_BLOCKER_COLOR = COMBAT_BLOCKER_COLOR,
    ZOMBIE_ATTACKER_COLOR = ZOMBIE_ATTACKER_COLOR,
    PERIPHERAL_CONE_COLOR = PERIPHERAL_CONE_COLOR,
    CLUE_MARKER_COLOR = CLUE_MARKER_COLOR,
    WARNING_LINK_COLOR = WARNING_LINK_COLOR,
    SELECTED_CHEVRON_COLOR = SELECTED_CHEVRON_COLOR,
    CONE_INNER_COLORS = CONE_INNER_COLORS,
    CONE_RIB_COLORS = CONE_RIB_COLORS,
    CLUE_LINE_COLOR = CLUE_LINE_COLOR,
    FIRE_LANE_SIDE_COLORS = FIRE_LANE_SIDE_COLORS,
    COMBAT_MARKER_HALF_SIZE = COMBAT_MARKER_HALF_SIZE,
}

require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug_Cones"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug_Labels"

local drawVisionConeOnly = Internal.DrawVisionConeOnly
local drawFireLane = Internal.DrawFireLane
local drawZombieAttackerDebug = Internal.DrawZombieAttackerDebug

local function drawCombatRanges(manager, zombie, debugState, worldX, worldY, worldZ, isSelected)
    drawVisionConeOnly(manager, zombie, debugState, worldX, worldY, worldZ, isSelected)
    drawWorldCircle(
        manager,
        worldX,
        worldY,
        worldZ,
        debugState.defenseRadius,
        COMBAT_DEFENSE_COLOR,
        false,
        COMBAT_DEBUG_CIRCLE_SEGMENTS
    )
    drawZombieAttackerDebug(
        manager,
        zombie,
        debugState.zombieAttacker
    )
    drawWorldCircle(
        manager,
        worldX,
        worldY,
        worldZ,
        debugState.pressureRadius,
        COMBAT_PRESSURE_COLOR,
        true,
        COMBAT_DEBUG_CIRCLE_SEGMENTS
    )
    drawWorldCircle(
        manager,
        worldX,
        worldY,
        worldZ,
        debugState.hordeRadius,
        COMBAT_HORDE_COLOR,
        true,
        COMBAT_DEBUG_CIRCLE_SEGMENTS
    )
    if debugState.mode == 'melee'
        or debugState.mode == 'mixed'
    then
        drawWorldCircle(
            manager,
            worldX,
            worldY,
            worldZ,
            debugState.meleeRange,
            COMBAT_MELEE_COLOR,
            false,
            COMBAT_DEBUG_CIRCLE_SEGMENTS
        )
    end
    if debugState.mode == 'ranged'
        or debugState.mode == 'mixed'
    then
        drawWorldCircle(
            manager,
            worldX,
            worldY,
            worldZ,
            debugState.rangedPreferredDistance,
            COMBAT_AIM_COLOR,
            true,
            COMBAT_DEBUG_CIRCLE_SEGMENTS
        )
        drawWorldCircle(
            manager,
            worldX,
            worldY,
            worldZ,
            debugState.rangedRange,
            COMBAT_RANGE_COLOR,
            false,
            COMBAT_DEBUG_CIRCLE_SEGMENTS
        )
    end
end

local function drawCombatTargets(manager, zombie, debugState, worldX, worldY, worldZ)
    local target = debugState.target
    local targetDistance
    local blocker = debugState.fireLaneBlocker
    local movement = debugState.tacticalMove
    if type(target) == 'table'
        and tonumber(target.x)
        and tonumber(target.y)
    then
        targetDistance = math.sqrt(
            ((tonumber(target.x) - worldX) ^ 2)
                + ((tonumber(target.y) - worldY) ^ 2)
        )
        drawFireLane(manager, zombie, debugState, target)
        drawWorldMarker(
            manager,
            tonumber(target.x),
            tonumber(target.y),
            tonumber(target.z) or worldZ,
            COMBAT_TARGET_COLOR,
            COMBAT_MARKER_HALF_SIZE
        )
    end
    if type(blocker) == 'table'
        and tonumber(blocker.x)
        and tonumber(blocker.y)
    then
        drawWorldMarker(
            manager,
            tonumber(blocker.x),
            tonumber(blocker.y),
            tonumber(blocker.z) or worldZ,
            COMBAT_BLOCKER_COLOR,
            COMBAT_MARKER_HALF_SIZE + 3
        )
    end
    if type(movement) == 'table'
        and tonumber(movement.x)
        and tonumber(movement.y)
    then
        drawWorldLine(
            manager,
            worldX,
            worldY,
            worldZ,
            tonumber(movement.x),
            tonumber(movement.y),
            tonumber(movement.z) or worldZ,
            COMBAT_MOVE_COLOR
        )
        drawWorldMarker(
            manager,
            tonumber(movement.x),
            tonumber(movement.y),
            tonumber(movement.z) or worldZ,
            COMBAT_MOVE_COLOR,
            COMBAT_MARKER_HALF_SIZE
        )
    end
    return targetDistance
end

Internal.DrawCombatRanges = drawCombatRanges
Internal.DrawCombatTargets = drawCombatTargets

require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug_Render"

return Renderer
