-- Generated semantic affordance provider.
--
-- This provider derives bounded conversational strategies from the already
-- selected DiscourseFrame / InteractionPlan. The historical provider ID stays
-- stable for player UI compatibility, while an explicit affordanceResponder
-- lets NPC/scene actors consume the same semantic frontier. It never parses
-- text and never executes gameplay authority.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Provider = PNC.ConvoEngine.DialogueGeneratedAffordanceProvider or {}
PNC.ConvoEngine.DialogueGeneratedAffordanceProvider = Provider

Provider.id = "projecthoomans.generated_affordances"
Provider.sourceKind = "generated_affordance"
Provider.order = 45
Provider.MAX_CANDIDATES = 8

local EvidenceProviders = require "PNC/ConvoEngine/Interaction/Providers"
local Relations = require "PNC/ConvoEngine/Interaction/Relations"
local Responder = require "PNC/ConvoEngine/Suggestions/AffordanceResponder"
local Context = require "PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider_Context"

local upper = Context.upper
local copy = Context.copy
local pendingFollowUp = Context.pendingFollowUp
local npcResponseAct = Context.npcResponseAct
local currentFrame = Context.currentFrame
local hostilityContext = Context.hostilityContext

local function candidate(strategy, stance, context, reason)
    return Context.candidate(Provider, strategy, stance, context, reason)
end

local function add(output, seen, value)
    return Context.add(Provider, output, seen, value)
end

