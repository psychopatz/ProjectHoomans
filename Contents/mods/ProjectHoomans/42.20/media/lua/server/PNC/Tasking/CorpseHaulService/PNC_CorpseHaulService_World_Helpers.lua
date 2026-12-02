if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CorpseHaulService = PNC.CorpseHaulService or {}
PNC.CorpseHaulService.Internal = PNC.CorpseHaulService.Internal or {}

local Service = PNC.CorpseHaulService
local Internal = Service.Internal
local Core = PNC.Core
local Lifecycle = PNC.BodyLifecycle

local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local WorkRepository = PNC.WorkRepository

local function compareNumbersAsc(left, right)
    return left < right
end

local function pointKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
end

local function squareAt(x, y, z)
    local cell = getCell and getCell() or nil
    if not cell or not cell.getGridSquare then return nil end
    return cell:getGridSquare(math.floor(tonumber(x) or 0),
        math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0))
end

local function squareState(x, y, z)
    local square = squareAt(x, y, z)
    local pathService = PNC.PathService
    if not square then return "unloaded" end
    if pathService and pathService.IsSquareWalkable then
        local walkable = pathService.IsSquareWalkable(x, y, z)
        return walkable == true and "walkable" or "blocked"
    end
    if square.isSolid and square:isSolid() == true then return "blocked" end
    if square.isSolidTrans and square:isSolidTrans() == true then return "blocked" end
    if square.isFree then return square:isFree(false) and "walkable" or "blocked" end
    return "walkable"
end

local function numericKeys(source)
    local keys = {}
    for key, _ in pairs(type(source) == "table" and source or {}) do
        local value = tonumber(key)
        if value then keys[#keys + 1] = value end
    end
    PCUtil.sort(keys, compareNumbersAsc)
    return keys
end

local function regionRows(level)
    return type(level) == "table" and (level.rows or level) or nil
end

local function forEachRegionTile(region, callback)
    if type(region) ~= "table" or type(callback) ~= "function" then return end
    local levels = region.levels or {}
    for _, z in ipairs(numericKeys(levels)) do
        local rows = regionRows(levels[z]) or {}
        for _, y in ipairs(numericKeys(rows)) do
            local spans = rows[y] or {}
            for index = 1, #spans, 2 do
                local first, last = tonumber(spans[index]),
                    tonumber(spans[index + 1])
                if first and last and first <= last then
                    for x = first, last do callback(x, y, z) end
                end
            end
        end
    end
end

local function terminalWorkOrder(order)
    local status = order and tostring(order.status or "") or ""
    return status == "CANCELLED" or status == "COMPLETED"
        or status == "FAILED"
end

local function workOrderForToken(token, baseId)
    if not WorkRepository or not WorkRepository.Load then return nil end
    WorkRepository.Load()
    for _, order in pairs(WorkRepository.State.byId or {}) do
        local payload = order and order.payload or nil
        if order and order.operation == "CORPSE_HAUL"
            and not terminalWorkOrder(order)
            and (baseId == nil or tostring(order.baseId or "")
                == tostring(baseId or ""))
            and tostring(payload and payload.haulToken or "")
                == tostring(token or "")
        then
            return order
        end
    end
    return nil
end

local function dropReserved(x, y, z)
    local key = pointKey(x, y, z)
    if Service.Runtime.byDrop[key] then return true end
    if not WorkRepository or not WorkRepository.Load then return false end
    WorkRepository.Load()
    for _, order in pairs(WorkRepository.State.byId or {}) do
        local payload = order and order.payload or nil
        if order and order.operation == "CORPSE_HAUL"
            and not terminalWorkOrder(order)
            and tonumber(payload and payload.dropX) == tonumber(x)
            and tonumber(payload and payload.dropY) == tonumber(y)
            and tonumber(payload and payload.dropZ) == tonumber(z)
        then
            return true
        end
    end
    return false
end

local function pendingCorpseOrderCount(baseId)
    local count = 0
    if not WorkRepository or not WorkRepository.Load then return count end
    WorkRepository.Load()
    for _, order in pairs(WorkRepository.State.byId or {}) do
        if order and order.operation == "CORPSE_HAUL"
            and not terminalWorkOrder(order)
            and tostring(order.status or "") ~= "WORLD_EFFECT_PENDING"
            and tostring(order.baseId or "") == tostring(baseId or "")
        then
            count = count + 1
        end
    end
    return count
end

local function transmit(object)
    if object and object.transmitModData then object:transmitModData() end
end

local function clearCorpseHaulToken(corpse, expectedToken)
    local data = corpse and corpse.getModData and corpse:getModData() or nil
    local token = data and data.PNC_CorpseHaulToken or nil
    if not data or token == nil or tostring(token) == "" then return false end
    if expectedToken ~= nil
        and tostring(token) ~= tostring(expectedToken)
    then return false end
    data.PNC_CorpseHaulToken = nil
    return true
end


local function hasCorpse(square)
    local result = false
    if not square or not Lifecycle or not Lifecycle.Corpses
        or not Lifecycle.Corpses.ForEach
    then return false end
    Lifecycle.Corpses.ForEach(square, function() result = true end)
    return result
end

-- The zone editor needs to distinguish configured geometry from the drop
-- points that the dispatcher can actually use. Keep this scan on the server
-- and use the same walkability/corpse/reservation rules as findDropPoint so
-- the UI cannot promise a slot that dispatch will reject.
function Service.GetDestinationTileStats(baseOrId)
    local base = type(baseOrId) == "table" and baseOrId
        or PNC.BaseService and PNC.BaseService.Get
            and PNC.BaseService.Get(baseOrId) or nil
    local configuration = Internal.configurationFor(base)
    local baseId = tostring(base and base.id or "")
    local now = Core and Core.Now and Core.Now() or 0
    Service.Runtime = Service.Runtime or {}
    Service.Runtime.destinationStatsByBase =
        Service.Runtime.destinationStatsByBase or {}
    local cached = Service.Runtime.destinationStatsByBase[baseId]
    local region = configuration and configuration.destinationRegion or nil
    local stats
    if not region then return nil end
    if cached and cached.revision == configuration.revision
        and now < cached.updatedAt + Service.CORPSE_COUNT_CACHE_MS
    then
        return cached
    end
    stats = {
        revision = configuration.revision,
        total = 0,
        free = 0,
        occupied = 0,
        blocked = 0,
        reserved = 0,
        unloaded = 0,
        updatedAt = now,
    }
    Internal.forEachRegionTile(region, function(x, y, z)
        local square = Internal.squareAt(x, y, z)
        stats.total = stats.total + 1
        if not square then
            stats.unloaded = stats.unloaded + 1
            return
        end
        if squareState(x, y, z) ~= "walkable" then
            stats.blocked = stats.blocked + 1
        elseif hasCorpse(square) then
            stats.occupied = stats.occupied + 1
        elseif dropReserved(x, y, z) then
            stats.reserved = stats.reserved + 1
        else
            stats.free = stats.free + 1
        end
    end)
    Service.Runtime.destinationStatsByBase[baseId] = stats
    return stats
end


Internal.pointKey = pointKey
Internal.squareAt = squareAt
Internal.squareState = squareState
Internal.forEachRegionTile = forEachRegionTile
Internal.terminalWorkOrder = terminalWorkOrder
Internal.workOrderForToken = workOrderForToken
Internal.dropReserved = dropReserved
Internal.pendingCorpseOrderCount = pendingCorpseOrderCount
Internal.transmit = transmit
Internal.clearCorpseHaulToken = clearCorpseHaulToken
Internal.hasCorpse = hasCorpse

return Service
