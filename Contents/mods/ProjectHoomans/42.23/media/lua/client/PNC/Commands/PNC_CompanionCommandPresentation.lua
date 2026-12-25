-- Client-only speech and emote presentation for authority-owned commands.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.CompanionCommandPresentation = PNC.CompanionCommandPresentation or {}

require "PNC/Knowledge/PNC_NPCIdentityPresentation"
require "PNC/ConvoEngine/PNC_SemanticAddressResolver"
require "PNC/Audio/PNC_PlayerSpeech"
local InteractionPresentationRegistry = require
    "PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
local RealizationAuthority = PNC.ConvoEngine and PNC.ConvoEngine.RealizationAuthority or nil
if type(InteractionLifecycle) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Interaction/Lifecycle"
    )
    InteractionLifecycle = ok and loaded or nil
end
local CompanionSpeech = PNC.ConvoEngine and PNC.ConvoEngine.CompanionSpeech or nil
if type(CompanionSpeech) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/CompanionSpeech"
    )
    CompanionSpeech = ok and loaded or nil
end
if type(RealizationAuthority) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Dialogue/RealizationAuthority"
    )
    RealizationAuthority = ok and loaded or nil
end

local Presentation = PNC.CompanionCommandPresentation
local Commands = PNC.CompanionCommands
local Identity = PNC.NPCIdentityPresentation
local Addressing = PNC.ConvoEngine.AddressResolver
local Registry = PNC.Registry
local PlayerSpeech = PNC.PlayerSpeech
local AddressResolver = PNC.ConvoEngine
    and PNC.ConvoEngine.AddressResolver
    or require "PNC/ConvoEngine/PNC_SemanticAddressResolver"
local SocialReactions = PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions or nil
if type(SocialReactions) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Social/Reaction"
    )
    SocialReactions = ok and loaded or nil
end
local Message = PsychopatzCore and PsychopatzCore.Conversation
    and PsychopatzCore.Conversation.Message or nil

Presentation.SpeechRevision = Presentation.SpeechRevision or 0

local function speak(actor, text)
    if not actor or not text or text == "" then return false end
    if actor.Say then
        actor:Say(text)
        return true
    end
    if actor.setHaloNote then
        actor:setHaloNote(text, 255, 255, 255, 300)
        return true
    end
    return false
end

local function targetName(target)
    return Identity.GetName(target or { recruited = true })
end

local function normalizeTargets(context)
    if type(context) ~= "table" then return {} end
    if type(context.targets) == "table" then return context.targets end
    if context.target then return { context.target } end
    if context.id or context.displayName
        or context.source
    then
        return { context }
    end
    return {}
end

local function targetSource(target)
    if type(target) ~= "table" then return target end
    return target.source or target.record or target.snapshot or target
end

local function targetID(target, source)
    return target and (target.id or target.npcID)
        or source and (source.id or source.npcID)
        or nil
end

local function knownTargetName(target)
    local known
    if Identity and type(Identity.GetKnownName) == "function" then
        known = Identity.GetKnownName(targetSource(target))
        if known and not AddressResolver.IsPlaceholder(known) then
            return known
        end
        return nil
    end
    known = targetName(target)
    if known and not AddressResolver.IsPlaceholder(known) then
        return known
    end
    return nil
end

local function targetAddress(target, context, state)
    local source = targetSource(target) or {}
    local id = targetID(target, source)
    local known = knownTargetName(target)
    local history = state and state.semanticAddressHistory
        and id and state.semanticAddressHistory[tostring(id)] or nil
    local address
    if known then return known end
    address = AddressResolver.Resolve({
        target = source,
        identityKnown = false,
        knownName = nil,
        relationshipKind = target and (
            target.relationshipKind or target.relationshipCategory
                or target.relationshipState
        ) or nil,
        familiarity = target and target.familiarity or nil,
        tone = target and (target.tone or target.beatTone) or nil,
        persona = target and (target.persona or target.personaStyle) or nil,
        gender = target and (target.gender or target.sex) or nil,
        language = context and context.language or nil,
        recentAddresses = history,
    })
    if state and id and address and not address.known then
        state.semanticAddressHistory = state.semanticAddressHistory or {}
        state.semanticAddressHistory[tostring(id)] =
            state.semanticAddressHistory[tostring(id)] or {}
        AddressResolver.Remember(
            state.semanticAddressHistory[tostring(id)], address
        )
    end
    return address and address.address or "stranger"
end

