-- Actor-agnostic opportunistic looting policy & safe-zone boundary guard.
-- Shared by BOTH player followers (reading PNC.ScavengePolicy) and AI-owned NPCs
-- (mobile scavengers, roamers, raiders/looters).
--
-- Safe-zone rule:
--   * No NPC (player follower OR AI) grabs items inside player settlement/safehouse
--     bounds OR NPC settlement bounds.
--   * Custom override (`allowProtectedZoneTheft = true` or looter/raider variant)
--     explicitly allows stealing from protected zones.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorldLoot = PNC.WorldLoot or {}

local WorldLoot = PNC.WorldLoot

function WorldLoot.IsAuditEnabled()
    local diag = PNC.PerformanceScalingDiagnostics
    return diag ~= nil and diag.WorldLootAuditEnabled == true
end

function WorldLoot.Audit(eventName, fields)
    local diag = PNC.PerformanceScalingDiagnostics
    if not diag or diag.WorldLootAuditEnabled ~= true then return false end
    if type(diag.LogWorldLootAudit) == "function" then
        return diag.LogWorldLootAudit(eventName, fields)
    end
    return false
end

local LOOTER_ROLES = {
    looter = true,
    raider = true,
    bandit = true,
    thief = true,
}

local function isCommercialOrNonScavengeAI(record)
    if type(record) ~= "table" then return false end
    local fArch = record.factionArchetypeID
        or (type(record.affiliation) == "table" and record.affiliation.factionArchetypeID)
        or nil
    if tostring(fArch or "") == "DT.trader" then return true end
    local fID = record.factionID
        or (type(record.affiliation) == "table" and record.affiliation.factionID)
        or nil
    if fID and PNC.Factions and type(PNC.Factions.Get) == "function" then
        local fac = PNC.Factions.Get(fID)
        if type(fac) == "table" then
            if tostring(fac.archetypeID or "") == "DT.trader" then return true end
            if type(fac.tags) == "table" and fac.tags.dynamicTrading == true then
                return true
            end
        end
    end
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local popReg = sw and sw.PopulationRegistry or nil
    if popReg and type(popReg.AllowsPassiveScavenge) == "function" then
        if fArch and popReg.AllowsPassiveScavenge(fArch) == false then
            return true
        end
        local gType = record.groupType or (record.generation and record.generation.groupType)
        if gType and popReg.AllowsPassiveScavenge(gType) == false then
            return true
        end
    end
    return false
end

local function isOwnedColonist(record)
    if type(record) ~= "table" then return false end
    if record.recruited == true or record.ownerId ~= nil or record.ownerKey ~= nil then
        return true
    end
    local aff = type(record.affiliation) == "table" and record.affiliation or nil
    if aff and (aff.isPlayerFaction == true or aff.factionID == "player") then
        return true
    end
    return false
end

function WorldLoot.IsLooterVariant(record)
    if type(record) ~= "table" then return false end
    if record.allowProtectedZoneTheft == true or record.ignoreSafeZones == true then
        return true
    end
    local variant = string.lower(tostring(record.lootVariant or ""))
    if LOOTER_ROLES[variant] then return true end
    local role = string.lower(tostring(record.role or (record.affiliation and record.affiliation.role) or ""))
    if LOOTER_ROLES[role] then return true end
    return false
end

local function checkPlayerSettlementBounds(x, y, z)
    local repo = PNC.SettlementRepository
    if type(repo) ~= "table" then return false, nil end
    local list = nil
    if type(repo.List) == "function" then
        list = repo.List()
    elseif type(repo.Bases) == "table" then
        list = repo.Bases
    elseif type(repo.Data) == "table" and type(repo.Data.bases) == "table" then
        list = repo.Data.bases
    end
    if type(list) ~= "table" then return false, nil end

    local Zones = PsychopatzCore and PsychopatzCore.ZoneRegistry or nil
    local GridRegion = PsychopatzCore and PsychopatzCore.GridRegion or nil

    for id, base in pairs(list) do
        if type(base) == "table" then
            -- 1. Exact PC_ZoneRegistry / PC_GridRegion geometry check
            if base.baseZoneId and Zones and type(Zones.get) == "function" and GridRegion then
                local zone = Zones.get(base.baseZoneId)
                local geom = zone and zone.geometry or nil
                if geom then
                    local inside = (type(GridRegion.containsPoint) == "function"
                        and GridRegion.containsPoint(geom, x, y, z))
                        or (type(GridRegion.containsXY) == "function"
                            and GridRegion.containsXY(geom, x, y))
                    if inside then return true, tostring(base.id or id) end
                end
            end
            -- 2. Bounding-box / center-radius fallback for lightweight settlement records
            local bx, by = tonumber(base.x), tonumber(base.y)
            local br = tonumber(base.radius)
            if bx and by and br and br > 0 then
                local dx, dy = x - bx, y - by
                if (dx * dx + dy * dy) <= (br * br) then
                    return true, tostring(base.id or id)
                end
            end
        end
    end
    return false, nil
