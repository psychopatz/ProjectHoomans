-- Farewell evaluation and closing delivery helper for Single_Commit.
-- Extracted cohesive slice so Input_Lifecycle_Submission_Single_Commit stays <= 350 LOC.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local FarewellRole = require "PNC/ConvoEngine/Dialogue/FarewellRole"

local Helper = PNC.ConvoEngine.InputFarewellHelper or {}
PNC.ConvoEngine.InputFarewellHelper = Helper

function Helper.MarkFarewellEvaluated(view)
    local ls = view and (view.lifecycleState
        or (view.spec and view.spec.context and view.spec.context.conversationLifecycleState))
    if type(ls) == "table" then ls.farewellEvaluated = true end
    local group = view and view.groupConversation
    if type(group) == "table" then
        for _, member in ipairs(group.members or {}) do
            local host = member and member.host
            local hls = host and (host.lifecycleState
                or (host.spec and host.spec.context and host.spec.context.conversationLifecycleState))
            if type(hls) == "table" then hls.farewellEvaluated = true end
        end
    end
end

function Helper.DeliverClosingFarewellReply(Internal, view, result, context)
    local client = PsychopatzCore and PsychopatzCore.SocialFlavorClient
    if not client or type(client.Enqueue) ~= "function" then return end
    local decision = result and result.decision or {}
    local presCtx = type(Internal.ShallowContext) == "function"
        and Internal.ShallowContext(view) or {}
    presCtx.dialogueIR = result and result.ir
    presCtx.dialogueDecision = decision
    local payloads = Internal.ResponseAdapter and Internal.ResponseAdapter.Payloads
        and Internal.ResponseAdapter.Payloads(decision, presCtx) or {}
    local first = payloads[1] or decision.response or {}
    local text = tostring(first.text or first.fallback or "")
    if text == "" then return end
    local npcID = tostring(view and view.spec and view.spec.npcID or context and context.npcID or "")
    if npcID == "" then return end
    local role = FarewellRole.ResolveFromContext(context, npcID)
    client.Enqueue({
        eventID = "semantic-farewell:" .. npcID .. ":" .. tostring(result and result.sequence or 0),
        flavorID = first.renderTemplateID or first.templateID or "semantic.social.farewell.depart",
        text = text,
        semanticOwned = true,
        family = "conversation_farewell",
        priority = 72,
        weight = 1,
        speakerID = npcID,
        speakerName = context and context.npcFullName or npcID,
        speakerKind = "npc",
        playerUUID = context and context.characterUUID,
        llmEligible = false,
        memoryEligible = false,
        ttlMs = 9000,
        cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
        presentationState = { nameplate = true, conversationUI = false, interrupt = false, tts = true },
        source = {
            kind = "semantic_speech",
            eventType = "conversation_farewell",
            socialRole = role,
            semanticAct = "FAREWELL",
            topic = "farewell",
        },
    })
end

function Helper.SyncCommittedSocialTurn(view, result, context, rawText)
    local tp = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if not tp or type(tp.ApplyInteractiveSocialTurn) ~= "function" then return nil end
    local npcID = tostring((view and view.spec and view.spec.npcID) or (context and context.npcID) or "")
    if npcID == "" then return nil end
    local ir = result and result.ir or nil
    local dec = result and result.decision or {}
    local actionRes = view and view.lastSemanticActionResult or nil
    local targetKey = tostring((context and (context.playerKey or context.characterUUID)) or "player:local")
    local turnKey = (actionRes and actionRes.requestID)
        or (tostring((view and view.session and view.session.conversationID) or npcID) .. ":" .. tostring(result and result.sequence or 0))
    local wh = (type(context) == "table" and tonumber(context.worldAgeHours))
        or (PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" and tonumber(PNC.Core.NowWorldAgeHours()))
        or 0
    local res = tp.ApplyInteractiveSocialTurn({
        actor = (type(context) == "table" and (context.npcRecord or context.actor)) or { id = npcID },
        actorID = npcID,
        targetKey = targetKey,
        relationship = type(context) == "table" and context.relationship or nil,
        ir = ir,
        branch = dec.branch,
        rawText = rawText,
        channelMedium = (type(context) == "table" and (context.channel or context.channelMedium)) or "in_person",
        worldAgeHours = wh,
        turnKey = turnKey,
        applyStatMutation = false,
    })
    if type(res) == "table" and type(context) == "table" then
        if type(res.feeling) == "table" then
            context.feeling = res.feeling.feeling
            context.feelingFamily = res.feeling.feelingFamily
            context.feelingIntensity = res.feeling.feelingIntensity
            context.pad = res.pad
            context.padV = res.pad and res.pad.v or context.padV
            context.padA = res.pad and res.pad.a or context.padA
            context.padD = res.pad and res.pad.d or context.padD
            context.legacyMood = res.legacyMood
            local perfPipe = PsychopatzCore and PsychopatzCore.Performance
                and PsychopatzCore.Performance.Pipeline or nil
            if perfPipe and type(perfPipe.SyncRestingMood) == "function" then
                perfPipe.SyncRestingMood(view, npcID, res.feeling)
            end
        end
        if type(res.gist) == "table" then context.gist = res.gist end
        if res.escalationAction then context.escalationAction = res.escalationAction end
    end
    return res
end

function Helper.DispatchIdentity(Internal, view, value, result, identityRequest, audit)
    local dispatched, dispatchReason, requestID = false, nil, nil
    if Internal.DispatchIdentityRequest then
        dispatched, dispatchReason, requestID = Internal.DispatchIdentityRequest(identityRequest)
    end
    if identityRequest.kind == "identity_claim" or identityRequest.kind == "identity_evasion" then
        audit("semantic.identity.request_dispatched", {
            requestID = requestID or result.sequence,
            inputSequence = result.sequence,
            npcID = tostring(identityRequest.npcID or ""),
            conversationID = view.session and view.session.conversationID or nil,
            kind = tostring(identityRequest.kind or ""),
            accepted = dispatched == true,
            reason = tostring(dispatchReason or ""),
            claimedNamePresent = identityRequest.claimedName ~= nil and tostring(identityRequest.claimedName) ~= "",
            conversationTokenPresent = identityRequest.conversationToken ~= nil and tostring(identityRequest.conversationToken) ~= "",
        }, { requestID = requestID or result.sequence })
    end
    if identityRequest.kind == "identity_claim" and dispatched ~= true
        and Internal.IdentityExchangeUnavailableResponse and Internal.QueueDeterministicResponse
    then
        Internal.QueueDeterministicResponse(view, value, result, nil, {
            response = Internal.IdentityExchangeUnavailableResponse(),
        })
    end
end

return Helper
