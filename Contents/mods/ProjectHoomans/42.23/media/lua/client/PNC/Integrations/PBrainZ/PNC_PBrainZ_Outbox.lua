-- Shared bounded durable outbox mechanics for PBrainZ handoffs.
-- Persists client-local binary shards under local/hoomans/pbrainz/ via
-- PsychopatzCore's ModStorage backend (zero ModData usage).
PNC = PNC or {}
PNC.PBrainZ = PNC.PBrainZ or {}
PNC.PBrainZ.Internal = PNC.PBrainZ.Internal or {}

local Internal = PNC.PBrainZ.Internal
local Outbox = Internal.Outbox or {}
Internal.Outbox = Outbox

local Storage = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"

local LOCAL_OPTS = { scope = "local", clientLocal = true }

function Outbox.New(config)
    config = config or {}
    local owner = config.owner or {}
    local storageKey = tostring(config.storageKey or "PNC_PBrainZOutbox")
    local version = tonumber(config.version) or 1
    local idField = tostring(config.idField or "id")
    local resetOwner = tostring(config.resetOwner or storageKey)
    local cachedRoot = nil
    local storageLoaded = false
    local store = {}

    local function freshRoot()
        return {
            version = version,
            records = {},
            index = {},
            indexReady = true,
        }
    end

    local function rebuildIndex(root)
        root.index = {}
        for _, record in ipairs(root.records) do
            local id = record and record[idField]
            if id ~= nil and tostring(id) ~= "" then
                root.index[tostring(id)] = true
            end
        end
        root.indexReady = true
    end

    local function persist(root)
        if not Storage.IsAvailable() then return false end
        local payload = {
            version = version,
            records = root.records or {},
            overflow = tonumber(root.overflow) or 0,
        }
        return Storage.Write(storageKey, payload, LOCAL_OPTS)
    end

    local function storage()
        if not storageLoaded then
            storageLoaded = true
            if Storage.IsAvailable() then
                local raw = Storage.Read(storageKey, LOCAL_OPTS)
                local reason = Storage.Check(raw, version, "version", function(value)
                    return type(value.records) == "table"
                end)
                if reason == nil then
                    cachedRoot = {
                        version = version,
                        records = raw.records or {},
                        overflow = tonumber(raw.overflow) or 0,
                        index = {},
                        indexReady = false,
                    }
                elseif reason ~= "empty_state" then
                    owner.LastReset = Storage.Info(raw, version, reason, resetOwner, "version")
                    cachedRoot = freshRoot()
                    persist(cachedRoot)
                    if PNC.Core and PNC.Core.LogWarn then
                        PNC.Core.LogWarn("PNC persistence reset owner=" .. resetOwner
                            .. " reason=" .. tostring(reason))
                    end
                else
                    cachedRoot = freshRoot()
                end
            else
                owner.memoryRoot = owner.memoryRoot or freshRoot()
                cachedRoot = owner.memoryRoot
            end
        end
        local root = cachedRoot or freshRoot()
        cachedRoot = root
        root.version = version
        root.records = type(root.records) == "table" and root.records or {}
        root.index = type(root.index) == "table" and root.index or {}
        if root.indexReady ~= true then
            rebuildIndex(root)
        end
        return root
    end

    function store.ResetCache()
        cachedRoot = nil
        storageLoaded = false
    end

    function store.Storage()
        return storage()
    end

    function store.Contains(id)
        id = tostring(id or "")
        return id ~= "" and storage().index[id] == true
    end

    function store.Append(record, id, maxPending)
        id = tostring(id or "")
        if id == "" then return false, "missing_id" end
        local root = storage()
        if root.index[id] then return true, "duplicate" end
        if maxPending and #root.records >= maxPending then
            return false, "outbox_full"
        end
        root.records[#root.records + 1] = record
        root.index[id] = true
        persist(root)
        return true, "queued"
    end

    function store.Peek(maxBatch)
        local root = storage()
        local records = {}
        local limit = math.min(#root.records, tonumber(maxBatch) or #root.records)
        for index = 1, limit do records[#records + 1] = root.records[index] end
        return records, #root.records, tonumber(root.overflow) or 0
    end

    function store.Acknowledge(ids, maxIDs, normalizeID)
        local acknowledged = {}
        if type(ids) ~= "table" then return 0 end
        local limit = math.min(#ids, tonumber(maxIDs) or #ids)
        for index = 1, limit do
            local id = normalizeID and normalizeID(ids[index]) or ids[index]
            id = tostring(id or "")
            if id ~= "" then acknowledged[id] = true end
        end
        local root = storage()
        local kept = {}
        local removed = 0
        for _, record in ipairs(root.records) do
            local id = record and record[idField]
            id = tostring(id or "")
            if id ~= "" and acknowledged[id] then
                root.index[id] = nil
                removed = removed + 1
            elseif record then
                kept[#kept + 1] = record
            end
        end
        root.records = kept
        if removed > 0 then persist(root) end
        return removed
    end

    function store.PendingCount()
        return #(storage().records or {})
    end

    return store
end

return Outbox
