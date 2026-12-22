-- Social-event downstream bridge provider.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.SocialEvents = PNC.SocialEvents or {}
local SocialEvents = PNC.SocialEvents
local Internal = SocialEvents.Internal
local FACTION_INCIDENT_BY_SOCIAL_EVENT =
    Internal.FactionIncidentBySocialEvent
local factionIDForEntityKey = Internal.FactionIDForEntityKey

local NPC_KNOWLEDGE_SHARE_EVENTS = {
    survived_combat_together = true,
    survived_horde_attack = true,
    treated_wound = true,
    saved_from_incapacitation = true,
    protected_from_attacker = true,
    friendship_established = true,
    shared_meal = true,
    conversation = true,
    friendly_conversation = true,
    chatted = true,
    socialized = true,
}

local function npcIDFromEntityKey(entityKey)
    local EntityRef = PNC.EntityRef
    if not EntityRef or type(EntityRef.IsNPC) ~= "function"
        or not EntityRef.IsNPC(entityKey)
    then
        return nil
    end
    if type(EntityRef.ExtractID) == "function" then
        return EntityRef.ExtractID(entityKey)
    end
    return string.match(tostring(entityKey or ""), "^npc:(.+)$")
end

local function isHostileNPCPair(actorRecord, targetKey)
    local rels = actorRecord and actorRecord.social
        and actorRecord.social.relationships or nil
    local rel = type(rels) == "table" and rels[targetKey] or nil
    local state = type(rel) == "table" and tostring(rel.state or "") or ""
    return state == "enemy" or state == "rival"
end

-- Lightweight mutual NPC-to-NPC world-knowledge exchange on cooperative
-- interactions. Bounded to 2 facts per pair with a 24h runtime cooldown
-- (cooldowns stay in memory, never persisted to ModData).
local function propagateNPCWorldKnowledge(event)
    if not NPC_KNOWLEDGE_SHARE_EVENTS[event.type] then return end
    local worldKnowledge = PNC.WorldKnowledge
    if not worldKnowledge
        or type(worldKnowledge.PropagateConversation) ~= "function"
        or not PNC.Registry or type(PNC.Registry.Get) ~= "function"
    then
        return
    end
    local actorID = npcIDFromEntityKey(event.actorKey)
    local targetID = npcIDFromEntityKey(event.targetKey)
    if not actorID or not targetID or actorID == targetID then return end
    local actorRecord = PNC.Registry.Get(actorID)
    local targetRecord = PNC.Registry.Get(targetID)
    if not actorRecord or not targetRecord
        or actorRecord.alive == false or targetRecord.alive == false
    then
        return
    end
    if isHostileNPCPair(actorRecord, event.targetKey)
        or isHostileNPCPair(targetRecord, event.actorKey)
    then
        return
    end
    local opts = {
        authorized = true,
        channel = "conversation",
        max = 2,
        cooldown = 24,
        now = event.occurredAt,
        source = "npc_social:" .. tostring(event.type),
    }
    worldKnowledge.PropagateConversation(actorRecord, targetRecord, opts)
    worldKnowledge.PropagateConversation(targetRecord, actorRecord, opts)
end

-- Kinship & loyalty ripple weights for high-salience social events affecting a
-- bonded target. Bounded strictly to target's existing edges (<= 16), O(1).
local KIN_RIPPLE_EVENTS = {
    saved_from_incapacitation = { sign = 1, approval = 16, respect = 10, severeHarm = false },
    protected_from_attacker = { sign = 1, approval = 12, respect = 8, severeHarm = false },
    treated_wound = { sign = 1, approval = 8, respect = 5, severeHarm = false },
    player_damaged_npc = { sign = -1, approval = -22, respect = -6, severeHarm = true },
    abandoned_in_combat = { sign = -1, approval = -18, respect = -12, severeHarm = false },
    killed_ally = { sign = -1, approval = -45, respect = -15, severeHarm = true, lethal = true },
    murdered_ally = { sign = -1, approval = -55, respect = -20, severeHarm = true, lethal = true },
}

local function rippleScaleForBond(bond, approval)
    local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    if SocialBonds and type(SocialBonds.GetRippleScale) == "function" then
        return SocialBonds.GetRippleScale(bond, approval)
    end
    if type(bond) ~= "table" then return 0 end
    local cls = tostring(bond.class or "none")
    if cls == "family" then
        if (tonumber(approval) or 0) <= -25 then return 0 end
        return 0.60
    elseif cls == "lover" then
        if tostring(bond.kind or "") == "ex_lover" then return 0 end
        return 0.60
    elseif cls == "friend" then
        return 0.25
    end
    return 0
end

