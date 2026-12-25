-- Strategy semantic mapping and utterance realization for GeneratedAffordanceProvider.
-- Kahlua2-safe Lua 5.1.

local UtterancePlan = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.UtterancePlan)
    or require "PNC/ConvoEngine/UtterancePlan"
local Relations = require "PNC/ConvoEngine/Interaction/Relations"
local Responder = require "PNC/ConvoEngine/Suggestions/AffordanceResponder"

local Strategy = {}

local REALIZATION_BASE_STRATEGY = {
    CORROBORATE = "AGREE",
    CONFIRM_FACT = "AGREE",
    CONTRADICT = "DISAGREE",
    EXPRESS_UNCERTAINTY = "ASK_FOLLOWUP",
    REVEAL_SOURCE = "ACKNOWLEDGE",
    PROTECT_SOURCE = "REFUSE",
    ADD_FACT = "ACKNOWLEDGE",
    QUESTION_SOURCE = "ASK_WHY",
    MEDIATE = "DEESCALATE",
    DEFEND = "DISAGREE",
    ACCEPT_TREATMENT = "ACCEPT",
    REFUSE_TREATMENT = "REFUSE",
    VOLUNTEER = "AGREE",
    NEGOTIATE = "ASK_FOLLOWUP",
    REFUSE_UNSAFE_WORK = "REFUSE",
    POSTPONE = "DISMISS",
    REROUTE = "ASK_FOLLOWUP",
    REQUEST_ESCORT = "ASK_WHY",
    WITHDRAW = "END_CONVERSATION",
    REFUSE_INTERVENTION = "REFUSE",
}

local EPISTEMIC_DEFAULT_TEXT = {
    CORROBORATE = "That matches what I observed first-hand.",
    CONFIRM_FACT = "I can confirm that directly.",
    CONTRADICT = "That doesn't line up with what I actually saw there.",
    EXPRESS_UNCERTAINTY = "Hard to swear to the exact spot without stepping outside to check.",
    REVEAL_SOURCE = "Heard it straight from our scout before dusk.",
    PROTECT_SOURCE = "Never mind who passed word along - take the warning and stay clear.",
    ADD_FACT = "One more thing worth noting about that area.",
    QUESTION_SOURCE = "Did you see that yourself or hear it over the air?",
    MEDIATE = "Both sides have a point - let's reset the watch evenly and cool down.",
    DEFEND = "I wasn't shirking; let's look at what actually happened.",
    ACCEPT_TREATMENT = "Alright, wrap it up while it's clean.",
    REFUSE_TREATMENT = "Save the clean gauze - just a scrape.",
    VOLUNTEER = "I've got tools on me; I'll handle it.",
    NEGOTIATE = "I can cover that chore if we split the next watch.",
    REFUSE_UNSAFE_WORK = "Not pounding boards outside while threats are still loose.",
    POSTPONE = "Better hold until daylight clears the corner.",
    REROUTE = "Better detour through the back alleys around that hazard.",
    REQUEST_ESCORT = "Only running that route with another rifle backing me up.",
    WITHDRAW = "Stepping back before this gets louder.",
    REFUSE_INTERVENTION = "Keep out of this between us.",
}

