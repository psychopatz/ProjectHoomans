-- RimWorld-style world-object designations inside a Base Zone.
-- Supports sleepable object roles ("bedroom" vs "hospital") and optional
-- colonist ownership ("ownerNpcId") with mood bonuses when sleeping in an
-- owned bed. Unset sleepables default to communal bedroom usage.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ObjectDesignationService = PNC.ObjectDesignationService or {}

local Service = PNC.ObjectDesignationService
local Repository = PNC.SettlementRepository
local Validation = PNC.BaseValidationService
local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"

Service.ROLES = {
    BEDROOM = "bedroom",
    HOSPITAL = "hospital",
}

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function touch(base)
    base.revision = (tonumber(base.revision) or 0) + 1
    if Repository and Repository.MarkDirty then Repository.MarkDirty() end
end

local function resolveBase(player, args)
    if args and args.baseId and tostring(args.baseId) ~= "" then
        return PNC.BaseService and PNC.BaseService.Get(args.baseId) or nil
    end
    if args and args.colonyId and tostring(args.colonyId) ~= "" then
        return PNC.BaseService and PNC.BaseService.GetForColony(args.colonyId) or nil
    end
    if player and PNC.FactionService and PNC.FactionService.GetPlayerFaction then
        local faction = PNC.FactionService.GetPlayerFaction(player)
        if faction and faction.id and PNC.BaseService then
            return PNC.BaseService.GetForFaction(faction.id)
        end
    end
    return nil
end

function Service.Get(base, resourceKey)
    if not base or type(base.objectDesignations) ~= "table" then return nil end
    local key = tostring(resourceKey or "")
    if key == "" then return nil end
    return base.objectDesignations[key]
end

function Service.GetRole(base, resourceKey)
    local entry = Service.Get(base, resourceKey)
    if entry and tostring(entry.role or "") == Service.ROLES.HOSPITAL then
        return Service.ROLES.HOSPITAL
    end
    return Service.ROLES.BEDROOM
end

function Service.GetOwner(base, resourceKey)
    local entry = Service.Get(base, resourceKey)
    if entry and tostring(entry.role or "") == Service.ROLES.BEDROOM
        and entry.ownerNpcId ~= nil and tostring(entry.ownerNpcId) ~= ""
    then
        return tostring(entry.ownerNpcId)
    end
    return nil
end

function Service.IsHospitalBed(base, resourceKey)
    return Service.GetRole(base, resourceKey) == Service.ROLES.HOSPITAL
end

function Service.IsOwnedByOther(base, resourceKey, npcId)
    local owner = Service.GetOwner(base, resourceKey)
    if not owner then return false end
    return owner ~= tostring(npcId or "")
end

function Service.GetOwnerBedKey(base, npcId)
    if not base or type(base.objectDesignations) ~= "table" then return nil end
    local target = tostring(npcId or "")
    if target == "" then return nil end
    for key, entry in pairs(base.objectDesignations) do
        if type(entry) == "table"
            and tostring(entry.role or "") == Service.ROLES.BEDROOM
            and tostring(entry.ownerNpcId or "") == target
        then
            return key, entry
        end
    end
    return nil
end

