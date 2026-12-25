if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Service = PNC.CommunityExcursionService
local I = Service.Internal
local Factions, Communities, Constants, Store, Core =
    PNC.Factions, PNC.Communities, PNC.FactionConstants, PNC.HoomansWorldView, PNC.Core
local copy, worldAge, safeText, diagnostic, listenerDiagnostic, factionRecord, normalizeExcursion =
    I.copy, I.worldAge, I.safeText, I.diagnostic, I.listenerDiagnostic, I.factionRecord, I.normalizeExcursion

local function activeHome(excursion)
    local community = Communities and Communities.Get
        and Communities.Get(excursion.homeCommunityID) or nil
    if type(community) ~= "table" then return nil, "home_community_missing" end
    if community.status ~= "active" then
        return nil, "home_community_inactive"
    end
    if tostring(community.factionID or "")
        ~= tostring(excursion.homeFactionID or "")
    then
        return nil, "home_faction_mismatch"
    end
    return community
end

local function publicDestination(target)
    if type(target) ~= "table" then return nil end
    return {
        kind = target.kind,
        communityID = target.communityID,
        siteID = target.siteID,
        locationID = target.locationID,
    }
end

local function publicStatus(excursion)
    local state = excursion.state
    return {
        active = state ~= Constants.EXCURSION_STATE_AT_HOME,
        id = excursion.id,
        state = state,
        purpose = excursion.purpose,
        visitIntent = excursion.visitIntent,
        publicReason = excursion.publicReason,
        homeFactionID = excursion.homeFactionID,
        homeCommunityID = excursion.homeCommunityID,
        participantCount = #excursion.participants,
        destination = publicDestination(excursion.destination),
        expectedReturnAt = excursion.expectedReturnAt,
        createdAt = excursion.createdAt,
        stateAt = excursion.stateAt,
        preparedAt = excursion.preparedAt,
        departedAt = excursion.departedAt,
        visitedAt = excursion.visitedAt,
        returnStartedAt = excursion.returnStartedAt,
        completedAt = excursion.completedAt,
        failure = copy(excursion.failure),
        revision = excursion.revision,
    }
end

local function viewerFactionID(viewer)
    if type(viewer) ~= "table" then return nil end
    if viewer.factionID ~= nil then return tostring(viewer.factionID) end
    if viewer.homeFactionID ~= nil then
        return tostring(viewer.homeFactionID)
    end
    local affiliation = viewer.affiliation
    if type(affiliation) == "table" and affiliation.factionID ~= nil then
        return tostring(affiliation.factionID)
    end
    return nil
end

local function routeDisclosure(excursion, viewer)
    local factionID = viewerFactionID(viewer)
    if not factionID then return false end
    if factionID == tostring(excursion.homeFactionID or "") then
        return true
    end
    if type(viewer) == "table" and viewer.isLeader == true
        and viewer.homeFactionID == excursion.homeFactionID
    then
        return true
    end
    return false
end

local function socialStatus(excursion, viewer)
    local output = publicStatus(excursion)
    local knowsRoute = routeDisclosure(excursion, viewer)
    output.status = output.state == Constants.EXCURSION_STATE_AT_HOME
        and "home"
        or output.state == Constants.EXCURSION_STATE_PREPARING
        and "preparing"
        or output.state == Constants.EXCURSION_STATE_RETURNING_HOME
        and "returning"
        or output.state == Constants.EXCURSION_STATE_FAILED
        and "failed"
        or "away"
    output.phase = output.state
    output.reason = output.publicReason
    output.destinationKnown = knowsRoute and output.destination ~= nil
    output.expectedReturnKnown = knowsRoute
        and output.expectedReturnAt ~= nil
        and output.expectedReturnAt > 0
    output.locationState = output.state == Constants.EXCURSION_STATE_AT_HOME
        and "home"
        or output.state == Constants.EXCURSION_STATE_VISITING
        and "visiting"
        or output.state == Constants.EXCURSION_STATE_RETURNING_HOME
        and "returning"
        or output.state == Constants.EXCURSION_STATE_PREPARING
        and "preparing"
        or output.state == Constants.EXCURSION_STATE_OUTBOUND
        and "away"
        or "unknown"
    if not knowsRoute then
        output.destination = nil
        output.expectedReturnAt = nil
    elseif output.destination then
        output.destinationCommunityID = output.destination.communityID
    end
    return output
end

local function notify(factionID, excursion, reason)
    local payload = publicStatus(excursion)
    payload.factionID = factionID
    payload.reason = reason
    for index = 1, #Service.Listeners do
        -- External listeners are an observation boundary. Their failure must
        -- not interrupt authoritative faction state or traversal ownership.
        local ok, listenerAccepted, listenerReason = pcall(
            Service.Listeners[index], copy(payload))
        if ok and listenerAccepted == false then
            listenerDiagnostic(index, listenerReason)
        elseif not ok and Core and type(Core.LogWarn) == "function" then
            Core.LogWarn("community excursion listener failed index="
                .. tostring(index) .. " error=" .. tostring(listenerReason))
            listenerDiagnostic(index, listenerReason)
        end
    end
    if Store and type(Store.Emit) == "function" then
        Store.Emit("COMMUNITY_EXCURSION_CHANGED", copy(payload))
    end
end

