-- Base and social animation scene registrations.

PNC = PNC or {}
PNC.AnimationScenes = PNC.AnimationScenes or {}
local Scenes = PNC.AnimationScenes
local EAT_STEPS = {
    { id = "eat_1", bump = "Eat", durationMs = 3000 },
    { id = "eat_2", bump = "Eat", durationMs = 3000 },
    { id = "eat_3", bump = "Eat", durationMs = 3000 },
    { id = "wipe_brow", bump = "WipeBrow", durationMs = 1800 },
    { id = "wipe_head", bump = "WipeHead", durationMs = 1900 },
}
local DRINK_STEPS = {
    { id = "drink", bump = "Drink", durationMs = 3600 },
    { id = "wipe_brow", bump = "WipeBrow", durationMs = 1800 },
    { id = "wipe_head", bump = "WipeHead", durationMs = 1900 },
}

Scenes.Register("idle.shift_weight", {
    label = "Shift Weight",
    description = "A subtle weight-shift primitive.",
    bump = "ShiftWeight",
    durationMs = 2600,
    priority = 10,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
    },
})

Scenes.Register("idle.smell_bad", {
    label = "Notice Bad Smell",
    description = "A short unpleasant-smell primitive.",
    bump = "SmellBad",
    durationMs = 3200,
    priority = 10,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
    },
})

Scenes.Register("idle.smell_gag", {
    label = "Smell and Gag",
    description = "A stronger smell-and-gag primitive.",
    bump = "SmellGag",
    durationMs = 3000,
    priority = 10,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
    },
})

Scenes.Register("idle.sneeze", {
    label = "Sneeze",
    description = "A brief sneeze primitive.",
    bump = "Sneeze",
    durationMs = 2200,
    priority = 10,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
    },
})

