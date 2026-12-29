-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_RequestPatterns.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_RequestPatterns_Quest]
-- Quest-supply status, acceptance, and turn-in request patterns.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog pattern module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog pattern module requires RegisterPattern")
end

function Internal.RegisterQuestRequests()
    registerPattern(
        "pnc.quest.accept.supplies",
        {
            { kind = "literal", value = "yes" },
            { kind = "literal", value = "i", optional = true },
            { kind = "literal", value = "will", optional = true },
            { kind = "literal", value = "help" },
            { kind = "literal", value = "with", optional = true },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "supplies" },
        },
        { intent = "ACCEPT", speechAct = "ACCEPT", action = "QUEST_ACCEPT" },
        0.97,
        180
    )

    registerPattern(
        "pnc.quest.accept.supplies.sure",
        {
            { kind = "literal", value = "sure" },
            { kind = "literal", value = "i", optional = true },
            { kind = "literal", value = "can", optional = true },
            { kind = "literal", value = "help" },
            { kind = "literal", value = "with", optional = true },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "supplies" },
        },
        { intent = "ACCEPT", speechAct = "ACCEPT", action = "QUEST_ACCEPT" },
        0.97,
        181
    )

    registerPattern(
        "pnc.quest.status.supplies",
        {
            { kind = "literal", value = "is" },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "clinic", optional = true },
            { kind = "literal", value = "supplies", optional = true },
            { kind = "literal", value = "quest", optional = true },
            { kind = "literal", value = "done" },
        },
        { intent = "QUESTION", speechAct = "QUESTION", action = "QUEST_STATUS" },
        0.97,
        182
    )

    registerPattern(
        "pnc.quest.status.supplies.finished",
        {
            { kind = "literal", value = "did" },
            { kind = "literal", value = "we" },
            { kind = "literal", value = "finish" },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "supplies", optional = true },
        },
        { intent = "QUESTION", speechAct = "QUESTION", action = "QUEST_STATUS" },
        0.97,
        183
    )

    registerPattern(
        "pnc.quest.turn_in.supplies",
        {
            { kind = "literal", value = "i" },
            { kind = "literal", value = "want" },
            { kind = "literal", value = "to" },
            { kind = "literal", value = "turn" },
            { kind = "literal", value = "in" },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "supplies", optional = true },
        },
        { intent = "REQUEST", speechAct = "REQUEST", action = "QUEST_TURN_IN" },
        0.97,
        184
    )
end
end

do -- [folded from PNC_SemanticCatalog_RequestPatterns_World]
-- World-directed fetch and help request patterns.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog pattern module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog pattern module requires RegisterPattern")
end

function Internal.RegisterWorldRequests()
    registerPattern(
        "pnc.request.fetch_to",
        {
            { kind = "concept", id = "FETCH" },
            { kind = "literal", value = "me", optional = true },
            { kind = "literal", value = "some", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "to" },
            },
            { kind = "literal", value = "to" },
            {
                kind = "any_phrase",
                capture = "target",
                minTokens = 1,
                maxTokens = 4,
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FETCH",
            object = "$capture.object",
            target = "$capture.target",
        },
        0.91,
        105
    )

    registerPattern(
        "pnc.request.fetch_from",
        {
            { kind = "concept", id = "FETCH" },
            { kind = "literal", value = "me", optional = true },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "from", "to", "please", "now" },
            },
            { kind = "literal", value = "from" },
            {
                kind = "any_phrase",
                capture = "source",
                minTokens = 1,
                maxTokens = 4,
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "FETCH",
            object = "$capture.object",
            source = "$capture.source",
        },
        0.92,
        106
    )

    registerPattern(
        "pnc.request.help",
        {
            { kind = "literal", value = "can", optional = true },
            { kind = "literal", value = "you", optional = true },
            { kind = "concept", id = "HELP" },
            { kind = "literal", value = "me", optional = true },
            {
                kind = "any_phrase",
                capture = "target",
                optional = true,
                minTokens = 1,
                maxTokens = 4,
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "HELP",
            target = "$capture.target",
        },
        0.90,
        90
    )

    -- Quest operations use explicit utterances so a bare social "yes" or a
    -- generic question cannot mutate quest state. The action-aware policy
    -- routes these frames through the same generated flow/dispatcher seam.
end
end

do -- [folded from PNC_SemanticCatalog_RequestPatterns]
-- Explicit item assistance request registration hub.
--
-- Keep this public path stable; spokes own request families only.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog pattern module requires RegisterPattern")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_RequestPatterns_Basic"

function Internal.RegisterRequests()
    Internal.RegisterBasicRequests()
    Internal.RegisterWorldRequests()
    Internal.RegisterQuestRequests()
end
end


return Internal
