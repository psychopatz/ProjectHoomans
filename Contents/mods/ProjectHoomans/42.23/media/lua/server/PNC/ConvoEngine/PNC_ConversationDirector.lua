-- Unified Conversation Director: single ephemeral story brain for overhead NPC
-- speech, combat/wound saturation (PC_RingCache O(1) eviction), personality-weighted
-- chattiness, StoryRecall projection, and autonomous relationship evolution.
-- Kahlua2-safe Lua 5.1; <= 330 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

local function sortList(list, comp)
    if PC_Util and PC_Util.sort then return PC_Util.sort(list, comp) end
    if PNC and PNC.Core and type(PNC.Core.Sort) == "function" then return PNC.Core.Sort(list, comp) end
    return list
end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Director = PNC.ConvoEngine.ConversationDirector or {}
PNC.ConvoEngine.ConversationDirector = Director

Director.VERSION = 2

local MAX_SATURATION_KEYS = 64
local saturationCache = RingCache.NewMap(MAX_SATURATION_KEYS)
local recentSpeakerAt = {}
local evalSeq = 0
local evalCount, admittedCount, suppressedCount = 0, 0, 0

local topicPolicies = {
    combat_wound          = { tier = 1, urgency = 58, salience = 58, saturationWindowMs = 35000, silenceThreshold = 42 },
    fighting_injured      = { tier = 1, urgency = 40, salience = 46, saturationWindowMs = 45000, silenceThreshold = 50 },
    combat_kill_self      = { tier = 1, urgency = 45, salience = 54, saturationWindowMs = 22000, silenceThreshold = 46 },
    combat_human_kill_self= { tier = 2, urgency = 80, salience = 74, saturationWindowMs = 15000, silenceThreshold = 40 },
    combat_blindside      = { tier = 3, urgency = 90, salience = 88, saturationWindowMs =  6000, silenceThreshold = 25 },
    combat_exhausted      = { tier = 2, urgency = 72, salience = 70, saturationWindowMs =  6000, silenceThreshold = 34 },
    combat_situation      = { tier = 1, urgency = 48, salience = 54, saturationWindowMs = 24000, silenceThreshold = 44 },
    combat_awareness      = { tier = 1, urgency = 52, salience = 56, saturationWindowMs = 20000, silenceThreshold = 44 },
    combat_tactical_prompt= { tier = 3, urgency = 88, salience = 86, saturationWindowMs =  8000, silenceThreshold = 25 },
    group_banter          = { tier = 1, urgency = 24, salience = 54, saturationWindowMs = 45000, silenceThreshold = 42 },
}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then return tonumber(PNC.Core.Now()) or 0 end
    return 0
end

local function nowWorldHours()
    if PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" then return tonumber(PNC.Core.NowWorldAgeHours()) or 0 end
    return 0
end

local function clamp(v, lo, hi)
    v = tonumber(v) or lo
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- O(1) RingCache-backed bounded put for Director & its sub-modules (_Tuning/_Memory/_Social).
-- Replaces O(N) table.remove(order, 1) with head-pointer ring eviction while keeping
-- the exact `lruPut(map, order, key, val, limit)` call contract intact.
local function lruPut(map, order, key, val, limit)
    if type(map) == "table" and type(map.Put) == "function" then
        map:Put(order, key)
        return
    end
    local cap = math.max(1, math.floor(tonumber(limit) or 64))
    if map[key] == nil then
        local head = tonumber(order._ringHead) or 1
        local count = tonumber(order._ringCount) or #order
        if count >= cap then
            local oldK = order[head]
            if oldK ~= nil then map[oldK] = nil end
            order[head] = key
            order._ringHead = (head % cap) + 1
            order._ringCount = cap
        else
            local slot = ((head + count - 1) % cap) + 1
            order[slot] = key
            order._ringHead = head
            order._ringCount = count + 1
        end
    end
    map[key] = val
end

