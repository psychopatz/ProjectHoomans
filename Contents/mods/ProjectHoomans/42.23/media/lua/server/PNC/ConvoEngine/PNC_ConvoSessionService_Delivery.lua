-- Turn pacing, speech delivery, scene locking, and autonomous turn scheduling for ConvoSessionService.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local ResponsePlan = require "PNC/ConvoEngine/Dialogue/ResponsePlan"
local SceneStaging = require "PNC/ConvoEngine/Interaction/SceneStaging"
local SessionMemory = require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"

local Delivery = {}

local function getBeats()
    return PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
end

local function getTransport()
    return PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
end

local function getSceneLock()
    return PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SceneLock or nil
end

function Delivery.Create(Service)
    local function paceMsForText(text)
        local len = #(tostring(text or ""))
        local ms = 2200 + math.min(2600, len * 32)
        if ms < Service.TURN_PACE_MIN_MS then ms = Service.TURN_PACE_MIN_MS end
        if ms > Service.TURN_PACE_MAX_MS then ms = Service.TURN_PACE_MAX_MS end
        return ms
    end

    local function resolveRecord(actorID, session)
        if actorID == nil then return nil end
        local reg = PNC and PNC.Registry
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
        -- Always record NPC<->NPC and NPC<->Player discussed topics in SessionMemory
        -- so ambient circles (e.g. convo.camp_rest_break) cannot loop back-to-back.
        local wh = 0
        if type(getGameTime) == "function" then
            local gt = getGameTime()
            if gt and type(gt.getWorldAgeHours) == "function" then
                wh = tonumber(gt:getWorldAgeHours()) or 0
            end
        end
        if SessionMemory and type(SessionMemory.RecordEpisode) == "function"
            and type(session.topic) == "string" and session.topic ~= ""
        then
            for pid, p in pairs(session.participants or {}) do
                if p and not p.isPlayer then
                    SessionMemory.RecordEpisode(tostring(pid), {
                        storyID = session.storyID,
                        topic = session.topic,
                        outcome = "completed",
                        atHours = wh,
                    })
                end
            end
        end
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
        local memory = PNC and PNC.Conversation and PNC.Conversation.Memory or nil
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

    return {
        deliverLine = deliverLine,
        cleanupSession = cleanupSession,
        scheduleNextAutonomous = scheduleNextAutonomous,
    }
end

return Delivery
