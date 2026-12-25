require "PNC/UI/Nameplates/PNC_NameplateSpeech"
require "PNC/UI/Nameplates/PNC_NameplateRelationshipFeedbackRenderer"
require "PNC/UI/Nameplates/PNC_NameplateToolFeedbackRenderer"
require "PNC/UI/Nameplates/PNC_NameplateScopes"

PNC = PNC or {}
PNC.NameplateRenderer = PNC.NameplateRenderer or {}

local Renderer = PNC.NameplateRenderer

Renderer.Internal = Renderer.Internal or {}
do -- [folded from PNC_NameplateRenderer_Shared]
local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal

function Internal.ScopeVisible(entry, scope, fallback)
    if type(entry.scopes) ~= "table" or entry.scopes[scope] == nil then
        return fallback == true
    end
    return entry.scopes[scope] == true
end

function Internal.Rounded(value, digits)
    local number = tonumber(value)
    local scale
    if number == nil then return nil end
    scale = 10 ^ (digits or 2)
    return tostring(math.floor(number * scale + 0.5) / scale)
end
end
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_Core"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_DebugText"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_WorldPrimitives"
do -- [folded from PNC_NameplateRenderer_PathDebug]
local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal
local Presentation = PNC.NameplatePresentation
local Fonts = Presentation.Fonts

local PATH_COLOR = { r = 0.15, g = 0.82, b = 1.0, a = 0.82 }
local PATH_BLOCKED_COLOR = { r = 1.0, g = 0.3, b = 0.2, a = 0.9 }
local PATH_FINAL_COLOR = { r = 0.45, g = 0.72, b = 1.0, a = 0.42 }
local PATH_MARKER_HALF_SIZE = 15
local PATH_FINAL_MARKER_HALF_SIZE = 8

local function drawPathGeometry(manager, zombie, goal, debugState)
    local worldX = zombie:getX()
    local worldY = zombie:getY()
    local worldZ = zombie:getZ()
    local goalX = tonumber(goal.x)
    local goalY = tonumber(goal.y)
    local goalZ = tonumber(goal.z)
    local startX = isoToScreenX(
        manager.playerIndex, worldX, worldY, worldZ
    ) - manager.x
    local startY = isoToScreenY(
        manager.playerIndex, worldX, worldY, worldZ
    ) - manager.y
    local endX = isoToScreenX(
        manager.playerIndex, goalX, goalY, goalZ
    ) - manager.x
    local endY = isoToScreenY(
        manager.playerIndex, goalX, goalY, goalZ
    ) - manager.y
    local color = debugState.moveBlockReason
        and PATH_BLOCKED_COLOR or PATH_COLOR
    local finalGoal = debugState.moveFinalGoal
    local finalX = finalGoal and tonumber(finalGoal.x) or nil
    local finalY = finalGoal and tonumber(finalGoal.y) or nil
    local finalZ = finalGoal and tonumber(finalGoal.z) or nil
    local currentFinalDistance
    if finalX and finalY and finalZ then
        currentFinalDistance = math.sqrt(
            ((finalX - worldX) * (finalX - worldX))
                + ((finalY - worldY) * (finalY - worldY))
        )
    end
    manager:drawLine2(startX, startY, endX, endY,
        color.a, color.r, color.g, color.b)
    manager:drawLine2(
        endX - PATH_MARKER_HALF_SIZE,
        endY,
        endX + PATH_MARKER_HALF_SIZE,
        endY,
        color.a,
        color.r,
        color.g,
        color.b
    )
    manager:drawLine2(
        endX,
        endY - PATH_MARKER_HALF_SIZE,
        endX,
        endY + PATH_MARKER_HALF_SIZE,
        color.a,
        color.r,
        color.g,
        color.b
    )
    if finalX and finalY and finalZ
        and (
            math.abs(finalX - goalX) > 0.05
            or math.abs(finalY - goalY) > 0.05
            or math.abs(finalZ - goalZ) > 0.05
        )
    then
        local finalScreenX = isoToScreenX(
            manager.playerIndex,
            finalX,
            finalY,
            finalZ
        ) - manager.x
        local finalScreenY = isoToScreenY(
            manager.playerIndex,
            finalX,
            finalY,
            finalZ
        ) - manager.y
        manager:drawLine2(
            endX,
            endY,
            finalScreenX,
            finalScreenY,
            PATH_FINAL_COLOR.a,
            PATH_FINAL_COLOR.r,
            PATH_FINAL_COLOR.g,
            PATH_FINAL_COLOR.b
        )
        manager:drawLine2(
            finalScreenX - PATH_FINAL_MARKER_HALF_SIZE,
            finalScreenY,
            finalScreenX + PATH_FINAL_MARKER_HALF_SIZE,
            finalScreenY,
            PATH_FINAL_COLOR.a,
            PATH_FINAL_COLOR.r,
            PATH_FINAL_COLOR.g,
            PATH_FINAL_COLOR.b
        )
        manager:drawLine2(
            finalScreenX,
            finalScreenY - PATH_FINAL_MARKER_HALF_SIZE,
            finalScreenX,
            finalScreenY + PATH_FINAL_MARKER_HALF_SIZE,
            PATH_FINAL_COLOR.a,
            PATH_FINAL_COLOR.r,
            PATH_FINAL_COLOR.g,
            PATH_FINAL_COLOR.b
        )
    end
    return startX, startY, endX, endY, currentFinalDistance
end

