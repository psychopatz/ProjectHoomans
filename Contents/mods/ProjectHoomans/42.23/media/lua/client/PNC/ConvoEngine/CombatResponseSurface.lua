-- Runtime-only projection for tactical combat response choices while the full
-- conversation UI is closed. The surface owns no semantic/action decisions:
-- rows come from DialogueSuggestions and clicks return through
-- DialogueInput.SubmitSemanticFrame.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Surface = PNC.ConvoEngine.CombatResponseSurface or {}
PNC.ConvoEngine.CombatResponseSurface = Surface

local Suggestions = PNC.ConvoEngine.DialogueSuggestions
    or require "PNC/ConvoEngine/Dialogue/Suggestions"

Surface.active = Surface.active or nil
Surface.UIAdapter = Surface.UIAdapter or nil
Surface.Clock = Surface.Clock or nil
Surface.ConversationProbe = Surface.ConversationProbe or nil

local function now()
    if type(Surface.Clock) == "function" then
        return tonumber(Surface.Clock()) or 0
    end
    if type(getTimeInMillis) == "function" then
        return tonumber(getTimeInMillis()) or 0
    end
    if type(getTimestampMs) == "function" then
        return tonumber(getTimestampMs()) or 0
    end
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.floor(
            (tonumber(gameTime:getWorldAgeHours()) or 0) * 3600000
        )
    end
    return 0
end

