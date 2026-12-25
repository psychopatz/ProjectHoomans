local Provider = {}

function Provider.configure(config, source, policy, bridge)
    local function build()
        local entries = {}
        local stateCounts = {}
        local sourceCounts = {}
        local generatedBridgeFiles = {}
        local dedupedZombieClips = {}
        local bridgeCount = 0
        local fullBodyBridgeCount = 0
        local dedupedZombieRows = 0
        local playerCatalogClips = policy.buildPlayerCatalog(
            source.rawFiles, source.resolve
        )

        for _, raw in ipairs(source.rawFiles) do
            local value = source.resolve(raw)
            local fields = value.fields
            local spec = value.spec
            local duplicateZombieClip = spec.source == "zombie"
                and fields.anim ~= nil and fields.anim ~= ""
                and playerCatalogClips[fields.anim] == true
            if duplicateZombieClip then
                dedupedZombieRows = dedupedZombieRows + 1
                dedupedZombieClips[fields.anim] = true
            else
                local isNative = spec.source == "player_native"
                local isEmote = spec.id == "native_emotes"
                local action = isNative and policy.actionName(value.conditions)
                    or nil
                local emote = isNative and policy.emoteName(value.conditions)
                    or nil
                local hasClip = fields.anim ~= nil and fields.anim ~= ""
                local entryState
                local mode
                local route
                local playable
                local bridgePath
                local bridgeFile
                local selectedAction = action
                local selectedEmote = emote
                local variables = isNative
                    and (isEmote and {} or policy.selectors(value.conditions))
                    or {}
                local fullBodyPreview = policy.wantsFullBodyPreview(value)
                local compatibility
                local unsupportedReason

                if isNative then
                    entryState = isEmote and "Emote" or action or "unbound"
                    mode = (isEmote or fullBodyPreview) and "emote" or "action"
                    route = fullBodyPreview
                        and "player_emote_bridge" or "native_player"
                    playable = hasClip and (fullBodyPreview or
                        ((isEmote and emote ~= nil and emote ~= "")
                            or (not isEmote and action ~= nil and action ~= "")))
                    compatibility = fullBodyPreview
                        and "full-body player emote preview"
                        or "native player context"
                    if not playable then
                        unsupportedReason =
                            "No supported player action/emote selector"
                    end
                    if playable and fullBodyPreview then
                        local name = policy.bridgeName(value)
                        bridgeFile = name .. ".xml"
                        selectedAction = nil
                        selectedEmote = name
                        bridgePath = bridge.write(value, name, "full_body_emote")
                        generatedBridgeFiles["emote/" .. bridgeFile] = true
                        bridgeCount = bridgeCount + 1
                        fullBodyBridgeCount = fullBodyBridgeCount + 1
                    end
                else
                    entryState = spec.source == "zombie"
                        and policy.rootState(value.relative)
                        or "player/" .. tostring(value.folder)
                    mode = fullBodyPreview and "emote" or "action"
                    route = hasClip and (fullBodyPreview
                        and "player_emote_bridge" or "player_bridge")
                        or "zombie_only"
                    playable = hasClip
                    compatibility = playable and (fullBodyPreview
                        and "experimental full-body player emote bridge"
                        or "experimental player action bridge")
                        or "source graph only"
                    unsupportedReason = not hasClip
                        and "Source XML has no resolved animation clip" or nil
                    if playable then
                        local name = policy.bridgeName(value)
                        bridgeFile = name .. ".xml"
                        if fullBodyPreview then
                            selectedAction = nil
                            selectedEmote = name
                        else
                            selectedAction = name
                        end
                        bridgePath = bridge.write(value, name,
                            fullBodyPreview and "full_body_emote" or "action")
                        generatedBridgeFiles[(fullBodyPreview
                            and "emote/" or "actions/") .. bridgeFile] = true
                        bridgeCount = bridgeCount + 1
                        if fullBodyPreview then
                            fullBodyBridgeCount = fullBodyBridgeCount + 1
                        end
                    end
                end

                local entry = {
                    state = entryState,
                    source = spec.source,
                    sourceState = isNative and spec.statePrefix
                        or spec.statePrefix .. "/" .. tostring(value.folder),
                    mode = mode,
                    route = route,
                    compatibility = compatibility,
                    unsupportedReason = unsupportedReason,
                    folder = value.folder,
                    file = value.file,
                    path = value.path,
                    originalPath = value.path,
                    bridgeFile = bridgeFile,
                    bridgePath = bridgePath,
                    extends = value.extends,
                    node = fields.name,
                    anim = fields.anim,
                    action = selectedAction,
                    emote = selectedEmote,
                    fullBody = fullBodyPreview,
                    looped = policy.safeBoolean(fields.looped, true),
                    speed = tonumber(fields.speed) or 1.0,
                    playable = playable == true,
                    variables = variables,
                    transitionCount = value.transitionCount or 0,
                    conditions = value.conditions,
                    events = value.events,
                }
                entries[#entries + 1] = entry
                stateCounts[entry.state] = (stateCounts[entry.state] or 0) + 1
                sourceCounts[entry.source] =
                    (sourceCounts[entry.source] or 0) + 1
            end
        end

        local dedupedZombieClipCount = 0
        for _ in pairs(dedupedZombieClips) do
            dedupedZombieClipCount = dedupedZombieClipCount + 1
        end
        return {
            entries = entries,
            stateCounts = stateCounts,
            sourceCounts = sourceCounts,
            bridgeCount = bridgeCount,
            fullBodyBridgeCount = fullBodyBridgeCount,
            dedupedZombieRows = dedupedZombieRows,
            dedupedZombieClipCount = dedupedZombieClipCount,
            generatedBridgeFiles = generatedBridgeFiles,
        }
    end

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
        local folderField = (entry.folder == entry.state) and "=" or encOpt(entry.folder)
        local origPathField = (entry.originalPath == entry.path) and "=" or encOpt(entry.originalPath)
        return table.concat({
            encOpt(entry.source),
            encOpt(entry.state),
            encOpt(entry.sourceState),
            folderField,
            encOpt(entry.file),
            encOpt(entry.path),
            origPathField,
            encOpt(entry.extends),
            encOpt(entry.node),
            encOpt(entry.anim),
            entry.looped and "1" or "0",
            tostring(entry.speed or 1.0),
            entry.playable and "1" or "0",
            tostring(entry.transitionCount or 0),
            encOpt(entry.mode),
            encOpt(entry.route),
            encOpt(entry.compatibility),
            entry.fullBody and "1" or "0",
            encOpt(entry.action),
            encOpt(entry.emote),
            encOpt(entry.bridgeFile),
            encOpt(entry.bridgePath),
            encOpt(entry.unsupportedReason),
            encSubs(entry.conditions, "name", "kind", "value"),
            encSubs(entry.events, "name", "time", "parameter"),
            encSubs(entry.variables, "name", "kind", "value"),
        }, "|")
    end

    local function write(result)
        table.sort(result.entries, function(left, right)
            if left.state ~= right.state then return left.state < right.state end
            if left.source ~= right.source then return left.source < right.source end
            return (left.file or "") < (right.file or "")
        end)

        local output = {}
        local function line(value) output[#output + 1] = value end
        line("-- GENERATED FILE. Compact lazy-hydrated catalog ("
            .. tostring(#result.entries) .. " XML nodes; "
            .. tostring(result.bridgeCount) .. " static player bridges).")
        line("-- Entries hydrate lazily on first access to PNC.PlayerAnimationDebugCatalog.entries.")
        line("PNC = PNC or {}")
        line("")
        line("local PACKED_ROWS = {")
        for i = 1, #result.entries, 3 do
            local chunk = {}
            for j = i, math.min(i + 2, #result.entries) do
                chunk[#chunk + 1] = packEntry(result.entries[j])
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
        line("        local row = {}")
        line("        if k3 then")
        line("            local a, b, c = string.match(item, \"^([^%^]*)%^([^%^]*)%^?(.*)$\")")
        line("            if a ~= \"-\" then row[k1] = a end")
        line("            if b ~= \"-\" then row[k2] = b end")
        line("            if c ~= \"-\" then row[k3] = c end")
        line("        else")
        line("            local a, b = string.match(item, \"^([^%^]*)%^?(.*)$\")")
        line("            if a ~= \"-\" then row[k1] = a end")
        line("            if b ~= \"-\" then row[k2] = b end")
        line("        end")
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
        line("            local state = f[2]")
        line("            local folder = (f[4] == \"=\") and state or f[4]")
        line("            local path = f[6]")
        line("            local origPath = (f[7] == \"=\") and path or f[7]")
        line("            entries[#entries + 1] = {")
        line("                source = f[1],")
        line("                state = state,")
        line("                sourceState = f[3],")
        line("                folder = folder,")
        line("                file = f[5],")
        line("                path = path,")
        line("                originalPath = origPath,")
        line("                extends = optStr(f[8]),")
        line("                node = optStr(f[9]),")
        line("                anim = optStr(f[10]),")
        line("                looped = f[11] == \"1\",")
        line("                speed = tonumber(f[12]),")
        line("                playable = f[13] == \"1\",")
        line("                transitionCount = tonumber(f[14]),")
        line("                mode = f[15],")
        line("                route = f[16],")
        line("                compatibility = f[17],")
        line("                fullBody = f[18] == \"1\",")
        line("                action = optStr(f[19]),")
        line("                emote = optStr(f[20]),")
        line("                bridgeFile = optStr(f[21]),")
        line("                bridgePath = optStr(f[22]),")
        line("                unsupportedReason = optStr(f[23]),")
        line("                conditions = decodeSubs(f[24], \"name\", \"kind\", \"value\"),")
        line("                events = decodeSubs(f[25], \"name\", \"time\", \"parameter\"),")
        line("                variables = decodeSubs(f[26], \"name\", \"kind\", \"value\"),")
        line("            }")
        line("        end")
        line("    end")
        line("    PACKED_ROWS = nil")
        line("    return entries")
        line("end")
        line("")
        line("local catalog = {")
        line("    generatedCount = " .. tostring(#result.entries) .. ",")
        line("    bridgeCount = " .. tostring(result.bridgeCount) .. ",")
        line("    fullBodyBridgeCount = "
            .. tostring(result.fullBodyBridgeCount) .. ",")
        line("    dedupe = {")
        line("        [\"policy\"]=\"resolved zombie m_AnimName already playable from player catalog\", [\"zombieClipsRemoved\"]="
            .. tostring(result.dedupedZombieClipCount) .. ",")
        line("        [\"zombieRowsRemoved\"]=" .. tostring(result.dedupedZombieRows) .. ",")
        line("    },")
        line("    sourceCounts = {")
        local sources = {}
        for sourceName in pairs(result.sourceCounts) do
            sources[#sources + 1] = sourceName
        end
        table.sort(sources)
        local srcParts = {}
        for _, sourceName in ipairs(sources) do
            srcParts[#srcParts + 1] = "[" .. quote(sourceName) .. "]=" .. tostring(result.sourceCounts[sourceName]) .. ","
        end
        line("        " .. table.concat(srcParts, " "))
        line("    },")
        line("    stateCounts = {")
        local states = {}
        for state in pairs(result.stateCounts) do states[#states + 1] = state end
        table.sort(states)
        for i = 1, #states, 4 do
            local parts = {}
            for j = i, math.min(i + 3, #states) do
                local st = states[j]
                parts[#parts + 1] = "[" .. quote(st) .. "]=" .. tostring(result.stateCounts[st]) .. ","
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
        line("PNC.PlayerAnimationDebugCatalog = catalog")
        line("return PNC.PlayerAnimationDebugCatalog")
        line("")

        local outputFile = assert(io.open(config.outputPath, "wb"))
        outputFile:write(table.concat(output, "\n"))
        outputFile:close()
        print("Generated " .. config.outputPath .. " with "
            .. tostring(#result.entries) .. " entries and "
            .. tostring(result.bridgeCount) .. " player bridges")
    end

    return { build = build, write = write }
end

return Provider
