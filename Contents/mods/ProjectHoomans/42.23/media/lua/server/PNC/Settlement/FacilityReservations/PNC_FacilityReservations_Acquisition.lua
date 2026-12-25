if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Reservations = PNC.FacilityReservations
local H = Reservations.Internal
local Definitions = PNC.FacilityDefinitions

local function isWorkCapability(capability)
    capability = tostring(capability or "")
    return capability == "farm.work" or string.sub(capability, 1, 5) == "work."
end

function H.LaborTarget(facility, capability)
    if not isWorkCapability(capability)
        or not facility or not Definitions
        or not Definitions.RequiresWorkZone
        or Definitions.RequiresWorkZone(
            facility.definitionId, facility.level) ~= true
    then
        return nil
    end
    for componentId, present in pairs(facility and facility.componentIds or {}) do
        if present == true then
            local component = PNC.SettlementRepository.GetComponent(componentId)
            if component and component.role == "work.zone" then
                if component.kind == "anchor" then
                    return { x = (tonumber(component.x) or 0) + 0.5,
                        y = (tonumber(component.y) or 0) + 0.5,
                        z = tonumber(component.z) or 0 }
                end
                if component.kind == "region" then
                    local target = H.RegionTarget(component)
                    if target then return target end
                end
            end
        end
    end
    return nil
end

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function H.RegionTarget(component)
    local zKeys = {}
    local z
    local level
    local yKeys
    local y
    local spans
    for z, _ in pairs(component and component.region
        and component.region.levels or {})
    do
        zKeys[#zKeys + 1] = z
    end
    PC_Util.sort(zKeys, compareStringAsc)
    local zIndex
    local yIndex
    for zIndex = 1, #zKeys do
        z = zKeys[zIndex]
        level = component.region.levels[z]
        yKeys = {}
        for y, _ in pairs(level.rows or {}) do yKeys[#yKeys + 1] = y end
        PC_Util.sort(yKeys, compareStringAsc)
        for yIndex = 1, #yKeys do
            y = yKeys[yIndex]
            spans = level.rows[y]
            if spans and spans[1] ~= nil then
                return { x = spans[1] + 0.5, y = y + 0.5, z = z }
            end
        end
    end
    return nil
end

function PNC.FacilityService.AcquireActivity(baseId, npcId, capability,
    options)
    options = type(options) == "table" and options or {}
    local liveCharacter = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(npcId) or nil
    local selectionOptions = {}
    for key, value in pairs(options) do selectionOptions[key] = value end
    selectionOptions.character = liveCharacter
    selectionOptions.npcId = tostring(npcId or "")
    local facilities = PNC.FacilityService.ListByCapability(baseId, capability,
        options.stationId)
    local requested = options.componentId and PNC.SettlementRepository
        .GetComponent(options.componentId) or nil
    for index = 1, #facilities do
        local facility = facilities[index]
        local resourceBinding = PNC.FacilityResources
            and PNC.FacilityResources.GetBinding
            and PNC.FacilityResources.GetBinding(facility, capability)
        if resourceBinding then
            local selected = PNC.FacilityResources.Select(
                facility, capability, selectionOptions)
            if selected then
                local reservationMetadata = {}
                for key, value in pairs(options) do
                    reservationMetadata[key] = value
                end
                if tostring(capability or "") == "sleep" then
                    reservationMetadata.sleepSlotId = selected.sleepSlotId
                        or selected.target and selected.target.sleepSlotId
                    reservationMetadata.sleepCapacity = selected.sleepCapacity
                        or selected.target and selected.target.sleepCapacity
                        or selected.resource
                            and selected.resource.sleepCapacity
                end
                local ok, reservation = Reservations.ReserveResource(
                    facility.id, selected.resource, npcId, capability,
                    options.ttlMs, reservationMetadata)
                if ok then
                    return {
                        ok = true,
                        reservationId = reservation.id,
                        facilityId = facility.id,
                        componentId = nil,
                        role = selected.role or resourceBinding.role,
                        target = selected.target,
                        targets = selected.targets,
                        resource = selected.resource,
                        resourceKind = selected.resourceKind,
                        resourceKey = selected.resourceKey,
                        sleepSlotId = selected.sleepSlotId
                            or selected.target and selected.target.sleepSlotId,
                        sleepSlotIndex = selected.target
                            and selected.target.sleepSlotIndex,
                        sleepCapacity = selected.sleepCapacity
                            or selected.target and selected.target.sleepCapacity,
                        floorSeating = selected.floorSeating == true
                            or selected.resource
                                and selected.resource.floorSeating == true
                            or selected.target and selected.target.floorSeating
                                == true,
                        scanStatus = selected.scanStatus,
                        abstract = options.abstract == true,
                        facility = facility,
                    }
                end
            end
        else
            local targetValid = options.abstract == true
                or options.deferWorldValidation == true
                or PNC.FacilityService.RevalidateTargets(facility)
            local component
            if options.componentId and requested
                and requested.facilityId == facility.id
                and (not H.IsExclusiveComponent(requested)
                    or not Reservations.ByComponent[requested.id])
            then
                component = requested
            elseif not options.componentId then
                component = H.ComponentForCapability(facility, capability)
            end
            if targetValid and component then
                local definition = Definitions.Get(facility.definitionId)
                local targetContext = {}
                for key, value in pairs(options) do
                    targetContext[key] = value
                end
                targetContext.character = liveCharacter
                targetContext.facility = facility
                targetContext.capability = capability
                if definition and definition.workstationApproach == true then
                    targetContext.targetResolver = definition.workstationTargetResolver
                        or "workstationEdge"
                end
                local targets = PNC.FacilityInteractionTargets
                    and PNC.FacilityInteractionTargets.Resolve(component,
                        targetContext) or {}
                local target = targets[1]
                    or component.kind == "region" and H.RegionTarget(component)
                target = H.LaborTarget(facility, capability) or target
                -- A strict workstation-edge resolver must not reserve a
                -- station when the live object has no usable approach tile.
                if target then
                    local ok, reservation = Reservations.Reserve(facility.id,
                        component.id, npcId, capability, options.ttlMs, options)
                    if ok then
                        return {
                            ok = true,
                            reservationId = reservation.id,
                            facilityId = facility.id,
                            componentId = component.id,
                            role = component.role,
                            target = target,
                            targets = targets,
                            abstract = options.abstract == true,
                            facility = facility,
                        }
                    end
                end
            end
        end
    end
    return { ok = false, reason = "NO_ACTIVITY_CAPACITY" }
end

return Reservations
