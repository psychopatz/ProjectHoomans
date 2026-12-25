local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
-- Compact results for authority-owned vanilla emote interactions.

local Network = PNC.Network
local Core = PNC.Core
local Const = PNC.Const
local Presentation = PNC.RelationshipPresentation
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil

local function appendUniqueRef(output, seen, value)
    if value == nil then return end
    value = tostring(value)
    if value == "" or seen[value] then return end
    if #output >= 8 then return end
    seen[value] = true
    output[#output + 1] = value
end

local function interactionFactRefs(context, ambient)
    local refs = {}
    local seen = {}
    local ambientContext = ambient and ambient.context or nil
    local function append(value)
        if type(value) == "table" then
            for index = 1, math.min(#value, 8) do
                appendUniqueRef(refs, seen, value[index])
            end
        else
            appendUniqueRef(refs, seen, value)
        end
    end
    append(context.factRefs)
    append(ambient and ambient.factRefs)
    append(ambientContext and ambientContext.factRefs)
    append(context.memoryID or ambientContext and ambientContext.memoryID)
    append(context.memoryType or ambientContext and ambientContext.memoryType)
    return refs
end

local function responseCatalog()
    local catalog = PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog
    if type(catalog) == "table"
        and type(catalog.OffersForSelection) == "function"
    then
        return catalog
    end
    local ok, loaded = pcall(
        require, "PNC/ConvoEngine/Dialogue/ResponseCatalog"
    )
    if ok and type(loaded) == "table"
        and type(loaded.OffersForSelection) == "function"
    then
        return loaded
    end
    return nil
end

local function semanticOfferIDs(context, ambient)
    local output = {}
    local seen = {}
    local explicit = context.offerIDs
        or ambient and ambient.offerIDs
    if type(explicit) == "table" then
        for index = 1, math.min(#explicit, 8) do
            appendUniqueRef(output, seen, explicit[index])
        end
        return output
    end
    local responsePlanID = context.responsePlanID
        or ambient and ambient.responsePlanID
    local realizationID = context.realizationID
        or ambient and ambient.realizationID
    if not responsePlanID or not realizationID then return output end
    local poolID = context.poolID
        or ambient and ambient.poolID
        or responsePlanID
    local catalog = responseCatalog()
    if not catalog then return output end
    for _, offer in ipairs(
        catalog.OffersForSelection(poolID, realizationID) or {}
    ) do
        appendUniqueRef(output, seen, offer and offer.id)
    end
    return output
end

local function hasServerAuthority()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasServerAuthority) == "function" then
        return role.HasServerAuthority() == true
    end
    if role and type(role.AllowsServerCode) == "function" then
        return role.AllowsServerCode() == true
    end
    if Core and type(Core.IsAuthority) == "function" then
        return Core.IsAuthority() == true
    end
    return PC_RuntimeRole.HasServerAuthority()
end

local function ensureNPCSpeechInteraction(
    targetPlayer, npcID, reason, context
)
    local ambient = context.ambientFlavor
    local existing = context.interaction
        or type(ambient) == "table" and ambient.interaction or nil
    if existing then return existing end
    if context.source == "proximity_greeting"
        or reason == "proximity_greeting"
    then
        return nil
    end
    if not hasServerAuthority() then return nil end
    if not PNC.Conversation
        or not PNC.Conversation.InteractionLifecyclePersistence
    then
        pcall(require, "PNC/Conversation/PNC_InteractionLifecyclePersistence")
    end
    if not InteractionLifecycle then
        pcall(require, "PNC/ConvoEngine/Interaction/Lifecycle")
        InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
    end
    local persistence = PNC.Conversation
        and PNC.Conversation.InteractionLifecyclePersistence or nil
    local envelopeBuilder = InteractionLifecycle
        and InteractionLifecycle.Envelope or nil
    if not persistence or type(persistence.RecordNPCSpeech) ~= "function"
        or type(envelopeBuilder) ~= "table"
        or type(envelopeBuilder.NPCSpeech) ~= "function"
        or not PNC.PlayerCharacters
        or type(PNC.PlayerCharacters.GetEntityKey) ~= "function"
    then
        return nil
    end
    local playerKey = PNC.PlayerCharacters.GetEntityKey(targetPlayer, {
        callback = "relationship_presentation_interaction",
        worldAgeHours = context.worldAgeHours,
    })
    if not playerKey then return nil end
    local eventID = context.eventID or context.eventRef
    if not eventID then return nil end
    local eventType = context.eventType or reason or "social_reaction"
    local beatID = "beat:" .. tostring(eventType) .. ":"
        .. tostring(eventID)
    local responsePlanID = context.responsePlanID
        or ambient and ambient.responsePlanID
        or "social.reaction." .. tostring(eventType)
    local realizationID = context.realizationID
        or ambient and ambient.realizationID
    local poolID = context.poolID
        or ambient and ambient.poolID
        or realizationID and responsePlanID
        or ambient and ambient.speechEventID
    local realizationFamily = context.realizationFamily
        or ambient and ambient.realizationFamily
    local factRefs = interactionFactRefs(context, ambient)
    local offerIDs = semanticOfferIDs(context, ambient)
    local envelope = envelopeBuilder.NPCSpeech({
        npcID = npcID,
        targetID = playerKey,
        playerUUID = playerKey,
        act = context.act or "REACT",
        topic = context.topic or eventType,
        beatID = context.beatID or beatID,
        responsePlanID = responsePlanID,
        eventType = eventType,
        eventRef = eventID,
        flowID = context.flowID or "social:" .. tostring(eventType),
        poolID = poolID,
        realizationFamily = realizationFamily,
        realizationID = realizationID,
        offerIDs = offerIDs,
        factRefs = factRefs,
        worldHour = context.worldAgeHours,
    })
    if not envelope then return nil end
    local recorded = persistence.RecordNPCSpeech({
        npcID = npcID,
        targetID = playerKey,
        playerUUID = playerKey,
        act = context.act or "REACT",
        topic = context.topic or eventType,
        beatID = context.beatID or beatID,
        responsePlanID = responsePlanID,
        eventType = eventType,
        eventRef = eventID,
        flowID = context.flowID or "social:" .. tostring(eventType),
        poolID = poolID,
        realizationFamily = realizationFamily,
        realizationID = realizationID,
        offerIDs = offerIDs,
        factRefs = factRefs,
        expectedReplies = context.expectedReplies,
        worldHour = context.worldAgeHours,
        meaningful = context.meaningful ~= false,
        transient = context.transientInteraction == true,
        ttlHours = context.interactionTTLHours,
    })
    if not recorded then return nil end
    context.interaction = envelope
    context.offerIDs = offerIDs
    context.factRefs = factRefs
    if type(ambient) == "table" then
        ambient.interaction = envelope
        ambient.offerIDs = offerIDs
        ambient.factRefs = factRefs
    end
    return envelope
end

local function dispatchSocialCommand(targetPlayer, command, payload)
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToClient) == "function" then
        local ok = transport.SendToClient(targetPlayer, Const.MODULE, command, payload, {
            immediate = not transport.HasTickLoop(),
        })
        return ok == true
    end
    if type(Network.SendToPlayer) == "function" then
        return Network.SendToPlayer(targetPlayer, command, payload) == true
    end
    return false
end

function Network.SendPlayerEmoteInteractionResult(targetPlayer, result)
    local payload = type(result) == "table" and result or {}
    payload.serverTime = Core.Now()
    return dispatchSocialCommand(
        targetPlayer,
        Const.CMD_PLAYER_EMOTE_INTERACTION_RESULT,
        payload
    )
end

-- Ambient NPC speech is addressed only to the player who entered the social
-- radius.  The relationship summary itself still travels through the shared
-- ConversationRelationship transport below.
function Network.SendSocialGreeting(targetPlayer, greeting)
    local payload = type(greeting) == "table" and greeting or {}
    payload.serverTime = Core.Now()
    return dispatchSocialCommand(
        targetPlayer,
        Const.CMD_SOCIAL_GREETING,
        payload
    )
end

-- Runtime-only invalidation/state projection for the active tactical combat
-- prompt. This transports authority state only; it never owns the encounter
-- decision or semantic choice.
function Network.SendCombatEncounterIntentState(targetPlayer, payload)
    payload = type(payload) == "table" and payload or {}
    payload.serverTime = Core and Core.Now and Core.Now() or payload.serverTime
    return dispatchSocialCommand(
        targetPlayer,
        Const.CMD_COMBAT_ENCOUNTER_INTENT_STATE,
        payload
    )
end

-- Builds the same player-facing relationship summary used by the conversation
-- request and sends it through Network.SendConversationRelationship.  Callers
-- should use this after an authoritative mutation when they have an NPC id but
local function notifyExternalBubbleFloor(targetPlayer, npcID, context, rec)
    if type(context) ~= "table" or type(context.ambientFlavor) ~= "table" then return end
    if context.ambientFlavor.lane == "beat" then return end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not beats or type(beats.NotifyExternalSpeech) ~= "function" then return end
    local x, y = nil, nil
    if type(rec) == "table" and rec.x ~= nil and rec.y ~= nil then
        x, y = rec.x, rec.y
    else
        local reg = PNC.Registry
        local found = reg and type(reg.Get) == "function" and reg.Get(tostring(npcID or "")) or nil
        if type(found) == "table" and found.x ~= nil and found.y ~= nil then
            x, y = found.x, found.y
        elseif targetPlayer and type(targetPlayer.getX) == "function" and type(targetPlayer.getY) == "function" then
            x, y = targetPlayer:getX(), targetPlayer:getY()
        end
    end
    local holdMs = tonumber(context.ambientFlavor.holdMs) or 1600
    beats.NotifyExternalSpeech(nil, holdMs, x, y)
    local dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if dir and type(dir.RecordRecentRealization) == "function" then
        local spId = tostring(npcID or "")
        local af = context.ambientFlavor
        if af.realizationID ~= nil and tostring(af.realizationID) ~= "" then
            dir.RecordRecentRealization(spId, tostring(af.realizationID))
        end
        if type(af.text) == "string" and af.text ~= "" then
            dir.RecordRecentRealization(spId, af.text)
        end
    end
    local diag = PNC.PerformanceScalingDiagnostics
    if diag and diag.BeatsAuditEnabled == true and type(beats.AuditLog) == "function" then
        beats.AuditLog("transport_deliver", {
            "npc=" .. tostring(npcID or ""),
            "eventType=" .. tostring(context.ambientFlavor.eventType or "external_speech"),
            "poolID=" .. tostring(context.ambientFlavor.poolID or "external"),
            "sent=1",
        })
    end
end

-- do not want to recreate presentation formatting locally.
function Network.SendConversationRelationshipForNPC(
    targetPlayer,
    npcID,
    reason,
    relationshipContext
)
    local summary
    local buildReason
    local context = type(relationshipContext) == "table"
        and relationshipContext or {}
    if context.lightweightBark == true then
        local id = tostring(npcID or "")
        local reg = PNC.Registry
        local rec = reg and type(reg.Get) == "function" and reg.Get(id) or nil
        summary = {
            npcID = id,
            name = rec and (rec.name or rec.fullName) or nil,
            lightweightBark = true,
        }
        context.npcID = id
        local sent = Network.SendConversationRelationship(
            targetPlayer,
            summary,
            reason or "combat_bark",
            context
        )
        if sent == true then
            notifyExternalBubbleFloor(targetPlayer, id, context, rec)
        end
        return sent == true, sent and nil or "relationship_transport_unavailable",
            summary
    end
    ensureNPCSpeechInteraction(targetPlayer, npcID, reason, context)
    if Presentation and Presentation.BuildForConversation then
        summary, buildReason = Presentation.BuildForConversation(
            targetPlayer,
            npcID
        )
    end
    if not summary then
        return false, buildReason or "relationship_presentation_unavailable"
    end
    context.npcID = tostring(npcID or summary.npcID or "")
    context.relationshipAfter = summary
    local sent = Network.SendConversationRelationship(
        targetPlayer,
        summary,
        reason or "relationship_changed",
        context
    )
    if sent == true then
        notifyExternalBubbleFloor(targetPlayer, context.npcID, context, nil)
    end
    return sent == true, sent and nil or "relationship_transport_unavailable",
        summary
end

return Network
