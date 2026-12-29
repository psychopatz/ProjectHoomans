-- Data-only NPC trait registry bridged eagerly into PsychopatzCore.ActorTraits.
-- Keeps PNC.NPCTraits as a thin compatibility facade while forwarding both
-- generation groups and definitions to Core's unified ActorTraits authority.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local okCoreTraits, CoreActorTraits = pcall(require, "PsychopatzCore/Actors/PsychopatzActorTraits")
if not okCoreTraits or type(CoreActorTraits) ~= "table" then
    CoreActorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
end
local Validate = require "PNC/Core/Traits/PNC_NPCTraitRegistry_Validate"

PNC = PNC or {}
PNC.NPCTraits = PNC.NPCTraits or {}

local Traits = PNC.NPCTraits

Traits.VERSION = 2
Traits.Definitions = Traits.Definitions or {}
Traits.Ordered = Traits.Ordered or {}
Traits.Aliases = Traits.Aliases or {}
Traits.Revision = tonumber(Traits.Revision) or 0
Traits.GenerationGroups = Traits.GenerationGroups or {}
Traits.GenerationGroupOrder = Traits.GenerationGroupOrder or {}
Traits.GenerationRevision = tonumber(Traits.GenerationRevision) or 0

local copy = Validate.Copy
local normalize = Validate.Normalize
local validFiniteNumber = Validate.ValidFiniteNumber

local function getCoreTraits()
    if CoreActorTraits and type(CoreActorTraits.Register) == "function" then
        return CoreActorTraits
    end
    local ct = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if type(ct) == "table" and type(ct.Register) == "function" then
        CoreActorTraits = ct
        return ct
    end
    return nil
end

