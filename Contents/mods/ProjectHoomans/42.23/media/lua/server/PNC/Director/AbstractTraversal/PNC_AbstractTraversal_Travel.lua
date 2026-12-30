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
local CoreGroupTravel = require
    "PNC/Core/Director/PNC_CoreGroupTraversalBridge"
local TravelConditions = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local GroupJourney = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"
local RoutePlanner = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local WorldEvents = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
local SettlementOps = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local RosterPool = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local ResourceUpkeep = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep"
local ScopedWorldEvents = require
    "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"

local function addCarriedYield(group, yieldTable)
    if type(group) ~= "table" or type(yieldTable) ~= "table" then return 0 end
    group.carriedYield = type(group.carriedYield) == "table" and group.carriedYield or {}
    local added = 0
    for i = 1, #RosterPool.RESOURCE_KEYS do
        local key = RosterPool.RESOURCE_KEYS[i]
        local amt = math.max(0, tonumber(yieldTable[key]) or 0)
        if amt > 0 then
            group.carriedYield[key] = (tonumber(group.carriedYield[key]) or 0) + amt
            added = added + amt
        end
    end
    group.carriedSupplies = (tonumber(group.carriedSupplies) or 0) + added
    return added
end

function Traversal.CalculateTravelHours(group, target)
    local dx, dy = target.x - group.location.x, target.y - group.location.y
    local distance = math.sqrt(dx * dx + dy * dy)
    local needs = Groups.GetNeeds(group) or {}
    local fatigue = math.max(0, math.min(1,
        tonumber(needs.fatigue) or 0
    ))
    local fatigueModifier = 1 - fatigue * 0.35
    local cond = TravelConditions and TravelConditions.Evaluate
        and TravelConditions.Evaluate() or nil
    local envModifier = cond and tonumber(cond.speedMultiplier) or 1.0
    local speed = Config.TRAVEL_SPEED_TILES_PER_HOUR * fatigueModifier * envModifier
    return math.max(Config.MIN_TRAVEL_HOURS,
        math.min(Config.MAX_TRAVEL_HOURS, distance / math.max(1, speed))), distance
end

