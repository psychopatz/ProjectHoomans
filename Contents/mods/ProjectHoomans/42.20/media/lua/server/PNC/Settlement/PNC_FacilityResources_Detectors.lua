-- Physical sleep-surface detector registration.
--
-- Bed and sofa descriptors are registered here; the public detector registry
-- and validation contract remain owned by the FacilityResources root.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.FacilityResources = PNC.FacilityResources or {}

local Resources = PNC.FacilityResources
local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"

local BED_QUALITY_TABLE = {
    goodBedPillow    = { multiplier = 1.25, priorityBonus = 30, unhappiness = -5, stress = -0.05 },
    goodBed          = { multiplier = 1.20, priorityBonus = 25, unhappiness = -4, stress = -0.04 },
    averageBedPillow = { multiplier = 1.05, priorityBonus = 15, unhappiness = -1, stress = -0.01 },
    averageBed       = { multiplier = 1.00, priorityBonus = 10, unhappiness = 0,  stress = 0 },
    badBedPillow     = { multiplier = 0.85, priorityBonus = 5,  unhappiness = 1,  stress = 0.01 },
    badBed           = { multiplier = 0.80, priorityBonus = 0,  unhappiness = 2,  stress = 0.02 },
    floor            = { multiplier = 0.60, priorityBonus = -50, unhappiness = 5, stress = 0.05 },
}

local function readVanillaBedType(object, fallback)
    if object and type(object.getProperties) == "function" then
        local props = object:getProperties()
        if props and type(props.get) == "function" then
            local val = props:get("BedType")
            if val ~= nil and tostring(val) ~= "" then
                return tostring(val)
            end
        elseif props and type(props.Val) == "function" then
            local val = props:Val("BedType")
            if val ~= nil and tostring(val) ~= "" then
                return tostring(val)
            end
        end
    end
    return fallback or "averageBed"
end

function Resources.ReadBedType(object, sleepSurface)
    if tostring(sleepSurface or "") == "floor" then return "floor" end
    local fallback = tostring(sleepSurface or "") == "sofa" and "badBed" or "averageBed"
    return readVanillaBedType(object, fallback)
end

function Resources.GetBedQualityProfile(bedType, sleepSurface)
    local key = tostring(bedType or "")
    if key == "" or not BED_QUALITY_TABLE[key] then
        if tostring(sleepSurface or "") == "floor" then
            key = "floor"
        elseif tostring(sleepSurface or "") == "sofa" then
            key = "badBed"
        else
            key = "averageBed"
        end
    end
    return BED_QUALITY_TABLE[key] or BED_QUALITY_TABLE.averageBed, key
end

Resources.Register("bed", {
    resourceKind = "sleep_surface",
    capability = "sleep",
    role = "sleep.bed",
    sleepSurface = "bed",
    sleepPriority = 100,
    collect = function(square, add)
        local object = SquareRules.FindBed(square)
        if object then add(object) end
    end,
    matches = function(_, object)
        return SquareRules.ClassifySleepSurface(object) == "bed"
    end,
    describe = function(square, object)
        local bed = SquareRules.DescribeSleepSurface(square, object)
        if not bed then return nil end
        if SquareRules.ClassifySleepSurface(object) ~= "bed" then return nil end
        bed.resourceKind = "sleep_surface"
        bed.role = "sleep.bed"
        bed.sleepSurface = "bed"
        bed.bedType = Resources.ReadBedType(object, "bed")
        local qProfile = Resources.GetBedQualityProfile(bed.bedType, "bed")
        bed.sleepPriority = 100 + (tonumber(qProfile and qProfile.priorityBonus) or 0)
        bed.sleepCapacity = Resources.GetSleepCapacity(bed)
        bed.bedCapacity = bed.sleepCapacity
        return bed
    end,
    key = function(resource)
        return "bed:" .. tostring(math.floor((tonumber(resource.x) or 0) * 2 + 0.5))
            .. ":" .. tostring(math.floor((tonumber(resource.y) or 0) * 2 + 0.5))
            .. ":" .. tostring(tonumber(resource.z) or 0)
    end,
})

Resources.Register("sofa", {
    resourceKind = "sleep_surface",
    capability = "sleep",
    role = "sleep.sofa",
    sleepSurface = "sofa",
    sleepPriority = 50,
    matches = function(_, object)
        return SquareRules.ClassifySleepSurface(object) == "sofa"
    end,
    describe = function(square, object)
        local sofa = SquareRules.DescribeSleepSurface(square, object)
        if not sofa then return nil end
        if SquareRules.ClassifySleepSurface(object) ~= "sofa" then return nil end
        sofa.resourceKind = "sleep_surface"
        sofa.role = "sleep.sofa"
        sofa.sleepSurface = "sofa"
        sofa.bedType = Resources.ReadBedType(object, "sofa")
        local qProfile = Resources.GetBedQualityProfile(sofa.bedType, "sofa")
        sofa.sleepPriority = 50 + (tonumber(qProfile and qProfile.priorityBonus) or 0)
        sofa.sleepCapacity = 1
        return sofa
    end,
    key = function(resource)
        return "sofa:" .. tostring(math.floor((tonumber(resource.x) or 0) * 2 + 0.5))
            .. ":" .. tostring(math.floor((tonumber(resource.y) or 0) * 2 + 0.5))
            .. ":" .. tostring(tonumber(resource.z) or 0)
    end,
})
return Resources
