local ThreatGuard = PNC.BehaviorThreatGuard
local Internal = ThreatGuard.Internal
local Const = PNC.Const or {}
local Targeting = PNC.BehaviorTargeting
local Companion = PNC.BehaviorCompanion
local Diagnostics = PNC.PerformanceScalingDiagnostics
local SCAN_MS = Internal.SCAN_MS
local VALIDATE_MS = Internal.VALIDATE_MS
local publishZombieGroupAlert = Internal.PublishZombieGroupAlert
local auditDecision = Internal.AuditDecision
local retainableTarget = Internal.RetainableTarget

ThreatGuard.BaseAlerts = ThreatGuard.BaseAlerts or {}
local BASE_THREAT_TTL_MS = 2500

function Internal.PublishBaseThreat(baseId, target, now)
    if not baseId or type(target) ~= "table" or target.alertOnly == true then
        return nil
    end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.PublishBaseThreat) == "function"
    then
        return PNC.WorkBlackboard.PublishBaseThreat(baseId, target, now)
    end
    local key = tostring(baseId)
    local at = tonumber(now) or 0
    local alert = {
        kind = target.kind,
        zombieId = target.zombieId,
        id = target.id,
        npcId = target.npcId,
        onlineID = target.onlineID,
        target = target.target,
        body = target.body,
        x = tonumber(target.x) or 0,
        y = tonumber(target.y) or 0,
        z = tonumber(target.z) or 0,
        visible = target.visible ~= false,
        threatening = target.threatening == true or target.kind == "zombie",
        groupAlert = true,
        observedAt = at,
        expiresAt = at + BASE_THREAT_TTL_MS,
    }
    ThreatGuard.BaseAlerts[key] = alert
    return alert
end

function Internal.GetBaseThreat(baseId, now)
    if not baseId then return nil end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.GetBaseThreat) == "function"
    then
        return PNC.WorkBlackboard.GetBaseThreat(baseId, now)
    end
    local key = tostring(baseId)
    local alert = ThreatGuard.BaseAlerts[key]
    if type(alert) ~= "table" then return nil end
    if (tonumber(now) or 0) >= (tonumber(alert.expiresAt) or 0) then
        ThreatGuard.BaseAlerts[key] = nil
        return nil
    end
    return alert
end

function Internal.ClearBaseThreat(baseId)
    if not baseId then return end
    if PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.ClearBaseThreat) == "function"
    then
        PNC.WorkBlackboard.ClearBaseThreat(baseId)
    end
    ThreatGuard.BaseAlerts[tostring(baseId)] = nil
end

local function publishIfBase(threatContext, target, now)
    if threatContext and threatContext.baseId and target
        and target.alertOnly ~= true
    then
        Internal.PublishBaseThreat(threatContext.baseId, target, now)
    end
    return target
end

function Internal.LogTransition(eventName, record, zombie, state, target, reason)
    local runtime = record and record.runtime or {}
    local modData = zombie and zombie.getModData and zombie:getModData() or nil
    local action = zombie and zombie.getActionStateName
        and zombie:getActionStateName() or ""
    local nativeTarget = zombie and zombie.getTarget
        and zombie:getTarget() ~= nil or false
    if Diagnostics and Diagnostics.NPCThreatAuditEnabled == true
        and Diagnostics.LogNPCThreatAudit
    then
        Diagnostics.LogNPCThreatAudit("threat_guard_" .. tostring(eventName), {
            "npc=" .. tostring(record and record.id or ""),
            "behavior=" .. tostring(record and record.activeBehavior or ""),
            "source=" .. tostring(state and state.source or ""),
            "phase=" .. tostring(state and state.phase or ""),
            "targetId=" .. tostring(target and (target.zombieId
                or target.id or target.onlineID) or ""),
            "targetKind=" .. tostring(target and target.kind or ""),
            "targetThreatening=" .. tostring(target
                and target.threatening == true),
            "proximityAlert=" .. tostring(target
                and target.proximityAlert == true),
            "alertOnly=" .. tostring(target and target.alertOnly == true),
            "targetSource=" .. tostring(runtime.targetSource or ""),
            "attackType=" .. tostring(record and record.attackType or ""),
            "nativeAction=" .. tostring(action or ""),
            "nativeTarget=" .. tostring(nativeTarget),
            "reason=" .. tostring(reason or ""),
        })
        return
    end
    if not Diagnostics or Diagnostics.SeatingAuditEnabled ~= true
        or not Diagnostics.LogSeatingAudit then
        return
    end
    Diagnostics.LogSeatingAudit("threat_guard_" .. tostring(eventName), {
        "npc=" .. tostring(record and record.id or ""),
        "order=" .. tostring(record and record.orderSpec
            and record.orderSpec.kind or ""),
        "job=" .. tostring(record and record.activeJob or ""),
        "behavior=" .. tostring(record and record.activeBehavior or ""),
        "source=" .. tostring(state and state.source or ""),
        "owner=" .. tostring(state and state.ownerKind or ""),
        "phase=" .. tostring(state and state.phase or ""),
        "targetId=" .. tostring(target and (target.zombieId
            or target.id or target.onlineID) or ""),
        "targetKind=" .. tostring(target and target.kind or ""),
        "targetThreatening=" .. tostring(target
            and target.threatening == true),
        "targetSource=" .. tostring(runtime.targetSource or ""),
        "attackType=" .. tostring(record and record.attackType or ""),
        "scene=" .. tostring(runtime.animationScene
            and runtime.animationScene.id or ""),
        "nativeAction=" .. tostring(action or ""),
        "nativeTarget=" .. tostring(nativeTarget),
        "nativeBump=" .. tostring(modData
            and modData.PNC_BumpRequestedType or ""),
        "reason=" .. tostring(reason or ""),
    })