local function drawPathLabels(manager, lines, startX, startY, endX, endY,
    debugState)
    local lineHeight = getTextManager():getFontHeight(Fonts.debug) + 2
    local labelX = (startX + endX) / 2
    local labelY = math.min(startY, endY)
        - (#lines * lineHeight)
        - 4
    local textColor = debugState.moveBlockReason
        and PATH_BLOCKED_COLOR or PATH_COLOR
    for index = 1, #lines do
        local textWidth = getTextManager():MeasureStringX(
            Fonts.debug,
            lines[index]
        )
        Presentation.DrawOutlinedText(
            manager,
            lines[index],
            labelX - (textWidth / 2),
            labelY + ((index - 1) * lineHeight),
            textColor,
            1,
            Fonts.debug
        )
    end
end

local function drawPathGoal(manager, entry)
    local zombie = entry.zombie
    local debugState = entry.snapshot and (
        entry.snapshot.pathDebugState
            or entry.snapshot.debugState
    )
    local goal = debugState and debugState.moveGoal
    if not zombie or zombie:isDead() or type(goal) ~= 'table' then return end
    if not tonumber(goal.x) or not tonumber(goal.y) or not tonumber(goal.z) then
        return
    end
    local startX, startY, endX, endY, currentFinalDistance = drawPathGeometry(
        manager,
        zombie,
        goal,
        debugState
    )
    local lines = Renderer.BuildPathDebugLines(
        debugState,
        currentFinalDistance
    )
    drawPathLabels(
        manager,
        lines,
        startX,
        startY,
        endX,
        endY,
        debugState
    )
end

Internal.DrawPathGoal = drawPathGoal
end
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CombatDebug_Zombies"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_ZombieDebug"
require "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer_CampDebug"
do -- [folded from PNC_NameplateRenderer_Api]
local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal
local Diagnostics = PNC.PerformanceScalingDiagnostics
local Presentation = PNC.NameplatePresentation
local Scopes = PNC.NameplateScopes
local scopeVisible = Internal.ScopeVisible
local drawPathGoal = Internal.DrawPathGoal
local drawCombatDebug = Renderer.RenderCombatDebug
local drawZombieDebug = Renderer.RenderZombieDebug
local drawSeatingDebug = Renderer.RenderSeatingDebug
local drawCampResourceDebug = Renderer.RenderCampResourceDebug
local drawCampResourceHover = Renderer.DrawCampResourceHover
local drawDebugOnly = Internal.DrawDebugOnly
local drawLive = Internal.DrawLive

function Renderer.Render(manager, settings)
    if Diagnostics then
        Diagnostics.Increment("UI.NameplateRenderCalls")
    end
    if not settings.enabled or not manager.player then
        manager:clearStencilRect()
        return
    end

    local metrics = Presentation.ScaleFor(manager.playerIndex)
    local currentTime = getTimeInMillis()
    local campHover = settings.showCampDebug
        and { distance = nil, resource = nil } or nil
    local drawnCamps = {}
    if Diagnostics then
        local entryCount = 0
        for _, _ in pairs(manager.entries) do entryCount = entryCount + 1 end
        Diagnostics.Increment("UI.NameplateEntriesRendered", entryCount)
    end
    if settings.showPathDebug then
        for _, entry in pairs(manager.entries) do
            if not entry.debugOnly
                and scopeVisible(entry, Scopes.DEBUG, true)
            then
                drawPathGoal(manager, entry)
            end
        end
    end
    if settings.showCombatDebug then
        local clientState = PNC.Network and PNC.Network.ClientState or nil
        local combatRenderState = {
            usedLabelRects = {},
            selectedId = clientState and clientState.unifiedAIDebug
                and tostring(clientState.unifiedAIDebug.selectedId or "") or "",
            mouseX = (type(getMouseX) == "function" and tonumber(getMouseX()) or -9999)
                - (tonumber(manager.x) or 0),
            mouseY = (type(getMouseY) == "function" and tonumber(getMouseY()) or -9999)
                - (tonumber(manager.y) or 0),
        }
        for _, entry in pairs(manager.entries) do
            if not entry.debugOnly
                and scopeVisible(entry, Scopes.DEBUG, true)
            then
                drawCombatDebug(manager, entry, settings, combatRenderState)
            end
        end
        if type(Renderer.RenderCombatZombieThoughts) == "function" then
            Renderer.RenderCombatZombieThoughts(manager, settings, combatRenderState)
        end
    end
    if settings.showZombieDebug then
        local drawnZombieDebug = {}
        local now = getTimeInMillis()
        for _, entry in pairs(manager.entries) do
            if not entry.debugOnly
                and scopeVisible(entry, Scopes.DEBUG, true)
            then
                drawZombieDebug(
                    manager,
                    entry,
                    drawnZombieDebug,
                    now
                )
            end
        end
    end
    if (settings.showNameplateDebug or settings.showAIDebug)
        or settings.showCampDebug
    then
        for _, entry in pairs(manager.entries) do
            if not entry.debugOnly
                and scopeVisible(entry, Scopes.DEBUG, true)
            then
                drawSeatingDebug(manager, entry)
                if campHover then
                    drawCampResourceDebug(
                        manager, entry, campHover, drawnCamps)
                end
            end
        end
    end
    if campHover and campHover.resource then
        drawCampResourceHover(manager, campHover.resource)
    end
    for _, entry in pairs(manager.entries) do
        if entry.debugOnly then
            drawDebugOnly(manager, entry, metrics)
        else
            drawLive(manager, entry, metrics, currentTime, settings)
        end
    end
    manager:clearStencilRect()
end
end
return Renderer
