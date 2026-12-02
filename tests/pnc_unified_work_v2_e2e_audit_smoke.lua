local T = require "tests/support/test"

T.addPackagePaths()

local clock = 10000
local worldHours = 24.0
local serial = 0
local idleSkipCount = 0
local savedModData = {}

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

PsychopatzCore = {
    RuntimeRole = { AllowsServerCode = function() return true end },
    Events = { emit = function() end },
    Util = require "PsychopatzCore/Collections/PC_Util",
}

local zombieDeadHandlers = {}
Events = {
    OnTick = { Add = function() end },
    LoadGridsquare = { Add = function() end },
    OnInitGlobalModData = { Add = function() end },
    OnZombieDead = {
        Add = function(fn)
            zombieDeadHandlers[#zombieDeadHandlers + 1] = fn
        end,
    },
}

local records = {
    ["npc-1"] = {
        id = "npc-1",
        name = "Alice",
        alive = true,
        recruited = true,
        homeBaseId = "base-1",
        x = 10,
        y = 10,
        z = 0,
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            CorpseHaul = 1,
            Farmer = 2,
            Lumber = 3,
            Fishing = 4,
            Constructor = 3,
        },
        skills = { Farming = 1 },
        runtime = {},
    },
    ["npc-2"] = {
        id = "npc-2",
        name = "Bob",
        alive = true,
        recruited = true,
        homeBaseId = "base-1",
        x = 12,
        y = 10,
        z = 0,
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            CorpseHaul = 1,
            Farmer = 2,
            Lumber = 3,
            Fishing = 4,
            Constructor = 3,
        },
        skills = { Farming = 5 },
        runtime = {},
    },
}

local depositedRefunds = {}
local commitCalls = 0
local xpCalls = 0

PNC = {
    Core = {
        Now = function() return clock end,
        DeepCopy = copy,
        GenerateID = function(prefix)
            serial = serial + 1
            return tostring(prefix or "id") .. ":" .. tostring(serial)
        end,
        Log = function() end,
        LogInfo = function() end,
        LogWarn = function() end,
    },
    EventTypes = {
        WORK_ORDER_COMPLETED = "WORK_ORDER_COMPLETED",
        WORK_ORDER_CANCELLED = "WORK_ORDER_CANCELLED",
        WORK_ORDER_ASSIGNED = "WORK_ORDER_ASSIGNED",
        WORK_ORDER_RELEASED = "WORK_ORDER_RELEASED",
    },
    PerformanceScalingDiagnostics = {
        Increment = function(metric)
            if metric == "WorkService.IdleSkips" then
                idleSkipCount = idleSkipCount + 1
            end
        end,
        BeginTiming = function() return nil, 0 end,
        EndTiming = function() end,
        SetGauge = function() end,
    },
    Registry = {
        Get = function(id) return records[tostring(id or "")] end,
        ForEach = function(cb)
            for _, r in pairs(records) do cb(r) end
        end,
        GetLiveZombie = function() return nil end,
    },
    SettlementRepository = {
        Load = function() end,
        State = {
            bases = {
                ["base-1"] = {
                    id = "base-1",
                    colonyId = "col-1",
                    factionId = "fac-1",
                    baseZoneId = "base-zone",
                },
            },
            facilities = {},
        },
    },
    BaseService = {
        Get = function(id)
            return PNC.SettlementRepository.State.bases[tostring(id or "")]
        end,
    },
    Skills = {
        GetLevel = function(record, skillId)
            return record and record.skills and record.skills[skillId] or 0
        end,
        AddXP = function(record, skillId, amount)
            xpCalls = xpCalls + 1
            record.lastXP = { skillId = skillId, amount = amount }
            return true
        end,
    },
    WorkInputService = {
        Commit = function(order)
            local input = order.payload and order.payload.input or {}
            if input.committed == true then return true end
            commitCalls = commitCalls + 1
            input.committed = true
            input.funded = true
            order.funded = true
            return true
        end,
        Cancel = function() return true end,
    },
    BuildRecipeCatalog = {
        Get = function(name)
            return {
                objectInfoName = name,
                displayName = "Log Wall",
                xpAwards = { { skillId = "Woodwork", amount = 5 } },
                requirements = {},
            }
        end,
    },
    ColonyStorageService = {
        DepositProductionItems = function(storageId, products, _, txId, reason)
            depositedRefunds[#depositedRefunds + 1] = {
                storageId = storageId,
                products = copy(products),
                txId = txId,
                reason = reason,
            }
            return true
        end,
    },
    WorldClock = {
        GetWorldAgeHours = function() return worldHours, true end,
    },
    Server = {
        TickRegistry = {
            Register = function() end,
        },
    },
}