end

local function checkNpcSettlementBounds(x, y, z)
    local comms = PNC.Communities
    local cMath = PNC.CommunityMath
    if type(comms) ~= "table" or type(cMath) ~= "table"
        or type(cMath.IsInsideHomeArea) ~= "function"
    then
        return false, nil
    end
    local all = nil
    if type(comms.List) == "function" then
        all = comms.List()
    elseif type(comms.GetAll) == "function" then
        all = comms.GetAll()
    elseif type(comms.Data) == "table" and type(comms.Data.communities) == "table" then
        all = comms.Data.communities
    end
    if type(all) ~= "table" then return false, nil end
    for id, community in pairs(all) do
        if type(community) == "table" and cMath.IsInsideHomeArea(community, x, y, z) then
            return true, tostring(community.id or id)
        end
    end
    return false, nil
end

local function checkVanillaSafeHouse(x, y, z)
    if not SafeHouse or type(SafeHouse.getSafeHouse) ~= "function" then
        return false, nil
    end
    local cell = getCell and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then
        return false, nil
    end
    local sq = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    if not sq then return false, nil end
    local ok, sh = pcall(SafeHouse.getSafeHouse, sq)
    if ok and sh ~= nil then
        return true, "safehouse"
    end
    return false, nil
end

-- Returns (isProtected, zoneKind, zoneId) for a world coordinate.
function WorldLoot.IsInProtectedSafeZone(x, y, z)
    x, y, z = tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0
    local inPlayer, pId = checkPlayerSettlementBounds(x, y, z)
    if inPlayer then return true, "player_settlement", pId end

    local inNpc, nId = checkNpcSettlementBounds(x, y, z)
    if inNpc then return true, "npc_settlement", nId end

    local inSH, shId = checkVanillaSafeHouse(x, y, z)
    if inSH then return true, "safehouse", shId end

    return false, nil, nil
end

local function isOwnSettlement(record, zoneKind, zoneId)
    if type(record) ~= "table" then return false end
    if (zoneKind == "player_settlement" or zoneKind == "safehouse") and isOwnedColonist(record) then
        return true
    end
    if zoneKind == "npc_settlement" and zoneId ~= nil then
        local ownCid = record.communityID or record.homeCommunityId
            or (record.affiliation and (record.affiliation.communityID or record.affiliation.homeCommunityId))
        if ownCid ~= nil and tostring(ownCid) == tostring(zoneId) then
            return true
        end
    end
    return false
end

-- Enforces safe-zone protection for BOTH player followers and AI NPCs.
-- Smart self-protection: an NPC NEVER steals from its own home settlement/colony
-- even when `allowProtectedZoneTheft` / `allowStealing` is enabled.
function WorldLoot.CanLootAt(record, x, y, z, policy)
    local protected, zoneKind, zoneId = WorldLoot.IsInProtectedSafeZone(x, y, z)
    if not protected then
        return true, nil
    end
    if isOwnSettlement(record, zoneKind, zoneId) then
        if type(policy) == "table" and policy.explicitPlayerOrder == true then
            return true, nil
        end
        return false, "own_settlement", zoneId
    end
    if type(policy) == "table" and policy.allowProtectedZoneTheft == true then
        return true, nil
    end
    if WorldLoot.IsLooterVariant(record) then
        return true, nil
    end
    return false, zoneKind, zoneId
end

