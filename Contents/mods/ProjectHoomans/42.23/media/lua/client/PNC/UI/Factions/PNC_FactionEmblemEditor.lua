-- Unified player-facing layered faction banner creator.
-- Operates 100% on the canonical PsychopatzCore.FactionEmblems schema and
-- PsychopatzCore.FactionEmblemRenderer banner pipeline. Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/PsychopatzUI"
require "ISUI/ISComboBox"
require "PNC/Core/Factions/PNC_FactionEmblems"
require "PNC/UI/Factions/PNC_FactionEmblemRenderer"

PNC = PNC or {}
PNC.FactionEmblemEditor = PNC.FactionEmblemEditor or {}

local Editor = PNC.FactionEmblemEditor
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Emblems = PNC.FactionEmblems
local Renderer = PNC.FactionEmblemRenderer

local floor, max, min = math.floor, math.max, math.min

local PRESET_ARCHETYPES = {
    { id = "settler", label = "Settler" },
    { id = "trader", label = "Trader" },
    { id = "looter", label = "Raider" },
    { id = "refugee", label = "Refugee" },
}

local SCALE_OPTIONS = {
    { label = "XS", value = 0.35 },
    { label = "S", value = 0.50 },
    { label = "M", value = 0.70 },
    { label = "L", value = 0.85 },
    { label = "XL", value = 1.00 },
}

local OFFSET_STEP = 0.05
local OFFSET_LIMIT = 0.35

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function clampOffset(v)
    local n = tonumber(v) or 0
    if n < -OFFSET_LIMIT then return -OFFSET_LIMIT end
    if n > OFFSET_LIMIT then return OFFSET_LIMIT end
    return floor(n * 100 + 0.5) / 100
end

local function snapScale(v)
    local target = tonumber(v) or 0.70
    local best = SCALE_OPTIONS[3].value
    local bestDist = math.huge
    for i = 1, #SCALE_OPTIONS do
        local d = math.abs(SCALE_OPTIONS[i].value - target)
        if d < bestDist then
            bestDist = d
            best = SCALE_OPTIONS[i].value
        end
    end
    return best
end

local function formatOffset(x, y)
    return string.format("%.2f, %.2f", tonumber(x) or 0, tonumber(y) or 0)
end

ISPNCFactionEmblemEditor = PsychopatzWindow:derive("ISPNCFactionEmblemEditor")

local function addCombo(owner, callback)
    local combo = ISComboBox:new(0, 0, 120, 26, owner, callback)
    combo:initialise()
    combo:instantiate()
    owner:addChild(combo)
    return combo
end

local function populate(combo, values, includeNone)
    if includeNone then
        combo:addOptionWithData(tr("UI_PNC_Emblem_None", "(none)"), false)
    end
    for index = 1, #values do
        combo:addOptionWithData(values[index], values[index])
    end
end

local function selectData(combo, data)
    if combo and combo.selectData then combo:selectData(data) end
end

local function makeButton(owner, id, title, variant)
    return UI.CreateButton(owner, {
        id = id,
        title = title,
        target = owner,
        onclick = ISPNCFactionEmblemEditor.onButton,
        variant = variant or "quiet",
    })
end

function ISPNCFactionEmblemEditor:initialise()
    PsychopatzWindow.initialise(self)
    self.layerOffsets = {
        { x = 0, y = 0 },
        { x = -0.08, y = -0.08 },
        { x = 0.08, y = 0.08 },
    }
    self.useFieldCloth = true
    self.windMode = "calm"
    self.randomCount = 0
end

