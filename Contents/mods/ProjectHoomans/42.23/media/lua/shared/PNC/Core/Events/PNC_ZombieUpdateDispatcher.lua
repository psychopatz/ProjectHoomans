-- Single-authority Events.OnZombieUpdate dispatcher for ProjectHoomans.
-- Eliminates Event.java O(K^2) scans and per-listener GameProfiler string
-- allocations by registering one OnZombieUpdate callback and routing via one
-- O(1) managed-body lookup.

PNC = PNC or {}
PNC.ZombieUpdateDispatcher = PNC.ZombieUpdateDispatcher or {}

local Dispatcher = PNC.ZombieUpdateDispatcher
Dispatcher._byId = Dispatcher._byId or {}
Dispatcher._managedOrder = Dispatcher._managedOrder or {}
Dispatcher._ordinaryOrder = Dispatcher._ordinaryOrder or {}
Dispatcher._allOrder = Dispatcher._allOrder or {}
Dispatcher._managedBodyByRef = Dispatcher._managedBodyByRef or setmetatable({}, { __mode = "k" })
Dispatcher._dirty = Dispatcher._dirty == true
Dispatcher._attached = Dispatcher._attached == true
Dispatcher._attachedEvent = Dispatcher._attachedEvent or nil

local function compareEntries(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return left.id < right.id
end

local function sortList(list)
    local count = #list
    if count <= 1 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, compareEntries)
    end
    for i = 2, count do
        local current = list[i]
        local j = i - 1
        while j >= 1 and compareEntries(current, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = current
    end
    return list
end

local function clearTrailing(list, count)
    for i = #list, count + 1, -1 do
        list[i] = nil
    end
end

local function rebuildLists()
    local mList = Dispatcher._managedOrder
    local oList = Dispatcher._ordinaryOrder
    local aList = Dispatcher._allOrder
    local mCount, oCount, aCount = 0, 0, 0
    for _, entry in pairs(Dispatcher._byId) do
        if entry and entry.removed ~= true then
            if entry.scope == "managed" then
                mCount = mCount + 1
                mList[mCount] = entry
            elseif entry.scope == "ordinary" then
                oCount = oCount + 1
                oList[oCount] = entry
            else
                aCount = aCount + 1
                aList[aCount] = entry
            end
        end
    end
    clearTrailing(mList, mCount)
    clearTrailing(oList, oCount)
    clearTrailing(aList, aCount)
    sortList(mList)
    sortList(oList)
    sortList(aList)
    Dispatcher._dirty = false
end

function Dispatcher.RegisterManagedBody(zombie)
    if zombie ~= nil then
        Dispatcher._managedBodyByRef[zombie] = true
    end
end

function Dispatcher.UnregisterManagedBody(zombie)
    if zombie ~= nil then
        Dispatcher._managedBodyByRef[zombie] = nil
    end
end

local function isManagedBody(zombie)
    if not zombie then return false end
    local cached = Dispatcher._managedBodyByRef[zombie]
    if cached ~= nil then
        return cached == true
    end
    local sync = PNC.ClientPresenceSync
    if sync and sync.NativePathStateByBody and sync.NativePathStateByBody[zombie] ~= nil then
        Dispatcher._managedBodyByRef[zombie] = true
        return true
    end
    local core = PNC.Core
    if core and type(core.IsManagedNPCBody) == "function" then
        local managed = core.IsManagedNPCBody(zombie) == true
        if managed then
            Dispatcher._managedBodyByRef[zombie] = true
        end
        return managed
    end
    local modData = zombie.getModData and zombie:getModData() or nil
    if modData and (modData.PNC_NPC == true or modData.PNC_Owner == "ProjectHoomans") then
        Dispatcher._managedBodyByRef[zombie] = true
        return true
    end
    return false
end

local function runList(list, zombie)
    local count = #list
    for i = 1, count do
        local entry = list[i]
        if entry and entry.removed ~= true then
            local active = true
            if entry.isActive then
                active = entry.isActive() == true
            end
            if active then
                entry.fn(zombie)
            end
        end
    end
end

function Dispatcher.Dispatch(zombie)
    if not zombie then return end
    if Dispatcher._dirty then rebuildLists() end
    if #Dispatcher._allOrder > 0 then
        runList(Dispatcher._allOrder, zombie)
    end
    if isManagedBody(zombie) then
        if #Dispatcher._managedOrder > 0 then
            runList(Dispatcher._managedOrder, zombie)
        end
    else
        if #Dispatcher._ordinaryOrder > 0 then
            runList(Dispatcher._ordinaryOrder, zombie)
        end
    end
end

local function ensureAttached()
    local ev = Events and Events.OnZombieUpdate or nil
    if not ev or type(ev.Add) ~= "function" then return false end
    if Dispatcher._attached and Dispatcher._attachedEvent == ev then
        return true
    end
    if type(ev.Remove) == "function" then
        ev.Remove(Dispatcher.Dispatch)
    end
    ev.Add(Dispatcher.Dispatch)
    Dispatcher._attached = true
    Dispatcher._attachedEvent = ev
    return true
end

function Dispatcher.Subscribe(id, fn, opts)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    opts = type(opts) == "table" and opts or nil
    local scope = opts and tostring(opts.scope or "all") or "all"
    if scope ~= "managed" and scope ~= "ordinary" then
        scope = "all"
    end
    local priority = (opts and tonumber(opts.priority)) or 100
    local isActive = opts and type(opts.isActive) == "function" and opts.isActive or nil
    local existing = Dispatcher._byId[id]
    if existing then
        existing.fn = fn
        existing.scope = scope
        existing.priority = priority
        existing.isActive = isActive
        existing.removed = false
    else
        Dispatcher._byId[id] = {
            id = id,
            fn = fn,
            scope = scope,
            priority = priority,
            isActive = isActive,
            removed = false,
        }
    end
    Dispatcher._dirty = true
    ensureAttached()
    return true
end

function Dispatcher.Unsubscribe(id)
    id = tostring(id or "")
    local existing = Dispatcher._byId[id]
    if not existing then return false end
    existing.removed = true
    Dispatcher._byId[id] = nil
    Dispatcher._dirty = true
    return true
end

function Dispatcher.Reset()
    Dispatcher._managedBodyByRef = setmetatable({}, { __mode = "k" })
end

if Events and Events.OnResetLua and Events.OnResetLua.Add then
    Events.OnResetLua.Add(Dispatcher.Reset)
end
if Events and Events.OnMainMenuEnter and Events.OnMainMenuEnter.Add then
    Events.OnMainMenuEnter.Add(Dispatcher.Reset)
end

return Dispatcher
