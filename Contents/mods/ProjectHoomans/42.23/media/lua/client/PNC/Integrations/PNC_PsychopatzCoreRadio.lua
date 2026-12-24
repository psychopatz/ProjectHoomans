-- Requiring the host here makes the integration deterministic even when the
-- engine's automatic client-file order changes between Build 42 revisions.
require "PsychopatzCore/UI/Radio/PsychopatzRadioSignalHost"

PNC = PNC or {}

local RadioActions = PsychopatzCore and PsychopatzCore.RadioActions
local RadioDeviceState = PsychopatzCore and PsychopatzCore.RadioDeviceState
local Message = PsychopatzCore and PsychopatzCore.Conversation
    and PsychopatzCore.Conversation.Message
if not Message then
    pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationMessage")
    Message = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Message
end

PNC.RadioDiscoveryPresentation = PNC.RadioDiscoveryPresentation or {}
local Presentation = PNC.RadioDiscoveryPresentation
Presentation.lastNotificationID = Presentation.lastNotificationID or nil
Presentation.pendingBroadcasts = Presentation.pendingBroadcasts or {}
Presentation.pendingNotificationIDs = Presentation.pendingNotificationIDs or {}

local MAX_PENDING_BROADCASTS = 4

local function nowMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    local time = getGameTime and getGameTime() or nil
    if time and time.getWorldAgeHours then
        return (tonumber(time:getWorldAgeHours()) or 0) * 3600000
    end
    return 0
end

local function lineSpacingMs()
    local settings = PNC.Sandbox
    if settings and type(settings.RadioDiscoveryLineSpacingSeconds) == "function" then
        return math.max(0, tonumber(settings.RadioDiscoveryLineSpacingSeconds())
            or 2) * 1000
    end
    return 2000
end

