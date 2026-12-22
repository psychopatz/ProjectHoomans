-- Pure serialization-safe faction and affiliation constructors/normalizers.

PNC = PNC or {}
PNC.FactionTypes = PNC.FactionTypes or {}

local Types = PNC.FactionTypes
Types.Internal = Types.Internal or {}

local Internal = Types.Internal
local Constants = PNC.FactionConstants
local Archetypes = PNC.FactionArchetypes
local EntityRef = PNC.EntityRef
local DiplomacyMath = PNC.FactionDiplomacyMath
local IncidentDefinitions = PNC.FactionIncidentDefinitions
local Balance = PNC.FactionBalance
local Emblems = require "PsychopatzCore/Actors/PsychopatzFactionEmblems"

function Internal.Tuning(name, fallback)
    local value = Balance and Balance.Get and Balance.Get(name)
    return value == nil and fallback or value
end

function Internal.Finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        value = tonumber(fallback)
    end
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return 0
    end
    return value
end

function Internal.Timestamp(value, fallback)
    return math.max(0, Internal.Finite(value, fallback))
end

function Internal.Revision(value)
    return math.max(0, math.floor(Internal.Finite(value, 0)))
end

function Internal.SafeString(value, maximum)
    if type(value) ~= "string" then return nil end
    value = string.match(value, "^%s*(.-)%s*$")
    if value == "" or #value > maximum or string.find(value, "%c") then
        return nil
    end
    return value
end

