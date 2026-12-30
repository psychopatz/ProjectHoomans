-- Conversation-owned semantic frame routing.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Input = PNC.ConvoEngine.DialogueInput
local Internal = Input.Internal
local Suggestions = Internal.Suggestions

function Internal.SubmitCoreAuthoredFrame(view, frame, options)
    if type(options) ~= "table" or options.coreAuthoredChoice ~= true then
        return false
    end
    local allowed, receiptOrReason = Internal.BeginDirectFrame(
        view, frame, options
    )
    if not allowed then return true, false, receiptOrReason end
    local authoredChoice = options.authoredChoice
    if type(authoredChoice) ~= "table" then
        return true, false, "conversation_root_choice_unavailable"
    end
    Input.ActiveView = view
    if type(authoredChoice.action) == "function" then
        local context = view and view.session
            and view.session.context
            or view and view.spec and view.spec.context or {}
        local prevSuppress = view and view._suppressNextPlayerInputEcho or nil
        if type(view) == "table" then
            view._suppressNextPlayerInputEcho = true
        end
        local okAction, errAction = pcall(
            authoredChoice.action,
            context,
            authoredChoice.source,
            view and view.session
        )
        if type(view) == "table" then
            view._suppressNextPlayerInputEcho = prevSuppress
        end
        if not okAction then error(errAction) end
    end
    Internal.FinishDirectFrame(view, receiptOrReason)
    return true, true, "accepted"
end

local function submitConversationRootFrame(view, frame)
    if not Suggestions.IsConversationRootChoiceFrame
        or not Suggestions.IsConversationRootChoiceFrame(frame)
    then
        return false
    end
    local allowed, receiptOrReason = Internal.BeginDirectFrame(view, frame)
    if not allowed then return true, false, receiptOrReason end
    Input.ActiveView = view
    local composer = PNC.Conversation
        and PNC.Conversation.Composer or nil
    if not composer then return true, false, "conversation_root_unavailable" end
    local choice
    local resolveReason
    if type(composer.ResolveSemanticRootChoice) == "function" then
        choice, resolveReason = composer.ResolveSemanticRootChoice(
            view, frame
        )
    else
        resolveReason = "conversation_root_resolver_unavailable"
    end
    if not choice then return true, false, resolveReason end
    local accepted
    if view.session and type(view.session.selectChoice) == "function" then
        accepted = view.session:selectChoice(choice)
    else
        return true, false, "conversation_root_choice_unavailable"
    end
    if accepted == true then Internal.FinishDirectFrame(view, receiptOrReason) end
    return true, accepted, accepted == true and "accepted"
        or "conversation_root_choice_rejected"
end

function Internal.SubmitConversationFrame(view, frame, options)
    local handled, accepted, reason = submitConversationRootFrame(view, frame)
    if handled then return handled, accepted, reason end
    return false
end

return Input
