-- Built-in authoring field descriptor catalog for NPCAuthoringFieldRegistry.

local N = require "PNC/Core/Identity/PNC_NPCAuthoringRegistry_Normalizers"
local descriptor = N.descriptor
local normalizeAppearance = N.normalizeAppearance
local normalizeCollection = N.normalizeCollection
local normalizeSkillLevels = N.normalizeSkillLevels
local normalizeTraits = N.normalizeTraits

local DESCRIPTORS = {
    descriptor("identity.displayName", 1, "string", {
        runtimePath = { "identity", "displayName" },
        draftPath = { "displayName" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = false,
        limits = { maxLength = 128 },
        read = function(definition)
            return definition.identity and definition.identity.displayName
                or definition.displayName
        end,
        write = function(definition, value)
            definition.identity = definition.identity or {}
            definition.identity.displayName = value
            definition.displayName = value
            return true
        end,
        clearRuntime = function(definition)
            if definition.identity then definition.identity.displayName = nil end
            definition.displayName = nil
            return true
        end,
    }),
    descriptor("identity.forename", 2, "string", {
        runtimePath = { "identity", "survivor", "forename" },
        draftPath = { "identity", "survivor", "forename" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = false,
        limits = { maxLength = 64 },
    }),
    descriptor("identity.surname", 3, "string", {
        runtimePath = { "identity", "survivor", "surname" },
        draftPath = { "identity", "survivor", "surname" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = false,
        limits = { maxLength = 64 },
    }),
    descriptor("identity.nickname", 4, "string", {
        runtimePath = { "identity", "nickname" },
        draftPath = { "identity", "nickname" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("identity.isFemale", 5, "boolean", {
        runtimePath = { "identity", "isFemale" },
        draftPath = { "isFemale" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = false,
        read = function(definition)
            local value = definition.identity and definition.identity.isFemale
            if value == nil then value = definition.isFemale end
            return value
        end,
        write = function(definition, value)
            definition.identity = definition.identity or {}
            definition.identity.isFemale = value == true
            definition.isFemale = value == true
            return true
        end,
        clearRuntime = function(definition)
            if definition.identity then definition.identity.isFemale = nil end
            definition.isFemale = nil
            return true
        end,
    }),
    descriptor("appearance.hairModel", 6, "string", {
        runtimePath = { "identity", "survivor", "hairModel" },
        draftPath = { "identity", "survivor", "hairModel" },
        authoredPath = { "appearanceAuthored", "hairModel" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("appearance.beardModel", 7, "string", {
        runtimePath = { "identity", "survivor", "beardModel" },
        draftPath = { "identity", "survivor", "beardModel" },
        authoredPath = { "appearanceAuthored", "beardModel" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64, allowEmpty = true },
    }),
    descriptor("appearance.skinTexture", 8, "string", {
        runtimePath = { "identity", "survivor", "skinTexture" },
        draftPath = { "identity", "survivor", "skinTexture" },
        authoredPath = { "appearanceAuthored", "skinTexture" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("appearance.skinColor", 9, "color", {
        runtimePath = { "identity", "survivor", "skinColor" },
        draftPath = { "identity", "survivor", "skinColor" },
        authoredPath = { "appearanceAuthored", "skinColor" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
    }),
    descriptor("appearance.hairColor", 10, "color", {
        runtimePath = { "identity", "survivor", "hairColor" },
        draftPath = { "identity", "survivor", "hairColor" },
        authoredPath = { "appearanceAuthored", "hairColor" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
    }),
    descriptor("appearance.voice", 11, "string", {
        runtimePath = { "identity", "survivor", "voice" },
        draftPath = { "identity", "survivor", "voice" },
        authoredPath = { "appearanceAuthored", "voice" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("appearance.voicePrefix", 12, "string", {
        runtimePath = { "identity", "survivor", "voicePrefix" },
        draftPath = { "identity", "survivor", "voicePrefix" },
        authoredPath = { "appearanceAuthored", "voicePrefix" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("appearance.voiceType", 13, "number", {
        runtimePath = { "identity", "survivor", "voiceType" },
        draftPath = { "identity", "survivor", "voiceType" },
        authoredPath = { "appearanceAuthored", "voiceType" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { min = 0, max = 32, integer = true },
    }),
    descriptor("appearance.voicePitch", 14, "number", {
        runtimePath = { "identity", "survivor", "voicePitch" },
        draftPath = { "identity", "survivor", "voicePitch" },
        authoredPath = { "appearanceAuthored", "voicePitch" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        limits = { min = -100, max = 100 },
    }),
    descriptor("appearance", 20, "object", {
        runtimePath = { "appearance" },
        draftPath = { "appearance" },
        authoredPath = { "appearanceAuthored", "appearance" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
        normalize = normalizeAppearance,
    }),
    descriptor("archetypeID", 21, "string", {
        runtimePath = { "archetypeID" }, draftPath = { "archetypeID" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = false,
        limits = { maxLength = 64 },
    }),
    descriptor("archetypeLabel", 22, "string", {
        runtimePath = { "archetypeLabel" }, draftPath = { "archetypeLabel" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 128 },
    }),
    descriptor("tacticalClass", 23, "string", {
        runtimePath = { "tacticalClass" }, draftPath = { "tacticalClass" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = false,
        limits = { maxLength = 32 },
    }),
    descriptor("weaponMode", 24, "string", {
        runtimePath = { "weaponMode" }, draftPath = { "weaponMode" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 32 },
    }),
    descriptor("attackType", 25, "string", {
        runtimePath = { "attackType" }, draftPath = { "attackType" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 32 },
    }),
    descriptor("equipmentSpawnMode", 26, "string", {
        runtimePath = { "equipmentSpawnMode" }, draftPath = { "equipmentSpawnMode" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 32 },
    }),
    descriptor("equipmentPoolID", 27, "string", {
        runtimePath = { "equipmentPoolID" }, draftPath = { "equipmentPoolID" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 64 },
    }),
    descriptor("chanceWeight", 28, "number", {
        runtimePath = { "chanceWeight" }, draftPath = { "chanceWeight" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        limits = { min = 0, max = 100000 },
    }),
    descriptor("spawnChance", 29, "number", {
        runtimePath = { "spawnChance" }, draftPath = { "spawnChance" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        limits = { min = 0, max = 1 },
    }),
    descriptor("hpMax", 30, "number", {
        runtimePath = { "hpMax" }, draftPath = { "hpMax" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        limits = { min = 1, max = 10000, integer = true },
    }),
    descriptor("combatProfile", 31, "object", {
        runtimePath = { "combatProfile" }, draftPath = { "combatProfile" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 6, maxEntries = 64 })
        end,
    }),
    descriptor("equipment", 32, "object", {
        runtimePath = { "equipment" }, draftPath = { "equipment" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 8, maxEntries = 128 })
        end,
    }),
    descriptor("startingItems", 33, "list", {
        runtimePath = { "startingItems" }, draftPath = { "startingItems" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 8, maxEntries = 128 })
        end,
    }),
    descriptor("skills.baseLevels", 34, "map", {
        runtimePath = { "skillLevels" }, draftPath = { "skillLevels" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        normalize = normalizeSkillLevels,
    }),
    descriptor("traits.physiological", 35, "map", {
        runtimePath = { "vanillaTraits" }, draftPath = { "vanillaTraits" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        normalize = function(value) return normalizeTraits(value, "physiological") end,
    }),
    descriptor("traits.dynamic", 36, "map", {
        runtimePath = { "dynamicTraits" }, draftPath = { "dynamicTraits" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        normalize = function(value) return normalizeTraits(value, "dynamic") end,
    }),
    descriptor("traits.npc", 37, "map", {
        runtimePath = { "npcTraits" }, draftPath = { "npcTraits" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        normalize = function(value) return normalizeTraits(value, "npc") end,
    }),
    descriptor("inventory.startingTemplate", 38, "string", {
        runtimePath = { "inventoryTemplateRef" },
        draftPath = { "inventoryTemplateRef" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 128 },
    }),
    descriptor("allowedJobs", 39, "list", {
        runtimePath = { "allowedJobs" }, draftPath = { "allowedJobs" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 4, maxEntries = 64 })
        end,
    }),
    descriptor("jobPriorities", 40, "map", {
        runtimePath = { "jobPriorities" }, draftPath = { "jobPriorities" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 4, maxEntries = 64 })
        end,
    }),
    descriptor("social", 41, "object", {
        runtimePath = { "social" }, draftPath = { "social" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 5, maxEntries = 64 })
        end,
    }),
    descriptor("hostility", 42, "object", {
        runtimePath = { "hostility" }, draftPath = { "hostility" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 5, maxEntries = 64 })
        end,
    }),
    descriptor("orderSpec", 43, "object", {
        runtimePath = { "orderSpec" }, draftPath = { "orderSpec" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 5, maxEntries = 64 })
        end,
    }),
    descriptor("patrolPoints", 44, "list", {
        runtimePath = { "patrolPoints" }, draftPath = { "patrolPoints" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 5, maxEntries = 128 })
        end,
    }),
    descriptor("mapPresentation", 45, "object", {
        runtimePath = { "mapPresentation" }, draftPath = { "mapPresentation" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 5, maxEntries = 64 })
        end,
    }),
    descriptor("recipeKnowledge", 46, "object", {
        runtimePath = { "recipeKnowledge" }, draftPath = { "recipeKnowledge" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        normalize = function(value)
            return normalizeCollection(value, { maxDepth = 6, maxEntries = 128 })
        end,
    }),
    descriptor("appearance.hairStubble", 47, "boolean", {
        runtimePath = { "identity", "survivor", "hairStubble" },
        draftPath = { "identity", "survivor", "hairStubble" },
        authoredPath = { "appearanceAuthored", "hairStubble" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
    }),
    descriptor("appearance.beardStubble", 48, "boolean", {
        runtimePath = { "identity", "survivor", "beardStubble" },
        draftPath = { "identity", "survivor", "beardStubble" },
        authoredPath = { "appearanceAuthored", "beardStubble" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
    }),
    descriptor("appearance.chestHair", 49, "boolean", {
        runtimePath = { "identity", "survivor", "chestHair" },
        draftPath = { "identity", "survivor", "chestHair" },
        authoredPath = { "appearanceAuthored", "chestHair" },
        authorable = true, persistable = true, networkable = true,
        bindingAllowed = true, clearable = true,
    }),
    descriptor("factionID", nil, "string", {
        runtimePath = { "factionID" }, draftPath = { "factionID" },
        authorable = true, persistable = true, networkable = false,
        bindingAllowed = false, clearable = true,
        limits = { maxLength = 128 },
    }),
}

return DESCRIPTORS
