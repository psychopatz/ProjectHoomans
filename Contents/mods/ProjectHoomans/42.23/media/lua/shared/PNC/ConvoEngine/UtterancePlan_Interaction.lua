-- Interaction-to-UtterancePlan mapping & Core SurfaceLexicon concept delegation slice
-- for PNC.ConvoEngine.UtterancePlan (E8B). Kahlua2-safe Lua 5.1; <= 150 LOC.

local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")

local Interaction = {}

local function contains(values, wanted)
    for _, value in ipairs(type(values) == "table" and values or {}) do
        if tostring(value) == wanted then return true end
    end
    return false
end

local STYLE_TO_REGISTER = {
    warm = { voiceRegister = "warm", warmth = "warm", feelingFamily = "positive" },
    terse = { voiceRegister = "tactical", verbosity = "terse", feelingFamily = "baseline" },
    guarded = { voiceRegister = "guarded", warmth = "cold", feelingFamily = "aversive" },
    neutral = { voiceRegister = "guarded", warmth = "steady", feelingFamily = "baseline" },
}

-- Delegates concept lexemes cleanly onto Core SurfaceLexicon (ZERO parallel concept tables).
function Interaction.ResolveCoreSurfaceConcept(concept, plan, locale)
    if type(concept) ~= "string" or concept == "" then return nil end
    if string.upper(tostring(locale or "EN")) ~= "EN" then return nil end
    if not SurfaceLexicon or type(SurfaceLexicon.PickConcept) ~= "function" then return nil end
    local styleKey = string.lower(tostring(type(plan) == "table" and plan.styleVariant or "neutral"))
    local preset = STYLE_TO_REGISTER[styleKey] or STYLE_TO_REGISTER.neutral
    local ctx = {
        npcID = type(plan) == "table" and plan.speaker or "npc",
        voiceRegister = (type(plan) == "table" and plan.voiceRegister) or preset.voiceRegister,
        profanityStyle = (type(plan) == "table" and plan.profanityStyle) or "mild",
        warmth = (type(plan) == "table" and plan.warmth) or preset.warmth,
        feelingFamily = (type(plan) == "table" and plan.feelingFamily) or preset.feelingFamily,
    }
    return SurfaceLexicon.PickConcept(concept, ctx, type(plan) == "table" and plan.selectionSalt or concept, {
        language = "EN",
        tokens = type(plan) == "table" and plan.slots or nil,
    })
end

function Interaction.attach(UtterancePlan)
    function UtterancePlan.FromInteraction(ir, interactionPlan, spec)
        ir = type(ir) == "table" and ir or {}
        interactionPlan = type(interactionPlan) == "table" and interactionPlan or {}
        spec = type(spec) == "table" and spec or {}
        local behaviorAct = string.upper(tostring(interactionPlan.behaviorAct or ""))
        local dialogueAct = string.upper(tostring(interactionPlan.dialogueAct or ""))
        local strategy, planDialogueAct, stance, lexemes = nil, dialogueAct, "NEUTRAL", {}

        if behaviorAct == "WARN" or dialogueAct == "BOUNDARY_WARNING" then
            strategy, planDialogueAct, stance = "WARN", "BOUNDARY_WARNING", "NEGATIVE"
        elseif behaviorAct == "RETALIATE_VERBALLY" or dialogueAct == "RETALIATE_VERBALLY" then
            local concepts = UtterancePlan.CanonicalLexemesFromIR(ir)
            if not contains(concepts, "PROFANITY_FUCK") then return nil, "mirror_lexeme_unavailable" end
            strategy, planDialogueAct, stance = "MIRROR", "RETORT", "NEGATIVE"
            lexemes.primary = "PROFANITY_FUCK"
        elseif behaviorAct == "DEESCALATE" or dialogueAct == "DEESCALATE" then
            strategy, stance = "DEESCALATE", "POSITIVE"
        elseif behaviorAct == "CHALLENGE" or dialogueAct == "CHALLENGE" then
            strategy, stance = "CHALLENGE", "NEGATIVE"
        elseif behaviorAct == "END_INTERACTION" or dialogueAct == "END_CONVERSATION" then
            strategy, planDialogueAct, stance = "END_CONVERSATION", "END_CONVERSATION", "NEGATIVE"
        elseif behaviorAct == "RECONCILE" then
            strategy, planDialogueAct, stance = "ACKNOWLEDGE", "ACKNOWLEDGE", "POSITIVE"
        elseif behaviorAct == "ACKNOWLEDGE_THANKS" or dialogueAct == "ACKNOWLEDGE" then
            strategy, planDialogueAct, stance = "ACKNOWLEDGE", "ACKNOWLEDGE", "POSITIVE"
        else
            return nil, "interaction_strategy_unavailable"
        end

        local plan = UtterancePlan.New({
            speaker = spec.speaker or "npc",
            target = spec.target or "player",
            dialogueAct = planDialogueAct,
            strategy = strategy,
            stance = stance,
            topic = interactionPlan.topic,
            subject = interactionPlan.subject,
            intensity = type(ir.extensions) == "table"
                and type(ir.extensions.socialFeatures) == "table"
                and ir.extensions.socialFeatures.intensity or 0,
            locale = spec.locale,
            styleVariant = spec.styleVariant,
            voiceRegister = spec.voiceRegister,
            profanityStyle = spec.profanityStyle,
            warmth = spec.warmth,
            feelingFamily = spec.feelingFamily,
            selectionSalt = spec.selectionSalt,
            fallbackContentTemplateID = interactionPlan.contentTemplateID,
            lexemes = lexemes,
            provenance = {
                interactionPlan = {
                    behaviorID = interactionPlan.behaviorID,
                    behaviorAct = interactionPlan.behaviorAct,
                    beatID = interactionPlan.beatID,
                    contentTemplateID = interactionPlan.contentTemplateID,
                },
                sourceSpeechAct = interactionPlan.sourceSpeechAct or ir.speechAct,
                sourceIntent = interactionPlan.sourceIntent or ir.intent,
            },
        })
        return plan, "interaction_plan_mapped"
    end
end

return Interaction
