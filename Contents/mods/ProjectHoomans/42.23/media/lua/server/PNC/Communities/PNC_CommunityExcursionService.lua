-- Generic, purpose-agnostic community excursion state owned by Project
-- Hoomans. It persists on the authoritative faction record; movement and
-- abstract traversal remain separate services that advance this lifecycle.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.CommunityExcursionService = PNC.CommunityExcursionService or {}

local Service = PNC.CommunityExcursionService
local Factions = PNC.Factions
local Communities = PNC.Communities
local Types = PNC.FactionTypes
local Constants = PNC.FactionConstants
local Store = PNC.HoomansWorldView
local Repository = Factions and Factions.Repository or {}
local Core = PNC.Core

Service.VERSION = 1
Service.MAX_LISTENERS = 16
Service.MAX_POLICIES = 8
Service.MAX_REQUEST_EVALUATORS = 8
Service.MAX_RECONCILE = 32
Service.MAX_POLICY_DIAGNOSTICS = 32
Service.MAX_REQUEST_DIAGNOSTICS = 32
Service.STATES = {
    AT_HOME = Constants.EXCURSION_STATE_AT_HOME,
    PREPARING = Constants.EXCURSION_STATE_PREPARING,
    OUTBOUND = Constants.EXCURSION_STATE_OUTBOUND,
    VISITING = Constants.EXCURSION_STATE_VISITING,
    RETURNING_HOME = Constants.EXCURSION_STATE_RETURNING_HOME,
    FAILED = Constants.EXCURSION_STATE_FAILED,
}
Service.Listeners = Service.Listeners or {}
Service.Policies = Service.Policies or {}
Service.PolicyDiagnostics = Service.PolicyDiagnostics or {}
Service.ListenerDiagnostics = Service.ListenerDiagnostics or {}
Service.RequestEvaluators = Service.RequestEvaluators or {}
Service.RequestDiagnostics = Service.RequestDiagnostics or {}

local function copy(value)
    if Core and type(Core.DeepCopy) == "function" then
        return Core.DeepCopy(value)
    end
    if type(value) ~= "table" then return value end
    local output = {}
    for key, item in pairs(value) do output[key] = copy(item) end
    return output
end

local function authority()
    if Repository and type(Repository.IsAuthority) == "function" then
        return Repository.IsAuthority() == true
    end
    return Core and type(Core.IsAuthority) == "function"
        and Core.IsAuthority() == true
end

local function worldAge(value)
    value = tonumber(value)
    if value and value == value and value ~= math.huge
        and value ~= -math.huge
    then
        return math.max(0, value)
    end
    if Store and type(Store.WorldAgeHours) == "function" then
        return math.max(0, tonumber(Store.WorldAgeHours()) or 0)
    end
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gameTime:getWorldAgeHours()) or 0)
    end
    return 0
end

local function safeText(value, maximum)
    if type(value) ~= "string" or value == "" then return nil end
    if string.find(value, "%c") then return nil end
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

local function diagnostic(kind, name, reason)
    local diagnostics = Service.PolicyDiagnostics
    diagnostics[#diagnostics + 1] = {
        kind = tostring(kind or "unknown"),
        name = tostring(name or ""),
        reason = tostring(reason or ""),
        at = worldAge(),
    }
    while #diagnostics > Service.MAX_POLICY_DIAGNOSTICS do
        table.remove(diagnostics, 1)
    end
end

local function listenerDiagnostic(index, reason)
    local diagnostics = Service.ListenerDiagnostics
    diagnostics[#diagnostics + 1] = {
        index = index,
        reason = tostring(reason or "excursion_listener_rejected"),
        at = worldAge(),
    }
    while #diagnostics > Service.MAX_POLICY_DIAGNOSTICS do
        table.remove(diagnostics, 1)
    end
end

local function requestDiagnostic(kind, name, reason)
    local diagnostics = Service.RequestDiagnostics
    diagnostics[#diagnostics + 1] = {
        kind = tostring(kind or "unknown"),
        name = tostring(name or ""),
        reason = tostring(reason or ""),
        at = worldAge(),
    }
    while #diagnostics > Service.MAX_REQUEST_DIAGNOSTICS do
        table.remove(diagnostics, 1)
    end
end

local function factionRecord(factionID)
    if Repository and type(Repository.GetRecord) == "function" then
        return Repository.GetRecord(factionID)
    end
    if Factions and type(Factions.EnsureLoaded) == "function" then
        Factions.EnsureLoaded()
    end
    return Factions and Factions.Registry
        and Factions.Registry.byID and Factions.Registry.byID[factionID]
        or nil
