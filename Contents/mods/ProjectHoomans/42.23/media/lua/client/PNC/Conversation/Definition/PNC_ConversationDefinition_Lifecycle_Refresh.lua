PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
-- Active-view refresh callbacks for asynchronous conversation receipts.

local Conversation = PNC.Conversation
local Relationship = Conversation.Relationship
local Composer = Conversation.Composer
local Registry = PsychopatzCore.Conversation.Registry

local Internal = Conversation.DefinitionLifecycleInternal
    or {}
Conversation.DefinitionLifecycleInternal = Internal

local function refreshForNPC(npcID)
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local host = (conv and type(conv.GetActiveHost) == "function"
        and conv.GetActiveHost(npcID))
        or (conv and conv.instance or nil)
    if not host then return false end
    local spec = host.spec
    if tostring(npcID or "") ~= tostring(spec and spec.npcID) then
        return false
    end
    local context = spec and spec.context or {}
    if not context.entry then return false end
    -- Headless Semantic Lab sessions provide the same live session contract
    -- but intentionally omit the native UI definition builder. The receipt
    -- still records the authoritative disclosure and knowledge snapshot;
    -- refreshing a missing UI definition must not turn that receipt into a
    -- client error.
    if type(Conversation.BuildDefinition) ~= "function" then return false end
    local updated = Conversation.BuildDefinition(
        context.entry, context.player, context.conversationTimeID
    )
    local updatedContext = updated.context or {}
    for _, key in ipairs({
        "conversationLifecycleState",
        "pendingConversationRequest",
        "pendingConversationAutoChoice",
        "pendingDepartureWarning",
        "activeConversationBlockID",
        "lastConversationError",
        "semanticSuggestionGroupID",
    }) do
        if context[key] ~= nil then updatedContext[key] = context[key] end
    end
    if context.pendingDepartureWarning == true
        and type(updatedContext.conversationBlockContext) == "table"
    then
        updatedContext.conversationBlockContext.pendingDepartureWarning = true
        updated.nodes.menu = Composer.BuildMenuNode(
            updatedContext.conversationBlockContext,
            updatedContext.conversationBlockContext.conversationMenuOptions
        )
    end
    updated.context = updatedContext
    updated.lifecycle = spec.lifecycle or updated.lifecycle
    updated.surface = spec.surface or updated.surface
    updated.surfaceProfile = spec.surfaceProfile or updated.surfaceProfile
    updated.mode = spec.mode or updated.mode
    if spec.groupActorIDs then updated.groupActorIDs = spec.groupActorIDs end
    for _, inlineKey in ipairs({
        "inlineWidth", "inlineHeight", "quickReplyLayout", "maxTranscriptLines",
        "draggable", "inlineTitle", "onInlineSubmit", "getInlineState",
        "resolveText", "maxInputLength", "tooltipKey", "sendKey", "sendTitle",
        "modeButtons", "initialMode", "onModeChanged", "onModeCommitted",
        "onVisualRefresh", "onNativeControlState", "toggleButton",
        "initialToggleValue", "onToggleChanged", "maxInputLines",
        "maxInputHeight", "onInlineCloseButton", "onInlineClose",
        "onPrevTarget", "onNextTarget", "skipInlineTick", "onInlineQuickReply",
        "existingHost",
    }) do
        if spec[inlineKey] ~= nil then updated[inlineKey] = spec[inlineKey] end
    end
    local activeBlockID = context.activeConversationBlockID
    local activeBlock = activeBlockID and Registry.GetBlock(activeBlockID) or nil
    if activeBlock then
        Composer.AttachBlock(
            updated,
            activeBlock,
            updatedContext.conversationBlockContext
        )
    end
    local refreshed = false
    if type(host.refreshSpec) == "function" then
        refreshed = host:refreshSpec(updated) == true
    elseif type(host.refreshConversationSpec) == "function" then
        refreshed = host:refreshConversationSpec(updated) == true
    end
    if not refreshed then
        return false
    end
    local view = host.view or host
    local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
    local internal = input and input.Internal or nil
    if internal and type(internal.RefreshRootSuggestions) == "function" then
        internal.RefreshRootSuggestions(view)
    end
    local extParts = (view and view.extensionParts) or host.extensionParts
    -- Core refreshes the session and portrait, while extension parts are
    -- owned by this integration. Keep the live relationship graph in sync
    -- when its authoritative presentation arrives after the window opened.
    for _, extension in ipairs(updated.extensionParts or {}) do
        local part = extParts and extParts[extension.partID] or nil
        if part and extension.partID == "relationship"
            and part.setRelationship
        then
            part:setRelationship(extension.relationship)
        end
    end
    return true
end

Internal.RefreshForNPC = refreshForNPC

-- Relationship receipt is composed before this definition. Register the
-- narrow active-view refresh callback so receipt does not call back into the
-- whole Conversation definition module.
if type(Relationship.SetConversationRefreshHandler) == "function" then
    Relationship.SetConversationRefreshHandler(refreshForNPC)
end

function Conversation.ReceiveKnowledgeSnapshot(snapshot)
    return snapshot and refreshForNPC(snapshot.npcID) or false
end

function Conversation.ReceiveIdentityPresentation(presentation)
    return presentation and refreshForNPC(presentation.npcID) or false
end
