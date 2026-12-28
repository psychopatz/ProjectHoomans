-- Client-side ambient semantic speech receiver coordinator.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.SemanticSpeechPresentation = PNC.SemanticSpeechPresentation or {}
PNC.SemanticSpeechPresentationInternal =
    PNC.SemanticSpeechPresentationInternal or {}

local Presentation = PNC.SemanticSpeechPresentation
local H = PNC.SemanticSpeechPresentationInternal
local InteractionPresentationRegistry = require
    "PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"
if not H.Clean then return Presentation end

local Client = PsychopatzCore.SocialFlavorClient
local currentTime = H.CurrentTime

require "PNC/Conversation/PNC_SemanticSpeechPresentation_Receive_Context"
require "PNC/Conversation/PNC_SemanticSpeechPresentation_Receive_Payload"

function Presentation.Receive(ambientFlavor, summary, networkArgs)
    local receive, reason = H.BuildReceiveContext(
        ambientFlavor,
        summary,
        networkArgs
    )
    if not receive then return false, reason end
    H.EnrichReceiveContext(receive)
    local payload = H.BuildReceivePayload(receive)
    if payload.semanticOwned
        and (type(payload.text) ~= "string" or payload.text == "")
    then
        H.Log("rejected", "event=" .. tostring(receive.eventID)
            .. " reason=semantic_realization_text_required")
        return false, "semantic_realization_text_required"
    end
    InteractionPresentationRegistry.Remember(
        receive.eventID,
        receive.ambientFlavor.interaction
            or receive.context and receive.context.interaction
    )
    local accepted, enqueueReason = Client.Enqueue(
        payload
    )
    reason = enqueueReason
    if accepted == true then
        -- Stamp delivered overhead beat/callout into shared client WorkingMemory
        -- so pressing "/" seconds later and asking "where?" / "how many?" / "what was that?" works live.
        local evType = receive.context and receive.context.eventType or (receive.ambientFlavor and receive.ambientFlavor.eventType) or nil
        if evType ~= nil and tostring(evType) ~= "" then
            local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
            if not WM then
                local okW, wmMod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
                WM = (okW and type(wmMod) == "table") and wmMod or nil
            end
            if WM and type(WM.RecordBeat) == "function" then
                if not PNC.ConvoEngine.SharedBeatMemory then
                    PNC.ConvoEngine.SharedBeatMemory = WM.New()
                end
                local toks = receive.context and receive.context.tokens or (receive.ambientFlavor and receive.ambientFlavor.tokens) or {}
                local bearing = toks["scene.location"] or (receive.context and receive.context.location) or nil
                local count = tonumber(toks["target.count"] or (receive.context and receive.context.enemyCount)) or nil
                WM.RecordBeat(PNC.ConvoEngine.SharedBeatMemory, {
                    eventType = tostring(evType),
                    threatBearing = bearing,
                    threatCount = count,
                    location = bearing,
                    topic = tostring(receive.context and receive.context.topic or "threat"),
                    speakerID = tostring(receive.npcID or ""),
                    at = currentTime(),
                })
            end
        end
    end
    if accepted ~= true then
        local diag = PNC.PerformanceScalingDiagnostics
        if diag ~= nil and diag.BeatsAuditEnabled == true then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if beats and type(beats.RecordDrop) == "function" then
                beats.RecordDrop("CLIENT_FLAVOR_DROP:" .. tostring(enqueueReason or "rejected"), {
                    eventType = receive.context and receive.context.eventType or "client_flavor",
                    poolID = receive.ambientFlavor and receive.ambientFlavor.poolID or "nil",
                })
            end
        end
    end
    if accepted == true
        and receive.context
        and (receive.context.presentationClass == "TACTICAL_PROMPT"
            or receive.context.presentationClass == "SOCIAL_PROMPT")
    then
        local surface = PNC.ConvoEngine and PNC.ConvoEngine.CombatResponseSurface or nil
        if type(surface) ~= "table" then
            local ok, loaded = pcall(
                require,
                "PNC/ConvoEngine/CombatResponseSurface"
            )
            surface = ok and loaded or nil
        end
        if surface and type(surface.ObserveReceive) == "function" then
            surface.ObserveReceive(receive)
        end
    end
    if accepted == true and ambientFlavor.pumpImmediately == true
        and type(Client.Pump) == "function"
    then
        local delivered, deliveryReason = Client.Pump(currentTime())
        if delivered == true then
            reason = deliveryReason or reason
        end
    end
    H.Log("received", "event=" .. receive.eventID
        .. " npc=" .. receive.npcID
        .. " role=" .. receive.role
        .. " accepted=" .. tostring(accepted == true)
        .. " reason=" .. tostring(reason or ""))
    return accepted, reason
end

return Presentation
