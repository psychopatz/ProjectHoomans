-- Closed-end faction & combat encounter stories.
-- Self-registering Lua Dialogue pack.
-- Exact story.id / choice.id preserved for ConvoSessionNLP & toll/ceasefire services.
-- Enriched with kinship/nemesis/quadrant reactivity, rotating first-person `say`,
-- Forthcoming/Withdrawn gating, and MarketSense token fallbacks. Pure ASCII.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

Stories.Define({
    id = "convo.faction.looter_toll",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "DEMAND", subject = "TOLL" },
    opening = {
        { id = "lt_open_nem", when = { relBond = "nemesis" }, lines = { "Well, well - look who walked straight into our crosshairs. Pay double or bleed right here!" } },
        { id = "lt_open_fam", when = { bondClass = "family", isEstranged = true }, lines = { "Blood doesn't buy you a free pass on our road. Empty your pockets or turn around." } },
        { id = "lt_open_ang", when = { feeling = "angry" }, lines = { "Don't take one more step! Drop the toll right now or we end this on the pavement!" } },
        { id = "lt_open_sus", when = { feeling = "suspicious" }, lines = { "Freeze - keep your hands where I can see them. Toll first, questions never." } },
        { id = "lt_open_tok", when = { requiresTokens = { "slot.item", "slot.toll.amount" } }, lines = { "Hold it! Hand over that {slot.item} and ${slot.toll.amount} and we leave you in one piece." } },
        { id = "lt_open_def", tier = "fallback", lines = { "Hold it right there! This road's ours - pay the toll and you walk away breathing." } },
    },
    choices = {
        {
            id = "pay",
            label = "[Pay] Fine, take it - just keep your barrels down and let us pass.",
            say = {
                "Fine, take it - just keep your barrels down and let us pass.",
                "Not bleeding over supplies today. Take the toll and clear the lane.",
            },
            aiBias = { caution = 3, compassion = 1, bravery = -1, shaken = 2, fear = 2, afraid = 3, calm = 1 },
            replies = {
                { id = "lt_pay_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Smart move. Keep walking before I decide I like your boots too." }, effects = { morale = -1 }, done = true },
                { id = "lt_pay_tac", when = { combatStyle = { "tactical", "cold" } }, lines = { "Pleasure doing business. You bought safe passage - don't push your luck." }, effects = { respect = 1 }, done = true },
                { id = "lt_pay_def", tier = "fallback", lines = { "We're square - for now. Keep moving and don't look back." }, done = true },
            },
        },
        {
            id = "leave",
            label = "[Back off] Relax - we're turning around. Keep your stretch of road.",
            say = {
                "Relax - we're turning around. Keep your stretch of road.",
                "Not worth a firefight. Backing off cleanly.",
            },
            aiBias = { caution = 3, loyalty = 1, aggression = -1, family = 1, afraid = 2, suspicious = 2 },
            replies = {
                { id = "lt_lv_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Yeah, you better walk! Thirty seconds to clear our sightline or we open fire!" }, done = true },
                { id = "lt_lv_def", tier = "fallback", lines = { "Smart choice. Keep moving till you're past our markers." }, done = true },
            },
        },
        {
            id = "intimidate",
            label = "[Intimidate] Lower that barrel. You really don't want to test who drops first.",
            say = {
                "Lower that barrel. You really don't want to test who drops first.",
                "Count our guns and count yours - step aside while you're still breathing.",
            },
            aiBias = { bravery = 3, aggression = 2, tactical = 2, caution = -1, proud = 3, angry = 2 },
            replies = {
                { id = "lt_int_afr", when = { feeling = "afraid" }, lines = { "Alright, alright - barrel's down! Take the road, we're moving!" }, effects = { respect = 3 }, done = true },
                { id = "lt_int_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Big talk! Let's see if you've got the nerve to back it up!" }, effects = { respect = 1 }, done = true },
                { id = "lt_int_def", tier = "fallback", lines = { "Whoa, easy - keep your finger off the trigger. Road's yours, we're backing off." }, effects = { respect = 3 }, done = true },
            },
        },
        {
            id = "refuse",
            label = "[Refuse] Want my gear and my cash? Come try taking it off my body!",
            say = {
                "Want my gear and my cash? Come try taking it off my body!",
                "Not handing a single bullet to highway thugs. Try me!",
            },
            aiBias = { bravery = 3, aggression = 3, nemesis = 3, caution = -2, angry = 3, disgust = 2 },
            replies = {
                { id = "lt_ref_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Big mistake! Light 'em up - strip everything!" }, effects = { approval = -5 }, action = "escalate_rivalry", done = true },
                { id = "lt_ref_def", tier = "fallback", lines = { "Have it your way! You just bought yourself a firefight!" }, effects = { approval = -4 }, action = "escalate_rivalry", done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.faction.looter_ambush_bystander",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "ALERT", subject = "AMBUSH" },
    opening = {
        { id = "la_open_kin", when = { bondClass = { "family", "lover" }, isEstranged = false }, lines = { "{listener.vocative}! Over here - raiders jumped me! Help!" } },
        { id = "la_open_afr", when = { feeling = "afraid" }, lines = { "Please! Somebody help me - these raiders have me pinned!" } },
        { id = "la_open_ang", when = { feeling = "angry" }, lines = { "Give me a hand over here - these highway vultures jumped me!" } },
        { id = "la_open_def", tier = "fallback", lines = {
            "Hey! Over here - these raiders jumped me! Give me a hand!",
            "Help! They're trying to rob me - please, back me up!",
            "Don't just stand there - these looters cornered me!",
        } },
    },
    choices = {
        {
            id = "help_neutral",
            label = "Leave them alone, you're dealing with me now!",
            say = {
                "Leave them alone, you're dealing with me now!",
                "Hands off them! Step back or drop!",
            },
            aiBias = { compassion = 3, bravery = 3, loyalty = 2, family = 3, lover = 3, friend = 2, proud = 2, angry = 2, grateful = 2 },
            replies = {
                { id = "la_hlp_def", tier = "fallback", lines = { "Big mistake playing hero! Light 'em both up!", "Want a piece of this too? Drop the hero first!" }, effects = { respect = 3, approval = 3 }, done = true },
            },
        },
        {
            id = "stay_out",
            label = "[Back off] Not my problem. Keeping my head down and walking.",
            say = {
                "Not my problem. Keeping my head down and walking.",
                "Stay out of my lane and I'll stay out of yours.",
            },
            aiBias = { caution = 3, materialism = 1, withdrawn = 2, afraid = 3, suspicious = 2 },
            replies = {
                { id = "la_out_def", tier = "fallback", lines = { "Smart choice, stranger. Keep moving and don't look back.", "Mind your own business and you keep breathing." }, effects = { approval = -3 }, action = "walk_away", done = true },
            },
        },
        {
            id = "intimidate",
            label = "[Intimidate] Drop your guns and scatter - last warning!",
            say = {
                "Drop your guns and scatter - last warning!",
                "Walk away right now or none of you leave this street!",
            },
            aiBias = { bravery = 2, aggression = 2, tactical = 2, proud = 2, angry = 2 },
            replies = {
                { id = "la_int_def", tier = "fallback", lines = { "Tough talk! Let's see if you've got the spine to back it up!", "Think you're scary? You just bought yourself a bullet!" }, effects = { respect = 2 }, done = true },
            },
        },
    },
})

