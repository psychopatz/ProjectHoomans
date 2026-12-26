if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Conduct = PNC.Conduct
local H = Conduct.Internal
local Core = PNC.Core
local EntityRef = PNC.EntityRef
local Types = PNC.ConductTypes
local Math = PNC.ConductMath
local Constants = PNC.ConductConstants

local CAPACITY_OUTCOMES = {
    evidence_pruned_by_limit = "pruned",
    permanent_evidence_limit = "dropped",
}

local function persistenceOutcome(
    participant,
    evidenceID,
    status,
    reason
)
    return {
        entityKey = participant.actorKey,
        subjectKey = participant.subjectKey,
        role = participant.role,
        evidenceID = evidenceID,
        status = status,
        reason = reason,
        durable = status == "prepared" or status == "persisted",
    }
end

function Conduct.PrepareSocialEvent(event, definition)
    local participants = {}
    local function add(actorKey, subjectKey, role)
        participants[#participants + 1] = {
            actorKey = actorKey,
            subjectKey = subjectKey,
            role = role,
        }
    end
    if type(event) ~= "table" or type(definition) ~= "table" then
        return nil, "invalid_social_event"
    end
    if definition.participants == "actor_and_target" then
        add(event.actorKey, event.targetKey, definition.role)
        add(event.targetKey, event.actorKey, definition.role)
    else
        add(event.actorKey, event.targetKey, definition.role)
    end
    local prepared = {}
    local persistence = {}
    for _, participant in ipairs(participants) do
        local evidenceID = "conduct:" .. event.id .. ":"
            .. participant.actorKey .. ":" .. participant.role
        local item, reason = H.PrepareEvidence(
            participant.actorKey,
            {
                id = evidenceID,
                eventID = event.id,
                eventType = event.type,
                actorKey = participant.actorKey,
                subjectKey = participant.subjectKey,
                createdAt = event.occurredAt,
                lastEvaluatedAt = event.occurredAt,
                effects = definition.effects,
                strength = 1,
                decayPerDay = definition.decayPerDay,
                permanent = definition.permanent == true,
                visibility = definition.visibility,
                shareable = definition.shareable == true,
                tags = definition.tags,
            }
        )
        if item then
            prepared[#prepared + 1] = item
            persistence[#persistence + 1] = persistenceOutcome(
                participant,
                evidenceID,
                "prepared",
                "prepared"
            )
        else
            local capacityStatus = CAPACITY_OUTCOMES[reason]
            if not capacityStatus then
                return nil, reason, persistence
            end
            -- Conduct persistence is intentionally best-effort for an
            -- otherwise valid social interaction. A bounded ledger refusing
            -- another row must not veto the relationship/reaction authority.
            persistence[#persistence + 1] = persistenceOutcome(
                participant,
                evidenceID,
                capacityStatus,
                reason
            )
        end
    end
    return prepared, nil, persistence
end

function Conduct.CommitPrepared(prepared)
    if not H.Authority() then return false, "not_authority" end
    for _, item in ipairs(prepared or {}) do
        local current, reason = Conduct.GetForEntity(item.entityKey)
        if not current then return false, reason end
        if not Types.AreEqual(current, item.before) then
            return false, "conduct_changed_during_event"
        end
    end
    local details = {}
    for _, item in ipairs(prepared or {}) do
        local ok, reason, conduct = H.Commit(item.owner, item.after)
        if not ok then return false, reason end
        details[#details + 1] = {
            entityKey = item.entityKey,
            evidenceID = item.evidenceID,
            evidence = H.Copy(item.evidence),
            conduct = conduct,
        }
    end
    return true, "applied", details
end

local function mapConductRippleEvent(eventType)
    local raw = string.lower(tostring(eventType or ""))
    if raw == "" then return nil end
    if string.find(raw, "heal", 1, true) or string.find(raw, "bandage", 1, true) or string.find(raw, "medic", 1, true) then
        return "medical_aid"
    end
    if string.find(raw, "rescue", 1, true) or string.find(raw, "save", 1, true) then
        return "saved"
    end
    if string.find(raw, "gift", 1, true) then
        return "gift_major"
    end
    if string.find(raw, "threat", 1, true) or string.find(raw, "assault", 1, true) then
        return "threat"
    end
    return nil
end

function Conduct.ApplySocialEvent(event, definition)
    local prepared, reason =
        Conduct.PrepareSocialEvent(event, definition)
    if not prepared then return false, reason end
    local ok, status, details = Conduct.CommitPrepared(prepared)
    if ok and type(event) == "table" then
        local rippleID = mapConductRippleEvent(event.type)
        local consequences = rippleID and PsychopatzCore and PsychopatzCore.SocialConsequences or nil
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        local actorKey = tostring(event.actorKey or "")
        local targetKey = tostring(event.targetKey or "")
        if consequences and type(consequences.ApplyAndRipple) == "function"
            and actors and type(actors.Get) == "function"
            and string.match(actorKey, "^player:") and targetKey ~= ""
        then
            local cleanTarget = string.gsub(targetKey, "^npc:", "")
            cleanTarget = string.gsub(cleanTarget, "^actor:", "")
            local targetActor = actors.Get(cleanTarget)
            if type(targetActor) == "table" then
                local nearbyIDs = nil
                local targetRec = PNC.Registry and type(PNC.Registry.Get) == "function"
                    and PNC.Registry.Get(cleanTarget) or nil
                if type(targetRec) == "table" and targetRec.x ~= nil and targetRec.y ~= nil
                    and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function"
                then
                    local near = PNC.SpatialIndex.QueryNPCs(tonumber(targetRec.x), tonumber(targetRec.y), 10) or {}
                    nearbyIDs = {}
                    for i = 1, math.min(8, #near) do
                        local nr = near[i]
                        if type(nr) == "table" and nr.alive ~= false and nr.id ~= nil
                            and tostring(nr.id) ~= cleanTarget
                        then
                            nearbyIDs[tostring(nr.id)] = true
                        end
                    end
                end
                local okRip, ripRes = pcall(consequences.ApplyAndRipple, targetActor, actorKey, rippleID, {
                    applyToTarget = false,
                    nowHours = tonumber(event.occurredAt) or 0,
                    nearbyActorIDs = nearbyIDs,
                })
                local wit = okRip and type(ripRes) == "table" and ripRes.witnessReaction or nil
                if type(wit) == "table" and type(wit.text) == "string" and wit.text ~= ""
                    and PNC.Registry and type(PNC.Registry.Get) == "function"
                then
                    local witRec = PNC.Registry.Get(wit.speakerActorID)
                    local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
                    if type(witRec) == "table" and witRec.alive ~= false and transport
                        and type(transport.Deliver) == "function"
                    then
                        local nowAt = PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
                        if PNC.SecondaryChannel and type(PNC.SecondaryChannel.RequestGaze) == "function"
                            and type(targetRec) == "table" and targetRec.x ~= nil and targetRec.y ~= nil
                        then
                            PNC.SecondaryChannel.RequestGaze(witRec, targetRec.x, targetRec.y, 3000, nowAt)
                        end
                        transport.Deliver(witRec, nowAt, {
                            eventType = "social_witness_interjection",
                            eventRef = "wit:" .. tostring(witRec.id) .. ":" .. tostring(rippleID) .. ":" .. tostring(math.floor(nowAt)),
                            act = wit.polarity == "positive" and "THANK" or "WARN",
                            domain = "social",
                            topic = "social_witness",
                            family = "social_witness_interjection",
                            text = wit.text,
                            priority = 56,
                            cooldownMs = 10000,
                            familyCooldownMs = 10000,
                            ttlMs = 7000,
                            presentationClass = "BARK",
                        })
                    end
                end
            end
        end
    end
    return ok, status, details
end
