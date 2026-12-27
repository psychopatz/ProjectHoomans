-- Self-registering ProjectHoomans membership, departure, recruitment,
-- settlement admission, ambient visit, ceasefire parley, and gift dialogue pack.
-- Replaces earlier flat-JSON TextCatalog sources with bond-, quadrant-, trait-,
-- and state-aware dialogue via PsychopatzCore.ConvoEngine.Dialogue.
-- Pure ASCII, standalone sentences, Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        -- ====================================================================
        -- COLONIST DEPARTURE (warning / confirmed / rejected)
        -- ====================================================================
        ["social.departure.warning"] = {
            {
                id = "ph_dep_warn_estranged",
                when = { bondClass = "family", isEstranged = true },
                lines = {
                    "Figures you'd push your own blood out the door. Say it again and I won't look back.",
                    "You really want me gone? Say the word and we're finished for good.",
                },
            },
            {
                id = "ph_dep_warn_parent",
                when = { bondClass = "family", relBond = "parent", isEstranged = false },
                lines = {
                    "Wait - {listener.vocative}, you're really telling me to leave? If I walk away, I'm not coming back.",
                    "You're sending your own family out there alone, {listener.vocative}? Think about this - you can't take it back.",
                },
            },
            {
                id = "ph_dep_warn_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "You're really kicking family out into this? Once I walk out, there's no undoing it.",
                    "Hold on - we're family. If you tell me to leave this group, I'm gone for good.",
                },
            },
            {
                id = "ph_dep_warn_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "You're telling me to walk away after everything we've been through? Are you sure about this?",
                    "If you send me off right now, that's it for us. Say it again only if you mean it.",
                },
            },
            {
                id = "ph_dep_warn_admire",
                when = { relationQuadrant = "admire" },
                lines = {
                    "Wait - you're serious? I thought I had a real place here. If I leave, I'm making my own way for good.",
                    "After everything we've survived together? Think twice - once I walk out, I'm not turning around.",
                },
            },
            {
                id = "ph_dep_warn_fear",
                when = { relationQuadrant = "fear" },
                lines = {
                    "If you cast me out there alone, I'm done for... are you really sure about this?",
                    "Please think about it. Once you send me away, I can't just come walking back.",
                },
            },
            {
                id = "ph_dep_warn_despise",
                when = { relationQuadrant = "despise" },
                lines = {
                    "Fine by me. Say it one more time and I'm gone for good.",
                    "You won't have to ask twice. Confirm it and I'm walking out.",
                },
            },
            {
                id = "ph_dep_warn_sad",
                when = { feeling = "sad" },
                lines = {
                    "Hate seeing it come to this... if I walk out, I'm not coming back.",
                },
            },
            {
                id = "ph_dep_warn_angry",
                when = { feeling = "angry" },
                lines = {
                    "Go ahead - confirm it and watch how fast I walk out that gate.",
                },
            },
            {
                id = "ph_dep_warn_default",
                tier = "fallback",
                lines = {
                    "If you cast me out, I will leave this group and make my own way. You cannot take that back.",
                    "Think carefully - once you tell me to leave, I'm done with this group for good.",
                },
            },
        },

        ["social.departure.confirmed"] = {
            {
                id = "ph_dep_conf_estranged",
                when = { bondClass = "family", isEstranged = true },
                lines = {
                    "Fine. Don't expect me to come running if things fall apart.",
                    "Good. I should have walked out sooner.",
                },
            },
            {
                id = "ph_dep_conf_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "I can't believe you actually did it. Stay alive - I'm going my own way.",
                    "Alright... I'm leaving. I won't forget you chose this.",
                },
            },
            {
                id = "ph_dep_conf_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "So that's really how it ends. I'll pack my things and go.",
                    "Understood. I loved you, and you still pushed me out. Goodbye.",
                },
            },
            {
                id = "ph_dep_conf_admire",
                when = { relationQuadrant = "admire" },
                lines = {
                    "I trusted you. Remember what you chose when you need another pair of hands.",
                    "Understood. I'll take my chances on the road. Take care of the rest of them.",
                },
            },
            {
                id = "ph_dep_conf_despise",
                when = { relationQuadrant = "despise" },
                lines = {
                    "Gladly. I'm better off without this outfit anyway.",
                    "Good riddance. Don't cross my path again.",
                },
            },
            {
                id = "ph_dep_conf_sad",
                when = { feeling = "sad" },
                lines = {
                    "Alright... take care of the rest of them. I'm heading out.",
                },
            },
            {
                id = "ph_dep_conf_angry",
                when = { feeling = "angry" },
                lines = {
                    "Fine. Done taking orders here anyway - don't follow me.",
                },
            },
            {
                id = "ph_dep_conf_default",
                tier = "fallback",
                lines = {
                    "Understood. I will take my chances elsewhere. Remember what you chose.",
                    "Alright. I'll gather what's mine and head out.",
                },
            },
        },

        ["social.departure.rejected"] = {
            {
                id = "ph_dep_rej_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "You can't just wave me off like a hired hand, {listener.vocative}. I'm not going anywhere right now.",
                    "Stop talking like that - I'm staying right here where I belong.",
                },
            },
            {
                id = "ph_dep_rej_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Easy now - you don't even have the call to dismiss me right now.",
                    "Relax, I'm not going anywhere on that say-so.",
                },
            },
            {
                id = "ph_dep_rej_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Who put you in charge of me? Save your breath.",
                    "You don't run this outfit and you don't get to send me packing.",
                },
            },
            {
                id = "ph_dep_rej_default",
                tier = "fallback",
                lines = {
                    "I am not leaving on your say-so. That decision is not yours to make right now.",
                    "You don't get to send me packing right now.",
                },
            },
        },

        -- ====================================================================
        -- RECRUITMENT (accepted / rejected)
        -- ====================================================================
        ["social.recruitment.accepted"] = {
            {
                id = "ph_rec_acc_with_kin",
                when = { hasBondedGroupKin = true },
                lines = {
                    "Alright, I'm in - just make sure there's a place for my family too.",
                    "I'll join you, as long as we don't leave my people behind.",
                },
            },
            {
                id = "ph_rec_acc_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "Of course I'm sticking with you. Family stays together.",
                    "Didn't even have to ask. I'm with you.",
                },
            },
            {
                id = "ph_rec_acc_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "Wherever you're going, I'm coming with you.",
                    "You know I'm in. Let's watch each other's backs.",
                },
            },
            {
                id = "ph_rec_acc_fear",
                when = { route = "fear" },
                lines = {
                    "Alright... alright, I'll come with you. Just don't let me end up dead out here.",
                    "Fine. Staying on your good side sounds smarter than arguing.",
                    "Okay, I'm in. Tell me where you want me.",
                },
            },
            {
                id = "ph_rec_acc_admire",
                when = { route = "admire" },
                lines = {
                    "You've earned my trust. Count me in - I'll pull my weight.",
                    "Glad you asked. I'd rather have your crew at my back than go it alone.",
                    "I'm in. Show me where we're headed.",
                },
            },
            {
                id = "ph_rec_acc_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "After how you've looked out for me? I'm with you all the way.",
                },
            },
            {
                id = "ph_rec_acc_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Safer with your crew than dying alone out here - I'm in.",
                },
            },
            {
                id = "ph_rec_acc_default",
                tier = "fallback",
                lines = {
                    "Alright, I'll join you. Better odds together than out here alone.",
                    "Count me in. Let's make this work.",
                },
            },
        },

        ["social.recruitment.rejected"] = {
            {
                id = "ph_rec_rej_estranged",
                when = { bondClass = "family", isEstranged = true },
                lines = {
                    "Don't ask me to follow you like nothing happened between us.",
                    "We're blood, sure, but I'm not putting my neck in your hands right now.",
                },
            },
            {
                id = "ph_rec_rej_bonded_kin",
                when = { rejectReason = "relationship", hasBondedGroupKin = true },
                lines = {
                    "I'm not walking away from my family for someone I barely know.",
                    "I've got people depending on me right here. Earn my trust first.",
                },
            },
            {
                id = "ph_rec_rej_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "I like you, truly, I'm just not ready to uproot everything today.",
                    "Give me a little more time - ask again once things settle down.",
                },
            },
            {
                id = "ph_rec_rej_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Not a chance I'm taking orders from you. Drop it.",
                    "Find somebody else to follow you into a mess.",
                },
            },
            {
                id = "ph_rec_rej_leader",
                when = { rejectReason = "leader" },
                lines = {
                    "I've got my own people counting on me. I can't just walk away from them.",
                    "I lead this group - I'm not abandoning my crew to follow someone else.",
                },
            },
            {
                id = "ph_rec_rej_cooldown",
                when = { rejectReason = "cooldown" },
                lines = {
                    "You already asked me. Give it a rest for a while.",
                    "My answer hasn't changed since last time. Ask me later.",
                },
            },
            {
                id = "ph_rec_rej_member",
                when = { rejectReason = "member" },
                lines = {
                    "I'm already part of your group. You feeling alright?",
                    "We're already on the same side.",
                },
            },
            {
                id = "ph_rec_rej_hostile",
                when = { rejectReason = "hostile" },
                lines = {
                    "Join you? You're out of your mind. Back off.",
                    "Not a chance. Keep your distance.",
                },
            },
            {
                id = "ph_rec_rej_relationship",
                when = { rejectReason = "relationship" },
                lines = {
                    "I don't know you well enough to put my life in your hands yet.",
                    "Too soon. Prove I can trust you first, then maybe we'll talk.",
                    "Pass. I'm not signing on with somebody I barely know.",
                },
            },
            {
                id = "ph_rec_rej_unavailable",
                when = { rejectReason = "unavailable" },
                lines = {
                    "Not the time for that. I've got too much on my plate right now.",
                    "Can't commit to anything right now.",
                },
            },
            {
                id = "ph_rec_rej_default",
                tier = "fallback",
                lines = {
                    "No thanks. I'm better off sticking to my own path for now.",
                    "I'll pass. Stay safe out there.",
                },
            },
        },

        -- ====================================================================
        -- SETTLEMENT ADMISSION & AMBIENT VISIT
        -- ====================================================================
        ["social.settlement_admission.accepted"] = {
            {
                id = "ph_settle_adm_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Thank god - you just gave me a real shot at surviving this. I'll earn every meal.",
                },
            },
            {
                id = "ph_settle_adm_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Thank you - having solid walls and people I can trust means everything right now.",
                    "I won't let you regret this. Tell me where I can help around the settlement.",
                },
            },
            {
                id = "ph_settle_adm_default",
                tier = "fallback",
                lines = {
                    "I'll take that place. I'll pull my weight and keep my side of camp in order.",
                    "Appreciate the roof. Point me to where I should settle in.",
                },
            },
        },

        ["social.ambient_visit.accepted"] = {
            {
                id = "ph_visit_acc_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Appreciate the hospitality. Good to catch a breather somewhere safe.",
                    "Thanks - I'll stay out of the way and help keep watch while I'm here.",
                },
            },
            {
                id = "ph_visit_acc_default",
                tier = "fallback",
                lines = {
                    "I could use a safe spot for a while. Thanks for letting me stay.",
                    "Fair enough - I won't overstay my welcome. Appreciate it.",
                },
            },
        },

        -- ====================================================================
        -- HOSTILE CEASEFIRE PARLEY
        -- ====================================================================
        ["social.ceasefire.accepted"] = {
            {
                id = "ph_cease_acc_susp",
                when = { feeling = "suspicious" },
                lines = { "Truce for now - try anything funny and I'm shooting first." },
            },
            {
                id = "ph_cease_acc_default",
                tier = "fallback",
                lines = {
                    "Alright - weapons down. Don't make me regret holding fire.",
                    "Fine, truce for now. Keep your hands where I can see them.",
                },
            },
        },

        ["social.ceasefire.rejected"] = {
            {
                id = "ph_cease_rej_angry",
                when = { feeling = "angry" },
                lines = { "Not a chance - you started this, now deal with it!" },
            },
            {
                id = "ph_cease_rej_default",
                tier = "fallback",
                lines = {
                    "Too late for talking. Back off!",
                    "No deal. Get out of my sight!",
                },
            },
        },

        -- ====================================================================
        -- GIFTS & GIFT PREFERENCES
        -- ====================================================================
        ["social.gift.offer"] = {
            {
                id = "ph_gift_offer_flirty",
                when = { feeling = "flirty", giftVariant = "single" },
                lines = { "Saw {giftItemName} and thought of you - here, take it." },
            },
            {
                id = "ph_gift_offer_single",
                when = { giftVariant = "single" },
                lines = {
                    "Here, I brought {giftItemName} for you.",
                    "Take this - {giftItemName}, figured you could use it.",
                },
            },
            {
                id = "ph_gift_offer_multi",
                when = { giftVariant = "multiple" },
                lines = {
                    "Here, take these: {giftItemName}.",
                    "Brought you a few things: {giftItemName}.",
                },
            },
            {
                id = "ph_gift_offer_default",
                tier = "fallback",
                lines = {
                    "Here, take this.",
                },
            },
        },

        ["social.gift.reaction"] = {
            {
                id = "ph_gift_fav_lover",
                when = { giftDisposition = "favorite", relBond = { "lover", "spouse" } },
                lines = {
                    "You actually remembered my favorite. Thank you, love.",
                    "How did you even find this? You really do pay attention.",
                },
            },
            {
                id = "ph_gift_fav_family",
                when = { giftDisposition = "favorite", bondClass = "family", isEstranged = false },
                lines = {
                    "You still remember what I like after all this time. Thank you.",
                    "Couldn't have picked better. Means a lot, really.",
                },
            },
            {
                id = "ph_gift_favorite",
                when = { giftDisposition = "favorite" },
                lines = {
                    "You remembered exactly what I like. Thank you.",
                    "This is one of my favorites - really appreciate it.",
                },
            },
            {
                id = "ph_gift_liked",
                when = { giftDisposition = "liked" },
                lines = {
                    "This is a good one. Thank you.",
                    "Nice pick - I can definitely put this to use.",
                },
            },
            {
                id = "ph_gift_disliked",
                when = { giftDisposition = "disliked" },
                lines = {
                    "I appreciate the thought, but this isn't really my thing.",
                    "Thanks, I guess... not really what I'm into.",
                },
            },
            {
                id = "ph_gift_hated",
                when = { giftDisposition = "hated" },
                lines = {
                    "Is this a joke? Why would you give me this?",
                    "Seriously? You couldn't have picked worse.",
                },
            },
            {
                id = "ph_gift_disgust",
                when = { feeling = "disgust" },
                lines = { "Ugh - keep that to yourself, I don't want it." },
            },
            {
                id = "ph_gift_general_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Thanks - I really appreciate you looking out for me.",
                    "That helps a lot. Thank you.",
                },
            },
            {
                id = "ph_gift_general_default",
                tier = "fallback",
                lines = {
                    "Thanks. I can put this to good use.",
                    "Appreciate it. Every bit helps out here.",
                },
            },
        },

        ["social.gift.preference"] = {
            {
                id = "ph_gpref_happy",
                when = { feelingFamily = "positive", giftDisposition = "like" },
                lines = { "Oh yeah, love finding those - always worth keeping." },
            },
            {
                id = "ph_gpref_like",
                when = { giftDisposition = "like" },
                lines = { "Yeah, I actually like that.", "Always glad to get my hands on that." },
            },
            {
                id = "ph_gpref_dislike",
                when = { giftDisposition = "dislike" },
                lines = { "Not really my thing, honestly.", "I'd pass on that if I had the choice." },
            },
            {
                id = "ph_gpref_neutral",
                when = { giftDisposition = "neutral" },
                lines = { "No strong feelings either way.", "I can take it or leave it." },
            },
            {
                id = "ph_gpref_unknown",
                when = { giftDisposition = "unknown" },
                lines = { "I'm not sure which item you mean.", "Not quite sure what you're talking about." },
            },
            {
                id = "ph_gpref_default",
                tier = "fallback",
                lines = { "Don't have a strong preference on that." },
            },
        },
    },
})
