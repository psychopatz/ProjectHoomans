-- Unified ActionPlan provider for PICKUP (ground items, room containers, or
-- named container) and STORE (deposit into container).
-- Strictly enforces colonist-only server authority via BehaviorScriptCompiler.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlanProviders = PNC.ConvoEngine.ActionPlanProviders or {}

require "PNC/Scavenge/PNC_WorldLoot_Policy"
require "PNC/Scavenge/PNC_WorldLoot_Scanner"

local Compiler = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptCompiler
    or require "PNC/ConvoEngine/BehaviorScriptCompiler"
local ContainerSync = require "PsychopatzCore/Inventory/PsychopatzContainerSync"

local Provider = PNC.ConvoEngine.ActionPlanProviders.Pickup or {}
PNC.ConvoEngine.ActionPlanProviders.Pickup = Provider

Provider.VERSION = 1
Provider.MAX_ITEMS_PER_STEP = 12
Provider.DEFAULT_AREA_RADIUS = 10

local function call(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
end

local function lower(v)
    return string.lower(tostring(v or ""))
end

local function listSize(list)
    local sz = call(list, "size")
    if sz ~= nil then return math.max(0, math.floor(tonumber(sz) or 0)) end
    return type(list) == "table" and #list or 0
end

local function listItem(list, idx)
    local it = call(list, "get", idx)
    if it ~= nil then return it end
    return type(list) == "table" and list[idx + 1] or nil
end

local function resolvePolicyForLoot(record, context)
    local wl = PNC.WorldLoot
    if not wl then return nil end
    local ownerPlayer = type(context) == "table" and context.player or nil
    if not ownerPlayer then
        local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
        if prox and type(prox.ResolveOwnerPlayer) == "function" then
            ownerPlayer = prox.ResolveOwnerPlayer(record)
        elseif not PC_RuntimeRole.IsServer()
            and type(getSpecificPlayer) == "function"
        then
            local ok, p = pcall(getSpecificPlayer, 0)
            if ok and p then ownerPlayer = p end
        end
    end
    if type(wl.ResolveEffectiveOrderPolicy) == "function" then
        return wl.ResolveEffectiveOrderPolicy(record, ownerPlayer)
    end
    if type(wl.ResolvePolicy) == "function" then
        return wl.ResolvePolicy(record, ownerPlayer)
    end
    return nil
end

-- Single unified filter/policy gate shared with opportunistic scavenging and
-- 'Tell squad to loot' via PNC.WorldLoot.MatchesFilterOrPolicy.
function Provider.ItemMatchesFilter(item, filter, policy)
    if not item then return false end
    local wl = PNC.WorldLoot
    if wl and type(wl.MatchesFilterOrPolicy) == "function" then
        return wl.MatchesFilterOrPolicy(item, filter, policy) == true
    end
    return false
end

-- Ephemeral per-boot tile claims so multiple colonists fanning out across a
-- room/building naturally pick distinct containers/spots without colliding.
Provider.ClaimedTiles = Provider.ClaimedTiles or {}
Provider.CLAIM_TTL_MS = 8000

local function tileKey(x, y, z)
    return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z or 0)
end

function Provider.ClaimTile(x, y, z, npcId, now)
    if npcId == nil then return end
    local k = tileKey(x, y, z)
    Provider.ClaimedTiles[k] = {
        npcId = tostring(npcId),
        expiresAt = (tonumber(now) or 0) + Provider.CLAIM_TTL_MS,
    }
    local wl = PNC.WorldLoot
    if wl and type(wl.ClaimTarget) == "function" then
        wl.ClaimTarget("tile:" .. k, npcId, now, Provider.CLAIM_TTL_MS)
    end
end

