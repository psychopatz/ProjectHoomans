PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Suggestions = PNC.ConvoEngine.DialogueSuggestions
local Internal = Suggestions.Internal

local Predicates = Internal.Predicates
local copyValue = Internal.copyValue
local canonicalTopic = Internal.canonicalTopic
local normalizeCandidate = Internal.normalizeCandidate
local sourceRecord = Internal.sourceRecord
local addBranchOfferCandidate = Internal.addBranchOfferCandidate

local function appendTrace(trace, kind, status, reason, count)
    if #trace >= Suggestions.MAX_TRACE then return end
    trace[#trace + 1] = {
        source = kind,
        status = status,
        reason = reason,
        candidateCount = count,
    }
end

local function appendBranchOffers(
    candidates,
    seen,
    offers,
    kind,
    revision,
    context,
    ir,
    predicateTrace,
    defaultOrigin
)
    for _, item in ipairs(offers or {}) do
        local offer = item.offer or item
        local origin = item.origin or copyValue(defaultOrigin)
            or { kind = kind }
        addBranchOfferCandidate(
            candidates,
            seen,
            offer,
            kind,
            revision,
            "branch_offer",
            origin,
            context,
            ir,
            predicateTrace
        )
    end
end

Internal.appendTrace = appendTrace
Internal.appendBranchOffers = appendBranchOffers

return Suggestions