function Traits.RegisterGenerationGroup(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then
        return false, "invalid_generation_group"
    end
    local id = normalize(definition.id)
    if not id then return false, "invalid_generation_group_id" end
    local noneWeight = tonumber(definition.noneWeight)
    if not validFiniteNumber(noneWeight) or noneWeight < 0 then
        return false, "invalid_generation_none_weight:" .. id
    end
    local priority = tonumber(definition.priority) or 100
    if not validFiniteNumber(priority) then
        return false, "invalid_generation_priority:" .. id
    end
    local existing = Traits.GenerationGroups[id]
    if existing and options.override ~= true then
        return false, "duplicate_generation_group:" .. id
    end
    local spec = copy(definition)
    spec.id = id
    spec.noneWeight = noneWeight
    spec.priority = priority
    if not existing then
        Traits.GenerationGroupOrder[#Traits.GenerationGroupOrder + 1] = id
    end
    Traits.GenerationGroups[id] = spec
    Traits.GenerationRevision = Traits.GenerationRevision + 1
    local coreTraits = getCoreTraits()
    if coreTraits and type(coreTraits.RegisterGenerationGroup) == "function" then
        coreTraits.RegisterGenerationGroup(spec, { override = options.override == true })
    end
    return true, id
end

local function compareGroups(left, right)
    local lp = tonumber(left.priority) or 100
    local rp = tonumber(right.priority) or 100
    if lp ~= rp then return lp < rp end
    return left.id < right.id
end

function Traits.GetGenerationGroups()
    local output = {}
    local seen = {}
    for index = 1, #Traits.GenerationGroupOrder do
        local id = Traits.GenerationGroupOrder[index]
        local spec = Traits.GenerationGroups[id]
        if spec and not seen[id] then
            output[#output + 1] = copy(spec)
            seen[id] = true
        end
    end
    PC_Util.sort(output, compareGroups)
    return output
end

local CORE_GENERATION_GROUPS = {
    { id = "nerves", noneWeight = 68, priority = 10 },
    { id = "tempo", noneWeight = 65, priority = 20 },
    { id = "constitution", noneWeight = 68, priority = 30 },
    { id = "fatigue", noneWeight = 72, priority = 40 },
    { id = "combat_style", noneWeight = 55, priority = 50 },
    { id = "combat_temperament", noneWeight = 65, priority = 60 },
}

for index = 1, #CORE_GENERATION_GROUPS do
    local specification = CORE_GENERATION_GROUPS[index]
    if not Traits.GenerationGroups[specification.id] then
        Traits.RegisterGenerationGroup(specification)
    else
        local coreTraits = getCoreTraits()
        if coreTraits and type(coreTraits.RegisterGenerationGroup) == "function" then
            coreTraits.RegisterGenerationGroup(specification)
        end
    end
end

local function addAlias(value, id)
    value = normalize(value)
    if value then Traits.Aliases[value] = id end
end

local function addSource(output, source)
    if type(source) ~= "table" then return end
    for key, value in pairs(source) do
        local candidate = (type(key) == "number" and value) or (value == true and key) or nil
        local id = candidate and normalize(candidate) or nil
        id = id and Traits.Aliases[id] or nil
        if id then output[id] = true end
    end
end

local function conflicts(left, right)
    local leftDef = Traits.Definitions[left]
    local rightDef = Traits.Definitions[right]
    if not leftDef or not rightDef then return false end
    local lx = leftDef.excludes
    if type(lx) == "table" then
        for i = 1, #lx do if lx[i] == right then return true end end
    end
    local rx = rightDef.excludes
    if type(rx) == "table" then
        for i = 1, #rx do if rx[i] == left then return true end end
    end
    return false
end

local function shouldReplace(candidate, current)
    local cDef = Traits.Definitions[candidate] or {}
    local curDef = Traits.Definitions[current] or {}
    local cPri = tonumber(cDef.priority) or 0
    local curPri = tonumber(curDef.priority) or 0
    if cPri ~= curPri then return cPri > curPri end
    return candidate < current
end

function Traits.NormalizeID(value)
    local id = normalize(value)
    return id and (Traits.Aliases[id] or (Traits.Definitions[id] and id)) or nil
end

function Traits.Register(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then return false, "invalid_definition" end
    local id = normalize(definition.id)
    if not id then return false, "invalid_id" end
    if type(definition.labelKey) ~= "string" or definition.labelKey == "" then
        return false, "label_key_required:" .. id
    end
    local combatValid, combatReason = Validate.CombatEffects(definition.effects, id)
    if not combatValid then return false, combatReason end
    local genValid, genReason = Validate.Generation(Traits, definition, id)
    if not genValid then return false, genReason end
    local existing = Traits.Definitions[id]
    if existing and options.override ~= true then
        return false, "duplicate_id:" .. id
    end

    local spec = copy(definition)
    spec.id = id
    spec.descriptionKey = type(spec.descriptionKey) == "string" and spec.descriptionKey or spec.labelKey
    spec.source = type(spec.source) == "string" and spec.source or "npc"
    spec.priority = tonumber(spec.priority) or 0
    spec.cost = math.floor(tonumber(definition.cost) or 0)
    spec.effects = type(spec.effects) == "table" and spec.effects or {}
    spec.tags = type(spec.tags) == "table" and spec.tags or {}
    spec.excludes = type(spec.excludes) == "table" and spec.excludes or {}
    spec.generation = type(spec.generation) == "table" and spec.generation or nil
    if spec.generation then
        spec.generation.group = normalize(spec.generation.group)
        spec.generation.weight = tonumber(spec.generation.weight)
    end
    if not existing then Traits.Ordered[#Traits.Ordered + 1] = id end
    Traits.Definitions[id] = spec
    addAlias(id, id)
    if type(spec.aliases) == "table" then
        for i = 1, #spec.aliases do
            local alias = normalize(spec.aliases[i])
            if alias then addAlias(alias, id) end
        end
    end
    Traits.Revision = Traits.Revision + 1

    local coreTraits = getCoreTraits()
    if coreTraits and type(coreTraits.Register) == "function" then
        coreTraits.Register(spec, { override = true })
    end
    return true, id
end

-- Zero-allocation read-only definition lookup for hot internal readers.
function Traits.PeekDefinition(value)
    local id = Traits.NormalizeID(value)
    return id and Traits.Definitions[id] or nil
end

function Traits.GetDefinition(value)
    local def = Traits.PeekDefinition(value)
    return def and copy(def) or nil
end

function Traits.GetDefinitions()
    local output = {}
    for index = 1, #Traits.Ordered do
        output[index] = copy(Traits.Definitions[Traits.Ordered[index]])
    end
    return output
end

local definitionsView
local definitionsViewRevision
local definitionsViewCount
function Traits.GetDefinitionsView()
    if definitionsView == nil
        or definitionsViewRevision ~= Traits.Revision
        or definitionsViewCount ~= #Traits.Ordered
    then
        definitionsView = Traits.GetDefinitions()
        definitionsViewRevision = Traits.Revision
        definitionsViewCount = #Traits.Ordered
    end
    return definitionsView
end

function Traits.NormalizeSet(source)
    local output = {}
    addSource(output, source)
    return output
end

function Traits.ResolveSet(source)
    local selected = Traits.NormalizeSet(source)
    local output = {}
    local conflictsFound = {}
    for index = 1, #Traits.Ordered do
        local candidate = Traits.Ordered[index]
        if selected[candidate] then
            local keepCandidate = true
            for current, _ in pairs(output) do
                if conflicts(candidate, current) then
                    if shouldReplace(candidate, current) then
                        output[current] = nil
                        conflictsFound[#conflictsFound + 1] = { preferred = candidate, discarded = current }
                    else
                        keepCandidate = false
                        conflictsFound[#conflictsFound + 1] = { preferred = current, discarded = candidate }
                        break
                    end
                end
            end
            if keepCandidate then output[candidate] = true end
        end
    end
    return output, conflictsFound
end

function Traits.Fingerprint(source)
    local selected = Traits.ResolveSet(source)
    local ids = {}
    for index = 1, #Traits.Ordered do
        if selected[Traits.Ordered[index]] then
            ids[#ids + 1] = Traits.Ordered[index]
        end
    end
    return table.concat(ids, "|")
end

function Traits.Collect(record)
    local output = {}
    if type(record) ~= "table" then return output end
    addSource(output, record.npcTraits)
    addSource(output, record.dynamicTraits)
    return Traits.ResolveSet(output)
end

function Traits.GetCost(value)
    local def = Traits.PeekDefinition(value)
    return def and math.floor(tonumber(def.cost) or 0) or 0
end

function Traits.HasTrait(record, value)
    if type(record) ~= "table" then return false end
    local id = Traits.NormalizeID(value)
    if not id then return false end
    local selected = Traits.Collect(record)
    return selected[id] == true
end

function Traits.GetActiveTraitIDs(record)
    local selected = Traits.Collect(record)
    local output = {}
    for index = 1, #Traits.Ordered do
        if selected[Traits.Ordered[index]] then
            output[#output + 1] = Traits.Ordered[index]
        end
    end
    return output
end

function Traits.Set(record, source)
    if type(record) ~= "table" then return false, "npc_missing" end
    local selected, conflictsFound = Traits.ResolveSet(source)
    record.npcTraits = selected
    record.npcTraitFingerprint = Traits.Fingerprint(selected)
    if PNC.Registry and PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(record, "npc_traits_changed")
    end
    return true, selected, conflictsFound
end

return Traits
