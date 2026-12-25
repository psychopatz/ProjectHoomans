if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.WorkRepository = PNC.WorkRepository or {}

local Repository = PNC.WorkRepository
local Reset = PNC.Storage
    or require "PNC/Core/Persistence/PNC_Storage"
local MAX_TERMINAL_WORK_ORDERS = 32
Repository.SCHEMA_VERSION = 1
Repository.MODDATA_KEY = "PNC_WorkOrders_V1"
Repository.State = Repository.State or {
    schemaVersion = 1, nextId = 1, revision = 0, byId = {},
}
Repository.Revision = tonumber(Repository.Revision)
    or tonumber(Repository.State and Repository.State.revision) or 0
Repository.Loaded = Repository.Loaded == true
Repository.Dirty = Repository.Dirty == true

local function bumpRevision()
    Repository.Revision = (tonumber(Repository.Revision) or 0) + 1
    if type(Repository.State) == "table" then
        Repository.State.revision = Repository.Revision
    end
    return Repository.Revision
end

local function copy(value)
    return PNC.Core and PNC.Core.DeepCopy and PNC.Core.DeepCopy(value) or value
end

local function construction(order)
    return order and (order.operation == "CONSTRUCT"
        or order.operation == "RECONSTRUCT"
        or order.operation == "DECONSTRUCT"
        or order.operation == "BUILD_OBJECT")
end

local function compactConstruction(order)
    if not construction(order) then return order end
    order.runtime = nil
    order.workerId, order.stationId, order.stationTarget = nil, nil, nil
    order.collectionTarget, order.executionMode = nil, nil
    order.facilityReservationId = nil
    order.lastAbstractAt, order.blockedReason = nil, nil
    if order.status ~= "PAUSED" and order.status ~= "CANCELLING"
        and order.status ~= "COMPLETED"
        and order.status ~= "CANCELLED"
        and order.status ~= "WORLD_EFFECT_PENDING"
    then
        order.status = "WAITING_FOR_WORKER"
    end
    local payload = order.payload
    if type(payload) == "table" then
        payload.requirements = nil
        local input = payload.input
        if type(input) == "table" then
            local funded = order.funded == true
                or input.funded == true or input.committed == true
            payload.input = {
                consume = input.consume == true,
                funded = funded,
                committed = funded,
            }
        end
    end
    return order
end

local function recover(order)
    order.revision = math.max(0, math.floor(tonumber(order.revision) or 0))
    order.progress = math.max(0, tonumber(order.progress) or 0)
    order.requiredWork = math.max(1, tonumber(order.requiredWork) or 100)
    order.runtime = nil
    order.reservationId = nil
    order.stationId = nil
    order.stationTarget = nil
    order.executionMode = nil
    order.facilityReservationId = nil
    if construction(order) then
        order.workerId, order.stationId, order.stationTarget = nil, nil, nil
        order.collectionTarget, order.executionMode = nil, nil
        order.facilityReservationId = nil
        order.lastAbstractAt, order.blockedReason = nil, nil
        if order.status ~= "PAUSED" and order.status ~= "CANCELLING"
            and order.status ~= "COMPLETED"
            and order.status ~= "CANCELLED"
            and order.status ~= "WORLD_EFFECT_PENDING"
        then order.status = "WAITING_FOR_WORKER" end
        if order.payload and order.payload.input then
            order.payload.requirements = nil
            order.payload.input = {
                consume = order.payload.input.consume == true,
                funded = order.payload.input.funded == true
                    or order.payload.input.committed == true,
                committed = order.payload.input.committed == true
                    or order.payload.input.funded == true,
            }
        end
    elseif order.status == "CLAIMED" or order.status == "TRAVEL_TO_STOCKPILE"
        or order.status == "TRAVEL_TO_STATION"
        or order.status == "WORKING"
    then
        order.status = "WAITING_FOR_WORKER"
        order.workerId = nil
        order.blockedReason = "RECOVERED_AFTER_LOAD"
    end
    if order.status == "COMPLETED" or order.status == "CANCELLED" then
        order.terminalPersisted = true
    end
    return order
end

