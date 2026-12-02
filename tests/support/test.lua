local Test = {}
local origRequire = require

local repository = os.getenv("PZ_TEST_REPOSITORY") or "."
local config = dofile(repository .. "/tests/test_config.lua")
local hoomansRuntime = os.getenv("PZ_TEST_HOOMANS_RUNTIME")
    or config.projectHoomansRuntime
local coreRuntime = os.getenv("PZ_TEST_CORE_RUNTIME")
    or config.psychopatzCoreRuntime
local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
    or config.psychopatzCoreRepository

local roots = {
    ProjectHoomans = repository .. "/Contents/mods/ProjectHoomans/"
        .. hoomansRuntime .. "/media/lua/",
    ProjectHoomansMod = repository .. "/Contents/mods/ProjectHoomans/"
        .. hoomansRuntime .. "/",
    ProjectHoomansCommonMod = repository .. "/Contents/mods/ProjectHoomans/common/",
    ProjectHoomansCommon = repository .. "/Contents/mods/ProjectHoomans/common/media/",
    PsychopatzCore = coreRepository .. "/Contents/mods/PsychopatzCore/",
}
local defaultPackagePathsAdded = false

-- Isolated smoke tests load individual Hoomans modules instead of the normal
-- shared composition root. Preserve the old getText-shaped test behavior for
-- those modules without changing the production runtime or monkey-patching
-- the game translation API.
local function installTranslationFallback()
    local existing = getmetatable(_G)
    if existing and existing.__pncTranslationFallback then return end

    local previousNewIndex = existing and existing.__newindex
    local previousIndex = existing and existing.__index
    local fallbackPNC = {}
    local metatable = {}
    if existing then
        for key, value in pairs(existing) do metatable[key] = value end
    end
    metatable.__pncTranslationFallback = true
    metatable.__index = function(table, key)
        if key == "PNC" and rawget(table, key) == nil then
            return fallbackPNC
        end
        if type(previousIndex) == "function" then
            return previousIndex(table, key)
        end
        if type(previousIndex) == "table" then return previousIndex[key] end
        return nil
    end
    metatable.__newindex = function(table, key, value)
        if key == "PNC" and type(value) == "table" then
            if value ~= fallbackPNC then
                for field in pairs(fallbackPNC) do
                    if field ~= "Translation" then fallbackPNC[field] = nil end
                end
                if not value.Translation then
                    value.Translation = fallbackPNC.Translation
                end
                for field, fieldValue in pairs(value) do
                    fallbackPNC[field] = fieldValue
                end
            end
            return
        end
        if type(previousNewIndex) == "function" then
            return previousNewIndex(table, key, value)
        end
        if type(previousNewIndex) == "table" then
            previousNewIndex[key] = value
        else
            rawset(table, key, value)
        end
    end
    setmetatable(_G, metatable)
    fallbackPNC.Translation = {
        GetKey = function(translationKey, fallback)
            if type(getText) == "function" then
                local ok, translated = pcall(getText, translationKey)
                if ok and type(translated) == "string"
                    and translated ~= ""
                    and translated ~= translationKey
                then
                    return translated
                end
            end
            return fallback or translationKey or ""
        end,
    }
    fallbackPNC.Translation.TrFormat = function(translationKey, fallback, ...)
        local direct
        if type(getText) == "function" then
            local args = { ... }
            local ok, translated = pcall(getText, translationKey,
                args[1], args[2], args[3], args[4])
            if ok and type(translated) == "string"
                and translated ~= "" and translated ~= translationKey
            then
                direct = translated
            end
        end
        local translated = fallbackPNC.Translation.GetKey(
            translationKey, fallback)
        if direct then translated = direct end
        local args = { ... }
        translated = string.gsub(translated, "%%(%d+)", function(index)
            local replacement = args[tonumber(index)]
            return replacement ~= nil and tostring(replacement)
                or "%%" .. index
        end)
        local ok, formatted = pcall(string.format, translated,
            args[1], args[2], args[3], args[4])
        return ok and formatted or translated
    end
    local currentPNC = rawget(_G, "PNC")
    if type(currentPNC) == "table" then
        if currentPNC.Translation then
            fallbackPNC.Translation = currentPNC.Translation
        else
            currentPNC.Translation = fallbackPNC.Translation
        end
        for field, fieldValue in pairs(currentPNC) do
            fallbackPNC[field] = fieldValue
        end
        rawset(_G, "PNC", nil)
    end
