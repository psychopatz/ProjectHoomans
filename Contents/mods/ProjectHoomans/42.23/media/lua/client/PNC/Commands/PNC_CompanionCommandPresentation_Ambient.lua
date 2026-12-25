-- PNC_CompanionCommandPresentation_Ambient.lua
-- Ambient NPC speech publishing, command playback, and acknowledgement sync.

local Presentation = PNC.CompanionCommandPresentation
local Internal = Presentation.Internal
local InteractionPresentationRegistry = Internal.InteractionPresentationRegistry
local InteractionLifecycle = Internal.InteractionLifecycle
local SocialReactions = Internal.SocialReactions
local Message = Internal.Message
local Commands = Internal.Commands
local speak = Internal.speak

local function ensureAmbientInteraction(context, npcID, player)
    context = type(context) == "table" and context or {}
    if context.interaction then
        if context.responsePlanID and context.realizationID then
            return context.interaction
        end
        return nil
    end
    local Envelope = InteractionLifecycle
        and InteractionLifecycle.Envelope or nil
    local state = PNC.Network and PNC.Network.ClientState or {}
    local playerContext = state.playerContext or {}
    local playerUUID = context.playerUUID
        or playerContext.characterUUID or playerContext.playerUUID
        or player and player.getUsername and player:getUsername() or nil
    local eventID = context.eventID or context.eventRef
    local eventType = context.eventType or context.source or "social_flavor"
    if not Envelope or type(Envelope.NPCSpeech) ~= "function"
        or not npcID or not eventID or not playerUUID
        or not context.responsePlanID or not context.realizationID
    then
        -- A fallback transport may still carry an event ID,
        -- but it is not allowed to synthesize semantic provenance after the
        -- renderer has selected its wording.
        return nil
    end
    context.interaction = Envelope.NPCSpeech({
        npcID = npcID,
        targetID = playerUUID,
        playerUUID = playerUUID,
        act = context.act or "REACT",
        topic = context.topic or eventType,
        beatID = context.beatID
            or "beat:" .. tostring(eventType) .. ":" .. tostring(eventID),
        responsePlanID = context.responsePlanID
            or "social.reaction." .. tostring(eventType),
        flowID = context.flowID
            or "social:" .. tostring(eventType),
        poolID = context.poolID or context.speechEventID or context.flavorID,
        eventType = eventType,
        eventRef = eventID,
        factRefs = context.factRefs,
    })
    return context.interaction
end

local function publishNPCMessage(actor, text, context)
    local target = type(context) == "table" and context.target or nil
    local player = type(context) == "table" and context.playerActor or nil
    local eventID = type(context) == "table" and context.eventID or nil
    local npcID = type(context) == "table" and (context.npcID
        or target and (target.id or target.npcID)) or nil
    local speakerName = type(context) == "table" and context.speakerName or nil
    local message
    local ok
    if not Message or type(Message.New) ~= "function"
        or type(Message.Publish) ~= "function"
    then
        return false
    end
    npcID = tostring(npcID or "")
    if npcID == "" or tostring(text or "") == "" then return false end
    InteractionPresentationRegistry.Remember(
        eventID,
        type(context) == "table" and context.interaction or nil
    )
    message = Message.New({
        messageID = eventID and ("social-greeting:" .. tostring(eventID))
            or Message.NewID("social-greeting"),
        conversationID = eventID and ("social-greeting:" .. tostring(eventID))
            or Message.NewID("social-greeting-conversation"),
        sequence = 1,
        speaker = "npc",
        speakerID = npcID,
        speakerName = speakerName,
        speakerKind = "npc",
        playerUUID = player and player.getUsername
            and player:getUsername() or nil,
        npcUUID = npcID,
        namespace = "ProjectHoomans",
        payload = {
            text = text,
            speechEventID = type(context) == "table"
                and (context.speechEventID or context.flavorID) or nil,
            semanticOwned = type(context) == "table"
                and context.semanticOwned == true or false,
            contentOwner = type(context) == "table"
                and context.contentOwner or nil,
            poolID = type(context) == "table"
                and context.poolID or nil,
            responsePlanID = type(context) == "table"
                and context.responsePlanID or nil,
            realizationFamily = type(context) == "table"
                and context.realizationFamily or nil,
            realizationID = type(context) == "table"
                and context.realizationID or nil,
            factRefs = type(context) == "table"
                and context.factRefs or nil,
        },
        text = text,
        source = {
            kind = type(context) == "table" and context.semanticOwned == true
                and "semantic_speech" or "social_greeting",
            channel = "ambient_social",
            contextEligible = false,
            semanticOwned = type(context) == "table"
                and context.semanticOwned == true or false,
            contentOwner = type(context) == "table"
                and context.contentOwner or nil,
            poolID = type(context) == "table"
                and context.poolID or nil,
            eventID = eventID,
            interaction = type(context) == "table"
                and context.interaction or nil,
            semanticAct = type(context) == "table"
                and context.semanticAct or nil,
            topic = type(context) == "table" and context.topic or nil,
            responsePlanID = type(context) == "table"
                and context.responsePlanID or nil,
            realizationFamily = type(context) == "table"
                and context.realizationFamily or nil,
            realizationID = type(context) == "table"
                and context.realizationID or nil,
            factRefs = type(context) == "table"
                and context.factRefs or nil,
        },
        presentationState = {
            conversationUI = false,
            nameplate = true,
            -- This is a canonical NPC greeting, not a earlier TTS callback.
            -- Leave it eligible for the shared Core voice stream.
            tts = true,
        },
    })
    ok = pcall(Message.Publish, message)
    if not ok then return false end
    return true
