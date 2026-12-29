-- Container iteration, item transfer, and container matching helpers for PickupProvider.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local ContainerSync = require "PsychopatzCore/Inventory/PsychopatzContainerSync"

local Items = {}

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

function Items.forEachObjectContainer(obj, player, fn)
    if not obj then return end
    local cCount = tonumber(call(obj, "getContainerCount")) or 0
    if cCount > 0 and type(obj.getContainerByIndex) == "function" then
        for ci = 0, cCount - 1 do
            local c = call(obj, "getContainerByIndex", ci)
            if c then
                if call(c, "isExplored") == false and ItemPicker and type(ItemPicker.fillContainer) == "function" then
                    pcall(ItemPicker.fillContainer, c, player)
                    call(c, "setExplored", true)
                end
                if fn(c) == true then return end
            end
        end
        return
    end
    local c = call(obj, "getContainer")
    if c then
        if call(c, "isExplored") == false and ItemPicker and type(ItemPicker.fillContainer) == "function" then
            pcall(ItemPicker.fillContainer, c, player)
            call(c, "setExplored", true)
        end
        fn(c)
    end
end

local function addItemToNPC(record, body, item)
    if not item then return false, nil end
    local inv = PNC and PNC.Inventory
    if inv and type(inv.CommitLiveItem) == "function" then
        local ok, reason = inv.CommitLiveItem(record, body, item, "script_pickup")
        return ok == true, ok and nil or reason
    end
    local fullType = call(item, "getFullType") or call(item, "getType")
    if inv and type(inv.AddItemsAndSync) == "function" and fullType then
        local ok, reason = inv.AddItemsAndSync(
            record, body, { { type = tostring(fullType), stack = 1 } }, "root", "script_pickup"
        )
        return ok == true, ok and nil or reason
    end
    if inv and type(inv.AddItems) == "function" and fullType then
        local specs = { { type = tostring(fullType), stack = 1 } }
        local ok, addReason, addedIds = inv.AddItems(record, specs, "root", "script_pickup")
        if ok then
            if body and type(addedIds) == "table" and type(inv.MaterializeItem) == "function" then
                for i = 1, #addedIds do
                    pcall(inv.MaterializeItem, record, body, addedIds[i])
                end
            end
            if PNC.Registry and type(PNC.Registry.MarkDirty) == "function" then
                pcall(PNC.Registry.MarkDirty, record, "inventory")
            end
            return true, nil
        end
        return false, addReason or "inventory_add_failed"
    end
    local bodyInv = call(body, "getInventory")
    if bodyInv and type(bodyInv.AddItem) == "function" then
        local ok = pcall(bodyInv.AddItem, bodyInv, item)
        if ok then return true, nil end
    end
    return false, "inventory_unavailable"
end
Items.addItemToNPC = addItemToNPC

local function canCarryMore(record, body)
    local wl = PNC and PNC.WorldLoot
    if wl and type(wl.GetRemainingCapacity) == "function" then
        return wl.GetRemainingCapacity(record) > 0.1
    end
    local bodyInv = call(body, "getInventory")
    if bodyInv and type(bodyInv.getCapacityWeight) == "function" and type(bodyInv.getEffectiveCapacity) == "function" then
        local cur = tonumber(call(bodyInv, "getCapacityWeight")) or 0
        local cap = tonumber(call(bodyInv, "getEffectiveCapacity", body)) or 50
        if cap > 0 and cur >= (cap * 0.92) then return false end
    end
    return true
end
Items.canCarryMore = canCarryMore

local function itemDisplayName(item)
    local n = call(item, "getDisplayName") or call(item, "getName")
    if type(n) == "string" and n ~= "" then return n end
    return "supplies"
end
Items.itemDisplayName = itemDisplayName

local function itemCategoryName(item)
    local ms = PNC and PNC.ConvoEngine and PNC.ConvoEngine.MarketSenseAdapter or nil
    if ms and type(ms.GetSummaryCategory) == "function" then
        local ok, msCat = pcall(ms.GetSummaryCategory, item)
        if ok and type(msCat) == "string" and msCat ~= "" then
            return msCat
        end
    end
    if call(item, "IsFood") == true then return "food" end
    if call(item, "IsWeapon") == true then return "weapon" end
    local dc = call(item, "getDisplayCategory")
    if type(dc) == "string" and dc ~= "" then return lower(dc) end
    local c = call(item, "getCategory")
    if type(c) == "string" and c ~= "" then return lower(c) end
    return "item"
end
Items.itemCategoryName = itemCategoryName

function Items.takeFromContainer(Provider, record, body, container, filter, remaining, pickedNames, pickedDetails, policy, excludeFilter)
    local items = call(container, "getItems")
    if not items then return 0, false end
    local taken = 0
    for idx = listSize(items) - 1, 0, -1 do
        if taken >= remaining then break end
        if not canCarryMore(record, body) then return taken, true end
        local item = listItem(items, idx)
        if item and Provider.ItemMatchesFilter(item, filter, policy, excludeFilter) then
            local name = itemDisplayName(item)
            local cat = itemCategoryName(item)
            local added, addErr = addItemToNPC(record, body, item)
            if added then
                call(container, "Remove", item)
                local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
                if prox and type(prox.SyncWorldItemRemoval) == "function" then
                    prox.SyncWorldItemRemoval(container, item, nil)
                else
                    ContainerSync.SyncRemovedItem(container, item)
                end
                taken = taken + 1
                if pickedNames then pickedNames[#pickedNames + 1] = name end
                if pickedDetails then pickedDetails[#pickedDetails + 1] = { name = name, category = cat } end
            elseif addErr == "pack_full" or addErr == "no_capacity" or addErr == "capacity_exceeded" then
                return taken, true
            end
        end
    end
    return taken, false
end

function Items.containerMatchesTarget(obj, container, targetText)
    if not targetText or targetText == "" then return true end
    local wanted = lower(targetText)
    local cType = lower(call(container, "getType"))
    local oName = lower(call(obj, "getObjectName"))
    local name = lower(call(obj, "getName"))
    local sprite = lower(call(obj, "getSpriteName") or call(call(obj, "getSprite"), "getName"))
    local combined = cType .. " " .. oName .. " " .. name .. " " .. sprite
    if wanted == "fridge" or wanted == "refrigerator" or wanted == "freezer" then
        return string.find(combined, "fridge", 1, true) ~= nil
            or string.find(combined, "freezer", 1, true) ~= nil
            or string.find(combined, "refrigerator", 1, true) ~= nil
    end
    if wanted == "pantry" or wanted == "cupboard" or wanted == "cabinet" or wanted == "cabinets" or wanted == "counter" or wanted == "counters" then
        return string.find(combined, "counter", 1, true) ~= nil
            or string.find(combined, "cupboard", 1, true) ~= nil
            or string.find(combined, "cabinet", 1, true) ~= nil
            or string.find(combined, "pantry", 1, true) ~= nil
            or string.find(combined, "shelves", 1, true) ~= nil
    end
    return string.find(combined, wanted, 1, true) ~= nil
end

function Items.containerFindMatchingItem(Provider, container, filter, policy, excludeFilter)
    local items = call(container, "getItems")
    if not items then return nil end
    for idx = 0, listSize(items) - 1 do
        local item = listItem(items, idx)
        if item and Provider.ItemMatchesFilter(item, filter, policy, excludeFilter) then
            return item
        end
    end
    return nil
end

return Items
