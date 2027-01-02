-- Stable server entry point for the ambient visit service. The public
-- PNC.AmbientVisitService contract is assembled in deterministic order.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.AmbientVisitService = PNC.AmbientVisitService or {}

local Service = PNC.AmbientVisitService

require "PNC/World/PNC_AmbientVisitService_Core"
-- [folded: PNC_AmbientVisitService_Eligibility.lua]
do
local Service = PNC and PNC.AmbientVisitService
if not Service then return end
local Internal = Service.Internal or {}
local number = Internal.number
local worldHours = Internal.worldHours
local leaseFor = Internal.leaseFor
local orderIsLease = Internal.orderIsLease
local liveBody = Internal.liveBody
local blockedRuntime = Internal.blockedRuntime
local isAuthority = Internal.isAuthority
local Const = Internal.Const

function Service.Get(recordOrID)
    local lease = leaseFor(recordOrID)
    return lease
end

function Service.IsActive(recordOrID, at)
    local lease = leaseFor(recordOrID)
    if not lease or lease.status ~= "active" then return false end
    return number(lease.expiresAt, 0) > worldHours(at)
end

function Service.IsOrderProtected(record, at)
    local lease = leaseFor(record)
    return Service.IsActive(record, at) and orderIsLease(record, lease)
end

function Service.CanUseAmbient(record, at)
    local lease = leaseFor(record)
    return Service.IsActive(record, at)
        and lease.noNeeds == true
        and lease.noItemEffects == true
end

function Service.IsEligible(record, options)
    local order
    local mode
    local actorControl
    options = type(options) == "table" and options or {}
    if not isAuthority() then return false, "not_authority" end
    if not record or record.alive == false then
        return false, "record_invalid" end
    if record.presenceState
        and tostring(record.presenceState)
            ~= tostring(Const.PRESENCE_LIVE or "live")
        and options.allowAbstract ~= true
    then
        return false, "visitor_not_live" end
    if options.requireMaterialized ~= false and not liveBody(record) then
        return false, "visitor_not_materialized" end
    order = record.orderSpec or {}
    local orderKind = tostring(order.kind or "")
    local roamKind = tostring(Const.ORDER_ROAM or "roam")
    local guardKind = tostring(Const.ORDER_GUARD or "guard")
    if orderKind ~= roamKind and not (options.allowGuard == true and orderKind == guardKind) then
        return false, "visitor_order_not_roam" end
    mode = tostring(order.roamMode or "area")
    if options.roamModes and not options.roamModes[mode] then
        return false, "visitor_roam_mode_not_allowed" end
    if record.recruited == true or record.ownerUsername ~= nil
        or record.ownerOnlineID ~= nil or record.colonyOwned == true
    then
        return false, "visitor_player_owned" end
    if record.hostility and (
        record.hostility.attackPlayers == true
            or record.hostility.attackNPCs == true)
    then
        return false, "visitor_hostile" end
    actorControl = PNC.ActorControl
    if actorControl and actorControl.IsPuppetOwned
        and actorControl.IsPuppetOwned(record)
    then
        return false, "visitor_actor_owned" end
    if blockedRuntime(record) then return false, "visitor_busy" end
    return true, "eligible"
end
end
require "PNC/World/PNC_AmbientVisitService_MobileSites"
require "PNC/World/PNC_AmbientVisitService_Lease"
require "PNC/World/PNC_AmbientVisitService_Invitation"
-- [folded: PNC_AmbientVisitService_MobileShelter.lua]
do
local Service = PNC and PNC.AmbientVisitService
if not Service then return end
local Internal = Service.Internal or {}
local number = Internal.number
local worldHours = Internal.worldHours
local mobileShelterKey = Internal.mobileShelterKey
local leaseFor = Internal.leaseFor
local MobileSites = Internal.MobileSites
local Const = Internal.Const

