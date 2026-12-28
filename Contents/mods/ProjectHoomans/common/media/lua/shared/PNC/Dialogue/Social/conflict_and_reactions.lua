-- Consolidated ProjectHoomans conflict, crisis/leader-loss, corpse/safety
-- reactions, annoyance nags, player emotes, and stance-exchange pools.
-- Replaces: social_conflict, annoyance_nag, leader_loss,
-- social_generic_reactions, player_emotes, stance_exchange.
-- Crisis reactions stay short, raw, and unchained (pure ASCII).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "insultForm",
        "insultKind",
        "insultSeverity",
        "insultMirrorable",
    })
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.emote.player"] = { feelingPolicy = "utility" },
    },
    pools = {
        ["semantic.hostile_remark"] = {
            { id = "ph_hr_fed", tier = "override", when = { fed_up = true }, lines = {
                "That's it. I'm done with you.",
                "Enough. Don't bother talking to me again.",
            } },
            { id = "ph_hr_repeat", tier = "override", when = { hostilityCount = { min = 2 } }, lines = {
                "Keep pushing it and we're done talking.",
                "Say that one more time and walk away while you still can.",
            } },
            { id = "ph_hr_bandit", when = { role = { "bandit", "looter" } }, lines = {
                "Big mouth for someone standing in range.",
                "Keep talking like that and see how fast this goes sideways.",
            } },
            { id = "ph_hr_trader", when = { role = "trader" }, lines = {
                "Watch your mouth, or take your business somewhere else.",
                "Talk to me like that again and we're done trading.",
            } },
            { id = "ph_hr_guard", when = { role = "guard" }, lines = {
                "Back off while you still can.",
                "Keep a civil tongue or move along.",
            } },
            { id = "ph_hr_close_bond", when = { relBond = { "lover", "spouse", "family" } }, lines = {
                "Whoa - where the hell did that come from?",
                "Seriously? After everything, you're talking to me like that?",
            } },
            { id = "ph_hr_angry", when = { feeling = "angry" }, lines = {
                "Say one more word and we're settling this right here.",
            } },
            { id = "ph_hr_afraid", when = { feeling = "afraid" }, lines = {
                "Easy - back off, I'm not looking for a fight with you!",
            } },
            { id = "ph_hr_sad", when = { feeling = "sad" }, lines = {
                "Didn't really need to hear that today... just leave me alone.",
            } },
            { id = "ph_hr_warm", when = { feelingFamily = "positive" }, lines = {
                "Whoa, hold on - what got into you?",
                "Hey, I thought we were on good terms. Dial it back.",
            } },
            { id = "ph_hr_neg", when = { feelingFamily = "aversive" }, lines = {
                "Yeah, figured as much from you. Get lost.",
                "Save it. I've already had enough of your mouth.",
            } },
            { id = "ph_hr_default", tier = "fallback", lines = {
                "Easy. Watch the attitude.",
                "Back off.",
                "Don't start something you can't finish.",
            } },
        },
        ["social.act.insult"] = {
            { id = "ph_ins_bandit_noun", when = { role = { "bandit", "looter" }, insultForm = "noun" }, lines = {
                "Big talk calling me {slot.insult_term|a}. Want to test that?",
                "Call me {slot.insult_term|a} again and see how fast you lose your teeth.",
                "Run your mouth like that again.",
                "You got nerve, standing in range saying that.",
                "Keep pushing me. Go on.",
            } },
            { id = "ph_ins_close_bond_noun", when = { relBond = { "lover", "spouse", "family" }, insultForm = "noun" }, lines = {
                "Seriously? Calling me {slot.insult_term|a} after everything we survived?",
                "You really think I'm {slot.insult_term|a}? That's low.",
                "Whoa - where the hell did that come from?",
                "Don't talk to me like I'm some stranger off the road.",
                "You're stressed, I get it, but knock it off.",
            } },
            { id = "ph_ins_close_bond_adj", when = { relBond = { "lover", "spouse", "family" }, insultForm = "adj" }, lines = {
                "You really think I'm {slot.insult_term}? After everything?",
                "Don't call me {slot.insult_term} when I've been watching your back.",
                "That stung more than you think.",
                "Take a breath and stop taking it out on me.",
                "I'm on your side, remember?",
            } },
            { id = "ph_ins_guard_noun", when = { role = "guard", insultForm = "noun" }, lines = {
                "Watch who you're calling {slot.insult_term|a}. Keep moving.",
                "Keep a civil tongue or find another gate.",
                "Back off before I make you.",
                "You're trying my patience.",
            } },
        },
        ["social.act.hate_speech"] = {
            { id = "ph_hate_bandit", when = { role = { "bandit", "looter" } }, lines = {
                "Even out here, we don't talk like that. Beat it.",
                "Watch your damn mouth. Walk away before I change my mind.",
            } },
            { id = "ph_hate_close_bond", when = { relBond = { "lover", "spouse", "family" } }, lines = {
                "Don't ever say that around me again. Give me space.",
                "I don't know who you think you're turning into, but knock it off.",
            } },
        },
        ["social.act.swear_vent"] = {
            { id = "ph_vent_companion_warm", when = { isCompanion = true, stance = "positive" }, lines = {
                "Hang in there. We've pulled through worse than today.",
                "Yeah, it's a mess out here. You alright?",
                "Take five if you need it - I'll watch the door.",
            } },
            { id = "ph_vent_guard", when = { role = "guard" }, lines = {
                "Keep it down on the perimeter. Dead hear a lot farther than folks think.",
                "Rough shift, huh? Stay sharp.",
            } },
        },
        ["semantic.combat.assault.react"] = {
            { id = "ph_ca_betrayal", when = { assaultKind = "neutral_turned_hostile" }, lines = { "You backstabbing bastard! I wasn't even after you!", "What the hell?! You turned on me - now you're going down!" } },
            { id = "ph_ca_angry", when = { feeling = "angry" }, lines = { "You just picked the wrong fight - come on then!" } },
            { id = "ph_ca_afraid", when = { feeling = "afraid" }, lines = { "Stop! Don't hit me - back off!" } },
            { id = "ph_ca_default", tier = "fallback", lines = { "Watch it! Stop swinging!", "Hey! Back off before someone drops!" } },
        },
        ["semantic.threat"] = {
            { id = "ph_th_fed", tier = "override", when = { fed_up = true }, lines = {
                "Try it. Done warning you.",
                "One more word and we settle this right now.",
            } },
            { id = "ph_th_bandit", when = { role = { "bandit", "looter" } }, lines = {
                "You're not the only one carrying out here. Try me.",
                "Big talk. Make a move if you've got the nerve.",
            } },
            { id = "ph_th_trader", when = { role = "trader" }, lines = {
                "Threaten me again and this stall closes for good.",
                "Step back. I don't do business at gunpoint.",
            } },
            { id = "ph_th_guard", when = { role = "guard" }, lines = {
                "Hands where I can see them. Do not test me.",
                "Take one step back and drop the tough act.",
            } },
            { id = "ph_th_afraid", when = { feeling = "afraid" }, lines = {
                "Whoa, easy! Hands off the weapon - don't do anything crazy!",
            } },
            { id = "ph_th_angry", when = { feeling = "angry" }, lines = {
                "Go ahead and try it - see how fast that goes bad for you.",
            } },
            { id = "ph_th_warm", when = { feelingFamily = "positive" }, lines = {
                "Hold on - are you seriously threatening me right now?",
                "Back up. I didn't think you'd turn on me like that.",
            } },
            { id = "ph_th_default", tier = "fallback", lines = {
                "Careful what you say next.",
                "Don't push me.",
            } },
        },
        ["semantic.clarify_last"] = {
            { id = "ph_cl_hostile", when = { feelingFamily = "aversive" }, lines = {
                "You heard me. Don't play dumb.",
                "Plain enough the first time. Move along.",
            } },
            { id = "ph_cl_bandit", when = { role = { "bandit", "looter" } }, lines = {
                "Don't act confused - you know exactly what I meant.",
                "Keep up or get moving.",
            } },
            { id = "ph_cl_trader", when = { role = "trader" }, lines = {
                "Simple enough - I'm talking straight with you.",
                "Just laying out how things stand. You looking to trade or chat?",
            } },
            { id = "ph_cl_warm", when = { feelingFamily = "positive" }, lines = {
                "Just saying it straight - didn't mean anything strange by it.",
                "Nothing hidden there, just calling it like I see it.",
            } },
            { id = "ph_cl_default", tier = "fallback", lines = {
                "Just calling it like I see it.",
                "Nothing complicated - just speaking plain.",
            } },
        },
        ["semantic.ask_clarification"] = {
            { id = "ph_ac_panicked", tier = "override", when = { mood = "panicked" }, lines = {
                "Not the time for riddles - speak plain, we've got dead out there!",
                "Too loud out here - say that straight and fast!",
            } },
            { id = "ph_ac_radio_weak", when = { channel = "radio", signal = "weak" }, lines = {
                "*kssht*... breaking up on my end - say again, over?",
                "Lost half of that to static - repeat last?",
            } },
            { id = "ph_ac_radio_nearby", when = { channel = "radio", nearbyLive = true }, lines = {
                "Save the radio battery - step over here and say that again.",
            } },
            { id = "ph_ac_radio", when = { channel = "radio" }, lines = {
                "Didn't copy that clearly on this frequency. Say again, over?",
                "Static or not, you lost me there - try that again.",
            } },
            { id = "ph_ac_hostile", when = { feelingFamily = "aversive" }, lines = {
                "Speak plain or get out of my face.",
                "No idea what you're on about. Spit it out or leave.",
            } },
            { id = "ph_ac_bandit", when = { role = { "bandit", "looter" } }, lines = {
                "Quit mumbling. What do you want?",
                "Make sense fast, or keep walking.",
            } },
            { id = "ph_ac_guard", when = { role = "guard" }, lines = {
                "Didn't catch that. Keep it clear and brief.",
                "Say again - keep it plain.",
            } },
            { id = "ph_ac_trader", when = { role = "trader" }, lines = {
                "Didn't quite catch that - looking to buy, sell, or ask around?",
                "Say that again? If you're after supplies, name what you need.",
            } },
            { id = "ph_ac_withdrawn", when = { traits = { "Withdrawn" } }, lines = {
                "Didn't follow. Keep it simple.",
            } },
            { id = "ph_ac_warm", when = { feelingFamily = "positive" }, lines = {
                "Lost me a bit there - say that another way?",
                "Not quite sure what you mean, friend. Try me again?",
            } },
            { id = "ph_ac_vreg_rough", when = { voiceRegister = "rough" }, lines = {
                "Talk straight - I don't have patience for guessing games.",
                "Run that by me in plain English.",
            } },
            { id = "ph_ac_vreg_tactical", when = { voiceRegister = "tactical" }, lines = {
                "Say again, clearer this time.",
                "Didn't copy - give it to me straight.",
            } },
            { id = "ph_ac_vreg_warm", when = { voiceRegister = "warm" }, lines = {
                "Sorry, didn't quite catch that - what's on your mind?",
                "Missed what you meant there. Run it past me once more?",
            } },
            { id = "ph_ac_verb_terse", when = { verbosity = "terse" }, lines = {
                "Say again.",
                "Didn't catch that. Shorter.",
            } },
            { id = "ph_ac_default", tier = "fallback", lines = {
                "Didn't quite follow that. What do you need?",
                "I'm not sure what you mean. Say that another way?",
            } },
        },
        ["semantic.combat.assault.friendly_fire"] = {
            { id = "ph_ff_first", when = { friendlyPushTier = "first" }, lines = { "Whoa - watch your step! I'm on your side.", "Easy! Careful where you're shoving." } },
            { id = "ph_ff_warn", when = { friendlyPushTier = "warn" }, lines = { "Hey! Quit shoving me - I mean it!", "Back off! Do that again and we're going to have a problem." } },
            { id = "ph_ff_penalty", when = { friendlyPushTier = "penalty" }, lines = { "That's enough! Keep your hands off me!", "I told you to stop - I'm done putting up with this!" } },
            { id = "ph_ff_angry", when = { feeling = "angry" }, lines = { "Watch where you swing that thing before I hit back!" } },
            { id = "ph_ff_default", tier = "fallback", lines = { "Whoa - watch your aim! I'm on your side!", "Friendly! Hold your fire!" } },
        },
        ["semantic.combat.assault.hostile_taunt"] = {
            { id = "ph_ht_backpack", when = { lootCategory = "backpack", requiresTokens = { "lootItemName" } }, lines = { "Drop that {lootItemName} and walk away - or I'll take it off your body!" } },
            { id = "ph_ht_weapon", when = { lootCategory = "weapon", requiresTokens = { "lootItemName" } }, lines = { "Nice {lootItemName} you've got there - hand it over right now!" } },
            { id = "ph_ht_money", when = { lootCategory = "money" }, lines = { "Empty your pockets - hand over that cash before I drop you!" } },
            { id = "ph_ht_general", when = { lootCategory = "general" }, lines = { "Hand over your gear right now! You picked the wrong fight!" } },
            { id = "ph_ht_angry", when = { feeling = "angry" }, lines = { "You're dead meat - stand still!" } },
            { id = "ph_ht_default", tier = "fallback", lines = { "Come on then!", "You picked the wrong fight!" } },
        },
        ["semantic.combat.assault.fleeing_scared"] = {
            { id = "ph_fs_afraid", when = { feeling = "afraid" }, lines = { "Please don't follow me - I'm running, just let me go!" } },
            { id = "ph_fs_default", tier = "override", lines = {
                "Back off! I don't want a fight - just let me go!",
                "Leave me alone! I'm getting out of here!",
                "Quit chasing me - I'm done, I'm leaving!",
                "Stay away from me! You're crazy!",
                "I'm running, alright?! Stop hitting me!",
            } },
        },

        ["social.annoyance.nag"] = {
            { id = "ph_nag_fed", tier = "override", when = { fed_up = true }, lines = { "Enough already! Give me some space." } },
            { id = "ph_nag_angry", when = { feeling = "angry" }, lines = { "Quit nagging me before I lose my temper!" } },
            { id = "ph_nag_annoyed", when = { feeling = "annoyed" }, lines = { "You keep repeating yourself. Ease up." } },
            { id = "ph_nag_default", tier = "fallback", lines = { "Yeah, I heard you the first time." } },
        },

        ["semantic.leader_loss.reaction"] = {
            { id = "ph_ll_devoted", when = { leaderGrief = "devoted" }, lines = { "No... they held all of us together. I don't know how we go on without them.", "Not them... they kept every one of us alive. Stay close." } },
            { id = "ph_ll_close", when = { leaderGrief = "close" }, lines = { "No... not them. Who's going to hold us together now?" } },
            { id = "ph_ll_close_bond", when = { relBond = { "friend", "lover", "spouse", "family" } }, lines = { "I can't believe they're gone... they meant too much to us." } },
            { id = "ph_ll_sad", when = { feeling = "sad" }, lines = { "Everything's falling apart without them... stay close." } },
            { id = "ph_ll_dissent", when = { leaderGrief = "dissent" }, lines = { "Tough break. Still, we keep moving or we drop next." } },
            { id = "ph_ll_dissent_neg", when = { feelingFamily = "aversive" }, lines = { "Rough loss, sure - doesn't change that we have to keep moving." } },
            { id = "ph_ll_default", tier = "fallback", lines = { "Damn it - we lost our leader. Stay tight and figure out the next move.", "Our leader's gone. Regroup and watch the perimeter.", "We lost who was calling the shots. Keep your heads together." } },
        },

        ["semantic.companion.reaction"] = {
            { id = "ph_cr_camp_rej", when = { eventType = "companion_command_rejection", commandID = "camp" }, lines = { "Can't find a safe room or campfire nearby." } },
            { id = "ph_cr_afraid", when = { feeling = "afraid" }, lines = { "Alright, just stay close - my nerves are shot." } },
            { id = "ph_cr_warm", when = { feelingFamily = "positive" }, lines = { "Right behind you.", "Count on me." } },
            { id = "ph_cr_neg", when = { feelingFamily = "aversive" }, lines = { "Fine. Whatever gets this done." } },
            { id = "ph_cr_default", tier = "fallback", lines = { "Got it.", "Staying sharp." } },
        },
        ["semantic.social.reaction"] = {
            { id = "ph_sr_grateful", when = { feeling = "grateful" }, lines = { "Appreciate you saying that - really means something." } },
            { id = "ph_sr_warm", when = { feelingFamily = "positive" }, lines = { "Glad we're seeing eye to eye." } },
            { id = "ph_sr_neg", when = { feelingFamily = "aversive" }, lines = { "Not buying it." } },
            { id = "ph_sr_default", tier = "fallback", lines = { "Fair enough." } },
        },
        ["semantic.conversation.safety"] = {
            { id = "ph_cs_danger", tier = "override", when = { mood = "panicked" }, lines = { "Not safe here - keep moving!" } },
            { id = "ph_cs_afraid", when = { feeling = "afraid" }, lines = { "Too exposed out here - let's talk once we're behind solid walls!" } },
            { id = "ph_cs_alert", when = { eventType = "conversation_safety" }, lines = { "Not safe to talk here - too much danger nearby, keep moving!" } },
            { id = "ph_cs_default", tier = "fallback", lines = { "Looks steady enough for a quick word." } },
        },
        ["semantic.corpse.reaction"] = {
            { id = "ph_corpse_sad", when = { feeling = "sad", requiresTokens = { "target.name" } }, lines = { "Rest easy, {target.name}... hate losing good people." } },
            { id = "ph_corpse_disgust", when = { feeling = "disgust" }, lines = { "Ugh - grim sight. Let's move before more show up." } },
            { id = "ph_corpse_named", when = { requiresTokens = { "target.name" } }, lines = { "Damn... {target.name} didn't make it." } },
            { id = "ph_corpse_default", tier = "fallback", lines = { "Rough way to go. Keep moving." } },
        },
        ["semantic.corpse.reanimated"] = {
            { id = "ph_reanim_reenc_named", when = { combatReactionRole = "reencounter", requiresTokens = { "target.name" } }, lines = {
                "Still can't believe {target.name} turned into one of those things... keep 'em back!",
                "{target.name}'s corpse is still shambling after us - drop 'em!",
                "Damn it, there's {target.name} again - that's a zed now, stay clear!",
                "Eyes up - what's left of {target.name} is still coming at us!",
            } },
            { id = "ph_reanim_reenc_def", when = { combatReactionRole = "reencounter" }, lines = {
                "That turned corpse is still on us - put it down!",
                "Still shambling after us... finish it off!",
            } },
            { id = "ph_reanim_reply_bond", when = { combatReactionRole = "reply", topic = { "family", "lover", "friend" }, requiresTokens = { "target.name" } }, lines = {
                "Stay back! {target.name}'s turned - don't let that thing bite you!",
                "Keep your distance - that's not {target.name} anymore, it's a zed!",
                "Snap out of it - {target.name}'s dead, that's just a walker wearing their face!",
            } },
            { id = "ph_reanim_reply_named", when = { combatReactionRole = "reply", requiresTokens = { "target.name" } }, lines = {
                "Watch out - {target.name} turned and is coming right at us!",
                "Don't freeze up! {target.name}'s a walker now - push 'em back!",
                "Eyes on {target.name} - they turned, don't let 'em grab you!",
            } },
            { id = "ph_reanim_reply_default", when = { combatReactionRole = "reply" }, lines = { "I see the walker - backing up!", "That corpse just turned! Put it down!" } },
            { id = "ph_reanim_family", when = { topic = "family", requiresTokens = { "slot.bond.vocative", "slot.bond.noun" } }, lines = {
                "No, no, no - {slot.bond.vocative} turned! That's {slot.bond.noun}... oh god, don't make me put them down!",
                "God, no... {slot.bond.vocative} came back as one of them! Somebody help, that's {slot.bond.noun}!",
                "{slot.bond.vocative} just got back up as a walker! No, please, not {slot.bond.noun}!",
            } },
            { id = "ph_reanim_lover", when = { topic = "lover", requiresTokens = { "target.name", "slot.bond.noun" } }, lines = {
                "No! {target.name} turned! God, that's {slot.bond.noun} shambling at us!",
                "God no, {target.name} came back as a zed! Don't make me put {slot.bond.noun} down!",
                "{target.name}'s corpse just stood up... no, no, not {slot.bond.noun}!",
            } },
            { id = "ph_reanim_friend", when = { topic = "friend", requiresTokens = { "target.name", "slot.bond.noun" } }, lines = {
                "Damn it, {target.name} just turned into a zed! Put {slot.bond.noun} down fast!",
                "No! {target.name}'s corpse is moving - they turned!",
                "Watch out! {target.name} came back as one of those rotters!",
            } },
            { id = "ph_reanim_squad", when = { topic = "squad", requiresTokens = { "target.name" } }, lines = {
                "{target.name} turned into a zed! Back up, drop 'em before they bite somebody!",
                "Heads up - {target.name}'s corpse just got back up! They turned!",
                "Shit, {target.name} came back as a walker - watch your flanks!",
                "Weapons up! {target.name} turned - that's not our teammate anymore!",
                "Look out! {target.name}'s infected body just reanimated!",
            } },
            { id = "ph_reanim_afraid", when = { feeling = "afraid" }, lines = { "Oh god, it's getting back up - stay back!" } },
            { id = "ph_reanim_default", tier = "fallback", lines = { "Back up - that corpse just turned!", "Damn it, the body reanimated - put it back down!" } },
        },
        ["semantic.corpse.turned_hesitation"] = {
            { id = "ph_hesit_sad", when = { feeling = "sad" }, lines = { "I can't... give me a second before I swing at them." } },
            { id = "ph_hesit_family", when = { topic = "family", requiresTokens = { "target.name" } }, lines = {
                "Oh god, {target.name} turned... I can't swing at my own family! Get back!",
                "No, {target.name}'s a walker now... I can't bring myself to kill them yet!",
                "Stay back! I know {target.name}'s turned, just give me a second!",
            } },
            { id = "ph_hesit_lover", when = { topic = "lover", requiresTokens = { "target.name" } }, lines = {
                "{target.name} turned... god, I can't swing at their face! Keep them back!",
                "No, {target.name}'s gone - that's a zed now... I just can't hit them yet!",
                "Hold off - {target.name} came back as one of them and my hands won't move!",
            } },
            { id = "ph_hesit_friend", when = { topic = "friend", requiresTokens = { "target.name" } }, lines = {
                "Damn it, {target.name} turned into a walker - I can't swing at them yet!",
                "Keep {target.name}'s corpse back! I know they turned, just give me a second!",
                "Hell... {target.name}'s one of the dead now, I can barely raise my weapon!",
                "Shove 'em back - that walker used to be {target.name}!",
            } },
            { id = "ph_hesit_squad", when = { requiresTokens = { "target.name" } }, lines = {
                "Damn it, that walker's {target.name}! Give me a second before I put 'em down!",
                "Hell... {target.name} turned on us - just shoving 'em back till I can swing!",
                "That zed's {target.name}! Hard to swing at someone you just fought beside!",
                "Keep {target.name}'s turned corpse off me - I need a breath to finish this!",
                "Goddamn it, {target.name} came back as a rotter... push 'em back!",
                "{target.name}'s turned! Freezing up for a second - shoving 'em away!",
            } },
            { id = "ph_hesit_default", tier = "fallback", lines = { "That walker used to be one of us - shoving 'em back!", "Damn it, they turned - give me a second to swing!" } },
        },
        ["semantic.corpse.mercy_kill"] = {
            { id = "ph_mk_reply_named", when = { combatReactionRole = "reply", requiresTokens = { "target.name" } }, lines = {
                "You did the right thing - that walker wasn't {target.name} anymore.",
                "Had to put {target.name} down for good. Let's keep moving.",
                "Mercy killing that rotter was the only call. Stay sharp.",
            } },
            { id = "ph_mk_reply_default", when = { combatReactionRole = "reply" }, lines = { "Nothing else we could do once they turned. Stay sharp.", "It's over. Keep your head up." } },
            { id = "ph_mk_bond", when = { topic = { "family", "lover", "friend" }, requiresTokens = { "target.name" } }, lines = {
                "I'm sorry, {target.name}... couldn't let you stay like that. Rest easy.",
                "God forgive me... sleep easy, {target.name}, you're free now.",
                "Had to put you down, {target.name}... rest in peace.",
            } },
            { id = "ph_mk_named", when = { requiresTokens = { "target.name" } }, lines = {
                "Rest easy, {target.name}. Couldn't leave you shambling around.",
                "Damn it... sorry, {target.name}. Stay down for good this time.",
                "Put {target.name} to rest. Hate doing that to our own.",
            } },
            { id = "ph_mk_guilty", when = { feeling = "guilty" }, lines = { "Forgive me... couldn't leave you wandering like that." } },
            { id = "ph_mk_default", tier = "fallback", lines = { "Put 'em to rest. Stay down.", "Had to put the turned one down." } },
        },
        ["semantic.corpse.death_witness"] = {
            { id = "ph_dw_sad", when = { feeling = "sad" }, lines = { "No... we just lost another one of ours!" } },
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
            { id = "ph_em_insult_u", when = { action = "insult" }, lines = { "Back off!" } },
            { id = "ph_em_down", when = { action = "thumbsdown", requiresTokens = { "listener.name" } }, lines = { "No. That's not good enough, {listener.name}." } },
            { id = "ph_em_down_u", when = { action = "thumbsdown" }, lines = { "No. That's not good enough." } },
            { id = "ph_em_hi", when = { action = "wavehi", requiresTokens = { "listener.name" } }, lines = { "Hey, {listener.name}!" } },
            { id = "ph_em_hi_u", when = { action = "wavehi" }, lines = { "Hey there!" } },
            { id = "ph_em_bye", when = { action = "wavebye", requiresTokens = { "listener.name" } }, lines = { "Take care, {listener.name}." } },
            { id = "ph_em_bye_u", when = { action = "wavebye" }, lines = { "Take care out there." } },
            { id = "ph_em_thx", when = { action = "thankyou", requiresTokens = { "listener.name" } }, lines = { "Thanks, {listener.name}." } },
            { id = "ph_em_thx_u", when = { action = "thankyou" }, lines = { "Thanks." } },
            { id = "ph_em_up", when = { action = "thumbsup", requiresTokens = { "listener.name" } }, lines = { "Good work, {listener.name}." } },
            { id = "ph_em_up_u", when = { action = "thumbsup" }, lines = { "Good work." } },
            { id = "ph_em_clap", when = { action = "clap", requiresTokens = { "listener.name" } }, lines = { "Well done, {listener.name}!" } },
            { id = "ph_em_clap_u", when = { action = "clap" }, lines = { "Well done!" } },
            { id = "ph_em_salute", when = { action = "salute", requiresTokens = { "listener.name" } }, lines = { "Respect, {listener.name}." } },
            { id = "ph_em_salute_u", when = { action = "salute" }, lines = { "Respect." } },
            { id = "ph_em_surr", when = { action = "surrender", requiresTokens = { "listener.name" } }, lines = { "Hands up, {listener.name}! Don't shoot!" } },
            { id = "ph_em_surr_u", when = { action = "surrender" }, lines = { "Hands up! Don't shoot!" } },
            { id = "ph_em_default", tier = "fallback", lines = { "Hey!" } },
        },

        ["semantic.stance.exchange"] = {
            { id = "ph_st_al_comp_w", when = { action = "aligned_compassion", feelingFamily = "positive", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Glad you feel the same about {slot.broadcast.topic}, {listener.name}. Keeps us human." } },
            { id = "ph_st_al_comp_c", when = { action = "aligned_compassion", feelingFamily = "aversive", requiresTokens = { "slot.broadcast.topic", "listener.name" } }, lines = { "Finally someone talking sense about {slot.broadcast.topic}, {listener.name}. Soft hearts get people killed." } },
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
