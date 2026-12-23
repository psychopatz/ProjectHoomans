local Health = PNC.Health
local Internal = Health.Internal
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry
local Settings = PNC.Sandbox

local function hasTrait(record, traitId)
    if not record then return false end
    if PNC.NPCTraits and type(PNC.NPCTraits.HasTrait) == "function" then
        return PNC.NPCTraits.HasTrait(record, traitId) == true
    end
    local function checkList(tbl)
        if type(tbl) ~= "table" then return false end
        if tbl[traitId] == true then return true end
        for i = 1, #tbl do
            if tostring(tbl[i] or "") == traitId then return true end
        end
        return false
    end
    return checkList(record.traits) or checkList(record.dynamicTraits)
end

local function skillLevel(record, skillId)
    if PNC.Skills and type(PNC.Skills.GetLevel) == "function" then
        return math.max(0, math.min(10, tonumber(PNC.Skills.GetLevel(record, skillId)) or 0))
    end
    local sk = record and record.skills or nil
    return math.max(0, math.min(10, tonumber(sk and sk[skillId]) or 0))
end

local function shockMultiplierForDownCount(downCount)
    downCount = math.max(1, math.floor(tonumber(downCount) or 1))
    if downCount <= 1 then return 1.0 end
    if downCount == 2 then return 0.60 end
    return 0.30
end

function Health.ComputeVitalityMax(record, nextDownCount)
    local base = tonumber(Const and Const.VITALITY_BASE) or 100
    local strBonus = skillLevel(record, "Strength")
        * (tonumber(Const and Const.VITALITY_STRENGTH_BONUS) or 5)
    local fitBonus = skillLevel(record, "Fitness")
        * (tonumber(Const and Const.VITALITY_FITNESS_BONUS) or 6)
    local traitMult = 1.0
    if hasTrait(record, "pnc_hardy") then traitMult = traitMult + 0.25 end
    if hasTrait(record, "pnc_secondwind") then traitMult = traitMult + 0.18 end
    if hasTrait(record, "pnc_ironnerves") or hasTrait(record, "pnc_veteran") or hasTrait(record, "pnc_berserker") then
        traitMult = traitMult + 0.12
    end
    if hasTrait(record, "pnc_delicate") then traitMult = traitMult - 0.20 end
    if hasTrait(record, "pnc_cowardly") or hasTrait(record, "pnc_frayednerves") then
        traitMult = traitMult - 0.10
    end
    traitMult = math.max(0.65, math.min(1.65, traitMult))
    local downNum = nextDownCount or ((tonumber(record and record.health and record.health.downCount) or 0) + 1)
    local shock = shockMultiplierForDownCount(downNum)
    return math.max(25, math.floor((base + strBonus + fitBonus) * traitMult * shock + 0.5))
end

function Health.CountActiveEaters(record)
    if type(record) ~= "table" or record.id == nil then return 0 end
    if PNC.ZombieAggro and type(PNC.ZombieAggro.CountActiveEaters) == "function" then
        return math.max(0, tonumber(PNC.ZombieAggro.CountActiveEaters(record.id)) or 0)
    end
    return math.max(0, tonumber(record.runtime and record.runtime.activeEaterCount) or 0)
end

function Health.ResolveVitalityPhase(record, now)
    local health = record and record.health or nil
    if not health or health.state ~= "incapacitated" then
        return nil
    end
    local eaters = Health.CountActiveEaters(record)
    if eaters >= 1 then
        return "mauled"
    end
    local maxV = math.max(1, tonumber(health.vitalityMax) or 100)
    local curV = math.max(0, tonumber(health.vitality) or maxV)
    local ratio = curV / maxV
    local body = type(health.body) == "table" and health.body or nil
    local bleeding = body and (tonumber(body.bleedingRate) or 0) > 0 or false
    local openCount = body and (tonumber(body.openWoundCount) or 0) or 0
    local infected = PNC.NPCWounds and type(PNC.NPCWounds.HasActiveInfection) == "function"
        and PNC.NPCWounds.HasActiveInfection(record) == true or false
    if not bleeding and openCount == 0 and not infected and ratio > 0.25 then
        return "stabilized"
    end
    if ratio <= 0.25 then
        return "critical"
    end
    if ratio <= 0.65 then
        return "fading"
    end
    return "fresh"
