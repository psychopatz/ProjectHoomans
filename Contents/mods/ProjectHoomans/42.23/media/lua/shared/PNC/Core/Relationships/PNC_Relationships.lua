--[[
    PNC Relationships Facade
    Personal relationships remain directed. Organizational faction war and
    looter policy now take precedence over the tactical classification.
]]

PNC = PNC or {}
PNC.Relationships = PNC.Relationships or {}

local Relationships = PNC.Relationships
local Core = PNC.Core
local Const = PNC.Const
local Types = PNC.Types
local ConflictPolicy = PNC.ConflictPolicy
    or require "PNC/Core/Combat/PNC_ConflictPolicy"

local function tacticalClassOf(value)
    return Types.ResolveTacticalClass(value)
end

function Relationships.AreNPCsEnemies(source, target, options)
    local policy = PNC.ConflictPolicy or ConflictPolicy
    if policy and type(policy.CanAttack) == "function" then
        return policy.CanAttack(source, target, options) == true
    end
    return false
end

function Relationships.SetTacticalClass(record, tacticalClass, reason)
    local normalized
    local previous
    local OrderSystem
    local Registry
    if not record or record.alive == false then
        return false, "invalid_record"
    end
    normalized = Types.NormalizeTacticalClass(tacticalClass)
    previous = tacticalClassOf(record)
    if previous == normalized then
        return false, "unchanged"
    end

    record.tacticalClass = normalized
    record.hostility = Types.DefaultHostility(normalized)
    if normalized == Const.TACTICAL_CLASS_HOSTILE and type(record.hostility) == "table" then
        record.hostility.originTacticalClass = record.hostility.originTacticalClass or previous
        if tostring(reason or "") == "attacked_by_player" then
            record.hostility.provokedByPlayer = true
            record.hostility.provokedReason = "attacked_by_player"
        elseif previous ~= Const.TACTICAL_CLASS_HOSTILE then
            record.hostility.provokedReason = tostring(reason or "relationship")
        end
    end
    record.runtime = record.runtime or {}
    record.runtime.target = nil
    record.runtime.attackAction = nil
    record.runtime.lastPathX = nil
    record.runtime.lastPathY = nil
    record.runtime.tacticalClassChangedReason = tostring(reason or "relationship")
    record.runtime.tacticalClassChangedAt = Core.Now()
    if normalized == Const.TACTICAL_CLASS_HOSTILE
        and tostring(reason or "") == "attacked_by_player"
    then
        record.runtime.factionSelfDefenseUntil = Core.Now() + 60000
    end
    record.nextThinkAt = Core.Now()
    record.activeJob = nil
    record.activeBehavior = nil

    if normalized == Const.TACTICAL_CLASS_HOSTILE then
        record.recruited = false
        record.ownerUsername = nil
        record.ownerOnlineID = nil
        OrderSystem = PNC.OrderSystem
        if OrderSystem and OrderSystem.SetOrder then
            OrderSystem.SetOrder(record, {
                kind = Const.ORDER_HOSTILE_HUNT,
                x = record.x,
                y = record.y,
                z = record.z,
            })
        else
            record.orderSpec = { kind = Const.ORDER_HOSTILE_HUNT }
        end
    end

    if PNC.SimulationClock and PNC.SimulationClock.Wake then
        PNC.SimulationClock.Wake(record, nil, Core.Now())
    end
    if PNC.Scheduler and PNC.Scheduler.Schedule then
        PNC.Scheduler.Schedule(
            record,
            Core.Now() + (tonumber(PNC.Scheduler.SLOT_MS) or 50)
        )
    end

    Registry = PNC.Registry
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "tacticalClass")
        Registry.MarkDirty(record, "hostility")
    end
    if PNC.Network and type(PNC.Network.BroadcastRecord) == "function" then
        PNC.Network.BroadcastRecord(record, tostring(reason or "tactical_class"))
    end
    if Core and Core.LogInfo then
        Core.LogInfo("PNC tactical class transition id=" .. tostring(record.id)
            .. " from=" .. tostring(previous)
            .. " to=" .. tostring(normalized)
            .. " reason=" .. tostring(reason or "relationship"))
    end
    return true, "changed"
end

function Relationships.ProvokeNeutralByPlayer(record)
    if type(record) == "table" and type(record.fleeState) == "table"
        and record.fleeState.active == true
    then
        return false, "fleeing"
    end
    if tacticalClassOf(record) ~= Const.TACTICAL_CLASS_NEUTRAL then
        return false, "not_neutral"
    end
    return Relationships.SetTacticalClass(
        record,
        Const.TACTICAL_CLASS_HOSTILE,
        "attacked_by_player"
    )
end

return Relationships
