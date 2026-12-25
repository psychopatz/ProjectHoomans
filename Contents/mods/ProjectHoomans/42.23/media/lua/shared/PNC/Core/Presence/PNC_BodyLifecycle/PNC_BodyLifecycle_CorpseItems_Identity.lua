local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local CorpseItems =
    require "PsychopatzCore/Inventory/PsychopatzCorpseItems"
local ContainerSync =
    require "PsychopatzCore/Inventory/PsychopatzContainerSync"
local ID_CARD_SCHEMA_VERSION = 1
local INJECTION_KEY_FIELD = CorpseItems.INJECTION_KEY_FIELD
    or "PsychopatzCore_CorpseItemKey"

local function identityCardKey(npcId)
    return "ProjectHoomans:identity-card:" .. tostring(npcId or "")
end

local function factionDogtagKey(npcId)
    return "ProjectHoomans:faction-dogtag:" .. tostring(npcId or "")
end

local function corpseItemNeedsStateUpdate(item, spec)
    local currentName
    local currentData
    local field
    local value
    if not item then return true end
    if spec.customName ~= nil then
        if not item.getName then return true end
        currentName = item:getName()
        if tostring(currentName or "")
            ~= tostring(spec.customName)
        then
            return true
        end
    end
    if type(spec.modData) == "table" then
        if item.getModData then
            currentData = item:getModData()
        end
        if not currentData then return true end
        for field, value in pairs(spec.modData) do
            if currentData[field] ~= value then return true end
        end
    end
    return false
end

local function identityCardSpec(record)
    local npcId = tostring(record and record.id or "")
    local npcName = tostring(
        record and (record.name or record.displayName) or "Unknown NPC"
    )
    local factionId = record and (
        record.factionID
        or (record.affiliation and record.affiliation.factionID)
        or (record.corpse and record.corpse.factionID)
    ) or nil
    local md = {
        PNC_IDCard = true,
        PNC_IDCardVersion = ID_CARD_SCHEMA_VERSION,
        PNC_IDCardNPCId = npcId,
        PNC_IDCardNPCName = npcName,
    }
    if factionId and tostring(factionId) ~= "" then
        md.PNC_IDCardFactionId = tostring(factionId)
    end
    if record and record.ownerOnlineID ~= nil then
        md.PNC_IDCardOwnerOnlineID = tonumber(record.ownerOnlineID)
    end
    if record and record.ownerUsername and tostring(record.ownerUsername) ~= "" then
        md.PNC_IDCardOwnerUsername = tostring(record.ownerUsername)
    end
    if record and (record.colonyOwned == true or record.recruited == true) then
        md.PNC_IDCardColonyOwned = true
    end
    return {
        fullType = "Base.IDcard",
        key = identityCardKey(npcId),
        customName = "ID Card: " .. npcName,
        modData = md,
        match = function(item)
            local modData = item and item.getModData and item:getModData() or nil
            return Internal.itemFullType(item) == "Base.IDcard"
                and modData
                and tonumber(modData.PNC_IDCardVersion)
                    == ID_CARD_SCHEMA_VERSION
                and modData.PNC_IDCard == true
                and tostring(modData.PNC_IDCardNPCId or "") == npcId
        end,
        create = function()
            return PNC.Equipment and PNC.Equipment.CreateItem
                and PNC.Equipment.CreateItem("Base.IDcard") or nil
        end,
    }
end

-- Canonical container-item identity extractor shared across IsoDeadBody
-- (getContainer) and IsoZombie (getInventory). Reads PNC_IDCard plus optional
-- PNC_FactionDogTag so faction/owner provenance survives chunk reloads & saves.
function Lifecycle.ExtractIdentityFromContainer(target)
    if not target then return nil end
    local container = (target.getContainer and target:getContainer())
        or (target.getInventory and target:getInventory())
        or nil
    local items = container and container.getItems and container:getItems() or nil
    if not items or not items.size or not items.get then return nil end
    local count = math.min(tonumber(items:size()) or 0, 64)
    local card = nil
    local dogTagFaction = nil
    local dogTagNpcId = nil
    for idx = 0, count - 1 do
        local item = items:get(idx)
        local imd = item and item.getModData and item:getModData() or nil
        if type(imd) == "table" then
            if imd.PNC_IDCard == true
                and imd.PNC_IDCardNPCId ~= nil
                and tostring(imd.PNC_IDCardNPCId) ~= ""
            then
                card = {
                    id = tostring(imd.PNC_IDCardNPCId),
                    name = tostring(imd.PNC_IDCardNPCName or "Unknown NPC"),
                    factionID = imd.PNC_IDCardFactionId and tostring(imd.PNC_IDCardFactionId) or nil,
                    ownerOnlineID = imd.PNC_IDCardOwnerOnlineID ~= nil and tonumber(imd.PNC_IDCardOwnerOnlineID) or nil,
                    ownerUsername = imd.PNC_IDCardOwnerUsername and tostring(imd.PNC_IDCardOwnerUsername) or nil,
                    colonyOwned = imd.PNC_IDCardColonyOwned == true,
                }
            elseif imd.PNC_FactionDogTag == true
                and imd.PNC_FactionDogTagFactionId ~= nil
                and tostring(imd.PNC_FactionDogTagFactionId) ~= ""
            then
                dogTagFaction = tostring(imd.PNC_FactionDogTagFactionId)
                dogTagNpcId = imd.PNC_FactionDogTagNPCId and tostring(imd.PNC_FactionDogTagNPCId) or nil
            end
        end
    end
    if card and (not card.factionID or card.factionID == "")
        and dogTagFaction
        and (not dogTagNpcId or dogTagNpcId == card.id)
    then
        card.factionID = dogTagFaction
    end
    return card
