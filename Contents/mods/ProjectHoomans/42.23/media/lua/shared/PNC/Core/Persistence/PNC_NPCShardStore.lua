-- 16-bucket hot/cold binary shard store for Hoomans NPC records and death markers.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Persistence = PNC.Persistence or {}

local S = PNC.Persistence.NPCShards or {}
PNC.Persistence.NPCShards = S

local SM = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local BE = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

S.STORE_EXT = "hoomans.npc_ext"
S.STORE_META = "hoomans.npc_meta"
S.BUCKET_COUNT = 16
S.MAX_DEATH_MARKERS = 128
S.SCHEMA_VERSION = 1

local HOT = {
    recordRevision = true, x = true, y = true, z = true, anchorX = true,
    anchorY = true, anchorZ = true, position = true, anchor = true,
    presenceState = true, alive = true, health = true, needs = true,
    stamina = true, inventory = true, equipment = true, orderSpec = true,
    patrolPoints = true, social = true, companion = true, travel = true,
    body = true, corpse = true, liveBodyInstanceID = true,
    liveBodyPopulationID = true, liveBodyOnlineID = true,
    presenceRevision = true, memory = true,
}

local st = { cold = {}, hot = {}, dCold = {}, dHot = {}, mask = 0, dir = nil }

local function ensureReg()
    if not SM.getStore(S.STORE_EXT) then
        SM.registerStore({ storeId = S.STORE_EXT, namespace = "hoomans", scope = "world",
            baseName = "npc_ext", bucketCount = S.BUCKET_COUNT, hotCold = true,
            schemaVersion = S.SCHEMA_VERSION, priority = 45 })
    end
    if not SM.getStore(S.STORE_META) then
        SM.registerStore({ storeId = S.STORE_META, namespace = "hoomans", scope = "world",
            baseName = "npc_meta", schemaVersion = S.SCHEMA_VERSION, priority = 46 })
    end
    if type(SM.registerUnmountCallback) == "function" then
        SM.registerUnmountCallback("hoomans.npc_shards", S.ResetCache)
    end
end

local function hasAny(t)
    if type(t) ~= "table" then return false end
    for _ in pairs(t) do return true end
    return false
end

local function split(rec)
    local c, h = {}, {}
    if type(rec) ~= "table" then return c, h end
    for k, v in pairs(rec) do if HOT[k] then h[k] = v else c[k] = v end end
    c.id, c.schemaVersion, h.id = rec.id, rec.schemaVersion, rec.id
    return c, h
end
local function merge(c, h)
    if type(c) ~= "table" and type(h) ~= "table" then return nil end
    local out = {}
    if type(c) == "table" then for k, v in pairs(c) do out[k] = v end end
    if type(h) == "table" then for k, v in pairs(h) do out[k] = v end end
    return out
end
local function readVal(r) return r:readValue() end
function S.BucketForID(id) return P.bucketIndex(tostring(id or ""), S.BUCKET_COUNT) end
function S.ResetCache() st.cold, st.hot, st.dCold, st.dHot, st.mask, st.dir = {}, {}, {}, {}, 0, nil end

local SKIP_UNCHANGED_OPTS = { skipIfUnchanged = true }

local function _sortDeathMarkers(a, b)
    if a.col ~= b.col then return a.col < b.col end
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.id) < tostring(b.id)
end

