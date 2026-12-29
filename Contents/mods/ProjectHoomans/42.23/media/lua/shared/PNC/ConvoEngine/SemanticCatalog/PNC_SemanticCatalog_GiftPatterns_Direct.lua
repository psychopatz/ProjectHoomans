-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_GiftPatterns_Direct.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Direct_Core]
-- Shared direct gift-offer match and payload construction.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog direct gift core requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog direct gift core requires RegisterPattern")
end

local function objectCapture()
    return {
        kind = "any_phrase",
        capture = "object",
        minTokens = 1,
        maxTokens = 4,
        stopWords = { "from", "out", "as", "for", "please", "now" },
    }
end

local function addressCapture()
    return {
        kind = "any_phrase",
        capture = "address",
        optional = true,
        minTokens = 1,
        maxTokens = 2,
        stopWords = { "please", "now" },
    }
end

local function appendEntry(match, entry)
    match[#match + 1] = {
        kind = entry.kind,
        id = entry.id,
        value = entry.value,
        optional = entry.optional,
    }
end

local function giftOfferEmit()
    return {
        intent = "OFFER",
        speechAct = "OFFER",
        action = "GIFT",
        subject = "ITEM",
        object = {
            category = "$capture.object.category",
            concept = "$capture.object.concept",
            text = "$capture.object.text",
            value = "$capture.object.value",
            unresolved = "$capture.object.unresolved",
            reference = "$capture.object.reference",
            quantity = "SOME",
        },
        extensions = {
            giftOffer = { mode = "candidate", channel = "semantic" },
        },
    }
end

function Internal.RegisterDirectGiftPattern(
    patternID,
    prefix,
    forOptional,
    confidence,
    priority
)
    local match = {}
    local prefixIndex
    for prefixIndex = 1, #prefix do
        appendEntry(match, prefix[prefixIndex])
    end
    match[#match + 1] = objectCapture()
    local forEntry = {
        kind = "literal",
        value = "for",
    }
    if forOptional then
        forEntry.optional = true
    end
    match[#match + 1] = forEntry
    match[#match + 1] = {
        kind = "literal",
        value = "you",
        optional = true,
    }
    match[#match + 1] = addressCapture()
    registerPattern(
        patternID,
        match,
        giftOfferEmit(),
        confidence,
        priority,
        { allowFuzzyCapture = true }
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Direct_Have]
-- Possession-based direct gift-offer registration.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog direct gift have spoke requires Catalog.Internal")
end

if type(Internal.RegisterDirectGiftPattern) ~= "function" then
    error("semantic catalog direct gift have spoke requires direct gift core")
end

function Internal.RegisterDirectGiftHaveOffer()
    Internal.RegisterDirectGiftPattern(
        "pnc.social.gift_have",
        {
            { kind = "literal", value = "i", optional = true },
            { kind = "concept", id = "HAVE" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
        },
        false,
        0.95,
        148
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Direct_Here]
-- “Here's” and “here is” direct gift-offer registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog direct gift here spoke requires Catalog.Internal")
end

if type(Internal.RegisterDirectGiftPattern) ~= "function" then
    error("semantic catalog direct gift here spoke requires direct gift core")
end

function Internal.RegisterDirectGiftHereOffers()
    Internal.RegisterDirectGiftPattern(
        "pnc.social.gift_here",
        {
            { kind = "literal", value = "here's" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
        },
        true,
        0.95,
        147
    )
    Internal.RegisterDirectGiftPattern(
        "pnc.social.gift_here_is",
        {
            { kind = "literal", value = "here" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
        },
        true,
        0.95,
        146
    )
    Internal.RegisterDirectGiftPattern(
        "pnc.social.gift_take_this",
        {
            { kind = "literal", value = "take" },
            { kind = "literal", value = "this" },
        },
        true,
        0.91,
        115
    )
    Internal.RegisterDirectGiftPattern(
        "pnc.social.gift_take_these",
        {
            { kind = "literal", value = "take" },
            { kind = "literal", value = "these" },
        },
        true,
        0.91,
        115
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Direct]
-- Direct gift-offer registration hub.
--
-- Keep this public path stable; spokes own shared offer construction,
-- possession offers, and here-is offers.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog gift module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog gift module requires RegisterPattern")
end


function Internal.RegisterDirectGiftOffers()
    Internal.RegisterDirectGiftHaveOffer()
    Internal.RegisterDirectGiftHereOffers()
end
end


return Internal
