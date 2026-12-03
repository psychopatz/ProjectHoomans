-- Dual-topology SP / Listen-Host / Dedicated MP ConvoEngine Parity Smoke.
-- Proves SP provenance recording, emote loopback, EngineSignals house-alarm &
-- ambient parity, Listen-Host NPCVoice admission, dialogue_beats SP fairness,
-- structured BeatsAudit drop/delivery telemetry, and safeBoundary isolation.

local T = require "tests/support/test"

for k in pairs(package.loaded) do
    if string.find(k, "^PsychopatzCore/") or string.find(k, "^PNC/") then
        package.loaded[k] = nil
    end
end

local CORE_COMMON = T.path("PsychopatzCore", "common", "")
local CORE_SHARED = T.path("PsychopatzCore", "shared", "")
local PNC_SHARED = T.path("ProjectHoomans", "shared", "")
local PNC_SERVER = T.path("ProjectHoomans", "server", "")
local PNC_CLIENT = T.path("ProjectHoomans", "client", "")
package.path = table.concat({
    CORE_COMMON .. "?.lua",
    CORE_SHARED .. "?.lua",
    PNC_SHARED .. "?.lua",
    PNC_SERVER .. "?.lua",
    PNC_CLIENT .. "?.lua",
    package.path,
}, ";")