-- Convert the already-selected mobile shelter target into one semantic room
-- lease after the actor reaches it. This is deliberately called from the
-- arrival edge, never from the world scheduler, so room discovery is paid
-- once per target and the result is shared by the group.
function Service.TryStartMobileShelter(record, zombie, order, at)
    local runtime
    local state
    local key
    local current
    local site
    local reason
    local started
    if type(order) ~= "table"
        or tostring(order.kind or "") ~= tostring(Const.ORDER_ROAM or "roam")
        or tostring(order.roamMode or "") ~= "shelter"
        or order.ambientMobile ~= true
        or tostring(order.ambientObjective or "") ~= "shelter"
    then
        return false, "not_mobile_shelter_order"
    end
    current = worldHours(at)
    if Service.IsActive(record, current) then
        return true, "mobile_shelter_active"
    end
    runtime = record.runtime or {}
    record.runtime = runtime
    key = mobileShelterKey(order)
    state = runtime.ambientMobileShelter or {}
    if state.key ~= key then
        state = { key = key }
        runtime.ambientMobileShelter = state
    end
    if current < number(state.retryAt, 0) then
        return false, state.reason or "mobile_shelter_retry_deferred"
    end
    site, reason = MobileSites.resolve(record, zombie, order, current)
    if not site then
        state.reason = reason or "mobile_shelter_room_missing"
        state.retryAt = current + Service.MOBILE_SHELTER_RETRY_HOURS
        state.lastAttemptAt = current
        return false, state.reason
    end
    if Service.FindBlockingPlayerBase then
        local sx = number(site.movementX or site.x, nil)
        local sy = number(site.movementY or site.y, nil)
        local sz = number(site.movementZ or site.z, 0)
        if sx and sy and Service.FindBlockingPlayerBase(record, sx, sy, sz) ~= nil then
            state.reason = "mobile_shelter_inside_player_base"
            state.retryAt = current + Service.MOBILE_SHELTER_RETRY_HOURS
            state.lastAttemptAt = current
            return false, state.reason
        end
    end
    started, reason = Service.Begin(record, site, {
        authorized = true,
        accessClass = "ai_faction_ambient",
        purpose = "mobile_night_shelter",
        sourceID = key,
        durationHours = Service.MOBILE_SHELTER_DURATION_HOURS,
        at = current,
        roamModes = { shelter = true },
    })
    if not started then
        state.reason = reason or "mobile_shelter_lease_failed"
        state.retryAt = current + Service.MOBILE_SHELTER_RETRY_HOURS
        state.lastAttemptAt = current
        return false, state.reason
    end
    runtime.ambientMobileShelter = nil
    local beats = PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.Emit) == "function" then
        local chopperActive = false
        local obs = PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil
        if obs and type(obs.GetHelicopterState) == "function" then
            local st = obs.GetHelicopterState()
            chopperActive = type(st) == "table" and st.active == true
        end
        if not chopperActive and type(getWorld) == "function" then
            local w = getWorld()
            local heli = w and type(w.getHelicopter) == "function" and w:getHelicopter() or nil
            chopperActive = heli ~= nil and type(heli.isActive) == "function" and heli:isActive() == true
        end
        if chopperActive then
            beats.Emit("ambient.chopper_shelter.enter", {
                speaker = record,
                shelterKey = key,
            })
        else
            local weatherSvc = PNC and PNC.WeatherDressingService or nil
            if weatherSvc and type(weatherSvc.IsRaining) == "function"
                and weatherSvc.IsRaining() == true
            then
                beats.Emit("ambient.rain_shelter.enter", {
                    speaker = record,
                    shelterKey = key,
                })
            end
        end
    end
    return true, reason or "mobile_shelter_started"
end

function Service.ReleaseMobileShelter(recordOrID, reason, at)
    local lease = leaseFor(recordOrID)
    if not lease or lease.purpose ~= "mobile_night_shelter" then
        return false, "mobile_shelter_missing"
    end
    return Service.Release(recordOrID,
        reason or "mobile_shelter_released", at)
