-- Compositional Core SurfaceLexicon + UtterancePlan delegation slice
-- for PNC.ConvoEngine.SpeechRealization (E8B). Kahlua2-safe Lua 5.1; <= 165 LOC.

local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")

local Comp = {}

function Comp.RelationshipArgument(style, argument)
    if argument ~= "familyAddress" then return nil end
    local bond = type(style) == "table" and style.bond or nil
    local term = type(bond) == "table" and bond.term or nil
    local translation = PNC and PNC.Translation or nil
    if type(term) == "table" and term.addressKey
        and translation and type(translation.GetKey) == "function"
    then
        local value = translation.GetKey(term.addressKey, tostring(bond.kind or "family"))
        if value ~= nil and tostring(value) ~= "" then return tostring(value) end
    end
    return term and tostring(bond.kind or "") or nil
end

function Comp.StripResidualPlaceholders(text)
    if type(text) ~= "string" then return text end
    if not string.find(text, "%s", 1, true) and not string.find(text, "%1", 1, true) then
        return text
    end
    local cleaned = string.gsub(text, "^%%[s1],%s*", "")
    cleaned = string.gsub(cleaned, ",%s*%%[s1]([%p%s]?)", "%1")
    cleaned = string.gsub(cleaned, "%%[s1]%s*", "")
    cleaned = string.gsub(cleaned, "^%s+", "")
    cleaned = string.gsub(cleaned, "%s%s+", " ")
    if cleaned ~= "" then
        cleaned = string.upper(string.sub(cleaned, 1, 1)) .. string.sub(cleaned, 2)
    end
    return cleaned
end

function Comp.HasAnyTemplateArgs(args, translationArgs)
    if type(translationArgs) == "table" and #translationArgs > 0 then return true end
    if type(args) == "table" then
        for _, v in pairs(args) do
            if v ~= nil and tostring(v) ~= "" then return true end
        end
    end
    return false
end

function Comp.PreferredPhraseStyle(style)
    style = type(style) == "table" and style or {}
    local variant = tostring(style.variant or "neutral")
    local bond = type(style.bond) == "table" and style.bond or nil
    if bond and tostring(bond.class or "") ~= "" then
        local addr = Comp.RelationshipArgument(style, "familyAddress")
        if type(addr) == "string" and addr ~= "" then return "bond_" .. variant, addr end
    end
    return variant, nil
end

-- Delegates any {lex.*} tokens on realized PH lines directly to Core SurfaceLexicon.
function Comp.ExpandCoreSurfaceLexicon(text, style, context, tokens, salt)
    if type(text) ~= "string" or not string.find(text, "{lex.", 1, true) then return text end
    if not SurfaceLexicon or type(SurfaceLexicon.Expand) ~= "function" then return text end
    local ctx = type(context) == "table" and context or {}
    local st = type(style) == "table" and style or {}
    local lexCtx = {
        npcID = ctx.npcID or ctx.actorID or (type(ctx.record) == "table" and ctx.record.id) or "npc",
        voiceRegister = ctx.voiceRegister or st.voiceRegister,
        profanityStyle = ctx.profanityStyle or st.profanityStyle,
        warmth = ctx.warmth or st.warmth,
        verbosity = ctx.verbosity or st.verbosity,
        feelingFamily = ctx.feelingFamily or st.feelingFamily,
        feeling = ctx.feeling or st.feeling,
        role = ctx.role or ctx.actorRole,
        stance = ctx.stance,
        channel = ctx.channel or ctx.channelMedium,
    }
    return SurfaceLexicon.Expand(text, lexCtx, tokens, { salt = salt })
end

function Comp.CompositionalInteractionResponse(Realization, Style, UtterancePlan, copy, response, context, style, semanticPlan)
    context = type(context) == "table" and context or {}
    local interactionPlan = type(context.interactionPlan) == "table" and context.interactionPlan or nil
    local ir = type(context.dialogueIR) == "table" and context.dialogueIR or nil
    if not interactionPlan or not ir then return nil, "interaction_context_unavailable" end
    local expectedTemplate = tostring(interactionPlan.contentTemplateID or "")
    if expectedTemplate == "" or tostring(response.templateID or "") ~= expectedTemplate then
        return nil, "interaction_response_template_mismatch"
    end

    local plan, planReason = UtterancePlan.FromInteraction(ir, interactionPlan, {
        speaker = "npc", target = "player",
        styleVariant = style and style.variant or "neutral",
        voiceRegister = context.voiceRegister or (style and style.voiceRegister),
        profanityStyle = context.profanityStyle or (style and style.profanityStyle),
        warmth = context.warmth or (style and style.warmth),
        feelingFamily = context.feelingFamily or (style and style.feelingFamily),
        selectionSalt = context.utterancePlanSalt or response.selectionID or interactionPlan.behaviorID,
    })
    if not plan then return nil, planReason end
    local realized, reason = UtterancePlan.Realize(plan)
    if not realized then return nil, reason end

    local output = copy(response)
    output.speechStyleContext = Style.PublicView(style)
    output.utterancePlan = copy(plan)
    output.utteranceRealization = copy(realized)
    output.fallback = realized.text
    output.renderPlan = {
        schemaVersion = 1, kind = "dialogue_act_plan",
        dialogueAct = plan.dialogueAct ~= "" and plan.dialogueAct or "REPLY",
        groundedFactRefs = copy(type(semanticPlan) == "table" and semanticPlan.groundedFactRefs or {}) or {},
        turns = {
            {
                id = "microplan", separator = " ", continuation = "end", offers = {},
                segments = { { kind = "literal", text = realized.text } },
            },
        },
    }
    if semanticPlan then output.plan = semanticPlan end
    output.realization = {
        family = "utterance_plan", variant = tostring(realized.constructionID or ""),
        applied = true, applicationCount = 1, neutralFallbackCount = 0,
        maxApplications = Realization.MAX_FAMILY_APPLICATIONS, compositional = true,
    }
    output.realizationFamily = "utterance_plan"
    output.realizationVariant = realized.constructionID
    output.semanticVariantID = output.selectionID
    output.speechStyleVariant = style.variant
    output.renderTemplateID = nil
    return output, "utterance_plan_realized"
end

return Comp
