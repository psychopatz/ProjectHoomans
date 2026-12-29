-- Data-driven vocabulary for semantic world targets.
--
-- This catalog deliberately contains no Project Zomboid objects and no world
-- lookups.  It is shared by the client observer, compiler, and server validator
-- so client hints, script compilation, and authoritative resolution share one
-- vocabulary without sharing live Java objects.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.WorldTargetCatalog or {}
PNC.ConvoEngine.WorldTargetCatalog = Catalog

Catalog.VERSION = 2
Catalog.Profiles = Catalog.Profiles or {}
Catalog.Order = Catalog.Order or {}
Catalog.Aliases = Catalog.Aliases or {}

local function text(value)
    value = tostring(value or "")
    return value ~= "" and value or nil
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function kindKey(value)
    value = Catalog.Normalize(value)
    return string.gsub(value, "%s+", "_")
end

local LEAD_ARTICLES = { the = true, a = true, an = true, nearest = true, nearby = true }

function Catalog.Normalize(value)
    value = lower(value)
    value = string.gsub(value, "[%p_]+", " ")
    value = string.gsub(value, "%s+", " ")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    local w1, rest = string.match(value, "^(%a+)%s+(.+)$")
    while w1 and LEAD_ARTICLES[w1] do
        value = rest
        w1, rest = string.match(value, "^(%a+)%s+(.+)$")
    end
    return value
end

local function assetKey(value)
    value = lower(value)
    value = string.gsub(value, "%s+", "")
    return value
end

