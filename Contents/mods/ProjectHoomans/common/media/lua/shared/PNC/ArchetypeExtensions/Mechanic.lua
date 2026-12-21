local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("mechanic") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("mechanic", {
    extensions = {
        ["pnc.role"] = {
            type = "survivor",
            defaultForFaction = "colonist",
            allowedJobs = {
                FollowOwner = true,
                GuardAnchor = true,
                PatrolRoute = true,
                WorkshopWorker = true,
            },
        },
    },
})
