if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Service = PNC.CommunityExcursionService
local I = Service.Internal
local Factions, Communities, Types, Constants, Store, Core =
    PNC.Factions, PNC.Communities, PNC.FactionTypes, PNC.FactionConstants, PNC.HoomansWorldView, PNC.Core
local copy, authority, worldAge, safeText, requestDiagnostic, factionRecord, touch =
    I.copy, I.authority, I.worldAge, I.safeText, I.requestDiagnostic, I.factionRecord, I.touch
local normalizeTarget, normalizeParticipants, normalizeItinerary, normalizeExcursion, activeHome, publicStatus, notify =
    I.normalizeTarget, I.normalizeParticipants, I.normalizeItinerary, I.normalizeExcursion, I.activeHome, I.publicStatus, I.notify

local TRANSITIONS = {
    AT_HOME = { PREPARING = true },
    PREPARING = { OUTBOUND = true, FAILED = true, AT_HOME = true },
    OUTBOUND = { VISITING = true, FAILED = true },
    VISITING = { RETURNING_HOME = true, FAILED = true },
    RETURNING_HOME = { AT_HOME = true, FAILED = true },
    FAILED = { PREPARING = true, AT_HOME = true },
}

local function requestEvaluatorIndex(name)
    for index = 1, #Service.RequestEvaluators do
        if Service.RequestEvaluators[index].name == name then
            return index
        end
    end
    return nil
end

function Service.RegisterRequestEvaluator(name, evaluator)
    name = tostring(name or "")
    if name == "" or #name > 96 or type(evaluator) ~= "function" then
        return false, "request_evaluator_invalid"
    end
    local index = requestEvaluatorIndex(name)
    if index then
        Service.RequestEvaluators[index].evaluator = evaluator
        return true, "request_evaluator_replaced"
    end
    if #Service.RequestEvaluators >= Service.MAX_REQUEST_EVALUATORS then
        requestDiagnostic("registration", name, "request_evaluator_limit")
        return false, "request_evaluator_limit"
    end
    Service.RequestEvaluators[#Service.RequestEvaluators + 1] = {
        name = name,
        evaluator = evaluator,
    }
    return true, "request_evaluator_registered"
end

function Service.UnregisterRequestEvaluator(name)
    local index = requestEvaluatorIndex(tostring(name or ""))
    if not index then return false end
    table.remove(Service.RequestEvaluators, index)
    return true
end

