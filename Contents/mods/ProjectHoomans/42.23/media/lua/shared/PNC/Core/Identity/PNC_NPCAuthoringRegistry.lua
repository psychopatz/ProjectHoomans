-- Canonical authoring field registry and representation codecs for NPCs.
--
-- Durable authoring data uses the logical field IDs below.  Runtime records
-- still use their existing concrete accessors; the registry is the adapter
-- between those representations.  This keeps the field vocabulary in one
-- place without making the compact transport a second authoring schema.

local function sortList(list, comp)
    local u = PsychopatzCore and PsychopatzCore.Util
    if u and u.sort then return u.sort(list, comp) end
    local ok, mod = pcall(require, "PsychopatzCore/Collections/PC_Util")
    if ok and mod and mod.sort then return mod.sort(list, comp) end
    if PNC and PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, comp)
    end
    local n = type(list) == "table" and #list or 0
    for i = 2, n do
        local v = list[i]
        local j = i - 1
        while j >= 1 and (comp and comp(v, list[j]) or (not comp and v < list[j])) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = v
    end
    return list
end

PNC = PNC or {}
PNC.NPCAuthoringFieldRegistry = PNC.NPCAuthoringFieldRegistry or {}

local Registry = PNC.NPCAuthoringFieldRegistry

Registry.SCHEMA_ID = "ProjectHoomans.NPCAuthoring"
Registry.SCHEMA_VERSION = 1
Registry.PROTOCOL_VERSION = 1
Registry.MAX_FIELDS = 96
Registry.MAX_CLEAR_FIELDS = 48

Registry._fields = Registry._fields or {}
Registry._retiredWireCodes = Registry._retiredWireCodes or {}
Registry._fingerprint = nil

local N = require "PNC/Core/Identity/PNC_NPCAuthoringRegistry_Normalizers"
local copy = N.copy
local normalizeString = N.normalizeString
local normalizeBoolean = N.normalizeBoolean
local normalizeNumber = N.normalizeNumber
local normalizeColor = N.normalizeColor
local normalizeCollection = N.normalizeCollection
local pathGet = N.pathGet
local pathSet = N.pathSet
local pathClear = N.pathClear
local DESCRIPTORS = require "PNC/Core/Identity/PNC_NPCAuthoringRegistry_Descriptors"

local function _sortCmp1(left, right) return left.id < right.id end

