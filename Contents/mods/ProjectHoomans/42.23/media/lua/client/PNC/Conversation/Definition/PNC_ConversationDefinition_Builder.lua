-- Build the stable PsychopatzCore Conversation definition contract.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation

-- Definition rebuilds can be requested by identity/knowledge result handlers
-- before the full client composition root has completed. Load the existing
-- owners here as a guarded composition fallback, then capture their tables.
if type(Conversation.Time) ~= "table"
    or type(Conversation.Time.Resolve) ~= "function"
then
    pcall(require, "PNC/Conversation/PNC_ConversationTime")
end
if type(PsychopatzCore.Conversation.TextCatalog) ~= "table"
    or type(PsychopatzCore.Conversation.TextCatalog.EnsureSource) ~= "function"
then
    pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog")
end
if type(Conversation.Backgrounds) ~= "table"
    or type(Conversation.Backgrounds.Get) ~= "function"
then
    pcall(require, "PNC/Conversation/PNC_ConversationBackgrounds")
end
if type(Conversation.Relationship) ~= "table"
    or type(Conversation.Relationship.GetPresentation) ~= "function"
    or type(Conversation.Relationship.IsPresentationVisible) ~= "function"
then
    pcall(require, "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship")
end
if type(Conversation.TalkStart) ~= "table"
    or type(Conversation.TalkStart.Project) ~= "function"
then
    pcall(require, "PNC/Conversation/PNC_ConversationTalkStart")
end
if type(Conversation.Lifecycle) ~= "table"
    or type(Conversation.Lifecycle.Create) ~= "function"
then
    pcall(require, "PNC/Conversation/PNC_ConversationLifecycle")
end
if type(Conversation.Composer) ~= "table"
    or type(Conversation.Composer.BuildContext) ~= "function"
    or type(Conversation.Composer.BuildRootNode) ~= "function"
then
    pcall(require, "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer")
end
if type(PNC.NPCTypePalette) ~= "table"
    or type(PNC.NPCTypePalette.ResolveType) ~= "function"
    or type(PNC.NPCTypePalette.BuildConversationTheme) ~= "function"
then
    pcall(require, "PNC/Presentation/PNC_NPCTypePalette")
end

local Relationship = Conversation.Relationship
local Lifecycle = Conversation.Lifecycle
local Composer = Conversation.Composer
local Backgrounds = Conversation.Backgrounds
local Palette = PNC.NPCTypePalette
local Addressing = PNC.ConvoEngine.AddressResolver
local TalkStart = Conversation.TalkStart
    or require "PNC/Conversation/PNC_ConversationTalkStart"
local Context = require "PNC/Conversation/Definition/PNC_ConversationDefinition_Context"
local ExtensionParts = require "PNC/Conversation/Definition/PNC_ConversationDefinition_ExtensionParts"
local IdentityChoice = require "PNC/Conversation/Blocks/PNC_ConversationIdentityChoice"
local semanticInputWarningEmitted = false

if type(Addressing) ~= "table"
    or type(Addressing.ResolveNPCSeed) ~= "function"
then
    pcall(require, "PNC/ConvoEngine/PNC_SemanticAddressResolver")
    Addressing = PNC.ConvoEngine.AddressResolver
end

local function conversationTime()
    local time = Conversation.Time
    if type(time) == "table" and type(time.Resolve) == "function" then
        return time
    end
    pcall(require, "PNC/Conversation/PNC_ConversationTime")
    return Conversation.Time
end

local function warnSemanticInput(reason)
    if semanticInputWarningEmitted then return end
    semanticInputWarningEmitted = true
    local message = "conversation_input_unavailable reason=" .. tostring(reason)
    if PNC.Core and type(PNC.Core.LogWarn) == "function" then
        PNC.Core.LogWarn(message)
    elseif type(print) == "function" then
        print("[PNC][WARN] " .. message)
    end
end

