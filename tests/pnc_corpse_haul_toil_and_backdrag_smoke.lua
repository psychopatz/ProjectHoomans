-- End-to-end regression test for live CorpseHaul running WITH real
-- PNC.WorkToilRunner + PNC.AnimationDriver + PNC.AnimationScenes + Back Drag
-- animation (lift -> carry walk/idle -> lower -> clean teardown), plus
-- non-terminal preemption token preservation (no CORPSE_NOT_FOUND cascade).
local T = require "tests/support/test"

T.addPackagePaths({
    { "ProjectHoomans", "shared" },
    { "ProjectHoomans", "server" },
    { "PsychopatzCore", "common" },
})

local now = 50000
local worldHours = 12.0

local function makeSquare(x, y, z)
    return {
        x = x, y = y, z = z or 0,
        corpses = {},
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        getDeadBodys = function(self)
            return {
                size = function() return #self.corpses end,
                get = function(_, idx) return self.corpses[idx + 1] end,
            }
        end,
        removeCorpse = function(self, body)
            for i = #self.corpses, 1, -1 do
                if self.corpses[i] == body then table.remove(self.corpses, i) end
            end
        end,
        addCorpse = function(self, body)
            for i = 1, #self.corpses do
                if self.corpses[i] == body then return end
            end
            self.corpses[#self.corpses + 1] = body
            body.square = self
        end,
    }
end

local squares = {}
for x = 38, 62 do
    for y = 38, 62 do
        squares[x .. ":" .. y .. ":0"] = makeSquare(x, y, 0)
    end
end

getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return squares[math.floor(x) .. ":" .. math.floor(y) .. ":" .. math.floor(z or 0)]
        end,
    }
end
getGameTime = function()
    return { getWorldAgeHours = function() return worldHours end }
end

local bodyVars = {}
local bodyModData = {}
local body = {
    x = 40, y = 40, z = 0,
    moving = true,
    getX = function(self) return self.x end,
    getY = function(self) return self.y end,
    getZ = function(self) return self.z end,
    isMoving = function(self) return self.moving end,
    getForwardDirection = function() return { x = 1, y = 0 } end,
    getModData = function() return bodyModData end,
    setVariable = function(_, k, v) bodyVars[k] = v end,
    clearVariable = function(_, k) bodyVars[k] = nil end,
    getVariableBoolean = function(_, k) return bodyVars[k] == true end,
    getVariableString = function(_, k) return bodyVars[k] and tostring(bodyVars[k]) or "" end,
    faceLocationF = function() end,
}

local record = {
    id = "npc:hauler",
    alive = true,
    presenceState = "live",
    x = 40, y = 40, z = 0,
    runtime = {},
}

local corpse = {
    x = 40.5, y = 40.5, z = 0,
    square = squares["40:40:0"],
    data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok:drag:1" },
    getX = function(self) return self.x end,
    getY = function(self) return self.y end,
    getZ = function(self) return self.z end,
    getSquare = function(self) return self.square end,
    getCurrentSquare = function(self) return self.square end,
    getModData = function(self) return self.data end,
    transmitModData = function() end,
    isAnimal = function() return false end,
}
squares["40:40:0"]:addCorpse(corpse)