function S.PruneDeathMarkers(markers)
    if type(markers) ~= "table" then return {}, 0 end
    local list = {}
    for id, m in pairs(markers) do
        if type(m) == "table" then
            list[#list + 1] = { id = id, col = m.colonyOwned == true and 1 or 0, at = tonumber(m.createdWorldHour) or 0 }
        else
            markers[id] = nil
        end
    end
    if #list <= S.MAX_DEATH_MARKERS then return markers, 0 end
    PC_Util.sort(list, _sortDeathMarkers)
    local drop = #list - S.MAX_DEATH_MARKERS
    for i = 1, drop do markers[list[i].id] = nil end
    return markers, drop
end

function S.LoadMeta()
    if not BE.isAvailable() then return nil, "storage_unavailable" end
    ensureReg()
    local uuid, err = SM.ensureWorldMounted()
    if not uuid then return nil, err end
    local data, status = SM.loadShard(S.STORE_META, nil, nil, readVal)
    if status == "missing" then return nil, "missing" end
    if data == nil then return { __storageCorrupt = true, __status = tostring(status or "corrupt_reset") }, status end
    return data, status
end

function S.LoadAllRecords(meta)
    st.cold, st.hot, st.dCold, st.dHot = {}, {}, {}, {}
    local mask = type(meta) == "table" and tonumber(meta.activeMask) or 0
    st.mask = mask; local recs = {}
    if mask <= 0 or not BE.isAvailable() then return recs end
    ensureReg(); if not SM.ensureWorldMounted() then return recs end
    for b = 0, S.BUCKET_COUNT - 1 do
        if P.band32(mask, 2 ^ b) ~= 0 then
            local c = SM.loadShard(S.STORE_EXT, "cold", b, readVal); c = type(c) == "table" and c or {}
            local h = SM.loadShard(S.STORE_EXT, "hot", b, readVal); h = type(h) == "table" and h or {}
            st.cold[b], st.hot[b] = c, h
            for id, cr in pairs(c) do recs[tostring(id)] = merge(cr, h[id]) end
            for id, hr in pairs(h) do if not recs[tostring(id)] then recs[tostring(id)] = merge(nil, hr) end end
        end
    end
    return recs
end

function S.PutRecord(id, payload)
    id = tostring(id or "")
    if id == "" or type(payload) ~= "table" then return false end
    local b = S.BucketForID(id)
    local c, h = split(payload)
    st.cold[b], st.hot[b] = st.cold[b] or {}, st.hot[b] or {}
    st.cold[b][id], st.hot[b][id], st.dCold[b], st.dHot[b] = c, h, true, true
    return true
end

function S.RemoveRecord(id)
    id = tostring(id or "")
    if id == "" then return false end
    local b, chg = S.BucketForID(id), false
    if st.cold[b] and st.cold[b][id] ~= nil then st.cold[b][id], st.dCold[b], chg = nil, true, true end
    if st.hot[b] and st.hot[b][id] ~= nil then st.hot[b][id], st.dHot[b], chg = nil, true, true end
    return chg
end

function S.GetCachedRecord(id)
    id = tostring(id or ""); if id == "" then return nil end
    local b = S.BucketForID(id)
    return merge(st.cold[b] and st.cold[b][id], st.hot[b] and st.hot[b][id])
end
function S.ClearAll()
    for b = 0, S.BUCKET_COUNT - 1 do
        if hasAny(st.cold[b]) or P.band32(st.mask, 2 ^ b) ~= 0 then st.cold[b], st.hot[b], st.dCold[b], st.dHot[b] = {}, {}, true, true end
    end
    st.mask = 0
end
function S.Flush(dir)
    if not BE.isAvailable() then return false, "storage_unavailable" end
    ensureReg(); local uuid, err = SM.ensureWorldMounted(); if not uuid then return false, err end
    local mask = 0
    for b = 0, S.BUCKET_COUNT - 1 do
        local c, h = st.cold[b], st.hot[b]
        if hasAny(c) or hasAny(h) then mask = mask + (2 ^ b) end
        if st.dCold[b] then
            local ok, e = SM.commitShard(S.STORE_EXT, "cold", b, function(w) w:beginSection(1, 0):writeValue(c or {}) end, SKIP_UNCHANGED_OPTS)
            if not ok then return false, e end; st.dCold[b] = nil
        end
        if st.dHot[b] then
            local ok, e = SM.commitShard(S.STORE_EXT, "hot", b, function(w) w:beginSection(1, 0):writeValue(h or {}) end, SKIP_UNCHANGED_OPTS)
            if not ok then return false, e end; st.dHot[b] = nil
        end
    end
    if type(dir) == "table" then
        S.PruneDeathMarkers(dir.deathMarkers)
        local p = {
            layoutVersion = dir.layoutVersion, schemaVersion = dir.schemaVersion,
            directoryRevision = dir.directoryRevision, activeMask = mask,
            records = dir.records or {}, deathMarkers = dir.deathMarkers or {}, repairVersions = dir.repairVersions or {},
        }
        local ok, e = SM.commitShard(S.STORE_META, nil, nil, function(w) w:beginSection(1, 0):writeValue(p) end, SKIP_UNCHANGED_OPTS)
        if not ok then return false, e end
        st.mask, st.dir = mask, dir
    end
    return true, "written"
end

function S.GetStats()
    local active, recs, marks = 0, 0, 0
    for b = 0, S.BUCKET_COUNT - 1 do
        if hasAny(st.cold[b]) then
            active = active + 1
            for _ in pairs(st.cold[b]) do recs = recs + 1 end
        end
    end
    if st.dir and type(st.dir.deathMarkers) == "table" then
        for _ in pairs(st.dir.deathMarkers) do marks = marks + 1 end
    end
    return { bucketCount = S.BUCKET_COUNT, activeBuckets = active, recordCount = recs, deathMarkerCount = marks }
end

return S
