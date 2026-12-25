-- Cheap ephemeral semantic speech for routine zombie kills.
--
-- Routine kills never become relationship/conduct memories here. Meaningful
-- encounter outcomes remain owned by SocialEncounterTracker/SocialEvents.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local _sortCtx = nil

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Service = PNC.ConvoEngine.CombatReactionService or {}
PNC.ConvoEngine.CombatReactionService = Service
PNC.SemanticCombatReactionService = Service

local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Spatial = PNC.SpatialIndex
local Perception = PNC.Perception
local Network = PNC.Network
local Reactions = PNC.ConvoEngine.SocialReactions
    or require "PNC/ConvoEngine/Social/Reaction"
local Profile = PNC.ConvoEngine.CombatReactionProfile
    or require "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile"
local Moment = PNC.ConvoEngine.CombatMoment
    or require "PNC/ConvoEngine/PNC_SemanticCombatMoment"
local Arbiter = PNC.ConvoEngine.CombatBanterArbiter
    or require "PNC/ConvoEngine/CombatBanterArbiter"
local WeaponContext = PNC.ConvoEngine.CombatWeaponContext
    or require "PNC/ConvoEngine/PNC_SemanticCombatWeaponContext"
local TokenFormatter = PNC.ConvoEngine.TokenFormatter
    or require "PNC/ConvoEngine/TokenFormatter"

Service.VERSION = 1
Service.REACTION_RADIUS = tonumber(Const and Const.ZOMBIE_TARGET_RADIUS) or 12
Service.MAX_PLAYER_KILL_SPEAKERS = 2
Service.MAX_NPC_KILL_LISTENERS = 2
Service.SPEAKER_COOLDOWN_MS = 5000
Service.PLAYER_REACTION_COOLDOWN_MS = 5000
Service.BANTER_PRIORITY = 24
Service.EventSequence = tonumber(Service.EventSequence) or 0

local function call(object, method, ...)
    if not object or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object, ...)
    return ok and value or nil
end

local function coordinate(object, method, fallback)
    local value = call(object, method)
    if value == nil then value = fallback end
    return tonumber(value)
end

local function playerKey(player)
    local hooks = PNC.SocialEventHooks
    if hooks and type(hooks.ResolvePlayerKey) == "function" then
        local value = hooks.ResolvePlayerKey(player)
        if value then return tostring(value) end
    end
    local onlineID = call(player, "getOnlineID")
    local username = call(player, "getUsername")
    return "player:" .. tostring(onlineID or username or "unknown")
end

local function distanceSq(x1, y1, x2, y2)
    if Core and type(Core.DistanceSq) == "function" then
        return Core.DistanceSq(x1, y1, x2, y2)
    end
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

local function canSee(record, object)
    return Perception and type(Perception.CanSeeWorldObject) == "function"
        and Perception.CanSeeWorldObject(record, object) == true
end

local function liveBody(record)
    if not record or record.alive == false or not Registry
        or type(Registry.GetLiveZombie) ~= "function"
    then return nil end
    local body = Registry.GetLiveZombie(record.id)
    if not body or (body.isDead and body:isDead()) then return nil end
    return body
end

local function newEventID(record, eventType, now, sequence)
    Service.EventSequence = (tonumber(Service.EventSequence) or 0) + 1
    return table.concat({
        "semantic", tostring(eventType), tostring(record.id),
        tostring(math.floor(tonumber(now) or 0)),
        tostring(sequence or Service.EventSequence),
    }, ":")
end

