-- Unified combat stream/team-coalescing and priority-hold arbitration owned by
-- ConversationDirector so ambient and combat speech share one admission brain,
-- one speaker recency state, and one zero-cost-when-OFF BeatsAudit trace stream.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Director = PNC.ConvoEngine.ConversationDirector or {}
PNC.ConvoEngine.ConversationDirector = Director

local DECISION_LIMIT = 64
local STATE_LIMIT = 256
local PRIORITY_HOLD_MS = 2500

local streams, streamOrder = {}, {}
local speakers, speakerOrder = {}, {}
local families, familyOrder = {}, {}
local teams, teamOrder = {}, {}
local decisions = {}
local decisionSequence = 0

local MOMENT_FIELDS = {
    "kind", "eventType", "actorKind", "actorID", "targetKind", "targetID",
    "outcome", "attackType", "attackKind", "weaponDisplayName",
    "weaponFamily", "weaponSkill", "weaponSkillLevel", "weaponSkillBand",
    "weaponNameEligible", "hitZone", "woundType", "pressureBand",
    "nearbyCount", "healthState", "reactionMood", "reactionStyle",
    "relationshipState", "relationshipTier", "encounterID",
    "encounterIntent", "burstCount", "priority", "urgency",
    "presentationClass", "source", "occurredAt",
}

local function clean(value)
    value = tostring(value or "")
    return value ~= "" and value or nil
end

