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
--         + Real CorpseHaulService (LIVE + ABSTRACT) + Worker Safety Gates
-- ===========================================================================
-- Wire real world squares, physical corpses, live/abstract bodies, OrderSystem,
-- and load the REAL PNC_CorpseHaulService (no mock CORPSE_HAUL tick stub!).
local t3Squares = {}
local t3CorpsesBySq = {}
local t3LiveBodies = {}
local t3SetOrderCalls = {}
local t3FatigueBlocked = {}
local t3Camped = {}
local t3ReturningHome = {}

local function t3SqKey(x, y, z)
    return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))
        .. ":" .. tostring(math.floor(z or 0))
end

local function t3MakeSquare(x, y, z)
    local key = t3SqKey(x, y, z)
    local sq = {
        x = x, y = y, z = z or 0, key = key,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z or 0 end,
        isSolid = function() return false end,
        isSolidTrans = function() return false end,
        isFree = function() return true end,
        removeCorpse = function(_, body)
            local list = t3CorpsesBySq[key] or {}
            for i = #list, 1, -1 do
                if list[i] == body then table.remove(list, i) end
            end
        end,
    }
    t3Squares[key] = sq
    return sq
end

local function t3SpawnCorpse(x, y, z, token)
    local sq = t3Squares[t3SqKey(x, y, z)] or t3MakeSquare(x, y, z)
    local md = {}
    if token then
        md.PNC_CorpseHaulVersion = 1
        md.PNC_CorpseHaulToken = token
    end
    local corpse = {
        x = x, y = y, z = z or 0, square = sq,
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        getSquare = function(self) return self.square end,
        getModData = function() return md end,
        isAnimal = function() return false end,
        isPlayer = function() return false end,
    }
    t3CorpsesBySq[sq.key] = t3CorpsesBySq[sq.key] or {}
    t3CorpsesBySq[sq.key][#t3CorpsesBySq[sq.key] + 1] = corpse
    return corpse, md
end

_G.getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return t3Squares[t3SqKey(x, y, z)]
        end,
    }
end
PNC.Core.Distance = function(x1, y1, x2, y2)
    local dx = (tonumber(x1) or 0) - (tonumber(x2) or 0)
    local dy = (tonumber(y1) or 0) - (tonumber(y2) or 0)
    return math.sqrt(dx * dx + dy * dy)
end
PNC.WorkInputService.RequiresCollection = function() return false end
PNC.OrderSystem = {
    SetOrder = function(rec, spec)
        t3SetOrderCalls[#t3SetOrderCalls + 1] = {
            npcId = rec and rec.id,
            spec = copy(spec),
        }
        return true
    end,
}
PNC.WorkFatigueGate = {
    Check = function(rec)
        if rec and t3FatigueBlocked[rec.id] then
            return false, "WORKER_FATIGUED"
        end
        return true
    end,
}
PNC.HomeDutyService = {
    IsCamped = function(rec) return rec ~= nil and t3Camped[rec.id] == true end,
    IsFollowing = function(rec)
        local sp = rec and rec.orderSpec or nil
        return type(sp) == "table" and sp.kind == "follow"
    end,
    IsReturningHome = function(rec)
        return rec ~= nil and t3ReturningHome[rec.id] == true
    end,
    IsAtHome = function() return true end,
}
PNC.BodyLifecycle = {
    Corpses = {
        ForEach = function(sq, cb)
            for _, c in ipairs(t3CorpsesBySq[sq and sq.key or ""] or {}) do
                cb(c)
            end
        end,
    },
}
PNC.Registry.GetLiveZombie = function(id)
    return t3LiveBodies[tostring(id or "")]
end

