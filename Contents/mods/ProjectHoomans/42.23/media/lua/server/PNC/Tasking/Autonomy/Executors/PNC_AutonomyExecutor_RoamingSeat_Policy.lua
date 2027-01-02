if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.AutonomyExecutors.RoamingSeat
local Internal = Service.Internal or {}
local Core = PNC.Core
local Const = PNC.Const or {}
local Jobs = PNC.FacilityJobs
local Resources = PNC.FacilityResources
local Targets = PNC.FacilityInteractionTargets
local Reservations = PNC.FacilityReservations
local ActorControl = PNC.ActorControl
    or require "PNC/Core/ActorControl/PNC_ActorControl"
local FollowSeatPolicy = PNC.Autonomy and PNC.Autonomy.FollowSeatPolicy
    or require "PNC/Tasking/Autonomy/PNC_FollowSeatPolicy"
local DailyLifecycle = require "PsychopatzCore/Actors/PsychopatzActorDailyLifecycle"
local WorldClock = require "PsychopatzCore/Runtime/PC_WorldClock"

local function facilityJobs()
    return PNC.FacilityJobs or Jobs
end

local function facilityResources()
    return PNC.FacilityResources or Resources
end

local function interactionTargets()
    return PNC.FacilityInteractionTargets or Targets
end

local function facilityReservations()
    return PNC.FacilityReservations or Reservations
end

local function currentTime(value)
    local core = PNC.Core or Core
    return tonumber(value) or (core and core.Now and core.Now() or 0)
end

local function orderKind(record)
    return tostring(record and record.orderSpec
        and record.orderSpec.kind or "")
end

local function isAmbientVisitCampOrder(record)
    local order = record and record.orderSpec or nil
    return orderKind(record) == tostring(Const.ORDER_CAMP or "camp")
        and order ~= nil
        and order.ambientVisit == true
        and PNC.AmbientVisitService ~= nil
        and type(PNC.AmbientVisitService.CanUseAmbient) == "function"
        and PNC.AmbientVisitService.CanUseAmbient(record) == true
end

local function isRoamOrder(record)
    return orderKind(record) == tostring(Const.ORDER_ROAM or "roam")
        or isAmbientVisitCampOrder(record)
end

local function isGuardOrder(record)
    return orderKind(record) == tostring(Const.ORDER_GUARD or "guard")
end

local function isFollowOrder(record)
    return orderKind(record) == tostring(Const.ORDER_FOLLOW or "follow")
end

local function isSeatOrder(record, state)
    if state and state.debugForce == true then
        return true
    end
    if isRoamOrder(record) then
        return state == nil
            or tostring(state.ownerKind or "") == ""
            or tostring(state.ownerKind or "") == "roam"
    end
    if isFollowOrder(record) then
        return state and tostring(state.ownerKind or "") == "follow"
    end
    return isGuardOrder(record) and state
        and tostring(state.ownerKind or "") == "guard"
end

local function eachObject(square, visitor)
    local objects = square and square.getObjects
        and square:getObjects() or nil
    if not objects then return end
    if objects.size and objects.get then
        for index = 0, objects:size() - 1 do
            visitor(objects:get(index), index)
        end
        return
    end
    for index = 1, #objects do visitor(objects[index], index) end
end

local function isReserved(resource)
    local reservations = facilityReservations()
    if not reservations then return false end
    local key = tostring(resource and resource.resourceKey or "")
    if key == "" then return false end
    if type(reservations.IsResourceAvailable) == "function" then
        return not reservations.IsResourceAvailable(resource)
    end
    return reservations.ByResource and reservations.ByResource[key] ~= nil
end

local function distanceTo(zombie, x, y)
    local core = PNC.Core or Core
    return core.Distance(zombie:getX(), zombie:getY(), x, y)
end

local function hasActivePath(record)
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
    return navigation and navigation.nativeActive == true or false
end

local function canAttempt(record, zombie, roaming, at)
    local runtime = record and record.runtime or nil
    local target = runtime and runtime.target or nil
    local core = PNC.Core or Core
    local ambientVisit = isAmbientVisitCampOrder(record)
    local roamIdle = roaming and (
        roaming.phase == "idle" or roaming.phase == "sheltered"
    ) or false
    if (core and core.IsAuthority and not core.IsAuthority()) or not record or not zombie
        or record.alive == false or not isRoamOrder(record)
        or (not ambientVisit and not roamIdle)
    then
        return false
    end
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    if roaming and at < (tonumber(roaming.idleSince) or at) + Service.MIN_IDLE_MS then
        return false
    end
    if roaming and at < (tonumber(roaming.seatCooldownUntil) or 0) then
        return false
    end
    if runtime and (runtime.facilityActivity or runtime.workOrderId
        or runtime.attackAction or runtime.combatTarget
        or at < (tonumber(runtime.inCombatUntil) or 0))
    then
        return false
    end
    if type(target) == "table" and target.kind ~= nil then return false end
    return runtime.animationScene == nil and not hasActivePath(record)
