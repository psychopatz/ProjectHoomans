PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Composer = Conversation.Composer or {}
Conversation.Composer = Composer

require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Runtime"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Context"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Requests"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Blocks"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Outcomes"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Recruitment"
do -- [folded from PNC_ConversationComposer_SettlementAdmission]
local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal

local activeView = Internal.ActiveView
local appendDiary = Internal.AppendDiary
local dialoguePayload = Internal.DialoguePayload
local notifyFailure = Internal.NotifyFailure
local portraitAnimationForReaction = Internal.PortraitAnimationForReaction
local resolveDialogueLine = Internal.ResolveDialogueLine
local resolvedDialogue = Internal.ResolvedDialogue

function Composer.PumpSettlementVisitExpiry()
    local conversation = PsychopatzCore and PsychopatzCore.Conversation
    local view = conversation and conversation.instance or nil
    local context = view and view.spec and view.spec.context
        and view.spec.context.conversationBlockContext or nil
    local visit = context and context.settlementVisit or nil
    local at = getGameTime and getGameTime()
        and getGameTime().getWorldAgeHours
        and tonumber(getGameTime():getWorldAgeHours()) or 0
    if not visit or visit.active ~= true
        or (tonumber(visit.expiresAt) or 0) > at
    then
        return false
    end
    local relationship = Conversation.Relationship
    local summary = relationship and relationship.GetPresentation
        and relationship.GetPresentation(context.npcID) or nil
    if summary and relationship.ReceivePresentation then
        summary.settlementVisit = nil
        relationship.ReceivePresentation(summary, nil, {
            source = "settlement_visit_expired_local",
        })
    end
    if PNC.Client and PNC.Client.RequestConversationRelationship then
        PNC.Client.RequestConversationRelationship(context.npcID)
    end
    return true
end

function Composer.ReceiveSettlementAdmissionOutcome(args)
    args = type(args) == "table" and args or {}
    local view = activeView(args.npcID)
    if not view then return false end
    if args.requestID ~= view.spec.context.pendingConversationRequest then
        return false
    end
    view.spec.context.pendingConversationRequest = nil
    if args.success ~= true then
        view.spec.context.lastConversationError = tostring(
            args.reason or "settlement_admission_rejected"
        )
        if PNC.Client and PNC.Client.RequestConversationRelationship then
            PNC.Client.RequestConversationRelationship(args.npcID)
        end
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", args.reason)
        return false, args.reason
    end
    local context = view.spec.context.conversationBlockContext
    local acceptedLine = resolveDialogueLine(
        "social.settlement_admission.accepted",
        context,
        nil,
        tostring(args.npcID or "npc") .. ":settlement_admission:" .. tostring(args.requestID or ""),
        "I'll take that place. I'll pull my weight and keep my side of camp in order."
    )
    appendDiary(args.npcID, {
        kind = "settlement_admission",
        choiceID = "settlement_admission",
        playerText = resolvedDialogue(dialoguePayload(
            nil,
            "UI_PsychopatzConversation_Choice_SettlementAdmission",
            context
        )),
        npcText = resolvedDialogue(acceptedLine),
        admission = args.admission,
        reason = args.reason,
        at = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    })
    local session = view.session
    if session then
        session:queueMessage("npc", acceptedLine, {
            portraitAnimation = portraitAnimationForReaction(
                args.npcReaction
            ),
        })
        session.pendingClose = true
        session.pendingCloseReason = args.closeReason
            or "settlement_member_admitted"
        if #session.queue == 0 then session:finishPending() end
    end
    return true
end
end
do -- [folded from PNC_ConversationComposer_AmbientVisit]
local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal

local activeView = Internal.ActiveView
local appendDiary = Internal.AppendDiary
local dialoguePayload = Internal.DialoguePayload
local notifyFailure = Internal.NotifyFailure
local portraitAnimationForReaction = Internal.PortraitAnimationForReaction
local resolveDialogueLine = Internal.ResolveDialogueLine
local resolvedDialogue = Internal.ResolvedDialogue

function Composer.ReceiveAmbientVisitOutcome(args)
    args = type(args) == "table" and args or {}
    local view = activeView(args.npcID)
    if not view then return false end
    if args.requestID ~= view.spec.context.pendingConversationRequest then
        return false
    end
    view.spec.context.pendingConversationRequest = nil
    if args.success ~= true then
        view.spec.context.lastConversationError = tostring(
            args.reason or "ambient_visit_rejected"
        )
        notifyFailure(view, "UI_PsychopatzConversation_Status_ChoiceRejected", args.reason)
        return false, args.reason
    end
    local context = view.spec.context.conversationBlockContext
    local acceptedLine = resolveDialogueLine(
        "social.ambient_visit.accepted",
        context,
        nil,
        tostring(args.npcID or "npc") .. ":ambient_visit:" .. tostring(args.requestID or ""),
        "I could use a safe spot for a while. Thanks for letting me stay."
    )
    appendDiary(args.npcID, {
        kind = "ambient_visit",
        choiceID = "ambient_visit",
        playerText = resolvedDialogue(dialoguePayload(
            nil,
            "UI_PsychopatzConversation_Choice_AmbientVisit",
            context
        )),
        npcText = resolvedDialogue(acceptedLine),
        visit = args.visit,
        reason = args.reason,
        at = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0,
    })
    local session = view.session
    if session then
        session:queueMessage("npc", acceptedLine, {
            portraitAnimation = portraitAnimationForReaction(
                args.npcReaction
            ),
        })
        session.pendingClose = true
        session.pendingCloseReason = args.closeReason
            or "ambient_visit_started"
        if #session.queue == 0 then session:finishPending() end
    end
    if PNC.Client and PNC.Client.RequestConversationRelationship then
        PNC.Client.RequestConversationRelationship(args.npcID)
    end
    return true
