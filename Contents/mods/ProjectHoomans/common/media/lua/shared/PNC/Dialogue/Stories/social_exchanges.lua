-- Consolidated thematic social, colony, conflict, travel & wellbeing stories.
-- Self-registering Lua Dialogue pack.
-- Natural English choice labels (replaces raw snake_case IDs), Forthcoming/Withdrawn
-- trait gates, pure ASCII, clamped effects & numeric aiBias.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "guarded", "withdrawn", "hostile" }

local function ch(id, label, replyId, replies, bias, effects, extra)
    local node = { id = id, label = label, aiBias = bias, replies = {} }
    for i = 1, #replies do
        local r = replies[i]
        node.replies[i] = {
            id = r.id or (replyId .. (i > 1 and ("_" .. i) or "")),
            tier = r.tier,
            when = r.when,
            lines = r.lines,
            effects = r.effects or effects,
            action = r.action,
            done = true,
        }
    end
    if extra then
        for k, v in pairs(extra) do node[k] = v end
    end
    return node
end

Stories.Define({
    id = "colony.work.status_exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "QUESTION", subject = "COLONY_WORK" },
    opening = {
        { id = "cw_open_d", tier = "fallback", lines = { "Back fence still has a loose plank and the rain barrels need checking. How are we looking on chores?" } },
    },
    choices = {
        ch("agreed", "Count me in - I'll help", "cw_ag", { { tier = "fallback", lines = { "Good. Grab a hammer and nails - we'll button it up before dark." } } }, { loyalty = 2, sociability = 1 }, { respect = 2, approval = 1 }),
        ch("checked_in", "Checked it - holding for now", "cw_ci", { { tier = "fallback", lines = { "Holding for now, just needs another pair of hands when we get a quiet hour." } } }, { caution = 1 }, { familiarity = 1 }),
        ch("deferred", "Defer until morning", "cw_df", { { tier = "fallback", lines = { "Fair enough. Leave the heavy hammering until morning so we don't draw anything." } } }, { caution = 2 }, nil),
        ch("negotiate", "Trade shifts - I haul, someone takes watch", "cw_ng", { { tier = "fallback", lines = { "I'll haul timber as long as somebody splits dusk watch with me." } } }, { materialism = 1, tactical = 1 }, { respect = 1 }),
        ch("refuse_unsafe_work", "Too loud out there right now", "cw_ru", { { tier = "fallback", lines = { "Not walking onto an open roof while shots echo two blocks away." } } }, { caution = 3 }, { respect = 1 }),
        ch("refused", "Not the time for chores", "cw_rf", { { tier = "fallback", lines = { "Not the time for chores. Keep your eyes on the yard." } } }, { aggression = 1 }, { approval = -1 }),
        ch("reluctant", "Hesitate - keep it quick", "cw_rl", { { tier = "fallback", lines = { "Alright, though my back's tight - keeping it brief and quiet." } } }, { guarded = 1 }, nil),
        ch("volunteer", "I'll knock it out right now", "cw_vl", { { tier = "fallback", lines = { "Hand me the crowbar - knocking that out so nobody pulls double duty." } } }, { loyalty = 3, bravery = 1 }, { respect = 2, approval = 2 }),
    },
})

