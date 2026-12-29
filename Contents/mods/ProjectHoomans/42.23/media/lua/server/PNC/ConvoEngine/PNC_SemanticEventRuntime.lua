-- Domain registration: Semantics. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
require "PNC/ConvoEngine/PNC_SemanticCognitionEvidence"
-- [inlined from PNC_SemanticEngineEvents_Server.lua]
-- Server adapter for authoritative engine notifications.
--
-- The detector remains owned by PsychopatzCore and social combat keeps its
-- own consumer. This adapter has a separate consumer ID and only publishes a
-- bounded semantic event; it does not mutate relationship state or dispatch
-- gameplay commands.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Events = PNC.ConvoEngine.EngineEvents
    or require "PNC/ConvoEngine/PNC_SemanticEngineEvents"
local Detector = require
    "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector"

local function call(object, method, ...)
    if not object or not object[method] then return nil end
    local ok, value = pcall(object[method], object, ...)
    return ok and value or nil
end

local function playerKey(player)
    local value = call(player, "getOnlineID")
        or call(player, "getUsername")
    value = tostring(value or "")
    return value ~= "" and value or "unknown"
end

local function worldAgeHours()
    if type(getGameTime) ~= "function" then return nil end
    local gameTime = getGameTime()
    return tonumber(call(gameTime, "getWorldAgeHours"))
end

local function onServerKill(killer, zombie, context)
    local nativeKills = tonumber(call(killer, "getZombieKills"))
    local zombieID = call(zombie, "getOnlineID")
    return Events.Publish("engine:zombie_killed", {
        actorKey = playerKey(killer),
        actorKind = "player",
        nativeKillCount = nativeKills,
        zombieKey = zombieID and tostring(zombieID) or nil,
        occurredAt = worldAgeHours(),
        source = context and context.source or "zombie_kill_detector",
    })
end

local registered, reason = false, "detector_unavailable"
if type(Detector) == "table" and type(Detector.RegisterConsumer) == "function" then
    registered, reason = Detector.RegisterConsumer(
        "ProjectHoomans.Semantics.EngineFacts",
        { onServerKill = onServerKill }
    )
end

if PNC.Core and PNC.Core.LogInfo then
    PNC.Core.LogInfo(
        "[SemanticEngineEvents] consumer=ProjectHoomans.Semantics.EngineFacts "
        .. "registered=" .. tostring(registered)
        .. " reason=" .. tostring(reason or "nil")
    )
end
require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"
require "PNC/Director/PNC_ScopedWorldEventDirector"
require "PNC/ConvoEngine/PNC_ChronologyMilestones"
require "PNC/ConvoEngine/PNC_SemanticCombatReactionService"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts"
require "PNC/ConvoEngine/PNC_SemanticPlayerAssaultReactions"
require "PNC/ConvoEngine/PNC_SemanticBeatContext"
require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"
require "PNC/ConvoEngine/PNC_ConvoSessionService"
require "PNC/Social/PNC_SocialWitnessService"
require "PNC/ConvoEngine/Social/PNC_JointSceneLeaseService"
-- PNC_DialogueMicroBeatDirector retired; street acts use DialogueBeats + Dialogue pools.
require "PNC/ConvoEngine/Social/PNC_StreetInteractionService"
