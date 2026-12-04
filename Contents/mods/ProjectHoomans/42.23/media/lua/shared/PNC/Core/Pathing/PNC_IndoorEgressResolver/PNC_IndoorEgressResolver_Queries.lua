-- Tier 0 Indoor Egress Resolver: square, passage, and blacklist queries.
PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal
local DOOR_BLACKLIST_MS = 8000
local BLACKLIST_CAP = 12
local floor = math.floor

function Internal.ClearArray(list)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.clearArray) == "function" then
        return util.clearArray(list, 1)
    end
    for i = #list, 1, -1 do list[i] = nil end
    return list
end

function Resolver.IsIndoorSquare(sq)
    if not sq then return false end
    local query = PNC.TraversalQuery
    if query and type(query.IsIndoorSquare) == "function"
        and query.IsIndoorSquare(sq) == true
    then
        return true
    end
    if type(sq.isInARoom) == "function" and sq:isInARoom() == true then
        return true
    end
    if type(sq.getRoom) == "function" and sq:getRoom() ~= nil then
        return true
    end
    if type(sq.getIsoWorldRegion) == "function" then
        local region = sq:getIsoWorldRegion()
        if region ~= nil and type(region.isEnclosed) == "function"
            and region:isEnclosed() == true
        then
            return true
        end
    end
    return false
end

local function regionIdOf(sq)
    if not sq or type(sq.getIsoWorldRegion) ~= "function" then return nil end
    local reg = sq:getIsoWorldRegion()
    if not reg then return nil end
    if type(reg.getID) == "function" then return reg:getID() end
    return reg
end

function Internal.SameBuildingOrRegion(a, b)
    if not a or not b then return false end
    local ba = type(a.getBuilding) == "function" and a:getBuilding() or nil
    local bb = type(b.getBuilding) == "function" and b:getBuilding() or nil
    if ba ~= nil or bb ~= nil then return ba ~= nil and ba == bb end
    local ra = regionIdOf(a)
    local rb = regionIdOf(b)
    if ra ~= nil or rb ~= nil then return ra ~= nil and ra == rb end
    local rma = type(a.getRoom) == "function" and a:getRoom() or nil
    local rmb = type(b.getRoom) == "function" and b:getRoom() or nil
    return rma ~= nil and rma == rmb
end

function Internal.EnclosureKeyFor(sq)
    local building = type(sq.getBuilding) == "function" and sq:getBuilding() or nil
    if building ~= nil then
        local def = type(building.getDef) == "function" and building:getDef() or nil
        if def and type(def.getID) == "function" then
            return "bld:" .. tostring(def:getID())
        end
        return "bld:" .. tostring(building)
    end
    local regId = regionIdOf(sq)
    if regId ~= nil then return "reg:" .. tostring(regId) end
    local room = type(sq.getRoom) == "function" and sq:getRoom() or nil
    if room ~= nil then return "room:" .. tostring(room) end
    return nil
end

local function callTrue(obj, name)
    local fn = obj and obj[name] or nil
    return type(fn) == "function" and fn(obj) == true
end

function Internal.IsInteriorStandable(sq)
    if not sq or callTrue(sq, "isSolid") or callTrue(sq, "isSolidTrans") then
        return false
    end
    if type(sq.isFree) == "function" and sq:isFree(false) == false then
        return false
    end
    return true
end

function Internal.IsExteriorStandable(sq)
    return Internal.IsInteriorStandable(sq)
end

-- Porch tiles adjacent to exterior doors frequently carry IsoFlagType.solidtrans
-- from porch railings, columns, or door-trim props, which makes IsoGridSquare.isFree(false)
-- return false even though the doorway threshold itself is walkable. Allow
-- non-solid floored tiles for door exteriors so front porch doors are never dropped.
function Internal.IsDoorExteriorStandable(sq)
    if not sq or callTrue(sq, "isSolid") then
        return false
    end
    if type(sq.hasFloor) == "function" and sq:hasFloor() == false then
        return false
    end
    return true
end

local function edgeObj(a, b, m)
    local fn = a and a[m] or nil
    local res = type(fn) == "function" and fn(a, b) or nil
    if res then return res end
    fn = b and b[m] or nil
    return type(fn) == "function" and fn(b, a) or nil
end

function Internal.QueryPassageBetween(sq, nSq)
    local obj = edgeObj(sq, nSq, "getDoorTo")
    if obj then return obj, "door" end
    obj = edgeObj(sq, nSq, "getWindowTo") or edgeObj(sq, nSq, "getWindowThumpableTo")
    if obj then return obj, "window" end
    return nil, nil
