-- Environment watcher and built-in weather dialogue beat hooks.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local ENV_CHECK_INTERVAL_MS = 10000

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local Speakers = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment_Speakers"
local _speakers = Speakers.attach(Beats, nowMs)
local findCalmSpeakerNearPoint = _speakers.findCalmSpeakerNearPoint
local findCalmSpeakerNearPlayer = _speakers.findCalmSpeakerNearPlayer
local findCalmGroupsNearPlayer = _speakers.findCalmGroupsNearPlayer

local Threads = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment_Threads"
Threads.attach(Beats, _speakers.findNearestPlayerName)

local _envFrame = {
    now = 0,
    env = nil,
    util = nil,
    groups = nil,
}

local function ensureEnvFrameWeather()
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if _envFrame.env == nil and BC and type(BC.GetWorldWeather) == "function" then
        _envFrame.env = BC.GetWorldWeather(_envFrame.now)
    end
    if _envFrame.util == nil and BC and type(BC.GetWorldUtilities) == "function" then
        _envFrame.util = BC.GetWorldUtilities(_envFrame.now)
    end
end

local function envFrameGetGroups(maxGroups, radius)
    if _envFrame.groups == nil and type(Beats.FindCalmGroupsNearPlayer) == "function" then
        _envFrame.groups = Beats.FindCalmGroupsNearPlayer(_envFrame.now, maxGroups or 3, radius or 18)
    end
    return _envFrame.groups or {}
end
_envFrame.getGroups = envFrameGetGroups

local function resetEnvFrame(now)
    _envFrame.now = now
    _envFrame.env = nil
    _envFrame.util = nil
    _envFrame.groups = nil
    return _envFrame
end

