-- Production cross-domain adopters coordinator for the Interaction Scene Runtime.
-- Delegates context building, provider registration, and event triggers to
-- compact single-responsibility slices. Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.Semantics = PNC.Semantics or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Opportunity = require "PNC/ConvoEngine/Interaction/Opportunity"
local Runtime = require "PNC/ConvoEngine/Interaction/SceneRuntime"
local SocialDirector = require "PNC/ConvoEngine/Social/Director"
local SocialConversation = require "PNC/ConvoEngine/Social/Conversation"
local SocialConsequences = require "PNC/ConvoEngine/Social/ConsequenceService"
local SocialAudit = require "PNC/ConvoEngine/Social/DirectorAudit"
local SceneTransport = require "PNC/ConvoEngine/Interaction/SceneTransport"
local Context = require "PNC/ConvoEngine/Interaction/SceneAdopters_Context"
local Providers = require "PNC/ConvoEngine/Interaction/SceneAdopters_Providers"
local Triggers = require "PNC/ConvoEngine/Interaction/SceneAdopters_Triggers"

local Adopters = PNC.ConvoEngine.InteractionSceneAdopters or {}
PNC.ConvoEngine.InteractionSceneAdopters = Adopters

Adopters.VERSION = 1
Adopters.COMBAT_RADIUS = 14
Adopters.KNOWLEDGE_RADIUS = 18
Adopters.MAX_PARTICIPANTS = 4
Adopters.COMBAT_COOLDOWN_MS = 12000
Adopters.KNOWLEDGE_COOLDOWN_MS = 20000
Adopters.EXCURSION_COOLDOWN_MS = 5000
Adopters.TASK_SOCIAL_COOLDOWN_MS = 9000
Adopters.POST_COMBAT_COOLDOWN_MS = 15000

Adopters._metrics = Adopters._metrics or {
    actorQueries = 0,
    hordeEvents = 0,
    postCombatEvents = 0,
    knowledgeEvents = 0,
    excursionEvents = 0,
    taskEvents = 0,
}
local metrics = Adopters._metrics

local manager = Adopters._manager
if type(manager) ~= "table" then
    manager = Opportunity.New(Runtime.Default())
    Adopters._manager = manager
end

local function managerClock()
    return type(manager) == "table" and type(manager.Now) == "function"
        and manager:Now() or 0
end

local socialDirector = Adopters._socialDirector
if type(socialDirector) ~= "table" then
    socialDirector = SocialDirector.New(manager, { clock = managerClock })
    Adopters._socialDirector = socialDirector
end
local socialConversation = Adopters._socialConversation
if type(socialConversation) ~= "table" then
    socialConversation = SocialConversation.New({
        effectSink = SocialConsequences.Apply,
    })
    Adopters._socialConversation = socialConversation
end
SocialAudit.Bind(socialDirector, socialConversation)

function Adopters.Manager()
    return manager
end

function Adopters.SocialDirector()
    return socialDirector
end

function Adopters.SocialConversation()
    return socialConversation
end

local SCENE_STEP_TAG = "scene_step"

local function sceneNowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function getDialogueBeats()
    local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    if beats and type(beats.SchedulePacedStep) == "function" then
        return beats
    end
    return nil
end

local function stepTextLength(step)
    local res = type(step) == "table" and step.result or nil
    local text = (type(res) == "table" and (res.text or res.utterance or res.fallback)) or ""
    return #(tostring(text))
end

local function computeSceneStepPaceMs(step)
    local readHold = 1200 + stepTextLength(step) * 22
    if readHold < 1600 then readHold = 1600 end
    if readHold > 3600 then readHold = 3600 end
    return readHold + 450
end

local function deliverSingleStep(scene, social, audience, step)
    SceneTransport.DeliverAffordance(
        scene,
        step.selected,
        {
            speakerID = step.decision and step.decision.actorID,
            recipientID = step.decision and step.decision.targetID,
            topic = social and social.topic,
            factRefs = step.request and step.request.factRefs,
            eventRefs = step.request and step.request.eventRefs,
            sequence = step.result.semanticHistoryEvent
                and step.result.semanticHistoryEvent.sequence,
        },
        audience
    )
    SceneTransport.Deliver(scene, step.result, audience)
end

