-- Suggestion-build ranking, groups, and final bounded projection.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Suggestions = PNC.ConvoEngine.DialogueSuggestions
local Internal = Suggestions.Internal
local ChoiceRanking = Internal.ChoiceRanking
local appendCampSiteCapabilityRows = Internal.appendCampSiteCapabilityRows
local isCompanionOrderAction = Internal.isCompanionOrderAction
local buildGroups = Internal.buildGroups
local ActorConversationContext = Internal.ActorConversationContext
local HubPresentation = require
    "PNC/ConvoEngine/Dialogue/Suggestions_HubPresentation"

local function applyGrievanceRepairFiltering(candidates, context, state)
    local tr = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    if not tr then
        local okT, modT = pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
        if okT and type(modT) == "table" then tr = modT end
    end
    if not (tr and type(tr.HasUnresolvedGrievance) == "function"
        and tr.HasUnresolvedGrievance(context))
    then
        return candidates
    end
    local filtered = {}
    local seenIDs = {}
    local repairRows = type(tr.BuildGrievanceRepairChoices) == "function"
        and tr.BuildGrievanceRepairChoices(context) or {}
    local rev = type(state) == "table" and (tonumber(state.revision) or 0) or 0
    for i = 1, #repairRows do
        local r = repairRows[i]
        if type(r) == "table" then
            local rid = tostring(r.id or ("repair_" .. i))
            local sf = type(r.semanticFrame) == "table" and r.semanticFrame or {
                intent = r.intent or "APOLOGIZE",
                speechAct = r.speechAct or r.intent or "APOLOGIZE",
                action = type(r.action) == "string" and r.action or nil,
                topic = r.topic,
                subject = r.subject or "CONFLICT_REPAIR",
            }
            local utt = r.utterance or r.label
            local frame = type(Suggestions.BuildShortcutFrame) == "function" and Suggestions.BuildShortcutFrame({
                candidateID = rid,
                intent = sf.intent or "APOLOGIZE",
                speechAct = sf.speechAct or sf.intent or "APOLOGIZE",
                topic = sf.topic,
                subject = sf.subject or "CONFLICT_REPAIR",
                utterance = utt,
                labelFallback = r.label,
                extensions = {
                    topic = sf.topic,
                    action = sf.action,
                    semanticFrame = sf,
                },
            }, rev) or nil
            seenIDs[rid] = true
            filtered[#filtered + 1] = {
                id = rid,
                candidateID = rid,
                kind = "repair",
                band = "urgent",
                salience = tonumber(r.salience) or 98,
                priority = 100 - i,
                enabled = true,
                frame = frame,
                semanticFrame = sf,
                display = {
                    label = r.label,
                    labelFallback = r.label,
                    utterance = utt,
                    utteranceFallback = utt,
                    kind = "repair",
                },
                variant = r.variant or "warning",
                semanticKey = r.semanticKey,
                source = "Core.GrievanceRepair",
            }
        end
    end
    for i = 1, #(candidates or {}) do
        local c = candidates[i]
        if type(c) == "table" then
            local cid = tostring(c.id or c.candidateID or "")
            local disp = type(c.display) == "table" and c.display or {}
            local probe = {
                id = cid,
                label = disp.label or disp.labelFallback or c.label or c.text,
                text = disp.utterance or disp.utteranceFallback or c.text,
                band = c.band,
                isFarewell = c.isFarewell == true,
                semanticKey = c.semanticKey,
            }
            local isCheerful = type(tr.IsCheerfulChitchatRow) == "function"
                and tr.IsCheerfulChitchatRow(probe)
            if not isCheerful and not seenIDs[cid] then
                filtered[#filtered + 1] = c
            end
        end
    end
    return filtered
end

function Internal.FinalizeSuggestionBuild(state)
    -- Filter only the currently visible What's Up avenue rows. This happens
    -- before ranking and grouping so counts, ordering, and native/harness
    -- choice surfaces all agree while semantic input remains unrestricted.
    local visibleCandidates =
        HubPresentation.FilterCandidates(
            state.candidates,
            state.context,
            state.activeHubID
        )
    visibleCandidates = applyGrievanceRepairFiltering(visibleCandidates, state.context, state)
    state.candidates = visibleCandidates

    local ranking, orderedCandidates = ChoiceRanking.Apply(
        state.candidates,
        state.capabilities,
        state.context,
        state.currentTopic
    )
    local candidates = orderedCandidates
    local groups, currentGroupID, rootGroupID = buildGroups(
        candidates,
        state.capabilities,
        state.currentTopic,
        state.revision,
        state.context
    )
    local dynamicCampCapabilities = {}
    appendCampSiteCapabilityRows(
        dynamicCampCapabilities,
        state.revision,
        state.context,
        state.ir
    )
    local campGroup
    for _, group in ipairs(groups or {}) do
        if group.id == Suggestions.COMPANION_CAMP_GROUP_ID then
            campGroup = group
            break
        end
    end
    if campGroup then
        for _, capability in ipairs(dynamicCampCapabilities) do
            -- Keep dynamic destinations in the camp group and in the
            -- authoritative capability projection, but add them after
            -- ranking so they can never leak onto the landing surface.
            state.capabilities[#state.capabilities + 1] = capability
            campGroup.capabilities[#campGroup.capabilities + 1] = capability
            campGroup.count = campGroup.count + 1
        end
    end
    if isCompanionOrderAction(state.currentAction) then
        for _, group in ipairs(groups or {}) do
            if group.id == Suggestions.COMPANION_ORDERS_GROUP_ID then
                currentGroupID = group.id
                break
            end
        end
    end

    return {
        schemaVersion = Suggestions.VERSION,
        kind = "semantic_dialogue_suggestions",
        activeHub = state.activeHubID and {
            id = state.activeHubID,
            route = "semantic_hub",
        } or nil,
        revision = state.revision,
        turnID = state.turnID,
        candidates = candidates,
        sources = {
            state.typedSource,
            state.planSource,
            state.flowSource,
            state.capabilitySource,
        },
        activeFlow = state.flowActive and {
            flowID = state.flow.flowId,
            nodeID = state.flow.toNodeId or state.flow.nodeId,
            revision = state.revision,
            responsePoolID = state.flow.responsePool,
        } or nil,
        permittedCapabilities = state.capabilities,
        groups = groups,
        currentTopic = state.currentTopic,
        currentGroupID = currentGroupID,
        rootGroupID = rootGroupID,
        allowBack = true,
        predicateTrace = state.predicateTrace,
        trace = state.trace,
        privacy = {
            playerVisible = true,
            privateFieldsInspected = false,
            unknownFieldsExposed = false,
        },
        choiceRegistry = Internal.ChoiceRegistry.Snapshot(),
        actorConversationContext = ActorConversationContext.PublicView(
            state.actorConversationContext
        ),
        ranking = ranking,
    }
end

return Suggestions
