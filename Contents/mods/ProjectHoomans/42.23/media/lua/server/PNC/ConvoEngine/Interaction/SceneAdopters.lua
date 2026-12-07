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
local SceneStaging = require "PNC/ConvoEngine/Interaction/SceneStaging"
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

local function textPaceMs(text)
    local len = #(tostring(text or ""))
    local readHold = 1350 + len * 24
    if readHold < 1800 then readHold = 1800 end
    if readHold > 3800 then readHold = 3800 end
    return readHold + 450
end

local function extractResultText(res)
    if type(res) ~= "table" then return "" end
    local pres = type(res.presentation) == "table" and res.presentation or nil
    local sp = pres and type(pres.speech) == "table" and pres.speech or nil
    return tostring((sp and sp.fallback) or res.text or res.utterance or res.fallback or "")
end

local function extractChoiceText(selected)
    if type(selected) ~= "table" then return "" end
    local disp = type(selected.display) == "table" and selected.display or nil
    return tostring((disp and (disp.utterance or disp.utteranceFallback or disp.label or disp.labelFallback)) or "")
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
        local direct = scene.participants[id]
        if type(direct) == "table" then
            return type(direct.actor) == "table" and direct.actor or direct
        end
        for i = 1, #scene.participants do
            local p = scene.participants[i]
            if type(p) == "table" and tostring(p.id or p.actorID or "") == id then
                return type(p.actor) == "table" and p.actor or p
            end
        end
    end
    return nil
end

local function logSceneAudit(eventName, fields)
    local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    if beats and type(beats.IsAuditEnabled) == "function" and beats.IsAuditEnabled() == true
        and type(beats.AuditLog) == "function"
    then
        beats.AuditLog(eventName, fields)
    end
end

local function scheduleLazyStep(payload, speakerRec, addresseeRec, allowCombat, dueAt)
    local beats = getDialogueBeats()
    if not beats then return false end
    return beats.SchedulePacedStep({
        tag = SCENE_STEP_TAG,
        lane = "scene",
        threadID = payload.scene and payload.scene.id or nil,
        speaker = speakerRec,
        addressee = addresseeRec,
        allowInCombat = allowCombat,
        dueAt = dueAt,
        expiresAt = dueAt + 14000,
        payload = payload,
        deliver = payload.deliverFn,
    })
end

local function deliverReactionPhase(entry, _, now)
    local p = type(entry) == "table" and entry.payload or nil
    if type(p) ~= "table" or not p.scene or not p.step then return false end
    local scene = p.scene
    local step = p.step
    local speakerID = step.decision and step.decision.targetID or nil
    local addresseeID = step.decision and step.decision.actorID or nil
    local spRec = resolveStepActor(speakerID, scene)
    local addrRec = resolveStepActor(addresseeID, scene)
    if spRec and spRec.alive == false then
        SceneStaging.ReleaseScene(scene)
        return false
    end
    local text = extractResultText(step.result)
    local pace = textPaceMs(text)

    SceneTransport.Deliver(scene, step.result, p.audience)
    SceneStaging.StageTurn(spRec, addrRec, pace + 600, now)
    local beats = getDialogueBeats()
    if beats and type(beats.NotifyExternalSpeech) == "function" then
        beats.NotifyExternalSpeech(now, pace, spRec and spRec.x, spRec and spRec.y)
    end
    logSceneAudit("turn_delivered", {
        "threadID=" .. tostring(scene.id or ""),
        "speaker=" .. tostring(speakerID or ""),
        "eventType=semantic_scene",
        "poolID=" .. tostring(p.social and p.social.topic or "social"),
        "role=scene_reaction",
        "sent=1",
        "line=" .. string.sub(text, 1, 96),
    })

    local remaining = (tonumber(p.remainingSteps) or 1) - 1
    if step.terminal ~= true and remaining > 0 and scene.status == "active" then
        scheduleLazyStep({
            scene = scene,
            social = p.social,
            audience = p.audience,
            lastResult = step.result,
            remainingSteps = remaining,
            allowCombat = p.allowCombat,
            deliverFn = p.advanceFn,
            advanceFn = p.advanceFn,
        }, addrRec, spRec, p.allowCombat, now + pace)
    else
        SceneStaging.ReleaseScene(scene)
        if scene.status ~= "active" and type(socialConversation.ForgetScene) == "function" then
            socialConversation:ForgetScene(scene.id)
        end
    end
    return true
end

