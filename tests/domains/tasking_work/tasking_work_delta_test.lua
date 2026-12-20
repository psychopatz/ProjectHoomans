-- Consolidated ProjectHoomans domain test suite: tasking_work/tasking_work_delta (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("tasking_work.tasking_work_delta", function()
    T.test("unified_work_v2_e2e_audit", function()
        -- uses shared kernel T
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

        package.preload["PNC/Core/Persistence/PNC_Storage"] = function()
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
    end)

    T.test("unified_work_v2_scale", function()
        -- UnifiedWorkSystemV2 Phase W5 End-to-End Scale & Adversarial Conflict Smoke:
        -- 50 abstract + 10 live colonists, 30 corpses (incl. named NPC + player),
        -- split-chunk load/unload at <= 4/tick, WorldAgeHours time leaps (frozen wall clock),
        -- player conflicts (burned corpse, chopped/replaced tree, built-over tile, plowed/blocked plot),
        -- P1..P4 preemption, DISPOSE vs MOVE safety, and zero legacy Tasking providers.
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
        })

        local clock = 50000 -- intentionally frozen during WorldAgeHours time leaps
        local worldHours = 200.0
        local serial = 0
        local loadSquareFn = nil
        local squares = {}
        local corpsesBySquare = {}
        local movedCorpses = {}
        local disposedCorpses = {}
        local spawnedBuilds = {}
        local storageDeposits = {}
        local removedTrees = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        local function sqKey(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            local key = sqKey(x, y, z)
            local sq = {
                x = x, y = y, z = z, key = key,
                solid = opts.solid == true,
                tree = opts.tree,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isSolid = function(self) return self.solid == true end,
                isSolidTrans = function() return false end,
                isFree = function(self) return not self.solid end,
                getTree = function(self) return self.tree end,
                transmitRemoveItemFromSquare = function(self, obj)
                    removedTrees[#removedTrees + 1] = obj
                    self.tree = nil
                    return 1
                end,
                removeCorpse = function(self, body, isClient)
                    disposedCorpses[#disposedCorpses + 1] = {
                        body = body, isClient = isClient, key = key,
                    }
                    local list = corpsesBySquare[key] or {}
                    for i = #list, 1, -1 do
                        if list[i] == body then table.remove(list, i) end
                    end
                end,
                AddSpecialObject = function(self, obj)
                    spawnedBuilds[#spawnedBuilds + 1] = { square = self, obj = obj }
                end,
                RecalcProperties = function() end,
            }
            squares[key] = sq
            return sq
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Events = { emit = function() end },
            Util = require "PsychopatzCore/Collections/PC_Util",
        }

        Events = {
            OnTick = { Add = function() end },
            LoadGridsquare = { Add = function(fn) loadSquareFn = fn end },
            OnInitGlobalModData = { Add = function() end },
        }

        SandboxVars = { HoursForCorpseRemoval = 216.0 }

        -- Dedicated MP server: 0 local players
        _G.getSpecificPlayer = nil
        _G.getPlayerByOnlineID = nil
        _G.getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getTimeOfDay = function() return worldHours % 24 end,
            }
        end
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end
        _G.IsoThumpable = {
            new = function(_, sq, sprite, north)
                return {
                    square = sq, sprite = sprite, north = north,
                    setName = function(self, name) self.name = name end,
                    transmitCompleteItemToClients = function(self) self.transmitted = true end,
                }
            end,
        }

        -- Build 50 abstract + 10 live colonists (60 total)
        local records = {}
        local liveBodies = {}
        for i = 1, 60 do
            local id = string.format("npc-%02d", i)
            local isLive = i <= 10
            records[id] = {
                id = id,
                name = "Colonist " .. tostring(i),
                alive = true,
                homeBaseId = "base-scale",
                x = 50 + (i % 10), y = 50 + math.floor(i / 10), z = 0,
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                jobPriorities = {
                    CorpseHaul = 1,
                    Farmer = 2,
                    Lumber = 3,
                    Constructor = 3,
                    Fishing = 4,
                },
                runtime = {},
            }
            if isLive then
                liveBodies[id] = {
                    id = "body:" .. id,
                    getX = function() return records[id].x end,
                    getY = function() return records[id].y end,
                    getZ = function() return 0 end,
                }
            end
        end

        local bases = {
            ["base-scale"] = {
                id = "base-scale",
                colonyId = "col-1",
                factionId = "fac-1",
                baseZoneId = "zone:base-scale",
            },
        }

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
            EventTypes = {},
            OrderSystem = { SetOrder = function() return true end },
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                GetLiveZombie = function(id) return liveBodies[tostring(id or "")] end,
                ForEach = function(cb)
                    for _, r in pairs(records) do cb(r) end
                end,
            },
            Skills = {
                GetLevel = function() return 3 end,
                CanLearn = function() return true end,
                AddXP = function() return true end,
            },
            BaseService = { Get = function(id) return bases[tostring(id or "")] end },
            SettlementRepository = {
                Load = function() end,
                MarkDirty = function() end,
                Save = function() end,
                State = { bases = bases, facilities = {} },
            },
            ColonyStorageService = {
                DepositProductionItems = function(storageId, items, _, orderId, reason)
                    storageDeposits[#storageDeposits + 1] = {
                        storageId = storageId, items = items, orderId = orderId, reason = reason,
                    }
                    return true
                end,
            },
            WorkInputService = {
                Commit = function(order)
                    order.payload = order.payload or {}
                    order.payload.input = order.payload.input or {}
                    order.payload.input.committed = true
                    return true
                end,
                Cancel = function() return true end,
                RequiresCollection = function() return false end,
            },
            WorkOutputService = {
                EnsureOutputEffect = function(target, op)
                    target.outputEffect = { kind = op, state = "PENDING" }
                    return target.outputEffect
                end,
                FlushAbstractDelivery = function(_, _, effect, items, opts)
                    effect.state = "APPLIED"
                    storageDeposits[#storageDeposits + 1] = {
                        storageId = "auto", items = items, reason = opts and opts.reason or "output",
                    }
                    return true, "COMPLETED"
                end,
                ReleaseOutputCapacity = function() return true end,
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(square, fn)
                        for _, c in ipairs(corpsesBySquare[square and square.key or ""] or {}) do
                            fn(c)
                        end
                    end,
                    Move = function(corpse, destSq, x, y, z)
                        local oldKey = corpse._sqKey
                        if oldKey and corpsesBySquare[oldKey] then
                            for i = #corpsesBySquare[oldKey], 1, -1 do
                                if corpsesBySquare[oldKey][i] == corpse then
                                    table.remove(corpsesBySquare[oldKey], i)
                                end
                            end
                        end
                        corpsesBySquare[destSq.key] = corpsesBySquare[destSq.key] or {}
                        corpsesBySquare[destSq.key][#corpsesBySquare[destSq.key] + 1] = corpse
                        corpse._sqKey = destSq.key
                        movedCorpses[#movedCorpses + 1] = {
                            token = corpse._data.PNC_CorpseHaulToken,
                            deathMarkerId = corpse._data.PNC_DeathMarkerID,
                            isPlayer = corpse._isPlayer == true,
                            x = x, y = y, z = z,
                        }
                        return true
                    end,
                },
            },
        }

        package.preload["PNC/Core/Persistence/PNC_Storage"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end

        local WorldClock = T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_WorldClock.lua")
        WorldClock.SetTestWorldAgeHours(worldHours)
        local Definitions = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
        local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)
        local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
        local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        local Priority = PNC.TaskPriority
        local Effects = T.load("ProjectHoomans", "server", "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
        local WorkZone = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkZoneService.lua")
        local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
        local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
        local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")
        local CorpseService = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")

        -- Register base zone for BuildingService TargetValid
        local CoreZones = require "PsychopatzCore/World/PC_ZoneRegistry"
        CoreZones.register({
            id = "zone:base-scale",
            ownerType = "colony", ownerId = "col-1", type = "base",
            geometry = { levels = { [0] = { rows = { [500] = { 490, 520 } } } } },
            revision = 1,
        })

        -- ---------------------------------------------------------------------------
        -- 1. 60 Colonists (50 Abstract + 10 Live) Contending Over 30 Corpses Atomically
        -- ---------------------------------------------------------------------------
        -- Configure real source & destination regions on base-scale and populate 30
        -- physical corpses so real CorpseHaul AssignTicket resolves valid drop points.
        local srcRows, dstRows = {}, {}
        for y = 100, 103 do srcRows[y] = { 100, 107 } end
        for y = 200, 207 do dstRows[y] = { 200, 207 } end
        bases["base-scale"].corpseHaul = {
            schemaVersion = 1,
            revision = 1,
            sourceRegion = { levels = { [0] = srcRows } },
            destinationRegion = { levels = { [0] = dstRows } },
        }
        for y = 200, 207 do
            for x = 200, 207 do
                makeSquare(x, y, 0)
            end
        end

        for i = 1, 30 do
            local cx = 100 + ((i - 1) % 8)
            local cy = 100 + math.floor((i - 1) / 8)
            local tok = string.format("tok-scale-%02d", i)
            local sq = makeSquare(cx, cy, 0)
            local md = {
                PNC_CorpseHaulVersion = 1,
                PNC_CorpseHaulToken = tok,
                PNC_DeathMarkerID = i == 29 and "death:named:bob" or nil,
            }
            local c = {
                x = cx, y = cy, z = 0, square = sq,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getSquare = function(self) return self.square end,
                getModData = function() return md end,
                isAnimal = function() return false end,
                isPlayer = function() return i == 30 end,
            }
            corpsesBySquare[sq.key] = { c }
            Blackboard.RecordCorpseObserved("base-scale", {
                key = string.format("scale-corpse-%02d", i),
                x = cx, y = cy, z = 0,
                haulToken = tok,
                deathMarkerId = i == 29 and "death:named:bob" or nil,
                isPlayer = i == 30,
            })
        end
        T.equal(#Blackboard.GetKnownCorpses("base-scale"), 30,
            "30 corpses tracked in WorkBlackboard")

        local uniqueClaimed = {}
        local claimCount = 0
        local section1OrderIds = {}
        for i = 1, 60 do
            local npcId = string.format("npc-%02d", i)
            local cands = WorkProvider.GetCandidates(npcId)
            if #cands > 0 then
                local assign = WorkProvider.Assign(cands[1])
                if assign then
                    T.equal(uniqueClaimed[cands[1].claimKey], nil,
                        "zero double-claims across 60 workers for " .. tostring(cands[1].claimKey))
                    uniqueClaimed[cands[1].claimKey] = npcId
                    claimCount = claimCount + 1
                    if assign.orderId then
                        section1OrderIds[#section1OrderIds + 1] = assign.orderId
                    end
                end
            end
        end
        T.equal(claimCount, 30, "exactly 30 of 60 workers atomically claim the 30 unique corpses")
        -- Clean Section 1 durable orders, worker claims, and squares before Section 2
        for i = 1, #section1OrderIds do
            WorkRepository.Remove(section1OrderIds[i])
        end
        Work.ClaimsByWorker = {}
        Work.ClaimsByStation = {}
        for i = 1, 60 do
            local rec = records[string.format("npc-%02d", i)]
            if rec and rec.runtime then rec.runtime.workOrderId = nil end
        end
        squares = {}
        corpsesBySquare = {}
        bases["base-scale"].corpseHaul = nil
        Claims.Reset()

        -- ---------------------------------------------------------------------------
        -- 2. Split-Chunk Load/Unload + 4/tick Drain Budget across 28 MOVE + DISPOSE Corpses
        -- ---------------------------------------------------------------------------
        -- Queue 28 CORPSE_TRANSFER effects: sources in chunk 12:12 (96..103), dumps in chunk 25:25 (200..207)
        local transferOrders = {}
        for i = 1, 28 do
            local sx, sy = 96 + (i - 1) % 8, 96 + math.floor((i - 1) / 8)
            local dx, dy = 200 + (i - 1) % 8, 200 + math.floor((i - 1) / 8)
            local tok = string.format("tok-mv-%02d", i)
            local isNamed = i == 27
            local isPlayer = i == 28
            local ord = {
                id = string.format("work:mv-%02d", i),
                baseId = "base-scale",
                operation = "CORPSE_HAUL",
                status = "WORLD_EFFECT_PENDING",
                priority = 40, requiredWork = 100, progress = 100, revision = 1,
                payload = {
                    haulToken = tok,
                    deathMarkerId = isNamed and "death:colonist:maya" or nil,
                    sourceX = sx, sourceY = sy, sourceZ = 0,
                    dropX = dx, dropY = dy, dropZ = 0,
                },
                worldEffect = {
                    id = "eff:mv:" .. tostring(i),
                    kind = "CORPSE_TRANSFER",
                    state = "PENDING",
                    sourceX = sx, sourceY = sy, sourceZ = 0,
                    destinationX = dx, destinationY = dy, destinationZ = 0,
                    haulToken = tok,
                    deathMarkerId = isNamed and "death:colonist:maya" or nil,
                    isPlayer = isPlayer,
                    createdWorldHours = worldHours,
                },
            }
            transferOrders[i] = ord
            WorkRepository.Put(ord)
        end
        Effects.RebuildIndex()

        -- Phase A: Load ONLY source chunk (12:12) while destination chunk (25:25) stays unloaded!
        for i = 1, 28 do
            local sx, sy = 96 + (i - 1) % 8, 96 + math.floor((i - 1) / 8)
            local sq = makeSquare(sx, sy, 0)
            local isNamed = i == 27
            local isPlayer = i == 28
            local c = {
                _sqKey = sq.key,
                _isPlayer = isPlayer,
                _data = {
                    PNC_CorpseHaulVersion = 1,
                    PNC_CorpseHaulToken = string.format("tok-mv-%02d", i),
                    PNC_DeathMarkerID = isNamed and "death:colonist:maya" or nil,
                },
                getModData = function(s) return s._data end,
                transmitModData = function() end,
                isPlayer = function(s) return s._isPlayer == true end,
            }
            corpsesBySquare[sq.key] = { c }
            loadSquareFn(sq)
        end

        -- In default MOVE mode with unloaded destination, Pump must apply 0 and keep ALL 28 PENDING!
        local splitApplied = Effects.Pump(clock)
        T.equal(splitApplied, 0, "split-chunk MOVE applies 0 when destination chunk is unloaded")
        for i = 1, 28 do
            T.equal(transferOrders[i].worldEffect.state, "PENDING",
                "split-chunk RETRY_WAIT never marks effect APPLIED for order " .. i)
        end

        -- Switch to DISPOSE mode for half the batch (first 10 ordinary corpses -> no dest chunk needed!),
        -- while keeping named (#27) and player (#28) protected!
        CorpseService.SetHaulMode("base-scale", "DISPOSE")
        -- Mark chunk 12:12 dirty again and drain 3 ticks (<= 4 per tick -> max 12 visited, 0 protected disposed!)
        Effects.MarkChunkDirty(96, 96)
        local d1 = Effects.Pump(clock + 1)
        local d2 = Effects.Pump(clock + 2)
        local d3 = Effects.Pump(clock + 3)
        T.truthy(d1 <= 4 and d2 <= 4 and d3 <= 4, "chunk drain strictly obeys <= 4 effects/tick budget")
        T.equal(d1 + d2 + d3, 12, "3 ticks in DISPOSE mode dispose 12 ordinary zombies without destination chunk")
        for _, disp in ipairs(disposedCorpses) do
            T.equal(disp.isClient, false, "DISPOSE uses removeCorpse(corpse, false) for MP broadcast")
            T.equal(disp.body._data.PNC_DeathMarkerID, nil, "HARD SAFETY: no named NPC corpse ever disposed")
            T.equal(disp.body._isPlayer, false, "HARD SAFETY: no player corpse ever disposed")
        end

        -- Now load destination chunk (25:25) and switch back to MOVE -> remaining 16 (incl. named + player) drain at <= 4/tick!
        CorpseService.SetHaulMode("base-scale", "MOVE")
        for i = 1, 28 do
            local dx, dy = 200 + (i - 1) % 8, 200 + math.floor((i - 1) / 8)
            local dsq = makeSquare(dx, dy, 0)
            loadSquareFn(dsq)
        end
        local totalMovedDrained = 0
        for tick = 1, 10 do
            local a = Effects.Pump(clock + 10 + tick)
            T.truthy(a <= 4, "MOVE chunk drain tick " .. tick .. " respects <= 4/tick")
            totalMovedDrained = totalMovedDrained + a
            if Effects.Runtime.dirtyChunkCount == 0 then break end
        end
        T.equal(totalMovedDrained, 16, "all remaining 16 corpses (including named NPC & player) moved")
        for i = 1, 28 do
            T.equal(transferOrders[i].worldEffect, nil,
                "all 28 resolved CORPSE_TRANSFER effects pruned from ModData")
        end

        -- Verify named NPC & player corpses were MOVED cleanly
        local sawNamedMoved, sawPlayerMoved = false, false
        for _, m in ipairs(movedCorpses) do
            if m.deathMarkerId == "death:colonist:maya" then sawNamedMoved = true end
            if m.isPlayer == true then sawPlayerMoved = true end
        end
        T.equal(sawNamedMoved, true, "named NPC corpse moved intact to dump")
        T.equal(sawPlayerMoved, true, "player corpse moved intact to dump")

        -- ---------------------------------------------------------------------------
        -- 3. WorldAgeHours Time Leap (Frozen Wall Clock) + Decay Expiry
        -- ---------------------------------------------------------------------------
        Work.CompletionHandlers["CRAFT"] = function()
            return true
        end
        local abstractCraft = {
            id = "work:leap-craft", baseId = "base-scale", colonyId = "col-1", factionId = "fac-1",
            operation = "CRAFT", status = "WORKING", workerId = "npc-15",
            executionMode = "ABSTRACT", requiredWork = 250, progress = 0,
            lastAbstractAt = clock, lastAbstractHours = worldHours,
            revision = 1, createdAt = clock,
        }
        WorkRepository.Put(abstractCraft)
        Work.ClaimsByWorker["npc-15"] = abstractCraft.id

        -- Leap +2.0 in-game hours with wall clock STILL frozen at 50000ms!
        worldHours = worldHours + 2.0
        WorldClock.SetTestWorldAgeHours(worldHours)
        Work.Internal.ProcessOrder(abstractCraft, clock)
        T.equal(abstractCraft.status, "COMPLETED",
            "2.0h WorldAgeHours time leap completes 250-work abstract order with frozen wall clock")

        -- Decay expiry (+220h leap) drops stale corpse transfer
        local staleCorpse = {
            id = "work:stale-decay", baseId = "base-scale", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100, revision = 1,
            payload = { haulToken = "tok-stale", sourceX = 700, sourceY = 700, sourceZ = 0, dropX = 710, dropY = 710, dropZ = 0 },
            worldEffect = {
                id = "eff:stale", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 700, sourceY = 700, sourceZ = 0, destinationX = 710, destinationY = 710, destinationZ = 0,
                haulToken = "tok-stale", createdWorldHours = worldHours,
            },
        }
        WorkRepository.Put(staleCorpse)
        worldHours = worldHours + 220.0
        WorldClock.SetTestWorldAgeHours(worldHours)
        Effects.RebuildIndex()
        Effects.Reconcile(clock, nil, 4, true)
        T.equal(staleCorpse.status, "CANCELLED", "stale corpse transfer decays via WorldAgeHours")
        T.equal(staleCorpse.worldEffect, nil, "decayed corpse effect pruned from ModData")

        -- ---------------------------------------------------------------------------
        -- 4. Player-Conflict Resolution Across All 4 Domains
        -- ---------------------------------------------------------------------------
        -- 4a. Burned corpse (source loaded, corpse missing in DISPOSE mode -> TERMINAL_DROP)
        CorpseService.SetHaulMode("base-scale", "DISPOSE")
        makeSquare(600, 600, 0) -- empty square (player burned corpse)
        local burnedOrder = {
            id = "work:burned", baseId = "base-scale", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100, revision = 1,
            payload = { haulToken = "tok-burned", sourceX = 600, sourceY = 600, sourceZ = 0, dropX = 610, dropY = 610, dropZ = 0 },
            worldEffect = {
                id = "eff:burned", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 600, sourceY = 600, sourceZ = 0, destinationX = 610, destinationY = 610, destinationZ = 0,
                haulToken = "tok-burned", createdWorldHours = worldHours,
            },
        }
        WorkRepository.Put(burnedOrder)
        Effects.RebuildIndex()
        Effects.Reconcile(clock, nil, 4, true)
        T.equal(burnedOrder.status, "CANCELLED", "player-burned corpse terminates cleanly")
        T.equal(burnedOrder.worldEffect, nil, "burned corpse effect pruned")

        -- 4b. Chopped tree (player already removed tree -> idempotent APPLIED; replaced tree -> CONFLICT)
        PNC.LumberService = {
            Data = { trees = {} }, Runtime = { claims = {} },
            Internal = {
                Now = function() return clock end, MarkDirty = function() end,
                Integer = function(v) return math.floor(tonumber(v) or 0) end,
                ZoneContains = function() return true end,
                ZoneBounds = function() return { minX = 0, maxX = 10, minY = 0, maxY = 10, minZ = 0 } end,
                EnsureZoneRuntime = function() end,
            },
        }
        PNC.LumberWorkAdapter = { Internal = { Service = PNC.LumberService, WorldEffects = Effects } }
        T.load("ProjectHoomans", "server", "PNC/Lumber/LumberService/PNC_LumberService_Trees_Access.lua")
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberWorkAdapter_WorldEffects.lua")

        makeSquare(620, 620, 0) -- tree already chopped by player
        local choppedTree = {
            key = "620:620:0", x = 620, y = 620, z = 0, status = "DEPLETED", signature = "4:3",
            worldEffect = { id = "tree:chopped", kind = "TREE_REMOVE", state = "PENDING", x = 620, y = 620, z = 0, signature = "4:3" },
        }
        makeSquare(621, 621, 0, { tree = { getSize = function() return 1 end, getLogYield = function() return 1 end } })
        local replacedTree = {
            key = "621:621:0", x = 621, y = 621, z = 0, status = "DEPLETED", signature = "4:3",
            worldEffect = { id = "tree:replaced", kind = "TREE_REMOVE", state = "PENDING", x = 621, y = 621, z = 0, signature = "4:3" },
        }
        PNC.LumberService.Data.trees["620:620:0"] = choppedTree
        PNC.LumberService.Data.trees["621:621:0"] = replacedTree
        Effects.RebuildIndex()
        local treeRes = Effects.Reconcile(clock, nil, 4, true)
        T.equal(treeRes, 1, "player-chopped tree resolves idempotently as APPLIED")
        T.equal(choppedTree.worldEffect, nil, "chopped tree effect pruned")
        T.equal(replacedTree.status, "INVALID", "player-replaced tree marks INVALID conflict")
        T.equal(replacedTree.worldEffect, nil, "replaced tree conflict pruned")

        -- 4c. Built-over tile (BUILD_OBJECT_SPAWN -> TERMINAL_DROP + 100% material refund)
        PNC.BuildRecipeCatalog = {
            Get = function() return { objectInfoName = "Crate", sprite = "carpentry_01_16", xpAwards = {} } end,
        }
        package.preload["PNC/Core/Settlement/PNC_BuildingFootprint"] = function()
            return { FromObjectInfo = function(_, _, x, y, z) return { { x = x, y = y, z = z } } end, AllInside = function() return true end }
        end
        package.preload["PNC/Core/Settlement/PNC_BuildingQueueCollision"] = function()
            return { FootprintForBlueprint = function() return {} end, Find = function() return nil end }
        end
        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Placement.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Lifecycle.lua")

        local blockedBuild = {
            id = "work:built-over", baseId = "base-scale", workerId = "npc-01",
            operation = "BUILD_OBJECT", status = "WORKING", requiredWork = 100, progress = 100, revision = 1,
            payload = {
                storageId = "stor-scale",
                materialRequirements = { { fullType = "Base.Plank", amount = 8 } },
                blueprint = { objectInfoName = "Crate", sprite = "carpentry_01_16", x = 500, y = 500, z = 0 },
            },
        }
        WorkRepository.Put(blockedBuild)
        PNC.BuildingServiceInternal.Complete(blockedBuild)
        makeSquare(500, 500, 0, { solid = true }) -- player built over tile!
        local depBeforeBuild = #storageDeposits
        Effects.RebuildIndex()
        Effects.Reconcile(clock, nil, 4, true)
        T.equal(blockedBuild.status, "CANCELLED", "built-over tile cancels build cleanly")
        T.equal(blockedBuild.worldEffect, nil, "built-over effect pruned")
        T.equal(storageDeposits[depBeforeBuild + 1].items[1].quantity, 8,
            "built-over conflict refunds 100% materials")

        -- 4d. Plowed plot (already plowed by player -> idempotent APPLIED + bundled seed) & blocked plot -> seed refund
        local sfPlants = {}
        SFarmingSystem = {
            instance = {
                getLuaObjectAt = function(_, x, y, z) return sfPlants[sqKey(x, y, z)] end,
                plow = function(_, sq)
                    sfPlants[sq.key] = { state = "plow", seed = function(s, c) s.state = "seeded"; s.typeOfSeed = c end, water = function(s) s.waterLvl = 100 end, saveData = function() end }
                    return sfPlants[sq.key]
                end,
            },
        }
        PNC.Farming = {
            SCHEMA_VERSION = 1, NormalizeCrop = function(c) return c end,
            NormalizePolicy = function() return { autoPlow = true, autoPlant = true, autoWater = true, autoHarvest = true } end,
            ZoneInfo = function(a)
                local b = a.bounds or a.region or a
                return true, nil, { minX = b.minX, maxX = b.maxX, minY = b.minY, maxY = b.maxY, z = b.z or 0 }
            end,
        }
        PNC.FarmingCatalog = { Get = function() return { typeOfSeed = "Cabbages", seedTypes = { "Base.CabbageSeed" } } end }
        PNC.PZFarmingAdapter = { FindSeed = function() return "s1" end, FindWater = function() return { item = {} } end, CanPlowSquare = function(sq) return not sq:isSolid() end }
        PNC.SupplyInventory = { RemoveCoreItemIds = function() return true end }
        PNC.FarmingService = { Internal = {} }
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Zones.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Snapshots.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_AbstractTicks.lua")

        local conflictFarm = PNC.FarmingService.CreateZone({
            id = "farm:conflict", baseId = "base-scale", minX = 650, maxX = 651, minY = 650, maxY = 650, z = 0, desiredCrop = "Cabbages",
        })
        PNC.FarmingService.TickAbstract(records["npc-01"], nil, conflictFarm) -- queues FARM_PLOW (650,650)
        PNC.FarmingService.TickAbstract(records["npc-01"], nil, conflictFarm) -- queues FARM_PLOW (651,650)
        -- Player already plowed (650,650), and built solid wall on (651,650)!
        makeSquare(650, 650, 0)
        sfPlants[sqKey(650, 650, 0)] = { state = "plow", seed = function(s, c) s.state = "seeded"; s.typeOfSeed = c end, water = function(s) s.waterLvl = 100 end, saveData = function() end }
        makeSquare(651, 650, 0, { solid = true })
        local depBeforeFarm = #storageDeposits
        Effects.RebuildIndex()
        local farmApplied = Effects.Reconcile(clock, nil, 4, true)
        T.equal(farmApplied, 1, "already-plowed plot applies idempotently with bundled seed")
        T.equal(sfPlants[sqKey(650, 650, 0)].state, "seeded", "already-plowed plot receives bundled seed")
        T.equal(#conflictFarm.worldEffects, 0, "both applied and blocked FARM_PLOW effects pruned")
        T.equal(storageDeposits[depBeforeFarm + 1].reason, "farm_plow_conflict_refund",
            "blocked farm plot refunds bundled seed")

        -- ---------------------------------------------------------------------------
        -- 5. P1..P4 Preemption Verification + Zero Legacy Duplicate Providers
        -- ---------------------------------------------------------------------------
        local p3Active = { taskId = "work:p3", precedence = "HIGH_WORK", workPriority = 3, urgency = 0.9, phase = "WORKING" }
        local p1Challenger = { taskId = "work:p1", precedence = "NORMAL_WORK", workPriority = 1, urgency = 0.2 }
        local canPreempt, preemptWhy = Priority.CanPreempt(p3Active, p1Challenger)
        T.equal(canPreempt, true, "P1 preempts P3 across autonomous colony work bands")
        T.equal(preemptWhy, "HIGHER_WORK_PRIORITY", "preemption reports HIGHER_WORK_PRIORITY")

        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberExecutor.lua")
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingExecutor.lua")
        T.equal(PNC.Tasking.Providers.farming, nil, "0 legacy farming Tasking provider")
        T.equal(PNC.Tasking.Providers.lumber, nil, "0 legacy lumber Tasking provider")
        T.equal(PNC.Tasking.Providers.fishing, nil, "0 legacy fishing Tasking provider")

        WorldClock.SetTestWorldAgeHours(nil)
    end)

    T.test("w0_work_unblock", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 10000
        local serial = 0
        local squares = {}
        local corpsesBySquare = {}
        local movedCorpses = {}
        local emittedEvents = {}
        local dirtyCount = 0

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        local function sqKey(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        local function makeSquare(x, y, z)
            local key = sqKey(x, y, z)
            local sq = {
                x = x, y = y, z = z, key = key,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isFree = function() return true end,
            }
            squares[key] = sq
            return sq
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Events = { emit = function() end },
            Util = require "PsychopatzCore/Collections/PC_Util",
        }

        Events = {
            OnTick = { Add = function() end },
            LoadGridsquare = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
        }

        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end

        local records = {
            ["npc-1"] = {
                id = "npc-1",
                name = "Worker One",
                alive = true,
                ownerId = "player-1",
                ownerUsername = "player-1",
                recordRevision = 1,
                x = 10, y = 10, z = 0,
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                jobPriorities = { CorpseHaul = 3, Constructor = 3 },
                allowedJobs = { CorpseHaul = true, Constructor = true },
                runtime = {},
            },
        }

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_ROAM = "roam",
            },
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
            EventTypes = {},
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                ForEach = function(cb)
                    for _, rec in pairs(records) do cb(rec) end
                end,
                MarkDirty = function(record)
                    record.recordRevision = (tonumber(record.recordRevision) or 0) + 1
                    dirtyCount = dirtyCount + 1
                end,
            },
            SettlementRepository = {
                Load = function() end,
                State = { bases = { ["base-1"] = { id = "base-1" } }, facilities = {} },
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(square, fn)
                        local list = corpsesBySquare[square and square.key or ""] or {}
                        for _, corpse in ipairs(list) do fn(corpse) end
                    end,
                    Move = function(corpse, destSquare, x, y, z)
                        local oldKey = corpse._sqKey
                        if oldKey and corpsesBySquare[oldKey] then
                            local oldList = corpsesBySquare[oldKey]
                            for i = #oldList, 1, -1 do
                                if oldList[i] == corpse then
                                    table.remove(oldList, i)
                                end
                            end
                        end
                        local newKey = destSquare.key
                        corpsesBySquare[newKey] = corpsesBySquare[newKey] or {}
                        corpsesBySquare[newKey][#corpsesBySquare[newKey] + 1] = corpse
                        corpse._sqKey = newKey
                        corpse.x, corpse.y, corpse.z = x, y, z
                        movedCorpses[#movedCorpses + 1] = {
                            token = corpse._data.PNC_CorpseHaulToken,
                            x = x, y = y, z = z,
                        }
                        return true
                    end,
                },
            },
        }

        package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                validate = function(g) return true, nil, g end,
                bounds = function() return { minX = 0, maxX = 20, minY = 0, maxY = 20, minZ = 0 } end,
                containsPoint = function() return true end,
            }
        end
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { register = function() end, unregister = function() end, get = function() return nil end }
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
        local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)

        local WorldEffects = T.load("ProjectHoomans", "server",
            "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
        local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        local Priority = PNC.TaskPriority

        -- ---------------------------------------------------------------------------
        -- 1. WorkRepository.Revision monotonicity
        -- ---------------------------------------------------------------------------
        local rev0 = WorkRepository.Revision
        T.truthy(rev0 >= 1, "Import initializes monotonic WorkRepository.Revision")
        WorkRepository.Put({
            id = "work:rev-test",
            operation = "CONSTRUCT",
            status = "WAITING_FOR_WORKER",
            priority = 60,
            createdAt = clock,
        })
        local rev1 = WorkRepository.Revision
        T.truthy(rev1 > rev0, "WorkRepository.Put increments Revision")
        T.equal(WorkRepository.State.revision, rev1, "State.revision mirrors Revision")
        WorkRepository.MarkDirty()
        local rev2 = WorkRepository.Revision
        T.truthy(rev2 > rev1, "WorkRepository.MarkDirty increments Revision")
        WorkRepository.Remove("work:rev-test")
        local rev3 = WorkRepository.Revision
        T.truthy(rev3 > rev2, "WorkRepository.Remove increments Revision")

        -- ---------------------------------------------------------------------------
        -- 2. Strict 3-state WorldEffectService + CorpseHaul deferredWait fix
        -- ---------------------------------------------------------------------------
        local completedOrders = {}
        PNC.WorkService = {
            Commands = {
                CompleteDeferred = function(orderId)
                    local ord = WorkRepository.Get(orderId)
                    if not ord then return false, "ORDER_NOT_FOUND" end
                    ord.status = "COMPLETED"
                    completedOrders[orderId] = true
                    WorkRepository.MarkDirty()
                    return true, "COMPLETED"
                end,
                ReleaseWorker = function() return true end,
                Cancel = function(orderId)
                    local ord = WorkRepository.Get(orderId)
                    if ord then ord.status = "CANCELLED" end
                    return true
                end,
            },
            Queries = {
                Get = function(id) return WorkRepository.Get(id) end,
                List = function()
                    local list = {}
                    for _, o in pairs(WorkRepository.State.byId) do list[#list + 1] = o end
                    return list
                end,
                CanAssign = function() return true end,
            },
            RegisterTargetProvider = function() end,
            RegisterExecution = function() end,
            RegisterAbstractExecution = function() end,
            RegisterCompletion = function() end,
            RegisterCompletionRecovery = function() end,
            RegisterReconciler = function() end,
        }

        local CorpseService = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_CorpseHaulService.lua")

        T.equal(CorpseService.MAX_PENDING_CORPSE_ORDERS_PER_BASE, 4,
            "MAX_PENDING_CORPSE_ORDERS_PER_BASE raised from 1 to 4")

        -- Build an order whose source & destination squares are unloaded.
        local waitOrder = {
            id = "work:10",
            baseId = "base-1",
            operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING",
            phase = "WORLD_EFFECT_PENDING",
            priority = 40,
            requiredWork = 100,
            progress = 100,
            createdAt = clock,
            payload = {
                haulToken = "tok-10",
                sourceX = 100, sourceY = 200, sourceZ = 0,
                dropX = 110, dropY = 210, dropZ = 0,
            },
            worldEffect = {
                id = "eff:10",
                kind = "CORPSE_TRANSFER",
                state = "PENDING",
                sourceX = 100, sourceY = 200, sourceZ = 0,
                destinationX = 110, destinationY = 210, destinationZ = 0,
                haulToken = "tok-10",
                nextRetryAt = 0,
            },
        }
        WorkRepository.Put(waitOrder)
        WorldEffects.RebuildIndex()

        local appliedUnloaded, visitedUnloaded = WorldEffects.Reconcile(clock, nil, 8)
        T.equal(appliedUnloaded, 0, "unloaded CORPSE_TRANSFER must not report applied")
        T.equal(visitedUnloaded, 1, "unloaded CORPSE_TRANSFER was visited")
        T.equal(waitOrder.worldEffect.state, "PENDING",
            "deferredWait RETRY_WAIT must NEVER overwrite effect.state to APPLIED")
        T.equal(waitOrder.worldEffect.waitReason, "SOURCE_CHUNK_LOADING",
            "waitReason preserves unloaded source chunk reason")

        -- Also verify legacy (true, 'WORLD_EFFECT_PENDING') safeguard in applyEntry
        local legacyWaitOwner = {
            id = "legacy:wait",
            worldEffect = {
                id = "eff:legacy-wait",
                kind = "LEGACY_WAIT_TEST",
                state = "PENDING",
                x = 5, y = 5, z = 0,
                nextRetryAt = 0,
            },
        }
        WorldEffects.RegisterProvider("LEGACY_WAIT_PROV", {
            List = function() return { legacyWaitOwner } end,
            GetOwnerID = function(o) return o.id end,
            GetEffects = function(o) return { o.worldEffect } end,
        })
        WorldEffects.Register("LEGACY_WAIT_TEST", {
            Apply = function() return true, "WORLD_EFFECT_PENDING" end,
        })
        WorldEffects.RebuildIndex()
        WorldEffects.Reconcile(clock, nil, 8)
        T.equal(legacyWaitOwner.worldEffect.state, "PENDING",
            "legacy (true, WORLD_EFFECT_PENDING) handler must never be marked APPLIED")

        -- ---------------------------------------------------------------------------
        -- 3. Legacy zombified work:12 self-repair & completion + pendingCorpseOrderCount
        -- ---------------------------------------------------------------------------
        local zombieOrder = {
            id = "work:12",
            baseId = "base-1",
            operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING",
            phase = "WORLD_EFFECT_PENDING",
            priority = 40,
            requiredWork = 100,
            progress = 100,
            createdAt = clock,
            payload = {
                haulToken = "tok-12",
                sourceX = 50, sourceY = 60, sourceZ = 0,
                dropX = 70, dropY = 80, dropZ = 0,
            },
            worldEffect = {
                id = "eff:12",
                kind = "CORPSE_TRANSFER",
                state = "APPLIED", -- Legacy zombified corruption!
                sourceX = 50, sourceY = 60, sourceZ = 0,
                destinationX = 70, destinationY = 80, destinationZ = 0,
                haulToken = "tok-12",
            },
        }
        WorkRepository.Put(zombieOrder)

        -- WORLD_EFFECT_PENDING orders must not consume pendingCorpseOrderCount
        T.equal(CorpseService.Internal.pendingCorpseOrderCount("base-1"), 0,
            "pendingCorpseOrderCount excludes WORLD_EFFECT_PENDING orders")

        -- RebuildIndex must self-repair work:12
        WorldEffects.RebuildIndex()
        T.equal(zombieOrder.worldEffect.state, "PENDING",
            "RebuildIndex self-repairs zombified effect.state=APPLIED back to PENDING")
        T.equal(zombieOrder.worldEffect.waitReason, "LEGACY_ZOMBIE_EFFECT_REPAIRED",
            "RebuildIndex records LEGACY_ZOMBIE_EFFECT_REPAIRED")

        -- Load both source and destination squares with the corpse at source
        local srcSq = makeSquare(50, 60, 0)
        local dstSq = makeSquare(70, 80, 0)
        local corpseData = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok-12" }
        local corpse = {
            _sqKey = srcSq.key,
            _data = corpseData,
            x = 50, y = 60, z = 0,
            getModData = function() return corpseData end,
            transmitModData = function() end,
        }
        corpsesBySquare[srcSq.key] = { corpse }

        clock = clock + 5000
        local appliedRepaired = WorldEffects.Reconcile(clock, nil, 8, true)
        T.equal(appliedRepaired, 1, "repaired work:12 applies once squares are loaded")
        T.equal(zombieOrder.status, "COMPLETED", "repaired work:12 completes")
        T.equal(zombieOrder.worldEffect, nil,
            "completed work:12 prunes APPLIED effect from ModData")
        T.equal(#movedCorpses, 1, "corpse physically moved to destination")
        T.equal(movedCorpses[1].x, 70, "corpse destination X matches")

        -- Verify CorpseHaulService active reconciliation also repairs a legacy zombie
        local zombieOrder2 = {
            id = "work:13",
            baseId = "base-1",
            operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING",
            phase = "WORLD_EFFECT_PENDING",
            priority = 40,
            requiredWork = 100,
            progress = 100,
            createdAt = clock,
            payload = {
                haulToken = "tok-13",
                sourceX = 51, sourceY = 61, sourceZ = 0,
                dropX = 71, dropY = 81, dropZ = 0,
            },
            worldEffect = {
                id = "eff:13",
                kind = "CORPSE_TRANSFER",
                state = "APPLIED",
                sourceX = 51, sourceY = 61, sourceZ = 0,
                destinationX = 71, destinationY = 81, destinationZ = 0,
                haulToken = "tok-13",
            },
        }
        WorkRepository.Put(zombieOrder2)
        CorpseService.Internal.reconcileActiveOrders(clock + 100, true, "base-1")
        T.equal(zombieOrder2.worldEffect.state, "PENDING",
            "CorpseHaulService active reconciliation also self-repairs zombified order")

        -- Verify numericKeys (PCUtil.sort replacement) sorts numerically
        local sortedNums = CorpseService.Internal.forEachRegionTile and (function()
            local seen = {}
            CorpseService.Internal.forEachRegionTile({
                levels = {
                    [10] = { rows = { [20] = { 1, 1 }, [2] = { 1, 1 } } },
                    [2] = { rows = { [1] = { 1, 1 } } },
                },
            }, function(x, y, z)
                seen[#seen + 1] = tostring(z) .. ":" .. tostring(y)
            end)
            return seen
        end)()
        T.equal(sortedNums[1], "2:1", "numericKeys sorts z numerically (2 before 10)")
        T.equal(sortedNums[2], "10:2", "numericKeys sorts y numerically (2 before 20)")
        T.equal(sortedNums[3], "10:20", "numericKeys includes y=20 last")

        -- ---------------------------------------------------------------------------
        -- 4. WORK_POLICY_CHANGED wakeup + P1..P4 autonomous work priority precedence
        -- ---------------------------------------------------------------------------
        local WorkProvider = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider.lua")

        -- Put two autonomous orders: CONSTRUCT with higher raw order.priority (70)
        -- and CORPSE_HAUL with lower raw order.priority (40), plus one manual forced order.
        local constructOrder = {
            id = "work:construct-1",
            baseId = "base-1",
            operation = "CONSTRUCT",
            status = "WAITING_FOR_WORKER",
            priority = 70,
            revision = 1,
            createdAt = 100,
        }
        local haulOrder = {
            id = "work:haul-1",
            baseId = "base-1",
            operation = "CORPSE_HAUL",
            status = "WAITING_FOR_WORKER",
            priority = 40,
            revision = 1,
            createdAt = 200,
        }
        WorkRepository.Put(constructOrder)
        WorkRepository.Put(haulOrder)

        -- Initially both are P3 -> higher raw order.priority (CONSTRUCT 70) wins.
        local candsInitial = WorkProvider.GetCandidates("npc-1")
        local constructCand, haulCand
        for _, c in ipairs(candsInitial) do
            if c.taskId == "work:construct-1" then constructCand = c end
            if c.taskId == "work:haul-1" then haulCand = c end
        end
        T.equal(constructCand.precedence, "NORMAL_WORK",
            "autonomous CONSTRUCT order uses NORMAL_WORK band")
        T.equal(haulCand.precedence, "NORMAL_WORK",
            "autonomous CORPSE_HAUL order uses NORMAL_WORK band")
        T.truthy(Priority.Compare(constructCand, haulCand) > 0,
            "at equal P3, higher order.priority breaks ties")

        -- Wire ColonyManagement_ColonistActions and raise CorpseHaul to P1!
        PNC.ColonyManagement = {
            Internal = { owned = function() return true end },
        }
        local Management = T.load("ProjectHoomans", "server",
            "PNC/Colony/ColonyManagement/PNC_ColonyManagement_ColonistActions.lua")

        Tasking.Events.Subscribe("WORK_POLICY_CHANGED", function(ev)
            emittedEvents[#emittedEvents + 1] = ev
        end, "w0_test")

        local setOk, setMsg = Management.Internal.setJobPermission({ id = "player-1" }, {
            npcID = "npc-1", job = "CorpseHaul", priority = 1,
        })
        T.equal(setOk, true, "setJobPermission succeeds for CorpseHaul=P1")
        T.equal(setMsg, "JOB_ENABLED", "setJobPermission returns JOB_ENABLED")
        T.equal(#emittedEvents, 1, "setJobPermission emits WORK_POLICY_CHANGED")
        T.equal(emittedEvents[1].npcId, "npc-1", "WORK_POLICY_CHANGED targets npc-1")
        T.equal(Tasking.Inbox.Count(), 1, "WORK_POLICY_CHANGED enqueues NPC for reevaluation")

        -- Now P1 CorpseHaul (order.priority 40) MUST beat P3 Construct (order.priority 70)
        local candsAfter = WorkProvider.GetCandidates("npc-1")
        constructCand, haulCand = nil, nil
        for _, c in ipairs(candsAfter) do
            if c.taskId == "work:construct-1" then constructCand = c end
            if c.taskId == "work:haul-1" then haulCand = c end
        end
        T.equal(haulCand.workPriority, 1, "CorpseHaul candidate carries P1")
        T.equal(constructCand.workPriority, 3, "Construct candidate carries P3")
        T.truthy(Priority.Compare(haulCand, constructCand) > 0,
            "P1 CorpseHaul beats P3 Construct regardless of order.priority")

        -- Even against a legacy HIGH_WORK candidate at P3, P1 beats & preempts it!
        local legacyHighP3 = {
            taskId = "legacy:high-p3",
            precedence = "HIGH_WORK",
            workPriority = 3,
            urgency = 0.95,
            phase = "WORKING",
        }
        T.truthy(Priority.Compare(haulCand, legacyHighP3) > 0,
            "P1 NORMAL_WORK beats P3 HIGH_WORK")
        local canPreempt, preemptReason = Priority.CanPreempt(legacyHighP3, haulCand)
        T.equal(canPreempt, true, "P1 colony work preempts P3 HIGH_WORK")
        T.equal(preemptReason, "HIGHER_WORK_PRIORITY",
            "preempt reason is HIGHER_WORK_PRIORITY")

        -- Manual/FORCED_ORDER still outranks P1 autonomous work
        local forcedOrder = {
            id = "work:forced-1",
            baseId = "base-1",
            operation = "CONSTRUCT",
            status = "WAITING_FOR_WORKER",
            priority = 90,
            manual = true,
            revision = 1,
            createdAt = 300,
        }
        WorkRepository.Put(forcedOrder)
        local candsWithForced = WorkProvider.GetCandidates("npc-1")
        local forcedCand
        for _, c in ipairs(candsWithForced) do
            if c.taskId == "work:forced-1" then forcedCand = c end
        end
        T.equal(forcedCand.precedence, "FORCED_ORDER",
            "manual/priority>=90 order keeps FORCED_ORDER precedence")
        T.truthy(Priority.Compare(forcedCand, haulCand) > 0,
            "FORCED_ORDER still outranks autonomous P1 work")

        -- Verify WORK_POLICY_CHANGED bypasses UNCHANGED_STATE_SKIPPED within 1500ms
        records["npc-1"].runtime._lastTaskDecisionSig = "stale-or-matching"
        records["npc-1"].runtime._lastTaskDecisionAt = clock
        Tasking.Commands.Reevaluate("npc-1", "WORK_POLICY_CHANGED", {
            type = "WORK_POLICY_CHANGED", cause = "WORK_POLICY_CHANGED",
        })
        local diag = Tasking.Diagnostics.byNPC["npc-1"]
        T.truthy(diag and diag.lastReason ~= "UNCHANGED_STATE_SKIPPED",
            "WORK_POLICY_CHANGED invalidates unchanged-state skip immediately")
    end)

    T.test("w2_work_giver_blackboard", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 5000
        local serial = 0
        local idleSkipCount = 0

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

        Events = {
            OnTick = { Add = function() end },
            LoadGridsquare = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
        }

        local records = {
            ["npc-1"] = {
                id = "npc-1",
                alive = true,
                homeBaseId = "base-1",
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                jobPriorities = {
                    CorpseHaul = 1,
                    Farmer = 2,
                    Lumber = 3,
                    Fishing = 4,
                    Constructor = 3,
                },
                runtime = {},
            },
            ["npc-2"] = {
                id = "npc-2",
                alive = true,
                homeBaseId = "base-1",
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                jobPriorities = {
                    CorpseHaul = 1,
                    Farmer = 2,
                    Lumber = 3,
                    Fishing = 4,
                    Constructor = 3,
                },
                runtime = {},
            },
        }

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
            EventTypes = {},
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
            },
            SettlementRepository = {
                Load = function() end,
                State = { bases = { ["base-1"] = { id = "base-1" } }, facilities = {} },
            },
        }

        package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
        local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)
        local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
        local WorkZone = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkZoneService.lua")
        local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
        local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
        local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")

        -- ---------------------------------------------------------------------------
        -- 1. WorkZoneService_Dispatch + WorkPolicy.WorkServicePriority + Definitions.PRIORITY
        -- ---------------------------------------------------------------------------
        T.equal(PNC.WorkDefinitions.PRIORITY.NORMAL_WORK, 40, "WorkDefinitions.PRIORITY.NORMAL_WORK exists")
        T.equal(PNC.WorkDefinitions.PRIORITY.FORCED_ORDER, 90, "WorkDefinitions.PRIORITY.FORCED_ORDER exists")
        T.equal(PNC.WorkDefinitions.JobForOperation("FARMING"), "Farmer", "JobForOperation maps FARMING -> Farmer")
        T.equal(Policy.WorkServicePriority(records["npc-1"], "CorpseHaul"), 70, "P1 maps to WorkServicePriority 70")
        T.equal(Policy.WorkServicePriority(records["npc-1"], "Fishing"), 30, "P4 maps to WorkServicePriority 30")

        -- Register a 19x19 = 361-tile farming zone on WorkZoneService
        local bigZone = WorkZone.CreateZone({
            id = "zone:farm:big",
            operation = "FARMING",
            baseId = "base-1",
            colonyId = "col-1",
            bounds = { minX = 0, maxX = 18, minY = 0, maxY = 18, z = 0 },
        })
        T.truthy(bigZone, "361-tile farming zone created")
        local mode1, prio1, tier1 = WorkZone.ResolveDispatchMode(bigZone, records["npc-1"])
        T.equal(mode1, "NORMAL_WORK", "ResolveDispatchMode returns NORMAL_WORK for enabled Farmer")
        T.equal(prio1, 60, "P2 Farmer maps to priority 60 via real WorkPolicy.WorkServicePriority")
        T.equal(tier1, 2, "ResolveDispatchMode returns P2 workPriority tier")

        -- ---------------------------------------------------------------------------
        -- 2. WorkBlackboard <= 64 tiles/slice on a 361-tile zone + 0 idle scans
        -- ---------------------------------------------------------------------------
        T.equal(Blackboard.IsDirty("base-1", "FARMING"), true,
            "CreateZone automatically marks base-1 FARMING dirty")

        local totalVisited = 0
        local sliceCounts = {}
        for slice = 1, 10 do
            local scanned, done = Blackboard.ScanZoneSlice("base-1", "FARMING", "zone:farm:big",
                function() return nil end, 128) -- even requesting 128 must clamp to 64!
            sliceCounts[slice] = scanned
            totalVisited = totalVisited + scanned
            T.truthy(scanned <= 64, "slice " .. slice .. " never exceeds 64 tiles (got " .. scanned .. ")")
            if done then break end
        end
        T.equal(#sliceCounts, 6, "361-tile zone finishes in 6 slices (5x64 + 41)")
        T.equal(sliceCounts[1], 64, "slice 1 scans 64 tiles")
        T.equal(sliceCounts[6], 41, "slice 6 scans remaining 41 tiles")
        T.equal(totalVisited, 361, "all 361 tiles covered across slices")
        T.equal(Blackboard.IsDirty("base-1", "FARMING"), false,
            "FARMING board clears dirty once full scan pass completes")

        -- Idle scan must visit 0 tiles!
        local idleScanned, idleDone = Blackboard.ScanZoneSlice("base-1", "FARMING", "zone:farm:big",
            function() error("idle board must never invoke visitor") end, 64)
        T.equal(idleScanned, 0, "clean board performs 0 tile scans")
        T.equal(idleDone, true, "clean board immediately returns complete")

        -- ---------------------------------------------------------------------------
        -- 3. Bounded 128-entry Known-Corpse Ledger per base
        -- ---------------------------------------------------------------------------
        for i = 1, 140 do
            Blackboard.RecordCorpseObserved("base-1", {
                key = string.format("corpse:%03d", i),
                x = i, y = 10, z = 0,
                haulToken = "tok-" .. i,
            })
        end
        local knownCorpses = Blackboard.GetKnownCorpses("base-1")
        T.equal(#knownCorpses, 128, "Known-Corpse ledger caps strictly at 128 entries per base")
        -- Oldest 12 (001..012) evicted; 013..140 retained
        T.equal(knownCorpses[1].key, "corpse:013", "FIFO eviction keeps newest 128 corpses")

        -- Clear dirty before testing O(1) idle WorkService.Tick
        Blackboard.ClearDirty("base-1", "CORPSE_HAUL")
        T.equal(Blackboard.HasAnyDirty(), false, "all boards clean")

        -- ---------------------------------------------------------------------------
        -- 4. O(1) Idle WorkService.Tick (0 active orders + 0 dirty boards)
        -- ---------------------------------------------------------------------------
        local reconcilerCalls = 0
        Work.ReconcileHandlers.TEST_IDLE = function()
            reconcilerCalls = reconcilerCalls + 1
        end
        Work.NextPassAt = 1000 -- non-zero so not forcedReset
        idleSkipCount = 0
        local processedIdle = Work.Tick(clock)
        T.equal(processedIdle, 0, "idle WorkService.Tick processes 0 orders")
        T.equal(reconcilerCalls, 0, "idle WorkService.Tick skips reconcilers when 0 active orders & 0 dirty boards")
        T.equal(idleSkipCount, 1, "idle WorkService.Tick records WorkService.IdleSkips")
        Work.ReconcileHandlers.TEST_IDLE = nil

        -- ---------------------------------------------------------------------------
        -- 5. Strict P1 -> P2 -> P3 -> P4 Pull Dispatch with Early Short-Circuit
        -- ---------------------------------------------------------------------------
        -- Populate work at all 4 priority tiers:
        -- P1: CorpseHaul (known corpses), P2: Farming target, P3: Lumber + Construct order, P4: Fishing target
        Blackboard.SetTargets("base-1", "FARMING", {
            { key = "farm:1:1:0", zoneId = "zone:farm:big", x = 1, y = 1, z = 0, action = "WATER" },
        })
        Blackboard.SetTargets("base-1", "LUMBER", {
            { key = "tree:5:5:0", x = 5, y = 5, z = 0 },
        })
        Blackboard.SetTargets("base-1", "FISHING", {
            { key = "fish:9:9:0", x = 9, y = 9, z = 0 },
        })
        WorkRepository.Put({
            id = "work:construct-p3",
            baseId = "base-1",
            colonyId = "col-1",
            factionId = "fac-1",
            operation = "CONSTRUCT",
            status = "WAITING_FOR_WORKER",
            priority = 70,
            requiredWork = 100,
            createdAt = clock,
        })

        -- Instrument P2 Farming giver to prove short-circuit skips P2..P4 when P1 has work!
        local farmingPullCalls = 0
        local origFarmingPull = Givers.Get("Farming").PullTicket
        Givers.Get("Farming").PullTicket = function(...)
            farmingPullCalls = farmingPullCalls + 1
            return origFarmingPull(...)
        end

        local candsP1 = WorkProvider.GetCandidates("npc-1")
        T.equal(#candsP1, 1, "P1 short-circuits and returns only P1 tier work")
        T.equal(candsP1[1].kind, "CORPSE_HAUL", "P1 CorpseHaul wins over P2/P3/P4")
        T.equal(candsP1[1].workPriority, 1, "candidate carries P1 workPriority")
        T.equal(farmingPullCalls, 0, "early short-circuit did NOT even query P2 Farming giver")

        -- Disable CorpseHaul (P0) -> must pull P2 Farming and short-circuit before P3/P4!
        Policy.SetPriority(records["npc-1"], "CorpseHaul", 0)
        local candsP2 = WorkProvider.GetCandidates("npc-1")
        T.equal(#candsP2, 1, "P2 short-circuits after CorpseHaul disabled")
        T.equal(candsP2[1].kind, "FARMING", "P2 Farming wins over P3 Construct/Lumber and P4 Fishing")
        T.equal(candsP2[1].workPriority, 2, "candidate carries P2 workPriority")
        T.equal(farmingPullCalls, 1, "P2 Farming giver queried once")

        -- Disable Farmer (P0) -> must pull P3 (Lumber + durable Construct order) and skip P4 Fishing!
        Policy.SetPriority(records["npc-1"], "Farmer", 0)
        local candsP3 = WorkProvider.GetCandidates("npc-1")
        local sawLumber, sawConstruct, sawFishing = false, false, false
        for _, c in ipairs(candsP3) do
            if c.kind == "LUMBER" then sawLumber = true end
            if c.kind == "CONSTRUCT" then sawConstruct = true end
            if c.kind == "FISHING" then sawFishing = true end
        end
        T.equal(sawLumber, true, "P3 includes Lumber pull ticket")
        T.equal(sawConstruct, true, "P3 includes durable Construct order")
        T.equal(sawFishing, false, "P3 short-circuits before P4 Fishing")

        -- Disable Lumber & Constructor -> must pull P4 Fishing!
        Policy.SetPriority(records["npc-1"], "Lumber", 0)
        Policy.SetPriority(records["npc-1"], "Constructor", 0)
        local candsP4 = WorkProvider.GetCandidates("npc-1")
        T.equal(#candsP4, 1, "P4 pulls Fishing when P1..P3 disabled")
        T.equal(candsP4[1].kind, "FISHING", "P4 Fishing ticket returned")
        T.equal(candsP4[1].workPriority, 4, "candidate carries P4 workPriority")

        -- ---------------------------------------------------------------------------
        -- 6. Atomic Tasking.Claims Multi-Worker Contention Safety
        -- ---------------------------------------------------------------------------
        Claims.Reset()
        Policy.SetPriority(records["npc-1"], "CorpseHaul", 1)
        Policy.SetPriority(records["npc-2"], "CorpseHaul", 1)

        local w1Cands = WorkProvider.GetCandidates("npc-1")
        local w2Cands = WorkProvider.GetCandidates("npc-2")
        T.equal(w1Cands[1].claimKey, w2Cands[1].claimKey,
            "both workers initially see the same top unclaimed corpse ticket")

        -- Worker 1 assigns atomically
        local assign1, err1 = WorkProvider.Assign(w1Cands[1])
        T.truthy(assign1, "Worker 1 atomically claims top corpse ticket (" .. tostring(err1) .. ")")

        -- Worker 2 attempting to validate or assign the exact same ticket MUST fail atomically!
        T.equal(WorkProvider.Validate(w2Cands[1]), false,
            "Worker 2 Validate rejects already-claimed ticket")
        local assign2, err2 = WorkProvider.Assign(w2Cands[1])
        T.equal(assign2, nil, "Worker 2 Assign fails on contended claim")
        T.equal(err2, "RESOURCE_CLAIMED", "contention returns RESOURCE_CLAIMED")

        -- Worker 2 re-pulls and seamlessly gets the next unclaimed corpse (corpse:014)!
        local w2Next = WorkProvider.GetCandidates("npc-2")
        T.truthy(w2Next[1] and w2Next[1].claimKey ~= w1Cands[1].claimKey,
            "Worker 2 pulls next unclaimed corpse without conflict")
        local assign2Next = WorkProvider.Assign(w2Next[1])
        T.truthy(assign2Next, "Worker 2 atomically claims second corpse")

        -- Rollback releases claim cleanly
        WorkProvider.RollbackAssignment(w1Cands[1], assign1, "test_release")
        T.equal(Claims.IsClaimed(w1Cands[1].claimKey, "npc-2", clock), false,
            "RollbackAssignment releases pull-ticket claim")
    end)

    T.test("w3_unified_work_fidelity", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
        })

        local clock = 10000
        local worldHours = 50.0
        local serial = 0
        local squares = {}
        local corpsesBySquare = {}
        local removedCorpses = {}
        local movedCorpses = {}
        local storageDeposits = {}
        local spawnedObjects = {}
        local xpAwards = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        local function sqKey(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        local function makeSquare(x, y, z, opts)
            opts = opts or {}
            local key = sqKey(x, y, z)
            local sq = {
                x = x, y = y, z = z, key = key,
                solid = opts.solid == true,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isSolid = function(self) return self.solid == true end,
                isSolidTrans = function() return false end,
                isFree = function(self) return not self.solid end,
                removeCorpse = function(self, body, isClient)
                    removedCorpses[#removedCorpses + 1] = {
                        body = body, isClient = isClient, key = key,
                    }
                    local list = corpsesBySquare[key] or {}
                    for i = #list, 1, -1 do
                        if list[i] == body then table.remove(list, i) end
                    end
                end,
                AddSpecialObject = function(self, obj)
                    spawnedObjects[#spawnedObjects + 1] = { square = self, obj = obj }
                end,
                RecalcProperties = function() end,
            }
            squares[key] = sq
            return sq
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Events = { emit = function() end },
            Util = require "PsychopatzCore/Collections/PC_Util",
        }

        Events = {
            OnTick = { Add = function() end },
            LoadGridsquare = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
        }

        SandboxVars = {
            HoursForCorpseRemoval = 216.0,
        }

        -- Dedicated MP server environment: NO local players!
        _G.getSpecificPlayer = nil
        _G.getPlayerByOnlineID = nil
        _G.getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getTimeOfDay = function() return worldHours % 24 end,
            }
        end
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end
        _G.IsoThumpable = {
            new = function(_, sq, sprite, north)
                return {
                    square = sq, sprite = sprite, north = north,
                    setName = function(self, name) self.name = name end,
                    transmitCompleteItemToClients = function(self) self.transmitted = true end,
                }
            end,
        }

        local records = {
            ["npc-1"] = {
                id = "npc-1",
                alive = true,
                x = 10, y = 10, z = 0,
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                runtime = {},
            },
        }

        local bases = {
            ["base-1"] = {
                id = "base-1",
                colonyId = "col-1",
                factionId = "fac-1",
                baseZoneId = "zone:base-1",
            },
        }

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
            EventTypes = {},
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                GetLiveZombie = function() return nil end,
                ForEach = function(cb)
                    for _, r in pairs(records) do cb(r) end
                end,
            },
            Skills = {
                GetLevel = function() return 4 end,
                CanLearn = function() return true end,
                AddXP = function(rec, skillId, amount)
                    xpAwards[#xpAwards + 1] = { npc = rec.id, skill = skillId, amount = amount }
                    return true
                end,
            },
            BaseService = {
                Get = function(id) return bases[tostring(id or "")] end,
            },
            SettlementRepository = {
                Load = function() end,
                MarkDirty = function() end,
                Save = function() end,
                State = { bases = bases, facilities = {} },
            },
            ColonyStorageService = {
                DepositProductionItems = function(storageId, items, _, orderId, reason)
                    storageDeposits[#storageDeposits + 1] = {
                        storageId = storageId, items = items, orderId = orderId, reason = reason,
                    }
                    return true
                end,
            },
            WorkInputService = {
                Commit = function(order)
                    order.payload = order.payload or {}
                    order.payload.input = order.payload.input or {}
                    order.payload.input.committed = true
                    return true
                end,
                Cancel = function() return true end,
            },
            WorkOutputService = {
                EnsureOutputEffect = function(target, op)
                    target.outputEffect = { kind = op, state = "PENDING" }
                    return target.outputEffect
                end,
                FlushAbstractDelivery = function(_, _, effect, items, opts)
                    effect.state = "APPLIED"
                    storageDeposits[#storageDeposits + 1] = {
                        storageId = "auto", items = items, reason = opts and opts.reason or "output",
                    }
                    return true, "COMPLETED"
                end,
                ReleaseOutputCapacity = function() return true end,
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(square, fn)
                        for _, c in ipairs(corpsesBySquare[square and square.key or ""] or {}) do
                            fn(c)
                        end
                    end,
                    Move = function(corpse, destSq, x, y, z)
                        local oldKey = corpse._sqKey
                        if oldKey and corpsesBySquare[oldKey] then
                            for i = #corpsesBySquare[oldKey], 1, -1 do
                                if corpsesBySquare[oldKey][i] == corpse then
                                    table.remove(corpsesBySquare[oldKey], i)
                                end
                            end
                        end
                        corpsesBySquare[destSq.key] = corpsesBySquare[destSq.key] or {}
                        corpsesBySquare[destSq.key][#corpsesBySquare[destSq.key] + 1] = corpse
                        corpse._sqKey = destSq.key
                        movedCorpses[#movedCorpses + 1] = {
                            token = corpse._data.PNC_CorpseHaulToken,
                            deathMarkerId = corpse._data.PNC_DeathMarkerID,
                            isPlayer = corpse._isPlayer == true,
                            x = x, y = y, z = z,
                        }
                        return true
                    end,
                },
            },
        }

        package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end

        local WorldClock = T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_WorldClock.lua")
        WorldClock.SetTestWorldAgeHours(worldHours)

        local Definitions = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local WorkRepository = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)
        local WorldEffects = T.load("ProjectHoomans", "server",
            "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
        local Work = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkService.lua")
        local Runner = T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkToilRunner.lua")

        -- ---------------------------------------------------------------------------
        -- 1. Compiled WorkScenario/Defs/Colony.lua wired into WorkDefinitions & WorkToilRunner
        -- ---------------------------------------------------------------------------
        for _, op in ipairs({ "FARMING", "LUMBER", "FISHING", "CORPSE_HAUL" }) do
            local def = Definitions.GetWorkDef(op)
            T.truthy(def ~= nil, "compiled WorkDef loaded for " .. op)
            T.equal(def.executionPolicy, "HYBRID", op .. " executionPolicy is HYBRID from Colony.lua")
            T.equal(def.usesFatigueGate, true, op .. " usesFatigueGate is true from Colony.lua")
            T.equal(Runner.ResolveWorkDef(op), def, "WorkToilRunner resolves compiled WorkDef for " .. op)
        end

        -- ---------------------------------------------------------------------------
        -- 2. WorkToilRunner Live <-> Abstract Mid-Job Handoff Without Double-Accounting
        -- ---------------------------------------------------------------------------
        for _, op in ipairs({ "FARMING", "LUMBER", "FISHING", "CORPSE_HAUL" }) do
            local commits = 0
            local handoffOrder = {
                id = "order:handoff:" .. op,
                operation = op,
                workerId = "npc-1",
                executionMode = "LIVE",
                requiredWork = 100,
                progress = 0,
            }
            local adapter = {
                ensureTools = function() return true end,
                approachTarget = function() return "arrived" end,
                workTarget = function(ord)
                    ord.stepProgress = (tonumber(ord.stepProgress) or 0) + 0.5
                    ord.progress = math.min(100, (tonumber(ord.progress) or 0) + 50)
                    if ord.stepProgress >= 1 then return "commit", "WORK_DONE" end
                    return true, "HALF_DONE"
                end,
                commitMutation = function()
                    commits = commits + 1
                    return "completed", "MUTATED_ONCE"
                end,
            }
            -- Step 1 in LIVE mode: completes 50%
            local ok1 = Runner.RunToilStep(handoffOrder, { npcId = "npc-1", executionMode = "LIVE" }, adapter)
            T.equal(ok1, true, op .. " LIVE first half succeeds")
            T.equal(handoffOrder.progress, 50, op .. " reaches 50% in LIVE mode")
            T.equal(handoffOrder.workDefId, Definitions.GetWorkDef(op).id, op .. " stamps workDefId")
            T.equal(commits, 0, op .. " has not committed yet at 50%")

            -- Switch LIVE -> ABSTRACT mid-job!
            handoffOrder.executionMode = "ABSTRACT"
            local ok2 = Runner.RunToilStep(handoffOrder, { npcId = "npc-1", executionMode = "ABSTRACT" }, adapter)
            T.equal(ok2, true, op .. " ABSTRACT second half succeeds")
            T.equal(handoffOrder.progress, 100, op .. " completes to 100% seamlessly in ABSTRACT mode")
            T.equal(commits, 1, op .. " commits mutation EXACTLY ONCE across LIVE->ABSTRACT handoff")
        end

        -- ---------------------------------------------------------------------------
        -- 3. Farming Fidelity: Real SFarmingSystem, Vanilla Yield Math, FARM_PLOW, Caps & Dead Cleanup
        -- ---------------------------------------------------------------------------
        local sfPlants = {}
        local removedPlants = 0
        SFarmingSystem = {
            instance = {
                getLuaObjectAt = function(_, x, y, z)
                    return sfPlants[sqKey(x, y, z)]
                end,
                plow = function(_, sq)
                    local k = sq.key
                    local p = {
                        state = "plow", waterLvl = 0, nbOfGrow = 0,
                        hasVegetable = false, hasSeed = false,
                        nextGrowing = 20.0,
                        seed = function(self, cropType)
                            self.state = "seeded"
                            self.typeOfSeed = cropType
                        end,
                        water = function(self) self.waterLvl = 100 end,
                        cureMildew = function(self) self.mildewLvl = 0 end,
                        canHarvest = function(self) return self.hasVegetable == true end,
                        saveData = function(self) self.saved = true end,
                    }
                    sfPlants[k] = p
                    return p
                end,
                removePlant = function(_, plant)
                    for k, v in pairs(sfPlants) do
                        if v == plant then
                            sfPlants[k] = nil
                            removedPlants = removedPlants + 1
                        end
                    end
                end,
            },
        }

        farming_vegetableconf = {
            props = {
                Cabbages = { minVeg = 3, maxVeg = 5, maxVegAutorized = 6, seedPerVeg = 2, seedName = "Base.CabbageSeed" },
            },
            getVegetablesNumber = function() return 4 end,
        }

        PNC.Farming = {
            SCHEMA_VERSION = 1,
            NormalizeCrop = function(c) return c and string.lower(c) or "cabbages" end,
            NormalizePolicy = function(p)
                p = p or {}
                return {
                    autoPlow = p.autoPlow ~= false,
                    autoPlant = p.autoPlant ~= false,
                    autoWater = p.autoWater ~= false,
                    autoHarvest = p.autoHarvest ~= false,
                }
            end,
            ZoneInfo = function(args)
                local minX = args.minX or (args.bounds and args.bounds.minX) or 0
                local maxX = args.maxX or (args.bounds and args.bounds.maxX) or minX
                local minY = args.minY or (args.bounds and args.bounds.minY) or 0
                local maxY = args.maxY or (args.bounds and args.bounds.maxY) or minY
                local z = args.z or (args.bounds and args.bounds.minZ) or 0
                return true, nil, { minX = minX, maxX = maxX, minY = minY, maxY = maxY, z = z }
            end,
        }
        PNC.FarmingCatalog = {
            Get = function()
                return {
                    typeOfSeed = "Cabbages",
                    vegetableName = "Base.Cabbage",
                    seedTypes = { "Base.CabbageSeed" },
                    minVeg = 3, maxVeg = 5, seedPerVeg = 2,
                }
            end,
        }
        PNC.PZFarmingAdapter = {
            FindSeed = function() return "seed-item-1" end,
            FindWater = function() return { item = {} } end,
            CanPlowSquare = function(sq) return sq ~= nil and not sq:isSolid() end,
            InspectZone = function() return { available = false } end,
            InspectPlot = function() return { available = false } end,
        }
        PNC.SupplyInventory = { RemoveCoreItemIds = function() return true end }

        PNC.FarmingService = { Internal = {} }
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Zones.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Snapshots.lua")
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_AbstractTicks.lua")

        -- gos_farming.bin safety: >144 tiles/zone rejected!
        local hugeZone, hugeReason = PNC.FarmingService.CreateZone({
            id = "farm:too-big", baseId = "base-1",
            minX = 0, maxX = 12, minY = 0, maxY = 12, z = 0, -- 13x13 = 169 > 144!
            desiredCrop = "cabbages",
        })
        T.equal(hugeZone, nil, "farming zone exceeding 144 tiles rejected")
        T.equal(hugeReason, "FARM_ZONE_TILE_CAP_EXCEEDED", "reports FARM_ZONE_TILE_CAP_EXCEEDED")

        -- Create valid 2x1 unloaded farm zone (zero shadow abstractTiles!)
        local farmZone = PNC.FarmingService.CreateZone({
            id = "farm:real", baseId = "base-1",
            minX = 200, maxX = 201, minY = 200, maxY = 200, z = 0,
            desiredCrop = "cabbages",
        })
        T.truthy(farmZone, "valid 2-tile farm zone created")
        T.equal(farmZone.abstractTiles, nil, "no shadow abstractTiles array created")

        -- Tile (200,200,0): unloaded grass/dirt -> emits FARM_PLOW with bundled seed+water
        local okPlow = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
        T.equal(okPlow, true, "unloaded grass tile emits FARM_PLOW")
        T.equal(#farmZone.worldEffects, 1, "1 FARM_PLOW WorldEffect queued")
        T.equal(farmZone.worldEffects[1].seedConsumed, true, "bundled seed recorded on FARM_PLOW")

        -- Advance 5 game hours, then load square (200,200,0) -> plows, seeds, waters, applies 5h catch-up, prunes!
        worldHours = 55.0
        WorldClock.SetTestWorldAgeHours(worldHours)
        makeSquare(200, 200, 0)
        WorldEffects.RebuildIndex()
        local farmApplied = WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(farmApplied, 1, "FARM_PLOW applies cleanly when chunk loads")
        T.equal(#farmZone.worldEffects, 0, "applied FARM_PLOW pruned from ModData")
        local plowedPlant = sfPlants[sqKey(200, 200, 0)]
        T.truthy(plowedPlant, "real SFarmingSystem:plow created SPlantGlobalObject")
        T.equal(plowedPlant.state, "seeded", "bundled seed applied on chunk load")
        T.equal(plowedPlant.waterLvl, 100, "bundled water applied on chunk load")
        T.near(plowedPlant.nextGrowing, 15.0, 1e-6, "5h elapsed WorldAgeHours catch-up applied")

        -- Unloaded CURE + HARVEST (with vanilla getVegetablesNumber=4 & seedPerVeg=2 -> 4 Cabbage + 8 Seeds!)
        plowedPlant.mildewLvl = 25
        squares[sqKey(200, 200, 0)] = nil -- unload chunk again!
        local okCure, _, cureOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
        T.equal(okCure, true, "unloaded CURE succeeds directly on SPlantGlobalObject")
        T.equal(cureOp, "CURED", "reports CURED")
        T.equal(plowedPlant.mildewLvl, 0, "mildew cured on SPlantGlobalObject")

        plowedPlant.hasVegetable = true
        plowedPlant.hasSeed = true
        local beforeDeposits = #storageDeposits
        local okHarv, _, harvOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
        T.equal(okHarv, true, "unloaded HARVEST succeeds directly on SPlantGlobalObject")
        T.equal(harvOp, "HARVESTED", "reports HARVESTED")
        local lastDeposit = storageDeposits[beforeDeposits + 1]
        T.equal(lastDeposit.items[1].fullType, "Base.Cabbage", "harvested vegetable matches catalog")
        T.equal(lastDeposit.items[1].quantity, 4, "uses vanilla getVegetablesNumber (4)")
        T.equal(lastDeposit.items[2].fullType, "Base.CabbageSeed", "harvested seeds included")
        T.equal(lastDeposit.items[2].quantity, 8, "uses vanilla seedPerVeg (4 * 2 = 8)")

        -- Dead plot cleanup on tile (201,200,0)
        sfPlants[sqKey(201, 200, 0)] = { state = "rotten", health = 0 }
        local okDead, _, deadOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
        T.equal(okDead, true, "dead plot cleanup succeeds")
        T.equal(deadOp, "CLEANED_DEAD_PLOT", "reports CLEANED_DEAD_PLOT")
        T.equal(sfPlants[sqKey(201, 200, 0)], nil, "dead SPlantGlobalObject removed via system:removePlant")

        -- ---------------------------------------------------------------------------
        -- 4. CorpseHaul Fidelity: Auto-Retarget Dump, Decay Expiry, Opt-In DISPOSE Safety
        -- ---------------------------------------------------------------------------
        local CorpseService = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_CorpseHaulService.lua")

        -- 4a. Auto-retarget when dump tile (300,300,0) is occupied -> retargets to (301,300,0)
        local dumpRegion = { levels = { [0] = { rows = { [300] = { 300, 301 } } } } }
        local srcSq = makeSquare(290, 290, 0)
        local occDumpSq = makeSquare(300, 300, 0)
        local freeDumpSq = makeSquare(301, 300, 0)

        -- Put an unrelated corpse on (300,300,0) so it's occupied!
        corpsesBySquare[occDumpSq.key] = {
            { _sqKey = occDumpSq.key, _data = {}, getModData = function(s) return s._data end },
        }
        local haulCorpse = {
            _sqKey = srcSq.key,
            _data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok-retarget" },
            getModData = function(s) return s._data end,
            transmitModData = function() end,
        }
        corpsesBySquare[srcSq.key] = { haulCorpse }

        local retargetOrder = {
            id = "work:retarget", baseId = "base-1", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
            payload = {
                haulToken = "tok-retarget",
                sourceX = 290, sourceY = 290, sourceZ = 0,
                dropX = 300, dropY = 300, dropZ = 0,
                destinationRegion = dumpRegion,
            },
            worldEffect = {
                id = "eff:retarget", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 290, sourceY = 290, sourceZ = 0,
                destinationX = 300, destinationY = 300, destinationZ = 0,
                haulToken = "tok-retarget", createdWorldHours = worldHours,
            },
        }
        WorkRepository.Put(retargetOrder)
        WorldEffects.RebuildIndex()
        local retargetApplied = WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(retargetApplied, 1, "auto-retarget moves corpse despite occupied initial dump tile")
        T.equal(movedCorpses[#movedCorpses].x, 301, "corpse moved to alternate free dump tile (301,300,0)")

        -- 4b. HoursForCorpseRemoval decay expiry -> TERMINAL_DROP (CORPSE_DECAYED)
        local decayOrder = {
            id = "work:decay", baseId = "base-1", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
            revision = 1,
            payload = {
                haulToken = "tok-decay",
                sourceX = 500, sourceY = 500, sourceZ = 0,
                dropX = 510, dropY = 510, dropZ = 0,
            },
            worldEffect = {
                id = "eff:decay", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 500, sourceY = 500, sourceZ = 0,
                destinationX = 510, destinationY = 510, destinationZ = 0,
                haulToken = "tok-decay", createdWorldHours = worldHours - 220.0, -- > 216h!
            },
        }
        WorkRepository.Put(decayOrder)
        WorldEffects.RebuildIndex()
        WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(decayOrder.worldEffect, nil, "decayed corpse transfer pruned from ModData")
        T.equal(decayOrder.status, "CANCELLED", "decayed corpse order cancelled cleanly")

        -- 4c. Opt-in DISPOSE mode: removes ordinary zombie, HARD-PROTECTS named NPC & player corpses!
        CorpseService.SetHaulMode("base-1", "DISPOSE")
        T.equal(CorpseService.GetHaulMode("base-1"), "DISPOSE", "DISPOSE mode enabled for base-1")

        local dispSrc = makeSquare(320, 320, 0)
        local ordZombie = {
            _sqKey = dispSrc.key,
            _data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok-zed" },
            getModData = function(s) return s._data end,
            transmitModData = function() end,
            isPlayer = function() return false end,
        }
        corpsesBySquare[dispSrc.key] = { ordZombie }
        local zedOrder = {
            id = "work:dispose-zed", baseId = "base-1", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
            payload = {
                haulToken = "tok-zed",
                sourceX = 320, sourceY = 320, sourceZ = 0,
                dropX = 999, dropY = 999, dropZ = 0, -- destination NOT even loaded!
            },
            worldEffect = {
                id = "eff:dispose-zed", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 320, sourceY = 320, sourceZ = 0,
                destinationX = 999, destinationY = 999, destinationZ = 0,
                haulToken = "tok-zed", createdWorldHours = worldHours,
            },
        }
        WorkRepository.Put(zedOrder)
        WorldEffects.RebuildIndex()
        local dispApplied = WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(dispApplied, 1, "DISPOSE mode completes ordinary zombie without destination chunk")
        T.equal(#removedCorpses, 1, "ordinary zombie removed via source:removeCorpse(corpse, false)")
        T.equal(removedCorpses[1].isClient, false, "removeCorpse passes isClient=false for dedicated server MP broadcast")

        -- Named NPC corpse (PNC_DeathMarkerID) MUST NEVER be disposed — must MOVE!
        local npcSrc = makeSquare(330, 330, 0)
        local npcDst = makeSquare(335, 335, 0)
        local namedNpcCorpse = {
            _sqKey = npcSrc.key,
            _data = {
                PNC_CorpseHaulVersion = 1,
                PNC_CorpseHaulToken = "tok-named",
                PNC_DeathMarkerID = "death:colonist:alice",
            },
            getModData = function(s) return s._data end,
            transmitModData = function() end,
            isPlayer = function() return false end,
        }
        corpsesBySquare[npcSrc.key] = { namedNpcCorpse }
        local namedOrder = {
            id = "work:named-npc", baseId = "base-1", operation = "CORPSE_HAUL",
            status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
            payload = {
                haulToken = "tok-named",
                deathMarkerId = "death:colonist:alice",
                sourceX = 330, sourceY = 330, sourceZ = 0,
                dropX = 335, dropY = 335, dropZ = 0,
            },
            worldEffect = {
                id = "eff:named-npc", kind = "CORPSE_TRANSFER", state = "PENDING",
                sourceX = 330, sourceY = 330, sourceZ = 0,
                destinationX = 335, destinationY = 335, destinationZ = 0,
                haulToken = "tok-named", deathMarkerId = "death:colonist:alice",
                createdWorldHours = worldHours,
            },
        }
        WorkRepository.Put(namedOrder)
        WorldEffects.RebuildIndex()
        local namedApplied = WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(namedApplied, 1, "named NPC corpse completes via MOVE even in DISPOSE mode")
        T.equal(#removedCorpses, 1, "HARD SAFETY: named NPC corpse was NEVER passed to removeCorpse!")
        T.equal(movedCorpses[#movedCorpses].deathMarkerId, "death:colonist:alice",
            "named NPC corpse was safely MOVED instead of disposed")

        -- Player corpse check
        T.equal(CorpseService.IsProtectedCorpse({ isPlayer = function() return true end }, {}), true,
            "HARD SAFETY: player corpse is always protected from auto-dispose")
        CorpseService.SetHaulMode("base-1", "MOVE")

        -- ---------------------------------------------------------------------------
        -- 5. Dedicated MP Construction Fidelity (BUILD_OBJECT_SPAWN + Conflict Refund)
        -- ---------------------------------------------------------------------------
        PNC.BuildRecipeCatalog = {
            Get = function()
                return {
                    objectInfoName = "WoodenCrate",
                    sprite = "carpentry_01_16",
                    xpAwards = { { skillId = "Woodwork", amount = 15 } },
                }
            end,
        }
        package.preload["PNC/Core/Settlement/PNC_BuildingFootprint"] = function()
            return {
                FromObjectInfo = function(_, _, x, y, z) return { { x = x, y = y, z = z } } end,
                AllInside = function() return true end,
            }
        end
        package.preload["PNC/Core/Settlement/PNC_BuildingQueueCollision"] = function()
            return { FootprintForBlueprint = function() return {} end, Find = function() return nil end }
        end
        local CoreZones = require "PsychopatzCore/World/PC_ZoneRegistry"
        CoreZones.register({
            id = "zone:base-1",
            ownerType = "colony",
            ownerId = "col-1",
            type = "base",
            geometry = { levels = { [0] = { rows = { [410] = { 400, 430 }, [420] = { 400, 430 } } } } },
            revision = 1,
        })

        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Placement.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Lifecycle.lua")

        -- Unloaded dedicated-MP abstract build (NO requesterOnlineID, NO getSpecificPlayer(0))
        local buildOrder = {
            id = "work:build-mp-1",
            baseId = "base-1",
            workerId = "npc-1",
            operation = "BUILD_OBJECT",
            status = "WORKING",
            requiredWork = 100,
            progress = 100,
            payload = {
                storageId = "storage-1",
                materialRequirements = { { fullType = "Base.Plank", amount = 4 } },
                blueprint = {
                    objectInfoName = "WoodenCrate",
                    sprite = "carpentry_01_16",
                    x = 410, y = 410, z = 0, north = true,
                },
            },
        }
        WorkRepository.Put(buildOrder)
        local compOk, compState = PNC.BuildingServiceInternal.Complete(buildOrder)
        T.equal(compOk, true, "dedicated MP unloaded build completes abstract phase without local player")
        T.equal(compState, "WORLD_EFFECT_PENDING", "enqueues BUILD_OBJECT_SPAWN WorldEffect")
        T.equal(buildOrder.payload.input.committed, true, "materials committed immediately")
        T.equal(#xpAwards, 1, "build XP awarded immediately")
        T.equal(buildOrder.worldEffect.kind, "BUILD_OBJECT_SPAWN", "WorldEffect kind is BUILD_OBJECT_SPAWN")

        -- Load square (410,410,0) on dedicated MP server -> spawns IsoThumpable server-authoritatively!
        makeSquare(410, 410, 0)
        WorldEffects.RebuildIndex()
        local buildApplied = WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(buildApplied, 1, "BUILD_OBJECT_SPAWN applies on chunk load without local player")
        T.equal(#spawnedObjects, 1, "IsoThumpable spawned directly on server")
        T.equal(spawnedObjects[1].obj.transmitted, true, "spawned object transmitted to MP clients")
        T.equal(buildOrder.worldEffect, nil, "BUILD_OBJECT_SPAWN pruned from ModData after apply")

        -- Player-conflict tile (solid wall built by player before chunk load) -> TERMINAL_DROP + full refund!
        local conflictOrder = {
            id = "work:build-conflict",
            baseId = "base-1",
            workerId = "npc-1",
            operation = "BUILD_OBJECT",
            status = "WORKING",
            requiredWork = 100,
            progress = 100,
            revision = 1,
            payload = {
                storageId = "storage-1",
                materialRequirements = { { fullType = "Base.Plank", amount = 6 } },
                blueprint = {
                    objectInfoName = "WoodenCrate",
                    sprite = "carpentry_01_16",
                    x = 420, y = 420, z = 0, north = true,
                },
            },
        }
        WorkRepository.Put(conflictOrder)
        PNC.BuildingServiceInternal.Complete(conflictOrder)
        makeSquare(420, 420, 0, { solid = true }) -- player built over tile!
        WorldEffects.RebuildIndex()
        local preRefundCount = #storageDeposits
        WorldEffects.Reconcile(clock, nil, 4, true)
        T.equal(conflictOrder.worldEffect, nil, "conflict BUILD_OBJECT_SPAWN pruned from ModData")
        T.equal(conflictOrder.status, "CANCELLED", "conflicted build order cancelled")
        local refund = storageDeposits[preRefundCount + 1]
        T.truthy(refund, "conflicted build refunded materials to ColonyStorageService")
        T.equal(refund.items[1].fullType, "Base.Plank", "refunded exact material type")
        T.equal(refund.items[1].quantity, 6, "refunded 100% of committed materials")

        -- ---------------------------------------------------------------------------
        -- 6. Zero Legacy Duplicate Tasking Providers
        -- ---------------------------------------------------------------------------
        PNC.Tasking = { Providers = { work = {} }, Commands = {} }
        T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
        T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberExecutor.lua")
        T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingExecutor.lua")
        T.equal(PNC.Tasking.Providers.farming, nil, "legacy farming provider is retired")
        T.equal(PNC.Tasking.Providers.lumber, nil, "legacy lumber provider is retired")
        T.equal(PNC.Tasking.Providers.fishing, nil, "legacy fishing provider is retired")

        WorldClock.SetTestWorldAgeHours(nil)
    end)

    T.test("w4_policy_debug_observability", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local clock = 5000
        local serial = 0
        local squares = {}
        local cancelledNpcs = {}

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        local function sqKey(x, y, z)
            return tostring(math.floor(tonumber(x) or 0)) .. ":"
                .. tostring(math.floor(tonumber(y) or 0)) .. ":"
                .. tostring(math.floor(tonumber(z) or 0))
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            Events = { emit = function() end },
            Util = require "PsychopatzCore/Collections/PC_Util",
        }

        Events = {
            OnTick = { Add = function() end },
            LoadGridsquare = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
        }

        _G.getText = function(key) return key end
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[sqKey(x, y, z)]
                end,
            }
        end

        local records = {
            ["npc-1"] = {
                id = "npc-1",
                name = "Doctor One",
                alive = true,
                homeBaseId = "base-1",
                inventory = { revision = 1 },
                affiliation = { factionID = "fac-1", communityID = "col-1" },
                jobPriorities = {
                    MedicalCare = 0, -- starts disabled
                    Scavenge = 3,
                    CorpseHaul = 0,
                    Farmer = 0,
                    Lumber = 0,
                    Fishing = 0,
                    Constructor = 0,
                    Researcher = 0,
                    WorkshopWorker = 0,
                    Provisioner = 0,
                },
                runtime = {},
            },
        }

        local activeWorldItemIntent = nil
        local medicalTasks = {}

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
            EventTypes = {},
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                ForEach = function(cb)
                    for _, r in pairs(records) do cb(r) end
                end,
            },
            WorldItemService = {
                GetActiveIntent = function(npcId)
                    return tostring(npcId) == "npc-1" and activeWorldItemIntent or nil
                end,
            },
            BehaviorCommon = {},
        }

        package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
            return {
                Read = function() return nil end,
                Check = function() return "empty_state" end,
                Mark = function() end,
                Write = function() return true end,
            }
        end
        package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
            return { Check = function() return true end }
        end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
        package.preload["PNC/UI/Factions/PNC_FactionMemberModal"] = function()
            return { Open = function() end }
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
        local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)
        local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        local origCancelForNPC = Tasking.Commands.CancelForNPC
        Tasking.Commands.CancelForNPC = function(npcId, reason)
            cancelledNpcs[#cancelledNpcs + 1] = { npcId = npcId, reason = reason }
            if origCancelForNPC then return origCancelForNPC(npcId, reason) end
            return true
        end

        -- ---------------------------------------------------------------------------
        -- 1. MedicalCare WORK_POLICY_CHANGED wakeup + CRITICAL_NEED / HIGH_WORK bands
        -- ---------------------------------------------------------------------------
        PNC.MedicalCareExecutor = {
            Internal = {
                Service = {
                    Revision = 1,
                    List = function() return medicalTasks end,
                    Get = function(id)
                        for _, t in ipairs(medicalTasks) do
                            if t.id == id then return t end
                        end
                        return nil
                    end,
                    TERMINAL = { COMPLETED = true, CANCELLED = true },
                },
                Status = {
                    QUEUED = "QUEUED",
                    WAITING_FOR_DOCTOR = "WAITING_FOR_DOCTOR",
                    WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
                },
                Registry = PNC.Registry,
                WorkPolicy = Policy,
                Recovery = Tasking.Commands,
                preflightMissingSupply = function() return nil end,
                hasTaskBandage = function() return true end,
                CanTreat = function() return true end,
            },
            RequestBandageSupport = function() end,
        }
        T.load("ProjectHoomans", "server",
            "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Lifecycle.lua")

        -- Critical medical emergency (priority 100) + urgent medical (priority 70)
        medicalTasks = {
            { id = "med:crit", status = "QUEUED", priority = 100, revision = 1, createdAt = clock },
        }
        -- Disabled MedicalCare returns 0 candidates
        T.equal(#PNC.MedicalCareExecutor.GetCandidates("npc-1"), 0,
            "disabled MedicalCare produces no candidates")

        -- Enable MedicalCare at P1 and emit WORK_POLICY_CHANGED -> immediately wakes up!
        Policy.SetPriority(records["npc-1"], "MedicalCare", 1)
        Tasking.Events.Emit("WORK_POLICY_CHANGED", {
            npcId = "npc-1", entityId = "MedicalCare",
            payload = { job = "MedicalCare", priority = 1 },
        })
        local medCandsCrit = PNC.MedicalCareExecutor.GetCandidates("npc-1")
        T.equal(#medCandsCrit, 1, "WORK_POLICY_CHANGED wakes MedicalCare immediately")
        T.equal(medCandsCrit[1].precedence, "CRITICAL_NEED",
            "critical medical emergency stays in CRITICAL_NEED band")
        T.equal(medCandsCrit[1].workPriority, 1, "medical candidate carries workPriority")

        medicalTasks = {
            { id = "med:urgent", status = "QUEUED", priority = 70, revision = 1, createdAt = clock },
        }
        PNC.MedicalCareExecutor.Internal.Service.Revision = 2
        local medCandsHigh = PNC.MedicalCareExecutor.GetCandidates("npc-1")
        T.equal(medCandsHigh[1].precedence, "HIGH_WORK",
            "urgent non-critical medical care uses HIGH_WORK band")

        -- ---------------------------------------------------------------------------
        -- 2. Scavenge (WorldItemExecutor) WORK_POLICY_CHANGED alignment
        -- ---------------------------------------------------------------------------
        T.load("ProjectHoomans", "server",
            "PNC/WorldItems/PNC_WorldItemExecutor_Lifecycle.lua")
        activeWorldItemIntent = {
            id = "wi:1", action = "scavenge_item", purpose = "autonomous_scavenge",
            precedence = "NORMAL_WORK", urgency = 0.5, revision = 1, createdAt = clock,
        }
        local scavCands = PNC.WorldItemExecutor.GetCandidates("npc-1")
        T.equal(#scavCands, 1, "enabled Scavenge returns candidate")
        T.equal(scavCands[1].workPriority, 3, "Scavenge candidate carries P3 workPriority")

        -- Disable Scavenge -> cancels active autonomous scavenge & blocks candidates
        Policy.SetPriority(records["npc-1"], "Scavenge", 0)
        Tasking.Events.Emit("WORK_POLICY_CHANGED", {
            npcId = "npc-1", entityId = "Scavenge",
            payload = { job = "Scavenge", priority = 0 },
        })
        T.equal(#PNC.WorldItemExecutor.GetCandidates("npc-1"), 0,
            "disabled Scavenge produces no autonomous scavenge candidates")
        T.truthy(#cancelledNpcs >= 1 and cancelledNpcs[#cancelledNpcs].reason == "scavenge_policy_disabled",
            "WORK_POLICY_CHANGED cancels active autonomous scavenge when disabled")

        -- Urgent rip_bandage medical self-aid is NEVER blocked by Scavenge=0!
        activeWorldItemIntent = {
            id = "wi:rip", action = "rip_bandage", purpose = "medical_self_aid",
            precedence = "CRITICAL_NEED", urgency = 0.9, revision = 1, createdAt = clock,
        }
        T.equal(#PNC.WorldItemExecutor.GetCandidates("npc-1"), 1,
            "urgent rip_bandage medical self-aid bypasses Scavenge disable")

        -- ---------------------------------------------------------------------------
        -- 3. "Why Not Working?" Diagnostics + Colonist Task UI Projection (Zero Cost When Closed)
        -- ---------------------------------------------------------------------------
        local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
        local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
        local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
        local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")

        -- Hot path: GetCandidates returns NO diagnostic table when closed/not requested
        local hotCands, hotDiag = Givers.PullBestCandidates("npc-1")
        T.equal(hotDiag, nil, "hot PullBestCandidates allocates zero diagnostic tables when closed")

        -- On-demand GetDiagnostics builds "whyNotWorking" summary + blackboard snapshot
        Blackboard.RecordCorpseObserved("base-1", { key = "c:1", x = 1, y = 1, z = 0 })
        local diag = WorkProvider.GetDiagnostics("npc-1")
        T.truthy(type(diag.whyNotWorking) == "table", "GetDiagnostics exposes whyNotWorking")
        T.truthy(#diag.whyNotWorking.skippedDisabledJobs > 0,
            "whyNotWorking lists disabled P0 jobs")
        T.equal(diag.whyNotWorking.blackboard.knownCorpseCount, 1,
            "whyNotWorking embeds WorkBlackboard known corpse count")

        local ColonistTask = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistTask.lua")
        local rows = ColonistTask.BuildRows({
            selectedPerson = {
                id = "npc-1", name = "Doctor One", role = "colonist",
                taskBrain = {
                    freshness = "FRESH", decision = "NO_CANDIDATE",
                    candidates = {}, candidateCount = 0,
                    providerDiagnostics = { work = diag },
                },
            },
            window = { pendingTaskBrainCancellations = {}, snapshot = {} },
        })
        local foundWhyRow = nil
        for _, r in ipairs(rows) do
            if r.key == "task_brain_why_not_working:work" then foundWhyRow = r end
        end
        T.truthy(foundWhyRow ~= nil, "Colonist Task UI projects WHY NOT WORKING row")
        T.contains(foundWhyRow.detail, "CORPSES 1",
            "WHY NOT WORKING row exposes blackboard corpse count")

        -- ---------------------------------------------------------------------------
        -- 4. Chunk-Grouped WorldEffectJournal Snapshot + ForceReconcileLoaded
        -- ---------------------------------------------------------------------------
        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")

        local appliedIds = {}
        Effects.Register("W4_TEST", {
            Apply = function(order, effect)
                if not squares[sqKey(effect.x, effect.y, effect.z)] then
                    return { status = "RETRY_WAIT", reason = "CHUNK_UNLOADED" }
                end
                appliedIds[#appliedIds + 1] = order.id
                order.status = "COMPLETED"
                return { status = "APPLIED", reason = "FORCE_APPLIED" }
            end,
        })

        -- Two pending effects in chunk 2:2 (loaded) and one in chunk 10:10 (unloaded)
        for _, spec in ipairs({
            { id = "work:w4-1", x = 16, y = 16, z = 0 },
            { id = "work:w4-2", x = 17, y = 17, z = 0 },
            { id = "work:w4-3", x = 80, y = 80, z = 0 },
        }) do
            WorkRepository.Put({
                id = spec.id, operation = "CORPSE_HAUL", status = "WORLD_EFFECT_PENDING",
                worldEffect = {
                    id = "eff:" .. spec.id, kind = "W4_TEST", state = "PENDING",
                    x = spec.x, y = spec.y, z = spec.z,
                    nextRetryAt = clock + 999999, -- far in future (backoff active!)
                },
            })
        end
        Effects.RebuildIndex()

        local snapBefore = Effects.BuildSnapshot({ state = "PENDING", limit = 50 })
        T.equal(#snapBefore.chunkGroups, 2, "BuildSnapshot groups pending effects into 2 8x8 chunks")
        T.equal(snapBefore.chunkGroups[1].chunkKey, "2:2", "chunk with highest count sorted first")
        T.equal(snapBefore.chunkGroups[1].pendingCount, 2, "chunk 2:2 reports 2 pending effects")
        T.equal(snapBefore.chunkGroups[2].chunkKey, "10:10", "chunk 10:10 reported second")
        T.equal(snapBefore.chunkGroups[2].pendingCount, 1, "chunk 10:10 reports 1 pending effect")

        -- Load only chunk 2:2 tiles and run ForceReconcileLoaded (must bypass backoff!)
        squares[sqKey(16, 16, 0)] = { x = 16, y = 16, z = 0 }
        squares[sqKey(17, 17, 0)] = { x = 17, y = 17, z = 0 }
        local forceRes = Effects.ForceReconcileLoaded(clock, 32)
        T.equal(forceRes.applied, 2, "ForceReconcileLoaded applies both loaded effects despite future backoff")
        T.equal(forceRes.visited, 2, "ForceReconcileLoaded skips unloaded chunk 10:10")
        T.equal(forceRes.remainingPending, 1, "unloaded effect remains pending")
    end)

    T.test("work_animation_cleanup", function()
        -- Regression smoke proving production build/work animations ("production.construct",
        -- etc.) and PNCWorkOperation stop cleanly when an order completes, aborts, or
        -- releases its lease, and never re-trigger on a completed order.
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 10000
        local stopCalls = {}
        local requestCalls = {}
        local vars = {}

        local mockZombie = {
            setVariable = function(_, name, val)
                vars[name] = val
            end,
            getVariable = function(_, name)
                return vars[name]
            end,
            faceLocationF = function() end,
        }

        local builderRecord = {
            id = "npc-builder-1",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            runtime = {},
            orderSpec = nil,
        }

        local workOrders = {}

        PNC = {
            Core = {
                Now = function() return clock end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            EventTypes = {
                WORK_ORDER_COMPLETED = "WORK_ORDER_COMPLETED",
            },
            Registry = {
                Get = function(id)
                    return id == builderRecord.id and builderRecord or nil
                end,
                GetLiveZombie = function(id)
                    return id == builderRecord.id and mockZombie or nil
                end,
            },
            OrderSystem = {
                RegisterNormalizer = function() end,
                SetOrder = function(rec, spec)
                    rec.orderSpec = spec
                end,
            },
            JobSystem = {
                RegisterOrder = function() end,
            },
            BehaviorRegistry = {
                _handlers = {},
                Register = function(job, fn)
                    PNC.BehaviorRegistry._handlers[job] = fn
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                MoveRecord = function() end,
                HaltMovement = function() end,
            },
            AnimationScenes = {
                Get = function(id)
                    if tostring(id or ""):sub(1, 11) == "production." then
                        return { id = id, category = "production", repeatMode = "loop" }
                    end
                    return nil
                end,
                Request = function(rec, zombie, sceneId, opts)
                    requestCalls[#requestCalls + 1] = {
                        npcId = rec.id,
                        sceneId = sceneId,
                        reason = opts and opts.reason,
                    }
                    rec.runtime.animationScene = {
                        id = sceneId,
                        reason = opts and opts.reason,
                    }
                    return true, rec.runtime.animationScene
                end,
                Stop = function(rec, zombie, reason)
                    if not rec.runtime or not rec.runtime.animationScene then
                        return false
                    end
                    stopCalls[#stopCalls + 1] = {
                        npcId = rec.id,
                        sceneId = rec.runtime.animationScene.id,
                        reason = reason,
                    }
                    rec.runtime.animationScene = nil
                    return true
                end,
            },
            WorkDefinitions = {
                STATUS = {
                    WAITING_FOR_WORKER = "WAITING_FOR_WORKER",
                    WORKING = "WORKING",
                    COMPLETED = "COMPLETED",
                    CANCELLED = "CANCELLED",
                    CANCELLING = "CANCELLING",
                    FAILED = "FAILED",
                    BLOCKED = "BLOCKED",
                    WORLD_EFFECT_PENDING = "WORLD_EFFECT_PENDING",
                },
                JOB_BY_OPERATION = {
                    CONSTRUCT = "Construction",
                    BUILD_OBJECT = "Construction",
                },
                MANUAL_PROGRESS = {},
            },
            WorkRepository = {
                Get = function(id) return workOrders[id] end,
                MarkDirty = function() end,
            },
            WorkService = {
                ClaimsByStation = {},
                ClaimsByWorker = {},
                CompletionHandlers = {
                    CONSTRUCT = function() return true end,
                },
                Queries = {
                    Get = function(id) return workOrders[id] end,
                },
                Commands = {},
                Internal = {
                    emit = function() end,
                    now = function() return clock end,
                    terminal = function(order)
                        return order and (order.status == "COMPLETED"
                            or order.status == "CANCELLED"
                            or order.status == "FAILED")
                    end,
                    copy = function(t) return t end,
                    markAssignmentDirty = function() end,
                },
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_Claims.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_Progress_Completion.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkToilRunner.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/PNC_WorkBehavior.lua")
        PNC.WorkTaskProvider = {
            Internal = {
                NeedsFatigueGate = function() return false end,
                SendHomeForRest = function() end,
                PhaseFor = function() return "WORKING" end,
            },
        }
        T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider_Lease.lua")

        local workTick = PNC.BehaviorRegistry._handlers.ProductionWork
        T.truthy(type(workTick) == "function", "WorkBehavior registered ProductionWork")

        -- Wire AddElapsed -> Complete when progress hits requiredWork
        PNC.WorkService.Commands.AddElapsed = function(orderId, _, seconds)
            local o = workOrders[orderId]
            if not o then return false end
            o.progress = (tonumber(o.progress) or 0) + (tonumber(seconds) or 0)
            if o.progress >= o.requiredWork then
                PNC.WorkService.Internal.Complete(o)
            end
            return true
        end

        -- ---------------------------------------------------------------------------
        -- 1. Stockpile CONSTRUCT starts looping production.construct, then stops on complete
        -- ---------------------------------------------------------------------------
        local stockpileOrder = {
            id = "work:stockpile-1",
            operation = "CONSTRUCT",
            status = "WORKING",
            workerId = builderRecord.id,
            requiredWork = 10,
            progress = 0,
            revision = 1,
            previousOrder = { kind = "colony_home", baseId = "base-1" },
        }
        workOrders[stockpileOrder.id] = stockpileOrder
        PNC.WorkService.ClaimsByWorker[builderRecord.id] = stockpileOrder.id
        builderRecord.runtime.workOrderId = stockpileOrder.id
        builderRecord.orderSpec = {
            kind = "production_work",
            workOrderId = stockpileOrder.id,
            operation = "CONSTRUCT",
            phase = "WORK_AT_STATION",
            x = 10,
            y = 10,
            z = 0,
        }

        -- Tick 1: starts animation scene & sets PNCWorkOperation
        workTick(builderRecord, mockZombie)
        T.equal(#requestCalls, 1, "building stockpile starts production.construct scene")
        T.equal(builderRecord.runtime.animationScene.id, "production.construct",
            "active scene is production.construct")
        T.equal(vars.PNCWorkOperation, "CONSTRUCT", "PNCWorkOperation set during build")

        -- Tick 2 (+15s): completes stockpile construction -> stops build animation immediately!
        clock = clock + 15000
        workTick(builderRecord, mockZombie)
        T.equal(stockpileOrder.status, "COMPLETED", "stockpile construct order completed")
        T.equal(builderRecord.runtime.animationScene, nil,
            "production.construct scene stopped immediately on completion")
        T.equal(#stopCalls, 1, "AnimationScenes.Stop called once on completion")
        T.equal(stopCalls[1].sceneId, "production.construct", "stopped production.construct")
        T.equal(stopCalls[1].reason, "complete", "stop reason reflects completion")
        T.equal(vars.PNCWorkOperation, "", "PNCWorkOperation cleared on completion")
        T.equal(builderRecord.orderSpec.kind, "colony_home", "previous order restored")

        -- ---------------------------------------------------------------------------
        -- 2. Stale production_work spec referencing completed order cannot restart scene
        -- ---------------------------------------------------------------------------
        builderRecord.orderSpec = {
            kind = "production_work",
            workOrderId = stockpileOrder.id,
            operation = "CONSTRUCT",
            phase = "WORK_AT_STATION",
            x = 10,
            y = 10,
            z = 0,
        }
        builderRecord.runtime.animationScene = { id = "production.construct" }
        vars.PNCWorkOperation = "CONSTRUCT"
        local reqBefore = #requestCalls
        local staleOk = workTick(builderRecord, mockZombie)
        T.equal(staleOk, false, "WorkBehavior refuses to tick completed order")
        T.equal(#requestCalls, reqBefore, "stale completed order does not re-request scene")
        T.equal(builderRecord.runtime.animationScene, nil,
            "stale production.construct scene cleared by WorkBehavior guard")
        T.equal(vars.PNCWorkOperation, "", "PNCWorkOperation cleared on stale tick")

        -- ---------------------------------------------------------------------------
        -- 3. WorkToilRunner.AbortOrder stops production scene & clears PNCWorkOperation
        -- ---------------------------------------------------------------------------
        local abortedOrder = {
            id = "work:build-abort",
            operation = "BUILD_OBJECT",
            status = "WORKING",
            workerId = builderRecord.id,
        }
        builderRecord.runtime.animationScene = { id = "production.construct" }
        vars.PNCWorkOperation = "BUILD_OBJECT"
        PNC.WorkToilRunner.AbortOrder(abortedOrder, { npcId = builderRecord.id }, "preempted")
        T.equal(builderRecord.runtime.animationScene, nil,
            "WorkToilRunner.AbortOrder stops production.construct scene")
        T.equal(vars.PNCWorkOperation, "", "WorkToilRunner.AbortOrder clears PNCWorkOperation")

        -- ---------------------------------------------------------------------------
        -- 4. WorkTaskProvider.Complete stops lingering scene but respects debug preview
        -- ---------------------------------------------------------------------------
        builderRecord.runtime.workOrderId = nil
        builderRecord.runtime.animationScene = { id = "production.construct" }
        vars.PNCWorkOperation = "CONSTRUCT"
        PNC.WorkTaskProvider.Complete({ npcId = builderRecord.id, sourceRef = "work:stockpile-1" })
        T.equal(builderRecord.runtime.animationScene, nil,
            "WorkTaskProvider.Complete stops lingering production scene")
        T.equal(vars.PNCWorkOperation, "", "WorkTaskProvider.Complete clears PNCWorkOperation")

        -- Manual AnimationSceneDebug preview is preserved
        builderRecord.runtime.animationSceneDebug = { mode = "manual" }
        builderRecord.runtime.animationScene = { id = "production.construct", reason = "debug_scene_play" }
        PNC.WorkTaskProvider.Complete({ npcId = builderRecord.id, sourceRef = "work:stockpile-1" })
        T.truthy(builderRecord.runtime.animationScene ~= nil,
            "manual animationSceneDebug preview is not stopped by lease cleanup")
        builderRecord.runtime.animationSceneDebug = nil
        builderRecord.runtime.animationScene = nil

        -- ---------------------------------------------------------------------------
        -- 5. Unified PNC.WorkAnimation module: work.grab/work.deposit registration,
        --    multi-domain StopForWorker (lumber, fishing, farming), RunOneShot, & onTick self-guard
        -- ---------------------------------------------------------------------------
        local registeredScenes = {}
        PNC.Translation = { GetKey = function(k) return tostring(k) end }
        PNC.AnimationScenes.Register = function(id, def)
            registeredScenes[id] = def
        end
        PNC.AnimationScenes.Get = function(id)
            return registeredScenes[id]
        end
        local seqResets = 0
        PNC.WorkSequence = {
            Register = function() end,
            Reset = function(rec)
                seqResets = seqResets + 1
                if rec and rec.runtime then rec.runtime.workSequence = nil end
            end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Lumber/PNC_LumberAnimationScenes.lua")

        T.truthy(type(PNC.WorkAnimation) == "table", "PNC.WorkAnimation facade created")
        T.truthy(registeredScenes["work.grab"] ~= nil,
            "work.grab scene registered for live farming/output pickup")
        T.truthy(registeredScenes["work.deposit"] ~= nil,
            "work.deposit scene registered for live farming/fishing/output deposit")
        T.equal(registeredScenes["work.grab"].repeatMode, "once", "work.grab is one-shot")
        T.equal(registeredScenes["work.deposit"].repeatMode, "once", "work.deposit is one-shot")

        -- StopForWorker cleans lumber.chop + PNCLumbering + PNCCorpseCarrying + WorkSequence
        builderRecord.runtime.workSequence = { phase = "GRAB_PENDING" }
        builderRecord.runtime.animationScene = { id = "lumber.chop", reason = "lumber_chop" }
        vars.PNCLumbering = true
        vars.PNCCorpseCarrying = true
        vars.PNCWorkOperation = "LUMBER"
        vars.PNCZombieBitingNPC = true
        PNC.WorkAnimation.StopForWorker(builderRecord, mockZombie, "lumber_done")
        T.equal(builderRecord.runtime.animationScene, nil, "StopForWorker stops lumber.chop")
        T.equal(vars.PNCLumbering, false, "StopForWorker clears PNCLumbering")
        T.equal(vars.PNCCorpseCarrying, false, "StopForWorker clears PNCCorpseCarrying")
        T.equal(vars.PNCWorkOperation, "", "StopForWorker clears PNCWorkOperation")
        T.equal(vars.PNCZombieBitingNPC, false, "StopForWorker clears PNCZombieBitingNPC")
        T.equal(builderRecord.runtime.workSequence, nil, "StopForWorker resets WorkSequence")
        T.truthy(seqResets >= 1, "WorkSequence.Reset invoked")

        -- StopForWorker stops fishing.cast and facility.farm.work
        builderRecord.runtime.animationScene = { id = "fishing.cast", reason = "fishing_cast" }
        PNC.WorkAnimation.StopForWorker(builderRecord, mockZombie, "fishing_done")
        T.equal(builderRecord.runtime.animationScene, nil, "StopForWorker stops fishing.cast")

        builderRecord.runtime.animationScene = { id = "facility.farm.work", reason = "farm_plow" }
        PNC.WorkAnimation.StopForWorker(builderRecord, mockZombie, "farm_done")
        T.equal(builderRecord.runtime.animationScene, nil, "StopForWorker stops facility.farm.work")

        -- Unified RunOneShot state machine: started -> running -> completed
        local shotCtx = {}
        local st1 = PNC.WorkAnimation.RunOneShot(shotCtx, builderRecord, mockZombie,
            "work.grab", "test_grab")
        T.equal(st1, "started", "RunOneShot starts scene")
        local st2 = PNC.WorkAnimation.RunOneShot(shotCtx, builderRecord, mockZombie,
            "work.grab", "test_grab")
        T.equal(st2, "running", "RunOneShot reports running while active")
        builderRecord.runtime.animationScene = nil
        builderRecord.runtime.lastAnimationScene = { id = "work.grab", reason = "completed" }
        local st3 = PNC.WorkAnimation.RunOneShot(shotCtx, builderRecord, mockZombie,
            "work.grab", "test_grab")
        T.equal(st3, "completed", "RunOneShot completes cleanly once finished")
        T.equal(shotCtx._animRequested, nil, "RunOneShot clears request slot on completion")

        -- Looping scene onTick self-guards: stop when production/lumber order is gone,
        -- but stay valid for standalone/debug requests
        local constructDef = registeredScenes["production.construct"]
        T.truthy(type(constructDef.onTick) == "function", "production.construct exposes onTick self-guard")
        builderRecord.orderSpec = { kind = "colony_home" }
        T.equal(constructDef.onTick(builderRecord, mockZombie, {
            id = "production.construct", reason = "production_construct",
        }), false, "production.construct onTick self-stops when order is no longer production_work")
        T.equal(constructDef.onTick(builderRecord, mockZombie, {
            id = "production.construct", reason = "",
        }), true, "standalone production.construct scene remains valid")

        local chopDef = registeredScenes["lumber.chop"]
        T.truthy(type(chopDef.onTick) == "function", "lumber.chop exposes onTick self-guard")
        T.equal(chopDef.onTick(builderRecord, mockZombie, {
            id = "lumber.chop", reason = "lumber_chop",
        }), false, "lumber.chop onTick self-stops when order is no longer lumber")
    end)

    T.test("work_behavior_progress", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local elapsedCalls = 0
        local registeredTick

        PNC = {
            Core = {
                Now = function() return 1000 end,
                Distance = function() return 0 end,
            },
            WorkDefinitions = {
                JOB_BY_OPERATION = { CORPSE_HAUL = "CorpseHaul" },
                MANUAL_PROGRESS = { CORPSE_HAUL = true },
            },
            WorkService = {
                Commands = {
                    AddElapsed = function()
                        elapsedCalls = elapsedCalls + 1
                        return true
                    end,
                },
            },
            OrderSystem = {
                RegisterNormalizer = function() end,
            },
            JobSystem = {
                RegisterOrder = function() end,
            },
            BehaviorRegistry = {
                Register = function(_, callback) registeredTick = callback end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                MoveRecord = function() end,
                HaltMovement = function() end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkBehavior.lua")

        local record = {
            id = "npc:manual-progress",
            x = 10, y = 10, z = 0,
            runtime = {},
            orderSpec = {
                kind = "production_work", operation = "CORPSE_HAUL",
                workOrderId = "work:manual-progress",
                phase = "SOURCE_APPROACH", x = 10, y = 10, z = 0,
            },
        }

        T.truthy(registeredTick, "work behavior registers its tick function")
        T.truthy(registeredTick(record),
            "manual-progress behavior continues the operation lane")
        T.equal(elapsedCalls, 0,
            "manual-progress operation does not call generic AddElapsed")
    end)

    T.test("work_fatigue_gate", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            Const = { WORK_FATIGUE_STOP = 0.90 },
            IndividualNeeds = {
                Get = function(record, needType)
                    return needType == "fatigue" and record.fatigue or nil
                end,
            },
        }

        local Gate = T.load("ProjectHoomans", "shared",
            "PNC/Core/Needs/PNC_WorkFatigueGate.lua")

        local ok, reason, details = Gate.Check({ fatigue = 0.89 })
        T.truthy(ok, "worker below the fatigue stop threshold may work")
        T.equal(reason, nil, "healthy worker has no fatigue gate reason")
        T.near(details.threshold, 0.90, 0.0001,
            "fatigue gate uses the configured 0.90 threshold")

        ok, reason, details = Gate.Check({ fatigue = 0.90 })
        T.falsy(ok, "worker at the fatigue stop threshold must rest")
        T.equal(reason, "WORKER_NEEDS_REST", "fatigue gate reason")
        T.near(details.fatigue, 0.90, 0.0001, "fatigue value is reported")

        ok, reason = Gate.Check({ needs = { fatigue = 0.95 } })
        T.falsy(ok, "legacy needs records are also gated")
        T.equal(reason, "WORKER_NEEDS_REST", "legacy fatigue gate reason")

        ok, reason, details = Gate.Check({})
        T.truthy(ok, "records without needs remain compatibility-safe")
        T.equal(reason, nil, "unknown fatigue has no false blocker")
        T.falsy(details.known, "unknown fatigue is reported as unknown")

        -- The durable work provider must invalidate an already-held lumber/corpse
        -- lease when the NPC crosses the same threshold during travel or execution.
        local worker = { id = "worker", alive = true, fatigue = 0.95 }
        local order = {
            id = "work:1", operation = "LUMBER", workerId = worker.id,
            status = "WORKING",
        }
        PNC.Registry = { Get = function() return worker end }
        PNC.WorkDefinitions = {
            STATUS = {
                CANCELLED = "CANCELLED", COMPLETED = "COMPLETED",
                FAILED = "FAILED", BLOCKED = "BLOCKED",
            },
            JOB_BY_OPERATION = {},
        }
        PNC.WorkService = { Queries = { Get = function() return order end } }
        PNC.WorkPolicy = {
            GetPriority = function() return 1 end,
            NormalizePriority = function(value) return value end,
        }
        local registered
        PNC.Tasking = {
            Commands = {
                RegisterProvider = function(_, provider)
                    registered = provider
                    return true
                end,
            },
        }
        local Provider = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider.lua")
        local canContinue, continueReason = Provider.CanContinue({
            npcId = worker.id, sourceRef = order.id,
        })
        T.falsy(canContinue, "fatigued lumber lease cannot continue")
        T.equal(continueReason, "WORKER_NEEDS_REST",
            "fatigued lumber lease reports the rest handoff")
        T.equal(registered, Provider, "work provider remains registered")

        order.operation = "CORPSE_HAUL"
        canContinue, continueReason = Provider.CanContinue({
            npcId = worker.id, sourceRef = order.id,
        })
        T.falsy(canContinue, "fatigued corpse lease cannot continue")
        T.equal(continueReason, "WORKER_NEEDS_REST",
            "fatigued corpse lease reports the rest handoff")
    end)

    T.test("work_item_logistics", function()
        -- uses shared kernel T
        local queued = {}
        local orders = {}
        local nextOrder = 0
        local Work = {
            Commands = {}, Queries = {}, CancellationHandlers = {},
            CompletionHandlers = {}, CompletionRecoveryHandlers = {},
        }

        function Work.Commands.Queue(spec)
            nextOrder = nextOrder + 1
            local order = {
                id = "work-item-order-" .. tostring(nextOrder),
                operation = spec.operation, status = "QUEUED",
                workerId = spec.requiredWorkerId, baseId = spec.baseId,
                payload = spec.payload, requiredWorkerId = spec.requiredWorkerId,
            }
            orders[order.id] = order
            queued[#queued + 1] = spec
            return order
        end

        function Work.Queries.Get(id) return orders[id] end
        function Work.RegisterTargetProvider(operation, handler)
            Work.TargetProviders = Work.TargetProviders or {}
            Work.TargetProviders[operation] = handler
        end
        function Work.RegisterCollection(operation, handler)
            Work.CollectionHandlers = Work.CollectionHandlers or {}
            Work.CollectionHandlers[operation] = handler
        end
        function Work.RegisterCompletion(operation, handler)
            Work.CompletionHandlers[operation] = handler
        end
        function Work.RegisterCompletionRecovery(operation, handler)
            Work.CompletionRecoveryHandlers[operation] = handler
        end

        local record
        PNC = {
            Core = {},
            Inventory = {},
            Equipment = {
                AcquirePrimaryLease = function(worker, _, itemID)
                    worker.inventory.equipped.primary = itemID
                    return true, "acquired"
                end,
                ReleasePrimaryLease = function(worker)
                    worker.inventory.equipped.primary = "hammer"
                    return true, "released"
                end,
            },
            WorkService = Work,
            StorageAccessPolicy = {
                Resolve = function() return { id = "stockpile-1" } end,
            },
            ColonyStorageService = {},
            Registry = {
                Get = function(id)
                    return tostring(id) == tostring(record and record.id) and record
                        or nil
                end,
            },
            StockpileAccessService = {},
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_JobRequirements.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_WorkItemService.lua")

        PNC.WorkItemService.RegisterValidator("lumber_tool", function(_, item)
            return string.find(string.lower(tostring(item.type or "")), "axe", 1, true)
                ~= nil and tonumber(item.cond or 1) > 0
        end)

        function PNC.ColonyStorageService.ReserveProductionMaterials(_storageId, _requirements, _owner)
            return {
                id = "reservation-1",
                requirements = {{ selectedType = "Base.Axe" }},
            }
        end
        function PNC.ColonyStorageService.CollectProductionReservation(_, _, _, _, worker)
            worker.inventory.items.axe = {
                id = "axe", type = "Base.Axe", cond = 10,
            }
            return true, {
                itemIds = { "axe" }, records = {{ id = "axe-record" }},
                fullType = "Base.Axe",
            }
        end
        function PNC.ColonyStorageService.ReturnCollectedProductionRecords()
            return true
        end
        function PNC.ColonyStorageService.ReleaseProductionReservation(_id)
            return true
        end

        T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkItemService_Logistics.lua")

        record = {
            id = "npc-1", baseId = "base-1", affiliation = {}, runtime = {},
            inventory = {
                revision = 1, equipped = { primary = "hammer" },
                items = { hammer = { id = "hammer", type = "Base.Hammer" } },
            },
        }

        local mainOrder = {
            id = "lumber-1", operation = "LUMBER", requiredWorkerId = record.id,
            baseId = "base-1", colonyId = "colony-1", factionId = "faction-1",
            priority = 90,
        }
        local ready, reason = PNC.WorkItemService.PrepareOrder(mainOrder)
        T.equal(ready, false, "missing work item queues pickup")
        T.equal(reason, "WAITING_FOR_WORK_ITEM", "pickup wait reason is explicit")
        T.equal(#queued, 1, "one pickup transaction is queued")
        T.equal(queued[1].operation, "WORK_ITEM_PICKUP", "pickup operation is shared")
        T.equal(queued[1].payload.selectedType, "Base.Axe",
            "pickup preserves the selected candidate type")

        local pickup = orders["work-item-order-1"]
        local completed, completionReason = Work.CompletionHandlers.WORK_ITEM_PICKUP(
            pickup)
        T.equal(completed, true, "pickup completion commits the held item")
        T.equal(completionReason, nil, "pickup completion has no error")
        T.equal(record.inventory.equipped.primary, "axe",
            "pickup equips the exact collected item")
        T.equal(PNC.WorkItemService.GetLease(record, "LUMBER").sourceStorageID,
            "stockpile-1", "lease retains storage provenance")
        T.equal(PNC.WorkItemService.PrepareOrder(mainOrder), true,
            "main work becomes ready after pickup")

        local released, releaseReason = PNC.WorkItemService.Release(record, "LUMBER")
        T.equal(released, true, "work release queues the return transaction")
        T.equal(releaseReason, "released", "lease release reason is preserved")
        T.equal(#queued, 2, "one return transaction is queued")
        T.equal(queued[2].operation, "WORK_ITEM_RETURN", "return operation is shared")
        T.equal(queued[2].payload.storageID, "stockpile-1",
            "return targets the original storage")
        T.equal(queued[2].payload.itemIDs[1], "axe",
            "return carries the exact item identity")
        T.equal(record.runtime.workItems.LUMBER, nil,
            "released work item runtime is cleared")

        -- Chunk F1A: unassigned work orders (requiredWorkerId = nil) pass
        -- workerAvailable / CanAssign when colony storage holds a valid tool,
        -- queue WORK_ITEM_PICKUP upon assignment, and resume once collected.
        T.addPackagePaths()

        local storageCounts = {
            ["Base.Axe"] = 1,
            ["Base.FishingRod"] = 1,
            ["Base.Trowel"] = 1,
        }
        function PNC.ColonyStorageService.CountProductionAvailable(_, itemTypes)
            local total = 0
            for index = 1, #(itemTypes or {}) do
                total = total + (tonumber(storageCounts[itemTypes[index]]) or 0)
            end
            return total
        end

        local canLumber = PNC.WorkItemService.CanAcquireFromStorage(record, "LUMBER")
        local canFishing = PNC.WorkItemService.CanAcquireFromStorage(record, "FISHING")
        local canFarming = PNC.WorkItemService.CanAcquireFromStorage(record, "FARMING")
        T.truthy(canLumber, "CanAcquireFromStorage passes for LUMBER when storage has axe")
        T.truthy(canFishing, "CanAcquireFromStorage passes for FISHING when storage has rod")
        T.truthy(canFarming, "CanAcquireFromStorage passes for FARMING when storage has trowel")

        storageCounts["Base.Trowel"] = 0
        local missingFarming, missingReason =
            PNC.WorkItemService.CanAcquireFromStorage(record, "FARMING")
        T.falsy(missingFarming, "CanAcquireFromStorage fails when storage lacks tool")
        T.equal(missingReason, "NO_WORK_ITEM_SUPPLY", "missing tool reports supply error")
        storageCounts["Base.Trowel"] = 1

        -- Wire real WorkService + WorkRepository to verify unassigned workerAvailable,
        -- UsesFatigueGate, and automatic WORK_ITEM_PICKUP on assignment.
        local clock = 5000
        PNC.Core.Now = function() return clock end
        PNC.Core.DeepCopy = function(value)
            if type(value) ~= "table" then return value end
            local copy = {}
            for k, v in pairs(value) do copy[k] = PNC.Core.DeepCopy(v) end
            return copy
        end
        PNC.OrderSystem = { SetOrder = function(npc, spec) npc.orderSpec = spec end }
        PNC.WorkFatigueGate = {
            Check = function(npc)
                if tonumber(npc and npc.fatigue) and tonumber(npc.fatigue) >= 0.90 then
                    return false, "WORKER_NEEDS_REST"
                end
                return true
            end,
        }

        local emptyWorker = {
            id = "npc-empty", baseId = "base-1", alive = true, fatigue = 0.2,
            affiliation = { factionID = "f1", communityID = "c1" },
            runtime = {},
            inventory = { revision = 1, equipped = {}, items = {} },
        }
        PNC.Registry = {
            Data = { [emptyWorker.id] = emptyWorker },
            Get = function(id) return PNC.Registry.Data[tostring(id)] end,
            ForEach = function(cb)
                for _, npc in pairs(PNC.Registry.Data) do cb(npc) end
            end,
            GetLiveZombie = function() return nil end,
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        T.truthy(PNC.WorkDefinitions.UsesFatigueGate("LUMBER"),
            "UsesFatigueGate enabled for LUMBER")
        T.truthy(PNC.WorkDefinitions.UsesFatigueGate("CORPSE_HAUL"),
            "UsesFatigueGate enabled for CORPSE_HAUL")
        T.truthy(PNC.WorkDefinitions.UsesFatigueGate("FISHING"),
            "UsesFatigueGate enabled for FISHING")
        T.truthy(PNC.WorkDefinitions.UsesFatigueGate("FARMING"),
            "UsesFatigueGate enabled for FARMING")
        T.falsy(PNC.WorkDefinitions.UsesFatigueGate("CRAFT"),
            "UsesFatigueGate disabled for CRAFT")

        local WorkRepository = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkRepository.lua")
        WorkRepository.Import(nil)
        local RealWork = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkService.lua")
        RealWork.ClaimsByStation, RealWork.ClaimsByWorker = {}, {}
        RealWork.RegisterTargetProvider("FARMING", function(order)
            return {
                ok = true,
                componentId = "farming:" .. tostring(order.id),
                target = { x = 12, y = 14, z = 0 },
            }
        end)
        RealWork.RegisterCompletion("FARMING", function() return true end)

        -- Reload Logistics bound to RealWork so WORK_ITEM_PICKUP queues in RealWork.
        package.loaded["PNC/Production/PNC_WorkItemService_Logistics"] = nil
        T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkItemService_Logistics.lua")

        PNC.WorkItemService.RegisterValidator("farming_tool", function(_, item)
            return tostring(item and item.type or "") == "Base.Trowel"
        end)
        function PNC.ColonyStorageService.ReserveProductionMaterials(_, reqs, _owner)
            local itemTypes = reqs and reqs[1] and reqs[1].itemTypes or {}
            return {
                id = "res-farm-1",
                requirements = {{ selectedType = itemTypes[2] or "Base.Trowel" }},
            }
        end
        function PNC.ColonyStorageService.CollectProductionReservation(_, _, _, _, worker)
            worker.inventory.items.trowel = {
                id = "trowel", type = "Base.Trowel", cond = 10,
            }
            return true, {
                itemIds = { "trowel" }, records = {{ id = "trowel-rec" }},
                fullType = "Base.Trowel",
            }
        end

        local farmOrder = RealWork.Commands.Queue({
            operation = "FARMING",
            colonyId = "c1", factionId = "f1", baseId = "base-1",
            requiredWorkerId = nil, requiredWork = 1, priority = 30,
        })
        T.truthy(farmOrder, "unassigned FARMING order queued")

        emptyWorker.fatigue = 0.95
        local fatiguedOk, fatiguedReason = RealWork.Queries.CanAssign(
            farmOrder.id, emptyWorker.id)
        T.falsy(fatiguedOk, "fatigued worker rejected by UsesFatigueGate for FARMING")
        T.equal(fatiguedReason, "WORKER_NEEDS_REST", "fatigue gate rejection reason")
        emptyWorker.fatigue = 0.2

        local canAssignEmpty, assignErr = RealWork.Queries.CanAssign(
            farmOrder.id, emptyWorker.id)
        T.equal(canAssignEmpty, true,
            assignErr or "empty-inventory worker can claim unassigned FARMING order via storage")

        local assignedNow, assignReason = RealWork.Commands.Assign(
            farmOrder.id, emptyWorker.id)
        T.equal(assignedNow, false,
            "assigning unassigned order without tool defers to WORK_ITEM_PICKUP")
        T.equal(assignReason, "WAITING_FOR_WORK_ITEM",
            "assignment reports WAITING_FOR_WORK_ITEM handoff")

        local updatedFarmOrder = RealWork.Queries.Get(farmOrder.id)
        T.equal(updatedFarmOrder.status, "WAITING_RESOURCE",
            "main order waits in WAITING_RESOURCE while tool pickup runs")
        T.equal(updatedFarmOrder.requiredWorkerId, emptyWorker.id,
            "main order pins auto-assigned worker during pickup")
        T.truthy(updatedFarmOrder.autoAssignedWorker,
            "main order marks autoAssignedWorker for safe fallback release")

        local pickupOrderId = emptyWorker.runtime.workItemPickups.FARMING
            and emptyWorker.runtime.workItemPickups.FARMING.orderID
        T.truthy(pickupOrderId, "WORK_ITEM_PICKUP order queued and tracked on worker")
        local pickupOrder = WorkRepository.Get(pickupOrderId)
        T.equal(pickupOrder.operation, "WORK_ITEM_PICKUP",
            "queued logistics order is WORK_ITEM_PICKUP")
        T.equal(pickupOrder.requiredWorkerId, emptyWorker.id,
            "pickup order targets claiming worker")

        local pickupAssigned = RealWork.Commands.Assign(pickupOrderId, emptyWorker.id)
        T.equal(pickupAssigned, true, "worker claims queued WORK_ITEM_PICKUP")
        local pickupDone = RealWork.Commands.AddProgress(
            pickupOrderId, emptyWorker.id, 1)
        T.equal(pickupDone, true, "WORK_ITEM_PICKUP completes")

        local wokenOrder = RealWork.Queries.Get(farmOrder.id)
        T.equal(wokenOrder.status, "WAITING_FOR_WORKER",
            "main order wakes to WAITING_FOR_WORKER once tool is picked up")
        local finalAssign = RealWork.Commands.Assign(farmOrder.id, emptyWorker.id)
        T.equal(finalAssign, true,
            "worker now claims main FARMING order with acquired tool")
        local farmDone = RealWork.Commands.AddProgress(
            farmOrder.id, emptyWorker.id, 1)
        T.equal(farmDone, true, "main FARMING order completes")
        local completedFarmOrder = RealWork.Queries.Get(farmOrder.id)
        T.equal(completedFarmOrder.status, "COMPLETED",
            "completed FARMING order transitions to COMPLETED")
        local hasReturnOrder = false
        for _, candidate in pairs(WorkRepository.State.byId) do
            if candidate.operation == "WORK_ITEM_RETURN"
                and candidate.requiredWorkerId == emptyWorker.id
            then
                hasReturnOrder = true
            end
        end
        T.truthy(hasReturnOrder,
            "completing unassigned FARMING order queues WORK_ITEM_RETURN")
    end)

    T.test("work_item_service", function()
        -- uses shared kernel T
        local leaseCalls = {}
        PNC = {
            Inventory = {},
            Equipment = {
                AcquirePrimaryLease = function(record, owner, itemID)
                    record.inventory.equipped.primary = itemID
                    leaseCalls[#leaseCalls + 1] = "acquire:" .. owner
                    return true, "acquired"
                end,
                ReleasePrimaryLease = function(_, owner)
                    leaseCalls[#leaseCalls + 1] = "release:" .. owner
                    return true, "released"
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_JobRequirements.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkItems/PNC_WorkItemService.lua")
        T.equal(require "PNC/Core/Jobs/PNC_JobRequirements", PNC.JobRequirements,
            "legacy requirement path must return the canonical registry")
        T.equal(require "PNC/Core/Jobs/PNC_WorkItemService", PNC.WorkItemService,
            "legacy work-item path must return the canonical service")
        T.equal(#PNC.JobRequirements.All(), 3, "alias must not duplicate registered operations")
        T.equal(type(PNC.WorkItemService.CanAcquireFromStorage), "function",
            "WorkItemService exposes CanAcquireFromStorage")
        local canAcquireNoStorage, noStorageReason =
            PNC.WorkItemService.CanAcquireFromStorage({ id = "npc-1" }, "FARMING")
        T.falsy(canAcquireNoStorage,
            "CanAcquireFromStorage returns false when server storage is absent")
        T.equal(noStorageReason, "WORK_ITEM_STORAGE_UNAVAILABLE",
            "CanAcquireFromStorage reports unavailable storage reason")

        PNC.WorkItemService.RegisterValidator("lumber_tool", function(_, item)
            local fullType = tostring(item.type or "")
            if string.find(string.lower(fullType), "axe", 1, true) == nil then
                return false, "tool_cannot_chop"
            end
            return tonumber(item.cond or 1) > 0
        end)

        local record = {
            inventory = {
                revision = 4,
                equipped = { primary = "hammer" },
                items = {
                    hammer = { id = "hammer", type = "Base.Hammer" },
                    axe = { id = "axe", type = "Base.Axe", cond = 10 },
                },
            },
            runtime = {},
        }

        local report = PNC.WorkItemService.Check(record, "LUMBER")
        T.equal(report.ok, true, "axe satisfies lumber requirement")
        T.equal(report.primary.id, "axe", "hammer rejected in favor of axe")

        local ready, reason, ensured = PNC.WorkItemService.Ensure(
            record, "LUMBER", nil, { owner = "work:LUMBER" })
        T.equal(ready, true, "work item ensured")
        T.equal(reason, "work_item_ready", "work item ready reason")
        T.equal(ensured.state, "HELD", "work item held")
        T.equal(record.inventory.equipped.primary, "axe", "axe equipped")

        record.inventory.items.axe.cond = 0
        report = PNC.WorkItemService.Check(record, "LUMBER")
        T.equal(report.ok, false, "broken axe rejected")
        T.equal(report.state, "WAITING_FOR_WORK_ITEM", "broken tool wait state")

        local released = PNC.WorkItemService.Release(record, "LUMBER")
        T.equal(released, true, "work item released")
        T.equal(record.runtime.workItems.LUMBER, nil, "work item runtime cleared")
        T.equal(#leaseCalls, 2, "work item uses the lease boundary")
    end)

    T.test("work_location_policy", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Core = { Now = function() return 1000 end },
            WorkService = { Internal = {} },
        }
        local Work = T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_WorkLocation.lua")
        local Location = Work.Location

        local corpsePolicy = Location.Normalize({
            operation = "CORPSE_HAUL",
            locationPolicy = { start = "HOME", execution = "REMOTE",
                returnHome = "HOME" },
        })
        T.equal(corpsePolicy.start, "HOME", "corpse starts at home")
        T.equal(corpsePolicy.execution, "REMOTE", "corpse executes remotely")
        T.equal(corpsePolicy.returnHome, "HOME", "corpse returns home")
        local lumberPolicy = Location.Normalize({
            operation = "LUMBER",
            locationPolicy = { start = "ANYWHERE", execution = "REMOTE",
                returnHome = "STAY" },
        })
        T.equal(lumberPolicy.start, "ANYWHERE", "lumber may start away")
        T.equal(lumberPolicy.execution, "REMOTE", "lumber executes remotely")
        T.equal(lumberPolicy.returnHome, "STAY", "lumber does not auto-return")

        local events = 0
        PNC.HomeDutyService = {
            IsAtHome = function() return false end,
            IsReturningHome = function() return false end,
        }
        PNC.Registry = {
            MarkDirty = function() end,
        }
        PNC.Tasking = {
            Events = { Emit = function() events = events + 1 end },
        }
        local record = { id = "npc-1", runtime = {} }
        local order = {
            id = "work:1", operation = "CORPSE_HAUL", workerId = "npc-1",
            baseId = "base-1",
            locationPolicy = corpsePolicy,
        }
        T.equal(Location.Classify(record, order), "AWAY_FOR_WORK",
            "remote work is not ordinary away state")
        T.equal(Location.Observe(record, order, 1000), "AWAY_FOR_WORK",
            "remote state observation")
        T.equal(events, 1, "location transition emits one event")
        T.equal(record.runtime.workLocation.state, "AWAY_FOR_WORK",
            "location projection state")
        T.truthy(Location.Clear(record, order.id), "location projection clears")
    end)

    T.test("work_output_service", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local serial = 0
        local dirtyCount = 0
        local recordInventory = {}
        local worldObjects = {}
        local movedTo, haltedReason, animations, transferred, recordedActivity = nil, nil, {}, 0, 0
        local storageRevision, storageWeight, storageMaxWeight = 1, 0, 100
        local reservedOwners = {}
        local abstractDeposited = {}

        local square = {
            getWorldObjects = function() return worldObjects end,
            removeWorldObject = function(_, obj)
                for index = 1, #worldObjects do
                    if worldObjects[index] == obj then
                        table.remove(worldObjects, index)
                        return true
                    end
                end
                return false
            end,
        }

        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if x == 10 and y == 10 and z == 0 then return square end
                    return nil
                end,
            }
        end

        local npcInventory = {
            items = {},
            canAddItem = function() return true end,
            AddItem = function(self, item)
                self.items[#self.items + 1] = item
                local ft = item:getFullType()
                recordInventory[ft] = recordInventory[ft] or {
                    id = "inv:" .. ft, type = ft, stack = 0,
                }
                recordInventory[ft].stack = recordInventory[ft].stack + 1
                return true
            end,
            getItems = function(self) return self.items end,
        }

        local body = {
            x = 10.5, y = 10.5, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getInventory = function() return npcInventory end,
        }

        local record = {
            id = "npc:1", name = "Alice", x = 10.5, y = 10.5, z = 0,
            affiliation = { communityID = "col:1" },
            runtime = {},
        }

        local storage = {
            id = "stor:1", revision = storageRevision,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
            },
            HomeDutyService = {
                GetBase = function() return { id = "base:1", factionId = "f1", settlementId = "s1" } end,
            },
            StockpileAccessService = {
                FindNearest = function()
                    return { id = "node:1", storageId = "stor:1", x = 20, y = 20, z = 0 }
                end,
            },
            ColonyStorageRepository = {
                Get = function(id) return id == "stor:1" and storage or nil end,
            },
            ColonyStorageService = {
                GetStorageRevision = function(s) return s.revision end,
                HasStorageChanged = function(id, obs)
                    return id == "stor:1" and storage.revision ~= obs
                end,
                LiveNPCSource = function(_, item, quantity)
                    return {
                        item = item, quantity = quantity,
                        preview = function()
                            return { { type = item.type, stack = quantity, unitWeight = 5 } }
                        end,
                    }
                end,
                ReserveOutputCapacity = function(_, preview, owner)
                    local req = 0
                    for _, r in ipairs(preview) do req = req + (r.unitWeight * r.stack) end
                    if storageWeight + req > storageMaxWeight then
                        return false, "storage_full", { requiredWeight = req }
                    end
                    reservedOwners[owner] = req
                    return true, "reserved", { requiredWeight = req }
                end,
                ReleaseOutputCapacity = function(owner)
                    reservedOwners[owner] = nil
                    return true
                end,
                TransferIntoStorage = function(_, source, qty)
                    if storageWeight + qty * 5 > storageMaxWeight then
                        return false, "storage_full"
                    end
                    storageWeight = storageWeight + qty * 5
                    storage.revision = storage.revision + 1
                    transferred = transferred + qty
                    return true
                end,
                DepositProductionItems = function(_, products)
                    if storageWeight + 10 > storageMaxWeight then
                        return false, "storage_full"
                    end
                    for _, p in ipairs(products) do
                        abstractDeposited[#abstractDeposited + 1] = p
                    end
                    storageWeight = storageWeight + 10
                    storage.revision = storage.revision + 1
                    return true, products
                end,
                RecordActivity = function() recordedActivity = recordedActivity + 1 end,
            },
            Inventory = {
                EnsureRecordInventory = function() return { items = recordInventory } end,
                CaptureLooseInventory = function() return true end,
                AddItems = function(_, specs)
                    for _, spec in ipairs(specs) do
                        recordInventory[spec.type] = recordInventory[spec.type] or {
                            id = "inv:" .. spec.type, type = spec.type, stack = 0,
                        }
                        recordInventory[spec.type].stack = recordInventory[spec.type].stack + spec.stack
                    end
                    return true
                end,
            },
            BehaviorCommon = {
                MoveRecord = function(_, _, x, y, z) movedTo = { x = x, y = y, z = z } end,
                HaltMovement = function(_, _, reason) haltedReason = reason end,
            },
            AnimationScenes = {
                Request = function(r, _, sceneId)
                    animations[#animations + 1] = sceneId
                    r.runtime.lastAnimationScene = { id = sceneId, reason = "completed" }
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkOutputService.lua")
        local Output = PNC.WorkOutputService

        -- 1. Ground capture + EnsureOutputEffect
        local target = { key = "tree:10:10:0" }
        local before = Output.CaptureGroundOutput(square, nil, nil, { snapshotOnly = true })
        local modData = {}
        local worldItem = {
            getID = function() return "log-101" end,
            getFullType = function() return "Base.Log" end,
            getModData = function() return modData end,
        }
        worldObjects[1] = {
            getItem = function() return worldItem end,
            transmitModData = function() end,
        }

        local effect = Output.EnsureOutputEffect(target, "LIVE", {}, {
            ownerKey = target.key, kind = "LUMBER_OUTPUT", x = 10, y = 10, z = 0,
            markDirty = function() dirtyCount = dirtyCount + 1 end,
        })
        T.truthy(effect, "EnsureOutputEffect creates durable effect")
        local captured = Output.CaptureGroundOutput(square, before, effect, {
            markDirty = function() dirtyCount = dirtyCount + 1 end,
        })
        T.equal(captured, 1, "CaptureGroundOutput captures new world object")
        T.equal(effect.itemCount, 1, "effect itemCount updated")
        T.equal(modData.PNC_WorkOutputEffectID, effect.id, "world item stamped with effect id")
        T.equal(Output.EnsureOutputEffect(target, "LIVE", {}, {}).id, effect.id,
            "EnsureOutputEffect is idempotent")

        -- 2. Storage full backoff -> HasStorageChanged invalidates retry -> travel & deposit
        storageMaxWeight = 2 -- too small for weight=5
        local ctx = { id = "job:1", phase = "OUTPUT_APPROACH", pendingOutput = effect }
        local ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.truthy(ok and not done, "first tick starts grab animation")
        T.equal(reason, "grabbing_work_output", "reports grabbing_work_output while anim runs")

        ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.truthy(ok, "second tick finishes grab and enters stockpile check")
        T.falsy(done, "blocked when storage full")
        T.equal(ctx.phase, "WAITING_FOR_STOCKPILE", "enters WAITING_FOR_STOCKPILE")
        T.equal(reason, "storage_full", "reports storage_full")

        now = now + 1000 -- still inside retry window
        ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.falsy(done, "stays waiting during retry window")
        T.equal(reason, "waiting_for_work_stockpile", "backoff preserves retry timer")

        storageMaxWeight = 100
        storage.revision = storage.revision + 1 -- storage mutation invalidates backoff
        ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.falsy(done, "resumes travel to stockpile immediately after storage revision change")
        T.equal(ctx.phase, "OUTPUT_DESTINATION_APPROACH", "switches to destination approach")
        T.equal(movedTo.x, 20, "moves toward stockpile node x")

        body.x, body.y = 20, 20
        ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.truthy(ok and not done, "arrival tick starts deposit animation")
        T.equal(reason, "depositing_work_output", "reports depositing_work_output while anim runs")

        ok, done, reason = Output.TickLiveDelivery(ctx, record, body, effect, now)
        T.truthy(ok and done, "deposit completion transfers output to colony storage")
        T.equal(transferred, 1, "TransferIntoStorage called for captured log")
        T.equal(recordedActivity, 1, "RecordActivity logged store event")
        T.equal(effect.state, "APPLIED", "effect marked APPLIED")
        T.equal(effect.pickupState, "STOCKPILE", "effect pickupState marked STOCKPILE")
        T.equal(next(reservedOwners), nil, "output capacity reservation released")

        -- 3. Direct NPC inventory output + TickLiveDelivery (no ground grab)
        local cropTarget = { id = "order:farm:1" }
        local cropEffect = Output.EnsureOutputEffect(cropTarget, "LIVE", {}, {
            ownerKey = cropTarget.id, kind = "FARMING_OUTPUT", x = 15, y = 15, z = 0,
        })
        local capOK = Output.CaptureInventoryOutput(cropEffect, {
            { fullType = "Base.Potato", quantity = 2 },
        }, { record = record, addToInventory = true })
        T.truthy(capOK, "CaptureInventoryOutput adds directly to record inventory")
        T.equal(cropEffect.pickupState, "NPC_INVENTORY", "pickupState starts in NPC_INVENTORY")
        T.equal(cropEffect.totalQuantity, 2, "totalQuantity reflects stacked harvest")

        local farmCtx = { id = "order:farm:1", pendingOutput = cropEffect }
        body.x, body.y = 20, 20
        ok, done, reason = Output.TickLiveDelivery(farmCtx, record, body, cropEffect, now)
        T.truthy(ok and not done, "direct inventory output starts deposit animation")
        ok, done, reason = Output.TickLiveDelivery(farmCtx, record, body, cropEffect, now)
        T.truthy(ok and done, "direct inventory output deposits cleanly without ground grab")
        T.equal(transferred, 3, "transfers both potatoes into colony storage")

        -- 4. Abstract direct ColonyStorage delivery
        local absTarget = { id = "order:fish:abstract" }
        local absEffect = Output.EnsureOutputEffect(absTarget, "ABSTRACT", {
            { fullType = "Base.Pike", quantity = 1 },
        }, { ownerKey = absTarget.id, kind = "FISHING_OUTPUT", x = 5, y = 5, z = 0 })
        local absCtx = { id = "order:fish:abstract", pendingOutput = absEffect }
        local absOK, absReason = Output.FlushAbstractDelivery(absCtx, record, absEffect)
        T.truthy(absOK, "FlushAbstractDelivery deposits into ColonyStorage in abstract mode")
        T.equal(absReason, "ABSTRACT_STORAGE_ACCEPTED", "abstract storage reason returned")
        T.equal(absEffect.state, "APPLIED", "abstract effect marked APPLIED")
        T.equal(#abstractDeposited, 1, "DepositProductionItems invoked for abstract output")
    end)

    T.test("work_policy", function()
        -- uses shared kernel T
        PNC = {
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            WorkDefinitions = {
                COLONY_JOBS = { "Constructor", "MedicalCare" },
            },
        }

        local Policy = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")

        T.equal(Policy.GetPriority({}, "Constructor"), 3,
            "missing policy did not preserve the default priority")
        T.equal(Policy.GetPriority({ allowedJobs = { Constructor = false } },
            "Constructor"), 0, "legacy disabled boolean was not migrated")
        T.equal(Policy.GetPriority({ allowedJobs = { Constructor = true } },
            "Constructor"), 3, "legacy enabled boolean did not migrate")
        T.equal(Policy.GetPriority({ jobPriorities = { Constructor = 1 } },
            "Constructor"), 1, "numeric priority was not read")
        T.equal(Policy.NormalizePriority(99), 4, "priority was not clamped")
        T.equal(Policy.NormalizePriority(-2), 0, "disabled priority was not clamped")

        local record = { allowedJobs = { Constructor = true } }
        T.equal(Policy.SetPriority(record, "Constructor", 1), 1,
            "priority mutation failed")
        T.equal(record.jobPriorities.Constructor, 1,
            "canonical priority was not written")
        T.truthy(record.allowedJobs.Constructor,
            "legacy enabled compatibility value was not written")
        T.equal(Policy.SetPriority(record, "Constructor", 0), 0,
            "priority disable mutation failed")
        T.falsy(record.allowedJobs.Constructor,
            "legacy compatibility value was not disabled")
        T.falsy(Policy.HasAnyEnabled(record, { "Constructor" }),
            "all disabled jobs were reported as enabled")

        local Priority = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskPriority.lua")
        T.truthy(Priority.Compare({ precedence = "NORMAL_WORK", urgency = 0.5,
            workPriority = 1, createdAt = 2, taskId = "first" }, {
            precedence = "NORMAL_WORK", urgency = 0.5,
            workPriority = 4, createdAt = 1, taskId = "second" }) > 0,
            "priority 1 did not outrank priority 4")
    end)

    T.test("work_toil_runner", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local dirtyMarks = 0
        local movedCalls, haltCalls, resetCalls = 0, 0, 0
        local ensureCalls, collectCalls, workTicks = 0, 0, 0
        local toolOwned = false
        local inputsReady = false
        local movementRecovery = { phase = "moving", active = true, watchable = true }

        local body = {
            x = 0, y = 0, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }

        local record = {
            id = "npc:worker", x = 0, y = 0, z = 0, runtime = {},
            orderSpec = { kind = "production_work", operation = "FARMING", phase = "ENSURE_TOOLS" },
        }

        PNC = {
            Core = { Now = function() return now end },
            Registry = {
                Get = function(id) return id == "npc:worker" and record or nil end,
                GetLiveZombie = function(id) return id == "npc:worker" and body or nil end,
            },
            WorkRepository = { MarkDirty = function() dirtyMarks = dirtyMarks + 1 end },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                MoveRecord = function() movedCalls = movedCalls + 1 end,
                HaltMovement = function() haltCalls = haltCalls + 1 end,
            },
            PathService = {
                GetMovementRecoveryState = function() return movementRecovery end,
                Commands = {
                    Reset = function() resetCalls = resetCalls + 1; return true end,
                },
            },
            WorkItemService = {
                OperationHasRequirements = function(op) return op == "FARMING" end,
                Ensure = function()
                    ensureCalls = ensureCalls + 1
                    return toolOwned, toolOwned and nil or "TOOL_MISSING"
                end,
                PrepareForWorker = function(order)
                    order.waitingReason = "WAITING_FOR_WORK_ITEM"
                    return true, "WAITING_FOR_WORK_ITEM"
                end,
            },
            WorkService = {
                Commands = {
                    CollectInputs = function()
                        collectCalls = collectCalls + 1
                        if inputsReady then return true end
                        return false, "INPUT_PENDING"
                    end,
                },
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")
        local Runner = PNC.WorkToilRunner

        -- 1. ObserveLiveApproach backoff, stall recovery, exhausted stall, arrival
        local pos = { x = 10, y = 10, z = 0, arriveDistance = 1.0 }
        movementRecovery = { phase = "backoff", nativeBackoff = true, watchable = true }
        local state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "backoff", "respects native backoff without firing extra stall reset")

        now = now + 4000
        movementRecovery = { phase = "moving", nativeBackoff = false, watchable = true }
        state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "moving", "moving while within stall timeout")

        now = now + 13000
        state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "recovered", "first stall resets PathService")
        T.equal(resetCalls, 1, "PathService Reset invoked once")

        now = now + 16000
        state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "recovered", "second stall resets PathService")
        T.equal(resetCalls, 2, "PathService Reset invoked twice")

        now = now + 16000
        state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "stalled", "third stall reports stalled when maxRecoveries reached")

        body.x, body.y = 9.5, 10
        state = Runner.ObserveLiveApproach(record, body, "tile:10:10", pos, now)
        T.equal(state, "arrived", "arrives inside envelope and clears watch")
        T.equal(record.runtime.workApproachWatch.default, nil, "watch cleared on arrival")
        T.truthy(haltCalls >= 1, "halts movement on arrival")

        -- 2. Full 5-phase RunToilStep orchestration
        local delivered = false
        local order = {
            id = "wo:farm:1",
            operation = "FARMING",
            workerId = "npc:worker",
            executionMode = "LIVE",
            requiresInputs = true,
            x = 5, y = 5, z = 0,
            phase = Runner.PHASES.ENSURE_TOOLS,
        }
        local adapter = {
            workTarget = function(o)
                workTicks = workTicks + 1
                if workTicks < 2 then return "working", "PLOWING" end
                o.outputEffect = { id = "eff:1", state = "PENDING" }
                return "output_ready", "HARVESTED"
            end,
            deliverOutputs = function()
                delivered = true
                return true, "COMPLETED"
            end,
        }

        -- Tool missing triggers PrepareForWorker and pauses in ENSURE_TOOLS
        local ok, reason = Runner.RunToilStep(order, nil, adapter)
        T.falsy(ok, "pauses when tool missing")
        T.equal(reason, "WAITING_FOR_WORK_ITEM", "queues/reports work item pickup wait")
        T.equal(order.phase, Runner.PHASES.ENSURE_TOOLS, "stays in ENSURE_TOOLS")

        -- Tool acquired -> moves to COLLECT_INPUTS -> waits until inputs ready
        toolOwned = true
        ok, reason = Runner.RunToilStep(order, nil, adapter)
        T.falsy(ok, "pauses when inputs not yet collected")
        T.equal(order.phase, Runner.PHASES.COLLECT_INPUTS, "advanced to COLLECT_INPUTS")
        T.equal(collectCalls, 1, "CollectInputs attempted")

        -- Inputs collected -> moves to APPROACH_TARGET -> walks toward (5,5)
        inputsReady = true
        body.x, body.y = 0, 0
        ok, reason = Runner.RunToilStep(order, nil, adapter)
        T.truthy(ok, "moves toward target during APPROACH_TARGET")
        T.equal(order.phase, Runner.PHASES.APPROACH_TARGET, "advanced to APPROACH_TARGET")
        T.equal(record.orderSpec.phase, Runner.PHASES.APPROACH_TARGET,
            "record.orderSpec.phase synced")

        -- Arrive at target -> enters WORK_TARGET
        body.x, body.y = 5, 5
        ok, reason = Runner.RunToilStep(order, nil, adapter)
        T.truthy(ok and reason == "PLOWING", "first WORK_TARGET tick reports working")
        T.equal(order.phase, Runner.PHASES.WORK_TARGET, "advanced to WORK_TARGET")

        -- Second WORK_TARGET tick finishes -> transitions to DELIVER_OUTPUTS and runs delivery
        ok, reason = Runner.RunToilStep(order, nil, adapter)
        T.truthy(ok and reason == "COMPLETED", "deliverOutputs completes toil pipeline")
        T.truthy(delivered, "deliverOutputs invoked")

        -- 3. Abstract mode skips physical movement directly to WORK_TARGET -> DELIVER_OUTPUTS
        local abstractOrder = {
            id = "wo:farm:2",
            operation = "FARMING",
            workerId = "npc:worker",
            executionMode = "ABSTRACT",
            requiresInputs = false,
            x = 50, y = 50, z = 0,
            phase = Runner.PHASES.ENSURE_TOOLS,
        }
        delivered = false
        workTicks = 1 -- next tick triggers output_ready immediately
        ok, reason = Runner.RunToilStep(abstractOrder, nil, adapter)
        T.truthy(ok and reason == "COMPLETED", "abstract toil reaches completion cleanly")
        T.truthy(delivered, "abstract delivery runs on completion")
    end)

    T.test("work_ui_diagnostics", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = copy(v) end
            return out
        end

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return { TYPE_ID = 1 } end

        local orders = {
            farming = {
                id = "work:farming", operation = "FARMING", colonyId = "c1",
                workerId = "npc:farm", status = "WORKING", phase = "WORK_TARGET",
                requiredWork = 4, progress = 2, payload = {},
            },
            fishing = {
                id = "work:fishing", operation = "FISHING", colonyId = "c1",
                workerId = "npc:fish", status = "WAITING_RESOURCE",
                phase = "ENSURE_TOOLS", blockedReason = "FISHING_TOOL_MISSING",
                requiredWork = 1, progress = 0, payload = {},
            },
            corpse = {
                id = "work:corpse", operation = "CORPSE_HAUL", colonyId = "c1",
                workerId = "npc:haul", status = "BLOCKED",
                phase = "SOURCE_APPROACH", blockedReason = "no_approach_point",
                requiredWork = 1, progress = 0, payload = {},
            },
        }

        local records = {
            ["npc:farm"] = {
                id = "npc:farm", name = "Farmer",
                runtime = { workOrderId = "work:farming" },
            },
            ["npc:fish"] = {
                id = "npc:fish", name = "Angler",
                runtime = { workOrderId = "work:fishing" },
            },
            ["npc:haul"] = {
                id = "npc:haul", name = "Hauler",
                runtime = { workOrderId = "work:corpse" },
            },
        }

        PNC = {
            Core = { DeepCopy = copy },
            Translation = { GetKey = function() return nil end },
            WorkDefinitions = {
                STATUS = {
                    QUEUED = "QUEUED",
                    WAITING_FOR_WORKER = "WAITING_FOR_WORKER",
                    WAITING_RESOURCE = "WAITING_RESOURCE",
                    BLOCKED = "BLOCKED",
                    WORKING = "WORKING",
                },
            },
            WorkItemService = {
                Check = function(record, operation)
                    if operation == "FARMING" and record and record.id == "npc:farm" then
                        return {
                            operation = "FARMING", ok = true, state = "READY",
                            role = "primary_tool",
                            selected = { fullType = "Base.HandFork" },
                            requirements = {
                                { role = "primary_tool", selected = { fullType = "Base.HandFork" } },
                            },
                        }
                    end
                    return nil
                end,
                Status = function() return { state = "READY" } end,
            },
            WorkRepository = {
                Get = function(id)
                    for _, order in pairs(orders) do
                        if order.id == id then return order end
                    end
                    return nil
                end,
            },
            Registry = {
                Get = function(id) return records[id] end,
            },
            WorkService = {
                Internal = {
                    terminal = function() return false end,
                    copy = copy,
                    workLocationState = function() return nil end,
                    locationPolicy = function() return nil end,
                },
                Queries = {
                    List = function()
                        return { orders.farming, orders.fishing, orders.corpse }
                    end,
                },
            },
            NameplatePresentation = {},
            SettlementManagementFacilityActions = { Internal = {} },
            FacilityDefinitions = {
                GetLevel = function()
                    return {
                        componentLimits = {
                            ["growing.plot"] = { kind = "region", maxTotalTiles = 64 },
                        },
                    }
                end,
            },
        }

        local Snapshots = T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_Snapshots.lua")

        local farmInfo = Snapshots.BuildActionInformation(records["npc:farm"])
        T.equal(farmInfo.operation, "FARMING", "farming action info resolves operation")
        T.equal(farmInfo.phase, "WORK_TARGET", "farming action info surfaces active toil phase")
        T.equal(farmInfo.toilPhase, "WORK_TARGET", "farming action info preserves toilPhase")
        T.equal(farmInfo.percent, 50, "farming action info computes completion percent")
        T.equal(farmInfo.activityItemFullType, "Base.HandFork",
            "farming action info resolves active tool fullType from WorkItemService")

        local fishInfo = Snapshots.BuildActionInformation(records["npc:fish"])
        T.equal(fishInfo.waitingFor, "resource", "fishing resource wait inferred uniformly")
        T.equal(fishInfo.waitingReason, "FISHING_TOOL_MISSING",
            "fishing waitingReason surfaces missing tool reason")

        local corpseInfo = Snapshots.BuildActionInformation(records["npc:haul"])
        T.equal(corpseInfo.waitingReason, "no_approach_point",
            "corpse haul blocked reason surfaces in action waitingReason")

        local taskRows = Snapshots.Queries.BuildTaskSnapshot("c1")
        local byOp = {}
        for _, row in ipairs(taskRows) do byOp[row.operation] = row end
        T.equal(byOp.FARMING.toilPhase, "WORK_TARGET", "task snapshot includes toilPhase for FARMING")
        T.equal(byOp.FARMING.activityItemFullType, "Base.HandFork",
            "task snapshot includes farming tool item type")
        T.equal(byOp.FISHING.waitingReason, "FISHING_TOOL_MISSING",
            "task snapshot includes waitingReason for FISHING")
        T.equal(byOp.CORPSE_HAUL.phase, "SOURCE_APPROACH",
            "task snapshot includes phase for CORPSE_HAUL")

        package.preload["PNC/UI/Shared/PNC_ColonyUIShared"] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                Text = function(value, fallback) return value or fallback end,
                SettlementReason = function(reason)
                    return reason and ("REASON:" .. tostring(reason)) or nil
                end,
            }
        end

        local ActivityPresentation = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistActivityPresentation.lua")
        T.contains(ActivityPresentation.Current({ actionInformation = farmInfo }),
            "FARMING (WORK_TARGET)", "activity presentation renders FARMING phase")
        T.contains(ActivityPresentation.Current({ actionInformation = fishInfo }),
            "missing fishing rod", "activity presentation renders FISHING missing tool reason")
        T.contains(ActivityPresentation.Current({ actionInformation = corpseInfo }),
            "no reachable work point",
            "activity presentation renders CORPSE_HAUL blocked reason")

        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplatePresentation_Actions.lua")
        local NameplateActions = PNC.NameplatePresentation
        local npFarm = NameplateActions.WorkActionStatus({ actionInformation = farmInfo })
        T.contains(npFarm, "Farming", "nameplate renders Farming verb")
        T.contains(npFarm, "work target", "nameplate renders FARMING toil phase")
        local npFish = NameplateActions.WorkActionStatus({ actionInformation = fishInfo })
        T.contains(npFish, "Fishing", "nameplate renders Fishing verb")
        T.contains(npFish, "FISHING TOOL MISSING", "nameplate renders waiting reason")
        local npCorpse = NameplateActions.WorkActionStatus({ actionInformation = corpseInfo })
        T.contains(npCorpse, "Hauling corpses", "nameplate renders CorpseHaul verb")
        T.contains(npCorpse, "no approach point", "nameplate renders blocked reason")

        -- Verify UI growing.plot validation accepts unplowed arable soil via Farming/ISFarmingMenu
        local RealGridRegion = T.load(
            "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/World/PC_GridRegion.lua")
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return RealGridRegion
        end
        package.preload["PNC/UI/SettlementManagement/PNC_SettlementManagement_SelectorSupport"] = function()
            local baseBox = { levels = { [0] = { [20] = { 10, 12 } } } }
            return {
                Tr = function(_, fallback) return fallback end,
                BaseRegion = function() return baseBox end,
                FacilityRegion = function() return baseBox end,
                UsedGuideLayers = function() return {} end,
                EmptyRegion = function() return { levels = {} } end,
                ValidateConnected = function() return true, nil end,
            }
        end
        T.load("ProjectHoomans", "shared", "PNC/Core/Farming/PNC_Farming.lua")

        local squareGrid = {}
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squareGrid[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end
        CFarmingSystem = {
            instance = {
                getLuaObjectOnSquare = function(_, sq) return sq and sq.plant or nil end,
            },
        }
        ISFarmingMenu = {
            canDigHere = function(list)
                local sq = list and list[1]
                return sq and sq.arable == true or false
            end,
        }

        T.load("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FacilityActions_Area.lua")

        squareGrid["10:20:0"] = { arable = true }
        local opts = PNC.SettlementManagementFacilityActions.Internal.AreaOptions(
            {}, { id = "farm:1", definitionId = "farm", level = 1 }, nil, function() end, "growing.plot")
        T.contains(opts.instruction, "arable soil",
            "growing.plot help instruction mentions arable soil")
        local plotRegion = { levels = { [0] = { [20] = { 10, 10 } } } }
        local okArable, errArable = opts.validate(plotRegion, { tileCount = 1 })
        T.equal(okArable, true, "unplowed arable square passes growing.plot validation: " .. tostring(errArable))
        T.equal(errArable, nil, "no error returned for unplowed arable soil")

        squareGrid["10:20:0"] = { arable = false }
        local okBarren, errBarren = opts.validate(plotRegion, { tileCount = 1 })
        T.equal(okBarren, false, "non-arable square rejected for growing.plot")
        T.equal(errBarren, "REASON:FARMLAND_REQUIRED",
            "non-arable square maps to canonical FARMLAND_REQUIRED settlement reason")
    end)

    T.test("work_zone_service", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local GridRegion = T.load(
            "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/World/PC_GridRegion.lua")
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return GridRegion
        end
        local CoreZones = T.load(
            "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/World/PC_ZoneRegistry.lua")
        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return CoreZones
        end

        local clock = 100
        PNC = {
            Core = {
                Now = function() return clock end,
            },
            WorkDefinitions = {
                PRIORITY = { NORMAL_WORK = 40, FORCED_ORDER = 90 },
                JobForOperation = function(op)
                    if op == "FARMING" then return "Farmer" end
                    if op == "LUMBER" then return "Lumber" end
                    return nil
                end,
            },
            WorkPolicy = {
                IsEnabled = function(record, job)
                    return record and record.jobs and record.jobs[job] ~= false
                end,
                WorkServicePriority = function(record, job)
                    return record and record.priorityByJob and record.priorityByJob[job] or 45
                end,
            },
        }

        local WorkZone = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkZoneService.lua")

        local zone = T.truthy(WorkZone.CreateZone({
            id = "zone:farm:1",
            operation = "FARMING",
            colonyId = "colony-1",
            bounds = { minX = 10, maxX = 11, minY = 20, maxY = 21, z = 0 },
        }))
        T.equal(zone.id, "zone:farm:1", "CreateZone stores canonical zone id")
        T.equal(zone.enabled, true, "new zone defaults to enabled")
        T.truthy(CoreZones.get("zone:farm:1"), "CreateZone registers geometry in PC_ZoneRegistry")

        local listed = WorkZone.ListZones({ colonyId = "colony-1", operation = "FARMING" })
        T.equal(#listed, 1, "ListZones filters by colonyId and operation")

        -- Bounded cursor scanning covers all 4 tiles across two 2-tile steps
        local seenFirst = {}
        local okScan1, scanned1 = WorkZone.ScanStep("zone:farm:1", function(x, y)
            seenFirst[#seenFirst + 1] = tostring(x) .. ":" .. tostring(y)
        end, { budget = 2 })
        T.equal(okScan1, true, "first bounded scan step succeeds")
        T.equal(scanned1, 2, "first bounded scan visits budget=2 tiles")
        T.equal(seenFirst[1], "10:20", "scan starts at top-left tile")
        T.equal(seenFirst[2], "11:20", "scan advances horizontally first")

        local seenSecond = {}
        local okScan2, scanned2 = WorkZone.ScanStep("zone:farm:1", function(x, y)
            seenSecond[#seenSecond + 1] = tostring(x) .. ":" .. tostring(y)
        end, { budget = 2 })
        T.equal(okScan2, true, "second bounded scan step succeeds")
        T.equal(scanned2, 2, "second bounded scan visits remaining 2 tiles")
        T.equal(seenSecond[1], "10:21", "cursor continues across row boundary")
        T.equal(seenSecond[2], "11:21", "cursor finishes bottom-right tile")

        -- Target claims enforce TTL exclusivity and allow renewal / release
        local okClaim1 = WorkZone.ClaimTarget("zone:farm:1", "10:20:0", "npc:a", { ttlSeconds = 5 })
        T.equal(okClaim1, true, "worker a claims target tile")
        local okConflict, conflictReason = WorkZone.ClaimTarget("zone:farm:1", "10:20:0", "npc:b")
        T.equal(okConflict, false, "worker b cannot steal active target claim")
        T.equal(conflictReason, "TARGET_CLAIMED", "active claim returns TARGET_CLAIMED")

        local okRenew = WorkZone.RenewTarget("zone:farm:1", "10:20:0", "npc:a", 10)
        T.equal(okRenew, true, "worker a can renew active TTL claim")
        clock = clock + 11
        local okTakeover = WorkZone.ClaimTarget("zone:farm:1", "10:20:0", "npc:b", { ttlSeconds = 5 })
        T.equal(okTakeover, true, "worker b can claim tile once previous TTL expires")
        T.equal(WorkZone.ReleaseTarget("zone:farm:1", "10:20:0", "npc:b"), true,
            "worker b releases target claim cleanly")

        -- Dual-mode dispatch: autonomous WorkPolicy vs manual AssignWorker
        local autonomousWorker = {
            id = "npc:auto",
            jobs = { Farmer = true },
            priorityByJob = { Farmer = 55 },
        }
        local disabledWorker = { id = "npc:off", jobs = { Farmer = false } }
        local modeAuto, prioAuto = WorkZone.ResolveDispatchMode(zone, autonomousWorker)
        T.equal(modeAuto, "NORMAL_WORK", "enabled worker uses autonomous NORMAL_WORK mode")
        T.equal(prioAuto, 55, "autonomous mode uses WorkPolicy priority")
        local modeOff, reasonOff = WorkZone.ResolveDispatchMode(zone, disabledWorker)
        T.equal(modeOff, nil, "disabled Farmer job cannot claim zone autonomously")
        T.equal(reasonOff, "JOB_DISABLED", "disabled worker returns JOB_DISABLED")

        T.truthy(WorkZone.AssignWorker("zone:farm:1", "npc:off"), "manual AssignWorker succeeds")
        local modeForced, prioForced = WorkZone.ResolveDispatchMode(zone, disabledWorker)
        T.equal(modeForced, "FORCED_ORDER", "explicitly assigned worker uses FORCED_ORDER mode")
        T.equal(prioForced, 90, "FORCED_ORDER uses forced priority")
        WorkZone.ClaimTarget("zone:farm:1", "11:20:0", "npc:off", { ttlSeconds = 5 })
        T.truthy(WorkZone.UnassignWorker("zone:farm:1", "npc:off"), "UnassignWorker removes assignment")
        T.equal(zone.claims["11:20:0"], nil, "UnassignWorker releases worker claims")

        local okDisable = WorkZone.DisableZone("zone:farm:1")
        T.equal(okDisable, true, "DisableZone updates zone enabled flag")
        T.equal(zone.enabled, false, "disabled zone marks enabled=false")
        local okDisabledClaim, disabledReason = WorkZone.ClaimTarget("zone:farm:1", "10:20:0", "npc:a")
        T.equal(okDisabledClaim, false, "disabled zone rejects target claims")
        T.equal(disabledReason, "WORK_ZONE_DISABLED", "disabled zone returns WORK_ZONE_DISABLED")

        T.equal(WorkZone.DeleteZone("zone:farm:1"), true, "DeleteZone removes work zone")
        T.equal(WorkZone.GetZone("zone:farm:1"), nil, "deleted zone is no longer retrievable")
        T.equal(CoreZones.get("zone:farm:1"), nil, "DeleteZone removes geometry from PC_ZoneRegistry")
    end)

    T.test("workshop_build_station_handoff", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
        })

        PsychopatzCore = {
            UI = {
                Theme = { colors = {} },
                ImageResolver = { Resolve = function() return nil end },
            },
        }
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return {}
        end
        package.preload["PNC/Core/Settlement/PNC_FacilityState"] = function()
            return { IsBuilt = function() return true end }
        end

        getText = function(key) return key end
        getTexture = function() return nil end
        getItemNameFromFullType = function(fullType) return fullType end

        PNC = {
            Translation = { GetKey = function(_, key) return key end },
            WorkDefinitions = {
                CRAFTING_SKILL_ORDER = { "Blacksmithing" },
                GetProductionSkillLabel = function(_, skill) return skill end,
                GetStationSkillProfile = function(_, stationId)
                    return stationId == "forge" and { "Blacksmithing" } or {}
                end,
            },
            FacilityDefinitions = { ByID = {
                stockpile = true, workshop = true, forge = true,
            } },
        }

        function PNC.FacilityDefinitions.Get(id)
            if id == "workshop" then
                return {
                    id = id, legacyOnly = true, category = "production",
                    displayNameKey = id, descriptionKey = id,
                    buildCosts = {{ fullType = "Base.Money", amount = 1 }},
                }
            end
            if id == "forge" then
                return {
                    id = id, category = "production", directWorkstation = true,
                    stationId = id, displayNameKey = id, descriptionKey = id,
                    buildRecipeObjectInfoName = "Base.Forge",
                    buildCosts = {{ fullType = "Base.IronBar", amount = 1 }},
                }
            end
            return nil
        end

        function PNC.FacilityDefinitions.GetLevel(_id, _level)
            return { requiredHQLevel = 1 }
        end

        PNC.BuildRecipeCatalog = {
            Get = function(objectInfoName)
                if objectInfoName ~= "Base.Forge" then return nil end
                return {
                    objectInfoName = objectInfoName, displayName = "Forge",
                    category = "Blacksmithing", requirements = {},
                }
            end,
        }

        local BuildUI = T.load("ProjectHoomans", "client",
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FacilityBuildCatalog.lua")
        local settlement = { hqLevel = 1, facilities = {
            { definitionId = "stockpile", constructionState = "BUILT" },
        } }

        local normal = BuildUI.BuildOptions(settlement, { rows = {} }, {})
        local forgeOption
        for _, option in ipairs(normal) do
            T.falsy(option.id == "workshop",
                "legacy workshop leaked into the facility catalog")
            if option.id == "forge" then forgeOption = option end
        end
        T.truthy(forgeOption, "Forge was missing from the facility build catalog")
        T.equal(forgeOption.buildRecipeObjectInfoName, "Base.Forge",
            "Forge option lost its native object identity")
        T.equal(forgeOption.buildRecipe.objectInfoName, "Base.Forge",
            "Forge option did not resolve through BuildRecipeCatalog")

        local opened
        PNC.CommandHub = { ChildController = {
            Open = function(branch, owner, options)
                opened = { branch = branch, owner = owner, options = options }
                return true
            end,
        } }

        local Helpers = T.load("ProjectHoomans", "client",
            "PNC/UI/Workshop/PNC_WorkshopCatalog_Rebuild_Helpers.lua")
        local Internal = Helpers.Internal
        T.equal(Internal.StationTargetId({
            definitionId = "unregistered_alias", facilityId = "forge", id = "forge",
        }), "forge", "station resolver did not choose the registered facility id")
        T.equal(Internal.StationTargetId(nil), nil,
            "station resolver recreated the removed generic workshop fallback")
        T.truthy(Internal.OpenStationBuild({ owner = "owner" }, {
            definitionId = "unregistered_alias", facilityId = "forge", id = "forge",
        }), "Workshop station action did not open the Base branch")
        T.equal(opened.options.focusDefinitionId, "forge",
            "Workshop station action used an unregistered display or alias name")
        T.equal(opened.options.focusObjectInfoName, "Base.Forge",
            "Workshop station action did not carry the native Forge identity")
        T.equal(opened.options.searchText, "forge",
            "Workshop station action did not search the canonical facility id")
    end)
end)

return T.finish("tasking_work.tasking_work_delta")
