-- ProjectHoomans drop-in paired 2-actor Puppet Opera social act registrations.
-- Registers into PsychopatzCore.Performance.Animations with kind = "paired".

local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local PAIRS = {
    { id = "social.kiss",          aliases = { "kiss", "social_kiss" },                   event = "social_kiss",          durationMs = 4200, label = "Romantic Kiss" },
    { id = "social.kiss_short",    aliases = { "kiss_short", "social_kiss_short" },       event = "social_kiss_short",    durationMs = 2200, label = "Short Peck Kiss" },
    { id = "social.kiss_long",     aliases = { "kiss_long", "social_kiss_long" },         event = "social_kiss_long",     durationMs = 6400, label = "Long Passionate Kiss" },
    { id = "social.kiss_forehead", aliases = { "kiss_forehead", "social_kiss_forehead" }, event = "social_kiss_forehead", durationMs = 3800, label = "Forehead Kiss" },
    { id = "social.hug",           aliases = { "hug", "social_hug" },                     event = "social_hug",           durationMs = 2600, label = "Warm Embrace Hug" },
}

for i = 1, #PAIRS do
    local p = PAIRS[i]
    Animations.Register(p.id, {
        kind = "paired",
        label = p.label,
        aliases = p.aliases,
        durationMs = p.durationMs,
        choreography = {
            event = p.event,
            requiresPhysicalContact = true,
            durationMs = p.durationMs,
        },
    })
end

return true
