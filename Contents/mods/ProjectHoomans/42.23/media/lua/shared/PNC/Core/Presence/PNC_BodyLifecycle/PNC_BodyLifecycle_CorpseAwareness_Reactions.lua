PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Awareness = PNC and PNC.CorpseAwareness
if not Awareness then return end

local Internal = Awareness.Internal or {}
local Deps = Internal.ReactionDeps or {}
local lower = Deps.lower
local safeDisplayText = Deps.safeDisplayText
local worldAgeHours = Deps.worldAgeHours
local deathMemoryID = Deps.deathMemoryID
local hasMemory = Deps.hasMemory
local knownKillerName = Deps.knownKillerName
local MEMORY_TYPE = Deps.MEMORY_TYPE
local MEMORY_LIMIT_PER_NPC = Deps.MEMORY_LIMIT_PER_NPC
local DETECTION_RADIUS_SQ = Deps.DETECTION_RADIUS_SQ
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
if type(InteractionLifecycle) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Interaction/Lifecycle"
    )
    InteractionLifecycle = ok and loaded or nil
end
local InteractionPersistence = PNC.Conversation
    and PNC.Conversation.InteractionLifecyclePersistence or nil
local SocialReactions = PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions or nil
if type(SocialReactions) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Social/Reaction"
    )
    SocialReactions = ok and loaded or nil
end

local function copyGreeting(greeting, interaction)
    local payload = {}
    for key, value in pairs(greeting or {}) do payload[key] = value end
    payload.interaction = interaction or greeting and greeting.interaction
    return payload
end

local function interactionForPlayer(observer, greeting, player)
    local Envelope = InteractionLifecycle
        and InteractionLifecycle.Envelope or nil
    local PlayerCharacters = PNC.PlayerCharacters
    local playerKey
    local eventID = greeting and greeting.eventID
    local eventType = greeting and greeting.eventType
        or "corpse_reaction"
    local spec
    if not Envelope or type(Envelope.NPCSpeech) ~= "function"
        or not PlayerCharacters
        or type(PlayerCharacters.GetEntityKey) ~= "function"
        or not eventID
    then
        return nil
    end
    playerKey = PlayerCharacters.GetEntityKey(player, {
        callback = "corpse_reaction_interaction",
        worldAgeHours = worldAgeHours(),
    })
    if not playerKey then return nil end
    if InteractionPersistence
        and type(InteractionPersistence.RegisterSharedEvent) == "function"
    then
        InteractionPersistence.RegisterSharedEvent({
            id = eventID,
            type = eventType,
            occurredAt = worldAgeHours(),
            source = "corpse_awareness",
        })
    end
    spec = {
        npcID = observer and observer.id,
        targetID = playerKey,
        playerUUID = playerKey,
        act = "REACT",
        topic = greeting.relationshipKind or eventType,
        beatID = "beat:" .. tostring(eventType) .. ":"
            .. tostring(eventID),
        responsePlanID = greeting.responsePlanID
            or "social.reaction." .. tostring(eventType),
        flowID = "social:" .. tostring(eventType),
        poolID = greeting.poolID or greeting.responsePlanID,
        eventType = eventType,
        eventRef = eventID,
        factRefs = greeting.memoryID and { greeting.memoryID } or nil,
        realizationFamily = greeting.realizationFamily,
        realizationID = greeting.realizationID,
        expectedReplies = { "ACK", "THANK", "REACT" },
        worldHour = worldAgeHours(),
        meaningful = true,
    }
    if InteractionPersistence
        and type(InteractionPersistence.RecordNPCSpeech) == "function"
    then
        local recorded = InteractionPersistence.RecordNPCSpeech(spec)
        if recorded and recorded.envelope then return recorded.envelope end
    end
    return Envelope.NPCSpeech(spec)
end