local function boundedJitter(seedText, seqNum, amplitude)
    local h = (tonumber(seqNum) or 0) * 131 + 17
    local s = tostring(seedText or "")
    for i = 1, #s do h = (h * 31 + string.byte(s, i)) % 100003 end
    return (((h % 2001) / 1000.0) - 1.0) * (tonumber(amplitude) or 10)
end

local Tuning = require "PNC/ConvoEngine/PNC_ConversationDirector_Tuning"
local _tuning = Tuning.attach(Director, { nowMs = nowMs, clamp = clamp, lruPut = lruPut })
local Memory = require "PNC/ConvoEngine/PNC_ConversationDirector_Memory"
local _memory = Memory.attach(Director, { nowMs = nowMs, lruPut = lruPut, sortList = sortList })
local Social = require "PNC/ConvoEngine/PNC_ConversationDirector_Social"
local _social = Social.attach(Director, {
    nowMs = nowMs, nowWorldHours = nowWorldHours, clamp = clamp, lruPut = lruPut,
    boundedJitter = boundedJitter, nextEvalSeq = function() evalSeq = evalSeq + 1; return evalSeq end,
})

function Director.GetLastSpokenAt(speakerId)
    return speakerId ~= nil and recentSpeakerAt[tostring(speakerId)] or nil
end

function Director.IsTopicSaturated(scopeKey, topic, tier, at)
    local pol = topicPolicies[tostring(topic or "")]
    local win = pol and tonumber(pol.saturationWindowMs) or 35000
    return Director.CheckSaturation(scopeKey, topic, tier or (pol and pol.tier) or 1, at, win) == true
end

function Director.CheckSaturation(scopeKey, topic, tier, at, windowMs)
    local now = nowMs(at)
    local key = tostring(scopeKey or "global") .. "|" .. tostring(topic or "generic")
    local entry = saturationCache:Get(key)
    if not entry then return false, 0, "fresh" end
    local win = tonumber(windowMs) or 35000
    local elapsed = now - (tonumber(entry.lastAt) or 0)
    if elapsed < 0 or elapsed >= win then return false, 0, "expired" end
    if (tonumber(tier) or 1) > (tonumber(entry.tier) or 1) then return false, 0, "escalated" end
    return true, win - elapsed, "saturated"
end

function Director.MarkSpoken(scopeKey, topic, tier, at, speakerId)
    local now = nowMs(at)
    local key = tostring(scopeKey or "global") .. "|" .. tostring(topic or "generic")
    local prev = saturationCache:Get(key)
    saturationCache:Put(key, {
        lastAt = now,
        tier = math.max(tonumber(tier) or 1, tonumber(prev and prev.tier) or 1),
        count = (tonumber(prev and prev.count) or 0) + 1,
    })
    if speakerId ~= nil then recentSpeakerAt[tostring(speakerId)] = now end
end

function Director.TouchRecentSpeaker(speakerId, at)
    if speakerId ~= nil then recentSpeakerAt[tostring(speakerId)] = nowMs(at) end
end

function Director.RegisterTopicPolicy(topic, policy)
    topic = tostring(topic or "")
    if topic == "" or type(policy) ~= "table" then return false end
    topicPolicies[topic] = {
        tier = tonumber(policy.tier) or 1,
        urgency = tonumber(policy.urgency) or 40,
        salience = tonumber(policy.salience) or 50,
        saturationWindowMs = tonumber(policy.saturationWindowMs) or 30000,
        silenceThreshold = tonumber(policy.silenceThreshold) or 46,
    }
    return true
end

function Director.GetTopicPolicy(topic) return topicPolicies[tostring(topic or "")] end

