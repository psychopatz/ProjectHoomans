if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Authority = PNC.PlayerEmoteInteractionAuthority
local I = Authority.Internal
local Core, Registry, Interactions, Relationships, RelationshipPresentation =
    I.Core, I.Registry, I.Interactions, I.Relationships, I.RelationshipPresentation
local InteractionLifecycle, InteractionPersistence, RealizationAuthority, CompanionSpeech, ContextProviders =
    I.InteractionLifecycle, I.InteractionPersistence, I.RealizationAuthority, I.CompanionSpeech, I.ContextProviders
local text, worldAgeHours, relationshipSummary, relationshipDelta, effectFor, cooldownFor, summaryFor =
    I.text, I.worldAgeHours, I.relationshipSummary, I.relationshipDelta, I.effectFor, I.cooldownFor, I.summaryFor

local function buildReplyInteraction(entry, at)
    local interaction = entry and entry.interaction or nil
    local Envelope = InteractionLifecycle
        and InteractionLifecycle.Envelope or nil
    if not interaction or not Envelope
        or type(Envelope.NPCSpeech) ~= "function"
    then
        return nil
    end
    local act = string.upper(tostring(interaction.act or "REACT"))
    local replyAct = act == "GREET" and "GREET"
        or act == "FAREWELL" and "FAREWELL"
        or act == "THANK" and "ACK"
        or act == "ACK" and "ACK"
        or act == "PRAISE" and "ACK"
        or "REACT"
    local eventID = entry.eventID or entry.interactionID
    return Envelope.NPCSpeech({
        npcID = entry.npcID,
        targetID = interaction.actorID,
        playerUUID = interaction.playerUUID,
        act = replyAct,
        topic = interaction.topic or interaction.eventType,
        beatID = "beat:emote:" .. tostring(eventID or "unknown"),
        responsePlanID = entry.responsePlanID
            or "social.emote." .. tostring(interaction.eventType or "reply"),
        poolID = entry.realizationFamily,
        provenance = {
            responsePlanID = entry.responsePlanID,
            realizationFamily = entry.realizationFamily,
            realizationID = entry.realizationID,
        },
        eventType = interaction.eventType,
        eventRef = eventID,
        factRefs = entry.memoryID and { entry.memoryID } or nil,
        worldHour = at,
    })
end

local function persistInteraction(entry, at)
    if not InteractionPersistence
        or type(InteractionPersistence.Apply) ~= "function"
        or type(entry) ~= "table"
        or entry.interaction == nil
    then
        return true
    end
    local interaction = entry.interaction
    local options = {
        meaningful = true,
        eventRef = entry.eventID,
        memory = entry.memoryType,
        worldHour = at,
    }
    local projection = type(InteractionPersistence.Project) == "function"
        and InteractionPersistence.Project(
            interaction.playerUUID,
            entry.npcID
        ) or nil
    local beat = projection and projection.thread
        and projection.thread.activeBeat or nil
    if beat and type(beat.expectedReplies) == "table" then
        for _, expected in ipairs(beat.expectedReplies) do
            expected = string.upper(tostring(expected or ""))
            if expected == string.upper(tostring(interaction.act or ""))
                or expected == string.upper(
                    tostring(interaction.gesture or "")
                )
            then
                options.resolveBeat = true
                break
            end
        end
    end
    local persisted, reason = InteractionPersistence.Apply(
        interaction,
        options
    )
    if not persisted and Core and type(Core.LogWarn) == "function" then
        Core.LogWarn(
            "interaction lifecycle apply failed reason="
                .. tostring(reason or "unknown")
        )
    end
    if not persisted then return false end
    if type(InteractionPersistence.RecordNPCSpeech) == "function" then
        local replyInteraction = buildReplyInteraction(entry, at)
        if not replyInteraction then return true end
        local recorded = InteractionPersistence.RecordNPCSpeech({
            npcID = entry.npcID,
            targetID = interaction.actorID,
            playerUUID = interaction.playerUUID,
            act = replyInteraction.act,
            topic = replyInteraction.topic,
            beatID = replyInteraction.provenance.beatID,
            responsePlanID = replyInteraction.provenance.responsePlanID,
            poolID = replyInteraction.provenance.poolID,
            eventType = replyInteraction.eventType,
            eventRef = replyInteraction.eventRef,
            factRefs = replyInteraction.factRefs,
            expectedReplies = { interaction.act, "ACK", "THANK" },
            worldHour = at,
            meaningful = true,
        })
        if recorded then entry.replyInteraction = replyInteraction end
    end
    return true