Stories.Define({
    id = "combat.aftermath.debrief_exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "INFORM", subject = "COMBAT" },
    opening = {
        { id = "ca_open_d", tier = "fallback", lines = { "That got ugly fast. Catch any scratches or bites back there?" } },
    },
    choices = {
        ch("cleared", "Looks clear now", "ca_cl", { { tier = "fallback", lines = { "Rest of them wandered off down the alley. Keep it quiet a minute." } } }, { tactical = 1 }, { morale = 1 }),
        ch("contradicted", "Wasn't raiders - just an alarm", "ca_ct", { { tier = "fallback", lines = { "Wasn't raiders - some panicked kid tripped a burglar alarm down the block." } } }, { tactical = 1 }, { familiarity = 1 }),
        ch("corroborated", "Heard the same shots", "ca_cr", { { tier = "fallback", lines = { "Counted the same shots from the back window - still stragglers down that lane." } } }, { tactical = 2 }, { trust = 1 }),
        ch("debriefed", "All clean - catch our breath", "ca_db", { { tier = "fallback", lines = { "Nothing through the jacket, thank god. Door's wedged - check our gear." } } }, { caution = 1, loyalty = 1 }, { trust = 1, morale = 1 }),
        ch("refused", "Don't crowd me right now", "ca_rf", { { tier = "fallback", lines = { "Don't crowd me right now. Watch the window." } } }, { guarded = 2, aggression = 1 }, { approval = -1 }),
        ch("shaken", "Not bit, just rattled", "ca_sh", { { tier = "fallback", lines = { "Not bit, just rattled. Give me a second to get my hands steady." } } }, { shaken = 2 }, { approval = 1 }),
        ch("withdraw", "Talk later - bolting the door", "ca_wd", { { tier = "fallback", lines = { "Talk later. Reloading first and bolting the back door." } } }, { caution = 2 }, nil),
    },
})

Stories.Define({
    id = "social.greeting.first_contact",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "GREETING", subject = "SOCIAL" },
    opening = {
        { id = "fc_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Thank goodness, a living face! I'm not looking for trouble - what's your story?" } },
        { id = "fc_open_with", when = { traits = { "Withdrawn" } }, lines = { "Stay back a step. Don't know you, and folks out here get jumpy fast." } },
        { id = "fc_open_w", when = { socialStyle = WARM }, lines = { "Good to see a living person. Steady now, I'm not looking for a fight." } },
        { id = "fc_open_g", when = { socialStyle = GUARD }, lines = { "Stay back a step. Keep your hands where I can see them." } },
        { id = "fc_open_c", when = { topic = "contextual" }, lines = { "Quiet street to be walking alone. Scavenging or looking for someone?" } },
        { id = "fc_open_d", tier = "fallback", lines = { "Hold up a second. Still breathing - that's a good start." } },
    },
    choices = {
        ch("accepted", "Cooperate - lower weapons", "fc_ac", { { tier = "fallback", lines = { "Fair enough - lower the crowbar and come under the awning out of sight." } } }, { compassion = 2, forthcoming = 2 }, { trust = 2, familiarity = 2 }),
        ch("blocked", "Shut it down", "fc_bl", {
            { id = "fc_bl_g", when = { socialStyle = GUARD }, lines = { "Back off - not the time to talk." } },
            { id = "fc_bl_d", tier = "fallback", lines = { "Not now. Keep moving." } },
        }, { hostile = 2, aggression = 1 }, { approval = -2 }),
        ch("cautious", "Keep it cautious", "fc_ca", {
            { id = "fc_ca_c", when = { topic = "contextual" }, lines = { "Keep your eyes on the treeline down that road." } },
            { id = "fc_ca_d", tier = "fallback", lines = { "Fair enough. You mind your business, I'll mind mine." } },
        }, { caution = 2, guarded = 1 }, { familiarity = 1 }),
        ch("declined", "Decline and keep walking", "fc_dc", {
            { id = "fc_dc_g", when = { socialStyle = GUARD }, lines = { "Then we're done talking. Move along before you draw the dead." } },
            { id = "fc_dc_d", tier = "fallback", lines = { "Suit yourself. Just keep walking." } },
        }, { caution = 1, withdrawn = 2 }, nil),
        ch("end_conversation", "Pass along peacefully", "fc_ec", { { tier = "fallback", lines = { "No trouble here - letting you keep your corner." } } }, { caution = 1 }, nil),
        ch("evasive", "Stay guarded", "fc_ev", { { tier = "fallback", lines = { "Keep your secrets if you want. Just don't bring trouble my way." } } }, { guarded = 2 }, nil),
        ch("rejected", "Push them back", "fc_rj", { { tier = "fallback", lines = { "Keep walking down the shoulder. Not taking strangers inside tonight." } } }, { hostile = 2 }, { approval = -3 }),
        ch("reluctant", "Hesitate - hear them out briefly", "fc_rl", { { tier = "fallback", lines = { "Two minutes by the curb to state your piece, nothing closer." } } }, { caution = 1 }, { familiarity = 1 }),
    },
})

