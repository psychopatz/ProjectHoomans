-- Client-only farewell exchange for ordinary conversation closes.
--
-- This is presentation-only. The server relationship summary is read locally;
-- no farewell event, random roll, or text is sent back to the server.

pcall(require, "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
require "PNC/Audio/PNC_PlayerSpeech"
require "PNC/Conversation/PNC_ConversationFarewellContext"
pcall(require, "PNC/ConvoEngine/Interaction/Lifecycle")
local InteractionPresentationRegistry = require
    "PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.Conversation = PNC.Conversation or {}

local Farewell = PNC.Conversation.Farewell or {}
PNC.Conversation.Farewell = Farewell

local pending = {}
local recent = {}
local lastPlayerFarewellAt = -math.huge
local Context = PNC.Conversation.FarewellContext
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
local RealizationAuthority = PNC.ConvoEngine and PNC.ConvoEngine.RealizationAuthority or nil
if not RealizationAuthority then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Dialogue/RealizationAuthority"
    )
    RealizationAuthority = ok and loaded or nil
end
local SpeechRealization = PNC.ConvoEngine and PNC.ConvoEngine.SpeechRealization or nil
if not SpeechRealization then
    local ok, loaded = pcall(require, "PNC/ConvoEngine/SpeechRealization")
    SpeechRealization = ok and loaded or nil
end
local TokenFormatter = PNC.ConvoEngine and PNC.ConvoEngine.TokenFormatter
    or require "PNC/ConvoEngine/TokenFormatter"

Farewell.CHANCE_PERCENT = Farewell.CHANCE_PERCENT or 55
Farewell.NPC_DELAY_MS = Farewell.NPC_DELAY_MS or 1900
Farewell.COOLDOWN_MS = Farewell.COOLDOWN_MS or 12000
Farewell.PLAYER_COOLDOWN_MS = Farewell.PLAYER_COOLDOWN_MS or 2500
Farewell.PENDING_TTL_MS = Farewell.PENDING_TTL_MS or 7000

local function clean(value, fallback)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value ~= "" and value or fallback
end

local function socialClient()
    local client = PsychopatzCore and PsychopatzCore.SocialFlavorClient
    if client then return client end
    local ok, loaded = pcall(
        require,
        "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
    )
    return ok and loaded or PsychopatzCore
        and PsychopatzCore.SocialFlavorClient or nil
end

local function now()
    return PNC.Core and PNC.Core.Now and PNC.Core.Now()
        or getTimeInMillis and getTimeInMillis() or 0
end

Farewell.ResolveSocialRole = Context.ResolveSocialRole

local function activeFor(npcID)
    local conversation = PsychopatzCore and PsychopatzCore.Conversation
    local view = conversation and conversation.instance or nil
    return view and view.spec
        and tostring(view.spec.npcID or "") == tostring(npcID or "")
end

local function removePending(npcID)
    local index
    for index = #pending, 1, -1 do
        if pending[index].npcID == npcID then
            table.remove(pending, index)
        end
    end
end

function Farewell.RollChance(percent)
    local roll = ZombRand and ZombRand(100) or math.random(0, 99)
    return roll < (tonumber(percent) or Farewell.CHANCE_PERCENT)
end

local function eligibleReason(reason)
    reason = tostring(reason or "closed")
    return reason ~= "danger"
        and reason ~= "npc_unavailable"
        and reason ~= "nameplate_fallback"
        and reason ~= "lifecycle_error"
        and reason ~= "replaced"
        and reason ~= "headless_closed"
        and reason ~= "conversation_opened"
        and reason ~= "conversation_handoff"
        and reason ~= "retargeted"
        and reason ~= "message_submitted"
        and reason ~= "conversation_interrupted"
        and reason ~= "bridge_disabled"
        and reason ~= "semantic_farewell"
        and reason ~= "inline_silent_close"
        and reason ~= "inline_group_silent_close"
end

local function realizeLine(realization, npcID, role, salt, tokens)
    if not realization then return nil end
    local text = realization.fallback
    local sr = SpeechRealization or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechRealization)
    if realization.dialogueResolved ~= true and sr and type(sr.Apply) == "function" then
        local ap = sr.Apply({
            selectionID = realization.realizationID,
            templateID = realization.templateID,
            fallback = text,
            dialogueResolved = realization.dialogueResolved == true,
        }, {
            npcID = tostring(npcID or "farewell"),
            socialRole = role,
            phraseSalt = salt,
        })
        if type(ap) == "table" and type(ap.fallback) == "string" and ap.fallback ~= "" then
            text = ap.fallback
        end
    end
    text = TokenFormatter.Format(text, tokens)
    return clean(text, nil)