end

local function tgClockMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
    if not prof or not runtime then return end
    local dt = tgClockMs() - tStart
    if dt >= 40 then
        runtime._tgSub = "npc=" .. tostring(tNpc)
            .. ",imm=" .. tostring(tImm)
            .. ",prox=" .. tostring(tProx)
            .. ",alrt=" .. tostring(tAlert)
            .. ",comp=" .. tostring(tComp)
    end
end

function Internal.RefreshTarget(record, state, threatContext, now)
    local runtime = record.runtime or {}
    local prof = Diagnostics and Diagnostics.Enabled == true
    local tStart = prof and tgClockMs() or 0
    local tNpc, tImm, tProx, tAlert, tComp = 0, 0, 0, 0, 0
    runtime._tgSub = nil
    local current = state.target or runtime.target
    local candidate
    local options
    if current and Targeting and Targeting.UpdateTargetFromWorld then
        if now >= (tonumber(state.nextValidateAt) or 0) then
            current = Targeting.UpdateTargetFromWorld(record, current)
            state.nextValidateAt = now + VALIDATE_MS
        end
        if Internal.IsThreat(current, threatContext) then
            auditDecision("target_valid", record, nil, current, "validated")
            return current
        end
        if retainableTarget(current, now, threatContext) then
            auditDecision("target_retained", record, nil, current,
                "visibility_or_registry_gap")
            return current
        end
    end
    if state.target and retainableTarget(state.target, now, threatContext) then
        auditDecision("target_retained", record, nil, state.target,
            "refresh_returned_nil")
        return state.target
    end
    runtime.target = nil
    runtime.targetSource = nil
    runtime.targetAt = nil
    state.target = nil
    if now < (tonumber(state.nextScanAt) or 0) then return nil end
    state.nextScanAt = now + SCAN_MS
    -- O(1) Base-Wide Shared Threat Alert fast-path: if another defender on this
    -- base already located a live threat, validate & engage it without running
    -- duplicate spatial/LOS sweeps per defender.
    if threatContext and threatContext.baseId then
        local sharedAlert = Internal.GetBaseThreat(threatContext.baseId, now)
        if sharedAlert then
            local validated = sharedAlert
            if Targeting and Targeting.UpdateTargetFromWorld then
                validated = Targeting.UpdateTargetFromWorld(record, sharedAlert)
            end
            if validated and Internal.IsThreat(validated, threatContext) then
                auditDecision("target_acquired", record, nil, validated,
                    "base_shared_alert")
                return validated
            elseif not validated then
                Internal.ClearBaseThreat(threatContext.baseId)
            end
        end
    end
    -- Fast spatial pre-check: when SpatialIndex reports 0 zombies within scan
    -- range and no urgent zombie attacker/alert is recorded, skip redundant
    -- zombie LOS sweeps cleanly while still checking hostile NPCs & group alerts.
    local zombiesPresent = true
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryZombies) == "function"
        and runtime.zombieAttacker == nil
        and runtime.zombieAlert == nil
        and runtime.recentAttacker == nil
    then
        local scanRad = math.max(
            tonumber(threatContext.radius) or 0,
            tonumber(Const.TARGET_IMMEDIATE_THREAT_RADIUS) or 6
        )
        local nearZ = PNC.SpatialIndex.QueryZombies(
            tonumber(record.x) or threatContext.x,
            tonumber(record.y) or threatContext.y,
            scanRad
        )
        if type(nearZ) == "table" and #nearZ == 0 then
            zombiesPresent = false
        end
    end
    if Targeting and Targeting.ResolveImmediateNPCThreat then
        local s0 = prof and tgClockMs() or 0
        candidate = Targeting.ResolveImmediateNPCThreat(record)
        if prof then tNpc = tgClockMs() - s0 end
        if Internal.IsThreat(candidate, threatContext) then
            auditDecision("target_acquired", record, nil, candidate,
                "immediate_npc")
            stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
            return publishIfBase(threatContext, candidate, now)
        end
    end
    if zombiesPresent and Targeting and Targeting.ResolveImmediateZombieThreat then
        local s0 = prof and tgClockMs() or 0
        candidate = Targeting.ResolveImmediateZombieThreat(record)
        if prof then tImm = tgClockMs() - s0 end
        if Internal.IsThreat(candidate, threatContext) then
            publishZombieGroupAlert(record, candidate, now)
            auditDecision("target_acquired", record, nil, candidate,
                "immediate_zombie")
            stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
            return publishIfBase(threatContext, candidate, now)
        end
    end
    if zombiesPresent and PNC.Perception and PNC.Perception.FindProximityZombieAlert then
        local s0 = prof and tgClockMs() or 0
        candidate = PNC.Perception.FindProximityZombieAlert(
            record,
            threatContext.radius
        )
        if prof then tProx = tgClockMs() - s0 end
        if Internal.IsThreat(candidate, threatContext) then
            auditDecision("target_acquired", record, nil, candidate,
                candidate.alertOnly and "group_alert" or "proximity")
            stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
            return publishIfBase(threatContext, candidate, now)
        end
    end
    local sAlert0 = prof and tgClockMs() or 0
    if PNC.Perception and PNC.Perception.FindNPCGroupAlert then
        candidate = PNC.Perception.FindNPCGroupAlert(
            record,
            math.max(
                tonumber(threatContext.radius) or 0,
                tonumber(Const.NPC_GROUP_ALERT_RADIUS) or 0
            ),
            true
        )
        if Internal.IsThreat(candidate, threatContext) then
            if prof then tAlert = tgClockMs() - sAlert0 end
            auditDecision("target_acquired", record, nil, candidate,
                "npc_group_alert")
            stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
            return candidate
        end
    end
    if PNC.Perception and PNC.Perception.FindAllyThreatAlert then
        local allowIndoorAssist = Internal.AttackEnabled
            and Internal.AttackEnabled(record) == true
            or (tostring(record.attackType or Const.ATTACK_TYPE_AUTO or "auto")
                ~= tostring(Const.ATTACK_TYPE_NONE or "none"))
        candidate = PNC.Perception.FindAllyThreatAlert(
            record,
            threatContext.radius,
            allowIndoorAssist
        )
        if Internal.IsThreat(candidate, threatContext) then
            if prof then tAlert = tgClockMs() - sAlert0 end
            auditDecision("target_acquired", record, nil, candidate,
                candidate.indoorAssist == true
                    and "ally_indoor_assist" or "ally_threat_warning")
            stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
            return candidate
        end
    end
    if prof then tAlert = tgClockMs() - sAlert0 end
    options = {
        areaDefense = threatContext.targetPolicy ~= "owner",
    }
    if threatContext.targetPolicy == "owner" then
        options.ownerEngaged = runtime.followState
            and runtime.followState.ownerEngaged == true or false
    end
    local sComp0 = prof and tgClockMs() or 0
    if Companion and Companion.Internal
        and Companion.Internal.ResolveThreatTarget
    then
        candidate = Companion.Internal.ResolveThreatTarget(
            record,
            threatContext,
            options
        )
    elseif threatContext.targetPolicy == "owner"
        and Targeting
        and Targeting.ResolveCompanionProtectionTarget
    then
        candidate = Targeting.ResolveCompanionProtectionTarget(
            record,
            options.ownerEngaged
        )
    elseif Targeting and Targeting.ResolveRoamingEngageTarget then
        candidate = Targeting.ResolveRoamingEngageTarget(
            record,
            threatContext.radius
        )
    end
    if prof then tComp = tgClockMs() - sComp0 end
    if Internal.IsThreat(candidate, threatContext) then
        auditDecision("target_acquired", record, nil, candidate,
            "resolver")
        stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
        return publishIfBase(threatContext, candidate, now)
    end
    auditDecision("target_rejected", record, nil, candidate, "no_eligible_threat")
    stampTgSub(runtime, prof, tStart, tNpc, tImm, tProx, tAlert, tComp)
    return nil
end

return ThreatGuard
