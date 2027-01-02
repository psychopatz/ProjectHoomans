-- Eligibility and deterministic time policy for roaming ambience.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AutonomyExecutors = PNC.AutonomyExecutors or {}
PNC.AutonomyExecutors.RoamAmbient = PNC.AutonomyExecutors.RoamAmbient or {}

local Service = PNC.AutonomyExecutors.RoamAmbient
local Core = PNC.Core
local Const = PNC.Const or {}
local ActorControl = PNC.ActorControl
    or require "PNC/Core/ActorControl/PNC_ActorControl"

Service.NextAttemptAt = Service.NextAttemptAt or {}
Service.MIN_IDLE_MS = 1200
Service.ACTION_COOLDOWN_MS = 30000
Service.SCHEDULE_WINDOW_HOURS = 0.75
Service.CAMP_START_HOUR = 19
Service.SLEEP_CURFEW_HOUR = 23
Service.NIGHT_START_HOUR = 19
Service.NIGHT_END_HOUR = 6
Service.NIGHT_MIN_REMAINING_HOURS = 1
Service.SLEEP_WAKE_OFFSET_MINUTES = 25
Service.EAT_SLOTS = Service.EAT_SLOTS or {
    { id = "breakfast", hour = 8.0, offsetMinutes = 35 },
    { id = "lunch", hour = 13.0, offsetMinutes = 35 },
    { id = "dinner", hour = 18.5, offsetMinutes = 35 },
}
Service.DRINK_SLOTS = Service.DRINK_SLOTS or {
    { id = "morning", hour = 10.0, offsetMinutes = 50 },
    { id = "afternoon", hour = 15.0, offsetMinutes = 50 },
    { id = "evening", hour = 20.5, offsetMinutes = 50 },
}

function Service.CurrentTime(value)
    return tonumber(value) or (Core and Core.Now and Core.Now() or 0)
end

function Service.GetWorldAgeHours()
    local clock = PNC.WorldClock
    if clock and type(clock.GetWorldAgeHours) == "function" then
        return clock.GetWorldAgeHours()
    end
    local gameTime = type(getGameTime) == "function" and getGameTime() or nil
    if gameTime and gameTime.getWorldAgeHours then
        return tonumber(gameTime:getWorldAgeHours()) or 0
    end
    return 0
end

function Service.GetTimeOfDay(hoursFallback)
    local clock = PNC.WorldClock
    if clock and type(clock.Snapshot) == "function" then
        local snap = clock.Snapshot()
        if snap and snap.available == true then
            return snap.timeOfDay
        end
    end
    local gameTime = type(getGameTime) == "function" and getGameTime() or nil
    if gameTime and gameTime.getTimeOfDay then
        local tod = tonumber(gameTime:getTimeOfDay())
        if tod ~= nil then
            return tod % 24
        end
    end
    if hoursFallback ~= nil then
        return (tonumber(hoursFallback) or 0) % 24
    end
    return Service.GetWorldAgeHours() % 24
end

function Service.IsNightCampHour(timeOfDay)
    local clock = PNC.WorldClock
    if clock and type(clock.IsNightCampHour) == "function" then
        return clock.IsNightCampHour(timeOfDay)
    end
    local tod = tonumber(timeOfDay)
    if tod == nil then tod = Service.GetTimeOfDay() end
    tod = tod % 24
    local startH = tonumber(Service.CAMP_START_HOUR or Service.NIGHT_START_HOUR) or 19
    local endH = tonumber(Service.NIGHT_END_HOUR) or 6
    return tod >= startH or tod < endH
end

function Service.IsSleepCurfewHour(timeOfDay)
    local clock = PNC.WorldClock
    if clock and type(clock.IsSleepCurfewHour) == "function" then
        return clock.IsSleepCurfewHour(timeOfDay)
    end
    local tod = tonumber(timeOfDay)
    if tod == nil then tod = Service.GetTimeOfDay() end
    tod = tod % 24
    local curfewH = tonumber(Service.SLEEP_CURFEW_HOUR) or 23
    local endH = tonumber(Service.NIGHT_END_HOUR) or 6
    return tod >= curfewH or tod < endH
end

function Service.ScheduleState(record)
    local runtime = record.runtime or {}
    record.runtime = runtime
    runtime.roamAmbientSchedule = runtime.roamAmbientSchedule or {}
    return runtime.roamAmbientSchedule
end

