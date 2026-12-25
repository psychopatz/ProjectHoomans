-- Authoritative resolver for semantic camping sites.
--
-- Client room/campfire observations are preferences only. The server performs
-- the final lookup against its own loaded world immediately before creating an
-- action plan, so discovery never becomes an unvalidated order.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticDiagnostics"

local Resolver = PNC.ConvoEngine.CampSiteResolver or {}
PNC.ConvoEngine.CampSiteResolver = Resolver
local CampSite = PNC.ConvoEngine.CampSite
    or require "PNC/ConvoEngine/PNC_SemanticCampSite"
local Geometry = PNC.ConvoEngine.CampSiteGeometry
    or require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry"
local WorldTargets = PNC.ConvoEngine.WorldTargetResolver
    or require "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver"
local Diagnostics = PNC.ConvoEngine.SemanticDiagnostics

Resolver.VERSION = 1
Resolver.DEFAULT_RADIUS = 32
Resolver.CAMPFIRE_RADIUS = 16

local function text(value, maximum)
    local result = tostring(value or "")
    if maximum then result = string.sub(result, 1, maximum) end
    return result ~= "" and result or nil
end

local function number(value)
    value = tonumber(value)
    if value ~= nil and value == value then return value end
    return nil
end

local function call(object, method, ...)
    local fn = object and object[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, object, ...)
    return ok and value or nil
end

local function position(value)
    local x = number(call(value, "getX"))
    local y = number(call(value, "getY"))
    local z = number(call(value, "getZ")) or 0
    if x ~= nil and y ~= nil then return x, y, z end
    if type(value) == "table" then
        x = number(value.x or value.targetX)
        y = number(value.y or value.targetY)
        z = number(value.z or value.targetZ) or 0
        if x ~= nil and y ~= nil then return x, y, z end
    end
    return nil
end

local function originFor(context)
    context = type(context) == "table" and context or {}
    local origin = context.selectionOrigin or context.player
        or context.origin or context.body
    if origin then return origin end
    local record = context.record
    if not record then return nil end
    local x, y, z = position(record)
    if x == nil or y == nil then return nil end
    return {
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
    }
end

local function cellFor(context)
    if type(context) == "table" and context.cell then
        return context.cell
    end
    if type(getCell) == "function" then
        return getCell()
    end
    return nil
end

local function scopeFor(target)
    local scope = CampSite.NormalizeScope(target and (
        target.scope or target.siteScope))
    if scope then return scope end
    if target and (target.roomQuery or target.roomType or target.roomID) then
        return CampSite.SCOPES.ROOM
    end
    if target and (target.campfireID or target.fireID) then
        return CampSite.SCOPES.CAMPFIRE
    end
    return CampSite.SCOPES.HERE
end

local function queryFor(target)
    if type(target) ~= "table" then return nil end
    local query = target.roomQuery or target.query
        or target.roomType or target.roomName
    if type(query) == "table" then
        query = query.text or query.value or query.concept
    end
    query = text(query, CampSite.MAX_QUERY)
    if query == "house" or query == "building"
        or query == "indoors" or query == "inside"
    then
        return nil
    end
    return query
end

local function hintFor(target, scope)
    local hint = target and target.clientHint
    if type(hint) ~= "table" then return nil end
    local hintScope = CampSite.NormalizeScope(
        hint.siteScope or hint.scope)
    if hintScope and hintScope ~= scope and scope ~= CampSite.SCOPES.HERE then
        return nil
    end
    return hint
end

local function safeHintDistance(hint, origin, radius)
    local hx, hy, hz = position(hint)
    local ox, oy, oz = position(origin)
    local maximum
    if hx == nil or hy == nil or ox == nil or oy == nil then return false end
    maximum = math.max(4, math.min(40, number(radius) or 16) + 4)
    return (hx - ox) * (hx - ox) + (hy - oy) * (hy - oy)
        <= maximum * maximum
        and math.abs(hz - oz) <= 1
end

local function campfireTarget(target, hint, origin)
    local output = {
        kind = "campfire",
        targetID = text(target and (target.campfireID or target.fireID
            or target.targetID or target.objectID or target.worldID)),
        radius = math.max(4, math.min(32,
            number(target and target.radius) or Resolver.CAMPFIRE_RADIUS)),
        stopDistance = math.max(0.25,
            number(target and target.stopDistance) or 1.25),
        mode = text(target and target.mode) or "walk",
    }
    if hint and hint.kind == "campfire"
        and safeHintDistance(hint, origin, output.radius)
    then
        output.clientHint = hint
    end
    return output
