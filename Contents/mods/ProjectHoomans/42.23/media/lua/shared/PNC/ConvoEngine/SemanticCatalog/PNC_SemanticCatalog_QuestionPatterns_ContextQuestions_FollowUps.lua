-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_GiftPreference]
-- Gift-preference follow-up question patterns.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog follow-up module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog follow-up module requires RegisterPattern")
end

function Internal.RegisterGiftPreferenceFollowUps()
    registerPattern(
        "pnc.question.gift_preference_like",
        {
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "like" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "please", "today", "tonight", "really" },
            },
        },
        {
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "GIFT_PREFERENCE",
            object = {
                category = "$capture.object.category",
                concept = "$capture.object.concept",
                text = "$capture.object.text",
                value = "$capture.object.value",
                unresolved = "$capture.object.unresolved",
                reference = "$capture.object.reference",
            },
        },
        0.97,
        95,
        { allowFuzzyCapture = true }
    )

    registerPattern(
        "pnc.question.gift_preference_dislike",
        {
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "dislike" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "please", "today", "tonight", "really" },
            },
        },
        {
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "GIFT_PREFERENCE",
            object = {
                category = "$capture.object.category",
                concept = "$capture.object.concept",
                text = "$capture.object.text",
                value = "$capture.object.value",
                unresolved = "$capture.object.unresolved",
                reference = "$capture.object.reference",
            },
        },
        0.97,
        95,
        { allowFuzzyCapture = true }
    )
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_Needs]
-- Needs, quantity, and proposal follow-up question patterns.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog follow-up module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog follow-up module requires RegisterPattern")
end

function Internal.RegisterNeedsFollowUps()
    registerPattern(
        "pnc.question.needs_offer",
        {
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "concept", id = "WANT" },
            { kind = "concept", id = "ANY_ITEM" },
        },
        {
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "NEEDS",
            extensions = {
                topic = "needs",
                dialogueFollowUp = "NEEDS_QUANTITY",
            },
        },
        0.98,
        96
    )

    registerPattern(
        "pnc.question.needs_offer_plain",
        {
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "need" },
            { kind = "literal", value = "anything" },
        },
        {
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "NEEDS",
            extensions = {
                topic = "needs",
                dialogueFollowUp = "NEEDS_QUANTITY",
            },
        },
        0.99,
        97
    )

    registerPattern(
        "pnc.question.quantity_follow_up",
        {
            { kind = "literal", value = "how" },
            { kind = "literal", value = "many" },
        },
        {
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "QUANTITY",
            extensions = {
                topic = "needs",
                dialogueFollowUp = "NEEDS_QUANTITY",
            },
        },
        0.99,
        98
    )

    -- Keep a conversational supply promise separate from FETCH.  This is a
    -- proposal about the active needs exchange, not a gameplay command.
    registerPattern(
        "pnc.promise.needs_get_some",
        {
            { kind = "literal", value = "i'll" },
            { kind = "concept", id = "FETCH" },
            { kind = "literal", value = "some" },
        },
        {
            intent = "PROMISE",
            speechAct = "PROMISE",
            subject = "NEEDS",
            extensions = {
                topic = "needs",
                dialogueFollowUp = "NEEDS_PROPOSAL",
            },
        },
        0.99,
        99
    )

    registerPattern(
        "pnc.promise.needs_get_some_plain",
        {
            { kind = "literal", value = "i" },
            { kind = "literal", value = "will" },
            { kind = "concept", id = "FETCH" },
            { kind = "literal", value = "some" },
        },
        {
            intent = "PROMISE",
            speechAct = "PROMISE",
            subject = "NEEDS",
            extensions = {
                topic = "needs",
                dialogueFollowUp = "NEEDS_PROPOSAL",
            },
        },
        0.99,
        98
    )

end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps]
-- Context-question follow-up registration hub.
--
-- Keep the public aggregator stable; spokes own follow-up families.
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

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_QuestionPatterns_ContextQuestions_FollowUps_ContextReference"

function Internal.RegisterWorldFactQuestions_FollowUps()
    Internal.RegisterContextReferenceFollowUps()
    Internal.RegisterNeedsFollowUps()
    Internal.RegisterGiftPreferenceFollowUps()
end
end


return Internal
