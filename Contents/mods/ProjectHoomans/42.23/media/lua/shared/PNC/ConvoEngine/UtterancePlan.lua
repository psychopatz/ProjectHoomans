-- Bounded semantic utterance microplanning delegating concept lexemes & clause
-- composition cleanly onto Core SurfaceLexicon + ClausePlan (E8B).
-- Plans are semantic/presentation artifacts only. <= 345 LOC, Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ClausePlan = require "PsychopatzCore/ConvoEngine/ClausePlan"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local BuiltinCatalog = require "PNC/ConvoEngine/UtterancePlan_Catalog"
local InteractionSlice = require "PNC/ConvoEngine/UtterancePlan_Interaction"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local UtterancePlan = PNC.ConvoEngine.UtterancePlan or {}
PNC.ConvoEngine.UtterancePlan = UtterancePlan

UtterancePlan.VERSION = 2
UtterancePlan.MAX_LEXEMES = 6
UtterancePlan.MAX_SLOTS = 6
UtterancePlan.MAX_TEXT = 256

local loaded, loadedRevision = false, -1
local recordsByID, lexemesByConcept, aliasToConcept, constructions = {}, {}, {}, {}

local STYLE_OFFSETS = { neutral = 0, warm = 1, terse = 2, guarded = 3 }

local function bounded(value, limit)
    value = tostring(value or "")
    limit = tonumber(limit) or UtterancePlan.MAX_TEXT
    if #value > limit then return string.sub(value, 1, limit) end
    return value
end