function ISPNCFactionEmblemEditor:createChildren()
    PsychopatzWindow.createChildren(self)

    -- Archetype starter preset pills.
    self.presetButtons = {}
    for i = 1, #PRESET_ARCHETYPES do
        local p = PRESET_ARCHETYPES[i]
        self.presetButtons[i] = makeButton(self, "preset_" .. p.id, p.label, "quiet")
    end

    -- Background field controls.
    self.backgroundCombo = addCombo(self, ISPNCFactionEmblemEditor.onChanged)
    populate(self.backgroundCombo, Emblems.COLOR_IDS, false)
    self.swapButton = makeButton(self, "swap_colors", tr("UI_PNC_Emblem_SwapColors", "Swap BG/FG"), "quiet")

    -- Layer 1..MAX_LAYERS controls with offset nudges, clear, and z-order swap.
    self.layerControls = {}
    for index = 1, Emblems.MAX_LAYERS do
        local row = {
            symbol = addCombo(self, ISPNCFactionEmblemEditor.onChanged),
            color = addCombo(self, ISPNCFactionEmblemEditor.onChanged),
            scale = addCombo(self, ISPNCFactionEmblemEditor.onChanged),
            clearBtn = makeButton(self, "clear_" .. tostring(index), "X", "danger"),
            leftBtn = makeButton(self, "nudge_l_" .. tostring(index), "<", "quiet"),
            rightBtn = makeButton(self, "nudge_r_" .. tostring(index), ">", "quiet"),
            upBtn = makeButton(self, "nudge_u_" .. tostring(index), "^", "quiet"),
            downBtn = makeButton(self, "nudge_d_" .. tostring(index), "v", "quiet"),
            centerBtn = makeButton(self, "center_" .. tostring(index), "C", "quiet"),
            orderUpBtn = index > 1
                and makeButton(self, "raise_" .. tostring(index), "Up", "quiet")
                or nil,
        }
        populate(row.symbol, Emblems.SYMBOL_IDS, true)
        populate(row.color, Emblems.COLOR_IDS, false)
        for s = 1, #SCALE_OPTIONS do
            row.scale:addOptionWithData(SCALE_OPTIONS[s].label, SCALE_OPTIONS[s].value)
        end
        self.layerControls[index] = row
    end

    -- Live preview stage toggles.
    self.clothButton = makeButton(self, "toggle_cloth", "Cloth: Field", "quiet")
    self.windButton = makeButton(self, "toggle_wind", "Wind: Calm", "quiet")

    -- Footer action buttons.
    self.randomButton = makeButton(self, "randomize", tr("UI_PNC_Emblem_Randomize", "Randomize"), "quiet")
    self.contrastButton = makeButton(self, "fix_contrast", tr("UI_PNC_Emblem_FixContrast", "Fix Contrast"), "quiet")
    self.saveButton = makeButton(self, "save", tr("UI_PNC_Emblem_Save", "Save Banner"), "success")
    self.cancelButton = makeButton(self, "cancel", tr("UI_PNC_Cancel", "Cancel"), "danger")

    self:setEmblem(self.initialEmblem)
    self:requestResponsiveLayout(true)
end

function ISPNCFactionEmblemEditor:setEmblem(value)
    self.emblem = Emblems.Normalize(value, self.archetypeID, self.seed)
    selectData(self.backgroundCombo, self.emblem.backgroundColorID)
    self.layerOffsets = self.layerOffsets or {}
    for index = 1, Emblems.MAX_LAYERS do
        local layer = self.emblem.layers[index]
        local row = self.layerControls[index]
        selectData(row.symbol, layer and layer.symbolID or false)
        selectData(row.color, layer and layer.colorID or "white")
        selectData(row.scale, snapScale(layer and layer.scale or 0.70))
        if layer then
            self.layerOffsets[index] = {
                x = clampOffset(layer.offsetX),
                y = clampOffset(layer.offsetY),
            }
        else
            self.layerOffsets[index] = { x = 0, y = 0 }
        end
    end
end

function ISPNCFactionEmblemEditor:buildEmblem()
    local layers = {}
    for index = 1, Emblems.MAX_LAYERS do
        local row = self.layerControls[index]
        local symbolID = row.symbol:getSelectedData()
        if symbolID then
            local off = self.layerOffsets and self.layerOffsets[index] or { x = 0, y = 0 }
            layers[#layers + 1] = {
                symbolID = symbolID,
                colorID = row.color:getSelectedData(),
                scale = row.scale:getSelectedData(),
                offsetX = clampOffset(off.x),
                offsetY = clampOffset(off.y),
            }
        end
    end
    return Emblems.Normalize({
        backgroundColorID = self.backgroundCombo:getSelectedData(),
        layers = layers,
        revision = self.emblem and self.emblem.revision or 0,
    }, self.archetypeID, self.seed)
end

