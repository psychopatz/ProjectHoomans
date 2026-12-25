-- Generates the in-game NPC animation debug catalog from the shipped
-- AnimSets/zombie XML files. Run from the ProjectHoomans repository root:
--     lua tools/generate_pnc_animation_debug_catalog.lua

local sourceRoot =
    "Contents/mods/ProjectHoomans/common/media/AnimSets/zombie"
local outputPath =
    "Contents/mods/ProjectHoomans/42.23/media/lua/client/PNC/Debug/"
        .. "PNC_AnimationDebugCatalog.lua"

local function readFile(path)
    local file = assert(io.open(path, "rb"))
    local value = file:read("*a")
    file:close()
    return value
end

local function firstTag(xml, tag)
    return xml:match("<" .. tag .. ">(.-)</" .. tag .. ">")
end

local function parseFields(xml)
    return {
        name = firstTag(xml, "m_Name"),
        anim = firstTag(xml, "m_AnimName"),
        looped = firstTag(xml, "m_Looped"),
        speed = firstTag(xml, "m_SpeedScale"),
    }
end

local function parseCondition(block)
    local kind = firstTag(block, "m_Type") or ""
    local value
    if kind == "BOOL" then
        value = firstTag(block, "m_BoolValue")
    elseif kind == "GTR" or kind == "LESS" then
        value = firstTag(block, "m_FloatValue")
    else
        value = firstTag(block, "m_StringValue")
    end
    return {
        name = firstTag(block, "m_Name"),
        kind = kind ~= "" and kind or nil,
        value = value,
    }
end

local function parseEvent(block)
    return {
        name = firstTag(block, "m_EventName"),
        time = firstTag(block, "m_Time")
            or firstTag(block, "m_TimePc"),
        parameter = firstTag(block, "m_ParameterValue"),
    }
end

