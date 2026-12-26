-- House alarm world/ambient sound beat hook.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local ALARM_DEDUPE_MS = 65000
local ALARM_RETRY_MS = 3000
local ALARM_SILENCE_END_MS = 7000
local ALARM_AMBIENT_DURATION_MS = 50000
local ALARM_BUCKET_TILES = 16
local ALARM_HEAR_RADIUS = 80
local MAX_BUCKETS = 32

local seenBuckets = {}
local seenBucketCount = 0
local retryBuckets = {}
local retryBucketCount = 0
local activeAlarms = {}
local activeAlarmCount = 0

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

local function bucketKey(x, y)
    local bx = math.floor(x / ALARM_BUCKET_TILES)
    local by = math.floor(y / ALARM_BUCKET_TILES)
    return tostring(bx) .. ":" .. tostring(by)
end

local function isBucketRecent(map, key, now, windowMs)
    local last = map[key]
    return last ~= nil and now >= last and (now - last) < windowMs
end

local function markBucket(map, count, key, now)
    if map[key] == nil then
        count = count + 1
        if count > MAX_BUCKETS then
            map = {}
            count = 1
        end
    end
    map[key] = now
    return map, count
end

function Beats.GetHouseAlarmAuditState()
    return {
        dedupeMs = ALARM_DEDUPE_MS,
        retryMs = ALARM_RETRY_MS,
        hearRadius = ALARM_HEAR_RADIUS,
        bucketTiles = ALARM_BUCKET_TILES,
        seenBucketCount = seenBucketCount,
        retryBucketCount = retryBucketCount,
    }
end

local function resolveAlarmLocation(nx, ny, nz)
    local callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
    if not callout then
        local ok, mod = pcall(require, "PsychopatzCore/Spatial/PsychopatzLocationCallout")
        if ok and type(mod) == "table" then callout = mod end
    end
    if not callout then return nil end
    if type(callout.ResolveSpot) == "function" then
        local spot = callout.ResolveSpot(nx, ny, nz or 0, { isIndoors = true })
        if type(spot) == "table" and type(spot.phrase) == "string" and spot.phrase ~= "" then
            return spot.phrase
        end
    end
    if type(callout.Resolve) == "function" then
        local info = callout.Resolve(nx, ny)
        if type(info) == "table" and type(info.poi) == "string" and info.poi ~= "" then
            return "over at " .. info.poi
        end
    end
    return nil
end

