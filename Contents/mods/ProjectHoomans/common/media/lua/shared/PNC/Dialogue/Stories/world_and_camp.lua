-- Closed-end world event, camp, storage, downtime, travel, weather & triage stories.
-- Replaces: story_helicopter_event, story_world_discovery, story_camp_rest,
-- story_pack_full_deposit, story_quiet_moment, story_travel_excursion,
-- story_weather_context, branches/combat_wound_callouts.
-- Pure ASCII, human-readable choice labels, when-gated sub-choices, clamped effects.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "guarded", "withdrawn", "hostile" }

Stories.Define({
    id = "convo.event.helicopter_start",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "WARN", subject = "HELICOPTER" },
    opening = {
        { id = "hs_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Chopper overhead! Every deadhead in three blocks is about to swarm this spot!" } },
        { id = "hs_open_s", when = { combatStyle = "shaken" }, lines = { "That's a helicopter! It's circling right over us!" } },
        { id = "hs_open_d", tier = "fallback", lines = { "Hear those rotors? Chopper's hovering overhead - we're about to have company!" } },
    },
    choices = {
        {
            id = "take_cover",
            label = "Get indoors and stay quiet",
            say = "Inside, now - stay away from the windows and let it pass!",
            aiBias = { caution = 2, compassion = 1, shaken = 2, guarded = 1 },
            replies = {
                { id = "hs_tc_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Good call. Shut the curtains and watch the doors." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_tc_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Hiding like rats won't save us if they break the glass." }, effects = { approval = -1 }, done = true },
                { id = "hs_tc_d", tier = "fallback", lines = { "Right behind you. Everybody keep your heads down!" }, effects = { approval = 2, morale = 1 }, action = "camp", done = true },
            },
        },
        {
            id = "hold_perimeter",
            label = "Weapons up - hold the perimeter",
            say = "Weapons ready! Hold tight and drop anything that pushes through!",
            aiBias = { bravery = 2, loyalty = 2, tactical = 2 },
            replies = {
                { id = "hs_hp_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Forming up - watch your sectors!" }, effects = { respect = 2, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_hp_s", when = { combatStyle = "shaken" }, lines = { "Too many of them... stick close to me!" }, effects = { morale = -1 }, action = "follow", done = true },
                { id = "hs_hp_d", tier = "fallback", lines = { "Got your back. Don't let any behind us." }, effects = { familiarity = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "move_out",
            label = "Move out before they box us in",
            say = "Don't let it trap us here - move out now before the streets fill up!",
            aiBias = { bravery = 2, aggression = 1, caution = -1 },
            replies = {
                { id = "hs_mo_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Smart - staying put is a death trap. Lead the way!" }, effects = { respect = 2 }, action = "follow", done = true },
                { id = "hs_mo_d", tier = "fallback", lines = { "Moving! Keep together and watch the corners!" }, effects = { familiarity = 1 }, action = "follow", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.event.helicopter_ended",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "INFORM", subject = "HELICOPTER" },
    opening = {
        { id = "he_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Rotors fading out. Don't relax yet - stragglers are still drifting around." } },
        { id = "he_open_d", tier = "fallback", lines = { "Finally... chopper's heading off. Whole neighborhood's stirred up now." } },
    },
    choices = {
        {
            id = "regroup_rest",
            label = "Catch our breath and check everyone",
            say = "Everyone still in one piece? Catch our breath before we move.",
            aiBias = { compassion = 2, caution = 1 },
            replies = {
                { id = "he_rr_d", tier = "fallback", lines = { "Still standing. Glad that noise is finally gone." }, effects = { morale = 2, approval = 2 }, done = true },
            },
        },
        {
            id = "clear_stragglers",
            label = "Sweep the perimeter for stragglers",
            say = "Stay sharp - clear out whatever it dragged in.",
            aiBias = { bravery = 2, aggression = 1, tactical = 2 },
            replies = {
                { id = "he_cs_d", tier = "fallback", lines = { "With you. Better to clear them now than get jumped later." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.event.world_discovery",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "INFORM", subject = "WORLD_DISCOVERY" },
    opening = {
        { id = "wd_open_sg", when = { topic = "building_siege" }, lines = { "Look at those barricades - folks made a last stand in there." } },
        { id = "wd_open_sh", when = { topic = "building_safehouse" }, lines = { "Somebody boarded this place up tight. Might still be supplies inside." } },
        { id = "wd_open_br", when = { topic = "building_burnt" }, lines = { "Whole shell burned out. Nothing good happened here." } },
        { id = "wd_open_lt", when = { topic = "building_looted_trashed" }, lines = { "Someone already tore through here. Place is picked clean." } },
        { id = "wd_open_ch", when = { topic = "road_crash_horde" }, lines = { "Pileup ahead - wrecked cars and deadheads all over it." } },
        { id = "wd_open_mw", when = { topic = "road_medical_wreck" }, lines = { "Medical wreck up ahead - might still be bandages or meds inside." } },
        { id = "wd_open_def", tier = "fallback", lines = { "Hold up - something went down here." } },
    },
    choices = {
        {
            id = "check_supplies",
            label = "Check it carefully for supplies",
            say = "Worth a quick sweep - stay close and see if anything useful's left.",
            aiBias = { materialism = 2, bravery = 1, sociability = 1 },
            replies = {
                { id = "wd_cs_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. I'll cover the doors while we check inside." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
                { id = "wd_cs_s", when = { combatStyle = "shaken" }, lines = { "Just make it fast - this place gives me the creeps." }, action = "follow", done = true },
                { id = "wd_cs_d", tier = "fallback", lines = { "Right behind you. Grab what we need and move." }, effects = { approval = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "stay_clear",
            label = "Keep our distance - not worth the risk",
            say = "Leave it alone. Places like this are traps waiting to spring.",
            aiBias = { caution = 2, guarded = 1, shaken = 1 },
            replies = {
                { id = "wd_sc_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Agreed. No point bleeding for scraps." }, effects = { respect = 2 }, done = true },
                { id = "wd_sc_d", tier = "fallback", lines = { "Smart call. Skirt around and keep moving." }, effects = { familiarity = 1 }, done = true },
            },
        },
        {
            id = "clear_area",
            label = "Clear the area first",
            say = "Weapons up - clear anything lurking before we step in.",
            aiBias = { aggression = 1, bravery = 2, loyalty = 1 },
            replies = {
                { id = "wd_ca_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Now you're talking. Moving in on your lead." }, effects = { respect = 2, morale = 1 }, action = "guard_perimeter", done = true },
                { id = "wd_ca_d", tier = "fallback", lines = { "Got your six. Make sure the perimeter's quiet." }, action = "guard_perimeter", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.camp_rest_break",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "REST" },
    opening = {
        { id = "cr_open_tir", when = { mood = "tired" }, lines = { "Running on fumes - mind if we hold up here and rest?" } },
        { id = "cr_open_def", tier = "fallback", lines = { "Been on our feet a while. Think we should set up camp and take a breather?" } },
    },
    choices = {
        {
            id = "1",
            label = "Sure, let's camp here",
            say = "Alright, take a breather - I'll watch the perimeter.",
            aiBias = { compassion = 2, caution = 1 },
            replies = {
                {
                    id = "cr_1_def",
                    tier = "fallback",
                    lines = { "Thanks. Setting up for a quick breather.", "Appreciate it. Won't take long." },
                    effects = { trust = 1 },
                    action = "camp",
                    choices = {
                        {
                            id = "1a",
                            when = { injured = true },
                            label = "Let me check your wounds first",
                            say = "Hold still - let me check that wound before you sit.",
                            aiBias = { compassion = 3 },
                            replies = {
                                { id = "cr_1a_def", tier = "fallback", lines = { "Good call. Been stinging since that last fight." }, effects = { trust = 2, approval = 2 }, done = true },
                            },
                        },
                        {
                            id = "1b",
                            label = "I'll take first watch",
                            say = "Get some shut-eye. I've got first watch.",
                            aiBias = { loyalty = 2, compassion = 1 },
                            replies = {
                                { id = "cr_1b_def", tier = "fallback", lines = { "You're a lifesaver." }, effects = { trust = 1, approval = 1 }, done = true },
                            },
                        },
                    },
                },
            },
        },
        {
            id = "2",
            when = { isNightOrDusk = true },
            label = "Too dark here - find a house",
            say = "Too exposed in the dark. Let's push to the next building first.",
            aiBias = { caution = 2, tactical = 1 },
            replies = {
                { id = "cr_2_def", tier = "fallback", lines = { "Fair point. Lead the way - I'll stay close." }, action = "follow", done = true },
            },
        },
        {
            id = "3",
            label = "No time, keep moving",
            say = "Can't stop right now. Keep moving.",
            aiBias = { aggression = 1, caution = -1 },
            replies = {
                { id = "cr_3_ann", when = { annoyed = true }, lines = { "Fine. Don't blame me if I slow us down." }, effects = { trust = -1, morale = -1 }, done = true },
                { id = "cr_3_def", tier = "fallback", lines = { "Copy that. Staying right behind you." }, effects = { trust = -1 }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.pack_full_deposit",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "SUGGEST", subject = "STORAGE" },
    opening = {
        { id = "pf_open_def", tier = "fallback", lines = { "My pack's getting heavy. Want me to run this haul back to base storage?", "Maxed out on carry weight - should I drop this at the stockpile?" } },
    },
    choices = {
        {
            id = "1",
            label = "Run it back to base storage",
            say = "Haul it back to base storage and lighten your load.",
            aiBias = { caution = 1, loyalty = 1 },
            replies = {
                { id = "pf_1_def", tier = "fallback", lines = { "Copy that. Heading back to unload into the stockpile." }, effects = { trust = 1 }, done = true },
            },
        },
        {
            id = "2",
            label = "Drop it off and come right back",
            say = "Run it back to base storage, then catch back up with me.",
            aiBias = { tactical = 2, loyalty = 1 },
            replies = {
                { id = "pf_2_def", tier = "fallback", lines = { "On it. Quick drop at base and I'm right back." }, effects = { trust = 1 }, done = true },
            },
        },
        {
            id = "3",
            label = "Hold onto it for now",
            say = "Hang onto it a little longer - we're not done looting yet.",
            aiBias = { materialism = 2 },
            replies = {
                { id = "pf_3_ann", when = { annoyed = true }, lines = { "Alright, just don't expect me to sprint with all this." }, effects = { morale = -1 }, done = true },
                { id = "pf_3_def", tier = "fallback", lines = { "Fair enough. I'll keep carrying it for now." }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.quiet_moment.downtime",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "CHAT", subject = "QUIET_MOMENT" },
    opening = {
        { id = "qm_open_def", tier = "fallback", lines = { "Strange having a quiet evening like this. Ever think about life before Knox?" } },
    },
    choices = {
        {
            id = "positive",
            label = "Reflect warmly - grateful for the crew",
            say = "All the time. Miss the old world, sure, but I'm glad I've got people I trust watching my back.",
            aiBias = { compassion = 2, sociability = 2, warm = 2, friend = 1 },
            replies = {
                { id = "qm_p_w", when = { socialStyle = WARM }, lines = { "Same here. A crew that looks out for each other makes all the difference." }, effects = { approval = 2, familiarity = 2 }, done = true },
                { id = "qm_p_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Sentiment doesn't bar the doors - but yeah, a reliable squad keeps us breathing." }, effects = { respect = 2, familiarity = 1 }, done = true },
                { id = "qm_p_d", tier = "fallback", lines = { "Appreciate hearing that. Makes the rough days easier." }, effects = { approval = 1, familiarity = 1 }, done = true },
            },
        },
        {
            id = "neutral",
            label = "Stay practical - focus on tomorrow",
            say = "Try not to get lost in the past. Rest up and stay sharp for tomorrow.",
            aiBias = { bravery = 1, loyalty = 1, tactical = 2 },
            replies = {
                { id = "qm_n_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Smart mindset. Nostalgia gets people careless." }, effects = { respect = 2, familiarity = 1 }, done = true },
                { id = "qm_n_d", tier = "fallback", lines = { "Fair point. Still nice to catch our breath." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "negative",
            label = "Brush it off - don't get soft",
            say = "Waste of time reminiscing. That world's dead - getting sentimental gets you bitten.",
            aiBias = { aggression = 2, hostile = 2, stressed = 1 },
            replies = {
                { id = "qm_g_w", when = { socialStyle = WARM }, lines = { "No need to be harsh. Remembering who we are is half why we're still fighting." }, effects = { approval = -2, respect = -1 }, done = true },
                { id = "qm_g_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Finally someone not crying over yesterday. Stay alive." }, effects = { respect = 2, approval = 1 }, done = true },
                { id = "qm_g_d", tier = "fallback", lines = { "Alright - message received. I'll keep it to myself." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.travel_excursion",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "SUGGEST", subject = "EXCURSION" },
    opening = {
        { id = "te_open_def", tier = "fallback", lines = { "Running low on canned goods and spare batteries. Up for a quick supply run?" } },
    },
    choices = {
        {
            id = "set_destination",
            label = "Confirm supply run destination",
            say = "Need canned goods and batteries from down the road before sunset.",
            aiBias = { materialism = 2, bravery = 1 },
            replies = {
                { id = "te_sd_d", tier = "fallback", lines = { "Pack light, keep the crowbar handy, and stick to the side streets." }, effects = { familiarity = 1 }, done = true },
            },
        },
        {
            id = "ask_threat",
            label = "Check corridor threats",
            say = "Heard anything about hordes or alarms along that street lately?",
            aiBias = { caution = 2, tactical = 2 },
            replies = {
                { id = "te_at_d", tier = "fallback", lines = { "Roads looked quiet earlier, though there's always a few near the gas station." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "call_off",
            label = "Call off the trip",
            say = "Not worth sticking our necks out right now.",
            aiBias = { caution = 2, shaken = 1 },
            replies = {
                { id = "te_co_d", tier = "fallback", lines = { "Fair enough. Better safe than cornered out there." }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.weather_context",
    owner = "ProjectHoomans",
    maxDepth = 1,
    trigger = { intent = "QUESTION", subject = "WEATHER" },
    opening = {
        { id = "wc_open_r", when = { raining = true }, lines = { "It's raining right now. I'd wait for a break." } },
        { id = "wc_open_c", when = { raining = false }, lines = { "Weather looks clear right now." } },
        { id = "wc_open_u", tier = "fallback", lines = { "Can't confirm the weather from here." } },
    },
    choices = {
        {
            id = "ack",
            label = "Got it",
            say = "Got it.",
            replies = {
                { id = "wc_ack_d", tier = "fallback", lines = { "Good. Let's plan around it." }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "combat.injury.triage_exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "CHECK", subject = "COMBAT_INJURY" },
    opening = {
        { id = "tr_open_def", tier = "fallback", lines = { "Still holding my ground - caught a hit and keeping eyes forward." } },
    },
    choices = {
        { id = "bite_non_lethal_stabilized", label = "Good - it's not turning me", say = "Saliva doesn't carry it here.", aiBias = { caution = 1 }, replies = { { id = "tr_bnl", tier = "fallback", lines = { "Thank god. Still stings awful - wrapping it tight now." }, effects = { morale = 1 }, done = true } } },
        { id = "bite_psychopath_threatened", label = "Lower that barrel - clear the dead first", say = "Lower that weapon right now!", aiBias = { aggression = 2, bravery = 1 }, replies = { { id = "tr_bpt", tier = "fallback", lines = { "Keep that barrel down! Clear the dead before anyone talks about executions." }, effects = { approval = -3 }, done = true } } },
        { id = "bite_quarantined", label = "Give me space - watch the door", say = "Keep your distance while we clear this.", aiBias = { caution = 2, guarded = 1 }, replies = { { id = "tr_bq", tier = "fallback", lines = { "I know the rules. Help clear the stragglers and I'll stay apart." }, done = true } } },
        { id = "covered_for_treatment", label = "Cover me while I bandage", say = "Hold them off while I wrap this.", aiBias = { loyalty = 2 }, replies = { { id = "tr_cft", tier = "fallback", lines = { "Thanks! Keep them off my back while I tie off this bleed." }, effects = { trust = 2 }, done = true } } },
        { id = "ordered_fallback", label = "Step back behind me", say = "Back up two steps - I'll cover.", aiBias = { tactical = 2 }, replies = { { id = "tr_ofb", tier = "fallback", lines = { "Alright, backing up behind you. Cover me while I catch my breath!" }, action = "follow", done = true } } },
        { id = "patched_push_on", label = "Bandage holds - keep pushing", say = "We're tight. Finish clearing.", aiBias = { bravery = 2 }, replies = { { id = "tr_ppo", tier = "fallback", lines = { "Dressings are tight. Stay on my side and we'll sweep the rest." }, done = true } } },
        { id = "reassured_bond", label = "Stay with me - we've got this", say = "Still breathing, still fighting.", aiBias = { compassion = 2, warm = 2 }, replies = { { id = "tr_rb", tier = "fallback", lines = { "Heard you loud and clear. Still swinging beside you." }, effects = { approval = 2, morale = 1 }, done = true } } },
        { id = "refused", label = "Not now - eyes on the dead", say = "Save it until we're clear.", aiBias = { aggression = 1 }, replies = { { id = "tr_ref", tier = "fallback", lines = { "Save the talk for when there aren't teeth snapping in our faces!" }, done = true } } },
    },
})