local function parseArray(xml, tag, parser)
    local result = {}
    for block in xml:gmatch("<" .. tag .. ">(.-)</" .. tag .. ">") do
        result[#result + 1] = parser(block)
    end
    return result
end

local function cloneTable(value)
    local result = {}
    for key, child in pairs(value or {}) do
        result[key] = type(child) == "table" and cloneTable(child) or child
    end
    return result
end

local function mergeRecord(parent, child)
    local result = cloneTable(parent or {})
    for key, value in pairs(child or {}) do
        if value ~= nil then result[key] = value end
    end
    return result
end

local function mergeArray(parent, child)
    local result = cloneTable(parent or {})
    for index, value in ipairs(child or {}) do
        result[index] = mergeRecord(result[index], value)
    end
    return result
end

local function normalizePath(path)
    local parts = {}
    for part in path:gmatch("[^/]+") do
        if part == ".." then
            assert(#parts > 0, "invalid parent path: " .. path)
            parts[#parts] = nil
        elseif part ~= "." and part ~= "" then
            parts[#parts + 1] = part
        end
    end
    return table.concat(parts, "/")
end

local files = {}
local command = 'find "' .. sourceRoot
    .. '" -mindepth 2 -type f -name "*.xml" | sort'
local pipe = assert(io.popen(command, "r"))
for path in pipe:lines() do files[#files + 1] = path end
assert(pipe:close())

local rawByPath = {}
for _, path in ipairs(files) do
    local relative = assert(
        path:match("/zombie/(.+)$"),
        "unrecognized animation path: " .. path
    )
    local state = assert(relative:match("^([^/]+)/"))
    local folder, file = assert(relative:match("^(.+)/([^/]+)$"))
    local xml = readFile(path)
    rawByPath[path] = {
        state = state,
        folder = folder,
        file = file,
        path = "media/AnimSets/zombie/" .. relative,
        extends = xml:match('<animNode[^>]-x_extends="([^"]+)"'),
        fields = parseFields(xml),
        conditions = parseArray(xml, "m_Conditions", parseCondition),
        events = parseArray(xml, "m_Events", parseEvent),
        transitionCount = select(
            2,
            xml:gsub("<m_Transitions>", "")
        ),
    }
end

local resolved = {}
local resolving = {}
local function resolve(path)
    if resolved[path] then return resolved[path] end
    assert(not resolving[path], "cyclic x_extends chain: " .. path)
    resolving[path] = true
    local raw = assert(rawByPath[path], "missing catalog source: " .. path)
    local parent
    if raw.extends then
        local parentPath = normalizePath(
            sourceRoot .. "/" .. raw.folder .. "/" .. raw.extends
        )
        parent = resolve(parentPath)
    end
    local entry = {
        state = raw.state,
        folder = raw.folder,
        file = raw.file,
        path = raw.path,
        extends = raw.extends,
        fields = mergeRecord(parent and parent.fields, raw.fields),
        conditions = mergeArray(
            parent and parent.conditions,
            raw.conditions
        ),
        events = mergeArray(parent and parent.events, raw.events),
        transitionCount = raw.transitionCount,
    }
    resolving[path] = nil
    resolved[path] = entry
    return entry
end

local entries = {}
local stateCounts = {}
for _, path in ipairs(files) do
    local value = resolve(path)
    entries[#entries + 1] = value
    stateCounts[value.state] = (stateCounts[value.state] or 0) + 1
end
table.sort(entries, function(left, right)
    if left.state ~= right.state then return left.state < right.state end
    return left.file < right.file
end)

local function quote(value)
    if value == nil then return "nil" end
    return string.format("%q", tostring(value))
end

local function encOpt(value)
    if value == nil then return "-" end
    return tostring(value)
end

local function encSubs(list, k1, k2, k3)
    if type(list) ~= "table" or #list == 0 then return "" end
    local parts = {}
    for i = 1, #list do
        local row = list[i]
        local a = encOpt(row[k1])
        local b = encOpt(row[k2])
        if k3 then
            local c = encOpt(row[k3])
            parts[i] = a .. "^" .. b .. "^" .. c
        else
            parts[i] = a .. "^" .. b
        end
    end
    return table.concat(parts, "~")
end

local function packEntry(entry)
    local fields = entry.fields or {}
    local folderField = (entry.folder == entry.state) and "=" or entry.folder
    local defaultPath = "media/AnimSets/zombie/" .. entry.folder .. "/" .. entry.file
    local pathField = (entry.path == defaultPath) and "=" or entry.path
    local playable = (fields.anim ~= nil and fields.anim ~= "") and "1" or "0"
    local looped = (fields.looped == "true") and "1" or "0"
    local speed = tostring(tonumber(fields.speed) or 1.0)
    return table.concat({
        entry.state,
        folderField,
        entry.file,
        pathField,
        encOpt(entry.extends),
        encOpt(fields.name),
        encOpt(fields.anim),
        looped,
        speed,
        playable,
        tostring(entry.transitionCount or 0),
        encSubs(entry.conditions, "name", "kind", "value"),
        encSubs(entry.events, "name", "time", "parameter"),
    }, "|")
end

local output = {}
local function line(value) output[#output + 1] = value end
line("-- GENERATED FILE. Compact lazy-hydrated catalog ("
    .. tostring(#entries) .. " zombie AnimSet XML nodes).")
line("-- Re-packed from common/media/AnimSets/zombie; entries hydrate on first access.")
line("PNC = PNC or {}")
line("")
line("local PACKED_ROWS = {")
for i = 1, #entries, 3 do
    local chunk = {}
    for j = i, math.min(i + 2, #entries) do
        chunk[#chunk + 1] = packEntry(entries[j])
    end
    line("    " .. quote(table.concat(chunk, ";")) .. ",")
end
line("}")
line("")
line("local function optStr(v)")
line("    if v == \"-\" then return nil end")
line("    return v")
line("end")
line("")
line("local function decodeSubs(raw, k1, k2, k3)")
line("    local out = {}")
line("    if not raw or raw == \"\" then return out end")
line("    for item in string.gmatch(raw, \"[^~]+\") do")
line("        local a, b, c = string.match(item, \"^([^%^]*)%^([^%^]*)%^?(.*)$\")")
line("        local row = {}")
line("        if a ~= \"-\" then row[k1] = a end")
line("        if b ~= \"-\" then row[k2] = b end")
line("        if k3 and c ~= \"-\" then row[k3] = c end")
line("        out[#out + 1] = row")
line("    end")
line("    return out")
line("end")
line("")
line("local function unpackEntries()")
line("    local entries = {}")
line("    local f = {}")
line("    for i = 1, #PACKED_ROWS do")
line("        for rec in string.gmatch(PACKED_ROWS[i], \"[^;]+\") do")
line("            local n = 0")
line("            local pos = 1")
line("            while true do")
line("                local sep = string.find(rec, \"|\", pos, true)")
line("                n = n + 1")
line("                if sep then")
line("                    f[n] = string.sub(rec, pos, sep - 1)")
line("                    pos = sep + 1")
line("                else")
line("                    f[n] = string.sub(rec, pos)")
line("                    break")
line("                end")
line("            end")
line("            local state = f[1]")
line("            local folder = (f[2] == \"=\") and state or f[2]")
line("            local file = f[3]")
line("            local path = (f[4] == \"=\") and (\"media/AnimSets/zombie/\" .. folder .. \"/\" .. file) or f[4]")
line("            entries[#entries + 1] = {")
line("                state = state,")
line("                folder = folder,")
line("                file = file,")
line("                path = path,")
line("                extends = optStr(f[5]),")
line("                node = optStr(f[6]),")
line("                anim = optStr(f[7]),")
line("                looped = f[8] == \"1\",")
line("                speed = tonumber(f[9]),")
line("                playable = f[10] == \"1\",")
line("                transitionCount = tonumber(f[11]),")
line("                conditions = decodeSubs(f[12], \"name\", \"kind\", \"value\"),")
line("                events = decodeSubs(f[13], \"name\", \"time\", \"parameter\"),")
line("            }")
line("        end")
line("    end")
line("    PACKED_ROWS = nil")
line("    return entries")
line("end")
line("")
line("local catalog = {")
line("    generatedCount = " .. tostring(#entries) .. ",")
line("    stateCounts = {")
local states = {}
for state in pairs(stateCounts) do states[#states + 1] = state end
table.sort(states)
for i = 1, #states, 4 do
    local parts = {}
    for j = i, math.min(i + 3, #states) do
        local st = states[j]
        parts[#parts + 1] = "[" .. quote(st) .. "]=" .. tostring(stateCounts[st]) .. ","
    end
    line("        " .. table.concat(parts, " "))
end
line("    },")
line("}")
line("setmetatable(catalog, {")
line("    __index = function(self, key)")
line("        if key == \"entries\" then")
line("            local list = unpackEntries()")
line("            rawset(self, \"entries\", list)")
line("            return list")
line("        end")
line("        return nil")
line("    end,")
line("})")
line("")
line("PNC.AnimationDebugCatalog = catalog")
line("return PNC.AnimationDebugCatalog")
line("")

local outputFile = assert(io.open(outputPath, "wb"))
outputFile:write(table.concat(output, "\n"))
outputFile:close()
print("Generated " .. outputPath .. " with " .. tostring(#entries) .. " entries")
