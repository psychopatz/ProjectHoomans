-- Extensible beat hook registry and threaded NPC conversation runner.
-- Transient beats only: never acts as an interactive scene engine or transcript store.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticBeatContext"
require "PNC/ConvoEngine/PNC_SemanticAudienceContext"
require "PNC/ConvoEngine/PNC_ConversationDirector"
local Transport = require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"
local SpeechPerf = require "PNC/ConvoEngine/PNC_SemanticSpeechPerformance"

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

Beats.VERSION = 2
Beats.PendingTurns = Beats.PendingTurns or {}
Beats.PendingCount = tonumber(Beats.PendingCount) or #Beats.PendingTurns
Beats.NextDueAt = Beats.NextDueAt
Beats.NextEnvCheckAt = tonumber(Beats.NextEnvCheckAt) or 0
Beats.NextFloorAt = tonumber(Beats.NextFloorAt) or 0
Beats.FloorByBubble = Beats.FloorByBubble or {}
Beats.FLOOR_GAP_MS = 1650
Beats.URGENT_PRIORITY = 60
Beats.LastWeather = Beats.LastWeather
Beats._seq = tonumber(Beats._seq) or 0
Beats.ActiveThreads = Beats.ActiveThreads or {}

local MAX_THREADS = 16
local hooks, hookCooldowns, threadOrder = {}, {}, {}

