-- Unified Behavior Script Executor integrated with ActionPlanService & Watchdog.
-- Zero ModStorage bytes, pre-speech compliance gate, stall watchdog, combat pause/resume,
-- soft step-failure continuation, and activeActionPlan projection. <= 335 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Compiler = PNC.ConvoEngine.BehaviorScriptCompiler
    or require "PNC/ConvoEngine/BehaviorScriptCompiler"
local GrammarJoin = PNC.ConvoEngine.GrammarJoin
    or require "PNC/ConvoEngine/GrammarJoin"
local Watchdog = PNC.ConvoEngine.ActionPlanWatchdog
    or require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Watchdog"
pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")

local Runner = PNC.ConvoEngine.BehaviorScriptRunner or {}
PNC.ConvoEngine.BehaviorScriptRunner = Runner

Runner.VERSION = 2
Runner.DEFAULT_TTL_MS = 90000

local function randToken()
    if type(ZombRand) == "function" then return tostring(ZombRand(100000, 999999)) end
    if math and type(math.random) == "function" then return tostring(math.random(100000, 999999)) end
    return "0"
end

local RUNNER_EPOCH = "boot:" .. tostring(PNC.Core and type(PNC.Core.Now) == "function" and math.floor(PNC.Core.Now()) or 1)
    .. ":" .. randToken()
Runner.SESSION_EPOCH = RUNNER_EPOCH
local planSeq = 0

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function isAuditEnabled()
    local diag = PNC.PerformanceScalingDiagnostics
    return type(diag) == "table" and diag.BehaviorScriptAuditEnabled == true
end

local function auditLog(event, record, fields)
    if not isAuditEnabled() then return end
    local npcId = type(record) == "table" and tostring(record.id or "unknown") or "unknown"
    local line = "bscript_audit event=" .. tostring(event) .. " npc=" .. npcId
    if type(fields) == "string" and fields ~= "" then line = line .. " " .. fields end
    if PNC.Core and type(PNC.Core.LogInfo) == "function" then PNC.Core.LogInfo(line)
    elseif print then print("[PNC][INFO] " .. line) end
end

local function resetMovement(record, body, reason)
    local ps = PNC.PathService
    if ps and ps.Commands and type(ps.Commands.Reset) == "function" then pcall(ps.Commands.Reset, record, body, reason); return true end
    if PNC.BehaviorCommon and type(PNC.BehaviorCommon.HaltMovement) == "function" then pcall(PNC.BehaviorCommon.HaltMovement, record, body, reason); return true end
    return false
end

local function requestMoveTo(record, body, tx, ty, tz, reason)
    local common = PNC.BehaviorCommon
    if body and common and type(common.MoveRecord) == "function" then
        local ok, moved, state = pcall(common.MoveRecord, record, body, tx, ty, tz, "walk", 1.25,
            reason or "behavior_script_move", { navigationPolicy = "local", finalX = tx, finalY = ty, finalZ = tz })
        if ok and moved ~= false then return true, state or "move_intent" end
        return false, state or "move_rejected"
    end
    return false, "move_record_unavailable"
end

local Speech = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner_Speech"
local _speechDeps = { isAuditEnabled = isAuditEnabled, auditLog = auditLog }