Stories.Define({
    id = "social.identity.personal_history",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "QUESTION", subject = "IDENTITY" },
    opening = {
        { id = "ph_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Feels good talking to someone who remembers normal life. What did you do before July?" } },
        { id = "ph_open_with", when = { traits = { "Withdrawn" } }, lines = { "Folks out here don't talk much about who they used to be. Doesn't end well." } },
        { id = "ph_open_w", when = { socialStyle = WARM }, lines = { "Feels good remembering normal life. What did you used to do around here?" } },
        { id = "ph_open_g", when = { socialStyle = GUARD }, lines = { "Careful what you share about your past out here." } },
        { id = "ph_open_d", tier = "fallback", lines = { "Hard to picture this county before July. Where were you when it fell apart?" } },
    },
    choices = {
        ch("blocked", "Shut it down", "ph_bl", {
            { id = "ph_bl_g", when = { socialStyle = GUARD }, lines = { "Save it. Eyes on the street." } },
            { id = "ph_bl_d", tier = "fallback", lines = { "Not the time for life stories." } },
        }, { hostile = 2 }, { approval = -2 }),
        ch("evasive", "Keep it vague", "ph_ev", { { tier = "fallback", lines = { "Doesn't matter what I did before. Only matters what keeps us alive today." } } }, { guarded = 2 }, nil),
        ch("guarded", "Share a little, leave names out", "ph_gd", {
            { id = "ph_gd_c", when = { topic = "contextual" }, lines = { "Too many names I don't want to say out loud. Maybe another night." } },
            { id = "ph_gd_d", tier = "fallback", lines = { "Let's say I worked with my hands and leave the rest behind." } },
        }, { withdrawn = 2, caution = 1 }, { familiarity = 1 }),
        ch("protect_source", "Keep others' names out of it", "ph_ps", { { tier = "fallback", lines = { "Not giving names for folks who didn't ask to be dragged back into this mess." } } }, { loyalty = 2, guarded = 1 }, { respect = 2 }),
        ch("refused", "Rather not dig into that", "ph_rf", {
            { id = "ph_rf_g", when = { socialStyle = GUARD }, lines = { "Drop it. My past is my own business." } },
            { id = "ph_rf_d", tier = "fallback", lines = { "I'd rather not dig into all that." } },
        }, { withdrawn = 2 }, nil),
        ch("reveal_source", "Open up about your old crew", "ph_rs", { { tier = "fallback", lines = { "Our old crew split near the rail yard - that's where I got my rig." } } }, { forthcoming = 3, friend = 2 }, { trust = 3, familiarity = 3 }),
        ch("shared", "Trade stories about normal life", "ph_sh", {
            { id = "ph_sh_w", when = { socialStyle = WARM }, lines = { "Feels good remembering we had real lives once. Appreciate you sharing." } },
            { id = "ph_sh_d", tier = "fallback", lines = { "Funny how fast a regular job turns into trivia. Good knowing a bit about you." } },
        }, { forthcoming = 2, sociability = 2, warm = 2 }, { approval = 2, familiarity = 2 }),
        ch("withdraw", "Drop it - focus on tonight", "ph_wd", { { tier = "fallback", lines = { "Enough looking back. Past won't bar tonight's windows." } } }, { caution = 1 }, nil),
    },
})