local function boundedList(value, limit)
    local output = {}
    if type(value) ~= "table" then return output end
    for index = 1, math.min(#value, limit or 8) do
        if value[index] ~= nil and tostring(value[index]) ~= "" then
            output[#output + 1] = tostring(value[index])
        end
    end
    return output
end

local function copyContext(value)
    local output = {}
    for key, item in pairs(type(value) == "table" and value or {}) do
        output[key] = item
    end
    return output
end

local function dialogueInput()
    local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
    if type(input) == "table" then return input end
    local ok, loaded = pcall(
        require, "PNC/ConvoEngine/Dialogue/Input"
    )
    return ok and type(loaded) == "table" and loaded or nil
end

local function playerUUID(context)
    local interaction = context and context.interaction
    local state = PNC.Network and PNC.Network.ClientState or {}
    local playerContext = state.playerContext or {}
    local value = type(interaction) == "table"
        and (interaction.playerUUID or interaction.targetID)
        or context and (context.playerUUID or context.characterUUID)
        or playerContext.characterUUID
        or playerContext.playerUUID
    if value ~= nil and tostring(value) ~= "" then return tostring(value) end
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if player and type(player.getUsername) == "function" then
        local ok, username = pcall(player.getUsername, player)
        if ok and username and tostring(username) ~= "" then
            return "player:" .. tostring(username)
        end
    end
    return "player"
end

local function conversationOpen(npcID)
    if type(Surface.ConversationProbe) == "function" then
        return Surface.ConversationProbe(npcID) == true
    end
    local presentation = PNC.SemanticSpeechPresentationInternal
    if presentation
        and type(presentation.ActiveConversationFor) == "function"
    then
        local ok, active = pcall(
            presentation.ActiveConversationFor, tostring(npcID or "")
        )
        if ok then return active == true end
    end
    local conversation = PsychopatzCore
        and PsychopatzCore.Conversation or nil
    local view = conversation and conversation.instance or nil
    return view ~= nil
        and view.closed ~= true
        and view.closing ~= true
        and view.spec ~= nil
        and tostring(view.spec.npcID or "") == tostring(npcID or "")
end

local function hide(reason)
    local adapter = Surface.UIAdapter
    if adapter and type(adapter.Hide) == "function" then
        pcall(adapter.Hide, reason)
    end
    if Surface.active then Surface.active.uiVisible = false end
end

local function show()
    local active = Surface.active
    if not active then return false end
    local adapter = Surface.UIAdapter
    if not adapter or type(adapter.Show) ~= "function" then return false end
    local ok, shown = pcall(adapter.Show, active)
    active.uiVisible = ok and shown ~= false
    return active.uiVisible
end

local function lifecycleFor(receive, eventRef, offerIDs, factRefs)
    local ambient = receive.ambientFlavor or {}
    return {
        schema = "semantic.interaction.lifecycle.v1",
        status = "ACTIVE",
        topic = ambient.topic or receive.eventType or "combat",
        activeBeat = {
            id = ambient.beatID
                or "beat:" .. tostring(receive.eventType or "combat")
                    .. ":" .. eventRef,
            topic = ambient.topic or receive.eventType or "combat",
            act = ambient.act or "QUESTION",
            eventRef = eventRef,
            eventType = receive.eventType,
            responsePlanID = ambient.responsePlanID,
            flowID = ambient.flowID,
            poolID = ambient.poolID or ambient.responsePlanID,
            realizationID = ambient.realizationID,
            factRefs = factRefs,
            offerIDs = offerIDs,
        },
    }
end

local function buildTransientView(receive, lifecycle)
    local context = copyContext(receive.context)
    local npcID = tostring(receive.npcID or "")
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local uuid = playerUUID(context)
    local clientState = PNC.Network and PNC.Network.ClientState or {}
    local snapshot = clientState.snapshots
        and clientState.snapshots[npcID] or nil

    context.npcID = npcID
    context.player = context.player or player
    context.playerUUID = context.playerUUID or uuid
    context.characterUUID = context.characterUUID or uuid
    context.interactionLifecycle = lifecycle
    local injuryPrompt = lifecycle.activeBeat.flowID == "combat.injury.triage_exchange"
    local identityPrompt = lifecycle.activeBeat.flowID == "social.identity.ask_name_proactive"
        or type(context.pendingIdentityExchange) == "table"
        or (type(receive.ambientFlavor) == "table" and type(receive.ambientFlavor.pendingIdentityExchange) == "table")
    local affectionPrompt = tostring(
        (type(receive.ambientFlavor) == "table" and receive.ambientFlavor.promptKind)
        or context.promptKind or ""
    ) == "affection"
    context.currentTopic = affectionPrompt and "relationship"
        or (identityPrompt and "identity"
            or (injuryPrompt and "combat_injury" or "combat"))
    if identityPrompt then
        context.pendingIdentityExchange = context.pendingIdentityExchange
            or (type(receive.ambientFlavor) == "table" and receive.ambientFlavor.pendingIdentityExchange)
            or {
                kind = "PLAYER_NAME",
                initiator = "npc",
                eventRef = lifecycle.activeBeat.eventRef,
            }
    elseif not injuryPrompt and not affectionPrompt then
        context.actorAuthority = context.actorAuthority or { owned = true, companion = true }
    end
    context.npcState = context.npcState
        or type(snapshot) == "table" and snapshot
        or { activeBehavior = "FollowOwner" }
    context.combatTacticalPrompt = (not injuryPrompt) and (not identityPrompt) and (not affectionPrompt)
    context.presentationClass = (identityPrompt or affectionPrompt) and "SOCIAL_PROMPT" or "TACTICAL_PROMPT"

    local session = {
        conversationID = "combat-prompt:"
            .. tostring(lifecycle.activeBeat.eventRef),
        characterUUID = uuid,
        semanticInteractionLifecycle = lifecycle,
        messages = {},
        choices = {},
    }
    function session:append(speaker, text, meta)
        local textStr = type(text) == "table" and tostring(text.text or text.fallback or "") or tostring(text or "")
        local entry = {
            speaker = tostring(speaker or ""),
            text = textStr,
            meta = meta,
        }
        self.messages[#self.messages + 1] = entry
        if entry.speaker == "npc" and entry.text ~= "" then
            self.lastNpcReply = entry.text
        end
        return entry
    end
    function session:queueMessage(speaker, payload, meta)
        local entry = self:append(speaker, payload, meta)
        if affectionPrompt and entry.speaker == "npc" and entry.text ~= "" then
            local client = PsychopatzCore and PsychopatzCore.SocialFlavorClient or nil
            if client and type(client.Enqueue) == "function" then
                client.Enqueue({
                    eventID = "semantic-affection:" .. tostring(npcID) .. ":" .. tostring(now()),
                    flavorID = "social.affection.reply",
                    text = entry.text,
                    semanticOwned = true,
                    family = "social_affection",
                    priority = 72,
                    weight = 1,
                    speakerID = tostring(npcID),
                    speakerName = context and context.npcFullName or tostring(npcID),
                    speakerKind = "npc",
                    playerUUID = uuid,
                    llmEligible = false,
                    memoryEligible = false,
                    ttlMs = 7000,
                    cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
                    presentationState = { nameplate = true, conversationUI = false, interrupt = false, tts = true },
                    source = {
                        kind = "semantic_speech",
                        eventType = "social_affection_reply",
                        topic = "relationship",
                    },
                })
            else
                local liveBody = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
                    and PNC.Registry.GetLiveZombie(npcID) or nil
                if not liveBody and PNC.ClientPresenceSync
                    and type(PNC.ClientPresenceSync.ResolveBodyForNPC) == "function"
                then
                    liveBody = PNC.ClientPresenceSync.ResolveBodyForNPC(npcID, snapshot)
                end
                if liveBody and type(liveBody.Say) == "function" then
                    liveBody:Say(entry.text)
                end
            end
        end
        return entry
    end
    local view = {
        headless = true,
        semanticTransientSurface = not affectionPrompt,
        spec = {
            npcID = npcID,
            characterUUID = uuid,
            context = context,
        },
        session = session,
    }
    return view, context
end

local function _compareSort1(a, b)
    return (a.rank or 0) < (b.rank or 0)
end

local function rowsForProjection(projection, wanted, eventRef, identityPrompt)
    local rows = {}
    for _, candidate in ipairs(
        type(projection) == "table" and projection.candidates or {}
    ) do
        local id = tostring(candidate.id or "")
        local frame = candidate.frame
        local origin = type(frame) == "table" and frame.origin or nil
        local refMatches = identityPrompt == true
            or tostring(frame and (frame.eventRef or origin and origin.eventRef) or "") == eventRef
        if wanted[id] and type(frame) == "table" and refMatches then
            if identityPrompt == true and frame.eventRef == nil then
                frame.eventRef = eventRef
            end
            rows[#rows + 1] = {
                id = id,
                label = candidate.display
                    and (candidate.display.label
                        or candidate.display.labelFallback)
                    or id,
                utterance = candidate.display
                    and (candidate.display.utterance
                        or candidate.display.utteranceFallback)
                    or nil,
                frame = frame,
                rank = tonumber(candidate.rank) or #rows + 1,
                enabled = true,
            }
        end
    end
    PC_Util.sort(rows, _compareSort1)
    return rows
end

local function isSupportedPromptClass(value)
    return value == "TACTICAL_PROMPT" or value == "SOCIAL_PROMPT"
end

function Surface.ObserveReceive(receive)
    receive = type(receive) == "table" and receive or {}
    local context = type(receive.context) == "table"
        and receive.context or {}
    local ambient = type(receive.ambientFlavor) == "table"
        and receive.ambientFlavor or {}
    local promptClass = isSupportedPromptClass(ambient.presentationClass) and ambient.presentationClass
        or (isSupportedPromptClass(context.presentationClass) and context.presentationClass or nil)
    if not promptClass then
        return false, "not_tactical_prompt"
    end

    local eventRef = tostring(
        ambient.eventRef or receive.eventID or context.eventRef or ""
    )
    local npcID = tostring(receive.npcID or ambient.npcID or "")
    local promptKind = tostring(
        ambient.promptKind or context.promptKind
        or (promptClass == "SOCIAL_PROMPT" and "social" or "tactical")
    )
    local offerIDs = boundedList(
        ambient.offerIDs or context.offerIDs, 8
    )
    local factRefs = boundedList(
        ambient.factRefs or context.factRefs, 8
    )
    local directOffers = (type(ambient.offers) == "table" and #ambient.offers > 0 and ambient.offers)
        or (type(context.offers) == "table" and #context.offers > 0 and context.offers)
        or nil

    if eventRef == "" or npcID == "" then
        return false, "tactical_prompt_incomplete"
    end

local function buildAffectionRowsFromOfferIDs(offerIDs, npcID, eventRef)
    local specs = {
        ["social.offer.accept_hug"] = {
            rank = 1,
            label = "Come here, give me a hug.",
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_HUG",
                subject = "SOCIAL_HUG",
                eventRef = eventRef,
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = tostring(npcID) },
                extensions = { choreographyEvent = "social_hug", actionID = "social_hug" },
                textFallback = "Come here, give me a hug.",
            },
        },
        ["social.offer.accept_kiss"] = {
            rank = 2,
            label = "Come here, give me a kiss.",
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_KISS",
                subject = "SOCIAL_KISS",
                eventRef = eventRef,
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = tostring(npcID) },
                extensions = { choreographyEvent = "social_kiss", actionID = "social_kiss" },
                textFallback = "Come here, give me a kiss.",
            },
        },
        ["social.offer.say_love_too"] = {
            rank = 3,
            label = "I love you too.",
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "EXPRESS_LOVE",
                speechAct = "EXPRESS_LOVE",
                subject = "RECIPIENT",
                eventRef = eventRef,
                socialContext = { directed = true, affiliative = true },
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = tostring(npcID) },
                textFallback = "I love you too.",
            },
        },
        ["social.offer.rain_check"] = {
            rank = 4,
            label = "Rain check - not right now.",
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REFUSE",
                speechAct = "REFUSE",
                subject = "AFFECTION",
                eventRef = eventRef,
                extensions = { rainCheck = true },
                textFallback = "Rain check - not right now.",
            },
        },
    }
    local rows = {}
    for i = 1, #(offerIDs or {}) do
        local oid = tostring(offerIDs[i] or "")
        local spec = specs[oid]
        if spec then
            spec.frame.schemaVersion = 1
            spec.frame.candidateID = oid
            spec.frame.requestRevision = 0
            rows[#rows + 1] = {
                id = oid,
                label = spec.label,
                utterance = spec.label,
                frame = spec.frame,
                rank = spec.rank,
                enabled = true,
            }
        end
    end
    PC_Util.sort(rows, _compareSort1)
    return rows
