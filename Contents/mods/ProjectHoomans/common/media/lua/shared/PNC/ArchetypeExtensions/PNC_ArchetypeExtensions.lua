-- Consolidated ProjectHoomans archetype role extensions.
-- Extends PsychopatzCore base archetypes with PNC faction/job policy metadata.

local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

local EXTENSIONS = {
    {
        id = "builder",
        coreModule = "PsychopatzCore/Definitions/Archetypes/Builder",
        role = {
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
    {
        id = "general",
        coreModule = "PsychopatzCore/Definitions/Archetypes/General",
        role = {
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
    {
        id = "mechanic",
        coreModule = "PsychopatzCore/Definitions/Archetypes/Mechanic",
        role = {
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
    {
        id = "medic",
        coreModule = "PsychopatzCore/Definitions/Archetypes/Medic",
        role = {
            type = "survivor",
            defaultForFaction = "colonist",
            allowedJobs = {
                FollowOwner = true,
                GuardAnchor = true,
                PatrolRoute = true,
                Researcher = true,
                MedicalCare = true,
            },
        },
    },
    {
        id = "provisioner",
        coreModule = "PsychopatzCore/Definitions/Archetypes/Provisioner",
        role = {
            type = "survivor",
            defaultForFaction = "colonist",
            allowedJobs = {
                FollowOwner = true,
                GuardAnchor = true,
                PatrolRoute = true,
            },
        },
    },
    {
        id = "scavenger",
        coreModule = "PsychopatzCore/Definitions/Archetypes/Scavenger",
        role = {
            type = "raider",
            defaultForFaction = "hostile",
            allowedJobs = {
                RoamArea = true,
                HuntNearestPlayer = true,
                EngageTarget = true,
            },
        },
    },
}

local CORE_LOADERS = {
    builder = function() require "PsychopatzCore/Definitions/Archetypes/Builder" end,
    general = function() require "PsychopatzCore/Definitions/Archetypes/General" end,
    mechanic = function() require "PsychopatzCore/Definitions/Archetypes/Mechanic" end,
    medic = function() require "PsychopatzCore/Definitions/Archetypes/Medic" end,
    provisioner = function() require "PsychopatzCore/Definitions/Archetypes/Provisioner" end,
    scavenger = function() require "PsychopatzCore/Definitions/Archetypes/Scavenger" end,
}

for _, spec in ipairs(EXTENSIONS) do
    if not Actors.Archetypes:Get(spec.id) and CORE_LOADERS[spec.id] then
        CORE_LOADERS[spec.id]()
    end
    Actors.Archetypes:Extend(spec.id, {
        extensions = {
            ["pnc.role"] = spec.role,
        },
    })
end

return EXTENSIONS
