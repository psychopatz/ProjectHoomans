if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Banners = require "PsychopatzCore/Actors/PsychopatzFactionBanners"
local Factions = PNC.Factions
local Internal = Factions.Internal
local Core = PNC.Core
local Constants = PNC.FactionConstants
local Types = PNC.FactionTypes
local Archetypes = PNC.FactionArchetypes
local EntityRef = PNC.EntityRef

local function refreshFactionDogTags(faction)
    local inventory = PNC.Inventory
    local factionID = faction and faction.id or nil
    local members
    local index
    local member
    local record
    local _, changed
    if not Factions.GetMembers or not inventory
        or type(inventory.RefreshFactionDogTag) ~= "function"
    then
        return
    end
    members = Factions.GetMembers(factionID)
    if type(members) ~= "table" then return end
    for index = 1, #members do
        member = members[index]
        if member and member.alive ~= false then
            record = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(member.npcID) or nil
            if record and record.alive ~= false
                and record.affiliation
                and tostring(record.affiliation.factionID or "")
                    == tostring(factionID or "")
            then
                _, changed = inventory.RefreshFactionDogTag(
                    record,
                    faction
                )
                if changed == true and PNC.Network
                    and type(PNC.Network.BroadcastRecord) == "function"
                then
                    PNC.Network.BroadcastRecord(
                        record,
                        "faction_dogtag_renamed"
                    )
                end
            end
        end
    end
end

function Factions.SetBanner(factionID, value)
    local faction
    local normalized
    if not Internal.authority() then return false, "not_authority" end
    Factions.EnsureLoaded()
    faction = Internal.registryRecord(factionID)
    if not faction then return false, "faction_not_found" end
    if type(value) ~= "table" then
        return false, "invalid_banner"
    end
    normalized = Banners.Normalize(
        value,
        faction.archetypeID,
        faction.id .. ":" .. faction.name
    )
    normalized.revision = math.max(
        tonumber(faction.banner and faction.banner.revision) or 0,
        tonumber(normalized.revision) or 0
    )
    if Types.AreEqual(faction.banner, normalized) then
        return true, "unchanged", Internal.copy(faction)
    end
    normalized.revision = normalized.revision + 1
    faction.banner = normalized
    Internal.touchFaction(faction)
    Internal.touchRegistry()
    for npcID, present in pairs(faction.memberIDs or {}) do
        local member = present == true and PNC.Registry.Get(npcID) or nil
        if member and PNC.Registry.MarkDirty then
            PNC.Registry.MarkDirty(member, "faction_banner")
        end
    end
    return true, "updated", Internal.copy(faction)
end

function Factions.SetPlayerFactionBanner(player, value)
    local playerKey
    local reason
    local faction
    if not Internal.authority() then return false, "not_authority" end
    playerKey, reason = Internal.playerKeyFor(
        player,
        "set_player_faction_banner",
        true
    )
    if not playerKey then return false, reason end
    faction, reason = Factions.GetFactionForPlayerKey(playerKey)
    if not faction then return false, reason end
    if faction.ownerPlayerKey ~= playerKey then
        return false, "not_faction_owner"
    end
    return Factions.SetBanner(faction.id, value)
end

function Factions.EnsurePlayerFaction(player, options)
    local faction
    local reason
    local ok
    faction, reason = Factions.GetPlayerFaction(player)
    if faction then
        local record = Internal.registryRecord(faction.id)
        local generatedName = record
            and type(record.name) == "string"
            and string.find(record.name, " Survivors$") ~= nil
        if record and record.tags
            and (record.tags.automaticallyCreated == true
                or generatedName)
            and record.tags.factionNameConfirmed ~= true
            and record.tags.factionNamePromptDismissed ~= true
            and record.tags.factionNamePending ~= true
        then
            record.tags.factionNamePending = true
            Internal.touchFaction(record)
            Internal.touchRegistry()
            faction = Internal.copy(record)
        end
        return true, "existing", faction
    end
    options = type(options) == "table" and options or {}
    local tags = Internal.copy(type(options.tags) == "table" and options.tags or {})
    tags.automaticallyCreated = true
    tags.factionNamePending = true
    ok, reason, faction = Factions.CreatePlayerFaction(player, {
        name = options.name,
        archetypeID = options.archetypeID or "settler",
        createdAt = options.worldAgeHours,
        tags = tags,
    })
    if not ok and reason == "player_already_affiliated"
        and faction
    then
        return true, "existing", faction
    end
    return ok, reason, faction
end

function Factions.SetPlayerFactionName(player, value)
    local playerKey
    local reason
    local faction
    if not Internal.authority() then return false, "not_authority" end
    playerKey, reason = Internal.playerKeyFor(player, "rename_player_faction", true)
    if not playerKey then return false, reason end
    faction, reason = Factions.GetFactionForPlayerKey(playerKey)
    if not faction then return false, reason end
    if faction.ownerPlayerKey ~= playerKey then
        return false, "not_faction_owner"
    end
    local changed
    changed, reason, faction = Factions.SetName(faction.id, value)
    if not changed and reason ~= "unchanged" then
        return false, reason, faction
    end
    local record = Internal.registryRecord(faction.id)
    if record then
        record.tags = record.tags or {}
        if record.tags.factionNamePending ~= nil
            or record.tags.factionNamePromptDismissed ~= nil
            or record.tags.factionNameConfirmed ~= true
        then
            record.tags.factionNamePending = nil
            record.tags.factionNamePromptDismissed = nil
            record.tags.factionNameConfirmed = true
            Internal.touchFaction(record)
            Internal.touchRegistry()
        end
    end
    refreshFactionDogTags(faction)
    return true, changed and "renamed" or "name_confirmed", Internal.copy(record)
end

function Factions.DismissPlayerFactionNamePrompt(player)
    local playerKey
    local reason
    local faction
    if not Internal.authority() then return false, "not_authority" end
    playerKey, reason = Internal.playerKeyFor(player, "dismiss_player_faction_name_prompt", true)
    if not playerKey then return false, reason end
    faction, reason = Factions.GetFactionForPlayerKey(playerKey)
    if not faction then return false, reason end
    if faction.ownerPlayerKey ~= playerKey then
        return false, "not_faction_owner"
    end
    local record = Internal.registryRecord(faction.id)
    if not record then return false, "faction_not_found" end
    record.tags = record.tags or {}
    if record.tags.factionNameConfirmed == true then
        if record.tags.factionNamePending ~= nil then
            record.tags.factionNamePending = nil
            Internal.touchFaction(record)
            Internal.touchRegistry()
            return true, "already_confirmed", Internal.copy(record)
        end
        return true, "already_confirmed", Internal.copy(record)
    end
    if record.tags.factionNamePending == nil
        and record.tags.factionNamePromptDismissed == true
    then
        return true, "already_dismissed", Internal.copy(record)
    end
    record.tags.factionNamePending = nil
    record.tags.factionNamePromptDismissed = true
    Internal.touchFaction(record)
    Internal.touchRegistry()
    return true, "dismissed", Internal.copy(record)
end

function Factions.IsPlayerFaction(factionID)
    local faction = Internal.registryRecord(factionID)
    if not faction or Internal.isProvisionalFaction(faction) then
        return false
    end
    for _, _ in pairs(faction.playerMemberKeys or {}) do
        return true
    end
    return false
end

return Factions
