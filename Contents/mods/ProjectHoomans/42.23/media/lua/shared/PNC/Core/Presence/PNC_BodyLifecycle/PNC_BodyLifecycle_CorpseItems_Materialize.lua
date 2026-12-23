local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local CorpseItems =
    require "PsychopatzCore/Inventory/PsychopatzCorpseItems"
local ID_CARD_SCHEMA_VERSION = 1
local FACTION_DOGTAG_SCHEMA_VERSION = 1
local identityCardKey = Internal.IdentityCardKey
local factionDogtagKey = Internal.FactionDogtagKey

local function resolveWornBodyLocation(value, item)
    if item and type(item.getBodyLocation) == "function" then
        local okLoc, nativeLoc = pcall(item.getBodyLocation, item)
        if okLoc and nativeLoc ~= nil and type(nativeLoc) ~= "string" then
            return nativeLoc
        end
    end
    if value == nil then return nil end
    if type(value) ~= "string" then return value end
    if value == "" then return nil end
    if ItemBodyLocation and ItemBodyLocation.get
        and ResourceLocation and ResourceLocation.of
    then
        local okRes, resource = pcall(ResourceLocation.of, value)
        if okRes and resource then
            local okGet, resolved = pcall(ItemBodyLocation.get, resource)
            if okGet and resolved then return resolved end
        end
        return nil
    end
    return value
end

local function applyWornItemSafe(zombie, slotOrLocation, item)
    if not zombie or type(zombie.setWornItem) ~= "function" or not item then
        return false
    end
    local resolved = resolveWornBodyLocation(slotOrLocation, item)
    if resolved == nil then return false end
    local ok = pcall(zombie.setWornItem, zombie, resolved, item)
    return ok == true
end

