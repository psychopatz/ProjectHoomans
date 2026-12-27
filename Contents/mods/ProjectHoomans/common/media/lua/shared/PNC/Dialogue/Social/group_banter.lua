-- Consolidated ProjectHoomans group banter, post-event radio/world banter,
-- mundane reminiscence, and shared-floor interjections.
-- Replaces 27 tiny Dialogue files (25 group_banter_*Dialogue, banter_mundaneDialogue,
-- group_floor_interjectionsDialogue). Pure ASCII, auto-priority, Kahlua2-safe.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function banterSet(topic, prefix, openLines, replyLines, chimeLines, wrapLines, extraTokens)
    local function req(base)
        if not extraTokens then return base end
        local out = {}
        if base then for i = 1, #base do out[#out + 1] = base[i] end end
        for i = 1, #extraTokens do out[#out + 1] = extraTokens[i] end
        return out
    end
    return {
        { id = prefix .. "_open",  when = { topic = topic, combatReactionRole = "open",  requiresTokens = req({ "listener.name" }) }, lines = openLines },
        { id = prefix .. "_reply", when = { topic = topic, combatReactionRole = "reply" }, lines = replyLines },
        { id = prefix .. "_chime", when = { topic = topic, combatReactionRole = "chime" }, lines = chimeLines },
        { id = prefix .. "_wrap",  when = { topic = topic, combatReactionRole = "wrap" },  lines = wrapLines },
    }
end

local groupVariants = {
    {
        id = "gb_friction_reply",
        when = { combatReactionRole = "reply_friction", requiresTokens = { "listener.name" } },
        lines = {
            "Easy for you to say, {listener.name}. Maybe pull your weight before lecturing us.",
            "Cut it out, {listener.name}. Talking nonstop won't keep the dead off our backs.",
            "Don't need a pep talk right now, {listener.name}. Watch your own flank.",
        },
    },
    {
        id = "gb_friction_defuse",
        when = { combatReactionRole = "chime_defuse" },
        lines = {
            "Hey, both of you, cool it. We're all tired - don't start snapping at each other.",
            "Take a breath. The dead are bad enough without picking fights in our own group.",
            "Enough - save that energy for the next horde.",
        },
    },
    {
        id = "gb_friction_escalate",
        when = { combatReactionRole = "chime_escalate" },
        lines = {
            "Honestly? They've got a point. Somebody had to say it.",
            "Keep bickering like that and you'll draw every walker on this street.",
        },
    },
    {
        id = "gb_feeling_sad",
        when = { feeling = "sad" },
        lines = { "Hard day to keep spirits up... glad we're still sticking together." },
    },
    {
        id = "gb_feeling_happy",
        when = { feelingFamily = "positive" },
        lines = { "Good crew to have around - makes even Knox County bearable." },
    },
    {
        id = "gb_default",
        tier = "fallback",
        lines = { "Stay close and keep your eyes open." },
    },
}

local function appendAll(dest, list)
    for i = 1, #list do dest[#dest + 1] = list[i] end
end

