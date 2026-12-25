-- Restart-safe Behavior Script Orchestrator for controllable colonists.
-- Manages active multi-step scripts on record.runtime.behaviorScript (ephemeral,
-- pure primitives, zero Java objects), emits spoken plan verification on start,
-- supports instant stop/cancel ("okay that's enough", "stop", "follow me"),
-- yields to combat/threats, and auto-reconciles cleanly across save/restarts.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Compiler = PNC.ConvoEngine.BehaviorScriptCompiler
    or require "PNC/ConvoEngine/BehaviorScriptCompiler"
local GrammarJoin = PNC.ConvoEngine.GrammarJoin
    or require "PNC/ConvoEngine/GrammarJoin"
pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")

local Runner = PNC.ConvoEngine.BehaviorScriptRunner or {}
PNC.ConvoEngine.BehaviorScriptRunner = Runner

Runner.VERSION = 1
Runner.DEFAULT_TTL_MS = 90000

-- Unique per-boot session epoch so any stale state surviving a restart or
-- deserialization is detected and cleared on the very first reconcile tick.
local function randToken()
    if type(ZombRand) == "function" then
        return tostring(ZombRand(100000, 999999))
    end
    if math and type(math.random) == "function" then
        return tostring(math.random(100000, 999999))
    end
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
    if type(fields) == "string" and fields ~= "" then
        line = line .. " " .. fields
    end
    if PNC.Core and type(PNC.Core.LogInfo) == "function" then
        PNC.Core.LogInfo(line)
    elseif print then
        print("[PNC][INFO] " .. line)
    end
end

local function resetMovement(record, body, reason)
    local ps = PNC.PathService
    if ps and ps.Commands and type(ps.Commands.Reset) == "function" then
        pcall(ps.Commands.Reset, record, body, reason)
        return true
    end
    if PNC.BehaviorCommon and type(PNC.BehaviorCommon.HaltMovement) == "function" then
        pcall(PNC.BehaviorCommon.HaltMovement, record, body, reason)
        return true
    end
    return false
end

local function requestMoveTo(record, body, tx, ty, tz, reason)
    local common = PNC.BehaviorCommon
    if body and common and type(common.MoveRecord) == "function" then
        local ok, moved, state = pcall(
            common.MoveRecord,
            record,
            body,
            tx,
            ty,
            tz,
            "walk",
            1.25,
            reason or "behavior_script_move",
            {
                navigationPolicy = "local",
                finalX = tx,
                finalY = ty,
                finalZ = tz,
            }
        )
        if ok and moved ~= false then return true, state or "move_intent" end
        return false, state or "move_rejected"
    end
    return false, "move_record_unavailable"
end

local Speech = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner_Speech"
local playerDisplayName = Speech.playerDisplayName
local _speechDeps = { isAuditEnabled = isAuditEnabled, auditLog = auditLog }

