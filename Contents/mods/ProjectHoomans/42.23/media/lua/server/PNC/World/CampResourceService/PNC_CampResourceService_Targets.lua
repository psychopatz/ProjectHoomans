-- Camp resource target selection, revalidation, and reservation adapters.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CampResourceService = PNC.CampResourceService or {}

local Service = PNC.CampResourceService
local Internal = Service.Internal or {}
Service.Internal = Internal
local Const = PNC.Const or {}
local Resources = PNC.FacilityResources
local Targets = PNC.FacilityInteractionTargets
local Water = PNC.NearbyWaterService
local CampSite = PNC.ConvoEngine and PNC.ConvoEngine.CampSite
    or require "PNC/ConvoEngine/PNC_SemanticCampSite"

local function number(value, fallback)
    return Internal.Number(value, fallback)
end

local function isRaining()
    local weatherSvc = PNC and PNC.WeatherDressingService or nil
    if weatherSvc and type(weatherSvc.IsRaining) == "function" then
        return weatherSvc.IsRaining() == true
    end
    if PsychopatzCore and PsychopatzCore.Environment
        and type(PsychopatzCore.Environment.Get) == "function"
    then
        local snap = PsychopatzCore.Environment.Get(false)
        return (snap and tonumber(snap.rainIntensity) or 0) >= 0.25
    end
    if type(getClimateManager) == "function" then
        local cm = getClimateManager()
        local intensity = cm and cm.getRainIntensity
            and tonumber(cm:getRainIntensity()) or 0
        return intensity >= 0.25
    end
    return false
end

local function campHasAnchoredBuilding(order)
    if type(order) ~= "table" then return false end
    if Internal.CampScope(order) == CampSite.SCOPES.ROOM then
        return true
    end
    return order.buildingID ~= nil
        or order.campRootBuildingID ~= nil
        or type(order.roomBounds) == "table"
        or type(order.campRootRoomBounds) == "table"
end

local function isSquareIndoor(x, y, z)
    local query = PNC.TraversalQuery
    local square = nil
    if query and type(query.GetSquare) == "function" then
        square = query.GetSquare(x, y, z)
    elseif type(getCell) == "function" then
        local cell = getCell()
        if cell and type(cell.getGridSquare) == "function" then
            square = cell:getGridSquare(
                math.floor(tonumber(x) or 0),
                math.floor(tonumber(y) or 0),
                math.floor(tonumber(z) or 0)
            )
        end
    end
    if not square then return nil end
    if query and type(query.GetInteriorState) == "function" then
        local interior = query.GetInteriorState(square)
        if interior == true then return true end
        if interior == false then return false end
    end
    if type(square.isOutside) == "function" then
        local ok, outside = pcall(square.isOutside, square)
        if ok and type(outside) == "boolean" then
            return not outside
        end
    end
    return nil
end

