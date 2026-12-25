if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.PlayerCharacters = PNC.PlayerCharacters or {}
PNC.PlayerContext = PNC.PlayerContext or {}
PNC.PlayerCharacters.Internal = PNC.PlayerCharacters.Internal or {}

local PlayerCharacters = PNC.PlayerCharacters
local Internal = PlayerCharacters.Internal
local Constants = PNC.PlayerCharacterConstants
local Types = PNC.PlayerCharacterTypes
local EntityRef = PNC.EntityRef
local Core = PNC.Core
local deepEqual = Internal.deepEqual
local copy = Internal.copy
local assignTable = Internal.assignTable
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"

local MAX_RETIRED_CHARACTERS = 256

local function compareStringAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.uuid) < tostring(b.uuid)
end

local function compactRegistryForSave(reg)
    local normalized = Types.NormalizeRegistry(reg)
    local retired = {}
    local protected = {}
    for _, canonicalUUID in pairs(normalized.uuidAliases or {}) do
        protected[canonicalUUID] = true
    end
    for uuid, record in pairs(normalized.byUUID or {}) do
        if record.status ~= Constants.STATUS_ACTIVE and not protected[uuid] then
            local ts = math.max(tonumber(record.retiredAt) or 0, tonumber(record.diedAt) or 0, tonumber(record.lastSeenAt) or 0)
            retired[#retired + 1] = { uuid = uuid, at = ts }
        end
    end
    if #retired > MAX_RETIRED_CHARACTERS then
        PC_Util.sort(retired, compareStringAsc)
        local drop = #retired - MAX_RETIRED_CHARACTERS
        for i = 1, drop do
            local deadId = retired[i].uuid
            normalized.byUUID[deadId] = nil
            normalized.uuidAliases[deadId] = nil
        end
    end
    -- Omit redundant derived secondary indexes on disk (rebuilt by NormalizeRegistry on Load).
    return {
        schemaVersion = normalized.schemaVersion,
        revision = normalized.revision,
        byUUID = normalized.byUUID,
        uuidAliases = normalized.uuidAliases,
    }
end

function PlayerCharacters.Load()
    local raw
    local normalized
    if Core and Core.IsAuthority and not Core.IsAuthority() then
        return false, "not_authority"
    end
    raw = Reset.Read(Constants.REGISTRY_MODDATA_KEY)
    local reason = Reset.Check(raw, Constants.REGISTRY_SCHEMA_VERSION, nil,
        function(value)
            return type(value.byUUID) == "table"
        end)
    normalized = Types.NormalizeRegistry(reason == nil and raw or nil)
    PlayerCharacters.Registry = normalized
    PlayerCharacters.Loaded = true
    PlayerCharacters.Dirty = (reason ~= nil and reason ~= "empty_state")
    if reason ~= nil and reason ~= "empty_state" then
        Reset.Mark(PlayerCharacters, raw, Constants.REGISTRY_SCHEMA_VERSION,
            reason, "player_characters")
    end
    PlayerCharacters.ResetRuntimeBindings("registry_load")
    return true, PlayerCharacters.Dirty
end

function PlayerCharacters.EnsureLoaded()
    if not PlayerCharacters.Loaded then
        return PlayerCharacters.Load()
    end
    return true
end

function PlayerCharacters.Save(_flushGlobal)
    PlayerCharacters.EnsureLoaded()
    if not PlayerCharacters.Dirty then
        return false, "not_dirty"
    end
    local written = Reset.Write(Constants.REGISTRY_MODDATA_KEY,
        compactRegistryForSave(PlayerCharacters.Registry))
    if not written then return false, "storage_unavailable" end
    PlayerCharacters.Dirty = false
    return true
end

function PlayerCharacters.NormalizeRegistry(value)
    local normalized
    if value ~= nil then
        return Types.NormalizeRegistry(value)
    end
    PlayerCharacters.EnsureLoaded()
    normalized = Types.NormalizeRegistry(PlayerCharacters.Registry)
    if not deepEqual(PlayerCharacters.Registry, normalized) then
        PlayerCharacters.Registry = normalized
        PlayerCharacters.Dirty = true
    end
    return copy(PlayerCharacters.Registry)
end

function PlayerCharacters.GetRegistryRecord(characterUUID)
    local record
    PlayerCharacters.EnsureLoaded()
    characterUUID = Types.ResolveUUID(
        PlayerCharacters.Registry, characterUUID
    )
    record = characterUUID
        and PlayerCharacters.Registry.byUUID[characterUUID] or nil
    return record and copy(record) or nil
end

function PlayerCharacters.GetRegistrySnapshot()
    PlayerCharacters.EnsureLoaded()
    return copy(PlayerCharacters.Registry)
end

-- Internal server-side commit boundary used by the social-profile service.
-- It deliberately accepts only a normalized profile-shaped table and is not
-- exposed through any client command.

return PlayerCharacters
