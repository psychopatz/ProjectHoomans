-- Server-authoritative corpse hauling. Live workers use the physical carry
-- path; abstract workers commit a durable world transfer when work completes.
--
-- Corpses are deliberately not put into ColonyStorageRepository: a corpse is
-- an engine world object. Discovery is read-only; only a selected corpse gets
-- a short-lived reservation token, so the handoff remains valid in multiplayer.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CorpseHaulService = PNC.CorpseHaulService or {}
PNC.CorpseHaulService.Internal = PNC.CorpseHaulService.Internal or {}

local Service = PNC.CorpseHaulService
local Internal = Service.Internal
local Core = PNC.Core
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics

Service.SCAN_INTERVAL_MS = 2000
Service.INTERACTION_TIMEOUT_MS = 10000
Service.CORPSE_COUNT_CACHE_MS = 2000
Service.MAX_SCAN_TILES_PER_SLICE = 512
-- Manual requests and live execution failures are intentionally diagnostic,
-- but repeated executor ticks must not flood console.txt.
Service.CORPSE_HAUL_DIAGNOSTIC_INTERVAL_MS = tonumber(
    Service.CORPSE_HAUL_DIAGNOSTIC_INTERVAL_MS) or 2000
Service.CORPSE_HAUL_WORLD_WAIT_DIAGNOSTIC_INTERVAL_MS = tonumber(
    Service.CORPSE_HAUL_WORLD_WAIT_DIAGNOSTIC_INTERVAL_MS) or 30000
Service.MAX_PENDING_CORPSE_ORDERS_PER_BASE = 4
-- Visible carry is simulated with the real IsoDeadBody object. Keep the
-- cadence deliberately coarse: movement remains owned by PathService while
-- this presentation layer only follows the worker's position.
Service.CORPSE_CARRY_ENABLED = Service.CORPSE_CARRY_ENABLED ~= false
Service.CORPSE_CARRY_OFFSET = tonumber(Service.CORPSE_CARRY_OFFSET) or 0.55
-- A carried corpse can be committed from the worker's interaction envelope.
-- Requiring the worker to stand on the exact destination tile makes a fence
-- or furniture edge turn a valid carry into a permanent CARRYING order.
Service.CORPSE_CARRY_DROP_DISTANCE = tonumber(
    Service.CORPSE_CARRY_DROP_DISTANCE) or 1.75
Service.CORPSE_CARRY_UPDATE_MS = tonumber(Service.CORPSE_CARRY_UPDATE_MS) or 100
Service.CORPSE_CARRY_PERSIST_MS = tonumber(Service.CORPSE_CARRY_PERSIST_MS) or 500
Service.CORPSE_CARRY_RECOVERY_TIMEOUT_MS = tonumber(
    Service.CORPSE_CARRY_RECOVERY_TIMEOUT_MS) or 15000
-- A world handoff can briefly leave a corpse outside its source square while
-- the engine updates membership. Reconciliation waits this long before
-- retiring an order that has no recoverable corpse identity.
Service.CORPSE_HAUL_RECONCILE_GRACE_MS = tonumber(
    Service.CORPSE_HAUL_RECONCILE_GRACE_MS) or 10000
Service.CORPSE_HAUL_RECONCILE_INTERVAL_MS = tonumber(
    Service.CORPSE_HAUL_RECONCILE_INTERVAL_MS) or 2000
Service.Runtime = Service.Runtime or {
    byTask = {}, byToken = {}, byDrop = {}, countsByBase = {},
    destinationStatsByBase = {},
    scanCacheByBase = {}, scanCursorByBase = {}, scanPartialByBase = {},
    nextScanAt = 0, nextReconcileAt = 0,
}
Service.Runtime.byTask = Service.Runtime.byTask or {}
Service.Runtime.byToken = Service.Runtime.byToken or {}
Service.Runtime.byDrop = Service.Runtime.byDrop or {}
Service.Runtime.countsByBase = Service.Runtime.countsByBase or {}
Service.Runtime.scanCacheByBase = Service.Runtime.scanCacheByBase or {}
Service.Runtime.scanCursorByBase = Service.Runtime.scanCursorByBase or {}
Service.Runtime.scanPartialByBase = Service.Runtime.scanPartialByBase or {}
Service.Runtime.destinationStatsByBase =
    Service.Runtime.destinationStatsByBase or {}
