-- Displacement stall watchdog, combat pause/resume detector, and activeActionPlan
-- introspection projector for SemanticActionPlanService.
-- Zero ModStorage bytes (ephemeral runtime only); bounded via PC_RingCache(128).
-- Kahlua2-safe Lua 5.1; <= 165 LOC.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Watchdog = PNC.ConvoEngine.ActionPlanWatchdog or {}
PNC.ConvoEngine.ActionPlanWatchdog = Watchdog

Watchdog.VERSION = 1
Watchdog.STALL_WINDOW_MS = 3000
Watchdog.STALL_MIN_DISP_SQ = 0.25 -- 0.5 tiles squared
Watchdog.STALL_WINDOW_LIMIT = 3
Watchdog.Trackers = Watchdog.Trackers or RingCache.NewMap(128)

local STALL_TRACKED_ACTIONS = {
    MOVE = true, MOVE_TO = true, TRANSFER = true, PICKUP = true, STORE = true,
}

function Watchdog.IsStallTrackedAction(actionName)
    return STALL_TRACKED_ACTIONS[string.upper(tostring(actionName or ""))] == true
end

function Watchdog.IsInCombat(record, now)
    if type(record) ~= "table" then return false end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    if not rt then return false end
    local t = tonumber(now) or 0
    return rt.target ~= nil
        or rt.attackAction ~= nil
        or rt.combatTarget ~= nil
        or (t > 0 and t < (tonumber(rt.inCombatUntil) or 0))
end

function Watchdog.Clear(planID)
    if planID == nil then return end
    Watchdog.Trackers:Delete(tostring(planID))
end

function Watchdog.ResetRuntime()
    if Watchdog.Trackers and type(Watchdog.Trackers.Clear) == "function" then
        Watchdog.Trackers:Clear()
    end
end

-- Displacement-based stall check: advances stall windows strictly by elapsed
-- time (STALL_WINDOW_MS) during non-combat ticks, so low FPS throttling never
-- triggers false stalls.
function Watchdog.CheckStall(planID, stepKey, x, y, now, inCombat)
    local key = tostring(planID or "")
    if key == "" or x == nil or y == nil then return false, 0 end
    local t = tonumber(now) or 0
    local cx, cy = tonumber(x) or 0, tonumber(y) or 0
    local tr = Watchdog.Trackers:Get(key)

    if inCombat == true then
        if tr then tr.windowStartMs = nil end
        return false, tr and tr.stallWindows or 0
    end

    if not tr or tr.stepKey ~= stepKey then
        Watchdog.Trackers:Put(key, {
            stepKey = stepKey,
            lastX = cx,
            lastY = cy,
            windowStartMs = t,
            stallWindows = 0,
        })
        return false, 0
    end

    if tr.windowStartMs == nil then
        tr.windowStartMs = t
        tr.lastX, tr.lastY = cx, cy
        return false, tr.stallWindows
    end

    if (t - tr.windowStartMs) < Watchdog.STALL_WINDOW_MS then
        return false, tr.stallWindows
    end

    local dx = cx - tr.lastX
    local dy = cy - tr.lastY
    local distSq = dx * dx + dy * dy
    tr.windowStartMs = t
    if distSq < Watchdog.STALL_MIN_DISP_SQ then
        tr.stallWindows = (tonumber(tr.stallWindows) or 0) + 1
    else
        tr.stallWindows = 0
        tr.lastX, tr.lastY = cx, cy
    end
    return tr.stallWindows >= Watchdog.STALL_WINDOW_LIMIT, tr.stallWindows
end

local function compactStepProjection(step)
    if type(step) ~= "table" then return nil end
    local params = type(step.parameters) == "table" and step.parameters or nil
    local tgt = step.target or (params and params.target) or step.anchor or (params and params.anchor)
    local tgtLabel = nil
    if type(tgt) == "table" then
        tgtLabel = tgt.text or tgt.label or tgt.kind
    elseif type(tgt) == "string" then
        tgtLabel = tgt
    end
    return {
        primitive = tostring(step.primitive or (params and params.primitive) or step.action or step.kind or ""),
        kind = tostring(step.kind or step.action or ""),
        target = tgtLabel,
    }
end

-- Mirrors a compact, zero-Java-object plan snapshot onto record.runtime.activeActionPlan
-- so ph.active_plan_state answers "what are you doing?" / "why'd you stop?" in O(1).
function Watchdog.ProjectActivePlanState(record, plan, overrides)
    if type(record) ~= "table" then return nil end
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    overrides = type(overrides) == "table" and overrides or {}
    if type(plan) ~= "table" then
        record.runtime.activeActionPlan = nil
        return nil
    end
    local rawSteps = type(plan.steps) == "table" and plan.steps or {}
    local projSteps = {}
    for i = 1, #rawSteps do
        projSteps[i] = compactStepProjection(rawSteps[i])
    end
    local idx = tonumber(overrides.currentStepIndex) or tonumber(plan.currentStep) or tonumber(plan.currentIndex) or 1
    if idx < 1 then idx = 1 end
    if #projSteps > 0 and idx > #projSteps then idx = #projSteps end
    local cur = projSteps[idx]
    local stateStr = string.lower(tostring(overrides.status or plan.state or "active"))
    if stateStr == "running" then stateStr = "active" end
    local meta = type(plan.metadata) == "table" and plan.metadata or {}
    local snap = {
        available = true,
        planID = tostring(plan.planID or plan.planId or ""),
        status = stateStr,
        summary = overrides.summary or plan.summary or meta.summary,
        currentStepIndex = idx,
        stepIndex = idx,
        stepCount = #projSteps,
        steps = projSteps,
        currentPrimitive = cur and cur.primitive or nil,
        currentTarget = cur and cur.target or nil,
        stopReason = overrides.stopReason or plan.failureReason or meta.stopReason,
        pauseReason = overrides.pauseReason or meta.pauseReason,
        lastFailureReason = overrides.lastFailureReason or meta.lastFailureReason,
        pausedForCombat = overrides.pausedForCombat == true or meta.pausedForCombat == true,
        softFailures = meta.softFailures,
        updatedAt = tonumber(overrides.updatedAt) or tonumber(plan.updatedAt) or 0,
    }
    if stateStr == "completed" or stateStr == "cancelled" or stateStr == "failed" or stateStr == "stalled" then
        record.runtime.lastActionPlan = snap
        record.runtime.activeActionPlan = nil
    else
        record.runtime.activeActionPlan = snap
    end
    return snap
end

do
    local okR, resetMod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    if okR and type(resetMod) == "table" and type(resetMod.Register) == "function" then
        resetMod.Register("ph.action_plan_watchdog", Watchdog.ResetRuntime)
    end
end

return Watchdog
