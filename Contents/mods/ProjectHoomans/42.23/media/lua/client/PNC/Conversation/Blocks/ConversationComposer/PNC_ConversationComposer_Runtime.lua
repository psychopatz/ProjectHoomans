local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
require "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
local DialogueSession = require "PNC/ConvoEngine/Dialogue/Session"
pcall(require, "PNC/Dialogue/Social/membership_and_actions")

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Composer = Conversation.Composer or {}
Conversation.Composer = Composer
Composer.Internal = Composer.Internal or {}
local Internal = Composer.Internal
local Registry = PsychopatzCore.Conversation.Registry
local Selector = Conversation.Selector
local Rules = Conversation.Rules
local Loader = PsychopatzCore.Conversation.TextCatalog
local Diary = Conversation.Diary
Composer.requestSerial = tonumber(Composer.requestSerial) or 0
Composer.localRequests = Composer.localRequests or {}

local function buildComposerDialogueContext(context, extra)
    local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    if not SocialBonds then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
        if ok and type(loaded) == "table" then SocialBonds = loaded end
    end
    context = type(context) == "table" and context or {}
    extra = type(extra) == "table" and extra or {}
    local rel = type(context.relationship) == "table" and context.relationship or {}
    local entry = type(context.entry) == "table" and context.entry or {}
    local record = type(context.npcRecord) == "table" and context.npcRecord or {}
    local authority = type(context.actorAuthority) == "table" and context.actorAuthority or {}
    local isColonist = authority.eligible == true or record.recruited == true or entry.recruited == true
        or (type(context.audiences) == "table" and context.audiences.member == true)
    local isCompanion = authority.companion == true or isColonist
    local role = extra.role
        or (context.talkStartProjection and context.talkStartProjection.targetType)
        or context.npcType
        or (context.audiences and context.audiences.hostile and "bandit")
        or (isColonist and "colonist")
        or record.role or record.archetypeID
    local spec = {
        actorID = context.npcID or entry.id or "npc",
        actor = {
            id = context.npcID or entry.id,
            name = context.npcName or entry.displayName or record.name,
            role = role,
            traits = context.npcTraits,
            colonist = isColonist,
            isCompanion = isCompanion,
            socialStyle = context.npcPersonality and context.npcPersonality.socialStyle,
        },
        listener = {
            name = context.playerAddressName or context.playerFirstName or context.playerName,
            firstName = context.playerFirstName,
            isFemale = context.playerIsFemale,
        },
        relationship = rel,
        relationshipState = context.relationshipState or rel.state,
        bond = extra.bond or rel.bond,
        role = role,
        isColonist = isColonist,
        isCompanion = isCompanion,
        sameFaction = isColonist,
        hostile = context.playerHostile == true or (context.audiences and context.audiences.hostile == true),
        traits = context.npcTraits,
        liveState = context.npcState,
        channel = extra.channel or "in_person",
        timeOfDay = context.conversationTimeID or context.timeID,
        hour = context.hour,
        factionName = context.factionName,
        tokens = extra.tokens,
    }
    local dCtx, tokens
    if SocialBonds and type(SocialBonds.BuildDialogueContext) == "function" then
        dCtx, tokens = SocialBonds.BuildDialogueContext(spec)
    else
        dCtx, tokens = spec, extra.tokens or {}
    end
    for k, v in pairs(extra) do
        if k ~= "tokens" and k ~= "bond" and k ~= "role" and k ~= "channel" then
            dCtx[k] = v
            if type(v) == "string" or type(v) == "number" then
                tokens[k] = v
            end
        end
    end
    return dCtx, tokens
end

local function resolveDialogueLine(poolID, context, extra, salt, fallbackText)
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.Dialogue or nil
    if not Dialogue then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        if ok and type(loaded) == "table" then Dialogue = loaded end
    end
    local dCtx, tokens = buildComposerDialogueContext(context, extra)
    local line = nil
    if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool(poolID) then
        line = Dialogue.Select(poolID, dCtx, tokens, salt or (tostring(dCtx.actorID) .. ":" .. tostring(poolID)))
    end
    if type(line) ~= "string" or line == "" then
        line = tostring(fallbackText or "")
    end
    return { text = line, fallback = line }