local function copyList(values, normalizer)
    local output = {}
    if type(values) ~= "table" then return output end
    for index = 1, #values do
        local value = normalizer(values[index])
        if value and value ~= "" then output[#output + 1] = value end
    end
    return output
end

local function addAliases(profile)
    for index = 1, #(profile.aliases or {}) do
        local alias = profile.aliases[index]
        if alias ~= "" then
            Catalog.Aliases[alias] = profile.kind
            Catalog.Aliases[string.gsub(alias, "%s+", "_")] = profile.kind
        end
    end
end

function Catalog.Register(kind, definition)
    kind = kindKey(kind)
    if kind == "" or type(definition) ~= "table" then
        return false, "invalid_world_target_profile"
    end

    local existing = Catalog.Profiles[kind]
    local profile = {
        kind = kind,
        label = text(definition.label) or kind,
        commandName = text(definition.commandName)
            or text(definition.label) or kind,
        aliases = copyList(definition.aliases, Catalog.Normalize),
        spriteNames = copyList(definition.spriteNames, assetKey),
        objectNames = copyList(definition.objectNames, Catalog.Normalize),
        special = text(definition.special),
        isContainer = definition.isContainer == true,
    }

    if not existing then Catalog.Order[#Catalog.Order + 1] = kind end
    Catalog.Profiles[kind] = profile
    addAliases(profile)
    return true, profile
end

function Catalog.Get(kind)
    return Catalog.Profiles[kindKey(kind)]
end

function Catalog.List()
    local output = {}
    for index = 1, #Catalog.Order do
        local profile = Catalog.Profiles[Catalog.Order[index]]
        if profile then output[#output + 1] = profile end
    end
    return output
end

function Catalog.CommandName(kind)
    local profile = Catalog.Get(kind)
    return profile and profile.commandName or nil
end

local function valuesFor(target)
    if type(target) ~= "table" then return { target } end
    return {
        target.kind, target.category, target.concept,
        target.id, target.value, target.text,
    }
end

function Catalog.ResolveKind(target)
    local values = valuesFor(target)
    for index = 1, #values do
        local norm = Catalog.Normalize(values[index])
        if norm ~= "" then
            local key = string.gsub(norm, "%s+", "_")
            local mapped = Catalog.Aliases[key] or Catalog.Aliases[norm]
            if mapped then return mapped end
            if Catalog.Profiles[key] then return key end
        end
    end
    return nil
end

function Catalog.IsContainerTarget(target)
    local kind = Catalog.ResolveKind(target)
    if not kind then return false end
    local profile = Catalog.Profiles[kind]
    return profile ~= nil and profile.isContainer == true
end

local function contains(values, wanted)
    for index = 1, #(values or {}) do
        local value = values[index]
        if value == wanted or string.find(value, wanted, 1, true) ~= nil then
            return true
        end
    end
    return false
end

function Catalog.Matches(kind, metadata)
    local profile = Catalog.Get(kind)
    if not profile or type(metadata) ~= "table" then return false end
    if profile.special and metadata.special == profile.special then return true end

    local sprites = {}
    for index = 1, #(metadata.spriteNames or {}) do
        sprites[#sprites + 1] = assetKey(metadata.spriteNames[index])
    end
    for index = 1, #profile.spriteNames do
        for spriteIndex = 1, #sprites do
            if sprites[spriteIndex] == profile.spriteNames[index] then return true end
        end
    end

    local labels = {}
    for index = 1, #(metadata.labels or {}) do
        local normalized = Catalog.Normalize(metadata.labels[index])
        if normalized ~= "" then labels[#labels + 1] = normalized end
    end
    if contains(labels, profile.kind) then return true end
    for index = 1, #profile.aliases do
        if contains(labels, profile.aliases[index]) then return true end
    end
    for index = 1, #profile.objectNames do
        if contains(labels, profile.objectNames[index]) then return true end
    end
    return false
end

-- Project Hoomans world target profiles (single source of truth for compiler & resolvers).
Catalog.Register("recycle_bin", {
    label = "recycle bin", commandName = "bin", isContainer = true,
    aliases = { "recycle bin", "recycling bin", "waste bin", "bin" },
    objectNames = { "recycle bin", "recycling bin", "waste bin" },
    spriteNames = { "trashcontainers_01_16" },
})

Catalog.Register("trash_bin", {
    label = "trash bin", commandName = "trash bin", isContainer = true,
    aliases = {
        "trash bin", "trash can", "trash cans", "garbage bin",
        "garbage can", "garbage cans", "garbage", "trash",
    },
    objectNames = { "trash bin", "trash can", "garbage bin", "garbage can", "trash", "garbage" },
    spriteNames = { "trashcontainers_01_16", "trashcontainers_01_17", "trashcontainers_01_18" },
})

Catalog.Register("dumpster", {
    label = "dumpster", commandName = "dumpster", isContainer = true,
    aliases = { "dumpster", "dumpsters", "trash dumpster" },
    objectNames = { "dumpster" },
    spriteNames = { "trashcontainers_01_8", "trashcontainers_01_9", "trashcontainers_01_10", "trashcontainers_01_11" },
})

Catalog.Register("toolbox", {
    label = "toolbox", commandName = "toolbox", isContainer = true,
    aliases = { "toolbox", "tool box", "tool chest", "tool cabinet", "toolboxes" },
    objectNames = { "toolbox", "tool box", "tool chest", "tool cabinet" },
})

Catalog.Register("generator", {
    label = "generator", commandName = "generator", isContainer = false,
    aliases = { "generator", "genny", "power generator" },
    objectNames = { "generator" },
})

Catalog.Register("sink", {
    label = "sink", commandName = "sink", isContainer = false,
    aliases = { "sink", "faucet", "tap", "kitchen sink", "bathroom sink" },
    objectNames = { "sink", "faucet" },
})

Catalog.Register("gun_safe", {
    label = "gun safe", commandName = "gun safe", isContainer = true,
    aliases = { "gun safe", "gunsafe", "safe", "weapon locker", "gun locker", "armory locker" },
    objectNames = { "gun safe", "safe", "gun locker", "weapon locker" },
})

Catalog.Register("campfire", {
    label = "campfire", commandName = "campfire", isContainer = false,
    aliases = { "campfire", "fire pit", "firepit", "fire" },
    objectNames = { "campfire", "fire pit", "firepit" },
    special = "campfire",
})

Catalog.Register("bed", {
    label = "bed", commandName = "bed", isContainer = false,
    aliases = { "bed", "cot", "bunk", "sleeping spot" },
    objectNames = { "bed", "cot", "bunk" },
})

Catalog.Register("chair", {
    label = "chair", commandName = "chair", isContainer = false,
    aliases = { "chair", "seat", "bench" },
    objectNames = { "chair", "seat", "bench" },
})

Catalog.Register("door", {
    label = "door", commandName = "door", isContainer = false,
    aliases = { "door", "doorway", "entrance", "back door", "front door" },
    objectNames = { "door", "doorway", "entrance" },
})

Catalog.Register("table", {
    label = "table", commandName = "table", isContainer = true,
    aliases = { "table", "desk", "counter", "counters" },
    objectNames = { "table", "desk", "counter" },
})

Catalog.Register("vehicle", {
    label = "vehicle", commandName = "car", isContainer = true,
    aliases = {
        "car", "truck", "van", "vehicle", "ride",
        "suv", "sedan", "pickup", "trunk", "hood", "glovebox",
    },
    objectNames = { "car", "truck", "van", "vehicle", "trunk", "glovebox" },
    special = "vehicle",
})

Catalog.Register("window", {
    label = "window", commandName = "window", isContainer = false,
    aliases = { "window", "windows", "window sill", "glass" },
    objectNames = { "window" },
})

Catalog.Register("fence", {
    label = "fence", commandName = "fence", isContainer = false,
    aliases = { "fence", "gate", "barricade", "wall", "railing" },
    objectNames = { "fence", "gate", "barricade", "wall" },
})

Catalog.Register("stairs", {
    label = "stairs", commandName = "stairs", isContainer = false,
    aliases = { "stairs", "staircase", "stairway", "steps", "landing" },
    objectNames = { "stairs", "staircase", "stairway" },
})

Catalog.Register("fridge", {
    label = "fridge", commandName = "fridge", isContainer = true,
    aliases = { "fridge", "refrigerator", "freezer", "icebox" },
    objectNames = { "fridge", "refrigerator", "freezer" },
})

Catalog.Register("container", {
    label = "storage", commandName = "crate", isContainer = true,
    aliases = {
        "pantry", "crate", "crates", "shelf", "shelves", "locker", "lockers",
        "cabinet", "cabinets", "cupboard", "cupboards", "kitchen counter",
        "box", "boxes", "drawer", "drawers", "dresser", "wardrobe", "closet",
        "corpse", "body", "bag", "backpack",
    },
    objectNames = {
        "pantry", "crate", "shelf", "shelves", "locker", "cabinet", "cupboard",
        "counter", "box", "drawer", "dresser", "wardrobe", "closet", "corpse", "bag",
    },
})

Catalog.Register("water_source", {
    label = "water source", commandName = "water source", isContainer = false,
    aliases = { "well", "rain barrel", "barrel", "water dispenser", "cooler" },
    objectNames = { "well", "rain barrel", "water dispenser" },
})

Catalog.Register("appliance", {
    label = "appliance", commandName = "stove", isContainer = true,
    aliases = {
        "stove", "oven", "microwave", "grill",
        "tv", "television", "radio",
        "light", "lights", "lamp", "switch", "light switch",
    },
    objectNames = {
        "stove", "oven", "microwave", "grill",
        "tv", "television", "radio", "light", "lamp", "lightswitch",
    },
})

Catalog.Register("curtain", {
    label = "curtain", commandName = "curtain", isContainer = false,
    aliases = { "curtain", "curtains", "sheet", "blinds", "drapes" },
    objectNames = { "curtain", "sheet", "blinds" },
})

return Catalog
