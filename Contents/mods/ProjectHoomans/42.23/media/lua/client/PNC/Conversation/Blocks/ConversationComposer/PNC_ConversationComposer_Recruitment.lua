-- Client-side recruitment result composer composition root.
local Conversation = PNC.Conversation
local Composer = Conversation.Composer
do -- [folded from PNC_ConversationComposer_Recruitment_Receive_Context]
-- Client-side recruitment result context and state projection boundary.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal
local ReceiveContext = {}

local activeView = Internal.ActiveView
local receiveRelationshipAfter = Internal.ReceiveRelationshipAfter

function ReceiveContext.Build(args)
    args = type(args) == "table" and args or {}
    local view = activeView(args.npcID)
    if not view then return nil end
    if args.requestID ~= view.spec.context.pendingConversationRequest then
        return nil
    end
    view.spec.context.pendingConversationRequest = nil
    return {
        args = args,
        view = view,
        context = view.spec.context.conversationBlockContext,
        session = view.session,
    }
end

function ReceiveContext.ProjectRejected(state)
    local args = state.args
    local clientState = PNC.Network and PNC.Network.ClientState
    if clientState and args.relationshipDelta then
        clientState.lastConversationDelta = {
            npcID = args.npcID,
            source = "recruitment_rejected",
            delta = args.relationshipDelta,
            before = args.relationshipBefore,
            after = args.relationshipAfter,
            at = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
        }
    end
    receiveRelationshipAfter(
        args.npcID,
        args.relationshipAfter,
        args.relationshipDelta,
        {
            source = "recruitment_rejected",
            eventID = args.eventID,
            revision = args.relationshipAfter
                and args.relationshipAfter.revision,
        }
    )
    state.view.spec.context.lastConversationError = tostring(
        args.reason or "recruitment_rejected"
    )
    if PNC.Core and PNC.Core.LogWarn then
        PNC.Core.LogWarn("Conversation recruitment rejected npc="
            .. tostring(args.npcID or "unknown") .. " reason="
            .. tostring(args.reason or "unknown"))
    end
end

function ReceiveContext.ProjectAccepted(state)
    local args = state.args
    state.view.spec.context.lastConversationRecruitment = {
        route = args.route,
        relationship = args.relationship,
        reason = args.reason,
    }
    receiveRelationshipAfter(
        args.npcID,
        args.relationshipAfter,
        args.relationshipDelta,
        {
            source = "recruitment",
            eventID = args.eventID,
            revision = args.relationshipAfter
                and args.relationshipAfter.revision,
        }
    )
    if PNC.Core and PNC.Core.LogInfo then
        PNC.Core.LogInfo("Conversation recruitment committed npc="
            .. tostring(args.npcID or "unknown") .. " route="
            .. tostring(args.route or "unknown"))
    end
end

Internal.RecruitmentReceiveContext = ReceiveContext
end
do -- [folded from PNC_ConversationComposer_Recruitment_Receive_Presentation]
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
end
do -- [folded from PNC_ConversationComposer_Recruitment_Receive]
-- Client-side recruitment result coordinator.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal
local ReceiveContext = Internal.RecruitmentReceiveContext
local ReceivePresentation = Internal.RecruitmentReceivePresentation

if not ReceiveContext or not ReceivePresentation then return Composer end

function Composer.ReceiveRecruitOutcome(args)
    local state = ReceiveContext.Build(args)
    if not state then return false end
    if state.args.success ~= true then
        ReceiveContext.ProjectRejected(state)
        ReceivePresentation.AppendRejected(state)
        return false, state.args.reason
    end
    ReceiveContext.ProjectAccepted(state)
    ReceivePresentation.AppendAccepted(state)
    return true
end
end
return Composer
