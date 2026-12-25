-- Consolidated ProjectHoomans combat wounds, pain reactions, kill reactions,
-- and post-combat final-kill beats.
-- Replaces: combat_wounds, injury_pain, combat_wound_callouts,
-- combat_kill_reactions, post_combat_final_kill.
-- Also mirrors shared kill/wound pools from combat_dialogue cleanly.
-- Pure ASCII, clipped crisis barks, exact Reaction_Pools dynamic IDs preserved.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function single(id, line)
    return { { id = id, tier = "fallback", lines = { line } } }
end

local function makeRoleOrTopicPool(prefix, keyName, entries, defLine, req)
    local out = {}
    for k, line in pairs(entries) do
        local w = { [keyName] = k }
        if req then w.requiresTokens = req end
        out[#out + 1] = { id = prefix .. "_" .. k, when = w, lines = { line } }
    end
    out[#out + 1] = { id = prefix .. "_def", tier = "fallback", lines = { defLine } }
    return out
end

local PAIN_LINES = {
    scratch_minor = "Ah, scratched my {slot.wound.part}!",
    scratch_stoic = "Hmph. Barely grazed my {slot.wound.part}.",
    scratch_aggressive = "Bastard nicked my {slot.wound.part}!",
    laceration_moderate = "Gah! Cut open my {slot.wound.part}!",
    laceration_severe = "Agh! Torn deep across my {slot.wound.part}!",
    laceration_aggressive = "Sliced my {slot.wound.part}!",
    laceration_stoic = "Bad cut on my {slot.wound.part}. Still standing.",
    fracture = "Crack! Something broke in my {slot.wound.part}!",
    deep_wound = "Ripped wide open on my {slot.wound.part}!",
    deep_wound_glass = "Glass drove straight into my {slot.wound.part}!",
    burn = "Searing burn across my {slot.wound.part}!",
    bullet = "I'm shot! Round hit my {slot.wound.part}!",
    bullet_stoic = "Took a round in my {slot.wound.part}!",
    bite = "No! Teeth sank into my {slot.wound.part}!",
    bite_panicked = "No, no! It bit my {slot.wound.part} - get it off me!",
    bite_non_transmissible = "Teeth tore my {slot.wound.part}! Bleeding hard!",
    multiple_hits_severe = "Another hard hit on my {slot.wound.part}!",
}

local OBS_LINES = {
    open_wound = "Open wound on your {slot.wound.part}. Get that covered.",
    heavy_bleeding = "Bleeding hard from your {slot.wound.part}! Patch it right now!",
    dirty_bandage = "That bandage on your {slot.wound.part} looks filthy. Change it when you can.",
    suspected_infection = "That wound on your {slot.wound.part} might be infected.",
    medic_infection_assessment = "Hold still. That wound on your {slot.wound.part} is inflamed - needs disinfecting.",
    medic_triage_offer = "Hold still. Let me see that {slot.wound.part}.",
    limp_mobility = "You're favoring your {slot.wound.part}. Don't push your stride too hard.",
    multiple_wounds_escalation = "Hit again on your {slot.wound.part}! Taking too many wounds!",
    new_wound_noticed = "Wait - you took a new hit on your {slot.wound.part} too?",
    visible_bite = "Wait... is that a bite mark on your {slot.wound.part}?",
    feverish_weak = "You look feverish. Sit for a minute.",
    aid_supply_offer = "Got a bandage I can spare. Want it?",
    aid_treatment_offer = "Hold still and I'll put a dressing on that.",
    aid_no_supply = "Don't have any bandages either.",
    aid_refused = "Can't spare a dressing right now.",
    aid_acknowledged = "Alright. Let me know if that changes.",
    aid_dismissed = "Fine. I'll give you some room.",
    aid_taken = "There. You've got a bandage now.",
    aid_treated = "There. The dressing's on.",
    aid_changed = "Hang on. Can't help with it right now.",
    observer_supportive = "Sit down a second. Let me help with that.",
    observer_clinical = "Hold still. Let me look at that wound.",
    observer_protective = "Get that wound covered before we move.",
    observer_dismissive = "Get that dealt with. We can't keep stopping.",
    observer_hostile = "That's your problem. Keep it away from me.",
    aid_scarce = "Last dressing I've got. Need to keep it.",
    aid_disappointed = "Went out without a dressing? Take this one.",
    aid_hostile = "Sounds like your problem.",
    aid_gratitude = "Anytime. Take it easy for a minute.",
    aid_debt = "You don't owe me anything. Just get better.",
    aid_reassured = "I'm sure. You're the one who needs it.",
}

local ALLY_REACT_LINES = {
    family_bite_lethal = "No! Tell me it didn't break skin! I can't lose you!",
    family_critical = "You're bleeding so bad - stay awake! Keep pressure on it!",
    family_wounded = "You're hurt! Get behind me right now!",
    lover_bite_lethal = "No, no - look at me! Tell me it's just a scratch!",
    lover_critical = "Stay with me! Press down on it - I'm right here!",
    lover_wounded = "You're bleeding! Pull back right now, let me cover you!",
    friend_critical = "Hurt bad! Hang in there - I'm covering you!",
    friend_wounded = "You alright? Let me take point!",
    close_bond_bite_lethal = "No! Stay beside me - I'm not leaving you out here!",
    close_bond_critical = "Stay with me! Don't go down on my watch!",
    close_bond_patched = "Easy, watch that patched wound. Stick by my shoulder!",
    supportive_cover_wounded = "Fall back behind me - get that wrapped before you bleed out!",
    supportive_cover_patched = "Watch that dressing - shout if it starts soaking through!",
    tactical_cover_wounded = "Pull behind the line and tie that off!",
    tactical_cover_patched = "Keep that protected - hold spacing until clear!",
    squad_crossfire_wingman = "Closing the gap on your flank! Tighten up!",
    bite_non_transmissible_relief = "You're not turning - saliva doesn't spread it! Keep pressure on it!",
    low_rel_dismissive = "Quit groaning - hold your corner or get out of my way.",
    low_rel_bite_execution_threat = "You got bit. Stay five steps back, or I'm ending you the second you turn feverish.",
    psychopath_bite_execution_threat = "You're bitten. Forget bandages - putting you down before you turn.",
}

local RECEIVED_LINES = {
    bite_lethal = "It bit my {slot.wound.part}! Teeth went straight through!",
    bite_possible_exposure = "Teeth broke skin on my {slot.wound.part}! Help me clear out!",
    bite_confirmed_symptomatic = "Fever's burning and that bite on my {slot.wound.part} is throbbing!",
    bite_non_transmissible = "Teeth tore my {slot.wound.part}! Help me wrap it once we clear!",
    bullet = "I'm shot! Took a round in my {slot.wound.part}!",
    deep_wound_glass = "Glass went deep into my {slot.wound.part}!",
    deep_wound = "Deep gash on my {slot.wound.part} - gonna need stitches!",
    fracture = "Crack! Something snapped in my {slot.wound.part}!",
    burn = "Burned my {slot.wound.part} - skin's blistering bad!",
    laceration = "Slashed my {slot.wound.part}! Keep them back!",
    scratch = "Grazed my {slot.wound.part} - just a scratch.",
    post_combat_injury_check = "Area's clear, but my {slot.wound.part} needs attention right now.",
    severity_escalation = "My {slot.wound.part} is getting worse! Losing too much blood!",
    bandage_dirty = "Bandage on my {slot.wound.part} is soaked dirty - need a fresh one.",
    treatment_stabilized = "Got my {slot.wound.part} bound up tight. Bleeding's under control.",
    knox_symptom_onset = "Stomach's turning after that wound on my {slot.wound.part}...",
    fever_onset = "Burning up with fever - head's pounding.",
    cold_illness_onset = "Caught a nasty chill - can't stop coughing.",
    hypothermia_onset = "Hands are numb - freezing out here!",
    hyperthermia_onset = "Dizzy from the heat - overheating in this gear!",
    soaked_chill = "Soaked to the bone and shivering.",
}

local INJURED_FIGHTING = {
    with_wounds_head_neck_critical = "Blood in my eyes! {slot.wound.part} torn open - keep them off!",
    with_wounds_head_neck = "Watch my blind side - open cut on my {slot.wound.part}!",
    with_wounds_torso_critical = "Open wound on my {slot.wound.part}, {listener.name} - don't let them close in!",
    with_wounds_torso = "Still standing, {listener.name}, though my {slot.wound.part} is bleeding through!",
    with_wounds_pelvis_groin_severe = "{slot.wound.part} torn open - can barely pivot, hold my flank!",
    with_wounds_pelvis_groin = "Gash on my {slot.wound.part} - watch my side!",
    with_wounds_upper_limb_severe = "{slot.wound.part} bleeding bad - weapon feels heavy, still fighting!",
    with_wounds_upper_limb = "Open wound on my {slot.wound.part} - still swinging!",
    with_wounds_lower_limb_severe = "{slot.wound.part} giving way - can't sprint, hold the line!",
    with_wounds_lower_limb = "Footwork's sluggish from my {slot.wound.part} - stay tight!",
    with_wounds_minor = "Fighting through a cut on my {slot.wound.part}.",
    with_wounds_dirty_bandage = "Dressing on my {slot.wound.part} is filthy - need a clean wrap soon!",
    patched_up_head_neck_severe = "Bandages on my {slot.wound.part} barely holding - finish this fast!",
    patched_up_head_neck = "Dressing on my {slot.wound.part} is holding - keep fighting!",
    patched_up_torso_severe = "Wraps on my {slot.wound.part} soaking red - drop the rest quick!",
    patched_up_torso = "Bandage on my {slot.wound.part} holding - breathing hurts but I'm steady.",
    patched_up_pelvis_groin_severe = "Bound my {slot.wound.part} tight - keep them in front!",
    patched_up_pelvis_groin = "Wrapped my {slot.wound.part} - stride's short, still holding!",
    patched_up_upper_limb_severe = "Hurts like hell to swing with my {slot.wound.part} wrapped - still fighting!",
    patched_up_upper_limb = "Bandaged my {slot.wound.part} - still in the fight!",
    patched_up_lower_limb_severe = "Dressing on my {slot.wound.part} taking all I've got - stay on my shoulder!",
    patched_up_lower_limb = "Patched my {slot.wound.part} - standing my ground!",
    patched_up_minor = "Patched that scrape on my {slot.wound.part} - ready to finish.",
    with_wounds_bite_lethal = "Bleeding from this bite on my {slot.wound.part} - fighting till I drop!",
    with_wounds_bite_possible_exposure = "Teeth tore my {slot.wound.part} - help me clear out so I can wrap it!",
    with_wounds_bite_confirmed_symptomatic = "Fever's burning and my {slot.wound.part} bite's still bleeding!",
    with_wounds_bite_non_transmissible = "Open bite on my {slot.wound.part} - hurts bad, won't turn me!",
    patched_up_bite_lethal = "Wrapped the bite on my {slot.wound.part} - buying every minute I can!",
    patched_up_bite_possible_exposure = "Wrapped the bite on my {slot.wound.part} - praying no fever comes!",
    patched_up_bite_confirmed_symptomatic = "Bite on my {slot.wound.part} wrapped, fever setting in - let me hold the front!",
    patched_up_bite_non_transmissible = "Bite on my {slot.wound.part} wrapped tight - not turning!",
}

local function fk(id, role, style, lines)
    local when = { combatReactionRole = role }
    if style then when.socialStyle = style end
    return { id = id, when = when, lines = lines }
end

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "hostile", "guarded", "withdrawn" }

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        -- Wounds & pain (canonical semantic.* IDs only)
        ["semantic.combat.injury.pain_reaction"] = makeRoleOrTopicPool("wk_spr", "combatReactionRole", PAIN_LINES, "Gah, took a hit!"),
        ["semantic.combat.injury.visible_observation"] = makeRoleOrTopicPool("wk_svo", "combatReactionRole", OBS_LINES, "You're hurt. Take care of that wound."),
        ["semantic.combat.wound.ally_reaction"] = makeRoleOrTopicPool("wk_sar", "combatReactionRole", ALLY_REACT_LINES, "Stay sharp on your feet!"),
        ["semantic.combat.wound.received_beat"] = makeRoleOrTopicPool("wk_srb", "combatWoundType", RECEIVED_LINES, "Took a hit! Watch that angle!"),
        ["semantic.combat.fighting.injured_callout"] = makeRoleOrTopicPool("wk_sfi", "combatReactionRole", INJURED_FIGHTING, "Still fighting - keep spacing tight!"),

        -- Dynamic kill reactions (Reaction_Pools resolves semantic.combat.kill.<role>.<style>)
        ["semantic.combat.kill.witness.aggressive"] = { { id = "wk_kw_agg", tier = "fallback", lines = { "Nice hit! Drop the next one!", "That's how you put 'em down!" } } },
        ["semantic.combat.kill.witness.supportive"] = { { id = "wk_kw_sup", tier = "fallback", lines = { "Good shot! Still got your back.", "Nice work - stay steady." } } },
        ["semantic.combat.kill.witness.shaken"] = { { id = "wk_kw_shk", tier = "fallback", lines = { "Too close... is it down?", "Thank god you got it in time." } } },
        ["semantic.combat.kill.witness.brave"] = { { id = "wk_kw_brv", tier = "fallback", lines = { "Clean takedown! Keep pushing!", "One less - keep moving!" } } },
        ["semantic.combat.kill.witness.reserved"] = { { id = "wk_kw_res", tier = "fallback", lines = { "Target down. Watch the flank.", "Got it. Keep scanning." } } },
        ["semantic.combat.kill.witness.cold"] = { { id = "wk_kw_cld", tier = "fallback", lines = { "Dead. Next.", "Down. Don't waste time." } } },
        ["semantic.combat.kill.witness.practical"] = { { id = "wk_kw_prc", tier = "fallback", lines = { "One down. Check your corners.", "Clear. Stay sharp." } } },

        ["semantic.combat.kill.killer.aggressive"] = {
            { id = "wk_kk_agg_stomp", when = { combatTagTeamStomp = true }, lines = { "Stomped it flat! Nice knockdown!", "Finished that crawler - keep 'em coming!" } },
            { id = "wk_kk_agg_bh", when = { combatWeaponFamily = { "long_blade", "short_blade", "axe" }, combatHitZone = "head_neck" }, lines = { "Right through the skull!" } },
            { id = "wk_kk_agg_bl", when = { combatWeaponFamily = { "long_blunt", "short_blunt" } }, lines = { "Cracked its skull open!" } },
            { id = "wk_kk_agg_bd", when = { combatWeaponFamily = { "long_blade", "short_blade", "axe" } }, lines = { "Sliced clean through it!" } },
            { id = "wk_kk_agg_fn_1", when = { combatWeaponFamily = "firearm", combatSkillBand = "high", combatWeaponNamed = true }, lines = { "Dropped it cold - still got the touch!" } },
            { id = "wk_kk_agg_fn_2", when = { combatWeaponFamily = "firearm", combatSkillBand = "high", combatWeaponNamed = true }, lines = { "Dead center - this piece still shoots straight!" } },
            { id = "wk_kk_agg_f", when = { combatWeaponFamily = "firearm" }, lines = { "Dropped it right where it stood!" } },
            { id = "wk_kk_agg_def", tier = "fallback", lines = { "Stay down, you rotter!", "Who's next?!" } },
        },
        ["semantic.combat.kill.killer.supportive"] = {
            { id = "wk_kk_sup_stomp", when = { combatTagTeamStomp = true }, lines = { "Finished that one on the ground - good shove!", "Got the one you knocked down!" } },
            { id = "wk_kk_sup_bl", when = { combatWeaponFamily = { "long_blunt", "short_blunt" } }, lines = { "Got it - you alright?" } },
            { id = "wk_kk_sup_def", tier = "fallback", lines = { "Got that one off you - stay close!", "It's down, we're okay." } },
        },
        ["semantic.combat.kill.killer.shaken"] = {
            { id = "wk_kk_shk_fl", when = { combatWeaponFamily = "firearm", combatSkillBand = "low" }, lines = { "I actually hit it! Thank god!" } },
            { id = "wk_kk_shk_def", tier = "fallback", lines = { "Got it... hands are shaking.", "It's down... tell me that's all of them." } },
        },
        ["semantic.combat.kill.killer.brave"] = {
            { id = "wk_kk_brv_stomp", when = { combatTagTeamStomp = true }, lines = { "Put that downed one out for good!", "Good knockdown - finished it!" } },
            { id = "wk_kk_brv_fh", when = { combatWeaponFamily = "firearm", combatSkillBand = "high" }, lines = { "Clean shot - right where I aimed!" } },
            { id = "wk_kk_brv_bl", when = { combatWeaponFamily = { "long_blunt", "short_blunt" } }, lines = { "Solid swing - not getting back up!" } },
            { id = "wk_kk_brv_def", tier = "fallback", lines = { "Took it down! Keep the line!", "One more down!" } },
        },
        ["semantic.combat.kill.killer.reserved"] = { { id = "wk_kk_res", tier = "fallback", lines = { "Down. Moving on.", "Handled. Keep watching." } } },
        ["semantic.combat.kill.killer.cold"] = { { id = "wk_kk_cld", tier = "fallback", lines = { "Done. Next target.", "Finished it." } } },
        ["semantic.combat.kill.killer.practical"] = {
            { id = "wk_kk_prc_stomp", when = { combatTagTeamStomp = true }, lines = { "Finished the one on the floor. Good setup.", "Stomped it out - won't get back up." } },
            { id = "wk_kk_prc_un", when = { combatWeaponFamily = "unarmed" }, lines = { "Bare hands got it done. Keep moving." } },
            { id = "wk_kk_prc_bl", when = { combatWeaponFamily = { "long_blunt", "short_blunt" } }, lines = { "Good solid hit. Down." } },
            { id = "wk_kk_prc_bd", when = { combatWeaponFamily = { "long_blade", "short_blade", "axe" } }, lines = { "Clean cut. One less." } },
            { id = "wk_kk_prc_fn", when = { combatWeaponFamily = "firearm", combatSkillBand = "high", combatWeaponNamed = true }, lines = { "Dropped it cold - still shoots straight!" } },
            { id = "wk_kk_prc_f", when = { combatWeaponFamily = "firearm" }, lines = { "Shot landed. Watch your ammo." } },
            { id = "wk_kk_prc_def", tier = "fallback", lines = { "Got it. Check the perimeter.", "Down. Keep moving." } },
        },

        ["semantic.combat.human_kill.aggressive"] = single("wk_hk_agg", "They picked the wrong fight!"),
        ["semantic.combat.human_kill.supportive"] = single("wk_hk_sup", "Had to protect us... you hurt?"),
        ["semantic.combat.human_kill.shaken"] = single("wk_hk_shk", "Didn't have a choice... they were going to kill us."),
        ["semantic.combat.human_kill.brave"] = single("wk_hk_brv", "Hostile down! Stay ready!"),
        ["semantic.combat.human_kill.reserved"] = single("wk_hk_res", "Threat neutralized."),
        ["semantic.combat.human_kill.cold"] = single("wk_hk_cld", "One less raider breathing."),
        ["semantic.combat.human_kill.practical"] = single("wk_hk_prc", "Hostile's down. Check for more."),

        ["combat.kill.blade"] = makeRoleOrTopicPool("cd_kb", "topic", {
            aggressive_blade_head = "Took its head clean off.", brave_blade_head = "Clean cut. Next.",
            cold_blade_head = "Head came apart. Moving on.", practical_blade = "Blade did its job. Keep moving.",
            reserved_blade = "Down cleanly.", shaken_blade_head = "God... blood everywhere.",
        }, "Cut down."),
        ["combat.kill.firearm"] = makeRoleOrTopicPool("cd_kf", "topic", {
            aggressive_firearm_high_named_say_1 = "This piece still shoots straight.", aggressive_firearm_high_named_say_2 = "Right where I wanted it. Down.",
            brave_firearm_high = "Dead center. Keep moving.", cold_firearm_high = "Clean shot.",
            practical_firearm_high = "Good shot placement. Check the lane.", practical_firearm_low = "Hit it. Don't count on luck twice.",
            reserved_firearm = "Target down.", shaken_firearm_low = "I actually hit it.", supportive_firearm = "Got it. You good?",
        }, "Hit."),
        ["combat.kill.heavy_melee"] = makeRoleOrTopicPool("cd_km", "topic", {
            aggressive_axe_head = "Split it wide open.", aggressive_blunt = "Felt that one crack.",
            aggressive_spear = "That's why I like the reach.", brave_axe = "One chop. Done.",
            brave_spear = "Kept it right where I wanted it.", cold_heavy_melee = "Crushed it.",
            practical_axe_spear = "Good reach. Keep the line.", practical_blunt = "Crushed it. Watch the next one.",
            supportive_melee = "It's down. Keep close.",
        }, "It's down."),
        ["combat.kill.unarmed"] = makeRoleOrTopicPool("cd_ku", "topic", {
            practical_unarmed = "It's down. I need a weapon.", shaken_unarmed = "I did that with my hands.",
        }, "Down."),
        ["combat.reaction.kill_killer_aggressive"] = single("cd_rkka", "Got one. Who's next?"),
        ["combat.reaction.kill_killer_brave"] = single("cd_rkkb", "Down. Keep moving."),
        ["combat.reaction.kill_killer_cold"] = single("cd_rkkc", "Done. Keep up."),
        ["combat.reaction.kill_killer_practical"] = single("cd_rkkp", "Got it. Check the area."),
        ["combat.reaction.kill_killer_reserved"] = single("cd_rkkr", "Down."),
        ["combat.reaction.kill_killer_shaken"] = single("cd_rkks", "It's down... give me a second."),
        ["combat.reaction.kill_killer_supportive"] = single("cd_rkku", "Got it. Stay close."),
        ["combat.reaction.kill_witness_aggressive"] = single("cd_rkwa", "Nice. Hit the next one."),
        ["combat.reaction.kill_witness_brave"] = single("cd_rkwb", "Clean kill. Check the flanks."),
        ["combat.reaction.kill_witness_cold"] = single("cd_rkwc", "Don't expect applause."),
        ["combat.reaction.kill_witness_practical"] = single("cd_rkwp", "Good. Check the area."),
        ["combat.reaction.kill_witness_reserved"] = single("cd_rkwr", "One down."),
        ["combat.reaction.kill_witness_shaken"] = single("cd_rkws", "It's down... but there are more."),
        ["combat.reaction.kill_witness_supportive"] = single("cd_rkwu", "Good one. You okay?"),

        -- Post-combat final kill (actor-agnostic solo + group)
        ["semantic.combat.final_kill"] = {
            fk("fk_ss_w", "solo_straggler", WARM, { "Alright, one less to worry about." }),
            fk("fk_ss_g", "solo_straggler", GUARD, { "Down. Stay down." }),
            fk("fk_ss_d", "solo_straggler", nil, { "Just a straggler. Clear." }),
            fk("fk_sc_w", "solo_couple", WARM, { "Phew... couple of them, all down now." }),
            fk("fk_sc_g", "solo_couple", GUARD, { "Two, three, doesn't matter. All dead." }),
            fk("fk_sc_d", "solo_couple", nil, { "Last of 'em. Catching my breath." }),
            fk("fk_sh_w", "solo_horde", WARM, { "Whole pack almost had me. Still breathing." }),
            fk("fk_sh_g", "solo_horde", GUARD, { "Whole damn horde and I'm still standing." }),
            fk("fk_sh_d", "solo_horde", nil, { "That was a whole pack. Glad it's over." }),
            fk("fk_shm_w", "solo_hostile_human", WARM, { "Hate fighting the living. At least I'm still here." }),
            fk("fk_shm_g", "solo_hostile_human", GUARD, { "Picked the wrong fight." }),
            fk("fk_shm_d", "solo_hostile_human", nil, { "Living ones are always worse than the dead. Over now." }),
            fk("fk_sw_w", "solo_wounded_close_call", WARM, { "Too close - took a hit. Need to patch up." }),
            fk("fk_sw_g", "solo_wounded_close_call", GUARD, { "Got clipped. At least they're dead." }),
            fk("fk_sw_d", "solo_wounded_close_call", nil, { "Too close. Took a hit, last of them." }),
            fk("fk_sgw", "solo_guard_wounded", nil, { "Perimeter clear, took a hit. Need to dress this." }),
            fk("fk_sgh", "solo_guard_heavy", nil, { "Heavy contact neutralized. Area's clear." }),
            fk("fk_sg", "solo_guard", nil, { "Hostile down. Sector's clear." }),
            fk("fk_stw", "solo_trader_wounded", nil, { "Cost me some blood. Alive to trade another day." }),
            fk("fk_sth", "solo_trader_heavy", nil, { "Too much action for a merchant - stock's intact." }),
            fk("fk_st", "solo_trader", nil, { "Bad for business, but I handled it." }),
            fk("fk_shw", "solo_hostile_wounded", nil, { "Lucky shot drew blood. Didn't save 'em." }),
            fk("fk_shh", "solo_hostile_heavy", nil, { "Dropped the whole lot of 'em. Still standing!" }),
            fk("fk_sho", "solo_hostile", nil, { "Easy pickings. Who's next?" }),
            fk("fk_snw", "solo_neutral_wounded", nil, { "Bleeding... hands are shaking. At least it's over." }),
            fk("fk_snh", "solo_neutral_heavy", nil, { "How did I survive that... need a minute." }),
            fk("fk_sn", "solo_neutral", nil, { "Thought I was done for there." }),
            fk("fk_as_w", "ally_applaud_straggler", WARM, { "Clean work. All clear." }),
            fk("fk_as_g", "ally_applaud_straggler", GUARD, { "Good. One less problem." }),
            fk("fk_as_d", "ally_applaud_straggler", nil, { "Nice finish. We're clear." }),
            fk("fk_ac_w", "ally_applaud_couple", WARM, { "Nice work wrapping those up! Glad we've got you." }),
            fk("fk_ac_g", "ally_applaud_couple", GUARD, { "Solid finish." }),
            fk("fk_ac_d", "ally_applaud_couple", nil, { "Good job dropping the last one." }),
            fk("fk_ah_w", "ally_applaud_horde", WARM, { "What a pack - you really came through on that last one!" }),
            fk("fk_ah_g", "ally_applaud_horde", GUARD, { "Hell of a horde. Good finish." }),
            fk("fk_ah_d", "ally_applaud_horde", nil, { "Whole horde! Way to finish them off!" }),
            fk("fk_ahm_w", "ally_applaud_human", WARM, { "Thank god you dropped them - fighting people is awful." }),
            fk("fk_ahm_g", "ally_applaud_human", GUARD, { "Good riddance. Clean takedown." }),
            fk("fk_ahm_d", "ally_applaud_human", nil, { "Tense... nice work putting them down." }),
            { id = "fk_aw_n", when = { combatReactionRole = "ally_wounded_relief", requiresTokens = { "slot.injured.name" } }, lines = { "Too close! Check on {slot.injured.name}!" } },
            fk("fk_aw_d", "ally_wounded_relief", nil, { "Too close! Check everyone's wounds!" }),
            fk("fk_agw", "ally_guard_wounded", nil, { "Area clear. Someone get a bandage on the wounded!" }),
            fk("fk_agc", "ally_guard_clear", nil, { "Last hostile down. Perimeter's secure." }),
            fk("fk_atw", "ally_trader_wounded", nil, { "Too close! Let's tend the wounded." }),
            fk("fk_atr", "ally_trader_relief", nil, { "Earned your keep today. Glad the stock survived." }),
            fk("fk_ahb", "ally_hostile_bravado", nil, { "Hah! Dropped the last one!" }),
            fk("fk_anw", "ally_neutral_wounded", nil, { "Thanks for ending that - someone's hurt!" }),
            fk("fk_anr", "ally_neutral_relief", nil, { "Heart's pounding. Good thing you got the last one." }),
            fk("fk_srw", "slayer_reply_wounded", WARM, { "Just glad we all made it. Let's patch up." }),
            fk("fk_srw_d", "slayer_reply_wounded", nil, { "Too close. Let's tend those wounds." }),
            fk("fk_srh", "slayer_reply_heavy", WARM, { "Couldn't have done it without you watching my back." }),
            fk("fk_srh_d", "slayer_reply_heavy", nil, { "That took everything we had." }),
            fk("fk_srg", "slayer_reply_guard", nil, { "Just doing my job. Stay sharp." }),
            fk("fk_srho", "slayer_reply_hostile", nil, { "Damn right. Nobody messes with us." }),
            fk("fk_sr_w", "slayer_reply", WARM, { "Thanks. Glad everyone's alright." }),
            fk("fk_sr_g", "slayer_reply", GUARD, { "Yeah, yeah. Keep moving." }),
            fk("fk_sr_d", "slayer_reply", nil, { "Appreciate it. All clear now." }),
            fk("fk_cw", "ally_relief_wounded_chime", nil, { "Thought we were goners. Get everyone patched up." }),
            fk("fk_ch_w", "ally_relief_chime", WARM, { "Close one. Glad we've got each other." }),
            fk("fk_ch_d", "ally_relief_chime", nil, { "Too close. Catching my breath." }),
            { id = "fk_default", tier = "fallback", lines = { "Phew... looks like the last of them." } },
        },
    },
})