Service.Runtime.nextReconcileAt = Service.Runtime.nextReconcileAt or 0
Service.MAX_CONFIGURED_REGION_TILES = 100000

require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Configuration"
-- [inlined from PNC_CorpseHaulService_World.lua]
PNC = PNC or {}
PNC.CorpseHaulService = PNC.CorpseHaulService or {}
PNC.CorpseHaulService.Internal = PNC.CorpseHaulService.Internal or {}


require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_World_Helpers"
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_World_Corpses"
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_World_Destinations"
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Carry"
if not PNC.WorldEffectService then
    require "PNC/Production/WorldEffects/PNC_WorldEffectService"
end
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_WorkAdapter"
-- [inlined from PNC_CorpseHaulService_Reconciliation.lua]
-- Corpse haul reconciliation composition root.
--
-- Candidate discovery loads before active-order recovery so every durable
-- reconciliation handoff crosses an explicit Service.Internal boundary.

require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Reconciliation_Candidates"
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Reconciliation_Active"
require "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Dispatch"

Internal.bindWorkService()

local function hasAnyEntry(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

function Service.Pump(now)
    now = tonumber(now) or Core.Now()
    if now < (tonumber(Service.Runtime.nextScanAt) or 0) then return end
    Service.Runtime.nextScanAt = now + Service.SCAN_INTERVAL_MS
    local settleRepo = PNC.SettlementRepository
    if settleRepo and type(settleRepo.State) == "table"
        and not hasAnyEntry(settleRepo.State.bases)
        and not hasAnyEntry(Service.Runtime.byTask)
    then
        return
    end
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "CorpseHaul.Pump", now)
        ScalingDiagnostics.Increment("CorpseHaul.PumpCalls")
    end
    if Internal.reconcileActiveOrders then
        Internal.reconcileActiveOrders(now)
    end
    Internal.pruneTerminalCorpseOrders()
    Internal.queuePendingOrders()
    if timerName then ScalingDiagnostics.EndTiming(timerName, timerStart) end
end

local hasWorkReconciler = PNC.WorkService
    and PNC.WorkService.ReconcileHandlers
    and PNC.WorkService.ReconcileHandlers.CORPSE_HAUL ~= nil
if not Service.TickHookRegistered and not hasWorkReconciler then
    local TickRegistry = PNC.Server and PNC.Server.TickRegistry
        or require "PNC/Server/Server/PNC_Server_TickRegistry"
    if TickRegistry and type(TickRegistry.Register) == "function" then
        TickRegistry.Register("corpse_haul", {
            phase = "finish",
            priority = 60,
            pump = function() Service.Pump() end,
        })
        Service.TickHookRegistered = true
    else
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local ok, mod = pcall(require, "PsychopatzCore/Events/PC_TickBus")
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus)
                or (ok and type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe("pnc.server.corpse_haul", function() Service.Pump() end, { priority = 120 })
            Service.TickHookRegistered = true
        end
    end
end

if Events and Events.OnZombieDead and not Service.ZombieDeadHookRegistered then
    Events.OnZombieDead.Add(function(zombie)
        if not zombie or not PNC.WorkBlackboard
            or type(PNC.WorkBlackboard.OnZombieDeath) ~= "function"
        then
            return
        end
        local x = zombie.getX and tonumber(zombie:getX()) or nil
        local y = zombie.getY and tonumber(zombie:getY()) or nil
        local z = zombie.getZ and tonumber(zombie:getZ()) or 0
        if x ~= nil and y ~= nil then
            PNC.WorkBlackboard.OnZombieDeath(
                math.floor(x), math.floor(y), math.floor(z),
                { onlineID = zombie.getOnlineID and zombie:getOnlineID() or nil }
            )
        end
    end)
    Service.ZombieDeadHookRegistered = true
end

return Service
