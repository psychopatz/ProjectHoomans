-- Zombie awareness semantic speech emission pipeline.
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
local Const = PNC.Const
local Network = PNC.Network
local EncounterIntent = PNC.ConvoEngine
    and PNC.ConvoEngine.CombatEncounterIntent
    or require "PNC/ConvoEngine/PNC_SemanticCombatEncounterIntent"
local CombatReactionProfile = PNC.ConvoEngine
    and PNC.ConvoEngine.CombatReactionProfile
    or require "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile"
local CombatMoment = PNC.ConvoEngine
    and PNC.ConvoEngine.CombatMoment
    or require "PNC/ConvoEngine/PNC_SemanticCombatMoment"
local BanterArbiter = PNC.ConvoEngine and PNC.ConvoEngine.CombatBanterArbiter
    or require "PNC/ConvoEngine/CombatBanterArbiter"
local TacticalLanguage = PNC.ConvoEngine
    and PNC.ConvoEngine.TacticalSpatialLanguage
    or require "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"
local SocialReactions = PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions or nil
if not SocialReactions then
    local ok, loaded = pcall(require, "PNC/ConvoEngine/Social/Reaction")
    SocialReactions = ok and loaded or nil
end

local Facts = require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness_Facts"

local WITNESS_RADIUS = tonumber(Const and Const.ZOMBIE_TARGET_RADIUS) or 12
local ZOMBIE_AWARENESS_PRESENTATION_COOLDOWN_MS = 12000

local Emit = {}

local function deliverAwareness(player, npcID, eventType, result)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.safeBoundary) == "function" then
        return util.safeBoundary(
            "CombatAwareness.SendConversationRelationshipForNPC",
            Network.SendConversationRelationshipForNPC,
            player, npcID, eventType, result
        )
    end
    return pcall(Network.SendConversationRelationshipForNPC, player, npcID, eventType, result)
end