local orders = {}
PNC = {
    Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
    Core = {
        Now = function() return now end,
        Distance = function(x1, y1, x2, y2)
            return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        end,
        DeepCopy = function(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, val in pairs(v) do out[k] = val end
            return out
        end,
        Log = function() end,
        LogWarn = function() end,
        GenerateID = function(prefix) return tostring(prefix) .. ":gen" end,
    },
    Registry = {
        Get = function(id) return id == record.id and record or nil end,
        GetLiveZombie = function(id) return id == record.id and body or nil end,
    },
    BodyLifecycle = {
        Corpses = {
            ForEach = function(sq, cb)
                for i = 1, #(sq.corpses or {}) do cb(sq.corpses[i]) end
            end,
            Follow = function(c, nx, ny, nz)
                local dest = squares[math.floor(nx) .. ":" .. math.floor(ny) .. ":" .. math.floor(nz or 0)]
                if not dest then return false, "CORPSE_FOLLOW_DESTINATION_UNAVAILABLE" end
                if c.square and c.square ~= dest then
                    c.square:removeCorpse(c)
                    dest:addCorpse(c)
                end
                c.x, c.y, c.z = nx, ny, nz or 0
                return true
            end,
            Move = function(c, destSq, nx, ny, nz)
                if c.square then c.square:removeCorpse(c) end
                destSq:addCorpse(c)
                c.x, c.y, c.z = nx, ny, nz or 0
                return true
            end,
        },
    },
    WorkDefinitions = {
        STATUS = {
            WAITING_FOR_WORKER = "WAITING_FOR_WORKER",
            TRAVEL_TO_STATION = "TRAVEL_TO_STATION",
            WORKING = "WORKING",
            WAITING_FOR_WORLD = "WAITING_FOR_WORLD",
            WORLD_EFFECT_PENDING = "WORLD_EFFECT_PENDING",
            COMPLETED = "COMPLETED",
            CANCELLED = "CANCELLED",
            FAILED = "FAILED",
            CANCELLING = "CANCELLING",
        },
        JOB_BY_OPERATION = { CORPSE_HAUL = "CorpseHaul" },
        BALANCE = { maxElapsedSeconds = 10 },
        WorkRate = function() return 1 end,
    },
    WorkRepository = {
        Get = function(id) return orders[id] end,
        MarkDirty = function() end,
    },
    WorkService = {
        RegisterTargetProvider = function() end,
        RegisterExecution = function(_, fn) PNC.WorkService._exec = fn end,
        RegisterAbstractExecution = function() end,
        RegisterCompletion = function() end,
        RegisterCompletionRecovery = function() end,
        RegisterReconciler = function() end,
        Commands = {
            SetLiveOrder = function(rec, ord, target, phase)
                rec.orderSpec = {
                    kind = "production_work",
                    workOrderId = ord.id,
                    operation = ord.operation,
                    phase = phase,
                    x = target.x, y = target.y, z = target.z,
                    stopDistance = target.stopDistance,
                }
            end,
            AddProgress = function(id, _, amount)
                local ord = orders[id]
                ord.progress = (ord.progress or 0) + amount
                if ord.progress >= ord.requiredWork then
                    ord.status = "COMPLETED"
                end
                return true
            end,
            Cancel = function(id, reason)
                local ord = orders[id]
                ord.status = "CANCELLED"
                ord.cancellationReason = reason
                return true
            end,
        },
    },
    TaskLeaseService = {
        SetPhase = function() end,
        Get = function(id) return id == "lease:1" and { leaseId = "lease:1" } or nil end,
    },
    BehaviorCommon = {
        ClearCombatTarget = function() end,
        HaltMovement = function() end,
    },
    StockpileAccessService = {
        ContainsFacilityRegionTile = function() return true end,
    },
}

T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationScenes.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkSequence.lua")
T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")
T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")
T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")

local order = {
    id = "work:drag:1",
    operation = "CORPSE_HAUL",
    status = "TRAVEL_TO_STATION",
    phase = "SOURCE_APPROACH",
    workerId = record.id,
    baseId = "base:1",
    requiredWork = 1,
    progress = 0,
    payload = {
        haulToken = "tok:drag:1",
        facilityId = "fac:dump",
        sourceX = 40, sourceY = 40, sourceZ = 0,
        interactionX = 40, interactionY = 40, interactionZ = 0,
        dropX = 50, dropY = 40, dropZ = 0,
    },
}
orders[order.id] = order
local lease = { leaseId = "lease:1", taskId = order.id, npcId = record.id, executionMode = "LIVE" }
record.runtime.taskLeaseId = lease.leaseId

-- 1. With real WorkToilRunner loaded, SOURCE_APPROACH advances cleanly to GRAB_PENDING (no 0% stall!)
T.truthy(PNC.WorkService._exec(order, lease), "SOURCE_APPROACH tick succeeds via WorkToilRunner")
T.equal(order.phase, "GRAB_PENDING", "arrived worker transitions SOURCE_APPROACH -> GRAB_PENDING")

-- 2. WorkSequence runs production.corpse_grab via anim_vars Back Drag Lift
T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence starts Back Drag lift")
T.equal(bodyVars.PNC_AnimActive, true, "Back Drag lift sets PNC_AnimActive=true")
T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "Back Drag lift sets PNC_AnimStyle=carry_drag")
T.equal(bodyVars.PNC_AnimRole, "Carrier", "Back Drag lift sets PNC_AnimRole=Carrier")
T.equal(bodyVars.PNC_AnimPhase, "lift", "Back Drag lift sets PNC_AnimPhase=lift")

-- Complete lift scene after 1100ms
now = now + 1200
PNC.AnimationScenes.Tick(record, body, now)
T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence observes lift completion")
T.equal(PNC.WorkSequence.Status(record, order), "completed", "GRAB_PENDING sequence completes cleanly")

