-- Deterministic zero-LLM 5-stage Micro-Beat Dialogue Director atop ConvoEngine & JointSceneLease.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.DialogueMicroBeatDirector = PNC.DialogueMicroBeatDirector or {}

local Director = PNC.DialogueMicroBeatDirector

Director.VERSION = 1
Director.STAGES = {
    "transition_in",
    "body",
    "local_or_global_mixin",
    "wait_with_timeout",
    "transition_out",
}
Director.DEFAULT_WAIT_TIMEOUT_MS = 6000
Director.MAX_TURNS = 6
Director.MAX_MIXINS_PER_BEAT = 2
Director.ABORT_TENSION_THRESHOLD = 90
Director.MAX_RECENT_TELEMETRY = 32

Director.ACT_TENSION_DELTAS = {
    GREET = -8,
    AGREE = -10,
    PRAISE = -12,
    PACIFY = -15,
    DEFUSE = -18,
    APOLOGIZE = -18,
    CRITICIZE = 12,
    DISAGREE = 10,
    ANTAGONIZE = 24,
    INSULT = 26,
    THREATEN = 30,
    HOSTILE_REMARK = 24,
}

Director.ActiveScenes = Director.ActiveScenes or {}
Director.SceneByNPC = Director.SceneByNPC or {}
Director.RecentByNPC = Director.RecentByNPC or {}
Director.RecentOrder = Director.RecentOrder or {}
Director.Sequence = Director.Sequence or 0

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function clamp(value, low, high)
    value = tonumber(value) or low
    if value < low then return low end
    if value > high then return high end
    return value
end

local function resolveConvoRegistry()
    if PNC.ConvoEngine and PNC.ConvoEngine.Registry then
        return PNC.ConvoEngine.Registry
    end
    if type(require) == "function" then
        return require "PNC/ConvoEngine/Registry"
    end
    return nil
end

local function resolveDirectorIndex()
    local reg = resolveConvoRegistry()
    return reg and type(reg.DIRECTOR_INDEX) == "table" and reg.DIRECTOR_INDEX or nil
end

local function resolveCatalog()
    return PNC.ConvoEngine and PNC.ConvoEngine.InteractionCatalog or nil
end

local function resolveInteractionDirector()
    return PNC.ConvoEngine and PNC.ConvoEngine.InteractionDirector or nil
end

local function resolveShockingBus()
    if PsychopatzCore and PsychopatzCore.ShockingEventBus then
        return PsychopatzCore.ShockingEventBus
    end
    if PsychopatzCore and type(PsychopatzCore.Require) == "function" then
        local ok, bus = PsychopatzCore.Require("core.shocking_events", "PNC_DialogueMicroBeatDirector")
        if ok and type(bus) == "table" then
            return bus
        end
    end
    return nil
end