function Emit.EmitZombieAwareness(
    record, eventType, speechEventID, eventID, source, now,
    count, reason, phase, episodeID, tacticalPrompt, tacticalSpatial
)
    local npcID = tostring(record and record.id or "")
    local radiusSq = WITNESS_RADIUS * WITNESS_RADIUS
    local role = Facts.SocialRole(record)
    local worldAgeHours = H.WorldAgeHours()
    local band = Facts.CountBand(count)
    local emitted = 0
    if npcID == "" or not Core or type(Core.ForEachPlayer) ~= "function" then
        return 0
    end
    Core.ForEachPlayer(function(player)
        if not player or not Facts.PlayerCanHearNPC(player, record, radiusSq) then
            return
        end
        if tacticalPrompt == true
            and EncounterIntent
            and type(EncounterIntent.MatchesOwner) == "function"
            and EncounterIntent.MatchesOwner(record, player) ~= true
        then
            return
        end
        local playerKey = Hooks.ResolvePlayerKey(player)
        if not playerKey then return end
        if not Network or type(Network.SendConversationRelationshipForNPC) ~= "function" then
            return
        end
        local relationship = record.social and record.social.relationships
            and record.social.relationships[playerKey] or nil
        local state = Facts.RelationshipState(relationship)
        local speakerRole = (state == "enemy" or state == "rival") and "hostile" or role
        local tier = Facts.RelationshipTier(relationship)
        local combatProfile = CombatReactionProfile
            and type(CombatReactionProfile.Build) == "function"
            and CombatReactionProfile.Build(record, playerKey, {
                role = "witness", actorKind = "player",
                zombieObservation = record.runtime and record.runtime.zombieObservation,
            }) or nil
        local encounter = EncounterIntent
            and type(EncounterIntent.Snapshot) == "function"
            and EncounterIntent.Snapshot(record) or nil
        local presentationClass = tacticalPrompt == true and "TACTICAL_PROMPT" or "BARK"
        local momentKind = tacticalPrompt == true and "tactical_prompt"
            or eventType == Facts.ZOMBIE_HORDE_MEMORY and "horde_warning" or "combat_warning"
        local combatMoment = CombatMoment.Build({
            kind = momentKind, eventType = eventType, actorKind = "npc", actorID = npcID,
            targetKind = "zombie_group", outcome = "observed",
            pressureBand = Facts.PressureBand(count),
            nearbyCount = math.max(0, math.floor(tonumber(count) or 0)),
            reactionMood = combatProfile and combatProfile.combatReactionMood or "steady",
            reactionStyle = combatProfile and combatProfile.combatReactionStyle or "practical",
            relationshipState = state, relationshipTier = tier,
            encounterID = episodeID, encounterIntent = encounter and encounter.intent,
            presentationClass = presentationClass, source = source, occurredAt = now,
        })
        local awarenessFamily = tacticalPrompt == true and "horde_tactical_prompt" or tostring(eventType)
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        local awarenessCooldownMs = ZOMBIE_AWARENESS_PRESENTATION_COOLDOWN_MS
        if Dir then
            if type(Dir.GetDensityProfile) == "function" then
                local dProf = Dir.GetDensityProfile()
                awarenessCooldownMs = math.floor(awarenessCooldownMs * (tonumber(dProf and dProf.cooldownScale) or 1.0))
            end
            if type(Dir.GateEmitter) == "function" then
                local dirTopic = tacticalPrompt == true and "combat_tactical_prompt" or "combat_awareness"
                local dirOk = Dir.GateEmitter(dirTopic, record, {
                    scopeKey = "awareness:" .. tostring(playerKey) .. ":" .. awarenessFamily,
                    now = now,
                })
                if not dirOk then return end
            end
        end
        local allowed = BanterArbiter.Reserve({
            streamKey = "awareness:" .. tostring(playerKey) .. ":" .. awarenessFamily,
            now = now, cooldownMs = awarenessCooldownMs, maxSpeakers = 1,
            speakerID = npcID, audienceKey = tostring(playerKey), family = awarenessFamily,
            speakerCooldownMs = 0, familyCooldownMs = awarenessCooldownMs,
            priorityHoldMs = tacticalPrompt == true and 4000 or 900,
            priority = combatMoment.priority, moment = combatMoment,
        })
        if allowed ~= true then return end
        local memoryID = Facts.RememberZombieAwareness(
            record, playerKey, eventType, worldAgeHours, band, source
        )
        local context = {
            eventType = eventType, memoryID = memoryID, memoryType = eventType,
            source = source, zombieCountBand = band, combatPressure = Facts.PressureBand(count),
            nearbyZombieCount = math.max(0, math.floor(tonumber(count) or 0)),
            hordePhase = phase, hordeEpisodeID = episodeID,
            combatTacticalPrompt = tacticalPrompt == true, tacticalSpatial = tacticalSpatial,
            tacticalPresentationMode = tacticalSpatial and tacticalSpatial.presentationMode or "omitted",
            tacticalPresentationReason = tacticalSpatial and tacticalSpatial.presentationReason or "spatial_unavailable",
            presentationClass = presentationClass,
            combatMoment = CombatMoment.Snapshot(combatMoment),
            combatReactionStyle = combatProfile and combatProfile.combatReactionStyle or "practical",
            combatReactionMood = combatProfile and combatProfile.combatReactionMood or "steady",
            factRefs = { eventID },
            semanticEventFacts = Facts.BuildAwarenessFacts(
                record, eventID, eventType, band, count, reason, phase, episodeID, tacticalSpatial
            ),
            retreatReason = reason, npcType = role, socialRole = speakerRole,
            relationshipState = state, relationshipTier = tier,
        }
        if memoryID then context.factRefs[#context.factRefs + 1] = memoryID end
        context.factRefs[#context.factRefs + 1] = tostring(eventID) .. ":location"
        context.factRefs[#context.factRefs + 1] = tostring(eventID) .. ":quantity"
        local realization = SocialReactions
            and type(SocialReactions.Resolve) == "function"
            and SocialReactions.Resolve({
                eventType = eventType, act = "REACT", topic = "combat",
                context = context, eventID = eventID, npcID = npcID,
            }) or nil
        if realization and tacticalSpatial then
            local decorated, spatialReason, spatialMetadata = TacticalLanguage.Decorate(
                realization.fallback, "zombie_group", tacticalSpatial, tacticalSpatial.presentationMode
            )
            if spatialMetadata then
                realization.fallback = decorated
                realization.tacticalSpatialPresentation = spatialMetadata
                context.tacticalSpatialPresentation = spatialMetadata
            else
                context.tacticalPresentationReason = spatialReason or context.tacticalPresentationReason
            end
        end
        if not realization or type(realization.fallback) ~= "string" or realization.fallback == "" then
            if BanterArbiter and type(BanterArbiter.RecordPresentation) == "function" then
                BanterArbiter.RecordPresentation({
                    accepted = false, reason = "semantic_realization_unavailable",
                    at = now, speakerID = npcID, audienceKey = tostring(playerKey),
                    family = awarenessFamily, moment = combatMoment, eventRef = eventID,
                    tacticalSpatial = tacticalSpatial,
                    tacticalPresentation = {
                        mode = tacticalSpatial and tacticalSpatial.presentationMode or "omitted",
                        reason = context.tacticalPresentationReason,
                    },
                })
            end
            Facts.Audit({
                "luaSide=server", "event=SemanticAwarenessPresentation", "phase=selection",
                "result=false", "reason=semantic_realization_unavailable",
                "eventID=" .. tostring(eventID), "npcID=" .. tostring(npcID),
            })
            return
        end
        presentationClass = realization.presentationClass or presentationClass
        context.presentationClass = presentationClass
        context.eventRef = eventID
        context.offerIDs = realization.offerIDs or {}
        local result = {
            lightweightBark = tacticalPrompt ~= true,
            source = eventType, eventID = eventID, npcID = npcID,
            meaningful = false, transientInteraction = true,
            interactionTTLHours = tacticalPrompt == true and 15 / 3600 or 10 / 3600,
            ambientFlavor = {
                eventID = eventID, eventRef = eventID,
                speechEventID = realization.realizationID, text = realization.fallback,
                semanticOwned = true, eventType = eventType,
                act = realization.semanticAct or "REACT", topic = realization.topic or "combat",
                responsePlanID = realization.responsePlanID,
                poolID = realization.realizationFamily,
                realizationFamily = realization.realizationFamily,
                realizationID = realization.realizationID,
                factRefs = realization.groundedFactRefs, offerIDs = realization.offerIDs,
                semanticEventFacts = context.semanticEventFacts,
                family = "zombie_awareness", priority = combatMoment.priority,
                weight = 0.25, llmEligible = false, memoryEligible = false,
                npcID = npcID, npcType = role, socialRole = speakerRole,
                relationshipState = state, relationshipTier = tier, mergeKey = eventID,
                cooldowns = {
                    familyMs = ZOMBIE_AWARENESS_PRESENTATION_COOLDOWN_MS,
                    speakerMs = tacticalPrompt == true and 0 or 2500,
                    ambientMs = tacticalPrompt == true and 4500 or 1200,
                    mergeWindowMs = 0,
                },
                ttlMs = 8000, holdMs = tacticalPrompt == true and 1800 or 1000,
                context = context, presentationClass = presentationClass,
                combatMoment = CombatMoment.Snapshot(combatMoment),
                source = { kind = "semantic_speech", channel = "combat", eventType = eventType },
            },
        }
        local ok, sent = deliverAwareness(player, npcID, eventType, result)
        local delivered = ok and sent == true
        if BanterArbiter and type(BanterArbiter.RecordPresentation) == "function" then
            BanterArbiter.RecordPresentation({
                accepted = delivered,
                reason = delivered and "presentation_sent"
                    or ok and "presentation_transport_refused" or "presentation_transport_error",
                at = now, speakerID = npcID, audienceKey = tostring(playerKey),
                family = awarenessFamily, moment = combatMoment, eventRef = eventID,
                responsePlanID = realization.responsePlanID,
                realizationID = realization.realizationID,
                presentationClass = presentationClass, offerIDs = realization.offerIDs,
                tacticalSpatial = tacticalSpatial,
                tacticalPresentation = context.tacticalSpatialPresentation or {
                    mode = tacticalSpatial and tacticalSpatial.presentationMode or "omitted",
                    reason = context.tacticalPresentationReason,
                },
            })
        end
        if delivered then emitted = emitted + 1 end
    end)
    return emitted
end

return Emit
