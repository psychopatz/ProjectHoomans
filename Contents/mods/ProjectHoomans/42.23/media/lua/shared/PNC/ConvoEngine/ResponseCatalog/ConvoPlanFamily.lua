-- ResponseCatalog / Unified Dialogue -> PHRASE_FAMILIES projector for SpeechRealization.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local cachedRegistry = PNC.ConvoEngine.Registry
    or require "PNC/ConvoEngine/Registry"

local function activeRegistry()
    local reg = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.Registry) or cachedRegistry
    if type(reg) == "table" and PNC and type(PNC.ConvoEngine) == "table" and PNC.ConvoEngine.Registry == nil then
        PNC.ConvoEngine.Registry = reg
    end
    return reg
end

local ConvoPlanFamily = PNC.ConvoEngine.ConvoPlanFamily or {}
PNC.ConvoEngine.ConvoPlanFamily = ConvoPlanFamily

local function activeLanguage()
    local manager = CustomTranslationManager
        or (PsychopatzCore and PsychopatzCore.CustomTranslationManager)
    if type(manager) == "table" and type(manager.getLanguage) == "function" then
        local ok, language = pcall(manager.getLanguage)
        if ok and language and tostring(language) ~= "" then
            return string.upper(tostring(language))
        end
    end
    if Translator and type(Translator.getLanguage) == "function" then
        local language = Translator.getLanguage()
        if language and type(language.toString) == "function" then
            return string.upper(tostring(language:toString()))
        end
    end
    return "EN"
end

ConvoPlanFamily.ActiveLanguage = activeLanguage