Stories.Define({
    id = "knowledge.gossip.exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "GOSSIP", subject = "WORLD_KNOWLEDGE" },
    opening = {
        { id = "kg_open_w", when = { socialStyle = WARM }, lines = { "Good catching you - heard anything useful about clear roads or supplies nearby?" } },
        { id = "kg_open_g", when = { socialStyle = GUARD }, lines = { "Lot of wild rumors flying around. Heard anything that actually checks out?" } },
        { id = "kg_open_c", when = { topic = "contextual" }, lines = { "Saw smoke rising east of the river earlier. Heard anything?" } },
        { id = "kg_open_d", tier = "fallback", lines = { "Heard any word from down the road? Trying to piece together what's still standing." } },
    },
    choices = {
        ch("blocked", "Shut down the rumor mill", "kg_bl", {
            { id = "kg_bl_g", when = { socialStyle = GUARD }, lines = { "Save the chatter. Watch the street." } },
            { id = "kg_bl_d", tier = "fallback", lines = { "Not the time for rumors - keep your head down." } },
        }, { hostile = 2 }, { approval = -1 }),
        ch("contradicted", "That doesn't match what I saw", "kg_ct", { { tier = "fallback", lines = { "No, that doesn't square with what happened. Somebody fed you a bad steer." } } }, { tactical = 1 }, { respect = 1 }),
        ch("corroborated", "Confirm it firsthand", "kg_cr", {
            { id = "kg_cr_l", when = { requiresTokens = { "slot.location" } }, lines = { "Tracks with what I witnessed near {slot.location}. Same signs, same direction." } },
            { id = "kg_cr_d", tier = "fallback", lines = { "Both reports line up - we know it's real." } },
        }, { forthcoming = 2, tactical = 1 }, { trust = 2, familiarity = 1 }),
        ch("known", "Already saw that spot", "kg_kn", {
            { id = "kg_kn_l", when = { requiresTokens = { "slot.location" } }, lines = { "Saw that myself - {slot.location} is choked up. Steer clear." } },
            { id = "kg_kn_w", when = { socialStyle = WARM }, lines = { "Word is solid on that. Worth keeping in your pocket." } },
            { id = "kg_kn_d", tier = "fallback", lines = { "Yeah, saw fresh tracks and open shutters yesterday." } },
        }, { sociability = 1 }, { familiarity = 2 }),
        ch("protect_source", "Keep the source anonymous", "kg_ps", { { tier = "fallback", lines = { "Take the warning, skip asking for names." } } }, { loyalty = 2, guarded = 1 }, { respect = 1 }),
        ch("refused", "I don't trade in gossip", "kg_rf", {
            { id = "kg_rf_g", when = { socialStyle = GUARD }, lines = { "Keep me out of it. Word gets around, so does trouble." } },
            { id = "kg_rf_d", tier = "fallback", lines = { "Ask somebody else." } },
        }, { withdrawn = 2 }, nil),
        ch("reveal_source", "Tell them you saw it yourself", "kg_rs", { { tier = "fallback", lines = { "I trust you enough to say it straight: spotted it myself past dusk." } } }, { forthcoming = 2, friend = 2 }, { trust = 2, approval = 1 }),
        ch("uncertain", "Treat it as an unverified rumor", "kg_un", {
            { id = "kg_un_c", when = { topic = "contextual" }, lines = { "Could be true, could be shadows. Treat it like a rumor till you see it." } },
            { id = "kg_un_d", tier = "fallback", lines = { "Heard folks talking, nobody I'd bet my boots on." } },
        }, { caution = 2 }, { respect = 1 }),
    },
})

Stories.Define({
    id = "social.conflict.mediate_exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "SUGGEST", subject = "CONFLICT" },
    opening = {
        { id = "cm_open_d", tier = "fallback", lines = { "Everyone's snapping over the watch schedule and the pantry. Need to sort this out before someone walks." } },
    },
    choices = {
        ch("acknowledged", "Hear both sides out", "cm_ac", { { tier = "fallback", lines = { "Nobody's trying to shortchange anyone - just need clearer rules." } } }, { compassion = 1, sociability = 1 }, { approval = 1 }),
        ch("apologize", "Own it and apologize", "cm_ap", { { tier = "fallback", lines = { "You're right - snapped too hard over the rations. That one's on me." } } }, { forgiveness = 3, compassion = 1 }, { approval = 3, trust = 2 }),
        ch("challenge", "Push back hard", "cm_ch", { { tier = "fallback", lines = { "Say that again to my face if you think I'm cutting corners." } } }, { aggression = 3, hostile = 2 }, { approval = -4, morale = -2 }),
        ch("defend", "Defend yourself calmly", "cm_df", { { tier = "fallback", lines = { "Hold on - didn't pocket anything. Somebody moved the crates before dawn watch." } } }, { guarded = 1 }, { respect = 1 }),
        ch("deferred", "Cool off and revisit later", "cm_dr", { { tier = "fallback", lines = { "Cool off and talk after everyone's had water and rest." } } }, { caution = 2 }, nil),
        ch("mediate", "Reset the watch shifts fairly", "cm_md", { { tier = "fallback", lines = { "Both sides have a point - put the ledger out and reset shifts fair." } } }, { tactical = 2, compassion = 2 }, { respect = 3, morale = 2 }),
        ch("reconciled", "Call it even and split watch", "cm_rc", { { tier = "fallback", lines = { "We're all tired and short on sleep. Split watch evenly and drop it." } } }, { forgiveness = 2, loyalty = 2 }, { approval = 3, morale = 2 }),
        ch("strained", "Walk away frustrated", "cm_st", { { tier = "fallback", lines = { "Forget it. No point talking when nobody's listening." } } }, { rival = 2, withdrawn = 1 }, { approval = -2, morale = -1 }),
    },
})

