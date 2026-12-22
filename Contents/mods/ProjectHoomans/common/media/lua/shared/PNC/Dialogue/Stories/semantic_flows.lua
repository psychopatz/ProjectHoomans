-- Unified DialogueStories replacing legacy PH FlowRegistry semantic flows:
-- greeting, identity, needs, wellbeing, and weather_context.
-- Pure self-registering Lua definitions, zero FlowRegistry/FlowKernel dependency.

local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"

DialogueStories.Define({
    id = "greeting",
    owner = "ProjectHoomans",
    topic = "greeting",
    maxDepth = 2,
    trigger = { intent = "GREET", speechAct = "GREET" },
    opening = {
        { id = "gr_open_d", tier = "fallback", lines = { "Hey there - you holding up alright?" } },
    },
    choices = {
        {
            id = "thanks",
            label = "Thank them",
            say = "Thanks.",
            replies = {
                { id = "gt_def", tier = "fallback", lines = { "Anytime. Stay safe out there." }, done = true },
            },
        },
        {
            id = "skip",
            label = "Move on",
            say = "Keep sharp.",
            replies = {
                { id = "gs_def", tier = "fallback", lines = { "You too. Watch your corners." }, done = true },
            },
        },
    },
})

DialogueStories.Define({
    id = "identity",
    owner = "ProjectHoomans",
    topic = "identity",
    maxDepth = 2,
    trigger = { intent = "QUESTION", subject = "IDENTITY" },
    opening = {
        { id = "id_open_d", tier = "fallback", lines = { "Who am I talking to?" } },
    },
    choices = {
        {
            id = "give_name",
            label = "Give your name",
            say = "I'm {player.name}.",
            replies = {
                { id = "ig_def", tier = "fallback", lines = { "Good to put a name to a face." }, done = true },
            },
        },
        {
            id = "withhold",
            label = "Don't share your name",
            say = "Doesn't matter right now.",
            replies = {
                { id = "iw_def", tier = "fallback", lines = { "Fair enough. Then I'll keep mine to myself too." }, done = true },
            },
        },
    },
})

DialogueStories.Define({
    id = "needs",
    owner = "ProjectHoomans",
    topic = "needs",
    maxDepth = 4,
    trigger = { intent = "QUESTION", subject = "NEEDS" },
    opening = {
        { id = "nd_open_d", tier = "fallback", lines = { "Running low on supplies out here - could use a hand if you've got spare." } },
    },
    choices = {
        {
            id = "ask_quantity",
            label = "Ask how much they need",
            say = "How much do you need?",
            replies = {
                {
                    id = "nq_def",
                    tier = "fallback",
                    lines = { "Not much - just enough to get through the next stretch." },
                    choices = {
                        {
                            id = "promise",
                            label = "Offer to help",
                            say = "I'll see what I can spare.",
                            replies = {
                                {
                                    id = "np_def",
                                    tier = "fallback",
                                    lines = { "Appreciate it. Deal?" },
                                    choices = {
                                        {
                                            id = "accept",
                                            label = "Confirm the offer",
                                            say = "Deal.",
                                            replies = {
                                                { id = "na_def", tier = "fallback", lines = { "Thanks - I owe you one." }, done = true },
                                            },
                                        },
                                        {
                                            id = "cancel",
                                            label = "Back out",
                                            say = "Actually, hold off for now.",
                                            replies = {
                                                { id = "nc_def", tier = "fallback", lines = { "No worries. Let me know if that changes." }, done = true },
                                            },
                                        },
                                    },
                                },
                            },
                        },
                        {
                            id = "refuse",
                            label = "Can't spare any",
                            say = "Don't have enough to spare.",
                            replies = {
                                { id = "nr_def", tier = "fallback", lines = { "Understood. Tough times all around." }, done = true },
                            },
                        },
                    },
                },
            },
        },
        {
            id = "decline",
            label = "Not right now",
            say = "Can't help right now.",
            replies = {
                { id = "nd_def", tier = "fallback", lines = { "No problem - I'll manage." }, done = true },
            },
        },
    },
})

DialogueStories.Define({
    id = "wellbeing",
    owner = "ProjectHoomans",
    topic = "wellbeing",
    maxDepth = 2,
    trigger = { intent = "QUESTION", subject = "WELLBEING" },
    opening = {
        { id = "wb_open_d", tier = "fallback", lines = { "How are you holding up out there?" } },
    },
    choices = {
        {
            id = "ok",
            label = "Doing alright",
            say = "Hanging in there.",
            replies = {
                { id = "wo_def", tier = "fallback", lines = { "Glad to hear it. Keep it that way." }, done = true },
            },
        },
        {
            id = "rough",
            label = "Seen better days",
            say = "Rough day out here.",
            replies = {
                { id = "wr_def", tier = "fallback", lines = { "Yeah, Knox takes it out of you. Rest when you can." }, done = true },
            },
        },
    },
})

DialogueStories.Define({
    id = "weather_context",
    owner = "ProjectHoomans",
    topic = "weather",
    maxDepth = 1,
    trigger = { intent = "QUESTION", subject = "WEATHER" },
    opening = {
        { id = "wc_open_d", tier = "fallback", lines = { "Hard to tell what this weather's going to do next." } },
    },
    choices = {
        {
            id = "raining",
            label = "Ask about the rain",
            when = { raining = true },
            say = "Think this rain will let up?",
            replies = {
                { id = "wtr_def", tier = "fallback", lines = { "It's raining right now. I'd wait for a break." }, done = true },
            },
        },
        {
            id = "clear",
            label = "Comment on clear skies",
            when = { raining = false },
            say = "Clear skies for once.",
            replies = {
                { id = "wtc_def", tier = "fallback", lines = { "Clear enough for now - good time to move." }, done = true },
            },
        },
    },
})
