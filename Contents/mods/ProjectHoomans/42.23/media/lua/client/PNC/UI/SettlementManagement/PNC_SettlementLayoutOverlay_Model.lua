-- Settlement geometry layers and component marker projections.
local Overlay = PNC.SettlementLayoutOverlay
local Internal = Overlay.Internal
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local RoomZones = PNC.RoomZoneDefinitions
    or require "PNC/Core/Settlement/PNC_RoomZoneDefinitions"

local USABLE_COLORS = {
    hospital_bed = { r = 0.96, g = 0.30, b = 0.34, a = 0.36 },
    owned_bed    = { r = 0.34, g = 0.88, b = 0.56, a = 0.34 },
    communal_bed = { r = 0.58, g = 0.72, b = 1.00, a = 0.30 },
    seat         = { r = 0.36, g = 0.82, b = 0.92, a = 0.24 },
    water        = { r = 0.20, g = 0.60, b = 1.00, a = 0.28 },
}

local BED_TIER_LABELS = {
    goodBedPillow    = "Good (with Pillow)",
    goodBed          = "Good",
    averageBedPillow = "Average (with Pillow)",
    averageBed       = "Average",
    badBedPillow     = "Poor (with Pillow)",
    badBed           = "Poor",
    floor            = "Floor (Worst)",
}

local function formatBedTier(bedType)
    local key = tostring(bedType or "averageBed")
    if key == "" then key = "averageBed" end
    if getText then
        local v = getText("Tooltip_BedType_" .. key)
        if v and v ~= "" and v ~= ("Tooltip_BedType_" .. key) then
            return v
        end
    end
    return BED_TIER_LABELS[key] or key
end

