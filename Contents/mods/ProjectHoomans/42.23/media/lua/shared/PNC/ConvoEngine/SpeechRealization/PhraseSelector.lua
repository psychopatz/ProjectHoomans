-- Phrase pool selection, anti-repeat history, and coverage reporting for SpeechRealization.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Selector = {}

local cachedRegistry
do
    local ok, value = pcall(require, "PNC/ConvoEngine/Registry")
    if ok and type(value) == "table" then cachedRegistry = value end
end

local function activeRegistry()
    return (PNC and PNC.ConvoEngine and PNC.ConvoEngine.Registry)
        or cachedRegistry
end

local COVERAGE = {
    { family = "greeting", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "wellbeing", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "needs", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "medical", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "identity", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "knowledge", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "acknowledgement", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "apology", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "offer_help", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "dispute_refusal", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "threat_hostility", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "gossip_event", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "companion_action", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "trading_entry", supported = { "neutral", "warm", "terse", "guarded" } },
    { family = "quest_commitment", supported = { "neutral", "warm", "terse", "guarded" } },
}

local function copy(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 12 then return nil end
    local output = {}
    local count = 0
    for key, item in pairs(value) do
        if count >= 128 then break end
        if type(key) == "string" or type(key) == "number" then
            output[key] = copy(item, depth + 1)
            count = count + 1
        end
    end
    return output
end
Selector.copy = copy

local PHRASE_MAX_HISTORY = 128

local function hash(value)
    local output = 0
    value = tostring(value or "")
    for index = 1, #value do
        output = (output * 31 + string.byte(value, index)) % 2147483647
    end
    return output
end

local function phraseActorID(context)
    context = type(context) == "table" and context or {}
    local npc = type(context.npcState) == "table" and context.npcState or {}
    local npcData = type(context.npcData) == "table" and context.npcData or {}
    return tostring(
        context.npcID or context.actorID or npc.npcID or npc.id
            or npcData.npcID or npcData.id or "semantic-actor"
    )
end

local function _sortCmp1(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

function Selector.attach(Realization)
    local phraseHistory = Realization.phraseHistory or {}
    Realization.phraseHistory = phraseHistory
    local phraseHistoryOrder = Realization.phraseHistoryOrder or {}
    Realization.phraseHistoryOrder = phraseHistoryOrder

    function Realization.ResetSelections()
        for key in pairs(phraseHistory) do
            phraseHistory[key] = nil
        end
        for index = #phraseHistoryOrder, 1, -1 do
            phraseHistoryOrder[index] = nil
        end
        return true
    end

    local function selectPhrase(templateID, styleVariant, context, salt, localSelections)
        local phraseRegistry = activeRegistry()
        if type(phraseRegistry) ~= "table"
            or type(phraseRegistry.FamilyFor) ~= "function"
        then
            return nil
        end
        local family, phrases, selectedStyle = phraseRegistry.FamilyFor(
            templateID, styleVariant
        )
        if type(family) ~= "table" or type(phrases) ~= "table" or #phrases == 0 then
            local ConvoPlanFamily = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConvoPlanFamily or nil
            if type(ConvoPlanFamily) ~= "table" then
                local ok, loaded = pcall(
                    require,
                    "PNC/ConvoEngine/ResponseCatalog/ConvoPlanFamily"
                )
                if ok and type(loaded) == "table" then ConvoPlanFamily = loaded end
            end
            if type(ConvoPlanFamily) == "table"
                and type(ConvoPlanFamily.install) == "function"
            then
                ConvoPlanFamily.install(templateID)
                family, phrases, selectedStyle = phraseRegistry.FamilyFor(
                    templateID, styleVariant
                )
            end
        end
        if type(family) ~= "table" or type(phrases) ~= "table" or #phrases == 0 then
            return nil
        end
        local familyID = tostring(family.id or templateID)
        local style = tostring(selectedStyle or styleVariant or "neutral")
        local key = phraseActorID(context) .. ":" .. familyID .. ":" .. style
        local existing = localSelections and localSelections[key]
        if existing then return existing end

        local isSeeded = type(context) == "table" and (
            context.phraseSalt ~= nil
            or context.variationSeed ~= nil
            or context.seed ~= nil
            or context.caseID ~= nil
        )
        local isStrict = (type(context) == "table" and context.strictCanonical == true)
            or salt == "canonical"

        local previous = phraseHistory[key]
        local index
        local reason
        if previous == nil then
            if isSeeded and not isStrict then
                index = (hash(tostring(salt or "") .. ":" .. key) % #phrases) + 1
                reason = "initial_seeded"
            else
                index = 1
                reason = "initial_canonical"
            end
        else
            index = (hash(tostring(salt or "") .. ":" .. key) % #phrases) + 1
            if #phrases > 1 and tostring(phrases[index].id) == tostring(previous) then
                index = index % #phrases + 1
                reason = "immediate_repeat_avoided"
            else
                reason = "deterministic_hash"
            end
        end
        local selected = phrases[index]
        if type(selected) ~= "table" then return nil end
        if previous == nil then
            while #phraseHistoryOrder >= PHRASE_MAX_HISTORY do
                local oldest = table.remove(phraseHistoryOrder, 1)
                phraseHistory[oldest] = nil
            end
            phraseHistoryOrder[#phraseHistoryOrder + 1] = key
        end
        phraseHistory[key] = selected.id
        local localizedFallback = selected.fallback or ""
        local resolveKey = (type(selected.lookupKey) == "string" and selected.lookupKey ~= "")
            and selected.lookupKey or selected.key
        if type(resolveKey) == "string" and resolveKey ~= ""
            and PNC and PNC.Translation and type(PNC.Translation.GetKey) == "function"
        then
            local resolved = PNC.Translation.GetKey(resolveKey, localizedFallback)
            if type(resolved) == "string" and resolved ~= "" and resolved ~= resolveKey then
                localizedFallback = resolved
            end
        elseif type(selected.translations) == "table" then
            local ConvoPlanFamily = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConvoPlanFamily or nil
            local lang = type(ConvoPlanFamily) == "table"
                and type(ConvoPlanFamily.ActiveLanguage) == "function"
                and ConvoPlanFamily.ActiveLanguage() or "EN"
            localizedFallback = selected.translations[lang] or selected.translations.EN or localizedFallback
        end
        local result = {
            familyID = familyID,
            semanticTemplateID = tostring(templateID),
            style = style,
            phraseID = tostring(selected.id or ""),
            translationKey = tostring(selected.key or ""),
            fallback = tostring(localizedFallback),
            enFallback = tostring(selected.fallback or localizedFallback),
            poolSize = #phrases,
            antiRepeatReason = reason,
        }
        if localSelections then localSelections[key] = result end
        return result
    end

    function Realization.PhraseCoverage()
        local phraseRegistry = activeRegistry()
        if type(phraseRegistry) ~= "table" then return {} end
        return copy({
            schema = phraseRegistry.SCHEMA,
            version = phraseRegistry.VERSION,
            families = phraseRegistry.PHRASE_FAMILIES,
            playerChoices = phraseRegistry.PLAYER_CHOICES,
        })
    end

    function Realization.GetFamilyKeys()
        local phraseRegistry = activeRegistry()
        local keys = {}
        if phraseRegistry and type(phraseRegistry.PHRASE_FAMILIES) == "table" then
            for k in pairs(phraseRegistry.PHRASE_FAMILIES) do
                keys[#keys + 1] = tostring(k)
            end
        end
        PC_Util.sort(keys, _sortCmp1)
        return keys
    end

    function Realization.ResetPhraseHistory()
        for key in pairs(phraseHistory) do phraseHistory[key] = nil end
        for index = #phraseHistoryOrder, 1, -1 do phraseHistoryOrder[index] = nil end
    end

    function Realization.Coverage()
        return copy(COVERAGE)
    end

    return selectPhrase
end

return Selector