end

local function cleanRelative(path)
    path = tostring(path or "")
    assert(string.sub(path, 1, 1) ~= "/", "test path must be relative")
    assert(not string.find(path, "..", 1, true), "test path cannot traverse parents")
    return path
end

function Test.path(mod, layer, relative)
    relative = cleanRelative(relative)
    if mod == "ProjectHoomans" then
        if layer == "mod" then
            return roots.ProjectHoomansMod .. relative
        end
        if layer == "common_mod" then
            return roots.ProjectHoomansCommonMod .. relative
        end
        if layer == "root" then
            return roots.ProjectHoomans .. relative
        end
        if layer == "common" then
            return roots.ProjectHoomansCommon .. relative
        end
        if layer == "common_lua" then
            return roots.ProjectHoomansCommon .. "lua/shared/" .. relative
        end
        if layer == "common_client" then
            return roots.ProjectHoomansCommon .. "lua/client/" .. relative
        end
        return roots.ProjectHoomans .. tostring(layer) .. "/" .. relative
    end
    if mod == "PsychopatzCore" then
        if layer == "mod" then
            return roots.PsychopatzCore .. coreRuntime .. "/" .. relative
        end
        if layer == "common_mod" then
            return roots.PsychopatzCore .. "common/" .. relative
        end
        if layer == "root" then
            return roots.PsychopatzCore .. coreRuntime .. "/media/lua/" .. relative
        end
        if layer == "common" then
            return roots.PsychopatzCore .. "common/media/lua/shared/" .. relative
        end
        if layer == "common_client" then
            return roots.PsychopatzCore .. "common/media/lua/client/" .. relative
        end
        return roots.PsychopatzCore .. coreRuntime .. "/media/lua/"
            .. tostring(layer) .. "/" .. relative
    end
    error("unknown test mod: " .. tostring(mod))
end

