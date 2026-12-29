-- Bounded orchestration pump for semantic action plans (global MAX_PLAN_STEPS_PER_TICK = 4).
-- Integrates Watchdog (displacement stall, combat pause/resume, activeActionPlan projection)
-- and soft step-failure continuation. Kahlua2-safe Lua 5.1; <= 295 LOC.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC.ConvoEngine.ActionPlanService
local Plan = PNC.ConvoEngine.ActionPlan
local Internal = Service.Internal
local PlanInternal = Plan.Internal
local Watchdog = PNC.ConvoEngine.ActionPlanWatchdog
    or require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Watchdog"
local Telemetry = require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Telemetry"
local ActorControl = PNC.ActorControl

local function notifyTaskResult(plan, status, accepted, reason)
    return Telemetry.NotifyTaskResult(Service, plan, status, accepted, reason)
end

local function traceProgress(plan, event, cause)
    return Telemetry.TraceProgress(Plan, plan, event, cause)
end

local function providerFor(step)
    if not step then return nil end
    return Service.GetProvider(step.action)
        or (step.parameters and step.parameters.primitive and Service.GetProvider(step.parameters.primitive))
        or nil
end

local function outcomeTable(outcome)
    if type(outcome) == "string" then return { state = outcome } end
    return type(outcome) == "table" and outcome or nil
end

local function recordSoftFailureAndAdvance(plan, step, reason, at)
    plan.metadata = type(plan.metadata) == "table" and plan.metadata or {}
    plan.metadata.softFailures = type(plan.metadata.softFailures) == "table" and plan.metadata.softFailures or {}
    local r = tostring(reason or "step_soft_failed")
    plan.metadata.softFailures[#plan.metadata.softFailures + 1] = { stepIndex = plan.currentStep, action = step.action, reason = r }
    plan.metadata.lastFailureReason = r
    local changed = Plan.SetStepState(plan, "COMPLETED", { softFailed = true, reason = r }, at)
    if not changed then
        step.state = "COMPLETED"
        step.diagnostics = { softFailed = true, reason = r }
    end
    return Plan.Advance(plan, { softFailed = true, reason = r }, at)
end

local function applyOutcome(plan, step, outcome, at)
    local normalized = outcomeTable(outcome)
    if not normalized then return false, "provider_outcome_missing" end
    local details = normalized.details or normalized.diagnostics
    local canSoftContinue = (step.onFailure == "CONTINUE" or normalized.softFail == true)
        and (tonumber(plan.currentStep) or 1) < #(plan.steps or {})

    if normalized.failed == true or normalized.softFail == true then
        local reason = normalized.reason or "provider_failed"
        if canSoftContinue then return recordSoftFailureAndAdvance(plan, step, reason, at) end
        plan.failureReason = tostring(reason)
        return Plan.Fail(plan, reason, at)
    end
    if normalized.blocked == true then
        if canSoftContinue and normalized.reason == "no_matching_items" then
            return recordSoftFailureAndAdvance(plan, step, normalized.reason, at)
        end
        return Plan.SetStepState(plan, "BLOCKED", { reason = tostring(normalized.reason or "provider_blocked"), details = details }, at)
    end

    local leaseID = normalized.leaseID or normalized.leaseId
    if leaseID ~= nil then
        local normalizedLeaseID = PlanInternal.NormalizeID(leaseID, nil)
        if not normalizedLeaseID then return false, "provider_lease_id_invalid" end
        step.leaseID = normalizedLeaseID
    end

    local nextState = normalized.complete == true and "COMPLETED" or (normalized.state or normalized.phase)
    if not nextState then return false, "provider_state_missing" end
    nextState = PlanInternal.NormalizeState(nextState, Plan.STEP_STATES, nil)
    if not nextState then return false, "provider_state_invalid" end

    local changed, reason = Plan.SetStepState(plan, nextState, details, at)
    if not changed then return false, reason end
    if nextState == "COMPLETED" then
        changed, reason = Plan.Advance(plan, normalized.result, at)
        if not changed then return false, reason end
    end
    return true, plan
end

local function failProvider(plan, reason, at)
    plan.failureReason = tostring(reason or "failed")
    local failed, failureReason = Plan.Fail(plan, reason, at)
    if not failed then return false, failureReason end
    return true, plan
end

local function processPlan(plan, record, at)
    local step = Plan.Current(plan)
    if not step then return failProvider(plan, "current_step_missing", at) end
    if plan.state ~= "RUNNING" or step.state == "PAUSED" or step.state == "BLOCKED" then
        return false, "plan_not_ready"
    end
    if step.state == "PENDING" then return Plan.SetStepState(plan, "RESOLVING", nil, at) end

    local provider = providerFor(step)
    if not provider then
        return Plan.SetStepState(plan, "BLOCKED", { reason = "action_provider_missing", action = step.action }, at)
    end

    if step.state == "RESOLVING" then
        local callbackOK, value, reason = Internal.SafeCall(provider.Resolve, plan, step, record)
        if not callbackOK then return failProvider(plan, "provider_resolve_failed", at) end
        if value == nil or value == false then
            if step.onFailure == "CONTINUE" and plan.currentStep < #plan.steps then
                return recordSoftFailureAndAdvance(plan, step, reason or "target_unresolved", at)
            end
            return Plan.SetStepState(plan, "BLOCKED", { reason = tostring(reason or "target_unresolved"), action = step.action }, at)
        end
        local changed, setErr = Plan.SetStepAssignment(plan, value, at)
        if not changed then return false, setErr end
        return Plan.SetStepState(plan, "ASSIGNED", { resolved = true, action = step.action }, at)
    end

    local callbackOK, value, reason
    if step.state == "ASSIGNED" then
        callbackOK, value, reason = Internal.SafeCall(provider.Start, plan, step, record)
    else
        callbackOK, value, reason = Internal.SafeCall(provider.Tick, plan, step, record)
    end
    if not callbackOK then return failProvider(plan, "provider_execution_failed", at) end
    if value == false or value == nil then
        return Plan.SetStepState(plan, "BLOCKED", { reason = tostring(reason or "provider_waiting"), action = step.action }, at)
    end
    return applyOutcome(plan, step, value, at)
end

local function resumeCombatPausedPlans(at)
    local order = Service.PausedByCombatOrder
    if type(order) ~= "table" or #order == 0 then return end
    for i = #order, 1, -1 do
        local planID = order[i]
        local npcID = Service.PausedByCombat[planID]
        local plan = npcID and Service.ByID[planID] or nil
        local record = npcID and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcID) or nil
        if not plan or plan.state ~= "PAUSED" or not record or record.alive == false then
            Service.PausedByCombat[planID] = nil
            table.remove(order, i)
        elseif not Watchdog.IsInCombat(record, at) then
            local resumed = Service.Resume(npcID)
            Service.PausedByCombat[planID] = nil
            table.remove(order, i)
            if resumed then
                plan.metadata = type(plan.metadata) == "table" and plan.metadata or {}
                plan.metadata.pausedForCombat, plan.metadata.pauseReason = false, nil
                Watchdog.ProjectActivePlanState(record, plan, { status = "active", pausedForCombat = false, updatedAt = at })
            end
        end
    end