function Beats.QueryLocalBubbleNPCs(radius, cap)
    local out, seen = {}, {}
    local limit = tonumber(cap) or 32
    local r = tonumber(radius) or 22
    local sp = PNC.SpatialIndex
    local core = PNC.Core
    if not sp or type(sp.QueryNPCs) ~= "function" or not core or type(core.ForEachPlayer) ~= "function" then
        return out
    end
    core.ForEachPlayer(function(p)
        if #out >= limit then return end
        local px = p and type(p.getX) == "function" and tonumber(p:getX()) or nil
        local py = p and type(p.getY) == "function" and tonumber(p:getY()) or nil
        if not px or not py then return end
        local list = sp.QueryNPCs(px, py, r) or {}
        for i = 1, #list do
            if #out >= limit then break end
            local rec = list[i]
            if type(rec) == "table" and rec.id ~= nil and not seen[rec.id] then
                seen[rec.id] = true
                out[#out + 1] = rec
            end
        end
    end)
    return out
end

local function runHelicopterCheck(now)
    if PNC.WorldKnowledge and type(PNC.WorldKnowledge.ObserveHelicopterEpisode) == "function" then
        local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
            and PNC.Core.NowWorldAgeHours() or nil
        local heliRes = PNC.WorldKnowledge.ObserveHelicopterEpisode(worldHours)
        if type(heliRes) == "table" then
            if heliRes.action == "started" then
                Beats.EmitForNearbyGroups("environment.helicopter_start", {
                    x = heliRes.x, y = heliRes.y, factID = heliRes.factID,
                }, now, 28, 3)
            elseif heliRes.action == "ended" then
                Beats.EmitForNearbyGroups("environment.helicopter_ended", {
                    x = heliRes.x, y = heliRes.y, factID = heliRes.factID,
                }, now, 28, 3)
            end
        end
    end
end

-- Native Events.EveryTenMinutes handler: owns non-event periodic world checks
-- (water shutoff, exposure dwell/relief, state watchers, helicopter state).
function Beats.OnEveryTenMinutes(now)
    now = nowMs(now)
    local frame = resetEnvFrame(now)
    if type(Beats.CheckUtilities) == "function" then
        Beats.CheckUtilities(now, { waterOnly = true })
    end
    runHelicopterCheck(now)
    ensureEnvFrameWeather()
    local wxEmitted = false
    if type(Beats.CheckWeatherAndExposure) == "function" then
        wxEmitted = Beats.CheckWeatherAndExposure(now, frame) == true
    end
    local watcherEmitted = false
    if type(Beats.CheckStateWatchers) == "function" then
        watcherEmitted = Beats.CheckStateWatchers(now, frame, { cadence = "slow" }) == true
    end
    return wxEmitted or watcherEmitted
end

if Events and Events.EveryTenMinutes and type(Events.EveryTenMinutes.Add) == "function"
    and not Beats._EveryTenMinutesHooked
then
    Events.EveryTenMinutes.Add(function() Beats.OnEveryTenMinutes() end)
    Beats._EveryTenMinutesHooked = true
end

-- Lightweight local-bubble ambient heartbeat (zero per-tick closures, no 9-task
-- carousel starvation, no LastWeather ~= nil startup deadlock).
function Beats.CheckEnvironment(now)
    now = nowMs(now)
    if now < (tonumber(Beats.NextEnvCheckAt) or 0) then return false end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local intervalMs = ENV_CHECK_INTERVAL_MS
    if Dir then
        if type(Dir.GetSandboxTuning) == "function" then
            local tuning = Dir.GetSandboxTuning()
            if tuning and tonumber(tuning.envCheckIntervalMs) then
                intervalMs = tonumber(tuning.envCheckIntervalMs)
            end
        end
        if type(Dir.SyncClientCadence) == "function" then
            Dir.SyncClientCadence()
        end
    end
    Beats.NextEnvCheckAt = now + intervalMs

    local frame = resetEnvFrame(now)
    if type(Beats.CheckHouseAlarmEnded) == "function" then
        Beats.CheckHouseAlarmEnded(now)
    end
    if type(Beats.CheckLeaderMoodlesAndKnoxFX) == "function" then
        Beats.CheckLeaderMoodlesAndKnoxFX(now)
    end
    ensureEnvFrameWeather()
    local fastEmitted = false
    if type(Beats.CheckWeatherAndExposure) == "function" then
        fastEmitted = Beats.CheckWeatherAndExposure(now, frame, { weatherOnly = true }) == true
    end
    if type(Beats.CheckStateWatchers) == "function" then
        if Beats.CheckStateWatchers(now, frame, { cadence = "fast" }) == true then
            fastEmitted = true
        end
    end
    if PNC.CoPresenceService and type(PNC.CoPresenceService.TryTriggerAmbientBubble) == "function" then
        PNC.CoPresenceService.TryTriggerAmbientBubble(now)
    end
    if type(Beats.CheckNearbyWorldObjects) == "function" then
        Beats.CheckNearbyWorldObjects(now)
    end
    if type(Beats.MaybeLogPeriodicAuditSnapshot) == "function" then
        Beats.MaybeLogPeriodicAuditSnapshot("env_check", now)
    end
    return fastEmitted
end

Beats.RegisterHook("environment.weather_rain", {
    eventTypes = { "environment.weather_changed" },
    priority = 30,
    cooldownMs = 0,
    evaluate = function(_, payload, ctx)
        local w = tostring(payload.weather or (ctx.env and ctx.env.weather) or "")
        if w ~= "rain" and w ~= "storm" and w ~= "thunderstorm" and w ~= "tropical_storm" then return nil end
        local isStorm = w == "storm" or w == "thunderstorm" or w == "tropical_storm"
        local prefix = isStorm and "weather_storm" or "weather_rain"
        local a, b = payload.anchor or payload.speaker, payload.partner or payload.addressee
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "weather:" .. w .. ":" .. tostring(payload.groupIndex or 1),
            family = isStorm and "environment_weather_storm" or "environment_weather_rain",
            poolID = "semantic.world.weather.rain",
            eventType = "world_weather_beat",
            domain = "weather",
            channel = "weather",
            topic = "weather",
            openAct = "REACT",
            replyAct = "REACT",
            openRole = prefix .. "_open",
            replyRole = prefix .. "_reply",
            chimeRole = prefix .. "_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = isStorm and 33 or 30,
            delayMs = 900,
            chimeDelayMs = 2100,
            offerIDs = (not b) and { "weather.find_shelter", "weather.keep_moving" } or nil,
        })
    end,
})

