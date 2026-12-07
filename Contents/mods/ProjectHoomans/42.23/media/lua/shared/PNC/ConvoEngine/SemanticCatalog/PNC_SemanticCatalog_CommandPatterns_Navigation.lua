-- Navigation command pattern registration.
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

function Internal.RegisterNavigationCommands()
    registerPattern(
        "pnc.command.go_home",
        {
            { kind = "concept", id = "GO" },
            { kind = "concept", id = "HOME", capture = "destination" },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GO",
            destination = "$capture.destination",
        },
        0.96,
        110
    )

    local prepConcepts = { "CAMP_PREP", "STORAGE_PREP" }
    local destConcepts = { "BASE_STORAGE", "ROOM_STORAGE", "HOME" }
    for _, prepId in ipairs(prepConcepts) do
        for _, destId in ipairs(destConcepts) do
            local suffix = string.lower(prepId) .. "_" .. string.lower(destId)
            registerPattern(
                "pnc.command.deposit_storage_return_" .. suffix,
                {
                    { kind = "literal", value = "please", optional = true },
                    { kind = "concept", id = "DEPOSIT_VERB" },
                    { kind = "concept", id = "LOOT_NOUN", optional = true },
                    { kind = "concept", id = prepId },
                    { kind = "literal", value = "the", optional = true },
                    { kind = "concept", id = destId },
                    { kind = "concept", id = "RETURN_AFTER" },
                },
                {
                    intent = "REQUEST",
                    speechAct = "REQUEST",
                    action = "DEPOSIT_STORAGE_RETURN",
                },
                0.96,
                118
            )
            registerPattern(
                "pnc.command.deposit_storage_" .. suffix,
                {
                    { kind = "literal", value = "please", optional = true },
                    { kind = "concept", id = "DEPOSIT_VERB" },
                    { kind = "concept", id = "LOOT_NOUN", optional = true },
                    { kind = "concept", id = prepId },
                    { kind = "literal", value = "the", optional = true },
                    { kind = "concept", id = destId },
                },
                {
                    intent = "REQUEST",
                    speechAct = "REQUEST",
                    action = "DEPOSIT_STORAGE",
                },
                0.96,
                116
            )
        end
    end

    -- Natural carry verbs ("bring your loot back to base", "take your haul back to storage")
    -- Require explicit LOOT_NOUN + destination so FETCH ("bring me food") / TAKE ("take that") stay unambiguous.
    local carryVerbConcepts = { "FETCH", "TAKE" }
    for _, verbId in ipairs(carryVerbConcepts) do
        local vTag = string.lower(verbId)
        for _, prepId in ipairs(prepConcepts) do
            for _, destId in ipairs(destConcepts) do
                local suffix = vTag .. "_" .. string.lower(prepId) .. "_" .. string.lower(destId)
                registerPattern(
                    "pnc.command.deposit_storage_return_carry_" .. suffix,
                    {
                        { kind = "literal", value = "please", optional = true },
                        { kind = "concept", id = verbId },
                        { kind = "concept", id = "LOOT_NOUN" },
                        { kind = "concept", id = prepId },
                        { kind = "literal", value = "the", optional = true },
                        { kind = "concept", id = destId },
                        { kind = "concept", id = "RETURN_AFTER" },
                    },
                    {
                        intent = "REQUEST",
                        speechAct = "REQUEST",
                        action = "DEPOSIT_STORAGE_RETURN",
                    },
                    0.96,
                    119
                )
                registerPattern(
                    "pnc.command.deposit_storage_carry_" .. suffix,
                    {
                        { kind = "literal", value = "please", optional = true },
                        { kind = "concept", id = verbId },
                        { kind = "concept", id = "LOOT_NOUN" },
                        { kind = "concept", id = prepId },
                        { kind = "literal", value = "the", optional = true },
                        { kind = "concept", id = destId },
                    },
                    {
                        intent = "REQUEST",
                        speechAct = "REQUEST",
                        action = "DEPOSIT_STORAGE",
                    },
                    0.96,
                    117
                )
            end
        end
    end

    registerPattern(
        "pnc.command.deposit_storage_return_short",
        {
            { kind = "literal", value = "please", optional = true },
            { kind = "concept", id = "DEPOSIT_VERB" },
            { kind = "concept", id = "LOOT_NOUN", optional = true },
            { kind = "concept", id = "RETURN_AFTER" },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "DEPOSIT_STORAGE_RETURN",
        },
        0.96,
        117
    )

    registerPattern(
        "pnc.command.deposit_storage_short",
        {
            { kind = "literal", value = "please", optional = true },
            { kind = "literal", value = "deposit" },
            { kind = "concept", id = "LOOT_NOUN", optional = true },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "DEPOSIT_STORAGE",
        },
        0.95,
        114
    )

    registerPattern(
        "pnc.command.go",
        { "@GO" },
        { intent = "REQUEST", speechAct = "REQUEST", action = "GO" },
        0.88,
        90
    )
end

return Internal