local function propagateKinshipRipples(event)
    if type(event) ~= "table" then return end
    if type(event.context) == "table" and event.context._isKinRipple == true then
        return
    end
    local rule = KIN_RIPPLE_EVENTS[tostring(event.type or "")]
    if not rule then return end
    local targetID = npcIDFromEntityKey(event.targetKey)
    if not targetID or not event.actorKey or event.actorKey == event.targetKey then
        return
    end
    local registry = PNC.Registry
    local relSvc = PNC.Relationships
    if not registry or type(registry.Get) ~= "function"
        or not relSvc or type(relSvc.ApplyEventMutation) ~= "function"
    then
        return
    end
    local targetRecord = registry.Get(targetID)
    if not targetRecord then return end
    local rels = targetRecord.social and targetRecord.social.relationships or nil
    if type(rels) ~= "table" then return end
    local targetFaction = factionIDForEntityKey(event.targetKey)
    local at = tonumber(event.occurredAt) or 0
    local tx = tonumber(targetRecord.x)
    local ty = tonumber(targetRecord.y)

    for relKey, _ in pairs(rels) do
        local kinID = npcIDFromEntityKey(relKey)
        if kinID and kinID ~= targetID and relKey ~= event.actorKey then
            local kinRecord = registry.Get(kinID)
            if kinRecord and kinRecord.alive ~= false then
                local kinToTarget = relSvc.Get and relSvc.Get(kinID, event.targetKey) or nil
                local scale = kinToTarget and rippleScaleForBond(kinToTarget.bond, kinToTarget.approval) or 0
                if scale > 0 then
                    local sameFaction = targetFaction ~= nil
                        and factionIDForEntityKey(relKey) == targetFaction
                    local nearby = false
                    if not sameFaction and tx and ty and tonumber(kinRecord.x) and tonumber(kinRecord.y) then
                        local dx = tonumber(kinRecord.x) - tx
                        local dy = tonumber(kinRecord.y) - ty
                        nearby = (dx * dx + dy * dy) <= (24 * 24)
                    end
                    if sameFaction or nearby then
                        local rippleID = "kin_ripple:" .. tostring(event.id) .. ":" .. tostring(kinID)
                        local appEff = math.floor(rule.approval * scale)
                        local respEff = math.floor(rule.respect * scale)
                        if appEff ~= 0 or respEff ~= 0 then
                            pcall(relSvc.ApplyEventMutation, kinID, event.actorKey, {
                                eventID = rippleID,
                                sourceSystem = "kinship_ripple",
                                interactionType = "kinship_ripple_" .. tostring(event.type),
                                worldAgeHours = at,
                                familiarityDelta = 2,
                                moraleDelta = rule.sign < 0 and -5 or 3,
                                memory = {
                                    id = "memory:" .. rippleID,
                                    type = rule.sign < 0 and "harmed_bonded_kin" or "helped_bonded_kin",
                                    aboutKey = event.actorKey,
                                    subjectKey = event.targetKey,
                                    createdAt = at,
                                    lastEvaluatedAt = at,
                                    approvalEffect = appEff,
                                    respectEffect = respEff,
                                    strength = 1,
                                    decayPerDay = rule.lethal and 0 or 0.04,
                                    permanent = rule.lethal == true,
                                    retentionClass = rule.lethal and "ANCHOR" or "LONG",
                                    shareable = true,
                                    knowledgeSource = nearby and "witnessed" or "told_by_trusted_person",
                                    tags = { kinship_ripple = true, baseEventType = event.type },
                                },
                            })
                        end
                        -- Lethal harm against family/lover creates a durable nemesis feud.
                        if rule.lethal == true and scale >= 0.5
                            and type(relSvc.SetDurableBond) == "function"
                        then
                            pcall(relSvc.SetDurableBond, kinID, event.actorKey, {
                                class = "enmity",
                                kind = "nemesis",
                            }, at, "kin_slain_feud")
                        end
                    end
                end
            end
        end
    end
end

local function applyPostProcess(event, output, definition)
    local factionIncidentType =
        FACTION_INCIDENT_BY_SOCIAL_EVENT[event.type]
    if factionIncidentType and PNC.FactionIncidentService then
        local actorFactionID =
            factionIDForEntityKey(event.actorKey)
        local targetFactionID =
            factionIDForEntityKey(event.targetKey)
        if PNC.FactionTelemetry then
            PNC.FactionTelemetry.RecordCallback({
                operation = "social_event_faction_bridge",
                worldAgeHours = event.occurredAt,
                actorKey = event.actorKey,
                subjectKey = event.targetKey,
                sourceFactionID = actorFactionID,
                targetFactionID = targetFactionID,
                result = actorFactionID and targetFactionID
                    and actorFactionID ~= targetFactionID
                    and "accepted" or "rejected",
                reason = not actorFactionID
                    and "actor_faction_missing"
                    or not targetFactionID
                        and "victim_faction_missing"
                    or actorFactionID == targetFactionID
                        and "same_faction"
                    or factionIncidentType,
            })
        end
        if actorFactionID and targetFactionID
            and actorFactionID ~= targetFactionID
        then
            local incidentOK, incidentReason, incidentDetails =
                PNC.FactionIncidentService.RecordPositiveEvent(
                    actorFactionID,
                    targetFactionID,
                    factionIncidentType,
                    {
                        worldAgeHours = event.occurredAt,
                        actorKey = event.actorKey,
                        subjectKey = event.targetKey,
                        externalID = "social-faction:"
                            .. event.id,
                        public = true,
                        witnessed = true,
                    }
                )
            output.factionIncident = {
                ok = incidentOK,
                reason = incidentReason,
                details = incidentDetails,
            }
            if event.type == "survived_combat_together"
                or event.type == "survived_horde_attack"
            then
                PNC.FactionIncidentService.RecordPositiveEvent(
                    targetFactionID,
                    actorFactionID,
                    factionIncidentType,
                    {
                        worldAgeHours = event.occurredAt,
                        actorKey = event.targetKey,
                        subjectKey = event.actorKey,
                        externalID = "social-faction-reciprocal:"
                            .. event.id,
                        public = true,
                        witnessed = true,
                    }
                )
            end
        end
    end
    if PNC.SocialEventDebug and PNC.SocialEventDebug.LogProcessed then
        PNC.SocialEventDebug.LogProcessed(output, definition)
    end
    if PNC.KnowledgeSocialEventAdapter
        and PNC.KnowledgeSocialEventAdapter.Record
    then
        output.knowledgeEvidenceCreated =
            PNC.KnowledgeSocialEventAdapter.Record(event)
    end
    pcall(propagateNPCWorldKnowledge, event)
    pcall(propagateKinshipRipples, event)
    return output
end

Internal.ApplyPostProcess = applyPostProcess

return Internal

