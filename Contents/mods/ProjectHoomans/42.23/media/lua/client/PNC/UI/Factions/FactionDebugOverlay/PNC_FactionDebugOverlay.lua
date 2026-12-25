-- Embedded diplomacy dashboard and controller entry point.

require "ISUI/ISUIElement"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel"

PNC = PNC or {}
PNC.FactionDebugOverlay = PNC.FactionDebugOverlay or {}

local Overlay = PNC.FactionDebugOverlay
do -- [folded from PNC_FactionDebugOverlay_Config]
-- Shared configuration and helpers for the faction debug overlay.

PNC = PNC or {}
PNC.FactionDebugOverlay = PNC.FactionDebugOverlay or {}

local Overlay = PNC.FactionDebugOverlay
local Internal = Overlay._Internal or {}
Overlay._Internal = Internal

Internal.WIDTH = 430
Internal.HEIGHT = 492
Internal.REQUEST_INTERVAL = 1000
Internal.RELATIONSHIP_CHANGE_VISIBLE_MS = 12000

Internal.COLORS = {
    background = { r = 0.025, g = 0.035, b = 0.045 },
    panel = { r = 0.065, g = 0.08, b = 0.095 },
    border = { r = 0.22, g = 0.66, b = 0.76 },
    text = { r = 0.90, g = 0.94, b = 0.96 },
    muted = { r = 0.56, g = 0.64, b = 0.69 },
    success = { r = 0.25, g = 0.78, b = 0.43 },
    warning = { r = 0.94, g = 0.67, b = 0.22 },
    danger = { r = 0.94, g = 0.25, b = 0.22 },
    neutral = { r = 0.35, g = 0.62, b = 0.80 },
}

Internal.Model = PNC.FactionDebugModel
Internal.ClientState = PNC.Network.ClientState

Internal.tr = function(key)
    return getText and PNC.Translation.GetKey(key) or key
end

Internal.shorten = function(value, maximum)
    return Internal.Model.ShortenID(value, maximum)
end

Internal.stateTone = function(relation, generatedAt)
    if relation.atWar then return Internal.COLORS.danger end
    if relation.allied then return Internal.COLORS.success end
    if relation.truceUntil > (tonumber(generatedAt) or 0) then
        return Internal.COLORS.warning
    end
    return Internal.COLORS.neutral
end

Internal.statusText = function(relation, generatedAt)
    if relation.atWar then
        return Internal.tr("UI_PNC_FactionOverlayWar")
    end
    if relation.allied then
        return Internal.tr("UI_PNC_FactionOverlayAllied")
    end
    local remaining = math.max(
        0,
        (tonumber(relation.truceUntil) or 0)
            - (tonumber(generatedAt) or 0)
    )
    if remaining > 0 then
        return Internal.tr("UI_PNC_FactionOverlayTruce")
            .. " " .. string.format("%.1fh", remaining)
    end
    return string.upper(tostring(relation.state or "unknown"))
end
end
ISPNCFactionDebugOverlay =
    ISUIElement:derive("ISPNCFactionDebugOverlay")
do -- [folded from PNC_FactionDebugOverlay_Presentation]
-- Drawing primitives for the faction debug overlay.

PNC = PNC or {}
local Overlay = PNC.FactionDebugOverlay
local Internal = Overlay._Internal
local COLORS = Internal.COLORS
local tr = Internal.tr
local shorten = Internal.shorten

function ISPNCFactionDebugOverlay:initialise()
    ISUIElement.initialise(self)
end

function ISPNCFactionDebugOverlay:drawLabel(
    label,
    value,
    x,
    y,
    valueColor
)
    local muted = COLORS.muted
    local color = valueColor or COLORS.text
    self:drawText(
        tostring(label), x, y,
        muted.r, muted.g, muted.b, 1,
        UIFont.Small
    )
    self:drawText(
        tostring(value), x + 122, y,
        color.r, color.g, color.b, 1,
        UIFont.Small
    )
end

function ISPNCFactionDebugOverlay:drawBadge(
    label,
    x,
    y,
    width,
    color
)
    self:drawRect(
        x, y, width, 22,
        0.84, color.r, color.g, color.b
    )
    self:drawRectBorder(
        x, y, width, 22,
        1, color.r, color.g, color.b
    )
    self:drawTextCentre(
        tostring(label),
        x + width / 2,
        y + 4,
        1, 1, 1, 1,
        UIFont.Small
    )