local function formatTargetNames(targets, context, state)
    local count = #targets
    local names = {}
    local index
    if count <= 0 then return "everyone" end
    for index, target in ipairs(targets) do
        names[index] = targetAddress(target, context, state)
    end
    if count == 1 then return names[1] end
    if count == 2 then
        return names[1] .. " and " .. names[2]
    end
    return names[1]
        .. ", " .. names[2]
        .. ", and " .. tostring(count - 2) .. " more"
end

local PLAYER_EMOTE_ACTS = {
    wavehi = "GREET",
    wavebye = "FAREWELL",
    thankyou = "THANK",
    thumbsup = "ACK",
    thumbsdown = "DISAPPROVE",
    insult = "INSULT",
    clap = "PRAISE",
    salute = "ACK",
}

local function semanticPlayerID(player, state)
    local playerContext = state and state.playerContext or {}
    if player and player.getUsername then
        local username = tostring(player:getUsername() or "")
        if username ~= "" then return username end
    end
    return tostring(
        playerContext.characterUUID or playerContext.playerUUID
            or "local-player"
    )
end

function Presentation.BuildSpeechContext(player, context)
    local targets = normalizeTargets(context)
    local state = PNC.Network and PNC.Network.ClientState or {}
    local names = formatTargetNames(
        targets,
        type(context) == "table" and context or {},
        state
    )
    local playerContext = state.playerContext or {}
    local npcID = type(context) == "table" and context.npcID
        or targets[1] and (targets[1].id or targets[1].npcID)
        or "command-speech"
 local playerAddress = Addressing.ResolveForNPC({
        npcID = npcID,
        npcIdentitySeed = Addressing.ResolveNPCSeed(
            targets[1], npcID
        ),
        player = player,
        playerContext = playerContext,
        playerUUID = playerContext.characterUUID
            or playerContext.playerUUID,
        playerNameKnown = type(context) == "table"
            and context.playerNameKnown or nil,
        isFemale = type(context) == "table"
            and context.playerIsFemale or nil,
        relationshipKind = targets[1] and (
            targets[1].relationshipKind or targets[1].relationshipCategory
                or targets[1].relationshipState or targets[1].socialRole
                or targets[1].npcType or targets[1].tacticalClass
        ) or type(context) == "table" and (
            context.relationshipKind or context.relationshipState
                or context.socialRole or context.npcType
        ) or nil,
        tone = targets[1] and (targets[1].tone or targets[1].beatTone)
            or type(context) == "table" and (context.tone or context.beatTone)
            or nil,
        persona = targets[1] and (targets[1].persona or targets[1].personaStyle)
            or type(context) == "table"
                and (context.persona or context.personaStyle) or nil,
        familiarity = targets[1] and targets[1].familiarity
            or type(context) == "table" and context.familiarity or nil,
        state = state,
    })
    return {
        name = targets[1] and targetName(targets[1]) or "Companion",
        names = names,
        count = #targets,
        player = playerAddress.addressName,
        playerName = playerAddress.addressName,
        playerAddressName = playerAddress.addressName,
        playerFullName = playerAddress.fullName,
        playerFirstName = playerAddress.firstName,
        playerSurname = playerAddress.surname,
        playerLastName = playerAddress.lastName,
        playerNameKnown = playerAddress.known,
        playerIsFemale = playerAddress.isFemale,
        playerNicknameID = playerAddress.nicknameID,
        npcIdentitySeed = Addressing.ResolveNPCSeed(targets[1], npcID),
    }
end

-- Select the player's emote meaning before the authored content renderer is
-- reached. SpeechRealization then applies the canonical Dialogue Content.
function Presentation.ResolvePlayerEmoteRealization(emoteID, context)
    context = type(context) == "table" and context or {}
    local state = PNC.Network and PNC.Network.ClientState or {}
    local player = context.playerActor
        or getSpecificPlayer and getSpecificPlayer(0) or nil
    local action = tostring(emoteID or "")
    local actorID = semanticPlayerID(player, state)
    if action == "" then return nil, "player_emote_action_required" end
    context.npcID = context.npcID or "player:" .. actorID
    context.renderTokens = context.renderTokens
        or Presentation.BuildSpeechContext(player, context)
    if not CompanionSpeech
        or type(CompanionSpeech.ResolvePlayerEmote) ~= "function"
    then
        return nil, "semantic_realization_unavailable"
    end
    local realization, reason = CompanionSpeech.ResolvePlayerEmote(
        action, context)
    if not realization then
        return nil, reason or "player_emote_realization_unavailable"
    end
    if type(RealizationAuthority.AttachProvenance) == "function" then
        RealizationAuthority.AttachProvenance(context, realization)
    end
    return realization
end

