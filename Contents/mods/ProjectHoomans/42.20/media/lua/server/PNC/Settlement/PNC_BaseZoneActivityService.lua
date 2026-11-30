-- Unified dynamic activity & resource resolver for Base Zones and modular
-- Room Zones (living_room, dining_room, and future variants). Uses the single
-- shared FacilityResources detector registry, FacilityInteractionTargets,
-- FacilityReservations, and FacilityJobs pipeline with zero split systems.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.BaseZoneActivityService = PNC.BaseZoneActivityService or {}

local Service = PNC.BaseZoneActivityService
local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"

Service.FACILITY_ID_PREFIX = "base_zone:"

function Service.FacilityIdFor(base)
    return Service.FACILITY_ID_PREFIX .. tostring(base and base.id or "")
end

function Service.BaseIdFromFacilityId(facilityId)
    local text = tostring(facilityId or "")
    local prefix = Service.FACILITY_ID_PREFIX
    if string.sub(text, 1, #prefix) == prefix then
        return string.sub(text, #prefix + 1)
    end
    return nil
end

function Service.PseudoFacility(base, roomType)
    return {
        id = Service.FacilityIdFor(base),
        baseId = base.id,
        definitionId = "base_zone",
        roomType = roomType,
    }
end

local function baseRegionFor(base)
    local zone = base and base.baseZoneId and Zones.get(base.baseZoneId) or nil
    return zone and zone.geometry or nil, zone and zone.revision or 0
end

local function isResourceReserved(resource, target, excludeReservationId)
    local reservations = PNC.FacilityReservations
    if not reservations then return false end
    local key = tostring(resource and resource.resourceKey or "")
    if key == "" then return false end
    if type(reservations.IsResourceAvailable) == "function" then
        return not reservations.IsResourceAvailable(
            resource,
            target and target.sleepSlotId or nil,
            excludeReservationId
        )
    end
    return reservations.ByResource and reservations.ByResource[key] ~= nil
end

local function distanceSq(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return dx * dx + dy * dy
end

local function scanBaseResources(base, force)
    local region, rev = baseRegionFor(base)
    if not region or not PNC.FacilityResources
        or type(PNC.FacilityResources.GetRegionScan) ~= "function"
    then return {} end
    local scan = PNC.FacilityResources.GetRegionScan(
        "base_zone:" .. tostring(base.id),
        region,
        tonumber(base.revision) or rev or 0,
        { force = force == true }
    )
    return scan and scan.resources or {}
end

local function scanRoomResources(base, roomEntry, force)
    if not base or not roomEntry or not roomEntry.region
        or not PNC.FacilityResources
        or type(PNC.FacilityResources.GetRegionScan) ~= "function"
    then return {} end
    local scan = PNC.FacilityResources.GetRegionScan(
        "room:" .. tostring(base.id) .. ":" .. tostring(roomEntry.roomType),
        roomEntry.region,
        tonumber(roomEntry.revision) or tonumber(base.revision) or 0,
        {
            force = force == true,
            detectorIds = roomEntry.definition and roomEntry.definition.detectorIds or nil,
        }
    )
    return scan and scan.resources or {}
end

local function findBestSeatInResources(record, resources, options)
    options = type(options) == "table" and options or {}
    local targetsSvc = PNC.FacilityInteractionTargets
    if not targetsSvc or type(targetsSvc.ResolveResource) ~= "function" then
        return nil
    end
    local live = options.character
        or (PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id)) or nil
    local refX = live and live.getX and tonumber(live:getX()) or tonumber(record.x) or 0
    local refY = live and live.getY and tonumber(live:getY()) or tonumber(record.y) or 0
    local preferTable = options.preferTableAdjacent == true
    local best

    for i = 1, #(resources or {}) do
        local res = resources[i]
        if tostring(res.resourceKind or "") == "seating_surface"
            and not isResourceReserved(res, nil, options.excludeReservationId)
        then
            local targets = targetsSvc.ResolveResource(res, {
                abstract = options.abstract == true,
                character = live,
            }) or {}
            local target = targets[1]
            if target and target.validSpot ~= false then
                local dist = distanceSq(refX, refY, target.x, target.y)
                local tableBonus = (preferTable and res.hasAdjacentTable == true) and 1 or 0
                local key = tostring(res.resourceKey or "")
                if not best
                    or tableBonus > best.tableBonus
                    or (tableBonus == best.tableBonus and dist < best.dist)
                    or (tableBonus == best.tableBonus and dist == best.dist
                        and key < tostring(best.resource.resourceKey or ""))
                then
                    best = {
                        resource = res, target = target, targets = targets,
                        tableBonus = tableBonus, dist = dist,
                    }
                end
            end
        end
    end
    return best
end

function Service.PreviewLiving(record, base)
    if not record or not base then return nil end
    local roomSvc = PNC.RoomZoneService
    local roomEntries = roomSvc and roomSvc.ListByCapability
        and roomSvc.ListByCapability(base, "living") or {}
    for i = 1, #roomEntries do
        local resources = scanRoomResources(base, roomEntries[i], false)
        local seat = findBestSeatInResources(record, resources, {
            preferTableAdjacent = roomEntries[i].definition
                and roomEntries[i].definition.preferTableAdjacent == true,
        })
        if seat then
            return {
                camp = false, baseId = base.id,
                facilityId = Service.FacilityIdFor(base),
                roomType = roomEntries[i].roomType,
                resourceKey = seat.resource.resourceKey,
                x = tonumber(seat.target.x) or tonumber(record.x) or 0,
                y = tonumber(seat.target.y) or tonumber(record.y) or 0,
            }
        end
    end
    local baseSeat = findBestSeatInResources(record, scanBaseResources(base, false), {})
    if baseSeat then
        return {
            camp = false, baseId = base.id,
            facilityId = Service.FacilityIdFor(base),
            resourceKey = baseSeat.resource.resourceKey,
            x = tonumber(baseSeat.target.x) or tonumber(record.x) or 0,
            y = tonumber(baseSeat.target.y) or tonumber(record.y) or 0,
        }
    end
    return nil
end

function Service.AcquireLiving(record, base, options)
    options = type(options) == "table" and options or {}
    if not record or not base then return nil, "BASE_NOT_FOUND" end
    local roomSvc = PNC.RoomZoneService
    local roomEntries = roomSvc and roomSvc.ListByCapability
        and roomSvc.ListByCapability(base, "living") or {}
    local chosen, chosenRoomType
    for i = 1, #roomEntries do
        chosen = findBestSeatInResources(record, scanRoomResources(base, roomEntries[i], options.force), {
            abstract = options.abstract == true,
            character = options.character,
            preferTableAdjacent = roomEntries[i].definition
                and roomEntries[i].definition.preferTableAdjacent == true,
        })
        if chosen then
            chosenRoomType = roomEntries[i].roomType
            break
        end
    end
    if not chosen then
        chosen = findBestSeatInResources(record, scanBaseResources(base, options.force), {
            abstract = options.abstract == true, character = options.character,
        })
    end
    if not chosen then return nil, "BASE_SEAT_UNAVAILABLE" end
    local reservations = PNC.FacilityReservations
    local facilityId = Service.FacilityIdFor(base)
    local okRes, reservation = false, "RESERVATIONS_UNAVAILABLE"
    if reservations and reservations.ReserveResource then
        okRes, reservation = reservations.ReserveResource(
            facilityId, chosen.resource, record.id, "living",
            tonumber(options.ttlMs) or 30000,
            { baseId = base.id, roomType = chosenRoomType, baseZoneResource = true }
        )
    end
    if not okRes or not reservation then
        return nil, reservation or "SEAT_RESERVATION_FAILED"
    end
    return {
        ok = true,
        facility = Service.PseudoFacility(base, chosenRoomType),
        facilityId = facilityId, baseId = base.id, roomType = chosenRoomType,
        reservationId = reservation.id, resource = chosen.resource,
        resourceKey = chosen.resource.resourceKey,
        resourceKind = chosen.resource.resourceKind or "seating_surface",
        target = chosen.target, targets = chosen.targets,
        approachCandidates = chosen.targets, seating = true,
    }
end

function Service.AcquireDining(record, base, options)
    options = type(options) == "table" and options or {}
    if not record or not base then return nil, "BASE_NOT_FOUND" end
    local roomSvc = PNC.RoomZoneService
    local roomEntries = roomSvc and roomSvc.ListByCapability
        and roomSvc.ListByCapability(base, "food.dine") or {}
    local chosen, chosenRoomType, fallbackRegion
    for i = 1, #roomEntries do
        fallbackRegion = fallbackRegion or roomEntries[i].region
        chosen = findBestSeatInResources(record, scanRoomResources(base, roomEntries[i], options.force), {
            abstract = options.abstract == true, character = options.character,
            preferTableAdjacent = true,
        })
        if chosen then
            chosenRoomType = roomEntries[i].roomType
            break
        end
    end
    if not chosen then
        chosen = findBestSeatInResources(record, scanBaseResources(base, options.force), {
            abstract = options.abstract == true, character = options.character,
            preferTableAdjacent = true,
        })
    end
    local facilityId = Service.FacilityIdFor(base)
    if chosen then
        local reservations = PNC.FacilityReservations
        local okRes, reservation = false, "RESERVATIONS_UNAVAILABLE"
        if reservations and reservations.ReserveResource then
            okRes, reservation = reservations.ReserveResource(
                facilityId, chosen.resource, record.id, "food.dine",
                tonumber(options.ttlMs) or 30000,
                { baseId = base.id, roomType = chosenRoomType, baseZoneResource = true }
            )
        end
        if okRes and reservation then
            return {
                ok = true,
                facility = Service.PseudoFacility(base, chosenRoomType),
                facilityId = facilityId, baseId = base.id, roomType = chosenRoomType,
                reservationId = reservation.id, resource = chosen.resource,
                resourceKey = chosen.resource.resourceKey, resourceKind = "personal_food",
                target = chosen.target, targets = chosen.targets,
                approachCandidates = chosen.targets, seating = true,
            }
        end
    end
    local region = fallbackRegion or baseRegionFor(base)
    if not region then return nil, "BASE_DINING_UNAVAILABLE" end
    local slot = PNC.InteriorSlotAnalyzer
        and PNC.InteriorSlotAnalyzer.PickSlotForNPC(region, record.id, {
            cacheKey = fallbackRegion and ("room:" .. tostring(base.id) .. ":dining_room")
                or ("base_zone:" .. tostring(base.id)),
            revision = base.revision, z = tonumber(record.z),
        }) or nil
    if not slot then return nil, "BASE_DINING_SLOT_UNAVAILABLE" end
    return {
        ok = true,
        facility = Service.PseudoFacility(base, chosenRoomType),
        facilityId = facilityId, baseId = base.id, roomType = chosenRoomType,
        resourceKey = facilityId .. ":dine_slot:" .. tostring(record.id),
        resourceKind = "personal_food",
        target = { x = slot.x + 0.5, y = slot.y + 0.5, z = slot.z or tonumber(record.z) or 0, stopDistance = 0.6 },
    }
end

local function isMedicalPriority(record, options)
    if options and options.medical == true then return true end
    local rt = record and record.runtime or nil
    if rt and (rt.medicalCare ~= nil or rt.treatment ~= nil) then return true end
    local health = record and record.health or nil
    if health and (health.bleeding == true or (tonumber(health.injurySeverity) or 0) >= 0.35) then
        return true
    end
    return false
end

function Service.AcquireSleep(record, base, options)
    options = type(options) == "table" and options or {}
    if not record or not base then return nil, "BASE_NOT_FOUND" end
    local targetsSvc = PNC.FacilityInteractionTargets
    local designations = PNC.ObjectDesignationService
    local live = options.character
        or (PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id)) or nil
    local refX = live and live.getX and tonumber(live:getX()) or tonumber(record.x) or 0
    local refY = live and live.getY and tonumber(live:getY()) or tonumber(record.y) or 0
    local medical = isMedicalPriority(record, options)
    local ownedBedKey = designations and designations.GetOwnerBedKey
        and designations.GetOwnerBedKey(base, record.id) or nil
    local resources = scanBaseResources(base, options.force)
    if ownedBedKey and not options.force then
        local foundOwned = false
        for i = 1, #resources do
            if tostring(resources[i].resourceKey or "") == tostring(ownedBedKey) then
                foundOwned = true
                break
            end
        end
        if not foundOwned then
            resources = scanBaseResources(base, true)
        end
    end
    local best

    for i = 1, #resources do
        local res = resources[i]
        local sleepSurface = tostring(res.sleepSurface or "")
        if tostring(res.resourceKind or "") == "sleep_surface"
            and (sleepSurface == "bed" or sleepSurface == "sofa")
        then
            local key = tostring(res.resourceKey or "")
            local isHospital = designations and designations.IsHospitalBed(base, key) == true
            local owner = designations and designations.GetOwner(base, key) or nil
            local isOwnedBySelf = owner ~= nil and owner == tostring(record.id)
            local isOwnedByOther = owner ~= nil and not isOwnedBySelf

            local allowed, tier = true, 0
            if medical then
                if isHospital then tier = 400
                elseif isOwnedBySelf then tier = 300
                elseif not isOwnedByOther and sleepSurface == "bed" then tier = 200
                elseif not isOwnedByOther and sleepSurface == "sofa" then tier = 100
                else allowed = false end
            else
                if isHospital or isOwnedByOther then
                    allowed = false
                elseif ownedBedKey then
                    -- In Base Zone, a colonist with a dedicated bed strictly uses
                    -- their own bed instead of drifting to communal beds.
                    if isOwnedBySelf then
                        tier = 300
                    else
                        allowed = false
                    end
                elseif sleepSurface == "bed" then
                    tier = 200
                else
                    tier = 100
                end
            end

            if allowed and targetsSvc and type(targetsSvc.ResolveResource) == "function" then
                local targets = targetsSvc.ResolveResource(res, {
                    abstract = options.abstract == true, character = live,
                }) or {}
                local chosenTarget
                for tIdx = 1, #targets do
                    local cand = targets[tIdx]
                    if cand
                        and (not PNC.FacilityResources.IsValidSleepTarget
                            or PNC.FacilityResources.IsValidSleepTarget(res, cand))
                        and not isResourceReserved(res, cand, options.excludeReservationId)
                    then
                        chosenTarget = cand
                        break
                    end
                end
                if chosenTarget then
                    local dist = distanceSq(refX, refY, chosenTarget.x, chosenTarget.y)
                    local qPrio = tonumber(res.sleepPriority) or 0
                    if not best or tier > best.tier
                        or (tier == best.tier and qPrio > best.qPrio)
                        or (tier == best.tier and qPrio == best.qPrio and dist < best.dist)
                        or (tier == best.tier and qPrio == best.qPrio and dist == best.dist
                            and key < tostring(best.resource.resourceKey or ""))
                    then
                        best = {
                            resource = res, target = chosenTarget, targets = targets,
                            tier = tier, qPrio = qPrio, dist = dist,
                            ownedBySelf = isOwnedBySelf, isHospital = isHospital,
                        }
                    end
                end
            end
        end
    end

    local facilityId = Service.FacilityIdFor(base)
    if best then
        local reservations = PNC.FacilityReservations
        local okRes, reservation = false, "RESERVATIONS_UNAVAILABLE"
        if reservations and reservations.ReserveResource then
            okRes, reservation = reservations.ReserveResource(
                facilityId, best.resource, record.id, "sleep",
                tonumber(options.ttlMs) or 30000,
                {
                    baseId = base.id, baseZoneResource = true,
                    sleepSlotId = best.target.sleepSlotId,
                    sleepCapacity = best.target.sleepCapacity or best.resource.sleepCapacity,
                }
            )
        end
        if okRes and reservation then
            return {
                ok = true,
                facility = Service.PseudoFacility(base, nil),
                facilityId = facilityId, baseId = base.id,
                reservationId = reservation.id, resource = best.resource,
                resourceKey = best.resource.resourceKey, resourceKind = "sleep_surface",
                sleepSurface = best.resource.sleepSurface,
                bedType = best.resource.bedType or "averageBed",
                sleepVariant = best.isHospital and "HOME_HOSPITAL" or "HOME_BASE",
                sleepTargetPolicy = best.ownedBySelf and "OWNED_BED" or "BASE_BED_FIRST",
                ownedBed = best.ownedBySelf == true,
                target = best.target, targets = best.targets,
                approachCandidates = best.target.approachCandidates or best.targets,
            }
        end
    end

    local region = baseRegionFor(base)
    if not region then return nil, "BASE_SLEEP_UNAVAILABLE" end
    local slot = PNC.InteriorSlotAnalyzer
        and PNC.InteriorSlotAnalyzer.PickSlotForNPC(region, record.id, {
            cacheKey = "base_zone:" .. tostring(base.id),
            revision = base.revision, z = tonumber(record.z),
        }) or nil
    if not slot then return nil, "BASE_SLEEP_FLOOR_UNAVAILABLE" end
    local floorKey = facilityId .. ":floor:" .. tostring(record.id)
    return {
        ok = true,
        facility = Service.PseudoFacility(base, nil),
        facilityId = facilityId, baseId = base.id,
        resourceKey = floorKey, resourceKind = "floor_sleep",
        sleepSurface = "floor", bedType = "floor", sleepVariant = "HOME_BASE",
        sleepTargetPolicy = "BASE_FLOOR_FALLBACK",
        target = {
            x = slot.x + 0.5, y = slot.y + 0.5, z = slot.z or tonumber(record.z) or 0,
            sceneId = "facility.sleep.floor", sleepSurface = "floor", bedType = "floor",
            resourceKey = floorKey, resourceKind = "floor_sleep",
        },
    }
end

function Service.ResolveActivityTarget(record)
    local activity = record and record.runtime
        and record.runtime.facilityActivity or record and record.orderSpec or nil
    if not activity then return nil end
    local baseId = Service.BaseIdFromFacilityId(activity.facilityId)
    if not baseId then return nil end
    local base = PNC.BaseService and PNC.BaseService.Get(baseId) or nil
    if not base then return nil end
    local key = tostring(activity.resourceKey or "")
    if key == "" then return nil end
    local resKind = tostring(activity.resourceKind or "")
    if resKind == "floor_sleep" or string.find(key, ":floor:", 1, true)
        or string.find(key, ":dine_slot:", 1, true)
    then
        return nil
    end
    local live = PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
    local targetsSvc = PNC.FacilityInteractionTargets
    if not targetsSvc or type(targetsSvc.ResolveResource) ~= "function" then return nil end
    local function findIn(resources)
        for i = 1, #(resources or {}) do
            local res = resources[i]
            if tostring(res.resourceKey or "") == key then
                local targets = targetsSvc.ResolveResource(res, {
                    abstract = live == nil, character = live,
                }) or {}
                if targets[1]
                    and (tostring(activity.capability or "") ~= "sleep"
                        or not PNC.FacilityResources.IsValidSleepTarget
                        or PNC.FacilityResources.IsValidSleepTarget(res, targets[1]))
                then
                    return targets[1], res
                end
            end
        end
        return nil
    end
    local target, res = findIn(scanBaseResources(base, false))
    if target then return target, res end
    return findIn(scanBaseResources(base, true))
end

return Service
