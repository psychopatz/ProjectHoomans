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

    -- Free-text social affection requests (compositional Hug / Kiss / Forehead Kiss).
    local optTail = { kind = "any_phrase", minTokens = 1, maxTokens = 5, allowVerbForms = true, optional = true }
    local optLead = { kind = "any_phrase", minTokens = 1, maxTokens = 5, allowVerbForms = true, optional = true }

    local foreheadKissEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS_FOREHEAD",
        subject = "SOCIAL_KISS_FOREHEAD",
        topic = "relationship",
    }
    local foreheadPhrases = {
        { id = "pnc.social.fkiss.bare", tokens = { { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.give", tokens = { optLead, { kind = "literal", value = "forehead" }, { kind = "literal", value = "kiss" }, optTail } },
        { id = "pnc.social.fkiss.my", tokens = { optLead, { kind = "literal", value = "kiss" }, { kind = "literal", value = "my" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.your", tokens = { optLead, { kind = "literal", value = "kiss" }, { kind = "literal", value = "your" }, { kind = "literal", value = "forehead" }, optTail } },
        { id = "pnc.social.fkiss.on", tokens = { optLead, { kind = "literal", value = "kiss" }, { kind = "literal", value = "on" }, { kind = "literal", value = "the" }, { kind = "literal", value = "forehead" }, optTail } },
    }
    for i = 1, #foreheadPhrases do
        registerPattern(foreheadPhrases[i].id, foreheadPhrases[i].tokens, foreheadKissEmit, 0.98, 152)
    end

    local kissAndHugEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS",
        subject = "SOCIAL_KISS",
        topic = "relationship",
        extensions = { multiAffection = true, secondaryAction = "SOCIAL_HUG" },
    }
    registerPattern("pnc.social.kiss_and_hug", {
        optLead,
        { kind = "literal", value = "kiss" },
        { kind = "literal", value = "and" },
        { kind = "literal", value = "hug" },
        optTail,
    }, kissAndHugEmit, 0.98, 150)
    registerPattern("pnc.social.hug_and_kiss", {
        optLead,
        { kind = "literal", value = "hug" },
        { kind = "literal", value = "and" },
        { kind = "literal", value = "kiss" },
        optTail,
    }, kissAndHugEmit, 0.98, 150)

    local kissEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_KISS",
        subject = "SOCIAL_KISS",
        topic = "relationship",
    }
    local kissPhrases = {
        { id = "pnc.social.kiss.bare", tokens = { { kind = "literal", value = "kiss" } }, pri = 145 },
        { id = "pnc.social.kiss.lets_apos", tokens = { optLead, { kind = "literal", value = "let's" }, { kind = "literal", value = "kiss" }, optTail }, pri = 148 },
        { id = "pnc.social.kiss.lets", tokens = { optLead, { kind = "literal", value = "let" }, { kind = "literal", value = "us" }, { kind = "literal", value = "kiss" }, optTail }, pri = 148 },
        { id = "pnc.social.kiss.lets_short", tokens = { optLead, { kind = "literal", value = "lets" }, { kind = "literal", value = "kiss" }, optTail }, pri = 148 },
        { id = "pnc.social.kiss.me", tokens = { optLead, { kind = "literal", value = "kiss" }, { kind = "literal", value = "me" }, optTail }, pri = 148 },
        { id = "pnc.social.kiss.you", tokens = { optLead, { kind = "literal", value = "kiss" }, { kind = "literal", value = "you" }, optTail }, pri = 147 },
        { id = "pnc.social.kiss.a_kiss", tokens = { optLead, { kind = "literal", value = "a" }, { kind = "literal", value = "kiss" }, optTail }, pri = 146 },
    }
    for i = 1, #kissPhrases do
        local p = kissPhrases[i]
        registerPattern(p.id, p.tokens, kissEmit, 0.97, p.pri)
    end

    local hugEmit = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "SOCIAL_HUG",
        subject = "SOCIAL_HUG",
        topic = "relationship",
    }
    local hugPhrases = {
        { id = "pnc.social.hug.bare", tokens = { { kind = "literal", value = "hug" } }, pri = 145 },
        { id = "pnc.social.hug.lets_apos", tokens = { optLead, { kind = "literal", value = "let's" }, { kind = "literal", value = "hug" }, optTail }, pri = 148 },
        { id = "pnc.social.hug.lets", tokens = { optLead, { kind = "literal", value = "let" }, { kind = "literal", value = "us" }, { kind = "literal", value = "hug" }, optTail }, pri = 148 },
        { id = "pnc.social.hug.lets_short", tokens = { optLead, { kind = "literal", value = "lets" }, { kind = "literal", value = "hug" }, optTail }, pri = 148 },
        { id = "pnc.social.hug.me", tokens = { optLead, { kind = "literal", value = "hug" }, { kind = "literal", value = "me" }, optTail }, pri = 148 },
        { id = "pnc.social.hug.you", tokens = { optLead, { kind = "literal", value = "hug" }, { kind = "literal", value = "you" }, optTail }, pri = 147 },
        { id = "pnc.social.hug.a_hug", tokens = { optLead, { kind = "literal", value = "a" }, { kind = "literal", value = "hug" }, optTail }, pri = 146 },
    }
    for i = 1, #hugPhrases do
        local p = hugPhrases[i]
        registerPattern(p.id, p.tokens, hugEmit, 0.97, p.pri)
    end
end

return Internal
