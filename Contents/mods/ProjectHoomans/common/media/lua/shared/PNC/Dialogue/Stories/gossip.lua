-- Closed-end interactive gossip stories (Media, Radio, World).
-- Replaces: story_gossip_media.convo, story_gossip_radio.convo, story_gossip_world.convo.
-- Uses diamond endings (`goto`), conditional `when`-gated choices, numeric `aiBias`,
-- clamped effects including `trust`, and pure ASCII 1993 Knox Country voice.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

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
        { id = "gm_open_vh_w", when = { topic = "home_vhs", socialStyle = WARM }, lines = { "Watched an old home tape. Strange how comforting it is seeing ordinary life again." } },
        { id = "gm_open_vh_g", when = { topic = "home_vhs", socialStyle = GUARD }, lines = { "Watched a home tape. Depressing staring at ghosts of the old world." } },
        { id = "gm_open_vh", when = { topic = "home_vhs" }, lines = { "Weird peeking into somebody else's old tape." } },
        { id = "gm_open_mr_w", when = { topic = "music_radio", socialStyle = WARM }, lines = { "Caught real music on the radio. Really lifted my mood." } },
        { id = "gm_open_mr", when = { topic = "music_radio" }, lines = { "Nice break from all the static on the radio." } },
        { id = "gm_open_def", tier = "fallback", lines = { "Nice to forget about the dead for five minutes." } },
    },
    choices = {
        {
            id = "positive",
            label = "Agree - good for morale",
            say = "Holding onto little pieces of normal life keeps us sane.",
            aiBias = { compassion = 2, sociability = 2, warm = 2, friend = 1 },
            replies = {
                {
                    id = "gm_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Right? Feels good knowing you see it the same way." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    choices = {
                        {
                            id = "positive_apply",
                            label = "Put those tips to use",
                            say = "Next quiet hour we get, let's test those tips around camp.",
                            aiBias = { sociability = 1, loyalty = 1 },
                            replies = {
                                { id = "gm_pa_def", tier = "fallback", lines = { "Deal. Better to practice before we actually need it." }, effects = { respect = 2, approval = 1 }, done = true },
                            },
                        },
                        {
                            id = "positive_reminisce",
                            label = "Share an old-world memory",
                            say = "Reminds me of lazy evenings before everything went sideways.",
                            aiBias = { compassion = 2, warm = 1, friend = 1 },
                            replies = {
                                { id = "gm_pr_def", tier = "fallback", lines = { "Feels like a lifetime ago. Thanks for talking." }, effects = { approval = 3, familiarity = 2 }, done = true },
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
            label = "Keep it practical - watch the noise",
            say = "Nice to catch a break, just keep the volume low so we don't draw company.",
            aiBias = { guarded = 1, tactical = 2, caution = 1 },
            replies = {
                { id = "gm_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Way ahead of you. Volume down, curtains drawn." }, effects = { respect = 2 }, ["goto"] = "calm_close" },
                { id = "gm_neu_g", when = { socialStyle = GUARD }, lines = { "Fair point. Kept it barely above a whisper anyway." }, effects = { approval = 1 }, ["goto"] = "tactical_close" },
                { id = "gm_neu_d", tier = "fallback", lines = { "Fair call. Low volume only." }, ["goto"] = "tactical_close" },
            },
        },
        {
            id = "negative",
            label = "Push back - waste of power and risky",
            say = "Feels like a waste of power watching old tapes while the world burns.",
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1 },
            replies = {
                { id = "gm_neg_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Finally someone thinking straight. Power's too precious for reruns." }, effects = { respect = 3, approval = 1 }, action = "guard_perimeter", done = true },
                {
                    id = "gm_neg_a",
                    when = { combatStyle = { "aggressive", "hostile" }, mood = "stressed" },
                    lines = { "Nobody asked for a lecture. Mind your own watch." },
                    effects = { approval = -4, respect = -1, morale = -2 },
                    choices = {
                        {
                            id = "deescalate",
                            label = "Back off - keep the peace",
                            say = "Alright, fair enough. Didn't mean to jump down your throat.",
                            aiBias = { forgiveness = 2, compassion = 1, sociability = 1 },
                            replies = {
                                { id = "gm_de_def", tier = "fallback", lines = { "Yeah. Just let me breathe for five minutes." }, effects = { approval = 2, respect = 1 }, done = true },
                            },
                        },
                        {
                            id = "double_down",
                            label = "Stand your ground",
                            say = "If a loud tape gets us overrun, it is my business.",
                            aiBias = { aggression = 2, bravery = 1, rival = 1 },
                            replies = {
                                { id = "gm_dd_def", tier = "fallback", lines = { "Unbelievable. Stay out of my way." }, effects = { approval = -5, respect = 1, morale = -3 }, done = true },
                            },
                        },
                    },
                },
                { id = "gm_neg_w", when = { socialStyle = WARM }, lines = { "That's pretty cold. People still need something to keep going." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gm_neg_s", when = { combatStyle = { "shaken", "exhausted" } }, lines = { "Just needed five minutes not thinking about the dead, alright?" }, effects = { approval = -2, morale = -3 }, done = true },
                { id = "gm_neg_d", tier = "fallback", lines = { "Suit yourself. I'll keep watch instead." }, effects = { approval = -1, respect = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "tactical",
            when = { combatStyle = "tactical" },
            label = "Tactical angle - log useful intel",
            say = "Anything practical in that broadcast we can turn into an advantage?",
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
        verify_close = { lines = { "Log the frequency and verify before we move." }, effects = { respect = 1 } },
    },
    opening = {
        { id = "gr_open_aebs_t", when = { topic = "aebs_alert", combatStyle = { "tactical", "brave" } }, lines = { "AEBS just pushed an emergency alert. Worth adjusting our plan before it hits." } },
        { id = "gr_open_aebs", when = { topic = "aebs_alert" }, lines = { "AEBS pushed an emergency broadcast. Sounds like rough conditions heading our way." } },
        { id = "gr_open_mil_g", when = { topic = "military_radio", socialStyle = GUARD }, lines = { "Picked up a military frequency. Hard to tell if it's real orders or a dead loop." } },
        { id = "gr_open_mil", when = { topic = "military_radio" }, lines = { "Picked up a military frequency. Someone's still trying to hold a line out there." } },
        { id = "gr_open_can", when = { topic = "cannibal_radio" }, lines = { "Caught a sick frequency - folks hunting survivors like game. Made my skin crawl." } },
        { id = "gr_open_trp", when = { topic = "looter_trap" }, lines = { "Heard a fake distress call. Classic ambush bait - glad we didn't bite." } },
        { id = "gr_open_pas", when = { topic = "pastor_radio" }, lines = { "Caught a preacher broadcasting on the airwaves. Still trying to keep folks' spirits up." } },
        { id = "gr_open_def", tier = "fallback", lines = { "Caught something strange over the radio. Still trying to make sense of it." } },
    },
    choices = {
        {
            id = "positive",
            label = "Reassure - we'll handle it together",
            say = "Good catch letting me know. Whatever's out there, we watch each other's backs.",
            aiBias = { compassion = 2, sociability = 2, warm = 2 },
            replies = {
                {
                    id = "gr_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Appreciate that. Knowing you've got my back makes the static easier to stomach." },
                    effects = { approval = 3, respect = 1, morale = 3 },
                    choices = {
                        {
                            id = "positive_hunker",
                            label = "Fortify and hunker down",
                            say = "Let's check the doors and hold tight till we know it's clear.",
                            aiBias = { caution = 2 },
                            replies = {
                                { id = "gr_ph_def", tier = "fallback", lines = { "Good call. Setting up tight until it blows over." }, effects = { respect = 2 }, action = "camp", done = true },
                            },
                        },
                        {
                            id = "positive_patrol",
                            label = "Keep watch together",
                            say = "Stay close - let's sweep the perimeter together.",
                            aiBias = { bravery = 2, loyalty = 1, tactical = 1 },
                            replies = {
                                { id = "gr_pp_def", tier = "fallback", lines = { "Right behind you. Eyes open." }, effects = { approval = 1, respect = 2 }, action = "guard_perimeter", done = true },
                            },
                        },
                    },
                },
                { id = "gr_pos_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Words are cheap, keeping eyes open isn't." }, effects = { respect = 1, familiarity = 1 }, action = "guard_perimeter", done = true },
                { id = "gr_pos_s", when = { combatStyle = "shaken" }, lines = { "God, I hope so. That broadcast had my hands shaking." }, effects = { approval = 2, morale = 2 }, done = true },
                { id = "gr_pos_d", tier = "fallback", lines = { "Better to face it together than blind." }, effects = { approval = 1, familiarity = 1 }, done = true },
            },
        },
        {
            id = "neutral",
            label = "Stay skeptical - verify before acting",
            say = "Half the airwaves are traps or dead loops. Keep listening, don't jump at shadows.",
            aiBias = { guarded = 1, tactical = 2, caution = 2 },
            replies = {
                { id = "gr_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Exactly my read." }, effects = { respect = 2, familiarity = 1 }, ["goto"] = "verify_close" },
                { id = "gr_neu_w", when = { socialStyle = WARM }, lines = { "Probably smart. Still hate thinking someone needs help." }, effects = { familiarity = 1 }, ["goto"] = "verify_close" },
                { id = "gr_neu_d", tier = "fallback", lines = { "Smart call. I'll keep an ear on the dial." }, ["goto"] = "verify_close" },
            },
        },
        {
            id = "negative",
            label = "Dismiss it - turn that junk off",
            say = "Shut that radio off. Listening to ghosts just burns batteries and nerves.",
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1 },
            replies = {
                {
                    id = "gr_neg_tb",
                    when = { combatStyle = { "tactical", "brave" } },
                    lines = { "Running blind gets people killed. I'm keeping the dial on." },
                    effects = { approval = -2, respect = -2 },
                    choices = {
                        {
                            id = "radio_concede",
                            label = "Concede - keep it quiet",
                            say = "Fine, keep it on - just low volume so we don't burn our last spare battery.",
                            aiBias = { forgiveness = 2, caution = 1 },
                            replies = {
                                { id = "gr_rc_def", tier = "fallback", lines = { "Fair enough. Short checks on the hour." }, effects = { respect = 2, approval = 1 }, done = true },
                            },
                        },
                        {
                            id = "radio_clash",
                            label = "Insist - it's dead weight",
                            say = "Don't expect me to haul batteries for static.",
                            aiBias = { aggression = 2, bravery = 1, rival = 1 },
                            replies = {
                                { id = "gr_rcl_def", tier = "fallback", lines = { "Fine. I'll carry my own gear and my own intel." }, effects = { approval = -4, respect = 1, morale = -2 }, done = true },
                            },
                        },
                    },
                },
                { id = "gr_neg_w", when = { socialStyle = WARM }, lines = { "Easy. Knowing what's coming could save our necks." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gr_neg_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Don't tell me what to tune into." }, effects = { approval = -4, morale = -2 }, done = true },
                { id = "gr_neg_d", tier = "fallback", lines = { "Fine. Turning it down - don't say I didn't warn you." }, effects = { approval = -1 }, done = true },
            },
        },
        {
            id = "tactical",
            when = { combatStyle = "tactical" },
            label = "Tactical response - lock down perimeter",
            say = "Treat it as live intel. Check sightlines and move only on our terms.",
            aiBias = { tactical = 3, bravery = 1, loyalty = 1 },
            replies = {
                { id = "gr_tac_b", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Securing the perimeter now." }, effects = { respect = 3, approval = 1 }, action = "guard_perimeter", done = true },
                { id = "gr_tac_d", tier = "fallback", lines = { "Roger that. Eyes on the approaches." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "trader",
            when = { roleID = "trader" },
            label = "Trader angle - check supply value",
            say = "If routes are shifting, supplies will spike. Want to check stock and trade?",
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
        stay_low = { lines = { "No rush to walk into trouble." }, effects = { familiarity = 1 } },
    },
    opening = {
        { id = "gw_open_ch_s", when = { topic = "chopper", combatStyle = "shaken" }, lines = { "Hear those rotors? That chopper's dragging every deadhead in the county straight to us." } },
        { id = "gw_open_ch", when = { topic = "chopper" }, lines = { "Hear those rotors? Chopper's going to drag every walker for miles." } },
        { id = "gw_open_al", when = { topic = "alarm" }, lines = { "Someone tripped a building alarm. Whole street lit up with deadheads." } },
        { id = "gw_open_fg_t", when = { topic = "fight", combatStyle = { "tactical", "brave" } }, lines = { "Shots rang out nearby. Either survivors holding ground or someone got jumped." } },
        { id = "gw_open_fg", when = { topic = "fight" }, lines = { "Heard gunfire nearby. Someone's having a rough day out there." } },
        { id = "gw_open_tok", when = { requiresTokens = { "slot.gossip_time" } }, lines = { "Word's going around {slot.gossip_time} - things are shifting fast out there." } },
        { id = "gw_open_def", tier = "fallback", lines = { "Word's going around - things are shifting fast out there." } },
    },
    choices = {
        {
            id = "positive",
            label = "Stay hopeful - check if anyone needs help",
            say = "Thanks for telling me. If we stick together, we'll make it through.",
            aiBias = { compassion = 2, sociability = 2, warm = 2, friend = 1 },
            replies = {
                {
                    id = "gw_pos_w",
                    when = { socialStyle = WARM },
                    lines = { "Needed to hear that. Good knowing we're still looking out for people." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    choices = {
                        {
                            id = "world_move_out",
                            label = "Move out together",
                            say = "Stay on my six and let's check the perimeter.",
                            aiBias = { bravery = 2, loyalty = 1 },
                            replies = {
                                { id = "gw_mo_def", tier = "fallback", lines = { "Right behind you. Lead the way." }, effects = { respect = 2 }, action = "follow", done = true },
                            },
                        },
                        {
                            id = "world_camp",
                            label = "Hold position and rest up",
                            say = "No sense rushing into trouble. Let's hold up here.",
                            aiBias = { caution = 2, guarded = 1 },
                            replies = {
                                { id = "gw_wc_def", tier = "fallback", lines = { "Smart call. Setting up camp right here." }, effects = { approval = 1 }, action = "camp", done = true },
                            },
                        },
                    },
                },
                { id = "gw_pos_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Hope's fine, just keep your head on a swivel." }, ["goto"] = "stay_low" },
                { id = "gw_pos_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Other folks' problems aren't ours." }, effects = { approval = -2, respect = -1 }, done = true },
                { id = "gw_pos_d", tier = "fallback", lines = { "Sticking together's the only thing that's worked so far." }, effects = { approval = 1 }, ["goto"] = "stay_low" },
            },
        },
        {
            id = "neutral",
            label = "Play it safe - stay quiet and observe",
            say = "Let the dust settle before we stick our necks out.",
            aiBias = { guarded = 1, tactical = 2, caution = 2 },
            replies = {
                { id = "gw_neu_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Agreed. Patience keeps you alive." }, effects = { respect = 2 }, ["goto"] = "stay_low" },
                { id = "gw_neu_g", when = { socialStyle = GUARD }, lines = { "Glad you think so. Last thing we need is somebody else's mess." }, effects = { approval = 1 }, ["goto"] = "stay_low" },
                { id = "gw_neu_d", tier = "fallback", lines = { "Works for me." }, ["goto"] = "stay_low" },
            },
        },
        {
            id = "negative",
            label = "Cut it short - stop spreading panic",
            say = "Quit dwelling on rumors. Talking about every noise gets everyone jumpy.",
            aiBias = { aggression = 2, stressed = 1, rival = 2, compassion = -1 },
            replies = {
                { id = "gw_neg_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Fair enough. Less chatter, more watching the doors." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
                {
                    id = "gw_neg_a",
                    when = { combatStyle = { "aggressive", "hostile" } },
                    lines = { "I'm not panicking - I'm warning you. Don't snap at me." },
                    effects = { approval = -4, morale = -2 },
                    choices = {
                        {
                            id = "world_deescalate",
                            label = "Ease off - didn't mean it like that",
                            say = "My bad. Nerves are frayed - I appreciate the heads-up.",
                            aiBias = { forgiveness = 2, compassion = 1 },
                            replies = {
                                { id = "gw_de_def", tier = "fallback", lines = { "Alright. Just don't shoot the messenger next time." }, effects = { approval = 2, respect = 1 }, done = true },
                            },
                        },
                        {
                            id = "world_escalate",
                            label = "Double down",
                            say = "Then keep your warnings useful instead of jumping at every sound.",
                            aiBias = { aggression = 2, bravery = 1, rival = 1 },
                            replies = {
                                { id = "gw_es_def", tier = "fallback", lines = { "Next time I'll let you walk straight into it." }, effects = { approval = -5, respect = 1, morale = -3 }, done = true },
                            },
                        },
                    },
                },
                { id = "gw_neg_w", when = { socialStyle = WARM }, lines = { "Just trying to keep us informed. No need to bite my head off." }, effects = { approval = -3, morale = -2 }, done = true },
                { id = "gw_neg_d", tier = "fallback", lines = { "Alright, dropping it. Eyes on the perimeter." }, effects = { approval = -1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "protective",
            when = { socialStyle = { "protective", "friendly", "warm" } },
            label = "Protective stance - take first watch",
            say = "Catch your breath - I'll take first watch.",
            aiBias = { loyalty = 2, compassion = 2, warm = 1 },
            replies = {
                { id = "gw_pr_s", when = { combatStyle = { "shaken", "exhausted" } }, lines = { "Thank you. Seriously needed a minute." }, effects = { approval = 4, respect = 2, morale = 3 }, action = "guard_perimeter", done = true },
                { id = "gw_pr_g", when = { socialStyle = GUARD }, lines = { "Didn't expect that. Wake me if anything moves." }, effects = { approval = 2, respect = 2 }, action = "guard_perimeter", done = true },
                { id = "gw_pr_d", tier = "fallback", lines = { "Means a lot knowing someone's watching the door." }, effects = { approval = 2, respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
    },
})
