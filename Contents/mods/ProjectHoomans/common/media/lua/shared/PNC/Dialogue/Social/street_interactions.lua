-- Pure-data Dialogue pools for RDR2-style street interactions (GREET/ANTAGONIZE/DEFUSE).
-- 1993 Knox Country voice, pure ASCII.
-- Replaces the retired PNC_DialogueMicroBeatDirector*.lua staging tables.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterPool("ph.street.greet", {
    {
        id = "street_greet_calm",
        tier = "normal",
        when = { feelingFamily = "baseline" },
        lines = {
            "Hey. Watch the corners out here.",
            "Afternoon. Keep your eyes up.",
            "Easy, friend. Roads are quiet for now.",
        },
    },
    {
        id = "street_greet_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Good to see a living face today.",
            "Hey there - glad you're holding up.",
            "Always nice bumping into someone friendly.",
        },
    },
    {
        id = "street_greet_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Keep moving. Not in the mood to chat.",
            "Yeah, hello. Make it quick.",
            "Save it. Got enough on my plate.",
        },
    },
    {
        id = "street_greet_fallback",
        tier = "fallback",
        lines = {
            "Hey.",
            "Stay safe out there.",
        },
    },
})

Dialogue.RegisterPool("ph.street.antagonize", {
    {
        id = "street_antag_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Watch your mouth before this gets ugly.",
            "Keep talking like that and see what happens.",
            "You really want to push me today?",
        },
    },
    {
        id = "street_antag_vulnerable",
        tier = "normal",
        when = { feelingFamily = "vulnerable" },
        lines = {
            "Back off, alright? Just leave me alone.",
            "Why are you doing this? Go away.",
            "I don't need trouble from you too.",
        },
    },
    {
        id = "street_antag_fallback",
        tier = "fallback",
        lines = {
            "Hey - take it easy, alright?",
            "Don't start something you can't finish.",
            "Keep walking before we both regret it.",
        },
    },
})

Dialogue.RegisterPool("ph.street.defuse", {
    {
        id = "street_defuse_positive",
        tier = "normal",
        when = { feelingFamily = "positive" },
        lines = {
            "Alright, alright - we're square.",
            "Fair enough. No hard feelings.",
            "Good. Glad we kept our heads.",
        },
    },
    {
        id = "street_defuse_aversive",
        tier = "normal",
        when = { feelingFamily = "aversive" },
        lines = {
            "Fine. Just keep your distance for a bit.",
            "Alright, drop it. We're done here.",
            "Whatever. Just don't pull that again.",
        },
    },
    {
        id = "street_defuse_fallback",
        tier = "fallback",
        lines = {
            "Okay, let's cool off.",
            "Alright. Moving on.",
            "Fair enough - keep safe.",
        },
    },
})

return true
