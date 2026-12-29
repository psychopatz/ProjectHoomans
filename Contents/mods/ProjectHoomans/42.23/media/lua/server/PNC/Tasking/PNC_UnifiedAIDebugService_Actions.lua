-- Interactive debug actions for Unified AI Debug Lab (sliced from PNC_UnifiedAIDebugService).
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.UnifiedAIDebugService = PNC.UnifiedAIDebugService or {}

local Service = PNC.UnifiedAIDebugService
local Internal = Service.Internal or {}
Service.Internal = Internal

local function emitDebugShock(target, player, eventType, radius, severity, now)
    local bus = Internal.ResolveShockBus and Internal.ResolveShockBus() or nil
    if not bus or type(bus.Emit) ~= "function" then
        return false, "shock_bus_unavailable"
    end
    local ox = (target and tonumber(target.x))
        or (player and player.getX and tonumber(player:getX())) or 0
    local oy = (target and tonumber(target.y))
        or (player and player.getY and tonumber(player:getY())) or 0
    local oz = (target and tonumber(target.z))
        or (player and player.getZ and tonumber(player:getZ())) or 0
    local _, status = bus.Emit({
        eventType = eventType,
        x = ox + 3,
        y = oy,
        z = oz,
        radius = radius,
        severity = severity,
        sourceId = player and player.getUsername and tostring(player:getUsername()) or "debug_lab",
        targetId = target and tostring(target.id) or nil,
        dedupKey = "debug:" .. eventType .. ":" .. tostring(now),
        at = now,
    })
    if target and target.id and PNC.Tasking and PNC.Tasking.Commands
        and type(PNC.Tasking.Commands.Reevaluate) == "function"
    then
        PNC.Tasking.Commands.Reevaluate(target.id, "debug_shock:" .. eventType)
    end
    return true, "emitted:" .. tostring(status)
end

local function handleStreetAction(action, target, player, now)
    if not target then return "no_npc_selected" end
    if not PNC.StreetInteraction or type(PNC.StreetInteraction.HandleStreetAct) ~= "function" then
        return "street_interaction_unavailable"
    end
    local actMap = {
        street_greet = "GREET",
        street_antagonize = "ANTAGONIZE",
        street_defuse = "DEFUSE",
    }
    local src = player or {
        id = "debug_player",
        isPlayer = true,
        x = target.x and (tonumber(target.x) + 1) or 0,
        y = tonumber(target.y) or 0,
        z = tonumber(target.z) or 0,
    }
    local nearby = Internal.FindNearbyNPCs and Internal.FindNearbyNPCs(target, 16) or {}
    local ok, res = PNC.StreetInteraction.HandleStreetAct(src, target, actMap[action], {
        at = now,
        ignoreRange = true,
        witnessCandidates = nearby,
    })
    return tostring(actMap[action]) .. ":"
        .. (ok and tostring(res and res.beatId or "ok") or tostring(res))
end

local function handleWarnAllies(target, now)
    if not target then return "no_npc_selected" end
    local runtime = type(target.runtime) == "table" and target.runtime or {}
    local threat = type(runtime.target) == "table" and runtime.target or nil
    if not threat then
        local fx = tonumber(runtime.facingDirX) or 1
        local fy = tonumber(runtime.facingDirY) or 0
        threat = {
            kind = "zombie",
            zombieId = "debug_threat_" .. tostring(now),
            id = "debug_threat_" .. tostring(now),
            x = (tonumber(target.x) or 0) + fx * 5,
            y = (tonumber(target.y) or 0) + fy * 5,
            z = tonumber(target.z) or 0,
        }
    end
    local callouts = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts or nil
    if callouts and type(callouts.OnTargetChanged) == "function" then
        local ok, res = callouts.OnTargetChanged({
            target = threat,
            at = now,
            source = "unified_ai_debug_lab",
            ignoreWarningCooldown = true,
        }, target)
        local warn = type(res) == "table" and res.warning or nil
        local count = warn and type(warn.notified) == "table" and #warn.notified or 0
        local reason = warn and warn.reason or (type(res) == "string" and res or tostring(ok))
        return "warn_allies:" .. tostring(count) .. ":" .. tostring(reason)
    elseif PNC.Perception and type(PNC.Perception.PublishAllyThreatWarning) == "function" then
        local res = PNC.Perception.PublishAllyThreatWarning(target, threat, {
            at = now, ignoreCooldown = true,
        })
        local count = res and type(res.notified) == "table" and #res.notified or 0
        return "warn_allies:" .. tostring(count) .. ":" .. tostring(res and res.reason)
    end
    return "ally_warning_unavailable"
