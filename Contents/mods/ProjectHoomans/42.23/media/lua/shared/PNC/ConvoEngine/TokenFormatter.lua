-- Shared dynamic dialogue token formatter and punctuation cleaner.
-- Kahlua2-safe Lua 5.1 helper: resolves {token} placeholders from a token
-- map and cleanly collapses missing/empty optional tokens (vocatives,
-- location/clock phrases) without leaving raw braces or broken punctuation.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Formatter = PNC.ConvoEngine.TokenFormatter or {}
PNC.ConvoEngine.TokenFormatter = Formatter

Formatter.VERSION = 1

local UNKNOWN_VALUES = {
    ["unknown"] = true,
    ["unknown survivor"] = true,
    ["unknown background"] = true,
    ["unknown faction"] = true,
    ["nil"] = true,
}

local function trim(value)
    if value == nil then return "" end
    local text = tostring(value)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return text
end

function Formatter.CleanName(raw)
    if type(raw) ~= "string" and type(raw) ~= "number" then return nil end
    local cleaned = trim(raw)
    if cleaned == "" then return nil end
    if UNKNOWN_VALUES[string.lower(cleaned)] then return nil end
    return cleaned
end

function Formatter.FirstTokenName(raw)
    local cleaned = Formatter.CleanName(raw)
    if not cleaned then return nil end
    return string.match(cleaned, "^(%S+)") or cleaned
end

function Formatter.CleanLocation(raw)
    if type(raw) ~= "string" and type(raw) ~= "number" then return nil end
    local cleaned = trim(raw)
    if cleaned == "" then return nil end
    local lower = string.lower(cleaned)
    if lower == "room" or UNKNOWN_VALUES[lower] then return nil end
    return cleaned
end

function Formatter.ResolveTokenRaw(tokens, key)
    if type(tokens) ~= "table" or type(key) ~= "string" or key == "" then
        return nil
    end
    local direct = tokens[key]
    if direct ~= nil then return direct end
    local cursor = tokens
    for part in string.gmatch(key, "[^%.]+") do
        if type(cursor) ~= "table" then return nil end
        cursor = cursor[part]
    end
    return cursor
end

local function getGrammar()
    local g = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.EnglishGrammar or nil
    if type(g) == "table" then return g end
    local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishGrammar")
    if ok and type(loaded) == "table" then return loaded end
    return nil
end

function Formatter.ResolveToken(tokens, key)
    local raw = Formatter.ResolveTokenRaw(tokens, key)
    if raw ~= nil and type(raw) ~= "table" then
        local cleaned = trim(raw)
        if cleaned ~= "" then return cleaned end
    end
    -- Dynamic grammar & morphology tokens ({subj.pron}, {subj.be}, {gram.v:walk}, {gram.a:office})
    if type(key) == "string" then
        local g = getGrammar()
        if g then
            if string.sub(key, 1, 5) == "subj." and type(tokens) == "table" and type(tokens._subject) == "table" then
                local built = g.BuildSubjectTokens(tokens._subject, "subj")
                if built and built[key] then return built[key] end
            elseif string.sub(key, 1, 7) == "gram.v:" then
                local verb = string.sub(key, 8)
                local subj = type(tokens) == "table" and type(tokens._subject) == "table" and tokens._subject or {}
                local person = tonumber(subj.person) or 3
                local number = subj.number or "sg"
                local gender = subj.gender or "any"
                local verbNum = (person == 3 and number == "sg" and gender == "any") and "pl" or number
                return g.Conjugate(verb, person, verbNum, subj.tense or "present", subj.mood or "indicative")
            elseif string.sub(key, 1, 7) == "gram.a:" then
                local word = string.sub(key, 8)
                return g.Article(word) .. " " .. word
            end
        end
    end
    return nil
end