end

function Service.Report(planID, stepID, outcome, at)
    local plan = Service.ByID[Internal.Key(planID)]
    local step = plan and Plan.Current(plan) or nil
    if not plan then return false, "plan_not_found" end
    if not step or tostring(step.id) ~= tostring(stepID or "") then return false, "stale_plan_step" end
    if plan.state ~= "RUNNING" then return false, "plan_not_running" end
    local ts = tonumber(at) or Internal.Now()
    local changed, reason = applyOutcome(plan, step, outcome, ts)
    if not changed then return false, reason end
    local record = Internal.MarkDirty(plan)
    Watchdog.ProjectActivePlanState(record, plan, { updatedAt = ts })
    Internal.Emit("SEMANTIC_ACTION_PLAN_STEP_CHANGED", plan, "reported")
    if Internal.Terminal(plan) then
        Watchdog.Clear(plan.planID)
        notifyTaskResult(plan, plan.state == "COMPLETED" and "completed" or "failed",
            plan.state == "COMPLETED", step.diagnostics and step.diagnostics.reason or plan.failureReason)
        Service.ClearRuntimeContext(plan.planID)
        Internal.RemoveActive(plan.planID)
    elseif Plan.Current(plan) and Plan.Current(plan).state == "BLOCKED" then
        local current = Plan.Current(plan)
        notifyTaskResult(plan, "blocked", false, current.diagnostics and current.diagnostics.reason)
    end
    return true, plan
end