function Service.GetRequestDiagnostics(limit)
    local output = {}
    local requested = math.max(0, math.floor(tonumber(limit)
        or #Service.RequestDiagnostics))
    local first = math.max(1, #Service.RequestDiagnostics - requested + 1)
    for index = first, #Service.RequestDiagnostics do
        output[#output + 1] = copy(Service.RequestDiagnostics[index])
    end
    return output
end

-- Submit a suggestion/request for AI evaluation. No evaluator is allowed to
-- start travel directly: it returns only accepted/rejected/deferred status,
-- leaving a separate departure policy to decide whether a later excursion is
-- worthwhile, safe, and available.
function Service.SubmitRequest(request, at, context)
    local normalized
    local factionID
    local faction
    local target
    local evaluator
    local ok
    local result
    local reason
    local status
    request = type(request) == "table" and request or {}
    factionID = safeText(request.homeFactionID or request.factionID,
        Constants.ID_MAX_LENGTH)
    if not factionID then return nil, "home_faction_required" end
    faction = factionRecord(factionID)
    if not faction or faction.status ~= "active" then
        return nil, "home_faction_missing"
    end
    target = normalizeTarget(request.destination or request.target)
    if not target or not target.communityID then
        return nil, "destination_required"
    end
    normalized = {
        id = safeText(request.id, Constants.ID_MAX_LENGTH * 2),
        homeFactionID = factionID,
        homeCommunityID = safeText(
            request.homeCommunityID, Constants.ID_MAX_LENGTH),
        requesterFactionID = safeText(
            request.requesterFactionID, Constants.ID_MAX_LENGTH),
        purpose = safeText(request.purpose,
            Constants.EXCURSION_MAX_PURPOSE_LENGTH or 96) or "general",
        visitIntent = safeText(request.visitIntent or request.intent,
            Constants.EXCURSION_MAX_INTENT_LENGTH
                or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH
                or 96)
            or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL,
        destination = target,
        submittedAt = worldAge(at),
    }
    evaluator = requestEvaluatorIndex(normalized.visitIntent)
    if not evaluator then
        return {
            status = "deferred",
            reason = "no_request_evaluator",
            request = copy(normalized),
        }, "deferred"
    end
    evaluator = Service.RequestEvaluators[evaluator]
    ok, result, reason = pcall(
        evaluator.evaluator, copy(normalized), normalized.submittedAt, context)
    if not ok then
        requestDiagnostic("evaluation", evaluator.name, result)
        return {
            status = "deferred",
            reason = "request_evaluation_failed",
            request = copy(normalized),
        }, "deferred"
    end
    if result == false then
        return {
            status = "rejected",
            reason = tostring(reason or "request_rejected"),
            request = copy(normalized),
        }, "rejected"
    end
    if type(result) == "table" then
        result.request = result.request or copy(normalized)
        status = result.status
        if status ~= "accepted" and status ~= "rejected"
            and status ~= "deferred"
        then
            status = "deferred"
        end
        result.status = status
        return result, status
    end
    return {
        status = "deferred",
        reason = "request_deferred",
        request = copy(normalized),
    }, "deferred"
end

function Service.GetNPCStatus(npcID, viewer)
    local record = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(tostring(npcID or "")) or nil
    local factionID = record and record.affiliation
        and record.affiliation.factionID or nil
    if not factionID then return nil, "npc_faction_missing" end
    return Service.GetSocialStatus(factionID, viewer)
end

function Service.ResolveHome(factionID)
    local excursion, reason = Service.Get(factionID)
    if not excursion then return nil, reason end
    return activeHome(excursion)
end

function Service.Create(spec, at)
    if not authority() then return nil, "not_authority" end
    spec = type(spec) == "table" and spec or {}
    local homeFactionID = safeText(spec.homeFactionID,
        Constants.ID_MAX_LENGTH)
    local homeCommunityID = safeText(spec.homeCommunityID,
        Constants.ID_MAX_LENGTH)
    local faction
    local community
    local participants
    local itinerary
    local excursion
    local existing
    if not homeFactionID or not homeCommunityID then
        return nil, "home_identity_required"
    end
    faction = factionRecord(homeFactionID)
    if not faction then return nil, "home_faction_missing" end
    community = Communities and Communities.Get
        and Communities.Get(homeCommunityID) or nil
    if type(community) ~= "table" then
        return nil, "home_community_missing"
    end
    if community.status ~= "active"
        or tostring(community.factionID or "") ~= homeFactionID
    then
        return nil, "home_identity_invalid"
    end
    existing = faction.excursion
    if existing then
        return copy(existing), "excursion_exists"
    end
    participants = normalizeParticipants(spec.participants)
    if #participants < 1 then return nil, "participants_required" end
    if Factions and type(Factions.IsMember) == "function" then
        for index = 1, #participants do
            if not Factions.IsMember(homeFactionID, participants[index]) then
                return nil, "participant_not_home_member"
            end
        end
    end
    itinerary = normalizeItinerary(spec.itinerary)
    excursion = normalizeExcursion({
        id = safeText(spec.id, Constants.ID_MAX_LENGTH * 2)
            or homeFactionID .. ":excursion:"
                .. tostring((tonumber(faction.revision) or 0) + 1),
        homeFactionID = homeFactionID,
        homeCommunityID = homeCommunityID,
        state = Constants.EXCURSION_STATE_AT_HOME,
        purpose = safeText(spec.purpose,
            Constants.EXCURSION_MAX_PURPOSE_LENGTH or 96) or "general",
        visitIntent = safeText(spec.visitIntent or spec.intent,
            Constants.EXCURSION_MAX_INTENT_LENGTH
                or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH
                or 96)
            or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL,
        publicReason = safeText(spec.publicReason,
            Constants.EXCURSION_MAX_REASON_LENGTH or 128),
        participants = participants,
        itinerary = itinerary,
        createdAt = worldAge(at),
        stateAt = worldAge(at),
        revision = 1,
    })
    if not excursion then return nil, "excursion_normalization_failed" end
    faction.excursion = excursion
    touch(faction, "community_excursion_created")
    notify(homeFactionID, excursion, "created")
    return copy(excursion), "created"
end

local function applyPreparation(excursion, patch)
    patch = type(patch) == "table" and patch or {}
    if patch.purpose ~= nil then
        excursion.purpose = safeText(patch.purpose,
            Constants.EXCURSION_MAX_PURPOSE_LENGTH or 96)
            or excursion.purpose
    end
    if patch.visitIntent ~= nil or patch.intent ~= nil then
        excursion.visitIntent = safeText(
            patch.visitIntent or patch.intent,
            Constants.EXCURSION_MAX_INTENT_LENGTH
                or Constants.MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH
                or 96
        ) or excursion.visitIntent
    end
    if patch.publicReason ~= nil then
        excursion.publicReason = safeText(patch.publicReason,
            Constants.EXCURSION_MAX_REASON_LENGTH or 128)
    end
    if patch.participants ~= nil then
        excursion.participants = normalizeParticipants(patch.participants)
    end
    if patch.itinerary ~= nil then
        excursion.itinerary = normalizeItinerary(patch.itinerary)
    end
end

local function transitionAllowed(current, nextState)
    return TRANSITIONS[current] and TRANSITIONS[current][nextState] == true
end

function Service.SetPhase(factionID, nextState, patch, at)
    if not authority() then return false, "not_authority" end
    if not Constants.EXCURSION_STATES[nextState] then
        return false, "invalid_excursion_state"
    end
    local faction = factionRecord(factionID)
    local excursion = faction and faction.excursion
    if not faction or not excursion then return false, "excursion_not_found" end
    local current = excursion.state
    if current == nextState then
        return true, "unchanged", publicStatus(excursion)
    end
    if not transitionAllowed(current, nextState) then
        return false, "invalid_excursion_transition"
    end
    patch = type(patch) == "table" and patch or {}
    if (current == Constants.EXCURSION_STATE_AT_HOME
        or current == Constants.EXCURSION_STATE_FAILED)
        and nextState == Constants.EXCURSION_STATE_PREPARING
    then
        applyPreparation(excursion, patch)
        if #excursion.participants < 1 then
            return false, "participants_required"
        end
    end
    if nextState == Constants.EXCURSION_STATE_OUTBOUND then
        local destination = normalizeTarget(patch.destination
            or excursion.destination
            or excursion.itinerary[excursion.currentLeg + 1])
        if not destination then return false, "destination_required" end
        excursion.destination = destination
        if patch.expectedReturnAt ~= nil then
            excursion.expectedReturnAt = worldAge(patch.expectedReturnAt)
        end
    elseif patch.expectedReturnAt ~= nil then
        excursion.expectedReturnAt = worldAge(patch.expectedReturnAt)
    elseif patch.destination ~= nil then
        excursion.destination = normalizeTarget(patch.destination)
    end
    if patch.currentLeg ~= nil then
        excursion.currentLeg = math.max(0, math.floor(
            tonumber(patch.currentLeg) or excursion.currentLeg
        ))
    end
    excursion.state = nextState
    excursion.stateAt = worldAge(at)
    excursion.revision = math.max(0, math.floor(
        tonumber(excursion.revision) or 0
    )) + 1
    if nextState == Constants.EXCURSION_STATE_PREPARING then
        excursion.preparedAt = excursion.stateAt
        excursion.departedAt = 0
        excursion.visitedAt = 0
        excursion.returnStartedAt = 0
        excursion.completedAt = 0
        excursion.failure = nil
    elseif nextState == Constants.EXCURSION_STATE_OUTBOUND then
        excursion.departedAt = excursion.stateAt
    elseif nextState == Constants.EXCURSION_STATE_VISITING then
        excursion.visitedAt = excursion.stateAt
    elseif nextState == Constants.EXCURSION_STATE_RETURNING_HOME then
        excursion.returnStartedAt = excursion.stateAt
        excursion.destination = nil
    elseif nextState == Constants.EXCURSION_STATE_AT_HOME then
        excursion.completedAt = excursion.stateAt
        excursion.destination = nil
        excursion.expectedReturnAt = 0
        excursion.currentLeg = 0
        excursion.failure = nil
    elseif nextState == Constants.EXCURSION_STATE_FAILED then
        excursion.failure = {
            code = safeText(patch.failureReason or patch.reason,
                Constants.EXCURSION_MAX_REASON_LENGTH or 128)
                or "excursion_failed",
            at = excursion.stateAt,
            retryAt = worldAge(patch.retryAt),
        }
    end
    excursion.publicReason = patch.publicReason ~= nil
        and safeText(patch.publicReason,
            Constants.EXCURSION_MAX_REASON_LENGTH or 128)
        or excursion.publicReason
    excursion = normalizeExcursion(excursion)
    if not excursion then return false, "excursion_normalization_failed" end
    faction.excursion = excursion
    touch(faction, "community_excursion_phase_changed")
    notify(factionID, excursion, "phase_changed")
    return true, "phase_changed", publicStatus(excursion)
end

function Service.Begin(factionID, spec, at)
    local existing = factionRecord(factionID)
    local created
    local reason
    if not existing or not existing.excursion then
        spec = type(spec) == "table" and copy(spec) or {}
        spec.homeFactionID = spec.homeFactionID or factionID
        created, reason = Service.Create(spec, at)
        if not created then return nil, reason end
    end
    local prepared, prepareReason = Service.SetPhase(
        factionID,
        Constants.EXCURSION_STATE_PREPARING,
        spec,
        at
    )
    if not prepared then return nil, prepareReason end
    return Service.Get(factionID)
end

function Service.StartOutbound(factionID, destination, at, expectedReturnAt)
    return Service.SetPhase(factionID, Constants.EXCURSION_STATE_OUTBOUND, {
        destination = destination,
        expectedReturnAt = expectedReturnAt,
    }, at)
end

function Service.StartVisiting(factionID, at, patch)
    return Service.SetPhase(
        factionID, Constants.EXCURSION_STATE_VISITING, patch, at)
end

function Service.StartReturningHome(factionID, at)
    return Service.SetPhase(
        factionID, Constants.EXCURSION_STATE_RETURNING_HOME, nil, at)
end

function Service.CompleteReturn(factionID, at)
    local excursion, reason = Service.Get(factionID)
    if not excursion then return false, reason end
    local home, homeReason = activeHome(excursion)
    if not home then
        return Service.Fail(factionID, homeReason, at)
    end
    return Service.SetPhase(
        factionID, Constants.EXCURSION_STATE_AT_HOME, nil, at)
end

function Service.Fail(factionID, reason, at, retryAt)
    return Service.SetPhase(factionID, Constants.EXCURSION_STATE_FAILED, {
        failureReason = reason,
        retryAt = retryAt,
    }, at)
end

function Service.Retry(factionID, at, patch)
    local excursion, reason = Service.Get(factionID)
    if not excursion then return false, reason end
    if excursion.state ~= Constants.EXCURSION_STATE_FAILED then
        return false, "excursion_not_failed"
    end
    return Service.SetPhase(
        factionID,
        Constants.EXCURSION_STATE_PREPARING,
        patch,
        at
    )
end
