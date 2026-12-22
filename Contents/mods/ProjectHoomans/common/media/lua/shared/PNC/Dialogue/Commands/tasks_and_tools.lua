-- Consolidated ProjectHoomans task lifecycles, gifts, clinic quest, relationship
-- proposals, ask-name replies, and social tool responses.
-- Replaces: tool_ask_name, tool_social_accepted, tool_social_queued,
-- tool_social_rejected (plus task/gift/quest/proposal/tool_reply pools from companion_commands).
-- Pure ASCII, 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.tool_reply.ask_name.named"] = {
            { id = "tt_an_named", tier = "fallback", lines = { "I'm %1.", "The name's %1.", "You can call me %1." } },
        },
        ["semantic.tool_reply.ask_name.prompt"] = {
            { id = "tt_an_prompt_forth", when = { traits = { "Forthcoming" } }, lines = { "Fair question - tell me your name and I'll give you mine." } },
            { id = "tt_an_prompt_def", tier = "fallback", lines = { "I'll tell you my name once we've got some trust. What's yours?" } },
        },
        ["semantic.tool_reply.ask_name.rejected"] = {
            { id = "tt_an_rej_with", when = { traits = { "Withdrawn" } }, lines = { "Don't ask my name. Not happening." } },
            { id = "tt_an_rej_def", tier = "fallback", lines = { "I'm not giving you my name right now.", "Let's keep names out of this for now." } },
        },
        ["semantic.tool_reply.ask_name.unnamed"] = {
            { id = "tt_an_un_def", tier = "fallback", lines = { "I'd rather not say my name right now.", "Just call me whatever works." } },
        },

        ["quest.clinic_supplies.accept.failed"] = { { id = "tt_qc_af", tier = "fallback", lines = { "Couldn't accept that request." } } },
        ["quest.clinic_supplies.accept.queued"] = { { id = "tt_qc_aq", tier = "fallback", lines = { "I'll bring the clinic supplies." } } },
        ["quest.clinic_supplies.accept.rejected"] = { { id = "tt_qc_ar", tier = "fallback", lines = { "Can't accept that request right now." } } },
        ["quest.clinic_supplies.offer.failed"] = { { id = "tt_qc_of", tier = "fallback", lines = { "Couldn't check that clinic-supplies request." } } },
        ["quest.clinic_supplies.offer.queued"] = { { id = "tt_qc_oq", tier = "fallback", lines = { "I can help with the clinic supplies." } } },
        ["quest.clinic_supplies.offer.rejected"] = { { id = "tt_qc_or", tier = "fallback", lines = { "Can't take that clinic-supplies request right now." } } },
        ["quest.clinic_supplies.status.failed"] = { { id = "tt_qc_sf", tier = "fallback", lines = { "Couldn't check that request." } } },
        ["quest.clinic_supplies.status.queued"] = { { id = "tt_qc_sq", tier = "fallback", lines = { "I'll check the clinic-supplies request." } } },
        ["quest.clinic_supplies.status.rejected"] = { { id = "tt_qc_sr", tier = "fallback", lines = { "Can't check that request right now." } } },
        ["quest.clinic_supplies.turn_in.failed"] = { { id = "tt_qc_tf", tier = "fallback", lines = { "Couldn't turn in the clinic supplies." } } },
        ["quest.clinic_supplies.turn_in.queued"] = { { id = "tt_qc_tq", tier = "fallback", lines = { "I'll turn in the clinic supplies." } } },
        ["quest.clinic_supplies.turn_in.rejected"] = { { id = "tt_qc_tr", tier = "fallback", lines = { "Can't turn that in yet." } } },

        ["social.relationship.proposal"] = { { id = "tt_prp_def", tier = "fallback", lines = { "Be my partner." } } },
        ["social.relationship.proposal.accepted"] = { { id = "tt_prp_acc", tier = "fallback", lines = { "Yes, I want that too." } } },
        ["social.relationship.proposal.already_partner"] = { { id = "tt_prp_alr", tier = "fallback", lines = { "We're already together." } } },
        ["social.relationship.proposal.rejected"] = {
            { id = "tt_prp_rej_w", when = { traits = { "Withdrawn" } }, lines = { "No. I'm not letting anyone in like that." } },
            { id = "tt_prp_rej", tier = "fallback", lines = { "I'm not ready for that." } },
        },

        ["gift.completed"] = { { id = "tt_gf_c", tier = "fallback", lines = { "Thank you for the gift." } } },
        ["gift.failed"] = { { id = "tt_gf_f", tier = "fallback", lines = { "Couldn't accept that gift." } } },
        ["gift.pending"] = { { id = "tt_gf_p", tier = "fallback", lines = { "I'll take a look at that gift." } } },
        ["gift.rejected"] = { { id = "tt_gf_r", tier = "fallback", lines = { "Can't accept that gift right now." } } },
        ["gift.selection_required"] = { { id = "tt_gf_s", tier = "fallback", lines = { "I need to see what you brought me first." } } },

        ["task.consume.active"] = { { id = "tt_tc_a", tier = "fallback", lines = { "Using that now." } } },
        ["task.consume.admitted"] = { { id = "tt_tc_ad", tier = "fallback", lines = { "I'll use that." } } },
        ["task.consume.completed"] = { { id = "tt_tc_c", tier = "fallback", lines = { "That's done." } } },
        ["task.consume.failed"] = { { id = "tt_tc_f", tier = "fallback", lines = { "Couldn't use that." } } },
        ["task.consume.rejected"] = { { id = "tt_tc_r", tier = "fallback", lines = { "Can't use that right now." } } },

        ["task.drink.active"] = { { id = "tt_td_a", tier = "fallback", lines = { "Taking a drink now." } } },
        ["task.drink.admitted"] = { { id = "tt_td_ad", tier = "fallback", lines = { "I'll have a drink." } } },
        ["task.drink.completed"] = { { id = "tt_td_c", tier = "fallback", lines = { "Much better. Thirst is gone." } } },
        ["task.drink.failed"] = { { id = "tt_td_f", tier = "fallback", lines = { "Couldn't get a drink." } } },
        ["task.drink.rejected"] = { { id = "tt_td_r", tier = "fallback", lines = { "I'm not thirsty right now." } } },

        ["task.eat.active"] = { { id = "tt_te_a", tier = "fallback", lines = { "Eating now." } } },
        ["task.eat.admitted"] = { { id = "tt_te_ad", tier = "fallback", lines = { "I'll eat that." } } },
        ["task.eat.completed"] = { { id = "tt_te_c", tier = "fallback", lines = { "Finished eating. Feeling much better." } } },
        ["task.eat.failed"] = { { id = "tt_te_f", tier = "fallback", lines = { "Couldn't eat that." } } },
        ["task.eat.rejected"] = { { id = "tt_te_r", tier = "fallback", lines = { "I'm not hungry right now." } } },

        ["task.fetch.active"] = { { id = "tt_tf_a", tier = "fallback", lines = { "Working on that now." } } },
        ["task.fetch.admitted"] = { { id = "tt_tf_ad", tier = "fallback", lines = { "I'll fetch that." } } },
        ["task.fetch.completed"] = { { id = "tt_tf_c", tier = "fallback", lines = { "Here you go." } } },
        ["task.fetch.failed"] = { { id = "tt_tf_f", tier = "fallback", lines = { "Couldn't fetch that." } } },
        ["task.fetch.rejected"] = { { id = "tt_tf_r", tier = "fallback", lines = { "Can't fetch that right now." } } },

        ["task.give.active"] = { { id = "tt_tg_a", tier = "fallback", lines = { "Handing that over now." } } },
        ["task.give.admitted"] = { { id = "tt_tg_ad", tier = "fallback", lines = { "I'll give that to you." } } },
        ["task.give.completed"] = { { id = "tt_tg_c", tier = "fallback", lines = { "There you go." } } },
        ["task.give.failed"] = { { id = "tt_tg_f", tier = "fallback", lines = { "Couldn't give that to you." } } },
        ["task.give.rejected"] = { { id = "tt_tg_r", tier = "fallback", lines = { "Can't give that to you right now." } } },

        ["task.refill.active"] = { { id = "tt_tr_a", tier = "fallback", lines = { "Refilling the container now." } } },
        ["task.refill.admitted"] = { { id = "tt_tr_ad", tier = "fallback", lines = { "I'll refill that." } } },
        ["task.refill.completed"] = { { id = "tt_tr_c", tier = "fallback", lines = { "All topped off. Container is full." } } },
        ["task.refill.failed"] = { { id = "tt_tr_f", tier = "fallback", lines = { "Couldn't refill that." } } },
        ["task.refill.rejected"] = { { id = "tt_tr_r", tier = "fallback", lines = { "Can't refill that right now." } } },

        ["task.wait_at.active"] = { { id = "tt_tw_a", tier = "fallback", lines = { "Waiting here now." } } },
        ["task.wait_at.admitted"] = { { id = "tt_tw_ad", tier = "fallback", lines = { "Okay, I'll wait there." } } },
        ["task.wait_at.completed"] = { { id = "tt_tw_c", tier = "fallback", lines = { "Finished waiting." } } },
        ["task.wait_at.failed"] = { { id = "tt_tw_f", tier = "fallback", lines = { "Couldn't wait there." } } },
        ["task.wait_at.rejected"] = { { id = "tt_tw_r", tier = "fallback", lines = { "Can't wait there right now." } } },

        -- Social accepted
        ["semantic.tool_reply.social.accepted.admire"] = { { id = "tt_sa_adm", tier = "fallback", lines = { "Appreciate hearing that.", "Means a lot coming from you.", "Thank you - that keeps us going." } } },
        ["semantic.tool_reply.social.accepted.apologize"] = { { id = "tt_sa_apo", tier = "fallback", lines = { "It's alright - we're good.", "Don't sweat it, we can move past it.", "Fair enough. Let's focus on staying alive." } } },
        ["semantic.tool_reply.social.accepted.comfort"] = { { id = "tt_sa_com", tier = "fallback", lines = { "Thanks... I needed to hear that.", "Appreciate you checking in on me.", "That actually helps a lot." } } },
        ["semantic.tool_reply.social.accepted.compliment"] = { { id = "tt_sa_cmp", tier = "fallback", lines = { "Hah, thanks - glad you noticed.", "Appreciate that.", "Thanks, needed a boost today." } } },
        ["semantic.tool_reply.social.accepted.flirt"] = { { id = "tt_sa_flt", tier = "fallback", lines = { "Heh... smooth, aren't you?", "Careful, you'll make me blush out here.", "Not a bad line for the end of the world." } } },
        ["semantic.tool_reply.social.accepted.generic"] = { { id = "tt_sa_gen", tier = "fallback", lines = { "Alright, I hear you.", "Fair enough." } } },
        ["semantic.tool_reply.social.accepted.hostile_abuse"] = { { id = "tt_sa_hab", tier = "fallback", lines = { "Watch your mouth. Keep talking like that and see what happens.", "Don't make a habit of talking to me like that." } } },
        ["semantic.tool_reply.social.accepted.insult"] = { { id = "tt_sa_ins", tier = "fallback", lines = { "Real mature. Save it for the dead.", "Yeah, well, look who's talking.", "Keep pushing and see what happens." } } },
        ["semantic.tool_reply.social.accepted.praise"] = { { id = "tt_sa_prs", tier = "fallback", lines = { "Thanks - just doing my part.", "Glad to pull my weight.", "Appreciate the kind words." } } },
        ["semantic.tool_reply.social.accepted.romantic_interest"] = { { id = "tt_sa_rom", tier = "fallback", lines = { "You really mean that? Glad it's not just me.", "Honestly... I've been feeling the same way.", "Didn't expect to find someone like you out here." } } },
        ["semantic.tool_reply.social.accepted.sexual_advance"] = { { id = "tt_sa_sex", tier = "fallback", lines = { "Easy there - we've got time later.", "Heh, maybe once we're somewhere safe.", "Keep that energy for after we clear the block." } } },

        -- Social queued
        ["semantic.tool_reply.social.queued.admire"] = { { id = "tt_sq_adm", tier = "fallback", lines = { "Give me a second to take that in.", "Hold on - let me think about that." } } },
        ["semantic.tool_reply.social.queued.apologize"] = { { id = "tt_sq_apo", tier = "fallback", lines = { "Let me think about it for a moment.", "Give me a second on that." } } },
        ["semantic.tool_reply.social.queued.comfort"] = { { id = "tt_sq_com", tier = "fallback", lines = { "Give me a moment to catch my breath.", "Thanks... just give me a second." } } },
        ["semantic.tool_reply.social.queued.compliment"] = { { id = "tt_sq_cmp", tier = "fallback", lines = { "Hold on - give me a second.", "Wait a moment, I heard you." } } },
        ["semantic.tool_reply.social.queued.flirt"] = { { id = "tt_sq_flt", tier = "fallback", lines = { "Hold on... let me think about that.", "Give me a second here." } } },
        ["semantic.tool_reply.social.queued.generic"] = { { id = "tt_sq_gen", tier = "fallback", lines = { "One second - I heard you.", "Hold on a moment." } } },
        ["semantic.tool_reply.social.queued.hostile_abuse"] = { { id = "tt_sq_hab", tier = "fallback", lines = { "Watch yourself - give me a second.", "Hold on - don't push it." } } },
        ["semantic.tool_reply.social.queued.insult"] = { { id = "tt_sq_ins", tier = "fallback", lines = { "Hold on - you really want to start that?", "Give me a second before I answer that." } } },
        ["semantic.tool_reply.social.queued.praise"] = { { id = "tt_sq_prs", tier = "fallback", lines = { "Give me a moment - appreciate it.", "Hold on, thanks." } } },
        ["semantic.tool_reply.social.queued.romantic_interest"] = { { id = "tt_sq_rom", tier = "fallback", lines = { "Whoa - give me a second to process that.", "Hold on... let me think." } } },
        ["semantic.tool_reply.social.queued.sexual_advance"] = { { id = "tt_sq_sex", tier = "fallback", lines = { "Hold on - slow way down.", "Whoa, give me a second." } } },

        -- Social rejected
        ["semantic.tool_reply.social.rejected.generic"] = { { id = "tt_sr_gen", tier = "fallback", lines = { "Not right now.", "I'm not up for that." } } },
        ["semantic.tool_reply.social.rejected.hostile_abuse"] = { { id = "tt_sr_hab", tier = "fallback", lines = { "Back off. I'm not putting up with that.", "Watch your mouth - we're done talking." } } },
        ["semantic.tool_reply.social.rejected.orientation_gate"] = { { id = "tt_sr_ori", tier = "fallback", lines = { "Sorry, I don't feel that way about you.", "That's not really who I'm into - let's keep it friendly." } } },
        ["semantic.tool_reply.social.rejected.personality_gate"] = { { id = "tt_sr_per", tier = "fallback", lines = { "That's just not my style.", "I'm not the right person for that." } } },
        ["semantic.tool_reply.social.rejected.positive_cooldown_active"] = { { id = "tt_sr_cld", tier = "fallback", lines = { "Easy, we already went through that today - ask me again tomorrow.", "Slow down, we've had enough of that for today." } } },
        ["semantic.tool_reply.social.rejected.rejected_by_game"] = { { id = "tt_sr_gam", tier = "fallback", lines = { "Can't do that right now.", "Now's not the time for that." } } },
        ["semantic.tool_reply.social.rejected.relationship_gate"] = { { id = "tt_sr_rel", tier = "fallback", lines = { "We don't know each other well enough for that yet.", "Slow down - we're not that close yet." } } },
        ["semantic.tool_reply.social.rejected.sexual_advance"] = { { id = "tt_sr_sex", tier = "fallback", lines = { "Not happening. Don't talk to me like that.", "Whoa - way too fast. That's not happening.", "Back off." } } },

        -- Legacy tool_reply.* pools preserved from companion_commands
        ["tool_reply.cooldown"] = { { id = "tt_leg_cd", tier = "fallback", lines = { "You've had your turn with the compliments today." } } },
        ["tool_reply.queued_admire"] = { { id = "tt_leg_qa", tier = "fallback", lines = { "I hear you." } } },
        ["tool_reply.queued_apology"] = { { id = "tt_leg_qap", tier = "fallback", lines = { "I hear you." } } },
        ["tool_reply.queued_comfort"] = { { id = "tt_leg_qcm", tier = "fallback", lines = { "I hear you." } } },
        ["tool_reply.queued_compliment"] = { { id = "tt_leg_qcp", tier = "fallback", lines = { "I heard the compliment." } } },
        ["tool_reply.queued_flirt"] = { { id = "tt_leg_qf", tier = "fallback", lines = { "I heard you." } } },
        ["tool_reply.queued_generic"] = { { id = "tt_leg_qg", tier = "fallback", lines = { "I hear you." } } },
        ["tool_reply.queued_hostile"] = { { id = "tt_leg_qh", tier = "fallback", lines = { "I heard you. Watch yourself." } } },
        ["tool_reply.queued_insult"] = { { id = "tt_leg_qi", tier = "fallback", lines = { "I heard you." } } },
        ["tool_reply.queued_praise"] = { { id = "tt_leg_qp", tier = "fallback", lines = { "I hear you." } } },
        ["tool_reply.queued_romantic"] = { { id = "tt_leg_qr", tier = "fallback", lines = { "I heard you. Bold, I'll give you that." } } },
        ["tool_reply.queued_sexual"] = { { id = "tt_leg_qs", tier = "fallback", lines = { "I heard you. Give me a second." } } },
        ["tool_reply.rejected_game"] = { { id = "tt_leg_rg", tier = "fallback", lines = { "Not now." } } },
        ["tool_reply.rejected_generic"] = { { id = "tt_leg_rgen", tier = "fallback", lines = { "That didn't land well." } } },
        ["tool_reply.rejected_hostile"] = { { id = "tt_leg_rh", tier = "fallback", lines = { "Back off." } } },
        ["tool_reply.rejected_sexual"] = { { id = "tt_leg_rs", tier = "fallback", lines = { "That's not happening." } } },
    },
})
