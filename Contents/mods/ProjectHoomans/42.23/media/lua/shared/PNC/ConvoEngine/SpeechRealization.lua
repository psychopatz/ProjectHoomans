-- Shared SpeechRealization registry, resolver, and Core SurfaceLexicon delegation.
-- Built-in phrase content lives in cohesive domain packs; concept lexeme expansion
-- and 3-clause composition delegate cleanly to Core SurfaceLexicon + ClausePlan (E8B).
-- Kahlua2-safe Lua 5.1; <= 265 LOC.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Realization = PNC.ConvoEngine.SpeechRealization or {}
PNC.ConvoEngine.SpeechRealization = Realization

Realization.VERSION = 2
Realization.MAX_FAMILY_APPLICATIONS = 8

local Style = require "PNC/ConvoEngine/SpeechStyleContext"
local UtterancePlan = require "PNC/ConvoEngine/UtterancePlan"
local TokenFormatter = require "PNC/ConvoEngine/TokenFormatter"
local PhraseSelector = require "PNC/ConvoEngine/SpeechRealization/PhraseSelector"
local Comp = require "PNC/ConvoEngine/SpeechRealization_Compositional"

local copy = PhraseSelector.copy
local selectPhrase = PhraseSelector.attach(Realization)

function Realization.Resolve(templateID, style, semanticFallback)
    local families = type(Realization.Families) == "table" and Realization.Families or nil
    local family = families and families[tostring(templateID or "")] or nil
    if not family then return nil, "realization_family_unavailable" end
    style = type(style) == "table" and style or {}
    local selectedFamily = family
    local bond = type(style.bond) == "table" and style.bond or nil
    local bondFamily = bond and family.bond and family.bond.any or nil
    if type(bondFamily) == "table" and tostring(bond.class or "") ~= "" then
        selectedFamily = bondFamily
    end
    local selected = tostring(style.variant or "neutral")
    local value, reason = selectedFamily[selected], nil
    if type(value) ~= "table" then
        value, reason = selectedFamily.neutral or family.neutral, "neutral_fallback"
    end
    if type(value) ~= "table" then return nil, "realization_neutral_unavailable" end
    if selected == "neutral" and not value.forceKey then
        return {
            templateID = tostring(templateID),
            fallback = tostring(semanticFallback or value.fallback or ""),
            family = tostring(templateID), variant = "neutral", fallbackReason = nil,
        }
    end
    return {
        templateID = tostring(value.key or templateID),
        fallback = tostring(value.fallback or ""),
        family = tostring(templateID),
        variant = type(selectedFamily[selected]) == "table" and selected or "neutral",
        fallbackReason = reason, argument = value.argument,
    }
end

