-- Client-side authoritative conversation action requests (recruit, admission,
-- ambient visit, departure).
local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal

local activeView = Internal.ActiveView
local lifecycleState = Internal.LifecycleState
local notifyFailure = Internal.NotifyFailure
local requestID = Internal.RequestID
local ensureLease = Internal.EnsureLease
local sendRequest = Internal.SendRequest

function Composer.PumpLocalRequests()
    local requests = Composer.localRequests
    Composer.localRequests = {}
    for _, request in ipairs(requests) do
        if request.command == PNC.Const.CMD_CONVERSATION_RECRUIT_REQUEST
            and Conversation.Authority.HandleRecruit
        then
            Conversation.Authority.HandleRecruit(request.player, request.payload)
        elseif request.command
            == PNC.Const.CMD_CONVERSATION_SETTLEMENT_ADMISSION_REQUEST
            and Conversation.Authority.HandleSettlementAdmission
        then
            Conversation.Authority.HandleSettlementAdmission(
                request.player,
                request.payload
            )
        elseif request.command
            == PNC.Const.CMD_CONVERSATION_AMBIENT_VISIT_REQUEST
            and Conversation.Authority.HandleAmbientVisit
        then
            Conversation.Authority.HandleAmbientVisit(
                request.player,
                request.payload
            )
        elseif request.command == PNC.Const.CMD_CONVERSATION_DEPARTURE_REQUEST
            and Conversation.Authority.HandleDeparture
        then
            Conversation.Authority.HandleDeparture(
                request.player, request.payload
            )
        end
    end
end

function Composer.RequestSettlementAdmission(npcID)
    local view = activeView(npcID)
    local lifecycle = lifecycleState(view)
    if not view then return false, "conversation_not_ready" end
    if not lifecycle then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", "conversation_not_ready")
        return false, "conversation_not_ready"
    end
    local leaseReady, leaseReason = ensureLease(view)
    if not leaseReady then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", leaseReason)
        return false, leaseReason
    end
    local id = requestID("settlement_admission")
    local context = view.spec.context.conversationBlockContext
    local visit = context and context.settlementVisit or nil
    view.spec.context.pendingConversationRequest = id
    local sent, reason = sendRequest(
        PNC.Const.CMD_CONVERSATION_SETTLEMENT_ADMISSION_REQUEST,
        {
            requestID = id,
            npcID = tostring(npcID),
            token = lifecycle.token,
            visitID = visit and visit.visitID or nil,
        }
    )
    if not sent then
        view.spec.context.pendingConversationRequest = nil
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", reason)
    end
    return sent, reason
end

function Composer.RequestAmbientVisit(npcID)
    local view = activeView(npcID)
    local lifecycle = lifecycleState(view)
    if not view then return false, "conversation_not_ready" end
    if not lifecycle then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", "conversation_not_ready")
        return false, "conversation_not_ready"
    end
    local leaseReady, leaseReason = ensureLease(view)
    if not leaseReady then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", leaseReason)
        return false, leaseReason
    end
    local id = requestID("ambient_visit")
    view.spec.context.pendingConversationRequest = id
    local sent, reason = sendRequest(
        PNC.Const.CMD_CONVERSATION_AMBIENT_VISIT_REQUEST,
        {
            requestID = id,
            npcID = tostring(npcID),
            token = lifecycle.token,
        }
    )
    if not sent then
        view.spec.context.pendingConversationRequest = nil
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", reason)
    end
    return sent, reason
end

function Composer.RequestRecruit(npcID)
    local view = activeView(npcID)
    local lifecycle = lifecycleState(view)
    if not view then return false, "conversation_not_ready" end
    if not lifecycle then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", "conversation_not_ready")
        return false, "conversation_not_ready"
    end
    local leaseReady, leaseReason = ensureLease(view)
    if not leaseReady then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", leaseReason)
        return false, leaseReason
    end
    local id = requestID("recruit")
    view.spec.context.pendingConversationRequest = id
    local sent, reason = sendRequest(
        PNC.Const.CMD_CONVERSATION_RECRUIT_REQUEST,
        {
            requestID = id,
            npcID = tostring(npcID),
            token = lifecycle.token,
        }
    )
    if not sent then
        view.spec.context.pendingConversationRequest = nil
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", reason)
    end
    return sent, reason
end

function Composer.RequestDeparture(npcID, confirm)
    local view = activeView(npcID)
    local lifecycle = lifecycleState(view)
    if not view then return false, "conversation_not_ready" end
    if not lifecycle then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", "conversation_not_ready")
        return false, "conversation_not_ready"
    end
    local leaseReady, leaseReason = ensureLease(view)
    if not leaseReady then
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", leaseReason)
        return false, leaseReason
    end
    local id = requestID("departure")
    view.spec.context.pendingConversationRequest = id
    local sent, reason = sendRequest(
        PNC.Const.CMD_CONVERSATION_DEPARTURE_REQUEST,
        {
            requestID = id,
            npcID = tostring(npcID),
            token = lifecycle.token,
            confirm = confirm == true,
        }
    )
    if not sent then
        view.spec.context.pendingConversationRequest = nil
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", reason)
    end
    return sent, reason
end

return Composer