local function faceLiveNPC(record, x, y)
    if type(record) ~= "table" or not x or not y then return end
    local body = record.zombie or (PNC.Registry and PNC.Registry.GetZombie
        and PNC.Registry.GetZombie(record.id)) or nil
    if body and type(body.faceLocation) == "function" then
        body:faceLocation(x, y)
    end
end

local function compareChattinessEntry(e1, e2)
    if e1.chattiness ~= e2.chattiness then return e1.chattiness > e2.chattiness end
    return e1.id < e2.id
end

local function sortList(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    if PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, cmp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

function Beats.EmitForNearbyGroups(eventName, basePayload, now, radius, maxGroups)
    now = nowMs(now)
    basePayload = type(basePayload) == "table" and basePayload or {}
    local groups
    if basePayload.x ~= nil and basePayload.y ~= nil and basePayload.usePlayerProximity ~= true then
        groups = Beats.FindCalmGroupsNearPoint(basePayload.x, basePayload.y, radius or 28, now, maxGroups or 3, basePayload.allowAlerted == true)
    else
        groups = findCalmGroupsNearPlayer(now, maxGroups or 3, radius or 20, basePayload.allowAlerted == true)
    end
    if #groups == 0 then return false, "no_calm_speaker", 0 end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local emitted = 0
    local firstTid = nil
    for gi = 1, #groups do
        local rawMembers = groups[gi].members
        local members = rawMembers
        if Dir and type(Dir.ResolveVoiceProfile) == "function" and #rawMembers > 1 then
            local ranked = {}
            for mi = 1, #rawMembers do
                local m = rawMembers[mi]
                local profile = Dir.ResolveVoiceProfile(m, now)
                ranked[mi] = {
                    member = m,
                    chattiness = (profile and profile.chattiness) or 1.0,
                    id = tostring(m and m.id or ""),
                }
            end
            sortList(ranked, compareChattinessEntry)
            members = {}
            for mi = 1, #ranked do members[mi] = ranked[mi].member end
        end
        local a, b, c = members[1], members[2], members[3]
        if a then
            if basePayload.x and basePayload.y then
                faceLiveNPC(a, basePayload.x, basePayload.y)
                if b then faceLiveNPC(b, basePayload.x, basePayload.y) end
                if c then faceLiveNPC(c, basePayload.x, basePayload.y) end
            end
            local payload = {}
            for k, v in pairs(basePayload) do payload[k] = v end
            payload.anchor = a
            payload.speaker = a
            payload.partner = b
            payload.third = c
            payload.openingDelayMs = (gi - 1) * 1800
            payload.groupIndex = gi
            local ok, tid = Beats.Emit(eventName, payload, now)
            if ok then
                emitted = emitted + 1
                if not firstTid then firstTid = tid end
                if Dir and type(Dir.RecordStoryMoment) == "function" then
                    if eventName == "environment.house_alarm_ended" then
                        Dir.RecordStoryMoment(groups[gi].teamKey, {
                            kind = "house_alarm_ended",
                            topic = "post_alarm",
                            actorId = a.id,
                            salience = 76,
                            valence = -1,
                            ttlMs = 300000,
                        }, now)
                    elseif eventName == "environment.helicopter_ended" then
                        Dir.RecordStoryMoment(groups[gi].teamKey, {
                            kind = "chopper_ended",
                            topic = "post_chopper",
                            actorId = a.id,
                            salience = 84,
                            valence = -1,
                            ttlMs = 360000,
                        }, now)
                    end
                end
            end
        end
    end
    return emitted > 0, firstTid or "no_beat_selected", emitted
end

do
    local WorldEvents = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment_WorldEvents"
    WorldEvents.attach(Beats, {
        nowMs = nowMs,
        findCalmSpeakerNearPoint = findCalmSpeakerNearPoint,
        findCalmSpeakerNearPlayer = findCalmSpeakerNearPlayer,
        faceLiveNPC = faceLiveNPC,
    })
end

return Beats