-- Configure base-1 corpseHaul source (5..8, 5..8) and destination (20..22, 20..22)
local t3SrcRows, t3DstRows = {}, {}
for y = 5, 8 do t3SrcRows[y] = { 5, 8 } end
for y = 20, 22 do t3DstRows[y] = { 20, 22 } end
PNC.SettlementRepository.State.bases["base-1"].corpseHaul = {
    schemaVersion = 1,
    revision = 1,
    sourceRegion = { levels = { [0] = t3SrcRows } },
    destinationRegion = { levels = { [0] = t3DstRows } },
}
for y = 5, 8 do for x = 5, 8 do t3MakeSquare(x, y, 0) end end
for y = 20, 22 do for x = 20, 22 do t3MakeSquare(x, y, 0) end end

-- Load REAL PNC_CorpseHaulService (binds real ExecutionHandlers + AbstractExecutionHandlers + AssignTicket!)
local CorpseHaul = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")
T.truthy(CorpseHaul and Work.ExecutionHandlers.CORPSE_HAUL
    and Work.AbstractExecutionHandlers.CORPSE_HAUL,
    "T3: real PNC_CorpseHaulService loaded and bound to WorkService")

-- Spawn 2 real corpses (corpse 1 has NO pre-assigned haulToken, simulating fresh OnZombieDead!)
t3SpawnCorpse(6, 7, 0, nil)
t3SpawnCorpse(7, 7, 0, "tok-e2e-abs")

Claims.Reset()
Blackboard.Boards = {}
Blackboard.DirtyCount = 0
Blackboard.RecordCorpseObserved("base-1", {
    key = "6:7:0",
    x = 6,
    y = 7,
    z = 0,
})
Blackboard.RecordCorpseObserved("base-1", {
    key = "corpse:abs-1",
    x = 7,
    y = 7,
    z = 0,
    haulToken = "tok-e2e-abs",
})
Blackboard.ClearDirty("base-1", "CORPSE_HAUL")

-- 3A. Worker Eligibility Gates: FOLLOWING, CAMPED, RETURNING_HOME, and EXHAUSTED workers
--     must NOT be able to pull or validate CorpseHaul pull tickets!
records["npc-1"].orderSpec = { kind = "follow" }
T.equal(#WorkProvider.GetCandidates("npc-1"), 0,
    "T3A: FOLLOWING worker gets 0 CorpseHaul pull tickets")
local fakeTicketIntent = {
    taskId = "ticket:CorpseHaul:6:7:0",
    npcId = "npc-1",
    kind = "CORPSE_HAUL",
    sourceDomain = "work",
    sourceRef = "ticket:CorpseHaul:6:7:0",
    precedence = "NORMAL_WORK",
    capability = "work.corpse_haul",
    pullTicket = true,
    giverId = "CorpseHaul",
    claimKey = "corpse:6:7:0",
    targetKey = "6:7:0",
    ticketData = { x = 6, y = 7, z = 0, baseId = "base-1" },
}
T.equal(WorkProvider.Validate(fakeTicketIntent), false,
    "T3A: WorkProvider.Validate rejects FOLLOWING worker on pull ticket")
records["npc-1"].orderSpec = nil

t3Camped["npc-1"] = true
T.equal(#WorkProvider.GetCandidates("npc-1"), 0,
    "T3A: CAMPED worker gets 0 CorpseHaul pull tickets")
T.equal(WorkProvider.Validate(fakeTicketIntent), false,
    "T3A: WorkProvider.Validate rejects CAMPED worker on pull ticket")
t3Camped["npc-1"] = nil

t3ReturningHome["npc-1"] = true
T.equal(#WorkProvider.GetCandidates("npc-1"), 0,
    "T3A: RETURNING_HOME worker gets 0 CorpseHaul pull tickets")
t3ReturningHome["npc-1"] = nil

t3FatigueBlocked["npc-1"] = true
T.equal(#WorkProvider.GetCandidates("npc-1"), 0,
    "T3A: EXHAUSTED worker gets 0 CorpseHaul pull tickets")
T.equal(WorkProvider.Validate(fakeTicketIntent), false,
    "T3A: WorkProvider.Validate rejects EXHAUSTED worker on pull ticket")
t3FatigueBlocked["npc-1"] = nil

