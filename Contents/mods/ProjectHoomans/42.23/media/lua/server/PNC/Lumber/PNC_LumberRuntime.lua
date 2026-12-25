-- Domain registration: Activities. Ordered startup only; no gameplay policy.
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end
-- [inlined from PNC_LumberService.lua]
-- Server-authoritative lumber zones, tree ledger, and shared job state.
--
-- The service deliberately stores coordinates and scalar progress only. PZ
-- IsoTree and HandWeapon objects are runtime values and must never enter
-- ModData or an NPC record.
PNC = PNC or {}
PNC.LumberService = PNC.LumberService or {}

local Service = PNC.LumberService
local Const = PNC.Const or {}
local Core = PNC.Core or {}
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

-- The shared composition normally loads this before server jobs. Keep the
-- direct lumber test/compatibility entry point loadable as well.
if not PNC.WorkItemService then
    require "PNC/Core/Production/WorkItems/PNC_JobRequirements"
    require "PNC/Core/Production/WorkItems/PNC_WorkItemService"
end

Service.MODDATA_KEY = "PNC_LumberWorld_V1"
Service.SCHEMA_VERSION = 1
Service.MAX_ZONE_TILES = tonumber(Const.LUMBER_MAX_ZONE_TILES) or 10000
Service.MAX_WORKERS_PER_ZONE = 16
Service.SCAN_TILES_PER_PUMP = 128
Service.SCAN_ZONES_PER_PUMP = 1
Service.SCAN_INTERVAL_MS = 1000
-- Work orders are created immediately when a worker is assigned. This
-- slower cadence is only for repairing links after load or an interrupted
-- server tick, so large worker populations do not repeatedly copy/query
-- every active lumber order once per scan pass.
Service.WORK_RECONCILE_INTERVAL_MS = 5000
Service.CLAIM_TTL_MS = 30000
Service.HIT_INTERVAL_MS = 1500
Service.ABSTRACT_MAX_ELAPSED_MS = 15000
Service.ABSTRACT_TOOL_HITS_PER_CONDITION = 8
-- Live Lumber approaches are cardinal work points beside the tree. Keep the
-- native route's stopping envelope tighter than the tree interaction envelope
-- so a completed path cannot leave the worker outside WeaponHit range.
Service.LIVE_APPROACH_STOP_DISTANCE = 0.25
Service.LIVE_TRAVEL_STALL_TIMEOUT_MS = 12000
Service.LIVE_TRAVEL_RECOVERY_COOLDOWN_MS = 3000
Service.LIVE_TRAVEL_MAX_RECOVERIES = 2

Service.Runtime = Service.Runtime or {
    claims = {},
    previousOrders = {},
    zoneCursor = 0,
    nextPumpAt = 0,
    nextWorkReconcileAt = 0,
}
Service.Data = Service.Data or nil
Service.Loaded = Service.Loaded == true
Service.Dirty = Service.Dirty == true
Service.LastSaveAt = tonumber(Service.LastSaveAt) or 0
Service.Internal = Service.Internal or {}
Service.Internal.CoreInventory = CoreInventory
Service.Internal.Core = Core
Service.Internal.GridRegion = GridRegion
Service.Internal.Zones = Zones
Service.Internal.Const = Const
local Internal = Service.Internal
require "PNC/Lumber/LumberService/PNC_LumberService_Diagnostics"
require "PNC/Lumber/LumberService/PNC_LumberService_State"
require "PNC/Lumber/LumberService/PNC_LumberService_Zones"
-- [inlined from PNC_LumberService_Trees.lua]
-- Physical-world tree access, persistent ledger reconciliation, and claims.

require "PNC/Lumber/LumberService/PNC_LumberService_Trees_Access"
require "PNC/Lumber/LumberService/PNC_LumberService_Trees_Scan"
require "PNC/Lumber/LumberService/PNC_LumberService_Trees_Claims"
require "PNC/Lumber/LumberService/PNC_LumberService_Jobs"

