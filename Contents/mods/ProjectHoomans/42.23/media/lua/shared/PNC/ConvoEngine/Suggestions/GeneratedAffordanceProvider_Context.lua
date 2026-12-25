-- Discourse frame extraction and candidate construction for GeneratedAffordanceProvider.
-- Kahlua2-safe Lua 5.1.

local EvidenceProviders = require "PNC/ConvoEngine/Interaction/Providers"
local EvidenceResolver = require "PNC/ConvoEngine/PNC_SemanticPragmaticResolver"
local Stimulus = require "PNC/ConvoEngine/Interaction/Stimulus"
local ContinuationPolicy = require "PNC/ConvoEngine/Suggestions/AffordanceContinuationPolicy"
local Responder = require "PNC/ConvoEngine/Suggestions/AffordanceResponder"
local Strategy = require "PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider_Strategy"

local Context = {}

local HOSTILE_ACTS = {
    INSULT = true,
    HOSTILE_REMARK = true,
    THREATEN = true,
    BOUNDARY_WARNING = true,
    RETALIATE_VERBALLY = true,
    CHALLENGE = true,
}

local function upper(value)
    return string.upper(tostring(value or ""))
end
Context.upper = upper

local function copy(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 5 then return nil end
    local output = {}
    local count = 0
    for key, item in pairs(value) do
        if count >= 24 then break end
        if type(key) == "string" or type(key) == "number" then
            output[key] = copy(item, depth + 1)
            count = count + 1
        end
    end
    return output
end
Context.copy = copy

local function discourse(context)
    if type(context.discourseFrame) == "table" then
        return context.discourseFrame
    end
    local ir = type(context.dialogueIR) == "table"
        and context.dialogueIR or {}
    local extensions = type(ir.extensions) == "table" and ir.extensions or {}
    return type(extensions.discourseFrame) == "table"
        and extensions.discourseFrame or {}
end

local function topicID(value)
    if type(value) == "table" then
        value = value.id or value.topic or value.subject
    end
    value = tostring(value or "")
    if value == "" then return nil end
    return value
end

local function responsePlan(context)
    context = type(context) == "table" and context or {}
    if type(context.sceneResponsePlan) == "table" then
        return context.sceneResponsePlan, {
            source = "interaction_scene",
            sourcePoolID = context.sceneResponsePlan.sourcePoolID,
            selectionID = context.sceneResponsePlan.selectionID,
        }
    end
    local decision = type(context.dialogueDecision) == "table"
        and context.dialogueDecision or {}
    local response = type(decision.response) == "table"
        and decision.response or {}
    local plan = type(response.plan) == "table" and response.plan or {}
    return plan, response
end

local function pendingFollowUp(context)
    context = type(context) == "table" and context or {}
    local dialogue = type(context.semanticDialogueContext) == "table"
        and context.semanticDialogueContext or {}
    local pending = type(dialogue.pendingFollowUp) == "table"
        and dialogue.pendingFollowUp
        or type(context.pendingFollowUp) == "table"
            and context.pendingFollowUp or nil
    if type(pending) ~= "table"
        or tostring(pending.status or "open") == "closed"
    then
        return nil
    end
    return pending
end
Context.pendingFollowUp = pendingFollowUp

local function npcResponseAct(context)
    local pending = pendingFollowUp(context)
    if pending and upper(pending.kind) == "QUESTION" then
        return "QUESTION"
    end
    local plan = responsePlan(context)
    local turns = type(plan.turns) == "table" and plan.turns or {}
    local last = turns[#turns]
    if type(last) == "table"
        and tostring(last.continuation or "") == "await_player"
    then
        return "QUESTION"
    end
    local act = upper(plan.dialogueAct)
    if act == "QUESTION_RECEIVED" then return "INFORM" end
    return act ~= "" and act or nil
end
Context.npcResponseAct = npcResponseAct

local function currentFrame(context)
    local frame = copy(discourse(context)) or {}
    local plan, response = responsePlan(context)
    local pending = pendingFollowUp(context)
    local topic = pending and topicID(pending.topic)
        or topicID(plan.topic)
        or topicID(frame.topic)
        or topicID(frame.subject)
    frame.topic = topic
    local act = npcResponseAct(context)
    if pending then
        frame.replyTo = {
            kind = "pending_interaction",
            id = pending.id,
            interactionKind = pending.kind,
            topic = topicID(pending.topic),
            owner = pending.owner,
            flowID = pending.flowID,
            nodeID = pending.nodeID,
        }
    elseif act then
        frame.replyTo = {
            kind = "npc_response_plan",
            dialogueAct = act,
            sourcePoolID = response.sourcePoolID or plan.sourcePoolID,
            selectionID = response.selectionID,
            continuation = type(plan.turns) == "table"
                and type(plan.turns[#plan.turns]) == "table"
                and plan.turns[#plan.turns].continuation or nil,
        }
    end
    return frame
end
Context.currentFrame = currentFrame

local function interactionPlan(context)
    if type(context.interactionPlan) == "table" then
        return context.interactionPlan
    end
    local decision = type(context.dialogueDecision) == "table"
        and context.dialogueDecision or {}
    return type(decision.interactionPlan) == "table"
        and decision.interactionPlan or {}
end
Context.interactionPlan = interactionPlan

function Context.hostilityContext(context)
    local ir = type(context.dialogueIR) == "table"
        and context.dialogueIR or {}
    local plan = interactionPlan(context)
    local features = type(ir.extensions) == "table"
        and type(ir.extensions.socialFeatures) == "table"
        and ir.extensions.socialFeatures or {}
    local sourceAct = upper(
        plan.sourceSpeechAct or plan.sourceIntent
        or ir.speechAct or ir.intent
    )
    return HOSTILE_ACTS[upper(ir.speechAct or ir.intent)] == true
        or HOSTILE_ACTS[sourceAct] == true
        or (tonumber(features.hostility) or 0) >= 0.55
end

function Context.candidate(Provider, strategy, stance, context, reason)
    local allowed = ContinuationPolicy.Allowed(strategy, context)
    if allowed ~= true then return nil end
    local frame = currentFrame(context)
    local ir = type(context.dialogueIR) == "table"
        and context.dialogueIR or {}
    local intent, speechAct, subject, modifiers, details =
        Strategy.semanticFor(strategy, frame, context)
    if not intent then return nil end
    local stimulus = Stimulus.FromIR({
        intent = intent, speechAct = speechAct, subject = subject,
    }, context)
    local query = EvidenceProviders.EvidenceQueryForStimulus(stimulus)
    local evidence = context.semanticEvidenceQuery
    if query then
        local signature = table.concat(query.relations, ":")
        local cache = context.semanticEvidenceCache or {}
        evidence = cache[signature] or EvidenceProviders.QueryEvidence(context, query)
        cache[signature] = evidence
    end
    local admission = EvidenceResolver.ResolveEvidence(stimulus,
        evidence or EvidenceProviders.QueryEvidence(context, {}))
    if admission.status == "unresolved" or admission.status == "ambiguous" then return nil end
    details = type(details) == "table" and details or {}
    local plan, realized = Strategy.strategyPlan(
        strategy, stance, context, frame, ir, Provider.id, copy
    )
    if not plan or not realized then return nil end

    local id = "generated." .. string.lower(strategy)
    local evidenceMeta = {
        reason = reason,
        topic = frame.topic,
        replyTo = frame.replyTo and frame.replyTo.kind or nil,
        contextualAdmission = admission,
    }
    return {
        id = id,
        topic = frame.topic or "conversation",
        groupID = "conversation_branch",
        providerID = Provider.id,
        providerOrder = Provider.order,
        origin = "GENERATED",
        stance = stance,
        strategy = strategy,
        contextReason = reason,
        semanticOwner = "projecthoomans.contextual_discourse",
        eligibility = {
            status = "allowed",
            allowed = true,
            reason = reason,
        },
        source = {
            kind = Provider.sourceKind,
            providerID = Provider.id,
            reason = reason,
        },
        frame = {
            kind = "semantic_click_frame",
            topic = frame.topic,
            intent = intent,
            speechAct = speechAct,
            subject = subject,
            target = details.selfDirected
                and nil
                or Responder.RecipientTarget(context),
            slots = copy(details.slots) or {},
            modifiers = modifiers,
            socialContext = copy(details.socialContext) or {
                directed = subject == "RECIPIENT",
                target = subject == "RECIPIENT"
                    and "RECIPIENT" or nil,
            },
            extensions = {
                route = "semantic_provider",
                providerID = Provider.id,
                dynamicAffordance = {
                    origin = "GENERATED",
                    stance = stance,
                    strategy = strategy,
                    evidence = evidenceMeta,
                },
                discourseFrame = copy(frame),
                utterancePlan = copy(plan),
            },
            textFallback = realized.text,
        },
        display = {
            labelFallback = realized.text,
            utteranceFallback = realized.text,
            label = realized.text,
            utterance = realized.text,
            realization = realized,
        },
        utterancePlan = plan,
        visibility = Responder.Visibility(context),
    }
end

function Context.add(Provider, output, seen, value)
    if not value or #output >= Provider.MAX_CANDIDATES then return end
    local key = tostring(value.strategy or value.id or "")
    if key == "" or seen[key] then return end
    seen[key] = true
    output[#output + 1] = value
end

return Context