end

local function deliver(item, current)
    local client = socialClient()
    if not client or type(client.Enqueue) ~= "function" then
        return false, "social_client_unavailable"
    end
    InteractionPresentationRegistry.Remember(
        item.eventID,
        item.interaction
    )
    local accepted, enqueueReason = client.Enqueue({
        eventID = item.eventID,
        flavorID = item.realizationID or "social.conversation_farewell",
        text = item.text,
        semanticOwned = true,
        family = "conversation_farewell",
        priority = 72,
        weight = 1,
        speakerID = item.npcID,
        speakerName = item.context.npcFullName,
        speakerKind = "npc",
        playerUUID = item.playerID,
        context = item.context,
        seed = item.seed,
        llmEligible = false,
        memoryEligible = false,
        ttlMs = 9000,
        cooldowns = { ambientMs = 0, familyMs = 0, speakerMs = 0 },
        mergeKey = "conversation-farewell:" .. item.npcID,
        presentationState = {
            nameplate = true,
            conversationUI = false,
            interrupt = false,
            tts = true,
        },
        source = {
            kind = "semantic_speech",
            eventType = "conversation_farewell",
            socialRole = item.role,
            semanticAct = item.semanticAct,
            topic = item.topic,
            responsePlanID = item.responsePlanID,
            realizationFamily = item.realizationFamily,
            realizationID = item.realizationID,
            factRefs = item.factRefs,
            contextEligible = false,
            interaction = item.interaction,
        },
    })
    if accepted == true then
        recent[item.npcID] = current + Farewell.COOLDOWN_MS
    end
    return accepted, enqueueReason
end

