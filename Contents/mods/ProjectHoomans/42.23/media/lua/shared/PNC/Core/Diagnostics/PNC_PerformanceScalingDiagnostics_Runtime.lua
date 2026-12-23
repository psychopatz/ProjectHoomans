-- Runtime metric sampling, bounded summaries, profiler export, and snapshots.
-- This provider is loaded by the diagnostics composition root after its
-- persistent state and timing primitives exist.

PNC = PNC or {}
PNC.PerformanceScalingDiagnostics =
    PNC.PerformanceScalingDiagnostics or {}

local Diagnostics = PNC.PerformanceScalingDiagnostics
local Internal = Diagnostics.Internal or {}
local timingNow = Internal.TimingNow

local function countMap(values)
    local count = 0
    for _, _ in pairs(values or {}) do
        count = count + 1
    end
    return count
end

local function incrementMap(values, key, amount, sizeKey)
    key = tostring(key or "unspecified")
    if values[key] == nil then
        local size = tonumber(Diagnostics.BreakdownSizes[sizeKey]) or 0
        if size >= Diagnostics.MAX_BREAKDOWN_KEYS then
            key = "other"
        else
            Diagnostics.BreakdownSizes[sizeKey] = size + 1
        end
    end
    values[key] = (tonumber(values[key]) or 0) + (tonumber(amount) or 1)
end

local function runtimeNow(fallback)
    if type(timingNow) == "function" then
        return timingNow(fallback)
    end
    return tonumber(fallback) or 0
end

local function timingText(name)
    local state = Diagnostics.Timings[name]
    if not state or (tonumber(state.calls) or 0) <= 0 then
        return "-"
    end
    local calls = tonumber(state.calls) or 1
    return string.format("%.2f/%.2f/%.2f/%d",
        tonumber(state.lastMs) or 0,
        (tonumber(state.totalMs) or 0) / calls,
        tonumber(state.maxMs) or 0,
        calls)
end