local function rememberWitness(
    observer,
    targetKey,
    identity,
    category,
    memoryID,
    attribution,
    knowsSubject
)
    local relationships = PNC.Relationships
    local tags = {
        corpse = true,
        death = true,
        witnessed = true,
        death_witnessed = true,
        subject_known = knowsSubject == true,
        ["relation_" .. category] = true,
    }
    local factionID = tostring(identity.factionID or "")
    local ok
    local runtime
    local sourceKey
    if factionID ~= "" then
        tags["faction:" .. string.sub(factionID, 1, 120)] = true
    end
    if type(attribution) == "table" then
        local attackerKind = lower(attribution.kind)
        if attackerKind == "player" or attackerKind == "npc" then
            tags["death_caused_by_" .. attackerKind] = true
        end
        if attribution.sourceKey and PNC.EntityRef
            and PNC.EntityRef.IsValid
            and PNC.EntityRef.IsValid(attribution.sourceKey)
        then
            sourceKey = attribution.sourceKey
        elseif attackerKind == "player" then
            local killerName = safeDisplayText(
                attribution.killerName,
                ""
            )
            if killerName ~= "" then
                tags["killer_name:" .. string.sub(killerName, 1, 80)] = true
            end
        end
    end
    if not relationships or type(relationships.AddMemory) ~= "function" then
        return false
    end
    ok = relationships.AddMemory(observer.id, targetKey, {
        id = memoryID,
        type = MEMORY_TYPE,
        aboutKey = targetKey,
        createdAt = worldAgeHours(),
        approvalEffect = 0,
        respectEffect = 0,
        moraleEffect = 0,
        strength = 1,
        decayPerDay = 0,
        permanent = true,
        shareable = false,
        knowledgeSource = "witnessed",
        sourceKey = sourceKey,
        tags = tags,
    })
    if ok ~= true then return false end
    runtime = observer.runtime or {}
    observer.runtime = runtime
    runtime.corpseAwarenessMemorySocial = observer.social
    runtime.corpseAwarenessMemoryCount = math.min(
        MEMORY_LIMIT_PER_NPC,
        (tonumber(runtime.corpseAwarenessMemoryCount) or 0) + 1
    )
    return true
end

local function hasSpokenMemory(relation, memoryID)
    return hasMemory(relation, memoryID)
end

local function playerCanHear(player, x, y, z)
    local px
    local py
    local pz
    local dx
    local dy
    if not player or player.isDead and player:isDead() then return false end
    px = player.getX and tonumber(player:getX()) or nil
    py = player.getY and tonumber(player:getY()) or nil
    pz = player.getZ and tonumber(player:getZ()) or nil
    if not px or not py or not pz or math.floor(pz) ~= math.floor(z) then
        return false
    end
    dx = px - x
    dy = py - y
    return dx * dx + dy * dy <= DETECTION_RADIUS_SQ
end

local function sendToNearbyPlayers(observer, actor, greeting)
    local core = PNC.Core
    local network = PNC.Network
    local x = actor and actor.getX and tonumber(actor:getX())
        or tonumber(observer and observer.x)
    local y = actor and actor.getY and tonumber(actor:getY())
        or tonumber(observer and observer.y)
    local z = actor and actor.getZ and tonumber(actor:getZ())
        or tonumber(observer and observer.z) or 0
    local sent = false
    if not x or not y or not core or type(core.ForEachPlayer) ~= "function"
        or not network or type(network.SendSocialGreeting) ~= "function"
    then
        return false
    end
    core.ForEachPlayer(function(player)
        local payload
        local interaction
        if playerCanHear(player, x, y, z) then
            interaction = interactionForPlayer(observer, greeting, player)
            payload = copyGreeting(greeting, interaction)
        end
        if payload and network.SendSocialGreeting(player, payload) == true then
            sent = true
        end
    end)
    return sent
end

local function anonymousSubjectFor(category)
    if category == "hostile" then return "a hostile" end
    return "someone"
end

