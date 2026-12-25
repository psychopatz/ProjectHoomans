-- PNC_NameplateRenderer_CombatDebug_Labels.lua
-- Zombie attacker markers and combat debug text overlay layout.

local Renderer = PNC.NameplateRenderer
local Internal = Renderer.Internal
local C = Internal.CombatDebugColors
local Presentation = PNC.NameplatePresentation
local Fonts = Presentation.Fonts
local rounded = Internal.Rounded
local screenPoint = Internal.ScreenPoint
local drawWorldLine = Internal.DrawWorldLine
local drawWorldMarker = Internal.DrawWorldMarker

local function resolveZombieAttacker(attacker)
    local onlineID
    local zombieId
    local zombie
    if type(attacker) ~= "table" then return nil end
    onlineID = tonumber(attacker.onlineID)
    if onlineID and onlineID >= 0
        and PNC.Network
        and PNC.Network.FindZombieByOnlineID
    then
        zombie =
            PNC.Network.FindZombieByOnlineID(onlineID)
        if zombie then return zombie end
    end
    zombieId = attacker.zombieId
    if zombieId
        and PNC.Perception
        and PNC.Perception.FindZombieByID
    then
        return PNC.Perception.FindZombieByID(zombieId)
    end
    return nil
end

local function drawZombieAttackerDebug(
    manager,
    npcBody,
    attacker
)
    local zombie
    local x
    local y
    local z
    local npcX
    local npcY
    local npcZ
    local distance
    local screenX
    local screenY
    local lineHeight
    local firstLine
    local secondLine
    if not npcBody or type(attacker) ~= "table" then
        return
    end
    zombie = resolveZombieAttacker(attacker)
    if zombie and zombie.isDead and zombie:isDead() then
        zombie = nil
    end
    x = zombie and zombie:getX() or tonumber(attacker.x)
    y = zombie and zombie:getY() or tonumber(attacker.y)
    z = zombie and zombie:getZ() or tonumber(attacker.z)
    if not x or not y or z == nil then return end
    npcX = npcBody:getX()
    npcY = npcBody:getY()
    npcZ = npcBody:getZ()
    distance = math.sqrt(
        ((x - npcX) * (x - npcX))
            + ((y - npcY) * (y - npcY))
    )
    drawWorldLine(
        manager,
        x,
        y,
        z,
        npcX,
        npcY,
        npcZ,
        C.ZOMBIE_ATTACKER_COLOR
    )
    drawWorldMarker(
        manager,
        x,
        y,
        z,
        C.ZOMBIE_ATTACKER_COLOR,
        C.COMBAT_MARKER_HALF_SIZE + 4
    )
    screenX, screenY = screenPoint(manager, x, y, z)
    lineHeight =
        getTextManager():getFontHeight(Fonts.debug) + 2
    firstLine = "ZED -> "
        .. tostring(
            attacker.targetName
                or attacker.targetId
                or "Unknown survivor"
        )
        .. " | zed="
        .. tostring(attacker.zombieId or attacker.onlineID or "?")
        .. " phase=" .. tostring(attacker.phase or "-")
        .. " d=" .. tostring(rounded(distance, 2) or "-")
        .. " age=" .. tostring(
            math.floor(tonumber(attacker.ageMs) or 0)
        ) .. "ms"
    secondLine = "state="
        .. tostring(
            zombie and zombie.getActionStateName
                and zombie:getActionStateName()
                or attacker.actionState or "-"
        )
        .. " bump="
        .. tostring(
            zombie and zombie.getBumpType
                and zombie:getBumpType()
                or attacker.bumpType or "-"
        )
        .. " path2="
        .. tostring(
            zombie and zombie.getPath2
                and zombie:getPath2() ~= nil
                or attacker.path2Active == true
        )
    Presentation.DrawOutlinedText(
        manager,
        firstLine,
        screenX + 16,
        screenY - lineHeight,
        C.ZOMBIE_ATTACKER_COLOR,
        1,
        Fonts.debug
    )
    Presentation.DrawOutlinedText(
        manager,
        secondLine,
        screenX + 16,
        screenY,
        C.ZOMBIE_ATTACKER_COLOR,
        1,
        Fonts.debug
    )
