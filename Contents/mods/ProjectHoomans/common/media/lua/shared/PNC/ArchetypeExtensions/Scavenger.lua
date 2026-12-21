local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("scavenger") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("scavenger", {
    extensions = {
        ["pnc.role"] = {
            type = "raider",
            defaultForFaction = "hostile",
            allowedJobs = {
                RoamArea = true,
                HuntNearestPlayer = true,
                EngageTarget = true,
            },
        },
    },
})
