-- Built-in NPC physiology, behavior, and temperament trait definitions.
-- Combat traits live in PNC_NPCTraitDefinitions_Combat.lua.
local Traits = PNC.NPCTraits
local Internal = Traits.Internal
local register = Internal.Register
local PLACEHOLDER_ICON = Internal.PlaceholderIcon

register({
    id = "pnc_heavysleeper",
    cost = -3,
    labelKey = "UI_PNC_Trait_HeavySleeper",
    descriptionKey = "UI_PNC_Trait_HeavySleeper_Description",
    iconPath = "media/ui/Traits/trait_pnc_heavysleeper.png",
    source = "physiology",
    generation = { group = "fatigue", weight = 12 },
    excludes = { "pnc_light_sleeper" },
    effects = {
        needs = {
            fatigue = { awakeMultiplier = 1.10, sleepingMultiplier = 0.847457 },
            sleepPolicy = {
                actionThresholdMultiplier = 0.95,
                wakeThresholdMultiplier = 0.75,
                recoveryMultiplier = 0.80,
            },
        },
        behavior = { sleep = 0.10, nightActivity = -0.10 },
    },
})

register({
    id = "pnc_hemophiliac",
    cost = -4,
    labelKey = "UI_PNC_Trait_ThinBlood",
    descriptionKey = "UI_PNC_Trait_ThinBlood_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "physiology",
    generation = { group = "constitution", weight = 6 },
    excludes = { "pnc_hardy" },
    effects = { personality = { bravery = -0.04 } },
})

register({
    id = "pnc_slow_healer",
    cost = -3,
    labelKey = "UI_PNC_Trait_SlowMender",
    descriptionKey = "UI_PNC_Trait_SlowMender_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "physiology",
    generation = { group = "constitution", weight = 7 },
    excludes = { "pnc_hardy" },
    effects = {},
})

register({
    id = "pnc_bad_back",
    cost = -4,
    labelKey = "UI_PNC_Trait_BadBack",
    descriptionKey = "UI_PNC_Trait_BadBack_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "physiology",
    generation = { group = "fatigue", weight = 7 },
    excludes = { "pnc_secondwind" },
    effects = { needs = { fatigue = { awakeMultiplier = 1.12 } } },
})

register({
    id = "pnc_glass_jaw",
    cost = -4,
    labelKey = "UI_PNC_Trait_Frail",
    descriptionKey = "UI_PNC_Trait_Frail_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "physiology",
    generation = { group = "constitution", weight = 6 },
    excludes = { "pnc_hardy", "pnc_veteran" },
    effects = { personality = { bravery = -0.06 } },
})

register({
    id = "pnc_slacker",
    cost = -3,
    labelKey = "UI_PNC_Trait_WorkShy",
    descriptionKey = "UI_PNC_Trait_WorkShy_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "behavior",
    generation = { group = "tempo", weight = 8 },
    excludes = { "pnc_busyhands" },
    effects = {
        behavior = { work = -0.18, recreation = 0.16 },
        conditions = {
            boredom = { positiveMultiplier = 1.35, negativeMultiplier = 0.90 },
        },
    },
})

register({
    id = "pnc_abrasive",
    cost = -2,
    labelKey = "UI_PNC_Trait_Abrasive",
    descriptionKey = "UI_PNC_Trait_Abrasive_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "behavior",
    excludes = { "pnc_friendly" },
    speechStyle = { hostility = 0.10, warmth = -0.12, openness = -0.06 },
    effects = {
        personality = { sociability = -0.10, forgiveness = -0.12 },
        behavior = { socialConflict = 0.16, socialInteraction = -0.10 },
    },
})

register({
    id = "pnc_gloom_prone",
    cost = -3,
    labelKey = "UI_PNC_Trait_Melancholic",
    descriptionKey = "UI_PNC_Trait_Melancholic_Description",
    iconPath = PLACEHOLDER_ICON,
    source = "temperament",
    generation = { group = "nerves", weight = 8 },
    excludes = { "pnc_ironnerves" },
    speechStyle = { warmth = -0.05, verbosity = -0.06 },
    effects = {
        personality = { bravery = -0.04 },
        conditions = {
            unhappiness = { positiveMultiplier = 1.40, negativeMultiplier = 0.75 },
            stress = { positiveMultiplier = 1.15, negativeMultiplier = 0.90 },
        },
    },
})

return Traits
