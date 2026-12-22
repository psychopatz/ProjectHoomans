if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

-- Server-authoritative social greeting transaction provider.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.SocialGreeting = PNC.SocialGreeting or {}
local Service = PNC.SocialGreeting
if not Service.Internal then return Service end
local Internal = Service.Internal
local Relationships = Internal.Relationships
local Interactions = Internal.Interactions
local Meeting = Internal.Meeting
local PresentationAnimations = Internal.PresentationAnimations
local Network = Internal.Network
local worldAgeHours = Internal.WorldAgeHours
local relationshipSummary = Internal.RelationshipSummary
local relationshipDelta = Internal.RelationshipDelta
local effectFor = Internal.EffectFor
local playerKey = Internal.PlayerKey
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
local InteractionPersistence = PNC.Conversation
    and PNC.Conversation.InteractionLifecyclePersistence or nil
local CompanionSpeech = PNC.ConvoEngine and PNC.ConvoEngine.CompanionSpeech or nil
if not CompanionSpeech then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/CompanionSpeech"
    )
    CompanionSpeech = ok and loaded or nil
end
local ContextProviders = PNC.ConvoEngine
    and PNC.ConvoEngine.SocialContext or nil
if type(ContextProviders) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/Core/Social/PNC_SemanticSocialContext"
    )
    ContextProviders = ok and loaded or nil
end

