-- Thin ProjectHoomans facade delegating grammar filters, smart-number
-- formatting, and actor pronoun bundles to PsychopatzCore.ConvoEngine
-- (`TextFilters` and `Pronouns`) so Core, PH, and DT share one implementation.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Formatter = PNC.ConvoEngine.TokenFormatter or {}
PNC.ConvoEngine.TokenFormatter = Formatter

local okFilters, CoreFilters = pcall(require, "PsychopatzCore/ConvoEngine/TextFilters")
if not okFilters or type(CoreFilters) ~= "table" then
    CoreFilters = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TextFilters or nil
end

local okPronouns, CorePronouns = pcall(require, "PsychopatzCore/ConvoEngine/Pronouns")
if not okPronouns or type(CorePronouns) ~= "table" then
    CorePronouns = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Pronouns or nil
end

Formatter.LangFilters = (CoreFilters and CoreFilters.LangFilters) or Formatter.LangFilters or {}

function Formatter.FormatList(value, conj, withArticle)
    if CoreFilters and type(CoreFilters.FormatListEN) == "function" then
        return CoreFilters.FormatListEN(value, conj, withArticle)
    end
    return tostring(value or "")
end

function Formatter.ResolveEndPunct(context)
    context = type(context) == "table" and context or {}
    local style = tostring(context.speakerStyle or context.style or "neutral")
    if context.inCombat == true or context.playerTone == "urgent"
        or style == "aggressive" or style == "brave"
    then
        return "!"
    end
    if style == "shaken" or context.speakerExhausted == true then
        return "..."
    end
    return "."
end

function Formatter.CleanPunctuation(text)
    local out = tostring(text or "")
    if out == "" then return "" end
    -- Collapse accidental duplicate punctuation from composed clauses
    out = string.gsub(out, "%.%.%.+%.+", "...")
    out = string.gsub(out, "([%!%?])%.+", "%1")
    out = string.gsub(out, ",%s*([%.%!%?])", "%1")
    out = string.gsub(out, "%s+([%.%!%?%;%:,])", "%1")
    out = string.gsub(out, "%s%s+", " ")
    out = string.gsub(out, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    -- Auto-capitalize letter after sentence-ending punctuation.
    -- Single-capture callback for Kahlua2 compatibility (Kahlua2's string.gsub
    -- only forwards the first capture to function replacements).
    out = string.gsub(out, "([%.%!%?]%s+[a-z])", function(match)
        if type(match) ~= "string" or #match < 2 then
            return match
        end
        return string.sub(match, 1, 1) .. " " .. string.upper(string.sub(match, -1))
    end)
    return out
end

function Formatter.ApplyFilters(value, filterChain, tokens, lang)
    if CoreFilters and type(CoreFilters.Apply) == "function" then
        return CoreFilters.Apply(value, filterChain, tokens, lang, Formatter.ResolveToken)
    end
    return tostring(value or "")
end

function Formatter.BuildPronouns(actor, opts)
    if CorePronouns and type(CorePronouns.Build) == "function" then
        return CorePronouns.Build(actor, opts)
    end
    return {
        he_she = "they", him_her = "them", his_her = "their",
        his_hers = "theirs", himself_herself = "themselves",
        is_are = "are", was_were = "were", plural = true,
    }
end

function Formatter.AttachPronouns(tokens, prefix, actor, opts)
    if CorePronouns and type(CorePronouns.Attach) == "function" then
        return CorePronouns.Attach(tokens, prefix, actor, opts)
    end
    return tokens
end

return Formatter