function Presentation.ShowPlayerSpeech(player, commandID, context)
    local outcome
    local realization
    local text
    local speechContext
    if not player
        or player.isDead and player:isDead()
    then
        return false
    end
    Presentation.SpeechRevision = Presentation.SpeechRevision + 1
    context = type(context) == "table" and context or {}
    context.playerActor = player
    speechContext = Presentation.BuildSpeechContext(player, context)
    context.renderTokens = context.renderTokens or speechContext
    outcome = context.commandOutcome or context.outcome
    if string.sub(tostring(commandID or ""), 1, 14)
        == "vanilla_emote_"
    then
        realization = CompanionSpeech and CompanionSpeech.ResolvePlayerEmote
            and CompanionSpeech.ResolvePlayerEmote(
                string.sub(tostring(commandID), 15), context)
            or nil
    else
        realization = CompanionSpeech
            and CompanionSpeech.ResolvePlayerCommand
            and CompanionSpeech.ResolvePlayerCommand(
                commandID, outcome, context)
            or nil
    end
    text = realization and realization.fallback or nil
    -- The player adapter keeps the standard visible presentation and
    -- best-effort routes the same canonical line through the optional voice
    -- endpoint. If the brain is unavailable it remains a normal game string.
    if PlayerSpeech and PlayerSpeech.Speak then
        return PlayerSpeech.Speak(player, text, {
            commandID = commandID,
            eventID = type(context) == "table" and context.eventID or nil,
            conversationID = type(context) == "table"
                and (context.conversationID or context.conversation_id) or nil,
            target = type(context) == "table" and context.target or nil,
            targets = type(context) == "table" and context.targets or nil,
        }) == true
    end
    return speak(player, text)
end

function Presentation.ShowNPCSpeech(actor, speechEventID, context)
    local player = type(context) == "table" and context.playerActor
        or getSpecificPlayer and getSpecificPlayer(0) or nil
    local speechContext
    local realization
    local text
    if not actor or not speechEventID
        or actor.isDead and actor:isDead()
    then
        return false
    end
    Presentation.SpeechRevision = Presentation.SpeechRevision + 1
    context = type(context) == "table" and context or {}
    context.playerActor = context.playerActor or player
    speechContext = Presentation.BuildSpeechContext(player, context)
    context.renderTokens = context.renderTokens or speechContext
    text = context.resolvedText
    realization = context.semanticRealization
    if not text and not realization and CompanionSpeech then
        if context.commandID and CompanionSpeech.ResolveNPCCommand then
            realization = CompanionSpeech.ResolveNPCCommand(
                context.commandID,
                context.commandOutcome or context.outcome,
                context
            )
        elseif context.emoteID and CompanionSpeech.ResolveNPCEmote then
            realization = CompanionSpeech.ResolveNPCEmote(
                context.emoteID, context)
        end
    end
    text = text or realization and realization.fallback or nil
    if not text or text == "" then
        return false, "semantic_realization_required"
    end
    return speak(actor, text), text
end

function Presentation.ShowCommandRejection(player, actor, commandID, reason,
    context)
    local reasonText = tostring(reason or "")
    if tostring(commandID or "") ~= "camp"
        or (string.sub(reasonText, 1, 5) ~= "camp_"
            and string.sub(reasonText, 1, 9) ~= "campfire_")
    then
        return false
    end
    context = type(context) == "table" and context or {}
    context.playerActor = context.playerActor or player
    context.liveActor = context.liveActor or actor
    if Presentation.ShowCommandInteraction then
        return Presentation.ShowCommandInteraction(
            player,
            commandID,
            context.target,
            context.targets,
            "invalid",
            context
        )
    end
    local playerShown = Presentation.ShowPlayerSpeech(
        player,
        "camp_rejected",
        context
    )
    local shown = actor
        and Presentation.ShowNPCSpeech(actor, "camp_rejected", context)
        or false
    return playerShown == true or shown == true
end

Presentation.Internal = Presentation.Internal or {}
local Internal = Presentation.Internal
Internal.Registry = Registry
Internal.CompanionSpeech = CompanionSpeech
Internal.TargetName = targetName
Internal.speak = speak
Internal.InteractionPresentationRegistry = InteractionPresentationRegistry
Internal.InteractionLifecycle = InteractionLifecycle
Internal.SocialReactions = SocialReactions
Internal.Message = Message
Internal.Commands = Commands

require "PNC/Commands/PNC_CompanionCommandPresentation_Ambient"
require "PNC/Commands/PNC_CompanionCommandPresentation_SocialGreeting"
require "PNC/Commands/PNC_CompanionCommandPresentation_PlayerEmoteResult"

require "PNC/Commands/PNC_CompanionCommandInteraction"

return Presentation