local function eventFacts(
    eventID, eventType, record, profile, spec, burst, moment
)
    local x = tonumber(spec.x or record.x)
    local y = tonumber(spec.y or record.y)
    local z = tonumber(spec.z or record.z)
    local actorKind = tostring(spec.actorKind or "player")
    local humanKill = eventType == "hostile_npc_kill_self"
    local summary
    if eventType == "player_assaulted_npc" then
        summary = "the player attacked this survivor and provoked a hostile response"
    elseif humanKill then
        summary = "the NPC killed a hostile survivor nearby"
    elseif eventType == "zombie_kill_self" then
        summary = burst > 1
            and "the NPC killed another zombie during the fight"
            or "the NPC killed a zombie nearby"
    else
        summary = burst > 1
            and "the player killed another zombie nearby"
            or "the player killed a zombie nearby"
    end
    return {
        [eventID] = {
            eventRef = eventID,
            authoritative = true,
            disclosure = "player",
            summary = summary,
            happened = summary,
            location = x and y and { x = x, y = y, z = z or 0 } or "nearby",
            count = profile.nearbyZombieCount,
            countBand = profile.combatPressure,
            quantity = profile.quantity,
            health = profile.health,
            healthState = profile.healthState,
            nextAction = humanKill
                and (spec.nextAction
                    or "Check the area and make sure the fight is over.")
                or profile.nextAction,
            actorKind = actorKind,
            targetKind = spec.targetKind,
            targetID = spec.targetID,
            hostilityReason = spec.hostilityReason,
            killBurstCount = burst,
            weaponFamily = moment and moment.weaponFamily,
            weaponSkill = moment and moment.weaponSkill,
            weaponSkillLevel = moment and moment.weaponSkillLevel,
            weaponSkillBand = moment and moment.weaponSkillBand,
            weaponDisplayName = moment and moment.weaponDisplayName,
            hitZone = moment and moment.hitZone,
            woundType = moment and moment.woundType,
            combatMomentKind = moment and moment.kind or "kill",
            combatMomentPriority = moment and moment.priority or nil,
        },
    }
end

local reactionFamily

local function ambientPayload(
    record, profile, eventType, eventID, facts, burst, moment, spec
)
    local context = {
        eventType = eventType,
        eventRef = eventID,
        eventID = eventID,
        npcID = tostring(record.id),
        combatReactionRole = profile.combatReactionRole,
        combatReactionStyle = profile.combatReactionStyle,
        combatReactionMood = profile.combatReactionMood,
        combatPressure = profile.combatPressure,
        killerActorKind = profile.killerActorKind,
        combatAttackType = moment and moment.attackType,
        combatWeaponFamily = moment and moment.weaponFamily,
        combatWeaponSkill = moment and moment.weaponSkill,
        combatSkillBand = moment and moment.weaponSkillBand,
        combatHitZone = moment and moment.hitZone,
        combatWoundType = moment and moment.woundType,
        combatWeaponNamed = moment and moment.weaponNameEligible == true,
        combatWeaponDisplayName = moment and moment.weaponDisplayName,
        combatGroundFinisher = type(spec) == "table" and spec.attackKind == "ground",
        combatTagTeamStomp = type(spec) == "table" and spec.tagTeamStomp == true,
        assaultKind = type(spec) == "table" and spec.assaultKind or nil,
        friendlyPushTier = type(spec) == "table" and spec.friendlyPushTier or nil,
        friendlyPushCount = type(spec) == "table" and spec.friendlyPushCount or nil,
        lootCategory = type(spec) == "table" and spec.lootCategory or nil,
        lootItemName = type(spec) == "table" and spec.lootItemName or nil,
        addresseeName = type(spec) == "table" and spec.addresseeName or nil,
        isShove = type(spec) == "table" and spec.isShove == true or nil,
        relationshipState = profile.relationshipState,
        relationshipTier = profile.relationshipTier,
        socialStyle = profile.socialStyle,
        healthState = profile.healthState,
        factRefs = { eventID },
        semanticEventFacts = facts,
        killBurstCount = burst,
        presentationClass = "BARK",
        combatMoment = Moment.Snapshot(moment),
    }
    local realization = Reactions and type(Reactions.Resolve) == "function"
        and Reactions.Resolve({
            eventType = eventType,
            eventID = eventID,
            npcID = tostring(record.id),
            act = "REACT",
            topic = "combat",
            context = context,
        }) or nil
    if not realization or type(realization.fallback) ~= "string"
        or realization.fallback == ""
    then return nil, "semantic_realization_unavailable" end
    local presentationClass = realization.presentationClass
        or context.presentationClass or "BARK"
    context.presentationClass = presentationClass
    local lootName = context.lootItemName or "gear"
    local reactionTokens = {
        ["slot.weapon.name"] = context.combatWeaponDisplayName,
        ["combatWeaponDisplayName"] = context.combatWeaponDisplayName,
        ["loot.item"] = lootName,
        ["slot.item"] = lootName,
        ["listener.name"] = TokenFormatter.FirstTokenName(context.addresseeName),
        ["speaker.name"] = TokenFormatter.FirstTokenName(
            record.name or record.fullName or record.displayName
        ),
    }
    realization.fallback = TokenFormatter.Format(realization.fallback, reactionTokens)
    context.responsePlanID = realization.responsePlanID
    context.realizationFamily = realization.realizationFamily
    context.realizationID = realization.realizationID
    context.offerIDs = realization.offerIDs or {}
    return {
        lightweightBark = eventType ~= "player_assaulted_npc",
        source = eventType,
        eventID = eventID,
        eventRef = eventID,
        npcID = tostring(record.id),
        meaningful = false,
        transientInteraction = true,
        interactionTTLHours = 15 / 3600,
        factRefs = { eventID },
        semanticEventFacts = facts,
        offerIDs = realization.offerIDs or {},
        ambientFlavor = {
            eventID = eventID,
            eventRef = eventID,
            speechEventID = realization.realizationID,
            text = realization.fallback,
            semanticOwned = true,
            eventType = eventType,
            act = realization.semanticAct or "REACT",
            topic = realization.topic or "combat",
            responsePlanID = realization.responsePlanID,
            poolID = realization.realizationFamily,
            realizationFamily = realization.realizationFamily,
            realizationID = realization.realizationID,
            factRefs = { eventID },
            offerIDs = realization.offerIDs or {},
            semanticEventFacts = facts,
            family = reactionFamily(eventType),
            priority = 24,
            weight = 0.5,
            llmEligible = false,
            memoryEligible = false,
            npcID = tostring(record.id),
            socialRole = profile.relationshipState == "enemy"
                and "hostile" or "neutral",
            relationshipState = profile.relationshipState,
            relationshipTier = profile.relationshipTier,
            mergeKey = "combat_kill_reaction:" .. tostring(record.id),
            cooldowns = {
                familyMs = 3000,
                speakerMs = 3000,
                ambientMs = 900,
                mergeWindowMs = 500,
            },
            ttlMs = 7000,
            holdMs = 1100,
            context = context,
            presentationClass = presentationClass,
            combatMoment = Moment.Snapshot(moment),
            source = {
                kind = "semantic_speech",
                channel = "combat",
                eventType = eventType,
            },
        },
    }, nil, realization