function Strategy.semanticFor(strategy, frame, context)
    local topic = frame.topic or frame.subject or "conversation"
    local details = {}
    if strategy == "APOLOGIZE" then
        return "APOLOGIZE", "APOLOGIZE", "RECIPIENT", {
            directed = true,
            repair = true,
        }, details
    elseif strategy == "CORROBORATE" or strategy == "CONFIRM_FACT" then
        return "AGREE", "AGREE", frame.subject or topic, { epistemic = true, corroborate = true }, details
    elseif strategy == "CONTRADICT" then
        return "DISAGREE", "DISAGREE", frame.subject or topic, { epistemic = true, contradict = true }, details
    elseif strategy == "EXPRESS_UNCERTAINTY" then
        return "INFORM", "INFORM", frame.subject or "RUMOR", { epistemic = true, uncertain = true }, details
    elseif strategy == "REVEAL_SOURCE" or strategy == "ADD_FACT" then
        return "INFORM", "INFORM", frame.subject or "NEWS", { epistemic = true }, details
    elseif strategy == "PROTECT_SOURCE" or strategy == "REFUSE_INTERVENTION" or strategy == "REFUSE_TREATMENT" or strategy == "REFUSE_UNSAFE_WORK" then
        return "REFUSE", "REFUSE", frame.subject or topic, { epistemic = strategy == "PROTECT_SOURCE" }, details
    elseif strategy == "QUESTION_SOURCE" or strategy == "REQUEST_ESCORT" then
        return "QUESTION", "QUESTION", frame.subject or topic, { followUp = true }, details
    elseif strategy == "MEDIATE" then
        return "APOLOGIZE", "APOLOGIZE", "RECIPIENT", { directed = true, repair = true, deescalate = true, mediate = true }, details
    elseif strategy == "DEFEND" or strategy == "POSTPONE" then
        return "DISAGREE", "DISAGREE", frame.subject or topic, { boundary = true }, details
    elseif strategy == "WITHDRAW" then
        return "REFUSE", "REFUSE", "RECIPIENT", { withdraw = true }, details
    elseif strategy == "ACCEPT_TREATMENT" then
        return "ACCEPT", "ACCEPT", frame.subject or "WELLBEING", {}, details
    elseif strategy == "VOLUNTEER" or strategy == "NEGOTIATE" or strategy == "REROUTE" then
        return "OFFER", "OFFER", frame.subject or topic, { coordinate = true }, details
    elseif strategy == "CLAIM_JOKE" then
        return "APOLOGIZE", "APOLOGIZE", "RECIPIENT", {
            directed = true,
            repair = true,
            joking = true,
            soften = true,
        }, details
    elseif strategy == "DOUBLE_DOWN" then
        return "HOSTILE_REMARK", "HOSTILE_REMARK", "RECIPIENT", {
            directed = true,
            challenge = true,
            escalation = true,
            doubledDown = true,
        }, details
    elseif strategy == "DEESCALATE" then
        return "APOLOGIZE", "APOLOGIZE", "RECIPIENT", {
            directed = true,
            repair = true,
            deescalate = true,
        }, details
    elseif strategy == "CHALLENGE" or strategy == "CALL_BLUFF" then
        return "HOSTILE_REMARK", "HOSTILE_REMARK", "RECIPIENT", {
            directed = true,
            challenge = true,
        }, details
    elseif strategy == "DISMISS" then
        return "DISAGREE", "DISAGREE", topic, {
            dismissive = true,
        }, details
    elseif strategy == "ASK_WHY" then
        return "QUESTION", "QUESTION", "CONTEXT_REASON", {
            followUp = true,
        }, details
    elseif strategy == "ASK_FOLLOWUP" or strategy == "COMFORT" then
        return "QUESTION", "QUESTION", frame.subject or topic, {
            followUp = true,
        }, details
    elseif strategy == "AGREE" then
        return "AGREE", "AGREE", frame.subject or topic, {}, details
    elseif strategy == "DISAGREE" then
        return "DISAGREE", "DISAGREE", frame.subject or topic, {}, details
    elseif strategy == "ACKNOWLEDGE" then
        return "ACKNOWLEDGE", "ACKNOWLEDGE", frame.subject or topic, {}, details
    elseif strategy == "WELLBEING_POSITIVE"
        or strategy == "WELLBEING_NEUTRAL"
        or strategy == "WELLBEING_NEGATIVE"
    then
        local state = strategy == "WELLBEING_POSITIVE" and "good"
            or strategy == "WELLBEING_NEGATIVE" and "struggling"
            or "okay"
        details.slots = {
            state = { type = "WELLBEING", value = state },
        }
        details.socialContext = {
            directed = false,
            selfDirected = true,
            target = "SELF",
        }
        details.selfDirected = true
        return "INFORM", "INFORM", "WELLBEING", {
            selfState = true,
        }, details
    elseif strategy == "DISCLOSE_NAME" then
        local responderName = Responder.Name(context)
        if responderName == "" then return nil end
        details.slots = {
            identityClaim = { name = responderName },
        }
        details.socialContext = {
            directed = false,
            selfDirected = true,
            target = "SELF",
            identityClaim = true,
        }
        details.selfDirected = true
        details.utteranceSlots = { name = responderName }
        details.safeSlots = { name = true }
        return "INFORM", "INFORM", "IDENTITY", {
            identityClaim = true,
        }, details
    elseif strategy == "REFUSE_IDENTITY" then
        details.socialContext = {
            directed = true,
            target = "RECIPIENT",
        }
        return "REFUSE", "REFUSE", "IDENTITY", {
            privacy = true,
        }, details
    end
    if Relations.GetAct(strategy) then
        return strategy, strategy, frame.subject or topic, {}, details
    end
    return nil