function Repository.Import(raw)
    local state = {
        schemaVersion = Repository.SCHEMA_VERSION,
        nextId = 1,
        revision = math.max(tonumber(Repository.Revision) or 0,
            type(raw) == "table" and tonumber(raw.revision) or 0) + 1,
        byId = {},
    }
    if type(raw) == "table"
        and tonumber(raw.schemaVersion) == Repository.SCHEMA_VERSION
    then
        state.nextId = math.max(1, math.floor(tonumber(raw.nextId) or 1))
        for id, order in pairs(raw.byId or {}) do
            if type(order) == "table" and order.transientPullTicket ~= true then
                id = tostring(id)
                order = recover(copy(order))
                order.id = id
                state.byId[id] = order
            end
        end
    end
    Repository.State, Repository.Loaded, Repository.Dirty = state, true, false
    Repository.Revision = state.revision
    return state
end

function Repository.Load(force)
    if Repository.Loaded and force ~= true then return Repository.State end
    local raw = Reset.Read(Repository.MODDATA_KEY)
    local reason = Reset.Check(raw, Repository.SCHEMA_VERSION, nil,
        function(value) return type(value.byId) == "table" end)
    local state = Repository.Import(reason == nil and raw or nil)
    if reason ~= nil and reason ~= "empty_state" then
        Reset.Mark(Repository, raw, Repository.SCHEMA_VERSION, reason, "work")
    else
        Repository.Dirty = false
    end
    return state
end

function Repository.NextId()
    Repository.Load()
    local id = "work:" .. tostring(Repository.State.nextId)
    Repository.State.nextId = Repository.State.nextId + 1
    Repository.Dirty = true
    return id
end
function Repository.Get(id) Repository.Load(); return Repository.State.byId[tostring(id or "")] end
function Repository.Put(order)
    Repository.Load(); Repository.State.byId[order.id] = order
    Repository.Dirty = true
    bumpRevision()
    return order
end
function Repository.Remove(id)
    Repository.Load()
    id = tostring(id or "")
    if not Repository.State.byId[id] then return false end
    Repository.State.byId[id] = nil
    Repository.Dirty = true
    bumpRevision()
    return true
end
function Repository.MarkDirty()
    Repository.Dirty = true
    bumpRevision()
end

local function checkpointConstructionInputs()
    for _, order in pairs(Repository.State.byId or {}) do
        local input = order and order.payload and order.payload.input or nil
        if construction(order) and order.operation ~= "DECONSTRUCT"
            and order.status ~= "COMPLETED"
            and order.status ~= "CANCELLED"
            and type(input) == "table"
            and input.committed ~= true and input.funded ~= true
            and PNC.WorkInputService
            and PNC.WorkInputService.Commit
        then
            local committed = PNC.WorkInputService.Commit(
                order, "construction_save_checkpoint")
        end
    end
end

local function compareStringAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.id) < tostring(b.id)
end

function Repository.Save()
    Repository.Load()
    checkpointConstructionInputs()
    if not Repository.Dirty then return false, "not_dirty" end
    local payload = copy(Repository.State)
    local terminal = {}
    for id, order in pairs(payload.byId) do
        if type(order) == "table" and order.transientPullTicket == true then
            payload.byId[id] = nil
        else
            compactConstruction(order)
            if type(order) == "table"
                and (order.status == "COMPLETED" or order.status == "CANCELLED")
            then
                terminal[#terminal + 1] = {
                    id = id,
                    at = tonumber(order.updatedAt) or tonumber(order.completedAt) or 0,
                }
            end
        end
    end
    if #terminal > MAX_TERMINAL_WORK_ORDERS then
        PC_Util.sort(terminal, compareStringAsc)
        for i = 1, #terminal - MAX_TERMINAL_WORK_ORDERS do
            local dropId = terminal[i].id
            payload.byId[dropId] = nil
            Repository.State.byId[dropId] = nil
        end
    end
    local written = Reset.Write(Repository.MODDATA_KEY, payload)
    if not written then return false, "storage_unavailable" end
    Repository.Dirty = false
    for _, order in pairs(Repository.State.byId) do
        if order.status == "COMPLETED" or order.status == "CANCELLED" then
            order.terminalPersisted = true
        end
    end
    return true, "saved"
end
if Events and Events.OnInitGlobalModData and not Repository.LoadHookRegistered then
    Events.OnInitGlobalModData.Add(function() Repository.Load(true) end)
    Repository.LoadHookRegistered = true
end
return Repository
