-- Client-side state for the player's home-base navigation marker.

require "PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"

PNC = PNC or {}
PNC.MapTracking = PNC.MapTracking or {}

local Tracking = PNC.MapTracking
local Target = require "PNC/UI/Map/PNC_MapTrackingTarget"
local MARKER_ID = "pnc_base_track"
local MARKER_ICON = "tent.png"
local MARKER_DURATION = 86400
local MARKER_REFRESH_MS = 250
local ARRIVAL_DISTANCE = 10

Tracking.MarkerID = MARKER_ID
Tracking.ArrivalDistance = ARRIVAL_DISTANCE
Tracking.BaseTracked = Tracking.BaseTracked == true
Tracking.markerCreated = Tracking.markerCreated == true
Tracking.lastMarkerUpdateAt = Tracking.lastMarkerUpdateAt
Tracking.cachedSnapshotSignature = Tracking.cachedSnapshotSignature
Tracking.cachedTarget = Tracking.cachedTarget
Tracking.lastSnapshotRequestAt = Tracking.lastSnapshotRequestAt

local function now()
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function markerHandler()
    return PNC.EventMarkers
        or (PsychopatzCore and PsychopatzCore.EventMarkers) or nil
end

local function markerSet(markerID, icon, duration, x, y, color, desc)
    local markers = markerHandler()
    local setMarker = markers and (markers.Set or markers.set) or nil
    if not setMarker then return nil end
    return setMarker(markerID, icon, duration, x, y, color, desc)
end

local function markerRemove(markerID)
    local markers = markerHandler()
    local remove = markers and (markers.Remove or markers.remove) or nil
    if not remove then return false end
    return remove(markerID)
end

local function markerDescription()
    local key = "UI_PNC_MapTrack_Marker"
    local value = getText and PNC.Translation.GetKey(key) or nil
    if value and value ~= "" and value ~= key then return value end
    return key
end

local function readSnapshot()
    local client = PNC.ColonyManagementClient
    if client and type(client.ReadSnapshot) == "function" then
        local update = client.ReadSnapshot()
        if type(update) == "table" then
            return update.snapshot or {}, update.revision
        end
    end

    local network = PNC.Network
    local state = network and network.ClientState or nil
    return state and state.colonyManagement or {},
        state and state.colonyManagementRevision or 0
end

local function requestSnapshot(force)
    local timestamp = now()
    if not force and timestamp > 0
        and timestamp - (tonumber(Tracking.lastSnapshotRequestAt) or 0) < 1000
    then
        return false
    end
    Tracking.lastSnapshotRequestAt = timestamp

    local client = PNC.ColonyManagementClient
    if client and type(client.RequestSnapshot) == "function" then
        return client.RequestSnapshot()
    end
    if PNC.Client and type(PNC.Client.RequestColonyManagement) == "function" then
        return PNC.Client.RequestColonyManagement()
    end
    return false
end

local BASE_PIN_ID = "pnc:base"

local function coreMapTracking()
    return PsychopatzCore and PsychopatzCore.MapTracking or nil
end

local function coreNavigator()
    local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
    if nav then return nav end
    local ok, loaded = pcall(require, "PsychopatzCore/UI/Map/PsychopatzMapTrackingNavigator")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function syncBasePinToCore(target, settlement)
    local mt = coreMapTracking()
    if not mt or type(mt.Pin) ~= "function" then return end
    if type(target) == "table" and tonumber(target.x) ~= nil and tonumber(target.y) ~= nil then
        local customName = type(settlement) == "table" and type(settlement.name) == "string"
            and settlement.name ~= "" and settlement.name or nil
        local fallbackLabel = markerDescription()
        if fallbackLabel == "UI_PNC_MapTrack_Marker" then fallbackLabel = "Home Settlement" end
        mt.Pin({
            id = BASE_PIN_ID,
            kind = "waypoint",
            category = "settlement",
            pinnedBy = "auto_base",
            label = customName or fallbackLabel,
            status = "YOUR SETTLEMENT",
            x = tonumber(target.x),
            y = tonumber(target.y),
            z = tonumber(target.z) or 0,
            color = { r = 0.25, g = 0.90, b = 1.00, a = 1.0 },
            meta = { requiresRadio = false, markerIcon = MARKER_ICON, isPlayerSettlement = true },
        })
    elseif type(mt.Unpin) == "function" then
        mt.Unpin(BASE_PIN_ID, { onlyPinnedBy = "auto_base" })
    end
end

