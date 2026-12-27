-- Consolidated ProjectHoomans unique pools from social_dialogueDialogue.
-- Covers mod integrations (Bandits, CompanionDogs, Necroa, ProjectALife),
-- medical distress, parley, navigation, scene beats, emotes, disputes,
-- and earlier non-semantic tool_reply/question/flow IDs used by callers.
-- Pure ASCII, Forthcoming/Withdrawn flavor on parley/distress, %s/%1 preserved.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function styled4(prefix, def, guarded, terse, warm)
    return {
        { id = prefix .. "_g", when = { feelingFamily = "aversive" }, lines = { guarded } },
        { id = prefix .. "_t", when = { topic = "terse" }, lines = { terse } },
        { id = prefix .. "_w", when = { feelingFamily = "positive" }, lines = { warm } },
        { id = prefix .. "_n", tier = "fallback", lines = { def } },
    }
end

local function feel3(prefix, def, pos, avr)
    return {
        { id = prefix .. "_pos", when = { feelingFamily = "positive" }, lines = { pos } },
        { id = prefix .. "_avr", when = { feelingFamily = "aversive" }, lines = { avr } },
        { id = prefix, tier = "fallback", lines = { def } },
    }
end

local function topicMap(prefix, entries, fallbackKey, extra)
    local out = {}
    if extra then
        for i = 1, #extra do
            out[#out + 1] = extra[i]
        end
    end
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
    poolMeta = {
        ["conversation.context.replies"] = { feelingPolicy = "composed" },
        ["question.backstory.ambiguous"] = { feelingPolicy = "composed" },
        ["question.backstory.follow_up.location"] = { feelingPolicy = "composed" },
        ["question.backstory.suspected"] = { feelingPolicy = "composed" },
        ["question.knowledge_and_bite.responses"] = { feelingPolicy = "composed" },
        ["corpse.reaction.default"] = { feelingPolicy = "contextual" },
        ["corpse.reaction.revenge"] = { feelingPolicy = "contextual" },
        ["leader_loss.close"] = { feelingPolicy = "contextual" },
        ["leader_loss.colonist"] = { feelingPolicy = "contextual" },
        ["leader_loss.default"] = { feelingPolicy = "contextual" },
        ["leader_loss.devoted"] = { feelingPolicy = "contextual" },
        ["leader_loss.dissent"] = { feelingPolicy = "contextual" },
        ["leader_loss.distant"] = { feelingPolicy = "contextual" },
        ["conversation.safety.danger"] = { feelingPolicy = "contextual" },
        ["conversation.safety.default"] = { feelingPolicy = "contextual" },
        ["social.parley.ceasefire"] = { feelingPolicy = "contextual" },
        ["social.parley.ceasefire.accepted"] = { feelingPolicy = "contextual" },
        ["social.parley.ceasefire.already_peaceful"] = { feelingPolicy = "contextual" },
        ["emote.player.clap"] = { feelingPolicy = "utility" },
        ["emote.player.insult"] = { feelingPolicy = "utility" },
        ["emote.player.salute"] = { feelingPolicy = "utility" },
        ["emote.player.thankyou"] = { feelingPolicy = "utility" },
        ["emote.player.thumbsdown"] = { feelingPolicy = "utility" },
        ["emote.player.thumbsup"] = { feelingPolicy = "utility" },
        ["emote.player.wavebye"] = { feelingPolicy = "utility" },
        ["emote.player.wavehi"] = { feelingPolicy = "utility" },
        ["interaction.memory.acknowledge_flavor"] = { feelingPolicy = "utility" },
    },
    pools = {
        -- Optional third-party mod adapter pools live in self-guarded dialogue plugins.

        -- Greeting, Flow & Conversation Context
        ["conversation.context.replies"] = single("sd_ccr", "I don't know why that is; I only know what I can confirm."),
        ["conversation.safety.danger"] = {
            { id = "sd_csd_afr", when = { feeling = "afraid" }, lines = { "Move, move! We can't stay here another second!" } },
            { id = "sd_csd_ang", when = { feeling = "angry" }, lines = { "Heads up - trouble's right on us, get moving!" } },
            { id = "sd_csd", tier = "fallback", lines = { "Watch out. We need to move now." } },
        },
        ["conversation.safety.default"] = {
            { id = "sd_cs0_afr", when = { feeling = "afraid" }, lines = { "Keep your eyes peeled - something feels off." } },
            { id = "sd_cs0_sus", when = { feeling = "suspicious" }, lines = { "Stay sharp and don't turn your back." } },
            { id = "sd_cs0", tier = "fallback", lines = { "Stay alert." } },
        },
        ["conversation.acknowledged.default"] = styled4("sd_cad", "Alright. Ask if you want to talk more.", "Understood. We'll leave it there.", "Alright.", "Alright. I'm here if you want to talk more."),
        -- Greetings unified into PsychopatzCore actor.opening.lead (no split system).

        -- Dataset & Question pools
        ["question.backstory.ambiguous"] = single("sd_qba", "Which part of my past do you mean?"),
        ["question.backstory.follow_up.location"] = single("sd_qbfl", "I remember that part of my life, but I don't have more detail about where it was."),
        ["question.backstory.follow_up.miss"] = {
            { id = "sd_qbfm_sad", when = { feeling = "sad" }, lines = { "Every single day. Hard not to ache for what we had." } },
            { id = "sd_qbfm_gui", when = { feeling = "guilty" }, lines = { "Yeah... and I keep wondering what I should have done differently." } },
            { id = "sd_qbfm_pos", when = { feelingFamily = "positive" }, lines = { "Sure do. Good memories are worth holding onto out here." } },
            { id = "sd_qbfm", tier = "fallback", lines = { "Sometimes. I still think about that part of my life." } },
        },
        ["question.backstory.refusal"] = {
            { id = "sd_qbr_ang", when = { feeling = "angry" }, lines = { "Drop it. My past isn't up for interrogation." } },
            { id = "sd_qbr_sad", when = { feeling = "sad" }, lines = { "Please, not today. Some memories still cut too deep." } },
            { id = "sd_qbr_sus", when = { feeling = "suspicious" }, lines = { "Why are you digging into my past? I'm not sharing." } },
            { id = "sd_qbr", tier = "fallback", lines = { "I'm not ready to talk about that yet." } },
        },
        ["question.backstory.suspected"] = single("sd_qbs", "I think it was %1, but I could be mistaken."),
        ["question.knowledge_and_bite.responses"] = single("sd_qkb", "I know about %s."),
        ["question.whats_up.busy"] = styled4("sd_qwub", "I'm keeping busy and trying to stay useful.", "Keeping busy. Don't distract me.", "Keeping busy.", "I'm keeping busy and trying to stay useful. Always something to do."),
        ["question.whats_up.default"] = styled4("sd_qwud", "Not much. Just trying to keep things together.", "Nothing worth discussing. Stay alert.", "Just getting by.", "Not much. Just trying to keep things together. Good to see you, though."),
        ["question.whats_up.default_alt"] = styled4("sd_qwua", "Same as ever. Staying alive and watching the road.", "Staying alive. Keep your eyes open.", "Staying alive.", "Same as ever. Staying alive and watching the road. What about you?"),
        ["question.whats_up.traveling"] = styled4("sd_qwut", "I'm keeping moving and watching what's ahead.", "Keeping moving. Don't slow me down.", "Keeping moving.", "I'm keeping moving and watching what's ahead. Come along if you want."),
        ["question.whats_up.weather"] = styled4("sd_qwuw", "The weather's the main thing on my mind right now.", "Watching the weather. Stay focused.", "Watching the weather.", "The weather's the main thing on my mind right now. How are you holding up?"),
        ["response_pool.question.identity"] = topicMap("sd_rpi", {
            question_identity_dataset_stranger_alt_1 = "I keep my name to myself until I know someone better. What should I call you?",
            question_identity_dataset_stranger_alt_2 = "Tell me who you are first, then we can trade names.",
            question_identity_dataset_wary_alt_1 = "I don't trust you enough to share my name. Who are you, really?",
            question_identity_dataset_wary_alt_2 = "After that lie, I'm not telling you my name. Tell me the truth about yours.",
            default = "Let's get to know each other first. What do people call you?",
        }, "default", {
            { id = "sd_rpi_sus", when = { feeling = "suspicious" }, lines = { "Names cost trust out here. Tell me yours first." } },
            { id = "sd_rpi_ann", when = { feeling = "annoyed" }, lines = { "You don't need my name right now. What do you want?" } },
            { id = "sd_rpi_pos", when = { feelingFamily = "positive" }, lines = { "Fair question - tell me what people call you and we'll go from there." } },
        }),

        -- Corpse, Leader Loss, Identity & Farewell
        ["corpse.reaction.default"] = {
            { id = "sd_crd_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "God... stay close to me, {listener.vocative}. Nobody should end up like this.", "Don't look too long, {listener.vocative}. Let's keep moving." } },
            { id = "sd_crd_sad", when = { feeling = "sad" }, lines = { "God... another good soul gone. I'm so tired of burying people.", "They didn't make it... we shouldn't just forget who they were." } },
            { id = "sd_crd_afr", when = { feeling = "afraid" }, lines = { "That could be us next... check the corners, let's get out of here.", "Still fresh... whatever killed them might still be close." } },
            { id = "sd_crd_dis", when = { feeling = "disgust" }, lines = { "Ugh, turn away - the smell alone is turning my stomach.", "What a mess. Grab what's clean and let's move." } },
            { id = "sd_crd_gui", when = { feeling = "guilty" }, lines = { "If we'd gotten here sooner... damn it, I hate seeing this.", "Should have been watching closer. Rest easy." } },
            { id = "sd_crd_ang", when = { feeling = "angry" }, lines = { "Damn this whole county. Another person wasted for nothing.", "Makes my blood boil seeing another survivor left in the dirt." } },
            { id = "sd_crd_warm", when = { stance = "positive" }, lines = { "Poor soul... someone died here and we shouldn't forget that.", "Hate seeing another survivor go down out here. Rest easy." } },
            { id = "sd_crd_neg", when = { stance = "negative" }, lines = { "Another body on the road. Check their pack and keep eyes up.", "Dead don't care about prayers. Stay sharp and move." } },
            { id = "sd_crd", tier = "fallback", lines = { "Someone died here. We should remember that.", "Rough way to end up. Watch our corners." } },
        },
        ["corpse.reaction.revenge"] = {
            { id = "sd_crr_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Whoever did this to one of ours isn't walking away alive.", "I swear on my life, whoever caused this is going to pay." } },
            { id = "sd_crr_ang", when = { feeling = "angry" }, lines = { "I'm hunting whoever did this down myself. They're dead.", "No mercy for the bastards who pulled this - none." } },
            { id = "sd_crr_sad", when = { feeling = "sad" }, lines = { "They didn't deserve to go out like this... we'll make it right.", "I won't let their death mean nothing. We'll answer this." } },
            { id = "sd_crr_gui", when = { feeling = "guilty" }, lines = { "I should have stopped this. I swear I'll finish what they started." } },
            { id = "sd_crr_afr", when = { feeling = "afraid" }, lines = { "They hit us hard... we need to hit back before they finish the job." } },
            { id = "sd_crr_warm", when = { stance = "positive" }, lines = { "We don't let something like this go unanswered. Remember their face.", "They didn't deserve this - we'll make sure it gets answered." } },
            { id = "sd_crr_neg", when = { stance = "negative" }, lines = { "Blood buys blood out here. Whoever did this is already dead.", "Mark who pulled this - next time we shoot first." } },
            { id = "sd_crr", tier = "fallback", lines = { "Someone's going to answer for this.", "This won't go unanswered." } },
        },
        ["leader_loss.close"] = {
            { id = "sd_llc_sad", when = { feeling = "sad" }, lines = { "I can't believe they're gone... hold the group together, please." } },
            { id = "sd_llc_ang", when = { feeling = "angry" }, lines = { "We lost one of our own and we're not falling apart over it." } },
            { id = "sd_llc_afr", when = { feeling = "afraid" }, lines = { "They kept us safe... stay close, we can't split up now." } },
            { id = "sd_llc", tier = "fallback", lines = { "We lost someone close to us. We need to stay together." } },
        },
        ["leader_loss.colonist"] = {
            { id = "sd_llco_sad", when = { feeling = "sad" }, lines = { "Hard losing the one who held camp together. We honor them by staying solid." } },
            { id = "sd_llco_afr", when = { feeling = "afraid" }, lines = { "Our leader's down... stick together or this camp won't last a week." } },
            { id = "sd_llco", tier = "fallback", lines = { "Our leader's gone. We keep the group together." } },
        },
        ["leader_loss.default"] = {
            { id = "sd_lld_sad", when = { feeling = "sad" }, lines = { "Rough blow losing our leader... we still have to figure out our next move." } },
            { id = "sd_lld_afr", when = { feeling = "afraid" }, lines = { "Who's calling shots now? We need a plan before things unravel." } },
            { id = "sd_lld", tier = "fallback", lines = { "We lost our leader. We need to decide what comes next." } },
        },
        ["leader_loss.devoted"] = {
            { id = "sd_lldv_sad", when = { feeling = "sad" }, lines = { "Nobody can replace them... all we can do is carry on together." } },
            { id = "sd_lldv_gui", when = { feeling = "guilty" }, lines = { "We should have kept them safe. We can't let their work fall apart." } },
            { id = "sd_lldv", tier = "fallback", lines = { "We lost someone important. We need to stay together." } },
        },
        ["leader_loss.dissent"] = {
            { id = "sd_llds_ang", when = { feeling = "angry" }, lines = { "Finally out from under their thumb. We run things our way now." } },
            { id = "sd_llds_sus", when = { feeling = "suspicious" }, lines = { "Old boss is gone - watch closely who tries to grab the reins next." } },
            { id = "sd_llds", tier = "fallback", lines = { "The old order's gone. What happens next is up to us." } },
        },
        ["leader_loss.distant"] = {
            { id = "sd_lldi_afr", when = { feeling = "afraid" }, lines = { "Leader's gone and nobody's stepped up yet. We need order fast." } },
            { id = "sd_lldi_ann", when = { feeling = "annoyed" }, lines = { "Someone better step up soon before we waste the whole day arguing." } },
            { id = "sd_lldi", tier = "fallback", lines = { "The leader's gone. Someone needs to decide what comes next." } },
        },
        ["identity.exchange.responses"] = feel3("sd_ier", "That's a rude way to answer.", "Hey now - no need to snap, I was just asking.", "Watch your mouth. I asked a simple question."),
        ["social.reaction.default"] = feel3("sd_srd", "I hear you.", "Got it - good talking with you.", "Yeah, I heard you. Move on."),
        ["social.reaction.responses"] = feel3("sd_srr", "I appreciate you saying that. We're all under pressure.", "Means a lot hearing that right now. Thank you.", "Fine. Just keep your head straight out here."),

        -- Medical distress unified into Needs/health_and_knox.lua (semantic.medical.distress*).

        -- Navigation & Apologies
        ["navigation.camp"] = styled4("sd_nc", "Where should we set up?", "Where do you want to risk it?", "Where?", "Where should we set up camp?"),
        ["navigation.camp_empty"] = styled4("sd_nce", "I don't see a good place to set up here.", "Nowhere safe to set up here.", "No good place here.", "I don't see a safe place to set up here."),
        ["navigation.default"] = styled4("sd_nd", "Alright. What would you like to discuss?", "Alright. What now?", "What is it?", "Sure. What would you like to discuss?"),
        ["navigation.orders"] = styled4("sd_no", "Alright. What do you need?", "Alright. What is it?", "What do you need?", "Sure. What do you need?"),
        ["navigation.subject_change"] = styled4("sd_nsc", "Alright. What did you want to talk about?", "Alright. What is it?", "What else?", "Sure. What did you want to talk about?"),
        ["social.apology.default"] = styled4("sd_sad", "What are you apologizing for?", "Why are you saying sorry now?", "For what?", "Hey, no need to apologize - what's this about?"),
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
        ["emote.reply.clap"] = topicMap("sd_er_clp", { warm = "You're too kind.", default = "Thanks." }, "default", {
            { id = "sd_er_clp_prd", when = { feeling = "proud" }, lines = { "Glad somebody noticed - earned that one." } },
            { id = "sd_er_clp_pos", when = { feelingFamily = "positive" }, lines = { "Appreciate the applause, really." } },
            { id = "sd_er_clp_avr", when = { feelingFamily = "aversive" }, lines = { "Save the clapping. We've got work to do." } },
        }),
        ["emote.reply.default"] = feel3("sd_er_def", "I hear you.", "Right back at you.", "Yeah, got it."),
        ["emote.reply.insult"] = topicMap("sd_er_ins", { warm = "You're lucky I know you.", default = "Keep it respectful." }, "default", {
            { id = "sd_er_ins_ang", when = { feeling = "angry" }, lines = { "Try that gesture again and see what happens." } },
            { id = "sd_er_ins_dis", when = { feeling = "disgust" }, lines = { "Real classy. Don't waste my time." } },
            { id = "sd_er_ins_pos", when = { feelingFamily = "positive" }, lines = { "Easy there - I'm gonna pretend that was a joke." } },
        }),
        ["emote.reply.salute"] = topicMap("sd_er_sal", { warm = "Always. Stay safe out there.", default = "Stay sharp." }, "default", {
            { id = "sd_er_sal_prd", when = { feeling = "proud" }, lines = { "Right back at you. Standing tall." } },
            { id = "sd_er_sal_pos", when = { feelingFamily = "positive" }, lines = { "Respect. Glad you're on our side." } },
            { id = "sd_er_sal_avr", when = { feelingFamily = "aversive" }, lines = { "Skip the ceremony and watch the road." } },
        }),
        ["emote.reply.thankyou"] = topicMap("sd_er_thx", { warm = "Anytime. We look after our own.", default = "You're welcome." }, "default", {
            { id = "sd_er_thx_grt", when = { feeling = "grateful" }, lines = { "No, thank you - we're in this together." } },
            { id = "sd_er_thx_pos", when = { feelingFamily = "positive" }, lines = { "Happy to help anytime." } },
            { id = "sd_er_thx_avr", when = { feelingFamily = "aversive" }, lines = { "Yeah, sure. Just pull your weight." } },
        }),
        ["emote.reply.thumbsdown"] = feel3("sd_er_tdn", "Got the message. Tell me what's wrong.", "Not thrilled with that? Talk to me, we'll sort it.", "Don't like it? Say it to my face."),
        ["emote.reply.thumbsup"] = topicMap("sd_er_tup", { warm = "That's the spirit.", default = "Good." }, "default", {
            { id = "sd_er_tup_pos", when = { feelingFamily = "positive" }, lines = { "Love to see it. Keep it rolling." } },
            { id = "sd_er_tup_avr", when = { feelingFamily = "aversive" }, lines = { "Fine. Stay focused." } },
        }),
        ["emote.reply.thumbsup.active"] = feel3("sd_er_tupa", "Good. Let's keep moving on this.", "Solid - we're making real headway now.", "Yeah, yeah. Keep moving."),
        ["emote.reply.wavebye"] = topicMap("sd_er_wby", { warm = "Goodbye. Come back in one piece.", default = "Take care." }, "default", {
            { id = "sd_er_wby_pos", when = { feelingFamily = "positive" }, lines = { "See you soon - stay safe out there." } },
            { id = "sd_er_wby_sad", when = { feeling = "sad" }, lines = { "Don't be gone too long... watch yourself." } },
            { id = "sd_er_wby_avr", when = { feelingFamily = "aversive" }, lines = { "Yeah. Later." } },
        }),
        ["emote.reply.wavehi"] = topicMap("sd_er_whi", { terse = "There you are.", warm = "Hey again. Good to see a friendly face.", default = "Hey." }, "default", {
            { id = "sd_er_whi_pos", when = { feelingFamily = "positive" }, lines = { "Hey! Always glad to spot you." } },
            { id = "sd_er_whi_flt", when = { feeling = "flirty" }, lines = { "Well hey there. Wasn't expecting a sight for sore eyes." } },
            { id = "sd_er_whi_avr", when = { feelingFamily = "aversive" }, lines = { "What do you want?" } },
        }),

        -- Interactions & Scene Prompts
        ["interaction.argument.deescalate"] = styled4("sd_iad", "Easy. We don't need to make this worse.", "Fine. Just lower your voice.", "Easy.", "Calm down. This isn't helping either of us."),
        ["interaction.argument.retaliate"] = styled4("sd_iar", "You're really testing me right now.", "Say that again and see how far it gets you.", "Keep talking.", "You're pushing this too far."),
        ["interaction.context.clarify"] = feel3("sd_icc", "What are you referring to?", "Wait, which part do you mean? Catch me up.", "What are you even talking about?"),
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
            bond_terse = "%s, got it.",
            bond_warm = "%s, alright. I hear you.",
            guarded = "Understood. We'll leave it there.",
            terse = "Alright.",
            warm = "Alright. I hear you.",
            default = "Alright. Understood.",
        }, "default", {
            { id = "sd_sack_pos", when = { feelingFamily = "positive" }, lines = { "Loud and clear - appreciate you letting me know." } },
            { id = "sd_sack_avr", when = { feelingFamily = "aversive" }, lines = { "Fine. Message received." } },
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
        }, "default", {
            { id = "sd_sof_grt", when = { feeling = "grateful" }, lines = { "You're too generous - seriously, thank you." } },
            { id = "sd_sof_pos", when = { feelingFamily = "positive" }, lines = { "That's really good of you. I won't forget it." } },
            { id = "sd_sof_avr", when = { feelingFamily = "aversive" }, lines = { "Keep it. I'll manage on my own." } },
        }),
        ["social.parley.ceasefire"] = {
            { id = "sd_pcf_afr", when = { feeling = "afraid" }, lines = { "Hold fire! Please, stop shooting - let's talk this out!" } },
            { id = "sd_pcf_ang", when = { feeling = "angry" }, lines = { "Hold your fire before we both end up dead for nothing." } },
            { id = "sd_pcf_sus", when = { feeling = "suspicious" }, lines = { "Lower your guns first. Then we talk ceasefire." } },
            { id = "sd_pcf_forth", when = { traits = { "Forthcoming" } }, lines = { "I'm done trading shots. Let's call a ceasefire and talk straight." } },
            { id = "sd_pcf_with", when = { traits = { "Withdrawn" } }, lines = { "Stop shooting. Back off and we're done." } },
            { id = "sd_pcf_def", tier = "fallback", lines = { "Let's call a ceasefire." } },
        },
        ["social.parley.ceasefire.accepted"] = {
            { id = "sd_pcfa_sus", when = { feeling = "suspicious" }, lines = { "Standing down - but my finger stays near the guard." } },
            { id = "sd_pcfa_pos", when = { feelingFamily = "positive" }, lines = { "Good call. Lowering weapons - glad we kept our heads." } },
            { id = "sd_pcfa", tier = "fallback", lines = { "Fine. Stand down." } },
        },
        ["social.parley.ceasefire.already_peaceful"] = {
            { id = "sd_pcfp_ann", when = { feeling = "annoyed" }, lines = { "Nobody's shooting. Relax." } },
            { id = "sd_pcfp_pos", when = { feelingFamily = "positive" }, lines = { "We're already on good terms here - no fighting." } },
            { id = "sd_pcfp", tier = "fallback", lines = { "We aren't fighting." } },
        },
        ["social.profanity"] = feel3("sd_sprof", "Watch your language.", "Easy with the language - we're on the same side.", "Clean up your mouth before I lose my patience."),
        ["social.threat_boundary"] = styled4("sd_stb", "Step back or we have a problem.", "Back away. Now.", "Back off.", "Please, don't do this. Step back."),

        -- Legacy non-semantic tool_reply.* IDs preserved verbatim
        ["tool_reply.accepted_generic"] = feel3("sd_tr_ag", "I hear you.", "Got it - thanks for telling me.", "Heard you. Leave it at that."),
        ["tool_reply.admire"] = feel3("sd_tr_adm", "I appreciate that more than you know.", "Hearing that from you really lifts my spirits.", "Save the flattery. Actions matter more."),
        ["tool_reply.apology"] = feel3("sd_tr_apo", "Alright. Let's move on.", "Thank you for saying that - we're square.", "I heard you. Don't repeat it."),
        ["tool_reply.comfort"] = feel3("sd_tr_com", "Thanks. I needed that.", "Seriously, thank you. That takes some weight off.", "I'm fine. Just give me a minute."),
        ["tool_reply.compliment"] = feel3("sd_tr_cmp", "That's kind of you to say.", "Hey, thanks - nice hearing something good out here.", "Flattery won't get you far with me."),
        ["tool_reply.flirt"] = feel3("sd_tr_flt", "Careful. You're making me smile.", "Keep talking like that and I might actually blush.", "Not in the mood for games right now."),
        ["tool_reply.hostile"] = feel3("sd_tr_hos", "Watch your mouth.", "Whoa - easy there, what's got into you?", "Say one more word like that and we're done."),
        ["tool_reply.insult"] = feel3("sd_tr_ins", "Is that supposed to bother me?", "Come on, you're better than cheap shots.", "Keep running your mouth and see what happens."),
        ["tool_reply.orientation"] = feel3("sd_tr_ori", "That's not really how I swing.", "Flattered, truly, just not how I swing.", "Not interested. Drop it."),
        ["tool_reply.personality"] = feel3("sd_tr_per", "That's just how I'm wired.", "Guess that's just who I am - glad you don't mind.", "Don't analyze me. I am who I am."),
        ["tool_reply.praise"] = feel3("sd_tr_prs", "Just doing what had to be done.", "Appreciate it - feels good when hard work pays off.", "Didn't do it for praise."),
        ["tool_reply.relationship"] = feel3("sd_tr_rel", "We're not there yet.", "Give us a little time - we're getting closer.", "Not even close. Back off."),
        ["tool_reply.romantic"] = feel3("sd_tr_rom", "Careful. You're making me smile.", "You've got a way with words, I'll give you that.", "Wrong time for sweet talk."),
        ["tool_reply.sexual"] = feel3("sd_tr_sex", "You're bold. Can't say I dislike that.", "Steady now - you've definitely got my attention.", "Keep your hands and thoughts to yourself."),
    },
})