end

reactionFamily = function(eventType)
    if eventType == "player_assaulted_npc" then
        return "combat_player_assaulted"
    end
    if eventType == "zombie_kill_witnessed" then
        return "combat_kill_witness"
    end
    if eventType == "hostile_npc_kill_self" then
        return "combat_human_kill_self"
    end
    return "combat_kill_self"
end

local function sendReaction(
    player, record, profile, eventType, spec, now, burst, sequence, moment
)
    if not Network or type(Network.SendConversationRelationshipForNPC)
        ~= "function" then
        return false, "relationship_transport_unavailable"
    end
    local eventID = newEventID(record, eventType, now, sequence)
    local facts = eventFacts(
        eventID, eventType, record, profile, spec, burst, moment
    )
    local payload, reason, realization = ambientPayload(
        record, profile, eventType, eventID, facts, burst, moment, spec
    )
    local audienceKey = playerKey(player)
    local family = reactionFamily(eventType)
    if not payload then
        if Arbiter and type(Arbiter.RecordPresentation) == "function" then
            Arbiter.RecordPresentation({
                accepted = false,
                reason = reason or "semantic_realization_unavailable",
                at = now,
                speakerID = tostring(record.id or ""),
                audienceKey = audienceKey,
                family = family,
                moment = moment,
                eventRef = eventID,
            })
        end
        return false, reason
    end
    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    local ok, sent
    if transport and type(transport.DeliverToPlayer) == "function"
        and type(payload.ambientFlavor) == "table"
    then
        local af = payload.ambientFlavor
        local nSent = transport.DeliverToPlayer(player, record, now, {
            eventType = eventType,
            eventRef = eventID,
            speechEventID = af.speechEventID,
            text = af.text,
            act = af.act or "REACT",
            domain = af.domain or "combat",
            topic = af.topic or "combat",
            channel = "combat",
            lane = af.lane or "beat",
            family = family,
            priority = af.priority or 60,
            weight = af.weight,
            holdMs = af.holdMs,
            ttlMs = af.ttlMs,
            cooldownMs = 0,
            familyCooldownMs = 0,
            presentationClass = af.presentationClass or "BARK",
            responsePlanID = payload.responsePlanID,
            realizationID = payload.realizationID,
            poolID = payload.poolID,
            realizationFamily = payload.realizationFamily,
            flowID = payload.flowID,
            factRefs = payload.factRefs,
            offerIDs = payload.offerIDs,
            semanticEventFacts = payload.semanticEventFacts,
            lightweightBark = payload.lightweightBark ~= false,
            meaningful = payload.meaningful == true,
            context = af.context,
        })
        ok, sent = true, (tonumber(nSent) or 0) > 0
    else
        ok, sent = pcall(
            Network.SendConversationRelationshipForNPC,
            player,
            record.id,
            eventType,
            payload
        )
    end
    local delivered = ok and sent == true
    if Arbiter and type(Arbiter.RecordPresentation) == "function" then
        Arbiter.RecordPresentation({
            accepted = delivered,
            reason = delivered and "presentation_sent"
                or ok and "presentation_transport_refused"
                or "presentation_transport_error",
            at = now,
            speakerID = tostring(record.id or ""),
            audienceKey = audienceKey,
            family = family,
            moment = moment,
            eventRef = eventID,
            responsePlanID = realization and realization.responsePlanID,
            realizationID = realization and realization.realizationID,
            presentationClass = realization and realization.presentationClass
                or payload.ambientFlavor
                    and payload.ambientFlavor.presentationClass,
            offerIDs = realization and realization.offerIDs,
        })
    end
    return delivered,
        ok and (sent == true and eventID or "transport_refused")
            or "transport_error"
