-- Unified ActionPlan TRANSFER provider (PICKUP / STORE / GIVE / DROP).
-- Reuses PNC_WorldLoot_Scanner + PNC_NearbyResourceLocator with PC_RingCache(128)
-- bounds and ConvoRuntimeReset cleanup (ZERO brute-force O(R^2) closure loops).
-- Kahlua2-safe Lua 5.1; <= 285 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlanProviders = PNC.ConvoEngine.ActionPlanProviders or {}

require "PNC/Scavenge/PNC_WorldLoot_Policy"
require "PNC/Scavenge/PNC_WorldLoot_Scanner"

local Compiler = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptCompiler
    or require "PNC/ConvoEngine/BehaviorScriptCompiler"
local Items = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider_Items"
local Transfer = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider_Transfer"

local Provider = PNC.ConvoEngine.ActionPlanProviders.Pickup or {}
PNC.ConvoEngine.ActionPlanProviders.Pickup = Provider

Provider.VERSION = 2
Provider.MAX_ITEMS_PER_STEP = 12
Provider.DEFAULT_AREA_RADIUS = 10
Provider.CLAIM_TTL_MS = 8000
Provider.MAX_FALLBACK_TILES = 36
Provider.ClaimCache = Provider.ClaimCache or RingCache.NewMap(128)
Provider.SpotCache = Provider.SpotCache or RingCache.NewMap(128)
Provider.ClaimedTiles = Provider.ClaimCache.map

local function call(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
end

local function lower(v) return string.lower(tostring(v or "")) end

local function resolvePolicyForLoot(record, context)
    local wl = PNC.WorldLoot
    if not wl then return nil end
    local ownerPlayer = type(context) == "table" and context.player or nil
    if not ownerPlayer then
        local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
        if prox and type(prox.ResolveOwnerPlayer) == "function" then
            ownerPlayer = prox.ResolveOwnerPlayer(record)
        elseif not PC_RuntimeRole.IsServer() and type(getSpecificPlayer) == "function" then
            local ok, p = pcall(getSpecificPlayer, 0)
            if ok and p then ownerPlayer = p end
        end
    end
    if type(wl.ResolveEffectiveOrderPolicy) == "function" then return wl.ResolveEffectiveOrderPolicy(record, ownerPlayer) end
    if type(wl.ResolvePolicy) == "function" then return wl.ResolvePolicy(record, ownerPlayer) end
    return nil
end

local function matchesExcludeFilter(item, excludeFilter)
    if not item or type(excludeFilter) ~= "string" or excludeFilter == "" then return false end
    local ex = lower(excludeFilter)
    local wantsRotten = string.find(ex, "rotten", 1, true) ~= nil
        or string.find(ex, "spoiled", 1, true) ~= nil or string.find(ex, "stale", 1, true) ~= nil
        or string.find(ex, "tainted", 1, true) ~= nil or string.find(ex, "poison", 1, true) ~= nil
    if wantsRotten and (call(item, "isRotten") == true or call(item, "isPoison") == true
        or call(item, "isTaintedWater") == true
        or (call(item, "IsFood") == true and call(item, "isFresh") == false and call(item, "isRotten") ~= false))
    then
        return true
    end
    local name = lower(Items.itemDisplayName(item))
    local cat = lower(Items.itemCategoryName(item))
    local ft = lower(call(item, "getFullType") or call(item, "getType"))
    return string.find(name, ex, 1, true) ~= nil or string.find(cat, ex, 1, true) ~= nil or string.find(ft, ex, 1, true) ~= nil
end

function Provider.ItemMatchesFilter(item, filter, policy, excludeFilter)
    if not item then return false end
    if excludeFilter and matchesExcludeFilter(item, excludeFilter) then return false end
    local wl = PNC.WorldLoot
    return wl ~= nil and type(wl.MatchesFilterOrPolicy) == "function" and wl.MatchesFilterOrPolicy(item, filter, policy) == true
end

local function tileKey(x, y, z) return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z or 0) end

function Provider.ClaimTile(x, y, z, npcId, now)
    if npcId == nil then return end
    local k = tileKey(x, y, z)
    Provider.ClaimCache:Put(k, { npcId = tostring(npcId), expiresAt = (tonumber(now) or 0) + Provider.CLAIM_TTL_MS })
    local wl = PNC.WorldLoot
    if wl and type(wl.ClaimTarget) == "function" then wl.ClaimTarget("tile:" .. k, npcId, now, Provider.CLAIM_TTL_MS) end