local function floorSlot(record, order)
    local hash = 0
    local id = tostring(record and record.id or "npc")
    for index = 1, #id do
        hash = (hash + (string.byte(id, index) or 0) * index) % 8
    end
    local offsets = {
        { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { -1, 1 }, { 1, -1 },
    }
    local slot = campHasAnchoredBuilding(order)
        and offsets[1] or offsets[hash + 1]
    local x = math.floor(number(order.x, record.x or 0)) + slot[1] + 0.5
    local y = math.floor(number(order.y, record.y or 0)) + slot[2] + 0.5
    local campId = tostring(order.campId or "camp:" .. id)
    return {
        kind = "virtual", targetResolver = "floor",
        resourceKind = "floor_sleep", role = "sleep.floor",
        resourceKey = campId .. ":floor:" .. id,
        x = x, y = y, z = number(order.z, record.z or 0),
        originX = math.floor(x), originY = math.floor(y),
        originZ = math.floor(number(order.z, record.z or 0)),
        exclusive = false, available = true,
        sceneId = "facility.sleep.floor", sleepSurface = "floor", bedType = "floor",
    }
end

local function floorSeatSlot(record, order)
    local hash = 0
    local id = tostring(record and record.id or "npc")
    for index = 1, #id do
        hash = (hash + (string.byte(id, index) or 0) * index) % 8
    end
    local offsets = {
        { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { -1, 1 }, { 1, -1 },
    }
    local slot = campHasAnchoredBuilding(order)
        and offsets[1] or offsets[hash + 1]
    local x = math.floor(number(order.x, record.x or 0)) + slot[1] + 0.5
    local y = math.floor(number(order.y, record.y or 0)) + slot[2] + 0.5
    local campId = tostring(order.campId or "camp:" .. id)
    local z = number(order.z, record.z or 0)
    return {
        kind = "virtual", targetResolver = "floor",
        resourceKind = "floor_seating", role = "living.floor",
        resourceKey = campId .. ":floor_sit:" .. id,
        x = x, y = y, z = z,
        originX = math.floor(x), originY = math.floor(y), originZ = math.floor(z),
        exclusive = false, available = true, virtual = true,
        sceneId = "facility.living.sit", seating = true,
        floorSeating = true, stopDistance = 0.45, arrivalDistance = 0.55,
    }
end

local function floorSeatTarget(resource)
    return {
        x = resource.x, y = resource.y, z = resource.z,
        sceneId = resource.sceneId, resourceKey = resource.resourceKey,
        resourceKind = resource.resourceKind, seating = true,
        floorSeating = true, stopDistance = resource.stopDistance,
        arrivalDistance = resource.arrivalDistance,
    }
end

local function reserved(resource, excludeKey, target, excludeReservationId)
    local key = tostring(resource and resource.resourceKey or "")
    if key == "" then return false end
    if tostring(excludeKey or "") ~= "" and key == tostring(excludeKey) then
        return true
    end
    if target and target.sleepSlotId
        and PNC.FacilityReservations
        and PNC.FacilityReservations.IsResourceAvailable
    then
        return not PNC.FacilityReservations.IsResourceAvailable(
            resource, target.sleepSlotId, excludeReservationId)
    end
    if resource and (resource.sleepSurface == "bed"
        or resource.sleepSurface == "sofa")
        and PNC.FacilityReservations
        and PNC.FacilityReservations.IsResourceAvailable
    then
        return not PNC.FacilityReservations.IsResourceAvailable(
            resource, nil, excludeReservationId)
    end
    return PNC.FacilityReservations
        and PNC.FacilityReservations.ByResource
        and PNC.FacilityReservations.ByResource[key] ~= nil
end

local function resolveSleep(resource, abstract, character, excludeKey,
    excludeReservationId)
    local sleepSurface = tostring(resource and resource.sleepSurface or "")
    local detectorId = tostring(resource and resource.detectorId or "")
    if type(resource) ~= "table"
        or tostring(resource.resourceKind or "") ~= "sleep_surface"
        or (sleepSurface ~= "bed" and sleepSurface ~= "sofa")
        or detectorId ~= sleepSurface
    then
        return nil, {}
    end
    if tostring(excludeKey or "") ~= ""
        and tostring(resource.resourceKey or "") == tostring(excludeKey)
    then
        return nil, {}
    end
    local targets = Targets and Targets.ResolveResource
        and Targets.ResolveResource(resource, {
            abstract = abstract == true, character = character,
        }) or {}
    for index = 1, #targets do
        local target = targets[index]
        if (not Resources or not Resources.IsValidSleepTarget
            or Resources.IsValidSleepTarget(resource, target))
            and not reserved(resource, nil, target, excludeReservationId)
        then
            return target, targets
        end
    end
    return nil, targets
end

local function resolveSeat(resource, abstract, character, approachKey)
    local targets = Targets and Targets.ResolveResource
        and Targets.ResolveResource(resource, {
            abstract = abstract == true, character = character,
            approachKey = approachKey,
        }) or {}
    return targets[1], targets
end

local function resolveWater(record, resource)
    local key = tostring(resource and resource.resourceKey or "")
    local source
    if key ~= "" and Water and Water.Resolve then
        source = Water.Resolve(record, key)
    end
    -- A reload may change an object ordinal. Use the captured square as a
    -- bounded fallback before declaring the source gone.
    if not source and Water and Water.FindAt and resource then
        source = Water.FindAt(record, resource.originX, resource.originY,
            resource.originZ or resource.z)
    end
    return source
end

local function resolveWaterTarget(record, resource, abstract)
    local source = resolveWater(record, resource)
    local target
    local targets
    if source and Water and Water.BuildApproach then
        target, targets = Water.BuildApproach(record, source)
        if target then
            target.sceneId = target.sceneId or "survival.drink.world"
            target.resourceKey = resource.resourceKey
            target.resourceKind = "world_water"
            return target, targets, source
        end
    end
    if abstract == true then
        return {
            x = number(resource.x, resource.originX or 0),
            y = number(resource.y, resource.originY or 0),
            z = number(resource.z, resource.originZ or 0),
            sceneId = "survival.drink.world",
            resourceKey = resource.resourceKey,
            resourceKind = "world_water",
        }, nil, resource
    end
    return nil, nil, source
end

local function isPendingRoomSnapshot(record, state, snapReason)
    if state or snapReason ~= "CAMP_RESOURCE_CAPTURE_PENDING" then
        return false
    end
    local order = Internal.CampContext(record)
    return order ~= nil and Internal.CampScope(order) == CampSite.SCOPES.ROOM
end

function Service.FindSleep(record, options)
    options = type(options) == "table" and options or {}
    local state, snapReason = Service.GetSnapshot(record, options.force == true)
    if isPendingRoomSnapshot(record, state, snapReason)
        and options.allowPendingFloor ~= true
    then
        return nil, nil, nil, "CAMP_RESOURCE_CAPTURE_PENDING"
    end
    local resources = state and state.resources or {}
    local selected
    local live = options.character
        or PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id) or nil
    for index = 1, #resources do
        local resource = resources[index]
        local sleepSurface = tostring(resource.sleepSurface or "")
        if tostring(resource.resourceKind or "") == "sleep_surface"
            and tostring(resource.detectorId or "") == sleepSurface
            and (sleepSurface == "bed" or sleepSurface == "sofa")
        then
            local target, targets = resolveSleep(resource, options.abstract,
                live, options.excludeKey, options.excludeReservationId)
            if target and Internal.TargetWithinCamp(record, target) then
                local priority = tonumber(resource.sleepPriority) or 0
                if not selected
                    or priority > selected.priority
                    or (priority == selected.priority
                        and tostring(resource.resourceKey or "")
                            < tostring(selected.resource.resourceKey or ""))
                then
                    selected = {
                        resource = resource, target = target, targets = targets,
                        priority = priority,
                    }
                end
            end
        end
    end
    if selected then
        return selected.resource, selected.target, selected.targets
    end
    if options.allowFloor ~= false then
        local campCtx = Internal.CampContext(record) or {}
        local resource = floorSlot(record, campCtx)
        local anchored = campHasAnchoredBuilding(campCtx)
        local indoor = isSquareIndoor(resource.x, resource.y, resource.z)
        if indoor == false then
            if isRaining() then
                return nil, nil, nil, "CAMP_SLEEP_RAIN_BLOCKED"
            end
            if anchored then
                return nil, nil, nil, "CAMP_SLEEP_OUTDOOR_BLOCKED"
            end
        elseif indoor == nil and not anchored and isRaining() then
            return nil, nil, nil, "CAMP_SLEEP_RAIN_BLOCKED"
        end
        return resource, {
            x = resource.x, y = resource.y, z = resource.z,
            sceneId = resource.sceneId, sleepSurface = resource.sleepSurface,
            bedType = "floor",
            resourceKey = resource.resourceKey,
            resourceKind = resource.resourceKind,
        }, nil
    end
    return nil, nil, nil, "CAMP_SLEEP_UNAVAILABLE"
end

function Service.FindSeat(record, options)
    options = type(options) == "table" and options or {}
    local state, snapReason = Service.GetSnapshot(record, options.force == true)
    if isPendingRoomSnapshot(record, state, snapReason)
        and options.allowPendingFloor ~= true
    then
        return nil, nil, nil, "CAMP_RESOURCE_CAPTURE_PENDING"
    end
    local resources = state and state.resources or {}
    local live = options.character
        or PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id) or nil
    local refX = live and live.getX and tonumber(live:getX())
        or tonumber(record and record.x)
    local refY = live and live.getY and tonumber(live:getY())
        or tonumber(record and record.y)
    local best
    for index = 1, #resources do
        local resource = resources[index]
        if tostring(resource.resourceKind or "") == "seating_surface"
            and not reserved(resource, options.excludeKey)
        then
            local target, targets = resolveSeat(
                resource, options.abstract, live)
            if target and Internal.TargetWithinCamp(record, target) then
                local distSq = 0
                if refX and refY and tonumber(target.x) and tonumber(target.y) then
                    local dx = tonumber(target.x) - refX
                    local dy = tonumber(target.y) - refY
                    distSq = dx * dx + dy * dy
                end
                if not best
                    or distSq < best.distSq
                    or (distSq == best.distSq
                        and tostring(resource.resourceKey or "")
                            < tostring(best.resource.resourceKey or ""))
                then
                    best = {
                        resource = resource,
                        target = target,
                        targets = targets,
                        distSq = distSq,
                    }
                end
            end
        end
    end
    if best then
        return best.resource, best.target, best.targets
    end
    if options.allowFloor ~= false then
        local campCtx = Internal.CampContext(record) or {}
        local resource = floorSeatSlot(record, campCtx)
        local anchored = campHasAnchoredBuilding(campCtx)
        local indoor = isSquareIndoor(resource.x, resource.y, resource.z)
        if indoor == false then
            if isRaining() then
                return nil, nil, nil, "CAMP_SEAT_RAIN_BLOCKED"
            end
            if anchored then
                return nil, nil, nil, "CAMP_SEAT_OUTDOOR_BLOCKED"
            end
        elseif indoor == nil and not anchored and isRaining() then
            return nil, nil, nil, "CAMP_SEAT_RAIN_BLOCKED"
        end
        local target = floorSeatTarget(resource)
        if Internal.TargetWithinCamp(record, target) then
            return resource, target, nil
        end
    end
    return nil, nil, nil, "CAMP_SEAT_UNAVAILABLE"