end

function Health.BuildVitalityDebugSnapshot(record, now)
    local health = record and record.health or nil
    local active = health ~= nil and health.state == "incapacitated"
    local downCount = math.max(0, math.floor(tonumber(health and health.downCount) or 0))
    local nextMax = Health.ComputeVitalityMax(record, downCount + 1)
    local maxV = math.max(1, tonumber(health and health.vitalityMax) or nextMax)
    local curV = active and math.max(0, tonumber(health.vitality) or maxV) or nil
    local phase = active and Health.ResolveVitalityPhase(record, now) or nil
    local strLvl = skillLevel(record, "Strength")
    local fitLvl = skillLevel(record, "Fitness")
    local traitMult = 1.0
    if hasTrait(record, "pnc_hardy") then traitMult = traitMult + 0.25 end
    if hasTrait(record, "pnc_secondwind") then traitMult = traitMult + 0.18 end
    if hasTrait(record, "pnc_ironnerves") or hasTrait(record, "pnc_veteran") or hasTrait(record, "pnc_berserker") then
        traitMult = traitMult + 0.12
    end
    if hasTrait(record, "pnc_delicate") then traitMult = traitMult - 0.20 end
    if hasTrait(record, "pnc_cowardly") or hasTrait(record, "pnc_frayednerves") then
        traitMult = traitMult - 0.10
    end
    traitMult = math.max(0.65, math.min(1.65, traitMult))
    local nextShock = shockMultiplierForDownCount(active and math.max(1, downCount) or (downCount + 1))
    return {
        active = active,
        vitality = curV and (math.floor(curV * 10 + 0.5) / 10) or nil,
        vitalityMax = active and maxV or nextMax,
        nextDownMax = nextMax,
        ratio = curV and (math.floor((curV / maxV) * 100 + 0.5) / 100) or nil,
        phase = phase,
        downCount = downCount,
        eaterCount = active and Health.CountActiveEaters(record) or 0,
        drainPerSec = active and (math.floor((tonumber(health.lastVitalityDrainPerSec) or 0) * 100 + 0.5) / 100) or 0,
        stabilized = phase == "stabilized",
        strBonus = strLvl * (tonumber(Const and Const.VITALITY_STRENGTH_BONUS) or 5),
        fitBonus = fitLvl * (tonumber(Const and Const.VITALITY_FITNESS_BONUS) or 6),
        traitMult = math.floor(traitMult * 100 + 0.5) / 100,
        shockMult = nextShock,
    }
end

function Health.DebugSetVitality(record, value, zombie)
    if not record or record.alive == false then
        return false, "invalid_target"
    end
    local health = Health.Ensure(record)
    if health.state ~= "incapacitated" then
        Health.EnterIncapacitated(record, zombie, "debug_vitality")
    end
    local maxV = math.max(1, tonumber(health.vitalityMax) or Health.ComputeVitalityMax(record, math.max(1, tonumber(health.downCount) or 1)))
    health.vitalityMax = maxV
    health.vitality = math.max(0, math.min(maxV, tonumber(value) or 0))
    local nextPhase = Health.ResolveVitalityPhase(record, Core.Now())
    local prevPhase = health.vitalityPhase
    health.vitalityPhase = nextPhase
    if health.vitality <= 0 then
        Health.Kill(record, zombie, "debug_vitality_depleted")
        return true, "killed"
    end
    if prevPhase ~= nextPhase and PNC.SocialEventHooks
        and type(PNC.SocialEventHooks.OnIncapacitatedStatusChanged) == "function"
    then
        pcall(PNC.SocialEventHooks.OnIncapacitatedStatusChanged, record, "vitality_" .. tostring(nextPhase))
    end
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "health")
    end
    return true, nextPhase or "updated"
end