package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
    return {
        Read = function(key) return savedModData[key] end,
        Check = function(raw) return raw and nil or "empty_state" end,
        Mark = function() end,
        Write = function(key, payload)
            savedModData[key] = copy(payload)
            return true
        end,
    }
end
package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
    return { Check = function() return true end }
end
package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = function()
    return {}
end

T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)
local WorkZone = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkZoneService.lua")
local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
local WorldEffects = T.load("ProjectHoomans", "server", "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Lifecycle.lua")
T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskPriority.lua")
T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskIntent.lua")
local Leases = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskLeaseService.lua")
local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")
Tasking.Commands.RegisterProvider("work", WorkProvider)

-- ===========================================================================
-- TEST 1: Idle Base Wakeup (Event-Driven + 4s Periodic Fallback)
-- ===========================================================================
WorkZone.CreateZone({
    id = "zone:corpse:1",
    operation = "CORPSE_HAUL",
    baseId = "base-1",
    colonyId = "col-1",
    bounds = { minX = 0, maxX = 20, minY = 0, maxY = 20, z = 0 },
})
Blackboard.ClearDirty("base-1", "CORPSE_HAUL")
T.equal(Blackboard.HasAnyDirty(), false, "T1: board starts clean")

local reconcileRuns = 0
local spawnOnReconcile = false
local wokenOrderId = nil
Work.ReconcileHandlers.E2E_WAKEUP = function()
    reconcileRuns = reconcileRuns + 1
    if spawnOnReconcile then
        spawnOnReconcile = false
        local queued = Work.Commands.Queue({
            operation = "FARMING",
            baseId = "base-1",
            colonyId = "col-1",
            factionId = "fac-1",
            requiredWork = 10,
            priority = 45,
        })
        wokenOrderId = queued and queued.id or nil
    end
end

-- Initial forcedReset pass runs once and arms NextHandlerReconcileAt = clock + 4000
Work.NextPassAt = 0
Work.Tick(clock)
T.equal(reconcileRuns, 1, "T1: initial startup pass runs reconcilers once")

-- Idle tick before 4s interval hits O(1) IdleSkips
idleSkipCount = 0
clock = clock + 1000
Work.Tick(clock)
T.equal(idleSkipCount, 1, "T1: idle tick before 4s interval stays O(1)")
T.equal(reconcileRuns, 1, "T1: idle tick before 4s interval does not spam reconcilers")

-- 1A. Event-driven zombie death wakes WorkService IMMEDIATELY before 4s elapses
local markedDeaths = Blackboard.OnZombieDeath(5, 5, 0, { key = "corpse:z1" })
T.equal(markedDeaths, 1, "T1A: OnZombieDeath marks CORPSE_HAUL dirty")
T.equal(Blackboard.IsDirty("base-1", "CORPSE_HAUL"), true,
    "T1A: CORPSE_HAUL domain is dirty after zombie death")
clock = clock + 1000 -- only 2s since startup, still < 4s interval!
Work.Tick(clock)
T.equal(reconcileRuns, 2,
    "T1A: WorkService.Tick wakes immediately on dirty blackboard without waiting 4s")
