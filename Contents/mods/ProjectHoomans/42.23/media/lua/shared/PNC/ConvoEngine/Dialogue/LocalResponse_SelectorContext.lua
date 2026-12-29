-- Deterministic response selector context and social turn counter helpers.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Response = PNC.ConvoEngine.LocalResponse or {}
PNC.ConvoEngine.LocalResponse = Response
Response.Internal = Response.Internal or {}
local Internal = Response.Internal

local function socialCounts(state)
    local hostilityCount = 0
    local insultCount = 0
    local lastSpeechAct
    local events = state and type(state.Recent) == "function"
        and state:Recent(8, true) or {}
    local index
    local event
    for index = 1, #events do
        event = events[index]
        if index == 1 then lastSpeechAct = event.speechAct end
        if event.speechAct == "INSULT"
            or event.speechAct == "HOSTILE_REMARK"
            or event.speechAct == "THREATEN"
        then
            hostilityCount = hostilityCount + 1
        end
        if event.speechAct == "INSULT" then insultCount = insultCount + 1 end
    end
    return hostilityCount, insultCount, lastSpeechAct
end

local function resolveInjury(context)
    local sit = PNC.ConvoEngine.DialogueSituation
    local fn = sit and sit.Internal and sit.Internal.ResolveInjuryState
    if type(fn) == "function" then
        return fn(context)
    end
    return type(context) == "table" and context.npcState or nil
end

