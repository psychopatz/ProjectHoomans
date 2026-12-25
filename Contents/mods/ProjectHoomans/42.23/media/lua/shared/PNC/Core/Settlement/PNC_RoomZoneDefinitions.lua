-- Declarative registry for modular room zones painted inside a Base Zone.
-- Adding a new room variant requires only one RoomZones.Register(...) entry;
-- Command Hub UI, overlay rendering, server persistence, and NPC activity
-- routing all consume this registry dynamically.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.RoomZoneDefinitions = PNC.RoomZoneDefinitions or {}

local Registry = PNC.RoomZoneDefinitions
Registry.ById = Registry.ById or {}
Registry.Ordered = Registry.Ordered or {}

local function _sortCmp1(a, b)
    local ao = tonumber(a.order) or 100
    local bo = tonumber(b.order) or 100
    if ao == bo then return tostring(a.id) < tostring(b.id) end
    return ao < bo
end

local function rebuildOrder()
    local list = {}
    for _, def in pairs(Registry.ById) do
        list[#list + 1] = def
    end
    PC_Util.sort(list, _sortCmp1)
    Registry.Ordered = list
end

function Registry.Register(def)
    if type(def) ~= "table" then return nil, "INVALID_ROOM_ZONE_DEFINITION" end
    local id = tostring(def.id or "")
    if id == "" then return nil, "ROOM_ZONE_ID_REQUIRED" end
    def.id = id
    def.zoneId = def.zoneId or ("room_" .. id)
    def.order = tonumber(def.order) or 100
    def.mustBeInsideBase = def.mustBeInsideBase ~= false
    def.maxTiles = tonumber(def.maxTiles) or 2500
    def.capabilities = type(def.capabilities) == "table" and def.capabilities or {}
    def.detectorIds = type(def.detectorIds) == "table" and def.detectorIds or {}
    def.autonomyAds = type(def.autonomyAds) == "table" and def.autonomyAds or {}
    def.color = type(def.color) == "table" and def.color
        or { r = 0.45, g = 0.78, b = 0.95, a = 0.28 }
    def.previewColor = type(def.previewColor) == "table" and def.previewColor
        or { r = def.color.r, g = def.color.g, b = def.color.b, a = 0.22 }
    def.highlightColor = type(def.highlightColor) == "table" and def.highlightColor
        or { r = def.color.r, g = def.color.g, b = def.color.b, a = 0.42 }
    Registry.ById[id] = def
    rebuildOrder()
    return def
end

function Registry.Get(id)
    return Registry.ById[tostring(id or "")]
end

function Registry.All()
    return Registry.Ordered
end

function Registry.ListByCapability(capability)
    local cap = tostring(capability or "")
    local output = {}
    if cap == "" then return output end
    for i = 1, #Registry.Ordered do
        local def = Registry.Ordered[i]
        for j = 1, #(def.capabilities or {}) do
            if tostring(def.capabilities[j]) == cap then
                output[#output + 1] = def
                break
            end
        end
    end
    return output
end

function Registry.MatchesCapability(roomType, capability)
    local def = Registry.Get(roomType)
    if not def then return false end
    local cap = tostring(capability or "")
    for i = 1, #(def.capabilities or {}) do
        if tostring(def.capabilities[i]) == cap then return true end
    end
    return false
end

-- Built-in room zones. Future variants (e.g. recreation, study, kitchen)
-- register here with zero UI or service changes.
Registry.Register({
    id = "living_room",
    order = 12,
    titleKey = "UI_PNC_CommandHub_Zone_LivingRoom",
    titleFallback = "Living room",
    helpKey = "UI_PNC_CommandHub_Zone_LivingRoomHelp",
    helpFallback = "Designate a hangout area inside your base where colonists relax and socialize during free time.",
    sectionTitleKey = "UI_PNC_CommandHub_Zone_LivingRoomArea",
    sectionTitleFallback = "LIVING ROOM ZONE",
    selectorTitleKey = "UI_PNC_CommandHub_Zone_LivingRoomSelectTitle",
    selectorTitleFallback = "SELECT LIVING ROOM",
    selectorHelpKey = "UI_PNC_CommandHub_Zone_LivingRoomSelectHelp",
    selectorHelpFallback = "Drag inside your Base Zone to designate the Living Room.",
    color = { r = 0.28, g = 0.80, b = 0.96, a = 0.28 },
    mustBeInsideBase = true,
    capabilities = { "living", "recreation" },
    detectorIds = { "seat" },
    autonomyAds = { "ad.rest_seat", "ad.social_lounge" },
    moraleModifier = "recreation",
    moraleBonus = 0.12,
    preferTableAdjacent = false,
})

Registry.Register({
    id = "dining_room",
    order = 14,
    titleKey = "UI_PNC_CommandHub_Zone_DiningRoom",
    titleFallback = "Dining room",
    helpKey = "UI_PNC_CommandHub_Zone_DiningRoomHelp",
    helpFallback = "Designate a dining area inside your base where colonists sit and eat meals.",
    sectionTitleKey = "UI_PNC_CommandHub_Zone_DiningRoomArea",
    sectionTitleFallback = "DINING ROOM ZONE",
    selectorTitleKey = "UI_PNC_CommandHub_Zone_DiningRoomSelectTitle",
    selectorTitleFallback = "SELECT DINING ROOM",
    selectorHelpKey = "UI_PNC_CommandHub_Zone_DiningRoomSelectHelp",
    selectorHelpFallback = "Drag inside your Base Zone to designate the Dining Room.",
    color = { r = 0.98, g = 0.72, b = 0.24, a = 0.28 },
    mustBeInsideBase = true,
    capabilities = { "food.dine" },
    detectorIds = { "seat" },
    autonomyAds = {},
    moraleModifier = "food_quality",
    moraleBonus = 0.10,
    preferTableAdjacent = true,
})

return Registry