local function deliverPacedSceneStep(entry, _, now)
    local p = type(entry) == "table" and entry.payload or nil
    if type(p) ~= "table" then return false end
    deliverSingleStep(p.scene, p.social, p.audience, p.step)
    local beats = getDialogueBeats()
    if beats and type(beats.NotifyExternalSpeech) == "function" then
        local sp = entry.speaker
        beats.NotifyExternalSpeech(now, computeSceneStepPaceMs(p.step), sp and sp.x, sp and sp.y)
    end
    return true
end

local function resolveStepActor(actorID, scene)
    local id = tostring(actorID or "")
    if id == "" then return nil end
    local reg = PNC.Registry
    if reg and type(reg.Get) == "function" then
        local rec = reg.Get(id)
        if type(rec) == "table" then return rec end
    end
    if type(scene) == "table" and type(scene.participants) == "table" then
        for i = 1, #scene.participants do
            local p = scene.participants[i]
            if type(p) == "table" and tostring(p.id or p.actorID or "") == id then
                return type(p.actor) == "table" and p.actor or p
            end
        end
    end
    return nil
end

local function deliverConversationSteps(scene, social, audience, conversation, immediate, at)
    local steps = type(conversation) == "table"
        and type(conversation.steps) == "table"
        and conversation.steps or {}
    local emitSteps = {}
    for i = 1, #steps do
        local step = steps[i]
        if step.mode == "emit" and step.selected and step.result then
            emitSteps[#emitSteps + 1] = step
        end
    end
    if #emitSteps == 0 then return 0 end

    local beats = getDialogueBeats()
    if immediate == true or #emitSteps == 1 or not beats then
        for i = 1, #emitSteps do
            deliverSingleStep(scene, social, audience, emitSteps[i])
        end
        return #emitSteps
    end

    -- Step 1 delivers immediately; steps 2..N schedule into the single DialogueBeats
    -- paced-turn queue so they inherit live death/combat/separation & shock checks.
    deliverSingleStep(scene, social, audience, emitSteps[1])
    local now = sceneNowMs(at)
    local allowCombat = type(social) == "table" and tostring(social.topic or "") == "COMBAT"
    local dueAt = now + computeSceneStepPaceMs(emitSteps[1])
    for i = 2, #emitSteps do
        local st = emitSteps[i]
        local spRec = resolveStepActor(st.decision and st.decision.actorID, scene)
        local addrRec = resolveStepActor(st.decision and st.decision.targetID, scene)
        beats.SchedulePacedStep({
            tag = SCENE_STEP_TAG,
            lane = "scene",
            threadID = scene and scene.id or nil,
            speaker = spRec,
            addressee = addrRec,
            allowInCombat = allowCombat,
            dueAt = dueAt,
            expiresAt = dueAt + 12000,
            payload = {
                scene = scene,
                social = social,
                audience = audience,
                step = st,
            },
            deliver = deliverPacedSceneStep,
        })
        dueAt = dueAt + computeSceneStepPaceMs(st)
    end
    return 1
end

function Adopters.Pump(at)
    local beats = getDialogueBeats()
    if beats and type(beats.PumpByTag) == "function" then
        return beats.PumpByTag(SCENE_STEP_TAG, at)
    end
    return 0
end

function Adopters.PendingStepCount()
    local beats = getDialogueBeats()
    if beats and type(beats.CountPendingByTag) == "function" then
        return beats.CountPendingByTag(SCENE_STEP_TAG)
    end
    return 0
end

function Adopters.SubmitSocial(spec)
    spec = type(spec) == "table" and spec or {}
    if type(socialDirector) ~= "table"
        or type(socialDirector.Submit) ~= "function"
    then
        return false, "social_director_unavailable"
    end
    local result = socialDirector:Submit(spec)
    if not result or result.accepted ~= true then
        return false, result and result.reason or "social_scene_rejected", result
    end
    local social = result.socialOpportunity or spec
    local audience = result.proposal and result.proposal.audience or {}
    if type(socialConversation) == "table"
        and type(socialConversation.RegisterScene) == "function"
    then
        socialConversation:RegisterScene(result.scene, social, audience)
    end

    if spec.runConversation == false
        or type(socialConversation) ~= "table"
        or type(socialConversation.Run) ~= "function"
    then
        return true, "social_scene_admitted", result
    end

    local conversation = socialConversation:Run(
        result.scene,
        result.initialResult,
        social,
        { maxSteps = math.min(3, tonumber(spec.maxSocialSteps) or 3) }
    )
    result.socialConversation = conversation
    deliverConversationSteps(result.scene, social, audience, conversation, spec.immediateDelivery == true, spec.at)

    if result.scene.status ~= "active"
        and type(socialConversation.ForgetScene) == "function"
    then
        socialConversation:ForgetScene(result.scene.id)
    end
    return true, "social_scene_admitted", result
end

function Adopters.ResumeSocialAfterPlayer(scene, result, playerID)
    if type(socialConversation) ~= "table"
        or type(socialConversation.SceneContext) ~= "function"
        or not scene or not scene.id
    then
        return nil, "social_scene_unregistered"
    end
    local social = socialConversation:SceneContext(scene.id)
    if type(social) ~= "table" then
        return nil, "social_scene_unregistered"
    end

    local audience = socialConversation:SceneAudience(scene.id)
    local otherAudience = {}
    for _, row in ipairs(type(audience) == "table" and audience or {}) do
        if tostring(row.actorID or "") ~= tostring(playerID or "") then
            otherAudience[#otherAudience + 1] = row
        end
    end
    if #otherAudience > 0 then
        SceneTransport.Deliver(scene, result, otherAudience)
    end

    local conversation = socialConversation:Run(
        scene,
        result,
        social,
        { maxSteps = 3 }
    )
    deliverConversationSteps(scene, social, audience, conversation)
    if scene.status ~= "active"
        and type(socialConversation.ForgetScene) == "function"
    then
        socialConversation:ForgetScene(scene.id)
    end
    return conversation, "social_scene_resumed"
end

function Adopters.Snapshot()
    return {
        schemaVersion = Adopters.VERSION,
        metrics = {
            actorQueries = metrics.actorQueries,
            hordeEvents = metrics.hordeEvents,
            postCombatEvents = metrics.postCombatEvents or 0,
            knowledgeEvents = metrics.knowledgeEvents,
            excursionEvents = metrics.excursionEvents,
            taskEvents = metrics.taskEvents or 0,
        },
        social = type(socialDirector) == "table"
            and type(socialDirector.Snapshot) == "function"
            and socialDirector:Snapshot() or nil,
        socialConversation = type(socialConversation) == "table"
            and type(socialConversation.Snapshot) == "function"
            and socialConversation:Snapshot() or nil,
    }
end

function Adopters.ResetForTests(runtime)
    local beats = getDialogueBeats()
    if beats and type(beats.CancelPendingByTag) == "function" then
        beats.CancelPendingByTag(SCENE_STEP_TAG, nil)
    end
    metrics.actorQueries = 0
    metrics.hordeEvents = 0
    metrics.postCombatEvents = 0
    metrics.knowledgeEvents = 0
    metrics.excursionEvents = 0
    metrics.taskEvents = 0
    manager = Opportunity.New(runtime or Runtime.Default())
    Adopters._manager = manager
    socialDirector = SocialDirector.New(manager, { clock = managerClock })
    Adopters._socialDirector = socialDirector
    socialConversation = SocialConversation.New({
        effectSink = SocialConsequences.Apply,
    })
    Adopters._socialConversation = socialConversation
    SocialAudit.Bind(socialDirector, socialConversation)
    return manager
end

Triggers.Bind(Adopters, Context)
Providers.Register(Adopters, Context, Opportunity)

local excursion = PNC.CommunityExcursionService
if excursion and type(excursion.RegisterListener) == "function" then
    excursion.RegisterListener(Adopters.OnExcursionChanged)
end

local taskEvents = PNC.Tasking and PNC.Tasking.Events or nil
if taskEvents and type(taskEvents.Subscribe) == "function" then
    taskEvents.Subscribe(
        "TASK_LEASE_CREATED",
        Adopters.OnTaskEvent,
        "semantic_social_task_adopter"
    )
    taskEvents.Subscribe(
        "TASK_LEASE_RELEASED",
        Adopters.OnTaskEvent,
        "semantic_social_task_adopter"
    )
end

return Adopters
