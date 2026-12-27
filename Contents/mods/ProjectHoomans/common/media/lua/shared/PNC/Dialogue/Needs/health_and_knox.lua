-- Consolidated ProjectHoomans health, bleeding, medical bite, and Knox virus pools.
-- Replaces: health_needs, medical_bleed, knox_virus.
-- Forthcoming admits early wounds/symptoms honestly; Withdrawn denies/deflects.
-- Critical bleeding/Knox/delirium lines are raw, unchained overrides.
-- Pure ASCII, 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function feel3(prefix, defLine, posLine, avrLine)
    return {
        { id = prefix .. "_pos", when = { feelingFamily = "positive" }, lines = { posLine } },
        { id = prefix .. "_avr", when = { feelingFamily = "aversive" }, lines = { avrLine } },
        { id = prefix, tier = "fallback", lines = { defLine } },
    }
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["flow.needs.exchange"] = { feelingPolicy = "utility" },
        ["semantic.companion.need_request"] = { feelingPolicy = "contextual" },
        ["semantic.question.medical_bite.positive"] = { feelingPolicy = "contextual" },
        ["semantic.question.medical_bite.negative"] = { feelingPolicy = "contextual" },
        ["semantic.question.medical_bite.unknown"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress.call"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress.update"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress.repeat"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress.teammate"] = { feelingPolicy = "contextual" },
        ["semantic.medical.distress.treatment"] = { feelingPolicy = "contextual" },
        ["semantic.medical.care.assisted"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["flow.needs.exchange"] = {
            { id = "hk_fne_def", tier = "fallback", lines = { "Do you need anything?" } },
        },
        ["flow.needs.exchange.completed"] = {
            { id = "hk_fnec_grt", when = { feeling = "grateful" }, lines = { "Seriously, thank you - you're a lifesaver." } },
            { id = "hk_fnec_pos", when = { feelingFamily = "positive" }, lines = { "Appreciate it - really helps a lot." } },
            { id = "hk_fnec_avr", when = { feelingFamily = "aversive" }, lines = { "Yeah, thanks. That'll do." } },
            { id = "hk_fnec_def", tier = "fallback", lines = { "Thanks, that helps." } },
        },

        ["question.health_state.healthy"] = {
            { id = "hk_hsh_g", when = { feelingFamily = "aversive" }, lines = { "I'm fine. Don't make a thing of it." } },
            { id = "hk_hsh_t", when = { topic = "terse" }, lines = { "I'm okay." } },
            { id = "hk_hsh_w", when = { feelingFamily = "positive" }, lines = { "I'm doing okay. Thanks for checking in." } },
            { id = "hk_hsh_n", tier = "fallback", lines = { "I'm doing okay." } },
        },
        ["question.health_state.injured"] = {
            { id = "hk_hsi_forth", when = { traits = { "Forthcoming" } }, lines = { "I'm hurt - took a bad hit and shouldn't hide it. Could use a bandage." } },
            { id = "hk_hsi_with", when = { traits = { "Withdrawn" } }, lines = { "I'm fine. Just a scrape, drop it." } },
            { id = "hk_hsi_afr", when = { feeling = "afraid" }, lines = { "I'm hurt pretty bad... please help me patch this up." } },
            { id = "hk_hsi_g", when = { feelingFamily = "aversive" }, lines = { "I'm hurt. Give me space." } },
            { id = "hk_hsi_t", when = { topic = "terse" }, lines = { "I'm hurt." } },
            { id = "hk_hsi_w", when = { feelingFamily = "positive" }, lines = { "I'm hurt, but I'm managing. Thanks for asking." } },
            { id = "hk_hsi_n", tier = "fallback", lines = { "I'm hurt, but I'm managing." } },
        },
        ["question.health_state.unknown"] = {
            { id = "hk_hsu_g", when = { feelingFamily = "aversive" }, lines = { "I can't confirm that." } },
            { id = "hk_hsu_t", when = { topic = "terse" }, lines = { "Can't confirm." } },
            { id = "hk_hsu_w", when = { feelingFamily = "positive" }, lines = { "I can't confirm it right now, but thanks for asking." } },
            { id = "hk_hsu_n", tier = "fallback", lines = { "I can't confirm my health status right now." } },
        },

        ["question.wellbeing.dataset.getting_by"] = {
            { id = "hk_wbg_sad", when = { feeling = "sad" }, lines = { "Trying to hold it together... some days weigh heavier than others." } },
            { id = "hk_wbg_g", when = { feelingFamily = "aversive" }, lines = { "I'm getting by. Leave it there." } },
            { id = "hk_wbg_t", when = { topic = "terse" }, lines = { "Getting by." } },
            { id = "hk_wbg_w", when = { feelingFamily = "positive" }, lines = { "I'm getting by. Thanks for asking." } },
            { id = "hk_wbg_n", tier = "fallback", lines = { "I'm getting by, one day at a time. How about you?" } },
        },
        ["question.wellbeing.default"] = {
            { id = "hk_wbd_sad", when = { feeling = "sad" }, lines = { "Feeling pretty low today, honestly. Still hanging on." } },
            { id = "hk_wbd_g", when = { feelingFamily = "aversive" }, lines = { "I'm managing. Don't press me." } },
            { id = "hk_wbd_t", when = { topic = "terse" }, lines = { "I'm okay." } },
            { id = "hk_wbd_w", when = { feelingFamily = "positive" }, lines = { "I'm doing okay. Thanks for asking." } },
            { id = "hk_wbd_n", tier = "fallback", lines = { "I'm okay. How about you?" } },
        },
        ["question.wellbeing.fatigue"] = feel3("hk_wb_fat", "I'm worn out, but I can still manage.", "Beat to hell, honestly - thanks for checking on me.", "Exhausted. Let's not drag this out."),
        ["question.wellbeing.fatigue_alt"] = feel3("hk_wb_fata", "I'm tired. A little rest would help.", "Running low on steam - a breather sounds good right now.", "I'm tired. Quit poking at me."),
        ["question.wellbeing.follow_up.responses"] = feel3("hk_wb_fu", "Doing okay, all things considered.", "Holding up alright - glad we're looking out for each other.", "Getting by. Nothing else to add."),
        ["question.wellbeing.hunger"] = feel3("hk_wb_hun", "I'm pretty hungry, if I'm honest. Do you have anything to eat?", "Stomach's growling - wouldn't say no if you've got a snack to spare.", "Starving out here. Got any food or not?"),
        ["question.wellbeing.hunger_alt"] = feel3("hk_wb_huna", "I'm getting hungry. Could you spare something to eat?", "Could really go for a bite if you've got extra.", "Need food soon. Don't suppose you're sharing."),
        ["question.wellbeing.injured"] = {
            { id = "hk_wbi_afr", when = { feeling = "afraid" }, lines = { "Hurting pretty bad... hoping this heals clean." } },
            { id = "hk_wbi_g", when = { feelingFamily = "aversive" }, lines = { "I'm hurt. That's all I can say." } },
            { id = "hk_wbi_t", when = { topic = "terse" }, lines = { "I'm hurt. I can manage." } },
            { id = "hk_wbi_w", when = { feelingFamily = "positive" }, lines = { "I took a hit, but I'm steady enough to keep going." } },
            { id = "hk_wbi_n", tier = "fallback", lines = { "A little banged up, but I'll manage." } },
        },
        ["question.wellbeing.panic"] = {
            { id = "hk_wb_pan_afr", when = { feeling = "afraid" }, lines = { "Heart's hammering out of my chest... I can't calm down." } },
            { id = "hk_wb_pan_pos", when = { feelingFamily = "positive" }, lines = { "Still rattled, though having you nearby helps." } },
            { id = "hk_wb_pan", tier = "fallback", lines = { "I'm pretty shaken up right now." } },
        },
        ["question.wellbeing.stress"] = feel3("hk_wb_str", "I'm tense, but I can keep going.", "Nerves are frayed, though talking helps a little.", "Edge is wearing thin. Give me room."),
        ["question.wellbeing.thirst"] = feel3("hk_wb_thi", "I'm pretty thirsty. Could you spare some water?", "Throat's bone dry - hate to ask, got any spare water?", "Parched out here. Got water or not?"),
        ["question.wellbeing.thirst_alt"] = feel3("hk_wb_thia", "I could really use a drink. Do you have any water?", "A sip of clean water would save my life right now.", "Need water. Any left?"),

        -- Bleeding and Knox virus extensions on semantic.companion.need_request
        ["semantic.companion.need_request"] = {
            -- Bleeding (raw critical override)
            { id = "hk_req_bld_crit", tier = "override", when = { combatReactionRole = "request_bleed", needUrgency = { "critical", "emergency" } }, lines = { "I'm bleeding out! Stop and help me bandage this right now!" } },
            { id = "hk_req_bld_med", when = { combatReactionRole = "request_bleed", needUrgency = { "medium", "moderate" } }, lines = { "This cut won't stop bleeding. Mind if I stop to wrap it up?" } },
            { id = "hk_req_bld_low", when = { combatReactionRole = "request_bleed", needUrgency = "light" }, lines = { "Small scrape bleeding a bit - might put a clean rag on it." } },
            { id = "hk_req_bld_def", when = { combatReactionRole = "request_bleed" }, lines = { "I'm bleeding - need a second to bandage up." } },

            { id = "hk_slf_bld_crit_g", tier = "override", when = { combatReactionRole = "self_bleed", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Too much blood - head's spinning, I need a bandage now!" } },
            { id = "hk_slf_bld_crit", tier = "override", when = { combatReactionRole = "self_bleed", needUrgency = { "critical", "emergency" } }, lines = { "I'm losing too much blood - need bandages right now!", "My hands are soaked - can't stop the bleeding!" } },
            { id = "hk_slf_bld_med", when = { combatReactionRole = "self_bleed", needUrgency = { "medium", "moderate" } }, lines = { "This wound's still bleeding through - need a clean bandage soon." } },
            { id = "hk_slf_bld_low", when = { combatReactionRole = "self_bleed", needUrgency = "light" }, lines = { "Just a light cut - should clean it when I get a chance." } },
            { id = "hk_slf_bld_def", when = { combatReactionRole = "self_bleed" }, lines = { "I'm bleeding - need to get this wrapped up soon." } },

            { id = "hk_re_bld_crit_w", tier = "override", when = { combatReactionRole = "reassure_bleed", needUrgency = { "critical", "emergency" }, socialStyle = { "warm", "friendly", "protective" } }, lines = { "Hold pressure on it! Stay with me - getting you bandaged right now!" } },
            { id = "hk_re_bld_crit", tier = "override", when = { combatReactionRole = "reassure_bleed", needUrgency = { "critical", "emergency" } }, lines = { "Keep pressure on the wound - don't black out! We'll get a rag on it!" } },
            { id = "hk_re_bld_med", when = { combatReactionRole = "reassure_bleed", needUrgency = { "medium", "moderate" } }, lines = { "Don't let that bleed too long - let's get a clean dressing on it." } },
            { id = "hk_re_bld_def", when = { combatReactionRole = "reassure_bleed" }, lines = { "Hang in there - we'll get that patched up." } },

            -- Knox stage 1 (light): Forthcoming admits honestly; Withdrawn deflects
            { id = "hk_knox_l_forth", when = { combatReactionRole = "self_knox_light", traits = { "Forthcoming" } }, lines = { "Hey... I should tell you now. I'm sweating cold and feeling queasy. Don't want to hide it." } },
            { id = "hk_knox_l_with", when = { combatReactionRole = "self_knox_light", traits = { "Withdrawn" } }, lines = { "Probably just a bad fever. Leave me alone, I'm fine." } },
            { id = "hk_knox_l_g", when = { combatReactionRole = "self_knox_light", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Stomach's turning and I can't stop sneezing. Don't look at me like that." } },
            { id = "hk_knox_l_def", when = { combatReactionRole = "self_knox_light" }, lines = { "My head's spinning and I can't stop sneezing - I don't feel right.", "Sweating cold and feeling queasy... something's wrong." } },

            -- Knox stage 2 (medium)
            { id = "hk_knox_m_forth", when = { combatReactionRole = "self_knox_medium", traits = { "Forthcoming" } }, lines = { "I can't hide this anymore - my skin's on fire and I can barely breathe. Keep clear of me." } },
            { id = "hk_knox_m_with", when = { combatReactionRole = "self_knox_medium", traits = { "Withdrawn" } }, lines = { "Stay back! It's just a cough - don't crowd me." } },
            { id = "hk_knox_m_g", when = { combatReactionRole = "self_knox_medium", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Can't catch my breath! Stay back - I'm burning up!" } },
            { id = "hk_knox_m_def", when = { combatReactionRole = "self_knox_medium" }, lines = { "I can barely breathe - skin's on fire. Please tell me I'm not turning.", "Can't stop shaking and coughing..." } },

            -- Knox stage 3 (critical): raw delirium override
            { id = "hk_knox_c_g", tier = "override", when = { combatReactionRole = "self_knox_critical", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Head's screaming - get away from me before I snap!" } },
            { id = "hk_knox_c_def", tier = "override", when = { combatReactionRole = "self_knox_critical" }, lines = { "I can't think straight - stay back! I'm losing it!", "Oh god, I'm turning - run!" } },

            -- Bystander Knox reactions
            { id = "hk_rk_l_w", when = { combatReactionRole = "react_knox_light", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Take it easy - maybe it's just a normal cold. We'll keep an eye on you." } },
            { id = "hk_rk_l_g", when = { combatReactionRole = "react_knox_light", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Wait a second... did you get scratched? Don't lie to us." } },
            { id = "hk_rk_l_def", when = { combatReactionRole = "react_knox_light" }, lines = { "You don't look great... let's hope that's just a bug and not the Knox." } },
            { id = "hk_rk_m_w", when = { combatReactionRole = "react_knox_medium", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Breathe slow, I'm right here - we won't abandon you." } },
            { id = "hk_rk_m_g", when = { combatReactionRole = "react_knox_medium", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Back up! You're burning up - keep your distance from the group!" } },
            { id = "hk_rk_m_def", when = { combatReactionRole = "react_knox_medium" }, lines = { "That cough sounds bad. Give us a little space while we figure this out." } },
            { id = "hk_rk_c_w", tier = "override", when = { combatReactionRole = "react_knox_critical", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Fight it - look at me! Stay with us!" } },
            { id = "hk_rk_c_g", tier = "override", when = { combatReactionRole = "react_knox_critical", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Weapons ready! Stay back!" } },
            { id = "hk_rk_c_def", tier = "override", when = { combatReactionRole = "react_knox_critical" }, lines = { "Step back right now!" } },
            { id = "hk_rk_chime", when = { combatReactionRole = "react_knox_chime" }, lines = { "Stay alert everybody, watch their hands!", "Don't crowd them - give them space!" } },

            -- Infected replies to 3-stance choices
            { id = "hk_kr_comf_c", tier = "override", when = { combatReactionRole = "knox_reply_comfort", needUrgency = { "critical", "emergency" } }, lines = { "Promise me if I lose myself, you won't let me hurt anyone..." } },
            { id = "hk_kr_comf", when = { combatReactionRole = "knox_reply_comfort" }, lines = { "Thanks... it means everything knowing I'm not alone in this." } },
            { id = "hk_kr_dist_c", tier = "override", when = { combatReactionRole = "knox_reply_distance", needUrgency = { "critical", "emergency" } }, lines = { "You're right... I'll stay back. Don't let me get close." } },
            { id = "hk_kr_dist", when = { combatReactionRole = "knox_reply_distance" }, lines = { "I understand... I'll keep my distance so nobody else gets sick." } },
            { id = "hk_kr_conf_c", tier = "override", when = { combatReactionRole = "knox_reply_confront", needUrgency = { "critical", "emergency" } }, lines = { "I'm trying to hold on - stay back, I didn't ask for this!" } },
            { id = "hk_kr_conf", when = { combatReactionRole = "knox_reply_confront" }, lines = { "Don't talk to me like I'm already dead. I'm still human!" } },

            -- Critical Knox (>=90%) firearm resolution sequence
            { id = "hk_sr_w", when = { combatReactionRole = "suicide_resolve", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "listener.name" } }, lines = { "{listener.name}... I can feel it taking my mind. Let me go out as myself." } },
            { id = "hk_sr_g", when = { combatReactionRole = "suicide_resolve", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "slot.weapon" } }, lines = { "Don't look. My hands are still mine for one last minute, and I'm using this {slot.weapon}." } },
            { id = "hk_sr_def", when = { combatReactionRole = "suicide_resolve" }, lines = { "I'm losing myself. I'm ending this before I become one of them." } },
            { id = "hk_srs_g", when = { combatReactionRole = "suicide_resolve_solo", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Not turning into one of those things. Going out on my own terms." } },
            { id = "hk_srs_def", when = { combatReactionRole = "suicide_resolve_solo" }, lines = { "Nobody left to hurt if I stop it right now... goodbye." } },
            { id = "hk_si_w", when = { combatReactionRole = "suicide_intervene", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "target.name", "slot.weapon" } }, lines = { "No - {target.name}, put the {slot.weapon} down! Please, don't do this!" } },
            { id = "hk_si_g", when = { combatReactionRole = "suicide_intervene", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "target.name", "slot.weapon" } }, lines = { "Hold on, {target.name} - drop the {slot.weapon}! Think for a second!" } },
            { id = "hk_si_def", when = { combatReactionRole = "suicide_intervene", requiresTokens = { "target.name", "slot.weapon" } }, lines = { "Wait - {target.name}, stop! Put the {slot.weapon} down!" } },
            { id = "hk_sin_w", when = { combatReactionRole = "suicide_insist", socialStyle = { "warm", "friendly", "protective" } }, lines = { "There's no cure... please, don't make me wake up as a monster." } },
            { id = "hk_sin_g", when = { combatReactionRole = "suicide_insist", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Step back. Either I do it now, or you put me down later." } },
            { id = "hk_sin_def", when = { combatReactionRole = "suicide_insist" }, lines = { "You know there's no coming back from this. Let me go out human." } },
            { id = "hk_sc_w", when = { combatReactionRole = "suicide_comply", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "target.name" } }, lines = { "Okay, {target.name}... I won't stop you. Rest easy, my friend." } },
            { id = "hk_sc_g", when = { combatReactionRole = "suicide_comply", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "target.name" } }, lines = { "Damn it. Alright, {target.name}. I'll step back. Make it quick." } },
            { id = "hk_sc_def", when = { combatReactionRole = "suicide_comply", requiresTokens = { "target.name" } }, lines = { "Okay, {target.name}. I understand. Rest in peace." } },
            { id = "hk_sm_w", when = { combatReactionRole = "suicide_mourn", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "target.name", "target.he_she" } }, lines = { "Goodbye, {target.name}. At least {target.he_she} didn't turn." } },
            { id = "hk_sm_g", when = { combatReactionRole = "suicide_mourn", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "target.name", "target.his_her" } }, lines = { "Damn this world. {target.name} went out on {target.his_her} own terms." } },
            { id = "hk_sm_def", when = { combatReactionRole = "suicide_mourn", requiresTokens = { "target.name", "target.he_she" } }, lines = { "Rest in peace, {target.name}. At least {target.he_she} went out human." } },
            { id = "hk_smc_w", when = { combatReactionRole = "suicide_mourn_chime", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "target.name", "target.he_she" } }, lines = { "Poor {target.name} - {target.he_she} was brave right to the end." } },
            { id = "hk_smc_g", when = { combatReactionRole = "suicide_mourn_chime", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "target.him_her" } }, lines = { "Nothing left to do for {target.him_her} now. Keep moving before the shot draws deadheads." } },
            { id = "hk_smc_def", when = { combatReactionRole = "suicide_mourn_chime", requiresTokens = { "target.name" } }, lines = { "Rest easy, {target.name}." } },
        },

        -- Canonical semantic.question.medical_bite.*
        ["semantic.question.medical_bite.positive"] = {
            { id = "hk_smb_p_afr", when = { feeling = "afraid" }, lines = { "Yes... it bit me. Please don't shoot me yet." } },
            { id = "hk_smb_p_sad", when = { feeling = "sad" }, lines = { "Yeah... I got bit. Guess my luck finally ran out." } },
            { id = "hk_smb_p_gui", when = { feeling = "guilty" }, lines = { "I got bit... I should have told you sooner. Step back." } },
            { id = "hk_smb_p_forth", when = { traits = { "Forthcoming" } }, lines = { "Yeah... I'm bitten. You deserve to know right now before it gets worse." } },
            { id = "hk_smb_p_with", when = { traits = { "Withdrawn" } }, lines = { "I said leave it alone. It's not your problem." } },
            { id = "hk_smb_p_g", when = { socialStyle = { "guarded", "hostile" } }, lines = { "Yes. I've been bitten. That's all." } },
            { id = "hk_smb_p_t", when = { topic = "terse" }, lines = { "Yes. I've been bitten." } },
            { id = "hk_smb_p_w", when = { socialStyle = { "warm", "friendly", "protective" } }, lines = { "Yes. I've been bitten, and I appreciate you checking." } },
            { id = "hk_smb_p_def", tier = "fallback", lines = { "Yes, I've been bitten." } },
        },
        ["semantic.question.medical_bite.negative"] = {
            { id = "hk_smb_n_ang", when = { feeling = "angry" }, lines = { "No bite! Quit checking me like I'm already dead." } },
            { id = "hk_smb_n_pos", when = { feelingFamily = "positive" }, lines = { "Clean skin - no bites, thank goodness!" } },
            { id = "hk_smb_n_g", when = { socialStyle = { "guarded", "hostile" } }, lines = { "No bite. Leave it there." } },
            { id = "hk_smb_n_t", when = { topic = "terse" }, lines = { "No bite." } },
            { id = "hk_smb_n_w", when = { socialStyle = { "warm", "friendly", "protective" } }, lines = { "No, I don't have a recorded bite. Thanks for checking." } },
            { id = "hk_smb_n_def", tier = "fallback", lines = { "No, I don't have a recorded bite." } },
        },
        ["semantic.question.medical_bite.unknown"] = {
            { id = "hk_smb_u_afr", when = { feeling = "afraid" }, lines = { "I honestly can't tell if teeth broke skin... hope not." } },
            { id = "hk_smb_u_sus", when = { feeling = "suspicious" }, lines = { "Why are you staring at my arms? I don't know yet." } },
            { id = "hk_smb_u_g", when = { socialStyle = { "guarded", "hostile" } }, lines = { "I can't confirm that. Don't press me." } },
            { id = "hk_smb_u_t", when = { topic = "terse" }, lines = { "Can't confirm." } },
            { id = "hk_smb_u_w", when = { socialStyle = { "warm", "friendly", "protective" } }, lines = { "I can't confirm it, but thanks for checking." } },
            { id = "hk_smb_u_def", tier = "fallback", lines = { "I can't confirm whether I've been bitten." } },
        },

        -- Canonical semantic.medical.distress* & assisted care
        ["semantic.medical.distress"] = {
            { id = "hk_md_mercy", when = { downedNeed = "mercy" }, lines = { "Please. Help with this wound - don't let me die." } },
            { id = "hk_md_urg", tier = "override", when = { downedNeed = { "bleedout", "rescue" } }, lines = { "I'm hurt! Need help now!" } },
            { id = "hk_md_afr", when = { feeling = "afraid" }, lines = { "Please, it hurts so bad - don't leave me here!" } },
            { id = "hk_md_ang", when = { feeling = "angry" }, lines = { "Damn it, I'm down - get over here and help!" } },
            { id = "hk_md_def", tier = "fallback", lines = { "I need help with this wound." } },
        },
        ["semantic.medical.distress.call"] = {
            { id = "hk_mdc_mauled", tier = "override", when = { downedVitalityPhase = "mauled" }, lines = { "GET IT OFF ME! IT'S TEARING INTO ME!", "HELP! THEY'RE ALL OVER ME!" } },
            { id = "hk_mdc_hostile", tier = "override", when = { downedAudience = "hostile" }, lines = { "Stay back! I'm down - just leave me alone!", "Don't come any closer - I'm done fighting!" } },
            { id = "hk_mdc_crit", tier = "override", when = { downedVitalityPhase = "critical" }, lines = { "Vision's going dark... don't leave me here...", "I can't... hold on much longer..." } },
            { id = "hk_mdc_stab", when = { downedVitalityPhase = "stabilized" }, lines = { "Bleeding stopped... just need a hand getting up." } },
            { id = "hk_mdc_mercy", when = { downedNeed = "mercy" }, lines = { "Please... not going to make it. Don't let me turn." } },
            { id = "hk_mdc_bld", tier = "override", when = { downedNeed = "bleedout" }, lines = { "Bleeding out over here! Help me!" } },
            { id = "hk_mdc_bnd", when = { downedNeed = "bandage" }, lines = { "Hurt and down! Need a bandage!" } },
            { id = "hk_mdc_res", tier = "override", when = { downedNeed = "rescue" }, lines = { "Can't get up - somebody pull me out!" } },
            { id = "hk_mdc_deh", when = { downedNeed = "dehydration" }, lines = { "Need water... can barely move." } },
            { id = "hk_mdc_str", when = { downedNeed = "starvation" }, lines = { "Starving... no strength to stand." } },
            { id = "hk_mdc_exh", when = { downedNeed = "exhaustion" }, lines = { "Completely spent... give me a hand up." } },
            { id = "hk_mdc_afr", when = { feeling = "afraid" }, lines = { "Please - anybody! I can't get up, help me!" } },
            { id = "hk_mdc_def", tier = "fallback", lines = { "I'm down! Somebody help me!" } },
        },
        ["semantic.medical.distress.update"] = {
            { id = "hk_mdu_mauled", tier = "override", when = { downedVitalityPhase = "mauled" }, lines = { "GET THEM OFF ME! THEY'RE EATING ME ALIVE!", "SHOOT IT! IT'S BITING RIGHT THROUGH ME!" } },
            { id = "hk_mdu_hostile", tier = "override", when = { downedAudience = "hostile" }, lines = { "Just walk away - I'm not getting up!", "Leave me here... I don't want any more of this!" } },
            { id = "hk_mdu_crit", tier = "override", when = { downedVitalityPhase = "critical" }, lines = { "Everything's fading... please hurry...", "Can't feel my hands... stay with me..." } },
            { id = "hk_mdu_fade", when = { downedVitalityPhase = "fading" }, lines = { "Losing too much blood... hurry, please!", "Getting cold down here - somebody grab me!" } },
            { id = "hk_mdu_stab", when = { downedVitalityPhase = "stabilized" }, lines = { "Bandages are holding... just need a minute to stand." } },
            { id = "hk_mdu_mercy", when = { downedNeed = "mercy" }, lines = { "Getting worse... don't leave me like this." } },
            { id = "hk_mdu_bld", tier = "override", when = { downedNeed = "bleedout" }, lines = { "Still losing blood - hurry!" } },
            { id = "hk_mdu_bnd", when = { downedNeed = "bandage" }, lines = { "Still down and waiting for a patch." } },
            { id = "hk_mdu_res", when = { downedNeed = "rescue" }, lines = { "Still pinned down here - need a hand!" } },
            { id = "hk_mdu_deh", when = { downedNeed = "dehydration" }, lines = { "Still need water before I pass out." } },
            { id = "hk_mdu_str", when = { downedNeed = "starvation" }, lines = { "Still weak - need food soon." } },
            { id = "hk_mdu_exh", when = { downedNeed = "exhaustion" }, lines = { "Still trying to catch my breath down here." } },
            { id = "hk_mdu_afr", when = { feeling = "afraid" }, lines = { "Please hurry - I can't stay on the ground much longer!" } },
            { id = "hk_mdu_def", tier = "fallback", lines = { "Still down here - don't forget about me!" } },
        },
        ["semantic.medical.distress.repeat"] = {
            { id = "hk_mdr_mauled", tier = "override", when = { downedVitalityPhase = "mauled" }, lines = { "HELP! GET THIS THING OFF ME!", "PLEASE! THEY'RE TEARING ME APART!" } },
            { id = "hk_mdr_hostile", tier = "override", when = { downedAudience = "hostile" }, lines = { "Stay away from me... I'm finished!", "Quit staring and leave me alone!" } },
            { id = "hk_mdr_crit", tier = "override", when = { downedVitalityPhase = "critical" }, lines = { "I'm slipping away... don't let me die out here...", "Last breath... somebody help..." } },
            { id = "hk_mdr_fade", when = { downedVitalityPhase = "fading" }, lines = { "Head's spinning... running out of time here!", "Still bleeding... getting weak..." } },
            { id = "hk_mdr_stab", when = { downedVitalityPhase = "stabilized" }, lines = { "Bleeding's stopped... give me a pull when it's clear." } },
            { id = "hk_mdr_mercy", when = { downedNeed = "mercy" }, lines = { "Please... end it before it's too late." } },
            { id = "hk_mdr_bld", tier = "override", when = { downedNeed = "bleedout" }, lines = { "Running out of time - stop the bleeding!" } },
            { id = "hk_mdr_bnd", when = { downedNeed = "bandage" }, lines = { "Still need these wounds patched! Hurry!" } },
            { id = "hk_mdr_res", when = { downedNeed = "rescue" }, lines = { "Over here! Still can't get clear!" } },
            { id = "hk_mdr_deh", when = { downedNeed = "dehydration" }, lines = { "Water... please, anything to drink." } },
            { id = "hk_mdr_str", when = { downedNeed = "starvation" }, lines = { "Please, need something to eat." } },
            { id = "hk_mdr_exh", when = { downedNeed = "exhaustion" }, lines = { "Still can't stand on my own." } },
            { id = "hk_mdr_afr", when = { feeling = "afraid" }, lines = { "Anybody hear me?! Please don't leave me out here!" } },
            { id = "hk_mdr_def", tier = "fallback", lines = { "Hey! Still need help over here!" } },
        },
        ["semantic.medical.distress.teammate"] = {
            { id = "hk_mdt_mis", tier = "override", when = { medicalBandageStatus = "missing" }, lines = { "They're hurt and I'm out of bandages - anyone got medical supplies?" } },
            { id = "hk_mdt_fnd", when = { medicalBandageStatus = "found" }, lines = { "Found bandages - cover me while I patch them up!" } },
            { id = "hk_mdt_afr", when = { feeling = "afraid" }, lines = { "They're down - hurry, help me keep them alive!" } },
            { id = "hk_mdt_def", tier = "fallback", lines = { "They're hurt! Stay with them while I cover you." } },
        },
        ["semantic.medical.distress.treatment"] = {
            { id = "hk_mdtr_bnd", when = { downedNeed = "bandage" }, lines = { "Bandage is on - thanks, stopped the worst of it." } },
            { id = "hk_mdtr_grt", when = { feeling = "grateful" }, lines = { "You saved my skin - thank you so much." } },
            { id = "hk_mdtr_def", tier = "fallback", lines = { "Wound's treated. Ready to move when you are." } },
        },
        ["semantic.medical.care.assisted"] = {
            { id = "hk_mca_spn", when = { combatReactionRole = "start_patch_npc", requiresTokens = { "slot.wound.part" } }, lines = { "Hold still - let me wrap your {slot.wound.part}." } },
            { id = "hk_mca_spp", when = { combatReactionRole = "start_patch_player", requiresTokens = { "slot.wound.part" } }, lines = { "Hold still - getting a clean wrap on your {slot.wound.part}." } },
            { id = "hk_mca_scd", when = { combatReactionRole = "start_change_dirty", requiresTokens = { "slot.wound.part" } }, lines = { "That bandage on your {slot.wound.part} is soaked - swapping it out." } },
            { id = "hk_mca_cp", when = { combatReactionRole = "complete_patch", requiresTokens = { "slot.wound.part" } }, lines = { "Your {slot.wound.part} is wrapped tight." } },
            { id = "hk_mca_ccd", when = { combatReactionRole = "complete_change_dirty", requiresTokens = { "slot.wound.part" } }, lines = { "Fresh dressing on your {slot.wound.part}. Keep it clean." } },
            { id = "hk_mca_thx", when = { combatReactionRole = "patient_thanks", requiresTokens = { "slot.wound.part" } }, lines = { "Thanks for patching my {slot.wound.part} - owe you one." } },
            { id = "hk_mca_mw_g", when = { combatReactionRole = "patient_moved_away", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Stop moving! Can't bandage you if you keep walking off." } },
            { id = "hk_mca_mw_w", when = { combatReactionRole = "patient_moved_away", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Whoa, hold still a second so I can finish wrapping that." } },
            { id = "hk_mca_mw_d", when = { combatReactionRole = "patient_moved_away" }, lines = { "Stop moving - can't wrap you while you're walking away." } },
            { id = "hk_mca_hi", tier = "override", when = { combatReactionRole = "hostile_interrupted" }, lines = { "Forget the bandage - hostiles! Watch out!" } },
            { id = "hk_mca_grt", when = { feeling = "grateful" }, lines = { "Let me return the favor - sit tight while I patch you clean." } },
            { id = "hk_mca_afr", when = { feeling = "afraid" }, lines = { "Hold still - hands are shaking, let me get this wrapped fast!" } },
            { id = "hk_mca_def", tier = "fallback", lines = { "Hold still, let me patch that up." } },
        },
    },
})
