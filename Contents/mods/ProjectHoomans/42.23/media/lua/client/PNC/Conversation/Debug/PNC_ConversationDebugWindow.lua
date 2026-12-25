-- Stable conversation debugger entry point.
-- Keep this path and ConversationDebugUI namespace compatible with callers.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
require "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
require "PNC/Conversation/Debug/PNC_ConversationDebugModel"

PNC.ConversationDebugUI = PNC.ConversationDebugUI or {}
local DebugUI = PNC.ConversationDebugUI
local Internal = DebugUI.Internal or {}
DebugUI.Internal = Internal
Internal.Model = PNC.ConversationDebugModel
Internal.UI = PsychopatzCore.UI
Internal.Theme = Internal.UI.Theme
Internal.Layout = Internal.UI.Layout
do -- [folded from PNC_ConversationDebugWindow_Support]
-- Shared presentation helpers for the conversation debug window spokes.

local DebugUI = PNC.ConversationDebugUI
local Internal = DebugUI.Internal
local UI = Internal.UI
local Theme = Internal.Theme
local Layout = Internal.Layout

local function tr(key, args)
    return PsychopatzCore.Conversation.Text.Resolve({
        key = key, args = args,
    })
end

local function selected(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function drawBlock(list, y, entry, alternate)
    local item = entry.item
    UI.DrawListSelection(list, y, list.itemheight,
        list.selected == entry.index, alternate)
    local color = item.valid and Theme.colors.text or Theme.colors.danger
    list:drawText(Layout.Ellipsize(item.id, UIFont.Small,
        list:getWidth() - 16), 8, y + 5,
        color.r, color.g, color.b, color.a, UIFont.Small)
    local detail = table.concat({
        item.block.category or "?",
        table.concat(item.block.audiences or {}, ","),
        item.translationFallback and tr("UI_PsychopatzConversation_Debugger_Status_TextFallback")
            or item.translationValid and tr("UI_PsychopatzConversation_Debugger_Status_TextOk")
            or tr("UI_PsychopatzConversation_Debugger_Status_TextMissing"),
        item.eligible and tr("UI_PsychopatzConversation_Debugger_Status_Eligible")
            or tostring(item.eligibilityReason or tr("UI_PsychopatzConversation_Debugger_Status_Unknown")),
    }, " | ")
    list:drawText(Layout.Ellipsize(detail, UIFont.Small,
        list:getWidth() - 16), 8, y + 24,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small)
    return y + list.itemheight
end

local function booleanText(value)
    if value == true then return tr("UI_PsychopatzConversation_Debugger_Status_Yes") end
    if value == false then return tr("UI_PsychopatzConversation_Debugger_Status_No") end
    return tr("UI_PsychopatzConversation_Debugger_Status_Unknown")
end

local function statusTone(value)
    return value == true and "success" or value == false and "danger" or "warning"
end

local function textValue(value)
    if value == nil or value == "" then return "-" end
    return tostring(value)
end

DebugUI.Text = tr
Internal.tr = tr
Internal.selected = selected
Internal.drawBlock = drawBlock
Internal.booleanText = booleanText
Internal.statusTone = statusTone
Internal.textValue = textValue
end
do -- [folded from PNC_ConversationDebugWindow_Core]
-- Window construction and responsive layout for the conversation debugger.

local DebugUI = PNC.ConversationDebugUI
local Internal = DebugUI.Internal
local Model = Internal.Model
local UI = Internal.UI
local Layout = Internal.Layout

ISPNCConversationDebugWindow =
    PsychopatzWindow:derive("ISPNCConversationDebugWindow")

function ISPNCConversationDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCConversationDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.context = Model.DefaultContext()
    self.search = UI.CreateSearchEntry(self, {
        clearButton = true,
        width = 260,
        height = 26,
    })
    self.blocks = UI.CreateList(self, {
        itemHeight = 44,
        doDrawItem = Internal.drawBlock,
    })
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 24,
        labelX = 8,
        valueX = 178,
        valueRightPadding = 8,
    })
    self.controls = {}
    local actions = {
        { id = "refresh", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Refresh") },
        { id = "audience", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Audience", {
            audience = "neutral",
        }) },
        { id = "time", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Hour", { hour = 12 }) },
        { id = "approval_down", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_ApprovalDown") },
        { id = "approval_up", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_ApprovalUp") },
        { id = "respect_down", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_RespectDown") },
        { id = "respect_up", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_RespectUp") },
        { id = "familiarity_down", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_FamiliarityDown") },
        { id = "familiarity_up", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_FamiliarityUp") },
        { id = "skill", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Skill") },
        { id = "personality", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Personality") },
        { id = "history", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_History", { uses = 0 }) },
        { id = "simulate", title = Internal.tr("UI_PsychopatzConversation_Debugger_Button_Simulate"), variant = "success" },
    }
    for _, action in ipairs(actions) do
        self.controls[#self.controls + 1] = UI.CreateButton(self, {
            id = action.id,
            title = action.title,
            target = self,
            onclick = ISPNCConversationDebugWindow.onAction,
            variant = action.variant or "quiet",
        })
    end
    self:requestResponsiveLayout(true)
    self:refreshBlocks()
end

function ISPNCConversationDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 34, bottom = 10 })
    Layout.SetBounds(self.search, rect.x, rect.y, math.min(340, rect.width), 26)
    local flow = Layout.Flow(self.controls, {
        x = rect.x, y = rect.y + 34, width = rect.width,
    }, { scale = self.uiScale, minWidth = 105 })
    local top = flow.bottom + 26
    local gap = 8
    local left = math.floor(rect.width * 0.43)
    Layout.SetBounds(self.blocks, rect.x, top, left,
        rect.height - (top - rect.y))
    Layout.SetBounds(self.details, rect.x + left + gap, top,
        rect.width - left - gap, rect.height - (top - rect.y))
end
end
do -- [folded from PNC_ConversationDebugWindow_Details]
-- Block list refresh and inspection detail projection.

local DebugUI = PNC.ConversationDebugUI
local Internal = DebugUI.Internal
local Model = Internal.Model
local UI = Internal.UI

function ISPNCConversationDebugWindow:addField(label, value, options)
    UI.AddKeyValue(self.details, label, Internal.textValue(value), options)
end

function ISPNCConversationDebugWindow:refreshBlocks()
    local old = Internal.selected(self.blocks)
    local query = self.search and self.search:getText() or ""
    self.blocks:clear()
    for _, item in ipairs(Model.List({ query = query }, self.context)) do
        self.blocks:addItem(item.id, item)
    end
    for index, entry in ipairs(self.blocks.items or {}) do
        if old and old.id == entry.item.id then self.blocks.selected = index end
    end
    if (self.blocks.selected or 0) < 1 and #self.blocks.items > 0 then
        self.blocks.selected = 1
    end
    self:refreshDetails()
end

local function _compareSort1(left, right)
    return tostring(left.id) < tostring(right.id)
end

local function _compareSort2(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function ISPNCConversationDebugWindow:refreshDetails(sandbox)
    self.details:clear()
    local item = Internal.selected(self.blocks)
    if not item then return end
    local inspection = Model.Inspect(item.id, self.context)
    local tr = Internal.tr
    local booleanText = Internal.booleanText
    local statusTone = Internal.statusTone
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Id"), item.id)
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Owner"), item.block.ownerModID)
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Category"), item.block.category)
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Source"), item.block.textSource.pathPattern)
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Registry"), booleanText(item.valid), {
        tone = statusTone(item.valid),
    })
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Translation"), booleanText(item.translationValid), {
        tone = statusTone(item.translationValid),
    })
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Fallback"), booleanText(item.translationFallback), {
        tone = item.translationFallback and "warning" or "text",
    })
    local eligible = inspection and inspection.eligible == true
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Eligibility"), booleanText(eligible), {
        tone = statusTone(eligible),
    })
    if inspection and inspection.reason then
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Reason"), inspection.reason, {
            tone = "warning",
        })
    end
    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Seed"), inspection and inspection.seed)
    for _, errorValue in ipairs(item.errors or {}) do
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Error"), errorValue, { tone = "danger" })
    end
    for _, errorValue in ipairs(item.translationErrors or {}) do
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_TextError"), errorValue, { tone = "danger" })
    end
    local nodes = inspection and inspection.nodes or {}
    PC_Util.sort(nodes, _compareSort1)
    for _, node in ipairs(nodes) do
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Node"), node.id, { tone = "accent" })
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_NodeText"),
            node.textKey or table.concat(node.textKeys or {}, ","))
        for _, choice in ipairs(node.choices or {}) do
            local choiceEligible = choice.eligible == true
            self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Choice"), choice.id, {
                tone = "accent",
            })
            self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_ChoiceStatus"), booleanText(choiceEligible), {
                tone = statusTone(choiceEligible),
            })
            if choice.reason then
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Reason"), choice.reason, {
                    tone = "warning",
                })
            end
            for _, outcome in ipairs(choice.outcomes or {}) do
                local outcomeEligible = outcome.eligible == true
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Outcome"), outcome.id, {
                    tone = "accent",
                })
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_OutcomeStatus"),
                    booleanText(outcomeEligible), {
                        tone = statusTone(outcomeEligible),
                    })
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Weight"), outcome.weight)
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Next"),
                    outcome.next or outcome.close and "close" or "none")
                self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Response"), outcome.responseKey)
                if outcome.reason then
                    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Reason"), outcome.reason, {
                        tone = "warning",
                    })
                end
                for _, effect in ipairs(outcome.effects or {}) do
                    self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Effect"), effect.type, {
                        tone = "success",
                    })
                end
            end
        end
    end
    if sandbox then
            self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_SandboxOutcome"), sandbox.outcomeID, {
            tone = "success",
        })
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_SandboxRoll"), table.concat({
            Internal.textValue(sandbox.roll), Internal.textValue(sandbox.totalWeight),
        }, " / "))
        local axes = {}
        for key in pairs(sandbox.after.relationship or {}) do
            axes[#axes + 1] = key
        end
        PC_Util.sort(axes, _compareSort2)
        for _, key in ipairs(axes) do
            self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Relationship"), key)
            self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_BeforeAfter"), table.concat({
                Internal.textValue(sandbox.before.relationship[key]),
                Internal.textValue(sandbox.after.relationship[key]),
            }, " -> "))
        end
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Persistence"), tr("UI_PsychopatzConversation_Debugger_Status_No"), {
            tone = "success",
        })
        self:addField(tr("UI_PsychopatzConversation_Debugger_Detail_Label_Networked"), tr("UI_PsychopatzConversation_Debugger_Status_No"), {
            tone = "success",
        })
    end