end

-- Ambient NPC speech publishes a canonical NPC message so nameplates and
-- other speech consumers share one presentation path. A server-selected
-- localized gossip packet may supply resolvedText; ordinary greetings carry
-- their selected semantic realization from the server.
function Presentation.ShowAmbientNPCSpeech(actor, speechEventID, context)
    local player = type(context) == "table" and context.playerActor
        or getSpecificPlayer and getSpecificPlayer(0) or nil
    local text
    local published
    local semantic
    local resolvedText = type(context) == "table"
        and context.resolvedText or nil
    if not speechEventID then return false end
    Presentation.SpeechRevision = Presentation.SpeechRevision + 1
    if type(resolvedText) == "string" and resolvedText ~= "" then
        text = resolvedText
    else
        if type(context) ~= "table" then context = {} end
        semantic = context.realizationID and context.responsePlanID
            and {
                responsePlanID = context.responsePlanID,
                realizationFamily = context.realizationFamily,
                realizationID = context.realizationID,
                fallback = context.resolvedText,
                groundedFactRefs = context.factRefs,
            }
        if not semantic and SocialReactions
            and type(SocialReactions.Resolve) == "function"
        then
            semantic = SocialReactions.Resolve({
                eventType = context.eventType or speechEventID,
                eventID = context.eventID or context.eventRef or speechEventID,
                npcID = context.npcID,
                context = context,
                groundedFactRefs = context.factRefs,
            })
        end
        if semantic then
            context.responsePlanID = semantic.responsePlanID
            context.realizationFamily = semantic.realizationFamily
            context.realizationID = semantic.realizationID
            context.factRefs = semantic.groundedFactRefs
            text = semantic.fallback
        else
            -- A Project Hoomans NPC event cannot fall through to a first-party
            -- flavor selector after semantic migration.
            return false, "semantic_realization_required"
        end
    end
    if not text or text == "" then return false end
    if type(context) ~= "table" then context = {} end
    context.playerActor = player
    context.speechEventID = speechEventID
    if context.observerOnly ~= true
        and tostring(context.recipientKind or "player") ~= "npc"
    then
        ensureAmbientInteraction(context, context.npcID
            or context.target and (context.target.id or context.target.npcID), player)
    end
    published = publishNPCMessage(actor, text, context)
    if not published then speak(actor, text) end
    return true, text
end

function Presentation.PlayCommand(player, commandID, target, context, outcome)
    local definition = Commands and Commands.Get(commandID) or nil
    context = type(context) == "table" and context or {}
    if not player or not definition
        or player.isDead and player:isDead()
    then
        return false
    end
    if definition.emote and player.playEmote then
        player:playEmote(definition.emote)
    end
    context.playerActor = player
    context.commandID = context.commandID or commandID
    context.target = context.target or target
    context.targets = context.targets or (target and { target } or nil)
    if outcome and Presentation.ShowCommandInteraction then
        Presentation.ShowCommandInteraction(
            player,
            commandID,
            context.target,
            context.targets,
            outcome,
            context
        )
    elseif Presentation.EnqueueSpeech then
        Presentation.EnqueueSpeech(
            commandID,
            "player",
            player,
            context,
            { family = "emote_interaction" }
        )
    else
        Presentation.ShowPlayerSpeech(player, commandID, context)
    end
    return true
end

local function isLocalOwner(snapshot, player)
    local owner = snapshot and snapshot.characterWindow
        and snapshot.characterWindow.ownerUsername or nil
    if not player or owner == nil or not player.getUsername then return false end
    return tostring(owner) == tostring(player:getUsername() or "")
end

function Presentation.SyncAcknowledgement(zombie, snapshot, modData)
    local feedback = snapshot and snapshot.commandFeedback or nil
    local revision = tonumber(feedback and feedback.revision)
    local token
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local text
    if not zombie or not modData or not feedback or revision == nil then
        return false
    end
    token = tostring(feedback.id or "")
        .. ":" .. tostring(revision)
        .. ":" .. tostring(feedback.issuedAt or 0)
    if tostring(modData.PNC_CommandAckToken or "") == token then
        return false
    end
    -- Consume feedback even when it belongs to another player so ownership
    -- changes never replay an old acknowledgement locally.
    modData.PNC_CommandAckToken = token
    if Presentation.IsCommandAcknowledgementSuppressed
        and Presentation.IsCommandAcknowledgementSuppressed(
            feedback.id,
            snapshot and snapshot.id
        )
    then
        return false
    end
    if not isLocalOwner(snapshot, player) then return false end
    local acknowledgementContext = {
        npcID = snapshot and snapshot.id,
        target = snapshot,
        eventType = "companion_command_acknowledgement",
        commandID = feedback.id,
        commandReason = feedback.reason,
    }
    local semantic = SocialReactions and SocialReactions.Resolve and
        SocialReactions.Resolve({
            eventType = "companion_command_acknowledgement",
            eventID = tostring(snapshot.id or "") .. ":" .. tostring(revision),
            npcID = snapshot and snapshot.id,
            context = acknowledgementContext,
        }) or nil
    if semantic then
        text = semantic.fallback
    else
        -- Command acknowledgement is a semantic-owned packet. A missing
        -- catalog result is an explicit delivery failure, never a earlier
        -- prose lookup.
        return false
    end
    return speak(zombie, text)
end
