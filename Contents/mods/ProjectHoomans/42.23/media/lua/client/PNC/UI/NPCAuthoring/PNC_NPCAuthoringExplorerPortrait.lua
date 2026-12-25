-- Portrait selection/lifecycle for the shared browser, including roster members.
local PreviewHelpers = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringPreviewHelpers"
local Explorer, UI = ISPNCNPCAuthoringItemExplorer, PsychopatzCore.UI
local L = UI.Layout
local function tr(k, fallback) return PNC.Translation.GetKey(k, fallback) end
function Explorer:buildExplorerPortraitControls()
    local function change(delta)
        self.previewIndex = (self.previewIndex - 1 + delta) % math.max(1, self.previewCount) + 1
        self:refreshExplorerPortrait(self:currentSelection()); self:onResize()
    end
    self.portraitPrevious = UI.CreateButton(self, { title = '<', target = self, variant = 'quiet', onclick = function() change(-1) end })
    self.portraitNext = UI.CreateButton(self, { title = '>', target = self, variant = 'quiet', onclick = function() change(1) end })
    self.portraitPrevious.tooltip = tr('UI_PNC_Authoring_PreviousMember', 'Previous NPC in this roster')
    self.portraitNext.tooltip = tr('UI_PNC_Authoring_NextMember', 'Next NPC in this roster')
    self.portraitCaption = ISLabel:new(0, 0, 24, '', .9, .95, .95, 1, UIFont.Small, true)
    self.portraitCaption:initialise(); self:addChild(self.portraitCaption)
    self.previewIndex, self.previewCount = 1, 1
    if self.preview then self.previewZoom = PreviewHelpers.BuildZoom(self, self.preview) end
end
function Explorer:refreshExplorerPortrait(item)
    if self.previewItemID ~= (item and item.id) then self.previewIndex = 1 end
    self.previewItemID = item and item.id
    local spec, label, count, reason
    if item and self.options.preview then spec, label, count, reason = self.options.preview(item, self.previewIndex) end
    local triedOn = spec ~= nil
    if not spec and self.options.preview then spec = self.options.baselinePreview end
    if triedOn and self.options.projectPreview then spec = self.options.projectPreview(spec) end
    self.previewCount = math.max(1, count or 1)
    self.hasPreview = spec ~= nil
    self.previewLabel = triedOn and (label or item and item.label or '')
        or spec and tr('UI_PNC_Authoring_CurrentLook', 'Current look') or ''
    self.previewReason = reason
    if self.preview then
        if spec then
            local region = self.options.viewRegion or 'body'
            if self.options.faceDetail then region = 'head'
            elseif not triedOn then region = 'body'
            elseif spec.previewWeaponPose then region = 'weapon'
            elseif region == 'body' and self.options.variants then region = 'equipment' end
            self.preview:setViewRegion(region, false, self.preview:getViewRegion() ~= nil)
            self.preview:setTarget(nil, spec, false)
            if self.preview.modelView then self.preview.modelView.animateWhilePaused = true end
        else self.preview:setVisible(false); self.preview.targetKey = nil end
    end
    if item and self.options.preview and not triedOn and not spec then
        UI.AddKeyValue(self.details, tr('UI_PNC_Authoring_Preview', 'Preview'),
            tr('UI_PNC_Authoring_PreviewUnavailable', 'Preview unavailable'))
    end
end
function Explorer:layoutExplorerPortrait(x, y, side, height, h, gap)
    local visible = side > 0 and self.hasPreview and self.preview ~= nil
    local multiple = visible and self.previewCount > 1
    local portraitHeight = math.max(1, height * .65 - h - gap)
    if self.preview then
        self.preview:setVisible(visible)
        L.SetBounds(self.preview, x, y, side, portraitHeight)
        if visible and self.preview.setPortraitBounds then self.preview:setPortraitBounds(x, y, side, portraitHeight) end
    end
    self.portraitPrevious:setVisible(multiple); self.portraitNext:setVisible(multiple); self.portraitCaption:setVisible(visible)
    local captionY, inset = y + portraitHeight + gap, multiple and 34 or 0
    L.SetBounds(self.portraitPrevious, x, captionY, 28, h)
    L.SetBounds(self.portraitNext, x + math.max(0, side - 28), captionY, 28, h)
    local caption = self.previewLabel .. (multiple and (' (' .. self.previewIndex .. '/' .. self.previewCount .. ')') or '')
    self.portraitCaption:setName(L.Ellipsize(caption, UIFont.Small, math.max(1, side - inset * 2)))
    self.portraitCaption.tooltip = caption
    L.SetBounds(self.portraitCaption, x + inset, captionY, math.max(1, side - inset * 2), h)
    if self.previewZoom then
        PreviewHelpers.LayoutZoom(self.previewZoom, x, captionY + h + gap, side, h, gap, visible)
    end
    if visible then return captionY + 2 * (h + gap), math.max(1, height - portraitHeight - 2 * h - 3 * gap) end
    return y, height
end
return Explorer