-- Auto-sync known/discovered settlements into `category = "settlement"` and
-- rumored sites/discovered places into `category = "place"` (strictly honoring
-- player knowledge — never exposes undiscovered settlements).
function Tracking.SyncKnownSettlementPins()
    local mt = coreMapTracking()
    if not mt or type(mt.Pin) ~= "function" or type(mt.Unpin) ~= "function" then return 0 end

    -- 1. Keep player settlement base synced
    local baseTarget = Tracking.GetBaseTarget()
    local colonySnap = readSnapshot()
    if baseTarget then
        syncBasePinToCore(baseTarget, type(colonySnap) == "table" and colonySnap.settlement or nil)
    end

    local state = PNC.Network and PNC.Network.ClientState or nil
    local discovery = type(state) == "table" and type(state.worldDiscovery) == "table"
        and state.worldDiscovery or nil
    local types = PNC.WorldDiscoveryTypes or {}
    local kindSettlement = types.KIND_SETTLEMENT or "settlement"
    local phaseRumored = tonumber(types.PHASE_RUMORED) or 1
    local phaseLocated = tonumber(types.PHASE_LOCATED) or 2
    local phaseContacted = tonumber(types.PHASE_CONTACTED) or 3
    local presentation = PNC.WorldDiscoveryPresentation

    local activeSettlements = {}
    local activePlaces = {}
    local count = 0

    if discovery and type(discovery.entities) == "table" then
        for i = 1, #discovery.entities do
            local e = discovery.entities[i]
            if type(e) == "table" and tonumber(e.x) ~= nil and tonumber(e.y) ~= nil then
                local kind = tostring(e.kind or "")
                local eid = tostring(e.entityID or "")
                local phase = tonumber(e.phase) or 0
                if eid ~= "" and kind == kindSettlement and phase >= phaseRumored then
                    local label = tostring(e.name or eid)
                    if presentation and type(presentation.SignalName) == "function" then
                        label = presentation.SignalName(e)
                    end
                    if e.factionKnown == true and type(e.factionName) == "string" and e.factionName ~= "" then
                        label = tostring(e.factionName)
                    end
                    if phase >= phaseLocated then
                        local pinID = "pnc:settlement:" .. eid
                        activeSettlements[pinID] = true
                        mt.Pin({
                            id = pinID,
                            kind = "waypoint",
                            category = "settlement",
                            pinnedBy = "auto_settlement",
                            label = label,
                            status = phase >= phaseContacted and "KNOWN SETTLEMENT" or "LOCATED",
                            x = tonumber(e.x),
                            y = tonumber(e.y),
                            z = tonumber(e.z) or 0,
                            color = { r = 0.52, g = 0.78, b = 1.00, a = 1.0 },
                            meta = { requiresRadio = false, markerIcon = "tent.png", entityID = eid },
                        })
                        count = count + 1
                    else
                        local pinID = "pnc:place:" .. eid
                        activePlaces[pinID] = true
                        mt.Pin({
                            id = pinID,
                            kind = "waypoint",
                            category = "place",
                            pinnedBy = "auto_place",
                            label = label .. " (?)",
                            status = "RUMORED SITE",
                            x = tonumber(e.x),
                            y = tonumber(e.y),
                            z = tonumber(e.z) or 0,
                            color = { r = 0.85, g = 0.72, b = 0.34, a = 1.0 },
                            meta = { requiresRadio = false, markerIcon = "roadblock.png", entityID = eid },
                        })
                        count = count + 1
                    end
                end
            end
        end
    end

    if type(mt.ListPins) == "function" then
        for _, pin in ipairs(mt.ListPins({ pinnedBy = "auto_settlement" })) do
            if pin and not activeSettlements[tostring(pin.id or "")] then
                mt.Unpin(pin.id, { onlyPinnedBy = "auto_settlement" })
            end
        end
        for _, pin in ipairs(mt.ListPins({ pinnedBy = "auto_place" })) do
            if pin and not activePlaces[tostring(pin.id or "")] then
                mt.Unpin(pin.id, { onlyPinnedBy = "auto_place" })
            end
        end
    end
    return count
end

function Tracking.GetBaseTarget()
    local snapshot, revision = readSnapshot()
    local settlement = type(snapshot) == "table" and snapshot.settlement or nil
    local geometry = settlement and settlement.geometry or nil
    local signature = tostring(revision or "") .. ":"
        .. tostring(settlement and settlement.id or "") .. ":"
        .. tostring(settlement and settlement.revision or "") .. ":"
        .. tostring(geometry and geometry.revision or "") .. ":"
        .. tostring(geometry and geometry.region or "") .. ":"
        .. tostring(geometry and geometry.bounds or "")

    if Tracking.cachedSnapshotSignature ~= signature then
        Tracking.cachedSnapshotSignature = signature
        Tracking.cachedTarget = Target.FromSettlement(settlement)
        syncBasePinToCore(Tracking.cachedTarget, settlement)
    end
    return Tracking.cachedTarget
end

function Tracking.HasBase()
    return Tracking.GetBaseTarget() ~= nil
end

function Tracking.IsBaseTracked()
    local nav = coreNavigator()
    if nav and type(nav.IsNavigating) == "function" and nav.IsNavigating(BASE_PIN_ID) then
        return true
    end
    return Tracking.BaseTracked == true
end

local function distanceTo(player, target)
    if not player or not target or type(player.getX) ~= "function"
        or type(player.getY) ~= "function"
    then
        return nil
    end
    local x, y = player:getX(), player:getY()
    if IsoUtils and IsoUtils.DistanceTo then
        return IsoUtils.DistanceTo(target.x, target.y, x, y)
    end
    local dx, dy = target.x - x, target.y - y
    return math.sqrt(dx * dx + dy * dy)