end

local function compareStringAsc(a, b)
    local ad = distanceSq(_sortCtx.x, _sortCtx.y, tonumber(a.x) or _sortCtx.x, tonumber(a.y) or _sortCtx.y)
    local bd = distanceSq(_sortCtx.x, _sortCtx.y, tonumber(b.x) or _sortCtx.x, tonumber(b.y) or _sortCtx.y)
    if ad == bd then return tostring(a.id or "") < tostring(b.id or "") end
    return ad < bd
end

local function sortedNearbyNPCs(x, y)
    if not Spatial or type(Spatial.QueryNPCs) ~= "function" then return {} end
    local rows = Spatial.QueryNPCs(x, y, Service.REACTION_RADIUS)
    rows = type(rows) == "table" and rows or {}
    _sortCtx = { x = x, y = y }
    PC_Util.sort(rows, compareStringAsc)
    _sortCtx = nil
    return rows
end

local function compareSortEntry2(a, b)
    local ad = distanceSq(_sortCtx.x, _sortCtx.y,
        coordinate(a, "getX", _sortCtx.x), coordinate(a, "getY", _sortCtx.y))
    local bd = distanceSq(_sortCtx.x, _sortCtx.y,
        coordinate(b, "getX", _sortCtx.x), coordinate(b, "getY", _sortCtx.y))
    return ad < bd
end

