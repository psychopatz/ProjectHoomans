if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WorkService = PNC.WorkService or {}
PNC.WorkService.Internal = PNC.WorkService.Internal or {}

local Service = PNC.WorkService
local Internal = Service.Internal
local Repository = PNC.WorkRepository
local Definitions = PNC.WorkDefinitions
local Status = Definitions.STATUS
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local now = Internal.now
local terminal = Internal.terminal
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics
local processOrder = Internal.ProcessOrder

Service.RECONCILE_HANDLER_INTERVAL_MS = tonumber(Service.RECONCILE_HANDLER_INTERVAL_MS) or 4000
local cachedReconcileIds = nil
local cachedReconcileCount = -1

local function compareTerminalDesc(a, b)
    return (tonumber(a.completedAt or a.cancelledAt) or 0)
        > (tonumber(b.completedAt or b.cancelledAt) or 0)
end

local function compareStringAsc(left, right)
    return tostring(left) < tostring(right)
end

local function compareOrderPriority(left, right)
    local a, b = Repository.State.byId[left], Repository.State.byId[right]
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.createdAt < b.createdAt
end

local function pruneTerminalHistory()
    local terminalOrders = {}
    for _, order in pairs(Repository.State.byId) do
        if terminal(order) and order.terminalPersisted == true then
            terminalOrders[#terminalOrders + 1] = order
        end
    end
    PCUtil.sort(terminalOrders, compareTerminalDesc)
    for index = Service.MAX_TERMINAL_HISTORY + 1, #terminalOrders do
        local order = terminalOrders[index]
        local payload = order.payload or {}
        if payload.storageId and PNC.ColonyStorageService
            and PNC.ColonyStorageService.ForgetProductionTransaction
        then
            PNC.ColonyStorageService.ForgetProductionTransaction(
                payload.storageId, order.id)
        end
        Repository.Remove(order.id)
    end
end

local function hasAnyEntry(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

local function hasAnyWorkContext()
    if hasAnyEntry(Repository.State and Repository.State.byId) then
        return true
    end
    local settleRepo = PNC.SettlementRepository
    -- If SettlementRepository is absent (isolated unit test), run normally.
    if not settleRepo then return true end
    if type(settleRepo.State) == "table"
        and (hasAnyEntry(settleRepo.State.bases)
            or hasAnyEntry(settleRepo.State.facilities))
    then
        return true
    end
    local lumber = PNC.LumberService
    if lumber and type(lumber.Data) == "table"
        and type(lumber.Data.zoneOrder) == "table"
        and #lumber.Data.zoneOrder > 0
    then
        return true
    end
    return false
end

local function hasAnyActiveOrder()
    for _, order in pairs(Repository.State and Repository.State.byId or {}) do
        if order and not terminal(order) then
            return true
        end
    end
    return false
end

function Internal.Tick(at)
    at = tonumber(at) or now()
    local forcedReset = (tonumber(Service.NextPassAt) or 0) <= 0
    if at < Service.NextPassAt then return 0 end
    Service.NextPassAt = at + Definitions.BALANCE.schedulerCadenceMs
    Repository.Load()
    if not hasAnyWorkContext() then
        return 0
    end
    local blackboard = PNC.WorkBlackboard
    local activeOrdersPresent = hasAnyActiveOrder()
    local blackboardDirty = blackboard
        and type(blackboard.HasAnyDirty) == "function"
        and blackboard.HasAnyDirty() == true or false
    local nextHandlerAt = tonumber(Service.NextHandlerReconcileAt) or 0
    if not forcedReset and nextHandlerAt <= 0
        and not activeOrdersPresent and not blackboardDirty
    then
        -- Arm the first periodic reconciler deadline when a caller bypassed the
        -- startup forcedReset pass; keeps the immediate idle fast-path O(1)
        -- while still guaranteeing periodic wakeup after RECONCILE_HANDLER_INTERVAL_MS.
        Service.NextHandlerReconcileAt = at + Service.RECONCILE_HANDLER_INTERVAL_MS
        nextHandlerAt = Service.NextHandlerReconcileAt
    end
    local handlerDue = forcedReset or blackboardDirty
        or at >= nextHandlerAt or at < (nextHandlerAt - 60000)
    if blackboard and blackboardDirty then
        blackboard.PumpDirtySlices(1)
    elseif not forcedReset and not activeOrdersPresent and not handlerDue then
        -- O(1) idle fast-path: zero active orders, zero dirty boards, and
        -- periodic reconciler interval has not yet elapsed.
        if ScalingDiagnostics then
            ScalingDiagnostics.Increment("WorkService.IdleSkips")
        end
        return 0
    end
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "WorkService.Tick", at)
        ScalingDiagnostics.Increment("WorkService.PumpCalls")
    end
    local reconciliationTimerName
    local reconciliationTimerStart
    if ScalingDiagnostics then
        reconciliationTimerName, reconciliationTimerStart =
            ScalingDiagnostics.BeginTiming("WorkService.Reconcile", at)
    end
    Service.ReconcileWorkerState()
    local handlerCount = 0
    for _, reconcile in pairs(Service.ReconcileHandlers) do
        if type(reconcile) == "function" then
            handlerCount = handlerCount + 1
        end
    end
    if not cachedReconcileIds or cachedReconcileCount ~= handlerCount then
        cachedReconcileIds = {}
        for id, reconcile in pairs(Service.ReconcileHandlers) do
            if type(reconcile) == "function" then
                cachedReconcileIds[#cachedReconcileIds + 1] = id
            end
        end
        PCUtil.sort(cachedReconcileIds, compareStringAsc)
        cachedReconcileCount = handlerCount
    end
    if handlerDue then
        Service.NextHandlerReconcileAt = at + Service.RECONCILE_HANDLER_INTERVAL_MS
        for index = 1, #cachedReconcileIds do
            local fn = Service.ReconcileHandlers[cachedReconcileIds[index]]
            if type(fn) == "function" then fn(at) end
        end
    end
    if reconciliationTimerName then
        ScalingDiagnostics.EndTiming(
            reconciliationTimerName, reconciliationTimerStart)
    end
    if not activeOrdersPresent and not hasAnyActiveOrder() then
        if timerName then
            ScalingDiagnostics.EndTiming(timerName, timerStart)
        end
        return 0
    end
    local ids = {}
    for id, order in pairs(Repository.State.byId) do
        if not terminal(order) then
            local blockedWait = order.status == Status.BLOCKED
                and tonumber(order.retryAt or order.nextAttemptAt or 0) > at
            if not blockedWait then
                ids[#ids + 1] = id
            end
        end
    end
    PCUtil.sort(ids, compareOrderPriority)
    local processed = math.min(#ids, Definitions.BALANCE.maxOrdersPerPass)
    local orderTimerName
    local orderTimerStart
    if ScalingDiagnostics then
        orderTimerName, orderTimerStart = ScalingDiagnostics.BeginTiming(
            "WorkService.Orders", at)
        ScalingDiagnostics.SetGauge("WorkService.PendingOrders", #ids)
    end
    for index = 1, processed do processOrder(Repository.State.byId[ids[index]], at) end
    if orderTimerName then
        ScalingDiagnostics.EndTiming(orderTimerName, orderTimerStart)
    end
    if ScalingDiagnostics then
        ScalingDiagnostics.Increment("WorkService.OrdersInspected", #ids)
        ScalingDiagnostics.Increment("WorkService.OrdersProcessed", processed)
    end
    if at >= Service.NextPruneAt then
        Service.NextPruneAt = at + 60000
        local pruneTimerName
        local pruneTimerStart
        if ScalingDiagnostics then
            pruneTimerName, pruneTimerStart = ScalingDiagnostics.BeginTiming(
                "WorkService.Prune", at)
        end
        pruneTerminalHistory()
        if pruneTimerName then
            ScalingDiagnostics.EndTiming(pruneTimerName, pruneTimerStart)
        end
    end
    if timerName then ScalingDiagnostics.EndTiming(timerName, timerStart) end
    return processed
end

return Service
