-- Server-authoritative Project Hoomans host for PsychopatzCore.ConvoEngine.ConvoSession.
-- Routes multi-actor ambient circles, event-triggered conversations (Helicopter, Discovery),
-- and special encounters (Looter Toll, Surrender Mercy) through ONE unified session & delivery pipe.
-- Kahlua2 / Lua 5.1 safe.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local ConvoSession = require "PsychopatzCore/ConvoEngine/ConvoSession"
local SessionMemory = require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local ResponsePlan = require "PNC/ConvoEngine/Dialogue/ResponsePlan"
local SceneStaging = require "PNC/ConvoEngine/Interaction/SceneStaging"

local Service = PNC.ConvoEngine.ConvoSessionService or {}
PNC.ConvoEngine.ConvoSessionService = Service

Service.VERSION = 1
Service.MAX_ACTIVE_SESSIONS = 12
Service.PLAYER_CHIME_IN_RADIUS = 6
Service.TURN_PACE_MIN_MS = 3200
Service.TURN_PACE_MAX_MS = 4800
Service.STEP_TAG = "convo_session_step"

Service._sessions = Service._sessions or {}
Service._sessionByActor = Service._sessionByActor or {}
Service._metrics = Service._metrics or {
    started = 0,
    completed = 0,
    pivoted = 0,
    playerTurns = 0,
}

local function nowMs(explicit)
    if tonumber(explicit) then return tonumber(explicit) end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        local ok, v = pcall(PNC.Core.Now)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimeInMillis) == "function" then
        return tonumber(getTimeInMillis()) or 0
    end
    return 0
end

local function worldAgeHours()
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            return tonumber(gt:getWorldAgeHours()) or 0
        end
    end
    return 0
end

local function getBeats()
    return PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
end

local function getTransport()
    return PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
end

local function getSceneLock()
    return PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SceneLock or nil
end

local function paceMsForText(text)
    local len = #(tostring(text or ""))
    local ms = 2200 + math.min(2600, len * 32)
    if ms < Service.TURN_PACE_MIN_MS then ms = Service.TURN_PACE_MIN_MS end
    if ms > Service.TURN_PACE_MAX_MS then ms = Service.TURN_PACE_MAX_MS end
    return ms
end

local function resolveRecord(actorID, session)
    if actorID == nil then return nil end
    local reg = PNC.Registry
    if reg and type(reg.Get) == "function" then
        local found = reg.Get(actorID)
        if found ~= nil then return found end
    end
    if type(session) == "table" and type(session.participants) == "table" then
        local p = session.participants[tostring(actorID)]
        if type(p) == "table" and type(p.actor) == "table" then
            return p.actor
        end
    end
    return nil
end

