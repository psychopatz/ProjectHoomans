local Service = PNC.Travel.Service
local Internal = Service.Internal
local Projection = PNC.Travel.Projection
local Const = PNC.Const or {}
local Core = PNC.Core

require "PNC/Core/Travel/PNC_Travel_Service/PNC_Travel_Service_LiveRecovery"
require "PNC/Core/Travel/PNC_Travel_Service/PNC_Travel_Service_LiveHandoff"

local Live = Internal.Live
local resolveWalkableWaypoint = Live.ResolveWalkableWaypoint
local liveBodyPosition = Live.LiveBodyPosition
local noteLiveProgress = Live.NoteLiveProgress
local recoverLiveStall = Live.RecoverLiveStall

-- Live progress bookkeeping is per live stint. It must not leak across a
-- presence flip (a fresh body would inherit a stale stall clock) and it is not
-- persisted, so a reload starts a clean stint as well.
local INTERMEDIATE_WAYPOINT_STOP_DISTANCE = 3.5

local function homeZoneReached(record, journey)
    local action = journey and journey.arrivalAction or nil
    local home = PNC.HomeDutyService
    if not action or tostring(action.type or "") ~= "colony_home"
        or not home or type(home.IsAtHome) ~= "function"
    then
        return false
    end
    return home.IsAtHome(record, action.baseId) == true
end

function Service.CheckLiveProgress(recordOrID, body, now)
    local record = Internal.ResolveRecord(recordOrID)
    local journey = record and record.travel or nil
    local x
    local y
    local z
    local progressed
    local lastProgress
    local timeoutMs
    local recovered
    if not journey or journey.state ~= "en_route" or not body then
        return false, "not_en_route"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    x, y, z = liveBodyPosition(record, body)
    progressed = noteLiveProgress(
        journey,
        x,
        y,
        z,
        tonumber(journey.distanceTravelled) or 0,
        now
    )
    if progressed then return false, "progressing" end
    lastProgress = tonumber(journey.liveLastProgressAt) or now
    timeoutMs = math.max(
        1000,
        tonumber(Const.TRAVEL_LIVE_PROGRESS_TIMEOUT_MS) or 12000
    )
    if now - lastProgress < timeoutMs then
        return false, "waiting_for_progress"
    end
    recovered = recoverLiveStall(record, body, journey, now)
    return recovered, recovered and "recovered" or "recovery_cooldown"
end

