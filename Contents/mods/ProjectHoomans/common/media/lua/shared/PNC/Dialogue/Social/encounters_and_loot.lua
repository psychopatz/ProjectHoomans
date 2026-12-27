-- Consolidated ProjectHoomans stranger encounters, street interactions,
-- opportunistic world looting, group item sharing, NPC-NPC exchanges,
-- and affordance strategies.
-- Replaces: stranger_encounters, street_interactions, world_loot,
-- group_item_share, npc_social_exchanges, affordance_strategies.
-- Pure ASCII, standalone sentences, Forthcoming/Guarded contrast.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.social.stranger.encounter"] = {
            { id = "se_forthcoming", when = { traits = { "Forthcoming" }, stance = { "neutral", "positive" } }, lines = { "Easy - not looking for a fight. You heading anywhere safe?", "Hold up, friend. Mind trading a quick word on the road ahead?" } },
            { id = "se_guarded", when = { traits = { "Guarded" } }, lines = { "Stop right there. Hands where I can see them.", "Slow down. Don't step any closer." } },
            { id = "se_looter", when = { role = { "looter", "bandit" } }, lines = { "Freeze. Show me what you're hauling.", "Wrong street to wander alone." } },
            { id = "se_trader", when = { role = "trader" }, lines = { "Safe roads - passing through or looking to swap supplies?" } },
            { id = "se_afraid", when = { feeling = "afraid" }, lines = { "Whoa - easy! Please don't shoot, I'm just passing through!" } },
            { id = "se_suspicious", when = { feeling = "suspicious" }, lines = { "Hold up right there - tell me who you're with before taking another step." } },
            { id = "se_neg", when = { feelingFamily = "aversive" }, lines = { "Keep walking. Not interested in company." } },
            { id = "se_default", tier = "fallback", lines = { "Hey - keep your hands clear and we're fine.", "Didn't expect to see anyone else out here." } },
        },

        ["semantic.social.street"] = {
            { id = "st_greet_warm", when = { combatReactionRole = "greet_reply", stance = "positive" }, lines = { "Hey - good running into someone decent out here.", "Morning. Roads look quiet enough for once." } },
            { id = "st_greet_neg", when = { combatReactionRole = "greet_reply", stance = "negative" }, lines = { "Keep moving. Nothing for you here.", "State your business or move along." } },
            { id = "st_greet", when = { combatReactionRole = "greet_reply" }, lines = { "Hey. Quiet block for once.", "Watch yourself on the main strip." } },
            { id = "st_antag_neg", when = { combatReactionRole = "antagonize_reply", stance = "negative" }, lines = { "You really want to start something right here? Back off!", "Keep running your mouth and see what happens." } },
            { id = "st_antag", when = { combatReactionRole = "antagonize_reply" }, lines = { "Hey - watch your tone. I'm not looking for trouble.", "Ease up before things get ugly." } },
            { id = "st_defuse_warm", when = { combatReactionRole = "defuse_reply", stance = "positive" }, lines = { "Fair enough. Glad we kept our heads.", "Alright, we're cool. Stay safe out there." } },
            { id = "st_defuse", when = { combatReactionRole = "defuse_reply" }, lines = { "Alright, forget it. Just keep moving.", "Fine. Let's leave it there." } },
            { id = "st_warm", when = { feelingFamily = "positive" }, lines = { "Good running into someone decent out here.", "Roads look rough ahead - watch yourself." } },
            { id = "st_neg", when = { feelingFamily = "aversive" }, lines = { "Don't linger around here. Keep walking." } },
            { id = "st_default", tier = "fallback", lines = { "Quiet block for once.", "Stay off the main strip if you can." } },
        },

        ["semantic.social.world_loot"] = {
            { id = "wl_danger", tier = "override", when = { mood = "panicked" }, lines = { "Grab what fits and move - not safe here!" } },
            { id = "wl_afraid", when = { feeling = "afraid" }, lines = { "Snatch it quick before something hears us!" } },
            { id = "wl_warm", when = { feelingFamily = "positive" }, lines = { "Found something useful - let's split it when we stop.", "Worth grabbing before dark hits." } },
            { id = "wl_default", tier = "fallback", lines = { "Could use that.", "Always worth checking twice." } },
        },

        ["semantic.social.item_share"] = {
            { id = "is_grateful", when = { feeling = "grateful" }, lines = { "Least I can do after how you've looked out for me - take it." } },
            { id = "is_warm", when = { feelingFamily = "positive" }, lines = { "Here - take it. We're in this together.", "Go ahead, you need it more than I do." } },
            { id = "is_neg", when = { feelingFamily = "aversive" }, lines = { "Fine - take it. Don't make it a habit." } },
            { id = "is_default", tier = "fallback", lines = { "Here, I can spare this.", "Take it - keep yourself going." } },
        },

        ["semantic.social.npc_exchange.intro"] = {
            { id = "nx_intro_susp", when = { feeling = "suspicious" }, lines = { "Easy - haven't seen your face around here before. You friendly?" } },
            { id = "nx_intro_forth", when = { traits = { "Forthcoming" } }, lines = { "Hey - haven't seen you around before. How's the road been?" } },
            { id = "nx_intro_default", tier = "fallback", lines = { "Morning. Staying out of trouble?" } },
        },
        ["semantic.social.npc_exchange.friend"] = {
            { id = "nx_friend_happy", when = { feelingFamily = "positive" }, lines = { "Still smiling after everything - good seeing you alive, friend." } },
            { id = "nx_friend_sad", when = { feeling = "sad" }, lines = { "Rough stretch lately... glad I've still got you around to talk to." } },
            { id = "nx_friend_default", tier = "fallback", lines = { "Good to catch you still breathing. How's the knee holding up?", "Glad we stuck together through last week." } },
        },
        ["semantic.social.npc_exchange.lover"] = {
            { id = "nx_lover_flirty", when = { feeling = "flirty" }, lines = { "Even in Knox County, you're still the best sight I've got." } },
            { id = "nx_lover_afraid", when = { feeling = "afraid" }, lines = { "Promise me you'll stay right by my side tonight, okay?" } },
            { id = "nx_lover_default", tier = "fallback", lines = { "Just stay close tonight, alright?", "Glad I still have you out here." } },
        },
        ["semantic.social.npc_exchange.gossip"] = {
            { id = "nx_gossip_afraid", when = { feeling = "afraid" }, lines = { "Did you hear what happened down the block? Doesn't sound safe out there." } },
            { id = "nx_gossip_default", tier = "fallback", lines = { "Hear anything new from down the road?", "Word's spreading about trouble near the strip." } },
        },
        ["semantic.social.npc_exchange.chat"] = {
            { id = "nx_chat_happy", when = { feelingFamily = "positive" }, lines = { "Quiet spell like this almost makes you forget the dead out there." } },
            { id = "nx_chat_sad", when = { feeling = "sad" }, lines = { "Some days it's hard remembering what normal even felt like." } },
            { id = "nx_chat_default", tier = "fallback", lines = { "Feels like a long week already.", "Hope we catch a dry night soon." } },
        },

        ["semantic.affordance.strategy"] = {
            { id = "aff_agree_happy", when = { topic = "AGREE", feelingFamily = "positive" }, lines = { "Right there with you - good call." } },
            { id = "aff_dis_angry", when = { topic = "DISAGREE", feeling = "angry" }, lines = { "No way in hell - that's going to get us killed." } },
            { id = "aff_agree_rough", when = { topic = "AGREE", voiceRegister = "rough" }, lines = { "Yeah, no shit. Smartest thing you've said all day.", "Works for me - just don't slow me down." } },
            { id = "aff_agree_merc", when = { topic = "AGREE", voiceRegister = "mercantile" }, lines = { "Fair enough - good sense pays off out here." } },
            { id = "aff_agree_tact", when = { topic = "AGREE", voiceRegister = "tactical" }, lines = { "Copy that. Solid call." } },
            { id = "aff_agree_warm", when = { topic = "AGREE", voiceRegister = "warm" }, lines = { "Yeah, you're right. Glad we're on the same page." } },
            { id = "aff_agree", when = { topic = "AGREE" }, lines = { "Yeah, fair point." } },

            { id = "aff_dis_rough", when = { topic = "DISAGREE", voiceRegister = "rough" }, lines = { "Bullshit. That'll get us both chewed up." } },
            { id = "aff_dis_merc", when = { topic = "DISAGREE", voiceRegister = "mercantile" }, lines = { "Bad deal. Risk outweighs the payoff." } },
            { id = "aff_dis_tact", when = { topic = "DISAGREE", voiceRegister = "tactical" }, lines = { "Negative - too exposed. Rethink that." } },
            { id = "aff_dis_warm", when = { topic = "DISAGREE", voiceRegister = "warm" }, lines = { "Easy - feels like we're pushing our luck." } },
            { id = "aff_dis", when = { topic = "DISAGREE" }, lines = { "Not sure I buy that." } },

            { id = "aff_fup_rough", when = { topic = "ASK_FOLLOWUP", voiceRegister = "rough" }, lines = { "Yeah? Spit it out - what's the catch?" } },
            { id = "aff_fup_merc", when = { topic = "ASK_FOLLOWUP", voiceRegister = "mercantile" }, lines = { "Where'd you pick up that word? Road clear?" } },
            { id = "aff_fup_tact", when = { topic = "ASK_FOLLOWUP", voiceRegister = "tactical" }, lines = { "Give me specifics - direction and numbers." } },
            { id = "aff_fup_warm", when = { topic = "ASK_FOLLOWUP", voiceRegister = "warm" }, lines = { "Tell me more - anything we should watch for?" } },
            { id = "aff_fup", when = { topic = "ASK_FOLLOWUP" }, lines = { "What do you mean?" } },

            { id = "aff_comf_rough", when = { topic = "COMFORT", voiceRegister = "rough" }, lines = { "Quit shaking - we're still breathing, ain't we?" } },
            { id = "aff_comf_merc", when = { topic = "COMFORT", voiceRegister = "mercantile" }, lines = { "Take a breath. We've weathered worse runs." } },
            { id = "aff_comf_tact", when = { topic = "COMFORT", voiceRegister = "tactical" }, lines = { "Steady up. Keep your head in the game." } },
            { id = "aff_comf_warm", when = { topic = "COMFORT", voiceRegister = "warm" }, lines = { "Hey, breathe - I've got your back." } },
            { id = "aff_comf", when = { topic = "COMFORT" }, lines = { "Hang in there - we'll make it through." } },

            { id = "aff_ack_rough", when = { topic = "ACKNOWLEDGE", voiceRegister = "rough" }, lines = { "Yeah, yeah, heard you." } },
            { id = "aff_ack_merc", when = { topic = "ACKNOWLEDGE", voiceRegister = "mercantile" }, lines = { "Noted - appreciate the heads-up." } },
            { id = "aff_ack_tact", when = { topic = "ACKNOWLEDGE", voiceRegister = "tactical" }, lines = { "Roger that." } },
            { id = "aff_ack", when = { topic = "ACKNOWLEDGE" }, lines = { "Got it. Good to know." } },

            { id = "aff_neg_merc", when = { topic = "NEGOTIATE", voiceRegister = "mercantile" }, lines = { "Let's work a fair split - both sides walk ahead." } },
            { id = "aff_neg_rough", when = { topic = "NEGOTIATE", voiceRegister = "rough" }, lines = { "Cut you a deal, but I take first pick." } },
            { id = "aff_neg", when = { topic = "NEGOTIATE" }, lines = { "I'll cover that chore if we split the next watch." } },

            { id = "aff_wd_rough", when = { topic = "WITHDRAW", voiceRegister = "rough" }, lines = { "Whatever. Not worth my ammo." } },
            { id = "aff_wd_merc", when = { topic = "WITHDRAW", voiceRegister = "mercantile" }, lines = { "Too hot here - packing up before it costs me." } },
            { id = "aff_wd", when = { topic = "WITHDRAW" }, lines = { "Stepping back before this gets louder." } },

            { id = "aff_corr", when = { topic = "CORROBORATE" }, lines = { "That matches what I saw firsthand." } },
            { id = "aff_cont", when = { topic = "CONTRADICT" }, lines = { "That doesn't line up with what I actually saw there." } },
            { id = "aff_unc", when = { topic = "EXPRESS_UNCERTAINTY" }, lines = { "Hard to swear to the exact spot without checking." } },
        },
    },
})
