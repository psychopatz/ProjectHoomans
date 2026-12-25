-- Live/abstract presence handoff for travel journeys (OnMaterialized and OnAbstracted).

local Service = PNC.Travel.Service
local Internal = Service.Internal
local Projection = PNC.Travel.Projection
local Const = PNC.Const or {}
local Live = Internal.Live
local clearLiveStallState = Live.ClearLiveStallState
local liveBodyPosition = Live.LiveBodyPosition

local function resolveTravelingGroupForRecord(record)
    if not record or not record.id or record.recruited == true then
        return nil
    end
    local groups = PNC.AbstractGroups
    if not groups or type(groups.FindByMember) ~= "function" then
        return nil
    end
    local group = groups.FindByMember(record.id)
    if type(group) ~= "table" or group.state ~= "TRAVELING" then
        return nil
    end
    local j = type(group.journey) == "table" and group.journey or nil
    if not j or (j.state ~= "en_route"
        and not (j.state == "paused" and j.pausedForLive == true))
    then
        return nil
    end
    return group
end

local function attachGroupJourneyHandoff(record, body)
    local bridge = PNC.CoreGroupTraversalBridge
    if not bridge or type(bridge.ExtractRemainingWaypoints) ~= "function" then
        return nil
    end
    local group = resolveTravelingGroupForRecord(record)
    if not group then
        return nil
    end
    local bx, by, bz = liveBodyPosition(record, body)
    local waypoints = bridge.ExtractRemainingWaypoints(group, bx, by, bz)
    if type(waypoints) ~= "table" or #waypoints == 0 then
        return nil
    end
    local dest = waypoints[#waypoints]
    local routePoints = {
        { x = bx, y = by, z = bz, tag = "origin" },
    }
    for i = 1, #waypoints do
        routePoints[#routePoints + 1] = waypoints[i]
    end
    local started = Service.Start and Service.Start(record, {
        origin = { x = bx, y = by, z = bz },
        destination = dest,
        route = routePoints,
        routeProvider = "corridor",
        ownerRef = "group_journey_handoff",
        speedProfile = "walk",
    }) or nil
    if type(started) == "table" then
        started.ephemeralGroupHandoff = true
        started.handoffGroupId = group.id
        if type(record.orderSpec) == "table" then
            record.orderSpec.ephemeralDefault = true
        end
        local diag = PNC.PerformanceScalingDiagnostics
        if diag and type(diag.IsPresenceTraversalAuditEnabled) == "function"
            and diag.IsPresenceTraversalAuditEnabled() == true
            and type(diag.LogPresenceTraversal) == "function"
        then
            diag.LogPresenceTraversal("group_journey_handoff_attached", {
                "npc=" .. tostring(record.id),
                "group=" .. tostring(group.id),
                "waypoints=" .. tostring(#waypoints),
                "dest=" .. tostring(math.floor(dest.x or 0)) .. "," .. tostring(math.floor(dest.y or 0)),
            })
        end
    end
    return started
end

local function attachScavengeBuildingGoal(record)
    if not record or not record.id or record.recruited == true then
        return false
    end
    if type(record.orderSpec) == "table" and record.orderSpec.ephemeralDefault ~= true then
        return false
    end
    local groups = PNC.AbstractGroups
    if not groups or type(groups.FindByMember) ~= "function" then
        return false
    end
    local group = groups.FindByMember(record.id)
    if type(group) ~= "table" or group.state == "TRAVELING" then
        return false
    end
    if group.mission ~= "SCAVENGE" and group.groupType ~= "SCAVENGER"
        and group.groupType ~= "LOOTER"
    then
        return false
    end
    local resolver = PNC.CommunitySiteResolver
    if not resolver or type(resolver.FindAvailableNear) ~= "function" then
        return false
    end
    local site = resolver.FindAvailableNear(
        tonumber(record.x) or 0,
        tonumber(record.y) or 0,
        tonumber(record.z) or 0,
        60
    )
    if type(site) ~= "table" or type(site.home) ~= "table" then
        return false
    end
    record.orderSpec = {
        kind = Const.ORDER_CAMP or "camp",
        x = site.home.x,
        y = site.home.y,
        z = site.home.z or 0,
        radius = math.max(8, tonumber(site.home.radius) or 12),
        ambientVisit = true,
        ephemeralDefault = true,
        scavengeMission = true,
    }
    return true
end

function Service.OnMaterialized(record)
    local journey = record and record.travel or nil
    local body
    if Service.IsFollowOwned and Service.IsFollowOwned(record) then
        return
    end
    body = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record and record.id) or nil
    if not journey then
        journey = attachGroupJourneyHandoff(record, body)
    end
    if not journey then
        attachScavengeBuildingGoal(record)
        return
    end
    clearLiveStallState(journey)
    Service.Advance(record, Internal.WorldHour())
    -- Symmetric with OnAbstracted: the fresh body is the source of truth for
    -- route progress, so a body that spawned away from the linear projection
    -- cannot leave the live lane targeting a segment it never reached.
    if body then
        Service.SyncLivePosition(record, body, Internal.WorldHour())
    end
    journey.controller = "live"
    journey.lastAdvancedWorldHour = Internal.WorldHour()
    Service.Emit("materialized", record, journey, "presence_live")
end

local function rebaseJourneyFromPosition(journey, x, y, z, nowHour)
    local routeMod = PNC.Travel and PNC.Travel.Route
    if type(journey) ~= "table" or not routeMod
        or type(routeMod.Build) ~= "function"
        or type(journey.destination) ~= "table"
    then
        return false
    end
    local originPt = {
        x = tonumber(x) or journey.x or 0,
        y = tonumber(y) or journey.y or 0,
        z = tonumber(z) or journey.z or 0,
    }
    local existingPoints = journey.route and journey.route.points or nil
    local remainingPoints = nil
    local startIdx = math.max(1, math.floor(tonumber(journey.segmentIndex) or 1)) + 1
    if type(existingPoints) == "table" and startIdx <= #existingPoints then
        remainingPoints = {}
        for i = startIdx, #existingPoints do
            remainingPoints[#remainingPoints + 1] = existingPoints[i]
        end
    end
    journey.route = routeMod.Build(remainingPoints, originPt, journey.destination)
    journey.origin = originPt
    journey.distanceTotal = tonumber(journey.route.totalDistance) or 0
    journey.distanceTravelled = 0
    journey.segmentIndex = 1
    journey.segmentProgress = 0
    journey.x = originPt.x
    journey.y = originPt.y
    journey.z = originPt.z
    journey.lastAdvancedWorldHour = tonumber(nowHour) or journey.lastAdvancedWorldHour or 0
    journey.revision = (tonumber(journey.revision) or 0) + 1
    Projection.UpdateETA(journey, journey.lastAdvancedWorldHour)
    return true
end

function Service.OnAbstracted(record, body)
    local journey = record and record.travel or nil
    if not journey
        or (Service.IsFollowOwned and Service.IsFollowOwned(record))
    then
        return
    end
    local nowHour = Internal.WorldHour()
    if body then
        Service.SyncLivePosition(record, body, nowHour)
    end
    -- If a player colonist abstracted while actively fleeing an overwhelming
    -- live threat, hand off cleanly to the off-camera SOS refuge policy now
    -- that live zombies have stopped chasing them.
    local wasFleeing = record.runtime and record.runtime.fleeingFromThreat == true
    if record.runtime then
        record.runtime.travelTactics = nil
        record.runtime.fleeingFromThreat = nil
        record.runtime.boundaryDepartureReady = nil
        record.runtime.boundaryDepartureAt = nil
        record.runtime.indoorEgress = nil
        record.runtime.loadedPortal = nil
    end
    if wasFleeing and record.recruited == true
        and PNC.AbstractHazardResolver
        and type(PNC.AbstractHazardResolver.ApplyColonistLossPolicy) == "function"
    then
        local bx, by = liveBodyPosition(record, body)
        PNC.AbstractHazardResolver.ApplyColonistLossPolicy(
            record,
            bx,
            by,
            nowHour,
            "live_flee_escape",
            tostring(record.id) .. ":flee_abstract"
        )
        return
    end
    if journey.ephemeralGroupHandoff == true then
        local bridge = PNC.CoreGroupTraversalBridge
        local groups = PNC.AbstractGroups
        local group = journey.handoffGroupId
            and groups and type(groups.Get) == "function"
            and groups.Get(journey.handoffGroupId) or nil
        if group and bridge and type(bridge.SyncMemberLivePosition) == "function" then
            local bx, by, bz = liveBodyPosition(record, body)
            bridge.SyncMemberLivePosition(group, bx, by, bz, nowHour)
        end
        record.travel = nil
        if type(record.orderSpec) == "table"
            and tostring(record.orderSpec.kind or "") == tostring(Const.ORDER_TRAVEL or "travel")
            and record.orderSpec.ephemeralDefault == true
        then
            record.orderSpec = nil
        end
        Service.Emit("abstracted", record, journey, "group_journey_handoff_released")
        return
    end
    local bx, by, bz = liveBodyPosition(record, body)
    if journey.convoyId and PNC.Travel and PNC.Travel.Convoys
        and type(PNC.Travel.Convoys.SyncLivePosition) == "function"
    then
        PNC.Travel.Convoys.SyncLivePosition(
            record,
            journey,
            bx,
            by,
            bz,
            nowHour,
            journey.distanceTravelled,
            journey.segmentIndex,
            journey.segmentProgress,
            true
        )
    end
    if not journey.convoyId and journey.state == "en_route"
        and type(journey.route) == "table"
    then
        local routeMod = PNC.Travel and PNC.Travel.Route
        if routeMod and type(routeMod.Project) == "function" then
            local proj = routeMod.Project(
                journey.route,
                journey.distanceTravelled,
                journey.segmentIndex
            )
            local dx = bx - (tonumber(proj.x) or bx)
            local dy = by - (tonumber(proj.y) or by)
            if (dx * dx + dy * dy) > 64 then
                rebaseJourneyFromPosition(journey, bx, by, bz, nowHour)
            end
        end
    end
    clearLiveStallState(journey)
    journey.controller = "abstract"
    journey.handoffForced = nil
    journey.handoffReason = nil
    journey.lastAdvancedWorldHour = nowHour
    Service.Emit("abstracted", record, journey, "presence_abstract")
end
