if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Service = PNC.CommunityExcursionService
local I = Service.Internal
local Factions, Communities, Constants, Store, Core =
    PNC.Factions, PNC.Communities, PNC.FactionConstants, PNC.HoomansWorldView, PNC.Core
local copy, authority, worldAge, safeText, factionRecord, touch, normalizeTarget, normalizeExcursion, activeHome, notify =
    I.copy, I.authority, I.worldAge, I.safeText, I.factionRecord, I.touch, I.normalizeTarget, I.normalizeExcursion, I.activeHome, I.notify

local EXCURSION_SETTLEMENT_ARRIVAL = "community_excursion_settlement"
local EXCURSION_HOME_ARRIVAL = "community_excursion_home"

local function travelAPI()
    return PNC.API and PNC.API.Travel or nil
end

local function npcRecord(npcID)
    return PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(tostring(npcID or "")) or nil
end

local function activeTravel(record)
    local model = PNC.Travel and PNC.Travel.Model or nil
    if model and type(model.IsActive) == "function" then
        return model.IsActive(record and record.travel)
    end
    local state = record and record.travel and record.travel.state
    return state == "planned" or state == "en_route"
        or state == "waiting" or state == "paused"
end

local function participantAtHome(record, excursion, community)
    local affiliation = record and record.affiliation or nil
    local home = community and community.home or nil
    local radius = tonumber(home and home.radius) or 16
    local dx = tonumber(record and record.x or 0)
        - tonumber(home and home.x or 0)
    local dy = tonumber(record and record.y or 0)
        - tonumber(home and home.y or 0)
    if not record or record.alive == false then
        return false, "participant_unavailable"
    end
    if tostring(affiliation and affiliation.factionID or "")
        ~= tostring(excursion.homeFactionID or "")
    then
        return false, "participant_faction_changed"
    end
    if tostring(affiliation and affiliation.communityID or "")
        ~= tostring(excursion.homeCommunityID or "")
    then
        return false, "participant_home_community_changed"
    end
    if activeTravel(record) then return false, "participant_already_traveling" end
    if dx * dx + dy * dy > radius * radius * 4 then
        return false, "participant_not_at_home"
    end
    return true
end

local function protectedTask(record)
    local runtime = record and record.runtime or nil
    local order = record and record.orderSpec or nil
    if PNC.Travel and PNC.Travel.Service
        and type(PNC.Travel.Service.IsFollowOwned) == "function"
        and PNC.Travel.Service.IsFollowOwned(record)
    then
        return "FOLLOWING_PLAYER"
    end
    if order and (order.kind == "facility_activity"
        or order.kind == "work"
        or order.kind == "task"
    ) then
        return "PROTECTED_TASK"
    end
    if runtime and (runtime.facilityActivity
        or runtime.workOrderId
        or runtime.taskLeaseId
        or runtime.attackAction
        or runtime.combatTarget
    ) then
        return "PROTECTED_TASK"
    end
    if record and (record.activeJob or record.activeBehavior) then
        return "PROTECTED_TASK"
    end
    return nil
end

function Service.CanParticipantDepart(factionID, npcID)
    local excursion = Service.Get(factionID)
    if not excursion then return false, "excursion_not_found" end
    return Service.CanParticipantDepartForCommunity(
        factionID, npcID, excursion.homeCommunityID)
end

-- Preflight for a departure policy before an excursion record exists. The
-- policy receives no authority to move the NPC; it only asks Hoomans whether
-- the participant is at its exact home and free of protected obligations.
function Service.CanParticipantDepartForCommunity(
    factionID, npcID, communityID
)
    local home = Communities and Communities.Get
        and Communities.Get(communityID) or nil
    local faction = factionRecord(factionID)
    local record = npcRecord(npcID)
    local synthetic
    local allowed
    local reason
    if not faction or faction.status ~= "active" then
        return false, "home_faction_missing"
    end
    if not home or home.status ~= "active"
        or tostring(home.factionID or "") ~= tostring(factionID or "")
    then
        return false, "home_community_invalid"
    end
    synthetic = {
        homeFactionID = factionID,
        homeCommunityID = communityID,
    }
    allowed, reason = participantAtHome(record, synthetic, home)
    if not allowed then return false, reason end
    reason = protectedTask(record)
    if reason then return false, reason end
    return true, "eligible"
end

local function homeTarget(community)
    local home = community and community.home or nil
    if type(home) ~= "table"
        or tonumber(home.x) == nil or tonumber(home.y) == nil
    then
        return nil, "home_location_missing"
    end
    return {
        kind = "settlement",
        locationID = community.siteID or community.id,
        communityID = community.id,
        siteID = community.siteID,
        factionID = community.factionID,
        x = tonumber(home.x),
        y = tonumber(home.y),
        z = tonumber(home.z) or 0,
        radius = tonumber(home.radius) or 16,
    }
end

