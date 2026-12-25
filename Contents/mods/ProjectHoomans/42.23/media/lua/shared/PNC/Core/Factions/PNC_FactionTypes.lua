-- Pure serialization-safe faction and affiliation type entry point.

PNC = PNC or {}
PNC.FactionTypes = PNC.FactionTypes or {}
PNC.FactionTypes.Internal = PNC.FactionTypes.Internal or {}

require "PNC/Core/Factions/PNC_FactionTypes/Base"
require "PNC/Core/Factions/PNC_FactionTypes/Policy"
require "PNC/Core/Factions/PNC_FactionTypes/Diplomacy"
require "PNC/Core/Factions/PNC_FactionTypes/Incidents"
require "PNC/Core/Factions/PNC_FactionTypes/Relations"
require "PNC/Core/Factions/PNC_FactionTypes/Affiliations"
require "PNC/Core/Factions/PNC_FactionTypes/Factions"
require "PNC/Core/Factions/PNC_FactionTypes/Registry"
-- [folded from Equality.lua]
PNC = PNC or {}
PNC.FactionTypes = PNC.FactionTypes or {}
PNC.FactionTypes.Internal = PNC.FactionTypes.Internal or {}

local Types = PNC.FactionTypes
local Internal = Types.Internal

function Types.NormalizeTags(value)
    return Internal.NormalizeTags(value)
end

function Types.AreEqual(left, right, seen)
    if type(left) ~= type(right) then return false end
    if type(left) ~= "table" then return left == right end
    seen = seen or {}
    if seen[left] == right then return true end
    seen[left] = right
    for key, item in pairs(left) do
        if not Types.AreEqual(item, right[key], seen) then
            return false
        end
    end
    for key, _ in pairs(right) do
        if left[key] == nil then return false end
    end
    return true
end

-- Public, serialization-safe shapes used by community excursion workflows.
PNC.FactionTypes.NormalizeTargetPoint = PNC.FactionTypes.Internal.NormalizeTargetPoint
PNC.FactionTypes.NormalizeExcursion = PNC.FactionTypes.Internal.NormalizeExcursion

return PNC.FactionTypes
