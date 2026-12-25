local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")
local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
local COMMON_ROOT = T.path("ProjectHoomans", "common_lua", "")
local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
local CORE_ROOT = T.path("PsychopatzCore", "common", "")

T.addPackagePaths()

local skillBias = { Strength = { min = 2, max = 2 } }
local loadout = {
    bagChoices = {},
    supplies = {
        { key = "tmpl:supply:medical_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "root" },
    },
}

PsychopatzCore = {
    Actors = {
        Archetypes = {
            Has = function() return true end,
            ResolvePlan = function(_, _, opts)
                local items = {}
                for i = 1, #loadout.supplies do items[#items + 1] = loadout.supplies[i] end
                local counts = {}
                for _, s in ipairs((opts and opts.startingItems) or {}) do
                    local key = s.templateKey or s.key
                    if not key then
                        local ft = tostring(s.type or s.fullType or "unknown")
                        counts[ft] = (counts[ft] or 0) + 1
                        key = ft .. ":" .. tostring(counts[ft])
                    end
                    items[#items + 1] = {
                        key = "tmpl:unique:" .. tostring(key),
                        type = s.type or s.fullType,
                        stack = s.stack or s.quantity,
                        preferredContainer = s.preferredContainer,
                    }
                end
                return { starterItems = items, weaponMode = "melee" }
            end,
        },
    },
}

PNC = {
    Const = { INVENTORY_OPLOG_MAX = 32, GENERATOR_VERSION = 1 },
    Core = {
        DeepCopy = function(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
            return output
        end,
        LogWarn = function()
            PNC.KeyWarningCount = (PNC.KeyWarningCount or 0) + 1
        end,
    },
    Sandbox = {
        NPCMeleeWeaponSpawnChance = function() return 0 end,
        NPCRangedWeaponSpawnChance = function() return 0 end,
    },
    Identity = {
        NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
        MixSeed = function(seed, salt)
            local value = tonumber(seed) or 1
            for i = 1, #tostring(salt) do value = (value * 33 + string.byte(tostring(salt), i)) % 2147483646 end
            return math.max(1, value)
        end,
        Index = function(seed, salt, count)
            if count <= 0 then return 1 end
            return (PNC.Identity.MixSeed(seed, salt) % count) + 1
        end,
        Range = function(seed, salt, low, high)
            return low + (PNC.Identity.MixSeed(seed, salt) % ((high - low) + 1))
        end,
        RollAppearance = function() return { outfitItems = {} } end,
    },
    Archetypes = {
        Get = function()
            return { id = "Test", skillBias = skillBias, loadout = loadout }
        end,
    },
    SkillCatalog = { GetAllSkillIDs = function() return { "Strength" } end },
    Equipment = {
        NormalizeLoadoutSpec = function(value)
            value = value or {}
            value.worn = value.worn or {}
            value.attached = value.attached or {}
            return value
        end,
    },
    UniqueNPCs = {
        GetInventoryTemplate = function(id)
            if id ~= "unique:test:v1" then return nil end
            return {
                id = id,
                version = 1,
                items = {
                    { templateKey = "money", type = "Base.Money", stack = 1000 },
                    { type = "Base.Crowbar", stack = 1 },
                },
            }
        end,
    },
}

T.load(ROOT .. "Skills/PNC_Skills.lua")
T.load(ROOT .. "Inventory/PNC_Inventory.lua")
T.equal(type(PNC.Inventory.Internal.CorePhysicalAdapter), "table",
    "physical inventory adapter loads with the bridge")
T.equal(type(PNC.Inventory.CoreBridge.captureLoose), "function",
    "bridge keeps its loose capture contract")
T.equal(type(PNC.Inventory.CoreBridge.materializeItem), "function",
    "bridge keeps its item materialization contract")
T.equal(type(PNC.Inventory.CaptureLooseInventory), "function",
    "inventory keeps its public physical capture API")

local oversizedState = {
    customName = string.rep("x", 1100),
    unsupported = { nested = true },
    modData = {},
}
for stateIndex = 1, 70 do
    oversizedState.modData["key_" .. tostring(stateIndex)] = stateIndex
end
oversizedState.modData.nested = { rejected = true }
local sanitizedState = PNC.Inventory.SanitizeItemState(oversizedState)
local sanitizedKeyCount = 0
for _, _ in pairs(sanitizedState.modData or {}) do
    sanitizedKeyCount = sanitizedKeyCount + 1
end
T.equal(sanitizedKeyCount, 64, "portable modData key bound")
T.equal(#sanitizedState.customName, 1024, "portable string bound")
T.equal(sanitizedState.unsupported, nil, "unsupported item state survived")
T.equal(sanitizedState.modData.nested, nil, "nested modData survived")

local record = {
    id = "npc_delta",
    identitySeed = 42,
    archetypeID = "Test",
    tacticalClass = "colonist",
    weaponMode = "melee",
    recruited = true,
    progression = { skillLevelDeltas = { Strength = 2 }, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}

local oldBase = PNC.Skills.GetBaseLevel(record, "Strength")
T.equal(PNC.Skills.GetLevel(record, "Strength"), math.min(10, oldBase + 2), "skill delta")
T.equal(PNC.Skills.GetLevel(record.id, "Strength"), 0, "skill lookup accepted record id")

local malformedProgress = {
    identitySeed = 42,
    archetypeID = "Test",
    tacticalClass = "colonist",
    weaponMode = "melee",
    progression = "legacy-invalid",
}
PNC.Skills.GetLevel(malformedProgress, "Strength")
T.equal(type(malformedProgress.progression), "table", "invalid progression was not normalized")
malformedProgress.progression.skillXP = 12
malformedProgress.progression.skillLevelDeltas = "invalid"
PNC.Skills.GetLevel(malformedProgress, "Strength")
T.equal(type(malformedProgress.progression.skillXP), "table", "invalid skill XP map was not normalized")
T.equal(type(malformedProgress.progression.skillLevelDeltas), "table", "invalid skill delta map was not normalized")

PNC.AuthoredSkillRecord = {
    id = "npc_authored_skill",
    identitySeed = 42,
    archetypeID = "Test",
    tacticalClass = "colonist",
    weaponMode = "melee",
    skillBaseLevels = { Strength = 10 },
    progression = { skillLevelDeltas = {}, skillXP = {} },
}
T.equal(PNC.Skills.GetBaseLevel(PNC.AuthoredSkillRecord, "Strength"), 10,
    "authored starting skill level")
T.equal(PNC.Skills.GetLevel(PNC.AuthoredSkillRecord, "Strength"), 10,
    "authored starting skill survives level lookup")

skillBias.Strength = { min = 5, max = 5 }
local newBase = PNC.Skills.GetBaseLevel(record, "Strength")
T.equal(PNC.Skills.GetLevel(record, "Strength"), math.min(10, newBase + 2), "skill automatic rebase")

local inventory = PNC.Inventory.CreateFromTemplate(record)
local seedOnly = PNC.Inventory.Serialize(record)
T.equal(seedOnly[2], "SEED_ONLY", "unchanged baseline persistence mode")
T.equal(seedOnly[5], nil, "seed-only inventory persisted a delta")
local bandageID
for id, item in pairs(inventory.items) do
    if item.templateKey == "tmpl:supply:medical_bandage" then bandageID = id end
end
T.truthy(bandageID, "stable template key missing")
T.truthy(PNC.Inventory.ApplyDelta(record, {
    { op = "remove", itemID = bandageID },
    { op = "add", item = { id = "loot_1", type = "Base.CustomLoot", container = "root" } },
}, "test"), "inventory delta failed")

local firstDelta = PNC.Inventory.BuildDeltaPayload(record, 0)
T.equal(firstDelta.inventoryRevision, 1, "first delta revision")
T.equal(#firstDelta.ops, 2, "first delta operation count")
T.equal(firstDelta.summary.itemCount, 1, "first delta summary item count")

T.truthy(PNC.Inventory.ApplyDelta(record, {
    { op = "update", itemID = "loot_1", stack = 3, cond = 0.75, ammoCount = 0 },
}, "test_update"), "inventory update failed")

local secondDelta = PNC.Inventory.BuildDeltaPayload(record, 1)
T.equal(secondDelta.inventoryRevision, 2, "second delta revision")
T.equal(#secondDelta.ops, 1, "second delta operation count")
local fullPayload = PNC.Inventory.BuildFullPayload(record)
T.equal(fullPayload.items.loot_1.stack, 3, "full payload stack")
T.equal(fullPayload.items.loot_1.cond, 0.75, "full payload condition")
T.equal(fullPayload.items.loot_1.ammoCount, 0, "full payload magazine state")
T.truthy(PNC.Inventory.ApplyDelta(record, {
    { op = "add", item = { id = "fallback_1", type = "Base.HuntingKnife", container = "root" } },
}, "test_fallback_add"), "fallback weapon add failed")
local equipped, equipReason = PNC.Inventory.EquipPrimary(record, "fallback_1", "test_equip")
T.equal(equipped, true, "primary equipment mutation")
T.equal(equipReason, "equipped_primary", "primary equipment mutation reason")
T.equal(record.inventory.equipped.primary, "fallback_1", "primary equipment slot")
T.equal(record.inventory.items.fallback_1.equipSlot, "primary", "primary item slot")
T.equal(PNC.Inventory.SetFavorite(
    record, "fallback_1", true, "test_favorite"
), true, "favorite mutation")
T.equal(record.inventory.items.fallback_1.fav, true, "favorite item state")
local equipDelta = PNC.Inventory.BuildDeltaPayload(record, 3)
T.equal(equipDelta.inventoryRevision, 5, "equipment delta revision")
T.equal(equipDelta.ops[1].op, "equip", "equipment delta operation")
T.equal(equipDelta.ops[1].itemID, "fallback_1", "equipment delta item")
T.equal(equipDelta.ops[2].op, "update", "favorite delta operation")
T.equal(equipDelta.ops[2].fav, true, "favorite delta value")
T.equal(equipDelta.equipment.primaryFullType, "Base.HuntingKnife",
    "delta carries authoritative equipment summary")
local locked, lockReason = PNC.Inventory.SetInteractionLocked(
    record,
    "loot_1",
    true,
    "quest_item",
    "test_interaction_lock"
)
T.equal(locked, true, "interaction lock mutation")
T.equal(lockReason, "interaction_locked", "interaction lock reason")
local lockDelta = PNC.Inventory.BuildDeltaPayload(record, 5)
T.equal(lockDelta.inventoryRevision, 6, "interaction lock delta revision")
T.equal(lockDelta.ops[1].op, "update", "interaction lock delta operation")
T.equal(lockDelta.ops[1].interactionLocked, true,
    "interaction lock delta state")
T.equal(lockDelta.ops[1].interactionLockReason, "quest_item",
    "interaction lock delta reason")
local weightState = PNC.Inventory.GetWeightState(record)
T.truthy(weightState.usedWeight > 0, "weight cache was not rebuilt")
T.truthy(weightState.remainingWeight >= 0, "remaining weight is invalid")

local identityCardID
for itemID, item in pairs(record.inventory.items) do
    if item.templateKey == "tmpl:identity_card:0" then
        identityCardID = itemID
        break
    end
end
T.equal(identityCardID, nil, "identity-card template stays metadata-only")
T.equal(PNC.Inventory.BuildFullPayload(record).identityMetadata.npcId, record.id,
    "identity metadata survives full payload construction")

local saved = PNC.Inventory.Serialize(record)
T.equal(saved[1], 2, "NPC inventory schema")
T.equal(saved[2], "BASELINE_DELTA", "NPC persistence mode")
T.equal(saved[4].generatorVersion, 1, "generator version")
T.equal(saved[5][1], 1, "core delta schema")

PNC.UniqueTemplateRecord = {
    id = "npc_unique_template",
    identitySeed = 77,
    archetypeID = "Test",
    tacticalClass = "colonist",
    weaponMode = "melee",
    recruited = true,
    inventoryTemplateRef = "unique:test:v1",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.UniqueTemplateInventory = PNC.Inventory.CreateFromTemplate(
    PNC.UniqueTemplateRecord
)
PNC.UniqueTemplateMoney = nil
for _, item in pairs(PNC.UniqueTemplateInventory.items) do
    if item.type == "Base.Money" then PNC.UniqueTemplateMoney = item end
end
T.truthy(PNC.UniqueTemplateMoney, "unique inventory template item missing")
T.equal(PNC.UniqueTemplateMoney.stack, 1000, "unique inventory template stack")
T.equal(PNC.UniqueTemplateMoney.templateKey, "tmpl:unique:money",
    "unique inventory template key")
PNC.UniqueLegacyBandage = nil
for _, item in pairs(PNC.UniqueTemplateInventory.items) do
    if item.type == "Base.Crowbar" then PNC.UniqueLegacyBandage = item end
end
T.truthy(PNC.UniqueLegacyBandage, "legacy unique inventory item missing")
T.equal(PNC.UniqueLegacyBandage.templateKey, "tmpl:unique:Base.Crowbar:1",
    "legacy unique inventory item receives one deterministic key")
T.equal(PNC.KeyWarningCount or 0, 0,
    "legacy template key repair does not emit a warning")
PNC.UniqueTemplateSaved = PNC.Inventory.Serialize(PNC.UniqueTemplateRecord)
T.equal(PNC.UniqueTemplateSaved[2], "SEED_ONLY", "unique unchanged baseline mode")
T.equal(PNC.UniqueTemplateSaved[4].templateRef, "unique:test:v1",
    "unique inventory template reference persisted")

PNC.CanonicalTemplateRecord = {
    id = "npc_canonical_template",
    identitySeed = 88,
    archetypeID = "Test",
    inventoryAuthority = "canonical",
    startingItems = {
        { key = "authored_pistol", type = "Base.Pistol", stack = 1 },
        { type = "Base.Bandage", stack = 1 },
    },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.CanonicalTemplateInventory = PNC.Inventory.CreateFromTemplate(
    PNC.CanonicalTemplateRecord
)
PNC.CanonicalAuthoredItem = nil
PNC.CanonicalLegacyItem = nil
for _, item in pairs(PNC.CanonicalTemplateInventory.items) do
    if item.type == "Base.Pistol" then PNC.CanonicalAuthoredItem = item end
    if item.type == "Base.Bandage" then PNC.CanonicalLegacyItem = item end
end
T.equal(PNC.CanonicalAuthoredItem.templateKey, "canonical:authored_pistol",
    "canonical authored key uses the shared template resolver")
T.equal(PNC.CanonicalLegacyItem.templateKey, "canonical:2",
    "canonical legacy item keeps its deterministic index key")

loadout.supplies[#loadout.supplies + 1] = {
    key = "new_template_item",
    type = "Base.NewTemplateItem",
    stack = 1,
    preferredContainer = "root",
}
local reloaded = {
    id = record.id,
    identitySeed = record.identitySeed,
    archetypeID = "Test",
    tacticalClass = "colonist",
    weaponMode = "melee",
    recruited = true,
    progression = record.progression,
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.Inventory.Deserialize(reloaded, saved)
local hasBandage = false
local hasLoot = false
local hasNewTemplate = false
for _, item in pairs(reloaded.inventory.items) do
    hasBandage = hasBandage or item.type == "Base.Bandage"
    hasLoot = hasLoot or item.type == "Base.CustomLoot"
    hasNewTemplate = hasNewTemplate or item.type == "Base.NewTemplateItem"
end
T.equal(hasBandage, false, "removed template item returned")
T.equal(hasLoot, true, "added item lost on rebase")
T.equal(hasNewTemplate, true, "new baseline item did not appear")
T.equal(reloaded.inventory.items.loot_1.stack, 3, "updated stack lost on rebase")
T.equal(reloaded.inventory.items.loot_1.ammoCount, 0, "magazine state lost on rebase")
T.equal(reloaded.inventory.equipped.primary, "fallback_1", "equipped primary lost on rebase")
T.equal(reloaded.inventory.items.fallback_1.equipSlot, "primary", "equipped item slot lost on rebase")
T.equal(reloaded.inventory.items.fallback_1.fav, true, "favorite item lost on rebase")
T.equal(reloaded.inventory.items.loot_1.interactionLocked, true,
    "interaction lock lost on rebase")
T.equal(reloaded.inventory.items.loot_1.interactionLockReason, "quest_item",
    "interaction lock reason lost on rebase")
local reloadedCard = PNC.Inventory.Internal.findItemByTemplateKey(
    reloaded.inventory,
    "tmpl:identity_card:0"
)
T.equal(reloadedCard, nil,
    "identity card is not reintroduced during inventory rebase")
T.equal(PNC.Inventory.BuildFullPayload(reloaded).identityMetadata.npcId, reloaded.id,
    "identity metadata survives inventory rebase")

do
local malformedSource = {
    id = "npc_invalid_core_source",
    identitySeed = 501,
    archetypeID = "Test",
    tacticalClass = "colonist",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
    inventoryPersistenceMode = "FULL",
}
local malformedSave = PNC.Inventory.Serialize(malformedSource)
T.equal(malformedSave[2], "FULL", "malformed Core save fixture mode")
T.truthy(type(malformedSave[3]) == "table"
    and type(malformedSave[3][2]) == "table",
    "malformed Core save fixture has expected envelope")
malformedSave[3][2][5] = 1
local malformedTarget = {
    id = "npc_invalid_core_save",
    identitySeed = 501,
    archetypeID = "Test",
    tacticalClass = "colonist",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
    inventory = { marker = true },
}
local previousMalformedInventory = malformedTarget.inventory
local bridgeOk, bridgeInventory, bridgeReason = pcall(
    PNC.Inventory.CoreBridge.deserialize,
    malformedTarget,
    malformedSave[3]
)
T.truthy(bridgeOk, "malformed Core save raised through the bridge")
T.equal(bridgeInventory, nil, "malformed Core save was accepted")
T.equal(bridgeReason, "npc_inventory_core_deserialize_failed",
    "malformed Core save failure reason")
T.equal(malformedTarget.inventory, previousMalformedInventory,
    "malformed Core save changed the existing inventory")
local malformedMetadataSave = PNC.Inventory.Serialize(malformedSource)
malformedMetadataSave[3][3][1] = nil
local metadataOk, metadataInventory, metadataReason = pcall(
    PNC.Inventory.CoreBridge.deserialize,
    malformedTarget,
    malformedMetadataSave[3]
)
T.truthy(metadataOk, "missing Core metadata raised through the bridge")
T.equal(metadataInventory, nil, "missing Core metadata was accepted")
T.equal(metadataReason, "npc_inventory_metadata_missing",
    "missing Core metadata failure reason")
T.equal(malformedTarget.inventory, previousMalformedInventory,
    "missing Core metadata changed the existing inventory")
local deserializeOk, fallbackInventory = pcall(
    PNC.Inventory.Deserialize,
    malformedTarget,
    malformedSave
)
T.truthy(deserializeOk, "malformed Core save raised through inventory restore")
T.truthy(fallbackInventory and type(fallbackInventory.items) == "table"
    and malformedTarget.inventory == fallbackInventory,
    "malformed Core save did not fall back to a valid template inventory")
end

do
    local malformedDeltaSave = PNC.Core.DeepCopy(saved)
    local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
    local upserts = malformedDeltaSave[5][3]
    local upsert = type(upserts) == "table" and upserts[1] or nil
    local coreRecord = type(upsert) == "table" and upsert[2] or nil
    T.truthy(type(coreRecord) == "table",
        "baseline delta fixture has a core item upsert")
    if type(coreRecord) == "table" then
        coreRecord[C.FLAGS] = C.FLAG_MOD_DATA
        coreRecord[C.STATE] = { 1 }
        local malformedDeltaTarget = {
            id = "npc_invalid_delta_save",
            identitySeed = record.identitySeed,
            archetypeID = "Test",
            tacticalClass = "colonist",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        local deltaRestoreOk, fallback = pcall(
            PNC.Inventory.Deserialize,
            malformedDeltaTarget,
            malformedDeltaSave
        )
        T.truthy(deltaRestoreOk,
            "malformed baseline delta raised through inventory restore")
        T.truthy(fallback and type(fallback.items) == "table"
            and malformedDeltaTarget.inventory == fallback,
            "malformed baseline delta did not fall back to a template")
        local fallbackHasCustomLoot = false
        for _, item in pairs(fallback and fallback.items or {}) do
            if item.type == "Base.CustomLoot" then fallbackHasCustomLoot = true end
        end
        T.falsy(fallbackHasCustomLoot,
            "partial baseline delta leaked into the fallback inventory")
    end

    local malformedShapes = {
        { field = 2, value = true, name = "removed list is scalar" },
        { field = 3, value = true, name = "upsert list is scalar" },
        { field = 3, value = { true }, name = "upsert row is scalar" },
    }
    for i = 1, #malformedShapes do
        local shape = malformedShapes[i]
        local malformedShapeSave = PNC.Core.DeepCopy(saved)
        malformedShapeSave[5][shape.field] = shape.value
        local malformedShapeTarget = {
            id = "npc_invalid_delta_shape_" .. tostring(i),
            identitySeed = record.identitySeed,
            archetypeID = "Test",
            tacticalClass = "colonist",
            progression = { skillLevelDeltas = {}, skillXP = {} },
            equipment = { worn = {}, attached = {} },
            runtime = {},
        }
        local restoreOk, fallbackInventory = pcall(
            PNC.Inventory.Deserialize,
            malformedShapeTarget,
            malformedShapeSave
        )
        T.truthy(restoreOk, "malformed delta " .. shape.name .. " raised")
        T.truthy(fallbackInventory
            and type(fallbackInventory.items) == "table"
            and malformedShapeTarget.inventory == fallbackInventory,
            "malformed delta " .. shape.name .. " did not use template fallback")
    end
end

isServer = function() return false end
isClient = function() return false end
isDebugEnabled = function() return true end
local modData = {}
ModData = { getOrCreate = function(key)
    modData[key] = modData[key] or {}
    return modData[key]
end }
local depositRecord = {
    id = "npc_storage_delta",
    identitySeed = 99,
    archetypeID = "Test",
    tacticalClass = "neutral",
    weaponMode = "melee",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.Inventory.CreateFromTemplate(depositRecord)
local depositBandageID
for itemID, compact in pairs(depositRecord.inventory.items) do
    if compact.templateKey == "tmpl:supply:medical_bandage" then
        depositBandageID = itemID
    end
end
PNC.Registry = {
    Get = function(id) return id == depositRecord.id and depositRecord or nil end,
    GetLiveZombie = function() return nil end,
    MarkDirty = function() end,
}
PNC.Factions = { GetPlayerFaction = function() return { id = "faction_a" } end }
PNC.Communities = { GetForFaction = function()
    return {{ id = "colony_a", status = "active" }}
end }
local StorageService = require "PNC/Colony/Storage/ColonyStorageService/PNC_ColonyStorageService"
local deposited, depositReason = StorageService.RequestNPCDeposit({
    getUsername = function() return "tester" end,
    getAccessLevel = function() return "" end,
}, {
    requestId = "npc-storage:1",
    npcId = depositRecord.id,
    itemID = depositBandageID,
    quantity = 1,
    inventoryRevision = depositRecord.inventory.revision,
})
T.equal(deposited, true, "abstract NPC storage deposit")
T.equal(depositReason, "deposited", "abstract NPC deposit reason")
T.equal(depositRecord.inventory.items[depositBandageID].stack, 1,
    "baseline NPC sparse removal")
T.equal(depositRecord.inventory.persistenceMode, "BASELINE_DELTA",
    "baseline NPC persistence mode after deposit")
local depositedPersistence = PNC.Inventory.Serialize(depositRecord)
T.equal(depositedPersistence[2], "BASELINE_DELTA",
    "storage deposit forced full NPC persistence")
local factionStorage = PNC.ColonyStorageRepository.GetPrimary("faction_a")
T.equal(factionStorage.inventory:getLogicalItemCount(), 1,
    "NPC deposit missing from faction storage")

local function javaList(values)
    return { size = function() return #values end,
        get = function(_, index) return values[index + 1] end }
end
local function nativeItem(fullType)
    local item = { fullType = fullType, modData = {}, weight = 0.1 }
    local dualFood = fullType == "Mod.FoodApple"
    local replacementFood = fullType == "Base.PanFood"
    local food = dualFood or fullType == "Base.Apple"
        or fullType == "Base.FractionalApple"
        or replacementFood
        or string.find(fullType, "Mod.Food", 1, true) == 1
    local water = fullType == "Base.WaterBottle"
        or string.find(fullType, "Mod.Water", 1, true) == 1
    item.isFood = food
    item.isDrainable = water
    item.usedDelta = water and 1 or nil
    if water then
        local amount = 1
        local primary = {
            getFluidTypeString = function() return "Water" end,
            getFluidType = function() return "Water" end,
        }
        local container = {
            getAmount = function() return amount end,
            getCapacity = function() return 1 end,
            isInputLocked = function() return false end,
            canPlayerEmpty = function() return true end,
            getRainCatcher = function() return 0 end,
            getPrimaryFluid = function() return primary end,
            getSpecificFluidAmount = function() return amount end,
            isEmpty = function() return amount <= 0 end,
            removeFluid = function(_, value)
                amount = math.max(0, amount - value)
                return { release = function() end }
            end,
        }
        function item:getFluidContainer() return container end
    end
    function item:getFullType() return self.fullType end
    function item:getCondition() return self.condition end
    function item:getConditionMax() return 10 end
    function item:setCondition(value) self.condition = value end
    function item:getUsedDelta() return self.usedDelta end
    function item:setUsedDelta(value) self.usedDelta = value end
    function item:getCount() return self.count or 1 end
    function item:setCount(value) self.count = value end
    function item:IsDrainable() return self.usedDelta ~= nil end
    function item:isFavorite() return self.favorite == true end
    function item:setFavorite(value) self.favorite = value end
    function item:isCustomName() return self.customName ~= nil end
    function item:getName() return self.customName end
    function item:setName(value) self.customName = value end
    function item:getModData() return self.modData end
    function item:getActualWeight() return self.weight end
    function item:getWeight() return self.weight end
    function item:setActualWeight(value) self.weight = value end
    function item:getCurrentAmmoCount() return self.ammoCount end
    function item:setCurrentAmmoCount(value) self.ammoCount = value end
    function item:getHungerChange()
        if fullType == "Base.FractionalApple" then return -0.15 end
        if replacementFood then return -0.80 end
        return food and -0.20 or 0
    end
    function item:getThirstChange()
        return dualFood and -0.10 or water and -0.15 or 0
    end
    function item:getUseDelta() return water and 0.25 or 0 end
    function item:getReplaceOnUse()
        return replacementFood and "Base.Pan" or nil
    end
    function item:getCalories()
        return replacementFood and 720 or nil
    end
    function item:getCarbohydrates()
        return replacementFood and 72 or nil
    end
    function item:getProteins()
        return replacementFood and 18 or nil
    end
    function item:getLipids()
        return replacementFood and 36 or nil
    end
    function item:isWaterSource() return water end
    function item:isBandage() return fullType == "Base.Bandage" end
    function item:getAge() return self.age or 0 end
    function item:getOffAge() return food and 5 or nil end
    function item:getOffAgeMax() return food and 10 or nil end
    function item:isCooked() return false end
    function item:isBurnt() return false end
    function item:isFrozen() return false end
    function item:getFreezingTime() return 0 end
    return item
end
InventoryItemFactory = { CreateItem = nativeItem }
local liveItems = {}
local liveContainer = {}
function liveContainer:getItems() return javaList(liveItems) end
function liveContainer:AddItem(item) liveItems[#liveItems + 1] = item return item end
function liveContainer:DoRemoveItem(item)
    for i = #liveItems, 1, -1 do if liveItems[i] == item then table.remove(liveItems, i) return end end
end
local body = { getInventory = function() return liveContainer end }
do
    local rollAppearance = PNC.Identity.RollAppearance
    local areExclusive = PNC.Identity.Appearance.AreExclusive
    PNC.Identity.RollAppearance = function()
        return { outfitItemSpecs = {
            { type = "Base.Hat_BaseballCap", wornSlot = "Hat" },
            { type = "Base.HoodieUP_WhiteTINT", wornSlot = "SweaterHat" },
        } }
    end
    PNC.Identity.Appearance.AreExclusive = function(first, second)
        return first == "SweaterHat" and second == "Hat"
    end
    local npc = { id = "npc_wardrobe", identitySeed = 42, archetypeID = "Test" }
    local wardrobe = assert(PNC.Inventory.CreateFromTemplate(npc))
    PNC.Identity.RollAppearance = rollAppearance
    PNC.Identity.Appearance.AreExclusive = areExclusive
    T.falsy(wardrobe.worn.Hat, "conflicting hat has no worn slot")
    T.truthy(wardrobe.worn.SweaterHat, "compatible hood is worn")
    T.truthy(PNC.Inventory.MaterializeLooseInventory(npc, body),
        "wardrobe projects into the live inventory")
    local carried = 0
    for _, item in ipairs(liveItems) do
        if item.fullType == "Base.Hat_BaseballCap" then
            carried = carried + 1
        end
        T.falsy(item.fullType == "Base.HoodieUP_WhiteTINT",
            "worn hoodie uses the separate equipment projection")
    end
    T.equal(carried, 1, "conflicting hat is physically carried exactly once")
    liveItems = {}
end
T.truthy(PNC.Inventory.MaterializeLooseInventory(reloaded, body),
    "abstract inventory did not materialize")
local physicalLoot = false
for i = 1, #liveItems do physicalLoot = physicalLoot or liveItems[i].fullType == "Base.CustomLoot" end
T.equal(physicalLoot, true, "loose item missing from live physical inventory")
local physicalFailureProbe = {
    originalEnsure = PNC.Inventory.EnsureRecordInventory,
    originalRefresh = PNC.Inventory.CoreBridge.refreshCanonical,
}
PNC.Inventory.EnsureRecordInventory = function(value) return value.inventory end
PNC.Inventory.CoreBridge.refreshCanonical = function()
    return nil, "snapshot_encode_failed"
end
physicalFailureProbe.ok, physicalFailureProbe.reason =
    PNC.Inventory.MaterializeLooseInventory(
    reloaded,
    body
)
PNC.Inventory.CoreBridge.refreshCanonical = physicalFailureProbe.originalRefresh
PNC.Inventory.EnsureRecordInventory = physicalFailureProbe.originalEnsure
T.equal(physicalFailureProbe.ok, false, "canonical snapshot failure is reported")
T.equal(physicalFailureProbe.reason, "snapshot_encode_failed",
    "canonical snapshot failure reason is preserved")
local revisionBeforeCapture = reloaded.inventory.revision
T.truthy(PNC.Inventory.CaptureLooseInventory(reloaded, body),
    "live inventory did not abstract")
T.truthy(reloaded.inventory.revision > revisionBeforeCapture,
    "physical capture did not create a durable inventory revision")
local capturedLoot = false
for _, item in pairs(reloaded.inventory.items) do
    capturedLoot = capturedLoot or item.type == "Base.CustomLoot"
end
T.equal(capturedLoot, true, "physical item missing after abstraction")
T.equal(reloaded.inventory.equipped.primary, "fallback_1",
    "physical round trip lost equipped item")

local liveRecord = {
    id = "npc_storage_live",
    identitySeed = 123,
    archetypeID = "Test",
    tacticalClass = "neutral",
    weaponMode = "melee",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.Inventory.CreateFromTemplate(liveRecord)
local liveBandageID
for itemID, compact in pairs(liveRecord.inventory.items) do
    if compact.templateKey == "tmpl:supply:medical_bandage" then
        liveBandageID = itemID
    end
end
local transferItems = {}
local transferContainer = {}
function transferContainer:getItems() return javaList(transferItems) end
function transferContainer:AddItem(item)
    transferItems[#transferItems + 1] = item
    return item
end
function transferContainer:DoRemoveItem(item)
    for index = #transferItems, 1, -1 do
        if transferItems[index] == item then
            table.remove(transferItems, index)
            return true
        end
    end
    return false
end
local transferBody = { getInventory = function() return transferContainer end }
T.truthy(PNC.Inventory.MaterializeLooseInventory(liveRecord, transferBody),
    "live NPC inventory did not materialize")
local physicalBefore = #transferItems
PNC.Registry.Get = function(id)
    return id == liveRecord.id and liveRecord or nil
end
PNC.Registry.GetLiveZombie = function(id)
    return id == liveRecord.id and transferBody or nil
end
local liveDeposited, liveReason = StorageService.RequestNPCDeposit({
    getUsername = function() return "tester" end,
    getAccessLevel = function() return "" end,
}, {
    requestId = "npc-storage:live",
    npcId = liveRecord.id,
    itemID = liveBandageID,
    quantity = 1,
    inventoryRevision = liveRecord.inventory.revision,
})
T.equal(liveDeposited, true, "live NPC storage deposit")
T.equal(liveReason, "deposited", "live NPC deposit reason")
T.equal(#transferItems, physicalBefore - 1,
    "live physical adapter did not remove item")
T.equal(liveRecord.inventory.items[liveBandageID].stack, 1,
    "live compact overlay did not track removal")
T.equal(PNC.Inventory.Serialize(liveRecord)[2], "BASELINE_DELTA",
    "live NPC deposit promoted persistence to FULL")

local repairRecord = {
    id = "npc_storage_live_repair",
    identitySeed = 456,
    archetypeID = "Test",
    tacticalClass = "neutral",
    weaponMode = "melee",
    progression = { skillLevelDeltas = {}, skillXP = {} },
    equipment = { worn = {}, attached = {} },
    runtime = {},
}
PNC.Inventory.CreateFromTemplate(repairRecord)
local repairBandageID
for itemID, compact in pairs(repairRecord.inventory.items) do
    if compact.templateKey == "tmpl:supply:medical_bandage" then
        repairBandageID = itemID
    end
end
local repairItems = {}
local repairContainer = {}
function repairContainer:getItems() return javaList(repairItems) end
function repairContainer:AddItem(value)
    repairItems[#repairItems + 1] = value
    return value
end
function repairContainer:DoRemoveItem(value)
    for index = #repairItems, 1, -1 do
        if repairItems[index] == value then
            table.remove(repairItems, index)
            return true
        end
    end
    return false
end
local repairBody = { getInventory = function() return repairContainer end }
PNC.Registry.Get = function(id)
    return id == repairRecord.id and repairRecord or nil
end
PNC.Registry.GetLiveZombie = function(id)
    return id == repairRecord.id and repairBody or nil
end
local transactionLogs = {}
PNC.Core.LogInfo = function(message)
    transactionLogs[#transactionLogs + 1] = message
end
local repairedDeposit, repairedReason = StorageService.RequestNPCDeposit({
    getUsername = function() return "tester" end,
    getAccessLevel = function() return "" end,
}, {
    requestId = "npc-storage:repair",
    npcId = repairRecord.id,
    itemID = repairBandageID,
    quantity = 1,
    inventoryRevision = repairRecord.inventory.revision,
    transactionLogging = true,
})
T.equal(repairedDeposit, true, "missing live mirror storage deposit")
T.equal(repairedReason, "deposited", "missing live mirror deposit reason")
T.equal(#repairItems, 0, "live mirror repair leaked a physical item")
T.equal(#transactionLogs, 1, "committed transaction was not logged once")
T.truthy(string.find(transactionLogs[1], "outcome=commit", 1, true),
    "transaction log omitted commit outcome")
T.truthy(string.find(transactionLogs[1], "mirror_shortfall=1", 1, true),
    "transaction log omitted live mirror shortfall")
local rejectedDeposit = StorageService.RequestNPCDeposit({
    getUsername = function() return "tester" end,
    getAccessLevel = function() return "" end,
}, {
    requestId = "npc-storage:missing",
    npcId = repairRecord.id,
    itemID = "missing",
    quantity = 1,
    inventoryRevision = repairRecord.inventory.revision,
    transactionLogging = true,
})
T.equal(rejectedDeposit, false, "missing item transaction was not rejected")
T.equal(#transactionLogs, 2, "rejected transaction was not logged once")
T.truthy(string.find(transactionLogs[2], "outcome=reject", 1, true),
    "transaction log omitted rejection outcome")
StorageService.RequestNPCDeposit({
    getUsername = function() return "tester" end,
    getAccessLevel = function() return "" end,
}, {
    requestId = "npc-storage:logging-off",
    npcId = repairRecord.id,
    itemID = "missing",
    quantity = 1,
    inventoryRevision = repairRecord.inventory.revision,
})
T.equal(#transactionLogs, 2,
    "disabled transaction logging still emitted output")

-- Needs -> supply -> inventory -> use vertical slice.
PNC.Core.Now = function() return 0 end
PNC.Core.IsAuthority = function() return true end
PNC.Core.LogRecordDebug = function() end
PNC.Const.BANDAGE_TYPE = "Base.Bandage"
PNC.Const.BANDAGE_TYPES = { "Base.Bandage" }
getGameTime = function()
    return { getWorldAgeHours = function() return 100 end }
end
T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsStateCodec.lua")
T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
T.load(SHARED_ROOT .. "PNC/Core/Needs/PNC_NeedsUtils.lua")
T.load(SERVER_ROOT .. "PNC/Needs/PNC_NeedsRepository.lua")
T.load(SERVER_ROOT .. "PNC/Needs/PNC_IndividualNeeds.lua")
require "PNC/Supply/PNC_SupplyRequest"
require "PNC/Supply/PNC_SupplyMetrics"
require "PNC/Supply/PNC_ItemUtility"
local fractionalTypeID = PsychopatzCore.Inventory.getItemTypeId(
    "Base.FractionalApple", true
)
local fractionalProfile = PNC.ItemUtility.GetStatic(
    fractionalTypeID, "Base.FractionalApple"
)
T.equal(fractionalProfile.hunger, 0.15,
    "native fractional hunger utility preservation")
local savedCreateItem = InventoryItemFactory.CreateItem
local savedScriptManager = getScriptManager
InventoryItemFactory.CreateItem = function() return nil end
getScriptManager = function()
    return { getItem = function(_, fullType)
        if fullType ~= "Base.ScriptScaleFood" then return nil end
        return {
            getHungerChange = function() return -15 end,
            getThirstChange = function() return 5 end,
            getCalories = function() return 720 end,
            getTypeString = function() return "Food" end,
        }
    end }
end
local scriptScaleTypeID = PsychopatzCore.Inventory.getItemTypeId(
    "Base.ScriptScaleFood", true
)
local scriptScaleProfile = PNC.ItemUtility.GetStatic(
    scriptScaleTypeID, "Base.ScriptScaleFood"
)
T.truthy(math.abs(scriptScaleProfile.hunger - 0.15) < 0.000001,
    "script hunger percentage was not normalized")
T.truthy(math.abs(scriptScaleProfile.negativeThirst - 0.05) < 0.000001,
    "script thirst percentage was not normalized")
T.equal(scriptScaleProfile.calories, 720,
    "script calories were incorrectly normalized")
InventoryItemFactory.CreateItem = savedCreateItem
getScriptManager = savedScriptManager
require "PNC/Supply/PNC_SupplyIndex"
require "PNC/Supply/PNC_SupplySelector"
require "PNC/Supply/PNC_StorageAccessPolicy"
require "PNC/Supply/PNC_SupplyInventory"
require "PNC/Journals/PNC_JournalRoutes"
require "PNC/Supply/PNC_NPCSupplyService"
require "PNC/Needs/PNC_NeedSupplyBridge"

local fluidOps, fluidRemaining =
    PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
        id = "abstract_water", type = "Base.WaterBottle", stack = 1,
        itemState = {
            fluidAmount = 1, fluidCapacity = 1,
            fluidPrimaryType = "Water",
            fluids = { { type = "Water", amount = 1 } },
        },
    }, { hydration = true, useDelta = 0.25 })
T.near(fluidRemaining, 0.75, 0.000001,
    "abstract hydration keeps remaining uses")
T.near(fluidOps[1].itemState.fluidAmount, 0.75, 0.000001,
    "abstract hydration drains fluid amount")
T.near(fluidOps[1].itemState.fluids[1].amount, 0.75, 0.000001,
    "abstract hydration drains mixture component")

PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
PNC._testFoodOps, PNC._testFoodRemaining, PNC._testFoodUnused,
    PNC._testFoodFraction =
    PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
        id = "fractional_food", type = "Base.FractionalApple", stack = 1,
        uses = 1,
    }, { food = true, hydration = false, useDelta = 0.25,
        resourceKind = "FOOD" })
T.equal(PNC._testFoodRemaining, 0,
    "food consumption depletes the complete remaining item")
T.equal(PNC._testFoodOps[1].op, "remove",
    "food consumption did not remove the complete food item")
T.near(PNC._testFoodFraction, 1, 0.000001,
    "food consumption reports the complete remaining portion")
local partialDescriptor = PNC.ItemUtility.Internal.Describe({
    food = true, hydration = false, hunger = 0.40, thirst = 0,
    negativeThirst = 0, calories = 720, carbohydrates = 72,
    proteins = 18, lipids = 36, useDelta = 0.25, maxUsedDelta = 1,
}, { usedDelta = 0.50 })
T.near(partialDescriptor.remainingFraction, 0.50, 0.000001,
    "partially eaten food did not expose its remaining fraction")
T.near(partialDescriptor.hunger, 0.20, 0.000001,
    "partially eaten food still awarded full hunger relief")
T.near(partialDescriptor.calories, 360, 0.000001,
    "partially eaten food still awarded full calories")
local staleNutritionDescriptor = PNC.ItemUtility.Internal.Describe({
    food = true, hydration = false, hunger = 0.40, thirst = 0,
    negativeThirst = 0, calories = 720, carbohydrates = 72,
    proteins = 18, lipids = 36, useDelta = 0.25, maxUsedDelta = 1,
}, { usedDelta = 0.50, calories = 720, carbohydrates = 72,
    proteins = 18, lipids = 36 })
T.near(staleNutritionDescriptor.calories, 360, 0.000001,
    "stale full nutrition metadata bypassed the remaining fraction")
do
local cookedDescriptor = PNC.ItemUtility.Internal.Describe({
    food = true, hydration = false, hunger = 0.40, thirst = 0,
    negativeThirst = 0, calories = 720, useDelta = 0,
}, { cooked = true, hungChange = -0.40 })
T.near(cookedDescriptor.hunger, 0.52, 0.000001,
    "cooked food metadata did not increase hunger relief")
local rottenDescriptor = PNC.ItemUtility.Internal.Describe({
    food = true, hydration = false, hunger = 0.40, thirst = 0,
    negativeThirst = 0, calories = 720, offAge = 1, offAgeMax = 2,
    useDelta = 0,
}, { age = 2, hungChange = -0.40 })
T.near(rottenDescriptor.hunger, 0.40 / 2.2, 0.000001,
    "rotten food metadata did not reduce hunger relief")
end
PNC._testBurntEffect = PNC.SupplyInventoryInternal.BuildConsumptionEffect({
    hunger = 0.40, thirst = 0, calories = 100,
    carbohydrates = 20, proteins = 10, lipids = 5,
    burnt = true, fullType = "Base.FractionalApple",
}, 0.25)
T.near(PNC._testBurntEffect.hunger, 0.02, 0.000001,
    "burnt food hunger is reduced to one fifth after partial use")
T.near(PNC._testBurntEffect.calories, 5, 0.000001,
    "burnt food calories are reduced to one fifth after partial use")
PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
PNC._testSimpleEffect = PNC.SupplyInventoryInternal.BuildConsumptionEffect({
    hunger = 0.40, thirst = 0, calories = 100,
    carbohydrates = 20, proteins = 10, lipids = 5,
    burnt = true,
}, 1)
T.near(PNC._testSimpleEffect.hunger, 0.08, 0.000001,
    "simple mode still applies the burnt food multiplier")
T.equal(PNC._testSimpleEffect.calories, 0,
    "simple mode avoids detailed nutrition work")

PsychopatzCore.Inventory.getItemTypeId("Base.WaterBottle", true)
local directWaterProbe = InventoryItemFactory.CreateItem("Base.WaterBottle")
T.truthy(directWaterProbe, "water factory probe was unavailable")
T.truthy(directWaterProbe.getFluidContainer,
    "water factory probe lacked a fluid container")
local waterDefinition = PNC.Inventory.GetItemDefinitionState("Base.WaterBottle")
T.truthy(waterDefinition, "default water definition was not resolved")
T.equal(waterDefinition.fluidAmount, 1,
    "default water definition did not expose its fluid amount")
local defaultDescriptor = PNC.ItemUtility.DescribeNPCItem({
    id = "default_water", type = "Base.WaterBottle", stack = 1,
})
T.equal(defaultDescriptor.hydration, true,
    "metadata-free default water was not usable for hydration")
local emptyDescriptor = PNC.ItemUtility.DescribeNPCItem({
    id = "empty_water", type = "Base.WaterBottle", stack = 1,
    itemState = { fluidAmount = 0 },
})
T.equal(emptyDescriptor.hydration, false,
    "explicitly empty water was still usable for hydration")
local defaultFluidOps, defaultFluidRemaining =
    PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
        id = "default_water", type = "Base.WaterBottle", stack = 1,
    }, defaultDescriptor)
T.near(defaultFluidRemaining, 0.75, 0.000001,
    "default fluid consumption used the definition use delta")
T.near(defaultFluidOps[1].itemState.fluidAmount, 0.75, 0.000001,
    "default fluid consumption did not materialize a sparse amount delta")
T.equal(defaultFluidOps[1].itemState.fluids, nil,
    "default fluid consumption stored a redundant single-fluid list")

PNC.Skills = PNC.Skills or {}
PNC.Skills.AddXP = function() end
PNC.NPCWounds = {
    Bandage = function(record, partID)
        record.bandagedPart = partID
        return true, "bandaged"
    end,
    FindTreatableWound = function() return "ForeArm_L", { damage = 5 } end,
}
T.load(SHARED_ROOT .. "PNC/Core/Health/PNC_Treatment.lua")

local supplyTestOriginalSupplies = loadout.supplies
loadout.supplies = {}
local supplyRecords = {}
local supplyBodies = {}
PNC.Registry.Get = function(id) return supplyRecords[id] end
PNC.Registry.GetLiveZombie = function(id) return supplyBodies[id] end
PNC.Registry.MarkDirty = function() end
local supplyFaction = { id = "supply_faction" }
local supplyCommunity = {
    id = "supply_colony", factionID = supplyFaction.id, status = "active",
    home = { x = 10, y = 10, z = 0, radius = 20 }, memberIDs = {},
}
PNC.Factions.GetNPCFaction = function(id)
    return supplyCommunity.memberIDs[id] and supplyFaction or nil
end
PNC.Communities.GetNPCCommunity = function(id)
    return supplyCommunity.memberIDs[id] and supplyCommunity or nil
end

local supplySerial = 0
local function supplyNPC(id, options)
    options = options or {}
    supplySerial = supplySerial + 1
    local savedSupplies = loadout.supplies
    if options.emptyBaseline then loadout.supplies = {} end
    local value = {
        id = id, identitySeed = 1000 + supplySerial, archetypeID = "Test",
        name = id,
        tacticalClass = "colonist", recruited = true, alive = true,
        x = 10, y = 10, z = 0,
        progression = { skillLevelDeltas = {}, skillXP = {} },
        equipment = { worn = {}, attached = {} }, runtime = {},
    }
    PNC.Inventory.CreateFromTemplate(value)
    loadout.supplies = savedSupplies
    supplyRecords[id] = value
    supplyCommunity.memberIDs[id] = true
    PNC.IndividualNeeds.Ensure(value, {
        hunger = options.hunger or 0.30,
        thirst = options.thirst or 0.30,
        fatigue = 0,
    })
    return value
end

local supplyStorage = PNC.ColonyStorageRepository.GetPrimary(
    supplyFaction.id, supplyCommunity.id
)
supplyStorage.inventory:clear()
local SupplyService = PNC.NPCSupplyService
local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

-- The facility food route must be able to consume the exact item selected by
-- its assignment, using the same physical inventory transaction as normal
-- supply fulfillment.
do
local exactFoodNPC = supplyNPC("supply_exact_food", {
    emptyBaseline = true, hunger = 0.65,
})
T.truthy(PNC.Inventory.AddItems(exactFoodNPC, {
    { type = "Base.Apple", stack = 1 },
}, "root", "test_exact_food"))
local exactFoodID
for itemID, item in pairs(exactFoodNPC.inventory.items) do
    if item.type == "Base.Apple" then exactFoodID = itemID end
end
T.truthy(exactFoodID, "exact food test item was not indexed")
local exactFoodBefore = PNC.IndividualNeeds.Get(exactFoodNPC, "hunger")
local exactFoodOK, exactFoodReason, exactFoodEffect =
    SupplyService.ConsumePersonalItem(
        exactFoodNPC, exactFoodID, 0.55, "FOOD")
T.equal(exactFoodOK, true,
    "exact personal food consumption failed: " .. tostring(exactFoodReason))
T.equal(exactFoodEffect.fullType, "Base.Apple",
    "exact personal food transaction consumed the wrong item type")
T.falsy(exactFoodNPC.inventory.items[exactFoodID],
    "exact personal food item remained in the physical inventory")
T.truthy(PNC.IndividualNeeds.Get(exactFoodNPC, "hunger") < exactFoodBefore,
    "exact personal food transaction did not apply hunger relief")
end

-- Food relief beyond visible hunger is retained as a persistent satiation
-- reserve, then consumed by passive hunger increase before the visible stat.
do
local overflowNPC = supplyNPC("supply_hunger_overflow", {
    emptyBaseline = true, hunger = 0.20,
})
local overflowEffect = {
    hunger = 0.75, thirst = 0, calories = 0,
}
PNC.IndividualNeeds.Commands.ApplyFood(
    overflowNPC, overflowEffect, "test_overflow_food")
T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0,
    0.000001, "food relief did not clear visible hunger")
T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0.55,
    0.000001, "food relief overflow was discarded")
PNC.IndividualNeeds.IncreaseHunger(overflowNPC, 0.25,
    "test_overflow_drain")
T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0,
    0.000001, "passive hunger bypassed satiation reserve")
T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0.30,
    0.000001, "passive hunger did not consume reserve first")
PNC.IndividualNeeds.IncreaseHunger(overflowNPC, 0.40,
    "test_overflow_release")
T.near(PNC.IndividualNeeds.Get(overflowNPC, "hunger"), 0.10,
    0.000001, "visible hunger did not resume after reserve depletion")
T.near(PNC.IndividualNeeds.GetHungerOverflow(overflowNPC), 0,
    0.000001, "hunger reserve remained after depletion")
end

do
local encodedNeeds = PNC.NeedsStateCodec.Encode({
    overflow = {
        needs = { hunger = 0, thirst = 0, fatigue = 0 },
        hungerOverflow = 0.55,
    },
}, 100)
local decodedNeeds = PNC.NeedsStateCodec.Decode(encodedNeeds)
T.near(decodedNeeds.overflow.hungerOverflow, 0.55, 0.001,
    "hunger overflow was not persisted")
local oldShape = PNC.NeedsStateCodec.Decode({
    v = PNC.NeedsStateCodec.VERSION, at = 0,
    n = { legacy = { 0, 0, 0, 0, 0, nil, nil, 0, 0, 0, 0 } },
})
T.equal(oldShape.legacy.hungerOverflow, 0,
    "old needs records did not default hunger overflow to zero")
end

-- Build 42 uses Base.WaterBottle; the old Full/Empty names are model names.
-- Existing compact records are migrated when their inventory is hydrated.
local legacyWaterNPC = supplyNPC(
    "supply_legacy_water", { emptyBaseline = true }
)
T.truthy(PNC.Inventory.AddItems(legacyWaterNPC, {
    { type = "Base.WaterBottleFull", stack = 1 },
}, "root", "test_legacy_water_alias"))
local migratedWater
for _, compact in pairs(legacyWaterNPC.inventory.items) do
    if compact.type == "Base.WaterBottle" then migratedWater = compact end
end
T.truthy(migratedWater, "legacy water alias was not normalized on creation")
migratedWater.type = "Base.WaterBottleEmpty"
PNC.Inventory.EnsureRecordInventory(legacyWaterNPC)
T.equal(migratedWater.type, "Base.WaterBottle",
    "legacy water alias was not normalized during hydration")

-- Storage is virtual while colony bases have no physical implementation. The
-- same centralized policy can later enable the already-supported home check.
local remoteNPC = supplyNPC("supply_remote", { emptyBaseline = true })
remoteNPC.x, remoteNPC.y = 1000, 1000
local remoteStorage, remoteReason =
    PNC.StorageAccessPolicy.Resolve(remoteNPC)
T.equal(remoteStorage, supplyStorage,
    "virtual colony access rejected a remote member")
T.equal(remoteReason, nil, "virtual colony access returned a failure")
T.equal(PNC.StorageAccessPolicy.SetAccessMode(
    PNC.StorageAccessPolicy.MODE.PHYSICAL_HOME), true,
    "physical storage access mode was rejected")
remoteStorage, remoteReason = PNC.StorageAccessPolicy.Resolve(remoteNPC)
T.equal(remoteStorage, nil,
    "physical colony access admitted a remote member")
T.equal(remoteReason, "storage_not_at_base",
    "physical colony access did not enforce the home area")
T.equal(PNC.StorageAccessPolicy.SetAccessMode(
    PNC.StorageAccessPolicy.MODE.VIRTUAL_COLONY), true,
    "virtual storage access mode could not be restored")

-- Personal inventory is consumed before storage is queried.
local personalNPC = supplyNPC("supply_personal", { emptyBaseline = true })
T.truthy(PNC.Inventory.AddItems(personalNPC, {
    { type = "Base.Apple", stack = 1, itemState = { age = 1 } },
}, "root", "test_personal_food"))
local storageBeforePersonal = supplyStorage.inventory:getLogicalItemCount()
local personalOK = SupplyService.Process({
    requesterId = personalNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 70,
})
T.equal(personalOK, true, "personal food request")
T.equal(supplyStorage.inventory:getLogicalItemCount(), storageBeforePersonal,
    "personal food withdrew storage")
T.truthy(PNC.IndividualNeeds.Get(personalNPC, "hunger") < 0.30,
    "personal food did not change hunger")
T.equal(PNC.Inventory.Serialize(personalNPC)[2], "SEED_ONLY",
    "temporary personal food delta did not compact")

-- Personal need fulfillment is state-aware too. A critical hunger request
-- must consume enough carried units to reach its target, not stop at the
-- normal three-use provision batch.
local criticalPersonalNPC = supplyNPC("supply_critical_personal", {
    emptyBaseline = true, hunger = 0.93, thirst = 0.53,
})
T.truthy(PNC.Inventory.AddItems(criticalPersonalNPC, {
    { type = "Base.Apple", stack = 12 },
}, "root", "test_critical_personal_food"))
local criticalUse, criticalUseReason = SupplyService.Process({
    requesterId = criticalPersonalNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.83 }, priority = 95,
}, { personalOnly = true, force = true })
T.equal(criticalUse, true,
    "critical personal food was not consumed: " .. tostring(criticalUseReason))
T.truthy(PNC.IndividualNeeds.Get(criticalPersonalNPC, "hunger") <= 0.10,
    "critical personal food stopped at the normal provision cap")

-- Instant storage food acquisition enters inventory, then is consumed once.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 2))
local foodNPC = supplyNPC("supply_food", { emptyBaseline = true })
local applesBefore = supplyStorage.inventory:count("Base.Apple")
local foodOK = SupplyService.Process({
    requesterId = foodNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
})
T.equal(foodOK, true, "storage food request")
T.equal(supplyStorage.inventory:count("Base.Apple"), applesBefore - 1,
    "storage food count did not decrease exactly once")
T.truthy(PNC.IndividualNeeds.Get(foodNPC, "hunger") < 0.30,
    "storage food was not used from NPC inventory")
local Journal = PNC.ColonyStorageJournal
local provisionActivity = Journal.Snapshot(supplyStorage)
local provisionEntry = provisionActivity[#provisionActivity]
T.equal(provisionEntry[Journal.FIELD.OPERATION], Journal.OPERATION.TAKE,
    "provision storage journal operation")
T.equal(provisionEntry[Journal.FIELD.ACTOR], foodNPC.name,
    "provision storage journal actor")
T.equal(provisionEntry[Journal.FIELD.REASON], "provision",
    "provision storage journal reason")
T.equal(PNC.Inventory.Serialize(foodNPC)[2], "SEED_ONLY",
    "acquired and consumed apple left sparse history")

T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 2))
PNC.SupplyIndex.Invalidate(supplyStorage)
local multiFoodNPC = supplyNPC("supply_multi_food", { emptyBaseline = true })
local multiBefore = supplyStorage.inventory:count("Base.Apple")
local multiFoodOK = SupplyService.Process({
    requesterId = multiFoodNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.40 }, priority = 85,
})
T.equal(multiFoodOK, true, "multiple food request")
T.equal(supplyStorage.inventory:count("Base.Apple"), multiBefore - 2,
    "multiple food request did not acquire bounded quantity")
T.truthy(PNC.IndividualNeeds.Get(multiFoodNPC, "hunger") <= 0.001,
    "multiple acquired foods did not reach target")
T.equal(PNC.Inventory.Serialize(multiFoodNPC)[2], "SEED_ONLY",
    "multiple temporary foods did not compact")

-- A dual-purpose food must satisfy and apply both primitive needs through the
-- food lane. This is the apple case: one physical consumption changes hunger
-- and hydration instead of forcing a second drink request.
supplyStorage.inventory:clear()
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Mod.FoodApple"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local dualFoodNPC = supplyNPC("supply_dual_food", {
    emptyBaseline = true, hunger = 0.30, thirst = 0.30,
})
local dualFoodBefore = supplyStorage.inventory:count("Mod.FoodApple")
local dualFoodOK = SupplyService.Process({
    requesterId = dualFoodNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 85,
})
T.equal(dualFoodOK, true, "dual-purpose food request")
T.equal(supplyStorage.inventory:count("Mod.FoodApple"),
    dualFoodBefore - 1, "dual-purpose food was consumed once")
T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "hunger") < 0.30,
    "dual-purpose food did not reduce hunger")
