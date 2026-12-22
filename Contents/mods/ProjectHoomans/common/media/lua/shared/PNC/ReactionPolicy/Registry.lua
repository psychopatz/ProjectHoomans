-- Owner: ProjectHoomans  Package: ProjectHoomans.ReactionPolicy

PNC = PNC or {}
PNC.ReactionPolicy = PNC.ReactionPolicy or {}

local Registry = {
    schema = "psychopatz.reaction-policy.runtime-plan.v1",
    version = 1,
    owner = "ProjectHoomans",
    package = "ProjectHoomans.ReactionPolicy",
    fingerprint = "ab9b7d798c8df5933f4bbee80e275be1c9b31be841743c943cea87132763eacb",
    perceptionProfiles = {},
    reactions = {},
    agitationRules = {},
    barks = {},
}

local dom = require "PNC/ReactionPolicy/Policies/Reactivity"
for k, v in pairs(dom.perceptionProfiles or {}) do Registry.perceptionProfiles[k] = v end
for k, v in pairs(dom.reactions or {}) do Registry.reactions[k] = v end
for k, v in pairs(dom.agitationRules or {}) do Registry.agitationRules[k] = v end
for k, v in pairs(dom.barks or {}) do Registry.barks[k] = v end

function Registry.GetProfile(profileID)
    return Registry.perceptionProfiles[tostring(profileID or '')]
end

function Registry.GetReaction(reactionID)
    return Registry.reactions[tostring(reactionID or '')]
end

function Registry.GetBark(barkID)
    return Registry.barks[tostring(barkID or '')]
end

PNC.ReactionPolicy.Registry = Registry
return Registry