function Beats.OnHouseAlarmSignal(x, y, z, now)
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    local nx = tonumber(x)
    local ny = tonumber(y)
    if not nx or not ny then
        if audit then
            Beats.AuditLog("house_alarm_signal", {
                "x=" .. tostring(x),
                "y=" .. tostring(y),
                "ok=false",
                "reason=alarm_position_invalid",
            })
        end
        return false, "alarm_position_invalid"
    end
    now = nowMs(now)
    local key = bucketKey(nx, ny)
    if activeAlarms[key] then
        activeAlarms[key].lastPulseAt = now
    end
    if isBucketRecent(seenBuckets, key, now, ALARM_DEDUPE_MS) then
        if audit then
            Beats.AuditLog("house_alarm_signal", {
                "x=" .. tostring(math.floor(nx)),
                "y=" .. tostring(math.floor(ny)),
                "bucket=" .. key,
                "ok=false",
                "reason=alarm_deduped",
            })
        end
        return false, "alarm_deduped"
    end
    if isBucketRecent(retryBuckets, key, now, ALARM_RETRY_MS) then
        return false, "alarm_retry_cooldown"
    end
    if type(Beats.IsNearAnyPlayer) == "function"
        and not Beats.IsNearAnyPlayer(nx, ny, ALARM_HEAR_RADIUS)
    then
        return false, "alarm_out_of_player_range"
    end
    local coreAdapter = PsychopatzCore and PsychopatzCore.WorldEventAdapter or nil
    if type(coreAdapter) == "table" and type(coreAdapter.OnAmbientSound) == "function" then
        coreAdapter.OnAmbientSound("burglar2", nx, ny)
    end
    local alarmLoc = resolveAlarmLocation(nx, ny, tonumber(z) or 0)
    local ok, result, groupCount = false, "no_calm_speaker", 0
    local sessSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if sessSvc and type(sessSvc.StartCircle) == "function"
        and type(Beats.FindCalmGroupsNearPlayer) == "function"
    then
        local groups = Beats.FindCalmGroupsNearPlayer(now, 1, 20, true)
        local g = type(groups) == "table" and groups[1] or nil
        local members = type(g) == "table" and type(g.members) == "table" and g.members or nil
        if members and #members >= 2 then
            local parts = {}
            for i = 1, math.min(3, #members) do
                if type(members[i]) == "table" and members[i].alive ~= false then
                    parts[#parts + 1] = members[i]
                end
            end
            if #parts >= 2 then
                local started = sessSvc.StartCircle({
                    storyID = "convo.event.house_alarm",
                    topic = "house_alarm",
                    subject = "HOUSE_ALARM",
                    urgent = true,
                    maxTurns = 4,
                    participants = parts,
                    location = alarmLoc or parts[1].roomName or parts[1].zoneName or "nearby",
                    tokens = {
                        ["scene.location"] = alarmLoc or parts[1].roomName or parts[1].zoneName or "nearby",
                    },
                })
                if started == true then
                    ok, result, groupCount = true, "convo.event.house_alarm", 1
                end
            end
        end
    end
    if not ok then
        if type(Beats.EmitForNearbyGroups) == "function" then
            ok, result, groupCount = Beats.EmitForNearbyGroups("environment.house_alarm", {
                x = nx,
                y = ny,
                z = tonumber(z) or 0,
                locationLabel = alarmLoc,
                usePlayerProximity = true,
                allowAlerted = true,
                allowInCombat = true,
            }, now, 20, 3)
        else
            local anchor, partner = nil, nil
            if type(Beats.FindCalmSpeakerNearPoint) == "function" then
                anchor, partner = Beats.FindCalmSpeakerNearPoint(nx, ny, ALARM_HEAR_RADIUS, now)
            end
            if anchor then
                ok, result = Beats.Emit("environment.house_alarm", {
                    x = nx, y = ny, z = tonumber(z) or 0, locationLabel = alarmLoc, anchor = anchor, partner = partner,
                }, now)
                groupCount = ok and 1 or 0
            end
        end
    end
    if ok then
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if Dir and type(Dir.RecordStoryMoment) == "function" then
            Dir.RecordStoryMoment("world:nearby", {
                kind = "house_alarm",
                topic = "post_house_alarm",
                salience = 76,
                ttlMs = 420000,
            }, now)
        end
        -- Emit a grounded rumor into Core's unified Gossip registry so later
        -- squad banter and DynamicTrading caravans reference the real alarm.
        local coreGossip = PsychopatzCore and PsychopatzCore.Gossip or nil
        if not coreGossip then
            local okG, modG = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzGossip")
            if okG and type(modG) == "table" then coreGossip = modG end
        end
        if coreGossip and type(coreGossip.Emit) == "function" then
            local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
                and tonumber(PNC.Core.NowWorldAgeHours()) or 0
            coreGossip.Emit({
                event = "world.house_alarm",
                topic = "world.house_alarm",
                factID = "world.house_alarm:" .. key .. ":" .. tostring(math.floor(worldHours * 10)),
                timestamp = worldHours,
                ttlHours = 24,
                args = { place = "the next block" },
            })
        end
        seenBuckets, seenBucketCount = markBucket(seenBuckets, seenBucketCount, key, now)
        retryBuckets[key] = nil
        if activeAlarms[key] == nil then
            activeAlarmCount = activeAlarmCount + 1
        end
        activeAlarms[key] = {
            x = nx,
            y = ny,
            z = tonumber(z) or 0,
            startedAt = now,
            lastPulseAt = now,
            expectedEndAt = now + ALARM_AMBIENT_DURATION_MS,
        }
    else
        retryBuckets, retryBucketCount = markBucket(retryBuckets, retryBucketCount, key, now)
    end
    if audit then
        Beats.AuditLog("house_alarm_signal", {
            "x=" .. tostring(math.floor(nx)),
            "y=" .. tostring(math.floor(ny)),
            "bucket=" .. key,
            "hearRadius=" .. tostring(ALARM_HEAR_RADIUS),
            "groups=" .. tostring(groupCount or 0),
            "ok=" .. tostring(ok == true),
            "result=" .. tostring(result or "nil"),
        })
    end
    return ok, result
end

function Beats.CheckHouseAlarmEnded(at)
    if activeAlarmCount <= 0 then return false end
    local now = nowMs(at)
    local endedAny = false
    local doneKeys = {}
    for key, info in pairs(activeAlarms) do
        local silentMs = now - (tonumber(info.lastPulseAt) or now)
        if silentMs >= ALARM_SILENCE_END_MS or now >= (tonumber(info.expectedEndAt) or math.huge) then
            doneKeys[#doneKeys + 1] = key
        end
    end
    for i = 1, #doneKeys do
        local key = doneKeys[i]
        local info = activeAlarms[key]
        activeAlarms[key] = nil
        activeAlarmCount = math.max(0, activeAlarmCount - 1)
        if info and type(Beats.EmitForNearbyGroups) == "function" then
            -- Player is their eyes & ears: anchor alarm-ended reaction on the
            -- player's bubble with shout radius + combat-tolerant eligibility.
            local ok, res, count = Beats.EmitForNearbyGroups("environment.house_alarm_ended", {
                x = info.x,
                y = info.y,
                z = info.z,
                usePlayerProximity = true,
                allowAlerted = true,
                allowInCombat = true,
            }, now, 22, 3)
            if ok then endedAny = true end
            if type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true then
                Beats.AuditLog("house_alarm_ended", {
                    "bucket=" .. tostring(key),
                    "groups=" .. tostring(count or 0),
                    "ok=" .. tostring(ok == true),
                    "result=" .. tostring(res or "nil"),
                })
            end
        end
    end
    return endedAny
end

function Beats.ResetHouseAlarmRuntime()
    seenBuckets = {}
    seenBucketCount = 0
    retryBuckets = {}
    retryBucketCount = 0
    activeAlarms = {}
    activeAlarmCount = 0
end

Beats.RegisterHook("environment.house_alarm", {
    eventTypes = { "environment.house_alarm" },
    priority = 42,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        local b = payload.partner or payload.addressee
        if type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "world:house_alarm:" .. tostring(payload.groupIndex or 1),
            family = "world_house_alarm",
            poolID = "semantic.world.alarm.react",
            eventType = "world_event_beat",
            domain = "world",
            channel = "world",
            topic = "world_event",
            openAct = "WARN",
            replyAct = "REACT",
            openRole = "house_alarm_open",
            replyRole = "house_alarm_reply",
            chimeRole = "house_alarm_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = 42,
            delayMs = 950,
            chimeDelayMs = 2100,
            allowInCombat = true,
            urgent = true,
            interrupt = true,
            acousticClass = "shout",
            witnessRadius = 26,
            tokens = (type(payload.locationLabel) == "string" and payload.locationLabel ~= "")
                and { ["scene.location"] = payload.locationLabel } or nil,
            offerIDs = (not b) and { "alarm.move_out", "alarm.hold_ground" } or nil,
        })
    end,
})

Beats.RegisterHook("environment.house_alarm_ended", {
    eventTypes = { "environment.house_alarm_ended" },
    priority = 40,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        local b = payload.partner or payload.addressee
        if type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "world:house_alarm_ended:" .. tostring(payload.groupIndex or 1),
            family = "world_house_alarm_ended",
            poolID = "semantic.world.alarm.react",
            eventType = "world_event_beat",
            domain = "world",
            channel = "world",
            topic = "world_event",
            openAct = "REACT",
            replyAct = "REACT",
            openRole = "house_alarm_ended_open",
            replyRole = "house_alarm_ended_reply",
            chimeRole = "house_alarm_ended_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = 62,
            delayMs = 1050,
            chimeDelayMs = 2250,
            allowInCombat = true,
            acousticClass = "shout",
            witnessRadius = 26,
        })
    end,
})

local engineSignals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
if not engineSignals then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_EngineSignals")
    if ok and type(mod) == "table" then engineSignals = mod end
end
if engineSignals and type(engineSignals.Subscribe) == "function"
    and not Beats._HouseAlarmSignalHooked
then
    if type(engineSignals.InstallHooks) == "function" then
        engineSignals.InstallHooks()
    end
    engineSignals.Subscribe("HOUSE_ALARM", "pnc.dialogue_beats.house_alarm", function(sig)
        if type(sig) ~= "table" then return end
        if type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true then
            Beats.AuditLog("house_alarm_engine_signal", {
                "origin=" .. tostring(sig.origin or ""),
                "x=" .. tostring(sig.x),
                "y=" .. tostring(sig.y),
                "z=" .. tostring(sig.z or 0),
                "sourceClass=" .. tostring(sig.sourceClass or ""),
            })
        end
        Beats.OnHouseAlarmSignal(sig.x, sig.y, sig.z or 0, nil)
    end, 20)
    Beats._HouseAlarmSignalHooked = true
    Beats._HouseAlarmWorldSoundHooked = true
    Beats._HouseAlarmAmbientSoundHooked = true
end

return Beats