local function destinationTarget(excursion, destination)
    local target = normalizeTarget(destination
        or excursion and excursion.destination
        or excursion and excursion.itinerary
            and excursion.itinerary[(excursion.currentLeg or 0) + 1])
    if not target then return nil, "destination_required" end
    if not target.communityID then return nil, "destination_community_required" end
    if target.x == nil or target.y == nil then
        local community = Communities and Communities.Get
            and Communities.Get(target.communityID) or nil
        local resolved, reason = homeTarget(community)
        if not resolved then return nil, reason end
        target.x = resolved.x
        target.y = resolved.y
        target.z = resolved.z
        target.locationID = target.locationID or resolved.locationID
    end
    return target
end

local function participantTravelRequest(excursion, target, npcID, actionType)
    return {
        destination = {
            x = target.x,
            y = target.y,
            z = target.z,
        },
        ownerMod = "ProjectHoomans",
        ownerRef = "community_excursion:" .. tostring(excursion.homeFactionID),
        visibility = "all",
        metadata = {
            excursionID = excursion.id,
            homeCommunityID = excursion.homeCommunityID,
            destinationCommunityID = target.communityID,
            participantID = tostring(npcID),
        },
        arrivalAction = {
            type = actionType,
            excursionID = excursion.id,
            homeFactionID = excursion.homeFactionID,
            homeCommunityID = excursion.homeCommunityID,
            destinationCommunityID = target.communityID,
            destinationLocationID = target.locationID,
            intent = excursion.visitIntent,
        },
    }
end

local function excursionTarget(factionID, excursion, action)
    local target = {
        kind = "settlement",
        locationID = action and action.destinationLocationID
            or excursion.destination and excursion.destination.locationID,
        communityID = action and action.destinationCommunityID
            or excursion.destination and excursion.destination.communityID,
        x = excursion.destination and excursion.destination.x,
        y = excursion.destination and excursion.destination.y,
        z = excursion.destination and excursion.destination.z,
    }
    return destinationTarget(excursion, target)
end

local function exactHomeArrival(excursion, action, journey)
    local community = activeHome(excursion)
    local destination = journey and journey.destination or nil
    if not community then return false, "home_community_missing" end
    if tostring(action and action.homeCommunityID or "")
        ~= tostring(excursion.homeCommunityID or "")
    then
        return false, "home_identity_mismatch"
    end
    if tostring(action and action.destinationCommunityID or "")
        ~= tostring(excursion.homeCommunityID or "")
    then
        return false, "home_destination_mismatch"
    end
    if type(destination) ~= "table" then
        return false, "home_destination_missing"
    end
    return true, community
end

function Service.StartParticipantOutbound(factionID, destination, at, options)
    local excursion = Service.Get(factionID)
    local target
    local api = travelAPI()
    local stateResult
    local stateReason
    local expectedReturnAt
    local started
    local reason
    local index
    local npcID
    local record
    local canDepart
    if not excursion then return false, "excursion_not_found" end
    if excursion.state ~= Constants.EXCURSION_STATE_PREPARING
        and excursion.state ~= Constants.EXCURSION_STATE_OUTBOUND
    then
        return false, "excursion_not_preparing"
    end
    target, reason = destinationTarget(excursion, destination)
    if not target then return false, reason end
    options = type(options) == "table" and options or {}
    expectedReturnAt = tonumber(options.expectedReturnAt)
        or tonumber(excursion.expectedReturnAt)
        or worldAge(at) + (tonumber(options.visitHours) or 12)
    for index = 1, #excursion.participants do
        npcID = excursion.participants[index]
        record = npcRecord(npcID)
        if not activeTravel(record) then
            canDepart, reason = Service.CanParticipantDepart(factionID, npcID)
            if not canDepart then return false, reason end
        end
    end
    if excursion.state == Constants.EXCURSION_STATE_PREPARING then
        stateResult, stateReason = Service.StartOutbound(
            factionID, target, at, expectedReturnAt)
        if not stateResult then return false, stateReason end
        excursion = Service.Get(factionID)
    end
    if not api or type(api.Start) ~= "function" then
        Service.Fail(factionID, "travel_api_unavailable", at)
        return false, "travel_api_unavailable"
    end
    for index = 1, #excursion.participants do
        npcID = excursion.participants[index]
        record = npcRecord(npcID)
        if not activeTravel(record) then
            started, reason = api.Start(
                npcID,
                participantTravelRequest(
                    excursion,
                    target,
                    npcID,
                    EXCURSION_SETTLEMENT_ARRIVAL
                )
            )
            if not started then
                Service.Fail(factionID, reason or "travel_start_failed", at)
                return false, reason or "travel_start_failed"
            end
        end
    end
    return true, "participant_excursion_outbound", Service.Get(factionID)
end

