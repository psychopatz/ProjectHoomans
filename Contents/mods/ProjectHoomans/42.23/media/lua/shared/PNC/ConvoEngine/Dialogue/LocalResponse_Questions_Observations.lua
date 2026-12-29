-- Deterministic observation and social question responses.
-- Delegates environment/time/weather/needs to LocalResponse_Questions_Environment
-- and identity/AboutYou facets to LocalResponse_Questions_Identity (<= 200 LOC).
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Response = PNC.ConvoEngine.LocalResponse
local Internal = Response and Response.Internal or {}
Response.Internal = Internal
local catalogResponse = Internal.CatalogResponse

require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Environment"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Identity"

local function resolveActivity(ir, state, context)
    context = type(context) == "table" and context or {}
    local npc = context.dialogueSituation and context.dialogueSituation.npc or {}
    local npcState = type(context.npcState) == "table" and context.npcState or {}
    local actID = npc.activity and npc.activity.id or nil
    local posture = string.lower(tostring(npcState.posture or context.statePosture or ""))
    local isSleeping = context.stateSleeping == true or npcState.sleeping == true or posture == "sleeping"
    local isSitting = (not isSleeping) and (context.stateSitting == true or npcState.sitting == true or posture == "sitting")
    local rawJob = context.stateJob or npcState.currentJob or npcState.jobID
        or (type(npcState.facilityJob) == "table" and (npcState.facilityJob.jobID or npcState.facilityJob.type))
        or nil
    local jobLabel = context["state.job"] or (rawJob and ("working on " .. tostring(rawJob)) or nil)
    local isWorking = context.stateWorking == true or (rawJob ~= nil and not isSleeping)
    local placeName = context["scene.location"] or npcState.settlementName or npcState.zoneName or nil
    local inSettlement = context.placeInSettlement == true or (npcState.settlementID ~= nil)
    local world = type(context.worldContext) == "table" and context.worldContext or {}
    local util = type(world.utilities) == "table" and world.utilities or {}
    local Patience = PNC.ConvoEngine and PNC.ConvoEngine.PatienceTracker
    local md = (context.moodPrimary == nil and Patience and type(Patience.ResolveMood) == "function")
        and Patience.ResolveMood(npcState, {
            level = context.npcAnnoyance or "calm",
            annoyed = context.npcAnnoyed == true,
            fedUp = context.npcFedUp == true,
            repeatCount = tonumber(context.convoRepeatCount) or 0,
        }) or nil
    return catalogResponse(
        "semantic.question.activity", ir, state, context, {
            activity = actID,
            statePosture = posture ~= "" and posture or nil,
            stateSitting = isSitting,
            stateSleeping = isSleeping,
            stateWorking = isWorking,
            stateJob = rawJob,
            ["state.job"] = jobLabel,
            ["scene.location"] = placeName,
            placeInSettlement = inSettlement,
            worldPowerOff = context.worldPowerOff == true or util.powerOn == false,
            worldWaterOff = context.worldWaterOff == true or util.waterOn == false,
            worldFoodCrisis = context.worldFoodCrisis == true,
            worldRaiderSurge = context.worldRaiderSurge == true,
            npcAnnoyance = context.npcAnnoyance or (md and md.annoyanceLevel) or "calm",
            npcAnnoyed = context.npcAnnoyed == true or (md and md.annoyed == true) or false,
            npcFedUp = context.npcFedUp == true or (md and md.fedUp == true) or false,
            convoRepeatCount = tonumber(context.convoRepeatCount) or 0,
            moodPrimary = context.moodPrimary or (md and md.primary) or "calm",
            moodPanicked = context.moodPanicked == true or (md and md.panicked == true) or false,
            moodInPain = context.moodInPain == true or (md and md.inPain == true) or false,
            moodStressed = context.moodStressed == true or (md and md.stressed == true) or false,
            moodTired = context.moodTired == true or (md and md.tired == true) or false,
            moodUnhappy = context.moodUnhappy == true or (md and md.unhappy == true) or false,
            moodBored = context.moodBored == true or (md and md.bored == true) or false,
            moodHungry = context.moodHungry == true or (md and md.hungry == true) or false,
            moodCheerful = context.moodCheerful == true or (md and md.cheerful == true) or false,
        }
    )
