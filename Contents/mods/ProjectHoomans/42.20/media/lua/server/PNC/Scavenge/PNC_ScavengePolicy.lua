if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ScavengePolicy = PNC.ScavengePolicy or {}

local Policy = PNC.ScavengePolicy
local Reset = PNC.ModDataStore
    or require "PNC/Core/Persistence/PNC_ModDataStore"
local MODDATA_KEY = "PNC_ScavengePolicy"
local SCHEMA_VERSION = 1
local MAX_AUTO_TYPES = 512

Policy.MODDATA_KEY = MODDATA_KEY
Policy.SCHEMA_VERSION = SCHEMA_VERSION
Policy.Data = Policy.Data or { schemaVersion = SCHEMA_VERSION, owners = {}, npcs = {} }
Policy.Loaded = Policy.Loaded or false
Policy.Dirty = Policy.Dirty or false

local function copy(value)
    return PNC.Core and PNC.Core.DeepCopy and PNC.Core.DeepCopy(value) or value
end

local function normalizePreferences(value)
    value = type(value) == "table" and value or {}
    return {
        containers = value.containers ~= false,
        floorItems = value.floorItems ~= false,
        corpses = value.corpses ~= false,
        allowStealing = value.allowStealing == true,
        opportunisticScavenge = value.opportunisticScavenge == true,
    }
end

local function defaultCategories()
    local categories = PNC.WorldItemCategories
    if categories and type(categories.Defaults) == "function" then
        return categories.Defaults(false)
    end
    return {
        food = false, water = false, medical = false, weapons = false,
        ammo = false, tools = false, containers = false, clothing = false,
        electronics = false, literature = false, materials = false,
        building = false, misc = false,
    }
end

local function normalizeCategories(value)
    if type(value) ~= "table" then
        return defaultCategories()
    end
    local categories = PNC.WorldItemCategories
    if categories and type(categories.NormalizeCategories) == "function" then
        return categories.NormalizeCategories(value)
    end
    local output = {}
    for _, key in ipairs({
        "food", "water", "medical", "weapons",
        "ammo", "tools", "materials", "clothing",
    }) do
        output[key] = value[key] == true or false
    end
    return output
end

local function normalizeAutoGrab(value)
    local output = {}
    local count = 0
    for fullType, enabled in pairs(type(value) == "table" and value or {}) do
        fullType = tostring(fullType or "")
        if enabled == true and fullType ~= "" and count < MAX_AUTO_TYPES then
            output[fullType] = true
            count = count + 1
        end
    end
    return output
end

local function normalizeData(value)
    local output = { schemaVersion = SCHEMA_VERSION, owners = {}, npcs = {} }
    for ownerKey, entry in pairs(type(value) == "table"
        and type(value.owners) == "table" and value.owners or {})
    do
        ownerKey = tostring(ownerKey or "")
        if ownerKey ~= "" then
            output.owners[ownerKey] = {
                enabled = entry == nil or entry.enabled ~= false,
                preferences = normalizePreferences(entry and entry.preferences),
                categories = normalizeCategories(entry and entry.categories),
                autoGrab = normalizeAutoGrab(entry and entry.autoGrab),
            }
        end
    end
    for npcId, entry in pairs(type(value) == "table"
        and type(value.npcs) == "table" and value.npcs or {})
    do
        npcId = tostring(npcId or "")
        if npcId ~= "" and type(entry) == "table" then
            output.npcs[npcId] = {
                preferences = normalizePreferences(entry.preferences),
                categories = normalizeCategories(entry.categories),
                autoGrab = normalizeAutoGrab(entry.autoGrab),
            }
        end
    end
    return output
end

function Policy.Load()
    local raw = Reset.Read(MODDATA_KEY)
    local reason = Reset.Check(raw, SCHEMA_VERSION, nil,
        function(value) return type(value.owners) == "table" end)
    Policy.Data = normalizeData(reason == nil and raw or nil)
    Policy.Loaded = true
    Policy.Dirty = reason ~= nil and reason ~= "empty_state"
    if Policy.Dirty then
        Reset.Mark(Policy, raw, SCHEMA_VERSION, reason, "scavenge_policy")
    end
    return true
end

function Policy.EnsureLoaded()
    if not Policy.Loaded then return Policy.Load() end
    return true
end

function Policy.Save(flushGlobal)
    Policy.EnsureLoaded()
    if not Policy.Dirty then return false, "not_dirty" end
    local normalized = normalizeData(Policy.Data)
    local written = Reset.Write(MODDATA_KEY, normalized)
    if not written then return false, "moddata_unavailable" end
    Policy.Data = normalized
    Policy.Dirty = false
    if flushGlobal ~= false and GlobalModData and GlobalModData.save then
        GlobalModData.save()
    end
    return true
