-- Consolidated ProjectHoomans utilities, chronology milestones, world events,
-- media broadcasts (with metadata fallbacks), level-up reactions, emote replies,
-- and earlier non-semantic world_dialogue mirrors.
-- Replaces: world_utilities, world_chronology_events, world_media_broadcast,
-- world_dialogue (minus alarm), progression_level_up, emote_replies.
-- Pure ASCII, 1993 Knox Country voice, no missing-token nils.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function r(id, role, lines, extra)
    local when = role and { combatReactionRole = role } or {}
    local hasWhen = role ~= nil
    if extra then
        for k, v in pairs(extra) do
            if k ~= "tier" and k ~= "req" then when[k] = v; hasWhen = true end
        end
    end
    if extra and extra.req then when.requiresTokens = extra.req; hasWhen = true end
    return {
        id = id,
        tier = (extra and extra.tier) or nil,
        when = hasWhen and when or nil,
        lines = lines,
    }
end

local WARM = { "warm", "friendly", "protective" }
local GUARD = { "guarded", "withdrawn", "hostile" }

local function topicMap(prefix, entries)
    local out = {}
    for k, line in pairs(entries) do
        out[#out + 1] = { id = prefix .. "_" .. k, when = { topic = k }, lines = { line } }
    end
    return out
end

local function mediaPack(list)
    local out = {}
    local function add(slug, oLine, oLineTok, oTok, rep, chime, wrap)
        if oLineTok and oTok then
            out[#out + 1] = r("em_mb_" .. slug .. "_ot", slug .. "_open", { oLineTok }, { req = oTok })
        end
        out[#out + 1] = r("em_mb_" .. slug .. "_o", slug .. "_open", { oLine })
        out[#out + 1] = r("em_mb_" .. slug .. "_r", slug .. "_reply", { rep })
        out[#out + 1] = r("em_mb_" .. slug .. "_c", slug .. "_chime", { chime })
        out[#out + 1] = r("em_mb_" .. slug .. "_w", slug .. "_wrap", { wrap })
    end
    for i = 1, #list do add(list[i][1], list[i][2], list[i][3], list[i][4], list[i][5], list[i][6], list[i][7]) end
    out[#out + 1] = { id = "em_mb_hap", when = { feeling = "happy" }, lines = { "Nice catching a clear signal on the airwaves for once." } }
    out[#out + 1] = { id = "em_mb_afr", when = { feeling = "afraid" }, lines = { "Turn the dial down low - some of these broadcasts make my skin crawl." } }
    out[#out + 1] = { id = "em_mb_def", tier = "fallback", lines = { "Still catching a signal on that broadcast." } }
    return out
end

local function lvlPack(entries)
    local out = {}
    for i = 1, #entries do
        local slug, openT, openD, rep, chime = entries[i][1], entries[i][2], entries[i][3], entries[i][4], entries[i][5]
        out[#out + 1] = r("em_lv_" .. slug .. "_ot", slug .. "_open", { openT }, { req = { "slot.skill.name" } })
        out[#out + 1] = r("em_lv_" .. slug .. "_o", slug .. "_open", { openD })
        out[#out + 1] = r("em_lv_" .. slug .. "_r", slug .. "_reply", { rep })
        out[#out + 1] = r("em_lv_" .. slug .. "_c", slug .. "_chime", { chime })
    end
    out[#out + 1] = { id = "em_lv_prd", when = { feeling = "proud" }, lines = { "Really getting sharp at this - hard work is paying off!" } }
    out[#out + 1] = { id = "em_lv_hap", when = { feeling = "happy" }, lines = { "Hey, I'm actually getting the hang of this!" } }
    out[#out + 1] = r("em_lv_def_t", nil, { "Getting better at {slot.skill.name} every day." }, { req = { "slot.skill.name" }, tier = "fallback" })
    out[#out + 1] = { id = "em_lv_def", tier = "fallback", lines = { "Feels like I'm getting sharper every day." } }
    return out
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.world.utility.outage"] = { feelingPolicy = "contextual" },
        ["semantic.world.object.notice"] = { feelingPolicy = "contextual" },
        ["semantic.world.chronology.milestone"] = { feelingPolicy = "contextual" },
        ["semantic.world.event.food_crisis"] = { feelingPolicy = "contextual" },
        ["semantic.world.event.raider_surge"] = { feelingPolicy = "contextual" },
        ["semantic.world.event.surplus"] = { feelingPolicy = "contextual" },
        ["semantic.world.media.broadcast"] = { feelingPolicy = "contextual" },
        ["semantic.progression.level_up"] = { feelingPolicy = "contextual" },
        ["chronology.milestone.react"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.world.utility.outage"] = {
            r("em_ut_po_fam", "power_shutoff_open", { "Lights just died for good, {listener.vocative}... stay close till I grab a flashlight." }, { bondClass = { "family", "lover" }, isEstranged = false }),
            r("em_ut_po", "power_shutoff_open", { "Grid's finally gone... hear that silence? No more power." }),
            r("em_ut_pr", "power_shutoff_reply", { "Need a generator, fuel cans, and batteries from here on." }),
            r("em_ut_pc", "power_shutoff_chime", { "Fridges are going to thaw fast - cook or eat what's fresh while we can." }),
            r("em_ut_wo_fam", "water_shutoff_open", { "Taps just spat dry, {listener.vocative}. Fill every pot before the pipes drain." }, { bondClass = { "family", "lover" }, isEstranged = false }),
            r("em_ut_wo", "water_shutoff_open", { "Taps just sputtered dry. Water pressure's dead." }),
            r("em_ut_wr", "water_shutoff_reply", { "Time to build rain barrels and boil every drop." }),
            r("em_ut_wc", "water_shutoff_chime", { "Grab every pot, bucket, and empty bottle we find." }),
            { id = "em_ut_afr", when = { feeling = "afraid" }, lines = { "Lights and taps both gone... we're really on our own out here now." } },
            { id = "em_ut_sad", when = { feeling = "sad" }, lines = { "There goes the last trace of normal life. Quiet as a grave." } },
            { id = "em_ut_def", tier = "fallback", lines = { "Utilities are dead - the old world just turned off its last switch." } },
        },
        ["semantic.world.object.notice"] = {
            r("em_ob_ro", "tv_reminisce_open", { "Weird seeing a TV sitting there like the world didn't end." }),
            r("em_ob_rr", "tv_reminisce_reply", { "Feels like a lifetime ago." }),
            r("em_ob_po", "tv_power_out_open", { "Just dead glass now without power." }),
            r("em_ob_pr", "tv_power_out_reply", { "Nothing left on the air anyway." }),
            { id = "em_ob_sad", when = { feeling = "sad" }, lines = { "Hurts a little looking at things from before July." } },
            { id = "em_ob_hap", when = { feeling = "happy" }, lines = { "Wild seeing little pieces of the old world still standing." } },
            { id = "em_ob_def", tier = "fallback", lines = { "Strange reminder of how things used to be." } },
        },

        ["semantic.world.chronology.milestone"] = {
            r("em_ch_fw_kin", nil, { "Made it through our first full week together, {listener.vocative}. Thank god you're still breathing." }, { milestoneStage = "first_week", bondClass = { "family", "lover" }, isEstranged = false }),
            r("em_ch_fw_w", nil, { "Made it through the first week together, {listener.name} - glad you're still here." }, { milestoneStage = "first_week", socialStyle = WARM }),
            r("em_ch_fw_g", nil, { "One week down. Don't get comfortable." }, { milestoneStage = "first_week", socialStyle = GUARD }),
            r("em_ch_fw_d", nil, { "A full week since this started, and we're still standing." }, { milestoneStage = "first_week" }),
            r("em_ch_fm_kin", nil, { "Thirty days out here and we haven't lost each other, {listener.vocative}. That means everything." }, { milestoneStage = "first_month", bondClass = { "family", "lover" }, isEstranged = false }),
            r("em_ch_fm_w", nil, { "A whole month out here - we've come a long way." }, { milestoneStage = "first_month", socialStyle = WARM }),
            r("em_ch_fm_g", nil, { "A month in and the roads haven't gotten kinder." }, { milestoneStage = "first_month", socialStyle = GUARD }),
            r("em_ch_fm_d", nil, { "One month survived. Keep doing what works." }, { milestoneStage = "first_month" }),
            r("em_ch_fs_w", nil, { "Seasons are turning and we're still kicking." }, { milestoneStage = "first_season", socialStyle = WARM }),
            r("em_ch_fs_g", nil, { "New season means new problems. Stay ready." }, { milestoneStage = "first_season", socialStyle = GUARD }),
            r("em_ch_fs_d", nil, { "Made it through a whole season out here." }, { milestoneStage = "first_season" }),
            r("em_ch_fy_kin", nil, { "A full year since the world broke, {listener.vocative}... couldn't have made it without you." }, { milestoneStage = "first_year", bondClass = { "family", "lover" }, isEstranged = false }),
            r("em_ch_fy_w", nil, { "A whole year... didn't think we'd make it this far." }, { milestoneStage = "first_year", socialStyle = WARM }),
            r("em_ch_fy_g", nil, { "One year alive. Plenty left that wants us dead." }, { milestoneStage = "first_year", socialStyle = GUARD }),
            r("em_ch_fy_d", nil, { "A full year since the outbreak. Still standing." }, { milestoneStage = "first_year" }),
            r("em_ch_an_w", nil, { "Another year under our belts - proud of how far we've come." }, { milestoneStage = "anniversary", socialStyle = WARM }),
            r("em_ch_an_g", nil, { "Another year gone. Stay sharp." }, { milestoneStage = "anniversary", socialStyle = GUARD }),
            r("em_ch_an_d", nil, { "Another year survived out here." }, { milestoneStage = "anniversary" }),
            r("em_ch_ran", "chronology_anniversary", { "Another year on the calendar, and we're still breathing." }),
            r("em_ch_rml", "chronology_milestone", { "Still standing after all this time." }),
            { id = "em_ch_prd", when = { feeling = "proud" }, lines = { "Still standing against every odd this county threw at us." } },
            { id = "em_ch_grt", when = { feeling = "grateful" }, lines = { "Never thought we'd make it this far - thankful we made it together." } },
            { id = "em_ch_sad", when = { feeling = "sad" }, lines = { "Hard marking another stretch when so many didn't make it here." } },
            { id = "em_ch_def", tier = "fallback", lines = { "Hard to believe how long we've kept going." } },
        },

        ["semantic.world.event.food_crisis"] = {
            r("em_fc_rp", "world_event_reply", { "Stretch every ration until supplies pick back up." }),
            r("em_fc_ex", nil, { "Seen the shelves myself - food's dangerously low." }, { epistemicProvenance = { "experienced", "witnessed" } }),
            r("em_fc_un", nil, { "Not sure how bad it is, but talk is food's scarce." }, { epistemicProvenance = "uncertain" }),
            r("em_fc_rm", nil, { "Word going around is food's tight everywhere." }, { epistemicProvenance = { "rumor", "told", "public" } }),
            { id = "em_fc_afr", when = { feeling = "afraid" }, lines = { "Shelves are bare everywhere - we need to ration before hunger hits hard." } },
            { id = "em_fc_ann", when = { feeling = "annoyed" }, lines = { "Every store picked clean. Going to be slim pickings for a while." } },
            { id = "em_fc_def", tier = "fallback", lines = { "Sounds like food's getting harder to come by." } },
        },
        ["semantic.world.event.raider_surge"] = {
            r("em_rs_rp", "world_event_reply", { "Keep weapons close and watch the perimeter." }),
            r("em_rs_ex", nil, { "Ran into raiders myself - getting bolder out there." }, { epistemicProvenance = "experienced" }),
            r("em_rs_wt", nil, { "Spotted raider groups along the road. Stay alert." }, { epistemicProvenance = "witnessed" }),
            r("em_rs_un", nil, { "Can't confirm firsthand, but talk of more raiders lately." }, { epistemicProvenance = "uncertain" }),
            r("em_rs_rm", nil, { "Word is raiders have been hitting camps around here." }, { epistemicProvenance = { "rumor", "told", "public" } }),
            { id = "em_rs_afr", when = { feeling = "afraid" }, lines = { "Raiders crawling everywhere lately... lock the doors tight tonight." } },
            { id = "em_rs_ang", when = { feeling = "angry" }, lines = { "Damn highway vultures getting bold - let 'em try our fence." } },
            { id = "em_rs_def", tier = "fallback", lines = { "Keep your head down - raiders have been active." } },
        },
        ["semantic.world.event.surplus"] = {
            r("em_sp_rp", "world_event_reply", { "Let's stock up while we have the chance." }),
            r("em_sp_ex", nil, { "Supplies looking solid right now - saw plenty stocked." }, { epistemicProvenance = { "experienced", "witnessed" } }),
            r("em_sp_un", nil, { "Heard supplies might be easing up, haven't seen it myself." }, { epistemicProvenance = "uncertain" }),
            r("em_sp_rm", nil, { "Word is there's a surplus making the rounds." }, { epistemicProvenance = { "rumor", "told", "public" } }),
            { id = "em_sp_hap", when = { feeling = "happy" }, lines = { "Finally some good news - plenty of supplies moving through!" } },
            { id = "em_sp_sus", when = { feeling = "suspicious" }, lines = { "Surplus sounds nice, just check the cans aren't spoiled or trapped." } },
            { id = "em_sp_def", tier = "fallback", lines = { "Things look a little better on supplies right now." } },
        },

        -- Media broadcasts (all 19 families, with token-free fallbacks)
        ["semantic.world.media.broadcast"] = mediaPack({
            { "aebs_air_activity", "Emergency frequency says air activity detected - chopper's coming!", "Catch {slot.broadcast.episode} on {slot.broadcast.channel}? Air activity - chopper incoming!", { "slot.broadcast.channel", "slot.broadcast.episode" }, "If it spots us in the open, every walker in the county drags onto us.", "Keep runs short and stay near buildings.", "Good thing we had that frequency tuned in." },
            { "aebs_power_warning", "Bad news on the emergency band - power grid's starting to fail.", "Bad news on {slot.broadcast.channel}: {slot.broadcast.episode} says the power grid's failing.", { "slot.broadcast.channel", "slot.broadcast.episode" }, "Lights and fridges are on borrowed time. Cook perishables and find a generator.", "Fuel cans and a manual if we spot one.", "At least we got a heads-up before it went dark." },
            { "aebs_weather_warning", "Emergency forecast says rough weather heading our way.", "Catch {slot.broadcast.channel}? {slot.broadcast.episode} says rough weather's coming.", { "slot.broadcast.channel", "slot.broadcast.episode" }, "Pack warm layers and plan a dry spot to hole up.", "Fighting the dead in a storm is miserable.", "Only honest forecast left." },
            { "military_comms", "Military traffic on the radio - doesn't sound like they're holding.", "Listen to {slot.broadcast.channel} - military traffic, doesn't sound like they're holding.", { "slot.broadcast.channel" }, "If the army's falling back, nobody's coming to rescue us.", "At least we know the truth now.", "We rely on ourselves from here on." },
            { "survivor_radio", "Someone's talking on the radio! Still other people out there.", "Someone's talking on {slot.broadcast.channel}! Other people are still out there.", { "slot.broadcast.channel" }, "Hard to tell how far away - or whether they're friendly.", "Still feels less lonely hearing live voices.", "Keep listening for which roads are clear." },
            { "news_outbreak", "Broadcast news makes all this feel way too real.", "{slot.broadcast.channel} reporting about {slot.broadcast.topic} - falling apart fast.", { "slot.broadcast.channel", "slot.broadcast.topic" }, "Half of what they report is already behind what we've seen on the streets.", "Worth watching while the signal lasts.", "Stay focused on surviving right here." },
            { "news_general", "Still getting a signal - let's see what they're saying.", "Still pulling a signal from {slot.broadcast.channel}. Let's listen.", { "slot.broadcast.channel" }, "Never know when something useful slips through.", "Keep volume down so we don't draw company.", "Ears open." },
            { "tv_watching_life_and_living", "This show actually has useful survival tricks.", "Catching {slot.show.name} - might pick up something useful.", { "slot.show.name" }, "Good practical tips we can actually use out here.", "Take notes while we still have power.", "Beats learning the hard way." },
            { "home_vhs", "Somebody's home tape - feels strange peeking into their old life.", "{slot.show.name} is somebody's home tape - strange peeking into their life.", { "slot.show.name" }, "Makes you wonder if they made it out alright.", "Hard to believe how normal it looked weeks ago.", "Move on when we're done - don't get lost in the past." },
            { "music_radio", "Forgot how good a little music feels.", "{slot.show.name} is playing - forgot how good music feels.", { "slot.show.name" }, "Beats listening to groaning walkers all day.", "Just don't crank it so loud the block dances over.", "Low volume, high morale." },
            { "tv_watching_show", "Feels surreal watching TV like nothing happened.", "Watching {slot.show.name} feels surreal after all this.", { "slot.show.name" }, "Five minutes of distraction is a nice break from reality.", "Enjoy it while the signal holds.", "Catch our breath and stay ready." },
            { "open_band_looter_trap", "Don't buy that broadcast. Free supplies and 'come alone' screams ambush.", nil, nil, "Nobody hands out free food unless they're setting a trap.", "If we ever go near, we go armed.", "Steer clear unless we're ready for a fight." },
            { "open_band_trader", "Sounds like a trader caravan passing through.", "Hear {slot.broadcast.channel}? Sounds like a trader caravan passing through.", { "slot.broadcast.channel" }, "Could be worth checking for tools, batteries, or meds.", "Check what we can spare to barter first.", "Weapons slung, polite, watch their hands." },
            { "open_band_refugee", "Sounds like wounded refugees asking for help.", "Rough call on {slot.broadcast.channel} - wounded refugees asking for help.", { "slot.broadcast.channel" }, "Hate hearing folks stuck out there. Maybe look if we can spare meds.", "Desperate people spook easily - be careful.", "Approach slow and announce ourselves." },
            { "open_band_settlement", "Sounds like a real settlement with a working perimeter.", "Listen to {slot.broadcast.channel} - real settlement with a perimeter.", { "slot.broadcast.channel" }, "Serious about identifying ourselves on approach. Organized at least.", "Good knowing there's an enclave nearby.", "Remember where they're broadcasting from." },
            { "open_band_conflict", "Even the collapse doesn't stop people from bickering on air.", "Rivals going at each other on {slot.broadcast.channel}.", { "slot.broadcast.channel" }, "Sounds like rival groups fighting over supplies.", "At least we know who to steer clear of.", "Stay out of their crossfire." },
            { "numbers_station", "Just numbers and callsigns repeating... creepy.", "What's that on {slot.broadcast.channel}? Just numbers and callsigns repeating.", { "slot.broadcast.channel" }, "Automated military loop or someone sending coded orders.", "Whatever it is, not meant for us.", "Tune past it before it gets in my head." },
            { "cannibal_radio", "Turn that down... did you hear how they talked about people?", "Turn that down - hear how they talked about people on {slot.broadcast.channel}?", { "slot.broadcast.channel" }, "Some folks lost their humanity faster than the dead.", "Run into people like that, don't hesitate.", "Dead aren't the only monsters out here." },
            { "pastor_radio", "Preacher's still broadcasting sermons into the void.", "Preacher on {slot.broadcast.channel} still broadcasting into the void.", { "slot.broadcast.channel" }, "Can't blame people for looking for meaning right now.", "Faith is fine, just keep our blades sharp too.", "Let's stay practical." },
        }),

        ["semantic.progression.level_up"] = lvlPack({
            { "tv_broadcast", "That show actually clicked - getting the hang of {slot.skill.name}!", "That show actually taught me a lot!", "Good thing we caught that episode while the signal lasted.", "Every bit of practice helps the whole crew." },
            { "combat", "Getting a much better feel for {slot.skill.name}. Fights sharpen instincts.", "That last scrap really sharpened my instincts.", "Handling yourself way cleaner out there.", "Stronger hands in a fight keep us all breathing." },
            { "building", "Hands-on work is paying off with {slot.skill.name}.", "All this hands-on work is finally paying off.", "Good craftsmanship is huge for our camp.", "Better walls mean safer nights." },
            { "exercise", "Training's showing - {slot.skill.name} feels stronger.", "All that training is starting to pay off.", "Outrunning a horde is half the battle.", "Might have to join your routine." },
            { "cooking", "Getting the hang of {slot.skill.name} - scavenged food tastes decent now.", "Can actually make scavenged food taste decent now.", "Best news I've heard all week.", "A hot meal does wonders for morale." },
            { "medical", "Hands getting steadier with {slot.skill.name}.", "Patching wounds is starting to feel second nature.", "Good medical hands save lives.", "Reassuring knowing you've got us covered." },
            { "survival", "Getting a real knack for {slot.skill.name}.", "Practical experience beats everything.", "Going to keep us self-sufficient out here.", "Every new trick buys us another week." },
            { "reading", "That book made {slot.skill.name} click!", "That manual actually made things make sense.", "Knowledge doesn't weigh down a pack.", "Grab any more manuals we spot on runs." },
            { "general", "Really improving at {slot.skill.name} now.", "Practice is really paying off.", "Every bit of skill counts out here.", "We're getting stronger as a group." },
        }),

        ["semantic.emote.reply"] = {
            { id = "em_er_tuw", when = { action = "thumbsup", previousTopic = "water" }, lines = { "Good - glad we're staying ahead on water." } },
            { id = "em_er_tu_kin", when = { action = "thumbsup", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Right back at you, {listener.vocative}. Keep smiling." } },
            { id = "em_er_tu_neg", when = { action = "thumbsup", stance = "negative" }, lines = { "Yeah, whatever." } },
            { id = "em_er_tu", when = { action = "thumbsup" }, lines = { "Right back at you.", "Glad we're on the same page." } },
            { id = "em_er_td_neg", when = { action = "thumbsdown", stance = "negative" }, lines = { "Don't care if you like it or not." } },
            { id = "em_er_td", when = { action = "thumbsdown" }, lines = { "Alright, noted. Not a fan of that." } },
            { id = "em_er_in_kin", when = { action = "insult", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Hey - seriously? Save that attitude for the raiders." } },
            { id = "em_er_in_neg", when = { action = "insult", stance = "negative" }, lines = { "Keep talking like that and see what happens." } },
            { id = "em_er_in", when = { action = "insult" }, lines = { "Watch it. No need for that." } },
            { id = "em_er_wh_kin", when = { action = "wavehi", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Hey {listener.vocative}! Good seeing you." } },
            { id = "em_er_wh_neg", when = { action = "wavehi", stance = "negative" }, lines = { "Yeah. Keep moving." } },
            { id = "em_er_wh", when = { action = "wavehi" }, lines = { "Hey there.", "Good seeing you." } },
            { id = "em_er_wb_kin", when = { action = "wavebye", bondClass = { "family", "lover" }, isEstranged = false }, lines = { "Come back in one piece, {listener.vocative}!" } },
            { id = "em_er_wb_neg", when = { action = "wavebye", stance = "negative" }, lines = { "Good riddance." } },
            { id = "em_er_wb", when = { action = "wavebye" }, lines = { "Take care out there.", "Watch your back." } },
            { id = "em_er_th_warm", when = { action = "thankyou", stance = "positive" }, lines = { "Anytime - you know I've got your back." } },
            { id = "em_er_th_neg", when = { action = "thankyou", stance = "negative" }, lines = { "Don't mention it. Seriously." } },
            { id = "em_er_th", when = { action = "thankyou" }, lines = { "Anytime.", "No problem." } },
            { id = "em_er_cl_neg", when = { action = "clap", stance = "negative" }, lines = { "Save the sarcasm." } },
            { id = "em_er_cl", when = { action = "clap" }, lines = { "Appreciate that!", "Haha, thanks." } },
            { id = "em_er_sl_neg", when = { action = "salute", stance = "negative" }, lines = { "Drop the act." } },
            { id = "em_er_sl", when = { action = "salute" }, lines = { "Right back at you, partner.", "Ready when you are." } },
            { id = "em_er_hap", when = { feeling = "happy" }, lines = { "Haha, right back at you!" } },
            { id = "em_er_grt", when = { feeling = "grateful" }, lines = { "Appreciate you - really do." } },
            { id = "em_er_flt", when = { feeling = "flirty" }, lines = { "Well look at you - trying to make me smile?" } },
            { id = "em_er_prd", when = { feeling = "proud" }, lines = { "Glad somebody's paying attention." } },
            { id = "em_er_sad", when = { feeling = "sad" }, lines = { "Thanks... needed a friendly gesture today." } },
            { id = "em_er_afr", when = { feeling = "afraid" }, lines = { "Okay, okay - just keep your eyes on the street." } },
            { id = "em_er_ann", when = { feeling = "annoyed" }, lines = { "Yeah, sure. Save it for later." } },
            { id = "em_er_ang", when = { feeling = "angry" }, lines = { "Not in the mood for hand signals right now." } },
            { id = "em_er_sus", when = { feeling = "suspicious" }, lines = { "What's that supposed to mean?" } },
            { id = "em_er_def", tier = "fallback", lines = { "Got it." } },
        },

        -- Legacy non-semantic mirrors from world_dialogueDialogue
        ["chronology.milestone.react"] = (function()
            local list = topicMap("wd_cm", {
                first_week_steady = "Seven days since the world went sideways. Still breathing.",
                first_week_warm = "A whole week still standing. Glad I'm not alone.",
                first_week_guarded = "Week one. Don't get comfortable.",
                first_month_steady = "Thirty days since it fell apart. Hard to believe calendars still matter.",
                first_month_warm = "Made it a whole month together. Glad we're still here.",
                first_month_guarded = "Month gone. Cans thinning out - watch the quiet ones.",
                first_season_steady = "Whole season gone by. Weather's turning, we're still here.",
                first_season_warm = "An entire season together. Grateful for a quiet night.",
                first_season_guarded = "Three months in. Anyone still walking knows how to fight or hide.",
                first_year_steady = "A full year since Kentucky went dark.",
                first_year_warm = "A full year. Against every odd, still standing.",
                first_year_guarded = "One year. Most didn't make it past the first snow.",
                anniversary_steady = "Funny how a day like today brings old memories back.",
                anniversary_warm = "Days like today hit harder. Glad we're here to remember.",
                anniversary_guarded = "Calendar's just numbers. Remembering doesn't patch fences.",
            })
            list[#list + 1] = { id = "wd_cm_prd", when = { feeling = "proud" }, lines = { "Look how long we've lasted - still standing tall." } }
            list[#list + 1] = { id = "wd_cm_sad", when = { feeling = "sad" }, lines = { "Another milestone passed... hard not to miss the ones we lost." } }
            list[#list + 1] = { id = "wd_cm_def", tier = "fallback", lines = { "Still breathing after all this time." } }
            return list
        end)(),
    },
})
