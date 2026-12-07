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

local function tacticalClassOf(value)
    return Types.ResolveTacticalClass(value)
end

local function isPeacefulTollLooter(record, otherRecord, factions, otherOrg)
    if not record or not factions or type(factions.IsLooterTollFaction) ~= "function" then
        return false
    end
    local fid = factions.GetFactionID and factions.GetFactionID(record)
        or record.factionID or record.factionId
        or (record.affiliation and record.affiliation.factionID)
    if not fid then return false end
    local fac = factions.Registry and factions.Registry.byID
        and factions.Registry.byID[fid] or nil
    if not fac or not factions.IsLooterTollFaction(fac) then return false end
    local now = Core and Core.Now and tonumber(Core.Now()) or 0
    local rt = record.runtime
    if type(rt) == "table" then
        if (tonumber(rt.factionSelfDefenseUntil) or 0) > now then
            return false
        end
        if rt.attackAction ~= nil then
            return false
        end
    end
    if otherOrg and factions.AreAtWar and factions.AreAtWar(fid, otherOrg) then
        return false
    end
    -- If other is a player companion, check whether looters are at war with the
    -- owner player's diplomacy faction.
    if otherRecord and (otherRecord.recruited == true or otherRecord.ownerUsername or otherRecord.ownerOnlineID)
        and factions.GetDiplomacyFactionForPlayerKey and factions.AreAtWar
    then
        local ownerKey = otherRecord.ownerPlayerKey
            or (otherRecord.ownerUsername and ("player:" .. tostring(otherRecord.ownerUsername)))
        local ownerFac = ownerKey and factions.GetDiplomacyFactionForPlayerKey(ownerKey) or nil
        if ownerFac and factions.AreAtWar(fid, ownerFac.id) then
            return false
        end
    end
    return true
end

function Relationships.AreNPCsEnemies(source, target, options)
    local sourceTacticalClass
    local targetTacticalClass
    local factions = PNC.Factions
    local sourceOrganization
    local targetOrganization
    local sourceDefinition
    local targetDefinition
    local ignoreAttackNPCPolicy = type(options) == "table"
        and options.ignoreAttackNPCPolicy == true
    if not source or not target or tostring(source.id or "") == tostring(target.id or "") then
        return false
    end
    if not ignoreAttackNPCPolicy
        and source.hostility
        and source.hostility.attackNPCs == false
    then
        return false
    end
    sourceOrganization = factions
        and factions.GetFactionID
        and factions.GetFactionID(source)
        or source.affiliation and source.affiliation.factionID
    targetOrganization = factions
        and factions.GetFactionID
        and factions.GetFactionID(target)
        or target.affiliation and target.affiliation.factionID
    if PNC.FactionTolls and type(PNC.FactionTolls.IsStandoffActive) == "function"
        and PNC.FactionTolls.IsStandoffActive(source, target) == true
    then
        return false
    end
    if isPeacefulTollLooter(target, source, factions, sourceOrganization)
        or isPeacefulTollLooter(source, target, factions, targetOrganization)
    then
        return false
    end
    if PNC.FactionBehavior
        and PNC.FactionBehavior.ResolveIntent
        and sourceOrganization
    then
        local intent = PNC.FactionBehavior.ResolveIntent(
            source,
            target,
            {}
        )
        return intent and intent.attackAllowed == true
    end
    if sourceOrganization and targetOrganization then
        if sourceOrganization == targetOrganization then
            return false
        end
        if factions and factions.AreAtWar
            and factions.AreAtWar(
                sourceOrganization,
                targetOrganization
            )
        then
            return true
        end
        return false
    end
    if sourceOrganization and not targetOrganization then
        return tacticalClassOf(target) == Const.TACTICAL_CLASS_HOSTILE
    end
    if targetOrganization and not sourceOrganization then
        return tacticalClassOf(source) == Const.TACTICAL_CLASS_HOSTILE
    end
    sourceTacticalClass = tacticalClassOf(source)
    targetTacticalClass = tacticalClassOf(target)
    if sourceTacticalClass == Const.TACTICAL_CLASS_HOSTILE then
        return targetTacticalClass ~= Const.TACTICAL_CLASS_HOSTILE
    end
    return targetTacticalClass == Const.TACTICAL_CLASS_HOSTILE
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