local function selectorContext(ir, state, context)
    context = type(context) == "table" and context or {}
    local world = type(context.worldContext) == "table"
        and context.worldContext or {}
    local time = type(world.time) == "table" and world.time or {}
    local situation = type(context.dialogueSituation) == "table"
        and context.dialogueSituation or {}
    local npc = type(situation.npc) == "table" and situation.npc or {}
    local activity = type(npc.activity) == "table" and npc.activity or {}
    local needs = type(npc.needs) == "table" and npc.needs or {}
    local emotion = type(npc.emotion) == "table" and npc.emotion or {}
    local social = type(situation.social) == "table" and situation.social or {}
    local hostilityCount, insultCount, lastSpeechAct = socialCounts(state)
    local previousAction
    local dialogue = type(context.semanticDialogueContext) == "table"
        and context.semanticDialogueContext or nil
    local recentTurns = dialogue and dialogue.recentTurns or nil
    local currentSequence = dialogue and tonumber(dialogue.sequence) or nil
    local skippedCurrent = false
    if type(recentTurns) == "table" then
        for index = 1, math.min(#recentTurns, 8) do
            local turn = recentTurns[index]
            if type(turn) == "table" and turn.speaker == "player"
                and type(turn.action) == "string"
            then
                if currentSequence ~= nil
                    and tonumber(turn.sequence) == currentSequence
                then
                    skippedCurrent = true
                elseif not skippedCurrent then
                    skippedCurrent = true
                else
                    previousAction = turn.action
                    break
                end
            end
        end
    end
    local topic = (type(context.topic) == "string" and context.topic ~= "" and context.topic)
        or (ir and ir.extensions and ir.extensions.topic) or nil
    if type(topic) == "table" then
        topic = topic.id or topic.key
    end
    local injury = type(npc.injury) == "table" and npc.injury or resolveInjury(context) or {}
    return {
        npcID = context.npcID,
        topic = topic,
        currentTopic = topic or state and state.currentTopic
            or context.currentTopic,
        previousTopic = state and state.previousTopic
            or context.previousTopic,
        previousAction = previousAction,
        lastIntent = state and state.lastIntent or context.lastIntent,
        lastAction = state and state.lastAction or context.lastAction,
        lastSpeaker = state and state.lastSpeaker or context.lastSpeaker,
        intent = ir and ir.intent,
        action = (ir and ir.action) or context.action,
        subject = ir and ir.subject,
        stateValue = ir and (ir.stateValue or (ir.slots and ir.slots.state and ir.slots.state.value)),
        pattern = ir and ir.provenance and ir.provenance.pattern,
        relationshipState = context.relationshipState
            or context.conversationRelationshipID,
        identityTrust = context.identityTrust,
        pendingRequest = state and state.pendingRequest
            or context.pendingRequest,
        hasPendingRequest = (state and state.pendingRequest ~= nil)
            or (context.pendingRequest ~= nil),
        worldContext = world,
        timeBand = world.timeBand or time.band or context.timeBand,
        activity = activity.id,
        busy = activity.busy,
        memoryAvailable = type(context.npcGossip) == "table"
            and type(context.npcGossip.statements) == "table"
            and #context.npcGossip.statements > 0 or false,
        needType = needs.highest,
        needUrgency = needs.urgency,
        emotionType = emotion.highest,
        emotionUrgency = emotion.urgency,
        healthState = npc.healthState or injury.healthState,
        knoxExposure = injury.knoxExposure,
        salivaTransmissible = injury.salivaTransmissible,
        isBitten = injury.isBitten,
        hasOpenWounds = injury.hasOpenWounds,
        relationshipAttitude = social.attitude,
        socialStyle = (function()
            local base = context.socialStyle or social.style
            local sc = type(ir) == "table" and type(ir.socialContext) == "table"
                and ir.socialContext or nil
            if not sc then return base end
            local tone = tostring(sc.playerTone or "neutral")
            if sc.selfDirected ~= true and (sc.playerRude == true or tone == "hostile") then
                if base == nil or base == "neutral" or base == "warm" or base == "friendly" then
                    return "guarded"
                end
            elseif sc.playerShouting == true or tone == "urgent" then
                if base == nil or base == "neutral" then
                    return "terse"
                end
            elseif sc.playerPolite == true then
                if base == nil or base == "neutral" then
                    return "warm"
                end
            end
            return base
        end)(),
        playerTone = type(ir) == "table" and type(ir.socialContext) == "table"
            and ir.socialContext.playerTone or nil,
        playerRude = type(ir) == "table" and type(ir.socialContext) == "table"
            and ir.socialContext.playerRude == true or false,
        playerShouting = type(ir) == "table" and type(ir.socialContext) == "table"
            and ir.socialContext.playerShouting == true or false,
        playerPolite = type(ir) == "table" and type(ir.socialContext) == "table"
            and ir.socialContext.playerPolite == true or false,
        hostilityCount = math.max(hostilityCount, tonumber(context.hostilityCount) or 0),
        insultCount = math.max(insultCount, tonumber(context.insultCount) or 0),
        insultForm = ir and ir.slots and (type(ir.slots.insultForm) == "table" and ir.slots.insultForm.value or ir.slots.insultForm) or nil,
        insultKind = ir and ir.slots and (type(ir.slots.insultKind) == "table" and ir.slots.insultKind.value or ir.slots.insultKind) or nil,
        insultSeverity = ir and ir.slots and (type(ir.slots.insultSeverity) == "table" and ir.slots.insultSeverity.value or ir.slots.insultSeverity) or nil,
        insultMirrorable = (ir and ir.slots and (type(ir.slots.insultMirrorable) == "table" and ir.slots.insultMirrorable.value or ir.slots.insultMirrorable) == true
            and ((type(ir.slots.insultKind) == "table" and ir.slots.insultKind.value or ir.slots.insultKind) ~= "hate_speech")) or false,
        realityMismatch = ir and ir.socialContext and ir.socialContext.realityMismatch or nil,
        factuality = ir and ir.socialContext and ir.socialContext.factuality or nil,
        repairGuarded = ir and ir.socialContext and ir.socialContext.repairGuarded == true or false,
        lastMirroredTurn = state and state.lastMirroredTurn == true or false,
        lastSpeechAct = lastSpeechAct,
        socialRole = context.socialRole or social.role,
        farewellSpeaker = context.farewellSpeaker,
        worldRaiderSurge = context.worldRaiderSurge,
        npcAnnoyed = context.npcAnnoyed,
        npcFedUp = context.npcFedUp,
        annoyed = context.annoyed == true or context.npcAnnoyed == true,
        fed_up = context.fed_up == true or context.npcFedUp == true,
        role = context.role or context.actorRole or context.npcType,
        actorRole = context.actorRole or context.role or context.npcType,
        stance = context.stance or (social and social.attitude) or nil,
        feeling = context.feeling or (type(situation.feeling) == "table" and situation.feeling.primary or situation.feeling) or nil,
        feelingFamily = context.feelingFamily or (type(situation.feeling) == "table" and situation.feeling.family or nil) or nil,
        feelingIntensity = context.feelingIntensity or (type(situation.feeling) == "table" and situation.feeling.intensity or nil) or nil,
        secondaryFeeling = context.secondaryFeeling or (type(situation.feeling) == "table" and situation.feeling.secondary or nil) or nil,
        relBond = context.relBond or context.bondKind,
        bondClass = context.bondClass,
        bondKind = context.bondKind or context.relBond,
        speakerKinRole = context.speakerKinRole,
        bondProfile = context.bondProfile,
        isEstranged = context.isEstranged,
        cadenceStage = context.cadenceStage,
        affectionContext = context.affectionContext,
        relationQuadrant = context.relationQuadrant,
        mood = context.mood or context.moodPrimary,
        combatReactionRole = context.combatReactionRole,
        channel = context.channel,
        nearbyLive = context.nearbyLive == true,
        signal = context.signal or context.signalQuality,
        injured = context.injured == true
            or npc.healthState == "injured"
            or npc.healthState == "wounded"
            or npc.healthState == "critical"
            or injury.hasOpenWounds == true,
        askCount = context.askCount,
        approval = context.approval,
        familiarity = context.familiarity,
        hostile = context.hostile == true,
        isNightOrDusk = context.isNightOrDusk == true,
        voiceRegister = context.voiceRegister,
        profanityStyle = context.profanityStyle,
        warmth = context.warmth,
        verbosity = context.verbosity,
        personalityCompassion = context.personalityCompassion,
        personalitySociability = context.personalitySociability,
        personalityForgiveness = context.personalityForgiveness,
        personalityBravery = context.personalityBravery,
        personalityMaterialism = context.personalityMaterialism,
        personalityAggression = context.personalityAggression,
        personalityLoyalty = context.personalityLoyalty,
        padV = context.padV,
        padA = context.padA,
        padD = context.padD,
        gist = context.gist,
        actorID = context.actorID or context.npcID,
        targetKey = context.targetKey or context.playerKey or context.characterUUID,
        speakerActor = context.speakerActor or context.npcRecord or context.actor,
        listenerActor = context.listenerActor or context.player,
        targetActor = context.targetActor or context.activeInquiryPeer,
        npcName = context.npcName or context.npcFullName,
        playerName = context.playerName or context.playerFirstName or context.playerAddressName,
        identityKnown = context.identityKnown,
        identityState = context.identityState,
        knowsListenerName = context.knowsListenerName,
        isFirstMeet = context.isFirstMeet,
        turnCount = context.turnCount or (state and state.sequence) or 0,
        tokens = type(context.tokens) == "table" and context.tokens or nil,
    }
end

Internal.SocialCounts = socialCounts
Internal.SelectorContext = selectorContext

return Response
