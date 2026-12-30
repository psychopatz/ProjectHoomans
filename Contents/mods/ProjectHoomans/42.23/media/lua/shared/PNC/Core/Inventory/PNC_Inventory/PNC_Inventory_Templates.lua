--[[
    PNC Inventory Templates
    Single unified inventory baseline builder backed by
    PsychopatzCore.Actors.Archetypes:ResolvePlan() and PsychopatzLoadoutResolver.
    Zero split equipment pools or duplicate weapon generators.
]]

PNC = PNC or {}
PNC.Inventory = PNC.Inventory or {}

local Inventory = PNC.Inventory
local Internal = Inventory.Internal
local Identity = PNC.Identity
local Unique = PNC.UniqueNPCs
local SupplyBuilder = require "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_TemplateSupplies"
local AppearanceItems = require "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_AppearanceItems"

function Inventory.GetDebugEquipmentSpawnMode(variant, requestedMode)
    variant = tostring(variant or "")
    requestedMode = tostring(requestedMode or "")
    if requestedMode == "melee" or requestedMode == "ranged"
        or requestedMode == "both" or requestedMode == "none"
    then
        return requestedMode
    end
    if variant == "hostile_melee" then return "melee" end
    if variant == "hostile_ranged" then return "ranged" end
    return nil
end

local function coreArchetypes()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
        if ok then actors = loaded end
    end
    return actors and actors.Archetypes or nil
end

local function resolveEntityWealth()
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and sw.EntityWealth then return sw.EntityWealth end
    local ok, mod = pcall(require, "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth")
    return ok and type(mod) == "table" and mod or nil
end

local function resolveLoadoutWorldContext(record, factionType)
    local factionKitModifiers = nil
    if factionType and PNC.FactionArchetypes and type(PNC.FactionArchetypes.Get) == "function" then
        local profile = PNC.FactionArchetypes.Get(factionType)
        if type(profile) == "table" and type(profile.kitModifiers) == "table" then
            factionKitModifiers = profile.kitModifiers
        end
    end

    if type(record) ~= "table" then
        return nil, factionKitModifiers
    end
    if type(record.worldContext) == "table" then
        return record.worldContext, factionKitModifiers
    end

    local aff = type(record.affiliation) == "table" and record.affiliation or nil
    local commID = record.communityId or record.communityID
        or (aff and (aff.communityId or aff.communityID))
    local groupID = record.groupId or record.groupID
        or (aff and (aff.groupId or aff.groupID))
    local entity, kind = nil, nil
    if commID and PNC.Communities and type(PNC.Communities.Get) == "function" then
        entity = PNC.Communities.Get(commID)
        kind = "community"
    end
    if not entity and groupID and PNC.AbstractGroups and type(PNC.AbstractGroups.Get) == "function" then
        entity = PNC.AbstractGroups.Get(groupID)
        kind = "group"
    end
    if type(entity) == "table" then
        local EntityWealth = resolveEntityWealth()
        if EntityWealth and type(EntityWealth.EvaluateSnapshot) == "function" then
            local snap = EntityWealth.EvaluateSnapshot(kind, entity, {
                isCommunity = kind == "community",
                notify = false,
            })
            if type(snap) == "table" then
                return {
                    prosperity = snap.prosperity,
                    prosperityBand = snap.band,
                    wealthPoints = snap.totalWP,
                }, factionKitModifiers
            end
        end
    end
    return nil, factionKitModifiers
end

Inventory.ResolveLoadoutWorldContext = resolveLoadoutWorldContext

local function collectRecordTraits(record)
    if type(record) ~= "table" then return nil end
    local set = {}
    local any = false
    for _, bag in ipairs({ record.traits, record.vanillaTraits, record.npcTraits, record.dynamicTraits }) do
        if type(bag) == "table" then
            if #bag > 0 then
                for i = 1, #bag do
                    local raw = bag[i]
                    local id = type(raw) == "table" and (raw.id or raw.traitID) or raw
                    if type(id) == "string" and id ~= "" then
                        set[id] = true
                        any = true
                    end
                end
            else
                for k, v in pairs(bag) do
                    if v == true and type(k) == "string" and k ~= "" then
                        set[k] = true
                        any = true
                    end
                end
            end
        end
    end
    return any and set or nil
