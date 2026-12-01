-- Player and NPC medical-item lookup, consumption, and inventory summaries.

PNC = PNC or {}
PNC.Treatment = PNC.Treatment or {}
PNC.Treatment.Internal = PNC.Treatment.Internal or {}

local Treatment = PNC.Treatment
local Internal = Treatment.Internal
local Core = PNC.Core
local Const = PNC.Const
local Inventory = PNC.Inventory

local function findNPCBandage(record, requestedType)
    if not record then return nil end
    local inv = Inventory and Inventory.EnsureRecordInventory
        and Inventory.EnsureRecordInventory(record) or record.inventory
    local rankByType = {}
    if requestedType ~= nil then
        if not Internal.IsBandageType(requestedType) then return nil end
        rankByType[tostring(requestedType)] = 1
    else
        local types = Internal.BandageTypes()
        for i = 1, #types do
            local t = types[i]
            if not string.find(t, "Dirty", 1, true) then
                rankByType[t] = i
            end
        end
    end
    local bestItem, bestRank = nil, nil
    for _, item in pairs(inv and inv.items or {}) do
        local rank = item and item.type and rankByType[item.type] or nil
        if rank and (tonumber(item.stack) or 1) > 0 and (bestRank == nil or rank < bestRank) then
            bestItem = item
            bestRank = rank
        end
    end
    if not bestItem then return nil end
    return {
        itemID = bestItem.id,
        fullType = bestItem.type,
        displayName = Internal.BandageDisplayName(bestItem.type),
    }
end

local function consumeNPCBandage(record, supply, reason, treatment)
    if not record or not supply then return false, nil end
    if PNC.SupplyInventory and PNC.SupplyInventory.Consume then
        local ok, _, effect = PNC.SupplyInventory.Consume(
            record,
            supply.itemID,
            {
                resourceKind = "MEDICAL",
                treatment = treatment or "BANDAGE",
                required = {},
                source = reason or "npc_bandage",
            }
        )
        return ok, effect and effect.undo or nil
    end
    local inv = Inventory and Inventory.EnsureRecordInventory
        and Inventory.EnsureRecordInventory(record) or record.inventory
    local item = inv and inv.items and inv.items[supply.itemID] or nil
    if not item or not Inventory or not Inventory.ApplyDelta then
        return false, nil
    end
    local undo = Core.DeepCopy(inv)
    local stack = math.max(1, math.floor(tonumber(item.stack) or 1))
    local op = stack > 1
        and { op = "update", itemID = item.id, stack = stack - 1 }
        or { op = "remove", itemID = item.id }
    local applied = Inventory.ApplyDelta(record, { op }, reason or "npc_bandage") == true
    return applied, applied and function()
        record.inventory = undo
        return true
    end or nil
end

local function findBandage(player, requestedType)
    local inventory = player and player.getInventory and player:getInventory() or nil
    local types = requestedType and { requestedType } or Internal.BandageTypes()
    local i
    local found
    local item
    local container
    if not Internal.IsBandageType(requestedType) then return nil, nil end
    for i = 1, #types do
        found = inventory and inventory.getAllTypeRecurse
            and inventory:getAllTypeRecurse(types[i]) or nil
        item = found and found.size and found:size() > 0
            and found:get(0) or nil
        container = item and item.getContainer
            and item:getContainer() or nil
        if item and container then return item, container end
    end
    return nil, nil
end

local function listBandages(player)
    local inventory = player and player.getInventory and player:getInventory() or nil
    local output = {}
    local types = Internal.BandageTypes()
    local i
    for i = 1, #types do
        local found = inventory and inventory.getAllTypeRecurse
            and inventory:getAllTypeRecurse(types[i]) or nil
        local count = found and found.size and tonumber(found:size()) or 0
        local item = count > 0 and found:get(0) or nil
        if count > 0 then
            output[#output + 1] = {
                fullType = types[i],
                count = count,
                item = item,
                name = Internal.BandageDisplayName(types[i], item),
            }
        end
    end
    return output
end

Internal.FindNPCBandage = findNPCBandage
Internal.ConsumeNPCBandage = consumeNPCBandage
Internal.FindBandage = findBandage

function Treatment.FindBandage(player, requestedType)
    return findBandage(player, requestedType)
end

function Treatment.FindNPCBandage(record)
    return findNPCBandage(record)
end

function Treatment.HasNPCBandage(record)
    return findNPCBandage(record) ~= nil
end