local function collectReservationsForKey(resourceKey)
    local reservations = PNC.FacilityReservations
    local out = {}
    local seen = {}
    if not reservations or tostring(resourceKey or "") == "" then return out end
    local key = tostring(resourceKey)
    local byId = reservations.ByID or {}
    local directId = reservations.ByResource and reservations.ByResource[key] or nil
    if directId and byId[directId] and not seen[directId] then
        seen[directId] = true
        out[#out + 1] = byId[directId]
    end
    local prefix = key .. ":"
    for slotKey, resId in pairs(reservations.ByResourceSlot or {}) do
        if string.sub(tostring(slotKey), 1, #prefix) == prefix
            and byId[resId] and not seen[resId]
        then
            seen[resId] = true
            out[#out + 1] = byId[resId]
        end
    end
    return out
end

local function compareByNameAsc(a, b) return a.name < b.name end

function Service.GetActiveUsers(resourceKey)
    local list = collectReservationsForKey(resourceKey)
    local out = {}
    local seenNpc = {}
    for i = 1, #list do
        local res = list[i]
        local npcId = res and res.npcId and tostring(res.npcId) or nil
        if npcId and not seenNpc[npcId] then
            seenNpc[npcId] = true
            local rec = PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
            local name = rec and (rec.name or rec.displayName or rec.fullName) or npcId
            out[#out + 1] = { id = npcId, name = tostring(name) }
        end
    end
    PC_Util.sort(out, compareByNameAsc)
    return out
end

local function isMedicalOccupant(record)
    if not record then return false end
    local rt = record.runtime
    if rt and (rt.medicalCare ~= nil or rt.treatment ~= nil) then return true end
    local act = rt and rt.facilityActivity or nil
    if act and tostring(act.sleepVariant or "") == "HOME_HOSPITAL" then return true end
    local health = record.health
    if health and (health.bleeding == true or (tonumber(health.injurySeverity) or 0) >= 0.35) then
        return true
    end
    return false
end

function Service.EvictIncompatibleOccupants(base, resourceKey, role, ownerNpcId, previousRole)
    local list = collectReservationsForKey(resourceKey)
    local evicted = 0
    for i = 1, #list do
        local res = list[i]
        local npcId = res and res.npcId and tostring(res.npcId) or nil
        local rec = npcId and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
        local shouldEvict = false
        if role == Service.ROLES.HOSPITAL then
            shouldEvict = not isMedicalOccupant(rec)
        elseif role == Service.ROLES.BEDROOM and ownerNpcId then
            shouldEvict = npcId ~= tostring(ownerNpcId)
        elseif role == Service.ROLES.BEDROOM and previousRole == Service.ROLES.HOSPITAL then
            local act = rec and rec.runtime and rec.runtime.facilityActivity or nil
            shouldEvict = act ~= nil and tostring(act.sleepVariant or "") == "HOME_HOSPITAL"
        end
        if shouldEvict then
            if rec and PNC.FacilityJobs and type(PNC.FacilityJobs.Stop) == "function" then
                PNC.FacilityJobs.Stop(rec, "bed_designation_changed")
            end
            if PNC.FacilityReservations and type(PNC.FacilityReservations.Release) == "function" then
                PNC.FacilityReservations.Release(res.id, "bed_designation_changed")
            end
            evicted = evicted + 1
        end
    end
    return evicted
end

function Service.SetDesignation(player, args)
    args = type(args) == "table" and args or {}
    local base = resolveBase(player, args)
    if not base then return { ok = false, reason = "BASE_NOT_FOUND" } end
    if Validation and Validation.CanUse and not Validation.CanUse(player, base) then
        return { ok = false, reason = "NO_PERMISSION" }
    end
    local resourceKey = tostring(args.resourceKey or "")
    if resourceKey == "" then return { ok = false, reason = "RESOURCE_KEY_REQUIRED" } end

    local baseZone = Zones.get(base.baseZoneId)
    local baseRegion = baseZone and baseZone.geometry or nil
    local x = tonumber(args.x)
    local y = tonumber(args.y)
    local z = tonumber(args.z) or 0
    local footprint = type(args.footprintTiles) == "table" and args.footprintTiles or nil
    if baseRegion then
        if footprint and #footprint > 0 then
            for i = 1, #footprint do
                local ft = footprint[i]
                local fx, fy = tonumber(ft and ft.x), tonumber(ft and ft.y)
                local fz = tonumber(ft and ft.z) or z
                if fx and fy and not GridRegion.containsPoint(
                    baseRegion, math.floor(fx), math.floor(fy), math.floor(fz))
                then
                    return { ok = false, reason = "OBJECT_OUTSIDE_BASE" }
                end
            end
        elseif x and y then
            if not GridRegion.containsPoint(
                baseRegion, math.floor(x), math.floor(y), math.floor(z))
            then
                return { ok = false, reason = "OBJECT_OUTSIDE_BASE" }
            end
        end
    end

    local role = string.lower(tostring(args.role or "bedroom"))
    if role == "communal" or role == "clear" or role == "" then
        role = Service.ROLES.BEDROOM
        args.ownerNpcId = nil
    end
    if role ~= Service.ROLES.BEDROOM and role ~= Service.ROLES.HOSPITAL then
        return { ok = false, reason = "INVALID_DESIGNATION_ROLE" }
    end

    local ownerNpcId = nil
    if role == Service.ROLES.BEDROOM
        and args.ownerNpcId ~= nil and tostring(args.ownerNpcId) ~= ""
    then
        ownerNpcId = tostring(args.ownerNpcId)
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(ownerNpcId) or nil
        if not record or record.alive == false then
            return { ok = false, reason = "OWNER_NPC_NOT_FOUND" }
        end
    end

    base.objectDesignations = type(base.objectDesignations) == "table"
        and base.objectDesignations or {}
    local previousEntry = base.objectDesignations[resourceKey]
    local previousRole = previousEntry and tostring(previousEntry.role or Service.ROLES.BEDROOM)
        or Service.ROLES.BEDROOM

    if ownerNpcId then
        for existingKey, existing in pairs(base.objectDesignations) do
            if existingKey ~= resourceKey and type(existing) == "table"
                and tostring(existing.ownerNpcId or "") == ownerNpcId
            then
                existing.ownerNpcId = nil
                if tostring(existing.role or "") == Service.ROLES.BEDROOM then
                    base.objectDesignations[existingKey] = nil
                end
            end
        end
    end

    if role == Service.ROLES.BEDROOM and not ownerNpcId then
        base.objectDesignations[resourceKey] = nil
    else
        base.objectDesignations[resourceKey] = {
            resourceKey = resourceKey,
            role = role,
            ownerNpcId = ownerNpcId,
            x = x and math.floor(x) or nil,
            y = y and math.floor(y) or nil,
            z = x and y and math.floor(z) or nil,
            footprintTiles = footprint,
            updatedAt = nowMs(),
        }
    end

    local evicted = Service.EvictIncompatibleOccupants(
        base, resourceKey, role, ownerNpcId, previousRole)
    touch(base)
    return {
        ok = true,
        base = base,
        details = {
            baseId = base.id,
            resourceKey = resourceKey,
            role = role,
            ownerNpcId = ownerNpcId,
            evictedCount = evicted,
        },
    }
end

function Service.PruneOutsideBase(base)
    if not base or type(base.objectDesignations) ~= "table" then return 0 end
    local baseZone = Zones.get(base.baseZoneId)
    local baseRegion = baseZone and baseZone.geometry or nil
    if not baseRegion then return 0 end
    local removed = 0
    for key, entry in pairs(base.objectDesignations) do
        if type(entry) == "table" then
            local outside = false
            if type(entry.footprintTiles) == "table" and #entry.footprintTiles > 0 then
                for i = 1, #entry.footprintTiles do
                    local ft = entry.footprintTiles[i]
                    if ft and tonumber(ft.x) and tonumber(ft.y)
                        and not GridRegion.containsPoint(
                            baseRegion, math.floor(ft.x), math.floor(ft.y), math.floor(tonumber(ft.z) or 0))
                    then
                        outside = true
                        break
                    end
                end
            elseif tonumber(entry.x) and tonumber(entry.y) then
                if not GridRegion.containsPoint(
                    baseRegion, math.floor(entry.x), math.floor(entry.y), math.floor(tonumber(entry.z) or 0))
                then
                    outside = true
                end
            end
            if outside then
                base.objectDesignations[key] = nil
                removed = removed + 1
            end
        end
    end
    if removed > 0 then touch(base) end
    return removed
end

function Service.ClearForNPC(npcId)
    local target = tostring(npcId or "")
    if target == "" or not Repository or not Repository.State then return false end
    local changed = false
    for _, base in pairs(Repository.State.bases or {}) do
        if type(base.objectDesignations) == "table" then
            for key, entry in pairs(base.objectDesignations) do
                if type(entry) == "table"
                    and tostring(entry.ownerNpcId or "") == target
                then
                    entry.ownerNpcId = nil
                    if tostring(entry.role or "") == Service.ROLES.BEDROOM then
                        base.objectDesignations[key] = nil
                    end
                    touch(base)
                    changed = true
                end
            end
        end
    end
    return changed
end

function Service.ApplyOwnedBedMoodBoost(record, base, resourceKey, isIndoor)
    if not record or not base or not resourceKey then return false end
    local owner = Service.GetOwner(base, resourceKey)
    if owner ~= tostring(record.id or "") then return false end
    local mood = PNC.Mood
    if mood and type(mood.Adjust) == "function" then
        mood.Adjust(record, "unhappiness", isIndoor and -6 or -4)
        mood.Adjust(record, "stress", isIndoor and -0.06 or -0.04)
        return true
    end
    return false
end

function Service.BuildSnapshot(base)
    local output = {}
    if not base or type(base.objectDesignations) ~= "table" then return output end
    for key, entry in pairs(base.objectDesignations) do
        if type(entry) == "table" then
            local ownerName = nil
            if entry.ownerNpcId and PNC.Registry and PNC.Registry.Get then
                local rec = PNC.Registry.Get(entry.ownerNpcId)
                ownerName = rec and (rec.name or rec.displayName or rec.fullName) or nil
            end
            output[key] = {
                resourceKey = key,
                role = entry.role or Service.ROLES.BEDROOM,
                ownerNpcId = entry.ownerNpcId,
                ownerName = ownerName,
                activeUsers = Service.GetActiveUsers(key),
                x = entry.x,
                y = entry.y,
                z = entry.z,
            }
        end
    end
    return output
end

return Service