Stories.Define({
    id = "travel.excursion.plan_exchange",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "SUGGEST", subject = "TRAVEL" },
    opening = {
        { id = "tx_open_d", tier = "fallback", lines = { "Running low on canned goods and spare batteries. Think we can make a quick supply run?" } },
    },
    choices = {
        ch("agreed", "Pack light and go", "tx_ag", { { tier = "fallback", lines = { "Pack light, crowbar handy, stick to the side streets." } } }, { bravery = 2, materialism = 1 }, { respect = 1 }),
        ch("assessed", "Scout says a few stragglers", "tx_as", { { tier = "fallback", lines = { "Roads looked quiet earlier, though always a few near the gas station." } } }, { tactical = 2 }, { respect = 1 }),
        ch("deferred", "Wait for first light", "tx_df", { { tier = "fallback", lines = { "Better to wait for first light. Fog's too thick on the highway." } } }, { caution = 2 }, nil),
        ch("postpone", "Hold until the storm breaks", "tx_po", { { tier = "fallback", lines = { "Hold off until visibility clears." } } }, { caution = 2 }, nil),
        ch("refused", "Stay put - not safe", "tx_rf", { { tier = "fallback", lines = { "No sense going out right now. Stay put till it's safe." } } }, { caution = 3 }, nil),
        ch("reluctant", "Not thrilled, but I'll tag along", "tx_rl", { { tier = "fallback", lines = { "Don't love the odds, though I'll tag along carefully." } } }, { guarded = 1 }, { familiarity = 1 }),
        ch("request_escort", "Only with a second gun", "tx_re", { { tier = "fallback", lines = { "I'll run that stretch only if we bring a second gun for cover." } } }, { tactical = 2, caution = 1 }, { respect = 1 }),
        ch("reroute", "Take the west service alley", "tx_rr", { { tier = "fallback", lines = { "Service alley west avoids the ambush stretch completely." } } }, { tactical = 3 }, { respect = 2 }),
    },
})

