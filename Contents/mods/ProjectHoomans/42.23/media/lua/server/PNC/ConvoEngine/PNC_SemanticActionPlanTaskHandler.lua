-- Converts approved semantic task requests (WAIT_AT and BEHAVIOR_SCRIPT)
-- into bounded action plans with pre-speech compliance gating.
-- Kahlua2-safe Lua 5.1; <= 245 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Requests = PNC.ConvoEngine.TaskRequestService
local Plans = PNC.ConvoEngine.ActionPlanService
local WorldTargets = PNC.ConvoEngine.WorldTargetResolver
local Handler = {}
local ScriptHandler = {}

local function text(value)
    value = tostring(value or "")
    return value ~= "" and value or nil
end

local function normalized(value)
    return string.upper(tostring(value or ""))
end

local function safePart(value, fallback)
    local result = text(value) or fallback or "unknown"
    result = string.gsub(result, "[^%w_%.:%-]", "_")
    return string.sub(result, 1, 48)
end

local function npcIDFor(request, context)
    context = type(context) == "table" and context or {}
    local recipient = request and request.recipient
    local actor = request and request.actor
    return text(context.npcID or context.targetID
        or (recipient and (recipient.id or recipient.entityID))
        or (actor and actor.id))
end

local function requestIDFor(request, npcID)
    local requestID = text(request and request.requestID)
    if requestID then return requestID end
    local now = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    return "generated:" .. tostring(npcID) .. ":" .. tostring(now)
end

local function targetFor(request)
    local target = request and request.target
    if type(target) ~= "table" then return nil, "target_required" end
    local category = normalized(target.category or target.concept)
    if category == "CAMPFIRE" then
        return {
            kind = "campfire",
            targetID = text(target.targetID or target.objectID or target.worldID),
            clientHint = type(target.clientHint) == "table" and target.clientHint or nil,
            radius = math.max(1, math.min(32, tonumber(target.radius) or 16)),
            stopDistance = math.max(0.25, tonumber(target.stopDistance) or 1.25),
            mode = text(target.mode) or "walk",
        }
    end
    if WorldTargets and type(WorldTargets.ResolveKind) == "function" then
        local kind = WorldTargets.ResolveKind(target)
        if kind then
            local resolved = {}
            for key, value in pairs(target) do resolved[key] = value end
            resolved.kind = kind
            return resolved
        end
    end
    if text(target.kind) and text(target.kind) ~= "phrase"
        or tonumber(target.x or target.targetX) ~= nil
    then
        return target
    end
    return nil, "unsupported_wait_target"
end

local function durationFor(request)
    local modifiers = request and request.modifiers or {}
    local extensions = request and request.extensions or {}
    local value = modifiers.durationMs or modifiers.duration
        or extensions.durationMs or extensions.duration
    value = tonumber(value) or 30000
    return math.max(0, math.min(86400000, math.floor(value)))
end

local function buildWaitPlan(request, context)
    local npcID = npcIDFor(request, context)
    local target, targetReason = targetFor(request)
    if not npcID then return nil, "npc_required" end
    if not target then return nil, targetReason end
    local requestID = requestIDFor(request, npcID)
    return {
        planID = "semantic:wait_at:" .. safePart(npcID) .. ":" .. safePart(requestID),
        npcID = npcID,
        requestID = requestID,
        source = request.source or "semantic_dialogue",
        confidence = request.confidence,
        rawText = request.rawText,
        provenance = request.provenance,
        metadata = { taskAction = "WAIT_AT", targetKind = target.kind },
        steps = {
            {
                id = "move_to_target",
                action = "MOVE_TO",
                parameters = {
                    primitive = "MOVE",
                    target = target,
                    mode = target.mode or "walk",
                    stopDistance = target.stopDistance,
                },
            },
            {
                id = "wait_at_target",
                action = "WAIT",
                parameters = {
                    primitive = "HOLD",
                    mode = "wait",
                    anchor = target,
                    durationMs = durationFor(request),
                },
            },
        },
    }
end

function Handler.Validate(request, context)
    if not request or request.intent ~= "REQUEST" or request.action ~= "WAIT_AT" then
        return false, "wait_at_request_invalid"
    end
    if not npcIDFor(request, context) then return false, "npc_required" end
    local _, reason = targetFor(request)
    if reason then return false, reason end
    return true
end

function Handler.Submit(request, context)
    local plan, reason = buildWaitPlan(request, context)
    if not plan then return false, reason end
    local accepted, submitted, submitDetails = Plans.Submit(plan, context)
    if accepted ~= true then return false, submitted, submitDetails end
    return {
        accepted = true, status = "accepted", action = request.action,
        planID = submitted.planID, npcID = submitted.npcID,
        plan = Plans.Get(submitted.npcID),
    }
end

function ScriptHandler.Validate(request, context)
    local npcID = npcIDFor(request, context)
    if not npcID then return false, "npc_required" end
    local rawText = text(request and (request.rawText or request.normalizedText))
    if not rawText and not (type(context) == "table" and type(context.compiledPlan) == "table") then
        return false, "script_text_required"
    end
    return true
end

function ScriptHandler.Submit(request, context)
    context = type(context) == "table" and context or {}
    local npcID = npcIDFor(request, context)
    local record = npcID and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcID) or nil
    if not record then return false, "npc_not_found" end
    local engine = PNC.ConvoEngine
    local compiler = engine and engine.BehaviorScriptCompiler
        or require "PNC/ConvoEngine/BehaviorScriptCompiler"
    local runner = engine and engine.BehaviorScriptRunner or nil
    local rawText = tostring(request.rawText or request.normalizedText or "")
    local compiled = type(context.compiledPlan) == "table" and context.compiledPlan
        or compiler.CompileFromText(rawText, record, context.player, { cell = context.cell })
    if not compiled then return false, "script_uncompilable" end

    if compiled.isCancel ~= true and context.evaluateCompliance ~= false
        and type(compiler.EvaluateCompliance) == "function"
    then
        local comp = compiler.EvaluateCompliance(record, compiled, context.complianceContext or context)
        if comp and comp.accepted ~= true then
            return {
                accepted = false,
                status = "refused",
                action = "BEHAVIOR_SCRIPT",
                npcID = npcID,
                reason = comp.reason or "refused",
                complianceOutcome = comp.outcome,
                handledByBehaviorScript = true,
            }
        end
    end

    local body = context.body or (PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(npcID)) or nil
    if runner and type(runner.Start) == "function" then
        local started, startReason, info = runner.Start(record, body, compiled, context.player, context.at, {
            resolveOnly = context.resolveOnly ~= false,
            complianceContext = context.complianceContext or context,
            skipComplianceCheck = true,
        })
        if not started then return false, startReason end
        local spoken = info and info.spokenText or nil
        return {
            accepted = true,
            status = "accepted",
            action = request.action or "BEHAVIOR_SCRIPT",
            npcID = npcID,
            planID = info and info.planId or ("bscript:" .. tostring(npcID)),
            reason = startReason,
            summary = info and info.summary or compiled.summary,
            spokenText = spoken,
            steps = compiled.steps,
            response = spoken and {
                text = spoken,
                fallback = spoken,
                templateID = "semantic.command.ack.ack_script_plan",
            } or nil,
            handledByBehaviorScript = true,
            request = request,
        }
    end
    return false, "behavior_script_runner_unavailable"
end

if Requests and type(Requests.RegisterHandler) == "function" then
    Requests.RegisterHandler("WAIT_AT", Handler)
    Requests.RegisterHandler("BEHAVIOR_SCRIPT", ScriptHandler)
end

Handler.BehaviorScript = ScriptHandler
return Handler
