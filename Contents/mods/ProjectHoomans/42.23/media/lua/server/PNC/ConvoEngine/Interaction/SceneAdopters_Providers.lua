-- Opportunity provider registrations for Interaction Scene Adopters.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

local Providers = {}

function Providers.Register(Adopters, Context, Opportunity)
    local clean = Context.Clean
    local spatialSnapshot = Context.SpatialSnapshot
    local EXCURSION_INTENT = Context.EXCURSION_INTENT

    Opportunity.RegisterProvider({
        id = "projecthoomans.scene.combat_horde",
        order = 10,
        stimuli = { "DANGER_CHANGED" },
        propose = function(event, context)
            local participants = type(context) == "table"
                and context.participants or nil
            if type(participants) ~= "table" or #participants < 2 then
                return {}
            end
            local speakerID = clean(context.speakerID, 128)
            if not speakerID then return {} end
            local episodeID = clean(event.episodeID or event.id, 128)
            if not episodeID then return {} end
            local spatial = spatialSnapshot(event.spatial)
            return {
                id = "combat-horde:" .. episodeID,
                dedupeKey = "combat-horde:" .. episodeID,
                priority = 90,
                cooldownMs = Adopters.COMBAT_COOLDOWN_MS,
                participants = participants,
                audience = context.audience,
                topic = "COMBAT",
                ttlMs = 12000,
                maxTurns = 3,
                perceived = true,
                autoContinue = true,
                maxContinuationSteps = 2,
                world = {
                    danger = {
                        kind = "zombie_horde",
                        pressureBand = event.pressureBand,
                        nearbyCount = tonumber(event.nearbyCount) or 0,
                        phase = event.phase,
                        spatial = spatial,
                    },
                },
                worldEvents = { episodeID },
                stimulus = {
                    type = "DANGER_CHANGED",
                    responderID = speakerID,
                    intent = "COMBAT_HORDE_ALERT",
                    speechAct = "WARN",
                    subject = "ZOMBIE_HORDE",
                    topic = "COMBAT",
                    eventID = episodeID,
                    eventRefs = { episodeID },
                    worldPatch = {
                        danger = {
                            kind = "zombie_horde",
                            pressureBand = event.pressureBand,
                            nearbyCount = tonumber(event.nearbyCount) or 0,
                            phase = event.phase,
                            spatial = spatial,
                        },
                    },
                },
            }
        end,
    })

    Opportunity.RegisterProvider({
        id = "projecthoomans.scene.grounded_news",
        order = 20,
        stimuli = { "AMBIENT_SOCIAL_OPPORTUNITY" },
        propose = function(event, context)
            if type(context) ~= "table"
                or context.factVerified ~= true
                or type(context.participants) ~= "table"
                or #context.participants < 2
            then
                return {}
            end
            local factID = clean(event.factID, 128)
            local speakerID = clean(context.speakerID, 128)
            if not factID or not speakerID then return {} end
            return {
                id = "grounded-news:" .. factID,
                dedupeKey = "grounded-news:" .. factID,
                priority = 35,
                cooldownMs = Adopters.KNOWLEDGE_COOLDOWN_MS,
                participants = context.participants,
                audience = context.audience,
                topic = "NEWS",
                ttlMs = 15000,
                maxTurns = 4,
                perceived = true,
                autoContinue = true,
                maxContinuationSteps = 3,
                stimulus = {
                    type = "AMBIENT_SOCIAL_OPPORTUNITY",
                    responderID = speakerID,
                    intent = "SHARE_GROUNDED_NEWS",
                    speechAct = "DISCLOSE",
                    subject = clean(event.kind, 96) or "NEWS",
                    topic = "NEWS",
                    factRefs = { factID },
                    eventRefs = event.eventID and { event.eventID } or {},
                },
            }
        end,
    })

    Opportunity.RegisterProvider({
        id = "projecthoomans.scene.community_excursion",
        order = 30,
        stimuli = { "TASK_EVENT" },
        propose = function(event, context)
            local participants = type(context) == "table"
                and context.participants or nil
            local intent = EXCURSION_INTENT[tostring(event.state or "")]
            if not intent or type(participants) ~= "table"
                or #participants < 2
            then
                return {}
            end
            local speakerID = clean(participants[1].id, 128)
            local excursionID = clean(event.excursionID or event.id, 128)
            if not speakerID or not excursionID then return {} end
            local revision = math.max(
                0, math.floor(tonumber(event.revision) or 0)
            )
            local eventRef = table.concat({
                "excursion",
                excursionID,
                tostring(event.state),
                tostring(revision),
            }, ":")
            return {
                id = eventRef,
                dedupeKey = eventRef,
                priority = 20,
                cooldownMs = Adopters.EXCURSION_COOLDOWN_MS,
                participants = participants,
                audience = context.audience,
                topic = "EXCURSION",
                ttlMs = 12000,
                maxTurns = 3,
                perceived = true,
                autoContinue = true,
                maxContinuationSteps = 2,
                stimulus = {
                    type = "TASK_EVENT",
                    responderID = speakerID,
                    intent = intent,
                    speechAct = "INFORM",
                    subject = "COMMUNITY_EXCURSION",
                    topic = "EXCURSION",
                    eventRefs = { eventRef },
                    modifiers = {
                        excursionState = tostring(event.state),
                        excursionRevision = revision,
                    },
                },
            }
        end,
    })
end

return Providers
