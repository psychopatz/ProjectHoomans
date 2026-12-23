-- Consolidated ProjectHoomans conflict, crisis/leader-loss, corpse/safety
-- reactions, annoyance nags, player emotes, and stance-exchange pools.
-- Replaces: social_conflict, annoyance_nag, leader_loss,
-- social_generic_reactions, player_emotes, stance_exchange.
-- Crisis reactions stay short, raw, and unchained (pure ASCII).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.hostile_remark"] = {
            { id = "ph_hr_fed", tier = "override", when = { fed_up = true }, lines = { "That's it. I'm done with you." } },
            { id = "ph_hr_guard", when = { role = "guard" }, lines = { "Back off while you still can." } },
            { id = "ph_hr_default", tier = "fallback", lines = { "Easy. Watch the attitude.", "Back off." } },
        },
        ["semantic.combat.assault.react"] = {
            { id = "ph_ca_default", tier = "override", lines = { "Watch it! Stop swinging!", "Hey! Back off before someone drops!" } },
        },
        ["semantic.threat"] = {
            { id = "ph_th_fed", tier = "override", when = { fed_up = true }, lines = { "Try it. Done warning you." } },
            { id = "ph_th_default", tier = "fallback", lines = { "Careful what you say next.", "Don't push me." } },
        },
        ["semantic.combat.assault.friendly_fire"] = {
            { id = "ph_ff_default", tier = "override", lines = { "Whoa - watch your aim! I'm on your side!", "Friendly! Hold your fire!" } },
        },
        ["semantic.combat.assault.hostile_taunt"] = {
            { id = "ph_ht_default", tier = "override", lines = { "Come on then!", "You picked the wrong fight!" } },
        },

        ["social.annoyance.nag"] = {
            { id = "ph_nag_fed", tier = "override", when = { fed_up = true }, lines = { "Enough already! Give me some space." } },
            { id = "ph_nag_annoyed", when = { annoyed = true }, lines = { "You keep repeating yourself. Ease up." } },
            { id = "ph_nag_default", tier = "fallback", lines = { "Yeah, I heard you the first time." } },
        },

        ["semantic.leader_loss.reaction"] = {
            { id = "ph_ll_close", when = { relBond = { "friend", "lover", "spouse", "family" } }, lines = { "No... not them. Who's going to hold us together now?" } },
            { id = "ph_ll_dissent", when = { stance = "negative" }, lines = { "Tough break. Still, we keep moving or we drop next." } },
            { id = "ph_ll_default", tier = "fallback", lines = { "Damn it - we lost our leader. Stay tight and figure out the next move." } },
        },

        ["semantic.companion.reaction"] = {
            { id = "ph_cr_warm", when = { stance = "positive" }, lines = { "Right behind you.", "Count on me." } },
            { id = "ph_cr_neg", when = { stance = "negative" }, lines = { "Fine. Whatever gets this done." } },
            { id = "ph_cr_default", tier = "fallback", lines = { "Got it.", "Staying sharp." } },
        },
        ["semantic.social.reaction"] = {
            { id = "ph_sr_warm", when = { stance = "positive" }, lines = { "Glad we're seeing eye to eye." } },
            { id = "ph_sr_neg", when = { stance = "negative" }, lines = { "Not buying it." } },
            { id = "ph_sr_default", tier = "fallback", lines = { "Fair enough." } },
        },
        ["semantic.conversation.safety"] = {
            { id = "ph_cs_danger", tier = "override", when = { mood = "panicked" }, lines = { "Not safe here - keep moving!" } },
            { id = "ph_cs_default", tier = "fallback", lines = { "Looks steady enough for a quick word." } },
        },
        ["semantic.corpse.reaction"] = {
            { id = "ph_corpse_named", when = { requiresTokens = { "target.name" } }, lines = { "Damn... {target.name} didn't make it." } },
            { id = "ph_corpse_default", tier = "fallback", lines = { "Rough way to go. Keep moving." } },
        },
        ["semantic.corpse.reanimated"] = {
            { id = "ph_reanim_reply_bond", when = { combatReactionRole = "reply", topic = { "family", "lover", "friend" }, requiresTokens = { "target.name" } }, lines = { "Stay back! Don't let {target.name} grab you!", "Keep your distance - that's not {target.name} anymore!" } },
            { id = "ph_reanim_reply_named", when = { combatReactionRole = "reply", requiresTokens = { "target.name" } }, lines = { "Watch out - {target.name}'s coming right at us!", "Don't freeze up! Push 'em back!" } },
            { id = "ph_reanim_reply_default", when = { combatReactionRole = "reply" }, lines = { "I see 'em - backing up!", "Stay clear! Put it down!" } },
            { id = "ph_reanim_family", when = { topic = "family", requiresTokens = { "slot.bond.vocative", "slot.bond.noun" } }, lines = { "No, no, no - {slot.bond.vocative}! It's {slot.bond.noun}... don't make me do this!", "God, no... {slot.bond.vocative}! Somebody help, that's {slot.bond.noun}!" } },
            { id = "ph_reanim_lover", when = { topic = "lover", requiresTokens = { "target.name", "slot.bond.noun" } }, lines = { "No! {target.name}, please - stop! That's {slot.bond.noun}!", "God no, not {target.name}! Back off, don't make me put you down!" } },
            { id = "ph_reanim_friend", when = { topic = "friend", requiresTokens = { "target.name", "slot.bond.noun" } }, lines = { "Damn it, {target.name} just got back up! Put {slot.bond.noun} down fast!", "No! Not {target.name}! Eyes up - they turned!" } },
            { id = "ph_reanim_squad", when = { topic = "squad", requiresTokens = { "target.name" } }, lines = { "{target.name} turned! Back up, drop 'em before they grab somebody!", "Heads up - {target.name} is back up and moving!" } },
            { id = "ph_reanim_default", tier = "fallback", lines = { "Back up - that one's moving again!", "Damn it, put it back down!" } },
        },
        ["semantic.corpse.turned_hesitation"] = {
            { id = "ph_hesit_family", when = { topic = "family", requiresTokens = { "target.name" } }, lines = { "{target.name}, stop - it's me! Stay back, please!", "No, {target.name}, don't make me hurt you - back off!" } },
            { id = "ph_hesit_lover", when = { topic = "lover", requiresTokens = { "target.name" } }, lines = { "{target.name}, please - it's me! Back up, I can't do this!", "Stop, {target.name}! Stay back - don't make me swing!" } },
            { id = "ph_hesit_friend", when = { topic = "friend", requiresTokens = { "target.name" } }, lines = { "Damn it, {target.name}, stay back! I can't - get back!", "{target.name}, stop! Hold 'em off - I can't hit 'em yet!" } },
            { id = "ph_hesit_squad", when = { requiresTokens = { "target.name" } }, lines = { "Easy - stay back, {target.name}! Keep 'em off me!", "Back off, {target.name}! Damn it, I know you!" } },
            { id = "ph_hesit_default", tier = "fallback", lines = { "Stay back! Don't make me do this!", "Get back - I can't swing yet!" } },
        },
        ["semantic.corpse.mercy_kill"] = {
            { id = "ph_mk_reply_named", when = { combatReactionRole = "reply", requiresTokens = { "target.name" } }, lines = { "You did the right thing - that wasn't {target.name} anymore.", "Had to be done. Let's keep moving." } },
            { id = "ph_mk_reply_default", when = { combatReactionRole = "reply" }, lines = { "Nothing else we could do. Stay sharp.", "It's over. Keep your head up." } },
            { id = "ph_mk_bond", when = { topic = { "family", "lover", "friend" }, requiresTokens = { "target.name" } }, lines = { "I'm sorry, {target.name}... rest easy now.", "God forgive me... sleep easy, {target.name}." } },
            { id = "ph_mk_named", when = { requiresTokens = { "target.name" } }, lines = { "Rest easy, {target.name}. Had to be done.", "Damn it... sorry, {target.name}." } },
            { id = "ph_mk_default", tier = "fallback", lines = { "It's done. Rest easy.", "Had to put 'em down." } },
        },
        ["semantic.corpse.death_witness"] = {
            { id = "ph_dw_reply_bond", when = { combatReactionRole = "reply", topic = { "family", "lover", "friend" }, requiresTokens = { "target.name" } }, lines = { "Stay with me - we can't save {target.name} now, keep moving!", "Don't freeze up! We have to get out of here!" } },
            { id = "ph_dw_reply_named", when = { combatReactionRole = "reply", requiresTokens = { "target.name" } }, lines = { "Damn it... stay tight, don't let 'em take another one!", "We can't stop for {target.name} right now - cover the flank!" } },
            { id = "ph_dw_reply_default", when = { combatReactionRole = "reply" }, lines = { "Keep moving! Stay together!", "Hold the line - don't break!" } },
            { id = "ph_dw_family", when = { topic = "family", requiresTokens = { "slot.bond.vocative", "slot.bond.noun" } }, lines = { "No! {slot.bond.vocative}! No, no, no - {slot.bond.noun} is gone!", "Get off {slot.bond.noun}! {slot.bond.vocative}, stay with me!" } },
            { id = "ph_dw_lover", when = { topic = "lover", requiresTokens = { "target.name" } }, lines = { "No! {target.name}! Stay with me, damn it - no!", "God, no... {target.name}'s gone!" } },
            { id = "ph_dw_friend", when = { topic = "friend", requiresTokens = { "target.name", "slot.bond.noun" } }, lines = { "{target.name}! Damn it, I just lost {slot.bond.noun}!", "No - {target.name} is down! Watch your backs!" } },
            { id = "ph_dw_rough", when = { voiceRegister = "rough", requiresTokens = { "target.name" } }, lines = { "{target.name}'s done. Keep moving!" } },
            { id = "ph_dw_merc", when = { voiceRegister = "mercantile", requiresTokens = { "target.name" } }, lines = { "Damn shame... {target.name} didn't make it. Too dangerous to linger." } },
            { id = "ph_dw_named", when = { requiresTokens = { "target.name" } }, lines = { "{target.name} is down! Watch your flanks!" } },
            { id = "ph_dw_default", tier = "fallback", lines = { "We lost one - tighten up!" } },
        },

        ["semantic.emote.player"] = {
            { id = "ph_em_insult", when = { action = "insult", requiresTokens = { "listener.name" } }, lines = { "Back off, {listener.name}!" } },
            { id = "ph_em_down", when = { action = "thumbsdown", requiresTokens = { "listener.name" } }, lines = { "No. That's not good enough, {listener.name}." } },
            { id = "ph_em_hi", when = { action = "wavehi", requiresTokens = { "listener.name" } }, lines = { "Hey, {listener.name}!" } },
            { id = "ph_em_bye", when = { action = "wavebye", requiresTokens = { "listener.name" } }, lines = { "Take care, {listener.name}." } },
            { id = "ph_em_thx", when = { action = "thankyou", requiresTokens = { "listener.name" } }, lines = { "Thanks, {listener.name}." } },
            { id = "ph_em_up", when = { action = "thumbsup", requiresTokens = { "listener.name" } }, lines = { "Good work, {listener.name}." } },
            { id = "ph_em_clap", when = { action = "clap", requiresTokens = { "listener.name" } }, lines = { "Well done, {listener.name}!" } },
            { id = "ph_em_salute", when = { action = "salute", requiresTokens = { "listener.name" } }, lines = { "Respect, {listener.name}." } },
            { id = "ph_em_surr", when = { action = "surrender", requiresTokens = { "listener.name" } }, lines = { "Hands up, {listener.name}! Don't shoot!" } },
        },

        ["semantic.stance.exchange"] = {
            { id = "ph_st_al_comp_w", when = { action = "aligned_compassion", stance = "positive", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Glad you feel the same about {slot.broadcast.topic}, {listener.name}. Keeps us human." } },
            { id = "ph_st_al_comp_c", when = { action = "aligned_compassion", stance = "negative", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Finally someone talking sense about {slot.broadcast.topic}, {listener.name}. Soft hearts get people killed." } },
            { id = "ph_st_al_comp", when = { action = "aligned_compassion", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Good to know we see {slot.broadcast.topic} the same way, {listener.name}." } },
            { id = "ph_st_cl_comp", when = { action = "clashed_compassion", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "We don't see eye to eye on {slot.broadcast.topic}, {listener.name}." } },
            { id = "ph_st_al_caut", when = { action = "aligned_caution", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Smart call on {slot.broadcast.topic}, {listener.name}. Good to be on the same page." } },
            { id = "ph_st_cl_caut", when = { action = "clashed_caution", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Think you're reading {slot.broadcast.topic} wrong, {listener.name}." } },
            { id = "ph_st_al_prag", when = { action = "aligned_pragmatism", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Practical thinking on {slot.broadcast.topic}, {listener.name}. That's how we stay ahead." } },
            { id = "ph_st_cl_prag", when = { action = "clashed_pragmatism", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "That's not realistic about {slot.broadcast.topic}, {listener.name}." } },
            { id = "ph_st_respect", when = { action = "respected_clash", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "I disagree on {slot.broadcast.topic}, {listener.name}, but I respect you standing your ground." } },
            { id = "ph_st_diplo", when = { action = "diplomatic", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Fair enough, {listener.name}. We'll see how {slot.broadcast.topic} plays out." } },
            { id = "ph_st_default", tier = "fallback", lines = { "Noted. Let's keep moving." } },
        },
    },
})