local function sortedNearbyPlayers(x, y)
    if Spatial and type(Spatial.QueryPlayers) == "function" then
        local rows = Spatial.QueryPlayers(x, y, Service.REACTION_RADIUS)
        rows = type(rows) == "table" and rows or {}
        _sortCtx = { x = x, y = y }
        PC_Util.sort(rows, compareSortEntry2)
        _sortCtx = nil
        return rows
    end
    local rows = {}
    if Core and type(Core.ForEachPlayer) == "function" then
        Core.ForEachPlayer(function(player) rows[#rows + 1] = player end)
    end
    return rows
end

local function zombieKey(zombie)
    local value = call(zombie, "getOnlineID")
        or call(zombie, "getPersistentOutfitID")
    if value == nil then return nil end
    return tostring(value)
end

local function baseKillMoment(eventType, actorKind, actorID, target, spec, now)
    return Moment.Build({
        kind = "kill",
        eventType = eventType,
        actorKind = actorKind,
        actorID = actorID,
        targetKind = spec.targetKind or "zombie",
        targetID = spec.targetID or zombieKey(target),
        outcome = "killed",
        attackType = spec.attackType,
        attackKind = spec.attackKind,
        weaponFullType = spec.weaponFullType,
        weaponDisplayName = spec.weaponDisplayName,
        weaponFamily = spec.weaponFamily,
        weaponSkill = spec.weaponSkill,
        weaponSkillLevel = spec.weaponSkillLevel,
        weaponSkillBand = spec.weaponSkillBand,
        weaponNameEligible = spec.weaponNameEligible == true,
        partID = spec.partID or spec.partId,
        hitZone = spec.hitZone,
        woundType = spec.woundType,
        exceptional = spec.exceptional == true,
        priority = spec.priority or Service.BANTER_PRIORITY,
        presentationClass = "BARK",
        source = spec.source,
        occurredAt = now,
    })
end

local function speakerMoment(base, profile, burst)
    return Moment.WithSpeaker(base, {
        pressureBand = profile.combatPressure,
        nearbyCount = profile.nearbyZombieCount,
        healthState = profile.healthState,
        reactionMood = profile.combatReactionMood,
        reactionStyle = profile.combatReactionStyle,
        relationshipState = profile.relationshipState,
        relationshipTier = profile.relationshipTier,
        burstCount = burst,
    })
end

function Service.OnPlayerKill(player, zombie, spec)
    spec = type(spec) == "table" and spec or {}
    if not player or not zombie then return 0, "kill_context_invalid" end
    local x = coordinate(zombie, "getX", spec.x)
    local y = coordinate(zombie, "getY", spec.y)
    local z = coordinate(zombie, "getZ", spec.z)
    if not x or not y or not z then return 0, "kill_position_unavailable" end

    local key = playerKey(player)
    local now = tonumber(spec.now) or (Core and Core.Now and Core.Now()) or 0
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.ObserveCombatKill) == "function" then
        beats.ObserveCombatKill(player, "zombie", now, { isPlayer = true })
    end
    local baseMoment = baseKillMoment(
        "zombie_kill_witnessed", "player", key, zombie, spec, now
    )
    local gate, gateReason, globalBurst = Arbiter.Begin({
        streamKey = "player_kill:" .. key,
        now = now,
        cooldownMs = Service.PLAYER_REACTION_COOLDOWN_MS,
        maxSpeakers = Service.MAX_PLAYER_KILL_SPEAKERS,
        priority = baseMoment.priority,
        moment = baseMoment,
    })
    if not gate then
        return 0, gateReason == "stream_cooldown"
            and "reaction_coalesced" or gateReason
    end

    local radiusSq = Service.REACTION_RADIUS * Service.REACTION_RADIUS
    local emitted = 0
    for _, record in ipairs(sortedNearbyNPCs(x, y)) do
        if emitted >= Service.MAX_PLAYER_KILL_SPEAKERS then break end
        local body = liveBody(record)
        local isFleeing = type(record.fleeState) == "table" and record.fleeState.active == true
        local isDowned = record.health and record.health.state == "incapacitated"
        local isHostileToPlayer = tostring(record.tacticalClass or "") == "hostile"
            or (PNC.ConflictPolicy and type(PNC.ConflictPolicy.CanAttack) == "function"
                and PNC.ConflictPolicy.CanAttack(record, player) == true)
        if body and not isFleeing and not isDowned and not isHostileToPlayer
            and math.abs((tonumber(record.z) or 0) - z) < 1
            and distanceSq(x, y, tonumber(record.x) or x,
                tonumber(record.y) or y) <= radiusSq
            and canSee(record, player) and canSee(record, zombie)
        then
            local profile = Profile.Build(record, key, {
                role = "witness",
                actorKind = "player",
                inCombat = record.runtime
                    and record.runtime.target ~= nil,
                zombieObservation = record.runtime
                    and record.runtime.zombieObservation,
            })
            local moment = speakerMoment(
                baseMoment, profile, math.max(1, tonumber(globalBurst) or 1)
            )
            local allowed = Arbiter.Consider(gate, {
                now = now,
                speakerID = tostring(record.id),
                audienceKey = key,
                family = "combat_kill_witness",
                speakerCooldownMs = Service.SPEAKER_COOLDOWN_MS,
                familyCooldownMs = Service.SPEAKER_COOLDOWN_MS,
                priority = moment.priority,
                moment = moment,
            })
            if allowed then
                local sent = sendReaction(
                    player, record, profile, "zombie_kill_witnessed",
                    { actorKind = "player", x = x, y = y, z = z },
                    now, moment.burstCount, nil, moment
                )
                if sent then emitted = emitted + 1 end
            end
        end
    end
    return emitted, emitted > 0 and "semantic_reaction_emitted"
        or "no_semantic_reaction"
end

function Service.OnNPCKill(record, zombie, spec)
    spec = type(spec) == "table" and spec or {}
    if not record or record.alive == false or not zombie then
        return 0, "kill_context_invalid"
    end
    local now = tonumber(spec.now) or (Core and Core.Now and Core.Now()) or 0
    local x = coordinate(zombie, "getX", spec.x or record.x)
    local y = coordinate(zombie, "getY", spec.y or record.y)
    local z = coordinate(zombie, "getZ", spec.z or record.z)
    if not x or not y or not z then return 0, "kill_position_unavailable" end

    local weapon = WeaponContext.Build(record, spec)
    spec.attackType = weapon.attackType
    spec.attackKind = weapon.attackKind
    spec.weaponFullType = weapon.weaponFullType
    spec.weaponDisplayName = weapon.weaponDisplayName
    spec.weaponFamily = weapon.weaponFamily
    spec.weaponSkill = weapon.weaponSkill
    spec.weaponSkillLevel = weapon.weaponSkillLevel
    spec.weaponSkillBand = weapon.weaponSkillBand
    spec.weaponNameEligible = weapon.weaponNameEligible
    spec.partId = weapon.partID
    spec.hitZone = weapon.hitZone
    spec.woundType = weapon.woundType
    local baseMoment = baseKillMoment(
        "zombie_kill_self",
        "npc",
        tostring(record.id or ""),
        zombie,
        spec,
        now
    )
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.ObserveCombatKill) == "function" then
        beats.ObserveCombatKill(record, "zombie", now)
    end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.EvaluateCandidate) == "function" and spec.ignoreDirector ~= true then
        local dirOk, dirInfo = Dir.EvaluateCandidate({
            speaker = record,
            scopeKey = "npc_kill:" .. tostring(record.id or ""),
            topic = "combat_kill_self",
            tier = 1,
            urgency = 45,
            salience = 54,
            saturationWindowMs = 22000,
            silenceThreshold = 46,
            markOnAdmit = false,
            now = now,
        })
        if not dirOk then
            return 0, tostring(dirInfo and dirInfo.reason or "director_suppressed")
        end
    end

    local gate, gateReason, burst = Arbiter.Begin({
        streamKey = "npc_kill:" .. tostring(record.id or ""),
        now = now,
        cooldownMs = Service.SPEAKER_COOLDOWN_MS,
        maxSpeakers = Service.MAX_NPC_KILL_LISTENERS,
        priority = baseMoment.priority,
        moment = baseMoment,
    })
    if not gate then
        return 0, gateReason == "stream_cooldown"
            and "speaker_cooldown" or gateReason
    end

    local radiusSq = Service.REACTION_RADIUS * Service.REACTION_RADIUS
    local listeners = 0
    local eventType = "zombie_kill_self"
    for _, player in ipairs(sortedNearbyPlayers(x, y)) do
        if listeners >= Service.MAX_NPC_KILL_LISTENERS then break end
        local px = coordinate(player, "getX")
        local py = coordinate(player, "getY")
        local pz = coordinate(player, "getZ")
        if px and py and pz and math.abs(pz - z) < 1
            and distanceSq(x, y, px, py) <= radiusSq
            and canSee(record, player)
        then
            local key = playerKey(player)
            local profile = Profile.Build(record, key, {
                role = "killer",
                actorKind = "npc",
                inCombat = true,
                zombieObservation = record.runtime
                    and record.runtime.zombieObservation,
            })
            local moment = speakerMoment(
                baseMoment, profile, math.max(1, tonumber(burst) or 1)
            )
            local allowed = Arbiter.Consider(gate, {
                now = now,
                audienceKey = key,
                family = "combat_kill_self",
                familyCooldownMs = Service.SPEAKER_COOLDOWN_MS,
                priority = moment.priority,
                moment = moment,
            })
            if allowed then
                local sent = sendReaction(
                    player, record, profile, eventType,
                    {
                        actorKind = "npc",
                        attackKind = spec.attackKind,
                        tagTeamStomp = spec.tagTeamStomp == true,
                        x = x, y = y, z = z,
                    },
                    now, moment.burstCount, nil, moment
                )
                if sent then
                    listeners = listeners + 1
                    if Dir then
                        if type(Dir.MarkSpoken) == "function" then
                            Dir.MarkSpoken("npc_kill:" .. tostring(record.id or ""), "combat_kill_self", 1, now, record.id)
                        end
                        if type(Dir.RecordStoryMoment) == "function" then
                            local perc = PNC.Perception
                            local gKey = tostring(perc and perc.GetTeamKey and perc.GetTeamKey(record) or "__default__")
                            Dir.RecordStoryMoment(gKey, {
                                kind = "finished_skirmish",
                                topic = "post_fight",
                                actorId = record.id,
                                salience = 58,
                                valence = 0,
                                ttlMs = 180000,
                            }, now)
                        end
                    end
                end
            end
        end
    end
    return listeners, listeners > 0 and "semantic_reaction_emitted"
        or "no_listener"
