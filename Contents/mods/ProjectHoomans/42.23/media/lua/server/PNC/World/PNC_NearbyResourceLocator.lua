-- Stable loaded-world resource discovery entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PNC = PNC or {}
PNC.NearbyResourceLocator = PNC.NearbyResourceLocator or {}
PNC.NearbyResourceLocator.Internal =
    PNC.NearbyResourceLocator.Internal or {}

local Locator = PNC.NearbyResourceLocator
Locator.MAX_CACHE_ENTRIES = 128
Locator.CacheRing = Locator.CacheRing or RingCache.NewMap(Locator.MAX_CACHE_ENTRIES)
Locator.Cache = Locator.CacheRing.map
Locator.DEFAULT_RADIUS = 12
Locator.DEFAULT_CACHE_MS = 500

-- [folded from PNC_NearbyResourceLocator_Core.lua]
do
local Locator = PNC.NearbyResourceLocator
local H = Locator.Internal

function H.ListSize(list)
    return list and list.size and list:size() or 0
end

function H.ListItem(list, index)
    return list and list.get and list:get(index) or nil
end

function H.Call(object, method, ...)
    local fn = object and object[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, object, ...)
    return ok and value or nil
end

function H.NowMs()
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    local gameTime = getGameTime and getGameTime() or nil
    local hours = gameTime and H.Call(gameTime, "getWorldAgeHours") or 0
    return (tonumber(hours) or 0) * 3600000
end

function H.KeyFor(item, x, y, z, ordinal)
    local fullType = H.Call(item, "getFullType") or "item"
    local id = H.Call(item, "getID")
    return tostring(fullType) .. "@" .. tostring(x) .. ":"
        .. tostring(y) .. ":" .. tostring(z) .. "#"
        .. tostring(id or ordinal or 0)
end

function H.ObjectKeyFor(object, x, y, z, ordinal)
    local sprite = H.Call(H.Call(object, "getSprite"), "getName")
    local id = H.Call(object, "getID")
    return tostring(sprite or "object") .. "@" .. tostring(x) .. ":"
        .. tostring(y) .. ":" .. tostring(z) .. "#"
        .. tostring(id or ordinal or 0)
end

function H.Position(square)
    local x = H.Call(square, "getX")
    local y = H.Call(square, "getY")
    local z = H.Call(square, "getZ")
    if x == nil or y == nil then return nil end
    return (tonumber(x) or 0) + 0.5, (tonumber(y) or 0) + 0.5,
        tonumber(z) or 0
end

function H.CacheKey(originX, originY, originZ, options)
    local root = tostring(options.cacheKey or "")
    if root == "" then return nil end
    return root .. "|" .. tostring(math.floor(originX)) .. ":"
        .. tostring(math.floor(originY)) .. ":" .. tostring(originZ)
end

function H.ValidCached(cached, accept)
    if not cached then return false end
    if cached.value == nil then return cached.negative == true end
    return not accept or accept(cached.value)
end

function H.CacheGet(key)
    if not key then return nil end
    return Locator.CacheRing:Get(key)
end

function H.CachePut(key, entry)
    if not key then return end
    Locator.CacheRing:Put(key, entry)
end

function Locator.Invalidate(cacheKeyValue)
    local prefix = tostring(cacheKeyValue or "")
    if prefix == "" then
        Locator.CacheRing:Clear()
    else
        local toDelete = {}
        for key in pairs(Locator.CacheRing.map) do
            if string.sub(key, 1, #prefix) == prefix then
                toDelete[#toDelete + 1] = key
            end
        end
        for i = 1, #toDelete do
            Locator.CacheRing:Delete(toDelete[i])
        end
    end
    local context = PNC and PNC.WorldItemContext
    if context and context.InvalidateCache then
        context.InvalidateCache()
    end
end

do
    local okR, resetMod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    if okR and type(resetMod) == "table" and type(resetMod.Register) == "function" then
        resetMod.Register("ph.nearby_resource_locator", function()
            Locator.Invalidate()
            local wl = PNC and PNC.WorldLoot or nil
            if wl and type(wl.ResetScannerRuntime) == "function" then
                wl.ResetScannerRuntime()
            end
        end)
    end
end

Locator.KeyFor = H.KeyFor
Locator.ObjectKeyFor = H.ObjectKeyFor
end
require "PNC/World/NearbyResourceLocator/PNC_NearbyResourceLocator_Items"
require "PNC/World/NearbyResourceLocator/PNC_NearbyResourceLocator_Objects"

return Locator
