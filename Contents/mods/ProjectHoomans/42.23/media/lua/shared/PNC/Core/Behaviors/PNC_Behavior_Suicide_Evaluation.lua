-- Firearm/ammo eligibility, probability scoring, and cause registration for BehaviorSuicide.

local Suicide = PNC.BehaviorSuicide
local Internal = Suicide.Internal
local safeCall = Internal.SafeCall
local clamp = Internal.Clamp
local logAudit = Internal.LogAudit
local liveBodyFor = Internal.LiveBodyFor
local rebuildCauseOrder = Internal.RebuildCauseOrder
local DEFAULT_ROLES = Internal.Const.DEFAULT_ROLES

local function hasUnlimitedAmmoReserve(record)
    local firearms = PNC.Firearms
    if firearms and type(firearms.HasUnlimitedReserve) == "function" then
        local ok, res = pcall(firearms.HasUnlimitedReserve, record)
        if ok then return res == true end
    end
    return false
end

local function usesInventoryAmmo(record)
    local firearms = PNC.Firearms
    if firearms and type(firearms.UsesInventoryAmmo) == "function" then
        local ok, res = pcall(firearms.UsesInventoryAmmo, record)
        if ok then return res == true end
    end
    return false
end

local function queryMagazineState(record, weaponItem)
    local firearms = PNC.Firearms
    if not firearms or type(firearms.GetMagazineState) ~= "function" then
        return nil
    end
    local ok, mag = pcall(firearms.GetMagazineState, record, weaponItem)
    if ok and type(mag) == "table" then return mag end
    return nil
end

local function consumeOneLooseRound(record, ammoType, excludeItemID)
    local inv = record and record.inventory
    local items = type(inv) == "table" and inv.items or nil
    local inventorySvc = PNC.Inventory
    if not items or not ammoType or not inventorySvc or type(inventorySvc.ApplyDelta) ~= "function" then
        return false
    end
    local target = string.lower(tostring(ammoType))
    for itemID, entry in pairs(items) do
        if itemID ~= excludeItemID and type(entry) == "table"
            and string.lower(tostring(entry.type or entry.fullType or "")) == target
        then
            local count = math.max(1, math.floor(tonumber(entry.count) or 1))
            local op = count > 1
                and { op = "update", itemID = itemID, count = count - 1 }
                or { op = "remove", itemID = itemID }
            local ok = pcall(inventorySvc.ApplyDelta, record, { op }, "suicide_loose_round_consumed")
            if ok then return true end
        end
    end
    return false
end

local function isLiveHandWeapon(item)
    if not item or type(item) == "table" then return false end
    if instanceof then
        local ok, res = pcall(instanceof, item, "HandWeapon")
        if ok then return res == true end
    end
    return safeCall(item, "isRanged") == true
end

local function isAmmoOrAccessoryType(lowerType)
    if lowerType == "" then return false end
    return string.find(lowerType, "shell", 1, true) ~= nil
        or string.find(lowerType, "bullet", 1, true) ~= nil
        or string.find(lowerType, "ammo", 1, true) ~= nil
        or string.find(lowerType, "box", 1, true) ~= nil
        or string.find(lowerType, "clip", 1, true) ~= nil
        or string.find(lowerType, "mag", 1, true) ~= nil
        or string.find(lowerType, "cartridge", 1, true) ~= nil
        or string.find(lowerType, "holster", 1, true) ~= nil
        or string.find(lowerType, "sling", 1, true) ~= nil
        or string.find(lowerType, "scope", 1, true) ~= nil
end