T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "thirst") < 0.30,
    "dual-purpose food did not reduce thirst")
do
T.truthy(PNC.Inventory.AddItems(dualFoodNPC, {
    { type = "Mod.FoodApple", stack = 1 },
}, "root", "test_personal_dual_hydration"))
local dualHydrationID
for itemID, item in pairs(dualFoodNPC.inventory.items) do
    if item.type == "Mod.FoodApple" then dualHydrationID = itemID end
end
local dualHydrationBeforeHunger =
    PNC.IndividualNeeds.Get(dualFoodNPC, "hunger")
local dualHydrationBeforeThirst =
    PNC.IndividualNeeds.Get(dualFoodNPC, "thirst")
local dualHydrationOK, dualHydrationReason, dualHydrationEffect =
    SupplyService.ConsumePersonalItem(
        dualFoodNPC, dualHydrationID, 0.10, "HYDRATION")
T.equal(dualHydrationOK, true,
    "dual-purpose hydration request failed: " .. tostring(dualHydrationReason))
T.near(dualHydrationEffect.hunger, 0.20, 0.000001,
    "hydration lane discarded the food component")
T.near(dualHydrationEffect.thirst, 0.10, 0.000001,
    "hydration lane discarded the thirst component")
T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "hunger")
    < dualHydrationBeforeHunger,
    "dual-purpose hydration request did not reduce hunger")
