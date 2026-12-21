local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("general") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("general", {
    extensions = {
        ["pnc.role"] = {
            type = "survivor",
            defaultForFaction = "colonist",
            allowedJobs = {
                FollowOwner = true,
                GuardAnchor = true,
                PatrolRoute = true,
                Researcher = true,
                WorkshopWorker = true,
                Constructor = true,
            },
        },
    },
})
