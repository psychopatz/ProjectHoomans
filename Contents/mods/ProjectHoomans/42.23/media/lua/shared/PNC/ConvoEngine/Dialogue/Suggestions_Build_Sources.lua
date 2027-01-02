-- Suggestion-build candidate sources and topic projections.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Suggestions = PNC.ConvoEngine.DialogueSuggestions
local Internal = Suggestions.Internal
local Predicates = Internal.Predicates
local ChoiceRegistry = Internal.ChoiceRegistry
local normalized = Internal.normalized
local canonicalTopic = Internal.canonicalTopic
local topicFromIR = Internal.topicFromIR
local sourceRecord = Internal.sourceRecord
local definitionFor = Internal.definitionFor
local definitionForSubject = Internal.definitionForSubject
local topicMatches = Internal.topicMatches
local isActiveHubDefinition = Internal.isActiveHubDefinition
local isActiveHubCandidate = Internal.isActiveHubCandidate
local isCompanionOrderAction = Internal.isCompanionOrderAction
local capabilityRows = Internal.capabilityRows
local appendCompanionOrderNavigation = Internal.appendCompanionOrderNavigation
local appendCompanionCampNavigation = Internal.appendCompanionCampNavigation
local appendBranchOffers = Internal.appendBranchOffers
local appendConversationRootChoices = Internal.appendConversationRootChoices
local appendLandingShortcuts = Internal.appendLandingShortcuts
local appendTrace = Internal.appendTrace
local addProviderCandidate = Internal.addProviderCandidate
local addCandidate = Internal.addCandidate
local StaticIdentity = require "PNC/ConvoEngine/Suggestions/StaticProvider_Identity"
local DEFINITIONS = Internal.DEFINITIONS
local offersFromPlan = Internal.offersFromPlan
local offersFromMessages = Internal.offersFromMessages
local offersFromLifecycle = Internal.offersFromLifecycle

