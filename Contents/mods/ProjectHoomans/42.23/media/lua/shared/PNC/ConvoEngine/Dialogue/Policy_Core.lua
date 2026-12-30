local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
local IR = Semantic.IR
local CandidateEligibility = require
    "PNC/ConvoEngine/Dialogue/CandidateEligibility"
local DiscourseResolver = require
    "PNC/ConvoEngine/PNC_SemanticDiscourseResolver"
-- Semantic dialogue policy core helpers and state commit boundary.
local SemanticOffer = PNC.Gifts
    and PNC.Gifts.Foundation
    and PNC.Gifts.Foundation.SemanticOffer or nil
if type(SemanticOffer) ~= "table" then
    local loaded = require "PNC/Gifts/PNC_GiftSemanticOffer"
    SemanticOffer = type(loaded) == "table" and loaded or nil
end
local Policy = PNC.ConvoEngine.DialoguePolicy or {}
PNC.ConvoEngine.DialoguePolicy = Policy
local LocalResponse = require "PNC/ConvoEngine/Dialogue/LocalResponse"
local InteractionDirector = require "PNC/ConvoEngine/Interaction/Director"

Policy.VERSION = 1
Policy.DEFAULT_HIGH_THRESHOLD = 0.85
Policy.DEFAULT_MEDIUM_THRESHOLD = 0.60

local COMMAND_ACTIONS = {
    FOLLOW = true,
    STOP = true,
    STAY = true,
    GO = true,
    GUARD = true,
    SIT = true,
    STAND = true,
    HOLD_FIRE = true,
    ATTACK = true,
    HEAL = true,
    SLEEP = true,
    SCAVENGE = true,
    HAUL_CORPSES = true,
    OPEN_INVENTORY = true,
    DEPOSIT_STORAGE = true,
    DEPOSIT_STORAGE_RETURN = true,
    BOARD_VEHICLE = true,
    EXIT_VEHICLE = true,
    RETREAT = true,
    FLANK = true,
    COVER_ME = true,
    STEALTH = true,
    CARRY_ALLY = true,
    HAGGLE = true,
    CANCEL_RENDEZVOUS = true,
    DELAY_RENDEZVOUS = true,
    HELP = true,
    FETCH = true,
    GIVE = true,
    TAKE = true,
    WAIT_AT = true,
    MOVE_TO = true,
    RETURN_HOME = true,
    INTERACT = true,
    CAMP = true,
    EAT = true,
    DRINK = true,
    REFILL = true,
    CONSUME = true,
    QUEST_ACCEPT = true,
    QUEST_STATUS = true,
    QUEST_TURN_IN = true,
    RECRUIT = true,
    RELATIONSHIP_PROPOSAL = true,
    SOCIAL_HUG = true,
    SOCIAL_KISS = true,
    SOCIAL_KISS_FOREHEAD = true,
    COMBAT_ENGAGE = true,
    COMBAT_AVOID = true,
    COMBAT_HOLD = true,
}