function Service.Pump(at, budget)
    at = tonumber(at) or Internal.Now()
    if at < (tonumber(Service.NextPumpAt) or 0) then return 0 end
    Service.NextPumpAt = at + Service.PUMP_INTERVAL_MS

    if at >= (tonumber(Service.NextReconcileAt) or 0) then
        Service.NextReconcileAt = at + Service.RECONCILE_INTERVAL_MS
        Service.ReconcileIndex()
    end

    resumeCombatPausedPlans(at)

    local defaultBudget = tonumber(Service.MAX_PLAN_STEPS_PER_TICK) or 4
    local maximum = math.max(1, math.floor(tonumber(budget) or defaultBudget))
    local snapshotCount = math.min(#Service.Active, maximum)
    local processed = 0
    for _ = 1, snapshotCount do
        if #Service.Active <= 0 then break end
        Service.ActiveCursor = (Service.ActiveCursor % #Service.Active) + 1
        local planID = Service.Active[Service.ActiveCursor]
        local plan = Service.ByID[planID]
        local record = plan and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(plan.npcID) or nil
        if not plan then
            Internal.RemoveActive(planID)
        elseif Internal.Terminal(plan) then
            Watchdog.Clear(plan.planID)
            Service.ClearRuntimeContext(plan.planID)
            Internal.RemoveActive(plan.planID)
        elseif not record or record.alive == false then
            if failProvider(plan, "npc_unavailable", at) then
                Internal.MarkDirty(plan)
                traceProgress(plan, "semantic.action_plan.progress", "npc_unavailable")
                notifyTaskResult(plan, "failed", false, "npc_unavailable")
            end
            Watchdog.Clear(plan.planID)
            Service.ClearRuntimeContext(plan.planID)
            Internal.RemoveActive(plan.planID)
        elseif ActorControl and ActorControl.IsPuppetOwned and ActorControl.IsPuppetOwned(record) then
            -- Wait while Puppet Opera owns live presentation.
        elseif Watchdog.IsInCombat(record, at) and plan.interruptPolicy ~= "IGNORE" then
            if Service.Pause(plan.npcID, "combat_interrupt") then
                plan.metadata = type(plan.metadata) == "table" and plan.metadata or {}
                plan.metadata.pausedForCombat, plan.metadata.pauseReason = true, "combat_interrupt"
                if not Service.PausedByCombat[plan.planID] then
                    Service.PausedByCombat[plan.planID] = plan.npcID
                    Service.PausedByCombatOrder[#Service.PausedByCombatOrder + 1] = plan.planID
                end
                Watchdog.CheckStall(plan.planID, nil, record.x, record.y, at, true)
                Watchdog.ProjectActivePlanState(record, plan, { status = "paused", pausedForCombat = true, pauseReason = "combat_interrupt", updatedAt = at })
            end
            processed = processed + 1
        else
            local step = Plan.Current(plan)
            local stalled = false
            if step and Watchdog.IsStallTrackedAction(step.action)
                and (step.state == "TRAVEL" or step.state == "EXECUTING" or step.state == "ASSIGNED")
            then
                local rtCtx = Service.GetRuntimeContext(plan.planID)
                local body = rtCtx and rtCtx.body or nil
                local cx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or 0
                local cy = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or 0
                stalled = Watchdog.CheckStall(plan.planID, tostring(step.id or plan.currentStep), cx, cy, at, false)
            end
            local changed
            if stalled then
                Watchdog.Clear(plan.planID)
                changed = (step.onFailure == "CONTINUE" and plan.currentStep < #plan.steps)
                    and recordSoftFailureAndAdvance(plan, step, "movement_stalled", at)
                    or failProvider(plan, "movement_stalled", at)
            else
                changed = processPlan(plan, record, at)
            end
            if changed then
                Internal.MarkDirty(plan)
                Watchdog.ProjectActivePlanState(record, plan, {
                    status = stalled and Internal.Terminal(plan) and "stalled" or nil,
                    stopReason = stalled and "movement_stalled" or nil, updatedAt = at,
                })
                Internal.Emit("SEMANTIC_ACTION_PLAN_STEP_CHANGED", plan, stalled and "stall" or "pump")
                traceProgress(plan, "semantic.action_plan.progress", stalled and "stall" or "pump")
                local current = Plan.Current(plan)
                local blocked = current and current.state == "BLOCKED"
                if Internal.Terminal(plan) or blocked then
                    notifyTaskResult(plan,
                        Internal.Terminal(plan) and plan.state == "COMPLETED" and "completed"
                            or Internal.Terminal(plan) and "failed" or "blocked",
                        plan.state == "COMPLETED", current and current.diagnostics and current.diagnostics.reason or plan.failureReason)
                end
            end
            if Internal.Terminal(plan) or (Plan.Current(plan) and (Plan.Current(plan).state == "BLOCKED" or Plan.Current(plan).state == "PAUSED")) then
                if Internal.Terminal(plan) then Watchdog.Clear(plan.planID); Service.ClearRuntimeContext(plan.planID) end
                Internal.RemoveActive(plan.planID)
            end
            processed = processed + 1
        end
    end
    return processed
end

Service.Internal.ApplyOutcome = applyOutcome
Service.Internal.ProcessPlan = processPlan
Service.Internal.NotifyTaskResult = notifyTaskResult

return Service