local function applySegment(segment, style, blocked, context, salt, localSelections, phraseStyle, familyAddress, hasResponseArgs)
    if type(segment) ~= "table" or segment.kind ~= "translation" then return segment, nil end
    if type(blocked) == "table" and blocked[segment.templateID] then return segment, nil end
    if not phraseStyle then phraseStyle, familyAddress = Comp.PreferredPhraseStyle(style) end
    local phrase = selectPhrase(segment.templateID, phraseStyle, context, salt, localSelections)
    if not phrase then return segment, nil end

    local output = copy(segment)
    local resolvedTemplateID = (phrase.translationKey ~= "" and phrase.translationKey) or segment.templateID
    output.args = type(segment.args) == "table" and copy(segment.args) or {}
    output.semanticTemplateID = segment.templateID
    output.templateID = resolvedTemplateID
    local fb, stripped = phrase.fallback, false
    if tostring(phrase.style or ""):sub(1, 5) == "bond_" then
        local addr = familyAddress or Comp.RelationshipArgument(style, "familyAddress")
        if type(addr) == "string" and addr ~= "" then
            output.args.familyAddress, output.args["listener.name"] = addr, addr
        else
            fb, stripped = Comp.StripResidualPlaceholders(fb), true
        end
    elseif string.find(tostring(fb or ""), "%s", 1, true)
        and not hasResponseArgs and not Comp.HasAnyTemplateArgs(output.args, output.translationArgs)
    then
        fb, stripped = Comp.StripResidualPlaceholders(fb), true
    end
    fb = Comp.ExpandCoreSurfaceLexicon(fb, style, context, output.args, salt)
    output.fallback = fb
    if phrase.enFallback ~= nil and phrase.enFallback ~= "" then
        local enFb = (stripped or (string.find(tostring(phrase.enFallback), "%s", 1, true)
            and not hasResponseArgs and not Comp.HasAnyTemplateArgs(output.args, output.translationArgs)))
            and Comp.StripResidualPlaceholders(phrase.enFallback) or phrase.enFallback
        output.enFallback = Comp.ExpandCoreSurfaceLexicon(enFb, style, context, output.args, salt)
    end
    output.realizationFamily = segment.templateID
    output.realizationVariant = tostring(type(style) == "table" and style.variant or "neutral")
    output.phraseFamilyID, output.phraseID = phrase.familyID, phrase.phraseID
    output.phrasePoolSize, output.phraseAntiRepeatReason = phrase.poolSize, phrase.antiRepeatReason
    output.phraseSemanticTemplateID, output.phraseStyle = phrase.semanticTemplateID, phrase.style
    return output, {
        templateID = resolvedTemplateID, fallback = fb, family = segment.templateID,
        variant = output.realizationVariant, contentStyle = phrase.style, fallbackReason = nil,
    }
end

