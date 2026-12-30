-- MarketSense item pricing, blacklist filtering, and cosmetic clothing rules
-- for Starting Companion gear budgets.

PNC = PNC or {}
PNC.StartingCompanionBudget = PNC.StartingCompanionBudget or {}

local Budget = PNC.StartingCompanionBudget
Budget.Internal = Budget.Internal or {}
local Internal = Budget.Internal

local function safeMethod(obj, name)
    if Internal.safeMethod then
        return Internal.safeMethod(obj, name)
    end
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj)
    if not ok then return nil end
    return result
end

local function findScriptItem(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    if ScriptManager and ScriptManager.instance and ScriptManager.instance.FindItem then
        local ok, item = pcall(ScriptManager.instance.FindItem, ScriptManager.instance, fullType)
        if ok and item then return item end
    end
    if getScriptManager then
        local sm = getScriptManager()
        if sm and sm.FindItem then
            local ok, item = pcall(sm.FindItem, sm, fullType)
            if ok and item then return item end
        elseif sm and sm.getItem then
            local ok, item = pcall(sm.getItem, sm, fullType)
            if ok and item then return item end
        end
    end
    return nil
end

local function isFunctionalClothingOrContainer(fullType, scriptItem, details)
    local lowerType = string.lower(tostring(fullType or ""))
    if string.find(lowerType, "bag", 1, true)
        or string.find(lowerType, "backpack", 1, true)
        or string.find(lowerType, "duffel", 1, true)
        or string.find(lowerType, "fannypack", 1, true)
        or string.find(lowerType, "satchel", 1, true)
        or string.find(lowerType, "holster", 1, true)
        or string.find(lowerType, "sheath", 1, true)
        or string.find(lowerType, "bulletproof", 1, true)
        or string.find(lowerType, "vest_bullet", 1, true)
        or string.find(lowerType, "armor", 1, true)
        or string.find(lowerType, "armour", 1, true)
        or string.find(lowerType, "helmet", 1, true)
        or string.find(lowerType, "gasmask", 1, true)
        or string.find(lowerType, "hazmat", 1, true)
        or string.find(lowerType, "firefighter", 1, true)
    then
        return true
    end
    if details and type(details) == "table" then
        local cat = tostring(details.category or "")
        if cat == "Container" or cat == "Weapon" or cat == "Tool" or cat == "Medical"
            or cat == "Food" or cat == "Beverage" or cat == "Liquid" or cat == "Electronics"
        then
            return true
        end
    end
    if not scriptItem then
        return false
    end
    local itemType = safeMethod(scriptItem, "getItemType")
    local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
    if typeStr == "Container" or typeStr == "Weapon" or typeStr == "WeaponPart"
        or (ItemType and (itemType == ItemType.CONTAINER or itemType == ItemType.WEAPON
            or itemType == ItemType.WEAPON_PART))
    then
        return true
    end
    local maxCap = tonumber(safeMethod(scriptItem, "getCapacity")) or 0
    if maxCap > 0 then return true end
    local biteDef = tonumber(safeMethod(scriptItem, "getBiteDefense")) or 0
    local scratchDef = tonumber(safeMethod(scriptItem, "getScratchDefense")) or 0
    local bulletDef = tonumber(safeMethod(scriptItem, "getBulletDefense")) or 0
    local insulation = tonumber(safeMethod(scriptItem, "getInsulation")) or 0
    if biteDef > 0 or scratchDef > 10 or bulletDef > 0 or insulation >= 0.75 then
        return true
    end
    local bodyLoc = string.lower(tostring(safeMethod(scriptItem, "getBodyLocation") or ""))
    if string.find(bodyLoc, "back", 1, true)
        or string.find(bodyLoc, "holster", 1, true)
        or string.find(bodyLoc, "fanny", 1, true)
        or string.find(bodyLoc, "belt", 1, true)
        or string.find(bodyLoc, "armor", 1, true)
        or string.find(bodyLoc, "ammo", 1, true)
        or string.find(bodyLoc, "webbing", 1, true)
    then
        return true
    end
    return false
end

local function isCosmeticClothingItem(fullType, scriptItem, details)
    if isFunctionalClothingOrContainer(fullType, scriptItem, details) then
        return false
    end
    if details and type(details) == "table" and tostring(details.category or "") == "Clothing" then
        return true
    end
    if scriptItem then
        local itemType = safeMethod(scriptItem, "getItemType")
        local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
        local bodyLoc = tostring(safeMethod(scriptItem, "getBodyLocation") or "")
        if typeStr == "Clothing"
            or (ItemType and itemType == ItemType.CLOTHING)
            or bodyLoc ~= ""
        then
            return true
        end
    end
    local lowerType = string.lower(tostring(fullType or ""))
    if string.find(lowerType, "tshirt", 1, true)
        or string.find(lowerType, "shirt", 1, true)
        or string.find(lowerType, "trousers", 1, true)
        or string.find(lowerType, "jeans", 1, true)
        or string.find(lowerType, "shoes", 1, true)
        or string.find(lowerType, "sneakers", 1, true)
        or string.find(lowerType, "socks", 1, true)
        or string.find(lowerType, "hat_", 1, true)
        or string.find(lowerType, "glasses", 1, true)
        or string.find(lowerType, "makeup", 1, true)
    then
        return true
    end
    return false
end

local function fallbackItemPrice(fullType, scriptItem)
    local lower = string.lower(tostring(fullType or ""))
    if string.find(lower, "shotgun", 1, true) or string.find(lower, "rifle", 1, true)
        or string.find(lower, "assault", 1, true) or string.find(lower, "katana", 1, true)
    then
        return 180
    end
    if string.find(lower, "pistol", 1, true) or string.find(lower, "revolver", 1, true)
        or string.find(lower, "machete", 1, true) or string.find(lower, "axe", 1, true)
    then
        return 110
    end
    if string.find(lower, "alice", 1, true) or string.find(lower, "big_hiking", 1, true)
        or string.find(lower, "military", 1, true) or string.find(lower, "bulletproof", 1, true)
    then
        return 140
    end
    if string.find(lower, "bag", 1, true) or string.find(lower, "backpack", 1, true)
        or string.find(lower, "duffel", 1, true)
    then
        return 65
    end
    if string.find(lower, "crowbar", 1, true) or string.find(lower, "baseballbat", 1, true)
        or string.find(lower, "sledgehammer", 1, true)
    then
        return 75
    end
    if scriptItem then
        local typeStr = tostring(safeMethod(scriptItem, "getTypeString") or "")
        if typeStr == "Weapon" then
            local maxDmg = tonumber(safeMethod(scriptItem, "getMaxDamage")) or 1
            return math.max(25, math.floor(maxDmg * 45 + 0.5))
        elseif typeStr == "Container" then
            local cap = tonumber(safeMethod(scriptItem, "getCapacity")) or 10
            return math.max(25, math.floor(cap * 4 + 0.5))
        elseif typeStr == "Food" then
            return 10
        elseif typeStr == "Clothing" then
            return 35
        end
    end
    return 15
end

function Budget.IsItemBlacklisted(fullType)
    if type(fullType) ~= "string" or fullType == "" then return false end
    Budget.EnsureMarketSenseReady()
    if type(MarketSense) == "table" then
        if type(MarketSense.IsItemBlacklisted) == "function" then
            local ok, blocked = pcall(MarketSense.IsItemBlacklisted, fullType)
            if ok and blocked == true then return true end
        end
        if MarketSense.RuntimeRules and type(MarketSense.RuntimeRules.shouldSkip) == "function" then
            local ok, skipped = pcall(MarketSense.RuntimeRules.shouldSkip, fullType)
            if ok and skipped == true then return true end
        end
    end
    return false
end

function Budget.GetItemPricing(fullType, options)
    if type(fullType) ~= "string" or fullType == "" then
        return {
            fullType = "",
            price = 0,
            marketPrice = 0,
            cosmeticFree = true,
            blacklisted = false,
            category = "Misc",
            source = "empty",
        }
    end
    options = type(options) == "table" and options or {}
    Budget.EnsureMarketSenseReady()
    local priceCache = Internal.priceCache
    local cached = priceCache and priceCache.entries and priceCache.entries[fullType] or nil
    if cached and options.ignoreCache ~= true then
        return cached
    end

    local scriptItem = findScriptItem(fullType)
    local blacklisted = Budget.IsItemBlacklisted(fullType)
    local details = nil
    local marketPrice = nil
    local source = "fallback"

    if type(MarketSense) == "table" then
        if type(MarketSense.GetPriceDetails) == "function" then
            local ok, d = pcall(MarketSense.GetPriceDetails, fullType, false)
            if ok and type(d) == "table" then
                details = d
                if tonumber(d.price) ~= nil then
                    marketPrice = math.max(0, math.floor(tonumber(d.price) + 0.5))
                    source = "marketsense"
                end
            end
        end
        if marketPrice == nil and type(MarketSense.GetPrice) == "function" then
            local ok, p = pcall(MarketSense.GetPrice, fullType)
            if ok and tonumber(p) ~= nil then
                marketPrice = math.max(0, math.floor(tonumber(p) + 0.5))
                source = "marketsense"
            end
        end
    end

    if not blacklisted and type(details) == "table" then
        local tagLists = { details.tags, details.expandedTags }
        for l = 1, 2 do
            local arr = tagLists[l]
            if type(arr) == "table" then
                for i = 1, #arr do
                    if arr[i] == "Trade.Unsellable" then
                        blacklisted = true
                        break
                    end
                end
            end
            if blacklisted then break end
        end
    end

    local cosmeticFree = isCosmeticClothingItem(fullType, scriptItem, details)
    if marketPrice == nil then
        marketPrice = cosmeticFree and 0 or fallbackItemPrice(fullType, scriptItem)
    end
    local finalPrice = cosmeticFree and 0 or math.max(0, marketPrice)

    local entry = {
        fullType = fullType,
        price = finalPrice,
        marketPrice = marketPrice,
        cosmeticFree = cosmeticFree,
        blacklisted = blacklisted,
        category = details and details.category or (scriptItem and tostring(safeMethod(scriptItem, "getDisplayCategory") or "Misc")) or "Misc",
        source = source,
    }
    if priceCache and priceCache.entries then
        priceCache.entries[fullType] = entry
    end
    return entry
end

function Budget.GetItemPrice(fullType)
    return Budget.GetItemPricing(fullType).price
end

return Budget