end
end
do -- [folded from PNC_ConversationComposer_Departure]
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
            local npcID = args.npcID
            local function setPreview(highlighted)
                local rel = PNC.Conversation and PNC.Conversation.Relationship or nil
                if rel and type(rel.SetPreviewRequirement) == "function" then
                    rel.SetPreviewRequirement(npcID, highlighted and "departure" or "inspect")
                end
            end
            local confirmText = dialoguePayload(
                nil,
                "UI_PsychopatzConversation_Choice_DisbandConfirm",
                context
            )
            local cancelText = dialoguePayload(
                nil,
                "UI_PsychopatzConversation_Choice_DisbandCancel",
                context
            )
            if type(session.openConfirmBranch) == "function" then
                session:queueMessage("npc", warningLine)
                session:openConfirmBranch({
                    id = "departure_confirm",
                    kind = "confirmation",
                    owner = "ProjectHoomans",
                    returnNode = "menu",
                    confirm = {
                        id = "disband_confirm",
                        kind = "action",
                        variant = "danger",
                        text = confirmText,
                        utterance = confirmText,
                        aliases = {
                            "I'm sure. Pack your things and go.",
                            "pack your things",
                            "go",
                            "leave",
                            "yes",
                            "confirm",
                        },
                        intent = "CONFIRM",
                        stance = "positive",
                        polarity = "positive",
                        onHighlightChanged = function(_, highlighted)
                            setPreview(highlighted)
                        end,
                        action = function()
                            setPreview(true)
                            Composer.RequestDeparture(npcID, true)
                        end,
                    },
                    cancelID = "disband_cancel",
                    cancelLabel = cancelText,
                    cancelLog = true,
                    onExit = function()
                        if view and view.spec and view.spec.context then
                            view.spec.context.pendingDepartureWarning = nil
                        end
                        if context then context.pendingDepartureWarning = nil end
                        setPreview(false)
                    end,
                })
                if #session.queue == 0 then session:finishPending() end
            else
                session:queueMessage("npc", warningLine)
                returnToMenu(view, context)
            end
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
            if type(session.popBranch) == "function" and session:getActiveBranch() ~= nil then
                session:popBranch({ reason = "departure_rejected", returnNode = "menu" })
            else
                returnToMenu(view, context)
            end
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
end
do -- [folded from PNC_ConversationComposer_GiftPresentation]
local Conversation = PNC.Conversation
local Composer = Conversation.Composer
Composer.Internal = Composer.Internal or {}
local Internal = Composer.Internal

local function friendlyGiftName(itemType)
    local value = tostring(itemType or "")
    local short = string.match(value, "([^%.]+)$") or value
    short = string.gsub(short, "_", " ")
    short = string.gsub(short, "(%l)(%u)", "%1 %2")
    short = string.gsub(short, "(%a)(%d)", "%1 %2")
    short = string.gsub(short, "(%d)(%a)", "%1 %2")
    short = string.gsub(short, "^%s+", "")
    short = string.gsub(short, "%s+$", "")
    return short ~= "" and short or "item"
end

local function giftArticle(value)
    local initial = string.lower(string.sub(tostring(value or "item"), 1, 1))
    return string.find("aeiou", initial, 1, true) and "an" or "a"
end

local function formatGiftOffer(itemTypes)
    local counts = {}
    local order = {}
    for _, itemType in ipairs(type(itemTypes) == "table" and itemTypes or {}) do
        local name = friendlyGiftName(itemType)
        if not counts[name] then
            counts[name] = 0
            order[#order + 1] = name
        end
        counts[name] = counts[name] + 1
    end
    local total = 0
    local parts = {}
    for _, name in ipairs(order) do
        local count = counts[name]
        total = total + count
        parts[#parts + 1] = count > 1
            and tostring(count) .. " x " .. name or name
    end
    if total == 1 then
        local name = order[1] or "item"
        return {
            count = 1,
            itemName = giftArticle(name) .. " " .. name,
            itemSummary = name,
            variant = "single",
        }
    end
    return {
        count = total,
        itemName = #parts > 0 and table.concat(parts, ", ") or "these items",
        itemSummary = #parts > 0 and table.concat(parts, ", ") or "these items",
        variant = "multiple",
    }
end

local function giftOfferKey(offer, itemTypes, context)
    local hash = 17
    local source = table.concat({
        tostring(context and context.npcID or ""),
        table.concat(type(itemTypes) == "table" and itemTypes or {}, ":"),
        tostring(math.floor(tonumber(context and context.worldAgeHours) or 0) / 24),
    }, "|")
    for index = 1, #source do
        hash = (hash * 31 + string.byte(source, index)) % 2147483647
    end
    if offer.variant == "single" then
        return hash % 2 == 0 and "gift.offer.single" or "gift.offer.single.alt"
    end
    return hash % 2 == 0 and "gift.offer.multiple" or "gift.offer.multiple.alt"
end


Internal.FormatGiftOffer = formatGiftOffer
Internal.GiftOfferKey = giftOfferKey
end
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Gifts"
require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Menu"

return Composer
