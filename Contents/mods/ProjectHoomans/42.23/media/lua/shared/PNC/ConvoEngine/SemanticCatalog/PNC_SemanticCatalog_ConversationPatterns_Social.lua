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

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_Social_SpeechActs]
-- Social acknowledgement and speech-act pattern registration.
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

function Internal.RegisterSocialSpeechActs()
    registerPattern(
        "pnc.social.thank",
        { "@THANK" },
        { intent = "THANK", speechAct = "THANK" },
        0.96,
        70
    )

    registerPattern(
        "pnc.social.apologize",
        { "@APOLOGIZE" },
        { intent = "APOLOGIZE", speechAct = "APOLOGIZE" },
        0.96,
        70
    )

    registerPattern(
        "pnc.social.accept",
        { "@ACCEPT" },
        { intent = "ACCEPT", speechAct = "ACCEPT" },
        0.94,
        70
    )

    registerPattern(
        "pnc.social.refuse",
        { "@REFUSE" },
        { intent = "REFUSE", speechAct = "REFUSE" },
        0.94,
        70
    )

    registerPattern(
        "pnc.social.agree",
        { "@AGREE" },
        { intent = "AGREE", speechAct = "AGREE" },
        0.94,
        71
    )

    registerPattern(
        "pnc.social.acknowledge",
        { "@ACKNOWLEDGE" },
        { intent = "ACKNOWLEDGE", speechAct = "ACKNOWLEDGE" },
        0.96,
        72
    )

    registerPattern(
        "pnc.social.disagree",
        { "@DISAGREE" },
        { intent = "DISAGREE", speechAct = "DISAGREE" },
        0.94,
        71
    )

    registerPattern(
        "pnc.social.skepticism",
        { "@SKEPTICISM" },
        {
            intent = "DISAGREE",
            speechAct = "DISAGREE",
            modifiers = { skeptical = true },
            socialContext = { skepticism = true },
        },
        0.91,
        73
    )

    registerPattern(
        "pnc.social.greet",
        { "@GREET" },
        { intent = "GREET", speechAct = "GREET" },
        0.97,
        75
    )

    -- Compositional social pleasantries: covers hundreds of natural greeting
    -- combinations ("so glad to see you", "it's really nice meeting you too")
    -- without flat phrase duplication.
    registerPattern(
        "pnc.social.greet.compositional_infinitive",
        {
            { kind = "literal", value = "it", optional = true },
            { kind = "literal", value = "is", optional = true },
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "concept", id = "PLEASANTRY_ADJ" },
            { kind = "literal", value = "to" },
            { kind = "concept", id = "PLEASANTRY_VERB_YOU" },
            { kind = "concept", id = "RECIPROCAL_TAIL", optional = true },
        },
        { intent = "GREET", speechAct = "GREET" },
        0.97,
        78
    )

    registerPattern(
        "pnc.social.greet.compositional_compliment_infinitive",
        {
            { kind = "literal", value = "it", optional = true },
            { kind = "literal", value = "is", optional = true },
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "concept", id = "COMPLIMENT_ADJECTIVE" },
            { kind = "literal", value = "to" },
            { kind = "concept", id = "PLEASANTRY_VERB_YOU" },
            { kind = "concept", id = "RECIPROCAL_TAIL", optional = true },
        },
        { intent = "GREET", speechAct = "GREET" },
        0.97,
        78
    )

    registerPattern(
        "pnc.social.greet.compositional_gerund",
        {
            { kind = "literal", value = "it", optional = true },
            { kind = "literal", value = "is", optional = true },
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "concept", id = "PLEASANTRY_ADJ" },
            { kind = "concept", id = "PLEASANTRY_GERUND_YOU" },
            { kind = "concept", id = "RECIPROCAL_TAIL", optional = true },
        },
        { intent = "GREET", speechAct = "GREET" },
        0.96,
        78
    )

    registerPattern(
        "pnc.social.greet.compositional_compliment_gerund",
        {
            { kind = "literal", value = "it", optional = true },
            { kind = "literal", value = "is", optional = true },
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "concept", id = "COMPLIMENT_ADJECTIVE" },
            { kind = "concept", id = "PLEASANTRY_GERUND_YOU" },
            { kind = "concept", id = "RECIPROCAL_TAIL", optional = true },
        },
        { intent = "GREET", speechAct = "GREET" },
        0.96,
        78
    )

    registerPattern(
        "pnc.social.thank.compositional_much",
        {
            { kind = "concept", id = "THANK" },
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "literal", value = "much" },
        },
        { intent = "THANK", speechAct = "THANK" },
        0.96,
        76
    )

    registerPattern(
        "pnc.social.thank.compositional_amount",
        {
            { kind = "concept", id = "THANK" },
            { kind = "literal", value = "a" },
            { kind = "concept", id = "THANK_AMOUNT" },
        },
        { intent = "THANK", speechAct = "THANK" },
        0.96,
        76
    )

    registerPattern(
        "pnc.social.apologize.compositional",
        {
            { kind = "concept", id = "INTENSIFIER", optional = true },
            { kind = "concept", id = "APOLOGIZE" },
            { kind = "literal", value = "about", optional = true },
            { kind = "literal", value = "that", optional = true },
        },
        { intent = "APOLOGIZE", speechAct = "APOLOGIZE" },
        0.95,
        76
    )

    registerPattern(
        "pnc.social.farewell",
        { "@FAREWELL" },
        { intent = "FAREWELL", speechAct = "FAREWELL", topic = "farewell" },
        0.96,
        74
    )

    -- Free-text social affection requests (exact high-confidence patterns + negation guards).
    local optTail = { kind = "any_phrase", minTokens = 1, maxTokens = 4, allowVerbForms = true, optional = true }

    -- Explicit negation guards (priority 170) so "dont kiss me", "don't kiss me",
    -- "i don't want a hug", "don't hug me", "no hug", "no kiss" NEVER emit affection.
    local negAffRefuseEmit = {
        intent = "REFUSE",
        speechAct = "REFUSE",
        subject = "AFFECTION",
        topic = "relationship",
        modifiers = { negated = true },
    }
    local negAffPatterns = {
        { id = "pnc.social.neg.dont_kiss", tokens = { { kind = "literal", value = "dont" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.dont_apos_kiss", tokens = { { kind = "literal", value = "don't" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.do_not_kiss", tokens = { { kind = "literal", value = "do" }, { kind = "literal", value = "not" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.never_kiss", tokens = { { kind = "literal", value = "never" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.no_kiss", tokens = { { kind = "literal", value = "no" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.dont_hug", tokens = { { kind = "literal", value = "dont" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.dont_apos_hug", tokens = { { kind = "literal", value = "don't" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.do_not_hug", tokens = { { kind = "literal", value = "do" }, { kind = "literal", value = "not" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.never_hug", tokens = { { kind = "literal", value = "never" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.no_hug", tokens = { { kind = "literal", value = "no" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.i_dont_want_hug", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "don't" }, { kind = "literal", value = "want" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.i_dont_plain_want_hug", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "dont" }, { kind = "literal", value = "want" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.neg.i_dont_want_kiss", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "don't" }, { kind = "literal", value = "want" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.neg.i_dont_plain_want_kiss", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "dont" }, { kind = "literal", value = "want" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "kiss" }, optTail } },
    }
    for i = 1, #negAffPatterns do
        registerPattern(negAffPatterns[i].id, negAffPatterns[i].tokens, negAffRefuseEmit, 0.99, 170)
    end

    -- Forehead kiss (priority 162, always outranks generic kiss)
    local foreheadKissEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS_FOREHEAD",
        subject = "SOCIAL_KISS_FOREHEAD",
        topic = "relationship",
    }
    local foreheadPhrases = {
        { id = "pnc.social.fkiss.bare", tokens = { { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.a_fkiss", tokens = { { kind = "literal", value = "a" }, { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.give_me", tokens = { { kind = "literal", value = "give" }, { kind = "literal", value = "me" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.give_you", tokens = { { kind = "literal", value = "can" }, { kind = "literal", value = "i" }, { kind = "literal", value = "give" }, { kind = "literal", value = "you" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.me_on", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "me" }, { kind = "literal", value = "on" }, { kind = "literal", value = "the" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.you_on", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, { kind = "literal", value = "on" }, { kind = "literal", value = "the" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.my", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "my" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.your", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "your" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.can_i", tokens = { { kind = "literal", value = "can" }, { kind = "literal", value = "i" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "your" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.may_i", tokens = { { kind = "literal", value = "may" }, { kind = "literal", value = "i" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "your" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.let_me", tokens = { { kind = "literal", value = "let" }, { kind = "literal", value = "me" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "your" }, { kind = "literal", value = "forehead" }, optTail } },
    }
    for i = 1, #foreheadPhrases do
        registerPattern(foreheadPhrases[i].id, foreheadPhrases[i].tokens, foreheadKissEmit, 0.99, 162)
    end

    -- Multi-clause kiss and hug (priority 158)
    local kissAndHugEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS",
        subject = "SOCIAL_KISS",
        topic = "relationship",
        extensions = { multiAffection = true, secondaryAction = "SOCIAL_HUG" },
    }
    local multiPhrases = {
        { id = "pnc.social.kiss_and_hug", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "and" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.lets_kiss_and_hug", tokens = { { kind = "literal", value = "lets" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "and" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.lets_apos_kiss_and_hug", tokens = { { kind = "literal", value = "let's" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "and" }, { kind = "literal", value = "hug" }, optTail } },
        { id = "pnc.social.hug_and_kiss", tokens = { { kind = "literal", value = "hug" }, { kind = "literal", value = "and" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.lets_hug_and_kiss", tokens = { { kind = "literal", value = "lets" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "and" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.lets_apos_hug_and_kiss", tokens = { { kind = "literal", value = "let's" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "and" }, { kind = "literal", value = "kiss" }, optTail } },
    }
    for i = 1, #multiPhrases do
        registerPattern(multiPhrases[i].id, multiPhrases[i].tokens, kissAndHugEmit, 0.99, 158)
    end

    -- Exact high-confidence Kiss phrases (priority 154-156)
    local kissEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS",
        subject = "SOCIAL_KISS",
        topic = "relationship",
    }
    local kissPhrases = {
        { id = "pnc.social.kiss.bare", tokens = { { kind = "literal", value = "kiss" } }, pri = 154 },
        { id = "pnc.social.kiss.me", tokens = { { kind = "literal", value = "kiss" }, { kind = "literal", value = "me" }, optTail }, pri = 155 },
        { id = "pnc.social.kiss.lets_apos", tokens = { { kind = "literal", value = "let's" }, { kind = "literal", value = "kiss" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.lets", tokens = { { kind = "literal", value = "let" }, { kind = "literal", value = "us" }, { kind = "literal", value = "kiss" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.lets_short", tokens = { { kind = "literal", value = "lets" }, { kind = "literal", value = "kiss" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.can_i", tokens = { { kind = "literal", value = "can" }, { kind = "literal", value = "i" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.may_i", tokens = { { kind = "literal", value = "may" }, { kind = "literal", value = "i" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.give_me", tokens = { { kind = "literal", value = "give" }, { kind = "literal", value = "me" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "kiss" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.want_to", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "want" }, { kind = "literal", value = "to" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.come_here", tokens = { { kind = "literal", value = "come" }, { kind = "literal", value = "here" }, { kind = "literal", value = "and", optional = true }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "me" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.come_give", tokens = { { kind = "literal", value = "come" }, { kind = "literal", value = "here" }, { kind = "literal", value = "give" }, { kind = "literal", value = "me" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "kiss" }, optTail }, pri = 156 },
        { id = "pnc.social.kiss.let_me", tokens = { { kind = "literal", value = "let" }, { kind = "literal", value = "me" }, { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
    }
    for i = 1, #kissPhrases do
        local p = kissPhrases[i]
        registerPattern(p.id, p.tokens, kissEmit, 0.99, p.pri)
    end

    -- Exact high-confidence Hug phrases (priority 154-156)
    local hugEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_HUG",
        subject = "SOCIAL_HUG",
        topic = "relationship",
    }
    local hugPhrases = {
        { id = "pnc.social.hug.bare", tokens = { { kind = "literal", value = "hug" } }, pri = 154 },
        { id = "pnc.social.hug.me", tokens = { { kind = "literal", value = "hug" }, { kind = "literal", value = "me" }, optTail }, pri = 155 },
        { id = "pnc.social.hug.lets_apos", tokens = { { kind = "literal", value = "let's" }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.lets", tokens = { { kind = "literal", value = "let" }, { kind = "literal", value = "us" }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.lets_short", tokens = { { kind = "literal", value = "lets" }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.can_i", tokens = { { kind = "literal", value = "can" }, { kind = "literal", value = "i" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.may_i", tokens = { { kind = "literal", value = "may" }, { kind = "literal", value = "i" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.give_me", tokens = { { kind = "literal", value = "give" }, { kind = "literal", value = "me" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.need_a", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "need" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.want_a", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "want" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.come_here", tokens = { { kind = "literal", value = "come" }, { kind = "literal", value = "here" }, { kind = "literal", value = "and", optional = true }, { kind = "literal", value = "hug" }, { kind = "literal", value = "me" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.come_give", tokens = { { kind = "literal", value = "come" }, { kind = "literal", value = "here" }, { kind = "literal", value = "give" }, { kind = "literal", value = "me" }, { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "hug" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.let_me", tokens = { { kind = "literal", value = "let" }, { kind = "literal", value = "me" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "you" }, optTail }, pri = 156 },
        { id = "pnc.social.hug.love_hug", tokens = { { kind = "literal", value = "i" }, { kind = "literal", value = "love" }, { kind = "literal", value = "you" }, { kind = "literal", value = "hug" }, { kind = "literal", value = "me" }, optTail }, pri = 160 },
    }
    for i = 1, #hugPhrases do
        local p = hugPhrases[i]
        registerPattern(p.id, p.tokens, hugEmit, 0.99, p.pri)
    end
end
end

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_Social]
-- Social conversation-pattern registration hub.
--
-- Keep the public registration path stable; spokes own social families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog social module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog pattern module requires RegisterPattern")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_ConversationPatterns_Social_News"

function Internal.RegisterSocialSignals()
    Internal.RegisterRecruitmentRequestPatterns()
    Internal.RegisterWhatsUpConceptPattern()
    Internal.RegisterNewsSignals()
    Internal.RegisterContinuationSignals()
    Internal.RegisterSocialSpeechActs()
end
end


return Internal
