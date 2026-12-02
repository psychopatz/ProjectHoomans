-- Persistence maintenance for the 16-bucket Hoomans NPC shard store.
-- Used when the registry directory is reset or compacted on load.

local Registry = PNC.Registry
local Internal = Registry.Internal
local Persistence = PNC.Persistence or {}
local NPCShards = Persistence.NPCShards
    or require "PNC/Core/Persistence/PNC_NPCShardStore"

function Internal.ClearPersistedNPCNamespace()
    NPCShards.ClearAll()
    return NPCShards.BUCKET_COUNT
end

function Internal.ClearUnreferencedPersistedNPCRecords(directory, loadedRecords)
    local referenced = {}
    local removed = 0
    for id, entry in pairs(directory and directory.records or {}) do
        if type(entry) == "table" then
            referenced[tostring(id)] = true
        end
    end
    for id, _ in pairs(type(loadedRecords) == "table" and loadedRecords or {}) do
        local key = tostring(id)
        if not referenced[key] then
            if NPCShards.RemoveRecord(key) then
                removed = removed + 1
            end
        end
    end
    return removed
end

return Internal
