-- Stable nearby-water service entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.NearbyWaterService = PNC.NearbyWaterService or {}

require "PNC/World/NearbyWaterService/PNC_NearbyWaterService_Core"
-- [folded from PNC_NearbyWaterService_Origin.lua]
PNC = PNC or {}
PNC.NearbyWaterService = PNC.NearbyWaterService or {}
PNC.NearbyWaterServiceInternal =
    PNC.NearbyWaterServiceInternal or {}

local Service = PNC.NearbyWaterService
local H = PNC.NearbyWaterServiceInternal
local Locator = PNC.NearbyResourceLocator

function H.LiveBody(record)
    return PNC.Registry and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(record.id) or nil
end

function H.OriginFor(record)
    local body = H.LiveBody(record)
    if body then return body end
    if not record or record.x == nil or record.y == nil then return nil end
    return {
        getX = function() return record.x end,
        getY = function() return record.y end,
        getZ = function() return record.z or 0 end,
    }
end

function H.ListSize(list)
    return list and list.size and list:size() or 0
end

function H.ListItem(list, index)
    return list and list.get and list:get(index) or nil
end

function H.SquarePosition(square)
    local x, y, z = H.Call(square, "getX"), H.Call(square, "getY"),
        H.Call(square, "getZ")
    if x == nil or y == nil then return nil end
    return tonumber(x) + 0.5, tonumber(y) + 0.5, tonumber(z) or 0
end
require "PNC/World/NearbyWaterService/PNC_NearbyWaterService_Approach"
require "PNC/World/NearbyWaterService/PNC_NearbyWaterService_Discovery"
require "PNC/World/NearbyWaterService/PNC_NearbyWaterService_Consumption"

return PNC.NearbyWaterService