-- Player-prompt pools in Dialogue/*/exchanges.lua share bare "question.<x>"
-- IDs; never map NPC answer templateIDs ("semantic.question.<x>") onto them.
local PLAYER_PROMPT_POOLS = {
    ["question.time"] = true,
    ["question.date"] = true,
    ["question.weather"] = true,
    ["question.wellbeing_detail"] = true,
    ["question.identity_faction"] = true,
    ["question.identity_nickname"] = true,
    ["question.identity_surname"] = true,
    ["question.gossip"] = true,
    ["question.health"] = true,
    ["question.needs"] = true,
}

local function rawCatalogPool(catalog, id)
    if type(catalog) ~= "table" or type(id) ~= "string" or id == "" then
        return nil
    end
    local pool = type(catalog.GetRaw) == "function" and catalog.GetRaw(id)
        or (type(catalog.POOLS) == "table" and catalog.POOLS[id] or nil)
    if type(pool) == "table" then return pool, id end
    if string.sub(id, 1, 9) ~= "semantic." then
        local prefixed = "semantic." .. id
        pool = type(catalog.GetRaw) == "function" and catalog.GetRaw(prefixed)
            or (type(catalog.POOLS) == "table" and catalog.POOLS[prefixed] or nil)
        if type(pool) == "table" then return pool, prefixed end
    else
        local stripped = string.sub(id, 10)
        if not PLAYER_PROMPT_POOLS[stripped] then
            pool = type(catalog.GetRaw) == "function" and catalog.GetRaw(stripped)
                or (type(catalog.POOLS) == "table" and catalog.POOLS[stripped] or nil)
            if type(pool) == "table" then return pool, stripped end
        end
    end
    return nil, nil
end

local function variantMatchesSuffix(variant, matchedPoolID, suffix)
    if type(variant) ~= "table" or type(suffix) ~= "string" or suffix == "" then
        return true
    end
    local vid = tostring(variant.id or "")
    if vid == suffix then return true end
    local full = tostring(matchedPoolID or "") .. "." .. suffix
    if vid == full
        or string.sub(vid, 1, #full + 1) == (full .. "_")
        or string.sub(vid, 1, #full + 1) == (full .. ".")
    then
        return true
    end
    local when = type(variant.when) == "table" and variant.when or nil
    if when and (tostring(when.topic or "") == suffix
        or tostring(when.style or "") == suffix
        or tostring(when.personalityStyle or "") == suffix
        or tostring(when.tone or "") == suffix)
    then
        return true
    end
    return false
end

local function tryLookupCatalogPool(catalog, poolID)
    local pool, matchedID = rawCatalogPool(catalog, poolID)
    if type(pool) == "table" then return pool, matchedID, nil end
    local baseID, suffix = string.match(tostring(poolID or ""), "^(.+)%.([^%.]+)$")
    if baseID and suffix then
        pool, matchedID = rawCatalogPool(catalog, baseID)
        if type(pool) == "table" then return pool, matchedID, suffix end
        local rootID, mid = string.match(baseID, "^(.+)%.([^%.]+)$")
        if rootID and mid then
            pool, matchedID = rawCatalogPool(catalog, rootID)
            if type(pool) == "table" then
                return pool, matchedID, mid .. "." .. suffix
            end
        end
    end
    return nil, nil, nil
end

local function lookupCatalogPool(catalog, poolID)
    local pool, matchedID, suffix = tryLookupCatalogPool(catalog, poolID)
    if type(pool) == "table" then return pool, matchedID, suffix end
    local stripped = string.match(tostring(poolID or ""), "^hoomans%.(.+)$")
        or string.match(tostring(poolID or ""), "^core%.(.+)$")
    if stripped then
        return tryLookupCatalogPool(catalog, stripped)
    end
    return nil, nil, nil
end

local function installFromResponseCatalog(registry, planID, installAs, options, language)
    local catalog = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
    if type(catalog) ~= "table" and type(require) == "function" then
        local ok, loaded = pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")
        if ok and type(loaded) == "table" then
            catalog = loaded
        elseif PNC and PNC.ConvoEngine and type(PNC.ConvoEngine.ResponseCatalog) == "table" then
            catalog = PNC.ConvoEngine.ResponseCatalog
        end
    end
    if type(catalog) ~= "table" then return nil end

    local pool, matchedPoolID, variantSuffix = lookupCatalogPool(catalog, planID)
    if type(pool) ~= "table" or type(pool.variants) ~= "table" or #pool.variants == 0 then
        return nil
    end

    local stylesMap = {}
    local firstStyleKey = nil
    local function addPhrase(destStyle, variant, fallback)
        destStyle = tostring(destStyle or "neutral")
        if destStyle == "" or destStyle == "default" then
            destStyle = "neutral"
        end
        stylesMap[destStyle] = stylesMap[destStyle] or {}
        if firstStyleKey == nil then firstStyleKey = destStyle end
        local list = stylesMap[destStyle]
        local seq = string.format("%02d", #list + 1)
        local key = tostring(variant.templateID or variant.id or installAs)
        list[#list + 1] = {
            id = "phrase." .. installAs .. "." .. destStyle .. "." .. seq,
            key = key,
            fallback = fallback,
            convoPlanTemplateID = variant.templateID,
            phraseID = tostring(variant.id or (destStyle .. "." .. seq)),
        }
    end

    for _, variant in ipairs(pool.variants) do
        if type(variant) == "table" and variantMatchesSuffix(variant, matchedPoolID, variantSuffix) then
            local candidateLines = {}
            if type(variant.lines) == "table" and #variant.lines > 0 then
                for _, line in ipairs(variant.lines) do
                    local text = (type(line) == "table" and line.text) or line
                    if type(text) == "string" and text ~= "" then
                        candidateLines[#candidateLines + 1] = text
                    end
                end
            elseif type(variant.fallback) == "string" and variant.fallback ~= "" then
                candidateLines[1] = variant.fallback
            end
            for _, fallback in ipairs(candidateLines) do
                local when = type(variant.when) == "table" and variant.when or nil
                local rawStyle = variantSuffix and "neutral"
                    or variant.personalityStyle
                    or (when and (when.personalityStyle or when.style or when.tone))
                    or variant.tone
                    or "neutral"
                if type(rawStyle) == "table" then
                    local addedAny = false
                    for _, s in ipairs(rawStyle) do
                        if type(s) == "string" and s ~= "" then
                            addPhrase(s, variant, fallback)
                            addedAny = true
                        end
                    end
                    if not addedAny then addPhrase("neutral", variant, fallback) end
                else
                    addPhrase(rawStyle, variant, fallback)
                end
            end
        end
    end

    if firstStyleKey == nil then return nil end
    if stylesMap.neutral == nil then
        stylesMap.neutral = stylesMap[firstStyleKey]
    end

    local contentOwner = options.defaultContentOwner
        or "projecthoomans.dialogue_content.unified"
    local family = {
        id = "phrase." .. installAs,
        semanticTemplateID = installAs,
        owner = contentOwner,
        contentOwner = contentOwner,
        _convoDSL = true,
        _convoDSLRevision = tonumber(catalog.REVISION) or 0,
        _convoDSLLanguage = language,
        styles = stylesMap,
    }
    registry.PHRASE_FAMILIES[installAs] = family
    return family
end

function ConvoPlanFamily.install(templateID, options)
    options = type(options) == "table" and options or {}
    local planID = tostring(options.planID or templateID or "")
    local installAs = tostring(options.installAs or templateID or "")
    if planID == "" or installAs == "" then return nil end

    local registry = activeRegistry()
    if type(registry) ~= "table" then return nil end

    local language = activeLanguage()
    local existing = registry.PHRASE_FAMILIES[installAs]
    if type(existing) == "table" and existing._convoDSL == true then
        local catalog = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
        local rev = type(catalog) == "table" and (tonumber(catalog.REVISION) or 0) or 0
        if existing._convoDSLRevision == rev and existing._convoDSLLanguage == language then
            return existing
        end
    end

    return installFromResponseCatalog(registry, planID, installAs, options, language)
end

function ConvoPlanFamily.installPlan(families, plan, options)
    if type(plan) ~= "table" or not plan.id then return end
    local planID = tostring(plan.id)
    local family = ConvoPlanFamily.install(planID, options)
    if family and type(families) == "table" then
        families[planID] = family
    end
    return family
end

return ConvoPlanFamily