end

local function appendCombatAnimationLines(lines, zombie, debugState)
    if type(debugState.action) ~= 'table' then return end
    lines[#lines + 1] = Renderer.BuildBodyAnimationDebugLine(
        zombie,
        debugState.action
    )
    local trackLine = Renderer.BuildAnimationTrackDebugLine(zombie)
    if trackLine then lines[#lines + 1] = trackLine end
    local traceLine = Renderer.BuildAnimationTraceDebugLine(zombie)
    if traceLine then lines[#lines + 1] = traceLine end
end

local function combatTextColor(debugState, line)
    if string.sub(line, 1, 8) == 'DEFENSE ' then
        return C.COMBAT_DEFENSE_COLOR
    end
    if string.sub(line, 1, 5) == 'ANIM '
        or string.sub(line, 1, 6) == 'TRACK '
    then
        return C.DEBUG_COLOR
    end
    if debugState.fireLaneSafe == false then
        return C.COMBAT_UNSAFE_COLOR
    end
    if debugState.decision
        and string.find(
            tostring(debugState.decision),
            'retreat',
            1,
            true
        )
    then
        return C.COMBAT_AIM_COLOR
    end
    return C.COMBAT_CONE_COLOR
end

local function measureMaxLineWidth(lines, font)
    local tm = getTextManager and getTextManager() or nil
    local maxWidth = 0
    local i
    for i = 1, #lines do
        local text = tostring(lines[i] or "")
        local w
        if tm and type(tm.MeasureStringX) == "function" then
            w = tonumber(tm:MeasureStringX(font, text)) or 0
        else
            w = #text * 7
        end
        if w > maxWidth then maxWidth = w end
    end
    return maxWidth
end

local function resolveAntiOverlapY(x, y, width, height, usedRects)
    if type(usedRects) ~= "table" then return y end
    local shiftedY = y
    local tries = 0
    while tries < 8 do
        local overlap = false
        for i = 1, #usedRects do
            local rect = usedRects[i]
            if x < rect.x + rect.w
                and x + width > rect.x
                and shiftedY < rect.y + rect.h
                and shiftedY + height > rect.y
            then
                shiftedY = rect.y + rect.h + 2
                overlap = true
                break
            end
        end
        if not overlap then break end
        tries = tries + 1
    end
    usedRects[#usedRects + 1] = {
        x = x, y = shiftedY, w = width, h = height,
    }
    return shiftedY
end

local function drawCombatText(manager, zombie, debugState, lines, opts)
    if type(lines) ~= "table" or #lines <= 0 then return end
    opts = type(opts) == "table" and opts or nil
    local screenX, screenY = screenPoint(
        manager,
        zombie:getX(),
        zombie:getY(),
        zombie:getZ()
    )
    local lineHeight = getTextManager():getFontHeight(Fonts.debug) + 2
    local boxX = screenX + 18
    local labelY = screenY + 18 + (tonumber(opts and opts.yOffset) or 0)
    local boxWidth = measureMaxLineWidth(lines, Fonts.debug) + 10
    local boxHeight = (#lines * lineHeight) + 4
    if opts and type(opts.usedLabelRects) == "table" then
        labelY = resolveAntiOverlapY(
            boxX - 4,
            labelY - 2,
            boxWidth,
            boxHeight,
            opts.usedLabelRects
        ) + 2
    end
    if type(manager.drawRect) == "function" then
        manager:drawRect(boxX - 4, labelY - 2, boxWidth, boxHeight, 0.72, 0.04, 0.06, 0.09)
    end
    for index = 1, #lines do
        Presentation.DrawOutlinedText(
            manager,
            lines[index],
            boxX,
            labelY + ((index - 1) * lineHeight),
            combatTextColor(debugState, lines[index]),
            1,
            Fonts.debug
        )
    end
end

Internal.ResolveZombieAttacker = resolveZombieAttacker
Internal.DrawZombieAttackerDebug = drawZombieAttackerDebug
Internal.AppendCombatAnimationLines = appendCombatAnimationLines
Internal.CombatTextColor = combatTextColor
Internal.DrawCombatText = drawCombatText
