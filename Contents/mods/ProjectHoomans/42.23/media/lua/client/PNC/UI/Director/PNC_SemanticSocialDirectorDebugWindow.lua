require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.SemanticSocialDirectorDebugUI =
    PNC.SemanticSocialDirectorDebugUI or {}

local DebugUI = PNC.SemanticSocialDirectorDebugUI
local ClientState = PNC.Network.ClientState
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout

local function selected(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function drawTwoLineRow(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(
        list, y, list.itemheight,
        list.selected == entry.index, alternate
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.label or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 3,
        Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.detail or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 20,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

local function drawEvent(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(
        list, y, list.itemheight,
        list.selected == entry.index, alternate
    )
    local title = "#" .. tostring(item.sequence or "?")
        .. " " .. string.upper(tostring(item.kind or "event"))
    if item.stage then
        title = title .. " / " .. string.upper(tostring(item.stage))
    end
    list:drawText(
        Layout.Ellipsize(title, UIFont.Small, list:getWidth() - 14),
        7, y + 4,
        Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    local detail = item.reason or item.mode or ""
    if item.speakerID or item.currentSpeakerID then
        detail = tostring(item.speakerID or item.currentSpeakerID)
            .. " -> "
            .. tostring(item.recipientID or item.currentRecipientID or "?")
            .. (detail ~= "" and (" | " .. tostring(detail)) or "")
    end
    list:drawText(
        Layout.Ellipsize(detail, UIFont.Small, list:getWidth() - 14),
        7, y + 22,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

ISPNCSemanticSocialDirectorDebugWindow =
    PsychopatzWindow:derive("ISPNCSemanticSocialDirectorDebugWindow")

function ISPNCSemanticSocialDirectorDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCSemanticSocialDirectorDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.activeTab = "convo"

    -- Top bar: tabs + actions
    self.tabButtons = {
        convo = UI.CreateButton(self, {
            id = "tab_convo", title = "CONVO DIALOGUES",
            target = self, onclick = function() self:setTab("convo") end,
            variant = "primary",
        }),
        brain = UI.CreateButton(self, {
            id = "tab_brain", title = "BEATS BRAIN",
            target = self, onclick = function() self:setTab("brain") end,
            variant = "quiet",
        }),
        scenes = UI.CreateButton(self, {
            id = "tab_scenes", title = "SOCIAL SCENES",
            target = self, onclick = function() self:setTab("scenes") end,
            variant = "quiet",
        }),
    }
    self.controls = {
        self.tabButtons.convo,
        self.tabButtons.brain,
        self.tabButtons.scenes,
    }
    for _, definition in ipairs({
        { "refresh", "REFRESH", "quiet" },
        { "enable", "ENABLE AUDIT", "success" },
        { "disable", "DISABLE AUDIT", "danger" },
        { "probe_local_beat", "PROBE LOCAL BEAT", "primary" },
        { "clear", "CLEAR", "quiet" },
    }) do
        self.controls[#self.controls + 1] = UI.CreateButton(self, {
            id = definition[1],
            title = definition[2],
            target = self,
            onclick = ISPNCSemanticSocialDirectorDebugWindow.onAction,
            variant = definition[3],
        })
    end

    -- Tab 1: CONVO DIALOGUES (all detected Dialogue pools + selected variants + live resolution trace)
    self.convoSearch = UI.CreateTextEntry(self, {
        x = 0, y = 0, width = 240, height = 24,
        tooltip = "Filter detected Dialogue pools...",
    })
    self.convoSearch.onTextChange = function() self:refreshConvoDialogues() end
    self.convoPoolsList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.convoPoolDetails = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.convoTraceList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    -- Tab 2: BEATS BRAIN (sandbox/funnel KV + 16-tile nearby NPC blockers + live director decisions)
    self.brainKV = UI.CreateKeyValueList(self, {
        itemHeight = 24,
        labelX = 8,
        labelY = 4,
        valueY = 4,
        valueX = 215,
        valueRightPadding = 8,
    })
    self.nearbyNPCList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.decisionTraceList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    -- Tab 3: SOCIAL SCENES (original Social Director scene capture)
    self.events = UI.CreateList(self, {
        itemHeight = 42,
        doDrawItem = drawEvent,
    })
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 25,
        labelX = 8,
        labelY = 5,
        valueY = 5,
        valueX = 180,
        valueRightPadding = 7,
    })

    self:applyTabVisibility()
    self:requestResponsiveLayout(true)
    self:refreshConvoDialogues()
    self:requestSnapshot()
end

function ISPNCSemanticSocialDirectorDebugWindow:setTab(tab)
    if tab == "brain" or tab == "scenes" then
        self.activeTab = tab
    else
        self.activeTab = "convo"
    end
    self:applyTabVisibility()
    if self.activeTab == "convo" then
        self:refreshConvoDialogues()
    elseif self.activeTab == "brain" then
        self:refreshBeatsBrain()
    else
        self:refreshDetails()
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:applyTabVisibility()
    local isConvo = self.activeTab == "convo"
    local isBrain = self.activeTab == "brain"
    local isScenes = self.activeTab == "scenes"
    for _, w in ipairs({ self.convoSearch, self.convoPoolsList, self.convoPoolDetails, self.convoTraceList }) do
        if w and w.setVisible then w:setVisible(isConvo) end
    end
    for _, w in ipairs({ self.brainKV, self.nearbyNPCList, self.decisionTraceList }) do
        if w and w.setVisible then w:setVisible(isBrain) end
    end
    for _, w in ipairs({ self.events, self.details }) do
        if w and w.setVisible then w:setVisible(isScenes) end
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 28, bottom = 12 })
    local flow = Layout.Flow(
        self.controls,
        { x = rect.x, y = rect.y, width = rect.width },
        { scale = self.uiScale, minWidth = 96 }
    )
    local top = flow.bottom + 24
    local gap = 8
    local height = math.max(200, rect.height - (top - rect.y))
    local leftW = math.max(300, math.floor(rect.width * 0.42))
    local rightX = rect.x + leftW + gap
    local rightW = math.max(260, rect.width - leftW - gap)
    local topHalfH = math.floor((height - 26) * 0.52)
    local botY = top + topHalfH + 26
    local botHalfH = math.max(80, height - topHalfH - 26)

    self.layout = {
        left = { x = rect.x, y = top, width = leftW, height = height },
        rightTop = { x = rightX, y = top, width = rightW, height = topHalfH },
        rightBot = { x = rightX, y = botY, width = rightW, height = botHalfH },
        events = { x = rect.x, y = top, width = leftW, height = height },
        details = { x = rightX, y = top, width = rightW, height = height },
    }

    -- Tab 1: CONVO DIALOGUES
    Layout.SetBounds(self.convoSearch, rect.x, top, leftW, 24)
    Layout.SetBounds(self.convoPoolsList, rect.x, top + 28, leftW, math.max(120, height - 28))
    Layout.SetBounds(self.convoPoolDetails, rightX, top, rightW, topHalfH)
    Layout.SetBounds(self.convoTraceList, rightX, botY, rightW, botHalfH)

    -- Tab 2: BEATS BRAIN
    Layout.SetBounds(self.brainKV, rect.x, top, leftW, height)
    Layout.SetBounds(self.nearbyNPCList, rightX, top, rightW, topHalfH)
    Layout.SetBounds(self.decisionTraceList, rightX, botY, rightW, botHalfH)

    -- Tab 3: SOCIAL SCENES
    Layout.SetBounds(self.events, rect.x, top, leftW, height)
    Layout.SetBounds(self.details, rightX, top, rightW, height)
end

function ISPNCSemanticSocialDirectorDebugWindow:requestSnapshot()
    if not PNC.Client or not PNC.Client.RequestSemanticSocialDebug then
        return false
    end
    local ok = PNC.Client.RequestSemanticSocialDebug()
    self.lastRequestAt = PNC.Core.Now()
    return ok
end

require "PNC/UI/Director/PNC_SemanticSocialDirectorDebugWindow_Tabs"

function ISPNCSemanticSocialDirectorDebugWindow:onAction(button)
    if button.internal == "refresh" then
        self:refreshConvoDialogues()
        self:requestSnapshot()
        return
    end
    if not PNC.Client or not PNC.Client.SendDebug then return end
    PNC.Client.SendDebug("semantic_social_debug_action", {
        socialDirectorAction = button.internal,
    })
end

function ISPNCSemanticSocialDirectorDebugWindow:prerender()
    local received = ClientState.lastSemanticSocialDebugReceiveAt or 0
    if received > (self.lastReceiveAt or 0) then
        self:refreshSnapshot()
    end

    local snapshot = ClientState.semanticSocialDebug or {}
    if snapshot.enabled == true
        and PNC.Core.Now() - (self.lastRequestAt or 0) > 1500
    then
        self:requestSnapshot()
    end

    if self.activeTab == "convo" then
        local poolRow = selected(self.convoPoolsList)
        local poolID = poolRow and poolRow.id or nil
        if poolID ~= self.lastSelectedPoolID then
            self.lastSelectedPoolID = poolID
            self:refreshSelectedConvoPool()
        end
    elseif self.activeTab == "scenes" then
        local row = selected(self.events)
        local sequence = row and row.sequence or nil
        if sequence ~= self.lastSelectedSequence then
            self.lastSelectedSequence = sequence
            self:refreshDetails()
        end
    end
    PsychopatzWindow.prerender(self)
end

function ISPNCSemanticSocialDirectorDebugWindow:render()
    PsychopatzWindow.render(self)
    if not self.layout then return end
    if self.activeTab == "convo" then
        UI.DrawSectionTitle(
            self, "DETECTED .CONVO DIALOGUES (" .. tostring(self.detectedPoolCount or 0) .. ")",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width
        )
        UI.DrawSectionTitle(
            self, "SELECTED DIALOGUE VARIANTS",
            self.layout.rightTop.x, self.layout.rightTop.y - 20, self.layout.rightTop.width
        )
        UI.DrawSectionTitle(
            self, "LIVE .CONVO RESOLUTION TRACE",
            self.layout.rightBot.x, self.layout.rightBot.y - 20, self.layout.rightBot.width
        )
    elseif self.activeTab == "brain" then
        UI.DrawSectionTitle(
            self, "BEATS BRAIN - SANDBOX, FUNNEL & DROPS",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width
        )
        UI.DrawSectionTitle(
            self, "NEARBY NPCs (16 TILES) - ELIGIBILITY & BLOCKERS",
            self.layout.rightTop.x, self.layout.rightTop.y - 20, self.layout.rightTop.width
        )
        UI.DrawSectionTitle(
            self, "LIVE DIRECTOR THINKING & DECISIONS",
            self.layout.rightBot.x, self.layout.rightBot.y - 20, self.layout.rightBot.width
        )
    else
        UI.DrawSectionTitle(
            self, "SOCIAL DIRECTOR SCENES",
            self.layout.events.x, self.layout.events.y - 20, self.layout.events.width
        )
        UI.DrawSectionTitle(
            self, "WHY THE DIRECTOR CHOSE IT",
            self.layout.details.x, self.layout.details.y - 20, self.layout.details.width
        )
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    DebugUI.instance = nil
end

function ISPNCSemanticSocialDirectorDebugWindow:new(
    x, y, width, height, options
)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function DebugUI.Open()
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
    then
        return nil
    end
    local window = DebugUI.instance
    if not window then
        window = UI.NewWindow(ISPNCSemanticSocialDirectorDebugWindow, {
            title = "SOCIAL DIRECTOR & BEATS BRAIN AUDIT",
            resizable = true,
            persistenceKey = "PNC.SemanticSocialDirectorDebug",
            responsiveSpec = {
                width = 1140, height = 720,
                minWidth = 780, minHeight = 500,
                maxWidth = 1600, maxHeight = 1000,
            },
        })
        window:initialise()
        window:instantiate()
        DebugUI.instance = window
    end
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    window:refreshConvoDialogues()
    window:requestSnapshot()
    return window
end

function DebugUI.Toggle()
    if DebugUI.instance and DebugUI.instance:getIsVisible() then
        DebugUI.instance:close()
        return false
    end
    return DebugUI.Open() ~= nil
end

function DebugUI.IsOpen()
    return DebugUI.instance
        and DebugUI.instance.getIsVisible
        and DebugUI.instance:getIsVisible() == true or false
end

return DebugUI
