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

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local CoreDestDirector = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzDestinationDirector"

local function sortPoolDesc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return tostring(a.location.id) < tostring(b.location.id)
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
    local best, bestScore
    for _, candidate in ipairs(nearby) do
        local location = candidate.location
        if location.id ~= group.location.id and location.id ~= threatLocationID then
            local occupied = #Locations.GetGroupOccupants(location, group.id)
            local safe = (location.tags.SAFE and 80 or 0)
                + (location.tags.FRIENDLY and 45 or 0)
                - (tonumber(location.danger) or 0) * 1.5
                - occupied * 35 - candidate.distance * 0.025
            if not best or safe > bestScore
                or safe == bestScore and location.id < best.id
            then best, bestScore = location, safe end
        end
    end
    return best, best and "fallback_selected" or "no_fallback"
end

local MAP_MIN_X, MAP_MAX_X = 3000, 15000
local MAP_MIN_Y, MAP_MAX_Y = 1000, 13500

local function clampCoord(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function seededIndex(seedText, count)
    if count <= 1 then return 1 end
    local h = 17
    local s = tostring(seedText or "")
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 100003
    end
    return (h % count) + 1
end

-- Far-migration destination selector for fleeing looters & displaced squads.
-- Prefers distant safe locations (>= minDistance away from threat) with seeded
-- randomization among top candidates, and synthesizes a valid bounded far
-- waypoint if no pre-discovered AbstractLocation exists far enough away.
function Traversal.ChooseFarMigrationDestination(group, threatX, threatY, opts)
    if not group or not group.location then return nil, "invalid_group" end
    opts = type(opts) == "table" and opts or {}
    local tx = tonumber(threatX) or tonumber(group.location.x) or 8000
    local ty = tonumber(threatY) or tonumber(group.location.y) or 8000
    local minDist = tonumber(opts.minDistance) or 350
    local maxDist = tonumber(opts.maxDistance) or 1400
    local nowHours = Store and type(Store.WorldAgeHours) == "function" and Store.WorldAgeHours() or 0

    local pool = {}
    if Locations and type(Locations.GetNearby) == "function" then
        local wide = Locations.GetNearby(tx, ty, maxDist, 48) or {}
        for i = 1, #wide do
            local entry = wide[i]
            local loc = entry and entry.location
            local dist = tonumber(entry and entry.distance) or 0
            if loc and loc.id ~= group.location.id and dist >= minDist then
                local avoidedUntil = group.recentAvoidedLocations and group.recentAvoidedLocations[loc.id] or 0
                if avoidedUntil <= nowHours then
                    local occupied = Locations.GetGroupOccupants and #Locations.GetGroupOccupants(loc, group.id) or 0
                    local score = dist * 0.08
                        - (tonumber(loc.danger) or 0) * 1.5
                        - occupied * 40
                        + ((loc.tags and loc.tags.SAFE) and 50 or 0)
                    pool[#pool + 1] = { location = loc, score = score, distance = dist }
                end
            end
        end
    end

    if #pool > 0 then
        PCUtil.sort(pool, sortPoolDesc)
        local topCount = math.min(#pool, 5)
        local pick = seededIndex(tostring(group.id or "") .. ":" .. tostring(math.floor(nowHours * 10)), topCount)
        return pool[pick].location, "far_location_selected"
    end

    -- Synthetic bounded far waypoint along the away-bearing so migration never stalls.
    local gx = tonumber(group.location.x) or tx
    local gy = tonumber(group.location.y) or ty
    local dx, dy = gx - tx, gy - ty
    local len = math.sqrt(dx * dx + dy * dy)
    local angle
    if len < 1 then
        local idx = seededIndex(tostring(group.id or "") .. ":bearing", 360)
        angle = math.rad(idx)
    else
        local jitter = (seededIndex(tostring(group.id or "") .. ":jit", 61) - 31)
        angle = math.atan2(dy, dx) + math.rad(jitter)
    end
    local hop = minDist + seededIndex(tostring(group.id or "") .. ":hop", math.max(50, maxDist - minDist))
    local destX = math.floor(clampCoord(tx + math.cos(angle) * hop, MAP_MIN_X, MAP_MAX_X))
    local destY = math.floor(clampCoord(ty + math.sin(angle) * hop, MAP_MIN_Y, MAP_MAX_Y))
    local synthID = "far_migrate:" .. tostring(destX) .. ":" .. tostring(destY)
    local synth = {
        id = synthID,
        type = "MIGRATION_WAYPOINT",
        x = destX,
        y = destY,
        z = 0,
        danger = 0,
        tags = { SAFE = true, MIGRATION = true },
    }
    if Locations and type(Locations.Register) == "function" then
        pcall(Locations.Register, synth)
    end
    return synth, "far_waypoint_synthesized"
end
