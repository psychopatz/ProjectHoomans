-- Extensible beat hook registry and threaded NPC conversation runner.
-- Transient beats only: never acts as an interactive scene engine or transcript store.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticBeatContext"
require "PNC/ConvoEngine/PNC_SemanticAudienceContext"
require "PNC/ConvoEngine/PNC_ConversationDirector"
local Transport = require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"
local SpeechPerf = require "PNC/ConvoEngine/PNC_SemanticSpeechPerformance"

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

Beats.VERSION = 2
Beats.PendingTurns = Beats.PendingTurns or {}
Beats.PendingCount = tonumber(Beats.PendingCount) or #Beats.PendingTurns
Beats.NextDueAt = Beats.NextDueAt
Beats.NextEnvCheckAt = tonumber(Beats.NextEnvCheckAt) or 0
Beats.NextFloorAt = tonumber(Beats.NextFloorAt) or 0
Beats.FloorByBubble = Beats.FloorByBubble or {}
Beats.FLOOR_GAP_MS = 1650
Beats.URGENT_PRIORITY = 60
Beats.LastWeather = Beats.LastWeather
Beats._seq = tonumber(Beats._seq) or 0
Beats.ActiveThreads = Beats.ActiveThreads or {}

local MAX_Q, MAX_THREADS, MAX_BUBBLES = 32, 16, 16
local BUBBLE_TILE_SIZE = 24
local MAX_TURN_PAIR_DIST_SQ = 12 * 12
local SHOCK_PAUSE_MS = 2200
local hooks, hookCooldowns, threadOrder, floorBubbleOrder = {}, {}, {}, {}

local function safeSort(list, cmp)
    if PNC.Core and type(PNC.Core.Sort) == "function" then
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