Stories.Define({
    id = "wellbeing.needs.checkin",
    owner = "ProjectHoomans",
    maxDepth = 3,
    trigger = { intent = "QUESTION", subject = "WELLBEING" },
    opening = {
        { id = "wn_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Glad you're still on your feet. Need anything while it's quiet?" } },
        { id = "wn_open_with", when = { traits = { "Withdrawn" } }, lines = { "You look half-spent. Don't tell me you're fine if you're running on empty." } },
        { id = "wn_open_w", when = { socialStyle = WARM }, lines = { "Need anything while we've got a quiet moment?" } },
        { id = "wn_open_g", when = { socialStyle = GUARD }, lines = { "Don't hide it if you're running on empty." } },
        { id = "wn_open_c", when = { topic = "contextual" }, lines = { "With water pressure gone and nights turning cold, how are you keeping up?" } },
        { id = "wn_open_d", tier = "fallback", lines = { "You holding up alright? Looks like a rough stretch." } },
    },
    choices = {
        ch("accept_treatment", "Appreciate the bandage - wrap it tight", "wn_at", { { tier = "fallback", lines = { "Wrap it tight before it dirties. Appreciate clean dressing." } } }, { forthcoming = 2, compassion = 1 }, { approval = 2, trust = 2 }),
        ch("blocked", "Shut it down", "wn_bl", {
            { id = "wn_bl_g", when = { socialStyle = GUARD }, lines = { "Leave it. Bigger problems in front of me." } },
            { id = "wn_bl_d", tier = "fallback", lines = { "Can't do this right now - eyes up." } },
        }, { hostile = 2 }, { approval = -2 }),
        ch("declined", "I'm fine - worry about yourself", "wn_dc", {
            { id = "wn_dc_g", when = { socialStyle = GUARD }, lines = { "Don't fuss over me. I handle my own business." } },
            { id = "wn_dc_d", tier = "fallback", lines = { "I'm fine. Worry about your own pack." } },
        }, { withdrawn = 2 }, nil),
        ch("deferred", "Sort it out once we're inside", "wn_df", {
            { id = "wn_df_c", when = { topic = "contextual" }, lines = { "I'll manage till dusk - just need a quiet roof." } },
            { id = "wn_df_d", tier = "fallback", lines = { "Get somewhere with four walls first, then sort what's short." } },
        }, { caution = 1 }, nil),
        ch("dismissed", "Quit fussing - hands on your weapon", "wn_ds", { { tier = "fallback", lines = { "Quit fussing. Keep your hands on your weapon." } } }, { hostile = 1, aggression = 1 }, { approval = -1 }),
        ch("evasive", "Getting by well enough", "wn_ev", { { tier = "fallback", lines = { "Getting by. No sense complaining about it." } } }, { guarded = 2 }, nil),
        ch("holding_up", "Tired, sure, still ready to move", "wn_hu", { { tier = "fallback", lines = { "Tired to the bone, still standing and ready." } } }, { loyalty = 1, bravery = 1 }, { morale = 1 }),
        {
            id = "offer_supplies",
            label = "Offer to spare some supplies",
            say = "If you're short on anything, how much do you actually need?",
            aiBias = { compassion = 2, forthcoming = 2, loyalty = 1 },
            replies = {
                {
                    id = "wn_os_q",
                    tier = "fallback",
                    lines = { "Just enough to get through the next stretch - food or clean water mostly." },
                    choices = {
                        {
                            id = "promise_share",
                            label = "Promise to split what you have",
                            say = "I'll see what I can spare next time we stop.",
                            aiBias = { compassion = 2, loyalty = 1 },
                            replies = {
                                {
                                    id = "wn_os_p",
                                    tier = "fallback",
                                    lines = { "Appreciate that. Count me in - deal?" },
                                    choices = {
                                        {
                                            id = "confirm_share",
                                            label = "Confirm the deal",
                                            say = "Deal. We look out for each other.",
                                            replies = {
                                                { id = "wn_os_ac", tier = "fallback", lines = { "Thanks - won't forget it." }, effects = { trust = 2, approval = 2, morale = 1 }, done = true },
                                            },
                                        },
                                        {
                                            id = "cancel_share",
                                            label = "Hold off for now",
                                            say = "Actually, hold on - let me check my pack first.",
                                            replies = {
                                                { id = "wn_os_ca", tier = "fallback", lines = { "Fair enough. Let me know once you've counted." }, effects = { respect = 1 }, done = true },
                                            },
                                        },
                                    },
                                },
                            },
                        },
                        {
                            id = "cant_spare",
                            label = "Can't spare any right now",
                            say = "Sorry - my pack's running just as thin.",
                            aiBias = { caution = 1, withdrawn = 1 },
                            replies = {
                                { id = "wn_os_no", tier = "fallback", lines = { "Understood. Tough stretch all around." }, done = true },
                            },
                        },
                    },
                },
            },
        },
        ch("refuse_treatment", "Save the roll for someone bleeding out", "wn_rt", { { tier = "fallback", lines = { "Keep your roll for someone bleeding out - I'll stitch myself later." } } }, { bravery = 1, withdrawn = 1 }, { respect = 1 }),
    },
})