local function formatUsableLabel(obj)
    local kind = tostring(obj.resourceKind or "")
    local lines = {}
    if kind == "sleep_surface" then
        local surface = tostring(obj.sleepSurface or "") == "sofa" and "Sofa" or "Bed"
        lines[#lines + 1] = surface .. " — Tier: " .. formatBedTier(obj.bedType)
        if tostring(obj.role or "") == "hospital" then
            lines[#lines + 1] = "Hospital Bed"
        elseif obj.ownerNpcId then
            lines[#lines + 1] = "Owner: " .. tostring(obj.ownerName or obj.ownerNpcId)
        else
            lines[#lines + 1] = "Bedroom (Communal)"
        end
    elseif kind == "seating_surface" then
        lines[#lines + 1] = obj.hasAdjacentTable == true and "Chair (Table)" or "Seat"
    elseif kind == "water_source" then
        lines[#lines + 1] = "Clean Water Source"
    else
        lines[#lines + 1] = kind ~= "" and kind or "Usable Object"
    end
    if type(obj.activeUsers) == "table" and #obj.activeUsers > 0 then
        local names = {}
        for i = 1, #obj.activeUsers do
            local u = obj.activeUsers[i]
            names[#names + 1] = type(u) == "table" and tostring(u.name or u.id or "?") or tostring(u)
        end
        lines[#lines + 1] = "In use by: " .. table.concat(names, ", ")
    end
    return table.concat(lines, "\n")
end
local COLORS = Overlay.ZoneColors
local settlementKey = Internal.settlementKey
local facilityColor = Internal.facilityColor
local facilityZoneColor = Internal.facilityZoneColor
local facilitySourceColor = Internal.facilitySourceColor
local facilityZoneEnabled = Internal.facilityZoneEnabled
local facilityWorkZoneEnabled = Internal.facilityWorkZoneEnabled
local facilityLabel = Internal.facilityLabel
local componentName = Internal.componentName
local isDirectWorkstation = Internal.isDirectWorkstation
local pointRegion = Internal.pointRegion
local workstationApproachPoint = Internal.workstationApproachPoint
local addLayer = Internal.addLayer
local addMarker = Internal.addMarker
local regionCenter = Internal.regionCenter

function Overlay.BuildLayers(settlement, includeBase)
    local layers = {}
    if includeBase ~= false then
        addLayer(layers, settlement and settlement.geometry
            and settlement.geometry.region, COLORS.base, "base",
            settlement and settlement.id)
    end
    for _, facility in ipairs(settlement and settlement.facilities or {}) do
        local sourceColor = facilitySourceColor(facility)
        local color = facilityColor(facility, sourceColor)
        local zoneColor = facilityZoneColor(facility, sourceColor)
        local directWorkstation = isDirectWorkstation(facility)
        local workZoneEnabled = facilityWorkZoneEnabled(facility)
        local hasRegion = false
        if facilityZoneEnabled(facility) and facility.constructionRegion
            and not directWorkstation
        then
            addLayer(layers, facility.constructionRegion, zoneColor,
                "facility_zone", facility.id, "facility.zone",
                "zone:" .. tostring(facility.id), false)
        end
        for _, component in ipairs(facility.components or {}) do
            local workZone = component.role == "work.zone"
            if not workZone or workZoneEnabled then
                if component.kind == "region" then hasRegion = true end
                local approach = workstationApproachPoint(facility, component)
                local region = component.kind == "region" and component.region
                    or component.occupiedRegion
                    or pointRegion(component.x, component.y, component.z)
                local componentColor = workZone and COLORS.workZone
                    or component.kind == "anchor" and COLORS.anchor or color
                local layerKind = workZone and "work_zone"
                    or directWorkstation and component.kind == "anchor"
                    and (approach and "workstation_object" or "workstation")
                    or "facility"
                addLayer(layers, region, componentColor, layerKind,
                    facility.id, component.role, component.id,
                    component.kind == "region" and not workZone)
                if approach then
                    addLayer(layers,
                        pointRegion(approach.x, approach.y, approach.z),
                        COLORS.anchor, "workstation_approach", facility.id,
                        component.role, component.id)
                end
            end
        end
        -- Direct workstations have a one-tile construction footprint only so
        -- collision/revision infrastructure can remain shared. It is not a
        -- room and must not become a room-zone overlay or room marker.
        if not hasRegion and not directWorkstation
            and not facilityZoneEnabled(facility)
        then
            addLayer(layers, facility.constructionRegion, color,
                "facility", facility.id, "facility.footprint",
                "footprint:" .. tostring(facility.id))
        end
    end
    for roomType, roomSnap in pairs(settlement and settlement.roomZones or {}) do
        local def = RoomZones and RoomZones.Get and RoomZones.Get(roomType) or nil
        local color = def and def.color or COLORS.facility
        addLayer(layers, roomSnap and roomSnap.geometry, color,
            "room_zone", roomSnap and roomSnap.id or roomType,
            "room_zone." .. tostring(roomType), "room_zone:" .. tostring(roomType), true)
    end
    for _, obj in ipairs(settlement and settlement.usableObjects or {}) do
        if type(obj) == "table" and tonumber(obj.x) and tonumber(obj.y) then
            local kind = tostring(obj.resourceKind or "")
            local color
            if kind == "sleep_surface" then
                if tostring(obj.role or "") == "hospital" then
                    color = USABLE_COLORS.hospital_bed
                elseif obj.ownerNpcId then
                    color = USABLE_COLORS.owned_bed
                else
                    color = USABLE_COLORS.communal_bed
                end
            elseif kind == "seating_surface" then
                color = USABLE_COLORS.seat
            elseif kind == "water_source" then
                color = USABLE_COLORS.water
            end
            if color then
                addLayer(layers, pointRegion(obj.x, obj.y, obj.z or 0),
                    color, "usable_object", obj.resourceKey, kind)
            end
        end
    end
    for _, node in ipairs(settlement and settlement.stockpileNodes or {}) do
        addLayer(layers, pointRegion(node.x, node.y, node.z),
            COLORS.stockpile, "stockpile", node.id, "stockpile.access")
    end
    return layers
end

function Overlay.BuildMarkers(settlement)
    local markers = {}
    local totals, seen = {}, {}
    for _, facility in ipairs(settlement and settlement.facilities or {}) do
        local key = tostring(facility.definitionId or "")
        totals[key] = (totals[key] or 0) + 1
    end
    for _, facility in ipairs(settlement and settlement.facilities or {}) do
        local definitionKey = tostring(facility.definitionId or "")
        seen[definitionKey] = (seen[definitionKey] or 0) + 1
        local label = facilityLabel(facility, seen[definitionKey],
            totals[definitionKey])
        local hasRoom = false
        local hasWorkZone = false
        local directWorkstation = isDirectWorkstation(facility)
        local workZoneEnabled = facilityWorkZoneEnabled(facility)
        local zoneEnabled = facilityZoneEnabled(facility)
        local ordinals = {}
        for _, component in ipairs(facility.components or {}) do
            local role = tostring(component.role or "")
            ordinals[role] = (ordinals[role] or 0) + 1
            if role == "work.zone" and workZoneEnabled then
                hasWorkZone = true
                local point = component.kind == "region"
                    and regionCenter(component.region)
                    or { x = (tonumber(component.x) or 0) + 0.5,
                        y = (tonumber(component.y) or 0) + 0.5,
                        z = tonumber(component.z) or 0 }
                addMarker(markers, point, "work_zone", component.id,
                    component.role, 1)
                if markers[#markers] then
                    markers[#markers].label = componentName(
                        facility, component, nil, label)
                end
            elseif role ~= "work.zone" and component.kind == "region" then
                hasRoom = true
                addMarker(markers, regionCenter(component.region), "room",
                    facility.id, component.role, 1)
                if markers[#markers] then
                    markers[#markers].label = componentName(facility,
                        component, nil, label)
                end
            elseif role ~= "work.zone" and component.kind == "anchor" then
                local workstationMarker = directWorkstation
                    and component.managedByFacility == true
                local approach = workstationMarker
                    and workstationApproachPoint(facility, component) or nil
                addMarker(markers, {
                    x = approach and approach.x
                        or (tonumber(component.x) or 0) + 0.5,
                    y = approach and approach.y
                        or (tonumber(component.y) or 0) + 0.5,
                    z = approach and approach.z or tonumber(component.z) or 0,
                }, workstationMarker and "workstation" or "component",
                    component.id, component.role, 1)
                markers[#markers].label = workstationMarker
                    and label
                    or componentName(facility, component, ordinals[role])
            end
        end
        if not hasRoom and not directWorkstation
            and (zoneEnabled or not hasWorkZone)
        then
            addMarker(markers, regionCenter(facility.constructionRegion),
                "room", facility.id, "facility.footprint", 1)
            if markers[#markers] then markers[#markers].label = label end
        end
    end
    for roomType, roomSnap in pairs(settlement and settlement.roomZones or {}) do
        local def = RoomZones and RoomZones.Get and RoomZones.Get(roomType) or nil
        local center = roomSnap and roomSnap.geometry and regionCenter(roomSnap.geometry) or nil
        if center then
            addMarker(markers, center, "room", roomSnap.id or roomType,
                "room_zone." .. tostring(roomType), 1)
            if markers[#markers] then
                markers[#markers].label = def and def.titleFallback or tostring(roomType)
            end
        end
    end
    local coveredKeys = {}
    for _, obj in ipairs(settlement and settlement.usableObjects or {}) do
        if type(obj) == "table" and tonumber(obj.x) and tonumber(obj.y) and obj.resourceKey then
            coveredKeys[tostring(obj.resourceKey)] = true
            addMarker(markers, {
                x = tonumber(obj.x) + 0.5,
                y = tonumber(obj.y) + 0.5,
                z = tonumber(obj.z) or 0,
            }, "component", obj.resourceKey, "usable." .. tostring(obj.resourceKind or "object"), 1)
            if markers[#markers] then
                markers[#markers].label = formatUsableLabel(obj)
            end
        end
    end
    for key, desig in pairs(settlement and settlement.objectDesignations or {}) do
        if coveredKeys[tostring(key)] then desig = nil end
        if type(desig) == "table" and tonumber(desig.x) and tonumber(desig.y) then
            addMarker(markers, {
                x = tonumber(desig.x) + 0.5,
                y = tonumber(desig.y) + 0.5,
                z = tonumber(desig.z) or 0,
            }, "component", key, "designation." .. tostring(desig.role or "bedroom"), 1)
            if markers[#markers] then
                if tostring(desig.role or "") == "hospital" then
                    markers[#markers].label = "Hospital Bed"
                elseif desig.ownerNpcId then
                    markers[#markers].label = "Bedroom: " .. tostring(desig.ownerName or desig.ownerNpcId)
                else
                    markers[#markers].label = "Bedroom"
                end
            end
        end
    end
    for _, node in ipairs(settlement and settlement.stockpileNodes or {}) do
        addMarker(markers, {
            x = (tonumber(node.x) or 0) + 0.5,
            y = (tonumber(node.y) or 0) + 0.5,
            z = tonumber(node.z) or 0,
        }, "component", node.id, "stockpile.access", 1)
        markers[#markers].label = componentName(nil, {
            role = "stockpile.access", kind = "anchor",
        }, 1)
    end
    return markers
end

function Overlay.SetSettlement(settlement)
    Overlay.settlementId = settlement and settlement.id or nil
    Overlay.revision = settlement and settlement.revision or nil
    Overlay.snapshotKey = settlementKey(settlement)
    Overlay.layers = Overlay.BuildLayers(settlement, true)
    Overlay.markers = Overlay.BuildMarkers(settlement)
end

function Overlay.SetEnabled(enabled)
    Overlay.enabled = enabled == true
    Overlay.restoreEnabled = Overlay.enabled
    return Overlay.enabled
end

function Overlay.Toggle(settlement)
    if settlement then Overlay.SetSettlement(settlement) end
    return Overlay.SetEnabled(not Overlay.enabled)
end

function Overlay.IsEnabled()
    return Overlay.enabled == true
end

function Overlay.SyncFromClientState()
    local state = PNC.Network and PNC.Network.ClientState or nil
    local snapshot = state and state.colonyManagement or nil
    local settlement = snapshot and snapshot.settlement or nil
    if not settlement then return false end

    local snapshotRevision = tonumber(state.colonyManagementRevision) or 0
    if Overlay.awaitingPostReset == true
        and snapshotRevision <= (tonumber(Overlay.resetRevision) or 0)
    then
        return false
    end

    if Overlay.snapshotKey ~= settlementKey(settlement)
        or Overlay.settlementId == nil
    then
        Overlay.SetSettlement(settlement)
    end
    if Overlay.awaitingPostReset == true then
        Overlay.awaitingPostReset = false
        if Overlay.restoreEnabled == true then
            Overlay.SetEnabled(true)
        end
    end
    return true
end

return Overlay