T.equal(Blackboard.HasAnyDirty(), false,
    "T1A: PumpDirtySlices clears dirty flag after wakeup")

-- 1B. ColonyStorageService.CommitStorage emits OnStorageDelta -> immediate wakeup
PNC.ColonyStorageRepository = { MarkDirty = function() end }
PNC.ColonyStorageDefinitions = { GetCapacity = function() return 100 end }
PNC.ColonyStorageService.Internal = {
    Definitions = PNC.ColonyStorageDefinitions,
    Repository = PNC.ColonyStorageRepository,
    GetStorageRevision = function(s) return tonumber(s and s.revision) or 0 end,
}
PNC.ColonyStorageService.Metrics = { deposits = 0 }
PNC.ColonyStorageService.OutputCapacityReservations = {}
T.load("ProjectHoomans", "server",
    "PNC/Colony/Storage/ColonyStorageService/ColonyStorageService_Internal/PNC_ColonyStorageService_Internal_Transfers.lua")
local fakeStorage = {
    id = "st-1",
    baseId = "base-1",
    colonyId = "col-1",
    tier = 1,
    revision = 1,
    inventory = { maxWeight = 100 },
}
PNC.ColonyStorageService.Internal.CommitStorage(fakeStorage)
T.equal(Blackboard.HasAnyDirty(), true,
    "T1B: CommitStorage marks WorkBlackboard dirty via OnStorageDelta")
clock = clock + 1000 -- still < 4s since last reconcile
Work.Tick(clock)
T.equal(reconcileRuns, 3,
    "T1B: WorkService.Tick wakes immediately after storage commit")
for _, dom in ipairs(Blackboard.DOMAINS) do
    Blackboard.ClearDirty("base-1", dom)
end

-- 1C. Periodic 4s fallback wakes even with 0 orders and clean board (e.g. crop ripened)
T.equal(Blackboard.HasAnyDirty(), false, "T1C: board is completely clean")
spawnOnReconcile = true
clock = clock + Work.RECONCILE_HANDLER_INTERVAL_MS + 100
Work.Tick(clock)
T.equal(reconcileRuns, 4,
    "T1C: periodic 4s fallback runs reconcilers even with 0 orders & clean board")
T.truthy(wokenOrderId and WorkRepository.Get(wokenOrderId),
    "T1C: reconciler dispatched newly actionable work without manual intervention")
WorkRepository.Remove(wokenOrderId)
Work.ReconcileHandlers.E2E_WAKEUP = nil

-- ===========================================================================
-- TEST 2: BUILD_OBJECT_SPAWN E2E (WORLD_EFFECT_PENDING -> Chunk Load -> COMPLETED
--         and BUILD_TILE_CONFLICT -> TERMINAL_DROP + Material Refund)
-- ===========================================================================
local BuildH = PNC.BuildingServiceInternal
local placeMode = "UNLOADED"
local placeSuccesses = 0
BuildH.BlueprintFor = function(order)
    return order and order.payload and order.payload.blueprint or nil
end
BuildH.Place = function(order)
    if placeMode == "UNLOADED" then
        return false, "BUILD_CHUNK_LOADING"
    elseif placeMode == "CONFLICT" then
        return false, "BUILD_TILE_CONFLICT"
    end
    placeSuccesses = placeSuccesses + 1
    order.payload.placed = true
    return true
end

Work.RegisterTargetProvider("BUILD_OBJECT", function(order)
    local bp = order and order.payload and order.payload.blueprint or {}
    return {
        ok = true,
        claimKey = "build-site:" .. tostring(order and order.id or "site"),
        target = { x = bp.x or 24, y = bp.y or 32, z = bp.z or 0 },
        executionMode = "ABSTRACT",
    }
end)
-- Completion handler and BUILD_OBJECT_SPAWN WorldEffect handler (with GetPoints)
-- are registered directly by PNC_BuildingService_Lifecycle.lua!

