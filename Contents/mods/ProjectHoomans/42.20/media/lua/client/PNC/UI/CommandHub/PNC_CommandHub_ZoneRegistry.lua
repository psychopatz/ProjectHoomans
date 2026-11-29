-- Data-driven zone editor catalog. The window only renders these definitions;
-- adding a new colony zone should not require another UI branch.

require "PsychopatzCore/UI/World/PsychopatzGridRegionSelector"

PNC = PNC or {}
PNC.CommandHub = PNC.CommandHub or {}
PNC.CommandHub.ZoneRegistry = PNC.CommandHub.ZoneRegistry or {}

local Registry = PNC.CommandHub.ZoneRegistry
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local Selector = require "PsychopatzCore/UI/World/PsychopatzGridRegionSelector"
local FishingActions = require "PNC/UI/SettlementManagement/PNC_SettlementManagement_FishingActions"
local BaseTerritory = require "PNC/UI/CommandHub/PNC_CommandHub_BaseTerritoryActions"
local CorpseHaulUI = PNC.CommandHub.CorpseHaulUI
local RoomZones = PNC.RoomZoneDefinitions
    or require "PNC/Core/Settlement/PNC_RoomZoneDefinitions"

Registry.Definitions = Registry.Definitions or {}
Registry.Ordered = Registry.Ordered or {}
Registry.Revision = tonumber(Registry.Revision) or 0

