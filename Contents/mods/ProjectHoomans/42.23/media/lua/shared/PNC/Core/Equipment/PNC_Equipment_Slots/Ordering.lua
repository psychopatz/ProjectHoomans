local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

local Equipment = PNC.Equipment
local Internal = Equipment.Internal

local function _sortCmp1(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return tostring(left.bodyLocation) < tostring(right.bodyLocation)
end

function Equipment.GetOrderedWornEntries(equipment)
    local entries = {}
    local priority = Internal.GetBodyLocationPriority()
    local bodyLocation
    local fullType
    equipment = Equipment.NormalizeLoadoutSpec(equipment)
    for bodyLocation, fullType in pairs(equipment.worn) do
        entries[#entries + 1] = {
            bodyLocation = bodyLocation,
            fullType = fullType,
            priority = priority[bodyLocation] or 999,
        }
    end
    PC_Util.sort(entries, _sortCmp1)
    return entries
end

local function _sortCmp2(left, right)
    return tostring(left.location) < tostring(right.location)
end

function Equipment.GetOrderedAttachedEntries(equipment)
    local entries = {}
    local location
    local fullType
    equipment = Equipment.NormalizeLoadoutSpec(equipment)
    for location, fullType in pairs(equipment.attached) do
        entries[#entries + 1] = {
            location = location,
            fullType = fullType,
            slotType = Equipment.ResolveAttachedSlotType(location),
        }
    end
    PC_Util.sort(entries, _sortCmp2)
    return entries
end
PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

local Equipment = PNC.Equipment
local Internal = Equipment.Internal

