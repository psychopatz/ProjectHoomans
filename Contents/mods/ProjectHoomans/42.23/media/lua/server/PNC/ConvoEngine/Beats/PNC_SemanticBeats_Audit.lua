-- Dedicated opt-in audit logger for DialogueBeats.
-- Gated behind PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled so the
-- disabled path stays a single cheap boolean check with zero allocations.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local MAX_TRACE_RING = 64
local MAX_CONVO_TRACE_RING = 48
local MAX_DELIVERY_RECENT = 32
local traceRing = nil
local traceCount = 0
local funnelStats = nil
local dropCounts = nil
local convoTraceRing = nil
local convoTraceCount = 0
local deliveryMonitor = nil
local recentDeliveryKeys = nil
local recentDeliveryOrder = nil

local function compareDropEntry(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.code < b.code
end

local function safeSort(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    if PNC.Core and type(PNC.Core.Sort) == "function" then return PNC.Core.Sort(list, cmp) end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then return pcUtil.sort(list, cmp) end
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

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimestampMs) == "function" then
        return tonumber(getTimestampMs()) or 0
    end
    return 0
end

local function diagnostics()
    return PNC.PerformanceScalingDiagnostics
end

function Beats.IsAuditEnabled()
    local diag = diagnostics()
    return diag ~= nil and diag.BeatsAuditEnabled == true
end

function Beats.RecordDecisionTrace(entry)
    if not Beats.IsAuditEnabled() or type(entry) ~= "table" then return false end
    if traceRing == nil then traceRing = {} end
    traceCount = traceCount + 1
    table.insert(traceRing, 1, {
        seq = traceCount,
        ts = tonumber(entry.ts) or nowMs(nil),
        signal = tostring(entry.signal or entry.eventName or "unknown"),
        pool = tostring(entry.pool or entry.poolID or "none"),
        score = entry.score,
        threshold = entry.threshold,
        acousticListeners = tonumber(entry.acousticListeners) or tonumber(entry.sent) or 0,
        floorWaitMs = tonumber(entry.floorWaitMs) or tonumber(entry.deferredMs) or 0,
        turnState = tostring(entry.turnState or entry.event or "eval"),
        dropReason = entry.dropReason or entry.reason,
        speaker = entry.speaker,
        line = entry.line,
    })
    while #traceRing > MAX_TRACE_RING do
        table.remove(traceRing)
    end
    return true
end

function Beats.GetDecisionTraces(limit)
    if type(traceRing) ~= "table" or #traceRing == 0 then return {} end
    local cap = math.min(#traceRing, tonumber(limit) or MAX_TRACE_RING)
    local out = {}
    for i = 1, cap do
        out[i] = traceRing[i]
    end
    return out
end

function Beats.RecordFunnel(stage, delta)
    if not Beats.IsAuditEnabled() then return false end
    stage = tostring(stage or "")
    if stage == "" then return false end
    if funnelStats == nil then
        funnelStats = {
            signals = 0,
            eligiblePairs = 0,
            directorAdmitted = 0,
            convoResolved = 0,
            acousticListeners = 0,
            serverSent = 0,
            clientDisplayed = 0,
        }
    end
    funnelStats[stage] = (tonumber(funnelStats[stage]) or 0) + (tonumber(delta) or 1)
    return true
end

function Beats.RecordDrop(code, detail)
    if not Beats.IsAuditEnabled() then return false end
    local key = tostring(code or "UNKNOWN_DROP")
    if dropCounts == nil then dropCounts = {} end
    dropCounts[key] = (tonumber(dropCounts[key]) or 0) + 1
    if detail ~= nil then
        Beats.RecordDecisionTrace({
            signal = tostring(detail.signal or detail.eventType or "drop"),
            pool = tostring(detail.poolID or detail.pool or "none"),
            turnState = "drop",
            dropReason = key,
        })
    end
    return true
end

function Beats.GetFunnelSnapshot(topLimit)
    local f = funnelStats or {
        signals = 0,
        eligiblePairs = 0,
        directorAdmitted = 0,
        convoResolved = 0,
        acousticListeners = 0,
        serverSent = 0,
        clientDisplayed = 0,
    }
    local drops = {}
    if type(dropCounts) == "table" then
        for code, cnt in pairs(dropCounts) do
            drops[#drops + 1] = { code = code, count = cnt }
        end
        safeSort(drops, compareDropEntry)
    end
    local cap = tonumber(topLimit) or 8
    local topDrops = {}
    for i = 1, math.min(#drops, cap) do
        topDrops[i] = drops[i]
    end
    return {
        funnel = {
            signals = f.signals or 0,
            eligiblePairs = f.eligiblePairs or 0,
            directorAdmitted = f.directorAdmitted or 0,
            convoResolved = f.convoResolved or 0,
            acousticListeners = f.acousticListeners or 0,
            serverSent = f.serverSent or 0,
            clientDisplayed = f.clientDisplayed or 0,
        },
        topDrops = topDrops,
    }
end

function Beats.RecordConvoTrace(entry)
    if not Beats.IsAuditEnabled() or type(entry) ~= "table" then return false end
    if convoTraceRing == nil then convoTraceRing = {} end
    convoTraceCount = convoTraceCount + 1
    table.insert(convoTraceRing, 1, {
        seq = convoTraceCount,
        ts = tonumber(entry.ts) or nowMs(nil),
        eventType = tostring(entry.eventType or "unknown"),
        poolID = tostring(entry.poolID or "nil"),
        role = tostring(entry.role or "none"),
        matchedRuleOrNil = entry.matchedRuleOrNil ~= nil and tostring(entry.matchedRuleOrNil) or "nil",
        dropReason = entry.dropReason ~= nil and tostring(entry.dropReason) or nil,
        speakerId = entry.speakerId ~= nil and tostring(entry.speakerId) or nil,
    })
    while #convoTraceRing > MAX_CONVO_TRACE_RING do
        table.remove(convoTraceRing)
    end
    return true
end

function Beats.GetConvoTraces(limit)
    if type(convoTraceRing) ~= "table" or #convoTraceRing == 0 then return {} end
    local cap = math.min(#convoTraceRing, tonumber(limit) or MAX_CONVO_TRACE_RING)
    local out = {}
    for i = 1, cap do
        out[i] = convoTraceRing[i]
    end
    return out
end

function Beats.ClassifyDeliveryOrigin(meta)
    if type(meta) ~= "table" then return "BYPASS_DIRECT" end
    if meta.origin ~= nil and tostring(meta.origin) ~= "" then
        return tostring(meta.origin)
    end
    local ev = string.lower(tostring(meta.eventType or ""))
    local lane = string.lower(tostring(meta.lane or ""))
    local srcKind = string.lower(tostring(meta.sourceKind or ""))
    local ch = string.lower(tostring(meta.channel or ""))
    if string.sub(ev, 1, 7) == "street." then return "StreetInteraction" end
    if lane == "scene" or string.find(ev, "scene", 1, true) then return "ConvoSession" end
    if ch == "combat" or string.find(ev, "combat", 1, true) or string.find(ev, "kill", 1, true)
        or string.find(ev, "horde", 1, true) or string.find(ev, "wound", 1, true)
    then
        return "Combat"
    end
    if srcKind == "interactive" or srcKind == "conversation" or ev == "interactive_convo" then
        return "InteractiveConvo"
    end
    if lane == "beat" or srcKind == "semantic_speech" then
        return "DialogueBeats"
    end
    return "BYPASS_DIRECT"
end

function Beats.RecordDeliveryOrigin(entry)
    if not Beats.IsAuditEnabled() or type(entry) ~= "table" then return false end
    if deliveryMonitor == nil then
        deliveryMonitor = {
            byOrigin = {
                DialogueBeats = 0,
                ConvoSession = 0,
                StreetInteraction = 0,
                InteractiveConvo = 0,
                Combat = 0,
                BYPASS_DIRECT = 0,
            },
            emptyTextCount = 0,
            duplicateCount = 0,
            recent = {},
        }
        recentDeliveryKeys = {}
        recentDeliveryOrder = {}
    end
    local origin = Beats.ClassifyDeliveryOrigin(entry)
    deliveryMonitor.byOrigin[origin] = (tonumber(deliveryMonitor.byOrigin[origin]) or 0) + 1
    local rawText = entry.text ~= nil and tostring(entry.text) or ""
    local trimmed = string.gsub(string.gsub(rawText, "^%s+", ""), "%s+$", "")
    local isEmpty = trimmed == ""
    if isEmpty then
        deliveryMonitor.emptyTextCount = deliveryMonitor.emptyTextCount + 1
    end
    local dupKey = entry.eventID ~= nil and tostring(entry.eventID) or nil
    local isDup = false
    if dupKey and dupKey ~= "" then
        if recentDeliveryKeys[dupKey] then
            isDup = true
            deliveryMonitor.duplicateCount = deliveryMonitor.duplicateCount + 1
        else
            recentDeliveryKeys[dupKey] = true
            recentDeliveryOrder[#recentDeliveryOrder + 1] = dupKey
            if #recentDeliveryOrder > 64 then
                local old = table.remove(recentDeliveryOrder, 1)
                recentDeliveryKeys[old] = nil
            end
        end
    end
    table.insert(deliveryMonitor.recent, 1, {
        ts = tonumber(entry.ts) or nowMs(nil),
        origin = origin,
        eventID = dupKey or "none",
        speakerId = tostring(entry.speakerId or entry.speakerID or "?"),
        empty = isEmpty,
        duplicate = isDup,
        preview = isEmpty and "<EMPTY>" or string.sub(trimmed, 1, 48),
    })
    while #deliveryMonitor.recent > MAX_DELIVERY_RECENT do
        table.remove(deliveryMonitor.recent)
    end
    return true
end

function Beats.GetDeliveryMonitor()
    if deliveryMonitor == nil then
        return {
            byOrigin = {
                DialogueBeats = 0,
                ConvoSession = 0,
                StreetInteraction = 0,
                InteractiveConvo = 0,
                Combat = 0,
                BYPASS_DIRECT = 0,
            },
            emptyTextCount = 0,
            duplicateCount = 0,
            recent = {},
        }
    end
    return deliveryMonitor
end

function Beats.GetAuditAllocatedState()
    return {
        hasTraceRing = traceRing ~= nil,
        hasFunnelStats = funnelStats ~= nil,
        hasDropCounts = dropCounts ~= nil,
        hasConvoTraceRing = convoTraceRing ~= nil,
        hasDeliveryMonitor = deliveryMonitor ~= nil,
    }
end

function Beats.AuditLog(eventName, fields)
    local diag = diagnostics()
    if not diag or diag.BeatsAuditEnabled ~= true then return false end
    if type(fields) == "table" then
        local trace = {
            ts = nowMs(nil),
            signal = tostring(eventName or "audit"),
            turnState = tostring(eventName or "audit"),
        }
        for i = 1, #fields do
            local kv = tostring(fields[i] or "")
            local k, v = string.match(kv, "^([^=]+)=(.*)$")
            if k == "eventName" or k == "eventType" or k == "topic" then
                trace.signal = v
                if trace.pool == nil and k == "topic" then trace.pool = v end
            elseif k == "poolID" or k == "hook" then trace.pool = v
            elseif k == "score" then trace.score = tonumber(v)
            elseif k == "threshold" then trace.threshold = tonumber(v)
            elseif k == "sent" then trace.acousticListeners = tonumber(v) or 0
            elseif k == "deferredMs" then trace.floorWaitMs = tonumber(v) or 0
            elseif k == "decision" then trace.turnState = tostring(eventName or "eval") .. ":" .. v
            elseif k == "reason" or k == "dropCode" then trace.dropReason = v
            elseif k == "result" and v ~= "ok" and v ~= "nil" and v ~= "true" then trace.dropReason = trace.dropReason or v
            elseif k == "speaker" then trace.speaker = v
            elseif k == "line" then trace.line = v
            elseif k == "frontier" then trace.frontierCount = tonumber(v)
            end
        end
        Beats.RecordDecisionTrace(trace)
    end
    if type(diag.LogBeatsAudit) == "function" then
        return diag.LogBeatsAudit(eventName, fields)
    end
    return false
end

local Snapshots = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Audit_Snapshots"
local resetSnapshots = Snapshots.attach(Beats, nowMs)

function Beats.ResetAuditRuntime()
    resetSnapshots()
    traceRing = nil
    traceCount = 0
    funnelStats = nil
    dropCounts = nil
    convoTraceRing = nil
    convoTraceCount = 0
    deliveryMonitor = nil
    recentDeliveryKeys = nil
    recentDeliveryOrder = nil
end

return Beats