end

local function normalizeSlots(slots)
    if type(slots) ~= "table" then return nil end
    local output = {}
    local limit = math.min(#slots, 12)
    for index = 1, limit do
        local slot = slots[index]
        local sx = type(slot) == "table" and number(slot.x) or nil
        local sy = type(slot) == "table" and number(slot.y) or nil
        local sz = type(slot) == "table" and number(slot.z) or 0
        if sx ~= nil and sy ~= nil then
            output[#output + 1] = { x = sx, y = sy, z = sz }
        end
    end
    return #output > 0 and output or nil
end

local function normalizeRoomSite(site)
    local movementX
    local movementY
    local movementZ
    if type(site) ~= "table" then return nil end
    movementX = number(site.movementX) or number(site.x)
    movementY = number(site.movementY) or number(site.y)
    movementZ = number(site.movementZ)
        or number(site.z) or 0
    if movementX == nil or movementY == nil then return nil end
    return {
        kind = CampSite.KIND,
        scope = CampSite.SCOPES.ROOM,
        siteScope = CampSite.SCOPES.ROOM,
        siteID = text(site.siteID, 128),
        roomID = text(site.roomID, 128),
        buildingID = text(site.buildingID, 128),
        roomType = text(site.roomType, 48),
        roomName = text(site.roomName, 64),
        roomBounds = CampSite.NormalizeBounds(site.roomBounds),
        x = movementX,
        y = movementY,
        z = movementZ,
        movementX = movementX,
        movementY = movementY,
        movementZ = movementZ,
        slots = normalizeSlots(site.slots),
        capacity = number(site.capacity),
        campCapacity = number(site.campCapacity),
        narrow = site.narrow == true and true or nil,
        exitCount = number(site.exitCount),
        label = text(site.label, CampSite.MAX_LABEL) or "room",
        labelKey = text(site.labelKey, 96) or "semantic.camp.room",
        risk = text(site.risk, 32) or "sheltered",
        mode = text(site.mode, 16) or "walk",
        stopDistance = math.max(0.25, number(site.stopDistance) or 0.7),
        radius = math.max(0.5, math.min(16, number(site.radius) or 3)),
        resourceRadius = math.max(1, math.min(24,
            number(site.resourceRadius) or 12)),
    }
end

local function normalizeCampfireSite(site)
    local movementX
    local movementY
    local movementZ
    if type(site) ~= "table" then return nil end
    movementX = number(site.movementX) or number(site.x)
    movementY = number(site.movementY) or number(site.y)
    movementZ = number(site.movementZ)
        or number(site.z) or 0
    if movementX == nil or movementY == nil then return nil end
    return {
        kind = CampSite.KIND,
        scope = CampSite.SCOPES.CAMPFIRE,
        siteScope = CampSite.SCOPES.CAMPFIRE,
        siteID = text(site.targetID or site.resourceKey, 128),
        campfireID = text(site.targetID or site.resourceKey, 128),
        x = movementX,
        y = movementY,
        z = movementZ,
        movementX = movementX,
        movementY = movementY,
        movementZ = movementZ,
        label = "campfire",
        labelKey = "semantic.camp.campfire",
        risk = "exposed",
        mode = text(site.mode, 16) or "walk",
        stopDistance = math.max(0.25, number(site.stopDistance) or 1.25),
        radius = math.max(0.5, math.min(16, number(site.radius) or 3)),
        resourceRadius = math.max(1, math.min(24,
            number(site.resourceRadius) or 12)),
        clientHintAccepted = site.clientHintAccepted == true,
        clientHintRejected = site.clientHintRejected == true,
    }
end

local function sameOptionalID(expected, actual)
    return expected == nil or tostring(expected) == ""
        or tostring(expected) == tostring(actual or "")
end

local Internal = Resolver.Internal or {}
Resolver.Internal = Internal
Internal.Text = text
Internal.Number = number
Internal.Call = call
Internal.Position = position
Internal.OriginFor = originFor
Internal.CellFor = cellFor
Internal.ScopeFor = scopeFor
Internal.QueryFor = queryFor
Internal.HintFor = hintFor
Internal.SafeHintDistance = safeHintDistance
Internal.CampfireTarget = campfireTarget
Internal.NormalizeRoomSite = normalizeRoomSite
Internal.NormalizeCampfireSite = normalizeCampfireSite
Internal.SameOptionalID = sameOptionalID

return Resolver