function Service.RegisterListener(listener)
    if type(listener) ~= "function" then return false end
    for index = 1, #Service.Listeners do
        if Service.Listeners[index] == listener then return true end
    end
    if #Service.Listeners >= Service.MAX_LISTENERS then return false end
    Service.Listeners[#Service.Listeners + 1] = listener
    return true
end

function Service.UnregisterListener(listener)
    if type(listener) ~= "function" then return false end
    for index = #Service.Listeners, 1, -1 do
        if Service.Listeners[index] == listener then
            table.remove(Service.Listeners, index)
            return true
        end
    end
    return false
end

local function policyIndex(name)
    for index = 1, #Service.Policies do
        if Service.Policies[index].name == name then return index end
    end
    return nil
end

-- External systems may contribute a bounded departure policy. The callback
-- returns a generic excursion specification; Hoomans remains responsible for
-- home identity, participant safety, travel, arrival, and return.
function Service.RegisterDeparturePolicy(name, policy)
    name = tostring(name or "")
    if name == "" or #name > 96 or type(policy) ~= "function" then
        return false, "policy_invalid"
    end
    local index = policyIndex(name)
    if index then
        Service.Policies[index].policy = policy
        return true, "policy_replaced"
    end
    if #Service.Policies >= Service.MAX_POLICIES then
        diagnostic("registration", name, "policy_limit")
        return false, "policy_limit"
    end
    Service.Policies[#Service.Policies + 1] = {
        name = name,
        policy = policy,
    }
    return true, "policy_registered"
end

function Service.UnregisterDeparturePolicy(name)
    local index = policyIndex(tostring(name or ""))
    if not index then return false end
    table.remove(Service.Policies, index)
    return true
end

function Service.GetPolicyDiagnostics(limit)
    local output = {}
    local requested = math.max(0, math.floor(tonumber(limit)
        or #Service.PolicyDiagnostics))
    local first = math.max(1, #Service.PolicyDiagnostics - requested + 1)
    for index = first, #Service.PolicyDiagnostics do
        output[#output + 1] = copy(Service.PolicyDiagnostics[index])
    end
    return output
end

function Service.GetListenerDiagnostics(limit)
    local output = {}
    local requested = math.max(0, math.floor(tonumber(limit)
        or #Service.ListenerDiagnostics))
    local first = math.max(1, #Service.ListenerDiagnostics - requested + 1)
    for index = first, #Service.ListenerDiagnostics do
        output[#output + 1] = copy(Service.ListenerDiagnostics[index])
    end
    return output
end

function Service.Get(factionID)
    local faction = factionRecord(factionID)
    local excursion = faction and faction.excursion
    if not excursion then return nil, "excursion_not_found" end
    return copy(excursion)
end

function Service.GetPublicStatus(factionID, _viewer)
    local excursion, reason = Service.Get(factionID)
    if not excursion then return nil, reason end
    return publicStatus(excursion)
end

-- Semantic and social consumers use this projection instead of receiving the
-- authoritative route record. Home-faction members may know the rough
-- destination and expected return; outsiders receive only the public phase,
-- purpose, and reason, never privileged route data.
function Service.GetSocialStatus(factionID, viewer)
    local excursion, reason = Service.Get(factionID)
    if not excursion then return nil, reason end
    return socialStatus(excursion, viewer)
end

function Service.GetNPCSocialStatus(npcID, viewer)
    local record = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(tostring(npcID or "")) or nil
    local factionID = record and record.affiliation
        and record.affiliation.factionID or nil
    if not factionID then return nil, "npc_faction_missing" end
    return Service.GetSocialStatus(factionID, viewer)
end

-- Bounded community-level social projection for local knowledge systems. It
-- reports only active excursions whose persisted home is this community; it
-- never scans settlements or resolves routes on behalf of the caller.
local function compareSortEntry1(left, right)
    return tostring(left.factionID) < tostring(right.factionID)
end

function Service.GetCommunityAbsences(communityID, viewer, limit)
    local output = {}
    local requested = math.max(1, math.min(
        Service.MAX_RECONCILE,
        math.floor(tonumber(limit) or Service.MAX_RECONCILE)
    ))
    local registry = Factions and Factions.Registry
        and Factions.Registry.byID or {}
    for factionID, faction in pairs(registry) do
        if #output >= requested then break end
        local excursion = faction and faction.excursion
        if excursion
            and tostring(excursion.homeCommunityID or "")
                == tostring(communityID or "")
            and excursion.state ~= Constants.EXCURSION_STATE_AT_HOME
            and excursion.state ~= Constants.EXCURSION_STATE_FAILED
        then
            local normalized = normalizeExcursion(excursion)
            if normalized then
                local status = socialStatus(normalized, viewer)
                status.factionID = factionID
                output[#output + 1] = status
            end
        end
    end
    PC_Util.sort(output, compareSortEntry1)
    return output
end

-- A bounded semantic context keeps wording in the semantic realization layer:
-- this service exposes facts, not a Dynamic Trading sentence or a movement
-- command.
function Service.GetSemanticContext(factionID, viewer)
    local status, reason = Service.GetSocialStatus(factionID, viewer)
    if not status then return nil, reason end
    return {
        source = "community_excursion",
        authoritative = true,
        status = status.status,
        phase = status.phase,
        state = status.state,
        locationState = status.locationState,
        purpose = status.purpose,
        visitIntent = status.visitIntent,
        reason = status.reason,
        publicReason = status.publicReason,
        destination = status.destination,
        destinationCommunityID = status.destinationCommunityID,
        destinationKnown = status.destinationKnown,
        expectedReturnAt = status.expectedReturnAt,
        expectedReturnKnown = status.expectedReturnKnown,
        revision = status.revision,
    }
end

I.activeHome = activeHome
I.publicStatus = publicStatus
I.notify = notify
