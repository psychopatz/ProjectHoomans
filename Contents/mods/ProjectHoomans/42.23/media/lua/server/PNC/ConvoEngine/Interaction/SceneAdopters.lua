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

local pendingSceneSteps = {}
local MAX_PENDING_SCENE_STEPS = 24

local function sceneNowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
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

    if immediate == true or #emitSteps == 1 then
        for i = 1, #emitSteps do
            deliverSingleStep(scene, social, audience, emitSteps[i])
        end
        return #emitSteps
    end

    -- Step 1 delivers immediately; steps 2..N are paced turn-by-turn via Adopters.Pump(now)
    deliverSingleStep(scene, social, audience, emitSteps[1])
    local now = sceneNowMs(at)
    local dueAt = now + computeSceneStepPaceMs(emitSteps[1])
    for i = 2, #emitSteps do
        while #pendingSceneSteps >= MAX_PENDING_SCENE_STEPS do
            table.remove(pendingSceneSteps, 1)
        end
        pendingSceneSteps[#pendingSceneSteps + 1] = {
            scene = scene,
            social = social,
            audience = audience,
            step = emitSteps[i],
            dueAt = dueAt,
            expiresAt = dueAt + 12000,
        }
        dueAt = dueAt + computeSceneStepPaceMs(emitSteps[i])
    end
    return 1
end

function Adopters.Pump(at)
    if #pendingSceneSteps == 0 then return 0 end
    local now = sceneNowMs(at)
    local rem = {}
    local delivered = 0
    for i = 1, #pendingSceneSteps do
        local entry = pendingSceneSteps[i]
        if now >= (entry.expiresAt or math.huge) then
            -- expired
        elseif now < entry.dueAt then
            rem[#rem + 1] = entry
        else
            deliverSingleStep(entry.scene, entry.social, entry.audience, entry.step)
            delivered = delivered + 1
        end
    end
    pendingSceneSteps = rem
    return delivered
end

function Adopters.PendingStepCount()
    return #pendingSceneSteps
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
    pendingSceneSteps = {}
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
