-- Built-in semantic realization constructions and lexemes for UtterancePlan.
-- All surface patterns defer to ConvoEngine_realization.json via CustomTranslationManager
-- for non-EN locales (e.g. TL), using the EN strings here as canonical fallbacks.

local Catalog = {}

local CONSTRUCTIONS = {
    -- Core clause relations (PsychopatzCore)
    { "construction.en.clause_relations.add", "RELATION_ADD", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.add", "{slot:clause_left}, and {slot:clause_right}" },
    { "construction.en.clause_relations.cause", "RELATION_CAUSE", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.cause", "{slot:clause_left} because {slot:clause_right}" },
    { "construction.en.clause_relations.condition", "RELATION_CONDITION", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.condition", "{slot:clause_left} if {slot:clause_right}" },
    { "construction.en.clause_relations.consequence", "RELATION_CONSEQUENCE", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.consequence", "{slot:clause_left}, so {slot:clause_right}" },
    { "construction.en.clause_relations.contrast", "RELATION_CONTRAST", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.contrast", "{slot:clause_left}, but {slot:clause_right}" },
    { "construction.en.clause_relations.explanation", "RELATION_EXPLANATION", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.explanation", "{slot:clause_left}. That means {slot:clause_right}" },
    { "construction.en.clause_relations.sequence", "RELATION_SEQUENCE", "COMPOSE", "PsychopatzCore", "convo.construction.clause_relations.sequence", "{slot:clause_left}, then {slot:clause_right}" },

    -- Core social constructions (PsychopatzCore)
    { "construction.en.social.acknowledge", "ACKNOWLEDGE", "ACKNOWLEDGE", "PsychopatzCore", "convo.construction.social.acknowledge", "I hear you." },
    { "construction.en.social.agree", "AGREE", "AGREE", "PsychopatzCore", "convo.construction.social.agree", "Yeah, I agree." },
    { "construction.en.social.apologize", "APOLOGIZE", "APOLOGIZE", "PsychopatzCore", "convo.construction.social.apologize", "I'm {lexeme:primary}." },
    { "construction.en.social.comfort", "COMFORT", "QUESTION", "PsychopatzCore", "convo.construction.social.comfort", "What's really bothering you?" },
    { "construction.en.social.deescalate", "DEESCALATE", "DEESCALATE", "PsychopatzCore", "convo.construction.social.deescalate", "Let's calm down." },
    { "construction.en.social.disagree", "DISAGREE", "DISAGREE", "PsychopatzCore", "convo.construction.social.disagree", "No, I don't agree." },
    { "construction.en.social.ask_followup", "ASK_FOLLOWUP", "QUESTION", "PsychopatzCore", "convo.construction.social.ask_followup", "What do you mean?" },
    { "construction.en.social.ask_why", "ASK_WHY", "QUESTION", "PsychopatzCore", "convo.construction.social.ask_why", "Why would you say that?" },
    { "construction.en.social.call_bluff", "CALL_BLUFF", "HOSTILE_REMARK", "PsychopatzCore", "convo.construction.social.call_bluff", "You're all talk." },
    { "construction.en.social.challenge", "CHALLENGE", "CHALLENGE", "PsychopatzCore", "convo.construction.social.challenge", "Say that again." },
    { "construction.en.social.claim_joke", "CLAIM_JOKE", "APOLOGIZE", "PsychopatzCore", "convo.construction.social.claim_joke", "I was joking." },
    { "construction.en.social.dismiss", "DISMISS", "DISMISS", "PsychopatzCore", "convo.construction.social.dismiss", "Whatever." },
    { "construction.en.social.double_down", "DOUBLE_DOWN", "HOSTILE_REMARK", "PsychopatzCore", "convo.construction.social.double_down", "Yeah, I meant it." },
    { "construction.en.social.double_down_direct", "DOUBLE_DOWN", "HOSTILE_REMARK", "PsychopatzCore", "convo.construction.social.double_down_direct", "I meant what I said." },
    { "construction.en.social.double_down_stand", "DOUBLE_DOWN", "HOSTILE_REMARK", "PsychopatzCore", "convo.construction.social.double_down_stand", "I stand by it." },
    { "construction.en.social.disclose_name", "DISCLOSE_NAME", "INFORM", "PsychopatzCore", "convo.construction.social.disclose_name", "I'm {slot:name}." },
    { "construction.en.social.end_conversation_done", "END_CONVERSATION", "END_CONVERSATION", "PsychopatzCore", "convo.construction.social.end_conversation_done", "We're done here." },
    { "construction.en.social.end_conversation_withdraw", "END_CONVERSATION", "END_CONVERSATION", "PsychopatzCore", "convo.construction.social.end_conversation_withdraw", "I'm done with this." },
    { "construction.en.social.mirror_retort", "MIRROR", "RETORT", "PsychopatzCore", "convo.construction.social.mirror_retort", "{lexeme:primary} you too." },
    { "construction.en.social.mirror_retort_challenge", "MIRROR", "RETORT", "PsychopatzCore", "convo.construction.social.mirror_retort_challenge", "Yeah? {lexeme:primary} you too." },
    { "construction.en.social.refuse_identity", "REFUSE_IDENTITY", "REFUSE", "PsychopatzCore", "convo.construction.social.refuse_identity", "I'd rather not say." },
    { "construction.en.social.contextual_accept", "ACCEPT", "ACCEPT", "PsychopatzCore", "convo.construction.social.contextual_accept", "Yes, I accept." },
    { "construction.en.social.contextual_refuse", "REFUSE", "REFUSE", "PsychopatzCore", "convo.construction.social.contextual_refuse", "No, I'll pass." },
    { "construction.en.social.contextual_thank", "THANK", "THANK", "PsychopatzCore", "convo.construction.social.contextual_thank", "Thank you." },
    { "construction.en.social.warn_consequence", "WARN", "BOUNDARY_WARNING", "PsychopatzCore", "convo.construction.social.warn_consequence", "Keep talking like that and we're going to have a problem." },
    { "construction.en.social.warn_direct", "WARN", "BOUNDARY_WARNING", "PsychopatzCore", "convo.construction.social.warn_direct", "Don't talk to me like that." },
    { "construction.en.social.warn_mouth", "WARN", "BOUNDARY_WARNING", "PsychopatzCore", "convo.construction.social.warn_mouth", "Watch your mouth." },
    { "construction.en.social.warn_stop", "WARN", "BOUNDARY_WARNING", "PsychopatzCore", "convo.construction.social.warn_stop", "Cut that out." },
    { "construction.en.social.wellbeing_negative", "WELLBEING_NEGATIVE", "INFORM", "PsychopatzCore", "convo.construction.social.wellbeing_negative", "I've had better days." },
    { "construction.en.social.wellbeing_neutral", "WELLBEING_NEUTRAL", "INFORM", "PsychopatzCore", "convo.construction.social.wellbeing_neutral", "I'm doing okay." },
    { "construction.en.social.wellbeing_positive", "WELLBEING_POSITIVE", "INFORM", "PsychopatzCore", "convo.construction.social.wellbeing_positive", "I'm doing pretty good." },

    -- Combat injury realizations (ProjectHoomans)
    { "construction.en.combat_injury.dressing", "INJURY_DRESSING", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.dressing", "my {lexeme:wound_part} is bandaged" },
    { "construction.en.combat_injury.dressing_dressing_dirty", "INJURY_DRESSING_DRESSING_DIRTY", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.dressing_dressing_dirty", "the bandage on my {lexeme:wound_part} is dirty" },
    { "construction.en.combat_injury.mobility_explicit", "INJURY_MOBILITY_EXPLICIT", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.mobility_explicit", "the injury on my {lexeme:wound_part} is slowing me down" },
    { "construction.en.combat_injury.mobility_reference", "INJURY_MOBILITY_REFERENCE", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.mobility_reference", "it's slowing me down" },
    { "construction.en.combat_injury.self_dressing_material", "INJURY_SELF_DRESSING_MATERIAL", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.self_dressing_material", "I dressed the wound with {lexeme:treatment_material}" },
    { "construction.en.combat_injury.self_dressing_material_dressing_dirty", "INJURY_SELF_DRESSING_MATERIAL_DRESSING_DIRTY", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.self_dressing_material_dressing_dirty", "I dressed the wound with {lexeme:treatment_material}, and the dressing is dirty now" },
    { "construction.en.combat_injury.self_splint_material", "INJURY_SELF_SPLINT_MATERIAL", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.self_splint_material", "I used {lexeme:treatment_material} to hold the fracture still" },
    { "construction.en.combat_injury.visible_dressing_material", "INJURY_VISIBLE_DRESSING_MATERIAL", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.visible_dressing_material", "Looks like you covered the wound with {lexeme:treatment_material}" },
    { "construction.en.combat_injury.visible_dressing_material_dressing_dirty", "INJURY_VISIBLE_DRESSING_MATERIAL_DRESSING_DIRTY", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.visible_dressing_material_dressing_dirty", "That dressing looks dirty. Looks like you used {lexeme:treatment_material}" },
    { "construction.en.combat_injury.visible_splint_material", "INJURY_VISIBLE_SPLINT_MATERIAL", "INFORM", "ProjectHoomans", "convo.construction.combat_injury.visible_splint_material", "Looks like you have {lexeme:treatment_material}" },
}

local LEXEMES = {
    -- Core social lexemes
    { "lexeme.social.agreement.yes", "AGREEMENT_YES", "PsychopatzCore", "convo.lexeme.social.agreement.yes", "yeah" },
    { "lexeme.social.apology.sorry", "APOLOGY_SORRY", "PsychopatzCore", "convo.lexeme.social.apology.sorry", "sorry" },
    { "lexeme.social.disagreement.no", "DISAGREEMENT_NO", "PsychopatzCore", "convo.lexeme.social.disagreement.no", "no" },
    { "lexeme.social.profanity.fuck", "PROFANITY_FUCK", "PsychopatzCore", "convo.lexeme.social.profanity.fuck", "fuck", { "fuck", "fuck you", "fuck u", "f*ck you", "f**k you", "f*** you" } },

    -- Combat injury lexemes
    { "lexeme.combat_injury.foot", "COMBAT_INJURY_FOOT", "ProjectHoomans", "convo.lexeme.combat_injury.foot", "foot" },
    { "lexeme.combat_injury.groin", "COMBAT_INJURY_GROIN", "ProjectHoomans", "convo.lexeme.combat_injury.groin", "groin" },
    { "lexeme.combat_injury.shin", "COMBAT_INJURY_SHIN", "ProjectHoomans", "convo.lexeme.combat_injury.shin", "shin" },
    { "lexeme.combat_injury.thigh", "COMBAT_INJURY_THIGH", "ProjectHoomans", "convo.lexeme.combat_injury.thigh", "thigh" },
    { "lexeme.combat_injury.material_adhesive_bandage", "COMBAT_TREATMENT_ADHESIVE_BANDAGE", "ProjectHoomans", "convo.lexeme.combat_injury.material_adhesive_bandage", "an adhesive bandage" },
    { "lexeme.combat_injury.material_bandage", "COMBAT_TREATMENT_BANDAGE", "ProjectHoomans", "convo.lexeme.combat_injury.material_bandage", "a bandage" },
    { "lexeme.combat_injury.material_branch_splint", "COMBAT_TREATMENT_BRANCH_SPLINT", "ProjectHoomans", "convo.lexeme.combat_injury.material_branch_splint", "a branch for a splint" },
    { "lexeme.combat_injury.material_crafted_splint", "COMBAT_TREATMENT_CRAFTED_SPLINT", "ProjectHoomans", "convo.lexeme.combat_injury.material_crafted_splint", "a splint" },
    { "lexeme.combat_injury.material_denim_strip", "COMBAT_TREATMENT_DENIM_STRIP", "ProjectHoomans", "convo.lexeme.combat_injury.material_denim_strip", "a strip of denim" },
    { "lexeme.combat_injury.material_leather_strip", "COMBAT_TREATMENT_LEATHER_STRIP", "ProjectHoomans", "convo.lexeme.combat_injury.material_leather_strip", "a strip of leather" },
    { "lexeme.combat_injury.material_plank_splint", "COMBAT_TREATMENT_PLANK_SPLINT", "ProjectHoomans", "convo.lexeme.combat_injury.material_plank_splint", "a plank for a splint" },
    { "lexeme.combat_injury.material_rag", "COMBAT_TREATMENT_RAG", "ProjectHoomans", "convo.lexeme.combat_injury.material_rag", "a strip of cloth" },
    { "lexeme.combat_injury.material_sterile_bandage", "COMBAT_TREATMENT_STERILE_BANDAGE", "ProjectHoomans", "convo.lexeme.combat_injury.material_sterile_bandage", "a sterile bandage" },
    { "lexeme.combat_injury.material_sterile_rag", "COMBAT_TREATMENT_STERILE_RAG", "ProjectHoomans", "convo.lexeme.combat_injury.material_sterile_rag", "a sterilized strip of cloth" },
    { "lexeme.combat_injury.material_stick_splint", "COMBAT_TREATMENT_STICK_SPLINT", "ProjectHoomans", "convo.lexeme.combat_injury.material_stick_splint", "a stick for a splint" },
}

function Catalog.Register(registerRecord, parseTemplateTokens)
    for i = 1, #CONSTRUCTIONS do
        local row = CONSTRUCTIONS[i]
        registerRecord({
            id = row[1],
            type = "construction",
            strategy = row[2],
            dialogueAct = row[3],
            owner = row[4],
            locale = "EN",
            translationKey = row[5],
            pattern = row[6],
            tokens = parseTemplateTokens(row[6]),
        })
    end
    for i = 1, #LEXEMES do
        local row = LEXEMES[i]
        registerRecord({
            id = row[1],
            type = "lexeme",
            concept = row[2],
            owner = row[3],
            translationKey = row[4],
            fallback = row[5],
            aliases = row[6],
        })
    end
end

return Catalog