function ISPNCFactionEmblemEditor:syncToggleLabels()
    if self.clothButton then
        self.clothButton.title = self.useFieldCloth and "Cloth: Field" or "Cloth: Auto"
        if self.clothButton.setTitle then self.clothButton:setTitle(self.clothButton.title) end
    end
    if self.windButton then
        self.windButton.title = (self.windMode == "breeze") and "Wind: Breeze" or "Wind: Calm"
        if self.windButton.setTitle then self.windButton:setTitle(self.windButton.title) end
    end
end

function ISPNCFactionEmblemEditor:onChanged()
    self.emblem = self:buildEmblem()
end

function ISPNCFactionEmblemEditor:applyPreset(archetypeID)
    self.archetypeID = archetypeID or self.archetypeID or "settler"
    self.randomCount = (self.randomCount or 0) + 1
    local seed = tostring(self.seed or "banner") .. ":" .. tostring(archetypeID) .. ":" .. tostring(self.randomCount)
    local generated = Emblems.Generate(self.archetypeID, seed)
    if type(Emblems.EnsureReadableContrast) == "function" then
        generated = Emblems.EnsureReadableContrast(generated)
    end
    generated.revision = self.emblem and self.emblem.revision or 0
    self:setEmblem(generated)
end

function ISPNCFactionEmblemEditor:swapPrimaryColors()
    local cur = self:buildEmblem()
    if not cur.layers or not cur.layers[1] then return end
    local bg = cur.backgroundColorID
    cur.backgroundColorID = cur.layers[1].colorID
    cur.layers[1].colorID = bg
    self:setEmblem(cur)
end

function ISPNCFactionEmblemEditor:swapLayerSlots(idxA, idxB)
    local rowA = self.layerControls[idxA]
    local rowB = self.layerControls[idxB]
    if not rowA or not rowB then return end
    local symA, colA, sclA = rowA.symbol:getSelectedData(), rowA.color:getSelectedData(), rowA.scale:getSelectedData()
    local symB, colB, sclB = rowB.symbol:getSelectedData(), rowB.color:getSelectedData(), rowB.scale:getSelectedData()
    selectData(rowA.symbol, symB)
    selectData(rowA.color, colB)
    selectData(rowA.scale, sclB)
    selectData(rowB.symbol, symA)
    selectData(rowB.color, colA)
    selectData(rowB.scale, sclA)
    local offA = self.layerOffsets[idxA] or { x = 0, y = 0 }
    local offB = self.layerOffsets[idxB] or { x = 0, y = 0 }
    self.layerOffsets[idxA] = { x = offB.x, y = offB.y }
    self.layerOffsets[idxB] = { x = offA.x, y = offA.y }
    self.emblem = self:buildEmblem()
end

function ISPNCFactionEmblemEditor:onButton(button)
    local id = button and button.internal or ""
    if string.sub(id, 1, 7) == "preset_" then
        self:applyPreset(string.sub(id, 8))
        return
    end
    if id == "swap_colors" then
        self:swapPrimaryColors()
        return
    end
    if id == "toggle_cloth" then
        self.useFieldCloth = not self.useFieldCloth
        self:syncToggleLabels()
        return
    end
    if id == "toggle_wind" then
        self.windMode = (self.windMode == "breeze") and "calm" or "breeze"
        self:syncToggleLabels()
        return
    end
    if string.sub(id, 1, 6) == "clear_" then
        local idx = tonumber(string.sub(id, 7))
        if idx and self.layerControls[idx] then
            selectData(self.layerControls[idx].symbol, false)
            self.layerOffsets[idx] = { x = 0, y = 0 }
            self.emblem = self:buildEmblem()
        end
        return
    end
    if string.sub(id, 1, 8) == "nudge_l_" or string.sub(id, 1, 8) == "nudge_r_"
        or string.sub(id, 1, 8) == "nudge_u_" or string.sub(id, 1, 8) == "nudge_d_"
    then
        local dir = string.sub(id, 7, 7)
        local idx = tonumber(string.sub(id, 9))
        if idx and self.layerOffsets[idx] then
            local off = self.layerOffsets[idx]
            if dir == "l" then off.x = clampOffset(off.x - OFFSET_STEP)
            elseif dir == "r" then off.x = clampOffset(off.x + OFFSET_STEP)
            elseif dir == "u" then off.y = clampOffset(off.y - OFFSET_STEP)
            elseif dir == "d" then off.y = clampOffset(off.y + OFFSET_STEP)
            end
            self.emblem = self:buildEmblem()
        end
        return
    end
    if string.sub(id, 1, 7) == "center_" then
        local idx = tonumber(string.sub(id, 8))
        if idx and self.layerOffsets[idx] then
            self.layerOffsets[idx] = { x = 0, y = 0 }
            self.emblem = self:buildEmblem()
        end
        return
    end
    if string.sub(id, 1, 6) == "raise_" then
        local idx = tonumber(string.sub(id, 7))
        if idx and idx > 1 then
            self:swapLayerSlots(idx, idx - 1)
        end
        return
    end
    if id == "randomize" then
        self.seed = tostring(
            (getTimestampMs and getTimestampMs())
                or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
        ) .. ":" .. tostring(self.randomCount or 0)
        self.randomCount = (self.randomCount or 0) + 1
        local generated = Emblems.Generate(self.archetypeID, self.seed)
        if type(Emblems.EnsureReadableContrast) == "function" then
            generated = Emblems.EnsureReadableContrast(generated)
        end
        generated.revision = self.emblem and self.emblem.revision or 0
        self:setEmblem(generated)
        return
    end
    if id == "fix_contrast" then
        if type(Emblems.EnsureReadableContrast) == "function" then
            self:setEmblem(Emblems.EnsureReadableContrast(self:buildEmblem()))
        end
        return
    end
    if id == "save" and self.onSave then
        self.onSave(self:buildEmblem(), self.callbackContext)
    end
    self:close()
