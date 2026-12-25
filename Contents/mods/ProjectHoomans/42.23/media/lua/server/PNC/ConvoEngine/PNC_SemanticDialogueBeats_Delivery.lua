-- Turn token building, speech delivery, bubble floor reservation, and step pacing.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Delivery = {}

local MAX_Q, MAX_BUBBLES = 32, 16
local BUBBLE_TILE_SIZE = 24
local MAX_TURN_PAIR_DIST_SQ = 12 * 12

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

local function getSandboxTuning()
    local dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if dir and type(dir.GetSandboxTuning) == "function" then
        return dir.GetSandboxTuning()
    end
    return nil
end

function Delivery.Create(Beats, deps)
    local Transport = deps.Transport
    local SpeechPerf = deps.SpeechPerf
    local nowMs = deps.nowMs
    local isActorAvailable = deps.isActorAvailable
    local floorBubbleOrder = {}

    local function turnTokens(turn, ctx)
        local sp, addr = turn.speaker, turn.addressee or turn.speaker
        local S = PNC and PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts or nil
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
        elseif t.barkId and PNC and PNC.SecondaryChannel and PNC.SecondaryChannel.RequestBark then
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
        local floorEnd = dueAt + Beats.FLOOR_GAP_MS
        if floorEnd > getBubbleFloor(bKey) then
            setBubbleFloor(bKey, floorEnd)
        end
        local reg = PNC and PNC.Registry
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

    return {
        deliverTurn = deliverTurn,
        setBubbleFloor = setBubbleFloor,
        getBubbleFloor = getBubbleFloor,
        isInActiveCombat = isInActiveCombat,
        areSpeakersWithinAcousticPairRange = areSpeakersWithinAcousticPairRange,
        enqueueSinglePendingTurn = enqueueSinglePendingTurn,
        scheduleNextThreadStep = scheduleNextThreadStep,
        getSandboxTuning = getSandboxTuning,
        reset = function()
            floorBubbleOrder = {}
        end,
    }
end

return Delivery
