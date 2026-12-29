-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_CommandPatterns_Basic.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Camp_Core]
-- Shared camp command pattern construction.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog camp core requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog camp core requires RegisterPattern")
end

local CAMP_COMMAND_PREFIX = {
    { kind = "literal", value = "okay", optional = true },
    { kind = "literal", value = "ok", optional = true },
    { kind = "literal", value = "alright", optional = true },
    { kind = "literal", value = "let's", optional = true },
    { kind = "literal", value = "lets", optional = true },
    { kind = "literal", value = "let", optional = true },
    { kind = "literal", value = "us", optional = true },
    { kind = "literal", value = "we", optional = true },
    { kind = "literal", value = "should", optional = true },
    { kind = "literal", value = "can", optional = true },
    { kind = "literal", value = "make", optional = true },
    { kind = "literal", value = "set", optional = true },
    { kind = "literal", value = "up", optional = true },
}

function Internal.BuildCampCommandMatch(tail)
    local match = {}
    local prefixIndex
    local tailIndex
    local prefixEntry
    for prefixIndex = 1, #CAMP_COMMAND_PREFIX do
        prefixEntry = CAMP_COMMAND_PREFIX[prefixIndex]
        match[#match + 1] = {
            kind = prefixEntry.kind,
            value = prefixEntry.value,
            optional = prefixEntry.optional,
        }
    end
    for tailIndex = 1, #tail do
        match[#match + 1] = tail[tailIndex]
    end
    return match
end

function Internal.RegisterCampPattern(
    patternID,
    tail,
    target,
    confidence,
    priority,
    options
)
    local match = Internal.BuildCampCommandMatch(tail)
    local payload = {
        intent = "REQUEST",
        speechAct = "REQUEST",
        action = "CAMP",
        target = target,
    }
    if options == nil then
        registerPattern(patternID, match, payload, confidence, priority)
        return
    end
    registerPattern(patternID, match, payload, confidence, priority, options)
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Camp_Campfire]
-- Campfire command pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog campfire spoke requires Catalog.Internal")
end

if type(Internal.RegisterCampPattern) ~= "function" then
    error("semantic catalog campfire spoke requires camp core")
end

function Internal.RegisterCampfireCommand()
    Internal.RegisterCampPattern(
        "pnc.command.camp_campfire",
        {
            { kind = "concept", id = "CAMP" },
            { kind = "concept", id = "CAMP_PREP" },
            { kind = "literal", value = "the", optional = true },
            { kind = "concept", id = "CAMPFIRE" },
        },
        {
            kind = "camp_site",
            scope = "campfire",
            concept = "CAMPFIRE",
            text = "campfire",
        },
        0.97,
        150
    )
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Camp_Here]
-- Local “here” camp command pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog camp here spoke requires Catalog.Internal")
end

if type(Internal.RegisterCampPattern) ~= "function" then
    error("semantic catalog camp here spoke requires camp core")
end

function Internal.RegisterCampHereCommands()
    Internal.RegisterCampPattern(
        "pnc.command.camp_here",
        {
            { kind = "concept", id = "CAMP" },
            { kind = "concept", id = "CAMP_PREP", optional = true },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "here", optional = true },
            { kind = "literal", value = "now", optional = true },
        },
        {
            kind = "camp_site",
            scope = "here",
        },
        0.96,
        160
    )
    Internal.RegisterCampPattern(
        "pnc.command.camp_here_place",
        {
            { kind = "concept", id = "CAMP" },
            { kind = "concept", id = "CAMP_PREP", optional = true },
            { kind = "literal", value = "the", optional = true },
            { kind = "literal", value = "this" },
            { kind = "literal", value = "place" },
            { kind = "literal", value = "now", optional = true },
        },
        {
            kind = "camp_site",
            scope = "here",
        },
        0.96,
        160
    )
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Camp_Room]
-- Room-targeted camp command pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog camp room spoke requires Catalog.Internal")
end

if type(Internal.RegisterCampPattern) ~= "function" then
    error("semantic catalog camp room spoke requires camp core")
end

function Internal.RegisterCampRoomCommand()
    Internal.RegisterCampPattern(
        "pnc.command.camp_room",
        {
            { kind = "concept", id = "CAMP" },
            { kind = "concept", id = "CAMP_PREP" },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "room",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "please", "now" },
            },
        },
        {
            kind = "camp_site",
            scope = "room",
            roomQuery = "$capture.room",
            roomType = "$capture.room.concept",
            text = "$capture.room.text",
            unresolved = "$capture.room.unresolved",
        },
        0.95,
        140,
        { allowFuzzyCapture = true }
    )
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Camp]
-- Camp command registration hub.
--
-- Keep this public path stable; spokes own shared construction and camp
-- command families while preserving the original registration order.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog command spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog command spoke requires RegisterPattern")
end


function Internal.RegisterCampCommands()
    Internal.RegisterCampfireCommand()
    Internal.RegisterCampRoomCommand()
    Internal.RegisterCampHereCommands()
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_FollowStop]
-- Follow and stop command pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog command spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog command spoke requires RegisterPattern")
end

function Internal.RegisterFollowStopCommands()
    registerPattern(
        "pnc.command.follow",
        { "@FOLLOW" },
        { intent = "REQUEST", speechAct = "REQUEST", action = "FOLLOW" },
        0.96,
        100
    )
    registerPattern(
        "pnc.command.stop",
        { "@STOP" },
        { intent = "REQUEST", speechAct = "REQUEST", action = "STOP" },
        0.96,
        100
    )
    registerPattern(
        "pnc.command.stop_following",
        {
            { kind = "literal", value = "please", optional = true },
            { kind = "concept", id = "STOP" },
            {
                kind = "concept",
                id = "FOLLOW",
                verbForms = { "PROGRESSIVE" },
            },
            { kind = "literal", value = "me", optional = true },
        },
        { intent = "REQUEST", speechAct = "REQUEST", action = "STOP" },
        0.97,
        125
    )
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic_Wait]
-- Wait command pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog command spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog command spoke requires RegisterPattern")
end

function Internal.RegisterWaitCommands()
    registerPattern(
        "pnc.command.wait",
        { "@WAIT" },
        { intent = "REQUEST", speechAct = "REQUEST", action = "STAY" },
        0.96,
        100
    )
    registerPattern(
        "pnc.command.wait_at_reference",
        {
            { kind = "concept", id = "WAIT" },
            { kind = "literal", value = "there" },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "WAIT_AT",
            target = { reference = "THAT" },
        },
        0.96,
        135
    )
    registerPattern(
        "pnc.command.wait_at",
        {
            { kind = "concept", id = "WAIT" },
            { kind = "literal", value = "at" },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "target",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "please", "now" },
            },
        },
        {
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "WAIT_AT",
            target = "$capture.target",
        },
        0.94,
        130
    )
end
end

do -- [folded from PNC_SemanticCatalog_CommandPatterns_Basic]
-- Follow, stop, wait, and camp command registration hub.
--
-- Keep this public path stable; spokes own command families.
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


function Internal.RegisterBasicCommands()
    Internal.RegisterFollowStopCommands()
    Internal.RegisterWaitCommands()
    Internal.RegisterCampCommands()
end
end


return Internal