local function installModFileShims()
    if type(rawget(_G, "getModFileReader")) ~= "function" then
        rawset(_G, "getModFileReader", function(modID, relPath, _createIfNull)
            if type(relPath) ~= "string" or relPath == "" or string.find(relPath, "..", 1, true) then
                return nil
            end
            local bases = nil
            if modID == "ProjectHoomans" then
                bases = { roots.ProjectHoomansMod, roots.ProjectHoomansCommonMod }
            elseif modID == "PsychopatzCore" then
                bases = {
                    roots.PsychopatzCore .. coreRuntime .. "/",
                    roots.PsychopatzCore .. "common/",
                }
            end
            if not bases then return nil end
            for i = 1, #bases do
                local handle = io.open(bases[i] .. relPath, "r")
                if handle then
                    return {
                        readLine = function()
                            return handle:read("*l")
                        end,
                        close = function()
                            pcall(function() handle:close() end)
                        end,
                    }
                end
            end
            return nil
        end)
    end
    if type(rawget(_G, "listFilesInModDirectory")) ~= "function" then
        rawset(_G, "listFilesInModDirectory", function(modID, relDir)
            if type(relDir) ~= "string" or relDir == "" or string.find(relDir, "..", 1, true) then
                return nil
            end
            local bases = nil
            if modID == "ProjectHoomans" then
                bases = { roots.ProjectHoomansCommonMod, roots.ProjectHoomansMod }
            elseif modID == "PsychopatzCore" then
                bases = {
                    roots.PsychopatzCore .. "common/",
                    roots.PsychopatzCore .. coreRuntime .. "/",
                }
            end
            if not bases then return nil end
            local out = {}
            local seen = {}
            for i = 1, #bases do
                local dirPath = bases[i] .. relDir
                local cmd = 'ls -1 "' .. string.gsub(dirPath, '"', '\\"') .. '" 2>/dev/null'
                local pipe = io.popen(cmd)
                if pipe then
                    for name in pipe:lines() do
                        if name ~= "" and not seen[name] then
                            seen[name] = true
                            out[#out + 1] = name
                        end
                    end
                    pipe:close()
                end
            end
            return out
        end)
    end
end

function Test.addPackagePaths(specifications)
    installTranslationFallback()
    installModFileShims()
    local usingDefaults = specifications == nil
    specifications = specifications or {
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
        { "ProjectHoomans", "client" },
        { "ProjectHoomans", "common_lua" },
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "common_client" },
        { "PsychopatzCore", "shared" },
        { "PsychopatzCore", "server" },
        { "PsychopatzCore", "client" },
    }
    local paths = {}
    for index = 1, #specifications do
        local specification = specifications[index]
        paths[#paths + 1] = Test.path(specification[1], specification[2], "?.lua")
    end
    paths[#paths + 1] = package.path
    package.path = table.concat(paths, ";")
    if usingDefaults then
        defaultPackagePathsAdded = true
    end
    Test.ensureMemoryStorage()
    return package.path
end

function Test.installMemoryStorage(options)
    options = type(options) == "table" and options or {}
    local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
    local MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
    local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
    local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
    local mem = MemoryBackend.new()
    StoreManager.reset()
    WorldAnchor._activeUuid = nil
    WorldAnchor._clientUuid = nil
    Backend.setOverride(mem)
    local worldUuid = tostring(options.worldUuid or "11111111-1111-4111-8111-111111111111")
    StoreManager.mountWorld(worldUuid, { saveName = options.saveName or "test_save" })
    if PNC and PNC.Persistence and PNC.Persistence.NPCShards
        and PNC.Persistence.NPCShards.ResetCache
    then
        PNC.Persistence.NPCShards.ResetCache()
    end
    return mem, StoreManager, Backend
end

function Test.ensureMemoryStorage()
    if rawget(_G, "require") ~= origRequire then return nil end
    local ok, Backend = pcall(origRequire, "PsychopatzCore/Storage/PsychopatzStorageBackend")
    if not ok or type(Backend) ~= "table" then return nil end
    if Backend.isAvailable() then return nil end
    return Test.installMemoryStorage()
end

-- Some client integration tests exercise request/payload logic without a
-- Project Zomboid UI runtime. Keep the UI module boundary loadable while
-- leaving actual widget behavior to the game client.
function Test.stubClientUI()
    local ui = {
        Layout = {
            Pixels = function(_, value) return value end,
        },
        Window = {},
        NewWindow = function() return nil end,
        SetLabelTheme = function() end,
        CreateTextEntry = function() return {} end,
    }
    function ui.Window:derive()
        return {}
    end
    local panel = {}
    panel.__index = panel
    function panel:derive(name)
        local derived = { Type = name }
        derived.__index = derived
        setmetatable(derived, { __index = self })
        return derived
    end
    function panel:new(x, y, width, height)
        local value = {
            x = x, y = y, width = width, height = height,
            children = {},
        }
        setmetatable(value, { __index = self })
        return value
    end
    function panel:initialise() end
    function panel:instantiate() end
    function panel:noBackground() end
    function panel:setWantMouseEvents() end
    function panel:addChild(child)
        self.children[#self.children + 1] = child
    end
    function panel:setX(value) self.x = value end
    function panel:setY(value) self.y = value end
    function panel:setWidth(value) self.width = value end
    function panel:setHeight(value) self.height = value end
    function panel:getWidth() return self.width or 0 end
    function panel:getHeight() return self.height or 0 end
    ISPanel = panel
    local image = panel:derive("ISImage")
    function image:new(x, y, width, height, texture)
        local value = panel.new(self, x, y, width, height)
        value.texture = texture
        return value
    end
    ISImage = image
    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISImage"] = function() return ISImage end
    package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
        local settings = {
            Open = function(_, _, options)
                local values = {}
                for key, value in pairs(options and options.defaults or {}) do
                    values[key] = value
                end
                return {
                    loaded = true,
                    Load = function() end,
                    Get = function(_, key, fallback)
                        return values[key] == nil and fallback or values[key]
                    end,
                    Set = function(_, key, value) values[key] = value end,
                }
            end,
        }
        return settings
    end
    package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.UI = ui
        return ui
    end
    package.preload["ISUI/ISComboBox"] = function() return {} end
    package.preload["ISUI/ISLabel"] = function() return {} end
end

function Test.load(mod, layer, relative)
    if not defaultPackagePathsAdded then
        Test.addPackagePaths()
    end
    if relative == nil then
        return dofile(mod)
    end
    return dofile(Test.path(mod, layer, relative))
end

function Test.read(mod, layer, relative)
    local path = relative == nil and mod or Test.path(mod, layer, relative)
    local handle = assert(io.open(path, "rb"), "cannot open test source: " .. path)
    local source = handle:read("*a")
    handle:close()
    return source
end

function Test.equal(actual, expected, label)
    if actual ~= expected then
        error((label or "equal") .. ": expected=" .. tostring(expected)
            .. " actual=" .. tostring(actual), 2)
    end
end

function Test.truthy(value, label)
    if not value then error((label or "truthy") .. ": expected truthy value", 2) end
    return value
end

function Test.falsy(value, label)
    if value then error((label or "falsy") .. ": expected falsy value", 2) end
end

function Test.near(actual, expected, tolerance, label)
    tolerance = tonumber(tolerance) or 0.000001
    if math.abs((tonumber(actual) or 0) - (tonumber(expected) or 0)) > tolerance then
        error((label or "near") .. ": expected=" .. tostring(expected)
            .. " actual=" .. tostring(actual) .. " tolerance=" .. tostring(tolerance), 2)
    end
end

function Test.contains(value, fragment, label)
    if not string.find(tostring(value or ""), tostring(fragment or ""), 1, true) then
        error((label or "contains") .. ": missing=" .. tostring(fragment), 2)
    end
end

local rawType = rawget(_G, "__pncRawType") or type
local javaTypeShimInstalled = false

local function installJavaObjectTypeShim()
    if javaTypeShimInstalled then return end
    javaTypeShimInstalled = true
    rawset(_G, "__pncRawType", rawType)
    _G.type = function(value)
        if rawType(value) == "table" then
            local mt = getmetatable(value)
            if rawType(mt) == "table" and mt.__pncJavaUserdata == true then
                return "userdata"
            end
        end
        return rawType(value)
    end
end

-- Simulates a Kahlua2 Java userdata object (e.g. IsoPlayer, IsoZombie, BodyPart):
-- type(obj) == "userdata", unknown reads return nil, any field write throws
-- "attempted index of non-table", and pairs(obj) fails like userdata.
function Test.javaObject(methods, label)
    installJavaObjectTypeShim()
    local className = tostring(label or "JavaObject")
    local members = rawType(methods) == "table" and methods or {}
    return setmetatable({}, {
        __pncJavaUserdata = true,
        __index = members,
        __newindex = function(_, key)
            error("attempted index of non-table (" .. className .. "." .. tostring(key) .. ")", 2)
        end,
        __pairs = function()
            error("bad argument #1 to 'pairs' (table expected, got userdata: " .. className .. ")", 2)
        end,
        __tostring = function()
            return className .. ":userdata"
        end,
    })
end

function Test.finish(name)
    if os.getenv("PZ_TEST_VERBOSE") == "1" then
        print(tostring(name or "test") .. ": ok")
    end
    return true
end

Test.runtime = { ProjectHoomans = hoomansRuntime, PsychopatzCore = coreRuntime }
Test.repository = repository

return Test