local TOPICS = {
    banterSet("camp_life", "gb_camp",
        {
            "Gotta admit, {listener.name}, having a spot to catch our breath beats living out of a pack.",
            "Think this camp holds if a few wanderers drift by, {listener.name}?",
            "Feels good sitting down five minutes without looking over my shoulder, {listener.name}.",
        },
        {
            "Don't get too cozy, {listener.name}, but yeah - my feet needed the break.",
            "Long as we keep noise down and watch the exits, we'll be alright.",
            "Dry spot and folks watching your back beats the road any day.",
        },
        {
            "Wake me if it's my turn on perimeter - not letting anything sneak up on us.",
            "Checked the perimeter a minute ago - quiet so far.",
            "Beats sleeping in a rusted sedan, that's for sure.",
        },
        { "Fair enough. Let's enjoy the quiet while it lasts.", "Stay rested - we'll need the energy later." }
    ),
    banterSet("night_watch", "gb_night",
        {
            "Gets dark fast out here, {listener.name}. Every shadow looks like a walker.",
            "Quiet night so far, {listener.name}... almost too quiet.",
            "Keep your flashlight low, {listener.name} - light carries in the dark.",
        },
        {
            "Yeah, my eyes keep playing tricks too. Better safe than sorry.",
            "I'll take quiet over a horde any night, {listener.name}.",
            "Listening is half the job after sundown anyway.",
        },
        { "I'm wide awake - anything steps close, I'll call it out.", "Just waiting for sunrise. Nights feel twice as long now." },
        { "Hang in there - morning's not far off.", "Appreciate it. Stay sharp." }
    ),
    banterSet("post_alarm", "gb_alarm",
        {
            "Ears are still ringing from that house alarm, {listener.name}. Thought half the block was coming.",
            "Got lucky with that alarm, {listener.name}. Next door we open, check the exit first.",
        },
        { "No kidding, {listener.name}. Alarms are dinner bells out here.", "Handled it clean though - kept moving instead of freezing." },
        { "Still makes my heart jump every time one goes off. Glad it died down." },
        { "Lesson learned. Stay sharp around locked houses." }
    ),
    banterSet("post_chopper", "gb_chopper",
        {
            "Whoever flew that chopper didn't do us any favors, {listener.name}. Pulled half the county through here.",
            "Still can't believe that helicopter hovered right over us, {listener.name}.",
        },
        { "They never land to help, {listener.name} - just stir up the dead and leave.", "At least we stayed out of sight until it cleared." },
        { "Watch the side streets. Stragglers always drift in after a chopper pass." },
        { "Good call. Keep heads down and move smart." }
    ),
    banterSet("post_fight", "gb_fight",
        {
            "That last scrap got way too close, {listener.name}. Everybody in one piece?",
            "Catch your breath, {listener.name}. That took more out of us than expected.",
        },
        { "Still breathing, {listener.name}. Shaking a bit, but we put them down.", "Could've gone sideways fast if we hadn't covered each other." },
        { "Check gear and bandages while it's quiet. Never know when the next pack shows." },
        { "Yeah. Let's patch up and stay tight." }
    ),
    banterSet("road_morale", "gb_road",
        {
            "Still hanging in there, {listener.name}? Feels like we walked half of Kentucky.",
            "Hard to believe how empty these streets got, {listener.name}.",
            "Hey {listener.name} - glad we're not doing this solo.",
        },
        {
            "Still standing, {listener.name}. Stick together and we've got a shot.",
            "Eerie as hell - used to be traffic everywhere, now just wind and dead ones.",
            "Extra pair of eyes saves your skin out here.",
        },
        { "Speak for yourselves, I'm just here for the company.", "One mile at a time." },
        { "Hah - alright, keep it moving then.", "Damn right. Eyes forward." }
    ),
    banterSet("supplies_check", "gb_supplies",
        {
            "How are we holding up on food and water, {listener.name}?",
            "Keep an eye out for extra bandages and canned food next stop, {listener.name}.",
        },
        { "Enough for now, but I wouldn't turn down a clean run.", "Never hurts topping off packs while untouched shelves last." },
        { "Water bottles first, then anything with calories.", "Check tools too - weapons don't last forever." },
        { "Good plan. Keep eyes open." }
    ),
    banterSet("weather_talk", "gb_weather",
        {
            "This weather's miserable, {listener.name} - cuts visibility right down.",
            "At least the rain masks our footsteps a little, {listener.name}.",
        },
        { "Masks theirs too, though. Keep your head on a swivel.", "True - just hope nobody catches a cold in this." },
        { "Boots are soaked already. Next dry house we pass, I'm warming up.", "Weather never cared about us before, sure doesn't now." },
        { "Keep moving steady and we'll dry off soon enough." }
    ),
    banterSet("wellbeing_check", "gb_wellbeing",
        {
            "Hey {listener.name}, holding up okay? Don't push through an injury out here.",
            "Let's slow down a second, {listener.name} - somebody looks worn thin.",
        },
        { "Still standing, {listener.name}, just need a breather and clean bandages.", "Better to patch up now than limp into a horde." },
        { "I'll keep watch while anyone patches up. Take your time." },
        { "Good - nobody gets left behind if we stay smart." }
    ),
    banterSet("post_aebs_alert", "gb_aebs",
        { "Still thinking about {slot.broadcast.topic} on {slot.broadcast.channel}, {listener.name}. We should plan around it." },
        { "Yeah, {listener.name}. That {slot.broadcast.episode} warning isn't something to ignore." },
        { "Good thing we caught it early. Buys us time." },
        { "Agreed. Stay ahead of it." },
        { "slot.broadcast.topic", "slot.broadcast.channel" }
    ),
    banterSet("post_news", "gb_news",
        { "Can't shake {slot.broadcast.topic} we caught on {slot.broadcast.channel}, {listener.name}." },
        { "Hearing {slot.broadcast.episode} out loud makes it sink in how wide this is, {listener.name}." },
        { "Doesn't change what we have to do. Keep moving, watch each other's backs." },
        { "Right. One day at a time." },
        { "slot.broadcast.topic", "slot.broadcast.channel" }
    ),
    banterSet("post_military_radio", "gb_mil",
        { "What we heard on {slot.broadcast.channel} was grim, {listener.name}. Even the army's losing ground." },
        { "Better we heard {slot.broadcast.episode} ourselves, {listener.name}. No point waiting on rescue." },
        { "We've made it this long on our own. We'll keep doing it." },
        { "Damn straight. Stay sharp." },
        { "slot.broadcast.channel" }
    ),
    banterSet("post_survivor_radio", "gb_surv",
        { "Still wondering about those folks we heard on {slot.broadcast.channel}, {listener.name}." },
        { "Hope whoever sent {slot.broadcast.topic} made it somewhere safe, {listener.name}." },
        { "Good reminder we're not the last ones left." },
        { "Keep the radio handy - never know who might call in." },
        { "slot.broadcast.channel" }
    ),
    banterSet("post_settlement_radio", "gb_settle",
        { "Hearing {slot.broadcast.topic} was a good sign, {listener.name}. People are actually rebuilding." },
        { "Gives you a little hope, {listener.name}. Might be worth visiting when we're ready." },
        { "Just announce ourselves so their guards don't get twitchy." },
        { "Smart. Respect their perimeter." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_refugee_radio", "gb_refugee",
        { "Still thinking about {slot.broadcast.topic} earlier, {listener.name}. Hope they're holding on." },
        { "Me too, {listener.name}. Rough enough out here with a solid crew." },
        { "If we cross paths with them, maybe we can lend a hand." },
        { "Yeah. Keep our eyes open for them." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_trader_radio", "gb_trader_rad",
        { "Think we should try catching up with {slot.broadcast.topic} we heard earlier, {listener.name}?" },
        { "Could be worth it, {listener.name}, if we've got spare gear." },
        { "Fair exchange beats kicking down ten locked doors." },
        { "Keep it in mind on our next run." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_looter_trap", "gb_looter_trap",
        { "Can't believe those looters tried pulling {slot.broadcast.topic} on {slot.broadcast.channel}, {listener.name}." },
        { "Good thing we spotted the ambush for what it was, {listener.name}." },
        { "Hope nobody else falls for their free supplies routine." },
        { "Lesson learned. Trust our instincts." },
        { "slot.broadcast.topic", "slot.broadcast.channel" }
    ),
    banterSet("post_cannibal_radio", "gb_cannibal",
        { "Still can't get {slot.broadcast.topic} out of my head, {listener.name}. Sick world." },
        { "Don't dwell on them, {listener.name} - just stay sharp and out of sight." },
        { "Stick together and nobody touches us." },
        { "Damn right. Watch each other's backs." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_numbers_station", "gb_numbers",
        { "That {slot.broadcast.topic} on {slot.broadcast.channel} still gives me chills, {listener.name}." },
        { "Wonder if anybody's actually left decoding it, {listener.name}." },
        { "Probably just a bunker tape spinning until the generators die." },
        { "Either way, I'd rather not find out." },
        { "slot.broadcast.topic", "slot.broadcast.channel" }
    ),
    banterSet("post_pastor_radio", "gb_pastor",
        { "Wonder if {slot.broadcast.topic} is still out there preaching, {listener.name}." },
        { "Hard to say, {listener.name}. Everyone holds onto whatever keeps them going." },
        { "Hope he's got solid walls around his church." },
        { "Yeah. Prayers and barricades both help." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_radio_drama", "gb_drama",
        { "Still laughing about {slot.broadcast.topic}, {listener.name}. Glad we don't air laundry on open air." },
        { "Last thing we need is half the county listening to us argue, {listener.name}." },
        { "At least those groups are too busy fighting each other to bother us." },
        { "Let's keep our own house in order." },
        { "slot.broadcast.topic" }
    ),
    banterSet("post_entertainment", "gb_ent",
        { "Catching {slot.show.name} almost made me forget the dead for a minute, {listener.name}." },
        { "We needed that, {listener.name}. Even a short break keeps your head straight." },
        { "Hope we find a few more decent tapes along the way." },
        { "Agreed. Morale matters out here." },
        { "slot.show.name" }
    ),
    banterSet("post_home_vhs", "gb_hvhs",
        { "That {slot.broadcast.episode} tape hit harder than I expected, {listener.name}." },
        { "Reminds you what we're fighting to get back to, {listener.name}." },
        { "Just glad we're still here to remember it." },
        { "Same. Keep looking out for each other." },
        { "slot.broadcast.episode" }
    ),
    banterSet("post_skill_show", "gb_skill",
        { "Honestly, {slot.broadcast.episode} was pretty handy, {listener.name}." },
        { "Never thought I'd take survival lessons from {slot.show.name}, {listener.name}." },
        { "If it keeps gear working and stomachs full, I'll watch every tape we find." },
        { "Keep an eye out for more tapes." },
        { "slot.broadcast.episode" }
    ),
}

for i = 1, #TOPICS do
    appendAll(groupVariants, TOPICS[i])
end

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.banter.group"] = groupVariants,

        ["semantic.banter.mundane"] = {
            { id = "mun_sunset", when = { topic = "reminisce_sunset" }, lines = { "Miss sitting on the porch watching the sunset without checking for walkers." } },
            { id = "mun_comforts", when = { topic = "reminisce_comforts" }, lines = { "Funny what you miss - I'd trade half my pack for a hot shower and a cold soda." } },
            { id = "mun_music", when = { topic = "reminisce_music" }, lines = { "Every old car I pass, I half expect some late-night rock station to kick on." } },
            { id = "mun_belief_warm", when = { topic = "personal_belief", feelingFamily = "positive" }, lines = { "Still think people are worth saving, even after everything we've seen." } },
            { id = "mun_sad", when = { feeling = "sad" }, lines = { "Some nights the quiet gets way too loud out here." } },
            { id = "mun_belief_prag", when = { topic = "personal_belief" }, lines = { "Out here you make it by watching your own back first and trusting slow." } },
            { id = "mun_food", when = { topic = "mundane_food" }, lines = { "If I eat one more cold can of beans out of the tin, I might lose my mind." } },
            { id = "mun_default", tier = "fallback", lines = { "Feet are killing me - feels like we walked half of Knox County this week." } },
        },

        ["semantic.banter.mundane.followup"] = {
            { id = "munf_sunset", when = { topic = "reminisce_sunset" }, lines = { "Used to be my favorite part of the day - quiet air, orange sky, nowhere to be." } },
            { id = "munf_comforts", when = { topic = "reminisce_comforts" }, lines = { "You don't realize how much the little things kept you sane until they're gone." } },
            { id = "munf_belief_warm", when = { topic = "personal_belief", feelingFamily = "positive" }, lines = { "If we stop looking out for each other, what's the point of surviving at all?" } },
            { id = "munf_grateful", when = { feeling = "grateful" }, lines = { "Still grateful I'm not facing all this alone." } },
            { id = "munf_belief_prag", when = { topic = "personal_belief" }, lines = { "Seen too many good folks burned assuming a stranger meant well." } },
            { id = "munf_default", tier = "fallback", lines = { "Dry socks and a warm meal are worth more than gold out here." } },
        },

        ["group.interjection"] = {
            { id = "gi_angry", when = { feeling = "angry", requiresTokens = { "floor.speaker_name" } }, lines = { "Enough, {floor.speaker_name} - drop it before this turns ugly!" } },
            { id = "gi_calm", when = { interjectionKind = "calm_down", requiresTokens = { "floor.speaker_name" } }, lines = { "Easy, {floor.speaker_name} - take a breath, no need to snap." } },
            { id = "gi_back", when = { interjectionKind = "back_up", requiresTokens = { "floor.speaker_name" } }, lines = { "I'm with {floor.speaker_name} on this - give us a second." } },
            { id = "gi_concern_inj", when = { interjectionKind = "concern", injured = true, requiresTokens = { "floor.speaker_name" } }, lines = { "Hey {floor.speaker_name}, you look rough - patch up first." } },
            { id = "gi_concern", when = { interjectionKind = "concern", requiresTokens = { "floor.speaker_name" } }, lines = { "Hang in there, {floor.speaker_name} - we've got your back." } },
            { id = "gi_disagree", when = { interjectionKind = "disagree", requiresTokens = { "floor.speaker_name" } }, lines = { "Speak for yourself, {floor.speaker_name}." } },
            { id = "gi_chime", when = { interjectionKind = "chime_in", requiresTokens = { "floor.speaker_name" } }, lines = { "Yeah, what {floor.speaker_name} said." } },
            { id = "gi_default", tier = "fallback", when = { requiresTokens = { "floor.speaker_name" } }, lines = { "I hear you, {floor.speaker_name}." } },
        },
    },
})