function Internal.prepareCorpseItems(record, zombie)
    local equipment = PNC.Equipment
    local Identity = PNC.Identity
    local container = zombie and zombie.getInventory and zombie:getInventory() or nil
    local pool = {}
    local allItems = {}
    local equippedItems = {}
    local equippedSeen = {}
    local seen = {}
    local claimed = {}
    local appearanceUsed = {}
    local wornItems = zombie and zombie.getWornItems and zombie:getWornItems() or nil
    local attachedItems = zombie and zombie.getAttachedItems and zombie:getAttachedItems() or nil
    local itemVisuals = zombie and zombie.getItemVisuals and zombie:getItemVisuals() or nil
    local inventoryItems = container and container.getItems and container:getItems() or nil
    local appearance = Identity and Identity.RollAppearance
        and Identity.RollAppearance(record) or nil
    local abstractInventory = PNC.Inventory and PNC.Inventory.EnsureRecordInventory
        and PNC.Inventory.EnsureRecordInventory(record) or record.inventory
    local i
    local descriptor
    local item
    local fullType
    local visualsByType = {}
    local usedVisuals = {}

    local function applyDescriptorMetadata(candidate, value)
        local state
        local itemState
        if not candidate or not value then return end
        state = {
            customName = value.customName,
            condition = value.cond,
        }
        itemState = value.itemState
        if itemState and type(itemState.modData) == "table" then
            state.modData = itemState.modData
            if itemState.modData.PNC_FactionDogTag == true then
                state.key = factionDogtagKey(
                    itemState.modData.PNC_FactionDogTagNPCId
                )
            end
        end
        if value.identityNPCId then
            state.key = identityCardKey(value.identityNPCId)
            local facId = record and (
                record.factionID
                or (record.affiliation and record.affiliation.factionID)
                or (record.corpse and record.corpse.factionID)
            ) or nil
            local cardMd = {
                PNC_IDCard = true,
                PNC_IDCardVersion = ID_CARD_SCHEMA_VERSION,
                PNC_IDCardNPCId = tostring(value.identityNPCId),
                PNC_IDCardNPCName = tostring(
                    value.identityNPCName or record.name or "Unknown NPC"
                ),
            }
            if facId and tostring(facId) ~= "" then
                cardMd.PNC_IDCardFactionId = tostring(facId)
            end
            if record and record.ownerOnlineID ~= nil then
                cardMd.PNC_IDCardOwnerOnlineID = tonumber(record.ownerOnlineID)
            end
            if record and record.ownerUsername and tostring(record.ownerUsername) ~= "" then
                cardMd.PNC_IDCardOwnerUsername = tostring(record.ownerUsername)
            end
            if record and (record.colonyOwned == true or record.recruited == true) then
                cardMd.PNC_IDCardColonyOwned = true
            end
            state.modData = cardMd
        end
        CorpseItems.ApplyState(candidate, state)
    end

    if not CorpseItems.IsAuthority()
        or not container or not equipment or not equipment.CreateItem
    then
        return false
    end

    if itemVisuals and itemVisuals.size then
        for i = 0, itemVisuals:size() - 1 do
            local visual = itemVisuals:get(i)
            local visualType = visual and visual.getItemType and tostring(visual:getItemType() or "") or ""
            if visualType ~= "" then
                visualsByType[visualType] = visualsByType[visualType] or {}
                visualsByType[visualType][#visualsByType[visualType] + 1] = visual
            end
        end
    end

    local function copyLiveVisual(candidate, kind)
        local candidates = visualsByType[tostring(kind or "")] or {}
        local targetVisual = candidate and candidate.getVisual and candidate:getVisual() or nil
        local index
        if not targetVisual or not targetVisual.copyFrom then
            return false
        end
        for index = 1, #candidates do
            if not usedVisuals[candidates[index]] then
                usedVisuals[candidates[index]] = true
                targetVisual:copyFrom(candidates[index])
                return true
            end
        end
        return false
    end

    local function remember(candidate)
        local kind
        if not candidate or seen[candidate] then
            return candidate
        end
        seen[candidate] = true
        kind = Internal.itemFullType(candidate)
        if kind ~= "" then
            pool[kind] = pool[kind] or {}
            pool[kind][#pool[kind] + 1] = candidate
            allItems[#allItems + 1] = candidate
            CorpseItems.AddExisting(container, candidate)
        end
        return candidate
    end

    local function create(kind)
        local created = equipment.CreateItem(kind)
        if created then
            remember(created)
        end
        return created
    end

    local function takeForInventory(kind)
        local candidates = pool[kind] or {}
        local index
        for index = 1, #candidates do
            if not claimed[candidates[index]] then
                claimed[candidates[index]] = true
                return candidates[index]
            end
        end
        local created = create(kind)
        if created then
            claimed[created] = true
        end
        return created
    end

    local function takeForAppearance(kind)
        local candidates = pool[kind] or {}
        local index
        for index = 1, #candidates do
            if not appearanceUsed[candidates[index]] then
                appearanceUsed[candidates[index]] = true
                return candidates[index]
            end
        end
        local created = create(kind)
        if created then
            appearanceUsed[created] = true
        end
        return created
    end

    local function markEquipped(candidate)
        if not candidate or equippedSeen[candidate] then return end
        equippedSeen[candidate] = true
        equippedItems[#equippedItems + 1] = candidate
    end

    if inventoryItems then
        for i = 0, inventoryItems:size() - 1 do
            local candidate = inventoryItems:get(i)
            if not (Internal.IsUnmanagedVanillaIDCard
                and Internal.IsUnmanagedVanillaIDCard(candidate))
            then
                remember(candidate)
            end
        end
    end
    if wornItems then
        for i = 0, wornItems:size() - 1 do
            local entry = wornItems:get(i)
            local wornItem = entry and entry.getItem and entry:getItem() or nil
            remember(wornItem)
            markEquipped(wornItem)
        end
    end
    if attachedItems and attachedItems.size then
        for i = 0, attachedItems:size() - 1 do
            local entry = attachedItems:get(i)
            local attachedItem = entry and entry.getItem and entry:getItem() or nil
            remember(attachedItem)
            markEquipped(attachedItem)
        end
    end
    local livePrimary = zombie.getPrimaryHandItem and zombie:getPrimaryHandItem() or nil
    local liveSecondary = zombie.getSecondaryHandItem and zombie:getSecondaryHandItem() or nil
    remember(livePrimary)
    markEquipped(livePrimary)
    remember(liveSecondary)
    markEquipped(liveSecondary)

    -- Materialize the canonical logical inventory first. Live NPC rendering can
    -- use ItemVisuals, but IsoDeadBody only retains real InventoryItem objects.
    if abstractInventory and type(abstractInventory.items) == "table" then
        for _, descriptorValue in pairs(abstractInventory.items) do
            descriptor = descriptorValue
            fullType = descriptor and descriptor.type and tostring(descriptor.type) or ""
            if fullType ~= "" then
                item = takeForInventory(fullType)
                applyDescriptorMetadata(item, descriptor)
                if item and descriptor.cond ~= nil and item.setCondition then
                    item:setCondition(math.max(0, math.floor(tonumber(descriptor.cond) or 0)))
                end
                if item and descriptor.wornSlot and zombie.setWornItem then
                    copyLiveVisual(item, fullType)
                    if PNC.Core and PNC.Core.ProtectClothingFromFall then
                        PNC.Core.ProtectClothingFromFall(item)
                    end
                    applyWornItemSafe(zombie, descriptor.wornSlot, item)
                    markEquipped(item)
                elseif item and descriptor.equipSlot == "primary" and zombie.setPrimaryHandItem then
                    zombie:setPrimaryHandItem(item)
                    markEquipped(item)
                elseif item and descriptor.equipSlot == "secondary" and zombie.setSecondaryHandItem then
                    zombie:setSecondaryHandItem(item)
                    markEquipped(item)
                elseif item and (descriptor.wornSlot ~= nil
                    or descriptor.equipSlot == "primary"
                    or descriptor.equipSlot == "secondary"
                    or descriptor.attachedSlot ~= nil)
                then
                    markEquipped(item)
                end
            end
        end
    end

    -- Named outfits are often visual-only. Add their real clothing counterparts
    -- and wear them so the corpse preserves both appearance and loot.
    if appearance and type(appearance.outfitItems) == "table" then
        for i = 1, #appearance.outfitItems do
            fullType = tostring(appearance.outfitItems[i] or "")
            if fullType ~= "" then
                item = takeForAppearance(fullType)
                if item and item.getBodyLocation and zombie.setWornItem then
                    local bodyLocation = item:getBodyLocation()
                    if bodyLocation and tostring(bodyLocation) ~= "" then
                        copyLiveVisual(item, fullType)
                        if PNC.Core and PNC.Core.ProtectClothingFromFall then
                            PNC.Core.ProtectClothingFromFall(item)
                        end
                        applyWornItemSafe(zombie, bodyLocation, item)
                        markEquipped(item)
                    end
                end
            end
        end
    end

    -- Explicit worn slots take precedence over generated outfit locations.
    if record.equipment and type(record.equipment.worn) == "table" then
        for bodyLocation, kind in pairs(record.equipment.worn) do
            local candidates = pool[tostring(kind)] or {}
            item = candidates[1] or create(tostring(kind))
            if item and zombie.setWornItem then
                copyLiveVisual(item, tostring(kind))
                if PNC.Core and PNC.Core.ProtectClothingFromFall then
                    PNC.Core.ProtectClothingFromFall(item)
                end
                applyWornItemSafe(zombie, bodyLocation, item)
                markEquipped(item)
            end
        end
    end
    if Internal.applyCorpseDropDurability then
        Internal.applyCorpseDropDurability(record, equippedItems)
    end
    -- Every remembered or created item is already inserted through the shared
    -- corpse-item service. Calling addItemsToItemContainer() again produces
    -- duplicate inventory IDs during IsoDeadBody conversion in multiplayer.
    for i = 1, #allItems do
        CorpseItems.AddExisting(container, allItems[i])
    end
    if PNC.Visuals and PNC.Visuals.RefreshModel then
        PNC.Visuals.RefreshModel(zombie)
    end
    return true
end
Lifecycle.PrepareCorpseItems = Internal.prepareCorpseItems
