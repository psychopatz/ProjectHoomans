if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

-- Applies an admitted semantic social interaction on the server.

if not PNC or not PNC.SemanticDialogueSocialAuthority
then return end

local Authority = PNC.SemanticDialogueSocialAuthority
local H = Authority.Internal and Authority.Internal.SemanticSocial
if not H then return Authority end

local SocialEvents = H.SocialEvents
local Core = PNC.Core
local rejected = H.rejected
local relationshipDelta = H.relationshipDelta
local relationshipSummary = H.relationshipSummary
local detailFor = H.detailFor
local sendRelationship = H.sendRelationship

local function copy(value)
    return Core and Core.DeepCopy and Core.DeepCopy(value) or value
end

local function effectSummary(value)
    value = type(value) == "table" and value or {}
    return {
        approval = tonumber(value.approvalEffect) or 0,
        respect = tonumber(value.respectEffect) or 0,
        familiarity = tonumber(value.familiarityGain) or 0,
    }
end

local function hasVisibleRelationshipChange(delta)
    return type(delta) == "table"
        and ((tonumber(delta.approval) or 0) ~= 0 or (tonumber(delta.respect) or 0) ~= 0 or (tonumber(delta.familiarity) or 0) ~= 0)
end

local INSULT_SEVERITY_DELTAS = {
    mild = { approval = -3, respect = -2 },
    moderate = { approval = -6, respect = -4 },
    severe = { approval = -10, respect = -7 },
}

local function syncCoreSocialTurn(npcID, actorKey, speechAct, at, relAfter, requestID, insultSeverity, fedUp)
    local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if not tp or type(tp.ApplyInteractiveSocialTurn) ~= "function" then return nil end
    local rec = H.Registry and type(H.Registry.Get) == "function" and H.Registry.Get(npcID) or nil
    return tp.ApplyInteractiveSocialTurn({
        actor = rec or { id = npcID }, actorID = npcID, targetKey = actorKey,
        socialState = type(rec) == "table" and rec.social or nil, relationship = relAfter,
        actID = speechAct, insultSeverity = insultSeverity, worldAgeHours = at,
        fedUp = fedUp == true, turnKey = requestID, applyStatMutation = false,
    })
end

local function applyDirectSocialMutation(player, npcID, actorKey, requestID, speechAct, eventID, eventType, at, appDelta, respDelta, memType, isCutoff)
    local rels = PNC.Relationships
    if not rels or type(rels.ApplyEventMutation) ~= "function" then
        return nil
    end
    local relBefore = type(rels.Get) == "function" and rels.Get(npcID, actorKey) or nil
    local mut = {
        eventID = eventID,
        targetKey = actorKey,
        occurredAt = at,
        sourceSystem = "semantic_dialogue",
        eventType = eventType,
        memoryType = memType,
        approvalDelta = appDelta,
        respectDelta = respDelta,
        familiarityDelta = 1,
        hostilityDelta = isCutoff and 2 or 1,
        saturationMax = isCutoff and 100 or 60,
        decayPerDay = isCutoff and 0.04 or 0.12,
        permanent = isCutoff == true,
    }
    local okMut = rels.ApplyEventMutation(npcID, actorKey, mut)
    local relAfter = type(rels.Get) == "function" and rels.Get(npcID, actorKey) or nil
    local beforeSummary = relBefore and relationshipSummary(relBefore, true, npcID) or nil
    local afterSummary = relAfter and relationshipSummary(relAfter, true, npcID) or nil
    local delta = relationshipDelta(beforeSummary, afterSummary)
    if okMut == true then
        syncCoreSocialTurn(npcID, actorKey, speechAct, at, relAfter, requestID, isCutoff and "severe" or nil, isCutoff)
        local depBridge = PNC and PNC.ActorDepartureBridge or nil
        local rec = H.Registry and type(H.Registry.Get) == "function" and H.Registry.Get(npcID) or nil
        if depBridge and type(depBridge.TryStormOutVisitor) == "function" and rec then
            depBridge.TryStormOutVisitor(rec, player, {
                approval = relAfter and relAfter.approval or 0,
                fedUp = isCutoff == true,
                hostileCutoff = isCutoff == true,
                speechAct = speechAct,
                occurredAt = at,
                actorKey = actorKey,
            })
        end
    end
    if okMut == true and relAfter and type(sendRelationship) == "function" then
        sendRelationship(player, npcID, requestID, eventID, eventType, {
            relationshipBefore = relBefore,
            relationshipAfter = relAfter,
        })
    end
    return {
        accepted = okMut == true,
        authority = "server",
        status = okMut == true and "applied" or "rejected",
        reason = okMut == true and nil or "relationship_not_changed",
        requestID = requestID,
        npcID = npcID,
        speechAct = speechAct,
        eventID = eventID,
        eventType = eventType,
        relationshipBefore = beforeSummary,
        relationshipAfter = afterSummary,
        relationshipDelta = delta,
        memoryRecorded = okMut == true,
        visibleRelationshipChange = hasVisibleRelationshipChange(delta),
        fedUp = isCutoff == true,
        hostileCutoff = isCutoff == true,
        closeConversation = isCutoff == true,
    }