end

local function isPlayerOwnedRecord(record)
    if type(record) ~= "table" then return false end
    if record.recruited == true
        or record.colonyOwned == true
        or record.isPlayerOwned == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerCharacterUUID ~= nil and tostring(record.ownerCharacterUUID) ~= "")
        or record.uniqueDefinitionId ~= nil
    then
        return true
    end
    local gen = type(record.generation) == "table" and record.generation or nil
    if gen and tostring(gen.source or "") == "starting_companion_trait" then
        return true
    end
    return false
end

local function shouldSkipArchetypeKit(record)
    if type(record) ~= "table" then return false end
    if record.skipArchetypeKit == true then return true end
    local gen = type(record.generation) == "table" and record.generation or nil
    if gen and tostring(gen.source or "") == "starting_companion_trait" then
        local sandbox = PNC.Sandbox
        if not sandbox or type(sandbox.StartingCompanionBudgetEnabled) ~= "function"
            or sandbox.StartingCompanionBudgetEnabled() == true
        then
            return true
        end
    end
    return false
end

local function resolveNativeWornSlot(itemType, authoredSlot)
    if not authoredSlot
        or not PNC.Equipment
        or type(PNC.Equipment.CreateItem) ~= "function"
    then
        return authoredSlot
    end
    local ok, created = pcall(PNC.Equipment.CreateItem, itemType)
    if not ok then created = nil end
    if type(created) == "table" and created[1]
        and type(created.getBodyLocation) ~= "function"
    then
        created = created[1]
    end
    if created and type(created.getBodyLocation) == "function" then
        local okLoc, nativeLocation = pcall(created.getBodyLocation, created)
        nativeLocation = okLoc and Internal.normalizeString(nativeLocation) or nil
        if nativeLocation then return nativeLocation end
    end
    return authoredSlot
end

local function hasAuthoredPrimary(record)
    if type(record) ~= "table" or type(record.startingItems) ~= "table" then
        return false
    end
    for i = 1, #record.startingItems do
        local item = record.startingItems[i]
        if type(item) == "table" and (item.equipSlot == "primary" or item.equippedSlot == "primary") then
            return true
        end
    end
    return false
end

local function resolveAuthoredWeaponMode(record, inventory, fallback)
    local primaryID = inventory and inventory.equipped and inventory.equipped.primary or nil
    local primaryItem = primaryID and inventory.items and inventory.items[primaryID] or nil
    if not primaryItem then return fallback or "melee" end
    local equip = PNC.Equipment
    if not equip or type(equip.ResolveWeaponMode) ~= "function" then
        return fallback or "melee"
    end
    local primaryMode = equip.ResolveWeaponMode(primaryItem.type)
    if primaryMode == "ranged" then
        if hasAuthoredPrimary(record) and record.weaponMode == "mixed" then
            return "mixed"
        end
        for itemID, state in pairs(inventory.items or {}) do
            if itemID ~= primaryID and state and state.type
                and state.templateKey == "tmpl:weapon:reserve"
            then
                return "mixed"
            end
        end
        return "ranged"
    end
    return primaryMode or fallback or "melee"
end

function Inventory.DeriveWeaponMode(inventory, fallback)
    return resolveAuthoredWeaponMode(nil, inventory, fallback)
end