-- 3. Next tick transitions to CARRYING and drives Back Drag Walk/Idle
T.truthy(PNC.WorkService._exec(order, lease), "GRAB_PENDING completes -> CARRYING")
T.equal(order.phase, "CARRYING", "order enters CARRYING phase")
T.equal(bodyVars.PNC_AnimActive, true, "CARRYING sets PNC_AnimActive=true")
T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "CARRYING sets PNC_AnimStyle=carry_drag")
T.equal(bodyVars.PNC_AnimPhase, "carry", "CARRYING sets PNC_AnimPhase=carry")
T.equal(bodyVars.PNC_AnimMoving, true, "moving carrier sets PNC_AnimMoving=true (PNC_CarryDragWalk)")

-- Move halfway toward drop zone and verify corpse follows behind carrier
body.x, body.y = 45, 40
now = now + 200
T.truthy(PNC.WorkService._exec(order, lease), "CARRYING tick advances dragged corpse")
T.truthy(corpse.x < 45 and corpse.x > 44, "dragged corpse follows ~0.55 tiles behind carrier")

-- Pause mid-drag -> switches to PNC_CarryDragIdle
body.moving = false
now = now + 200
T.truthy(PNC.WorkService._exec(order, lease), "paused CARRYING tick stays active")
T.equal(bodyVars.PNC_AnimMoving, false, "paused carrier sets PNC_AnimMoving=false (PNC_CarryDragIdle)")

-- 4. Arrive near drop point -> stops carry drag & enters DROP_PENDING (PNC_CarryDragLower)
body.moving = true
body.x, body.y = 48.2, 40 -- within dropDist (1.75) + 0.35 envelope
now = now + 200
T.truthy(PNC.WorkService._exec(order, lease), "CARRYING arrival transitions to DROP_PENDING")
T.equal(order.phase, "DROP_PENDING", "order enters DROP_PENDING")

T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence starts Back Drag lower")
T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "drop uses carry_drag style")
T.equal(bodyVars.PNC_AnimPhase, "lower", "drop uses lower phase (PNC_CarryDragLower)")

now = now + 1000
PNC.AnimationScenes.Tick(record, body, now)
T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence observes lower completion")
T.equal(PNC.WorkSequence.Status(record, order), "completed", "DROP_PENDING sequence completes")

-- 5. Final tick transfers corpse, completes order, and clears all PNC_Anim* vars
T.truthy(PNC.WorkService._exec(order, lease), "DROP_PENDING commits corpse transfer")
T.equal(order.status, "COMPLETED", "order completes cleanly")
T.equal(corpse.square, squares["50:40:0"], "corpse moved to dump square")
T.equal(bodyVars.PNC_AnimActive, nil, "PNC_AnimActive cleared on completion")
T.equal(bodyVars.PNC_AnimStyle, nil, "PNC_AnimStyle cleared on completion")
T.equal(bodyVars.PNCCorpseCarrying, false, "PNCCorpseCarrying cleared on completion")

-- 6. Non-terminal worker release/preemption preserves corpse token (no CORPSE_NOT_FOUND cascade)
local corpse2 = {
    x = 42.5, y = 40.5, z = 0,
    square = squares["42:40:0"],
    data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok:keep:2", PNC_CorpseHaulTaskId = "work:drag:2" },
    getX = function(self) return self.x end,
    getY = function(self) return self.y end,
    getZ = function(self) return self.z end,
    getSquare = function(self) return self.square end,
    getCurrentSquare = function(self) return self.square end,
    getModData = function(self) return self.data end,
    transmitModData = function() end,
    isAnimal = function() return false end,
}
squares["42:40:0"]:addCorpse(corpse2)
local waitingOrder = {
    id = "work:drag:2",
    operation = "CORPSE_HAUL",
    status = "WAITING_FOR_WORKER",
    phase = "SOURCE_APPROACH",
    workerId = record.id,
    baseId = "base:1",
    requiredWork = 1,
    payload = {
        haulToken = "tok:keep:2",
        facilityId = "fac:dump",
        sourceX = 42, sourceY = 40, sourceZ = 0,
        interactionX = 42, interactionY = 40, interactionZ = 0,
        dropX = 50, dropY = 40, dropZ = 0,
    },
}
orders[waitingOrder.id] = waitingOrder
PNC.CorpseHaulService.Internal.clearWorkRuntime(waitingOrder, "worker_preempted")
T.equal(corpse2.data.PNC_CorpseHaulToken, "tok:keep:2",
    "non-terminal preemption preserves PNC_CorpseHaulToken on corpse")
T.equal(corpse2.data.PNC_CorpseHaulTaskId, nil,
    "non-terminal preemption clears task reservation id")

T.finish("pnc_corpse_haul_toil_and_backdrag_smoke")
