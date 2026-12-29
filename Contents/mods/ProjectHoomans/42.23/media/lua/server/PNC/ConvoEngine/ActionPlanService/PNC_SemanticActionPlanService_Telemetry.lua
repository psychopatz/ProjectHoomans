-- Telemetry & client task-result notification helpers sliced from ActionPlanService_Pump.
-- Kahlua2-safe Lua 5.1; <= 115 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PNC/ConvoEngine/PNC_SemanticDiagnostics"

local Telemetry = {}
local Trace = PsychopatzCore and PsychopatzCore.DebugTrace
local Diagnostics = PNC.ConvoEngine and PNC.ConvoEngine.SemanticDiagnostics

local function bounded(value, maximum)
    if value == nil then return nil end
    return string.sub(tostring(value), 1, tonumber(maximum) or 128)
end

local function auditResultDelivery(plan, status, accepted, reason, sent)
    if not Diagnostics or type(Diagnostics.IsEnabled) ~= "function"
        or Diagnostics.IsEnabled() ~= true
    then
        return false
    end
    local metadata = plan and plan.metadata or {}
    return Diagnostics.Record("semantic.task.result_dispatch", {
        npcID = plan and plan.npcID, requestID = plan and plan.requestID,
        planID = plan and plan.planID, action = metadata.taskAction,
        status = status, accepted = accepted == true, reason = reason, sent = sent == true,
    }, { requestID = plan and plan.requestID })
end

function Telemetry.NotifyTaskResult(Service, plan, status, accepted, reason)
    local runtime = Service.GetRuntimeContext(plan and plan.planID)
    local player = runtime and runtime.player
    local command = PNC.Const and PNC.Const.CMD_SEMANTIC_TASK_RESULT or nil
    if not player or not command then
        auditResultDelivery(plan, status, accepted, reason, false)
        return false
    end
    local metadata = plan and plan.metadata or {}
    local payload = {
        requestID = bounded(plan and plan.requestID, 128),
        npcID = bounded(plan and plan.npcID, 128),
        action = bounded(metadata.taskAction, 32),
        planID = bounded(plan and plan.planID, 160),
        accepted = accepted == true,
        status = bounded(status, 32),
        reason = bounded(reason, 128),
        siteLabel = bounded(metadata.siteLabel, 64),
        siteScope = bounded(metadata.siteScope, 16),
        siteID = bounded(metadata.siteID, 128),
        siteRoomType = bounded(metadata.siteRoomType, 48),
        siteRisk = bounded(metadata.siteRisk, 32),
    }
    local sent = false
    local net = PNC.Network
    local sendFn = net and (net.SendToPlayer or (net.Internal and net.Internal.SendToPlayer))
    if type(sendFn) == "function" then
        sent = sendFn(player, command, payload) == true
    else
        local transport = PsychopatzCore and PsychopatzCore.Transport or nil
        if not transport then
            local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
            if ok and type(mod) == "table" then transport = mod end
        end
        if transport and type(transport.SendToClient) == "function" then
            sent = transport.SendToClient(player, PNC.Const.MODULE, command, payload, {
                immediate = not transport.HasTickLoop(),
            }) == true
        end
    end
    auditResultDelivery(plan, status, accepted, reason, sent)
    return sent
end

function Telemetry.TraceProgress(Plan, plan, event, cause)
    local semanticAudit = Diagnostics and type(Diagnostics.IsEnabled) == "function" and Diagnostics.IsEnabled() == true
    local coreTrace = Trace and type(Trace.IsEnabled) == "function" and Trace.IsEnabled() == true and type(Trace.Record) == "function"
    if not semanticAudit and not coreTrace then return false end
    local step = Plan.Current(plan)
    local diagnostics = step and step.diagnostics or nil
    local assignment = step and step.assignment or nil
    local data = {
        planID = plan and plan.planID, npcID = plan and plan.npcID,
        planState = plan and plan.state, currentStep = plan and plan.currentStep,
        stepID = step and step.id, action = step and step.action,
        stepState = step and step.state, cause = cause,
        reason = diagnostics and diagnostics.reason,
        assignmentX = assignment and assignment.x,
        assignmentY = assignment and assignment.y,
        assignmentZ = assignment and assignment.z,
        targetID = assignment and assignment.targetID,
    }
    if semanticAudit then
        Diagnostics.Record(event or "semantic.action_plan.progress", data, {
            requestID = plan and plan.requestID,
            dedupeKey = tostring(data.planID or "") .. "|" .. tostring(data.stepID or "")
                .. "|" .. tostring(data.stepState or "") .. "|" .. tostring(data.reason or ""),
            consoleIntervalMs = 250,
        })
    else
        Trace.Record({ source = "ProjectHoomans.Semantics", event = event or "semantic.action_plan.progress", requestID = plan and plan.requestID, data = data })
    end
    return true
end

return Telemetry
