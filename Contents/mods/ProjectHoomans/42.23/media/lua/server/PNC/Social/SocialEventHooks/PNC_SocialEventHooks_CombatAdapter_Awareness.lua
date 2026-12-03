-- Social combat awareness facade consumed by PsychopatzCore's zombie-kill detector.
-- Delegates fact building and emission to compact single-responsibility slices.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}
PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}

local Hooks = PNC.SocialEventHooks
local H = PNC.SocialEventHooksInternal
local Core = PNC.Core
local Perception = PNC.Perception
local EncounterIntent = PNC.Semantics
    and PNC.Semantics.CombatEncounterIntent
    or require "PNC/Semantics/PNC_SemanticCombatEncounterIntent"
local Facts = require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness_Facts"
local Emit = require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness_Emit"

local ZOMBIE_HORDE_MEMORY = Facts.ZOMBIE_HORDE_MEMORY
local ZOMBIE_STAMINA_MEMORY = Facts.ZOMBIE_STAMINA_MEMORY
local Network = PNC.Network

local function sendEncounterIntentState(record, state, reason)
    if not record or type(state) ~= "table"
        or not Core or type(Core.ForEachPlayer) ~= "function"
        or not Network
        or type(Network.SendCombatEncounterIntentState) ~= "function"
        or not EncounterIntent
        or type(EncounterIntent.MatchesOwner) ~= "function"
    then
        return false
    end
    local eventRef = state.promptEventRef or state.lastPromptEventRef
    if eventRef == nil or tostring(eventRef) == "" then return false end
    local sent = false
    Core.ForEachPlayer(function(player)
        if player and EncounterIntent.MatchesOwner(record, player) == true then
            if Network.SendCombatEncounterIntentState(player, {
                npcID = tostring(state.promptNPCID or record.id or ""),
                eventRef = tostring(eventRef),
                active = state.active == true,
                intent = tostring(state.intent or "undecided"),
                revision = tonumber(state.revision) or 0,
                reason = tostring(reason or "state_changed"),
                resolvedBy = state.resolvedBy,
            }) == true then
                sent = true
            end
        end
    end)
    return sent
end

if EncounterIntent and type(EncounterIntent.SetNotifier) == "function" then
    EncounterIntent.SetNotifier(sendEncounterIntentState)
end

local function hasActiveTeamSkirmish(record, now)
    local p = PNC.Perception or Perception
    return p and type(p.GetTeamKey) == "function"
        and type(p.GetActiveSkirmish) == "function"
        and p.GetActiveSkirmish(p.GetTeamKey(record), now) ~= nil
end

