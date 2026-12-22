-- Closed-end faction & combat encounter stories.
-- Replaces: story_looter_toll.convo, story_looter_ambush_bystander.convo,
-- story_surrender_mercy.convo.
-- Exact story.id / choice.id preserved for ConvoSessionNLP & toll/ceasefire services.
-- Pure ASCII, Forthcoming/Withdrawn gating, MarketSense token fallbacks.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

Stories.Define({
    id = "convo.faction.looter_toll",
    owner = "ProjectHoomans",
    maxDepth = 2,
    trigger = { intent = "DEMAND", subject = "TOLL" },
    opening = {
        { id = "lt_open_tok", when = { requiresTokens = { "slot.item", "slot.toll.amount" } }, lines = { "Hold it! Hand over that {slot.item} and ${slot.toll.amount} and we leave you in one piece." } },
        { id = "lt_open_def", tier = "fallback", lines = { "Hold it! This is our turf - pay up and you walk away in one piece." } },
    },
    choices = {
        {
            id = "pay",
            label = "Pay the toll",
            say = "Fine, take it - just keep your weapons lowered and let us pass.",
            aiBias = { caution = 2, compassion = 1, bravery = -1, shaken = 2 },
            replies = {
                { id = "lt_pay_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Smart move. Move along before I change my mind." }, effects = { morale = -1 }, done = true },
                { id = "lt_pay_tac", when = { combatStyle = { "tactical", "cold" } }, lines = { "Pleasure doing business. You bought safe passage - don't push your luck." }, effects = { respect = 1 }, done = true },
                { id = "lt_pay_def", tier = "fallback", lines = { "We're chill - for now. Keep walking and don't cause trouble." }, done = true },
            },
        },
        {
            id = "leave",
            label = "Back out of their territory",
            say = "Relax - we're turning around. Keep your turf.",
            aiBias = { caution = 2, loyalty = 1, aggression = -1 },
            replies = {
                { id = "lt_lv_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Yeah, better walk! Thirty seconds to clear our line or we open fire!" }, done = true },
                { id = "lt_lv_def", tier = "fallback", lines = { "Smart choice. Keep walking till you're past our borders." }, done = true },
            },
        },
        {
            id = "intimidate",
            label = "Intimidate - tell them to back off",
            say = "Back off. You really don't want to try me.",
            aiBias = { bravery = 2, aggression = 2, caution = -1 },
            replies = {
                { id = "lt_int_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Big talk! Let's see if you can back it up!" }, effects = { respect = 1 }, done = true },
                { id = "lt_int_def", tier = "fallback", lines = { "Whoa, easy - keep your nerve. We're backing off." }, effects = { respect = 2 }, done = true },
            },
        },
        {
            id = "refuse",
            label = "Refuse - stand your ground",
            say = "Want my gear and my cash? Come try and take it yourself!",
            aiBias = { bravery = 2, aggression = 2, caution = -2 },
            replies = {
                { id = "lt_ref_agg", when = { combatStyle = { "aggressive", "hostile" } }, lines = { "Big mistake! Light 'em up - take everything!" }, effects = { approval = -5 }, done = true },
                { id = "lt_ref_def", tier = "fallback", lines = { "Have it your way! You just started a fight you won't walk away from!" }, effects = { approval = -4 }, done = true },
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
        { id = "la_open_def", tier = "fallback", lines = {
            "Hey! Over here - these raiders jumped me! Give me a hand!",
            "Help! They're trying to rob me - please, back me up!",
            "Don't just stand there - these looters ambushed me!",
        } },
    },
    choices = {
        {
            id = "help_neutral",
            label = "Back off - I'm helping them!",
            say = "Leave them alone - you're dealing with me now!",
            aiBias = { compassion = 2, bravery = 2, loyalty = 1 },
            replies = {
                { id = "la_hlp_def", tier = "fallback", lines = { "Big mistake playing hero! Light 'em both up!", "Want a piece of this too? Drop the hero first!" }, effects = { respect = 2, approval = 2 }, done = true },
            },
        },
        {
            id = "stay_out",
            label = "Not my fight - walk away",
            say = "Not my problem. Keeping my head down and walking.",
            aiBias = { caution = 2, materialism = 1 },
            replies = {
                { id = "la_out_def", tier = "fallback", lines = { "Smart choice, stranger. Keep moving and don't look back.", "Mind your own business and you keep breathing." }, effects = { approval = -3 }, action = "walk_away", done = true },
            },
        },
        {
            id = "intimidate",
            label = "Drop your weapons and beat it",
            say = "Drop your guns and walk away - last warning.",
            aiBias = { bravery = 2, aggression = 2 },
            replies = {
                { id = "la_int_def", tier = "fallback", lines = { "Tough talk! Let's see if you've got the spine to back it up!", "Think you're scary? You just bought yourself a bullet!" }, done = true },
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
        { id = "sm_open_forth", when = { traits = { "Forthcoming" } }, lines = { "Hold fire - I'm laying it straight! Crew's gone, I'm done fighting. Just let me walk." } },
        { id = "sm_open_with", when = { traits = { "Withdrawn" } }, lines = { "Hands are up. Take what you want and let me leave." } },
        { id = "sm_open_def", tier = "fallback", lines = { "Hold fire! My crew's gone - hands are up! Let me walk and you'll never see me again!" } },
    },
    choices = {
        {
            id = "spare",
            label = "Spare them - let them run",
            say = "Get out of my sight and don't ever come back. Run!",
            aiBias = { compassion = 3, forgiveness = 2, aggression = -2 },
            replies = {
                { id = "sm_spr_def", tier = "fallback", lines = { "Thank you - I'm gone! You won't see my face around here again!" }, effects = { approval = 4, morale = 2 }, done = true },
            },
        },
        {
            id = "drop_gear",
            label = "Make them drop their gear and run",
            say = "Drop your gear and get out of here.",
            aiBias = { materialism = 2, tactical = 2, aggression = 1 },
            replies = {
                { id = "sm_drp_def", tier = "fallback", lines = { "Take it, take all of it - just let me walk away!" }, effects = { respect = 1 }, done = true },
            },
        },
        {
            id = "no_mercy",
            label = "No mercy - finish the fight",
            say = "Too late for begging. You started this - now you finish it.",
            aiBias = { aggression = 3, hostile = 2, compassion = -2 },
            replies = {
                { id = "sm_nm_def", tier = "fallback", lines = { "No mercy? Fine - if I'm going down, I'm fighting to the last breath!" }, effects = { approval = -6, morale = -2 }, done = true },
            },
        },
    },
})