end

function ISPNCFactionDebugOverlay:drawMetric(
    label,
    value,
    minimum,
    maximum,
    x,
    y,
    width,
    color
)
    local number = tonumber(value) or 0
    local span = math.max(1, maximum - minimum)
    local ratio = math.max(
        0, math.min(1, (number - minimum) / span)
    )
    self:drawText(
        tostring(label),
        x, y,
        COLORS.muted.r,
        COLORS.muted.g,
        COLORS.muted.b,
        1,
        UIFont.Small
    )
    self:drawTextRight(
        tostring(math.floor(number * 10 + 0.5) / 10),
        x + width,
        y,
        COLORS.text.r,
        COLORS.text.g,
        COLORS.text.b,
        1,
        UIFont.Small
    )
    local barY = y + 15
    self:drawRect(
        x, barY, width, 8,
        0.90, 0.08, 0.09, 0.10
    )
    self:drawRect(
        x + 1, barY + 1,
        math.max(0, (width - 2) * ratio), 6,
        0.94, color.r, color.g, color.b
    )
    self:drawRectBorder(
        x, barY, width, 8,
        0.80, 0.32, 0.38, 0.42
    )
end

function ISPNCFactionDebugOverlay:drawPanel(x, y, width, height)
    self:drawRect(
        x, y, width, height,
        0.90,
        COLORS.panel.r,
        COLORS.panel.g,
        COLORS.panel.b
    )
    self:drawRectBorder(
        x, y, width, height,
        0.70, 0.18, 0.25, 0.29
    )
end

function ISPNCFactionDebugOverlay:renderWaiting(dashboard)
    self:drawTextCentre(
        tr("UI_PNC_FactionOverlayWaiting"),
        self.width / 2,
        70,
        COLORS.warning.r,
        COLORS.warning.g,
        COLORS.warning.b,
        1,
        UIFont.Medium
    )
    self:drawTextCentre(
        tostring(dashboard.status or "waiting"),
        self.width / 2,
        98,
        COLORS.muted.r,
        COLORS.muted.g,
        COLORS.muted.b,
        1,
        UIFont.Small
    )
end
end
require "PNC/UI/Factions/FactionDebugOverlay/PNC_FactionDebugOverlay_Render"
do -- [folded from PNC_FactionDebugOverlay_Selection]
-- Selection resolution for the faction debug overlay.

PNC = PNC or {}
local Overlay = PNC.FactionDebugOverlay
local Internal = Overlay._Internal
local ClientState = Internal.ClientState

local function firstDistinctFaction(snapshot, sourceID)
    for _, faction in ipairs(snapshot and snapshot.factions or {}) do
        if faction.id ~= sourceID then return faction.id end
    end
    return nil
end

local function firstNPCForFaction(snapshot, factionID)
    for _, npc in ipairs(snapshot and snapshot.roster or {}) do
        local affiliation = npc.affiliation or {}
        if affiliation.factionID == factionID then
            return npc.id
        end
    end
    local first = snapshot and snapshot.roster
        and snapshot.roster[1] or nil
    return first and first.id or nil
end

function ISPNCFactionDebugOverlay:resolveSelection()
    local snapshot = ClientState.factionDebug
    local sourceID = self.sourceFactionID
        or snapshot and snapshot.selectedFactionID
        or snapshot and snapshot.currentPlayerFactionID
        or snapshot and snapshot.factions
            and snapshot.factions[1]
            and snapshot.factions[1].id
    local targetID = self.targetFactionID
        or snapshot and snapshot.selectedTargetFactionID
    if targetID == sourceID then targetID = nil end
    targetID = targetID
        or firstDistinctFaction(snapshot, sourceID)
    local npcID = self.npcID
        or snapshot and snapshot.selectedNPCID
        or firstNPCForFaction(snapshot, sourceID)
    self.sourceFactionID = sourceID
    self.targetFactionID = targetID
    self.npcID = npcID
end
end
do -- [folded from PNC_FactionDebugOverlay_Snapshot]
-- Snapshot polling and screen-position maintenance for the faction debug overlay.

