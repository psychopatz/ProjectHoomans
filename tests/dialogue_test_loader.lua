-- Standalone Lua test helper that auto-discovers and loads self-registering
-- Dialogue packs (mirroring Project Zomboid Build 42's shared/ loader) with
-- zero hardcoded pack manifests.
local M = {}
M._loaded = false

local CORE_ROOT = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/"
local CORE_RT_ROOT = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/42.23/media/lua/shared/"
local PH_ROOT = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/"
local PH_RT_ROOT = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/42.23/media/lua/shared/"

local function listLuaModules(baseRoot, relDir, skipCompat)
    local target = baseRoot .. relDir
    local cmd = string.format('find %q -type f -name "*.lua" 2>/dev/null | sort', target)
    local handle = io.popen(cmd, "r")
    if not handle then return {} end
    local out = {}
    local prefixLen = #baseRoot
    for full in handle:lines() do
        local rel = full:sub(prefixLen + 1)
        if not (skipCompat and string.find(rel, "/Compat/", 1, true)) then
            out[#out + 1] = rel:gsub("%.lua$", "")
        end
    end
    handle:close()
    return out
end

local function listLuaModulesMulti(baseRoots, relDir, skipCompat)
    local seen = {}
    local out = {}
    for i = 1, #baseRoots do
        local found = listLuaModules(baseRoots[i], relDir, skipCompat)
        for j = 1, #found do
            local mod = found[j]
            if not seen[mod] then
                seen[mod] = true
                out[#out + 1] = mod
            end
        end
    end
    table.sort(out, function(a, b) return a < b end)
    return out
end

local function hasAnyKey(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

function M.loadAll(opts)
    local roots = {
        CORE_RT_ROOT .. "?.lua",
        CORE_ROOT .. "?.lua",
        PH_RT_ROOT .. "?.lua",
        PH_ROOT .. "?.lua",
    }
    for i = 1, #roots do
        if not string.find(package.path, roots[i], 1, true) then
            package.path = roots[i] .. ";" .. package.path
        end
    end

    local coreRoots = { CORE_RT_ROOT, CORE_ROOT }
    local phRoots = { PH_RT_ROOT, PH_ROOT }
    local includeCompat = type(opts) == "table" and opts.includeCompat == true
    local corePacks = listLuaModulesMulti(coreRoots, "PsychopatzCore/Dialogue", true)
    local phPacks = listLuaModulesMulti(phRoots, "PNC/Dialogue", not includeCompat)

    local existingDialogue = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue
    local needsDialogueReload = not (existingDialogue and hasAnyKey(existingDialogue._pools))
    if needsDialogueReload then
        package.loaded["PsychopatzCore/ConvoEngine/Dialogue"] = nil
        package.loaded["PsychopatzCore/ConvoEngine/DialogueStories"] = nil
        for i = 1, #corePacks do package.loaded[corePacks[i]] = nil end
        for i = 1, #phPacks do package.loaded[phPacks[i]] = nil end
    elseif includeCompat then
        for i = 1, #phPacks do
            if string.find(phPacks[i], "/Compat/", 1, true) then
                package.loaded[phPacks[i]] = nil
            end
        end
    end

    local existingReg = PNC and PNC.ConvoEngine and PNC.ConvoEngine.Registry
    local needsRegistryReload = needsDialogueReload
        or not (existingReg and #(existingReg.BEHAVIORS or {}) > 0 and #(existingReg.PATTERNS or {}) > 0)

    local coreDataDirs = {
        "PsychopatzCore/ConvoEngine/Patterns",
        "PsychopatzCore/ConvoEngine/Beat",
        "PsychopatzCore/ConvoEngine/Behavior",
        "PsychopatzCore/ConvoEngine/UI",
    }
    local phDataDirs = {
        "PNC/ConvoEngine/Behavior",
        "PNC/ConvoEngine/Packs",
        "PNC/ConvoEngine/UI/Dialogue",
    }
    if needsRegistryReload or not M._loaded then
        for i = 1, #coreDataDirs do
            local mods = listLuaModulesMulti(coreRoots, coreDataDirs[i], false)
            for j = 1, #mods do
                if needsRegistryReload then package.loaded[mods[j]] = nil end
                require(mods[j])
            end
        end
        for i = 1, #phDataDirs do
            local mods = listLuaModulesMulti(phRoots, phDataDirs[i], false)
            for j = 1, #mods do
                if needsRegistryReload then package.loaded[mods[j]] = nil end
                require(mods[j])
            end
        end
        local okReg, phReg = pcall(require, "PNC/ConvoEngine/Registry")
        if okReg and type(phReg) == "table" and type(phReg.SyncCoreFoundation) == "function" then
            phReg.SyncCoreFoundation()
        end
    end
    local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
    local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
    if includeCompat then
        local Compat = require "PsychopatzCore/ConvoEngine/DialogueCompat"
        if type(Compat.SetActiveModsForTest) == "function" then
            Compat.SetActiveModsForTest({
                "Bandits", "Bandits2", "BanditsDayOne",
                "CompanionDogs", "Necroa", "ProjectALife",
            })
        end
    end
    if needsDialogueReload or not M._loaded or includeCompat then
        for i = 1, #corePacks do require(corePacks[i]) end
        for i = 1, #phPacks do require(phPacks[i]) end
    end
    M._loaded = true
    return {
        errors = (Dialogue._diagnostics and Dialogue._diagnostics.errors) or {},
        warnings = (Dialogue._diagnostics and Dialogue._diagnostics.warnings) or {},
        storyErrors = (Stories._diagnostics and Stories._diagnostics.errors) or {},
        storyWarnings = (Stories._diagnostics and Stories._diagnostics.warnings) or {},
    }
end

function M.loadMemoryDefinitions()
    local roots = {
        CORE_RT_ROOT .. "?.lua",
        CORE_ROOT .. "?.lua",
        PH_RT_ROOT .. "?.lua",
        PH_ROOT .. "?.lua",
    }
    for i = 1, #roots do
        if not string.find(package.path, roots[i], 1, true) then
            package.path = roots[i] .. ";" .. package.path
        end
    end
    local mods = listLuaModulesMulti({ PH_RT_ROOT, PH_ROOT }, "PNC/Conversation/Definitions/Memory", false)
    for i = 1, #mods do
        package.loaded[mods[i]] = nil
        require(mods[i])
    end
    return #mods
end

return M