function Health.EnterIncapacitated(record, zombie, reason)
    local health = Health.Ensure(record)
    local PathService = Internal.ResolvePathService()
    local now = Core.Now()
    if not record or record.alive == false then
        return false
    end
    if PNC.CarryService and PNC.CarryService.Commands
        and PNC.CarryService.Commands.OnCarrierInterrupted
    then
        PNC.CarryService.Commands.OnCarrierInterrupted(
            record,
            "carrier_incapacitated"
        )
    end
    if PNC.NPCWounds and PNC.NPCWounds.SetOverallHealth then
        PNC.NPCWounds.SetOverallHealth(record, math.max(Const.INCAPACITATED_HP, 1))
    end
    health.current = math.max(Const.INCAPACITATED_HP, 1)
    health.state = "incapacitated"
    health.downedAt = now
    health.downCount = math.max(0, math.floor(tonumber(health.downCount) or 0)) + 1
    health.healthySinceWorldHour = nil
    local maxVitality = Health.ComputeVitalityMax(record, health.downCount)
    health.vitalityMax = maxVitality
    health.vitality = maxVitality
    health.vitalityPhase = "fresh"
    health.lastVitalityTickAt = now
    health.lastVitalityDrainPerSec = 0
    health.incapacitatedReason = reason or "unknown"
    health.recentDamageUntil = now + Const.RECENT_DAMAGE_SHOW_MS
    health.reviveUntil = 0
    health.reviveProtectionUntil = 0
    record.runtime.forceLive = true
    record.runtime.target = nil
    record.runtime.lastPathX = nil
    record.runtime.lastPathY = nil
    record.runtime.attackAction = nil
    record.runtime.inCombatUntil = now + Const.DEBUG_COMBAT_HOLD_MS
    record.activeJob = "Incapacitated"
    record.activeBehavior = "Incapacitated"
    if PathService and PathService.Reset then
        if PathService.Commands and PathService.Commands.Reset then
            PathService.Commands.Reset(
                record,
                zombie,
                "incapacitated"
            )
        else
            PathService.Reset(zombie, record)
        end
    end
    Internal.ApplyIncapacitatedLiveState(record, zombie)
    -- Bite impact is pumped after the normal NPC scheduler pass. Queue a near
    -- follow-up so a hit reaction that settles later in this frame is repaired
    -- immediately by the idempotent downed-state maintenance path.
    if PNC.Scheduler and PNC.Scheduler.Schedule then
        PNC.Scheduler.Schedule(record, now + 50)
    end
    if zombie
        and not Settings.CanZombieTargetRecord(record)
        and PNC.ZombieAggro
        and PNC.ZombieAggro.ClearForNPCBody
    then
        PNC.ZombieAggro.ClearForNPCBody(zombie)
    end
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "health")
    end
    if PNC.MedicalCareService and type(PNC.MedicalCareService.RequestNPC) == "function" then
        pcall(PNC.MedicalCareService.RequestNPC, record, {
            source = "incapacitated",
            sourceRef = tostring(record.id) .. ":incapacitated",
            severity = 100,
            priority = 100,
            incapacitated = true,
        })
    end
    -- Distress speech is presentation, not simulation: it must never be able
    -- to fail the health transition, so it is pcall-guarded and runs last.
    if PNC.SocialEventHooks
        and type(PNC.SocialEventHooks.OnIncapacitated) == "function"
    then
        pcall(
            PNC.SocialEventHooks.OnIncapacitated,
            record,
            health.incapacitatedReason
        )
    end
    if PNC.CombatMoraleService
        and type(PNC.CombatMoraleService.OnAllyDowned) == "function"
    then
        PNC.CombatMoraleService.OnAllyDowned(record, health.incapacitatedReason, {
            now = now,
        })
    end
    if PNC.CarryService and PNC.CarryService.FleeRescue
        and type(PNC.CarryService.FleeRescue.ConsiderRescueForDownedActor) == "function"
    then
        PNC.CarryService.FleeRescue.ConsiderRescueForDownedActor(record, {
            reason = health.incapacitatedReason,
        })
    end
    return true
end

