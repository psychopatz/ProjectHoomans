-- Stable tasking service entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Tasking/PNC_TaskPriority"
require "PNC/Tasking/PNC_TaskIntent"
require "PNC/Tasking/PNC_TaskLeaseService"
require "PNC/Tasking/PNC_NPCContext"

PNC = PNC or {}
PNC.Tasking = PNC.Tasking or {}

local Tasking = PNC.Tasking
Tasking.Commands = Tasking.Commands or {}
Tasking.Queries = Tasking.Queries or {}
Tasking.Events = Tasking.Events or {}
Tasking.Inbox = Tasking.Inbox or {}
Tasking.Providers = Tasking.Providers or {}
Tasking.Executors = Tasking.Executors or {}
Tasking.Internal = Tasking.Internal or {}
Tasking.Dirty = Tasking.Dirty or { queue = {}, byNPC = {} }
Tasking.Dirty.queue = Tasking.Dirty.queue or {}
Tasking.Dirty.byNPC = Tasking.Dirty.byNPC or {}
Tasking.Dirty.head = Tasking.Dirty.head or 1
Tasking.Dirty.tail = Tasking.Dirty.tail or #Tasking.Dirty.queue
Tasking.Dirty.pendingCount = Tasking.Dirty.pendingCount or 0
Tasking.Diagnostics = Tasking.Diagnostics or { byNPC = {}, counters = {
    reevaluations = 0, candidates = 0, preemptions = 0,
    facilityLookups = 0, executorTicks = 0 } }
Tasking.Diagnostics.byNPC = Tasking.Diagnostics.byNPC or {}
Tasking.Diagnostics.counters = Tasking.Diagnostics.counters or {}
Tasking.Diagnostics.recentFailures = Tasking.Diagnostics.recentFailures or {}
Tasking.Diagnostics.recentEvents = Tasking.Diagnostics.recentEvents or {}
Tasking.Diagnostics.counters.callbackFailures =
    Tasking.Diagnostics.counters.callbackFailures or 0
Tasking.Diagnostics.counters.executorFailures =
    Tasking.Diagnostics.counters.executorFailures or 0
Tasking.Diagnostics.counters.eventEmits =
    Tasking.Diagnostics.counters.eventEmits or 0
Tasking.Diagnostics.counters.eventCoalesces =
    Tasking.Diagnostics.counters.eventCoalesces or 0
Tasking.Diagnostics.counters.eventProcesses =
    Tasking.Diagnostics.counters.eventProcesses or 0
Tasking.Diagnostics.counters.eventRetries =
    Tasking.Diagnostics.counters.eventRetries or 0
Tasking.Diagnostics.counters.leaseTransitionFailures =
    Tasking.Diagnostics.counters.leaseTransitionFailures or 0
Tasking.Diagnostics.counters.candidateTruncations =
    Tasking.Diagnostics.counters.candidateTruncations or 0
Tasking.Diagnostics.counters.stallRecoveries =
    Tasking.Diagnostics.counters.stallRecoveries or 0
Tasking.Diagnostics.counters.stallRecoveryFailures =
    Tasking.Diagnostics.counters.stallRecoveryFailures or 0
Tasking.Diagnostics.counters.stallQuarantines =
    Tasking.Diagnostics.counters.stallQuarantines or 0
Tasking.Diagnostics.counters.executorRecoveries =
    Tasking.Diagnostics.counters.executorRecoveries or 0
Tasking.Diagnostics.counters.executorRecoveryFailures =
    Tasking.Diagnostics.counters.executorRecoveryFailures or 0
Tasking.Diagnostics.counters.executorQuarantines =
    Tasking.Diagnostics.counters.executorQuarantines or 0
Tasking.MAX_REEVALUATIONS_PER_PUMP = 8
Tasking.MAX_EXECUTOR_TICKS_PER_PUMP = 16
Tasking.MAX_CANDIDATES_PER_PROVIDER = 64
Tasking.PUMP_INTERVAL_MS = 250
-- Tasking work is resumable through the inbox and executor cursor. Keep each
-- pump bounded so a backlog cannot monopolize a single server frame.
Tasking.TIME_BUDGET_MS = 2
Tasking.NextPumpAt = Tasking.NextPumpAt or 0
Tasking.ExecutorCursor = Tasking.ExecutorCursor or 0
Tasking.ORPHAN_RECONCILE_INTERVAL_MS = 5000
Tasking.NextOrphanReconcileAt = Tasking.NextOrphanReconcileAt or 0

require "PNC/Tasking/Tasking/PNC_Tasking_Core"
require "PNC/Tasking/PNC_Tasking_Claims"
require "PNC/Tasking/Tasking/PNC_Tasking_EventInbox"
require "PNC/Tasking/Tasking/PNC_Tasking_Assignment"
require "PNC/Tasking/Tasking/PNC_Tasking_Evaluation"
require "PNC/Tasking/Tasking/PNC_Tasking_Lifecycle"
require "PNC/Tasking/Tasking/PNC_Tasking_Recovery"
-- Public coordination commands are bound before foreign executors capture them.
Tasking.Commands.ApplyMovementRecovery = Tasking.Internal.ApplyMovementRecovery
-- Optional integration hook: preserve absence when no owner supplies it.
Tasking.Commands.MarkChoreographyResumed = Tasking.Internal.MarkChoreographyResumed
require "PNC/Tasking/Tasking/PNC_Tasking_Pump"
require "PNC/Tasking/Tasking/PNC_Tasking_Queries"

if not Tasking.TickHookRegistered then
    local TickRegistry = PNC.Server and PNC.Server.TickRegistry
        or require "PNC/Server/Server/PNC_Server_TickRegistry"
    if TickRegistry and type(TickRegistry.Register) == "function" then
        TickRegistry.Register("tasking", {
            phase = "prepare",
            priority = 20,
            pump = function() Tasking.Commands.Pump() end,
        })
        Tasking.TickHookRegistered = true
    else
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
                or (ok and type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe("pnc.server.tasking", function() Tasking.Commands.Pump() end, { priority = 115 })
            Tasking.TickHookRegistered = true
        end
    end
end

require "PNC/Tasking/PNC_TaskExecutors"
require "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"

return Tasking
