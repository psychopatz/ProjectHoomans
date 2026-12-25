-- Self-registering social event registry for ProjectHoomans and expansions.
-- Backed by PsychopatzCore's PC_Registry while maintaining PNC.SocialEventDefinitions
-- as a live table so all existing readers and tests stay 100% compatible.

local okReg, PC_Registry = pcall(require, "PsychopatzCore/Collections/PC_Registry")
if not okReg or type(PC_Registry) ~= "table" then PC_Registry = nil end

PNC = PNC or {}
PNC.SocialEventDefinitions = PNC.SocialEventDefinitions or {}
PNC.SocialEvents = PNC.SocialEvents or {}

local SocialEvents = PNC.SocialEvents

local function definitionsTable()
    PNC = PNC or {}
    PNC.SocialEventDefinitions = PNC.SocialEventDefinitions or {}
    return PNC.SocialEventDefinitions
end

local function validateEvent(entry)
    if type(entry.targetMemory) ~= "table" or type(entry.targetMemory.type) ~= "string" then
        return false, "targetMemory_type_required"
    end
    return true
end

local REG = PC_Registry and PC_Registry.GetOrCreate("ProjectHoomans.SocialEvents", {
    onDuplicate = "replace",
    orderBy = "id_asc",
    validate = validateEvent,
    indexes = {
        memoryType = "targetMemory.type",
    },
}) or nil

SocialEvents.Registry = REG

local function syncSocialPolicy(id, definition)
    local socialPolicyRegistry = PNC and PNC.SocialPolicy and PNC.SocialPolicy.Registry
    if not socialPolicyRegistry and type(require) == "function" then
        local ok, loaded = pcall(require, "PNC/SocialPolicy/Registry")
        if ok and type(loaded) == "table" then
            socialPolicyRegistry = loaded
        end
    end
    if type(socialPolicyRegistry) ~= "table" or type(socialPolicyRegistry.Resolve) ~= "function" then
        return
    end
    local compiled = socialPolicyRegistry.Resolve(id)
    if type(compiled) ~= "table" or type(definition.targetMemory) ~= "table" then
        return
    end
    definition.targetMemory.retentionClass = compiled.retentionClass
    if compiled.salience ~= nil then
        definition.targetMemory.salience = compiled.salience
    end
    if compiled.decayPerDay ~= nil then
        definition.targetMemory.decayPerDay = compiled.decayPerDay
    end
    if compiled.permanent ~= nil then
        definition.targetMemory.permanent = compiled.permanent == true
    end
    if compiled.shareable ~= nil then
        definition.targetMemory.shareable = compiled.shareable == true
    end
    if compiled.consolidationFamily ~= nil then
        definition.targetMemory.consolidationFamily = compiled.consolidationFamily
    end
    if compiled.cooldownHours ~= nil and compiled.cooldownHours > 0 then
        definition.cooldownHours = compiled.cooldownHours
    end
    if type(compiled.evidence) == "table" and type(definition.semantic) == "table" then
        definition.semantic.retentionSalience = compiled.salience or definition.semantic.retentionSalience
    end
end

function SocialEvents.Register(id, definition, opts)
    local key = tostring(id or (type(definition) == "table" and definition.id) or "")
    if key == "" or type(definition) ~= "table" then
        return false, "invalid_social_event"
    end
    definition.id = key
    if type(definition.semantic) == "table" and definition.semantic.retain == nil then
        definition.semantic.retain = true
    end
    syncSocialPolicy(key, definition)
    if REG then
        local ok, res = REG:Register(key, definition, opts)
        if not ok then return false, res end
    end
    definitionsTable()[key] = definition
    return true, definition
end

function SocialEvents.Define(pack)
    if type(pack) ~= "table" then return false, 0, 1 end
    local owner = tostring(pack.owner or "ProjectHoomans")
    local map = pack.events or pack.entries
    if type(map) ~= "table" then return false, 0, 1 end
    local count, errs = 0, 0
    for id, def in pairs(map) do
        local ok = SocialEvents.Register(id, def, { owner = owner })
        if ok then count = count + 1 else errs = errs + 1 end
    end
    return errs == 0, count, errs
end

function SocialEvents.Extend(id, patch, opts)
    local key = tostring(id or "")
    local defs = definitionsTable()
    if REG then
        local ok, status = REG:Extend(key, patch, opts)
        if ok and defs[key] then
            syncSocialPolicy(key, defs[key])
        end
        return ok, status
    end
    return false, "registry_unavailable"
end

function SocialEvents.Get(id)
    if id == nil then return nil end
    return definitionsTable()[tostring(id)]
end

function SocialEvents.List()
    if REG then return REG:List() end
    local out = {}
    for _, def in pairs(definitionsTable()) do out[#out + 1] = def end
    return out
end

function SocialEvents.SyncAllPolicies()
    for id, def in pairs(definitionsTable()) do
        syncSocialPolicy(id, def)
    end
end

return SocialEvents