end

function Service.OnNPCHumanKill(record, targetRecord, targetBody, spec)
    spec = type(spec) == "table" and spec or {}
    if not record or record.alive == false
        or not targetRecord or targetRecord.alive ~= false
    then
        return 0, "kill_context_invalid"
    end
    local now = tonumber(spec.now) or (Core and Core.Now and Core.Now()) or 0
    local x = tonumber(spec.x or targetRecord.x or record.x)
    local y = tonumber(spec.y or targetRecord.y or record.y)
    local z = tonumber(spec.z or targetRecord.z or record.z)
    if not x or not y or not z then return 0, "kill_position_unavailable" end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.ObserveCombatKill) == "function" then
        beats.ObserveCombatKill(record, "hostile_human", now)
    end

    local weapon = WeaponContext.Build(record, spec)
    spec.attackType = weapon.attackType
    spec.attackKind = weapon.attackKind
    spec.weaponFullType = weapon.weaponFullType
    spec.weaponDisplayName = weapon.weaponDisplayName
    spec.weaponFamily = weapon.weaponFamily
    spec.weaponSkill = weapon.weaponSkill
    spec.weaponSkillLevel = weapon.weaponSkillLevel
    spec.weaponSkillBand = weapon.weaponSkillBand
    spec.weaponNameEligible = weapon.weaponNameEligible
    spec.partId = weapon.partID
    spec.hitZone = weapon.hitZone
    spec.woundType = weapon.woundType
    spec.targetKind = "human_npc"
    spec.targetID = tostring(targetRecord.id or "")
    spec.x, spec.y, spec.z = x, y, z

    local eventType = "hostile_npc_kill_self"
    local baseMoment = baseKillMoment(
        eventType,
        "npc",
        tostring(record.id or ""),
        targetRecord,
        spec,
        now
    )
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.EvaluateCandidate) == "function" and spec.ignoreDirector ~= true then
        local dirOk, dirInfo = Dir.EvaluateCandidate({
            speaker = record,
            scopeKey = "npc_human_kill:" .. tostring(record.id or ""),
            topic = "combat_human_kill_self",
            tier = 2,
            urgency = 80,
            salience = 74,
            saturationWindowMs = 15000,
            silenceThreshold = 40,
            markOnAdmit = false,
            now = now,
        })
        if not dirOk then
            return 0, tostring(dirInfo and dirInfo.reason or "director_suppressed")
        end
    end

    local gate, gateReason, burst = Arbiter.Begin({
        streamKey = "npc_kill:" .. tostring(record.id or ""),
        now = now,
        cooldownMs = Service.SPEAKER_COOLDOWN_MS,
        maxSpeakers = Service.MAX_NPC_KILL_LISTENERS,
        priority = baseMoment.priority,
        moment = baseMoment,
    })
    if not gate then
        return 0, gateReason == "stream_cooldown"
            and "speaker_cooldown" or gateReason
    end

    local radiusSq = Service.REACTION_RADIUS * Service.REACTION_RADIUS
    local listeners = 0
    for _, player in ipairs(sortedNearbyPlayers(x, y)) do
        if listeners >= Service.MAX_NPC_KILL_LISTENERS then break end
        local px = coordinate(player, "getX")
        local py = coordinate(player, "getY")
        local pz = coordinate(player, "getZ")
        if px and py and pz and math.abs(pz - z) < 1
            and distanceSq(x, y, px, py) <= radiusSq
            and canSee(record, player)
        then
            local key = playerKey(player)
            local profile = Profile.Build(record, key, {
                role = "killer",
                actorKind = "npc",
                inCombat = true,
                zombieObservation = record.runtime
                    and record.runtime.zombieObservation,
            })
            local moment = speakerMoment(
                baseMoment, profile, math.max(1, tonumber(burst) or 1)
            )
            local allowed = Arbiter.Consider(gate, {
                now = now,
                audienceKey = key,
                family = "combat_human_kill_self",
                familyCooldownMs = Service.SPEAKER_COOLDOWN_MS,
                priority = moment.priority,
                moment = moment,
            })
            if allowed then
                local sent = sendReaction(
                    player, record, profile, eventType,
                    {
                        actorKind = "npc",
                        targetKind = "human_npc",
                        targetID = spec.targetID,
                        hostilityReason = spec.hostilityReason,
                        nextAction = spec.nextAction,
                        x = x, y = y, z = z,
                    },
                    now, moment.burstCount, nil, moment
                )
                if sent then listeners = listeners + 1 end
            end
        end
    end
    return listeners, listeners > 0 and "semantic_reaction_emitted"
        or "no_listener"