function Provider.collect(context)
    context = type(context) == "table" and context or {}
    local projected = {}
    for key, value in pairs(context) do projected[key] = value end
    projected.semanticEvidenceQuery = EvidenceProviders.QueryEvidence(context, {})
    projected.semanticEvidenceCache = {}
    context = projected
    local ir = type(context.dialogueIR) == "table"
        and context.dialogueIR or {}
    local result = type(context.dialogueResult) == "table"
        and context.dialogueResult or nil
    local scenePlan = type(context.sceneResponsePlan) == "table"
        and context.sceneResponsePlan or nil
    local decision = type(context.dialogueDecision) == "table"
        and context.dialogueDecision
        or (result and type(result.decision) == "table" and result.decision)
        or {}
    local branch = upper(decision.branch)
    -- Never offer debate/agreement affordances after a failed parse or clarification.
    if (branch == "ASK_CLARIFICATION" or branch == "AMBIGUOUS_INPUT")
        and scenePlan == nil
    then
        return {}
    end
    if result and result.accepted == false
        and ir.intent == nil and ir.speechAct == nil
        and scenePlan == nil
    then
        return {}
    end
    if context.activeHubID ~= nil then
        return {}
    end
    local frame = currentFrame(context)
    if ir.intent == nil and ir.speechAct == nil
        and #context.semanticEvidenceQuery.rows == 0
        and scenePlan == nil
    then
        return {}
    end

    local output = {}
    local seen = {}
    -- A strong current-turn pragmatic family owns the direct-response
    -- frontier before generic relation acts. This prevents broad ACCEPT /
    -- AGREE / REFUSE rows from crowding out the actual repair/escalation
    -- choices that answer the NPC's current reaction.
    if hostilityContext(context) then
        local slots = type(ir.slots) == "table" and ir.slots or {}
        local rawKind = slots.insultKind
        local insultKind = type(rawKind) == "table" and rawKind.value or rawKind
        local isHateSpeech = upper(ir.speechAct) == "HATE_SPEECH"
            or upper(ir.intent) == "HATE_SPEECH"
            or tostring(insultKind or "") == "hate_speech"
        add(output, seen, candidate(
            "APOLOGIZE", "POSITIVE", context, "hostility_repair"
        ))
        if not isHateSpeech then
            add(output, seen, candidate(
                "CLAIM_JOKE", "POSITIVE", context, "hostility_reframe_joke"
            ))
        end
        add(output, seen, candidate(
            "DEESCALATE", "POSITIVE", context, "hostility_deescalate"
        ))
        add(output, seen, candidate(
            "DOUBLE_DOWN", "NEGATIVE", context, "hostility_double_down"
        ))
        add(output, seen, candidate(
            "CHALLENGE", "NEGATIVE", context, "hostility_challenge"
        ))
        add(output, seen, candidate(
            "DISMISS", "NEUTRAL", context, "hostility_dismiss"
        ))
        add(output, seen, candidate(
            "ASK_WHY", "NEUTRAL", context, "hostility_followup"
        ))
        local effective = Responder.EffectiveDisposition(context)
        if (tonumber(effective.bravery) or 50) >= 65
            and (tonumber(effective.confidence) or 50) >= 65
        then
            add(output, seen, candidate(
                "CALL_BLUFF", "NEGATIVE", context,
                Responder.DispositionReason(
                    context, "courage", { "Brave", "Desensitized" }
                )
            ))
        end
        if (tonumber(effective.compassion) or 50) >= 65 then
            add(output, seen, candidate(
                "COMFORT", "POSITIVE", context,
                Responder.DispositionReason(
                    context, "compassion",
                    { "Empathetic", "Kind", "KindHearted", "Pacifist" }
                )
            ))
        end
        return output
    end

    local pending = pendingFollowUp(context)
    if pending and upper(pending.kind) == "QUESTION" then
        local flowID = string.lower(tostring(pending.flowID or ""))
        local pendingTopic = string.lower(tostring(pending.topic or ""))
        if flowID == "wellbeing" or flowID == "greeting"
            or pendingTopic == "wellbeing"
        then
            add(output, seen, candidate(
                "WELLBEING_POSITIVE", "POSITIVE", context,
                "pending_question:" .. (flowID ~= "" and flowID or pendingTopic)
            ))
            add(output, seen, candidate(
                "WELLBEING_NEUTRAL", "NEUTRAL", context,
                "pending_question:" .. (flowID ~= "" and flowID or pendingTopic)
            ))
            add(output, seen, candidate(
                "WELLBEING_NEGATIVE", "NEGATIVE", context,
                "pending_question:" .. (flowID ~= "" and flowID or pendingTopic)
            ))
            return output
        elseif flowID == "identity" or pendingTopic == "identity" then
            add(output, seen, candidate(
                "DISCLOSE_NAME", "POSITIVE", context,
                "pending_question:identity"
            ))
            add(output, seen, candidate(
                "REFUSE_IDENTITY", "NEUTRAL", context,
                "pending_question:identity"
            ))
            return output
        end
    end

    if type(context.epistemic) == "table" or type(context.worldKnowledge) == "table" then
        local epistemic = type(context.epistemic) == "table" and context.epistemic or {}
        if epistemic.provenance == "witnessed" or epistemic.corroborated == true then
            add(output, seen, candidate("CORROBORATE", "POSITIVE", context, "epistemic_witnessed"))
            add(output, seen, candidate("ADD_FACT", "NEUTRAL", context, "epistemic_addition"))
        end
        if epistemic.contradicted == true then
            add(output, seen, candidate("CONTRADICT", "NEGATIVE", context, "epistemic_contradicted"))
        end
        if epistemic.provenance == "environmental" or epistemic.provenance == "told"
            or epistemic.status == "uncertain"
        then
            add(output, seen, candidate("EXPRESS_UNCERTAINTY", "NEUTRAL", context, "epistemic_uncertain"))
        end
        add(output, seen, candidate("REVEAL_SOURCE", "POSITIVE", context, "epistemic_source"))
        add(output, seen, candidate("PROTECT_SOURCE", "NEUTRAL", context, "epistemic_privacy"))
    end
    if upper(ir.subject or frame.subject) == "CONFLICT" or tostring(frame.topic or "") == "conflict" then
        add(output, seen, candidate("MEDIATE", "POSITIVE", context, "conflict_mediation"))
        add(output, seen, candidate("DEFEND", "NEUTRAL", context, "conflict_defense"))
        add(output, seen, candidate("WITHDRAW", "NEUTRAL", context, "conflict_withdraw"))
        add(output, seen, candidate("REFUSE_INTERVENTION", "NEGATIVE", context, "conflict_boundary"))
    end

    local FACTUAL_STATUS_SUBJECTS = {
        NPC_HEALTH_STATE = true,
        NPC_BITE_STATUS = true,
        NEEDS = true,
        QUANTITY = true,
        WELLBEING = true,
        ACTIVITY = true,
        WEATHER = true,
        TIME = true,
        DATE = true,
        CURRENT_LOCATION = true,
    }
    local TRADER_INFO_BRANCHES = {
        BUYING_POLICY_RECEIVED = true,
        STOCK_QUERY_RECEIVED = true,
        MARKET_RUMORS_RECEIVED = true,
        WEATHER_RECEIVED = true,
        MERCHANT_REFERRAL = true,
        OCCUPATION = true,
        DESTINATION_RECEIVED = true,
        ORIGIN_RECEIVED = true,
        ROAD_NEWS_RECEIVED = true,
        GUARD_REFERRAL = true,
        TRADE_RADIO_REDIRECT = true,
        SOCIAL_INQUIRY_ROSTER = true,
        SOCIAL_INQUIRY_ROLE = true,
        SOCIAL_INQUIRY_PERSONALITY = true,
        SOCIAL_INQUIRY_OPINION = true,
        SOCIAL_INQUIRY_WHEREABOUTS = true,
        SOCIAL_INQUIRY_PENDING = true,
        SOCIAL_INQUIRY_HINT = true,
        TRADER_ITEM_CLARIFY = true,
        RELATIONSHIP_STATUS_RECEIVED = true,
        CONVO_HOOK_ELABORATED = true,
    }
    local response = type(decision.response) == "table" and decision.response or {}
    local subjectKey = upper(ir.subject or frame.subject)
    local actionKey = upper(ir.action or frame.action)
    local templateID = tostring(response.templateID or "")
    local isIdentityDisclosure = (subjectKey == "IDENTITY"
        or string.lower(tostring(frame.topic or "")) == "identity")
        and (branch == "QUESTION_RECEIVED" or branch == "IDENTITY_CLAIM_RECEIVED"
            or upper(ir.speechAct or ir.intent) == "QUESTION")
    local isPersonalRefusal = (templateID == "semantic.question.backstory.refusal")
        or (subjectKey == "NPC_BACKSTORY"
            and templateID:find("refusal", 1, true) ~= nil)
    local isFactualStatusAnswer = (TRADER_INFO_BRANCHES[branch] == true)
        or (FACTUAL_STATUS_SUBJECTS[subjectKey] == true
            and (branch == "QUESTION_RECEIVED"
                or upper(ir.speechAct or ir.intent) == "QUESTION"))
    local isSocialAffection = (subjectKey == "SOCIAL_KISS" or subjectKey == "SOCIAL_HUG"
        or actionKey == "SOCIAL_KISS" or actionKey == "SOCIAL_HUG"
        or templateID == "semantic.social.choreography.rejected")
    local isActionOutcome = (branch == "ACTION_REJECTED"
        or branch == "ACTION_UNAVAILABLE"
        or branch == "COMMAND_ACCEPTED"
        or branch == "REQUEST_ACKNOWLEDGED")

    if isSocialAffection then
        if branch == "ACTION_REJECTED" or branch == "ACTION_UNAVAILABLE"
            or templateID == "semantic.social.choreography.rejected"
        then
            add(output, seen, candidate("APOLOGIZE", "POSITIVE", context, "affection_rejected_apology"))
            add(output, seen, candidate("ACKNOWLEDGE", "NEUTRAL", context, "affection_rejected_ack"))
        else
            add(output, seen, candidate("THANK", "POSITIVE", context, "affection_accepted_thank"))
            add(output, seen, candidate("ACKNOWLEDGE", "NEUTRAL", context, "affection_accepted_ack"))
        end
        return output
    end

    if isActionOutcome then
        if branch == "COMMAND_ACCEPTED" or branch == "REQUEST_ACKNOWLEDGED" then
            add(output, seen, candidate("THANK", "POSITIVE", context, "action_accepted_thank"))
        end
        add(output, seen, candidate("ACKNOWLEDGE", "NEUTRAL", context, "action_outcome_ack"))
        return output
    end

    if not isIdentityDisclosure and not isPersonalRefusal and not isFactualStatusAnswer then
        for _, act in ipairs(Relations.ContextualActs()) do
            add(output, seen, candidate(act, "NEUTRAL", context, "semantic_relation"))
        end
    end

    local act = npcResponseAct(context)
        or upper(ir.speechAct or ir.intent)
    if isIdentityDisclosure or isPersonalRefusal or isFactualStatusAnswer then
        add(output, seen, candidate(
            "ACKNOWLEDGE", "NEUTRAL", context,
            isPersonalRefusal and "backstory_refusal_ack"
                or (isFactualStatusAnswer and "factual_status_ack" or "identity_acknowledgement")
        ))
        if isFactualStatusAnswer
            and (subjectKey == "NPC_HEALTH_STATE" or subjectKey == "WELLBEING")
            and (context.injured == true
                or (type(context.dialogueSituation) == "table"
                    and type(context.dialogueSituation.npc) == "table"
                    and (context.dialogueSituation.npc.healthState == "injured"
                        or context.dialogueSituation.npc.healthState == "wounded"
                        or context.dialogueSituation.npc.healthState == "critical")))
        then
            add(output, seen, candidate(
                "COMFORT", "POSITIVE", context, "injured_status_reassurance"
            ))
        elseif isIdentityDisclosure or isFactualStatusAnswer then
            add(output, seen, candidate(
                "ASK_FOLLOWUP", "NEUTRAL", context,
                isFactualStatusAnswer and "factual_status_followup" or "identity_followup"
            ))
        end
    elseif act == "INFORM" or act == "ANSWER" or act == "DISCLOSE" then
        local reasonPrefix = act == "DISCLOSE"
            and "npc_disclosure" or "npc_answer"
        add(output, seen, candidate(
            "AGREE", "POSITIVE", context,
            reasonPrefix .. "_agreement"
        ))
        add(output, seen, candidate(
            "ACKNOWLEDGE", "NEUTRAL", context,
            reasonPrefix .. "_acknowledgement"
        ))
        add(output, seen, candidate(
            "ASK_FOLLOWUP", "NEUTRAL", context,
            reasonPrefix .. "_followup"
        ))
        add(output, seen, candidate(
            "DISAGREE", "NEGATIVE", context,
            reasonPrefix .. "_pushback"
        ))
    elseif act == "CHAT" or act == "GREET" or act == "REACT"
        or act == "ASK" or act == "SOCIALIZE" or act == "CHECK"
    then
        add(output, seen, candidate(
            "AGREE", "POSITIVE", context, "social_agreement"
        ))
        add(output, seen, candidate(
            "COMFORT", "POSITIVE", context, "social_reassurance"
        ))
        add(output, seen, candidate(
            "ASK_FOLLOWUP", "NEUTRAL", context, "social_followup"
        ))
        add(output, seen, candidate(
            "DISAGREE", "NEGATIVE", context, "social_pushback"
        ))
    elseif act == "AGREE" or act == "DISAGREE"
        or act == "ACKNOWLEDGE"
    then
        add(output, seen, candidate(
            "ASK_FOLLOWUP", "NEUTRAL", context, "topic_continuation"
        ))
        add(output, seen, candidate(
            "ACKNOWLEDGE", "NEUTRAL", context, "topic_acknowledgement"
        ))
        add(output, seen, candidate(
            "DISAGREE", "NEGATIVE", context, "topic_pushback"
        ))
    elseif act == "APOLOGIZE" then
        add(output, seen, candidate(
            "ACKNOWLEDGE", "POSITIVE", context, "repair_continuation"
        ))
        add(output, seen, candidate(
            "ASK_FOLLOWUP", "NEUTRAL", context, "repair_followup"
        ))
    end
    return output
end

-- Explicit actor entry point for autonomous Scene consumers. The ordinary
-- collect(context) path remains the registered player-compatible provider.
function Provider.collectForResponder(context, responder)
    if type(responder) ~= "table" then return {} end
    context = type(context) == "table" and context or {}
    local projected = {}
    for key, value in pairs(context) do projected[key] = value end
    projected.affordanceResponder = copy(responder)
    return Provider.collect(projected)
end

return Provider