end

function H.ApplySocialEvent(context)
    context = type(context) == "table" and context or {}
    local player = context.player
    local npcID = context.npcID
    local requestID = context.requestID
    local speechAct = context.speechAct
    local conversationID = context.conversationID
    local actorKey = context.actorKey
    local targetKey = context.targetKey
    local eventType = context.eventType
    local at = context.occurredAt
    local eventID = table.concat({
        "social:semantic_dialogue",
        tostring(actorKey),
        tostring(npcID),
        tostring(conversationID),
        tostring(requestID),
    }, ":")
    if speechAct == "HATE_SPEECH" then
        local directHate = applyDirectSocialMutation(
            player, npcID, actorKey, requestID, speechAct, eventID, eventType, at,
            -14, -10, "social_hate_speech", true
        )
        if directHate then return directHate end
    elseif speechAct == "INSULT" and context.insultSeverity and INSULT_SEVERITY_DELTAS[string.lower(tostring(context.insultSeverity))] then
        local d = INSULT_SEVERITY_DELTAS[string.lower(tostring(context.insultSeverity))]
        local directIns = applyDirectSocialMutation(
            player, npcID, actorKey, requestID, speechAct, eventID, eventType, at,
            d.approval, d.respect, "social_insult", false
        )
        if directIns then return directIns end
    end
    local processed = SocialEvents.Emit({
        id = eventID,
        type = eventType,
        actorKey = actorKey,
        targetKey = targetKey,
        occurredAt = at,
        sourceSystem = "semantic_dialogue",
        context = {
            conversationID = conversationID,
            speechAct = speechAct,
            insultSeverity = context.insultSeverity,
        },
    })
    if type(processed) ~= "table" or processed.ok ~= true then
        return rejected(requestID, npcID, speechAct,
            processed and processed.reason or "social_event_rejected")
    end

    local detail = detailFor(processed, npcID, actorKey)
    if detail then
        sendRelationship(
            player,
            npcID,
            requestID,
            eventID,
            eventType,
            detail
        )
    end

    local beforeSummary = detail and relationshipSummary(
        detail.relationshipBefore,
        true,
        npcID
    ) or nil
    local afterSummary = detail and relationshipSummary(
        detail.relationshipAfter,
        true,
        npcID
    ) or nil
    local delta = relationshipDelta(beforeSummary, afterSummary)
    local memoryOutcome = type(detail) == "table"
        and type(detail.relationshipMemoryOutcome) == "table"
        and detail.relationshipMemoryOutcome or nil
    local memoryRecorded = memoryOutcome
        and (memoryOutcome.durable == true
            or memoryOutcome.status == "persisted"
            or memoryOutcome.status == "coalesced")
        or false
    local visibleChange = hasVisibleRelationshipChange(delta)
    local accepted = (tonumber(processed.relationshipsChanged) or 0) > 0
    if accepted then
        local relAfterObj = detail and detail.relationshipAfter or nil
        syncCoreSocialTurn(npcID, actorKey, speechAct, at, relAfterObj, requestID, context.insultSeverity, false)
        local depBridge = PNC and PNC.ActorDepartureBridge or nil
        local rec = H.Registry and type(H.Registry.Get) == "function" and H.Registry.Get(npcID) or nil
        if depBridge and type(depBridge.TryStormOutVisitor) == "function" and rec then
            depBridge.TryStormOutVisitor(rec, player, {
                approval = relAfterObj and relAfterObj.approval or 0,
                speechAct = speechAct,
                occurredAt = at,
                actorKey = actorKey,
            })
        end
    end
    return {
        accepted = accepted,
        authority = "server",
        status = accepted and "applied" or "rejected",
        reason = accepted
            and (visibleChange and nil or "relationship_clamped")
            or "relationship_not_changed",
        requestID = requestID,
        npcID = npcID,
        speechAct = speechAct,
        eventID = eventID,
        eventType = eventType,
        relationshipBefore = beforeSummary,
        relationshipAfter = afterSummary,
        relationshipDelta = delta,
        memoryRecorded = memoryRecorded,
        relationshipMemoryOutcome = copy(memoryOutcome),
        visibleRelationshipChange = visibleChange,
        requestedEffects = effectSummary(detail and detail.modifiedEffects),
        baseEffects = effectSummary(detail and detail.baseEffects),
        saturationBefore = copy(detail and detail.saturationBefore),
        saturationAfter = copy(detail and detail.saturationAfter),
        conductEvidenceCreated =
            tonumber(processed.conductEvidenceCreated) or 0,
        conductEvidenceOutcome =
            copy(processed.conductEvidenceOutcome),
        conductPersistence = copy(processed.conductPersistence),
    }
end