local function speakScriptLine(record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
    return Speech.speakScriptLine(_speechDeps, record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
end

local function projectPlan(record, bs, overrides)
    if Watchdog and type(Watchdog.ProjectActivePlanState) == "function" then
        Watchdog.ProjectActivePlanState(record, bs, overrides)
    end
end

local function clearBehaviorMarkers(record)
    if type(record.activeBehavior) == "string" and string.sub(record.activeBehavior, 1, 14) == "BehaviorScript" then
        record.activeBehavior = nil
    end
    if record.activeJob == "BehaviorScript" then record.activeJob = nil end
end

function Runner.IsActive(record, at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = type(rt) == "table" and rt.behaviorScript or nil
    if type(bs) ~= "table" or bs.active ~= true or bs.sessionEpoch ~= RUNNER_EPOCH then return false end
    return nowMs(at) <= (tonumber(bs.expiresAt) or 0)
end

local function copyPrimitiveOrderSpec(spec)
    if type(spec) ~= "table" then return nil end
    local copy = {}
    for k, v in pairs(spec) do
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then copy[k] = v end
    end
    return copy
end

local function restoreOrderState(record, bs, reason)
    if type(record) ~= "table" then return end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local prevSpec = bs and bs.prevOrderSpec or nil
    if reason == "follow_override" then
        record.orderSpec = (prevSpec and prevSpec.kind == "follow") and copyPrimitiveOrderSpec(prevSpec) or { kind = "follow" }
        if rt then rt.followOrderActive = true end
        return
    end
    if reason == "player_cancelled" then
        record.orderSpec = (prevSpec and prevSpec.kind ~= "follow" and prevSpec.kind ~= "behavior_script")
            and copyPrimitiveOrderSpec(prevSpec) or { kind = "guard", x = record.x, y = record.y, z = record.z or 0 }
        if rt then rt.followOrderActive = false end
        return
    end
    if prevSpec and prevSpec.kind ~= "behavior_script" then
        record.orderSpec = copyPrimitiveOrderSpec(prevSpec)
        if rt and prevSpec.kind == "follow" then rt.followOrderActive = true end
    elseif type(record.orderSpec) == "table" and record.orderSpec.kind == "behavior_script" then
        record.orderSpec = nil
    end
end

local function releaseLootClaims(record)
    local pickup = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanProviders and PNC.ConvoEngine.ActionPlanProviders.Pickup or nil
    if pickup and type(pickup.ReleaseClaimsFor) == "function" and record and record.id ~= nil then
        pickup.ReleaseClaimsFor(record.id)
    end
end

function Runner.Cancel(record, body, reason, player, at)
    if type(record) ~= "table" then return false end
    local now = nowMs(at)
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local bs = rt and rt.behaviorScript or nil
    local hadActive = type(bs) == "table" and bs.active == true
    if bs and Watchdog and type(Watchdog.Clear) == "function" then Watchdog.Clear(bs.planId) end
    if rt then rt.behaviorScript = nil end
    if hadActive then
        projectPlan(record, bs, { status = (reason == "movement_stalled") and "stalled" or "cancelled", stopReason = tostring(reason or "cancelled"), updatedAt = now })
    end
    releaseLootClaims(record)
    restoreOrderState(record, bs, reason)
    clearBehaviorMarkers(record)
    resetMovement(record, body, "behavior_script_" .. tostring(reason or "cancelled"))
    if hadActive and (reason == "player_cancelled" or reason == "follow_override") then
        speakScriptLine(record, player, reason == "follow_override" and "ack_follow" or "ack_script_cancelled", nil, now)
    end
    return hadActive
end

function Runner.Start(record, body, plan, player, at, options)
    options = type(options) == "table" and options or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, player)
    if not allowed then return false, authReason end
    if type(plan) ~= "table" then return false, "invalid_plan" end
    local now = nowMs(at)

    if plan.isCancel == true then
        local cancelled = Runner.Cancel(record, body, "player_cancelled", player, now)
        return true, cancelled and "script_cancelled" or "no_active_script"
    end
    if plan.stepCount == 1 and plan.steps[1] and plan.steps[1].kind == "FOLLOW" then
        if Runner.IsActive(record, now) then Runner.Cancel(record, body, "follow_override", player, now) end
        record.runtime = record.runtime or {}
        record.runtime.followOrderActive = true
        return true, "follow_resumed"
    end
    if type(plan.steps) ~= "table" or #plan.steps == 0 then return false, "empty_plan" end

    if options.skipComplianceCheck ~= true and type(options.complianceContext) == "table"
        and type(Compiler.EvaluateCompliance) == "function"
    then
        local comp = Compiler.EvaluateCompliance(record, plan, options.complianceContext)
        if comp and comp.accepted ~= true then
            return false, comp.reason or "refused", { complianceOutcome = comp.outcome }
        end
    end

    if options.skipPreconditionCheck ~= true and type(Compiler.EvaluatePreconditions) == "function"
        and (body ~= nil or options.inventory ~= nil or options.checkPreconditions == true)
    then
        local pre = Compiler.EvaluatePreconditions(record, plan, body, options)
        if pre and pre.ok == false then
            return false, pre.reason or "missing_precondition_items", {
                precondition = pre, missingItems = pre.missingItems,
                searchRooms = pre.searchRooms, skill = pre.skill, spokenText = pre.reply,
            }
        end
    end

    record.runtime = record.runtime or {}
    local existingOrder = type(record.orderSpec) == "table" and record.orderSpec or nil
    local existingBs = type(record.runtime.behaviorScript) == "table" and record.runtime.behaviorScript or nil
    local prevOrderSpec = (existingOrder and existingOrder.kind ~= "behavior_script")
        and copyPrimitiveOrderSpec(existingOrder) or (existingBs and existingBs.prevOrderSpec) or nil
    local prevOrderKind = (prevOrderSpec and prevOrderSpec.kind) or (record.runtime.followOrderActive == true and "follow" or nil)

    planSeq = planSeq + 1
    local summary = plan.summary or Compiler.DescribePlan(plan)
    local hadPickupStep = false
    for idx = 1, #plan.steps do
        if plan.steps[idx] and (plan.steps[idx].kind == "PICKUP" or plan.steps[idx].primitive == "TRANSFER") then
            hadPickupStep = true; break
        end
    end
    local planId = "bscript:" .. tostring(record.id) .. ":" .. tostring(planSeq)
    local bs = {
        active = true, planId = planId, planID = planId, sessionEpoch = RUNNER_EPOCH,
        steps = plan.steps, currentIndex = 1, summary = summary,
        startedAt = now, expiresAt = now + Runner.DEFAULT_TTL_MS,
        prevOrderKind = prevOrderKind, prevOrderSpec = prevOrderSpec,
        playerName = Speech.playerDisplayName(player), hadPickupStep = hadPickupStep,
        pauseOnCombat = options.pauseOnCombat == true, pausedForCombat = false,
        collectedItems = {}, metadata = { softFailures = {}, summary = summary },
    }
    record.runtime.behaviorScript = bs
    record.orderSpec = { kind = "behavior_script", planId = planId }
    record.runtime.followOrderActive = false
    record.activeJob = "BehaviorScript"
    record.activeBehavior = "BehaviorScript:" .. tostring(plan.steps[1] and plan.steps[1].kind or "start")
    record.nextThinkAt = now
    resetMovement(record, body, "behavior_script_started")
    projectPlan(record, bs, { status = "active", currentStepIndex = 1, updatedAt = now })

    if PNC.ConversationScene and type(PNC.ConversationScene.YieldForOrder) == "function" then
        PNC.ConversationScene.YieldForOrder(record, body, "behavior_script_started")
    end

    local _, spokenText = speakScriptLine(record, player, "ack_script_plan", summary, now, nil, nil, options.resolveOnly == true)
    if not spokenText then
        spokenText = Speech.composeScriptReadback(record, player, "ack_script_plan", summary)
    end
    return true, "script_started", { planId = planId, summary = summary, spokenText = spokenText }
end

function Runner.Reconcile(record, body, at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = type(rt) == "table" and rt.behaviorScript or nil
    if type(bs) ~= "table" then
        if type(record) == "table" and type(record.orderSpec) == "table" and record.orderSpec.kind == "behavior_script" then
            record.orderSpec = nil
            clearBehaviorMarkers(record)
        end
        return false
    end
    local now = nowMs(at)
    if record.alive == false or bs.active ~= true or bs.sessionEpoch ~= RUNNER_EPOCH or now > (tonumber(bs.expiresAt) or 0) then
        local why = bs.sessionEpoch ~= RUNNER_EPOCH and "restart_reconcile" or "interrupted"
        Runner.Cancel(record, body, why, nil, now)
        return false, why
    end
    if Watchdog.IsInCombat(record, now) then
        if bs.pauseOnCombat == true then
            bs.pausedForCombat = true
            bs.metadata = bs.metadata or {}
            bs.metadata.pausedForCombat, bs.metadata.pauseReason = true, "combat_interrupt"
            Watchdog.CheckStall(bs.planId, nil, record.x, record.y, now, true)
            projectPlan(record, bs, { status = "paused", pausedForCombat = true, pauseReason = "combat_interrupt", updatedAt = now })
            return false, "paused_for_combat"
        end
        Runner.Cancel(record, body, "interrupted", nil, now)
        return false, "interrupted"
    elseif bs.pausedForCombat == true then
        bs.pausedForCombat = false
        if bs.metadata then bs.metadata.pausedForCombat, bs.metadata.pauseReason = false, nil end
        projectPlan(record, bs, { status = "active", pausedForCombat = false, updatedAt = now })
    end
    return true
end

function Runner.Complete(record, body, player, at)
    local now = nowMs(at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = rt and rt.behaviorScript or nil
    if not bs then return false end
    Watchdog.Clear(bs.planId)
    rt.behaviorScript = nil
    projectPlan(record, bs, { status = "completed", updatedAt = now })
    releaseLootClaims(record)
    restoreOrderState(record, bs, "completed")
    clearBehaviorMarkers(record)
    if bs.hadPickupStep == true then
        local lootSummary = GrammarJoin.FormatLootSummary(bs.collectedItems)
        if lootSummary then
            speakScriptLine(record, player, "ack_script_done_loot", bs.summary, now, { ["slot.loot.summary"] = lootSummary }, bs.playerName)
        else
            speakScriptLine(record, player, "ack_script_done_empty", bs.summary, now, nil, bs.playerName)
        end
    else
        speakScriptLine(record, player, "ack_script_done", bs.summary, now, nil, bs.playerName)
    end
    return true
end

do
    local Tick = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner_Tick"
    Tick.attach(Runner, {
        nowMs = nowMs, isAuditEnabled = isAuditEnabled, auditLog = auditLog,
        resetMovement = resetMovement, requestMoveTo = requestMoveTo,
        projectPlan = projectPlan, watchdog = Watchdog,
    })
end

return Runner