local function countPendingEffects()
    local snap = WorldEffects.BuildSnapshot()
    return tonumber(snap and snap.summary and snap.summary.pending) or 0
end

-- 2A. Unloaded chunk build -> WORLD_EFFECT_PENDING -> chunk load -> COMPLETED
commitCalls = 0
xpCalls = 0
placeSuccesses = 0
placeMode = "UNLOADED"
local buildOrderA, queueErrA = Work.Commands.Queue({
    operation = "BUILD_OBJECT",
    baseId = "base-1",
    colonyId = "col-1",
    factionId = "fac-1",
    requiredWork = 10,
    priority = 60,
    payload = {
        storageId = "st-1",
        input = { consume = true, committed = false },
        materialRequirements = {
            { fullType = "Base.Plank", amount = 4, consumed = true },
        },
        blueprint = {
            objectInfoName = "LogWall",
            x = 24,
            y = 32,
            z = 0,
            north = true,
        },
    },
})
T.truthy(buildOrderA, "T2A: BUILD_OBJECT order queued (" .. tostring(queueErrA) .. ")")
clock = clock + 2000
Work.Tick(clock)
local assignedA, assignErrA = Work.Commands.Assign(buildOrderA.id, "npc-1")
T.equal(assignedA, true, "T2A: BUILD_OBJECT assigned to npc-1 (" .. tostring(assignErrA) .. ")")

local progOk, progReason = Work.Commands.AddProgress(buildOrderA.id, "npc-1", 10)
T.equal(progOk, true, "T2A: AddProgress reaches completion boundary (" .. tostring(progReason) .. ")")
local liveOrderA = WorkRepository.Get(buildOrderA.id)
T.equal(liveOrderA.status, "WORLD_EFFECT_PENDING",
    "T2A: unloaded BUILD_OBJECT stays WORLD_EFFECT_PENDING (not overwritten to COMPLETED)")
T.equal(liveOrderA.completionCommitted, false,
    "T2A: completionCommitted remains false while pending world effect")
T.equal(liveOrderA.workerId, nil, "T2A: worker claim released immediately")
T.equal(commitCalls, 1, "T2A: materials committed exactly once")
T.equal(xpCalls, 1, "T2A: build XP awarded exactly once")
T.equal(countPendingEffects(), 1, "T2A: WorldEffectService retains pending BUILD_OBJECT_SPAWN")

-- Verify save/reload preserves WORLD_EFFECT_PENDING
WorkRepository.Save()
WorkRepository.Import(savedModData[WorkRepository.MODDATA_KEY])
T.equal(WorkRepository.Get(buildOrderA.id).status, "WORLD_EFFECT_PENDING",
    "T2A: Save + Import preserves WORLD_EFFECT_PENDING status")
WorldEffects.RebuildIndex()

-- Simulate chunk load -> DrainDirtyChunks spawns building and completes order
placeMode = "LOADED"
WorldEffects.MarkChunkDirty(24, 32)
local drainedA = WorldEffects.DrainDirtyChunks(clock, 4)
T.equal(drainedA, 1, "T2A: DrainDirtyChunks processes BUILD_OBJECT_SPAWN")
T.equal(placeSuccesses, 1, "T2A: building placed in world on chunk load")
local finalOrderA = WorkRepository.Get(buildOrderA.id)
T.equal(finalOrderA.status, "COMPLETED",
    "T2A: CompleteDeferred transitions order cleanly to COMPLETED")
T.equal(finalOrderA.completionCommitted, true,
    "T2A: completionCommitted becomes true after spawn applied")
T.equal(countPendingEffects(), 0,
    "T2A: WorldEffectService prunes applied effect")
WorkRepository.Remove(buildOrderA.id)

