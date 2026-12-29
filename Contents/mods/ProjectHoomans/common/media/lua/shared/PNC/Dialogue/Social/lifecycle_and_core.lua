-- Consolidated ProjectHoomans conversation lifecycle, greeting/offer,
-- identity-exchange, and core social response pools.
-- Replaces: greeting_core, greeting_flow, conversation_lifecycle,
-- farewell_depart, social_identity_exchange, social_core.
-- Pure ASCII, standalone sentences, stance-locked, auto-priority.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
if type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({ "action" })
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.conversation.pause_switch.say"] = { feelingPolicy = "utility" },
        ["semantic.conversation.farewell.player"] = { feelingPolicy = "utility" },
    },
    pools = {
        -- Additive ProjectHoomans role & hostility openings merged into Core's actor.opening.lead.
        ["actor.opening.lead"] = {
            {
                id = "ph_open_hostile_ip",
                tier = "override",
                when = { hostile = true, channel = "in_person" },
                lines = {
                    "State your business. Keep your hands where I can see them.",
                    "Stop right there. One wrong move and this gets ugly.",
                    "Back up a step and talk fast.",
                },
            },
            {
                id = "ph_open_looter_bandit_ip",
                when = { role = { "looter", "bandit" }, channel = "in_person", stance = { "neutral", "negative" } },
                lines = {
                    "Hold it. You wandering into my turf on purpose?",
                    "Hands off your pockets. What do you want?",
                    "Keep your distance. Speak quick or keep walking.",
                },
            },
            {
                id = "ph_open_guard_ip",
                when = { role = "guard", channel = "in_person", stance = { "neutral", "negative" } },
                lines = {
                    "Hold up. State your business around here.",
                    "Keep it steady and keep your weapons holstered. What do you need?",
                },
            },
            {
                id = "ph_open_refugee_ip",
                when = { role = "refugee", channel = "in_person", stance = { "neutral", "positive" } },
                lines = {
                    "Hey - you friendly? Just trying to catch my breath out here.",
                    "Thank god, a living face. Things still holding up down the road?",
                },
            },
            {
                id = "ph_open_settler_warm_ip",
                when = { role = "settler", channel = "in_person", feelingFamily = "positive" },
                lines = {
                    "Good to see you around camp. How's it going out there?",
                    "Hey, glad you're back in one piece. Need anything?",
                },
            },
        },

        ["semantic.offer"] = {
            { id = "ph_off_stressed", tier = "override", when = { mood = "stressed" }, lines = { "Appreciate it, just need a minute before thinking about food." } },
            { id = "ph_off_grateful", when = { feeling = "grateful" }, lines = { "Seriously, thank you - means a lot that you offered." } },
            { id = "ph_off_hungry", when = { needType = "hunger" }, meta = { acceptsGift = true }, lines = { "I'd really like that. Could I have it?" } },
            { id = "ph_off_trusted", when = { feelingFamily = "positive" }, lines = { "Thanks. Know I can count on you." } },
            { id = "ph_off_withdrawn", when = { traits = { "Withdrawn" } }, lines = { "No thanks. I'd rather handle it myself." } },
            { id = "ph_off_medical", when = { action = "OFFER_MEDICAL_AID" }, tier = "override", lines = { "{lex.combat.medical_ack}" } },
            { id = "ph_off_default", tier = "fallback", lines = { "No thanks, I'm alright for now." } },
        },



        ["semantic.conversation.pause_switch.say"] = {
            { id = "ph_ps_lover", when = { relBond = { "lover", "spouse" } }, lines = { "Hold on a second - I'll be right back with you." } },
            { id = "ph_ps_family", when = { relBond = { "parent", "child", "sibling", "family" } }, lines = { "Give me a second, let me check in over here first." } },
            { id = "ph_ps_trader", when = { role = "trader" }, lines = { "Hold that thought - let me talk to the others for a moment." } },
            { id = "ph_ps_looter", when = { role = { "looter", "bandit" } }, lines = { "Stay put. Back in a second." } },
            { id = "ph_ps_default", tier = "fallback", lines = { "Hold on a moment - I'll talk to you in a bit." } },
        },

        ["semantic.conversation.pause_switch.ack"] = {
            { id = "ph_pa_neg", when = { feelingFamily = "aversive" }, lines = { "Make it quick." } },
            { id = "ph_pa_warm", when = { feelingFamily = "positive" }, lines = { "Sure, go ahead." } },
            { id = "ph_pa_default", tier = "fallback", lines = { "Go ahead.", "Alright." } },
        },

        ["semantic.conversation.resume"] = {
            { id = "ph_res_neg", when = { feelingFamily = "aversive" }, lines = { "What now?", "You done over there?" } },
            { id = "ph_res_warm", when = { feelingFamily = "positive" }, lines = { "Back with me? Go ahead.", "Sorted over there?" } },
            { id = "ph_res_default", tier = "fallback", lines = { "Finished talking to them?", "Back again. What's up?" } },
        },

        ["semantic.conversation.farewell.player"] = {
            { id = "ph_fwp_neg", when = { feelingFamily = "aversive" }, lines = { "We're done here.", "I'm heading out." } },
            { id = "ph_fwp_warm", when = { feelingFamily = "positive" }, lines = { "Take care out there.", "Catch you later." } },
            { id = "ph_fwp_default", tier = "fallback", lines = { "That's all for now.", "Stay safe." } },
        },

        ["semantic.conversation.farewell.reply"] = {
            { id = "ph_fwr_flirty", when = { feeling = "flirty" }, lines = { "Don't stay gone too long - watch yourself out there." } },
            { id = "ph_fwr_sad", when = { feeling = "sad" }, lines = { "Alright... please make it back safe." } },
            { id = "ph_fwr_neg", when = { feelingFamily = "aversive" }, lines = { "Keep moving then.", "Watch yourself." } },
            { id = "ph_fwr_warm", when = { feelingFamily = "positive" }, lines = { "Stay safe out there. Always good talking." } },
            { id = "ph_fwr_default", tier = "fallback", lines = { "Stay safe.", "Safe travels." } },
        },

        ["semantic.social.farewell.depart"] = {
            { id = "ph_dep_p_neg", when = { farewellSpeaker = "player", feelingFamily = "aversive" }, lines = { "We're done talking. Stay out of my way." } },
            { id = "ph_dep_p_warm", when = { farewellSpeaker = "player", feelingFamily = "positive" }, lines = { "Take care of yourself - catch you soon." } },
            { id = "ph_dep_p_def", when = { farewellSpeaker = "player" }, lines = { "I'd better get moving. Stay safe." } },
            { id = "ph_dep_neg", when = { feelingFamily = "aversive" }, lines = { "I'm out. Watch yourself." } },
            { id = "ph_dep_warm", when = { feelingFamily = "positive" }, lines = { "Heading out now - catch you when I get back." } },
            { id = "ph_dep_default", tier = "fallback", lines = { "Time to move. Stay safe out here." } },
        },

        ["semantic.question.identity"] = {
            { id = "ph_qid_neg", when = { feelingFamily = "aversive" }, lines = { "Keep your name to yourself, I'll keep mine." } },
            { id = "ph_qid_forth", when = { traits = { "Forthcoming" } }, lines = { "Always easier when we know names. What should I call you?" } },
            { id = "ph_qid_default", tier = "fallback", lines = { "Tell me your name first and I'll give you mine." } },
        },

        ["semantic.social.identity.ask_name_proactive"] = {
            { id = "ph_askn_warm", when = { feelingFamily = "positive" }, lines = { "Didn't catch your name yet, friend - what should I call you?" } },
            { id = "ph_askn_forth", when = { traits = { "Forthcoming" } }, lines = { "By the way, didn't catch your name yet. Who am I talking to?" } },
            { id = "ph_askn_default", tier = "fallback", lines = { "Before we go further - what do folks call you?" } },
        },

        ["semantic.thanks"] = {
            { id = "ph_thx_proud", when = { feeling = "proud" }, lines = { "Happy to pull my weight - anytime." } },
            { id = "ph_thx_warm", when = { feelingFamily = "positive" }, lines = { "Anytime - glad I could help." } },
            { id = "ph_thx_default", tier = "fallback", lines = { "No problem.", "Anytime." } },
        },
        ["semantic.apology"] = {
            { id = "ph_apo_guilty", when = { feeling = "guilty" }, lines = { "No, I owed you one too - let's call it even." } },
            { id = "ph_apo_neg", when = { feelingFamily = "aversive" }, lines = { "Alright. Don't make a habit of it." } },
            { id = "ph_apo_default", tier = "fallback", lines = { "Forget about it - we're square." } },
        },
        ["semantic.compliment"] = {
            { id = "ph_cmp_flirty", when = { feeling = "flirty" }, lines = { "Heh, keep talking like that and you'll have me smiling all day." } },
            { id = "ph_cmp_neg", when = { feelingFamily = "aversive" }, lines = { "Flattery won't change much between us." } },
            { id = "ph_cmp_default", tier = "fallback", lines = { "Thanks, appreciate that." } },
        },
        ["semantic.accept"] = {
            { id = "ph_acc_pending", when = { hasPendingRequest = true }, lines = { "Alright, I'll get started on that.", "Got it - I'll take care of that." } },
            { id = "ph_acc_warm", when = { feelingFamily = "positive" }, lines = { "Gladly - count on it." } },
            { id = "ph_acc_neg", when = { feelingFamily = "aversive" }, lines = { "Fine. If it gets you off my back." } },
            { id = "ph_acc_default", tier = "fallback", lines = { "Sounds good.", "Works for me.", "Alright." } },
        },
        ["semantic.conversation.acknowledged"] = {
            { id = "ph_ack_warm", when = { feelingFamily = "positive" }, lines = { "Got it, loud and clear." } },
            { id = "ph_ack_neg", when = { feelingFamily = "aversive" }, lines = { "Yeah, heard you." } },
            { id = "ph_ack_default", tier = "fallback", lines = { "Got it.", "Understood.", "Heard you." } },
        },
        ["semantic.refuse"] = {
            { id = "ph_ref_afraid", when = { feeling = "afraid" }, lines = { "Can't risk it right now - sorry.", "Too exposed out here, I can't do that.", "Not with walkers this close - hold off." } },
            { id = "ph_ref_pos", when = { feelingFamily = "positive" }, lines = { "Wish I could help with that, just can't right now.", "Sorry - my hands are tied on that one.", "Would if I could, just not in the cards right now." } },
            { id = "ph_ref_neg", when = { feelingFamily = "aversive" }, lines = { "Not happening. Drop it.", "Save your breath - I'm not doing that.", "Find someone else. Not my problem." } },
            { id = "ph_ref_default", tier = "fallback", lines = { "No thanks.", "Can't do that right now.", "Not able to swing that right now." } },
        },
        ["semantic.gossip"] = {
            { id = "ph_gos_afraid", when = { feeling = "afraid" }, lines = { "Heard rough news down the road - stay alert." } },
            { id = "ph_gos_default", tier = "fallback", lines = { "Word's been moving fast lately - keep an eye out." } },
        },
        ["semantic.self_reflection"] = {
            { id = "ph_srf_sad", when = { feelingFamily = "vulnerable" }, lines = { "Hey... we all carry mistakes out here. Don't fold now." } },
            { id = "ph_srf_default", tier = "fallback", lines = { "Don't beat yourself up. We all slip out here." } },
        },
        ["semantic.identity.evasion"] = {
            { id = "ph_iev_susp", when = { feelingFamily = "aversive" }, lines = { "Hiding your name? Fine - I'm not telling you mine either." } },
            { id = "ph_iev_default", tier = "fallback", lines = { "Fair enough. Then I'll keep mine to myself too." } },
        },
    },
})
