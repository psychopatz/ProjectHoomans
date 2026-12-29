local Traits = PNC.NPCTraits
local Internal = Traits.Internal
local register = Internal.Register
local PLACEHOLDER_ICON = Internal.PlaceholderIcon

register({
    id = "pnc_friendly",
    cost = 1,
    labelKey = "UI_PNC_Trait_Friendly",
    descriptionKey = "UI_PNC_Trait_Friendly_Description",
    iconPath = "media/ui/Traits/trait_pnc_friendly.png",
    source = "behavior",
    priority = 10,
    aliases = { "friendly" },
    excludes = { "pnc_withdrawn" },
    speechStyle = {
        warmth = 0.16, openness = 0.14, deference = -0.04,
    },
    effects = {
        personality = { sociability = 0.12, forgiveness = 0.10,
            compassion = 0.06 },
        categoryBiases = { socialStyle = { friendly = 1.0 } },
        behavior = { socialInteraction = 0.20 },
    },
})

register({
    id = "pnc_withdrawn",
    cost = -1,
    labelKey = "UI_PNC_Trait_Withdrawn",
    descriptionKey = "UI_PNC_Trait_Withdrawn_Description",
    iconPath = "media/ui/Traits/trait_pnc_withdrawn.png",
    source = "behavior",
    priority = 10,
    aliases = { "withdrawn" },
    excludes = { "pnc_friendly", "pnc_forthcoming" },
    speechStyle = {
        warmth = -0.07, verbosity = -0.16, openness = -0.20,
        directness = 0.06,
    },
    effects = {
        personality = { sociability = -0.12, forgiveness = -0.03 },
        disclosure = { familiarityBonus = -10, gossipOpenness = -15 },
        categoryBiases = { socialStyle = { withdrawn = 1.0 } },
        behavior = { socialInteraction = -0.20 },
    },
})

register({
    id = "pnc_forthcoming",
    cost = 1,
    labelKey = "UI_PNC_Trait_Forthcoming",
    descriptionKey = "UI_PNC_Trait_Forthcoming_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "behavior",
    priority = 10,
    aliases = { "forthcoming" },
    excludes = { "pnc_withdrawn" },
    speechStyle = {
        warmth = 0.08, verbosity = 0.08, openness = 0.18,
    },
    effects = {
        personality = { sociability = 0.10, forgiveness = 0.05 },
        disclosure = { familiarityBonus = 20, gossipOpenness = 10 },
        behavior = { socialInteraction = 0.14 },
    },
})

register({
    id = "pnc_jealous",
    cost = -2,
    labelKey = "UI_PNC_Trait_Jealous",
    descriptionKey = "UI_PNC_Trait_Jealous_Description",
    iconPath = "media/ui/Traits/trait_pnc_jealous.png",
    source = "behavior",
    aliases = { "jealous" },
    excludes = { "pnc_unpossessive" },
    speechStyle = { hostility = 0.04, openness = -0.05 },
    effects = {
        personality = { forgiveness = -0.08, aggression = 0.03 },
        categoryBiases = { jealousyStyle = { jealous = 1.0 } },
        behavior = { socialConflict = 0.08 },
    },
})

register({
    id = "pnc_unpossessive",
    cost = 0,
    labelKey = "UI_PNC_Trait_Unpossessive",
    descriptionKey = "UI_PNC_Trait_Unpossessive_Description",
    iconPath = "media/ui/Traits/trait_pnc_unpossessive.png",
    source = "behavior",
    aliases = { "unpossessive" },
    excludes = { "pnc_jealous" },
    speechStyle = { warmth = 0.02, openness = 0.05 },
    effects = {
        personality = { forgiveness = 0.08, aggression = -0.03 },
        categoryBiases = { jealousyStyle = { unpossessive = 1.0 } },
        behavior = { socialConflict = -0.08 },
    },
})

register({
    id = "pnc_flirty",
    cost = 0,
    labelKey = "UI_PNC_Trait_Flirty",
    descriptionKey = "UI_PNC_Trait_Flirty_Description",
    iconPath = "media/ui/Traits/trait_pnc_flirty.png",
    source = "preference",
    aliases = { "flirty" },
    excludes = { "pnc_reserved" },
    speechStyle = { warmth = 0.04, openness = 0.06 },
    effects = {
        personality = { sociability = 0.04 },
        categoryBiases = { romanceStyle = { flirty = 1.0 } },
        behavior = { socialInteraction = 0.08 },
    },
})

register({
    id = "pnc_reserved",
    cost = 0,
    labelKey = "UI_PNC_Trait_Reserved",
    descriptionKey = "UI_PNC_Trait_Reserved_Description",
    iconPath = "media/ui/Traits/trait_pnc_reserved.png",
    source = "behavior",
    aliases = { "reserved" },
    excludes = { "pnc_flirty" },
    speechStyle = {
        warmth = -0.04, verbosity = -0.08, openness = -0.08,
        directness = 0.03,
    },
    effects = {
        personality = { sociability = -0.04 },
        categoryBiases = { romanceStyle = { reserved = 1.0 } },
        behavior = { socialInteraction = -0.08 },
    },
})

