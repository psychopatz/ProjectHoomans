-- Conversation-owned inline (headless) chat adapter facade.
--
-- Core owns the reusable input widget and ConvoEngine owns semantic input/reply
-- processing. This module provides the compact overhead surface on the same
-- conversation/semantic pipeline used by the full conversation UI.
require "PsychopatzCore/Input/PsychopatzKeybinds"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"
require "PNC/Commands/PNC_CompanionTargetResolver"
require "PNC/Conversation/InlineChat/PNC_InlineChatConfig"

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.Conversation.InlineChat = PNC.Conversation.InlineChat or {}
PNC.Conversation.InlineChat.Internal = PNC.Conversation.InlineChat.Internal or {}

local Conversation = PNC.Conversation
local InlineChat = Conversation.InlineChat
local Internal = InlineChat.Internal
local Config = Internal.Config
local Text = PsychopatzCore.Conversation.Text
local CoreInline = PsychopatzCore.Conversation.Inline
local MsgInput = PsychopatzConversationMsgInput

InlineChat.State = InlineChat.State or {}

local function semanticInput()
    pcall(require, "PNC/ConvoEngine/RuntimeFacade")
    local engine = PNC.ConvoEngine
    local input = engine and engine.DialogueInput or nil
    if input and type(input.Submit) == "function" then return input end
    return nil
end

local function label(key, fallback)
    return Text.Resolve({ key = key, fallback = fallback }, fallback)
end

local function resolveRowLabel(row)
    if type(row) ~= "table" then return "" end
    local raw = row.label or row.text
        or (row.display and (row.display.label or row.display.labelFallback))
        or (row.frame and (row.frame.labelFallback or row.frame.utterance))
        or row.id
    if CoreInline and type(CoreInline.ResolveText) == "function" then
        return CoreInline.ResolveText(raw, tostring(row.id or ""))
    end
    if type(raw) == "table" then
        return Text.Resolve(raw, raw.fallback or raw.text or tostring(row.id or ""))
    end
    return tostring(raw or "")
end

local function isPrebuiltRootRow(row)
    local frame = type(row) == "table" and (row.frame or (row.source and row.source.semanticFrame)) or nil
    local kind = tostring(frame and frame.kind or "")
    local route = tostring(frame and frame.route or "")
    local id = tostring(row and row.id or "")
    if id == "view_dossier" or id == "show_debug_text" then return true end
    if kind == "conversation_category" or route == "conversation_category" then return true end
    if kind == "semantic_group" or kind == "semantic_back_navigation" then return true end
    if kind == "conversation_root_choice" and id ~= "goodbye" and id ~= "ask_name" then
        return true
    end
    return false
end

local function resolveRowTooltip(row)
    if type(row) ~= "table" then return nil end
    local raw = row.tooltip
        or (row.display and (row.display.tooltip or row.display.tooltipFallback))
        or (row.frame and row.frame.tooltipFallback)
        or nil
    if type(raw) == "table" then
        local txt = Text.Resolve(raw, raw.fallback or raw.text or "")
        return (txt ~= "") and txt or nil
    end
    if type(raw) == "string" and raw ~= "" then return raw end
    return nil
end

