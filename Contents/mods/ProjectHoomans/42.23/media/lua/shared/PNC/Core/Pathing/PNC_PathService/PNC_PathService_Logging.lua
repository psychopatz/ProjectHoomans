--[[
    PNC Path Service Logging
    Focused move diagnostics and log formatting helpers.
]]

PNC = PNC or {}
PNC.PathService = PNC.PathService or {}

local PathService = PNC.PathService
PathService.Internal = PathService.Internal or {}

local Internal = PathService.Internal
local Core = PNC.Core
local Diagnostics = PNC.PerformanceScalingDiagnostics

function Internal.describeGoal(goal)
    if not goal then
        return "nil"
    end
    return tostring(goal.x) .. "," .. tostring(goal.y) .. "," .. tostring(goal.z)
end

function Internal.describePoint(x, y, z)
    return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
end

function Internal.describeSquare(square)
    if not square then
        return "nil"
    end
    return Internal.describePoint(square:getX(), square:getY(), square:getZ())
end

function Internal.describeRecord(record)
    if not record then
        return "npc[nil]"
    end
    local factionId = (type(record.affiliation) == "table" and record.affiliation.factionID)
        or record.factionID or "none"
    return tostring(record.name or "Unknown NPC")
        .. "["
        .. tostring(record.id or "nil")
        .. "]"
        .. " faction="
        .. tostring(factionId)
        .. " tacticalClass="
        .. tostring(record.tacticalClass or "unknown")
        .. " job="
        .. tostring(record.activeJob or "nil")
        .. " behavior="
        .. tostring(record.activeBehavior or "nil")
        .. " order="
        .. tostring(record.orderSpec and record.orderSpec.kind or "none")
end

function Internal.describeZombieTarget(zombie)
    local target
    local name
    if not zombie or not zombie.getTarget then
        return "nil"
    end
    target = zombie:getTarget()
    if not target then
        return "nil"
    end
    if target.getUsername then
        name = target:getUsername()
    elseif target.getDescriptor and target:getDescriptor() and target:getDescriptor().getForename then
        name = target:getDescriptor():getForename()
    end
    return tostring(name or tostring(target))
end

function Internal.buildMoveLogMessage(record, zombie, lane, event, reason, extra)
    local goal = lane and lane.goal or nil
    local intentReason = lane and lane.intentReason or record and record.runtime and record.runtime.moveIntent and record.runtime.moveIntent.reason or nil
    local requestedBy = lane and lane.requestedByBehavior or record and record.activeBehavior or record and record.activeJob or "nil"
    local actionState = Internal.getActionStateName(zombie)
    return Internal.describeRecord(record)
        .. " move="
        .. tostring(event or "unknown")
        .. " phase="
        .. tostring(lane and lane.phase or "nil")
        .. " mode="
        .. tostring(lane and lane.mode or "nil")
        .. " reason="
        .. tostring(reason or "none")
        .. " intentReason="
        .. tostring(intentReason or "none")
        .. " requestedBy="
        .. tostring(requestedBy)
        .. " goal="
        .. Internal.describeGoal(goal)
        .. " revision="
        .. tostring(lane and lane.goalRevision or 0)
        .. " action="
        .. tostring(actionState ~= "" and actionState or "idle")
        .. " lastAction="
        .. tostring(lane and lane.lastActionState or (actionState ~= "" and actionState or "idle"))
        .. " path2="
        .. tostring(Internal.hasPath2(zombie))
        .. " owner="
        .. tostring(lane and lane.ownerMode or "none")
        .. " recoveries="
        .. tostring(lane and lane.recoveryCount or 0)
        .. " fallbacks="
        .. tostring(lane and lane.fallbackCount or 0)
        .. " target="
        .. Internal.describeZombieTarget(zombie)
        .. " pos="
        .. tostring(zombie and zombie.getX and string.format("%.2f", zombie:getX()) or "nil")
        .. ","
        .. tostring(zombie and zombie.getY and string.format("%.2f", zombie:getY()) or "nil")
        .. ","
        .. tostring(zombie and zombie.getZ and zombie:getZ() or "nil")
        .. (extra and extra ~= "" and (" " .. tostring(extra)) or "")
end

