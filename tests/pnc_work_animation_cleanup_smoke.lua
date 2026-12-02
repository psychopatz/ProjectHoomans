-- Regression smoke proving production build/work animations ("production.construct",
-- etc.) and PNCWorkOperation stop cleanly when an order completes, aborts, or
-- releases its lease, and never re-trigger on a completed order.

local T = require "tests/support/test"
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

T.finish("pnc_work_animation_cleanup_smoke")
