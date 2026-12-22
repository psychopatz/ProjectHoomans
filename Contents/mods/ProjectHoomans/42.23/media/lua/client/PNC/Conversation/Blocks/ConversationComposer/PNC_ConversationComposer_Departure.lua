-- Client presentation for the authoritative departure warning branch.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal

local activeView = Internal.ActiveView
local appendDiary = Internal.AppendDiary
local notifyFailure = Internal.NotifyFailure
local receiveRelationshipAfter = Internal.ReceiveRelationshipAfter
local resolveDialogueLine = Internal.ResolveDialogueLine
local resolvedDialogue = Internal.ResolvedDialogue

local function departurePayload(responseKey, context, extra, fallbackText)
    local key = tostring(responseKey or "departure.warning")
    local poolID = (string.sub(key, 1, 7) == "social.") and key or ("social." .. key)
    return resolveDialogueLine(
        poolID,
        context,
        extra,
        tostring(context and context.npcID or "npc") .. ":" .. poolID,
        fallbackText
    )
end

local function returnToMenu(view, context)
    local session = view and view.session
    if not session then return end
    view.spec.nodes.menu = Composer.BuildMenuNode(
        context,
        context and context.conversationMenuOptions
    )
    session.pendingClose = false
    session.pendingCloseReason = nil
    session.pendingNext = "menu"
    if #session.queue == 0 then session:finishPending() end
end

function Composer.ReceiveDepartureOutcome(args)
    args = type(args) == "table" and args or {}
    local view = activeView(args.npcID)
    if not view then return false end
    if args.requestID ~= view.spec.context.pendingConversationRequest then
        return false
    end
    view.spec.context.pendingConversationRequest = nil
    local context = view.spec.context.conversationBlockContext
    local session = view.session
    if args.relationshipAfter then
        receiveRelationshipAfter(
            args.npcID,
            args.relationshipAfter,
            args.relationshipDelta,
            {
                source = "colonist_departure",
                eventID = args.eventID,
                revision = args.relationshipAfter.revision,
            }
        )
    end
    if args.warning == true then
        view.spec.context.pendingDepartureWarning = true
        local warningLine = departurePayload(
            args.responseKey or "departure.warning",
            context,
            nil,
            "If you cast me out, I will leave this group and make my own way. You cannot take that back."
        )
        if context then
            context.pendingDepartureWarning = true
            appendDiary(args.npcID, {
                kind = "colonist_departure",
                choiceID = "disband",
                npcText = resolvedDialogue(warningLine),
                departure = args.departure,
                reason = args.reason,
            })
        end
        if session then
            session:queueMessage("npc", warningLine)
            returnToMenu(view, context)
        end
        return false, args.reason
    end
    view.spec.context.pendingDepartureWarning = nil
    if context then context.pendingDepartureWarning = nil end
    if args.success ~= true then
        view.spec.context.lastConversationError = tostring(
            args.reason or "departure_rejected"
        )
        if session and args.responseKey then
            session:queueMessage("npc", departurePayload(
                args.responseKey,
                context,
                { reason = args.reason or "departure_rejected" },
                "I am not leaving right now. That decision is not yours to make."
            ))
            returnToMenu(view, context)
        else
            notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", args.reason)
        end
        return false, args.reason
    end
    local confirmedLine = departurePayload(
        args.responseKey or "departure.confirmed",
        context,
        nil,
        "Understood. I will take my chances elsewhere. Remember what you chose."
    )
    if context then
        appendDiary(args.npcID, {
            kind = "colonist_departure",
            choiceID = "disband_confirm",
            npcText = resolvedDialogue(confirmedLine),
            delta = args.relationshipDelta,
            before = args.relationshipBefore,
            after = args.relationshipAfter,
            reason = args.reason,
        })
    end
    if session then
        session:queueMessage("npc", confirmedLine)
        session.pendingClose = true
        session.pendingCloseReason = args.closeReason or "colonist_departed"
        if #session.queue == 0 then session:finishPending() end
    end
    return true
end

return Composer
