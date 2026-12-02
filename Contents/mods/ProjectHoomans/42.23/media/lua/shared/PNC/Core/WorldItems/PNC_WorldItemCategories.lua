-- Canonical world-item scavenge category definitions backed by MarketSense tags.
-- Covers 100% of MarketSense's 12 root categories (with Ammo and Liquids/Drinks
-- separated for tactical looting control) so "All" matches every item in PZ.
PNC = PNC or {}
PNC.WorldItemCategories = PNC.WorldItemCategories or {}

local Categories = PNC.WorldItemCategories

Categories.ORDER = {
    "food",
    "water",
    "medical",
    "weapons",
    "ammo",
    "tools",
    "containers",
    "clothing",
    "electronics",
    "literature",
    "materials",
    "building",
    "misc",
}

Categories.DEFINITIONS = {
    food = {
        id = "food", order = 10,
        labelKey = "UI_PNC_ScavengeCategory_Food", label = "Food",
        speechLabel = "food",
    },
    water = {
        id = "water", order = 20,
        labelKey = "UI_PNC_ScavengeCategory_Water", label = "Drinks & Liquids",
        speechLabel = "water and drinks",
    },
    medical = {
        id = "medical", order = 30,
        labelKey = "UI_PNC_ScavengeCategory_Medical", label = "Medical",
        speechLabel = "medical supplies",
    },
    weapons = {
        id = "weapons", order = 40,
        labelKey = "UI_PNC_ScavengeCategory_Weapons", label = "Weapons",
        speechLabel = "weapons",
    },
    ammo = {
        id = "ammo", order = 50,
        labelKey = "UI_PNC_ScavengeCategory_Ammo", label = "Ammo",
        speechLabel = "ammo",
    },
    tools = {
        id = "tools", order = 60,
        labelKey = "UI_PNC_ScavengeCategory_Tools", label = "Tools & Cooking",
        speechLabel = "tools",
    },
    containers = {
        id = "containers", order = 70,
        labelKey = "UI_PNC_ScavengeCategory_Containers", label = "Bags & Containers",
        speechLabel = "bags and containers",
    },
    clothing = {
        id = "clothing", order = 80,
        labelKey = "UI_PNC_ScavengeCategory_Clothing", label = "Clothing & Gear",
        speechLabel = "clothing",
    },
    electronics = {
        id = "electronics", order = 90,
        labelKey = "UI_PNC_ScavengeCategory_Electronics", label = "Electronics",
        speechLabel = "electronics",
    },
    literature = {
        id = "literature", order = 100,
        labelKey = "UI_PNC_ScavengeCategory_Literature", label = "Literature",
        speechLabel = "books and literature",
    },
    materials = {
        id = "materials", order = 110,
        labelKey = "UI_PNC_ScavengeCategory_Materials", label = "Resources & Materials",
        speechLabel = "materials",
    },
    building = {
        id = "building", order = 120,
        labelKey = "UI_PNC_ScavengeCategory_Building", label = "Building & Farming",
        speechLabel = "building and farming gear",
    },
    misc = {
        id = "misc", order = 130,
        labelKey = "UI_PNC_ScavengeCategory_Misc", label = "Entertainment & Misc",
        speechLabel = "entertainment and misc items",
    },
}

local ALIASES = {
    drink = "water",
    drinks = "water",
    beverage = "water",
    liquid = "water",
    hydration = "water",
    meds = "medical",
    firstaid = "medical",
    weapon = "weapons",
    firearm = "weapons",
    ammunition = "ammo",
    tool = "tools",
    cooking = "tools",
    container = "containers",
    bag = "containers",
    bags = "containers",
    backpack = "containers",
    clothes = "clothing",
    apparel = "clothing",
    electronic = "electronics",
    book = "literature",
    books = "literature",
    skillbook = "literature",
    material = "materials",
    resource = "materials",
    resources = "materials",
    gardening = "building",
    farming = "building",
    furniture = "building",
    entertainment = "misc",
    media = "misc",
    vhs = "misc",
    recreation = "misc",
    junk = "misc",
    memento = "misc",
}

