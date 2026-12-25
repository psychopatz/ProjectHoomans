-- PNC_FactionBannerEditor_Render.lua
-- Responsive layout and live preview rendering for ISPNCFactionBannerEditor.

local Banners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"
local Renderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
local Layout = PsychopatzCore.UI.Layout
local floor, max, min = math.floor, math.max, math.min

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function formatOffset(x, y)
    return string.format("%.2f, %.2f", tonumber(x) or 0, tonumber(y) or 0)
end

function ISPNCFactionBannerEditor:onResponsiveLayout()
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
    for index = 1, Banners.MAX_LAYERS do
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

    self.bannerLayout = {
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

function ISPNCFactionBannerEditor:render()
    PsychopatzWindow.render(self)
    local layout = self.bannerLayout
    if not layout then return end
    local scale = layout.scale or 1
    local fontSmall = UIFont.Small
    local fontTiny = UIFont.Tiny or UIFont.Small
    local banner = self:buildBanner()
    local primaryColor = Banners.ResolvePrimaryColor(banner)
    local bgColor = Banners.GetColor(banner.backgroundColorID)

    -- Top bar labels.
    self:drawText("PRESETS", layout.left, layout.top + 4, 0.68, 0.74, 0.78, 0.95, fontTiny)
    self:drawTextRight(
        "REV #" .. tostring(banner.revision or 0),
        layout.previewX + layout.previewWidth,
        layout.top + 4,
        0.58, 0.66, 0.72, 0.90, fontTiny
    )

    -- Background field row label + color swatch.
    self:drawText(tr("UI_PNC_Banner_Background", "FIELD"), layout.left, layout.fieldY + 6, 0.84, 0.88, 0.90, 1, fontTiny)
    self:drawRect(layout.bgSwatchX, layout.fieldY + 2, layout.swatchW, layout.comboH - 4, 1, bgColor.r, bgColor.g, bgColor.b)
    self:drawRectBorder(layout.bgSwatchX, layout.fieldY + 2, layout.swatchW, layout.comboH - 4, 0.85, 0.75, 0.78, 0.82)

    -- Subtle divider between Field and Layers.
    self:drawRect(layout.left, layout.layersTop - 8, layout.formW, 1, 0.25, 0.55, 0.65, 0.72)

    -- Layer 1..3 rows with live thumbnails, color swatches, and offset readouts.
    for index = 1, Banners.MAX_LAYERS do
        local rc = layout.rowCoords[index]
        local row = self.layerControls[index]
        local symID = row.symbol:getSelectedData()
        local colID = row.color:getSelectedData()
        local col = Banners.GetColor(colID)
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

        if index < Banners.MAX_LAYERS then
            self:drawRect(layout.left, rc.y + layout.rowH - 4, layout.formW, 1, 0.14, 0.55, 0.65, 0.72)
        end
    end

    -- Right-side spotlight Preview Stage card.
    local px, py, pw, ph = layout.previewX, layout.stageY, layout.previewWidth, layout.stageH
    self:drawRect(px, py, pw, ph, 0.90, 0.022, 0.030, 0.038)
    self:drawRect(px, py, pw, 2, 0.95, primaryColor.r, primaryColor.g, primaryColor.b)
    self:drawRectBorder(px, py, pw, ph, 0.62, 0.30, 0.42, 0.48)

    self:drawTextCentre(
        tr("UI_PNC_Banner_Description", "LIVE BANNER PREVIEW"),
        px + floor(pw * 0.5), py + 9, 0.82, 0.88, 0.92, 0.96, fontTiny
    )

    -- Single centered animated hanging Banner (earlier square badge retired).
    local bannerW = min(104, max(72, floor(pw * 0.44)))
    local bannerH = min(144, max(100, floor(bannerW * 1.38)))
    local bannerX = px + floor((pw - bannerW) * 0.5)
    local availH = max(bannerH + 44, (layout.toggleY - py) - 24)
    local bannerY = py + 20 + max(8, floor((availH - (bannerH + 46)) * 0.5))
    local wind = (self.windMode == "breeze") and 0.78 or 0.22
    local nowMs = (getTimestampMs and tonumber(getTimestampMs())) or 0

    if type(Renderer.DrawBanner) == "function" then
        Renderer.DrawBanner(self, banner, bannerX, bannerY, bannerW, bannerH, {
            alpha = 1.0,
            dropProgress = 1.0,
            wind = wind,
            nowMs = nowMs,
            useBannerBackground = self.useFieldCloth,
        })
    end
    self:drawTextCentre("BANNER", bannerX + floor(bannerW * 0.5), bannerY + bannerH + 6, 0.66, 0.72, 0.78, 0.92, fontTiny)

    -- Numeric WCAG-style contrast status bar inside stage.
    if type(Banners.HasReadableContrast) == "function" then
        local readable = Banners.HasReadableContrast(banner)
        local ratio = 0
        if type(Banners.ContrastRatio) == "function" then
            ratio = Banners.ContrastRatio(banner)
        end
        local statusY = bannerY + bannerH + Layout.Pixels(28, scale)
        local statusLabel = readable
            and string.format("Contrast %.1f:1  OK", ratio)
            or string.format("Contrast %.1f:1  LOW", ratio)
        local sr, sg, sb = 0.54, 0.96, 0.68
        if not readable then sr, sg, sb = 0.98, 0.76, 0.34 end
        self:drawRect(px + 12, statusY - 3, pw - 24, 20, 0.42, sr * 0.14, sg * 0.18, sb * 0.16)
        self:drawRectBorder(px + 12, statusY - 3, pw - 24, 20, 0.78, sr, sg, sb)
        self:drawTextCentre(
            tr(readable and "UI_PNC_Banner_ContrastOk" or "UI_PNC_Banner_LowContrast", statusLabel),
            px + floor(pw * 0.5), statusY, sr, sg, sb, 1, fontTiny
        )
    end
end