-- 3B. Durable OrderQueue Precedence: a valid durable CORPSE_HAUL order (priority 10)
--     must NEVER be outranked or competed against by a CorpseHaul pull ticket!
local durableCorpseOrder = Work.Commands.Queue({
    operation = "CORPSE_HAUL",
    baseId = "base-1",
    colonyId = "col-1",
    factionId = "fac-1",
    requiredWork = 1,
    priority = 10,
    payload = {
        haulToken = "tok-durable-1",
        sourceX = 5, sourceY = 5, sourceZ = 0,
        interactionX = 5, interactionY = 5, interactionZ = 0,
        dropX = 20, dropY = 20, dropZ = 0,
    },
})
WorkRepository.Get(durableCorpseOrder.id).status = "WAITING_FOR_WORKER"
local candsWithDurable = WorkProvider.GetCandidates("npc-1")
T.equal(#candsWithDurable, 1,
    "T3B: only durable OrderQueue order emitted when durable CORPSE_HAUL order exists")
T.equal(candsWithDurable[1].sourceRef, durableCorpseOrder.id,
    "T3B: durable CORPSE_HAUL order wins over pull tickets")
T.equal(candsWithDurable[1].pullTicket, nil,
    "T3B: no competing pull ticket emitted alongside durable CORPSE_HAUL order")
WorkRepository.Remove(durableCorpseOrder.id)

-- 3C. LIVE Worker End-to-End Pull Ticket through REAL Tasking.Commands.Reevaluate
--     + REAL CorpseHaulService.tickWorkOrder (stands near 6,7,0 -> advances SOURCE_APPROACH -> GRAB_PENDING)
t3LiveBodies["npc-1"] = {
    getX = function() return 6.2 end,
    getY = function() return 7.1 end,
    getZ = function() return 0 end,
}
t3SetOrderCalls = {}

local reevalLiveOk, reevalLiveRes = Tasking.Commands.Reevaluate("npc-1", "WORK_POLICY_CHANGED")
T.equal(reevalLiveOk, true,
    "T3C: real Tasking.Commands.Reevaluate succeeds for LIVE worker (" .. tostring(reevalLiveRes) .. ")")

local liveLease = Leases.ForNPC("npc-1")
T.truthy(liveLease, "T3C: active TaskLease created for LIVE npc-1")
T.equal(liveLease.pullTicket, true, "T3C: lease retains pullTicket flag")
local liveCorpseOrder = WorkRepository.Get(liveLease.sourceRef)
T.truthy(liveCorpseOrder, "T3C: real CorpseHaul AssignTicket created real WorkOrder")
T.equal(liveCorpseOrder.executionMode, "LIVE",
    "T3C: LIVE worker order receives executionMode == LIVE")
T.truthy(liveCorpseOrder.payload and liveCorpseOrder.payload.haulToken
    and liveCorpseOrder.payload.haulToken ~= "",
    "T3C: fresh OnZombieDead corpse received real minted haulToken")
T.truthy(liveCorpseOrder.payload.dropX and liveCorpseOrder.payload.dropY,
    "T3C: pull ticket resolved real dropX/dropY destination")
T.truthy(#t3SetOrderCalls >= 1,
    "T3C: real WorkService.Commands.Assign issued SetLiveOrder movement target")
T.equal(WorkProvider.CanContinue(liveLease), true,
    "T3C: WorkTaskProvider.CanContinue accepts LIVE pull-ticket lease")

local liveTickOk, liveTickErr = WorkProvider.Tick(liveLease)
T.equal(liveTickOk, true,
    "T3C: real CorpseHaulService tickWorkOrder succeeds on Tick 1 (" .. tostring(liveTickErr) .. ")")
T.equal(WorkRepository.Get(liveLease.sourceRef).phase, "GRAB_PENDING",
    "T3C: real tickWorkOrder advanced LIVE worker from SOURCE_APPROACH -> GRAB_PENDING")