-- Opportunistically pause a traveling group in a nearby building or wilderness
-- clearing during storms, rainy nights, or clear nights (for non-nocturnal
-- archetypes like Traders, Scavengers, and Refugees).
function Traversal.EvaluateWeatherShelter(group, at, envOverride)
    if type(group) ~= "table" or group.state ~= "TRAVELING"
        or type(group.journey) ~= "table" or group.journey.state ~= "en_route"
    then
        return false, "not_en_route"
    end
    local cond = nil
    if TravelConditions and type(TravelConditions.EvaluateForArchetype) == "function" then
        cond = TravelConditions.EvaluateForArchetype(group.groupType, envOverride)
    elseif TravelConditions and type(TravelConditions.Evaluate) == "function" then
        cond = TravelConditions.Evaluate(envOverride)
    end
    if not cond or cond.shouldSeekShelter ~= true then
        group.shelteringForWeather = nil
        return false, "weather_clear"
    end
    if group.shelteringForWeather == true then
        return false, "already_sheltered"
    end
    local gx = tonumber(group.journey.x) or (group.location and tonumber(group.location.x)) or 0
    local gy = tonumber(group.journey.y) or (group.location and tonumber(group.location.y)) or 0
    local shelterPos = nil
    local resolver = PNC.CommunitySiteResolver
    if resolver and type(resolver.FindAvailableNear) == "function" then
        local site = resolver.FindAvailableNear(gx, gy, 0, 60)
        if type(site) == "table" and type(site.home) == "table" then
            shelterPos = {
                x = site.home.x,
                y = site.home.y,
                z = site.home.z or 0,
                kind = "building",
            }
        end
    end
    if not shelterPos and RoutePlanner and type(RoutePlanner.SelectNextScavengePOI) == "function" then
        local poi = RoutePlanner.SelectNextScavengePOI(gx, gy, {
            minDistance = 0,
            maxDistance = 90,
            sectorRadius = 0,
            worldAgeHours = at,
        })
        if poi then
            shelterPos = {
                x = poi.x,
                y = poi.y,
                z = poi.z or 0,
                kind = poi.kind == "wilderness" and "wilderness_camp" or "building_poi",
            }
        end
    end
    local waitHours = tonumber(cond.recommendedWaitHours) or 1.5
    if GroupJourney and type(GroupJourney.SetShelterWait) == "function" then
        GroupJourney.SetShelterWait(group.journey, waitHours, shelterPos, cond.reason)
    else
        group.journey.state = "waiting"
        group.journey.waitRemainingHours = waitHours
    end
    if cond.shouldCampNight == true then
        local needs = Groups and type(Groups.GetNeeds) == "function" and Groups.GetNeeds(group) or nil
        if type(needs) == "table" then
            needs.fatigue = math.max(0, (tonumber(needs.fatigue) or 0) - 0.55)
        end
        if type(group.resources) == "table" then
            group.resources.food = math.max(0, (tonumber(group.resources.food) or 0) - 4)
            group.resources.water = math.max(0, (tonumber(group.resources.water) or 0) - 4)
        end
        if WorldEvents and type(WorldEvents.Publish) == "function" then
            local cx = shelterPos and shelterPos.x or gx
            local cy = shelterPos and shelterPos.y or gy
            WorldEvents.Publish({
                id = "camp_remains:" .. tostring(group.id) .. ":" .. tostring(math.floor(tonumber(at) or 0)),
                kind = "CAMP_REMAINS",
                ownerMod = "ProjectHoomans",
                x = cx,
                y = cy,
                z = shelterPos and shelterPos.z or 0,
                createdAt = tonumber(at) or 0,
                ttlHours = 12,
                summary = tostring(group.groupType or "Travelers") .. " camped here overnight",
                tags = { camp_remains = true },
            }, tonumber(at) or 0)
        end
    end
    group.shelteringForWeather = true
    group.diagnostics = group.diagnostics or {}
    group.diagnostics.weatherShelter = {
        at = tonumber(at) or 0,
        reason = cond.reason,
        isNightCamp = cond.shouldCampNight == true,
        waitHours = waitHours,
        inBuilding = shelterPos ~= nil and shelterPos.kind ~= "wilderness_camp",
    }
    return true, cond.reason
end

-- En-route house/clearing pit stop: when a group pauses at a tagged pit_stop_poi
-- or pit_stop_wilderness waypoint, it replenishes its own abstracted supplies,
-- records depletion in Core ScavengeLedger (so other groups branch out), and
-- adds carriedSupplies for scavengers returning to their home settlement.
function Traversal.ProcessEnRoutePitStop(group, at)
    if type(group) ~= "table" or group.state ~= "TRAVELING"
        or type(group.journey) ~= "table" or group.journey.state ~= "waiting"
        or group.shelteringForWeather == true
    then
        return false, "not_pit_stop"
    end
    local route = group.journey.route
    local pts = type(route) == "table" and route.points or nil
    local segIdx = math.floor(tonumber(group.journey.segmentIndex) or 1)
    -- Journey.Advance increments segmentIndex before entering "waiting", so
    -- pts[segIdx] is the exact pit-stop waypoint the group is currently paused at.
    local wp = type(pts) == "table" and pts[segIdx] or nil
    if type(wp) ~= "table"
        or (wp.tag ~= "pit_stop_poi" and wp.tag ~= "pit_stop_wilderness")
    then
        return false, "waypoint_not_pit_stop"
    end
    if group._lastPitStopIndex == segIdx then
        return false, "pit_stop_already_processed"
    end
    group._lastPitStopIndex = segIdx
    at = tonumber(at) or Store.WorldAgeHours()

    if ScavengeLedger and type(ScavengeLedger.RecordScavenge) == "function" then
        ScavengeLedger.RecordScavenge(wp.x, wp.y, 0.45, at)
    end
    if CorridorGraph and type(CorridorGraph.RecordTrafficHeat) == "function"
        and (group.groupType == "TRADER" or group.groupType == "SCAVENGER")
    then
        CorridorGraph.RecordTrafficHeat(wp.x, wp.y, 0.50, at)
    end
    local agg = ScopedWorldEvents and type(ScopedWorldEvents.AggregateEffects) == "function"
        and ScopedWorldEvents.AggregateEffects({ factionID = group.factionId }, at) or nil
    local effects = agg and agg.effects or nil
    local pitYield = RosterPool.ComputeRunYield(group.memberIds, 24, effects)
    ResourceUpkeep.ApplyYield(group, pitYield, false)
    if group.homeCommunityId or group.groupType == "SCAVENGER" then
        local scavYield = RosterPool.ComputeRunYield(group.memberIds, 12, effects)
        addCarriedYield(group, scavYield)
    end
    local gType = string.upper(tostring(group.groupType or ""))
    if (gType == "TRADER" or gType == "CARAVAN")
        and SettlementOps and type(SettlementOps.AddTraderAbstractStock) == "function"
    then
        -- Restock trader's separate abstract trade pool (exempt from physical carry-weight cap).
        SettlementOps.AddTraderAbstractStock(group, 10, "pit_stop_scavenge", at)
    end
    return true, wp.tag
