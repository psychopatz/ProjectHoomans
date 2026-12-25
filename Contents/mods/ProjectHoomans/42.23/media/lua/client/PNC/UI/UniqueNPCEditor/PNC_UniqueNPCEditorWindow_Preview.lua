local Window = ISPNCNPCAuthoringEditor
local Internal = Window.Internal or {}
local Model = Internal.Model
local UI = Internal.UI
local tr = Internal.tr

function Window:setStatus(value)
    self.statusText = tostring(value or "")
    if self.presentationMode == "companion" then
        if self.parentEditor and type(self.parentEditor.setStatus) == "function" then
            self.parentEditor:setStatus(self.statusText)
        end
        return
    end
    if self.statusLabel and UI.SetLabelText then
        UI.SetLabelText(self.statusLabel, self.statusText)
    end
end

function Window:effectiveDraft()
    return self.previewDraft or self.draft
end

function Window:refreshPreview(force)
    if not self.draft then
        if self.portraitPanel then
            self.portraitPanel:setVisible(false)
        end
        return false
    end
    if self.presentationAdapter and not self._skipAdapterCommit
        and not self._committingAdapter
    then
        local _, commitReason = self:commitAdapterDraft()
        if commitReason then self:setStatus(tostring(commitReason)); return false end
    end
    if self.presentationAdapter then
        local identity = self.presentationAdapter.PreviewIdentity
            and self.presentationAdapter:PreviewIdentity() or nil
        local generationIdentity = self.presentationAdapter.PreviewGenerationIdentity
            and self.presentationAdapter:PreviewGenerationIdentity() or identity
        if identity ~= self.previewIdentity then
            self.previewIdentity = identity
        end
        if generationIdentity ~= self.previewGenerationIdentity then
            self.previewGenerationIdentity = generationIdentity
            self.previewDraft = nil
        end
    end
    local candidatePreview = Model.UpdatePreviewDraft(self.previewDraft, self.draft)
    local valid, reason = Model.Validate(self.draft)
    local previewRecord, previewReason = Model.EnsureRuntimeRecord(
        candidatePreview, force == true)
    local rendered = false
    if previewRecord then
        self.previewDraft = candidatePreview
        local spec = Model.BuildPortraitSpec(self.previewDraft, previewRecord)
        self.portraitSourceSpec = spec
        self.previewSpecKey = spec and spec.key or nil
        self.portraitTarget = spec
        self.portraitPanel:setVisible(true)
        if self.syncPortraitView then rendered = self:syncPortraitView(force)
        else rendered = self.portraitPanel:setTarget(nil, spec, force == true) == true end
    else
        self:setStatus(tostring(previewReason or reason or "preview unavailable"))
        return false
    end
    if rendered and self.presentationAdapter and self.presentationAdapter.RememberPreview then
        self.presentationAdapter:RememberPreview(previewRecord)
    end
    self:refreshDetails()
    if valid and rendered then
        if self.presentationMode ~= "companion" then
            self:setStatus(tr("UI_PNC_UniqueNPCEditor_Ready", "Draft ready"))
        end
    elseif rendered then
        self:setStatus(tr("UI_PNC_UniqueNPCEditor_PreviewOnly",
            "Preview only - enter a first name and surname before saving"))
    else
        self:setStatus(tostring(previewReason or reason
            or "preview unavailable"):gsub("_", " "))
    end
    if self.refreshLoadoutPage then
        if self.presentationMode ~= "companion" or (self.tabPanel and self.pages
            and self.tabPanel:getActiveView() == self.pages.loadout)
        then
            self:refreshLoadoutPage()
            self.loadoutRefreshPending = nil
        else
            self.loadoutRefreshPending = true
        end
    end
    if self.refreshRosterSummary then self:refreshRosterSummary() end
    if self.refreshDebugRoster then self:refreshDebugRoster() end
    if self.onBudgetInvalidated then self.onBudgetInvalidated() end
    if self.pages then self:requestResponsiveLayout() end
    return rendered == true
end

function Window:onFormChanged(force)
    if self.syncing or not self.draft then return end
    if self:pullForm() == false then return end
    self:refreshPreview(force == true)
end

function Window:onAppearanceChanged()
    if self.presentationAdapter then
        local changed, reason = self:commitAdapterDraft()
        if reason then
            self:refreshFromAdapter(false)
            self:setStatus(tostring(reason)); return false
        end
        if changed then return true end
        -- A locked/no-op edit must show the accepted source, not a local mutation.
        self:refreshFromAdapter(false)
        return true
    end
    self:syncControls()
    if self.appearanceTab then
        self.appearanceTab.draft = self.draft
        if self.appearanceTab.syncFromDraft then
            self.appearanceTab:syncFromDraft()
        end
    end
    self:refreshPreview(false)
end

function Window:adoptPreview()
    if self.previewDraft and self.previewDraft.runtimeRecord then
        self.draft.runtimeRecord = self.previewDraft.runtimeRecord
        self.draft.id = Model.BuildID(self.draft)
    end
end