end

function Service.OnPlayerAssaultedNPC(record, player, spec)
    spec = type(spec) == "table" and spec or {}
    if not record or record.alive == false or not player then
        return 0, "assault_context_invalid"
    end
    local now = tonumber(spec.now) or (Core and Core.Now and Core.Now()) or 0
    local x = tonumber(spec.x or record.x)
    local y = tonumber(spec.y or record.y)
    local z = tonumber(spec.z or record.z)
    if not x or not y or not z then
        return 0, "assault_position_unavailable"
    end
    local key = playerKey(player)
    local profile = Profile.Build(record, key, {
        role = "victim",
        actorKind = "player",
        inCombat = true,
        zombieObservation = record.runtime
            and record.runtime.zombieObservation,
    })
    local moment = Moment.Build({
        kind = "assault",
        eventType = "player_assaulted_npc",
        actorKind = "player",
        actorID = key,
        targetKind = "human_npc",
        targetID = tostring(record.id or ""),
        outcome = "provoked_hostility",
        attackType = spec.attackType,
        attackKind = spec.attackKind,
        woundType = spec.woundType,
        pressureBand = profile.combatPressure,
        healthState = profile.healthState,
        reactionMood = profile.combatReactionMood,
        reactionStyle = profile.combatReactionStyle,
        relationshipState = profile.relationshipState,
        relationshipTier = profile.relationshipTier,
        priority = tonumber(spec.priority) or 40,
        presentationClass = "BARK",
        source = "player_assault",
        occurredAt = now,
    })
    local allowed, reason = Arbiter.Begin({
        streamKey = "player_assaulted_npc:" .. tostring(record.id or "")
            .. ":" .. tostring(spec.assaultKind or "default"),
        now = now,
        cooldownMs = tonumber(spec.cooldownMs) or Service.SPEAKER_COOLDOWN_MS,
        maxSpeakers = 1,
        priority = moment.priority,
        moment = moment,
    })
    if not allowed then
        return 0, reason == "stream_cooldown"
            and "speaker_cooldown" or reason
    end
    local descriptor = call(player, "getDescriptor")
    local addresseeName = (descriptor and call(descriptor, "getForename"))
        or call(player, "getDisplayName")
        or call(player, "getUsername")
        or "friend"
    local sent = sendReaction(
        player,
        record,
        profile,
        "player_assaulted_npc",
        {
            actorKind = "player",
            targetKind = "human_npc",
            targetID = tostring(record.id or ""),
            hostilityReason = spec.hostilityReason or "attacked_by_player",
            assaultKind = spec.assaultKind,
            friendlyPushTier = spec.friendlyPushTier,
            friendlyPushCount = spec.friendlyPushCount,
            lootCategory = spec.lootCategory,
            lootItemName = spec.lootItemName,
            addresseeName = tostring(addresseeName or "friend"),
            isShove = spec.isShove == true,
            nextAction = "Defend against the attacker.",
            x = x, y = y, z = z,
        },
        now,
        1,
        nil,
        moment
    )
    return sent and 1 or 0,
        sent and "semantic_reaction_emitted"
            or "semantic_reaction_suppressed"
end

function Service.ResetRuntime()
    if Arbiter and type(Arbiter.ResetRuntime) == "function" then
        Arbiter.ResetRuntime()
    end
    Service.EventSequence = 0
end

return Service