end

function Policy.OwnerKey(player)
    local key = PNC.PlayerCharacters and PNC.PlayerCharacters.GetEntityKey
        and PNC.PlayerCharacters.GetEntityKey(player) or nil
    if key and tostring(key) ~= "" then return tostring(key) end
    local username = player and player.getUsername
        and tostring(player:getUsername() or "") or ""
    return username ~= "" and "account:" .. username or nil
end

local function ownerEntry(player, create)
    Policy.EnsureLoaded()
    local ownerKey = Policy.OwnerKey(player)
    if not ownerKey then return nil, "owner_identity_unavailable" end
    local entry = Policy.Data.owners[ownerKey]
    if not entry and create then
        entry = {
            enabled = true,
            preferences = normalizePreferences(),
            categories = normalizeCategories(),
            autoGrab = {},
        }
        Policy.Data.owners[ownerKey] = entry
        Policy.Dirty = true
    end
    return entry or {
        enabled = true,
        preferences = normalizePreferences(),
        categories = normalizeCategories(),
        autoGrab = {},
    }, nil, ownerKey
end

function Policy.IsEnabled(player)
    local entry, reason = ownerEntry(player, false)
    if not entry then return false, reason end
    return entry.enabled ~= false
end

function Policy.SetEnabled(player, enabled)
    local entry, reason = ownerEntry(player, true)
    if not entry then return false, reason end
    entry.enabled = enabled ~= false
    Policy.Dirty = true
    return true, entry.enabled
end

function Policy.GetCategories(player)
    local entry, reason = ownerEntry(player, false)
    return entry and copy(normalizeCategories(entry.categories)) or nil, reason
end

function Policy.SetCategory(player, categoryId, enabled)
    local categories = PNC.WorldItemCategories
    local resolved = categories and categories.ResolveID
        and categories.ResolveID(categoryId) or string.lower(tostring(categoryId or ""))
    if resolved == "" or (categories and not categories.Get(resolved)) then
        return false, "category_invalid"
    end
    local entry, reason = ownerEntry(player, true)
    if not entry then return false, reason end
    entry.categories = normalizeCategories(entry.categories)
    entry.categories[resolved] = enabled == true
    Policy.Dirty = true
    return true, copy(entry.categories)
end

function Policy.SetCategories(player, map)
    local entry, reason = ownerEntry(player, true)
    if not entry then return false, reason end
    entry.categories = normalizeCategories(map)
    Policy.Dirty = true
    return true, copy(entry.categories)
end

function Policy.GetPreferences(player)
    local entry, reason = ownerEntry(player, false)
    return entry and copy(entry.preferences) or nil, reason
end

function Policy.SetPreferences(player, preferences)
    local entry, reason = ownerEntry(player, true)
    if not entry then return false, reason end
    entry.preferences = normalizePreferences(preferences)
    Policy.Dirty = true
    return true, copy(entry.preferences)
end

function Policy.GetAutoGrab(player)
    local entry, reason = ownerEntry(player, false)
    return entry and copy(entry.autoGrab) or nil, reason
end

function Policy.SetAutoGrab(player, fullType, enabled)
    fullType = tostring(fullType or "")
    if fullType == "" then return false, "full_type_required" end
    local entry, reason = ownerEntry(player, true)
    if not entry then return false, reason end
    if enabled == true then
        local count = 0
        for _, _ in pairs(entry.autoGrab) do count = count + 1 end
        if not entry.autoGrab[fullType] and count >= MAX_AUTO_TYPES then
            return false, "auto_grab_limit"
        end
        entry.autoGrab[fullType] = true
    else
        entry.autoGrab[fullType] = nil
    end
    Policy.Dirty = true
    return true, copy(entry.autoGrab)
end

function Policy.Matches(player, fullType)
    local values = Policy.GetAutoGrab(player)
    return values and values[tostring(fullType or "")] == true or false
end


local function npcEntry(npcId, create)
    Policy.EnsureLoaded()
    Policy.Data.npcs = type(Policy.Data.npcs) == "table" and Policy.Data.npcs or {}
    local id = tostring(npcId or "")
    if id == "" then return nil, "npc_id_required" end
    local entry = Policy.Data.npcs[id]
    if not entry and create then
        entry = {
            preferences = normalizePreferences(),
            categories = normalizeCategories(),
            autoGrab = {},
        }
        Policy.Data.npcs[id] = entry
        Policy.Dirty = true
    end
    if not entry then
        return {
            preferences = normalizePreferences(),
            categories = normalizeCategories(),
            autoGrab = {},
        }, nil, id
    end
    return entry, nil, id