function Service.TickLive(recordOrID, body, atWorldHour)
    local record = Internal.ResolveRecord(recordOrID)
    local journey = record and record.travel or nil
    if not journey or not body then return nil, "journey_or_body_missing" end
    atWorldHour = tonumber(atWorldHour) or Internal.WorldHour()
    local previousState = journey.state
    local elapsed = math.max(
        0,
        atWorldHour - (tonumber(journey.lastAdvancedWorldHour) or atWorldHour)
    )

    Service.SyncLivePosition(record, body, atWorldHour)
    -- The home anchor is a valid arrival boundary. Direct home routes can
    -- stop at a fence or furniture edge after the NPC has already entered the
    -- authoritative base zone; leaving the journey en_route then makes the
    -- return-home percentage persist forever and keeps the movement owner
    -- alive against an unreachable final tile.
    if journey.state == "en_route" and homeZoneReached(record, journey) then
        -- The base zone is a valid arrival boundary, so anchor the route
        -- distance with it. Otherwise the journey reports less than 100%
        -- forever and keeps a movement lane alive against an unreachable tile.
        journey.distanceTravelled = math.max(
            tonumber(journey.distanceTravelled) or 0,
            tonumber(journey.distanceTotal) or 0
        )
        Service.SetState(record, "arrived", "home_zone_reached")
    end
    -- Live bodies can drift just beyond the final stop radius after their
    -- route projection has already reached the endpoint. Without this guard,
    -- the UI reports 100% forever while the live movement order keeps trying
    -- to reach an endpoint the engine pather has effectively missed.
    if journey.state == "en_route"
        and (tonumber(journey.distanceTotal) or 0) > 0
        and (tonumber(journey.distanceTravelled) or 0)
            >= (tonumber(journey.distanceTotal) or 0) - 0.001
    then
        Service.ReachCurrentWaypoint(record, atWorldHour)
    end
    if journey.state == "waiting" then
        journey.waitRemainingWorldHours = math.max(
            0,
            (tonumber(journey.waitRemainingWorldHours) or 0) - elapsed
        )
        if journey.waitRemainingWorldHours <= 0 then
            journey.state = "en_route"
            journey.revision = (tonumber(journey.revision) or 0) + 1
            journey.lastStateReason = "wait_complete"
        end
    end

    if journey.state == "en_route" then
        local target = Service.GetCurrentTarget(record)
        if not target then
            Service.SetState(record, "arrived", "route_complete")
        else
            local x = body.getX and body:getX() or record.x
            local y = body.getY and body:getY() or record.y
            local z = body.getZ and body:getZ() or record.z
            local dx = (tonumber(target.x) or 0) - (tonumber(x) or 0)
            local dy = (tonumber(target.y) or 0) - (tonumber(y) or 0)
            local dz = (tonumber(target.z) or 0) - (tonumber(z) or 0)
            local radius = math.max(
                0.1,
                tonumber(target.stopDistance) or 1
            )
            if (dx * dx) + (dy * dy) + (dz * dz) <= radius * radius then
                Service.ReachCurrentWaypoint(record, atWorldHour)
            end
        end
    end

    if journey.state == "en_route" then
        local portal = record.runtime and record.runtime.loadedPortal or nil
        if portal and portal.atLoadedEdge == true and portal.x and portal.y then
            local bx, by = liveBodyPosition(record, body)
            local pdx, pdy = portal.x - bx, portal.y - by
            if ((pdx * pdx) + (pdy * pdy)) <= 36 then
                local nowMs = Core and Core.Now and Core.Now() or 0
                record.runtime.boundaryDepartureReady = true
                record.runtime.boundaryDepartureAt = nowMs
                record.runtime.forcePresenceCheck = true
                if PNC.SimulationClock and PNC.SimulationClock.Wake then
                    PNC.SimulationClock.Wake(record, "presence", nowMs)
                end
            end
        end
        Service.CheckLiveProgress(record, body, Core and Core.Now
            and Core.Now() or 0)
    end

    if previousState ~= journey.state
        and previousState == "waiting"
        and journey.state == "en_route"
    then
        Internal.MarkChanged(record, "travel", "travel_wait_complete", false)
        Service.Emit(
            "state_changed",
            record,
            journey,
            previousState .. ":" .. journey.state
        )
    end
    if journey.state == "arrived" then
        Service.EnsureArrivalHandled(record, "live_arrival")
    end
    Projection.UpdateETA(journey, atWorldHour)
    return Service.GetCurrentTarget(record), journey.state
end

function Service.GetCurrentTarget(recordOrID)
    local record = Internal.ResolveRecord(recordOrID)
    local journey = record and record.travel or nil
    if Service.IsFollowOwned and Service.IsFollowOwned(record) then
        return nil
    end
    if not journey or not journey.route then return nil end
    local segments = journey.route.segments
    local segIdx = tonumber(journey.segmentIndex) or 1
    local segment = segments and segments[segIdx] or nil
    if not segment then return nil end
    local wx, wy, wz = resolveWalkableWaypoint(segment, record, nil)
    local isIntermediate = segments and segIdx < #segments
    local baseStop = tonumber(journey.arrivalRadius) or 1
    local stopDist = isIntermediate
        and math.max(INTERMEDIATE_WAYPOINT_STOP_DISTANCE, baseStop)
        or baseStop
    return {
        x = wx,
        y = wy,
        z = wz,
        stopDistance = stopDist,
        mode = PNC.Travel.Providers.GetLiveMode(
            journey.speedProfile,
            journey.mode
        ),
        tag = segment.tag,
    }
end