local function classifyFirearmItem(item, record, body, unlimitedReserve)
    if not item then return nil end
    local fullType = ""
    local subCat = ""
    local isRanged = false
    local ammo = nil
    local chambered = false
    local explicitZeroAmmo = false

    if type(item) == "table" then
        fullType = tostring(item.fullType or item.type or item.itemType or "")
        subCat = tostring(item.subCategory or item.category or "")
        if isAmmoOrAccessoryType(string.lower(fullType)) then return nil end
        isRanged = item.isRanged == true
            or string.lower(subCat) == "firearm"
            or (type(item.isRanged) == "function" and safeCall(item, "isRanged") == true)
        if type(item.getFullType) == "function" then
            fullType = tostring(safeCall(item, "getFullType") or fullType)
        end
        if type(item.getSubCategory) == "function" then
            subCat = tostring(safeCall(item, "getSubCategory") or subCat)
            if string.lower(subCat) == "firearm" then isRanged = true end
        end
        if type(item.getCurrentAmmoCount) == "function" then
            ammo = tonumber(safeCall(item, "getCurrentAmmoCount")) or 0
            explicitZeroAmmo = ammo <= 0
        elseif item.currentAmmoCount ~= nil or item.ammoCount ~= nil or item.ammo ~= nil then
            ammo = tonumber(item.currentAmmoCount or item.ammoCount or item.ammo) or 0
            explicitZeroAmmo = ammo <= 0
        end
        if type(item.isRoundChambered) == "function" then
            chambered = safeCall(item, "isRoundChambered") == true
        elseif item.roundChambered ~= nil then
            chambered = item.roundChambered == true
        end
    else
        -- Java InventoryItem userdata: must be an actual HandWeapon, never ComboItem/ammo
        if not isLiveHandWeapon(item) then return nil end
        local r = safeCall(item, "isRanged")
        subCat = tostring(safeCall(item, "getSubCategory") or "")
        isRanged = (r == true) or (string.lower(subCat) == "firearm")
        fullType = tostring(safeCall(item, "getFullType") or safeCall(item, "getType") or "")
        if not isRanged or isAmmoOrAccessoryType(string.lower(fullType)) then return nil end
        -- On IsoZombie in Build 42, live HandWeapon:getCurrentAmmoCount() stays 0
        -- until PNC.Firearms initializes the magazine on first shot.
        ammo = tonumber(safeCall(item, "getCurrentAmmoCount"))
        chambered = safeCall(item, "isRoundChambered") == true
    end

    local lowerType = string.lower(fullType)
    if isAmmoOrAccessoryType(lowerType) then return nil end
    if not isRanged and type(item) == "table" then
        if string.find(lowerType, "pistol", 1, true)
            or string.find(lowerType, "revolver", 1, true)
            or string.find(lowerType, "rifle", 1, true)
            or string.find(lowerType, "shotgun", 1, true)
            or string.find(lowerType, "assault", 1, true)
            or string.find(lowerType, "varmint", 1, true)
        then
            isRanged = true
        end
    end
    if not isRanged then return nil end

    -- Check canonical PNC.Firearms magazine/reserve state when available so
    -- CompanionAmmoRealismEnabled (NPCAmmoConsumption) is respected accurately.
    local magState = queryMagazineState(record, type(item) ~= "table" and item or nil)
    if magState then
        if magState.ammoNotRequired ~= true and magState.unlimitedReserve ~= true then
            local magCount = tonumber(magState.count) or 0
            local looseCount = tonumber(magState.looseAmmo) or 0
            if magCount <= 0 and looseCount <= 0 and not chambered then
                return nil
            end
        end
    elseif not unlimitedReserve then
        if (explicitZeroAmmo or (type(item) ~= "table" and ammo ~= nil and ammo <= 0)) and not chambered then
            return nil
        end
    end

    local descriptor = nil
    if PNC.Firearms and type(PNC.Firearms.Describe) == "function" and fullType ~= "" then
        local ok, desc = pcall(PNC.Firearms.Describe, record, type(item) ~= "table" and item or nil, body)
        if ok and type(desc) == "table" then descriptor = desc end
    end

    local isHandgun
    if descriptor and descriptor.weaponFamily then
        isHandgun = descriptor.weaponFamily == "handgun"
    else
        isHandgun = string.find(lowerType, "pistol", 1, true) ~= nil
            or string.find(lowerType, "revolver", 1, true) ~= nil
            or string.find(lowerType, "handgun", 1, true) ~= nil
            or string.find(lowerType, "deagle", 1, true) ~= nil
            or string.find(lowerType, "m9", 1, true) ~= nil
            or string.find(lowerType, "m1911", 1, true) ~= nil
    end

    local weaponLabel
    if string.find(lowerType, "revolver", 1, true) then
        weaponLabel = "revolver"
    elseif isHandgun then
        weaponLabel = "pistol"
    elseif string.find(lowerType, "shotgun", 1, true) then
        weaponLabel = "shotgun"
    elseif string.find(lowerType, "rifle", 1, true) or string.find(lowerType, "varmint", 1, true) then
        weaponLabel = "rifle"
    else
        weaponLabel = "gun"
    end

    return {
        kind = isHandgun and "handgun" or "rifle",
        item = item,
        fullType = fullType ~= "" and fullType or (isHandgun and "Base.Pistol" or "Base.HuntingRifle"),
        weaponLabel = weaponLabel,
        shotSound = descriptor and descriptor.shotSound or nil,
        soundRadius = descriptor and descriptor.soundRadius or nil,
        soundVolume = descriptor and descriptor.soundVolume or nil,
    }
