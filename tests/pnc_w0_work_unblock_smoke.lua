local T = require "tests/support/test"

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

T.finish("pnc_w0_work_unblock_smoke")