function Internal.logMoveWarning(record, zombie, lane, event, reason, extra)
    local now = Core.Now()
    local key = tostring(event or "unknown")
        .. "|"
        .. tostring(reason or "none")
        .. "|"
        .. tostring(lane and lane.phase or "nil")
        .. "|"
        .. tostring(lane and lane.ownerMode or "none")
    local npcKey = tostring(event or "unknown") .. "|" .. tostring(reason or "none")
    local runtime = record and record.runtime or nil
    if runtime then
        runtime._moveWarnAtByKey = runtime._moveWarnAtByKey or {}
        local lastForNpc = tonumber(runtime._moveWarnAtByKey[npcKey]) or 0
        if lastForNpc > 0 and (now - lastForNpc) < 15000 then
            return
        end
        local npcKeyCount = 0
        for _ in pairs(runtime._moveWarnAtByKey) do npcKeyCount = npcKeyCount + 1 end
        if npcKeyCount >= 24 then
            runtime._moveWarnAtByKey = {}
        end
        runtime._moveWarnAtByKey[npcKey] = now
    end
    if lane then
        lane.lastWarnAtByKey = lane.lastWarnAtByKey or {}
        local lastForKey = tonumber(lane.lastWarnAtByKey[key]) or 0
        if lastForKey > 0 and (now - lastForKey) < 15000 then
            return
        end
        local keyCount = 0
        for _ in pairs(lane.lastWarnAtByKey) do keyCount = keyCount + 1 end
        if keyCount >= 16 then
            lane.lastWarnAtByKey = {}
        end
        lane.lastWarnAtByKey[key] = now
        lane.lastWarnKey = key
        lane.lastWarnAt = now
    end
    if Diagnostics and Diagnostics.NPCThreatAuditEnabled == true
        and Diagnostics.LogNPCThreatAudit
        and record and tostring(record.activeBehavior or "")
            :find("CombatGuard", 1, true)
    then
        local target = record.runtime and record.runtime.target or nil
        local actionState = Internal.getActionStateName and Internal.getActionStateName(zombie) or ""
        Diagnostics.LogNPCThreatAudit("combat_path_warning", {
            "npc=" .. tostring(record.id or ""),
            "event=" .. tostring(event or ""),
            "reason=" .. tostring(reason or ""),
            "behavior=" .. tostring(record.activeBehavior or ""),
            "targetKind=" .. tostring(target and target.kind or ""),
            "targetId=" .. tostring(target
                and (target.zombieId or target.id) or ""),
            "targetSource=" .. tostring(record.runtime
                and record.runtime.targetSource or ""),
            "pathPhase=" .. tostring(lane and lane.phase or ""),
            "pathOwner=" .. tostring(lane and lane.ownerMode or ""),
            "action=" .. tostring(actionState ~= ""
                and actionState or "idle"),
        })
    end
    Core.LogWarn(Internal.buildMoveLogMessage(record, zombie, lane, event, reason, extra))
end

function Internal.logMoveDebug(record, zombie, lane, event, reason, extra)
    local now
    local key
    local interval
    if not Internal.isMovementDebugEnabled(record) then
        return
    end
    now = Core.Now()
    key = table.concat({
        tostring(event or "unknown"),
        tostring(reason or "none"),
        tostring(lane and lane.phase or "nil"),
        tostring(lane and lane.ownerMode or "none"),
        tostring(Internal.getActionStateName(zombie)),
        tostring(lane and lane.blockReason or ""),
    }, "|")
    interval = (event == "progress"
        or event == "special_progress"
        or event == "special_cooldown") and 5000 or 1500
    if lane and lane.lastDebugLogKey == key
        and (now - (tonumber(lane.lastDebugLogAt) or 0)) < interval
    then
        return
    end
    if lane then
        lane.lastDebugLogKey = key
        lane.lastDebugLogAt = now
    end
    Core.Log("DEBUG", Internal.buildMoveLogMessage(record, zombie, lane, event, reason, extra))
end

function Internal.logMoveTransition(record, zombie, lane, verb, reason, extra)
    Internal.logMoveDebug(record, zombie, lane, verb, reason, extra)
end

-- Passage events are gated behind movement debug to avoid main-thread
-- console.txt I/O spikes during multi-companion fence/window crossings.
function Internal.logTraversalEvent(record, zombie, lane, eventName, reason,
    extra)
    if not Core or not Core.LogInfo then return end
    if Internal.isMovementDebugEnabled
        and not Internal.isMovementDebugEnabled(record)
    then
        return
    end
    Core.LogInfo(
        "[PNC][PATH] traversal_" .. tostring(eventName or "event")
            .. " " .. Internal.buildMoveLogMessage(
                record,
                zombie,
                lane,
                eventName,
                reason,
                extra
            )
    )
end
