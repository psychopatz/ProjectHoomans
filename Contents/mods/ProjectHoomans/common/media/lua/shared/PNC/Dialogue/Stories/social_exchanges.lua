-- Consolidated thematic social, colony, conflict, travel & wellbeing stories.
-- Refactored from flat 8-choice strategy dumps into crisp 3-to-4 choice closed-end
-- branching trees with rotating first-person `say`, bond/kinship/quadrant/anchor
-- reactivity, reusable Core fragments (`choicesRef`), clamped effects, and
-- systemic closure actions. Pure ASCII, Kahlua2-safe Lua 5.1.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "guarded", "withdrawn", "hostile" }

-- ============================================================================
-- 1. COLONY WORK STATUS EXCHANGE
-- ============================================================================
Stories.Define({
    id = "colony.work.status_exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "QUESTION", subject = "COLONY_WORK" },
    endings = {
        chores_sorted = {
            lines = { "Good knowing everyone's pulling their end of the rope." },
            effects = { respect = 1, morale = 1 },
            action = "bond_milestone_check",
        },
    },
    opening = {
        { id = "cw_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Back fence still has a loose plank and the rain barrels need checking, {listener.vocative}. Want to knock it out together?" } },
        { id = "cw_open_tired", when = { mood = "tired" }, lines = { "Chores are piling up faster than we can sleep - fence needs nails and water barrels are low." } },
        { id = "cw_open_ann", when = { feeling = "annoyed" }, lines = { "Fence plank's still loose and barrels are low - feels like I'm the only one noticing chores around here." } },
        { id = "cw_open_hap", when = { feeling = "happy" }, lines = { "Good stretch of quiet to patch that back fence and check the rain barrels. Want to team up?" } },
        { id = "cw_open_d", tier = "fallback", lines = { "Back fence still has a loose plank and the rain barrels need checking. How are we looking on chores?" } },
    },
    choices = {
        {
            id = "agreed",
            label = "Hand me a hammer and nails - we'll button it up before sunset.",
            say = {
                "Hand me a hammer and nails - we'll button it up before sunset.",
                "Count me in. Two pairs of hands get it done in half the time.",
            },
            aiBias = { loyalty = 3, sociability = 2, family = 2, lover = 2, friend = 2, happy = 2, grateful = 2, proud = 2 },
            replies = {
                { id = "cw_ag_warm", when = { stance = "positive" }, lines = { "That's what I like to hear. Grab the crowbar and I'll haul the planks." }, effects = { respect = 2, approval = 3, morale = 2 }, ["goto"] = "chores_sorted" },
                { id = "cw_ag_d", tier = "fallback", lines = { "Good. Let's keep the hammering quick so we don't pull anything off the road." }, effects = { respect = 2, approval = 1 }, ["goto"] = "chores_sorted" },
            },
        },
        {
            id = "deferred",
            label = "[Quiet] Leave the heavy hammering till morning - noise carries too far right now.",
            say = {
                "Leave the heavy hammering till morning - noise carries too far right now.",
                "Let's patch what's silent today and save the nails for daylight.",
            },
            aiBias = { caution = 3, tactical = 2, guarded = 1, afraid = 2, calm = 2 },
            replies = {
                { id = "cw_df_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Smart call. No sense ringing a dinner bell for two loose boards." }, effects = { respect = 2 }, done = true },
                { id = "cw_df_d", tier = "fallback", lines = { "Fair enough. I'll top off the water jugs quietly instead." }, effects = { familiarity = 1 }, done = true },
            },
        },
        {
            id = "refused",
            label = "[Refuse] Not the time for chores. Keep your weapon handy and your eyes on the yard.",
            say = {
                "Not the time for chores. Keep your weapon handy and your eyes on the yard.",
                "Handle it yourself - I've got bigger fires to put out.",
            },
            aiBias = { aggression = 2, hostile = 2, rival = 2, despise = 2, annoyed = 3, angry = 2 },
            replies = {
                {
                    id = "cw_rf_neg",
                    when = { stance = "negative" },
                    lines = { "Funny how some folks always disappear when the real work starts." },
                    effects = { approval = -3, morale = -1 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "cw_rf_d", tier = "fallback", lines = { "Fine. I'll keep eyes on the yard and handle the fence later." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 2. COMBAT AFTERMATH DEBRIEF
-- ============================================================================
Stories.Define({
    id = "combat.aftermath.debrief_exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "COMBAT" },
    opening = {
        { id = "ca_open_saved", when = { topAnchorType = "saved_from_incapacitation" }, lines = { "Still shaking from how close that got - you pulled me right out of their teeth. Any scratches on you?" } },
        { id = "ca_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "That got ugly fast - let me look at your arms, {listener.vocative}. Tell me nothing broke skin!" } },
        { id = "ca_open_afr", when = { feeling = "afraid" }, lines = { "My heart's still hammering... check your sleeves, tell me none of them got skin!" } },
        { id = "ca_open_prd", when = { feeling = "proud" }, lines = { "Clean work dropping that bunch - still, check your sleeves and make sure nobody took a nick." } },
        { id = "ca_open_d", tier = "fallback", lines = { "That got ugly fast. Catch any scratches or bites back there?" } },
    },
    choices = {
        {
            id = "debriefed",
            label = "Nothing through the jacket, thank god. Door's wedged - check your blade and catch your breath.",
            say = {
                "Nothing through the jacket, thank god. Door's wedged - check your blade and catch your breath.",
                "All clean here. Take a minute to reload and steady your hands.",
            },
            aiBias = { caution = 2, loyalty = 2, compassion = 2, family = 2, lover = 2, grateful = 2, calm = 2, proud = 1 },
            replies = {
                {
                    id = "ca_db_warm",
                    when = { stance = "positive" },
                    lines = { "Thank god... thought one of them had your sleeve for a second. Good fighting beside you." },
                    effects = { trust = 2, approval = 2, morale = 2 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "ca_db_d", tier = "fallback", lines = { "All clean on my end too. Checking magazines and listening at the door." }, effects = { trust = 1, morale = 1 }, done = true },
            },
        },
        {
            id = "shaken",
            label = "Not bit, just rattled. Give me ten seconds to get my hands steady.",
            say = {
                "Not bit, just rattled. Give me ten seconds to get my hands steady.",
                "Too close for comfort. Need a sip of water before we push on.",
            },
            aiBias = { shaken = 3, forthcoming = 2, compassion = 1, afraid = 3, sad = 1 },
            replies = {
                { id = "ca_sh_warm", when = { stance = "positive" }, lines = { "Hey - anyone who says they aren't shaking after that is lying. Take your minute, I've got the door." }, effects = { approval = 3, trust = 2, morale = 2 }, action = "bond_milestone_check", done = true },
                { id = "ca_sh_d", tier = "fallback", lines = { "Take your breath. I'll watch the window while your pulse drops." }, effects = { approval = 1, morale = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "refused",
            label = "[Firm] Talk later. Reload first and bolt the back door before more drift over.",
            say = {
                "Talk later. Reload first and bolt the back door before more drift over.",
                "Don't crowd me right now - watch the alley.",
            },
            aiBias = { guarded = 2, tactical = 2, aggression = 1, angry = 2, annoyed = 2, suspicious = 2 },
            replies = {
                { id = "ca_rf_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Copy. Silence on the line, eyes on the exits." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
                { id = "ca_rf_d", tier = "fallback", lines = { "Alright, alright - bolting the door and keeping quiet." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 3. FIRST CONTACT / STRANGER ENCOUNTER
-- ============================================================================
Stories.Define({
    id = "social.greeting.first_contact",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "GREETING", subject = "SOCIAL" },
    opening = {
        { id = "fc_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Thank goodness, a living face! I'm not looking for trouble - what's your story?" } },
        { id = "fc_open_with", when = { traits = { "Withdrawn" } }, lines = { "Stay back a step. Don't know you, and folks out here get jumpy fast." } },
        { id = "fc_open_w", when = { socialStyle = WARM }, lines = { "Good to see a living person. Steady now, I'm not looking for a fight." } },
        { id = "fc_open_g", when = { socialStyle = GUARD }, lines = { "Stay back a step. Keep your hands where I can see them." } },
        { id = "fc_open_c", when = { topic = "contextual" }, lines = { "Quiet street to be walking alone. Scavenging or looking for someone?" } },
        { id = "fc_open_sus", when = { feeling = "suspicious" }, lines = { "Hold it right there. Hands out where I can count fingers before you take another step." } },
        { id = "fc_open_hap", when = { feeling = "happy" }, lines = { "Hey there - always a relief running into someone still breathing on this stretch." } },
        { id = "fc_open_d", tier = "fallback", lines = { "Hold up a second. Still breathing - that's a good start." } },
    },
    choices = {
        {
            id = "accepted",
            label = "[Calm] Easy - weapon's lowered. Not looking to rob anybody, just trying to survive like you.",
            say = {
                "Easy - weapon's lowered. Not looking to rob anybody, just trying to survive like you.",
                "Relax, I'm friendly. Nice seeing someone who isn't trying to bite my neck.",
            },
            aiBias = { compassion = 3, forthcoming = 3, warm = 2, sociability = 2, happy = 2, calm = 2, grateful = 2 },
            replies = {
                {
                    id = "fc_ac_warm",
                    when = { stance = "positive" },
                    lines = { "Fair enough - step under the awning out of the street. Where are you coming from?" },
                    effects = { trust = 2, approval = 2, familiarity = 3 },
                    choices = {
                        {
                            id = "fc_share_road_news",
                            label = "Passed a rough pileup two blocks west - figured you ought to know.",
                            say = { "Passed a rough pileup two blocks west - figured you ought to know." },
                            aiBias = { sociability = 2, forthcoming = 2, tactical = 1 },
                            replies = {
                                { id = "fc_srn_d", tier = "fallback", lines = { "Appreciate the straight word. Good meeting someone decent." }, effects = { approval = 2, trust = 2, familiarity = 2 }, action = "share_gossip", done = true },
                            },
                        },
                        {
                            id = "fc_keep_moving_warm",
                            label = "Just passing through. Stay alive out here.",
                            say = { "Just passing through. Stay alive out here." },
                            aiBias = { caution = 2, compassion = 1 },
                            replies = {
                                { id = "fc_kmw_d", tier = "fallback", lines = { "You too. Keep clear of the main strip." }, effects = { approval = 1, familiarity = 1 }, done = true },
                            },
                        },
                        {
                            id = "fc_offer_help",
                            label = "You holding up alright on water and bandages?",
                            say = { "You holding up alright on water and bandages?" },
                            aiBias = { compassion = 3, loyalty = 1 },
                            replies = {
                                { id = "fc_oh_d", tier = "fallback", lines = { "Getting by for now - just glad someone still asks." }, effects = { approval = 3, familiarity = 2 }, action = "bond_milestone_check", done = true },
                            },
                        },
                    },
                },
                { id = "fc_ac_d", tier = "fallback", lines = { "Fair enough. Keep your hands visible and we've got no problem." }, effects = { trust = 1, familiarity = 2 }, done = true },
            },
        },
        {
            id = "cautious",
            label = "[Careful] Just passing through. You keep your corner, I'll keep mine.",
            say = {
                "Just passing through. You keep your corner, I'll keep mine.",
                "No trouble from me - just checking the road ahead and moving on.",
            },
            aiBias = { caution = 3, guarded = 2, tactical = 2, suspicious = 2, afraid = 2 },
            replies = {
                { id = "fc_ca_g", when = { socialStyle = GUARD }, lines = { "Smartest way to stay breathing. Move along cleanly." }, effects = { respect = 2, familiarity = 1 }, done = true },
                { id = "fc_ca_d", tier = "fallback", lines = { "Fair enough. Watch the treeline down that lane." }, effects = { familiarity = 1 }, done = true },
            },
        },
        {
            id = "blocked",
            label = "[Warn] That's close enough. Turn around and keep walking.",
            say = {
                "That's close enough. Turn around and keep walking.",
                "Not taking chances with strangers. Clear the road.",
            },
            aiBias = { hostile = 3, aggression = 2, rival = 2, angry = 3, suspicious = 2 },
            replies = {
                { id = "fc_bl_g", when = { socialStyle = GUARD }, lines = { "Suit yourself. Plenty of road without crowding you." }, effects = { approval = -2 }, action = "walk_away", done = true },
                { id = "fc_bl_d", tier = "fallback", lines = { "Easy - backing off. No need for trigger fingers." }, effects = { approval = -2, respect = 1 }, action = "walk_away", done = true },
            },
        },
    },
})

-- ============================================================================
-- 4. PERSONAL HISTORY / BEFORE JULY
-- ============================================================================
Stories.Define({
    id = "social.identity.personal_history",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "QUESTION", subject = "IDENTITY" },
    opening = {
        { id = "ph_open_fam", when = { bondClass = "family", isEstranged = false }, lines = { "Hard to picture Kentucky before July, isn't it, {listener.vocative}? Feels like a different lifetime." } },
        { id = "ph_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Feels good talking to someone who remembers normal life. What did you do before July?" } },
        { id = "ph_open_with", when = { traits = { "Withdrawn" } }, lines = { "Folks out here don't talk much about who they used to be. Doesn't end well." } },
        { id = "ph_open_w", when = { socialStyle = WARM }, lines = { "Feels good remembering normal life. What did you used to do around here?" } },
        { id = "ph_open_g", when = { socialStyle = GUARD }, lines = { "Careful what you share about your past out here." } },
        { id = "ph_open_sad", when = { feeling = "sad" }, lines = { "Keep thinking about who we were before July... feels like everybody I knew is a ghost now." } },
        { id = "ph_open_hap", when = { feeling = "happy" }, lines = { "Crazy thinking back to normal life in Kentucky - what did you used to do before all this?" } },
        { id = "ph_open_d", tier = "fallback", lines = { "Hard to picture this county before July. Where were you when it fell apart?" } },
    },
    choices = {
        {
            id = "shared",
            label = "Feels weird saying it out loud, but I miss the boring nine-to-five grind. What about you?",
            say = {
                "Feels weird saying it out loud, but I miss the boring nine-to-five grind. What about you?",
                "Worked hard, complained about traffic, never thought I'd miss it. How about you?",
            },
            aiBias = { forthcoming = 3, sociability = 2, warm = 2, family = 2, lover = 3, friend = 2, happy = 2, sad = 2, flirty = 1 },
            replies = {
                {
                    id = "ph_sh_w",
                    when = { socialStyle = WARM },
                    lines = { "Hah - same here. Funny how fast an ordinary life turns into something priceless." },
                    effects = { approval = 3, trust = 2, familiarity = 3 },
                    choices = {
                        {
                            id = "ph_ask_crew",
                            label = "Did you have people with you when the roads locked down?",
                            say = { "Did you have people with you when the roads locked down?" },
                            aiBias = { compassion = 2, forthcoming = 2, friend = 2 },
                            replies = {
                                { id = "ph_ac_d", tier = "fallback", lines = { "Lost touch with half of them by week two. Makes me hold onto good folks tighter now." }, effects = { approval = 2, trust = 2, familiarity = 2 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "ph_joke_normal",
                            label = "Remember thinking a flat tire or a late bill was a bad day?",
                            say = { "Remember thinking a flat tire or a late bill was a bad day?" },
                            aiBias = { sociability = 3, warm = 2 },
                            replies = {
                                { id = "ph_jn_d", tier = "fallback", lines = { "God, I'd take ten flat tires over one horde. Thanks for the laugh." }, effects = { approval = 3, morale = 3 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "ph_wrap_focus",
                            label = "Good knowing where you came from. Let's keep our heads sharp for tonight.",
                            say = { "Good knowing where you came from. Let's keep our heads sharp for tonight." },
                            aiBias = { caution = 2, tactical = 2 },
                            replies = {
                                { id = "ph_wf_d", tier = "fallback", lines = { "Agreed. Good talk." }, effects = { respect = 2 }, done = true },
                            },
                        },
                    },
                },
                { id = "ph_sh_d", tier = "fallback", lines = { "Funny how fast a regular job turns into trivia. Good knowing a bit about you." }, effects = { approval = 2, familiarity = 2 }, done = true },
            },
        },
        {
            id = "guarded",
            label = "[Careful] Let's just say I worked with my hands and leave the rest behind.",
            say = {
                "Let's just say I worked with my hands and leave the rest behind.",
                "Nothing glamorous - kept my head down before July, doing the same now.",
            },
            aiBias = { withdrawn = 2, caution = 2, guarded = 2, suspicious = 2, calm = 1 },
            replies = {
                { id = "ph_gd_d", tier = "fallback", lines = { "Fair enough. Past belongs to whoever survived it." }, effects = { respect = 1, familiarity = 1 }, done = true },
            },
        },
        {
            id = "refused",
            label = "[Dismiss] Doesn't matter what I did before. Only matters what keeps us alive today.",
            say = {
                "Doesn't matter what I did before. Only matters what keeps us alive today.",
                "I'd rather not dig up ghosts right now.",
            },
            aiBias = { withdrawn = 3, hostile = 1, rival = 2, estranged = 2, annoyed = 2, angry = 2, guilty = 2 },
            replies = {
                { id = "ph_rf_g", when = { socialStyle = GUARD }, lines = { "Can't blame you. My past is my own business too." }, effects = { respect = 1 }, done = true },
                { id = "ph_rf_d", tier = "fallback", lines = { "Fair enough. Eyes on today then." }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 5. KNOWLEDGE / GOSSIP EXCHANGE (preserves corroborated / contradicted / uncertain IDs!)
-- ============================================================================
Stories.Define({
    id = "knowledge.gossip.exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "GOSSIP", subject = "WORLD_KNOWLEDGE" },
    opening = {
        { id = "kg_open_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Glad I caught you, {listener.vocative} - heard any solid word on which roads are clear?" } },
        { id = "kg_open_w", when = { socialStyle = WARM }, lines = { "Good catching you - heard anything useful about clear roads or supplies nearby?" } },
        { id = "kg_open_g", when = { socialStyle = GUARD }, lines = { "Lot of wild rumors flying around. Heard anything that actually checks out?" } },
        { id = "kg_open_c", when = { topic = "contextual" }, lines = { "Saw smoke rising east of the river earlier. Heard anything?" } },
        { id = "kg_open_sus", when = { feeling = "suspicious" }, lines = { "Folks love spinning tall tales out here. Heard anything you actually saw with your own eyes?" } },
        { id = "kg_open_d", tier = "fallback", lines = { "Heard any word from down the road? Trying to piece together what's still standing." } },
    },
    choices = {
        {
            id = "corroborated",
            label = "Lines up with what I spotted myself - same tracks, same direction.",
            say = {
                "Lines up with what I spotted myself - same tracks, same direction.",
                "Yeah, that checks out. Saw signs of it firsthand on my last run.",
            },
            aiBias = { forthcoming = 3, tactical = 2, friend = 2, family = 2, happy = 1, grateful = 2 },
            replies = {
                { id = "kg_cr_l", when = { requiresTokens = { "slot.location" } }, lines = { "Tracks with what I witnessed near {slot.location}. Good knowing both reports line up." }, effects = { trust = 2, familiarity = 2 }, action = "share_gossip", done = true },
                { id = "kg_cr_d", tier = "fallback", lines = { "Both reports line up - at least we know it's solid intel." }, effects = { trust = 2, familiarity = 2 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "uncertain",
            label = "[Careful] Heard folks talking, nobody I'd bet my boots on yet. Best verify before acting.",
            say = {
                "Heard folks talking, nobody I'd bet my boots on yet. Best verify before acting.",
                "Could be real, could be shadows. Keep it in mind without jumping at it.",
            },
            aiBias = { caution = 3, guarded = 2, tactical = 1, suspicious = 2, calm = 1 },
            replies = {
                { id = "kg_un_d", tier = "fallback", lines = { "Smart way to play it. Rumors get careless people killed." }, effects = { respect = 2, familiarity = 1 }, done = true },
            },
        },
        {
            id = "contradicted",
            label = "[Firm] Doesn't square with what I saw myself. Somebody fed you a bad steer.",
            say = {
                "Doesn't square with what I saw myself. Somebody fed you a bad steer.",
                "I passed through there myself - wasn't anything like what they claimed.",
            },
            aiBias = { tactical = 2, bravery = 1, rival = 1, annoyed = 2, proud = 1 },
            replies = {
                {
                    id = "kg_ct_g",
                    when = { socialStyle = GUARD },
                    lines = { "You calling my source a liar, or did things shift after you left?" },
                    effects = { approval = -1, respect = 1 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "kg_ct_d", tier = "fallback", lines = { "Good thing you spoke up - saved me walking off bad intel." }, effects = { respect = 2, trust = 1 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "blocked",
            when = { socialStyle = GUARD },
            label = "[Dismiss] Save the chatter. Word gets around, and so does trouble.",
            say = {
                "Save the chatter. Word gets around, and so does trouble.",
                "Not trading rumors out in the open - keep your eyes up.",
            },
            aiBias = { hostile = 2, withdrawn = 2 },
            replies = {
                { id = "kg_bl_d", tier = "fallback", lines = { "Fair enough. Keep your eyes on the street then." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 6. CAMP CONFLICT MEDIATION
-- ============================================================================
Stories.Define({
    id = "social.conflict.mediate_exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "CONFLICT" },
    opening = {
        { id = "cm_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Folks are snapping at each other over watch shifts and rations, {listener.vocative}. Help me cool this down before someone walks." } },
        { id = "cm_open_ang", when = { feeling = "angry" }, lines = { "I've about had it with folks barking over watch shifts and rations. Fix this before somebody swings." } },
        { id = "cm_open_sad", when = { feeling = "sad" }, lines = { "Hate hearing our own crew tear at each other over rations and watch shifts. Help me calm this down." } },
        { id = "cm_open_d", tier = "fallback", lines = { "Everyone's snapping over the watch schedule and the pantry. Need to sort this out before someone walks." } },
    },
    choices = {
        {
            id = "reconciled",
            label = "[Calm] We're all short on sleep and thin on nerves. Lay out the ledger, split watch evenly, and drop the grudge.",
            say = {
                "We're all short on sleep and thin on nerves. Lay out the ledger, split watch evenly, and drop the grudge.",
                "Nobody's shortchanging anybody - let's reset shifts fair and keep this crew together.",
            },
            aiBias = { forgiveness = 3, compassion = 3, loyalty = 2, family = 2, lover = 2, calm = 3, grateful = 2, guilty = 2 },
            replies = {
                { id = "cm_rc_warm", when = { stance = "positive" }, lines = { "Thank god someone stepped in with a level head. I'll sign onto the new watch sheet." }, effects = { approval = 3, respect = 2, morale = 3 }, action = "mend_estrangement", done = true },
                { id = "cm_rc_d", tier = "fallback", lines = { "Fair enough. Split the shifts clean and I'll drop it." }, effects = { approval = 2, respect = 2, morale = 2 }, done = true },
            },
        },
        {
            id = "deferred",
            label = "Nobody makes good calls hungry and half-asleep. Get water, cool off, and talk tonight.",
            say = {
                "Nobody makes good calls hungry and half-asleep. Get water, cool off, and talk tonight.",
                "Take a breather first - shouting on an empty stomach won't fix the roster.",
            },
            aiBias = { caution = 3, tactical = 2, guarded = 1 },
            replies = {
                { id = "cm_dr_d", tier = "fallback", lines = { "Probably smart. Give folks an hour to cool down." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "strained",
            label = "[Firm] If you think I'm cutting corners, say it to my face. Otherwise pull your shift and shut up.",
            say = {
                "If you think I'm cutting corners, say it to my face. Otherwise pull your shift and shut up.",
                "Enough complaining. Nobody gets special treatment out here.",
            },
            aiBias = { aggression = 3, hostile = 2, rival = 2, nemesis = 3, despise = 2, angry = 4, annoyed = 3 },
            replies = {
                {
                    id = "cm_st_neg",
                    when = { stance = "negative" },
                    lines = { "Keep talking like a boss instead of a teammate and see who's left watching your back." },
                    effects = { approval = -4, morale = -2 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                { id = "cm_st_d", tier = "fallback", lines = { "Forget it. No point talking when nobody's listening." }, effects = { approval = -3, morale = -2 }, action = "escalate_rivalry", done = true },
            },
        },
    },
})

-- ============================================================================
-- 7. TRAVEL EXCURSION PLAN EXCHANGE
-- ============================================================================
Stories.Define({
    id = "travel.excursion.plan_exchange",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "TRAVEL" },
    opening = {
        { id = "tx_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Shelves are getting bare, {listener.vocative}. Stick with me on a quick run for canned goods and batteries?" } },
        { id = "tx_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Low on batteries and shelf rations. Got a clean route mapped if you want to hit the side streets." } },
        { id = "tx_open_afr", when = { feeling = "afraid" }, lines = { "Shelves are getting low, though honestly going back out there has my stomach in knots..." } },
        { id = "tx_open_d", tier = "fallback", lines = { "Running low on canned goods and spare batteries. Think we can pull off a quick supply run?" } },
    },
    choices = {
        {
            id = "agreed",
            label = "Pack light, crowbar handy, and stick to the west service alley to skip the main strip.",
            say = {
                "Pack light, crowbar handy, and stick to the west service alley to skip the main strip.",
                "Count me in - quick in-and-out before sunset.",
            },
            aiBias = { bravery = 2, materialism = 2, tactical = 2, proud = 2, happy = 1 },
            replies = {
                { id = "tx_ag_d", tier = "fallback", lines = { "Service alley avoids the worst corners. Ready when you are." }, effects = { respect = 2, familiarity = 1 }, choicesRef = "core.sub.squad_next_move" },
            },
        },
        {
            id = "deferred",
            label = "[Careful] Better wait for first light - and bring a second pair of eyes for cover.",
            say = {
                "Better wait for first light - and bring a second pair of eyes for cover.",
                "Hold off till the street settles and we've got backup.",
            },
            aiBias = { caution = 3, tactical = 2, guarded = 1 },
            replies = {
                { id = "tx_df_d", tier = "fallback", lines = { "Smart call. No sense rushing an ambush stretch blind." }, effects = { respect = 2 }, done = true },
            },
        },
        {
            id = "refused",
            label = "[Refuse] No sense sticking our necks out right now. Stretch what we have and stay put.",
            say = {
                "No sense sticking our necks out right now. Stretch what we have and stay put.",
                "Pass - too hot out there for a handful of batteries.",
            },
            aiBias = { caution = 3, shaken = 2, withdrawn = 1, afraid = 3, annoyed = 1 },
            replies = {
                { id = "tx_rf_d", tier = "fallback", lines = { "Fair enough. Staying behind solid walls till the odds look better." }, done = true },
            },
        },
    },
})

-- ============================================================================
-- 8. WELLBEING & NEEDS CHECK-IN (preserves depth-3 supply branch with >= 3 choices!)
-- ============================================================================
Stories.Define({
    id = "wellbeing.needs.checkin",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "QUESTION", subject = "WELLBEING" },
    opening = {
        { id = "wn_open_saved", when = { topAnchorType = "saved_from_incapacitation" }, lines = { "Still owe you one for pulling me out of that mess. Tell me straight - you need food, water, or bandages?" } },
        { id = "wn_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Don't brush me off, {listener.vocative} - are you actually eating and sleeping enough out here?" } },
        { id = "wn_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Glad you're still on your feet. Need anything while it's quiet?" } },
        { id = "wn_open_with", when = { traits = { "Withdrawn" } }, lines = { "You look half-spent. Don't tell me you're fine if you're running on empty." } },
        { id = "wn_open_w", when = { socialStyle = WARM }, lines = { "Need anything while we've got a quiet moment?" } },
        { id = "wn_open_g", when = { socialStyle = GUARD }, lines = { "Don't hide it if you're running on empty." } },
        { id = "wn_open_c", when = { topic = "contextual" }, lines = { "With water pressure gone and nights turning cold, how are you keeping up?" } },
        { id = "wn_open_sad", when = { feeling = "sad" }, lines = { "Heavy few days out here... tell me honestly, are you holding up alright?" } },
        { id = "wn_open_grt", when = { feeling = "grateful" }, lines = { "You've had my back all week - let me return the favor. Need food, water, or bandages?" } },
        { id = "wn_open_d", tier = "fallback", lines = { "You holding up alright? Looks like a rough stretch." } },
    },
    choices = {
        {
            id = "offer_supplies",
            label = "[Offer] If you're short on anything, tell me straight - we split what we have.",
            say = {
                "If you're short on anything, tell me straight - we split what we have.",
                "Running low on food or clean water? Speak up and let's check packs.",
            },
            aiBias = { compassion = 3, forthcoming = 2, loyalty = 2, family = 3, lover = 3, friend = 2, grateful = 3, happy = 2, guilty = 1 },
            replies = {
                {
                    id = "wn_os_q",
                    tier = "fallback",
                    lines = { "Just enough to get through the next stretch - food or clean water mostly." },
                    choicesRef = "core.sub.supply_followup",
                },
            },
        },
        {
            id = "holding_up",
            label = "Tired to the bone, sure, but still standing and ready to move.",
            say = {
                "Tired to the bone, sure, but still standing and ready to move.",
                "Getting by well enough. Just need a quiet roof once dusk hits.",
            },
            aiBias = { loyalty = 2, bravery = 2, tactical = 2, caution = 1, proud = 2, calm = 2 },
            replies = {
                { id = "wn_hu_warm", when = { stance = "positive" }, lines = { "Glad to hear it. Shout if that changes - don't try to tough out an empty stomach." }, effects = { approval = 2, morale = 2 }, action = "bond_milestone_check", done = true },
                { id = "wn_hu_d", tier = "fallback", lines = { "Good. Let's find four solid walls before dark." }, effects = { morale = 1, respect = 1 }, done = true },
            },
        },
        {
            id = "declined",
            label = "[Dismiss] I'm fine. Worry about your own pack and keep your eyes on the street.",
            say = {
                "I'm fine. Worry about your own pack and keep your eyes on the street.",
                "Don't fuss over me - I handle my own business.",
            },
            aiBias = { withdrawn = 3, guarded = 2, hostile = 1, rival = 2, estranged = 2, annoyed = 3, angry = 2 },
            replies = {
                { id = "wn_dc_g", when = { socialStyle = GUARD }, lines = { "Fair enough. Just don't slow us down." }, effects = { respect = 1 }, done = true },
                { id = "wn_dc_d", tier = "fallback", lines = { "Alright, message received. Eyes up then." }, effects = { approval = -1 }, done = true },
            },
        },
    },
})
