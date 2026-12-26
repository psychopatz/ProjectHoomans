-- Contextual scoring and discourse frame construction for PNC_SemanticDiscourseResolver.
-- Kahlua2-safe Lua 5.1.

local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"

local Scoring = {}

local EXPLICIT_ACTION_CONCEPTS = {
    CAMP = { CAMP = true },
    FOLLOW = { FOLLOW = true, STOP = true, STAY = true },
    FETCH = { FETCH = true, LOOT = true, SCAVENGE = true, GIVE = true },
    LOOT = { LOOT = true, FETCH = true, SCAVENGE = true },
    GIVE = { GIVE = true, TRADE = true, DROP = true },
    HEAL = { HEAL = true, TREAT = true, USE_ITEM = true },
    GUARD = { GUARD = true, PATROL = true, DEFEND = true },
    STORE = { STORE = true, PUT = true, DEPOSIT = true },
}

local FALLBACK_PASSES = {
    verb_frame = true,
    intent_classifier = true,
    followup = true,
}

local REPLY_ACTS = {
    ACCEPT = true,
    REFUSE = true,
    AGREE = true,
    DISAGREE = true,
    ACKNOWLEDGE = true,
    THANK = true,
    APOLOGIZE = true,
}

local QUESTION_REPLY_ACTS = {
    ACCEPT = true,
    REFUSE = true,
    AGREE = true,
    DISAGREE = true,
    ACKNOWLEDGE = true,
}

local PROPOSAL_REPLY_ACTS = {
    ACCEPT = true,
    REFUSE = true,
    AGREE = true,
    DISAGREE = true,
}

Scoring.HOSTILE_REAFFIRM_CONTEXT = {
    INSULT = true,
    HOSTILE_REMARK = true,
    THREATEN = true,
    BOUNDARY_WARNING = true,
    RETALIATE_VERBALLY = true,
    CHALLENGE = true,
}