local function greetingFactRefs(details)
    local refs = {}
    if details and details.memoryID then refs[#refs + 1] = details.memoryID end
    if details and details.memoryType then refs[#refs + 1] = details.memoryType end
    return refs
end

function Service.TryGreet(player, target, at, actorKey)
    local npcID = tostring(target and target.id or "")
    local record = target and target.record or nil
    local relationship
    local npcType
    local tier
    local day
    local eventID
    local definition
    local applied
    local reason
    local details
    local afterRelationship
    local before
    local after
    local delta
    local presentationEventID
    local greetingState
    local realization
    local semanticContext
    local beatID
    local meetingOK
    local meetingReason
    if npcID == "" or not record or not player then
        return false, "invalid_target"
    end
    if player.isDead and player:isDead() then
        return false, "player_unavailable"
    end
    if target.meetingEligible == false then
        return false, target.meetingReason or "not_meeting"
    elseif target.meetingEligible ~= true then
        meetingOK, meetingReason = Meeting.CanPlayerMeetNPC(
            player,
            record,
            target.body,
            Service.GREETING_RADIUS
        )
        if not meetingOK then return false, meetingReason end
    end
    actorKey = tostring(actorKey or playerKey(player))
    at = worldAgeHours(at)
    relationship = Relationships and Relationships.Get
        and Relationships.Get(npcID, actorKey) or nil
    npcType = ContextProviders and ContextProviders.ResolveNPCType
        and ContextProviders.ResolveNPCType(record) or "neutral"
    if not Interactions
        or not Interactions.IsAutomaticGreetingEligible
        or not Interactions.IsAutomaticGreetingEligible(
            relationship,
            npcType
        )
    then
        return false, "relationship_not_eligible"
    end
    if Interactions.HasGreetingToday
        and Interactions.HasGreetingToday(relationship, at)
    then
        return false, "already_greeted_today"
    end
    definition = PNC.SocialEventDefinitions
        and PNC.SocialEventDefinitions.npc_proximity_greeting or nil
    if not definition or not Relationships
        or not Relationships.ApplyConversationEffect
    then
        return false, "relationship_service_unavailable"
    end
    day = Interactions.DayIndex(at)
    greetingState = "first"
    tier = ContextProviders and ContextProviders.ResolveRelationshipTier
        and ContextProviders.ResolveRelationshipTier(relationship)
        or "reserved"
    eventID = "conversation:proximity_greeting:" .. actorKey .. ":"
        .. npcID .. ":day:" .. tostring(day)
    semanticContext = {
        npcID = npcID,
        eventID = eventID,
        npcType = npcType,
        actorRole = npcType,
        relationshipTier = tier,
        greetingState = greetingState,
        relationshipState = relationship and relationship.state,
        relationshipAttitude = relationship and relationship.attitude,
        socialStyle = relationship and relationship.state == "friend"
            and "friendly" or nil,
    }
    if not CompanionSpeech
        or type(CompanionSpeech.ResolveGreeting) ~= "function"
    then
        return false, "semantic_realization_unavailable"
    end
    realization = CompanionSpeech.ResolveGreeting(semanticContext)
    if not realization then
        return false, "semantic_greeting_plan_unavailable"
    end
    before = relationshipSummary(relationship, true, npcID)
    applied, reason, details = Relationships.ApplyConversationEffect(
        npcID,
        actorKey,
        effectFor(definition),
        {
            blockID = "social_greeting",
            choiceID = "proximity_greeting",
            outcomeID = actorKey .. ":" .. npcID .. ":" .. tostring(day),
            eventID = eventID,
            interactionType = definition.id,
            worldAgeHours = at,
            sourceSystem = "proximity_greeting",
            interaction = {
                kind = "npc_proximity_greeting",
                source = "proximity_greeting",
                interactionType = definition.id,
                semanticAct = realization.semanticAct,
                semanticTopic = realization.topic,
                responsePlanID = realization.responsePlanID,
                realizationFamily = realization.realizationFamily,
                realizationID = realization.realizationID,
                npcType = npcType,
                relationshipTier = tier,
                greetingState = greetingState,
                greetingDay = day,
                applied = true,
            },
        }
    )
    if applied ~= true then return false, reason or "not_applied" end
    afterRelationship = details and details.relationship or nil
    if not afterRelationship and Relationships.Get then
        afterRelationship = Relationships.Get(npcID, actorKey)
    end
    after = relationshipSummary(afterRelationship, true, npcID)
    delta = relationshipDelta(before, after)
    presentationEventID = details and details.eventID or eventID
    beatID = "beat:social_greeting:" .. tostring(presentationEventID)
    local interaction
    if InteractionLifecycle
        and type(InteractionLifecycle.Envelope) == "table"
        and type(InteractionLifecycle.Envelope.NPCSpeech) == "function"
        and InteractionPersistence
        and type(InteractionPersistence.RecordNPCSpeech) == "function"
    then
        interaction = InteractionLifecycle.Envelope.NPCSpeech({
            npcID = npcID,
            targetID = actorKey,
            playerUUID = actorKey,
            act = "GREET",
            topic = "greeting",
            beatID = beatID,
            responsePlanID = "social.greeting",
            eventRef = presentationEventID,
            flowID = "social_greeting",
            poolID = realization.realizationFamily,
            factRefs = greetingFactRefs(details),
            provenance = {
                responsePlanID = realization.responsePlanID,
                realizationFamily = realization.realizationFamily,
                realizationID = realization.realizationID,
            },
            worldHour = at,
        })
        if interaction then
            local recorded, recordReason =
                InteractionPersistence.RecordNPCSpeech({
                    npcID = npcID,
                    targetID = actorKey,
                    playerUUID = actorKey,
                    act = "GREET",
                    topic = "greeting",
                    beatID = beatID,
                    responsePlanID = "social.greeting",
                    eventRef = presentationEventID,
                    flowID = "social_greeting",
                    poolID = realization.realizationFamily,
                    factRefs = greetingFactRefs(details),
                    provenance = {
                        responsePlanID = realization.responsePlanID,
                        realizationFamily = realization.realizationFamily,
                        realizationID = realization.realizationID,
                    },
                    expectedReplies = { "GREET", "ACK", "THANK" },
                    worldHour = at,
                    meaningful = true,
                })
            if not recorded and PNC.Core
                and type(PNC.Core.LogWarn) == "function"
            then
                PNC.Core.LogWarn(
                    "social greeting lifecycle failed reason="
                        .. tostring(recordReason or "unknown")
                )
            end
        end
    end
    local nowMsVal = PNC.Core and type(PNC.Core.Now) == "function"
        and tonumber(PNC.Core.Now()) or (tonumber(at) or 0) * 3600000
    local speechPerf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if speechPerf and type(speechPerf.Perform) == "function" then
        speechPerf.Perform(record, {
            anim = "greeting.wavehi",
            voice = "greet",
            faceX = player and type(player.getX) == "function" and tonumber(player:getX()) or nil,
            faceY = player and type(player.getY) == "function" and tonumber(player:getY()) or nil,
            reason = "proximity_greeting",
        }, nowMsVal)
    elseif PresentationAnimations and PresentationAnimations.Request then
        -- Fallback when SpeechPerformance is unavailable in isolated unit tests.
        PresentationAnimations.Request(
            record,
            target.body,
            "greeting.wavehi",
            {
                eventID = presentationEventID,
                reason = "proximity_greeting",
            }
        )
    end
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if transport and type(transport.DeliverToPlayer) == "function"
        and Network and type(Network.SendConversationRelationshipForNPC) == "function"
    then
        -- Unified single-packet greeting delivery via SpeechTransport (acoustic CanHear,
        -- recent-line LRU, bubble floor, BeatsAudit, and relationship summary in one send).
        transport.DeliverToPlayer(player, record, nowMsVal, {
            eventType = "proximity_greeting",
            eventRef = presentationEventID,
            speechEventID = realization.realizationID or "proximity_greeting",
            text = realization.fallback,
            act = realization.semanticAct or "GREET",
            domain = "social",
            topic = realization.topic or "social.greeting",
            channel = "social",
            lane = "beat",
            family = "proximity_greeting",
            priority = 45,
            cooldownMs = 0,
            familyCooldownMs = 0,
            lightweightBark = false,
            meaningful = true,
            poolID = realization.realizationFamily,
            responsePlanID = realization.responsePlanID,
            realizationFamily = realization.realizationFamily,
            realizationID = realization.realizationID,
            factRefs = realization.groundedFactRefs,
            context = {
                source = "proximity_greeting",
                npcType = npcType,
                relationshipTier = tier,
                greetingState = greetingState,
                greetingDay = day,
            },
        })
    else
        if Network and Network.SendConversationRelationshipForNPC then
            Network.SendConversationRelationshipForNPC(
                player,
                npcID,
                "proximity_greeting",
                {
                    source = "proximity_greeting",
                    eventID = presentationEventID,
                    relationshipBefore = before,
                    relationshipAfter = after,
                    relationshipDelta = delta,
                    npcID = npcID,
                }
            )
        end
        if Network and Network.SendSocialGreeting then
            Network.SendSocialGreeting(player, {
                eventID = presentationEventID,
                npcID = npcID,
                poolID = realization.realizationFamily,
                resolvedText = realization.fallback,
                semanticAct = realization.semanticAct,
                topic = realization.topic,
                responsePlanID = realization.responsePlanID,
                realizationFamily = realization.realizationFamily,
                realizationID = realization.realizationID,
                factRefs = realization.groundedFactRefs,
                npcType = npcType,
                relationshipTier = tier,
                greetingState = greetingState,
                greetingDay = day,
                relationshipBefore = before,
                relationshipAfter = after,
                relationshipDelta = delta,
                applied = true,
                memoryID = details and details.memoryID or nil,
                memoryType = details and details.memoryType
                    or definition.targetMemory.type,
                interactionType = definition.id,
                interaction = interaction,
            })
        end
    end
    return true, {
        npcID = npcID,
        eventID = details and details.eventID or eventID,
        poolID = realization.realizationFamily,
        resolvedText = realization.fallback,
        semanticAct = realization.semanticAct,
        topic = realization.topic,
        responsePlanID = realization.responsePlanID,
        realizationFamily = realization.realizationFamily,
        realizationID = realization.realizationID,
        factRefs = realization.groundedFactRefs,
        npcType = npcType,
        relationshipTier = tier,
        greetingState = greetingState,
        greetingDay = day,
        relationshipBefore = before,
        relationshipAfter = after,
        relationshipDelta = delta,
        applied = true,
        memoryID = details and details.memoryID or nil,
        memoryType = details and details.memoryType
            or definition.targetMemory.type,
        interactionType = definition.id,
    }
end


return Service