local function semanticInputFactory()
    if type(Conversation.CreateSemanticDialogueInput) == "function" then
        return Conversation.CreateSemanticDialogueInput
    end

    -- The composition root normally installs this runtime. BuildDefinition
    -- is also called by preview/debug entry points, though, and those can
    -- arrive before the registration callback. The semantic input module is
    -- already the owner of the widget factory, so use it directly as a safe
    -- same-process fallback and then publish the canonical Conversation
    -- factory for later definitions.
    local directInput = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
    if directInput and type(directInput.CreatePart) == "function" then
        Conversation.CreateSemanticDialogueInput = function(bounds, options)
            return directInput.CreatePart(bounds, options)
        end
        return Conversation.CreateSemanticDialogueInput
    end

    -- BuildDefinition is also used by debug and preview entry points. Those
    -- callers can run before the full client composition root has completed.
    -- The Core input widget is optional in headless previews. Keep its lazy
    -- load guarded so those callers can use the base conversation input.
    require "PNC/Conversation/PNC_ConversationTime"
    require "PNC/Conversation/PNC_ConversationGroup"
    local loaded, loadError = pcall(require,
        "PNC/ConvoEngine/RuntimeFacade")
    local semanticRuntime = Conversation.Semantic
    if not loaded or not semanticRuntime
        or type(semanticRuntime.Register) ~= "function"
    then
        warnSemanticInput(loadError or "semantic_runtime_unavailable")
        return nil
    end
    local _, registrationReason = semanticRuntime.Register(
        Conversation, PNC.Conversation.Group, PNC.Conversation.Time)
    if type(Conversation.CreateSemanticDialogueInput) ~= "function" then
        warnSemanticInput(registrationReason or "factory_unavailable")
        return nil
    end
    return Conversation.CreateSemanticDialogueInput
end

local NEARBY_PARTY_EARSHOT_SQ = 14 * 14

local function resolveVisibleSpeakerName(speakerID)
    local id = tostring(speakerID or "")
    if id == "" then return "Stranger" end
    local cs = PNC.Network and PNC.Network.ClientState or nil
    local pres = cs and cs.npcPresentations and cs.npcPresentations[id] or nil
    if type(pres) == "table" then
        if (pres.state == "known" or pres.canAskName == false)
            and type(pres.displayName) == "string" and pres.displayName ~= ""
        then
            return pres.displayName
        end
        if type(pres.fallbackLabel) == "string" and pres.fallbackLabel ~= "" then
            return pres.fallbackLabel
        end
        return "Stranger"
    end
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.Get) == "function" then
        local know = akClient.Get(id)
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
    local snap = cs and cs.npcSnapshots and cs.npcSnapshots[id] or nil
    if type(snap) == "table" and (snap.isCompanion == true or snap.colonist == true or snap.recruited == true) then
        local nm = snap.name or snap.displayName
        if type(nm) == "string" and nm ~= "" then return nm end
    end
    return "Stranger"
end

local function isNearbyConversationParticipant(primaryNpcID, candidateID, player)
    local cid = tostring(candidateID or "")
    if cid == "" then return false end
    if cid == tostring(primaryNpcID or "") then return true end
    -- Check active server-side ConvoSession circle in SP loopback / local host
    local sessSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if type(sessSvc) == "table" and type(sessSvc._sessionByActor) == "table" then
        local pSid = sessSvc._sessionByActor[tostring(primaryNpcID or "")]
        local cSid = sessSvc._sessionByActor[cid]
        if pSid ~= nil and pSid == cSid then return true end
    end
    -- Check nearby live squadmates / co-present NPCs around the player or primary NPC
    local cs = PNC.Network and PNC.Network.ClientState or nil
    local snaps = cs and cs.npcSnapshots or nil
    local cSnap = type(snaps) == "table" and snaps[cid] or nil
    if type(cSnap) == "table" and cSnap.alive ~= false then
        local cx, cy, cz = tonumber(cSnap.x), tonumber(cSnap.y), tonumber(cSnap.z) or 0
        local px, py, pz = nil, nil, 0
        if player and type(player.getX) == "function" then
            px = tonumber(player:getX())
            py = tonumber(player:getY())
            pz = type(player.getZ) == "function" and tonumber(player:getZ()) or 0
        elseif type(snaps) == "table" and type(snaps[tostring(primaryNpcID or "")]) == "table" then
            local pSnap = snaps[tostring(primaryNpcID or "")]
            px, py, pz = tonumber(pSnap.x), tonumber(pSnap.y), tonumber(pSnap.z) or 0
        end
        if cx and cy and px and py and math.abs(cz - pz) < 1 then
            local dx, dy = cx - px, cy - py
            if (dx * dx + dy * dy) <= NEARBY_PARTY_EARSHOT_SQ then
                return true
            end
        end
    end
    local reg = PNC.Registry
    if reg and type(reg.Get) == "function" then
        local cRec = reg.Get(cid)
        local pRec = reg.Get(primaryNpcID)
        if type(cRec) == "table" and cRec.alive ~= false
            and type(pRec) == "table" and pRec.alive ~= false
        then
            local cx, cy, cz = tonumber(cRec.x), tonumber(cRec.y), tonumber(cRec.z) or 0
            local px, py, pz = tonumber(pRec.x), tonumber(pRec.y), tonumber(pRec.z) or 0
            if cx and cy and px and py and math.abs(cz - pz) < 1 then
                local dx, dy = cx - px, cy - py
                if (dx * dx + dy * dy) <= NEARBY_PARTY_EARSHOT_SQ then
                    return true
                end
            end
        end
    end
    return false
