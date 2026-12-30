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

local Delivery = require "PNC/ConvoEngine/PNC_ConvoSessionService_Delivery"
local _delivery = Delivery.Create(Service)
local deliverLine = _delivery.deliverLine
local cleanupSession = _delivery.cleanupSession
local scheduleNextAutonomous = _delivery.scheduleNextAutonomous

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
        lexicon = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.SurfaceLexicon or nil,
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
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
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
