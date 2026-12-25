-- Helicopter, shelter, player-sight, and meta ambient world-event hooks for DialogueBeats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local WorldEvents = {}

local META_AMBIENT_TOPICS = {
    MetaAssaultRifle1 = "meta_gunshot",
    MetaPistol1 = "meta_gunshot",
    MetaPistol2 = "meta_gunshot",
    MetaPistol3 = "meta_gunshot",
    MetaShotgun1 = "meta_gunshot",
    MetaScream = "meta_scream",
    chopper = "helicopter_event",
}

local META_CATEGORY_TOPICS = {
    scream = "meta_scream",
    gunshot = "meta_gunshot",
    helicopter = "helicopter_event",
}

local function tryStartHelicopterSession(storyID, topic, payload)
    local svc = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if not svc or type(svc.StartCircle) ~= "function" then return false end
    local a = payload.anchor or payload.speaker
    if type(a) ~= "table" or a.alive == false then return false end
    local parts = { a }
    if type(payload.partner) == "table" and payload.partner.alive ~= false then
        parts[#parts + 1] = payload.partner
    end
    if type(payload.third) == "table" and payload.third.alive ~= false then
        parts[#parts + 1] = payload.third
    end
    local ok = svc.StartCircle({
        storyID = storyID,
        topic = topic,
        subject = "HELICOPTER",
        urgent = true,
        maxTurns = 4,
        participants = parts,
        location = payload.locationLabel or a.roomName or a.zoneName or "nearby",
        tokens = {
            ["scene.location"] = payload.locationLabel or a.roomName or a.zoneName or "nearby",
        },
    })
    return ok == true
end

local function isAnyPlayerWithin(x, y, maxDist)
    local core = PNC and PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return false end
    local rSq = (tonumber(maxDist) or 700) ^ 2
    local near = false
    core.ForEachPlayer(function(p)
        if near or not p then return end
        local px = p.getX and tonumber(p:getX())
        local py = p.getY and tonumber(p:getY())
        if px and py then
            local dx, dy = px - x, py - y
            if (dx * dx + dy * dy) <= rSq then near = true end
        end
    end)
    return near
end

local function resolveMetaAmbientTopic(name, category)
    local raw = tostring(name or "")
    local exact = META_AMBIENT_TOPICS[raw]
    if exact then return exact end
    local catTopic = META_CATEGORY_TOPICS[tostring(category or "")]
    if catTopic then return catTopic end
    local lower = string.lower(raw)
    if lower == "" then return nil end
    if string.find(lower, "scream", 1, true)
        or string.find(lower, "eaten", 1, true)
        or string.find(lower, "woman", 1, true)
    then
        return "meta_scream"
    end
    if string.find(lower, "gun", 1, true)
        or string.find(lower, "shot", 1, true)
        or string.find(lower, "pistol", 1, true)
        or string.find(lower, "rifle", 1, true)
    then
        return "meta_gunshot"
    end
    if string.find(lower, "chopper", 1, true)
        or string.find(lower, "heli", 1, true)
    then
        return "helicopter_event"
    end
    return nil
end

function WorldEvents.attach(Beats, deps)
    local nowMs = deps.nowMs
    local findCalmSpeakerNearPoint = deps.findCalmSpeakerNearPoint
    local findCalmSpeakerNearPlayer = deps.findCalmSpeakerNearPlayer
    local faceLiveNPC = deps.faceLiveNPC

    Beats.RegisterHook("environment.helicopter_start", {
        eventTypes = { "environment.helicopter_start" },
        priority = 46,
        cooldownMs = 0,
        evaluate = function(_, payload)
            local a = payload.anchor or payload.speaker
            if type(a) ~= "table" or a.alive == false then return nil end
            if tryStartHelicopterSession("convo.event.helicopter_start", "helicopter_event", payload) then
                return nil
            end
            return Beats.BuildWorldThread(a, payload.partner, {
                refPrefix = "world:chopper_start:" .. tostring(payload.groupIndex or 1),
                lane = "scene",
                sceneKey = "scene:helicopter_start:" .. tostring(payload.groupIndex or 1),
                sceneLockMs = 15000,
                sceneMinPriority = 75,
                family = "world_chopper_start",
                poolID = "semantic.world.chopper.react",
                eventType = "world_event_beat",
                domain = "world",
                channel = "world",
                topic = "helicopter_event",
                openAct = "WARN",
                replyAct = "REACT",
                openRole = "chopper_start_open",
                replyRole = "chopper_start_reply",
                chimeRole = "chopper_start_chime",
                third = payload.third,
                openingDelayMs = payload.openingDelayMs,
                priority = 46,
                delayMs = 950,
                chimeDelayMs = 2100,
                offerIDs = (not payload.partner) and { "alarm.move_out", "alarm.hold_ground" } or nil,
            })
        end,
    })

    Beats.RegisterHook("environment.helicopter_ended", {
        eventTypes = { "environment.helicopter_ended" },
        priority = 44,
        cooldownMs = 0,
        evaluate = function(_, payload)
            local a = payload.anchor or payload.speaker
            if type(a) ~= "table" or a.alive == false then return nil end
            if tryStartHelicopterSession("convo.event.helicopter_ended", "helicopter_ended", payload) then
                return nil
            end
            return Beats.BuildWorldThread(a, payload.partner, {
                refPrefix = "world:chopper_ended:" .. tostring(payload.groupIndex or 1),
                lane = "scene",
                sceneKey = "scene:helicopter_ended:" .. tostring(payload.groupIndex or 1),
                sceneLockMs = 12000,
                sceneMinPriority = 75,
                family = "world_chopper_ended",
                poolID = "semantic.world.chopper.react",
                eventType = "world_event_beat",
                domain = "world",
                channel = "world",
                topic = "helicopter_ended",
                openAct = "REACT",
                replyAct = "REACT",
                openRole = "chopper_ended_open",
                replyRole = "chopper_ended_reply",
                chimeRole = "chopper_ended_chime",
                third = payload.third,
                openingDelayMs = payload.openingDelayMs,
                priority = 44,
                delayMs = 1050,
                chimeDelayMs = 2250,
            })
        end,
    })

    Beats.RegisterHook("ambient.chopper_shelter.enter", {
        eventTypes = { "ambient.chopper_shelter.enter" },
        priority = 45,
        cooldownMs = 45000,
        evaluate = function(_, payload, ctx)
            local a = payload.speaker or payload.anchor
            if type(a) ~= "table" or a.alive == false then return nil end
            local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
            if b == a then b = nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = "chopper_shelter_enter",
                family = "ambient_chopper_shelter_enter",
                poolID = "semantic.ambient.chopper_shelter.enter",
                eventType = "ambient_chopper_shelter_enter",
                domain = "world",
                topic = "chopper_shelter",
                openRole = "open",
                replyRole = "reply",
                priority = 45,
            })
        end,
    })

    Beats.RegisterHook("ambient.chopper_shelter.clear", {
        eventTypes = { "ambient.chopper_shelter.clear" },
        priority = 43,
        cooldownMs = 45000,
        evaluate = function(_, payload, ctx)
            local a = payload.speaker or payload.anchor
            if type(a) ~= "table" or a.alive == false then return nil end
            local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
            if b == a then b = nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = "chopper_shelter_clear",
                family = "ambient_chopper_shelter_clear",
                poolID = "semantic.ambient.chopper_shelter.clear",
                eventType = "ambient_chopper_shelter_clear",
                domain = "world",
                topic = "chopper_shelter",
                openRole = "open",
                replyRole = "reply",
                priority = 43,
            })
        end,
    })

    Beats.RegisterHook("ambient.rain_shelter.enter", {
        eventTypes = { "ambient.rain_shelter.enter" },
        priority = 32,
        cooldownMs = 90000,
        evaluate = function(_, payload, ctx)
            local a = payload.speaker or payload.anchor
            if type(a) ~= "table" or a.alive == false then return nil end
            local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
            if b == a then b = nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = "rain_shelter_enter",
                family = "ambient_rain_shelter_enter",
                poolID = "semantic.ambient.rain_shelter.enter",
                eventType = "ambient_rain_shelter_enter",
                domain = "weather",
                topic = "rain_shelter",
                openRole = "open",
                replyRole = "reply",
                priority = 32,
            })
        end,
    })

    Beats.RegisterHook("ambient.rain_shelter.clear", {
        eventTypes = { "ambient.rain_shelter.clear" },
        priority = 32,
        cooldownMs = 90000,
        evaluate = function(_, payload, ctx)
            local a = payload.speaker or payload.anchor
            if type(a) ~= "table" or a.alive == false then return nil end
            local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
            if b == a then b = nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = "rain_shelter_clear",
                family = "ambient_rain_shelter_clear",
                poolID = "semantic.ambient.rain_shelter.clear",
                eventType = "ambient_rain_shelter_clear",
                domain = "weather",
                topic = "rain_shelter",
                openRole = "open",
                replyRole = "reply",
                priority = 32,
            })
        end,
    })

    Beats.RegisterHook("ambient.world_event.react", {
        eventTypes = { "ambient.world_event.react" },
        priority = 42,
        cooldownMs = 45000,
        evaluate = function(_, payload)
            local a = payload.speaker or payload.anchor
            local b = payload.partner
            if type(a) ~= "table" or a.alive == false then return nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = "world_event_react",
                family = "ambient_world_event_react",
                poolID = "semantic.ambient.world_event.react",
                eventType = "ambient_world_event_react",
                domain = "world",
                topic = tostring(payload.topic or "world_event"),
                openRole = "open",
                replyRole = "reply",
                priority = 42,
            })
        end,
    })

    Beats.RegisterHook("ambient.player_sight", {
        eventTypes = { "ambient.player_sight" },
        priority = 36,
        cooldownMs = 60000,
        evaluate = function(_, payload)
            local a = payload.speaker or payload.anchor
            if type(a) ~= "table" or a.alive == false then return nil end
            return Beats.BuildWorldThread(a, nil, {
                refPrefix = "player_sight",
                family = "ambient_player_sight",
                poolID = "semantic.ambient.player_sight",
                eventType = "ambient_player_sight",
                domain = "social",
                topic = tostring(payload.topic or "unarmed"),
                priority = 36,
                tokens = payload.playerName and { ["listener.name"] = payload.playerName } or nil,
            })
        end,
    })

    function Beats.OnWorldEventNearNPCs(eventSpec, now)
        local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
        if type(eventSpec) ~= "table" then return false end
        now = nowMs(now)
        local x = tonumber(eventSpec.x)
        local y = tonumber(eventSpec.y)
        if not x or not y then return false end
        local a, b
        if eventSpec.usePlayerProximity == true then
            if not isAnyPlayerWithin(x, y, tonumber(eventSpec.hearingRadius) or 700) then
                if audit then
                    Beats.AuditLog("world_event_near_npcs", {
                        "topic=" .. tostring(eventSpec.topic or "world_event"),
                        "x=" .. tostring(math.floor(x)),
                        "y=" .. tostring(math.floor(y)),
                        "ok=false",
                        "reason=out_of_hearing_radius",
                    })
                end
                return false
            end
            a, b = findCalmSpeakerNearPlayer(now)
            if not a and eventSpec.allowFollowingWitnesses == true
                and type(Beats.GetPlayerBubbleWitnesses) == "function"
            then
                local witnesses = Beats.GetPlayerBubbleWitnesses(now, 18) or {}
                for i = 1, #witnesses do
                    local w = witnesses[i]
                    local rt = type(w) == "table" and type(w.runtime) == "table" and w.runtime or nil
                    local inCombat = rt and (rt.combatTarget ~= nil or rt.target ~= nil or now < (tonumber(rt.inCombatUntil) or 0))
                    if type(w) == "table" and w.alive ~= false and not inCombat then
                        if not a then
                            a = w
                        elseif not b and w ~= a then
                            b = w
                            break
                        end
                    end
                end
            end
        else
            a, b = findCalmSpeakerNearPoint(x, y, tonumber(eventSpec.radius) or 28, now)
        end
        if not a then
            if audit then
                Beats.AuditLog("world_event_near_npcs", {
                    "topic=" .. tostring(eventSpec.topic or "world_event"),
                    "x=" .. tostring(math.floor(x)),
                    "y=" .. tostring(math.floor(y)),
                    "ok=false",
                    "reason=no_calm_speaker",
                })
            end
            return false
        end
        faceLiveNPC(a, x, y)
        if b then faceLiveNPC(b, x, y) end
        local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if wkg and type(wkg.Acquire) == "function" and eventSpec.factID then
            wkg.Acquire(a.actorID or a.id, eventSpec.factID, { provenance = "environmental" })
            if b then
                wkg.Acquire(b.actorID or b.id, eventSpec.factID, { provenance = "environmental" })
            end
        end
        local ok, res = Beats.Emit("ambient.world_event.react", {
            speaker = a,
            partner = b,
            topic = eventSpec.topic or "world_event",
            x = x,
            y = y,
        }, now)
        if audit then
            Beats.AuditLog("world_event_near_npcs", {
                "topic=" .. tostring(eventSpec.topic or "world_event"),
                "x=" .. tostring(math.floor(x)),
                "y=" .. tostring(math.floor(y)),
                "anchor=" .. tostring(a.id or ""),
                "partner=" .. tostring(b and b.id or "nil"),
                "ok=" .. tostring(ok == true),
                "result=" .. tostring(res or "nil"),
            })
        end
        return ok, res
    end

    local okMetaRouter, MetaEventRouter = pcall(require, "PNC/ConvoEngine/Beats/PNC_SemanticMetaEventRouter")
    if not okMetaRouter or type(MetaEventRouter) ~= "table" then
        MetaEventRouter = PNC and PNC.ConvoEngine and PNC.ConvoEngine.MetaEventRouter or nil
    end

    local function onMetaAmbientSound(name, x, y, category)
        if MetaEventRouter and type(MetaEventRouter.HandleAmbientMetaSound) == "function" then
            return MetaEventRouter.HandleAmbientMetaSound(name, x, y, category)
        end
        local topic = resolveMetaAmbientTopic(name, category)
        if not topic then return end
        Beats.OnWorldEventNearNPCs({
            topic = topic,
            x = x,
            y = y,
            hearingRadius = 700,
            usePlayerProximity = true,
            allowFollowingWitnesses = true,
        }, nil)
    end

    local engineSignals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if not engineSignals then
        local ok, mod = pcall(require, "PsychopatzCore/Events/PC_EngineSignals")
        if ok and type(mod) == "table" then engineSignals = mod end
    end
    if engineSignals and type(engineSignals.Subscribe) == "function"
        and not Beats._MetaAmbientSoundHooked
    then
        engineSignals.Subscribe("AMBIENT_META", "pnc.dialogue_beats.ambient_meta", function(sig)
            if type(sig) ~= "table" then return end
            onMetaAmbientSound(sig.soundName, sig.x, sig.y, sig.category)
        end, 30)
        Beats._MetaAmbientSoundHooked = true
    end
end

return WorldEvents