local cancelLiveOk = Tasking.Commands.CancelLease(liveLease.leaseId, "preempted")
T.equal(cancelLiveOk, true, "T3C: CancelLease cleanly releases LIVE worker")
T.equal(Leases.ForNPC("npc-1"), nil, "T3C: npc-1 lease released")
T.equal(records["npc-1"].runtime.workOrderId, nil, "T3C: npc-1 runtime.workOrderId cleared")
WorkRepository.Remove(liveCorpseOrder.id)
CorpseHaul.Runtime.byTask = {}
CorpseHaul.Runtime.byToken = {}
CorpseHaul.Runtime.byDrop = {}
t3LiveBodies["npc-1"] = nil

-- 3D. ABSTRACT Worker End-to-End Pull Ticket through REAL Tasking.Commands.Reevaluate
--     + REAL CorpseHaulService.tickAbstractWorkOrder (executionMode == ABSTRACT!)
local reevalAbsOk, reevalAbsRes = Tasking.Commands.Reevaluate("npc-2", "WORK_POLICY_CHANGED")
T.equal(reevalAbsOk, true,
    "T3D: real Tasking.Commands.Reevaluate succeeds for ABSTRACT worker (" .. tostring(reevalAbsRes) .. ")")
local absLease = Leases.ForNPC("npc-2")
T.truthy(absLease, "T3D: active TaskLease created for ABSTRACT npc-2")
local absOrder = WorkRepository.Get(absLease.sourceRef)
T.truthy(absOrder, "T3D: real CorpseHaul WorkOrder created for ABSTRACT worker")
T.equal(absOrder.executionMode, "ABSTRACT",
    "T3D: ABSTRACT worker receives executionMode == ABSTRACT (never hardcoded LIVE)")

-- Unload destination squares while abstract worker works so transfer pauses at WORLD_EFFECT_PENDING!
for y = 20, 22 do for x = 20, 22 do t3Squares[t3SqKey(x, y, 0)] = nil end end
clock = clock + 5000
worldHours = worldHours + 0.1
local absTickOk, absTickErr = WorkProvider.Tick(absLease)
T.equal(absTickOk, true,
    "T3D: real CorpseHaulService tickAbstractWorkOrder succeeds (" .. tostring(absTickErr) .. ")")
local absAfter = WorkRepository.Get(absOrder.id)
T.truthy(absAfter.progress > 0 or absAfter.status == "WORLD_EFFECT_PENDING"
    or absAfter.status == "COMPLETED",
    "T3D: real abstract CorpseHaul progressed cleanly (" .. tostring(absAfter.status) .. ")")
if Leases.ForNPC("npc-2") then
    Tasking.Commands.CancelLease(absLease.leaseId, "test_cleanup")
end
WorkRepository.Remove(absOrder.id)

-- 3E. Stale Blackboard Corpse Self-Cleanup (Zero Infinite Fail-Cancel-Retry Loop)
t3CorpsesBySq = {}
Blackboard.Boards = {}
Blackboard.DirtyCount = 0
Blackboard.RecordCorpseObserved("base-1", {
    key = "corpse:stale-phantom",
    x = 8, y = 8, z = 0,
})
Blackboard.ClearDirty("base-1", "CORPSE_HAUL")
local staleCands = WorkProvider.GetCandidates("npc-1")
T.equal(#staleCands, 1, "T3E: stale corpse initially appears in blackboard")
local staleAssign, staleErr = WorkProvider.Assign(staleCands[1])
T.equal(staleAssign, nil,
    "T3E: real CorpseHaul AssignTicket rejects phantom corpse (" .. tostring(staleErr) .. ")")
T.equal(#Blackboard.GetKnownCorpses("base-1"), 0,
    "T3E: stale phantom corpse purged from WorkBlackboard (zero infinite retry loop)")
T.equal(#WorkProvider.GetCandidates("npc-1"), 0,
    "T3E: next evaluation sees 0 broken tickets")

-- Reset T3 globals before Test 4
_G.getCell = nil
PNC.HomeDutyService = nil
PNC.WorkFatigueGate = nil
PNC.SettlementRepository.State.bases["base-1"].corpseHaul = nil
Work.ClaimsByWorker = {}
Work.ClaimsByStation = {}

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