register({
    id = "pnc_ironnerves",
    cost = 4,
    labelKey = "UI_PNC_Trait_IronNerves",
    descriptionKey = "UI_PNC_Trait_IronNerves_Description",
    iconPath = "media/ui/Traits/trait_pnc_ironnerves.png",
    source = "temperament",
    generation = { group = "nerves", weight = 18 },
    speechStyle = { directness = 0.04, deference = -0.02 },
    excludes = { "pnc_frayednerves" },
    effects = {
        personality = { bravery = 0.10, aggression = -0.03 },
        conditions = {
            stress = { positiveMultiplier = 0.75,
                negativeMultiplier = 1.20 },
            panic = { positiveMultiplier = 0.50,
                negativeMultiplier = 1.50 },
        },
    },
})

register({
    id = "pnc_frayednerves",
    cost = -4,
    labelKey = "UI_PNC_Trait_FrayedNerves",
    descriptionKey = "UI_PNC_Trait_FrayedNerves_Description",
    iconPath = "media/ui/Traits/trait_pnc_frayednerves.png",
    source = "temperament",
    generation = { group = "nerves", weight = 14 },
    speechStyle = { hostility = 0.08, openness = -0.05, directness = 0.02 },
    excludes = { "pnc_ironnerves" },
    effects = {
        personality = { bravery = -0.08, aggression = 0.08,
            forgiveness = -0.04 },
        conditions = {
            stress = { positiveMultiplier = 1.25,
                negativeMultiplier = 0.75 },
            panic = { positiveMultiplier = 1.50,
                negativeMultiplier = 0.70 },
        },
    },
})

register({
    id = "pnc_busyhands",
    cost = 2,
    labelKey = "UI_PNC_Trait_BusyHands",
    descriptionKey = "UI_PNC_Trait_BusyHands_Description",
    iconPath = "media/ui/Traits/trait_pnc_busyhands.png",
    source = "behavior",
    generation = { group = "tempo", weight = 20 },
    excludes = { "pnc_restlesssoul" },
    effects = {
        behavior = { work = 0.08, recreation = -0.05 },
        conditions = { boredom = { positiveMultiplier = 0.60,
            negativeMultiplier = 1.20 } },
    },
})

register({
    id = "pnc_restlesssoul",
    cost = -2,
    labelKey = "UI_PNC_Trait_RestlessSoul",
    descriptionKey = "UI_PNC_Trait_RestlessSoul_Description",
    iconPath = "media/ui/Traits/trait_pnc_restlesssoul.png",
    source = "behavior",
    generation = { group = "tempo", weight = 15 },
    excludes = { "pnc_busyhands" },
    effects = {
        behavior = { work = -0.03, recreation = 0.10 },
        conditions = { boredom = { positiveMultiplier = 1.50,
            negativeMultiplier = 1.25 } },
    },
})

register({
    id = "pnc_hardy",
    cost = 4,
    labelKey = "UI_PNC_Trait_Hardy",
    descriptionKey = "UI_PNC_Trait_Hardy_Description",
    iconPath = "media/ui/Traits/trait_pnc_hardy.png",
    source = "physiology",
    generation = { group = "constitution", weight = 18 },
    excludes = { "pnc_delicate" },
    effects = {
        needs = {
            hunger = { awakeMultiplier = 0.90,
                sleepingMultiplier = 0.90 },
            thirst = { awakeMultiplier = 0.90,
                sleepingMultiplier = 0.90 },
        },
        personality = { bravery = 0.04 },
    },
})

register({
    id = "pnc_delicate",
    cost = -4,
    labelKey = "UI_PNC_Trait_Delicate",
    descriptionKey = "UI_PNC_Trait_Delicate_Description",
    iconPath = "media/ui/Traits/trait_pnc_delicate.png",
    source = "physiology",
    generation = { group = "constitution", weight = 14 },
    excludes = { "pnc_hardy" },
    effects = {
        needs = {
            hunger = { awakeMultiplier = 1.10,
                sleepingMultiplier = 1.10 },
            thirst = { awakeMultiplier = 1.10,
                sleepingMultiplier = 1.10 },
        },
        personality = { bravery = -0.04 },
    },
})

register({
    id = "pnc_secondwind",
    cost = 4,
    labelKey = "UI_PNC_Trait_SecondWind",
    descriptionKey = "UI_PNC_Trait_SecondWind_Description",
    iconPath = "media/ui/Traits/trait_pnc_secondwind.png",
    source = "physiology",
    generation = { group = "fatigue", weight = 16 },
    effects = {
        needs = {
            fatigue = { awakeMultiplier = 0.70,
                threshold = 0.70 },
        },
        personality = { bravery = 0.04 },
        behavior = { continueWorking = 0.08 },
    },
})

register({
    id = "pnc_light_sleeper",
    cost = 4,
    labelKey = "UI_PNC_Trait_LightSleeper",
    descriptionKey = "UI_PNC_Trait_LightSleeper_Description",
    iconPath = "media/ui/Traits/trait_pnc_lightsleeper.png",
    source = "physiology",
    excludes = { "pnc_heavysleeper" },
    effects = {
        needs = {
            fatigue = { awakeMultiplier = 0.70,
                sleepingMultiplier = 1.333333 },
            sleepPolicy = {
                actionThresholdMultiplier = 1.10,
                wakeThresholdMultiplier = 1.25,
                recoveryMultiplier = 1.333333,
            },
        },
        behavior = { sleep = -0.10, nightActivity = 0.10 },
    },
})