-- Server-authoritative EXPRESS_LOVE / MISS_YOU handler with SocialCadence
-- anti-farm & Stage 4 annoyed (-2 approval, -1 morale) enforcement.
function H.ApplyAffectionSocialEvent(context)
    context = type(context) == "table" and context or {}
    local player = context.player
    local npcID = context.npcID
    local requestID = context.requestID
    local speechAct = context.speechAct
    local actorKey = context.actorKey
    local eventType = context.eventType
    local at = tonumber(context.occurredAt) or 0

    local rels = PNC.Relationships
    if not rels or type(rels.ApplyEventMutation) ~= "function" then
        return rejected(requestID, npcID, speechAct, "relationships_unavailable")
    end
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local feedback = PNC.Choreography and PNC.Choreography.SocialFeedback or nil
    if not feedback then
        local okFb, modFb = pcall(require, "PNC/Choreography/PNC_Choreography_SocialFeedback")
        if okFb and type(modFb) == "table" then feedback = modFb end
    end

    -- Clear any active NPC->Player affection offer since the player responded.
    if PNC.CoPresenceService and type(PNC.CoPresenceService.ClearPlayerAffectionOffer) == "function" then
        PNC.CoPresenceService.ClearPlayerAffectionOffer(npcID, "player_replied")
    end

    local relBefore = PNC.RelationshipTypes ~= nil and type(rels.Get) == "function"
        and rels.Get(npcID, actorKey) or nil
    local bond = type(relBefore) == "table" and type(relBefore.bond) == "table" and relBefore.bond or nil
    local isDespised = interactions and interactions.IsDespised(relBefore or {}, nil, {}) or false
    local category = speechAct == "EXPRESS_LOVE" and "love" or "reunion"

    local cad = cadence and cadence.Evaluate(actorKey, tostring(npcID), category, {
        worldAgeHours = at,
        bondClass = bond and bond.class or "none",
        bondKind = bond and bond.kind or nil,
        characterUUID = actorKey,
        npcID = tostring(npcID),
        checkRepeatHistory = true,
    }) or { stage = "genuine", allowStatGain = true, allowMemoryWrite = true, approvalDelta = 0, moraleDelta = 0 }

    if cadence and type(cadence.Record) == "function" then
        cadence.Record(actorKey, tostring(npcID), category, at, 2.0)
    end

    local eventID = "social:affection:" .. tostring(actorKey) .. ":" .. tostring(npcID) .. ":" .. tostring(requestID)
    local applied = false
    local memoryRecorded = false

    if not isDespised and cad.stage == "genuine" and feedback and type(feedback.BuildAffectionMutation) == "function" then
        local isLove = speechAct == "EXPRESS_LOVE"
        local curSat = relBefore and relBefore.saturation and relBefore.saturation[eventType] or nil
        local mut = feedback.BuildAffectionMutation(eventID, actorKey, { id = isLove and "social.express_love" or "social.miss_you" }, at, {
            memoryType = eventType,
            approvalDelta = isLove and 4 or 3,
            respectDelta = 1,
            familiarityDelta = 2,
            moraleDelta = isLove and 3 or 2,
            saturationMax = isLove and 25 or 20,
            decayPerDay = isLove and 0.12 or 0.14,
            currentSaturationApproval = curSat and curSat.approval or 0,
            currentSaturationRespect = curSat and curSat.respect or 0,
        })
        local okMut = rels.ApplyEventMutation(npcID, actorKey, mut)
        applied = okMut == true
        memoryRecorded = applied
    elseif cad.stage == "annoyed" and feedback and type(feedback.BuildAffectionMutation) == "function" then
        local mut = feedback.BuildAffectionMutation(eventID, actorKey, { id = "social.affection_spam" }, at, {
            memoryType = "affection_spam_annoyed",
            approvalDelta = tonumber(cad.approvalDelta) or -2,
            respectDelta = 0,
            familiarityDelta = 0,
            moraleDelta = tonumber(cad.moraleDelta) or -1,
            saturationMax = 50,
            decayPerDay = 0.25,
        })
        local okMut = rels.ApplyEventMutation(npcID, actorKey, mut)
        applied = okMut == true
        memoryRecorded = applied
    end

    local relAfter = PNC.RelationshipTypes ~= nil and type(rels.Get) == "function"
        and rels.Get(npcID, actorKey) or nil
    local beforeSummary = relBefore and relationshipSummary(relBefore, true, npcID) or nil
    local afterSummary = relAfter and relationshipSummary(relAfter, true, npcID) or nil
    local delta = relationshipDelta(beforeSummary, afterSummary)

    if applied and relAfter and type(sendRelationship) == "function" then
        sendRelationship(player, npcID, requestID, eventID, eventType, {
            relationshipBefore = relBefore,
            relationshipAfter = relAfter,
        })
    end

    return {
        accepted = true,
        authority = "server",
        status = applied and "applied" or "cadence_suppressed",
        reason = isDespised and "despised" or (not applied and ("cadence_" .. tostring(cad.stage)) or nil),
        requestID = requestID,
        npcID = npcID,
        speechAct = speechAct,
        cadenceStage = cad.stage,
        eventID = eventID,
        eventType = eventType,
        relationshipBefore = beforeSummary,
        relationshipAfter = afterSummary,
        relationshipDelta = delta,
        memoryRecorded = memoryRecorded,
        visibleRelationshipChange = hasVisibleRelationshipChange(delta),
    }
end

return Authority