local function descriptorList()
    local output = {}
    for _, value in pairs(Registry._fields) do output[#output + 1] = value end
    sortList(output, _sortCmp1)
    return output
end

local function stableKey(value)
    if type(value) == "number" then return "n:" .. tostring(value) end
    if type(value) == "boolean" then return value and "b:1" or "b:0" end
    return "s:" .. tostring(value)
end

local function _sortCmp2(left, right)
    return stableKey(left) < stableKey(right)
end

local function stableEncode(value, depth)
    local parts = {}
    local keys = {}
    local index
    depth = depth or 0
    if depth > 12 then return "<depth>" end
    if value == nil then return "nil;" end
    if type(value) == "string" then
        return "s" .. #value .. ":" .. value .. ";"
    end
    if type(value) == "number" then
        return "n:" .. string.format("%.17g", value) .. ";"
    end
    if type(value) == "boolean" then
        return value and "b:1;" or "b:0;"
    end
    if type(value) ~= "table" then return "x:" .. tostring(value) .. ";" end
    for key in pairs(value) do keys[#keys + 1] = key end
    sortList(keys, _sortCmp2)
    for index = 1, #keys do
        local key = keys[index]
        parts[#parts + 1] = stableEncode(key, depth + 1)
        parts[#parts + 1] = stableEncode(value[key], depth + 1)
    end
    return "t" .. #keys .. "{" .. table.concat(parts) .. "}"
end

local function hash(text)
    local value = 5381
    local index
    for index = 1, #text do
        value = (value * 33 + string.byte(text, index)) % 2147483647
    end
    return string.format("%010d", value)
end

function Registry.Copy(value)
    return copy(value)
end

function Registry.Get(id)
    return id and Registry._fields[tostring(id)] or nil
end

function Registry.List()
    return descriptorList()
end

function Registry.Register(value)
    local id = value and tostring(value.id or "") or ""
    local wireCode = value and value.wireCode or nil
    local existing
    local entry
    if id == "" or string.match(id, "^[%w_%.:%-]+$") == nil then
        return false, "field_id_invalid"
    end
    if Registry._fields[id] then return false, "field_id_already_registered" end
    if value.networkable and not wireCode then
        return false, "network_field_wire_code_required"
    end
    if wireCode then
        wireCode = tonumber(wireCode)
        if not wireCode or wireCode < 1 or wireCode ~= math.floor(wireCode) then
            return false, "wire_code_invalid"
        end
        if Registry._retiredWireCodes[wireCode] then
            return false, "wire_code_retired"
        end
        for _, existing in pairs(Registry._fields) do
            if existing.wireCode == wireCode then
                return false, "wire_code_already_registered"
            end
        end
    end
    entry = {}
    for key, item in pairs(value) do entry[key] = item end
    entry.id = id
    entry.wireCode = wireCode
    entry.introducedVersion = tonumber(entry.introducedVersion) or 1
    entry.authorable = entry.authorable == true
    entry.persistable = entry.persistable == true
    entry.networkable = entry.networkable == true
    entry.bindingAllowed = entry.bindingAllowed == true
    entry.clearable = entry.clearable == true
    Registry._fields[id] = entry
    Registry._fingerprint = nil
    return true, id
end

function Registry.RetireWireCode(code)
    local numeric = tonumber(code)
    local field
    if not numeric or numeric < 1 or numeric ~= math.floor(numeric) then
        return false, "wire_code_invalid"
    end
    for _, existing in pairs(Registry._fields) do
        if existing.wireCode == numeric then
            field = existing
            break
        end
    end
    if field then return false, "wire_code_active" end
    Registry._retiredWireCodes[numeric] = true
    Registry._fingerprint = nil
    return true, numeric
end

function Registry.NormalizeValue(fieldID, value)
    local field = Registry.Get(fieldID)
    local output
    local reason
    if not field then return nil, "unknown_field:" .. tostring(fieldID) end
    if field.valueType == "string" then
        output, reason = normalizeString(value, field.limits)
    elseif field.valueType == "boolean" then
        output, reason = normalizeBoolean(value)
    elseif field.valueType == "number" then
        output, reason = normalizeNumber(value, field.limits)
    elseif field.valueType == "color" then
        output, reason = normalizeColor(value)
    elseif field.normalize then
        output, reason = field.normalize(value)
    elseif field.valueType == "map" then
        output, reason = normalizeCollection(value, { maxDepth = 6, maxEntries = 128 })
    elseif field.valueType == "list" or field.valueType == "object" then
        output, reason = normalizeCollection(value, { maxDepth = 8, maxEntries = 128 })
    else
        output = copy(value)
    end
    if output == nil and value ~= nil then
        return nil, reason or "field_value_invalid"
    end
    return copy(output)
end

function Registry.Read(definition, fieldID)
    local field = Registry.Get(fieldID)
    local value
    if not field or type(definition) ~= "table" then return nil end
    if field.read then value = field.read(definition) else
        value = pathGet(definition, field.runtimePath)
    end
    return copy(value)
end

function Registry.Write(definition, fieldID, value)
    local field = Registry.Get(fieldID)
    if not field or type(definition) ~= "table" then return false end
    if field.write then return field.write(definition, copy(value)) end
    return pathSet(definition, field.runtimePath, copy(value))
end

function Registry.ClearRuntime(definition, fieldID)
    local field = Registry.Get(fieldID)
    if not field or type(definition) ~= "table" then return false end
    if field.clearRuntime then return field.clearRuntime(definition) end
    return pathClear(definition, field.runtimePath)
end

function Registry.ReadDraft(draft, fieldID)
    local field = Registry.Get(fieldID)
    if not field or type(draft) ~= "table" then return nil end
    if field.readDraft then return copy(field.readDraft(draft)) end
    return copy(pathGet(draft, field.draftPath))
end

function Registry.IsDraftAuthored(draft, fieldID)
    local field = Registry.Get(fieldID)
    local marker
    if not field or type(draft) ~= "table" then return false end
    marker = field.authoredPath and pathGet(draft, field.authoredPath) or nil
    if marker ~= nil then return marker == true end
    return Registry.ReadDraft(draft, fieldID) ~= nil
end

function Registry.Hash(value)
    return hash(stableEncode(value))
end

function Registry.Fingerprint()
    local fields = {}
    local list = descriptorList()
    for _, field in ipairs(list) do
        if field.networkable then
            fields[#fields + 1] = {
                id = field.id,
                wireCode = field.wireCode,
                valueType = field.valueType,
                introducedVersion = field.introducedVersion,
                deprecatedVersion = field.deprecatedVersion,
                authorable = field.authorable,
                persistable = field.persistable,
                bindingAllowed = field.bindingAllowed,
                clearable = field.clearable,
            }
        end
    end
    if not Registry._fingerprint then
        Registry._fingerprint = "registry:v" .. tostring(Registry.PROTOCOL_VERSION)
            .. ":" .. hash(stableEncode(fields))
    end
    return Registry._fingerprint
end

function Registry.Validate()
    local count = 0
    local seenCodes = {}
    local field
    for _, field in ipairs(descriptorList()) do
        count = count + 1
        if count > Registry.MAX_FIELDS then return false, "field_registry_too_large" end
        if type(field.id) ~= "string" or field.id == "" then
            return false, "field_id_missing"
        end
        if field.networkable then
            if not field.wireCode then return false, "network_field_wire_code_missing:" .. field.id end
            if Registry._retiredWireCodes[field.wireCode] then
                return false, "wire_code_retired:" .. tostring(field.wireCode)
            end
            if seenCodes[field.wireCode] then
                return false, "wire_code_duplicate:" .. tostring(field.wireCode)
            end
            seenCodes[field.wireCode] = field.id
        end
    end
    return true, count
end

function Registry.Serialize(blueprint)
    local Blueprint = PNC.NPCAuthoringBlueprint
    if not Blueprint then return nil, "blueprint_unavailable" end
    return Blueprint.Serialize(blueprint)
end

function Registry.Deserialize(payload)
    local Blueprint = PNC.NPCAuthoringBlueprint
    if not Blueprint then return nil, "blueprint_unavailable" end
    return Blueprint.Deserialize(payload)
end

local function fieldByWireCode(code)
    local numeric = tonumber(code)
    local field
    if not numeric then return nil end
    for _, field in pairs(Registry._fields) do
        if field.wireCode == numeric then return field end
    end
    return nil
end

function Registry.EncodeCompact(blueprint)
    local normalized
    local reason
    local values = {}
    local clears = {}
    local field
    local id
    local count = 0
    local clearCount = 0
    if not PNC.NPCAuthoringBlueprint then
        return nil, "blueprint_unavailable"
    end
    normalized, reason = PNC.NPCAuthoringBlueprint.Normalize(blueprint)
    if not normalized then return nil, reason end
    for id, value in pairs(normalized.fields) do
        count = count + 1
        if count > Registry.MAX_FIELDS then return nil, "too_many_compact_fields" end
        field = Registry.Get(id)
        if not field or not field.networkable then
            return nil, "field_not_networkable:" .. tostring(id)
        end
        values[field.wireCode] = copy(value)
    end
    for id, value in pairs(normalized.clears) do
        if value then
            clearCount = clearCount + 1
            if clearCount > Registry.MAX_CLEAR_FIELDS then
                return nil, "too_many_compact_clears"
            end
            field = Registry.Get(id)
            if not field or not field.networkable then
                return nil, "clear_not_networkable:" .. tostring(id)
            end
            clears[field.wireCode] = true
        end
    end
    return {
        protocolVersion = Registry.PROTOCOL_VERSION,
        registryFingerprint = Registry.Fingerprint(),
        schemaId = Registry.SCHEMA_ID,
        schemaVersion = Registry.SCHEMA_VERSION,
        generationSeed = normalized.generationSeed,
        values = values,
        clears = clears,
    }
end

function Registry.DecodeCompact(envelope)
    local Blueprint = PNC.NPCAuthoringBlueprint
    local raw
    local field
    local code
    local value
    local normalized
    local reason
    local count = 0
    local clearCount = 0
    if not Blueprint then return nil, "blueprint_unavailable" end
    if type(envelope) ~= "table" then return nil, "compact_envelope_invalid" end
    if tonumber(envelope.protocolVersion) ~= Registry.PROTOCOL_VERSION then
        return nil, "protocol_version_mismatch"
    end
    if tostring(envelope.registryFingerprint or "") ~= Registry.Fingerprint() then
        return nil, "registry_fingerprint_mismatch"
    end
    if tostring(envelope.schemaId or "") ~= Registry.SCHEMA_ID
        or tonumber(envelope.schemaVersion) ~= Registry.SCHEMA_VERSION
    then
        return nil, "schema_version_mismatch"
    end
    if type(envelope.values) ~= "table" or type(envelope.clears) ~= "table" then
        return nil, "compact_fields_invalid"
    end
    raw = Blueprint.New({ generationSeed = envelope.generationSeed })
    for code, value in pairs(envelope.values) do
        count = count + 1
        if count > Registry.MAX_FIELDS then return nil, "too_many_compact_fields" end
        field = fieldByWireCode(code)
        if not field or not field.networkable then
            return nil, "wire_code_unknown"
        end
        normalized, reason = Blueprint.Set(raw, field.id, value)
        if not normalized then return nil, reason end
        raw = normalized
    end
    for code, value in pairs(envelope.clears) do
        if value then
            clearCount = clearCount + 1
            if clearCount > Registry.MAX_CLEAR_FIELDS then
                return nil, "too_many_compact_clears"
            end
            if envelope.values[code] ~= nil then
                return nil, "compact_value_clear_conflict"
            end
            field = fieldByWireCode(code)
            if not field or not field.networkable then
                return nil, "clear_wire_code_unknown"
            end
            raw, reason = Blueprint.Clear(raw, field.id)
            if not raw then return nil, reason end
        end
    end
    return Blueprint.Normalize(raw)
end

for _, field in ipairs(DESCRIPTORS) do
    Registry._fields[field.id] = field
end

return Registry
