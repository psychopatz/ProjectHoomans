-- Beat/behavior selection, street utterance resolution, mixin stages, and scene finalization.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Stages = {}

local FATAL_MIXIN_TYPES = {
    combat_alert = true,
    combat = true,
    death = true,
}

local FATAL_EVENT_TYPES = {
    ["shock.explosion"] = true,
    ["shock.gunshot"] = true,
    ["shock.ally_assaulted"] = true,
}

local function normalizeActMapping(rawAct)
    local act = string.upper(tostring(rawAct or "GREET"))
    if act == "ANTAGONIZE" or act == "INSULT" or act == "THREATEN" or act == "HOSTILE_REMARK" then
        return act, "HOSTILE_REMARK", act == "THREATEN" and "THREATEN" or "INSULT", "conflict"
    end
    if act == "DEFUSE" or act == "PACIFY" or act == "APOLOGIZE" then
        return act, "APOLOGIZE", "APOLOGIZE", "repair"
    end
    if act == "PRAISE" or act == "AGREE" then
        return act, "GREET", "GREET", "first_contact"
    end
    if act == "CRITICIZE" or act == "DISAGREE" then
        return act, "CRITICIZE", "HOSTILE_REMARK", "conflict"
    end
    return act, "GREET", "GREET", "first_contact"
end
Stages.normalizeActMapping = normalizeActMapping

local function compareStringID(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end
Stages.compareStringID = compareStringID

local function safeSort(list, cmp)
    if PNC and PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, cmp)
    end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then
        return pcUtil.sort(list, cmp)
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end
Stages.safeSort = safeSort

local function isFatalMixin(mixin)
    if type(mixin) ~= "table" then return false end
    local severity = string.lower(tostring(mixin.severity or ""))
    local band = tostring(mixin.band or "")
    local mtype = string.lower(tostring(mixin.mixinType or mixin.type or ""))
    local etype = tostring(mixin.eventType or "")
    return severity == "high"
        or severity == "critical"
        or band == "HARD_EMERGENCY"
        or FATAL_MIXIN_TYPES[mtype] == true
        or FATAL_EVENT_TYPES[etype] == true
end
Stages.isFatalMixin = isFatalMixin

