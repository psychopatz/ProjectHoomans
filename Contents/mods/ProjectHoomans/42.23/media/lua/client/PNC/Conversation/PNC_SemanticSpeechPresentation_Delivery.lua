-- Client-side delivery and presentation lifecycle provider.

PNC = PNC or {}
PNC.SemanticSpeechPresentation = PNC.SemanticSpeechPresentation or {}
PNC.SemanticSpeechPresentationInternal =
    PNC.SemanticSpeechPresentationInternal or {}

local Presentation = PNC.SemanticSpeechPresentation
local H = PNC.SemanticSpeechPresentationInternal
local Client = PsychopatzCore.SocialFlavorClient
local EventBus = PsychopatzCore.Events
local Diary = PNC.Conversation.Diary
local OWNER_TOKEN = Presentation
local log = H.Log
local InteractionPresentationRegistry = require
    "PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"

local function resolveSafeMirrorSpeakerName(npcID, item, message, host)
    local ctx = host and host.spec and host.spec.context or nil
    if type(ctx) == "table" and type(ctx.resolveSpeakerName) == "function" then
        local ok, resolved = pcall(ctx.resolveSpeakerName, npcID)
        if ok and type(resolved) == "string" and resolved ~= "" then
            return resolved
        end
    end
    local cs = PNC.Network and PNC.Network.ClientState or nil
    local pres = cs and cs.npcPresentations and cs.npcPresentations[npcID] or nil
    if type(pres) == "table" then
        if (pres.state == "known" or pres.canAskName == false)
            and type(pres.displayName) == "string" and pres.displayName ~= ""
        then
            return pres.displayName
        end
        return (type(pres.fallbackLabel) == "string" and pres.fallbackLabel ~= "")
            and pres.fallbackLabel or "Stranger"
    end
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.Get) == "function" then
        local know = akClient.Get(npcID)
        if type(know) == "table" then
            if know.nameKnown == true and type(know.knownName) == "string" and know.knownName ~= "" then
                return know.knownName
            end
            if know.nicknameKnown == true and type(know.knownNickname) == "string" and know.knownNickname ~= "" then
                return know.knownNickname
            end
            return "Stranger"
        end
    end
    return tostring(
        (type(message) == "table" and message.speakerName)
        or (type(item) == "table" and item.speakerName)
        or "Stranger"
    )
end

local function mirrorDeliveredLineToActiveHost(npcID, item, message, resolvedUiText, source)
    local conversation = PsychopatzCore and PsychopatzCore.Conversation or nil
    if type(conversation) ~= "table" then return false end
    local host = type(conversation.GetActiveHost) == "function"
        and conversation.GetActiveHost(npcID) or nil
    if not host then
        local view = conversation.instance
        if view and view.host and type(view.host.hasParticipant) == "function"
            and view.host:hasParticipant(npcID)
        then
            host = view.host
        elseif view and view.spec and tostring(view.spec.npcID or "") == npcID then
            host = view.host or view
        end
    end
    if not host then return false end
    local safeName = resolveSafeMirrorSpeakerName(npcID, item, message, host)
    if type(host.mirrorAmbientLine) == "function" then
        local ok = host:mirrorAmbientLine(npcID, safeName, resolvedUiText, {
            eventID = item and item.eventID or nil,
            message = message,
            source = source,
            skipInlineOverhead = true,
        })
        return ok == true
    end
    if host.historyPart and type(host.historyPart.addMessage) == "function" then
        local copy = {}
        for k, v in pairs(message) do copy[k] = v end
        copy.speakerID = npcID
        copy.speakerName = safeName
        host.historyPart:addMessage(copy)
        return true
    end
    return false
end