end

function Suicide.FindFirearm(record, liveZombie)
    if type(record) ~= "table" then return nil end
    local body = liveZombie or liveBodyFor(record)
    local unlimited = hasUnlimitedAmmoReserve(record)
    if body then
        local primary = safeCall(body, "getPrimaryHandItem")
        local found = classifyFirearmItem(primary, record, body, unlimited)
        if found then return found end
        local inv = safeCall(body, "getInventory")
        local items = inv and safeCall(inv, "getItems") or nil
        local count = tonumber(items and safeCall(items, "size")) or 0
        for i = 0, count - 1 do
            local candidate = safeCall(items, "get", i)
            found = classifyFirearmItem(candidate, record, body, unlimited)
            if found then return found end
        end
    end
    local eq = type(record.equipment) == "table" and record.equipment or nil
    if eq then
        local found = classifyFirearmItem(eq.primary or eq.primaryWeapon or eq.weapon, record, body, unlimited)
        if found then return found end
        if type(eq.primaryFullType) == "string" and eq.primaryFullType ~= "" then
            found = classifyFirearmItem(
                { fullType = eq.primaryFullType, currentAmmoCount = eq.primaryAmmo },
                record, body, unlimited
            )
            if found then return found end
        end
    end
    -- Scan canonical PNC persistent inventory (both map record.inventory.items and flat array)
    local inv = type(record.inventory) == "table" and record.inventory or nil
    if inv then
        if type(inv.items) == "table" then
            for _, entry in pairs(inv.items) do
                local found = classifyFirearmItem(entry, record, body, unlimited)
                if found then return found end
            end
        end
        for i = 1, #inv do
            local found = classifyFirearmItem(inv[i], record, body, unlimited)
            if found then return found end
        end
    end
    return nil
end

local function hasTrait(record, traitId)
    local target = string.lower(tostring(traitId or ""))
    if target == "" or type(record) ~= "table" then return false end
    if PNC.NPCTraitContext and type(PNC.NPCTraitContext.HasTrait) == "function" then
        local ok, res = pcall(PNC.NPCTraitContext.HasTrait, record, traitId)
        if ok and res == true then return true end
    end
    local traits = record.traits
    if type(traits) ~= "table" then return false end
    if traits[traitId] == true or traits[target] == true then return true end
    for i = 1, #traits do
        if string.lower(tostring(traits[i] or "")) == target then return true end
    end
    return false
end