-- Returns true when a live mobile caravan/group member is currently parked at a
-- settlement visit or holding at a rendezvous wait (eligible for scheduled
-- meals, drinks, and night camp without requiring a dedicated roam order).
function Service.IsParkedMobileHold(record)
    if type(record) ~= "table" then return false end
    local runtime = record.runtime
    if runtime and runtime.mobileNoShelterHold == true then return true end
    local aff = record.affiliation
    local factionId = aff and aff.factionID or nil
    if not factionId or not PNC.Factions or type(PNC.Factions.Get) ~= "function" then
        return false
    end
    local faction = PNC.Factions.Get(factionId)
    local mobile = type(faction) == "table" and faction.mobile or nil
    if type(mobile) ~= "table" then return false end
    if type(mobile.visit) == "table" and mobile.visit.active == true then
        return true
    end
    if tostring(mobile.destinationKind or "") == "RENDEZVOUS" then
        local groupId = (aff and aff.groupID) or record.groupId or mobile.groupID
        local group = groupId and PNC.Groups and type(PNC.Groups.Get) == "function"
            and PNC.Groups.Get(groupId) or nil
        if type(group) == "table" and tostring(group.state or "") == "WAITING" then
            return true
        end
        local orderKind = tostring(record.orderSpec and record.orderSpec.kind or "")
        if orderKind == "" or orderKind == tostring(Const.ORDER_GUARD or "guard") then
            return true
        end
    end
    return false
end

function Service.IsRoamOrder(record)
    local order = record and record.orderSpec or nil
    local runtime = record and record.runtime or nil
    local kind = tostring(order and order.kind or "")
    local mode = tostring(order and order.roamMode or "area")
    if kind == tostring(Const.ORDER_CAMP or "camp")
        and order and order.ambientVisit == true
        and PNC.AmbientVisitService
        and PNC.AmbientVisitService.IsActive
        and PNC.AmbientVisitService.IsActive(record)
    then
        return true
    end
    if (kind == tostring(Const.ORDER_GUARD or "guard") or kind == "")
        and Service.IsParkedMobileHold(record)
    then
        return true
    end
    return kind == tostring(Const.ORDER_ROAM or "roam")
        and (mode == "area" or mode == "shelter")
end

function Service.IsUnowned(record)
    if PNC.AmbientVisitService
        and PNC.AmbientVisitService.IsActive
        and PNC.AmbientVisitService.IsActive(record)
    then
        return true
    end
    if not record or record.recruited == true
        or record.ownerUsername ~= nil or record.ownerOnlineID ~= nil
        or record.colonyOwned == true
    then
        return false
    end
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    local verifier = PNC.Identity and PNC.Identity.Verifier or nil
    if verifier and verifier.IsCompanion
        and verifier.IsCompanion(record) == true
    then
        return false
    end
    if verifier and verifier.IsColonyOwnedNPC then
        local ok, owned = pcall(verifier.IsColonyOwnedNPC, record)
        if ok and owned == true then return false end
    end
    return true
end

function Service.HasActivePath(record)
    local runtime = record and record.runtime or nil
    local pathing = runtime and runtime.pathing or nil
    local navigation = runtime and runtime.localNavigation or nil
    if pathing and (
        pathing.traversalAction ~= nil
            or pathing.vanillaFenceAction ~= nil
            or pathing.blockedStepToX ~= nil
            or pathing.phase == "requested"
            or pathing.phase == "active"
            or pathing.phase == "blocked"
    ) then
        return true
    end
    return navigation and (
        navigation.nativeActive == true
            or navigation.nativeTraversalState ~= nil
    ) or false
end

function Service.LiveEligible(record, zombie, ignorePath)
    local runtime = record and record.runtime or nil
    local health = record and record.health or nil
    local now = Service.CurrentTime()
    if Core and Core.IsAuthority and not Core.IsAuthority() then return false end
    if not record or not zombie or record.alive == false
        or record.presenceState ~= (Const.PRESENCE_LIVE or "live")
        or not Service.IsRoamOrder(record) or not Service.IsUnowned(record)
    then
        return false
    end
    if health and health.state == "incapacitated" then return false end
    if runtime and (
        runtime.target ~= nil or runtime.combatTarget ~= nil
            or runtime.attackAction ~= nil or runtime.facilityActivity ~= nil
            or runtime.workOrderId ~= nil or runtime.taskLeaseId ~= nil
            or runtime.medicalCare ~= nil or runtime.treatment ~= nil
            or now < (tonumber(runtime.inCombatUntil) or 0)
            or now < (tonumber(health and health.recentDamageUntil) or 0)
    ) then
        return false
    end
    if not ignorePath and (Service.HasActivePath(record)
        or runtime and runtime.followState
            and runtime.followState.ownerMoving == true)
    then
        return false
    end
    return true
end

function Service.CanAttempt(record, zombie, roaming, at)
    local runtime = record and record.runtime or nil
    at = Service.CurrentTime(at)
    if not Service.LiveEligible(record, zombie) then
        return false
    end
    local noShelterHold = Service.IsParkedMobileHold(record)
    if not noShelterHold then
        if not roaming or roaming.phase ~= "idle" then
            return false
        end
        if at < (tonumber(roaming.idleSince) or at) + Service.MIN_IDLE_MS then
            return false
        end
        if at < (tonumber(roaming.ambientCooldownUntil) or 0) then
            return false
        end
    end
    if at < (tonumber(Service.NextAttemptAt[tostring(record.id)]) or 0) then
        return false
    end
    return runtime and runtime.animationScene == nil
end

function Service.IsEligible(record, zombie, roaming, at)
    return Service.CanAttempt(record, zombie, roaming, at)
end

return Service
