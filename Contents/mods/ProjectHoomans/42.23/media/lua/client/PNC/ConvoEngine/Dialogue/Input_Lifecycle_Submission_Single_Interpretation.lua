-- Single semantic-turn interpretation and cognition preparation.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Input = PNC.ConvoEngine.DialogueInput
local Internal = Input.Internal
local Suggestions = Internal.Suggestions
local audit = Internal.audit
local attachInteractionEnvelope = Internal.attachInteractionEnvelope

local function normalizedChoice(value)
    value = string.lower(tostring(value or ""))
    value = string.gsub(value, "[%p%c]+", " ")
    value = string.gsub(value, "%s+", " ")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function tacticalFrameForTyped(view, value, context)
    if type(context) ~= "table"
        or tostring(context.presentationClass or "")
            ~= "TACTICAL_PROMPT"
    then
        return nil
    end
    local lifecycle = view and view.session
        and view.session.semanticInteractionLifecycle or nil
    if type(lifecycle) ~= "table" then
        lifecycle = context.interactionLifecycle
    end
    local beat = type(lifecycle) == "table"
        and lifecycle.activeBeat or nil
    local eventRef = tostring(beat and beat.eventRef or "")
    if eventRef == "" then return nil end
    local wanted = normalizedChoice(value)
    if wanted == "" then return nil end
    local projection = view and view.semanticSuggestions or nil
    for _, candidate in ipairs(
        type(projection) == "table" and projection.candidates or {}
    ) do
        local frame = type(candidate) == "table"
            and candidate.frame or nil
        local origin = type(frame) == "table"
            and type(frame.origin) == "table" and frame.origin or nil
        if type(frame) == "table"
            and tostring(frame.kind or "") == "semantic_click_frame"
            and tostring(frame.eventRef
                or origin and origin.eventRef or "") == eventRef
            and normalizedChoice(Suggestions.ResolveFrameText(frame)) == wanted
        then
            return frame
        end
    end
    return nil
end

Internal.TacticalFrameForTyped = tacticalFrameForTyped

local function rejected(view, value, reason)
    audit("semantic.input.rejected", {
        npcID = view.spec and view.spec.npcID,
        conversationID = view.session.conversationID,
        rawText = value,
        reason = reason,
    })
    return nil, reason or "semantic_input_rejected"
end