end

function Service.FindWater(record, options)
    options = type(options) == "table" and options or {}
    local state = Service.GetSnapshot(record, options.force == true)
    local resources = state and state.resources or {}
    local excludeKey = tostring(options.excludeKey or "")
    for index = 1, #resources do
        local resource = resources[index]
        local key = tostring(resource.resourceKey or "")
        if tostring(resource.resourceKind or "") == "water_source"
            and key ~= excludeKey and not reserved(resource, excludeKey)
        then
            local target, targets, source = resolveWaterTarget(
                record, resource, options.abstract == true)
            if target and Internal.TargetWithinCamp(record, target) then
                return resource, target, targets, source
            end
        end
    end
    return nil, nil, nil, nil, "CAMP_WATER_UNAVAILABLE"
end

local function reserve(record, resource, campId, target)
    local reservations = PNC.FacilityReservations
    if not reservations or not reservations.ReserveResource then
        return false, "CAMP_RESERVATIONS_UNAVAILABLE"
    end
    return reservations.ReserveResource(
        Internal.CampFacilityId(campId), resource, record.id, "sleep", 30000,
        {
            campId = campId, campResource = true,
            sleepSlotId = target and target.sleepSlotId,
            sleepCapacity = target and target.sleepCapacity
                or resource and resource.sleepCapacity,
        })
