-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_ConversationPatterns_Social.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_Social_Continuation]
-- Conversation-continuation follow-up pattern registration.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog social module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog social module requires RegisterPattern")
end

function Internal.RegisterContinuationSignals()
    local reaffirm = {
        intent = "REAFFIRM",
        speechAct = "REAFFIRM",
        subject = "CONVERSATION",
        modifiers = { reaffirm = true },
    }
    for index, tokens in ipairs({
        { "i", "mean", "it" },
        { "i", "meant", "it" },
        { "yeah", "i", "mean", "it" },
        { "yeah", "i", "meant", "it" },
    }) do
        local pattern = {}
        for tokenIndex = 1, #tokens do
            pattern[tokenIndex] = { kind = "literal", value = tokens[tokenIndex] }
        end
        registerPattern(
            "pnc.social.reaffirm." .. tostring(index),
            pattern,
            reaffirm,
            0.99,
            146
        )
    end

    local continuation = {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "CONVERSATION",
        extensions = { dialogueFollowUp = "CONVERSATION_CONTINUATION" },
    }
    registerPattern(
        "pnc.social.continuation.tell_me_more",
        {
            { kind = "literal", value = "tell" },
            { kind = "literal", value = "me" },
            { kind = "concept", id = "MORE" },
        },
        continuation,
        0.99,
        145
    )
    registerPattern(
        "pnc.social.continuation.more",
        { "@MORE" },
        continuation,
        0.98,
        144
    )
    registerPattern(
        "pnc.social.continuation.say_more",
        {
            { kind = "literal", value = "can" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "say" },
            { kind = "concept", id = "MORE" },
        },
        continuation,
        0.98,
        144
    )
    registerPattern(
        "pnc.social.continuation.say_more_short",
        {
            { kind = "literal", value = "say" },
            { kind = "concept", id = "MORE" },
        },
        continuation,
        0.98,
        144
    )
    registerPattern(
        "pnc.social.continuation.tell_me_more_question",
        {
            { kind = "literal", value = "can" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "tell" },
            { kind = "literal", value = "me" },
            { kind = "concept", id = "MORE" },
        },
        continuation,
        0.98,
        144
    )

    local clarifyLast = {
        intent = "ASK_FOR_CLARIFICATION",
        speechAct = "ASK_FOR_CLARIFICATION",
        subject = "CONVERSATION",
        extensions = { dialogueFollowUp = "CLARIFY_LAST" },
    }
    registerPattern(
        "pnc.social.clarify.what_do_you_mean",
        {
            { kind = "literal", value = "what" },
            { kind = "literal", value = "do" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "mean" },
            { kind = "literal", value = "by", optional = true },
            { kind = "any_phrase", capture = "clarifyTarget", optional = true, maxTokens = 5 },
        },
        clarifyLast,
        0.95,
        142
    )
    registerPattern(
        "pnc.social.clarify.what_did_you_mean",
        {
            { kind = "literal", value = "what" },
            { kind = "literal", value = "did" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "mean" },
            { kind = "literal", value = "by", optional = true },
            { kind = "any_phrase", capture = "clarifyTarget", optional = true, maxTokens = 5 },
        },
        clarifyLast,
        0.95,
        142
    )
    registerPattern(
        "pnc.social.clarify.what_does_that_mean",
        {
            { kind = "literal", value = "what" },
            { kind = "literal", value = "does" },
            { kind = "literal", value = "that" },
            { kind = "literal", value = "mean" },
        },
        clarifyLast,
        0.95,
        142
    )
    for index, tokens in ipairs({
        { "huh" },
        { "say", "again" },
        { "say", "that", "again" },
        { "come", "again" },
        { "wait", "what" },
    }) do
        local pattern = {}
        for tokenIndex = 1, #tokens do
            pattern[tokenIndex] = { kind = "literal", value = tokens[tokenIndex] }
        end
        registerPattern(
            "pnc.social.clarify.short." .. tostring(index),
            pattern,
            clarifyLast,
            0.93,
            138
        )
    end
end
end


return Internal
