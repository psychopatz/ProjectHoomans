-- Live and abstract tree work progression.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/Production/WorkToilRunner/PNC_WorkToilRunner_Approach"

local Service = PNC.LumberService
local Internal = Service.Internal
local now = Internal.Now
local markDirty = Internal.MarkDirty
local updateRuntime = Internal.UpdateRuntime
local guideToZone = Internal.GuideToZone
local ensureTreeClaim = Internal.EnsureTreeClaim
local selectClaimedTarget = Internal.SelectClaimedTarget
local treeSignature = Internal.TreeSignature
local resolveAbstractTool = Internal.ResolveAbstractTool
local resolveLiveTool = Internal.ResolveLiveTool
local toolFullType = Internal.ToolFullType
local persistLiveToolCondition = Internal.PersistLiveToolCondition
local skillRate = Internal.SkillRate
local WorldEffects = Internal.WorldEffects
local FatigueGate = Internal.FatigueGate
local WorldClock = PNC.WorldClock
    or require "PNC/Core/Base/PNC_WorldClock"

local function currentWorldAgeHours(at)
    if WorldClock and type(WorldClock.GetWorldAgeHours) == "function" then
        local hours, available = WorldClock.GetWorldAgeHours(at, true)
        if available == true and tonumber(hours) ~= nil then
            return tonumber(hours)
        end
    end
    if type(_G and _G.getGameTime) == "function" then
        local gt = _G.getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            local val = tonumber(gt:getWorldAgeHours())
            if val ~= nil then return val end
        end
    end
    return nil
end

local LIVE_APPROACH_STOP_DISTANCE = tonumber(
    Service.LIVE_APPROACH_STOP_DISTANCE) or 0.25
local LIVE_TRAVEL_STALL_TIMEOUT_MS = tonumber(
    Service.LIVE_TRAVEL_STALL_TIMEOUT_MS) or 12000
local LIVE_TRAVEL_RECOVERY_COOLDOWN_MS = tonumber(
    Service.LIVE_TRAVEL_RECOVERY_COOLDOWN_MS) or 3000
local LIVE_TRAVEL_MAX_RECOVERIES = tonumber(
    Service.LIVE_TRAVEL_MAX_RECOVERIES) or 2

local function playerRequiresLiveExecution(record)
    if type(record) ~= "table" then return false end
    local runtime = record.runtime or {}
    if runtime.hardAbstract == true then return false end
    if runtime.forceLive == true then return true end

    -- Presence owns the distance policy. Use its public decision when it is
    -- available; the runtime distance is only a bounded fallback for test and
    -- compatibility compositions that do not load Presence.
    if PNC.Presence
        and type(PNC.Presence.ShouldMaterialize) == "function"
    then
        local ok, shouldMaterialize = pcall(
            PNC.Presence.ShouldMaterialize, record)
        if ok and shouldMaterialize == true then return true end
    end
    local distanceSq = tonumber(runtime.nearestPlayerDistSq)
    local distance = PNC.Const
        and tonumber(PNC.Const.MATERIALIZE_DISTANCE) or 28
    return distanceSq ~= nil and distanceSq <= distance * distance
end

local function requestLiveHandoff(record, tree, at)
    record.runtime = record.runtime or {}
    local handoff = record.runtime.lumberHandoff
    if type(handoff) ~= "table" or handoff.treeKey ~= tree.key then
        handoff = { treeKey = tree.key, attempts = 0 }
        record.runtime.lumberHandoff = handoff
    end
    handoff.treeLoaded = true
    handoff.lastReason = "loaded_tree_requires_live_execution"

    local requestedAt = tonumber(handoff.lastRequestedAt) or 0
    if at - requestedAt < 1000 then return "live_handoff_pending" end

    handoff.attempts = (tonumber(handoff.attempts) or 0) + 1
    handoff.lastRequestedAt = at
    record.runtime.forcePresenceCheck = true

    local clock = PNC.SimulationClock
    if clock and type(clock.Wake) == "function" then
        pcall(clock.Wake, record, "presence", at)
    end
    local scheduler = PNC.Scheduler
    if scheduler and type(scheduler.Schedule) == "function" then
        local slot = tonumber(scheduler.SLOT_MS) or 50
        pcall(scheduler.Schedule, record, at + slot)
    end
    return "live_handoff_requested"
