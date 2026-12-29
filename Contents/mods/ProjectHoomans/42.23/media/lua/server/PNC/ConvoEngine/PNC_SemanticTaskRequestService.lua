-- Server-side semantic task request router.
--
-- This is deliberately not a second scheduler. A domain registers a narrow
-- handler that owns validation, persistence, Tasking integration, and world
-- effects. The router only normalizes the contract and contains callback
-- failures at the authority boundary.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticDiagnostics"

local Contract = PNC.ConvoEngine.TaskRequest
    or require "PNC/ConvoEngine/PNC_SemanticTaskRequest"
local Service = PNC.ConvoEngine.TaskRequestService or {}
PNC.ConvoEngine.TaskRequestService = Service
local Diagnostics = PNC.ConvoEngine.SemanticDiagnostics

Service.VERSION = 1
Service.Handlers = Service.Handlers or {}

local function normalized(value)
    value = string.upper(tostring(value or ""))
    return string.gsub(value, "[%s%-]+", "_")
end

local function authority()
    local core = PNC.Core
    if not core or type(core.IsAuthority) ~= "function" then return true end
    return core.IsAuthority() == true
end

function Service.RegisterHandler(action, definition)
    action = normalized(action)
    if action == "" or type(definition) ~= "table"
        or type(definition.Submit) ~= "function"
    then
        return false, "invalid_task_handler"
    end
    if Service.Handlers[action] then
        return false, "task_handler_already_registered"
    end
    definition.action = action
    Service.Handlers[action] = definition
    return true, definition
end

function Service.UnregisterHandler(action)
    action = normalized(action)
    if not Service.Handlers[action] then return false end
    Service.Handlers[action] = nil
    return true
end

function Service.GetHandler(action)
    return Service.Handlers[normalized(action)]
end

local function requestNPCID(request, context)
    context = type(context) == "table" and context or {}
    local recipient = request and request.recipient
    return tostring(context.npcID or context.targetID
        or recipient and (recipient.id or recipient.entityID) or "")
end

local function audit(eventName, request, context, result)
    if not Diagnostics
        or type(Diagnostics.IsEnabled) ~= "function"
        or Diagnostics.IsEnabled() ~= true
    then
        return false
    end
    request = type(request) == "table" and request or {}
    context = type(context) == "table" and context or {}
    result = type(result) == "table" and result or {}
    local requestID = result.requestID or request.requestID
        or context.requestID
    local details = result.details
    return Diagnostics.Record(eventName, {
        requestID = requestID,
        npcID = result.npcID or requestNPCID(request, context),
        action = result.action or request.action,
        intent = request.intent,
        speechAct = request.speechAct,
        status = result.status,
        accepted = result.accepted == true,
        reason = result.reason,
        admissionReason = details and details.reason,
        admissionPlanState = details and details.planState,
        admissionStepState = details and details.stepState,
        admissionActive = details and details.active,
        admissionPlanID = details and details.planID,
        admissionCleanupReason = details and details.cleanupReason,
        planID = result.planID,
        rawText = request.rawText,
        normalizedText = request.normalizedText,
        target = request.target,
        object = request.object,
        provenance = request.provenance,
    }, { requestID = requestID })
end

-- Client-originated semantic tasks use the same conversation/companion
-- authority as existing gameplay commands. Server-owned NPC-to-NPC work can
-- omit `player` because it is already inside the authoritative simulation.
function Service.Authorize(request, context)
    context = type(context) == "table" and context or {}
    if context.internal == true or not context.player then
        return true, "server_owned"
    end

    local npcID = requestNPCID(request, context)
    local record = PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(npcID) or nil
    if not record then return false, "npc_not_found" end

    local token = tostring(context.conversationToken or "")
    if token ~= "" then
        local authority = PNC.Conversation
            and PNC.Conversation.Authority
        local internal = authority and authority.Internal
        if not internal or type(internal.ValidateLease) ~= "function" then
            return false, "conversation_authority_unavailable"
        end
        local ok, reason = internal.ValidateLease(
            context.player, record, token)
        return ok == true, reason or (ok and "conversation_authorized"
            or "invalid_lease")
    end

    local commands = PNC.CompanionCommands
    if commands and type(commands.CanPlayerCommand) == "function" then
        local ok, reason = commands.CanPlayerCommand(
            record,
            context.player,
            tonumber(PNC.Const and PNC.Const.INVENTORY_INTERACTION_RADIUS)
                or 3
        )
        if ok == true then return true, reason or "companion_authorized" end
    end
    return false, "conversation_token_required"
end

local function yieldConversationHoldForOrder(npcID, reason)
    if not npcID or npcID == "" then return end
    local convScene = PNC.ConversationScene
    if not convScene or type(convScene.YieldForOrder) ~= "function" then return end
    local record = PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcID) or nil
    if not record then return end
    local body = PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(npcID) or nil
    convScene.YieldForOrder(record, body, reason or "semantic_order_dispatched")
end

