-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Medical.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Health]
-- health-state question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog context-question spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog context-question spoke requires RegisterPattern")
end

function Internal.RegisterHealthQuestions()
    local healthQuestion = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "NPC_HEALTH_STATE",
        target = "SELF",
        slots = { attribute = "health_state" },
        modifiers = { directed = true },
        socialContext = {
            directed = true,
            personalQuestion = true,
            target = "SELF",
        },
        extensions = { topic = "medical" },
    }

    registerPattern(
        "pnc.question.health.are_you_injured",
        {
            { kind = "literal", value = "are" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "injured" },
        },
        healthQuestion,
        0.99,
        124
    )

    registerPattern(
        "pnc.question.health.are_you_hurt",
        {
            { kind = "literal", value = "are" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "hurt" },
        },
        healthQuestion,
        0.99,
        124
    )

    registerPattern(
        "pnc.question.health.how_is_your_health",
        {
            { kind = "literal", value = "how" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "your" },
            { kind = "concept", id = "HEALTH_STATUS" },
        },
        healthQuestion,
        0.98,
        123
    )

    registerPattern(
        "pnc.question.health.how_are_your_wounds",
        {
            { kind = "literal", value = "how" },
            { kind = "literal", value = "are" },
            { kind = "literal", value = "your" },
            { kind = "literal", value = "wounds" },
        },
        healthQuestion,
        0.99,
        124
    )

    registerPattern(
        "pnc.question.health.what_about_your_health",
        {
            { kind = "literal", value = "what" },
            { kind = "literal", value = "about" },
            { kind = "literal", value = "your" },
            { kind = "concept", id = "HEALTH_STATUS" },
        },
        healthQuestion,
        0.98,
        125
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_MedicalBite]
-- medical bite-status question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog context-question spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog context-question spoke requires RegisterPattern")
end

function Internal.RegisterMedicalBiteQuestions()
    local medicalBiteQuestion = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "NPC_BITE_STATUS",
        target = "SELF",
        slots = { attribute = "bite_status" },
        modifiers = { directed = true },
        socialContext = {
            directed = true,
            personalQuestion = true,
            target = "SELF",
        },
        extensions = { topic = "medical" },
    }

    registerPattern(
        "pnc.question.medical_bite.have_you_been",
        {
            { kind = "literal", value = "have" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "been" },
            { kind = "concept", id = "BITTEN" },
        },
        medicalBiteQuestion,
        0.99,
        122
    )

    registerPattern(
        "pnc.question.medical_bite.are_you",
        {
            { kind = "literal", value = "are" },
            { kind = "literal", value = "you" },
            { kind = "concept", id = "BITTEN" },
        },
        medicalBiteQuestion,
        0.98,
        121
    )

    registerPattern(
        "pnc.question.medical_bite.did_a_zombie",
        {
            { kind = "literal", value = "did" },
            { kind = "literal", value = "a" },
            { kind = "literal", value = "zombie" },
            { kind = "concept", id = "BITE" },
            { kind = "literal", value = "you" },
        },
        medicalBiteQuestion,
        0.99,
        123
    )

    registerPattern(
        "pnc.question.medical_bite.did_the_zombie",
        {
            { kind = "literal", value = "did" },
            { kind = "literal", value = "the" },
            { kind = "literal", value = "zombie" },
            { kind = "concept", id = "BITE" },
            { kind = "literal", value = "you" },
        },
        medicalBiteQuestion,
        0.99,
        123
    )

    registerPattern(
        "pnc.question.medical_bite.did_zombie",
        {
            { kind = "literal", value = "did" },
            { kind = "literal", value = "zombie" },
            { kind = "concept", id = "BITE" },
            { kind = "literal", value = "you" },
        },
        medicalBiteQuestion,
        0.98,
        122
    )

    registerPattern(
        "pnc.question.medical_bite.any",
        {
            { kind = "literal", value = "any" },
            { kind = "concept", id = "BITE" },
        },
        medicalBiteQuestion,
        0.98,
        120
    )

    registerPattern(
        "pnc.question.medical_bite.have_any",
        {
            { kind = "literal", value = "have" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "had" },
            { kind = "literal", value = "any" },
            { kind = "concept", id = "BITE" },
        },
        medicalBiteQuestion,
        0.98,
        121
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Medical]
-- Context-question registration hub for personal-state question families.
--
-- Keep this public path stable; spokes own the ordered question families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog context-question spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog context-question spoke requires RegisterPattern")
end


function Internal.RegisterWorldFactQuestions_Medical()
    Internal.RegisterMedicalBiteQuestions()
    Internal.RegisterResidenceQuestions()
    Internal.RegisterHealthQuestions()
end
end


return Internal
