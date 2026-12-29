-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_Identity.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_Identity_Core]
-- Shared identity claim grammar and payload construction.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog or {}
local Internal = Catalog.Internal or {}
Catalog.Internal = Internal

local IDENTITY_TAIL_WORDS = {
    "now", "your", "turn", "btw", "nice", "to", "meet", "you",
    "please", "an",
}

-- Keep these words out of the open-ended identity capture so an unmatched
-- wellbeing or need utterance cannot become a name claim.
local IDENTITY_CAPTURE_STOP_WORDS = {
    "fine", "okay", "ok", "alright", "all", "right", "good", "well",
    "thanks", "thank", "sorry", "apologies", "hungry", "starving", "famished", "thirsty", "parched",
    "tired", "exhausted", "sleepy", "worn", "out", "really", "very", "so", "just",
    "scared", "afraid", "frightened", "worried", "stressed", "anxious", "nervous", "panicked",
    "angry", "mad", "upset", "frustrated", "irritated", "pissed", "sad", "lonely", "down",
    "friendly", "hurt", "injured", "bleeding", "bitten", "sick", "cold", "hot", "wet",
    "spooked", "terrified", "freaked", "freaking", "paranoid", "numb", "relieved", "hopeful",
    "burnt", "burned", "back", "here", "ready", "done", "lost", "stuck", "leaving",
    "fucking", "damn", "now", "your", "turn", "btw",
    "nice", "to", "meet", "you", "please", "an",
}

local function identityNameCapture()
    return {
        kind = "any_phrase",
        capture = "name",
        minTokens = 1,
        maxTokens = 2,
        stopWords = IDENTITY_CAPTURE_STOP_WORDS,
    }
end

local function appendIdentityTail(match)
    local index
    local word
    for index = 1, #IDENTITY_TAIL_WORDS do
        word = IDENTITY_TAIL_WORDS[index]
        -- Keep natural introductions bounded instead of making the name
        -- capture an arbitrary-English parser.
        match[#match + 1] = {
            kind = "literal",
            value = word,
            optional = true,
        }
    end
    return match
end

local function identityMatch(prefix, suffix)
    local match = {}
    local index
    for index = 1, #prefix do
        match[#match + 1] = {
            kind = "literal",
            value = prefix[index],
        }
    end
    match[#match + 1] = identityNameCapture()
    for index = 1, #(suffix or {}) do
        match[#match + 1] = {
            kind = "literal",
            value = suffix[index],
        }
    end
    return appendIdentityTail(match)
end

local function identityClaimEmit()
    return {
        intent = "INFORM",
        speechAct = "INFORM",
        subject = "IDENTITY",
        slots = {
            identityClaim = {
                claimType = "SELF_NAME",
                name = "$capture.name.text",
            },
        },
        socialContext = {
            directed = false,
            selfDirected = true,
            target = "SELF",
            identityClaim = true,
        },
    }
end

function Internal.RegisterIdentityPattern(
    patternID,
    prefix,
    suffix,
    confidence,
    priority
)
    local registerPattern = Internal.RegisterPattern
    if type(registerPattern) ~= "function" then
        error("semantic identity catalog requires RegisterPattern")
    end
    registerPattern(
        patternID,
        identityMatch(prefix, suffix),
        identityClaimEmit(),
        confidence,
        priority
    )
end
end

do -- [folded from PNC_SemanticCatalog_Identity_Aliases]
-- Alias-style identity claim pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog or {}
local Internal = Catalog.Internal or {}
Catalog.Internal = Internal

if type(Internal.RegisterIdentityPattern) ~= "function" then
    error("semantic identity aliases spoke requires identity core")
end

function Internal.RegisterIdentityAliasPatterns()
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_my_names",
        { "my", "name's" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_you_can_call_me",
        { "you", "can", "call", "me" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_i_go_by",
        { "i", "go", "by" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_i_am_called",
        { "i'm", "called" },
        nil,
        0.98,
        155
    )
end
end

do -- [folded from PNC_SemanticCatalog_Identity_Direct]
-- Direct identity claim pattern registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog or {}
local Internal = Catalog.Internal or {}
Catalog.Internal = Internal

if type(Internal.RegisterIdentityPattern) ~= "function" then
    error("semantic identity direct spoke requires identity core")
end

function Internal.RegisterIdentityDirectPatterns()
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_im",
        { "i'm" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_i_am",
        { "i", "am" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.self_name_im_plain",
        { "im" },
        nil,
        0.98,
        155
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.name_is_my_name",
        {},
        { "is", "my", "name" },
        0.97,
        154
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.my_name_is",
        { "my", "name", "is" },
        nil,
        0.97,
        154
    )
    Internal.RegisterIdentityPattern(
        "pnc.identity.call_me",
        { "call", "me" },
        nil,
        0.97,
        154
    )
end
end

do -- [folded from PNC_SemanticCatalog_Identity]
-- Identity claim registration hub.
--
-- Keep this public path stable; spokes own shared grammar construction,
-- direct name claims, and alias-style introductions.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog or {}
local Internal = Catalog.Internal or {}
Catalog.Internal = Internal


function Internal.RegisterIdentityPatterns()
    Internal.RegisterIdentityDirectPatterns()
    Internal.RegisterIdentityAliasPatterns()
end
end


return Internal