end

function Tracking.GetBaseDistance()
    local target = Tracking.GetBaseTarget()
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    return distanceTo(player, target)
end

function Tracking.IsAtBase()
    local snapshot = readSnapshot()
    local settlement = type(snapshot) == "table" and snapshot.settlement
        or nil
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player or type(player.getX) ~= "function"
        or type(player.getY) ~= "function"
    then
        return false
    end
    return Target.ContainsSettlementPoint(
        settlement, player:getX(), player:getY()
    )
end

function Tracking.CanTrackBase()
    return Tracking.HasBase() and not Tracking.IsAtBase()
end

function Tracking.ClearBase()
    local nav = coreNavigator()
    if nav and type(nav.IsNavigating) == "function" and nav.IsNavigating(BASE_PIN_ID) then
        nav.StopNavigation("manual", true)
    end
    markerRemove(MARKER_ID)
    Tracking.BaseTracked = false
    Tracking.markerCreated = false
    Tracking.lastMarkerUpdateAt = nil
    if Tracking.instance and Tracking.instance.syncButtons then
        Tracking.instance:syncButtons()
    end
    return true
end

local function updateMarker(target, force)
    local timestamp = now()
    if not force and timestamp > 0
        and timestamp - (tonumber(Tracking.lastMarkerUpdateAt) or 0)
            < MARKER_REFRESH_MS
    then
        return true
    end

    local marker = markerSet(
        MARKER_ID,
        MARKER_ICON,
        MARKER_DURATION,
        target.x,
        target.y,
        { r = 0.20, g = 1.00, b = 0.35 },
        markerDescription()
    )
    if not marker then return false end
    Tracking.markerCreated = true
    Tracking.lastMarkerUpdateAt = timestamp
    return true
end

function Tracking.UpdateBaseMarker(force)
    if not Tracking.BaseTracked then return false end

    local target = Tracking.GetBaseTarget()
    if not target then
        Tracking.ClearBase()
        return false
    end

    local markers = markerHandler()
    local existing = markers and markers.markers
        and markers.markers[MARKER_ID] or nil
    if Tracking.markerCreated and not existing then
        Tracking.ClearBase()
        return false
    end
    if existing and existing.getDuration
        and existing:getDuration() <= 0
    then
        Tracking.ClearBase()
        return false
    end

    local distance = Tracking.GetBaseDistance()
    if Tracking.IsAtBase()
        or distance and distance <= ARRIVAL_DISTANCE
    then
        Tracking.ClearBase()
        return false
    end
    return updateMarker(target, force)
end

function Tracking.ToggleBase()
    if Tracking.IsBaseTracked() then
        Tracking.ClearBase()
        return false
    end

    local target = Tracking.GetBaseTarget()
    if not target then
        requestSnapshot(true)
        return false
    end

    syncBasePinToCore(target)
    local nav = coreNavigator()
    if nav and type(nav.StopNavigation) == "function" then
        nav.StopNavigation("base_override", true)
    end
    Tracking.BaseTracked = true
    Tracking.markerCreated = false
    Tracking.lastMarkerUpdateAt = nil
    if not Tracking.UpdateBaseMarker(true) then
        Tracking.ClearBase()
        return false
    end
    return true
end

local function updateTracking()
    Tracking.UpdateBaseMarker(false)
end

local function onResetLua()
    if type(Tracking.Close) == "function" then Tracking.Close() end
    Tracking.ClearBase()
    Tracking.cachedSnapshotSignature = nil
    Tracking.cachedTarget = nil
end

if Events and Events.OnResetLua and not Tracking.resetHookRegistered then
    Events.OnResetLua.Add(onResetLua)
    Tracking.resetHookRegistered = true
end
if Events and not Tracking.settlementSyncHookRegistered then
    Tracking.settlementSyncHookRegistered = true
    local function syncSettlements()
        pcall(Tracking.SyncKnownSettlementPins)
    end
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(syncSettlements)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(syncSettlements)
    end
    if Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function" then
        Events.EveryOneMinute.Add(syncSettlements)
    end
end
do
    local mapHost = PsychopatzCore and PsychopatzCore.MapEventRegistry or nil
    if mapHost and type(mapHost.Register) == "function" and not Tracking.mapOpenSyncRegistered then
        Tracking.mapOpenSyncRegistered = true
        mapHost.Register("ProjectHoomans:KnownSettlementPins", {
            order = 30,
            onOpen = function()
                pcall(Tracking.SyncKnownSettlementPins)
                return false
            end,
        })
    end
end
if not Tracking.tickHookRegistered then
    local _tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not _tickBus then
        local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        _tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
            or (ok and type(mod) == "table" and mod.TickBus) or nil
    end
    if _tickBus and type(_tickBus.Subscribe) == "function" then
        _tickBus.Subscribe("pnc.map_tracking", updateTracking, { priority = 85 })
        Tracking.tickHookRegistered = true
    end
end

return Tracking
