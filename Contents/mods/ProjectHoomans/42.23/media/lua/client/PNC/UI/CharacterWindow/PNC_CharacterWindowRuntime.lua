-- Domain registration: UI. Ordered startup only; no gameplay policy.
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Shared"
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Info"
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Dossier"
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Interactions"
do -- [folded from PNC_CharacterWindow_Skills]
PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}

require "PNC/UI/Knowledge/PNC_KnowledgePresentation"

local Tabs = PNC.CharacterWindowTabs
local Catalog = PNC.SkillCatalog
local Shared = PNC.CharacterWindowShared
local KnowledgePresentation = PNC.KnowledgePresentation
local ClientState = PNC.Network.ClientState

local filledTexture
local borderTexture
local separatorTexture

local function loadTextures()
    if filledTexture ~= nil then return end
    filledTexture = getTexture("media/ui/SkillPanel/SkillUnit_Fill.png")
    borderTexture = getTexture("media/ui/SkillPanel/SkillUnit_Border.png")
    separatorTexture = getTexture("media/ui/XpSystemUI/SkillBarSeparator.png")
end

local function drawSkillUnits(view, level, x, y, unit, spacing)
    local i
    for i = 0, 9 do
        local drawX = x + i * (unit + spacing)
        if i < level and filledTexture then
            view:drawTextureScaled(filledTexture, drawX, y, unit, unit, 1, 1, 0.89, 0.38)
        elseif i < level then
            view:drawRect(drawX + 1, y + 1, unit - 2, unit - 2, 1, 1, 0.89, 0.38)
        end
        if borderTexture then
            local shade = i < level and 0.95 or 0.25
            view:drawTextureScaled(borderTexture, drawX, y, unit, unit, 1, shade, shade, shade)
        else
            view:drawRectBorder(drawX, y, unit, unit, 0.9, i < level and 0.95 or 0.25, i < level and 0.86 or 0.25, i < level and 0.42 or 0.25)
        end
    end
end

function Tabs.RenderSkills(view, snapshot, payload, topY)
    loadTextures()
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local groups = Catalog and Catalog.GetGroups and Catalog.GetGroups() or {}
    local skillLevels = resolved.skillLevels or {}
    local knowledge = ClientState.npcKnowledge and ClientState.npcKnowledge[view.npcId] or nil
    local padding = 12
    local y = topY
    local i
    local j
    local group
    local skill
    local fontHeight = getTextManager():getFontHeight(UIFont.Small)
    local scrollWidth = view.vscroll and view.vscroll:getWidth() or 0
    local right = view.width - padding - scrollWidth
    local spacing = Shared.Clamp(getCore and getCore():getOptionFontSizeReal() or 2, 1, 4)
    local unit = Shared.Clamp(math.floor((view.width * .42 - spacing * 9) / 10), 7, 14)
    local barX = right - (unit * 10 + spacing * 9)
    local rowHeight = math.max(fontHeight, unit) + 5
    local labelX = padding + 22

    for i = 1, #groups do
        group = groups[i]
        view:drawText(group.display, padding + 8, y, 1, 1, 1, 1, UIFont.Small)
        y = y + fontHeight + 3
        if separatorTexture then
            view:drawTextureScaled(separatorTexture, padding, y, right - padding, 2, 1, 1, 1, 1)
        else
            view:drawRect(padding, y, right - padding, 1, 0.6, 0.4, 0.4, 0.4)
        end
        y = y + 7
        for j = 1, #(group.skills or {}) do
            skill = group.skills[j]
            local unlocked = KnowledgePresentation.IsKnown(knowledge, "skill." .. tostring(skill.id))
            local level = unlocked and Shared.Clamp(math.floor(tonumber(skillLevels[skill.id]) or 0), 0, 10) or 0
            local label = PsychopatzCore.UI.Layout.Ellipsize(skill.display, UIFont.Small, math.max(60, barX - labelX - 10))
            view:drawText(label, labelX, y, unlocked and 0.9 or 0.5, unlocked and 0.9 or 0.5, unlocked and 0.9 or 0.5, 1, UIFont.Small)
            if unlocked then
                drawSkillUnits(view, level, barX, y + math.floor((fontHeight - unit) / 2), unit, spacing)
            else
                view:drawText(Shared.Text("UI_PNC_Character_Skills_Locked", "LOCKED"), barX, y, 0.7, 0.55, 0.18, 1, UIFont.Small)
            end
            y = y + rowHeight
        end
        y = y + 9
    end
    if #groups == 0 then
        view:drawTextCentre(Shared.Text("UI_PNC_Character_Skills_NoData", "No skill data available"), view.width / 2, y + 30, 0.7, 0.7, 0.7, 1, UIFont.Small)
        y = y + 60
    end
    return y