function Farewell.Schedule(spec, state, reason)
    local context = spec and spec.context or {}
    local npcID = clean(spec and spec.npcID or state and state.npcID, nil)
    local current = now()
    local role
    local npcFarewellCtx
    local playerFarewellCtx
    local player
    local playerID
    local seed
    local playerText
    local npcText
    local interaction
    local npcRealization
    local playerRealization
    if not state or state.farewellEvaluated then
        return false, "already_evaluated"
    end
    state.farewellEvaluated = true
    if not npcID or not eligibleReason(reason) then
        return false, "ineligible_close"
    end
    if recent[npcID] and current < recent[npcID] then
        return false, "cooldown"
    end
    if not Farewell.RollChance(Farewell.CHANCE_PERCENT) then
        return false, "chance"
    end
    role = Context.ResolveSocialRole(spec)
    npcFarewellCtx, player, playerID = Context.Build(spec, role, npcID)
    npcFarewellCtx.farewellSpeaker = "npc"
    if role == "hostile" or role == "wary" then
        npcFarewellCtx.socialStyle = "withdrawn"
    elseif role == "lover" or role == "family" or role == "friend" or role == "colonist" then
        npcFarewellCtx.socialStyle = "friendly"
    end
    if not RealizationAuthority
        or type(RealizationAuthority.Resolve) ~= "function"
    then
        return false, "semantic_realization_unavailable"
    end
    local topic = context.currentTopic or context.conversationTopic or "farewell"
    seed = "conversation-farewell:" .. npcID .. ":" .. tostring(state.token or current)
    npcRealization = RealizationAuthority.Resolve({
        poolID = "semantic.social.farewell.depart",
        responsePlanID = "semantic.social.farewell.depart",
        realizationFamily = "farewell",
        act = "FAREWELL",
        topic = topic,
        context = npcFarewellCtx,
        salt = seed .. ":npc",
    })
    if not npcRealization then
        return false, "semantic_farewell_plan_unavailable"
    end
    playerFarewellCtx = {}
    for k, v in pairs(npcFarewellCtx) do playerFarewellCtx[k] = v end
    playerFarewellCtx.farewellSpeaker = "player"
    playerRealization = RealizationAuthority.Resolve({
        poolID = "semantic.social.farewell.depart",
        responsePlanID = "semantic.social.farewell.depart",
        realizationFamily = "farewell",
        act = "FAREWELL",
        topic = topic,
        context = playerFarewellCtx,
        salt = seed .. ":player",
    }) or npcRealization
    if InteractionLifecycle
        and type(InteractionLifecycle.Envelope) == "table"
        and type(InteractionLifecycle.Envelope.Lifecycle) == "function"
    then
        interaction = InteractionLifecycle.Envelope.Lifecycle(
            "conversation_close",
            {
                actorID = playerID,
                targetID = npcID,
                playerUUID = playerID,
                topic = context.currentTopic or context.conversationTopic,
                provenance = {
                    responsePlanID = npcRealization.responsePlanID,
                    realizationFamily = npcRealization.realizationFamily,
                    realizationID = npcRealization.realizationID,
                },
            }
        )
    end
    local npcTokens = {
        ["listener.name"] = npcFarewellCtx.playerNameKnown == true
            and TokenFormatter.FirstTokenName(
                npcFarewellCtx.playerFirstName
                or npcFarewellCtx.playerAddressName
                or npcFarewellCtx.playerName
            ) or nil,
        ["speaker.name"] = npcFarewellCtx.npcIdentityKnown == true
            and TokenFormatter.FirstTokenName(
                npcFarewellCtx.npcFirstName
                or npcFarewellCtx.npcName
            ) or nil,
    }
    local playerTokens = {
        ["listener.name"] = npcFarewellCtx.npcIdentityKnown == true
            and TokenFormatter.FirstTokenName(
                npcFarewellCtx.npcFirstName
                or npcFarewellCtx.npcAddress
                or npcFarewellCtx.npcName
            ) or nil,
        ["speaker.name"] = TokenFormatter.FirstTokenName(
            npcFarewellCtx.playerFirstName or npcFarewellCtx.playerName
        ),
    }
    playerText = realizeLine(
        playerRealization,
        "player:" .. tostring(playerID or "local"),
        role,
        seed .. ":player",
        playerTokens
    )
    npcText = realizeLine(npcRealization, npcID, role, seed .. ":npc", npcTokens)
    if playerText and player and current >= lastPlayerFarewellAt + Farewell.PLAYER_COOLDOWN_MS then
        lastPlayerFarewellAt = current
        PNC.PlayerSpeech.Speak(player, playerText, {
            commandID = "conversation_farewell",
            eventID = seed .. ":player",
            target = nil,
            targets = {},
            suppressSocialReaction = true,
        })
    end
    removePending(npcID)
    -- Record visit + clear QUD via Core ConvoLifecycle on conversation close.
    local coreLC = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoLifecycle or nil
    if coreLC and type(coreLC.ResolveFarewell) == "function" then
        coreLC.ResolveFarewell({ id = npcID, npcID = npcID }, npcFarewellCtx)
    else
        local wmMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.WorkingMemory or nil
        local wm = type(npcFarewellCtx) == "table" and npcFarewellCtx.workingMemory or nil
        if wmMod and wm and type(wmMod.ClearQUD) == "function" then wmMod.ClearQUD(wm) end
    end
    pending[#pending + 1] = {
        npcID = npcID,
        playerID = playerID,
        role = role,
        context = npcFarewellCtx,
        interaction = interaction,
        text = npcText,
        semanticAct = npcRealization.semanticAct,
        topic = npcRealization.topic,
        responsePlanID = npcRealization.responsePlanID,
        realizationFamily = npcRealization.realizationFamily,
        realizationID = npcRealization.realizationID,
        factRefs = npcRealization.groundedFactRefs,
        seed = seed,
        dueAt = current + Farewell.NPC_DELAY_MS,
        expiresAt = current + Farewell.PENDING_TTL_MS,
        eventID = seed .. ":npc",
    }
    return true, "scheduled"
end

function Farewell.Pump(current)
    current = tonumber(current) or now()
    local index
    local item
    for index = #pending, 1, -1 do
        item = pending[index]
        if current >= item.dueAt then
            table.remove(pending, index)
            if current <= item.expiresAt and not activeFor(item.npcID) then
                deliver(item, current)
            end
        end
    end
end

function Farewell.Reset()
    pending = {}
    recent = {}
    lastPlayerFarewellAt = -math.huge
    return true
end

if not Farewell.TickRegistered then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
            or (ok and type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pnc.conversation_farewell", function() Farewell.Pump() end, { priority = 67 })
        Farewell.TickRegistered = true
    end
end

return Farewell