local function resolveKnownKillerForObserver(observer, attribution)
    if type(attribution) ~= "table" then return "The killer" end
    local rawName = safeDisplayText(attribution.killerName, "")
    if rawName == "" then return "The killer" end
    local actorRef = PNC.ActorReference
    if type(actorRef) ~= "table" or type(actorRef.KnowsName) ~= "function" then
        local ok, loaded = pcall(require, "PNC/ConvoEngine/PNC_ActorReference")
        if ok and type(loaded) == "table" then actorRef = loaded end
    end
    local killerTarget = nil
    if attribution.kind == "player" then
        if PNC.Core and type(PNC.Core.ResolvePlayerByUsername) == "function" then
            killerTarget = PNC.Core.ResolvePlayerByUsername(rawName)
        end
        if not killerTarget then
            killerTarget = {
                isPlayer = true,
                username = rawName,
                name = rawName,
                getUsername = function() return rawName end,
                getDisplayName = function() return rawName end,
            }
        end
    elseif attribution.kind == "npc" and attribution.sourceKey then
        local npcId = tostring(attribution.sourceKey):gsub("^npc:", "")
        if PNC.Registry and type(PNC.Registry.Get) == "function" then
            killerTarget = PNC.Registry.Get(npcId)
        end
        if not killerTarget then
            killerTarget = { id = npcId, name = rawName }
        end
    end
    if type(actorRef) == "table" and type(actorRef.KnowsName) == "function" and killerTarget then
        if actorRef.KnowsName(observer, killerTarget) == true then
            local resolved = type(actorRef.NameFor) == "function"
                and actorRef.NameFor(observer, killerTarget, {
                    role = "reference",
                    unknownReference = "The killer",
                }) or rawName
            return safeDisplayText(resolved, "The killer")
        end
        return "The killer"
    end
    if attribution.kind == "player" then
        if type(observer) == "table" and (observer.recruited == true or observer.ownerUsername == rawName) then
            return rawName
        end
        return "The killer"
    end
    return rawName
end

local function speak(
    observer,
    actor,
    identity,
    category,
    token,
    attribution,
    revenge,
    knowsSubject
)
    local memory = PNC.Conversation
    and PNC.Conversation.Memory or nil
    local template
    local gossipPacket
    local npcID = tostring(observer.id or "")
    local memoryID = deathMemoryID(token)
    local speechEventID = "corpse_seen_" .. category
    local semantic
    local revengeMeaning = revenge and knownKillerName(attribution) ~= nil
    local subjectKnown = knowsSubject == true
    local subjectText = subjectKnown and identity.name
        or anonymousSubjectFor(category)
    local factionText = subjectKnown and identity.factionName ~= ""
        and identity.factionName or "an unknown faction"
    local arguments = {
        subject = subjectText,
        faction = factionText,
    }
    if not memory or type(memory.SelectGossipTemplate) ~= "function"
        or type(memory.BuildGossipPacket) ~= "function"
        or not actor
        or not memoryID
    then
        return false
    end
    semantic = SocialReactions and SocialReactions.Resolve and
        SocialReactions.Resolve({
            eventType = "corpse_reaction",
            eventID = "corpse-reaction:" .. tostring(npcID) .. ":"
                .. tostring(memoryID),
            npcID = npcID,
            context = {
                eventType = "corpse_reaction",
                corpseRevenge = revengeMeaning,
            },
            groundedFactRefs = { memoryID },
        }) or nil
    if not semantic then return false end
    if revengeMeaning then
        speechEventID = "corpse_seen_revenge_" .. category
        arguments.killer = resolveKnownKillerForObserver(observer, attribution)
        if arguments.faction == "an unknown faction" then
            arguments.faction = "our group"
        end
    end
    template = memory.SelectGossipTemplate(
        speechEventID,
        observer.identitySeed or 1,
        token
    )
    if not template then return false end
    gossipPacket = memory.BuildGossipPacket(template, arguments)
    if type(gossipPacket) ~= "table" then return false end
    if npcID == "" or not sendToNearbyPlayers(observer, actor, {
        eventID = string.sub(
            "corpse-reaction:" .. npcID .. ":" .. memoryID,
            1,
            384
        ),
        npcID = npcID,
        speechEventID = speechEventID,
        poolID = semantic.responsePlanID,
        responsePlanID = semantic.responsePlanID,
        responsePlan = semantic.responsePlan,
        realizationFamily = semantic.realizationFamily,
        realizationID = semantic.realizationID,
        resolvedText = semantic.fallback,
        factRefs = semantic.groundedFactRefs,
        eventType = "corpse_reaction",
        gossipPacket = gossipPacket,
        corpseNPCID = identity.npcID,
        corpseName = subjectKnown and identity.name or nil,
        subjectKnown = subjectKnown,
        factionName = subjectKnown and identity.factionName or "",
        relationshipKind = category,
        memoryID = memoryID,
        memoryType = MEMORY_TYPE,
    }) then
        return false
    end
    return true
end

Awareness.Internal.Reactions = {
    rememberWitness = rememberWitness,
    hasSpokenMemory = hasSpokenMemory,
    speak = speak,
}