function Internal.CollectSuggestionBuildSources(state)
    local result = state.result
    local context = state.context
    local ir = state.ir
    local candidates = state.candidates
    local seen = state.seen
    local trace = state.trace
    local revision = state.revision
    local activeHubID = state.activeHubID
    local currentAction = state.currentAction
    local pendingIdentity = state.pendingIdentity

    local capabilities, capabilitySource, predicateTrace = capabilityRows(
        revision, currentAction, context, ir
    )
    state.capabilities = capabilities
    state.capabilitySource = capabilitySource
    state.predicateTrace = predicateTrace

    -- Keep the production landing choices in the projection even while a
    -- child topic/flow is active. They stay out of the selected child group,
    -- but this lets the shared Back frame return to a real landing surface.
    appendConversationRootChoices(
        candidates, seen, context, revision, predicateTrace
    )
    appendLandingShortcuts(
        candidates, seen, revision, predicateTrace
    )
    appendCompanionOrderNavigation(
        candidates, seen, context, revision, predicateTrace
    )
    appendCompanionCampNavigation(
        candidates, seen, context, revision, predicateTrace
    )

    -- Surface clickable follow-up chip for an active PsychopatzConvoHooks prompt
    -- (e.g. spatial threat, milestone, strain, or living memory hook opened by What's up?).
    local activeHook = type(context) == "table" and context.activeConvoHook or nil
    if type(activeHook) == "table" then
        local hooksMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.ConvoHooks or nil
        if hooksMod and type(hooksMod.BuildFollowUpChoice) == "function" then
            local hookChip = hooksMod.BuildFollowUpChoice({ activeHook })
            if type(hookChip) == "table" and hookChip.id and not seen[hookChip.id] then
                local hookGroup = (activeHubID == "whats_up") and "semantic_hub.whats_up"
                    or Suggestions.ROOT_GROUP_ID
                local hookUtt = tostring(hookChip.utterance or hookChip.label or "")
                local hookFrame = type(Suggestions.BuildShortcutFrame) == "function"
                    and Suggestions.BuildShortcutFrame({
                        candidateID = hookChip.id,
                        topic = "convo_hook",
                        intent = "QUESTION",
                        speechAct = "QUESTION",
                        subject = "CONVO_HOOK_FOLLOWUP",
                        labelFallback = tostring(hookChip.label or hookUtt),
                        utterance = hookUtt,
                        extensions = {
                            route = "convo_hook_followup",
                            hookID = activeHook.id,
                        },
                    }, revision) or nil
                if hookFrame then
                    local hookCand = {
                        id = hookChip.id,
                        topic = "convo_hook",
                        groupID = hookGroup,
                        rank = 5,
                        frame = hookFrame,
                        enabled = true,
                        display = {
                            label = tostring(hookChip.label or hookUtt),
                            labelFallback = tostring(hookChip.label or hookUtt),
                            utterance = hookUtt,
                            utteranceFallback = hookUtt,
                        },
                        visibility = "player",
                        eligibility = {
                            status = "allowed",
                            allowed = true,
                            reason = "active_convo_hook",
                        },
                    }
                    candidates[#candidates + 1] = hookCand
                    seen[hookChip.id] = hookCand
                end
            end
        end
    end

    local depShortcuts = PNC.ConvoEngine and PNC.ConvoEngine.DepartureShortcuts or nil
    if not depShortcuts then
        local okDS, modDS = pcall(require, "PNC/ConvoEngine/Topics/PNC_ConvoDepartureShortcuts")
        if okDS and type(modDS) == "table" then depShortcuts = modDS end
    end
    if depShortcuts and type(depShortcuts.AppendCandidates) == "function" then
        depShortcuts.AppendCandidates(candidates, seen, context, activeHubID, revision, Suggestions)
    end

    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.BuildPlayerNeedRequestChoices) == "function" and context then
        local pKey = context.playerKey or context.speakerKey or context.player
        local npcId = context.npcID or context.npcId or (context.npc and context.npc.id)
        local needChoices = pKey and beats.BuildPlayerNeedRequestChoices(pKey, npcId) or nil
        if type(needChoices) == "table" then
            for _, choice in ipairs(needChoices) do
                if addCandidate then
                    addCandidate(candidates, seen, choice)
                else
                    candidates[#candidates + 1] = choice
                end
            end
        end
    end

    local decision = type(result.decision) == "table"
        and result.decision or {}
    local flow = type(decision.flow) == "table" and decision.flow or {}
    local flowActive = flow.flowId ~= nil
        and (flow.committed == true or flow.matched == true)
    state.decision = decision
    state.flow = flow
    state.flowActive = flowActive
    if flowActive then
        appendBranchOffers(
            candidates,
            seen,
            flow.branchOffers,
            "active_flow",
            revision,
            context,
            ir,
            predicateTrace,
            {
                kind = "active_flow",
                flowID = flow.flowId,
                nodeID = flow.toNodeId or flow.nodeId,
            }
        )
    end

    local response = type(decision.response) == "table"
        and decision.response or {}
    state.response = response
    -- An NPC event beat is the durable authority for its follow-up window.
    -- Project it before the transient response payload so identical offer
    -- IDs cannot be claimed by a rendered/transient plan origin.
    appendBranchOffers(
        candidates,
        seen,
        offersFromLifecycle(context),
        "npc_event_response_plan",
        revision,
        context,
        ir,
        predicateTrace
    )
    -- When a mutual identity exchange is pending, StaticProvider_Identity is
    -- the single authoritative source for the identity-exchange choices
    -- (matching traders and neutrals). Skip transient plan/offer-realizer rows
    -- here so they cannot duplicate or shadow the canonical identity choices.
    if not pendingIdentity then
        appendBranchOffers(
            candidates,
            seen,
            offersFromPlan(context.sceneResponsePlan),
            "npc_response_plan",
            revision,
            context,
            ir,
            predicateTrace
        )
        appendBranchOffers(
            candidates,
            seen,
            offersFromPlan(response.plan),
            "npc_response_plan",
            revision,
            context,
            ir,
            predicateTrace
        )

        local offerRealizer = PNC.ConvoEngine and PNC.ConvoEngine.OfferRealizer or nil
        local activePoolID = response.poolID or response.responsePool
            or (type(flow) == "table" and flow.responsePool) or nil
        if activePoolID and offerRealizer and type(offerRealizer.BuildForPool) == "function" then
            local realized = offerRealizer.BuildForPool(activePoolID, context, context, { maxOffers = 4 })
            if type(realized) == "table" and #realized > 0 then
                local mapped = {}
                for i = 1, #realized do
                    local ro = realized[i]
                    mapped[#mapped + 1] = {
                        id = ro.id,
                        label = ro.label,
                        utterance = ro.say,
                        intent = ro.intent,
                        subject = ro.subject,
                    }
                end
                appendBranchOffers(
                    candidates,
                    seen,
                    mapped,
                    "convo_dsl_blueprint",
                    revision,
                    context,
                    ir,
                    predicateTrace,
                    { kind = "convo_dsl_blueprint", poolID = activePoolID }
                )
            end
        end
        appendBranchOffers(
            candidates,
            seen,
            offersFromMessages(state.messages),
            "npc_response_plan",
            revision,
            context,
            ir,
            predicateTrace
        )
    end

    -- All optional/domain providers use the generic registry lane. The
    -- registry filters raw definitions, so providers remain outside this
    -- orchestration spoke and retain their authoritative adapters.
    local providerTopic = topicFromIR(ir, nil)
        or canonicalTopic(context.currentTopic)
    -- Providers consume an enriched, disposable projection.  The ordinary
    -- context table remains untouched, and generated affordances receive only
    -- already-selected semantic/discourse/interaction state rather than raw
    -- text parsing authority.
    local providerContext = {}
    for key, value in pairs(context) do providerContext[key] = value end
    providerContext.dialogueResult = result
    providerContext.dialogueIR = ir
    providerContext.dialogueDecision = decision
    providerContext.interactionPlan = decision.interactionPlan
    providerContext.discourseFrame = type(ir.extensions) == "table"
        and ir.extensions.discourseFrame or nil
    local currentContextTopic = tostring(context.currentTopic or "")
    if providerTopic ~= nil
        and currentContextTopic ~= tostring(providerTopic)
    then
        providerContext.currentTopic = providerTopic
    end
    if activeHubID ~= nil then
        providerContext.activeHubID = activeHubID
    end
    if providerContext.revision == nil and revision ~= nil then
        providerContext.revision = revision
    end
    local providerCandidates = ChoiceRegistry.Collect(
        providerContext, Suggestions.MAX_CANDIDATES
    )
    for _, candidate in ipairs(providerCandidates or {}) do
        if isActiveHubCandidate(candidate, activeHubID) then
            appendTrace(
                trace, "semantic_hub", "consumed", "hub_already_active",
                #candidates
            )
        else
            addProviderCandidate(candidates, seen, candidate, revision)
        end
    end
    if activeHubID ~= nil then
        appendTrace(
            trace, "semantic_hub", "active", "reviewed_hub_activation",
            #candidates
        )
    end

    local subject = normalized(ir.subject)
    local typedTopic = topicFromIR(ir, nil)
    local currentTopic = typedTopic or canonicalTopic(context.currentTopic)
    local typedReason = subject ~= "" and "interpreted_frame" or "no_subject"
    local typedSource = sourceRecord("typed_input", revision, typedReason)
    local typedEligible = result.accepted == true
        and subject ~= ""
        and ir.kind ~= "semantic_click_frame"
    local staticProvider = Internal.StaticProvider
    local staticDefinitions = staticProvider
        and type(staticProvider.GetDefinitions) == "function"
        and staticProvider.GetDefinitions(context)
        or DEFINITIONS
    local isIdentityAlreadyKnown = StaticIdentity.identityKnown(context) == true
    local function blockedKnownIdentity(definition)
        return isIdentityAlreadyKnown
            and type(definition) == "table"
            and definition.id == "question.identity"
    end

    if typedEligible and currentTopic then
        if subject == "WELLBEING" then
            addCandidate(
                candidates, seen, definitionFor("question.wellbeing_detail"),
                "typed_input", revision, "wellbeing_follow_up"
            )
        end
        for _, definition in ipairs(staticDefinitions) do
            if topicMatches(definition, currentTopic)
                and definition.hubOnly ~= true
                and not (pendingIdentity and subject == "IDENTITY")
                and not blockedKnownIdentity(definition)
            then
                if isActiveHubDefinition(definition, activeHubID) then
                    appendTrace(
                        trace, "typed_input", "consumed",
                        "semantic_hub_already_active", #candidates
                    )
                else
                    addCandidate(
                        candidates, seen, definition,
                        "typed_input", revision, "topic_branch"
                    )
                end
            end
        end
        appendTrace(trace, "typed_input", "allowed", typedReason, #candidates)
    else
        appendTrace(trace, "typed_input", "skipped", typedReason, #candidates)
    end

    local topic = Internal.responseTopic(result, state.messages)
    local responseTopicID = canonicalTopic(topic)
    if not typedTopic then currentTopic = responseTopicID or currentTopic end
    local planSource = sourceRecord(
        "npc_response_plan", revision,
        topic and "known_safe_topic" or "topic_unknown"
    )
    if topic then
        local followUp = topic == "WELLBEING"
        local definition = definitionForSubject(topic, followUp)
        if not (pendingIdentity and normalized(topic) == "IDENTITY")
            and not blockedKnownIdentity(definition)
        then
            addCandidate(
                candidates, seen, definition,
                "npc_response_plan", revision, "response_plan_topic"
            )
            appendTrace(
                trace, "npc_response_plan", "allowed", topic, #candidates
            )
        else
            appendTrace(
                trace,
                "npc_response_plan",
                "consumed",
                "identity_exchange_choices_active",
                #candidates
            )
        end
    else
        appendTrace(trace, "npc_response_plan", "skipped", "topic_unknown", #candidates)
    end

    local flowSource = sourceRecord(
        "active_flow", revision,
        flowActive and "active_flow" or "no_active_flow"
    )
    local flowTopic = Internal.responseTopic({ decision = { flow = flow } })
    if flowActive and flowTopic then
        local flowDef = definitionForSubject(flowTopic, false)
        if not (pendingIdentity and normalized(flowTopic) == "IDENTITY")
            and not blockedKnownIdentity(flowDef)
        then
            addCandidate(
                candidates, seen, flowDef,
                "active_flow", revision, "active_flow_response_pool"
            )
            appendTrace(
                trace, "active_flow", "allowed", "active_flow", #candidates
            )
        else
            appendTrace(
                trace,
                "active_flow",
                "consumed",
                "identity_exchange_choices_active",
                #candidates
            )
        end
    else
        appendTrace(
            trace, "active_flow", "skipped",
            flow.flowId and "flow_topic_unknown" or "no_active_flow",
            #candidates
        )
    end

    if #capabilities > 0 then
        appendTrace(
            trace, "permitted_capability", "allowed",
            "registered_dispatchable", #candidates
        )
    else
        appendTrace(
            trace, "permitted_capability", "skipped",
            "none_registered", #candidates
        )
    end

    state.currentTopic = currentTopic
    state.typedSource = typedSource
    state.planSource = planSource
    state.flowSource = flowSource
    return state
end

return Suggestions