end
end
require "PNC/Conversation/Debug/PNC_ConversationDebugWindow_Actions"
do -- [folded from PNC_ConversationDebugWindow_Lifecycle]
-- Window rendering lifecycle and public open/toggle entry points.

local DebugUI = PNC.ConversationDebugUI
local Internal = DebugUI.Internal
local Model = Internal.Model
local UI = Internal.UI

function ISPNCConversationDebugWindow:prerender()
    local query = self.search and self.search:getText() or ""
    if query ~= self.lastQuery then
        self.lastQuery = query
        self:refreshBlocks()
    elseif self.blocks and self.blocks.selected ~= self.lastSelection then
        self.lastSelection = self.blocks.selected
        self:refreshDetails()
    end
    PsychopatzWindow.prerender(self)
end

function ISPNCConversationDebugWindow:close()
    if self.setCapture then self:setCapture(false) end
    self:setVisible(false)
    self:removeFromUIManager()
    DebugUI.instance = nil
end

function ISPNCConversationDebugWindow:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function DebugUI.Open(context)
    if PNC.Client and PNC.Client.CanUseDebug
        and not PNC.Client.CanUseDebug()
    then return nil end
    local window = DebugUI.instance
    if not window then
        window = UI.NewWindow(ISPNCConversationDebugWindow, {
            title = Internal.tr("UI_PsychopatzConversation_Debugger_Title"),
            resizable = true,
            responsiveSpec = {
                width = 1120, height = 720,
                minWidth = 760, minHeight = 500,
                maxWidth = 1600, maxHeight = 1000,
            },
        })
        window:initialise()
        window:instantiate()
        DebugUI.instance = window
    end
    if type(context) == "table" then
        window.context = Model.NormalizeContext(context)
    end
    window:addToUIManager()
    window:setVisible(true)
    if window.setAlwaysOnTop then window:setAlwaysOnTop(true) end
    if window.setCapture then window:setCapture(true) end
    window:bringToTop()
    window:refreshBlocks()
    return window
end

function DebugUI.Toggle()
    if DebugUI.instance and DebugUI.instance:getIsVisible() then
        DebugUI.instance:close()
        return false
    end
    return DebugUI.Open() ~= nil
end
end
return DebugUI
