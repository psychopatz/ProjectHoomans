-- Seeded daily eating, drinking, and sleep windows for roaming ambience.
-- Delegates window computation to PsychopatzCore.Actors.DailyLifecycle so
-- live world NPCs and abstract SquadStage groups follow one schedule table.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local DailyLifecycle = require "PsychopatzCore/Actors/PsychopatzActorDailyLifecycle"

PNC = PNC or {}
PNC.AutonomyExecutors = PNC.AutonomyExecutors or {}
PNC.AutonomyExecutors.RoamAmbient = PNC.AutonomyExecutors.RoamAmbient or {}

local Service = PNC.AutonomyExecutors.RoamAmbient

local function identitySeed(record)
    local identity = record and record.identity or nil
    return record and (record.identitySeed
        or (identity and identity.seed) or record.id) or "roam_ambient"
end

local function phRange(seed, salt, low, high)
    local identity = PNC.Identity
    if identity and type(identity.Range) == "function" then
        return identity.Range(seed, salt, low, high)
    end
    local span = math.max(1, (tonumber(high) or 0) - (tonumber(low) or 0) + 1)
    local numeric = math.abs(math.floor(tonumber(seed) or 1))
    return (tonumber(low) or 0) + (numeric % span)
end

function Service.GetActionPlan(record, hours, timeOfDayOverride)
    hours = tonumber(hours)
        or (Service.GetWorldAgeHours and Service.GetWorldAgeHours() or 0)
    local tod = tonumber(timeOfDayOverride)
    if tod == nil then
        tod = Service.GetTimeOfDay and Service.GetTimeOfDay(hours) or (hours % 24)
    end
    local schedule = Service.ScheduleState(record)
    local opts = {
        lastAttemptKey = schedule and schedule.lastAttemptKey or nil,
        windowHours = tonumber(Service.SCHEDULE_WINDOW_HOURS) or 0.75,
        nightMinRemainingHours = tonumber(Service.NIGHT_MIN_REMAINING_HOURS) or 1,
        sleepWakeOffsetMinutes = tonumber(Service.SLEEP_WAKE_OFFSET_MINUTES) or 25,
        eatSlots = Service.EAT_SLOTS,
        drinkSlots = Service.DRINK_SLOTS,
        rangeFn = phRange,
    }
    return DailyLifecycle.GetScheduleWindow(identitySeed(record), hours, tod, opts)
end

return Service