end

local function reserveSeat(record, resource, campId)
    local reservations = PNC.FacilityReservations
    if not reservations or not reservations.ReserveResource then
        return false, "CAMP_RESERVATIONS_UNAVAILABLE"
    end
    return reservations.ReserveResource(
        Internal.CampFacilityId(campId), resource, record.id, "living", 30000,
        { campId = campId, campResource = true })
end

local function reserveWater(record, resource, campId)
    local reservations = PNC.FacilityReservations
    if not reservations or not reservations.ReserveResource then
        return false, "CAMP_RESERVATIONS_UNAVAILABLE"
    end
    return reservations.ReserveResource(
        Internal.CampFacilityId(campId), resource, record.id, "world_water", 30000,
        { campId = campId, campResource = true })
end

Service.Capabilities = Service.Capabilities or {}

function Service.RegisterCapability(capability, handler)
    capability = tostring(capability or "")
    if capability == "" or type(handler) ~= "table" then
        return false, "INVALID_CAMP_CAPABILITY"
    end
    handler.capability = capability
    Service.Capabilities[capability] = handler
    return true, handler
end

function Service.UnregisterCapability(capability)
    capability = tostring(capability or "")
    if capability == "" or not Service.Capabilities[capability] then
        return false
    end
    Service.Capabilities[capability] = nil
    return true