end

    -- Reconstruct 1st-person affection prompt rows client-side from flat offerIDs (MP-safe).
    if promptKind == "affection" and #offerIDs > 0 then
        local lifecycle = lifecycleFor(receive, eventRef, offerIDs, factRefs)
        local view = buildTransientView(receive, lifecycle)
        local rows = buildAffectionRowsFromOfferIDs(offerIDs, npcID, eventRef)
        if #rows == 0 then return false, "tactical_offers_unavailable" end
        local ttlMs = math.max(1000, tonumber(ambient.ttlMs or context.ttlMs) or 14000)
        hide("replaced")
        Surface.active = {
            eventRef = eventRef,
            npcID = npcID,
            eventType = receive.eventType,
            presentationClass = "SOCIAL_PROMPT",
            promptKind = "affection",
            responsePlanID = ambient.responsePlanID or "social.affection.offer",
            realizationID = ambient.realizationID or eventRef,
            offerIDs = offerIDs,
            rows = rows,
            view = view,
            receivedAt = now(),
            expiresAt = now() + ttlMs,
            uiVisible = false,
        }
        if conversationOpen(npcID) then
            return true, "conversation_owns_prompt"
        end
        show()
        return true, "combat_surface_shown"
    end

    if not ambient.responsePlanID
        or not ambient.realizationID
        or #offerIDs == 0 or #factRefs == 0
    then
        return false, "tactical_prompt_incomplete"
    end

    local lifecycle = lifecycleFor(receive, eventRef, offerIDs, factRefs)
    local view, buildContext = buildTransientView(receive, lifecycle)
    local input = dialogueInput()
    if not input or not input.Internal
        or type(input.Internal.RouterFor) ~= "function"
        or type(input.SubmitSemanticFrame) ~= "function"
    then
        return false, "semantic_input_unavailable"
    end
    local router = input.Internal.RouterFor(view)
    if type(router) ~= "table" or type(router.state) ~= "table" then
        return false, "semantic_router_unavailable"
    end
    local identityPrompt = type(buildContext.pendingIdentityExchange) == "table"
    if identityPrompt then
        router.state.pendingIdentityExchange = buildContext.pendingIdentityExchange
    end
    local revision = tonumber(router.state.sequence) or 0
    local projectionContext = type(input.Internal.ShallowContext) == "function"
        and input.Internal.ShallowContext(view) or buildContext
    if identityPrompt then
        projectionContext.pendingIdentityExchange = buildContext.pendingIdentityExchange
    end
    local projection = Suggestions.Build({
        sequence = revision,
        accepted = true,
        ir = {},
        decision = {},
    }, projectionContext, {})
    local wanted = {}
    for _, id in ipairs(offerIDs) do wanted[id] = true end
    local rows = rowsForProjection(projection, wanted, eventRef, identityPrompt)
    if #rows == 0 then return false, "tactical_offers_unavailable" end

    view.semanticSuggestions = projection
    local ttlMs = math.max(1000, tonumber(ambient.ttlMs) or 8000)
    hide("replaced")
    Surface.active = {
        eventRef = eventRef,
        npcID = npcID,
        eventType = receive.eventType,
        presentationClass = promptClass,
        promptKind = promptKind,
        responsePlanID = ambient.responsePlanID,
        realizationID = ambient.realizationID,
        offerIDs = offerIDs,
        rows = rows,
        view = view,
        receivedAt = now(),
        expiresAt = now() + ttlMs,
        uiVisible = false,
    }
    if conversationOpen(npcID) then
        if identityPrompt then
            local conv = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.instance or nil
            if conv and input and input.Internal and type(input.Internal.RouterFor) == "function" then
                local openRouter = input.Internal.RouterFor(conv)
                if type(openRouter) == "table" and type(openRouter.state) == "table" then
                    openRouter.state.pendingIdentityExchange = buildContext.pendingIdentityExchange
                end
            end
        end
        return true, "conversation_owns_prompt"
    end
    show()
    return true, "combat_surface_shown"
