-- Data-driven work authorization catalog.
--
-- The Work window only renders this registry. Adding a new colony job requires
-- a definition here (or a later Register call), not another UI branch.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.CommandHub = PNC.CommandHub or {}
PNC.CommandHub.WorkRegistry = PNC.CommandHub.WorkRegistry or {}

local Registry = PNC.CommandHub.WorkRegistry
Registry.Definitions = Registry.Definitions or {}
Registry.Ordered = Registry.Ordered or {}

local function _compareSort1(left, right)
    local leftOrder = tonumber(left.order) or 100
    local rightOrder = tonumber(right.order) or 100
    if leftOrder == rightOrder then
        return tostring(left.id) < tostring(right.id)
    end
    return leftOrder < rightOrder
end

local function rebuild()
    local output = {}
    for _, definition in pairs(Registry.Definitions) do
        output[#output + 1] = definition
    end
    PC_Util.sort(output, _compareSort1)
    Registry.Ordered = output
end

function Registry.Register(definition)
    if type(definition) ~= "table" then
        return nil, "invalid_work_definition"
    end
    local id = tostring(definition.id or "")
    if id == "" then return nil, "invalid_work_definition" end
    definition.id = id
    definition.titleKey = definition.titleKey
        or ("UI_PNC_Job_" .. id)
    definition.titleFallback = definition.titleFallback or id
    Registry.Definitions[id] = definition
    rebuild()
    return definition
end

function Registry.Get(id)
    return Registry.Definitions[tostring(id or "")]
end

function Registry.All()
    return Registry.Ordered
end

local defaults = {
    { id = "Constructor", order = 10,
        titleKey = "UI_PNC_Job_Constructor", titleFallback = "CONSTRUCTOR" },
    { id = "Researcher", order = 20,
        titleKey = "UI_PNC_Job_Researcher", titleFallback = "RESEARCHER" },
    { id = "WorkshopWorker", order = 30,
        titleKey = "UI_PNC_Job_WorkshopWorker",
        titleFallback = "WORKSHOP WORKER" },
    { id = "Farmer", order = 40,
        titleKey = "UI_PNC_Job_Farmer", titleFallback = "FARMER" },
    { id = "Fishing", order = 50,
        titleKey = "UI_PNC_Job_Fishing", titleFallback = "FISHING" },
    { id = "Lumber", order = 60,
        titleKey = "UI_PNC_Job_Lumber", titleFallback = "LUMBER" },
    { id = "Provisioner", order = 70,
        titleKey = "UI_PNC_Job_Provisioner", titleFallback = "PROVISIONER" },
    { id = "CorpseHaul", order = 80,
        titleKey = "UI_PNC_Job_CorpseHaul", titleFallback = "CORPSE HAUL" },
    { id = "MedicalCare", order = 90,
        titleKey = "UI_PNC_Job_MedicalCare", titleFallback = "MEDICAL CARE" },
    { id = "Scavenge", order = 100,
        titleKey = "UI_PNC_Job_Scavenge", titleFallback = "SCAVENGE",
        hasSettings = true,
        settingsTooltipKey = "UI_PNC_Scavenge_SettingsTooltip",
        settingsTooltipFallback = "Configure looting filters for this colonist",
        onOpenSettings = function(person)
            local modal = PNC.ScavengeSettingsModal
            if modal and type(modal.Open) == "function" then
                return modal.Open(person)
            end
            return nil
        end },
}

for _, definition in ipairs(defaults) do
    if not Registry.Get(definition.id) then Registry.Register(definition) end
end

-- Keep the client catalog aware of shared jobs added by another subsystem.
-- Such jobs receive a safe fallback label until they provide localized text.
for _, id in ipairs(PNC.WorkDefinitions
    and PNC.WorkDefinitions.COLONY_JOBS or {}) do
    if not Registry.Get(id) then
        Registry.Register({ id = id, titleFallback = tostring(id) })
    end
end

return Registry
