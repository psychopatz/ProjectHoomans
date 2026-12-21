local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("provisioner") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("provisioner", {
    extensions = {
        ["pnc.role"] = {
            type = "survivor",
            defaultForFaction = "colonist",
            allowedJobs = {
                FollowOwner = true,
                GuardAnchor = true,
                PatrolRoute = true,
            },
        },
    },
})