-- Tool discovery and diagnostics are loaded before the execution state
-- machine, which consumes this deliberately small internal contract.
-- [inlined from PNC_LumberService_Tools.lua]
-- Lumber tool discovery, diagnostics, and condition synchronization.
Internal.CoreInventory = Internal.CoreInventory

require "PNC/Lumber/LumberService/PNC_LumberService_Tools_State"
require "PNC/Lumber/LumberService/PNC_LumberService_Tools_Abstract"
require "PNC/Lumber/LumberService/PNC_LumberService_Tools_Live"
require "PNC/Lumber/LumberService/PNC_LumberService_Tools_Diagnostics"
-- [inlined from PNC_LumberService_Execution.lua]
-- Lumber execution composition root.
--
-- Tree work, world output capture, output delivery, and tick diagnostics are
-- loaded in dependency order while the original Service.TickJob entry point
-- remains the public handoff to the Lumber executor and WorkAdapter.
Internal.WorldEffects = PNC.WorldEffectService
Internal.FatigueGate = PNC.WorkFatigueGate
    or require "PNC/Core/Needs/PNC_WorkFatigueGate"
Internal.LumberOutputMarkerVersion = 1

require "PNC/Lumber/LumberService/PNC_LumberService_Execution_OutputCapture"
-- [inlined from PNC_LumberService_Execution_OutputDelivery.lua]
-- Lumber output delivery composition root.

-- [inlined from PNC_LumberService_Execution_OutputDelivery_Pickup.lua]
-- Lumber abstract output delivery delegating to PNC.WorkOutputService.
require "PNC/Production/PNC_WorkOutputService"

local OutputService = PNC.WorkOutputService
local markDirty = Internal.MarkDirty
local outputEffectFor = Internal.OutputEffectFor

---Flushes pending abstract lumber yields via WorkOutputService.
Internal.FlushAbstractOutput = function(job, record)
    local output = job and job.pendingOutput
    if not output then return true end
    local effect = outputEffectFor(output)
    return OutputService.FlushAbstractDelivery(job, record, effect, nil, {
        deliveryTarget = "NPC_INVENTORY",
        reason = "lumber_abstract_output",
        markDirty = markDirty,
    })
end
require "PNC/Lumber/LumberService/PNC_LumberService_Execution_OutputDelivery_Deposit"
require "PNC/Lumber/LumberService/PNC_LumberService_Execution_TreeWork"
require "PNC/Lumber/LumberService/PNC_LumberService_Execution_Dispatch"
require "PNC/Lumber/LumberService/PNC_LumberService_Runtime"
-- [inlined from PNC_LumberWorkAdapter.lua]
-- Lumber WorkService adapter composition root.
--
-- The adapter keeps the stable PNC.LumberWorkAdapter namespace while its
-- target/execution lifecycle, order bridge, and world-effect registrations
-- load in the same order as the former monolith.
PNC = PNC or {}
PNC.LumberWorkAdapter = PNC.LumberWorkAdapter or {}

local Adapter = PNC.LumberWorkAdapter
local Internal = Adapter.Internal or {}
Adapter.Internal = Internal
Internal.Work = PNC.WorkService
Internal.Service = PNC.LumberService
Internal.Status = PNC.WorkDefinitions and PNC.WorkDefinitions.STATUS or {}
Internal.WorldEffects = PNC.WorldEffectService
Internal.Repository = PNC.WorkRepository

require "PNC/Lumber/PNC_LumberWorkAdapter_Lifecycle"
require "PNC/Lumber/PNC_LumberWorkAdapter_OrderBridge"
require "PNC/Lumber/PNC_LumberWorkAdapter_WorldEffects"

if PNC.Tasking and PNC.Tasking.Providers then
    PNC.Tasking.Providers.lumber = nil
end
require "PNC/Lumber/PNC_LumberExecutor"