T.truthy(PNC.IndividualNeeds.Get(dualFoodNPC, "thirst")
    < dualHydrationBeforeThirst,
    "dual-purpose hydration request did not reduce thirst")
end

-- State-aware storage selection may take more than the normal refill batch,
-- while still stopping at the requested deficit.
supplyStorage.inventory:clear()
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 12))
PNC.SupplyIndex.Invalidate(supplyStorage)
local urgentSelected = PNC.SupplySelector.SelectFromStorage(supplyStorage, {
    resourceKind = "FOOD", required = { hunger = 0.80 },
    stateAware = true, selectionLimit = 64,
})
local urgentQuantity = 0
for _, selected in ipairs(urgentSelected or {}) do
    urgentQuantity = urgentQuantity + (tonumber(selected.quantity) or 0)
end
T.truthy(urgentQuantity > 3,
    "state-aware storage selection retained the normal three-item cap")

-- FEFO chooses earlier-expiring safe food, never the rotten candidate.
supplyStorage.inventory:clear()
local freshApple = nativeItem("Base.Apple")
freshApple.age = 1
local oldApple = nativeItem("Base.Apple")
oldApple.age = 8
local rottenApple = nativeItem("Base.Apple")
rottenApple.age = 12
T.truthy(CoreInventory.deposit(supplyStorage.inventory, freshApple, 1))
T.truthy(CoreInventory.deposit(supplyStorage.inventory, oldApple, 1))
T.truthy(CoreInventory.deposit(supplyStorage.inventory, rottenApple, 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local fefoNPC = supplyNPC("supply_fefo", { emptyBaseline = true })
T.equal(SupplyService.Process({
    requesterId = fefoNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
}), true, "FEFO food request")
local remainingExpiry = {}
for _, coreRecord in ipairs(supplyStorage.inventory.records) do
    local descriptor = PNC.ItemUtility.DescribeCoreRecord(coreRecord)
    remainingExpiry[#remainingExpiry + 1] = descriptor.expiry
end
table.sort(remainingExpiry, function(a, b) return a < b end)
T.equal(#remainingExpiry, 2, "FEFO removed wrong quantity")
T.truthy(remainingExpiry[1] < 0.2 and remainingExpiry[2] >= 1,
    "FEFO did not remove earlier-expiring safe food")

-- Hydration retains the drainable with its remaining state.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.WaterBottle"), 1))
local waterNPC = supplyNPC("supply_water", { emptyBaseline = true })
local waterOK = SupplyService.Process({
    requesterId = waterNPC.id, resourceKind = "HYDRATION",
    required = { thirst = 0.15 }, priority = 90,
})
T.equal(waterOK, true, "storage hydration request")
local retainedWater
for _, compact in pairs(waterNPC.inventory.items) do
    if compact.type == "Base.WaterBottle" then retainedWater = compact end
end
T.truthy(retainedWater and math.abs((retainedWater.uses or 0) - 0.75) < 0.001,
    "hydration remaining-use state was not retained")
T.truthy(PNC.IndividualNeeds.Get(waterNPC, "thirst") < 0.30,
    "hydration use did not change need")

-- Medical acquisition precedes the existing treatment use path.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Bandage"), 1))
local medicalNPC = supplyNPC("supply_medical", { emptyBaseline = true })
local medicalAcquire = PNC.NeedSupplyBridge.EnsureMedical(
    medicalNPC, "BANDAGE", "ForeArm_L", true
)
T.equal(medicalAcquire, true, "medical acquisition")
T.truthy(PNC.Treatment.HasNPCBandage(medicalNPC),
    "bandage did not enter NPC inventory")
T.equal(PNC.Treatment.TryNPCBandage(medicalNPC, "ForeArm_L"), true,
    "existing treatment did not use acquired bandage")
T.equal(medicalNPC.bandagedPart, "ForeArm_L",
    "medical condition was not changed by treatment")
T.equal(PNC.Treatment.HasNPCBandage(medicalNPC), false,
    "used bandage remained in NPC inventory")

-- Scarcity sets a cooldown and the retry performs no second candidate query.
supplyStorage.inventory:clear()
PNC.SupplyIndex.Invalidate(supplyStorage)
local scarceNPC = supplyNPC("supply_scarce", { emptyBaseline = true })
local queriesBefore = PNC.SupplyMetrics.candidateQueries
local scarceOK, scarceReason = SupplyService.Process({
    requesterId = scarceNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 60,
})
T.equal(scarceOK, false, "scarcity request unexpectedly succeeded")
T.equal(scarceReason, "no_supply", "scarcity reason")
local queriesAfter = PNC.SupplyMetrics.candidateQueries
local retryOK, retryReason = SupplyService.Process({
    requesterId = scarceNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 60,
})
T.equal(retryOK, false, "scarcity retry unexpectedly succeeded")
T.equal(retryReason, "retry_suppressed", "scarcity retry cooldown")
T.equal(PNC.SupplyMetrics.candidateQueries, queriesAfter,
    "retry cooldown still queried storage")
T.truthy(queriesAfter > queriesBefore, "initial scarcity did not query candidates")

-- Hunger consumes only an already-carried provision.  It must not turn into
-- an implicit trip to colony storage; the independent provision request
-- allocates the food first, and a later need request consumes it.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 2))
PNC.SupplyIndex.Invalidate(supplyStorage)
local provisionedNPC = supplyNPC(
    "supply_personal_boundary", { emptyBaseline = true }
)
local storageBeforeNeed = supplyStorage.inventory:count("Base.Apple")
local missingProvision, missingReason = SupplyService.Process({
    requesterId = provisionedNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
}, { personalOnly = true, force = true })
T.equal(missingProvision, false,
    "empty carried provision unexpectedly satisfied hunger")
T.equal(missingReason, "personal_missing",
    "empty carried provision failure reason")
T.equal(supplyStorage.inventory:count("Base.Apple"), storageBeforeNeed,
    "hunger response fetched food directly from colony storage")
local provisionAcquire = SupplyService.Process({
    requesterId = provisionedNPC.id, purpose = "PROVISION",
    resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80,
}, { acquireOnly = true, ignorePersonal = true, force = true })
T.equal(provisionAcquire, true,
    "reserve provision could not bypass need retry cooldown")
T.equal(supplyStorage.inventory:count("Base.Apple"),
    storageBeforeNeed - 1, "provision did not allocate carried food")
local carriedUse = SupplyService.Process({
    requesterId = provisionedNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
}, { personalOnly = true, force = true })
T.equal(carriedUse, true, "carried provision was not consumed")
T.equal(supplyStorage.inventory:count("Base.Apple"),
    storageBeforeNeed - 1, "carried consumption touched colony storage")

-- One item cannot be duplicated across two NPC requests.
supplyStorage.inventory:clear()
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local firstNPC = supplyNPC("supply_first", { emptyBaseline = true })
local secondNPC = supplyNPC("supply_second", { emptyBaseline = true })
local firstOK = SupplyService.Process({ requesterId = firstNPC.id,
    resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 })
local secondOK = SupplyService.Process({ requesterId = secondNPC.id,
    resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 })
T.equal(firstOK, true, "first reservation claimant")
T.equal(secondOK, false, "second claimant duplicated single food")
T.equal(supplyStorage.inventory:count("Base.Apple"), 0,
    "single reserved food remained in storage")

-- A live NPC receives a native InventoryItem before personal use removes it.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local liveSupplyNPC = supplyNPC("supply_live", { emptyBaseline = true })
local liveSupplyItems = {}
local liveSupplyContainer = {}
function liveSupplyContainer:getItems() return javaList(liveSupplyItems) end
function liveSupplyContainer:AddItem(value)
    liveSupplyItems[#liveSupplyItems + 1] = value
    value.owner = self
    value.getContainer = function(self) return self.owner end
    return value
end
function liveSupplyContainer:AddItems(fullType, count)
    local values = {}
    for _ = 1, count do
        values[#values + 1] = self:AddItem(nativeItem(fullType))
    end
    return javaList(values)
end
function liveSupplyContainer:DoRemoveItem(value)
    for index = #liveSupplyItems, 1, -1 do
        if liveSupplyItems[index] == value then
            table.remove(liveSupplyItems, index)
            return true
        end
    end
    return false
end
local liveSupplyBody = {
    getInventory = function() return liveSupplyContainer end,
    getX = function() return 10 end,
    getY = function() return 10 end,
    getZ = function() return 0 end,
}
supplyBodies[liveSupplyNPC.id] = liveSupplyBody
local liveAcquire = SupplyService.Process({
    requesterId = liveSupplyNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
}, { acquireOnly = true })
T.equal(liveAcquire, true, "live instant acquisition")
T.equal(#liveSupplyItems, 1,
    "live acquisition did not enter physical inventory")
local liveUse, liveUseReason = SupplyService.Process({
    requesterId = liveSupplyNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
})
local liveSupplyState = PNC.NPCSupplyService.GetDebugState(liveSupplyNPC)
T.equal(liveUse, true, "live personal use " .. tostring(liveUseReason)
    .. " / " .. tostring(liveSupplyState.byKind.FOOD.lastUseFailure))
T.equal(#liveSupplyItems, 0,
    "live food use did not mutate physical inventory")
supplyBodies[liveSupplyNPC.id] = nil

-- Native food replacements must survive as the same physical transaction.
-- This models canned food, jars, pans, and similar Base-game vessels.
do
local replacementOps = PNC.SupplyInventoryInternal.CanonicalConsumptionOps({
    id = "replacement_food", type = "Base.PanFood", stack = 1,
}, { food = true, replaceOnUse = "Base.Pan", useDelta = 0 }, {
    resourceKind = "FOOD",
})
T.equal(replacementOps[1].op, "remove",
    "food with a replacement did not remove the consumed food")
T.equal(replacementOps[2].op, "add",
    "food with a replacement did not add a fresh empty vessel")
T.equal(replacementOps[2].item.type, "Base.Pan",
    "food replacement operation used the wrong empty vessel")

T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.PanFood"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local replacementNPC = supplyNPC("supply_live_replacement", {
    emptyBaseline = true, hunger = 0.30,
})
liveSupplyItems = {}
supplyBodies[replacementNPC.id] = liveSupplyBody
local replacementAcquire = SupplyService.Process({
    requesterId = replacementNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
}, { acquireOnly = true })
T.equal(replacementAcquire, true, "replacement food acquisition")
local replacementUse, replacementReason = SupplyService.Process({
    requesterId = replacementNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
})
T.equal(replacementUse, true,
    "replacement food use failed: " .. tostring(replacementReason))
T.equal(#liveSupplyItems, 1,
    "food replacement did not return an item to the native inventory")
T.equal(liveSupplyItems[1].fullType, "Base.Pan",
    "food replacement returned the wrong native vessel")
local replacementCompact
for _, compact in pairs(replacementNPC.inventory.items) do
    if compact.type == "Base.Pan" then replacementCompact = compact end
end
T.truthy(replacementCompact,
    "food replacement was not committed to compact inventory")
T.equal(replacementCompact.itemState and replacementCompact.itemState.age,
    nil, "food replacement retained stale food metadata")
supplyBodies[replacementNPC.id] = nil
end

-- The same complete-food transaction must feed detailed nutrition in realism
-- mode, while the primitive hunger value uses the overflow reserve.
do
PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
local realismFoodNPC = supplyNPC("supply_realism_food", {
    emptyBaseline = true, hunger = 0.20,
})
T.truthy(PNC.Inventory.AddItems(realismFoodNPC, {
    { type = "Base.PanFood", stack = 1 },
}, "root", "test_realism_food"))
local realismFoodID
for itemID, compact in pairs(realismFoodNPC.inventory.items) do
    if compact.type == "Base.PanFood" then realismFoodID = itemID end
end
T.truthy(realismFoodID, "realism food item was not indexed")
local realismFoodOK, realismFoodReason =
    SupplyService.ConsumePersonalItem(realismFoodNPC, realismFoodID,
        0.20, "FOOD")
T.equal(realismFoodOK, true,
    "realism food use failed: " .. tostring(realismFoodReason))
local realismReplacement
for _, compact in pairs(realismFoodNPC.inventory.items) do
    if compact.type == "Base.Pan" then realismReplacement = compact end
end
T.truthy(realismReplacement,
    "realism food was not fully consumed into its empty vessel")
T.near(PNC.IndividualNeeds.GetHungerOverflow(realismFoodNPC), 0.60,
    0.000001, "realism food did not preserve hunger overflow")
local realismNutrition = PNC.IndividualNeeds.GetNutrition(realismFoodNPC)
T.equal(realismNutrition.calories, 1520,
    "realism food calories were not applied")
T.equal(realismNutrition.carbohydrates, 72,
    "realism food carbohydrates were not applied")
T.equal(realismNutrition.proteins, 18,
    "realism food proteins were not applied")
T.equal(realismNutrition.lipids, 36,
    "realism food lipids were not applied")
PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
end

-- A live NPC must drain the native B42 FluidContainer as well as the compact
-- record. The empty bottle remains available after the final sip.
do
PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return true end
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.WaterBottle"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local liveWaterNPC = supplyNPC("supply_live_water", {
    emptyBaseline = true, thirst = 0.30,
})
local liveWaterItems = {}
local liveWaterContainer = {}
function liveWaterContainer:getItems() return javaList(liveWaterItems) end
function liveWaterContainer:AddItem(value)
    liveWaterItems[#liveWaterItems + 1] = value
    value.owner = self
    value.getContainer = function(self) return self.owner end
    return value
end
function liveWaterContainer:DoRemoveItem(value)
    for index = #liveWaterItems, 1, -1 do
        if liveWaterItems[index] == value then
            table.remove(liveWaterItems, index)
            return true
        end
    end
    return false
end
local liveWaterBody = {
    getInventory = function() return liveWaterContainer end,
    getX = function() return 10 end,
    getY = function() return 10 end,
    getZ = function() return 0 end,
}
supplyBodies[liveWaterNPC.id] = liveWaterBody
local liveWaterAcquire = SupplyService.Process({
    requesterId = liveWaterNPC.id, resourceKind = "HYDRATION",
    required = { thirst = 0.20 }, priority = 90,
}, { acquireOnly = true })
T.equal(liveWaterAcquire, true, "live hydration acquisition")
T.equal(#liveWaterItems, 1,
    "live hydration acquisition did not enter physical inventory")
local liveWaterCompactBefore
for _, compact in pairs(liveWaterNPC.inventory.items) do
    if compact.type == "Base.WaterBottle" then
        liveWaterCompactBefore = compact
    end
end
local liveWaterDescriptor = PNC.ItemUtility.DescribeNPCItem(
    liveWaterCompactBefore)
T.equal(liveWaterDescriptor.fluidHydration, true,
    "live water descriptor uses the fluid transaction path")
T.near(liveWaterDescriptor.fluidAmount, 1, 0.000001,
    "live water descriptor exposes its native volume")
local liveWaterUse, liveWaterReason = SupplyService.Process({
    requesterId = liveWaterNPC.id, resourceKind = "HYDRATION",
    required = { thirst = 0.20 }, priority = 90,
})
T.equal(liveWaterUse, true,
    "live hydration use " .. tostring(liveWaterReason))
local expectedLiveWaterAmount = 1 - 0.20
    / liveWaterDescriptor.hydrationYieldPerLiter
T.near(liveWaterItems[1]:getFluidContainer():getAmount(),
    expectedLiveWaterAmount,
    0.000001, "live hydration drained the native fluid container")
local liveWaterCompact
for _, compact in pairs(liveWaterNPC.inventory.items) do
    if compact.type == "Base.WaterBottle" then liveWaterCompact = compact end
end
T.truthy(liveWaterCompact,
    "live hydration removed the complete bottle instead of retaining it")
T.near(PNC.Inventory.ResolveItemState(liveWaterCompact).fluidAmount,
    expectedLiveWaterAmount,
    0.000001, "live hydration compact state matches native fluid amount")
supplyBodies[liveWaterNPC.id] = nil
PNC.Sandbox.PlayerOwnedNPCNutritionRealismEnabled = function() return false end
end

-- Native Build 42 groups identical items into one InventoryItem count. A
-- one-unit consume must decrement that count, not remove the whole stack;
-- otherwise compact state retains apples that the live body no longer has.
local stackedNPC = supplyNPC("supply_native_stack", {
    emptyBaseline = true, hunger = 0.30, thirst = 0.30,
})
T.truthy(PNC.Inventory.AddItems(stackedNPC, {
    { type = "Base.Apple", stack = 51 },
}, "root", "test_native_stack_food"))
local stackedItemID
for itemID, compact in pairs(stackedNPC.inventory.items) do
    if compact.type == "Base.Apple" then stackedItemID = itemID end
end
T.truthy(stackedItemID, "native stack compact item was not created")
local stackedItems = {}
local stackedContainer = {}
function stackedContainer:getItems() return javaList(stackedItems) end
function stackedContainer:AddItem(value)
    stackedItems[#stackedItems + 1] = value
    value.owner = self
    value.getContainer = function(self) return self.owner end
    return value
end
function stackedContainer:DoRemoveItem(value)
    for index = #stackedItems, 1, -1 do
        if stackedItems[index] == value then
            table.remove(stackedItems, index)
            return true
        end
    end
    return false
end
local stackedNative = nativeItem("Base.Apple")
stackedNative.count = 51
stackedContainer:AddItem(stackedNative)
local stackedBody = { getInventory = function() return stackedContainer end }
supplyBodies[stackedNPC.id] = stackedBody
local stackedUse, stackedReason = SupplyService.Process({
    requesterId = stackedNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 85,
})
T.equal(stackedUse, true, "stacked native food was consumed: "
    .. tostring(stackedReason))
T.equal(stackedNative:getCount(), 50,
    "stacked native food removed the complete stack")
T.equal(stackedNPC.inventory.items[stackedItemID].stack, 50,
    "compact stack did not decrement by one")
supplyBodies[stackedNPC.id] = nil

-- A temporary native projection failure must not roll back authoritative
-- compact provisioning. The missing projection can reconcile on a later spawn.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local projectionNPC = supplyNPC(
    "supply_projection_fallback", { emptyBaseline = true }
)
liveSupplyItems = {}
supplyBodies[projectionNPC.id] = liveSupplyBody
local projectionFactory = InventoryItemFactory.CreateItem
InventoryItemFactory.CreateItem = function() return nil end
instanceItem = nil
local projectionOK, projectionReason, projectionDetails =
    SupplyService.Process({
        requesterId = projectionNPC.id, resourceKind = "FOOD",
        required = { hunger = 0.20 }, priority = 80,
    }, { acquireOnly = true })
InventoryItemFactory.CreateItem = projectionFactory
T.equal(projectionOK, true,
    "native projection failure blocked compact provision: "
        .. tostring(projectionReason))
T.equal(projectionDetails.physicalProjectionMissing, true,
    "native projection failure was not reported")
T.equal(#liveSupplyItems, 0,
    "failed physical projection left partial native items")
local compactProjectionApple = false
for _, compactItem in pairs(
    PNC.Inventory.EnsureRecordInventory(projectionNPC).items or {}
) do
    if compactItem.type == "Base.Apple" then
        compactProjectionApple = true
        break
    end
end
T.equal(compactProjectionApple, true,
    "compact provision was not retained")
supplyBodies[projectionNPC.id] = nil

-- Live consumption repairs a compact/native mismatch for an already-visible
-- NPC. This covers items delivered before live projection was added.
local staleProjectionNPC = supplyNPC(
    "supply_stale_projection", { emptyBaseline = true }
)
T.truthy(PNC.Inventory.AddItems(staleProjectionNPC, {
    { type = "Base.Apple", stack = 1, itemState = { age = 1 } },
}, "root", "test_stale_projection_food"))
local staleItems = {}
local staleContainer = {}
function staleContainer:getItems() return javaList(staleItems) end
function staleContainer:AddItem(item)
    staleItems[#staleItems + 1] = item
    return item
end
function staleContainer:DoRemoveItem(item)
    for index = #staleItems, 1, -1 do
        if staleItems[index] == item then
            table.remove(staleItems, index)
            return true
        end
    end
    return false
end
local staleBody = { getInventory = function() return staleContainer end }
supplyBodies[staleProjectionNPC.id] = staleBody
local staleOK, staleReason = SupplyService.Process({
    requesterId = staleProjectionNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
})
T.equal(staleOK, true,
    "stale physical projection was not repaired: "
        .. tostring(staleReason))
T.equal(staleReason, "personal_used",
    "repaired physical projection returned the wrong result")
T.truthy(PNC.IndividualNeeds.Get(staleProjectionNPC, "hunger") < 0.30,
    "repaired physical projection did not change hunger")
local staleCompactCount = 0
for _, compact in pairs(staleProjectionNPC.inventory.items) do
    if compact.type == "Base.Apple" then staleCompactCount = staleCompactCount + 1 end
end
T.equal(staleCompactCount, 0,
    "repaired physical projection left compact food behind")
supplyBodies[staleProjectionNPC.id] = nil

-- Acquired compact state survives save/load without FULL promotion.
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.WaterBottle"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local saveNPC = supplyNPC("supply_save", { emptyBaseline = true })
local saveAcquire = SupplyService.Process({
    requesterId = saveNPC.id, resourceKind = "HYDRATION",
    required = { thirst = 0.15 }, priority = 80,
}, { acquireOnly = true })
T.equal(saveAcquire, true, "save/load acquisition")
local supplySaved = PNC.Inventory.Serialize(saveNPC)
T.equal(supplySaved[2], "BASELINE_DELTA",
    "single acquisition promoted NPC to FULL")
local saveReloaded = {
    id = saveNPC.id, identitySeed = saveNPC.identitySeed,
    archetypeID = saveNPC.archetypeID, tacticalClass = "colonist",
    recruited = true, alive = true, progression = saveNPC.progression,
    equipment = { worn = {}, attached = {} }, runtime = {},
}
PNC.Inventory.Deserialize(saveReloaded, supplySaved)
local reloadedWater
for _, compact in pairs(saveReloaded.inventory.items) do
    if compact.type == "Base.WaterBottle" then reloadedWater = compact end
end
T.truthy(reloadedWater, "acquired drainable item did not survive save/load")
T.equal(reloadedWater.uses, nil,
    "default drainable uses were redundantly persisted")
local reloadedWaterState = PNC.Inventory.ResolveItemState(reloadedWater)
T.near(reloadedWaterState.usedDelta, 1, 0.000001,
    "default drainable state did not resolve after save/load")

-- Consuming one baseline bandage records one missing template item.
loadout.supplies = {{ key = "baseline_bandage", type = "Base.Bandage",
    stack = 2, preferredContainer = "root" }}
local baselineMedicalNPC = supplyNPC("supply_baseline_medical")
T.equal(PNC.Treatment.TryNPCBandage(
    baselineMedicalNPC, "ForeArm_L"), true,
    "baseline bandage use")
local baselineMedicalSaved = PNC.Inventory.Serialize(baselineMedicalNPC)
T.equal(baselineMedicalSaved[2], "BASELINE_DELTA",
    "baseline bandage use promoted FULL")
T.equal(#(baselineMedicalSaved[5][3] or {}), 1,
    "baseline bandage decrement was not a sparse upsert")
loadout.supplies = {}

-- Unknown items fail conservatively instead of becoming food.
supplyStorage.inventory:clear()
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Mod.UnknownWidget"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local unknownNPC = supplyNPC("supply_unknown", { emptyBaseline = true })
local unknownOK, unknownReason = SupplyService.Process({
    requesterId = unknownNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 70,
})
T.equal(unknownOK, false, "unknown item selected as food")
T.equal(unknownReason, "no_supply", "unknown item failure reason")

local modWaterRecord = CoreInventory.encodeItem(
    nativeItem("Mod.WaterCanteen"), 1
)
local modWaterUtility = PNC.ItemUtility.DescribeCoreRecord(modWaterRecord)
T.equal(modWaterUtility.hydration, true,
    "compatible modded drink was not recognized")
T.equal(CoreInventory.getItemFullType(modWaterRecord[1]),
    "Mod.WaterCanteen", "modded ItemTypeId identity round trip")

-- Destination failure rolls the InventoryTransaction back and releases stock.
supplyStorage.inventory:clear()
T.truthy(CoreInventory.deposit(supplyStorage.inventory,
    nativeItem("Base.Apple"), 1))
PNC.SupplyIndex.Invalidate(supplyStorage)
local fullNPC = supplyNPC("supply_full", { emptyBaseline = true })
fullNPC.inventory.maxWeight = 0
PNC.Const.INVENTORY_HARD_CAPACITY = 0
local acceptsFull, acceptsFullReason = PNC.Inventory.CanAccept(fullNPC, {
    { type = "Base.Apple", stack = 1 },
}, "root")
T.equal(acceptsFull, false,
    "test full inventory preflight " .. tostring(acceptsFullReason))
local rollbackOK, rollbackReason = SupplyService.Process({
    requesterId = fullNPC.id, resourceKind = "FOOD",
    required = { hunger = 0.20 }, priority = 80,
})
T.equal(rollbackOK, false, "full inventory acquisition succeeded")
T.equal(rollbackReason, "no_capacity", "full inventory rejection reason")
T.equal(supplyStorage.inventory:count("Base.Apple"), 1,
    "failed transaction lost storage item")
PNC.SeedDeltaHasReservations = function(value)
    for _ in pairs(value or {}) do return true end
    return false
end
T.falsy(PNC.SeedDeltaHasReservations(supplyStorage.inventory.reservations),
    "failed transaction leaked reservation")
local fullHasApple = false
for _, compact in pairs(fullNPC.inventory.items) do
    fullHasApple = fullHasApple or compact.type == "Base.Apple"
end
T.equal(fullHasApple, false, "failed transaction changed NPC inventory")
PNC.Const.INVENTORY_HARD_CAPACITY = nil

-- Candidate evaluation is bounded by records, never logical quantities.
supplyStorage.inventory:clear()
supplyStorage.inventory.maxWeight = 100000000
for index = 1, 60 do
    T.truthy(CoreInventory.deposit(supplyStorage.inventory,
        nativeItem("Mod.Food" .. tostring(index)), 10000))
end
PNC.SupplyIndex.Invalidate(supplyStorage)
local boundedNPC = supplyNPC("supply_bounded", { emptyBaseline = true })
local evaluatedBefore = PNC.SupplyMetrics.candidateItemsEvaluated
SupplyService.Process({ requesterId = boundedNPC.id,
    resourceKind = "FOOD", required = { hunger = 0.20 }, priority = 80 },
    { acquireOnly = true })
local evaluatedDelta = PNC.SupplyMetrics.candidateItemsEvaluated
    - evaluatedBefore
T.truthy(evaluatedDelta <= PNC.NeedsDefinitions.SUPPLY_MAX_CANDIDATES,
    "candidate evaluation exceeded bound")

-- Stable Needs evaluation performs zero stockpile queries.
local stableNPC = supplyNPC("supply_stable", {
    emptyBaseline = true, hunger = 0.10, thirst = 0.10,
})
local stableQueries = PNC.SupplyMetrics.candidateQueries
PNC.NeedSupplyBridge.Evaluate(stableNPC)
T.equal(PNC.SupplyMetrics.candidateQueries, stableQueries,
    "stable NPC searched stockpile")
loadout.supplies = supplyTestOriginalSupplies