end

local function adjacentToTree(body, tree)
    if not body or not tree then return false end
    local x = type(body.getX) == "function" and body:getX() or nil
    local y = type(body.getY) == "function" and body:getY() or nil
    local z = type(body.getZ) == "function" and body:getZ() or nil
    return x and y and z and math.abs(z - tree.z) < 0.6
        and math.abs(x - (tree.x + 0.5)) <= 1.2
        and math.abs(y - (tree.y + 0.5)) <= 1.2
end

local function faceTree(body, tree)
    if body and tree and type(body.faceLocationF) == "function" then
        body:faceLocationF(tree.x + 0.5, tree.y + 0.5)
    end
end

local function beginChopAnimation(record, body)
    local chopSceneId = (PNC.WorkDefinitions
        and type(PNC.WorkDefinitions.SceneForOperation) == "function"
        and PNC.WorkDefinitions.SceneForOperation("LUMBER"))
        or "lumber.chop"
    if PNC.AnimationScenes and type(PNC.AnimationScenes.Request) == "function"
        and body
    then
        local scene = record.runtime and record.runtime.animationScene
        if not scene or scene.id ~= chopSceneId then
            PNC.AnimationScenes.Request(record, body, chopSceneId, {
                reason = "lumber_chop", repeatMode = "loop",
                ownerLeaseId = record.runtime and record.runtime.taskLeaseId,
            })
        end
    end
    if body and type(body.setVariable) == "function" then
        body:setVariable("PNCLumbering", true)
    end
end

local function stopChopAnimation(record, body)
    if PNC.WorkAnimation and type(PNC.WorkAnimation.StopForWorker) == "function" then
        PNC.WorkAnimation.StopForWorker(record, body, "lumber_stopped", {
            preserveSequence = true,
        })
        return
    end
    local scene = record and record.runtime and record.runtime.animationScene
    if scene and scene.id == "lumber.chop"
        and PNC.AnimationScenes and PNC.AnimationScenes.Stop
    then PNC.AnimationScenes.Stop(record, body, "lumber_stopped") end
    if body and type(body.setVariable) == "function" then
        body:setVariable("PNCLumbering", false)
    end
end

local function npcFatigueIsSufficient(record)
    return FatigueGate.Check(record)
end

local function observeLiveTravel(record, body, tree, approach, at)
    local approachRunner = PNC.WorkToilRunner
        and PNC.WorkToilRunner.ObserveLiveApproach
    if type(approachRunner) == "function" then
        local status, watch, recovery = approachRunner(record, body,
            tree and tree.key, approach, at, {
                watchSlot = "lumber",
                issueMove = false,
                haltOnArrival = false,
                stallTimeoutMs = LIVE_TRAVEL_STALL_TIMEOUT_MS,
                recoveryCooldownMs = LIVE_TRAVEL_RECOVERY_COOLDOWN_MS,
                maxRecoveries = LIVE_TRAVEL_MAX_RECOVERIES,
                resetReason = "lumber_travel_stall",
                isArrived = function() return false end,
            })
        record.runtime = record.runtime or {}
        record.runtime.lumberTravelWatch = watch
        record.runtime.lumberTravelDiagnostic =
            record.runtime.workApproachDiagnostic
        if status == "moving" then return nil, watch, recovery end
        return status, watch, recovery
    end
    return nil, nil, nil
end