local function boundedList(source, limit)
    local output = {}
    for index = 1, math.min(
        #(type(source) == "table" and source or {}),
        math.max(1, tonumber(limit) or 8)
    ) do
        local value = clean(source[index])
        if value then output[#output + 1] = value end
    end
    return output
end

local function momentSummary(moment)
    if type(moment) ~= "table" then return nil end
    local output = { schema = "semantic.combat.moment.summary.v1" }
    for index = 1, #MOMENT_FIELDS do
        local key = MOMENT_FIELDS[index]
        local value = moment[key]
        if value ~= nil then output[key] = value end
    end
    return output
end

local function tacticalSpatialSummary(value)
    if type(value) ~= "table" then return nil end
    return {
        targetKind = clean(value.targetKind),
        targetRef = clean(value.targetRef),
        targetPositionSource = clean(value.targetPositionSource),
        headingSource = clean(value.headingSource),
        clockToken = clean(value.clockToken),
        relativeSector8 = clean(value.relativeSector8),
        distanceBand = clean(value.distanceBand),
        freshnessMs = tonumber(value.freshnessMs),
        presentationMode = clean(value.presentationMode),
        presentationReason = clean(value.presentationReason),
    }
end

local function tacticalPresentationSummary(value)
    if type(value) ~= "table" then return nil end
    return {
        mode = clean(value.mode),
        clockToken = clean(value.clockToken),
        relativeSector8 = clean(value.relativeSector8),
        templateID = clean(value.templateID),
        translationKey = clean(value.translationKey),
        reason = clean(value.reason),
    }
end

local function boundedState(map, order, key)
    key = clean(key)
    if not key then return nil end
    local state = map[key]
    if state then return state end
    while #order >= STATE_LIMIT do
        local oldest = table.remove(order, 1)
        map[oldest] = nil
    end
    state = { key = key }
    map[key] = state
    order[#order + 1] = key
    return state
end

local function emitAuditTrace(row)
    local diag = PNC.PerformanceScalingDiagnostics
    if not diag or diag.BeatsAuditEnabled ~= true then return end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.RecordDecisionTrace) == "function" then
        beats.RecordDecisionTrace({
            ts = row.at,
            signal = row.eventType or row.family or row.streamKey or "combat_arbiter",
            pool = row.responsePlanID or row.family or "combat",
            score = row.priority,
            turnState = "combat_arbiter:" .. tostring(row.stage) .. ":" .. tostring(row.accepted and "admit" or "suppress"),
            dropReason = (not row.accepted) and row.reason or nil,
        })
    end
end

local function recordDecision(spec)
    decisionSequence = decisionSequence + 1
    local row = {
        sequence = decisionSequence,
        accepted = spec.accepted == true,
        stage = tostring(spec.stage or "unknown"),
        reason = tostring(spec.reason or "unknown"),
        at = tonumber(spec.at) or 0,
        streamKey = clean(spec.streamKey),
        speakerID = clean(spec.speakerID),
        audienceKey = clean(spec.audienceKey),
        family = clean(spec.family),
        momentKind = clean(spec.moment and spec.moment.kind),
        eventType = clean(spec.moment and spec.moment.eventType),
        priority = tonumber(spec.priority or (spec.moment and spec.moment.priority)) or 0,
        burstCount = tonumber(spec.burstCount) or nil,
        eventRef = clean(spec.eventRef),
        responsePlanID = clean(spec.responsePlanID),
        realizationID = clean(spec.realizationID),
        presentationClass = clean(spec.presentationClass)
            or clean(spec.moment and spec.moment.presentationClass),
        offerIDs = boundedList(spec.offerIDs, 8),
        moment = momentSummary(spec.moment),
        tacticalSpatial = tacticalSpatialSummary(spec.tacticalSpatial),
        tacticalPresentation = tacticalPresentationSummary(spec.tacticalPresentation),
    }
    while #decisions >= DECISION_LIMIT do
        table.remove(decisions, 1)
    end
    decisions[#decisions + 1] = row
    emitAuditTrace(row)
    return row
end

function Director.BeginCombatStream(spec)
    spec = type(spec) == "table" and spec or {}
    local now = tonumber(spec.now) or 0
    local streamKey = clean(spec.streamKey)
    if not streamKey then return nil, "stream_key_missing" end
    local state = boundedState(streams, streamOrder, streamKey)
    state.suppressed = math.min(
        99, math.max(0, math.floor(tonumber(state.suppressed) or 0)) + 1
    )
    if now < (tonumber(state.nextEligibleAt) or 0) then
        recordDecision({
            accepted = false,
            stage = "stream",
            reason = "stream_cooldown",
            at = now,
            streamKey = streamKey,
            moment = spec.moment,
            priority = spec.priority,
            burstCount = state.suppressed,
        })
        return nil, "stream_cooldown", state.suppressed
    end
    local burst = state.suppressed
    state.suppressed = 0
    state.nextEligibleAt = now + math.max(0, tonumber(spec.cooldownMs) or 0)
    state.lastAcceptedAt = now
    state.priority = tonumber(spec.priority or (spec.moment and spec.moment.priority)) or 0
    local gate = {
        streamKey = streamKey,
        now = now,
        moment = spec.moment,
        burstCount = burst,
        maxSpeakers = math.max(1, math.floor(tonumber(spec.maxSpeakers) or 1)),
        acceptedSpeakers = 0,
    }
    recordDecision({
        accepted = true,
        stage = "stream",
        reason = "stream_open",
        at = now,
        streamKey = streamKey,
        moment = spec.moment,
        priority = state.priority,
        burstCount = burst,
    })
    return gate, "stream_open", burst
end

function Director.ConsiderCombatSpeaker(gate, spec)
    spec = type(spec) == "table" and spec or {}
    if type(gate) ~= "table" then return false, "stream_closed" end
    local now = tonumber(spec.now) or tonumber(gate.now) or 0
    local moment = spec.moment or gate.moment or {}
    local priority = tonumber(spec.priority or moment.priority) or 0
    local speakerID = clean(spec.speakerID)
    local audienceKey = clean(spec.audienceKey) or "local"
    local family = clean(spec.family) or clean(moment.kind) or "combat"
    local base = {
        at = now,
        streamKey = gate.streamKey,
        speakerID = speakerID,
        audienceKey = audienceKey,
        family = family,
        moment = moment,
        priority = priority,
        burstCount = gate.burstCount,
    }

    if gate.acceptedSpeakers >= gate.maxSpeakers then
        base.accepted, base.stage, base.reason = false, "budget", "team_budget"
        recordDecision(base)
        return false, "team_budget"
    end

    local team = boundedState(teams, teamOrder, audienceKey)
    if now < (tonumber(team.priorityUntil) or 0)
        and priority < (tonumber(team.priority) or 0)
    then
        base.accepted, base.stage, base.reason = false, "priority", "higher_priority_active"
        recordDecision(base)
        return false, "higher_priority_active"
    end

    if speakerID then
        local speaker = boundedState(speakers, speakerOrder, speakerID)
        if now < (tonumber(speaker.nextEligibleAt) or 0) then
            base.accepted, base.stage, base.reason = false, "speaker", "speaker_cooldown"
            recordDecision(base)
            return false, "speaker_cooldown"
        end
    end

    local familyKey = audienceKey .. "|" .. family .. "|" .. (speakerID or "any")
    local familyState = boundedState(families, familyOrder, familyKey)
    if now < (tonumber(familyState.nextEligibleAt) or 0) then
        base.accepted, base.stage, base.reason = false, "family", "family_cooldown"
        recordDecision(base)
        return false, "family_cooldown"
    end

    gate.acceptedSpeakers = gate.acceptedSpeakers + 1
    if speakerID then
        local speaker = speakers[speakerID]
        speaker.nextEligibleAt = now + math.max(0, tonumber(spec.speakerCooldownMs) or 0)
        speaker.lastFamily = family
        speaker.lastAcceptedAt = now
        if type(Director.TouchRecentSpeaker) == "function" then
            Director.TouchRecentSpeaker(speakerID, now)
        end
    end
    familyState.nextEligibleAt = now + math.max(0, tonumber(spec.familyCooldownMs) or 0)
    familyState.lastAcceptedAt = now
    if priority >= (tonumber(team.priority) or 0)
        or now >= (tonumber(team.priorityUntil) or 0)
    then
        team.priority = priority
        team.priorityUntil = now + math.max(0, tonumber(spec.priorityHoldMs) or PRIORITY_HOLD_MS)
        team.lastFamily = family
        team.lastSpeakerID = speakerID
    end

    base.accepted, base.stage, base.reason = true, "speaker", "speak"
    recordDecision(base)
    return true, "speak"
end

function Director.ReserveCombatSlot(spec)
    spec = type(spec) == "table" and spec or {}
    local gate, reason, burst = Director.BeginCombatStream(spec)
    if not gate then return false, reason, burst end
    local accepted, speakerReason = Director.ConsiderCombatSpeaker(gate, spec)
    return accepted, speakerReason, burst, gate
end

function Director.RecordCombatPresentation(spec)
    spec = type(spec) == "table" and spec or {}
    return recordDecision({
        accepted = spec.accepted == true,
        stage = "presentation",
        reason = spec.reason or (spec.accepted == true and "presentation_sent" or "presentation_not_sent"),
        at = spec.at,
        streamKey = spec.streamKey,
        speakerID = spec.speakerID,
        audienceKey = spec.audienceKey,
        family = spec.family,
        moment = spec.moment,
        priority = spec.priority,
        burstCount = spec.burstCount,
        eventRef = spec.eventRef,
        responsePlanID = spec.responsePlanID,
        realizationID = spec.realizationID,
        presentationClass = spec.presentationClass,
        offerIDs = spec.offerIDs,
        tacticalSpatial = spec.tacticalSpatial,
        tacticalPresentation = spec.tacticalPresentation,
    })
end

function Director.CombatArbiterSnapshot(limit)
    limit = math.max(1, math.min(DECISION_LIMIT, math.floor(tonumber(limit) or 16)))
    local output = {
        schema = "semantic.combat.banter_arbiter.v1",
        decisionSequence = decisionSequence,
        decisions = {},
    }
    local first = math.max(1, #decisions - limit + 1)
    for index = first, #decisions do
        local source = decisions[index]
        local copy = {}
        for key, value in pairs(source) do copy[key] = value end
        output.decisions[#output.decisions + 1] = copy
    end
    return output
end

function Director.GetCombatArbiterDecisions()
    return decisions
end

function Director.ResetCombatArbiterRuntime()
    streams, streamOrder = {}, {}
    speakers, speakerOrder = {}, {}
    families, familyOrder = {}, {}
    teams, teamOrder = {}, {}
    decisions = {}
    decisionSequence = 0
end

return Director