function Internal.InterpretSingleSubmission(view, prepared)
    local value = prepared.value
    local semanticFrame = prepared.semanticFrame
    audit("semantic.input.received", {
        npcID = view.spec and view.spec.npcID,
        conversationID = view.session.conversationID,
        rawText = value,
    })

    local router, routerReason = Internal.RouterFor(view)
    if not router then
        return rejected(view, value, routerReason)
    end
    local service = Internal.ActorConversationService
        and Internal.ActorConversationService(view) or nil
    local context = Internal.ShallowContext(view)
    if not semanticFrame then
        semanticFrame = tacticalFrameForTyped(view, value, context)
        if semanticFrame then
            prepared.semanticFrame = semanticFrame
        end
    end
    local wm = (type(context) == "table" and context.workingMemory)
        or (view.groupConversation and type(view.groupConversation.GetWorkingMemory) == "function" and view.groupConversation:GetWorkingMemory())
        or (view.session and view.session._workingMemory)
        or nil
    if wm == nil and view.session then
        local TurnPipeline = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if not TurnPipeline then
        local okTP, loadedTP = pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
        if okTP and type(loadedTP) == "table" then TurnPipeline = loadedTP end
    end
    pcall(require, "PNC/ConvoEngine/Facts/PHFactProviders")
    local prePipe = (TurnPipeline and type(TurnPipeline.PreParse) == "function")
        and TurnPipeline.PreParse(value, wm, context)
        or nil
    local WMMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
        if WMMod and type(WMMod.New) == "function" then
            wm = WMMod.New()
            view.session._workingMemory = wm
        end
    end
    local TurnPipeline = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TurnPipeline or nil
    if not TurnPipeline then
        local okTP, loadedTP = pcall(require, "PsychopatzCore/ConvoEngine/TurnPipeline")
        if okTP and type(loadedTP) == "table" then TurnPipeline = loadedTP end
    end
    pcall(require, "PNC/ConvoEngine/Facts/PHFactProviders")
    local prePipe = (TurnPipeline and type(TurnPipeline.PreParse) == "function")
        and TurnPipeline.PreParse(value, wm, context)
        or nil
    local WMMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    local qudResolution = nil
    if wm and WMMod then
        if type(WMMod.ResolveQUD) == "function" and value and value ~= "" then
            qudResolution = WMMod.ResolveQUD(wm, value)
        end
        if not qudResolution and type(WMMod.DecayQUD) == "function" then
            WMMod.DecayQUD(wm)
        end
    end
    local sit = type(context) == "table" and type(context.dialogueSituation) == "table"
        and context.dialogueSituation or {}
    local sitNpc = type(sit.npc) == "table" and sit.npc or {}
    local dialogueState = {
        inCombat = (sit.inCombat == true) or (type(context) == "table" and context.inCombat == true)
            or (wm and (wm.lastBeatEventType == "spatial_contact" or wm.lastBeatEventType == "door_breach" or wm.lastBeatEventType == "horde"))
            or false,
        recentBeatType = wm and wm.lastBeatEventType or nil,
        actorRole = (sitNpc.role or (type(context) == "table" and context.role) or nil),
        npcInjured = (sitNpc.injured == true or sitNpc.isInjured == true or (type(context) == "table" and context.isInjured == true)),
        channelMedium = type(context) == "table" and context.channelMedium or "face_to_face",
    }
    local options = {
        timestamp = Internal.Now(),
        groupParticipants = type(context) == "table"
            and type(context.groupParticipants) == "table"
            and #context.groupParticipants > 0
            and context.groupParticipants or nil,
        workingMemory = wm,
        groupFloor = type(context) == "table" and context.groupFloor or nil,
        dialogueState = dialogueState,
    }
    local preview
    if semanticFrame then
        local expectedRevision = tonumber(semanticFrame.requestRevision)
        local receiptKey = tostring(view.session.conversationID or "")
            .. ":" .. tostring(expectedRevision)
            .. ":" .. tostring(semanticFrame.candidateID or "")
        view.session.semanticSuggestionReceipts =
            view.session.semanticSuggestionReceipts or {}
        if view.session.semanticSuggestionReceipts[receiptKey] then
            return nil, "duplicate_suggestion"
        end
        local currentRevision = tonumber(router.state and router.state.sequence)
            or 0
        if expectedRevision == nil or expectedRevision ~= currentRevision then
            return nil, "stale_suggestion"
        end
        local frameIR, frameReason = Suggestions.FrameToIR(
            semanticFrame, view)
        if not frameIR then return nil, frameReason end
        local eligible, eligibilityReason = Suggestions.CheckFrame(
            semanticFrame, context, frameIR
        )
        if eligible ~= true then return nil, eligibilityReason end
        preview = {
            schemaVersion = 1,
            kind = "semantic_dialogue_preview",
            accepted = true,
            ir = frameIR,
            decision = router:Decide(frameIR, context, options),
            state = router.state,
            sequence = router.state and router.state.sequence,
        }
    elseif service and type(service.Preview) == "function" then
        preview = service:Preview(value, context, options)
    elseif type(router.Preview) == "function" then
        preview = router:Preview(value, context, options)
    else
        preview = router:Process(value, context, options)
    end
    if preview.accepted ~= true then
        return rejected(view, value, preview.reason)
    end

    -- Consume QUD resolution for bare elliptical replies ("just a scratch", "yeah, let's go", "Patz").
    if type(qudResolution) == "table" and type(preview.ir) == "table" then
        preview.ir.intent = qudResolution.intent or preview.ir.intent
        preview.ir.speechAct = qudResolution.speechAct or preview.ir.speechAct
        preview.ir.subject = qudResolution.subject or preview.ir.subject
        if qudResolution.topic then preview.ir.topic = qudResolution.topic end
        if qudResolution.action then preview.ir.action = qudResolution.action end
        preview.ir.extensions = type(preview.ir.extensions) == "table" and preview.ir.extensions or {}
        preview.ir.extensions.qudKind = qudResolution.kind
        preview.ir.extensions.qudPolarity = qudResolution.polarity
        if qudResolution.value ~= nil then
            preview.ir.slots = type(preview.ir.slots) == "table" and preview.ir.slots or {}
            preview.ir.slots.identityClaim = { name = tostring(qudResolution.value) }
        end
        preview.decision = router:Decide(preview.ir, context, options)
    end

    -- Push QUD expectation when the turn opens an identity prompt, health check, or proposal.
    if wm and WMMod and type(WMMod.PushQUD) == "function" and type(preview.decision) == "table" then
        local dBranch = tostring(preview.decision.branch or "")
        if dBranch == "IDENTITY_CLAIM_RECEIVED" then
            WMMod.PushQUD(wm, { kind = "IDENTITY_CLAIM", ttlTurns = 2 })
        elseif dBranch == "WELLBEING_CHECK" or (type(preview.ir) == "table" and preview.ir.subject == "WELLBEING") then
            WMMod.PushQUD(wm, { kind = "HEALTH_CHECK", ttlTurns = 2 })
        elseif dBranch == "PROPOSAL_OFFERED" then
            WMMod.PushQUD(wm, { kind = "PROPOSAL", topic = preview.ir and preview.ir.topic or nil, ttlTurns = 2 })
        end
    end

    -- Track clarifyStreak (0..3) and grievance-aware compound apologies.
    if wm and WMMod and type(preview.decision) == "table" then
        local dBranch = tostring(preview.decision.branch or "")
        if dBranch == "ASK_CLARIFICATION" or dBranch == "OOD_DEFLECT" then
            if type(WMMod.IncrementClarifyStreak) == "function" then
                WMMod.IncrementClarifyStreak(wm)
            end
        elseif type(WMMod.ResetClarifyStreak) == "function" then
            WMMod.ResetClarifyStreak(wm)
        end
    end
    local SocialApology = PsychopatzCore and PsychopatzCore.SocialApology or nil
    if SocialApology and type(SocialApology.Evaluate) == "function"
        and type(preview.ir) == "table"
        and type(preview.ir.socialLead) == "table"
        and preview.ir.socialLead.act == "APOLOGIZE"
    then
        local actor = type(context) == "table" and context.actor or nil
        local rel = type(context) == "table" and context.relationship or nil
        local apEval = SocialApology.Evaluate(actor, rel, nil, { rawText = value })
        if type(apEval) == "table" and apEval.outcome ~= "no_grievance" then
            preview.ir.extensions = type(preview.ir.extensions) == "table" and preview.ir.extensions or {}
            preview.ir.extensions.apologyEvaluation = apEval
            if apEval.resetsHostility and type(rel) == "table" then
                rel.hostilityCount = 0
                if rel.feeling == "annoyed" then rel.feeling = "calm" end
            end
        end
    end

    if TurnPipeline and type(TurnPipeline.PostDecision) == "function" then
        local post = TurnPipeline.PostDecision(value, preview.ir, preview.decision, wm, context, preview.decision and preview.decision.responseText or nil)
        if post and type(preview.decision) == "table" then
            if post.actionResult then
                preview.ir.extensions = type(preview.ir.extensions) == "table" and preview.ir.extensions or {}
                preview.ir.extensions.spokenAction = post.actionResult
            end
            if post.apologyEvaluation then
                preview.ir.extensions = type(preview.ir.extensions) == "table" and preview.ir.extensions or {}
                preview.ir.extensions.apologyEvaluation = post.apologyEvaluation
            end
            if type(post.reply) == "string" and post.reply ~= "" then
                preview.decision.responseText = post.reply
            end
        end
    end
    if prePipe and prePipe.formResult and type(preview.ir) == "table" then
        preview.ir.extensions = type(preview.ir.extensions) == "table" and preview.ir.extensions or {}
        preview.ir.extensions.formResult = prePipe.formResult
    end

    -- Track mentioned actor/topic in RAM-only WorkingMemory for 3rd-person coreference.
    if wm and type(preview.ir) == "table" then
        local targetName = (type(preview.ir.target) == "table" and (preview.ir.target.name or preview.ir.target.displayName))
            or (type(preview.ir.slots) == "table" and type(preview.ir.slots.targetName) == "table" and preview.ir.slots.targetName.value)
            or nil
        if type(targetName) == "string" and targetName ~= "" then
            wm.lastActorName = targetName
        end
        if preview.ir.subject ~= nil and tostring(preview.ir.subject) ~= "" then
            wm.lastTopic = tostring(preview.ir.subject)
        end
    end

    -- Answer elliptical beat follow-ups ("where?", "how many?", "what was that?")
    -- strictly from the latest overhead beat stamped into WorkingMemory (session or shared client WM).
    local clientWM = PNC.ConvoEngine and PNC.ConvoEngine.SharedBeatMemory or nil
    local WMModRef = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    if not semanticFrame and WMModRef and type(WMModRef.AnswerBeatFollowUp) == "function" then
        local nowMs = (type(Internal.Now) == "function") and tonumber(Internal.Now()) or nil
        local beatAns = (wm and WMModRef.AnswerBeatFollowUp(wm, value, { now = nowMs }))
            or (clientWM and clientWM ~= wm and WMModRef.AnswerBeatFollowUp(clientWM, value, { now = nowMs }))
            or nil
        if beatAns then
            preview.ir.intent = beatAns.intent
            preview.ir.speechAct = beatAns.intent
            preview.ir.subject = beatAns.subject
            preview.decision = type(preview.decision) == "table" and preview.decision or {}
            preview.decision.branch = "BEAT_FOLLOWUP"
            preview.decision.responseText = beatAns.text
            preview.decision.route = "beat_followup"
        end
    end

    -- World-perspective patience cutoff: politely decline routine small talk when
    -- exhausted in rain/cold/injury/watch while keeping urgent commands/trade/medical open.
    local Atmo = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if Atmo and type(Atmo.TickTurn) == "function" and type(Atmo.IsSmallTalkIntent) == "function" and view.session
        and not (type(preview.decision) == "table" and preview.decision.route == "beat_followup")
    then
        -- Flatten nested worldContext/weather & dialogueSituation.npc fields for ConvoAtmosphere.
        local wc = type(context) == "table" and type(context.worldContext) == "table" and context.worldContext or {}
        local wth = type(wc.weather) == "table" and wc.weather or {}
        local sitNpc = type(context) == "table" and type(context.dialogueSituation) == "table"
            and type(context.dialogueSituation.npc) == "table" and context.dialogueSituation.npc or {}
        local atmoCtx = {}
        if type(context) == "table" then
            for k, v in pairs(context) do atmoCtx[k] = v end
        end
        if atmoCtx.raining == nil then atmoCtx.raining = (wc.raining == true or wth.raining == true or wth.isRaining == true) end
        if atmoCtx.snowing == nil then atmoCtx.snowing = (wc.snowing == true or wth.snowing == true or wth.isSnowing == true) end
        if atmoCtx.cold == nil then atmoCtx.cold = (wc.cold == true or wth.cold == true) end
        if atmoCtx.injured == nil then atmoCtx.injured = (sitNpc.injured == true or sitNpc.isInjured == true or context.isInjured == true) end
        if atmoCtx.role == nil and sitNpc.role ~= nil then atmoCtx.role = sitNpc.role end
        if not view.session._atmospherePatience and type(Atmo.NewPatience) == "function" then
            view.session._atmospherePatience = Atmo.NewPatience(context and context.actor or nil, atmoCtx)
        end
        local pTick = view.session._atmospherePatience
            and Atmo.TickTurn(view.session._atmospherePatience, context and context.actor or nil, atmoCtx, { isRepeat = false })
            or nil
        if pTick and pTick.level == "exhausted" and Atmo.IsSmallTalkIntent(preview.ir) then
            pcall(require, "PsychopatzCore/Dialogue/Social/social_patience")
            local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
            local refusal = (dlg and type(dlg.Select) == "function")
                and dlg.Select("social.patience.exhausted", atmoCtx)
                or "I've got a lot on my plate - let's pick up the chatting later."
            preview.decision = type(preview.decision) == "table" and preview.decision or {}
            preview.decision.branch = "PATIENCE_EXHAUSTED"
            preview.decision.closeConversation = true
            preview.decision.responseText = refusal
            preview.decision.route = "patience_cutoff"
        end
    end

    -- Recover only a bounded, question-shaped no-match when the current
    -- conversation supplies a single safe topic. The recovered IR is then
    -- routed through the same production policy and ProcessIR path as an
    -- authored pattern; actions still cannot be created by this spoke.
    if not semanticFrame
        and preview.ir and type(Internal.Recover) == "function"
    then
        local recovered = Internal.Recover(preview.ir, context, options)
        if recovered then
            preview.ir = recovered
            preview.decision = router:Decide(
                recovered,
                context,
                options
            )
            audit("semantic.input.recovered", {
                npcID = view.spec and view.spec.npcID,
                conversationID = view.session.conversationID,
                rawText = value,
                pattern = recovered.provenance
                    and recovered.provenance.pattern,
                topic = recovered.subject,
                confidence = recovered.confidence,
            }, { requestID = preview.sequence })
        end
    end

    attachInteractionEnvelope(
        view,
        preview,
        semanticFrame and "semantic_choice" or "typed_text",
        preview.ir,
        context,
        semanticFrame
    )

    local cognitionAccepted
    local cognitionRequestID
    local cognitionPending
    local clearSemanticMemoryTarget = false
    local deferredFactSubject = preview.ir
        and Internal.IsDeferredFactSubject
        and Internal.IsDeferredFactSubject(preview.ir.subject)
    if Internal.RequestCognitionForIR then
        cognitionAccepted, _, cognitionRequestID, cognitionPending =
            Internal.RequestCognitionForIR(view, preview.ir)
        if cognitionPending == true and deferredFactSubject
            and not view.groupConversation
        then
            local clientState = PNC.Network and PNC.Network.ClientState
                or nil
            local requests = clientState
                and clientState.semanticCognitionDialogueRequests or nil
            local pendingRequest = requests
                and requests[tostring(cognitionRequestID or "")] or nil
            if pendingRequest then
                pendingRequest.router = router
                pendingRequest.options = options
            end
            view.session.semanticFactRequestOptions = options
        end
        if preview.ir and preview.ir.intent == "GOSSIP"
            and cognitionAccepted == true
            and cognitionPending ~= true
        then
            -- Single-player/server-hosted cognition can finish synchronously.
            -- Rebuild the snapshot after the server fills its memory cache so
            -- this same turn can use the returned gossip.
            context = Internal.ShallowContext(view)
            clearSemanticMemoryTarget = true
        elseif deferredFactSubject
            and cognitionAccepted == true
            and cognitionPending ~= true
        then
            -- Single-player/server-hosted cognition can finish synchronously.
            -- Re-resolve the same IR so the authoritative live fact reaches
            -- the normal policy and response realization on this turn.
            context = Internal.ShallowContext(view)
            if type(Internal.ResolveReferences) == "function" then
                preview.ir = Internal.ResolveReferences(
                    preview.ir,
                    router.state,
                    context,
                    options
                ) or preview.ir
                preview.decision = router:Decide(
                    preview.ir,
                    context,
                    options
                )
            end
            clearSemanticMemoryTarget = true
        end
    end

    local identityRequest = Internal.PrepareIdentityRequest
        and Internal.PrepareIdentityRequest(view, preview.ir, context)

    return {
        router = router,
        service = service,
        context = context,
        options = options,
        preview = preview,
        cognitionRequestID = cognitionRequestID,
        cognitionPending = cognitionPending,
        clearSemanticMemoryTarget = clearSemanticMemoryTarget,
        identityRequest = identityRequest,
    }
end

return Input
