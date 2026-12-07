-- Dedicated opt-in audit logger for DialogueBeats.
-- Gated behind PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled so the
-- disabled path stays a single cheap boolean check with zero allocations.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local SNAPSHOT_INTERVAL_MS = 30000
local MAX_TRACE_RING = 64
local MAX_CONVO_TRACE_RING = 48
local MAX_DELIVERY_RECENT = 32
local lastPeriodicSnapshotAt = -SNAPSHOT_INTERVAL_MS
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

local function resolveHumanFactionName(rec, factionId)
    if type(rec) == "table" and type(rec.affiliation) == "table"
        and type(rec.affiliation.factionName) == "string" and rec.affiliation.factionName ~= ""
    then
        return rec.affiliation.factionName
    end
    if factionId and factionId ~= "none" and PNC.Factions then
        local f = nil
        if type(PNC.Factions.GetPresentation) == "function" then
            f = PNC.Factions.GetPresentation(factionId)
        elseif type(PNC.Factions.Get) == "function" then
            f = PNC.Factions.Get(factionId)
        end
        if type(f) == "table" and type(f.name) == "string" and f.name ~= "" then
            return f.name
        end
    end
    if not factionId or factionId == "none" then
        return "Independent"
    end
    return tostring(factionId)
end

function Beats.InspectLocalBubble(radius, at)
    local now = nowMs(at)
    local r = tonumber(radius) or 16
    local list = type(Beats.QueryLocalBubbleNPCs) == "function"
        and Beats.QueryLocalBubbleNPCs(r, 32) or {}
    local perc = PNC.Perception
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local out = {}
    local tuning = Dir and type(Dir.GetSandboxTuning) == "function" and Dir.GetSandboxTuning() or nil
    local ambientOff = tuning and tuning.ambientEnabled == false
    for i = 1, #list do
        local rec = list[i]
        local idStr = tostring(rec.id or "?")
        local tk = perc and type(perc.GetTeamKey) == "function" and perc.GetTeamKey(rec) or nil
        local faction = (type(rec.affiliation) == "table" and rec.affiliation.factionID)
            or rec.factionID or "none"
        local factionName = resolveHumanFactionName(rec, faction)
        local gKey = tostring(tk or faction or ("solo:" .. idStr))
        local calm = true
        local calmReason = "calm"
        if rec.alive == false then
            calm, calmReason = false, "dead"
        elseif type(rec.runtime) == "table" and (rec.runtime.target ~= nil or rec.runtime.attackAction ~= nil) then
            calm, calmReason = false, "combat"
        elseif tk and perc and type(perc.GetActiveSkirmish) == "function" and perc.GetActiveSkirmish(tk, now) ~= nil then
            calm, calmReason = false, "skirmish"
        end
        local lastAt = Dir and type(Dir.GetLastSpokenAt) == "function" and Dir.GetLastSpokenAt(idStr) or nil
        local lastAgo = lastAt and math.max(0, math.floor(now - lastAt)) or -1
        local blocker = "Ready"
        if not calm then
            blocker = "Busy (" .. calmReason .. ")"
        elseif ambientOff then
            blocker = "Ambient chatter OFF"
        elseif lastAgo >= 0 and lastAgo < 15000 then
            blocker = "Just spoke (" .. tostring(math.floor(lastAgo / 1000)) .. "s ago)"
        elseif #list < 2 then
            blocker = "Alone nearby"
        end
        out[#out + 1] = {
            id = idStr,
            name = tostring(rec.name or rec.fullName or idStr),
            faction = tostring(faction),
            factionName = factionName,
            groupKey = gKey,
            job = tostring(rec.activeJob or rec.activeBehavior or "idle"),
            calm = calm,
            calmReason = calmReason,
            lastSpokeAgoMs = lastAgo,
            eligibilityBlocker = blocker,
        }
    end
    return out
end

function Beats.ProbeLocalBeat(at)
    local now = nowMs(at)
    local coPresence = PNC.CoPresenceService
    if coPresence and type(coPresence.TryTriggerAmbientBubble) == "function" then
        local ok, reason, res = coPresence.TryTriggerAmbientBubble(now, { forceProbe = true })
        if ok then
            local sceneID = type(res) == "table" and (res.sceneID or (res.scene and res.scene.id)) or res
            return { ok = true, reason = "probed_social_scene", threadID = tostring(sceneID or "") }
        end
        return { ok = false, reason = tostring(reason or "NO_ELIGIBLE_PAIR") }
    end
    return { ok = false, reason = "copresence_unavailable" }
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