function Types.IsValidFactionID(value)
    return type(value) == "string"
        and #value > #Constants.ID_PREFIX
        and #value <= Constants.ID_MAX_LENGTH
        and string.sub(value, 1, #Constants.ID_PREFIX)
            == Constants.ID_PREFIX
        and string.match(value, "^faction_[%w_%-]+$") ~= nil
end

function Types.IsValidNPCID(value)
    return type(value) == "string"
        and value ~= ""
        and #value <= 192
        and string.find(value, "%c") == nil
end

function Types.IsValidFactionArchetype(value)
    return Archetypes.Exists(value)
end

function Types.IsValidMembershipStatus(value)
    return type(value) == "string"
        and Constants.VALID_MEMBERSHIP_STATUSES[value] == true
end

function Types.IsValidFactionRole(value)
    return type(value) == "string"
        and Constants.VALID_ROLES[value] == true
end

function Types.IsValidFactionRank(value)
    return type(value) == "string"
        and Constants.VALID_RANKS[value] == true
end

function Internal.NormalizeTags(value)
    local output = {}
    if type(value) ~= "table" then return output end
    for key, item in pairs(value) do
        local normalizedKey = Internal.SafeString(
            key,
            Constants.TAG_KEY_MAX_LENGTH
        )
        if normalizedKey and (item == true or item == false) then
            output[normalizedKey] = item
        elseif normalizedKey and type(item) == "string" then
            local normalizedValue = Internal.SafeString(
                item,
                Constants.TAG_VALUE_MAX_LENGTH
            )
            if normalizedValue then
                output[normalizedKey] = normalizedValue
            end
        end
    end
    return output
end

local function normalizeTargetPoint(value, fallbackKind)
    if type(value) ~= "table" then return nil end
    local x = tonumber(value.x)
    local y = tonumber(value.y)
    if not x or not y or x ~= x or y ~= y
        or x == math.huge or x == -math.huge
        or y == math.huge or y == -math.huge
    then
        return nil
    end
    local output = {
        kind = Internal.SafeString(
            value.kind,
            Constants.TAG_VALUE_MAX_LENGTH
        ) or fallbackKind,
        x = x,
        y = y,
        z = Internal.Finite(value.z, 0),
        radius = math.max(1, Internal.Finite(value.radius, 1)),
        siteID = Internal.SafeString(value.siteID, Constants.ID_MAX_LENGTH),
        baseID = Internal.SafeString(value.baseID, Constants.ID_MAX_LENGTH),
        factionID = Internal.SafeString(value.factionID, Constants.ID_MAX_LENGTH),
        communityID = Internal.SafeString(
            value.communityID,
            Constants.ID_MAX_LENGTH
        ),
        locationID = Internal.SafeString(
            value.locationID,
            Constants.ID_MAX_LENGTH
        ),
        zoneID = Internal.SafeString(value.zoneID, Constants.ID_MAX_LENGTH),
    }
    local bounds = type(value.bounds) == "table"
        and value.bounds or nil
    if bounds then
        local minX = tonumber(bounds.minX)
        local minY = tonumber(bounds.minY)
        local maxX = tonumber(bounds.maxX)
        local maxY = tonumber(bounds.maxY)
        if minX and minY and maxX and maxY then
            output.bounds = {
                minX = math.min(minX, maxX),
                minY = math.min(minY, maxY),
                maxX = math.max(minX, maxX),
                maxY = math.max(minY, maxY),
            }
        end
    end
    return output
end

local function normalizeExcursion(value)
    local source = type(value) == "table" and value or nil
    local participants = {}
    local participantSeen = {}
    local itinerary = {}
    local homeFactionID
    local homeCommunityID
    local purpose
    local visitIntent
    local publicReason
    local failure
    if not source then return nil end
    homeFactionID = Internal.SafeString(
        source.homeFactionID,
        Constants.ID_MAX_LENGTH
    )
    homeCommunityID = Internal.SafeString(
        source.homeCommunityID,
        Constants.ID_MAX_LENGTH
    )
    if not homeFactionID or not homeCommunityID then return nil end
    for index = 1, math.min(
        Constants.EXCURSION_MAX_PARTICIPANTS or 24,
        #(type(source.participants) == "table" and source.participants or {})
    ) do
        local npcID = source.participants[index]
        if Types.IsValidNPCID(npcID) and not participantSeen[npcID] then
            participantSeen[npcID] = true
            participants[#participants + 1] = npcID
        end
    end
    for index = 1, math.min(
        Constants.EXCURSION_MAX_ITINERARY or 16,
        #(type(source.itinerary) == "table" and source.itinerary or {})
    ) do
        local target = normalizeTargetPoint(source.itinerary[index], "location")
        if target then itinerary[#itinerary + 1] = target end
    end
    purpose = Internal.SafeString(
        source.purpose,
        Constants.EXCURSION_MAX_PURPOSE_LENGTH or 96
    ) or "general"
    visitIntent = Internal.SafeString(
        source.visitIntent or source.intent,
        Constants.EXCURSION_MAX_INTENT_LENGTH
            or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH
            or 96
    ) or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL
    publicReason = Internal.SafeString(
        source.publicReason,
        Constants.EXCURSION_MAX_REASON_LENGTH or 128
    )
    if type(source.failure) == "table" then
        local code = Internal.SafeString(
            source.failure.code,
            Constants.EXCURSION_MAX_REASON_LENGTH or 128
        )
        if code then
            failure = {
                code = code,
                at = Internal.Timestamp(source.failure.at, 0),
                retryAt = Internal.Timestamp(source.failure.retryAt, 0),
            }
        end
    end
    return {
        schemaVersion = Constants.EXCURSION_SCHEMA_VERSION or 1,
        id = Internal.SafeString(source.id, Constants.ID_MAX_LENGTH * 2),
        homeFactionID = homeFactionID,
        homeCommunityID = homeCommunityID,
        state = Constants.EXCURSION_STATES[source.state]
            and source.state or Constants.EXCURSION_STATE_AT_HOME,
        purpose = purpose,
        visitIntent = visitIntent,
        publicReason = publicReason,
        participants = participants,
        itinerary = itinerary,
        currentLeg = math.max(0, math.floor(
            Internal.Finite(source.currentLeg, 0)
        )),
        destination = normalizeTargetPoint(source.destination, "location"),
        createdAt = Internal.Timestamp(source.createdAt, 0),
        stateAt = Internal.Timestamp(source.stateAt, 0),
        preparedAt = Internal.Timestamp(source.preparedAt, 0),
        departedAt = Internal.Timestamp(source.departedAt, 0),
        visitedAt = Internal.Timestamp(source.visitedAt, 0),
        returnStartedAt = Internal.Timestamp(source.returnStartedAt, 0),
        expectedReturnAt = Internal.Timestamp(source.expectedReturnAt, 0),
        completedAt = Internal.Timestamp(source.completedAt, 0),
        failure = failure,
        revision = Internal.Revision(source.revision),
    }
end

local function normalizeAmbient(value)
    if type(value) ~= "table" then return nil end
    local phase = Constants.VALID_MOBILE_AMBIENT_PHASES[value.phase]
        and value.phase or Constants.MOBILE_AMBIENT_DAY
    local objective = Constants.VALID_MOBILE_AMBIENT_OBJECTIVES[
        value.objective
    ] and value.objective or nil
    local target = normalizeTargetPoint(value.target, objective)
    if not objective or not target then
        objective, target = nil, nil
    end
    return {
        phase = phase,
        objective = objective,
        target = target,
        holdForNoShelter = value.holdForNoShelter == true,
        nextCheckAt = Internal.Timestamp(value.nextCheckAt, 0),
        nextObjectiveAt = Internal.Timestamp(value.nextObjectiveAt, 0),
        retryAt = Internal.Timestamp(value.retryAt, 0),
        revision = Internal.Revision(value.revision),
    }
end

local function normalizeStrategicTarget(value)
    local target = normalizeTargetPoint(value, "location")
    if not target then return nil end
    target.kind = target.kind or "location"
    return target
end

local function normalizePlayerRoam(value)
    if type(value) ~= "table" then return nil end
    local phase = Constants.VALID_MOBILE_PLAYER_ROAM_PHASES[
        value.phase
    ] and value.phase or Constants.MOBILE_PLAYER_ROAM_PHASE_APPROACH
    local area = normalizeTargetPoint(
        value.area,
        "player_roam_area"
    )
    local untilAt = Internal.Timestamp(value.untilAt, 0)
    if phase == Constants.MOBILE_PLAYER_ROAM_PHASE_AREA
        and (not area or untilAt <= 0)
    then
        phase = Constants.MOBILE_PLAYER_ROAM_PHASE_APPROACH
        area = nil
        untilAt = 0
    end
    return {
        phase = phase,
        area = area,
        untilAt = untilAt,
        lastArrivalAt = Internal.Timestamp(value.lastArrivalAt, 0),
        lastRollDay = math.max(
            -1,
            math.floor(Internal.Finite(value.lastRollDay, -1))
        ),
    }
end

local function normalizeMobileTravel(value)
    if type(value) ~= "table" then return nil end
    local destination = normalizeTargetPoint(
        value.destination or value.target,
        Constants.MOBILE_TRAVEL_SETTLEMENT
    )
    if not destination then return nil end
    local startedAt = Internal.Timestamp(value.startedAt, 0)
    local intent = Internal.SafeString(
        value.intent,
        Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH or 96
    )
    return {
        kind = Constants.MOBILE_TRAVEL_SETTLEMENT,
        purpose = Constants.VALID_MOBILE_TRAVEL_PURPOSES[value.purpose]
            and value.purpose
            or Constants.MOBILE_TRAVEL_PURPOSE_ADMISSION,
        intent = intent or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL,
        destination = destination,
        startedAt = startedAt,
        departureDay = math.max(
            0,
            math.floor(Internal.Finite(
                value.departureDay,
                math.floor(startedAt / 24)
            ))
        ),
        revision = Internal.Revision(value.revision),
    }
end

local function normalizeSettlementVisit(value)
    if type(value) ~= "table" then return nil end
    local startedAt = Internal.Timestamp(value.startedAt, 0)
    local expiresAt = Internal.Timestamp(value.expiresAt, 0)
    local visitID = Internal.SafeString(
        value.id,
        Constants.ID_MAX_LENGTH * 2
    )
    local settlementFactionID = Internal.SafeString(
        value.settlementFactionID,
        Constants.ID_MAX_LENGTH
    )
    local communityID = Internal.SafeString(
        value.communityID,
        Constants.ID_MAX_LENGTH
    )
    if not visitID or not settlementFactionID or not communityID
        or expiresAt <= startedAt
    then
        return nil
    end
    local pendingMemberIDs = Internal.NormalizeIDSet(
        value.pendingMemberIDs,
        Types.IsValidNPCID
    )
    local completedMemberIDs = Internal.NormalizeIDSet(
        value.completedMemberIDs,
        Types.IsValidNPCID
    )
    for npcID, _ in pairs(completedMemberIDs) do
        pendingMemberIDs[npcID] = nil
    end
    local kind = value.kind == "settlement_visit"
        and "settlement_visit" or "settlement_admission"
    local intent = Internal.SafeString(
        value.intent,
        Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH or 96
    )
    return {
        schemaVersion = Constants.MOBILE_SETTLEMENT_VISIT_SCHEMA_VERSION,
        id = visitID,
        kind = kind,
        intent = kind == "settlement_visit"
            and (intent or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL)
            or nil,
        settlementFactionID = settlementFactionID,
        communityID = communityID,
        siteID = Internal.SafeString(value.siteID, Constants.ID_MAX_LENGTH),
        locationID = Internal.SafeString(
            value.locationID,
            Constants.ID_MAX_LENGTH
        ),
        startedAt = startedAt,
        expiresAt = expiresAt,
        pendingMemberIDs = pendingMemberIDs,
        completedMemberIDs = completedMemberIDs,
        revision = Internal.Revision(value.revision),
    }
end

local function normalizeSettlementArrival(value)
    if type(value) ~= "table" then return nil end
    local travel = normalizeMobileTravel(value.travel)
    local locationID = Internal.SafeString(
        value.locationID,
        Constants.ID_MAX_LENGTH
    )
    if not travel or not locationID then return nil end
    return {
        schemaVersion = Constants.MOBILE_SETTLEMENT_ARRIVAL_SCHEMA_VERSION,
        travel = travel,
        locationID = locationID,
        reportIDs = Internal.NormalizeIDSet(
            value.reportIDs,
            Types.IsValidNPCID
        ),
        startedAt = Internal.Timestamp(value.startedAt, travel.startedAt),
    }
end

-- Mobile groups deliberately store a primitive site snapshot rather than a
-- Community record. A mobile faction has no reservation, population ledger,
-- or home claim; the snapshot is only its current abstract staging point.

Internal.NormalizeTargetPoint = normalizeTargetPoint
Internal.NormalizeExcursion = normalizeExcursion
Internal.NormalizeAmbient = normalizeAmbient
Internal.NormalizeStrategicTarget = normalizeStrategicTarget
Internal.NormalizePlayerRoam = normalizePlayerRoam
Internal.NormalizeMobileTravel = normalizeMobileTravel
Internal.NormalizeSettlementVisit = normalizeSettlementVisit
Internal.NormalizeSettlementArrival = normalizeSettlementArrival

require "PNC/Core/Factions/PNC_FactionTypes/Mobile"