end

function Policy.GetNpcSnapshot(npcId)
    local entry, reason, id = npcEntry(npcId, false)
    if not entry then return nil, reason end
    return {
        policyOnly = true,
        npcId = id,
        preferences = copy(normalizePreferences(entry.preferences)),
        categories = copy(normalizeCategories(entry.categories)),
        autoGrab = copy(normalizeAutoGrab(entry.autoGrab)),
    }
end

function Policy.SetNpcCategory(npcId, categoryId, enabled)
    local categories = PNC.WorldItemCategories
    local resolved = categories and categories.ResolveID
        and categories.ResolveID(categoryId) or string.lower(tostring(categoryId or ""))
    if resolved == "" or (categories and not categories.Get(resolved)) then
        return false, "category_invalid"
    end
    local entry, reason = npcEntry(npcId, true)
    if not entry then return false, reason end
    entry.categories = normalizeCategories(entry.categories)
    entry.categories[resolved] = enabled == true
    Policy.Dirty = true
    return true, Policy.GetNpcSnapshot(npcId)
end

function Policy.SetNpcCategories(npcId, map)
    local entry, reason = npcEntry(npcId, true)
    if not entry then return false, reason end
    entry.categories = normalizeCategories(map)
    Policy.Dirty = true
    return true, Policy.GetNpcSnapshot(npcId)
end

function Policy.SetNpcPreferences(npcId, preferences)
    local entry, reason = npcEntry(npcId, true)
    if not entry then return false, reason end
    entry.preferences = normalizePreferences(preferences)
    Policy.Dirty = true
    return true, Policy.GetNpcSnapshot(npcId)
end


function Policy.ApplyNpcPolicyToAll(sourceNpcId, targetNpcIds)
    local srcEntry, reason = npcEntry(sourceNpcId, true)
    if not srcEntry then return false, reason end
    local ids = {}
    local seen = {}
    if type(targetNpcIds) == "table" then
        for i = 1, #targetNpcIds do
            local id = tostring(targetNpcIds[i] or "")
            if id ~= "" and not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    end
    if PNC.Registry and type(PNC.Registry.ForEach) == "function" then
        PNC.Registry.ForEach(function(rec)
            if type(rec) == "table" and rec.alive ~= false
                and (rec.recruited == true or rec.ownerId ~= nil or rec.ownerKey ~= nil)
            then
                local id = tostring(rec.id or "")
                if id ~= "" and not seen[id] then
                    seen[id] = true
                    ids[#ids + 1] = id
                end
            end
        end)
    end
    for i = 1, #ids do
        local id = ids[i]
        Policy.Data.npcs[id] = {
            preferences = normalizePreferences(srcEntry.preferences),
            categories = normalizeCategories(srcEntry.categories),
            autoGrab = normalizeAutoGrab(srcEntry.autoGrab),
        }
    end
    -- Keep legacy owner entries synchronized so no fallback can bleed stale categories
    for ownerKey, ownerEntry in pairs(type(Policy.Data.owners) == "table" and Policy.Data.owners or {}) do
        if type(ownerEntry) == "table" then
            ownerEntry.preferences = normalizePreferences(srcEntry.preferences)
            ownerEntry.categories = normalizeCategories(srcEntry.categories)
            ownerEntry.autoGrab = normalizeAutoGrab(srcEntry.autoGrab)
        end
    end
    Policy.Dirty = true
    return true, {
        policyOnly = true,
        npcs = Policy.SnapshotAllNpcs(),
    }
end

function Policy.SnapshotAllNpcs()
    Policy.EnsureLoaded()
    local out = {}
    for npcId, _ in pairs(type(Policy.Data.npcs) == "table" and Policy.Data.npcs or {}) do
        out[npcId] = Policy.GetNpcSnapshot(npcId)
    end
    return out
end

function Policy.Snapshot(player)
    return {
        policyOnly = true,
        enabled = Policy.IsEnabled(player) == true,
        preferences = Policy.GetPreferences(player),
        categories = Policy.GetCategories(player),
        autoGrab = Policy.GetAutoGrab(player),
        npcs = Policy.SnapshotAllNpcs(),
    }
end

if Events and Events.OnInitGlobalModData and not Policy.LoadHookRegistered then
    Events.OnInitGlobalModData.Add(Policy.Load)
    Policy.LoadHookRegistered = true
end

return Policy
