-- Consolidated ProjectHoomans Q&A pools.
-- Replaces: about_you, activity, event_followups, location, relationship_status,
-- repeat_known, time, wellbeing_check, wellbeing_state, whats_up, whereabouts
-- (plus backstory/relationship/residence pools from companion_commands).
-- Pure ASCII, standalone grammatical 1993 Knox Country lines.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.question.about_you"] = {
            { id = "qa_about_warm", when = { socialStyle = { "friendly", "protective", "warm" } }, lines = { "Sure thing - what do you want to know about me?" } },
            { id = "qa_about_guarded", when = { socialStyle = { "withdrawn", "guarded", "hostile" } }, lines = { "Depends on what you're asking. What about me?" } },
            { id = "qa_about_default", tier = "fallback", lines = { "What do you want to know about me?" } },
        },
        ["semantic.question.about_you.gated"] = {
            { id = "qa_gate_fac_g", when = { topic = "faction", socialStyle = { "withdrawn", "guarded", "hostile" } }, lines = { "I don't hand out who I run with to someone I barely know." } },
            { id = "qa_gate_fac", when = { topic = "faction" }, lines = { "We haven't known each other long enough for me to get into who I'm with." } },
            { id = "qa_gate_sur_g", when = { topic = "surname", socialStyle = { "withdrawn", "guarded", "hostile" } }, lines = { "First name's enough for now. We're not that close." } },
            { id = "qa_gate_sur", when = { topic = "surname" }, lines = { "Let's stick to first names until we know each other a bit better." } },
            { id = "qa_gate_pers_g", when = { socialStyle = { "withdrawn", "guarded", "hostile" } }, lines = { "That's personal. We're not there yet." } },
            { id = "qa_gate_pers", tier = "fallback", lines = { "I'm not ready to get into that yet - maybe once we know each other better." } },
        },

        ["semantic.question.activity"] = {
            { id = "qa_act_fed_work", tier = "override", when = { fed_up = true, stateWorking = true, requiresTokens = { "state.job" } }, lines = { "Seriously, stop hovering - you can see I'm still {state.job}!" } },
            { id = "qa_act_fed", tier = "override", when = { fed_up = true }, lines = { "How many times are you going to ask me that? Same thing as a minute ago!" } },
            { id = "qa_act_ask2", tier = "override", when = { askCount = { min = 2 } }, lines = { "Same thing I was doing a minute ago. Not much changed since you last asked." } },
            { id = "qa_act_panicked", tier = "override", when = { mood = "panicked" }, lines = { "Trying not to get killed right now! Keep your eyes open!" } },
            { id = "qa_act_pain", tier = "override", when = { mood = "in_pain" }, lines = { "Just trying to hold myself together - this pain isn't letting up." } },
            { id = "qa_act_ann_work", when = { annoyed = true, stateWorking = true, requiresTokens = { "state.job" } }, lines = { "Still {state.job}, same as the last time you asked." } },
            { id = "qa_act_ann", when = { annoyed = true }, lines = { "Still doing the same thing. Do you need something, or are you just checking up on me?" } },
            { id = "qa_act_sleep", when = { stateSleeping = true }, lines = { "Trying to catch some sleep." } },
            { id = "qa_act_sit_settle", when = { stateSitting = true, placeInSettlement = true, requiresTokens = { "scene.location" } }, priority = 15, lines = { "Just sitting down here at {scene.location}, taking the weight off my feet." } },
            { id = "qa_act_sit", when = { stateSitting = true }, priority = 12, lines = { "Just sitting down for a bit - giving my legs a break." } },
            { id = "qa_act_work_settle_food", when = { stateWorking = true, placeInSettlement = true, worldFoodCrisis = true, requiresTokens = { "state.job", "scene.location" } }, priority = 20, lines = { "Busy {state.job} here at {scene.location} - trying to keep food coming in while supplies are tight." } },
            { id = "qa_act_work_settle", when = { stateWorking = true, placeInSettlement = true, requiresTokens = { "state.job", "scene.location" } }, priority = 16, lines = { "Busy {state.job} here at {scene.location}." } },
            { id = "qa_act_work_job", when = { stateWorking = true, requiresTokens = { "state.job" } }, priority = 14, lines = { "Right now I'm {state.job}." } },
            { id = "qa_act_combat", when = { activity = "combat" }, lines = { "Keeping an eye on these deadheads!" } },
            { id = "qa_act_fish", when = { activity = "fishing" }, lines = { "Fishing - solid way to pull fresh food out of the water." } },
            { id = "qa_act_travel", when = { activity = "traveling" }, lines = { "Just moving down the road and keeping my eyes open." } },
            { id = "qa_act_rest", when = { activity = "resting" }, lines = { "Taking a breather for a minute." } },
            { id = "qa_act_work_gen", when = { activity = "working" }, lines = { "In the middle of some work right now." } },
            { id = "qa_act_bored", when = { mood = "bored" }, lines = { "Honestly? Just killing time and bored out of my mind. Got something for me to do?" } },
            { id = "qa_act_unhappy", when = { mood = "unhappy" }, lines = { "Nothing much - just trying to keep my head above water." } },
            { id = "qa_act_cheerful", when = { mood = "cheerful" }, lines = { "Just enjoying a quiet moment. Everything's looking alright for once." } },
            { id = "qa_act_default", tier = "fallback", lines = { "Just doing what I can to keep things moving." } },
        },

        ["semantic.question.event_follow_up.what_happened"] = { { id = "qa_efu_what_happened", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.location"] = { { id = "qa_efu_location", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.quantity"] = { { id = "qa_efu_quantity", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.attacker"] = { { id = "qa_efu_attacker", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.need"] = { { id = "qa_efu_need", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.deceased"] = { { id = "qa_efu_deceased", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.next"] = { { id = "qa_efu_next", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.health"] = { { id = "qa_efu_health", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.pursuer"] = { { id = "qa_efu_pursuer", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },
        ["semantic.question.event_follow_up.what"] = { { id = "qa_efu_what", tier = "fallback", when = { requiresTokens = { "content" } }, lines = { "{content}" } } },

        ["semantic.question.current_location"] = {
            { id = "qa_loc_panicked", tier = "override", when = { mood = "panicked", requiresTokens = { "scene.location" } }, lines = { "We're {scene.location} - just keep moving and stay sharp!" } },
            { id = "qa_loc_annoyed", when = { annoyed = true, requiresTokens = { "scene.location" } }, lines = { "We're {scene.location}. Keep your bearings." } },
            { id = "qa_loc_lover", when = { relBond = { "lover", "spouse" }, requiresTokens = { "scene.location" } }, lines = { "We're {scene.location}. Stick close to me." } },
            { id = "qa_loc_trader", when = { role = "trader", requiresTokens = { "scene.location" } }, lines = { "We're {scene.location}. Good landmark to keep on your map." } },
            { id = "qa_loc_bandit", when = { role = { "looter", "bandit" }, requiresTokens = { "scene.location" } }, lines = { "You're {scene.location}. Why do you care?" } },
            { id = "qa_loc_default", tier = "fallback", when = { requiresTokens = { "scene.location" } }, lines = { "We're {scene.location}.", "Looks like we're {scene.location}.", "Right now we're {scene.location}." } },
        },
        ["semantic.question.current_location.local"] = {
            { id = "qa_loc_local_lover", when = { relBond = { "lover", "spouse" }, requiresTokens = { "scene.location" } }, lines = { "I grew up around here - we're {scene.location}." } },
            { id = "qa_loc_local_trader", when = { role = "trader", requiresTokens = { "scene.location" } }, lines = { "Home turf for me - we're {scene.location}." } },
            { id = "qa_loc_local_def", tier = "fallback", when = { requiresTokens = { "scene.location" } }, lines = { "I know this area well - we're {scene.location}.", "I grew up around here. We're {scene.location}.", "Familiar ground - we're {scene.location}." } },
        },
        ["semantic.question.current_location.unfamiliar_room"] = {
            { id = "qa_loc_unfam_room", tier = "fallback", when = { requiresTokens = { "location.immediate" } }, lines = { "We're {location.immediate}, though I'm not really familiar with this town.", "Looks like we're {location.immediate}, but I don't know this area well." } },
        },
        ["semantic.question.current_location.unfamiliar"] = {
            { id = "qa_loc_unfam", tier = "fallback", lines = { "Honestly, I'm not from around here - I don't really know this area.", "Couldn't tell you for sure. I'm not familiar with this town." } },
        },
        ["semantic.question.current_location.unknown"] = {
            { id = "qa_loc_unknown", tier = "fallback", lines = { "Honestly, I'm not completely sure where we are right now.", "Hard to tell from here - everything out here starts looking the same." } },
        },

        ["semantic.question.relationship_status.committed"] = {
            { id = "qa_rel_comm", tier = "fallback", lines = { "I thought we were already together." } },
        },
        ["semantic.question.relationship_status.unknown"] = {
            { id = "qa_rel_unk_w", when = { socialStyle = "withdrawn" }, lines = { "I'd rather not get into that. There's too much going on right now." } },
            { id = "qa_rel_unk_def", tier = "fallback", lines = { "I haven't really thought about dating. Right now, I'm focused on surviving.", "Honestly, I haven't had much room to think about relationships lately." } },
        },
        ["semantic.question.relationship_status.committed_after_compliment"] = {
            { id = "qa_rel_comm_c", tier = "fallback", lines = { "Thanks for the compliment, but I thought we were already together." } },
        },
        ["semantic.question.relationship_status.unknown_after_compliment"] = {
            { id = "qa_rel_unk_c_w", when = { socialStyle = "withdrawn" }, lines = { "Thanks, but I'd rather keep that personal." } },
            { id = "qa_rel_unk_c_def", tier = "fallback", lines = { "That's kind of you to ask. I don't have a clear answer right now.", "Thanks for saying that. I can't give you a clear answer about relationships right now." } },
        },
        ["semantic.question.relationship_status.acknowledged"] = {
            { id = "qa_rel_ack_w", when = { socialStyle = "withdrawn" }, lines = { "Thanks. I'd rather leave it there for now." } },
            { id = "qa_rel_ack_def", tier = "fallback", lines = { "Thanks for understanding. It's hard to think about relationships with everything going on.", "I appreciate you listening. It's hard to make plans while we're trying to survive." } },
        },
        ["question.relationship_status.responses"] = {
            { id = "qa_rel_resp_def", tier = "fallback", lines = { "That's kind of you to ask. I don't have a clear answer right now." } },
        },
        ["question.residence.responses"] = {
            { id = "qa_res_resp_def", tier = "fallback", lines = { "That's all I can confirm about where I live right now." } },
        },
        ["question.backstory.known"] = {
            { id = "qa_bs_edu", when = { topic = "education" }, lines = { "I studied %1." } },
            { id = "qa_bs_fam", when = { topic = "family_background" }, lines = { "My family was %1." } },
            { id = "qa_bs_fear", when = { topic = "fear" }, lines = { "I have always been afraid of %1." } },
            { id = "qa_bs_job", when = { topic = "former_job" }, lines = { "I worked as %1 before all this." } },
            { id = "qa_bs_hobby", when = { topic = "hobby" }, lines = { "I used to enjoy %1." } },
            { id = "qa_bs_home", when = { topic = "hometown" }, lines = { "I grew up in %1." } },
            { id = "qa_bs_trag", when = { topic = "tragedy" }, lines = { "Something happened: %1." } },
            { id = "qa_bs_def", tier = "fallback", lines = { "Before all this, I was %1." } },
        },

        ["semantic.question.repeat_known"] = {
            { id = "qa_rep_fed", tier = "override", when = { fed_up = true, requiresTokens = { "slot.known_value" } }, lines = { "Stop asking me the same thing over and over - it's {slot.known_value}. Move on." } },
            { id = "qa_rep_ask3", tier = "override", when = { askCount = { min = 3 }, requiresTokens = { "slot.known_value" } }, lines = { "Enough already - {slot.known_value}. Quit asking." } },
            { id = "qa_rep_ann_id", when = { annoyed = true, topic = "identity", requiresTokens = { "slot.known_value" } }, lines = { "Seriously? It's {slot.known_value}. You already asked me that." } },
            { id = "qa_rep_ann_fac", when = { annoyed = true, topic = "faction", requiresTokens = { "slot.known_value" } }, lines = { "You've asked me twice now - {slot.known_value}. Are you even listening?" } },
            { id = "qa_rep_ann_sur", when = { annoyed = true, topic = "surname", requiresTokens = { "slot.known_value" } }, lines = { "Again? It's {slot.known_value}. Try to keep up." } },
            { id = "qa_rep_ann_def", when = { annoyed = true, requiresTokens = { "slot.known_value" } }, lines = { "You already asked me that - {slot.known_value}." } },
            { id = "qa_rep_id", when = { topic = "identity", requiresTokens = { "slot.known_value" } }, lines = { "I already told you - it's {slot.known_value}. Everything alright?" } },
            { id = "qa_rep_fac", when = { topic = "faction", requiresTokens = { "slot.known_value" } }, lines = { "I told you before, I'm with {slot.known_value}." } },
            { id = "qa_rep_sur", when = { topic = "surname", requiresTokens = { "slot.known_value" } }, lines = { "Already told you - my surname is {slot.known_value}." } },
            { id = "qa_rep_nick", when = { topic = "nickname", requiresTokens = { "slot.known_value" } }, lines = { "I already said most people call me {slot.known_value}." } },
            { id = "qa_rep_def", tier = "fallback", when = { requiresTokens = { "slot.known_value" } }, lines = { "I told you already - {slot.known_value}." } },
        },

        ["semantic.question.time.estimated"] = {
            { id = "qa_time_ng", when = { action = "night", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "slot.time_estimate" } }, lines = { "Do I look like I'm wearing a watch? It's dark out - probably {slot.time_estimate}." } },
            { id = "qa_time_nw", when = { action = "night", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "slot.time_estimate", "listener.name" } }, lines = { "Sorry {listener.name}, no watch on me and it's too dark to tell by the sky. Feels like {slot.time_estimate}." } },
            { id = "qa_time_n", when = { action = "night", requiresTokens = { "slot.time_estimate" } }, lines = { "No watch on me, and it's too dark to check the sun - best guess is {slot.time_estimate}.", "Hard to say in the dark without a watch, probably {slot.time_estimate}." } },
            { id = "qa_time_sg", when = { action = "sun", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "slot.time_estimate" } }, lines = { "Don't have a watch. Going by the sun, I'd say {slot.time_estimate}." } },
            { id = "qa_time_sw", when = { action = "sun", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "slot.time_estimate", "listener.name" } }, lines = { "Not totally sure without a watch, {listener.name}, but based on where the sun is, looks like {slot.time_estimate}." } },
            { id = "qa_time_s", when = { action = "sun", requiresTokens = { "slot.time_estimate" } }, lines = { "Don't have a watch on me, so I'm guessing by the sun - looks like {slot.time_estimate}.", "No watch, sorry. Judging by the light outside, I'd say it's {slot.time_estimate}.", "Wish I had a watch. Based on the sun's height, probably {slot.time_estimate}." } },
            { id = "qa_time_def", tier = "fallback", when = { requiresTokens = { "slot.time_estimate" } }, lines = { "Not sure without a watch, probably {slot.time_estimate}." } },
        },

        ["semantic.question.wellbeing"] = {
            { id = "qa_wb_fed", tier = "override", when = { fed_up = true }, lines = { "Same as two minutes ago! You don't need to keep asking." } },
            { id = "qa_wb_ask2", tier = "override", when = { askCount = { min = 2 } }, lines = { "Still holding up the same as a minute ago. Appreciate you checking, though." } },
            { id = "qa_wb_panic", tier = "override", when = { emotionType = "panic", emotionUrgency = { "critical", "emergency" } }, lines = { "I'm pretty shaken up right now!" } },
            { id = "qa_wb_stress", when = { emotionType = "stress", emotionUrgency = { "critical", "emergency" } }, lines = { "I'm tense, but I can keep going." } },
            { id = "qa_wb_thirst", when = { needType = "thirst", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm pretty thirsty. Could you spare some water?", "I could really use a drink. Do you have any water?" } },
            { id = "qa_wb_hunger", when = { needType = "hunger", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm pretty hungry, if I'm honest. Do you have anything to eat?", "I'm getting hungry. Could you spare something to eat?" } },
            { id = "qa_wb_fatigue", when = { needType = "fatigue", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm worn out, but I can still manage.", "I'm tired. A little rest would help." } },
            { id = "qa_wb_injured", when = { healthState = { "injured", "wounded", "critical" } }, lines = { "A little banged up, but I'll manage." } },
            { id = "qa_wb_cheerful", when = { mood = "cheerful" }, lines = { "Doing pretty well, all things considered! How about you?" } },
            { id = "qa_wb_default", tier = "fallback", lines = { "I'm okay. How about you?" } },
        },
        ["semantic.question.wellbeing.grounded"] = {
            { id = "qa_wbg_w", when = { healthState = { "injured", "wounded", "critical" }, socialStyle = { "friendly", "protective", "warm" } }, lines = { "I took a bad hit, but I'm steady enough to keep moving. Thanks for checking in." } },
            { id = "qa_wbg_g", when = { healthState = { "injured", "wounded", "critical" }, socialStyle = "withdrawn" }, lines = { "I'm hurt, but I'm managing. I'd rather not make a big thing of it." } },
            { id = "qa_wbg_def", tier = "fallback", lines = { "I took a hit, but I'm holding together." } },
        },
        ["semantic.question.wellbeing.unknown"] = {
            { id = "qa_wbu_def", tier = "fallback", lines = { "I'm not sure how I'm doing right now." } },
        },
        ["semantic.question.wellbeing.follow_up"] = {
            { id = "qa_wbf_panic", tier = "override", when = { emotionType = "panic", emotionUrgency = { "critical", "emergency" } }, lines = { "I'm still pretty shaken up!" } },
            { id = "qa_wbf_stress", when = { emotionType = "stress", emotionUrgency = { "critical", "emergency" } }, lines = { "I'm still tense and having trouble settling down." } },
            { id = "qa_wbf_fatigue", when = { needType = "fatigue", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm still worn out." } },
            { id = "qa_wbf_hunger", when = { needType = "hunger", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm still hungry." } },
            { id = "qa_wbf_thirst", when = { needType = "thirst", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "I'm still pretty thirsty." } },
            { id = "qa_wbf_inj", when = { healthState = { "injured", "wounded", "critical" } }, lines = { "I took a hit. It's still bothering me." } },
            { id = "qa_wbf_def", tier = "fallback", lines = { "I don't have enough detail to say what's wrong yet." } },
        },
        ["semantic.self_state"] = {
            { id = "qa_ss_wb", when = { subject = "WELLBEING" }, lines = { "I'm glad to hear it. Thanks for checking in.", "That's good to hear. I appreciate you asking." } },
            { id = "qa_ss_fatigue", when = { subject = "FATIGUE" }, lines = { "I hear you. I hope you get a chance to rest soon.", "This is wearing. Take a breather when you can." } },
            { id = "qa_ss_hunger", when = { subject = "HUNGER" }, lines = { "Sorry to hear that. I hope we find something to eat soon.", "That sounds rough. Let's keep an eye out for food." } },
            { id = "qa_ss_thirst", when = { subject = "THIRST" }, lines = { "I hope we can find some water for you soon.", "That's rough. Let's look for something to drink." } },
            { id = "qa_ss_def", tier = "fallback", lines = { "I hear you. Hang in there." } },
        },

        ["semantic.question.whats_up"] = {
            { id = "qa_wu_fed", tier = "override", when = { fed_up = true }, lines = { "Nothing's changed since you just asked!" } },
            { id = "qa_wu_ask2", tier = "override", when = { askCount = { min = 2 } }, lines = { "Same thing as a minute ago - still keeping my head on a swivel.", "You just asked me that. Nothing's flipped in the last ten seconds." } },
            { id = "qa_wu_panicked_inj", tier = "override", when = { mood = "panicked", injured = true }, lines = { "I'm hurt and my heart's hammering - we need cover before they close in!", "Bleeding and surrounded by noise - let's get off the street first!" } },
            { id = "qa_wu_panicked", tier = "override", when = { mood = "panicked" }, lines = { "Too much movement out there - keep your weapon up and watch our corners!", "Hard to chat when every shadow's making my skin crawl. Stay sharp!" } },
            { id = "qa_wu_injured", tier = "override", when = { injured = true }, lines = { "Took a nasty hit earlier and it's still stinging. Could use a quiet minute to check the wrap.", "Hurting a bit, if I'm honest - trying to stay upright and keep moving." } },
            { id = "qa_wu_hostile", when = { hostile = true }, lines = { "Nothing that's your business. Keep your hands clear and move along." } },
            { id = "qa_wu_annoyed", when = { mood = "annoyed" }, lines = { "Not really in the mood for small talk. Say what you need." } },
            { id = "qa_wu_radio_nearby", tier = "override", when = { channel = "radio", nearbyLive = true }, lines = { "You're right down the street - save the battery and talk face to face." } },
            { id = "qa_wu_trader_radio", priority = 14, when = { role = "trader", channel = "radio" }, lines = { "Monitoring the airwaves and checking inventory between stops. Looking to deal?" } },
            { id = "qa_wu_trader", when = { role = "trader" }, lines = { "Sorting stock and keeping an eye on road prices. Need anything from the pack?" } },
            { id = "qa_wu_guard", when = { role = "guard" }, lines = { "Keeping eyes on the treeline and watching the approaches. Quiet on my sector so far." } },
            { id = "qa_wu_companion_radio", priority = 14, when = { role = "companion", channel = "radio" }, lines = { "Reading you clear on this end - holding steady and watching my corners. What's the plan?" } },
            { id = "qa_wu_companion_warm", when = { role = "companion", stance = "positive" }, lines = { "Holding steady with you watching my six. Ready to move whenever you give the word." } },
            { id = "qa_wu_high_bond", when = { stance = "positive", approval = { min = 35 } }, lines = { "Doing alright, all things considered - glad it's a friendly face checking in." } },
            { id = "qa_wu_bored", when = { mood = "bored" }, lines = { "Not much - honestly bored out of my mind." } },
            { id = "qa_wu_rain", when = { raining = true }, lines = { "Listening to this rain and hoping it keeps the dead off the main strip." } },
            { id = "qa_wu_fog", when = { foggy = true }, lines = { "Pea-soup fog out there - makes every corner feel twice as close." } },
            { id = "qa_wu_snow", when = { snowing = true }, lines = { "Freezing out here - just trying to keep my fingers warm enough to grip." } },
            { id = "qa_wu_night", when = { isNightOrDusk = true }, lines = { "Keeping my voice low and watching the dark. Nights out here stretch forever." } },
            { id = "qa_wu_travel", when = { activity = "traveling" }, lines = { "Keeping moving and watching what's ahead." } },
            { id = "qa_wu_busy", when = { busy = true }, lines = { "Keeping busy and trying to stay useful." } },
            { id = "qa_wu_era_early", when = { worldEra = "early_outbreak" }, lines = { "Still waiting to hear if the military's holding Louisville. Whole county went sideways overnight.", "Phones are dead and the news cut off - just trying to figure out what's left standing." } },
            { id = "qa_wu_era_chopper", when = { worldEra = "helicopter_week" }, lines = { "Heard rotors buzzing overhead earlier - every deadhead in three blocks followed the noise.", "Trying to stay indoors whenever those choppers pass over. Nothing good follows them." } },
            { id = "qa_wu_era_grid", when = { worldEra = "grid_collapse" }, lines = { "Grid's gone and the taps are dry - scrambling for rainwater and canned goods like everyone else.", "Freezers are done since the power dropped. Gotta haul water the old-fashioned way now." } },
            { id = "qa_wu_era_winter", when = { worldEra = "deep_winter" }, lines = { "Trying to keep firewood stacked and my toes from freezing off. Winter doesn't care about the dead.", "Snow makes every footprint easy to track - staying warm is half the battle now." } },
            { id = "qa_wu_era_long", when = { worldEra = "long_haul" }, lines = { "Hard to remember what a quiet Tuesday in Knox even felt like. Just taking it week by week.", "Been out here long enough that empty streets feel normal. Still keeping my guard up." } },
            { id = "qa_wu_vreg_rough", when = { voiceRegister = "rough" }, lines = { "Same grind, fewer bullets. You need something or just talking?", "Still breathing and still armed. That's all that counts." } },
            { id = "qa_wu_vreg_tactical", when = { voiceRegister = "tactical" }, lines = { "Checking sightlines and keeping the pack tight. Quiet on my end.", "Perimeter's calm for now. Staying ready." } },
            { id = "qa_wu_vreg_warm", when = { voiceRegister = "warm" }, lines = { "Holding up alright, thanks for asking. Always nice to hear a friendly voice.", "Taking it one day at a time - glad to see folks still looking out for each other." } },
            { id = "qa_wu_verb_terse", when = { verbosity = "terse" }, lines = { "Quiet. You?", "Not much. Staying sharp." } },
            { id = "qa_wu_def", tier = "fallback", lines = { "Not much. Just trying to keep things together.", "Same as ever. Staying alive and watching the road." } },
        },

        ["semantic.question.followup"] = {
            { id = "qa_fu_panicked", tier = "override", when = { mood = "panicked" }, lines = { "Because the dead don't wait while we chat - keep moving and I'll fill you in once we're clear!" } },
            { id = "qa_fu_injured", tier = "override", when = { injured = true }, lines = { "Hard to spell everything out while this wound's throbbing - just stay sharp with me." } },
            { id = "qa_fu_locate", when = { action = { "LOCATE", "locate" } }, lines = { "Best I can tell, down the road from here - keep your eyes peeled past the next corner." } },
            { id = "qa_fu_identify", when = { action = { "IDENTIFY", "identify" } }, lines = { "Didn't catch a name - just another face passing through Knox." } },
            { id = "qa_fu_guard", when = { role = "guard" }, lines = { "Just standard watch habits - you stay alive out here by not taking chances." } },
            { id = "qa_fu_trader", when = { role = "trader" }, lines = { "Comes down to supply and risk on the roads. Nothing out here stays cheap or safe for long." } },
            { id = "qa_fu_companion", when = { role = "companion" }, lines = { "Just trying to keep us both breathing. Every quiet minute counts out here." } },
            { id = "qa_fu_warm", when = { stance = "positive" }, lines = { "Just the way things have been running lately - nothing you need to worry over." } },
            { id = "qa_fu_guarded", when = { stance = "negative" }, lines = { "Because that's how it is. No need to overthink it." } },
            { id = "qa_fu_def", tier = "fallback", lines = { "Just trying to stay ahead of trouble out here - same reason as everyone else.", "No big mystery to it - just taking things one day at a time." } },
        },

        ["semantic.question.community_role_whereabouts.unknown"] = {
            { id = "qa_wh_unk", tier = "fallback", when = { requiresTokens = { "role" } }, lines = { "I don't know where our {role} is." } },
        },
        ["semantic.question.community_role_whereabouts.home"] = {
            { id = "qa_wh_home", tier = "fallback", when = { requiresTokens = { "role" } }, lines = { "Our {role} is here." } },
        },
        ["semantic.question.community_role_whereabouts.preparing"] = {
            { id = "qa_wh_prep", tier = "fallback", when = { requiresTokens = { "role" } }, lines = { "Our {role} is preparing to leave." } },
        },
        ["semantic.question.community_role_whereabouts.away"] = {
            { id = "qa_wh_away", tier = "fallback", when = { requiresTokens = { "role" } }, lines = { "Our {role} is away right now." } },
        },
        ["semantic.question.community_role_whereabouts.returning"] = {
            { id = "qa_wh_ret", tier = "fallback", when = { requiresTokens = { "role" } }, lines = { "Our {role} is on the way home." } },
        },
        ["semantic.question.community_role_whereabouts.visiting"] = {
            { id = "qa_wh_vis", tier = "fallback", when = { requiresTokens = { "role", "destination", "direction" } }, lines = { "Our {role} is at {destination}, {direction} of here." } },
        },
        ["semantic.question.community_role_whereabouts.visiting_eta"] = {
            { id = "qa_wh_vis_eta", tier = "fallback", when = { requiresTokens = { "role", "destination", "direction", "eta" } }, lines = { "Our {role} is at {destination}, {direction} of here. They should be back {eta}." } },
        },

        -- Consolidated unique trust/status pools from blocks/social_{check_in,ask_about,companion_topics}Dialogue
        ["social.wellbeing.trust"] = {
            { id = "qa_swt_blk", tier = "override", when = { stance = "negative" }, lines = { "Save it." } },
            { id = "qa_swt_acc", when = { stance = "positive" }, lines = { "Always. I appreciate you watching my back." } },
            { id = "qa_swt_def", tier = "fallback", lines = { "I hear you. Watch each other's backs." } },
        },
        ["social.ask_about"] = {
            { id = "qa_sab_lov", when = { relBond = { "lover", "spouse" } }, lines = { "You can ask me anything." } },
            { id = "qa_sab_mem", when = { relBond = "member" }, lines = { "Go ahead. What do you want to ask about?" } },
            { id = "qa_sab_def", tier = "fallback", lines = { "What do you want to know?" } },
        },
        ["work_orders.member.status"] = {
            { id = "qa_wom_ord", when = { topic = "orders" }, lines = { "Tell me what needs doing." } },
            { id = "qa_wom_sts", when = { topic = "status" }, lines = { "Everything's on track for now." } },
            { id = "qa_wom_def", tier = "fallback", lines = { "I'm ready. What needs doing?" } },
        },
    },
})
