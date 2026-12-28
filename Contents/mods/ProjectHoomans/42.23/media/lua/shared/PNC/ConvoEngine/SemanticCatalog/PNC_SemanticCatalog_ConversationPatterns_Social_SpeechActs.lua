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

    -- Free-text social affection requests (in-person Puppet Opera kiss/hug).
    local kissPhrases = {
        { id = "pnc.social.kiss.lets_apos", tokens = { "let's", "kiss" } },
        { id = "pnc.social.kiss.lets", tokens = { "let", "us", "kiss" } },
        { id = "pnc.social.kiss.lets_short", tokens = { "lets", "kiss" } },
        { id = "pnc.social.kiss.me", tokens = { "kiss", "me" } },
        { id = "pnc.social.kiss.can_i", tokens = { "can", "i", "kiss", "you" } },
        { id = "pnc.social.kiss.may_i", tokens = { "may", "i", "kiss", "you" } },
        { id = "pnc.social.kiss.give_me", tokens = { "give", "me", "a", "kiss" } },
        { id = "pnc.social.kiss.want_to", tokens = { "i", "want", "to", "kiss", "you" } },
        { id = "pnc.social.kiss.come_here", tokens = { "come", "here", "and", "kiss", "me" } },
        { id = "pnc.social.kiss.let_me", tokens = { "let", "me", "kiss", "you" } },
    }
    for i = 1, #kissPhrases do
        local p = kissPhrases[i]
        registerPattern(
            p.id,
            p.tokens,
            {
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_KISS",
                subject = "SOCIAL_KISS",
                topic = "relationship",
            },
            0.96,
            82
        )
    end

    local hugPhrases = {
        { id = "pnc.social.hug.lets_apos", tokens = { "let's", "hug" } },
        { id = "pnc.social.hug.lets", tokens = { "let", "us", "hug" } },
        { id = "pnc.social.hug.lets_short", tokens = { "lets", "hug" } },
        { id = "pnc.social.hug.me", tokens = { "hug", "me" } },
        { id = "pnc.social.hug.can_i", tokens = { "can", "i", "hug", "you" } },
        { id = "pnc.social.hug.give_me", tokens = { "give", "me", "a", "hug" } },
        { id = "pnc.social.hug.need_a", tokens = { "i", "need", "a", "hug" } },
        { id = "pnc.social.hug.want_a", tokens = { "i", "want", "a", "hug" } },
        { id = "pnc.social.hug.come_here", tokens = { "come", "here", "and", "hug", "me" } },
        { id = "pnc.social.hug.let_me", tokens = { "let", "me", "hug", "you" } },
    }
    for i = 1, #hugPhrases do
        local p = hugPhrases[i]
        registerPattern(
            p.id,
            p.tokens,
            {
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_HUG",
                subject = "SOCIAL_HUG",
                topic = "relationship",
            },
            0.96,
            82
        )
    end
end

return Internal
