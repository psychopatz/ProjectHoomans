-- Same-day electricity and water shutoff beat hooks.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local lastPowerState = nil
local lastWaterState = nil
local emittedPowerDay = nil
local emittedWaterDay = nil

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function makeUtilityHook(id, eventName, openRole, replyRole, chimeRole, fam, refPrefix)
    Beats.RegisterHook(id, {
        eventTypes = { eventName },
        priority = 36,
        cooldownMs = 0,
        evaluate = function(_, payload)
            local a = payload.anchor or payload.speaker
            local b = payload.partner or payload.addressee
            if type(Beats.BuildWorldThread) ~= "function" then return nil end
            return Beats.BuildWorldThread(a, b, {
                refPrefix = refPrefix .. ":" .. tostring(payload.groupIndex or 1),
                family = fam,
                poolID = "semantic.world.utility.outage",
                eventType = "world_event_beat",
                domain = "world",
                channel = "world",
                topic = "world_event",
                openAct = "REACT",
                replyAct = "REACT",
                openRole = openRole,
                replyRole = replyRole,
                chimeRole = chimeRole,
                third = payload.third,
                openingDelayMs = payload.openingDelayMs,
                priority = 36,
                delayMs = 1100,
                chimeDelayMs = 2400,
            })
        end,
    })
end

makeUtilityHook(
    "environment.power_shutoff",
    "environment.power_shutoff",
    "power_shutoff_open",
    "power_shutoff_reply",
    "power_shutoff_chime",
    "world_power_shutoff",
    "world:power_shutoff"
)

makeUtilityHook(
    "environment.water_shutoff",
    "environment.water_shutoff",
    "water_shutoff_open",
    "water_shutoff_reply",
    "water_shutoff_chime",
    "world_water_shutoff",
    "world:water_shutoff"
)

local function tryEmitUtilityEvent(eventName, day, env, now)
    if type(Beats.EmitForNearbyGroups) == "function" then
        return Beats.EmitForNearbyGroups(eventName, {
            currentDay = day,
            env = env,
            usePlayerProximity = true,
        }, now, 18, 2)
    end
    local a, b = nil, nil
    if type(Beats.FindCalmSpeakerNearPlayer) == "function" then
        a, b = Beats.FindCalmSpeakerNearPlayer(now)
    elseif type(Beats.FindCalmPairNearPlayer) == "function" then
        a, b = Beats.FindCalmPairNearPlayer(now)
    end
    if not a then
        return false
    end
    return Beats.Emit(eventName, {
        currentDay = day,
        anchor = a,
        partner = b,
        env = env,
    }, now)
end

local function syncCoreUtilities()
    local adapter = PsychopatzCore and PsychopatzCore.WorldEventAdapter or nil
    if type(adapter) == "table" and type(adapter.ObserveUtilities) == "function" then
        adapter.ObserveUtilities()
    end
end

function Beats.CheckUtilities(now, opts)
    now = nowMs(now)
    opts = type(opts) == "table" and opts or nil
    syncCoreUtilities()
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if not BC or type(BC.GetWorldUtilities) ~= "function" then
        return false
    end
    local u = BC.GetWorldUtilities(now)
    if type(u) ~= "table" then
        return false
    end
    local day = tonumber(u.currentDay) or 0
    local emitted = false

    if not (opts and opts.waterOnly == true) then
        local powerFell = (lastPowerState == true and u.powerOn == false)
            or (u.powerOutToday == true)
        lastPowerState = u.powerOn
        if powerFell and emittedPowerDay ~= day then
            local ok = tryEmitUtilityEvent("environment.power_shutoff", day, u, now)
            if ok then
                emittedPowerDay = day
                emitted = true
            end
        end
    end

    if not (opts and opts.powerOnly == true) then
        local waterFell = (lastWaterState == true and u.waterOn == false)
            or (u.waterOutToday == true)
        lastWaterState = u.waterOn
        if waterFell and emittedWaterDay ~= day then
            local ok = tryEmitUtilityEvent("environment.water_shutoff", day, u, now)
            if ok then
                emittedWaterDay = day
                emitted = true
            end
        end
    end

    return emitted
end

function Beats.ResetUtilitiesRuntime()
    lastPowerState = nil
    lastWaterState = nil
    emittedPowerDay = nil
    emittedWaterDay = nil
end

function Beats.GetUtilitiesAuditState()
    return {
        lastPowerState = lastPowerState,
        lastWaterState = lastWaterState,
        emittedPowerDay = emittedPowerDay,
        emittedWaterDay = emittedWaterDay,
    }
end

function Beats.OnElectricityChangedSignal(sig, at)
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    local now = nowMs(at)
    syncCoreUtilities()
    if BC and type(BC.GetWorldUtilities) == "function" then
        BC.GetWorldUtilities(now, true)
        return Beats.CheckUtilities(now, { powerOnly = true })
    end
    -- Fallback when BeatContext is unavailable: only fire on a verified
    -- true -> false transition (never fabricate lastPowerState=true on reload,
    -- since IsoGenerator toggles fire OnElectricityChanged days after shutoff).
    if type(sig) == "table" and sig.hydroPowerOn ~= nil then
        local powerOn = sig.hydroPowerOn == true
        local powerFell = (lastPowerState == true and powerOn == false)
        lastPowerState = powerOn
        if powerFell then
            local day = math.floor((tonumber(sig.worldAgeHours) or 0) / 24)
            if emittedPowerDay ~= day then
                local emitted = tryEmitUtilityEvent("environment.power_shutoff", day, { powerOn = false, currentDay = day }, now)
                if emitted then
                    emittedPowerDay = day
                    return true
                end
            end
        end
    end
    return false
end

local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
if signals and type(signals.Subscribe) == "function" and not Beats._UtilitiesElectricityHooked then
    signals.Subscribe("ELECTRICITY_CHANGED", "pnc.beats.utilities", Beats.OnElectricityChangedSignal, 40)
    Beats._UtilitiesElectricityHooked = true
elseif Events and Events.OnElectricityChanged and not Beats._UtilitiesElectricityHooked then
    Events.OnElectricityChanged.Add(function(sq) Beats.OnElectricityChangedSignal(sq) end)
    Beats._UtilitiesElectricityHooked = true
end

return Beats
