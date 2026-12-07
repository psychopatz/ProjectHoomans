-- Event-boundary triggers (combat horde, world knowledge, tasking, excursion)
-- for Interaction Scene Adopters. Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

local EncounterIntent = require "PNC/Semantics/PNC_SemanticCombatEncounterIntent"
local BanterArbiter = require "PNC/ConvoEngine/CombatBanterArbiter"

local Triggers = {}

function Triggers.Bind(Adopters, Context)
    local metrics = Adopters._metrics
    local clean = Context.Clean
    local spatialSnapshot = Context.SpatialSnapshot
    local factionID = Context.FactionID
    local EXCURSION_INTENT = Context.EXCURSION_INTENT

    function Adopters.OnHordeTransition(record, spec)
        metrics.hordeEvents = metrics.hordeEvents + 1
        spec = type(spec) == "table" and spec or {}
        local phase = tostring(spec.phase or "")
        if phase == "cleared" then
            metrics.postCombatEvents = (metrics.postCombatEvents or 0) + 1
            local participants, audience = Context.LocalCombatContext(Adopters, record)
            if #participants < 2 then
                return false, "scene_post_combat_no_local_teammate"
            end
            local episodeID = clean(spec.episodeID or spec.eventID, 128)
            if not episodeID then
                return false, "scene_post_combat_episode_missing"
            end
            local eventRef = episodeID .. ":cleared"
            local teamKey = EncounterIntent.OwnerKey(record)
                or factionID(record)
                or tostring(record.id)
            local Dir = PNC.Semantics and PNC.Semantics.ConversationDirector or nil
            if Dir and type(Dir.RecordStoryMoment) == "function" then
                Dir.RecordStoryMoment("world:nearby", {
                    kind = "horde_cleared",
                    topic = "post_combat_clear",
                    actorId = record.id,
                    salience = 74,
                    ttlMs = 420000,
                }, tonumber(spec.now) or (PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0))
            end
            local accepted, reason, result = Adopters.SubmitSocial({
                id = "post-combat:" .. eventRef,
                motive = "REACT",
                relevance = 0.8,
                priority = 55,
                eventType = "DANGER_CHANGED",
                eventID = eventRef,
                intent = "POST_COMBAT_CLEAR",
                speechAct = "INFORM",
                subject = "ZOMBIE_HORDE",
                topic = "COMBAT",
                speakerID = tostring(record.id),
                recipientID = tostring(participants[2].id),
                participants = participants,
                audience = audience,
                eventRefs = { episodeID, eventRef },
                modifiers = {
                    hordePhase = "cleared",
                    pressureBand = spec.pressureBand,
                    nearbyCount = tonumber(spec.nearbyCount) or 0,
                },
                perceived = true,
                ttlMs = 10000,
                maxTurns = 3,
                cooldownMs = Adopters.POST_COMBAT_COOLDOWN_MS,
                areaKey = "combat-team:" .. tostring(teamKey),
                maxSocialSteps = 2,
            })
            return accepted, result or reason
        end
        if phase ~= "started" then
            return false, "scene_horde_not_initial_transition"
        end
        local participants, audience = Context.LocalCombatContext(Adopters, record)
        if #participants < 2 then
            return false, "scene_horde_no_local_teammate"
        end

        local episodeID = clean(spec.episodeID or spec.eventID, 128)
        if not episodeID then return false, "scene_horde_episode_missing" end
        local teamKey = EncounterIntent.OwnerKey(record)
            or factionID(record)
            or tostring(record.id)
        local allowed, banterReason = BanterArbiter.Reserve({
            streamKey = "scene:horde:" .. episodeID,
            now = tonumber(spec.now) or 0,
            cooldownMs = Adopters.COMBAT_COOLDOWN_MS,
            maxSpeakers = 1,
            speakerID = tostring(record.id),
            audienceKey = "scene-team:" .. tostring(teamKey),
            family = "scene_horde_exchange",
            speakerCooldownMs = 4000,
            familyCooldownMs = Adopters.COMBAT_COOLDOWN_MS,
            priorityHoldMs = 5000,
            priority = 90,
            moment = {
                kind = "horde_tactical_scene",
                eventType = "zombie_horde_encounter",
                actorKind = "npc",
                actorID = tostring(record.id),
                targetKind = "zombie_group",
                pressureBand = spec.pressureBand,
                nearbyCount = tonumber(spec.nearbyCount) or 0,
                encounterID = episodeID,
                presentationClass = "TACTICAL_PROMPT",
                source = spec.source or "zombie_observation",
                occurredAt = tonumber(spec.now) or 0,
                priority = 90,
            },
        })
        if allowed ~= true then
            return false, banterReason or "scene_horde_banter_suppressed"
        end

        local result = Adopters.Manager():Admit({
            type = "DANGER_CHANGED",
            id = episodeID,
            episodeID = episodeID,
            phase = "started",
            pressureBand = spec.pressureBand,
            nearbyCount = tonumber(spec.nearbyCount) or 0,
            spatial = spatialSnapshot(spec.spatial),
        }, {
            authority = "combat_horde_awareness",
            participants = participants,
            audience = audience,
            speakerID = tostring(record.id),
        })
        return result.accepted == true, result
    end

    function Adopters.OnWorldKnowledgeFact(spec)
        metrics.knowledgeEvents = metrics.knowledgeEvents + 1
        spec = type(spec) == "table" and spec or {}
        local factID = clean(spec.factID, 128)
        if not factID then return false, "scene_fact_missing" end
        local participants, audience = Context.LocalKnowledgeContext(Adopters, spec)
        if #participants < 2 then
            return false, "scene_fact_no_local_pair"
        end
        local speaker = participants[1]
        local world = PNC.WorldKnowledge
        local speakerRecord = speaker and speaker.actor
        if not world or type(world.Explain) ~= "function"
            or not speakerRecord
            or world.Explain(speakerRecord, factID) == nil
        then
            return false, "scene_fact_speaker_unknown"
        end

        local recipient = participants[2]
        local accepted, reason, result = Adopters.SubmitSocial({
            id = "social-news:" .. tostring(clean(spec.eventID, 128) or factID),
            motive = "INFORM",
            relevance = tonumber(spec.relevance) or 0.8,
            priority = tonumber(spec.priority) or 35,
            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
            eventID = clean(spec.eventID, 128),
            intent = "SHARE_GROUNDED_NEWS",
            speechAct = "DISCLOSE",
            subject = clean(spec.kind, 96) or "NEWS",
            topic = "NEWS",
            speakerID = tostring(speaker.id),
            recipientID = tostring(recipient.id),
            participants = participants,
            audience = audience,
            factRefs = { factID },
            eventRefs = spec.eventID and { tostring(spec.eventID) } or {},
            perceived = true,
            ttlMs = 15000,
            maxTurns = 4,
            cooldownMs = Adopters.KNOWLEDGE_COOLDOWN_MS,
            areaKey = clean(spec.areaKey, 96)
                or clean(spec.factionID, 96)
                or "knowledge-local",
            maxSocialSteps = 3,
        })
        if not accepted then return false, reason end
        return true, result
    end

    function Adopters.OnTaskEvent(_, event)
        metrics.taskEvents = (metrics.taskEvents or 0) + 1
        event = type(event) == "table" and event or {}
        local eventType = tostring(event.type or "")
        local intent, motive, relevance
        if eventType == "TASK_LEASE_CREATED" then
            intent = "TASK_WORK_ASSIGNED"
            motive = "COORDINATE"
            relevance = 0.55
        elseif eventType == "TASK_LEASE_RELEASED"
            and tostring(event.cause or "") == "complete"
        then
            intent = "TASK_WORK_COMPLETED"
            motive = "ACKNOWLEDGE"
            relevance = 0.60
        else
            return true, "scene_task_event_ignored"
        end

        local registry = PNC.Registry
        local record = registry and type(registry.Get) == "function"
            and registry.Get(event.npcId) or nil
        if not record or record.alive == false then
            return true, "scene_task_actor_unavailable"
        end
        local participants, audience = Context.LocalCombatContext(Adopters, record)
        if #participants < 2 then
            return true, "scene_task_no_local_teammate"
        end
        local payload = type(event.payload) == "table" and event.payload or {}
        local eventRef = clean(event.id, 128)
            or table.concat({
                "task-social",
                tostring(record.id),
                tostring(eventType),
                tostring(event.revision or 0),
            }, ":")
        local teamKey = EncounterIntent.OwnerKey(record)
            or factionID(record)
            or tostring(record.id)

        local accepted, reason, result = Adopters.SubmitSocial({
            id = "social-task:" .. eventRef,
            motive = motive,
            relevance = relevance,
            priority = eventType == "TASK_LEASE_RELEASED" and 28 or 32,
            eventType = "TASK_EVENT",
            eventID = eventRef,
            intent = intent,
            speechAct = "INFORM",
            subject = "WORK",
            topic = "WORK",
            speakerID = tostring(record.id),
            recipientID = tostring(participants[2].id),
            participants = participants,
            audience = audience,
            eventRefs = { eventRef },
            modifiers = {
                taskEventType = eventType,
                taskID = clean(payload.taskId, 128),
                sourceDomain = clean(payload.sourceDomain, 96),
                taskPhase = clean(payload.phase or payload.to, 64),
            },
            perceived = true,
            ttlMs = 10000,
            maxTurns = 3,
            cooldownMs = Adopters.TASK_SOCIAL_COOLDOWN_MS,
            areaKey = "task-team:" .. tostring(teamKey),
            maxSocialSteps = 2,
        })
        return true, accepted and "scene_task_social_admitted"
            or reason or "scene_task_social_suppressed", result
    end

    function Adopters.OnExcursionChanged(payload)
        metrics.excursionEvents = metrics.excursionEvents + 1
        payload = type(payload) == "table" and payload or {}
        if tostring(payload.reason or "") ~= "phase_changed" then
            return true, "scene_excursion_non_phase_change"
        end
        local fID = clean(payload.factionID, 128)
        if not fID then return false, "scene_excursion_faction_missing" end
        local participants, audience = Context.ExcursionContext(Adopters, fID)
        if #participants < 2 then
            return true, "scene_excursion_no_local_pair"
        end
        local intent = EXCURSION_INTENT[tostring(payload.state or "")]
        if not intent then return true, "scene_excursion_state_ignored" end
        local eventRef = table.concat({
            "excursion",
            tostring(clean(payload.id, 128) or fID),
            tostring(payload.state or ""),
            tostring(math.max(0, math.floor(tonumber(payload.revision) or 0))),
        }, ":")
        local accepted, reason = Adopters.SubmitSocial({
            id = eventRef,
            motive = "INFORM",
            relevance = 0.7,
            priority = 20,
            eventType = "TASK_EVENT",
            eventID = eventRef,
            intent = intent,
            speechAct = "INFORM",
            subject = "COMMUNITY_EXCURSION",
            topic = "EXCURSION",
            speakerID = tostring(participants[1].id),
            recipientID = tostring(participants[2].id),
            participants = participants,
            audience = audience,
            eventRefs = { eventRef },
            modifiers = {
                excursionState = tostring(payload.state or ""),
                excursionRevision = tonumber(payload.revision) or 0,
            },
            perceived = true,
            ttlMs = 12000,
            maxTurns = 3,
            cooldownMs = Adopters.EXCURSION_COOLDOWN_MS,
            areaKey = fID,
            maxSocialSteps = 2,
        })
        return true, accepted and "scene_excursion_admitted"
            or reason or "scene_excursion_suppressed"
    end
end

return Triggers