end

local function resolveWhatsUp(ir, state, context)
    local situation = context and context.dialogueSituation or nil
    local npc = situation and situation.npc or nil
    local activity = npc and npc.activity or nil
    local weather = context and context.worldContext
        and context.worldContext.weather or nil
    local busy = npc and npc.busy == true
        or activity and (activity.busy == true or activity.id == "working")

    local askCount = tonumber(context and context.askCount) or 1
    local isRadio = tostring(context and context.channel or "") == "radio"
    local isUrgent = (context and (context.injured == true or context.hostile == true
        or context.fed_up == true or context.npcFedUp == true
        or tostring(context.mood or "") == "panicked"))
        or (npc and (tostring(npc.healthState or "") == "injured" or tostring(npc.healthState or "") == "critical"))
    if not isRadio and not isUrgent and askCount < 2 then
        local hooksMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.ConvoHooks or nil
        local actorRec = context and (context.speakerActor or context.npcRecord) or nil
        if hooksMod and type(hooksMod.Select) == "function" and type(actorRec) == "table" then
            local hooks = hooksMod.Select(actorRec, context, { maxHooks = 1 })
            local top = type(hooks) == "table" and hooks[1] or nil
            if type(top) == "table" and (tonumber(top.priority) or 0) >= 80
                and type(top.line) == "string" and top.line ~= ""
                and top.kind ~= "personal_state"
            then
                context.activeConvoHook = top
                return {
                    templateID = "convo_hook." .. tostring(top.kind or "hook"),
                    sourcePoolID = "convo_hook." .. tostring(top.kind or "hook"),
                    selectionID = tostring(top.id or "hook"),
                    text = top.line,
                    fallback = top.line,
                    topic = "whats_up",
                    subject = "CONVERSATION_TOPIC",
                    dialogueAct = "CONVO_HOOK",
                    selectionSource = "PsychopatzConvoHooks",
                }
            end
        end
    end

    return catalogResponse(
        "semantic.question.whats_up", ir, state, context, {
            subject = "CONVERSATION_TOPIC",
            activity = activity and activity.id or nil,
            busy = busy == true,
            raining = weather and weather.raining == true or false,
        }
    )
end

local function resolveWellbeing(ir, state, context)
    local extensions = type(ir.extensions) == "table" and ir.extensions or nil
    local followsWellbeingAnswer = Internal.FollowsWellbeingAnswer
    local situation = context and context.dialogueSituation
    local npc = situation and situation.npc or nil
    local needs = npc and npc.needs or nil
    local emotion = npc and npc.emotion or nil
    local healthState = npc and npc.healthState or nil
    local personality = context and context.npcPersonality
    local authoredStyle = type(personality) == "table"
        and personality.socialStyle or nil
    if extensions and extensions.dialogueFollowUp == "WELLBEING"
        and type(followsWellbeingAnswer) == "function"
        and followsWellbeingAnswer(context)
    then
        return catalogResponse("semantic.question.wellbeing.follow_up", ir, state, context)
    end
    if type(healthState) == "string"
        and (healthState == "injured"
            or healthState == "wounded"
            or healthState == "critical")
        and (authoredStyle == "friendly"
            or authoredStyle == "protective"
            or authoredStyle == "withdrawn")
    then
        local grounded = catalogResponse("semantic.question.wellbeing.grounded", ir, state, context)
        if grounded then return grounded end
    end
    local healthUnknown = type(healthState) ~= "string"
        or healthState == ""
        or healthState == "unknown"
    if healthUnknown
        and (type(needs) ~= "table" or needs.highest == nil)
        and (type(emotion) ~= "table" or emotion.highest == nil)
    then
        return catalogResponse("semantic.question.wellbeing.unknown", ir, state, context)
    end
    return catalogResponse(
        "semantic.question.wellbeing", ir, state, context, {
            needType = context and context.dialogueSituation
                and context.dialogueSituation.npc
                and context.dialogueSituation.npc.needs
                and context.dialogueSituation.npc.needs.highest,
        }
    )
end

Internal.ResolveActivity = resolveActivity
Internal.ResolveWhatsUp = resolveWhatsUp
Internal.ResolveWellbeing = resolveWellbeing

return Response