local function tickLive(job, record, body, tree, at)
    local actual, square = Service.GetTreeAt(tree.x, tree.y, tree.z)
    if not square then
        -- A missing grid square means the target chunk is unavailable, not
        -- that the tree was removed. Keep the ledger record and claim intact
        -- until the chunk is loaded and the tree can be revalidated.
        job.state, job.phase = "WAITING", "WAITING_FOR_TREE_CHUNK"
        updateRuntime(record, job, tree)
        return true, false, "tree_chunk_loading"
    end
    if not actual then
        tree.status = "INVALID"
        Service.Runtime.claims[tree.key] = nil
        job.targetKey, job.approach = nil, nil
        job.state, job.phase = "READY", "RECONCILING"
        markDirty()
        return true, false, "tree_missing"
    end
    if tree.signature ~= treeSignature(actual) then
        tree.status = "INVALID"
        Service.Runtime.claims[tree.key] = nil
        job.targetKey, job.approach = nil, nil
        job.state, job.phase = "READY", "RECONCILING"
        markDirty()
        return true, false, "tree_replaced"
    end
    local approach = job.approach
    if not approach then
        approach = Service.FindApproach(tree, record)
        job.approach = approach
    end
    if not approach then
        Service.ReleaseTree(tree.key, "no_approach")
        job.targetKey, job.approach = nil, nil
        job.state, job.phase = "READY", "BLOCKED"
        return true, false, "no_approach_point"
    end
    local bx = body and body.getX and body:getX() or record.x
    local by = body and body.getY and body:getY() or record.y
    -- The approach point is a navigation hint, not the interaction point.
    -- Bodies can stop slightly off the selected square while still being in
    -- the valid tree interaction envelope. Test adjacency first so a visually
    -- arrived worker does not remain in TRAVEL forever.
    local adjacent = adjacentToTree(body, tree)
    if adjacent then
        record.runtime = record.runtime or {}
        record.runtime.lumberTravelWatch = nil
    else
        local travelState = observeLiveTravel(
            record, body, tree, approach, at)
        if travelState == "backoff" then
            job.state, job.phase = "WAITING", "WAITING_FOR_TRAVEL"
            updateRuntime(record, job, tree)
            return true, false, "lumber_travel_backoff"
        end
        if travelState == "recovered" then
            job.state, job.phase = "WAITING", "WAITING_FOR_TRAVEL"
            updateRuntime(record, job, tree)
            return true, false, "lumber_travel_recovery"
        end
        if travelState == "stalled" then
            Service.ReleaseTree(tree.key, "travel_stalled")
            job.targetKey, job.approach = nil, nil
            job.state, job.phase = "READY", "BLOCKED"
            updateRuntime(record, job, tree)
            return true, false, "lumber_travel_stalled"
        end
    end
    local distance = math.abs((tonumber(bx) or 0) - approach.x)
        + math.abs((tonumber(by) or 0) - approach.y)
    if not adjacent then
        job.state, job.phase = "TRAVELING", "TRAVEL"
        if PNC.BehaviorCommon and PNC.BehaviorCommon.MoveRecord then
            PNC.BehaviorCommon.MoveRecord(record, body,
                approach.x, approach.y, approach.z, "walk",
                LIVE_APPROACH_STOP_DISTANCE, "lumber")
        end
        updateRuntime(record, job, tree)
        return true, false, distance > 1.0
            and "traveling" or "not_adjacent"
    end
    if PNC.BehaviorCommon and PNC.BehaviorCommon.HaltMovement then
        PNC.BehaviorCommon.HaltMovement(record, body, "lumber_chop")
    end
    faceTree(body, tree)
    local tool, toolReason = resolveLiveTool(record, body)
    if not tool then
        job.activityItemFullType = nil
        job.state, job.phase = "WAITING", "WAITING_FOR_TOOL"
        updateRuntime(record, job, tree)
        return true, false, toolReason
    end
    job.activityItemFullType = toolFullType and toolFullType(tool.item) or nil
    if not npcFatigueIsSufficient(record) then
        job.state, job.phase = "WAITING", "WAITING_FOR_FATIGUE"
        updateRuntime(record, job, tree)
        return true, false, "fatigue"
    end
    beginChopAnimation(record, body)
    job.state, job.phase = "WORKING", "CHOPPING"
    local lastHit = tonumber(job.lastHitAt) or 0
    local beforeWorldObjects
    local healthBefore
    local healthAfter
    if at - lastHit >= Service.HIT_INTERVAL_MS then
        beforeWorldObjects = Internal.CaptureOutputItems
            and Internal.CaptureOutputItems(square, nil, nil, true) or nil
        healthBefore = type(actual.getHealth) == "function"
            and tonumber(actual:getHealth()) or nil
        actual:WeaponHit(body, tool.item)
        persistLiveToolCondition(record, tool.item)
        job.lastHitAt = at
        if type(actual.getHealth) == "function" then
            healthAfter = tonumber(actual:getHealth())
            if healthAfter then
                tree.remainingWork = math.max(0, healthAfter)
            end
        end
        tree.revision = (tonumber(tree.revision) or 0) + 1
        markDirty()
    end
    local stillThere, stillSquare = Service.GetTreeAt(tree.x, tree.y, tree.z)
    if not stillSquare then
        job.state, job.phase = "WAITING", "WAITING_FOR_TREE_CHUNK"
        updateRuntime(record, job, tree)
        return true, false, "tree_chunk_loading_after_hit"
    end
    if not stillThere or tonumber(tree.remainingWork) <= 0 then
        job.lastProgressAt = at
        job.activityItemFullType = nil
        stopChopAnimation(record, body)
        local outputEffect = Internal.EnsureLumberOutputEffect(tree, "LIVE", nil,
            "ON_GROUND",
            "VANILLA_WORLD_OUTPUT_ON_GROUND", record and record.id)
        if outputEffect and Internal.CaptureOutputItems then
            Internal.CaptureOutputItems(square, beforeWorldObjects, outputEffect)
        end
        job.pendingOutput = {
            mode = "LIVE", treeKey = tree.key,
            outputEffectId = outputEffect and outputEffect.id or nil,
        }
        job.outputTreeKey = tree.key
        Service.CompleteTree(tree.key, "live")
        job.targetKey, job.approach, job.lastHitAt = nil, nil, nil
        job.state, job.phase = "TRAVELING", "OUTPUT_APPROACH"
        updateRuntime(record, job, tree)
        return true, false, "tree_depleted_live_output_pending"
    end
    if healthBefore ~= nil and healthAfter ~= nil
        and healthAfter >= healthBefore
    then
        -- Keep a bad native weapon from looking like productive work. The
        -- live animation is presentation only; a hit is progress only when
        -- the engine reports a lower IsoTree health value.
        job.activityItemFullType = nil
        stopChopAnimation(record, body)
        job.state, job.phase = "WAITING", "WAITING_FOR_TOOL"
        updateRuntime(record, job, tree)
        return true, false, "tool_zero_tree_damage"
    end
    job.lastProgressAt = at
    updateRuntime(record, job, tree)
    return true, false, "chopping"