end

function Traversal.Begin(groupOrID, targetOrID, at)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    local target = type(targetOrID) == "table" and targetOrID
        or Locations.Get(targetOrID)
    at = tonumber(at) or Store.WorldAgeHours()
    if not group or not target then return false, "invalid_travel" end
    if group.state == "TRAVELING" then return false, "already_traveling" end
    if group.location.id == target.id then return false, "already_there" end
    local hours, distance = Traversal.CalculateTravelHours(group, target)
    local journey, journeyReason =
        CoreGroupTravel.Begin(group, target, hours, at)
    if not journey then
        return false, journeyReason or "group_journey_start_failed"
    end
    Locations.Depart(group, at)
    group.targetLocation = Locations.Ref(target)
    group.diagnostics = group.diagnostics or {}
    group.diagnostics.travel = { from = group.location.id, to = target.id,
        distance = distance, travelHours = hours }
    Groups.SetState(group, "TRAVELING", at, journey.eta or (at + hours))
    Store.Emit("GROUP_DESTINATION_SELECTED", { groupId = group.id,
        fromLocationId = group.location.id, targetLocationId = target.id,
        arrivalAt = journey.eta or (at + hours) })
    return true, "travel_started"
end

-- Strengthened far-migration entrypoint for fleeing looters and displaced squads.
function Traversal.BeginFarMigration(groupOrID, opts, at)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    opts = type(opts) == "table" and opts or {}
    at = tonumber(at) or Store.WorldAgeHours()
    if not group or not group.location then return false, "invalid_group" end

    if group.state == "TRAVELING" and group.journey and CoreGroupTravel and CoreGroupTravel.Cancel then
        CoreGroupTravel.Cancel(group, "rerouted_far_migration")
        group.targetLocation = nil
        Groups.SetState(group, "IDLE", at, at)
    end

    group.recentAvoidedLocations = group.recentAvoidedLocations or {}
    if group.location.id then
        group.recentAvoidedLocations[group.location.id] = at + (tonumber(opts.avoidHours) or 24)
    end
    group.mission = "FLEE_MIGRATE"

    local target, pickReason = Traversal.ChooseFarMigrationDestination(
        group,
        opts.threatX or group.location.x,
        opts.threatY or group.location.y,
        opts
    )
    if not target then
        return false, pickReason or "no_far_destination"
    end
    local ok, reason = Traversal.Begin(group, target, at)
    return ok, ok and (pickReason or reason) or reason
end

local function syncMemberToRendezvous(memberId, rv)
    if not memberId or type(rv) ~= "table" then return end
    local rec = PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(memberId) or nil
    if not rec or rec.alive == false then return end
    local live = PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(memberId) or nil
    if live or rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "LIVE") then
        return
    end
    rec.x, rec.y, rec.z = rv.x, rv.y, rv.z or 0
    rec.anchorX, rec.anchorY, rec.anchorZ = rv.x, rv.y, rv.z or 0
    if PNC.SpatialIndex and type(PNC.SpatialIndex.UpdateNPC) == "function" then
        PNC.SpatialIndex.UpdateNPC(rec)
    end
    if PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(rec, "abstract_rendezvous_regroup")
    end
end

