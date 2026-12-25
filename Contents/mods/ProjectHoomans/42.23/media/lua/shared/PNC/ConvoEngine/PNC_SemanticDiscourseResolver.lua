-- Contextual discourse arbitration over Core semantic candidates.
--
-- This layer never reparses raw text. Core owns surface understanding and
-- candidate generation; Hoomans uses bounded conversation state to select and
-- annotate the most contextually coherent semantic interpretation.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
local IR = Semantic.IR
local Eligibility = require
    "PNC/ConvoEngine/Dialogue/CandidateEligibility"
local ContextResolver = require "PNC/ConvoEngine/PNC_SemanticContextResolver"
local SocialFeatures = require "PNC/ConvoEngine/Social/Features"

local Resolver = PNC.ConvoEngine.DiscourseResolver or {}
PNC.ConvoEngine.DiscourseResolver = Resolver

Resolver.VERSION = 1
Resolver.MAX_EVIDENCE = 8
Resolver.MAX_CANDIDATES = 12
Resolver.MAX_CONTEXT_BOOST = 0.16
Resolver.MINIMUM_MARGIN = 0.015
Resolver.UNCONSUMED_ACTION_PENALTY = 0.25

local Scoring = require "PNC/ConvoEngine/PNC_SemanticDiscourseResolver_Scoring"

local HOSTILE_REAFFIRM_CONTEXT = Scoring.HOSTILE_REAFFIRM_CONTEXT
local copyValue = Scoring.copyValue
local snapshotFor = Scoring.snapshotFor
local actFor = Scoring.actFor
local semanticSignature = Scoring.semanticSignature
local candidateMetric = Scoring.candidateMetric

local function appendEvidence(output, value)
    return Scoring.appendEvidence(output, value, Resolver.MAX_EVIDENCE)
end

local function contextualAdjustment(candidate, snapshot)
    return Scoring.contextualAdjustment(Resolver, candidate, snapshot)
end

local function frameFor(ir, snapshot, candidate, adjustment, evidence)
    return Scoring.frameFor(Resolver, ir, snapshot, candidate, adjustment, evidence)
end

local function noMatchIR(bundle, diagnostics)
    return IR.New({
        rawText = bundle.rawText,
        normalizedText = bundle.normalizedText,
        confidence = 0,
        diagnostics = {
            parser = "projecthoomans_discourse_resolver",
            noMatch = true,
            candidateSelection = diagnostics,
            recommendedRoute = "clarify_or_llm",
        },
        provenance = {
            provider = "lua",
            parser = "contextual_discourse_resolver",
        },
    })
end

local function sortRows(left, right)
    if math.abs(left.contextualScore - right.contextualScore) > 0.0001 then
        return left.contextualScore > right.contextualScore
    end
    for _, key in ipairs({
        "unresolvedCount", "ambiguousCount", "unmatchedCount",
    }) do
        local lm = candidateMetric(left.candidate, key)
        local rm = candidateMetric(right.candidate, key)
        if lm ~= rm then return lm < rm end
    end
    if left.candidate.exact ~= right.candidate.exact then
        return left.candidate.exact == true
    end
    local lp = tonumber(left.candidate.priority) or 0
    local rp = tonumber(right.candidate.priority) or 0
    if lp ~= rp then return lp > rp end
    return tostring(left.candidate.patternID or "")
        < tostring(right.candidate.patternID or "")
end