Scenes.Register("idle.ambient", {
    label = "Ambient Idle Sequence",
    description = "A shuffled, interruptible queue of ambient idle primitives.",
    category = "idle",
    pool = "idle",
    weight = 1,
    priority = 10,
    sequenceMode = "shuffle",
    repeatMode = "loop",
    stepGapMs = 250,
    stepGapJitterMs = 350,
    steps = {
        {
            id = "shift_weight",
            bump = "ShiftWeight",
            durationMs = 2600,
        },
        {
            id = "smell_bad",
            bump = "SmellBad",
            durationMs = 3200,
        },
        {
            id = "smell_gag",
            bump = "SmellGag",
            durationMs = 3000,
        },
        {
            id = "sneeze",
            bump = "Sneeze",
            durationMs = 2200,
        },
    },
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("social.surrender", {
    label = "Surrender",
    description = "A persistent blocking surrender pose.",
    bump = "Surrender",
    priority = 80,
    repeatMode = "loop",
    blocking = true,
    interrupts = {
        movement = false,
        combat = true,
        externalBump = true,
    },
})

Scenes.Register("social.reaction.wavehi", {
    label = "Wave Hi",
    description = "A short conversational wave that never owns movement.",
    category = "social",
    bump = "WaveHi",
    durationMs = 2200,
    priority = 15,
    repeatMode = "once",
    blocking = false,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

local REACTION_SCENES = {
    { id = "social.reaction.yes", label = "Nod Yes", description = "Short affirmative nod.", bump = "Yes", durationMs = 2000 },
    { id = "social.reaction.no", label = "Shake No", description = "Short negative head shake.", bump = "No", durationMs = 2000 },
    { id = "social.reaction.shrug", label = "Shrug", description = "Short uncertain shrug.", bump = "Shrug", durationMs = 2200 },
    { id = "social.reaction.salute_casual", label = "Casual Salute", description = "Short casual salute.", bump = "SaluteCasual", durationMs = 2200 },
    { id = "social.reaction.salute_formal", label = "Formal Salute", description = "Short formal salute.", bump = "SaluteFormal", durationMs = 2400 },
    { id = "social.reaction.spooked", label = "Startled", description = "Brief startled freeze reaction.", bump = "Spooked1", durationMs = 2000 },
    { id = "social.reaction.exhausted", label = "Exhausted", description = "Brief exhausted slump reaction.", bump = "Exhausted", durationMs = 2600 },
    { id = "social.reaction.wipe_brow", label = "Wipe Brow", description = "Brief relief wipe-brow gesture.", bump = "WipeBrow", durationMs = 1800 },
}
for i = 1, #REACTION_SCENES do
    local entry = REACTION_SCENES[i]
    Scenes.Register(entry.id, {
        label = entry.label,
        description = entry.description,
        category = "social",
        bump = entry.bump,
        durationMs = entry.durationMs,
        priority = 15,
        repeatMode = "once",
        blocking = false,
        interrupts = {
            movement = true,
            combat = true,
            externalBump = true,
            abstract = true,
        },
    })
end

Scenes.Register("social.cry_standing_quiet", {
    label = "Cry (Standing - Quiet Weep)",
    description = "Standing quiet grief reaction wiping tears while talking or mourning.",
    category = "social",
    pool = "social_cry_standing",
    weight = 1,
    bump = "CryStandingQuiet",
    durationMs = 3800,
    priority = 35,
    repeatMode = "once",
    blocking = false,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("social.cry_standing_sob", {
    label = "Cry (Standing - Breakdown)",
    description = "Standing emotional breakdown with both hands over face and sobbing shoulders.",
    category = "social",
    pool = "social_cry_standing",
    weight = 1,
    bump = "CryStandingSob",
    durationMs = 4800,
    priority = 40,
    repeatMode = "once",
    blocking = true,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("social.cry_crouch_huddle", {
    label = "Cry (Crouching - Huddled)",
    description = "Sustained crouched huddle crying loop for prolonged mourning during conversation.",
    category = "social",
    pool = "social_cry_low",
    weight = 1,
    bump = "CryCrouchHuddle",
    durationMs = 5000,
    priority = 45,
    repeatMode = "loop",
    blocking = true,
    keepManagedUseless = true,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("social.cry_kneel_collapse", {
    label = "Cry (Kneeling - Devastated)",
    description = "Devastated kneeling grief loop with hands over face and heavy sobbing heaves.",
    category = "social",
    pool = "social_cry_low",
    weight = 1,
    bump = "CryKneelCollapse",
    durationMs = 5600,
    priority = 50,
    repeatMode = "loop",
    blocking = true,
    keepManagedUseless = true,
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("suicide.handgun", {
    label = "Suicide (Handgun 1)",
    description = "Immersive Suicide handgun variant 1 (Bob_Suicide_Handgun).",
    category = "suicide",
    pool = "suicide_handgun",
    weight = 1,
    bump = "SuicideHandgun",
    durationMs = 2200,
    priority = 90,
    repeatMode = "once",
    blocking = true,
    props = {
        primary = "Base.Pistol",
    },
    interrupts = {
        movement = false,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("suicide.handgun_02", {
    label = "Suicide (Handgun 2)",
    description = "Immersive Suicide handgun variant 2 (Bob_Suicide_Handgun02).",
    category = "suicide",
    pool = "suicide_handgun",
    weight = 1,
    bump = "SuicideHandgun02",
    durationMs = 2100,
    priority = 90,
    repeatMode = "once",
    blocking = true,
    props = {
        primary = "Base.Pistol",
    },
    interrupts = {
        movement = false,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("suicide.handgun_03", {
    label = "Suicide (Handgun 3)",
    description = "Immersive Suicide handgun variant 3 (Bob_Suicide_Handgun03).",
    category = "suicide",
    pool = "suicide_handgun",
    weight = 1,
    bump = "SuicideHandgun03",
    durationMs = 2000,
    priority = 90,
    repeatMode = "once",
    blocking = true,
    props = {
        primary = "Base.Pistol",
    },
    interrupts = {
        movement = false,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})

Scenes.Register("suicide.rifle", {
    label = "Suicide (Rifle)",
    description = "Immersive Suicide rifle variant (Bob_Suicide_Rifle).",
    category = "suicide",
    bump = "SuicideRifle",
    durationMs = 2400,
    priority = 90,
    repeatMode = "once",
    blocking = true,
    props = {
        primary = "Base.HuntingRifle",
    },
    interrupts = {
        movement = false,
        combat = true,
        externalBump = true,
        abstract = true,
    },
})


Scenes.Internal = Scenes.Internal or {}
Scenes.Internal.EAT_STEPS = EAT_STEPS
Scenes.Internal.DRINK_STEPS = DRINK_STEPS

return Scenes