end
end
require "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health"
do -- [folded from PNC_CharacterWindow_Protection]
PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}

local Tabs = PNC.CharacterWindowTabs
local Shared = PNC.CharacterWindowShared

function Tabs.RenderProtection(view, snapshot, payload, topY)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local rows = Shared.BuildClothingRows(snapshot, payload, view.npcId)
    local protection = Shared.BuildBodyProtection(view.npcId, snapshot, payload, rows)
    local padding = 12
    local bodyWidth = Shared.Clamp(math.floor(view.width * 0.27), 96, 145)
    local bodyHeight = math.min(280, math.max(180, view.height - padding * 2))
    local contentX = padding + bodyWidth + 18
    local contentWidth = math.max(150, view.width - contentX - padding)
    local fontHeight = getTextManager():getFontHeight(UIFont.Small)
    local y = topY
    local i

    Shared.DrawBodyMap(view, resolved.isFemale == true, padding, padding, bodyWidth, bodyHeight, protection, Shared.ProtectionColor)

    y = Shared.DrawSection(view, Shared.Text("UI_PNC_Character_Protection_Section", "Clothing Protection"), contentX, y, contentWidth)
    y = Shared.DrawBar(view, Shared.Text("UI_PNC_Character_Protection_AverageBite", "Average Bite Defense"), protection.biteAverage, 100, contentX, y, contentWidth, { r = 0.68, g = 0.3, b = 0.2 })
    y = Shared.DrawBar(view, Shared.Text("UI_PNC_Character_Protection_AverageScratch", "Average Scratch Defense"), protection.scratchAverage, 100, contentX, y, contentWidth, { r = 0.72, g = 0.58, b = 0.22 })

    local biteWidth = math.min(56, math.floor(contentWidth * 0.2))
    local scratchWidth = math.min(64, math.floor(contentWidth * 0.22))
    local partWidth = math.max(72, contentWidth - biteWidth - scratchWidth)
    view:drawText(Shared.Text("UI_PNC_Character_Protection_Part", "Part"), contentX, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    view:drawTextRight(Shared.Text("UI_PNC_Character_Protection_Bite", "Bite"), contentX + partWidth + biteWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    view:drawTextRight(Shared.Text("UI_PNC_Character_Protection_Scratch", "Scratch"), contentX + contentWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    y = y + fontHeight + 3
    for _, definition in ipairs(Shared.BodyParts) do
        local entry = protection[definition.id]
        local br, bg, bb = Shared.ProtectionColor(entry.bite)
        local sr, sg, sb = Shared.ProtectionColor(entry.scratch)
        view:drawText(Shared.Text(definition.labelKey, definition.label), contentX, y, 0.9, 0.9, 0.9, 1, UIFont.Small)
        view:drawTextRight(tostring(Shared.Round(entry.bite, 0)) .. "%", contentX + partWidth + biteWidth, y, br, bg, bb, 1, UIFont.Small)
        view:drawTextRight(tostring(Shared.Round(entry.scratch, 0)) .. "%", contentX + contentWidth, y, sr, sg, sb, 1, UIFont.Small)
        y = y + fontHeight + 2
    end

    y = y + 7
    y = Shared.DrawSection(view, Shared.Text("UI_PNC_Character_Protection_WornItems", "Worn Items"), contentX, y, contentWidth)
    if #rows == 0 then
        view:drawText(Shared.Text("UI_PNC_Character_Protection_NoClothing", "No protective clothing equipped."), contentX, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        y = y + fontHeight + 8
    else
        local valueWidth = math.min(66, math.floor(contentWidth * 0.22))
        local itemWidth = math.max(70, contentWidth - valueWidth * 2 - 12)
        view:drawText(Shared.Text("UI_PNC_Character_Protection_Item", "Item"), contentX, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        view:drawTextRight(Shared.Text("UI_PNC_Character_Protection_Condition", "Condition"), contentX + itemWidth + valueWidth, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        view:drawTextRight(Shared.Text("UI_PNC_Character_Protection_Holes", "Holes"), contentX + contentWidth, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        y = y + fontHeight + 3
        view:drawRect(contentX, y, contentWidth, 1, 0.55, 0.4, 0.4, 0.4)
        y = y + 5
        for i = 1, #rows do
            local row = rows[i]
            local label = PsychopatzCore.UI.Layout.Ellipsize(row.name .. " (" .. row.location .. ")", UIFont.Small, itemWidth - 8)
            view:drawText(label, contentX, y, 0.88, 0.88, 0.88, 1, UIFont.Small)
            local condition = row.conditionMax > 0 and tostring(Shared.Round(row.condition, 0)) .. "/" .. tostring(Shared.Round(row.conditionMax, 0)) or "-"
            view:drawTextRight(condition, contentX + itemWidth + valueWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
            view:drawTextRight(tostring(row.holes or 0), contentX + contentWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
            y = y + fontHeight + 5
        end
    end

    return math.max(y, padding + bodyHeight) + 12
end
end
do -- [folded from PNC_CharacterWindow_Temperature]
PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}

local Tabs = PNC.CharacterWindowTabs
local Shared = PNC.CharacterWindowShared

function Tabs.RenderTemperature(view, snapshot, payload, topY)
    local resolved = Shared.GetSnapshot(snapshot, payload)
    local rows = Shared.BuildClothingRows(snapshot, payload, view.npcId)
    local insulation = Shared.BuildBodyInsulation(view.npcId, snapshot, payload, rows)
    local thermal = Shared.GetThermalState(view.npcId)
    local bodyHealth = resolved.bodyHealth
        or payload and payload.health and payload.health.body or {}
    local infection = bodyHealth and bodyHealth.infection or nil
    local infectionTemperature = infection and infection.active == true
        and tonumber(infection.temperatureC) or nil
    local padding = 12
    local bodyWidth = Shared.Clamp(math.floor(view.width * 0.27), 96, 145)
    local bodyHeight = math.min(280, math.max(180, view.height - padding * 2))
    local contentX = padding + bodyWidth + 18
    local contentWidth = math.max(150, view.width - contentX - padding)
    local fontHeight = getTextManager():getFontHeight(UIFont.Small)
    local y = topY
    local i

    Shared.DrawBodyMap(view, resolved.isFemale == true, padding, padding, bodyWidth, bodyHeight, insulation, Shared.TemperatureColor)

    y = Shared.DrawSection(view, Shared.Text("UI_PNC_Character_Temperature_Section", "Body Temperature"), contentX, y, contentWidth)
    if infectionTemperature or thermal and thermal.coreTemperature then
        local coreTemperature = infectionTemperature or thermal.coreTemperature
        y = Shared.DrawBar(view, Shared.Text("UI_PNC_Character_Temperature_Core", "Core Temperature"), coreTemperature, 42, contentX, y, contentWidth, { r = 0.82, g = 0.34, b = 0.18 })
        y = Shared.DrawLabelValue(view, Shared.Text("UI_PNC_Character_Temperature_Reading", "Reading"), tostring(Shared.Round(coreTemperature, 1)) .. " C", contentX, y + 2, 92)
        y = Shared.DrawLabelValue(view, Shared.Text("UI_PNC_Character_Temperature_HeatOutput", "Heat Output"),
            infectionTemperature and tostring(Shared.Round(tonumber(infection.fever) or 0, 0)) .. "% fever"
                or tostring(Shared.Round((thermal.heatGenerationUI or 0) * 100, 0)) .. "%",
            contentX, y, 92)
        if infectionTemperature then
            y = Shared.DrawLabelValue(view, Shared.Text("UI_PNC_Character_Temperature_Infection", "Infection"),
                tostring(infection.stage or "incubating"), contentX, y, 92)
        end
    else
        view:drawText(Shared.Text("UI_PNC_Character_Temperature_TelemetryHint", "Live temperature telemetry is available while this NPC is loaded."), contentX, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        y = y + fontHeight + 10
    end

    y = Shared.DrawSection(view, Shared.Text("UI_PNC_Character_Temperature_InsulationSection", "Clothing Insulation"), contentX, y, contentWidth)
    y = Shared.DrawBar(view, Shared.Text("UI_PNC_Character_Temperature_AverageInsulation", "Average Insulation"), insulation.insulationAverage * 100, 100, contentX, y, contentWidth, { r = 0.76, g = 0.42, b = 0.18 })
    y = Shared.DrawBar(view, Shared.Text("UI_PNC_Character_Temperature_AverageWind", "Average Wind Resistance"), insulation.windAverage * 100, 100, contentX, y, contentWidth, { r = 0.32, g = 0.57, b = 0.75 })

    local warmthWidth = math.min(64, math.floor(contentWidth * 0.22))
    local windWidth = math.min(56, math.floor(contentWidth * 0.2))
    local partWidth = math.max(72, contentWidth - warmthWidth - windWidth)
    view:drawText(Shared.Text("UI_PNC_Character_Temperature_Part", "Part"), contentX, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    view:drawTextRight(Shared.Text("UI_PNC_Character_Temperature_Warmth", "Warmth"), contentX + partWidth + warmthWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    view:drawTextRight(Shared.Text("UI_PNC_Character_Temperature_Wind", "Wind"), contentX + contentWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
    y = y + fontHeight + 3
    for _, definition in ipairs(Shared.BodyParts) do
        local entry = insulation[definition.id]
        local r, g, b = Shared.TemperatureColor(entry.insulation)
        view:drawText(Shared.Text(definition.labelKey, definition.label), contentX, y, 0.9, 0.9, 0.9, 1, UIFont.Small)
        view:drawTextRight(tostring(Shared.Round(entry.insulation * 100, 0)) .. "%", contentX + partWidth + warmthWidth, y, r, g, b, 1, UIFont.Small)
        view:drawTextRight(tostring(Shared.Round(entry.wind * 100, 0)) .. "%", contentX + contentWidth, y, 0.42, 0.7, 0.92, 1, UIFont.Small)
        y = y + fontHeight + 2
    end

    y = y + 7
    y = Shared.DrawSection(view, Shared.Text("UI_PNC_Character_Temperature_WornItems", "Worn Items"), contentX, y, contentWidth)
    if #rows == 0 then
        view:drawText(Shared.Text("UI_PNC_Character_Temperature_NoClothing", "No insulating clothing equipped."), contentX, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        y = y + fontHeight + 8
    else
        local valueWidth = math.min(62, math.floor(contentWidth * 0.2))
        local itemWidth = math.max(70, contentWidth - valueWidth * 2 - 12)
        view:drawText(Shared.Text("UI_PNC_Character_Temperature_Garment", "Garment"), contentX, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        view:drawTextRight(Shared.Text("UI_PNC_Character_Temperature_Condition", "Condition"), contentX + itemWidth + valueWidth, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        view:drawTextRight(Shared.Text("UI_PNC_Character_Temperature_Wet", "Wet"), contentX + contentWidth, y, 0.72, 0.72, 0.72, 1, UIFont.Small)
        y = y + fontHeight + 3
        view:drawRect(contentX, y, contentWidth, 1, 0.55, 0.4, 0.4, 0.4)
        y = y + 5
        for i = 1, #rows do
            local row = rows[i]
            local label = PsychopatzCore.UI.Layout.Ellipsize(row.name, UIFont.Small, itemWidth - 8)
            view:drawText(label, contentX, y, 0.88, 0.88, 0.88, 1, UIFont.Small)
            local condition = row.conditionMax > 0 and tostring(Shared.Round(row.condition, 0)) .. "/" .. tostring(Shared.Round(row.conditionMax, 0)) or "-"
            view:drawTextRight(condition, contentX + itemWidth + valueWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
            view:drawTextRight(tostring(Shared.Round(row.wetness or 0, 0)) .. "%", contentX + contentWidth, y, 0.78, 0.78, 0.78, 1, UIFont.Small)
            y = y + fontHeight + 5
        end
    end

    return math.max(y, padding + bodyHeight) + 12
end
end
require "PNC/UI/CharacterWindow/PNC_CharacterWindow"