end

local function updateAbstractToolWear(record, job, tool)
    if not tool.itemID or not tool.condition then return end
    job.toolHitCount = (tonumber(job.toolHitCount) or 0) + 1
    if job.toolHitCount < Service.ABSTRACT_TOOL_HITS_PER_CONDITION then return end
    job.toolHitCount = 0
    if PNC.Inventory and type(PNC.Inventory.ApplyDelta) == "function" then
        local condition = math.max(0, tool.condition - 1)
        PNC.Inventory.ApplyDelta(record, {
            { op = "update", itemID = tool.itemID, cond = condition },
        }, "lumber_tool_wear")
    end
end
local function ensureDeferredTreeEffect(tree, workerID)
    if type(tree) ~= "table" then return nil end
    if type(tree.worldEffect) == "table" then return tree.worldEffect end
    local effectID = PNC.Core and PNC.Core.GenerateID
        and PNC.Core.GenerateID("tree_remove")
        or "tree_remove:" .. tostring(tree.key)
    local effect = {
        id = tostring(effectID), kind = "TREE_REMOVE", state = "PENDING",
        treeKey = tree.key, x = tree.x, y = tree.y, z = tree.z,
        workerID = workerID,
        signature = tree.signature,
        identity = { treeKey = tree.key, signature = tree.signature },
        createdWorldHours = currentWorldAgeHours(now()),
        createdAt = now(), updatedAt = now(), nextRetryAt = 0,
    }
    tree.worldEffect = effect
    markDirty()
    if WorldEffects and WorldEffects.MarkPending then
        WorldEffects.MarkPending("LUMBER", tree, effect,
            "TREE_CHUNK_LOADING")
    end
    return effect
end