local function buildOfferResponsePlan(session, text, dialogueAct, offers)
    local offerIDs = {}
    if type(offers) == "table" then
        for i = 1, #offers do
            if offers[i] and offers[i].id then
                offerIDs[#offerIDs + 1] = offers[i].id
            end
        end
    end
    local response = {
        templateID = "story." .. tostring(session.storyID) .. "." .. tostring(session.nodeID),
        fallback = text,
        args = {},
    }
    local plan = ResponsePlan.Attach(response, dialogueAct or "INFORM", response.templateID)
    if type(plan) ~= "table" then
        plan = {
            dialogueAct = dialogueAct or "INFORM",
            sourcePoolID = response.templateID,
            turns = {
                {
                    id = "turn_1",
                    segments = {
                        {
                            kind = "translation",
                            templateID = response.templateID,
                            fallback = text,
                            args = {},
                        },
                    },
                    offers = {},
                },
            },
        }
    end
    plan.storyID = session.storyID
    plan.storyNodeID = session.nodeID
    plan.sessionID = session.id
    if type(offers) == "table" and #offers > 0 and type(plan.turns) == "table" and type(plan.turns[1]) == "table" then
        plan.turns[1].offers = offers
    end
    return plan, offerIDs
end

local function deliverLine(session, speakerID, targetID, text, offers, dialogueAct, roleTag, now)
    local fallbackPace = paceMsForText(text)
    local transport = getTransport()
    if not transport or type(transport.Deliver) ~= "function" then return 0, fallbackPace end
    local rec = resolveRecord(speakerID, session)
    if not rec or rec.alive == false then return 0, fallbackPace end
    local targetRec = targetID and resolveRecord(targetID, session) or nil

    local plan, offerIDs = buildOfferResponsePlan(session, text, dialogueAct, offers)
    local isUrgent = (session.mode == "encounter" or session.urgent == true)
    local lane = isUrgent and "scene" or "beat"
    local pace = paceMsForText(text)
    local lock = getSceneLock()
    if lane == "scene" and lock and type(lock.Acquire) == "function" then
        local lockIds = {}
        local seenLock = {}
        if speakerID ~= nil then
            lockIds[#lockIds + 1] = tostring(speakerID)
            seenLock[tostring(speakerID)] = true
        end
        for pid, pEntry in pairs(session.participants or {}) do
            if pEntry and pEntry.isPlayer ~= true and not seenLock[tostring(pid)] then
                lockIds[#lockIds + 1] = tostring(pid)
                seenLock[tostring(pid)] = true
            end
        end
        lock.Acquire(session.id, lockIds, {
            ttlMs = pace + 2500,
            now = now,
        })
    end
    if targetRec and SceneStaging and type(SceneStaging.StageTurn) == "function" then
        SceneStaging.StageTurn(rec, targetRec, pace + 600, now)
    end

    local ref = session.id .. ":" .. tostring(session.turnCount) .. ":" .. tostring(roleTag or "turn")
    local delivered = transport.Deliver(rec, now, {
        eventType = "convo_session_" .. tostring(roleTag or "turn"),
        eventRef = ref,
        speechEventID = ref,
        act = dialogueAct or "INFORM",
        topic = session.topic,
        text = text,
        poolID = "story." .. tostring(session.storyID) .. "." .. tostring(session.nodeID),
        threadID = session.id,
        sceneID = session.id,
        sceneKey = session.id,
        streamKey = "convo_session:" .. tostring(speakerID),
        lane = lane,
        urgent = isUrgent,
        interrupt = isUrgent,
        acousticClass = isUrgent and "shout" or nil,
        priority = lane == "scene" and 85 or 35,
        witnessRadius = lane == "scene" and 26 or 20,
        ttlMs = pace + 2500,
        offerIDs = #offerIDs > 0 and offerIDs or nil,
        presentationClass = (isUrgent or #offerIDs > 0) and "TACTICAL_PROMPT" or "BARK",
        context = {
            sessionID = session.id,
            storyID = session.storyID,
            storyNodeID = session.nodeID,
            beatRole = roleTag or "turn",
            topic = session.topic,
            urgent = isUrgent,
            offerIDs = #offerIDs > 0 and offerIDs or nil,
            responsePlan = plan,
        },
    })
    local beats = getBeats()
    if beats and type(beats.NotifyExternalSpeech) == "function" then
        beats.NotifyExternalSpeech(now, pace, rec.x, rec.y)
    end
    return tonumber(delivered) or 0, pace
end

local function recordSessionTopicMemory(session)
    if type(session) ~= "table" then return end
    local playerUUID = session.playerUUID
    if not playerUUID then
        for _, p in pairs(session.participants or {}) do
            if p and p.isPlayer == true and type(p.actor) == "table" then
                playerUUID = p.actor.characterUUID or p.actor.uuid
                if playerUUID then break end
            end
        end
    end
    if not playerUUID or tostring(playerUUID) == "" then return end
    local memory = PNC.Conversation and PNC.Conversation.Memory or nil
    local events = memory and memory.Events or nil
    if not events or type(events.RecordConversationTopics) ~= "function" then return end
    local mask = 0
    if type(events.ConversationTopicMaskForValues) == "function" then
        mask = tonumber(events.ConversationTopicMaskForValues({ session.topic, session.subject })) or 0
    elseif type(memory._registry) == "table" and type(memory._registry.conversationTopicByAlias) == "table" then
        local norm = events.Internal and events.Internal.NormalizeConversationTopicText
        local key = type(norm) == "function" and norm(session.topic) or string.lower(tostring(session.topic or ""))
        local entry = key and memory._registry.conversationTopicByAlias[key] or nil
        if type(entry) == "table" and tonumber(entry.mask) then mask = tonumber(entry.mask) end
    end
    if mask <= 0 then return end
    for pid, p in pairs(session.participants or {}) do
        if p and not p.isPlayer then
            local rec = resolveRecord(pid)
            if rec then
                pcall(events.RecordConversationTopics, rec, mask, tostring(playerUUID))
            end
        end
    end
end

local function cleanupSession(sessionID)
    local entry = Service._sessions[sessionID]
    if not entry then return end
    Service._sessions[sessionID] = nil
    recordSessionTopicMemory(entry.session)
    local lock = getSceneLock()
    for pid in pairs(entry.session.participants or {}) do
        if Service._sessionByActor[pid] == sessionID then
            Service._sessionByActor[pid] = nil
        end
        if lock and type(lock.Release) == "function" then
            lock.Release(pid, sessionID)
        end
    end
end

local function scheduleNextAutonomous(sessionID, delayMs, now)
    local beats = getBeats()
    if not beats or type(beats.SchedulePacedStep) ~= "function" then return false end
    local entry = Service._sessions[sessionID]
    if not entry or entry.session.status ~= "active" then return false end
    if entry.session.mode == "encounter" and entry.session.waitForActorID then
        return false
    end

    local stepKey = Service.STEP_TAG .. ":" .. sessionID
    entry.pendingStepKey = stepKey
    local anchorRec = resolveRecord(entry.session.working.lastSpeakerID or entry.session.initiatorID, entry.session)
    local partnerRec = nil
    for i = 1, #(entry.session.participantOrder or {}) do
        local pid = entry.session.participantOrder[i]
        if pid ~= (entry.session.working.lastSpeakerID or entry.session.initiatorID) then
            local cand = resolveRecord(pid, entry.session)
            if cand and cand.alive ~= false then partnerRec = cand; break end
        end
    end
    local stepLane = (entry.session.mode == "encounter" or entry.session.urgent == true) and "scene" or "beat"
    local isUrgentSession = (entry.session.mode == "encounter" or entry.session.urgent == true)
    beats.SchedulePacedStep({
        tag = Service.STEP_TAG,
        threadID = sessionID,
        sceneID = sessionID,
        lane = stepLane,
        allowInCombat = isUrgentSession,
        checkPairRange = not isUrgentSession,
        speaker = partnerRec or anchorRec,
        addressee = anchorRec,
        dueAt = now + (tonumber(delayMs) or Service.TURN_PACE_MIN_MS),
        ttlMs = 15000,
        payload = { sessionID = sessionID },
        deliver = function(stepEntry, _, stepNow)
            local sid = stepEntry and stepEntry.payload and stepEntry.payload.sessionID
            local active = sid and Service._sessions[sid] or nil
            if not active or active.session.status ~= "active" then
                cleanupSession(sid)
                return false
            end
            active.pendingStepKey = nil
            local step = active.session:SelectNextAutonomousTurn(tostring(stepNow))
            if not step or step.mode ~= "emit" then
                cleanupSession(sid)
                return false
            end
            local _, choicePace = deliverLine(
                active.session,
                step.actorID,
                step.responderID,
                step.choiceText,
                nil,
                type(step.offer) == "table" and step.offer.frame and step.offer.frame.intent or "CHAT",
                "choice",
                stepNow
            )
            if step.replyText and step.replyText ~= "" then
                local respRec = resolveRecord(step.responderID, active.session)
                local actRec = resolveRecord(step.actorID, active.session)
                beats.SchedulePacedStep({
                    tag = Service.STEP_TAG,
                    threadID = sid,
                    sceneID = sid,
                    lane = stepLane,
                    allowInCombat = isUrgentSession,
                    checkPairRange = not isUrgentSession,
                    speaker = respRec or actRec,
                    addressee = actRec,
                    dueAt = stepNow + choicePace,
                    ttlMs = 15000,
                    payload = {
                        sessionID = sid,
                        responderID = step.responderID,
                        actorID = step.actorID,
                        replyText = step.replyText,
                        offers = step.offers,
                        terminal = step.terminal == true,
                    },
                    deliver = function(replyEntry, _, replyNow)
                        local rp = replyEntry and replyEntry.payload or nil
                        local cur = rp and Service._sessions[rp.sessionID] or nil
                        if not cur then return false end
                        local _, replyPace = deliverLine(
                            cur.session,
                            rp.responderID,
                            rp.actorID,
                            rp.replyText,
                            rp.offers,
                            "REACT",
                            "reply",
                            replyNow
                        )
                        if rp.terminal or cur.session.status ~= "active" then
                            cleanupSession(rp.sessionID)
                        else
                            scheduleNextAutonomous(rp.sessionID, replyPace, replyNow)
                        end
                        return true
                    end,
                })
            elseif step.terminal or active.session.status ~= "active" then
                cleanupSession(sid)
            else
                scheduleNextAutonomous(sid, choicePace, stepNow)
            end
            return true
        end,
    })
    return true
end

local function buildParticipantEntry(rec)
    if type(rec) ~= "table" then return nil end
    local id = tostring(rec.id or "")
    if id == "" then return nil end
    local name = tostring(rec.name or rec.displayName or rec.fullName or id)
    local first = string.match(name, "^(%S+)") or name
    return {
        id = id,
        name = first,
        isPlayer = rec.isPlayer == true,
        actor = rec,
        disposition = type(rec.personality) == "table" and rec.personality or {},
        context = {
            actorRole = rec.role or rec.tacticalRole,
            actorStyle = rec.voiceStyle or rec.style,
        },
    }
end

local function memoryTypeForStory(storyID, effects, action)
    if action == "mend_estrangement" then return "reconciled_difference" end
    if action == "escalate_rivalry" then return "heated_argument" end
    if action == "share_gossip" then return "shared_road_news" end
    local app = type(effects) == "table" and (tonumber(effects.approval) or 0) or 0
    if app <= -3 then return "heated_argument" end
    local sid = tostring(storyID or "")
    if string.find(sid, "aftermath", 1, true) or string.find(sid, "triage", 1, true) then
        return "combat_debrief"
    elseif string.find(sid, "gossip", 1, true) or string.find(sid, "road_news", 1, true) then
        return "shared_road_news"
    elseif string.find(sid, "quiet_moment", 1, true) or string.find(sid, "bond_checkin", 1, true) then
        return "heartfelt_talk"
    end
    return "camp_chitchat"
end

local function entityKeyForParticipant(session, actorID)
    local pid = tostring(actorID or "")
    local p = session and session.participants and session.participants[pid] or nil
    if p and p.isPlayer == true then
        local uuid = (type(p.actor) == "table" and (p.actor.characterUUID or p.actor.uuid))
            or session.playerUUID or pid
        if string.sub(tostring(uuid), 1, 7) == "player:" then return tostring(uuid) end
        return "player:" .. tostring(uuid)
    end
    if string.sub(pid, 1, 4) == "npc:" then return pid end
    return "npc:" .. pid
end

local function commitSessionEffects(session, responderID, actorID, effects, resolved)
    local relSvc = PNC.Relationships
    if not relSvc or type(relSvc.ApplyEventMutation) ~= "function" then return false end
    if type(effects) ~= "table" then return false end
    local app = tonumber(effects.approval) or 0
    local tru = tonumber(effects.trust) or 0
    local resp = tonumber(effects.respect) or 0
    local fam = math.max(1, tonumber(effects.familiarity) or 1)
    local mor = tonumber(effects.morale) or 0
    local netApp = app + (tru ~= 0 and math.floor(tru * 0.6 + (tru > 0 and 0.5 or -0.5)) or 0)
    local netResp = resp + (tru ~= 0 and math.floor(tru * 0.4 + (tru > 0 and 0.5 or -0.5)) or 0)
    if netApp == 0 and netResp == 0 and fam == 0 then return false end

    local at = worldAgeHours()
    local memType = memoryTypeForStory(session.storyID, effects, resolved and resolved.action)
    local rKey = entityKeyForParticipant(session, responderID)
    local aKey = entityKeyForParticipant(session, actorID)
    local function applyOne(observerID, targetKey, suffix)
        local pObj = session.participants and session.participants[tostring(observerID)] or nil
        if not pObj or pObj.isPlayer == true then return end
        local evID = "convo_circle:" .. tostring(session.id) .. ":" .. tostring(session.turnCount) .. ":" .. suffix
        pcall(relSvc.ApplyEventMutation, tostring(observerID), targetKey, {
            eventID = evID,
            sourceSystem = "convo_session",
            interactionType = memType,
            worldAgeHours = at,
            familiarityDelta = math.min(4, fam),
            moraleDelta = math.max(-4, math.min(4, mor)),
            memory = {
                id = "memory:" .. evID,
                type = memType,
                aboutKey = targetKey,
                createdAt = at,
                lastEvaluatedAt = at,
                approvalEffect = math.max(-8, math.min(8, netApp)),
                respectEffect = math.max(-6, math.min(6, netResp)),
                strength = 1,
                decayPerDay = 0.08,
                permanent = false,
                retentionClass = "MEDIUM",
                shareable = true,
                knowledgeSource = "experienced",
                tags = { convo_circle = true, story = tostring(session.storyID) },
            },
        })
    end
    applyOne(responderID, aKey, "r")
    applyOne(actorID, rKey, "a")
    return true
end

function Service.StartSession(spec)
    spec = type(spec) == "table" and spec or {}
    local activeCount = 0
    for _ in pairs(Service._sessions) do activeCount = activeCount + 1 end
    if activeCount >= Service.MAX_ACTIVE_SESSIONS then
        return false, "convo_session_limit"
    end

    local participants = {}
    for i = 1, #(spec.participants or {}) do
        local p = spec.participants[i]
        if type(p) == "table" then
            if p.actor ~= nil or p.disposition ~= nil then
                participants[#participants + 1] = p
            else
                local built = buildParticipantEntry(p)
                if built then participants[#participants + 1] = built end
            end
        end
    end
    if #participants < 1 then return false, "participants_required" end

    local mergedHooks = {}
    if type(spec.hooks) == "table" then
        for hk, hv in pairs(spec.hooks) do mergedHooks[hk] = hv end
    end
    if type(mergedHooks.onEffects) ~= "function" then
        mergedHooks.onEffects = function(sess, respID, actID, eff, res)
            commitSessionEffects(sess, respID, actID, eff, res)
        end
    end
    if type(mergedHooks.onAction) ~= "function" then
        mergedHooks.onAction = function(sess, actionID, respID, actID, res)
            local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.DialogueStories or nil
            if Stories and type(Stories.ExecuteAction) == "function" then
                local tKey = entityKeyForParticipant(sess, actID)
                return Stories.ExecuteAction(actionID, tostring(respID), tKey, sess.context, {
                    storyID = sess.storyID,
                    worldAgeHours = worldAgeHours(),
                    autonomous = sess.mode == "ambient_circle",
                })
            end
            return false
        end
    end

    local now = nowMs(spec.now)
    local session, reason = ConvoSession.Open({
        id = spec.id,
        storyID = spec.storyID,
        mode = spec.mode or "ambient_circle",
        initiatorID = spec.initiatorID or participants[1].id,
        waitForActorID = spec.waitForActorID,
        timeoutMs = spec.timeoutMs,
        maxTurns = spec.maxTurns,
        topic = spec.topic,
        subject = spec.subject,
        location = spec.location,
        context = spec.context,
        tokens = spec.tokens,
        participants = participants,
        hooks = mergedHooks,
        lexicon = PNC.ConvoEngine and PNC.ConvoEngine.Lexicon or nil,
        tokenFormatter = PNC.ConvoEngine and PNC.ConvoEngine.TokenFormatter or nil,
        nowHours = worldAgeHours(),
    })
    if not session then return false, reason end
    session.urgent = spec.urgent == true

    local openTurn, openReason = session:OpenTurn()
    if not openTurn then
        session:Close("open_failed")
        return false, openReason or "open_failed"
    end

    Service._sessions[session.id] = {
        session = session,
        openedAt = now,
        pendingStepKey = nil,
    }
    Service._metrics.started = (Service._metrics.started or 0) + 1
    for pid in pairs(session.participants) do
        Service._sessionByActor[pid] = session.id
    end

    local targetID = participants[2] and participants[2].id or nil
    local _, openPace = deliverLine(
        session,
        openTurn.speakerID,
        targetID,
        openTurn.text,
        openTurn.offers,
        "INFORM",
        "open",
        now
    )
    if openTurn.terminal or session.status ~= "active" then
        cleanupSession(session.id)
    elseif session.mode == "ambient_circle" then
        scheduleNextAutonomous(session.id, openPace, now)
    end
    return true, session.id, session
end

function Service.StartCircle(spec)
    spec = type(spec) == "table" and spec or {}
    spec.mode = "ambient_circle"
    return Service.StartSession(spec)
end

function Service.StartEncounter(spec)
    spec = type(spec) == "table" and spec or {}
    spec.mode = "encounter"
    spec.urgent = true
    return Service.StartSession(spec)
end

function Service.SubmitPlayerInput(sessionID, playerID, choiceIDOrIR, opts)
    local sid = sessionID or (playerID and Service._sessionByActor[tostring(playerID)])
    local entry = sid and Service._sessions[sid] or nil
    if not entry or entry.session.status ~= "active" then
        return nil, "session_not_found"
    end
    -- Cancel any pending autonomous NPC turn so the player takes the floor seamlessly.
    local beats = getBeats()
    if entry.pendingStepKey and beats and type(beats.CancelPendingByTag) == "function" then
        beats.CancelPendingByTag(Service.STEP_TAG, entry.pendingStepKey)
        entry.pendingStepKey = nil
    end

    local now = nowMs(opts and opts.now)
    if opts and opts.playerUUID then
        entry.session.playerUUID = tostring(opts.playerUUID)
    end
    local step, reason = entry.session:SubmitChoice(tostring(playerID), choiceIDOrIR, opts)
    if not step then return nil, reason end

    if step.mode == "emit" and step.replyText and step.replyText ~= "" then
        local _, replyPace = deliverLine(
            entry.session,
            step.responderID,
            tostring(playerID),
            step.replyText,
            step.offers,
            "REACT",
            "reply",
            now
        )
        if step.terminal or entry.session.status ~= "active" then
            cleanupSession(sid)
        elseif entry.session.mode == "ambient_circle" then
            scheduleNextAutonomous(sid, replyPace, now)
        end
    elseif step.mode == "clarify" and step.text then
        deliverLine(
            entry.session,
            entry.session.working.lastSpeakerID or entry.session.initiatorID,
            tostring(playerID),
            step.text,
            step.offers,
            "CLARIFY",
            "clarify",
            now
        )
    elseif step.mode == "pivot" and step.pivotKind == "abandon" then
        cleanupSession(sid)
    end
    return step
end

function Service.GetSession(sessionID)
    local entry = sessionID and Service._sessions[sessionID] or nil
    return entry and entry.session or nil
end

function Service.GetSessionForActor(actorID)
    local sid = actorID and Service._sessionByActor[tostring(actorID)] or nil
    return sid and Service.GetSession(sid) or nil
end

function Service.CloseSession(sessionID, reason)
    local entry = sessionID and Service._sessions[sessionID] or nil
    if not entry then return false end
    entry.session:Close(reason or "explicit_close")
    cleanupSession(sessionID)
    return true
end

function Service.HasRecentlyDiscussed(actorID, topic, maxAgeHours)
    return SessionMemory.HasRecentlyDiscussed(actorID, topic, worldAgeHours(), maxAgeHours)
end

function Service.ActiveCount()
    local n = 0
    for _ in pairs(Service._sessions) do n = n + 1 end
    return n
end

function Service.Snapshot()
    local active = {}
    for sid, entry in pairs(Service._sessions) do
        local s = entry.session
        active[#active + 1] = {
            id = sid,
            storyID = s.storyID,
            nodeID = s.nodeID,
            topic = s.topic,
            mode = s.mode,
            turnCount = s.turnCount,
            participants = #(s.participantOrder or {}),
        }
    end
    return {
        schemaVersion = Service.VERSION,
        activeCount = #active,
        active = active,
        metrics = {
            started = Service._metrics.started or 0,
            completed = Service._metrics.completed or 0,
            pivoted = Service._metrics.pivoted or 0,
            playerTurns = Service._metrics.playerTurns or 0,
        },
    }
end

function Service.OnWorldKnowledgeFact(spec)
    spec = type(spec) == "table" and spec or {}
    local reg = PNC.Registry
    local all = reg and type(reg.GetAll) == "function" and reg.GetAll() or nil
    if type(all) ~= "table" then return false, "registry_unavailable" end
    local x, y = tonumber(spec.x), tonumber(spec.y)
    local rSq = (tonumber(spec.radius) or 18) ^ 2
    local nearby = {}
    for _, rec in pairs(all) do
        if type(rec) == "table" and rec.alive ~= false and rec.x and rec.y then
            if not x or not y or ((rec.x - x) ^ 2 + (rec.y - y) ^ 2) <= rSq then
                nearby[#nearby + 1] = rec
                if #nearby >= 4 then break end
            end
        end
    end
    if #nearby < 2 then return false, "scene_fact_no_local_pair" end
    return Service.StartCircle({
        storyID = spec.storyID or "convo.gossip.world",
        topic = spec.topic or spec.kind or "world_gossip",
        subject = spec.kind or "WORLD_EVENT",
        maxTurns = 4,
        participants = nearby,
        location = spec.location or nearby[1].roomName or nearby[1].zoneName or "nearby",
        tokens = {
            ["scene.location"] = spec.location or nearby[1].roomName or nearby[1].zoneName or "nearby",
        },
        now = spec.now,
    })
end

function Service.OnHordeTransition(record, spec)
    spec = type(spec) == "table" and spec or {}
    if type(record) ~= "table" or record.alive == false then return false, "actor_unavailable" end
    if tostring(spec.phase or "") ~= "cleared" then
        return false, "horde_start_handled_by_callouts"
    end
    local reg = PNC.Registry
    local all = reg and type(reg.GetAll) == "function" and reg.GetAll() or nil
    local nearby = { record }
    if type(all) == "table" and record.x and record.y then
        for _, rec in pairs(all) do
            if type(rec) == "table" and rec ~= record and rec.alive ~= false and rec.x and rec.y then
                local dx, dy = rec.x - record.x, rec.y - record.y
                if (dx * dx + dy * dy) <= 196 then
                    nearby[#nearby + 1] = rec
                    if #nearby >= 4 then break end
                end
            end
        end
    end
    if #nearby < 2 then return false, "no_local_teammate" end
    return Service.StartCircle({
        storyID = "combat.aftermath.debrief_exchange",
        topic = "post_combat_relief",
        subject = "COMBAT_AFTERMATH",
        maxTurns = 4,
        participants = nearby,
        location = record.roomName or record.zoneName or "nearby",
        tokens = { ["scene.location"] = record.roomName or record.zoneName or "nearby" },
        now = spec.now,
    })
end

function Service.ResetForTests()
    Service._sessions = {}
    Service._sessionByActor = {}
    Service._metrics = { started = 0, completed = 0, pivoted = 0, playerTurns = 0 }
    SessionMemory.ResetAll()
end

return Service
