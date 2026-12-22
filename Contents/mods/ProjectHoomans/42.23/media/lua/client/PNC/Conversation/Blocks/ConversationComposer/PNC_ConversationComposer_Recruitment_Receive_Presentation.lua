-- Client-side recruitment result response and presentation boundary.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal
local Presentation = {}

local appendDiary = Internal.AppendDiary
local dialoguePayload = Internal.DialoguePayload
local notifyFailure = Internal.NotifyFailure
local portraitAnimationForReaction = Internal.PortraitAnimationForReaction
local resolveDialogueLine = Internal.ResolveDialogueLine
local resolvedDialogue = Internal.ResolvedDialogue

local function rejectReasonFromKey(responseKey, fallbackReason)
    local key = string.lower(tostring(responseKey or ""))
    local matched = string.match(key, "^recruitment%.reject%.([%w_]+)")
    if matched and matched ~= "" then return matched end
    return string.lower(tostring(fallbackReason or "general"))
end

local function rejectedReplyPayload(args, context)
    local rejectReason = rejectReasonFromKey(args.responseKey, args.reason)
    return resolveDialogueLine(
        "social.recruitment.rejected",
        context,
        {
            route = args.route or "none",
            rejectReason = rejectReason,
            hasBondedGroupKin = type(args.bondedGroupKin) == "table",
        },
        tostring(args.npcID or "npc") .. ":recruit:rej:" .. tostring(args.requestID or ""),
        "No thanks. I'm better off sticking to my own path for now."
    )
end

local function acceptedReplyPayload(args, context)
    return resolveDialogueLine(
        "social.recruitment.accepted",
        context,
        {
            route = args.route or "admire",
            hasBondedGroupKin = type(args.bondedGroupKin) == "table",
        },
        tostring(args.npcID or "npc") .. ":recruit:acc:" .. tostring(args.requestID or ""),
        "Alright, I'll join you. Better odds together than out here alone."
    )
end

function Presentation.AppendRejected(state)
    local args = state.args
    local session = state.session
    local context = state.context
    appendDiary(args.npcID, {
        kind = "recruitment",
        choiceID = "recruit",
        playerText = resolvedDialogue(dialoguePayload(
            nil,
            "UI_PsychopatzConversation_Choice_Recruit",
            context
        )),
        npcText = resolvedDialogue(rejectedReplyPayload(args, context)),
        delta = args.relationshipDelta,
        before = args.relationshipBefore,
        after = args.relationshipAfter,
        recruitment = args.relationship,
        reason = args.reason,
        at = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    })
    if session then
        if args.responseKey then
            session:queueMessage(
                "npc",
                rejectedReplyPayload(args, context),
                { portraitAnimation = portraitAnimationForReaction(
                    args.npcReaction
                ) }
            )
            state.view.spec.nodes.menu = Composer.BuildMenuNode(
                context,
                context and context.conversationMenuOptions
            )
            session.pendingClose = false
            session.pendingCloseReason = nil
            session.pendingNext = "menu"
            if #session.queue == 0 then session:finishPending() end
        else
            notifyFailure(state.view, "UI_PsychopatzConversation_Status_ChoiceRejected", args.reason)
        end
    else
        notifyFailure(state.view, "UI_PsychopatzConversation_Status_ChoiceRejected", args.reason)
    end
end

function Presentation.AppendAccepted(state)
    local args = state.args
    local context = state.context
    appendDiary(args.npcID, {
        kind = "recruitment",
        choiceID = "recruit",
        playerText = resolvedDialogue(dialoguePayload(
            nil, "UI_PsychopatzConversation_Choice_Recruit", context
        )),
        npcText = resolvedDialogue(acceptedReplyPayload(args, context)),
        delta = args.relationshipDelta,
        before = args.relationshipBefore,
        after = args.relationshipAfter,
        recruitment = args.relationship,
        reason = args.reason,
        at = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    })
    local session = state.session
    if session then
        session:queueMessage(
            "npc",
            acceptedReplyPayload(args, context),
            { portraitAnimation = portraitAnimationForReaction(
                args.npcReaction
            ) }
        )
        session.pendingClose = true
        session.pendingCloseReason = args.closeReason or "recruited"
        if #session.queue == 0 then session:finishPending() end
    end
end

Internal.RecruitmentReceivePresentation = Presentation

return Presentation
