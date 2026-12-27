-- Closed-end interactive gossip stories (Media, Radio, World).
-- Self-registering Lua Dialogue pack.
-- Uses diamond endings (`goto`), reusable Core 3-choice fragments (`choicesRef`),
-- conditional `when`-gated choices, bond/kinship variants, numeric `aiBias`,
-- clamped effects including `trust`, and pure ASCII 1993 Knox Country voice.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "guarded", "withdrawn", "hostile" }

Stories.Define({
    id = "convo.gossip.media",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "MEDIA_GOSSIP" },
    endings = {
        calm_close = { lines = { "Five minutes of quiet goes a long way." }, effects = { familiarity = 1 } },
        tactical_close = { lines = { "Keep the volume low and stay sharp." }, effects = { respect = 1 } },
    },
    opening = {
        { id = "gm_open_sk_w", when = { topic = "skill_show", socialStyle = WARM, requiresTokens = { "slot.show.name" } }, lines = { "Watched {slot.show.name}! Actually picked up some really useful tricks." } },
        { id = "gm_open_sk_g", when = { topic = "skill_show", socialStyle = GUARD, requiresTokens = { "slot.show.name" } }, lines = { "Caught {slot.show.name}. Half of TV advice is too clean for the real world, though a couple tips hold up." } },
        { id = "gm_open_sk", when = { topic = "skill_show" }, lines = { "Caught a skill show - could come in handy next time we build or repair something." } },
        { id = "gm_open_vh_fam", when = { topic = "home_vhs", bondClass = "family", isEstranged = false }, lines = { "Watched an old home tape earlier, {listener.vocative}. Hit harder than I expected seeing families before July." } },
        { id = "gm_open_vh_w", when = { topic = "home_vhs", socialStyle = WARM }, lines = { "Watched an old home tape. Strange how comforting it is seeing ordinary life again." } },
        { id = "gm_open_vh_g", when = { topic = "home_vhs", socialStyle = GUARD }, lines = { "Watched a home tape. Depressing staring at ghosts of the old world." } },
        { id = "gm_open_vh", when = { topic = "home_vhs" }, lines = { "Weird peeking into somebody else's old tape." } },
        { id = "gm_open_mr_w", when = { topic = "music_radio", socialStyle = WARM }, lines = { "Caught real music on the radio. Really lifted my mood." } },
        { id = "gm_open_mr", when = { topic = "music_radio" }, lines = { "Nice break from all the static on the radio." } },
        { id = "gm_open_hap", when = { feeling = "happy" }, lines = { "Caught something great on screen earlier - actually made me smile for once." } },
        { id = "gm_open_sad", when = { feeling = "sad" }, lines = { "Put an old tape on... reminded me how much we've lost since July." } },
        { id = "gm_open_def", tier = "fallback", lines = { "Nice to forget about the dead for five minutes." } },
    },
    choices = {
        {
            id = "positive",
            label = "Holding onto little pieces of normal life keeps us sane.",
            say = {
                "Holding onto little pieces of normal life keeps us sane.",
                "Beats staring at boarded windows all evening. Glad you caught it.",
            },
            aiBias = { compassion = 2, sociability = 2, warm = 2, friend = 2, family = 2, lover = 2, happy = 3, grateful = 2 },
            replies = {
                {
                    id = "gm_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Right? Feels good knowing you see it the same way." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    choices = {
                        {
                            id = "positive_apply",
                            label = "Next quiet hour we get, let's test those tips around camp.",
                            say = { "Next quiet hour we get, let's test those tips around camp." },
                            aiBias = { sociability = 1, loyalty = 2, tactical = 1 },
                            replies = {
                                { id = "gm_pa_def", tier = "fallback", lines = { "Deal. Better to practice before we actually need it." }, effects = { respect = 2, approval = 1 }, done = true },
                            },
                        },
                        {
                            id = "positive_reminisce",
                            label = "Reminds me of lazy evenings before everything went sideways.",
                            say = { "Reminds me of lazy evenings before everything went sideways." },
                            aiBias = { compassion = 2, warm = 2, family = 2, lover = 2, friend = 2 },
                            replies = {
                                { id = "gm_pr_def", tier = "fallback", lines = { "Feels like a lifetime ago. Thanks for talking." }, effects = { approval = 3, familiarity = 2 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "positive_keep_low",
                            label = "[Quiet] Just keep the volume barely above a whisper till morning.",
                            say = { "Just keep the volume barely above a whisper till morning." },
                            aiBias = { caution = 2, tactical = 2 },
                            replies = {
                                { id = "gm_pl_def", tier = "fallback", lines = { "Way ahead of you. Barely audible across the room." }, effects = { respect = 2 }, ["goto"] = "tactical_close" },
                            },
                        },
                    },
                },
                { id = "gm_pos_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Morale's fine, long as nobody forgets to check the locks." }, ["goto"] = "calm_close" },
                { id = "gm_pos_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Soft talk won't keep the dead off the fence." }, effects = { approval = -2, respect = -1 }, done = true },
                { id = "gm_pos_d", tier = "fallback", lines = { "Yeah, makes a real difference." }, effects = { approval = 1 }, ["goto"] = "calm_close" },
            },
        },
        {
            id = "neutral",
            label = "[Careful] Nice to catch a break, just keep the volume low so we don't draw company.",
            say = {
                "Nice to catch a break, just keep the volume low so we don't draw company.",
                "Fine by me, long as the curtains stay shut and the speaker stays low.",
            },
            aiBias = { guarded = 1, tactical = 2, caution = 2, suspicious = 2, afraid = 2, calm = 1 },
            replies = {
                { id = "gm_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Way ahead of you. Volume down, curtains drawn." }, effects = { respect = 2 }, ["goto"] = "calm_close" },
                { id = "gm_neu_g", when = { socialStyle = GUARD }, lines = { "Fair point. Kept it barely above a whisper anyway." }, effects = { approval = 1 }, ["goto"] = "tactical_close" },
                { id = "gm_neu_d", tier = "fallback", lines = { "Fair call. Low volume only." }, ["goto"] = "tactical_close" },
            },
        },
        {
            id = "negative",
            label = "[Dismiss] Feels like a waste of power watching old tapes while the world burns.",
            say = {
                "Feels like a waste of power watching old tapes while the world burns.",
                "Kill that screen - generator fuel's too scarce for reruns.",
            },
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1, annoyed = 3, angry = 2 },
            replies = {
                { id = "gm_neg_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Finally someone thinking straight. Power's too precious for reruns." }, effects = { respect = 3, approval = 1 }, action = "guard_perimeter", done = true },
                {
                    id = "gm_neg_a",
                    when = { combatStyle = { "aggressive", "hostile" }, mood = "stressed" },
                    lines = { "Nobody asked for a lecture. Mind your own watch." },
                    effects = { approval = -4, respect = -1, morale = -2 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "gm_neg_w", when = { socialStyle = WARM }, lines = { "That's pretty cold. People still need something to keep going." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gm_neg_s", when = { combatStyle = { "shaken", "exhausted" } }, lines = { "Just needed five minutes not thinking about the dead, alright?" }, effects = { approval = -2, morale = -3 }, done = true },
                { id = "gm_neg_d", tier = "fallback", lines = { "Suit yourself. I'll keep watch instead." }, effects = { approval = -1, respect = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "tactical",
            when = { combatStyle = "tactical" },
            label = "Anything practical in that broadcast we can turn into an advantage?",
            say = { "Anything practical in that broadcast we can turn into an advantage?" },
            aiBias = { tactical = 3, bravery = 1, loyalty = 1 },
            replies = {
                { id = "gm_tac_b", when = { combatStyle = { "tactical", "brave" } }, lines = { "Smart thinking. Caught a couple tricks for our next run." }, effects = { respect = 3, approval = 1 }, done = true },
                { id = "gm_tac_d", tier = "fallback", lines = { "Maybe a thing or two worth keeping in mind." }, effects = { respect = 1, familiarity = 1 }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.gossip.radio",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "RADIO_GOSSIP" },
    endings = {
        verify_close = { lines = { "Log the frequency and verify before we move." }, effects = { respect = 1 }, action = "share_gossip" },
    },
    opening = {
        { id = "gr_open_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Hey {listener.vocative}, come listen to this radio traffic - sounds like things are moving out there." } },
        { id = "gr_open_aebs_t", when = { topic = "aebs_alert", combatStyle = { "tactical", "brave" } }, lines = { "AEBS just pushed an emergency alert. Worth adjusting our plan before it hits." } },
        { id = "gr_open_aebs", when = { topic = "aebs_alert" }, lines = { "AEBS pushed an emergency broadcast. Sounds like rough conditions heading our way." } },
        { id = "gr_open_mil_g", when = { topic = "military_radio", socialStyle = GUARD }, lines = { "Picked up a military frequency. Hard to tell if it's real orders or a dead loop." } },
        { id = "gr_open_mil", when = { topic = "military_radio" }, lines = { "Picked up a military frequency. Someone's still trying to hold a line out there." } },
        { id = "gr_open_can", when = { topic = "cannibal_radio" }, lines = { "Caught a sick frequency - folks hunting survivors like game. Made my skin crawl." } },
        { id = "gr_open_trp", when = { topic = "looter_trap" }, lines = { "Heard a fake distress call. Classic ambush bait - glad we didn't bite." } },
        { id = "gr_open_pas", when = { topic = "pastor_radio" }, lines = { "Caught a preacher broadcasting on the airwaves. Still trying to keep folks' spirits up." } },
        { id = "gr_open_afr", when = { feeling = "afraid" }, lines = { "Heard static and voices on the dial - sounded bad out there, real bad." } },
        { id = "gr_open_sus", when = { feeling = "suspicious" }, lines = { "Picked up a weird signal on the radio. Smells like somebody fishing for strays." } },
        { id = "gr_open_def", tier = "fallback", lines = { "Caught something strange over the radio. Still trying to make sense of it." } },
    },
    choices = {
        {
            id = "positive",
            label = "Good catch letting me know. Whatever's out there, we watch each other's backs.",
            say = {
                "Good catch letting me know. Whatever's out there, we watch each other's backs.",
                "Glad you were listening. Together we can plan around whatever's rolling in.",
            },
            aiBias = { compassion = 2, sociability = 2, warm = 2, family = 2, lover = 2, grateful = 3, happy = 2 },
            replies = {
                {
                    id = "gr_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Appreciate that. Knowing you've got my back makes the static easier to stomach." },
                    effects = { approval = 3, respect = 1, morale = 3 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "gr_pos_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Words are cheap, keeping eyes open isn't." }, effects = { respect = 1, familiarity = 1 }, action = "guard_perimeter", done = true },
                { id = "gr_pos_s", when = { combatStyle = "shaken" }, lines = { "God, I hope so. That broadcast had my hands shaking." }, effects = { approval = 2, morale = 2 }, done = true },
                { id = "gr_pos_d", tier = "fallback", lines = { "Better to face it together than blind." }, effects = { approval = 1, familiarity = 1 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "neutral",
            label = "[Careful] Half the airwaves are traps or dead loops. Keep listening, don't jump at shadows.",
            say = {
                "Half the airwaves are traps or dead loops. Keep listening, don't jump at shadows.",
                "Write down the frequency and wait for a second confirmation before we bet on it.",
            },
            aiBias = { guarded = 1, tactical = 2, caution = 2, suspicious = 3, afraid = 2, calm = 1 },
            replies = {
                { id = "gr_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Exactly my read." }, effects = { respect = 2, familiarity = 1 }, ["goto"] = "verify_close" },
                { id = "gr_neu_w", when = { socialStyle = WARM }, lines = { "Probably smart. Still hate thinking someone needs help." }, effects = { familiarity = 1 }, ["goto"] = "verify_close" },
                { id = "gr_neu_d", tier = "fallback", lines = { "Smart call. I'll keep an ear on the dial." }, ["goto"] = "verify_close" },
            },
        },
        {
            id = "negative",
            label = "[Dismiss] Shut that radio off. Listening to ghosts just burns batteries and nerves.",
            say = {
                "Shut that radio off. Listening to ghosts just burns batteries and nerves.",
                "Dead batteries and trap frequencies - turn it off and watch the yard.",
            },
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1, annoyed = 3, angry = 2 },
            replies = {
                {
                    id = "gr_neg_tb",
                    when = { combatStyle = { "tactical", "brave" } },
                    lines = { "Running blind gets people killed. I'm keeping the dial on." },
                    effects = { approval = -2, respect = -2 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "gr_neg_w", when = { socialStyle = WARM }, lines = { "Easy. Knowing what's coming could save our necks." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gr_neg_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Don't tell me what to tune into." }, effects = { approval = -4, morale = -2 }, done = true },
                { id = "gr_neg_d", tier = "fallback", lines = { "Fine. Turning it down - don't say I didn't warn you." }, effects = { approval = -1 }, done = true },
            },
        },
        {
            id = "tactical",
            when = { combatStyle = "tactical" },
            label = "Treat it as live intel. Check sightlines and move only on our terms.",
            say = {
                "Treat it as live intel. Check sightlines and move only on our terms.",
                "Lock down the sightlines and don't let anyone slip inside our line.",
            },
            aiBias = { tactical = 3, bravery = 1, loyalty = 1 },
            replies = {
                { id = "gr_tac_b", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Securing the perimeter now." }, effects = { respect = 3, approval = 1 }, action = "guard_perimeter", done = true },
                { id = "gr_tac_d", tier = "fallback", lines = { "Roger that. Eyes on the approaches." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "trader",
            when = { roleID = "trader" },
            label = "If routes are shifting, supplies will spike. Want to check stock and trade?",
            say = {
                "If routes are shifting, supplies will spike. Want to check stock and trade?",
                "Word like that shakes up barter values fast - want to look over our packs?",
            },
            aiBias = { materialism = 3, sociability = 1 },
            replies = {
                { id = "gr_trd_m", when = { personalityMaterialism = "high" }, lines = { "Now you're talking. Let's check stock before prices climb." }, effects = { approval = 2, respect = 2 }, action = "trade", done = true },
                { id = "gr_trd_g", when = { socialStyle = GUARD }, lines = { "Always counting cash, huh? Alright, make it quick." }, effects = { familiarity = 1 }, action = "trade", done = true },
                { id = "gr_trd_d", tier = "fallback", lines = { "Always thinking about margins. Let's look over what we've got." }, effects = { familiarity = 1 }, action = "trade", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.gossip.world",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "GOSSIP" },
    endings = {
        stay_low = { lines = { "No rush to walk into trouble." }, effects = { familiarity = 1 }, action = "share_gossip" },
    },
    opening = {
        { id = "gw_open_grounded", when = { requiresTokens = { "slot.gossip_line" } }, lines = { "{slot.gossip_line}" } },
        { id = "gw_open_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Stay sharp out there, {listener.vocative} - word's going around that things are stirring up nearby." } },
        { id = "gw_open_ch_s", when = { topic = "chopper", combatStyle = "shaken" }, lines = { "Hear those rotors? That chopper's dragging every deadhead in the county straight to us." } },
        { id = "gw_open_ch", when = { topic = "chopper" }, lines = { "Hear those rotors? Chopper's going to drag every walker for miles." } },
        { id = "gw_open_al", when = { topic = "alarm" }, lines = { "Someone tripped a building alarm. Whole street lit up with deadheads." } },
        { id = "gw_open_fg_t", when = { topic = "fight", combatStyle = { "tactical", "brave" } }, lines = { "Shots rang out nearby. Either survivors holding ground or someone got jumped." } },
        { id = "gw_open_fg", when = { topic = "fight" }, lines = { "Heard gunfire nearby. Someone's having a rough day out there." } },
        { id = "gw_open_tok", when = { requiresTokens = { "slot.gossip_time" } }, lines = { "Word's going around {slot.gossip_time} - things are shifting fast out there." } },
        { id = "gw_open_afr", when = { feeling = "afraid" }, lines = { "Keep your voice down - word's spreading that trouble's moving right toward us." } },
        { id = "gw_open_ann", when = { feeling = "annoyed" }, lines = { "More mess brewing down the road. Never a quiet day out here." } },
        { id = "gw_open_def", tier = "fallback", lines = { "Word's going around - things are shifting fast out there." } },
    },
    choices = {
        {
            id = "positive",
            label = "Thanks for telling me. If we stick together, we'll make it through.",
            say = {
                "Thanks for telling me. If we stick together, we'll make it through.",
                "Good looking out. Keep close and let's decide our next move.",
            },
            aiBias = { compassion = 2, sociability = 2, warm = 2, friend = 1, family = 2, lover = 2, grateful = 3, happy = 2 },
            replies = {
                {
                    id = "gw_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Needed to hear that. Good knowing we're still looking out for people." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "gw_pos_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Hope's fine, just keep your head on a swivel." }, ["goto"] = "stay_low" },
                { id = "gw_pos_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Other folks' problems aren't ours." }, effects = { approval = -2, respect = -1 }, done = true },
                { id = "gw_pos_d", tier = "fallback", lines = { "Sticking together's the only thing that's worked so far." }, effects = { approval = 1 }, ["goto"] = "stay_low" },
            },
        },
        {
            id = "neutral",
            label = "[Careful] Let the dust settle before we stick our necks out.",
            say = {
                "Let the dust settle before we stick our necks out.",
                "Stay low, keep watching the street, and don't borrow trouble.",
            },
            aiBias = { guarded = 1, tactical = 2, caution = 2, suspicious = 2, afraid = 2, calm = 1 },
            replies = {
                { id = "gw_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Agreed. Patience keeps you alive." }, effects = { respect = 2 }, ["goto"] = "stay_low" },
                { id = "gw_neu_g", when = { socialStyle = GUARD }, lines = { "Glad you think so. Last thing we need is somebody else's mess." }, effects = { approval = 1 }, ["goto"] = "stay_low" },
                { id = "gw_neu_d", tier = "fallback", lines = { "Works for me." }, ["goto"] = "stay_low" },
            },
        },
        {
            id = "negative",
            label = "[Dismiss] Quit dwelling on rumors. Talking about every noise gets everyone jumpy.",
            say = {
                "Quit dwelling on rumors. Talking about every noise gets everyone jumpy.",
                "Save the scary stories - keep your eyes on the treeline instead.",
            },
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1, annoyed = 3, angry = 2 },
            replies = {
                { id = "gw_neg_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Fair enough. Less chatter, more watching the doors." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
                {
                    id = "gw_neg_a",
                    when = { combatStyle = { "aggressive", "hostile" } },
                    lines = { "I'm not panicking - I'm warning you. Don't snap at me." },
                    effects = { approval = -4, morale = -2 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "gw_neg_w", when = { socialStyle = WARM }, lines = { "Just trying to keep us informed. No need to bite my head off." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gw_neg_d", tier = "fallback", lines = { "Alright, dropping it. Eyes on the perimeter." }, effects = { approval = -1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "protective",
            when = { socialStyle = { "protective", "friendly", "warm" } },
            label = "Catch your breath - I'll take first watch.",
            say = {
                "Catch your breath - I'll take first watch.",
                "Sit down a minute, I'll hold the doorway and listen out.",
            },
            aiBias = { loyalty = 2, compassion = 2, warm = 1, family = 2, lover = 2, grateful = 2, sad = 2 },
            replies = {
                { id = "gw_pr_s", when = { combatStyle = { "shaken", "exhausted" } }, lines = { "Thank you. Seriously needed a minute." }, effects = { approval = 4, respect = 2, morale = 3 }, action = "guard_perimeter", done = true },
                { id = "gw_pr_g", when = { socialStyle = GUARD }, lines = { "Didn't expect that. Wake me if anything moves." }, effects = { approval = 2, respect = 2 }, action = "guard_perimeter", done = true },
                { id = "gw_pr_d", tier = "fallback", lines = { "Means a lot knowing someone's watching the door." }, effects = { approval = 2, respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
    },
})