end
end
-- [folded: PNC_AmbientVisitService_Lifecycle.lua]
do
local Service = PNC and PNC.AmbientVisitService
if not Service then return end
local Internal = Service.Internal or {}
local number = Internal.number
local text = Internal.text
local worldHours = Internal.worldHours
local primitiveCopy = Internal.primitiveCopy
local activeCount = Internal.activeCount
local leaseFor = Internal.leaseFor
local orderIsLease = Internal.orderIsLease
local liveBody = Internal.liveBody
local notify = Internal.notify
local setOrder = Internal.setOrder
local Const = Internal.Const

function Service.Release(recordOrID, reason, at)
    local lease
    local record
    local id
    local body
    local current
    local ownsOrder
    local restored = false
    lease, record = leaseFor(recordOrID)
    if not lease then return false, "ambient_visit_missing" end
    id = tostring(lease.npcID or "")
    if not record and PNC.Registry and PNC.Registry.Get then
        record = PNC.Registry.Get(id)
    end
    body = record and liveBody(record) or nil
    local roamAmbient = PNC.AutonomyExecutors and PNC.AutonomyExecutors.RoamAmbient or nil
    if record and record.runtime and record.runtime.roamAmbient
        and roamAmbient and roamAmbient.Stop
    then
        pcall(roamAmbient.Stop, record, body,
            reason or "ambient_visit_released", "movement")
    end
    current = record and record.orderSpec or nil
    ownsOrder = orderIsLease(record, lease)
    if record and record.runtime then record.runtime.ambientVisit = nil end
    if record and ownsOrder then
        if lease.previousOrder then
            restored = setOrder(record, primitiveCopy(lease.previousOrder))
        else
            restored = setOrder(record, {
                kind = Const.ORDER_GUARD or "guard",
                x = current and current.x or record.x,
                y = current and current.y or record.y,
                z = current and current.z or record.z,
            })
        end
    end
    lease.status = "released"
    lease.releasedAt = worldHours(at)
    lease.releaseReason = text(reason, "ambient_visit_released", 64)
    Service.Runtime.leases[lease.id] = nil
    if Service.Runtime.byNPC[id] == lease.id then
        Service.Runtime.byNPC[id] = nil
    end
    if record then notify(record, "ambient_visit_released") end
    return true, restored and "ambient_visit_released"
        or "ambient_visit_released_order_changed"
end

function Service.Pump(at, budget)
    local expired = {}
    local processed = 0
    local current = worldHours(at)
    budget = math.max(1, math.floor(number(budget, Service.PUMP_BUDGET)))
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    local bridge = PNC and PNC.ActorDepartureBridge or nil
    for leaseID, lease in pairs(Service.Runtime.leases) do
        if processed >= budget then break end
        if lease and lease.status == "active" then
            local record = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(lease.npcID) or nil
            local hostile = record and record.hostility
                and (record.hostility.attackPlayers == true
                    or record.hostility.attackNPCs == true)
            local invalid = not record or record.alive == false
                or hostile or not orderIsLease(record, lease)
            if not invalid and dep and type(dep.TickActor) == "function" then
                dep.TickActor(lease.npcID, { baseID = lease.baseID }, current)
            end
            local convoHeld = (not invalid) and bridge
                and type(bridge.IsConversationHeld) == "function"
                and bridge.IsConversationHeld(lease.npcID) == true
            if invalid
                or (not convoHeld and current >= number(lease.expiresAt, math.huge))
            then
                if lease.status == "active" then
                    expired[#expired + 1] = {
                        id = leaseID,
                        reason = current >= number(lease.expiresAt, math.huge)
                            and "ambient_visit_expired"
                            or "ambient_visit_invalidated",
                    }
                end
            end
            processed = processed + 1
        end
    end
    for index = 1, #expired do
        Service.Release(expired[index].id, expired[index].reason, current)
    end
    return #expired
end

function Service.ActiveCount()
    return activeCount()
end
end

return Service
