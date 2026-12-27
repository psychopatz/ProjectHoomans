-- Consolidated ProjectHoomans survival needs and relief pools.
-- Replaces: needs_base, needs_relief, hunger, thirst, fatigue, sleep,
-- cold, encumbrance, pain_rest.
-- Uses combatReactionRole (beat role, NOT character occupation role).
-- Critical urgency overrides socialStyle automatically via needUrgency weight (+10).
-- Pure ASCII, standalone grammatical 1993 Knox Country lines.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.companion.moodle_suggest"] = { feelingPolicy = "contextual" },
        ["semantic.companion.need_request"] = { feelingPolicy = "contextual" },
        ["semantic.needs.relief"] = { feelingPolicy = "contextual" },
        ["semantic.question.needs.offer"] = { feelingPolicy = "contextual" },
        ["semantic.question.needs.quantity"] = { feelingPolicy = "contextual" },
        ["semantic.question.needs.proposal"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.companion.moodle_suggest"] = {
            -- Hunger
            { id = "ns_ms_eat_crit_g", when = { combatReactionRole = "suggest_eat", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're starving - eat something now before you drop on us!" } },
            { id = "ns_ms_eat_crit", when = { combatReactionRole = "suggest_eat", needUrgency = { "critical", "emergency" } }, lines = { "You look pale and shaky - stop and eat something right now!" } },
            { id = "ns_ms_eat_med_g", when = { combatReactionRole = "suggest_eat", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're running on empty. Grab a ration before you slow us down." } },
            { id = "ns_ms_eat_med", when = { combatReactionRole = "suggest_eat", needUrgency = { "medium", "moderate" } }, lines = { "You look like you could use a meal. Grab a bite when you get a second." } },
            { id = "ns_ms_eat_low", when = { combatReactionRole = "suggest_eat", needUrgency = "light" }, lines = { "Getting a little hungry? Good time to grab a quick bite." } },
            { id = "ns_ms_eat_def", when = { combatReactionRole = "suggest_eat" }, lines = { "Might want to eat something soon." } },
            { id = "ns_ms_eat_ack_w", when = { combatReactionRole = "ack_eat", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Good - glad you grabbed something to eat. Keep your strength up." } },
            { id = "ns_ms_eat_ack_g", when = { combatReactionRole = "ack_eat", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Good. Eat quick so we can move." } },
            { id = "ns_ms_eat_ack", when = { combatReactionRole = "ack_eat" }, lines = { "Good call grabbing a bite." } },

            -- Thirst
            { id = "ns_ms_drink_crit_g", when = { combatReactionRole = "suggest_drink", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're badly dehydrated - drink water now before you drop!" } },
            { id = "ns_ms_drink_crit", when = { combatReactionRole = "suggest_drink", needUrgency = { "critical", "emergency" } }, lines = { "Your lips are cracked and you look dizzy - stop and drink water right now!" } },
            { id = "ns_ms_drink_med_g", when = { combatReactionRole = "suggest_drink", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Dehydration slows you down. Take a drink and keep moving." } },
            { id = "ns_ms_drink_med", when = { combatReactionRole = "suggest_drink", needUrgency = { "medium", "moderate" } }, lines = { "You look parched. Take a sip of water before you dry out." } },
            { id = "ns_ms_drink_low", when = { combatReactionRole = "suggest_drink", needUrgency = "light" }, lines = { "Might want to take a sip of water when you get a second." } },
            { id = "ns_ms_drink_def", when = { combatReactionRole = "suggest_drink" }, lines = { "Grab some water when you get a second." } },
            { id = "ns_ms_drink_ack_w", when = { combatReactionRole = "ack_drink", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Good, stay hydrated out here." } },
            { id = "ns_ms_drink_ack_g", when = { combatReactionRole = "ack_drink", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Smart. Keep the water down." } },
            { id = "ns_ms_drink_ack", when = { combatReactionRole = "ack_drink" }, lines = { "Smart move grabbing a drink." } },

            -- Fatigue / Sit
            { id = "ns_ms_sit_crit", when = { combatReactionRole = "suggest_sit", needUrgency = { "critical", "emergency" } }, lines = { "You're completely spent - sit down right now before your legs buckle!" } },
            { id = "ns_ms_sit_med_g", when = { combatReactionRole = "suggest_sit", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're dragging. Take thirty seconds and catch your wind." } },
            { id = "ns_ms_sit_med", when = { combatReactionRole = "suggest_sit", needUrgency = { "medium", "moderate" } }, lines = { "You look wiped out. Let's sit down for a minute and catch our breath." } },
            { id = "ns_ms_sit_low", when = { combatReactionRole = "suggest_sit", needUrgency = "light" }, lines = { "Getting a little winded? We can take a quick breather." } },
            { id = "ns_ms_sit_def", when = { combatReactionRole = "suggest_sit" }, lines = { "Maybe we should sit down for a bit." } },
            { id = "ns_ms_sit_ack_w", when = { combatReactionRole = "ack_sit", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Good call. Take a breather - I'll watch the perimeter." } },
            { id = "ns_ms_sit_ack_g", when = { combatReactionRole = "ack_sit", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Finally. Catch your breath so we can move." } },
            { id = "ns_ms_sit_ack", when = { combatReactionRole = "ack_sit" }, lines = { "Good idea. A quick sit-down helps." } },

            -- Sleep
            { id = "ns_ms_sleep_crit", when = { combatReactionRole = "suggest_sleep", needUrgency = { "critical", "emergency" } }, lines = { "You're practically sleepwalking - we need a bed right now!" } },
            { id = "ns_ms_sleep_night", when = { combatReactionRole = "suggest_sleep", isNightOrDusk = true }, lines = { "You're barely keeping your eyes open. Let's hole up and sleep before it gets darker." } },
            { id = "ns_ms_sleep_settle", when = { combatReactionRole = "suggest_sleep", placeInSettlement = true }, lines = { "You look beat. Go hit a bunk - I'll hold things down here." } },
            { id = "ns_ms_sleep_med", when = { combatReactionRole = "suggest_sleep", needUrgency = { "medium", "moderate" } }, lines = { "You look dead tired. We should find a safe spot to sleep." } },
            { id = "ns_ms_sleep_low", when = { combatReactionRole = "suggest_sleep", needUrgency = "light" }, lines = { "Looking a little drowsy. Might want to turn in soon." } },
            { id = "ns_ms_sleep_def", when = { combatReactionRole = "suggest_sleep" }, lines = { "You need to get some shut-eye." } },
            { id = "ns_ms_sleep_ack_w", when = { combatReactionRole = "ack_sleep", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Rest easy - I'll keep watch while you sleep." } },
            { id = "ns_ms_sleep_ack_g", when = { combatReactionRole = "ack_sleep", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Get your sleep. I'll wake you if anything moves." } },
            { id = "ns_ms_sleep_ack", when = { combatReactionRole = "ack_sleep" }, lines = { "Go ahead and sleep. I'll keep an eye out." } },

            -- Cold
            { id = "ns_ms_cold_crit_g", when = { combatReactionRole = "suggest_cold", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're shivering violently - get somewhere warm now before hypothermia finishes you!" } },
            { id = "ns_ms_cold_crit", when = { combatReactionRole = "suggest_cold", needUrgency = { "critical", "emergency" } }, lines = { "You're freezing and coughing bad - let's get indoors and warm up right now!" } },
            { id = "ns_ms_cold_med", when = { combatReactionRole = "suggest_cold", needUrgency = { "medium", "moderate" } }, lines = { "You look chilled to the bone. Let's get somewhere warm when we can." } },
            { id = "ns_ms_cold_low", when = { combatReactionRole = "suggest_cold", needUrgency = "light" }, lines = { "Sounds like you're catching a slight chill. Try to stay warm." } },
            { id = "ns_ms_cold_def", when = { combatReactionRole = "suggest_cold" }, lines = { "You look pretty cold - let's find somewhere warm soon." } },

            -- Encumbrance
            { id = "ns_ms_load_crit_g", when = { combatReactionRole = "suggest_drop_load", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're crawling under all that weight - drop gear now before it gets us killed!" } },
            { id = "ns_ms_load_crit", when = { combatReactionRole = "suggest_drop_load", needUrgency = { "critical", "emergency" } }, lines = { "You can barely move with all that gear - shed some weight right now!" } },
            { id = "ns_ms_load_med_g", when = { combatReactionRole = "suggest_drop_load", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're overloaded. Drop some weight before we have to run." } },
            { id = "ns_ms_load_med", when = { combatReactionRole = "suggest_drop_load", needUrgency = { "medium", "moderate" } }, lines = { "That pack looks heavy. Let's lighten your load when we can." } },
            { id = "ns_ms_load_low", when = { combatReactionRole = "suggest_drop_load", needUrgency = "light" }, lines = { "Pack's getting a little heavy. Might offload a few things when we pause." } },
            { id = "ns_ms_load_def", when = { combatReactionRole = "suggest_drop_load" }, lines = { "Might want to shed some weight." } },
            { id = "ns_ms_load_ack", when = { combatReactionRole = "ack_drop_load" }, lines = { "Much better. We'll move faster like that.", "Good call dropping the extra weight." } },

            -- Pain / Rest
            { id = "ns_ms_rest_crit_g", when = { combatReactionRole = "suggest_rest", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "You're in bad shape - stop pushing and patch up or rest right now!" } },
            { id = "ns_ms_rest_crit", when = { combatReactionRole = "suggest_rest", needUrgency = { "critical", "emergency" } }, lines = { "You're hurting bad - please slow down and rest right now!" } },
            { id = "ns_ms_rest_med", when = { combatReactionRole = "suggest_rest", needUrgency = { "medium", "moderate" } }, lines = { "You're looking a little rough. Take it easy for a bit, okay?" } },
            { id = "ns_ms_rest_low", when = { combatReactionRole = "suggest_rest", needUrgency = "light" }, lines = { "Feeling a little sore? Take it easy if you need a minute." } },
            { id = "ns_ms_rest_def", when = { combatReactionRole = "suggest_rest" }, lines = { "Maybe we should take it slow for a bit." } },
            { id = "ns_ms_rest_ack", when = { combatReactionRole = "ack_rest" }, lines = { "Good call taking it easy. I've got your back.", "Smart move - rest up for a minute." } },

            { id = "ns_ms_pos", when = { feelingFamily = "positive" }, lines = { "Hey, look after yourself - I've got watch while you take a minute." } },
            { id = "ns_ms_avr", when = { feelingFamily = "aversive" }, lines = { "Patch yourself up or eat quick - don't slow us down." } },
            { id = "ns_ms_default", tier = "fallback", lines = { "Take care of yourself out here." } },
        },

        ["semantic.companion.need_request"] = {
            -- Leader approve / deny & requester replies
            { id = "ns_nr_app_w", when = { combatReactionRole = "leader_approve", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Of course. Take a minute - we'll hold here." } },
            { id = "ns_nr_app_g", when = { combatReactionRole = "leader_approve", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Fine. Make it quick." } },
            { id = "ns_nr_app", when = { combatReactionRole = "leader_approve" }, lines = { "Sure. Take a quick break." } },
            { id = "ns_nr_deny_w", when = { combatReactionRole = "leader_deny", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Not right here. Hang in there until we're somewhere safer." } },
            { id = "ns_nr_deny_g", when = { combatReactionRole = "leader_deny", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "No. Keep moving - we don't have time for breaks." } },
            { id = "ns_nr_deny", when = { combatReactionRole = "leader_deny" }, lines = { "Not right now. Let's push a bit further first." } },
            { id = "ns_nr_rapp_w", when = { combatReactionRole = "requester_approved", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Thanks. I really needed that." } },
            { id = "ns_nr_rapp_g", when = { combatReactionRole = "requester_approved", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Good. Won't take long." } },
            { id = "ns_nr_rapp", when = { combatReactionRole = "requester_approved" }, lines = { "Thanks. Just need a moment." } },
            { id = "ns_nr_rden_w", when = { combatReactionRole = "requester_denied", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Alright... I'll try to keep up." } },
            { id = "ns_nr_rden_g", when = { combatReactionRole = "requester_denied", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Fine. Don't blame me if I slow us down." } },
            { id = "ns_nr_rden", when = { combatReactionRole = "requester_denied" }, lines = { "Okay. I'll hang on a bit longer." } },
            { id = "ns_nr_chime_crit", when = { combatReactionRole = "reassure_chime", needUrgency = { "critical", "emergency" } }, lines = { "We've got your back - just keep moving.", "Don't worry, we're not leaving anyone behind." } },
            { id = "ns_nr_chime", when = { combatReactionRole = "reassure_chime" }, lines = { "Yeah, hang in there - we'll look out for each other." } },

            -- Hunger request / self / reassure
            { id = "ns_nr_eat_crit_g", when = { combatReactionRole = "request_eat", needUrgency = { "critical", "emergency" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "I'm starving - my legs are giving out! I need to eat right now!" } },
            { id = "ns_nr_eat_crit", when = { combatReactionRole = "request_eat", needUrgency = { "critical", "emergency" } }, lines = { "Please - I'm starving and getting dizzy! I have to eat now!" } },
            { id = "ns_nr_eat_med_g", when = { combatReactionRole = "request_eat", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "I need food. Give me a minute to eat." } },
            { id = "ns_nr_eat_med", when = { combatReactionRole = "request_eat", needUrgency = { "medium", "moderate" } }, lines = { "I'm getting pretty hungry. Mind if I stop for a quick bite?" } },
            { id = "ns_nr_eat_low", when = { combatReactionRole = "request_eat", needUrgency = "light" }, lines = { "Starting to feel a bit hungry. Mind if I grab a quick snack when we pause?" } },
            { id = "ns_nr_eat_def", when = { combatReactionRole = "request_eat" }, lines = { "Could really use something to eat. Mind if I stop a second?" } },
            { id = "ns_ns_eat_crit", when = { combatReactionRole = "self_eat", needUrgency = { "critical", "emergency" } }, lines = { "Vision's blurring... I'm so hungry my hands won't stop shaking.", "I feel lightheaded... I really need food." } },
            { id = "ns_ns_eat_med", when = { combatReactionRole = "self_eat", needUrgency = { "medium", "moderate" } }, lines = { "My stomach's been growling nonstop - really need something to eat soon." } },
            { id = "ns_ns_eat_low", when = { combatReactionRole = "self_eat", needUrgency = "light" }, lines = { "Starting to feel a little hungry." } },
            { id = "ns_ns_eat_def", when = { combatReactionRole = "self_eat" }, lines = { "I'm getting hungry - could really use something to eat." } },
            { id = "ns_re_eat_crit_w", when = { combatReactionRole = "reassure_eat", needUrgency = { "critical", "emergency" }, socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "listener.name" } }, lines = { "Hang in there, {listener.name} - we'll find food for you soon, I promise." } },
            { id = "ns_re_eat_crit", when = { combatReactionRole = "reassure_eat", needUrgency = { "critical", "emergency" } }, lines = { "Hold it together - next kitchen we pass, we're getting you food!" } },
            { id = "ns_re_eat_med", when = { combatReactionRole = "reassure_eat", needUrgency = { "medium", "moderate" } }, lines = { "Hang on a bit longer. We'll check the next house for supplies." } },
            { id = "ns_re_eat_def", when = { combatReactionRole = "reassure_eat" }, lines = { "Hang in there - we'll find some food soon." } },

            -- Thirst request / self / reassure
            { id = "ns_nr_drk_crit", when = { combatReactionRole = "request_drink", needUrgency = { "critical", "emergency" } }, lines = { "My throat feels like sandpaper and I'm dizzy - I need water right now!" } },
            { id = "ns_nr_drk_med_g", when = { combatReactionRole = "request_drink", needUrgency = { "medium", "moderate" }, socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Hold up - I need water." } },
            { id = "ns_nr_drk_med", when = { combatReactionRole = "request_drink", needUrgency = { "medium", "moderate" } }, lines = { "I'm really thirsty. Mind if I grab a quick drink?" } },
            { id = "ns_nr_drk_low", when = { combatReactionRole = "request_drink", needUrgency = "light" }, lines = { "Mouth's getting dry. Mind if I take a sip when we pause?" } },
            { id = "ns_nr_drk_def", when = { combatReactionRole = "request_drink" }, lines = { "Could really use some water. Mind if I stop for a drink?" } },
            { id = "ns_ns_drk_crit", when = { combatReactionRole = "self_drink", needUrgency = { "critical", "emergency" } }, lines = { "Throat's completely parched - head's pounding, I need water!" } },
            { id = "ns_ns_drk_med", when = { combatReactionRole = "self_drink", needUrgency = { "medium", "moderate" } }, lines = { "My throat's dry as dust. Really need something to drink soon." } },
            { id = "ns_ns_drk_low", when = { combatReactionRole = "self_drink", needUrgency = "light" }, lines = { "Mouth's getting a little dry." } },
            { id = "ns_ns_drk_def", when = { combatReactionRole = "self_drink" }, lines = { "I'm thirsty - could use some water soon." } },
            { id = "ns_re_drk_crit", when = { combatReactionRole = "reassure_drink", needUrgency = { "critical", "emergency" } }, lines = { "Stay steady - we'll find clean water right away!" } },
            { id = "ns_re_drk_def", when = { combatReactionRole = "reassure_drink" }, lines = { "Hang in there - we'll find some water at the next stop." } },

            -- Fatigue / Sit request / self / reassure
            { id = "ns_nr_sit_crit", when = { combatReactionRole = "request_sit", needUrgency = { "critical", "emergency" } }, lines = { "I'm completely gassed - my legs are shaking! Let me sit right now!" } },
            { id = "ns_nr_sit_med", when = { combatReactionRole = "request_sit", needUrgency = { "medium", "moderate" } }, lines = { "I'm getting exhausted. Mind if I sit down for a minute?" } },
            { id = "ns_nr_sit_low", when = { combatReactionRole = "request_sit", needUrgency = "light" }, lines = { "Feeling a bit winded. Mind if we take a short breather soon?" } },
            { id = "ns_nr_sit_def", when = { combatReactionRole = "request_sit" }, lines = { "Out of breath - could use a minute to sit." } },
            { id = "ns_ns_sit_crit", when = { combatReactionRole = "self_sit", needUrgency = { "critical", "emergency" } }, lines = { "My legs are shaking - I can barely breathe!" } },
            { id = "ns_ns_sit_med", when = { combatReactionRole = "self_sit", needUrgency = { "medium", "moderate" } }, lines = { "My legs are burning - need to catch my breath soon." } },
            { id = "ns_ns_sit_low", when = { combatReactionRole = "self_sit", needUrgency = "light" }, lines = { "Starting to feel a bit winded." } },
            { id = "ns_ns_sit_def", when = { combatReactionRole = "self_sit" }, lines = { "Could use a minute to catch my breath." } },
            { id = "ns_re_sit_crit", when = { combatReactionRole = "reassure_sit", needUrgency = { "critical", "emergency" } }, lines = { "Take a breath - we've got your back while you rest your legs!" } },
            { id = "ns_re_sit_def", when = { combatReactionRole = "reassure_sit" }, lines = { "Take it easy - we'll grab a breather as soon as we can." } },

            -- Sleep request / self / reassure
            { id = "ns_nr_slp_crit", when = { combatReactionRole = "request_sleep", needUrgency = { "critical", "emergency" } }, lines = { "I'm seeing double - I'm about to pass out on my feet! We need to stop and sleep!" } },
            { id = "ns_nr_slp_night", when = { combatReactionRole = "request_sleep", isNightOrDusk = true }, lines = { "I can barely stay upright. Can we hole up and sleep before morning?" } },
            { id = "ns_nr_slp_med", when = { combatReactionRole = "request_sleep", needUrgency = { "medium", "moderate" } }, lines = { "I'm wiped out. Mind if we find a safe spot to sleep?" } },
            { id = "ns_nr_slp_low", when = { combatReactionRole = "request_sleep", needUrgency = "light" }, lines = { "Starting to get sleepy. Think we can rest before long?" } },
            { id = "ns_nr_slp_def", when = { combatReactionRole = "request_sleep" }, lines = { "I'm dead tired. Can we stop somewhere safe so I can crash?" } },
            { id = "ns_ns_slp_crit", when = { combatReactionRole = "self_sleep", needUrgency = { "critical", "emergency" } }, lines = { "My eyes won't stay open - about to drop where I stand!" } },
            { id = "ns_ns_slp_med", when = { combatReactionRole = "self_sleep", needUrgency = { "medium", "moderate" } }, lines = { "Running on fumes here - really need a few hours of sleep." } },
            { id = "ns_ns_slp_low", when = { combatReactionRole = "self_sleep", needUrgency = "light" }, lines = { "Starting to feel a bit drowsy." } },
            { id = "ns_ns_slp_def", when = { combatReactionRole = "self_sleep" }, lines = { "Could really use some sleep soon." } },
            { id = "ns_re_slp_crit", when = { combatReactionRole = "reassure_sleep", needUrgency = { "critical", "emergency" } }, lines = { "Stay awake a little longer - we'll find a safe spot and I'll keep watch!" } },
            { id = "ns_re_slp_def", when = { combatReactionRole = "reassure_sleep" }, lines = { "Hold on - we'll turn in as soon as we're somewhere safe." } },

            -- Cold request / self / reassure
            { id = "ns_nr_cld_crit", when = { combatReactionRole = "request_cold", needUrgency = { "critical", "emergency" } }, lines = { "Can't feel my fingers - I'm freezing out here! We need shelter and heat now!" } },
            { id = "ns_nr_cld_med", when = { combatReactionRole = "request_cold", needUrgency = { "medium", "moderate" } }, lines = { "This cold's hitting me hard. Can we duck indoors to warm up?" } },
            { id = "ns_nr_cld_low", when = { combatReactionRole = "request_cold", needUrgency = "light" }, lines = { "Starting to feel a bit chilly. Might want to warm up soon." } },
            { id = "ns_nr_cld_def", when = { combatReactionRole = "request_cold" }, lines = { "I'm freezing out here - can we get somewhere warm?" } },
            { id = "ns_ns_cld_crit", when = { combatReactionRole = "self_cold", needUrgency = { "critical", "emergency" } }, lines = { "Can't feel my arms... fingers are completely numb!" } },
            { id = "ns_ns_cld_med", when = { combatReactionRole = "self_cold", needUrgency = { "medium", "moderate" } }, lines = { "This cold is cutting right through me. Need to warm up soon." } },
            { id = "ns_ns_cld_low", when = { combatReactionRole = "self_cold", needUrgency = "light" }, lines = { "Starting to feel a bit chilly." } },
            { id = "ns_ns_cld_def", when = { combatReactionRole = "self_cold" }, lines = { "I'm freezing - really need to warm up soon." } },
            { id = "ns_re_cld_crit", when = { combatReactionRole = "reassure_cold", needUrgency = { "critical", "emergency" } }, lines = { "Keep your arms moving - we'll get you somewhere warm right away!" } },
            { id = "ns_re_cld_def", when = { combatReactionRole = "reassure_cold" }, lines = { "Hang in there - next solid building we see, we'll warm up." } },

            -- Encumbrance request / self / reassure
            { id = "ns_nr_lod_crit", when = { combatReactionRole = "request_drop_load", needUrgency = { "critical", "emergency" } }, lines = { "My back's giving out under all this gear - let me drop some right now!" } },
            { id = "ns_nr_lod_med", when = { combatReactionRole = "request_drop_load", needUrgency = { "medium", "moderate" } }, lines = { "This pack is weighing me down hard. Mind if I offload some weight?" } },
            { id = "ns_nr_lod_low", when = { combatReactionRole = "request_drop_load", needUrgency = "light" }, lines = { "Bag's getting heavy - mind if I sort through it when we pause?" } },
            { id = "ns_nr_lod_def", when = { combatReactionRole = "request_drop_load" }, lines = { "Carrying way too much. Mind if I lighten my load?" } },
            { id = "ns_ns_lod_crit", when = { combatReactionRole = "self_drop_load", needUrgency = { "critical", "emergency" } }, lines = { "Shoulders are screaming - this pack is crushing me!" } },
            { id = "ns_ns_lod_def", when = { combatReactionRole = "self_drop_load" }, lines = { "Carrying way too much weight right now." } },
            { id = "ns_re_lod_crit", when = { combatReactionRole = "reassure_drop_load", needUrgency = { "critical", "emergency" } }, lines = { "Drop the junk you don't need - no gear is worth getting caught slow!" } },
            { id = "ns_re_lod_def", when = { combatReactionRole = "reassure_drop_load" }, lines = { "We'll stash the extra gear as soon as we hit a safe spot." } },

            -- Pain / Rest request / self / reassure
            { id = "ns_nr_rst_crit", when = { combatReactionRole = "request_rest", needUrgency = { "critical", "emergency" } }, lines = { "Everything hurts so bad I can't think straight - I need to stop now!" } },
            { id = "ns_nr_rst_med", when = { combatReactionRole = "request_rest", needUrgency = { "medium", "moderate" } }, lines = { "I'm hurting pretty bad here. Mind if we take a minute?" } },
            { id = "ns_nr_rst_low", when = { combatReactionRole = "request_rest", needUrgency = "light" }, lines = { "Feeling a bit sore - might need to take it easy for a second." } },
            { id = "ns_nr_rst_def", when = { combatReactionRole = "request_rest" }, lines = { "Not feeling great - could use a quick rest." } },
            { id = "ns_ns_rst_crit", when = { combatReactionRole = "self_rest", needUrgency = { "critical", "emergency" } }, lines = { "Everything's throbbing - way too much pain to stay sharp!" } },
            { id = "ns_ns_rst_def", when = { combatReactionRole = "self_rest" }, lines = { "I'm hurting - could really use a minute to rest." } },
            { id = "ns_re_rst_crit", when = { combatReactionRole = "reassure_rest", needUrgency = { "critical", "emergency" } }, lines = { "Hold on - we'll find painkillers and a safe spot right away!" } },
            { id = "ns_re_rst_def", when = { combatReactionRole = "reassure_rest" }, lines = { "Take it easy - we'll keep our pace steady until we can stop." } },

            { id = "ns_nr_afr", when = { feeling = "afraid" }, lines = { "Can we stop somewhere safe for a minute? I'm barely holding it together." } },
            { id = "ns_nr_ann", when = { feeling = "annoyed" }, lines = { "Can we take a break already? Running nonstop here." } },
            { id = "ns_nr_pos", when = { feelingFamily = "positive" }, lines = { "Mind if we take a quick breather when you spot a quiet porch?" } },
            { id = "ns_nr_default", tier = "fallback", lines = { "Could use a quick break when we get a chance." } },
        },

        ["semantic.needs.relief"] = {
            { id = "ns_rl_wnd_o", when = { combatReactionRole = "wound_healed_open" }, lines = { "Patch job's holding nicely - feeling way better now.", "Glad that bleeding stopped. Back in fighting shape." } },
            { id = "ns_rl_wnd_r", when = { combatReactionRole = "wound_healed_reply" }, lines = { "Good to hear - take it easy on it for a bit.", "Glad you're patched up. Can't afford to lose anyone out here." } },
            { id = "ns_rl_wnd_c", when = { combatReactionRole = "wound_healed_chime" }, lines = { "Keep an eye on the dressing and speak up if it aches again." } },

            { id = "ns_rl_fed_o", when = { combatReactionRole = "fed_hydrated_open" }, lines = { "That hit the spot - much better on a full stomach.", "Nothing like food and water to bring you back to life." } },
            { id = "ns_rl_fed_r", when = { combatReactionRole = "fed_hydrated_reply" }, lines = { "Hard to stay sharp when your stomach's louder than the dead.", "Glad we got fed - ready to move when you are." } },
            { id = "ns_rl_fed_c", when = { combatReactionRole = "fed_hydrated_chime" }, lines = { "We'll stay steadier now that everyone's topped up." } },

            { id = "ns_rl_rst_o", when = { combatReactionRole = "rested_open" }, lines = { "That breather helped a lot - legs feel steady again.", "Feeling way more rested now. Ready for the next stretch." } },
            { id = "ns_rl_rst_r", when = { combatReactionRole = "rested_reply" }, lines = { "Pushing through exhaustion is how people slip up.", "Sharp eyes and steady hands beat rushing every time." } },
            { id = "ns_rl_rst_c", when = { combatReactionRole = "rested_chime" }, lines = { "Lead the way whenever you're ready." } },

            { id = "ns_rl_cld_o", when = { combatReactionRole = "cold_recovered_open" }, lines = { "Sounds like you finally shook that cold - good to hear.", "No more coughing to draw walkers." } },
            { id = "ns_rl_cld_r", when = { combatReactionRole = "cold_recovered_reply" }, lines = { "Huge relief - nothing worse than being sick out here.", "Staying dry and resting paid off for once." } },
            { id = "ns_rl_cld_c", when = { combatReactionRole = "cold_recovered_chime" }, lines = { "Let's stay warm so it doesn't come right back." } },

            { id = "ns_rl_pnc_o", when = { combatReactionRole = "panic_calmed_open" }, lines = { "Heart rate's finally coming back down.", "Okay, I'm steady again. That got my adrenaline spiking." } },
            { id = "ns_rl_pnc_r", when = { combatReactionRole = "panic_calmed_reply" }, lines = { "Take a slow breath - we're clear for now.", "You handled it fine. Good to have our nerves steady." } },
            { id = "ns_rl_pnc_c", when = { combatReactionRole = "panic_calmed_chime" }, lines = { "Stay calm and keep watching the corners." } },

            { id = "ns_rl_grt", when = { feeling = "grateful" }, lines = { "Thank goodness for that - feeling human again." } },
            { id = "ns_rl_hap", when = { feeling = "happy" }, lines = { "Ah, that hit the spot! Ready for anything now." } },
            { id = "ns_rl_default", tier = "fallback", lines = { "Feeling much better now." } },
        },

        ["semantic.question.needs.offer"] = {
            { id = "ns_qno_injured", when = { injured = true }, lines = { "Could really use clean bandages or medical supplies right now, if you've got any to spare." } },
            { id = "ns_qno_fatigue", when = { needType = "fatigue", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Some shut-eye would help more than anything - nothing you can count out." } },
            { id = "ns_qno_hunger", when = { needType = "hunger", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Something to eat would help, though I haven't counted how much yet." } },
            { id = "ns_qno_thirst", when = { needType = "thirst", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Clean water would help, though I don't have an exact amount yet." } },
            { id = "ns_qno_grt", when = { feeling = "grateful" }, lines = { "Really good of you to ask - just whatever essentials you can spare." } },
            { id = "ns_qno_avr", when = { feelingFamily = "aversive" }, lines = { "I'll tell you if I need something. Don't worry about it." } },
            { id = "ns_qno_def", tier = "fallback", lines = { "Hard to say what I'm shortest on right now." } },
        },
        ["semantic.question.needs.quantity"] = {
            { id = "ns_qnq_hunger", when = { needType = "hunger", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Food's what I need, just can't give you an exact count yet." } },
            { id = "ns_qnq_thirst", when = { needType = "thirst", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Water's what I need, just can't give you an exact count yet." } },
            { id = "ns_qnq_pos", when = { feelingFamily = "positive" }, lines = { "Whatever you can comfortably spare - no need to guess exact numbers yet." } },
            { id = "ns_qnq_avr", when = { feelingFamily = "aversive" }, lines = { "Don't have a count for you. Name what you're offering." } },
            { id = "ns_qnq_def", tier = "fallback", lines = { "Can't name a firm count yet. What did you have in mind?" } },
        },
        ["semantic.question.needs.proposal"] = {
            { id = "ns_qnp_hunger", when = { needType = "hunger", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Alright, I'll keep that in mind - just tell me what and how much before we settle it." } },
            { id = "ns_qnp_thirst", when = { needType = "thirst", needUrgency = { "moderate", "medium", "severe", "emergency", "critical" } }, lines = { "Alright, I'll keep that in mind - just tell me how much water before we settle it." } },
            { id = "ns_qnp_pos", when = { feelingFamily = "positive" }, lines = { "Sounds fair to me - just confirm what and how much and we're set." } },
            { id = "ns_qnp_avr", when = { feelingFamily = "aversive" }, lines = { "Name the exact item and count first. Then we'll talk." } },
            { id = "ns_qnp_def", tier = "fallback", lines = { "Alright, I'll keep it open - just confirm the item and amount first." } },
        },
    },
})