function Realization.Apply(response, context)
    if type(response) ~= "table" then return response end
    if response.dialogueResolved == true then
        local out = copy(response, 0)
        if type(out.fallback) == "string"
            and string.find(out.fallback, "%s", 1, true)
            and not Comp.HasAnyTemplateArgs(out.args, out.translationArgs)
        then
            out.fallback = Comp.StripResidualPlaceholders(out.fallback)
        end
        return out
    end
    local style = Style.Resolve(context)
    local hasPlan = type(response.plan) == "table"
    local hasInteractionPlan = type(context) == "table" and type(context.interactionPlan) == "table"
    local compositionalReason
    if hasInteractionPlan then
        local semanticPlan = hasPlan and copy(response.plan) or nil
        local compositional
        compositional, compositionalReason = Comp.CompositionalInteractionResponse(
            Realization, Style, UtterancePlan, copy, response, context, style, semanticPlan
        )
        if compositional then return compositional end
    end

    local output = {}
    for key, item in pairs(response) do
        if type(key) == "string" or type(key) == "number" then
            output[key] = (type(item) == "table") and copy(item, 0) or item
        end
    end
    local renderPlan = output.plan
    local applications, fallbackCount, first, resolved = 0, 0, nil, nil
    local blocked, localSelections = {}, {}
    local phraseSalt = (type(context) == "table" and (context.phraseSalt or context.variationSeed or context.seed or context.caseID)) or response.selectionID
    local phraseStyle, familyAddress = Comp.PreferredPhraseStyle(style)
    local hasResponseArgs = Comp.HasAnyTemplateArgs(response.args, response.translationArgs)
    if response.selectionID == "semantic.refuse.default" then blocked["social.acknowledged"] = true end

    output.speechStyleContext = Style.PublicView(style)
    if type(renderPlan) == "table" and type(renderPlan.turns) == "table" then
        for index = 1, math.min(#renderPlan.turns, 4) do
            local turn = renderPlan.turns[index]
            for segIdx = 1, math.min(#(turn.segments or {}), 6) do
                local segment
                segment, resolved = applySegment(
                    turn.segments[segIdx], style, blocked, context, phraseSalt,
                    localSelections, phraseStyle, familyAddress, hasResponseArgs
                )
                turn.segments[segIdx] = segment
                if resolved then
                    applications = applications + 1
                    first = first or resolved
                    if resolved.fallbackReason then fallbackCount = fallbackCount + 1 end
                end
            end
        end
    end
    if output.templateID and not blocked[output.templateID] then
        local phrase = selectPhrase(output.templateID, phraseStyle, context, phraseSalt, localSelections)
        if phrase then
            local resolvedTemplateID = (phrase.translationKey ~= "" and phrase.translationKey) or output.templateID
            local fb, stripped = phrase.fallback, false
            output.args = type(output.args) == "table" and output.args or {}
            local hasArgs = hasResponseArgs or Comp.HasAnyTemplateArgs(output.args, output.translationArgs)
            if tostring(phrase.style or ""):sub(1, 5) == "bond_" then
                local addr = familyAddress or Comp.RelationshipArgument(style, "familyAddress")
                if type(addr) == "string" and addr ~= "" then
                    output.args.familyAddress, output.args["listener.name"] = addr, addr
                else
                    fb, stripped = Comp.StripResidualPlaceholders(fb), true
                end
            elseif string.find(tostring(fb or ""), "%s", 1, true) and not hasArgs then
                fb, stripped = Comp.StripResidualPlaceholders(fb), true
            end
            fb = Comp.ExpandCoreSurfaceLexicon(fb, style, context, output.args, phraseSalt)
            output.semanticTemplateID, output.renderTemplateID, output.fallback = output.templateID, resolvedTemplateID, fb
            if phrase.enFallback ~= nil and phrase.enFallback ~= "" then
                local enFb = (stripped or (string.find(tostring(phrase.enFallback), "%s", 1, true) and not hasArgs))
                    and Comp.StripResidualPlaceholders(phrase.enFallback) or phrase.enFallback
                output.enFallback = Comp.ExpandCoreSurfaceLexicon(enFb, style, context, output.args, phraseSalt)
            end
            output.realizationFamily = output.templateID
            output.realizationVariant = tostring(style.variant or "neutral")
            output.phraseFamilyID, output.phraseID = phrase.familyID, phrase.phraseID
            output.phrasePoolSize, output.phraseAntiRepeatReason = phrase.poolSize, phrase.antiRepeatReason
            output.phraseSemanticTemplateID = phrase.semanticTemplateID
            if output.phraseID then
                output.phraseSelection = {
                    familyID = output.phraseFamilyID, phraseID = output.phraseID,
                    style = style.variant, poolSize = output.phrasePoolSize,
                    antiRepeatReason = output.phraseAntiRepeatReason,
                }
            end
            resolved = {
                templateID = resolvedTemplateID, fallback = fb, family = output.templateID,
                variant = output.realizationVariant, contentStyle = phrase.style, fallbackReason = nil,
            }
            applications = applications + 1
            first = first or resolved
        end
    end
    output.realization = {
        family = first and first.family or nil, variant = first and first.variant or style.variant,
        applied = applications > 0, applicationCount = applications,
        neutralFallbackCount = fallbackCount, maxApplications = Realization.MAX_FAMILY_APPLICATIONS,
    }
    output.semanticVariantID, output.speechStyleVariant = output.selectionID, style.variant
    if hasInteractionPlan then output.utterancePlanFallbackReason = compositionalReason end
    if type(output.fallback) == "string" then
        output.fallback = Comp.ExpandCoreSurfaceLexicon(output.fallback, style, context, output.args, phraseSalt)
        if string.find(output.fallback, "%s", 1, true)
            and not (hasResponseArgs or Comp.HasAnyTemplateArgs(output.args, output.translationArgs))
        then
            output.fallback = Comp.StripResidualPlaceholders(output.fallback)
        end
    end
    if hasPlan then output.renderPlan, output.plan = output.plan, copy(response.plan, 0) end
    return output
end

function Realization.FormatTokens(text, tokens) return TokenFormatter.Format(text, tokens) end

return Realization