end

function Provider.ReleaseClaimsFor(npcId)
    if npcId == nil then return end
    local target, wl, toClear = tostring(npcId), PNC.WorldLoot, {}
    for k, entry in pairs(Provider.ClaimCache.map) do
        if type(entry) == "table" and entry.npcId == target then toClear[#toClear + 1] = k end
    end
    for i = 1, #toClear do
        Provider.ClaimCache:Delete(toClear[i])
        if wl and type(wl.ReleaseClaim) == "function" then wl.ReleaseClaim("tile:" .. toClear[i], target) end
    end
end

function Provider.IsTileClaimedByOther(x, y, z, npcId, now)
    local k = tileKey(x, y, z)
    local wl = PNC.WorldLoot
    if wl and type(wl.IsTargetClaimedByOther) == "function" and wl.IsTargetClaimedByOther("tile:" .. k, npcId, now) then
        return true
    end
    local entry = Provider.ClaimCache:Get(k)
    if type(entry) ~= "table" then return false end
    local t = tonumber(now) or 0
    if t > 0 and t >= (tonumber(entry.expiresAt) or 0) then Provider.ClaimCache:Delete(k); return false end
    return entry.npcId ~= tostring(npcId or "")
end

function Provider.ResetRuntime()
    Provider.ClaimCache:Clear()
    Provider.SpotCache:Clear()
end

local function squareMatchesAreaScope(square, actorSquare, areaScope, cell)
    if type(areaScope) ~= "table" then return true end
    local anchorSq = actorSquare
    if cell and areaScope.roomX ~= nil and areaScope.roomY ~= nil then
        local playerSq = cell:getGridSquare(areaScope.roomX, areaScope.roomY, areaScope.roomZ or 0)
        if playerSq then anchorSq = playerSq end
    end
    if areaScope.kind == "building" then
        local anchorBldg, sqBldg = call(anchorSq, "getBuilding"), call(square, "getBuilding")
        if anchorBldg and sqBldg then return sqBldg == anchorBldg end
        if call(anchorSq, "getRoom") ~= nil then return call(square, "getRoom") ~= nil end
        return true
    end
    if areaScope.kind ~= "room" then return true end
    local sqRoom = call(square, "getRoom")
    if not sqRoom then return false end
    local wantedRoom = lower(areaScope.room)
    if wantedRoom == "room" or areaScope.currentOnly == true then
        local anchorRoom = call(anchorSq, "getRoom")
        if anchorRoom and sqRoom == anchorRoom then return true end
        if wantedRoom == "room" then return false end
    end
    local roomName = lower(call(sqRoom, "getName"))
    return roomName ~= "" and string.find(roomName, wantedRoom, 1, true) ~= nil
end

function Provider.FindNextLootSpot(record, body, step, context)
    context = type(context) == "table" and context or {}
    local cell = context.cell or (type(getCell) == "function" and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end

    local ax = math.floor(tonumber((step.areaScope and step.areaScope.roomX) or call(body, "getX") or record.x) or 0)
    local ay = math.floor(tonumber((step.areaScope and step.areaScope.roomY) or call(body, "getY") or record.y) or 0)
    local az = math.floor(tonumber((step.areaScope and step.areaScope.roomZ) or call(body, "getZ") or record.z) or 0)
    local bx = tonumber(call(body, "getX") or record.x) or ax
    local by = tonumber(call(body, "getY") or record.y) or ay
    local actorSq = cell:getGridSquare(ax, ay, az)
    local radius = math.max(1, math.min(12, tonumber(step.radius) or Provider.DEFAULT_AREA_RADIUS))
    local filter, excludeFilter = step.itemFilter or step.filter or "all", step.excludeFilter
    local policy = resolvePolicyForLoot(record, context)
    local targetText = type(step.target) == "table" and step.target.text or step.source
    local npcId = record and record.id or nil
    local now = tonumber(context.now) or (PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0)

    local wl = PNC.WorldLoot
    if not targetText and wl and type(wl.ScanNearbyTarget) == "function" then
        local found = wl.ScanNearbyTarget(record, now, {
            cell = cell, radius = radius, policy = policy, ownerPlayer = context.player,
            bypassCooldown = true, bypassBudget = true, bypassPlayerBubble = true,
        })
        if type(found) == "table" and found.x ~= nil and found.y ~= nil
            and (not found.item or Provider.ItemMatchesFilter(found.item, filter, policy, excludeFilter))
            and not (npcId and Provider.IsTileClaimedByOther(found.x, found.y, found.z or az, npcId, now))
        then
            local sq = found.square or cell:getGridSquare(found.x, found.y, found.z or az)
            if sq and squareMatchesAreaScope(sq, actorSq, step.areaScope, cell) then
                local dx, dy = (found.x + 0.5) - bx, (found.y + 0.5) - by
                local spot = { x = found.x, y = found.y, z = found.z or az, distSq = dx * dx + dy * dy, sourceKind = found.kind or "container", itemName = found.item and Items.itemDisplayName(found.item) or "supplies" }
                if npcId then Provider.ClaimTile(spot.x, spot.y, spot.z, npcId, now) end
                return spot
            end
        end
    end

    local locator = PNC.NearbyResourceLocator
    if locator and type(locator.FindObject) == "function" then
        local origin = { getX = function() return ax end, getY = function() return ay end, getZ = function() return az end }
        local matchedKind, matchedName = nil, nil
        local cand = locator.FindObject(origin, {
            cell = cell, radius = radius, cacheKey = "pickup:" .. tostring(targetText or filter),
            accept = function(entry)
                if not entry or not entry.square then return false end
                local sx, sy = math.floor(entry.x), math.floor(entry.y)
                if npcId and Provider.IsTileClaimedByOther(sx, sy, az, npcId, now) then return false end
                if not squareMatchesAreaScope(entry.square, actorSq, step.areaScope, cell) then return false end
                local sk, nm = Transfer.InspectSquareForSpot(Provider, entry.square, step, context, policy)
                if sk then matchedKind, matchedName = sk, nm; return true end
                return false
            end,
        })
        if cand and matchedKind then
            local sx, sy = math.floor(cand.x), math.floor(cand.y)
            local spot = { x = sx, y = sy, z = az, distSq = (sx + 0.5 - bx)^2 + (sy + 0.5 - by)^2, sourceKind = matchedKind, itemName = matchedName }
            if npcId then Provider.ClaimTile(sx, sy, az, npcId, now) end
            return spot
        end
    end

    local best = Transfer.SpiralFallbackSpot(Provider, cell, ax, ay, az, bx, by, radius, actorSq, step, context, policy, npcId, now, squareMatchesAreaScope)
    if best and npcId then Provider.ClaimTile(best.x, best.y, best.z, npcId, now) end
    return best
end

function Provider.ExecutePickup(record, body, step, context)
    return Transfer.ExecutePickup(Provider, Compiler, resolvePolicyForLoot, squareMatchesAreaScope, record, body, step, context)
end

function Provider.ExecuteStore(record, body, step, context)
    return Transfer.ExecuteStore(Provider, Compiler, record, body, step, context)
end

function Provider.Resolve(_plan, step, _record)
    return { action = step.action, direction = (step.parameters and step.parameters.direction) or "take" }
end

function Provider.Start(plan, step, record)
    local rt = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService
        and PNC.ConvoEngine.ActionPlanService.GetRuntimeContext(plan and plan.planID) or {}
    local params = type(step.parameters) == "table" and step.parameters or step
    local dir = params.direction or (step.action == "STORE" and "store" or "take")
    local ok, reason, count = (dir == "store")
        and Provider.ExecuteStore(record, rt.body, params, rt)
        or Provider.ExecutePickup(record, rt.body, params, rt)
    if ok then return { complete = true, result = { reason = reason, count = count } } end
    return { softFail = (step.onFailure == "CONTINUE"), failed = (step.onFailure ~= "CONTINUE"), reason = reason }
end

function Provider.Tick(plan, step, record) return Provider.Start(plan, step, record) end

do
    local okR, resetMod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    if okR and type(resetMod) == "table" and type(resetMod.Register) == "function" then
        resetMod.Register("ph.action_plan_pickup_provider", Provider.ResetRuntime)
    end
end

local Service = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
if Service and type(Service.RegisterProvider) == "function" then
    Service.RegisterProvider("TRANSFER", Provider)
    Service.RegisterProvider("PICKUP", Provider)
    Service.RegisterProvider("STORE", Provider)
end

return Provider