end

function ISPNCFactionEmblemEditor:onResponsiveLayout()
    local rect = self:getContentRect({ top = 28, bottom = 12 })
    local scale = self.uiScale or 1
    local padding = Layout.Pixels(10, scale)
    local gap = Layout.Pixels(6, scale)
    local comboH = Layout.Pixels(26, scale)
    local microH = Layout.Pixels(22, scale)
    local btnH = Layout.Pixels(30, scale)
    local left = rect.x + padding
    local top = rect.y + Layout.Pixels(8, scale)

    local previewW = max(Layout.Pixels(230, scale), floor(rect.width * 0.30))
    local previewX = rect.x + rect.width - previewW - padding
    local formW = max(Layout.Pixels(420, scale), rect.width - previewW - padding * 3)

    -- Preset pill bar at top left.
    local presetLabelW = Layout.Pixels(62, scale)
    local presetW = Layout.Pixels(68, scale)
    local px = left + presetLabelW
    for i = 1, #(self.presetButtons or {}) do
        Layout.SetBounds(self.presetButtons[i], px, top, presetW, microH + 2)
        px = px + presetW + gap
    end

    -- Field background row.
    local fieldY = top + Layout.Pixels(34, scale)
    local tagW = Layout.Pixels(26, scale)
    local thumbSz = Layout.Pixels(24, scale)
    local swatchW = Layout.Pixels(16, scale)
    local clearW = Layout.Pixels(24, scale)
    local ctrlX = left + tagW + gap + thumbSz + gap

    local avail = formW - (ctrlX - left) - swatchW - gap - clearW - gap * 3
    local symbolW = max(Layout.Pixels(118, scale), floor(avail * 0.48))
    local rem = avail - symbolW
    local colorW = max(Layout.Pixels(82, scale), floor(rem * 0.56))
    local scaleW = max(Layout.Pixels(56, scale), rem - colorW)

    local bgSwatchX = left + tagW + gap + thumbSz + gap
    Layout.SetBounds(self.backgroundCombo, bgSwatchX + swatchW + gap, fieldY, max(120, colorW + 30), comboH)
    Layout.SetBounds(
        self.swapButton,
        bgSwatchX + swatchW + gap + max(120, colorW + 30) + gap,
        fieldY,
        Layout.Pixels(94, scale),
        comboH
    )

    -- Layer 1..3 rows with thumbnail + combos + offset nudges.
    local layersTop = fieldY + comboH + Layout.Pixels(14, scale)
    local rowH = Layout.Pixels(58, scale)
    local rowCoords = {}
    for index = 1, Emblems.MAX_LAYERS do
        local row = self.layerControls[index]
        local ry = layersTop + (index - 1) * rowH
        local sx = ctrlX
        local swX = sx + symbolW + gap
        local colX = swX + swatchW + gap
        local scX = colX + colorW + gap
        local clX = scX + scaleW + gap
        Layout.SetBounds(row.symbol, sx, ry, symbolW, comboH)
        Layout.SetBounds(row.color, colX, ry, colorW, comboH)
        Layout.SetBounds(row.scale, scX, ry, scaleW, comboH)
        Layout.SetBounds(row.clearBtn, clX, ry, clearW, comboH)

        local subY = ry + comboH + Layout.Pixels(4, scale)
        local nx = sx + Layout.Pixels(34, scale)
        local nudW = Layout.Pixels(24, scale)
        Layout.SetBounds(row.leftBtn, nx, subY, nudW, microH); nx = nx + nudW + 3
        Layout.SetBounds(row.rightBtn, nx, subY, nudW, microH); nx = nx + nudW + 3
        Layout.SetBounds(row.upBtn, nx, subY, nudW, microH); nx = nx + nudW + 3
        Layout.SetBounds(row.downBtn, nx, subY, nudW, microH); nx = nx + nudW + 3
        Layout.SetBounds(row.centerBtn, nx, subY, nudW, microH); nx = nx + nudW + 8
        local readoutX = nx
        if row.orderUpBtn then
            Layout.SetBounds(row.orderUpBtn, clX - Layout.Pixels(14, scale), subY, Layout.Pixels(38, scale), microH)
        end

        rowCoords[index] = {
            y = ry,
            subY = subY,
            thumbX = left + tagW + gap,
            swatchX = swX,
            readoutX = readoutX,
        }
    end

    -- Preview stage card + internal toggle buttons.
    local stageY = fieldY
    local stageH = max(Layout.Pixels(238, scale), (rect.y + rect.height - btnH - Layout.Pixels(22, scale)) - stageY)
    local toggleW = max(Layout.Pixels(92, scale), floor((previewW - padding * 2 - gap) * 0.5))
    local toggleY = stageY + stageH - microH - Layout.Pixels(12, scale)
    Layout.SetBounds(self.clothButton, previewX + padding, toggleY, toggleW, microH + 2)
    Layout.SetBounds(self.windButton, previewX + padding + toggleW + gap, toggleY, toggleW, microH + 2)

    -- Footer buttons.
    local buttonY = rect.y + rect.height - btnH - Layout.Pixels(10, scale)
    local randomW = Layout.Pixels(104, scale)
    local contrastW = Layout.Pixels(108, scale)
    local cancelW = Layout.Pixels(92, scale)
    local saveW = Layout.Pixels(118, scale)
    Layout.SetBounds(self.randomButton, left, buttonY, randomW, btnH)
    Layout.SetBounds(self.contrastButton, left + randomW + gap, buttonY, contrastW, btnH)
    Layout.SetBounds(self.cancelButton, rect.x + rect.width - cancelW - padding, buttonY, cancelW, btnH)
    Layout.SetBounds(self.saveButton, rect.x + rect.width - cancelW - saveW - padding - gap, buttonY, saveW, btnH)

    self.emblemLayout = {
        left = left,
        top = top,
        fieldY = fieldY,
        bgSwatchX = bgSwatchX,
        swatchW = swatchW,
        thumbSz = thumbSz,
        comboH = comboH,
        rowCoords = rowCoords,
        formW = formW,
        previewX = previewX,
        previewWidth = previewW,
        stageY = stageY,
        stageH = stageH,
        toggleY = toggleY,
        buttonY = buttonY,
        layersTop = layersTop,
        rowH = rowH,
        scale = scale,
    }
