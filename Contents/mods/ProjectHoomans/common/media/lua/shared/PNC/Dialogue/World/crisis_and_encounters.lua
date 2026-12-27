-- Consolidated ProjectHoomans world crises, tolls, surrender/ceasefire,
-- flee beats, territory arrivals, and base setup pools.
-- Replaces: world_alarm, world_chopper, world_combat_flee, world_looter_toll,
-- world_surrender_ceasefire, world_territory_arrival, world_base_setup
-- (plus world.alarm.react mirror from world_dialogue).
-- Pure ASCII, clipped crisis overrides, MarketSense toll tokens preserved.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function r(id, role, lines, extra)
    local when = role and { combatReactionRole = role } or {}
    local hasWhen = role ~= nil
    if extra then
        for k, v in pairs(extra) do
            if k ~= "tier" and k ~= "req" then when[k] = v; hasWhen = true end
        end
    end
    if extra and extra.req then when.requiresTokens = extra.req; hasWhen = true end
    return {
        id = id,
        tier = (extra and extra.tier) or nil,
        when = hasWhen and when or nil,
        lines = lines,
    }
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.world.alarm.react"] = { feelingPolicy = "contextual" },
        ["semantic.world.chopper.react"] = { feelingPolicy = "contextual" },
        ["semantic.combat.flee"] = { feelingPolicy = "contextual" },
        ["semantic.world.toll.demand"] = { feelingPolicy = "contextual" },
        ["semantic.combat.surrender"] = { feelingPolicy = "contextual" },
        ["semantic.world.territory.arrival"] = { feelingPolicy = "contextual" },
        ["semantic.world.base.setup"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.world.alarm.react"] = {
            r("wc_al_open_l", "house_alarm_open", {
                "House alarm going off {scene.location}! Move before the whole block swarms in!",
                "Burglar alarm {scene.location} - dinner bell's ringing! Let's go!",
            }, { tier = "override", requiresTokens = { "scene.location" } }),
            r("wc_al_open", "house_alarm_open", {
                "House alarm! Move before the whole block swarms in!",
                "Burglar alarm - dinner bell's ringing! Let's go!",
                "Hear that siren? Weapons ready and move!",
            }, { tier = "override" }),
            r("wc_al_reply", "house_alarm_reply", {
                "Let's clear out before a pack shows up!",
                "Eyes on the corners - they'll be pouring in any second.",
                "Stay mobile - no fighting a whole block over an alarm.",
            }),
            r("wc_al_chime", "house_alarm_chime", {
                "Watching the rear in case stragglers come through.",
                "Stay off the main street - that noise carries for blocks.",
            }),
            r("wc_al_eopen", "house_alarm_ended_open", {
                "Alarm's dead, but stay sharp for stragglers.",
                "Finally shut off. Watch the treeline - dead take a minute to arrive.",
            }),
            r("wc_al_ereply", "house_alarm_ended_reply", {
                "Silence after an alarm is never really safe. Eyes peeled.",
                "Check our sightlines before we relax.",
            }),
            r("wc_al_echime", "house_alarm_ended_chime", {
                "Looks clear on my side for now.",
                "Let's breathe and keep moving smart.",
            }),
            { id = "wc_al_afr", when = { feeling = "afraid" }, lines = { "That siren's deafening - run before the whole block pours in!" } },
            { id = "wc_al_ang", when = { feeling = "angry" }, lines = { "Damn burglar alarm - move fast before we're knee-deep in rotters!" } },
            { id = "wc_al_def", tier = "fallback", lines = { "That alarm's going to draw trouble - stay sharp!" } },
        },

        ["semantic.world.chopper.react"] = {
            r("wc_ch_open", "chopper_start_open", {
                "Chopper overhead! Get under a roof right now!",
                "Rotor blades! Get indoors and away from the windows!",
                "That chopper isn't here to rescue us. Find cover!",
            }, { tier = "override" }),
            r("wc_ch_reply", "chopper_start_reply", {
                "Inside now - before it hovers over us!",
                "Keep low and behind solid walls!",
            }),
            r("wc_ch_chime", "chopper_start_chime", {
                "Close the doors once we're inside!",
                "Keep quiet and wait it out.",
            }),
            r("wc_ch_eopen", "chopper_ended_open", {
                "Rotors fading out... chopper finally left.",
                "Gone, but wait a beat - streets will be messy.",
            }),
            r("wc_ch_ereply", "chopper_ended_reply", {
                "Good call waiting a beat. Weapons ready when we step out.",
                "Always leaves a mess of walkers behind. Stay tight.",
            }),
            r("wc_ch_echime", "chopper_ended_chime", {
                "Back to business - watch the corners.",
                "Next time I hear blades, straight indoors.",
            }),
            { id = "wc_ch_afr", when = { feeling = "afraid" }, lines = { "Get indoors right now - that bird's dragging the whole county on us!" } },
            { id = "wc_ch_ang", when = { feeling = "angry" }, lines = { "Damn chopper circling like a vulture - off the street, now!" } },
            { id = "wc_ch_def", tier = "fallback", lines = { "Helicopter noise - keep low and stay under cover!" } },
        },

        ["semantic.combat.flee"] = {
            r("wc_fl_looter", "flee_looter_open", { "This mark's crazy - bail!", "Not worth bleeding out over scraps - scatter!" }, { tier = "override" }),
            r("wc_fl_civ", "flee_civilian_open", { "Don't hurt me - I'm getting out of here!", "Stay back - I'm leaving!" }, { tier = "override" }),
            r("wc_fl_grd", "flee_grounded_open", { "Don't leave me here! Somebody grab me!", "Can't get up! Help me!" }, { tier = "override" }),
            r("wc_fl_car_n", "flee_carrying_open", { "Hold tight, {slot.passenger.name} - getting us out!" }, { tier = "override", req = { "slot.passenger.name" } }),
            r("wc_fl_car", "flee_carrying_open", { "Got you, hang on - getting us clear!" }, { tier = "override" }),
            r("wc_fl_last", "flee_last_standing_open", { "Everyone's dead - I'm getting out of here!", "Last one left - fall back!" }, { tier = "override" }),
            r("wc_fl_spr", "flee_spared_open", { "Running - don't shoot! I'm gone for good!", "Hands clear - clearing out!" }, { tier = "override" }),
            r("wc_fl_brk", "flee_morale_break_open", { "Too hot - bail out!", "Not worth dying over - I'm out!" }, { tier = "override" }),
            r("wc_fl_wit", "flee_witness_reply", { "Look at 'em run! Good riddance.", "Bolting - stay sharp in case they've got friends." }),
            { id = "wc_fl_afr", when = { feeling = "afraid" }, lines = { "Too many - run, run! Get clear right now!" } },
            { id = "wc_fl_ang", when = { feeling = "angry" }, lines = { "Tactical retreat - fall back and regroup!" } },
            { id = "wc_fl_def", tier = "fallback", lines = { "Fall back - get out of here!" } },
        },

        -- Toll encounters (MarketSense slot tokens preserved; prime Batch 3D story candidate)
        ["semantic.world.toll.demand"] = {
            r("wc_tl_ic", "toll_demand_item_cash_open", { "Hold up! Hand over that {slot.item} and ${slot.toll.amount} for safe passage!" }, { req = { "slot.item", "slot.toll.amount" } }),
            r("wc_tl_it", "toll_demand_item_open", { "Drop that {slot.item} as our toll and you walk away breathing!" }, { req = { "slot.item" } }),
            r("wc_tl_cs", "toll_demand_cash_open", { "Freeze! Our turf - ${slot.toll.amount} buys you safe passage!" }, { req = { "slot.toll.amount" } }),
            r("wc_tl_pd_o", "toll_paid_open", { "We're chill - for now. Move along.", "Pleasure doing business. Clear for the day." }),
            r("wc_tl_pd_rb", "toll_paid_reply", { "Enjoy it while you can. Next time won't be this easy." }, { combatStyle = "brave" }),
            r("wc_tl_pd_rs", "toll_paid_reply", { "Take it, just let us walk away." }, { combatStyle = "shaken" }),
            r("wc_tl_pd_rd", "toll_paid_reply", { "Fine. Keep your word and let us pass." }),
            r("wc_tl_lv_o", "toll_leave_open", { "Smart choice - get off our block before we change our minds!" }),
            r("wc_tl_lv_rb", "toll_leave_reply", { "Leaving on our own terms - don't follow us." }, { combatStyle = "brave" }),
            r("wc_tl_lv_rd", "toll_leave_reply", { "Relax, we're backing out now." }),
            r("wc_tl_rf_o", "toll_refused_open", { "Wrong answer! Take everything off 'em!", "You asked for this - light 'em up!" }, { tier = "override" }),
            r("wc_tl_rf_rb", "toll_refused_reply", { "Come and try it! You're not taking a thing!" }, { combatStyle = "brave" }),
            r("wc_tl_rf_ra", "toll_refused_reply", { "Over my dead body!" }, { combatStyle = "aggressive" }),
            r("wc_tl_rf_rd", "toll_refused_reply", { "No deal! Back off or we fight!" }),
            r("wc_tl_to", "toll_timeout_open", { "Time's up! Take 'em down!", "Done waiting - light 'em up!" }, { tier = "override" }),
            r("wc_tl_cm", "toll_countdown_mid", { "Clock's ticking! Hand it over or we take it off your body!" }),
            r("wc_tl_cf", "toll_countdown_final", { "Five... four... three... last chance!" }),
            r("wc_tl_bb", "toll_banter_broke", { "Empty pockets. Not even a dime on 'em?" }),
            r("wc_tl_bi", "toll_banter_item", { "I call dibs on that {slot.item}!" }, { req = { "slot.item" } }),
            r("wc_tl_bc", "toll_banter_cash", { "Easy - ${slot.toll.amount} straight to us." }, { req = { "slot.toll.amount" } }),
            r("wc_tl_ba", "toll_banter_armed", { "Careful, boss - they're armed. Keep sights on 'em." }),
            r("wc_tl_bin", "toll_banter_injured", { "Already bleeding - pay up before you collapse!" }),
            r("wc_tl_frs", "toll_flee_reply", { "Forget this - run!" }, { combatStyle = "shaken" }),
            r("wc_tl_frd", "toll_flee_reply", { "Not sticking around - move!" }),
            r("wc_tl_fco_p", "toll_flee_chase_open", { "Runner! Don't let {listener.him_her} get away!" }, { req = { "listener.him_her" } }),
            r("wc_tl_fco", "toll_flee_chase_open", { "Runner! Chase 'em down!" }),
            r("wc_tl_fcm_p", "toll_flee_chase_mate", { "Cut {listener.him_her} off!" }, { req = { "listener.him_her" } }),
            r("wc_tl_fcm", "toll_flee_chase_mate", { "Cut 'em off! Nobody bolts on us!" }),
            r("wc_tl_gl", "toll_gloat_leader", { "Easy pickings! Thought they were gonna cry!" }),
            r("wc_tl_gm", "toll_gloat_mate", { "Barely had to raise a finger. What a pushover!" }),
            r("wc_tl_lmo", "toll_linger_mock_open", { "Still hanging around? Beat it before we take your boots too!" }),
            r("wc_tl_lmm", "toll_linger_mock_mate", { "Looks like they're begging for round two, boss." }),
            r("wc_tl_lho", "toll_linger_hostile_open", { "Should've walked away - light 'em up!" }),
            r("wc_tl_int", "toll_intimidated_open", { "Whoa, easy! Not worth getting shot over - fall back!" }),
            r("wc_tl_inf", "toll_intimidate_fail_open", { "Think you can bluff us? Light 'em up!" }),
            r("wc_tl_mrc", "toll_recognized_mercy_open", { "Stand down - I remember you. You spared us before. No toll today." }),
            r("wc_tl_scr", "toll_loot_score_open", { "Score! That {slot.item} is gonna fetch plenty." }, { req = { "slot.item" } }),
            r("wc_tl_zint", "toll_zombie_interrupt_open", { "Deadheads on us! Deal with 'em first - settle this after!" }, { tier = "override" }),
            r("wc_tl_cb", "toll_companion_brave_chime", { "Don't give these rats a dime - give the word and we drop 'em." }),
            r("wc_tl_cc", "toll_companion_cautious_chime", { "They've got the drop on us - maybe just pay or back out." }),
            { id = "wc_tl_ang", when = { feeling = "angry" }, lines = { "Pay our toll right now or we take it off your corpse!" } },
            { id = "wc_tl_sus", when = { feeling = "suspicious" }, lines = { "Hands clear of your belt - drop the toll and back off." } },
            { id = "wc_tl_def", tier = "fallback", lines = { "Our turf - pay the toll or turn around!" } },
        },

        -- Surrender / ceasefire / ambush (prime Batch 3D story candidate)
        ["semantic.combat.surrender"] = {
            r("wc_sr_pl_i", "surrender_plea_looter_open", { "Alright, you win! Take my {slot.item}, just let us walk!" }, { req = { "slot.item" } }),
            r("wc_sr_pl", "surrender_plea_looter_open", { "Easy! Hands up - picked the wrong mark! Let us go!" }),
            r("wc_sr_pg_i", "surrender_plea_grounded_open", { "Don't finish me! Take my {slot.item} and let me live!" }, { req = { "slot.item" } }),
            r("wc_sr_pg", "surrender_plea_grounded_open", { "Please, I'm bleeding out - spare me!" }),
            r("wc_sr_pb", "surrender_plea_open", { "Hold fire! Hands up - you won this round, truce!" }, { combatStyle = "brave" }),
            r("wc_sr_ps", "surrender_plea_open", { "Please, stop! Hands up - don't shoot!" }, { combatStyle = "shaken" }),
            r("wc_sr_pd", "surrender_plea_open", { "Ceasefire! Hands up - I surrender!" }),
            r("wc_sr_al", "surrender_accept_looter_reply", { "Smart move. Back out slow before I change my mind!" }),
            r("wc_sr_all", "surrender_accept_looter_loot_reply", { "Drop the gear and scramble! Touch anything else and you're dead!" }),
            r("wc_sr_aa", "surrender_accept_reply", { "Drop your stance and get out of my sight - one pass!" }, { combatStyle = "aggressive" }),
            r("wc_sr_at", "surrender_accept_reply", { "Hold fire! Keep those hands visible and back out slowly." }, { combatStyle = "tactical" }),
            r("wc_sr_ad", "surrender_accept_reply", { "Alright, ceasefire! Clear out before I regret it." }),
            r("wc_sr_ac", "surrender_accept_chime", { "Keep an eye on them until they're clear of the block." }),
            r("wc_sr_ex", "surrender_looter_no_mercy_execute", { "No mercy! Put 'em in the dirt and strip the body!" }, { tier = "override" }),
            r("wc_sr_rjl", "surrender_reject_looter_reply", { "Hands up means squat to us - drop 'em!" }),
            r("wc_sr_rja", "surrender_reject_reply", { "Too late for hands up - you don't walk away from this!" }, { combatStyle = "aggressive" }),
            r("wc_sr_rjd", "surrender_reject_reply", { "No deal! Not trusting a word - keep fighting!" }),
            r("wc_sr_rvl", "surrender_revoked_looter_reply", { "Refused our toll and now you're begging? No mercy!" }),
            r("wc_sr_rvd", "surrender_revoked_reply", { "You already burned your chance - no ceasefire!" }),
            r("wc_sr_nmr", "surrender_no_mercy_reply", { "No mercy? Fine - taking you with me!" }),
            r("wc_sr_cr", "surrender_companion_ruthless_chime", { "Finish 'em - don't give 'em a chance to come back at us." }),
            r("wc_sr_cm", "surrender_companion_merciful_chime", { "They're beaten - no need for more blood. Let 'em walk." }),
            r("wc_sr_aw", "ambush_looter_warn_bystander", { "Stay out of this! Keep walking or you're next!" }),
            r("wc_sr_ach", "ambush_companion_chime", { "Raiders jumped someone - stepping in or keeping clear?" }),
            r("wc_sr_ab", "ambush_looter_intimidate_backoff", { "Too much heat! Crew, fall back!" }),
            r("wc_sr_anb", "ambush_neutral_betrayed", { "Wait - don't leave me here! Come back!" }),
            r("wc_sr_anr", "ambush_neutral_rescued_thanks", { "You actually stepped in - I owe you my life! Thank you!" }),
            { id = "wc_sr_afr", when = { feeling = "afraid" }, lines = { "Please, hold fire! Hands are empty - don't shoot!" } },
            { id = "wc_sr_gui", when = { feeling = "guilty" }, lines = { "We messed up - dropping weapons, let us leave!" } },
            { id = "wc_sr_def", tier = "fallback", lines = { "Hands up - ceasefire!" } },
        },

        ["semantic.world.territory.arrival"] = {
            r("wc_ta_oo", "own_base_open", { "Home sweet home! Good to be behind our own walls.", "Back at base - let's unload and catch our breath." }),
            r("wc_ta_or", "own_base_reply", { "Ready to drop this pack and check the stockpiles." }),
            r("wc_ta_oc", "own_base_chime", { "I'll double-check the gates while everyone settles in." }),
            r("wc_ta_ao", "allied_base_open", { "Allied camp ahead - keep weapons lowered." }),
            r("wc_ta_ar", "allied_base_reply", { "Safety on, hands visible. Maybe they've got news or trades." }),
            r("wc_ta_ac", "allied_base_chime", { "Check in with their lookouts so nobody gets jumpy." }),
            r("wc_ta_no", "neutral_base_open", { "Survivor outpost ahead - stay polite, no sudden moves." }),
            r("wc_ta_nr", "neutral_base_reply", { "Watching their lookouts just in case." }),
            r("wc_ta_nc", "neutral_base_chime", { "Keep our exit route in mind until we know they're friendly." }),
            r("wc_ta_ho", "hostile_base_open", { "Watch it - hostile turf! Weapons ready!" }, { tier = "override" }),
            r("wc_ta_hr", "hostile_base_reply", { "Tight formation. If they spot us, this goes loud fast." }),
            r("wc_ta_hc", "hostile_base_chime", { "Don't linger unless we're ready for a fight or a toll." }),
            r("wc_ta_lo", "left_hostile_base_open", { "Clear of their turf. Glad that didn't turn ugly." }),
            r("wc_ta_lr", "left_hostile_base_reply", { "Let's put more distance between us and them." }),
            r("wc_ta_lc", "left_hostile_base_chime", { "Check behind us for a block just in case." }),
            { id = "wc_ta_sus", when = { feeling = "suspicious" }, lines = { "Claimed turf ahead - watch the rooflines and keep your hands steady." } },
            { id = "wc_ta_hap", when = { feeling = "happy" }, lines = { "Good seeing a real camp wall ahead - stay sharp on approach." } },
            { id = "wc_ta_def", tier = "fallback", lines = { "Entering claimed territory - stay alert." } },
        },

        ["semantic.world.base.setup"] = {
            r("wc_bs_oao", "open_air_open", { "No roof, no walls? We're wide open out here!" }),
            r("wc_bs_oar", "open_air_reply", { "Better haul planks and put up a perimeter fast." }),
            r("wc_bs_oac", "open_air_chime", { "Start gathering lumber before dark." }),
            r("wc_bs_pso", "partial_shelter_open", { "Half roof, half open air - solid start if we fence off the yard." }),
            r("wc_bs_psr", "partial_shelter_reply", { "Keep an eye on the open side until it's walled off." }),
            r("wc_bs_psc", "partial_shelter_chime", { "Once we get beds inside, this place will feel solid." }),
            r("wc_bs_eio", "enclosed_indoor_open", { "Four walls, a roof, and room to breathe. Proper base." }),
            r("wc_bs_eir", "enclosed_indoor_reply", { "Let's check the windows and claim our beds." }),
            r("wc_bs_eic", "enclosed_indoor_chime", { "I'll help sort out the living space once we unpack." }),
            r("wc_bs_wao", "walls_added_open", { "Now we're talking - real walls and a roof!" }),
            r("wc_bs_war", "walls_added_reply", { "Huge upgrade. Feels way safer already." }),
            r("wc_bs_wac", "walls_added_chime", { "About time we had a dry ceiling to sleep under." }),
            r("wc_bs_rdo", "room_designated_open", { "Proper room set up now. Starting to feel organized." }),
            r("wc_bs_rdr", "room_designated_reply", { "Makes a big difference having a real spot to unwind." }),
            r("wc_bs_rdc", "room_designated_chime", { "Keep expanding like this and nobody'll want to leave." }),
            { id = "wc_bs_prd", when = { feeling = "proud" }, lines = { "Look at this setup - starting to look like a real fortress!" } },
            { id = "wc_bs_hap", when = { feeling = "happy" }, lines = { "Feels good putting down roots somewhere solid." } },
            { id = "wc_bs_def", tier = "fallback", lines = { "Base is coming together." } },
        },
    },
})
