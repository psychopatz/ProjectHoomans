-- Event emission, paced-step queue management, and per-tick Pump loop for DialogueBeats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Pump = {}

local MAX_Q = 32

function Pump.attach(Beats, deps)
    local SpeechPerf = deps.SpeechPerf
    local hooks = deps.hooks
    local hookCooldowns = deps.hookCooldowns
    local threadOrder = deps.threadOrder
    local safeSort = deps.safeSort
    local compareHookPriority = deps.compareHookPriority
    local nowMs = deps.nowMs
    local isActorAvailable = deps.isActorAvailable
    local syncMeta = deps.syncMeta
    local pruneCompletedThreads = deps.pruneCompletedThreads
    local getSandboxTuning = deps.getSandboxTuning
    local deliverTurn = deps.deliverTurn
    local setBubbleFloor = deps.setBubbleFloor
    local isInActiveCombat = deps.isInActiveCombat
    local areSpeakersWithinAcousticPairRange = deps.areSpeakersWithinAcousticPairRange
    local scheduleNextThreadStep = deps.scheduleNextThreadStep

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
        local coreBeatReg = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.EventBeatRegistry or nil
        local function hookMatchesEvent(eventTypes, target)
            if eventTypes[target] or eventTypes["*"] then return true end
            for ei = 1, #eventTypes do
                local ev = eventTypes[ei]
                if ev == target or ev == "*" then return true end
            end
            return false
        end
        local function considerHook(h)
            if type(h) ~= "table" or type(h.eventTypes) ~= "table" then return end
            if hookMatchesEvent(h.eventTypes, eventName) then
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
        local seenHook = {}
        if coreBeatReg and type(coreBeatReg.List) == "function" then
            local coreHooks = coreBeatReg.List()
            if type(coreHooks) == "table" then
                for ci = 1, #coreHooks do
                    local h = coreHooks[ci]
                    if type(h) == "table" and type(h.eventTypes) == "table" then
                        if h.id then seenHook[h.id] = true end
                        considerHook(h)
                    end
                end
            end
        end
        for _, h in pairs(hooks) do
            if not (h and h.id and seenHook[h.id]) then
                considerHook(h)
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
        local BC = PNC and PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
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
        local reg = PNC and PNC.Registry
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
        local reg, rem, fired = PNC and PNC.Registry, {}, 0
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
            local reg, rem, toSchedule = PNC and PNC.Registry, {}, {}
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
end

return Pump