function Stages.Create(Director, deps)
    local clamp = deps.clamp
    local pushStage = deps.pushStage
    local recordTelemetry = deps.recordTelemetry
    local getRecord = deps.getRecord

    local function resolveStreetUtterance(scene, act, speechAct, responderRec)
        local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
        local lowerAct = string.lower(tostring(act or "greet"))
        local rel = nil
        if PNC and PNC.Relationships and type(PNC.Relationships.Get) == "function" then
            rel = PNC.Relationships.Get(scene.responderId, scene.speakerId)
            if not rel and scene.speakerId ~= nil then
                local sid = tostring(scene.speakerId)
                local ref = PNC.EntityRef
                if ref and type(ref.ForActor) == "function" then
                    rel = PNC.Relationships.Get(scene.responderId, ref.ForActor(sid))
                end
                if not rel and ref and type(ref.ForNPC) == "function" then
                    rel = PNC.Relationships.Get(scene.responderId, ref.ForNPC(sid))
                end
            end
        end
        local personality = type(responderRec) == "table" and type(responderRec.social) == "table"
            and type(responderRec.social.personality) == "table" and responderRec.social.personality or nil
        local style = string.lower(tostring(
            (personality and (personality.socialStyle or personality.style))
            or (type(responderRec) == "table" and responderRec.socialStyle)
            or "neutral"
        ))
        local rawRelTier = string.lower(tostring((type(rel) == "table" and (rel.tier or rel.state)) or "stranger"))
        local REL_TIER_MAP = {
            friend = "friendly",
            close_friend = "trusted",
            confidant = "trusted",
            trusted_ally = "ally",
            enemy = "hostile",
            rival = "hostile",
            distrusted = "wary",
            neutral = "stranger",
        }
        local relTier = REL_TIER_MAP[rawRelTier] or rawRelTier
        local moodPrimary = string.lower(tostring(
            (type(responderRec) == "table" and type(responderRec.mood) == "table" and responderRec.mood.primary)
            or "calm"
        ))
        local ctx = {
            streetAct = act,
            role = lowerAct .. "_reply",
            beatRole = lowerAct .. "_reply",
            combatReactionRole = lowerAct .. "_reply",
            relationshipTier = relTier,
            socialStyle = style,
            speakerStyle = style,
            moodPrimary = moodPrimary,
            tension = scene.tension,
            firstContact = scene.firstContact == true,
        }
        if responderRec and Transport and type(Transport.ResolveLine) == "function" then
            local lineText = Transport.ResolveLine(responderRec, {
                poolID = "semantic.social.street",
                eventType = "street." .. lowerAct,
                eventID = tostring(scene.sceneId or "street") .. ":" .. tostring(scene.turnCount or 1),
                act = speechAct or act,
                topic = scene.topic or ("social." .. lowerAct),
                domain = "social",
                role = lowerAct .. "_reply",
                context = ctx,
            })
            if type(lineText) == "string" and lineText ~= "" then
                return lineText
            end
        end
        local catalog = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
        if catalog and type(catalog.Select) == "function" then
            local v = catalog.Select("semantic.social.street", ctx, tostring(scene.sceneId or "street"))
            if type(v) == "table" and type(v.fallback) == "string" and v.fallback ~= "" then
                return v.fallback
            end
        end
        return nil
    end

    local function selectBeatAndBehavior(scene, actInput, opts)
        opts = type(opts) == "table" and opts or {}
        local rawAct = actInput.act or scene.lastAct or "GREET"
        local act, intent, speechAct = normalizeActMapping(rawAct)

        local beatId = nil
        local behaviorId = nil
        if act == "ANTAGONIZE" or act == "INSULT" or act == "THREATEN" or act == "HOSTILE_REMARK" then
            beatId = "beat.argument_escalation"
            behaviorId = (tonumber(scene.tension) or 0) >= 55 and "behavior.retaliate_verbally" or "behavior.warn"
        elseif act == "DEFUSE" or act == "PACIFY" or act == "APOLOGIZE" then
            beatId = "beat.reconciliation"
            behaviorId = act == "DEFUSE" and "behavior.deescalate" or "behavior.reconcile"
        elseif act == "GREET" or act == "PRAISE" or act == "AGREE" then
            if scene.firstContact == true then
                beatId = "beat.suspicious_first_contact"
                behaviorId = "behavior.challenge"
            else
                behaviorId = "behavior.acknowledge_reply"
            end
        elseif act == "CRITICIZE" or act == "DISAGREE" then
            beatId = "beat.argument_escalation"
            behaviorId = "behavior.warn"
        end

        local responderRec = getRecord(scene.responderId)
        local canonicalText = resolveStreetUtterance(scene, act, actInput.speechAct or speechAct, responderRec)
        if type(opts.surfaceRephraser) == "function" then
            local rephrased = opts.surfaceRephraser({
                act = act,
                beatId = beatId,
                behaviorId = behaviorId,
                tension = scene.tension,
            })
            if type(rephrased) == "string" and rephrased ~= "" then
                canonicalText = rephrased
            end
        end

        return {
            act = act,
            intent = actInput.intent or intent,
            speechAct = actInput.speechAct or speechAct,
            beatId = beatId,
            behaviorId = behaviorId,
            utteranceText = canonicalText,
            directorIndexUsed = false,
            llmCalls = 0,
        }
    end

    local function runBodyAndMixinStages(scene, actInput, opts, at)
        local delta = Director.ACT_TENSION_DELTAS[string.upper(tostring(actInput.act or scene.lastAct or "GREET"))] or 0
        scene.tension = clamp(scene.tension + delta, 0, 100)
        scene.lastAct = string.upper(tostring(actInput.act or scene.lastAct or "GREET"))

        local decision = selectBeatAndBehavior(scene, actInput, opts)
        scene.beatId = decision.beatId
        scene.behaviorId = decision.behaviorId
        scene.lastUtterance = decision.utteranceText
        scene.utteranceText = decision.utteranceText
        scene.llmCalls = 0

        local jointLease = PNC and PNC.JointSceneLease
        if jointLease and type(jointLease.UpdateSpeaker) == "function" then
            jointLease.UpdateSpeaker(scene.leaseId, actInput.speakerId or scene.speakerId, actInput.responderId or scene.responderId, at)
        end

        pushStage(scene, "body")
        pushStage(scene, "local_or_global_mixin")

        while #scene.pendingMixins > 0 do
            local mixin = table.remove(scene.pendingMixins, 1)
            scene.mixinHistory[#scene.mixinHistory + 1] = mixin
            if isFatalMixin(mixin) then
                scene.aborted = true
                return false, "fatal_mixin:" .. tostring(mixin.eventType or mixin.mixinType or "emergency")
            end
            if #scene.mixinHistory <= Director.MAX_MIXINS_PER_BEAT then
                scene.tension = clamp(scene.tension + (tonumber(mixin.tensionDelta) or 5), 0, 100)
            end
        end

        if scene.tension >= Director.ABORT_TENSION_THRESHOLD then
            scene.aborted = true
            return false, "tension_threshold_exceeded"
        end

        return true, decision
    end

    local function finalizeScene(scene, reason, aborted, at)
        if not scene or scene.closed then return false end
        scene.closed = true
        scene.aborted = aborted == true or scene.aborted == true
        scene.closeReason = tostring(reason or (scene.aborted and "aborted" or "completed"))
        scene.closedAt = at

        if scene.stage ~= "transition_out" then
            pushStage(scene, "transition_out")
        end

        if not scene.aborted and PNC and PNC.SocialWitness and type(PNC.SocialWitness.PropagateHearsay) == "function" then
            local speakerRec = getRecord(scene.speakerId)
            if speakerRec and type(scene.participants) == "table" then
                for i = 1, #scene.participants do
                    local p = scene.participants[i]
                    local pid = type(p) == "table" and tostring(p.id or "") or tostring(p or "")
                    if pid ~= "" and pid ~= scene.speakerId then
                        local listenerRec = getRecord(p)
                        if listenerRec and listenerRec.id ~= scene.speakerId then
                            local res = PNC.SocialWitness.PropagateHearsay(speakerRec, listenerRec, {
                                at = at,
                            })
                            if res and res.propagated == true then
                                scene.hearsayCount = (tonumber(scene.hearsayCount) or 0) + 1
                                break
                            end
                        end
                    end
                end
            end
        end

        local jointLease = PNC and PNC.JointSceneLease
        if jointLease then
            if scene.aborted and type(jointLease.AbortLease) == "function" then
                jointLease.AbortLease(scene.leaseId, scene.closeReason, at)
            elseif type(jointLease.Release) == "function" then
                jointLease.Release(scene.leaseId, scene.closeReason, at)
            end
        end

        for i = 1, #(scene.participantIds or {}) do
            local pid = scene.participantIds[i]
            if Director.SceneByNPC[pid] == scene.sceneId then
                Director.SceneByNPC[pid] = nil
            end
            recordTelemetry(pid, {
                sceneId = scene.sceneId,
                leaseId = scene.leaseId,
                stage = "transition_out",
                beatId = scene.beatId,
                behaviorId = scene.behaviorId,
                tension = nil,
                lastAct = scene.lastAct,
                closed = true,
                aborted = scene.aborted,
                closeReason = scene.closeReason,
            })
        end

        scene.tension = nil
        Director.ActiveScenes[scene.sceneId] = nil
        return true
    end

    local function onShockingEvent(ev)
        if type(ev) ~= "table" then return end
        local ids = {}
        for id in pairs(Director.ActiveScenes) do
            ids[#ids + 1] = id
        end
        safeSort(ids, compareStringID)
        local ex = tonumber(ev.x)
        local ey = tonumber(ev.y)
        local ez = tonumber(ev.z) or 0
        local r = math.max(12, tonumber(ev.radius) or 18)
        local r2 = r * r

        for i = 1, #ids do
            local scene = Director.ActiveScenes[ids[i]]
            if scene and not scene.closed then
                local affected = false
                for p = 1, #scene.participantIds do
                    local pid = scene.participantIds[p]
                    if ev.targetId ~= nil and tostring(ev.targetId) == pid then
                        affected = true
                        break
                    end
                    local rec = getRecord(pid)
                    if rec and ex and ey and rec.x ~= nil and rec.y ~= nil
                        and math.abs((tonumber(rec.z) or 0) - ez) <= 1
                    then
                        local dx = tonumber(rec.x) - ex
                        local dy = tonumber(rec.y) - ey
                        if dx * dx + dy * dy <= r2 then
                            affected = true
                            break
                        end
                    end
                end
                if affected then
                    Director.InjectGlobalMixin(scene.sceneId, {
                        mixinType = "shocking_event",
                        eventType = ev.eventType,
                        severity = ev.severity,
                        band = ev.band,
                        sourceId = ev.sourceId,
                    }, ev.at)
                end
            end
        end
    end

    return {
        runBodyAndMixinStages = runBodyAndMixinStages,
        finalizeScene = finalizeScene,
        onShockingEvent = onShockingEvent,
    }
end

return Stages
