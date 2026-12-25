-- Semantic event facts, ambient payload assembly, and transport delivery for CombatReactionService.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Delivery = {}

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

local function reactionFamily(eventType)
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

function Delivery.Create(deps)
    local Network = deps.Network
    local Reactions = deps.Reactions
    local Moment = deps.Moment
    local Arbiter = deps.Arbiter
    local TokenFormatter = deps.TokenFormatter
    local newEventID = deps.newEventID
    local playerKey = deps.playerKey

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
        local transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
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

    return {
        sendReaction = sendReaction,
    }
end

return Delivery