function Health.ResumeFromIncapacitated(record, zombie, reason)
    local health = Health.Ensure(record)
    local now = Core.Now()
    local socialEpisodeID
    local socialOccurredAt
    if health.state ~= "incapacitated"
        or (tonumber(health.current) or 0)
            < (tonumber(Const.INCAPACITATED_RECOVERY_HP) or 5)
    then
        return false
    end
    if PNC.SocialEventHooks then
        socialEpisodeID =
            PNC.SocialEventHooks.GetDownedEpisodeID(
                record,
                health.downedAt
            )
        socialOccurredAt =
            PNC.SocialEventHooks.WorldAgeHours()
    end
    health.state = "normal"
    health.downedAt = 0
    health.incapacitatedReason = nil
    health.vitality = nil
    health.vitalityMax = nil
    health.vitalityPhase = nil
    health.lastVitalityTickAt = nil
    health.lastVitalityDrainPerSec = 0
    health.reviveUntil = 0
    health.reviveProtectionUntil = now + Const.REVIVE_PROTECTION_MS
    health.recentDamageUntil = now + Const.RECENT_DAMAGE_SHOW_MS
    record.alive = true
    record.runtime.forceLive = false
    record.runtime.target = nil
    record.runtime.attackAction = nil
    record.runtime.inCombatUntil = 0
    if zombie and PNC.ZombieAggro and PNC.ZombieAggro.ClearForNPCBody then
        PNC.ZombieAggro.ClearForNPCBody(zombie)
    end
    Internal.ApplyNormalLiveState(record, zombie)
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "health")
    end
    if PNC.CarryService and PNC.CarryService.Commands
        and PNC.CarryService.Commands.OnTargetRecovered
    then
        PNC.CarryService.Commands.OnTargetRecovered(
            record,
            reason or "recovered_from_incapacitation"
        )
    end
    if Core and Core.LogRecordDebug then
        Core.LogRecordDebug(record, "NPC " .. tostring(record.id)
            .. " recovered from incapacitation hp="
            .. string.format("%.2f", tonumber(health.current) or 0)
            .. " reason=" .. tostring(reason or "bandage_healing"))
    end
    if socialEpisodeID
        and PNC.SocialEventHooks
        and PNC.SocialEventHooks.OnIncapacitationRecovered
    then
        PNC.SocialEventHooks.OnIncapacitationRecovered(
            record,
            socialEpisodeID,
            socialOccurredAt
        )
    end
    return true
end

-- Compatibility entry point for older UI/debug callers. "Revive" no longer
-- grants HP or stands the NPC up; it only controls bleeding. Normal wound
-- healing owns the transition back to walking at the recovery threshold.
function Health.Revive(record, zombie, options)
    if not record or not PNC.NPCWounds or not PNC.NPCWounds.BandageAll then
        return false
    end
    return PNC.NPCWounds.BandageAll(record, Core.Now(), options)
end

function Health.Recover(record, zombie)
    local health = Health.Ensure(record)
    health.current = health.max
    health.state = "normal"
    health.downedAt = 0
    health.downCount = 0
    health.healthySinceWorldHour = nil
    health.vitality = nil
    health.vitalityMax = nil
    health.vitalityPhase = nil
    health.lastVitalityTickAt = nil
    health.lastVitalityDrainPerSec = 0
    health.incapacitatedReason = nil
    health.reviveUntil = 0
    health.reviveProtectionUntil = 0
    health.recentDamageUntil = 0
    if PNC.NPCWounds and PNC.NPCWounds.Clear then
        PNC.NPCWounds.Clear(record)
    end
    if PNC.NPCWounds and PNC.NPCWounds.SetOverallHealth then
        PNC.NPCWounds.SetOverallHealth(record, health.max)
    end
    record.alive = true
    record.runtime.forceLive = false
    record.runtime.target = nil
    record.runtime.attackAction = nil
    record.runtime.inCombatUntil = 0
    Internal.ApplyNormalLiveState(record, zombie)
    if Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "health")
    end
    if PNC.CarryService and PNC.CarryService.Commands
        and PNC.CarryService.Commands.OnTargetRecovered
    then
        PNC.CarryService.Commands.OnTargetRecovered(
            record,
            "full_recover"
        )
    end
    return true
end

function Health.CanRevive(record)
    local health
    local treatable
    if not record then
        return false
    end
    health = Health.Ensure(record)
    treatable = PNC.NPCWounds and PNC.NPCWounds.GetTreatableWounds
        and PNC.NPCWounds.GetTreatableWounds(record) or {}
    return record
        and record.alive ~= false
        and health.state == "incapacitated"
        and #treatable > 0
end
