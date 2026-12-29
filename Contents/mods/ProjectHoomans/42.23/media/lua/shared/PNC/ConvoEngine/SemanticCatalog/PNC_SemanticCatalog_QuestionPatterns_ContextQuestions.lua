-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_QuestionPatterns_ContextQuestions.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Knowledge]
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

function Internal.RegisterWorldFactQuestions_Knowledge()
    local knowledgeQuestion = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "NPC_KNOWLEDGE",
        slots = {
            attribute = "knowledge",
            topic = "$capture.topic",
        },
        modifiers = { directed = true },
        socialContext = {
            directed = true,
            informationalQuestion = true,
        },
        extensions = { topic = "knowledge" },
    }

    registerPattern(
        "pnc.question.knowledge.do_you_know_about",
        {
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "concept", id = "KNOW" },
            { kind = "literal", value = "about" },
            {
                kind = "any_phrase",
                capture = "topic",
                minTokens = 1,
                maxTokens = 4,
            },
        },
        knowledgeQuestion,
        0.96,
        119,
        { allowFuzzyCapture = true }
    )

    registerPattern(
        "pnc.question.knowledge.have_you_heard_of",
        {
            { kind = "literal", value = "have" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "heard" },
            { kind = "literal", value = "of" },
            {
                kind = "any_phrase",
                capture = "topic",
                minTokens = 1,
                maxTokens = 4,
            },
        },
        knowledgeQuestion,
        0.96,
        119,
        { allowFuzzyCapture = true }
    )

    -- Bounded discourse-reference questions.  The literal pronoun is
    -- captured by PsychopatzCore so the existing dialogue reference resolver
    -- can bind it to the current topic/focus; these exact utterance shapes
    -- never become an open-ended fuzzy parser or a gameplay request.
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Residence]
-- residence question registrations.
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

function Internal.RegisterResidenceQuestions()
    local residenceQuestion = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "NPC_RESIDENCE",
        target = "SELF",
        slots = { attribute = "residence" },
        modifiers = { directed = true },
        socialContext = {
            directed = true,
            personalQuestion = true,
            target = "SELF",
        },
        extensions = { topic = "residence" },
    }

    registerPattern(
        "pnc.question.residence.where_do_you_live",
        {
            { kind = "literal", value = "where" },
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "live" },
            { kind = "literal", value = "exactly", optional = true },
        },
        residenceQuestion,
        0.99,
        124
    )

    registerPattern(
        "pnc.question.residence.where_is_home",
        {
            { kind = "literal", value = "where" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "your" },
            { kind = "literal", value = "home" },
        },
        residenceQuestion,
        0.98,
        123
    )

    registerPattern(
        "pnc.question.residence.where_do_you_stay",
        {
            { kind = "literal", value = "where" },
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "stay" },
        },
        residenceQuestion,
        0.98,
        123
    )

    registerPattern(
        "pnc.question.residence.where_is_house",
        {
            { kind = "literal", value = "where" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "your" },
            { kind = "literal", value = "house" },
        },
        residenceQuestion,
        0.98,
        123
    )

    registerPattern(
        "pnc.question.residence.what_settlement",
        {
            { kind = "literal", value = "what" },
            { kind = "concept", id = "RESIDENCE" },
            { kind = "literal", value = "are" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "from" },
        },
        residenceQuestion,
        0.97,
        122
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions]
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog context-question module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog context-question module requires RegisterPattern")
end

function Internal.RegisterWorldFactQuestions()
    Internal.RegisterWorldFactQuestions_Environment()
    Internal.RegisterWorldFactQuestions_Medical()
    Internal.RegisterWorldFactQuestions_Knowledge()
    Internal.RegisterWorldFactQuestions_FollowUps()
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Environment"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_Medical"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps"
end


return Internal