local function tryBehaviorScriptFallback(normalizedRequest, context)
    local scriptHandler = Service.GetHandler("BEHAVIOR_SCRIPT")
    if scriptHandler and type(scriptHandler.Submit) == "function" then
        local ok, res = pcall(scriptHandler.Submit, normalizedRequest, context)
        if ok and type(res) == "table" and (res.accepted == true or res.status == "refused") then
            if res.accepted == true then
                yieldConversationHoldForOrder(requestNPCID(normalizedRequest, context), "behavior_script_started")
            end
            res.request = res.request or normalizedRequest
            return res
        end
    end
    local rawText = tostring(normalizedRequest.rawText or normalizedRequest.normalizedText or "")
    if rawText == "" then return nil end
    local engine = PNC.ConvoEngine
    local compiler = engine and engine.BehaviorScriptCompiler or nil
    local runner = engine and engine.BehaviorScriptRunner or nil
    if not compiler or type(compiler.CompileFromText) ~= "function"
        or not runner or type(runner.Start) ~= "function"
    then
        return nil
    end
    local npcID = requestNPCID(normalizedRequest, context)
    local record = PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcID) or nil
    if not record then return nil end
    local body = PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(npcID) or nil
    local plan = compiler.CompileFromText(rawText, record, context.player, { cell = context.cell })
    if not plan then return nil end
    local started, startReason, info = runner.Start(record, body, plan, context.player, nil, { resolveOnly = true })
    if not started then return nil end
    yieldConversationHoldForOrder(npcID, "behavior_script_started")
    local spoken = info and info.spokenText or nil
    return {
        accepted = true, status = "accepted", action = normalizedRequest.action,
        npcID = npcID, planID = info and info.planId or ("bscript:" .. tostring(npcID)),
        reason = startReason, summary = info and info.summary or nil, spokenText = spoken,
        response = spoken and { text = spoken, fallback = spoken, templateID = "semantic.command.ack.ack_script_plan" } or nil,
        handledByBehaviorScript = true, request = normalizedRequest,
    }
end

function Service.Submit(request, context)
    context = type(context) == "table" and context or {}
    audit("semantic.task.request", request, context, {
        status = "received",
        accepted = false,
    })
    if not authority() then
        local result = {
            accepted = false,
            status = "rejected",
            reason = "server_authority_required",
        }
        audit("semantic.task.admission", request, context, result)
        return result
    end

    local normalizedRequest, normalizeReason = Contract.Normalize(request)
    if not normalizedRequest then
        local result = {
            accepted = false,
            status = "rejected",
            reason = normalizeReason,
        }
        audit("semantic.task.admission", request, context, result)
        return result
    end

    local authorized, authorizationReason = Service.Authorize(
        normalizedRequest, context)
    if authorized ~= true then
        local result = {
            accepted = false,
            status = "rejected",
            reason = authorizationReason or "task_unauthorized",
            action = normalizedRequest.action,
            request = normalizedRequest,
        }
        audit("semantic.task.admission", normalizedRequest, context, result)
        return result
    end

    -- Route cancel phrases ("okay that's enough", "stop") and open-ended
    -- area/room scavenge/loot requests (FETCH without a specific inventory
    -- item) directly through the Behavior Script compiler/runner.
    local compiler = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptCompiler or nil
    local rawText = tostring(normalizedRequest.rawText or normalizedRequest.normalizedText or "")
    local isCancel = compiler and type(compiler.IsCancelPhrase) == "function"
        and compiler.IsCancelPhrase(rawText) == true
    local isOpenFetch = normalizedRequest.action == "FETCH"
        and type(normalizedRequest.object) ~= "table"
    if isCancel or isOpenFetch then
        local scriptResult = tryBehaviorScriptFallback(normalizedRequest, context)
        if scriptResult then
            audit("semantic.task.admission", normalizedRequest, context, scriptResult)
            return scriptResult
        end
    end

    local handler = Service.GetHandler(normalizedRequest.action)
    if not handler then
        local scriptResult = tryBehaviorScriptFallback(normalizedRequest, context)
        if scriptResult then
            audit("semantic.task.admission", normalizedRequest, context, scriptResult)
            return scriptResult
        end
        local result = {
            accepted = false,
            status = "unhandled",
            reason = "no_task_handler",
            action = normalizedRequest.action,
            request = normalizedRequest,
        }
        audit("semantic.task.admission", normalizedRequest, context, result)
        return result
    end

    if type(handler.Validate) == "function" then
        local valid, validationReason = handler.Validate(
            normalizedRequest, context)
        if valid ~= true then
            local scriptResult = tryBehaviorScriptFallback(normalizedRequest, context)
            if scriptResult then
                audit("semantic.task.admission", normalizedRequest, context, scriptResult)
                return scriptResult
            end
            local result = {
                accepted = false,
                status = "rejected",
                reason = validationReason or "task_handler_rejected",
                action = normalizedRequest.action,
                request = normalizedRequest,
            }
            audit("semantic.task.admission", normalizedRequest, context, result)
            return result
        end
    end

    local ok, accepted, reason, details = pcall(
        handler.Submit, normalizedRequest, context)
    if not ok then
        local result = {
            accepted = false,
            status = "failed",
            reason = "task_handler_failed",
            error = tostring(accepted),
            action = normalizedRequest.action,
            request = normalizedRequest,
        }
        audit("semantic.task.admission", normalizedRequest, context, result)
        return result
    end
    if type(accepted) == "table" then
        accepted.request = accepted.request or normalizedRequest
        if accepted.accepted == true then
            yieldConversationHoldForOrder(requestNPCID(normalizedRequest, context), "semantic_task_accepted")
        end
        audit("semantic.task.admission", normalizedRequest, context, accepted)
        return accepted
    end
    local result = {
        accepted = accepted == true,
        status = accepted == true and "accepted" or "rejected",
        reason = reason,
        details = details,
        action = normalizedRequest.action,
        request = normalizedRequest,
    }
    if result.accepted == true then
        yieldConversationHoldForOrder(requestNPCID(normalizedRequest, context), "semantic_task_accepted")
    end
    audit("semantic.task.admission", normalizedRequest, context, result)
    return result
end

function Service.SubmitIR(ir, context)
    local request, reason = Contract.FromIR(ir, context)
    if not request then
        return {
            accepted = false,
            status = "rejected",
            reason = reason,
        }
    end
    return Service.Submit(request, context)
end

return Service