local function collapseMissingTokens(text)
    if not string.find(text, "{", 1, true) then return text end
    local out = text
    local strippedLeading = string.find(out, "^%s*{[^}]+}") ~= nil

    -- Leading optional token with trailing separator (comma, colon, semicolon, dash, em-dash).
    out = string.gsub(out, "^%s*{[^}]+}%s*\226\128\148%s*", "")
    out = string.gsub(out, "^%s*{[^}]+}%s*%-%-%s*", "")
    out = string.gsub(out, "^%s*{[^}]+}%s*[,;:!%-]*%s*", "")

    -- Parenthesized optional token.
    out = string.gsub(out, "%s*%({[^}]+}%)", "")

    -- Comma- or dash-bounded middle vocative: "Hey, {listener.name}, watch out".
    out = string.gsub(out, ",%s*{[^}]+}%s*,%s*", ", ")
    out = string.gsub(out, "%s*\226\128\148%s*{[^}]+}%s*\226\128\148%s*", " ")
    out = string.gsub(out, "%s*%-%-%s*{[^}]+}%s*%-%-%s*", " ")

    -- Trailing or pre-punctuation vocative: "Watch out, {listener.name}!".
    out = string.gsub(out, ",%s*{[^}]+}%s*([%.%!%?%;%:])", "%1")
    out = string.gsub(out, "\226\128\148%s*{[^}]+}%s*([%.%!%?%;%:])", "%1")
    out = string.gsub(out, "{[^}]+}%s*,%s*", "")
    out = string.gsub(out, ",%s*{[^}]+}", "")
    out = string.gsub(out, "\226\128\148%s*{[^}]+}", "")
    out = string.gsub(out, "{[^}]+}%s*\226\128\148%s*", "")
    out = string.gsub(out, "%s+{[^}]+}%s*([%.%!%?%;%:,])", "%1")
    out = string.gsub(out, "%s*{[^}]+}%s*", " ")

    -- Clean residual punctuation spacing artifacts.
    out = string.gsub(out, "%s+([%.%!%?%;%:,])", "%1")
    out = string.gsub(out, "([,;])%s*([%.%!%?])", "%2")
    out = string.gsub(out, ",%s*,+", ",")
    out = string.gsub(out, "%s%s+", " ")
    out = string.gsub(out, "^[,;:%s]+", "")
    out = string.gsub(out, "%s+$", "")

    if strippedLeading and out ~= "" then
        out = string.gsub(out, "^([a-z])", string.upper)
    end
    return out
end

function Formatter.Format(text, tokens, opts)
    local out = tostring(text or "")
    if out == "" then return "" end
    opts = type(opts) == "table" and opts or {}
    local lang = opts.language or "EN"
    if string.find(out, "{", 1, true) then
        out = string.gsub(out, "{([^}]+)}", function(expr)
            local raw = expr
            local optional = false
            if string.sub(raw, 1, 1) == "?" then
                optional = true
                raw = string.sub(raw, 2)
            end
            local key, filters = string.match(raw, "^([^|]+)|?(.*)$")
            if not key or key == "" then return "" end
            if key == "end" and type(Formatter.ResolveEndPunct) == "function" then
                return Formatter.ResolveEndPunct(opts.context or tokens)
            end
            if type(tokens) == "table" then
                local rawVal = Formatter.ResolveTokenRaw(tokens, key)
                if type(rawVal) == "table" then
                    if filters and filters ~= "" and type(Formatter.ApplyFilters) == "function" then
                        local res = Formatter.ApplyFilters(rawVal, filters, tokens, lang)
                        if res ~= "" then return res end
                    elseif type(Formatter.FormatList) == "function" then
                        local res = Formatter.FormatList(rawVal, "and", false)
                        if res ~= "" then return res end
                    end
                else
                    local val = Formatter.ResolveToken(tokens, key)
                    if val ~= nil then
                        if filters and filters ~= "" and type(Formatter.ApplyFilters) == "function" then
                            return Formatter.ApplyFilters(val, filters, tokens, lang)
                        end
                        return val
                    end
                end
            end
            if optional then return "" end
            return "{" .. expr .. "}"
        end)
        local diag = PNC and PNC.PerformanceScalingDiagnostics or nil
    if diag ~= nil and diag.BeatsAuditEnabled == true and string.find(out, "{", 1, true) then
        Formatter.UnresolvedTokenCount = tonumber(Formatter.UnresolvedTokenCount) or 0
        Formatter.RecentUnresolvedTokens = Formatter.RecentUnresolvedTokens or {}
        for leaked in string.gmatch(out, "{([^}]+)}") do
            if string.sub(leaked, 1, 1) ~= "?" then
                Formatter.UnresolvedTokenCount = Formatter.UnresolvedTokenCount + 1
                Formatter.RecentUnresolvedTokens[#Formatter.RecentUnresolvedTokens + 1] = leaked
                while #Formatter.RecentUnresolvedTokens > 12 do
                    table.remove(Formatter.RecentUnresolvedTokens, 1)
                end
            end
        end
    end
    out = collapseMissingTokens(out)
        if type(Formatter.CleanPunctuation) == "function" then
            out = Formatter.CleanPunctuation(out)
        else
            out = string.gsub(out, "%s%s+", " ")
            out = string.gsub(out, "%s+$", "")
        end
    end
    return out
end

require "PNC/ConvoEngine/TokenFormatter_Grammar"

return Formatter