local function extractSemanticQuickReplies(view)
    if type(view) ~= "table" then return nil end
    local out = {}
    local seen = {}
    local function push(row)
        if #out >= 6 or type(row) ~= "table" then return end
        if isPrebuiltRootRow(row) then return end
        local frame = row.frame or (row.source and row.source.semanticFrame) or nil
        local id = tostring(row.id or (frame and frame.candidateID) or ("reply_" .. tostring(#out + 1)))
        if seen[id] then return end
        local lbl = resolveRowLabel(row)
        if lbl == "" then return end
        seen[id] = true
        out[#out + 1] = {
            id = id,
            label = lbl,
            tooltip = resolveRowTooltip(row),
            enabled = row.enabled ~= false,
            frame = frame,
            action = row.action,
            semanticRole = row.semanticRole or (id == "goodbye" and "farewell" or nil),
            isFarewell = row.isFarewell == true or id == "goodbye",
            variant = row.variant,
            _source = "semantic_host",
        }
    end
    if type(view.semanticSuggestionRows) == "table" and #view.semanticSuggestionRows > 0 then
        for _, row in ipairs(view.semanticSuggestionRows) do push(row) end
    end
    if #out == 0 and type(view.semanticSuggestions) == "table" then
        local proj = view.semanticSuggestions
        local selectedGroup
        for _, group in ipairs(proj.groups or {}) do
            if group.id == proj.currentGroupID then selectedGroup = group; break end
        end
        if not selectedGroup and #(proj.groups or {}) > 0 then
            selectedGroup = proj.groups[1]
        end
        local candidates = (selectedGroup and selectedGroup.candidates) or proj.candidates or {}
        for _, cand in ipairs(candidates) do push(cand) end
    end
    if #out == 0 then return nil end
    return out
end

local function activeQuickReplies(view)
    local tollConvo = PNC.FactionTollConversation
    if type(tollConvo) == "table" and type(tollConvo.ActiveDemand) == "table"
        and type(tollConvo.BuildChoices) == "function"
    then
        local choices = tollConvo.BuildChoices(tollConvo.ActiveDemand) or {}
        if #choices > 0 then
            local rows = {}
            for i = 1, #choices do
                local c = choices[i]
                local variant = (c.id == "pay" or c.id == "spare") and "positive"
                    or ((c.id == "refuse" or c.id == "no_mercy") and "danger" or "neutral")
                rows[i] = {
                    id = tostring(c.id or ""),
                    label = tostring(c.label or c.id or ""),
                    tooltip = c.tooltip,
                    enabled = c.enabled ~= false,
                    semanticRole = c.intent,
                    isFarewell = (c.id == "leave"),
                    variant = variant,
                    _source = "faction_toll",
                }
            end
            InlineChat.State.activeQuickReplies = rows
            return rows
        end
    end
    local surface = PNC.ConvoEngine and PNC.ConvoEngine.CombatResponseSurface or nil
    local active = surface and surface.active or nil
    if type(active) == "table" and type(active.rows) == "table" and #active.rows > 0 then
        local promptNPC = tostring(active.npcID or "")
        local matches = (promptNPC == "")
            or (InlineChat.State and InlineChat.State.mode == Config.MODE_NEARBY)
            or (InlineChat.State and tostring(InlineChat.State.targetID or "") == promptNPC)
        if not matches then
            for _, entry in ipairs(InlineChat.State and InlineChat.State.entries or {}) do
                if tostring(entry and entry.id or "") == promptNPC then
                    matches = true
                    break
                end
            end
        end
        if matches then
            local rows = {}
            for i = 1, #active.rows do
                local r = active.rows[i]
                rows[i] = {
                    id = tostring(r.id or ""),
                    label = resolveRowLabel(r),
                    tooltip = resolveRowTooltip(r),
                    enabled = r.enabled ~= false,
                    semanticRole = r.semanticRole,
                    isFarewell = r.isFarewell,
                    variant = r.variant,
                    _source = "combat_surface",
                }
            end
            InlineChat.State.activeQuickReplies = rows
            return rows
        end
    end
    local host = view or (InlineChat.State and InlineChat.State.host) or nil
    local session = host and host.session or nil
    if session
        and type(session.isExclusiveBranchActive) == "function"
        and session:isExclusiveBranchActive() == true
        and type(session.presentedChoices) == "table"
        and #session.presentedChoices > 0
    then
        local rows = {}
        for i = 1, #session.presentedChoices do
            local c = session.presentedChoices[i]
            if type(c) == "table" then
                rows[#rows + 1] = {
                    id = tostring(c.id or ("branch_" .. tostring(i))),
                    label = resolveRowLabel(c),
                    tooltip = resolveRowTooltip(c),
                    enabled = c.enabled ~= false,
                    semanticRole = c.semanticRole,
                    isFarewell = c.isFarewell == true,
                    isBackout = c.isBackout == true,
                    variant = c.variant,
                    _source = "session_branch",
                    _sessionChoice = c,
                }
            end
        end
        if #rows > 0 then
            InlineChat.State.activeQuickReplies = rows
            return rows
        end
    end
    if InlineChat.State and InlineChat.State.hasUserSubmitted == true then
        local semanticRows = extractSemanticQuickReplies(view or InlineChat.State.host)
        InlineChat.State.activeQuickReplies = semanticRows
        return semanticRows
    end
    -- Before the user submits, still surface the single promoted conversation_landing
    -- affection pill (e.g. Hug / Kiss / "I love you.") if present on the host's landing
    -- suggestions, without crowding the bar with general topic rows.
    local hostView = view or (InlineChat.State and InlineChat.State.host) or nil
    local proj = type(hostView) == "table" and hostView.semanticSuggestions or nil
    local landingCandidates = nil
    if type(proj) == "table" then
        for _, grp in ipairs(proj.groups or {}) do
            if grp.id == "conversation_landing" and type(grp.candidates) == "table" then
                landingCandidates = grp.candidates
                break
            end
        end
        landingCandidates = landingCandidates or proj.candidates
    end
    if type(landingCandidates) == "table" then
        for i = 1, #landingCandidates do
            local cand = landingCandidates[i]
            local cid = type(cand) == "table" and tostring(cand.id or "") or ""
            local gid = type(cand) == "table" and tostring(cand.groupID or "") or ""
            local pid = type(cand) == "table" and tostring(cand.providerID or "") or ""
            if gid == "conversation_landing"
                and (pid == "projecthoomans.social_context"
                    or cid:sub(1, 20) == "social.choreography."
                    or cid:sub(1, 17) == "social.affection.")
                and cand.enabled ~= false
            then
                local lbl = resolveRowLabel(cand)
                if lbl ~= "" then
                    local frame = cand.frame or (cand.source and cand.source.semanticFrame) or nil
                    local promotedRow = {
                        {
                            id = cid,
                            label = lbl,
                            tooltip = resolveRowTooltip(cand),
                            enabled = true,
                            frame = frame,
                            action = cand.action,
                            semanticRole = cand.semanticRole,
                            variant = cand.variant,
                            _source = "semantic_host",
                        },
                    }
                    InlineChat.State.activeQuickReplies = promotedRow
                    return promotedRow
                end
            end
        end
    end
    InlineChat.State.activeQuickReplies = nil
    return nil
end

local function stateFor(view, part)
    local input = semanticInput()
    local result
    if input and type(input.GetState) == "function" then
        result = input.GetState(view, part)
    else
        local pbrainz = PNC.PBrainZ
        local status, enabled, visible = "", false, true
        if not view or not view.session then
            status = label("UI_PsychopatzConversation_LLM_StatusOpen", "OPEN A CONVERSATION")
        elseif view.session.llmPending
            or view.session.semanticDialoguePending
            or (pbrainz and pbrainz.GetPending and pbrainz.GetPending())
        then
            status = label("UI_PsychopatzConversation_LLM_StatusWaiting", "WAITING FOR NPC RESPONSE...")
        elseif type(view.isConversationInteractive) ~= "function"
            or not view:isConversationInteractive()
        then
            status = label("UI_PsychopatzConversation_LLM_StatusSpeaking", "NPC IS SPEAKING...")
        else
            enabled = true
        end
        result = {
            visible = visible,
            enabled = enabled,
            statusText = status,
            sendKey = "UI_PsychopatzConversation_LLM_Send",
        }
    end
    if type(result) == "table" then
        if InlineChat.State and InlineChat.State.mode == Config.MODE_NEARBY then
            result.hasMultipleTargets = false
        end
        result.quickReplies = activeQuickReplies(view)
    end
    return result
end

local function submitSemanticFirst(view, value, part)
    local input = semanticInput()
    if input and type(input.Submit) == "function" then
        return input.Submit(view, value, part)
    end
    return false, "semantic_input_unavailable"
end

function InlineChat.CreateInputPart(bounds, options)
    options = options or {}
    options.partID = options.partID or "msgInput"
    options.minimumWidth = options.minimumWidth or 280
    options.minimumHeight = options.minimumHeight or 82
    options.title = options.title or {
        key = "UI_PsychopatzConversation_Panel_MsgInput",
        fallback = "TYPE TO TALK",
    }
    options.submit = options.submit or submitSemanticFirst
    options.getState = options.getState or stateFor
    options.resolveText = options.resolveText or label
    options.maxInputLength = options.maxInputLength or Config.MAX_INPUT_LENGTH
    options.submitOnEnter = options.submitOnEnter ~= false
    options.tooltipKey = options.tooltipKey
        or "UI_PsychopatzConversation_LLM_InputTooltip"
    options.sendKey = options.sendKey or "UI_PsychopatzConversation_LLM_Send"
    options.sendTitle = options.sendTitle or "UI_PsychopatzConversation_LLM_Send"
    return MsgInput:new(bounds.x, bounds.y, bounds.width, bounds.height, options)
end

function InlineChat.IsActive()
    return InlineChat.State and InlineChat.State.part ~= nil
end

InlineChat.GetState = stateFor
InlineChat.ResolveText = label
Conversation.CreateInlineInput = InlineChat.CreateInputPart

require "PNC/Conversation/InlineChat/PNC_InlineChatDiagnostics"
require "PNC/Conversation/InlineChat/PNC_InlineChatTargets"
require "PNC/Conversation/InlineChat/PNC_InlineChatHosts"
require "PNC/Conversation/InlineChat/PNC_InlineChatLifecycle"

local Lifecycle = Internal.Lifecycle
Lifecycle.Register()

return InlineChat