local MS_ROOT_TO_CATEGORY = {
    Food = "food",
    Beverage = "water",
    Liquid = "water",
    Medical = "medical",
    Weapon = "weapons",
    Tool = "tools",
    Container = "containers",
    Clothing = "clothing",
    Electronics = "electronics",
    Literature = "literature",
    Resource = "materials",
    Building = "building",
    Misc = "misc",
}

local MS_AMMO_TOKENS = {
    Ammo = true,
    AmmoBox = true,
    AmmoCarton = true,
    AmmoMag = true,
}

local function safeRead(obj, method)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj)
    if not ok then return nil end
    return val
end

local function hasPrefix(text, prefix)
    return type(text) == "string" and string.sub(text, 1, #prefix) == prefix
end

function Categories.ResolveID(raw)
    local key = string.lower(tostring(raw or ""))
    if Categories.DEFINITIONS[key] then return key end
    return ALIASES[key]
end

function Categories.Get(id)
    local resolved = Categories.ResolveID(id)
    return resolved and Categories.DEFINITIONS[resolved] or nil
end

function Categories.List()
    local output = {}
    for index = 1, #Categories.ORDER do
        output[#output + 1] = Categories.DEFINITIONS[Categories.ORDER[index]]
    end
    return output
end

function Categories.Defaults(defaultValue)
    local output = {}
    local enabled = defaultValue == true
    for index = 1, #Categories.ORDER do
        output[Categories.ORDER[index]] = enabled
    end
    return output
end

function Categories.NormalizeCategories(value)
    local output = Categories.Defaults(false)
    if type(value) ~= "table" then return output end
    for key, entry in pairs(value) do
        local resolved = Categories.ResolveID(key)
        if resolved and entry == true then
            output[resolved] = true
        elseif type(key) == "number" and type(entry) == "string" then
            local fromList = Categories.ResolveID(entry)
            if fromList then output[fromList] = true end
        end
    end
    return output
end

function Categories.HasAnyEnabled(value)
    if type(value) ~= "table" then return false end
    for index = 1, #Categories.ORDER do
        if value[Categories.ORDER[index]] == true then
            return true
        end
    end
    return false
end

-- Maps a MarketSense tag payload (`MarketSense.GetTags(fullType)`) to a canonical
-- WorldItemCategories ID. Always returns a valid category ID (defaults to "misc").
function Categories.FromMarketSenseTags(msTags)
    if type(msTags) ~= "table" then return nil end
    local primary = tostring(msTags.primary or "")
    local root = tostring(msTags.category or "")
    local expanded = type(msTags.expandedTags) == "table" and msTags.expandedTags or msTags.tags

    -- 1. Distinguish Ammo (which MarketSense files under root "Weapon")
    if MS_AMMO_TOKENS[primary] then
        return "ammo"
    end
    if type(expanded) == "table" then
        for i = 1, #expanded do
            local t = expanded[i]
            if MS_AMMO_TOKENS[t] then return "ammo" end
        end
    end

    -- 2. Distinguish Beverages & Liquids (Beverage is filed under root "Food")
    if hasPrefix(primary, "Beverage") or hasPrefix(primary, "Liquid") then
        return "water"
    end
    if type(expanded) == "table" then
        for i = 1, #expanded do
            local t = expanded[i]
            if t == "Beverage" or t == "Liquid" or hasPrefix(t, "Beverage") then
                return "water"
            end
        end
    end

    -- 3. Direct MarketSense root category mapping (covers all 12 MarketSense roots)
    if root ~= "" and MS_ROOT_TO_CATEGORY[root] then
        return MS_ROOT_TO_CATEGORY[root]
    end
    if primary ~= "" and MS_ROOT_TO_CATEGORY[primary] then
        return MS_ROOT_TO_CATEGORY[primary]
    end
    return "misc"
end

-- Primary MarketSense-driven item classifier used by all scavenging/looting code.
-- Falls back to lightweight item properties only when MarketSense is unavailable
-- (e.g. minimal headless unit tests), and defaults to "misc" so "All" never misses.
function Categories.ClassifyItem(item)
    if not item then return nil end
    if type(item) == "table" and type(item.category) == "string" and item.category ~= "" then
        local resolved = Categories.ResolveID(item.category)
        if resolved then return resolved end
    end

    local fullType = tostring(safeRead(item, "getFullType")
        or (type(item) == "table" and (item.fullType or item.type)) or "")

    -- Primary path: MarketSense cached tag taxonomy (O(1) via RuntimeCache / ItemsRegistry)
    local ms = MarketSense
    if fullType ~= "" and type(ms) == "table" and type(ms.GetTags) == "function" then
        local okMs, tagInfo = pcall(ms.GetTags, fullType)
        if okMs and type(tagInfo) == "table" and (tagInfo.primary or tagInfo.category) then
            local mapped = Categories.FromMarketSenseTags(tagInfo)
            if mapped then return mapped end
        end
    end

    -- Fallback when MarketSense is not loaded (e.g., standalone Lua smoke tests)
    local ftLow = string.lower(fullType)
    local dispCat = string.lower(tostring(safeRead(item, "getDisplayCategory") or safeRead(item, "getCategory") or ""))
    local hunger = tonumber(safeRead(item, "getHungerChange") or (type(item) == "table" and item.hungerChange)) or 0
    local thirst = tonumber(safeRead(item, "getThirstChange") or (type(item) == "table" and item.thirstChange)) or 0
    local calories = tonumber(safeRead(item, "getCalories") or (type(item) == "table" and item.calories)) or 0

    if thirst < 0 or dispCat == "water" or string.find(ftLow, "water", 1, true) then
        return "water"
    end
    if hunger < 0 or calories > 0 or dispCat == "food" then
        return "food"
    end
    if dispCat == "firstaid" or dispCat == "medical"
        or string.find(ftLow, "bandage", 1, true) or string.find(ftLow, "pills", 1, true)
    then
        return "medical"
    end
    if dispCat == "ammo" or string.find(ftLow, "bullets", 1, true) or string.find(ftLow, "shells", 1, true) then
        return "ammo"
    end
    if dispCat == "weapon" or safeRead(item, "isRanged") == true then
        return "weapons"
    end
    if dispCat == "tool" or dispCat == "cooking" then return "tools" end
    if dispCat == "container" or dispCat == "bag" then return "containers" end
    if dispCat == "clothing" or dispCat == "accessory" then return "clothing" end
    if dispCat == "electronics" or dispCat == "communications" then return "electronics" end
    if dispCat == "literature" or dispCat == "skillbook" then return "literature" end
    if dispCat == "material" or dispCat == "junk" then return "materials" end
    if dispCat == "gardening" or dispCat == "furniture" or dispCat == "camping" then return "building" end
    return "misc"
end

function Categories.FormatSummary(value)
    if type(value) ~= "table" then return nil, 0 end
    local enabled = {}
    local total = #Categories.ORDER
    for index = 1, total do
        local id = Categories.ORDER[index]
        if value[id] == true then
            local def = Categories.DEFINITIONS[id]
            enabled[#enabled + 1] = (def and def.speechLabel)
                or string.lower(tostring(def and def.label or id))
        end
    end
    local count = #enabled
    if count == 0 or count >= total then return nil, count end
    local gram = PNC.ConvoEngine and PNC.ConvoEngine.GrammarJoin or nil
    if gram and type(gram.JoinNaturalList) == "function" then
        return gram.JoinNaturalList(enabled), count
    end
    if count == 1 then return enabled[1], 1 end
    if count == 2 then return enabled[1] .. " and " .. enabled[2], 2 end
    local head = {}
    for i = 1, count - 1 do head[i] = enabled[i] end
    return table.concat(head, ", ") .. ", and " .. enabled[count], count
end

return Categories