local function copy(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 6 then return nil end
    local output, count = {}, 0
    for key, item in pairs(value) do
        if count >= 32 then break end
        if type(key) == "string" or type(key) == "number" then
            output[key] = copy(item, depth + 1)
            count = count + 1
        end
    end
    return output
end

local function stableHash(value)
    local output = 0
    value = tostring(value or "")
    for index = 1, #value do output = (output * 31 + string.byte(value, index)) % 2147483647 end
    return output
end

local function canonicalAlias(value)
    value = string.lower(tostring(value or ""))
    value = string.gsub(value, "%s+", " ")
    return (string.gsub(string.gsub(value, "^%s+", ""), "%s+$", ""))
end

local function currentLocale(plan)
    local locale = type(plan) == "table" and plan.locale or nil
    if locale and tostring(locale) ~= "" then return string.upper(tostring(locale)) end
    local manager = CustomTranslationManager
    if manager and type(manager.getLanguage) == "function" then
        local ok, value = pcall(manager.getLanguage)
        if ok and value then return string.upper(tostring(value)) end
    end
    return "EN"
end

local function parseTemplateTokens(pattern)
    local tokens, pos = {}, 1
    while pos <= #pattern do
        local s, e, kind, slot = string.find(pattern, "{(lexeme):([^}]+)}", pos)
        local s2, e2, kind2, slot2 = string.find(pattern, "{(slot):([^}]+)}", pos)
        if s2 and (not s or s2 < s) then s, e, kind, slot = s2, e2, kind2, slot2 end
        if not s then
            tokens[#tokens + 1] = { kind = "literal", value = string.sub(pattern, pos) }
            break
        end
        if s > pos then tokens[#tokens + 1] = { kind = "literal", value = string.sub(pattern, pos, s - 1) } end
        tokens[#tokens + 1] = { kind = kind, slot = slot }
        pos = e + 1
    end
    return tokens
end

local function registerRecord(record)
    if type(record) ~= "table" then return end
    local id = tostring(record.id or "")
    if id == "" then return end
    recordsByID[id] = record
    if record.type == "lexeme" then
        local concept = tostring(record.concept or "")
        if concept ~= "" then lexemesByConcept[concept] = record end
        for _, alias in ipairs(record.aliases or {}) do
            local key = canonicalAlias(alias)
            if key ~= "" and aliasToConcept[key] == nil then aliasToConcept[key] = concept end
        end
    elseif record.type == "construction" then
        local locale = string.upper(tostring(record.locale or "EN"))
        local strategy = string.upper(tostring(record.strategy or ""))
        if locale ~= "" and strategy ~= "" then
            constructions[locale] = constructions[locale] or {}
            constructions[locale][strategy] = constructions[locale][strategy] or {}
            constructions[locale][strategy][#constructions[locale][strategy] + 1] = record
        end
    end
end

local function loadCatalog()
    local store = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Realizations or nil
    local rev = type(store) == "table" and (tonumber(store.revision) or 0) or 0
    if loaded and loadedRevision == rev then return end
    loaded, loadedRevision = true, rev
    recordsByID, lexemesByConcept, aliasToConcept, constructions = {}, {}, {}, {}
    if type(BuiltinCatalog) == "table" and type(BuiltinCatalog.Register) == "function" then
        BuiltinCatalog.Register(registerRecord, parseTemplateTokens)
    end
    if type(store) == "table" and type(store.list) == "table" and #store.list > 0 then
        for _, record in ipairs(store.list) do registerRecord(record) end
    end
    for _, byStrategy in pairs(constructions) do
        for _, values in pairs(byStrategy) do PC_Util.sort(values, PC_Util.compareIdSafeAsc) end
    end
end

function UtterancePlan.ResetCatalogForTests()
    loaded, loadedRevision = false, -1
    recordsByID, lexemesByConcept, aliasToConcept, constructions = {}, {}, {}, {}
end

function UtterancePlan.CanonicalLexemesFromIR(ir)
    loadCatalog()
    local output, seen = {}, {}
    local function addAlias(alias)
        local concept = aliasToConcept[canonicalAlias(alias)]
        if concept and concept ~= "" and lexemesByConcept[concept]
            and not seen[concept] and #output < UtterancePlan.MAX_LEXEMES
        then
            seen[concept] = true
            output[#output + 1] = concept
        end
    end
    ir = type(ir) == "table" and ir or {}
    local recovery = type(ir.provenance) == "table" and type(ir.provenance.surfaceRecovery) == "table"
        and ir.provenance.surfaceRecovery or {}
    addAlias(recovery.sourceAlias)
    addAlias(recovery.recoveredSurface)
    local analysis = type(ir.analysis) == "table" and ir.analysis or {}
    for _, symbol in ipairs(type(analysis.symbols) == "table" and analysis.symbols or {}) do
        addAlias(symbol.matchedAlias)
        addAlias(symbol.text)
    end
    return output
end

function UtterancePlan.New(spec)
    spec = type(spec) == "table" and spec or {}
    local plan = {
        schemaVersion = UtterancePlan.VERSION,
        kind = "semantic_utterance_plan",
        speaker = tostring(spec.speaker or "player"),
        target = tostring(spec.target or "recipient"),
        dialogueAct = tostring(spec.dialogueAct or spec.strategy or ""),
        strategy = string.upper(tostring(spec.strategy or "")),
        stance = string.upper(tostring(spec.stance or "NEUTRAL")),
        topic = spec.topic and bounded(spec.topic, 96) or nil,
        subject = spec.subject and bounded(spec.subject, 96) or nil,
        intensity = tonumber(spec.intensity) or 0,
        locale = spec.locale and string.upper(tostring(spec.locale)) or nil,
        styleVariant = string.lower(tostring(spec.styleVariant or "neutral")),
        voiceRegister = spec.voiceRegister,
        profanityStyle = spec.profanityStyle,
        warmth = spec.warmth,
        feelingFamily = spec.feelingFamily,
        selectionSalt = bounded(spec.selectionSalt or "", 96),
        fallbackContentTemplateID = spec.fallbackContentTemplateID,
        lexemes = {}, slots = {}, safeSlots = {},
        provenance = copy(spec.provenance) or {},
    }
    local lexCount = 0
    for key, value in pairs(type(spec.lexemes) == "table" and spec.lexemes or {}) do
        if lexCount >= UtterancePlan.MAX_LEXEMES then break end
        if type(key) == "string" and type(value) == "string" then
            plan.lexemes[key] = value
            lexCount = lexCount + 1
        end
    end
    local slotCount = 0
    for key, value in pairs(type(spec.slots) == "table" and spec.slots or {}) do
        if slotCount >= UtterancePlan.MAX_SLOTS then break end
        if type(key) == "string" and spec.safeSlots and spec.safeSlots[key] == true then
            plan.slots[key] = bounded(value, 96)
            plan.safeSlots[key] = true
            slotCount = slotCount + 1
        end
    end
    if spec.composition ~= nil then
        plan.composition, plan.compositionError = ClausePlan.Normalize(spec.composition)
    end
    return plan
end

local function constructionFor(plan, locale)
    loadCatalog()
    local byLocale = constructions[locale]
    local values = byLocale and byLocale[plan.strategy] or nil
    if type(values) ~= "table" or #values == 0 then return nil end
    local dialogueAct = string.upper(tostring(plan.dialogueAct or ""))
    local eligible = {}
    for _, record in ipairs(values) do
        if dialogueAct == "" or string.upper(tostring(record.dialogueAct or "")) == dialogueAct then
            eligible[#eligible + 1] = record
        end
    end
    if #eligible == 0 then eligible = values end
    if #eligible == 1 then return eligible[1] end
    local styleOffset = STYLE_OFFSETS[string.lower(tostring(plan.styleVariant or "neutral"))] or 0
    local selectionSalt = tostring(plan.selectionSalt or "")
    local turnOffset = tonumber(string.match(selectionSalt, "^(%d+)")) or stableHash(selectionSalt)
    local seed = tostring(plan.strategy or "") .. ":" .. tostring(plan.dialogueAct or "") .. ":" .. tostring(locale or "")
    return eligible[((stableHash(seed) + turnOffset + styleOffset) % #eligible) + 1]
end

local function externalConvoText(key, fallback, owner)
    if type(key) ~= "string" or key == "" then return nil end
    local manager = CustomTranslationManager
    if type(manager) == "table" and type(manager.get) == "function" then
        local ok, value = pcall(manager.get, owner or "PsychopatzCore", "Conversation", key, fallback)
        if ok and type(value) == "string" and value ~= "" and value ~= key then return value end
    end
    return nil
end

local function realizeSimple(plan, locale, slotLimit, composed)
    local construction = constructionFor(plan, locale) or constructionFor(plan, "EN")
    if not construction then return nil, "construction_unavailable" end
    loadCatalog()
    local activeTokens = construction.tokens or {}
    if locale ~= "EN" and type(construction.translationKey) == "string" and construction.translationKey ~= "" then
        local localizedPattern = externalConvoText(construction.translationKey, nil, construction.owner)
        if localizedPattern then activeTokens = parseTemplateTokens(localizedPattern)
        elseif composed then return nil, "construction_locale_unavailable" end
    end
    local parts, usedLexemes = {}, {}
    for _, token in ipairs(activeTokens) do
        local kind = tostring(token.kind or "")
        if kind == "literal" then
            parts[#parts + 1] = bounded(token.value, 128)
        elseif kind == "lexeme" then
            local concept = plan.lexemes[tostring(token.slot or "")]
            local lexeme = concept and lexemesByConcept[concept] or nil
            local form = lexeme and lexeme.forms and lexeme.forms[locale]
            -- Delegate Core surface-lexicon concepts first (zero parallel lexeme tables).
            if not form and concept and not lexeme then
                form = InteractionSlice.ResolveCoreSurfaceConcept(concept, plan, locale)
            end
            if not form and lexeme then
                if composed and locale == "EN" then
                    form = lexeme.fallback or (lexeme.forms and lexeme.forms.EN)
                else
                    form = externalConvoText(lexeme.translationKey, lexeme.fallback, lexeme.owner)
                        or lexeme.fallback or (lexeme.forms and lexeme.forms.EN)
                end
            end
            if not form or form == "" then return nil, "lexeme_unavailable" end
            parts[#parts + 1] = bounded(form, 96)
            usedLexemes[#usedLexemes + 1] = tostring((lexeme and lexeme.id) or concept)
        elseif kind == "slot" then
            local slot = tostring(token.slot or "")
            if plan.safeSlots[slot] ~= true or plan.slots[slot] == nil then return nil, "unsafe_or_missing_slot" end
            parts[#parts + 1] = bounded(plan.slots[slot], slotLimit or 96)
        else
            return nil, "construction_token_unsupported"
        end
    end
    local value = table.concat(parts)
    if value == "" then return nil, "realized_text_empty" end
    if string.find(value, "{lex.", 1, true) and SurfaceLexicon and type(SurfaceLexicon.Expand) == "function" then
        value = SurfaceLexicon.Expand(value, {
            npcID = plan.speaker, voiceRegister = plan.voiceRegister,
            profanityStyle = plan.profanityStyle, warmth = plan.warmth, feelingFamily = plan.feelingFamily,
        }, plan.slots, { salt = plan.selectionSalt, language = locale })
    end
    return {
        schemaVersion = UtterancePlan.VERSION, kind = "semantic_utterance_realization",
        text = bounded(value), locale = locale, constructionID = construction.id,
        strategy = plan.strategy, dialogueAct = plan.dialogueAct, lexemeIDs = usedLexemes,
    }, "realized"
end

function UtterancePlan.Realize(plan)
    if type(plan) ~= "table" or plan.kind ~= "semantic_utterance_plan" then
        return nil, "utterance_plan_invalid"
    end
    if plan.compositionError then return nil, plan.compositionError end
    local locale = currentLocale(plan)
    if not plan.composition then return realizeSimple(plan, locale) end
    local function renderClause(clause, mode)
        local strategy = clause.strategy
        for i = 1, #clause.modifiers do strategy = strategy .. "_" .. clause.modifiers[i] end
        if mode then strategy = strategy .. "_" .. string.upper(mode) end
        return realizeSimple({
            strategy = strategy, dialogueAct = plan.dialogueAct, styleVariant = plan.styleVariant,
            voiceRegister = plan.voiceRegister, profanityStyle = plan.profanityStyle,
            warmth = plan.warmth, feelingFamily = plan.feelingFamily,
            selectionSalt = plan.selectionSalt, lexemes = plan.lexemes, slots = plan.slots, safeSlots = plan.safeSlots,
        }, locale, nil, true)
    end
    local function renderRelation(relation, left, right)
        local result, reason = realizeSimple({
            strategy = "RELATION_" .. relation, dialogueAct = "COMPOSE", styleVariant = plan.styleVariant,
            selectionSalt = plan.selectionSalt,
            slots = { clause_left = left, clause_right = right },
            safeSlots = { clause_left = true, clause_right = true },
        }, locale, UtterancePlan.MAX_TEXT, true)
        if result then result.realizedRelation = relation end
        return result, reason
    end
    local result, reason = ClausePlan.Realize(plan.composition, renderClause, renderRelation)
    if not result then return nil, reason end
    result.kind, result.schemaVersion, result.locale = "semantic_utterance_realization", UtterancePlan.VERSION, locale
    result.strategy, result.dialogueAct = plan.strategy, plan.dialogueAct
    return result, "realized"
end

function UtterancePlan.CatalogSnapshot()
    loadCatalog()
    local ids = {}
    for id in pairs(recordsByID) do ids[#ids + 1] = id end
    PC_Util.sort(ids, PC_Util.compareMixedAsc)
    return { recordCount = #ids, ids = ids }
end

InteractionSlice.attach(UtterancePlan)

return UtterancePlan
