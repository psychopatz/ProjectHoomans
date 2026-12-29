-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_ConversationPatterns_SelfState.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_SelfState_Core]
-- Shared self-state registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog self-state spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog self-state spoke requires RegisterPattern")
end

Internal.SelfStatePrefixes = {
    { id = "im", tokens = { "i'm" } },
    { id = "i_am", tokens = { "i", "am" } },
    { id = "im_plain", tokens = { "im" } },
}
Internal.SelfWellbeingStatuses = {
    { id = "fine", phrase = "fine", value = "fine", thankYou = true },
    { id = "okay", phrase = "okay", value = "okay", thankYou = true },
    { id = "ok", phrase = "ok", value = "okay", thankYou = true },
    { id = "alright", phrase = "alright", value = "alright" },
    { id = "all_right", phrase = "all right", value = "all right" },
    { id = "good", phrase = "good", value = "good" },
}

function Internal.BuildSelfStateSocialContext()
    return {
        directed = false,
        selfDirected = true,
        target = "SELF",
    }
end
end

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_SelfState_Needs]
-- Need self-state registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog self-state spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog self-state spoke requires RegisterPattern")
end

local SELF_STATE_PREFIXES = Internal.SelfStatePrefixes
if type(SELF_STATE_PREFIXES) ~= "table" then
    error("semantic catalog self-state needs require prefix definitions")
end

local SELF_STATE_INTENSIFIERS = {
    "really",
    "very",
    "so",
    "fucking",
    "damn",
}

local function selfStateEmit(subject)
    return {
        intent = "INFORM",
        speechAct = "INFORM",
        subject = subject,
        slots = {
            state = {
                type = subject,
                value = "$capture.state.text",
            },
        },
        socialContext = Internal.BuildSelfStateSocialContext(),
    }
end

local function prefixMatch(prefix)
    local match = {}
    for tokenIndex = 1, #prefix.tokens do
        match[#match + 1] = {
            kind = "literal",
            value = prefix.tokens[tokenIndex],
        }
    end
    return match
end

local function appendState(match, subject)
    match[#match + 1] = {
        kind = "concept",
        id = subject,
        capture = "state",
    }
    return match
end

local function registerSelfNeedPatterns(subject)
    for prefixIndex = 1, #SELF_STATE_PREFIXES do
        local prefix = SELF_STATE_PREFIXES[prefixIndex]
        local patternID = "pnc.state.self_" .. string.lower(subject)
            .. "_" .. prefix.id

        registerPattern(
            patternID,
            appendState(prefixMatch(prefix), subject),
            selfStateEmit(subject),
            0.99,
            180
        )

        for intensifierIndex = 1, #SELF_STATE_INTENSIFIERS do
            local intensifier = SELF_STATE_INTENSIFIERS[intensifierIndex]
            local match = prefixMatch(prefix)
            match[#match + 1] = {
                kind = "literal",
                value = intensifier,
            }
            appendState(match, subject)
            registerPattern(
                patternID .. "_intensifier_" .. intensifier,
                match,
                selfStateEmit(subject),
                0.98,
                181
            )
        end
    end
end

function Internal.RegisterSelfNeedPatterns()
    registerSelfNeedPatterns("HUNGER")
    registerSelfNeedPatterns("THIRST")
    registerSelfNeedPatterns("FATIGUE")
end
end

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_SelfState_Reciprocal]
-- Reciprocal self-state registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog self-state spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog self-state spoke requires RegisterPattern")
end

function Internal.RegisterSelfReciprocalPatterns()
    local reciprocalPatterns = {
        {
            id = "pnc.question.wellbeing_reciprocal_how_about_you",
            match = {
                { kind = "literal", value = "how" },
                { kind = "literal", value = "about" },
                { kind = "literal", value = "you" },
            },
        },
        {
            id = "pnc.question.wellbeing_reciprocal_what_about_yourself",
            match = {
                { kind = "literal", value = "what" },
                { kind = "literal", value = "about" },
                { kind = "literal", value = "yourself" },
            },
        },
    }
    local reciprocalIndex
    local reciprocal
    for reciprocalIndex = 1, #reciprocalPatterns do
        reciprocal = reciprocalPatterns[reciprocalIndex]
        registerPattern(
            reciprocal.id,
            reciprocal.match,
            {
                intent = "QUESTION",
                speechAct = "QUESTION",
                subject = "WELLBEING_RECIPROCAL",
                target = "SELF",
                socialContext = {
                    directed = true,
                    informationalQuestion = true,
                    target = "SELF",
                    reciprocal = true,
                },
                extensions = {
                    dialogueFollowUp = "WELLBEING",
                    topic = "wellbeing",
                    reciprocal = true,
                },
            },
            0.99,
            191
        )
    end
end
end

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_SelfState_Wellbeing]
-- Wellbeing self-state registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog self-state spoke requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog self-state spoke requires RegisterPattern")
end

local SELF_STATE_PREFIXES = Internal.SelfStatePrefixes
local SELF_WELLBEING_STATUSES = Internal.SelfWellbeingStatuses
if type(SELF_STATE_PREFIXES) ~= "table" or type(SELF_WELLBEING_STATUSES) ~= "table" then
    error("semantic catalog self-state wellbeing requires shared definitions")
end

local function registerSelfWellbeingPattern(prefix, status, thankYou)
    local thankYouText = thankYou
    if thankYou == true then
        thankYouText = "thank you"
    end
    local match = {}
    local tokenIndex
    for tokenIndex = 1, #prefix.tokens do
        match[#match + 1] = {
            kind = "literal",
            value = prefix.tokens[tokenIndex],
        }
    end
    match[#match + 1] = {
        kind = "literal",
        value = status.phrase,
    }
    if thankYouText then
        -- These exact suffixes keep the whole response anchored without
        -- stealing a standalone THANK utterance.
        match[#match + 1] = {
            kind = "literal",
            value = thankYouText,
        }
    end
    registerPattern(
        "pnc.state.self_wellbeing_" .. prefix.id .. "_" .. status.id
            .. (thankYouText and "_" .. string.gsub(thankYouText, " ", "_") or ""),
        match,
        {
            intent = "INFORM",
            speechAct = "INFORM",
            subject = "WELLBEING",
            slots = {
                state = {
                    type = "WELLBEING",
                    value = status.value,
                },
            },
            socialContext = Internal.BuildSelfStateSocialContext(),
        },
        0.99,
        190
    )
end

function Internal.RegisterSelfWellbeingPatterns()
    local prefixIndex
    local statusIndex
    local prefix
    local status
    for prefixIndex = 1, #SELF_STATE_PREFIXES do
        prefix = SELF_STATE_PREFIXES[prefixIndex]
        for statusIndex = 1, #SELF_WELLBEING_STATUSES do
            status = SELF_WELLBEING_STATUSES[statusIndex]
            registerSelfWellbeingPattern(prefix, status, false)
            if status.thankYou == true then
                registerSelfWellbeingPattern(prefix, status, "thank you")
                registerSelfWellbeingPattern(prefix, status, "thanks")
            end
        end
    end
end
end

do -- [folded from PNC_SemanticCatalog_ConversationPatterns_SelfState]
-- First-person wellbeing and need-state registration hub.
--
-- Keep this public path stable; spokes own needs, wellbeing, and reciprocal questions.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog self-state module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog self-state module requires RegisterPattern")
end


function Internal.RegisterSelfStatePatterns()
    Internal.RegisterSelfNeedPatterns()
    Internal.RegisterSelfWellbeingPatterns()
    Internal.RegisterSelfReciprocalPatterns()
end
end


return Internal