local function formatHookEntries(entries)
    if type(entries) ~= "table" or #entries == 0 then return "none" end
    local parts = {}
    for i = 1, #entries do
        local e = entries[i]
        local rem = math.max(0, math.floor(tonumber(e.cooldownRemainingMs) or 0))
        local ready = rem <= 0 and "ready" or ("cd:" .. tostring(rem) .. "ms")
        parts[#parts + 1] = tostring(e.id) .. "(p=" .. tostring(e.priority or 0) .. "," .. ready .. ")"
    end
    return table.concat(parts, ";")
end

function Beats.LogAuditSnapshot(reason, at)
    if not Beats.IsAuditEnabled() then return false end
    local now = nowMs(at)
    local hookEntries = type(Beats.GetHookAuditEntries) == "function"
        and Beats.GetHookAuditEntries(now) or {}
    local objEntries = type(Beats.GetObjectHookAuditEntries) == "function"
        and Beats.GetObjectHookAuditEntries(now) or {}
    local devEntries = type(Beats.GetDeviceHookAuditEntries) == "function"
        and Beats.GetDeviceHookAuditEntries(now) or {}
    local activeThreads = 0
    if type(Beats.ActiveThreads) == "table" then
        for _ in pairs(Beats.ActiveThreads) do activeThreads = activeThreads + 1 end
    end

    local convoPools = 0
    local convoPending = 0
    local convoErrors = 0
    local cat = PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
    if type(cat) == "table" then
        convoPools = tonumber(cat.POOL_COUNT) or 0
    end
    local dsl = PNC.ConvoEngine and PNC.ConvoEngine.ConvoDSL or nil
    if type(dsl) == "table" then
        if type(dsl.PendingCount) == "function" then
            convoPending = tonumber(dsl.PendingCount()) or 0
        end
        if type(dsl.GetDiagnostics) == "function" then
            local diag = dsl.GetDiagnostics()
            if type(diag) == "table" and type(diag.errors) == "table" then
                convoErrors = #diag.errors
            end
        end
    end

    Beats.AuditLog("snapshot", {
        "reason=" .. tostring(reason or "manual"),
        "now=" .. tostring(math.floor(now)),
        "pendingCount=" .. tostring(tonumber(Beats.PendingCount) or 0),
        "nextDueAt=" .. tostring(Beats.NextDueAt or "nil"),
        "nextEnvCheckAt=" .. tostring(tonumber(Beats.NextEnvCheckAt) or 0),
        "nextFloorAt=" .. tostring(math.floor(tonumber(Beats.NextFloorAt) or 0)),
        "floorRemainingMs=" .. tostring(math.max(0, math.floor((tonumber(Beats.NextFloorAt) or 0) - now))),
        "activeThreads=" .. tostring(activeThreads),
        "lastWeather=" .. tostring(Beats.LastWeather or "nil"),
        "hookCount=" .. tostring(#hookEntries),
        "objectHookCount=" .. tostring(#objEntries),
        "deviceHookCount=" .. tostring(#devEntries),
        "convoPools=" .. tostring(convoPools),
        "convoPending=" .. tostring(convoPending),
        "convoErrors=" .. tostring(convoErrors),
        "thunderHooked=" .. tostring(Beats._ThunderEventHooked == true),
        "worldSoundHooked=" .. tostring(Beats._HouseAlarmWorldSoundHooked == true),
        "ambientSoundHooked=" .. tostring(Beats._HouseAlarmAmbientSoundHooked == true),
        "metaAmbientSoundHooked=" .. tostring(Beats._MetaAmbientSoundHooked == true),
        "electricityHooked=" .. tostring(Beats._UtilitiesElectricityHooked == true),
        "deviceTextHooked=" .. tostring(Beats._WorldObjectDeviceTextHooked == true),
    })

    Beats.AuditLog("possible_beats", {
        "hooks=" .. formatHookEntries(hookEntries),
        "objectHooks=" .. formatHookEntries(objEntries),
        "deviceHooks=" .. formatHookEntries(devEntries),
    })

    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if BC then
        local w = type(BC.GetWorldWeather) == "function" and BC.GetWorldWeather(now) or nil
        local u = type(BC.GetWorldUtilities) == "function" and BC.GetWorldUtilities(now) or nil
        local utilState = type(Beats.GetUtilitiesAuditState) == "function"
            and Beats.GetUtilitiesAuditState() or {}
        Beats.AuditLog("env_state", {
            "weather=" .. tostring(w and w.weather or "nil"),
            "isHarsh=" .. tostring(w and w.isHarshWeather == true),
            "isRaining=" .. tostring(w and w.isRaining == true),
            "rainIntensity=" .. tostring(w and w.rainIntensity or "nil"),
            "isSnowing=" .. tostring(w and w.isSnowing == true),
            "snowIntensity=" .. tostring(w and w.snowIntensity or "nil"),
            "fogIntensity=" .. tostring(w and w.fogIntensity or "nil"),
            "windIntensity=" .. tostring(w and w.windIntensity or "nil"),
            "windKph=" .. tostring(w and w.windSpeedKph or "nil"),
            "isThunder=" .. tostring(w and w.isThunderStorming == true),
            "isBlizzard=" .. tostring(w and w.isBlizzard == true),
            "isTropical=" .. tostring(w and w.isTropicalStorm == true),
            "temp=" .. tostring(w and w.temperature or "nil"),
            "timeOfDay=" .. tostring(w and w.timeOfDay or "nil"),
            "currentDay=" .. tostring(u and u.currentDay or "nil"),
            "powerOn=" .. tostring(u and u.powerOn),
            "waterOn=" .. tostring(u and u.waterOn),
            "powerOutToday=" .. tostring(u and u.powerOutToday == true),
            "waterOutToday=" .. tostring(u and u.waterOutToday == true),
            "lastPowerState=" .. tostring(utilState.lastPowerState),
            "lastWaterState=" .. tostring(utilState.lastWaterState),
            "emittedPowerDay=" .. tostring(utilState.emittedPowerDay or "nil"),
            "emittedWaterDay=" .. tostring(utilState.emittedWaterDay or "nil"),
        })
        if type(BC.GetPlayerExposure) == "function" then
            local exp = BC.GetPlayerExposure(nil, now)
            local wxState = type(Beats.GetWeatherExposureAuditState) == "function"
                and Beats.GetWeatherExposureAuditState(now) or {}
            Beats.AuditLog("exposure_state", {
                "hasPlayer=" .. tostring(exp and exp.hasPlayer == true),
                "isOutside=" .. tostring(exp and exp.isOutside == true),
                "wetLevel=" .. tostring(exp and exp.wetLevel or 0),
                "wetness=" .. tostring(exp and math.floor(tonumber(exp.wetness) or 0) or 0),
                "hypo=" .. tostring(exp and exp.hypoLevel or 0),
                "hyper=" .. tostring(exp and exp.hyperLevel or 0),
                "windchill=" .. tostring(exp and exp.windchillLevel or 0),
                "hasCold=" .. tostring(exp and exp.hasCold == true),
                "isSoakingWet=" .. tostring(exp and exp.isSoakingWet == true),
                "lastCondition=" .. tostring(wxState.lastCondition or "none"),
                "exposureCdMs=" .. tostring(wxState.exposureCooldownRemainingMs or 0),
                "thunderStrikeCdMs=" .. tostring(wxState.thunderStrikeCooldownRemainingMs or 0),
                "thunderRumbleCdMs=" .. tostring(wxState.thunderRumbleCooldownRemainingMs or 0),
                "outdoorRainDwellMs=" .. tostring(wxState.outdoorRainDwellMs or 0),
            })
        end
    end

    if type(Beats.GetHouseAlarmAuditState) == "function" then
        local a = Beats.GetHouseAlarmAuditState(now)
        Beats.AuditLog("alarm_state", {
            "dedupeMs=" .. tostring(a.dedupeMs or 0),
            "retryMs=" .. tostring(a.retryMs or 0),
            "hearRadius=" .. tostring(a.hearRadius or 0),
            "bucketTiles=" .. tostring(a.bucketTiles or 0),
            "seenBucketCount=" .. tostring(a.seenBucketCount or 0),
            "retryBucketCount=" .. tostring(a.retryBucketCount or 0),
        })
    end

    if type(Beats.GetWorldObjectAuditState) == "function" then
        local wo = Beats.GetWorldObjectAuditState(now)
        Beats.AuditLog("world_object_state", {
            "nextObjectScanRemainingMs=" .. tostring(wo.nextObjectScanRemainingMs or 0),
            "globalCooldownRemainingMs=" .. tostring(wo.globalCooldownRemainingMs or 0),
            "deviceTextBucketCount=" .. tostring(wo.deviceTextBucketCount or 0),
        })
    end

    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.GetAuditState) == "function" then
        local ds = Dir.GetAuditState(now)
        Beats.AuditLog("director_state", {
            "density=" .. tostring(ds.densityName or "cinematic") .. "(" .. tostring(ds.densityLevel or 2) .. ")",
            "cooldownScale=" .. tostring(ds.cooldownScale or 1.0),
            "thresholdScale=" .. tostring(ds.thresholdScale or 1.0),
            "voiceCache=" .. tostring(ds.voiceCacheCount or 0),
            "saturation=" .. tostring(ds.saturationCount or 0),
            "storyGroups=" .. tostring(ds.storyGroupCount or 0),
            "storyMoments=" .. tostring(ds.storyMomentCount or 0),
            "pairBudgets=" .. tostring(ds.pairBudgetCount or 0),
            "evals=" .. tostring(ds.evalCount or 0),
            "admitted=" .. tostring(ds.admittedCount or 0),
            "suppressed=" .. tostring(ds.suppressedCount or 0),
            "relDeltas=" .. tostring(ds.relationshipDeltaCount or 0),
        })
    end

    local coPresence = PNC.CoPresenceService
    if coPresence then
        local rem = math.max(0, (tonumber(coPresence.AmbientGlobalCooldownUntil) or 0) - now)
        Beats.AuditLog("social_ambient_state", {
            "globalCooldownRemainingMs=" .. tostring(rem),
        })
    end

    if type(Beats.GetStateWatcherAuditState) == "function" then
        local sw = Beats.GetStateWatcherAuditState()
        Beats.AuditLog("watcher_state", {
            "registered=" .. tostring(sw.registeredCount or 0),
            "tracked=" .. tostring(sw.trackedEntries or 0),
            "transitions=" .. tostring(sw.transitionCount or 0),
            "activeCount=" .. tostring(sw.activeCount or 0),
            "armedCount=" .. tostring(sw.armedCount or 0),
            "armed=" .. tostring(sw.armed or "none"),
        })
    end

    local dsHealth = (Dir and type(Dir.GetAuditState) == "function") and Dir.GetAuditState(now) or {}
    local swHealth = type(Beats.GetStateWatcherAuditState) == "function"
        and Beats.GetStateWatcherAuditState() or {}
    local players = PsychopatzCore and PsychopatzCore.Players or nil
    local auditPlayer = (players and type(players.GetFirstAuthorityPlayer) == "function")
        and players.GetFirstAuthorityPlayer() or nil
    if not auditPlayer and not (isServer and isServer() == true) and type(getPlayer) == "function" then
        auditPlayer = getPlayer()
    end
    local pRoom = (BC and type(BC.GetActorRoomKind) == "function" and auditPlayer ~= nil)
        and BC.GetActorRoomKind(auditPlayer) or "unknown"
    Beats.AuditLog("beats_health", {
        "convoPools=" .. tostring(convoPools),
        "convoPending=" .. tostring(convoPending),
        "convoErrors=" .. tostring(convoErrors),
        "dirEvals=" .. tostring(dsHealth.evalCount or 0),
        "dirAdmitted=" .. tostring(dsHealth.admittedCount or 0),
        "dirSuppressed=" .. tostring(dsHealth.suppressedCount or 0),
        "watcherTransitions=" .. tostring(swHealth.transitionCount or 0),
        "armedWatchers=" .. tostring(swHealth.armedCount or 0),
        "playerRoom=" .. tostring(pRoom),
    })

    return true
end

function Beats.MaybeLogPeriodicAuditSnapshot(reason, at)
    if not Beats.IsAuditEnabled() then return false end
    local now = nowMs(at)
    if now < (lastPeriodicSnapshotAt + SNAPSHOT_INTERVAL_MS) then
        return false
    end
    lastPeriodicSnapshotAt = now
    return Beats.LogAuditSnapshot(reason or "periodic", now)
end

function Beats.ResetAuditRuntime()
    lastPeriodicSnapshotAt = -SNAPSHOT_INTERVAL_MS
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