end

local function buildConversationContext(
    entry,
    player,
    timeID,
    relationshipID,
    npcID,
    talkStartProjection
)
    local identityState, name, projection, clientState, identityClaimVerified =
        Context.IdentityProjection(entry)
    local faction = Context.FactionPresentation(entry)
    local blockContext = Composer.BuildContext(
        entry,
        player,
        timeID,
        relationshipID,
        talkStartProjection
    )
    local identityArguments = Context.VisibleIdentityArguments(
        entry,
        player,
        projection,
        clientState,
        name,
        identityState == "known",
        npcID
    )
    Composer.SetIdentityArguments(blockContext, identityArguments)
    blockContext.conversationTopic = "greeting"
    local presentationContext = {
        entry = entry,
        player = player,
        npcName = name,
        identityState = identityState,
        identityClaimVerified = identityClaimVerified == true,
        -- Transport state is deliberately separate from what the player is
        -- allowed to see. A pending snapshot must not erase the social menu.
        identityRequestState = projection and (
            projection.requestState
            or projection.state == "loading" and "loading"
            or projection.state == "error" and "error"
        ) or nil,
        timeID = faction and faction.role or timeID,
        relationshipID = faction and faction.name or relationshipID,
        conversationTimeID = timeID,
        conversationRelationshipID = relationshipID,
        conversationTopic = "greeting",
        factionKnown = faction ~= nil
            and (faction.name ~= nil or faction.banner ~= nil),
        factionID = faction and faction.id or nil,
        factionName = faction and faction.name or nil,
        factionRole = faction and faction.role or nil,
        factionBanner = faction and faction.banner or nil,
        factionPresentation = faction,
        factionColor = faction and faction.color or nil,
        npcType = talkStartProjection
            and talkStartProjection.targetType
            or Palette.ResolveType(entry),
        audience = talkStartProjection
            and talkStartProjection.audience or blockContext.audience,
        conversationAudience = talkStartProjection
            and talkStartProjection.audience
            or blockContext.conversationAudience,
        tacticalClass = talkStartProjection
            and talkStartProjection.tacticalClass
            or blockContext.tacticalClass,
        playerHostile = talkStartProjection
            and talkStartProjection.hostile or blockContext.playerHostile,
        conversationProfile = blockContext.conversationProfile,
        allowHostileParley = talkStartProjection
            and talkStartProjection.hostile or blockContext.playerHostile,
        talkStartProjection = talkStartProjection,
        talkStartRoute = talkStartProjection
            and talkStartProjection.route or nil,
        talkStartAvailability = talkStartProjection
            and talkStartProjection.availability or nil,
        settlementVisit = blockContext.settlementVisit,
        ambientVisitPreview = blockContext.ambientVisitPreview,
        -- Semantic capability eligibility reads this bounded projection from
        -- the native Conversation context. Keep it outside the authored
        -- composer payload so the native semantic projector receives the
        -- same authority/state shape as the headless worker.
        actorAuthority = blockContext.actorAuthority,
        npcState = blockContext.npcState,
        conversationBlockContext = blockContext,
        npcIdentitySeed = Addressing.ResolveNPCSeed(entry, npcID),
        resolveSpeakerName = resolveVisibleSpeakerName,
    }
    for key, value in pairs(identityArguments) do
        presentationContext[key] = value
    end

    return {
        identityState = identityState,
        identityClaimVerified = identityClaimVerified == true,
        projection = projection,
        clientState = clientState,
        identityArguments = identityArguments,
        blockContext = blockContext,
        presentationContext = presentationContext,
    }