end

function Strategy.strategyPlan(strategy, stance, context, frame, ir, providerID, copyFn)
    local primary
    if strategy == "APOLOGIZE" then
        primary = "APOLOGY_SORRY"
    end
    local _, speechAct, _, _, details =
        Strategy.semanticFor(strategy, frame, context)
    details = type(details) == "table" and details or {}
    local templateStrategy = REALIZATION_BASE_STRATEGY[strategy] or strategy
    local plan = UtterancePlan.New({
        speaker = Responder.Speaker(context),
        target = details.selfDirected and "self" or "recipient",
        dialogueAct = speechAct,
        strategy = templateStrategy,
        stance = stance,
        topic = frame.topic,
        subject = frame.subject,
        selectionSalt = tostring(
            type(context.semanticDialogueContext) == "table"
                and context.semanticDialogueContext.sequence
                or type(context.semanticContextState) == "table"
                    and context.semanticContextState.sequence
                or 0
        ),
        intensity = type(ir.extensions) == "table"
            and type(ir.extensions.socialFeatures) == "table"
            and ir.extensions.socialFeatures.intensity or 0,
        lexemes = primary and { primary = primary } or {},
        slots = details.utteranceSlots,
        safeSlots = details.safeSlots,
        provenance = {
            providerID = providerID,
            discourseReplyTo = copyFn(frame.replyTo),
            semanticStrategy = strategy,
        },
    })
    local realized = UtterancePlan.Realize(plan)
    if not realized then return nil end
    plan.strategy = strategy
    local projActor = type(context) == "table" and type(context.interactionProjection) == "table"
        and type(context.interactionProjection.actor) == "table"
        and context.interactionProjection.actor or nil
    local voiceReg = projActor and projActor.voiceRegister or nil
    local actorRole = projActor and projActor.role or nil
    local catalog = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
    if (voiceReg or actorRole) and catalog and type(catalog.Select) == "function" then
        local okCat, entry = pcall(catalog.Select, "semantic.affordance.strategy", {
            topic = strategy,
            actorVoiceRegister = voiceReg or "guarded",
            actorRole = actorRole or "neutral",
        }, plan.selectionSalt)
        local line = okCat and type(entry) == "table" and (entry.fallback or entry.text) or nil
        if type(line) == "string" and line ~= "" then
            realized.text = line
            realized.strategy = strategy
            return plan, realized
        end
    end
    if EPISTEMIC_DEFAULT_TEXT[strategy] then
        local epistemic = type(context) == "table" and type(context.epistemic) == "table"
            and context.epistemic or nil
        if epistemic and type(epistemic.renderedByStrategy) == "table"
            and type(epistemic.renderedByStrategy[strategy]) == "string"
            and epistemic.renderedByStrategy[strategy] ~= ""
        then
            realized.text = epistemic.renderedByStrategy[strategy]
        else
            realized.text = EPISTEMIC_DEFAULT_TEXT[strategy]
        end
        realized.strategy = strategy
    end
    return plan, realized
end

return Strategy
