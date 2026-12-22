--[[
    PNC Inventory Templates
    Deterministic archetype/appearance inventory generation.
]]

PNC = PNC or {}
PNC.Inventory = PNC.Inventory or {}

local Inventory = PNC.Inventory
local Internal = Inventory.Internal
local Core = PNC.Core
local Archetypes = PNC.Archetypes
local Identity = PNC.Identity
local Unique = PNC.UniqueNPCs
local SupplyBuilder = require "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_TemplateSupplies"
local AppearanceItems = require "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_AppearanceItems"

local function choose(list, seed, salt)
    if type(list) ~= "table" or #list <= 0 then
        return nil
    end
    return list[Identity.Index(seed, salt, #list)]
end

local function buildIdentityTemplate(record)
    local appearance = Identity and Identity.RollAppearance and Identity.RollAppearance(record) or {}
    local archetype = Archetypes.Get(record and record.archetypeID or nil)
    local loadout = archetype.loadout or {}
    local corePlan = Identity and Identity.GetCoreArchetypePlan
        and Identity.GetCoreArchetypePlan(record) or nil
    local seed = Identity.NormalizeSeed(record and record.identitySeed or nil, record and record.id or "npc")
    local uniqueItems = record and record.startingItems or nil
    local uniqueTemplate = record and record.inventoryTemplateRef
        and Unique and Unique.GetInventoryTemplate
        and Unique.GetInventoryTemplate(record.inventoryTemplateRef) or nil
    if uniqueTemplate then uniqueItems = uniqueTemplate.items end
    local startingEquipment = Inventory.ResolveStartingEquipment
        and Inventory.ResolveStartingEquipment(record)
        or {}
    return {
        archetypeID = archetype.id,
        appearance = appearance,
        bagType = corePlan and corePlan.bagType
            or choose(loadout.bagChoices, seed, "inv:bag:" .. tostring(archetype.id)),
        startingEquipment = startingEquipment,
        attached = Core.DeepCopy(
            corePlan and corePlan.inventory.attached or loadout.attached or {}
        ),
        supplies = Internal.shallowArrayCopy(
            corePlan and corePlan.inventory.items or loadout.supplies
        ),
        uniqueItems = Internal.shallowArrayCopy(uniqueItems),
        templateRef = record and record.inventoryTemplateRef or nil,
    }
end

local function addAppearanceItems(record, base, template)
    local appearanceItems = AppearanceItems.Build(template)
    local lookCounts = {}
    local templateKey
    local i
    local item

    for i = 1, #appearanceItems do
        local appearanceSpec = appearanceItems[i]
        local appearanceType = appearanceSpec.type
        lookCounts[tostring(appearanceType)] = (lookCounts[tostring(appearanceType)] or 0) + 1
        templateKey = "tmpl:look:" .. tostring(appearanceType) .. ":"
            .. tostring(lookCounts[tostring(appearanceType)])
        item = Internal.createItem(record, base, {
            type = appearanceType,
            container = "root",
            templateKey = templateKey,
            legacyTemplateKey = "tmpl:look:" .. tostring(appearanceSpec.legacyIndex),
            itemState = type(appearanceSpec) == "table"
                and appearanceSpec.itemState or nil,
            wornSlot = type(appearanceSpec) == "table"
                and appearanceSpec.wornSlot or nil,
        })
        if item and item.wornSlot then base.worn[item.wornSlot] = item.id end
    end
end

local function addTemplateBag(record, base, template)
    local bagContainerID
    local bagItem
    if template.bagType then
        local bagProfile = Internal.getContainerProfile(template.bagType)
        bagItem = Internal.createItem(record, base, {
            type = template.bagType,
            container = "root",
            wornSlot = bagProfile.wearableSlot,
            wearableSlot = bagProfile.wearableSlot,
            weightReduction = bagProfile.weightReduction,
            templateKey = "tmpl:bag:0",
            maxWeight = bagProfile.capacity,
        })
        if bagItem then
            bagContainerID = bagItem.bagContainer
        end
    end
    return bagContainerID
end

local function addStartingWeapons(record, base, template)
    if template.startingEquipment.primaryWeapon
        and template.startingEquipment.primaryWeapon.type
    then
        Internal.createItem(record, base, {
            type = template.startingEquipment.primaryWeapon.type,
            cond = template.startingEquipment.primaryWeapon.cond,
            container = "root",
            equipSlot = "primary",
            templateKey = "tmpl:weapon:0",
        })
    end

    if template.startingEquipment.reserveWeapon
        and template.startingEquipment.reserveWeapon.type
    then
        Internal.createItem(record, base, {
            type = template.startingEquipment.reserveWeapon.type,
            cond = template.startingEquipment.reserveWeapon.cond,
            container = "root",
            templateKey = "tmpl:weapon:reserve",
        })
    end
end

local function addCanonicalItems(record, base)
    local items = record and record.startingItems or {}
    local index
    local entry
    local fullType
    local created
    local ok
    local nativeLocation
    local authoredTemplateKey
    local templateKey
    local legacyTemplateKey
    local function nativeWornSlot(itemType, authoredSlot)
        if not authoredSlot
            or not PNC.Equipment
            or type(PNC.Equipment.CreateItem) ~= "function"
        then
            return authoredSlot
        end
        ok, created = pcall(PNC.Equipment.CreateItem, itemType)
        if not ok then created = nil end
        if type(created) == "table" and created[1]
            and type(created.getBodyLocation) ~= "function"
        then
            created = created[1]
        end
        if created and type(created.getBodyLocation) == "function" then
            ok, nativeLocation = pcall(created.getBodyLocation, created)
            nativeLocation = ok and Internal.normalizeString(nativeLocation)
                or nil
            if nativeLocation then return nativeLocation end
        end
        return authoredSlot
    end
    for index = 1, #items do
        entry = type(items[index]) == "table" and items[index] or {}
        fullType = entry.fullType or entry.type
        if fullType then
            authoredTemplateKey = Internal.normalizeString(
                entry.key or entry.templateKey
            )
            templateKey = SupplyBuilder.ResolveTemplateKey(
                entry,
                "dt:canonical:",
                tostring(index),
                nil,
                record and record.archetypeID
            )
            legacyTemplateKey = authoredTemplateKey
                and "dt:canonical:" .. tostring(index) or nil
            Internal.createItem(record, base, {
                type = fullType,
                stack = entry.stack or entry.quantity,
                uses = entry.uses,
                cond = entry.cond,
                ammoCount = entry.ammoCount,
                container = entry.container or "root",
                bagContainer = entry.bagContainer,
                wornSlot = nativeWornSlot(fullType, entry.wornSlot),
                attachedSlot = entry.attachedSlot,
                equipSlot = entry.equipSlot or entry.equippedSlot,
                wearableSlot = entry.wearableSlot,
                maxWeight = entry.maxWeight,
                weightReduction = entry.weightReduction,
                itemState = entry.itemState,
                templateKey = templateKey,
                legacyTemplateKey = legacyTemplateKey,
            })
        end
    end
end

function Internal.buildTemplateSnapshot(record, options)
    local base = Internal.createBaseInventory(record, options)
    if record and record.inventoryAuthority == "canonical" then
        addCanonicalItems(record, base)
        local hasClothing = false
        for slot, itemID in pairs(base.worn or {}) do
            if itemID ~= nil and slot ~= "Back"
                and slot ~= "FannyPackFront" and slot ~= "FannyPackBack"
            then
                hasClothing = true
                break
            end
        end
        if not hasClothing and Archetypes and type(Archetypes.Get) == "function" then
            local template = buildIdentityTemplate(record)
            addAppearanceItems(record, base, template)
        end
        base.template.equipmentPoolID = record.equipmentPoolID
            or "DynamicTrading"
        base.template.weaponMode = record.weaponMode or "melee"
        base.template.templateRef = record.inventoryTemplateRef
            or "dynamictrading.canonical"
        Internal.calculateWeights(base)
        return base
    end
    local template = buildIdentityTemplate(record)
    local bagContainerID

    addAppearanceItems(record, base, template)
    bagContainerID = addTemplateBag(record, base, template)
    addStartingWeapons(record, base, template)
    SupplyBuilder.Add(record, base, template, bagContainerID)
    -- A live NPC exposes identity through the record/payload projection. Do
    -- not let authored legacy template entries reintroduce physical identity
    -- items into the deterministic baseline.
    Internal.removeLegacyIdentityItems(record, base, { bumpRevision = false })

    base.template.equipmentPoolID = template.startingEquipment.poolID
    base.template.weaponMode = Inventory.ResolveAuthoredWeaponMode(record, base, template.startingEquipment.weaponMode)
    base.template.templateRef = template.templateRef
    Internal.calculateWeights(base)
    return base
end

function Inventory.CreateFromTemplate(record, options)
    local inv
    local runtime
    local generatedTemplate
    if not record then
        return nil
    end
    inv = Internal.buildTemplateSnapshot(record, options)
    generatedTemplate = inv.template or {}
    inv.template = {
        archetypeID = record.archetypeID,
        seed = record.identitySeed,
        generatorVersion = PNC.Const and PNC.Const.GENERATOR_VERSION or 1,
        createdAtHours = generatedTemplate.createdAtHours,
        equipmentPoolID = generatedTemplate.equipmentPoolID,
        weaponMode = generatedTemplate.weaponMode,
        templateRef = generatedTemplate.templateRef,
    }
    record.inventory = inv
    runtime = Internal.getRuntimeState(record)
    record.weaponMode = inv.template.weaponMode or record.weaponMode or "melee"
    record.runtime.spawnEquipmentPool = inv.template.equipmentPoolID
    record.runtime.spawnWeaponMode = inv.template.weaponMode
    if options and options.keepRevision then
        inv.revision = tonumber(options.keepRevision) or inv.revision
    else
        inv.revision = 0
    end
    runtime.opLog = {}
    inv.persistenceMode = "SEED_ONLY"
    Internal.refreshNextItemSerial(record, inv)
    Inventory.SyncEquipmentFromInventory(record)
    Inventory.RebuildCaches(record)
    if (not options or options.reconcileBestBags ~= false)
        and Inventory.ReconcileBestBags
    then
        Inventory.ReconcileBestBags(record, "template_bag_reconcile")
    end
    if (not options or options.reconcileWaterContainer ~= false)
        and Inventory.ReconcileWaterContainer
    then
        Inventory.ReconcileWaterContainer(record)
    end
    return record.inventory
end