end

function Surface.Submit(candidateID)
    local active = Surface.active
    if not active then return false, "tactical_prompt_inactive" end
    if now() >= (tonumber(active.expiresAt) or 0) then
        Surface.Clear("tactical_prompt_expired")
        return false, "tactical_prompt_expired"
    end
    if conversationOpen(active.npcID) then
        hide("conversation_owns_prompt")
        return false, "conversation_owns_prompt"
    end
    local row
    for _, candidate in ipairs(active.rows or {}) do
        if tostring(candidate.id) == tostring(candidateID) then
            row = candidate
            break
        end
    end
    if not row or row.enabled == false then
        return false, "tactical_choice_unavailable"
    end
    row.enabled = false
    local targetView = active.view
    local inlineState = PNC.Conversation and PNC.Conversation.InlineChat
        and PNC.Conversation.InlineChat.State or nil
    if active.promptKind == "affection"
        and type(inlineState) == "table"
        and type(inlineState.host) == "table"
        and tostring(inlineState.host.spec and inlineState.host.spec.npcID or "") == tostring(active.npcID)
    then
        targetView = inlineState.host
    end
    if type(targetView) == "table" and type(targetView.spec) == "table"
        and type(targetView.spec.context) == "table"
    then
        targetView.spec.context.offerEventRef = active.eventRef
    end

    -- Handle "Rain check - not right now." directly (never send as raw text to NLU -> ASK_CLARIFICATION).
    if active.promptKind == "affection"
        and (tostring(row.id or "") == "social.offer.rain_check"
            or (type(row.frame) == "table" and row.frame.intent == "REFUSE"))
    then
        if PNC.CoPresenceService
            and type(PNC.CoPresenceService.ClearPlayerAffectionOffer) == "function"
        then
            PNC.CoPresenceService.ClearPlayerAffectionOffer(active.npcID, "rain_check")
        end
        if PNC.Client and type(PNC.Client.RequestSemanticSocialInteraction) == "function"
            and PNC.Core and type(PNC.Core.IsClientOnly) == "function"
            and PNC.Core.IsClientOnly() == true
        then
            PNC.Client.RequestSemanticSocialInteraction({
                npcID = active.npcID,
                speechAct = "REFUSE",
                offerEventRef = active.eventRef,
            })
        end
        local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.Dialogue or nil
        local ack = Dialogue and type(Dialogue.Select) == "function"
            and Dialogue.Select("social.affection.cancelled", {
                actorID = active.npcID,
                cancelReason = "rain_check",
            }, nil, tostring(active.eventRef or "") .. ":rain_check") or nil
        if type(ack) ~= "string" or ack == "" then
            ack = "Alright - no pressure. Later then."
        end
        if type(targetView) == "table" and type(targetView.session) == "table"
            and type(targetView.session.queueMessage) == "function"
        then
            targetView.session:queueMessage("npc", { text = ack }, { branch = "SOCIAL_ACKNOWLEDGED", speechAct = "REFUSE" })
        end
        local outDetails = type(targetView) == "table" and targetView.session or nil
        Surface.Clear("tactical_choice_submitted")
        return true, "affection_rain_check", outDetails
    end

    local input = dialogueInput()
    local accepted, reason, details
    if active.promptKind == "affection" and type(input.Submit) == "function" then
        local utterance = tostring(row.utterance or row.label or "")
        accepted, reason, details = input.Submit(targetView, utterance)
    else
        local submitOpts = active.promptKind == "affection"
            and { transientCombatSurface = false }
            or { transientCombatSurface = true }
        accepted, reason, details = input.SubmitSemanticFrame(
            targetView,
            row.frame,
            submitOpts
        )
    end
    if accepted == true then
        if active.promptKind == "affection" and PNC.CoPresenceService
            and type(PNC.CoPresenceService.ClearPlayerAffectionOffer) == "function"
        then
            PNC.CoPresenceService.ClearPlayerAffectionOffer(active.npcID, "player_replied")
        end
        local outDetails = details
        if outDetails == nil and type(targetView) == "table" then
            outDetails = targetView.session
        end
        Surface.Clear("tactical_choice_submitted")
        return true, reason, outDetails
    end
    row.enabled = true
    if tostring(reason or "") == "suggestion_stale"
        or tostring(reason or "") == "encounter_prompt_stale"
    then
        Surface.Clear(reason)
    end
    return false, reason