end
local function activeView(npcID)
    local semantic = DialogueSession.GetActiveView()
    if semantic and tostring(semantic.spec and semantic.spec.npcID or "")
        == tostring(npcID or "")
    then
        return semantic
    end
    local group = semantic and semantic.groupConversation or nil
    if group and type(group.ViewFor) == "function" then
        local memberView = group:ViewFor(npcID)
        if memberView then return memberView end
    end
    local view = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.instance or nil
    if view and tostring(view.spec and view.spec.npcID or "")
        == tostring(npcID or "")
    then return view end
    return nil
end
local function payload(source, key, args)
    return Loader.Payload(source, key, args)
end

local function dialoguePayload(source, key, context, args)
    local merged = {}
    for name, value in pairs(context and context.textArgs or {}) do
        merged[name] = value
    end
    for name, value in pairs(type(args) == "table" and args or {}) do
        merged[name] = value
    end
    return payload(source, key, merged)
end

local function portraitAnimationForReaction(reaction)
    if tostring(reaction or "") == "declined" then
        return "reaction.thumbsdown"
    end
    return nil
end

local function resolvedDialogue(value)
    if not value then return nil end
    local text = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Text or nil
    return text and text.Resolve and text.Resolve(value) or tostring(value)
end

local function appendDiary(npcID, entry)
    if Diary and Diary.Append then
        return Diary.Append(npcID, entry)
    end
    return false
end

local function receiveRelationshipAfter(npcID, after, delta, metadata)
    if type(after) ~= "table" then return false end
    local summary = {
        npcID = npcID,
        exists = true,
        approval = after.approval,
        respect = after.respect,
        familiarity = after.familiarity,
        state = after.state,
        previousState = after.previousState,
        revision = after.revision,
    }
    local relationship = Conversation.Relationship
    if relationship and relationship.ReceivePresentation then
        relationship.ReceivePresentation(summary, delta, metadata)
    end
    local view = activeView(npcID)
    local context = view and view.spec and view.spec.context
        and view.spec.context.conversationBlockContext or nil
    if context then
        context.relationship = summary
        context.relationshipState = summary.state
    end
    return true
end

local function ensureBlockText(block)
    return Loader.EnsureSource(
        block.textSource,
        Registry.CollectTextKeys(block)
    )
end

local function conversationDebugEnabled()
    return PNC.Client and PNC.Client.CanUseDebug
        and PNC.Client.CanUseDebug() == true
end