local function speakScriptLine(record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
    return Speech.speakScriptLine(_speechDeps, record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
end

function Runner.IsActive(record, at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = type(rt) == "table" and rt.behaviorScript or nil
    if type(bs) ~= "table" or bs.active ~= true then return false end
    if bs.sessionEpoch ~= RUNNER_EPOCH then return false end
    local now = nowMs(at)
    if now > (tonumber(bs.expiresAt) or 0) then return false end
    return true
end

local function copyPrimitiveOrderSpec(spec)
    if type(spec) ~= "table" then return nil end
    local copy = {}
    for k, v in pairs(spec) do
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then
            copy[k] = v
        end
    end
    return copy
end

local function restoreOrderState(record, bs, reason)
    if type(record) ~= "table" then return end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local prevSpec = bs and bs.prevOrderSpec or nil
    if reason == "follow_override" then
        if prevSpec and prevSpec.kind == "follow" then
            record.orderSpec = copyPrimitiveOrderSpec(prevSpec)
        else
            record.orderSpec = { kind = "follow" }
        end
        if rt then rt.followOrderActive = true end
        return
    end
    if reason == "player_cancelled" then
        -- Explicit stop ("okay that's enough", "stop"): stay put instead of
        -- snapping straight back to follow until the player says "follow me".
        if prevSpec and prevSpec.kind ~= "follow" and prevSpec.kind ~= "behavior_script" then
            record.orderSpec = copyPrimitiveOrderSpec(prevSpec)
        else
            record.orderSpec = { kind = "guard", x = record.x, y = record.y, z = record.z or 0 }
        end
        if rt then rt.followOrderActive = false end
        return
    end
    -- Natural completion, restart reconcile, or combat interrupt:
    -- restore previous non-behavior_script order cleanly.
    if prevSpec and prevSpec.kind ~= "behavior_script" then
        record.orderSpec = copyPrimitiveOrderSpec(prevSpec)
        if rt and prevSpec.kind == "follow" then
            rt.followOrderActive = true
        end
    elseif type(record.orderSpec) == "table" and record.orderSpec.kind == "behavior_script" then
        record.orderSpec = nil
    end
end

local function releaseLootClaims(record)
    local providers = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanProviders or nil
    local pickup = providers and providers.Pickup or nil
    if pickup and type(pickup.ReleaseClaimsFor) == "function" and record and record.id ~= nil then
        pickup.ReleaseClaimsFor(record.id)
    end
end

-- Cleanly cancels an active behavior script (from stop words, "follow me",
-- combat interruption, timeout, or restart reconciliation).
function Runner.Cancel(record, body, reason, player, at)
    if type(record) ~= "table" then return false end
    local now = nowMs(at)
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local bs = rt and rt.behaviorScript or nil
    local hadActive = type(bs) == "table" and bs.active == true
    local prevOrderKind = bs and bs.prevOrderKind or nil

    if rt then
        rt.behaviorScript = nil
    end
    releaseLootClaims(record)
    restoreOrderState(record, bs, reason)
    if record.activeBehavior == "BehaviorScript"
        or (type(record.activeBehavior) == "string" and string.sub(record.activeBehavior, 1, 14) == "BehaviorScript")
    then
        record.activeBehavior = nil
    end
    if record.activeJob == "BehaviorScript" then
        record.activeJob = nil
    end
    resetMovement(record, body, "behavior_script_" .. tostring(reason or "cancelled"))
    if hadActive and isAuditEnabled() then
        auditLog("cancel", record, "reason=" .. tostring(reason or "cancelled") .. " prevOrder=" .. tostring(prevOrderKind or "none"))
    end
    if hadActive and (reason == "player_cancelled" or reason == "follow_override") then
        local role = reason == "follow_override" and "ack_follow" or "ack_script_cancelled"
        speakScriptLine(record, player, role, nil, now)
    end
    return hadActive
end

-- Starts a compiled behavior script (or cancels if plan.isCancel / FOLLOW override).
-- Emits spoken plan verification so the player knows exactly what the NPC will do.
function Runner.Start(record, body, plan, player, at, options)
    options = type(options) == "table" and options or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, player)
    if not allowed then return false, authReason end
    if type(plan) ~= "table" then return false, "invalid_plan" end
    local now = nowMs(at)

    -- Stop-word phrase ("okay that's enough", "stop", "never mind")
    if plan.isCancel == true then
        local cancelled = Runner.Cancel(record, body, "player_cancelled", player, now)
        return true, cancelled and "script_cancelled" or "no_active_script"
    end

    -- Pure "follow me" overrides and cancels any running script cleanly
    if plan.stepCount == 1 and plan.steps[1] and plan.steps[1].kind == "FOLLOW" then
        if Runner.IsActive(record, now) then
            Runner.Cancel(record, body, "follow_override", player, now)
        end
        record.runtime = record.runtime or {}
        record.runtime.followOrderActive = true
        return true, "follow_resumed"
    end

    if type(plan.steps) ~= "table" or #plan.steps == 0 then
        return false, "empty_plan"
    end

    record.runtime = record.runtime or {}
    local existingOrder = type(record.orderSpec) == "table" and record.orderSpec or nil
    local existingBs = type(record.runtime.behaviorScript) == "table" and record.runtime.behaviorScript or nil
    local prevOrderSpec = (existingOrder and existingOrder.kind ~= "behavior_script")
        and copyPrimitiveOrderSpec(existingOrder)
        or (existingBs and existingBs.prevOrderSpec) or nil
    local prevOrderKind = (prevOrderSpec and prevOrderSpec.kind)
        or (record.runtime.followOrderActive == true and "follow" or nil)

    planSeq = planSeq + 1
    local summary = plan.summary or Compiler.DescribePlan(plan)
    local hadPickupStep = false
    for idx = 1, #plan.steps do
        if plan.steps[idx] and plan.steps[idx].kind == "PICKUP" then
            hadPickupStep = true
            break
        end
    end
    local planId = "bscript:" .. tostring(record.id) .. ":" .. tostring(planSeq)
    record.runtime.behaviorScript = {
        active = true,
        planId = planId,
        sessionEpoch = RUNNER_EPOCH,
        steps = plan.steps,
        currentIndex = 1,
        summary = summary,
        startedAt = now,
        expiresAt = now + Runner.DEFAULT_TTL_MS,
        prevOrderKind = prevOrderKind,
        prevOrderSpec = prevOrderSpec,
        playerName = playerDisplayName(player),
        hadPickupStep = hadPickupStep,
        collectedItems = {},
    }
    -- Switch into a dedicated `behavior_script` order state so FollowOwner
    -- never conflicts when the player walks around during execution.
    record.orderSpec = { kind = "behavior_script", planId = planId }
    record.runtime.followOrderActive = false
    record.activeJob = "BehaviorScript"
    record.activeBehavior = "BehaviorScript:" .. tostring(plan.steps[1] and plan.steps[1].kind or "start")
    record.nextThinkAt = now
    resetMovement(record, body, "behavior_script_started")

    -- Smart, non-invasive conversation hold yield: release the blocking
    -- `social.conversation` pose while keeping the chat lease active.
    if PNC.ConversationScene and type(PNC.ConversationScene.YieldForOrder) == "function" then
        PNC.ConversationScene.YieldForOrder(record, body, "behavior_script_started")
    end

    if isAuditEnabled() then
        local st1 = plan.steps[1] or {}
        local sc = type(st1.areaScope) == "table" and st1.areaScope or nil
        auditLog("start", record,
            "planId=" .. tostring(record.runtime.behaviorScript.planId)
            .. " steps=" .. tostring(#plan.steps)
            .. " first=" .. tostring(st1.kind or "nil")
            .. " filter=" .. tostring(st1.filter or "nil")
            .. " containers=" .. tostring(st1.includeContainers == true)
            .. " room=" .. tostring(sc and sc.room or "nil")
            .. " roomPos=" .. tostring(sc and sc.roomX or "nil") .. "," .. tostring(sc and sc.roomY or "nil")
            .. " prevOrder=" .. tostring(prevOrderKind or "none")
            .. " summary=\"" .. tostring(summary or "") .. "\"")
    end

    local _, spokenText = speakScriptLine(
        record, player, "ack_script_plan", summary, now, nil, nil, options.resolveOnly == true
    )
    if not spokenText and summary then
        spokenText = "Got it - I'll " .. tostring(summary) .. "."
    end
    return true, "script_started", {
        planId = record.runtime.behaviorScript.planId,
        summary = summary,
        spokenText = spokenText,
    }
end

-- Called from TickOwnership: auto-clears stale/restarted/expired/combat-interrupted
-- scripts so an NPC is NEVER stuck after a save/reload or combat encounter.
function Runner.Reconcile(record, body, at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = type(rt) == "table" and rt.behaviorScript or nil
    if type(bs) ~= "table" then
        -- Restart safety: if a persisted `behavior_script` orderSpec survived
        -- reload without ephemeral runtime.behaviorScript, clear it cleanly.
        if type(record) == "table" and type(record.orderSpec) == "table"
            and record.orderSpec.kind == "behavior_script"
        then
            record.orderSpec = nil
            if record.activeJob == "BehaviorScript" then record.activeJob = nil end
            if type(record.activeBehavior) == "string"
                and string.sub(record.activeBehavior, 1, 14) == "BehaviorScript"
            then
                record.activeBehavior = nil
            end
        end
        return false
    end
    local now = nowMs(at)
    if record.alive == false
        or bs.active ~= true
        or bs.sessionEpoch ~= RUNNER_EPOCH
        or now > (tonumber(bs.expiresAt) or 0)
        or rt.target ~= nil
        or rt.attackAction ~= nil
        or rt.combatTarget ~= nil
        or now < (tonumber(rt.inCombatUntil) or 0)
    then
        local why = bs.sessionEpoch ~= RUNNER_EPOCH and "restart_reconcile" or "interrupted"
        Runner.Cancel(record, body, why, nil, now)
        return false, why
    end
    return true
end

function Runner.Complete(record, body, player, at)
    local now = nowMs(at)
    local rt = type(record) == "table" and record.runtime or nil
    local bs = rt and rt.behaviorScript or nil
    if not bs then return false end
    local prevFollow = bs.prevOrderKind == "follow"
    rt.behaviorScript = nil
    releaseLootClaims(record)
    restoreOrderState(record, bs, "completed")
    if record.activeBehavior == "BehaviorScript"
        or (type(record.activeBehavior) == "string" and string.sub(record.activeBehavior, 1, 14) == "BehaviorScript")
    then
        record.activeBehavior = nil
    end
    if record.activeJob == "BehaviorScript" then
        record.activeJob = nil
    end
    if isAuditEnabled() then
        auditLog("complete", record,
            "planId=" .. tostring(bs.planId)
            .. " prevFollow=" .. tostring(prevFollow)
            .. " collected=" .. tostring(type(bs.collectedItems) == "table" and #bs.collectedItems or 0))
    end
    if bs.hadPickupStep == true then
        local lootSummary = GrammarJoin.FormatLootSummary(bs.collectedItems)
        if lootSummary then
            speakScriptLine(record, player, "ack_script_done_loot", bs.summary, now, {
                ["slot.loot.summary"] = lootSummary,
            }, bs.playerName)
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
        nowMs = nowMs,
        isAuditEnabled = isAuditEnabled,
        auditLog = auditLog,
        resetMovement = resetMovement,
        requestMoveTo = requestMoveTo,
    })
end

return Runner
