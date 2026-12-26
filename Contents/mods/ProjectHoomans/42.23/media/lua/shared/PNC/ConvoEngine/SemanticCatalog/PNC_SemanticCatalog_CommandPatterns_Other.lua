-- Negated and take command pattern registration.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog command module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog command module requires RegisterPattern")
end

function Internal.RegisterOtherCommands()
    registerPattern(
        "pnc.command.negated_go",
        {
            { kind = "literal", value = "don't" },
            { kind = "concept", id = "GO" },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GO",
            modifiers = { negated = true },
        },
        0.95,
        120
    )

    registerPattern(
        "pnc.command.negated_take",
        {
            { kind = "literal", value = "don't" },
            { kind = "concept", id = "TAKE" },
            {
                kind = "any_phrase",
                capture = "object",
                optional = true,
                minTokens = 1,
                maxTokens = 4,
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "TAKE",
            modifiers = { negated = true },
            object = "$capture.object",
        },
        0.90,
        120
    )

    -- A prohibition on following has a direct, existing game action: stop.
    registerPattern(
        "pnc.command.stop_negated_follow",
        {
            { kind = "literal", value = "please", optional = true },
            { kind = "literal", value = "don't" },
            { kind = "concept", id = "FOLLOW" },
        },
        { intent = "REQUEST", speechAct = "REQUEST", action = "STOP" },
        0.97,
        126
    )

    registerPattern(
        "pnc.command.stop_do_not_follow",
        {
            { kind = "literal", value = "please", optional = true },
            { kind = "literal", value = "do" },
            { kind = "literal", value = "not" },
            { kind = "concept", id = "FOLLOW" },
        },
        { intent = "REQUEST", speechAct = "REQUEST", action = "STOP" },
        0.97,
        126
    )

    -- Weapon-safety commands must map strictly to HOLD_FIRE and never collide
    -- with STAY via fuzzy or negated-verb fallback.
    for _, spec in ipairs({
        { id = "dont_shoot", words = { "don't", "shoot" } },
        { id = "do_not_shoot", words = { "do", "not", "shoot" } },
        { id = "dont_fire", words = { "don't", "fire" } },
        { id = "do_not_fire", words = { "do", "not", "fire" } },
        { id = "stop_shooting", words = { "stop", "shooting" } },
        { id = "hold_fire", words = { "hold", "fire" } },
        { id = "hold_your_fire", words = { "hold", "your", "fire" } },
        { id = "cease_fire", words = { "cease", "fire" } },
    }) do
        local match = { { kind = "literal", value = "please", optional = true } }
        for i = 1, #spec.words do
            match[#match + 1] = { kind = "literal", value = spec.words[i] }
        end
        registerPattern(
            "pnc.command.hold_fire_" .. spec.id,
            match,
            { intent = "REQUEST", speechAct = "REQUEST", action = "HOLD_FIRE" },
            0.98,
            130
        )
    end

    registerPattern(
        "pnc.command.take",
        {
            { kind = "concept", id = "TAKE" },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "TAKE",
            object = "$capture.object",
        },
        0.90,
        100
    )
end

return Internal