function Hooks.ObserveZombieHorde(record, count, threshold, now, source)
    count = math.max(0, math.floor(tonumber(count) or 0))
    threshold = math.max(1, math.floor(tonumber(threshold) or 4))
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    if not record or record.alive == false or not record.id then
        return false, "invalid_observer"
    end

    local runtime = record.runtime or {}
    local state = runtime.zombieHordeAwareness or { active = false, sequence = 0 }
    record.runtime = runtime
    runtime.zombieHordeAwareness = state

    local band = Facts.PressureBand(count)
    local previousBand = tostring(state.lastBand or "none")
    state.lastObservedAt = now
    state.lastCount = count

    if count < threshold then
        state.lastBand = band
        if state.active == true then
            state.active = false
            state.lastPhase = "cleared"
            state.clearedAt = now
            state.lastEpisodeID = state.episodeID
            local clearedEpisodeID = state.episodeID
            state.episodeID = nil
            if EncounterIntent and type(EncounterIntent.OnHordeTransition) == "function" then
                EncounterIntent.OnHordeTransition(record, "cleared", clearedEpisodeID, now)
            end
            local sceneAdopters = PNC.ConvoEngine and PNC.ConvoEngine.InteractionSceneAdopters or nil
            if sceneAdopters
                and type(sceneAdopters.OnHordeTransition) == "function"
                and not hasActiveTeamSkirmish(record, now)
            then
                sceneAdopters.OnHordeTransition(record, {
                    phase = "cleared", episodeID = clearedEpisodeID, eventID = clearedEpisodeID,
                    pressureBand = band, nearbyCount = count,
                    source = source or "zombie_observation", now = now,
                })
            end
            return false, "horde_episode_cleared"
        end
        state.lastPhase = "clear"
        return false, "below_horde_threshold"
    end

    if state.active ~= true then
        state.active = true
        state.sequence = math.max(0, math.floor(tonumber(state.sequence) or 0)) + 1
        state.startedAt = now
        state.lastBand = band
        state.lastPhase = "started"
        local eventID = Facts.NewZombieAwarenessEventID(record, ZOMBIE_HORDE_MEMORY, now)
        state.episodeID = eventID
        if EncounterIntent and type(EncounterIntent.OnHordeTransition) == "function" then
            EncounterIntent.OnHordeTransition(record, "started", state.episodeID, now)
        end
        local tacticalPrompt = EncounterIntent
            and type(EncounterIntent.IsPromptSpeaker) == "function"
            and EncounterIntent.IsPromptSpeaker(record, state.episodeID) == true
        local skirmishActive = tacticalPrompt ~= true and hasActiveTeamSkirmish(record, now)
        local tacticalSpatial = Facts.BuildHordeSpatial(record, now, state.episodeID)
        local sceneAdopters = PNC.ConvoEngine and PNC.ConvoEngine.InteractionSceneAdopters or nil
        if sceneAdopters and type(sceneAdopters.OnHordeTransition) == "function" and not skirmishActive then
            sceneAdopters.OnHordeTransition(record, {
                phase = "started", episodeID = state.episodeID, eventID = eventID,
                pressureBand = band, nearbyCount = count,
                source = source or "zombie_observation", now = now, spatial = tacticalSpatial,
            })
        end
        if not skirmishActive then
            Emit.EmitZombieAwareness(
                record, ZOMBIE_HORDE_MEMORY, "social.zombie_horde_detected", eventID,
                source or "zombie_observation", now, count, nil, "started",
                state.episodeID, tacticalPrompt, tacticalSpatial
            )
        end
        local shockBus = PsychopatzCore and PsychopatzCore.ShockingEventBus or nil
        if shockBus and type(shockBus.Emit) == "function"
            and record.x ~= nil and record.y ~= nil
        then
            shockBus.Emit({
                eventType = "shock.suspicious_sound",
                x = tonumber(record.x) or 0, y = tonumber(record.y) or 0,
                z = tonumber(record.z) or 0, radius = 22,
                severity = math.min(95, 50 + count * 3), sourceId = record.id,
                dedupKey = "horde:" .. tostring(state.episodeID or record.id), at = now,
            })
        end
        return true, eventID, "started"
    end

    local previousRank = Facts.PressureRank(previousBand)
    local currentRank = Facts.PressureRank(band)
    state.lastBand = band
    local phase
    if currentRank > previousRank then
        phase = "escalated"
    elseif currentRank < previousRank then
        phase = "deescalated"
    else
        state.lastPhase = "stable"
        return false, "horde_episode_stable"
    end

    state.lastPhase = phase
    if EncounterIntent and type(EncounterIntent.OnHordeTransition) == "function" then
        EncounterIntent.OnHordeTransition(record, phase, state.episodeID, now)
    end
    local eventID = Facts.NewZombieAwarenessEventID(record, ZOMBIE_HORDE_MEMORY, now)
    local tacticalSpatial = Facts.BuildHordeSpatial(record, now, state.episodeID)
    Emit.EmitZombieAwareness(
        record, ZOMBIE_HORDE_MEMORY, "social.zombie_horde_detected", eventID,
        source or "zombie_observation", now, count, nil, phase,
        state.episodeID, nil, tacticalSpatial
    )
    return true, eventID, phase
end

function Hooks.RecordZombieStaminaRetreat(record, reason, now)
    if not record or record.alive == false or not record.id then
        return false, "invalid_observer"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    local count = record.runtime
        and record.runtime.combatThreatAssessment
        and record.runtime.combatThreatAssessment.hordeCount or 0
    local eventID = Facts.NewZombieAwarenessEventID(record, ZOMBIE_STAMINA_MEMORY, now)
    return Emit.EmitZombieAwareness(
        record, ZOMBIE_STAMINA_MEMORY, "social.zombie_stamina_retreat", eventID,
        "combat", now, count, tostring(reason or "recovering_stamina")
    ) > 0, eventID
end

H.CombatCall = Facts.Call
H.CombatAudit = Facts.Audit
H.CombatCoordinate = Facts.Coordinate
H.CombatDistanceSq = Facts.DistanceSq
H.CombatCanSee = Facts.CanSee
H.CombatRelationshipDelta = Facts.RelationshipDelta
H.CombatRelationshipState = Facts.RelationshipState
H.CombatRelationshipTier = Facts.RelationshipTier
H.CombatSocialRole = Facts.SocialRole
H.CombatDayIndex = Facts.DayIndex
H.CombatMemoryToday = Facts.MemoryToday
H.CombatRememberZombieAwareness = Facts.RememberZombieAwareness
H.CombatCountBand = Facts.CountBand
H.CombatPlayerCanHearNPC = Facts.PlayerCanHearNPC
H.CombatNewZombieAwarenessEventID = Facts.NewZombieAwarenessEventID
H.CombatEmitZombieAwareness = Emit.EmitZombieAwareness
H.ObserveSemanticEventFacts = Facts.ObserveEventFacts

return Hooks
