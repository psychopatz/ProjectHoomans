-- Tier 0 Indoor Egress Resolver: square, passage, and blacklist queries.

PNC = PNC or {}
PNC.IndoorEgressResolver = PNC.IndoorEgressResolver or {}
PNC.IndoorEgressResolver.Internal = PNC.IndoorEgressResolver.Internal or {}

local Resolver = PNC.IndoorEgressResolver
local Internal = Resolver.Internal

local DOOR_BLACKLIST_MS = 30000
local BLACKLIST_CAP = 12

function Internal.ClearArray(list)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.clearArray) == "function" then
        return util.clearArray(list, 1)
    end
    for i = #list, 1, -1 do
        list[i] = nil
    end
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

function Internal.IsExteriorStandable(sq)
    if not sq then return false end
    if type(sq.isSolid) == "function" and sq:isSolid() == true then return false end
    if type(sq.isSolidTrans) == "function" and sq:isSolidTrans() == true then return false end
    if type(sq.isFree) == "function" and sq:isFree(false) == false then return false end
    return true
end

function Internal.QueryPassageBetween(sq, nSq)
    if type(sq.getDoorTo) == "function" then
        local door = sq:getDoorTo(nSq)
        if not door and type(nSq.getDoorTo) == "function" then door = nSq:getDoorTo(sq) end
        if door then return door, "door" end
    end
    if type(sq.getWindowTo) == "function" then
        local win = sq:getWindowTo(nSq)
        if not win and type(nSq.getWindowTo) == "function" then win = nSq:getWindowTo(sq) end
        if win then return win, "window" end
    end
    if type(sq.getWindowThumpableTo) == "function" then
        local thump = sq:getWindowThumpableTo(nSq)
        if not thump and type(nSq.getWindowThumpableTo) == "function" then
            thump = nSq:getWindowThumpableTo(sq)
        end
        if thump then return thump, "window" end
    end
    return nil, nil
end

local function hasForceLockedProp(obj)
    if not obj or type(obj.getProperties) ~= "function" then return false end
    local props = obj:getProperties()
    return props ~= nil and type(props.has) == "function" and props:has("forceLocked") == true
end

function Internal.IsDoorUsable(record, exit, now)
    local obj = exit.object
    if not obj then return false end
    if type(obj.isBarricaded) == "function" and obj:isBarricaded() == true then return false end
    if type(obj.isLockedByPadlock) == "function" and obj:isLockedByPadlock() == true then return false end
    if hasForceLockedProp(obj) then return false end
    if PNC.PathService and type(PNC.PathService.IsDoorRefused) == "function"
        and PNC.PathService.IsDoorRefused(obj, now) == true
    then
        return false
    end
    return not Resolver.IsExitBlacklisted(record, exit.outX, exit.outY, exit.z, now)
end

function Internal.IsWindowUsable(record, exit, now)
    local obj = exit.object
    if not obj then return false end
    if type(obj.isBarricaded) == "function" and obj:isBarricaded() == true then return false end
    if type(obj.isPermaLocked) == "function" and obj:isPermaLocked() == true then return false end
    return not Resolver.IsExitBlacklisted(record, exit.outX, exit.outY, exit.z, now)
end

function Resolver.BlacklistExit(record, x, y, z, now, ttlMs)
    if not record or x == nil or y == nil then return false end
    record.runtime = record.runtime or {}
    local list = record.runtime.egressBlacklist or {}
    now = tonumber(now) or 0
    local untilAt = now + math.max(1000, tonumber(ttlMs) or DOOR_BLACKLIST_MS)
    local ix, iy, iz = math.floor(x), math.floor(y), math.floor(tonumber(z) or 0)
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
    local egress = record and record.runtime and record.runtime.indoorEgress or nil
    if not egress or egress.outX == nil or egress.outY == nil then return false end
    Resolver.BlacklistExit(record, egress.outX, egress.outY, egress.z or 0, now)
    record.runtime.indoorEgress = nil
    return true
end

function Resolver.IsExitBlacklisted(record, x, y, z, now)
    local list = record and record.runtime and record.runtime.egressBlacklist or nil
    if type(list) ~= "table" or #list == 0 then return false end
    now = tonumber(now) or 0
    local ix, iy, iz = math.floor(x), math.floor(y), math.floor(tonumber(z) or 0)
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