local function readNeed(record, key)
    if PNC.IndividualNeeds and type(PNC.IndividualNeeds.Get) == "function" then
        local v = tonumber(PNC.IndividualNeeds.Get(record, key))
        if v ~= nil then return v end
    end
    local needs = type(record.needs) == "table" and record.needs or nil
    if needs and tonumber(needs[key]) ~= nil then return tonumber(needs[key]) end
    local stats = type(record.conditionStats) == "table" and record.conditionStats or nil
    return stats and tonumber(stats[key]) or 0
end

local function readPersonality(record, key)
    local p = type(record.personality) == "table" and record.personality or nil
    return p and tonumber(p[key]) or 0.5
end

-- Cause-agnostic probability model combining base cause weight, traits,
-- personality, needs/stress/pain, and normalized urgency [0, 1].
function Suicide.ComputeChance(record, ctx)
    if type(record) ~= "table" then return 0 end
    ctx = type(ctx) == "table" and ctx or {}
    local baseChance = tonumber(ctx.baseChance) or 0.25
    local urgency = clamp(tonumber(ctx.urgency) or 0, 0, 1)

    local chance = baseChance

    if hasTrait(record, "iron_nerves") or hasTrait(record, "brave") or hasTrait(record, "desensitized") then
        chance = chance + 0.18
    end
    if hasTrait(record, "frayed_nerves") or hasTrait(record, "cowardly") then
        chance = chance - 0.12
    end
    if hasTrait(record, "friendly") or hasTrait(record, "protective") or hasTrait(record, "warm") then
        chance = chance + 0.10
    end
    if hasTrait(record, "withdrawn") or hasTrait(record, "reserved") then
        chance = chance + 0.08
    end
    if hasTrait(record, "hardy") or hasTrait(record, "second_wind") then
        chance = chance - 0.08
    end

    local courage = math.max(readPersonality(record, "courage"), readPersonality(record, "resolve"))
    if courage >= 0.65 then chance = chance + 0.08 end

    local altruism = math.max(
        readPersonality(record, "altruism"),
        readPersonality(record, "loyalty"),
        readPersonality(record, "empathy")
    )
    if ctx.hasWitness == true and altruism >= 0.65 then
        chance = chance + 0.10
    end

    local stress = math.max(readNeed(record, "stress"), readNeed(record, "depression"))
    if stress >= 0.60 then chance = chance + 0.10 end

    local pain = readNeed(record, "pain")
    if pain >= 0.70 then chance = chance + 0.08 end

    chance = chance + urgency * 0.20

    return clamp(chance, 0.05, 0.85)
end

function Suicide.RegisterCause(causeId, spec)
    causeId = tostring(causeId or "")
    if causeId == "" or type(spec) ~= "table" then return false end
    local roles = {}
    for k, v in pairs(DEFAULT_ROLES) do
        roles[k] = (type(spec.roles) == "table" and spec.roles[k]) or v
    end
    Suicide.Causes[causeId] = {
        id = causeId,
        priority = tonumber(spec.priority) or 50,
        baseChance = tonumber(spec.baseChance) or 0.25,
        poolID = tostring(spec.poolID or "semantic.companion.need_request"),
        topic = tostring(spec.topic or "knox_distress"),
        deathReason = tostring(spec.deathReason or (causeId .. "_suicide")),
        roles = roles,
        evaluate = type(spec.evaluate) == "function" and spec.evaluate or nil,
        onBeforeKill = type(spec.onBeforeKill) == "function" and spec.onBeforeKill or nil,
    }
    rebuildCauseOrder()
    return true
end

function Suicide.UnregisterCause(causeId)
    causeId = tostring(causeId or "")
    if not Suicide.Causes[causeId] then return false end
    Suicide.Causes[causeId] = nil
    rebuildCauseOrder()
    return true
end


Internal.ConsumeOneLooseRound = consumeOneLooseRound
Internal.HasUnlimitedAmmoReserve = hasUnlimitedAmmoReserve
Internal.UsesInventoryAmmo = usesInventoryAmmo
Internal.IsLiveHandWeapon = isLiveHandWeapon