local function copyValue(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 10 then return nil end
    local output = {}
    for key, item in pairs(value) do
        if type(key) ~= "function" and type(item) ~= "function" then
            output[key] = copyValue(item, depth + 1)
        end
    end
    return output
end
Scoring.copyValue = copyValue

local function appendEvidence(output, value, maxEvidence)
    value = tostring(value or "")
    if value == "" or #output >= (maxEvidence or 8) then return end
    for _, existing in ipairs(output) do
        if existing == value then return end
    end
    output[#output + 1] = value
end
Scoring.appendEvidence = appendEvidence

function Scoring.snapshotFor(context)
    context = type(context) == "table" and context or {}
    local live = context.semanticContextState
    if type(live) == "table" and type(live.ToContext) == "function" then
        local ok, value = pcall(live.ToContext, live)
        if ok and type(value) == "table" then return value end
    end
    local snapshot = context.semanticDialogueContext
    return type(snapshot) == "table" and snapshot or {}
end

local function pendingFor(snapshot)
    local pending = type(snapshot.pendingFollowUp) == "table"
        and snapshot.pendingFollowUp or nil
    if pending and tostring(pending.status or "open") ~= "closed" then
        return pending
    end
    local agenda = type(snapshot.agenda) == "table" and snapshot.agenda or {}
    for _, item in ipairs(agenda) do
        if type(item) == "table"
            and tostring(item.status or "") == "open"
        then
            return item
        end
    end
    return nil
end
Scoring.pendingFor = pendingFor

local function actFor(ir)
    return tostring(ir and (ir.intent or ir.speechAct) or "")
end
Scoring.actFor = actFor

local function topicID(value)
    if type(value) == "table" then
        value = value.id or value.topic or value.subject
    end
    value = tostring(value or "")
    if value == "" then return nil end
    return value
end

local function replyLike(ir)
    return REPLY_ACTS[actFor(ir)] == true
        or REPLY_ACTS[tostring(ir and ir.speechAct or "")] == true
end
Scoring.replyLike = replyLike

function Scoring.semanticSignature(candidate)
    local ir = candidate and candidate.ir or {}
    local intent = tostring(ir.intent or "")
    local speechAct = tostring(ir.speechAct or "")
    local action = tostring(ir.action or "")
    local subject = tostring(ir.subject or "")
    -- Pure social reply acts (e.g. core.social.apologize vs pnc.social.apologize)
    -- express the same speech act whether subject is nil or "RECIPIENT".
    if action == "" and (REPLY_ACTS[intent] == true or REPLY_ACTS[speechAct] == true)
        and (subject == "" or subject == "RECIPIENT")
    then
        subject = "RECIPIENT"
    end
    return table.concat({
        intent,
        speechAct,
        action,
        subject,
    }, "|")
end

local function mostRecentNPC(snapshot)
    local recent = type(snapshot.recentTurns) == "table"
        and snapshot.recentTurns or {}
    for index = 1, math.min(#recent, 6) do
        local turn = recent[index]
        if type(turn) == "table"
            and tostring(turn.speaker or "") == "npc"
        then
            return turn
        end
    end
    return nil
end
Scoring.mostRecentNPC = mostRecentNPC

local function candidateMetric(candidate, key)
    local match = type(candidate and candidate.match) == "table"
        and candidate.match or {}
    return tonumber(match[key]) or 0
end
Scoring.candidateMetric = candidateMetric

local function unconsumedActionConceptPenalty(Resolver, candidate)
    if type(candidate) ~= "table" then return 0, nil end
    local pass = tostring(candidate.pass or "")
    local unmatched = candidateMetric(candidate, "unmatchedCount")
    if not FALLBACK_PASSES[pass] and unmatched <= 0 then
        return 0, nil
    end
    local ir = type(candidate.ir) == "table" and candidate.ir or {}
    local action = string.upper(tostring(ir.action or ""))
    local analysis = type(ir.analysis) == "table" and ir.analysis or nil
    local concepts = analysis and type(analysis.concepts) == "table" and analysis.concepts or nil
    if not concepts and Semantic and Semantic.Parser
        and type(Semantic.Parser.RecognizeConcepts) == "function"
    then
        local text = ir.normalizedText or ir.rawText
        if type(text) == "string" and text ~= "" then
            local ok, rec = pcall(Semantic.Parser.RecognizeConcepts, text, { enableFuzzy = false })
            if ok and type(rec) == "table" and type(rec.concepts) == "table" then
                concepts = rec.concepts
            end
        end
    end
    if type(concepts) ~= "table" then return 0, nil end
    for i = 1, #concepts do
        local entry = concepts[i]
        local cid = string.upper(tostring(
            type(entry) == "table" and (entry.id or entry.concept) or entry or ""
        ))
        local allowed = EXPLICIT_ACTION_CONCEPTS[cid]
        if allowed and not allowed[action] then
            return Resolver.UNCONSUMED_ACTION_PENALTY, cid
        end
    end
    return 0, nil
end

function Scoring.contextualAdjustment(Resolver, candidate, snapshot)
    local ir = candidate and candidate.ir or {}
    local evidence = {}
    local adjustment = 0

    local penalty, unconsumedConcept = unconsumedActionConceptPenalty(Resolver, candidate)
    if penalty > 0 then
        adjustment = adjustment - penalty
        appendEvidence(evidence, "unconsumed_action_concept:" .. tostring(unconsumedConcept), Resolver.MAX_EVIDENCE)
    end

    if ir.action ~= nil then
        appendEvidence(evidence, "mutation_context_not_boosted", Resolver.MAX_EVIDENCE)
        return adjustment, evidence
    end

    local pending = pendingFor(snapshot)
    local act = actFor(ir)
    if pending and replyLike(ir) then
        adjustment = adjustment + 0.07
        appendEvidence(evidence, "pending_interaction:" .. tostring(
            pending.kind or "UNKNOWN"
        ), Resolver.MAX_EVIDENCE)

        local kind = string.upper(tostring(pending.kind or ""))
        if kind == "QUESTION" and QUESTION_REPLY_ACTS[act] then
            adjustment = adjustment + 0.04
            appendEvidence(evidence, "adjacency:question_reply", Resolver.MAX_EVIDENCE)
        elseif (kind == "PROPOSAL" or kind == "OFFER"
            or kind == "REQUEST")
            and PROPOSAL_REPLY_ACTS[act]
        then
            adjustment = adjustment + 0.04
            appendEvidence(evidence, "adjacency:proposal_reply", Resolver.MAX_EVIDENCE)
        end

        if pending.topic and ir.subject
            and string.lower(tostring(pending.topic))
                == string.lower(tostring(ir.subject))
        then
            adjustment = adjustment + 0.03
            appendEvidence(evidence, "subject_matches_pending_topic", Resolver.MAX_EVIDENCE)
        end
    end

    local currentTopic = topicID(snapshot.currentTopic)
    local extensions = type(ir.extensions) == "table" and ir.extensions or {}
    local irTopic = topicID(extensions.topic) or topicID(ir.subject)
    if currentTopic and irTopic
        and string.lower(currentTopic)
            == string.lower(irTopic)
    then
        adjustment = adjustment + 0.02
        appendEvidence(evidence, "current_topic_match", Resolver.MAX_EVIDENCE)
    end

    if replyLike(ir) and mostRecentNPC(snapshot) then
        adjustment = adjustment + 0.02
        appendEvidence(evidence, "recent_npc_turn", Resolver.MAX_EVIDENCE)
    end

    return math.min(Resolver.MAX_CONTEXT_BOOST, adjustment), evidence
end

function Scoring.frameFor(Resolver, ir, snapshot, candidate, adjustment, evidence)
    local pending = pendingFor(snapshot)
    local isReply = replyLike(ir)
    local extensions = type(ir.extensions) == "table" and ir.extensions or {}

    local topic = topicID(extensions.topic) or topicID(ir.subject)
    local topicSource = topic and "semantic" or nil
    if isReply and pending and pending.topic then
        topic = pending.topic
        topicSource = "pending_interaction"
    elseif not topic and snapshot.currentTopic then
        topic = snapshot.currentTopic
        topicSource = "conversation"
    end

    local subject = ir.subject
    local subjectSource = subject and "semantic" or nil
    if not subject and isReply and pending and pending.topic then
        subject = pending.topic
        subjectSource = "pending_interaction"
    end

    local replyTo
    if isReply and pending then
        replyTo = {
            kind = "pending_interaction",
            id = pending.id,
            interactionKind = pending.kind,
            topic = pending.topic,
            owner = pending.owner,
            flowID = pending.flowID,
            nodeID = pending.nodeID,
        }
    elseif isReply then
        local recentNPC = mostRecentNPC(snapshot)
        if recentNPC then
            replyTo = {
                kind = "recent_npc_turn",
                sequence = recentNPC.sequence,
                intent = recentNPC.intent,
                speechAct = recentNPC.speechAct,
                topic = recentNPC.topic,
            }
        end
    end

    return {
        schemaVersion = Resolver.VERSION,
        kind = "discourse_frame",
        semantic = {
            intent = ir.intent,
            speechAct = ir.speechAct,
            action = ir.action,
            confidence = tonumber(ir.confidence) or 0,
        },
        topic = topic,
        topicSource = topicSource,
        subject = subject,
        subjectSource = subjectSource,
        replyTo = replyTo,
        pending = copyValue(pending),
        currentTopic = snapshot.currentTopic,
        previousTopic = snapshot.previousTopic,
        baseConfidence = tonumber(candidate and candidate.confidence) or 0,
        contextualSupport = adjustment,
        contextualConfidence = math.min(
            1,
            (tonumber(candidate and candidate.confidence) or 0) + adjustment
        ),
        evidence = copyValue(evidence) or {},
    }
end

return Scoring