-- 2B. Unloaded chunk build -> BUILD_TILE_CONFLICT on chunk load -> TERMINAL_DROP + refund
depositedRefunds = {}
placeMode = "UNLOADED"
local buildOrderB = Work.Commands.Queue({
    id = "work:build-e2e-b",
    operation = "BUILD_OBJECT",
    baseId = "base-1",
    colonyId = "col-1",
    factionId = "fac-1",
    requiredWork = 10,
    priority = 60,
    payload = {
        storageId = "st-1",
        input = { consume = true, committed = false },
        materialRequirements = {
            { fullType = "Base.Plank", amount = 4, consumed = true },
        },
        blueprint = {
            objectInfoName = "LogWall",
            x = 40,
            y = 48,
            z = 0,
            north = true,
        },
    },
})
clock = clock + 2000
Work.Tick(clock)
T.equal(Work.Commands.Assign(buildOrderB.id, "npc-1"), true, "T2B: assigned build B")
T.equal(Work.Commands.AddProgress(buildOrderB.id, "npc-1", 10), true, "T2B: finished work B")
T.equal(WorkRepository.Get(buildOrderB.id).status, "WORLD_EFFECT_PENDING",
    "T2B: build B queued as WORLD_EFFECT_PENDING")

placeMode = "CONFLICT"
WorldEffects.MarkChunkDirty(40, 48)
WorldEffects.DrainDirtyChunks(clock, 4)
local finalOrderB = WorkRepository.Get(buildOrderB.id)
T.equal(finalOrderB.status, "CANCELLED",
    "T2B: BUILD_TILE_CONFLICT cancels deferred build order")
T.equal(#depositedRefunds, 1,
    "T2B: BUILD_TILE_CONFLICT refunds committed materials once")
T.equal(depositedRefunds[1].products[1].fullType, "Base.Plank",
    "T2B: refunded exact material type")
T.equal(depositedRefunds[1].products[1].quantity, 4,
    "T2B: refunded exact material quantity")
T.equal(countPendingEffects(), 0,
    "T2B: conflict effect dropped as TERMINAL_DROP")
WorkRepository.Remove(buildOrderB.id)

-- ===========================================================================
-- TEST 3: Pull-Ticket Full Pipeline Through Real Tasking.Commands.Reevaluate
-- ===========================================================================
Claims.Reset()
Blackboard.Boards = {}
Blackboard.DirtyCount = 0
Blackboard.RecordCorpseObserved("base-1", {
    key = "corpse:e2e-1",
    x = 6,
    y = 7,
    z = 0,
    haulToken = "tok-e2e-1",
})
Blackboard.ClearDirty("base-1", "CORPSE_HAUL")

local execTicks = 0
Work.ExecutionHandlers.CORPSE_HAUL = function(order)
    execTicks = execTicks + 1
    local live = WorkRepository.Get(order.id)
    if live then
        live.progress = (tonumber(live.progress) or 0) + 0.5
        live.lastProgressAt = clock
    end
    return true
end

local reevalOk, reevalResult = Tasking.Commands.Reevaluate("npc-1", "WORK_POLICY_CHANGED")
T.equal(reevalOk, true,
    "T3: real Tasking.Commands.Reevaluate succeeds on pull ticket (" .. tostring(reevalResult) .. ")")

local activeLease = Leases.ForNPC("npc-1")
T.truthy(activeLease, "T3: active TaskLease created for npc-1")
T.equal(activeLease.pullTicket, true, "T3: lease retains pullTicket flag")
T.equal(activeLease.claimKey, "corpse:corpse:e2e-1",
    "T3: lease retains pull-ticket claimKey")
T.equal(Claims.IsClaimed("corpse:corpse:e2e-1", "npc-2", clock), true,
    "T3: Tasking.Claims locks corpse target against other workers")

local materializedOrder = WorkRepository.Get(activeLease.sourceRef)
T.truthy(materializedOrder,
    "T3: ClaimTicket materialized runtime WorkOrder bound to lease.sourceRef")
