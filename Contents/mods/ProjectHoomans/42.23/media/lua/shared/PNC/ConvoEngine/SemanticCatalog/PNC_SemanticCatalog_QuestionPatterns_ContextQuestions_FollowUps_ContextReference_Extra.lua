-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_ContextReference.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_ContextReference_Questions_Core]
-- Shared context-reference follow-up question construction.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic context-reference question core requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic context-reference question core requires RegisterPattern")
end

local function contextReferenceQuestion(questionKind, hasReference)
    local output = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "CONTEXT_REFERENCE",
        modifiers = { directed = true },
        socialContext = {
            directed = true,
            informationalQuestion = true,
            contextReference = true,
        },
        extensions = {
            dialogueFollowUp = "CONTEXT_REFERENCE",
            topic = "conversation",
            contextQuestion = questionKind,
        },
    }
    if hasReference ~= false then
        output.target = "$capture.reference"
    end
    return output
end

function Internal.RegisterContextReferenceQuestion(
    patternID,
    match,
    confidence,
    priority,
    questionKind,
    hasReference,
    metadata
)
    registerPattern(
        patternID,
        match,
        contextReferenceQuestion(questionKind, hasReference),
        confidence,
        priority,
        { metadata = metadata }
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_ContextReference_Questions_Causal]
-- Causal context-reference follow-up questions.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic context-reference causal spoke requires Catalog.Internal")
end

if type(Internal.RegisterContextReferenceQuestion) ~= "function" then
    error("semantic context-reference causal spoke requires question core")
end

function Internal.RegisterContextReferenceCausalQuestions()
    -- These follow-ups must be answered from preceding authoritative facts;
    -- the resolver must not invent a cause when the fact is unknown.
    Internal.RegisterContextReferenceQuestion(
        "pnc.question.context_reference.why_is_it_so",
        {
            { kind = "literal", value = "why" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "it", capture = "reference" },
            { kind = "literal", value = "so" },
        },
        0.98,
        129,
        "CAUSE"
    )
    Internal.RegisterContextReferenceQuestion(
        "pnc.question.context_reference.why_is_that",
        {
            { kind = "literal", value = "why" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "that", capture = "reference" },
        },
        0.98,
        129,
        "CAUSE"
    )
    Internal.RegisterContextReferenceQuestion(
        "pnc.question.context_reference.how_come",
        {
            { kind = "literal", value = "how" },
            { kind = "literal", value = "come" },
        },
        0.97,
        128,
        "CAUSE",
        false
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_ContextReference_Questions_Event]
-- Typed event follow-up questions. These intentionally do not require a
-- captured pronoun: the active lifecycle beat supplies the event reference.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic event follow-up spoke requires Catalog.Internal")
end

if type(Internal.RegisterContextReferenceQuestion) ~= "function" then
    error("semantic event follow-up spoke requires question core")
end

function Internal.RegisterContextReferenceEventQuestions()
    local register = Internal.RegisterContextReferenceQuestion
    register(
        "pnc.question.context_reference.event_what_happened",
        { { kind = "literal", value = "what" },
          { kind = "literal", value = "happened" } },
        0.99, 140, "EVENT_WHAT_HAPPENED", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.happened" }
    )
    register(
        "pnc.question.context_reference.event_location",
        { { kind = "literal", value = "where" },
          { kind = "literal", value = "are" },
          { kind = "literal", value = "they" } },
        0.99, 140, "EVENT_LOCATION", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.location" }
    )
    register(
        "pnc.question.context_reference.event_quantity",
        { { kind = "literal", value = "how" },
          { kind = "literal", value = "many" } },
        0.99, 140, "EVENT_QUANTITY", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.quantity" }
    )
    register(
        "pnc.question.context_reference.event_attacker",
        { { kind = "literal", value = "who" },
          { kind = "literal", value = "hurt" },
          { kind = "literal", value = "you" } },
        0.99, 140, "EVENT_ATTACKER", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.attacker" }
    )
    register(
        "pnc.question.context_reference.event_need",
        { { kind = "literal", value = "what" },
          { kind = "literal", value = "do" },
          { kind = "literal", value = "you" },
          { kind = "literal", value = "need" } },
        0.99, 140, "EVENT_NEED", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.need" }
    )
    register(
        "pnc.question.context_reference.event_deceased",
        { { kind = "literal", value = "who" },
          { kind = "literal", value = "died" } },
        0.99, 140, "EVENT_DECEASED", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.deceased" }
    )
    register(
        "pnc.question.context_reference.event_next",
        { { kind = "literal", value = "what" },
          { kind = "literal", value = "do" },
          { kind = "literal", value = "we" },
          { kind = "literal", value = "now" } },
        0.99, 140, "EVENT_NEXT", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.next" }
    )
    register(
        "pnc.question.context_reference.event_now",
        { { kind = "literal", value = "what" },
          { kind = "literal", value = "now" } },
        0.99, 139, "EVENT_NEXT", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.next" }
    )
    register(
        "pnc.question.context_reference.event_health",
        { { kind = "literal", value = "are" },
          { kind = "literal", value = "you" },
          { kind = "literal", value = "hurt" } },
        0.99, 140, "EVENT_HEALTH", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.health" }
    )
    register(
        "pnc.question.context_reference.event_pursuer",
        { { kind = "literal", value = "who" },
          { kind = "literal", value = "was" },
          { kind = "literal", value = "after" },
          { kind = "literal", value = "you" } },
        0.99, 140, "EVENT_PURSUER", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.pursuer" }
    )
    register(
        "pnc.question.context_reference.event_what",
        { { kind = "literal", value = "what" },
          { kind = "literal", value = "is" },
          { kind = "literal", value = "it" } },
        0.99, 139, "EVENT_WHAT", false,
        { requiresEventFollowUp = true,
          eventOfferID = "semantic.followup.event.what" }
    )
end
end


return Internal