end

local function genericFindByCapability(record, capability, options)
    options = type(options) == "table" and options or {}
    local state, snapReason = Service.GetSnapshot(record, options.force == true)
    if isPendingRoomSnapshot(record, state, snapReason)
        and options.allowPendingFloor ~= true
    then
        return nil, nil, nil, "CAMP_RESOURCE_CAPTURE_PENDING"
    end
    local resources = state and state.resources or {}
    local live = options.character
        or PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id) or nil
    local refX = live and live.getX and tonumber(live:getX())
        or tonumber(record and record.x)
    local refY = live and live.getY and tonumber(live:getY())
        or tonumber(record and record.y)
    local excludeKey = tostring(options.excludeKey or "")
    local registry = PNC.FacilityResources
    local best
    for index = 1, #resources do
        local resource = resources[index]
        local resCap = resource.capability
        if not resCap and registry and registry.GetDetector
            and resource.detectorId
        then
            local det = registry.GetDetector(resource.detectorId)
            resCap = det and det.capability or nil
        end
        local key = tostring(resource.resourceKey or "")
        if tostring(resCap or "") == capability
            and key ~= excludeKey
            and (resource.exclusive == false
                or not reserved(resource, options.excludeKey))
        then
            local targets = Targets and Targets.ResolveResource
                and Targets.ResolveResource(resource, {
                    abstract = options.abstract == true,
                    character = live,
                }) or nil
            local target = type(targets) == "table" and targets[1] or nil
            if not target and tonumber(resource.x) and tonumber(resource.y) then
                target = {
                    x = tonumber(resource.x),
                    y = tonumber(resource.y),
                    z = tonumber(resource.z) or 0,
                    resourceKey = key,
                    resourceKind = resource.resourceKind,
                }
            end
            if target and Internal.TargetWithinCamp(record, target) then
                local priority = tonumber(resource.priority) or 0
                local distSq = 0
                if refX and refY and tonumber(target.x) and tonumber(target.y) then
                    local dx = tonumber(target.x) - refX
                    local dy = tonumber(target.y) - refY
                    distSq = dx * dx + dy * dy
                end
                if not best
                    or priority > best.priority
                    or (priority == best.priority and distSq < best.distSq)
                    or (priority == best.priority and distSq == best.distSq
                        and key < tostring(best.resource.resourceKey or ""))
                then
                    best = {
                        resource = resource,
                        target = target,
                        targets = targets,
                        priority = priority,
                        distSq = distSq,
                    }
                end
            end
        end
    end
    if best then
        return best.resource, best.target, best.targets
    end
    return nil, nil, nil, "CAMP_RESOURCE_UNAVAILABLE"
end

function Service.FindByCapability(record, capability, options)
    capability = tostring(capability or "")
    if capability == "" then return nil, nil, nil, "CAPABILITY_REQUIRED" end
    local handler = Service.Capabilities[capability]
    if handler and type(handler.find) == "function" then
        return handler.find(record, options)
    end
    return genericFindByCapability(record, capability, options)
end

Service.RegisterCapability("sleep", {
    find = Service.FindSleep,
    reserve = reserve,
})
Service.RegisterCapability("living", {
    find = Service.FindSeat,
    reserve = reserveSeat,
})
Service.RegisterCapability("survival.drink.world", {
    find = Service.FindWater,
    reserve = reserveWater,
})

Internal.FloorSlot = floorSlot
Internal.FloorSeatSlot = floorSeatSlot
Internal.FloorSeatTarget = floorSeatTarget
Internal.Reserved = reserved
Internal.ResolveSleep = resolveSleep
Internal.ResolveSeat = resolveSeat
Internal.ResolveWater = resolveWater
Internal.ResolveWaterTarget = resolveWaterTarget
Internal.Reserve = reserve
Internal.ReserveSeat = reserveSeat
Internal.ReserveWater = reserveWater

return Service
