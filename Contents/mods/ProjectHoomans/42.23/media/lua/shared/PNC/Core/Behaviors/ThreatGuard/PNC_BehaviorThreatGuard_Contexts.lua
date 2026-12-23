local ThreatGuard = PNC.BehaviorThreatGuard
local Internal = ThreatGuard.Internal
local Const = PNC.Const or {}
local Core = PNC.Core or {}

Internal.SCAN_MS = tonumber(Const.THREAT_GUARD_SCAN_MS) or 350
Internal.VALIDATE_MS = tonumber(Const.THREAT_GUARD_VALIDATE_MS) or 250
Internal.RELEASE_GRACE_MS = tonumber(
    Const.THREAT_GUARD_RELEASE_GRACE_MS) or 900

local PASSIVE_ORDERS = {
    [tostring(Const.ORDER_CAMP or "camp")] = true,
    ["colony_home"] = true,
    [tostring(Const.ORDER_GUARD or "guard")] = true,
    [tostring(Const.ORDER_PATROL or "patrol")] = true,
    ["facility_activity"] = true,
    ["production_work"] = true,
    [tostring(Const.ORDER_LUMBER or "lumber")] = true,
    [tostring(Const.ORDER_FISHING or "fishing")] = true,
    [tostring(Const.ORDER_SCAVENGE or "scavenge")] = true,
}

local function firstNumber(...)
    local count = select("#", ...)
    local index
    local value
    for index = 1, count do
        value = select(index, ...)
        if tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    return nil
end

local function orderKind(record)
    return tostring(record and record.orderSpec
        and record.orderSpec.kind or "")
end

local function isHostileRecord(record)
    local tacticalClass = tostring(record and record.tacticalClass or "")
    return tacticalClass == tostring(Const.TACTICAL_CLASS_HOSTILE or "hostile")
        or tacticalClass == "hostile"
end

local function isIdleKind(record, kind)
    local idleKind = tostring(Const.ORDER_IDLE or "idle")
    if isHostileRecord(record) then return false end
    return kind == "" or kind == idleKind
end

local function ownerToken(record, source, ownerKind)
    local runtime = record and record.runtime or {}
    local activity = runtime.facilityActivity
    local order = record and record.orderSpec or {}
    local token = source .. "|" .. ownerKind
    if activity then
        token = token .. "|" .. tostring(activity.taskLeaseId or "")
            .. "|" .. tostring(activity.startedAt or activity.createdAt or "")
            .. "|" .. tostring(activity.capability or order.capability or "")
    elseif runtime.roamingSeat then
        token = token .. "|" .. tostring(runtime.roamingSeat.startedAt or "")
    end
    return token
end

local function colonyHomeEngageRadius(order)
    return math.max(
        tonumber(order and order.threatRadius) or 0,
        tonumber(Const.COLONY_HOME_ENGAGE_RADIUS) or 12,
        tonumber(Const.GUARD_ENGAGE_RADIUS) or 4
    )
end

local function context(
    source,
    ownerKind,
    x,
    y,
    z,
    radius,
    presentation,
    token,
    targetPolicy
)
    return {
        source = tostring(source or ""),
        ownerKind = tostring(ownerKind or ""),
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        radius = math.max(0.5, tonumber(radius) or 6),
        presentation = presentation,
        token = token,
        targetPolicy = tostring(targetPolicy or "area"),
    }
end