local function safeSort(list, cmp)
    if PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, cmp)
    end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then
        return pcUtil.sort(list, cmp)
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function compareHookID(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

local function compareHookPriority(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function livePresenceValue()
    return tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
end

local function isActorAvailable(actor, registeredAtStart, reg)
    if type(actor) ~= "table" or actor.id == nil then return false, nil end
    local latest = (reg and type(reg.Get) == "function") and reg.Get(actor.id) or nil
    if registeredAtStart == true and latest == nil then
        return false, nil
    end
    local rec = latest or actor
    if rec.alive == false or rec.departed == true or rec.removed == true then
        return false, nil
    end
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= livePresenceValue() then
        return false, nil
    end
    return true, rec
end

local function syncMeta()
    local list, minDue = Beats.PendingTurns, nil
    for i = 1, #list do
        local d = tonumber(list[i].dueAt)
        if d and (minDue == nil or d < minDue) then minDue = d end
    end
    Beats.PendingCount, Beats.NextDueAt = #list, minDue
end

local function removeOrder(id)
    for i = #threadOrder, 1, -1 do
        if threadOrder[i] == id then
            table.remove(threadOrder, i)
            return
        end
    end
end

local function purgeTurnsForThread(tid)
    local list, rem, removed = Beats.PendingTurns, {}, 0
    for i = 1, #list do
        if list[i].threadID == tid then
            removed = removed + 1
        else
            rem[#rem + 1] = list[i]
        end
    end
    Beats.PendingTurns = rem
    return removed
end

local function registerThread(tid, now, expiresAt, participants, meta)
    meta = type(meta) == "table" and meta or {}
    if not Beats.ActiveThreads[tid] then
        while #threadOrder >= MAX_THREADS do
            local oldest = table.remove(threadOrder, 1)
            Beats.ActiveThreads[oldest] = nil
            purgeTurnsForThread(oldest)
        end
        threadOrder[#threadOrder + 1] = tid
    end
    Beats.ActiveThreads[tid] = {
        threadID = tid,
        createdAt = now,
        expiresAt = expiresAt,
        participants = participants,
        status = "active",
        bubbleKey = meta.bubbleKey or "global",
        groupKey = meta.groupKey,
        topic = meta.topic,
        family = meta.family,
        steps = meta.steps or {},
        stepIndex = tonumber(meta.stepIndex) or 1,
        resolveNextTurn = type(meta.resolveNextTurn) == "function" and meta.resolveNextTurn or nil,
        pauseCount = 0,
        ctx = meta.ctx,
        lastSpeaker = meta.lastSpeaker,
    }
end

local function pruneCompletedThreads(now)
    local hasPending = {}
    for i = 1, #Beats.PendingTurns do
        hasPending[Beats.PendingTurns[i].threadID] = true
    end
    for i = #threadOrder, 1, -1 do
        local tid = threadOrder[i]
        local t = Beats.ActiveThreads[tid]
        if not t or (now >= (t.expiresAt or math.huge)) or not hasPending[tid] then
            Beats.ActiveThreads[tid] = nil
            table.remove(threadOrder, i)
        end
    end
end

function Beats.RegisterHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.evaluate) ~= "function" then return false end
    local sub = {}
    local evList = type(spec.eventTypes) == "table" and spec.eventTypes or { "*" }
    for _, ev in ipairs(evList) do
        sub[tostring(ev)] = true
    end
    hooks[id] = {
        id = id,
        eventTypes = sub,
        priority = tonumber(spec.priority) or 50,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 0),
        evaluate = spec.evaluate,
    }
    -- Bridge cleanly onto Core EventBeatRegistry (zero parallel beat registries).
    local CoreBeatReg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.EventBeatRegistry or nil
    if CoreBeatReg and type(CoreBeatReg.RegisterBeat) == "function" then
        CoreBeatReg.RegisterBeat(id, {
            owner = "ProjectHoomans",
            priority = tonumber(spec.priority) or 50,
            cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 0),
            eventTypes = evList,
            evaluate = spec.evaluate,
        })
    end
    return true
end

function Beats.UnregisterHook(id)
    id = tostring(id or "")
    if not hooks[id] then return false end
    hooks[id], hookCooldowns[id] = nil, nil
    return true
end

function Beats.ListHooks()
    local out = {}
    for id in pairs(hooks) do out[#out + 1] = id end
    safeSort(out, compareHookID)
    return out
end

function Beats.GetHookAuditEntries(at)
    local now = nowMs(at)
    local out = {}
    for id, h in pairs(hooks) do
        local untilAt = tonumber(hookCooldowns[id]) or 0
        out[#out + 1] = {
            id = id,
            priority = h.priority,
            cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, untilAt - now),
        }
    end
    safeSort(out, compareHookPriority)
    return out
end

local Delivery = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Delivery"
local _delivery = Delivery.Create(Beats, {
    Transport = Transport,
    SpeechPerf = SpeechPerf,
    nowMs = nowMs,
    isActorAvailable = isActorAvailable,
})

local Lifecycle = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Lifecycle"
Lifecycle.attach(Beats, {
    nowMs = nowMs,
    syncMeta = syncMeta,
    removeOrder = removeOrder,
    purgeTurnsForThread = purgeTurnsForThread,
    registerThread = registerThread,
    pruneCompletedThreads = pruneCompletedThreads,
    threadOrder = threadOrder,
    deliverTurn = _delivery.deliverTurn,
    getBubbleFloor = _delivery.getBubbleFloor,
    enqueueSinglePendingTurn = _delivery.enqueueSinglePendingTurn,
    scheduleNextThreadStep = _delivery.scheduleNextThreadStep,
})

local Pump = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Pump"
Pump.attach(Beats, {
    SpeechPerf = SpeechPerf,
    hooks = hooks,
    hookCooldowns = hookCooldowns,
    threadOrder = threadOrder,
    safeSort = safeSort,
    compareHookPriority = compareHookPriority,
    nowMs = nowMs,
    isActorAvailable = isActorAvailable,
    syncMeta = syncMeta,
    pruneCompletedThreads = pruneCompletedThreads,
    getSandboxTuning = _delivery.getSandboxTuning,
    deliverTurn = _delivery.deliverTurn,
    setBubbleFloor = _delivery.setBubbleFloor,
    isInActiveCombat = _delivery.isInActiveCombat,
    areSpeakersWithinAcousticPairRange = _delivery.areSpeakersWithinAcousticPairRange,
    scheduleNextThreadStep = _delivery.scheduleNextThreadStep,
})

function Beats.ResetRuntime()
    Beats.PendingTurns, Beats.PendingCount, Beats.NextDueAt = {}, 0, nil
    Beats.NextEnvCheckAt, Beats.NextFloorAt, Beats.LastWeather = 0, 0, nil
    for k in pairs(hookCooldowns) do hookCooldowns[k] = nil end
    Beats.FloorByBubble = {}
    _delivery.reset()
    Beats.ActiveThreads = {}
    for i = #threadOrder, 1, -1 do threadOrder[i] = nil end
    Transport.ResetRuntime()
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if BC and type(BC.ResetRuntime) == "function" then BC.ResetRuntime() end
    local Aud = PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
    if Aud and type(Aud.ResetRuntime) == "function" then Aud.ResetRuntime() end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.ResetRuntime) == "function" then Dir.ResetRuntime() end
    if type(Beats.ResetHouseAlarmRuntime) == "function" then Beats.ResetHouseAlarmRuntime() end
    if type(Beats.InvalidatePlayerBubbleCache) == "function" then Beats.InvalidatePlayerBubbleCache() end
    if type(Beats.ResetUtilitiesRuntime) == "function" then Beats.ResetUtilitiesRuntime() end
    if type(Beats.ResetWorldObjectRuntime) == "function" then Beats.ResetWorldObjectRuntime() end
    if type(Beats.ResetTelevisionRuntime) == "function" then Beats.ResetTelevisionRuntime() end
    if type(Beats.ResetCombatAssistRuntime) == "function" then Beats.ResetCombatAssistRuntime() end
    if PNC.CoPresenceService and type(PNC.CoPresenceService.Reset) == "function" then PNC.CoPresenceService.Reset() end
    if type(Beats.ResetStrangerEncountersRuntime) == "function" then Beats.ResetStrangerEncountersRuntime() end
    if type(Beats.ResetCompanionNeedsRuntime) == "function" then Beats.ResetCompanionNeedsRuntime() end
    if type(Beats.ResetFinalKillRuntime) == "function" then Beats.ResetFinalKillRuntime() end
    if type(Beats.ResetTragedyRuntime) == "function" then Beats.ResetTragedyRuntime() end
    if type(Beats.ResetWeatherExposureRuntime) == "function" then Beats.ResetWeatherExposureRuntime() end
    if type(Beats.ResetStateWatcherRuntime) == "function" then Beats.ResetStateWatcherRuntime() end
    if type(Beats.ResetVehicleBeatsRuntime) == "function" then Beats.ResetVehicleBeatsRuntime() end
    if SpeechPerf and type(SpeechPerf.ResetRuntime) == "function" then SpeechPerf.ResetRuntime() end
    if type(Beats.ResetAuditRuntime) == "function" then Beats.ResetAuditRuntime() end
end

require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StateWatcher"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_DefaultWatchers"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Vehicles"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Television"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_SkillLevelUp"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CombatAssist"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_NightCamp"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_MedicalRescue"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_FinalKill"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_TragedyAndReanimation"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_BaseSetup"
require "PNC/ConvoEngine/Beats/PNC_BroadcastRules_StoriesAndOpenBand"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Audit"

local function resolveShockingBus()
    if PsychopatzCore and PsychopatzCore.ShockingEventBus then
        return PsychopatzCore.ShockingEventBus
    end
    if PsychopatzCore and type(PsychopatzCore.Require) == "function" then
        local ok, bus = PsychopatzCore.Require("core.shocking_events", "PNC_SemanticDialogueBeats")
        if ok and type(bus) == "table" then return bus end
    end
    return nil
end

function Beats.EnsureShockingBusSubscribed()
    local bus = resolveShockingBus()
    if bus and type(bus.Subscribe) == "function" then
        bus.Subscribe("*", Beats.HandleShockingEvent, "PNC.DialogueBeats")
        return true, bus
    end
    return false, nil
end

Beats.EnsureShockingBusSubscribed()

return Beats
