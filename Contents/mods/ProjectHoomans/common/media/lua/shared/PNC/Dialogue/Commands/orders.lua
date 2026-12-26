-- Consolidated ProjectHoomans command acknowledgments, directives, redundant
-- command pushback, and order tool replies.
-- Replaces: command_acknowledgments, companion_directives, redundant_commands,
-- tool_orders (canonical semantic.* IDs plus non-mirror earlier command.* IDs).
-- Pure ASCII, diegetic order failures, socialStyle branching.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.command.ack"] = {
            -- Movement & watch
            { id = "co_ack_fol_kin", when = { combatReactionRole = "ack_follow", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Right beside you, {listener.vocative}. Lead the way.", "I've got your back - moving when you move." } },
            { id = "co_ack_fol_desp", when = { combatReactionRole = "ack_follow", relationQuadrant = "despise" }, lines = { "Fine. Keep walking and stop ordering me around." } },
            { id = "co_ack_fol_fear", when = { combatReactionRole = "ack_follow", relationQuadrant = "fear" }, lines = { "Okay, okay - right behind you." } },
            { id = "co_ack_fol_w", when = { combatReactionRole = "ack_follow", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Right behind you. Lead the way." } },
            { id = "co_ack_fol_g", when = { combatReactionRole = "ack_follow", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Fine. Just keep moving." } },
            { id = "co_ack_fol", when = { combatReactionRole = "ack_follow" }, lines = { "On your tail." } },

            { id = "co_ack_sty_kin", when = { combatReactionRole = "ack_stay", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Holding right here, {listener.vocative}. Don't wander too far." } },
            { id = "co_ack_sty_desp", when = { combatReactionRole = "ack_stay", relationQuadrant = "despise" }, lines = { "Gladly. Some peace and quiet." } },
            { id = "co_ack_sty_w", when = { combatReactionRole = "ack_stay", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Got it. I'll hold right here." } },
            { id = "co_ack_sty_g", when = { combatReactionRole = "ack_stay", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Alright. Staying put." } },
            { id = "co_ack_sty", when = { combatReactionRole = "ack_stay" }, lines = { "Understood. Holding position." } },

            { id = "co_ack_wat_w", when = { combatReactionRole = "ack_wait_at", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "slot.target" } }, lines = { "Heading over to {slot.target}. I'll wait for you there." } },
            { id = "co_ack_wat_g", when = { combatReactionRole = "ack_wait_at", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "slot.target" } }, lines = { "Fine, I'll wait by {slot.target}." } },
            { id = "co_ack_wat", when = { combatReactionRole = "ack_wait_at", requiresTokens = { "slot.target" } }, lines = { "Got it, waiting by {slot.target}." } },

            { id = "co_ack_grd_w", when = { combatReactionRole = "ack_guard", socialStyle = { "warm", "friendly", "protective" } }, lines = { "I've got watch. Nothing gets past me." } },
            { id = "co_ack_grd_g", when = { combatReactionRole = "ack_guard", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Eyes open. Leave the perimeter to me." } },
            { id = "co_ack_grd", when = { combatReactionRole = "ack_guard" }, lines = { "Copy that. Keeping watch." } },

            { id = "co_ack_hf_w", when = { combatReactionRole = "ack_hold_fire", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Easy - finger's off the trigger. Holding fire." } },
            { id = "co_ack_hf_g", when = { combatReactionRole = "ack_hold_fire", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Holding fire. Better be a good reason." } },
            { id = "co_ack_hf", when = { combatReactionRole = "ack_hold_fire" }, lines = { "Weapon down - holding fire." } },

            { id = "co_ack_sit_w", when = { combatReactionRole = "ack_sit", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Good call - taking a load off for a minute." } },
            { id = "co_ack_sit_g", when = { combatReactionRole = "ack_sit", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Alright, grabbing a quick breather." } },
            { id = "co_ack_sit", when = { combatReactionRole = "ack_sit" }, lines = { "Taking a seat for a minute." } },

            { id = "co_ack_std_w", when = { combatReactionRole = "ack_stand", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Up on my feet - ready to move." } },
            { id = "co_ack_std", when = { combatReactionRole = "ack_stand" }, lines = { "On my feet." } },

            { id = "co_ack_atk_w", when = { combatReactionRole = "ack_attack", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Moving in - watch my flank!" } },
            { id = "co_ack_atk_g", when = { combatReactionRole = "ack_attack", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "About time. Taking them down." } },
            { id = "co_ack_atk", when = { combatReactionRole = "ack_attack" }, lines = { "Engaging now!" } },

            { id = "co_ack_pat_w", when = { combatReactionRole = "ack_patrol", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Starting patrol rounds now." } },
            { id = "co_ack_pat", when = { combatReactionRole = "ack_patrol" }, lines = { "On patrol." } },

            { id = "co_ack_cmp_kin", when = { combatReactionRole = "ack_camp", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Heading back to camp - come home safe, {listener.vocative}." } },
            { id = "co_ack_cmp_w", when = { combatReactionRole = "ack_camp", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Heading back to camp. See you there." } },
            { id = "co_ack_cmp_g", when = { combatReactionRole = "ack_camp", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "About time. Heading back to base." } },
            { id = "co_ack_cmp", when = { combatReactionRole = "ack_camp" }, lines = { "Heading back to camp now." } },

            -- Colonist activities
            { id = "co_ack_eat_w", when = { combatReactionRole = "ack_eat", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Thanks. I'll grab something to eat." } },
            { id = "co_ack_eat_g", when = { combatReactionRole = "ack_eat", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Good. Needed food anyway." } },
            { id = "co_ack_eat", when = { combatReactionRole = "ack_eat" }, lines = { "Alright, grabbing a bite now." } },

            { id = "co_ack_drk_w", when = { combatReactionRole = "ack_drink", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Good call. Taking a drink now." } },
            { id = "co_ack_drk_g", when = { combatReactionRole = "ack_drink", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Sure, grabbing some water." } },
            { id = "co_ack_drk", when = { combatReactionRole = "ack_drink" }, lines = { "Getting a drink now." } },

            { id = "co_ack_ref", when = { combatReactionRole = "ack_refill_water" }, lines = { "Heading out to refill my water." } },
            { id = "co_ack_slp_w", when = { combatReactionRole = "ack_sleep", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Thanks. I'll go get some shut-eye." } },
            { id = "co_ack_slp_g", when = { combatReactionRole = "ack_sleep", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Finally. Wake me if trouble shows up." } },
            { id = "co_ack_slp", when = { combatReactionRole = "ack_sleep" }, lines = { "Alright, heading to get some sleep." } },

            { id = "co_ack_wak_w", when = { combatReactionRole = "ack_wake", socialStyle = { "warm", "friendly", "protective" } }, lines = { "I'm up. Ready when you are." } },
            { id = "co_ack_wak_g", when = { combatReactionRole = "ack_wake", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Yeah, yeah, I'm awake." } },
            { id = "co_ack_wak", when = { combatReactionRole = "ack_wake" }, lines = { "Up and ready." } },

            { id = "co_ack_prv", when = { combatReactionRole = "ack_provision" }, lines = { "Going to stock up on provisions." } },
            { id = "co_ack_crp_w", when = { combatReactionRole = "ack_corpse_haul", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Dirty job, but someone's got to do it. Clearing the bodies now." } },
            { id = "co_ack_crp_g", when = { combatReactionRole = "ack_corpse_haul", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Corpse duty again. Fine, I'll haul them." } },
            { id = "co_ack_crp", when = { combatReactionRole = "ack_corpse_haul" }, lines = { "Alright, I'll start clearing the corpses." } },

            { id = "co_ack_inv_kin", when = { combatReactionRole = "ack_inventory", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "What's mine is yours, {listener.vocative}. Take whatever you need." } },
            { id = "co_ack_inv_w", when = { combatReactionRole = "ack_inventory", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Sure thing, go ahead and check my pack." } },
            { id = "co_ack_inv_g", when = { combatReactionRole = "ack_inventory", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Make it quick. Don't mess up my gear." } },
            { id = "co_ack_inv", when = { combatReactionRole = "ack_inventory" }, lines = { "Here's what I'm carrying." } },

            -- Task orders
            { id = "co_ack_scav", when = { combatReactionRole = "ack_scavenge" }, lines = { "I'll keep my eyes peeled for supplies." } },
            { id = "co_ack_lumb", when = { combatReactionRole = "ack_lumber" }, lines = { "Got it. Heading out to cut timber." } },
            { id = "co_ack_fish", when = { combatReactionRole = "ack_fish" }, lines = { "Alright, I'll try to catch us some fish." } },
            { id = "co_ack_heal", when = { combatReactionRole = "ack_heal" }, lines = { "On it. Tending to the wounds now." } },
            { id = "co_ack_task", when = { combatReactionRole = "ack_task" }, lines = { "Understood. Getting on it now." } },

            -- Script plan lifecycle
            { id = "co_ack_sp_w", when = { combatReactionRole = "ack_script_plan", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "slot.plan.summary" } }, lines = { "Got it - I'll {slot.plan.summary}." } },
            { id = "co_ack_sp", when = { combatReactionRole = "ack_script_plan", requiresTokens = { "slot.plan.summary" } }, lines = { "Copy that. I'll {slot.plan.summary}." } },
            { id = "co_ack_sc_g", when = { combatReactionRole = "ack_script_cancelled", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Fine, dropping it." } },
            { id = "co_ack_sc", when = { combatReactionRole = "ack_script_cancelled" }, lines = { "Got it. Stopping what I was doing." } },
            { id = "co_ack_sd", when = { combatReactionRole = "ack_script_done" }, lines = { "Finished up.", "All done!" } },
            { id = "co_ack_sdl_g", when = { combatReactionRole = "ack_script_done_loot", socialStyle = { "hostile", "guarded", "withdrawn" }, requiresTokens = { "slot.loot.summary" } }, lines = { "Done. Grabbed {slot.loot.summary}." } },
            { id = "co_ack_sdl", when = { combatReactionRole = "ack_script_done_loot", requiresTokens = { "slot.loot.summary" } }, lines = { "Finished up - found {slot.loot.summary}." } },
            { id = "co_ack_sde", when = { combatReactionRole = "ack_script_done_empty" }, lines = { "Checked around - nothing worth taking." } },

            -- Loot grab
            { id = "co_ack_lg_w", when = { combatReactionRole = "loot_grab_item", socialStyle = { "warm", "friendly", "protective" }, requiresTokens = { "slot.item" } }, lines = { "Found {slot.item} - grabbing it!" } },
            { id = "co_ack_lg", when = { combatReactionRole = "loot_grab_item", requiresTokens = { "slot.item" } }, lines = { "Grabbing {slot.item}." } },

            -- Emotes
            { id = "co_ack_whi_w", when = { combatReactionRole = "emote_wavehi", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Hey there! Good to see you." } },
            { id = "co_ack_whi_g", when = { combatReactionRole = "emote_wavehi", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Yeah, hey." } },
            { id = "co_ack_whi", when = { combatReactionRole = "emote_wavehi" }, lines = { "Hey." } },
            { id = "co_ack_wby", when = { combatReactionRole = "emote_wavebye" }, lines = { "Stay safe out there!", "See you around." } },
            { id = "co_ack_shh", when = { combatReactionRole = "emote_shhh" }, lines = { "Got it, keeping it quiet." } },
            { id = "co_ack_thx", when = { combatReactionRole = "emote_thankyou" }, lines = { "Anytime. Glad to help.", "No problem." } },
            { id = "co_ack_tup", when = { combatReactionRole = "emote_thumbsup" }, lines = { "Right back at you!", "Glad we're on the same page." } },
            { id = "co_ack_tdn_g", when = { combatReactionRole = "emote_thumbsdown", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Yeah? Well, I'm not thrilled either." } },
            { id = "co_ack_tdn", when = { combatReactionRole = "emote_thumbsdown" }, lines = { "Alright, point taken." } },
            { id = "co_ack_sal", when = { combatReactionRole = "emote_salute" }, lines = { "Ready for orders." } },
            { id = "co_ack_ins_g", when = { combatReactionRole = "emote_insult", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Watch your mouth." } },
            { id = "co_ack_ins", when = { combatReactionRole = "emote_insult" }, lines = { "Hey, no need for that." } },

            -- Diegetic rejection & fallback
            { id = "co_ack_rej_w", when = { combatReactionRole = "reject_generic", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Sorry, can't pull that off right now." } },
            { id = "co_ack_rej_g", when = { combatReactionRole = "reject_generic", socialStyle = { "hostile", "guarded", "withdrawn" } }, lines = { "Not happening from here." } },
            { id = "co_ack_rej", when = { combatReactionRole = "reject_generic" }, lines = { "Can't do that right now." } },
            { id = "co_ack_def", tier = "fallback", lines = { "Copy that." } },
        },

        ["semantic.command.player"] = {
            { id = "co_pl_fol_n", when = { commandID = "follow", requiresTokens = { "listener.name" } }, lines = { "{listener.name}, on me.", "Stay with me, {listener.name}.", "Follow my lead, {listener.name}." } },
            { id = "co_pl_fol", when = { commandID = "follow" }, lines = { "On me.", "Stay with me." } },
            { id = "co_pl_sty_n", when = { commandID = "stay", requiresTokens = { "listener.name" } }, lines = { "{listener.name}, wait here." } },
            { id = "co_pl_sty", when = { commandID = "stay" }, lines = { "Wait here." } },
            { id = "co_pl_cmp_none", when = { commandID = "camp", commandOutcome = "none" }, lines = { "..." } },
            { id = "co_pl_cmp_inv", when = { commandID = "camp", commandOutcome = "invalid" }, lines = { "Can't find a safe room or campfire nearby." } },
            { id = "co_pl_cmp", when = { commandID = "camp" }, lines = { "Make camp here." } },
            { id = "co_pl_hom", when = { commandID = "return_home" }, lines = { "Head home." } },
            { id = "co_pl_aa", when = { commandID = "attack_auto" }, lines = { "Use your best judgment." } },
            { id = "co_pl_am", when = { commandID = "attack_melee" }, lines = { "Keep it close." } },
            { id = "co_pl_ar", when = { commandID = "attack_ranged" }, lines = { "Keep your distance." } },
            { id = "co_pl_an", when = { commandID = "attack_none" }, lines = { "Stay out of the fight." } },
            { id = "co_pl_def", tier = "fallback", lines = { "Understood." } },
        },

        ["semantic.command.reply"] = {
            { id = "co_rp_cmp_inv", tier = "override", when = { commandID = "camp", commandOutcome = "invalid" }, lines = { "Can't find a safe room or campfire nearby." } },
            { id = "co_rp_inv", tier = "override", when = { commandOutcome = "invalid" }, lines = { "Can't pull that off from here." } },
            { id = "co_rp_fol", when = { commandID = "follow" }, lines = { "Right behind you." } },
            { id = "co_rp_sty", when = { commandID = "stay" }, lines = { "I'll stay here." } },
            { id = "co_rp_cmp", when = { commandID = "camp" }, lines = { "We'll make camp here." } },
            { id = "co_rp_hom", when = { commandID = "return_home" }, lines = { "Heading home." } },
            { id = "co_rp_aa", when = { commandID = "attack_auto" }, lines = { "I'll handle it." } },
            { id = "co_rp_am", when = { commandID = "attack_melee" }, lines = { "Going in close." } },
            { id = "co_rp_ar", when = { commandID = "attack_ranged" }, lines = { "I'll cover you." } },
            { id = "co_rp_an", when = { commandID = "attack_none" }, lines = { "I'll avoid trouble." } },
            { id = "co_rp_def", tier = "fallback", lines = { "Stay sharp." } },
        },

        ["semantic.combat.horde.ack"] = {
            { id = "co_hrd_en_e", when = { combatStyle = { "aggressive", "brave" }, commandID = "combat_engage" }, lines = { "Ready to strike! Let's take them down." } },
            { id = "co_hrd_en_h", when = { combatStyle = "shaken", commandID = "combat_engage" }, lines = { "If you say so... alright. I'm with you." } },
            { id = "co_hrd_en_r", when = { combatStyle = { "reserved", "cold" }, commandID = "combat_engage" }, lines = { "Alright. Moving." } },
            { id = "co_hrd_en", when = { commandID = "combat_engage" }, lines = { "I'm with you. Let's go." } },
            { id = "co_hrd_av_r", when = { combatStyle = { "shaken", "supportive" }, commandID = "combat_avoid" }, lines = { "Good. Let's go around." } },
            { id = "co_hrd_av", when = { commandID = "combat_avoid" }, lines = { "Copy. We go around." } },
            { id = "co_hrd_hl_e", when = { combatStyle = { "aggressive", "brave" }, commandID = "combat_hold" }, lines = { "Holding. Say when." } },
            { id = "co_hrd_hl_h", when = { combatStyle = "shaken", commandID = "combat_hold" }, lines = { "Okay. Holding here." } },
            { id = "co_hrd_hl", when = { commandID = "combat_hold" }, lines = { "Holding for now." } },
        },

        ["command.follow.redundant"] = {
            { id = "co_red_f_fed", tier = "override", when = { fed_up = true }, lines = { "I heard you the first three times! Look behind you, I'm right here!" } },
            { id = "co_red_f_pan", tier = "override", when = { mood = "panicked" }, lines = { "Already right behind you - just keep moving!" } },
            { id = "co_red_f_pain", tier = "override", when = { mood = "in_pain" }, lines = { "Following as fast as I can... give me a second, I'm hurting." } },
            { id = "co_red_f_ann_t", when = { annoyed = true, mood = "tired" }, lines = { "Already dragging myself behind you. Give me a break, I'm beat." } },
            { id = "co_red_f_ann", when = { annoyed = true }, lines = { "Still following you. You don't need to keep repeating it." } },
            { id = "co_red_f_str", when = { mood = "stressed" }, lines = { "Already with you, alright? Let's just get somewhere safe." } },
            { id = "co_red_f_tir", when = { mood = "tired" }, lines = { "Still right behind you - just don't sprint, I'm exhausted." } },
            { id = "co_red_f_ch", when = { mood = "cheerful" }, lines = { "Haha, still right behind you! Didn't lose me yet." } },
            { id = "co_red_f_def", tier = "fallback", lines = { "I'm already right behind you." } },
        },
        ["command.stay.redundant"] = {
            { id = "co_red_s_fed", tier = "override", when = { fed_up = true }, lines = { "I'm not going anywhere! You already told me to stay!" } },
            { id = "co_red_s_ann", when = { annoyed = true }, lines = { "Still holding position. I heard you the first time." } },
            { id = "co_red_s_tir", when = { mood = "tired" }, lines = { "Trust me, I wasn't planning on moving anyway." } },
            { id = "co_red_s_ch", when = { mood = "cheerful" }, lines = { "Already planted right here! Take your time." } },
            { id = "co_red_s_def", tier = "fallback", lines = { "Already holding position right here." } },
        },

        ["semantic.tool_reply.order.accepted.generic"] = { { id = "co_to_acc", tier = "fallback", lines = { "Got it, on it now.", "Copy that - I'll handle it.", "Right away." } } },
        ["semantic.tool_reply.order.camp"] = { { id = "co_to_cmp", tier = "fallback", lines = { "Heading back to camp now.", "Got it - making my way back to camp.", "Understood, returning to camp." } } },
        ["semantic.tool_reply.order.follow"] = { { id = "co_to_fol", tier = "fallback", lines = { "Right behind you.", "Lead the way, I'm following.", "On your six." } } },
        ["semantic.tool_reply.order.rejected"] = { { id = "co_to_rej", tier = "fallback", lines = { "Can't pull that off right now.", "No can do - not possible from here." } } },
        ["semantic.tool_reply.order.stay"] = { { id = "co_to_sty", tier = "fallback", lines = { "Holding right here.", "I'll stay put until you call.", "Staying here - keep an eye out." } } },

        -- Legacy command/reply pool IDs (non-mirror)
        ["command.companion.follow"] = { { id = "co_leg_ccf", tier = "fallback", lines = { "Follow me." } } },
        ["command.companion.return_home"] = { { id = "co_leg_ccr", tier = "fallback", lines = { "Go home." } } },
        ["command.companion.stay"] = { { id = "co_leg_ccs", tier = "fallback", lines = { "Stay here." } } },
        ["command.player.attack_auto"] = { { id = "co_leg_cpaa", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, use your best judgment." } } },
        ["command.player.attack_melee"] = { { id = "co_leg_cpam", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, keep it close." } } },
        ["command.player.attack_none"] = { { id = "co_leg_cpan", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, stay out of the fight." } } },
        ["command.player.attack_ranged"] = { { id = "co_leg_cpar", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, keep your distance." } } },
        ["command.player.camp"] = { { id = "co_leg_cpc", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "Make camp here, {listener.name}." } } },
        ["command.player.camp_none"] = { { id = "co_leg_cpcn", tier = "fallback", lines = { "..." } } },
        ["command.player.camp_rejected"] = { { id = "co_leg_cpcr", tier = "fallback", lines = { "Can't find a safe room or campfire nearby." } } },
        ["command.player.follow"] = { { id = "co_leg_cpf", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, on me." } } },
        ["command.player.generic"] = { { id = "co_leg_cpg", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "Understood, {listener.name}." } } },
        ["command.player.return_home"] = { { id = "co_leg_cprh", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, head home." } } },
        ["command.player.stay"] = { { id = "co_leg_cps", tier = "fallback", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, wait here." } } },
        ["command.reply.attack_auto"] = { { id = "co_leg_craa", tier = "fallback", lines = { "I'll handle it." } } },
        ["command.reply.attack_melee"] = { { id = "co_leg_cram", tier = "fallback", lines = { "Going in close." } } },
        ["command.reply.attack_none"] = { { id = "co_leg_cran", tier = "fallback", lines = { "I'll avoid trouble." } } },
        ["command.reply.attack_ranged"] = { { id = "co_leg_crar", tier = "fallback", lines = { "I'll cover you." } } },
        ["command.reply.camp"] = { { id = "co_leg_crc", tier = "fallback", lines = { "We'll make camp here." } } },
        ["command.reply.camp_rejected"] = { { id = "co_leg_crcr", tier = "fallback", lines = { "Can't find a safe room or campfire nearby." } } },
        ["command.reply.follow"] = { { id = "co_leg_crf", tier = "fallback", lines = { "Right behind you." } } },
        ["command.reply.generic_rejected"] = { { id = "co_leg_crgr", tier = "fallback", lines = { "Can't do that right now." } } },
        ["command.reply.return_home"] = { { id = "co_leg_crrh", tier = "fallback", lines = { "Heading home." } } },
        ["command.reply.stay"] = { { id = "co_leg_crs", tier = "fallback", lines = { "I'll stay here." } } },
        ["companion.action.responses"] = { { id = "co_leg_car", tier = "fallback", lines = { "I can't follow you right now." } } },
        ["tool_reply.order_camp"] = { { id = "co_leg_tr_cmp", tier = "fallback", lines = { "Alright. We'll make camp here." } } },
        ["tool_reply.order_follow"] = { { id = "co_leg_tr_fol", tier = "fallback", lines = { "Alright. I'm with you." } } },
        ["tool_reply.order_generic"] = { { id = "co_leg_tr_gen", tier = "fallback", lines = { "Alright." } } },
        ["tool_reply.order_rejected"] = { { id = "co_leg_tr_rej", tier = "fallback", lines = { "Can't do that right now." } } },
        ["tool_reply.order_stay"] = { { id = "co_leg_tr_sty", tier = "fallback", lines = { "Alright. I'll hold here." } } },
    },
})