end

function Surface.ApplyAuthorityState(args)
    args = type(args) == "table" and args or {}
    local active = Surface.active
    if not active then return false, "tactical_prompt_inactive" end
    if tostring(args.eventRef or "") ~= tostring(active.eventRef) then
        return false, "different_encounter"
    end
    if args.active ~= true
        or tostring(args.intent or "undecided") ~= "undecided"
    then
        Surface.Clear(args.reason or "authority_resolved")
        return true, "tactical_prompt_cleared"
    end
    return true, "authority_still_undecided"
end

function Surface.OnTick()
    local active = Surface.active
    if not active then return false end
    if now() >= (tonumber(active.expiresAt) or 0) then
        Surface.Clear("tactical_prompt_expired")
        return false
    end
    if conversationOpen(active.npcID) then
        if active.uiVisible then hide("conversation_owns_prompt") end
        return true
    end
    if not active.uiVisible then
        show()
    elseif Surface.UIAdapter
        and type(Surface.UIAdapter.Sync) == "function"
    then
        pcall(Surface.UIAdapter.Sync, active)
    end
    return true
end

function Surface.Clear(reason)
    hide(reason or "cleared")
    Surface.active = nil
    return true
end

function Surface.Snapshot()
    local active = Surface.active
    if not active then return nil end
    local rows = {}
    for index, row in ipairs(active.rows or {}) do
        rows[index] = {
            id = row.id,
            label = row.label,
            enabled = row.enabled ~= false,
        }
    end
    return {
        eventRef = active.eventRef,
        npcID = active.npcID,
        presentationClass = active.presentationClass,
        promptKind = active.promptKind or "tactical",
        responsePlanID = active.responsePlanID,
        realizationID = active.realizationID,
        offerIDs = boundedList(active.offerIDs, 8),
        rows = rows,
        receivedAt = active.receivedAt,
        expiresAt = active.expiresAt,
        uiVisible = active.uiVisible == true,
    }
end

function Surface.SetUIAdapter(adapter)
    Surface.UIAdapter = type(adapter) == "table" and adapter or nil
    if Surface.active then
        if conversationOpen(Surface.active.npcID) then
            hide("conversation_owns_prompt")
        else
            show()
        end
    end
    return Surface.UIAdapter ~= nil
end

function Surface.SetClock(callback)
    Surface.Clock = type(callback) == "function" and callback or nil
end

function Surface.SetConversationProbe(callback)
    Surface.ConversationProbe = type(callback) == "function" and callback or nil
end

function Surface.ResetRuntime()
    Surface.Clear("runtime_reset")
    Surface.Clock = nil
    Surface.ConversationProbe = nil
end

if Surface._tickInstalled ~= true then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
            or (ok and type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pnc.combat_response_surface", function() Surface.OnTick() end, {
            priority = 64,
            isActive = function() return Surface.active ~= nil end,
        })
        Surface._tickInstalled = true
    end
end

return Surface