-- Resolves a unified loot policy for ANY actor (player follower OR AI-owned NPC).
function WorldLoot.ResolvePolicy(record, ownerPlayer)
    if type(record) ~= "table" or record.alive == false then
        return { enabled = false }
    end
    -- Per-NPC explicit disable turns off passive opportunistic looting, while
    -- still preserving the player's ScavengePolicy categories/autoGrab so
    -- explicit player orders ("Tell squad to loot" / dialogue commands) inherit
    -- the exact same scavenge filters without a split system.
    local npcDisabled = (record.opportunisticLootEnabled == false)
    local theftAllowed = WorldLoot.IsLooterVariant(record)

    -- 1. Player-owned follower/colonist: driven by WorkPolicy ("Scavenge") +
    --    strict per-colonist PNC.ScavengePolicy.GetNpcSnapshot(record.id).
    if isOwnedColonist(record) then
        local sp = PNC.ScavengePolicy
        local npcId = record.id ~= nil and tostring(record.id) or ""
        local npcSnap = nil
        if sp and type(sp.GetNpcSnapshot) == "function" and npcId ~= "" then
            npcSnap = sp.GetNpcSnapshot(npcId)
        end
        local ownerSnap = nil
        if not npcSnap then
            if sp and type(sp.Snapshot) == "function" and ownerPlayer then
                ownerSnap = sp.Snapshot(ownerPlayer)
            elseif sp and type(sp.Data) == "table" and type(sp.Data.owners) == "table" then
                local key = record.ownerKey or record.ownerId
                ownerSnap = key and sp.Data.owners[tostring(key)] or nil
            end
        end
        local wp = PNC.WorkPolicy
        local workAllowed = true
        if wp and type(wp.IsEnabled) == "function" then
            workAllowed = wp.IsEnabled(record, "Scavenge") == true
        end
        local activeSnap = npcSnap or ownerSnap
        local prefs = (activeSnap and activeSnap.preferences) or {
            containers = true, floorItems = true, corpses = true,
            allowStealing = false, opportunisticScavenge = false,
        }
        local ownerEnabled = (ownerSnap == nil) or (ownerSnap.enabled ~= false)
        local opportunisticOn
        if record.opportunisticLootEnabled ~= nil then
            opportunisticOn = record.opportunisticLootEnabled == true
        else
            opportunisticOn = prefs.opportunisticScavenge == true
        end
        local enabled = (not npcDisabled) and workAllowed and ownerEnabled and opportunisticOn
        return {
            enabled = enabled,
            preferences = prefs,
            categories = (activeSnap and activeSnap.categories) or {},
            autoGrab = (activeSnap and activeSnap.autoGrab) or {},
            hasConfiguredPolicy = activeSnap ~= nil,
            allowProtectedZoneTheft = theftAllowed or (prefs.allowStealing == true),
            actorKind = "colonist",
        }
    end

    -- 2. AI-owned NPC (mobile scavengers, roamers, raiders/looters)
    -- Traders/caravans and non-scavenge PopulationRegistry patrols do not
    -- passively loot player neighborhoods unless explicitly enabled.
    local isMobile = true
    if isCommercialOrNonScavengeAI(record) and record.opportunisticLootEnabled ~= true then
        return { enabled = false, actorKind = "ai_non_scavenge" }
    end
    if PNC.WorldHourNeeds and type(PNC.WorldHourNeeds.HasSettlementBacking) == "function" then
        local backed = PNC.WorldHourNeeds.HasSettlementBacking(record, "hunger")
        if backed and not theftAllowed and record.opportunisticLootEnabled ~= true then
            isMobile = false
        end
    end
    local enabled = (not npcDisabled) and (isMobile or theftAllowed or (record.opportunisticLootEnabled == true))
    local categories = {
        food = true,
        water = true,
        medical = true,
        ammo = true,
        weapons = theftAllowed,
        tools = false,
        materials = false,
        clothing = false,
    }
    return {
        enabled = enabled,
        preferences = {
            containers = true,
            floorItems = true,
            corpses = true,
        },
        categories = categories,
        autoGrab = {},
        allowProtectedZoneTheft = theftAllowed,
        actorKind = theftAllowed and "looter" or "ai_scavenger",
    }
end