local function returnHomeDefenseContext(record)
    local order = record and record.orderSpec or nil
    local travel = record and record.travel or nil
    local metadata = travel and travel.metadata or nil
    local runtime = record and record.runtime or nil
    local travelKind = tostring(Const.ORDER_TRAVEL or "travel")
    if tostring(order and order.kind or "") ~= travelKind
        or type(travel) ~= "table"
    then
        return nil
    end
    -- Yield to horde retreat/flank when TravelTactics is actively evading.
    if runtime and runtime.fleeingFromThreat == true then
        return nil
    end
    if type(metadata) == "table"
        and tostring(metadata.purpose or "") == "return_home"
    then
        local baseId = metadata.baseId
        local homeSvc = PNC.HomeDutyService
        local nearBase = false
        if baseId and homeSvc and type(homeSvc.IsWithinHome) == "function"
            and homeSvc.IsWithinHome(record, record.x, record.y, record.z, baseId)
        then
            nearBase = true
        else
            local dest = travel.destination or travel.arrivalAction or nil
            if type(dest) == "table" and tonumber(dest.x) and tonumber(dest.y) then
                local dx = (tonumber(record.x) or 0) - tonumber(dest.x)
                local dy = (tonumber(record.y) or 0) - tonumber(dest.y)
                local nearRad = math.max(14, colonyHomeEngageRadius(order))
                nearBase = (dx * dx + dy * dy) <= (nearRad * nearRad)
            end
        end
        if nearBase then
            local ctx = context(
                "return_home",
                "return_home",
                firstNumber(record.x, travel.destination and travel.destination.x),
                firstNumber(record.y, travel.destination and travel.destination.y),
                firstNumber(record.z, travel.destination and travel.destination.z),
                colonyHomeEngageRadius(order),
                nil,
                ownerToken(record, "return_home", "return_home")
            )
            ctx.baseId = baseId
            ctx.record = record
            return ctx
        end
    end
    -- Unified long-distance travel defense: admit en_route travelers into
    -- ThreatGuard for close threats and hostile NPCs (respecting attackType)
    -- while TravelTactics handles horde flank/flee steering.
    if tostring(travel.state or "") ~= "en_route" then
        return nil
    end
    if tostring(record.attackType or Const.ATTACK_TYPE_AUTO or "auto")
        == tostring(Const.ATTACK_TYPE_NONE or "none")
    then
        return nil
    end
    local travelRadius = tonumber(Const.TRAVEL_IMMEDIATE_ENGAGE_RADIUS) or 5.5
    local ctx = context(
        "travel",
        "travel",
        firstNumber(record.x, travel.destination and travel.destination.x),
        firstNumber(record.y, travel.destination and travel.destination.y),
        firstNumber(record.z, travel.destination and travel.destination.z),
        travelRadius,
        nil,
        ownerToken(record, "travel", "travel")
    )
    ctx.record = record
    return ctx
end

local function facilityContext(record, activity, order)
    local previous = activity.previousOrder or {}
    local previousKind = tostring(previous.kind or "")
    local ownerKind = previousKind ~= "" and previousKind
        or tostring(order.kind or "facility_activity")
    local x = firstNumber(
        previous.x,
        activity.campX,
        activity.x,
        activity.target and activity.target.x,
        activity.seatAnchor and activity.seatAnchor.x,
        order.x,
        record.x
    )
    local y = firstNumber(
        previous.y,
        activity.campY,
        activity.y,
        activity.target and activity.target.y,
        activity.seatAnchor and activity.seatAnchor.y,
        order.y,
        record.y
    )
    local z = firstNumber(
        previous.z,
        activity.campZ,
        activity.z,
        activity.target and activity.target.z,
        activity.seatAnchor and activity.seatAnchor.z,
        order.z,
        record.z
    )
    local radius
    if ownerKind == tostring(Const.ORDER_CAMP or "camp") then
        radius = firstNumber(
            activity.campRadius,
            previous.radius,
            Const.CAMP_ENGAGE_RADIUS,
            Const.CAMP_RADIUS
        )
    elseif ownerKind == "colony_home" then
        radius = math.max(
            tonumber(activity.threatRadius) or 0,
            tonumber(order.threatRadius) or 0,
            colonyHomeEngageRadius(previous)
        )
    else
        radius = firstNumber(
            previous.radius,
            activity.threatRadius,
            order.threatRadius,
            Const.GUARD_ENGAGE_RADIUS,
            Const.TARGET_IMMEDIATE_THREAT_RADIUS
        )
    end
    local ctx = context(
        "facility_activity",
        ownerKind,
        x,
        y,
        z,
        radius,
        tostring(activity.capability or "") == "sleep"
            and "sleep"
            or activity.seating == true and "seat" or nil,
        ownerToken(record, "facility_activity", ownerKind)
    )
    if ownerKind == "colony_home" then
        ctx.baseId = previous.baseId or (record.runtime and record.runtime.homeBaseId)
        ctx.record = record
    end
    return ctx
end

local function workContext(record, order, kind)
    local runtime = record.runtime or {}
    local lumber = runtime.lumber or {}
    local fishing = runtime.fishing or {}
    local x = firstNumber(
        order.x,
        order.standX,
        lumber.approachX,
        fishing.standX,
        record.x
    )
    local y = firstNumber(
        order.y,
        order.standY,
        lumber.approachY,
        fishing.standY,
        record.y
    )
    local z = firstNumber(
        order.z,
        order.standZ,
        lumber.approachZ,
        fishing.standZ,
        record.z
    )
    local radius = firstNumber(
        order.threatRadius,
        kind == tostring(Const.ORDER_LUMBER or "lumber")
            and Const.LUMBER_DEFAULT_RADIUS or nil,
        kind == tostring(Const.ORDER_FISHING or "fishing")
            and Const.FISHING_DEFAULT_RADIUS or nil,
        kind == tostring(Const.ORDER_SCAVENGE or "scavenge")
            and Const.SCAVENGE_DEFAULT_RADIUS or nil,
        6
    )
    return context(
        kind,
        kind,
        x,
        y,
        z,
        radius,
        nil,
        ownerToken(record, kind, kind)
    )