function Service.StartParticipantReturn(factionID, at)
    local excursion = Service.Get(factionID)
    local home
    local target
    local api = travelAPI()
    local stateResult
    local stateReason
    local started
    local reason
    local index
    local npcID
    local record
    if not excursion then return false, "excursion_not_found" end
    home = activeHome(excursion)
    if not home then return false, "home_community_missing" end
    target, reason = homeTarget(home)
    if not target then return false, reason end
    if excursion.state == Constants.EXCURSION_STATE_VISITING then
        stateResult, stateReason = Service.StartReturningHome(factionID, at)
        if not stateResult then return false, stateReason end
        excursion = Service.Get(factionID)
    elseif excursion.state ~= Constants.EXCURSION_STATE_RETURNING_HOME then
        return false, "excursion_not_visiting"
    end
    if not api or type(api.Start) ~= "function" then
        Service.Fail(factionID, "travel_api_unavailable", at)
        return false, "travel_api_unavailable"
    end
    for index = 1, #excursion.participants do
        npcID = excursion.participants[index]
        record = npcRecord(npcID)
        if not activeTravel(record) then
            started, reason = api.Start(
                npcID,
                participantTravelRequest(
                    excursion,
                    target,
                    npcID,
                    EXCURSION_HOME_ARRIVAL
                )
            )
            if not started then
                Service.Fail(factionID, reason or "home_travel_failed", at)
                return false, reason or "home_travel_failed"
            end
        end
    end
    return true, "participant_excursion_returning", Service.Get(factionID)
end

function Service.BeginParticipantExcursion(spec, at)
    spec = type(spec) == "table" and copy(spec) or {}
    local factionID = spec.homeFactionID
    local started, reason
    local target
    if not factionID then return false, "home_faction_required" end
    target, reason = destinationTarget({
        destination = spec.destination,
        itinerary = spec.itinerary,
        currentLeg = 0,
    }, spec.destination)
    if not target then return false, reason end
    spec.destination = target
    spec.itinerary = spec.itinerary or { target }
    started, reason = Service.Begin(factionID, spec, at)
    if not started then return false, reason end
    return Service.StartParticipantOutbound(
        factionID,
        target,
        at,
        { expectedReturnAt = spec.expectedReturnAt }
    )
end

local function onSettlementArrival(record, journey, action)
    local factionID = action and action.homeFactionID
    local excursion = factionID and Service.Get(factionID) or nil
    local target
    local eligible
    local reason
    local visitService = PNC.MobileSettlementVisitService
    local at = journey and (journey.arrivedWorldHour
        or journey.lastAdvancedWorldHour) or worldAge()
    if not excursion then return false, "excursion_not_found" end
    if excursion.id ~= action.excursionID then
        return false, "excursion_identity_mismatch"
    end
    if excursion.state == Constants.EXCURSION_STATE_VISITING then
        return true, "excursion_visit_duplicate"
    end
    if excursion.state ~= Constants.EXCURSION_STATE_OUTBOUND then
        return false, "excursion_not_outbound"
    end
    target, reason = excursionTarget(factionID, excursion, action)
    if not target then
        Service.Fail(factionID, reason, at)
        return true, "excursion_visit_failed"
    end
    if not visitService
        or type(visitService.IsSettlementVisitEligible) ~= "function"
    then
        Service.Fail(factionID, "settlement_visit_service_unavailable", at)
        return true, "excursion_visit_failed"
    end
    eligible, reason = visitService.IsSettlementVisitEligible(
        factionID,
        target,
        at,
        { allowResident = true }
    )
    if not eligible then
        Service.Fail(factionID, reason, at)
        return true, "excursion_visit_failed"
    end
    local visiting, visitingReason = Service.StartVisiting(
        factionID,
        at,
        {
            expectedReturnAt = math.max(
                at + 0.01,
                tonumber(excursion.expectedReturnAt) or at + 12
            ),
        }
    )
    if not visiting then return false, visitingReason end
    return true, "excursion_visit_started"
end

local function onHomeArrival(record, journey, action)
    local factionID = action and action.homeFactionID
    local excursion = factionID and Service.Get(factionID) or nil
    local valid
    local result
    local reason
    if not excursion then return false, "excursion_not_found" end
    if excursion.id ~= action.excursionID then
        return false, "excursion_identity_mismatch"
    end
    if excursion.state == Constants.EXCURSION_STATE_AT_HOME then
        return true, "excursion_home_duplicate"
    end
    if excursion.state ~= Constants.EXCURSION_STATE_RETURNING_HOME then
        return false, "excursion_not_returning"
    end
    valid, reason = exactHomeArrival(excursion, action, journey)
    if not valid then
        Service.Fail(factionID, reason, worldAge())
        return true, "excursion_home_failed"
    end
    result, reason = Service.CompleteReturn(factionID, worldAge())
    return result, reason
end

function Service.RegisterTravelHandlers()
    local arrivals = PNC.Travel and PNC.Travel.Arrivals or nil
    if not arrivals or type(arrivals.RegisterHandler) ~= "function" then
        return false, "travel_arrival_api_unavailable"
    end
    if not Service.TravelHandlersRegistered then
        arrivals.RegisterHandler(EXCURSION_SETTLEMENT_ARRIVAL,
            onSettlementArrival)
        arrivals.RegisterHandler(EXCURSION_HOME_ARRIVAL, onHomeArrival)
        if type(arrivals.StrictActionTypes) == "table" then
            arrivals.StrictActionTypes[EXCURSION_SETTLEMENT_ARRIVAL] = true
            arrivals.StrictActionTypes[EXCURSION_HOME_ARRIVAL] = true
        end
        Service.TravelHandlersRegistered = true
    end
    return true
end

I.npcRecord = npcRecord
I.activeTravel = activeTravel
