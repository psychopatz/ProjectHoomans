-- Human-kill and player-assault combat reaction handlers for CombatReactionService.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local HumanEvents = {}

function HumanEvents.attach(Service, deps)
    local Core = deps.Core
    local Profile = deps.Profile
    local Moment = deps.Moment
    local Arbiter = deps.Arbiter
    local WeaponContext = deps.WeaponContext
    local call = deps.call
    local coordinate = deps.coordinate
    local playerKey = deps.playerKey
    local distanceSq = deps.distanceSq
    local canSee = deps.canSee
    local sortedNearbyPlayers = deps.sortedNearbyPlayers
    local baseKillMoment = deps.baseKillMoment
    local speakerMoment = deps.speakerMoment
    local sendReaction = deps.sendReaction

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
        local beats = PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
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
        local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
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
end

return HumanEvents