local function rebuild()
    local output = {}
    for _, definition in pairs(Registry.Definitions) do
        output[#output + 1] = definition
    end
    table.sort(output, function(left, right)
        local a, b = tonumber(left.order) or 100, tonumber(right.order) or 100
        if a == b then return tostring(left.id) < tostring(right.id) end
        return a < b
    end)
    Registry.Ordered = output
end

function Registry.Register(definition)
    if type(definition) ~= "table" then return nil end
    local id = tostring(definition.id or "")
    if id == "" then return nil end
    definition.id = id
    Registry.Definitions[id] = definition
    Registry.Revision = Registry.Revision + 1
    rebuild()
    return definition
end

function Registry.Get(id)
    return Registry.Definitions[tostring(id or "")]
end

function Registry.All() return Registry.Ordered end

local function tr(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function emptyRegion()
    return { levels = {} }
end

local function connected(region)
    if GridRegion.countTiles(region) <= 0 then
        return false, tr("UI_PNC_CommandHub_Zone_Empty",
            "Select at least one tile.")
    end
    if not GridRegion.isConnected(region, 4) then
        return false, tr("UI_PNC_CommandHub_Zone_Disconnected",
            "Selection must be one connected area.")
    end
    return true
end

local function treeCount(region)
    local cell = getCell and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local count = 0
    for z, level in pairs(region and region.levels or {}) do
        for y, spans in pairs(level.rows or {}) do
            for index = 1, #spans, 2 do
                for x = spans[index], spans[index + 1] do
                    local square = cell:getGridSquare(x, y, z)
                    local tree
                    if square and type(square.getTree) == "function" then
                        tree = square:getTree()
                        if tree then count = count + 1 end
                    end
                end
            end
        end
    end
    return count
end

local function validateLumber(region, stats)
    local valid, reason = connected(region)
    if not valid then return false, reason end
    local count = treeCount(region)
    if stats then stats.treeCount = count or 0 end
    if count and count <= 0 then
        return false, tr("UI_PNC_CommandHub_Zone_NoTrees",
            "Selection must include at least one tree.")
    end
    return true, nil, { treeCount = count or 0 }
end

local function validateFishing(region, stats, selector)
    if FishingActions and FishingActions.ValidateRegion then
        return FishingActions.ValidateRegion(region, stats, selector)
    end
    return connected(region)
end

local function stateFor(snapshot, id)
    if id == "base_zone" then
        return snapshot and snapshot.settlement or nil
    end
    if id == "corpse_haul" then
        return snapshot and snapshot.settlement
            and snapshot.settlement.corpseHaul or nil
    end
    local fromZoneState = snapshot and snapshot.zoneState
        and snapshot.zoneState[id] or nil
    if fromZoneState ~= nil then return fromZoneState end
    return snapshot and snapshot.settlement
        and snapshot.settlement.roomZones
        and snapshot.settlement.roomZones[id] or nil
end

local function regionSummary(region)
    local count = GridRegion.countTiles(region or emptyRegion())
    return tostring(count) .. " " .. tr("UI_PNC_CommandHub_Zone_Tiles", "TILES")
end

local function corpseSourceSummary(zone)
    if not zone or not zone.sourceRegion then
        return tr("UI_PNC_CommandHub_Zone_NotConfigured", "NOT CONFIGURED")
    end
    local summary = regionSummary(zone.sourceRegion)
    local total = zone.sourceCorpseCount
    local eligible = zone.sourceEligibleCorpseCount
    if total == nil then
        return summary .. " | " .. tr(
            "UI_PNC_CommandHub_Zone_CorpseCountUnavailable",
            "CORPSE COUNT UNAVAILABLE")
    end
    return summary .. " | " .. tr(
        "UI_PNC_CommandHub_Zone_CorpseCount", "CORPSES") .. ": "
        .. tostring(total) .. " | " .. tr(
            "UI_PNC_CommandHub_Zone_EligibleCorpseCount", "ELIGIBLE")
        .. ": " .. tostring(eligible or 0)
end

local function corpseDestinationSummary(zone)
    if not zone or not zone.destinationRegion then
        return tr("UI_PNC_CommandHub_Zone_NotConfigured", "NOT CONFIGURED")
    end
    local summary = regionSummary(zone.destinationRegion)
    local stats = zone.destinationTileStats
    if type(stats) ~= "table" or stats.total == nil then
        return summary .. " | " .. tr(
            "UI_PNC_CommandHub_Zone_DestinationStatsUnavailable",
            "FREE CAPACITY UNKNOWN")
    end
    local details = {}
    if (tonumber(stats.occupied) or 0) > 0 then
        details[#details + 1] = tr(
            "UI_PNC_CommandHub_Zone_Occupied", "OCCUPIED") .. ": "
            .. tostring(stats.occupied)
    end
    if (tonumber(stats.blocked) or 0) > 0 then
        details[#details + 1] = tr(
            "UI_PNC_CommandHub_Zone_Blocked", "BLOCKED") .. ": "
            .. tostring(stats.blocked)
    end
    if (tonumber(stats.reserved) or 0) > 0 then
        details[#details + 1] = tr(
            "UI_PNC_CommandHub_Zone_Reserved", "RESERVED") .. ": "
            .. tostring(stats.reserved)
    end
    if (tonumber(stats.unloaded) or 0) > 0 then
        details[#details + 1] = tr(
            "UI_PNC_CommandHub_Zone_Unloaded", "UNLOADED") .. ": "
            .. tostring(stats.unloaded)
    end
    return summary .. " | " .. tr(
        "UI_PNC_CommandHub_Zone_Free", "FREE") .. ": "
        .. tostring(stats.free or 0) .. "/" .. tostring(stats.total)
        .. (#details > 0 and " | " .. table.concat(details, " ") or "")
end

local function zoneSummary(zone, kind)
    if not zone then return tr("UI_PNC_CommandHub_Zone_NotConfigured",
        "NOT CONFIGURED") end
    if kind == "base_zone" then
        local geometry = zone.geometry
        local region = geometry and (geometry.region or geometry) or nil
        return regionSummary(region)
    end
    if kind == "lumber" then
        return tostring(zone.available or 0) .. " "
            .. tr("UI_PNC_CommandHub_Zone_TreesReady", "TREES READY")
    end
    if kind == "fishing" then
        return tostring(zone.spotCount or 0) .. " "
            .. tr("UI_PNC_CommandHub_Zone_FishingSpots", "FISHING SPOTS")
    end
    return tr("UI_PNC_CommandHub_Zone_Configured", "CONFIGURED")
end

Registry.Register({
    id = "base_zone", order = 5,
    titleKey = "UI_PNC_CommandHub_Zone_Base",
    titleFallback = "Base Zone",
    helpKey = "UI_PNC_CommandHub_Zone_BaseHelp",
    helpFallback = "Protect the facilities and storage that anchor your base.",
    getState = function(snapshot) return stateFor(snapshot, "base_zone") end,
    applyResult = BaseTerritory.ApplyResult,
    sections = {
        {
            id = "base", titleKey = "UI_PNC_CommandHub_Zone_BaseArea",
            titleFallback = "BASE ZONE",
            controls = {
                {
                    id = "create", action = "create",
                    titleKey = "UI_PNC_Base_ClaimAction",
                    titleFallback = "SET TERRITORY",
                    variant = "primary",
                },
                {
                    id = "expand", action = "expand",
                    titleKey = "UI_PNC_Base_ExpandAction",
                    titleFallback = "EXPAND TERRITORY",
                    variant = "primary",
                },
                {
                    id = "shrink", action = "shrink",
                    titleKey = "UI_PNC_Base_ShrinkAction",
                    titleFallback = "SHRINK TERRITORY",
                    variant = "warning",
                },
            },
            open = function(window, operation)
                return BaseTerritory.Begin(window, operation)
            end,
            summary = function(zone) return zoneSummary(zone, "base_zone") end,
        },
    },
})

local function openRegion(window, definition, section)
    local zone = window:getZoneState()
    local initial = section.initialRegion and section.initialRegion(zone)
        or zone and zone.geometry or emptyRegion()
    local options = {
        title = tr(section.selectorTitleKey, section.selectorTitleFallback),
        instruction = tr(section.selectorHelpKey, section.selectorHelpFallback),
        initialRegion = initial,
        selectionKind = "region",
        maxTiles = tonumber(PNC.Const and PNC.Const[definition.maxTilesKey])
            or definition.maxTiles or 10000,
        highlightColor = section.highlightColor,
        previewColor = section.previewColor,
        validate = section.validate,
        ownerWindow = window,
        player = getSpecificPlayer and getSpecificPlayer(0) or nil,
        playerNum = 0,
        onConfirm = function(region)
            local options = { region = region }
            local existing = window:getZoneState()
            if existing and existing.id then options.zoneId = existing.id end
            if definition.roomType then
                options.roomType = definition.roomType
                local clientState = PNC.Network and PNC.Network.ClientState or nil
                local settlement = clientState and (
                    (clientState.colonyManagement and clientState.colonyManagement.settlement)
                    or (clientState.colonyBase and clientState.colonyBase.settlement)
                ) or nil
                if settlement and settlement.id then
                    options.baseId = settlement.id
                end
            end
            local ok, reason
            if PNC.Client and PNC.Client.RequestColonyAction then
                ok, reason = PNC.Client.RequestColonyAction(
                    definition.setAction, options)
            else
                ok, reason = false, "CLIENT_UNAVAILABLE"
            end
            if ok == false then
                window:setStatus(tostring(reason or "ZONE_CREATE_FAILED"))
                return false
            end
            window:setStatus(tr("UI_PNC_CommandHub_Zone_RequestSent",
                "ZONE REQUEST SENT"))
            return true
        end,
    }
    return Selector.Open(options)
end

local function openCorpse(window, sectionID)
    if not CorpseHaulUI or not CorpseHaulUI.Open then return false end
    local result, reason = CorpseHaulUI.Open(window, sectionID)
    if result then
        window:setStatus(tr("UI_PNC_CommandHub_Zone_RequestSent",
            "ZONE REQUEST SENT"))
    end
    if reason == "CORPSE_SOURCE_REQUIRED" then
        reason = tr("UI_PNC_CommandHub_Zone_CorpseSourceRequired",
            "CREATE CORPSE COLLECT FIRST")
    end
    return result, reason
end

local function clearCorpse(window)
    local current = PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.colonyManagement or {}
    local settlement = current.settlement or nil
    local ok, reason
    if PNC.Client and PNC.Client.RequestColonyAction then
        ok, reason = PNC.Client.RequestColonyAction(
            "corpse_haul_zones_clear", { baseId = settlement and settlement.id })
    else
        ok, reason = false, "CLIENT_UNAVAILABLE"
    end
    if ok == false then window:setStatus(tostring(reason or "CLEAR_FAILED")) end
    return ok
end

Registry.Register({
    id = "lumber", order = 10,
    titleKey = "UI_PNC_CommandHub_Zone_ChopWood",
    titleFallback = "Chop wood",
    helpKey = "UI_PNC_CommandHub_Zone_ChopWoodHelp",
    helpFallback = "Select the trees colonists may cut.",
    setAction = "lumber_zone_set", clearAction = "lumber_zone_clear",
    maxTilesKey = "LUMBER_MAX_ZONE_TILES", maxTiles = 10000,
    getState = function(snapshot) return stateFor(snapshot, "lumber") end,
    sections = {
        {
            id = "lumber", titleKey = "UI_PNC_CommandHub_Zone_LumberArea",
            titleFallback = "DESIGNATED CHOPPING AREA",
            selectorTitleKey = "UI_PNC_CommandHub_Zone_LumberSelectTitle",
            selectorTitleFallback = "SELECT TREES TO CHOP",
            selectorHelpKey = "UI_PNC_CommandHub_Zone_LumberSelectHelp",
            selectorHelpFallback = "Drag over connected trees to designate them.",
            validate = validateLumber,
            highlightColor = { r = 0.20, g = 1.00, b = 0.28, a = 0.45 },
            previewColor = { r = 0.35, g = 1.00, b = 0.40, a = 0.25 },
            summary = function(zone) return zoneSummary(zone, "lumber") end,
        },
    },
})

Registry.Register({
    id = "corpse_haul", order = 20,
    titleKey = "UI_PNC_CommandHub_Zone_GrabCorpse",
    titleFallback = "Grab corpse",
    helpKey = "UI_PNC_CommandHub_Zone_GrabCorpseHelp",
    helpFallback = "Designate where corpses are collected and dumped.",
    getState = function(snapshot) return stateFor(snapshot, "corpse_haul") end,
    sections = {
        {
            id = "source", titleKey = "UI_PNC_CommandHub_Zone_CorpseCollect",
            titleFallback = "CORPSE COLLECT",
            summary = function(zone)
                return corpseSourceSummary(zone)
            end,
            open = function(window)
                return openCorpse(window, "source")
            end,
            clear = clearCorpse,
        },
        {
            id = "destination", titleKey = "UI_PNC_CommandHub_Zone_CorpseDump",
            titleFallback = "CORPSE DUMP",
            summary = function(zone)
                return corpseDestinationSummary(zone)
            end,
            open = function(window)
                return openCorpse(window, "destination")
            end,
            clear = clearCorpse,
        },
    },
})

Registry.Register({
    id = "fishing", order = 30,
    titleKey = "UI_PNC_CommandHub_Zone_Fishing",
    titleFallback = "Fishing",
    helpKey = "UI_PNC_CommandHub_Zone_FishingHelp",
    helpFallback = "Select connected land and water for fishing.",
    setAction = "fishing_zone_set", clearAction = "fishing_zone_clear",
    maxTilesKey = "FISHING_MAX_ZONE_TILES", maxTiles = 10000,
    getState = function(snapshot) return stateFor(snapshot, "fishing") end,
    sections = {
        {
            id = "fishing", titleKey = "UI_PNC_CommandHub_Zone_FishingArea",
            titleFallback = "DESIGNATED FISHING AREA",
            selectorTitleKey = "UI_PNC_CommandHub_Zone_FishingSelectTitle",
            selectorTitleFallback = "SELECT FISHING AREA",
            selectorHelpKey = "UI_PNC_CommandHub_Zone_FishingSelectHelp",
            selectorHelpFallback = "Select connected land and water; shoreline land becomes fishing spots.",
            validate = validateFishing,
            highlightColor = { r = 0.15, g = 1.00, b = 0.38, a = 0.42 },
            previewColor = { r = 0.30, g = 1.00, b = 0.45, a = 0.28 },
            summary = function(zone) return zoneSummary(zone, "fishing") end,
        },
    },
})

local function baseRegionFromClientState()
    local clientState = PNC.Network and PNC.Network.ClientState or nil
    local settlement = clientState and (
        (clientState.colonyManagement and clientState.colonyManagement.settlement)
        or (clientState.colonyBase and clientState.colonyBase.settlement)
    ) or nil
    local geometry = settlement and settlement.geometry or nil
    return geometry and (geometry.region or geometry) or nil, settlement
end

local function makeRoomZoneValidator(def)
    return function(region)
        local valid, reason = connected(region)
        if not valid then return false, reason end
        if def.mustBeInsideBase then
            local baseRegion = baseRegionFromClientState()
            if not baseRegion then
                return false, tr("UI_PNC_CommandHub_Zone_BaseRequired",
                    "Create a Base Zone first.")
            end
            if type(GridRegion.isSubset) == "function" then
                if not GridRegion.isSubset(region, baseRegion) then
                    return false, tr("UI_PNC_CommandHub_Zone_OutsideBase",
                        "Room zone must stay inside your Base Zone.")
                end
            elseif type(GridRegion.subtract) == "function" then
                local outside = GridRegion.subtract(region, baseRegion)
                if GridRegion.countTiles(outside) > 0 then
                    return false, tr("UI_PNC_CommandHub_Zone_OutsideBase",
                        "Room zone must stay inside your Base Zone.")
                end
            end
        end
        return true
    end
end

local function registerRoomZones()
    if not RoomZones or type(RoomZones.All) ~= "function" then return end
    for _, def in ipairs(RoomZones.All()) do
        Registry.Register({
            id = def.id,
            roomType = def.id,
            order = def.order,
            titleKey = def.titleKey,
            titleFallback = def.titleFallback or def.id,
            helpKey = def.helpKey,
            helpFallback = def.helpFallback or "",
            setAction = "room_zone_set",
            clearAction = "room_zone_clear",
            maxTiles = def.maxTiles or 2500,
            getState = function(snapshot) return stateFor(snapshot, def.id) end,
            sections = {
                {
                    id = def.id,
                    titleKey = def.sectionTitleKey,
                    titleFallback = def.sectionTitleFallback or string.upper(def.id),
                    selectorTitleKey = def.selectorTitleKey,
                    selectorTitleFallback = def.selectorTitleFallback or "SELECT ROOM ZONE",
                    selectorHelpKey = def.selectorHelpKey,
                    selectorHelpFallback = def.selectorHelpFallback
                        or "Drag inside your Base Zone to designate this room.",
                    validate = makeRoomZoneValidator(def),
                    highlightColor = def.highlightColor,
                    previewColor = def.previewColor,
                    summary = function(zone)
                        if not zone or not zone.geometry then
                            return tr("UI_PNC_CommandHub_Zone_NotConfigured", "NOT CONFIGURED")
                        end
                        return regionSummary(zone.geometry)
                    end,
                    clear = function(window)
                        local _, settlement = baseRegionFromClientState()
                        if not PNC.Client or not PNC.Client.RequestColonyAction then
                            window:setStatus("CLIENT_UNAVAILABLE")
                            return false
                        end
                        local ok, reason = PNC.Client.RequestColonyAction("room_zone_clear", {
                            roomType = def.id,
                            baseId = settlement and settlement.id or nil,
                        })
                        if ok == false then
                            window:setStatus(tostring(reason or "CLEAR_FAILED"))
                        end
                        return ok
                    end,
                },
            },
        })
    end
end

registerRoomZones()

function Registry.OpenSelector(window, definition, section)
    return openRegion(window, definition, section)
end

return Registry