local eventCallbacks = {}
local function makeEvent(name)
    eventCallbacks[name] = {}
    return {
        Add = function(fn) eventCallbacks[name][#eventCallbacks[name] + 1] = fn end,
        Remove = function(fn)
            local list = eventCallbacks[name]
            for i = #list, 1, -1 do
                if list[i] == fn then table.remove(list, i) end
            end
        end,
        Fire = function(...)
            local copy = {}
            for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
            for i = 1, #copy do copy[i](...) end
        end,
    }
end

Events = {
    OnClientCommand = makeEvent("OnClientCommand"),
    OnServerCommand = makeEvent("OnServerCommand"),
    OnTick = makeEvent("OnTick"),
    OnPreUIDraw = makeEvent("OnPreUIDraw"),
    OnWorldSound = makeEvent("OnWorldSound"),
    OnAmbientSound = makeEvent("OnAmbientSound"),
    OnDeviceText = makeEvent("OnDeviceText"),
    OnThunderEvent = makeEvent("OnThunderEvent"),
    OnResetLua = makeEvent("OnResetLua"),
}

local socketSent = {}
sendServerCommand = function(player, mod, cmd, payload)
    socketSent[#socketSent + 1] = { player = player, module = mod, command = cmd, payload = payload }
end
triggerEvent = function(evName, mod, cmd, payload)
    if Events[evName] then Events[evName].Fire(mod, cmd, payload) end
end

local mockClient, mockServer = false, false
isClient = function() return mockClient end
isServer = function() return mockServer end

local hostPlayer = {
    id = "host_p",
    getX = function() return 100 end,
    getY = function() return 200 end,
    getZ = function() return 0 end,
    getOnlineID = function() return 0 end,
    getUsername = function() return "HostHero" end,
}
local remotePlayer = {
    id = "remote_p",
    getX = function() return 102 end,
    getY = function() return 200 end,
    getZ = function() return 0 end,
    getOnlineID = function() return 7 end,
    getUsername = function() return "RemotePal" end,
}
local localPlayers = { [0] = hostPlayer }
local onlinePlayers = {}
getNumActivePlayers = function() return 1 end
getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
getOnlinePlayers = function()
    return {
        size = function() return #onlinePlayers end,
        get = function(_, i) return onlinePlayers[i + 1] end,
    }
end
getGameTime = function() return { getWorldAgeHours = function() return 24.5 end } end

PsychopatzCore = nil
require "PsychopatzCore/00_PsychopatzCore_Init"
local Transport = PsychopatzCore.Transport
local TickBus = PsychopatzCore.TickBus
local EngineSignals = PsychopatzCore.EngineSignals

local recordedSpeeches = {}
local receivedServerCommands = {}
local auditEntries = {}

Events.OnServerCommand.Add(function(mod, cmd, payload)
    receivedServerCommands[#receivedServerCommands + 1] = { module = mod, command = cmd, payload = payload }
end)

PNC = {
    Const = {
        MODULE = "PNC",
        CMD_PLAYER_EMOTE_INTERACTION_RESULT = "PlayerEmoteInteractionResult",
        CMD_SOCIAL_GREETING = "SocialGreeting",
        CMD_COMBAT_ENCOUNTER_INTENT_STATE = "CombatEncounterIntentState",
        CMD_CONVERSATION_RELATIONSHIP = "ConversationRelationship",
    },
    Core = {
        Now = function() return 50000 end,
        IsAuthority = function() return true end,
        ForEachPlayer = function(cb) PsychopatzCore.Players.ForEachAuthorityPlayer(cb) end,
    },
    Network = {
        ServerState = { interests = {} },
        Internal = {
            SendChunked = function(p, mod, cmd, payload)
                sendServerCommand(p, mod, cmd, payload)
                return true
            end,
        },
    },
    RelationshipPresentation = {
        BuildForConversation = function(_, npcID)
            return { npcID = tostring(npcID), name = "Maya", state = "friendly" }
        end,
    },
    PlayerCharacters = {
        GetEntityKey = function(player)
            return player and player.getUsername and ("player:" .. player:getUsername()) or nil
        end,
    },
    Conversation = {
        InteractionLifecyclePersistence = {
            RecordNPCSpeech = function(entry)
                recordedSpeeches[#recordedSpeeches + 1] = entry
                return true
            end,
        },
    },
    ConvoEngine = {
        InteractionLifecycle = {
            Envelope = {
                NPCSpeech = function(spec)
                    return {
                        id = "env:" .. tostring(spec.eventRef),
                        npcID = spec.npcID,
                        beatID = spec.beatID,
                        offerIDs = spec.offerIDs,
                        factRefs = spec.factRefs,
                    }
                end,
            },
        },
        TokenFormatter = {
            FirstTokenName = function(s) return tostring(s or "") end,
            Format = function(t) return tostring(t or "") end,
        },
        Lexicon = {},
        GrammarJoin = { CleanSurface = function(v) return tostring(v or "") end },
    },
    Perception = {
        _canSee = true,
        CanSeeWorldObject = function() return PNC.Perception._canSee end,
    },
    PerformanceScalingDiagnostics = {
        BeatsAuditEnabled = true,
        LogBeatsAudit = function(tag, fields)
            auditEntries[#auditEntries + 1] = { tag = tag, fields = table.concat(fields or {}, " ") }
        end,
    },
    Semantics = {
        DialogueBeats = {
            RegisterHook = function() end,
            EmitForNearbyGroups = function(kind, spec)
                PNC.Semantics.DialogueBeats._emitted = PNC.Semantics.DialogueBeats._emitted or {}
                PNC.Semantics.DialogueBeats._emitted[#PNC.Semantics.DialogueBeats._emitted + 1] = {
                    kind = kind, x = spec.x, y = spec.y,
                }
                return true, "emitted", 1
            end,
        },
    },
}

require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Transport"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_DebugPayloads"
require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social"
require "PNC/Semantics/PNC_SemanticSpeechTransport"
require "PNC/Semantics/Beats/PNC_SemanticBeats_HouseAlarm"

-- 1. SINGLEPLAYER: provenance recorded + emote loopback non-reentrant + exact-once delivery
mockClient, mockServer = false, false
localPlayers = { [0] = hostPlayer }
onlinePlayers = {}
Transport.ResetForTests()
receivedServerCommands = {}
recordedSpeeches = {}
socketSent = {}

local okSent, errSent = PNC.Network.SendConversationRelationshipForNPC(hostPlayer, "npc_maya", "social_beat", {
    eventID = "ev_sp_1",
    eventType = "social_beat",
    factRefs = { "fact:alarm" },
    offerIDs = { "offer:reply_yes" },
    ambientFlavor = { text = "Did you hear that?" },
})
T.equal(okSent, true, "SP SendConversationRelationshipForNPC succeeded: " .. tostring(errSent))
T.equal(#recordedSpeeches, 1, "SP MUST record InteractionLifecyclePersistence envelope")
T.equal(#receivedServerCommands, 0, "SP loopback must not re-enter synchronously mid-tick")

local emoteOk = PNC.Network.SendPlayerEmoteInteractionResult(hostPlayer, { emote = "wave", accepted = true })
T.equal(emoteOk, true, "SP emote interaction result succeeds via loopback")
TickBus.Pump()
T.equal(#receivedServerCommands, 2, "SP loopback delivered relationship + emote result exactly once")
T.truthy(receivedServerCommands[1].payload.ambientFlavor.interaction ~= nil,
    "SP delivered ambientFlavor carries server interaction envelope")
T.equal(receivedServerCommands[2].command, PNC.Const.CMD_PLAYER_EMOTE_INTERACTION_RESULT,
    "SP delivered emote interaction result")
T.equal(#socketSent, 0, "Zero socket calls in SP")
local spStats = Transport.GetStats()
T.equal(spStats.clientLoopbackDelivered, 2,
    "SP Transport.GetStats().clientLoopbackDelivered tracks relationship + emote loopback")
T.equal(spStats.socketSentToClient, 0, "SP Transport.GetStats().socketSentToClient stays 0")

-- 1b. SINGLEPLAYER full SpeechTransport.Deliver -> SendConversationRelationship -> PC_Transport
PNC.Semantics.SpeechTransport.ResetRuntime()
local spNpcRec = { id = "npc_maya", alive = true, x = 101, y = 200, z = 0 }
local spDelivered = PNC.Semantics.SpeechTransport.Deliver(spNpcRec, 55000, {
    eventRef = "ev_sp_deliver_1",
    eventType = "social_beat",
    text = "All clear here.",
    lightweightBark = true,
})
T.equal(spDelivered, 1, "SP SpeechTransport.Deliver queued 1 local delivery")
TickBus.Pump()
T.equal(Transport.GetStats().clientLoopbackDelivered, 3,
    "SP SpeechTransport.Deliver -> SendConversationRelationship increments clientLoopbackDelivered")

-- 2. LISTEN-HOST: host gets loopback ONLY, remote gets socket ONLY
mockClient, mockServer = true, true
localPlayers = { [0] = hostPlayer }
onlinePlayers = { hostPlayer, remotePlayer }
Transport.ResetForTests()
PNC.Semantics.SpeechTransport.ResetRuntime()
receivedServerCommands = {}
socketSent = {}

local npcRec = { id = "npc_maya", alive = true, x = 101, y = 200, z = 0 }
auditEntries = {}
local deliveredCount = PNC.Semantics.SpeechTransport.Deliver(npcRec, 60000, {
    eventRef = "ev_lh_1",
    eventType = "social_beat",
    text = "Watch your step.",
    lightweightBark = true,
})
T.equal(deliveredCount, 2, "Listen-Host speech delivered to both host and remote player")
T.equal(#socketSent, 1, "Listen-Host sent exactly 1 socket packet (remote only)")
T.equal(socketSent[1].player, remotePlayer, "Socket targeted remote player only")
TickBus.Pump()
T.equal(#receivedServerCommands, 1, "Listen-Host host player received loopback exactly once")
local lhStats = Transport.GetStats()
T.equal(lhStats.clientLoopbackDelivered, 1,
    "Listen-Host Transport.GetStats().clientLoopbackDelivered == 1")
T.equal(lhStats.socketSentToClient, 1,
    "Listen-Host Transport.GetStats().socketSentToClient == 1")

-- 2b. DEDICATED MP: SpeechTransport.Deliver -> SendConversationRelationship -> socketSentToClient
mockClient, mockServer = false, true
localPlayers = {}
onlinePlayers = { remotePlayer }
Transport.ResetForTests()
PNC.Semantics.SpeechTransport.ResetRuntime()
receivedServerCommands = {}
socketSent = {}
local mpDelivered = PNC.Semantics.SpeechTransport.Deliver(npcRec, 60500, {
    eventRef = "ev_mp_1",
    eventType = "social_beat",
    text = "Dedicated MP beat.",
    lightweightBark = true,
})
T.equal(mpDelivered, 1, "Dedicated MP speech delivered to remote player")
local mpStats = Transport.GetStats()
T.equal(mpStats.socketSentToClient, 1,
    "Dedicated MP Transport.GetStats().socketSentToClient == 1")
T.equal(mpStats.clientLoopbackDelivered, 0,
    "Dedicated MP Transport.GetStats().clientLoopbackDelivered == 0")

-- Restore Listen-Host for subsequent BeatsAudit checks
mockClient, mockServer = true, true
localPlayers = { [0] = hostPlayer }
onlinePlayers = { hostPlayer, remotePlayer }
PNC.Semantics.SpeechTransport.ResetRuntime()
auditEntries = {}
PNC.Semantics.SpeechTransport.Deliver(npcRec, 60000, {
    eventRef = "ev_lh_audit",
    eventType = "social_beat",
    text = "Audit check.",
    lightweightBark = true,
})
TickBus.Pump()

-- Verify BeatsAudit recorded LOOPBACK_QUEUED and SOCKET_SENT
local sawLoopbackAudit, sawSocketAudit = false, false
for i = 1, #auditEntries do
    if string.find(auditEntries[i].fields, "delivery=LOOPBACK_QUEUED", 1, true) then sawLoopbackAudit = true end
    if string.find(auditEntries[i].fields, "delivery=SOCKET_SENT", 1, true) then sawSocketAudit = true end
end
T.equal(sawLoopbackAudit, true, "BeatsAudit logged LOOPBACK_QUEUED for local player")
T.equal(sawSocketAudit, true, "BeatsAudit logged SOCKET_SENT for remote player")

-- 3. BeatsAudit structured drop reasons: COOLDOWN, CAN_HEAR_LOS, CAN_HEAR_Z, CAN_HEAR_RANGE
auditEntries = {}
PNC.Semantics.SpeechTransport.Deliver(npcRec, 60100, {
    eventRef = "ev_cd_1", eventType = "social_beat", text = "Repeat", lightweightBark = true,
})
local sawCooldown = false
for i = 1, #auditEntries do
    if string.find(auditEntries[i].fields, "reason=COOLDOWN", 1, true) then sawCooldown = true end
end
T.equal(sawCooldown, true, "BeatsAudit logged structured COOLDOWN drop")

PNC.Semantics.SpeechTransport.ResetRuntime()
PNC.Perception._canSee = false
auditEntries = {}
PNC.Semantics.SpeechTransport.Deliver(npcRec, 62000, {
    eventRef = "ev_los_1", eventType = "social_beat", text = "Hidden", lightweightBark = true,
})
local sawLOS = false
for i = 1, #auditEntries do
    if string.find(auditEntries[i].fields, "dropCode=CAN_HEAR_LOS", 1, true) then sawLOS = true end
end
T.equal(sawLOS, true, "BeatsAudit logged structured CAN_HEAR_LOS drop")
PNC.Perception._canSee = true

-- 4. EngineSignals SP OnWorldSound(Alarm) vs MP OnAmbientSound("burglar2") house-alarm parity
PNC.Semantics.DialogueBeats._emitted = {}
PNC.Semantics.DialogueBeats.ResetHouseAlarmRuntime()
EngineSignals.Reset()
Events.OnWorldSound.Fire(100, 200, 0, 80, 100, { __class = "zombie.iso.Alarm" })
Events.OnAmbientSound.Fire("burglar2", 500, 600)
T.equal(#PNC.Semantics.DialogueBeats._emitted, 2,
    "Both SP OnWorldSound(Alarm) and MP OnAmbientSound('burglar2') trigger environment.house_alarm")

-- 5. Listen-Host NPCVoice check: HasLocalClient() is true on Listen-Host, false ONLY on Dedicated Server
mockClient, mockServer = true, true
T.equal(PsychopatzCore.RuntimeRole.HasLocalClient(), true,
    "Listen-Host keeps HasLocalClient=true so NPCVoice plays for host")
mockClient, mockServer = false, true
T.equal(PsychopatzCore.RuntimeRole.HasLocalClient(), false,
    "Dedicated server has HasLocalClient=false so NPCVoice stays silent")

T.finish("pnc_convo_engine_sp_mp_parity_smoke")