function Traversal.CompleteRendezvousRegroup(groupOrID, at)
    local group = type(groupOrID) == "table" and groupOrID or Groups.Get(groupOrID)
    at = tonumber(at) or Store.WorldAgeHours()
    if not group or type(group.rendezvous) ~= "table" then
        return false, "no_rendezvous"
    end
    local rv = group.rendezvous
    group.rendezvous = nil
    group.location = {
        id = "rendezvous:" .. tostring(group.id),
        type = "RENDEZVOUS",
        name = "Rendezvous",
        x = rv.x,
        y = rv.y,
        z = rv.z or 0,
    }
    if Groups.SynchronizeMembersAtLocation then
        Groups.SynchronizeMembersAtLocation(group)
    end
    Store.Emit("ABSTRACT_GROUP_REGROUPED", {
        groupId = group.id,
        x = rv.x,
        y = rv.y,
        z = rv.z or 0,
    })
    return Traversal.BeginFarMigration(group, {
        threatX = rv.threatX,
        threatY = rv.threatY,
        minDistance = rv.minDistance,
        maxDistance = rv.maxDistance,
    }, at)
end

-- Coordinates fleeing squadmates into a shared rendezvous before resuming
-- grouped abstract traversal so squads regroup instead of migrating piecemeal.
function Traversal.BeginRendezvousRegroup(groupOrID, opts, at)
    local group = type(groupOrID) == "table" and groupOrID or Groups.Get(groupOrID)
    opts = type(opts) == "table" and opts or {}
    at = tonumber(at) or Store.WorldAgeHours()
    if not group then return false, "invalid_group" end

    local rv = group.rendezvous
    if type(rv) ~= "table" then
        if group.state == "TRAVELING" and group.journey and CoreGroupTravel and CoreGroupTravel.Cancel then
            CoreGroupTravel.Cancel(group, "rerouted_rendezvous_regroup")
            group.targetLocation = nil
        end
        local baseX = tonumber(opts.memberX) or (group.location and tonumber(group.location.x)) or 0
        local baseY = tonumber(opts.memberY) or (group.location and tonumber(group.location.y)) or 0
        local baseZ = tonumber(opts.memberZ) or (group.location and tonumber(group.location.z)) or 0
        local tx = tonumber(opts.threatX)
        local ty = tonumber(opts.threatY)
        local rx, ry = baseX, baseY
        if tx ~= nil and ty ~= nil then
            local dx, dy = baseX - tx, baseY - ty
            local dist = math.sqrt(dx * dx + dy * dy)
            local targetDist = 65
            if dist < targetDist then
                local ux, uy = 1, 0
                if dist > 0.01 then ux, uy = dx / dist, dy / dist end
                rx = math.floor(tx + ux * targetDist + 0.5)
                ry = math.floor(ty + uy * targetDist + 0.5)
            end
        end
        local timeoutHours = math.max(0.25, tonumber(opts.timeoutHours) or 1.5)
        rv = {
            x = rx,
            y = ry,
            z = baseZ,
            threatX = tx or baseX,
            threatY = ty or baseY,
            minDistance = opts.minDistance,
            maxDistance = opts.maxDistance,
            startedAt = at,
            timeoutAt = at + timeoutHours,
            membersArrived = {},
        }
        group.rendezvous = rv
        group.location = {
            id = "rendezvous:" .. tostring(group.id),
            type = "RENDEZVOUS",
            name = "Rendezvous",
            x = rx,
            y = ry,
            z = baseZ,
        }
        Groups.SetMission(group, "REGROUP", at, true)
        Groups.SetState(group, "WAITING", at, rv.timeoutAt)
    end

    if opts.memberId then
        rv.membersArrived[tostring(opts.memberId)] = true
        syncMemberToRendezvous(opts.memberId, rv)
    end
    if opts.passengerId then
        rv.membersArrived[tostring(opts.passengerId)] = true
        syncMemberToRendezvous(opts.passengerId, rv)
    end

    if not Groups.HasLiveMembers(group) then
        local ok, reason = Traversal.CompleteRendezvousRegroup(group, at)
        return ok, ok and "rendezvous_regrouped_migrating" or reason
    end
    return true, "rendezvous_waiting"
end


require "PNC/Director/AbstractTraversal/PNC_AbstractTraversal_Arrival"