end

function ISPNCFactionEmblemEditor:render()
    PsychopatzWindow.render(self)
    local layout = self.emblemLayout
    if not layout then return end
    local scale = layout.scale or 1
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    local emblem = self:buildEmblem()
    local primaryColor = Emblems.ResolvePrimaryColor(emblem)
    local bgColor = Emblems.GetColor(emblem.backgroundColorID)

    -- Top bar labels.
    self:drawText("PRESETS", layout.left, layout.top + 4, 0.68, 0.74, 0.78, 0.95, fontTiny)
    self:drawTextRight(
        "REV #" .. tostring(emblem.revision or 0),
        layout.previewX + layout.previewWidth,
        layout.top + 4,
        0.58, 0.66, 0.72, 0.90, fontTiny
    )

    -- Background field row label + color swatch.
    self:drawText(tr("UI_PNC_Emblem_Background", "FIELD"), layout.left, layout.fieldY + 6, 0.84, 0.88, 0.90, 1, fontTiny)
    self:drawRect(layout.bgSwatchX, layout.fieldY + 2, layout.swatchW, layout.comboH - 4, 1, bgColor.r, bgColor.g, bgColor.b)
    self:drawRectBorder(layout.bgSwatchX, layout.fieldY + 2, layout.swatchW, layout.comboH - 4, 0.85, 0.75, 0.78, 0.82)

    -- Subtle divider between Field and Layers.
    self:drawRect(layout.left, layout.layersTop - 8, layout.formW, 1, 0.25, 0.55, 0.65, 0.72)

    -- Layer 1..3 rows with live thumbnails, color swatches, and offset readouts.
    for index = 1, Emblems.MAX_LAYERS do
        local rc = layout.rowCoords[index]
        local row = self.layerControls[index]
        local symID = row.symbol:getSelectedData()
        local colID = row.color:getSelectedData()
        local col = Emblems.GetColor(colID)
        local off = self.layerOffsets and self.layerOffsets[index] or { x = 0, y = 0 }
        local active = (symID ~= false and symID ~= nil)

        self:drawText("L" .. tostring(index), layout.left, rc.y + 6,
            active and 0.90 or 0.45, active and 0.94 or 0.48, active and 0.96 or 0.52, 1, fontSmall)

        -- Thumbnail frame.
        self:drawRect(rc.thumbX, rc.y + 1, layout.thumbSz, layout.thumbSz, 0.92,
            active and bgColor.r or 0.05, active and bgColor.g or 0.06, active and bgColor.b or 0.07)
        self:drawRectBorder(rc.thumbX, rc.y + 1, layout.thumbSz, layout.thumbSz, active and 0.80 or 0.35,
            active and primaryColor.r or 0.35, active and primaryColor.g or 0.38, active and primaryColor.b or 0.42)
        if active and Renderer and type(Renderer.DrawLayerSymbol) == "function" then
            Renderer.DrawLayerSymbol(self, symID, colID, rc.thumbX + 3, rc.y + 4, layout.thumbSz - 6, 0.98)
        else
            self:drawTextCentre("-", rc.thumbX + floor(layout.thumbSz * 0.5), rc.y + 5, 0.45, 0.48, 0.52, 0.8, fontTiny)
        end

        -- Color swatch next to color combo.
        self:drawRect(rc.swatchX, rc.y + 2, layout.swatchW, layout.comboH - 4, active and 1 or 0.35, col.r, col.g, col.b)
        self:drawRectBorder(rc.swatchX, rc.y + 2, layout.swatchW, layout.comboH - 4, active and 0.85 or 0.30, 0.72, 0.76, 0.80)

        -- Position sub-row label + numeric offset readout.
        self:drawText("POS", rc.thumbX + layout.thumbSz + 6, rc.subY + 4,
            active and 0.68 or 0.36, active and 0.74 or 0.40, active and 0.78 or 0.44, 1, fontTiny)
        self:drawText(formatOffset(off.x, off.y), rc.readoutX, rc.subY + 4,
            active and 0.78 or 0.38, active and 0.84 or 0.42, active and 0.88 or 0.46, 1, fontTiny)

        if index < Emblems.MAX_LAYERS then
            self:drawRect(layout.left, rc.y + layout.rowH - 4, layout.formW, 1, 0.14, 0.55, 0.65, 0.72)
        end
    end

    -- Right-side spotlight Preview Stage card.
    local px, py, pw, ph = layout.previewX, layout.stageY, layout.previewWidth, layout.stageH
    self:drawRect(px, py, pw, ph, 0.90, 0.022, 0.030, 0.038)
    self:drawRect(px, py, pw, 2, 0.95, primaryColor.r, primaryColor.g, primaryColor.b)
    self:drawRectBorder(px, py, pw, ph, 0.62, 0.30, 0.42, 0.48)

    self:drawTextCentre(
        tr("UI_PNC_Emblem_Description", "LIVE BANNER PREVIEW"),
        px + floor(pw * 0.5), py + 9, 0.82, 0.88, 0.92, 0.96, fontTiny
    )

    -- Hero animated hanging Banner + compact Map Badge side by side, balanced in stage.
    local bannerW = min(84, max(62, floor(pw * 0.34)))
    local bannerH = min(116, max(88, floor(bannerW * 1.40)))
    local badgeSz = min(58, max(44, floor(pw * 0.24)))
    local pairGap = Layout.Pixels(16, scale)
    local pairW = bannerW + pairGap + badgeSz
    local pairX = px + floor((pw - pairW) * 0.5)
    local availH = max(bannerH + 44, (layout.toggleY - py) - 24)
    local pairY = py + 20 + max(8, floor((availH - (bannerH + 46)) * 0.5))
    local wind = (self.windMode == "breeze") and 0.78 or 0.22
    local nowMs = (getTimestampMs and tonumber(getTimestampMs())) or 0

    if type(Renderer.DrawBanner) == "function" then
        Renderer.DrawBanner(self, emblem, pairX, pairY, bannerW, bannerH, {
            alpha = 1.0,
            dropProgress = 1.0,
            wind = wind,
            nowMs = nowMs,
            useEmblemBackground = self.useFieldCloth,
        })
    end
    self:drawTextCentre("BANNER", pairX + floor(bannerW * 0.5), pairY + bannerH + 6, 0.66, 0.72, 0.78, 0.92, fontTiny)

    local badgeX = pairX + bannerW + pairGap
    local badgeY = pairY + floor((bannerH - badgeSz) * 0.5) - 6
    Renderer.Draw(self, emblem, badgeX, badgeY, badgeSz)
    self:drawTextCentre("BADGE", badgeX + floor(badgeSz * 0.5), badgeY + badgeSz + 6, 0.66, 0.72, 0.78, 0.92, fontTiny)

    -- Numeric WCAG-style contrast status bar inside stage.
    if type(Emblems.HasReadableContrast) == "function" then
        local readable = Emblems.HasReadableContrast(emblem)
        local ratio = 0
        if type(Emblems.ContrastRatio) == "function" then
            ratio = Emblems.ContrastRatio(emblem)
        end
        local statusY = pairY + bannerH + Layout.Pixels(28, scale)
        local statusLabel = readable
            and string.format("Contrast %.1f:1  OK", ratio)
            or string.format("Contrast %.1f:1  LOW", ratio)
        local sr, sg, sb = 0.54, 0.96, 0.68
        if not readable then sr, sg, sb = 0.98, 0.76, 0.34 end
        self:drawRect(px + 12, statusY - 3, pw - 24, 20, 0.42, sr * 0.14, sg * 0.18, sb * 0.16)
        self:drawRectBorder(px + 12, statusY - 3, pw - 24, 20, 0.78, sr, sg, sb)
        self:drawTextCentre(
            tr(readable and "UI_PNC_Emblem_ContrastOk" or "UI_PNC_Emblem_LowContrast", statusLabel),
            px + floor(pw * 0.5), statusY, sr, sg, sb, 1, fontTiny
        )
    end
end

function ISPNCFactionEmblemEditor:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if Editor.instance == self then Editor.instance = nil end
end

function ISPNCFactionEmblemEditor:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function Editor.Open(options)
    options = type(options) == "table" and options or {}
    if Editor.instance then Editor.instance:close() end
    local window = UI.NewWindow(ISPNCFactionEmblemEditor, {
        title = tr("UI_PNC_Emblem_Title", "Faction Banner Creator"),
        resizable = true,
        responsiveSpec = {
            width = 900,
            height = 450,
            minWidth = 740,
            minHeight = 400,
            maxWidth = 1180,
            maxHeight = 720,
            anchor = "center",
        },
    })
    window.archetypeID = options.archetypeID or "settler"
    window.seed = options.seed or "player_faction"
    window.initialEmblem = options.emblem
        or Emblems.Generate(window.archetypeID, window.seed)
    window.onSave = options.onSave
    window.callbackContext = options.context
    window:initialise()
    window:instantiate()
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    Editor.instance = window
    return window
end

return Editor
