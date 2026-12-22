-- Client-side recruited-companion root choice provider.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal
local Companion = {}

local dialoguePayload = Internal.MenuDialoguePayload

local function setPreviewRequirement(context, highlighted, requirement)
    local relationship = Conversation.Relationship
        or PNC.Conversation.Relationship
    if relationship and relationship.SetPreviewRequirement then
        local ok, reason = relationship.SetPreviewRequirement(
            context.npcID,
            highlighted and requirement or "inspect"
        )
        if not ok and PNC.Core and PNC.Core.LogWarn then
            PNC.Core.LogWarn(
                "Conversation relationship preview unavailable npc="
                    .. tostring(context.npcID or "")
                    .. " reason=" .. tostring(reason or "unknown")
            )
        end
    end
end

local function appendUnrecruitedChoices(choices, context)
    if context.settlementVisit
        and context.settlementVisit.active == true
    then
        choices[#choices + 1] = {
            id = "settlement_admission",
            semantic = {
                route = "conversation_root_choice",
                actionID = "settlement_admission",
                groupID = "conversation_actions",
            },
            text = dialoguePayload(
                nil,
                "UI_PsychopatzConversation_Choice_SettlementAdmission",
                context
            ),
            action = function()
                Composer.RequestSettlementAdmission(context.npcID)
            end,
        }
    end

    if context.ambientVisitPreview
        and context.ambientVisitPreview.eligible == true
    then
        choices[#choices + 1] = {
            id = "ambient_visit",
            semantic = {
                route = "conversation_root_choice",
                actionID = "ambient_visit",
                groupID = "conversation_actions",
            },
            text = dialoguePayload(
                nil,
                "UI_PsychopatzConversation_Choice_AmbientVisit",
                context
            ),
            action = function()
                Composer.RequestAmbientVisit(context.npcID)
            end,
        }
    end

    choices[#choices + 1] = {
        id = "recruit",
        semantic = {
            route = "conversation_root_choice",
            actionID = "recruit",
            groupID = "conversation_actions",
        },
        text = dialoguePayload(
            nil, "UI_PsychopatzConversation_Choice_Recruit", context
        ),
        onHighlightChanged = function(_, highlighted)
            setPreviewRequirement(context, highlighted, "recruit")
        end,
        action = function()
            setPreviewRequirement(context, true, "recruit")
            Composer.RequestRecruit(context.npcID)
        end,
    }
end

local function appendRecruitedChoices(choices, context)
    local function departurePreview(highlighted)
        setPreviewRequirement(context, highlighted, "departure")
    end
    if context.pendingDepartureWarning == true then
        choices[#choices + 1] = {
            id = "disband_confirm",
            variant = "danger",
            semantic = {
                route = "conversation_root_choice",
                actionID = "disband_confirm",
                groupID = "conversation_actions",
            },
            text = dialoguePayload(
                nil, "UI_PsychopatzConversation_Choice_DisbandConfirm", context
            ),
            onHighlightChanged = function(_, highlighted)
                departurePreview(highlighted)
            end,
            action = function()
                departurePreview(true)
                Composer.RequestDeparture(context.npcID, true)
            end,
        }
        choices[#choices + 1] = {
            id = "disband_cancel",
            semantic = {
                route = "conversation_root_choice",
                actionID = "disband_cancel",
                groupID = "conversation_actions",
            },
            text = dialoguePayload(
                nil, "UI_PsychopatzConversation_Choice_DisbandCancel", context
            ),
            next = "menu",
            action = function()
                context.pendingDepartureWarning = nil
                local view = Internal.ActiveView(context.npcID)
                if view and view.spec and view.spec.context then
                    view.spec.context.pendingDepartureWarning = nil
                end
            end,
        }
        return
    end

    choices[#choices + 1] = {
        id = "disband",
        semantic = {
            route = "conversation_root_choice",
            actionID = "disband",
            groupID = "conversation_actions",
        },
        text = dialoguePayload(
            nil, "UI_PsychopatzConversation_Choice_Disband", context
        ),
        onHighlightChanged = function(_, highlighted)
            departurePreview(highlighted)
        end,
        action = function()
            departurePreview(true)
            Composer.RequestDeparture(context.npcID, false)
        end,
    }
end

function Companion.Append(choices, context)
    local record = context.npcRecord or {}
    local verifier = PNC.Identity and PNC.Identity.Verifier or nil
    local ownership = verifier
        and verifier.BuildOwnershipSummary
        and verifier.BuildOwnershipSummary(context.entry)
        or nil
    local recruited = ownership
        and (ownership.recruited or ownership.colonyOwned)
        or record.recruited == true
    if recruited then
        appendRecruitedChoices(choices, context)
    else
        appendUnrecruitedChoices(choices, context)
    end
end

Internal.MenuRootCompanionChoices = Companion

return Companion