end

local function idleContext(record, order)
    local idleKind = tostring(Const.ORDER_IDLE or "idle")
    return context(
        idleKind,
        idleKind,
        firstNumber(order.x, record.x, record.anchorX),
        firstNumber(order.y, record.y, record.anchorY),
        firstNumber(order.z, record.z, record.anchorZ),
        firstNumber(
            order.threatRadius,
            Const.IDLE_ENGAGE_RADIUS,
            Const.GUARD_ENGAGE_RADIUS,
            Const.GUARD_RADIUS,
            Const.TARGET_IMMEDIATE_THREAT_RADIUS,
            6
        ),
        nil,
        ownerToken(record, idleKind, idleKind)
    )
end

local function resolveOwner(record)
    local owner
    if not record then return nil end
    if type(Core.ResolvePlayerByOnlineID) == "function" then
        owner = Core.ResolvePlayerByOnlineID(record.ownerOnlineID)
    end
    if not owner and type(Core.ResolvePlayerByUsername) == "function" then
        owner = Core.ResolvePlayerByUsername(record.ownerUsername)
    end
    return owner
end

local function followContext(record, order)
    local owner = resolveOwner(record)
    local ownerX = owner and owner.getX and owner:getX() or nil
    local ownerY = owner and owner.getY and owner:getY() or nil
    local ownerZ = owner and owner.getZ and owner:getZ() or nil
    local followKind = tostring(Const.ORDER_FOLLOW or "follow")
    local leashDist = firstNumber(
        order.threatRadius,
        Const.FOLLOW_COMBAT_LEASH_DISTANCE,
        Const.GUARD_ENGAGE_RADIUS,
        Const.TARGET_IMMEDIATE_THREAT_RADIUS,
        5.5
    )
    local rt = record.runtime
    local retreatState = rt and rt.combatRetreat or nil
    local curTarget = rt and rt.target or nil
    local activeHerdTactic = (retreatState ~= nil
        and (retreatState.herdPhase == "pull" or retreatState.herdPhase == "thin"
            or retreatState.phase == "retreat"))
        or (curTarget ~= nil
            and (curTarget.pivotReason == "tag_team_stomp"
                or curTarget.pivotReason == "herd_thin_straggler"))
    local effectiveLeash = activeHerdTactic and math.max(9.5, leashDist) or leashDist
    -- Respect the follow leash, active owner movement, and encounter intent
    -- BEFORE ThreatGuard preempts FollowOwner. Allow companions actively
    -- executing a horde pull/thinning/stomp tactic to keep a 9.5-tile combat
    -- tether even while the player moves, yielding immediately beyond 9.5-12t.
    if ownerX ~= nil and ownerY ~= nil
        and tonumber(record.x) ~= nil and tonumber(record.y) ~= nil
    then
        local dx = tonumber(record.x) - tonumber(ownerX)
        local dy = tonumber(record.y) - tonumber(ownerY)
        if ((dx * dx) + (dy * dy)) >= (effectiveLeash * effectiveLeash) then
            return nil
        end
    end
    local followState = rt and rt.followState or nil
    if type(followState) == "table" and followState.ownerMoving == true
        and not activeHerdTactic
    then
        return nil
    end
    local intentSvc = PNC.ConvoEngine and PNC.ConvoEngine.CombatEncounterIntent or nil
    if intentSvc and type(intentSvc.IntentFor) == "function" then
        local intent = intentSvc.IntentFor(record)
        if intent == "avoid" or intent == "hold" or intent == "undecided" then
            return nil
        end
    end
    return context(
        followKind,
        followKind,
        firstNumber(ownerX, order.x, record.x, record.anchorX),
        firstNumber(ownerY, order.y, record.y, record.anchorY),
        firstNumber(ownerZ, order.z, record.z, record.anchorZ),
        effectiveLeash,
        nil,
        ownerToken(record, followKind, followKind),
        "owner"
    )
end

