-- Build 42.20 relationship resolver for conversations.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Relationship = PNC.Conversation.Relationship or {}
PNC.Conversation.Relationship = Relationship
local presentationCache = Relationship.presentationCache or {}
Relationship.presentationCache = presentationCache

-- Kept on during development. Gameplay can disable this before opening a
-- conversation, then reveal it in a dialogue branch such as "What do you
-- think of me?" without changing the relationship data flow.
Relationship.presentationVisible = Relationship.presentationVisible ~= false

require "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship_Resolution"
require "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship_Previews"
require "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship_Snapshot"
do -- [folded from PNC_ConversationRelationship_Receipt]
-- Admit relationship snapshots and route their client-side effects.
local Relationship = PNC.Conversation.Relationship
local Snapshot = require "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship_Snapshot"
local presentationCache = Relationship.presentationCache or {}
Relationship.presentationCache = presentationCache
local conversationRefreshHandler

function Relationship.SetConversationRefreshHandler(handler)
    if handler ~= nil and type(handler) ~= "function" then
        return false, "invalid_refresh_handler"
    end
    conversationRefreshHandler = handler
    return true
end

function Relationship.ReceivePresentation(summary, delta, metadata)
    if type(summary) ~= "table" or not summary.npcID then return false end
    local npcID = tostring(summary.npcID)
    local diary = PNC.Conversation and PNC.Conversation.Diary or nil
    if diary and diary.Hydrate
        and type(summary.interactionJournal) == "table"
    then
        diary.Hydrate(
            npcID,
            summary.interactionJournal,
            summary.interactionRevision
        )
    end
    local previous = presentationCache[npcID]
    local settlementVisitChanged = not Snapshot.SameSettlementVisit(
        previous,
        summary
    )
    local ambientVisitChanged = not Snapshot.SameAmbientVisitPreview(
        previous,
        summary
    )
    local incomingRevision = tonumber(summary.revision) or 0
    local previousRevision = previous
        and (tonumber(previous.revision) or 0) or nil
    if previousRevision and incomingRevision < previousRevision then
        return true
    end
    if previous and Snapshot.Same(previous, summary) then
        return true
    end
    presentationCache[npcID] = Snapshot.Copy(summary)
    local feedback = PNC.NameplateRelationshipFeedback
    if feedback and feedback.Observe then
        metadata = type(metadata) == "table" and metadata or {}
        if metadata.source == nil then
            metadata.source = "relationship_presentation"
        end
        feedback.Observe(npcID, previous, summary, delta, metadata)
    end
    local state = PNC.Network and PNC.Network.ClientState or nil
    if state then
        state.conversationRelationships = state.conversationRelationships or {}
        state.conversationRelationships[npcID] = summary
        state.conversationRelationshipDiagnostics =
            state.conversationRelationshipDiagnostics or {}
        state.conversationRelationshipDiagnostics[npcID] = {
            identityKey = summary.identityKey,
            relationshipLookup = summary.relationshipLookup,
            socialRevision = summary.socialRevision,
            relationshipRevision = summary.revision,
            interactionRevision = summary.interactionRevision,
            identityDiagnostics = summary.identityDiagnostics,
            receivedAt = PNC.Core and PNC.Core.Now
                and PNC.Core.Now() or 0,
        }
        state.lastConversationRelationshipReceiveAt = PNC.Core
            and PNC.Core.Now and PNC.Core.Now() or 0
        if state.relationshipDebug
            and state.relationshipDebug.observer
            and tostring(state.relationshipDebug.observer.npcID
                or state.relationshipDebug.observer.id or "") == npcID
            and state.relationshipDebug.target
            and state.relationshipDebug.target.kind == "player"
        then
            state.relationshipDebug.relationship = summary
            state.relationshipDebug.generatedAt = state.lastConversationRelationshipReceiveAt
            state.lastRelationshipDebugReceiveAt = state.lastConversationRelationshipReceiveAt
        end
    end
    local view = PsychopatzCore
        and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.instance or nil
    if view and view.spec
        and tostring(view.spec.npcID or "") == npcID
    then
        local refreshed = false
        if (settlementVisitChanged or ambientVisitChanged)
            and conversationRefreshHandler
        then
            refreshed = conversationRefreshHandler(npcID, summary) == true
        end
        if not refreshed and view.extensionParts
            and view.extensionParts.relationship
            and view.extensionParts.relationship.setRelationship
        then
            view.extensionParts.relationship:setRelationship(summary)
        end
    end
    return true
end