PNC = PNC or {}
local Overlay = PNC.FactionDebugOverlay
local Internal = Overlay._Internal
local ClientState = Internal.ClientState
local REQUEST_INTERVAL = Internal.REQUEST_INTERVAL

function ISPNCFactionDebugOverlay:requestSnapshot()
    self:resolveSelection()
    if PNC.Client and PNC.Client.RequestFactionDebug then
        PNC.Client.RequestFactionDebug(
            self.sourceFactionID,
            self.npcID,
            self.targetFactionID
        )
    end
    self.lastRequestAt = PNC.Core.Now()
end

function ISPNCFactionDebugOverlay:prerender()
    if self.embedded == true then return end
    if PNC.Client and PNC.Client.CanUseDebug
        and not PNC.Client.CanUseDebug()
    then
        Overlay.Close()
        return
    end
    local screenWidth = getCore and getCore()
        and getCore():getScreenWidth() or 1280
    self:setX(math.max(8, screenWidth - self.width - 18))
    self:setY(54)
    local snapshot = ClientState.factionDebug
    if snapshot and snapshot.selectedFactionID then
        self.sourceFactionID = snapshot.selectedFactionID
        self.targetFactionID =
            snapshot.selectedTargetFactionID
        self.npcID = snapshot.selectedNPCID
    end
    local now = PNC.Core.Now()
    local needsInitialSelection = snapshot
        and not snapshot.selectedFactionID
        and snapshot.factions
        and snapshot.factions[1] ~= nil
        and self.sourceFactionID == nil
    if needsInitialSelection
        or now - (tonumber(self.lastRequestAt) or 0)
        >= REQUEST_INTERVAL
    then
        self:requestSnapshot()
    end
end
end
require "PNC/UI/Factions/FactionDebugOverlay/PNC_FactionDebugOverlay_Diagnostics"
do -- [folded from PNC_FactionDebugOverlay_Lifecycle]
-- Construction and public visibility controls for the faction debug overlay.

PNC = PNC or {}
local Overlay = PNC.FactionDebugOverlay
local Internal = Overlay._Internal
local WIDTH = Internal.WIDTH
local HEIGHT = Internal.HEIGHT

function ISPNCFactionDebugOverlay:new(
    x,
    y,
    width,
    height,
    embedded
)
    local screenWidth = getCore and getCore()
        and getCore():getScreenWidth() or 1280
    local object = ISUIElement:new(
        x or math.max(8, screenWidth - WIDTH - 18),
        y or 54,
        width or WIDTH,
        height or HEIGHT
    )
    setmetatable(object, self)
    self.__index = self
    object.embedded = embedded == true
    object:setCapture(false)
    return object
end

function Overlay.IsVisible()
    return PNC.Nameplates
        and PNC.Nameplates.IsFactionDebugEnabled
        and PNC.Nameplates.IsFactionDebugEnabled()
        or false
end

function Overlay.SetSelection(sourceFactionID, targetFactionID, npcID)
    Overlay.sourceFactionID = sourceFactionID
    Overlay.targetFactionID = targetFactionID
    Overlay.npcID = npcID
    Overlay.lastRequestAt = 0
    if Overlay.IsVisible() then Overlay.Update() end
end

function Overlay.Open()
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
    then
        return nil
    end
    if PNC.Nameplates
        and PNC.Nameplates.SetFactionDebugEnabled
    then
        PNC.Nameplates.SetFactionDebugEnabled(true, true)
        Overlay.lastRequestAt = 0
        Overlay.Update()
        return true
    end
    return nil
end

function Overlay.Close()
    if PNC.Nameplates
        and PNC.Nameplates.SetFactionDebugEnabled
    then
        PNC.Nameplates.SetFactionDebugEnabled(false, true)
    end
end

function Overlay.Toggle()
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
    then
        return false
    end
    if PNC.Nameplates
        and PNC.Nameplates.ToggleFactionDebug
    then
        local enabled = PNC.Nameplates.ToggleFactionDebug()
        Overlay.lastRequestAt = 0
        if enabled then Overlay.Update() end
        return enabled
    end
    return false
end

function Overlay.NewDashboard(x, y, width, height)
    local dashboard = ISPNCFactionDebugOverlay:new(
        x or 0,
        y or 0,
        width or WIDTH,
        height or HEIGHT,
        true
    )
    dashboard:initialise()
    return dashboard
end
end
return Overlay