local function deliverAdvancePhase(entry, _, now)
    local p = type(entry) == "table" and entry.payload or nil
    if type(p) ~= "table" or not p.scene or not p.lastResult then return false end
    local scene = p.scene
    if scene.status ~= "active" then
        logSceneAudit("scene_advance_stop", {
            "threadID=" .. tostring(scene.id or ""),
            "reason=scene_not_active",
        })
        SceneStaging.ReleaseScene(scene)
        return false
    end
    if type(socialConversation) ~= "table" or type(socialConversation.Advance) ~= "function" then
        SceneStaging.ReleaseScene(scene)
        return false
    end

    local step = socialConversation:Advance(scene, p.lastResult, p.social)
    if type(step) ~= "table" or step.mode ~= "emit" or not step.selected or not step.result then
        logSceneAudit("scene_advance_stop", {
            "threadID=" .. tostring(scene.id or ""),
            "reason=" .. tostring(type(step) == "table" and (step.reason or step.mode) or "advance_nil"),
        })
        SceneStaging.ReleaseScene(scene)
        if scene.status ~= "active" and type(socialConversation.ForgetScene) == "function" then
            socialConversation:ForgetScene(scene.id)
        end
        return false
    end

    local speakerID = step.decision and step.decision.actorID or nil
    local addresseeID = step.decision and step.decision.targetID or nil
    local spRec = resolveStepActor(speakerID, scene)
    local addrRec = resolveStepActor(addresseeID, scene)
    local choiceText = extractChoiceText(step.selected)
    local pace = textPaceMs(choiceText)

    SceneTransport.DeliverAffordance(
        scene,
        step.selected,
        {
            speakerID = speakerID,
            recipientID = addresseeID,
            topic = p.social and p.social.topic,
            factRefs = step.request and step.request.factRefs,
            eventRefs = step.request and step.request.eventRefs,
            sequence = step.result.semanticHistoryEvent
                and step.result.semanticHistoryEvent.sequence,
        },
        p.audience
    )
    SceneStaging.StageTurn(spRec, addrRec, pace + 600, now)
    local beats = getDialogueBeats()
    if beats and type(beats.NotifyExternalSpeech) == "function" then
        beats.NotifyExternalSpeech(now, pace, spRec and spRec.x, spRec and spRec.y)
    end

    local choice = step.decision and step.decision.choice or nil
    logSceneAudit("turn_delivered", {
        "threadID=" .. tostring(scene.id or ""),
        "speaker=" .. tostring(speakerID or ""),
        "eventType=semantic_scene_choice",
        "poolID=" .. tostring(step.selected.strategy or p.social and p.social.topic or "social"),
        "role=" .. tostring(step.selected.stance or "choice"),
        "frontier=" .. tostring(choice and choice.frontierCount or 0),
        "score=" .. tostring(choice and choice.selectedScore or 0),
        "sent=1",
        "line=" .. string.sub(choiceText, 1, 96),
    })

    scheduleLazyStep({
        scene = scene,
        social = p.social,
        audience = p.audience,
        step = step,
        remainingSteps = p.remainingSteps,
        allowCombat = p.allowCombat,
        deliverFn = deliverReactionPhase,
        advanceFn = deliverAdvancePhase,
    }, addrRec, spRec, p.allowCombat, now + pace)
    return true
end

local function deliverSingleStepImmediate(scene, social, audience, step)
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

local function startLazyConversation(scene, initialResult, social, audience, maxSteps, at)
    local now = sceneNowMs(at)
    local allowCombat = type(social) == "table" and tostring(social.topic or "") == "COMBAT"
    local spRec = resolveStepActor(social and social.speakerID, scene)
    local addrRec = resolveStepActor(social and social.recipientID, scene)
    local openText = extractResultText(initialResult)
    local openPace = textPaceMs(openText)
    if openText ~= "" then
        logSceneAudit("turn_delivered", {
            "threadID=" .. tostring(scene and scene.id or ""),
            "speaker=" .. tostring(social and social.speakerID or ""),
            "eventType=semantic_scene",
            "poolID=" .. tostring(social and social.topic or "social"),
            "role=scene_open",
            "sent=1",
            "line=" .. string.sub(openText, 1, 96),
        })
    end
    SceneStaging.StageTurn(spRec, addrRec, openPace + 600, now)
    local beats = getDialogueBeats()
    if beats and type(beats.NotifyExternalSpeech) == "function" then
        beats.NotifyExternalSpeech(now, openPace, spRec and spRec.x, spRec and spRec.y)
    end
    return scheduleLazyStep({
        scene = scene,
        social = social,
        audience = audience,
        lastResult = initialResult,
        remainingSteps = math.max(1, tonumber(maxSteps) or 3),
        allowCombat = allowCombat,
        deliverFn = deliverAdvancePhase,
        advanceFn = deliverAdvancePhase,
    }, addrRec, spRec, allowCombat, now + openPace)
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

    local maxSteps = math.min(3, tonumber(spec.maxSocialSteps) or 3)
    local beats = getDialogueBeats()
    if spec.immediateDelivery ~= true and beats ~= nil then
        startLazyConversation(result.scene, result.initialResult, social, audience, maxSteps, spec.at)
        return true, "social_scene_admitted", result
    end

    local conversation = socialConversation:Run(
        result.scene,
        result.initialResult,
        social,
        { maxSteps = maxSteps }
    )
    result.socialConversation = conversation
    local steps = type(conversation) == "table" and type(conversation.steps) == "table" and conversation.steps or {}
    for i = 1, #steps do
        local st = steps[i]
        if st.mode == "emit" and st.selected and st.result then
            deliverSingleStepImmediate(result.scene, social, audience, st)
        end
    end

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

    local beats = getDialogueBeats()
    if beats ~= nil then
        startLazyConversation(scene, result, social, audience, 2, nil)
        return { mode = "lazy_scheduled", steps = {} }, "social_scene_resumed"
    end

    local conversation = socialConversation:Run(
        scene,
        result,
        social,
        { maxSteps = 3 }
    )
    local steps = type(conversation) == "table" and type(conversation.steps) == "table" and conversation.steps or {}
    for i = 1, #steps do
        local st = steps[i]
        if st.mode == "emit" and st.selected and st.result then
            deliverSingleStepImmediate(scene, social, audience, st)
        end
    end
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
