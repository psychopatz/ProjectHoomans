-- Value normalizers, path accessors, and descriptor builder for NPCAuthoringFieldRegistry.

local N = {}

local function copy(value, seen)
    if PNC and PNC.Core and PNC.Core.DeepCopy then
        return PNC.Core.DeepCopy(value)
    end
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local output = {}
    seen[value] = output
    for key, child in pairs(value) do
        output[copy(key, seen)] = copy(child, seen)
    end
    return output
end

local function trim(value)
    local output = tostring(value or "")
    output = string.gsub(output, "^%s+", "")
    output = string.gsub(output, "%s+$", "")
    return output ~= "" and output or nil
end

local function normalizeString(value, limits)
    if value == nil then return nil end
    if value == "" and limits and limits.allowEmpty then return "" end
    local output = trim(value)
    if not output then return nil end
    limits = limits or {}
    if limits.maxLength and #output > limits.maxLength then
        return nil, "string_too_long"
    end
    return output
end

local function normalizeBoolean(value)
    if type(value) ~= "boolean" then return nil, "boolean_required" end
    return value
end

local function normalizeNumber(value, limits)
    local output = tonumber(value)
    if not output then return nil, "number_required" end
    limits = limits or {}
    if limits.integer then
        output = math.floor(output)
    end
    if limits.min and output < limits.min then
        return nil, "number_below_min"
    end
    if limits.max and output > limits.max then
        return nil, "number_above_max"
    end
    return output
end

local function normalizeColor(value)
    if type(value) ~= "table" then return nil, "color_required" end
    local output = {}
    for _, key in ipairs({ "r", "g", "b" }) do
        local number = tonumber(value[key])
        if not number then return nil, "color_component_required" end
        output[key] = math.max(0, math.min(1, number))
    end
    return output
end

local function normalizeCollection(value, limits, depth)
    if type(value) ~= "table" then return nil, "table_required" end
    limits = limits or {}
    depth = depth or 0
    if depth > (limits.maxDepth or 8) then
        return nil, "table_too_deep"
    end
    local output = {}
    local count = 0
    for key, child in pairs(value) do
        count = count + 1
        if count > (limits.maxEntries or 128) then
            return nil, "table_too_large"
        end
        if type(child) == "table" then
            local normalized, reason = normalizeCollection(child, limits, depth + 1)
            if not normalized then return nil, reason end
            output[key] = normalized
        elseif type(child) == "string" then
            local normalized, reason = normalizeString(child, limits)
            if not normalized and child ~= "" then return nil, reason end
            output[key] = normalized
        elseif type(child) == "number" or type(child) == "boolean" then
            output[key] = child
        elseif child == nil then
            output[key] = nil
        else
            return nil, "unsupported_value_type"
        end
    end
    return output
end

local function normalizeMap(value)
    if type(value) ~= "table" then return nil, "map_required" end
    local output = {}
    for key, child in pairs(value) do
        if child then output[tostring(key)] = true end
    end
    return output
end

local function pathGet(root, path)
    local current = root
    local index
    if type(path) ~= "table" then return nil end
    for index = 1, #path do
        if type(current) ~= "table" then return nil end
        current = current[path[index]]
    end
    return current
end

local function pathSet(root, path, value)
    local current = root
    local index
    if type(path) ~= "table" or #path == 0 then return false end
    for index = 1, #path - 1 do
        if type(current[path[index]]) ~= "table" then
            current[path[index]] = {}
        end
        current = current[path[index]]
    end
    current[path[#path]] = value
    return true
end

local function pathClear(root, path)
    local current = root
    local index
    if type(path) ~= "table" or #path == 0 then return false end
    for index = 1, #path - 1 do
        if type(current) ~= "table" then return false end
        current = current[path[index]]
    end
    if type(current) ~= "table" then return false end
    current[path[#path]] = nil
    return true
end

local function normalizeAppearance(value)
    local appearance = PNC and PNC.Identity and PNC.Identity.Appearance
    if appearance and appearance.Normalize then
        return appearance.Normalize(value)
    end
    return normalizeCollection(value, { maxDepth = 8, maxEntries = 128 })
end

local function normalizeSkillLevels(value)
    if PNC and PNC.Types and PNC.Types.NormalizeSkillLevels then
        return PNC.Types.NormalizeSkillLevels(value)
    end
    if type(value) ~= "table" then return nil, "skill_map_required" end
    local output = {}
    for key, level in pairs(value) do
        local number = tonumber(level)
        if not number or number < 0 or number > 10
            or number ~= math.floor(number)
        then
            return nil, "invalid_skill_level:" .. tostring(key)
        end
        output[tostring(key)] = number
    end
    return output
end

local function normalizeTraits(value, kind)
    if kind == "physiological"
        and PNC and PNC.PlayerNeedsModel
        and PNC.PlayerNeedsModel.NormalizeTraits
    then
        return PNC.PlayerNeedsModel.NormalizeTraits(value)
    end
    if kind == "dynamic"
        and PNC and PNC.ConditionStats
        and PNC.ConditionStats.NormalizeTraits
    then
        return PNC.ConditionStats.NormalizeTraits(value)
    end
    if kind == "npc"
        and PNC and PNC.NPCTraits
        and PNC.NPCTraits.NormalizeSet
    then
        return PNC.NPCTraits.NormalizeSet(value)
    end
    return normalizeMap(value)
end

local function descriptor(id, wireCode, valueType, options)
    options = options or {}
    options.id = id
    options.wireCode = wireCode
    options.valueType = valueType
    options.introducedVersion = options.introducedVersion or 1
    options.authorable = options.authorable == true
    options.persistable = options.persistable == true
    options.networkable = options.networkable == true
    options.bindingAllowed = options.bindingAllowed == true
    options.clearable = options.clearable == true
    return options
end

N.copy = copy
N.trim = trim
N.normalizeString = normalizeString
N.normalizeBoolean = normalizeBoolean
N.normalizeNumber = normalizeNumber
N.normalizeColor = normalizeColor
N.normalizeCollection = normalizeCollection
N.normalizeMap = normalizeMap
N.pathGet = pathGet
N.pathSet = pathSet
N.pathClear = pathClear
N.normalizeAppearance = normalizeAppearance
N.normalizeSkillLevels = normalizeSkillLevels
N.normalizeTraits = normalizeTraits
N.descriptor = descriptor

return N
