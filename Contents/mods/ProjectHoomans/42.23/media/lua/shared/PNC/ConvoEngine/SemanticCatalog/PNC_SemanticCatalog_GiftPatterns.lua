-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_GiftPatterns.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Context]
-- Medical/contextual gift-offer pattern registration.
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

function Internal.RegisterContextGiftOffers()
    registerPattern(
        "pnc.social.gift_bandage_context",
        {
            { kind = "literal", value = "i", optional = true },
            { kind = "concept", id = "HAVE" },
            { kind = "literal", value = "some" },
            { kind = "literal", value = "here" },
        },
        {
            intent = "OFFER",
            speechAct = "OFFER",
            action = "GIFT",
            subject = "ITEM",
            object = {
                category = "medical_supply",
                concept = "BANDAGE",
                text = "bandage",
                value = "bandage",
                unresolved = true,
                quantity = "ONE",
            },
            extensions = {
                giftOffer = {
                    mode = "candidate",
                    channel = "semantic",
                    requiresActiveMedicalSupply = true,
                },
            },
        },
        0.99,
        153,
        { allowFuzzyCapture = false }
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Explicit]
-- Explicit give-you and item-reference gift-offer patterns.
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

function Internal.RegisterExplicitGiftOffers()
    registerPattern(
        "pnc.social.gift_give_you",
        {
            { kind = "literal", value = "i", optional = true },
            { kind = "literal", value = "want", optional = true },
            { kind = "literal", value = "to", optional = true },
            { kind = "concept", id = "GIVE" },
            { kind = "literal", value = "you" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "for", "please", "now" },
            },
            { kind = "literal", value = "please", optional = true },
            {
                kind = "any_phrase",
                capture = "address",
                optional = true,
                minTokens = 1,
                maxTokens = 2,
                stopWords = { "now" },
            },
        },
        {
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
        },
        0.94,
        145,
        { allowFuzzyCapture = true }
    )

    registerPattern(
        "pnc.social.gift_reference",
        {
            { kind = "literal", value = "this" },
            { kind = "literal", value = "is" },
            { kind = "literal", value = "for" },
            { kind = "literal", value = "you", optional = true },
            {
                kind = "any_phrase",
                capture = "address",
                optional = true,
                minTokens = 1,
                maxTokens = 2,
                stopWords = { "please", "now" },
            },
        },
        {
            intent = "OFFER",
            speechAct = "OFFER",
            action = "GIFT",
            subject = "ITEM",
            object = {
                text = "this",
                value = "this",
                reference = "THIS",
                unresolved = true,
                quantity = "SOME",
            },
            extensions = {
                giftOffer = { mode = "candidate", channel = "semantic" },
            },
        },
        0.96,
        149
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns_Requests]
-- Open gift-offer request pattern registration.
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

function Internal.RegisterGiftRequests()
    registerPattern(
        "pnc.social.offer",
        {
            { kind = "literal", value = "who", optional = true },
            { kind = "literal", value = "does", optional = true },
            { kind = "literal", value = "anyone", optional = true },
            { kind = "concept", id = "WANT" },
            { kind = "literal", value = "a", optional = true },
            { kind = "literal", value = "an", optional = true },
            { kind = "literal", value = "some", optional = true },
            { kind = "literal", value = "the", optional = true },
            {
                kind = "any_phrase",
                capture = "object",
                minTokens = 1,
                maxTokens = 4,
                stopWords = { "please", "now" },
            },
            { kind = "literal", value = "please", optional = true },
        },
        {
            intent = "OFFER",
            speechAct = "OFFER",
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
        },
        0.94,
        120,
        { allowFuzzyCapture = true }
    )
end
end

do -- [folded from PNC_SemanticCatalog_GiftPatterns]
-- Gift-offer pattern registration hub.
--
-- Keep the public registration path stable; spokes own offer families.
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

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_GiftPatterns_Direct"

function Internal.RegisterGiftOffers()
    Internal.RegisterContextGiftOffers()
    Internal.RegisterDirectGiftOffers()
    Internal.RegisterExplicitGiftOffers()
    Internal.RegisterGiftRequests()
end
end


return Internal
