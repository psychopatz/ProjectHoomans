--[[
    PNC WorldClock — thin delegate to PsychopatzCore.WorldClock.
    Preserves the full PNC.WorldClock surface (including PNC.Core.Now()
    default timestamp resolution) with zero duplicate clock math.
]]

local CoreClock = require "PsychopatzCore/Runtime/PC_WorldClock"

PNC = PNC or {}
PNC.WorldClock = PNC.WorldClock or {}

local Clock = PNC.WorldClock

Clock.CACHE_TTL_MS = CoreClock.CACHE_TTL_MS
Clock.WORK_SECONDS_PER_GAME_HOUR = CoreClock.WORK_SECONDS_PER_GAME_HOUR
Clock.MAX_ABSTRACT_CATCHUP_HOURS = CoreClock.MAX_ABSTRACT_CATCHUP_HOURS
Clock.CAMP_START_HOUR = CoreClock.CAMP_START_HOUR
Clock.SLEEP_CURFEW_HOUR = CoreClock.SLEEP_CURFEW_HOUR
Clock.NIGHT_END_HOUR = CoreClock.NIGHT_END_HOUR
Clock.DAWN_START_HOUR = CoreClock.DAWN_START_HOUR
Clock.DAY_START_HOUR = CoreClock.DAY_START_HOUR
Clock.DUSK_START_HOUR = CoreClock.DUSK_START_HOUR
Clock.NIGHT_START_HOUR = CoreClock.NIGHT_START_HOUR

local function resolveNow(override)
    if override ~= nil then return tonumber(override) or 0 end
    local core = PNC and PNC.Core or nil
    if core and type(core.Now) == "function" then
        return tonumber(core.Now()) or 0
    end
    return nil
end

function Clock.SetTestWorldAgeHours(hours)
    return CoreClock.SetTestWorldAgeHours(hours)
end

function Clock.Invalidate()
    return CoreClock.Invalidate()
end

Clock.Reset = Clock.Invalidate

function Clock.Snapshot(now, force)
    return CoreClock.Snapshot(resolveNow(now), force)
end

function Clock.GetWorldAgeHours(now, force)
    return CoreClock.GetWorldAgeHours(resolveNow(now), force)
end

function Clock.ElapsedWorkSeconds(previousHours, currentHours, previousMs,
    currentMs, maxFallbackSeconds)
    return CoreClock.ElapsedWorkSeconds(previousHours, currentHours,
        previousMs, currentMs, maxFallbackSeconds)
end

function Clock.GetTimeOfDay(now, force)
    return CoreClock.GetTimeOfDay(resolveNow(now), force)
end

function Clock.GetTimeBand(hourOverride, now)
    return CoreClock.GetTimeBand(hourOverride, resolveNow(now))
end

function Clock.IsNightCampHour(hourOverride, now)
    return CoreClock.IsNightCampHour(hourOverride, resolveNow(now))
end

function Clock.IsSleepCurfewHour(hourOverride, now)
    return CoreClock.IsSleepCurfewHour(hourOverride, resolveNow(now))
end

function Clock.NightRemainingHours(hourOverride, now)
    return CoreClock.NightRemainingHours(hourOverride, resolveNow(now))
end

function Clock.NightCycleKey(worldAgeHours, timeOfDay, now)
    return CoreClock.NightCycleKey(worldAgeHours, timeOfDay, resolveNow(now))
end

return Clock