function Provider.ReleaseClaimsFor(npcId)
    if npcId == nil then return end
    local target = tostring(npcId)
    local wl = PNC.WorldLoot
    local toClear = {}
    for k, entry in pairs(Provider.ClaimedTiles) do
        if type(entry) == "table" and entry.npcId == target then
            toClear[#toClear + 1] = k
        end
    end
    for i = 1, #toClear do
        Provider.ClaimedTiles[toClear[i]] = nil
        if wl and type(wl.ReleaseClaim) == "function" then
            wl.ReleaseClaim("tile:" .. toClear[i], target)
        end
    end
end

function Provider.IsTileClaimedByOther(x, y, z, npcId, now)
    local k = tileKey(x, y, z)
    local wl = PNC.WorldLoot
    if wl and type(wl.IsTargetClaimedByOther) == "function"
        and wl.IsTargetClaimedByOther("tile:" .. k, npcId, now)
    then
        return true
    end
    local entry = Provider.ClaimedTiles[k]
    if type(entry) ~= "table" then return false end
    local t = tonumber(now) or 0
    if t > 0 and t >= (tonumber(entry.expiresAt) or 0) then
        Provider.ClaimedTiles[k] = nil
        return false
    end
    return entry.npcId ~= tostring(npcId or "")
end

local function squareMatchesAreaScope(square, actorSquare, areaScope, cell)
    if type(areaScope) ~= "table" then return true end
    local anchorSq = actorSquare
    if cell and areaScope.roomX ~= nil and areaScope.roomY ~= nil then
        local playerSq = cell:getGridSquare(areaScope.roomX, areaScope.roomY, areaScope.roomZ or 0)
        if playerSq then anchorSq = playerSq end
    end
    if areaScope.kind == "building" then
        local anchorBldg = call(anchorSq, "getBuilding")
        local sqBldg = call(square, "getBuilding")
        if anchorBldg and sqBldg then
            return sqBldg == anchorBldg
        end
        -- Fallback if mock/outdoor square has no getBuilding(): match any indoor room
        -- when anchor is indoors, or any square when outdoors.
        if call(anchorSq, "getRoom") ~= nil then
            return call(square, "getRoom") ~= nil
        end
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

local Items = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider_Items"
local forEachObjectContainer = Items.forEachObjectContainer
local addItemToNPC = Items.addItemToNPC
local canCarryMore = Items.canCarryMore
local itemDisplayName = Items.itemDisplayName
local itemCategoryName = Items.itemCategoryName
local containerMatchesTarget = Items.containerMatchesTarget

local function takeFromContainer(record, body, container, filter, remaining, pickedNames, pickedDetails, policy)
    return Items.takeFromContainer(Provider, record, body, container, filter, remaining, pickedNames, pickedDetails, policy)
end

local function containerFindMatchingItem(container, filter, policy)
    return Items.containerFindMatchingItem(Provider, container, filter, policy)
end

-- Finds the closest tile in `areaScope` that contains at least one matching
-- ground item, container item, or corpse item so the NPC physically walks to
-- each loot spot instead of teleport-vacuuming across the room.
function Provider.FindNextLootSpot(record, body, step, context)
    context = type(context) == "table" and context or {}
    local cell = context.cell or (type(getCell) == "function" and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end

    local ax = math.floor(tonumber(
        (step.areaScope and step.areaScope.roomX) or call(body, "getX") or record.x) or 0)
    local ay = math.floor(tonumber(
        (step.areaScope and step.areaScope.roomY) or call(body, "getY") or record.y) or 0)
    local az = math.floor(tonumber(
        (step.areaScope and step.areaScope.roomZ) or call(body, "getZ") or record.z) or 0)
    local bx = tonumber(call(body, "getX") or record.x) or ax
    local by = tonumber(call(body, "getY") or record.y) or ay
    local actorSq = cell:getGridSquare(ax, ay, az)
    local radius = math.max(1, math.min(16, tonumber(step.radius) or Provider.DEFAULT_AREA_RADIUS))
    local includeGround = step.includeGround ~= false
    local includeContainers = step.includeContainers == true
    local filter = step.filter or "all"
    local policy = resolvePolicyForLoot(record, context)
    local targetText = type(step.target) == "table" and step.target.text or nil
    local wantCorpse = targetText == "corpse" or targetText == "body"
    local npcId = record and record.id or nil
    local now = tonumber(context.now) or (PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0)

    local best = nil
    for dx = -radius, radius do
        for dy = -radius, radius do
            if (dx * dx + dy * dy) <= (radius * radius) then
                local sx, sy = ax + dx, ay + dy
                if not (npcId and Provider.IsTileClaimedByOther(sx, sy, az, npcId, now)) then
                    local sq = cell:getGridSquare(sx, sy, az)
                    if sq and squareMatchesAreaScope(sq, actorSq, step.areaScope, cell) then
                        local sourceKind = nil
                        local matchedItemName = nil
                        if includeGround and not targetText then
                            local wObjs = call(sq, "getWorldObjects")
                            for idx = 0, listSize(wObjs) - 1 do
                                local invItem = call(listItem(wObjs, idx), "getItem")
                                if invItem and Provider.ItemMatchesFilter(invItem, filter, policy) then
                                    sourceKind = "ground"
                                    matchedItemName = itemDisplayName(invItem)
                                    break
                                end
                            end
                        end
                        if not sourceKind and includeContainers and not wantCorpse then
                            local objs = call(sq, "getObjects")
                            for idx = 0, listSize(objs) - 1 do
                                local obj = listItem(objs, idx)
                                forEachObjectContainer(obj, context.player, function(c)
                                    if containerMatchesTarget(obj, c, targetText) then
                                        local foundItem = containerFindMatchingItem(c, filter, policy)
                                        if foundItem then
                                            sourceKind = "container"
                                            matchedItemName = itemDisplayName(foundItem)
                                            return true
                                        end
                                    end
                                    return false
                                end)
                                if sourceKind then break end
                            end
                        end
                        if not sourceKind and includeContainers and (not targetText or wantCorpse) then
                            local bodies = call(sq, "getDeadBodys")
                            for idx = 0, listSize(bodies) - 1 do
                                local c = call(listItem(bodies, idx), "getContainer")
                                if c then
                                    local foundItem = containerFindMatchingItem(c, filter, policy)
                                    if foundItem then
                                        sourceKind = "corpse"
                                        matchedItemName = itemDisplayName(foundItem)
                                        break
                                    end
                                end
                            end
                        end
                        if sourceKind then
                            local distSq = (sx + 0.5 - bx) * (sx + 0.5 - bx) + (sy + 0.5 - by) * (sy + 0.5 - by)
                            if not best or distSq < best.distSq then
                                best = {
                                    x = sx,
                                    y = sy,
                                    z = az,
                                    distSq = distSq,
                                    sourceKind = sourceKind,
                                    itemName = matchedItemName,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    if best and npcId then
        Provider.ClaimTile(best.x, best.y, best.z, npcId, now)
    end
    return best
end

-- Unified PICKUP primitive:
-- - If `context.container` is provided (targeted container like "pantry"), takes from it.
-- - Otherwise scans the area / room for matching ground items (and room containers when enabled).
function Provider.ExecutePickup(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0, {} end

    local maxCount = tonumber(context.maxCount)
        or ((step.quantity == "one") and 1 or Provider.MAX_ITEMS_PER_STEP)
    local filter = step.filter or "all"
    local policy = resolvePolicyForLoot(record, context)
    local pickedNames = {}
    local pickedDetails = {}

    if context.container then
        local container = call(context.container, "getContainer") or context.container
        local taken, full = takeFromContainer(record, body, container, filter, maxCount, pickedNames, pickedDetails, policy)
        if full then return taken > 0, "pack_full", taken, pickedNames, pickedDetails end
        if taken == 0 then return false, "no_matching_items", 0, pickedNames, pickedDetails end
        return true, "picked_up", taken, pickedNames, pickedDetails
    end

    local cell = context.cell or (type(getCell) == "function" and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return false, "world_cell_unavailable", 0, pickedNames, pickedDetails
    end
    local ax = math.floor(tonumber(
        context.originX or (step.areaScope and step.areaScope.roomX) or call(body, "getX") or record.x) or 0)
    local ay = math.floor(tonumber(
        context.originY or (step.areaScope and step.areaScope.roomY) or call(body, "getY") or record.y) or 0)
    local az = math.floor(tonumber(
        context.originZ or (step.areaScope and step.areaScope.roomZ) or call(body, "getZ") or record.z) or 0)
    local actorSq = cell:getGridSquare(ax, ay, az)
    local radius = math.max(0, math.min(16, tonumber(context.radius) or tonumber(step.radius) or Provider.DEFAULT_AREA_RADIUS))
    local includeGround = step.includeGround ~= false
    local includeContainers = step.includeContainers == true
    local targetText = type(step.target) == "table" and step.target.text or nil
    local wantCorpse = targetText == "corpse" or targetText == "body"
    local picked = 0

    for dx = -radius, radius do
        for dy = -radius, radius do
            if picked >= maxCount then break end
            if (dx * dx + dy * dy) <= (radius * radius) then
                local sq = cell:getGridSquare(ax + dx, ay + dy, az)
                if sq and squareMatchesAreaScope(sq, actorSq, step.areaScope, cell) then
                    if includeGround and not targetText then
                        local wObjs = call(sq, "getWorldObjects")
                        for idx = listSize(wObjs) - 1, 0, -1 do
                            if picked >= maxCount then break end
                            if not canCarryMore(record, body) then
                                return picked > 0, "pack_full", picked, pickedNames
                            end
                            local wObj = listItem(wObjs, idx)
                            local invItem = call(wObj, "getItem")
                            if invItem and Provider.ItemMatchesFilter(invItem, filter, policy) then
                                local name = itemDisplayName(invItem)
                                local cat = itemCategoryName(invItem)
                                if addItemToNPC(record, body, invItem) then
                                    call(sq, "removeWorldObject", wObj)
                                    picked = picked + 1
                                    pickedNames[#pickedNames + 1] = name
                                    pickedDetails[#pickedDetails + 1] = { name = name, category = cat }
                                end
                            end
                        end
                    end
                    if includeContainers and not wantCorpse and picked < maxCount then
                        local objs = call(sq, "getObjects")
                        local hitFull = false
                        for idx = 0, listSize(objs) - 1 do
                            if picked >= maxCount or hitFull then break end
                            local obj = listItem(objs, idx)
                            forEachObjectContainer(obj, context.player, function(c)
                                if picked >= maxCount then return true end
                                if containerMatchesTarget(obj, c, targetText) then
                                    local taken, full = takeFromContainer(record, body, c, filter, maxCount - picked, pickedNames, pickedDetails, policy)
                                    picked = picked + taken
                                    if full then
                                        hitFull = true
                                        return true
                                    end
                                end
                                return false
                            end)
                        end
                        if hitFull then return picked > 0, "pack_full", picked, pickedNames, pickedDetails end
                    end
                    if includeContainers and (not targetText or wantCorpse) and picked < maxCount then
                        local bodies = call(sq, "getDeadBodys")
                        for idx = 0, listSize(bodies) - 1 do
                            if picked >= maxCount then break end
                            local c = call(listItem(bodies, idx), "getContainer")
                            if c then
                                local taken, full = takeFromContainer(record, body, c, filter, maxCount - picked, pickedNames, pickedDetails, policy)
                                picked = picked + taken
                                if full then return picked > 0, "pack_full", picked, pickedNames, pickedDetails end
                            end
                        end
                    end
                end
            end
        end
        if picked >= maxCount then break end
    end

    if picked == 0 then return false, "no_matching_items", 0, pickedNames, pickedDetails end
    return true, "picked_up", picked, pickedNames, pickedDetails
end

local function removeStoredItemFromCompactInventory(record, item)
    local invSvc = PNC and PNC.Inventory or nil
    if not record or not invSvc or not invSvc.EnsureRecordInventory then
        return
    end
    local fullType = call(item, "getFullType") or call(item, "getType")
    if not fullType then return end
    local inv = invSvc.EnsureRecordInventory(record, {
        reconcileWaterContainer = false,
    })
    if not inv or type(inv.items) ~= "table" then return end
    for itemID, entry in pairs(inv.items) do
        if type(entry) == "table" and tostring(entry.type or "") == tostring(fullType)
            and entry.equipSlot == nil and entry.wornSlot == nil
            and entry.attachedSlot == nil
        then
            local stack = math.max(1, math.floor(tonumber(entry.stack) or 1))
            if stack <= 1 then
                if invSvc.RemoveItems then
                    invSvc.RemoveItems(record, { itemID }, "semantic_store")
                end
            elseif invSvc.ApplyDelta then
                invSvc.ApplyDelta(record, {{
                    op = "update", itemID = itemID, stack = stack - 1,
                }}, "semantic_store")
            end
            return
        end
    end
end

-- Unified STORE primitive: deposits matching items from NPC inventory into container.
function Provider.ExecuteStore(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0 end

    local container = call(context.container, "getContainer") or context.container
    local bodyInv = call(body, "getInventory")
    local items = call(bodyInv, "getItems")
    if not container or not items then return false, "inventory_or_container_unavailable", 0 end

    local maxCount = (step.quantity == "one") and 1 or Provider.MAX_ITEMS_PER_STEP
    local filter = step.filter or "all"
    local stored = 0

    for idx = listSize(items) - 1, 0, -1 do
        if stored >= maxCount then break end
        local item = listItem(items, idx)
        if item and Provider.ItemMatchesFilter(item, filter) then
            local okAdd = pcall(container.AddItem, container, item)
            if okAdd then
                call(bodyInv, "Remove", item)
                removeStoredItemFromCompactInventory(record, item)
                stored = stored + 1
            end
        end
    end

    if stored == 0 then return false, "no_matching_items_to_store", 0 end
    return true, "stored", stored
end

local Service = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
if Service and type(Service.RegisterProvider) == "function" then
    Service.RegisterProvider("PICKUP", Provider)
    Service.RegisterProvider("STORE", Provider)
end

return Provider