T.equal(materializedOrder.transientPullTicket, true,
    "T3: materialized order is marked transientPullTicket")
T.equal(materializedOrder.workerId, "npc-1",
    "T3: materialized order bound to npc-1")
T.equal(WorkProvider.CanContinue(activeLease), true,
    "T3: WorkTaskProvider.CanContinue accepts materialized pull-ticket lease")

local tickOk = WorkProvider.Tick(activeLease)
T.equal(tickOk, true, "T3: WorkTaskProvider.Tick executes materialized pull-ticket order")
T.equal(execTicks, 1, "T3: Work.ExecutionHandlers.CORPSE_HAUL ran via unified path")
T.equal(materializedOrder.progress, 0.5, "T3: pull-ticket order progressed")

-- Verify ModData save NEVER persists transient pull-ticket orders
WorkRepository.MarkDirty()
WorkRepository.Save()
local persistedById = savedModData[WorkRepository.MODDATA_KEY]
    and savedModData[WorkRepository.MODDATA_KEY].byId or {}
T.equal(persistedById[materializedOrder.id], nil,
    "T3: transient pull-ticket order is excluded from persisted ModData")

-- Cancel / preemption cleans up both Tasking.Claims and transient runtime order
local cancelOk = Tasking.Commands.CancelLease(activeLease.leaseId, "preempted")
T.equal(cancelOk, true, "T3: CancelLease succeeds on pull-ticket lease")
T.equal(Leases.ForNPC("npc-1"), nil, "T3: npc-1 lease released")
T.equal(Claims.IsClaimed("corpse:corpse:e2e-1", "npc-2", clock), false,
    "T3: Tasking.Claims key released cleanly on cancel")
T.equal(WorkRepository.Get(materializedOrder.id), nil,
    "T3: transient pull-ticket order removed cleanly on cancel (0 orphans)")
T.equal(records["npc-1"].runtime.workOrderId, nil,
    "T3: worker runtime.workOrderId cleared cleanly")
Work.ExecutionHandlers.CORPSE_HAUL = nil

-- ===========================================================================
-- TEST 4: Build 42 Global 6-Argument getVegetablesNumber in Abstract Farming
-- ===========================================================================
local capturedVegCalls = {}
local deliveredBatches = {}

-- Build 42 vanilla: farming_vegetableconf has props, NOT getVegetablesNumber!
farming_vegetableconf = {
    props = {
        Cabbages = {
            minVeg = 2,
            maxVeg = 4,
            minVegAutorized = 4,
            maxVegAutorized = 6,
            seedPerVeg = 1,
            seedName = "CabbageSeed",
        },
    },
}

-- Build 42 vanilla global 6-argument function:
-- getVegetablesNumber(min, max, minAutorized, maxAutorized, plant, skill)
function getVegetablesNumber(min, max, minAuth, maxAuth, plant, skill)
    capturedVegCalls[#capturedVegCalls + 1] = {
        min = min,
        max = max,
        minAuth = minAuth,
        maxAuth = maxAuth,
        plant = plant,
        skill = skill,
    }
    return math.min(maxAuth, min + skill)
end