function Policy.GetCommandActions()
    local actions = {}
    for action in pairs(COMMAND_ACTIONS) do
        actions[#actions + 1] = action
    end
    PC_Util.sort(actions, PC_Util.compareMixedAsc)
    return actions
end

-- Fuzzy recognition is useful for low-risk conversational movement commands,
-- but a typo must not silently turn into an inventory or task side effect.
local FUZZY_SAFE_ACTIONS = {
    FOLLOW = true,
    STOP = true,
    STAY = true,
}

-- A literal item name is intentionally allowed to remain unresolved here.
-- The authoritative item selector must still classify it and find an actual
-- inventory entry before any gameplay effect can occur.
local ITEM_REQUEST_ACTIONS = {
    FETCH = true,
    GIVE = true,
    EAT = true,
    DRINK = true,
    REFILL = true,
    CONSUME = true,
}

local RESPONSE_TEMPLATES = {
    COMMAND_ACCEPTED = {
        templateID = "semantic.command.accepted",
        fallback = "Got it.",
    },
    REQUEST_ACKNOWLEDGED = {
        templateID = "semantic.request.acknowledged",
        fallback = "I'll see what I can do.",
    },
    QUESTION_RECEIVED = {
        templateID = "semantic.question.received",
        fallback = "Hard to say right now.",
    },
    INVENTORY_QUERY_RECEIVED = {
        templateID = "semantic.inventory.query.pending",
        fallback = "Let me check what I have.",
    },
    SOCIAL_ACKNOWLEDGED = {
        templateID = "social.acknowledged",
        fallback = "Understood.",
    },
    GREET_ACKNOWLEDGED = {
        templateID = "semantic.greet.acknowledged",
        fallback = "Hey there.",
    },
    FAREWELL_ACKNOWLEDGED = {
        templateID = "social.farewell.depart.default",
        fallback = "Take care.",
    },
    OFFER_RECEIVED = {
        templateID = "semantic.offer.received",
        fallback = "I'd really like one. Could I have it?",
    },
    GIFT_SELECTION_REQUIRED = {
        templateID = "gift.selection_required",
        fallback = "Oh? What did you bring me?",
    },
    GIFT_OFFER_DISPATCHED = {
        templateID = "gift.pending",
        fallback = "",
    },
    GIFT_CONSENT_DECLINED = {
        templateID = "semantic.gift.consent.declined",
        fallback = "No problem. I'll leave it with you.",
    },
    GIFT_CONSENT_AMBIGUOUS = {
        templateID = "semantic.gift.consent.ambiguous",
        fallback = "More than one of us wants it. Please offer it to one person directly.",
    },
    CONVERSATION_RECRUITMENT_REQUESTED = {
        templateID = "semantic.conversation.recruitment.requested",
        fallback = "",
    },
    GOSSIP_RECEIVED = {
        templateID = "gossip.unknown",
        fallback = "I haven't heard anything about that yet.",
    },
    HOSTILE_REMARK_RECEIVED = {
        templateID = "semantic.social.hostile_remark",
        fallback = "Don't talk to me like that.",
    },
    SELF_REFLECTION_RECEIVED = {
        templateID = "semantic.social.self_reflection",
        fallback = "Don't talk about yourself like that.",
    },
    IDENTITY_CLAIM_RECEIVED = {
        templateID = "semantic.identity.exchange",
        fallback = "Nice to meet you.",
    },
    IDENTITY_NAME_EVASION = {
        templateID = "semantic.identity.evasion",
        fallback = "I asked you your name. Don't just change the subject.",
    },
    THREAT_RECEIVED = {
        templateID = "semantic.social.threat",
        fallback = "Back off.",
    },
    ASK_CLARIFICATION = {
        templateID = "semantic.ask_clarification",
        fallback = "I'm not sure what you mean.",
    },
    CLARIFY_LAST_TURN = {
        templateID = "semantic.clarify_last",
        fallback = "Just saying it straight - nothing complicated.",
    },
    ACTION_UNAVAILABLE = {
        templateID = "semantic.action.unavailable",
        fallback = "I can't do that yet.",
    },
    CAMP_REQUESTED = {
        templateID = "semantic.camp.requested",
        fallback = "I'll find us a safe place to camp.",
    },
    UNKNOWN = {
        templateID = "semantic.unknown",
        fallback = "I don't understand.",
    },
}
Policy.ResponseTemplates = Policy.ResponseTemplates or {}
local function registerTextFallback(definition)
    local text = PsychopatzCore
        and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Text
    if text and type(text.RegisterFallback) == "function"
        and type(definition) == "table"
    then
        text.RegisterFallback(definition.templateID, definition.fallback)
    end
end

for branch, definition in pairs(RESPONSE_TEMPLATES) do
    local stored = Policy.ResponseTemplates[branch]
    if not stored then
        stored = definition
    elseif stored.templateID == definition.templateID
        and (stored.fallback == nil
            or stored.fallback == ""
            or stored.fallback == stored.templateID)
    then
        -- Repair response tables left in memory by an older hot-reloaded
        -- build that accidentally used the template ID as its fallback.
        stored.fallback = definition.fallback
    end
    Policy.ResponseTemplates[branch] = stored
    registerTextFallback(stored)
end

function Policy.RegisterTextFallbacks()
    local count = 0
    for _, definition in pairs(Policy.ResponseTemplates) do
        registerTextFallback(definition)
        count = count + 1
    end
    return count
end

Policy.Internal = Policy.Internal or {}
local Internal = Policy.Internal
Internal.IR = IR
Internal.SemanticOffer = SemanticOffer
Internal.LocalResponse = LocalResponse
Internal.InteractionDirector = InteractionDirector
Internal.CommandActions = COMMAND_ACTIONS
Internal.FuzzySafeActions = FUZZY_SAFE_ACTIONS
Internal.ItemRequestActions = ITEM_REQUEST_ACTIONS
Internal.RegisterTextFallback = registerTextFallback
Internal.CandidateEligibility = CandidateEligibility
Internal.DiscourseResolver = DiscourseResolver

function Policy.SelectCandidate(bundle, state, context, options, contextResolver)
    return DiscourseResolver.Select(
        bundle, state, context, options, contextResolver
    )
end

function Policy.CommitFlow(decisionResult, ir, state, context, options)
    local committedFlow
    local flowReason = "flow_engine_retired"
    local preview = decisionResult and decisionResult.flow or nil
    if type(preview) == "table" and type(state) == "table" then
        state.activeStoryID = preview.flowId or preview.storyID
        state.activeStoryNodeID = preview.nodeId or preview.nodeID or "start"
        committedFlow = preview
        flowReason = "committed"
    end
    local directorPreview = decisionResult and decisionResult.director or nil
    if directorPreview
        and InteractionDirector
        and type(InteractionDirector.Commit) == "function"
    then
        local committedDirector, directorReason = InteractionDirector.Commit(
            directorPreview, context
        )
        if type(committedDirector) == "table" then
            decisionResult.director = committedDirector
        elseif type(decisionResult.diagnostics) == "table" then
            decisionResult.diagnostics.directorCommitReason = directorReason
        end
    end
    return committedFlow, flowReason
end

return Policy
