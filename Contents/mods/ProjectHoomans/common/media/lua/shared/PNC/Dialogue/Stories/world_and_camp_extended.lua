-- Extended closed-end world, camp, downtime, travel & triage stories.
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")

local WARM = { "warm", "friendly", "protective" }

-- ============================================================================
-- 5. PACK FULL DEPOSIT (distinct logistics + bond/quadrant flavor)
-- ============================================================================
Stories.Define({
    id = "convo.pack_full_deposit",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "STORAGE" },
    opening = {
        { id = "pf_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Pack's stuffed to the zippers, {listener.vocative}. Want me to drop this haul at base so we move lighter?" } },
        { id = "pf_open_tired", when = { tired = true }, lines = { "Straps are digging straight into my shoulders - mind if I dump this haul at base?" } },
        { id = "pf_open_ann", when = { feeling = "annoyed" }, lines = { "I'm hauling half a hardware store on my back. Mind if I dump this at base?" } },
        { id = "pf_open_prd", when = { feeling = "proud" }, lines = { "Good haul today - pack's filled to the brim. Want me to drop it at base storage?" } },
        { id = "pf_open_def", tier = "fallback", lines = { "My pack's bursting at the seams. Want me to run this haul back to base storage?", "Maxed out on carry weight - should I unload at the stockpile?" } },
    },
    choices = {
        {
            id = "1",
            label = "Haul it back to base storage and lighten your load.",
            say = {
                "Haul it back to base storage and lighten your load.",
                "Take it home to the stockpile - no point breaking your back out here.",
            },
            aiBias = { caution = 2, loyalty = 1, compassion = 2, family = 2, grateful = 2, happy = 1 },
            replies = {
                {
                    id = "pf_1_warm",
                    when = { stance = "positive" },
                    lines = { "Appreciate it. Dropping this in the bins - want to sort out what we do next?" },
                    effects = { approval = 2, trust = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "pf_1_def", tier = "fallback", lines = { "Copy that. Heading back to unload into the stockpile." }, effects = { trust = 1 }, done = true },
            },
        },
        {
            id = "2",
            label = "Take it back to base storage, then catch back up on my position.",
            say = {
                "Take it back to base storage, then catch back up on my position.",
                "Quick drop at the stockpile and rejoin me - still more ground to cover.",
            },
            aiBias = { tactical = 3, loyalty = 2 },
            replies = {
                { id = "pf_2_def", tier = "fallback", lines = { "On it. Fast drop at base and I'm right back on your six." }, effects = { respect = 2, trust = 1 }, done = true },
            },
        },
        {
            id = "3",
            label = "Hang onto it a few more minutes - we're nearly done clearing this block.",
            say = {
                "Hang onto it a few more minutes - we're nearly done clearing this block.",
                "Stick with me a bit longer, then we'll haul everything back together.",
            },
            aiBias = { materialism = 2, caution = 1, aggression = 1, annoyed = 2, proud = 1 },
            replies = {
                { id = "pf_3_ann", when = { feelingFamily = "aversive" }, lines = { "Alright, just don't expect me to sprint with fifty pounds on my spine." }, effects = { morale = -1, approval = -1 }, done = true },
                { id = "pf_3_def", tier = "fallback", lines = { "Fair enough. I'll carry it till we wrap this block." }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 6. QUIET MOMENT DOWNTIME (anchor memory + kinship + depth-2 bond milestone)
-- ============================================================================
Stories.Define({
    id = "convo.quiet_moment.downtime",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "CHAT", subject = "QUIET_MOMENT" },
    endings = {
        quiet_bonded = {
            lines = { "Funny how five quiet minutes can put your head back together." },
            effects = { approval = 2, morale = 2, familiarity = 2 },
            action = "bond_milestone_check",
        },
    },
    opening = {
        { id = "qm_open_saved", when = { topAnchorType = "saved_from_incapacitation" }, lines = { "Quiet nights like this always remind me I wouldn't even be breathing if you hadn't pulled me out of that mess." } },
        { id = "qm_open_estranged", when = { bondClass = "family", isEstranged = true }, lines = { "Quiet evening. Funny - used to think family meant never feeling this far apart." } },
        { id = "qm_open_lover", when = { relBond = { "lover", "spouse" } }, lines = { "Hard to remember the last evening we weren't running or patching wounds. Just glad it's you sitting next to me." } },
        { id = "qm_open_family", when = { bondClass = "family", isEstranged = false }, lines = { "Feels strange having a quiet evening like this, {listener.vocative}. Remember normal Sunday dinners before July?" } },
        { id = "qm_open_sad", when = { feeling = "sad" }, lines = { "Quiet nights always hit the hardest... keep remembering everyone who didn't make it past July." } },
        { id = "qm_open_flt", when = { feeling = "flirty" }, lines = { "Quiet evening, no deadheads pounding on the shutters... not bad company to be stuck with either." } },
        { id = "qm_open_grt", when = { feeling = "grateful" }, lines = { "Nice having a calm evening for once. Honestly just glad you're still sitting beside me." } },
        { id = "qm_open_def", tier = "fallback", lines = { "Strange having a quiet evening with no sirens or groans outside. Ever catch yourself missing life before Knox?" } },
    },
    choices = {
        {
            id = "positive",
            label = "All the time. Miss the old world, sure, but I'm glad I've got people I actually trust beside me.",
            say = {
                "All the time. Miss the old world, sure, but I'm glad I've got people I actually trust beside me.",
                "Every single day. Still, surviving it with good people keeps me sane.",
            },
            aiBias = { compassion = 3, sociability = 2, warm = 2, family = 3, lover = 3, friend = 2, happy = 3, grateful = 3, flirty = 2, sad = 2 },
            replies = {
                {
                    id = "qm_p_w",
                    when = { socialStyle = WARM },
                    lines = { "Same here. Knowing you've got someone solid at your back makes the whole mess bearable." },
                    effects = { approval = 3, familiarity = 2, morale = 2 },
                    choices = {
                        {
                            id = "qm_toast_future",
                            label = "We're not just scraping by forever. We're going to build a real home out of this.",
                            say = { "We're not just scraping by forever. We're going to build a real home out of this." },
                            aiBias = { loyalty = 3, compassion = 2, family = 3, lover = 3 },
                            replies = {
                                { id = "qm_tf_def", tier = "fallback", lines = { "I'd like that. Count me in for the long haul." }, effects = { approval = 3, trust = 2, morale = 2 }, ["goto"] = "quiet_bonded" },
                            },
                        },
                        {
                            id = "qm_share_old_memory",
                            label = "Honestly? I'd trade half my pack for a cold soda and a working porch light.",
                            say = { "Honestly? I'd trade half my pack for a cold soda and a working porch light." },
                            aiBias = { sociability = 3, forthcoming = 2, friend = 2 },
                            replies = {
                                { id = "qm_sm_def", tier = "fallback", lines = { "Hah - add a cheeseburger and a quiet radio station and you've got a deal." }, effects = { approval = 2, morale = 3 }, ["goto"] = "quiet_bonded" },
                            },
                        },
                        {
                            id = "qm_turn_in_rest",
                            label = "Good talk. Let's get real sleep while the street's calm.",
                            say = { "Good talk. Let's get real sleep while the street's calm." },
                            aiBias = { caution = 2, tactical = 2 },
                            replies = {
                                { id = "qm_tr_def", tier = "fallback", lines = { "Night. Glad we talked." }, effects = { morale = 1 }, done = true },
                            },
                        },
                    },
                },
                { id = "qm_p_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Sentiment doesn't bolt the doors - but yeah, a dependable crew beats luck every time." }, effects = { respect = 2, familiarity = 1 }, ["goto"] = "quiet_bonded" },
                { id = "qm_p_d", tier = "fallback", lines = { "Appreciate hearing that. Makes the rough mornings easier." }, effects = { approval = 2, familiarity = 1 }, ["goto"] = "quiet_bonded" },
            },
        },
        {
            id = "neutral",
            label = "Try not to get lost in the past. Rest up and stay sharp for tomorrow's run.",
            say = {
                "Try not to get lost in the past. Rest up and stay sharp for tomorrow's run.",
                "Old world's gone. Only thing that counts is keeping our heads on straight tonight.",
            },
            aiBias = { bravery = 1, loyalty = 1, tactical = 3, caution = 1 },
            replies = {
                { id = "qm_n_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Smart mindset. Nostalgia gets people careless." }, effects = { respect = 2, familiarity = 1 }, done = true },
                { id = "qm_n_d", tier = "fallback", lines = { "Fair point. Still nice to catch our breath for once." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "negative",
            label = "[Dismiss] Waste of breath reminiscing. Getting sentimental gets you bitten.",
            say = {
                "Waste of breath reminiscing. Getting sentimental gets you bitten.",
                "Drop the campfire poetry. Check your locks and get some sleep.",
            },
            aiBias = { aggression = 2, hostile = 2, stressed = 1, rival = 2, estranged = 2, annoyed = 3, angry = 2 },
            replies = {
                { id = "qm_g_w", when = { socialStyle = WARM }, lines = { "No need to be cold. Remembering who we are is half why we're still fighting." }, effects = { approval = -2, respect = -1, morale = -1 }, done = true },
                { id = "qm_g_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Finally someone not crying over yesterday. Stay alive." }, effects = { respect = 2, approval = 1 }, done = true },
                { id = "qm_g_d", tier = "fallback", lines = { "Alright - message received. I'll keep it to myself." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 7. TRAVEL EXCURSION (3 choices + depth-2 tactical plan)
-- ============================================================================
Stories.Define({
    id = "convo.travel_excursion",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "EXCURSION" },
    opening = {
        { id = "te_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Pantry's getting thin, {listener.vocative}. Want to do a quick supply run together before dark?" } },
        { id = "te_open_afr", when = { feeling = "afraid" }, lines = { "Pantry's thinning out, though going back down the strip right now makes my skin crawl..." } },
        { id = "te_open_def", tier = "fallback", lines = { "Running low on canned goods and spare batteries. Up for a quick supply run down the strip?" } },
    },
    choices = {
        {
            id = "set_destination",
            label = "Need canned goods and batteries from down the road before sunset. Let's roll.",
            say = {
                "Need canned goods and batteries from down the road before sunset. Let's roll.",
                "Pack light, bring a crowbar, and stick to the side streets.",
            },
            aiBias = { materialism = 2, bravery = 2, loyalty = 1, proud = 2, happy = 1 },
            replies = {
                {
                    id = "te_sd_warm",
                    when = { stance = "positive" },
                    lines = { "Count me in. Got an empty duffel and my boots laced." },
                    effects = { familiarity = 2, respect = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "te_sd_d", tier = "fallback", lines = { "Pack light, keep quiet, and stick to the back alleys. Lead the way." }, effects = { familiarity = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "ask_threat",
            label = "[Careful] Heard anything about hordes, alarms, or raiders along that stretch lately?",
            say = {
                "Heard anything about hordes, alarms, or raiders along that stretch lately?",
                "Before we step off - how hot is that street looking?",
            },
            aiBias = { caution = 3, tactical = 3 },
            replies = {
                { id = "te_at_d", tier = "fallback", lines = { "Side lanes looked quiet earlier, though there's always a pack drifting near the gas station." }, effects = { respect = 2 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "call_off",
            label = "[Refuse] Not worth sticking our necks out right now. We wait for a cleaner window.",
            say = {
                "Not worth sticking our necks out right now. We wait for a cleaner window.",
                "Hold off - too much risk for a handful of cans.",
            },
            aiBias = { caution = 3, shaken = 2, guarded = 1, afraid = 3, suspicious = 1 },
            replies = {
                { id = "te_co_d", tier = "fallback", lines = { "Fair enough. Better hungry a few hours than cornered in the dark." }, effects = { respect = 1 }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 8. WEATHER CONTEXT (upgraded from 1-choice stub -> 3 distinct choices + depth-2)
-- ============================================================================
Stories.Define({
    id = "convo.weather_context",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "QUESTION", subject = "WEATHER" },
    endings = {
        weather_plan_locked = {
            lines = { "Good - better to work with the weather than fight it." },
            effects = { respect = 1, familiarity = 1 },
        },
    },
    opening = {
        { id = "wc_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false, raining = true }, lines = { "Keep your jacket zipped, {listener.vocative} - rain like this chills straight to the bone." } },
        { id = "wc_open_snow", when = { snowing = true }, lines = { "Snow's coming down hard. Tracks show plain as day and your fingers go numb fast out here." } },
        { id = "wc_open_fog", when = { foggy = true }, lines = { "Pea-soup fog out there - you can't see ten paces past the curb. Easy way to walk into a pack." } },
        { id = "wc_open_r", when = { raining = true }, lines = { "Rain's steady right now. Masks our footsteps, sure, but soaked clothes and low visibility cut both ways." } },
        { id = "wc_open_cold", when = { cold = true }, lines = { "Bitter bite in the air today. Need dry layers and a warm room before night drops." } },
        { id = "wc_open_wind", when = { wind = true }, lines = { "Wind's howling through the trees - drowns out footsteps and groans both." } },
        { id = "wc_open_hot", when = { hot = true }, lines = { "Brutal heat out here today. Carrying heavy packs is going to burn through our water fast." } },
        { id = "wc_open_c", when = { raining = false }, lines = { "Skies are clear for once - clean sightlines down the block, just means anything spotting us sees clean too." } },
        { id = "wc_open_ann", when = { feeling = "annoyed" }, lines = { "As if the dead weren't enough, Kentucky weather's determined to make us miserable too." } },
        { id = "wc_open_hap", when = { feeling = "happy" }, lines = { "Not a bad sky to work with today - makes moving between blocks a little easier." } },
        { id = "wc_open_u", tier = "fallback", lines = { "Hard to get a clean read on the sky from in here, though Kentucky weather flips fast." } },
    },
    choices = {
        {
            id = "wait_weather",
            label = "[Careful] No point fighting the weather and the dead at the same time. Let's hole up till it clears.",
            say = {
                "No point fighting the weather and the dead at the same time. Let's hole up till it clears.",
                "Good excuse to stay dry, mend gear, and wait out the worst of it.",
            },
            aiBias = { caution = 3, compassion = 1, shaken = 1, family = 1, afraid = 2, sad = 1, calm = 2 },
            replies = {
                {
                    id = "wc_wait_warm",
                    when = { stance = "positive" },
                    lines = { "My kind of plan. Dry roof, check packs - what's the call once it breaks?" },
                    effects = { approval = 2, morale = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "wc_wait_d", tier = "fallback", lines = { "Smart call. We wait for a cleaner window." }, effects = { respect = 1 }, action = "camp", done = true },
            },
        },
        {
            id = "use_weather",
            label = "Pull your collar up and move while the weather keeps noise and sightlines in our favor.",
            say = {
                "Pull your collar up and move while the weather keeps noise and sightlines in our favor.",
                "We can't sit still every time the sky shifts. Layer up and stick close.",
            },
            aiBias = { tactical = 3, bravery = 2, loyalty = 1 },
            replies = {
                { id = "wc_use_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Now that's thinking. Moving quiet while the weather works for us." }, effects = { respect = 2 }, action = "follow", done = true },
                { id = "wc_use_d", tier = "fallback", lines = { "Alright - zipping up and staying right behind you." }, action = "follow", ["goto"] = "weather_plan_locked" },
            },
        },
        {
            id = "quick_scout",
            label = "Let's keep it to the immediate block and duck back inside if it gets nastier.",
            say = {
                "Let's keep it to the immediate block and duck back inside if it gets nastier.",
                "Short leash today - sweep what's close and don't get caught miles from cover.",
            },
            aiBias = { caution = 2, tactical = 2, guarded = 1 },
            replies = {
                { id = "wc_sc_d", tier = "fallback", lines = { "Works for me. Close to cover, quick sweep, no heroics." }, effects = { respect = 1 }, ["goto"] = "weather_plan_locked" },
            },
        },
    },
})

-- ============================================================================
-- 9. COMBAT INJURY TRIAGE (4 distinct choices + bond/family care + depth-2)
-- ============================================================================
Stories.Define({
    id = "combat.injury.triage_exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "CHECK", subject = "COMBAT_INJURY" },
    opening = {
        { id = "tr_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "I'm hit - don't panic, {listener.vocative}, it's bleeding bad but I'm still standing!" } },
        { id = "tr_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Took a hit! Still holding my line - need a quick wrap when there's breathing room." } },
        { id = "tr_open_afr", when = { feeling = "afraid" }, lines = { "God, I'm bleeding - it got me! Cover me before more pile in!" } },
        { id = "tr_open_ang", when = { feeling = "angry" }, lines = { "Son of a bitch clipped me! Still standing - watch my flank while I tie it off!" } },
        { id = "tr_open_def", tier = "fallback", lines = { "Caught a bad hit - stinging like hell, still keeping eyes forward!" } },
    },
    choices = {
        {
            id = "covered_for_treatment",
            label = "Step back behind me and tie off that bleed - I've got the front!",
            say = {
                "Step back behind me and tie off that bleed - I've got the front!",
                "Don't bleed out swinging - duck behind me and bandage up!",
            },
            aiBias = { loyalty = 3, compassion = 3, family = 3, lover = 3, tactical = 2, grateful = 2, calm = 2 },
            replies = {
                {
                    id = "tr_cft_warm",
                    when = { stance = "positive" },
                    lines = { "Thank you! Keep them off me for ten seconds while I wrap this tight." },
                    effects = { trust = 3, approval = 3, morale = 2 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "tr_cft", tier = "fallback", lines = { "Stepping behind you - wrapping it tight now!" }, effects = { trust = 2, approval = 2 }, action = "follow", done = true },
            },
        },
        {
            id = "reassured_bond",
            label = "Look at me - stay breathing, stay sharp. We finish clearing and patch you clean.",
            say = {
                "Look at me - stay breathing, stay sharp. We finish clearing and patch you clean.",
                "Hang in there! Keep on my shoulder and we walk out of this.",
            },
            aiBias = { compassion = 3, warm = 2, bravery = 2, family = 3, lover = 3, friend = 2 },
            replies = {
                { id = "tr_rb_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Not leaving you here, {listener.vocative}. Still swinging right beside you!" }, effects = { approval = 4, morale = 3 }, action = "bond_milestone_check", done = true },
                { id = "tr_rb", tier = "fallback", lines = { "Heard you loud and clear. Still standing beside you." }, effects = { approval = 2, morale = 2 }, done = true },
            },
        },
        {
            id = "bite_quarantined",
            label = "[Careful] Tell me straight - scratch or bite? Keep space till we finish clearing.",
            say = {
                "Tell me straight - scratch or bite? Keep space till we finish clearing.",
                "Don't hide it if teeth broke skin. Watch the door and stay apart till we check.",
            },
            aiBias = { caution = 3, guarded = 2, tactical = 2, suspicious = 3, afraid = 2 },
            replies = {
                { id = "tr_bq", tier = "fallback", lines = { "I know the rules. Help clear the stragglers and I'll show you the wound clean." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "refused",
            label = "[Firm] Wrap it when they're all down - eyes forward and keep swinging!",
            say = {
                "Wrap it when they're all down - eyes forward and keep swinging!",
                "Save the triage till the room's clear!",
            },
            aiBias = { aggression = 2, bravery = 2, rival = 2, despise = 2, angry = 3, proud = 1 },
            replies = {
                { id = "tr_ref", tier = "fallback", lines = { "Fine - teeth gritted, still swinging!" }, effects = { approval = -1, respect = 1 }, done = true },
            },
        },
    },
})