end

local function touch(faction, reason)
    if Repository and type(Repository.MarkChanged) == "function" then
        Repository.MarkChanged(faction)
        return
    end
    faction.revision = math.max(0, math.floor(
        tonumber(faction.revision) or 0
    )) + 1
    if Factions then Factions.Dirty = true end
end

local function normalizeTarget(target)
    local normalizer = Types and Types.NormalizeTargetPoint or nil
    if type(normalizer) == "function" then
        return normalizer(target, "location")
    end
    if type(target) ~= "table" then return nil end
    local locationID = safeText(target.locationID, Constants.ID_MAX_LENGTH)
    if not locationID then return nil end
    return {
        kind = safeText(target.kind, Constants.TAG_VALUE_MAX_LENGTH)
            or "location",
        locationID = locationID,
        communityID = safeText(target.communityID, Constants.ID_MAX_LENGTH),
        siteID = safeText(target.siteID, Constants.ID_MAX_LENGTH),
        x = tonumber(target.x),
        y = tonumber(target.y),
        z = tonumber(target.z) or 0,
    }
end

local function normalizeParticipants(values)
    local output = {}
    local seen = {}
    local validator = Types and Types.IsValidNPCID
    values = type(values) == "table" and values or {}
    for index = 1, math.min(
        Constants.EXCURSION_MAX_PARTICIPANTS or 24, #values
    ) do
        local npcID = values[index]
        local valid = validator and validator(npcID)
            or type(npcID) == "string" and npcID ~= ""
        if valid and not seen[npcID] then
            seen[npcID] = true
            output[#output + 1] = npcID
        end
    end
    return output
end

local function normalizeItinerary(values)
    local output = {}
    values = type(values) == "table" and values or {}
    for index = 1, math.min(
        Constants.EXCURSION_MAX_ITINERARY or 16, #values
    ) do
        local target = normalizeTarget(values[index])
        if target then output[#output + 1] = target end
    end
    return output
end

local function normalizeExcursion(value)
    local normalizer = Types and Types.NormalizeExcursion or nil
    if type(normalizer) == "function" then return normalizer(value) end
    if type(value) ~= "table" then return nil end
    local homeFactionID = safeText(value.homeFactionID, Constants.ID_MAX_LENGTH)
    local homeCommunityID = safeText(
        value.homeCommunityID, Constants.ID_MAX_LENGTH)
    if not homeFactionID or not homeCommunityID then return nil end
    return {
        schemaVersion = Constants.EXCURSION_SCHEMA_VERSION or 1,
        id = safeText(value.id, Constants.ID_MAX_LENGTH * 2),
        homeFactionID = homeFactionID,
        homeCommunityID = homeCommunityID,
        state = Constants.EXCURSION_STATES[value.state]
            and value.state or Constants.EXCURSION_STATE_AT_HOME,
        purpose = safeText(value.purpose,
            Constants.EXCURSION_MAX_PURPOSE_LENGTH or 96) or "general",
        visitIntent = safeText(value.visitIntent or value.intent,
            Constants.EXCURSION_MAX_INTENT_LENGTH
                or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH
                or 96)
            or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL,
        publicReason = safeText(value.publicReason,
            Constants.EXCURSION_MAX_REASON_LENGTH or 128),
        participants = normalizeParticipants(value.participants),
        itinerary = normalizeItinerary(value.itinerary),
        currentLeg = math.max(0, math.floor(tonumber(value.currentLeg) or 0)),
        destination = normalizeTarget(value.destination),
        createdAt = worldAge(value.createdAt),
        stateAt = worldAge(value.stateAt),
        preparedAt = worldAge(value.preparedAt),
        departedAt = worldAge(value.departedAt),
        visitedAt = worldAge(value.visitedAt),
        returnStartedAt = worldAge(value.returnStartedAt),
        expectedReturnAt = worldAge(value.expectedReturnAt),
        completedAt = worldAge(value.completedAt),
        failure = nil,
        revision = math.max(0, math.floor(tonumber(value.revision) or 0)),
    }
end

local I = Service.Internal or {}
Service.Internal = I
I.copy = copy
I.authority = authority
I.worldAge = worldAge
I.safeText = safeText
I.diagnostic = diagnostic
I.listenerDiagnostic = listenerDiagnostic
I.requestDiagnostic = requestDiagnostic
I.factionRecord = factionRecord
I.touch = touch
I.normalizeTarget = normalizeTarget
I.normalizeParticipants = normalizeParticipants
I.normalizeItinerary = normalizeItinerary
I.normalizeExcursion = normalizeExcursion

require "PNC/Communities/CommunityExcursionService/PNC_CommunityExcursionService_Status"
require "PNC/Communities/CommunityExcursionService/PNC_CommunityExcursionService_Lifecycle"
require "PNC/Communities/CommunityExcursionService/PNC_CommunityExcursionService_Travel"

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Service.PumpPolicies(at, budget)
    local factionIDs = {}
    local processed = 0
    local started = 0
    local scanLimit
    if not authority() or not Factions or not Factions.Registry then return 0 end
    budget = math.max(1, math.min(
        Service.MAX_RECONCILE,
        math.floor(tonumber(budget) or 4)
    ))
    scanLimit = math.max(budget, budget * 4)
    for factionID, faction in pairs(Factions.Registry.byID or {}) do
        if #factionIDs >= scanLimit then break end
        if faction.status == "active" and not faction.mobile then
            factionIDs[#factionIDs + 1] = factionID
        end
    end
    PC_Util.sort(factionIDs, compareStringAsc)
    for index = 1, #factionIDs do
        if processed >= budget then break end
        local faction = factionRecord(factionIDs[index])
        for policyIndexValue = 1, #Service.Policies do
            if started >= budget then break end
            local registration = Service.Policies[policyIndexValue]
            local ok, result, policyReason = pcall(
                registration.policy,
                copy(faction),
                worldAge(at)
            )
            if not ok then
                diagnostic("policy", registration.name, result)
            elseif result == false then
                diagnostic("policy", registration.name, policyReason)
            elseif type(result) == "table" and result.start == true then
                local excursionStarted, startReason =
                    Service.BeginParticipantExcursion(result, at)
                if excursionStarted then
                    started = started + 1
                else
                    diagnostic("policy_start", registration.name, startReason)
                end
            end
        end
        processed = processed + 1
    end
    return started
end

function Service.ReconcileAll(at, budget)
    if not authority() then return 0 end
    if not Factions or not Factions.Registry then return 0 end
    Service.RegisterTravelHandlers()
    budget = math.max(1, math.min(
        Service.MAX_RECONCILE,
        math.floor(tonumber(budget) or Service.MAX_RECONCILE)
    ))
    local processed = 0
    for factionID, faction in pairs(Factions.Registry.byID or {}) do
        if processed >= budget then break end
        if faction.excursion then
            processed = processed + 1
            local excursion = normalizeExcursion(faction.excursion)
            if not excursion then
                Service.Fail(factionID, "excursion_state_invalid", at)
            else
                faction.excursion = excursion
                if excursion.state ~= Constants.EXCURSION_STATE_AT_HOME
                    and excursion.state ~= Constants.EXCURSION_STATE_FAILED
                then
                    local _, homeReason = I.activeHome(excursion)
                    if homeReason then
                        Service.Fail(factionID, homeReason, at)
                    elseif excursion.state
                        == Constants.EXCURSION_STATE_VISITING
                        and (tonumber(excursion.expectedReturnAt) or 0)
                            <= worldAge(at)
                    then
                        Service.StartParticipantReturn(factionID, at)
                    elseif excursion.state
                        == Constants.EXCURSION_STATE_OUTBOUND
                    then
                        local hasTravel = false
                        for participantIndex = 1, #excursion.participants do
                            if I.activeTravel(I.npcRecord(
                                excursion.participants[participantIndex]
                            )) then
                                hasTravel = true
                                break
                            end
                        end
                        if not hasTravel then
                            Service.StartParticipantOutbound(
                                factionID,
                                excursion.destination,
                                at
                            )
                        end
                    elseif excursion.state
                        == Constants.EXCURSION_STATE_RETURNING_HOME
                    then
                        local hasTravel = false
                        for participantIndex = 1, #excursion.participants do
                            if I.activeTravel(I.npcRecord(
                                excursion.participants[participantIndex]
                            )) then
                                hasTravel = true
                                break
                            end
                        end
                        if not hasTravel then
                            Service.StartParticipantReturn(factionID, at)
                        end
                    end
                end
            end
        end
    end
    return processed
end

Service.RegisterTravelHandlers()

return Service