function Relationship.ReceiveAfter(npcID, after, delta, metadata)
    if type(after) ~= "table" then return false end
    local previous = Relationship.GetPresentation(npcID)
    return Relationship.ReceivePresentation({
        npcID = npcID,
        exists = true,
        approval = after.approval,
        respect = after.respect,
        familiarity = after.familiarity,
        state = after.state,
        previousState = after.previousState,
        bond = after.bond or (previous and previous.bond),
        topAnchorType = after.topAnchorType or (previous and previous.topAnchorType),
        topAnchorTarget = after.topAnchorTarget or (previous and previous.topAnchorTarget),
        memories = after.memories or (previous and previous.memories),
        socialCircle = after.socialCircle or (previous and previous.socialCircle),
        revision = after.revision,
        interactionRevision = after.interactionRevision,
        interactionJournal = after.interactionJournal,
        identityKey = after.identityKey,
        relationshipLookup = after.relationshipLookup,
        socialRevision = after.socialRevision,
        identityDiagnostics = after.identityDiagnostics,
        recruitmentPreview = after.recruitmentPreview
            or previous and previous.recruitmentPreview,
        departurePreview = after.departurePreview
            or previous and previous.departurePreview,
        ambientVisitPreview = after.ambientVisitPreview
            or previous and previous.ambientVisitPreview,
    }, delta, metadata)
end

function Relationship.ResetPresentationCache()
    for npcID, _ in pairs(presentationCache) do
        presentationCache[npcID] = nil
    end
    local feedback = PNC.NameplateRelationshipFeedback
    if feedback and feedback.Reset then feedback.Reset() end
end

function Relationship.ReceiveDebugSnapshot(snapshot)
    local observer = snapshot and snapshot.observer or nil
    local target = snapshot and snapshot.target or nil
    local relationship = snapshot and snapshot.relationship or nil
    if not observer or not relationship
        or not target or target.kind ~= "player"
    then
        return false
    end
    local summary = PNC.RelationshipPresentation.Summarize(
        relationship,
        relationship.exists == true
    )
    summary.npcID = tostring(observer.npcID or "")
    if summary.npcID == "" then return false end
    local state = PNC.Network and PNC.Network.ClientState or nil
    if state then
        state.conversationRelationships =
            state.conversationRelationships or {}
        state.conversationRelationships[summary.npcID] = summary
    end
    return Relationship.ReceivePresentation(summary)
end

function Relationship.RequestPresentation(npcID)
    if PNC.Client and PNC.Client.RequestConversationRelationship then
        return PNC.Client.RequestConversationRelationship(npcID)
    end
    return false, "presentation_unavailable"
end
end
do -- [folded from PNC_ConversationRelationship_PanelControls]
-- Adapt conversation relationship presentation controls to the active panel.
local Relationship = PNC.Conversation.Relationship

function Relationship.SetPreviewRequirement(npcID, requirement, context)
    local view = PsychopatzCore
        and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.instance or nil
    if not view or not view.spec
        or tostring(view.spec.npcID or "") ~= tostring(npcID or "")
    then
        return false, "conversation_unavailable"
    end
    local panel = view.extensionParts
        and view.extensionParts.relationship or nil
    if not panel or not panel.setRequirement then
        return false, "relationship_panel_unavailable"
    end
    if tostring(requirement or "") == "recruit"
        and type(context) ~= "table"
    then
        local presentation = Relationship.GetPresentation(npcID)
        local preview = presentation
            and presentation.recruitmentPreview or nil
        context = preview and preview.graphContext or {}
    end
    local ok, reason = panel:setRequirement(requirement, context)
    if ok == false then return false, reason end
    return true
end

function Relationship.ClearPreviewRequirement(npcID)
    return Relationship.SetPreviewRequirement(npcID, "inspect")
end

function Relationship.IsPresentationVisible()
    return Relationship.presentationVisible ~= false
end

function Relationship.SetPresentationVisible(visible)
    Relationship.presentationVisible = visible == true
    local view = PsychopatzCore
        and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.instance or nil
    local panel = view and view.extensionParts
        and view.extensionParts.relationship or nil
    if panel and panel.setVisible then
        panel:setVisible(Relationship.IsPresentationVisible())
    end
end

function Relationship.OpenDossier(npcID)
    if PNC.CharacterWindow and PNC.CharacterWindow.OpenDossier then
        return PNC.CharacterWindow.OpenDossier(npcID)
    end
    return nil
end
end
do -- [folded from PNC_ConversationRelationship_DebugActions]
-- Route explicit relationship debug actions to client adapters.
local Relationship = PNC.Conversation.Relationship

function Relationship.ApplyDebugStanding(npcID, standingID)
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
        or not PNC.Client.SendDebug
    then
        return false, "not_authorized"
    end
    return PNC.Client.SendDebug("relationship_debug_baseline", {
        observerNPCID = tostring(npcID or ""),
        targetKind = "current_player",
        standingID = tostring(standingID or ""),
    })
end

function Relationship.TriggerDebugEvent(npcID, eventType)
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
        or not PNC.Client.SendDebug
    then
        return false, "not_authorized"
    end
    return PNC.Client.SendDebug("social_trigger_event", {
        observerNPCID = tostring(npcID or ""),
        targetKind = "current_player",
        eventType = tostring(eventType or ""),
    })
end

function Relationship.OpenLaboratory(npcID)
    if PNC.RelationshipDebugUI and PNC.RelationshipDebugUI.Open then
        return PNC.RelationshipDebugUI.Open(npcID)
    end
    return nil
end
end
return Relationship