function Director.GateEmitter(topic, speaker, opts)
    opts = type(opts) == "table" and opts or {}
    local tName = tostring(topic or "generic")
    local pol = topicPolicies[tName] or {}
    return Director.EvaluateCandidate({
        speaker = speaker,
        scopeKey = opts.scopeKey or (tName .. ":" .. tostring(speaker and speaker.id or "global")),
        groupKey = opts.groupKey, topic = opts.topic or tName,
        tier = opts.tier ~= nil and opts.tier or pol.tier,
        urgency = opts.urgency ~= nil and opts.urgency or pol.urgency,
        salience = opts.salience ~= nil and opts.salience or pol.salience,
        contextFit = opts.contextFit, continuityBonus = opts.continuityBonus,
        includesPlayer = opts.includesPlayer,
        saturationWindowMs = opts.saturationWindowMs ~= nil and opts.saturationWindowMs or pol.saturationWindowMs,
        silenceThreshold = opts.silenceThreshold ~= nil and opts.silenceThreshold or pol.silenceThreshold,
        jitterAmplitude = opts.jitterAmplitude, deterministic = opts.deterministic,
        markOnAdmit = opts.markOnAdmit, now = opts.now,
    })
end

function Director.EvaluateCandidate(spec)
    spec = type(spec) == "table" and spec or {}
    local now = nowMs(spec.now)
    local density = Director.GetDensityProfile()
    local urgency = tonumber(spec.urgency) or 30
    local scopeKey = tostring(spec.scopeKey or spec.groupKey or (spec.speaker and spec.speaker.id) or "global")
    local topic = tostring(spec.topic or "generic")
    local tier = tonumber(spec.tier) or 1
    local satWindow = math.floor((tonumber(spec.saturationWindowMs) or 35000) * density.cooldownScale)
    local isSat, satRem, satReason = Director.CheckSaturation(scopeKey, topic, tier, now, satWindow)

    evalCount = evalCount + 1
    local audit = PNC.PerformanceScalingDiagnostics and PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled == true
    local beats = audit and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    local isCombat = (spec.inCombat == true) or (string.sub(topic, 1, 7) == "combat_")

    if density.ambientEnabled == false and urgency < 60 and not isCombat then
        suppressedCount = suppressedCount + 1
        if beats and type(beats.RecordDrop) == "function" then beats.RecordDrop("AMBIENT_SILENCED") end
        return false, { reason = "AMBIENT_SILENCED", score = 0, threshold = 999, density = density }
    end
    if isSat and urgency < 85 then
        suppressedCount = suppressedCount + 1
        if audit then
            if beats and type(beats.RecordDrop) == "function" then beats.RecordDrop("COOLDOWN_SATURATED") end
            local logFn = (beats and beats.AuditLog) or (PNC.PerformanceScalingDiagnostics and PNC.PerformanceScalingDiagnostics.LogBeatsAudit)
            if type(logFn) == "function" then
                logFn("director_eval", { "decision=suppress", "reason=" .. satReason, "topic=" .. topic, "tier=" .. tostring(tier), "remainingMs=" .. tostring(math.floor(satRem)) })
            end
        end
        return false, { reason = satReason, remainingMs = satRem, score = 0 }
    end

    local voice = Director.ResolveVoiceProfile(spec.speaker, now)
    local spId = spec.speaker and spec.speaker.id and tostring(spec.speaker.id) or nil
    local recentPenalty = (not isCombat and spId and recentSpeakerAt[spId] and (now - recentSpeakerAt[spId]) < 15000) and 14 or 0
    evalSeq = evalSeq + 1
    local jitter = spec.deterministic == true and 0 or boundedJitter(scopeKey .. ":" .. topic, evalSeq, tonumber(spec.jitterAmplitude) or 8)
    local score = (tonumber(spec.salience) or 50) + (tonumber(spec.contextFit) or 0)
        + (tonumber(spec.continuityBonus) or 0) + (spec.includesPlayer == true and 8 or 0) - recentPenalty + jitter
    local effectiveThreshold = ((tonumber(spec.silenceThreshold) or 46) / voice.chattiness) * density.thresholdScale
    if urgency >= 80 then effectiveThreshold = effectiveThreshold * 0.45 end

    local admit = score >= effectiveThreshold
    if admit then admittedCount = admittedCount + 1 else suppressedCount = suppressedCount + 1 end
    if admit and spec.markOnAdmit ~= false then Director.MarkSpoken(scopeKey, topic, tier, now, spId) end
    if audit then
        if beats then
            if admit and type(beats.RecordFunnel) == "function" then beats.RecordFunnel("directorAdmitted", 1)
            elseif not admit and type(beats.RecordDrop) == "function" then beats.RecordDrop("DIRECTOR_SCORE_LOW") end
        end
        local logFn = (beats and beats.AuditLog) or (PNC.PerformanceScalingDiagnostics and PNC.PerformanceScalingDiagnostics.LogBeatsAudit)
        if type(logFn) == "function" then
            logFn("director_eval", {
                "decision=" .. (admit and "admit" or "suppress"), "topic=" .. topic,
                "speaker=" .. tostring(spId or "nil"), "style=" .. tostring(voice.socialStyle),
                "chattiness=" .. tostring(math.floor(voice.chattiness * 100) / 100),
                "score=" .. tostring(math.floor(score * 10) / 10),
                "threshold=" .. tostring(math.floor(effectiveThreshold * 10) / 10),
                "density=" .. tostring(density.name),
            })
        end
    end
    return admit, { reason = admit and "admitted" or "below_silence_threshold", score = score, threshold = effectiveThreshold, voice = voice, density = density }