end

local function shouldGuardStayOnWatch(record)
    if type(record) ~= "table" then return false end
    local aff = record.affiliation
    local factionId = aff and aff.factionID or nil
    if not factionId or not PNC.Registry or type(PNC.Registry.List) ~= "function" then
        return false
    end
    local members = {}
    local all = PNC.Registry.List() or {}
    for i = 1, #all do
        local m = all[i]
        if type(m) == "table" and m.alive ~= false
            and m.affiliation and m.affiliation.factionID == factionId
        then
            members[#members + 1] = m
        end
    end
    if #members < 2 then return false end
    local hours = WorldClock.GetWorldAgeHours()
    local snap = DailyLifecycle.Resolve(record, {
        worldAgeHours = hours,
        travelState = "parked",
        groupMembers = members,
    })
    return snap and (snap.onWatch == true or snap.canSit == false) or false
end

local function canAttemptGuard(record, zombie, order, at)
    local runtime = record and record.runtime or nil
    local target = runtime and runtime.target or nil
    local anchorX = tonumber(order and order.x)
        or tonumber(record and record.anchorX)
        or tonumber(record and record.x) or 0
    local anchorY = tonumber(order and order.y)
        or tonumber(record and record.anchorY)
        or tonumber(record and record.y) or 0
    local bodyX = zombie and zombie.getX and zombie:getX()
        or record and record.x or 0
    local bodyY = zombie and zombie.getY and zombie:getY()
        or record and record.y or 0
    local stopDistance = tonumber(Const.GUARD_STOP_DISTANCE)
        or tonumber(Const.GUARD_REACHED_DISTANCE) or 0.55
    local core = PNC.Core or Core
    if (core and core.IsAuthority and not core.IsAuthority()) or not record or not zombie
        or record.alive == false or not isGuardOrder(record)
    then
        return false
    end
    if runtime and (runtime.facilityActivity or runtime.workOrderId
        or runtime.attackAction or runtime.combatTarget
        or runtime.roamingSeat
        or at < (tonumber(runtime.inCombatUntil) or 0))
    then
        return false
    end
    if type(target) == "table" and target.kind ~= nil then return false end
    if runtime.animationScene ~= nil or hasActivePath(record) then
        return false
    end
    if shouldGuardStayOnWatch(record) then
        return false
    end
    local distance = core.Distance(bodyX, bodyY, anchorX, anchorY)
    return distance <= math.max(0.45, stopDistance)
end

local function canAttemptFollow(record, zombie, at)
    local runtime = record and record.runtime or nil
    local target = runtime and runtime.target or nil
    local core = PNC.Core or Core
    if (core and core.IsAuthority and not core.IsAuthority()) or not record or not zombie
        or record.alive == false or not isFollowOrder(record)
    then
        return false
    end
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    if runtime and (runtime.facilityActivity or runtime.workOrderId
        or runtime.attackAction or runtime.combatTarget
        or runtime.roamingSeat
        or at < (tonumber(runtime.inCombatUntil) or 0))
    then
        return false
    end
    if type(target) == "table" and target.kind ~= nil then return false end
    if runtime.animationScene ~= nil or hasActivePath(record) then
        return false
    end
    if FollowSeatPolicy and type(FollowSeatPolicy.CanFollowStartRelax) == "function" then
        return FollowSeatPolicy.CanFollowStartRelax(record, at) == true
    end
    return false
end

local function idHash(value, modulus)
    local hash = 0
    local text = tostring(value or "npc")
    for index = 1, #text do
        hash = (hash + (string.byte(text, index) or 0) * index)
            % modulus
    end
    return hash
end

Internal.facilityJobs = facilityJobs
Internal.facilityResources = facilityResources
Internal.interactionTargets = interactionTargets
Internal.facilityReservations = facilityReservations
Internal.currentTime = currentTime
Internal.isRoamOrder = isRoamOrder
Internal.isGuardOrder = isGuardOrder
Internal.isSeatOrder = isSeatOrder
Internal.eachObject = eachObject
Internal.isReserved = isReserved
Internal.distanceTo = distanceTo
Internal.hasActivePath = hasActivePath
Internal.canAttempt = canAttempt
Internal.canAttemptGuard = canAttemptGuard
Internal.idHash = idHash
Service.CanAttempt = canAttempt
Service.CanAttemptGuard = canAttemptGuard
Service.CanAttemptFollow = canAttemptFollow
