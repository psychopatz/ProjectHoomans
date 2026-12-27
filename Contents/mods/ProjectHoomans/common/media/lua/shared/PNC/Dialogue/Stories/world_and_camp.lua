-- Closed-end world event, camp, storage, downtime, travel, weather & triage stories.
-- Distinct 1993 Knox Country voice, >= 3 choices at every branch, rotating `say`
-- arrays, bond/kinship/quadrant/topAnchorType reactivity, reusable Core fragments,
-- clamped effects, and systemic closure actions. Pure ASCII, Kahlua2-safe Lua 5.1.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")

local WARM = { "warm", "friendly", "protective" }

-- ============================================================================
-- 1. HELICOPTER OVERHEAD START (distinct high-stakes crisis branching)
-- ============================================================================
Stories.Define({
    id = "convo.event.house_alarm",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "WARN", subject = "HOUSE_ALARM" },
    opening = {
        { id = "ha_open_fam", when = { bondClass = "family", isEstranged = false }, lines = { "House alarm just tripped, {listener.vocative}! Every walker on the block is heading straight for us!" } },
        { id = "ha_open_lov", when = { relBond = { "lover", "spouse" } }, lines = { "Burglar alarm - grab my hand and move! That siren carries for blocks!" } },
        { id = "ha_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Burglar alarm tripped! Dinner bell's ringing for the whole neighborhood - what's our call?" } },
        { id = "ha_open_s", when = { combatStyle = "shaken" }, lines = { "Oh god, that alarm's deafening! They're going to swarm us from every side!" } },
        { id = "ha_open_afr", when = { feeling = "afraid" }, lines = { "That alarm's loud enough to wake the whole town! We have to run right now!" } },
        { id = "ha_open_ang", when = { feeling = "angry" }, lines = { "Damn burglar alarm! Whole street's about to flood - move or fight?" } },
        { id = "ha_open_d", tier = "fallback", lines = { "House alarm! That siren's going to pull every deadhead on the street - move or hold?" } },
    },
    choices = {
        {
            id = "pull_out_fast",
            label = "Leave the loot - cut through the back yard and pull two blocks clear!",
            say = {
                "Leave the loot - cut through the back yard and pull two blocks clear!",
                "Move out now before they box the street in! Stay tight!",
            },
            aiBias = { caution = 3, tactical = 2, shaken = 2, family = 2, lover = 2, afraid = 3, calm = 1 },
            replies = {
                {
                    id = "ha_po_t",
                    when = { combatStyle = { "tactical", "cold" } },
                    lines = { "Smart move. Break line of sight through the treeline and let them pile into the empty house." },
                    effects = { respect = 2, trust = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "ha_po_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Hate running from noise, but fine - keep moving and watch the alleys." }, effects = { approval = -1 }, action = "follow", done = true },
                { id = "ha_po_d", tier = "fallback", lines = { "Right behind you - let's put a couple fences between us and that siren!" }, effects = { approval = 2, morale = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "grab_and_go",
            label = "Thirty seconds - grab what's right in front of us and hit the back door!",
            say = {
                "Thirty seconds - grab what's right in front of us and hit the back door!",
                "Quick sweep, no dawdling - weapons ready and out the rear exit!",
            },
            aiBias = { bravery = 2, tactical = 2, loyalty = 1 },
            replies = {
                { id = "ha_gg_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "On it - I'll watch the front windows while you clear the counter!" }, effects = { respect = 2, familiarity = 1 }, action = "guard_perimeter", done = true },
                { id = "ha_gg_s", when = { combatStyle = "shaken" }, lines = { "Hurry, hurry - I can already hear them banging on the fence!" }, effects = { morale = -1 }, action = "follow", done = true },
                { id = "ha_gg_d", tier = "fallback", lines = { "Got your six - shout the second we're moving out!" }, effects = { familiarity = 1, respect = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "hold_chokepoint",
            label = "Weapons up! Funnel them through the porch and drop what rushes us!",
            say = {
                "Weapons up! Funnel them through the porch and drop what rushes us!",
                "Stand tight on the chokepoint - cover each other's flanks!",
            },
            aiBias = { bravery = 3, aggression = 2, loyalty = 2, admire = 1, angry = 3, proud = 2 },
            replies = {
                { id = "ha_hc_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Right beside you - nothing's getting past me while that alarm runs!" }, effects = { approval = 2, respect = 2, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "ha_hc_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Holding the door frame - call out if they flank the windows!" }, effects = { respect = 3, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "ha_hc_d", tier = "fallback", lines = { "Weapons ready. Don't let them push past the steps!" }, effects = { respect = 1, familiarity = 1 }, action = "guard_perimeter", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.event.helicopter_start",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "WARN", subject = "HELICOPTER" },
    opening = {
        { id = "hs_open_fam", when = { bondClass = "family", isEstranged = false }, lines = { "Chopper right overhead, {listener.vocative}! Stay close - every walker for ten blocks is going to swarm!" } },
        { id = "hs_open_lov", when = { relBond = { "lover", "spouse" } }, lines = { "That's a helicopter circling us - grab my hand and get off the street, love!" } },
        { id = "hs_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Rotors directly above us! That bird's dragging half the county onto our grid!" } },
        { id = "hs_open_s", when = { combatStyle = "shaken" }, lines = { "No, no, no - it's hovering right over us! They're all turning toward the noise!" } },
        { id = "hs_open_afr", when = { feeling = "afraid" }, lines = { "Chopper's right above us - please, get inside before they swarm the block!" } },
        { id = "hs_open_ang", when = { feeling = "angry" }, lines = { "Bastard chopper's dragging the whole county straight to our doorstep!" } },
        { id = "hs_open_d", tier = "fallback", lines = { "Hear those blades? Chopper's circling low - we're about to have wall-to-wall company!" } },
    },
    choices = {
        {
            id = "take_cover",
            label = "[Quiet] Inside, now - kill the lights, draw the curtains, and let that noise pass!",
            say = {
                "Inside, now - kill the lights, draw the curtains, and let that noise pass!",
                "Off the street! Four walls, shut doors, not a whisper till it leaves!",
            },
            aiBias = { caution = 3, compassion = 1, shaken = 2, guarded = 1, family = 2, lover = 2, afraid = 3, calm = 1 },
            replies = {
                {
                    id = "hs_tc_t",
                    when = { combatStyle = { "tactical", "cold" } },
                    lines = { "Smart call. Curtains shut, back exit unlocked in case they push the front glass." },
                    effects = { respect = 2, trust = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "hs_tc_a", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Hiding like rats won't save us if the windows go - keep a blade ready." }, effects = { approval = -1 }, action = "camp", done = true },
                { id = "hs_tc_d", tier = "fallback", lines = { "Right behind you. Everybody low and quiet till the rotors fade!" }, effects = { approval = 2, morale = 1 }, action = "camp", done = true },
            },
        },
        {
            id = "hold_perimeter",
            label = "Form up on the doorway! Don't let them surround us. Drop whatever pushes through!",
            say = {
                "Form up on the doorway! Don't let them surround us. Drop whatever pushes through!",
                "Weapons ready! Hold tight and cover each other's flanks!",
            },
            aiBias = { bravery = 3, loyalty = 2, tactical = 2, admire = 1, proud = 2, angry = 2 },
            replies = {
                { id = "hs_hp_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Right beside you - nothing gets past me to touch you!" }, effects = { approval = 2, respect = 2, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_hp_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Picking sightlines - watch your corners!" }, effects = { respect = 3, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_hp_s", when = { combatStyle = "shaken" }, lines = { "Too many of them... just don't leave me out here alone!" }, effects = { morale = -1 }, action = "follow", done = true },
                { id = "hs_hp_d", tier = "fallback", lines = { "Got your back. Shout if they breach behind us." }, effects = { familiarity = 1, respect = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "move_out",
            label = "Don't get trapped in a shoebox - stick to the treeline and pull clear now!",
            say = {
                "Don't get trapped in a shoebox - stick to the treeline and pull clear now!",
                "Move out before the streets clog solid! Keep together!",
            },
            aiBias = { bravery = 2, aggression = 1, tactical = 1, caution = -1 },
            replies = {
                { id = "hs_mo_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Staying put is a coffin once the herd arrives. Lead the way!" }, effects = { respect = 2 }, action = "follow", done = true },
                { id = "hs_mo_d", tier = "fallback", lines = { "Moving! Watch the alleys and don't trip!" }, effects = { familiarity = 1 }, action = "follow", done = true },
            },
        },
    },
})

-- ============================================================================
-- 2. HELICOPTER ENDED (upgraded from 2 flat choices -> 3 distinct + depth-2)
-- ============================================================================
Stories.Define({
    id = "convo.event.helicopter_ended",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "HELICOPTER" },
    endings = {
        after_chopper_calm = {
            lines = { "Still breathing after a chopper pass. I'll call that a win." },
            effects = { morale = 2, familiarity = 1 },
            action = "bond_milestone_check",
        },
    },
    opening = {
        { id = "he_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Thank god, the blades are finally fading... you alright, {listener.vocative}? No bites?" } },
        { id = "he_open_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Rotors are pulling east. Stay sharp - half the neighborhood's still wandering through our lanes." } },
        { id = "he_open_s", when = { combatStyle = "shaken" }, lines = { "Is it actually gone? My ears are still ringing... whole street's full of stragglers." } },
        { id = "he_open_grt", when = { feeling = "grateful" }, lines = { "It's finally gone... thank god we stuck together through that mess." } },
        { id = "he_open_afr", when = { feeling = "afraid" }, lines = { "Rotors are fading, but half the county's still shambling outside our windows..." } },
        { id = "he_open_d", tier = "fallback", lines = { "Chopper's finally heading off. Stirred up every walker within a mile - what's our play?" } },
    },
    choices = {
        {
            id = "regroup_rest",
            label = "Everyone check arms and necks first - catch your breath before we make a move.",
            say = {
                "Everyone check arms and necks first - catch your breath before we make a move.",
                "Take sixty seconds, drink water, and make sure nobody's hiding a scratch.",
            },
            aiBias = { compassion = 3, caution = 2, family = 3, lover = 3, friend = 1, grateful = 2, sad = 1, calm = 2 },
            replies = {
                {
                    id = "he_rr_warm",
                    when = { stance = "positive" },
                    lines = { "All clean here. Glad you checked on us before charging back outside." },
                    effects = { morale = 2, approval = 3, trust = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "he_rr_d", tier = "fallback", lines = { "Still in one piece. Never want to hear rotors like that again." }, effects = { morale = 2, approval = 2 }, ["goto"] = "after_chopper_calm" },
            },
        },
        {
            id = "clear_stragglers",
            label = "Quietly drop the stragglers drifting against our fences before they bunch up.",
            say = {
                "Quietly drop the stragglers drifting against our fences before they bunch up.",
                "Stay sharp - let's clear the immediate corners while they're still scattered.",
            },
            aiBias = { bravery = 3, tactical = 2, aggression = 1, angry = 2, proud = 2 },
            replies = {
                { id = "he_cs_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Right call. Pick them off in twos before they pack into a herd." }, effects = { respect = 3 }, action = "guard_perimeter", done = true },
                { id = "he_cs_d", tier = "fallback", lines = { "With you. Better to sweep now than get jumped at dusk." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "pull_out_quiet",
            label = "[Quiet] Too many dead drifting this way. Pack what's light and slip out the back lane.",
            say = {
                "Too many dead drifting this way. Pack what's light and slip out the back lane.",
                "This street's cooked for the next day. Let's relocate while there's still a gap.",
            },
            aiBias = { caution = 3, tactical = 2, shaken = 2, afraid = 3, suspicious = 1 },
            replies = {
                { id = "he_po_d", tier = "fallback", lines = { "Smart - no pride in fighting over a noisy street. On your lead." }, effects = { respect = 2, familiarity = 1 }, action = "follow", done = true },
            },
        },
    },
})

-- ============================================================================
-- 3. WORLD DISCOVERY (distinct Knox Country POIs + depth-2 tactical follow-up)
-- ============================================================================
Stories.Define({
    id = "convo.event.world_discovery",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "INFORM", subject = "WORLD_DISCOVERY" },
    opening = {
        { id = "wd_open_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Hold up, {listener.vocative} - stay on my shoulder, something ugly went down right here." } },
        { id = "wd_open_sg", when = { topic = "building_siege" }, lines = { "Look at those busted planks and spent brass - folks fought to the last round in there." } },
        { id = "wd_open_sh", when = { topic = "building_safehouse" }, lines = { "Boarded tight from the inside... somebody built a real safehouse here. Could still have stashed gear." } },
        { id = "wd_open_br", when = { topic = "building_burnt" }, lines = { "Charred frame, smell of wet ash still hanging in the air. Nothing survived that fire." } },
        { id = "wd_open_lt", when = { topic = "building_looted_trashed" }, lines = { "Drawers dumped, glass kicked in - raiders already stripped this place to the studs." } },
        { id = "wd_open_ch", when = { topic = "road_crash_horde" }, lines = { "Evacuation pileup ahead - trunks popped, bumpers tangled, and walkers still milling between the doors." } },
        { id = "wd_open_mw", when = { topic = "road_medical_wreck" }, lines = { "Wrecked ambulance up ahead - back doors half open. Might still be trauma kits inside." } },
        { id = "wd_open_afr", when = { feeling = "afraid" }, lines = { "Bad feeling about this place... whatever happened here left marks everywhere." } },
        { id = "wd_open_dis", when = { feeling = "disgust" }, lines = { "Ugh, look at this wreck. Smells like rot and old smoke - watch your boots." } },
        { id = "wd_open_def", tier = "fallback", lines = { "Hold up - something ugly went down right here. Eyes up." } },
    },
    choices = {
        {
            id = "check_supplies",
            label = "[Careful] Worth a quiet sweep - check corners first and grab only what matters.",
            say = {
                "Worth a quiet sweep - check corners first and grab only what matters.",
                "Stay close and move room by room. If anything's left, we take it.",
            },
            aiBias = { materialism = 3, bravery = 1, sociability = 1, happy = 1, proud = 1 },
            replies = {
                {
                    id = "wd_cs_t",
                    when = { combatStyle = { "tactical", "brave" } },
                    lines = { "Copy that. I'll hold the entry sightline while we check inside." },
                    effects = { respect = 2, familiarity = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                { id = "wd_cs_s", when = { combatStyle = "shaken" }, lines = { "Just make it fast - places like this give me chills." }, action = "follow", done = true },
                { id = "wd_cs_d", tier = "fallback", lines = { "Right behind you. In, out, no lingering." }, effects = { approval = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "stay_clear",
            label = "[Back off] Leave it alone. Half these spots are death traps with busted glass and blind doors.",
            say = {
                "Leave it alone. Half these spots are death traps with busted glass and blind doors.",
                "Not worth a bite for picked-over shelves. Give it a wide berth.",
            },
            aiBias = { caution = 3, guarded = 2, shaken = 2, family = 1, afraid = 3, disgust = 2, suspicious = 2 },
            replies = {
                { id = "wd_sc_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Agreed. Live to loot cleaner ground." }, effects = { respect = 2 }, done = true },
                { id = "wd_sc_d", tier = "fallback", lines = { "Smart call. Marking it in my head and keeping wide." }, effects = { familiarity = 1 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "clear_area",
            label = "Weapons up - draw out anything hiding inside before we cross the threshold.",
            say = {
                "Weapons up - draw out anything hiding inside before we cross the threshold.",
                "Clear the yard and tap the door first. Nobody walks in blind.",
            },
            aiBias = { aggression = 1, bravery = 3, loyalty = 2, tactical = 2 },
            replies = {
                { id = "wd_ca_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Now you're talking. Covering your flank on entry." }, effects = { respect = 2, morale = 1 }, action = "guard_perimeter", done = true },
                { id = "wd_ca_d", tier = "fallback", lines = { "Got your six. Let's make sure nothing's lurking behind the counters." }, effects = { respect = 1 }, action = "guard_perimeter", done = true },
            },
        },
    },
})

-- ============================================================================
-- 4. CAMP REST BREAK (all branches >= 3 choices + bond & injury awareness)
-- ============================================================================
Stories.Define({
    id = "convo.camp_rest_break",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "SUGGEST", subject = "REST" },
    opening = {
        { id = "cr_open_fam", when = { bondClass = { "family", "lover" }, isEstranged = false, mood = "tired" }, lines = { "My legs are about to fold, {listener.vocative}. Can we stop here and catch five?" } },
        { id = "cr_open_tir", when = { mood = "tired" }, lines = { "Running on fumes and blistered feet - mind if we hold up here and rest?" } },
        { id = "cr_open_ann", when = { feeling = "annoyed" }, lines = { "We've been marching nonstop for hours. Can we finally stop for five minutes?" } },
        { id = "cr_open_def", tier = "fallback", lines = { "Been on our feet for hours. Think we should set up camp and catch our breath?" } },
    },
    choices = {
        {
            id = "1",
            label = "Alright, drop packs and take a breather - I'll watch the perimeter.",
            say = {
                "Alright, drop packs and take a breather - I'll watch the perimeter.",
                "Good call. No sense pushing till we drop - let's set up right here.",
            },
            aiBias = { compassion = 3, caution = 1, family = 2, lover = 2, friend = 1, grateful = 2, sad = 2, calm = 2 },
            replies = {
                {
                    id = "cr_1_def",
                    tier = "fallback",
                    lines = { "Thank god. Dropping my pack for a minute feels like heaven.", "Appreciate it - my shoulders were screaming." },
                    effects = { trust = 1, approval = 1 },
                    action = "camp",
                    choices = {
                        {
                            id = "1a",
                            when = { injured = true },
                            label = "Hold still - let me check that dressing before you lie down.",
                            say = { "Hold still - let me check that dressing before you lie down." },
                            aiBias = { compassion = 3, family = 3, lover = 3 },
                            replies = {
                                { id = "cr_1a_def", tier = "fallback", lines = { "Good call. Been throbbing since that last scrap." }, effects = { trust = 2, approval = 3 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "1b",
                            label = "Get some shut-eye. I've got first watch.",
                            say = { "Get some shut-eye. I've got first watch." },
                            aiBias = { loyalty = 3, compassion = 2, family = 2, lover = 2 },
                            replies = {
                                { id = "cr_1b_def", tier = "fallback", lines = { "You're a lifesaver. Wake me in two hours for my shift." }, effects = { trust = 2, approval = 2 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "1c",
                            label = "Crack open a can and check your weapon while we've got quiet.",
                            say = { "Crack open a can and check your weapon while we've got quiet." },
                            aiBias = { tactical = 2, sociability = 2, friend = 2 },
                            replies = {
                                { id = "cr_1c_def", tier = "fallback", lines = { "Best part of a quiet stop - food and clean blades." }, effects = { approval = 1, respect = 2, morale = 2 }, done = true },
                            },
                        },
                        {
                            id = "1d",
                            label = "[Firm] Don't unpack everything. Ten minutes to catch breath, then we're moving.",
                            say = { "Don't unpack everything. Ten minutes to catch breath, then we're moving." },
                            aiBias = { caution = 2, tactical = 2, guarded = 1 },
                            replies = {
                                { id = "cr_1d_def", tier = "fallback", lines = { "Copy that. Boots staying laced." }, effects = { respect = 1 }, done = true },
                            },
                        },
                    },
                },
            },
        },
        {
            id = "2",
            label = "[Careful] Too exposed right here. Let's make it to the next sturdy house before we stop.",
            say = {
                "Too exposed right here. Let's make it to the next sturdy house before we stop.",
                "Give me five more minutes - I want four walls and a door lock before we sit.",
            },
            aiBias = { caution = 3, tactical = 2 },
            replies = {
                { id = "cr_2_def", tier = "fallback", lines = { "Fair point. Lead the way to a solid roof - I'll stay right on your heels." }, effects = { respect = 1 }, action = "follow", done = true },
            },
        },
        {
            id = "3",
            label = "[Firm] Can't stop yet. Shake it off and keep moving.",
            say = {
                "Can't stop yet. Shake it off and keep moving.",
                "Rest later - daylight's burning and we're not clear yet.",
            },
            aiBias = { aggression = 2, caution = -1, despise = 2, rival = 2, annoyed = 2, angry = 2 },
            replies = {
                { id = "cr_3_ann", when = { feelingFamily = "aversive" }, lines = { "Fine. Just don't snap at me when my knees give out." }, effects = { trust = -1, approval = -2, morale = -2 }, done = true },
                { id = "cr_3_def", tier = "fallback", lines = { "Copy that. Digging deep and staying behind you." }, effects = { approval = -1 }, action = "follow", done = true },
            },
        },
    },
})


require "PNC/Dialogue/Stories/world_and_camp_extended"