local function compareHookID(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

local function compareHookPriority(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function livePresenceValue()
    return tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
end

local function isActorAvailable(actor, registeredAtStart, reg)
    if type(actor) ~= "table" or actor.id == nil then return false, nil end
    local latest = (reg and type(reg.Get) == "function") and reg.Get(actor.id) or nil
    if registeredAtStart == true and latest == nil then
        return false, nil
    end
    local rec = latest or actor
    if rec.alive == false or rec.departed == true or rec.removed == true then
        return false, nil
    end
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= livePresenceValue() then
        return false, nil
    end
    return true, rec
end

local function syncMeta()
    local list, minDue = Beats.PendingTurns, nil
    for i = 1, #list do
        local d = tonumber(list[i].dueAt)
        if d and (minDue == nil or d < minDue) then minDue = d end
    end
    Beats.PendingCount, Beats.NextDueAt = #list, minDue
end

local function removeOrder(id)
    for i = #threadOrder, 1, -1 do
        if threadOrder[i] == id then
            table.remove(threadOrder, i)
            return
        end
    end
end

local function purgeTurnsForThread(tid)
    local list, rem, removed = Beats.PendingTurns, {}, 0
    for i = 1, #list do
        if list[i].threadID == tid then
            removed = removed + 1
        else
            rem[#rem + 1] = list[i]
        end
    end
    Beats.PendingTurns = rem
    return removed
end

local function registerThread(tid, now, expiresAt, participants, meta)
    meta = type(meta) == "table" and meta or {}
    if not Beats.ActiveThreads[tid] then
        while #threadOrder >= MAX_THREADS do
            local oldest = table.remove(threadOrder, 1)
            Beats.ActiveThreads[oldest] = nil
            purgeTurnsForThread(oldest)
        end
        threadOrder[#threadOrder + 1] = tid
    end
    Beats.ActiveThreads[tid] = {
        threadID = tid,
        createdAt = now,
        expiresAt = expiresAt,
        participants = participants,
        status = "active",
        bubbleKey = meta.bubbleKey or "global",
        groupKey = meta.groupKey,
        topic = meta.topic,
        family = meta.family,
        steps = meta.steps or {},
        stepIndex = tonumber(meta.stepIndex) or 1,
        resolveNextTurn = type(meta.resolveNextTurn) == "function" and meta.resolveNextTurn or nil,
        pauseCount = 0,
        ctx = meta.ctx,
        lastSpeaker = meta.lastSpeaker,
    }
end

local function pruneCompletedThreads(now)
    local hasPending = {}
    for i = 1, #Beats.PendingTurns do
        hasPending[Beats.PendingTurns[i].threadID] = true
    end
    for i = #threadOrder, 1, -1 do
        local tid = threadOrder[i]
        local t = Beats.ActiveThreads[tid]
        if not t or (now >= (t.expiresAt or math.huge)) or not hasPending[tid] then
            Beats.ActiveThreads[tid] = nil
            table.remove(threadOrder, i)
        end
    end
end

function Beats.RegisterHook(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.evaluate) ~= "function" then return false end
    local sub = {}
    for _, ev in ipairs(type(spec.eventTypes) == "table" and spec.eventTypes or { "*" }) do
        sub[tostring(ev)] = true
    end
    hooks[id] = {
        id = id,
        eventTypes = sub,
        priority = tonumber(spec.priority) or 50,
        cooldownMs = math.max(0, tonumber(spec.cooldownMs) or 0),
        evaluate = spec.evaluate,
    }
    return true
end

function Beats.UnregisterHook(id)
    id = tostring(id or "")
    if not hooks[id] then return false end
    hooks[id], hookCooldowns[id] = nil, nil
    return true
end

function Beats.ListHooks()
    local out = {}
    for id in pairs(hooks) do out[#out + 1] = id end
    safeSort(out, compareHookID)
    return out
end

function Beats.GetHookAuditEntries(at)
    local now = nowMs(at)
    local out = {}
    for id, h in pairs(hooks) do
        local untilAt = tonumber(hookCooldowns[id]) or 0
        out[#out + 1] = {
            id = id,
            priority = h.priority,
            cooldownMs = h.cooldownMs,
            cooldownRemainingMs = math.max(0, untilAt - now),
        }
    end
    safeSort(out, compareHookPriority)
    return out
end

local function turnTokens(turn, ctx)
    local sp, addr = turn.speaker, turn.addressee or turn.speaker
    local S = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts or nil
    local toks
    if turn.desc ~= nil and S and type(S.BuildRichSpeechTokens) == "function" then
        toks = S.BuildRichSpeechTokens(sp, addr, turn.desc, ctx and ctx.now or 0, nil, { skipLocation = true })
    else
        local addrName = Transport.FirstTokenName(addr and (addr.name or addr.fullName)) or "friend"
        toks = { ["listener.name"] = addrName }
    end
    if type(ctx and ctx.tokens) == "table" then
        for k, v in pairs(ctx.tokens) do toks[k] = v end
    end
    if type(turn.tokens) == "table" then
        for k, v in pairs(turn.tokens) do toks[k] = v end
    end
    return toks
end

local function deliverTurn(t, tid, now, ctx)
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    if type(t) ~= "table" or type(t.speaker) ~= "table" then
        if audit then
            Beats.AuditLog("turn_drop", {
                "threadID=" .. tostring(tid or ""),
                "reason=invalid_turn_or_speaker",
            })
        end
        return false
    end
    local okSpeaker, sp = isActorAvailable(t.speaker, false, nil)
    if not okSpeaker then
        if audit then
            Beats.AuditLog("turn_drop", {
                "threadID=" .. tostring(tid or ""),
                "speaker=" .. tostring(t.speaker.id or ""),
                "alive=" .. tostring(t.speaker.alive),
                "presence=" .. tostring(t.speaker.presenceState or "nil"),
                "reason=speaker_unavailable",
            })
        end
        return false
    end
    local ev = t.eventType or "social_beat"
    local act = t.act or "REACT"
    local domain = t.domain or t.topic or "social"
    local topic = t.topic or domain
    local channel = t.channel or domain
    local ref = t.eventRef or tid
    local lineText, res = Transport.ResolveLine(sp, {
        eventType = ev,
        eventID = ref,
        act = act,
        topic = topic,
        domain = domain,
        poolID = t.poolID,
        role = t.role,
        templateID = t.templateID,
        fallback = t.fallback,
        realizationID = t.realizationID,
        addressee = t.addressee,
        addresseeName = t.addresseeName,
        tokens = turnTokens(t, ctx),
        context = t.context,
        inCombat = t.inCombat == true,
    })
    if not lineText then
        if audit then
            Beats.AuditLog("turn_drop", {
                "threadID=" .. tostring(tid or ""),
                "speaker=" .. tostring(sp.id or ""),
                "eventType=" .. tostring(ev),
                "poolID=" .. tostring(t.poolID or "nil"),
                "role=" .. tostring(t.role or "nil"),
                "act=" .. tostring(act),
                "reason=resolve_line_nil",
            })
        end
        return false
    end
    if SpeechPerf then
        local cue = nil
        if t.anim ~= nil or t.voice ~= nil or t.barkId ~= nil then
            cue = {
                anim = t.anim,
                animDurationMs = t.animDurationMs,
                voice = t.voice,
                barkId = t.barkId,
                allowInCombat = t.allowInCombat == true,
            }
        elseif type(SpeechPerf.ResolveCue) == "function" then
            cue = SpeechPerf.ResolveCue({
                poolID = t.poolID,
                role = t.role,
                act = act,
                eventType = ev,
            })
        end
        if cue then
            local addr = type(t.addressee) == "table" and t.addressee or nil
            SpeechPerf.Perform(sp, {
                anim = cue.anim,
                animDurationMs = cue.animDurationMs,
                voice = cue.voice,
                barkId = cue.barkId or t.barkId,
                faceX = addr and tonumber(addr.x) or nil,
                faceY = addr and tonumber(addr.y) or nil,
                allowInCombat = cue.allowInCombat == true,
                reason = tostring(t.role or ev or "beat_turn"),
            }, now)
        end
    elseif t.barkId and PNC.SecondaryChannel and PNC.SecondaryChannel.RequestBark then
        PNC.SecondaryChannel.RequestBark(sp, t.barkId, now)
    end
    local lane = (t.lane == "scene") and "scene" or "beat"
    local deliveredCtx = {}
    if type(t.context) == "table" then
        for k, v in pairs(t.context) do deliveredCtx[k] = v end
    end
    deliveredCtx.eventType = ev
    deliveredCtx.eventRef = ref
    deliveredCtx.threadID = tid
    deliveredCtx.lane = lane
    deliveredCtx.domain = domain
    deliveredCtx.topic = topic
    if deliveredCtx.transient == nil then deliveredCtx.transient = (lane ~= "scene") end

    local sent = Transport.Deliver(sp, now, {
        eventType = ev,
        speechEventID = t.realizationID or (res and res.realizationID) or ("semantic.beat." .. tostring(t.role or "line")),
        realizationID = t.realizationID or (res and res.realizationID),
        responsePlanID = t.responsePlanID,
        poolID = t.poolID,
        flowID = t.flowID,
        act = act,
        domain = domain,
        topic = topic,
        channel = channel,
        lane = lane,
        family = t.family or "semantic_beat",
        threadID = tid,
        sceneID = t.sceneID,
        sceneKey = t.sceneKey,
        addressee = t.addressee,
        target = t.target,
        priority = tonumber(t.priority) or 30,
        priorityHoldMs = tonumber(t.priorityHoldMs) or 500,
        holdMs = tonumber(t.holdMs) or 1800,
        ttlMs = t.ttlMs,
        cooldownMs = tonumber(t.cooldownMs) or 1500,
        familyCooldownMs = tonumber(t.familyCooldownMs) or 1500,
        clientCooldowns = t.clientCooldowns,
        interrupt = t.interrupt == true,
        tts = t.tts ~= false,
        streamKey = t.streamKey or ("beat:" .. tostring(sp.id)),
        eventRef = ref,
        text = lineText,
        presentationClass = t.presentationClass or (res and res.presentationClass) or "BARK",
        offerIDs = t.offerIDs,
        factRefs = t.factRefs,
        observerOnly = t.observerOnly,
        recipientKind = t.recipientKind,
        semanticEventFacts = t.semanticEventFacts,
        meaningful = t.meaningful == true,
        context = deliveredCtx,
    })
    local okSent = (sent == true) or ((tonumber(sent) or 0) > 0)
    if audit then
        Beats.AuditLog(okSent and "turn_delivered" or "turn_drop", {
            "threadID=" .. tostring(tid or ""),
            "speaker=" .. tostring(sp.id or ""),
            "eventType=" .. tostring(ev),
            "poolID=" .. tostring(t.poolID or "nil"),
            "role=" .. tostring(t.role or "nil"),
            "sent=" .. tostring(tonumber(sent) or 0),
            okSent and ("line=" .. tostring(string.sub(tostring(lineText), 1, 80))) or "reason=transport_sent_zero",
        })
    end
    if okSent and type(t.onDelivered) == "function" then
        pcall(t.onDelivered, t, tid, now, ctx)
    end
    return okSent, lineText
end

function Beats.ResolveBubbleKey(x, y, explicitKey)
    if explicitKey ~= nil and tostring(explicitKey) ~= "" then
        return tostring(explicitKey)
    end
    local nx, ny = tonumber(x), tonumber(y)
    if nx ~= nil and ny ~= nil and nx == nx and ny == ny then
        return "b:" .. tostring(math.floor(nx / BUBBLE_TILE_SIZE))
            .. ":" .. tostring(math.floor(ny / BUBBLE_TILE_SIZE))
    end
    return "global"
end

local function setBubbleFloor(bubbleKey, untilAt)
    local key = tostring(bubbleKey or "global")
    if Beats.FloorByBubble[key] == nil then
        while #floorBubbleOrder >= MAX_BUBBLES do
            local oldest = table.remove(floorBubbleOrder, 1)
            Beats.FloorByBubble[oldest] = nil
        end
        floorBubbleOrder[#floorBubbleOrder + 1] = key
    end
    Beats.FloorByBubble[key] = untilAt
    if key == "global" or untilAt > (tonumber(Beats.NextFloorAt) or 0) then
        Beats.NextFloorAt = untilAt
    end
end

local function getBubbleFloor(bubbleKey)
    local key = tostring(bubbleKey or "global")
    if key == "global" then
        return math.max(tonumber(Beats.FloorByBubble[key]) or 0, tonumber(Beats.NextFloorAt) or 0)
    end
    return tonumber(Beats.FloorByBubble[key]) or 0
end

local function computeTurnPaceMs(lineText, holdMs)
    local len = #(tostring(lineText or ""))
    local readHold = 1200 + len * 22
    if readHold < 1600 then readHold = 1600 end
    if readHold > 3600 then readHold = 3600 end
    local explicitHold = tonumber(holdMs)
    if explicitHold and explicitHold > readHold then
        readHold = math.min(3600, explicitHold)
    end
    return readHold + 450
end

local function isInActiveCombat(rec)
    if type(rec) ~= "table" then return false end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    if rt and (rt.target ~= nil or rt.attackAction ~= nil) then
        return true
    end
    return false
end

local function areSpeakersWithinAcousticPairRange(speaker, addressee)
    if type(speaker) ~= "table" or type(addressee) ~= "table" then return true end
    if addressee.isPlayer == true then return true end
    local sx, sy, sz = tonumber(speaker.x), tonumber(speaker.y), tonumber(speaker.z)
    local ax, ay, az = tonumber(addressee.x), tonumber(addressee.y), tonumber(addressee.z)
    if not sx or not sy or not ax or not ay then return true end
    if sz and az and math.abs(sz - az) >= 1 then return false end
    local dx, dy = sx - ax, sy - ay
    return (dx * dx + dy * dy) <= MAX_TURN_PAIR_DIST_SQ
end

local function enqueueSinglePendingTurn(tid, turn, dueAt, family, ctx, reg, hasRegGet)
    while #Beats.PendingTurns >= MAX_Q do table.remove(Beats.PendingTurns, 1) end
    local expAt = dueAt + (tonumber(turn.ttlMs) or 10000)
    Beats.PendingTurns[#Beats.PendingTurns + 1] = {
        turn = turn,
        threadID = tid,
        family = family or turn.family,
        allowInCombat = turn.allowInCombat == true,
        dueAt = dueAt,
        expiresAt = expAt,
        speakerRegistered = hasRegGet and reg.Get(turn.speaker.id) ~= nil or false,
        addresseeRegistered = (type(turn.addressee) == "table" and turn.addressee.id ~= nil and hasRegGet)
            and (reg.Get(turn.addressee.id) ~= nil) or false,
        ctx = ctx,
    }
    return expAt
end

local function scheduleNextThreadStep(tid, now, prevLineText)
    local thread = Beats.ActiveThreads[tid]
    if not thread or thread.status ~= "active" then return false end
    local steps = thread.steps
    local idx = tonumber(thread.stepIndex) or 1
    local nextTurn = nil
    if type(steps) == "table" and idx <= #steps then
        nextTurn = steps[idx]
        thread.stepIndex = idx + 1
    elseif type(thread.resolveNextTurn) == "function" then
        nextTurn = thread.resolveNextTurn(thread, now, prevLineText)
        if type(nextTurn) ~= "table" then
            thread.resolveNextTurn = nil
            return false
        end
        thread.stepIndex = idx + 1
    else
        return false
    end
    if type(nextTurn) ~= "table" or type(nextTurn.speaker) ~= "table" or nextTurn.speaker.id == nil then
        return scheduleNextThreadStep(tid, now, prevLineText)
    end
    local paceMs
    local explicitDelay = tonumber(nextTurn.delayMs)
    if explicitDelay ~= nil then
        local prevDelay = tonumber(thread.lastDelayMs) or 0
        paceMs = math.max(450, explicitDelay - prevDelay)
        thread.lastDelayMs = explicitDelay
    else
        paceMs = computeTurnPaceMs(prevLineText, nextTurn.holdMs)
    end
    local dueAt = now + paceMs
    local bKey = thread.bubbleKey or Beats.ResolveBubbleKey(nextTurn.speaker.x, nextTurn.speaker.y, nil)
    -- Reserve the bubble floor through this continuation so unrelated threads
    -- in the same bubble wait, without stalling this thread's own turn cadence.
    local floorEnd = dueAt + Beats.FLOOR_GAP_MS
    if floorEnd > getBubbleFloor(bKey) then
        setBubbleFloor(bKey, floorEnd)
    end
    local reg = PNC.Registry
    local hasRegGet = reg and type(reg.Get) == "function"
    local expAt = enqueueSinglePendingTurn(tid, nextTurn, dueAt, thread.family, thread.ctx, reg, hasRegGet)
    if expAt > (tonumber(thread.expiresAt) or 0) then
        thread.expiresAt = expAt
    end
    thread.nextTurnAt = dueAt
    return true
end

function Beats.NotifyExternalSpeech(now, holdMs, x, y, bubbleKey)
    now = nowMs(now)
    local gap = math.max(900, math.min(2400, tonumber(holdMs) or 1500))
    local untilAt = now + gap
    local key = Beats.ResolveBubbleKey(x, y, bubbleKey)
    local cur = getBubbleFloor(key)
    if untilAt > cur then
        setBubbleFloor(key, untilAt)
    end
    return getBubbleFloor(key)
end

local function getSandboxTuning()
    local dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if dir and type(dir.GetSandboxTuning) == "function" then
        return dir.GetSandboxTuning()
    end
    return nil
end

function Beats.ReserveSpeechFloor(desiredAt, priority, holdMs, interrupt, bubbleKey)
    local desired = tonumber(desiredAt) or nowMs(nil)
    local pri = tonumber(priority) or 30
    local tuning = getSandboxTuning()
    local baseFloorGap = (tuning and tonumber(tuning.floorGapMs)) or Beats.FLOOR_GAP_MS
    local gap = math.max(baseFloorGap, math.min(2400, tonumber(holdMs) or 1800))
    local key = tostring(bubbleKey or "global")
    local floorAt = getBubbleFloor(key)
    if interrupt == true or pri >= Beats.URGENT_PRIORITY then
        local untilAt = desired + math.max(900, math.min(2000, tonumber(holdMs) or 1400))
        if untilAt > floorAt then setBubbleFloor(key, untilAt) end
        return desired, 0
    end
    local slot = desired >= floorAt and desired or floorAt
    setBubbleFloor(key, slot + gap)
    return slot, slot - desired
end

function Beats.StartThread(plan, now, ctx)
    if type(plan) ~= "table" then return nil, false, "invalid_plan" end
    now = nowMs(now)
    Beats._seq = Beats._seq + 1
    local tid = tostring(plan.threadID or ("beat:" .. tostring(plan.eventRef or Beats._seq)))
    local reg = PNC.Registry
    local hasRegGet = reg and type(reg.Get) == "function"
    local participants = {}
    local maxExpires = now + (tonumber(plan.ttlMs) or 14000)
    local openingDelay = (type(plan.opening) == "table" and tonumber(plan.opening.delayMs) or 0)
    if openingDelay < 0 then openingDelay = 0 end
    local ok = false
    local openingLineText = nil
    local anchorTime = now + openingDelay

    local openingSpeaker = type(plan.opening) == "table" and plan.opening.speaker or nil
    local bubbleKey = Beats.ResolveBubbleKey(
        openingSpeaker and openingSpeaker.x,
        openingSpeaker and openingSpeaker.y,
        plan.bubbleKey or (type(plan.opening) == "table" and plan.opening.bubbleKey)
    )

    -- Collect valid follow-up reply steps for dynamic turn-by-turn pacing
    local validReplies = {}
    for _, r in ipairs(type(plan.replies) == "table" and plan.replies or {}) do
        if type(r) == "table" and type(r.speaker) == "table" and r.speaker.id ~= nil then
            validReplies[#validReplies + 1] = r
            participants[tostring(r.speaker.id)] = r.speaker
            if type(r.addressee) == "table" and r.addressee.id ~= nil then
                participants[tostring(r.addressee.id)] = r.addressee
            end
        end
    end

    local openingDeferred = false
    if type(plan.opening) == "table" then
        if type(plan.opening.speaker) == "table" and plan.opening.speaker.id ~= nil then
            participants[tostring(plan.opening.speaker.id)] = plan.opening.speaker
        end
        if type(plan.opening.addressee) == "table" and plan.opening.addressee.id ~= nil then
            participants[tostring(plan.opening.addressee.id)] = plan.opening.addressee
        end
        local prevBubbleFloor = getBubbleFloor(bubbleKey)
        local prevGlobalFloor = Beats.NextFloorAt
        local slot, deferredMs = Beats.ReserveSpeechFloor(
            anchorTime,
            plan.opening.priority,
            plan.opening.holdMs or 1800,
            plan.opening.interrupt == true,
            bubbleKey
        )
        anchorTime = slot
        if deferredMs > 0 and type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true then
            Beats.AuditLog("floor_deferred", {
                "threadID=" .. tid,
                "bubble=" .. bubbleKey,
                "speaker=" .. tostring(plan.opening.speaker and plan.opening.speaker.id or ""),
                "deferredMs=" .. tostring(math.floor(deferredMs)),
            })
        end
        if slot > now and type(plan.opening.speaker) == "table" and plan.opening.speaker.id ~= nil then
            local expAt = enqueueSinglePendingTurn(tid, plan.opening, slot, plan.family, ctx, reg, hasRegGet)
            if expAt > maxExpires then maxExpires = expAt end
            openingDeferred = true
            ok = true
        else
            ok, openingLineText = deliverTurn(plan.opening, tid, now, ctx)
            if not ok then
                -- Zero burn-on-drop: roll back floor reservation and do not
                -- enqueue dependent replies when the opening never delivered.
                Beats.FloorByBubble[bubbleKey] = prevBubbleFloor
                Beats.NextFloorAt = prevGlobalFloor
                syncMeta()
                return nil, false, "opening_not_delivered"
            end
        end
    end

    local hasFollowUps = (#validReplies > 0) or (type(plan.resolveNextTurn) == "function")
    local deliveredOrQueued = (ok == true) or hasFollowUps
    if not deliveredOrQueued then
        syncMeta()
        return nil, false, "no_valid_turns"
    end

    if openingDeferred or hasFollowUps then
        local topic = plan.topic or (type(plan.opening) == "table" and plan.opening.topic) or nil
        local groupKey = plan.groupKey or (type(ctx) == "table" and ctx.groupKey) or nil
        registerThread(tid, now, maxExpires, participants, {
            bubbleKey = bubbleKey,
            groupKey = groupKey,
            topic = topic,
            family = plan.family or (type(plan.opening) == "table" and plan.opening.family),
            steps = validReplies,
            stepIndex = 1,
            resolveNextTurn = plan.resolveNextTurn,
            ctx = ctx,
            lastSpeaker = openingSpeaker,
        })
        -- If opening was delivered immediately (or replies-only plan), schedule Turn 2 now;
        -- if opening was deferred, Turn 2 will be scheduled dynamically once Turn 1 delivers.
        if not openingDeferred and hasFollowUps then
            if not scheduleNextThreadStep(tid, now, openingLineText) then
                Beats.ActiveThreads[tid] = nil
                removeOrder(tid)
            end
        end
    end

    syncMeta()
    return tid, true, nil
end

function Beats.CancelThread(threadID, opts)
    local tid = tostring(threadID or "")
    if tid == "" then return 0 end
    local removed = purgeTurnsForThread(tid)
    local active = Beats.ActiveThreads[tid]
    local hadThread = active ~= nil
    local hasRemainingSteps = active and type(active.steps) == "table"
        and (tonumber(active.stepIndex) or 1) <= #active.steps
    if removed > 0 or hasRemainingSteps or (type(opts) == "table" and opts.abortedTurn == true) then
        local topic = (type(opts) == "table" and opts.topic) or (active and active.topic) or nil
        local speakerID = (type(opts) == "table" and opts.speakerID)
            or (active and active.lastSpeaker and active.lastSpeaker.id) or nil
        if not topic and string.sub(tid, 1, 7) == "banter:" then
            local bTopic, bSpk = string.match(tid, "^banter:([^:]+):(.+)$")
            topic = topic or bTopic
            speakerID = speakerID or bSpk
        end
        local groupKey = (type(opts) == "table" and opts.groupKey)
            or (active and active.groupKey)
            or (active and active.bubbleKey)
            or nil
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if topic and groupKey and Dir and type(Dir.RecordInterruption) == "function" then
            Dir.RecordInterruption(groupKey, {
                topic = topic,
                speakerID = speakerID,
                reason = (type(opts) == "table" and opts.reason) or "cancelled",
            }, nowMs(type(opts) == "table" and opts.at or nil))
        end
    end
    Beats.ActiveThreads[tid] = nil
    removeOrder(tid)
    syncMeta()
    return (removed > 0 or hadThread) and math.max(removed, 1) or 0
end

local function isActorAffectedByShock(actor, ev, ex, ey, ez, r2)
    if type(actor) ~= "table" then return false end
    if ev.targetId ~= nil and tostring(ev.targetId) == tostring(actor.id) then
        return true
    end
    if ex and ey and actor.x ~= nil and actor.y ~= nil
        and math.abs((tonumber(actor.z) or 0) - ez) <= 1
    then
        local dx = tonumber(actor.x) - ex
        local dy = tonumber(actor.y) - ey
        if dx * dx + dy * dy <= r2 then
            return true
        end
    end
    return false
end

function Beats.HandleShockingEvent(ev, at)
    if type(ev) ~= "table" or (#threadOrder == 0 and #Beats.PendingTurns == 0) then return 0 end
    local now = nowMs(at or ev.at)
    local sev = string.lower(tostring(ev.severity or ""))
    local isFatal = ev.fatal == true or sev == "high" or sev == "critical"
    local ex, ey, ez = tonumber(ev.x), tonumber(ev.y), tonumber(ev.z) or 0
    local radius = math.max(12, tonumber(ev.radius) or 18)
    local r2 = radius * radius
    local affectedCount = 0

    for i = #threadOrder, 1, -1 do
        local tid = threadOrder[i]
        local thread = Beats.ActiveThreads[tid]
        if thread and thread.status == "active" then
            local affected = false
            local affectedSpeaker = nil
            for _, actor in pairs(type(thread.participants) == "table" and thread.participants or {}) do
                if isActorAffectedByShock(actor, ev, ex, ey, ez, r2) then
                    affected = true
                    affectedSpeaker = actor
                    break
                end
            end
            if affected then
                affectedCount = affectedCount + 1
                if isFatal then
                    Beats.CancelThread(tid, { reason = "fatal_shock", at = now })
                elseif (tonumber(thread.pauseCount) or 0) < 1 then
                    thread.pauseCount = (tonumber(thread.pauseCount) or 0) + 1
                    thread.expiresAt = (tonumber(thread.expiresAt) or now) + SHOCK_PAUSE_MS
                    thread.nextTurnAt = math.max(tonumber(thread.nextTurnAt) or now, now) + SHOCK_PAUSE_MS
                    for p = 1, #Beats.PendingTurns do
                        local pt = Beats.PendingTurns[p]
                        if pt.threadID == tid then
                            pt.dueAt = math.max(pt.dueAt, now) + SHOCK_PAUSE_MS
                            pt.expiresAt = (tonumber(pt.expiresAt) or pt.dueAt) + SHOCK_PAUSE_MS
                        end
                    end
                    local sc = PNC.SecondaryChannel
                    if sc and affectedSpeaker then
                        if ex and ey and type(sc.RequestGaze) == "function" then
                            sc.RequestGaze(affectedSpeaker, ex, ey, SHOCK_PAUSE_MS, now)
                        end
                        if type(sc.RequestBark) == "function" then
                            sc.RequestBark(affectedSpeaker, "bark.whisper_check", now)
                        end
                    end
                    syncMeta()
                end
            end
        end
    end

    -- Also cover standalone SchedulePacedStep entries (e.g., SceneAdopters steps)
    -- that live in Beats.PendingTurns without an entry in Beats.ActiveThreads.
    if #Beats.PendingTurns > 0 then
        local rem, mutated = {}, false
        for p = 1, #Beats.PendingTurns do
            local pt = Beats.PendingTurns[p]
            local isStandalone = (pt.threadID == nil or Beats.ActiveThreads[pt.threadID] == nil)
            local allowCombat = pt.allowInCombat == true or (type(pt.turn) == "table" and pt.turn.inCombat == true)
            if isStandalone and not allowCombat then
                local sp = pt.speaker or (type(pt.turn) == "table" and pt.turn.speaker or nil)
                local addr = pt.addressee or (type(pt.turn) == "table" and pt.turn.addressee or nil)
                local hitActor = nil
                if isActorAffectedByShock(sp, ev, ex, ey, ez, r2) then
                    hitActor = sp
                elseif isActorAffectedByShock(addr, ev, ex, ey, ez, r2) then
                    hitActor = addr
                end
                if hitActor then
                    affectedCount = affectedCount + 1
                    if isFatal then
                        mutated = true
                    else
                        if (tonumber(pt.pauseCount) or 0) < 1 then
                            pt.pauseCount = 1
                            pt.dueAt = math.max(tonumber(pt.dueAt) or now, now) + SHOCK_PAUSE_MS
                            pt.expiresAt = (tonumber(pt.expiresAt) or pt.dueAt) + SHOCK_PAUSE_MS
                            mutated = true
                            local sc = PNC.SecondaryChannel
                            if sc and hitActor then
                                if ex and ey and type(sc.RequestGaze) == "function" then
                                    sc.RequestGaze(hitActor, ex, ey, SHOCK_PAUSE_MS, now)
                                end
                                if type(sc.RequestBark) == "function" then
                                    sc.RequestBark(hitActor, "bark.whisper_check", now)
                                end
                            end
                        end
                        rem[#rem + 1] = pt
                    end
                else
                    rem[#rem + 1] = pt
                end
            else
                rem[#rem + 1] = pt
            end
        end
        if mutated then
            Beats.PendingTurns = rem
            syncMeta()
        end
    end
    return affectedCount
end

function Beats.OnActorUnavailable(actorID)
    local id = tostring(actorID or "")
    if id == "" then return 0 end
    local list, rem, removed = Beats.PendingTurns, {}, 0
    for i = 1, #list do
        local e = list[i]
        local spId = e.turn and e.turn.speaker and e.turn.speaker.id
        local adId = e.turn and e.turn.addressee and e.turn.addressee.id
        if tostring(spId or "") == id or tostring(adId or "") == id then
            removed = removed + 1
        else
            rem[#rem + 1] = e
        end
    end
    Beats.PendingTurns = rem
    pruneCompletedThreads(nowMs(nil))
    syncMeta()
    return removed
end

function Beats.HandoffToScene(threadID, spec)
    local tid = tostring(threadID or "")
    if tid == "" then return nil, "thread_id_required" end
    spec = type(spec) == "table" and spec or {}

    local thread = Beats.ActiveThreads[tid]
    local cancelled = Beats.CancelThread(tid)

    local runtime = spec.runtime or (PNC.ConvoEngine and PNC.ConvoEngine.InteractionSceneRuntime)
    if type(runtime) ~= "table" or type(runtime.Open) ~= "function" then
        return nil, "scene_runtime_unavailable"
    end

    local participants = spec.participants
    if type(participants) ~= "table" and thread and type(thread.participants) == "table" then
        participants = {}
        for pid, actor in pairs(thread.participants) do
            participants[#participants + 1] = { id = pid, actor = actor, kind = "npc" }
        end
    end

    local requestedID = spec.sceneID or spec.id
    if requestedID ~= nil and tostring(requestedID) == tid then
        requestedID = "scene:handoff:" .. tid
    end

    local openSpec = {}
    for k, v in pairs(spec) do
        if k ~= "runtime" and k ~= "sceneID" then
            openSpec[k] = v
        end
    end
    openSpec.id = requestedID
    openSpec.participants = participants

    local scene, sceneIDOrErr
    if type(runtime.scheduler) == "table" then
        scene, sceneIDOrErr = runtime:Open(openSpec)
    else
        scene, sceneIDOrErr = runtime.Open(openSpec)
    end
    if not scene then
        return nil, sceneIDOrErr
    end
    return scene, scene.id, {
        threadID = tid,
        sceneID = scene.id,
        cancelledTurns = cancelled,
    }
end

function Beats.GetThreadSnapshot()
    local active = {}
    for i = 1, #threadOrder do
        local tid = threadOrder[i]
        local t = Beats.ActiveThreads[tid]
        if t then
            active[#active + 1] = {
                threadID = tid,
                createdAt = t.createdAt,
                expiresAt = t.expiresAt,
                status = t.status,
            }
        end
    end
    return {
        pendingCount = #Beats.PendingTurns,
        activeThreadCount = #active,
        threads = active,
    }
end

function Beats.Emit(eventName, payload, now)
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    eventName = tostring(eventName or "")
    if eventName == "" then return false, "invalid_event" end
    now, payload = nowMs(now), type(payload) == "table" and payload or {}
    if audit and type(Beats.RecordFunnel) == "function" then
        Beats.RecordFunnel("signals", 1)
    end
    local tuning = getSandboxTuning()
    local ambientOff = tuning and tuning.ambientEnabled == false
    local cdScale = (tuning and tonumber(tuning.cooldownScale)) or 1.0
    local m = {}
    local cdBlocked = audit and {} or nil
    local silenced = false
    for _, h in pairs(hooks) do
        if h.eventTypes[eventName] or h.eventTypes["*"] then
            if ambientOff and (tonumber(h.priority) or 50) < Beats.URGENT_PRIORITY and payload.forceProbe ~= true then
                silenced = true
            else
                local untilAt = tonumber(hookCooldowns[h.id]) or 0
                if now >= untilAt then
                    m[#m + 1] = h
                elseif cdBlocked then
                    cdBlocked[#cdBlocked + 1] = tostring(h.id) .. ":" .. tostring(math.floor(untilAt - now)) .. "ms"
                end
            end
        end
    end
    if #m == 0 then
        local reason = silenced and "AMBIENT_SILENCED" or ((cdBlocked and #cdBlocked > 0) and "COOLDOWN_HOOK" or "no_matching_hook")
        if audit then
            if type(Beats.RecordDrop) == "function" then
                Beats.RecordDrop(reason)
            end
            Beats.AuditLog("emit_rejected", {
                "eventName=" .. eventName,
                "reason=" .. reason,
                "cooldownBlocked=" .. (cdBlocked and #cdBlocked > 0 and table.concat(cdBlocked, ",") or "none"),
                "anchor=" .. tostring(payload.anchor and payload.anchor.id or payload.speaker and payload.speaker.id or "nil"),
                "partner=" .. tostring(payload.partner and payload.partner.id or payload.addressee and payload.addressee.id or "nil"),
            })
        end
        return false, reason
    end
    safeSort(m, compareHookPriority)
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    local ctx = BC and BC.Build and BC.Build(payload.anchor or payload.speaker, payload.partner or payload.addressee, {
        now = now,
        inCombat = payload.inCombat == true,
        partnerKey = payload.partnerKey,
        addresseeIsPlayer = payload.addresseeIsPlayer == true,
        earnedDelta = payload.earnedDelta,
    }) or { now = now, actor = {}, partner = {}, relationship = {}, env = payload.env or {}, tokens = {} }
    local lastFailReason = nil
    for i = 1, #m do
        local h = m[i]
        local ok, plan = pcall(h.evaluate, eventName, payload, ctx)
        if ok and type(plan) == "table" and (plan.opening or plan.replies) then
            local tid, deliveredOrQueued, failReason = Beats.StartThread(plan, now, ctx)
            if deliveredOrQueued == true and tid ~= nil then
                local effCd = h.cooldownMs
                if effCd > 0 and (tonumber(h.priority) or 50) < Beats.URGENT_PRIORITY then
                    effCd = math.floor(effCd * cdScale)
                end
                hookCooldowns[h.id] = now + effCd
                if audit then
                    Beats.AuditLog("emit_selected", {
                        "eventName=" .. eventName,
                        "hook=" .. tostring(h.id),
                        "threadID=" .. tostring(tid),
                        "openingDelivered=true",
                        "replyCount=" .. tostring(type(plan.replies) == "table" and #plan.replies or 0),
                        "cooldownMs=" .. tostring(h.cooldownMs),
                    })
                end
                return true, tid
            else
                lastFailReason = failReason or "not_delivered"
                if audit then
                    Beats.AuditLog("emit_dropped_no_cooldown", {
                        "eventName=" .. eventName,
                        "hook=" .. tostring(h.id),
                        "reason=" .. tostring(lastFailReason),
                    })
                end
            end
        elseif audit then
            Beats.AuditLog("emit_hook_skip", {
                "eventName=" .. eventName,
                "hook=" .. tostring(h.id),
                "ok=" .. tostring(ok == true),
                "detail=" .. tostring(ok and "returned_nil_plan" or plan),
            })
        end
    end
    if audit then
        Beats.AuditLog("emit_rejected", {
            "eventName=" .. eventName,
            "reason=" .. tostring(lastFailReason or "no_beat_selected"),
            "matchedHooks=" .. tostring(#m),
        })
    end
    return false, lastFailReason or "no_beat_selected"
end

function Beats.SchedulePacedStep(spec)
    if type(spec) ~= "table" then return nil, false, "invalid_spec" end
    local now = nowMs(spec.now)
    local dueAt = tonumber(spec.dueAt) or (now + (tonumber(spec.delayMs) or 650))
    local expiresAt = tonumber(spec.expiresAt) or (dueAt + (tonumber(spec.ttlMs) or 10000))
    local tid = tostring(spec.threadID or spec.sceneID or ("paced:" .. tostring(Beats._seq + 1)))
    local reg = PNC.Registry
    local hasRegGet = reg and type(reg.Get) == "function"
    local sp = type(spec.speaker) == "table" and spec.speaker or nil
    local addr = type(spec.addressee) == "table" and spec.addressee or nil
    while #Beats.PendingTurns >= MAX_Q do table.remove(Beats.PendingTurns, 1) end
    Beats.PendingTurns[#Beats.PendingTurns + 1] = {
        tag = tostring(spec.tag or "paced"),
        lane = spec.lane == "scene" and "scene" or "beat",
        threadID = tid,
        family = spec.family,
        dueAt = dueAt,
        expiresAt = expiresAt,
        allowInCombat = spec.allowInCombat == true,
        checkPairRange = spec.checkPairRange ~= false and spec.allowInCombat ~= true,
        speaker = sp,
        addressee = addr,
        speakerRegistered = (sp and sp.id ~= nil and hasRegGet) and (reg.Get(sp.id) ~= nil) or false,
        addresseeRegistered = (addr and addr.id ~= nil and hasRegGet) and (reg.Get(addr.id) ~= nil) or false,
        deliver = type(spec.deliver) == "function" and spec.deliver or nil,
        payload = spec.payload,
        turn = spec.turn or {
            speaker = sp,
            addressee = addr,
            inCombat = spec.allowInCombat == true,
        },
        ctx = spec.ctx,
    }
    syncMeta()
    return tid, true, nil
end

function Beats.CountPendingByTag(tag)
    tag = tostring(tag or "")
    local count, minDue = 0, nil
    for i = 1, #Beats.PendingTurns do
        local e = Beats.PendingTurns[i]
        if tag == "" or e.tag == tag then
            count = count + 1
            local d = tonumber(e.dueAt)
            if d and (minDue == nil or d < minDue) then minDue = d end
        end
    end
    return count, minDue
end

function Beats.CancelPendingByTag(tag, threadID)
    tag = tostring(tag or "")
    local tid = threadID ~= nil and tostring(threadID) or nil
    local list, rem, cancelled = Beats.PendingTurns, {}, 0
    for i = 1, #list do
        local e = list[i]
        local tagMatch = (tag == "" or e.tag == tag)
        local tidMatch = (tid == nil or tostring(e.threadID or "") == tid
            or (type(e.payload) == "table" and tostring(e.payload.eventRef or "") == tid))
        if tagMatch and tidMatch then
            cancelled = cancelled + 1
        else
            rem[#rem + 1] = e
        end
    end
    Beats.PendingTurns = rem
    syncMeta()
    return cancelled
end

function Beats.PumpByTag(tag, now)
    now = nowMs(now)
    tag = tostring(tag or "")
    if (tonumber(Beats.PendingCount) or 0) <= 0 then return 0 end
    local reg, rem, fired = PNC.Registry, {}, 0
    local queue = Beats.PendingTurns
    Beats.PendingTurns = {}
    for i = 1, #queue do
        local e = queue[i]
        if tag ~= "" and e.tag ~= tag then
            rem[#rem + 1] = e
        elseif now < e.dueAt then
            rem[#rem + 1] = e
        elseif now < (e.expiresAt or math.huge) then
            local sp = e.speaker or (e.turn and e.turn.speaker)
            local spOk, resolvedSp = true, sp
            if type(sp) == "table" and sp.id ~= nil then
                spOk, resolvedSp = isActorAvailable(sp, e.speakerRegistered, reg)
            end
            if spOk and type(e.deliver) == "function" then
                if e.deliver(e, resolvedSp, now) ~= false then
                    fired = fired + 1
                end
            end
        end
    end
    for j = 1, #Beats.PendingTurns do
        rem[#rem + 1] = Beats.PendingTurns[j]
    end
    Beats.PendingTurns = rem
    syncMeta()
    return fired
end

function Beats.Pump(now)
    now = nowMs(now)
    if SpeechPerf and type(SpeechPerf.Pump) == "function" and SpeechPerf.ActiveCount() > 0 then
        SpeechPerf.Pump(now)
    end
    local fired = 0
    if (tonumber(Beats.PendingCount) or 0) > 0 then
        local reg, rem, toSchedule = PNC.Registry, {}, {}
        local pending = Beats.PendingTurns
        Beats.PendingTurns = {}
        local abortedThreads = {}
        for i = 1, #pending do
            local e = pending[i]
            local thread = Beats.ActiveThreads[e.threadID]
            local threadActive = (not abortedThreads[e.threadID])
                and ((thread == nil)
                    or (thread.status == "active" and now < (thread.expiresAt or math.huge)))
            local sp = e.speaker or (e.turn and e.turn.speaker)
            local spOk, resolvedSpeaker = true, sp
            if type(sp) == "table" and sp.id ~= nil then
                spOk, resolvedSpeaker = isActorAvailable(sp, e.speakerRegistered, reg)
            end
            local rawAddr = e.addressee or (e.turn and e.turn.addressee)
            local addrOk, resolvedAddressee = true, rawAddr
            if type(rawAddr) == "table"
                and (not e.turn or e.turn.addresseeIsPlayer ~= true)
                and rawAddr.isPlayer ~= true
                and rawAddr.id ~= nil
            then
                addrOk, resolvedAddressee = isActorAvailable(rawAddr, e.addresseeRegistered, reg)
            end
            if threadActive and spOk and addrOk and now < (e.expiresAt or math.huge) then
                if now < e.dueAt then
                    rem[#rem + 1] = e
                else
                    local allowCombat = e.allowInCombat == true
                        or (e.turn and (e.turn.allowInCombat == true or e.turn.inCombat == true))
                    -- Live safety & acoustic proximity re-check before firing Turn N+1
                    if not allowCombat and isInActiveCombat(resolvedSpeaker) then
                        abortedThreads[e.threadID] = "combat_abort"
                    elseif e.checkPairRange ~= false and not allowCombat
                        and not areSpeakersWithinAcousticPairRange(resolvedSpeaker, resolvedAddressee)
                    then
                        abortedThreads[e.threadID] = "separated"
                    elseif type(e.deliver) == "function" then
                        if e.deliver(e, resolvedSpeaker, now) ~= false then
                            fired = fired + 1
                        end
                    else
                        e.turn.speaker = resolvedSpeaker
                        if resolvedAddressee ~= nil then e.turn.addressee = resolvedAddressee end
                        local okDel, lineText = deliverTurn(e.turn, e.threadID, now, e.ctx)
                        if okDel then
                            fired = fired + 1
                            local bKey = (thread and thread.bubbleKey)
                                or Beats.ResolveBubbleKey(resolvedSpeaker.x, resolvedSpeaker.y, e.turn.bubbleKey)
                            setBubbleFloor(bKey, now + math.max(Beats.FLOOR_GAP_MS, math.min(2400, tonumber(e.turn.holdMs) or 1800)))
                            if thread then
                                thread.lastSpeaker = resolvedSpeaker
                                toSchedule[#toSchedule + 1] = { tid = e.threadID, lineText = lineText }
                            end
                        end
                    end
                end
            end
        end
        for j = 1, #Beats.PendingTurns do
            rem[#rem + 1] = Beats.PendingTurns[j]
        end
        Beats.PendingTurns = rem
        for tid, reason in pairs(abortedThreads) do
            Beats.CancelThread(tid, { reason = reason, at = now, abortedTurn = true })
        end
        for i = 1, #toSchedule do
            scheduleNextThreadStep(toSchedule[i].tid, now, toSchedule[i].lineText)
        end
        if fired == 0 and #Beats.PendingTurns == 0 and (tonumber(Beats.NextFloorAt) or 0) > now then
            Beats.NextFloorAt = now
        end
        pruneCompletedThreads(now)
        syncMeta()
    elseif #threadOrder > 0 then
        pruneCompletedThreads(now)
    end
    if Beats.TickFinalKillResolutions then
        Beats.TickFinalKillResolutions(now)
    end
    if Beats.CheckEnvironment and now >= (tonumber(Beats.NextEnvCheckAt) or 0) then
        Beats.CheckEnvironment(now)
    end
    return fired
end

function Beats.ResetRuntime()
    Beats.PendingTurns, Beats.PendingCount, Beats.NextDueAt = {}, 0, nil
    Beats.NextEnvCheckAt, Beats.NextFloorAt, Beats.LastWeather, hookCooldowns = 0, 0, nil, {}
    Beats.FloorByBubble, floorBubbleOrder = {}, {}
    Beats.ActiveThreads, threadOrder = {}, {}
    Transport.ResetRuntime()
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if BC and type(BC.ResetRuntime) == "function" then BC.ResetRuntime() end
    local Aud = PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
    if Aud and type(Aud.ResetRuntime) == "function" then Aud.ResetRuntime() end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.ResetRuntime) == "function" then Dir.ResetRuntime() end
    if type(Beats.ResetHouseAlarmRuntime) == "function" then Beats.ResetHouseAlarmRuntime() end
    if type(Beats.InvalidatePlayerBubbleCache) == "function" then Beats.InvalidatePlayerBubbleCache() end
    if type(Beats.ResetUtilitiesRuntime) == "function" then Beats.ResetUtilitiesRuntime() end
    if type(Beats.ResetWorldObjectRuntime) == "function" then Beats.ResetWorldObjectRuntime() end
    if type(Beats.ResetTelevisionRuntime) == "function" then Beats.ResetTelevisionRuntime() end
    if type(Beats.ResetCombatAssistRuntime) == "function" then Beats.ResetCombatAssistRuntime() end
    if PNC.CoPresenceService and type(PNC.CoPresenceService.Reset) == "function" then PNC.CoPresenceService.Reset() end
    if type(Beats.ResetStrangerEncountersRuntime) == "function" then Beats.ResetStrangerEncountersRuntime() end
    if type(Beats.ResetCompanionNeedsRuntime) == "function" then Beats.ResetCompanionNeedsRuntime() end
    if type(Beats.ResetFinalKillRuntime) == "function" then Beats.ResetFinalKillRuntime() end
    if type(Beats.ResetTragedyRuntime) == "function" then Beats.ResetTragedyRuntime() end
    if type(Beats.ResetWeatherExposureRuntime) == "function" then Beats.ResetWeatherExposureRuntime() end
    if type(Beats.ResetStateWatcherRuntime) == "function" then Beats.ResetStateWatcherRuntime() end
    if type(Beats.ResetVehicleBeatsRuntime) == "function" then Beats.ResetVehicleBeatsRuntime() end
    if SpeechPerf and type(SpeechPerf.ResetRuntime) == "function" then SpeechPerf.ResetRuntime() end
    if type(Beats.ResetAuditRuntime) == "function" then Beats.ResetAuditRuntime() end
end

require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StateWatcher"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_DefaultWatchers"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Vehicles"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Utilities"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Television"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_SkillLevelUp"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CombatAssist"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_NightCamp"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_MedicalRescue"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_GroupItemShare"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_FinalKill"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_TragedyAndReanimation"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_BaseSetup"
require "PNC/ConvoEngine/Beats/PNC_BroadcastRules_StoriesAndOpenBand"
require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Audit"

local function resolveShockingBus()
    if PsychopatzCore and PsychopatzCore.ShockingEventBus then
        return PsychopatzCore.ShockingEventBus
    end
    if PsychopatzCore and type(PsychopatzCore.Require) == "function" then
        local ok, bus = PsychopatzCore.Require("core.shocking_events", "PNC_SemanticDialogueBeats")
        if ok and type(bus) == "table" then return bus end
    end
    return nil
end

function Beats.EnsureShockingBusSubscribed()
    local bus = resolveShockingBus()
    if bus and type(bus.Subscribe) == "function" then
        bus.Subscribe("*", Beats.HandleShockingEvent, "PNC.DialogueBeats")
        return true, bus
    end
    return false, nil
end

Beats.EnsureShockingBusSubscribed()

return Beats
