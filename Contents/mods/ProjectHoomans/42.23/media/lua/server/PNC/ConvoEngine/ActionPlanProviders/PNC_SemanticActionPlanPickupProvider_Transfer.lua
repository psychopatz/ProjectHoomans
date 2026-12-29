-- Bounded TRANSFER (ExecutePickup, ExecuteStore, fallback spiral spot scan) helpers.
-- Zero per-object closures; Kahlua2-safe Lua 5.1; <= 280 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Items = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider_Items"

local Transfer = {}

local function call(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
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

local function collectObjectContainers(obj, player, out)
    if not obj then return end
    local cCount = tonumber(call(obj, "getContainerCount")) or 0
    if cCount > 0 and type(obj.getContainerByIndex) == "function" then
        for ci = 0, cCount - 1 do
            local c = call(obj, "getContainerByIndex", ci)
            if c then
                if call(c, "isExplored") == false and ItemPicker and type(ItemPicker.fillContainer) == "function" then
                    pcall(ItemPicker.fillContainer, c, player); call(c, "setExplored", true)
                end
                out[#out + 1] = c
            end
        end
        return
    end
    local c = call(obj, "getContainer")
    if c then
        if call(c, "isExplored") == false and ItemPicker and type(ItemPicker.fillContainer) == "function" then
            pcall(ItemPicker.fillContainer, c, player); call(c, "setExplored", true)
        end
        out[#out + 1] = c
    end
end
Transfer.CollectObjectContainers = collectObjectContainers

function Transfer.InspectSquareForSpot(Provider, sq, step, context, policy)
    local includeGround = step.includeGround ~= false
    local includeContainers = step.includeContainers == true
    local filter = step.itemFilter or step.filter or "all"
    local excludeFilter = step.excludeFilter
    local targetText = type(step.target) == "table" and step.target.text or step.source
    local wantCorpse = targetText == "corpse" or targetText == "body"

    if includeGround and not targetText then
        local wObjs = call(sq, "getWorldObjects")
        for idx = 0, listSize(wObjs) - 1 do
            local invItem = call(listItem(wObjs, idx), "getItem")
            if invItem and Provider.ItemMatchesFilter(invItem, filter, policy, excludeFilter) then
                return "ground", Items.itemDisplayName(invItem)
            end
        end
    end
    if includeContainers and not wantCorpse then
        local objs = call(sq, "getObjects")
        local containers = {}
        for idx = 0, listSize(objs) - 1 do
            local obj = listItem(objs, idx)
            for k = #containers, 1, -1 do containers[k] = nil end
            collectObjectContainers(obj, context.player, containers)
            for ci = 1, #containers do
                local c = containers[ci]
                if Items.containerMatchesTarget(obj, c, targetText) then
                    local found = Items.containerFindMatchingItem(Provider, c, filter, policy, excludeFilter)
                    if found then return "container", Items.itemDisplayName(found) end
                end
            end
        end
    end
    if includeContainers and (not targetText or wantCorpse) then
        local bodies = call(sq, "getDeadBodys")
        for idx = 0, listSize(bodies) - 1 do
            local c = call(listItem(bodies, idx), "getContainer")
            if c then
                local found = Items.containerFindMatchingItem(Provider, c, filter, policy, excludeFilter)
                if found then return "corpse", Items.itemDisplayName(found) end
            end
        end
    end
    return nil, nil
end

function Transfer.SpiralFallbackSpot(Provider, cell, ax, ay, az, bx, by, radius, actorSq, step, context, policy, npcId, now, squareMatchesScope)
    local checked, best = 0, nil
    local cap = Provider.MAX_FALLBACK_TILES or 36
    for r = 0, radius do
        for dx = -r, r do
            for dy = -r, r do
                if math.max(math.abs(dx), math.abs(dy)) == r then
                    checked = checked + 1
                    if checked > cap then break end
                    local sx, sy = ax + dx, ay + dy
                    if not (npcId and Provider.IsTileClaimedByOther(sx, sy, az, npcId, now)) then
                        local sq = cell:getGridSquare(sx, sy, az)
                        if sq and squareMatchesScope(sq, actorSq, step.areaScope, cell) then
                            local sk, nm = Transfer.InspectSquareForSpot(Provider, sq, step, context, policy)
                            if sk then
                                local dSq = (sx + 0.5 - bx)^2 + (sy + 0.5 - by)^2
                                if not best or dSq < best.distSq then
                                    best = { x = sx, y = sy, z = az, distSq = dSq, sourceKind = sk, itemName = nm }
                                end
                            end
                        end
                    end
                end
            end
            if checked > cap then break end
        end
        if best or checked > cap then break end
    end
    return best
end

local function pickupFromSquare(Provider, record, body, sq, step, context, policy, maxCount, picked, pickedNames, pickedDetails)
    local includeGround = step.includeGround ~= false
    local includeContainers = step.includeContainers == true
    local filter = step.itemFilter or step.filter or "all"
    local excludeFilter = step.excludeFilter
    local targetText = type(step.target) == "table" and step.target.text or step.source
    local wantCorpse = targetText == "corpse" or targetText == "body"

    if includeGround and not targetText and picked < maxCount then
        local wObjs = call(sq, "getWorldObjects")
        for idx = listSize(wObjs) - 1, 0, -1 do
            if picked >= maxCount then break end
            if not Items.canCarryMore(record, body) then return picked, true end
            local wObj = listItem(wObjs, idx)
            local invItem = call(wObj, "getItem")
            if invItem and Provider.ItemMatchesFilter(invItem, filter, policy, excludeFilter) then
                local name, cat = Items.itemDisplayName(invItem), Items.itemCategoryName(invItem)
                if Items.addItemToNPC(record, body, invItem) then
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
        local containers = {}
        for idx = 0, listSize(objs) - 1 do
            if picked >= maxCount then break end
            local obj = listItem(objs, idx)
            for k = #containers, 1, -1 do containers[k] = nil end
            collectObjectContainers(obj, context.player, containers)
            for ci = 1, #containers do
                if picked >= maxCount then break end
                local c = containers[ci]
                if Items.containerMatchesTarget(obj, c, targetText) then
                    local taken, full = Items.takeFromContainer(Provider, record, body, c, filter, maxCount - picked, pickedNames, pickedDetails, policy, excludeFilter)
                    picked = picked + taken
                    if full then return picked, true end
                end
            end
        end
    end
    if includeContainers and (not targetText or wantCorpse) and picked < maxCount then
        local bodies = call(sq, "getDeadBodys")
        for idx = 0, listSize(bodies) - 1 do
            if picked >= maxCount then break end
            local c = call(listItem(bodies, idx), "getContainer")
            if c then
                local taken, full = Items.takeFromContainer(Provider, record, body, c, filter, maxCount - picked, pickedNames, pickedDetails, policy, excludeFilter)
                picked = picked + taken
                if full then return picked, true end
            end
        end
    end
    return picked, false
end

function Transfer.ExecutePickup(Provider, Compiler, resolvePolicy, squareMatchesScope, record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0, {} end

    local maxCount = tonumber(context.maxCount) or (type(step.quantity) == "number" and step.quantity)
        or ((step.quantity == "one") and 1 or Provider.MAX_ITEMS_PER_STEP)
    local filter, excludeFilter = step.itemFilter or step.filter or "all", step.excludeFilter
    local policy = resolvePolicy(record, context)
    local pickedNames, pickedDetails = {}, {}

    if context.container then
        local container = call(context.container, "getContainer") or context.container
        local taken, full = Items.takeFromContainer(Provider, record, body, container, filter, maxCount, pickedNames, pickedDetails, policy, excludeFilter)
        if full then return taken > 0, "pack_full", taken, pickedNames, pickedDetails end
        if taken == 0 then return false, "no_matching_items", 0, pickedNames, pickedDetails end
        return true, "picked_up", taken, pickedNames, pickedDetails
    end

    local cell = context.cell or (type(getCell) == "function" and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return false, "world_cell_unavailable", 0, pickedNames, pickedDetails
    end
    local ax = math.floor(tonumber(context.originX or (step.areaScope and step.areaScope.roomX) or call(body, "getX") or record.x) or 0)
    local ay = math.floor(tonumber(context.originY or (step.areaScope and step.areaScope.roomY) or call(body, "getY") or record.y) or 0)
    local az = math.floor(tonumber(context.originZ or (step.areaScope and step.areaScope.roomZ) or call(body, "getZ") or record.z) or 0)
    local actorSq = cell:getGridSquare(ax, ay, az)
    local radius = math.max(0, math.min(2, tonumber(context.radius) or 1))
    local picked, hitFull = 0, false

    for dx = -radius, radius do
        for dy = -radius, radius do
            if picked >= maxCount or hitFull then break end
            local sq = cell:getGridSquare(ax + dx, ay + dy, az)
            if sq and squareMatchesScope(sq, actorSq, step.areaScope, cell) then
                picked, hitFull = pickupFromSquare(Provider, record, body, sq, step, context, policy, maxCount, picked, pickedNames, pickedDetails)
            end
        end
        if picked >= maxCount or hitFull then break end
    end
    if hitFull then return picked > 0, "pack_full", picked, pickedNames, pickedDetails end
    if picked == 0 then return false, "no_matching_items", 0, pickedNames, pickedDetails end
    return true, "picked_up", picked, pickedNames, pickedDetails
end

local function removeStoredItemFromCompactInventory(record, item)
    local invSvc = PNC and PNC.Inventory or nil
    if not record or not invSvc or not invSvc.EnsureRecordInventory then return end
    local fullType = call(item, "getFullType") or call(item, "getType")
    if not fullType then return end
    local inv = invSvc.EnsureRecordInventory(record, { reconcileWaterContainer = false })
    if not inv or type(inv.items) ~= "table" then return end
    for itemID, entry in pairs(inv.items) do
        if type(entry) == "table" and tostring(entry.type or "") == tostring(fullType)
            and entry.equipSlot == nil and entry.wornSlot == nil and entry.attachedSlot == nil
        then
            local stack = math.max(1, math.floor(tonumber(entry.stack) or 1))
            if stack <= 1 and invSvc.RemoveItems then invSvc.RemoveItems(record, { itemID }, "semantic_store")
            elseif invSvc.ApplyDelta then invSvc.ApplyDelta(record, {{ op = "update", itemID = itemID, stack = stack - 1 }}, "semantic_store") end
            return
        end
    end
end

function Transfer.ExecuteStore(Provider, Compiler, record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0 end
    local container = call(context.container, "getContainer") or context.container
    local bodyInv = call(body, "getInventory")
    local items = call(bodyInv, "getItems")
    if not container or not items then return false, "inventory_or_container_unavailable", 0 end
    local maxCount = (type(step.quantity) == "number" and step.quantity) or ((step.quantity == "one") and 1 or Provider.MAX_ITEMS_PER_STEP)
    local filter, excludeFilter, stored = step.itemFilter or step.filter or "all", step.excludeFilter, 0
    for idx = listSize(items) - 1, 0, -1 do
        if stored >= maxCount then break end
        local item = listItem(items, idx)
        if item and Provider.ItemMatchesFilter(item, filter, nil, excludeFilter) then
            if pcall(container.AddItem, container, item) then
                call(bodyInv, "Remove", item)
                removeStoredItemFromCompactInventory(record, item)
                stored = stored + 1
            end
        end
    end
    return stored > 0, stored > 0 and "stored" or "no_matching_items_to_store", stored
end

return Transfer