-- Resolves the effective policy for an explicit player-directed loot order
-- ("Tell squad to loot" button or dialogue loot command). Always inherits the
-- player's active ScavengePolicy categories/autoGrab/preferences and forces
-- `enabled = true` + `explicitPlayerOrder = true` so passive opportunistic
-- toggles and own-settlement guards do not silently cancel direct commands.
function WorldLoot.ResolveEffectiveOrderPolicy(record, ownerPlayer, basePolicy)
    local policy = type(basePolicy) == "table" and basePolicy
        or WorldLoot.ResolvePolicy(record, ownerPlayer)
    local cats = type(policy) == "table" and type(policy.categories) == "table"
        and policy.categories or {}
    local prefs = type(policy) == "table" and type(policy.preferences) == "table"
        and policy.preferences or { containers = true, floorItems = true, corpses = true }
    local hasConfiguredPolicy = type(basePolicy) == "table"
        or (PNC.ScavengePolicy ~= nil and type(policy) == "table" and policy.hasConfiguredPolicy ~= false)
    return {
        enabled = true,
        explicitPlayerOrder = true,
        categories = cats,
        autoGrab = (type(policy) == "table" and type(policy.autoGrab) == "table") and policy.autoGrab or {},
        hasConfiguredPolicy = hasConfiguredPolicy,
        preferences = prefs,
        allowProtectedZoneTheft = (type(policy) == "table" and policy.allowProtectedZoneTheft == true) or false,
        actorKind = (type(policy) == "table" and policy.actorKind) or "colonist",
    }
end

local function readMethod(obj, method)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj)
    if not ok then return nil end
    return val
end

-- Classifies a PZ InventoryItem or lightweight item table via the unified
-- MarketSense-backed PNC.WorldItemCategories classifier (zero split logic).
function WorldLoot.ClassifyItem(item)
    if not item then return nil end
    local wic = PNC.WorldItemCategories
    if not wic and type(require) == "function" then
        local ok, loaded = pcall(require, "PNC/Core/WorldItems/PNC_WorldItemCategories")
        if ok and type(loaded) == "table" then
            wic = loaded
        else
            wic = PNC.WorldItemCategories
        end
    end
    if wic and type(wic.ClassifyItem) == "function" then
        return wic.ClassifyItem(item)
    end
    if readMethod(item, "IsFood") == true then
        return "food"
    end
    local cat = readMethod(item, "getCategory")
    if type(cat) == "string" and cat ~= "" then
        return string.lower(cat)
    end
    if type(item) == "table" and type(item.category) == "string" then
        return string.lower(item.category)
    end
    return "misc"
end

function WorldLoot.MatchesPolicy(item, policy)
    if not item or type(policy) ~= "table" or policy.enabled ~= true then
        return false, nil
    end
    local ft = tostring(readMethod(item, "getFullType") or (type(item) == "table" and item.fullType) or "")
    if ft ~= "" and type(policy.autoGrab) == "table" and policy.autoGrab[ft] == true then
        return true, "auto_grab"
    end
    local cat = WorldLoot.ClassifyItem(item)
    if cat and type(policy.categories) == "table" and policy.categories[cat] == true then
        return true, cat
    end
    return false, nil
end

local GENERIC_FILTERS = {
    [""] = true,
    all = true,
    everything = true,
    items = true,
    supplies = true,
    stuff = true,
    loot = true,
}

local EXPLICIT_FILTER_KEYWORDS = {
    food = { "food", "canned", "bread", "meat", "fruit", "veg", "chip", "cereal", "snack", "chocolate", "soup", "stew" },
    water = { "water", "bottle", "pop", "soda", "juice", "milk", "coffee", "tea", "drink" },
    medical = { "bandage", "ripped", "alcohol", "disinfect", "pills", "painkiller", "antibiotic", "suture", "firstaid", "medkit", "splint", "gauze", "vitamins", "beta" },
    weapons = { "axe", "bat", "crowbar", "knife", "machete", "katana", "hammer", "pipe", "pistol", "shotgun", "rifle", "revolver", "gun", "spear", "sword", "club" },
    ammo = { "bullets", "shells", "ammo", "magazine", "clip", "box" },
    tools = { "screwdriver", "saw", "wrench", "hammer", "pliers", "welding", "torch", "crowbar", "jack", "lug", "axe", "sledge", "trowel", "shovel" },
    materials = { "plank", "nail", "screw", "wood", "log", "sheet", "metal", "duct", "tape", "glue", "rope", "wire", "twine", "thread", "cloth", "leather", "scrap" },
    clothing = { "shirt", "jacket", "coat", "pants", "jeans", "boots", "shoes", "gloves", "hat", "helmet", "vest", "bag", "backpack", "poncho", "sweater", "hoodie" },
}