local function tickAbstract(job, record, tree, at)
    local actual, square = Service.GetTreeAt(tree.x, tree.y, tree.z)
    record.runtime = record.runtime or {}
    record.runtime.lumberHandoff = record.runtime.lumberHandoff or {}
    record.runtime.lumberHandoff.treeKey = tree.key
    record.runtime.lumberHandoff.treeLoaded = square ~= nil
    record.runtime.lumberHandoff.lastReason = square
        and "abstract_loaded_offscreen" or "tree_chunk_loading"
    if square then
        if not actual then
            -- A player or another authoritative system may have removed the
            -- tree while this worker was abstracted. Treat it as consumed by
            -- the world, never generate a second log reward.
            tree.status = "INVALID"
            Service.Runtime.claims[tree.key] = nil
            job.targetKey, job.approach = nil, nil
            job.state, job.phase = "READY", "RECONCILING"
            markDirty()
            updateRuntime(record, job, nil)
            return true, false, "physical_tree_missing"
        end
        -- A loaded physical tree is authoritative while it is observable.
        -- Outside the presence observation range, abstract work may continue
        -- against the ledger; completion creates the durable, identity-checked
        -- TREE_REMOVE effect and never calls the engine tree API here.
        if playerRequiresLiveExecution(record) then
            local handoffReason = requestLiveHandoff(record, tree, at)
            job.state, job.phase = "WAITING",
                "WAITING_FOR_MATERIALIZATION"
            updateRuntime(record, job, tree)
            return true, false, handoffReason
        end
    end
    local tool, toolReason = resolveAbstractTool(record)
    if not tool then
        job.activityItemFullType = nil
        job.state, job.phase = "WAITING", "WAITING_FOR_TOOL"
        updateRuntime(record, job, tree)
        return true, false, toolReason
    end
    if not npcFatigueIsSufficient(record) then
        job.state, job.phase = "WAITING", "WAITING_FOR_FATIGUE"
        updateRuntime(record, job, tree)
        return true, false, "fatigue"
    end
    job.activityItemFullType = tool.fullType
    local previous = tonumber(job.lastProgressAt) or at
    local currentHours = currentWorldAgeHours(at)
    local elapsedSeconds, newHours
    if WorldClock and type(WorldClock.ElapsedWorkSeconds) == "function" then
        elapsedSeconds, newHours = WorldClock.ElapsedWorkSeconds(
            job.lastProgressHours, currentHours, previous, at,
            (tonumber(Service.ABSTRACT_MAX_ELAPSED_MS) or 10000) / 1000)
    else
        elapsedSeconds = math.max(0, math.min(
            tonumber(Service.ABSTRACT_MAX_ELAPSED_MS) or 10000,
            at - previous)) / 1000
    end
    job.lastProgressAt = at
    if newHours ~= nil then job.lastProgressHours = newHours end
    local damage = (tool.treeDamage / (Service.HIT_INTERVAL_MS / 1000))
        * elapsedSeconds * skillRate(record)
    tree.remainingWork = math.max(0,
        (tonumber(tree.remainingWork) or tree.maxWork) - damage)
    job.state, job.phase = "WORKING", "CHOPPING"
    updateAbstractToolWear(record, job, tool)
    markDirty()
    if tree.remainingWork <= 0 then
        job.activityItemFullType = nil
        ensureDeferredTreeEffect(tree, record and record.id)
        local outputEffect = Internal.EnsureLumberOutputEffect(tree, "ABSTRACT", {
            { fullType = "Base.Log", quantity = tree.logYield },
        }, "OUTPUT_PENDING", "ABSTRACT_OUTPUT_PENDING", record and record.id)
        Service.CompleteTree(tree.key, "abstract")
        job.pendingOutput = {
            mode = "ABSTRACT",
            fullType = "Base.Log", quantity = tree.logYield,
            treeKey = tree.key,
            outputEffectId = outputEffect and outputEffect.id or nil,
        }
        job.targetKey = nil
        job.approach = nil
        job.lastProgressAt = at
        job.state, job.phase = "WAITING", "OUTPUT_PENDING"
        if Internal.FlushAbstractOutput(job, record) then
            job.state, job.phase = "READY", "OUTPUT_DELIVERED"
        end
        updateRuntime(record, job, nil)
        return true, false, "tree_depleted_abstract_output"
    end
    return true, false, "abstract_chopping"
end

Internal.TickLive = tickLive
Internal.TickAbstract = tickAbstract

return Service
