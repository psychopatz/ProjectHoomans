--[[
    PNC Behavior Registry
    Maps selected jobs to self-contained behavior handlers. New behavior types
    can self-register here without expanding the central behavior coordinator.
    Backed by PsychopatzCore's PC_Registry with boundary fault containment for
    third-party expansion handlers.
]]

local okReg, PC_Registry = pcall(require, "PsychopatzCore/Collections/PC_Registry")
if not okReg or type(PC_Registry) ~= "table" then PC_Registry = nil end

PNC = PNC or {}
PNC.BehaviorRegistry = PNC.BehaviorRegistry or {}

local Registry = PNC.BehaviorRegistry

Registry.Handlers = Registry.Handlers or {}

local REG = PC_Registry and PC_Registry.GetOrCreate("ProjectHoomans.Behaviors", {
    onDuplicate = "replace",
    orderBy = "id_asc",
    validate = function(entry)
        if type(entry.tick) ~= "function" then
            return false, "tick_must_be_function"
        end
        return true
    end,
}) or nil
Registry.Registry = REG

function Registry.Register(job, handler, opts)
    job = tostring(job or "")
    local owner = type(opts) == "table" and opts.owner or "ProjectHoomans"
    local fn = type(handler) == "table" and handler.tick or handler
    if job == "" or type(fn) ~= "function" then
        return false
    end
    Registry.Handlers[job] = fn
    if REG then
        REG:Register(job, { id = job, tick = fn, owner = owner }, { owner = owner })
    end
    return true
end

function Registry.Unregister(job)
    job = tostring(job or "")
    if job == "" then return false end
    Registry.Handlers[job] = nil
    if REG then REG:Unregister(job) end
    return true
end

function Registry.Has(job)
    return type(Registry.Handlers[tostring(job or "")]) == "function"
end

function Registry.Tick(record, zombie, job, now)
    local key = tostring(job or "")
    local handler = Registry.Handlers[key]
    if type(handler) ~= "function" then return false end
    local entry = REG and REG:Get(key) or nil
    if entry and entry._owner ~= "ProjectHoomans" then
        local ok, result = REG:CallSafe(key, "tick", record, zombie, job, now)
        return ok and result == true
    end
    return handler(record, zombie, job, now) == true
end

return Registry
