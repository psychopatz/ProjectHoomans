if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Traversal = PNC.AbstractTraversal
local H = Traversal.Internal
local Store = PNC.HoomansWorldView
local Groups = PNC.AbstractGroups
local Locations = PNC.AbstractLocations
local Encounters = PNC.AbstractEncounters
local Actions = PNC.AbstractActions
local ResourceNeeds = PNC.AbstractResourceNeeds
local Config = PNC.DirectorConfig
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local RoutePlanner = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local Diplomacy = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiplomacy"

local CoreDestDirector = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzDestinationDirector"

local function countLocationOccupants(loc, excludeGroupID)
    if Locations and type(Locations.GetGroupOccupants) == "function" then
        return #(Locations.GetGroupOccupants(loc, excludeGroupID) or {})
    end
    return 0
end

function H.ResourceValue(group, location)
    return ResourceNeeds.ValuePotential(group, location.resourcePotential or {})
end

function Traversal.ScoreDestination(group, location, distance)
    local tuning = Config.GetArchetype(group.groupType)
    local nowHours = Store.WorldAgeHours()
    local total, rawComponents = CoreDestDirector.ScoreDestination(group, location, distance, {
        worldAgeHours = nowHours,
        mobilityProfile = tuning,
        resourceValueFn = H.ResourceValue,
    })
    -- Map Core's standard component keys cleanly while preserving diagnostics shape.
    local components = {
        resources = rawComponents["core.resources"] or 0,
        resourceNeeds = rawComponents["core.resources_detail"],
        distance = rawComponents["core.distance"] or 0,
        danger = rawComponents["core.danger"] or 0,
        unvisited = rawComponents["core.unvisited"] or 0,
        tags = rawComponents["core.tags"] or 0,
        scavenged = rawComponents["core.scavenge_depletion"] or 0,
        recentThreat = rawComponents["core.recent_threat"] or 0,
        mission = rawComponents["core.mission_and_home"] or 0,
        looterRaid = rawComponents["core.looter_raid"],
        tradeDemand = rawComponents["core.trader_shortage_demand"],
        desperation = rawComponents["core.desperation"],
        final = total,
    }
    -- Preserve any external/addon scorer contributions (e.g. DynamicTrading).
    for k, v in pairs(rawComponents) do
        if type(v) == "number" and components[k] == nil and k ~= "final"
            and string.sub(k, 1, 5) ~= "core."
        then
            components[k] = v
        end
    end
    return total, components
end

function Traversal.ChooseDestination(group)
    if not group or not group.location then return nil, "invalid_group" end
    Locations.DiscoverLoadedNear(group.location.x, group.location.y,
        group.location.z, Config.DESTINATION_QUERY_RADIUS,
        Config.LOADED_BUILDING_DISCOVERY_LIMIT)
    local nearby = Locations.GetNearby(group.location.x, group.location.y,
        Config.DESTINATION_QUERY_RADIUS, Config.DESTINATION_CANDIDATE_LIMIT)
    local tuning = Config.GetArchetype(group.groupType)
    local best, reason, evaluations = CoreDestDirector.ChooseDestination(group, {
        candidates = nearby,
        worldAgeHours = Store.WorldAgeHours(),
        mobilityProfile = tuning,
        resourceValueFn = H.ResourceValue,
        allowFallbacks = true,
        recordDiagnostics = true,
    })
    if best and best.synthesized == true and Locations and type(Locations.Register) == "function" then
        pcall(Locations.Register, best)
    end
    group.diagnostics = group.diagnostics or {}
    group.diagnostics.destinationEvaluations = evaluations
    return best, best and (reason or "selected") or "no_candidate"
end

function Traversal.ChooseFallback(group, threatLocationID)
    if not group or not group.location then return nil, "invalid_group" end
    local nearby = Locations.GetNearby(group.location.x, group.location.y,
        Config.DESTINATION_QUERY_RADIUS, Config.DESTINATION_CANDIDATE_LIMIT)
    return CoreDestDirector.ChooseFallback(group, threatLocationID, {
        candidates = nearby,
        occupantsFn = countLocationOccupants,
    })
end

-- Far-migration destination selector for fleeing looters & displaced squads.
-- Delegates candidate scoring and bounded synthetic fallback to Core.DestinationDirector.
function Traversal.ChooseFarMigrationDestination(group, threatX, threatY, opts)
    if not group or not group.location then return nil, "invalid_group" end
    opts = type(opts) == "table" and opts or {}
    local tx = tonumber(threatX) or tonumber(group.location.x) or 8000
    local ty = tonumber(threatY) or tonumber(group.location.y) or 8000
    local minDist = tonumber(opts.minDistance) or 350
    local maxDist = tonumber(opts.maxDistance) or 1400
    local nowHours = Store and type(Store.WorldAgeHours) == "function" and Store.WorldAgeHours() or 0
    local wide = (Locations and type(Locations.GetNearby) == "function")
        and (Locations.GetNearby(tx, ty, maxDist, 48) or {}) or {}

    local dest, reason = CoreDestDirector.ChooseFarMigration(
        group,
        { x = tx, y = ty },
        minDist,
        tostring(group.id or ""),
        {
            candidates = wide,
            maxDistance = maxDist,
            worldAgeHours = nowHours,
            occupantsFn = countLocationOccupants,
            originFromThreat = true,
            syntheticPrefix = "far_migrate",
            syntheticType = "MIGRATION_WAYPOINT",
            syntheticTags = { SAFE = true, MIGRATION = true },
            syntheticReason = "far_waypoint_synthesized",
        }
    )
    if dest and dest.synthesized == true and Locations and type(Locations.Register) == "function" then
        pcall(Locations.Register, dest)
    end
    return dest, reason
end