local function travelConversationContext(record)
    local runtime = record and record.runtime or nil
    local lease = runtime and runtime.conversationLease or nil
    local journey = record and record.travel or nil
    local order = record and record.orderSpec or nil
    local journeyId
    local token
    if not lease or lease.travelHold ~= true or not journey
        or tostring(order and order.kind or "") ~= tostring(
            Const.ORDER_TRAVEL or "travel")
    then
        return nil
    end
    journeyId = tostring(journey.journeyId or order.journeyId or "")
    token = "conversation|travel|"
        .. tostring(lease.token or "") .. "|" .. journeyId
    return context(
        "conversation",
        "travel",
        record.x,
        record.y,
        record.z,
        firstNumber(
            lease.dangerRadius,
            Const.TARGET_IMMEDIATE_THREAT_RADIUS,
            6
        ),
        "conversation",
        token
    )
end

function Internal.ResolveContext(record)
    local runtime = record and record.runtime or nil
    local order = record and record.orderSpec or {}
    local kind = orderKind(record)
    local activity = runtime and runtime.facilityActivity or nil
    local roamingSeat = runtime and runtime.roamingSeat or nil
    local point
    local radius
    if not record or record.alive == false then return nil end
    if activity then
        if activity.stopRequested == true
            or activity.finishing == true
            or activity.sleepWakePending == true
        then
            return nil
        end
        return facilityContext(record, activity, order)
    end
    point = travelConversationContext(record)
    if point then return point end
    point = returnHomeDefenseContext(record)
    if point then return point end
    if roamingSeat and kind == tostring(Const.ORDER_ROAM or "roam") then
        return context(
            "roaming_seat",
            kind,
            firstNumber(roamingSeat.x, record.x),
            firstNumber(roamingSeat.y, record.y),
            firstNumber(roamingSeat.z, record.z),
            firstNumber(order.targetRadius, Const.ROAM_TARGET_RADIUS),
            "seat",
            ownerToken(record, "roaming_seat", kind)
        )
    end
    if kind == tostring(Const.ORDER_FOLLOW or "follow")
        and not isHostileRecord(record)
    then
        if tostring(record.attackType or Const.ATTACK_TYPE_AUTO or "auto")
            == tostring(Const.ATTACK_TYPE_NONE or "none")
        then
            return nil
        end
        return followContext(record, order)
    end
    if isIdleKind(record, kind) then
        return idleContext(record, order)
    end
    if not PASSIVE_ORDERS[kind] then return nil end
    if kind == tostring(Const.ORDER_CAMP or "camp") then
        return context(
            kind,
            kind,
            firstNumber(order.x, record.anchorX, record.x),
            firstNumber(order.y, record.anchorY, record.y),
            firstNumber(order.z, record.anchorZ, record.z),
            firstNumber(order.threatRadius, Const.CAMP_ENGAGE_RADIUS,
                order.radius, Const.CAMP_RADIUS),
            nil,
            ownerToken(record, kind, kind)
        )
    end
    if kind == "colony_home" then
        local ctx = context(
            kind,
            kind,
            firstNumber(record.x, order.x, record.anchorX),
            firstNumber(record.y, order.y, record.anchorY),
            firstNumber(record.z, order.z, record.anchorZ),
            colonyHomeEngageRadius(order),
            nil,
            ownerToken(record, kind, kind)
        )
        ctx.baseId = (order.baseId and order.baseId ~= "") and order.baseId
            or (runtime and runtime.homeBaseId) or nil
        ctx.record = record
        return ctx
    end
    if kind == tostring(Const.ORDER_GUARD or "guard") then
        return context(
            kind,
            kind,
            firstNumber(order.x, record.anchorX, record.x),
            firstNumber(order.y, record.anchorY, record.y),
            firstNumber(order.z, record.anchorZ, record.z),
            firstNumber(order.threatRadius, order.radius,
                Const.GUARD_ENGAGE_RADIUS, Const.GUARD_RADIUS),
            nil,
            ownerToken(record, kind, kind)
        )
    end
    if kind == tostring(Const.ORDER_PATROL or "patrol") then
        point = order.points and order.points[record.patrolIndex or 1] or nil
        radius = firstNumber(order.threatRadius, order.radius,
            Const.GUARD_ENGAGE_RADIUS, Const.GUARD_RADIUS)
        return context(
            kind,
            kind,
            firstNumber(point and point.x, record.x),
            firstNumber(point and point.y, record.y),
            firstNumber(point and point.z, record.z),
            radius,
            nil,
            ownerToken(record, kind, kind)
        )
    end
    return workContext(record, order, kind)
end

return Internal
