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
        { id = "ha_open_d", tier = "fallback", lines = { "House alarm! That siren's going to pull every deadhead on the street - move or hold?" } },
    },
    choices = {
        {
            id = "pull_out_fast",
            label = "Bail out and break sightlines",
            say = {
                "Leave the loot - cut through the back yard and pull two blocks clear!",
                "Move out now before they box the street in! Stay tight!",
            },
            aiBias = { caution = 3, tactical = 2, shaken = 2, family = 2, lover = 2 },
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
            label = "Grab essentials and slip out the rear",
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
            label = "Hold the doorway and thin the pack",
            say = {
                "Weapons up! Funnel them through the porch and drop what rushes us!",
                "Stand tight on the chokepoint - cover each other's flanks!",
            },
            aiBias = { bravery = 3, aggression = 2, loyalty = 2, admire = 1 },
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
        { id = "hs_open_d", tier = "fallback", lines = { "Hear those blades? Chopper's circling low - we're about to have wall-to-wall company!" } },
    },
    choices = {
        {
            id = "take_cover",
            label = "Get indoors and cut every sound",
            say = {
                "Inside, now - kill the lights, draw the curtains, and let that noise pass!",
                "Off the street! Four walls, shut doors, not a whisper till it leaves!",
            },
            aiBias = { caution = 3, compassion = 1, shaken = 2, guarded = 1, family = 2, lover = 2 },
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
            label = "Weapons up - hold the chokepoint",
            say = {
                "Form up on the doorway! Don't let them surround us - drop whatever pushes through!",
                "Weapons ready! Hold tight and cover each other's flanks!",
            },
            aiBias = { bravery = 3, loyalty = 2, tactical = 2, admire = 1 },
            replies = {
                { id = "hs_hp_fam", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Right beside you - nothing gets past me to touch you!" }, effects = { approval = 2, respect = 2, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_hp_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Copy that. Picking sightlines - watch your corners!" }, effects = { respect = 3, morale = 2 }, action = "guard_perimeter", done = true },
                { id = "hs_hp_s", when = { combatStyle = "shaken" }, lines = { "Too many of them... just don't leave me out here alone!" }, effects = { morale = -1 }, action = "follow", done = true },
                { id = "hs_hp_d", tier = "fallback", lines = { "Got your back. Shout if they breach behind us." }, effects = { familiarity = 1, respect = 1 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "move_out",
            label = "Break out before they box us in",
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
        { id = "he_open_d", tier = "fallback", lines = { "Chopper's finally heading off. Stirred up every walker within a mile - what's our play?" } },
    },
    choices = {
        {
            id = "regroup_rest",
            label = "Check everyone for scratches and catch breath",
            say = {
                "Everyone check arms and necks first - catch your breath before we make a move.",
                "Take sixty seconds, drink water, and make sure nobody's hiding a scratch.",
            },
            aiBias = { compassion = 3, caution = 2, family = 3, lover = 3, friend = 1 },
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
            label = "Sweep the yard before stragglers pile up",
            say = {
                "Quietly drop the stragglers drifting against our fences before they bunch up.",
                "Stay sharp - let's clear the immediate corners while they're still scattered.",
            },
            aiBias = { bravery = 3, tactical = 2, aggression = 1 },
            replies = {
                { id = "he_cs_t", when = { combatStyle = { "tactical", "brave" } }, lines = { "Right call. Pick them off in twos before they pack into a herd." }, effects = { respect = 3 }, action = "guard_perimeter", done = true },
                { id = "he_cs_d", tier = "fallback", lines = { "With you. Better to sweep now than get jumped at dusk." }, effects = { respect = 2 }, action = "guard_perimeter", done = true },
            },
        },
        {
            id = "pull_out_quiet",
            label = "Slip out quietly - this block's too hot",
            say = {
                "Too many dead drifting this way. Pack what's light and slip out the back lane.",
                "This street's cooked for the next day. Let's relocate while there's still a gap.",
            },
            aiBias = { caution = 3, tactical = 2, shaken = 2 },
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
        { id = "wd_open_def", tier = "fallback", lines = { "Hold up - something ugly went down right here. Eyes up." } },
    },
    choices = {
        {
            id = "check_supplies",
            label = "Sweep it carefully for usable gear",
            say = {
                "Worth a quiet sweep - check corners first and grab only what matters.",
                "Stay close and move room by room. If anything's left, we take it.",
            },
            aiBias = { materialism = 3, bravery = 1, sociability = 1 },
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
            label = "Skirt wide - not worth bleeding over scraps",
            say = {
                "Leave it alone. Half these spots are death traps with busted glass and blind doors.",
                "Not worth a bite for picked-over shelves. Give it a wide berth.",
            },
            aiBias = { caution = 3, guarded = 2, shaken = 2, family = 1 },
            replies = {
                { id = "wd_sc_t", when = { combatStyle = { "tactical", "cold" } }, lines = { "Agreed. Live to loot cleaner ground." }, effects = { respect = 2 }, done = true },
                { id = "wd_sc_d", tier = "fallback", lines = { "Smart call. Marking it in my head and keeping wide." }, effects = { familiarity = 1 }, action = "share_gossip", done = true },
            },
        },
        {
            id = "clear_area",
            label = "Clear the perimeter first before stepping in",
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
        { id = "cr_open_def", tier = "fallback", lines = { "Been on our feet for hours. Think we should set up camp and catch our breath?" } },
    },
    choices = {
        {
            id = "1",
            label = "Make camp here and catch our breath",
            say = {
                "Alright, drop packs and take a breather - I'll watch the perimeter.",
                "Good call. No sense pushing till we drop - let's set up right here.",
            },
            aiBias = { compassion = 3, caution = 1, family = 2, lover = 2, friend = 1 },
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
                            label = "Check their wounds before they sit",
                            say = { "Hold still - let me check that dressing before you lie down." },
                            aiBias = { compassion = 3, family = 3, lover = 3 },
                            replies = {
                                { id = "cr_1a_def", tier = "fallback", lines = { "Good call. Been throbbing since that last scrap." }, effects = { trust = 2, approval = 3 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "1b",
                            label = "Take first watch so they can sleep",
                            say = { "Get some shut-eye. I've got first watch." },
                            aiBias = { loyalty = 3, compassion = 2, family = 2, lover = 2 },
                            replies = {
                                { id = "cr_1b_def", tier = "fallback", lines = { "You're a lifesaver. Wake me in two hours for my shift." }, effects = { trust = 2, approval = 2 }, action = "bond_milestone_check", done = true },
                            },
                        },
                        {
                            id = "1c",
                            label = "Split rations and check gear together",
                            say = { "Crack open a can and check your weapon while we've got quiet." },
                            aiBias = { tactical = 2, sociability = 2, friend = 2 },
                            replies = {
                                { id = "cr_1c_def", tier = "fallback", lines = { "Best part of a quiet stop - food and clean blades." }, effects = { approval = 1, respect = 2, morale = 2 }, done = true },
                            },
                        },
                        {
                            id = "1d",
                            label = "Keep it short - ten minutes max",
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
            label = "Push to a safer building first",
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
            label = "No time - keep moving",
            say = {
                "Can't stop yet. Shake it off and keep moving.",
                "Rest later - daylight's burning and we're not clear yet.",
            },
            aiBias = { aggression = 2, caution = -1, despise = 2, rival = 2 },
            replies = {
                { id = "cr_3_ann", when = { annoyed = true }, lines = { "Fine. Just don't snap at me when my knees give out." }, effects = { trust = -1, approval = -2, morale = -2 }, done = true },
                { id = "cr_3_def", tier = "fallback", lines = { "Copy that. Digging deep and staying behind you." }, effects = { approval = -1 }, action = "follow", done = true },
            },
        },
    },
})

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
        { id = "pf_open_def", tier = "fallback", lines = { "My pack's bursting at the seams. Want me to run this haul back to base storage?", "Maxed out on carry weight - should I unload at the stockpile?" } },
    },
    choices = {
        {
            id = "1",
            label = "Run it back to base and rest there",
            say = {
                "Haul it back to base storage and lighten your load.",
                "Take it home to the stockpile - no point breaking your back out here.",
            },
            aiBias = { caution = 2, loyalty = 1, compassion = 2, family = 2 },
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
            label = "Drop it off and double back to me",
            say = {
                "Run it back to base storage, then catch back up on my position.",
                "Quick drop at the stockpile and rejoin me - still more ground to cover.",
            },
            aiBias = { tactical = 3, loyalty = 2 },
            replies = {
                { id = "pf_2_def", tier = "fallback", lines = { "On it. Fast drop at base and I'm right back on your six." }, effects = { respect = 2, trust = 1 }, done = true },
            },
        },
        {
            id = "3",
            label = "Hold onto it a little longer",
            say = {
                "Hang onto it a few more minutes - we're nearly done clearing this block.",
                "Stick with me a bit longer, then we'll haul everything back together.",
            },
            aiBias = { materialism = 2, caution = 1, aggression = 1 },
            replies = {
                { id = "pf_3_ann", when = { annoyed = true }, lines = { "Alright, just don't expect me to sprint with fifty pounds on my spine." }, effects = { morale = -1, approval = -1 }, done = true },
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
        { id = "qm_open_def", tier = "fallback", lines = { "Strange having a quiet evening with no sirens or groans outside. Ever catch yourself missing life before Knox?" } },
    },
    choices = {
        {
            id = "positive",
            label = "Reflect warmly - grateful for who's still here",
            say = {
                "All the time. Miss the old world, sure, but I'm glad I've got people I actually trust beside me.",
                "Every single day. Still, surviving it with good people keeps me sane.",
            },
            aiBias = { compassion = 3, sociability = 2, warm = 2, family = 3, lover = 3, friend = 2 },
            replies = {
                {
                    id = "qm_p_w",
                    when = { socialStyle = WARM },
                    lines = { "Same here. Knowing you've got someone solid at your back makes the whole mess bearable." },
                    effects = { approval = 3, familiarity = 2, morale = 2 },
                    choices = {
                        {
                            id = "qm_toast_future",
                            label = "Promise to build something lasting",
                            say = { "We're not just scraping by forever. We're going to build a real home out of this." },
                            aiBias = { loyalty = 3, compassion = 2, family = 3, lover = 3 },
                            replies = {
                                { id = "qm_tf_def", tier = "fallback", lines = { "I'd like that. Count me in for the long haul." }, effects = { approval = 3, trust = 2, morale = 2 }, ["goto"] = "quiet_bonded" },
                            },
                        },
                        {
                            id = "qm_share_old_memory",
                            label = "Trade an old-world memory",
                            say = { "Honestly? I'd trade half my pack for a cold soda and a working porch light." },
                            aiBias = { sociability = 3, forthcoming = 2, friend = 2 },
                            replies = {
                                { id = "qm_sm_def", tier = "fallback", lines = { "Hah - add a cheeseburger and a quiet radio station and you've got a deal." }, effects = { approval = 2, morale = 3 }, ["goto"] = "quiet_bonded" },
                            },
                        },
                        {
                            id = "qm_turn_in_rest",
                            label = "Get some sleep while it's quiet",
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
            label = "Stay practical - focus on tomorrow",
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
            label = "Brush it off - reminiscing makes you soft",
            say = {
                "Waste of breath reminiscing. Getting sentimental gets you bitten.",
                "Drop the campfire poetry. Check your locks and get some sleep.",
            },
            aiBias = { aggression = 2, hostile = 2, stressed = 1, rival = 2, estranged = 2 },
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
        { id = "te_open_def", tier = "fallback", lines = { "Running low on canned goods and spare batteries. Up for a quick supply run down the strip?" } },
    },
    choices = {
        {
            id = "set_destination",
            label = "Confirm the run - pack light and move",
            say = {
                "Need canned goods and batteries from down the road before sunset. Let's roll.",
                "Pack light, bring a crowbar, and stick to the side streets.",
            },
            aiBias = { materialism = 2, bravery = 2, loyalty = 1 },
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
            label = "Check corridor threats first",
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
            label = "Call off the trip for now",
            say = {
                "Not worth sticking our necks out right now. We wait for a cleaner window.",
                "Hold off - too much risk for a handful of cans.",
            },
            aiBias = { caution = 3, shaken = 2, guarded = 1 },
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
        { id = "wc_open_u", tier = "fallback", lines = { "Hard to get a clean read on the sky from in here, though Kentucky weather flips fast." } },
    },
    choices = {
        {
            id = "wait_weather",
            label = "Hold up indoors and wait for a break",
            say = {
                "No point fighting the weather and the dead at the same time. Let's hole up till it clears.",
                "Good excuse to stay dry, mend gear, and wait out the worst of it.",
            },
            aiBias = { caution = 3, compassion = 1, shaken = 1, family = 1 },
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
            label = "Gear up and use the conditions to our advantage",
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
            label = "Do a short check nearby, then reassess",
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
        { id = "tr_open_def", tier = "fallback", lines = { "Caught a bad hit - stinging like hell, still keeping eyes forward!" } },
    },
    choices = {
        {
            id = "covered_for_treatment",
            label = "Fall back behind me - I'll cover while you wrap it",
            say = {
                "Step back behind me and tie off that bleed - I've got the front!",
                "Don't bleed out swinging - duck behind me and bandage up!",
            },
            aiBias = { loyalty = 3, compassion = 3, family = 3, lover = 3, tactical = 2 },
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
            label = "Stay steady - we're getting through this together",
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
            label = "Check if it's a bite - keep clear till we know",
            say = {
                "Tell me straight - scratch or bite? Keep space till we finish clearing.",
                "Don't hide it if teeth broke skin. Watch the door and stay apart till we check.",
            },
            aiBias = { caution = 3, guarded = 2, tactical = 2 },
            replies = {
                { id = "tr_bq", tier = "fallback", lines = { "I know the rules. Help clear the stragglers and I'll show you the wound clean." }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "refused",
            label = "Tough it out - eyes on the dead first",
            say = {
                "Wrap it when they're all down - eyes forward and keep swinging!",
                "Save the triage till the room's clear!",
            },
            aiBias = { aggression = 2, bravery = 2, rival = 2, despise = 2 },
            replies = {
                { id = "tr_ref", tier = "fallback", lines = { "Fine - teeth gritted, still swinging!" }, effects = { approval = -1, respect = 1 }, done = true },
            },
        },
    },
})