end

function Director.GetAuditState(at)
    local now = nowMs(at)
    local density = Director.GetDensityProfile()
    local storyGroupCount, activeStoryMoments = _memory.storyCounts(now)
    local pairBudgetCount, relDeltaCount = _social.counts()
    return {
        densityLevel = density.level, densityName = density.name,
        cooldownScale = density.cooldownScale, thresholdScale = density.thresholdScale,
        voiceCacheCount = _tuning.count(), saturationCount = saturationCache:Count(),
        storyGroupCount = storyGroupCount, storyMomentCount = activeStoryMoments,
        pairBudgetCount = pairBudgetCount, evalCount = evalCount,
        admittedCount = admittedCount, suppressedCount = suppressedCount,
        relationshipDeltaCount = relDeltaCount,
    }
end

function Director.ResetRuntime()
    _tuning.reset()
    saturationCache:Clear()
    _memory.reset()
    recentSpeakerAt = {}
    _social.reset()
    evalSeq, evalCount, admittedCount, suppressedCount = 0, 0, 0, 0
    local st = PNC.ConvoEngine and PNC.ConvoEngine.StanceAlignment or nil
    if st and type(st.ResetRuntime) == "function" then st.ResetRuntime() end
    if type(Director.ResetCombatArbiterRuntime) == "function" then Director.ResetCombatArbiterRuntime() end
end

require "PNC/ConvoEngine/PNC_StanceAlignmentService"
require "PNC/ConvoEngine/PNC_ConversationDirector_CombatArbiter"

function Director.RegisterTopicAxis(topic, axis)
    local st = PNC.ConvoEngine and PNC.ConvoEngine.StanceAlignment or nil
    return st and type(st.RegisterTopicAxis) == "function" and st.RegisterTopicAxis(topic, axis) or false
end

function Director.ResolvePreferredStance(witness, topic, at)
    local st = PNC.ConvoEngine and PNC.ConvoEngine.StanceAlignment or nil
    if st and type(st.ResolvePreferredStance) == "function" then
        return st.ResolvePreferredStance(witness, topic, at)
    end
    return "stance_neutral", "social", nil
end

function Director.EvaluateStanceImpact(speaker, addressee, witnesses, topic, chosenStance, opts)
    local st = PNC.ConvoEngine and PNC.ConvoEngine.StanceAlignment or nil
    if st and type(st.EvaluateStanceImpact) == "function" then
        return st.EvaluateStanceImpact(speaker, addressee, witnesses, topic, chosenStance, opts)
    end
    return {}, nil
end

return Director
