-- Unified player-facing layered faction banner creator.
-- Operates 100% on the canonical PsychopatzCore.FactionBanners schema and
-- PsychopatzCore.FactionBannerRenderer banner pipeline. Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/PsychopatzUI"
require "ISUI/ISComboBox"
local Banners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"

PNC = PNC or {}
PNC.FactionBannerEditor = PNC.FactionBannerEditor or {}

local Editor = PNC.FactionBannerEditor
local UI = PsychopatzCore.UI

local floor = math.floor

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

ISPNCFactionBannerEditor = PsychopatzWindow:derive("ISPNCFactionBannerEditor")

local function addCombo(owner, callback)
    local combo = ISComboBox:new(0, 0, 120, 26, owner, callback)
    combo:initialise()
    combo:instantiate()
    owner:addChild(combo)
    return combo
end

local function populate(combo, values, includeNone)
    if includeNone then
        combo:addOptionWithData(tr("UI_PNC_Banner_None", "(none)"), false)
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
        onclick = ISPNCFactionBannerEditor.onButton,
        variant = variant or "quiet",
    })
end

function ISPNCFactionBannerEditor:initialise()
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

function ISPNCFactionBannerEditor:createChildren()
    PsychopatzWindow.createChildren(self)

    -- Archetype starter preset pills.
    self.presetButtons = {}
    for i = 1, #PRESET_ARCHETYPES do
        local p = PRESET_ARCHETYPES[i]
        self.presetButtons[i] = makeButton(self, "preset_" .. p.id, p.label, "quiet")
    end

    -- Background field controls.
    self.backgroundCombo = addCombo(self, ISPNCFactionBannerEditor.onChanged)
    populate(self.backgroundCombo, Banners.COLOR_IDS, false)
    self.swapButton = makeButton(self, "swap_colors", tr("UI_PNC_Banner_SwapColors", "Swap BG/FG"), "quiet")

    -- Layer 1..MAX_LAYERS controls with offset nudges, clear, and z-order swap.
    self.layerControls = {}
    for index = 1, Banners.MAX_LAYERS do
        local row = {
            symbol = addCombo(self, ISPNCFactionBannerEditor.onChanged),
            color = addCombo(self, ISPNCFactionBannerEditor.onChanged),
            scale = addCombo(self, ISPNCFactionBannerEditor.onChanged),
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
        populate(row.symbol, Banners.SYMBOL_IDS, true)
        populate(row.color, Banners.COLOR_IDS, false)
        for s = 1, #SCALE_OPTIONS do
            row.scale:addOptionWithData(SCALE_OPTIONS[s].label, SCALE_OPTIONS[s].value)
        end
        self.layerControls[index] = row
    end

    -- Live preview stage toggles.
    self.clothButton = makeButton(self, "toggle_cloth", "Cloth: Field", "quiet")
    self.windButton = makeButton(self, "toggle_wind", "Wind: Calm", "quiet")

    -- Footer action buttons.
    self.randomButton = makeButton(self, "randomize", tr("UI_PNC_Banner_Randomize", "Randomize"), "quiet")
    self.contrastButton = makeButton(self, "fix_contrast", tr("UI_PNC_Banner_FixContrast", "Fix Contrast"), "quiet")
    self.saveButton = makeButton(self, "save", tr("UI_PNC_Banner_Save", "Save Banner"), "success")
    self.cancelButton = makeButton(self, "cancel", tr("UI_PNC_Cancel", "Cancel"), "danger")

    self:setBanner(self.initialBanner)
    self:requestResponsiveLayout(true)
end

function ISPNCFactionBannerEditor:setBanner(value)
    self.banner = Banners.Normalize(value, self.archetypeID, self.seed)
    selectData(self.backgroundCombo, self.banner.backgroundColorID)
    self.layerOffsets = self.layerOffsets or {}
    for index = 1, Banners.MAX_LAYERS do
        local layer = self.banner.layers[index]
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

function ISPNCFactionBannerEditor:buildBanner()
    local layers = {}
    for index = 1, Banners.MAX_LAYERS do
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
    return Banners.Normalize({
        backgroundColorID = self.backgroundCombo:getSelectedData(),
        layers = layers,
        revision = self.banner and self.banner.revision or 0,
    }, self.archetypeID, self.seed)
end

function ISPNCFactionBannerEditor:syncToggleLabels()
    if self.clothButton then
        self.clothButton.title = self.useFieldCloth and "Cloth: Field" or "Cloth: Auto"
        if self.clothButton.setTitle then self.clothButton:setTitle(self.clothButton.title) end
    end
    if self.windButton then
        self.windButton.title = (self.windMode == "breeze") and "Wind: Breeze" or "Wind: Calm"
        if self.windButton.setTitle then self.windButton:setTitle(self.windButton.title) end
    end
end

function ISPNCFactionBannerEditor:onChanged()
    self.banner = self:buildBanner()
end

function ISPNCFactionBannerEditor:applyPreset(archetypeID)
    self.archetypeID = archetypeID or self.archetypeID or "settler"
    self.randomCount = (self.randomCount or 0) + 1
    local seed = tostring(self.seed or "banner") .. ":" .. tostring(archetypeID) .. ":" .. tostring(self.randomCount)
    local generated = Banners.Generate(self.archetypeID, seed)
    if type(Banners.EnsureReadableContrast) == "function" then
        generated = Banners.EnsureReadableContrast(generated)
    end
    generated.revision = self.banner and self.banner.revision or 0
    self:setBanner(generated)
end

function ISPNCFactionBannerEditor:swapPrimaryColors()
    local cur = self:buildBanner()
    if not cur.layers or not cur.layers[1] then return end
    local bg = cur.backgroundColorID
    cur.backgroundColorID = cur.layers[1].colorID
    cur.layers[1].colorID = bg
    self:setBanner(cur)
end

function ISPNCFactionBannerEditor:swapLayerSlots(idxA, idxB)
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
    self.banner = self:buildBanner()
end

function ISPNCFactionBannerEditor:onButton(button)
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
            self.banner = self:buildBanner()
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
            self.banner = self:buildBanner()
        end
        return
    end
    if string.sub(id, 1, 7) == "center_" then
        local idx = tonumber(string.sub(id, 8))
        if idx and self.layerOffsets[idx] then
            self.layerOffsets[idx] = { x = 0, y = 0 }
            self.banner = self:buildBanner()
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
        local generated = Banners.Generate(self.archetypeID, self.seed)
        if type(Banners.EnsureReadableContrast) == "function" then
            generated = Banners.EnsureReadableContrast(generated)
        end
        generated.revision = self.banner and self.banner.revision or 0
        self:setBanner(generated)
        return
    end
    if id == "fix_contrast" then
        if type(Banners.EnsureReadableContrast) == "function" then
            self:setBanner(Banners.EnsureReadableContrast(self:buildBanner()))
        end
        return
    end
    if id == "save" and self.onSave then
        self.onSave(self:buildBanner(), self.callbackContext)
    end
    self:close()
end

require "PNC/UI/Factions/PNC_FactionBannerEditor_Render"

function ISPNCFactionBannerEditor:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if Editor.instance == self then Editor.instance = nil end
end

function ISPNCFactionBannerEditor:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function Editor.Open(options)
    options = type(options) == "table" and options or {}
    if Editor.instance then Editor.instance:close() end
    local window = UI.NewWindow(ISPNCFactionBannerEditor, {
        title = tr("UI_PNC_Banner_Title", "Faction Banner Creator"),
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
    window.initialBanner = options.banner
        or Banners.Generate(window.archetypeID, window.seed)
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