local function selectedTextKey(block, nodeID, node, context)
    if node.textKey then return node.textKey end
    local values = node.textKeys or {}
    if #values == 0 then return nil end
    local seed = Selector.Seed(
        context,
        table.concat({ "node_text", block.id, nodeID }, ":")
    )
    return values[seed % #values + 1]
end

local function requestID(prefix)
    Composer.requestSerial = Composer.requestSerial + 1
    return table.concat({ prefix, Composer.requestSerial,
        getTimeInMillis and getTimeInMillis() or 0 }, ":")
end

local function lifecycleState(view)
    return view and view.spec and view.spec.context
        and view.spec.context.conversationLifecycleState or nil
end

local function ensureLease(view)
    local state = lifecycleState(view)
    if not state then return false, "conversation_not_ready" end
    -- Headless production-worker sessions carry the same authority token in
    -- their request payload, but intentionally do not create a Java-backed
    -- animation scene. Their server-shaped worker authority is the lease
    -- seam; only native views need a client-side scene renewal here.
    if view and view.headless == true then return true end
    local lifecycle = Conversation.Lifecycle
    local internal = lifecycle and lifecycle.Internal or nil
    local refreshNow = internal and internal.RefreshNow or nil
    if type(refreshNow) ~= "function" then
        return false, "conversation_lease_unavailable"
    end
    return refreshNow(view, view and view.spec, state)
end

local function sendRequest(command, payloadValue)
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    local isNetClient = role and type(role.IsClient) == "function"
        and role.IsClient() == true
        or (PC_RuntimeRole.IsClient())
    if isNetClient then
        if not sendClientCommand then return false, "transport_unavailable" end
        sendClientCommand(PNC.Const.MODULE, command, payloadValue)
        return true
    end
    local authority = Conversation.Authority
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    if authority then
        Composer.localRequests[#Composer.localRequests + 1] = {
            command = command,
            payload = payloadValue,
            player = player,
        }
        return true
    end
    return false, "authority_unavailable"
end

local function restoreCurrentChoices(view)
    local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
    local semanticInternal = input and input.Internal or nil
    if semanticInternal
        and type(semanticInternal.RefreshRootSuggestions) == "function"
    then
        local projection = semanticInternal.RefreshRootSuggestions(view)
        if projection ~= nil then return true end
    end
    local session = view and view.session
    if session and session.currentNode then
        session:setChoices(session.currentNode.choices or {})
    end
    return false
end

local function notifyFailure(view, key, reason)
    if view and view.spec and view.spec.context then
        view.spec.context.lastConversationError = tostring(reason or "unavailable")
    end
    local value = PsychopatzCore.Conversation.Text.Resolve(payload(
        nil,
        key,
        { reason = tostring(reason or "unavailable") }
    ))
    -- A rejected authoritative request is part of the conversation.  Keep it
    -- in the log as well as the transient halo so a failed recruit, stale
    -- lease, or inventory action is never indistinguishable from a blank UI.
    local session = view and view.session
    if session and session.append then
        session:append("npc", payload(
            nil,
            key,
            { reason = tostring(reason or "unavailable") }
        ))
    end
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    if player and HaloTextHelper and HaloTextHelper.addText then
        HaloTextHelper.addText(player, value)
    end
    if PNC.Core and PNC.Core.LogWarn then
        PNC.Core.LogWarn("Conversation request rejected: "
            .. tostring(reason or "unavailable"))
    end
    restoreCurrentChoices(view)
end

local function rememberCategoryUse(context, categoryID, outcomeID)
    if type(context) ~= "table" or not categoryID then return false end
    local history = PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.conversationHistory or nil
    if type(history) ~= "table" then return false end
    local npcID = tostring(context.npcID or "")
    local subject = "category:" .. tostring(categoryID)
    history[npcID] = history[npcID] or {}
    local previous = history[npcID][subject] or { useCount = 0 }
    previous.useCount = (tonumber(previous.useCount) or 0) + 1
    previous.lastUsedWorldHour = context.worldAgeHours
    previous.lastOutcomeID = outcomeID
    history[npcID][subject] = previous
    return true
end


Internal.BuildComposerDialogueContext = buildComposerDialogueContext
Internal.ResolveDialogueLine = resolveDialogueLine
Internal.ActiveView = activeView
Internal.Payload = payload
Internal.DialoguePayload = dialoguePayload
Internal.PortraitAnimationForReaction = portraitAnimationForReaction
Internal.ResolvedDialogue = resolvedDialogue
Internal.AppendDiary = appendDiary
Internal.ReceiveRelationshipAfter = receiveRelationshipAfter
Internal.EnsureBlockText = ensureBlockText
Internal.ConversationDebugEnabled = conversationDebugEnabled
Internal.SelectedTextKey = selectedTextKey
Internal.RequestID = requestID
Internal.LifecycleState = lifecycleState
Internal.EnsureLease = ensureLease
Internal.SendRequest = sendRequest
Internal.RestoreCurrentChoices = restoreCurrentChoices
Internal.NotifyFailure = notifyFailure
Internal.RememberCategoryUse = rememberCategoryUse

return Composer