local function onDelivered(payload)
    if type(payload) ~= "table" then return end
    local item = payload.item or {}
    local message = payload.message
    local source = item.source or {}
    local context = type(item.context) == "table" and item.context or {}
    local npcID = tostring(item.speakerID or "")
    local interaction = item.interaction or source.interaction
    if not interaction then
        interaction = InteractionPresentationRegistry.Take(item.eventID)
    else
        InteractionPresentationRegistry.Take(item.eventID)
    end
    if type(interaction) == "table" then
        local conversation = PsychopatzCore and PsychopatzCore.Conversation
        local view = conversation and conversation.instance or nil
        if view and view.session and view.spec
            and tostring(view.spec.npcID or "") == npcID
        then
            -- Keep provenance available to the next semantic input while
            -- leaving the visible history and durable state presentation-only.
            view.lastNPCSemanticInteraction = interaction
            view.session.semanticNPCProvenance = interaction
        end
    end
    -- Interaction speech has its own exchange/diary owner.  The ambient
    -- listener must not reinterpret player lines or command replies as new
    -- proximity commentary when they share Core's arbitration queue.
    if item.speakerKind == "player"
        or source.kind == "emote_interaction"
        or source.deliveryOwner == "player_emote"
    then
        return
    end
    if npcID == "" or type(message) ~= "table" then return end
    Diary.Append(npcID, {
        kind = source.eventType == "corpse_reaction"
            and "npc_corpse_reaction" or "social_flavor",
        source = "social_flavor",
        eventType = context.eventType or source.eventType or item.family,
        eventID = item.eventID,
        npcSpeechID = item.realizationID or item.flavorID,
        npcText = payload.text or message.text,
        npcType = context.socialRole or context.npcType,
        relationshipState = context.relationshipState,
        relationshipTier = context.relationshipTier,
        memoryID = context.memoryID,
        memoryType = context.memoryType,
        interactionType = context.interactionType,
        corpseNPCID = context.corpseNPCID,
        corpseName = context.corpseName,
        factionName = context.factionName,
        relationshipKind = context.relationshipKind,
        priority = item.priority,
        mergedCount = item.mergedCount,
        llm = payload.llm == true,
    })
    log("delivered", "event=" .. tostring(item.eventID or "")
        .. " npc=" .. npcID .. " llm=" .. tostring(payload.llm == true)
        .. " text=" .. string.gsub(tostring(payload.text or message.text or ""),
            "[\r\n]+", " "))
    local diag = PNC.PerformanceScalingDiagnostics
    if diag ~= nil and diag.BeatsAuditEnabled == true then
        local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
        if beats then
            if type(beats.RecordFunnel) == "function" then
                beats.RecordFunnel("clientDisplayed", 1)
            end
            if type(beats.RecordDeliveryOrigin) == "function" then
                beats.RecordDeliveryOrigin({
                    eventID = item.eventID,
                    eventType = context.eventType or source.eventType or item.family,
                    lane = item.lane or source.lane,
                    channel = source.channel or context.domain,
                    sourceKind = source.kind,
                    speakerId = npcID,
                    text = payload.text or message.text,
                })
            end
        end
    end
    local resolvedUiText = tostring(payload.text or message.text or "")
    resolvedUiText = string.gsub(string.gsub(resolvedUiText, "^%s+", ""), "%s+$", "")
    if resolvedUiText ~= "" then
        mirrorDeliveredLineToActiveHost(npcID, item, message, resolvedUiText, source)
    end
end

function Presentation.SetDebug(enabled)
    return Client.SetDebug(enabled)
end

if PNC.PBrainZ
    and PNC.PBrainZ.SubmitAmbientFlavor
then
    Client.SetLLMProvider(
        function(item, complete)
            return PNC.PBrainZ.SubmitAmbientFlavor(item, complete)
        end,
        function(eventID)
            if PNC.PBrainZ.CancelAmbientFlavor then
                return PNC.PBrainZ.CancelAmbientFlavor(eventID)
            end
            return false
        end
    )
end
EventBus.clearOwner(OWNER_TOKEN)
EventBus.subscribe(Client.EVENT_DELIVERED, onDelivered, OWNER_TOKEN)


return Presentation