local function tr(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function activeRadio()
    if not RadioDeviceState
        or type(RadioDeviceState.FindAudiblePlayerDevice) ~= "function"
    then
        return true
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player then return false end
    local ok, device = pcall(
        RadioDeviceState.FindAudiblePlayerDevice, player
    )
    return ok and device ~= nil
end

local function broadcastLineText(value)
    value = type(value) == "table" and value.text or value
    value = tostring(value or "")
    value = string.gsub(value, "<[^>]+>", "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local FALLBACK_RADIO_VOICE_SLOTS = {
    "VoiceFemale:0",
    "VoiceMale:0",
    "VoiceFemale:1",
    "VoiceMale:1",
    "VoiceFemale:2",
    "VoiceMale:2",
    "VoiceFemale:3",
    "VoiceMale:3",
}

local function fallbackVoiceSlot(speakerID)
    speakerID = tostring(speakerID or "")
    if string.sub(speakerID, 1, 6) == "radio:" then
        return "VoiceMale:0"
    end
    local hash = 0
    for index = 1, #speakerID do
        hash = (hash * 31 + (string.byte(speakerID, index) or 0))
            % #FALLBACK_RADIO_VOICE_SLOTS
    end
    return FALLBACK_RADIO_VOICE_SLOTS[hash + 1]
end

local function voiceBindingFor(speakerID)
    local gateway = PNC and PNC.VoiceGateway or nil
    if gateway and type(gateway.GetNPCBinding) == "function" then
        local ok, binding = pcall(gateway.GetNPCBinding, speakerID)
        if ok and type(binding) == "table"
            and tostring(binding.slot or "") ~= ""
        then
            return binding
        end
    end
    return {
        npc_uuid = speakerID,
        slot = fallbackVoiceSlot(speakerID),
        pitch = 0,
    }
end

local function speakerForLine(broadcast, line, notificationID)
    local role = type(line) == "table"
        and (line.speakerRole or line.speaker_role) or nil
    role = tostring(role or "primary")
    local speakerID = type(line) == "table"
        and (line.speakerNPCID or line.speakerID or line.speaker_id) or nil
    if not speakerID then
        speakerID = role == "secondary"
            and broadcast.secondarySpeakerNPCID or broadcast.speakerNPCID
    end
    speakerID = tostring(speakerID or "")
    if speakerID == "" then
        speakerID = "radio:" .. notificationID .. ":" .. role
    end
    return role, speakerID
end

local function publishBroadcastLine(item, line)
    local broadcast = item.broadcast
    local notificationID = item.notificationID
    local text = broadcastLineText(line)
    if text == "" then return false end
    local speakerRole, speakerID = speakerForLine(
        broadcast, line, notificationID
    )
    local messageID = "radio-broadcast:" .. notificationID
        .. ":" .. tostring(item.index)
    Message.Publish(Message.New({
        messageID = messageID,
        conversationID = "radio:" .. notificationID,
        sequence = item.index,
        speaker = "npc",
        speakerID = speakerID,
        speakerKind = "npc",
        npcUUID = speakerID,
        namespace = "ProjectHoomans.Radio",
        text = text,
        payload = {
            text = text,
            style = "radio_broadcast",
            speakerRole = speakerRole,
        },
        source = {
            kind = "radio_broadcast",
            channel = "radio",
            requestID = notificationID,
        },
        voiceBinding = voiceBindingFor(speakerID),
        presentationState = {
            conversationUI = false,
            nameplate = false,
            tts = true,
            speech = item.speech,
        },
    }))
    return true
end

function Presentation.Update()
    local queue = Presentation.pendingBroadcasts
    local item = queue[1]
    if not item then return false end
    local at = nowMs()
    if at < (tonumber(item.nextAt) or 0) then return false end
    if not activeRadio() then
        Presentation.pendingNotificationIDs[item.notificationID] = nil
        table.remove(queue, 1)
        return false
    end
    local line = item.lines[item.index]
    if line then publishBroadcastLine(item, line) end
    item.index = item.index + 1
    if item.index > #item.lines then
        Presentation.pendingNotificationIDs[item.notificationID] = nil
        table.remove(queue, 1)
    else
        item.nextAt = at + lineSpacingMs()
    end
    return true
end

function Presentation.PlayBroadcast(payload)
    local result = payload and payload.result or nil
    local broadcast = result and result.radioBroadcast or nil
    local notificationID = result and tostring(result.notificationID or "")
    local eventType = result and result.eventType
        or broadcast and broadcast.eventType or "discovery"
    local isAmbient = eventType == "ambient"
    if not Message or type(Message.New) ~= "function"
        or type(Message.Publish) ~= "function"
        or type(broadcast) ~= "table"
        or type(broadcast.lines) ~= "table"
        or notificationID == ""
        or not activeRadio()
        or Presentation.pendingNotificationIDs[notificationID]
        or #Presentation.pendingBroadcasts >= MAX_PENDING_BROADCASTS
    then
        return false
    end
    if isAmbient then
        for _, pending in ipairs(Presentation.pendingBroadcasts) do
            if pending.eventType == "ambient" then return false end
        end
    end
    local speech = type(broadcast.speech) == "table"
        and broadcast.speech or {
            effect_profile = "radio",
            environment = "normal",
            intensity = 0.85,
        }
    -- Make the non-overlap contract explicit for the Core/PBrainZ bridge;
    -- the client queue below also prevents a burst before the bridge sees it.
    if speech.mode == nil then speech.mode = "RESPONSE" end
    if speech.allow_overlap == nil then speech.allow_overlap = false end
    if speech.can_interrupt == nil then speech.can_interrupt = false end
    local lines = {}
    for _, line in ipairs(broadcast.lines) do
        if broadcastLineText(line) ~= "" then
            lines[#lines + 1] = line
        end
    end
    if #lines == 0 then return false end
    Presentation.pendingNotificationIDs[notificationID] = true
    local item = {
        broadcast = broadcast,
        lines = lines,
        eventType = eventType,
        notificationID = notificationID,
        speech = speech,
        index = 1,
        nextAt = nowMs(),
    }
    if isAmbient then
        Presentation.pendingBroadcasts[#Presentation.pendingBroadcasts + 1] = item
    else
        table.insert(Presentation.pendingBroadcasts, 1, item)
    end
    -- Deliver the first line immediately; subsequent lines are serialized on
    -- the game tick so one discovery cannot create a TTS burst.
    Presentation.Update()
    return true
end

local function noticeKey(result)
    if (tonumber(result.phase) or 0) >= 2 then
        return result.kind == "settlement"
            and "UI_PNC_DiscoveryLocatedSettlement"
            or "UI_PNC_DiscoveryLocatedMobileGroup"
    end
    if result.kind == "settlement" then
        return "UI_PNC_DiscoveryFoundSettlement"
    end
    local groupType = string.upper(tostring(result.groupType or ""))
    if groupType == "REFUGEE" then
        return "UI_PNC_DiscoveryFoundRefugees"
    elseif groupType == "LOOTER" then
        return "UI_PNC_DiscoveryFoundLooters"
    elseif groupType == "TRADER" then
        return "UI_PNC_DiscoveryFoundTraders"
    end
    return "UI_PNC_DiscoveryFoundMobileGroup"
end

function Presentation.ShowResult(payload)
    local result = payload and payload.result
    local notificationID = result and tostring(result.notificationID or "")
    if not result or result.ok ~= true or notificationID == ""
        or notificationID == Presentation.lastNotificationID
    then return false end
    Presentation.lastNotificationID = notificationID
    if result.eventType == "ambient" then
        return Presentation.PlayBroadcast(payload)
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player or not HaloTextHelper
        or not HaloTextHelper.addTextWithArrow
    then return false end
    local key = noticeKey(result)
    HaloTextHelper.addTextWithArrow(
        player, tr(key, "Radio signal discovered"), true,
        HaloTextHelper.getColorGreen()
    )
    if result.factionRevealed == true then
        HaloTextHelper.addTextWithArrow(
            player,
            tr("UI_PNC_DiscoveryFactionLearned", "Radio faction identified"),
            true, HaloTextHelper.getColorGreen()
        )
    end
    Presentation.PlayBroadcast(payload)
    return true
end

local function resetPresentationQueue()
    Presentation.pendingBroadcasts = {}
    Presentation.pendingNotificationIDs = {}
end

if Events and Events.OnResetLua and Events.OnResetLua.Add
    and not Presentation._resetHookInstalled
then
    Events.OnResetLua.Add(resetPresentationQueue)
    if Events.OnMainMenuEnter and Events.OnMainMenuEnter.Add then
        Events.OnMainMenuEnter.Add(resetPresentationQueue)
    end
    Presentation._resetHookInstalled = true
end

if not Presentation._tickInstalled then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pnc.radio_broadcast_queue", Presentation.Update, {
            priority = 95,
            isActive = function()
                return #(Presentation.pendingBroadcasts or {}) > 0
            end,
        })
        Presentation._tickInstalled = true
    elseif Events and Events.OnTick and Events.OnTick.Add then
        Events.OnTick.Add(Presentation.Update)
        Presentation._tickInstalled = true
    end
end

local function buildInteractiveEphemeralSpec(entry, context, _radioWindow, sigMeta)
    if type(entry) ~= "table" or entry.ownerModID ~= "ProjectHoomans" then return nil end
    local eph = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals or nil
    local payload = type(entry.payload) == "table" and entry.payload or {}
    local gType = string.upper(tostring(payload.groupType or entry.kind or ""))
    local cat = tostring(entry.category or "chatter")
    local locText = (sigMeta and sigMeta.bearing and sigMeta.distBand and sigMeta.bearing ~= "HERE")
        and (tostring(sigMeta.distBand) .. " " .. tostring(sigMeta.bearing) .. " of you")
        or (tonumber(entry.x) and tonumber(entry.y)
            and string.format("grid %d, %d", math.floor(entry.x / 100), math.floor(entry.y / 100))
            or "somewhere nearby")

    if cat == "ambient" then
        return {
            speakerName = "Open Channel",
            choices = {
                {
                    id = "pnc.eph.break_in",
                    text = "Break in: who's on this frequency?",
                    utterance = "Break in - who's talking on this channel?",
                    order = 10,
                    response = "...Wait, someone's listening! Kill the mic, switch frequencies! *click*",
                    close = true,
                },
                {
                    id = "pnc.eph.leave",
                    text = "Leave frequency",
                    isFarewell = true,
                    close = true,
                    order = 99,
                },
            },
            onSubmit = function()
                return "Who the hell is that?! Switching bands - stay off this line! *click*", true
            end,
        }
    end

    if gType == "LOOTER" or gType == "LOOTER_ACTIVITY" then
        return {
            speakerName = "Unknown Caller",
            choices = {
                {
                    id = "pnc.eph.looter_question",
                    text = "Sounds sketchy - who runs your camp?",
                    utterance = "Free supplies? Sounds like a setup. Who are you with?",
                    order = 10,
                    response = "Don't ask questions if you want food. Come alone or don't bother showing up.",
                },
                {
                    id = "pnc.eph.looter_lock",
                    text = "Keep talking - locking your signal.",
                    utterance = "Alright, tell me how to get there.",
                    order = 20,
                    response = function()
                        if eph and type(eph.SendServerAction) == "function" then
                            eph.SendServerAction(entry, "triangulate", nil, context and context.player)
                        end
                        return "Signal triangulated (" .. locText .. "). Map updated - stay sharp if you go."
                    end,
                },
                {
                    id = "pnc.eph.looter_hangup",
                    text = "Nice try. Stay off this band.",
                    utterance = "Save the trap for someone else.",
                    isFarewell = true,
                    close = true,
                    order = 99,
                },
            },
            onSubmit = function()
                if eph and type(eph.SendServerAction) == "function" then
                    eph.SendServerAction(entry, "triangulate", nil, context and context.player)
                end
                return "Heh... talk all you want. If you've got gear, come see us " .. locText .. ". *click*", false
            end,
        }
    end

    if cat == "sos" or gType == "REFUGEE" or gType == "COLONIST_SOS" then
        local callerName = (payload.npcName and tostring(payload.npcName) ~= "")
            and tostring(payload.npcName) or "Distress Caller"
        return {
            speakerName = callerName,
            choices = {
                {
                    id = "pnc.eph.sos_coords",
                    text = "Copy - send your exact coordinates.",
                    utterance = "I read you - send me your exact position.",
                    order = 10,
                    response = function()
                        if eph and type(eph.SendServerAction) == "function" then
                            eph.SendServerAction(entry, "triangulate", nil, context and context.player)
                        end
                        return "Sending our fix now - we're " .. locText .. ". Please hurry! (Map updated)"
                    end,
                },
                {
                    id = "pnc.eph.sos_needs",
                    text = "Who's speaking? What do you need?",
                    utterance = "Who is this? What's your situation?",
                    order = 15,
                    response = "We're low on bandages, food, and ammo - got pinned down moving through " .. locText .. ".",
                },
                {
                    id = "pnc.eph.sos_omw",
                    text = "Hold tight, I'm on my way.",
                    utterance = "Hang on, I'm heading toward your coordinates.",
                    order = 20,
                    response = function()
                        if eph and type(eph.SendServerAction) == "function" then
                            eph.SendServerAction(entry, "triangulate", { acknowledged = true }, context and context.player)
                        end
                        return "Thank God... we'll keep our heads down and watch for you. Stay safe!"
                    end,
                },
                {
                    id = "pnc.eph.sos_leave",
                    text = "Can't help right now.",
                    isFarewell = true,
                    close = true,
                    order = 99,
                },
            },
            onSubmit = function()
                if eph and type(eph.SendServerAction) == "function" then
                    eph.SendServerAction(entry, "triangulate", nil, context and context.player)
                end
                return "Copy - we're holding out " .. locText .. ". Marking it on your map if you can reach us!", false
            end,
        }
    end

    return {
        speakerName = "Unknown Voice",
        choices = {
            {
                id = "pnc.eph.disc_locate",
                text = "Friendly on the road - where are you?",
                utterance = "Friendly survivor here - what's your location?",
                order = 10,
                response = function()
                    if eph and type(eph.SendServerAction) == "function" then
                        eph.SendServerAction(entry, "triangulate", nil, context and context.player)
                    end
                    return "We're operating " .. locText .. ". Weapons lowered if you come by. (Map updated)"
                end,
            },
            {
                id = "pnc.eph.disc_news",
                text = "Any road news?",
                utterance = "Anything I should watch out for on the roads?",
                order = 15,
                response = "Keep your eyes peeled around " .. locText .. " - dead have been drifting along the highway.",
            },
            {
                id = "pnc.eph.disc_leave",
                text = "Copy, stay safe.",
                isFarewell = true,
                close = true,
                order = 99,
            },
        },
        onSubmit = function()
            if eph and type(eph.SendServerAction) == "function" then
                eph.SendServerAction(entry, "triangulate", nil, context and context.player)
            end
            return "Read you loud and clear - we're " .. locText .. ". Keep this channel handy.", false
        end,
    }
end

-- Unified scannable ephemeral radio intercept hook:
-- Opens interactive inline radio UI via RegisterInteractiveHandler, plays
-- voiced TTS lines via Presentation.PlayBroadcast, and publishes heard intel
-- into Core WorldKnowledge (respecting headphone privacy).
local okEph, EphemeralSignals = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals")
if okEph and type(EphemeralSignals) == "table"
    and type(EphemeralSignals.RegisterClientInterceptListener) == "function"
    and not Presentation._ephemeralListenerInstalled
then
    Presentation._ephemeralListenerInstalled = true
    if type(EphemeralSignals.RegisterInteractiveHandler) == "function" then
        EphemeralSignals.RegisterInteractiveHandler("projecthoomans.ephemeral_radio", buildInteractiveEphemeralSpec)
    end
    EphemeralSignals.RegisterClientInterceptListener("projecthoomans.radio_presentation", function(entry, ctx)
        if type(entry) ~= "table" or entry.ownerModID ~= "ProjectHoomans" then return end
        Presentation.PlayBroadcast({
            result = {
                notificationID = "eph:" .. tostring(entry.id),
                eventType = entry.category == "ambient" and "ambient" or "discovery",
                radioBroadcast = {
                    lines = entry.lines,
                    speakerNPCID = entry.speakerNPCID,
                    secondarySpeakerNPCID = entry.secondarySpeakerNPCID,
                    eventType = entry.category == "ambient" and "ambient" or "discovery",
                },
            },
        })
        local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if wkg and type(wkg.Publish) == "function" and entry.category ~= "ambient" then
            local gt = type(getGameTime) == "function" and getGameTime() or nil
            local nowHours = (gt and type(gt.getWorldAgeHours) == "function" and tonumber(gt:getWorldAgeHours())) or 0
            local factID = "fact:pnc:radio:" .. tostring(entry.id)
            pcall(wkg.Publish, {
                id = factID,
                kind = "radio." .. tostring(entry.kind or entry.category or "intercept"),
                provenance = "radio",
                occurredAt = nowHours,
                observedAt = nowHours,
                ttlHours = 24,
                salience = entry.category == "sos" and 0.90 or 0.72,
                payload = {
                    headline = entry.title,
                    storyLabel = entry.summary,
                    x = entry.x,
                    y = entry.y,
                    worldHour = nowHours,
                },
            })
            local dd = ctx and ctx.deviceData or nil
            local hp = dd and type(dd.getHeadphoneType) == "function"
                and (tonumber(select(2, pcall(dd.getHeadphoneType, dd))) or -1) or -1
            if hp < 0 and type(wkg.Acquire) == "function"
                and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function"
                and ctx and ctx.player and type(ctx.player.getX) == "function"
            then
                local px, py = tonumber(ctx.player:getX()), tonumber(ctx.player:getY())
                if px and py then
                    for _, rec in ipairs(PNC.SpatialIndex.QueryNPCs(px, py, 8) or {}) do
                        if type(rec) == "table" and rec.alive ~= false and rec.id then
                            pcall(wkg.Acquire, rec.id, factID, { provenance = "radio" })
                        end
                    end
                end
            end
        end
    end)
end

return RadioActions
