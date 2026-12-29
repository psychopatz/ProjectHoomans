-- Stable server entry point for unified 12-primitive semantic action-plan orchestration.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
require "PNC/ConvoEngine/PNC_SemanticActionPlan"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Registry"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Watchdog"
require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Commands"

local Service = PNC.ConvoEngine.ActionPlanService
local Plan = Service.Internal.Plan
local key = Service.Internal.Key

local YIELD_STEP_STATES = {
    PENDING = true, RESOLVING = true, ASSIGNED = true,
    TRAVEL = true, ARRIVED = true, WAITING = true, EXECUTING = true,
}

local function currentPlan(record)
    local id = key(record and record.id)
    local plan = id ~= "" and Service.ByNPC[id] or nil
    if not plan and record and type(Service.Attach) == "function" then
        plan = Service.Attach(record)
    end
    return plan
end

function Service.GetExecutionOwner(record)
    local plan = currentPlan(record)
    local step = plan and Plan.Current(plan) or nil
    if plan and plan.state == "RUNNING" and step and YIELD_STEP_STATES[step.state] then
        return {
            planID = plan.planID,
            stepID = step.id,
            action = step.action,
            stepState = step.state,
            interruptPolicy = plan.interruptPolicy,
        }
    end
    local runner = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptRunner or nil
    if runner and type(runner.IsActive) == "function" and runner.IsActive(record) then
        local rt = type(record) == "table" and record.runtime or nil
        local snap = rt and (rt.activeActionPlan or rt.behaviorScript) or nil
        return {
            planID = snap and (snap.planID or snap.planId) or ("bscript:" .. key(record and record.id)),
            stepID = snap and tostring(snap.currentStepIndex or snap.currentIndex or 1) or "1",
            action = "BEHAVIOR_SCRIPT",
            stepState = "EXECUTING",
            interruptPolicy = "PAUSE",
        }
    end
    return nil
end

function Service.ShouldYieldBehavior(record)
    return Service.GetExecutionOwner(record) ~= nil
end

-- Unified per-actor execution check for TickOwnership (retires split behaviorScript tick).
function Service.TickActor(record, body, now)
    local runner = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptRunner or nil
    if runner then
        local tickFn = runner.Tick or runner.Reconcile
        if type(tickFn) == "function" and tickFn(record, body, now) == true then
            return true
        end
    end
    return Service.ShouldYieldBehavior(record)
end

require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Pump"

return PNC.ConvoEngine.ActionPlanService