function WorldLoot.IsGenericFilter(filter)
    local f = string.lower(tostring(filter or ""))
    f = string.match(f, "^%s*(.-)%s*$") or ""
    return GENERIC_FILTERS[f] == true
end

function WorldLoot.MatchesExplicitFilter(item, filter)
    if not item then return false, nil end
    local f = string.lower(tostring(filter or ""))
    f = string.match(f, "^%s*(.-)%s*$") or ""
    if f == "" or GENERIC_FILTERS[f] then
        return true, WorldLoot.ClassifyItem(item) or "all"
    end
    local wic = PNC.WorldItemCategories
    local resolvedCat = wic and type(wic.ResolveID) == "function" and wic.ResolveID(f) or nil
    local itemCat = WorldLoot.ClassifyItem(item)
    if resolvedCat and itemCat == resolvedCat then
        return true, itemCat
    end
    if itemCat and itemCat == f then
        return true, itemCat
    end
    local ms = PNC.ConvoEngine and PNC.ConvoEngine.MarketSenseAdapter or nil
    if ms and type(ms.MatchesCategory) == "function" then
        local ok, matched = pcall(ms.MatchesCategory, item, f)
        if ok and matched == true then return true, resolvedCat or itemCat or f end
    end
    local dispName = string.lower(tostring(readMethod(item, "getDisplayName")
        or readMethod(item, "getName") or (type(item) == "table" and item.displayName) or ""))
    local ft = string.lower(tostring(readMethod(item, "getFullType")
        or readMethod(item, "getType") or (type(item) == "table" and item.fullType) or ""))
    local cat = string.lower(tostring(readMethod(item, "getCategory") or ""))
    local dispCat = string.lower(tostring(readMethod(item, "getDisplayCategory") or ""))
    if (dispName ~= "" and string.find(dispName, f, 1, true))
        or (ft ~= "" and string.find(ft, f, 1, true))
        or (cat ~= "" and string.find(cat, f, 1, true))
        or (dispCat ~= "" and string.find(dispCat, f, 1, true))
    then
        return true, resolvedCat or itemCat or f
    end
    local kws = EXPLICIT_FILTER_KEYWORDS[resolvedCat or f]
    if kws then
        for i = 1, #kws do
            if (dispName ~= "" and string.find(dispName, kws[i], 1, true))
                or (ft ~= "" and string.find(ft, kws[i], 1, true))
            then
                return true, resolvedCat or itemCat or f
            end
        end
    end
    return false, nil
end

-- Unified item-matching entry point used by BOTH opportunistic scavenging AND
-- explicit player commands ("loot the fridge" vs "loot the food in the fridge").
--   * Explicit specific filter ("food", "ammo", "bandage") overrides ScavengePolicy
--     even if that category is unchecked.
--   * Generic/empty filter ("all", "", nil) respects ScavengePolicy checks.
function WorldLoot.MatchesFilterOrPolicy(item, explicitFilter, policy)
    if not item then return false, nil end
    if not WorldLoot.IsGenericFilter(explicitFilter) then
        return WorldLoot.MatchesExplicitFilter(item, explicitFilter)
    end
    if type(policy) == "table" then
        if policy.explicitPlayerOrder == true and policy.hasConfiguredPolicy == false then
            return true, WorldLoot.ClassifyItem(item) or "all"
        end
        local effectivePolicy = policy
        if effectivePolicy.enabled ~= true then
            effectivePolicy = {
                enabled = true,
                categories = policy.categories,
                autoGrab = policy.autoGrab,
            }
        end
        return WorldLoot.MatchesPolicy(item, effectivePolicy)
    end
    return true, WorldLoot.ClassifyItem(item) or "all"
end

return WorldLoot