end

local function buildConversationMenu(contextData, npcID)
    local identityArguments = contextData.identityArguments
    local blockContext = contextData.blockContext
    local presentationContext = contextData.presentationContext
    local askNameChoice
    if contextData.identityState == "unknown" and contextData.projection
        and (contextData.projection.canAskName == true
            or contextData.projection.state == "loading")
    then
        askNameChoice = IdentityChoice.Build(
            npcID,
            contextData.projection,
            identityArguments
        )
    end
    local dossierChoice = {
        id = "view_dossier",
        log = false,
        semantic = {
            route = "conversation_root_choice",
            actionID = "view_dossier",
            groupID = "conversation_utilities",
        },
        text = {
            key = "UI_PsychopatzConversation_Choice_ViewDossier",
            args = identityArguments,
        },
        action = function() Relationship.OpenDossier(npcID) end,
        next = "greeting",
    }
    local menuOptions = {
        askNameChoice = askNameChoice,
        dossierChoice = dossierChoice,
        presentationContext = presentationContext,
    }
    blockContext.conversationMenuOptions = menuOptions
    local root = Composer.BuildRootNode(blockContext, menuOptions)
    presentationContext.categoryDiagnostics = blockContext.categoryDiagnostics
    local displayedChoiceIDs = {}
    for _, choice in ipairs(root.choices or {}) do
        displayedChoiceIDs[#displayedChoiceIDs + 1] = choice.id
    end
    presentationContext.displayedChoiceIDs = displayedChoiceIDs
    presentationContext.choiceSuppressionReason = nil
    return root
end

function Conversation.BuildDefinition(
    entry,
    player,
    forcedTime,
    talkStartProjection,
    buildOptions
)
    buildOptions = type(buildOptions) == "table" and buildOptions or {}
    local time = conversationTime()
    local timeID = forcedTime or time.Resolve()
    local semanticFactory = semanticInputFactory()
    local projection = talkStartProjection
        or TalkStart.Project(entry, player, { source = "definition" })
    local relationshipID = projection.relationshipID
    local npcID = tostring(entry and entry.id or "debug-npc")
    local contextData = buildConversationContext(
        entry,
        player,
        timeID,
        relationshipID,
        npcID,
        projection
    )
    local mode = tostring(buildOptions.mode or "in_person")
    local channel = tostring(buildOptions.channel or mode)
    local blockCtx = contextData.blockContext
    local presCtx = contextData.presentationContext
    if type(blockCtx) == "table" then
        blockCtx.mode = mode
        blockCtx.conversationMode = mode
        blockCtx.channel = channel
        blockCtx.isRadio = (mode == "radio" or channel == "radio")
        if buildOptions.channelNearbyLive ~= nil then
            blockCtx.channelNearbyLive = buildOptions.channelNearbyLive == true
        end
        if buildOptions.channelNearbyDistance ~= nil then
            blockCtx.channelNearbyDistance = buildOptions.channelNearbyDistance
        end
        if buildOptions.signalInfo ~= nil then
            blockCtx.signalInfo = buildOptions.signalInfo
        end
        if buildOptions.isCompanion ~= nil then
            blockCtx.isRadioCompanion = buildOptions.isCompanion == true
        end
    end
    if type(presCtx) == "table" then
        presCtx.mode = mode
        presCtx.channel = channel
        presCtx.isRadio = (mode == "radio" or channel == "radio")
    end
    local root = buildConversationMenu(contextData, npcID)
    return {
        namespace = "ProjectHoomans",
        npcID = npcID,
        matchActorID = function(aKey, sKey)
            return isNearbyConversationParticipant(npcID, aKey, player)
                or (sKey ~= nil and sKey ~= "" and isNearbyConversationParticipant(npcID, sKey, player))
        end,
        characterUUID = contextData.clientState.playerContext
            and contextData.clientState.playerContext.characterUUID or "unbound",
        -- Hoomans conversation text is session-local. The Lua NPC memory
        -- projection stores only bounded current-day topic codes on close.
        persistHistory = false,
        activeMessageLimit = 64,
        character = entry and entry.zombie or nil,
        -- Preserve Core's staged opening so the conversation presentation
        -- enters through its normal portrait/history/choice reveal sequence.
        animateOpening = true,
        -- Standard face-to-face talk uses the readable subtle treatment.
        -- Radio and walkie-talkie callers can opt into CRT with their own
        -- explicit conversation screenVariant.
        screenVariant = "subtle",
        -- Core owns the single player-facing choice surface. Semantic
        -- projections are adapted into this existing scrollable part so
        -- authored branches, contextual actions, and compatibility handlers
        -- share one interaction path.
        choicePartVisible = true,
        -- Core invokes this generic presentation seam after every normalized
        -- choice write. Hoomans supplies semantic rows when a valid
        -- projection exists; Core keeps authored choices as the fallback.
        choicePresentation = function(view, authoredChoices)
            local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
            local internal = input and input.Internal or nil
            if internal
                and type(internal.PresentSemanticChoices) == "function"
            then
                return internal.PresentSemanticChoices(
                    view, authoredChoices
                )
            end
            return nil
        end,
        -- Core owns native click gating. Hoomans supplies only the
        -- conversation-authority pending check so an async category/choice
        -- request cannot be clicked twice while the server reply is in flight.
        choiceInteractionGuard = function(view)
            local context = view and view.spec and view.spec.context or nil
            return type(context) ~= "table"
                or context.pendingConversationRequest == nil
        end,
        -- Re-evaluate root lander choices immediately when a repeatPolicy or
        -- knowledgeFacet hides a button inside the same open conversation.
        onRefreshLander = function(view)
            local ctx = view and view.spec and view.spec.context or nil
            local bCtx = ctx and ctx.conversationBlockContext or nil
            if type(bCtx) == "table" and view.spec and view.spec.nodes then
                view.spec.nodes.menu = Composer.BuildMenuNode(
                    bCtx,
                    bCtx.conversationMenuOptions
                )
            end
            local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
            local internal = input and input.Internal or nil
            if internal and type(internal.RefreshRootSuggestions) == "function" then
                internal.RefreshRootSuggestions(view)
            end
        end,
        -- Standardized close-as-goodbye: clicking X or pressing ESC routes
        -- through the exact same actor-agnostic farewell controller as the red
        -- Goodbye choice and headless TYPE TO TALK close button.
        onStandardizedClose = function(view, reason, doClose)
            local ok, ctrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
            local farewellCtrl = (ok and type(ctrl) == "table" and ctrl)
                or (PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
            if type(farewellCtrl) == "table"
                and type(farewellCtrl.TriggerStandardizedGoodbye) == "function"
            then
                local ctx = view and view.spec and view.spec.context or {}
                local actor = type(ctx.entry) == "table" and ctx.entry
                    or { id = npcID, name = ctx.npcName, npcType = ctx.npcType }
                farewellCtrl.TriggerStandardizedGoodbye(view, doClose, {
                    actor = actor,
                    context = {
                        actorRole = ctx.npcType,
                        relationshipState = ctx.conversationRelationshipID,
                        phraseSalt = tostring(npcID) .. ":" .. tostring(reason or "close"),
                    },
                    salt = tostring(npcID) .. ":" .. tostring(reason or "close"),
                })
                return
            end
            if type(doClose) == "function" then doClose() end
        end,
        portrait = Context.PortraitSpec(entry),
        backgroundID = Backgrounds.Get(timeID),
        theme = Palette.BuildConversationTheme(entry),
        context = contextData.presentationContext,
        talkStartProjection = projection,
        extensionParts = ExtensionParts.Build(
            npcID, semanticFactory
        ),
        lifecycle = Lifecycle.Create(),
        start = "greeting",
        nodes = {
            greeting = root,
            -- Returning from an authored subtopic must reveal the category
            -- selector without replaying the opening greeting in the log.
            menu = { choices = root.choices },
        },
    }
end

return Conversation
