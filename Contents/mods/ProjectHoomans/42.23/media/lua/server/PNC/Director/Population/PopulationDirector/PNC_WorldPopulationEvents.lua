-- Public replayable WorldPopulation events for downstream expansions
-- (e.g. DTHoomans faction caravan materialization).
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

PNC = PNC or {}
PNC.WorldPopulation = PNC.WorldPopulation or {}
PNC.WorldPopulation.Events = PNC.WorldPopulation.Events or {}

local EventsNS = PNC.WorldPopulation.Events
local SeedEvent = EventsNS.WorldSeedCommitted or {}
EventsNS.WorldSeedCommitted = SeedEvent

SeedEvent._subscribers = SeedEvent._subscribers or {}
SeedEvent._fired = SeedEvent._fired or {}
SeedEvent._committed = SeedEvent._committed == true
SeedEvent._summary = SeedEvent._summary or nil
SeedEvent._autoSeq = SeedEvent._autoSeq or 0

local _scratch = {}

local function compareSubscriber(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return left.id < right.id
end

local function sortList(list, comp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, comp)
    end
    -- Iterative insertion fallback when Core is absent in isolated unit mocks.
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and comp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

local function invokeSubscriber(entry, summary)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.safeBoundary) == "function" then
        return util.safeBoundary(
            "WorldPopulation.WorldSeedCommitted:" .. entry.id,
            entry.fn,
            summary
        )
    end
    entry.fn(summary)
    return true
end

function SeedEvent.IsCommitted()
    return SeedEvent._committed == true
end

function SeedEvent.GetSummary()
    return SeedEvent._summary
end

function SeedEvent.Subscribe(id, fn, priority)
    if type(id) == "function" then
        priority = fn
        fn = id
        SeedEvent._autoSeq = SeedEvent._autoSeq + 1
        id = "seed_sub_" .. tostring(SeedEvent._autoSeq)
    end
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then
        return false, "invalid_subscriber"
    end
    local entry = {
        id = id,
        fn = fn,
        priority = tonumber(priority) or 100,
    }
    SeedEvent._subscribers[id] = entry
    if SeedEvent._committed and not SeedEvent._fired[id] then
        SeedEvent._fired[id] = true
        invokeSubscriber(entry, SeedEvent._summary)
    end
    return true
end

function SeedEvent.Unsubscribe(id)
    id = tostring(id or "")
    if not SeedEvent._subscribers[id] then return false end
    SeedEvent._subscribers[id] = nil
    SeedEvent._fired[id] = nil
    return true
end

function SeedEvent.Publish(summary)
    if SeedEvent._committed == true then
        return false, "already_committed"
    end
    SeedEvent._committed = true
    SeedEvent._summary = type(summary) == "table" and summary or {}

    local count = 0
    for _, entry in pairs(SeedEvent._subscribers) do
        if entry and not SeedEvent._fired[entry.id] then
            count = count + 1
            _scratch[count] = entry
        end
    end
    for i = #_scratch, count + 1, -1 do
        _scratch[i] = nil
    end
    if count > 1 then
        sortList(_scratch, compareSubscriber)
    end

    local delivered = 0
    for i = 1, count do
        local entry = _scratch[i]
        _scratch[i] = nil
        if entry and not SeedEvent._fired[entry.id] then
            SeedEvent._fired[entry.id] = true
            invokeSubscriber(entry, SeedEvent._summary)
            delivered = delivered + 1
        end
    end
    return true, delivered
end

function SeedEvent.ResetForTests(opts)
    opts = type(opts) == "table" and opts or nil
    SeedEvent._committed = false
    SeedEvent._summary = nil
    for k in pairs(SeedEvent._fired) do
        SeedEvent._fired[k] = nil
    end
    if opts and opts.clearSubscribers == true then
        for k in pairs(SeedEvent._subscribers) do
            SeedEvent._subscribers[k] = nil
        end
    end
    return true
end

local function onSessionReset()
    SeedEvent.ResetForTests()
end

if Events and not SeedEvent._resetHookRegistered then
    SeedEvent._resetHookRegistered = true
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(onSessionReset)
    end
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(onSessionReset)
    end
end

return SeedEvent