Stories.Define({
    id = "convo.combat.surrender_mercy",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "SURRENDER", subject = "CEASEFIRE" },
    opening = {
        { id = "sm_open_nem", when = { relBond = "nemesis" }, lines = { "Wait - hold fire! I know what I did... just let me walk, please!" } },
        { id = "sm_open_afr", when = { feeling = "afraid" }, lines = { "Don't shoot! Please - I'm dropping everything, just let me breathe!" } },
        { id = "sm_open_gui", when = { feeling = "guilty" }, lines = { "I shouldn't have come at you. Hands are up - I'm done fighting." } },
        { id = "sm_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Hold fire - I'm laying it straight! Crew's gone, I'm done fighting. Just let me walk." } },
        { id = "sm_open_with", when = { traits = { "Withdrawn" } }, lines = { "Hands are up. Take what you want and let me leave." } },
        { id = "sm_open_def", tier = "fallback", lines = { "Hold fire! My crew's gone - hands are up! Let me walk and you'll never see me again!" } },
    },
    choices = {
        {
            id = "spare",
            label = "[Spare] Get out of my sight and don't ever cross our road again. Run!",
            say = {
                "Get out of my sight and don't ever cross our road again. Run!",
                "You're lucky I'm not like your crew. Start running and don't look back.",
            },
            aiBias = { compassion = 3, forgiveness = 3, aggression = -2, calm = 2, grateful = 2, guilty = 2 },
            replies = {
                { id = "sm_spr_grt", when = { feeling = "grateful" }, lines = { "Thank you - I swear I'm leaving this road for good. I won't forget this." }, effects = { approval = 6, respect = 3, morale = 2 }, done = true },
                { id = "sm_spr_warm", when = { stance = "positive" }, lines = { "I owe you my life - I won't forget you showed mercy when you didn't have to." }, effects = { approval = 6, respect = 3, morale = 2 }, done = true },
                { id = "sm_spr_def", tier = "fallback", lines = { "Thank you - I'm gone! You won't see my face around here again!" }, effects = { approval = 4, morale = 2 }, done = true },
            },
        },
        {
            id = "drop_gear",
            label = "[Firm] Empty your pockets, drop your weapon, and get moving.",
            say = {
                "Empty your pockets, drop your weapon, and get moving.",
                "Leave the pack on the asphalt and run while I'm still feeling generous.",
            },
            aiBias = { materialism = 3, tactical = 2, aggression = 1, suspicious = 2, annoyed = 2 },
            replies = {
                { id = "sm_drp_def", tier = "fallback", lines = { "Take it, take all of it - just let me walk away alive!" }, effects = { respect = 2 }, done = true },
            },
        },
        {
            id = "no_mercy",
            label = "Too late for begging. You started this - now you finish it.",
            say = {
                "Too late for begging. You started this - now you finish it.",
                "Should've thought of that before you pulled the trigger.",
            },
            aiBias = { aggression = 3, hostile = 3, nemesis = 4, compassion = -2, angry = 4, disgust = 2 },
            replies = {
                { id = "sm_nm_def", tier = "fallback", lines = { "No mercy? Fine - if I'm going down, I'm fighting to the last breath!" }, effects = { approval = -6, morale = -2 }, action = "escalate_rivalry", done = true },
            },
        },
    },
})