end

local function managedIdentityArtifact(item)
    local modData = item and item.getModData and item:getModData() or nil
    local key = modData and modData[INJECTION_KEY_FIELD] or nil
    local fullType = Internal.itemFullType(item)
    if type(modData) == "table"
        and (modData.PNC_IDCard == true
            or modData.PNC_FactionDogTag == true
            or modData.PNC_LiveShellToken == true)
    then
        return true
    end
    key = key and tostring(key) or ""
    if string.sub(key, 1, string.len("ProjectHoomans:identity-card:"))
            == "ProjectHoomans:identity-card:"
        or string.sub(key, 1, string.len("ProjectHoomans:faction-dogtag:"))
            == "ProjectHoomans:faction-dogtag:"
    then
        return true
    end
    -- Logical earlier items are stamped by the inventory layer rather than
    -- CorpseItems, so their PNC ownership is represented by the interaction
    -- reason/template fields instead of corpse injection ModData.
    return fullType == "Base.IDcard" and modData
        and modData.PNC_IDCard == true
        or fullType == "Base.Necklace_DogTag" and modData
            and modData.PNC_FactionDogTag == true
end

local VANILLA_ID_CARD_TYPES = {
    ["Base.IDcard"] = true,
    ["Base.IDcard_Male"] = true,
    ["Base.IDcard_Female"] = true,
    ["Base.IDcard_Blank"] = true,
    ["Base.IDcard_Stolen"] = true,
}

local function isVanillaIDCardType(fullType)
    return VANILLA_ID_CARD_TYPES[tostring(fullType or "")] == true
end

local function isUnmanagedVanillaIDCard(item)
    if not item then return false end
    local fullType = Internal.itemFullType(item)
    if not isVanillaIDCardType(fullType) then return false end
    local modData = item.getModData and item:getModData() or nil
    if type(modData) == "table"
        and (modData.PNC_IDCard == true or modData.PNC_LiveShellToken == true)
    then
        return false
    end
    return true
end

Internal.IsVanillaIDCardType = isVanillaIDCardType
Internal.IsUnmanagedVanillaIDCard = isUnmanagedVanillaIDCard

function Internal.removeVanillaShellIDCards(target)
    local container
    local items
    local stale = {}
    local index
    if not target then return 0 end
    container = target.getContainer and target:getContainer()
        or target.getInventory and target:getInventory()
        or nil
    if not container or not container.getItems or not container.Remove then
        return 0
    end
    items = container:getItems()
    if not items or not items.size or not items.get then return 0 end
    for index = 0, items:size() - 1 do
        local candidate = items:get(index)
        if isUnmanagedVanillaIDCard(candidate) then
            stale[#stale + 1] = candidate
        end
    end
    for index = 1, #stale do
        if pcall(container.Remove, container, stale[index]) then
            ContainerSync.SyncRemovedItem(container, stale[index])
        end
    end
    return #stale
end

function Internal.removeManagedIdentityItems(target)
    local container
    local items
    local stale = {}
    local index
    if not target then return 0 end
    container = target.getContainer and target:getContainer()
        or target.getInventory and target:getInventory()
        or nil
    if not container or not container.getItems or not container.Remove then
        return 0
    end
    items = container:getItems()
    if not items or not items.size or not items.get then return 0 end
    for index = 0, items:size() - 1 do
        local candidate = items:get(index)
        if managedIdentityArtifact(candidate) then
            stale[#stale + 1] = candidate
        end
    end
    for index = 1, #stale do
        if pcall(container.Remove, container, stale[index]) then
            ContainerSync.SyncRemovedItem(container, stale[index])
        end
    end
    return #stale
end

Internal.IsManagedIdentityArtifact = managedIdentityArtifact

function Internal.ensureCorpseIdentityCard(record, target)
    local container
    local item
    local created
    local reason
    local spec
    local existing
    local changed
    if not record or not target then
        return nil, false, "invalid_identity_card_target"
    end
    container = target.getContainer and target:getContainer()
        or target.getInventory and target:getInventory()
        or nil
    if container and container.getItems and container.Remove then
        local items = container:getItems()
        local stale = {}
        local index
        if items and items.size and items.get then
            for index = 0, items:size() - 1 do
                local candidate = items:get(index)
                local data = candidate and candidate.getModData
                    and candidate:getModData() or nil
                if Internal.itemFullType(candidate) == "Base.IDcard"
                    and data and data.PNC_IDCard == true
                    and tostring(data.PNC_IDCardNPCId or "")
                        == tostring(record.id or "")
                    and tonumber(data.PNC_IDCardVersion)
                        ~= ID_CARD_SCHEMA_VERSION
                then
                    stale[#stale + 1] = candidate
                end
            end
        end
        for index = 1, #stale do
            pcall(container.Remove, container, stale[index])
            ContainerSync.SyncRemovedItem(container, stale[index])
        end
    end
    spec = identityCardSpec(record)
    existing = CorpseItems.Find(container, spec)
    changed = corpseItemNeedsStateUpdate(existing, spec)
    item, created, reason = CorpseItems.Inject(container, spec)
    return item, created == true, reason,
        item ~= nil and (created == true or changed) or false
end
Internal.CorpseItemNeedsStateUpdate = corpseItemNeedsStateUpdate
Internal.IdentityCardKey = identityCardKey
Internal.FactionDogtagKey = factionDogtagKey
