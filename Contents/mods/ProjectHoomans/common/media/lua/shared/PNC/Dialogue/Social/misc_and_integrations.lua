-- Consolidated ProjectHoomans unique pools from social_dialogueDialogue.
-- Covers mod integrations (Bandits, CompanionDogs, Necroa, ProjectALife),
-- medical distress, parley, navigation, scene beats, emotes, disputes,
-- and legacy non-semantic tool_reply/question/flow IDs used by callers.
-- Pure ASCII, Forthcoming/Withdrawn flavor on parley/distress, %s/%1 preserved.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function styled4(prefix, def, guarded, terse, warm)
    return {
        { id = prefix .. "_g", when = { topic = "guarded" }, lines = { guarded } },
        { id = prefix .. "_t", when = { topic = "terse" }, lines = { terse } },
        { id = prefix .. "_w", when = { topic = "warm" }, lines = { warm } },
        { id = prefix .. "_n", tier = "fallback", lines = { def } },
    }
end

local function topicMap(prefix, entries, fallbackKey)
    local out = {}
    for k, line in pairs(entries) do
        if k == (fallbackKey or "default") then
            out[#out + 1] = { id = prefix .. "_" .. k, tier = "fallback", lines = { line } }
        else
            out[#out + 1] = { id = prefix .. "_" .. k, when = { topic = k }, lines = { line } }
        end
    end
    return out
end

local function single(id, line, req)
    return { { id = id, tier = "fallback", when = req and { requiresTokens = req } or nil, lines = { line } } }
end

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        -- Mod compat pools live in self-guarded PNC/Dialogue/Compat/*.lua plugins.

        -- Greeting, Flow & Conversation Context
        ["conversation.context.replies"] = single("sd_ccr", "I don't know why that is; I only know what I can confirm."),
        ["conversation.safety.danger"] = single("sd_csd", "Watch out. We need to move now."),
        ["conversation.safety.default"] = single("sd_cs0", "Stay alert."),
        ["conversation.acknowledged.default"] = styled4("sd_cad", "Alright. Ask if you want to talk more.", "Understood. We'll leave it there.", "Alright.", "Alright. I'm here if you want to talk more."),
        -- Greetings unified into PsychopatzCore actor.opening.lead (no split system).

        -- Dataset & Question pools
        ["question.backstory.ambiguous"] = single("sd_qba", "Which part of my past do you mean?"),
        ["question.backstory.follow_up.location"] = single("sd_qbfl", "I remember that part of my life, but I don't have more detail about where it was."),
        ["question.backstory.follow_up.miss"] = single("sd_qbfm", "Sometimes. I still think about that part of my life."),
        ["question.backstory.refusal"] = single("sd_qbr", "I'm not ready to talk about that yet."),
        ["question.backstory.suspected"] = single("sd_qbs", "I think it was %1, but I could be mistaken."),
        ["question.knowledge_and_bite.responses"] = single("sd_qkb", "I know about %s."),
        ["question.whats_up.busy"] = styled4("sd_qwub", "I'm keeping busy and trying to stay useful.", "Keeping busy. Don't distract me.", "Keeping busy.", "I'm keeping busy and trying to stay useful. Always something to do."),
        ["question.whats_up.default"] = styled4("sd_qwud", "Not much. Just trying to keep things together.", "Nothing worth discussing. Stay alert.", "Just getting by.", "Not much. Just trying to keep things together. Good to see you, though."),
        ["question.whats_up.default_alt"] = styled4("sd_qwua", "Same as ever. Staying alive and watching the road.", "Staying alive. Keep your eyes open.", "Staying alive.", "Same as ever. Staying alive and watching the road. What about you?"),
        ["question.whats_up.traveling"] = styled4("sd_qwut", "I'm keeping moving and watching what's ahead.", "Keeping moving. Don't slow me down.", "Keeping moving.", "I'm keeping moving and watching what's ahead. Come along if you want."),
        ["question.whats_up.weather"] = styled4("sd_qwuw", "The weather's the main thing on my mind right now.", "Watching the weather. Stay focused.", "Watching the weather.", "The weather's the main thing on my mind right now. How are you holding up?"),
        ["response_pool.question.identity"] = topicMap("sd_rpi", {
            question_identity_dataset_stranger_alt_1 = "I keep my name to myself until I know someone better. What should I call you?",
            question_identity_dataset_stranger_alt_2 = "Let's get to know each other first. What do people call you?",
            question_identity_dataset_wary_alt_1 = "I don't trust you enough to share my name. Who are you, really?",
            question_identity_dataset_wary_alt_2 = "After that lie, I'm not telling you my name. Tell me the truth about yours.",
            default = "Let's get to know each other first. What do people call you?",
        }),

        -- Corpse, Leader Loss, Identity & Farewell
        ["corpse.reaction.default"] = {
            { id = "sd_crd_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "God... stay close to me, {listener.vocative}. Nobody should end up like this.", "Don't look too long, {listener.vocative}. Let's keep moving." } },
            { id = "sd_crd_warm", when = { stance = "positive" }, lines = { "Poor soul... someone died here and we shouldn't forget that.", "Hate seeing another survivor go down out here. Rest easy." } },
            { id = "sd_crd_neg", when = { stance = "negative" }, lines = { "Another body on the road. Check their pack and keep eyes up.", "Dead don't care about prayers. Stay sharp and move." } },
            { id = "sd_crd", tier = "fallback", lines = { "Someone died here. We should remember that.", "Rough way to end up. Watch our corners." } },
        },
        ["corpse.reaction.revenge"] = {
            { id = "sd_crr_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Whoever did this to one of ours isn't walking away alive.", "I swear on my life, whoever caused this is going to pay." } },
            { id = "sd_crr_warm", when = { stance = "positive" }, lines = { "We don't let something like this go unanswered. Remember their face.", "They didn't deserve this - we'll make sure it gets answered." } },
            { id = "sd_crr_neg", when = { stance = "negative" }, lines = { "Blood buys blood out here. Whoever did this is already dead.", "Mark who pulled this - next time we shoot first." } },
            { id = "sd_crr", tier = "fallback", lines = { "Someone's going to answer for this.", "This won't go unanswered." } },
        },
        ["leader_loss.close"] = single("sd_llc", "We lost someone close to us. We need to stay together."),
        ["leader_loss.colonist"] = single("sd_llco", "Our leader's gone. We keep the group together."),
        ["leader_loss.default"] = single("sd_lld", "We lost our leader. We need to decide what comes next."),
        ["leader_loss.devoted"] = single("sd_lldv", "We lost someone important. We need to stay together."),
        ["leader_loss.dissent"] = single("sd_llds", "The old order's gone. What happens next is up to us."),
        ["leader_loss.distant"] = single("sd_lldi", "The leader's gone. Someone needs to decide what comes next."),
        ["identity.exchange.responses"] = single("sd_ier", "That's a rude way to answer."),
        ["social.reaction.default"] = single("sd_srd", "I hear you."),
        ["social.reaction.responses"] = single("sd_srr", "I appreciate you saying that. We're all under pressure."),

        -- Medical distress unified into Needs/health_and_knox.lua (semantic.medical.distress*).

        -- Navigation & Apologies
        ["navigation.camp"] = styled4("sd_nc", "Where should we set up?", "Where do you want to risk it?", "Where?", "Where should we set up camp?"),
        ["navigation.camp_empty"] = styled4("sd_nce", "I don't see a good place to set up here.", "Nowhere safe to set up here.", "No good place here.", "I don't see a safe place to set up here."),
        ["navigation.default"] = styled4("sd_nd", "Alright. What would you like to discuss?", "Alright. What now?", "What is it?", "Sure. What would you like to discuss?"),
        ["navigation.orders"] = styled4("sd_no", "Alright. What do you need?", "Alright. What is it?", "What do you need?", "Sure. What do you need?"),
        ["navigation.subject_change"] = styled4("sd_nsc", "Alright. What did you want to talk about?", "Alright. What is it?", "What else?", "Sure. What did you want to talk about?"),
        ["social.apology.default"] = styled4("sd_sad", "What are you apologizing for?", "What are you apologizing for?", "What are you apologizing for?", "What are you apologizing for?"),
        ["social.apology.friendly"] = styled4("sd_saf", "It's okay. We can put that behind us.", "I heard you. Leave it there.", "It's okay.", "It's okay. I appreciate you saying that."),
        ["social.apology.stressed"] = styled4("sd_sas", "I know things are tense. Let's keep it calm.", "Things are tense. Leave it there.", "Keep it calm.", "I know things are tense. Thanks for saying that."),
        ["social.apology.withdrawn"] = styled4("sd_saw", "Alright. Let's leave it there.", "Alright. Leave it there.", "Leave it.", "Alright. Let's leave it there for now."),

        -- Emotes (player + reply)
        ["emote.player.clap"] = single("sd_ep_clp", "Well done."),
        ["emote.player.insult"] = single("sd_ep_ins", "Back off."),
        ["emote.player.salute"] = single("sd_ep_sal", "Respect."),
        ["emote.player.thankyou"] = single("sd_ep_thx", "Thanks."),
        ["emote.player.thumbsdown"] = single("sd_ep_tdn", "No. That's not good enough."),
        ["emote.player.thumbsup"] = single("sd_ep_tup", "Good work."),
        ["emote.player.wavebye"] = single("sd_ep_wby", "Take care."),
        ["emote.player.wavehi"] = single("sd_ep_whi", "Hey."),
        ["emote.reply.clap"] = topicMap("sd_er_clp", { warm = "You're too kind.", default = "Thanks." }),
        ["emote.reply.default"] = single("sd_er_def", "I hear you."),
        ["emote.reply.insult"] = topicMap("sd_er_ins", { warm = "You're lucky I know you.", default = "Keep it respectful." }),
        ["emote.reply.salute"] = topicMap("sd_er_sal", { warm = "Always. Stay safe out there.", default = "Stay sharp." }),
        ["emote.reply.thankyou"] = topicMap("sd_er_thx", { warm = "Anytime. We look after our own.", default = "You're welcome." }),
        ["emote.reply.thumbsdown"] = single("sd_er_tdn", "Got the message. Tell me what's wrong."),
        ["emote.reply.thumbsup"] = topicMap("sd_er_tup", { warm = "That's the spirit.", default = "Good." }),
        ["emote.reply.thumbsup.active"] = single("sd_er_tupa", "Good. Let's keep moving on this."),
        ["emote.reply.wavebye"] = topicMap("sd_er_wby", { warm = "Goodbye. Come back in one piece.", default = "Take care." }),
        ["emote.reply.wavehi"] = topicMap("sd_er_whi", { terse = "There you are.", warm = "Hey again. Good to see a friendly face.", default = "Hey." }),

        -- Interactions & Scene Prompts
        ["interaction.argument.deescalate"] = styled4("sd_iad", "Easy. We don't need to make this worse.", "Fine. Just lower your voice.", "Easy.", "Calm down. This isn't helping either of us."),
        ["interaction.argument.retaliate"] = styled4("sd_iar", "You're really testing me right now.", "Say that again and see how far it gets you.", "Keep talking.", "You're pushing this too far."),
        ["interaction.context.clarify"] = single("sd_icc", "What are you referring to?"),
        ["interaction.first_contact.challenge"] = styled4("sd_ifc", "Hold it. Who are you?", "That's close enough. What do you want?", "Who are you?", "Easy. I don't know you yet."),
        ["interaction.memory.acknowledge"] = styled4("sd_ima", "I hear you.", "Alright. I heard you.", "Mm.", "Yeah. I can see why that stayed with you."),
        ["interaction.memory.acknowledge_flavor"] = styled4("sd_imaf", "The listener gives a small acknowledging nod.", "The listener gives a guarded nod.", "A brief nod follows.", "The listener softens and nods with quiet understanding."),
        ["interaction.memory.followup"] = styled4("sd_imf", "You did? What happened after that?", "Why are you telling me that?", "And then?", "Really? Tell me more about that."),
        ["interaction.news.acknowledge"] = styled4("sd_ina", "That's good to know.", "I'll keep it in mind.", "Got it.", "Thanks for telling me. I'll keep that in mind."),
        ["interaction.scene.horde_prompt"] = styled4("sd_ishp", "That's a horde. We fighting through or pulling back?", "Big group ahead. Decide now: engage or avoid.", "Horde. Fight or fall back?", "That's a lot of them. Stay close - fight or fall back?"),
        ["interaction.scene.horde_reply_brave"] = styled4("sd_ishb", "We can take them.", "If we commit, hit hard and stay together.", "Stand and fight.", "I'm with you. We can take them."),
        ["interaction.scene.horde_reply_cautious"] = styled4("sd_ishc", "Too many. We should pull back.", "Bad odds. Give them space.", "Pull back.", "I'd rather get us out alive. Pull back."),
        ["interaction.scene.horde_reply_steady"] = styled4("sd_ishs", "Hold here. Don't rush it.", "No rush. Hold position and watch them.", "Hold. Watch them.", "Stay together. Hold before we commit."),
        ["interaction.scene.post_combat_clear"] = styled4("sd_ispc", "Looks clear now. That got rough for a minute.", "Don't relax yet. Scan for stragglers.", "Clear.", "We made it through! Everyone okay?"),
        ["interaction.scene.task_work_assigned"] = styled4("sd_istwa", "I've got work to do. I'll get on it.", "I'll do the work. Watch my back.", "On it.", "Happy to help! Getting right on it."),
        ["interaction.scene.task_work_completed"] = styled4("sd_istwc", "That's done. One less thing to worry about.", "Task's done. Taking a breather.", "Done.", "All finished! Glad I could help."),
        ["interaction.scene.excursion_departing"] = styled4("sd_ised", "We're moving out. Keep close.", "Outbound. Keep the group tight.", "Moving out. Stay close.", "Heading out. Stay close and we'll get through it."),
        ["interaction.scene.excursion_failed"] = styled4("sd_isef", "Trip's off. Something went wrong.", "Excursion failed. Regroup here.", "Trip's off.", "Calling it off. Better safe than forcing it."),
        ["interaction.scene.excursion_home"] = styled4("sd_iseh", "We're back. Good.", "We're back. Check in and settle down.", "Back home.", "We're home. Good to have everyone back."),
        ["interaction.scene.excursion_preparing"] = styled4("sd_isep", "Getting ready to head out.", "Prep first. Move when everyone's ready.", "Get ready. Leaving soon.", "Getting ready. Make sure you've got what you need."),
        ["interaction.scene.excursion_returning"] = styled4("sd_iser", "We're heading home.", "Returning. Stay alert until we're home.", "Heading home.", "Time to head home. Get everyone back safe."),
        ["interaction.scene.grounded_news_answer"] = styled4("sd_isgna", "That's what I can confirm right now.", "Nothing else I can verify yet.", "That's all I can confirm.", "Wish I knew more, but that's what I can confirm."),
        ["interaction.scene.grounded_news_share"] = styled4("sd_isgns", "I heard something worth passing on.", "I have something I can confirm.", "Got some news for you.", "Thought you should hear what I learned."),

        -- Disputes, Hostile Boundaries, Offers & Parley
        ["social.acknowledged"] = topicMap("sd_sack", {
            bond_guarded = "%s, understood. We'll leave it there.",
            bond_neutral = "%s, alright.",
            bond_terse = "%s, alright.",
            bond_warm = "%s, alright. I hear you.",
            guarded = "Understood. We'll leave it there.",
            terse = "Alright.",
            warm = "Alright. I hear you.",
            default = "Alright. Understood.",
        }),
        ["social.dispute_friendly"] = styled4("sd_sdf", "I disagree, but I hear what you're saying.", "I disagree. Leave it there.", "Disagree.", "I disagree, friend, but I respect your view."),
        ["social.dispute_stressed"] = styled4("sd_sds", "Tensions are high. Let's table this for later.", "I hear you. Not now.", "Not now.", "We're both frayed right now. Let's take a breath."),
        ["social.dispute_trusted"] = styled4("sd_sdt", "I trust your judgment usually, but not on this.", "I still don't agree. Leave it there.", "Not this time.", "You know I'd follow you through hell, but not into this."),
        ["social.dispute_withdrawn"] = styled4("sd_sdw", "Alright. Let's step back from this.", "Let's leave it there.", "Drop it.", "Let's leave it there for now. We're still good."),
        ["social.hostile_boundary"] = styled4("sd_shb", "That tone isn't acceptable.", "Don't talk to me like that.", "Watch it.", "Where's this hostility coming from? We're allies."),
        ["social.hostile_short"] = styled4("sd_shs", "Watch your language.", "Watch your mouth. Now.", "Shut it.", "Watch your mouth, friend. We're better than that."),
        ["social.hostile_stressed"] = styled4("sd_shst", "That's enough. Everyone needs to step back.", "That's enough. Back away.", "Back off.", "Please, give me some space. I'm overwhelmed."),
        ["social.hostile_withdrawn"] = styled4("sd_shw", "Please leave me alone.", "Leave me alone. Now.", "Leave.", "I just need some time alone. Please."),
        ["social.offer_friendly"] = topicMap("sd_sof", {
            bond_guarded = "%s, no thanks. I'll handle it.",
            bond_neutral = "%s, that's kind of you. I'll keep it in mind.",
            bond_terse = "%s, thanks.",
            bond_warm = "%s, thank you. I'll keep it in mind.",
            guarded = "No thanks. I can handle it.",
            terse = "Thanks.",
            warm = "Thank you, I appreciate the offer.",
            default = "Thanks. I'll keep that in mind.",
        }),
        ["social.parley.ceasefire"] = {
            { id = "sd_pcf_forth", when = { traits = { "Forthcoming" } }, lines = { "I'm done trading shots. Let's call a ceasefire and talk straight." } },
            { id = "sd_pcf_with", when = { traits = { "Withdrawn" } }, lines = { "Stop shooting. Back off and we're done." } },
            { id = "sd_pcf_def", tier = "fallback", lines = { "Let's call a ceasefire." } },
        },
        ["social.parley.ceasefire.accepted"] = single("sd_pcfa", "Fine. Stand down."),
        ["social.parley.ceasefire.already_peaceful"] = single("sd_pcfp", "We aren't fighting."),
        ["social.profanity"] = single("sd_sprof", "Watch your language."),
        ["social.threat_boundary"] = styled4("sd_stb", "Step back or we have a problem.", "Back away. Now.", "Back off.", "Please, don't do this. Step back."),

        -- Legacy non-semantic tool_reply.* IDs preserved verbatim
        ["tool_reply.accepted_generic"] = single("sd_tr_ag", "I hear you."),
        ["tool_reply.admire"] = single("sd_tr_adm", "I appreciate that more than you know."),
        ["tool_reply.apology"] = single("sd_tr_apo", "Alright. Let's move on."),
        ["tool_reply.comfort"] = single("sd_tr_com", "Thanks. I needed that."),
        ["tool_reply.compliment"] = single("sd_tr_cmp", "That's kind of you to say."),
        ["tool_reply.flirt"] = single("sd_tr_flt", "Careful. You're making me smile."),
        ["tool_reply.hostile"] = single("sd_tr_hos", "Watch your mouth."),
        ["tool_reply.insult"] = single("sd_tr_ins", "Is that supposed to bother me?"),
        ["tool_reply.orientation"] = single("sd_tr_ori", "That's not really how I swing."),
        ["tool_reply.personality"] = single("sd_tr_per", "That's just how I'm wired."),
        ["tool_reply.praise"] = single("sd_tr_prs", "Just doing what had to be done."),
        ["tool_reply.relationship"] = single("sd_tr_rel", "We're not there yet."),
        ["tool_reply.romantic"] = single("sd_tr_rom", "Careful. You're making me smile."),
        ["tool_reply.sexual"] = single("sd_tr_sex", "You're bold. Can't say I dislike that."),
    },
})