function Internal.buildTemplateSnapshot(record, options)
    local base = Internal.createBaseInventory(record, options)
    if record and record.inventoryAuthority == "canonical" then
        local items = record.startingItems or {}
        for index = 1, #items do
            local entry = type(items[index]) == "table" and items[index] or {}
            local fullType = entry.fullType or entry.type
            if fullType then
                local templateKey = SupplyBuilder.ResolveTemplateKey(
                    entry, "canonical:", tostring(index), nil, record.archetypeID
                )
                Internal.createItem(record, base, {
                    type = fullType,
                    stack = entry.stack or entry.quantity,
                    uses = entry.uses,
                    cond = entry.cond,
                    ammoCount = entry.ammoCount,
                    container = entry.container or "root",
                    bagContainer = entry.bagContainer,
                    wornSlot = resolveNativeWornSlot(fullType, entry.wornSlot),
                    attachedSlot = entry.attachedSlot,
                    equipSlot = entry.equipSlot or entry.equippedSlot,
                    wearableSlot = entry.wearableSlot,
                    maxWeight = entry.maxWeight,
                    weightReduction = entry.weightReduction,
                    itemState = entry.itemState,
                    templateKey = templateKey,
                })
            end
        end
        base.template.equipmentPoolID = record.equipmentPoolID or "PsychopatzCore"
        base.template.weaponMode = record.weaponMode or "melee"
        base.template.templateRef = record.inventoryTemplateRef or "canonical"
        Internal.calculateWeights(base)
        return base
    end

    local reg = coreArchetypes()

    local seed = Identity and Identity.NormalizeSeed
        and Identity.NormalizeSeed(record and record.identitySeed or nil, record and record.id or "npc")
        or tostring(record and (record.identitySeed or record.id) or "npc")

    local uniqueItems = record and record.startingItems or nil
    local uniqueTemplate = record and record.inventoryTemplateRef
        and Unique and Unique.GetInventoryTemplate
        and Unique.GetInventoryTemplate(record.inventoryTemplateRef) or nil
    if uniqueTemplate then uniqueItems = uniqueTemplate.items end

    local appearance = Identity and Identity.RollAppearance and Identity.RollAppearance(record) or nil
    local archetypeID = tostring(record and record.archetypeID or "general")
    if reg and not reg:Has(archetypeID) then
        archetypeID = "general"
    end

    local factionType = record and (record.factionArchetypeID
        or (type(record.affiliation) == "table" and record.affiliation.factionArchetypeID)) or nil
    local factionRole = record and (record.factionRole
        or (type(record.affiliation) == "table" and record.affiliation.role)) or nil

    local corePlan = nil
    if reg and type(reg.ResolvePlan) == "function" then
        local worldContext, factionKitModifiers = resolveLoadoutWorldContext(record, factionType)
        corePlan = reg:ResolvePlan(archetypeID, {
            actorId = record and record.id or nil,
            identitySeed = seed,
            identity = record and record.identity or nil,
            isFemale = record and record.isFemale,
            appearance = appearance or (record and record.appearance),
            factionType = factionType,
            factionRole = factionRole,
            factionKitModifiers = factionKitModifiers,
            worldContext = worldContext,
            traits = collectRecordTraits(record),
            equipmentSpawnMode = record and record.equipmentSpawnMode or nil,
            skipArchetypeKit = shouldSkipArchetypeKit(record),
            startingItems = uniqueItems,
            isPlayerOwned = isPlayerOwnedRecord(record),
            uniqueDefinitionId = record and record.uniqueDefinitionId or nil,
            generation = record and record.generation or nil,
            trace = type(options) == "table" and options.trace == true,
        })
    end

    local bagContainerID = nil
    local bagItemIDMap = {}

    if corePlan and type(corePlan.starterItems) == "table" then
        -- First pass: create clothing, bags, weapons, and root items so bags exist
        -- before nesting `containerId` / `preferredContainer == "bag"` items.
        local deferredNested = {}
        local appearanceHandled = false
        local hasOutfitItems = type(appearance) == "table" and (
            (type(appearance.outfitItems) == "table" and #appearance.outfitItems > 0)
            or (type(appearance.outfitItemSpecs) == "table" and #appearance.outfitItemSpecs > 0)
        )
        if hasOutfitItems then
            -- Use Hoomans appearance conflict resolution so authored slots stay consistent.
            local appSpecs = AppearanceItems.Build({ appearance = appearance })
            local lookCounts = {}
            for i = 1, #appSpecs do
                local spec = appSpecs[i]
                local ft = spec.type
                lookCounts[tostring(ft)] = (lookCounts[tostring(ft)] or 0) + 1
                local key = "tmpl:look:" .. tostring(ft) .. ":" .. tostring(lookCounts[tostring(ft)])
                local item = Internal.createItem(record, base, {
                    type = ft,
                    container = "root",
                    templateKey = key,
                    legacyTemplateKey = "tmpl:look:" .. tostring(spec.legacyIndex),
                    itemState = spec.itemState,
                    wornSlot = spec.wornSlot,
                })
                if item and item.wornSlot then base.worn[item.wornSlot] = item.id end
            end
            appearanceHandled = true
        end

        for i = 1, #corePlan.starterItems do
            local entry = corePlan.starterItems[i]
            local ft = type(entry) == "table" and (entry.fullType or entry.type) or nil
            local entryKey = type(entry) == "table" and tostring(entry.key or "") or ""
            local isLook = string.sub(entryKey, 1, 10) == "tmpl:look:"
            if ft and not (appearanceHandled and isLook) then
                if entry.containerId ~= nil or entry.preferredContainer == "bag" then
                    deferredNested[#deferredNested + 1] = entry
                else
                    local templateKey = SupplyBuilder.ResolveTemplateKey(
                        entry, "", tostring(i), nil, archetypeID
                    )
                    local created = Internal.createItem(record, base, {
                        type = ft,
                        stack = entry.stack or entry.quantity,
                        uses = entry.uses,
                        cond = entry.cond,
                        ammoCount = entry.ammoCount,
                        fav = entry.fav,
                        customName = entry.customName,
                        container = "root",
                        wornSlot = resolveNativeWornSlot(ft, entry.wornSlot),
                        attachedSlot = entry.attachedSlot,
                        equipSlot = entry.equippedSlot or entry.equipSlot,
                        wearableSlot = entry.wearableSlot,
                        maxWeight = entry.maxWeight,
                        weightReduction = entry.weightReduction,
                        itemState = entry.itemState,
                        templateKey = templateKey,
                    })
                    if created and created.bagContainer then
                        bagContainerID = created.bagContainer
                        if entry.itemId then
                            bagItemIDMap[tostring(entry.itemId)] = created.bagContainer
                        end
                    end
                end
            end
        end

        for i = 1, #deferredNested do
            local entry = deferredNested[i]
            local ft = entry.fullType or entry.type
            local targetContainer = (entry.containerId and bagItemIDMap[tostring(entry.containerId)])
                or (entry.preferredContainer == "bag" and bagContainerID)
                or "root"
            local templateKey = SupplyBuilder.ResolveTemplateKey(
                entry, "", "nested:" .. tostring(i), nil, archetypeID
            )
            Internal.createItem(record, base, {
                type = ft,
                stack = entry.stack or entry.quantity,
                uses = entry.uses,
                cond = entry.cond,
                ammoCount = entry.ammoCount,
                fav = entry.fav,
                customName = entry.customName,
                container = targetContainer,
                preferredContainer = entry.preferredContainer,
                wornSlot = resolveNativeWornSlot(ft, entry.wornSlot),
                attachedSlot = entry.attachedSlot,
                equipSlot = entry.equippedSlot or entry.equipSlot,
                wearableSlot = entry.wearableSlot,
                maxWeight = entry.maxWeight,
                weightReduction = entry.weightReduction,
                itemState = entry.itemState,
                templateKey = templateKey,
            })
        end

        base.template.equipmentPoolID = "PsychopatzCore"
        base.template.weaponMode = resolveAuthoredWeaponMode(record, base, corePlan.weaponMode)
        base.template.templateRef = record and record.inventoryTemplateRef or nil
        if type(options) == "table" and options.trace == true and corePlan.trace then
            record.runtime = record.runtime or {}
            record.runtime.lastLoadoutTrace = corePlan.trace
        end
    else
        base.template.equipmentPoolID = "PsychopatzCore"
        base.template.weaponMode = record and record.weaponMode or "melee"
        base.template.templateRef = record and record.inventoryTemplateRef or nil
    end

    if Internal.removeLegacyIdentityItems then
        Internal.removeLegacyIdentityItems(record, base, { bumpRevision = false })
    end
    Internal.calculateWeights(base)
    return base
end

function Inventory.CreateFromTemplate(record, options)
    if not record then return nil end
    local inv = Internal.buildTemplateSnapshot(record, options)
    local generatedTemplate = inv.template or {}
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
    local runtime = Internal.getRuntimeState(record)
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
