-- Thread lifecycle: StartThread, CancelThread, shocking-event pauses, actor loss, and scene handoff.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Lifecycle = {}

local SHOCK_PAUSE_MS = 2200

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

function Lifecycle.attach(Beats, deps)
    local nowMs = deps.nowMs
    local syncMeta = deps.syncMeta
    local removeOrder = deps.removeOrder
    local purgeTurnsForThread = deps.purgeTurnsForThread
    local registerThread = deps.registerThread
    local pruneCompletedThreads = deps.pruneCompletedThreads
    local threadOrder = deps.threadOrder
    local deliverTurn = deps.deliverTurn
    local getBubbleFloor = deps.getBubbleFloor
    local enqueueSinglePendingTurn = deps.enqueueSinglePendingTurn
    local scheduleNextThreadStep = deps.scheduleNextThreadStep

    function Beats.StartThread(plan, now, ctx)
        if type(plan) ~= "table" then return nil, false, "invalid_plan" end
        now = nowMs(now)
        Beats._seq = Beats._seq + 1
        local tid = tostring(plan.threadID or ("beat:" .. tostring(plan.eventRef or Beats._seq)))
        local reg = PNC and PNC.Registry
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
            local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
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
                        local sc = PNC and PNC.SecondaryChannel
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
                                local sc = PNC and PNC.SecondaryChannel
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

        local runtime = spec.runtime or (PNC and PNC.ConvoEngine and PNC.ConvoEngine.InteractionSceneRuntime)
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
end

return Lifecycle