function Resolver.Select(bundle, state, context, options, contextResolver)
    options = type(options) == "table" and options or {}
    if type(bundle) ~= "table" or type(bundle.candidates) ~= "table" then
        return nil, {
            version = Resolver.VERSION,
            reason = "candidate_bundle_invalid",
            candidateCount = 0,
            eligibleCount = 0,
            rejectedCount = 0,
            rows = {},
            rejections = {},
        }
    end

    local snapshot = snapshotFor(context)
    local rows = {}
    local diagnostics = {
        version = Resolver.VERSION,
        reason = "no_eligible_candidate",
        candidateCount = #bundle.candidates,
        eligibleCount = 0,
        rejectedCount = 0,
        rows = {},
        rejections = {},
    }

    for index = 1, math.min(
        #bundle.candidates, Resolver.MAX_CANDIDATES
    ) do
        local candidate = bundle.candidates[index]
        local accepted, reason, details = Eligibility.Evaluate(
            candidate, state, context, options, contextResolver
        )
        candidate.eligibility = {
            eligible = accepted == true,
            reason = reason,
            details = copyValue(details),
        }
        if accepted then
            local adjustment, evidence = contextualAdjustment(
                candidate, snapshot
            )
            local contextualScore = math.max(
                0,
                math.min(
                    1,
                    (tonumber(candidate.confidence) or 0) + adjustment
                )
            )
            rows[#rows + 1] = {
                candidate = candidate,
                contextualScore = contextualScore,
                adjustment = adjustment,
                evidence = evidence,
                signature = semanticSignature(candidate),
            }
            diagnostics.eligibleCount = diagnostics.eligibleCount + 1
        else
            diagnostics.rejectedCount = diagnostics.rejectedCount + 1
            if #diagnostics.rejections < Eligibility.MAX_REJECTIONS then
                diagnostics.rejections[#diagnostics.rejections + 1] = {
                    patternID = candidate.patternID,
                    pass = candidate.pass,
                    score = candidate.score,
                    reason = reason,
                    details = copyValue(details),
                }
            end
        end
    end

    PC_Util.sort(rows, sortRows)
    for index = 1, math.min(#rows, Resolver.MAX_CANDIDATES) do
        local row = rows[index]
        diagnostics.rows[#diagnostics.rows + 1] = {
            patternID = row.candidate.patternID,
            intent = row.candidate.ir and row.candidate.ir.intent,
            speechAct = row.candidate.ir and row.candidate.ir.speechAct,
            action = row.candidate.ir and row.candidate.ir.action,
            baseConfidence = row.candidate.confidence,
            contextualSupport = row.adjustment,
            contextualScore = row.contextualScore,
            evidence = copyValue(row.evidence),
        }
    end

    local selected = rows[1]
    local second = rows[2]
    if selected and second
        and selected.signature ~= second.signature
        and selected.contextualScore - second.contextualScore
            < Resolver.MINIMUM_MARGIN
    then
        diagnostics.reason = "ambiguous_discourse_candidate"
        diagnostics.margin =
            selected.contextualScore - second.contextualScore
        return noMatchIR(bundle, diagnostics), diagnostics
    end

    if not selected then
        return noMatchIR(bundle, diagnostics), diagnostics
    end

    local output = IR.Clone(selected.candidate.ir)
    if actFor(output) == "REAFFIRM" then
        local hostileContext = HOSTILE_REAFFIRM_CONTEXT[
            string.upper(tostring(snapshot.lastIntent or ""))
        ] == true
        if not hostileContext then
            local recent = type(snapshot.recentTurns) == "table"
                and snapshot.recentTurns or {}
            for index = 1, math.min(#recent, 4) do
                local turn = recent[index]
                if type(turn) == "table"
                    and tostring(turn.speaker or "") == "player"
                    and HOSTILE_REAFFIRM_CONTEXT[string.upper(tostring(
                        turn.speechAct or turn.intent or ""
                    ))] == true
                then
                    hostileContext = true
                    break
                end
            end
        end
        output.provenance = type(output.provenance) == "table"
            and output.provenance or {}
        if hostileContext then
            output.intent = "HOSTILE_REMARK"
            output.speechAct = "HOSTILE_REMARK"
            output.subject = "RECIPIENT"
            output.modifiers = type(output.modifiers) == "table"
                and output.modifiers or {}
            output.modifiers.reaffirm = true
            output.modifiers.doubledDown = true
            output.modifiers.escalation = true
            output.socialContext = {
                directed = true,
                target = "RECIPIENT",
            }
            output.provenance.contextualReframe =
                "hostile_reaffirmation"
        else
            output.intent = "ACKNOWLEDGE"
            output.speechAct = "ACKNOWLEDGE"
            output.provenance.contextualReframe =
                "neutral_reaffirmation"
        end
    end
    if type(contextResolver) == "function" then
        local ok, resolved = pcall(
            contextResolver, output, state, context, options
        )
        if ok and type(resolved) == "table" then output = resolved end
    end
    if ContextResolver
        and type(ContextResolver.ResolvePendingFollowUp) == "function"
    then
        local store = type(context) == "table"
            and context.semanticContextState or nil
        if type(store) == "table" then
            local resolved = ContextResolver.ResolvePendingFollowUp(
                output, store, options
            )
            if type(resolved) == "table" then output = resolved end
        end
    end

    output.extensions = type(output.extensions) == "table"
        and output.extensions or {}
    local frame = frameFor(
        output,
        snapshot,
        selected.candidate,
        selected.adjustment,
        selected.evidence
    )
    output.extensions.discourseFrame = frame
    if frame.topic
        and (output.extensions.topic == nil
            or frame.topicSource == "pending_interaction")
    then
        output.extensions.topic = frame.topic
    end
    if output.subject == nil and frame.subject ~= nil then
        output.subject = frame.subject
    end
    if SocialFeatures and type(SocialFeatures.Annotate) == "function" then
        SocialFeatures.Annotate(output)
    end

    diagnostics.reason = "contextual_discourse_candidate"
    diagnostics.selectedPattern = selected.candidate.patternID
    diagnostics.selectedPass = selected.candidate.pass
    diagnostics.selectedConfidence = selected.candidate.confidence
    diagnostics.selectedContextualScore = selected.contextualScore
    diagnostics.selectedContextualSupport = selected.adjustment
    diagnostics.margin = second
        and selected.contextualScore - second.contextualScore or 1
    diagnostics.discourseFrame = copyValue(frame)

    output.diagnostics = type(output.diagnostics) == "table"
        and output.diagnostics or {}
    output.diagnostics.candidateSelection = copyValue(diagnostics)
    output.diagnostics.discourseFrame = copyValue(frame)
    output.provenance = type(output.provenance) == "table"
        and output.provenance or {}
    output.provenance.candidateEligibility = "contextual_discourse"
    output.provenance.discourseResolver =
        "projecthoomans.contextual_discourse"

    return output, diagnostics
end

return Resolver
