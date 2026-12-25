-- Stable abstract-location manager entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.AbstractLocations = PNC.AbstractLocations or {}

require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_Core"
require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_Occupancy"
-- [folded from PNC_AbstractLocationManager_Queries.lua]
PNC = PNC or {}
PNC.AbstractLocations = PNC.AbstractLocations or {}
PNC.AbstractLocationManagerInternal =
    PNC.AbstractLocationManagerInternal or {}

local Locations = PNC.AbstractLocations
local H = PNC.AbstractLocationManagerInternal
local Store = PNC.HoomansWorldView
local Types = PNC.AbstractWorldTypes
local Config = PNC.DirectorConfig
local Core = PNC.Core

function H.EnsureIndex()
    if Locations.IndexedRevision < 0 then Locations.RebuildIndex() end
end

function Locations.Get(locationID)
    Store.EnsureLoaded()
    return Store.Registry.locationsByID[tostring(locationID or "")]
end

local function compareByIdAsc(a, b) return a.id < b.id end

function Locations.List()
    Store.EnsureLoaded()
    local output = {}
    for _, location in pairs(Store.Registry.locationsByID) do
        output[#output + 1] = location
    end
    PC_Util.sort(output, compareByIdAsc)
    return output
end
require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_Registration"
require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_LoadedDiscovery"
require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_MetaDiscovery"
require "PNC/Director/AbstractLocationManager/PNC_AbstractLocationManager_Nearby"

return PNC.AbstractLocations
