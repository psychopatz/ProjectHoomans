local Health = PNC.Health
local Internal = Health.Internal
local Const = PNC.Const
local Core = PNC.Core

local function currentWorldHour()
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return (Core and Core.Now and tonumber(Core.Now()) or 0) / 3600000
end

function Health.UpdateIncapacitatedVitality(record, zombie, health, now)
    now = tonumber(now) or (Core and Core.Now and Core.Now()) or 0
    local maxV = math.max(1, tonumber(health.vitalityMax)
        or (Health.ComputeVitalityMax and Health.ComputeVitalityMax(record, math.max(1, tonumber(health.downCount) or 1)))
        or 100)
    if health.vitality == nil then
        health.vitality = maxV
    end
    health.vitalityMax = maxV
    local lastAt = tonumber(health.lastVitalityTickAt) or 0
    if lastAt <= 0 or now < lastAt then
        health.lastVitalityTickAt = now
        health.vitalityPhase = Health.ResolveVitalityPhase and Health.ResolveVitalityPhase(record, now) or "fresh"
        return false
    end
    local dtSec = math.min(5.0, (now - lastAt) / 1000)
    if dtSec <= 0.05 then return false end
    health.lastVitalityTickAt = now

    local body = type(health.body) == "table" and health.body or nil
    local bleedingRate = body and math.max(0, tonumber(body.bleedingRate) or 0) or 0
    local openCount = body and math.max(0, tonumber(body.openWoundCount) or 0) or 0
    local eaters = Health.CountActiveEaters and Health.CountActiveEaters(record) or 0
    local infected = PNC.NPCWounds and type(PNC.NPCWounds.HasActiveInfection) == "function"
        and PNC.NPCWounds.HasActiveInfection(record) == true or false

    local drainPerSec = 0
    if bleedingRate > 0 then
        drainPerSec = drainPerSec + 2.2 + (bleedingRate * 35.0) + (openCount * 0.35)
    elseif openCount > 0 then
        drainPerSec = drainPerSec + 0.6 * openCount
    end
    if eaters > 0 then
        drainPerSec = drainPerSec + (eaters * (tonumber(Const.VITALITY_EAT_DRAIN_PER_SEC) or 10.0))
    end
    local ailments = body and type(body.wholeBodyAilments) == "table" and body.wholeBodyAilments or nil
    if ailments then
        local dehyd = ailments.dehydration
        local starv = ailments.starvation
        if (type(dehyd) == "table" and (tonumber(dehyd.severity) or 0) >= 0.5)
            or (type(starv) == "table" and (tonumber(starv.severity) or 0) >= 0.5)
        then
            drainPerSec = (drainPerSec > 0 and drainPerSec * 1.15) or 0.8
        end
    end
    if infected then
        local mult = tonumber(Const.VITALITY_KNOX_DRAIN_MULT) or 1.45
        drainPerSec = math.max(1.8, drainPerSec * mult)
    end
    health.lastVitalityDrainPerSec = drainPerSec

    if drainPerSec > 0 then
        health.vitality = math.max(0, (tonumber(health.vitality) or maxV) - (drainPerSec * dtSec))
    end
    if health.vitality <= 0 then
        Health.Kill(
            record,
            zombie,
            eaters > 0 and "mauled_by_zombies"
                or (infected and "knox_vitality_depleted" or "vitality_depleted")
        )
        return true
    end
    local prevPhase = health.vitalityPhase
    local nextPhase = Health.ResolveVitalityPhase and Health.ResolveVitalityPhase(record, now) or prevPhase
    health.vitalityPhase = nextPhase
    if prevPhase ~= nextPhase and nextPhase ~= nil
        and PNC.SocialEventHooks
        and type(PNC.SocialEventHooks.OnIncapacitatedStatusChanged) == "function"
    then
        pcall(PNC.SocialEventHooks.OnIncapacitatedStatusChanged, record, "vitality_" .. tostring(nextPhase))
    end
    return false
end

function Health.Update(record, zombie, now)
    local health = Health.Ensure(record)
    if record.alive == false then
        return
    end
    if PNC.NPCWounds and PNC.NPCWounds.Update then
        PNC.NPCWounds.Update(record, zombie, now)
        if record.alive == false then return end
    end
    if Health.UpdateFireDamage then
        Health.UpdateFireDamage(record, zombie, now)
        if record.alive == false then return end
    end
    if health.state == "incapacitated" then
        if (tonumber(health.current) or 0)
            >= (tonumber(Const.INCAPACITATED_RECOVERY_HP) or 5)
        then
            Health.ResumeFromIncapacitated(record, zombie, "bandage_healing")
            return
        end
        if Health.UpdateIncapacitatedVitality(record, zombie, health, now) then
            return
        end
        Internal.ApplyIncapacitatedLiveState(record, zombie)
        return
    end
    if (tonumber(health.downCount) or 0) > 0 then
        local ratio = (tonumber(health.current) or 0) / math.max(1, tonumber(health.max) or 100)
        if ratio >= 0.75 then
            local hr = currentWorldHour()
            local since = tonumber(health.healthySinceWorldHour)
            if not since then
                health.healthySinceWorldHour = hr
            elseif (hr - since) >= (tonumber(Const.VITALITY_SHOCK_RESET_HOURS) or 4.0) then
                health.downCount = 0
                health.healthySinceWorldHour = nil
            end
        else
            health.healthySinceWorldHour = nil
        end
    end
    if (tonumber(health.reviveProtectionUntil) or 0) > 0
        and now >= (tonumber(health.reviveProtectionUntil) or 0)
    then
        health.reviveProtectionUntil = 0
    end
    if zombie then
        Internal.RefreshNormalLiveBuffer(record, zombie)
    end
end