local function pushStage(scene, stage)
    scene.stage = stage
    scene.stageHistory[#scene.stageHistory + 1] = stage
end

local function recordTelemetry(npcId, payload)
    local key = tostring(npcId or "")
    if key == "" then return end
    Director.RecentByNPC[key] = payload
    Director.RecentOrder[#Director.RecentOrder + 1] = key
    while #Director.RecentOrder > Director.MAX_RECENT_TELEMETRY do
        local oldest = table.remove(Director.RecentOrder, 1)
        if oldest and oldest ~= key then
            Director.RecentByNPC[oldest] = nil
        end
    end
end

local function getRecord(participant)
    if type(participant) == "table" and participant.id ~= nil then
        return participant
    end
    if type(participant) == "table" and type(participant.actor) == "table" then
        return participant.actor
    end
    if participant ~= nil and PNC.Registry and type(PNC.Registry.Get) == "function" then
        return PNC.Registry.Get(tostring(participant))
    end
    return nil
end

local function containsValue(list, target)
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        if list[i] == target then return true end
    end
    return false
end

local Stages = require "PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector_Stages"
local normalizeActMapping = Stages.normalizeActMapping
local compareStringID = Stages.compareStringID
local safeSort = Stages.safeSort
local isFatalMixin = Stages.isFatalMixin
local _stages = Stages.Create(Director, {
    clamp = clamp,
    pushStage = pushStage,
    recordTelemetry = recordTelemetry,
    getRecord = getRecord,
})
local runBodyAndMixinStages = _stages.runBodyAndMixinStages
local finalizeScene = _stages.finalizeScene
local onShockingEvent = _stages.onShockingEvent

function Director.StartScene(spec, at)
    spec = type(spec) == "table" and spec or {}
    local current = nowMs(at)
    local participants = type(spec.participants) == "table" and spec.participants or {}
    if #participants < 2 then
        return false, "DIALOGUE_PARTICIPANTS_REQUIRED"
    end

    Director.Sequence = Director.Sequence + 1
    local sceneId = tostring(spec.sceneId or ("dialogue_scene:" .. tostring(Director.Sequence)))

    local speakerId = tostring(spec.speakerId or (type(participants[1]) == "table" and participants[1].id or participants[1]) or "")
    local responderId = tostring(spec.responderId or (type(participants[2]) == "table" and participants[2].id or participants[2]) or "")
    local waitTimeoutMs = math.max(500, tonumber(spec.waitTimeoutMs) or Director.DEFAULT_WAIT_TIMEOUT_MS)

    local scene = {
        sceneId = sceneId,
        leaseId = nil,
        stage = "transition_in",
        stageHistory = { "transition_in" },
        beatId = nil,
        behaviorId = nil,
        tension = clamp(spec.initialTension or 15, 0, 100),
        turnCount = 1,
        maxTurns = math.min(Director.MAX_TURNS, math.max(1, tonumber(spec.maxTurns) or 4)),
        waitDeadlineAt = current + waitTimeoutMs,
        waitTimeoutMs = waitTimeoutMs,
        speakerId = speakerId,
        responderId = responderId,
        participants = participants,
        participantIds = {},
        topic = tostring(spec.topic or "social"),
        firstContact = spec.firstContact == true,
        lastAct = string.upper(tostring(spec.act or "GREET")),
        pendingMixins = {},
        mixinHistory = {},
        hearsayCount = 0,
        directorSnapshot = { active = nil, recent = {}, cooldowns = {}, revision = 0 },
        aborted = false,
        closed = false,
        closeReason = nil,
        llmCalls = 0,
    }

    local jointLease = PNC.JointSceneLease
    if jointLease and type(jointLease.Acquire) == "function" then
        local ok, leaseOrReason = jointLease.Acquire({
            sceneId = sceneId,
            participants = participants,
            speakerId = speakerId,
            responderId = responderId,
            ttlMs = spec.ttlMs or (waitTimeoutMs * 2),
            onAbort = function(_lease, abortReason)
                if not scene.closed then
                    finalizeScene(scene, abortReason or "joint_lease_aborted", true, nowMs())
                end
            end,
        }, current)
        if not ok then
            return false, leaseOrReason
        end
        scene.leaseId = leaseOrReason.leaseId
        scene.participantIds = leaseOrReason.participantIds
    else
        for i = 1, #participants do
            local p = participants[i]
            scene.participantIds[#scene.participantIds + 1] = tostring(type(p) == "table" and p.id or p)
        end
    end

    Director.ActiveScenes[sceneId] = scene
    for i = 1, #scene.participantIds do
        Director.SceneByNPC[scene.participantIds[i]] = sceneId
    end

    if spec.stopAtTransitionIn == true then
        for i = 1, #scene.participantIds do
            recordTelemetry(scene.participantIds[i], {
                sceneId = scene.sceneId,
                leaseId = scene.leaseId,
                stage = scene.stage,
                beatId = scene.beatId,
                tension = scene.tension,
                lastAct = scene.lastAct,
                closed = false,
            })
        end
        return true, scene
    end

    local bodyOk, bodyRes = runBodyAndMixinStages(scene, {
        act = spec.act,
        intent = spec.intent,
        speechAct = spec.speechAct,
        speakerId = speakerId,
        responderId = responderId,
        sourceIsPlayer = spec.sourceIsPlayer,
    }, spec, current)

    if not bodyOk then
        finalizeScene(scene, bodyRes, true, current)
        return true, scene
    end

    if scene.turnCount >= scene.maxTurns then
        finalizeScene(scene, "max_turns_reached", false, current)
    else
        pushStage(scene, "wait_with_timeout")
        scene.waitDeadlineAt = current + scene.waitTimeoutMs
        for i = 1, #scene.participantIds do
            recordTelemetry(scene.participantIds[i], {
                sceneId = scene.sceneId,
                leaseId = scene.leaseId,
                stage = scene.stage,
                beatId = scene.beatId,
                behaviorId = scene.behaviorId,
                tension = scene.tension,
                lastAct = scene.lastAct,
                closed = false,
            })
        end
    end

    return true, scene
end

function Director.Advance(sceneId, actInput, at)
    local scene = Director.ActiveScenes[tostring(sceneId or "")]
    if not scene or scene.closed then
        return false, "DIALOGUE_SCENE_NOT_FOUND"
    end
    local current = nowMs(at)
    actInput = type(actInput) == "table" and actInput or {}
    if actInput.actorId ~= nil then
        scene.speakerId = tostring(actInput.actorId)
    end
    if actInput.targetId ~= nil then
        scene.responderId = tostring(actInput.targetId)
    end
    scene.turnCount = scene.turnCount + 1

    local bodyOk, bodyRes = runBodyAndMixinStages(scene, actInput, actInput, current)
    if not bodyOk then
        finalizeScene(scene, bodyRes, true, current)
        return true, scene
    end

    if actInput.close == true or scene.turnCount >= scene.maxTurns then
        finalizeScene(scene, actInput.closeReason or "completed", false, current)
    else
        pushStage(scene, "wait_with_timeout")
        scene.waitDeadlineAt = current + scene.waitTimeoutMs
        for i = 1, #scene.participantIds do
            recordTelemetry(scene.participantIds[i], {
                sceneId = scene.sceneId,
                leaseId = scene.leaseId,
                stage = scene.stage,
                beatId = scene.beatId,
                behaviorId = scene.behaviorId,
                tension = scene.tension,
                lastAct = scene.lastAct,
                closed = false,
            })
        end
    end
    return true, scene
end

function Director.InjectGlobalMixin(sceneIdOrNpcId, mixinEvent, at)
    local key = tostring(sceneIdOrNpcId or "")
    local scene = Director.ActiveScenes[key]
        or (Director.SceneByNPC[key] and Director.ActiveScenes[Director.SceneByNPC[key]])
        or nil
    if not scene or scene.closed then
        return false, "DIALOGUE_SCENE_NOT_FOUND"
    end
    local current = nowMs(at)
    mixinEvent = type(mixinEvent) == "table" and mixinEvent or {}

    local entry = {
        mixinType = tostring(mixinEvent.mixinType or mixinEvent.type or "bystander_bark"),
        eventType = tostring(mixinEvent.eventType or ""),
        severity = tostring(mixinEvent.severity or "low"),
        band = tostring(mixinEvent.band or ""),
        sourceId = mixinEvent.sourceId and tostring(mixinEvent.sourceId) or nil,
        tensionDelta = tonumber(mixinEvent.tensionDelta) or 4,
        at = current,
    }
    scene.mixinHistory[#scene.mixinHistory + 1] = entry
    pushStage(scene, "local_or_global_mixin")

    if isFatalMixin(entry) then
        finalizeScene(scene, "global_mixin_abort:" .. (entry.eventType ~= "" and entry.eventType or entry.mixinType), true, current)
        return true, { action = "aborted", sceneId = scene.sceneId, reason = scene.closeReason }
    end

    if #scene.mixinHistory <= Director.MAX_MIXINS_PER_BEAT then
        scene.tension = clamp((tonumber(scene.tension) or 0) + entry.tensionDelta, 0, 100)
        local sc = PNC.SecondaryChannel
        if sc and type(scene.participants) == "table" then
            for i = 1, #scene.participants do
                local rec = getRecord(scene.participants[i])
                if rec and rec.alive ~= false then
                    if type(sc.SetAlertLevel) == "function" then
                        sc.SetAlertLevel(rec, "wary")
                    end
                    if mixinEvent.barkId and type(sc.RequestBark) == "function" then
                        sc.RequestBark(rec, mixinEvent.barkId, current)
                    end
                end
            end
        end
    end

    -- Resume scene without losing beat/turn state
    pushStage(scene, "wait_with_timeout")
    scene.waitDeadlineAt = current + scene.waitTimeoutMs
    for i = 1, #scene.participantIds do
        recordTelemetry(scene.participantIds[i], {
            sceneId = scene.sceneId,
            leaseId = scene.leaseId,
            stage = scene.stage,
            beatId = scene.beatId,
            behaviorId = scene.behaviorId,
            tension = scene.tension,
            lastAct = scene.lastAct,
            closed = false,
            lastMixin = entry.mixinType,
        })
    end
    return true, { action = "interleaved", sceneId = scene.sceneId, tension = scene.tension, stage = scene.stage }
end

function Director.TickTimeout(sceneId, at)
    local scene = Director.ActiveScenes[tostring(sceneId or "")]
    if not scene or scene.closed then return false, "DIALOGUE_SCENE_NOT_FOUND" end
    local current = nowMs(at)
    if scene.stage == "wait_with_timeout" and scene.waitDeadlineAt and current >= scene.waitDeadlineAt then
        finalizeScene(scene, "wait_timeout", false, current)
        return true, { closed = true, reason = "wait_timeout", sceneId = scene.sceneId }
    end
    return true, { closed = false, stage = scene.stage, sceneId = scene.sceneId }
end

function Director.SweepTimeouts(at)
    local hasAny = false
    for _ in pairs(Director.ActiveScenes) do
        hasAny = true
        break
    end
    if not hasAny then return 0 end
    local current = nowMs(at)
    local ids = {}
    for id in pairs(Director.ActiveScenes) do
        ids[#ids + 1] = id
    end
    safeSort(ids, compareStringID)
    local closedCount = 0
    for i = 1, #ids do
        local scene = Director.ActiveScenes[ids[i]]
        if scene and scene.stage == "wait_with_timeout" and scene.waitDeadlineAt and current >= scene.waitDeadlineAt then
            finalizeScene(scene, "wait_timeout", false, current)
            closedCount = closedCount + 1
        end
    end
    return closedCount
end

function Director.CloseScene(sceneId, reason, at)
    local scene = Director.ActiveScenes[tostring(sceneId or "")]
    if not scene or scene.closed then return false, "DIALOGUE_SCENE_NOT_FOUND" end
    return finalizeScene(scene, reason or "closed", false, nowMs(at))
end

function Director.GetScene(sceneId)
    return Director.ActiveScenes[tostring(sceneId or "")]
end

function Director.GetActorTelemetry(npcId)
    local key = tostring(npcId or "")
    local activeId = Director.SceneByNPC[key]
    if activeId and Director.ActiveScenes[activeId] then
        local scene = Director.ActiveScenes[activeId]
        return {
            sceneId = scene.sceneId,
            leaseId = scene.leaseId,
            stage = scene.stage,
            beatId = scene.beatId,
            behaviorId = scene.behaviorId,
            tension = scene.tension,
            lastAct = scene.lastAct,
            closed = false,
        }
    end
    return Director.RecentByNPC[key]
end

function Director.EnsureSubscribed()
    local bus = resolveShockingBus()
    if bus and type(bus.Subscribe) == "function" then
        bus.Subscribe("*", onShockingEvent, "PNC.DialogueMicroBeatDirector")
    end
end

function Director.Reset()
    local ids = {}
    for id in pairs(Director.ActiveScenes) do
        ids[#ids + 1] = id
    end
    safeSort(ids, compareStringID)
    for i = 1, #ids do
        local scene = Director.ActiveScenes[ids[i]]
        if scene then
            finalizeScene(scene, "reset", true, 0)
        end
    end
    Director.ActiveScenes = {}
    Director.SceneByNPC = {}
    Director.RecentByNPC = {}
    Director.RecentOrder = {}
    Director.Sequence = 0
    Director.EnsureSubscribed()
end

Director.EnsureSubscribed()

return Director