local function boundedIDs(values, limit)
    local output = {}
    local seen = {}
    limit = tonumber(limit) or 8
    for _, value in ipairs(values or {}) do
        local id = tostring(value or "")
        if id ~= "" and not seen[id] and #output < limit then
            seen[id] = true
            output[#output + 1] = id
        end
    end
    return table.concat(output, ",")
end

function Diagnostics.LogRuntimeSummary(now)
    if Diagnostics.Enabled ~= true or Diagnostics.RuntimeLogEnabled ~= true then
        return false
    end
    now = runtimeNow(now)
    if now < Diagnostics.NextRuntimeLogAt then return false end
    Diagnostics.NextRuntimeLogAt = now + Diagnostics.RuntimeLogIntervalMs
    Diagnostics.RefreshGauges()

    local activeNPCs = {}
    local leases = PNC.TaskLeaseService
    for _, leaseID in ipairs(leases and leases.Active or {}) do
        local lease = leases.Get and leases.Get(leaseID) or nil
        if lease then activeNPCs[#activeNPCs + 1] = lease.npcId end
    end
    local provisionNPCs = {}
    for _, entry in ipairs(PNC.ProvisionScheduler
        and PNC.ProvisionScheduler.Queue or {}) do
        provisionNPCs[#provisionNPCs + 1] = entry.npcID
    end

    local fields = {
        "runtime_diag",
        "live=" .. tostring(Diagnostics.Gauges["Scheduler.LiveRecords"] or 0),
        "zombies=" .. tostring(Diagnostics.Gauges["ZombieAggro.LoadedZombieCount"] or 0),
        "leases=" .. tostring(Diagnostics.Gauges["Tasking.ActiveLeases"] or 0),
        "inbox=" .. tostring(Diagnostics.Gauges["Tasking.EventInboxSize"] or 0),
        "work=" .. tostring(Diagnostics.Gauges["Tasking.WorkOrderCount"] or 0),
        "provisionQueue=" .. tostring(Diagnostics.Gauges["Provision.QueueSize"] or 0),
        "leaseNPCs=" .. boundedIDs(activeNPCs),
        "provisionNPCs=" .. boundedIDs(provisionNPCs),
        "pathPumps=" .. tostring(
            Diagnostics.Counters["Pathing.PathPumps"] or 0
        ),
        "duplicatePathPumps=" .. tostring(
            Diagnostics.Counters["Pathing.DuplicatePumpSameFrame"] or 0
        ),
        "nativeFallbacks=" .. tostring(
            Diagnostics.Counters["Pathing.NativeFallbacks"] or 0
        ),
        "server=" .. timingText("Server.Update"),
        "prepare=" .. timingText("Server.Prepare"),
        "finish=" .. timingText("Server.Finish"),
        "record=" .. timingText("Server.ProcessRecord"),
        "tasking=" .. timingText("Tasking.Pump"),
        "domains=" .. table.concat({
            "work:" .. timingText("Tasking.Domain.work"),
            "NeedFacility:" .. timingText("Tasking.Domain.NeedFacility"),
            "farming:" .. timingText("Tasking.Domain.farming"),
            "fishing:" .. timingText("Tasking.Domain.fishing"),
            "lumber:" .. timingText("Tasking.Domain.lumber"),
            "scavenge:" .. timingText("Tasking.Domain.scavenge"),
        }, ","),
        "workTick=" .. timingText("WorkService.Tick"),
        "needs=" .. timingText("Needs.Pump"),
        "provisionAudit=" .. timingText("Provision.Audit"),
        "provisionProcess=" .. timingText("Provision.Process"),
        "census=" .. timingText("WorldCensus.Refresh"),
        "spatial=" .. timingText("Spatial.Rebuild"),
        "corpse=" .. timingText("CorpseHaul.Pump"),
    }
    local top1Name, top1Max = nil, 0
    local top2Name, top2Max = nil, 0
    local top3Name, top3Max = nil, 0
    for stageName, st in pairs(Diagnostics.Timings or {}) do
        if stageName ~= "Server.Update"
            and stageName ~= "Server.Prepare"
            and stageName ~= "Server.Finish"
            and stageName ~= "Server.ProcessRecord"
        then
            local m = tonumber(st and st.maxMs) or 0
            if m > top1Max then
                top3Name, top3Max = top2Name, top2Max
                top2Name, top2Max = top1Name, top1Max
                top1Name, top1Max = stageName, m
            elseif m > top2Max then
                top3Name, top3Max = top2Name, top2Max
                top2Name, top2Max = stageName, m
            elseif m > top3Max then
                top3Name, top3Max = stageName, m
            end
        end
    end
    if top1Name then
        local topStr = top1Name .. ":" .. string.format("%.0fms", top1Max)
        if top2Name then
            topStr = topStr .. "," .. top2Name .. ":" .. string.format("%.0fms", top2Max)
            if top3Name then
                topStr = topStr .. "," .. top3Name .. ":" .. string.format("%.0fms", top3Max)
            end
        end
        fields[#fields + 1] = "topStages=" .. topStr
    end
    local message = table.concat(fields, " ")
    if PNC.Core and PNC.Core.LogInfo then
        PNC.Core.LogInfo(message)
    else
        print("[PNC][INFO] " .. message)
    end
    return true
end

function Diagnostics.BeginFrame()
    if Diagnostics.Enabled ~= true then return Diagnostics.Frame end
    Diagnostics.Frame = Diagnostics.Frame + 1
    if type(Internal.ResetTickSpike) == "function" then
        Internal.ResetTickSpike()
    end
    return Diagnostics.Frame
end

local function routeDiagnostics(record)
    local runtime = record and record.runtime or nil
    if not runtime then return nil end
    return runtime.pathing or runtime
end

function Diagnostics.RecordPathPump(record, caller)
    if Diagnostics.Enabled ~= true then return end
    Diagnostics.Increment("Pathing.PathPumps")
    incrementMap(
        Diagnostics.Breakdowns.pathPumpsByCaller,
        caller,
        1,
        "pathPumpsByCaller"
    )
    local state = routeDiagnostics(record)
    if state then
        local callerStr = tostring(caller or "")
        local isNativeLane = callerStr == "zombie_update"
            or callerStr == "zombie_update_path_service"
            or callerStr == "engine_passage_handoff"
        local field = isNativeLane
            and "diagnosticLastNativePumpFrame"
            or "diagnosticLastIntentPumpFrame"
        if state[field] == Diagnostics.Frame then
            Diagnostics.Increment("Pathing.DuplicatePumpSameFrame")
        end
        state[field] = Diagnostics.Frame
    end
end

function Diagnostics.RecordLogicalAdvance(record, caller)
    if Diagnostics.Enabled ~= true then return end
    Diagnostics.Increment("Pathing.LogicalAdvances")
    incrementMap(
        Diagnostics.Breakdowns.logicalAdvancesByCaller,
        caller,
        1,
        "logicalAdvancesByCaller"
    )
    local state = routeDiagnostics(record)
    if state then
        if state.diagnosticLastLogicalAdvanceFrame == Diagnostics.Frame then
            Diagnostics.Increment(
                "Pathing.DuplicateLogicalAdvanceSameFrame"
            )
        end
        state.diagnosticLastLogicalAdvanceFrame = Diagnostics.Frame
    end
end

function Diagnostics.RecordDirtyMark(reason)
    if Diagnostics.Enabled ~= true then return end
    Diagnostics.Increment("NPCDecisions.DirtyMarks")
    incrementMap(
        Diagnostics.Breakdowns.dirtyMarksByReason,
        reason,
        1,
        "dirtyMarksByReason"
    )
end

function Diagnostics.RefreshGauges()
    if Diagnostics.Enabled ~= true then return false end
    local registry = PNC.Registry
    local scheduler = PNC.Scheduler
    local aggro = PNC.ZombieAggro and PNC.ZombieAggro.ActiveSet or nil
    local tasking = PNC.Tasking
    local work = PNC.WorkRepository
    local activeRoutes = 0
    local workOrders = 0
    local claimedOrders = 0
    local blockedOrders = 0

    for _, record in pairs(registry and registry.Data or {}) do
        local lane = record and record.runtime
            and record.runtime.pathing or nil
        if lane and (lane.phase == "requested" or lane.phase == "active") then
            activeRoutes = activeRoutes + 1
        end
    end
    Diagnostics.SetGauge("Pathing.ActiveRoutes", activeRoutes)

    Diagnostics.SetGauge(
        "ZombieAggro.LoadedZombieCount",
        #(PNC.WorldCensus and PNC.WorldCensus.OrdinaryZombies or {})
    )
    Diagnostics.SetGauge(
        "ZombieAggro.ActiveCount",
        aggro and countMap(aggro.byID) or 0
    )
    Diagnostics.SetGauge(
        "ZombieAggro.QueuePhysicalSize",
        aggro and #aggro.order or 0
    )
    Diagnostics.SetGauge(
        "ZombieAggro.QueueLiveSize",
        aggro and countMap(aggro.byID) or 0
    )
    Diagnostics.SetGauge(
        "ZombieAggro.QueueHoles",
        aggro and (tonumber(aggro.holes) or 0) or 0
    )

    Diagnostics.SetGauge(
        "Scheduler.LiveRecords",
        countMap(scheduler and scheduler.SlotByID)
    )
    Diagnostics.SetGauge(
        "Scheduler.PhysicalEntries",
        scheduler and (tonumber(scheduler.PhysicalEntries) or 0) or 0
    )
    local schedulerLive = Diagnostics.Gauges["Scheduler.LiveRecords"] or 0
    local schedulerPhysical =
        Diagnostics.Gauges["Scheduler.PhysicalEntries"] or 0
    Diagnostics.SetGauge(
        "Scheduler.PhysicalToLiveRatio",
        schedulerLive > 0 and schedulerPhysical / schedulerLive
            or (schedulerPhysical > 0 and schedulerPhysical or 0)
    )
    Diagnostics.SetGauge(
        "Scheduler.DueBacklog",
        scheduler and (tonumber(scheduler.DueBacklog) or 0) or 0
    )
    Diagnostics.SetGauge(
        "Scheduler.OldestOverdueMs",
        scheduler and (tonumber(scheduler.OldestOverdueMs) or 0) or 0
    )

    Diagnostics.SetGauge(
        "Tasking.DirtyQueueSize",
        tasking and tasking.Dirty and #tasking.Dirty.queue or 0
    )
    Diagnostics.SetGauge(
        "Tasking.DirtyQueueLiveSize",
        tasking and tasking.Dirty and countMap(tasking.Dirty.byNPC) or 0
    )
    local leases = PNC.TaskLeaseService
    Diagnostics.SetGauge(
        "Tasking.ActiveLeases",
        leases and #leases.Active or 0
    )
    Diagnostics.SetGauge(
        "Tasking.EventInboxSize",
        tasking and tasking.Inbox and tasking.Inbox.Count
            and tasking.Inbox.Count() or 0
    )

    local provision = PNC.ProvisionScheduler
    Diagnostics.SetGauge(
        "Provision.QueueSize",
        provision and #provision.Queue or 0
    )
    Diagnostics.SetGauge(
        "Provision.QueuedLiveSize",
        provision and countMap(provision.Queued) or 0
    )

    for _, order in pairs(
        work and work.State and work.State.byId or {}
    ) do
        workOrders = workOrders + 1
        if order and order.workerId ~= nil then
            claimedOrders = claimedOrders + 1
        end
        if order and order.status == "BLOCKED" then
            blockedOrders = blockedOrders + 1
        end
    end
    Diagnostics.SetGauge("Tasking.WorkOrderCount", workOrders)
    Diagnostics.SetGauge("Tasking.ClaimedOrders", claimedOrders)
    Diagnostics.SetGauge("Tasking.BlockedOrders", blockedOrders)
end

local function metricPart(value)
    value = string.gsub(tostring(value or "unspecified"), "[^%w]+", "_")
    if #value > 48 then value = string.sub(value, 1, 48) end
    return value ~= "" and value or "unspecified"
end

local function exportCounter(api, name, value)
    local metric = "ProjectHoomans.Scaling." .. name
    local previous = Diagnostics.LastExported[name]
    api.SetGauge(metric .. ".Total", value)
    api.RecordRate(
        metric .. ".Rate",
        previous == nil and 0 or math.max(0, value - previous)
    )
    Diagnostics.LastExported[name] = value
end

function Diagnostics.Export(api)
    if Diagnostics.Enabled ~= true
        or not api or not api.SetGauge or not api.RecordRate
    then
        return false
    end
    Diagnostics.RefreshGauges()
    for name, value in pairs(Diagnostics.Counters) do
        exportCounter(api, name, tonumber(value) or 0)
    end
    for name, value in pairs(Diagnostics.Gauges) do
        api.SetGauge("ProjectHoomans.Scaling." .. name, value)
    end
    for name, state in pairs(Diagnostics.Timings) do
        local prefix = "ProjectHoomans.Scaling.Timing." .. name
        local calls = tonumber(state.calls) or 0
        api.SetGauge(prefix .. ".LastMs", tonumber(state.lastMs) or 0)
        api.SetGauge(prefix .. ".AverageMs",
            calls > 0 and (tonumber(state.totalMs) or 0) / calls or 0)
        api.SetGauge(prefix .. ".MaxMs", tonumber(state.maxMs) or 0)
        api.SetGauge(prefix .. ".Samples", calls)
        api.SetGauge(prefix .. ".SlowSamples", tonumber(state.slowCalls) or 0)
    end
    for breakdown, values in pairs(Diagnostics.Breakdowns) do
        for key, value in pairs(values) do
            exportCounter(
                api,
                "Breakdown." .. metricPart(breakdown)
                    .. "." .. metricPart(key),
                tonumber(value) or 0
            )
        end
    end
    return true
end

local function copyMap(values)
    local output = {}
    for key, value in pairs(values or {}) do output[key] = value end
    return output
end

function Diagnostics.Snapshot()
    if Diagnostics.Enabled ~= true then
        return {
            disabled = true,
            frame = Diagnostics.Frame,
            counters = {}, gauges = {}, breakdowns = {}, timings = {},
        }
    end
    Diagnostics.RefreshGauges()
    local breakdowns = {}
    local timings = {}
    for name, values in pairs(Diagnostics.Breakdowns) do
        breakdowns[name] = copyMap(values)
    end
    for name, state in pairs(Diagnostics.Timings) do
        timings[name] = copyMap(state)
    end
    return {
        frame = Diagnostics.Frame,
        counters = copyMap(Diagnostics.Counters),
        gauges = copyMap(Diagnostics.Gauges),
        breakdowns = breakdowns,
        timings = timings,
    }
end

return Diagnostics