function Treatment.GetNPCBandagePlan(record, options)
    local policy = Treatment.GetNPCMedicalPolicy(record, options)
    local supply
    if not policy.requiresItem then
        return {
            fullType = policy.bandageType,
            displayName = policy.bandageName,
            mode = policy.mode,
            requiresItem = false,
        }
    end
    supply = findNPCBandage(record, options and options.bandageType)
    if not supply then return nil end
    supply.mode = policy.mode
    supply.requiresItem = true
    return supply
end

function Treatment.CountBandages(player)
    local count = 0
    local entries = listBandages(player)
    local i
    for i = 1, #entries do
        count = count + math.max(0, tonumber(entries[i].count) or 0)
    end
    return count
end

local SURGICAL_TOOL_TYPES = {
    tweezers = { "Base.Tweezers", "Base.SutureNeedleHolder" },
    disinfectant = { "Base.AlcoholWipes", "Base.AlcoholedCottonBalls", "Base.Disinfectant" },
    suture_needle = { "Base.SutureNeedle" },
    needle = { "Base.Needle" },
    thread = { "Base.Thread" },
    splint = { "Base.Splint" },
}

local function findNPCTypeFromList(record, types)
    if not record or type(types) ~= "table" then return nil end
    local inv = Inventory and Inventory.EnsureRecordInventory
        and Inventory.EnsureRecordInventory(record) or record.inventory
    local rankByType = {}
    for i = 1, #types do rankByType[types[i]] = i end
    local bestItem, bestRank = nil, nil
    for _, item in pairs(inv and inv.items or {}) do
        local rank = item and item.type and rankByType[item.type] or nil
        if rank and (tonumber(item.stack) or 1) > 0 and (bestRank == nil or rank < bestRank) then
            bestItem = item
            bestRank = rank
        end
    end
    if not bestItem then return nil end
    return {
        itemID = bestItem.id,
        fullType = bestItem.type,
        displayName = Internal.BandageDisplayName(bestItem.type),
    }
end

function Treatment.FindNPCSurgicalTool(record, toolKind)
    if not record then return nil end
    toolKind = tostring(toolKind or "")
    if toolKind == "tweezers" then
        local tool = findNPCTypeFromList(record, SURGICAL_TOOL_TYPES.tweezers)
        if tool then
            tool.reusable = true
            return tool
        end
        return nil
    elseif toolKind == "disinfectant" then
        local item = findNPCTypeFromList(record, SURGICAL_TOOL_TYPES.disinfectant)
        if item then
            item.reusable = false
            return item
        end
        return nil
    elseif toolKind == "suture" then
        local sn = findNPCTypeFromList(record, SURGICAL_TOOL_TYPES.suture_needle)
        if sn then
            sn.reusable = false
            return sn
        end
        local needle = findNPCTypeFromList(record, SURGICAL_TOOL_TYPES.needle)
        local thread = needle and findNPCTypeFromList(record, SURGICAL_TOOL_TYPES.thread) or nil
        if needle and thread then
            return {
                itemID = thread.itemID,
                fullType = thread.fullType,
                displayName = needle.displayName .. " + " .. thread.displayName,
                reusable = false,
            }
        end
        return nil
    end
    return nil
end

function Treatment.HasNPCSurgicalTool(record, toolKind)
    return Treatment.FindNPCSurgicalTool(record, toolKind) ~= nil
end

local function findPlayerTypeFromList(player, types)
    local inventory = player and player.getInventory and player:getInventory() or nil
    if not inventory or not inventory.getAllTypeRecurse then return nil, nil end
    for i = 1, #types do
        local found = inventory:getAllTypeRecurse(types[i])
        local item = found and found.size and found:size() > 0 and found:get(0) or nil
        local container = item and item.getContainer and item:getContainer() or nil
        if item and container then return item, container end
    end
    return nil, nil
end

function Treatment.FindPlayerSurgicalTool(player, toolKind)
    if not player then return nil, nil, nil end
    toolKind = tostring(toolKind or "")
    if toolKind == "tweezers" then
        local item, cont = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.tweezers)
        return item, cont, true
    elseif toolKind == "disinfectant" then
        local item, cont = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.disinfectant)
        return item, cont, false
    elseif toolKind == "suture" then
        local sn, snCont = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.suture_needle)
        if sn then return sn, snCont, false end
        local needle = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.needle)
        if needle then
            local thread, tCont = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.thread)
            if thread then return thread, tCont, false end
        end
        return nil, nil, false
    elseif toolKind == "splint" then
        local sp, spCont = findPlayerTypeFromList(player, SURGICAL_TOOL_TYPES.splint)
        return sp, spCont, false
    end
    return nil, nil, false
end

function Treatment.ListBandages(player)
    return listBandages(player)
end