end

local function targetResult(target, definition, eventID, state)
    local before = state.relationshipBefore
    local after = state.relationshipAfter
    local accepted = state.accepted == true
    return {
        npcID = target.id,
        accepted = accepted,
        applied = state.applied == true,
        reason = state.reason,
        eventID = state.applied == true and state.eventID or nil,
        interactionID = eventID,
        interactionType = definition.eventType,
        memoryID = state.memoryID,
        memoryType = state.memoryType,
        relationshipBefore = before,
        relationshipAfter = after,
        relationshipDelta = accepted and relationshipDelta(before, after)
            or nil,
        moraleDelta = state.moraleDelta or 0,
        npcType = state.npcType,
        relationshipTier = state.relationshipTier,
        greetingState = state.greetingState,
        greetingDay = state.greetingDay,
        interaction = state.interaction,
        replyInteraction = state.replyInteraction,
        resolvedText = accepted and state.resolvedText or nil,
        responsePlanID = accepted and state.responsePlanID or nil,
        realizationFamily = accepted and state.realizationFamily or nil,
        realizationID = accepted and state.realizationID or nil,
        factRefs = accepted and state.factRefs or nil,
    }
end

local function processTarget(
    player,
    actorKey,
    at,
    target,
    definition,
    socialDefinition,
    effect,
    requestID
)
    local eventID = "conversation:vanilla_emote:" .. tostring(actorKey) .. ":"
        .. requestID .. ":" .. tostring(target.id)
    local interaction
    if InteractionLifecycle
        and type(InteractionLifecycle.Envelope) == "table"
        and type(InteractionLifecycle.Envelope.Emote) == "function"
    then
        interaction = InteractionLifecycle.Envelope.Emote(
            { id = definition.id, eventType = definition.eventType },
            {
                actorID = actorKey,
                targetID = target.id,
                playerUUID = actorKey,
                worldHour = at,
            }
        )
    end
    local beforeRelationship = Relationships.Get
        and Relationships.Get(target.id, actorKey) or nil
    local before = relationshipSummary(
        beforeRelationship,
        beforeRelationship ~= nil,
        target.id
    )
    local npcType = ContextProviders and ContextProviders.ResolveNPCType
        and ContextProviders.ResolveNPCType(target.record) or "neutral"
    local relationshipTier = ContextProviders
        and ContextProviders.ResolveRelationshipTier
        and ContextProviders.ResolveRelationshipTier(beforeRelationship)
        or "reserved"
    local greetingState
    if definition.dayGate == "greeting" then
        greetingState = Interactions.HasGreetingToday
            and Interactions.HasGreetingToday(beforeRelationship, at)
            and "returning" or "first"
    end
    local cooldownActive = cooldownFor(
        beforeRelationship,
        socialDefinition,
        at
    )
    local activeBeat
    local activeProjection
    local semanticContext
    local realization
    if InteractionPersistence
        and type(InteractionPersistence.Project) == "function"
    then
        activeProjection = InteractionPersistence.Project(actorKey, target.id)
        activeBeat = activeProjection and activeProjection.thread
            and activeProjection.thread.activeBeat or nil
    end
    semanticContext = {
        action = definition.id,
        eventType = definition.eventType,
        currentTopic = activeBeat and activeBeat.topic
            or definition.eventType,
        previousTopic = activeBeat and activeBeat.topic or nil,
        relationshipState = beforeRelationship
            and beforeRelationship.state or nil,
        socialStyle = beforeRelationship
            and (beforeRelationship.state == "friend"
                or (tonumber(beforeRelationship.approval) or 0) >= 30)
            and "friendly" or nil,
        npcID = tostring(target.id or ""),
        npcType = npcType,
        relationshipTier = relationshipTier,
        greetingState = greetingState,
        renderTokens = {
            name = target.record and (target.record.name
                or target.record.displayName) or target.id,
            names = target.record and (target.record.name
                or target.record.displayName) or target.id,
        },
    }
    if not RealizationAuthority
        or type(RealizationAuthority.Resolve) ~= "function"
    then
        return {
            npcID = target.id,
            accepted = false,
            applied = false,
            reason = "semantic_realization_unavailable",
            eventID = eventID,
            interactionID = eventID,
            interactionType = definition.eventType,
            relationshipBefore = before,
            relationshipAfter = before,
            npcType = npcType,
            relationshipTier = relationshipTier,
            greetingState = greetingState,
            interaction = interaction,
        }, before
    end
    if CompanionSpeech and type(CompanionSpeech.ResolveNPCEmote) == "function" then
        realization = CompanionSpeech.ResolveNPCEmote(
            definition.id,
            semanticContext
        )
    else
        realization = RealizationAuthority.Resolve({
            poolID = "semantic.emote.reply",
            responsePlanID = "semantic.emote.reply",
            realizationFamily = "emote_reply",
            act = interaction and interaction.act or "REACT",
            topic = activeBeat and activeBeat.topic or definition.eventType,
            context = semanticContext,
            salt = eventID,
        })
    end
    if not realization then
        return {
            npcID = target.id,
            accepted = false,
            applied = false,
            reason = "semantic_emote_plan_unavailable",
            eventID = eventID,
            interactionID = eventID,
            interactionType = definition.eventType,
            relationshipBefore = before,
            relationshipAfter = before,
            npcType = npcType,
            relationshipTier = relationshipTier,
            greetingState = greetingState,
            interaction = interaction,
        }, before
    end
    if interaction then
        interaction.provenance = {
            beatID = "beat:emote:" .. tostring(eventID),
            responsePlanID = realization.responsePlanID,
            realizationFamily = realization.realizationFamily,
            realizationID = realization.realizationID,
            poolID = realization.realizationFamily,
            factRefs = realization.groundedFactRefs,
        }
    end
    local applied = false
    local reason
    local details
    local afterRelationship = beforeRelationship
    if greetingState ~= "returning" and not cooldownActive then
        applied, reason, details = Relationships.ApplyConversationEffect(
            target.id,
            actorKey,
            effect,
            {
                blockID = "vanilla_emote",
                choiceID = definition.id,
                outcomeID = requestID .. ":" .. tostring(target.id),
                eventID = eventID,
                interactionType = definition.eventType,
                worldAgeHours = at,
                interaction = {
                    kind = "player_emote",
                    source = "player_emote",
                    interactionType = definition.eventType,
                    emote = definition.id,
                    playerSpeechID = realization.realizationID,
                    npcSpeechID = realization.realizationID,
                    semanticAct = realization.semanticAct,
                    semanticTopic = realization.topic,
                    responsePlanID = realization.responsePlanID,
                    realizationFamily = realization.realizationFamily,
                    realizationID = realization.realizationID,
                    npcType = npcType,
                    relationshipTier = relationshipTier,
                    greetingState = greetingState,
                    greetingDay = Interactions.DayIndex(at),
                    applied = true,
                },
                cooldownType = tonumber(socialDefinition.cooldownHours)
                    and tonumber(socialDefinition.cooldownHours) > 0
                    and socialDefinition.id or nil,
                cooldownUntil = tonumber(socialDefinition.cooldownHours)
                    and tonumber(socialDefinition.cooldownHours) > 0
                    and at + tonumber(socialDefinition.cooldownHours)
                    or nil,
            }
        )
        if applied == true and details
            and details.relationship ~= nil
        then
            afterRelationship = details.relationship
        elseif applied == true and Relationships.Get then
            afterRelationship = Relationships.Get(target.id, actorKey)
        end
    elseif greetingState == "returning" then
        reason = "already_greeted_today"
    else
        reason = "cooldown_active"
    end
    local after = applied == true
        and summaryFor(player, target.id, afterRelationship, true)
        or before
    local entry = targetResult(target, definition, eventID, {
        accepted = applied == true
            or greetingState == "returning"
            or cooldownActive,
        applied = applied == true,
        reason = applied == true and nil or reason,
        eventID = details and details.eventID or eventID,
        memoryID = details and details.memoryID or nil,
        memoryType = details and details.memoryType
            or socialDefinition.targetMemory
                and socialDefinition.targetMemory.type or nil,
        relationshipBefore = before,
        relationshipAfter = after,
        npcType = npcType,
        relationshipTier = relationshipTier,
        greetingState = greetingState,
        greetingDay = greetingState
            and Interactions.DayIndex(at) or nil,
        interaction = interaction,
        resolvedText = realization.fallback,
        responsePlanID = realization.responsePlanID,
        realizationFamily = realization.realizationFamily,
        realizationID = realization.realizationID,
        factRefs = realization.groundedFactRefs,
        moraleDelta = applied == true
            and (tonumber(effect.morale) or 0) or 0,
    })
    return entry, after
end


I.buildReplyInteraction = buildReplyInteraction
I.persistInteraction = persistInteraction
I.processTarget = processTarget
