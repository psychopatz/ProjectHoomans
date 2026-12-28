-- Map tracking runtime composition.
-- Core's PsychopatzMapTrackingHub_UI owns the single World Map "Tracked" hub
-- (colonists, traders, contacts, settlements/base, places, quests).
-- PNC_MapTracking feeds home-base and discovered settlement/place pins into
-- Core's PsychopatzCore.MapTracking rather than registering a separate modal.
require "PNC/UI/Map/PNC_MapRawEntityDebug"
require "PNC/UI/Map/PNC_MapTracking"

PNC = PNC or {}
local Tracking = PNC.MapTracking
    or require "PNC/UI/Map/PNC_MapTracking"

local function coreTrackingHub()
    local hub = PsychopatzCore and PsychopatzCore.MapTrackingHub or nil
    if hub then return hub end
    local ok, loaded = pcall(require, "PsychopatzCore/UI/Map/PsychopatzMapTrackingHub_UI")
    return (ok and type(loaded) == "table") and loaded or nil
end

function Tracking.Open(map)
    local client = PNC.ColonyManagementClient
    if client and type(client.RequestSnapshot) == "function" then
        client.RequestSnapshot()
    elseif PNC.Client and type(PNC.Client.RequestColonyManagement) == "function" then
        PNC.Client.RequestColonyManagement()
    end
    if type(Tracking.SyncKnownSettlementPins) == "function" then
        pcall(Tracking.SyncKnownSettlementPins)
    end
    local hub = coreTrackingHub()
    if hub and type(hub.Open) == "function" then
        return hub.Open(map)
    end
    return nil
end

function Tracking.Close()
    local hub = coreTrackingHub()
    if hub and type(hub.Close) == "function" then
        return hub.Close()
    end
    return false
end

return Tracking