end

local function hasForceLockedProp(obj)
    if not obj or type(obj.getProperties) ~= "function" then return false end
    local props = obj:getProperties()
    return props ~= nil and type(props.has) == "function" and props:has("forceLocked") == true
end

local function canActorOpenEntryDoor(obj, body)
    if callTrue(obj, "IsOpen") or callTrue(obj, "isOpen") then return true end
    if not (callTrue(obj, "isLocked") or callTrue(obj, "isLockedByKey")) then
        return true
    end
    if body and type(obj.couldBeOpen) == "function" and obj:couldBeOpen(body) == true then
        return true
    end
    local keyId = type(obj.getKeyId) == "function" and tonumber(obj:getKeyId()) or nil
    if keyId ~= nil and keyId >= 0 and body and type(body.getInventory) == "function" then
        local inv = body:getInventory()
        if inv and type(inv.haveThisKeyId) == "function"
            and inv:haveThisKeyId(keyId) ~= nil
        then
            return true
        end
    end
    return false
end

function Internal.IsDoorUsable(record, exit, now, body, forEntry)
    local obj = exit.object
    if not obj or callTrue(obj, "isBarricaded") or callTrue(obj, "isLockedByPadlock")
        or hasForceLockedProp(obj)
    then
        return false
    end
    if forEntry == true and (exit.inStandable == false or not canActorOpenEntryDoor(obj, body)) then
        return false
    end
    if PNC.PathService and type(PNC.PathService.IsDoorRefused) == "function"
        and PNC.PathService.IsDoorRefused(obj, now) == true
    then
        return false
    end
    return not Resolver.IsExitBlacklisted(record, exit.outX, exit.outY, exit.z, now)
end

function Resolver.IsWindowPassableBrokenOrOpen(obj)
    if not obj or callTrue(obj, "isBarricaded") or callTrue(obj, "isPermaLocked")
        or callTrue(obj, "isInvincible")
    then
        return false
    end
    return callTrue(obj, "IsOpen")
        or callTrue(obj, "isOpen")
        or callTrue(obj, "isSmashed")
        or callTrue(obj, "IsSmashed")
        or callTrue(obj, "isDestroyed")
end

function Internal.IsWindowUsable(record, exit, now)
    local obj = exit.object
    if not obj or callTrue(obj, "isBarricaded") or callTrue(obj, "isPermaLocked")
        or callTrue(obj, "isInvincible")
    then
        return false
    end
    return not Resolver.IsExitBlacklisted(record, exit.outX, exit.outY, exit.z, now)
end

function Resolver.BlacklistExit(record, x, y, z, now, ttlMs)
    if not record or x == nil or y == nil then return false end
    record.runtime = record.runtime or {}
    local list = record.runtime.egressBlacklist or {}
    now = tonumber(now) or 0
    local untilAt = now + math.max(1000, tonumber(ttlMs) or DOOR_BLACKLIST_MS)
    local ix, iy, iz = floor(x), floor(y), floor(tonumber(z) or 0)
    local write = 0
    for i = 1, #list do
        local item = list[i]
        if item and now < (tonumber(item.untilAt) or 0)
            and not (item.x == ix and item.y == iy and item.z == iz)
        then
            write = write + 1
            list[write] = item
        end
    end
    for i = #list, write + 1, -1 do list[i] = nil end
    if #list >= BLACKLIST_CAP then table.remove(list, 1) end
    list[#list + 1] = { x = ix, y = iy, z = iz, untilAt = untilAt }
    record.runtime.egressBlacklist = list
    return true
end

function Resolver.BlacklistCurrentExit(record, now, _reason)
    local eg = record and record.runtime and record.runtime.indoorEgress or nil
    if not eg or eg.outX == nil or eg.outY == nil then return false end
    Resolver.BlacklistExit(record, eg.outX, eg.outY, eg.z or 0, now)
    record.runtime.indoorEgress = nil
    return true
end

function Resolver.IsExitBlacklisted(record, x, y, z, now)
    local list = record and record.runtime and record.runtime.egressBlacklist or nil
    if type(list) ~= "table" or #list == 0 then return false end
    now = tonumber(now) or 0
    local ix, iy, iz = floor(x), floor(y), floor(tonumber(z) or 0)
    for i = 1, #list do
        local item = list[i]
        if item and now < (tonumber(item.untilAt) or 0)
            and item.x == ix and item.y == iy and item.z == iz
        then
            return true
        end
    end
    return false
end

function Resolver.Clear(record)
    if record and record.runtime then
        record.runtime.indoorEgress = nil
    end
end
