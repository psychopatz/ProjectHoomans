-- ProjectHoomans drop-in live-body social reactions & grief enrichments.
-- Enriches PsychopatzCore.Performance.Animations entries with verified
-- ProjectHoomans zombie/bumped AnimSets (zero duplicate registries).

local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

-- 1. Verified single-NPC social gesture bumps on disk
local LIVE_REACTIONS = {
    {
        id = "greeting.wavehi",
        aliases = { "wavehi", "wavebye", "comehere", "followme" },
        live = { bump = "WaveHi", sceneId = "social.reaction.wavehi", durationMs = 2200, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.yes",
        aliases = { "yes", "thumbsup", "clap", "thankyou" },
        live = { bump = "Yes", sceneId = "social.reaction.yes", durationMs = 2000, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.no",
        aliases = { "no", "thumbsdown", "stop", "insult" },
        live = { bump = "No", sceneId = "social.reaction.no", durationMs = 2000, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.shrug",
        aliases = { "shrug" },
        live = { bump = "Shrug", sceneId = "social.reaction.shrug", durationMs = 2200, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.salute",
        aliases = { "salute", "salutecasual" },
        live = { bump = "SaluteCasual", sceneId = "social.reaction.salute_casual", durationMs = 2200, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.salute_formal",
        aliases = { "saluteformal" },
        portrait = { state = "salute" },
        live = { bump = "SaluteFormal", sceneId = "social.reaction.salute_formal", durationMs = 2400, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.surrender",
        aliases = { "surrender" },
        live = { bump = "Surrender", sceneId = "social.surrender", durationMs = 5000, priority = 80, blocking = true, repeatMode = "loop" },
    },
    {
        id = "reaction.freeze",
        aliases = { "freeze", "spooked" },
        live = { bump = "Spooked1", sceneId = "social.reaction.spooked", durationMs = 2000, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.exhausted",
        aliases = { "exhausted" },
        live = { bump = "Exhausted", sceneId = "social.reaction.exhausted", durationMs = 2600, priority = 15, blocking = false, repeatMode = "once" },
    },
    {
        id = "reaction.wipebrow",
        aliases = { "wipebrow" },
        live = { bump = "WipeBrow", sceneId = "social.reaction.wipe_brow", durationMs = 1800, priority = 15, blocking = false, repeatMode = "once" },
    },
}

for i = 1, #LIVE_REACTIONS do
    local r = LIVE_REACTIONS[i]
    Animations.Register(r.id, {
        kind = "solo",
        aliases = r.aliases,
        portrait = r.portrait,
        live = r.live,
    })
end

-- 2. Enrich Core's shared solo crying expressions with PH live bumped scenes
Animations.Register("social.cry_standing_quiet", {
    live = {
        bump = "CryStandingQuiet",
        sceneId = "social.cry_standing_quiet",
        category = "social",
        pool = "social_cry_standing",
        weight = 1,
        durationMs = 3800,
        priority = 35,
        blocking = false,
        repeatMode = "once",
    },
})

Animations.Register("social.cry_standing_sob", {
    live = {
        bump = "CryStandingSob",
        sceneId = "social.cry_standing_sob",
        category = "social",
        pool = "social_cry_standing",
        weight = 1,
        durationMs = 4800,
        priority = 40,
        blocking = true,
        repeatMode = "once",
    },
})

Animations.Register("social.cry_crouch_huddle", {
    live = {
        bump = "CryCrouchHuddle",
        sceneId = "social.cry_crouch_huddle",
        category = "social",
        pool = "social_cry_low",
        weight = 1,
        durationMs = 5000,
        priority = 45,
        blocking = true,
        repeatMode = "loop",
        keepManagedUseless = true,
    },
})

Animations.Register("social.cry_kneel_collapse", {
    live = {
        bump = "CryKneelCollapse",
        sceneId = "social.cry_kneel_collapse",
        category = "social",
        pool = "social_cry_low",
        weight = 1,
        durationMs = 5600,
        priority = 50,
        blocking = true,
        repeatMode = "loop",
        keepManagedUseless = true,
    },
})

return true