end

local function handleClearNpcAI(target, now)
    if not target then return "no_npc_selected" end
    local tid = tostring(target.id)
    local planSvc = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
    if planSvc and type(planSvc.Cancel) == "function" then
        pcall(planSvc.Cancel, tid, "debug_clear")
    end
    if PNC.AgitationService and PNC.AgitationService.Clear then
        PNC.AgitationService.Clear(target.id)
    end
    if PNC.PerceptionService and PNC.PerceptionService.ClearClues then
        PNC.PerceptionService.ClearClues(target)
    end
    if PNC.JointSceneLease and PNC.JointSceneLease.OnParticipantUnavailable then
        PNC.JointSceneLease.OnParticipantUnavailable(target.id, "debug_clear", now)
    end
    if PNC.SecondaryChannel and PNC.SecondaryChannel.ClearForRecord then
        local live = PNC.Registry and PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(target.id) or nil
        PNC.SecondaryChannel.ClearForRecord(target, live)
    end
    if PNC.AutonomyScorer and type(PNC.AutonomyScorer.Cooldowns) == "table" then
        PNC.AutonomyScorer.Cooldowns[tid] = nil
    end
    return "cleared:" .. tid
end

function Service.PerformAction(player, args)
    args = type(args) == "table" and args or {}
    local action = tostring(args.debugAction or args.unifiedAIAction or "")
    local npcId = args.npcId ~= nil and tostring(args.npcId) or nil
    local target = npcId and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId) or nil
    local now = Internal.NowMs and Internal.NowMs() or 0
    local statusMsg = "ok"

    if action == "emit_gunfire" then
        local _, msg = emitDebugShock(target, player, "shock.gunfire", 26, 90, now)
        statusMsg = "gunfire:" .. tostring(msg)
    elseif action == "emit_explosion" then
        local _, msg = emitDebugShock(target, player, "shock.explosion", 30, 98, now)
        statusMsg = "explosion:" .. tostring(msg)
    elseif action == "emit_weapon_aimed" then
        local _, msg = emitDebugShock(target, player, "shock.weapon_aimed", 16, 82, now)
        statusMsg = "weapon_aimed:" .. tostring(msg)
    elseif action == "emit_suspicious_sound" then
        if target and PNC.PerceptionService and type(PNC.PerceptionService.OnWorldSound) == "function" then
            local n = PNC.PerceptionService.OnWorldSound(
                (tonumber(target.x) or 0) + 4, tonumber(target.y) or 0, tonumber(target.z) or 0, 22, 35, "debug_sound"
            )
            statusMsg = "world_sound:listeners=" .. tostring(n)
        else
            local _, msg = emitDebugShock(target, player, "shock.suspicious_sound", 20, 55, now)
            statusMsg = "suspicious_sound:" .. tostring(msg)
        end
    elseif action == "street_greet" or action == "street_antagonize" or action == "street_defuse" then
        statusMsg = handleStreetAction(action, target, player, now)
    elseif action == "trigger_copresence" then
        if not target then
            statusMsg = "no_npc_selected"
        elseif PNC.CoPresenceService and type(PNC.CoPresenceService.TryTriggerForNPC) == "function" then
            local ok, reason = PNC.CoPresenceService.TryTriggerForNPC(target, now, { situationId = "situation.camp_chat" })
            statusMsg = "copresence:" .. tostring(ok) .. ":" .. tostring(reason)
        else
            statusMsg = "copresence_unavailable"
        end
    elseif action == "inject_mixin" then
        statusMsg = "dialogue_beats_active"
    elseif action == "reevaluate_ai" then
        if target and PNC.Tasking and PNC.Tasking.Commands
            and type(PNC.Tasking.Commands.Reevaluate) == "function"
        then
            local ok, lease = PNC.Tasking.Commands.Reevaluate(target.id, "unified_ai_debug_lab")
            statusMsg = "reevaluate:" .. tostring(ok)
                .. ":" .. tostring(type(lease) == "table" and lease.kind or lease)
        else
            statusMsg = "no_npc_selected"
        end
    elseif action == "clear_npc_ai" then
        statusMsg = handleClearNpcAI(target, now)
    elseif action == "test_warn_allies" then
        statusMsg = handleWarnAllies(target, now)
    end

    Service._lastActionStatus = statusMsg
    return Service.BuildSnapshot(target and target.id or npcId, player, statusMsg), statusMsg
end

return Service