local plantsByCoord = {}
SFarmingSystem = {
    instance = {
        getLuaObjectAt = function(_, x, y, z)
            return plantsByCoord[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
        end,
        removePlant = function(_, plant)
            plantsByCoord[tostring(plant.x) .. ":" .. tostring(plant.y) .. ":" .. tostring(plant.z)] = nil
        end,
    },
}

PNC.Farming = {
    NormalizePolicy = function(p)
        return type(p) == "table" and p or { autoHarvest = true, autoPlant = false, autoWater = false }
    end,
}
PNC.FarmingCatalog = {
    Get = function(crop)
        if crop == "Cabbages" then
            return {
                typeOfSeed = "Cabbages",
                vegetableName = "Base.Cabbage",
                minVeg = 2,
                maxVeg = 4,
                minVegAutorized = 4,
                maxVegAutorized = 6,
                seedPerVeg = 1,
                seedTypes = { "Base.CabbageSeed" },
            }
        end
        return nil
    end,
}
PNC.WorkOutputService = {
    EnsureOutputEffect = function() return { state = "PENDING" } end,
    FlushAbstractDelivery = function(_, record, _, items)
        deliveredBatches[#deliveredBatches + 1] = {
            npcId = record.id,
            items = copy(items),
        }
        return true, "ABSTRACT_HARVESTED"
    end,
}
PNC.FarmingService = {
    HasActionableWork = function() return false end,
    Internal = {
        TargetTileCoords = function()
            return { { x = 100, y = 200, z = 0 } }
        end,
        IsPlantDead = function() return false end,
        IsPlantDiseased = function() return false end,
        PlantCanHarvest = function(plant) return plant and plant.hasVegetable == true end,
        HasPendingPlowEffect = function() return false end,
    },
}

T.load("ProjectHoomans", "server",
    "PNC/Farming/FarmingService/PNC_FarmingService_AbstractTicks.lua")

local farmZone = {
    id = "zone:farm:e2e",
    baseId = "base-1",
    desiredCrop = "Cabbages",
    policy = { autoHarvest = true, autoPlant = false, autoWater = false },
}

-- Harvest #1: low-skill NPC (Farming skill = 1)
local plant1 = {
    x = 100, y = 200, z = 0,
    state = "seeded", typeOfSeed = "Cabbages",
    nbOfGrow = 6, hasVegetable = true, hasSeed = true, health = 85,
}
plantsByCoord["100:200:0"] = plant1
local okLow, _, opLow = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
T.equal(okLow, true, "T4: low-skill abstract harvest succeeds")
T.equal(opLow, "HARVESTED", "T4: low-skill operation is HARVESTED")

-- Harvest #2: high-skill NPC (Farming skill = 5)
local plant2 = {
    x = 100, y = 200, z = 0,
    state = "seeded", typeOfSeed = "Cabbages",
    nbOfGrow = 6, hasVegetable = true, hasSeed = true, health = 95,
}
plantsByCoord["100:200:0"] = plant2
local okHigh, _, opHigh = PNC.FarmingService.TickAbstract(records["npc-2"], nil, farmZone)
T.equal(okHigh, true, "T4: high-skill abstract harvest succeeds")
T.equal(opHigh, "HARVESTED", "T4: high-skill operation is HARVESTED")

T.equal(#capturedVegCalls, 2, "T4: global 6-arg getVegetablesNumber invoked twice")
T.equal(capturedVegCalls[1].min, 2, "T4: arg1 minVeg passed")
T.equal(capturedVegCalls[1].max, 4, "T4: arg2 maxVeg passed")
T.equal(capturedVegCalls[1].minAuth, 4, "T4: arg3 minVegAutorized passed")
T.equal(capturedVegCalls[1].maxAuth, 6, "T4: arg4 maxVegAutorized passed")
T.equal(capturedVegCalls[1].plant, plant1, "T4: arg5 plant passed")
T.equal(capturedVegCalls[1].skill, 1, "T4: arg6 skill=1 passed for npc-1")
T.equal(capturedVegCalls[2].skill, 5, "T4: arg6 skill=5 passed for npc-2")

T.equal(deliveredBatches[1].items[1].quantity, 3,
    "T4: low-skill NPC receives skill-scaled harvest yield (3, not flat minVeg 2)")
T.equal(deliveredBatches[2].items[1].quantity, 6,
    "T4: high-skill NPC receives higher skill-scaled harvest yield (6 > 3)")
T.equal(deliveredBatches[2].items[2].quantity, 6,
    "T4: seed yield scales proportionally with skill-scaled vegetable harvest")

-- Clean globals
getVegetablesNumber = nil
farming_vegetableconf = nil
SFarmingSystem = nil
