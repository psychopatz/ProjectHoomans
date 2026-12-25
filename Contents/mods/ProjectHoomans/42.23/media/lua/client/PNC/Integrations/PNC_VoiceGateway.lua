-- Project Hoomans' adapter for the mod-agnostic PsychopatzCore voice stream.
-- Core owns transport and lifecycle; this file only resolves Hoomans' NPC
-- body/profile into the compact binding understood by PBrainZ.

require "PsychopatzCore/Voice/PsychopatzVoiceGateway"
require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
require "PNC/Audio/PNC_NPCVoice"
pcall(require, "PsychopatzCore/UI/PsychopatzAudioSettings")

PNC = PNC or {}
PNC.VoiceGateway = PNC.VoiceGateway or {}

local Adapter = PNC.VoiceGateway
local Gateway = PsychopatzCore and PsychopatzCore.VoiceGateway
local registered = false

local function trim(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function activeEntry(message)
    local conversation = PsychopatzCore and PsychopatzCore.Conversation
    local view = conversation and conversation.instance or nil
    local session = view and view.session or nil
    if not view or not session then return nil end
    local context = view.spec and view.spec.context or nil
    local source = type(message and message.source) == "table"
        and message.source or nil
    local sceneID = source and trim(source.sceneID or source.sessionID) or ""
    local msgConvID = trim(message and message.conversationID)
    local sessConvID = trim(session.conversationID)
    local matchesConv = sessConvID ~= "" and sessConvID == msgConvID
    local matchesScene = sceneID ~= ""
        and context and trim(context.sceneID) == sceneID
    if not matchesConv and not matchesScene then
        return nil
    end
    return context and context.entry or nil
end

local function liveBody(npcID)
    local registry = PNC and PNC.Registry or nil
    if not registry or type(registry.GetLiveZombie) ~= "function" then return nil end
    return registry.GetLiveZombie(npcID)
end

local function snapshot(npcID, entry)
    if entry and type(entry.snapshot) == "table" then return entry.snapshot end
    if entry and type(entry.record) == "table" then return entry.record end
    local state = PNC and PNC.Network and PNC.Network.ClientState or nil
    local snapshots = state and state.snapshots or nil
    return snapshots and snapshots[tostring(npcID)] or nil
end

local function profileFor(message)
    local npcID = tostring(message and (message.npcUUID or message.speakerID) or "")
    if npcID == "" then return nil end
    local entry = activeEntry(message)
    local body = entry and (entry.zombie or entry.body) or nil
    body = body or liveBody(npcID)
    local sourceSnapshot = snapshot(npcID, entry)
    -- A replicated MP NPC can have a valid identity/voice snapshot before its
    -- local zombie body is materialized. NPCVoice.GetProfile supports that
    -- client-only case and lets the bridge carry a stable voice binding.
    if not body and not sourceSnapshot then return nil end
    local voice = PNC and PNC.NPCVoice or nil
    if not voice or type(voice.GetProfile) ~= "function" then return nil end
    local ok, profile = pcall(voice.GetProfile, sourceSnapshot, body)
    if not ok or type(profile) ~= "table" then return nil end
    local prefix = trim(profile.prefix)
    local voiceType = tonumber(profile.voiceType)
    if prefix == "" or voiceType == nil then return nil end
    return {
        npc_uuid = npcID,
        slot = prefix .. ":" .. tostring(math.floor(voiceType)),
        pitch = tonumber(profile.pitch) or 0,
    }
end

local function playerProfileFor(message)
    local coreProfile = PsychopatzCore and PsychopatzCore.Voice
        and PsychopatzCore.Voice.Profile or nil
    if not coreProfile or type(coreProfile.GetForPlayer) ~= "function" then return nil end
    local ok, profile = pcall(coreProfile.GetForPlayer, message)
    if not ok or type(profile) ~= "table" then return nil end
    local playerID = trim(profile.player_uuid or profile.speaker_id)
    local slot = trim(profile.slot)
    if playerID == "" or slot == "" then return nil end
    return {
        speaker_id = playerID,
        speaker_kind = "player",
        player_uuid = playerID,
        slot = slot,
        pitch = tonumber(profile.pitch) or 0,
    }
end

local function playerSpeechEnabled()
    local audio = PsychopatzCore and PsychopatzCore.Audio or nil
    if not audio or type(audio.IsPlayerSpeechEnabled) ~= "function" then
        return false
    end
    local ok, enabled = pcall(audio.IsPlayerSpeechEnabled)
    return ok and enabled == true
end

local function speechFor(message)
    local state = type(message and message.presentationState) == "table"
        and message.presentationState or {}
    local source = type(message and message.source) == "table"
        and message.source or {}
    local requested = state.speech or state.speechPolicy
    local isScene = trim(source.lane) == "scene"
        or trim(source.channel) == "interaction_scene"
        or trim(source.sceneID) ~= ""
    local speech = {
        mode = "RESPONSE",
        allow_overlap = false,
        can_interrupt = false,
    }
    if isScene then
        speech.priority = tonumber(source.priority) or 80
    elseif tonumber(source.priority) ~= nil then
        speech.priority = tonumber(source.priority)
    end
    if type(requested) ~= "table" then return speech end
    local fields = {
        "effect_profile", "effectProfile",
        "audio_effect_profile", "audioEffectProfile",
        "environment", "audio_environment", "audioEnvironment",
        "intensity", "effect_intensity", "effectIntensity",
    }
    for index = 1, #fields do
        local key = fields[index]
        local value = requested[key]
        if type(value) == "string"
            or type(value) == "number"
            or type(value) == "boolean"
        then
            speech[key] = value
        end
    end
    return speech
end

local function brainAvailable()
    if not Gateway or type(Gateway.IsBridgeReady) ~= "function" then
        return false
    end
    local ok, ready = pcall(Gateway.IsBridgeReady)
    return ok and ready == true
end

local function sourceChannel(message)
    local source = message and message.source
    return type(source) == "table" and trim(source.channel) or ""
end

local function accepts(message)
    if type(message) ~= "table" then return false end
    local speakerKind = string.lower(tostring(
        message.speakerKind or message.speaker or "npc"
    ))
    if speakerKind == "player" then
        if not playerSpeechEnabled() or not brainAvailable() then return false end
    elseif speakerKind ~= "npc" then
        return false
    end
    if trim(message.text) == "" then return false end
    local state = type(message.presentationState) == "table"
        and message.presentationState or {}
    if state.tts == false then return false end
    -- These are already managed by the earlier LLM TTS callbacks. This guard
    -- makes the Core stream safe while an older PBrainZ is still in use.
    local channel = sourceChannel(message)
    return channel ~= "tts" and channel ~= "tts_detached"
        and message.ttsManaged ~= true
end

local function enrich(message)
    local speakerKind = string.lower(tostring(
        message.speakerKind or message.speaker or "npc"
    ))
    local binding = speakerKind == "player"
        and playerProfileFor(message) or profileFor(message)
    if not binding then return {} end
    return {
        voice_binding = binding,
        speech = speechFor(message),
    }
end

local function bridgeConfigured()
    return brainAvailable()
end

function Adapter.IsBrainAvailable()
    return brainAvailable()
end

function Adapter.GetNPCBinding(npcID)
    npcID = trim(npcID)
    if npcID == "" then return nil end
    return profileFor({
        npcUUID = npcID,
        speakerID = npcID,
    })
end

function Adapter.Register()
    if registered then return true end
    if not bridgeConfigured() then return false, "bridge_disabled" end
    if not Gateway or type(Gateway.RegisterSource) ~= "function" then
        return false, "core_voice_gateway_unavailable"
    end
    local ok, reason = Gateway.RegisterSource("ProjectHoomans", {
        filter = accepts,
        enrich = enrich,
        bufferUntilReady = true,
        pendingTTL = 15000,
        externalTick = true,
    })
    registered = ok == true
    return ok, reason
end

function Adapter.Sync()
    if bridgeConfigured() then return Adapter.Register() end
    if registered then return Adapter.Unregister() end
    return false, "bridge_disabled"
end

function Adapter.Update()
    return Gateway and Gateway.Update and Gateway.Update() or false
end

function Adapter.Unregister()
    local result = Gateway and Gateway.UnregisterSource
        and Gateway.UnregisterSource("ProjectHoomans") or false
    registered = false
    return result
end

Adapter.Register()

return Adapter
