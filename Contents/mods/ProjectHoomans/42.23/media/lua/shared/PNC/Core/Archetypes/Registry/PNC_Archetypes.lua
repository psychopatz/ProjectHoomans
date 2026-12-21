--[[
    PNC Archetype View
    Thin read-only query layer over PsychopatzCore.Actors.Archetypes filtered
    by the "pnc.role" extension namespace. Zero duplicate outfit/skill/loadout
    tables live in ProjectHoomans.
]]

PNC = PNC or {}
PNC.Archetypes = PNC.Archetypes or {}

local Archetypes = PNC.Archetypes
local Core = PNC.Core
local EXT_KEY = "pnc.role"

local function copy(value)
    if Core and type(Core.DeepCopy) == "function" then
        return Core.DeepCopy(value)
    end
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do
        out[k] = copy(v)
    end
    return out
end

local function normalizeID(value)
    if value == nil or value == "" then return nil end
    return string.lower(tostring(value))
end

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortList(list)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(list, _sortAsc)
    else
        table.sort(list, _sortAsc)
    end
    return list
end

local function coreRegistry()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
        if ok then actors = loaded end
    end
    return actors and actors.Archetypes or nil
end

local function projectDefinition(definition)
    if type(definition) ~= "table" then return nil end
    local extension = type(definition.extensions) == "table"
        and type(definition.extensions[EXT_KEY]) == "table"
        and definition.extensions[EXT_KEY] or {}
    local appearance = type(definition.appearance) == "table"
        and definition.appearance or {}
    local inventory = type(definition.inventory) == "table"
        and definition.inventory or {}
    return {
        id = definition.id,
        label = definition.label or definition.id,
        type = extension.type or "survivor",
        tags = copy(definition.tags or {}),
        allowedJobs = copy(extension.allowedJobs or {}),
        defaultForFaction = extension.defaultForFaction,
        appearance = copy(appearance),
        skillBias = copy(definition.skillBias or {}),
        loadout = {
            bagChoices = copy(inventory.bagChoices or {}),
            attached = copy(inventory.attached or {}),
            supplies = copy(inventory.items or {}),
            equipment = copy(inventory.equipment or {}),
        },
        extensions = copy(definition.extensions or {}),
    }
end

function Archetypes.Get(id)
    local registry = coreRegistry()
    if not registry or type(registry.Get) ~= "function" then
        return nil
    end
    local key = normalizeID(id) or "general"
    local definition = registry:Get(key) or registry:Get("general")
    if not definition then return nil end
    return projectDefinition(definition)
end

local function defaultsForFaction(value)
    local registry = coreRegistry()
    local output = {}
    if not registry or type(registry.ListByExtension) ~= "function" then
        return output
    end
    local definitions = registry:ListByExtension(EXT_KEY)
    for i = 1, #definitions do
        local def = definitions[i]
        local ext = type(def.extensions) == "table" and def.extensions[EXT_KEY] or nil
        if type(ext) == "table" and ext.defaultForFaction == value then
            output[#output + 1] = tostring(def.id)
        end
    end
    return sortList(output)
end

function Archetypes.GetColonistDefaults()
    local defaults = defaultsForFaction("colonist")
    if #defaults <= 0 then
        defaults[1] = "general"
    end
    return defaults
end

function Archetypes.GetHostileDefaults()
    local defaults = defaultsForFaction("hostile")
    if #defaults <= 0 then
        defaults[1] = "scavenger"
    end
    return defaults
end

function Archetypes.List()
    local output = {}
    local registry = coreRegistry()
    if not registry or type(registry.ListByExtension) ~= "function" then
        return output
    end
    local definitions = registry:ListByExtension(EXT_KEY)
    for i = 1, #definitions do
        local def = definitions[i]
        output[def.id] = projectDefinition(def)
    end
    return output
end
